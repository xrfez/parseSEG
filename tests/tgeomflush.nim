## A geometry write whose output stops while its pages are flushed (a mapped
## read that fails inside the flush, which still returns) is not kept:
## `copyWithGeometry` and `convertWithGeometry` ask the stop after the flush,
## say that a read failed and leave the destination as it was. The stop is
## recorded by a hook at the end of the flush (`afterFlush`), so the flush
## itself succeeds and only the check after it can refuse.
## Seen failing with the check after `f.flush()` taken out of `writeInPlace`:
## "the output was kept: @[... geometry written ...]".
##
## The short write in `partialEdit` leaves a state the journal has recorded.
## The test first stores the prefix that cut will leave: one byte of
## 0x01020003 is 0x01000000, and a geometry write stores source X 5000005
## with the limit after that whole field. It then puts the original bytes
## back. The later write is cut on that prefix, so the file holds a recorded
## state and rollback restores the original. Without the cache copy, a
## pinned block still showed the original and rollback skipped the bytes
## on disk.
##
## An ordinary edit cut inside the field is not a recorded state. Rollback
## logs the conflict that names the bytes the file has and leaves them; the
## journal still holds the original.
## Seen failing when a restore of the original was expected:
## "the file holds 01000000, neither the original nor the edited bytes; left alone".
##
## Separate binary: needs -d:parseSegFlushHook (tgeomflush.nims), which no combined build has.

# test-separate: needs -d:parseSegFlushHook from tgeomflush.nims

import std/[assertions, options, os, strutils]

import parseSEG
import parseSEG/io/memsource
import parseSEG/private/mapguard

import ./utils/testutils

when defined(posix):
  import parseSEG/private/readcache
  from parseSEG/model/traceindex import unsafeCache
  import ./utils/filesizelimit

var stopped = 0

proc failOnce(g: MapGuard) {.nimcall, gcsafe, raises: [].} =
  # The first flush only: the read of the output fails as it ends.
  afterFlush = nil
  inc stopped
  g.noteFailedView()

proc rec(first: char, fields: openArray[(int, string)]): string =
  result = repeat(' ', 80)
  result[0] = first
  for (c, t) in fields:
    result[c - 1 ..< c - 1 + t.len] = t

proc point(kind: char, line, point, e, n, z: string): string =
  ## An SPS 2.1 R or S record.
  rec(
    kind,
    [
      (2, line.align(10)),
      (12, point.align(10)),
      (24, "1G1"),
      (47, e.align(9)),
      (56, n.align(10)),
      (66, z.align(6)),
      (72, " 18213250"),
    ],
  )

proc relation(
    record: int, srcLine, srcPoint: string, toCh: int, rcvLine, fromR, toR: string
): string =
  ## An SPS 2.1 X record: channels 1..`toCh` of `record`.
  rec(
    'X',
    [
      (2, "T1"),
      (8, align($record, 8)),
      (16, "1"),
      (17, "1"),
      (18, srcLine.align(10)),
      (28, srcPoint.align(10)),
      (38, "1"),
      (39, align("1", 5)),
      (44, align($toCh, 5)),
      (49, "1"),
      (50, rcvLine.align(10)),
      (60, fromR.align(10)),
      (70, toR.align(10)),
      (80, "1"),
    ],
  )

proc segyFile(path: string, traces = 4) =
  ## A SEG-Y file with field record 10, cycling through channels 1..4.
  var f = SegyFile(
    text: initTextHeader(teEbcdic),
    byteOrder: boBig,
    format: some(sfFloat32),
    revision: SegyRevision(major: 1),
    extended: initExtendedTextHeader(),
    trailer: initExtendedTextHeader(),
  )
  f.binary = SegyBinaryHeader(
    formatCode: 5,
    segyMajor: 1,
    samplesPerTrace: 10,
    sampleInterval: 1000,
    measurementSystem: 1,
  )
  let sink = openDiskSink(path)
  var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
  for i in 0 ..< traces:
    var t = SegyTrace(numSamples: 10, sampleInterval: 1000, samples: newSeq[byte](40))
    t.header = SegyTraceHeader(
      fieldRecord: 10,
      traceNumberInField: int32(i mod 4 + 1),
      numSamples: 10,
      sampleInterval: 1000,
      coordinateScalar: -10,
      coordinateUnits: 1,
    )
    w.writeTrace(t)
  w.close()
  sink.close()

