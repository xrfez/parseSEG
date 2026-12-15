## `previewSps`: the first lines of an SPS file as the reader would take
## them, line by line and field by field.
##
## `points_and_relations`: Rev 1.0 and 2.1 R, S and X files, with and without
## H records, give each line's kind and each field's columns, text and value;
## the revision comes from H00 or from the vote of the data records.
## `header_rows_detected`: a title, blank lines and H records above the data
## are the detected header rows, whatever `SpsOptions.headerLines` says; with
## it given, the lines in it are header lines. `picked_columns_and_kind`: a
## letterless file with moved fields reads with the caller's columns and
## kind. `short_lines_tabs_crlf`, `bad_fields_said`: a line shorter than a
## field, a tab, CR LF, a field that does not read (its text kept, its
## problem said, on every line however many) and the field a problem is
## given to. `lines_bounded`: fewer and more lines than `maxLines`, a stream
## read only at its head and rewound. `not_survey_text`: an empty text, a
## text that is no survey file, `EOF`, binary lines, a byte order mark.
## `bad_ranges_raise`: ranges that fail `check` and a field asked of a line
## of another kind raise `ValueError`.
##
## Seen failing, each guard of `previewSps` taken out alone: the column
## check (`bad_ranges_raise`), the `maxLines` bound (`lines_bounded`), the
## rewind (`lines_bounded`), the header block test (`header_rows_detected`),
## the second read of the caller's header block for the detection
## (`header_rows_detected`), the blank test of `headerOthers`
## (`header_rows_detected`), the per-line reset of the repeat cap
## (`bad_fields_said`), the attribution of a problem by its columns
## (`bad_fields_said`), the `EOF` test and the `skipBinary` test
## (`not_survey_text`), the line kind test of `[]` (`bad_ranges_raise`).

import std/[assertions, math, options, streams, strutils]
import parseSEG

const H00v21 = "H00 SPS format version          SPS 2.1;"
const H00v10 = "H00 SPS format version          SPS001,12.10.90"

proc pt(kind: SpsPointKind, line, point: float64, e, n: float64, rev = sps21): string =
  var p = initSpsPoint(kind)
  (p.line, p.point) = (line, point)
  p.code = "G1"
  p.staticCorrection = 3
  p.pointDepth = 1.5
  (p.easting, p.northing, p.elevation) = (e, n, 31.5)
  p.dayOfYear = 123
  (p.hour, p.minute, p.second) = (9, 15, 30)
  encodeSps(p, rev)

proc rel(rec: int64, srcPoint, rcvLine: float64, rev = sps21): string =
  var r = initSpsRelation()
  r.fieldTape = "TAPE1"
  r.fieldRecord = rec
  (r.srcLine, r.srcPoint) = (1000.0, srcPoint)
  (r.fromChannel, r.toChannel, r.channelIncrement) = (1'i64, 240'i64, 1)
  (r.rcvLine, r.fromReceiver, r.toReceiver) = (rcvLine, 100.0, 339.0)
  encodeSps(r, rev)

proc lines(records: openArray[string], eol = "\n"): string =
  for r in records: result.add r & eol

proc shifted(rec: string): string =
  ## A point record without its letter, easting and northing one column to
  ## the right of the specification's: line 1-10, point 11-20, ...
  let moved = rec[0 .. 45] & " " & rec[46 .. 64] & rec[66 .. ^1]
  moved[1 .. ^1]

proc shiftedColumns(): SpsPointColumns =
  result = specPointColumns(sps21)
  for c in result.mitems:
    if c.first > 0:
      c.first -= 1
      c.last -= 1
  result[pfEasting] = Columns(first: 47, last: 55)
  result[pfNorthing] = Columns(first: 56, last: 65)
  result[pfElevation] = Columns(first: 66, last: 70)

type CountingStream = ref object of StreamObj
  ## A string stream that counts the bytes read from it.
  inner: StringStream
  read: int64

proc csReadData(s: Stream, buffer: pointer, bufLen: int): int =
  let c = CountingStream(s)
  result = c.inner.readData(buffer, bufLen)
  c.read += result

proc csSetPosition(s: Stream, pos: int) = CountingStream(s).inner.setPosition(pos)

proc csGetPosition(s: Stream): int = CountingStream(s).inner.getPosition

