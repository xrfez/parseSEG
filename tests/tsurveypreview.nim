## `previewSps`: the first lines of an SPS file as the reader would take
## them, line by line and field by field.
##
## `points_and_relations`: Rev 1.0 and 2.1 R, S and X files, with and without
## H records, give each line's kind and each field's columns, text and value;
## the revision comes from H00 or from the vote of the data records.
## `header_rows_detected`: a title, blank lines and H records above the data
## are the detected header rows, whatever `SpsOptions.headerLines` says; with
## it given, the lines in it are header lines. `warned_station_is_data`: a
## station with a warning on a field it does not need is a data line, so the
## lines above it are the detected header; a file whose every station warns
## still proposes those rows, and `unreadLines` stays 0 (`warnedLines` counts
## the warnings). With no data line in the preview, 0 header rows are
## proposed; a title taken as a point is no data line.
## `picked_columns_and_kind`: a letterless file with moved fields reads with
## the caller's columns and
## kind. `short_lines_tabs_crlf`, `bad_fields_said`: a line shorter than a
## field, a tab, CR LF, a field that does not read (its text kept, its
## problem said, on every line however many) and the field a problem is
## given to. `lines_bounded`: fewer and more lines than `maxLines`, a stream
## read only at its head and rewound. `not_survey_text`: an empty text, a
## text that is no survey file, `EOF`, binary lines, a byte order mark.
## `bad_ranges_raise`: ranges that fail `check` and a field asked of a line
## of another kind raise `ValueError`. `preview_agrees_with_reader`: every
## line of a corpus (Rev 1.0 and 2.1, R, S and X, bad fields of each kind,
## a title, comments, blank, unknown, binary and `EOF` lines, CR LF, a tab, a
## short line), with default options, a header block, picked columns and a
## forced kind, previews as `parseSps` reads it: its kind, each field's
## value and text, and each diagnostic of a field as the problem of the field
## whose columns it names, and no other. `header_rows_table`: every built
## input of {no title, "Line 3000", a title starting with R, S, X, O} x {no
## H, H00 and H01, an H block with a blank line} x {by letter, a forced kind
## on a letterless file} x {no station, the first, every station with a
## warning} x {1.0, 2.1} x {R, S, X}: `parseSps` given the proposed header
## rows keeps exactly the stations written, and `dataLines` is 3; a CSV,
## ranges that fit no line and a file with no coordinates have no data
## line. `header_rows_known_misses`: a first station with blank
## coordinates, H26 rulers of digits under a forced kind, and a header
## longer than `maxLines`, pinned with the answer they give.
## `point_coordinates_are_data`: a point whose easting and northing hold
## values is a data line whatever its line and point names hold (L in the
## name, or blank), for R and S. Failed first while those names had to hold
## a value too: `p.headerLines == 1` R 1.0 line letter false: header 2.
## `header_rows_table` failed on the rule "the first line taken as a point
## or relation" (a title and H records under a forced kind, a title with R,
## S, X or O by letter were taken as data).
##
## Seen failing, each guard of `previewSps` taken out alone: the column
## check (`bad_ranges_raise`), the `maxLines` bound (`lines_bounded`), the
## rewind (`lines_bounded`), the header block test (`header_rows_detected`),
## the second read of the caller's header block for the detection
## (`header_rows_detected`), the blank test of `headerOthers`
## (`header_rows_detected`), the per-line reset of the repeat cap
## (`bad_fields_said`), the attribution of a problem by its columns
## (`bad_fields_said`), the `EOF` test and the `skipBinary` test
## (`not_survey_text`), the line kind test of `[]` (`bad_ranges_raise`), the
## data-line test of the counts (a point needs easting and northing, not its
## names: `header_rows_detected`), of the detected header and of its second read
## (`picked_columns_and_kind`), of a relation (`header_rows_table`), the 1.0
## name test of a needed field (`header_rows_known_misses`), the
## `warnedLines` count and not counting a
## field warning as unread (`header_rows_detected`), the unread count of a
## line that is not a record (`header_rows_detected`); and
## `preview_agrees_with_reader` with the elevation given the easting's value,
## the last channel the first's, and problems given by name only.
## `line_verdicts` checks the verdicts and their counts across both preview
## overloads, including 4,000 seeded texts. First failed with all verdicts
## left at None while the preview still counted the lines.

import std/[assertions, math, options, random, streams, strutils]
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
  for r in records:
    result.add r & eol

