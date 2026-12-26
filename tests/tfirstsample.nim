## Exact sample-0 time and where `TraceKeys.time` came from.
##
## Always using the stored fraction lost edits to `time` in firstSampleUs
## and SEG-D. Always rounding the float lost exact unedited header times.
## Comparing only fractions missed a ten-second edit at a rounding boundary.
## Keeping the stored fraction on the first trace also left GH#3 unchanged.
##
## A stored sub-second of 500000 us with a float fraction below 0.5 was
## taken as a crossed second, so `firstSampleUs` was 1000000 us early
## (SEG-Y rev 2, 2024-01-01 00:00:00, Ext1 nanoseconds 499999500, delay 0).
##
## A write from keys stored time zero in the SEG-D Rev 3 Timestamp block,
## so a trace with `t0Ms` 2.5 read back 2500 us early.
## Always writing a Timestamp made a single-shot record read back with
## origin `toFirstSample` even when the channel set gave the exact start.
##
## The generic reader and the index walk must agree on `firstSampleUs`.
## Skipping `noteRecordedTime` in `noteHeaderClock` left the origin
## unrecorded, so sample 0 was missing (SEG-Y rev 2, 2024-01-01, Ext1
## nanoseconds 1234567, delay 4 ms).
##
## A second write of re-read `toFirstSample` keys stored GH#3 as
## `keys.time` (sample 0, T+d) instead of time zero T. With T =
## 1700000020.125 and d = -20.125 ms, that moved GH#3 by -20125 us.
## Reverting `ghTimeZeroGpsUs` to `unixToTimestamp(recTime)` fails
## `record_time_zero_stable` on the GH#3 bytes and `recordTimeZeroUs`.
## Returning none from `recordTimeZeroUs` fails that block and the
## Rev 2 and SEG-Y blocks.
## The released SEG-D reader used only the set start for delay and only the
## raw Timestamp for sample 0. Reverting those rules fails the raw stamped
## records below. Rereading the set start in either converter drops the
## stated delay. Omitting the unknown-delay note or logging it per trace
## fails the conversion's diagnostic count.
## Removing the Timestamp overflow clamp or accepting a saturated UTC clock
## makes an out-of-range Timestamp fail to read safely.

import std/[assertions, base64, math, options, os, strutils, times]

import parseSEG

import parseSEG/io/[memsink, memsource]

import parseSEG/common/[endians, years]
from parseSEG/model/keys import traceKeys

import ./utils/testutils

# `recordTimeZeroUs` is deprecated; this file still tests it.
{.push warning[Deprecated]: off.}

proc keysOf(b: seq[byte], name: string): TraceKeys =
  var f = openSeismicBytes(b, name, keys = true)
  doAssert f.len == 1
  doAssert f.log.count(sevError) == 0
  result = f.traceKeys(0)
  f.close()

