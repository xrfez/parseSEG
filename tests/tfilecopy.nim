## Raw disk blocks copied to tape. Seen failing with the copy API absent,
## label and mark choices ignored, block bounds and layout checks bypassed,
## incomplete input treated as complete, and cancellation ignored.
## Also tested with the no-shot check, sink exception propagation, progress
## within shots, deferred cancellation, source naming and diagnostic order
## broken, and with the Rev 2 trailer size, extended header check, declared
## trace count and memory tape capacity check disabled individually.

import std/[assertions, options, os, sequtils, strutils]
import parseSEG
import ./utils/testutils

type FailingSink = ref object of RecordSink
  failure: ref CatchableError
  failOnMark: bool

method writeRecordImpl(s: FailingSink, data: openArray[byte]) {.gcsafe.} =
  if not s.failOnMark:
    raise s.failure
  s.offset += data.len

method writeTapeMarkImpl(s: FailingSink) {.gcsafe.} =
  raise s.failure

func codeCount(log: DiagLog, code: DiagCode): int =
  for d in log:
    if d.code == code:
      inc result

proc cancelAt(offset: int64): Progress =
  result = proc(done, total: int64): bool =
    done < offset

proc joined(tape: MemoryTape): seq[byte] =
  for item in tape.items:
    if item.kind == tiBlock:
      result.add item.data

proc layout(tape: MemoryTape): seq[int] =
  for item in tape.items:
    result.add(if item.kind == tiBlock: item.data.len else: 0)

proc segdBlocks(path: string): seq[int] =
  let d = readSegd(path, headersOnly = true)
  doAssert not d.log.isFatal, $d.log
  let fileSize = getFileSize(path)
  for i, shot in d.records:
    result.add int(shot.record.headerBytes)
    let trailer =
      case shot.record.layout
      of slRev2:
        shot.record.trailer.len * SegdBlockSize
      of slRev3:
        shot.record.trailerRev3.len
    let endAt =
      if i + 1 < d.records.len:
        d.records[i + 1].record.offset
      else:
        fileSize
    for j, trace in shot.traces:
      let nextAt =
        if j + 1 < shot.traces.len:
          shot.traces[j + 1].offset
        else:
          endAt - trailer
      result.add int(nextAt - trace.offset)
    if trailer > 0:
      result.add trailer
    result.add 0

proc makeSegdWithTrailer(src, dst: string, longTraces = false) =
  var d = readSegd(src)
  template shot(): untyped =
    d.records[0]

  if longTraces:
    let format = shot.record.format.get
    let n = int(ProgressStep) div dataBytes(format, 1) + 1
    for scan in shot.record.scanTypes.mitems:
      for channel in scan.descriptorsRev3.mitems:
        channel.numSamples = uint32(n)
    for trace in shot.traces.mitems:
      var ext = trace.ext1Rev3.get
      ext.numSamples = uint32(n)
      trace.ext1Rev3 = some(ext)
      trace.numSamples = n
      trace.samples = newSeq[byte](dataBytes(format, n))
  shot.record.trailerRev3 = newSeq[byte](SegdBlockSize)
  shot.record.trailerRev3[^1] = BlockTypeTrailerDescription
  shot.record.computeRev3Sizes(shot.traces)
  let sink = openDiskSink(dst)
  defer:
    sink.close()
  doAssert not writeSegd(sink, d).isFatal

proc makeSegyWithTrailer(src, dst: string, longMetadata = false) =
  var d = readSegy(src)
  d.file.tapeLabel = toBytes(
    align("1", 4) & "SY1.0RECORDB1  " & align("0", 10) & align("0", 10) & "07-NOV-2026" &
      spaces(18) & alignLeft("TEST SET", 60)
  )
  let longText =
    if longMetadata:
      repeat("a", int(ProgressStep) + TextHeaderSize)
    else:
      "trailer text"
  if longMetadata:
    d.file.extended = initExtendedTextHeader()
    d.file.extended.addText("ACME", "ExtendedNotes", longText)
    d.file.extended.addEndText()
    d.file.binary.numExtTextHeaders = int16(d.file.extended.recordCount)
    d.traces.setLen 1
  d.file.trailer.addText("ACME", "TrailerNotes", longText)
  d.file.binary.numTrailerRecords = int32(d.file.trailer.recordCount)
  let sink = openDiskSink(dst)
  defer:
    sink.close()
  var w = openSegyWriter(sink, d.file, initSegyWriteOptions(d.file))
  for t in d.traces:
    w.writeTrace(t)
  w.close()