when defined(posix):
  type PartialEdit = enum
    peGeometry
    peBatch
    peSetter
    peReplay

  proc partialEdit(path: string, g: SurveyGeometry, kind: PartialEdit): bool =
    let useGeometry = kind == peGeometry
    # Fill an automatic batch so writeGeometry flushes while its cursor still pins the last trace.
    segyFile(path, if useGeometry: 4096 else: 4)
    let original = readFile(path)
    var ed = openEditor(path, access = faUnmapped)
    let trace = ed.file.len - 1
    let x = ed.file.traceEntry(trace).offset + 72 # SEG-Y source X, bytes 73–76
    let prefix = if useGeometry: 5000005 else: 0x01000000
    let limit = int(x) + (if useGeometry: 4 else: 1)
    # Journal the bytes the short write will leave, then put the original back.
    # One byte of 0x01020003 is 0x01000000; geometry stores source X 5000005
    # and the limit lets that whole field land. The cut then leaves a state
    # the journal has recorded, so rollback can restore the original.
    doAssert ed.setTraceField(trace, "trace.sourceX", prefix), $ed.log
    let partial = readFile(path)
    doAssert partial != original and partial[limit ..^ 1] == original[limit ..^ 1]
    doAssert ed.rollbackJournal().len == 0 and readFile(path) == original
    if kind == peReplay:
      doAssert ed.setTraceField(trace, "trace.sourceX", 0x01020003), $ed.log
      doAssert ed.rollbackJournal().len == 0 and readFile(path) == original

    let c = ed.file.unsafeCache
    var h: Hold
    if useGeometry:
      # Keep the last block as geometry reads the batch back and releases its cursor.
      c.setBudget(original.len div BlockBytes + 1)
    else:
      doAssert c.hold(x, x + 4, h) == rsOk
    case kind
    of peGeometry:
      var f = openSeismic(path, keys = true, opts = OpenOptions(access: faUnmapped))
      doAssert f.applySurvey(g) == f.len
      let fields = GeometryFields(
        receiverXy: false,
        elevations: false,
        midpoints: false,
        offsets: false,
        stations: false,
      )
      var changes: GeometryChanges
      withFileSizeLimit(limit):
        changes = ed.writeGeometry(f.index, fields)
      doAssert changes.traces == trace, $ed.log
    of peBatch:
      ed.beginBatch()
      doAssert ed.setTraceField(trace, "trace.sourceX", 0x01020003), $ed.log
      var ok: bool
      withFileSizeLimit(limit):
        ok = ed.endBatch()
      doAssert ok, $ed.log
    of peSetter:
      var ok: bool
      withFileSizeLimit(limit):
        ok = ed.setTraceField(trace, "trace.sourceX", 0x01020003)
      doAssert not ok
    of peReplay:
      var log: DiagLog
      withFileSizeLimit(limit):
        log = ed.applyJournal()
      doAssert log.has("write failed", sevFatal), $log
    if kind != peReplay:
      doAssert ed.log.has("the bytes could not be written", sevError), $ed.log
    let written = readFile(path)
    doAssert written != original and written[int(x) ..^ 1] == partial[int(x) ..^ 1],
      $kind
    let undone = ed.rollbackJournal()
    doAssert undone.len == 0, $undone
    result = readFile(path) == original
    h.drop()
    if kind == peReplay:
      ed.close()
    else:
      doAssertRaises IOError:
        ed.close()

  func hexBytes(s: string): string =
    const digits = "0123456789abcdef"
    result = newString(s.len * 2)
    for i, c in s:
      let b = ord(c)
      result[2 * i] = digits[b shr 4]
      result[2 * i + 1] = digits[b and 15]

  proc cutInsideField(path: string, held: bool, landed: int) =
    # One field, cut inside its four bytes. The journal recorded only the
    # original and the full new value, so the mix on disk is no state of
    # that chain: rollback names the file's bytes and leaves them.
    segyFile(path)
    let original = readFile(path)
    var ed = openEditor(path, access = faUnmapped)
    const trace = 3
    let x = ed.file.traceEntry(trace).offset + 72
    var h: Hold
    if held:
      doAssert ed.file.unsafeCache.hold(x, x + 4, h) == rsOk
    var ok = true
    withFileSizeLimit(int(x) + landed):
      ok = ed.setTraceField(trace, "trace.sourceX", 0x01020304)
    doAssert not ok, "the cut write was accepted"
    let after = readFile(path)
    let field = after[int(x) ..< int(x) + 4]
    const full = "\x01\x02\x03\x04"
    doAssert field[0 ..< landed] == full[0 ..< landed], "the cut did not land"
    doAssert field[landed ..< 4] == original[int(x) + landed ..< int(x) + 4],
      "bytes past the cut changed"
    let journalPath = path & ".edits.nif"
    let journal = readFile(journalPath)
    doAssert "\"00000000\" \"01020304\"" in journal, journal
    let conflict =
      "the file holds " & hexBytes(field) &
      ", neither the original nor the edited bytes; left alone"
    let log = ed.rollbackJournal()
    doAssert log.has(conflict, sevError), $log
    doAssert readFile(path) == after, "rollback changed the file's bytes"
    doAssert readFile(journalPath) == journal, "rollback rewrote the journal"
    h.drop()
    doAssertRaises IOError:
      ed.close()
    let again = rollbackJournal(path, journalPath)
    doAssert again.has(conflict, sevError), $again
    doAssert readFile(path) == after, "a later rollback changed the file"
    doAssert readFile(journalPath) == journal, "the journal lost the original"