proc line_verdicts() =
  for rev in [sps10, sps21]:
    let h00 = if rev == sps10: H00v10 else: H00v21
    let good = pt(pkReceiver, 3000, 101, 400000.5, 6200000.5, rev)
    let cols = specPointColumns(rev)
    var warned = good
    warned[cols[pfIndex].first - 1] = '0'
    let bad = good[0 ..< (cols[pfEasting].first - 1)]
    for readAs in [sraLetter, sraReceivers]:
      var records = [h00, "North block", "", good, warned, bad, "EOF", good]
      if readAs == sraReceivers:
        for i in [3, 4, 5, 7]:
          records[i][0] = ' '
      let text = lines(records)
      for headerLines in [0, 3]:
        let opts = SpsOptions(revision: rev, readAs: readAs, headerLines: headerLines)
        let textPreview = previewSps(text, opts, maxLines = 7)
        let streamPreview = previewSps(newStringStream(text), opts, maxLines = 7)
        let header = if headerLines == 0 and readAs != sraLetter: lvUnread else: lvNone
        let title = if headerLines == 0: lvUnread else: lvNone
        let expected = [header, title, lvNone, lvData, lvWarned, lvUnread, lvNone]
        for p in [textPreview, streamPreview]:
          doAssert p.truncated and p.lines.len == expected.len
          for i, verdict in expected:
            doAssert p.lines[i].verdict == verdict,
              records[i] & " has verdict " & $p.lines[i].verdict & ", expected " &
                $verdict

    let records = [
      h00,
      "H01 North block",
      "North block",
      "C note",
      " ",
      "",
      "EOF",
      "R broken",
      "X broken",
      good,
      warned,
      bad,
      rel(7, 201, 3000, rev),
      "\x00\x01\x02",
    ]
    var rng = initRand(65)
    for i in 0 ..< 2_000:
      var text = ""
      for j in 0 ..< rng.rand(1 .. 20):
        text.add rng.sample(records) & "\n"
      let opts = SpsOptions(
        revision: rev,
        readAs: rng.rand(sraLetter .. sraRelation),
        headerLines: rng.rand(0 .. 5),
        skipBinary: rng.rand(0 .. 1) == 1,
      )
      let maxLines = rng.rand(0 .. 20)
      let p =
        if i mod 2 == 0:
          previewSps(text, opts, maxLines)
        else:
          previewSps(newStringStream(text), opts, maxLines)
      var totals: array[SpsLineVerdict, int]
      for line in p.lines:
        inc totals[line.verdict]
      let sample = $rev & " sample " & $i
      doAssert totals[lvData] + totals[lvWarned] == p.dataLines, sample
      doAssert totals[lvWarned] == p.warnedLines, sample
      doAssert totals[lvUnread] == p.unreadLines, sample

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

proc csSetPosition(s: Stream, pos: int) =
  CountingStream(s).inner.setPosition(pos)

proc csGetPosition(s: Stream): int =
  CountingStream(s).inner.getPosition

proc csAtEnd(s: Stream): bool =
  CountingStream(s).inner.atEnd

proc newCountingStream(text: string): CountingStream =
  CountingStream(
    inner: newStringStream(text),
    readDataImpl: csReadData,
    setPositionImpl: csSetPosition,
    getPositionImpl: csGetPosition,
    atEndImpl: csAtEnd,
  )

proc points_and_relations() =
  block rev21_receivers:
    let p = previewSps(
      lines(
        [
          H00v21,
          pt(pkReceiver, 3000, 101, 400000.5, 6200000.5),
          pt(pkReceiver, 3000, 102, 400010.5, 6200000.5),
        ]
      )
    )
    doAssert p.revision == sps21 and p.revisionDeclared and p.layout == tlLines
    doAssert p.lines.len == 3 and p.lines[0].kind == slHeader and
      p.lines[0].recordType == 'H'
    doAssert p.lines[0].fields.len == 0 and p.headerLines == 1 and p.headerOthers == 0
    let l = p.lines[2]
    doAssert l.number == 3 and l.kind == slPoint and l.recordType == 'R' and l.reads
    doAssert l.fields.len == SpsPointField.high.ord + 1
    doAssert l[pfPoint].name == "point" and
      l[pfPoint].columns == Columns(first: 12, last: 21)
    doAssert l[pfPoint].text == "102.00" and l[pfPoint].value == 102
    doAssert l[pfEasting].value == 400010.5 and l[pfEasting].text == "400010.5"
    doAssert l[pfCode].text == "G1" and l[pfCode].value.isNaN
    doAssert l[pfIndex].value == 1 and l[pfDay].value == 123 and l[pfTime].value == 91530
    doAssert l[pfWater].text == "" and l[pfWater].value.isNaN and
      l[pfWater].problem == ""
    doAssert p.dataLines == 2 and p.unreadLines == 0 and not p.truncated
  block rev10_sources_without_h:
    let p = previewSps(
      lines(
        [
          pt(pkSource, 12, 7, 500000.0, 6000000.0, sps10),
          pt(pkSource, 12, 8, 500000.0, 6000025.0, sps10),
        ]
      )
    )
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
  let data = [
    pt(pkReceiver, 3000, 101, 400000.5, 6200000.5),
    pt(pkReceiver, 3000, 102, 400010.5, 6200000.5),
  ]
  let text = lines(
    @[
      "North block survey", "", "C a comment", H00v21,
      "H01 Description of survey area  north",
    ] & @data
  )
  block detected:
    let p = previewSps(text)
    # The title is not a record: unread, and above the first data line.
    doAssert p.lines[0].kind == slOther and p.lines[0].problem.len > 0
    doAssert p.lines[1].kind == slOther and p.lines[2].kind == slComment
    doAssert p.headerLines == 5 and p.headerOthers == 2 # the title and the comment
    doAssert p.dataLines == 2 and p.warnedLines == 0 and p.unreadLines == 1
  block given:
    for given in [2, 5, 6]:
      let p = previewSps(text, SpsOptions(headerLines: given))
      doAssert p.headerLines == 5 # whatever the caller gave
      doAssert p.lines[0].kind == slHeaderLine and p.lines[0].fields.len == 0
      doAssert p.lines[1].kind == slOther # blank, in the block or not
      if given >= 5:
        doAssert p.lines[2].kind == slHeaderLine and p.lines[3].kind == slHeader
        doAssert p.unreadLines == 0
      if given == 6:
        doAssert p.lines[5].kind == slHeaderLine
        # an R line in the block
  block none_reads:
    # Both start with a record letter: points with no coordinates, unread
    # lines and no data.
    let p = previewSps(lines(["Survey of the north block", "R  broken"]))
    doAssert p.headerLines == 0 and p.headerOthers == 0
    doAssert p.dataLines == 0 and p.warnedLines == 0 and p.unreadLines == 2

