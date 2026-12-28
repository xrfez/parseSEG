## Station headers in new SEG-Y files built from keys, for files and bytes.
## The fixtures are generated here and in tools/demofiles.

##
## Seen to fail first, by breaking the code and restoring it:
## - revisions_orders_and_sinks wrote the wrong receiver line, byte order or
##   NaN, gave the binary header the wrong maximum or omitted the per-trace
##   count, put Layout after EndText, lost the extended sample count
##   or overrides, and changed samples or caller text in the station writer.
##   Writing the extension or Layout unconditionally also failed this block.
## - converters_and_survey wrote a wrong receiver point for the shot: the
##   source still joined, but the receiver's coordinates were missing.
## - reused_station_buffer allocated a replacement extension on every call.
## - stanza_calls_and_empty_file removed the duplicate Layout refusal or matched
##   only its canonical spelling, skipped a caller stanza, or skipped writing
##   the headers on close of an empty writer. A refusal that still said the
##   reader takes the first Layout stanza failed the message check. With the
##   field off, taking the first of two Layout stanzas (iline at byte 9, not
##   21) failed the last-stanza check.
## - old_revisions removed the Rev 2 requirement.

import std/[assertions, math, os, strutils]

import parseSEG
import parseSEG/common/endians
import parseSEG/private/segyencode
import parseSEG/segy/[reader, traceheader]

import ./utils/testutils
import ../tools/demofiles

const
  MaxAddlOffset = 3507 - 1
  CountOffset = TraceHeaderSize + 157 - 1
  StandardHeaders = 2 * TraceHeaderSize
  RecordingOffset = 41 - 1
  RecordingEnd = 50

template expectValueError(message: string, body: untyped) =
  try:
    body
    doAssert false, "expected ValueError containing " & message
  except ValueError as e:
    doAssert message in e.msg, e.msg

proc keys(i: int): TraceKeys =
  result = initTraceKeys()
  let shift = float64(i * 10)
  result.intervalUs = 2000
  result.record = 3 + shift
  result.srcLine = 11 + shift
  result.srcPoint = 22.5 + shift
  result.srcIndex = int16(i + 1)
  result.rcvLine = 44 + shift
  result.rcvPoint = 55.5 + shift
  result.rcvIndex = int16(i + 4)
  result.sensorType = uint8(i + 2)
  result.component = uint8(i + 3)

proc assertStations(actual, expected: TraceKeys) =
  doAssert actual.srcLine == expected.srcLine, "source line"
  doAssert actual.srcPoint == expected.srcPoint, "source point"
  doAssert actual.srcIndex == expected.srcIndex, "source index"
  doAssert actual.rcvLine == expected.rcvLine, "receiver line"
  doAssert actual.rcvPoint == expected.rcvPoint, "receiver point"
  doAssert actual.rcvIndex == expected.rcvIndex, "receiver index"

proc layoutText(f: SeismicFile): string =
  let ext = f.index.segy.extended
  let i = ext.find("SEG:Layout")
  doAssert i >= 0, "SEG:Layout is missing"
  result = ext.stanzaText(ext.stanzas[i])

func binaryHeaderCount(bytes: openArray[byte], minor: uint8, order: ByteOrder): uint32 =
  if minor == 0:
    result = getNum[uint32](bytes, MaxAddlOffset, order)
  else:
    result = getNum[uint16](bytes, MaxAddlOffset, order)

proc traceHeaderBytes(f: SeismicFile, bytes: openArray[byte], i: int): seq[byte] =
  let e = f.traceEntry(i)
  result = bytes[int(e.offset) ..< int(e.offset) + int(e.headerBytes)]

proc writeRows(w: var SeismicWriter) =
  for i in 0 ..< 3:
    var k = keys(i)
    if i == 2:
      k.srcLine = NaN
      k.srcPoint = NaN
      k.rcvLine = NaN
      k.rcvPoint = NaN
    let n = if i == 1: 65536 else: 3
    var row = newSeq[float32](n)
    row[0] = float32(i + 1)
    row[^1] = -float32(i + 1)
    w.writeTrace(
      k,
      row,
      [
        headerOverride("trace.numHorzStacked", i + 7),
        headerOverride("ext1.extSourceX", 100.25 + float64(i)),
      ],
      channelType = sctTimeBreak,
    )

