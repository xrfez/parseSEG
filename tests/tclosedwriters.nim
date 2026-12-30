# test-separate: rebuild just the writer lifecycle tests when checking individual guards.
## Seen failing before the lifecycle guards: duplicate close, writes after close,
## a refused SEG-Y LastInFile trace, and retries after a partial SEG-D header or
## a trailer followed by a failed tape mark. Removing each lifecycle check
## or sink failure transition reproduces its failure. Dropping a refusal from
## the log fails too.
## Removing either writer's copy or dup hook allows that operation again.
## Removing either `writeTrace` state check allows a closed writer past it.

import std/[assertions, options, os, strutils]

import parseSEG
import parseSEG/io/memsink
import parseSEG/segd/writer as segdWriter {.all.}
import parseSEG/segy/writer as segyWriter {.all.}

import ./utils/testutils

const
  closed = "the writer is closed"
  injected = "injected sink failure"
  incomplete = "an earlier write failed: fault tape is incomplete"
  tapeIncomplete = "an earlier write failed: memory is incomplete"

type FaultSink = ref object of RecordSink
  tape: MemoryTape
  failAt, calls, closes: int

proc attempt(s: FaultSink) =
  inc s.calls
  if s.calls == s.failAt:
    raise newException(IOError, injected)

method writeRecordImpl(s: FaultSink, data: openArray[byte]) {.gcsafe.} =
  s.attempt()
  s.tape.writeBlock(data)
  s.offset += data.len

method writeTapeMarkImpl(s: FaultSink) {.gcsafe.} =
  s.attempt()
  s.tape.writeTapeMarks(1)

method close(s: FaultSink) {.gcsafe.} =
  inc s.closes

proc faultSink(failAt = 0): FaultSink =
  FaultSink(tape: newMemoryTape(), name: "fault tape", failAt: failAt)

template expectError(kind: typedesc, message: string, body: untyped) =
  try:
    body
    doAssert false, "expected " & message & " from " & astToStr(body)
  except kind as e:
    doAssert e.msg == message, astToStr(body) & " raised: " & e.msg

