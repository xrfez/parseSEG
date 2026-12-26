## Vendor maps: loader, validator, matcher, decoding, code decoders (task 4.5).
## Seen failing for `(deadTraceEdit)`: codes 0 to 2 were taken with the lower bound at 0,
## 256 with the upper bound gone, an empty clause and `(deadTraceEdit 3 x)` without their
## checks, a map of the clause alone was refused as one with nothing in it, and the least
## specific map won with the comparison of the specificities turned round.

import std/[assertions, os, math, strutils]

import parseSEG/common/[ibmfloat, ebcdic]

import parseSEG/segd/[reader as segdreader]

import parseSEG/segy/[reader as segyreader]

import parseSEG/vendor/apply

import ./utils/testutils

const here = currentSourcePath().parentDir

proc ctxAcme(): VendorContext =
  VendorContext(
    format: skSegd,
    revision: VendorRevision(major: 2, minor: 1),
    manufacturer: 99,
    serial: 77,
    byteOrder: boBig,
  )

proc decodeInto(
    reg: VendorRegistry,
    ctx: VendorContext,
    area: VendorArea,
    bytes: openArray[byte],
    blk: var VendorBlock,
    log: var DiagLog,
): bool =
  ## `decode`, keeping the block (if any) in `blk`.
  let b = reg.decode(ctx, area, bytes, log)
  if b.isSome:
    blk = b.get
  b.isSome

proc area(kind: VendorTargetKind, blockIndex = -1, ext = -1): VendorArea =
  VendorArea(kind: kind, blockIndex: blockIndex, blockType: -1, extIndex: ext)

proc block1(): seq[byte] =
  result = newSeq[byte](32)
  for i, c in "CREW 7":
    result[i] = byte(c)
  for i in 6 .. 15:
    result[i] = byte(' ')
  result[16] = 0b101 # clipped + reversed
  result[17] = 0x12
  result[18] = 0x34 # unitSn BCD 1234
  result[19] = 2 # mode: calibration
  putBeI16(result, 20, -150) # tilt -1.50 deg
  putBeU24(result, 22, 0xFFFFFF) # depth: sentinel -> absent
  result[25] = 4 # nChannels
  result[26] = 0xE8
  result[27] = 0x03 # battery 1000 (little) -> 10 + 1.0 V
  for i in 28 .. 31:
    result[i] = byte(i)

proc block2(): seq[byte] =
  result = newSeq[byte](32)
  for k in 0 .. 3:
    putBeU32(result, 8 * k, uint32(100 + k))
    putBeF32(result, 8 * k + 4, float32(k) * 0.5)

var reg: VendorRegistry

var log: DiagLog

