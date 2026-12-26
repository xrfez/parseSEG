## The two shipped vendor maps of manufacturer code 50 (`mfr50-rev3.nif`, `mfr50-rev21.nif`)
## on synthetic trace headers. In the mapped blocks every byte has a value of its own, so a
## wrong place, width or byte order gives another number; the expected numbers are written
## out as the bytes they consist of.
##
## Each case is read twice: decoded from the trace's bytes, and as a column of a file opened
## in memory (what a program sorts and colours by).
##
## Seen to fail, one change of a map at a time: every place, width, byte order, sign, scale,
## unit, label, bit number, block and extension number changed; every `(sentinel 0)`,
## `(when)` and manufacturer code removed; the revision range widened; the high byte of the
## serial number shown whenever it is not 0. In the converter:
## the typed blocks kept as extensions, the channel set's count left at theirs, every
## trace's blocks listed again, and extension #1's receiver line not carried over.

import std/[assertions, math, os, sets, strutils, tables]

import parseSEG
import parseSEG/io/memsink

const
  MapDir = currentSourcePath().parentDir / ".." / "vendormaps"
  TraceHeaderBlocks = 9 ## Vendor blocks 0xB0-0xB8 of a Rev 3.0 trace.
  VendorExtensions = 10 ## Extensions #2-#11 of a Rev 2.1 trace.
  Deg = 180.0 / PI
  ScalarBytes = [0xFF'u8, 0x9C] ## -100, big-endian.

type
  Maps = object
    ## The registry of every shipped map, and a file's facts for one revision.
    reg: VendorRegistry
    ctx: VendorContext

  Expected = object
    name: string
    value: float64
    unit: string

  Labels = seq[(int, string)]

func want(name: string, value: float64, unit = ""): Expected =
  Expected(name: name, value: value, unit: unit)

const
  DeviceLabels = @[
    (0x10, "G3i RAM"),
    (0x17, "Hawk Aux Unit"),
    (0x20, "G3i PSU"),
    (0x30, "Hawk FSU"),
    (0x31, "G3i FTU"),
    (0x32, "Quantum"),
    (0x33, ""),
  ]
  LockLabels = @[(1, "not locked to GPS"), (2, "locked to GPS"), (3, "")]
  InterfaceLabels = @[
    (0x15, "digital sensor, code 0x15"),
    (0x28, "digital sensor, code 0x28"),
    (0x30, "node sensor, code 0x30"),
    (0x31, "analog input, code 0x31"),
    (0x32, "digital sensor, code 0x32"),
    (0x33, "digital sensor, code 0x33"),
    (0x34, "analog input of a node, code 0x34"),
    (0x35, ""),
  ]
  TestFlags = [
    "resistance or telemetry test failed", "pulse, tilt or distortion test failed",
    "leakage or response test failed", "digital sensor tilt test failed",
    "resistance or telemetry test valid", "pulse, tilt or distortion test valid",
    "leakage or response test valid", "digital sensor tilt test valid",
  ]
  EditFlags =
    ["some samples set to zero", "whole trace set to zero", "", "", "", "", "", ""]
  StatusFlags = [
    "checksum error", "no answer in time", "sensor missing", "DAC updated", "clipped",
    "sensor restarted", "tilt out of range", "DAC update failed",
    "sensor string changed", "offset out of range", "", "", "", "", "", "",
  ]
  TypeStatusFlags = [
    "matching filter on", "orientation correction on", "input over range",
    "sensor restarted", "whole trace set to zero", "checksum error",
    "no answer in time", "offset filter is dynamic", "serious sensor fault",
    "arithmetic corrected", "orientation correction not valid", "DAC updated",
    "sensor tilted", "some samples set to zero", "", "",
  ]

proc maps(major, minor: int, manufacturer = 50): Maps =
  var log: DiagLog
  result.reg.loadVendorMaps([MapDir], log)
  doAssert log.len == 0, $log[0]
  result.ctx = VendorContext(
    format: skSegd,
    revision: VendorRevision(major: major, minor: minor),
    manufacturer: manufacturer,
    serial: -1,
    byteOrder: boBig,
  )

func rev3(m: Maps): bool =
  m.ctx.revision.major == 3

func at(m: Maps, blk, byteNumber: int): int =
  ## Index in a trace's extensions of a byte (from 1) of a block: by its type byte in
  ## Rev 3.0, by its extension number in Rev 2.1.
  32 * (if m.rev3: blk - 0xB0 else: blk - 2) + byteNumber - 1

func deadTrace(m: Maps): seq[byte] =
  ## The vendor blocks of a trace, all zero but for the type bytes of Rev 3.0.
  if m.rev3:
    result = newSeq[byte](32 * TraceHeaderBlocks)
    for i in 0 ..< TraceHeaderBlocks:
      result[32 * i + 31] = byte(0xB0 + i)
  else:
    result = newSeq[byte](32 * VendorExtensions)

proc distinctTrace(m: Maps, blocks: openArray[(int, int)], flip = 0): seq[byte] =
  ## Byte n of each of `blocks` (block, base) holds base + n, no value twice; `flip` is
  ## xor-ed into every byte. A block that no map reads is filled with 0xEE.
  result = m.deadTrace
  let used = if m.rev3: 31 else: 32
  for i in 0 ..< result.len:
    if i mod 32 < used:
      result[i] = 0xEE
  var seen: HashSet[byte]
  for (blk, base) in blocks:
    for n in 1 .. used:
      let v = byte((base + n) xor flip)
      doAssert not seen.containsOrIncl(v), "value twice"
      result[m.at(blk, n)] = v

proc decoded(m: Maps, ext: seq[byte]): OrderedTable[string, VendorValue] =
  ## Every field of a trace by name; no diagnostic, no name twice.
  let layout = if m.rev3: slRev3 else: slRev2
  let rec = SegdRecord(layout: layout)
  var log: DiagLog
  for blk in m.reg.decodeVendorAreas(
    m.ctx, rec, SegdTrace(layout: layout, extensions: ext), log
  ):
    doAssert blk.mapName == (if m.rev3: "mfr50-rev3" else: "mfr50-rev21"), blk.mapName
    for f in blk.fields:
      doAssert f.name notin result, "twice: " & f.name
      result[f.name] = f.value
  doAssert log.len == 0, $log[0]

proc fileBytes(m: Maps, traces: openArray[seq[byte]]): seq[byte] =
  ## A file of one record whose traces carry these vendor blocks.
  let exts = uint8(1 + traces[0].len div 32)
  var r = SegdRecord(
    layout: if m.rev3: slRev3 else: slRev2,
    format: some(sd8058),
    revision: SegdRevision(
      major: uint8(m.ctx.revision.major), minor: uint8(m.ctx.revision.minor)
    ),
    traceCount: traces.len,
  )
  r.gh1 = SegdGeneralHeader1(
    fileNumber: 1,
    formatCode: 8058,
    year: 24,
    additionalGhBlocks: if m.rev3: 2 else: 1,
    julianDay: 61,
    baseScanInterval16: if m.rev3: 16 else: 32,
    recordType: 8,
    recordLength: BcdAllF,
    scanTypesPerRecord: 1,
    channelSetsPerScanType: 1,
    manufacturerCode: 50,
  )
  if m.rev3:
    r.gh2Rev3 = SegdGeneralHeader2Rev3(
      extFileNumber: 1,
      revisionMajor: 3,
      extRecordLength: 1000,
      blockType: BlockTypeGeneralHeader2,
    )
    r.gh3 = SegdGeneralHeader3(blockType: BlockTypeGeneralHeader3)
    var cd = SegdChannelSetDescriptorRev3(
      scanTypeNumber: 1,
      channelSetNumber: 1,
      channelType: 0x10,
      endTime: 1000,
      numSamples: 1,
      descaleMultiplier: 1.0,
      channelsInSet: uint32(traces.len),
      samplingInterval: 1000,
      arrayForming: 1,
      traceHeaderExtensions: exts,
      verticalStack: 1,
      blockType1: BlockTypeChannelSet1,
      blockType2: BlockTypeChannelSet2,
      blockType3: BlockTypeChannelSet3,
    )
    for c in cd.description.mitems:
      c = ' '
    r.scanTypes = @[SegdScanType(layout: slRev3, descriptorsRev3: @[cd])]
  else:
    r.gh2 = some SegdGeneralHeader2(
      extFileNumber: 1,
      revisionMajor: 2,
      revisionMinor: 1,
      extRecordLength: 1000,
      blockNumber: 2,
    )
    r.scanTypes = @[
      SegdScanType(
        layout: slRev2,
        descriptors: @[
          SegdChannelSetDescriptor(
            scanTypeNumber: 1,
            channelSetNumber: 1,
            startTime: 1,
            endTime: 2,
            channelCount: traces.len,
            channelType: 1,
            gainControl: 1,
            traceHeaderExtensions: exts,
            verticalStack: 1,
            arrayForming: 1,
          )
        ],
      )
    ]
  var data = SegdRecordData(record: r)
  for i, ext in traces:
    var t = SegdTrace(layout: r.layout, index: i, numSamples: 1, extensions: ext)
    if m.rev3:
      t.ext1Rev3 = some(
        SegdTraceHeaderExt1Rev3(
          receiverLineNumber: 1204,
          receiverPointNumber: 5031,
          receiverPointIndex: 2,
          numSamples: 1,
          sensorType: 3,
          depthIndex: 1,
          blockType: BlockTypeTraceHeaderExt1,
        )
      )
    else:
      t.ext1 = some(SegdTraceHeaderExt1())
    t.header = SegdTraceHeader(
      fileNumber: 1,
      scanTypeNumber: 1,
      channelSetNumber: 1,
      traceNumber: i + 1,
      traceHeaderExtensions: exts,
    )
    t.samples = newSeq[byte](dataBytes(sd8058, 1))
    encodeSamples(sd8058, [1.0'f32], t.samples)
    data.traces.add t
  if m.rev3:
    computeRev3Sizes(data.record, data.traces)
  let sink = openMemSink("mfr50")
  doAssert writeSegd(sink, SegdData(records: @[data])).count(sevError) == 0
  result = sink.takeBytes()

proc openWith(m: Maps, traces: openArray[seq[byte]]): SeismicFile =
  result = openSeismicBytes(m.fileBytes(traces), "mfr50")
  doAssert result.len == traces.len

proc checkFields(m: Maps, ext: seq[byte], expected: openArray[Expected]) =
  ## The trace shows exactly `expected`, decoded and as columns of a file (with a dead
  ## trace after it, which has no value in any column).
  let got = m.decoded(ext)
  var f = m.openWith([ext, m.deadTrace])
  let ctx = vendorContext(f.index.segdRecords[0])
  var known: HashSet[string]
  for info in m.reg.vendorFieldNames(ctx):
    known.incl info.name
  for e in expected:
    doAssert e.name in got, e.name & " is not shown"
    let v = got[e.name]
    doAssert almostEqual(v.toFloat, e.value),
      e.name & " is " & $v.toFloat & ", not " & $e.value
    doAssert v.unit == e.unit, e.name & " has the unit " & v.unit
    let col = f.vendorColumn(m.reg, e.name)
    doAssert col.numbers[0] == v.toFloat and col.numbers[1].isNaN, "column " & e.name
    known.excl e.name
  doAssert got.len == expected.len, "fields shown: " & $got
  for name in known:
    doAssert f.vendorColumn(m.reg, name).absent == 2, "column " & name
  f.close()

proc checkLabels(
    m: Maps, base: seq[byte], name: string, blk, byteNumber: int, labels: Labels
) =
  ## The label of each value of a one-byte field; "" for a value without one.
  for (value, label) in labels:
    var ext = base
    ext[m.at(blk, byteNumber)] = byte(value)
    let v = m.decoded(ext)[name]
    doAssert v.intVal == value and v.label == label,
      name & " " & $value & ": " & v.label

proc checkFlags(
    m: Maps,
    base: seq[byte],
    name: string,
    blk, lowByte, highByte: int,
    names: openArray[string],
) =
  ## Each bit alone gives its own name; "" for a bit without one.
  for bit, flag in names:
    var ext = base
    ext[m.at(blk, lowByte)] = 0
    if highByte > 0:
      ext[m.at(blk, highByte)] = 0
    ext[m.at(blk, if bit < 8: lowByte else: highByte)] = byte(1 shl (bit mod 8))
    let v = m.decoded(ext)[name]
    doAssert v.intVal == 1 shl bit, name & " bit " & $bit & ": " & $v.intVal
    doAssert v.flags == (if flag.len > 0: @[flag] else: @[]),
      name & " bit " & $bit & ": " & $v.flags

proc main*() =
  let
    m3 = maps(3, 0)
    m21 = maps(2, 1)
    blocks3 = [(0xB0, 0), (0xB4, 0x80), (0xB7, 0x60), (0xB8, 0x20)]
    blocks21 = [(2, 0), (3, 0x20), (7, 0x60), (10, 0xA0), (11, 0xC0)]
    live3 = m3.distinctTrace(blocks3)
    live21 = m21.distinctTrace(blocks21)

  block converted_to_rev21_shows_no_maker_field:
    # The typed blocks of Rev 3.0 are not Rev 2.1 extensions: a map that reads those by
    # position must not meet them.
    let dir = getTempDir() / "tvendormfr50_" & $getCurrentProcessId()
    createDir(dir)
    defer:
      removeDir(dir)
    writeFile(dir / "r3.sgd", m3.fileBytes([live3, m3.deadTrace]))
    let log = convertSegdRevision(
      dir / "r3.sgd",
      dir / "r21.sgd",
      SegdConvertOptions(revision: SegdRevision(major: 2, minor: 1)),
    )
    doAssert log.count(sevWarning) + log.count(sevError) + log.count(sevFatal) == 0,
      $log
    for i in 0 ..< TraceHeaderBlocks:
      let text = "trace header blocks of type 0x" & toHex(0xB0 + i, 2)
      var listed = 0
      for d in log:
        if text in d.msg:
          inc listed
      doAssert listed == 1, text & ": " & $listed
    var f = openSeismic(dir / "r21.sgd")
    doAssert f.len == 2
    # What Rev 2 has a place for in extension #1 is carried over.
    let e = readSegd(dir / "r21.sgd").records[0].traces[0].ext1.get
    doAssert e.receiverLineNumber == 1204 and e.receiverPointNumber == 5031, $e
    doAssert e.receiverPointIndex == 2 and e.sensorType == 3, $e
    # The channel set announces what its traces carry: extension #1 alone.
    doAssert f.index.segdRecords[0].scanTypes[0].descriptors[0].traceHeaderExtensions ==
      1
    let names = m21.reg.vendorFieldNames(vendorContext(f.index.segdRecords[0]))
    doAssert names.len > 0
    for info in names:
      doAssert f.vendorColumn(m21.reg, info.name).absent == 2, "column " & info.name
    f.close()

  block loads_without_a_note:
    for file in ["mfr50-rev3.nif", "mfr50-rev21.nif"]:
      let m = loadVendorMap(readFile(MapDir / file), file)
      doAssert checkVendorMap(m).len == 0, file & ": " & $checkVendorMap(m)
    doAssert loadVendorMap(readFile(MapDir / "mfr50-rev3.nif")).version == 2

  block rev3_every_field:
    m3.checkFields(
      live3,
      [
        want("deviceCode", 0x01),
        want("sensorSerial", 0x030405),
        want("gpsTimeLock", 0x18),
        want("sensorTilt", 0x191A / 1000 * Deg, "deg"),
        want("channelOnPort", 0x1B),
        want("rmsNoise", cast[float32](0x0A0B0C0D'u32)),
        want("sensorTestFlags", 0x14),
        want("traceEditBits", 0x15),
        want("sensorStatus", 0x1617),
        want("sensorTest1", 0x0E0F),
        want("sensorTest2", 0x1011),
        want("sensorTest3", 0x1213),
        want("preampGain", 0x9D9C, "dB"),
        want("sensorInterface", 0x71),
        want("digitalSensorSerial", 0x78777675),
        want("sensorAzimuth", 0x7A79 / 10_000 * Deg, "deg"),
        want("sensorTypeStatus", 0x7F7E),
        want("builtInTest", 0x21),
        want("firstSampleTime", float64(0x3534333231302F2E'i64), "us GPS"),
        want("gpsTimeOrigin", 0x36),
      ],
    )

  block rev3_high_bits_are_not_a_sign:
    # The same bytes with the top bit turned over: only the 64-bit time is signed.
    m3.checkFields(
      m3.distinctTrace(blocks3, flip = 0x80),
      [
        want("deviceCode", 0x81),
        want("sensorSerial", 0x838485),
        want("gpsTimeLock", 0x98),
        want("sensorTilt", 0x999A / 1000 * Deg, "deg"),
        want("channelOnPort", 0x9B),
        want("rmsNoise", cast[float32](0x8A8B8C8D'u32)),
        want("sensorTestFlags", 0x94),
        want("traceEditBits", 0x95),
        want("sensorStatus", 0x9697),
        want("sensorTest1", 0x8E8F),
        want("sensorTest2", 0x9091),
        want("sensorTest3", 0x9293),
        want("preampGain", 0x1D1C, "dB"),
        want("sensorInterface", 0xF1),
        want("digitalSensorSerial", float64(0xF8F7F6F5'i64)),
        want("sensorAzimuth", 0xFAF9 / 10_000 * Deg, "deg"),
        want("sensorTypeStatus", 0xFFFE),
        want("builtInTest", 0xA1),
        want("firstSampleTime", float64(cast[int64](0xB5B4B3B2B1B0AFAE'u64)), "us GPS"),
      ],
    )

  block rev3_labels:
    m3.checkLabels(live3, "deviceCode", 0xB0, 1, DeviceLabels)
    m3.checkLabels(live3, "gpsTimeLock", 0xB0, 24, LockLabels)
    m3.checkLabels(live3, "sensorInterface", 0xB7, 17, InterfaceLabels)
    m3.checkLabels(
      live3, "gpsTimeOrigin", 0xB8, 22, @[(0, "GPS"), (1, "system clock"), (0x82, "")]
    )
    m3.checkFlags(live3, "sensorTestFlags", 0xB0, 20, 0, TestFlags)
    m3.checkFlags(live3, "traceEditBits", 0xB0, 21, 0, EditFlags)
    m3.checkFlags(live3, "sensorStatus", 0xB0, 23, 22, StatusFlags)
    m3.checkFlags(live3, "sensorTypeStatus", 0xB7, 30, 31, TypeStatusFlags)

  block rev3_gain_of_zero:
    # 0 dB is a gain; a trace without a kind of gain has none.
    var ext = live3
    ext[m3.at(0xB4, 28)] = 0
    ext[m3.at(0xB4, 29)] = 0
    doAssert m3.decoded(ext)["preampGain"].intVal == 0
    ext[m3.at(0xB4, 26)] = 0
    doAssert "preampGain" notin m3.decoded(ext)

  block serial_high_byte_only_when_part_of_the_number:
    # 0x10 belongs to the serial number; any other value is a constant of the maker.
    for (m, blk, codeAt, highAt) in [(m3, 0xB0, 1, 2), (m21, 2, 13, 0)]:
      for high in [0x0F, 0x10, 0x11, 0x20]:
        var ext = m.deadTrace
        ext[m.at(blk, codeAt)] = 0x32
        if highAt > 0:
          ext[m.at(blk, highAt)] = byte(high)
        else:
          ext[m.at(10, 8)] = byte(high)
        var expected = @[want("deviceCode", 0x32)]
        if high == 0x10:
          expected.add want("sensorSerialHighByte", 0x10)
        m.checkFields(ext, expected)

  block rev3_dead_trace:
    m3.checkFields(m3.deadTrace, [])
    # Without a device code nothing else of 0xB0 is shown.
    var ext = m3.deadTrace
    for n in 2 .. 31:
      ext[m3.at(0xB0, n)] = byte(n)
    m3.checkFields(ext, [])
    # A device that states nothing else: 0 is no serial, no tilt, no noise, no test result.
    ext = m3.deadTrace
    ext[m3.at(0xB0, 1)] = 0x32
    m3.checkFields(ext, [want("deviceCode", 0x32)])
    ext[m3.at(0xB0, 10)] = 0x3F # a noise of 0.5: only its first byte is not 0
    m3.checkFields(ext, [want("deviceCode", 0x32), want("rmsNoise", 0.5)])

  block rev21_every_field:
    # The coordinate scalar is not -100: it is shown, the position is not.
    let common = @[
      want("deviceCode", 0x0D),
      want("sensorSerial", 0x0E0F10),
      want("gpsTimeLock", 0x14),
      want("gpsTimeOrigin", 0xCF),
      want("firstSampleTime", float64(0x15161718191A1B1C'i64), "us GPS"),
      want("sensorTilt", 0x3D3E / 1000 * Deg, "deg"),
      want("channelOnPort", 0x3F),
      want("rmsNoise", cast[float32](0x36373839'u32)),
      want("sensorTestFlags", 0x35),
      want("traceEditBits", 0x3A),
      want("sensorStatus", 0x3B3C),
      want("sensorTest1", 0x2F30),
      want("sensorTest2", 0x3132),
      want("sensorTest3", 0x3334),
      want("preampGain", 0x7A79, "dB"),
      want("sensorInterface", 0xAB),
      want("digitalSensorSerial", float64(0xB2B1B0AF'i64)),
      want("sensorAzimuth", 0xB4B3 / 10_000 * Deg, "deg"),
      want("sensorTypeStatus", 0xB9B8),
      want("builtInTest", 0xBA),
    ]
    m21.checkFields(live21, common & want("coordScalar", 0x2D2E))
    # With it, in hundredths.
    var ext = live21
    for i, b in ScalarBytes:
      doAssert b notin live21, "value twice"
      ext[m21.at(3, 13 + i)] = b
    m21.checkFields(
      ext,
      common &
        @[
          want("coordScalar", -100),
          want("positionEasting", 0x21222324 / 100),
          want("positionNorthing", 0x25262728 / 100),
          want("positionElevation", 0x292A2B2C / 100),
        ],
    )

  block rev21_high_bits:
    # The same bytes with the top bit turned over: positions, scalar and time are signed.
    var ext = m21.distinctTrace(blocks21, flip = 0x80)
    for i, b in ScalarBytes:
      ext[m21.at(3, 13 + i)] = b
    m21.checkFields(
      ext,
      [
        want("deviceCode", 0x8D),
        want("sensorSerial", 0x8E8F90),
        want("gpsTimeLock", 0x94),
        want("gpsTimeOrigin", 0x4F),
        want("firstSampleTime", float64(cast[int64](0x95969798999A9B9C'u64)), "us GPS"),
        want("coordScalar", -100),
        want("positionEasting", float64(cast[int32](0xA1A2A3A4'u32)) / 100),
        want("positionNorthing", float64(cast[int32](0xA5A6A7A8'u32)) / 100),
        want("positionElevation", float64(cast[int32](0xA9AAABAC'u32)) / 100),
        want("sensorTilt", 0xBDBE / 1000 * Deg, "deg"),
        want("channelOnPort", 0xBF),
        want("rmsNoise", cast[float32](0xB6B7B8B9'u32)),
        want("sensorTestFlags", 0xB5),
        want("traceEditBits", 0xBA),
        want("sensorStatus", 0xBBBC),
        want("sensorTest1", 0xAFB0),
        want("sensorTest2", 0xB1B2),
        want("sensorTest3", 0xB3B4),
        want("preampGain", 0xFAF9, "dB"),
        want("sensorInterface", 0x2B),
        want("digitalSensorSerial", 0x3231302F),
        want("sensorAzimuth", 0x3433 / 10_000 * Deg, "deg"),
        want("sensorTypeStatus", 0x3938),
        want("builtInTest", 0x3A),
      ],
    )

  block rev21_time_origin:
    m21.checkLabels(
      live21, "gpsTimeOrigin", 11, 15, @[(0, "GPS"), (1, "system clock"), (2, "")]
    )
    # A trace without the stamp's copy states no origin.
    var ext = live21
    ext[m21.at(11, 13)] = 0
    doAssert "gpsTimeOrigin" notin m21.decoded(ext)

  block rev21_labels:
    m21.checkLabels(live21, "deviceCode", 2, 13, DeviceLabels)
    m21.checkLabels(live21, "gpsTimeLock", 2, 20, LockLabels)
    m21.checkLabels(live21, "sensorInterface", 10, 11, InterfaceLabels)
    m21.checkFlags(live21, "sensorTestFlags", 3, 21, 0, TestFlags)
    m21.checkFlags(live21, "traceEditBits", 3, 26, 0, EditFlags)
    m21.checkFlags(live21, "sensorStatus", 3, 28, 27, StatusFlags)
    m21.checkFlags(live21, "sensorTypeStatus", 10, 24, 25, TypeStatusFlags)

  block rev21_gain_of_zero:
    var ext = live21
    ext[m21.at(7, 25)] = 0
    ext[m21.at(7, 26)] = 0
    doAssert m21.decoded(ext)["preampGain"].intVal == 0
    ext[m21.at(7, 23)] = 0
    doAssert "preampGain" notin m21.decoded(ext)

  block rev21_dead_and_auxiliary_trace:
    m21.checkFields(m21.deadTrace, [])
    # Without a device code nothing else of extension #2 is shown.
    var ext = m21.deadTrace
    for n in 14 .. 28:
      ext[m21.at(2, n)] = byte(n)
    m21.checkFields(ext, [])
    # A device that states nothing else: 0 is no serial and no time.
    ext = m21.deadTrace
    ext[m21.at(2, 13)] = 0x32
    m21.checkFields(ext, [want("deviceCode", 0x32)])
    # An auxiliary trace states the scalar and no position: it is not at 0, 0.
    ext = m21.deadTrace
    for i, b in ScalarBytes:
      ext[m21.at(3, 13 + i)] = b
    m21.checkFields(ext, [want("coordScalar", -100)])
    ext[m21.at(3, 22)] = 0x3F # a noise of 0.5: only its first byte is not 0
    m21.checkFields(ext, [want("coordScalar", -100), want("rmsNoise", 0.5)])

  block one_map_per_file:
    # Of all shipped maps, one applies to each revision, and none to the others.
    for (major, minor, manufacturer, name) in [
      (3, 0, 50, "mfr50-rev3"),
      (2, 1, 50, "mfr50-rev21"),
      (2, 0, 50, ""),
      (3, 1, 50, ""),
      (3, 0, 9, ""),
      (2, 1, 9, ""),
    ]:
      let m = maps(major, minor, manufacturer)
      var names: seq[string]
      for one in m.reg.maps:
        if one.applies(m.ctx):
          names.add one.name
      doAssert names == (if name.len > 0: @[name] else: @[]), $names

when isMainModule:
  main()