proc segyFixture(): SegyData =
  result.file = SegyFile(
    byteOrder: boBig,
    format: some(sfInt16),
    text: initTextHeader(teAscii),
    binary: SegyBinaryHeader(
      segyMajor: 2,
      formatCode: 3,
      sampleInterval: 1000,
      samplesPerTrace: 1,
      maxAddlTraceHeaders: 1,
      numTrailerRecords: 1,
      byteOrderMarker: ByteOrderMarker,
    ),
    extended: initExtendedTextHeader(),
    trailer: initExtendedTextHeader(),
  )
  result.file.trailer.addText("ACME", "TrailerNotes", "trailer text")
  result.traces = @[
    SegyTrace(
      numSamples: 1,
      header: SegyTraceHeader(numSamples: 1),
      hasExt1: true,
      ext1: initTraceHeaderExt1(),
      samples: @[0'u8, 1],
    )
  ]

proc segdFixture(): SegdRecordData =
  result = readSegd(demoDir() / "record.sgd").records[0]
  result.record.gh2.get.generalTrailerBlocks = 1
  result.record.trailer = @[SegdTrailerBlock(trailerNumber: 1, channelType: 0xC)]

proc closedSegy(sink: RecordSink, file: SegyFile, t: SegyTrace) =
  var opened = openSegyWriter(sink, file, initSegyWriteOptions(file))
  var w: SegyWriter
  doAssert not compiles(`=copy`(w, opened)), "a live SEG-Y writer can be copied"
  doAssert not compiles(`=dup`(opened)), "a live SEG-Y writer can be duplicated"
  doAssert compiles(
    block:
      w = move(opened)
  ), "a live SEG-Y writer cannot be moved"
  w = move(opened)
  w.writeTrace(t)
  w.close(endOfData = false)
  let count = (sink.recordIndex, sink.fileIndex)
  w.close()
  doAssert (sink.recordIndex, sink.fileIndex) == count, "SEG-Y close wrote again"
  expectError ValueError, closed:
    w.writeTrace(t)
  doAssert (sink.recordIndex, sink.fileIndex) == count, "closed SEG-Y wrote a trace"

proc closedSegd(sink: RecordSink, d: SegdRecordData) =
  var opened = openSegdWriter(sink)
  var w: SegdWriter
  doAssert not compiles(`=copy`(w, opened)), "a live SEG-D writer can be copied"
  doAssert not compiles(`=dup`(opened)), "a live SEG-D writer can be duplicated"
  doAssert compiles(
    block:
      w = move(opened)
  ), "a live SEG-D writer cannot be moved"
  w = move(opened)
  w.writeRecordHeaders(d.record)
  w.writeTrace(d.traces[0])
  w.endRecord()
  w.close()
  let count = (sink.recordIndex, sink.fileIndex)
  w.close()
  doAssert (sink.recordIndex, sink.fileIndex) == count, "SEG-D close wrote again"
  expectError ValueError, closed:
    w.writeRecordHeaders(d.record)
  expectError ValueError, closed:
    w.writeTrace(d.traces[0])
  expectError ValueError, closed:
    w.endRecord()
  expectError ValueError, closed:
    w.setRev3Trailer(@[])
  doAssert (sink.recordIndex, sink.fileIndex) == count, "closed SEG-D wrote to its sink"

proc refusedLastTrace(d: SegyData) =
  var file = d.file
  file.format = some(sfInt24)
  file.binary.formatCode = ord(sfInt24).int16
  let tape = newMemoryTape()
  var w = openSegyWriter(
    newDeviceSink(tape), file, SegyWriteOptions(byteOrder: boPairSwapped)
  )
  var refused = d.traces[0]
  refused.ext1.lastTraceFlag = LastInFile
  refused.samples.add 0
  expectError SegFormatError, "3-byte samples cannot be pair-swapped":
    w.writeTrace(refused)
  doAssert tape.len == 2 and w.tracesWritten == 0
  var good = d.traces[0]
  good.numSamples = 0
  good.header.numSamples = 0
  good.samples.setLen 0
  w.writeTrace(good)
  w.close()
  doAssert tape.len == 6 and w.tracesWritten == 1

proc emitSegy(s: FaultSink, d: SegyData, w: var SegyWriter) =
  w = openSegyWriter(s, d.file, initSegyWriteOptions(d.file))
  w.writeTrace(d.traces[0])
  w.close()

proc failSegy(d: SegyData) =
  let complete = faultSink()
  var w: SegyWriter
  complete.emitSegy(d, w)
  doAssert complete.closes == 0, "SEG-Y closed its sink"
  for n in 1 .. complete.calls:
    let s = faultSink(n)
    w = SegyWriter()
    expectError IOError, injected:
      s.emitSegy(d, w)
    doAssert s.calls == n and s.tape.len == n - 1
    if n > 2: # The first two writes are in the constructor.
      doAssert w.tracesWritten == (if n == 3: 0 else: 1)
      expectError IOError, incomplete:
        w.writeTrace(d.traces[0])
      expectError IOError, incomplete:
        w.close()
      w.close()
      expectError ValueError, closed:
        w.writeTrace(d.traces[0])
      doAssert s.calls == n and s.closes == 0, "failed SEG-Y touched the sink again"

proc emitSegd(s: FaultSink, d: SegdData, w: var SegdWriter, tapeMarkPerRecord: bool) =
  w = openSegdWriter(s, SegdWriteOptions(tapeMarkPerRecord: tapeMarkPerRecord), d.label)
  for record in d.records:
    w.writeRecordHeaders(record.record)
    w.writeTrace(record.traces[0])
    w.endRecord()
  w.close()

proc failSegd(d: SegdData, tapeMarkPerRecord: bool) =
  let complete = faultSink()
  var w: SegdWriter
  complete.emitSegd(d, w, tapeMarkPerRecord)
  doAssert complete.closes == 0, "SEG-D closed its sink"
  let record = d.records[0].record
  let trace = d.records[0].traces[0]
  for n in 1 .. complete.calls:
    let s = faultSink(n)
    w = SegdWriter()
    expectError IOError, injected:
      s.emitSegd(d, w, tapeMarkPerRecord)
    doAssert s.calls == n and s.tape.len == n - 1
    if n > 1 or d.label.isNone:
      # A call to endRecord after a mark failure must never repeat a trailer.
      expectError IOError, incomplete:
        w.endRecord()
      expectError IOError, incomplete:
        w.writeRecordHeaders(record)
      expectError IOError, incomplete:
        w.writeTrace(trace)
      expectError IOError, incomplete:
        w.setRev3Trailer(@[])
      expectError IOError, incomplete:
        w.close()
      w.close()
      expectError ValueError, closed:
        w.writeRecordHeaders(record)
      doAssert s.calls == n and s.closes == 0, "failed SEG-D touched the sink again"

proc fixedSegd(record: SegdRecordData): SegdData =
  const blockSize = 128
  result.label = some(
    SegdStorageUnitLabel(
      revision: "SD2.0", structure: "FIXREC", maxBlockSize: blockSize
    )
  )
  result.records = @[record]
  result.records[0].record.gh1.extendedHeaderBlocks = 8
  result.records[0].record.extended = newSeq[byte](8 * SegdBlockSize)

proc main*() =
  let y = segyFixture()
  let d = segdFixture()

  let tape = newMemoryTape()
  let sink = newDeviceSink(tape)
  sink.closedSegy(y.file, y.traces[0])
  doAssert tape.len == 5 and tape[3].kind == tiBlock and tape[4].kind == tiMark
  var next = openSegyWriter(sink, y.file, initSegyWriteOptions(y.file))
  next.writeTrace(y.traces[0])
  next.close()
  doAssert tape.len == 11 and tape[9].kind == tiMark and tape[10].kind == tiMark
  newDeviceSink(newMemoryTape()).closedSegd(d)

  block recover_segy_after_failed_close:
    let tape = newMemoryTape()
    tape.writeBlock([1'u8])
    tape.writeTapeMarks(1)
    let sink = newDeviceSink(tape)
    var w = openSegyWriter(sink, y.file, initSegyWriteOptions(y.file))
    tape.capacity = 0
    doAssertRaises TapeFullError:
      w.writeTrace(y.traces[0])
    let interrupted = tape.position()
    expectError IOError, tapeIncomplete:
      w.close()
    doAssert tape.position() == interrupted and tape.len == interrupted
    tape.endAfterLastFile()
    doAssert tape.len == 3 and tape[2].kind == tiMark
    newDeviceSink(newMemoryTape()).closedSegy(y.file, y.traces[0])

  block recover_segd_before_failed_close:
    let tape = newMemoryTape()
    tape.writeBlock([1'u8])
    tape.writeTapeMarks(1)
    var w = openSegdWriter(newDeviceSink(tape))
    w.writeRecordHeaders(d.record)
    tape.capacity = 0
    doAssertRaises TapeFullError:
      w.writeTrace(d.traces[0])
    tape.endAfterLastFile()
    doAssert tape.len == 3 and tape[2].kind == tiMark
    expectError IOError, tapeIncomplete:
      w.close()
    doAssert tape.position() == 3 and tape.len == 3
    newDeviceSink(newMemoryTape()).closedSegd(d)

  let tmp = scratchDir("parseseg_tclosedwriters")
  for s in [
    RecordSink(openDiskSink(tmp / "closed.sgy")),
    RecordSink(openTapeImageSink(tmp / "closed.tap")),
    RecordSink(openMemSink("closed")),
  ]:
    s.closedSegy(y.file, y.traces[0])
    s.close()
  refusedLastTrace(y)
  block validation_keeps_the_writer_open:
    var file = y.file
    file.binary.numTraces = 1
    var segy = openSegyWriter(faultSink(), file, initSegyWriteOptions(file))
    doAssertRaises SegFormatError:
      segy.close()
    doAssert segy.log.count(sevError) == 1
    var invalid = y.traces[0]
    invalid.samples.setLen 0
    doAssertRaises SegFormatError:
      segy.writeTrace(invalid)
    doAssert segy.log.count(sevError) == 2
    segy.writeTrace(y.traces[0])
    segy.close()

    var segd = openSegdWriter(faultSink())
    segd.writeRecordHeaders(d.record)
    doAssertRaises SegFormatError:
      segd.endRecord()
    doAssert segd.log.count(sevError) == 1
    segd.writeTrace(d.traces[0])
    segd.endRecord()
    segd.close()
  failSegy(y)
  failSegd(SegdData(records: @[d]), tapeMarkPerRecord = true)
  failSegd(SegdData(records: @[d]), tapeMarkPerRecord = false)
  failSegd(fixedSegd(d), tapeMarkPerRecord = true)

  block first_error_from_whole_stream_and_callers:
    expectError IOError, injected:
      discard writeSegd(faultSink(2), SegdData(records: @[d]))
    let src = openDiskSource(demoDir() / "record.sgd")
    let copy = demultiplexSegd(src, faultSink(2))
    src.close()
    doAssert copy.isFatal and injected in $copy, $copy
    let convertSrc = openDiskSource(demoDir() / "record.sgd")
    let log = convertSegdToSegy(convertSrc, faultSink(3))
    convertSrc.close()
    doAssert log.isFatal and injected in $log, $log

when isMainModule:
  main()
