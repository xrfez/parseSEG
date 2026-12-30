## Runs the operations in docs/support.md on generated files.
## Seen failing with a changed expected sample, a missing test link, a missing revision
## and a support cell overstating what the test did.

import std/[assertions, math, options, os, strutils, times]
import parseSEG
import parseSEG/io/[memsink, memsource]
import parseSEG/private/segyrev
import ./utils/[earlysegd, muxfixture, testutils]

type
  Format = enum
    y0 = "SEG-Y Rev 0"
    y1 = "SEG-Y Rev 1"
    y20 = "SEG-Y Rev 2.0"
    y21 = "SEG-Y Rev 2.1"
    d0 = "SEG-D Rev 0"
    d1 = "SEG-D Rev 1"
    d20 = "SEG-D Rev 2.0"
    d21 = "SEG-D Rev 2.1"
    d30 = "SEG-D Rev 3.0"
    d31 = "SEG-D Rev 3.1"
    mux = "Multiplexed SEG-D"
    seg2 = "SEG-2"

  Outcome = enum
    yes = "yes"
    no = "no"
    notYet = "not yet"

  Rows = array[2, EarlySegdTrace]

const
  YRevs = [
    SegyRevision(major: 0),
    SegyRevision(major: 1),
    SegyRevision(major: 2),
    SegyRevision(major: 2, minor: 1),
  ]
  DRevs = [
    SegdRevision(major: 0),
    SegdRevision(major: 1),
    SegdRevision(major: 2),
    SegdRevision(major: 2, minor: 1),
    SegdRevision(major: 3),
    SegdRevision(major: 3, minor: 1),
  ]
  ReceiverX = 501_000.0
  SurveyX = 502_000.0
  Northing = 6_000_000.0
  SampleInterval = 2000
  SegyField = "trace.fieldRecord"
  SegdField = "trace.traceNumber"
  Seg2Field = "trace.SAMPLE_INTERVAL"

func samplesFor(fmt: Format): Rows =
  for i, row in result.mpairs:
    for j, sample in row.mpairs:
      sample =
        if fmt == mux:
          float32(valueOf(48, 0, 0, i, j))
        else:
          float32(j - 20 + i * 40) * 0.5