proc picked_columns_and_kind() =
  let cols = shiftedColumns()
  doAssert check(cols, sraReceivers).len == 0
  let recs = [
    pt(pkReceiver, 3000, 101, 400000.5, 6200000.5).shifted,
    pt(pkReceiver, 3000, 102, 400010.5, 6200010.5).shifted,
  ]
  let text = lines(@["Receivers of line 3000"] & @recs)
  let opts = SpsOptions(pointColumns: some(cols), readAs: sraReceivers, revision: sps21)
  block before_header:
    let p = previewSps(text, opts)
    doAssert p.lines[0].kind == slPoint and not p.lines[0].reads
    # Forced kind: the title is a point with no line number, not data.
    doAssert p.headerLines == 1 and p.headerOthers == 1
    doAssert p.dataLines == 2 and p.warnedLines == 0 and p.unreadLines == 1
  block with_header:
    var o = opts
    o.headerLines = 1
    let p = previewSps(text, o)
    # The line stays a header line; re-read, it is a point but no data.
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
    let p = previewSps(
      lines([x[1 .. ^1]]),
      SpsOptions(relationColumns: some(rc), readAs: sraRelation, revision: sps21),
    )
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
  doAssert p.dataLines == 0 and p.warnedLines == 0 and p.unreadLines == 8 # no easting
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
  for i in 0 ..< 10:
    recs.add pt(pkReceiver, 3000, float64(101 + i), 400000.5, 6200000.5)
  let text = lines(recs)
  doAssert previewSps(text, maxLines = 11).lines.len == 11
  doAssert not previewSps(text, maxLines = 11).truncated
  doAssert not previewSps(text, maxLines = 200).truncated
  let p = previewSps(text, maxLines = 4)
  doAssert p.lines.len == 4 and p.truncated and p.lines[3].number == 4
  doAssert p.dataLines == 3
  # A large file: its head is read, never the rest; the stream is rewound.
  var big = text
  for i in 0 ..< 60_000:
    big.add pt(pkReceiver, 3001, float64(i), 400000.5, 6200000.5) & "\n"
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
    doAssert p.unreadLines == 3 and p.warnedLines == 0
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
    doAssert p.unreadLines == 1 and p.dataLines == 1 and p.warnedLines == 0
    doAssert previewSps(text).lines[2].kind == slPoint # read as what it starts like
  block byte_order_mark:
    let p = previewSps("\xEF\xBB\xBF" & lines([H00v21]))
    doAssert p.lines[0].kind == slHeader and p.revisionDeclared