proc rev3File(
    stamp: int64,
    startUs: int32,
    withStamp: bool,
    gh3Us = utcUsToGpsUs(1_700_000_000_000_000'i64),
): seq[byte] =
  var r = SegdRecord(
    layout: slRev3, format: some(sd8058), revision: SegdRevision(major: 3, minor: 0)
  )
  let the = uint8(1 + ord(withStamp))
  r.gh1 = SegdGeneralHeader1(
    fileNumber: 1,
    formatCode: 8058,
    year: 24,
    additionalGhBlocks: 2,
    julianDay: 1,
    hour: 0,
    minute: 0,
    second: 0,
    baseScanInterval16: 16,
    recordType: 8,
    recordLength: BcdAllF,
    scanTypesPerRecord: 1,
    channelSetsPerScanType: 1,
    manufacturerCode: 9,
  )
  r.gh2Rev3 = SegdGeneralHeader2Rev3(
    extFileNumber: 1,
    revisionMajor: 3,
    revisionMinor: 0,
    extRecordLength: 1000,
    blockType: BlockTypeGeneralHeader2,
  )
  r.gh3 = SegdGeneralHeader3(timeZero: gh3Us, blockType: BlockTypeGeneralHeader3)
  var d = SegdChannelSetDescriptorRev3(
    scanTypeNumber: 1,
    channelSetNumber: 1,
    channelType: 0x10,
    startTime: startUs,
    endTime: startUs + 1000,
    numSamples: 1,
    descaleMultiplier: 1.0,
    channelsInSet: 1,
    samplingInterval: 1000,
    arrayForming: 1,
    traceHeaderExtensions: the,
    verticalStack: 1,
    blockType1: BlockTypeChannelSet1,
    blockType2: BlockTypeChannelSet2,
    blockType3: BlockTypeChannelSet3,
  )
  for i in 0 ..< d.description.len:
    d.description[i] = ' '
  r.scanTypes = @[SegdScanType(layout: slRev3, descriptorsRev3: @[d])]
  var t = SegdTrace(layout: slRev3, index: 0, numSamples: 1)
  t.header = SegdTraceHeader(
    fileNumber: 1,
    scanTypeNumber: 1,
    channelSetNumber: 1,
    traceNumber: 1,
    traceHeaderExtensions: the,
  )
  t.ext1Rev3 = some(
    SegdTraceHeaderExt1Rev3(
      receiverLineNumber: 100,
      receiverPointNumber: 200,
      receiverPointIndex: 1,
      numSamples: 1,
      sensorType: 1,
      depthIndex: 1,
      blockType: BlockTypeTraceHeaderExt1,
    )
  )
  if withStamp:
    var ts = SegdTimestampHeader(timeZeroOfData: stamp, blockType: 0x42)
    let raw = ts.encoded
    t.extensions = @raw
  t.samples = newSeq[byte](dataBytes(sd8058, 1))
  encodeSamples(sd8058, [1.0'f32], t.samples)
  computeRev3Sizes(r, [t])
  r.traceCount = 1
  let sink = openMemSink("r3")
  var w = openSegdWriter(sink)
  w.writeRecordHeaders(r)
  w.writeTrace(t)
  w.endRecord()
  w.close()
  sink.takeBytes()

const RawTimeZeroUtc = 1_704_067_200_000_000'i64

type RawStampedTrace = object
  offset: int64
  word: int32
  skew: uint8
  info: Option[int64]
  named: bool
  infoType: uint8 = 0x20

proc sourceBlocks(
    b: var seq[byte], at: int, named: bool, info: Option[int64], infoType: uint8
) =
  if named:
    b.putBeU24(at + 3, 100) # source line and point, fixed point with zero fractions
    b.putBeU24(at + 8, 200)
    b[at + 18] = 1 # source ID
    b[at + 22] = 1 # depth index
  b[at + SegdBlockSize - 1] = 0x1F
  if info.isSome:
    b.putBeI64(at + SegdBlockSize, info.get)
    b[at + SegdBlockSize + 9] = 1
    b[at + 2 * SegdBlockSize - 1] = infoType

proc rawStamped(
    traces: openArray[RawStampedTrace],
    startUs = 0'i32,
    timeZero = utcUsToGpsUs(RawTimeZeroUtc),
    base = utcUsToGpsUs(RawTimeZeroUtc),
    relative = false,
    general = none(int64),
): seq[byte] =
  # A single Rev 3 channel set. Two extension slots after the Timestamp are
  # available for local source blocks, with unassigned bytes kept zero.
  const
    Gh2 = SegdBlockSize
    Gh3 = 2 * SegdBlockSize
    General = 3 * SegdBlockSize
    Extensions = 4
    TraceSize = SegdTraceHeaderSize + Extensions * SegdBlockSize + 4
  let extra = if general.isSome: 2 else: 0
  let cs = General + extra * SegdBlockSize
  let headerSize = cs + 3 * SegdBlockSize
  let size = headerSize + traces.len * TraceSize
  result = newSeq[byte](size)
  result[1] = 1
  result.putBeU16(2, 0x8058) # demux IEEE float
  result[10] = 0x24
  result[11] = uint8((extra + 2) shl 4)
  result[12] = 1 # day 001
  result[22] = 32 # 2 ms base scan, deliberately different from the set
  result.putBeU16(25, 0x8FFF)
  result[27] = 1
  result[28] = 1
  result[Gh2 + 10] = 3
  result.putBeU32(Gh2 + 16, 1000)
  result[Gh2 + 31] = 0x02
  result.putBeI64(Gh3, timeZero)
  result.putBeU64(Gh3 + 8, uint64(size))
  result.putBeU64(Gh3 + 16, uint64(size))
  result.putBeU32(Gh3 + 24, uint32(headerSize))
  result[Gh3 + 29] = uint8(relative)
  result[Gh3 + 31] = 0x03
  if general.isSome:
    result.sourceBlocks(General, true, general, 0x20)
  result[cs] = 1
  result.putBeU16(cs + 1, 1)
  result[cs + 3] = 0x10
  result.putBeI32(cs + 4, startUs)
  if startUs != 0:
    result.putBeI32(cs + 8, startUs + 1000)
  result.putBeU32(cs + 12, 1)
  result.putBeF32(cs + 16, 1'f32)
  result.putBeU24(cs + 20, uint32(traces.len))
  result.putBeU24(cs + 23, 1000)
  result[cs + 27] = Extensions
  result[cs + 29] = 1
  result[cs + 31] = 0x30
  result[cs + 63] = 0x31
  result[cs + 95] = 0x32
  for i, tr in traces:
    let at = headerSize + i * TraceSize
    result[at + 1] = 1
    result[at + 2] = 1
    result[at + 3] = 1
    result[at + 5] = uint8(i + 1)
    result.putBeI24(at + 6, tr.word)
    result[at + 9] = Extensions
    result[at + 10] = tr.skew
    let ext = at + SegdTraceHeaderSize
    result[ext + 9] = 1
    result.putBeU32(ext + 24, 1)
    result[ext + 31] = 0x40
    let stamp = ext + SegdBlockSize
    result.putBeI64(stamp, base + tr.offset)
    result[stamp + 31] = 0x42
    result.sourceBlocks(stamp + SegdBlockSize, tr.named, tr.info, tr.infoType)
    result.putBeF32(at + TraceSize - 4, 1'f32)

const Release027Gather =
  # Written by 0.27.0 from 1 ms, one-sample keys with 2.5 ms delay and clocks 60 s apart.
  "AAGAWAAAAAAAACRAAQAAAAAAAAAAABAAAI//AQEAAAAAAAEAAAAAAAAAAwAAAAAAAAANrAAAAAAAAAAAAAAAAgAE" &
  "7njHiWiAAAAAAAAAAbAAAAAAAAABsAAAAQAAAAADKChPR1A6UDEvMTEgQ1JTKSkKSEMsMSw2LDEsbWV0clVlCiAg" &
  "ICAgICAgICAgICAgICAgICAgICAgICAgICAgVQEAARAAAAnEAAANrAAAAAE/gAAAAAACAAPoAQIAAQAwAAAAAAAA" &
  "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADEAAAAAICAgICAgICAgICAgICAgICAgICAgICAgICAgMgABAQEAAQAA" &
  "AAIAAAAAAAABAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAABAAAAAQAAAEAABO54x4lyRAAAAAAAAAAAAAAAAAAA" &
  "AAAAAAAAAAAAQj+AAAAAAQEBAAIAAAACAAAAAAAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAgAAAAEAAABA" &
  "AATueMsc+UQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEI/gAAA"

proc rev2File(
    year = 24, julian = 1, hour = 0, minute = 0, second = 0, fakeStamp = false
): seq[byte] =
  var r = SegdRecord(
    layout: slRev2, format: some(sd8058), revision: SegdRevision(major: 2, minor: 0)
  )
  r.gh1 = SegdGeneralHeader1(
    fileNumber: 1,
    formatCode: 8058,
    year: year,
    additionalGhBlocks: 1,
    julianDay: julian,
    hour: hour,
    minute: minute,
    second: second,
    manufacturerCode: 9,
    baseScanInterval16: 32,
    recordType: 8,
    recordLength: BcdAllF,
    scanTypesPerRecord: 1,
    channelSetsPerScanType: 1,
  )
  r.gh2 = some SegdGeneralHeader2(
    extFileNumber: 1,
    revisionMajor: 2,
    revisionMinor: 0,
    extRecordLength: 1000,
    blockNumber: 2,
  )
  let the = if fakeStamp: 2'u8 else: 0'u8
  let c = SegdChannelSetDescriptor(
    scanTypeNumber: 1,
    channelSetNumber: 1,
    startTime: 1,
    endTime: 2,
    channelCount: 1,
    channelType: 1,
    gainControl: 1,
    traceHeaderExtensions: the,
    verticalStack: 1,
    arrayForming: 1,
  )
  r.scanTypes = @[SegdScanType(layout: slRev2, descriptors: @[c])]
  r.traceCount = 1
  var t = SegdTrace(index: 0, numSamples: 1)
  t.header = SegdTraceHeader(
    fileNumber: 1,
    scanTypeNumber: 1,
    channelSetNumber: 1,
    traceNumber: 1,
    traceHeaderExtensions: the,
  )
  if fakeStamp:
    t.ext1 = some(SegdTraceHeaderExt1(samplesPerTrace: 1))
    t.extensions = newSeq[byte](SegdBlockSize)
    t.extensions.putBeI64(0, utcUsToGpsUs(RawTimeZeroUtc + 2500))
    t.extensions[^1] = 0x42 # a proprietary extension in a Rev 2 record
  t.samples = newSeq[byte](dataBytes(sd8058, 1))
  encodeSamples(sd8058, [1.0'f32], t.samples)
  var d = SegdData()
  d.records.add SegdRecordData(record: r, traces: @[t])
  let sink = openMemSink("r2")
  doAssert writeSegd(sink, d).count(sevError) == 0
  sink.takeBytes()

proc segyFile(
    rev: int, delay: int16, ns: int32, basis: int16, hasNs: bool, year = 2024
): seq[byte] =
  var f = SegyFile(
    text: initTextHeader(teEbcdic),
    byteOrder: boBig,
    format: some(sfFloat32),
    revision: SegyRevision(major: uint8(rev)),
    extended: initExtendedTextHeader(),
  )
  f.binary = SegyBinaryHeader(
    formatCode: 5,
    segyMajor: uint8(rev),
    samplesPerTrace: 4,
    sampleInterval: 1000,
    measurementSystem: 1,
  )
  if rev >= 2:
    f.binary.segyMinor = 1
    f.binary.maxAddlTraceHeaders = 1
    f.binary.byteOrderMarker = ByteOrderMarker
    f.binary.timeBasisCode = basis
  let sink = openMemSink("sy")
  var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
  var t = SegyTrace(numSamples: 4, sampleInterval: 1000, samples: newSeq[byte](16))
  t.header = SegyTraceHeader(
    fieldRecord: 10,
    traceNumberInField: 1,
    traceSeqFile: 1,
    numSamples: 4,
    sampleInterval: 1000,
    year: int16(year),
    dayOfYear: 1,
    hour: 0,
    minute: 0,
    second: 0,
    timeBasisCode: basis,
    delayRecordingTime: delay,
    traceIdCode: 1,
  )
  if hasNs:
    t.hasExt1 = true
    t.ext1 = initTraceHeaderExt1()
    t.ext1.nanoseconds = ns
    t.ext1.numAddlTraceHeaders = 1
    t.ext1.extNumSamples = 4
  w.writeTrace(t)
  w.close()
  sink.takeBytes()

proc nearest(ns: int64): int64 =
  int64(round(float64(ns) / 1000.0))

proc halfSecondNs(): seq[int32] =
  # 499990000..500010000 step 10, plus the ends the fraction can sit on.
  result = newSeqOfCap[int32](2004)
  var ns = 499_990_000
  while ns <= 500_010_000:
    result.add int32(ns)
    inc ns, 10
  result.add 0
  result.add 1
  result.add 999_999_999

proc segyNsFile(basis: int16, counts: openArray[int32]): seq[byte] =
  var f = SegyFile(
    text: initTextHeader(teEbcdic),
    byteOrder: boBig,
    format: some(sfFloat32),
    revision: SegyRevision(major: 2),
    extended: initExtendedTextHeader(),
  )
  f.binary = SegyBinaryHeader(
    formatCode: 5,
    segyMajor: 2,
    segyMinor: 1,
    samplesPerTrace: 4,
    sampleInterval: 1000,
    measurementSystem: 1,
    maxAddlTraceHeaders: 1,
    byteOrderMarker: ByteOrderMarker,
    timeBasisCode: basis,
  )
  let sink = openMemSink("ns")
  var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
  for i, ns in counts:
    var t = SegyTrace(numSamples: 4, sampleInterval: 1000, samples: newSeq[byte](16))
    t.header = SegyTraceHeader(
      fieldRecord: 10,
      traceNumberInField: int32(i + 1),
      traceSeqFile: int32(i + 1),
      numSamples: 4,
      sampleInterval: 1000,
      year: 2024,
      dayOfYear: 1,
      hour: 0,
      minute: 0,
      second: 0,
      timeBasisCode: basis,
      delayRecordingTime: 0,
      traceIdCode: 1,
    )
    t.hasExt1 = true
    t.ext1 = initTraceHeaderExt1()
    t.ext1.nanoseconds = ns
    t.ext1.numAddlTraceHeaders = 1
    t.ext1.extNumSamples = 4
    w.writeTrace(t)
  w.close()
  sink.takeBytes()

proc expectFirstUs(k: TraceKeys): int64 =
  if k.timeOrigin != toNone:
    return k.firstSampleUs.get
  int64(round(k.time * 1e6)) + int64(round(k.t0Ms * 1000.0))

proc keysAt(origin: TimeOrigin, t0: float64): TraceKeys =
  const Shot = 1_700_000_000.0
  result = initTraceKeys()
  result.time = Shot
  result.t0Ms = t0
  if origin != toNone:
    result.noteRecordedTime(origin, int64(Shot * 1e6))

proc keysAll(b: seq[byte], name: string): seq[TraceKeys] =
  var f = openSeismicBytes(b, name, keys = true)
  doAssert f.log.count(sevError) == 0
  result = newSeq[TraceKeys](f.len)
  for i in 0 ..< f.len:
    result[i] = f.traceKeys(i)
  f.close()

proc writeKeys(rows: openArray[TraceKeys]): seq[TraceKeys] =
  var w =
    openSeismicWriterBytes(SegdOutputOptions(sampleIntervalUs: 1000, numSamples: 1))
  for i, k in rows:
    var t = k
    t.record = float64(i + 1)
    w.writeTrace(t, [1'f32])
  result = keysAll(w.finishBytes(), "wd")

proc main*() =
  let civil = daysFromCivil(2024, 1, 1) * 86400

  block edited_clocks:
    const Fraction = 300_000'i64
    let gps = utcUsToGpsUs(civil * 1_000_000 + Fraction)
    let sources = [
      keysOf(rev3File(gps, 2500, true), "stamp"),
      keysOf(rev3File(0, 2500, false, gps), "gh3"),
      keysOf(segyFile(2, 4, 300_000_123, 4, true), "ns"),
      keysOf(segyFile(1, 5, 0, 4, false), "seconds"),
    ]
    for original in sources:
      let delay =
        if original.timeOrigin == toFirstSample:
          0'i64
        else:
          int64(round(original.t0Ms * 1000))
      for shift in [0.45, 10.0, 1e-6, -1e-6]:
        var rows = [original, original, original]
        if shift == 10.0:
          rows[1].time = float64(civil) + shift
        else:
          rows[1].time += shift
        let want = int64(round(rows[1].time * 1e6)) + delay
        let label = $original.timeOrigin & " shift " & $shift
        var d = openSeismicWriterBytes(
          SegdOutputOptions(sampleIntervalUs: 1000, numSamples: 1)
        )
        var y = openSeismicWriterBytes(SegyOutputOptions())
        for i, k in rows.mpairs:
          k.channel = float64(i + 1)
          d.writeTrace(k, [1'f32])
          y.writeTrace(k, [1'f32])
        let segd = keysAll(d.finishBytes(), "edited.sgd")
        let segy = keysAll(y.finishBytes(), "edited.sgy")
        doAssert segd.len == rows.len and segy.len == rows.len
        for i, k in rows:
          let expected = if i == 1: want else: original.firstSampleUs.get
          doAssert k.firstSampleUs.get == expected, label & " firstSampleUs"
          doAssert segd[i].firstSampleUs.get == expected, label & " SEG-D"
          doAssert abs(segy[i].firstSampleUs.get - expected) <= 1, label & " SEG-Y"

  block shifted_nanoseconds:
    # The header rounds down, but the float rounds up. Moving the clock
    # by whole seconds still makes the float authoritative.
    var k = keysOf(segyFile(2, 0, 499, 4, true, 1980), "ns")
    k.time += 10.0
    doAssert k.firstSampleUs.get == int64(round(k.time * 1e6)), "whole-second edit"

  block unchanged_clocks:
    proc check(k: TraceKeys, want: int64) =
      var same = k
      same.time = k.time
      doAssert same.firstSampleUs.get == want, $k.timeOrigin & " at " & $want

    for year in [1970, 1980, 2004, 2024, 2038, 2039, 2060, 2100, 2500, 9999]:
      let base = daysFromCivil(year, 1, 1) * 86400 * 1_000_000
      check(keysOf(segyFile(1, 5, 0, 4, false, year), "sy1"), base + 5000)
      for i in 0 ..< 128:
        let us = base + i * 7811
        let gps = utcUsToGpsUs(us)
        check(keysOf(rev3File(gps, 2500, true), "stamp"), us)
        check(keysOf(rev3File(0, 2500, false, gps), "gh3"), us + 2500)
        let ns = int32(i * 7_811_000 + 499 + i mod 3)
        check(
          keysOf(segyFile(2, 4, ns, 4, true, year), "ns"), base + nearest(ns) + 4000
        )

  block both_segy_key_paths:
    # keysOf walks raw header bytes; traceKeys re-encodes the decoded header.
    let ns = 1_234_567'i32
    let b = segyFile(2, 4, ns, 4, true)
    let rawK = keysOf(b, "rawpath")
    var src = openMemorySource(b, "genpath")
    var full = openSegy(src, headersOnly = true)
    doAssert full.log.count(sevError) == 0
    var ft: SegyTrace
    doAssert full.readTrace(ft)
    let generic = full.file.traceKeys(ft)
    let want = civil * 1_000_000 + nearest(int64(ns)) + 4_000
    doAssert generic.timeOrigin == rawK.timeOrigin
    doAssert generic.timeOrigin == toHeaderSubsec
    doAssert generic.firstSampleUs.isSome and rawK.firstSampleUs.isSome
    doAssert generic.firstSampleUs.get == rawK.firstSampleUs.get
    doAssert generic.firstSampleUs.get == want
    src.close()

  block size_and_caller:
    doAssert sizeof(TraceKeys) == 184
    var k = initTraceKeys()
    k.time = 1_700_000_000.0
    k.t0Ms = 5
    k.intervalUs = 1000
    doAssert k.timeOrigin == toNone
    doAssert k.firstSampleUs.isNone
    doAssert k.sampleTimeUs(0).isNone
    doAssert k.sampleAtUs(0).isNaN

  block rev3_timestamp:
    let stampUs = 1_700_000_100_504_000'i64
    let stamp = utcUsToGpsUs(stampUs)
    let k = keysOf(rev3File(stamp, 2500, true), "stamp")
    doAssert k.timeOrigin == toFirstSample
    doAssert k.time == timestampToUnix(stamp)
    doAssert k.t0Ms == 2.5, "a released nonzero set start wins beside a Timestamp"
    doAssert k.firstSampleUs.get == stampUs # start time is not added
    doAssert k.firstSampleUs.get !=
      gpsUsToUtcUs(utcUsToGpsUs(1_700_000_000_000_000'i64)) + 2500

  block released_gather:
    let rows = keysAll(toBytes(decode(Release027Gather)), "release027")
    doAssert rows.len == 2
    for i, k in rows:
      doAssert k.timeOrigin == toFirstSample and k.t0Ms == 2.5,
        "0.27.0 stamped set start"
      doAssert k.firstSampleUs == some(RawTimeZeroUtc + int64(i) * 60_000_000 + 2500)

  block stated_rev3_timing:
    let shot = utcUsToGpsUs(RawTimeZeroUtc)
    let stated = RawStampedTrace(offset: 2500, named: true, info: some(0'i64))
    let generalOnly = RawStampedTrace(offset: 2500)
    let clock = some(RawTimeZeroUtc + 2500)
    let atZero = some(RawTimeZeroUtc)
    let unknown = none(int64)
    var failures: seq[string] = @[]
    proc check(
        name: string,
        bytes: seq[byte],
        delays: openArray[float64],
        clocks: openArray[Option[int64]],
    ) =
      for stored in [false, true]:
        var f = openSeismicBytes(bytes, name, keys = stored)
        doAssert f.len == clocks.len and f.log.count(sevError) == 0, name & " " & $f.log
        var headers = newSeq[TraceKeys](f.len)
        var keys = newSeq[TraceKeys](f.len)
        var starts = newSeq[float64](f.len)
        f.headerKeysInto(0 ..< f.len, headers)
        f.traceKeysInto(0 ..< f.len, keys)
        f.startTimeMsInto(0 ..< f.len, starts)
        for i, want in delays:
          let k =
            if stored:
              f.traceKeys(i)
            else:
              keys[i]
          let label = name & " trace " & $i & " stored=" & $stored
          if k.t0Ms != want and not (k.t0Ms.isNaN and want.isNaN):
            failures.add label & " delay " & $k.t0Ms & " expected " & $want
          if k.firstSampleUs != clocks[i] or (clocks[i].isNone and not k.time.isNaN):
            failures.add label & " clock " & $k.firstSampleUs & " expected " & $clocks[
              i
            ]
          doAssert k.firstSampleUs == headers[i].firstSampleUs, label
          for delay in [headers[i].t0Ms, starts[i], f.startTimeMs(i)]:
            doAssert k.t0Ms == delay or (k.t0Ms.isNaN and delay.isNaN), label
        f.close()

    check("own zero info", rawStamped([stated]), [2.5], [clock])
    check("no info", rawStamped([generalOnly]), [NaN], [clock])
    check(
      "general info only",
      rawStamped([generalOnly], general = some(shot)),
      [NaN],
      [clock],
    )
    check("zero at record zero", rawStamped([RawStampedTrace()]), [0.0], [atZero])
    check(
      "gather with local infos",
      rawStamped(
        [
          stated,
          RawStampedTrace(
            offset: 60004, named: true, info: some(shot + 56004), infoType: 0x1A
          ),
        ]
      ),
      [2.5, 4.0],
      [clock, some(RawTimeZeroUtc + 60004)],
    )
    check(
      "first source only",
      rawStamped(
        [
          RawStampedTrace(named: true, info: some(0'i64)),
          RawStampedTrace(offset: 60000, info: some(0'i64)),
          RawStampedTrace(offset: 120000),
        ]
      ),
      [0.0, NaN, NaN],
      [atZero, some(RawTimeZeroUtc + 60000), some(RawTimeZeroUtc + 120000)],
    )
    check(
      "named late shot",
      rawStamped(
        [RawStampedTrace(offset: 60000, named: true, info: some(shot + 60000))]
      ),
      [0.0],
      [some(RawTimeZeroUtc + 60000)],
    )
    check(
      "stated source takes precedence at record zero",
      rawStamped([RawStampedTrace(info: some(shot + 2500))]),
      [-2.5],
      [atZero],
    )
    check(
      "timing word and set skew",
      rawStamped(
        [
          RawStampedTrace(
            offset: 2500, word: 256, skew: 128, named: true, info: some(0'i64)
          )
        ]
      ),
      [4.0],
      [some(RawTimeZeroUtc + 4000)],
    )
    check(
      "negative timing word",
      rawStamped(
        [
          RawStampedTrace(
            offset: 2500, word: -256, skew: 128, named: true, info: some(0'i64)
          )
        ]
      ),
      [2.0],
      [some(RawTimeZeroUtc + 2000)],
    )
    check(
      "fractional microseconds",
      rawStamped(
        [
          RawStampedTrace(
            offset: 2500, word: 1, skew: 1, named: true, info: some(0'i64)
          )
        ]
      ),
      [2.5078125],
      [some(RawTimeZeroUtc + 2508)],
    )
    check(
      "legacy nonzero set start", rawStamped([stated], startUs = -4500), [-4.5], [clock]
    )
    check(
      "relative clock",
      rawStamped([stated, RawStampedTrace()], timeZero = 0, base = 0, relative = true),
      [2.5, 0.0],
      [unknown, unknown],
    )
    check(
      "present zero Timestamp",
      rawStamped([RawStampedTrace()], base = 0),
      [NaN],
      [some(gpsUsToUtcUs(0))],
    )
    check(
      "Timestamp exceeds int64",
      rawStamped(
        [RawStampedTrace(word: 256)], timeZero = high(int64), base = high(int64)
      ),
      [NaN],
      [unknown],
    )

    let dir = scratchDir("parseseg_tfirstsample_convert")
    let src = dir / "input.sgd"
    writeBytes(src, rawStamped([stated, generalOnly, generalOnly]))
    for target in [skSegy, skSeg2]:
      let dst = dir / (if target == skSegy: "out.sgy" else: "out.sg2")
      let log = convertFile(
        src,
        dst,
        ConvertOptions(target: target, revision: SegyRevision(major: 2, minor: 1)),
      )
      doAssert log.count(sevError) == 0 and log.count(sevFatal) == 0, $log
      var notes = 0
      for d in log.items:
        if d.severity == sevInfo and "unknown SEG-D trace delay" in d.msg:
          inc notes
      if notes != 1:
        failures.add $target & " unknown-delay notes " & $notes & " expected 1"
      var f = openSeismic(dst, keys = true)
      doAssert f.len == 3, $f.log
      for i in 0 ..< f.len:
        let k = f.traceKeys(i)
        let wantDelay = if i == 0: 2.5 else: 0.0
        if k.t0Ms != wantDelay:
          failures.add $target & " trace " & $i & " delay " & $k.t0Ms & " expected " &
            $wantDelay
        if target == skSeg2 and f.seg2Trace(i).delay != some(wantDelay / 1000.0):
          failures.add "SEG-2 trace " & $i & " missing or incorrect DELAY keyword"
        let wantClock = if i == 0 or target == skSeg2: RawTimeZeroUtc else: clock.get
        if k.time.isNaN or int64(round(k.time * 1e6)) != wantClock:
          failures.add $target & " trace " & $i & " clock expected " & $wantClock
        if target == skSegy and k.firstSampleUs != clock:
          failures.add $target & " trace " & $i & " sample 0 expected " & $clock
      f.close()
    doAssert failures.len == 0, failures.join("\n")

  block stamped_trace_without_a_channel_set_interval:
    let source =
      openMemorySource(rawStamped([RawStampedTrace(offset: 2500, skew: 128)]), "skew")
    let d = readSegd(source, headersOnly = true)
    var trace = d.records[0].traces[0]
    trace.channelSet = 1 # the record's only descriptor is at index 0
    let k = traceKeys(d.records[0].record, trace)
    doAssert k.t0Ms.isNaN
    doAssert k.firstSampleUs == some(RawTimeZeroUtc + 3500),
      "unknown set uses the base interval"

  block rev3_time_zero:
    let gh3 = 1_700_000_000_000_000'i64
    let k = keysOf(rev3File(0, 2500, false), "gh3")
    doAssert k.timeOrigin == toRecordTimeZero
    doAssert k.time == timestampToUnix(utcUsToGpsUs(gh3))
    doAssert k.t0Ms == 2.5
    doAssert k.firstSampleUs.get == gh3 + 2500
    let dated = keysOf(rev3File(0, 2500, false, gh3Us = 0), "dated-gh1")
    doAssert dated.timeOrigin == toHeaderSeconds
    doAssert dated.firstSampleUs == some(RawTimeZeroUtc + 2500)

  block rev2_header_seconds:
    for fakeStamp in [false, true]:
      let k = keysOf(rev2File(fakeStamp = fakeStamp), "rev2")
      doAssert k.timeOrigin == toHeaderSeconds, "the Timestamp block type is Rev 3 only"
      doAssert k.time == float64(civil)
      doAssert k.t0Ms == 2.0
      doAssert k.firstSampleUs.get == civil * 1_000_000 + 2000

  block segy_delay:
    let k = keysOf(segyFile(1, 5, 0, 4, false), "sy1")
    doAssert k.timeOrigin == toHeaderSeconds
    doAssert k.time == float64(civil)
    doAssert k.t0Ms == 5.0
    doAssert k.firstSampleUs.get == civil * 1_000_000 + 5_000

  block segy_nanoseconds:
    let ns = 1_234_567'i32
    let k = keysOf(segyFile(2, 4, ns, 4, true), "ns+")
    doAssert k.timeOrigin == toHeaderSubsec
    doAssert k.firstSampleUs.get == civil * 1_000_000 + nearest(ns) + 4_000
    let neg = keysOf(segyFile(2, 0, -1_500_000, 4, true), "ns-")
    doAssert neg.timeOrigin == toHeaderSubsec
    doAssert neg.firstSampleUs.get == civil * 1_000_000 + nearest(-1_500_000)

  block segy_gps:
    let k = keysOf(segyFile(1, 12, 0, 5, false), "gps")
    doAssert k.timeOrigin == toHeaderSeconds
    let gpsUs = int64(round((float64(civil) - float64(GpsEpochUnix)) * 1e6))
    doAssert k.time == timestampToUnix(gpsUs)
    doAssert gpsMinusUtc(gpsUs) == 18
    doAssert k.firstSampleUs.get == gpsUsToUtcUs(gpsUs) + 12_000
    doAssert k.firstSampleUs.get != civil * 1_000_000 + 12_000

  block segy_half_second:
    let civil = daysFromCivil(2024, 1, 1) * 86400
    let counts = halfSecondNs()
    let gpsBase =
      gpsUsToUtcUs(int64(round((float64(civil) - float64(GpsEpochUnix)) * 1e6)))
    for basis in [4'i16, 5'i16]:
      let ks = keysAll(segyNsFile(basis, counts), "half" & $basis)
      doAssert ks.len == counts.len
      let base =
        if basis == 5:
          gpsBase
        else:
          civil * 1_000_000
      for i, ns in counts:
        let want = base + nearest(int64(ns))
        let got = ks[i].firstSampleUs
        doAssert got.isSome, $basis & " ns " & $ns
        doAssert got.get == want,
          $basis & " ns " & $ns & " got " & $got.get & " want " & $want

  block segd_set_start_is_first_sample_delay:
    var rows: seq[TraceKeys] = @[]
    for origin in [
      toNone, toFirstSample, toRecordTimeZero, toHeaderSeconds, toHeaderSubsec
    ]:
      for t0 in [0.0, 2.5, -2.5]:
        rows.add keysAt(origin, t0)
    let back = writeKeys(rows)
    doAssert back.len == rows.len
    for i, k in rows:
      let want = expectFirstUs(k)
      doAssert back[i].timeOrigin == toRecordTimeZero, $k.timeOrigin & " t0 " & $k.t0Ms
      doAssert back[i].t0Ms == k.t0Ms
      let got = back[i].firstSampleUs
      doAssert got.isSome, $k.timeOrigin & " t0 " & $k.t0Ms
      doAssert got.get == want,
        $k.timeOrigin & " t0 " & $k.t0Ms & " got " & $got.get & " want " & $want

  block record_time_zero_stable:
    # T has a non-zero microsecond part. d = 900 ms crosses a second, so a
    # rewrite that stored keys.time would move GH#1 as well as GH#3.
    const ShotT = 1_700_000_020.125
    const ShotUs = 1_700_000_020_125_000'i64
    proc writeShot(k: TraceKeys, overrides: openArray[HeaderOverride] = []): seq[byte] =
      var w =
        openSeismicWriterBytes(SegdOutputOptions(sampleIntervalUs: 1000, numSamples: 1))
      var t = k
      if t.record.isNaN:
        t.record = 1
      t.intervalUs = 1000
      w.writeTrace(t, [1'f32], overrides)
      w.finishBytes()

    proc shotOf(b: seq[byte]): tuple[k: TraceKeys, tz: int64, gh3, gh1: seq[byte]] =
      var f = openSeismicBytes(b, "shot", keys = true)
      doAssert f.len == 1
      doAssert f.log.count(sevError) == 0
      let tz = f.recordTimeZeroUs(0)
      doAssert tz.isSome, "record time zero missing"
      result = (
        f.traceKeys(0),
        tz.get,
        @(f.index.segdRecords[0].gh3.encoded),
        @(f.index.segdRecords[0].gh1.encoded),
      )
      f.close()
      doAssert b.len >= 96 and b[95] == 0x03
      doAssert result.gh3 == b[64 .. 95]

    for d in [-20.125, 0.0, 20.125, 900.0]:
      var k = initTraceKeys()
      k.time = ShotT
      k.t0Ms = d
      k.intervalUs = 1000
      k.record = 1
      let b1 = writeShot(k)
      let a = shotOf(b1)
      doAssert a.tz == ShotUs, "d " & $d & " tz " & $a.tz
      doAssert a.k.timeOrigin == toRecordTimeZero and a.k.time == ShotT
      doAssert a.k.firstSampleUs.get == ShotUs + int64(round(d * 1000.0)), $d
      var bare = openSeismicBytes(b1, "nokeys")
      doAssert not bare.hasKeys
      doAssert bare.recordTimeZeroUs(0).get == ShotUs
      bare.close()
      # Rewriting stamped keys must give the same headers as the plain shot.
      let stamp = utcUsToGpsUs(ShotUs + int64(round(d * 1000.0)))
      let stamped =
        shotOf(writeShot(k, [headerOverride("timestamp.timeZeroOfData", stamp)]))
      doAssert stamped.k.timeOrigin == toFirstSample
      doAssert stamped.k.firstSampleUs == a.k.firstSampleUs
      let b2 = writeShot(stamped.k)
      let c = shotOf(b2)
      doAssert c.k.timeOrigin == toRecordTimeZero and c.k.time == ShotT
      doAssert c.tz == ShotUs, "rewrite d " & $d & " tz " & $c.tz
      doAssert c.k.firstSampleUs.get == a.k.firstSampleUs.get, $d
      doAssert c.k.t0Ms == a.k.t0Ms, $d
      doAssert c.gh3 == a.gh3, "GH#3 moved for d " & $d
      doAssert c.gh1 == a.gh1, "GH#1 moved for d " & $d
      doAssert b2[64 .. 95] == b1[64 .. 95], "GH#3 file bytes moved for d " & $d

      var moved = a.k
      moved.time += 0.45
      let shifted = shotOf(writeShot(moved))
      doAssert shifted.tz == ShotUs + 450_000, "GH#3 ignored the first trace edit"
      doAssert shifted.k.firstSampleUs == moved.firstSampleUs

  block record_time_zero_rev2:
    const ShotT = 1_700_000_020.125
    let sec = int64(floor(ShotT))
    let civil = fromUnix(sec).utc
    let b = rev2File(
      year = civil.year mod 100,
      julian = civil.yearday + 1,
      hour = civil.hour,
      minute = civil.minute,
      second = civil.second,
    )
    var f = openSeismicBytes(b, "r2tz", keys = true)
    doAssert f.log.count(sevError) == 0
    let tz = f.recordTimeZeroUs(0)
    doAssert tz.isSome
    doAssert tz.get == sec * 1_000_000, $tz.get
    f.close()

  block record_time_zero_segy:
    const ShotT = 1_700_000_020.125
    const ShotUs = 1_700_000_020_125_000'i64
    let whole = int64(floor(ShotT)) * 1_000_000
    for rev in [1, 2]:
      let want = if rev == 1: whole else: ShotUs
      for d in [-20.125, 0.0, 20.125]:
        var k = initTraceKeys()
        k.time = ShotT
        k.t0Ms = d
        k.intervalUs = 1000
        var w = openSeismicWriterBytes(
          SegyOutputOptions(
            revision: SegyRevision(major: uint8(rev), minor: uint8(ord(rev >= 2)))
          )
        )
        w.writeTrace(k, [1'f32])
        let b = w.finishBytes()
        var f = openSeismicBytes(b, "sytz", keys = true)
        doAssert f.log.count(sevError) == 0
        let tz = f.recordTimeZeroUs(0)
        doAssert tz.isSome, "rev " & $rev & " d " & $d
        doAssert tz.get == want, "rev " & $rev & " d " & $d & " got " & $tz.get
        f.close()

  block record_time_zero_none:
    var k = initTraceKeys()
    k.intervalUs = 1000
    var w = openSeismicWriterBytes(SegyOutputOptions())
    w.writeTrace(k, [1'f32])
    var f = openSeismicBytes(w.finishBytes(), "notime", keys = true)
    doAssert f.traceKeys(0).time.isNaN
    doAssert f.recordTimeZeroUs(0).isNone
    f.close()
    var g = openSeismicBytes(rev3File(0, 0, false, 0), "gh3zero", keys = true)
    doAssert g.recordTimeZeroUs(0).isNone
    g.close()

  block sample_index:
    let k = keysOf(segyFile(1, 0, 0, 4, false), "idx")
    doAssert k.intervalUs == 1000
    for n in [0'i64, 1, 7, 1000, -3]:
      let us = k.sampleTimeUs(n)
      doAssert us.isSome
      doAssert k.sampleAtUs(us.get) == float64(n)

{.pop.}

when isMainModule:
  main()