func keysFor(i: int): TraceKeys =
  result = initTraceKeys()
  (result.record, result.channel, result.intervalUs) = (7.0, float64(i + 1), 2000.0)
  (result.srcLine, result.srcPoint, result.srcIndex) = (1.0, 101.0, 1'i16)
  (result.rcvLine, result.rcvPoint, result.rcvIndex) = (7.0, float64(201 + i), 1'i16)
  (result.srcX, result.srcY) = (500_000.0, Northing)
  (result.rcvX, result.rcvY) = (ReceiverX + float64(i), Northing)
  result.status = tsLive

func kindFor(fmt: Format): SeismicKind =
  case fmt
  of y0 .. y21: skSegy
  of d0 .. mux: skSegd
  of seg2: skSeg2

func yOptions(fmt: Format): SegyOutputOptions =
  SegyOutputOptions(revision: YRevs[ord(fmt)], stationHeader: fmt in {y20, y21})

func dOptions(fmt: Format): SegdOutputOptions =
  SegdOutputOptions(
    revision: DRevs[ord(fmt) - ord(d0)],
    sampleIntervalUs: SampleInterval,
    numSamples: EarlySegdTrace.len,
    time: 1_709_273_228.0,
  )

proc feed(w: var SeismicWriter, rows: Rows) =
  for i, row in rows:
    w.writeTrace(keysFor(i), row)

template refuses(reason: string, body: untyped) =
  var refused = false
  try:
    body
  except ValueError as error:
    doAssert reason in error.msg, error.msg
    refused = true
  doAssert refused, "expected ValueError mentioning " & reason

proc checkValues(data: Tensor[float32], rows: Rows, context: string) =
  doAssert data.shape == [rows.len, rows[0].len],
    context & " sample shape " & $data.shape
  for i, row in rows:
    for j, sample in row:
      doAssert data[int(i), int(j)] == sample,
        context & " sample " & $(i, j) & " expected " & $sample & " got " &
          $data[int(i), int(j)]

proc checkSamples(f: SeismicFile, rows: Rows, context: string) =
  doAssert not f.log.hasErrors, context & " " & $f.log
  doAssert f.len == rows.len, context & " trace count " & $f.len
  for i, row in rows:
    doAssert int(f.traceEntry(i).numSamples) == row.len, context & " sample count"
  checkValues(f.readTraces(0 ..< f.len), rows, context)

proc segdRevisionOutcome(fmt: Format, revision: SegdRevision): Outcome =
  if fmt == d1 and revision == SegdRevision(minor: 1):
    # The Rev 1 word 00 01 is currently reported as the later two-byte layout.
    result = notYet
  else:
    doAssert revision == DRevs[ord(fmt) - ord(d0)], $fmt & " reported as " & $revision
    result = yes

proc checkRevision(f: SeismicFile, fmt: Format): Outcome =
  doAssert f.kind == fmt.kindFor, $fmt & " opened as " & $f.kind
  result = yes
  case fmt
  of y0 .. y21:
    doAssert f.index.segy.revision == YRevs[ord(fmt)], $fmt
  of d0 .. d31:
    result = segdRevisionOutcome(fmt, f.index.segdRecords[0].revision)
  of mux:
    doAssert f.demuxPath.len > 0 and f.index.segdRecords[0].revision == DRevs[0], $fmt
  of seg2:
    doAssert f.fileField("file.revision") == toFieldValue(1), $fmt

proc checkDisk(path: string, fmt: Format, rows: Rows) =
  var f = openSeismic(path)
  defer:
    f.close()
  f.checkSamples(rows, path)
  discard f.checkRevision(fmt)

proc writeSeg2(path: string, rows: Rows) =
  var f = initSeg2File()
  f.traceCount = uint16(rows.len)
  f.strings = @[
    Seg2String(key: "UNITS", value: "METERS"),
    Seg2String(key: "ACQUISITION_DATE", value: "29/FEB/2024"),
    Seg2String(key: "ACQUISITION_TIME", value: "10:20:30"),
  ]
  var w = openSeg2Writer(path, f)
  for i, row in rows:
    let t = Seg2Trace(
      numSamples: uint32(row.len),
      formatCode: uint8(ord(s2Float32)),
      strings: @[
        Seg2String(key: "SAMPLE_INTERVAL", value: "0.002"),
        Seg2String(key: "SHOT_SEQUENCE_NUMBER", value: "7"),
        Seg2String(key: "CHANNEL_NUMBER", value: $(i + 1)),
        Seg2String(key: "LINE_ID", value: "7"),
        Seg2String(key: "SOURCE_STATION_NUMBER", value: "101"),
        Seg2String(key: "RECEIVER_STATION_NUMBER", value: $(201 + i)),
        Seg2String(key: "SOURCE_LOCATION", value: "500000 6000000 10"),
        Seg2String(key: "RECEIVER_LOCATION", value: $(501_000 + i) & " 6000000 12"),
      ],
    )
    var bytes = newSeq[byte](dataBytes(s2Float32, row.len))
    encodeSamples(s2Float32, row, bytes, f.order)
    w.writeTrace(t, bytes)
  w.close()
  doAssert not w.log.hasErrors, $w.log

proc fromArrays(fmt: Format, path: string, rows: Rows): Outcome =
  case fmt
  of y0 .. y21:
    var w = openSeismicWriter(path, yOptions(fmt))
    w.feed(rows)
    let log = w.close()
    doAssert not log.hasErrors, $log
    result = yes
  of d30, d31:
    var w = openSeismicWriter(path, dOptions(fmt))
    w.feed(rows)
    let log = w.close()
    doAssert not log.hasErrors, $log
    result = yes
  of d0 .. d21, mux:
    let opts = dOptions(if fmt == mux: d0 else: fmt)
    refuses("cannot be written from keys"):
      discard openSeismicWriter(path, opts)
    doAssert not fileExists(path), path
    result = no
  of seg2:
    writeSeg2(path, rows)
    result = yes

proc fromTemplate(fmt: Format, f: SeismicFile, path: string, rows: Rows): Outcome =
  if fmt == mux:
    refuses("multiplexed SEG-D"):
      discard openSeismicWriter(path, like = f)
    doAssert not fileExists(path), path
    result = no
  else:
    var w = openSeismicWriter(path, like = f)
    for i, row in rows:
      w.writeTrace(f, i, row)
    let log = w.close()
    doAssert not log.hasErrors, path & " " & $log
    checkDisk(path, fmt, rows)
    result = yes

proc checkHeaders(f: SeismicFile, fmt: Format) =
  for i in 0 ..< f.len:
    let k = f.traceKeys(i)
    doAssert k.channel == float64(i + 1) and k.intervalUs == SampleInterval,
      $fmt & " " & $k
    case fmt
    of y0 .. y21:
      doAssert f.traceField(i, SegyField) == toFieldValue(7), $fmt
      doAssert k.srcX == 500_000 and k.rcvX == ReceiverX + float64(i) and
        k.rcvY == Northing, $fmt & " " & $k
      if fmt in {y20, y21}:
        doAssert k.srcLine == 1 and k.srcPoint == 101 and k.rcvLine == 7 and
          k.rcvPoint == float64(201 + i), $fmt & " " & $k
    of d0 .. mux:
      let record = if fmt == mux: 12 else: 7
      doAssert f.recordField(0, "gh1.fileNumber") == toFieldValue(record), $fmt
      doAssert f.traceField(i, SegdField) == toFieldValue(i + 1), $fmt
      doAssert k.record == float64(record), $fmt & " " & $k
      if fmt in {d0, mux}:
        doAssert k.rcvPoint.isNaN and k.rcvX.isNaN, $fmt & " " & $k
      else:
        doAssert k.rcvLine == 7 and k.rcvPoint == float64(201 + i), $fmt & " " & $k
        if fmt >= d30:
          doAssert k.rcvX == ReceiverX + float64(i) and k.rcvY == Northing,
            $fmt & " " & $k
        else:
          doAssert k.rcvX.isNaN, $fmt & " " & $k
    of seg2:
      doAssert f.traceField(i, Seg2Field) == toFieldValue("0.002"), $fmt
      doAssert k.rcvLine == 7 and k.rcvPoint == float64(201 + i) and
        k.rcvX == ReceiverX + float64(i) and k.rcvY == Northing, $fmt & " " & $k

proc editAndUndo(fmt: Format, path: string): Outcome =
  let original = readFile(path)
  if fmt == mux:
    refuses("multiplexed SEG-D"):
      discard openEditor(path)
    result = no
  else:
    var ed = openEditor(path)
    let journal = ed.journalPath
    if fmt == seg2:
      doAssert not ed.setTraceField(0, Seg2Field, toFieldValue("0.004"))
      doAssert ed.log.hasErrors and "variable length" in $ed.log, $ed.log
      ed.close()
      result = no
    else:
      let field = if fmt.kindFor == skSegy: SegyField else: SegdField
      let changed = toFieldValue(17)
      doAssert ed.setTraceField(0, field, changed), $fmt & " " & $ed.log
      doAssert ed.currentTraceField(0, field) == changed, $fmt
      ed.close()
      doAssert readFile(path) != original, $fmt & " edit did not change bytes"
      var f = openSeismic(path)
      doAssert f.traceField(0, field) == changed, $fmt
      f.close()
      let log = rollbackJournal(path, journal)
      doAssert not log.hasErrors, $fmt & " " & $log
      result = yes
  doAssert readFile(path) == original, $fmt & " edit/undo did not preserve bytes"

proc convertTo(
    fmt: Format, src, dst: string, rows: Rows, opts: ConvertOptions
): Outcome =
  let log = convertFile(src, dst, opts)
  if fmt.kindFor == skSegy and opts.target == skSegd:
    doAssert log.isFatal and "SEG-Y" in $log and not fileExists(dst), $log
    result = no
  else:
    doAssert not log.hasErrors, $fmt & " -> " & dst & " " & $log
    var f = openSeismic(dst)
    defer:
      f.close()
    doAssert f.kind == opts.target, dst
    case opts.target
    of skSegy:
      doAssert f.index.segy.revision == opts.revision, dst
    of skSegd:
      doAssert f.index.segdRecords[0].revision == opts.segd.revision, dst
    of skSeg2:
      doAssert f.fileField("file.revision") == toFieldValue(1), dst
    of skUnknown:
      doAssert false, dst
    f.checkSamples(rows, dst)
    result = yes

proc makeSurvey(f: SeismicFile, revision: SpsRevision): SpsFile =
  result = SpsFile(
    revision: revision,
    headers: @[
      SpsHeader(
        code: "00",
        description: "SPS format version number",
        data: (if revision == sps21: "SPS 2.1;" else: "SPS001;"),
      )
    ],
  )
  for i in 0 ..< f.len:
    let k = f.traceKeys(i)
    var s = initSpsPoint()
    var r = initSpsPoint(pkReceiver)
    (s.line, s.point) = (
      (if k.srcLine.isNaN: 1.0 else: k.srcLine),
      (if k.srcPoint.isNaN: 101.0 else: k.srcPoint),
    )
    (r.line, r.point) = (
      (if k.rcvLine.isNaN: 7.0 else: k.rcvLine),
      (if k.rcvPoint.isNaN: float64(201 + i) else: k.rcvPoint),
    )
    if k.srcIndex > 0:
      s.index = int(k.srcIndex)
    if k.rcvIndex > 0:
      r.index = int(k.rcvIndex)
    (s.easting, s.northing, s.elevation) = (500_000.0, Northing, 10.0)
    (r.easting, r.northing, r.elevation) = (SurveyX + float64(i), Northing, 12.0)
    if i == 0:
      result.points.add s
    result.points.add r
    var rel = initSpsRelation()
    (rel.fieldRecord, rel.fromChannel, rel.toChannel) =
      (int64(k.record), int64(k.channel), int64(k.channel))
    (rel.srcLine, rel.srcPoint, rel.srcIndex) = (s.line, s.point, s.index)
    (rel.rcvLine, rel.fromReceiver, rel.toReceiver, rel.rcvIndex) =
      (r.line, r.point, r.point, r.index)
    result.relations.add rel

proc checkSurvey(f: var SeismicFile, survey: SpsFile, context: string) =
  var g = initSurveyGeometry()
  g.addSps(survey)
  doAssert not g.log.hasErrors, $g.log
  doAssert f.applySurvey(g, overwrite = true) == f.len, context & " survey join"
  for i in 0 ..< f.len:
    let k = f.traceKeys(i)
    doAssert k.rcvLine == survey.relations[i].rcvLine and
      k.rcvPoint == survey.relations[i].fromReceiver and k.rcvX == SurveyX + float64(i) and
      k.rcvY == Northing, context & " " & $k

proc writeBack(fmt: Format, path: string, f: var SeismicFile, rows: Rows): Outcome =
  let original = readFile(path)
  if fmt == seg2:
    refuses("SEG-2"):
      discard f.geometryChanges()
    let copied = path & ".geometry"
    let log = copyWithGeometry(path, copied, initSurveyGeometry()).log
    doAssert log.isFatal and "SEG-2" in $log and not fileExists(copied), $log
    # The SEG-2 template writer can persist joined keys into a separate file.
    var w = openSeismicWriter(copied, like = f)
    for i, row in rows:
      w.writeTrace(f, i, row, f.traceKeys(i))
    let written = w.close()
    doAssert not written.hasErrors, $written
    var back = openSeismic(copied, keys = true)
    back.checkSamples(rows, copied)
    doAssert back.traceKeys(0).rcvX == SurveyX, $back.traceKeys(0)
    back.close()
    result = no
  elif fmt == mux:
    # Both editor entry points must refuse the original multiplexed file.
    var attempt =
      openSeismic(path, keys = true, opts = OpenOptions(demuxDir: path.parentDir))
    refuses("multiplexed SEG-D"):
      discard openEditor(move attempt)
    result = no
  else:
    var ed = openEditor(move f, path & ".geometry.nif")
    let journal = ed.journalPath
    var ix = ed.file.index
    if fmt in {d1 .. d21}:
      # The survey join keeps existing station numbers. Request a station edit explicitly
      # so write-back must change the one kind of geometry these headers can store.
      for k in ix.keys.mitems:
        k.rcvPoint += 10
    let changes = ed.writeGeometry(ix)
    ed.close()
    doAssert not ed.log.hasErrors, $fmt & " " & $ed.log
    if fmt == d0:
      doAssert changes.traces == 0 and changes.unwritable > 0, $fmt & " " & $changes
      doAssert "no Trace Header Extension #1" in $ed.log, $fmt & " " & $ed.log
      result = no
    else:
      doAssert changes.traces == rows.len, $fmt & " " & $changes
      var back = openSeismic(path, keys = true)
      back.checkSamples(rows, path)
      for i in 0 ..< back.len:
        let k = back.traceKeys(i)
        if fmt in {d1 .. d21}:
          doAssert k.rcvPoint == float64(211 + i) and k.rcvX.isNaN, $fmt & " " & $k
        else:
          doAssert k.rcvX == SurveyX + float64(i) and k.rcvY == Northing,
            $fmt & " " & $k
      back.close()
      let log = rollbackJournal(path, journal)
      doAssert not log.hasErrors, $fmt & " " & $log
      result = yes
  doAssert readFile(path) == original, $fmt & " geometry changed the original bytes"

proc onTape(fmt: Format, path, image: string, rows: Rows, spec: MuxSpec): Outcome =
  let sink = openTapeImageSink(image)
  defer:
    sink.close()
  case fmt
  of seg2:
    for log in [copySegy(path, sink), copySegd(path, sink)]:
      doAssert log.isFatal, $log
    sink.close()
    let src = openTapeImageSource(image)
    defer:
      src.close()
    var blockBytes: seq[byte] = @[]
    doAssert src.readRecord(blockBytes) in {rkTapeMark, rkEndOfData}
    result = no
  of mux:
    let refused = copySegd(path, sink)
    doAssert refused.isFatal and "multiplexed" in $refused, $refused
    var head = spec.headerBlock
    head[24] = 2 # Four scans per tape block (S/BX = 1).
    head[23] = head[23] or 1
    sink.writeRecord(head)
    var tapeBlock: seq[byte] = @[]
    for j in 0 ..< rows[0].len:
      tapeBlock.add spec.scanBytes(0, j, j)
      if (j + 1) mod 4 == 0:
        sink.writeRecord(tapeBlock)
        tapeBlock.setLen(0)
    sink.writeTapeMark()
    sink.close()
    let src = openTapeImageSource(image)
    defer:
      src.close()
    let d = readSegd(src)
    doAssert not d.log.hasErrors and d.records.len == 1, $d.log
    doAssert d.records[0].record.multiplexed and d.records[0].traces.len == rows.len
    doAssert d.records[0].record.revision == DRevs[0], $fmt
    checkValues(d.records[0].samples, rows, $fmt & " tape")
    result = yes
  of y0 .. y21, d0 .. d31:
    let copy =
      if fmt.kindFor == skSegy:
        copySegy(path, sink)
      else:
        copySegd(path, sink)
    doAssert not copy.hasErrors, $fmt & " " & $copy
    if fmt.kindFor == skSegy:
      sink.writeTapeMark()
    sink.close()
    let src = openTapeImageSource(image)
    defer:
      src.close()
    var bytes, data: seq[byte] = @[]
    var marks = 0
    var ended = false
    while not ended:
      case src.readRecord(data)
      of rkData:
        bytes.add data
      of rkTapeMark:
        inc marks
      of rkEndOfData:
        ended = true
    doAssert marks >= 1 and bytes == readBytes(path), $fmt & " tape blocks"
    let stream = openTapeImageSource(image)
    defer:
      stream.close()
    if fmt.kindFor == skSegy:
      let d = readSegy(stream)
      doAssert not d.log.hasErrors and d.file.revision == YRevs[ord(fmt)], $d.log
      checkValues(d.samples, rows, $fmt & " tape")
    else:
      let d = readSegd(stream)
      doAssert not d.log.hasErrors and d.records.len == 1, $d.log
      discard segdRevisionOutcome(fmt, d.records[0].record.revision)
      checkValues(d.records[0].samples, rows, $fmt & " tape")
    result = yes

proc fromMemory(
    fmt: Format, path: string, f: SeismicFile, rows: Rows
): tuple[read, write: Outcome] =
  if fmt == mux:
    refuses("multiplexed SEG-D"):
      discard openSeismicBytes(readBytes(path), $fmt)
    refuses("multiplexed SEG-D"):
      discard openSeismicWriterBytes(like = f)
    result = (no, no)
  else:
    var m = openSeismicBytes(readBytes(path), $fmt, keys = true)
    defer:
      m.close()
    doAssert m.inMemory, $fmt
    m.checkSamples(rows, $fmt & " from memory")
    discard m.checkRevision(fmt)
    m.checkHeaders(fmt)
    result.read = yes
    if fmt == seg2:
      refuses("cannot be written to memory"):
        discard openSeismicWriterBytes(like = m)
      result.write = no
    else:
      var w = openSeismicWriterBytes(like = m)
      for i, row in rows:
        w.writeTrace(m, i, row)
      var back = openSeismicBytes(w.finishBytes(), $fmt & " written to memory")
      defer:
        back.close()
      back.checkSamples(rows, $fmt & " written to memory")
      discard back.checkRevision(fmt)
      case fmt
      of y0 .. y21, d30, d31:
        var fresh =
          if fmt.kindFor == skSegy:
            openSeismicWriterBytes(yOptions(fmt))
          else:
            openSeismicWriterBytes(dOptions(fmt))
        fresh.feed(rows)
        doAssert fresh.finishBytes() == readBytes(path), $fmt & " arrays to memory"
      of d0 .. d21:
        refuses("cannot be written from keys"):
          discard openSeismicWriterBytes(dOptions(fmt))
      else:
        discard
      result.write = yes

func cell(outcome: Outcome, note = ""): string =
  if note.len == 0:
    $outcome
  else:
    $outcome & " (" & note & ")"

func tableRow(cells: openArray[string]): string =
  "| " & cells.join(" | ") & " |"

proc seismicRow(tmp: string, fmt: Format): string =
  let path = tmp / "input"
  let rows = samplesFor(fmt)
  let arrays = fromArrays(fmt, path, rows)
  let spec = oneSet(48, channels = rows.len, scans = rows[0].len)
  case fmt
  of d0, d1:
    writeBytes(path, earlySegd(uint8(ord(fmt) - ord(d0)), rows))
  of d20, d21:
    let log = convertFile(
      tmp.parentDir / "rev3-fixture",
      path,
      ConvertOptions(
        target: skSegd, segd: SegdConvertOptions(revision: dOptions(fmt).revision)
      ),
    )
    doAssert not log.hasErrors, $fmt & " fixture " & $log
  of mux:
    writeBytes(path, spec.muxRecord)
  else:
    discard
  var f = openSeismic(path, keys = true, opts = OpenOptions(demuxDir: tmp))
  defer:
    f.close()
  f.checkSamples(rows, $fmt & " disk")
  let revision = f.checkRevision(fmt)
  f.checkHeaders(fmt)
  # Swap the sample rows so a template writer that copies source samples cannot pass.
  let likeFile = fromTemplate(fmt, f, tmp / "like", [rows[1], rows[0]])
  let memory = fromMemory(fmt, path, f, rows)
  let tape = onTape(fmt, path, tmp / "image.tap", rows, spec)
  for rev in YRevs:
    discard
      convertTo(fmt, path, tmp / ("to-y-" & $rev), rows, ConvertOptions(revision: rev))
  var toD = yes
  for rev in DRevs.toOpenArray(2, 5):
    let outcome = convertTo(
      fmt,
      path,
      tmp / ("to-d-" & $rev),
      rows,
      ConvertOptions(target: skSegd, segd: SegdConvertOptions(revision: rev)),
    )
    doAssert rev == DRevs[2] or toD == outcome,
      "SEG-D target revisions disagree for " & $fmt
    toD = outcome
  discard convertTo(fmt, path, tmp / "to-2", rows, ConvertOptions(target: skSeg2))

  let surveyPath = tmp / "survey.sps"
  let surveyLog = writeSps(makeSurvey(f, sps21), surveyPath)
  doAssert not surveyLog.hasErrors, $fmt & " " & $surveyLog
  let survey = readSps(surveyPath)
  doAssert not survey.log.hasErrors, $survey.log
  f.checkSurvey(survey, $fmt)
  let geometry = writeBack(fmt, path, f, rows)
  f.close()
  let edit = editAndUndo(fmt, path)
  result = tableRow(
    [
      $fmt,
      revision.cell(if fmt == d1 and revision == notYet: "E" else: ""),
      likeFile.cell(
        if fmt == mux:
          "B"
        elif fmt in {d0 .. d31}:
          "A"
        else:
          ""
      ),
      arrays.cell(if fmt == seg2: "C" else: ""),
      edit.cell(if fmt == mux: "B" else: ""),
      toD.cell(),
      geometry.cell(
        case fmt
        of y0 .. y21, d1 .. d31: "D"
        of d0: ""
        of mux: "B"
        of seg2: "C"
      ),
      tape.cell(
        if fmt == mux:
          "B"
        elif fmt != seg2:
          "F"
        else:
          ""
      ),
      cell(memory.read) & " / " & cell(memory.write),
    ]
  )

proc checkSurveyRecords(got, want: SpsFile, context: string) =
  doAssert not got.log.hasErrors, context & " " & $got.log
  doAssert got.points.len == want.points.len and got.relations.len == want.relations.len,
    context
  for i, p in want.points:
    let q = got.points[i]
    doAssert (q.kind, q.line, q.point, q.index) == (p.kind, p.line, p.point, p.index),
      context & " station " & $i
    doAssert (q.easting, q.northing, q.elevation) == (
      p.easting, p.northing, p.elevation
    ), context & " coordinates " & $i
  for i, r in want.relations:
    let q = got.relations[i]
    doAssert (q.fieldRecord, q.fromChannel, q.toChannel) ==
      (r.fieldRecord, r.fromChannel, r.toChannel),
      context & " record and channels " & $i
    doAssert (q.srcLine, q.srcPoint, q.srcIndex) == (r.srcLine, r.srcPoint, r.srcIndex),
      context & " source " & $i
    doAssert (q.rcvLine, q.fromReceiver, q.toReceiver, q.rcvIndex) ==
      (r.rcvLine, r.fromReceiver, r.toReceiver, r.rcvIndex),
      context & " receivers " & $i

proc surveyRow(tmp, path: string, revision: SpsRevision): string =
  var f = openSeismic(path, keys = true)
  defer:
    f.close()
  let label = if revision == sps10: "SPS 1993" else: "SPS 2.1"
  let name = tmp / label & ".sps"
  let otherRevision = if revision == sps10: sps21 else: sps10
  let expected = makeSurvey(f, revision)
  let log = writeSps(expected, name)
  doAssert not log.hasErrors, $log
  let survey = readSps(name)
  doAssert survey.revision == revision, label
  checkSurveyRecords(survey, expected, label & " disk")
  let same = tmp / (label & "-copy.sps")
  let copy = writeSps(survey, same)
  doAssert not copy.hasErrors and readFile(same) == readFile(name), $copy
  let mem = spsText(survey)
  doAssert not mem.log.hasErrors and mem.text == readFile(name), $mem.log
  let inMemory = parseSps(mem.text)
  doAssert inMemory.revision == revision, label
  checkSurveyRecords(inMemory, expected, label & " memory")
  let converted = spsText(inMemory, SpsWriteOptions(revision: otherRevision))
  doAssert not converted.log.hasErrors, $converted.log
  let back = parseSps(converted.text)
  doAssert back.revision == otherRevision, label
  checkSurveyRecords(back, expected, label & " conversion")
  f.checkSurvey(back, label)
  tableRow([label, "yes (G)"])

proc p1Row(tmp, path: string): string =
  var p = initP1Record()
  (p.lineName, p.point, p.easting, p.northing) = ("1", 101.0, SurveyX, Northing)
  (p.latitude, p.longitude) = (17.9, 110.7)
  var points = @[p]
  for i in 0 ..< 2:
    p.lineName = "7"
    p.point = float64(201 + i)
    p.easting = SurveyX + float64(i)
    points.add p
  let name = tmp / "survey.p1"
  let log = writeP1(P1File(files: @[PLogicalFile(format: pfP1, records: points)]), name)
  doAssert not log.hasErrors, $log
  let survey = readP1(name)
  doAssert not survey.log.hasErrors and survey.files.len == 1, $survey.log
  doAssert survey.files[0].format == pfP1 and survey.files[0].records.len == points.len,
    $survey.log
  let same = tmp / "p1-copy.p1"
  let copy = writeP1(survey, same)
  doAssert not copy.hasErrors and readFile(same) == readFile(name), $copy
  let mem = p1Text(survey)
  doAssert not mem.log.hasErrors and mem.text == readFile(name), $mem.log
  let back = parseP1(mem.text)
  doAssert not back.log.hasErrors, $back.log
  var g = initSurveyGeometry()
  g.addP1(back)
  g.addP1(back, kind = pkReceiver)
  doAssert not g.log.hasErrors, $g.log
  var f = openSeismic(path, keys = true)
  defer:
    f.close()
  doAssert f.applySurvey(g, overwrite = true) == f.len, "SEG P1 survey join"
  for i in 0 ..< f.len:
    let k = f.traceKeys(i)
    doAssert k.srcLine == 1 and k.srcPoint == 101 and k.srcX == SurveyX and
      k.srcY == Northing, $k
    doAssert k.rcvLine == 7 and k.rcvPoint == float64(201 + i) and
      k.rcvX == SurveyX + float64(i) and k.rcvY == Northing, $k
  let converted = tmp / "p1-convert.sgy"
  let refusal = convertFile(name, converted)
  doAssert refusal.isFatal and not fileExists(converted), $refusal
  tableRow(["SEG P1", "no (H)"])

proc checkRevisionCoverage() =
  # Enumerate byte-sized revision fields independently of the fixture lists.
  let src = openMemorySource(@[], "empty SEG-D")
  let dst = openMemSink("converted SEG-D")
  defer:
    src.close()
    dst.close()
  for major in low(uint8) .. high(uint8):
    for minor in low(uint8) .. high(uint8):
      let y = SegyRevision(major: major, minor: minor)
      if revisionFault(y).len == 0:
        doAssert y in YRevs, "support matrix lacks SEG-Y Rev " & $y
      let d = SegdRevision(major: major, minor: minor)
      let log = convertSegdRevision(src, dst, SegdConvertOptions(revision: d))
      if (major < 2 and minor == 0) or not log.isFatal:
        doAssert d in DRevs, "support matrix lacks SEG-D Rev " & $d

proc checkPage(root, page: string, evidence: seq[string]) =
  for link in page.split("](../tests/")[1 ..^ 1]:
    let name = link.split(')', 1)[0]
    doAssert fileExists(root / "tests" / name), "support.md names missing test " & name
  var documented: seq[string] = @[]
  for line in page.splitLines:
    if line.startsWith("## Sample formats"):
      break
    if line.startsWith("|"):
      documented.add line
  doAssert documented.len == evidence.len, "support.md has a missing or extra table row"
  for i, row in evidence:
    doAssert documented[i] == row,
      "support.md differs from the operations run\n  page: " & documented[i] &
        "\n  test: " & row

proc main*() =
  ## Exercises the matrix and checks both support tables against the outcomes.
  let start = cpuTime()
  let tmp = scratchDir("parseseg_tsupport")
  defer:
    removeDir(tmp)
  let root = currentSourcePath().parentDir.parentDir
  let page = readFile(root / "docs" / "support.md")

  checkRevisionCoverage()
  let fixture = tmp / "rev3-fixture"
  doAssert fromArrays(d30, fixture, samplesFor(d30)) == yes
  var evidence = @[
    "| Format | Rev ID | Write like | From arrays | Edit + undo | To SEG-D | Geometry back | " &
      "Tape image | Memory read / write |", "|---|---|---|---|---|---|---|---|---|",
  ]
  for fmt in Format:
    let dir = tmp / $fmt
    createDir(dir)
    evidence.add seismicRow(dir, fmt)
  evidence.add "| Survey | Convert revision |"
  evidence.add "|---|---|"
  let surveyTemplate = tmp / $y21 / "input"
  for revision in [sps10, sps21]:
    evidence.add surveyRow(tmp, surveyTemplate, revision)
  evidence.add p1Row(tmp, surveyTemplate)
  checkPage(root, page, evidence)
  echo "tsupport: ", formatFloat(cpuTime() - start, ffDecimal, 3), " s CPU"

when isMainModule:
  main()
