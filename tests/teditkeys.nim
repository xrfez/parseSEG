## Stored keys stay current under header edits (Phase 16.4): trace, batch,
## file and record edits refresh them and bump `keysRevision`; values a join
## wrote win over the headers; `rollbackJournal(ed)` and `applyJournal(ed)`
## on the open editor restore and redo the keys and the cached headers.
## With the shared join flag, edits to the header's offset and midpoint both
## failed to update the keys or bump their revisions after a partial join.
## The independent group checks also exercise unconditional marking or
## copying, and unconditional derivation loses a custom join's values.
## With only the values that differ marked, a join with `overwrite` that moved
## both ends and left the offset (or the midpoint) equal lost it at the next
## edit of a scalar: 5000 for 500, and 11500 for 1150.
## Restoring the overwrite-only rule leaves a derived zero offset unmarked
## and the offset stays 0 when either join is followed by a 7-unit receiver edit.
## Removing the end check marks derived values with only one end known.
## Removing either write condition marks values that deriveGeometry kept.
## Removing the source X/Y check in applyReceiverChoice clears the header's
## offset and midpoint and keeps later edits from reaching the keys.
## With refresh deferred for the filling edit, the trace keys or record
## header still held the old value after the automatic flush.

import std/[assertions, math, os, strutils]

import parseSEG
from parseSEG/model/traceindex import mindex
from parseSEG/model/edit import writeBytes

import ./utils/testutils

var tmp: typeof(scratchDir("parseseg_teditkeys"))

func sameKeys(a, b: TraceKeys): bool =
  result = true
  for x, y in fields(a, b):
    when x is SomeFloat:
      if not (x == y or (x.isNaN and y.isNaN)):
        return false
    else:
      if x != y:
        return false

proc copyOf(name, dst: string): string =
  result = tmp / dst
  copyFile(demoDir() / name, result)
  if fileExists(result & ".edits.nif"):
    removeFile(result & ".edits.nif")

proc freshKeys(path: string): seq[TraceKeys] =
  ## The keys of a fresh open (no index cache, no join).
  var f = openSeismic(path, keys = true)
  result = f.traceKeys(0 ..< f.len)
  f.close()

proc matchesFresh(ed: HeaderEditor, path: string): bool =
  let k = freshKeys(path)
  result = k.len == ed.file.len
  for i in 0 ..< k.len:
    if not sameKeys(ed.file.traceKeys(i), k[i]):
      return false