proc main*() =
  let tmp = scratchDir("parseseg_tgeomflush")
  let path = tmp / "line.sgy"
  segyFile(path)
  let spsPath = tmp / "line.sps"
  writeFile(
    spsPath,
    [
      "H00 SPS format version number   SPS 2.1;",
      point('S', "20", "205", "500000.5", "6000400.0", "10.0"),
      point('R', "10", "101", "500100.0", "6000000.0", "12.5"),
      point('R', "10", "102", "500125.0", "6000000.0", "12.6"),
      point('R', "10", "103", "500150.0", "6000000.0", "12.7"),
      point('R', "10", "104", "500175.0", "6000000.0", "12.8"),
      relation(10, "20", "205", 4, "10", "101", "104"),
    ].join("\n") & "\n",
  )
  var g = initSurveyGeometry()
  g.addSps(spsPath)
  doAssert not g.log.hasErrors, $g.log
  when defined(posix):
    var failed: seq[PartialEdit]
    for kind in PartialEdit:
      if not partialEdit(tmp / ($kind & ".sgy"), g, kind):
        failed.add kind
    doAssert failed.len == 0, "rollback left partially written bytes after " & $failed
    for held in [false, true]:
      for landed in 1 .. 3:
        cutInsideField(tmp / ("cut_" & $held & "_" & $landed & ".sgy"), held, landed)
  for conv in [false, true]:
    # Without the hook the write lands: the survey does change the file.
    let plain = tmp / ("plain_" & $conv & ".sgy")
    let ok =
      if conv:
        convertWithGeometry(path, plain, g)
      else:
        copyWithGeometry(path, plain, g).log
    doAssert ok.has("geometry written", sevInfo) and fileExists(plain), $ok
    let dst = tmp / ("out_" & $conv & ".sgy")
    stopped = 0
    afterFlush = failOnce
    var changes = GeometryChanges()
    var log: DiagLog
    if conv:
      log = convertWithGeometry(path, dst, g)
    else:
      let r = copyWithGeometry(path, dst, g)
      changes = r.changes
      log = r.log
    afterFlush = nil
    doAssert stopped == 1, "the output was not flushed once: " & $stopped
    doAssert not log.has("geometry written", sevInfo), "the output was kept: " & $log
    doAssert log.has("a read failed while it was written", sevFatal), $log
    doAssert changes.traces == 0, $changes
    doAssert not fileExists(dst), "the output is in place"
    for t in walkFiles(dst & ".*"):
      doAssert false, "left: " & t

when isMainModule:
  main()