proc csAtEnd(s: Stream): bool = CountingStream(s).inner.atEnd

proc newCountingStream(text: string): CountingStream =
  CountingStream(inner: newStringStream(text), readDataImpl: csReadData,
    setPositionImpl: csSetPosition, getPositionImpl: csGetPosition, atEndImpl: csAtEnd)

proc points_and_relations() =
  block rev21_receivers:
    let p = previewSps(lines([H00v21, pt(pkReceiver, 3000, 101, 400000.5, 6200000.5),
      pt(pkReceiver, 3000, 102, 400010.5, 6200000.5)]))
    doAssert p.revision == sps21 and p.revisionDeclared and p.layout == tlLines
    doAssert p.lines.len == 3 and p.lines[0].kind == slHeader and p.lines[0].recordType == 'H'
    doAssert p.lines[0].fields.len == 0 and p.headerLines == 1 and p.headerOthers == 0
    let l = p.lines[2]
    doAssert l.number == 3 and l.kind == slPoint and l.recordType == 'R' and l.reads
    doAssert l.fields.len == SpsPointField.high.ord + 1
    doAssert l[pfPoint].name == "point" and l[pfPoint].columns == Columns(first: 12, last: 21)
    doAssert l[pfPoint].text == "102.00" and l[pfPoint].value == 102
    doAssert l[pfEasting].value == 400010.5 and l[pfEasting].text == "400010.5"
    doAssert l[pfCode].text == "G1" and l[pfCode].value.isNaN
    doAssert l[pfIndex].value == 1 and l[pfDay].value == 123 and l[pfTime].value == 91530
    doAssert l[pfWater].text == "" and l[pfWater].value.isNaN and l[pfWater].problem == ""
    doAssert p.dataLines == 2 and p.unreadLines == 0 and not p.truncated
  block rev10_sources_without_h:
    let p = previewSps(lines([pt(pkSource, 12, 7, 500000.0, 6000000.0, sps10),
      pt(pkSource, 12, 8, 500000.0, 6000025.0, sps10)]))
    doAssert p.revision == sps10 and not p.revisionDeclared # voted by the records
    let l = p.lines[1]
    doAssert l.kind == slPoint and l.recordType == 'S' and l.reads
    doAssert l[pfLine].columns == Columns(first: 2, last: 17) and l[pfLine].text == "12"
    doAssert l[pfPoint].columns == Columns(first: 18, last: 25) and l[pfPoint].value == 8
    doAssert l[pfNorthing].value == 6000025.0 and p.headerLines == 0
  block relations_both_revisions:
    for (rev, h00) in [(sps21, H00v21), (sps10, H00v10)]:
      let p = previewSps(lines([h00, rel(7, 201, 3000, rev), rel(8, 202, 3000, rev)]))
      doAssert p.revision == rev and p.revisionDeclared
      let l = p.lines[2]
      doAssert l.kind == slRelation and l.recordType == 'X' and l.reads
      doAssert l[rfRecord].value == 8 and l[rfSrcPoint].value == 202
      doAssert l[rfTape].text == "TAPE1" and l[rfTape].value.isNaN
      doAssert l[rfToChannel].value == 240 and l[rfRcvLine].value == 3000
      doAssert l[rfRecord].columns == specRelationColumns(rev)[rfRecord]
    let p = previewSps(lines([rel(7, 201, 3000, sps10)]))
    doAssert p.revision == sps10 and not p.revisionDeclared

proc header_rows_detected() =
  let data = [pt(pkReceiver, 3000, 101, 400000.5, 6200000.5),
    pt(pkReceiver, 3000, 102, 400010.5, 6200000.5)]
  let text = lines(@["Survey of the north block", "", "C a comment", H00v21,
    "H01 Description of survey area  north"] & @data)
  block detected:
    let p = previewSps(text)
    # The title reads as an S that does not: it is counted, not refused.
    doAssert p.lines[0].kind == slPoint and not p.lines[0].reads
    doAssert p.lines[1].kind == slOther and p.lines[2].kind == slComment
    doAssert p.headerLines == 5 and p.headerOthers == 2 # the title and the comment
    doAssert p.dataLines == 3 and p.unreadLines == 1
  block given:
    for given in [2, 5, 6]:
      let p = previewSps(text, SpsOptions(headerLines: given))
      doAssert p.headerLines == 5 # whatever the caller gave
      doAssert p.lines[0].kind == slHeaderLine and p.lines[0].fields.len == 0
      doAssert p.lines[1].kind == slOther # blank, in the block or not
      if given >= 5:
        doAssert p.lines[2].kind == slHeaderLine and p.lines[3].kind == slHeader
        doAssert p.unreadLines == 0
      if given == 6: doAssert p.lines[5].kind == slHeaderLine # an R line in the block
  block none_reads:
    let p = previewSps(lines(["Survey of the north block", "R  broken"]))
    doAssert p.headerLines == 0 and p.headerOthers == 0 and p.unreadLines == 2

