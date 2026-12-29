## SEG-D Rev 3 written from `TraceKeys` (`SegdOutputOptions`).
##
## Seen to fail first, by breaking the writer and restoring it:
## - round_trip_records: channel type forced to 0x10 (status assert, line 110)
## - dead_feet_and_caller_crs: trace edit forced to 0 (same status assert)
## - metres/feet: CRS text not written (coordinateUnits assert, line 96)
## - without_coordinates: a 0,0 position block written for a missing source
##   (srcX assert, line 104)
## - refusals: the record-order check and the sample-count check removed
##   (expected ValueError, line 22)
## - depth_index_unset_is_one: depth index left 0 (reads back 0, not 1)
## - unknown_status_is_live: tsUnknown stored as trace edit 1 (reads back
##   tsDead on a seismic channel, not tsLive)
## - record_time: recording time not written (reads back NaN, and a record
##   with neither keys.time nor SegdOutputOptions.time was accepted)
## - lengths_are_n_times_dt: the window was (N - 1) x dt again (12 samples at
##   1 ms wrote 11 ms in the record length and the channel set end; the
##   2000 ms file came back as 1998 ms)
## - zero_like_override: removing the shared override check accepted integer
##   and floating zero on both the whole-record and subset paths.
##   Checking for a stated shot without a new subset time masked the zero override error.
## - orientation_clock: converting the float before rounding to UTC microseconds
##   put the orientation one second early at the 2017 leap boundary.
## - shot_out_of_range: an extreme override accepted an unrepresentable shot.
## - stamped_resize: recomputing the stamped end changed 0/0 to 0/3000.
## - subset_time: moving shots instead of refusing a new record time accepted
##   all five stamped subsets. Removing the refusal also accepts them.
## - continuous_cuts: checking after the keys were written refused trace 0
##   as stating its own shot when cutting the first of three records.
## - record_timestamps: keeping the delay in stamped descriptors gave 2500/4500.
##   Omitting the trace's description or source info broke the raw block walk.
## - record_timestamps: always writing 0x42 gave two extensions at both
##   2.5 and 0 ms. Ignoring a later trace lost both stamps. An empty
##   override probe refused timestamp.timeZeroOfData before writing.
## - timestamp_zero_override: accepting zero hid the second trace's 60 s
##   clock on reread because zero means "not set".
## - nanosecond_clocks: record zero rounded from the float `keys.time` for
##   every origin but `toFirstSample` kept the 0x42 block in 241 of 2000
##   records, and the SEG-Y converted from them had those shots 2500 us late.
## - record_clocks: f20f93f used the first trace's float time for an undated
##   trace after a Timestamp, so the record kept 0x42 and the trace started
##   one delay late.
## - leap_second_before_sample_zero: the delay taken off in GPS microseconds
##   put record zero one second off.
## - refused_keys_leave_no_state: the original early flush lost the record order,
##   and setting the source, receiver, clock and delay before validation leaked them.
## - abandon_keys: the old drop kept the traces, so all four outputs differed
##   from their controls and warned about the abandoned elevations.
## - abandon_keys_order: skipping the record number reset said record 1 followed 5.
##   Skipping the joined planner presence check raised `UnpackDefect` on a keys writer.
## - abandon_keys_written_number: comparing only with `segdRecNo` accepted record 1
##   after 1 was written and 2 dropped. Starting `segdLastRecNo` at 0 refused a first
##   record 0.

import std/[assertions, math, options, os, sequtils, strutils]

import parseSEG

import ./utils/testutils
when defined(posix):
  import ./utils/filesizelimit

proc same(a, b: float64): bool {.inline.} =
  (a.isNaN and b.isNaN) or a == b

template expect(part: string, body: untyped) =
  try:
    body
    doAssert false, "expected ValueError containing: " & part
  except ValueError as e:
    doAssert e.msg.find(part) >= 0, e.msg

const
  # 2024-03-01 06:07:08 UTC. 2024 is a leap year, so 1 March is julian day 61
  # (60 in a non-leap year). Year byte 0x24, julian-day bytes 0x00/0x61.
  ShotTime = 1_709_273_228.0

proc opts(
    n: int, dt = 1000.0, units = cuMeters, crs = "", time = ShotTime
): SegdOutputOptions =
  SegdOutputOptions(
    sampleIntervalUs: dt, numSamples: n, units: units, crsText: crs, time: time
  )

proc shot(record, channel: float64, seismic: bool): TraceKeys =
  result = initTraceKeys()
  result.record = record
  result.channel = channel
  result.intervalUs = 1000
  result.srcLine = 1
  result.srcPoint = 99.5
  result.srcIndex = 1
  result.srcX = 500_000
  result.srcY = 6_000_000
  result.srcZ = 12.5
  if seismic:
    result.rcvLine = 100
    result.rcvPoint = 200 + channel
    result.rcvIndex = 1
    result.rcvX = 506_000 + 50 * channel
    result.rcvY = 6_008_000
    result.rcvZ = 10
    result.status = tsLive
    result.component = 2
    result.sensorType = 2
  else:
    result.status = tsAuxiliary

proc samples(n: int, seed: float32): seq[float32] =
  result = newSeq[float32](n)
  for i in 0 ..< n:
    result[i] = seed + float32(i) * 0.25'f32 - 1.5'f32

proc openOut(path: string, o: SegdOutputOptions): SeismicWriter =
  openSeismicWriter(path, o)