proc main*() =
  reg.loadVendorMaps([here / "vendormaps"], log)

  block load_example_map:
    doAssert log.len == 0, $log[0]
    doAssert reg.maps.len == 1
    let m = reg.maps[0]
    doAssert m.name == "acme-extended" and m.version == 1 and m.targets.len == 3
    doAssert m.match.manufacturers == @[99] and
      m.match.revisions.get.first == VendorRevision(major: 2) and
      m.match.revisions.get.last == VendorRevision(major: 2, minor: 1)
    doAssert m.targets[0].fields.len == 9 and m.targets[1].repeats[0].fields.len == 2
    doAssert m.targets[0].fields[5].sentinel == some(0xFFFFFF'i64)
    doAssert m.targets[2].fields[4].enums ==
      @[
        VendorEnumLabel(value: 0xB0, label: "status"),
        VendorEnumLabel(value: 0xB1, label: "gps"),
      ]
    doAssert m.checkVendorMap.len == 0

  block decode_every_field_kind:
    var blk: VendorBlock
    var l: DiagLog
    doAssert reg.decodeInto(ctxAcme(), area(vtExtendedHeader, 1), block1(), blk, l)
    doAssert l.len == 0, $l[0]
    doAssert blk.mapName == "acme-extended" and blk.name == "acmeRecordInfo"
    doAssert blk["crewName"].text == "CREW 7"
    doAssert blk["status"].flags == @["clipped", "reversed"]
    doAssert blk["unitSn"].intVal == 1234
    doAssert blk["mode"].label == "calibration"
    doAssert blk["tilt"].floatVal == -1.5 and blk["tilt"].unit == "deg"
    doAssert "depth" notin blk # sentinel
    doAssert abs(blk["battery"].floatVal - 11.0) < 1e-12
    doAssert blk["tail"].bytes == @[28'u8, 29, 30, 31]
    var b2: VendorBlock
    doAssert reg.decodeInto(ctxAcme(), area(vtExtendedHeader, 2), block2(), b2, l)
    doAssert b2["chanId[3]"].intVal == 103 and b2["gain[2]"].floatVal == 1.0
    # Trace extension #2: fixed point, IBM float, EBCDIC, low-nibble BCD, hex enum.
    var e = newSeq[byte](32)
    e[0] = 0xFF
    e[1] = 0xFF
    e[2] = 0xFE
    e[3] = 0x80
    e[4] = 0x00 # -1.5
    putBeU32(e, 5, float32ToIbm(-118.625))
    let lbl = encodeEbcdic("GPS1")
    for i in 0 .. 3:
      e[9 + i] = lbl[i]
    e[13] = 0x01
    e[14] = 0x23 # low nibble: 123
    e[15] = 0xB1
    var b3: VendorBlock
    doAssert reg.decodeInto(ctxAcme(), area(vtTraceExt, ext = 2), e, b3, l)
    doAssert b3["position"].floatVal == -1.5 and b3["level"].floatVal == -118.625
    doAssert b3["label"].text == "GPS1" and b3["code"].intVal == 123
    doAssert b3["kind"].label == "gps"

  block matching_and_precedence:
    var l: DiagLog
    var blk: VendorBlock
    var other = ctxAcme()
    other.manufacturer = 9
    doAssert not reg.decodeInto(other, area(vtExtendedHeader, 1), block1(), blk, l)
    var old = ctxAcme()
    old.revision = VendorRevision(major: 1)
    doAssert not reg.decodeInto(old, area(vtExtendedHeader, 1), block1(), blk, l)
    doAssert not reg.decodeInto(ctxAcme(), area(vtExtendedHeader, 3), block1(), blk, l)
    # A less specific map loses; an equally specific one is reported.
    var r2 = reg
    r2.addMap loadVendorMap(
      """(.nif27)
  (vendormap "generic" (version 1) (match (format segd))
    (target (kind extendedHeader) (blockIndex 1) (field x (at 1) (enc u8))))"""
    )
    doAssert r2.decodeInto(ctxAcme(), area(vtExtendedHeader, 1), block1(), blk, l)
    doAssert blk.mapName == "acme-extended" and l.len == 0
    r2.addMap loadVendorMap(
      """(.nif27)
  (vendormap "rival" (version 1) (match (format segd) (rev 2.0 2.1) (manufacturer 99))
    (target (kind extendedHeader) (blockIndex 1) (field y (at 1) (enc u8))))"""
    )
    doAssert r2.decodeInto(ctxAcme(), area(vtExtendedHeader, 1), block1(), blk, l)
    doAssert l.len == 1 and "equally" in l[0].msg
    # A code decoder beats every map.
    proc declines(
        b: openArray[byte], a: VendorArea, c: VendorContext
    ): Option[VendorBlock] {.nimcall.} =
      none(VendorBlock)

    r2.registerVendorDecoder(99, vtExtendedHeader, "declines", declines)
    doAssert r2.decodeInto(ctxAcme(), area(vtExtendedHeader, 1), block1(), blk, l)
    doAssert blk.mapName == "acme-extended"
      # a decoder that declines falls through to maps
    proc acmeCode(
        b: openArray[byte], a: VendorArea, c: VendorContext
    ): Option[VendorBlock] {.nimcall.} =
      some VendorBlock(
        name: "fromCode",
        fields: @[
          VendorField(
            name: "first", value: VendorValue(kind: vvInt, intVal: int64(b[0]))
          )
        ],
      )

    r2.registerVendorDecoder(99, vtExtendedHeader, "acme-code", acmeCode)
    doAssert r2.decodeInto(ctxAcme(), area(vtExtendedHeader, 1), block1(), blk, l)
    doAssert blk.mapName == "acme-code" and blk["first"].intVal == int64(byte('C'))

  block areas_too_small_and_repeats_too_long:
    var l: DiagLog
    var blk: VendorBlock
    doAssert reg.decodeInto(
      ctxAcme(), area(vtExtendedHeader, 1), block1()[0 .. 19], blk, l
    )
    doAssert "crewName" in blk and "tilt" notin blk
    doAssert l.len >= 1 and "beyond" in l[0].msg
    var m = loadVendorMap(
      """(.nif27)
  (vendormap "rep" (match (format segd))
    (target (kind externalHeader) (field n (at 1) (enc u8))
      (repeat (count (ref n)) (stride 4) (at 2) (field v (at 1) (enc u32)))))"""
    )
    var r: VendorRegistry
    r.addMap m
    var bytes = newSeq[byte](10)
    bytes[0] = 200 # claims 200 elements, 2 fit
    var l2: DiagLog
    doAssert r.decodeInto(ctxAcme(), area(vtExternalHeader), bytes, blk, l2)
    doAssert "v[1]" in blk and "v[2]" notin blk and "exceeds" in l2[0].msg

  block malformed_maps_are_diagnostics:
    for (bad, why) in [
      (
        "(vendormap \"a\" (target (kind block) (field x (at 1) (enc u7))))",
        "unknown encoding",
      ),
      ("(vendormap \"a\" (target (kind block) (field x (enc u8))))", "no (at)"),
      (
        "(vendormap \"a\" (target (kind block) (field x (at 1) (len 3) (enc u16))))",
        "disagrees",
      ),
      ("(vendormap \"a\" (target (kind nowhere)))", "unknown target kind"),
      (
        "(vendormap \"a\" (target (kind block) (field x (at 1) (enc u8) (when (y 1)))))",
        "unknown (when)",
      ),
      ("(vendormap \"a\" (target (kind block) (field x (at 1) (enc u8))", "unbalanced"),
      ("(vendormap \"a\" (match (format segx)) (target (kind block)))", "segd or segy"),
      ("(vendormap \"a\" (match (serial)) (target (kind block)))", "(serial) needs"),
      (
        "(vendormap \"a\" (target (kind block) (field x (at 1) (len 2) (enc ascii) " &
          "(trim middle))))",
        "(trim) is",
      ),
      ("(vendormap \"a\")", "no target"),
      ("(something)", "no (vendormap"),
      (
        "(vendormap \"a\" (target (kind block)))\n(vendormap \"b\" (target (kind block)))",
        "found a second",
      ),
    ]:
      try:
        discard loadVendorMap("(.nif27)\n" & bad)
        doAssert false, "accepted: " & bad
      except ValueError as e:
        doAssert why in e.msg, e.msg
    let dir = getTempDir() / "parseseg_tvendormaps"
    createDir(dir)
    writeFile(dir / "bad.nif", "(.nif27)\n(vendormap \"a\" (target (kind block)))\n(")
    writeFile(
      dir / "overlap.nif",
      """(.nif27)
  (vendormap "o" (target (kind block) (field a (at 1) (enc u16)) (field b (at 2) (enc u8))))""",
    )
    var r: VendorRegistry
    var l: DiagLog
    r.loadVendorMaps([dir], l)
    doAssert r.maps.len == 1 and r.maps[0].name == "o"
    doAssert l.count(sevWarning) == 1 and l.count(sevInfo) == 1
      # bad.nif skipped; overlap noted

  block dead_trace_edit_codes_are_read:
    let m = loadVendorMap(
      """(.nif27)
  (vendormap "d" (match (format segd) (manufacturer 77))
    (deadTraceEdit 3 0x10 "0x11")
    (deadTraceEdit 255))"""
    ) # nothing else in it
    doAssert m.deadTraceEdits == {3'u8, 0x10, 0x11, 255} and m.targets.len == 0
    doAssert m.checkVendorMap.len == 0
    doAssert loadVendorMap("(vendormap \"a\" (target (kind block)))").deadTraceEdits ==
      {}

  block dead_trace_edit_codes_refused_with_their_line:
    const outside = "must be 3..255, not "
    for (clause, why) in [
      ("0", outside & "0"),
      ("1", outside & "1"),
      ("2", outside & "2"),
      ("256", outside & "256"),
      ("-3", outside & "-3"),
      ("3\n 2", outside & "2"),
      ("", "needs a trace edit code"),
      ("3 x", "trace edit codes only"),
      ("3 (4)", "trace edit codes only"),
      ("3.5", "trace edit codes only"),
    ]:
      try:
        discard
          loadVendorMap("(.nif27)\n(vendormap \"a\"\n (deadTraceEdit " & clause & "))")
        doAssert false, "accepted: " & clause
      except ValueError as e:
        # the line of the code itself: one further when the clause goes over two lines
        let line = if '\n' in clause: "line 4: " else: "line 3: "
        doAssert e.msg.startsWith(line) and why in e.msg, clause & ": " & e.msg

  block dead_trace_edit_of_the_most_specific_map:
    proc regOf(maps: varargs[string]): VendorRegistry =
      for i, body in maps:
        result.addMap loadVendorMap("(vendormap \"m" & $i & "\" " & body & ")")

    const
      general = "(match (format segd)) (deadTraceEdit 3)"
      special = "(match (format segd) (manufacturer 99)) (deadTraceEdit 4)"
      other = "(match (format segd) (manufacturer 98)) (deadTraceEdit 5)"
      without =
        "(match (format segd) (rev 2.1) (manufacturer 99)) (target (kind block))"
    let ctx = ctxAcme()
    doAssert regOf(general, special).deadTraceEditsFor(ctx) == {4'u8}
    doAssert regOf(special, general).deadTraceEditsFor(ctx) == {4'u8}
    # A more specific map without the clause says nothing about it.
    doAssert regOf(without, general).deadTraceEditsFor(ctx) == {3'u8}
    doAssert regOf(other).deadTraceEditsFor(ctx) == {} and
      regOf().deadTraceEditsFor(ctx) == {}
    # Equally specific: the one loaded first, not both.
    doAssert regOf(general, "(match (format segd)) (deadTraceEdit 6)").deadTraceEditsFor(
      ctx
    ) == {3'u8}

  sampleBlock applied_to_63_sgd:
    # Geo Space (manufacturer 9) extended header: 3 blocks, kept raw by the
    # reader. A map decodes block 1's first bytes; raw bytes stay intact.
    let d = readSegd(exampleDir / "63.sgd")
    let rec = d.records[0].record
    var r: VendorRegistry
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "geospace-probe" (match (format segd) (manufacturer 9))
    (target (kind extendedHeader) (blockIndex 1) (name gsBlock1)
      (field first (at 1) (enc u32)) (field second (at 5) (enc u32))))"""
    )
    var l: DiagLog
    let blocks = r.decodeVendorAreas(rec, l, "63.sgd")
    doAssert l.len == 0 and blocks.len == 1 and blocks[0].name == "gsBlock1"
    doAssert blocks[0]["first"].intVal == int64(beU32(rec.extended, 0))
    doAssert blocks[0]["second"].intVal == int64(beU32(rec.extended, 4))
    # The trace's extensions #2 and #3 (manufacturer-defined) by number.
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "geospace-ext" (match (format segd) (manufacturer 9))
    (target (kind traceExt) (extension 3) (name gsExt3) (field w (at 1) (enc u16))))"""
    )
    let tb = r.decodeVendorAreas(rec, d.records[0].traces[0], l, "63.sgd")
    doAssert tb.len == 1 and
      tb[0]["w"].intVal == int64(beU16(d.records[0].traces[0].extensions, 32))

  sampleBlock applied_to_segy:
    let f = readSegy(exampleDir / "BO_3D-Inglewood_rev21_v7.sgy")
    var r: VendorRegistry
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "inglewood" (match (format segy) (textContains "INGLEWOOD"))
    (target (kind traceHeaderBytes) (name relocated)
      (field iline (at 13) (enc i32)) (field xline (at 17) (enc i32)))
    (target (kind stanza) (stanza "SEG:Catalog") (name catalogStart)
      (field head (at 1) (len 1) (enc ascii))))"""
    )
    var l: DiagLog
    let tb = r.decodeVendorAreas(f.file, f.traces[7], l)
    doAssert tb.len == 1 and tb[0]["iline"].intVal == 1001 and tb[0]["xline"].intVal == 8
    let fb = r.decodeVendorAreas(f.file, l)
    doAssert fb.len == 1 and fb[0].name == "catalogStart"
    doAssert l.len == 0

  block review_hostile_maps_never_crash:
    var deep = "(.nif27)\n(vendormap \"d\" "
    for i in 0 ..< 200_000:
      deep.add "("
    var huge =
      "(.nif27)\n(vendormap \"h\" (target (kind block) (field x (at 1) (enc raw) (len 1))))"
    while huge.len < 2_000_000:
      huge.add " "
    for src in [
      "(vendormap \"a\" (target (kind block) (name a@zzzzzzzzzzzz) (field x (at 1) (enc u8))))",
      "(vendormap \"a\" (match (~anufacturer 13)) (target (kind block) (field x (at 1) (enc u8))))",
      "(vendormap \"a\" (target (kind block) (name a.) (field x (at 1) (enc u8))))",
      "(vendormap \"a\" (target (kind block) (field x (at 1) (enc f32) (scale 1.2.3e))))",
      "(vendormap \"a\" (target (kind block) (field x (at 18446744073709551615u) (enc u8))))",
      "(vendormap \"a\" (target (kind block) (field x (at 9223372036854775807) (enc u8))))",
      "(vendormap \"a\" (target (kind block) (type 0xFFFFFFFFFFFFFFFFFFFF) (field x (at 1) (enc u8))))",
      "(vendormap \"a\" (target (kind block) (repeat (count 5) (stride 9223372036854775807) (at 1) (field v (at 1) (enc u8)))))",
      "(vendormap \"a\" (doc \"unterminated))", deep, huge,
    ]:
      try:
        let m = loadVendorMap(src)
        doAssert m.checkVendorMap.len >= 0
      except ValueError:
        discard

  block review_sentinels_are_raw_and_counts_checked:
    var r: VendorRegistry
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "s" (match (format segd))
    (target (kind externalHeader)
      (field line (at 1) (enc i24) (sentinel 0xFFFFFF))
      (field n (at 4) (enc i8))
      (repeat (count (ref n)) (stride 1) (at 5) (field v (at 1) (enc u8)))))"""
    )
    var b = @[0xFF'u8, 0xFF, 0xFF, 0xFE, 1, 2]
    var blk: VendorBlock
    var l: DiagLog
    doAssert r.decodeInto(ctxAcme(), area(vtExternalHeader), b, blk, l)
    doAssert "line" notin blk and "negative" in l[0].msg

  block review_revision_minor_ten:
    var r: VendorRegistry
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "r" (match (format segd) (rev 2.10)) (target (kind externalHeader) (field x (at 1) (enc u8))))"""
    )
    var blk: VendorBlock
    var l: DiagLog
    var c = ctxAcme()
    c.revision = VendorRevision(major: 3, minor: 0)
    doAssert not r.decodeInto(c, area(vtExternalHeader), [1'u8], blk, l)
    c.revision = VendorRevision(major: 2, minor: 10)
    doAssert r.decodeInto(c, area(vtExternalHeader), [1'u8], blk, l)

  block design_page_example_loads:
    # The file format sketch of the design page is a map a reader can start from. Seen to
    # fail with the repeated fields counted from 0 ("(at) must be 1..1000000") and with the
    # field that holds the count left out ("(ref nChannels) names no field").
    let page = readFile(here / ".." / "docs" / "design" / "vendor_maps.md")
    let first = page.find("(.nif27)")
    doAssert first >= 0
    var r: VendorRegistry
    r.addMap loadVendorMap(page.substr(first, page.find("```", first) - 1))
    doAssert checkVendorMap(r.maps[0]).len == 0
    var b = newSeq[byte](32)
    b[15] = 2
    putBeU32(b, 16, 7)
    putBeF32(b, 20, 1.5)
    var blk: VendorBlock
    var l: DiagLog
    var c = ctxAcme()
    c.revision = VendorRevision(major: 3, minor: 0)
    doAssert r.decodeInto(c, area(vtExtendedHeader, 1), b, blk, l)
    doAssert l.len == 0, $l[0]
    doAssert blk["chanId[0]"].intVal == 7 and blk["gain[0]"].floatVal == 1.5 and
      "gain[1]" in blk

  sampleBlock rev3_user_blocks_by_type:
    # Manufacturer 50: user blocks 0xB0-0xB8 on every trace of the Rev 3
    # fixture, handed over by block type.
    let d = readSegd(exampleDir / "inova_rev30_5traces.sgd")
    let rec = d.records[0].record
    var r: VendorRegistry
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "user-b0" (match (format segd) (rev 3.0 3.1) (manufacturer 50))
    (target (kind block) (type 0xB0) (where traceHeader) (name userB0)
      (field first (at 1) (enc u32)) (field kind (at 32) (enc u8)))
    (target (kind block) (type 0x16) (where generalHeader) (name explosive)
      (field depth (at 15) (enc u16) (unit "cm"))))"""
    )
    var l: DiagLog
    let gh = r.decodeVendorAreas(rec, l, "fixture")
    doAssert gh.len == 1 and gh[0].name == "explosive" and "depth" in gh[0]
    for t in d.records[0].traces:
      let tb = r.decodeVendorAreas(rec, t, l, "fixture")
      doAssert tb.len == 1 and tb[0]["kind"].intVal == 0xB0
      let at = findBlock(t.extensions, 0xB0)
      doAssert tb[0]["first"].intVal == int64(beU32(t.extensions, at))
    doAssert l.len == 0

  sampleBlock rev3_position_and_trailer_offered:
    let d = readSegd(exampleDir / "inova_rev30_5traces.sgd")
    var rec = d.records[0].record
    var r: VendorRegistry
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "pos" (match (format segd) (manufacturer 50))
    (target (kind block) (type 0x50) (where generalHeader) (name position96)
      (field x (at 33) (enc f64)) (field t3 (at 96) (enc u8)))
    (target (kind trailer) (type 1) (name edits) (field head (at 1) (len 5) (enc ascii))))"""
    )
    # Give the record a trace-edit trailer.
    var desc = SegdTrailerDescription(
      trailerBlockType: 1, asciiOrBinary: 2, blockSize: 1, blockType: 0x70
    )
    rec.trailerRev3 = @(desc.encoded)
    var data = newSeq[byte](32)
    for i, c in "V 1.0":
      data[i] = byte(c)
    rec.trailerRev3.add data
    var l: DiagLog
    let bs = r.decodeVendorAreas(rec, l, "fixture")
    doAssert l.len == 0
    var names: seq[string]
    for b in bs:
      names.add b.name
    doAssert names == @["position96", "edits"], $names
    doAssert bs[0]["t3"].intVal == 0x52 and bs[1]["head"].text == "V 1.0"

  sampleBlock review_12_3_match_and_trim:
    # (serial a b) bounds, (serial a) a single serial; (trim) and (format) typed.
    let m = loadVendorMap(
      """(.nif27)
  (vendormap "s" (match (format segy) (serial 5 9))
    (target (kind stanza) (field t (at 1) (len 4) (enc ascii) (trim left))))"""
    )
    doAssert m.match.format == some(skSegy) and m.match.serialMin == 5 and
      m.match.serialMax == 9 and m.targets[0].fields[0].trim == trimLeft
    let one = loadVendorMap(
      """(.nif27)
  (vendormap "o" (match (serial 7)) (target (kind block) (field x (at 1) (enc u8))))"""
    )
    doAssert one.match.format.isNone and one.match.serialMin == 7 and
      one.match.serialMax == 7
    # SEG-Y diagnostics carry the file name.
    let f = readSegy(exampleDir / "BO_3D-Inglewood_rev21_v7.sgy")
    var r: VendorRegistry
    r.addMap loadVendorMap(
      """(.nif27)
  (vendormap "short" (match (format segy))
    (target (kind traceHeaderBytes) (field x (at 300) (enc u8))))"""
    )
    var l: DiagLog
    discard r.decodeVendorAreas(f.file, f.traces[0], l, "ingle.sgy")
    doAssert l.len == 1 and l[0].loc.file == "ingle.sgy" and l[0].loc.trace == 0

when isMainModule:
  main()
