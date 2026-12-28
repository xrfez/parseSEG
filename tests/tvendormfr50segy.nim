## Manufacturer code 50's SEG-Y Rev 0 trace fields, read through the trace decoder and
## the columns of an open file, with every shipped map loaded. A trace is read only where
## bytes 179-180 hold 0x93 0x13, header revision 5011 in little-endian order, so a
## big-endian copy shows nothing, even when its text still says "Little Endian".
##
## Seen failing with the map missing (no vendor fields), then with each field's place,
## width, byte order and zero sentinel changed or removed individually, and with each
## condition and match clause removed individually. The target's match on bytes 179-180 was
## removed, moved by a byte, cut to either byte and turned around; with the map that took any
## revision but 0 instead, the copy converted to big-endian showed wrong numbers.
## Also seen failing with `(sentinel 0)` added to gpsTimeOrigin (trace 7 then shows nothing)
## and with the serial high byte's condition widened to `(range 1 16)` (trace 3 holds 15).

import std/[assertions, math, options, os, sequtils, strutils, tables]

import parseSEG

import ./utils/testutils

const
  MapName = "mfr50-segy-rev0"
  MapDir = currentSourcePath().parentDir / ".." / "vendormaps"
  Stations = "C37 SOURCE AND RECEIVER LINE AND POINT NUMBERS ARE X 100 IN TRACE HEADERS"
  Endian = "C38 Little Endian"
  Text = Stations.alignLeft(80) & Endian
  FileHeaderSize = TextHeaderSize + BinaryHeaderSize
  TraceSize = TraceHeaderSize + 4 # one IEEE float sample
  TraceCount = 8
  ToConvert* = 4
    ## The traces converted to big-endian. The swap would turn the bytes of trace 4, already
    ## the other way round, into the revision the map reads.

proc writeMfr50Segy*(
    path: string, text = Text, rev = 0, order = boLittle, traces = TraceCount
) =
  ## Writes `traces` synthetic traces with different serial high bytes and times. Traces
  ## 0, 2, 3 and 7 have header revision 5011 in the file's byte order; 1 has 0, 4 has its
  ## bytes the other way round for a little-endian file, 5 and 6 differ from it in one byte.
  ## Trace 7 repeats trace 0 with a first sample time of 1 and origin 0 (GPS).
  var b = newSeq[byte](FileHeaderSize + traces * TraceSize)
  for i, c in text:
    b[i] = byte(c)
  proc put(at, width, value: int) =
    for i in 0 ..< width:
      let shift = 8 * (if order == boLittle: i else: width - 1 - i)
      b[at + i] = byte((value shr shift) and 0xFF)

  put(TextHeaderSize + 16, 2, 2000)
  put(TextHeaderSize + 20, 2, 1)
  put(TextHeaderSize + 24, 2, 5)
  b[TextHeaderSize + 300] = byte(rev)
  if rev >= 1:
    put(TextHeaderSize + 302, 2, 1)

  for i in 0 ..< traces:
    let at = FileHeaderSize + i * TraceSize
    put(at, 4, i + 1)
    put(at + 36, 4, 12345)
    put(at + 70, 2, 0xFF9C)
    put(at + 114, 2, 1)
    put(at + 116, 2, 2000)
    for j, station in [10000, 31600, 51900, 10050]:
      put(at + 180 + j * 4, 4, station)

    template bytes(first: int, values: varargs[byte]) =
      for j, value in values:
        b[at + first - 1 + j] = value

    # Neighbors outside the fields are nonzero too, so a shifted or wider read differs.
    bytes(91, 0x43, 0x65, 0x87, 0xA9, 0xCB)
    bytes(120, 0x23, 0x45, 0x67, 0x89)
    bytes(178, 0x21)
    put(at + 178, 2, 5011)
    bytes(197, 0x21, 0x43, 0xE5, 0x10, 0x32, 2, 0x31, 0x87)
    bytes(212, 0x12, 0x34, 0xF6, 0x78)
    bytes(230, 0x98, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11, 0, 1, 0x76)
    case i
    of 1:
      bytes(179, 0, 0) # everything else remains filled
    of 2:
      bytes(92, 0, 0, 0)
      bytes(121, 0, 0)
      bytes(197, 0, 0, 0, 0x20, 0, 0, 0)
      bytes(213, 0, 0)
      bytes(231, 0, 0, 0, 0, 0, 0, 0, 0) # the origin byte still says system clock
    of 3:
      bytes(200, 0x0F, 0x31, 1, 0x34)
      bytes(231, 0xF7, 0xF8, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0)
    of 4:
      bytes(179, 0x13, 0x93)
    of 5:
      bytes(179, 0x94, 0x13)
    of 6:
      bytes(179, 0x93, 0x12)
    of 7:
      bytes(231, 1, 0, 0, 0, 0, 0, 0, 0, 0)
    else:
      discard
  writeBytes(path, b)

