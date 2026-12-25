## SEG-D Rev 3 to Rev 2: the delay that only a trace's Timestamp block (0x42)
## states becomes the start time of its channel set, or its loss is a warning.
##
## Seen to fail first: before the conversion asked the scan, the Rev 2 set of
## `one_delay_becomes_the_set_start` started at 0 ms (t0Ms 0.0), and nothing
## but the info line on dropped blocks was logged in the other blocks.

import std/[assertions, math, options, os, strutils]

import parseSEG

import parseSEG/io/[memsink, memsource]

import ./utils/testutils

const
  ShotUs = 1_474_994_765_504_000'i64
  DtUs = 1000
  Ns = 4

type Start = object
  # One trace: its Timestamp and its shot, in µs after the record's time zero.
  stampUs: int64
  shotUs: int64
  stated = true ## An Additional Source Info block states the shot.
  stamped = true
  word: float64
  skew: uint8

proc record(sets: openArray[seq[Start]], setStartUs = 0'i32, setEndUs = 0'i32,
    ns = Ns, minor = 0'u8): SegdRecordData =
  ## A Rev 3 record with one channel set per entry of `sets`.
  var r = SegdRecord(layout: slRev3, format: some(sd8058),
    revision: SegdRevision(major: 3, minor: minor))
  r.gh1 = SegdGeneralHeader1(fileNumber: 5, formatCode: 8058, year: 26,
    additionalGhBlocks: 2, julianDay: 311, hour: 12, manufacturerCode: 50,
    baseScanInterval16: 16, recordType: 8, recordLength: BcdAllF, scanTypesPerRecord: 1,
    channelSetsPerScanType: sets.len)
  r.gh2Rev3 = SegdGeneralHeader2Rev3(extFileNumber: 5, revisionMajor: 3,
    revisionMinor: minor, extRecordLength: uint32(DtUs * ns), blockType: 2)
  r.gh3 = SegdGeneralHeader3(timeZero: ShotUs, blockType: 3)
  var st = SegdScanType(layout: slRev3)
  let vals = newSeq[float32](ns)
  for i, traces in sets:
    st.descriptorsRev3.add SegdChannelSetDescriptorRev3(scanTypeNumber: 1,
      channelSetNumber: uint16(i + 1), channelType: 0x10, startTime: setStartUs,
      endTime: setEndUs, numSamples: uint32(ns), descaleMultiplier: 1.0,
      channelsInSet: uint32(traces.len), samplingInterval: DtUs, arrayForming: 1,
      verticalStack: 1, traceHeaderExtensions: 3, blockType1: 0x30, blockType2: 0x31,
      blockType3: 0x32)
    for s in traces:
      var t = SegdTrace(layout: slRev3, index: result.traces.len, numSamples: ns,
        channelSet: i)
      t.header = SegdTraceHeader(fileNumber: 5, scanTypeNumber: 1, channelSetNumber: i + 1,
        traceNumber: result.traces.len + 1, traceHeaderExtensions: 3, sampleSkew: s.skew,
        firstTimingWord: s.word)
      t.ext1Rev3 = some SegdTraceHeaderExt1Rev3(receiverLineNumber: 7,
        receiverPointNumber: 1, numSamples: uint32(ns), sensorType: 2, blockType: 0x40)
      # A block of another type stands where a trace leaves one of the two out.
      let sensor = @(SegdSensorInfo(blockType: 0x41).encoded)
      t.extensions =
        if s.stamped:
          @(SegdTimestampHeader(timeZeroOfData: ShotUs + s.stampUs, blockType: 0x42).encoded)
        else: sensor
      t.extensions.add(
        if s.stated:
          @(SegdAdditionalSourceInfo(time: ShotUs + s.shotUs, sourceStatus: 1,
            blockType: 0x20).encoded)
        else: sensor)
      t.samples = newSeq[byte](dataBytes(sd8058, ns))
      encodeSamples(sd8058, vals, t.samples)
      result.traces.add t
  r.scanTypes = @[st]
  computeRev3Sizes(r, result.traces)
  r.traceCount = result.traces.len
  result.record = r

proc bytes(records: varargs[SegdRecordData]): seq[byte] =
  let sink = openMemSink("in.sgd")
  let log = writeSegd(sink, SegdData(records: @records))
  doAssert log.count(sevError) + log.count(sevFatal) == 0, $log
  sink.takeBytes()

proc start(us: int64, shotUs = 0'i64): Start = Start(stampUs: shotUs + us, shotUs: shotUs)

proc main*() =
  block scan_learns_the_stated_start:
    # Seen to fail: without the test that the starts are equal the second set
    # says 8000; without the test for a Timestamp the last set says 0.
    let unstamped = Start(stamped: false, stated: false)
    let scan = scanSegdRecords(openMemorySource(bytes(record([
      @[start(4000), start(4000, shotUs = 60_000_000)], # each after its own shot
      @[start(4000), start(8000)],
      @[Start(stampUs: 4000, stated: false), start(4000)],
      @[Start(stampUs: 4000, word: 1.0, skew: 128)],
      @[unstamped, unstamped],
      @[start(4000), unstamped]])), "in.sgd"))
    doAssert scan.len == 1 and scan[0].setStartsUs.len == 1
    let starts = scan[0].setStartsUs[0]
    doAssert starts.len == 6
    doAssert starts[0] == 4000, $starts
    doAssert starts[1].isNaN, "traces that differ: " & $starts
    doAssert starts[2].isNaN, "a trace without a stated shot: " & $starts
    doAssert starts[3] == 4000, "timing word and skew stay in the header: " & $starts
    doAssert starts[4].isNaN, "no Timestamp in the set: " & $starts
    doAssert starts[5].isNaN, "an unstamped trace starts at 0: " & $starts
    doAssert scan[0].setSamples == @[@[Ns, Ns, Ns, Ns, Ns, Ns]]

when isMainModule: main()
