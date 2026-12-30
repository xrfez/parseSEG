## In-place header edits with an undo journal (task 6.6).
## The same-size replacement regression fails without the identity check in `remapWritable`.
## A zero device or file number is still called different without the field check in `compareFiles`.
## With refresh deferred for the filling edit, a failed sync lost its key update.
## Without the dead-journal replay check, redo wrote the refused entry.

import std/[assertions, options, os, strutils]

import parseSEG/common/[diagnostics, endians]

import parseSEG/io/diskio

import parseSEG/segy/[reader as segyreader, writer as segywriter]

import parseSEG/segd/[reader as segdreader]

import parseSEG/model/[traceindex, headerfields, edit, prefetch]

when defined(posix):
  from parseSEG/survey/join import SurveyGeometry
  from parseSEG/survey/sps import GridUnit
  from parseSEG/survey/writeback import copyWithGeometry, convertWithGeometry

import ./utils/testutils

var tmp: typeof(scratchDir("parseseg_tedit"))

proc fresh(name: string): (string, string) =
  ## A copy of a sample file and a path for its journal (removed first).
  let path = tmp / name
  copyFile(exampleDir / name, path)
  let j = path & ".edits.nif"
  if fileExists(j):
    removeFile(j)
  (path, j)

proc diffCount(a, b: seq[byte]): int =
  doAssert a.len == b.len
  for i in 0 ..< a.len:
    if a[i] != b[i]:
      inc result

proc editLines(journal: string): int =
  for l in lines(journal):
    if l.startsWith("(edit "):
      inc result

proc writeTinySegy(path: string, encoding: TextEncoding, label = false) =
  ## One-trace Rev 1 SEG-Y: known job id, one extended stanza, optional tape label.
  var ext = initExtendedTextHeader()
  ext.addText("SEG", "Notes", "keep-me-stanza")
  var f = SegyFile(
    text: initTextHeader(encoding),
    byteOrder: boBig,
    format: some(sfFloat32),
    revision: SegyRevision(major: 1),
    extended: ext,
    trailer: initExtendedTextHeader(),
  )
  if label:
    var lab = newSeq[byte](TapeLabelSize)
    let text = align("1", 4) & "SY" & repeat(' ', TapeLabelSize - 6)
    doAssert text.len == TapeLabelSize
    for i, c in text:
      lab[i] = byte(c)
    f.tapeLabel = lab
  f.binary = SegyBinaryHeader(
    formatCode: 5,
    segyMajor: 1,
    samplesPerTrace: 4,
    sampleInterval: 1000,
    measurementSystem: 1,
    jobId: 77,
    numExtTextHeaders: int16(ext.recordCount),
  )
  let sink = openDiskSink(path)
  var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
  var t = SegyTrace(numSamples: 4, sampleInterval: 1000, samples: newSeq[byte](16))
  t.samples[0] = 0xAB
  t.header = SegyTraceHeader(
    fieldRecord: 9, traceNumberInField: 1, numSamples: 4, sampleInterval: 1000
  )
  w.writeTrace(t)
  w.close()
  sink.close()

proc paddedCards(lines: openArray[string]): string =
  result = repeat(' ', TextHeaderSize)
  var at = 0
  for line in lines:
    for j, c in line:
      result[at + j] = c
    at += CardWidth

proc assertOutside(before, after: seq[byte], at, n: int) =
  doAssert before.len == after.len
  doAssert at >= 0 and at + n <= after.len
  for i in 0 ..< before.len:
    if i < at or i >= at + n:
      doAssert before[i] == after[i],
        "byte " & $i & " outside the textual header changed"
  doAssert after[at ..< at + n] != before[at ..< at + n]

proc textOffset(path: string): int =
  var f = openSeismic(path)
  result = f.index.segy.tapeLabel.len
  f.close()

proc segyWithExt1(path: string) =
  ## A Rev 2.1 SEG-Y file whose traces carry Trace Header Extension 1.
  var d = readSegy(exampleDir / "BO_3D-Inglewood_rev21_v7.sgy")
  var f = SegyFile(
    text: d.file.text,
    binary: d.file.binary,
    byteOrder: boBig,
    format: d.file.format,
    extended: initExtendedTextHeader(),
    trailer: initExtendedTextHeader(),
  )
  f.binary.numExtTextHeaders = 0
  f.binary.maxAddlTraceHeaders = 1
  let sink = openDiskSink(path)
  var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
  for k in 0 ..< 4:
    var t = d.traces[k]
    t.hasExt1 = true
    t.ext1 = initTraceHeaderExt1()
    t.ext1.numAddlTraceHeaders = 1
    w.writeTrace(t)
  w.close()
  sink.close()

when defined(linux):
  import std/posix

  proc failJournal(journal: string) =
    ## Points the open journal's descriptor at /dev/full: every write to it
    ## from now on fails with ENOSPC, as on a full disk.
    let want = expandFilename(journal)
    for kind, p in walkDir("/proc/self/fd"):
      var target = ""
      try:
        target = expandSymlink(p)
      except OSError:
        discard
      if target == want:
        let full = posix.open("/dev/full", O_WRONLY)
        doAssert full >= 0 and dup2(full, cint(parseInt(p.extractFilename))) >= 0
        discard posix.close(full)
        return
    doAssert false, "the journal is not open"

  proc failFile(path: string) =
    ## Points the open file's descriptor at /dev/full: every `pwrite` to it
    ## fails with ENOSPC. Reads still return (zeros). The journal is another
    ## file, so its sync still succeeds.
    let want = expandFilename(path)
    for kind, p in walkDir("/proc/self/fd"):
      var target = ""
      try:
        target = expandSymlink(p)
      except OSError:
        discard
      if target == want:
        let full = posix.open("/dev/full", O_RDWR)
        doAssert full >= 0 and dup2(full, cint(parseInt(p.extractFilename))) >= 0
        discard posix.close(full)
        return
    doAssert false, "the file is not open"

  var RLIMIT_FSIZE {.importc, header: "<sys/resource.h>".}: cint

  proc limitFileSize(bytes: int) =
    ## Writes past `bytes` into any file fail with EFBIG (SIGXFSZ ignored);
    ## a negative `bytes` lifts the limit.
    var lim: RLimit
    doAssert getrlimit(RLIMIT_FSIZE, lim) == 0
    lim.rlim_cur = if bytes < 0: lim.rlim_max else: bytes
    doAssert setrlimit(RLIMIT_FSIZE, lim) == 0

# An edit interrupted between its journal sync and its map write.