func integer(value: int64, unit = "", label = ""): VendorValue =
  VendorValue(kind: vvInt, intVal: value, unit: unit, label: label)

type ExpectedField = object
  name: string
  enc: VendorEncoding
  value: array[TraceCount, Option[VendorValue]]

func field(
    name: string,
    enc: VendorEncoding,
    first: VendorValue,
    third = none(VendorValue),
    fourth = none(VendorValue),
    seventh = none(VendorValue),
): ExpectedField =
  ## A field of traces 0, 2, 3 and 7; the others have another header revision and show none.
  ## Trace 7 repeats trace 0 unless `seventh` says otherwise.
  result = ExpectedField(name: name, enc: enc)
  result.value[0] = some(first)
  result.value[2] = third
  result.value[3] = fourth
  result.value[TraceCount - 1] =
    if seventh.isSome:
      seventh
    else:
      some(first)

const
  Tilt = VendorValue(
    kind: vvFloat, floatVal: 0xF634.float64 * 0.001 * 180.0 / PI, unit: "deg"
  )
  Fields = [
    field(
      "preampGain",
      veU16,
      integer(0x67_45, "dB"),
      some(integer(0, "dB")),
      some(integer(0x67_45, "dB")),
    ),
    field(
      "channelOnPort", veU24, integer(0xA9_87_65), fourth = some(integer(0xA9_87_65))
    ),
    field(
      "sensorSerial", veU24, integer(0xE5_43_21), fourth = some(integer(0xE5_43_21))
    ),
    field("sensorSerialHighByte", veU8, integer(0x10)),
    field(
      "deviceCode",
      veU8,
      integer(0x32, label = "Quantum"),
      fourth = some(integer(0x31, label = "G3i FTU")),
    ),
    field(
      "gpsTimeLock",
      veU8,
      integer(2, label = "locked to GPS"),
      fourth = some(integer(1, label = "not locked to GPS")),
    ),
    field(
      "sensorInterface",
      veU8,
      integer(0x31, label = "analog input, code 0x31"),
      fourth = some(integer(0x34, label = "analog input of a node, code 0x34")),
    ),
    field("sensorTilt", veU16, Tilt, fourth = some(Tilt)),
    field(
      "firstSampleTime",
      veI64,
      integer(0x0011_2233_4455_6677'i64, "us GPS"),
      fourth = some(integer(-0x0102_0304_0506_0709'i64, "us GPS")),
      seventh = some(integer(1, "us GPS")),
    ),
    field(
      "gpsTimeOrigin",
      veU8,
      integer(1, label = "system clock"),
      seventh = some(integer(0, label = "GPS")),
    ),
  ]

proc main*() =
  ## Checks the shipped map against a SEG-Y file with known trace bytes.
  let tmp = scratchDir("parseseg_tvendormfr50segy")
  let path = tmp / "synthetic.sgy"
  var reg: VendorRegistry
  var log: DiagLog
  reg.loadVendorMaps([MapDir], log)
  let dataMap = loadVendorMap(readFile(MapDir / "mfr50-rev3.nif"))

  block trace_and_column:
    writeMfr50Segy(path)
    let data = readSegyHeaders(path)
    doAssert data.file.byteOrder == boLittle and data.file.revision.major == 0
    doAssert data.traces.len == TraceCount
    var f = openSeismic(path, keys = true, opts = OpenOptions(vendors: reg))
    defer:
      f.close()
    let keys = f.traceKeys(0)
    doAssert f.index.vendorLayout
    doAssert keys.rcvLine == 100 and keys.rcvPoint == 316
    doAssert keys.srcLine == 519 and keys.srcPoint == 100.5
    doAssert abs(keys.offset - 123.45) < 1e-9
    let infos = reg.vendorFieldNames(f)
    doAssert infos.len == Fields.len, "shipped SEG-Y vendor fields: " & $infos.len
    let m = loadVendorMap(readFile(MapDir / (MapName & ".nif")))
    doAssert m.targets.len == 1 and m.version == 1
    doAssert m.targets[0].kind == vtTraceHeaderBytes
    var context = vendorContext(data.file)
    context.format = skSegd
    doAssert not m.applies(context), "format guard accepts SEG-D"
    var decoded: array[TraceCount, Table[string, VendorValue]]
    for i, trace in data.traces:
      let blocks = reg.decodeVendorAreas(data.file, trace, log)
      doAssert blocks.len == int(i in [0, 2, 3, 7]), "blocks of trace " & $i
      for b in blocks:
        doAssert b.name == "segyHeader" and b.mapName == MapName
        for item in b.fields:
          doAssert item.name notin decoded[i]
          decoded[i][item.name] = item.value
    doAssert log.len == 0, $log
    for spec in Fields:
      let first = spec.value[0].get
      let name = spec.name
      let plan = m.targets[0].fields.filterIt(it.name == name)
      doAssert plan.len == 1 and plan[0].enc == spec.enc, name & " encoding"
      if plan[0].len > 1:
        doAssert plan[0].order == some(boLittle), name & " explicit byte order"
      if first.label.len > 0:
        for target in dataMap.targets:
          for other in target.fields:
            if other.name == name:
              doAssert plan[0].enums == other.enums, name & " labels differ from SEG-D"
      let info = infos.filterIt(it.name == name)
      doAssert info.len == 1 and info[0].kind == first.kind and
        info[0].unit == first.unit, name & " column metadata"
      doAssert info[0].hasLabels == (first.label.len > 0) and info[0].level == vlTrace
      let col = f.vendorColumn(reg, name)
      doAssert col.kind == first.kind and col.unit == first.unit
      let exact =
        if first.kind == vvInt:
          f.vendorColumnInt(reg, name)
        else:
          VendorColumnInt()
      var absent = 0
      for i, value in spec.value:
        let where = name & " on trace " & $i
        doAssert (name in decoded[i]) == value.isSome, where & " presence"
        if value.isSome:
          let want = value.get
          let got = decoded[i][name]
          doAssert got.kind == want.kind and got.unit == want.unit,
            where & " kind or unit"
          doAssert got.label == want.label, where & " label"
          doAssert abs(col.numbers[i] - want.toFloat) < 1e-9, where & " column value"
          if want.kind == vvInt:
            doAssert got.intVal == want.intVal, where & " integer value"
            doAssert exact.present[i] and exact.values[i] == want.intVal,
              where & " exact column"
          else:
            doAssert abs(got.floatVal - want.floatVal) < 1e-9, where & " float value"
        else:
          inc absent
          doAssert col.numbers[i].isNaN, where & " absent column value"
          if first.kind == vvInt:
            doAssert not exact.present[i], where & " absent exact column value"
      doAssert col.absent == absent, name & " column absent count"

  block match_clauses:
    for (text, rev, order) in [
      (Stations, 0, boLittle),
      (Endian, 0, boLittle),
      (Text, 1, boLittle),
      (Stations, 0, boBig),
      (Text.toLowerAscii, 0, boLittle),
    ]:
      writeMfr50Segy(path, text, rev, order)
      let data = readSegyHeaders(path)
      doAssert data.file.byteOrder == order and data.file.revision.major.int == rev
      doAssert data.traces.len == TraceCount
      doAssert reg.decodeVendorAreas(data.file, data.traces[0], log).len == 0,
        "unexpected vendor fields for " & $rev & " " & $order & " " & text
      var f = openSeismic(path, opts = OpenOptions(vendors: reg))
      doAssert reg.vendorFieldNames(f).len == 0
      f.close()

  block big_endian_copy:
    # The text of each still says "Little Endian", so the map applies to the file and only
    # the header revision keeps its traces out.
    let copy = tmp / "copy.sgy"
    writeMfr50Segy(path, traces = ToConvert)
    let converted =
      convertFile(path, copy, ConvertOptions(revision: SegyRevision(major: 0)))
    doAssert not converted.isFatal, $converted
    writeMfr50Segy(path, order = boBig)
    for (file, count) in [(copy, ToConvert), (path, TraceCount)]:
      let data = readSegyHeaders(file)
      doAssert data.file.byteOrder == boBig and data.file.revision.major == 0
      doAssert data.traces.len == count
      doAssert loadVendorMap(readFile(MapDir / (MapName & ".nif"))).applies(
        vendorContext(data.file)
      ), "the text lost a sentence"
      for i, trace in data.traces:
        let blocks = reg.decodeVendorAreas(data.file, trace, log)
        doAssert blocks.len == 0,
          "vendor fields on big-endian trace " & $i & ": " & $blocks
      var f = openSeismic(file, opts = OpenOptions(vendors: reg))
      for spec in Fields:
        doAssert f.vendorColumn(reg, spec.name).absent == count,
          spec.name & " in a big-endian column"
      f.close()
    doAssert log.len == 0, $log

when isMainModule:
  main()
