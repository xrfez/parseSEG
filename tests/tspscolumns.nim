## SPS column ranges, header lines and record kinds given by the caller
## (`SpsOptions.pointColumns`, `relationColumns`, `headerLines`, `readAs`).
##
## `defaults_read_as_before`: every input of a corpus (Rev 1.0 and 2.1; R, S,
## X and O; lines, CR LF, fixed 80-byte ASCII and EBCDIC; bad fields) reads,
## with the default options and with the specification's ranges given, to
## exactly the values the reader gave before the options existed (a digest
## of every value, recorded then). `check_finds_each_problem`: `check` names
## each kind of problem of column ranges. Easting and northing a column to
## the right read right with ranges and wrong without, by every reader
## (`parseSps`, `readSps` of a stream and of a path, `addSps(path)`), in
## each layout and revision; lines without a record letter read as the kind
## `readAs` says (points, relations) and `looksLikeSps` judges them so;
## a forced kind reads every line below `headerLines` but `EOF` alone, also
## line names starting with H or EOF; `headerLines` keeps non-H header
## lines raw; records read with the caller's columns do not vote for the
## revision; ranges that fail `check` are refused by every reader before it
## reads. The diagnostic of a bad
## field carries its columns (`Location.column`, `lastColumn`; also in NIF).
##
## Seen failing: with plain arrays, a relation map could be assigned to a
## point map; checking relation defaults as points rejected them; without
## `len`, `mitems` and `mpairs` of a map it did not compile, and without its
## `$` the text named the private field (`column_map_types`); with the
## specification's easting ending in column 54 (`defaults_read_as_before`);
## with each test of `check` taken out alone (missing, inverted, outside,
## width, overlap: `check_finds_each_problem`);
## with the caller's relation columns replaced by 1.0's
## (`spec_ranges_read_as_defaults`); with each of the readers' guards taken
## out alone (the column check of `readRecords`, `readSps(path)` and
## `looksLikeSps`, the vote of specification columns only, the header
## block, `readAs` before H, `EOF` lines, P1 lines in the sniff, the
## writer's re-parse with the file's columns, the O letter of a relation);
## with H and `EOF...` in column 1 still read as a header and the end
## marker under a forced kind, with `EOF` alone not the end marker, and with
## `EOF` and more taken for it (`forced_kind_reads_column_one`, `read_as_one_kind`);
## with the columns left out of the diagnostics, of `$`, of `toNif` and of
## `parseDiagnostics` (`diagnostics_carry_columns`).
## With either writer refusal removed, the matching edited record was encoded
## in the specification's columns (`edited_point_refused`, `edited_relation_refused`).
## With a history word left in the refusal, the line is not the one sentence:
## "<kind> record <n> cannot be written from its raw text (none, changed
## values, or another revision); a record read with its own columns is
## written only from its raw text" (`another_revision_refused`,
## `keepraw_false_refused`, `added_record_refused`, `edited_point_refused`,
## `edited_relation_refused`).

import std/[assertions, options, os, streams, strutils, tables]
import parseSEG
import parseSEG/common/ebcdic
import parseSEG/survey/cards # column helpers (internal)
import ./utils/testutils

const H00v21 = "H00 SPS format version          SPS 2.1;"
const H00v10 = "H00 SPS format version          SPS001,12.10.90"

proc pt(
    kind: SpsPointKind, line, point: float64, e, n: float64, rev = sps21, lineName = ""
): string =
  var p = initSpsPoint(kind)
  (p.line, p.point, p.lineName) = (line, point, lineName)
  p.code = "G1"
  p.staticCorrection = 3
  p.pointDepth = 1.5
  p.seismicDatum = 100
  p.upholeTime = 12
  p.waterDepth = 4.5
  (p.easting, p.northing, p.elevation) = (e, n, 31.5)
  p.dayOfYear = 123
  (p.hour, p.minute, p.second) = (9, 15, 30)
  encodeSps(p, rev)

proc rel(rec: int64, srcPoint, rcvLine: float64, rev = sps21, kind = 'X'): string =
  var r = initSpsRelation()
  r.recordType = kind
  r.fieldTape = "TAPE1"
  r.fieldRecord = rec
  (r.srcLine, r.srcPoint) = (1000.0, srcPoint)
  (r.fromChannel, r.toChannel, r.channelIncrement) = (1'i64, 240'i64, 1)
  (r.rcvLine, r.fromReceiver, r.toReceiver) = (rcvLine, 100.0, 339.0)
  encodeSps(r, rev)

proc lines(records: openArray[string], eol = "\n"): string =
  for r in records:
    result.add r & eol

proc fixed(records: openArray[string]): string =
  for r in records:
    result.add r.alignLeft(80)

proc records21(): seq[string] =
  @[
    H00v21,
    "H20 Projection type             UTM;",
    pt(pkReceiver, 3000, 100, 400000.5, 6200000.5),
    pt(pkReceiver, 3000, 102, 400025.5, 6200000),
    "C a comment",
    "",
    pt(pkSource, 1000, 2000, 401000, 6201000.2),
    rel(1, 2000, 3000),
    rel(2, 2002, 3001),
    rel(3, 2004, 3000, kind = 'O'),
    "EOF",
  ]