proc writeAt(path: string, at: int64, bytes: openArray[byte]) =
  var f = open(path, fmReadWriteExisting)
  f.setFilePos(at)
  doAssert f.writeBytes(bytes, 0, bytes.len) == bytes.len
  f.close()

proc chainStates(path, journal: string, original: seq[byte]): seq[seq[byte]] =
  ## The file after 0, 1, ... of the journal's edits, from `original`.
  var log: DiagLog
  let edits = readJournal(journal, log)
  doAssert log.len == 0
  result.add original
  for e in edits:
    var s = result[^1]
    for k, b in e.new:
      s[int(e.offset) + k] = b
    result.add s

proc main*() =
  tmp = scratchDir("parseseg_tedit")

  block file_identity_metadata:
    proc ident(device, file: int): tuple[device: DeviceId, file: FileId] =
      (DeviceId(device), FileId(file))

    let known = ident(1, 2)
    doAssert compareFiles(ident(0, 9), known) == FileMatch.Unknown,
      "a zero device is unknown"
    doAssert compareFiles(known, ident(3, 0)) == FileMatch.Unknown,
      "a zero file number is unknown"
    doAssert compareFiles(known, known) == FileMatch.Same
    doAssert compareFiles(known, ident(4, 5)) == FileMatch.Different

  when defined(posix):
    # Seen fail first with a fresh stop state for the takeover's map: after a
    # shrink and a grow-back the edit landed through the old index.
    for access in [faMapped, faUnmapped]:
      let path = tmp / ("regrown-" & $access & ".sgy")
      let journal = path & ".edits.nif"
      writeTinySegy(path, teAscii)
      let original = readFile(path)
      var f = openSeismic(path, opts = OpenOptions(access: access))
      writeFile(path, original[0 .. ^2])
      doAssert f.cutShort
      writeFile(path, original)
      var ed = openEditor(move f)
      doAssert not ed.setTraceField(0, "trace.sourceX", 99), "edit after regrowth"
      doAssert ed.file.cutShort and not ed.file.readFailed and ed.edits == 0
      doAssert ed.log[0].code == dcTruncated and "cut short" in ed.log[0].msg
      doAssertRaises(IOError):
        ed.close()
      doAssert readFile(path) == original and not fileExists(journal),
        "journal on stopped open"
      var clean = openEditor(path, access = access)
      var released = release(move clean)
      writeFile(path, original[0 .. ^2])
      doAssert released.cutShort
      writeFile(path, original)
      var again = openEditor(move released)
      doAssertRaises(IOError):
        discard release(move again)
      var freshEditor = openEditor(path, access = access)
      doAssert freshEditor.setTraceField(0, "trace.sourceX", 99)
      freshEditor.close()
      doAssert rollbackJournal(path, journal).len == 0 and readFile(path) == original

    block editor_checks_the_open_file:
      for access in [faMapped, faUnmapped]:
        let path = tmp / ("editor-" & $access & ".sgy")
        let journal = path & ".edits.nif"
        let original = path & ".original"
        let replacement = path & ".replacement"
        let opts = OpenOptions(access: access)
        writeTinySegy(path, teAscii)
        var unchanged = openEditor(openSeismic(path, opts = opts))
        unchanged.close()
        for symbolic in [false, true]:
          var f = openSeismic(path, opts = opts)
          moveFile(path, original)
          if symbolic:
            createSymlink(original, path)
          else:
            createHardlink(original, path)
          var ed = openEditor(move f)
          doAssert ed.file.isOpen
          ed.close()
          removeFile(path)
          moveFile(original, path)
        removeFile(journal)

        writeTinySegy(replacement, teEbcdic)
        let bytes = readFile(replacement)
        doAssert bytes.len == getFileSize(path) and bytes != readFile(path)
        var f = openSeismic(path, opts = opts)
        moveFile(replacement, path)
        doAssertRaises(ValueError):
          discard openEditor(move f)
        doAssert not f.isOpen and not fileExists(journal)
        doAssert readFile(path) == bytes

    block geometry_checks_the_open_output:
      let src = tmp / "geometry-input.sgy"
      let dst = tmp / "geometry-output.sgy"
      let kept = tmp / "geometry-replacement.sgy"
      let g = SurveyGeometry(gridUnit: GridUnit(name: "feet", metres: 0.3048))
      writeTinySegy(src, teAscii)
      proc replaceOutput(dst, kept: string, bytes: ref string): Progress =
        proc(done, total: int64): bool =
          if done == total and total > 0 and bytes[].len == 0:
            try:
              for path in walkFiles(dst & ".*.tmp"):
                bytes[] = readFile(path)
                writeFile(kept, bytes[])
                createHardlink(kept, kept & ".link")
                moveFile(kept & ".link", path)
            except IOError, OSError:
              doAssert false, getCurrentExceptionMsg()
          true

      for convert in [false, true]:
        writeFile(dst, "previous output")
        let bytes = new string
        let progress = replaceOutput(dst, kept, bytes)
        let log =
          if convert:
            convertWithGeometry(src, dst, g, progress = progress)
          else:
            copyWithGeometry(src, dst, g, progress = progress).log
        doAssert log.isFatal and
          "was replaced by another file since it was opened" in $log, $log
        doAssert bytes[].len > 0 and readFile(kept) == bytes[]
        doAssert readFile(dst) == "previous output"

  sampleBlock segy_trace_and_binary_edits_and_rollback:
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let original = readBytes(path)
    var ed = openEditor(path)
    doAssert ed.journalPath == journal
    doAssert ed.setTraceField(5, "trace.sourceX", 1_700_000)
    doAssert ed.setTraceField(5, "trace.sourceX", 1_700_000) # a no-op writes nothing
    doAssert ed.setTraceField(7, "trace.groupStatic", -12)
    doAssert ed.setFileField("binary.jobId", 4242)
    doAssert ed.setTraceField(0, "trace.headerName", "ABC") # text, space padded
    doAssert ed.edits == 4 and ed.log.len == 0
    doAssert ed.file.index.segy.binary.jobId == 4242 # cached copy refreshed
    ed.close()
    let edited = readBytes(path)
    doAssert diffCount(original, edited) <= 4 + 2 + 4 + 8
    doAssert editLines(journal) == 4
    let d = readSegy(path)
    doAssert d.log.len == 0
    doAssert d.traces[5].header.sourceX == 1_700_000 and
      d.traces[7].header.groupStatic == -12
    doAssert d.file.binary.jobId == 4242 and
      d.traces[0].header.headerNameText == "ABC     "
    # Undo, twice (the second finds nothing to do), then redo.
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == original
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == original
    doAssert applyJournal(path, journal).len == 0
    doAssert readBytes(path) == edited

  sampleBlock refused_edits_change_nothing:
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let original = readBytes(path)
    var ed = openEditor(path)
    let refused = [
      ed.setTraceField(0, "trace.numSamples", 10), # structural
      ed.setFileField("binary.formatCode", 5), # structural
      ed.setFileField("binary.maxAddlTraceHeaders", 1), # structural, revision dependent
      ed.setTraceField(0, "trace.traceIdCode", 40000), # int16 overflow
      ed.setTraceField(0, "trace.sourceX", 1.5), # not an integer
      ed.setTraceField(0, "trace.sourceX", "east"), # text for a number
      ed.setTraceField(0, "trace.headerName", "TOO LONG!"), # 9 characters for 8
      ed.setTraceField(0, "trace.noSuchField", 1),
      ed.setTraceField(0, "sourceX", 1), # no block
      ed.setTraceField(0, "ext1.extSourceX", 1.0), # the trace has no Ext1
      ed.setTraceField(200, "trace.sourceX", 1), # no such trace
      ed.setFileField("binary.unassigned1", "x"), # raw bytes
      ed.setRecordField(0, "gh1.year", 1),
    ] # SEG-Y has no records
    for r in refused:
      doAssert not r
    doAssert ed.log.count(sevError) == refused.len and ed.edits == 0
    ed.close()
    doAssert readBytes(path) == original and editLines(journal) == 0

  sampleBlock segy_little_endian_and_ext1:
    let (path, journal) = fresh("Sweep0.sgy")
    var ed = openEditor(path)
    doAssert ed.setTraceField(0, "trace.sourceX", -123456)
    ed.close()
    doAssert readSegy(path).traces[0].header.sourceX == -123456
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == readBytes(exampleDir / "Sweep0.sgy")
    let p2 = tmp / "ext1.sgy"
    segyWithExt1(p2)
    if fileExists(p2 & ".edits.nif"):
      removeFile(p2 & ".edits.nif")
    var e2 = openEditor(p2)
    doAssert e2.file.len == 4
    doAssert e2.setTraceField(2, "ext1.extSourceX", 512300.25)
    doAssert e2.setTraceField(2, "ext1.extTraceSeqLine", 18_000_000_000'i64)
      # beyond 32 bits
    doAssert not e2.setTraceField(2, "ext1.numAddlTraceHeaders", 2)
    doAssert not e2.setTraceField(2, "ext1.extTraceSeqLine", -1)
    e2.close()
    let d = readSegy(p2)
    doAssert d.traces[2].ext1.extSourceX == 512300.25
    doAssert d.traces[2].ext1.extTraceSeqLine == 18_000_000_000'u64

  sampleBlock segd_rev2_edits:
    let (path, journal) = fresh("63.sgd")
    let original = readBytes(path)
    var ed = openEditor(path)
    doAssert ed.setTraceField(0, "ext1.receiverPointNumber", 2050) # 24-bit
    doAssert not ed.setTraceField(0, "ext1.receiverPointNumber", 9_000_000)
    doAssert ed.setTraceField(0, "trace.traceNumber", 77) # 4 BCD digits
    doAssert not ed.setTraceField(0, "trace.traceNumber", 12345)
    doAssert not ed.setTraceField(0, "trace.traceHeaderExtensions", 1) # structural
    doAssert ed.setRecordField(0, "gh1.year", 27) # 2 BCD digits
    doAssert not ed.setRecordField(0, "gh1.year", 100)
    doAssert not ed.setRecordField(0, "gh1.formatCode", 8048) # structural
    doAssert ed.setRecordField(0, "gh3.sourcePointNumber", 101.25) # i24.u16 fixed point
    doAssert not ed.setRecordField(0, "gh4.sourcePointNumber", 1.0)
      # no second source block
    doAssert not ed.setRecordField(1, "gh1.year", 1)
    doAssert ed.edits == 4 and ed.log.count(sevError) == 7
    doAssert ed.file.index.segdRecords[0].gh1.year == 27
    doAssert ed.file.index.segdRecords[0].sourceHeaders[0].sourcePointNumber == 101.25
    ed.close()
    let d = readSegd(path)
    doAssert d.log.len == readSegd(exampleDir / "63.sgd").log.len
    let t = d.records[0].traces[0]
    doAssert t.ext1.get.receiverPointNumber == 2050 and t.header.traceNumber == 77
    doAssert d.records[0].record.gh1.year == 27
    doAssert d.records[0].record.sourceHeaders[0].sourcePointNumber == 101.25
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == original

  sampleBlock segd_rev3_edits:
    let (path, journal) = fresh("inova_rev30_5traces.sgd")
    var ed = openEditor(path)
    doAssert ed.setTraceField(4, "ext1.receiverLineNumber", 1234) # Rev 3 layout
    doAssert ed.setTraceField(4, "ext1.sensorMoving", 1) # a Rev 3-only field
    doAssert not ed.setTraceField(4, "ext1.numSamples", 10) # structural
    doAssert not ed.setRecordField(0, "gh3.timeZero", 0) # Rev 3 blocks are not editable
    ed.close()
    let d = readSegd(path)
    doAssert d.log.len == 0
    doAssert d.records[0].traces[4].ext1Rev3.get.receiverLineNumber == 1234
    doAssert d.records[0].traces[4].ext1Rev3.get.sensorMoving == 1
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == readBytes(exampleDir / "inova_rev30_5traces.sgd")

  sampleBlock journal_conflicts_crashes_and_damage:
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let original = readBytes(path)
    var ed = openEditor(path)
    doAssert ed.setTraceField(1, "trace.sourceX", 11)
    doAssert ed.setTraceField(2, "trace.sourceX", 22)
    let at1 = int(ed.file.index.entries[1].offset + 72)
    let at2 = ed.file.index.entries[2].offset + 72
    ed.close()
    # Someone else changes trace 2's bytes: that edit is a conflict and stays.
    block:
      var f = open(path, fmReadWriteExisting)
      f.setFilePos(at2 + 3)
      f.write('\x63')
      f.close()
    # A crash left a cut-short line, and garbage follows.
    block:
      var f = open(journal, fmAppend)
      f.write("(edit 3816 \"00\" \"0")
      f.write("\n(edit nonsense)\n")
      f.close()
    let conflicted = readBytes(path)
    let log = rollbackJournal(path, journal)
    doAssert log.count(sevError) == 3, $log.len # two malformed lines, one conflict
    # Trace 1 restored; everything else, trace 2 included, as it was.
    var want = conflicted
    for k in 0 .. 3:
      want[at1 + k] = original[at1 + k]
    doAssert readBytes(path) == want
    # An entry journaled before a crash, never written: rollback skips it.
    let (p2, j2) = fresh("Sweep0.sgy")
    writeFile(j2, "(edit 3600 \"aaaa\" \"bbbb\" \"x\")\n")
    let before = readBytes(p2)
    var b = before
    b[3600] = 0xAA
    b[3601] = 0xAA
    var s = newString(b.len)
    for i, c in b:
      s[i] = char(c)
    writeFile(p2, s)
    doAssert rollbackJournal(p2, j2).len == 0 and readBytes(p2) == b
    doAssert applyJournal(p2, j2).len == 0 and readBytes(p2)[3600] == 0xBB
    # A missing journal is a fatal diagnostic, not an exception.
    doAssert rollbackJournal(p2, tmp / "nope.nif").isFatal

  sampleBlock edit_through_the_mapped_index:
    # Values written through the editor are what range reads see next.
    let (path, _) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    var ed = openEditor(path)
    doAssert ed.setTraceField(3, "trace.sourceY", 99)
    let t = ed.file.readTraces(3 .. 3)
    doAssert t.shape == [1, 2001]
    ed.close()

  sampleBlock journal_is_the_file:
    let (path, _) = fresh("Sweep0.sgy")
    doAssertRaises(ValueError):
      discard openEditor(path, path)

  sampleBlock current_fields_raise_like_the_reads:
    let (path, _) = fresh("Sweep0.sgy")
    var ed = openEditor(path)
    ed.beginBatch()
    doAssert ed.setTraceField(0, "trace.groupX", 77)
    doAssert ed.currentTraceField(0, "trace.groupX").intVal == 77 # the batched edit
    doAssertRaises(ValueError):
      discard ed.currentTraceField(0, "trace.nope")
    doAssertRaises(ValueError):
      discard ed.currentRecordField(0, "gh1.year")
    doAssert ed.endBatch()
    ed.close()

  when defined(linux):
    block failed_sync_after_a_full_batch:
      let path = tmp / "full-then-failed.sgy"
      let journal = path & ".edits.nif"
      copyFile(demoDir() / "survey.sgy", path)
      let original = readFile(path)
      var ed = openEditor(openSeismic(path, keys = true))
      ed.beginBatch()
      for i in 0 ..< 4095:
        doAssert ed.setTraceField(i mod 95, "trace.delayRecordingTime", 1 + i div 95)
      doAssert ed.setTraceField(95, "trace.delayRecordingTime", 42)
      failJournal(journal)
      doAssert ed.setTraceField(95, "trace.delayRecordingTime", 43)
      doAssert not ed.endBatch()
      doAssert ed.file.traceField(95, "trace.delayRecordingTime").intVal == 42
      let landedKey = ed.file.traceKeys(95).t0Ms
      doAssert not ed.setTraceField(95, "trace.delayRecordingTime", 44)
      # /dev/full fails even the first byte. Model a complete entry left in
      # the journal when the failed sync could not cut it back.
      let at = ed.file.traceEntry(95).offset + 109 # low byte of the delay (big endian)
      doAssert readFile(path)[int(at)] == char(42)
      var j = open(journal, fmAppend)
      j.writeLine("(edit " & $at & " \"2a\" \"2b\" \"refused delay\")")
      j.close()
      doAssert ed.rollbackJournal().len == 0, "a dead journal still permits undo"
      doAssert readFile(path) == original and ed.file.traceKeys(95).t0Ms == 0
      let redo = ed.applyJournal()
      doAssert redo.isFatal and "could not be cut back" in $redo,
        "redo of a dead journal must report a fatal error"
      doAssert readFile(path) == original, "redo wrote bytes with a dead journal"
      doAssert landedKey == 42,
        "a failed sync lost the full batch's stored delay: " & $landedKey
      ed.close()

    sampleBlock journal_sync_failure_refuses_the_edit:
      # The map is written only after its journal entry is on disk: when the
      # journal cannot be written or synced, the edit is refused (false and an
      # error in `log`), never raised, and the file keeps its bytes. /dev/full
      # cannot be truncated either, so the refused entries cannot be cut from
      # the journal: the editor then refuses every further edit.
      let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
      let original = readBytes(path)
      var ed = openEditor(path)
      let before = ed.file.traceField(3, "trace.groupX")
      failJournal(journal)
      ed.beginBatch()
      doAssert ed.setTraceField(3, "trace.groupX", 4242) # journaled in memory only
      doAssert not ed.endBatch() # the sync fails: nothing written
      doAssert ed.file.traceField(3, "trace.groupX") == before and ed.edits == 0
      doAssert ed.log.count(sevError) == 2 and "cut back" in ed.log[0].msg and
        "cannot be synced" in ed.log[1].msg
      doAssert not ed.setTraceField(3, "trace.groupX", 4343) # refused at once
      doAssert ed.file.traceField(3, "trace.groupX") == before and ed.edits == 0
      doAssert ed.log.count(sevError) == 3 and "cut back" in ed.log[2].msg
      doAssert not ed.setFileField("binary.jobId", 5)
      ed.close()
      doAssert readBytes(path) == original and editLines(journal) == 0

    sampleBlock failed_entries_are_cut_from_the_journal:
      # A batch whose journal write fails part-way (the disk fills up) leaves
      # no entry behind: `applyJournal` must not redo refused edits.
      let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
      let original = readBytes(path)
      var ed = openEditor(path)
      let session = getFileSize(journal)
      signal(SIGXFSZ, SIG_IGN)
      limitFileSize(int(session) + 20) # room for part of an entry
      try:
        ed.beginBatch()
        for t in 0 .. 9:
          doAssert ed.setTraceField(t, "trace.groupX", 5000 + t)
        doAssert not ed.endBatch() and ed.edits == 0
        doAssert getFileSize(journal) == session # the partial write was cut off
        doAssert not ed.setTraceField(0, "trace.groupY", 123456789)
          # the journal still fails
        doAssert getFileSize(journal) == session
      finally:
        limitFileSize(-1)
      doAssert ed.setTraceField(0, "trace.groupY", 7) and ed.edits == 1
        # the journal works again
      ed.beginBatch()
      doAssert ed.setTraceField(1, "trace.groupY", 8)
      ed.close()
      doAssert editLines(journal) == 2
      doAssert diffCount(readBytes(path), original) > 0
      doAssert rollbackJournal(path, journal).len == 0 and readBytes(path) == original

    sampleBlock close_raises_when_the_last_batch_is_lost:
      let (path, journal) = fresh("Sweep0.sgy")
      let original = readBytes(path)
      var ed = openEditor(path)
      ed.beginBatch()
      doAssert ed.setTraceField(0, "trace.groupX", 77)
      failJournal(journal)
      doAssertRaises(IOError):
        ed.close()
      doAssert readBytes(path) == original and editLines(journal) == 0

    sampleBlock current_field_needs_no_sync:
      # Since 13.2 a batch's pending edits are read without a sync, so a
      # journal that fails shows only when the batch ends.
      let (path, journal) = fresh("Sweep0.sgy")
      let original = readBytes(path)
      var ed = openEditor(path)
      ed.beginBatch()
      doAssert ed.setTraceField(0, "trace.groupX", 77)
      failJournal(journal)
      doAssert ed.currentTraceField(0, "trace.groupX").intVal == 77
      doAssertRaises(IOError):
        ed.close()
      doAssert ed.edits == 0 and readBytes(path) == original

  sampleBlock batch_edits_several_fields_of_one_header_without_a_flush:
    # Task 13.2 (review R2-2): a second field of a header with a pending edit
    # used to flush the batch (one fsync per trace). The edit now decodes the
    # header with the pending bytes laid over it, so nothing reaches the map
    # before `endBatch`, and the journal still holds every step.
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let orig = readBytes(path)
    var ed = openEditor(path, journal)
    let n = ed.file.len
    let x0 = ed.file.traceField(0, "trace.sourceX").intVal
    ed.beginBatch()
    for i in 0 ..< n:
      doAssert ed.setTraceField(i, "trace.sourceX", 1000 + i)
      doAssert ed.setTraceField(i, "trace.sourceY", 2000 + i)
      doAssert ed.setTraceField(i, "trace.sourceX", 3000 + i) # the same field again
      doAssert ed.currentTraceField(i, "trace.sourceX").intVal == 3000 + i
    # Not flushed: the map still holds the original values.
    doAssert ed.file.traceField(0, "trace.sourceX").intVal == x0
    doAssert ed.file.traceField(n - 1, "trace.sourceY").intVal != 2000 + n - 1 or n == 0
    doAssert ed.endBatch()
    for i in 0 ..< n:
      doAssert ed.file.traceField(i, "trace.sourceX").intVal == 3000 + i
      doAssert ed.file.traceField(i, "trace.sourceY").intVal == 2000 + i
    ed.close()
    doAssert editLines(journal) == 3 * n
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == orig

  sampleBlock editor_from_an_open_file:
    # 14.3c: the editor takes over the open file and its index (no second
    # open or walk); journal, rollback and refusals as `openEditor(path)`.
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let orig = readBytes(path)
    var f = openSeismic(path, keys = true)
    let n = f.len
    let entries = f.index.entries
    var ed = openEditor(move f)
    doAssert not f.isOpen # moved into the editor
    doAssert ed.journalPath == journal and fileExists(journal)
    doAssert ed.file.isOpen and ed.file.len == n and ed.file.hasKeys
    doAssert ed.file.index.entries == entries
    doAssert ed.setTraceField(5, "trace.sourceX", 1_700_000)
    doAssert ed.setFileField("binary.jobId", 4242)
    doAssert ed.file.traceField(5, "trace.sourceX").intVal == 1_700_000
    doAssert ed.file.index.segy.binary.jobId == 4242 # cached header refreshed
    ed.close()
    doAssert not ed.file.isOpen and editLines(journal) == 2
    var g = openSeismic(path)
    doAssert g.traceField(5, "trace.sourceX").intVal == 1_700_000
    g.close()
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == orig

  sampleBlock editor_from_an_open_file_released:
    # `release` hands the file back, still mapped and as edited.
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let orig = readBytes(path)
    var ed = openEditor(openSeismic(path), journal)
    ed.beginBatch()
    doAssert ed.setTraceField(3, "trace.groupStatic", -12)
    var f = release(move ed)
    doAssert f.isOpen and f.traceField(3, "trace.groupStatic").intVal == -12
    doAssert editLines(journal) == 1
    # Edit again from the released file: a fresh session in the same journal.
    var ed2 = openEditor(move f, journal)
    doAssert ed2.setTraceField(4, "trace.groupStatic", -13)
    ed2.close()
    doAssert editLines(journal) == 2
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == orig

  sampleBlock editor_from_an_open_file_refusals:
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let orig = readBytes(path)
    var closed = openSeismic(path)
    closed.close()
    doAssertRaises(ValueError):
      discard openEditor(move closed)
    doAssertRaises(ValueError):
      discard openEditor(openSeismic(path), path) # journal is the file
    # A file that changed size since it was opened: its index would be stale.
    var f = openSeismic(path)
    block:
      let h = open(path, fmAppend)
      h.write("x")
      h.close()
    doAssertRaises(ValueError):
      discard openEditor(move f)
    doAssert not fileExists(journal), "nothing opened on a refusal"
    doAssert readBytes(path)[0 ..< orig.len] == orig

  sampleBlock editor_from_a_file_with_a_running_prefetcher:
    # The prefetcher pins the old read-only map and the index tables it reads;
    # the editor maps anew and works on copies, so closing the editor first
    # leaves the prefetcher reading valid memory.
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let orig = readBytes(path)
    var f = openSeismic(path)
    let all = f.readTraces(0 ..< f.len)
    var p = newPrefetcher[float32](f, 0 ..< f.len, chunkTraces = 7, depth = 2)
    proc editAndDrop(f: sink SeismicFile, journal: string) =
      # The editor, its file and that file's index tables go at the return.
      var ed = openEditor(f, journal)
      doAssert ed.setTraceField(0, "trace.sourceX", 1_700_000)
        # headers only: samples unchanged
      ed.close()

    doAssert f.len > 3 * 7, "the worker still decodes after the editor is gone"
    editAndDrop(move f, journal)
    var c: PrefetchChunk[float32]
    var expect = 0
    while p.next(c):
      doAssert c.first == expect and c.failed == 0
      doAssert c.samples == all[c.first ..< c.first + c.count, _]
      expect += c.count
    doAssert expect == all.shape[0]
    p.close()
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == orig

  # Phase 6 review (prefetch and edit).

  block p6_b1_edits_refused_on_files_that_are_not_seismic:
    writeFile(tmp / "junk.bin", repeat('\xEE', 8000))
    if fileExists(tmp / "junk.bin.edits.nif"):
      removeFile(tmp / "junk.bin.edits.nif")
    var ed = openEditor(tmp / "junk.bin")
    doAssert not ed.setFileField("binary.jobId", 5)
    doAssert not ed.setTraceField(0, "trace.sourceX", 5)
    ed.close()
    doAssert readFile(tmp / "junk.bin") == repeat('\xEE', 8000)

  sampleBlock p6_b2_repeated_rollback_with_overlapping_spans:
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let original = readBytes(path)
    var ed = openEditor(path)
    doAssert ed.setTraceField(3, "trace.sourceX", 0x0100_0001) # 4 bytes change
    doAssert ed.setTraceField(3, "trace.sourceX", 1) # then only 1 byte
    ed.close()
    let edited = readBytes(path)
    for _ in 1 .. 2:
      doAssert rollbackJournal(path, journal).len == 0
      doAssert readBytes(path) == original
    for _ in 1 .. 2:
      doAssert applyJournal(path, journal).len == 0
      doAssert readBytes(path) == edited

  sampleBlock p6_b3_field_edited_twice_has_no_spurious_conflicts:
    let (path, journal) = fresh("BO_3D-Inglewood_rev21_v7.sgy")
    let original = readBytes(path)
    var ed = openEditor(path)
    doAssert ed.setTraceField(5, "trace.sourceX", 111)
    doAssert ed.setTraceField(5, "trace.sourceX", 222)
    ed.close()
    let edited = readBytes(path)
    doAssert rollbackJournal(path, journal).len == 0 and
      rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == original
    doAssert applyJournal(path, journal).len == 0 and
      applyJournal(path, journal).len == 0
    doAssert readBytes(path) == edited

  sampleBlock p6_b4_hostile_journals_stay_bounded:
    let j = tmp / "hostile.nif"
    block:
      var f = open(j, fmWrite)
      for _ in 0 ..< 8:
        f.write repeat('a', 1 shl 20)
        # 8 MB, no newline
      f.write "\n"
      for _ in 0 ..< 1000:
        f.write "x\n"
      f.close()
    var log: DiagLog
    doAssert readJournal(j, log).len == 0
    doAssert log.count(sevError) == 5 and log.count(sevInfo) == 1 # 1001 malformed lines
    # A conflict-ridden journal is capped too.
    let (path, _) = fresh("Sweep0.sgy")
    var lines = ""
    for k in 0 ..< 50:
      lines.add "(edit " & $(4000 + 4 * k) & " \"abab\" \"cdcd\" \"x\")\n"
    writeFile(j, lines)
    let r = rollbackJournal(path, j)
    doAssert r.count(sevError) == 5 and r.count(sevInfo) == 1

  sampleBlock p6_b5_huge_general_header_numbers_are_refused:
    let (path, _) = fresh("63.sgd")
    var ed = openEditor(path)
    var raised = false
    try:
      doAssert not ed.setRecordField(0, "gh99999999999999999999.sourceSetNumber", 1)
      doAssert not ed.setRecordField(0, "gh0003x.sourceSetNumber", 1)
    except CatchableError:
      raised = true
    doAssert not raised
    ed.close()

  block interrupted_edit_over_or_beside_an_earlier_one:
    # A crash can leave the file at any state between two edits: the journal
    # must undo and redo from each, also when the spans overlap or abut.
    let src = sampleOr("BO_3D-Inglewood_rev21_v7.sgy")
    for scenario in ["twice", "adjacent", "overlapping"]:
      let path = tmp / ("chain_" & scenario & ".sgy")
      let journal = path & ".edits.nif"
      copyFile(src, path)
      if fileExists(journal):
        removeFile(journal)
      let original = readBytes(path)
      var ed = openEditor(path)
      let at = ed.file.index.entries[5].offset
      doAssert ed.setTraceField(5, "trace.sourceX", 0x11223344) # bytes 73-76
      case scenario
      of "twice":
        doAssert ed.setTraceField(5, "trace.sourceX", 0x55667788)
      of "adjacent":
        # bytes 77-80
        doAssert ed.setTraceField(5, "trace.sourceY", 0x55667788)
      else:
        # Three spans, each sharing bytes with the next only.
        doAssert ed.writeBytes(
          at + 74,
          [0xA1'u8, 0xA2, 0xA3, 0xA4],
          "bytes 75-78",
          Location(file: path, trace: 5),
        )
        doAssert ed.setTraceField(5, "trace.sourceY", 0x55667788)
      ed.close()
      let states = chainStates(path, journal, original)
      doAssert states[^1] == readBytes(path)
      for k, state in states:
        for undo in [true, false]:
          writeAt(path, at, state.toOpenArray(int(at), int(at) + 239))
          let log =
            if undo:
              rollbackJournal(path, journal)
            else:
              applyJournal(path, journal)
          doAssert log.len == 0, scenario & " at state " & $k & ": " & $log
          doAssert readBytes(path) == (if undo: states[0] else: states[^1]),
            scenario & " at state " & $k
      # Bytes of no state of the chain are still a conflict, left alone.
      var odd = states[1]
      odd[int(at) + 73] = odd[int(at) + 73] xor 0xFF
      writeAt(path, at, odd.toOpenArray(int(at), int(at) + 239))
      let log = rollbackJournal(path, journal)
      doAssert log.count(sevError) == 1 and
        readBytes(path)[int(at) + 72 .. int(at) + 75] ==
        odd[int(at) + 72 .. int(at) + 75], scenario
      # The same on the editor's own map.
      var ed2 = openEditor(path, tmp / "chain_other.nif", access = faMapped)
        # the map itself
      let mem = ed2.file.unsafeMemory
      for undo in [true, false]:
        copyMem(addr mem[at], addr states[1][int(at)], 240)
        let log =
          if undo:
            rollbackJournal(path, journal)
          else:
            applyJournal(path, journal)
        doAssert log.len == 0, scenario & ": " & $log
        let want =
          if undo:
            states[0]
          else:
            states[^1]
        doAssert equalMem(addr mem[0], addr want[0], want.len), scenario
      ed2.close()

  block current_fields_read_through_an_editor_that_is_not_var:
    let path = tmp / "peek.sgy"
    copyFile(sampleOr("BO_3D-Inglewood_rev21_v7.sgy"), path)
    if fileExists(path & ".edits.nif"):
      removeFile(path & ".edits.nif")
    proc peek(ed: HeaderEditor): (int64, int64) =
      # Compiles only when the readers take the editor by value.
      (
        ed.currentTraceField(3, "trace.groupStatic").intVal,
        ed.currentFileField("binary.jobId").intVal,
      )

    var ed = openEditor(path)
    ed.beginBatch()
    doAssert ed.setTraceField(3, "trace.groupStatic", -7) and
      ed.setFileField("binary.jobId", 77)
    doAssert peek(ed) == (-7'i64, 77'i64)
    doAssert ed.endBatch()
    ed.close()

  block refused_edits_do_not_grow_the_log_without_bound:
    # A script that keeps trying a refused edit (here a structural field of
    # every "trace") gets false each time; the log holds the first 1000
    # refusals and counts the rest.
    let path = tmp / "refused.sgy"
    copyFile(sampleOr("BO_3D-Inglewood_rev21_v7.sgy"), path)
    if fileExists(path & ".edits.nif"):
      removeFile(path & ".edits.nif")
    let original = readBytes(path)
    var ed = openEditor(path)
    for i in 0 ..< 3000:
      doAssert not ed.setTraceField(i mod 4, "trace.numSamples", 5)
    doAssert not ed.setTraceField(0, "trace.nope", 5)
    doAssert ed.log.count(sevError) == 1000 and ed.log.count(sevInfo) == 1, $ed.log.len
    doAssert ed.setTraceField(0, "trace.groupStatic", 3) and ed.edits == 1 # edits go on
    ed.close()
    doAssert ed.log.len == 1002 and
      ed.log.has("2001 refused edits were not logged", sevInfo)
    doAssert rollbackJournal(path, path & ".edits.nif").len == 0 and
      readBytes(path) == original

  # Seen fail first with the write skipped (replaceTextHeader returned true and
  # changed nothing): the read-back text and the 3200-byte window stayed the
  # old header.
  block replace_text_header_ebcdic_ascii_label_and_undo:
    let lines = ["C 1 replaced textual header", "second line"]
    let path = tmp / "text_ebcdic.sgy"
    writeTinySegy(path, teEbcdic)
    let journal = path & ".edits.nif"
    if fileExists(journal):
      removeFile(journal)
    let original = readBytes(path)
    let at = textOffset(path)
    doAssert at == 0
    var ed = openEditor(path)
    doAssert ed.replaceTextHeader(lines)
    doAssert "replaced textual header" in ed.file.textHeader
    doAssert ed.edits == 1
    doAssert ed.rollbackJournal().len == 0
    doAssert "replaced textual header" notin ed.file.textHeader
    doAssert ed.applyJournal().len == 0
    doAssert "replaced textual header" in ed.file.textHeader
    ed.close()
    let edited = readBytes(path)
    assertOutside(original, edited, at, TextHeaderSize)
    doAssert edited[at ..< at + TextHeaderSize] ==
      encodeText(paddedCards(lines), teEbcdic)
    doAssert editLines(journal) == 1
    var f = openSeismic(path)
    let got = f.textHeader.split('\n')
    doAssert got.len == CardCount
    doAssert got[0] == lines[0] & repeat(' ', CardWidth - lines[0].len)
    doAssert got[1] == lines[1] & repeat(' ', CardWidth - lines[1].len)
    doAssert got[2] == repeat(' ', CardWidth)
    doAssert got[38] == repeat(' ', CardWidth) and got[39] == repeat(' ', CardWidth)
    doAssert f.fileField("binary.jobId").intVal == 77
    doAssert "keep-me-stanza" in f.extendedTextHeaders[0]
    doAssert f.traceField(0, "trace.fieldRecord").intVal == 9
    f.close()
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == original

    let ascii = tmp / "text_ascii.sgy"
    writeTinySegy(ascii, teAscii)
    let aj = ascii & ".edits.nif"
    if fileExists(aj):
      removeFile(aj)
    let a0 = readBytes(ascii)
    doAssert a0[0] == byte('C')
    var ea = openEditor(ascii)
    doAssert ea.replaceTextHeader(lines) # keeps the file's ASCII
    ea.close()
    let a1 = readBytes(ascii)
    assertOutside(a0, a1, 0, TextHeaderSize)
    doAssert a1[0 ..< TextHeaderSize] == encodeText(paddedCards(lines), teAscii)
    var fa = openSeismic(ascii)
    doAssert fa.textHeader.split('\n')[0].startsWith(lines[0])
    fa.close()

    let forced = tmp / "text_forced.sgy"
    writeTinySegy(forced, teEbcdic)
    let fj = forced & ".edits.nif"
    if fileExists(fj):
      removeFile(fj)
    let f0 = readBytes(forced)
    var ef = openEditor(forced)
    doAssert ef.replaceTextHeader(["C 1 ascii forced"], some(teAscii))
    ef.close()
    let f1 = readBytes(forced)
    assertOutside(f0, f1, 0, TextHeaderSize)
    doAssert f1[0] == byte('C')
    var ff = openSeismic(forced)
    doAssert ff.textHeader.split('\n')[0].startsWith("C 1 ascii forced")
    ff.close()

    let labelled = tmp / "text_label.sgy"
    writeTinySegy(labelled, teEbcdic, label = true)
    let lj = labelled & ".edits.nif"
    if fileExists(lj):
      removeFile(lj)
    let l0 = readBytes(labelled)
    let lat = textOffset(labelled)
    doAssert lat == TapeLabelSize
    var el = openEditor(labelled)
    doAssert el.replaceTextHeader(lines)
    el.close()
    let l1 = readBytes(labelled)
    assertOutside(l0, l1, lat, TextHeaderSize)
    doAssert l1[lat ..< lat + TextHeaderSize] == encodeText(
      paddedCards(lines), teEbcdic
    )
    var fl = openSeismic(labelled)
    doAssert fl.textHeader.split('\n')[0].startsWith(lines[0])
    doAssert fl.index.segy.tapeLabel.len == TapeLabelSize
    fl.close()

    var full = newSeq[string](CardCount)
    for i in 0 ..< CardCount:
      full[i] = alignLeft($i, CardWidth)
    let wide = tmp / "text_full.sgy"
    writeTinySegy(wide, teAscii)
    var ew = openEditor(wide)
    doAssert ew.replaceTextHeader(full)
    doAssert ew.file.textHeader.split('\n')[39] == full[39]
    ew.close()

  # Seen fail first with the tape-label check absent: replaceTextHeader
  # returned true instead of raising ValueError.
  block replace_text_header_rejects_tape_label:
    let path = tmp / "text_label_collision.sgy"
    writeTinySegy(path, teAscii)
    let journal = path & ".edits.nif"
    let original = readBytes(path)
    let lines =
      ["1   SY rest of card one", repeat(' ', TapeLabelSize - CardWidth) & "C"]
    let expected =
      "line 1 should start with C: as written, " &
      "this header would be taken for a tape label"
    var ed = openEditor(path)
    let originalJournal = readFile(journal)
    for enc in [none(TextEncoding), some(teAscii)]:
      var message = ""
      try:
        discard ed.replaceTextHeader(lines, enc)
      except ValueError as e:
        message = e.msg
      doAssert message == expected,
        "expected tape-label ValueError, got " & repr(message)
      doAssert readBytes(path) == original
      doAssert readFile(journal) == originalJournal
      doAssert ed.edits == 0
    ed.close()

    let labelled = tmp / "text_after_label.sgy"
    writeTinySegy(labelled, teAscii, label = true)
    let before = readBytes(labelled)
    var el = openEditor(labelled)
    doAssert el.replaceTextHeader(lines)
    el.close()
    let after = readBytes(labelled)
    assertOutside(before, after, TapeLabelSize, TextHeaderSize)
    var f = openSeismic(labelled)
    doAssert f.index.segy.tapeLabel == before[0 ..< TapeLabelSize]
    doAssert f.index.segy.text.card(1).startsWith(lines[0])
    f.close()

  block replace_text_header_rejects_bad_lines_and_other_kinds:
    let path = tmp / "text_reject.sgy"
    writeTinySegy(path, teEbcdic)
    let journal = path & ".edits.nif"
    if fileExists(journal):
      removeFile(journal)
    let original = readBytes(path)
    var ed = openEditor(path)
    var many = newSeq[string](CardCount + 1)
    doAssertRaises(ValueError):
      discard ed.replaceTextHeader(many)
    doAssertRaises(ValueError):
      discard ed.replaceTextHeader([repeat('x', CardWidth + 1)])
    ed.close()
    doAssert readBytes(path) == original
    doAssert editLines(journal) == 0
    ed = openEditor(path)
    doAssert ed.replaceTextHeader([repeat('y', CardWidth)])
    ed.close()
    doAssert editLines(journal) == 1
    doAssert readBytes(path) != original
    doAssert rollbackJournal(path, journal).len == 0
    doAssert readBytes(path) == original

    let seg2 = tmp / "text_seg2.sg2"
    copyFile(demoDir() / "line.sg2", seg2)
    let sj = seg2 & ".edits.nif"
    if fileExists(sj):
      removeFile(sj)
    let s0 = readBytes(seg2)
    var es = openEditor(seg2)
    doAssert not es.replaceTextHeader(["C 1 no"])
    doAssert es.log.has("not a SEG-Y file", sevError)
    es.close()
    doAssert readBytes(seg2) == s0
    doAssert editLines(sj) == 0

  when defined(linux):
    block replace_text_header_batched_write_miss_returns_false:
      # Seen fail first with the unwritten check skipped: replaceTextHeader
      # returned true and installed the new text though pwrite failed and the
      # file was unchanged.
      let path = tmp / "text_unwritten.sgy"
      writeTinySegy(path, teEbcdic)
      let journal = path & ".edits.nif"
      if fileExists(journal):
        removeFile(journal)
      let original = readBytes(path)
      var ed = openEditor(path, access = faUnmapped)
      doAssert ed.file.access == faUnmapped
      let oldText = ed.file.textHeader
      ed.beginBatch()
      doAssert ed.setTraceField(0, "trace.groupStatic", -3)
      failFile(path)
      doAssert not ed.replaceTextHeader(["C 1 should not stick"]), $ed.log
      doAssert ed.file.textHeader == oldText
      doAssert "should not stick" notin ed.file.textHeader
      doAssert readBytes(path) == original
      doAssert ed.log.has("did not reach the file", sevError), $ed.log
      doAssertRaises(IOError):
        ed.close()

  block replace_text_header_rejects_an_encoding_the_reader_would_not_detect:
    # Seen fail first with the detection check skipped: the forced calls
    # returned true and wrote the header (file and journal changed).
    proc expectReject(
        path: string, line: string, enc: Option[TextEncoding], written, readBack: string
    ) =
      let journal = path & ".edits.nif"
      if fileExists(journal):
        removeFile(journal)
      let original = readBytes(path)
      var ed = openEditor(path)
      var msg = ""
      try:
        discard ed.replaceTextHeader([line], enc)
        doAssert false, "expected ValueError"
      except ValueError as e:
        msg = e.msg
      doAssert ("written as " & written) in msg and ("read back as " & readBack) in msg,
        msg
      ed.close()
      doAssert readBytes(path) == original
      doAssert editLines(journal) == 0

    let ebcdic = tmp / "text_detect_ebcdic.sgy"
    writeTinySegy(ebcdic, teEbcdic)
    expectReject(ebcdic, $char(0xE4), some(teEbcdic), "EBCDIC", "ASCII")
    expectReject(ebcdic, $char(0xE4), none(TextEncoding), "EBCDIC", "ASCII")

    let ascii = tmp / "text_detect_ascii.sgy"
    writeTinySegy(ascii, teAscii)
    expectReject(ascii, $char(0xC3), some(teAscii), "ASCII", "EBCDIC")

    proc roundTrip(encoding: TextEncoding) =
      let path = tmp / ("text_round_" & $encoding & ".sgy")
      writeTinySegy(path, encoding)
      let journal = path & ".edits.nif"
      if fileExists(journal):
        removeFile(journal)
      let lines = ["C 1 replaced textual header"]
      var ed = openEditor(path)
      doAssert ed.replaceTextHeader(lines)
      doAssert "replaced textual header" in ed.file.textHeader
      doAssert ed.rollbackJournal().len == 0
      doAssert "replaced textual header" notin ed.file.textHeader
      doAssert ed.applyJournal().len == 0
      doAssert "replaced textual header" in ed.file.textHeader
      ed.close()
      var f = openSeismic(path)
      doAssert f.textHeader.split('\n')[0].startsWith(lines[0])
      doAssert f.index.segy.text.encoding == encoding
      f.close()

    roundTrip(teEbcdic)
    roundTrip(teAscii)

  block replace_text_header_rejects_control_characters:
    let path = tmp / "text_control.sgy"
    writeTinySegy(path, teEbcdic)
    let journal = path & ".edits.nif"
    if fileExists(journal):
      removeFile(journal)
    let original = readBytes(path)
    var ed = openEditor(path)
    for bad in ["\n", "\r", "\t", "\0"]:
      var raised = false
      try:
        discard ed.replaceTextHeader(["C 1 ok", "C 2 " & bad])
      except ValueError as e:
        raised = true
        doAssert "line 2" in e.msg, e.msg
      doAssert raised, "expected ValueError"
      doAssert readBytes(path) == original
      doAssert editLines(journal) == 0
    ed.close()

when isMainModule:
  main()