proc picked_columns_and_kind() =
  let cols = shiftedColumns()
  doAssert check(cols, sraReceivers).len == 0
  let recs = [pt(pkReceiver, 3000, 101, 400000.5, 6200000.5).shifted,
    pt(pkReceiver, 3000, 102, 400010.5, 6200010.5).shifted]
  let text = lines(@["Receivers of line 3000"] & @recs)
  let opts = SpsOptions(pointColumns: some(cols), readAs: sraReceivers, revision: sps21)
  block before_header:
    let p = previewSps(text, opts)
    doAssert p.lines[0].kind == slPoint and not p.lines[0].reads
    doAssert p.headerLines == 1 and p.headerOthers == 1
  block with_header:
    var o = opts
    o.headerLines = 1
    let p = previewSps(text, o)
    doAssert p.lines[0].kind == slHeaderLine and p.headerLines == 1
    let l = p.lines[2]
    doAssert l.kind == slPoint and l.recordType == 'R' and l.reads
    doAssert l[pfLine].columns == Columns(first: 1, last: 10) and l[pfLine].value == 3000
    doAssert l[pfEasting].columns == Columns(first: 47, last: 55)
    doAssert l[pfEasting].value == 400010.5 and l[pfNorthing].value == 6200010.5
    doAssert p.dataLines == 2 and p.unreadLines == 0
  block relation_kind:
    let x = rel(7, 201, 3000)
    var rc = specRelationColumns(sps21)
    for c in rc.mitems:
      c.first -= 1
      c.last -= 1
    let p = previewSps(lines([x[1 .. ^1]]), SpsOptions(relationColumns: some(rc),
      readAs: sraRelation, revision: sps21))
    doAssert p.lines[0].kind == slRelation and p.lines[0].recordType == 'X'
    doAssert p.lines[0][rfRecord].value == 7 and p.lines[0].reads

proc short_lines_tabs_crlf() =
  let full = pt(pkReceiver, 3000, 101, 400000.5, 6200000.5)
  block short_line:
    let p = previewSps(lines([H00v21, full[0 .. 59]]))
    let l = p.lines[1]
    doAssert l[pfEasting].value == 400000.5
    doAssert l[pfNorthing].text == "6200" and l[pfNorthing].value == 6200
    doAssert l[pfElevation].text == "" and l[pfElevation].value.isNaN
    doAssert l[pfTime].value.isNaN and l.reads
  block tabs:
    # A tab is one column: around a field it is trimmed, in one it is text.
    var withTab = full
    withTab[45] = '\t'
    var inField = full
    inField[49] = '\t'
    let p = previewSps(lines([H00v21, withTab, inField]))
    doAssert p.lines[1].reads and p.lines[1][pfEasting].value == 400000.5
    doAssert p.lines[2][pfEasting].text == "40\t000.5" and not p.lines[2].reads
    doAssert p.lines[2][pfEasting].problem.startsWith("not a number: '40\t000.5'")
  block crlf:
    let p = previewSps(lines([H00v21, full], "\r\n"))
    doAssert p.lines[1].text == full and p.lines[1].reads
    doAssert p.lines[1][pfTime].value == 91530