const SubsetRow = [1'f32, 2]

proc subsetTimeGather*(
    minor: uint8, named: openArray[bool], legacy = false
): seq[byte] =
  ## A timed receiver gather for subset tests. One shot is stamped by its override.
  var o = opts(2)
  o.revision = SegdRevision(major: 3, minor: minor)
  o.receiverGather = true
  var w = openSeismicWriterBytes(o)
  for i, hasName in named:
    var k = initTraceKeys()
    k.record = 1
    k.time = ShotTime + 60 * float64(i)
    k.t0Ms = 0
    if hasName:
      k.srcLine = 7
      k.srcPoint = float64(i + 1)
    if named.len == 1:
      let stamp = utcUsToGpsUs(int64(ShotTime) * 1_000_000)
      w.writeTrace(k, SubsetRow, [headerOverride("timestamp.timeZeroOfData", stamp)])
    else:
      w.writeTrace(k, SubsetRow)
  result = w.finishBytes()
  if legacy:
    # In 0.28.0 the set kept its end time, and source info for the first shot
    # or an unnamed trace was zero. A later named shot kept its time.
    let setAt = findBlock(result, BlockTypeChannelSet1)
    result.putBeI32(setAt + 8, 2000)
    var f = openSeismicBytes(result, "gather")
    defer:
      f.close()
    for i, hasName in named:
      if i == 0 or not hasName:
        let e = f.traceEntry(i)
        let start = int(e.offset) + SegdTraceHeaderSize + SegdBlockSize
        let stop = int(e.offset) + int(e.headerBytes) - 1
        let at = findBlock(result.toOpenArray(start, stop), 0x20)
        doAssert at >= 0
        result.putBeI64(start + at, 0)

proc main*() =
  let tmp = scratchDir("parseseg_tsegdwriter")

  block abandon_keys:
    let row = [1'f32, 2]
    var failures: seq[string] = @[]
    for receiverGather in [false, true]:
      for memory in [false, true]:
        var o = opts(row.len)
        o.receiverGather = receiverGather
        let label = "receiver gather " & $receiverGather & ", memory " & $memory
        let path = tmp / "abandon.sgd"
        var control: seq[byte] = @[]
        for abandon in [false, true]:
          var w =
            if memory:
              openSeismicWriterBytes(o)
            else:
              openOut(path, o)
          if abandon:
            var lost = shot(1, 1, true)
            lost.srcPoint = 16
            lost.rcvPoint = 12
            lost.time = ShotTime - 60
            lost.t0Ms = 7
            lost.srcX = NaN
            lost.srcY = NaN
            var header: array[SegdBlockSize, byte]
            header[0] = 42
            w.writeTrace(lost, row, externalHeader = header)
            lost.channel = 2
            w.writeTrace(lost, row)
            w.abandonRecord()
            if w.len != 0:
              failures.add label & ": abandoned traces counted in len"
          w.writeTrace(shot(2, 1, true), row)
          var log: DiagLog
          let data =
            if memory:
              w.finishBytes(log)
            else:
              log = w.close()
              readBytes(path)
          if abandon:
            if data != control:
              failures.add label & ": bytes differ after abandon"
            if log.len != 0:
              failures.add label & ": " & $log
          else:
            control = data
    doAssert failures.len == 0, failures.join("\n")

  block abandon_keys_order:
    let row = [1'f32, 2]
    var w = openSeismicWriterBytes(opts(row.len))
    var first = shot(2, 1, true)
    first.rcvX = NaN
    first.rcvY = NaN
    w.writeTrace(first, row)
    w.writeTrace(shot(5, 1, true), row)
    w.abandonRecord()
    expect("record 1 follows record 2"):
      w.writeTrace(shot(1, 1, true), row)
    w.writeTrace(shot(3, 1, true), row)
    w.abandonRecord()
    w.abandonRecord()
    w.writeTrace(shot(3, 1, true), row)
    var control = openSeismicWriterBytes(opts(row.len))
    control.writeTrace(first, row)
    control.writeTrace(shot(3, 1, true), row)
    doAssert w.len == 2
    var log, controlLog: DiagLog
    doAssert w.finishBytes(log) == control.finishBytes(controlLog)
    doAssert log.len == 1 and $log == $controlLog, $log
    expect("closed"):
      w.abandonRecord()

  block abandon_keys_written_number:
    # The record kept (-1: none), the one dropped after it and the next one taken.
    let row = [1'f32, 2]
    let path = tmp / "written.sgd"
    for memory in [false, true]:
      for (kept, dropped, next) in [
        (1, 2, 2), (1, 2, 3), (0, 1, 1), (-1, 5, 3), (-1, 5, 0), (-1, 0, 0)
      ]:
        let label = $(kept, dropped, next) & ", memory " & $memory
        var control: seq[byte] = @[]
        for abandon in [false, true]:
          var w =
            if memory:
              openSeismicWriterBytes(opts(row.len))
            else:
              openOut(path, opts(row.len))
          if kept >= 0:
            w.writeTrace(shot(float64(kept), 1, true), row)
          if abandon:
            w.writeTrace(shot(float64(dropped), 1, true), row)
            w.abandonRecord()
            if kept >= 0:
              expect("written in order; record " & $kept & " follows record " & $kept):
                w.writeTrace(shot(float64(kept), 2, true), row)
              doAssert w.len == 1, label
          w.writeTrace(shot(float64(next), 1, true), row)
          let data =
            if memory:
              w.finishBytes()
            else:
              discard w.close()
              readBytes(path)
          if abandon:
            doAssert data == control, label & ": bytes differ after the refusal"
          else:
            control = data
        var f = openSeismicBytes(control, "written", keys = true)
        doAssert f.traceKeys(f.len - 1).record == float64(next), label
        f.close()

  block orientation_clock:
    # Rounding to the next UTC second also changes the GPS offset here.
    const NearMidnight = 1_483_228_799.9999995
    const NewYearUs = 1_483_228_800_000_000'i64
    var w = openSeismicWriterBytes(opts(2, units = cuUnknown))
    for i in 0 .. 2:
      var k = initTraceKeys()
      k.record = 1
      k.time = NearMidnight + float64(i)
      k.t0Ms = 2.5
      if i == 2:
        k.time += 0.0025
        k.noteRecordedTime(toFirstSample, NewYearUs + 2_002_500)
      let att = initTraceOrientation(0, 0, 0, time = if i == 1: NearMidnight else: NaN)
      w.writeTrace(k, [1'f32, 2], orientation = some(att))
    var f = openSeismicBytes(w.finishBytes(), "orientation", keys = true)
    for i, offset in [0, 0, 2_000_000]:
      let error = f.traceOrientation(i).get.timestamp - utcUsToGpsUs(NewYearUs + offset)
      doAssert error == 0, "orientation " & $i & " off by " & $error & " us"
    f.close()

  block zero_like_override:
    var w = openSeismicWriterBytes(opts(2, units = cuUnknown))
    for i in 0 .. 1:
      var k = initTraceKeys()
      k.record = 1
      k.time = ShotTime + 60 * float64(i)
      k.channel = float64(i + 10000)
      w.writeTrace(k, [1'f32, 2])
    var f = openSeismicBytes(w.finishBytes(), "stamped")
    var accepted: seq[string] = @[]
    for subset in [false, true]:
      for zero in [
        headerOverride("timestamp.timeZeroOfData", 0),
        headerOverride("timestamp.timeZeroOfData", 0.0),
      ]:
        var u = openSeismicWriterBytes(f, "zero")
        if subset:
          u.startSubset(f, [1])
        else:
          u.writeTrace(f, 0, [1'f32, 2])
        try:
          u.writeTrace(f, 1, [1'f32, 2], [zero])
          accepted.add (if subset: "subset" else: "whole")
        except ValueError as e:
          doAssert e.msg ==
            "timestamp.timeZeroOfData: zero means not set for trace channel 10001",
            e.msg
          if subset:
            u.startSubset(f, [1])
          u.writeTrace(f, 1, [1'f32, 2])
        doAssert u.finishBytes().len > 0
    f.close()
    doAssert accepted.len == 0, "accepted zero " & $accepted

  block timestamp_zero_override:
    var w = openSeismicWriterBytes(opts(2))
    var first = shot(1, 1, true)
    first.time = ShotTime
    w.writeTrace(first, [1'f32, 2])
    var second = shot(1, 2, true)
    second.time = ShotTime + 60
    expect("trace channel 2"):
      w.writeTrace(second, [1'f32, 2], [headerOverride("timestamp.timeZeroOfData", 0)])
    w.writeTrace(
      second,
      [1'f32, 2],
      [
        headerOverride(
          "timestamp.timeZeroOfData", utcUsToGpsUs(1_709_273_288_000_000'i64)
        )
      ],
    )
    doAssert w.finishBytes().len > 0

  block shot_out_of_range:
    for (stamp, delay) in [(low(int64), 2.5), (high(int64), -2.5)]:
      var w = openSeismicWriterBytes(opts(2))
      var k = initTraceKeys()
      k.record = 1
      k.t0Ms = delay
      expect("shot time"):
        w.writeTrace(k, [1'f32, 2], [headerOverride("timestamp.timeZeroOfData", stamp)])

  block record_timestamps:
    const ShotUs = 1_709_273_228_000_000'i64
    proc checkRecord(
        delayUs: int, offsets: openArray[int], stamped: bool, override = false
    ) =
      # Three general headers, one three-block descriptor per channel type,
      # then THE#1 and, when stamped, the source pair and Timestamp.
      var w = openSeismicWriterBytes(opts(2, units = cuUnknown))
      for i, offset in offsets:
        var k = initTraceKeys()
        k.record = 1
        k.time = ShotTime + float64(offset) / 1e6
        k.t0Ms = float64(delayUs) / 1000
        let ct = [sctSeismic, sctEm, sctTimeBreak][i]
        if override and i == 1:
          k.time = ShotTime
          let stamp = utcUsToGpsUs(ShotUs + offset + delayUs)
          w.writeTrace(
            k,
            [1'f32, 2],
            [headerOverride("timestamp.timeZeroOfData", stamp)],
            channelType = ct,
          )
        elif i == 1 and offset == 0:
          # The same microsecond and an unrelated override still need no stamp.
          k.time += 0.00000025
          w.writeTrace(
            k, [1'f32, 2], [headerOverride("trace.traceEdit", 0)], channelType = ct
          )
        else:
          w.writeTrace(k, [1'f32, 2], channelType = ct)
      let raw = w.finishBytes()
      let count = if stamped: 4 else: 1
      var at = (1 + offsets.len) * 3 * SegdBlockSize
      for i, offset in offsets:
        let cs = (1 + i) * 3 * SegdBlockSize
        doAssert beI32(raw, cs + 4) == (if stamped: 0 else: delayUs), "set start"
        doAssert beI32(raw, cs + 8) == (if stamped: 0 else: delayUs + 2000), "set end"
        doAssert int(raw[cs + 27]) == count, "descriptor count at delay " & $delayUs
        doAssert int(raw[at + 9]) == count
        at += SegdTraceHeaderSize + SegdBlockSize
        doAssert raw[at - 1] == 0x40
        if stamped:
          doAssert raw[at + SegdBlockSize - 1] == 0x1F
          at += SegdBlockSize
          doAssert raw[at + SegdBlockSize - 1] == 0x20
          doAssert beI64(raw, at) == utcUsToGpsUs(ShotUs + offset), "source time"
          at += SegdBlockSize
          doAssert beI64(raw, at) == utcUsToGpsUs(ShotUs + offset + delayUs)
          at += SegdBlockSize
          doAssert raw[at - 1] == 0x42
        at += dataBytes(sd8058, 2)
      doAssert at == raw.len
      var f = openSeismicBytes(raw, "times", keys = true)
      doAssert f.len == offsets.len and f.log.count(sevError) == 0
      for i, offset in offsets:
        let k = f.traceKeys(i)
        doAssert k.t0Ms == float64(delayUs) / 1000
        doAssert k.firstSampleUs.get == ShotUs + offset + delayUs
        if stamped:
          doAssert k.timeOrigin == toFirstSample
        else:
          doAssert k.timeOrigin == toRecordTimeZero and k.time == ShotTime
      f.close()

    checkRecord(2500, [0], false)
    checkRecord(0, [0], false)
    checkRecord(-2500, [0, 0], false)
    checkRecord(2500, [0, 1_000_000], true)
    checkRecord(2500, [0, 1], true)
    checkRecord(2500, [0, 1, 0], true, override = true)

  block stamped_resize:
    const Cs = 3 * SegdBlockSize
    for (stamped, start, finish) in [
      (true, 0'i32, 0'i32), (true, 2500'i32, 4500'i32), (false, 0'i32, 3000'i32)
    ]:
      var w = openSeismicWriterBytes(opts(2, units = cuUnknown))
      for offset in [0, 60]:
        var k = initTraceKeys()
        k.record = 1
        k.time =
          if stamped:
            ShotTime + float64(offset)
          else:
            ShotTime
        k.t0Ms = if stamped: 2.5 else: 0.0
        w.writeTrace(k, [1'f32, 2])
      var src = w.finishBytes()
      src.putBeI32(Cs + 4, start)
      src.putBeI32(Cs + 8, if stamped: finish else: 0)
      var f = openSeismicBytes(src, "resize")
      for subset in [false, true]:
        var u = openSeismicWriterBytes(f, "resized")
        if subset:
          u.startSubset(f, [1])
        if not subset:
          u.writeTrace(f, 0, [1'f32, 2, 3])
        u.writeTrace(f, 1, [1'f32, 2, 3])
        let raw = u.finishBytes()
        doAssert beI32(raw, Cs + 12) == 3
        doAssert beI32(raw, Cs + 4) == start
        doAssert beI32(raw, Cs + 8) == finish, "stamped end " & $beI32(raw, Cs + 8)
        var g = openSeismicBytes(raw, "resized", keys = true)
        doAssert g.len == (if subset: 1 else: 2)
        doAssert g.maxSamples == 3 and
          g.traceKeys(g.len - 1).t0Ms == (if stamped: 2.5 else: 0.0)
        g.close()
      f.close()

  block subset_time:
    let gather = subsetTimeGather(1, [false, true, false])
    let single = subsetTimeGather(1, [true])
    let legacyNamed = subsetTimeGather(0, [true, true, true], legacy = true)
    let legacyMixed = subsetTimeGather(0, [false, true, true], legacy = true)
    for (name, raw, kept, refused) in [
      ("whole gather", gather, @[0, 1, 2], 0),
      ("third shot alone", gather, @[2], 2),
      ("single shot with override", single, @[0], 0),
      ("0.28.0 named gather", legacyNamed, @[0, 1, 2], 0),
      ("0.28.0 mixed gather", legacyMixed, @[0, 1, 2], 1),
    ]:
      var f = openSeismicBytes(raw, name)
      defer:
        f.close()
      var w = openSeismicWriterBytes(f, "patched")
      w.startSubset(f, kept, SubsetPatch(time: ShotTime + 1000.25))
      for i in kept:
        if i == refused:
          expect("trace " & $i & " states its own shot"):
            w.writeTrace(f, i, SubsetRow)
          break
        w.writeTrace(f, i, SubsetRow)
      if refused != kept[0]:
        w.abandonRecord()
      w.startSubset(f, toSeq(0 ..< f.len))
      for i in 0 ..< f.len:
        w.writeTrace(f, i, SubsetRow)
      doAssert w.finishBytes() == raw,
        name & ": output must contain only the next record"

  block continuous_cuts:
    let samples = [1'f32, 2, 3, 4, 5, 6]
    var o = opts(samples.len)
    o.receiverGather = true
    var source = openSeismicWriterBytes(o)
    var k = initTraceKeys()
    k.record = 1
    k.time = ShotTime
    let stamp = utcUsToGpsUs(int64(ShotTime) * 1_000_000)
    source.writeTrace(k, samples, [headerOverride("timestamp.timeZeroOfData", stamp)])
    var raw = source.finishBytes()
    block:
      var f = openSeismicBytes(raw, "stamped recording")
      defer:
        f.close()
      let e = f.traceEntry(0)
      let start = int(e.offset) + SegdTraceHeaderSize + SegdBlockSize
      let stop = int(e.offset) + int(e.headerBytes) - 1
      let at = findBlock(raw.toOpenArray(start, stop), 0x20)
      doAssert at >= 0
      raw.putBeI64(start + at, 0) # The recording did not state a shot.
    var f = openSeismicBytes(raw, "continuous recording")
    defer:
      f.close()
    var w = openSeismicWriterBytes(f, "three cuts")
    for i in 0 .. 2:
      let time = ShotTime + float64(2 * i) / 1000
      k.srcLine = 9
      k.srcPoint = float64(33 + i)
      w.startSubset(f, [0], SubsetPatch(fileNumber: i + 1, time: time))
      w.writeTrace(f, 0, samples.toOpenArray(2 * i, 2 * i + 1), k)
    var g = openSeismicBytes(w.finishBytes(), "three cuts", keys = true)
    defer:
      g.close()
    doAssert g.len == 3 and g.recordCount == 3
    let data = g.readTraces(0 .. 2, float32)
    for i in 0 .. 2:
      let keys = g.traceKeys(i)
      doAssert keys.record == float64(i + 1)
      doAssert keys.srcLine == 9 and keys.srcPoint == float64(33 + i)
      doAssert keys.firstSampleUs.get == int64(ShotTime) * 1_000_000 + 2000 * i
      doAssert keys.t0Ms == 0
      doAssert data[i, 0] == samples[2 * i] and data[i, 1] == samples[2 * i + 1]

  block nanosecond_clocks:
    # Shots on a clock finer than a microsecond, one trace each, 2.5 ms delay.
    # The counts step through a microsecond's fractions, the half included.
    let segy = tmp / "clock.sgy"
    let segd = tmp / "clock.sgd"
    let back = tmp / "clock_back.sgy"
    const Shots = 2000
    var y = openSeismicWriter(segy, SegyOutputOptions(measurementSystem: 1))
    for i in 0 ..< Shots:
      var k = initTraceKeys()
      k.record = float64(i + 1)
      k.channel = 1
      k.intervalUs = 1000
      k.time = ShotTime + float64(i)
      k.t0Ms = 2.5
      y.writeTrace(
        k, [1'f32, 2], [headerOverride("ext1.nanoseconds", 123_456_000 + i * 49_983)]
      )
    discard y.close()
    var src = openSeismic(segy, keys = true)
    doAssert src.len == Shots
    var w = openOut(segd, opts(2, units = cuUnknown))
    for i in 0 ..< Shots:
      doAssert src.traceKeys(i).timeOrigin == toHeaderSubsec
      w.writeTrace(src.traceKeys(i), [1'f32, 2])
    discard w.close()
    var d = openSeismic(segd, keys = true)
    doAssert d.len == Shots and d.log.count(sevError) == 0
    var stamped = 0
    for i in 0 ..< Shots:
      doAssert d.traceKeys(i).firstSampleUs == src.traceKeys(i).firstSampleUs
      if d.traceKeys(i).timeOrigin == toFirstSample:
        inc stamped
    doAssert stamped == 0, $stamped & " of " & $Shots & " records hold a 0x42 block"
    # Two 3-block headers, then the trace header, THE#1 and the samples: no more.
    doAssert getFileSize(segd) ==
      Shots *
      (6 * SegdBlockSize + SegdTraceHeaderSize + SegdBlockSize + dataBytes(sd8058, 2))
    d.close()
    doAssert convertFile(segd, back).count(sevError) == 0
    var b = openSeismic(back, keys = true)
    doAssert b.len == Shots
    for i in 0 ..< Shots:
      let ns = 123_456_000'i64 + i * 49_983
      let want = (int64(ShotTime) + i) * 1_000_000 + int64(round(float64(ns) / 1000))
      let got = b.traceKeys(i)
      doAssert got.t0Ms == 2.5
      doAssert got.firstSampleUs.get == want + 2500,
        "shot " & $i & " is " & $(got.firstSampleUs.get - want - 2500) & " us late"
    b.close()
    src.close()

  block record_clocks:
    type SecondClock = enum
      copied
      undated
      copiedFloat
      unknownDelay
      otherSet

    proc timedKeys(
        origin: TimeOrigin, time: float64, clockUs: int64, delayUs: int
    ): TraceKeys =
      result = initTraceKeys()
      result.time = time
      result.t0Ms = float64(delayUs) / 1000
      result.noteRecordedTime(origin, clockUs)

    const DelayUs = 2500
    const OtherDelayUs = -5000
    for start in [1_130_000_000.0, 1_433_139_628.0, 2_285_128_828.0]: # 2005, 2015, 2042
      let fallback = start + 0.123_456_7
      for origin in TimeOrigin:
        for mode in SecondClock:
          var w = openSeismicWriterBytes(opts(2, units = cuUnknown, time = fallback))
          var zeros: seq[int64] = @[]
          var delays: seq[array[2, int]] = @[]
          let sameSet = mode notin {unknownDelay, otherSet}
          let ct = if sameSet: sctSeismic else: sctEm
          let headerBytes = (if sameSet: 6 else: 9) * SegdBlockSize
          let plainBytes =
            headerBytes +
            2 * (SegdTraceHeaderSize + SegdBlockSize + dataBytes(sd8058, 2))
          for i in 0 ..< 400:
            let useOptions = origin == toNone and mode == undated and i == 0
            let clock = fallback + float64(i) * 1.000_123_456_7
            let seconds = floor(clock)
            # File keys keep the exact fraction, even if scaling the entire
            # float to microseconds would round that fraction differently.
            let zeroUs =
              case origin
              of toNone:
                int64(round(clock * 1e6))
              of toHeaderSeconds:
                int64(seconds) * 1_000_000
              else:
                int64(seconds) * 1_000_000 + int64(round((clock - seconds) * 1e6))
            let firstDelay = if mode == unknownDelay and i mod 2 == 0: 0 else: DelayUs
            let secondDelay =
              case mode
              of unknownDelay: 0
              of otherSet: OtherDelayUs
              else: firstDelay
            let firstTime =
              case origin
              of toFirstSample:
                clock + float64(firstDelay) / 1e6
              of toHeaderSeconds:
                seconds
              else:
                clock
            let firstClock =
              if origin == toFirstSample:
                zeroUs + firstDelay
              else:
                zeroUs
            var first = timedKeys(origin, firstTime, firstClock, firstDelay)
            if firstDelay == 0:
              first.t0Ms = NaN
            if useOptions:
              first.time = NaN
            var second = first
            case mode
            of copied:
              discard
            of copiedFloat:
              second = timedKeys(toNone, first.time, 0, secondDelay)
            of undated:
              second.time = NaN
            of unknownDelay, otherSet:
              let secondTime =
                if origin == toFirstSample:
                  clock + float64(secondDelay) / 1e6
                else:
                  firstTime
              let secondClock =
                if origin == toFirstSample:
                  zeroUs + secondDelay
                else:
                  zeroUs
              second = timedKeys(origin, secondTime, secondClock, secondDelay)
              if mode == unknownDelay:
                second.t0Ms = NaN
            first.record = float64(i + 1)
            second.record = first.record
            w.writeTrace(first, [1'f32, 2])
            w.writeTrace(second, [1'f32, 2], channelType = ct)
            zeros.add zeroUs
            delays.add [firstDelay, secondDelay]
          let raw = w.finishBytes()
          let label = $origin & " / " & $mode & " / " & $start
          var f = openSeismicBytes(raw, "clock", keys = true)
          doAssert f.len == 2 * zeros.len and f.log.count(sevError) == 0, label
          for i, zeroUs in zeros:
            let label = label & " record " & $(i + 1)
            doAssert f.index.segdRecords[i].gh3.timeZero == utcUsToGpsUs(zeroUs),
              label & ": wrong GH#3 zero"
            for j, delayUs in delays[i]:
              let got = f.traceKeys(2 * i + j)
              doAssert got.t0Ms == float64(delayUs) / 1000, label & ": wrong delay"
              doAssert got.firstSampleUs.get == zeroUs + delayUs,
                label & ": wrong sample 0 for trace " & $(j + 1)
            doAssert f.traceKeys(2 * i).timeOrigin == toRecordTimeZero and
              f.traceKeys(2 * i + 1).timeOrigin == toRecordTimeZero,
              label & ": unexpected 0x42 block"
          doAssert raw.len == zeros.len * plainBytes,
            label & ": unexpected header bytes"
          f.close()

  block distinct_exact_clocks:
    const ZeroUs = 1_709_273_228_123_456'i64
    const DelayUs = 2500
    # Two nanosecond clocks around a rounding midpoint can share one float.
    const Clock = 1_709_273_228.123_456_5
    var w = openSeismicWriterBytes(opts(2, units = cuUnknown))
    for offset in 0 .. 1:
      var k = initTraceKeys()
      k.record = 1
      k.time = Clock
      k.t0Ms = 2.5
      k.noteRecordedTime(toHeaderSubsec, ZeroUs + offset)
      w.writeTrace(k, [1'f32, 2])
    let raw = w.finishBytes()
    var at = 6 * SegdBlockSize
    for offset in 0 .. 1:
      doAssert raw[at + 9] == 4, "exact clocks 1 us apart must keep both stamps"
      at += SegdTraceHeaderSize + 2 * SegdBlockSize
      doAssert beI64(raw, at) == utcUsToGpsUs(ZeroUs + offset)
      at += SegdBlockSize
      doAssert raw[at + SegdBlockSize - 1] == 0x42
      doAssert beI64(raw, at) == utcUsToGpsUs(ZeroUs + DelayUs + offset)
      at += SegdBlockSize + dataBytes(sd8058, 2)
    doAssert at == raw.len

  block leap_second_before_sample_zero:
    # The second inserted before 2017-01-01 lies between record zero and sample
    # 0. The set start (the delay) cannot hold it, so the Timestamp stays, and
    # record zero is the clock the keys gave.
    const NewYearUs = 1_483_228_800_000_000'i64
    for (zeroUs, delayUs) in [(NewYearUs - 1000, 2500), (NewYearUs + 1000, -2500)]:
      for known in [false, true]:
        var k = initTraceKeys()
        k.record = 1
        k.time = float64(zeroUs) / 1e6
        k.t0Ms = float64(delayUs) / 1000
        if known:
          k.noteRecordedTime(toRecordTimeZero, zeroUs)
        var w = openSeismicWriterBytes(opts(2, units = cuUnknown))
        w.writeTrace(k, [1'f32, 2])
        var f = openSeismicBytes(w.finishBytes(), "leap", keys = true)
        let got = f.traceKeys(0)
        doAssert f.index.segdRecords[0].gh3.timeZero == utcUsToGpsUs(zeroUs),
          "record zero is off by " &
            $(f.index.segdRecords[0].gh3.timeZero - utcUsToGpsUs(zeroUs)) & " us"
        doAssert got.timeOrigin == toFirstSample
        doAssert got.t0Ms == float64(delayUs) / 1000
        doAssert got.firstSampleUs.get == zeroUs + delayUs
        f.close()

  block round_trip_records:
    # Two records: seismic, a dead seismic trace, time break and a reference
    # sweep, with coordinates; then a record with stations and no coordinates.
    let path = tmp / "shots.sgd"
    var w = openOut(path, opts(4))
    var rows: seq[seq[float32]]
    var keys: seq[TraceKeys]
    var types: seq[SegdChannelType]
    var dead = shot(2, 2, true)
    dead.status = tsDead
    let plan = [
      (shot(2, 1, true), sctSeismic),
      (dead, sctSeismic),
      (shot(2, 1, false), sctTimeBreak),
      (shot(2, 1, false), sctSourceRefSweep),
      (shot(7, 1, true), sctSeismic),
    ]
    # Record 7: stations only, no coordinates.
    var bare = plan[4][0]
    bare.srcX = NaN
    bare.srcY = NaN
    bare.srcZ = NaN
    bare.rcvX = NaN
    bare.rcvY = NaN
    bare.rcvZ = NaN
    for i, item in plan:
      var k = item[0]
      if i == 4:
        k = bare
      let row = samples(4, float32(i + 1))
      w.writeTrace(k, row, channelType = item[1])
      keys.add k
      rows.add row
      types.add item[1]
    doAssert w.len == 5
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.kind == skSegd and f.len == 5 and f.recordCount == 2
    doAssert f.summary.coordinateUnits == cuMeters and f.summary.crsFormat == ctP1_11
    doAssert f.crsText.find("HC,1,6,1,metre") >= 0
    doAssert f.summary.formatCode == 8058 and f.summary.sampleIntervalUs == 1000
    for i, k in keys:
      let g = f.traceKeys(i)
      doAssert same(g.record, k.record) and same(g.channel, k.channel)
      doAssert same(g.srcLine, k.srcLine) and same(g.srcPoint, k.srcPoint)
      doAssert g.srcIndex == k.srcIndex
      doAssert same(g.srcX, k.srcX) and same(g.srcY, k.srcY) and same(g.srcZ, k.srcZ)
      doAssert same(g.rcvLine, k.rcvLine) and same(g.rcvPoint, k.rcvPoint)
      doAssert same(g.rcvX, k.rcvX) and same(g.rcvY, k.rcvY) and same(g.rcvZ, k.rcvZ)
      let want =
        if types[i] == sctSeismic and k.status == tsDead:
          tsDead
        elif types[i] == sctSeismic:
          tsLive
        else:
          tsAuxiliary
      doAssert g.status == want
      doAssert int(f.traceEntry(i).channelType) == ord(types[i])
      if k.component != 0:
        doAssert g.component == k.component
      let y = f.readTraces(i .. i)
      for j in 0 ..< 4:
        doAssert y[0, j] == rows[i][j]
    # Channel sets: seismic, time break, reference sweep in record 0; seismic in record 1.
    var got: seq[int]
    for c in f.channelSets:
      got.add c.channelType
    doAssert got == @[0x10, 0x20, 0x96, 0x10]
    f.close()

  block dead_feet_and_caller_crs:
    let path = tmp / "feet.sgd"
    let crs =
      "((SEG: Location Data ver 3.0))\nLocation Data Stanza ID = 1\nCRS name = local\n"
    var w = openOut(path, opts(2, units = cuFeet, crs = crs))
    var k = shot(1, 1, true)
    k.status = tsDead
    w.writeTrace(k, @[1'f32, -2])
    discard w.close()
    var f = openSeismic(path, keys = true)
    # A Location Data stanza is not P1/11: the reader does not take units from it.
    doAssert f.summary.coordinateUnits == cuUnknown and f.summary.crsFormat == ctStanza
    doAssert f.crsText.startsWith("((SEG: Location Data ver 3.0))")
    doAssert f.traceKeys(0).status == tsDead
    doAssert f.traceField(0, "trace.traceEdit").toFloat == 1
    f.close()
    let metres = tmp / "metres.sgd"
    var m = openOut(metres, opts(2))
    var live = shot(3, 1, true)
    m.writeTrace(live, @[4'f32, 5])
    discard m.close()
    var g = openSeismic(metres)
    doAssert g.summary.coordinateUnits == cuMeters and g.crsText.find("metre") >= 0
    g.close()

  block without_coordinates:
    let path = tmp / "nostation.sgd"
    var w = openOut(path, opts(3))
    var k = initTraceKeys()
    k.record = 9
    k.channel = 1
    k.intervalUs = 1000
    k.status = tsLive
    w.writeTrace(k, @[0'f32, 1, -1])
    discard w.close()
    var f = openSeismic(path, keys = true)
    let t = f.traceKeys(0)
    doAssert t.srcX.isNaN and t.srcY.isNaN and t.rcvX.isNaN and t.rcvY.isNaN
    doAssert t.srcZ.isNaN and t.rcvZ.isNaN and t.srcLine.isNaN and t.rcvLine.isNaN
    doAssert t.offset.isNaN and t.status == tsLive
    f.close()

  block same_keys_both_formats:
    # One shot, the same keys and samples, as SEG-Y and as SEG-D.
    var f = openSeismic(demoDir() / "shot.sgd", keys = true)
    let n = int(f.traceEntry(0).numSamples)
    let x = f.readTraces(0 ..< f.len)
    let types = [sctTimeBreak, sctSourceRefPilot, sctUpHole, sctSeismic, sctSeismic]
    var row = newSeq[float32](n)
    var y = openSeismicWriter(tmp / "shot.sgy", SegyOutputOptions())
    var d = openOut(tmp / "shot.sgd", opts(n))
    for i in 0 ..< f.len:
      let k = f.traceKeys(i)
      for j in 0 ..< n:
        row[j] = x[i, j]
      y.writeTrace(k, row)
      d.writeTrace(k, row, channelType = types[i])
    discard y.close()
    discard d.close()
    var g = openSeismic(tmp / "shot.sgd", keys = true)
    doAssert g.len == f.len and g.recordCount == 1
    for i in 0 ..< f.len:
      let a = f.traceKeys(i)
      let b = g.traceKeys(i)
      doAssert same(a.record, b.record) and same(a.channel, b.channel)
      doAssert same(a.srcLine, b.srcLine) and same(a.srcPoint, b.srcPoint)
      doAssert same(a.srcX, b.srcX) and same(a.srcY, b.srcY) and same(a.srcZ, b.srcZ)
      doAssert same(a.rcvLine, b.rcvLine) and same(a.rcvPoint, b.rcvPoint)
      doAssert same(a.rcvX, b.rcvX) and same(a.rcvY, b.rcvY) and same(a.rcvZ, b.rcvZ)
      doAssert b.status == a.status
      doAssert int(g.traceEntry(i).channelType) == ord(types[i])
      let z = g.readTraces(i .. i)
      for j in 0 ..< n:
        doAssert z[0, j] == x[i, j]
    var sy = openSeismic(tmp / "shot.sgy", keys = true)
    doAssert sy.kind == skSegy and sy.len == f.len
    doAssert sy.traceKeys(3).rcvX == f.traceKeys(3).rcvX
    sy.close()
    g.close()
    f.close()

  block auto_channel_and_gap:
    let path = tmp / "auto.sgd"
    var w = openOut(path, opts(1, dt = 500))
    var a = initTraceKeys()
    a.record = 1
    a.intervalUs = 500
    a.status = tsLive
    var b = a
    b.record = 4 # a gap is allowed
    w.writeTrace(a, @[1'f32])
    w.writeTrace(a, @[2'f32])
    w.writeTrace(b, @[3'f32])
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.traceKeys(0).channel == 1 and f.traceKeys(1).channel == 2
    doAssert f.traceKeys(2).record == 4 and f.traceKeys(2).channel == 1
    doAssert f.summary.sampleIntervalUs == 500
    f.close()

  block refusals:
    let path = tmp / "bad.sgd"
    expect("3.0 or 3.1"):
      discard openOut(
        path,
        SegdOutputOptions(
          revision: SegdRevision(major: 2, minor: 0),
          sampleIntervalUs: 1000,
          numSamples: 4,
        ),
      )
    expect("not defined in Rev"):
      discard openOut(
        path,
        SegdOutputOptions(
          revision: SegdRevision(major: 3, minor: 0),
          format: sd9058,
          sampleIntervalUs: 1000,
          numSamples: 4,
        ),
      )
    expect("whole number of microseconds"):
      discard openOut(path, SegdOutputOptions(sampleIntervalUs: 1000.5, numSamples: 4))
    expect("at least 1"):
      discard openOut(path, SegdOutputOptions(sampleIntervalUs: 1000, numSamples: 0))
    expect("groups of 4"):
      discard openOut(
        path, SegdOutputOptions(format: sd8015, sampleIntervalUs: 1000, numSamples: 2)
      )
    expect("metres or feet"):
      discard openOut(
        path, SegdOutputOptions(sampleIntervalUs: 1000, numSamples: 1, units: cuDegrees)
      )
    var w = openOut(path, opts(4))
    let row = samples(4, 1)
    var k = shot(3, 1, true)
    w.writeTrace(k, row)
    var back = k
    back.record = 1
    expect("written in order"):
      w.writeTrace(back, row)
    doAssert w.len == 1 # the refused trace was not kept
    var other = samples(2, 1)
    expect("one sample count"):
      w.writeTrace(k, other)
    var aux = shot(3, 2, false)
    aux.status = tsLive
    expect("reads back as auxiliary"):
      w.writeTrace(aux, row, channelType = sctTimeBreak)
    var seis = shot(3, 3, true)
    seis.status = tsAuxiliary
    expect("auxiliary SEG-D channel type"):
      w.writeTrace(seis, row)
    var half = shot(3, 4, true)
    half.rcvPoint = NaN
    expect("both a line and a point"):
      w.writeTrace(half, row)
    var otherSrc = shot(3, 5, true)
    otherSrc.srcPoint = 10
    expect("one source"):
      w.writeTrace(otherSrc, row)
    var late = shot(3, 6, true)
    late.t0Ms = 12
    expect("one start time"):
      w.writeTrace(late, row)
    var drift = shot(3, 7, true)
    drift.intervalUs = 2000
    expect("sample interval"):
      w.writeTrace(drift, row)
    # Still usable after the refusals.
    w.writeTrace(shot(3, 8, true), row)
    w.writeTrace(shot(8, 1, true), row) # a later record
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.len == 3 and f.traceKeys(0).record == 3 and f.traceKeys(2).record == 8
    f.close()
    var empty = openOut(tmp / "empty.sgd", opts(1))
    expect("no traces"):
      discard empty.close()
    doAssert not fileExists(tmp / "empty.sgd")
    block:
      var dropped = openOut(tmp / "dropped.sgd", opts(1))
      dropped.writeTrace(shot(1, 1, true), @[1'f32])
    doAssert not fileExists(tmp / "dropped.sgd")
    var closed = openOut(tmp / "closed.sgd", opts(1))
    closed.writeTrace(shot(1, 1, true), @[1'f32])
    discard closed.close()
    expect("closed"):
      closed.writeTrace(shot(1, 1, true), @[1'f32])

  block refused_keys_leave_no_state:
    type Refusal = enum
      badSourceOverride
      badReceiverOverride
      badFirstClock
      badCount
      badSamples
      badRecord
      badOrder
      badInterval
      fractionalInterval
      badSeismicStatus
      badAuxStatus
      infiniteX
      noCrs
      badChannel
      duplicateChannel
      badStart
      badEnd
      partialStation
      largeStation
      badReceiverIndex
      badSourceIndex
      otherSource
      otherReceiver
      otherDelay
      missingTime
      badTime
      badRotation
      badNorthFlag
      infiniteAttitudeTime
      largeAttitudeTime
      badExternalSize
      otherExternalBytes
      otherExternalSize

    let row = [1'f32, 2]
    let attitude = some(initTraceOrientation(0.1'f32, 0, 0))
    var header, otherHeader: array[SegdBlockSize, byte]
    header[0] = 1
    otherHeader[0] = 2
    for fault in Refusal:
      var o = opts(2)
      o.format = sd8036
      o.receiverGather = fault in {badReceiverOverride, otherReceiver}
      let buffered =
        fault notin {badSourceOverride, badReceiverOverride, badFirstClock, missingTime}
      var first = shot(5, 1, true)
      first.t0Ms = 6
      if fault == badSourceOverride:
        first = initTraceKeys()
        first.record = 2
      if fault == noCrs:
        o.units = cuUnknown
        first.srcX = NaN
        first.srcY = NaN
        first.rcvX = NaN
        first.rcvY = NaN
      if fault == missingTime:
        o.time = NaN
        first.time = ShotTime

      for onDisk in [false, true]:
        let path = tmp / "refused_keys.sgd"
        var expected: seq[byte] = @[]
        for withRefusal in [false, true]:
          var w =
            if onDisk:
              openSeismicWriter(path, o)
            else:
              openSeismicWriterBytes(o)
          template put(
              k, x: untyped,
              h: untyped = [],
              ov: untyped = [],
              att: untyped = attitude,
              ct: untyped = sctSeismic,
          ) =
            if onDisk:
              w.writeTrace(k, x, ov, ct, att, h)
            else:
              w.writeTrace(k, x.mapIt(float64(it)), ov, ct, att, h)

          if buffered:
            put(first, row, header)
          if withRefusal:
            var bad = first
            bad.record = 6
            bad.channel = 1
            var data = @row
            var ext = @otherHeader
            var overrides: seq[HeaderOverride] = @[]
            var att = attitude.get
            var ct = sctSeismic
            let message =
              case fault
              of badSourceOverride, badReceiverOverride:
                bad.record = 1
                bad.srcLine = 88
                bad.srcPoint = 99
                if fault == badReceiverOverride:
                  bad.rcvPoint = 42
                overrides = @[headerOverride("trace.nope", 1)]
                "trace.nope"
              of badFirstClock:
                bad.t0Ms = 5
                bad.time = ShotTime + 60
                overrides = @[headerOverride("timestamp.timeZeroOfData", low(int64))]
                "shot time does not fit"
              of badCount:
                data.setLen(1)
                "one sample count"
              of badSamples:
                data[0] = Inf
                "8036"
              of badRecord:
                bad.record = 5.5
                "no SEG-D file number"
              of badOrder:
                bad.record = 4
                "written in order"
              of badInterval:
                bad.intervalUs = 2000
                "the keys' sample interval"
              of fractionalInterval:
                bad.intervalUs = 1000.5
                "the keys' sample interval"
              of badSeismicStatus:
                bad.status = tsAuxiliary
                "auxiliary SEG-D channel type"
              of badAuxStatus:
                ct = sctTimeBreak
                "reads back as auxiliary"
              of infiniteX:
                bad.srcX = Inf
                "source X is infinite"
              of noCrs:
                bad.srcX = 1
                bad.srcY = 2
                "coordinates need a CRS"
              of badChannel:
                bad.channel = 0
                "is not a SEG-D trace number"
              of duplicateChannel:
                bad.record = first.record
                ext = @header
                "already used"
              of badStart:
                bad.t0Ms = 2_147_484
                "does not fit a SEG-D Rev 3 channel set"
              of badEnd:
                bad.t0Ms = 2_147_483
                "channel set end time"
              of partialStation:
                bad.rcvPoint = NaN
                "both a line and a point"
              of largeStation:
                bad.srcLine = 8_388_608
                "does not fit a SEG-D Rev 3 field"
              of badReceiverIndex:
                bad.rcvIndex = 128
                "receiver point index"
              of badSourceIndex:
                bad.srcIndex = -1
                "source point index"
              of otherSource, otherReceiver, otherDelay:
                bad.record = first.record
                bad.channel = 2
                ext = @header
                case fault
                of otherSource:
                  bad.srcPoint = 5
                  "one source"
                of otherReceiver:
                  bad.rcvPoint = 5
                  "different receiver"
                else:
                  bad.t0Ms = 5
                  "one start time"
              of missingTime:
                bad.time = NaN
                "has no recording time"
              of badTime:
                bad.time = 1e10
                "1950-2049"
              of badRotation:
                att.rotationX = NaN
                "rotationX is not a finite rotation"
              of badNorthFlag:
                att.rotationNorthApplied = true
                "rotationNorthApplied is set"
              of infiniteAttitudeTime:
                att.time = Inf
                "orientation time is not finite"
              of largeAttitudeTime:
                att.time = 1e14
                "orientation time does not fit"
              of badExternalSize:
                ext.setLen(1)
                "whole 32-byte blocks"
              of otherExternalBytes, otherExternalSize:
                bad.record = first.record
                bad.channel = 2
                if fault == otherExternalSize:
                  ext.add header
                "the external header differs"
            let count = w.len
            if fault == badSamples:
              doAssertRaises SegFormatError:
                put(bad, data, ext, overrides, some(att), ct)
            else:
              expect(message):
                put(bad, data, ext, overrides, some(att), ct)
            doAssert w.len == count, $fault
            for _, state in fieldPairs(w):
              doAssert state.segdHaveRec == buffered,
                "a refused trace flushed the record: " & $fault
            if fault == badInterval:
              bad = first
              bad.record = 4
              expect("written in order"):
                put(bad, row)
          var next = first
          next.channel = NaN
          put(next, row, header)
          for _, state in fieldPairs(w):
            doAssert state.segdSetT0.len == 1, "the channel set has one stored delay"
          next.record = 6
          next.channel = 1
          next.t0Ms = 7
          next.time = ShotTime + 120
          next.srcPoint = 12
          next.srcLine = 3
          next.rcvPoint = 37
          next.rcvLine = 4
          put(next, row, otherHeader)
          let actual =
            if onDisk:
              discard w.close()
              readBytes(path)
            else:
              w.finishBytes()
          if withRefusal:
            doAssert actual == expected, "a refused trace changed output: " & $fault
          else:
            expected = actual

  block channel_numbers_unique:
    # A trace number is unique in its channel set. Without the refusal, two
    # traces numbered 1 both read back as 1. And the automatic number advanced
    # even for an explicit one, so channel 2 then NaN read back as 2 and 2.
    let path = tmp / "channels.sgd"
    var w = openOut(path, opts(1))
    let row = samples(1, 1)
    w.writeTrace(shot(4, 1, true), row)
    expect("already used"):
      w.writeTrace(shot(4, 1, true), row)
    discard w.close()
    let auto = tmp / "auto_channels.sgd"
    var a = openOut(auto, opts(1))
    a.writeTrace(shot(1, 2, true), row)
    var nan = shot(1, 2, true)
    nan.channel = NaN
    a.writeTrace(nan, row) # the lowest number not yet used in the set: 1
    var explicit = shot(1, 1, true)
    expect("already used"):
      a.writeTrace(explicit, row) # 1 was given to the NaN trace
    discard a.close()
    var f = openSeismic(auto, keys = true)
    doAssert f.len == 2 and f.traceKeys(0).channel == 2 and f.traceKeys(1).channel == 1
    f.close()

  when defined(posix):
    block failed_keys_flush_discards_writer:
      let path = tmp / "failed_keys_flush.sgd"
      # The trace must exceed the disk sink's 1 MiB buffer to fail in writeTrace.
      let row = samples(270_000, 1)
      var w = openOut(path, opts(row.len))
      w.writeTrace(shot(5, 1, true), row)
      var bad = shot(6, 1, true)
      bad.intervalUs = 2000
      withStdioOutsideLimit:
        withFileSizeLimit(0):
          expect("sample interval"):
            w.writeTrace(bad, row)
          doAssertRaises IOError:
            w.writeTrace(shot(6, 1, true), row)
      expect("closed"):
        w.writeTrace(shot(6, 1, true), row)
      doAssert not fileExists(path)

  block window_fits_channel_set:
    # A channel set's end time is int32 microseconds: start + (samples - 1) *
    # interval. Without the refusal, 2.2 million samples at 1000 µs (a window
    # of 2 200 s) wrote an end time of 0 while the samples were written.
    let path = tmp / "window.sgd"
    var w = openOut(path, opts(2_200_000))
    expect("does not fit"):
      w.writeTrace(shot(1, 1, true), samples(2_200_000, 1))
    expect("no traces"):
      discard w.close() # nothing was written: the output is discarded
    doAssert not fileExists(path)
    # The start time may be negative, and the end time must still fit.
    var late = shot(2, 1, true)
    late.t0Ms = 2_147_483 # 2 147 483 000 µs: the start fits, the end does not
    var v = openOut(tmp / "late.sgd", opts(3))
    expect("does not fit"):
      v.writeTrace(late, samples(3, 1))
    expect("no traces"):
      discard v.close()
    late.t0Ms = 2_147_481 # two samples of 1 ms end at 2 147 483 000 µs
    var u = openOut(tmp / "end.sgd", opts(2))
    u.writeTrace(late, samples(2, 1))
    discard u.close()
    var f = openSeismic(tmp / "end.sgd", keys = true)
    doAssert f.channelSets[0].endTimeMs == 2_147_483.0
    f.close()
    # A window longer than the field's 2^32 - 1 µs is refused when the writer opens.
    expect("longer than"):
      discard openOut(
        tmp / "huge.sgd",
        SegdOutputOptions(sampleIntervalUs: 1000, numSamples: 5_000_000),
      )
    doAssert not fileExists(tmp / "huge.sgd")

  block infinite_coordinates:
    # NaN is an unknown coordinate; an infinite one is refused. Without the
    # refusal, srcX = Inf was written as a position, and the reader then
    # dropped the whole tuple, reading every coordinate of it back as NaN.
    let path = tmp / "inf.sgd"
    var w = openOut(path, opts(1))
    var k = shot(1, 1, true)
    k.srcX = Inf
    expect("infinite"):
      w.writeTrace(k, samples(1, 1))
    var z = shot(1, 2, true)
    z.rcvZ = -Inf
    expect("infinite"):
      w.writeTrace(z, samples(1, 1))
    w.writeTrace(shot(1, 3, true), samples(1, 1))
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.len == 1 and f.traceKeys(0).channel == 3
    doAssert f.traceKeys(0).srcX == 500_000 and f.traceKeys(0).srcY == 6_000_000
    f.close()

  block descriptor_description_is_spaces:
    # The channel set descriptor's 27-byte description is text, and the
    # standard requires spaces. Without the fill it was 0x00 bytes, which a
    # strict reader rejects. This reader drops NULs and logs nothing.
    let path = tmp / "descr.sgd"
    var w = openOut(path, opts(2))
    w.writeTrace(shot(1, 1, true), samples(2, 1))
    w.writeTrace(shot(1, 2, false), samples(2, 2), channelType = sctTimeBreak)
    discard w.close()
    var f = openSeismic(path, keys = true)
    let descs = f.index.segdRecords[0].scanTypes[0].descriptorsRev3
    doAssert descs.len == 2
    for d in descs:
      for ch in d.description:
        doAssert ch == ' ', "description holds " & $ord(ch)
    f.close()

  block lengths_are_n_times_dt:
    # Rev 3 5.3.2: TE = TF + NS x SR, so 12 samples at 1 ms are 12 ms, in the
    # extended record length and in the channel set's end time.
    var w = openOut(tmp / "len12.sgd", opts(12))
    w.writeTrace(shot(1, 1, true), samples(12, 1))
    discard w.close()
    var f = openSeismic(tmp / "len12.sgd", keys = true)
    doAssert f.index.segdRecords[0].gh2Rev3.extRecordLength == 12_000
    doAssert f.channelSets[0].endTimeMs == 12.0 and f.summary.recordLengthMs == 12.0
    f.close()
    # 1000 samples at 2 ms (a 2000 ms header) through SEG-D, SEG-Y and SEG-D.
    let k2 = block:
      var k = shot(1, 1, true)
      k.intervalUs = 2000
      k
    var a = openOut(tmp / "len2000.sgd", opts(1000, dt = 2000))
    a.writeTrace(k2, samples(1000, 1))
    discard a.close()
    var d1 = openSeismic(tmp / "len2000.sgd", keys = true)
    doAssert d1.summary.recordLengthMs == 2000.0 and d1.summary.samplesPerTrace == 1000
    var y = openSeismicWriter(tmp / "len2000.sgy", SegyOutputOptions())
    y.writeTrace(d1.traceKeys(0), samples(1000, 1))
    discard y.close()
    d1.close()
    var ys = openSeismic(tmp / "len2000.sgy", keys = true)
    doAssert ys.summary.samplesPerTrace == 1000
    var b = openOut(
      tmp / "len2000b.sgd",
      opts(ys.summary.samplesPerTrace, dt = ys.summary.sampleIntervalUs),
    )
    b.writeTrace(k2, samples(1000, 1)) # the SEG-Y keys carry no source line
    discard b.close()
    ys.close()
    var d2 = openSeismic(tmp / "len2000b.sgd", keys = true)
    doAssert d2.index.segdRecords[0].gh2Rev3.extRecordLength == 2_000_000
    doAssert d2.channelSets[0].endTimeMs == 2000.0
    d2.close()

  block record_length_covers_a_late_start:
    # A set starting at 100 ms with 12 samples at 1 ms ends at 112 ms, and the
    # record length is at least that (it was 12 ms).
    var late = shot(1, 1, true)
    late.t0Ms = 100
    var w = openOut(tmp / "late100.sgd", opts(12))
    w.writeTrace(late, samples(12, 1))
    discard w.close()
    var f = openSeismic(tmp / "late100.sgd", keys = true)
    doAssert f.index.segdRecords[0].gh2Rev3.extRecordLength == 112_000
    doAssert f.channelSets[0].endTimeMs == 112.0
    f.close()

  block base_scan_interval_short_field:
    # General Header #1's base scan interval is a short field only for 1, 2, 4
    # ... 128 sixteenths of a millisecond (125 µs to 8 ms in steps that double,
    # 62.5 µs for 1). Other intervals are 0xFF, with the µs value in General
    # Header #2. Without that, 2500 µs wrote 40 in the short field; the reader
    # read the interval from the channel set, so it did not notice.
    for (dt, short) in [
      (2500.0, 0xFF'u8),
      (3000.0, 0xFF'u8),
      (10000.0, 0xFF'u8),
      (2000.0, 32'u8),
      (4000.0, 64'u8),
    ]:
      let path = tmp / ("scan" & $int(dt) & ".sgd")
      var w = openOut(path, opts(2, dt = dt))
      var k = shot(1, 1, true)
      k.intervalUs = dt
      w.writeTrace(k, samples(2, 1))
      discard w.close()
      var f = openSeismic(path, keys = true)
      doAssert f.index.segdRecords[0].gh1.baseScanInterval16 == short, "interval " & $dt
      doAssert f.summary.sampleIntervalUs == dt, "interval " & $dt
      f.close()

  block elevation_without_xy_warns_once:
    # An elevation is written in a position block, which needs its X and Y, so
    # an elevation with none is not written (the reader gives NaN). Without the
    # warning, nothing said so; the SEG-2 writer warns for the same case, once
    # per file. Here three traces each lose their receiver elevation.
    let path = tmp / "elev.sgd"
    var w = openOut(path, opts(1))
    for ch in 1 .. 3:
      var k = shot(1, float64(ch), true)
      k.rcvX = NaN
      k.rcvY = NaN
      k.rcvZ = 15
      w.writeTrace(k, samples(1, 1))
    let log = w.close()
    var warnings = 0
    for d in log:
      if d.msg.find("elevation") >= 0:
        doAssert d.severity == sevWarning
        inc warnings
    doAssert warnings == 1, "warnings about elevations: " & $warnings
    var f = openSeismic(path, keys = true)
    doAssert f.traceKeys(0).rcvZ.isNaN
    f.close()

  block coordinates_need_a_crs:
    # A position in the file needs a CRS (the checklist: position present, CRS
    # present). With units unknown and no crsText, no 0x55 block was written,
    # and the coordinates were. Now refused, and the caller is told to set
    # units or crsText. Unknown coordinates, or a caller's crsText, are fine.
    let path = tmp / "nocrs.sgd"
    var w = openOut(path, opts(2, units = cuUnknown))
    expect("units"):
      w.writeTrace(shot(1, 1, true), samples(2, 1))
    var bare = shot(1, 2, true)
    bare.srcX = NaN
    bare.srcY = NaN
    bare.srcZ = NaN
    bare.rcvX = NaN
    bare.rcvY = NaN
    bare.rcvZ = NaN
    w.writeTrace(bare, samples(2, 1))
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.len == 1 and f.summary.coordinateUnits == cuUnknown
    f.close()
    let crs =
      "((SEG: Location Data ver 3.0))\nLocation Data Stanza ID = 1\nCRS name = local\n"
    var c = openOut(tmp / "crs_unknown.sgd", opts(2, units = cuUnknown, crs = crs))
    c.writeTrace(shot(1, 1, true), samples(2, 1))
    discard c.close()
    var g = openSeismic(tmp / "crs_unknown.sgd", keys = true)
    doAssert g.crsText.startsWith("((SEG: Location Data ver 3.0))")
    g.close()

  block depth_index_unset_is_one:
    # A source or receiver depth index is never 0 (1 = shallowest). Without
    # the substitution, the keys' default 0 was written on Trace Header
    # Extension #1 and on the source description, and read back as 0.
    let path = tmp / "depth.sgd"
    var w = openOut(path, opts(1))
    var unset = shot(1, 1, true)
    doAssert unset.depthIndex == 0
    w.writeTrace(unset, samples(1, 1))
    var deep = shot(1, 2, true)
    deep.depthIndex = 4
    w.writeTrace(deep, samples(1, 2))
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.traceKeys(0).depthIndex == 1
    doAssert f.traceKeys(1).depthIndex == 4
    var found = false
    let area = f.index.segdRecords[0].generalBlocks
    for at, bt in blocks(area):
      if bt == 0x1F:
        let s = decodeBlock[SegdSourceDescription](area.toOpenArray(at, at + 31))
        doAssert s.depthIndex == 1
        found = true
    doAssert found, "the record has no source description"
    f.close()

  block unknown_status_is_live:
    # SEG-D has no "unknown" for a seismic channel, so tsUnknown is stored as
    # a live trace (trace edit 0) and reads back tsLive. An auxiliary channel
    # type reads back tsAuxiliary whatever the edit. Forcing trace edit 1 for
    # tsUnknown made the seismic trace read back tsDead, and its edit byte 1.
    let path = tmp / "unknown.sgd"
    var w = openOut(path, opts(1))
    var seis = shot(1, 1, true)
    seis.status = tsUnknown
    w.writeTrace(seis, samples(1, 1))
    var aux = shot(1, 1, false)
    aux.status = tsUnknown
    w.writeTrace(aux, samples(1, 2), channelType = sctTimeBreak)
    var live = shot(1, 2, true)
    live.status = tsLive
    w.writeTrace(live, samples(1, 3))
    var dead = shot(1, 3, true)
    dead.status = tsDead
    w.writeTrace(dead, samples(1, 4))
    var auxKnown = shot(1, 2, false)
    auxKnown.status = tsAuxiliary
    w.writeTrace(auxKnown, samples(1, 5), channelType = sctUpHole)
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.traceKeys(0).status == tsLive
    doAssert f.traceField(0, "trace.traceEdit").toFloat == 0
    doAssert f.traceKeys(1).status == tsAuxiliary
    doAssert f.traceField(1, "trace.traceEdit").toFloat == 0
    doAssert int(f.traceEntry(1).channelType) == ord(sctTimeBreak)
    doAssert f.traceKeys(2).status == tsLive
    doAssert f.traceKeys(3).status == tsDead
    doAssert f.traceField(3, "trace.traceEdit").toFloat == 1
    doAssert f.traceKeys(4).status == tsAuxiliary
    f.close()

  block record_time:
    # 2024-03-01 06:07:08 UTC, picked by hand: year 24, julian day 61 (a leap
    # year, so the day after February is 61, not 60), hour 6, minute 7, second 8.
    # Without the write, keys.time read back NaN and General Header #1's day was 0.
    let path = tmp / "time_keys.sgd"
    var w = openOut(path, opts(1, time = NaN))
    var k = shot(5, 1, true)
    k.time = ShotTime
    w.writeTrace(k, samples(1, 1))
    var later = shot(5, 2, true)
    later.time = NaN # no time of its own: the record's time
    w.writeTrace(later, samples(1, 2))
    var own = shot(5, 3, true)
    own.time = ShotTime + 3600 # one hour later, stored per trace
    w.writeTrace(own, samples(1, 3))
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.traceKeys(0).time == ShotTime
    doAssert f.traceKeys(1).time == ShotTime
    doAssert f.traceKeys(2).time == ShotTime + 3600
    let gh1 = f.index.segdRecords[0].gh1
    doAssert gh1.year == 24 and gh1.julianDay == 61
    doAssert gh1.hour == 6 and gh1.minute == 7 and gh1.second == 8
    doAssert gh1.raw[10] == 0x24
    doAssert (gh1.raw[11] and 0x0F) == 0 and gh1.raw[12] == 0x61
    doAssert gh1.raw[13] == 0x06 and gh1.raw[14] == 0x07 and gh1.raw[15] == 0x08
    doAssert f.index.segdRecords[0].gh3.timeZero == unixToTimestamp(ShotTime)
    f.close()

    let optPath = tmp / "time_opt.sgd"
    var o = openOut(optPath, opts(1, time = ShotTime))
    var bare = shot(2, 1, true)
    doAssert bare.time.isNaN
    o.writeTrace(bare, samples(1, 1))
    discard o.close()
    var g = openSeismic(optPath, keys = true)
    doAssert g.traceKeys(0).time == ShotTime
    doAssert g.index.segdRecords[0].gh1.year == 24
    doAssert g.index.segdRecords[0].gh1.julianDay == 61
    g.close()

    let nonePath = tmp / "time_none.sgd"
    var n = openOut(nonePath, opts(1, time = NaN))
    try:
      n.writeTrace(shot(3, 1, true), samples(1, 1))
      doAssert false, "expected a refusal"
    except ValueError as e:
      doAssert e.msg.find("keys.time") >= 0, e.msg
      doAssert e.msg.find("SegdOutputOptions.time") >= 0, e.msg
    var given = shot(3, 1, true)
    given.time = ShotTime
    n.writeTrace(given, samples(1, 1))
    discard n.close()
    var h = openSeismic(nonePath, keys = true)
    doAssert h.traceKeys(0).time == ShotTime
    h.close()

  block gh1_time_rounds_to_microsecond:
    # General Header #1 takes its second from the time rounded to the
    # microsecond, as General Header #3 and the trace's timestamp do. Seen to
    # fail first with `floor(recTime)` for GH#1: 1709273228.9999995 gave second 8
    # where the record time reads 06:07:09.
    let path = tmp / "gh1_round.sgd"
    var w = openOut(path, opts(1))
    var a = shot(1, 1, true)
    a.time = 1_709_273_228.9999995
    w.writeTrace(a, samples(1, 1))
    var b = shot(2, 1, true)
    b.time = 1_709_273_228.4
    w.writeTrace(b, samples(1, 2))
    discard w.close()
    var f = openSeismic(path, keys = true)
    # 1_709_273_229 is 06:07:09 UTC: GH#1 second 9 (the floor gave 8).
    doAssert f.index.segdRecords[0].gh1.minute == 7
    doAssert f.index.segdRecords[0].gh1.second == 9
    doAssert f.traceKeys(0).time == 1_709_273_229.0
    doAssert f.index.segdRecords[1].gh1.second == 8
    doAssert f.traceKeys(1).time == 1_709_273_228.4 or
      abs(f.traceKeys(1).time - 1_709_273_228.4) < 1e-6
    f.close()

  block nan_t0_is_written_as_zero:
    # docs/api.md: "A NaN `t0Ms` reads back 0". The writer's t0Of maps NaN to 0.
    let path = tmp / "nan_t0.sgd"
    var w = openOut(path, opts(2))
    var k = shot(1, 1, true)
    doAssert k.t0Ms.isNaN
    w.writeTrace(k, samples(2, 1))
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.traceKeys(0).t0Ms == 0
    f.close()

  block sensor_type_with_component_zero:
    # docs/api.md: "`component` 0 reads back as the `sensorType` value (sensor 5
    # with component 0 reads back as 5)". Both sensorType and component read 5.
    let path = tmp / "sensor5.sgd"
    var w = openOut(path, opts(2))
    var k = shot(1, 1, true)
    k.sensorType = 5
    k.component = 0
    w.writeTrace(k, samples(2, 1))
    discard w.close()
    var f = openSeismic(path, keys = true)
    let g = f.traceKeys(0)
    doAssert g.sensorType == 5
    doAssert g.component == 5
    f.close()

  block four_components_at_one_station:
    # One record, one receiver station (line 100, point 200, index 1), four
    # sensor types: hydrophone 1, vertical geophone 2, inline geophone 3 (SV_),
    # crossline geophone 4 (SH_), as the reader reports them (tosegd's table).
    # Each trace's component is its sensor type, with no group index.
    let path = tmp / "four_components.sgd"
    var w = openOut(path, opts(4))
    let sensors = [1'u8, 2, 3, 4]
    var rows: seq[seq[float32]]
    for i in 0 ..< sensors.len:
      var k = shot(1, float64(i + 1), true)
      k.rcvPoint = 200
      k.sensorType = sensors[i]
      k.component = sensors[i]
      rows.add samples(4, float32(i + 1))
      w.writeTrace(k, rows[i])
    doAssert w.len == 4
    discard w.close()
    var f = openSeismic(path, keys = true)
    doAssert f.recordCount == 1
    for i in 0 ..< sensors.len:
      let g = f.traceKeys(i)
      doAssert g.sensorType == sensors[i] and g.component == sensors[i]
      doAssert g.rcvLine == 100 and g.rcvPoint == 200 and g.rcvIndex == 1
      doAssert g.srcLine == 1 and g.srcPoint == 99.5 and g.srcIndex == 1
      let y = f.readTraces(i .. i)
      for j in 0 ..< 4:
        doAssert y[0, j] == rows[i][j]
    f.close()

when isMainModule:
  main()
