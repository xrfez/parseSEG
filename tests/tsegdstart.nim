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

proc record(
    sets: openArray[seq[Start]],
    setStartUs = 0'i32,
    setEndUs = 0'i32,
    ns = Ns,
    dtUs = DtUs,
    minor = 0'u8,
): SegdRecordData =
  ## A Rev 3 record with one channel set per entry of `sets`.
  var r = SegdRecord(
    layout: slRev3, format: some(sd8058), revision: SegdRevision(major: 3, minor: minor)
  )
  r.gh1 = SegdGeneralHeader1(
    fileNumber: 5,
    formatCode: 8058,
    year: 26,
    additionalGhBlocks: 2,
    julianDay: 311,
    hour: 12,
    manufacturerCode: 50,
    baseScanInterval16: 16,
    recordType: 8,
    recordLength: BcdAllF,
    scanTypesPerRecord: 1,
    channelSetsPerScanType: sets.len,
  )
  r.gh2Rev3 = SegdGeneralHeader2Rev3(
    extFileNumber: 5,
    revisionMajor: 3,
    revisionMinor: minor,
    extRecordLength: uint32(dtUs * ns),
    blockType: 2,
  )
  r.gh3 = SegdGeneralHeader3(timeZero: ShotUs, blockType: 3)
  var st = SegdScanType(layout: slRev3)
  let vals = newSeq[float32](ns)
  for i, traces in sets:
    st.descriptorsRev3.add SegdChannelSetDescriptorRev3(
      scanTypeNumber: 1,
      channelSetNumber: uint16(i + 1),
      channelType: 0x10,
      startTime: setStartUs,
      endTime: setEndUs,
      numSamples: uint32(ns),
      descaleMultiplier: 1.0,
      channelsInSet: uint32(traces.len),
      samplingInterval: uint32(dtUs),
      arrayForming: 1,
      verticalStack: 1,
      traceHeaderExtensions: 3,
      blockType1: 0x30,
      blockType2: 0x31,
      blockType3: 0x32,
    )
    for s in traces:
      var t = SegdTrace(
        layout: slRev3, index: result.traces.len, numSamples: ns, channelSet: i
      )
      t.header = SegdTraceHeader(
        fileNumber: 5,
        scanTypeNumber: 1,
        channelSetNumber: i + 1,
        traceNumber: result.traces.len + 1,
        traceHeaderExtensions: 3,
        sampleSkew: s.skew,
        firstTimingWord: s.word,
      )
      t.ext1Rev3 = some SegdTraceHeaderExt1Rev3(
        receiverLineNumber: 7,
        receiverPointNumber: 1,
        numSamples: uint32(ns),
        sensorType: 2,
        blockType: 0x40,
      )
      # A block of another type stands where a trace leaves one of the two out.
      let sensor = @(SegdSensorInfo(blockType: 0x41).encoded)
      t.extensions =
        if s.stamped:
          @(
            SegdTimestampHeader(timeZeroOfData: ShotUs + s.stampUs, blockType: 0x42).encoded
          )
        else:
          sensor
      t.extensions.add(
        if s.stated:
          @(
            SegdAdditionalSourceInfo(
              time: ShotUs + s.shotUs, sourceStatus: 1, blockType: 0x20
            ).encoded
          )
        else:
          sensor
      )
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

proc rev(major, minor: int): SegdConvertOptions =
  SegdConvertOptions(revision: SegdRevision(major: uint8(major), minor: uint8(minor)))

proc warnings(log: DiagLog): seq[string] =
  for d in log.items:
    if d.severity > sevInfo:
      result.add d.msg

proc oneWarning(log: DiagLog, count: int, reason: string) =
  # One line for the reason, with the count, what is lost, and why.
  let w = log.warnings
  doAssert w.len == 1, $log
  doAssert w[0].startsWith(
    $count & " traces do not keep the start time that their Timestamp"
  ), w[0]
  doAssert reason in w[0], w[0]
  doAssert log.count(sevWarning) == 1, $log
  doAssert log.has("type 0x42 (timestamp) have no Rev 2 place", sevInfo), $log

proc delays(path: string): seq[float64] =
  var f = openSeismic(path, keys = true)
  doAssert f.log.count(sevWarning) + f.log.count(sevError) == 0, $f.log
  for i in 0 ..< f.len:
    result.add f.traceKeys(i).t0Ms
  f.close()