proc main*() =
  let tmp = scratchDir("parseseg_tfilecopy")
  let record = demoDir() / "record.sgd"
  let shot = tmp / "shot.sgd"
  makeSegdWithTrailer(demoDir() / "shot.sgd", shot)
  let recordBytes = readBytes(record)
  let shotBytes = readBytes(shot)
  let shotBlocks = segdBlocks(shot)
  let recordBlocks = segdBlocks(record)
  let label = @(
    SegdStorageUnitLabel(
      storageUnitSeqNum: "1",
      revision: "SD3.0",
      structure: "RECORD",
      bindingEdition: "B2",
    ).encoded
  )
  let nextLabel = @(
    SegdStorageUnitLabel(
      storageUnitSeqNum: "2",
      revision: "SD2.0",
      structure: "RECORD",
      bindingEdition: "B2",
    ).encoded
  )
  let many = tmp / "many.sgd"
  let next = tmp / "next.sgd"
  writeBytes(many, label & shotBytes & recordBytes)
  writeBytes(next, nextLabel & recordBytes)

  block singleSegd:
    let tape = newMemoryTape()
    let sink = newDeviceSink(tape)
    let log = copySegd(record, sink)
    doAssert not log.isFatal, $log
    doAssert tape.joined == recordBytes, "standalone SEG-D bytes changed"
    doAssert tape.layout == recordBlocks, "single shot must end in exactly one mark"
    let labelled = newMemoryTape()
    doAssert not copySegd(next, newDeviceSink(labelled)).isFatal
    doAssert labelled.joined == nextLabel & recordBytes
    doAssert labelled.layout == @[nextLabel.len] & recordBlocks

  block emptySegd:
    let path = tmp / "empty.sgd"
    for bytes in [newSeq[byte](), label]:
      writeBytes(path, bytes)
      let tape = newMemoryTape()
      let log = copySegd(path, newDeviceSink(tape), tapeMarkPerRecord = false)
      doAssert log.has("contains no shots", sevFatal),
        "input with no shots must be fatal"
      doAssert tape.len == 0,
        "input with no shots must not put a mark or label on the tape"

    writeBytes(path, recordBytes[0 .. 0])
    let tape = newMemoryTape()
    let log = copySegd(path, newDeviceSink(tape))
    doAssert log.count(sevFatal) == 1 and log.codeCount(dcTruncated) == 1 and
      not log.has("contains no shots", sevFatal) and tape.len == 0,
      "a fatal reader diagnostic must explain why the first shot could not be read"

  block segdRev2Trailer:
    let path = tmp / "trailer21.sgd"
    let opts = SegdConvertOptions(revision: SegdRevision(major: 2, minor: 1))
    let converted = convertSegdRevision(record, path, opts)
    doAssert not converted.isFatal, $converted
    var bytes = readBytes(path)
    var gh2 = readSegd(path, headersOnly = true).records[0].record.gh2.get
    doAssert gh2.revisionMajor == 2 and gh2.revisionMinor == 1
    gh2.generalTrailerBlocks = 2
    bytes[SegdBlockSize ..< 2 * SegdBlockSize] = @(gh2.encoded)
    bytes.add SegdTrailerBlock(trailerNumber: 1, channelType: 0xC).encoded
    bytes.add SegdTrailerBlock(trailerNumber: 2, channelType: 0xC).encoded
    writeBytes(path, bytes)
    let tape = newMemoryTape()
    let log = copySegd(path, newDeviceSink(tape))
    doAssert not log.isFatal and tape.joined == bytes and tape.layout == segdBlocks(
      path
    ) and tape.layout[^2] == 2 * SegdBlockSize,
      "the two Rev 2.1 trailer blocks must form one tape block before the mark"

  block segdMarkChoices:
    let perShot = newMemoryTape()
    let log = copySegd(many, newDeviceSink(perShot))
    doAssert not log.isFatal, $log
    doAssert perShot.joined == readBytes(many),
      "labelled multi-shot SEG-D bytes changed"
    doAssert perShot.layout == @[label.len] & shotBlocks & recordBlocks,
      "expected label, shot headers, trace blocks, trailer, and one mark per shot"

    let perFile = newMemoryTape()
    let sink = newDeviceSink(perFile)
    doAssert not copySegd(many, sink, tapeMarkPerRecord = false).isFatal
    doAssert perFile.joined == readBytes(many)
    doAssert perFile.layout == @[label.len] & shotBlocks[0 ..^ 2] & recordBlocks,
      "file mode must write exactly one mark after all shots"
    doAssert not copySegd(next, sink, tapeMarkPerRecord = false, includeLabel = false).isFatal
    doAssert perFile.joined == label & shotBytes & recordBytes & recordBytes,
      "second file's label must be omitted"
    doAssert perFile.layout ==
      @[label.len] & shotBlocks[0 ..^ 2] & recordBlocks & recordBlocks
    sink.writeTapeMark()
    doAssert perFile.layout[^2 ..^ 1] == @[0, 0]

  block fullMemoryTape:
    let tape = newMemoryTape()
    tape.capacity = label.len + shotBytes.len + recordBlocks[0]
    let sink = newDeviceSink(tape)
    try:
      discard copySegd(many, sink)
      doAssert false, "a full tape must raise IOError"
    except IOError as e:
      doAssert "end of medium" in e.msg
    doAssert tape.layout == @[label.len] & shotBlocks & @[recordBlocks[0]] and
      sink.fileIndex == 1, "the full tape must have marks only for whole shots"

  block cutSegd:
    let tape = newMemoryTape()
    let cut = tmp / "cut.sgd"
    writeBytes(cut, recordBytes & shotBytes[0 ..^ 2])
    let log = copySegd(cut, newDeviceSink(tape))
    doAssert log.codeCount(dcTruncated) == 1 and log.count(sevFatal) == 1,
      "cut SEG-D trailer must be diagnosed"
    doAssert tape.joined == recordBytes & shotBytes[0 ..^ (SegdBlockSize + 1)],
      "a cut trailer must not be written"
    doAssert tape.layout == recordBlocks & shotBlocks[0 ..^ 3],
      "a cut shot must not get a mark"
    let fileMode = newMemoryTape()
    let fileLog = copySegd(cut, newDeviceSink(fileMode), tapeMarkPerRecord = false)
    doAssert fileLog.count(sevFatal) == 1 and 0 notin fileMode.layout,
      "a cut SEG-D file must stop at its first fatal diagnostic and get no mark"

  block segdLayoutErrors:
    let fixed = @(
      SegdStorageUnitLabel(
        storageUnitSeqNum: "1",
        revision: "SD2.0",
        structure: "FIXREC",
        bindingEdition: "B2",
        maxBlockSize: 128,
      ).encoded
    )
    let toc = toBytes(TocIdentifier & align("0", TocHeaderSize - TocIdentifier.len))
    var mux = recordBytes[0 ..< recordBlocks[0]]
    mux[2] = 0
    mux[3] = 0x58
    mux.add [0xFF'u8, 0xFF, 0xFF, 0x01, 0, 0, 0, 0]
    mux.add newSeq[byte](muxBytes(58, 1))
    for (bytes, expected) in [
      (fixed & recordBytes, "FIXREC"),
      (mux, "multiplexed"),
      (toc & recordBytes, "between tape blocks"),
    ]:
      let tape = newMemoryTape()
      let path = tmp / "layout.sgd"
      writeBytes(path, bytes)
      let log = copySegd(path, newDeviceSink(tape))
      doAssert log.has(expected, sevFatal) and tape.len == 0,
        "unsupported SEG-D layout was written or misdiagnosed: " & expected

    let path = tmp / "after.sgd"
    writeBytes(path, recordBytes & toc)
    let tape = newMemoryTape()
    let log = copySegd(path, newDeviceSink(tape), tapeMarkPerRecord = false)
    doAssert log.has("after the last tape block", sevFatal) and 0 notin tape.layout,
      "unhandled bytes after the last record must be diagnosed"

  block oversizedSegdTrailer:
    var bytes = shotBytes
    let length = DefaultMaxHeaderBytes + SegdBlockSize
    putNum(bytes, SegdBlockSize + 12, uint32(length div SegdBlockSize), boBig)
    let path = tmp / "oversized.sgd"
    writeBytes(path, bytes)
    block:
      let file = open(path, fmReadWriteExisting)
      defer:
        file.close()
      file.setFilePos(int64(bytes.len - SegdBlockSize + length - 1))
      file.write('\0')
    let tape = newMemoryTape()
    let log = copySegd(path, newDeviceSink(tape))
    doAssert log.has("exceeds the reader's size limit", sevFatal) and 0 notin tape.layout,
      "a skipped trailer must prevent a shot mark"

  block oversizedSegdHeader:
    let path = tmp / "oversized-header.sgd"
    let rec = readSegd(shot, headersOnly = true).records[0].record
    doAssert rec.extended.len == 0 and rec.external.len == 0
    let length = DefaultMaxHeaderBytes + SegdBlockSize
    var head = shotBytes[0 ..< shotBlocks[0]]
    var gh1 = rec.gh1
    gh1.extendedHeaderBlocks = BcdAllF
    var gh2 = rec.gh2Rev3
    gh2.extExtendedHeaderBlocks = uint32(length div SegdBlockSize)
    head[0 ..< SegdBlockSize] = @(gh1.encoded)
    head[SegdBlockSize ..< 2 * SegdBlockSize] = @(gh2.encoded)
    writeBytes(path, head)
    block:
      let file = open(path, fmReadWriteExisting)
      defer:
        file.close()
      file.setFilePos(int64(head.len) + length)
      file.write(readFile(shot)[head.len ..^ 1])
    let tape = newMemoryTape()
    let log = copySegd(path, newDeviceSink(tape))
    doAssert log.has("exceeds the reader's size limit", sevFatal) and tape.len == 0,
      "a skipped extended header must leave the tape empty"
    doAssert log[0].severity < sevFatal and log[log.len - 1].severity == sevFatal,
      "SEG-D reader diagnostics must precede the copy fatal"

  block cancelSegd:
    let large = tmp / "large.sgd"
    let count = int(ProgressStep) div shotBytes.len + 1
    var b: seq[byte]
    for _ in 0 .. count:
      b.add shotBytes
    writeBytes(large, b)
    let tape = newMemoryTape()
    let log = copySegd(large, newDeviceSink(tape), progress = cancelAt(ProgressStep))
    doAssert log.codeCount(dcCancelled) == 1 and log.isFatal,
      "SEG-D cancellation must be diagnosed"
    doAssert tape.joined == b[0 ..< count * shotBytes.len],
      "cancel must stop between whole shots"
    doAssert tape.layout.len == count * shotBlocks.len and tape.layout[^1] == 0

  block cancelSegdAtEnd:
    let tape = newMemoryTape()
    let log = copySegd(
      record,
      newDeviceSink(tape),
      tapeMarkPerRecord = false,
      progress = proc(done, total: int64): bool =
        done != total,
    )
    doAssert log.codeCount(dcCancelled) == 1 and 0 notin tape.layout,
      "end callback must be able to cancel the SEG-D file mark"

  block cancelWithinSegdShot:
    let path = tmp / "long-shot.sgd"
    makeSegdWithTrailer(shot, path, longTraces = true)
    let longBlocks = segdBlocks(path)
    let longBytes = readBytes(path)
    let firstTraceEnd = int64(longBlocks[0]) + longBlocks[1]
    writeBytes(path, longBytes & recordBytes)
    for perShot in [true, false]:
      let tape = newMemoryTape()
      var ticks: seq[int64] = @[]
      let progress: Progress = proc(done, total: int64): bool =
        ticks.add done
        done < ProgressStep
      let log = copySegd(
        path, newDeviceSink(tape), tapeMarkPerRecord = perShot, progress = progress
      )
      doAssert ticks.len >= 2 and ticks[1] == firstTraceEnd,
        "progress must reach the callback at a trace boundary inside the first shot"
      doAssert log.codeCount(dcCancelled) == 1 and log.isFatal and
        tape.joined == longBytes,
        "a mid-shot cancellation must stop after the first whole shot"
      doAssert tape.layout == (if perShot: longBlocks else: longBlocks[0 ..^ 2]),
        "a cancelled shot gets its shot mark in shot mode only"
      doAssert ticks == @[0'i64, firstTraceEnd],
        "no progress calls after cancellation is requested"
      doAssert log[log.len - 1].loc.file == path,
        "cancellation must name the SEG-D source"

  let survey = tmp / "survey.sgy"
  makeSegyWithTrailer(demoDir() / "survey.sgy", survey)
  let surveyBytes = readBytes(survey)
  let y = readSegy(survey, headersOnly = true)
  let yLabel = y.file.tapeLabel.len
  let extCount = y.file.extended.recordCount
  let trailers = y.file.trailer.recordCount
  let traceBytes = int(y.traces[1].offset - y.traces[0].offset)
  let headerBlocks =
    @[yLabel, TextHeaderSize, BinaryHeaderSize] & repeat(TextHeaderSize, extCount)
  let yBlocks =
    headerBlocks & repeat(traceBytes, y.traces.len) & repeat(TextHeaderSize, trailers) &
    @[0]
  doAssert yLabel == TapeLabelSize and extCount > 0 and trailers > 0

  block segyBlocks:
    let tape = newMemoryTape()
    let sink = newDeviceSink(tape)
    let log = copySegy(survey, sink)
    doAssert not log.isFatal, $log
    doAssert tape.joined == surveyBytes,
      "SEG-Y bytes must include extended headers and trailers"
    doAssert tape.layout == yBlocks,
      "SEG-Y must use one block per header, trace and trailer record"
    doAssert not copySegy(survey, sink, includeLabel = false).isFatal
    doAssert tape.joined == surveyBytes & surveyBytes[yLabel ..^ 1],
      "second SEG-Y label must be omitted"
    doAssert tape.layout == yBlocks & yBlocks[1 ..^ 1]

  block cutSegy:
    let cut = tmp / "cut.sgy"
    writeBytes(cut, surveyBytes[0 ..< int(y.traces[1].offset) + traceBytes - 1])
    let tape = newMemoryTape()
    let log = copySegy(cut, newDeviceSink(tape))
    doAssert log.codeCount(dcTruncated) == 1 and log.count(sevFatal) == 1,
      "a cut SEG-Y trace must stop at its first fatal diagnostic"
    doAssert tape.layout == headerBlocks & @[traceBytes],
      "a cut trace or file mark was written"
    doAssert tape.joined == surveyBytes[0 ..< int(y.traces[1].offset)]

  block missingSegyHeadersOrTrailer:
    let cut = tmp / "missing.sgy"
    writeBytes(cut, surveyBytes[0 ..< yLabel + TextHeaderSize + BinaryHeaderSize - 1])
    let firstTape = newMemoryTape()
    let first = copySegy(cut, newDeviceSink(firstTape))
    doAssert first.isFatal and firstTape.len == 0,
      "a cut binary header must prevent all writing"

    let trailerStart = surveyBytes.len - trailers * TextHeaderSize
    writeBytes(cut, surveyBytes[0 ..< trailerStart])
    let secondTape = newMemoryTape()
    let second = copySegy(cut, newDeviceSink(secondTape))
    doAssert second.isFatal and 0 notin secondTape.layout,
      "a missing trailer must prevent a mark"

  block missingDeclaredSegyTrace:
    let cut = tmp / "missing-trace.sgy"
    var bytes = surveyBytes[0 ..< int(y.traces[^1].offset)]
    putNum(bytes, yLabel + 3513 - 1, uint64(y.traces.len), y.file.byteOrder)
    putNum(bytes, yLabel + 3529 - 1, 0'i32, y.file.byteOrder)
    writeBytes(cut, bytes)
    let tape = newMemoryTape()
    let log = copySegy(cut, newDeviceSink(tape))
    doAssert log.has("before its declared trace or trailer count", sevFatal) and
      tape.joined == bytes and 0 notin tape.layout,
      "a missing declared trace must prevent a mark"
    doAssert log.has("the binary header declares", sevWarning) and
      log[log.len - 1].severity == sevFatal,
      "SEG-Y reader diagnostics must precede the copy fatal"

  block sinkExceptions:
    let formatFailure = (ref SegFormatError)(msg: "sink block limit", offset: 123)
    let cancelFailure = newException(SegCancelledError, "sink cancelled its own write")
    for failure in [
      (ref CatchableError)(formatFailure), (ref CatchableError)(cancelFailure)
    ]:
      for onMark in [false, true]:
        for (path, segd, perShot) in [
          (record, true, true), (record, true, false), (survey, false, false)
        ]:
          let sink = FailingSink(failure: failure, failOnMark: onMark)
          try:
            if segd:
              discard copySegd(path, sink, tapeMarkPerRecord = perShot)
            else:
              discard copySegy(path, sink)
            doAssert false, "the sink exception must reach the caller"
          except CatchableError as e:
            doAssert e == failure, "the caller must receive the original sink exception"

  block cancelSegy:
    let tape = newMemoryTape()
    let log = copySegy(survey, newDeviceSink(tape), progress = cancelAt(ProgressStep))
    doAssert log.codeCount(dcCancelled) == 1 and log.isFatal,
      "SEG-Y cancellation must be diagnosed"
    doAssert log[log.len - 1].loc.file == survey,
      "cancellation must name the SEG-Y source"
    var traces = 0
    while y.traces[traces].offset < ProgressStep:
      inc traces
    doAssert tape.layout == headerBlocks & repeat(traceBytes, traces),
      "cancel must stop between whole SEG-Y traces without a mark"
    doAssert tape.joined == surveyBytes[0 ..< int(y.traces[traces].offset)]

  block cancelSegyMetadata:
    let path = tmp / "long.sgy"
    makeSegyWithTrailer(demoDir() / "survey.sgy", path, longMetadata = true)
    let file = readSegy(path, headersOnly = true)
    let trailerAt = file.traces[0].offset + traceBytes
    let size = getFileSize(path)
    for (stop, expected) in [
      (0'i64, "before the label"),
      (ProgressStep, "in the extended text"),
      (trailerAt + ProgressStep div 2, "in the trailer"),
      (size, "at file end"),
    ]:
      let tape = newMemoryTape()
      let log = copySegy(path, newDeviceSink(tape), progress = cancelAt(stop))
      doAssert log.codeCount(dcCancelled) == 1 and 0 notin tape.layout,
        "cancellation must prevent a SEG-Y mark " & expected
      if stop < size:
        doAssert tape.joined.len < size,
          "copy passed the cancellation boundary " & expected
      if stop == 0:
        doAssert tape.len == 0, "initial cancellation must prevent the label"

  when defined(linux) and not defined(parseSegNoMapGuard) and
      not defined(parseSegUnmapped):
    block cutDuringCopy:
      let path = tmp / "shrinks.sgy"
      writeBytes(path, surveyBytes)
      let tape = newMemoryTape()
      let log = copySegy(
        path,
        newDeviceSink(tape),
        progress = proc(done, total: int64): bool =
          try:
            writeFile(path, "")
            true
          except IOError:
            false,
      )
      doAssert log.codeCount(dcTruncated) > 0 and tape.len == 0,
        "a short device block read must leave the sink untouched"

  block copiesToImage:
    let path = tmp / "out.tap"
    let sink = openTapeImageSink(path)
    doAssert not copySegy(survey, sink).isFatal
    sink.writeTapeMark()
    sink.close()
    let src = openTapeImageSource(path)
    defer:
      src.close()
    var buf, bytes: seq[byte]
    for n in yBlocks[0 ..^ 2]:
      doAssert src.readRecord(buf) == rkData and buf.len == n
      bytes.add buf
    doAssert src.readRecord(buf) == rkTapeMark
    doAssert src.readRecord(buf) == rkEndOfData
    doAssert bytes == surveyBytes, "image records must round-trip byte for byte"

    let dPath = tmp / "segd.tap"
    let dSink = openTapeImageSink(dPath)
    doAssert not copySegd(many, dSink, tapeMarkPerRecord = false).isFatal
    dSink.close()
    let dSrc = openTapeImageSource(dPath)
    defer:
      dSrc.close()
    bytes.setLen 0
    let blocks = @[label.len] & shotBlocks[0 ..^ 2] & recordBlocks[0 ..^ 2]
    for n in blocks:
      doAssert dSrc.readRecord(buf) == rkData and buf.len == n
      bytes.add buf
    doAssert dSrc.readRecord(buf) == rkTapeMark
    doAssert dSrc.readRecord(buf) == rkEndOfData
    doAssert bytes == readBytes(many),
      "SEG-D image records must round-trip byte for byte"

when isMainModule:
  main()