proc bad_fields_said() =
  var recs = @[H00v21]
  for i in 0 ..< 8:
    var r = pt(pkSource, 3000, float64(101 + i), 400000.5, 6200000.5)
    r[51] = 'x' # easting
    recs.add r
  let p = previewSps(lines(recs))
  doAssert p.dataLines == 8 and p.unreadLines == 8
  for l in p.lines[1 .. ^1]:
    # More bad lines than the reader logs of a kind: each still says why.
    doAssert l[pfEasting].text == "4000x0.5" and l[pfEasting].value.isNaN
    doAssert l[pfEasting].problem == "not a number: '4000x0.5'; no coordinates"
    doAssert l[pfNorthing].problem == "" and l.problem == ""
  # "no coordinates" is named after the easting; it goes to the field missing.
  let noNorth = pt(pkSource, 3000, 101, 400000.5, NaN)
  let q = previewSps(lines([H00v21, noNorth]))
  doAssert q.lines[1][pfEasting].problem == ""
  doAssert q.lines[1][pfNorthing].problem == "no coordinates"

proc lines_bounded() =
  var recs = @[H00v21]
  for i in 0 ..< 10: recs.add pt(pkReceiver, 3000, float64(101 + i), 400000.5, 6200000.5)
  let text = lines(recs)
  doAssert previewSps(text, maxLines = 11).lines.len == 11
  doAssert not previewSps(text, maxLines = 11).truncated
  doAssert not previewSps(text, maxLines = 200).truncated
  let p = previewSps(text, maxLines = 4)
  doAssert p.lines.len == 4 and p.truncated and p.lines[3].number == 4
  doAssert p.dataLines == 3
  # A large file: its head is read, never the rest; the stream is rewound.
  var big = text
  for i in 0 ..< 60_000: big.add pt(pkReceiver, 3001, float64(i), 400000.5, 6200000.5) & "\n"
  let s = newCountingStream(big)
  s.setPosition(0)
  let b = previewSps(s)
  doAssert b.lines.len == 200 and b.truncated and b.unreadLines == 0
  doAssert s.read < int64(big.len) div 2 and s.getPosition == 0
  doAssert previewSps(s).lines[199].text == b.lines[199].text

proc not_survey_text() =
  block empty:
    let p = previewSps("")
    doAssert p.lines.len == 0 and p.headerLines == 0 and p.dataLines == 0
    doAssert not p.truncated and p.revision == sps21
  block other_text:
    let p = previewSps("name,easting,northing\n1,400000.5,6200000.5\n\nfoo bar\n")
    doAssert p.lines.len == 4 and p.dataLines == 0 and p.headerLines == 0
    for l in p.lines:
      doAssert l.kind == slOther and l.recordType == ' ' and not l.reads
    doAssert p.lines[0].problem == "unknown record type 'n'; kept raw"
    doAssert p.lines[2].problem == ""
  block eof_and_binary:
    let r = pt(pkReceiver, 3000, 101, 400000.5, 6200000.5)
    let text = lines([H00v21, r, "R\0\0binary", "EOF"])
    let p = previewSps(text, SpsOptions(skipBinary: true))
    doAssert p.lines[2].kind == slOther and p.lines[2].fields.len == 0
    doAssert p.lines[2].problem.startsWith("binary data")
    doAssert p.lines[3].kind == slOther and p.lines[3].problem == ""
    doAssert previewSps(text).lines[2].kind == slPoint # read as what it starts like
  block byte_order_mark:
    let p = previewSps("\xEF\xBB\xBF" & lines([H00v21]))
    doAssert p.lines[0].kind == slHeader and p.revisionDeclared

proc bad_ranges_raise() =
  var cols = specPointColumns(sps21)
  cols[pfEasting] = Columns(first: 48, last: 57)
  let text = lines([H00v21, pt(pkReceiver, 3000, 101, 400000.5, 6200000.5)])
  for stream in [false, true]:
    var msg = ""
    try:
      let opts = SpsOptions(pointColumns: some(cols))
      discard (if stream: previewSps(newStringStream(text), opts) else: previewSps(text, opts))
    except ValueError as e:
      msg = e.msg
    doAssert "easting (columns 48-57) overlaps northing (columns 56-65)" in msg, msg
  let p = previewSps(text)
  doAssertRaises(ValueError): discard p.lines[0][pfEasting]
  doAssertRaises(ValueError): discard p.lines[1][rfRecord]

proc main*() =
  points_and_relations()
  header_rows_detected()
  picked_columns_and_kind()
  short_lines_tabs_crlf()
  bad_fields_said()
  lines_bounded()
  not_survey_text()
  bad_ranges_raise()

when isMainModule: main()