proc records10(): seq[string] =
  @[
    H00v10,
    pt(pkReceiver, NaN, 100, 400000.5, 6200000.5, sps10, "L3000A"),
    pt(pkReceiver, 3000, 102, 400025.5, 6200000, sps10),
    pt(pkSource, 1000, 2000, 401000, 6201000.2, sps10),
    rel(1, 2000, 3000, sps10),
    rel(2, 2002, 3001, sps10),
  ]

proc badRecords(): seq[string] =
  ## Bad fields: each logs a diagnostic.
  var easting = pt(pkReceiver, 3000, 100, 400000.5, 6200000.5)
  easting.putCol(47, "  4x0000.")
  var time = pt(pkReceiver, 3000, 101, 400000.5, 6200000.5)
  time.putCol(75, "9x1530")
  var late = pt(pkReceiver, 3000, 102, 400000.5, 6200000.5)
  late.putCol(75, "251530")
  var index = pt(pkSource, 1000, 2000, 401000, 6201000.2)
  index.putCol(24, "0")
  var noRecord = rel(1, 2000, 3000)
  noRecord.putCol(8, "        ")
  var run = rel(2, 2000, 3000)
  run.putCol(44, "  241")
  run.putCol(49, "2")
  @[
    H00v21,
    easting,
    time,
    late,
    index,
    noRecord,
    run,
    "Q unknown",
    rel(3, 2000, 3000) & "  tail",
  ]

func fnv(s: string): uint64 =
  ## FNV-1a, 64 bits: the same on every platform.
  result = 14695981039346656037'u64
  for c in s:
    result = (result xor uint64(ord(c))) * 1099511628211'u64

proc addObj[T](res: var string, o: T) =
  for name, v in o.fieldPairs:
    res.add name & "="
    when v is float64:
      res.add $cast[uint64](v)
    else:
      res.add $v
    res.add '|'
  res.add '\n'

proc digest(f: SpsFile): uint64 =
  ## Every value of `f` the reader gave before the column options, and its
  ## diagnostics without their columns.
  var s =
    f.name & " " & $f.revision & " " & $f.revisionDeclared & " " & $f.layout & " " &
    $f.crlf & " " & $f.finalNewline & "\n"
  let o = f.options
  s.add $o.revision & " " & $o.strictImpliedDecimals & " " & $o.layout & " " &
    $o.forceLayout & " " & $o.keepRaw & " " & $o.skipBinary & " " & $o.maxJunkBytes & " " &
    $o.keepNames & "\n"
  for h in f.headers:
    s.addObj h
  for p in f.points:
    s.addObj p
  for r in f.relations:
    s.addObj r
  for c in f.comments:
    s.add c & "\n"
  for c in f.others:
    s.add c & "\n"
  for e in f.order:
    s.addObj e
  for d in f.log:
    s.add $d.severity & " " & $d.code & " " & $d.offset & " " & d.loc.file & " " &
      $d.loc.record & " " & d.loc.field & " " & d.msg & "\n"
  fnv(s)

type Input = object
  name: string
  text: string
  opts: SpsOptions

proc corpus(): seq[Input] =
  var ebcdicText = ""
  for b in encodeEbcdic(fixed(records21())):
    ebcdicText.add char(b)
  @[
    Input(name: "lines21", text: lines(records21())),
    Input(name: "crlf21", text: lines(records21(), "\r\n")),
    Input(name: "lines10", text: lines(records10())),
    Input(name: "vote21", text: lines(records21()[2 .. ^1])),
    Input(name: "vote10", text: lines(records10()[1 .. ^1])),
    Input(name: "fixed21", text: fixed(records21())),
    Input(name: "ebcdic21", text: ebcdicText),
    Input(name: "bad21", text: lines(badRecords())),
    Input(
      name: "strict21",
      text: lines(records21()),
      opts: SpsOptions(strictImpliedDecimals: true, keepRaw: false, keepNames: false),
    ),
    Input(name: "forced10", text: lines(records21()), opts: SpsOptions(revision: sps10)),
  ]