proc start(us: int64, shotUs = 0'i64): Start =
  Start(stampUs: shotUs + us, shotUs: shotUs)

proc main*() =
  block scan_learns_the_stated_start:
    # Seen to fail: without the test that the starts are equal the second set
    # says 8000; without the test for a Timestamp the last set says 0.
    let unstamped = Start(stamped: false, stated: false)
    let scan = scanSegdRecords(
      openMemorySource(
        bytes(
          record(
            [
              @[start(4000), start(4000, shotUs = 60_000_000)],
                # each after its own shot
              @[start(4000), start(8000)],
              @[Start(stampUs: 4000, stated: false), start(4000)],
              @[Start(stampUs: 4000, word: 1.0, skew: 128)],
              @[unstamped, unstamped],
              @[start(4000), unstamped],
            ]
          )
        ),
        "in.sgd",
      )
    )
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
    let stated = scanSegdRecords(
      openMemorySource(
        bytes(record([@[start(0), start(9000)]], setStartUs = 6000, setEndUs = 10_000)),
        "in.sgd",
      )
    )
    doAssert stated[0].setStartsUs == @[@[6000.0]], "a start the set states wins"

    # A Rev 2 scan states no starts. Seen to fail: without the `isRev3` test
    # where the scan adds a scan type's starts, it holds one row.
    let rev2 = openMemSink("out.sgd")
    discard convertSegdRevision(
      openMemorySource(bytes(record([@[start(4000)]])), "in.sgd"), rev2, rev(2, 1)
    )
    doAssert scanSegdRecords(openMemorySource(rev2.takeBytes(), "rev2.sgd"))[0].setStartsUs.len ==
      0

  block one_trace_start:
    var d = record([@[start(4000)]])
    doAssert d.record.traceStartUs(d.traces[0]) == 4000
    d.traces[0].channelSet = 1
    doAssert d.record.traceStartUs(d.traces[0]).isNaN, "no such channel set"
    # A Rev 2 extension that ends in 0x42 is no Timestamp.
    let r2 = SegdRecord(
      layout: slRev2,
      scanTypes:
        @[SegdScanType(layout: slRev2, descriptors: @[SegdChannelSetDescriptor()])],
    )
    var ext = newSeq[byte](SegdBlockSize)
    ext[^1] = 0x42
    doAssert r2.traceStartUs(SegdTrace(layout: slRev2, extensions: ext)) == 0

  let tmp = scratchDir("parseseg_tsegdstart")
  let src = tmp / "in.sgd"
  let dst = tmp / "out.sgd"
  proc convert(d: SegdRecordData, opts = rev(2, 1)): DiagLog =
    writeBytes(src, bytes(d))
    result = convertSegdRevision(src, dst, opts)
    doAssert not result.isFatal and result.count(sevError) == 0, $result

  block one_delay_becomes_the_set_start:
    let shots = @[start(4000), start(4000, shotUs = 60_000_000)]
    for minor in 0 .. 1:
      for source in 0 .. 1: # Rev 3.0 and 3.1
        let log = convert(record([shots], minor = uint8(source)), rev(2, minor))
        doAssert log.warnings.len == 0, $log
        doAssert log.has("type 0x42 (timestamp) have no Rev 2 place", sevInfo), $log
        doAssert delays(dst) == @[4.0, 4.0], $delays(dst)
        let d = readSegd(dst).records[0].record.scanTypes[0].descriptors[0]
        doAssert d.startTimeMs == 4.0 and d.endTimeMs == 8.0, $d
        let back = tmp / "back.sgd"
        let log3 = convertSegdRevision(dst, back, rev(3, 0))
        doAssert log3.warnings.len == 0, $log3
        doAssert delays(back) == @[4.0, 4.0], $delays(back)
        let d3 = readSegd(back).records[0].record.scanTypes[0].descriptorsRev3[0]
        doAssert d3.startTime == 4000 and d3.endTime == 8000, $d3
    # `convertFile` takes the same way.
    writeBytes(src, bytes(record([shots])))
    let log = convertFile(src, dst, ConvertOptions(target: skSegd, segd: rev(2, 1)))
    doAssert log.warnings.len == 0, $log
    doAssert delays(dst) == @[4.0, 4.0], $delays(dst)

  block sets_and_records_have_their_own_start:
    let one = record([@[start(0)], @[start(6000), start(6000)]])
    let two = record([@[start(2_000_000)], @[start(8000), start(8000)]])
    writeBytes(src, bytes(one, two))
    let log = convertSegdRevision(src, dst, rev(2, 1))
    doAssert log.warnings.len == 0, $log
    doAssert delays(dst) == @[0.0, 6.0, 6.0, 2000.0, 8.0, 8.0], $delays(dst)
    # The set at 0 gets its end as well.
    let d = readSegd(dst).records[0].record.scanTypes[0].descriptors[0]
    doAssert d.startTimeMs == 0.0 and d.endTimeMs == 4.0, $d

  block timing_word_and_skew_are_not_counted_twice:
    # Seen to fail: `traceStartUs` with the correction in it wrote 6 ms.
    let log = convert(record([@[Start(stampUs: 4000, word: 1.0, skew: 128)]]))
    doAssert log.warnings.len == 0, $log
    let r = readSegd(dst).records[0]
    doAssert r.record.scanTypes[0].descriptors[0].startTimeMs == 4.0
    doAssert r.traces[0].header.firstTimingWord == 1.0
    doAssert r.traces[0].header.sampleSkew == 128

  block a_start_the_set_states_wins:
    # Our older files state the delay in the set, beside a Timestamp of the shot.
    # Its end is kept too, here two samples short.
    var log =
      convert(record([@[start(0), start(9000)]], setStartUs = 6000, setEndUs = 8000))
    doAssert log.warnings.len == 0, $log
    doAssert delays(dst) == @[6.0, 6.0], $delays(dst)
    let d = readSegd(dst).records[0].record.scanTypes[0].descriptors[0]
    doAssert d.endTimeMs == 8.0, $d
    # Its rounding is the info note it was.
    log = convert(record([@[start(0)]], setStartUs = 6500, setEndUs = 10_500))
    doAssert log.warnings.len == 0, $log
    doAssert log.has("start and end times are rounded", sevInfo), $log

  block an_unstamped_set_stays_as_it_was:
    let unstamped = Start(stamped: false, stated: false)
    let log = convert(record([@[unstamped, unstamped]]))
    doAssert log.warnings.len == 0, $log
    let d = readSegd(dst).records[0].record.scanTypes[0].descriptors[0]
    doAssert d.startTime == 0 and d.endTime == 0, $d

  block what_is_lost_is_said:
    const Differs = "do not all start alike"
    oneWarning(convert(record([@[start(4000), start(8000)]])), 2, Differs)
    let d = readSegd(dst).records[0].record.scanTypes[0].descriptors[0]
    doAssert d.startTime == 0 and d.endTime == 0, "the set's times as they were: " & $d
    # The trace at 0 keeps its start, stamped or not.
    oneWarning(convert(record([@[start(0), start(8000)]])), 1, Differs)
    oneWarning(
      convert(record([@[Start(stamped: false, stated: false), start(8000)]])),
      1,
      Differs,
    )
    let unknown = Start(stampUs: 4000, stated: false)
    oneWarning(
      convert(record([@[unknown, unknown]])), 2, "do not state the time of their shot"
    )
    doAssert delays(dst) == @[0.0, 0.0]
    oneWarning(convert(record([@[start(-4000), start(-4000)]])), 2, "before their shot")
    doAssert delays(dst) == @[0.0, 0.0]
    # 131_070 ms is the last time Rev 2 can state: here the end, then 2 ms more.
    const last = 131_070_000 - Ns * DtUs
    var log = convert(record([@[start(last)]]))
    doAssert log.warnings.len == 0, $log
    doAssert delays(dst) == @[float64(last) / 1000]
    log = convert(record([@[start(last + 2000)]]))
    oneWarning(log, 1, "past 131 s")
    doAssert delays(dst) == @[0.0]
    # Two reasons are two lines.
    log = convert(record([@[start(4000), start(8000)], @[unknown]]))
    doAssert log.count(sevWarning) == 2, $log
    doAssert log.has("2 traces do not keep", sevWarning), $log
    doAssert log.has("1 traces do not keep", sevWarning), $log

  block a_rounded_delay_is_said:
    # As a set that states 2.5 ms itself: rounded, half a unit away from 0.
    oneWarning(
      convert(record([@[start(2500), start(2500)]])), 2, "rounded to Rev 2's 2 ms"
    )
    doAssert delays(dst) == @[2.0, 2.0], $delays(dst)
    oneWarning(convert(record([@[start(3000)]])), 1, "rounded to Rev 2's 2 ms")
    doAssert delays(dst) == @[4.0], $delays(dst)

  block a_long_stamped_set_is_still_converted:
    # 210 s from 0: its end has no Rev 2 value, so its times stay 0 and 0, and
    # the start is right. Seen to fail: without `rev2Holds` the record is skipped.
    var d = record([@[start(0)]], ns = 14_000, dtUs = 15_000)
    d.record.gh1.baseScanInterval16 = 240
    let log = convert(d)
    doAssert log.warnings.len == 0, $log
    let c = readSegd(dst).records[0].record.scanTypes[0].descriptors[0]
    doAssert c.startTime == 0 and c.endTime == 0, $c

  block the_record_is_as_long_as_the_end_of_the_data:
    # The end of the data is start plus samples times interval.
    # Seen to fail: without the raise in `toRev2` each record keeps the Rev 3
    # length (4 ms, 0 in extended recording mode, GH#1's 102.4 ms).
    proc lengths(d: SegdRecordData, minor: int): (int, uint32) =
      let log = convert(d, rev(2, minor))
      doAssert log.warnings.len == 0, $log
      let r = readSegd(dst).records[0].record
      (r.gh1.recordLength, r.gh2.get.extRecordLength)

    const last = 131_070_000 - Ns * DtUs
    for minor in 0 .. 1:
      let inSet = record([@[start(0)]], setStartUs = 4000, setEndUs = 8000)
      var long = inSet
      long.record.gh2Rev3.extRecordLength = 8000
      var stamped = record([@[start(4000)]])
      doAssert lengths(long, minor) == (BcdAllF, 8'u32)
      doAssert lengths(stamped, minor) == (BcdAllF, 8'u32), "start from the Timestamp"
      doAssert lengths(record([@[start(last)]]), minor) == (BcdAllF, 131_070'u32)
      var extended = record([@[start(4000)]])
      extended.record.gh1.recordLength = 0
      extended.record.gh2Rev3.extRecordLength = 0
      extended.record.gh3.extendedRecordingMode = 1
      doAssert lengths(extended, minor) == (BcdAllF, 8'u32), "extended recording mode"
      # GH#1 holds the length in 102.4 ms units: long enough, it stays; too
      # short, it takes the end if it can say it exactly, else GH#2 does.
      stamped.record.gh1.recordLength = 1
      stamped.record.gh2Rev3.extRecordLength = 0
      doAssert lengths(stamped, minor) == (1, 0'u32)
      # 512 ms is 5 units; 204 ms no whole number; 102_400 ms more than 999.
      for (startUs, want) in [
        (508_000'i64, (5, 0'u32)),
        (200_000'i64, (BcdAllF, 204'u32)),
        (102_396_000'i64, (BcdAllF, 102_400'u32)),
      ]:
        var short = record([@[start(startUs)]])
        short.record.gh1.recordLength = 1
        short.record.gh2Rev3.extRecordLength = 0
        doAssert lengths(short, minor) == want, $startUs
      # GH#2 holds it already: GH#1 stays `FFF`, though it could say 512 ms.
      doAssert lengths(record([@[start(508_000)]]), minor) == (BcdAllF, 512'u32)
      # The longest end of the data counts, whichever stamped set has it.
      let two = record([@[start(8000)], @[start(4000)]])
      doAssert lengths(two, minor) == (BcdAllF, 12'u32)
    # Nothing written into a set: the length stays.
    doAssert lengths(record([@[start(0)]], setStartUs = 4000, setEndUs = 8000), 1) ==
      (BcdAllF, 4'u32)
    let lost = convert(record([@[start(4000), start(8000)]]))
    doAssert lost.warnings.len == 1, $lost
    doAssert readSegd(dst).records[0].record.gh2.get.extRecordLength == 4

  block a_stamped_start_gives_the_file_of_a_start_in_the_set:
    # The rule: a record into whose set a start is written is at least as long
    # as the end of the data (start plus samples times interval, in whole ms).
    # So the whole Rev 2 file is the one that the same data gives with the start
    # stated in its channel set; that source has no Timestamp and states no
    # shot, blocks Rev 2 has no place for.
    # Seen to fail: with the length taken from the set's end after its rounding
    # to 2 ms, every odd end gave a record 1 ms longer than in-set data (3
    # samples of 1 ms from 0: 4 ms against 3). Counting the end of a set that
    # states its own start gave 26 ms against 9 in `beside`. Without the note,
    # or with the note for every stamped record, the count of notes is wrong.
    const Raised = "record lengths are raised to the end of the data"
    let unstamped = Start(stamped: false, stated: false)
    proc raisedNotes(log: DiagLog): int =
      for d in log.items:
        if d.severity == sevInfo and Raised in d.msg:
          inc result

    proc converted(d: SegdRecordData, minor: int): (seq[byte], int) =
      # The Rev 2 file by path (left in `dst`) and how often its log says that
      # lengths were raised; a stream with a scan gives both alike.
      let log = convert(d, rev(2, minor))
      result = (readBytes(dst), log.raisedNotes)
      let b = bytes(d)
      let sink = openMemSink("out.sgd")
      let onStream = convertSegdRevision(
        openMemorySource(b, "in.sgd"),
        sink,
        rev(2, minor),
        scanSegdRecords(openMemorySource(b, "in.sgd")),
      )
      doAssert sink.takeBytes() == result[0], "a stream with a scan"
      doAssert onStream.raisedNotes == result[1], $onStream

    proc lengths(path: string): (int, uint32) =
      let r = readSegd(path).records[0].record
      (r.gh1.recordLength, r.gh2.get.extRecordLength)

    var equal = 0
    for minor in 0 .. 1:
      for startUs in [0, 1000, 2500, 3000, 4000]:
        for ns in [3, 4, 5, 3001]:
          let endUs = startUs + ns * DtUs
          let endMs = int(round(endUs / 1000))
          # The sources state the end of the data, or twice it; or the stamped
          # one states what its samples take, short of an end that starts late.
          for (stampedUs, inSetUs) in [
            (endUs, endUs), (2 * endUs, 2 * endUs), (ns * DtUs, endUs)
          ]:
            let what =
              $startUs & " µs, " & $ns & " samples, a length of " & $stampedUs &
              " µs, Rev 2." & $minor
            var stamped = record([@[start(startUs)]], ns = ns)
            stamped.record.gh2Rev3.extRecordLength = uint32(stampedUs)
            var inSet = record(
              [@[unstamped]],
              setStartUs = int32(startUs),
              setEndUs = int32(endUs),
              ns = ns,
            )
            inSet.record.gh2Rev3.extRecordLength = uint32(inSetUs)
            let statedMs = int(round(stampedUs / 1000))
            let (want, unsaid) = converted(inSet, minor)
            let (got, said) = converted(stamped, minor)
            doAssert got == want, "not the file of a start in the set: " & what
            doAssert lengths(dst) == (BcdAllF, uint32(max(endMs, statedMs))), what
            doAssert unsaid == 0 and said == ord(endMs > statedMs), "the note: " & what
            inc equal
    doAssert equal == 120

    # Not the in-set file, on purpose: a length that is not stated (0), or a
    # GH#1 length short of the data, is raised for the set that gets its start
    # written, which else would end after its record. A set that states its
    # own start keeps the length its source states, as it did before.
    const EndUs = 200_000 + 5 * DtUs # an odd end, past GH#1's 102.4 ms
    for minor in 0 .. 1:
      for gh1 in [BcdAllF, 0, 1]:
        var stamped = record([@[start(200_000)]], ns = 5)
        var inSet =
          record([@[unstamped]], setStartUs = 200_000, setEndUs = EndUs, ns = 5)
        for d in [addr stamped, addr inSet]:
          d.record.gh1.recordLength = gh1
          d.record.gh2Rev3.extRecordLength = 0
        doAssert converted(stamped, minor)[1] == 1, $gh1
        doAssert lengths(dst) == (BcdAllF, uint32(EndUs div 1000)), $gh1
        doAssert converted(inSet, minor)[1] == 0, $gh1
        doAssert lengths(dst) == (gh1, 0'u32), $gh1

    # A set that states its own start does not lengthen the record, also
    # beside a stamped one: its source left the record short of it.
    proc beside(second: Start, startUs, endUs: int32): SegdRecordData =
      result = record([@[unstamped], @[second]], ns = 5)
      result.record.scanTypes[0].descriptorsRev3[0].startTime = 20_000
      result.record.scanTypes[0].descriptorsRev3[0].endTime = 25_000
      result.record.scanTypes[0].descriptorsRev3[1].startTime = startUs
      result.record.scanTypes[0].descriptorsRev3[1].endTime = endUs
      result.record.gh2Rev3.extRecordLength = 9000

    for minor in 0 .. 1:
      let want = converted(beside(unstamped, 4000, 9000), minor)
      doAssert converted(beside(start(4000), 0, 0), minor) == want,
        "a set that states its start lengthens the record"

    # Said once a conversion, however many records are raised.
    writeBytes(src, bytes(record([@[start(4000)]]), record([@[start(8000)]])))
    let log = convertSegdRevision(src, dst, rev(2, 1))
    doAssert log.warnings.len == 0 and log.raisedNotes == 1, $log

  block a_negative_timing_word_is_said:
    # Seen to fail: without the test in `traceToRev2` the header keeps the
    # signed word, 65535 ms for -1 in Rev 2's unsigned field, and nothing is said.
    let log = convert(
      record(
        [
          @[
            Start(stampUs: 4000, word: 65535.0),
            Start(stampUs: 4000, word: 65534.5),
            Start(stampUs: 4000, word: 1.0),
          ]
        ]
      )
    )
    let w = log.warnings
    doAssert w.len == 1 and w[0].startsWith(
      "2 traces have a negative first timing word"
    ), $log
    let r = readSegd(dst).records[0]
    doAssert r.traces[0].header.firstTimingWord == 0
    doAssert r.traces[1].header.firstTimingWord == 0
    doAssert r.traces[2].header.firstTimingWord == 1

  block a_stream_without_a_scan_says_it:
    let b = bytes(record([@[start(4000), start(4000), start(0)]]))
    var sink = openMemSink("out.sgd")
    oneWarning(
      convertSegdRevision(openMemorySource(b, "in.sgd"), sink, rev(2, 1)),
      2,
      "without a header scan",
    )
    # With the caller's scan the set states it.
    let same = bytes(record([@[start(4000), start(4000)]]))
    let scan = scanSegdRecords(openMemorySource(same, "in.sgd"))
    sink = openMemSink("out.sgd")
    let log =
      convertSegdRevision(openMemorySource(same, "in.sgd"), sink, rev(2, 1), scan)
    doAssert log.warnings.len == 0, $log
    writeBytes(dst, sink.takeBytes())
    doAssert delays(dst) == @[4.0, 4.0], $delays(dst)
    # A scan that does not know the set is none for it.
    let short = @[SegdRecordScan(rev2Trailer: -1, setStartsUs: @[newSeq[float64]()])]
    sink = openMemSink("out.sgd")
    let lost =
      convertSegdRevision(openMemorySource(same, "in.sgd"), sink, rev(2, 1), short)
    doAssert not lost.isFatal and lost.warnings.len == 1, $lost

  block within_rev3_stamped_sets_keep_zero_times:
    # Seen to fail: `withinRev3` without its test for start and end 0 gives
    # these sets an end of 4000.
    let sets = [@[start(4000), start(4000)], @[start(4000), start(8000)]]
    proc check(path: string, log: DiagLog) =
      doAssert log.warnings.len == 0, $log
      doAssert not log.has("set to N x dt", sevInfo), $log
      let r = readSegd(path).records[0]
      for d in r.record.scanTypes[0].descriptorsRev3:
        doAssert d.numSamples == Ns and d.startTime == 0 and d.endTime == 0, $d
      doAssert delays(path) == @[4.0, 4.0, 4.0, 8.0], $delays(path)

    for minor in 0 .. 1:
      check(dst, convert(record(sets, minor = uint8(1 - minor)), rev(3, minor)))
    # The same on a stream without a scan.
    let sink = openMemSink("out.sgd")
    let log = convertSegdRevision(
      openMemorySource(bytes(record(sets)), "in.sgd"), sink, rev(3, 1)
    )
    writeBytes(dst, sink.takeBytes())
    check(dst, log)

when isMainModule:
  main()
