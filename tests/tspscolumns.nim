## SPS column ranges, header lines and record kinds given by the caller
## (`SpsOptions.pointColumns`, `relationColumns`, `headerLines`, `readAs`).
##
## `defaults_read_as_before`: every input of a corpus (Rev 1.0 and 2.1; R, S,
## X and O; lines, CR LF, fixed 80-byte ASCII and EBCDIC; bad fields) reads,
## with the default options and with the specification's ranges given, to
## exactly the values the reader gave before the options existed (a digest
## of every value, recorded then). `check_finds_each_problem`: `check` names
## each kind of problem of column ranges.
##
## Seen failing: with the specification's easting ending in column 54
## (`defaults_read_as_before`); with each test of `check` taken out alone
## (missing, inverted, outside, width, overlap: `check_finds_each_problem`).

import std/[assertions, options, streams, strutils]
import parseSEG
import parseSEG/common/ebcdic
import parseSEG/survey/cards # column helpers (internal)

const H00v21 = "H00 SPS format version          SPS 2.1;"
const H00v10 = "H00 SPS format version          SPS001,12.10.90"

proc pt(kind: SpsPointKind, line, point: float64, e, n: float64, rev = sps21,
    lineName = ""): string =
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
  for r in records: result.add r & eol

proc fixed(records: openArray[string]): string =
  for r in records: result.add r.alignLeft(80)

proc records21(): seq[string] =
  @[H00v21, "H20 Projection type             UTM;",
    pt(pkReceiver, 3000, 100, 400000.5, 6200000.5), pt(pkReceiver, 3000, 102, 400025.5, 6200000),
    "C a comment", "", pt(pkSource, 1000, 2000, 401000, 6201000.2),
    rel(1, 2000, 3000), rel(2, 2002, 3001), rel(3, 2004, 3000, kind = 'O'), "EOF"]

proc records10(): seq[string] =
  @[H00v10, pt(pkReceiver, NaN, 100, 400000.5, 6200000.5, sps10, "L3000A"),
    pt(pkReceiver, 3000, 102, 400025.5, 6200000, sps10),
    pt(pkSource, 1000, 2000, 401000, 6201000.2, sps10), rel(1, 2000, 3000, sps10),
    rel(2, 2002, 3001, sps10)]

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
  @[H00v21, easting, time, late, index, noRecord, run, "Q unknown", rel(3, 2000, 3000) & "  tail"]

func fnv(s: string): uint64 =
  ## FNV-1a, 64 bits: the same on every platform.
  result = 14695981039346656037'u64
  for c in s:
    result = (result xor uint64(ord(c))) * 1099511628211'u64

proc addObj[T](res: var string, o: T) =
  for name, v in o.fieldPairs:
    res.add name & "="
    when v is float64: res.add $cast[uint64](v)
    else: res.add $v
    res.add '|'
  res.add '\n'

proc digest(f: SpsFile): uint64 =
  ## Every value of `f` the reader gave before the column options, and its
  ## diagnostics without their columns.
  var s = f.name & " " & $f.revision & " " & $f.revisionDeclared & " " & $f.layout & " " &
    $f.crlf & " " & $f.finalNewline & "\n"
  let o = f.options
  s.add $o.revision & " " & $o.strictImpliedDecimals & " " & $o.layout & " " & $o.forceLayout &
    " " & $o.keepRaw & " " & $o.skipBinary & " " & $o.maxJunkBytes & " " & $o.keepNames & "\n"
  for h in f.headers: s.addObj h
  for p in f.points: s.addObj p
  for r in f.relations: s.addObj r
  for c in f.comments: s.add c & "\n"
  for c in f.others: s.add c & "\n"
  for e in f.order: s.addObj e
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
  for b in encodeEbcdic(fixed(records21())): ebcdicText.add char(b)
  @[Input(name: "lines21", text: lines(records21())),
    Input(name: "crlf21", text: lines(records21(), "\r\n")),
    Input(name: "lines10", text: lines(records10())),
    Input(name: "vote21", text: lines(records21()[2 .. ^1])),
    Input(name: "vote10", text: lines(records10()[1 .. ^1])),
    Input(name: "fixed21", text: fixed(records21())),
    Input(name: "ebcdic21", text: ebcdicText),
    Input(name: "bad21", text: lines(badRecords())),
    Input(name: "strict21", text: lines(records21()),
      opts: SpsOptions(strictImpliedDecimals: true, keepRaw: false, keepNames: false)),
    Input(name: "forced10", text: lines(records21()), opts: SpsOptions(revision: sps10))]

const before = [
  ("lines21", 11889653822308596022'u64), ("crlf21", 7474970744627793645'u64),
  ("lines10", 12341928283318171003'u64), ("vote21", 6858949351464353872'u64),
  ("vote10", 7194097896194158179'u64), ("fixed21", 9222903407424768116'u64),
  ("ebcdic21", 12436864123581974456'u64), ("bad21", 5984413492609185143'u64),
  ("strict21", 2542526090877588258'u64), ("forced10", 4773952955792009813'u64)]
  ## The digests of `corpus` the reader gave before the column options.

proc defaults_read_as_before() =
  let inputs = corpus()
  for i, input in inputs:
    let d = digest(parseSps(input.text, input.name, input.opts))
    doAssert before[i] == (input.name, d), input.name & ": " & $d

proc check_finds_each_problem() =
  for rev in [sps10, sps21]:
    doAssert check(specPointColumns(rev)).len == 0
    doAssert check(specRelationColumns(rev)).len == 0
  doAssert specPointColumns(spsAuto) == specPointColumns(sps21)
  var c = specPointColumns(sps21)
  c[pfEasting] = Columns(first: 47, last: 56)
  let overlap = check(c)
  doAssert overlap == @[ColumnProblem(kind: cpOverlap, field: "easting",
    columns: Columns(first: 47, last: 56), other: "northing",
    otherColumns: Columns(first: 56, last: 65))], $overlap
  doAssert $overlap[0] == "easting (columns 47-56) overlaps northing (columns 56-65)"
  c = specPointColumns(sps21)
  c[pfNorthing] = Columns()
  c[pfElevation] = Columns(first: 71, last: 66)
  c[pfCode] = Columns(first: 1, last: 2)
  c[pfTime] = Columns(first: 75, last: 79)
  c[pfDay] = Columns(first: 79, last: 81)
  let kinds = check(c)
  doAssert kinds.len == 5, $kinds
  for (kind, field) in [(cpMissing, "northing"), (cpInverted, "elevation"),
      (cpOutside, "code"), (cpWidth, "time"), (cpOutside, "dayOfYear")]:
    doAssert ColumnProblem(kind: kind, field: field, columns: c[parseEnum[SpsPointField](field)]) in
      kinds, $kind & " " & field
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
  doAssert ColumnProblem(kind: cpWidth, field: "instrumentCode",
    columns: Columns(first: 13, last: 14)) in rp

proc main*() =
  defaults_read_as_before()
  check_finds_each_problem()

when isMainModule: main()