proc warned_station_is_data() =
  # A point whose coordinates hold values is a data line, a field warning
  # or not, and so is a relation whose needed fields do. Header rows are the
  # lines above the first such line. A warning on another field is counted
  # in warnedLines, not unread.
  proc station(index: int, point: float64): string =
    var p = initSpsPoint(pkReceiver)
    (p.line, p.point, p.index) = (3000.0, point, index)
    p.code = "G1"
    p.staticCorrection = 3
    p.pointDepth = 1.5
    (p.easting, p.northing, p.elevation) = (400000.5, 6200000.5, 31.5)
    p.dayOfYear = 123
    (p.hour, p.minute, p.second) = (9, 15, 30)
    encodeSps(p, sps21)

  block index_zero_then_good:
    # H00, a station with index 0, then two good stations.
    let text = lines([H00v21, station(0, 101), station(1, 102), station(1, 103)])
    let p = previewSps(newStringStream(text))
    doAssert p.headerLines == 1, $p.headerLines
    doAssert p.dataLines == 3 and p.warnedLines == 1 and p.unreadLines == 0
    for i in 1 .. 3:
      doAssert p.lines[i].kind == slPoint
    doAssert p.lines[1][pfIndex].value == 0 and not p.lines[1].reads
    doAssert "point index 0 is not 1-9" in p.lines[1][pfIndex].problem
    doAssert p.lines[2].reads and p.lines[3].reads
    doAssert parseSps(text).points.len == 3
    let kept = parseSps(text, "", SpsOptions(headerLines: p.headerLines))
    doAssert kept.points.len == 3

  block every_station_warns:
    let recs = @[station(0, 101), station(0, 102), station(0, 103)]
    let text = lines(@["", H00v21, "C a note"] & recs)
    let p = previewSps(text)
    doAssert p.headerLines == 3 and p.headerLines < p.lines.len, $p.headerLines
    doAssert p.dataLines == 3 and p.warnedLines == 3 and p.unreadLines == 0
    for i in 3 .. 5:
      doAssert p.lines[i].kind == slPoint and not p.lines[i].reads
    doAssert parseSps(text).points.len == 3

  block title_blanks_above_warned:
    let text =
      lines(["North block survey", "", "", H00v21, station(0, 101), station(1, 102)])
    let p = previewSps(text)
    doAssert p.headerLines == 4 and p.headerOthers == 1, $p.headerLines
    doAssert p.lines[4].kind == slPoint and not p.lines[4].reads
    doAssert p.dataLines == 2 and p.warnedLines == 1 and p.unreadLines == 1

  block no_data_in_preview:
    # No point or relation in the previewed lines: 0 header rows, not the
    # line count. There is no first data line, so none are above one.
    let head = lines(["North block", "", H00v21, "C only"])
    let p = previewSps(head, maxLines = 4)
    doAssert p.dataLines == 0 and p.warnedLines == 0 and p.headerLines == 0 and
      p.unreadLines == 1
    let cut = previewSps(lines([H00v21, "C comment", station(1, 101)]), maxLines = 2)
    doAssert cut.truncated and cut.dataLines == 0 and cut.headerLines == 0

  block forced_kind_and_columns:
    let cols = shiftedColumns()
    proc letterless(index: int, point: float64): string =
      var p = initSpsPoint(pkReceiver)
      (p.line, p.point, p.index) = (3000.0, point, index)
      p.code = "G1"
      p.staticCorrection = 3
      p.pointDepth = 1.5
      (p.easting, p.northing, p.elevation) = (400000.5, 6200000.5, 31.5)
      p.dayOfYear = 123
      (p.hour, p.minute, p.second) = (9, 15, 30)
      encodeSps(p, sps21).shifted

    let text = lines(["", letterless(0, 101), letterless(1, 102), letterless(1, 103)])
    let opts =
      SpsOptions(pointColumns: some(cols), readAs: sraReceivers, revision: sps21)
    let p = previewSps(text, opts)
    doAssert p.headerLines == 1, $p.headerLines
    doAssert p.lines[1].kind == slPoint and not p.lines[1].reads
    doAssert p.dataLines == 3 and p.warnedLines == 1 and p.unreadLines == 0
    let spec = specPointColumns(sps21)
    let picked = lines(["North block", H00v21, station(0, 101), station(1, 102)])
    let q = previewSps(picked, SpsOptions(pointColumns: some(spec), revision: sps21))
    doAssert q.headerLines == 2, $q.headerLines
    doAssert q.lines[2].kind == slPoint and q.dataLines == 2 and q.unreadLines == 1
    doAssert q.warnedLines == 1

  block relation_warning:
    var bad = rel(7, 201, 3000)
    bad[48] = '0'
    let text = lines([H00v21, bad, rel(8, 202, 3000)])
    let p = previewSps(text)
    doAssert p.headerLines == 1, $p.headerLines
    doAssert p.lines[1].kind == slRelation and not p.lines[1].reads
    doAssert p.dataLines == 2 and p.warnedLines == 1 and p.unreadLines == 0

  block title_taken_as_point:
    let text = lines(["Survey of the north block", H00v21, station(1, 101)])
    let p = previewSps(text)
    doAssert p.lines[0].kind == slPoint and p.headerLines == 2, $p.headerLines
    doAssert p.dataLines == 1 and p.warnedLines == 0 and p.unreadLines == 1