proc receiverFile(path: string) =
  ## Four SEG-Y traces of record 1 whose headers hold the receiver X/Y and
  ## elevation; trace 2 also holds an offset and trace 3 a (binned) CDP X/Y.
  if fileExists(path & ".edits.nif"):
    removeFile(path & ".edits.nif")
  var w = openSeismicWriter(
    path, SegyOutputOptions(revision: SegyRevision(major: 1, minor: 0))
  )
  for i in 0 ..< 4:
    var k = initTraceKeys()
    (k.record, k.channel, k.intervalUs, k.status) =
      (1.0, float64(i + 1), 2000.0, tsLive)
    (k.rcvX, k.rcvY, k.rcvZ) = (1000.0 + 10.0 * float64(i), 2000.0, 30.0)
    if i == 2:
      k.offset = 333
    elif i == 3:
      (k.cmpX, k.cmpY) = (750.0, 1250.0)
    w.writeTrace(k, [1'f32, 2, 3, 4])
  discard w.close()

proc sourceSurvey(): SurveyGeometry =
  ## Record 1's channels 1-4: source 10/100 (with coordinates), receivers
  ## 20/201-204 (stations only).
  result = initSurveyGeometry()
  result.addSource(10, 100, 1, 500.0, 600.0)
  var sps = SpsFile()
  var r = initSpsRelation()
  (r.fieldRecord, r.fromChannel, r.toChannel, r.channelIncrement) =
    (1'i64, 1'i64, 4'i64, 1)
  (r.srcLine, r.srcPoint, r.srcIndex) = (10.0, 100.0, 1)
  (r.rcvLine, r.fromReceiver, r.toReceiver, r.rcvIndex) = (20.0, 201.0, 204.0, 1)
  sps.relations.add r
  result.addSps(sps)

proc bothEndsFile(path: string) =
  ## One SEG-Y trace whose header holds both ends (1000/2000 and 1300/2400:
  ## offset 500, midpoint 1150/2200), but no offset and no CDP X/Y.
  if fileExists(path & ".edits.nif"):
    removeFile(path & ".edits.nif")
  var w = openSeismicWriter(
    path, SegyOutputOptions(revision: SegyRevision(major: 1, minor: 0))
  )
  var k = initTraceKeys()
  (k.record, k.channel, k.intervalUs, k.status) = (1.0, 1.0, 2000.0, tsLive)
  (k.srcX, k.srcY, k.rcvX, k.rcvY) = (1000.0, 2000.0, 1300.0, 2400.0)
  w.writeTrace(k, [1'f32, 2, 3, 4])
  discard w.close()

proc main*() =
  tmp = scratchDir("parseseg_teditkeys")

  block trace_edits_refresh_the_keys:
    let p = copyOf("survey.sgy", "trace.sgy")
    let original = freshKeys(p)
    var ed = openEditor(openSeismic(p, keys = true))
    doAssert ed.file.keysRevision == 0
    doAssert ed.setTraceField(17, "trace.sourceX", 512_300)
    # survey.sgy's Layout stanza reads bytes 73-80 as the CDP X/Y.
    doAssert ed.file.traceKeys(17).cmpX == 512_300 and ed.file.keysRevision == 1
    doAssert ed.matchesFresh(p) # the bytes reached the map
    doAssert ed.setTraceField(17, "trace.delayRecordingTime", 40)
    doAssert ed.setTraceField(17, "trace.traceIdCode", 2)
    doAssert ed.file.traceKeys(17).t0Ms == 40 and ed.file.traceKeys(17).status == tsDead
    doAssert ed.file.keysRevision == 3
    doAssert ed.setTraceField(17, "trace.traceIdCode", 2) # a no-op: no new revision
    doAssert ed.file.keysRevision == 3
    # A field no key reads: no new revision.
    doAssert ed.setTraceField(3, "trace.lagTimeA", 7)
    doAssert ed.file.keysRevision == 3
    doAssert ed.matchesFresh(p)
    # The binary interval of a fixed-length file feeds every trace's keys.
    doAssert ed.setFileField("binary.sampleInterval", 4000)
    doAssert ed.file.traceKeys(0).intervalUs == 4000 and
      ed.file.traceKeys(199).intervalUs == 4000
    doAssert ed.file.keysRevision == 4 and ed.file.index.segyIntervalUs == 4000
    doAssert ed.matchesFresh(p)
    # Rollback on the open editor: keys and the binary header as they were.
    let undo = ed.rollbackJournal()
    doAssert undo.count(sevError) + undo.count(sevFatal) == 0, $undo
    for i in 0 ..< ed.file.len:
      doAssert sameKeys(ed.file.traceKeys(i), original[i])
    doAssert ed.file.index.segy.binary.sampleInterval == 2000
    doAssert ed.file.index.segyIntervalUs == 2000
    doAssert ed.file.keysRevision == 5
    doAssert ed.matchesFresh(p)
    # Redo.
    let redo = ed.applyJournal()
    doAssert redo.count(sevError) + redo.count(sevFatal) == 0, $redo
    doAssert ed.file.traceKeys(17).cmpX == 512_300 and
      ed.file.traceKeys(0).intervalUs == 4000
    doAssert ed.file.keysRevision == 6
    doAssert ed.matchesFresh(p)
    var f = release(move ed)
    doAssert f.traceKeys(17).t0Ms == 40 and f.keysRevision == 6
    f.close()

  block batch_edits_refresh_once_written:
    let p = copyOf("survey.sgy", "batch.sgy")
    var ed = openEditor(openSeismic(p, keys = true))
    ed.beginBatch()
    for t in [5, 6, 5]:
      doAssert ed.setTraceField(t, "trace.delayRecordingTime", 10 * t)
    doAssert ed.file.traceKeys(5).t0Ms == 0 and ed.file.keysRevision == 0
      # not yet on the map
    doAssert ed.endBatch()
    doAssert ed.file.traceKeys(5).t0Ms == 50 and ed.file.traceKeys(6).t0Ms == 60
    doAssert ed.file.keysRevision == 1 # once per batch
    doAssert ed.matchesFresh(p)
    ed.close()

  block editor_without_keys:
    let p = copyOf("survey.sgy", "nokeys.sgy")
    var ed = openEditor(p)
    doAssert not ed.file.hasKeys
    doAssert ed.setTraceField(1, "trace.delayRecordingTime", 12)
    doAssert not ed.file.hasKeys and ed.file.keysRevision == 0
    doAssert ed.file.startTimeMs(1) == 12
    ed.close()

  block joined_values_win_over_the_headers:
    let p = copyOf("record.sgd", "joined.sgd")
    var f = openSeismic(p, keys = true)
    var g: GeometryTable
    g.addReceiver(10, 104, 0, 1000, 2000)
    g.addReceiver(10, 105, 0, 3000, 4000)
    doAssert f.applyGeometry(g) == 1
    doAssert f.traceKeys(0).rcvX == 1000 and f.keysRevision == 1
    var ed = openEditor(move f)
    # The station is the file's own (not joined): the edit shows.
    doAssert ed.setTraceField(0, "ext1.receiverPointNumber", 105)
    let k = ed.file.traceKeys(0)
    doAssert k.rcvPoint == 105 and k.rcvX == 1000 and k.rcvY == 2000, $k
      # the join's coordinates stay
    doAssert ed.file.keysRevision == 2
    doAssert ed.setTraceField(0, "trace.traceEdit", 1)
    doAssert ed.file.traceKeys(0).status == tsDead and ed.file.traceKeys(0).rcvX == 1000
    # A record edit refreshes the record's traces.
    let before = ed.file.traceKeys(0).time
    doAssert ed.setRecordField(0, "gh1.hour", 3)
    doAssert ed.file.traceKeys(0).time != before and ed.file.traceKeys(0).rcvX == 1000
    ed.close()

  block a_partial_join_leaves_the_rest_to_the_headers:
    # The survey knows the source only. The receiver coordinates stay the
    # headers': the keys follow an edit of them, the offset and midpoint the
    # join derived are derived again, and writeGeometry does not write the old
    # receiver back over the edit.
    let p = tmp / "partial.sgy"
    receiverFile(p)
    var f = openSeismic(p, keys = true)
    doAssert f.applySurvey(sourceSurvey()) == 4
    doAssert f.index.joinedGroups(2) ==
      {jgSourceXy, jgMidpoint, jgSourceStation, jgReceiverStation},
      "trace 2 should keep its header offset: " & $f.index.joinedGroups(2)
    doAssert f.index.joinedGroups(3) ==
      {jgSourceXy, jgOffset, jgSourceStation, jgReceiverStation},
      "trace 3 should keep its header midpoint: " & $f.index.joinedGroups(3)
    doAssert f.traceKeys(2).offset == 333
    doAssert f.traceKeys(3).cmpX == 750 # the header's midpoint is kept (no overwrite)
    let original = [f.traceKeys(2), f.traceKeys(3)]
    var ed = openEditor(move f)
    let beforeOffset = ed.file.keysRevision
    doAssert ed.setTraceField(2, "trace.offset", 444)
    let offsetEdit = (ed.file.traceKeys(2).offset, ed.file.keysRevision - beforeOffset)
    let beforeCdp = ed.file.keysRevision
    doAssert ed.setTraceField(3, "trace.cdpX", 777_000)
    let cdpEdit = (ed.file.traceKeys(3).cmpX, ed.file.keysRevision - beforeCdp)
    doAssert offsetEdit == (444.0, 1) and cdpEdit == (777.0, 1),
      "offset and CDP X edits should update their keys and revisions: " & $offsetEdit &
        " and " & $cdpEdit
    doAssert ed.setTraceField(3, "trace.cdpY", 1_255_000)
    doAssert ed.file.traceKeys(3).cmpY == 1255
    # Header edits of the values the join did change leave the joined keys in place.
    doAssert ed.setTraceField(2, "trace.cdpX", 888_000)
    doAssert ed.setTraceField(3, "trace.offset", 555)
    doAssert ed.file.traceKeys(2).cmpX == original[0].cmpX
    doAssert ed.file.traceKeys(3).offset == original[1].offset
    let raw = ed.currentTraceField(2, "trace.groupX").intVal
    doAssert ed.setTraceField(2, "trace.groupX", raw + 7000)
      # the scalar is -1000: 7 more
    var k = ed.file.traceKeys(2)
    doAssert k.rcvX == 1027 and k.srcX == 500 and k.srcPoint == 100 and k.rcvPoint == 203,
      $k
    doAssert k.offset == 444 and k.cmpX == (500.0 + 1027) / 2 and
      k.cmpY == (600.0 + 2000) / 2,
      "receiver move should rederive only the midpoint: " & $k
    # The elevation was never joined: it follows its header too.
    doAssert ed.setTraceField(
      2,
      "trace.receiverElevation",
      ed.currentTraceField(2, "trace.receiverElevation").intVal * 2,
    )
    doAssert ed.file.traceKeys(2).rcvZ == 60
    # A header midpoint the join kept stays when the receiver moves; the
    # offset it derived follows.
    doAssert ed.setTraceField(
      3, "trace.groupX", ed.currentTraceField(3, "trace.groupX").intVal + 7000
    )
    k = ed.file.traceKeys(3)
    doAssert k.cmpX == 777 and k.cmpY == 1255 and
      k.offset == hypot(1037.0 - 500, 2000.0 - 600), $k
    let edited = [ed.file.traceKeys(2), ed.file.traceKeys(3)]
    doAssert not ed.rollbackJournal().hasErrors
    doAssert sameKeys(ed.file.traceKeys(2), original[0])
    doAssert sameKeys(ed.file.traceKeys(3), original[1])
    doAssert not ed.applyJournal().hasErrors
    doAssert sameKeys(ed.file.traceKeys(2), edited[0])
    doAssert sameKeys(ed.file.traceKeys(3), edited[1])
    # An edit elsewhere in the header changes none of the joined values.
    let before = ed.file.traceKeys(1)
    doAssert ed.setTraceField(1, "trace.delayRecordingTime", 8)
    var want = before
    want.t0Ms = 8
    doAssert sameKeys(ed.file.traceKeys(1), want)
    let joinedPath = tmp / "partial_joined.sgy"
    var w = openSeismicWriter(joinedPath, like = ed.file)
    for i in [2, 3]:
      w.writeTrace(ed.file, i, [1'f32, 2, 3, 4], ed.file.traceKeys(i))
    doAssert not w.close().hasErrors
    let joined = freshKeys(joinedPath)
    doAssert joined[0].offset == 444 and joined[0].cmpX == edited[0].cmpX
    doAssert joined[1].cmpX == 777 and joined[1].cmpY == 1255
    let preview = ed.file.geometryChanges()
    let ch = ed.writeGeometry()
    doAssert ch == preview and ch.sourceXy == 4 and ch.receiverXy == 0, $ch
    doAssert ed.currentTraceField(2, "trace.groupX").intVal == raw + 7000
      # the edit stands
    doAssert ed.currentTraceField(2, "trace.offset").intVal == 444
    doAssert ed.currentTraceField(3, "trace.cdpX").intVal == 777_000
    doAssert ed.currentTraceField(3, "trace.cdpY").intVal == 1_255_000
    f = release(move ed)
    doAssert f.traceKeys(2).offset == 444 and f.traceKeys(3).cmpX == 777
    f.close()
    let fresh = freshKeys(p)
    doAssert fresh[2].rcvX == 1027 and fresh[2].srcX == 500 and fresh[2].rcvZ == 60
    doAssert fresh[2].offset == 444 and fresh[2].cmpX == edited[0].cmpX
    doAssert fresh[3].cmpX == 777 and fresh[3].cmpY == 1255
    doAssert abs(fresh[3].offset - edited[1].offset) <= 0.5

  block a_join_of_both_ends_keeps_what_it_derived:
    let p = tmp / "both.sgy"
    receiverFile(p)
    var g = sourceSurvey()
    for i in 0 ..< 4:
      g.addReceiver(20, 201 + float64(i), 1, 5000.0 + float64(i), 6000.0, 7.0)
    var f = openSeismic(p, keys = true)
    doAssert f.applySurvey(g, overwrite = true) == 4
    doAssert f.index.joinedGroups(0) == {
      jgSourceXy, jgReceiverXy, jgReceiverZ, jgOffset, jgMidpoint, jgSourceStation,
      jgReceiverStation,
    }, $f.index.joinedGroups(0)
    let joined = f.traceKeys(0)
    var ed = openEditor(move f)
    doAssert ed.setTraceField(0, "trace.groupX", 1)
    doAssert ed.setTraceField(0, "trace.receiverElevation", 1)
    doAssert sameKeys(ed.file.traceKeys(0), joined) # every edited value was the join's
    ed.close()

  block a_table_join_respects_overwrite:
    let g = sourceSurvey()
    for overwrite in [false, true]:
      let p = tmp / ("table_" & $overwrite & ".sgy")
      receiverFile(p)
      var f = openSeismic(p, keys = true)
      # Fill the matching stations so the independent table join can use them.
      doAssert f.applySurvey(initSurveyGeometry(), g) == 4
      doAssert f.applyGeometry(g.table, overwrite) == 4
      let joined = [f.traceKeys(2), f.traceKeys(3)]
      var ed = openEditor(move f)
      doAssert ed.setTraceField(2, "trace.offset", 444)
      let want =
        if overwrite:
          joined[0].offset
        else:
          444.0
      doAssert ed.file.traceKeys(2).offset == want, "table overwrite = " & $overwrite
      doAssert ed.file.traceKeys(2).cmpX == joined[0].cmpX
      doAssert ed.setTraceField(3, "trace.cdpX", 777_000)
      let wantX =
        if overwrite:
          joined[1].cmpX
        else:
          777.0
      doAssert ed.file.traceKeys(3).cmpX == wantX, "table overwrite = " & $overwrite
      doAssert ed.file.traceKeys(3).offset == joined[1].offset
      ed.close()

  block receiver_class_choice_keeps_header_offset_and_midpoint:
    let p = tmp / "receiver_class.sgy"
    var w = openSeismicWriter(
      p, SegyOutputOptions(revision: SegyRevision(major: 1, minor: 0))
    )
    var k = initTraceKeys()
    (k.record, k.channel, k.intervalUs, k.status, k.traceCode) =
      (1.0, 1.0, 2000.0, tsLive, 12'i16)
    (k.rcvX, k.rcvY, k.offset, k.cmpX, k.cmpY) = (1000.0, 2000.0, 333.0, 750.0, 1250.0)
    w.writeTrace(k, [1'f32, 2, 3, 4])
    doAssert not w.close().isFatal

    let relations = sourceSurvey()
    var sps = SpsFile()
    var r = initSpsPoint(pkReceiver)
    (r.line, r.point, r.index, r.northing) = (20.0, 201.0, 1, 2000.0)
    for (code, x) in [("G1", 1500.0), ("H1", 3000.0)]:
      (r.code, r.easting) = (code, x)
      sps.points.add r
    var stations: SurveyGeometry
    stations.addSps(sps)
    var f = openSeismic(p, keys = true)
    let before = f.traceKeys(0)
    doAssert not before.hasSourceXY and before.offset == 333 and before.cmpX == 750
    doAssert f.applySurvey(stations, relations, overwrite = true) == 1
    let joined = f.traceKeys(0)
    let groups = f.index.joinedGroups(0)
    doAssert joined.rcvX == 1500 and not joined.hasSourceXY
    var ed = openEditor(move f)
    doAssert ed.setTraceField(0, "trace.offset", 444)
    doAssert ed.setTraceField(0, "trace.cdpX", 777_000)
    let edited = ed.file.traceKeys(0)
    ed.close()
    doAssert edited.offset == 444 and edited.cmpX == 777 and edited.cmpY == 1250,
      "the offset and midpoint must follow header edits after the receiver class choice"
    doAssert joined.offset == before.offset and joined.cmpX == before.cmpX
    doAssert joined.cmpY == before.cmpY and groups * {jgOffset, jgMidpoint} == {}

  block a_join_marks_a_derived_zero_offset:
    var g = sourceSurvey()
    g.addSource(10, 100, 1, 1000, 2000)
    var results: array[bool, tuple[marked: bool, offset: float64]]
    for survey in [false, true]:
      let p = tmp / ("zero_offset_" & $survey & ".sgy")
      receiverFile(p)
      var f = openSeismic(p, keys = true)
      let before = f.traceKeys(0)
      doAssert before.offset == 0 and not before.hasSourceXY
      if survey:
        doAssert f.applySurvey(g) == 4
      else:
        doAssert f.applySurvey(initSurveyGeometry(), g) == 4 # stations only
        doAssert f.applyGeometry(g.table) == 4
      doAssert f.traceKeys(0).offset == 0
      let marked = jgOffset in f.index.joinedGroups(0)
      var ed = openEditor(move f)
      let raw = ed.currentTraceField(0, "trace.groupX").intVal
      doAssert ed.setTraceField(0, "trace.groupX", raw + 7000) # scalar is -1000
      results[survey] = (marked, ed.file.traceKeys(0).offset)
      ed.close()
    doAssert results == [(true, 7.0), (true, 7.0)],
      "table and survey zero-offset joins: " & $results

  block an_overwriting_join_owns_an_offset_or_midpoint_that_stays_equal:
    # The header's own ends would give other values than the joined ones.
    type Ends = tuple[srcX, srcY, rcvX, rcvY: float64]
    let cases: array[2, Ends] = [
      (51000.0, 52000.0, 51300.0, 52400.0), # both moved by 50000: the offset stays
      (1100.0, 2100.0, 1200.0, 2300.0), # moved towards each other: the midpoint stays
    ]
    for i, ends in cases:
      for survey in [false, true]:
        let label = "case " & $i & ", survey = " & $survey & ": "
        let p = tmp / ("equal_" & $i & "_" & $survey & ".sgy")
        bothEndsFile(p)
        var g = sourceSurvey()
        g.addSource(10, 100, 1, ends.srcX, ends.srcY)
        g.addReceiver(20, 201, 1, ends.rcvX, ends.rcvY)
        var f = openSeismic(p, keys = true)
        # The stations alone, which the table join looks up.
        doAssert f.applySurvey(initSurveyGeometry(), g) == 1
        doAssert f.index.joinedGroups(0) == {jgSourceStation, jgReceiverStation}
        let header = f.traceKeys(0)
        doAssert header.offset == 500 and header.cmpX == 1150 and header.cmpY == 2200
        let changed =
          if survey:
            f.applySurvey(g, overwrite = true)
          else:
            f.applyGeometry(g.table, overwrite = true)
        doAssert changed == 1 and f.keysRevision == 2
        let joined = f.traceKeys(0)
        if i == 0:
          doAssert joined.offset == 500 and joined.cmpX == 51150, $joined
        else:
          doAssert joined.cmpX == 1150 and joined.cmpY == 2200, $joined
          doAssert joined.offset == hypot(100.0, 200.0), $joined
        var ed = openEditor(move f)
        doAssert ed.setTraceField(0, "trace.coordinateScalar", -100)
        var k = ed.file.traceKeys(0)
        doAssert k.offset == joined.offset, label & "offset " & $k.offset
        doAssert k.cmpX == joined.cmpX and k.cmpY == joined.cmpY,
          label & "midpoint " & $k.cmpX & "/" & $k.cmpY
        doAssert not ed.rollbackJournal().hasErrors
        doAssert sameKeys(ed.file.traceKeys(0), joined), label & "undo"
        let raw = ed.currentTraceField(0, "trace.groupX").intVal
        doAssert ed.setTraceField(0, "trace.groupX", raw + 700_000)
          # the scalar is -1000: 700 more
        k = ed.file.traceKeys(0)
        doAssert sameKeys(k, joined), label & "receiver edit " & $k
        doAssert not ed.rollbackJournal().hasErrors
        doAssert not ed.applyJournal().hasErrors
        doAssert sameKeys(ed.file.traceKeys(0), joined), label & "redo"
        discard ed.writeGeometry()
        doAssert sameKeys(ed.file.traceKeys(0), joined), label & "written"
        f = release(move ed)
        let dst = tmp / "equal_written.sgy"
        var w = openSeismicWriter(dst, like = f)
        w.writeTrace(f, 0, [1'f32, 2, 3, 4], f.traceKeys(0))
        doAssert not w.close().hasErrors
        f.close()
        for path in [p, dst]:
          k = freshKeys(path)[0]
          doAssert k.srcX == ends.srcX and k.rcvX == ends.rcvX, label & $k
          doAssert abs(k.offset - joined.offset) <= 0.5 and k.cmpX == joined.cmpX,
            label & $k

  block survey_and_table_joins_in_segd_and_seg2:
    let seg2 = tmp / "joins.sg2"
    var header = initSeg2File(boLittle)
    header.traceCount = 1
    var w = openSeg2Writer(seg2, header)
    var t = Seg2Trace(formatCode: 4)
    t["LINE_ID"] = "10"
    t["RECEIVER_LOCATION"] = "1000 600"
    t["RECEIVER_STATION_NUMBER"] = "104"
    t["SAMPLE_INTERVAL"] = "0.002"
    t["SOURCE_STATION_NUMBER"] = "100"
    w.writeTrace(t, [1'f32, 2, 3, 4])
    w.close()
    doAssert not w.log.hasErrors
    var g = initSurveyGeometry()
    g.addSource(10, 100, 1, 500, 600)
    g.addSource(20, 99.5, 1, 500, 600)
    g.addReceiver(10, 104, 1, 1000, 600)
    var moved = initSurveyGeometry()
    moved.addSource(10, 100, 1, 50500, 50600)
    moved.addSource(20, 99.5, 1, 50500, 50600)
    for point in [104.0, 105.0]: # the SEG-D edit below makes it 105
      moved.addReceiver(10, point, 1, 51000, 50600)
    for segd in [true, false]:
      for survey in [false, true]:
        for overwrite in [false, true]:
          let p =
            if segd:
              copyOf("record.sgd", "joins.sgd")
            else:
              seg2
          var f = openSeismic(p, keys = true)
          let changed =
            if survey:
              f.applySurvey(g, overwrite)
            else:
              f.applyGeometry(g.table, overwrite)
          let groups = f.index.joinedGroups(0)
          doAssert changed == 1 and {jgOffset, jgMidpoint} <= groups, $groups
          let k = f.traceKeys(0)
          doAssert k.offset == 500 and k.cmpX == 750 and k.cmpY == 600, $k
          if segd:
            var ed = openEditor(move f)
            doAssert ed.setTraceField(0, "ext1.receiverPointNumber", 105)
            let edited = ed.file.traceKeys(0)
            doAssert edited.rcvPoint == 105 and edited.offset == k.offset and
              edited.cmpX == k.cmpX and edited.cmpY == k.cmpY, $edited
            f = release(move ed)
          else:
            let dst = tmp / "joins_written.sg2"
            var outFile = openSeismicWriter(dst, like = f)
            outFile.writeTrace(f, 0, [1'f32, 2, 3, 4], k)
            doAssert not outFile.close().hasErrors
            let written = freshKeys(dst)[0]
            doAssert written.offset == k.offset and written.cmpX == k.cmpX
          if overwrite:
            # Both ends move alike and the offset stays 500: joined all the
            # same. The first join's marks go, or they would hide it.
            f.mindex.joinedTraces = @[]
            let again =
              if survey:
                f.applySurvey(moved, overwrite)
              else:
                f.applyGeometry(moved.table, overwrite)
            doAssert again == 1 and f.traceKeys(0).offset == 500, $f.traceKeys(0)
            doAssert f.index.joinedGroups(0) ==
              {jgSourceXy, jgReceiverXy, jgOffset, jgMidpoint}, $f.index.joinedGroups(0)
          f.close()

  block a_custom_join_keeps_its_values_until_an_end_moves:
    let p = tmp / "custom.sgy"
    receiverFile(p)
    var f = openSeismic(p, keys = true)
    discard f.applySurvey(sourceSurvey())
    let before = f.traceKeys(2)
    var custom = before
    (custom.offset, custom.cmpX, custom.cmpY) = (321.0, 765.0, 1255.0)
    f.mindex.keys[2] = custom
    f.mindex.markJoined(2, changedGroups(before, custom))
    var ed = openEditor(move f)
    doAssert ed.setTraceField(2, "trace.delayRecordingTime", 8)
    custom.t0Ms = 8
    doAssert sameKeys(ed.file.traceKeys(2), custom),
      "an unrelated edit rederived geometry"
    ed.close()

  block changed_groups_name_what_differs:
    var a = initTraceKeys()
    var b = a
    doAssert changedGroups(a, b) == {}
    b.srcY = 1
    b.rcvZ = 2
    b.cmpX = 3
    b.rcvIndex = 1
    b.component = 12
    doAssert changedGroups(a, b) ==
      {jgSourceXy, jgReceiverZ, jgMidpoint, jgReceiverStation, jgComponent}
    a = b
    b.srcZ = 4
    b.rcvX = 5
    b.offset = 6
    b.srcPoint = 7
    doAssert changedGroups(a, b) == {jgSourceZ, jgReceiverXy, jgOffset, jgSourceStation}

  block written_groups_add_what_an_overwriting_join_derived:
    var a = initTraceKeys()
    (a.srcX, a.srcY, a.offset, a.cmpX, a.cmpY) = (1.0, 2.0, 5.0, 2.5, 4.0)
    var b = a
    b.srcX = 11
    doAssert writtenGroups(a, b, overwrite = true) == {jgSourceXy} # no receiver
    b = initTraceKeys()
    (b.rcvX, b.rcvY) = (4.0, 6.0)
    doAssert writtenGroups(initTraceKeys(), b, overwrite = true) == {jgReceiverXy}
      # no source
    (a.rcvX, a.rcvY) = (4.0, 6.0)
    doAssert writtenGroups(a, a, overwrite = true) == {}
    b = a
    b.srcZ = 3
    doAssert writtenGroups(a, b, overwrite = true) == {jgSourceZ} # the ends stay
    b.rcvY = 7
    doAssert writtenGroups(a, b, overwrite = true) ==
      {jgSourceZ, jgReceiverXy, jgOffset, jgMidpoint}
    doAssert writtenGroups(a, b, overwrite = false) == {jgSourceZ, jgReceiverXy}

  block written_groups_match_the_derived_values:
    let derived = {jgOffset, jgMidpoint}
    for overwrite in [false, true]:
      for offset in [0.0, NaN, 333.0]:
        for cmp in [(NaN, NaN), (NaN, 2000.0), (1000.0, NaN), (1000.0, 2000.0)]:
          let before = TraceKeys(
            rcvX: 1000, rcvY: 2000, offset: offset, cmpX: cmp[0], cmpY: cmp[1]
          )
          var after = before
          (after.srcX, after.srcY) = (1000.0, 2000.0)
          var probe = after
          # A derived value in the probe always differs from a held one.
          probe.srcX += 10
          probe.deriveGeometry(overwrite)
          let expected = changedGroups(before, probe) * derived
          after.deriveGeometry(overwrite)
          let actual = writtenGroups(before, after, overwrite) * derived
          doAssert actual == expected,
            "derived marks for offset " & $offset & ", midpoint " & $cmp & ", overwrite " &
              $overwrite & ": " & $actual & " expected " & $expected

  block rollback_restores_record_headers:
    let p = copyOf("record.sgd", "record.sgd")
    let original = freshKeys(p)
    var ed = openEditor(openSeismic(p, keys = true))
    let hour = ed.file.index.segdRecords[0].gh1.hour
    doAssert ed.setRecordField(0, "gh1.hour", (hour + 1) mod 24)
    doAssert ed.setTraceField(0, "ext1.receiverLineNumber", 11)
    doAssert not sameKeys(ed.file.traceKeys(0), original[0])
    discard ed.rollbackJournal()
    doAssert ed.file.index.segdRecords[0].gh1.hour == hour
    doAssert sameKeys(ed.file.traceKeys(0), original[0])
    ed.close()
    # The path form agrees on disk.
    discard applyJournal(p, p & ".edits.nif")
    doAssert freshKeys(p)[0].rcvLine == 11

  block record_edits_wait_for_the_batch:
    # Three records (the demo record three times over, one trace each; their
    # trace time is the General Header #1 time). In a batch a record edit is
    # journaled in memory like a trace edit: no sync per edit, and the index
    # copies and the keys of its traces are refreshed once, when the batch is
    # written.
    let p = tmp / "three.sgd"
    let one = readFile(demoDir() / "record.sgd")
    writeFile(p, one & one & one)
    let journal = p & ".edits.nif"
    if fileExists(journal):
      removeFile(journal)
    let original = freshKeys(p)
    var ed = openEditor(openSeismic(p, keys = true))
    doAssert ed.file.recordCount == 3 and ed.file.len == 3
    let hour = ed.file.index.segdRecords[0].gh1.hour
    let synced = getFileSize(journal)
    ed.beginBatch()
    for r in 0 ..< 3:
      doAssert ed.setRecordField(r, "gh1.hour", (hour + 1 + r) mod 24)
      doAssert ed.setRecordField(r, "gh1.minute", 7 + r) # twice per record
    doAssert ed.setTraceField(2, "trace.traceEdit", 2)
    doAssert getFileSize(journal) == synced, "nothing is synced before the batch ends"
    doAssert ed.file.keysRevision == 0 and sameKeys(ed.file.traceKeys(1), original[1])
    doAssert ed.file.index.segdRecords[1].gh1.hour == hour # the copy follows the map
    doAssert ed.currentRecordField(1, "gh1.hour").intVal == (hour + 2) mod 24
      # as edited so far
    doAssert ed.endBatch()
    doAssert getFileSize(journal) > synced and ed.file.keysRevision == 1 # once per batch
    for r in 0 ..< 3:
      doAssert ed.file.index.segdRecords[r].gh1.hour == (hour + 1 + r) mod 24
      doAssert ed.file.index.segdRecords[r].gh1.minute == 7 + r
      doAssert ed.file.traceKeys(r).time != original[r].time, $r
    doAssert ed.file.traceKeys(2).status == tsDead
    doAssert ed.matchesFresh(p)
    # Outside a batch a record edit shows at once, in its own traces only.
    let (k0, k1) = (ed.file.traceKeys(0), ed.file.traceKeys(1))
    doAssert ed.setRecordField(1, "gh1.second", 59)
    doAssert ed.file.index.segdRecords[1].gh1.second == 59 and ed.file.keysRevision == 2
    doAssert sameKeys(ed.file.traceKeys(0), k0) and
      not sameKeys(ed.file.traceKeys(1), k1)
    doAssert ed.matchesFresh(p)
    discard ed.rollbackJournal()
    for i in 0 ..< 3:
      doAssert sameKeys(ed.file.traceKeys(i), original[i])
    doAssert ed.file.index.segdRecords[2].gh1.minute ==
      ed.file.index.segdRecords[0].gh1.minute
    ed.close()

  block the_edit_that_fills_a_batch_refreshes_its_keys:
    for raw in [false, true]:
      let p = copyOf("survey.sgy", "full-" & $raw & ".sgy")
      var ed = openEditor(openSeismic(p, keys = true))
      ed.beginBatch()
      for i in 0 ..< 4095:
        doAssert ed.setTraceField(i mod 95, "trace.delayRecordingTime", 1 + i div 95)
      if raw:
        let at = ed.file.traceEntry(95).offset + 109 # low byte of the delay
        doAssert ed.writeBytes(at, [21'u8], "delay", Location(file: p, trace: 95))
      else:
        doAssert ed.setTraceField(95, "trace.delayRecordingTime", 21)
      doAssert ed.file.traceField(95, "trace.delayRecordingTime").intVal == 21
      doAssert ed.file.traceKeys(95).t0Ms == 21, "full trace batch left a stale key"
      doAssert ed.setFileField("binary.jobId", 4096)
      doAssert ed.endBatch()
      doAssert ed.edits == 4097 and ed.matchesFresh(p)
      ed.close()

  block the_record_edit_that_fills_a_batch_refreshes_the_record:
    for keys in [false, true]:
      let p = tmp / ("full-" & $keys & ".sgd")
      writeFile(p, readFile(demoDir() / "record.sgd").repeat(96))
      var ed = openEditor(openSeismic(p, keys = keys))
      let second = (ed.file.index.segdRecords[95].gh1.second + 1) mod 60
      ed.beginBatch()
      for i in 0 ..< 4095:
        doAssert ed.setTraceField(i mod 95, "ext1.receiverLineNumber", 1 + i div 95)
      doAssert ed.setRecordField(95, "gh1.second", second)
      doAssert ed.file.index.segdRecords[95].gh1.second == second,
        "full record batch left a stale header"
      if keys:
        doAssert ed.matchesFresh(p), "full record batch left stale keys"
      doAssert ed.endBatch()
      ed.close()

  echo "teditkeys: ok"

when isMainModule:
  main()