const before = [
  ("lines21", 11889653822308596022'u64),
  ("crlf21", 7474970744627793645'u64),
  ("lines10", 12341928283318171003'u64),
  ("vote21", 6858949351464353872'u64),
  ("vote10", 7194097896194158179'u64),
  ("fixed21", 9222903407424768116'u64),
  ("ebcdic21", 12436864123581974456'u64),
  ("bad21", 5984413492609185143'u64),
  ("strict21", 2542526090877588258'u64),
  ("forced10", 4773952955792009813'u64),
] ## The digests of `corpus` the reader gave before the column options.

proc defaults_read_as_before() =
  let inputs = corpus()
  for i, input in inputs:
    let d = digest(parseSps(input.text, input.name, input.opts))
    doAssert before[i] == (input.name, d), input.name & ": " & $d

proc column_map_types() =
  var points = specPointColumns(sps21)
  var relations = specRelationColumns(sps21)
  doAssert not compiles(
    block:
      points = relations
  ), "relation map accepted as point map"
  doAssert not compiles(
    block:
      relations = points
  ), "point map accepted as relation map"
  doAssert not compiles(SpsOptions(pointColumns: some(relations)))
  doAssert not compiles(SpsOptions(relationColumns: some(points)))
  doAssert not compiles(points[rfTape])
  doAssert not compiles(relations[pfLine])
  for rev in [spsAuto, sps10, sps21]:
    doAssert check(specPointColumns(rev)).len == 0
    doAssert check(specRelationColumns(rev)).len == 0
  doAssert specPointColumns(spsAuto) == specPointColumns(sps21)
  doAssert specRelationColumns(spsAuto) == specRelationColumns(sps21)
  points[pfLine].first = 3
  doAssert points[pfLine] == Columns(first: 3, last: 11)
  var width = 0
  for x in relations:
    width += x.last - x.first + 1
  doAssert width == SpsRecordColumns - 1
  # A map offers what an array of ranges did, and says its ranges by field.
  doAssert points.len == SpsPointField.high.ord + 1
  doAssert relations.len == SpsRelationField.high.ord + 1
  var moved = specPointColumns(sps21)
  for c in moved.mitems:
    dec c.first
  for f, c in moved.mpairs:
    if f != pfLine:
      dec c.last
  doAssert moved[pfLine] == Columns(first: 1, last: 11) and
    moved[pfPoint] == Columns(first: 11, last: 20), $moved
  let text = $specPointColumns(sps21)
  doAssert text.startsWith("line 2-11, point 12-21, index 24, code 25-26, ") and
    "ranges" notin text, text
  doAssert ($specRelationColumns(sps21)).startsWith("fieldTape 2-7, fieldRecord 8-15, "),
    $specRelationColumns(sps21)

proc check_finds_each_problem() =
  var c = specPointColumns(sps21)
  c[pfEasting] = Columns(first: 47, last: 56)
  let overlap = check(c)
  doAssert overlap ==
    @[
      ColumnProblem(
        kind: cpOverlap,
        field: "easting",
        columns: Columns(first: 47, last: 56),
        other: "northing",
        otherColumns: Columns(first: 56, last: 65),
      )
    ], $overlap
  doAssert $overlap[0] == "easting (columns 47-56) overlaps northing (columns 56-65)"
  c = specPointColumns(sps21)
  c[pfNorthing] = Columns()
  c[pfElevation] = Columns(first: 71, last: 66)
  c[pfCode] = Columns(first: 1, last: 2)
  c[pfTime] = Columns(first: 75, last: 79)
  c[pfDay] = Columns(first: 79, last: 81)
  let kinds = check(c)
  doAssert kinds.len == 5, $kinds
  for (kind, field) in [
    (cpMissing, "northing"),
    (cpInverted, "elevation"),
    (cpOutside, "code"),
    (cpWidth, "time"),
    (cpOutside, "dayOfYear"),
  ]:
    let columns = c[parseEnum[SpsPointField](field)]
    doAssert ColumnProblem(kind: kind, field: field, columns: columns) in kinds,
      $kind & " " & field
  # Column 1 holds data when the kind is not given by a letter there.
  c = specPointColumns(sps21)
  c[pfLine] = Columns(first: 1, last: 11)
  doAssert check(c).len == 1 and check(c, sraReceivers).len == 0
  # A field not in the file that the reader can do without is no problem.
  c[pfDepth] = Columns()
  doAssert check(c, sraReceivers).len == 0
  var r = specRelationColumns(sps10)
  r[rfInstrument] = Columns(first: 13, last: 14)
  r[rfFromReceiver] = Columns()
  let rp = check(r)
  doAssert rp.len == 3, $rp # too wide, overlapping srcLine, missing
  doAssert ColumnProblem(kind: cpMissing, field: "fromReceiver") in rp
  doAssert ColumnProblem(
    kind: cpWidth, field: "instrumentCode", columns: Columns(first: 13, last: 14)
  ) in rp

proc spec_ranges_read_as_defaults() =
  # The specification's columns given read as none given. A file without H00
  # read with columns given has no records to vote for its revision (those
  # read with the caller's columns do not vote): `vote10` is left out.
  let inputs = corpus()
  for i, input in inputs:
    if input.name != "vote10":
      let rev = parseSps(input.text, input.name, input.opts).revision
      var opts = input.opts
      opts.pointColumns = some(specPointColumns(rev))
      opts.relationColumns = some(specRelationColumns(rev))
      doAssert digest(parseSps(input.text, input.name, opts)) == before[i][1],
        input.name

proc shifted(rec: string): string =
  ## `rec` with its easting and northing one column to the right (into the
  ## blank first column of the elevation).
  rec[0 .. 45] & " " & rec[46 .. 64] & rec[66 .. ^1]

proc shiftedColumns(rev: SpsRevision): SpsPointColumns =
  result = specPointColumns(rev)
  result[pfEasting] = Columns(first: 48, last: 56)
  result[pfNorthing] = Columns(first: 57, last: 66)
  result[pfElevation] = Columns(first: 67, last: 71)

proc shifted_fields_read_with_ranges() =
  for rev in [sps21, sps10]:
    let h00 = if rev == sps21: H00v21 else: H00v10
    let recs = @[
      h00,
      shifted(pt(pkReceiver, 3000, 100, 400000.5, 6200000.5, rev)),
      shifted(pt(pkSource, 1000, 2000, 401000.5, 6201000.2, rev)),
    ]
    let opts = SpsOptions(pointColumns: some(shiftedColumns(rev)))
    var ebcdicText = ""
    for b in encodeEbcdic(fixed(recs)):
      ebcdicText.add char(b)
    let dir = scratchDir("tspscolumns")
    writeFile(dir / "shifted.r", lines(recs))
    for (how, text) in [
      ("lines", lines(recs)), ("fixed80", fixed(recs)), ("ebcdic", ebcdicText)
    ]:
      let right = parseSps(text, how, opts)
      let wrong = parseSps(text, how)
      let fromStream = readSps(newStringStream(text), how, opts)
      for f in [right, fromStream]:
        doAssert f.revision == rev and f.points.len == 2, how
        doAssert f.points[0].kind == pkReceiver and f.points[1].kind == pkSource
        doAssert f.points[0].easting == 400000.5 and f.points[0].northing == 6200000.5,
          how
        doAssert f.points[1].easting == 401000.5 and f.points[1].northing == 6201000.2,
          how
        doAssert f.points[0].elevation == 31.5 and f.points[0].hour == 9, how
        doAssert f.log.count(sevWarning) == 0, how & " " & $f.log
      doAssert wrong.points[0].easting == 400000.0 and wrong.points[0].northing.isNaN,
        how
      doAssert wrong.log.count(sevWarning) > 0
    let path = readSps(dir / "shifted.r", opts)
    doAssert path.points[0].easting == 400000.5 and path.points[1].northing == 6201000.2
    doAssert readSps(dir / "shifted.r").points[0].northing.isNaN
    # A geometry joins the stations where the caller's columns put them.
    var g = initSurveyGeometry()
    g.addSps(dir / "shifted.r", opts)
    doAssert g.receiverCount == 1 and g.sourceCount == 1
    let at = g.table.receivers[stationKey(3000, 100, 1)]
    doAssert at.x == 400000.5 and at.y == 6200000.5
    var wrongGeometry = initSurveyGeometry()
    wrongGeometry.addSps(dir / "shifted.r")
    doAssert wrongGeometry.receiverCount == 0
    let back = spsText(path)
    doAssert back.log.len == 0 and back.text == lines(recs),
      "unchanged points are written raw"

proc another_revision_refused() =
  # Unedited records of a picked-columns read, written to the other revision.
  # The line names that case, not "edited", and each later diagnostic names
  # its own output line (a refused record still advances the counter).
  let recs = @[
    H00v21,
    pt(pkReceiver, 3000, 100, 400000.5, 6200000.5),
    pt(pkSource, 1000, 2000, 401000.5, 6201000.2),
    rel(1, 2000, 3000),
  ]
  let text = lines(recs)
  let opts = SpsOptions(
    pointColumns: some(specPointColumns(sps21)),
    relationColumns: some(specRelationColumns(sps21)),
  )
  let f = parseSps(text, "rev.sps", opts)
  doAssert f.points[0].raw.len > 0 and f.points[0].easting == 400000.5
  let back = spsText(f, SpsWriteOptions(revision: sps10))
  doAssert back.text.len == 0,
    "a revision change of a picked-columns read writes nothing"
  const refusal =
    "cannot be written from its raw text " &
    "(none, changed values, or another revision); " &
    "a record read with its own columns is written only from its raw text"
  doAssert back.log.has("point record 1 " & refusal, sevError), $back.log
  doAssert back.log.has("point record 2 " & refusal, sevError), $back.log
  doAssert back.log.has("relation record 1 " & refusal, sevError), $back.log
  for d in back.log:
    if d.severity == sevError:
      doAssert "edited" notin d.msg, $d
  doAssert back.log[0].severity == sevInfo and back.log[0].loc.record == 0, $back.log[0]
  doAssert back.log[1].loc.record == 1 and back.log[2].loc.record == 2 and
    back.log[3].loc.record == 3, $back.log
  let lenient = spsText(f, SpsWriteOptions(revision: sps10, lenient: true))
  doAssert lenient.text.len == 0 and lenient.log.count(sevError) == 3, $lenient.log
  var edited = parseSps(text, "rev.sps", opts)
  edited.points[0].easting = 1.5
  let both = spsText(edited, SpsWriteOptions(revision: sps10))
  doAssert both.log.has("point record 1 " & refusal, sevError), $both.log
  doAssert "edited" notin both.log[1].msg, $both.log[1]
  let plain = spsText(parseSps(text, "plain.sps"), SpsWriteOptions(revision: sps10))
  doAssert plain.log.count(sevError) == 0 and plain.text.len > 0,
    "a default-columns read is still written to the other revision"
  let relOnly = parseSps(
    text, "relonly.sps", SpsOptions(relationColumns: some(specRelationColumns(sps21)))
  )
  let relBack = spsText(relOnly, SpsWriteOptions(revision: sps10))
  doAssert relBack.text.len == 0 and
    relBack.log.has("relation record 1 " & refusal, sevError), $relBack.log
  doAssert not relBack.log.has("point record", sevError), $relBack.log
  let ptOnly = parseSps(
    text, "ptonly.sps", SpsOptions(pointColumns: some(specPointColumns(sps21)))
  )
  let ptBack = spsText(ptOnly, SpsWriteOptions(revision: sps10))
  doAssert ptBack.log.has("point record 1 " & refusal, sevError) and
    not ptBack.log.has("relation record", sevError), $ptBack.log

proc keepraw_false_refused() =
  # A picked-columns read with keepRaw false has no raw text. The line is
  # the one sentence (none, changed values, or another revision), not a
  # note that the raw was dropped. Two refusals name different output lines.
  let recs = @[
    H00v21,
    pt(pkReceiver, 3000, 100, 400000.5, 6200000.5),
    pt(pkSource, 1000, 2000, 401000.5, 6201000.2),
    rel(1, 2000, 3000),
  ]
  let text = lines(recs)
  let opts = SpsOptions(
    pointColumns: some(specPointColumns(sps21)),
    relationColumns: some(specRelationColumns(sps21)),
    keepRaw: false,
  )
  let f = parseSps(text, "noraw.sps", opts)
  doAssert f.points[0].raw.len == 0 and f.relations[0].raw.len == 0
  doAssert f.points[0].easting == 400000.5
  let back = spsText(f)
  doAssert back.text.len == 0, "keepRaw false on a picked-columns read writes nothing"
  const refusal =
    "cannot be written from its raw text " &
    "(none, changed values, or another revision); " &
    "a record read with its own columns is written only from its raw text"
  doAssert back.log.has("point record 1 " & refusal, sevError), $back.log
  doAssert back.log.has("point record 2 " & refusal, sevError), $back.log
  doAssert back.log.has("relation record 1 " & refusal, sevError), $back.log
  for d in back.log:
    if d.severity == sevError:
      doAssert "edited" notin d.msg, $d
  doAssert back.log[0].loc.record == 1 and back.log[1].loc.record == 2 and
    back.log[2].loc.record == 3, $back.log
  let bare = spsText(parseSps(text, "bare.sps", SpsOptions(keepRaw: false)))
  doAssert bare.log.count(sevError) == 0 and bare.text.len > 0,
    "a default-columns read with keepRaw false is still written"

proc added_record_refused() =
  # A record appended after a picked-columns read was never read. The line
  # is the one sentence, naming the list index ("point record 3"), not
  # "added". `loc.record` is the output line.
  let text = lines(
    [
      H00v21,
      "C a note",
      pt(pkReceiver, 3000, 100, 400000.5, 6200000.5),
      pt(pkSource, 1000, 2000, 401000.5, 6201000.2),
    ]
  )
  var f =
    parseSps(text, "added.s", SpsOptions(pointColumns: some(specPointColumns(sps21))))
  doAssert f.points.len == 2 and f.points[0].raw.len > 0
  let same = spsText(f)
  doAssert same.log.len == 0 and same.text == text,
    "unedited records with raw text stay raw"
  var q = f.points[0]
  q.raw = ""
  q.point = 999
  f.points.add q
  let back = spsText(f)
  doAssert back.text.len == 0, "an added record refuses the write"
  doAssert back.log.len == 1 and
    back.log.has(
      "point record 3 cannot be written from its raw text " &
        "(none, changed values, or another revision); " &
        "a record read with its own columns is written only from its raw text",
      sevError,
    ), $back.log
  doAssert "edited" notin back.log[0].msg, $back.log[0]
  doAssert back.log[0].loc.record == 4, $back.log[0]
  var x = parseSps(
    lines([H00v21, rel(1, 2000, 3000)]),
    "added.x",
    SpsOptions(relationColumns: some(specRelationColumns(sps21))),
  )
  var extra = x.relations[0]
  extra.raw = ""
  extra.fieldRecord = 9
  x.relations.add extra
  let xb = spsText(x)
  doAssert xb.text.len == 0 and
    xb.log.has(
      "relation record 2 cannot be written from its raw text " &
        "(none, changed values, or another revision); " &
        "a record read with its own columns is written only from its raw text",
      sevError,
    ), $xb.log
  doAssert "edited" notin xb.log[0].msg and xb.log[0].loc.record == 2, $xb.log[0]

proc edited_point_refused() =
  var cols = specPointColumns(sps21)
  cols[pfEasting] = Columns(first: 60, last: 69)
  cols[pfNorthing] = Columns(first: 70, last: 79)
  for field in [pfElevation, pfDay, pfTime]:
    cols[field] = Columns()
  var raw = pt(pkSource, 1000, 2000, 123456.0, 6200000.0)
  raw.putCol(47, repeat(' ', 34))
  raw.putCol(60, "123456.0".align(10) & "6200000.0".align(10))
  let opts = SpsOptions(pointColumns: some(cols))
  var f = readSps(newStringStream(lines([H00v21, raw])), "shifted.s", opts)
  doAssert f.points[0].easting == 123456.0 and f.points[0].northing == 6200000.0
  f.points[0].easting = 123456.5
  let s = newStringStream()
  let log = writeSps(f, s)
  doAssert log.len == 1 and
    log.has(
      "point record 1 cannot be written from its raw text " &
        "(none, changed values, or another revision); a record read with its own columns is written " &
        "only from its raw text",
      sevError,
    ) and s.data.len == 0,
    "edited custom-column point must give one error and no output"

proc edited_relation_refused() =
  var cols = specRelationColumns(sps21)
  let fromChannel = cols[rfFromChannel]
  cols[rfFromChannel] = cols[rfToChannel]
  cols[rfToChannel] = fromChannel
  var raw = rel(1, 2000, 3000)
  raw.putCol(39, align("240", 5) & align("1", 5))
  let text = lines([H00v21, raw])
  var f = parseSps(text, "shifted.x", SpsOptions(relationColumns: some(cols)))
  doAssert f.relations[0].fromChannel == 1 and f.relations[0].toChannel == 240
  let unchanged = spsText(f)
  doAssert unchanged.log.len == 0 and unchanged.text == text,
    "unchanged relations are written raw"
  f.relations[0].toChannel = 241
  let opts = SpsWriteOptions(lenient: true)
  let back = spsText(f, opts)
  const reason =
    "relation record 1 cannot be written from its raw text " &
    "(none, changed values, or another revision); a record read with its own columns is written " &
    "only from its raw text"
  doAssert back.log.len == 1 and back.log.has(reason, sevError) and back.text.len == 0,
    "edited custom-column relation must give one error and no output in lenient mode"
  let dir = scratchDir("tspscolumns_writer")
  defer:
    removeDir(dir)
  let output = dir / "existing.x"
  writeFile(output, text)
  let log = writeSps(f, output, opts)
  doAssert log.len == 1 and log.has(reason, sevError) and readFile(output) == text,
    "a refused write must preserve the destination"

proc letterless(rec: string): string =
  ## `rec` without its record letter: every field a column to the left.
  rec[1 .. ^1]

proc leftOf[T: SpsPointColumns | SpsRelationColumns](c: T): T =
  for f, x in c:
    result[f] = Columns(first: x.first - 1, last: x.last - 1)

proc read_as_one_kind() =
  # Lines with no record letter: the kind comes from `readAs`.
  let points = @[
    pt(pkReceiver, 3000, 100, 400000.5, 6200000.5).letterless,
    pt(pkReceiver, 3000, 102, 400025.5, 6200000).letterless,
    pt(pkReceiver, 1234567, 104, 400050.5, 6200000).letterless,
  ] # a digit in column 1
  let pc = leftOf(specPointColumns(sps21))
  let opts = SpsOptions(revision: sps21, readAs: sraReceivers, pointColumns: some(pc))
  let f = parseSps(
    lines(@[H00v21] & points & @["EOF"]),
    "r",
    SpsOptions(
      revision: sps21, readAs: sraReceivers, pointColumns: some(pc), headerLines: 1
    ),
  )
  doAssert f.points.len == 3 and f.headers.len == 1 and f.others == @["EOF"], $f.others
  for i, p in f.points:
    doAssert p.kind == pkReceiver and p.point == float64(100 + 2 * i)
  doAssert f.points[0].line == 3000 and f.points[2].line == 1234567
  doAssert f.points[0].easting == 400000.5 and f.log.len == 0, $f.log
  doAssert parseSps(
    lines(points), "s", SpsOptions(readAs: sraSources, pointColumns: some(pc))
  ).points[0].kind == pkSource
  # Without: no record is read.
  doAssert parseSps(lines(points), "r").points.len == 0
  # Relations without their letter; an O letter still makes an O record.
  let rels = @[rel(1, 2000, 3000).letterless, rel(2, 2002, 3001).letterless]
  let ro = SpsOptions(
    readAs: sraRelation,
    headerLines: 1,
    relationColumns: some(leftOf(specRelationColumns(sps21))),
  )
  let x = parseSps(lines(@[H00v21] & rels), "x", ro)
  doAssert x.relations.len == 2 and x.relations[1].fieldRecord == 2 and
    x.relations[1].rcvLine == 3001 and x.relations[0].toReceiver == 339, $x.log
  doAssert x.relations[0].recordType == 'X'
  doAssert parseSps(
    rel(3, 2000, 3000, kind = 'O'), "o", SpsOptions(readAs: sraRelation)
  ).relations[0].recordType == 'O'
  # The sniff judges the lines as the reader will read them.
  doAssert looksLikeSps(newStringStream(lines(rels)), opts = ro)
  doAssert not looksLikeSps(newStringStream(lines(rels)))
  doAssert looksLikeSps(newStringStream(lines(points)), opts = opts)
  doAssert not looksLikeSps(newStringStream(lines(points)))
  # A P1 record (a blank, hemisphere letters in 35 and 45) stays P1 whatever
  # `readAs` says.
  var p1 = repeat(' ', 80)
  p1.putCol(35, "N")
  p1.putCol(45, "E")
  p1.putCol(47, " 400000.5 6200000.5")
  doAssert not looksLikeSps(
    newStringStream(lines([p1, p1])), opts = SpsOptions(readAs: sraReceivers)
  )
  let dir = scratchDir("tspscolumns")
  writeFile(dir / "letterless.x", lines(@[H00v21] & rels))
  var g = initSurveyGeometry()
  g.addSps(dir / "letterless.x", ro)
  doAssert g.relationCount == 2 and g.relation(2, 1).isSome

proc forced_kind_reads_column_one() =
  # A letterless Rev 1.0 file a column to the left: line names that start
  # with H or EOF are stations like the others when `readAs` gives the kind.
  let names = ["HAUL1", "EOFS2", "LINE3", "CAMP4"]
  var recs: seq[string] = @[]
  for i, name in names:
    recs.add pt(pkReceiver, NaN, float64(10 + i), 400000.5, 6200000.5, sps10, name).letterless
  let pc = leftOf(specPointColumns(sps10))
  doAssert check(pc, sraReceivers).len == 0
  let opts = SpsOptions(revision: sps10, readAs: sraReceivers, pointColumns: some(pc))
  let f = parseSps(lines(recs), "r", opts)
  doAssert f.points.len == names.len and f.headers.len == 0 and f.log.len == 0, $f.log
  for i, p in f.points:
    doAssert p.lineName == names[i] and p.point == float64(10 + i), p.lineName
  proc same(a, b: seq[SpsPoint]): bool =
    # Line is NaN (a 1.0 name), so `==` of the objects never holds.
    result = a.len == b.len
    for i in 0 ..< min(a.len, b.len):
      result = result and a[i].raw == b[i].raw and a[i].lineName == b[i].lineName

  # The sniff judges them as the reader reads them.
  doAssert looksLikeSps(newStringStream(lines(recs[0 .. 1])), opts = opts)
  # Under one H00 line that `headerLines` names: one header, the same points.
  var under = opts
  under.headerLines = 1
  let h = parseSps(lines(@[H00v10] & recs), "r", under)
  doAssert h.headers.len == 1 and h.log.len == 0 and h.points.same(f.points), $h.log
  # A line that is `EOF` and blanks still ends the file.
  let eof = parseSps(lines(recs & @["EOF   "]), "r", opts)
  doAssert eof.points.same(f.points) and eof.others == @["EOF   "] and eof.log.len == 0,
    $eof.log
  # An H record below the header lines is a record of the kind, and says so.
  let late = parseSps(
    lines(@[H00v10, "H01 Description of survey area  HAUL"] & recs), "r", under
  )
  doAssert late.headers.len == 1 and late.points.len == names.len + 1
  doAssert late.log.has("not a number", sevWarning) and
    late.log.has("no coordinates", sevWarning), $late.log

proc header_lines_over_non_h_lines() =
  let recs = @[
    "Survey export, receivers",
    H00v21,
    "line      point  idx",
    pt(pkReceiver, 3000, 100, 400000.5, 6200000.5),
    pt(pkReceiver, 3000, 102, 400025.5, 6200000),
  ]
  let f = parseSps(lines(recs), "r", SpsOptions(headerLines: 3))
  doAssert f.headers.len == 1 and f.revisionDeclared and f.points.len == 2
  doAssert f.others == @["Survey export, receivers", "line      point  idx"]
  doAssert f.order[0].kind == seOther and f.order[1].kind == seHeader and
    f.order[2].kind == seOther and f.order[3].kind == sePoint
  doAssert f.log.len == 1 and f.log.has("2 of the first 3 lines", sevInfo), $f.log
  doAssert spsText(f).text == lines(recs)
  # Without: the first line reads as a source point, the third is unknown.
  let plain = parseSps(lines(recs), "r")
  doAssert plain.points.len == 3 and plain.log.count(sevWarning) > 0
  # The header block is not data: with `readAs` too.
  let ro = parseSps(lines(recs), "r", SpsOptions(headerLines: 3, readAs: sraReceivers))
  doAssert ro.points.len == 2 and ro.headers.len == 1
  # After the block, H records stand where they are (`sraLetter`).
  let late =
    parseSps(lines(recs & @["H26 a late header"]), "r", SpsOptions(headerLines: 3))
  doAssert late.headers.len == 2
  # Records read with the caller's columns do not vote for the revision.
  let r10 = pt(pkReceiver, 3000, 100, 400000.5, 6200000.5, sps10, "L3000A")
  let x10 = rel(1, 2000, 3000, sps10)
  doAssert parseSps(lines([r10, x10]), "v").revision == sps10
  doAssert parseSps(
    lines([r10, x10]), "v", SpsOptions(pointColumns: some(specPointColumns(sps10)))
  ).revision == sps10 # X votes
  let none = parseSps(
    lines([r10, x10]),
    "v",
    SpsOptions(
      pointColumns: some(specPointColumns(sps10)),
      relationColumns: some(specRelationColumns(sps10)),
    ),
  )
  doAssert none.revision == sps21 and none.log.has("no SPS revision in H00", sevWarning)

proc overlapping_ranges_refused() =
  var c = specPointColumns(sps21)
  c[pfEasting] = Columns(first: 47, last: 56)
  let opts = SpsOptions(pointColumns: some(c))
  const said =
    "SpsOptions.pointColumns: easting (columns 47-56) overlaps northing (columns 56-65)"
  template refused(body: untyped) =
    try:
      body
      doAssert false, "not refused: " & astToStr(body)
    except ValueError as e:
      doAssert e.msg == said, e.msg

  let text = lines(records21())
  refused:
    discard parseSps(text, "r", opts)
  refused:
    discard readSps(newStringStream(text), "r", opts)
  refused:
    discard readSps(getTempDir() / "tspscolumns-none" / "missing.r", opts)
  refused:
    discard looksLikeSps(newStringStream(text), opts = opts)
  var g = initSurveyGeometry()
  refused:
    g.addSps(getTempDir() / "tspscolumns-none" / "missing.r", opts)
  var r = specRelationColumns(sps21)
  r[rfRcvLine] = Columns(first: 59, last: 50)
  try:
    discard parseSps(text, "x", SpsOptions(relationColumns: some(r)))
    doAssert false
  except ValueError as e:
    doAssert e.msg ==
      "SpsOptions.relationColumns: rcvLine (columns 59-50): the last column " &
      "is before the first", e.msg

proc diagnostics_carry_columns() =
  # The diagnostic of a bad field says where the field stands: the
  # specification's columns, or the caller's.
  var channel = rel(4, 2000, 3000)
  channel.putCol(39, " 1x4")
  let f = parseSps(lines(badRecords() & @[channel]), "bad")
  var seen: seq[string] = @[]
  for d in f.log:
    seen.add d.loc.field & " " & $d.loc.column & "-" & $d.loc.lastColumn
  for want in [
    "R.easting 47-55", "R.time 75-80", "S.index 24-24", "X.fieldRecord 8-15",
    "X.fromChannel 39-43", "recordId 1-1", " 81-86",
  ]:
    doAssert want in seen, want & " not in " & $seen
  var e = -1
  for i, d in f.log:
    if d.loc.field == "R.easting" and d.msg.startsWith("not a number"):
      e = i
  doAssert e >= 0 and $f.log[e].loc == "bad, record 1, columns 47-55, field R.easting",
    $f.log[e].loc
  # Kept in the NIF form of a log.
  let back = parseDiagnostics(toNif(f.log))
  doAssert back.len == f.log.len
  for i in 0 ..< back.len:
    doAssert back[i].loc == f.log[i].loc, $back[i]
  # The caller's columns.
  var easting = shifted(pt(pkReceiver, 3000, 100, 400000.5, 6200000.5))
  easting.putCol(48, "  4x0000.")
  let moved = parseSps(
    lines([H00v21, easting]),
    "moved",
    SpsOptions(pointColumns: some(shiftedColumns(sps21))),
  )
  doAssert moved.log.len >= 1 and moved.log[0].loc.field == "R.easting" and
    moved.log[0].loc.column == 48 and moved.log[0].loc.lastColumn == 56, $moved.log
  doAssert "columns 48-56" in $moved.log[0]
  # Diagnostics of no field have no columns.
  doAssert parseSps("R\n", "r").log.len > 0
  for d in parseSps("\x01\n", "b", SpsOptions(skipBinary: true)).log:
    doAssert d.loc.column == 0 and d.loc.lastColumn == 0 and "column" notin $d.loc

proc main*() =
  defaults_read_as_before()
  column_map_types()
  check_finds_each_problem()
  spec_ranges_read_as_defaults()
  shifted_fields_read_with_ranges()
  another_revision_refused()
  keepraw_false_refused()
  added_record_refused()
  edited_point_refused()
  edited_relation_refused()
  read_as_one_kind()
  forced_kind_reads_column_one()
  header_lines_over_non_h_lines()
  overlapping_ranges_refused()
  diagnostics_carry_columns()

when isMainModule:
  main()