proc bad_ranges_raise() =
  var cols = specPointColumns(sps21)
  cols[pfEasting] = Columns(first: 48, last: 57)
  let text = lines([H00v21, pt(pkReceiver, 3000, 101, 400000.5, 6200000.5)])
  for stream in [false, true]:
    var msg = ""
    try:
      let opts = SpsOptions(pointColumns: some(cols))
      discard (
        if stream: previewSps(newStringStream(text), opts)
        else: previewSps(text, opts)
      )
    except ValueError as e:
      msg = e.msg
    doAssert "easting (columns 48-57) overlaps northing (columns 56-65)" in msg, msg
  let p = previewSps(text)
  doAssertRaises(ValueError):
    discard p.lines[0][pfEasting]
  doAssertRaises(ValueError):
    discard p.lines[1][rfRecord]

func same(a, b: float64): bool =
  (a.isNaN and b.isNaN) or a == b

func whole(v: int64): float64 =
  (if v == MissingInt: NaN else: float64(v))

proc agree(text: string, opts = SpsOptions()): int =
  ## Asserts that every line of `text` previews as `parseSps` reads it with
  ## `opts`: the same kind of record, the same value and text of each field,
  ## and each diagnostic of a field the problem of the field whose columns it
  ## names, on its line, and no other problem. The problems seen.
  let f = parseSps(text, "agree", opts)
  let p = previewSps(text, opts, maxLines = 10_000)
  doAssert not p.truncated and p.lines.len == f.order.len
  doAssert p.revision == f.revision and p.revisionDeclared == f.revisionDeclared
  doAssert p.layout == f.layout
  for l in p.lines:
    let e = f.order[l.number - 1]
    case l.kind
    of slPoint:
      doAssert e.kind == sePoint
      let r = f.points[e.at]
      doAssert l.recordType == ($r.kind)[0]
      let want = [
        pfLine: r.line,
        pfPoint: r.point,
        pfIndex: float64(r.index),
        pfCode: NaN,
        pfStatic: r.staticCorrection,
        pfDepth: r.pointDepth,
        pfDatum: r.seismicDatum,
        pfUphole: r.upholeTime,
        pfWater: r.waterDepth,
        pfEasting: r.easting,
        pfNorthing: r.northing,
        pfElevation: r.elevation,
        pfDay: (if r.dayOfYear == -1: NaN else: float64(r.dayOfYear)),
        pfTime:
          (if r.hour < 0: NaN
          else: float64(r.hour * 10000 + r.minute * 100 + r.second)),
      ]
      for field, v in want:
        doAssert same(l[field].value, v),
          $l.number & " " & $field & " " & $l[field].value
      doAssert l[pfLine].text == r.lineName and l[pfPoint].text == r.pointName
      doAssert l[pfCode].text == r.code
    of slRelation:
      doAssert e.kind == seRelation
      let r = f.relations[e.at]
      doAssert l.recordType == r.recordType
      let want = [
        rfTape: NaN,
        rfRecord: whole(r.fieldRecord),
        rfRecordIncrement: float64(r.recordIncrement),
        rfInstrument: NaN,
        rfSrcLine: r.srcLine,
        rfSrcPoint: r.srcPoint,
        rfSrcIndex: float64(r.srcIndex),
        rfFromChannel: whole(r.fromChannel),
        rfToChannel: whole(r.toChannel),
        rfChannelIncrement: float64(r.channelIncrement),
        rfRcvLine: r.rcvLine,
        rfFromReceiver: r.fromReceiver,
        rfToReceiver: r.toReceiver,
        rfRcvIndex: float64(r.rcvIndex),
      ]
      for field, v in want:
        doAssert same(l[field].value, v),
          $l.number & " " & $field & " " & $l[field].value
      doAssert l[rfTape].text == r.fieldTape and l[rfSrcLine].text == r.srcLineName
      doAssert l[rfFromReceiver].text == r.fromReceiverName
    of slHeader:
      doAssert e.kind == seHeader
    of slComment:
      doAssert e.kind == seComment
    of slHeaderLine, slOther:
      doAssert e.kind == seOther
  var problems = 0
  for d in f.log:
    if '.' in d.loc.field: # a field's
      var found = false
      for field in p.lines[d.loc.record].fields:
        if field.columns == Columns(first: d.loc.column, last: d.loc.lastColumn):
          doAssert d.msg in field.problem.split("; "), d.msg & " | " & field.problem
          found = true
      doAssert found, d.msg
      inc problems
    elif d.loc.field in ["recordId", "line"]: # a line's
      doAssert p.lines[d.loc.record].problem == d.msg
  var said = 0
  for l in p.lines:
    for field in l.fields:
      if field.problem.len > 0:
        said += field.problem.split("; ").len
  doAssert said == problems # no field problem the reader does not have
  problems