proc main*() =
  let tmp = scratchDir("parseseg_twritestations")

  block revisions_orders_and_sinks:
    for minor in 0'u8 .. 1'u8:
      for order in [boBig, boLittle, boPairSwapped]:
        var opts = SegyOutputOptions(
          revision: SegyRevision(major: 2, minor: minor),
          byteOrder: order,
          text: @["CALLER'S TEXT"],
          stationHeader: true,
        )
        let path = tmp / "stations.sgy"
        var disk = openSeismicWriter(path, opts)
        disk.writeRows()
        doAssert not disk.close().hasErrors
        var memory = openSeismicWriterBytes(opts)
        memory.writeRows()
        let bytes = memory.finishBytes()
        doAssert bytes == readBytes(path), "file and memory write different bytes"
        doAssert bytes.binaryHeaderCount(minor, order) == 2, "binary header count"
        var f = openSeismic(path, keys = true)
        let ext = f.index.segy.extended
        doAssert f.index.segy.binary.numExtTextHeaders == 2, "extended text count"
        doAssert ext.recordCount == 2 and ext.hasEndText, "Layout and EndText records"
        doAssert ext.find("SEG:Layout") == 0, "Layout must be before EndText"
        doAssert f.len == 3, "all traces must be indexed"
        for i in 0 ..< f.len:
          let k = f.traceKeys(i)
          if i < 2:
            k.assertStations(keys(i))
          else:
            doAssert k.srcLine.isNaN and k.srcPoint.isNaN, "unknown source station"
            doAssert k.rcvLine.isNaN and k.rcvPoint.isNaN, "unknown receiver station"
          doAssert f.traceField(i, "trace.numHorzStacked").toFloat == float64(i + 7)
          doAssert f.traceField(i, "ext1.extSourceX").toFloat == 100.25 + float64(i)
          let h = f.traceHeaderBytes(bytes, i)
          doAssert h.len == 3 * TraceHeaderSize, "station header size"
          doAssert getNum[uint16](h, CountOffset, order) == 2, "trace header count"
          doAssert getNum[int16](h, StandardHeaders + 36, order) ==
            int16(keys(i).sensorType)
          doAssert getNum[int16](h, StandardHeaders + 38, order) ==
            int16(keys(i).component)
          doAssert getNum[int16](h, StandardHeaders + 48, order) == 0,
            "SEG-D channel type"
        doAssert f.traceEntry(1).numSamples == 65536, "extended sample count"
        var b = openSeismicBytes(bytes, "stations", keys = true)
        doAssert b.len == 3
        for i in 0 ..< 2:
          b.traceKeys(i).assertStations(keys(i))
        b.close()

        opts.stationHeader = false
        var plain = openSeismicWriterBytes(opts)
        plain.writeRows()
        let plainBytes = plain.finishBytes()
        var p = openSeismicBytes(plainBytes, "plain")
        doAssert p.len == f.len
        doAssert bytes[0 ..< TextHeaderSize] == plainBytes[0 ..< TextHeaderSize],
          "caller textual header changed"
        doAssert p.index.segy.extended.find("SEG:Layout") == -1
        doAssert p.index.segy.binary.numExtTextHeaders == 1
        doAssert plainBytes.binaryHeaderCount(minor, order) == 1
        for i in 0 ..< p.len:
          let withHeader = f.traceHeaderBytes(bytes, i)
          let withoutHeader = p.traceHeaderBytes(plainBytes, i)
          doAssert withoutHeader.len == StandardHeaders
          doAssert getNum[uint16](withoutHeader, CountOffset, order) == 1
          doAssert withHeader[0 ..< CountOffset] == withoutHeader[0 ..< CountOffset]
          doAssert withHeader[CountOffset + 2 ..< StandardHeaders] ==
            withoutHeader[CountOffset + 2 ..< StandardHeaders]
          let start = int(f.traceEntry(i).offset) + withHeader.len
          let plainStart = int(p.traceEntry(i).offset) + withoutHeader.len
          let n = int(f.traceEntry(i).numSamples) * sizeof(float32)
          doAssert bytes[start ..< start + n] ==
            plainBytes[plainStart ..< plainStart + n]
        p.close()
        f.close()

  block converters_and_survey:
    let segd = tmp / "shot.sgd"
    let seg2 = tmp / "line.sg2"
    writeRecordSegd(segd)
    writeLineSeg2(seg2)
    for src in [segd, seg2]:
      let dst = tmp / "converted.sgy"
      doAssert not convertFile(src, dst).isFatal
      let convertedBytes = readBytes(dst)
      var input = openSeismic(src, keys = true)
      var converted = openSeismic(dst, keys = true)
      doAssert converted.len == input.len and input.len > 0
      var g = initSurveyGeometry()
      var station = openSeismicWriterBytes(SegyOutputOptions(stationHeader: true))
      var plain = openSeismicWriterBytes(SegyOutputOptions())
      for i in 0 ..< input.len:
        let k = input.traceKeys(i)
        let row = input.readTraces(i .. i)
        var samples = newSeq[float32](int(input.traceEntry(i).numSamples))
        for j in 0 ..< samples.len:
          samples[j] = row[0, j]
        station.writeTrace(k, samples)
        plain.writeTrace(k, samples)
        if src == segd:
          g.addSource(k.srcLine, k.srcPoint, k.srcIndex, 500000, 6_000_000)
          g.addReceiver(k.rcvLine, k.rcvPoint, k.rcvIndex, 500100, 6_000_000)
      let bytes = station.finishBytes()
      var f = openSeismicBytes(bytes, "keyed", keys = true)
      doAssert f.len == converted.len
      doAssert f.layoutText == converted.layoutText, "converter Layout text differs"
      for i in 0 ..< f.len:
        let h = f.traceHeaderBytes(bytes, i)[StandardHeaders .. ^1]
        let c = converted.traceHeaderBytes(convertedBytes, i)[StandardHeaders .. ^1]
        doAssert h[0 ..< RecordingOffset] == c[0 ..< RecordingOffset],
          "converter station fields differ"
        doAssert h[RecordingEnd .. ^1] == c[RecordingEnd .. ^1],
          "converter station header name or padding differs"
        doAssert getNum[int32](h, RecordingOffset, boBig) == 0, "SEG-D record"
        doAssert getNum[int32](h, RecordingOffset + 4, boBig) == -1, "SEG-D channel set"
        doAssert getNum[int16](h, RecordingOffset + 8, boBig) == 0, "SEG-D channel type"
      var p = openSeismicBytes(plain.finishBytes(), "plain", keys = true)
      if src == segd:
        doAssert p.applySurvey(g) == 0, "survey joined a trace without stations"
        doAssert f.applySurvey(g) == input.len, "survey missed a trace with stations"
        for i in 0 ..< f.len:
          let joined = f.traceKeys(i)
          doAssert joined.srcX == 500000 and joined.rcvX == 500100,
            "survey missed a source or receiver station"
      p.close()
      f.close()
      converted.close()
      input.close()

  block reused_station_buffer:
    var t: SegyTrace
    let k = keys(0)
    let rev = SegyRevision(major: 2, minor: 1)
    t.keysToHeaders(k, 3, 1, rev, ext1 = true)
    t.writeStationHeader(k, 0, -1, 0, boBig)
    let storage = addr t.proprietary[0]
    let next = keys(1)
    t.keysToHeaders(next, 3, 2, rev, ext1 = true)
    t.writeStationHeader(next, 0, -1, 0, boBig)
    doAssert addr(t.proprietary[0]) == storage, "station buffer was reallocated"

  block stanza_calls_and_empty_file:
    for stations in [true, false]:
      let path = tmp / "empty.sgy"
      var w = openSeismicWriter(path, SegyOutputOptions(stationHeader: stations))
      w.addStanza("local", "notes", [byte 42])
      if stations:
        expectValueError("the last one counts"):
          w.addStanza("SEG", "Layout", [byte 42])
        expectValueError("the last one counts"):
          w.addTextStanza("seg ", " layout", "<segy-layout/>")
      else:
        w.addStanza("SEG", "Layout", [byte 42])
        w.addTextStanza("seg ", " layout", "<segy-layout/>")
      doAssert not w.close().hasErrors
      var f = openSeismic(path)
      doAssert f.isOpen and f.kind == skSegy and f.len == 0,
        "empty SEG-Y did not reopen"
      let ext = f.index.segy.extended
      doAssert ext.find("local:notes") >= 0, "caller stanza is missing"
      doAssert ext.find("SEG:Layout") >= 0, "Layout is missing"
      doAssert ext.hasEndText, "EndText is missing after adding a stanza"
      doAssert int(f.index.segy.binary.numExtTextHeaders) == ext.recordCount
      f.close()
    # The refusal rests on this: of two Layout stanzas the reader takes the last.
    let path = tmp / "lastlayout.sgy"
    var w = openSeismicWriter(path, SegyOutputOptions(stationHeader: false))
    w.addTextStanza(
      "SEG", "Layout",
      """<segy-layout><entry name="iline" byte="9" type="int4"/></segy-layout>""",
      "text/xml",
    )
    w.addTextStanza(
      "SEG", "Layout",
      """<segy-layout><entry name="iline" byte="21" type="int4"/></segy-layout>""",
      "text/xml",
    )
    doAssert not w.close().hasErrors
    var f = openSeismic(path)
    var won = 0
    for e in f.index.segy.layoutOf.entriesFor("iline"):
      won = e.bytePos
    doAssert won == 21, "of two Layout stanzas the reader did not take the last"
    f.close()

  block old_revisions:
    for major in 0'u8 .. 1'u8:
      let empty = tmp / ("rev" & $major)
      createDir(empty)
      let opts =
        SegyOutputOptions(revision: SegyRevision(major: major), stationHeader: true)
      expectValueError("station header needs Rev 2"):
        discard openSeismicWriter(empty / "refused.sgy", opts)
      for (_, path) in walkDir(empty):
        doAssert false, "refused writer left " & path
      expectValueError("station header needs Rev 2"):
        discard openSeismicWriterBytes(opts)

when isMainModule:
  main()