proc preview_agrees_with_reader() =
  # Records with bad fields of every kind; at most a few of each, so that
  # the read logs them all.
  let r = pt(pkReceiver, 3000, 101, 400000.5, 6200000.5)
  var badEasting = r
  badEasting[51] = 'x'
  var badTime = r
  badTime[76] = 'x'
  var lateTime = r
  lateTime[74 .. 75] = "25"
  var badIndex = r
  badIndex[23] = 'x'
  var badDay = r
  badDay[72] = '?'
  var noLine = r
  noLine[1 .. 10] = repeat(' ', 10)
  let noNorth = pt(pkReceiver, 3000, 102, 400000.5, NaN)
  var withTab = r
  withTab[49] = '\t'
  let points21 = lines(
    [
      H00v21,
      "C receivers",
      r,
      badEasting,
      badTime,
      lateTime,
      badIndex,
      badDay,
      noLine,
      noNorth,
      withTab,
      r[0 .. 59],
      "",
      "Qunknown",
      "EOF",
    ]
  )
  var named = pt(pkSource, 12, 7, 500000.0, 6000000.0, sps10)
  named[1 .. 4] = "L12A"
  var badSrc = pt(pkSource, 12, 8, 500000.0, 6000000.0, sps10)
  badSrc[50] = '#'
  let points10 =
    lines([pt(pkSource, 12, 7, 500000.0, 6000000.0, sps10), named, badSrc], "\r\n")
  let x = rel(7, 201, 3000)
  var noRecord = x
  noRecord[7 .. 14] = repeat(' ', 8)
  var backwards = x
  backwards[38 .. 47] = "  240    1"
  var zeroIncrement = x
  zeroIncrement[48] = '0'
  var badRcv = x
  badRcv[55] = 'z'
  let relations21 = lines([H00v21, x, noRecord, backwards, zeroIncrement, badRcv])
  let relations10 = lines([H00v10, rel(7, 201, 3000, sps10), rel(8, 202, 3000, sps10)])
  let titled = lines(["Survey of the north block", "", H00v21, r, badEasting])
  var seen = 0
  for text in [points21, points10, relations21, relations10, titled]:
    seen += agree(text)
    seen += agree(text, SpsOptions(headerLines: 3))
    seen += agree(text, SpsOptions(skipBinary: true, keepNames: true))
  doAssert agree(lines([H00v21, "R\0\0binary"]), SpsOptions(skipBinary: true)) == 0
  # Picked columns and a forced kind.
  let cols = shiftedColumns()
  var o = SpsOptions(
    pointColumns: some(cols), readAs: sraReceivers, revision: sps21, headerLines: 1
  )
  let moved = lines(
    [
      "Receivers of line 3000", r.shifted, badEasting.shifted, noNorth.shifted,
      badTime.shifted,
    ]
  )
  seen += agree(moved, o)
  o.headerLines = 0
  seen += agree(moved, o) # the title read as a receiver that does not read
  seen += agree(moved) # by the letter at the specification's columns: nothing fits
  var rc = specRelationColumns(sps21)
  for c in rc.mitems:
    c.first -= 1
    c.last -= 1
  seen +=
    agree(
      lines([x[1 .. ^1], backwards[1 .. ^1], "EOF"]),
      SpsOptions(relationColumns: some(rc), readAs: sraRelation, revision: sps21),
    )
  doAssert seen > 40 # the corpus has problems to compare

proc station(kind: char, i, index: int, rev: SpsRevision): string =
  ## Station `i` (0-2) of a kind: R or S with coordinates, X with channels;
  ## `index` 0 gives it a field warning (X: a source index 0 and channels
  ## 999..240, no run).
  if kind == 'X':
    var r = initSpsRelation()
    r.fieldTape = "TAPE1"
    (r.fieldRecord, r.srcIndex) = (7'i64 + i, index)
    (r.srcLine, r.srcPoint) = (1000.0, 201.0 + float64(i))
    r.fromChannel = if index == 0: 999 else: 1
    r.toChannel = 240
    (r.rcvLine, r.fromReceiver, r.toReceiver) = (3000.0, 100.0, 339.0)
    encodeSps(r, rev)
  else:
    var p = initSpsPoint(if kind == 'R': pkReceiver else: pkSource)
    (p.line, p.point, p.index) = (3000.0, 101.0 + float64(i), index)
    p.code = "G1"
    (p.easting, p.northing, p.elevation) = (400000.5 + 10 * float64(i), 6200000.5, 31.5)
    p.dayOfYear = 123
    (p.hour, p.minute, p.second) = (9, 15, 30)
    encodeSps(p, rev)

proc movedLeft(c: var (SpsPointColumns or SpsRelationColumns)) =
  ## Every field one column to the left: the columns of a file without the
  ## record letter.
  for r in c.mitems:
    if r.first > 0:
      r.first -= 1
      r.last -= 1

proc kept(f: SpsFile, kind: char, rev: SpsRevision): bool =
  ## `f` holds the three stations `station` writes, each with its
  ## coordinates or channels, and nothing else.
  if kind == 'X':
    result = f.points.len == 0 and f.relations.len == 3
    for i, r in f.relations:
      result =
        result and r.fieldRecord == 7 + i and r.srcPoint == 201.0 + float64(i) and
        r.toChannel == 240 and r.rcvLine == 3000.0
  else:
    let k = if kind == 'R': pkReceiver else: pkSource
    result = f.relations.len == 0 and f.points.len == 3
    for i, p in f.points:
      result =
        result and p.kind == k and p.line == 3000.0 and p.point == 101.0 + float64(i) and
        p.easting == 400000.5 + 10 * float64(i) and p.northing == 6200000.5

proc header_rows_table() =
  # Every built input: a title (none, one with no record letter, ones that
  # start with R, S, X and O), H records (none, H00 and H01, a block with a
  # blank line), the kind by letter or forced on a letterless file, the
  # first or every station with a warning, both revisions, R, S and X.
  # parseSps given the proposed header rows keeps exactly the stations.
  const titles = [
    "", "Line 3000", "Receivers of line 3000", "Sources of line 4000",
    "X records of the north block", "Original survey, north block",
  ]
  var built = 0
  for rev in [sps10, sps21]:
    let h00 = if rev == sps10: H00v10 else: H00v21
    let h01 = "H01 Description of survey area  north"
    for title in titles:
      for hs in [newSeq[string](), @[h00, h01], @[h00, "", h01]]:
        for (kind, readAs) in [
          ('R', sraReceivers), ('S', sraSources), ('X', sraRelation)
        ]:
          for letterless in [false, true]:
            for warned in 0 .. 2: # none, the first, every station
              var recs = newSeq[string]()
              for i in 0 .. 2:
                let index = if warned == 2 or (warned == 1 and i == 0): 0 else: 1
                let s = station(kind, i, index, rev)
                recs.add(
                  if letterless:
                    s[1 .. ^1]
                  else:
                    s
                )
              var head = newSeq[string]()
              if title.len > 0:
                head.add title
              head.add hs
              let text = lines(head & recs)
              var opts = SpsOptions(revision: rev)
              if letterless:
                opts.readAs = readAs
                var pc = specPointColumns(rev)
                var rc = specRelationColumns(rev)
                pc.movedLeft
                rc.movedLeft
                (opts.pointColumns, opts.relationColumns) = (some(pc), some(rc))
              let p = previewSps(text, opts)
              let what =
                $rev & " " & kind & " letterless " & $letterless & " warned " & $warned &
                ": " & title & " / " & $hs.len & " H lines: header " & $p.headerLines &
                ", data " & $p.dataLines
              doAssert p.headerLines == head.len, what
              doAssert p.dataLines == 3, what
              opts.headerLines = p.headerLines
              doAssert parseSps(text, "", opts).kept(kind, rev), what
              inc built
  doAssert built == 2 * 6 * 3 * 3 * 2 * 3
  # No line is data: a CSV by letter and forced, a file whose easting and
  # northing are one column right of the ranges, a file with no coordinates.
  let csv = lines(
    [
      "kind,line,point,easting,northing", "R,3000,101,400000.5,6200000.5",
      "R,3000,102,400010.5,6200000.5",
    ]
  )
  for rev in [sps10, sps21]:
    for readAs in [sraLetter, sraReceivers]:
      let p = previewSps(csv, SpsOptions(revision: rev, readAs: readAs))
      doAssert p.dataLines == 0 and p.headerLines == 0, $p.dataLines
  var moved = newSeq[string]()
  var bare = @[H00v21]
  for i in 0 .. 2:
    let s = station('S', i, 1, sps21)
    moved.add s[0 .. 45] & " " & s[46 .. 64] & s[66 .. ^1]
    bare.add s[0 .. 45] & repeat(' ', 19) & s[65 .. ^1]
  let shiftedOut = previewSps(lines(@["Sources of line 4000", H00v21] & moved))
  doAssert shiftedOut.dataLines == 0 and shiftedOut.headerLines == 0
  doAssert shiftedOut.unreadLines == 4 # the title and the three sources
  let noCoordinates = previewSps(lines(bare))
  doAssert noCoordinates.dataLines == 0 and noCoordinates.unreadLines == 3

proc header_rows_known_misses() =
  # What the rule gets wrong, pinned with the answer it gives. A first
  # station whose coordinates are blank is proposed as a header row: the
  # read passes it over and counts it, and keeps the stations with them.
  var blank = station('R', 0, 1, sps21)
  blank = blank[0 .. 45] & repeat(' ', 19) & blank[65 .. ^1]
  let first =
    lines([H00v21, blank, station('R', 1, 1, sps21), station('R', 2, 1, sps21)])
  let p = previewSps(first)
  doAssert p.headerLines == 2 and p.dataLines == 2 and p.unreadLines == 1
  doAssert parseSps(first).points.len == 3
  doAssert parseSps(first, "", SpsOptions(headerLines: p.headerLines)).points.len == 2
  # Under a forced kind an H26 ruler whose easting and northing columns hold
  # a number is data, so the proposal stops above the digit ruler: it holds
  # numbers there in both revisions, letter column kept or not. Accepted,
  # the rulers below it are read as stations. The note has no coordinates.
  let rulers = [
    H00v10,
    "H01 Description of survey area  north",
    "H26 " & "5678901234".repeat(7) & "567890",
    "H26          1         2         3         4         5         6         7",
    "H26 a note on the receivers",
  ]
  for (rev, moved, want) in [(sps10, true, 2), (sps21, true, 2), (sps21, false, 2)]:
    var pc = specPointColumns(rev)
    if moved:
      pc.movedLeft
    var recs = @rulers
    for i in 0 .. 2:
      let s = station('R', i, 1, rev)
      recs.add(
        if moved:
          s[1 .. ^1]
        else:
          " " & s[1 .. ^1]
      )
    let text = lines(recs)
    var opts = SpsOptions(revision: rev, readAs: sraReceivers, pointColumns: some(pc))
    let q = previewSps(text, opts)
    doAssert q.headerLines == want, $rev & ": " & $q.headerLines
    opts.headerLines = q.headerLines
    doAssert parseSps(text, "", opts).points.len == 3 + rulers.len - want
  # While the ranges fit no line (header_rows_table: shiftedOut) none is
  # proposed: the box moves when the ranges come right.
  # A header longer than `maxLines`: the preview holds no data line and is
  # truncated, so a window previews further before it refuses.
  var long = @[H00v21]
  for i in 0 ..< 220:
    long.add "H26 survey notes, line " & $i
  for i in 0 .. 2:
    long.add station('R', i, 1, sps21)
  let head = lines(long)
  let cut = previewSps(head)
  doAssert cut.truncated and cut.dataLines == 0 and cut.headerLines == 0
  let further = previewSps(head, maxLines = 400)
  doAssert not further.truncated and further.dataLines == 3 and
    further.headerLines == 221

proc point_coordinates_are_data() =
  # A point line is data when easting and northing hold values, whatever the
  # line and point names hold. H00, then an R or S record with L in the name
  # (column 2 for the line) or a blank name, coordinates 400000.5 and
  # 6200000.5, then a good station: one header row, and parseSps with it
  # keeps both stations, the first with its name's warning.
  proc hurt(rec: string, rev: SpsRevision, field: SpsPointField, letter: bool): string =
    let cols = specPointColumns(rev)[field]
    result = rec
    for i in cols.first - 1 .. min(cols.last - 1, result.high):
      result[i] = ' '
    if letter:
      result[cols.first - 1] = 'L'

  for kind in [pkReceiver, pkSource]:
    let id = if kind == pkReceiver: 'R' else: 'S'
    for rev in [sps10, sps21]:
      let h00 = if rev == sps10: H00v10 else: H00v21
      let good = pt(kind, 3000, 102, 400010.0, 6200000.5, rev)
      let base = pt(kind, 3000, 101, 400000.5, 6200000.5, rev)
      for field in [pfLine, pfPoint]:
        for letter in [true, false]:
          let text = lines([h00, hurt(base, rev, field, letter), good])
          let p = previewSps(text)
          let what = $id & " " & $rev & " " & $field & " letter " & $letter
          doAssert p.headerLines == 1, what & ": header " & $p.headerLines
          doAssert p.dataLines == 2 and p.unreadLines == 0,
            what & ": data " & $p.dataLines & " unread " & $p.unreadLines
          let nameWarns = not (rev == sps10 and letter)
          doAssert p.warnedLines == (if nameWarns: 1 else: 0),
            what & ": warned " & $p.warnedLines
          let l = p.lines[1]
          doAssert l[pfEasting].value == 400000.5 and l[pfNorthing].value == 6200000.5,
            what
          let want =
            if letter:
              "not a number: 'L'"
            elif field == pfLine:
              "no line"
            else:
              "no point"
          if nameWarns:
            doAssert want in l[field].problem, what & ": " & l[field].problem
          let f = parseSps(text, "", SpsOptions(headerLines: p.headerLines))
          doAssert f.points.len == 2, what & ": points " & $f.points.len
          doAssert f.points[0].kind == kind and f.points[0].easting == 400000.5 and
            f.points[0].northing == 6200000.5, what
          doAssert f.points[1].easting == 400010.0 and f.points[1].northing == 6200000.5,
            what
          if nameWarns:
            var said = false
            let named = $id & "." & $field
            for d in f.log:
              if d.severity == sevWarning and want in d.msg and d.loc.field == named:
                said = true
            doAssert said, what & ": " & $f.log

proc main*() =
  line_verdicts()
  points_and_relations()
  header_rows_detected()
  picked_columns_and_kind()
  short_lines_tabs_crlf()
  bad_fields_said()
  lines_bounded()
  not_survey_text()
  bad_ranges_raise()
  warned_station_is_data()
  preview_agrees_with_reader()
  header_rows_table()
  header_rows_known_misses()
  point_coordinates_are_data()

when isMainModule:
  main()
