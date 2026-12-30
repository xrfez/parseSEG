## Header export and import as NIF.
##
## `exportHeaders` streams every named header field of a file to a NIF
## document, optionally with each block's raw bytes (hex) for a lossless
## record. `importHeaders` reads such a document back as a *patch*: each field
## is compared with the file, and only the changed ones are written, through
## the journaled in-place editor (`model/edit`), into the file itself or into
## a copy. Edits are size-preserving field edits, so samples never move.
##
## Document layout (field names as in `model/headerfields`):
##
## ```
## (.nif27)
## (headers
##  (standard segy) (traces 200) (records 0)
##  (file (block binary (f formatCode 1) (f sampleInterval 2000) ... (raw "0001...")))
##  (record 0 (block gh1 (f fileNumber 63) ...) (block gh3 ...))          ; SEG-D
##  (trace 0 (block trace (f sourceX 1704188) ...) (block ext1 ...) (raw "...")))
## ```
##
## SEG-2 files have a `file` block (the File Descriptor Block) and a `trace`
## block per trace: their fixed fields as `(f ...)`, then each keyword
## string, in file order, as `(s "KEYWORD" "value")`. A block's `(raw ...)`
## holds the whole descriptor block, strings included. String entries are
## not imported: SEG-2 headers cannot be edited in place (the editor refuses
## them, since a string edit changes the block's size).
##
## Values are integer, float (`(nan)`, `(inf)`, `(neginf)` for the special
## ones) or string literals; strings escape `"`, `\`, control and non-ASCII
## bytes as `\HH`. A trace's `(raw ...)` holds all its header bytes; raw bytes
## are informational and are not imported.
##
## `writeHeaderPatch` writes a change set (a viewer's edits, `HeaderChange`s
## from `initHeaderChange`) in the same layout, for `importHeaders`.
##
## Both directions stream: export writes through a buffer, import reads the
## document with a small strict tokenizer (documents are untrusted input; it
## bounds nesting, strings and numbers and only raises `SegFormatError`) and
## applies each entry as it is read, so the last entry for a field wins.
## Memory does not grow with the file or the document.

import std/[os, strutils, math, options, importutils]
import ../common/[errors, diagnostics, niftext, progress]
import ../segd/reader as segdreader
from ../seg2/reader import Seg2String, fileBlockSize
import ./[traceindex, headerfields, edit]
import ../private/[fieldaccess, progressticker, readcache]
import ../private/sharedfile
from ../private/mapguard import StopCause, scNone, scShrink

type
  HeaderChange* = object
    ## One field the import changes (or, in a dry run, would change).
    scope*: HeaderScope ## The file, a record or a trace.
    index*: int ## Record or trace index (0 for the file).
    name*: string ## `<block>.<field>`.
    old*, new*: FieldValue
      ## The file's value and the one to write; `old` is unset in a change
      ## from `initHeaderChange`.

  ImportOptions* = object
    ## Options for applying or previewing a header patch with `importHeaders`.
    outPath*: string ## Edit a copy made here instead of the file itself.
    journal*: string ## Journal path; default `<target>.edits.nif`.
    dryRun*: bool ## Only list the changes.
    force*: bool ## Apply a document made from another file.
    onChange*: proc(c: HeaderChange) {.closure, gcsafe, raises: [CatchableError].}
      ## Called for each change the editor accepts (in a dry run: finds).
      ## It must be gcsafe: capture a parameter or a local `ref`, not a global.
      ## An exception it raises stops the import as a fatal diagnostic.
      ## Accepted edits reach the file after their journal entries are
      ## synced; an edit a failed sync or a stop drops, or whose write does
      ## not reach the file, is reported in the log and counted in
      ## `ImportResult.refused`, not `applied`.

  ImportResult* = object
    ## Counts of applied and refused fields, and diagnostics from `importHeaders`.
    applied*: int ## Fields that reached the file (dry run: would); see `importHeaders`.
    refused*: int ## Fields refused, dropped or not written, each once (see the log).
    log*: DiagLog ## The import's problems; `isFatal` when edits were lost or it stopped.

const MaxLoggedErrors = 50 ## Entry errors logged one by one; the rest are counted.

func sameValue(a, b: FieldValue): bool =
  ## Equal values; floats by bit pattern (so -0.0 differs from 0.0), every
  ## NaN equal to every NaN.
  a.kind == b.kind and (
    case a.kind
    of fvInt: a.intVal == b.intVal
    of fvFloat:
    (a.floatVal.isNaN and b.floatVal.isNaN) or
      cast[uint64](a.floatVal) == cast[uint64](b.floatVal)
    of fvText: a.text == b.text
  )

# ----------------------------------------------------------------- writer --

type NifOut = object
  f: File
  buf: string
  names: array[HeaderBlock, seq[string]] ## `fieldNames` of each block kind.
  values: seq[Option[FieldValue]] ## One block's values (see `readFields`).

proc put(o: var NifOut, s: string) =
  o.buf.add s
  if o.buf.len >= 1 shl 20:
    o.f.write o.buf
    o.buf.setLen 0

func nifValue(v: FieldValue): string =
  case v.kind
  of fvInt:
    $v.intVal
  of fvText:
    nifString(v.text)
  of fvFloat:
    case classify(v.floatVal)
    of fcNan:
      "(nan)"
    of fcInf:
      "(inf)"
    of fcNegInf:
      "(neginf)"
    of fcNegZero:
      "-0.0"
    else:
      var s = $v.floatVal
      if '.' notin s and 'e' notin s and 'E' notin s:
        s.add ".0"
      s

func hexOf(b: openArray[byte]): string =
  result = newStringOfCap(2 * b.len)
  for x in b:
    result.add toHex(x, 2)

proc putBlock(
    o: var NifOut,
    f: SeismicFile,
    blk: BlockRef,
    raw: bool,
    indent: string,
    strings: openArray[Seg2String] = [],
    rawSize = -1,
) =
  # The block is decoded once, into `o.values`. `strings`: a SEG-2 block's
  # keyword strings; `rawSize`: the raw bytes when they differ from the block's.
  o.put indent & "(block " & blk.name
  if f.readFields(blk, o.values).len == 0:
    for i, n in o.names[blk.kind]:
      if o.values[i].isSome:
        o.put "\n" & indent & " (f " & n & " " & nifValue(o.values[i].get) & ")"
  for x in strings:
    o.put "\n" & indent & " (s " & nifString(x.key) & " " & nifString(x.value) & ")"
  if raw:
    let size = if rawSize >= 0: rawSize else: blk.size
    var held: Hold
    f.holdBytes(held, blk.offset, blk.offset + size)
    o.put "\n" & indent & " (raw \"" &
      hexOf(f.unsafeMemory.toOpenArray(int(blk.offset), int(blk.offset) + size - 1)) &
      "\")"
  o.put ")"

func standardName(k: SeismicKind): string =
  # The `(standard)` atom of a document.
  case k
  of skSegy: "segy"
  of skSegd: "segd"
  of skSeg2: "seg2"
  of skUnknown: "unknown"

proc recordBlocks(f: SeismicFile, record: int): seq[BlockRef] =
  var b = f.index.locateBlock(hsRecord, record, "gh1")
  if b.error.len == 0:
    result.add b.blk
  var n = 3
  b = f.index.locateBlock(hsRecord, record, "gh3")
  while b.error.len == 0:
    result.add b.blk
    inc n
    b = f.index.locateBlock(hsRecord, record, "gh" & $n)

proc exportHeaders*(
    f: SeismicFile, path: string, raw = true, progress: Progress = nil
) =
  ## Writes every named header field of `f` to the NIF file `path`, streamed
  ## through a buffer (memory does not grow with the file). `raw` adds each
  ## block's bytes, and each trace's whole header, as hex. The document is
  ## written to a new temporary file next to `path` and renamed when
  ## complete. Raises `ValueError` before writing if `f` is closed (even
  ## without traces) or `path` is the seismic file itself. Raises `IOError`
  ## if writing or the final flush fails.
  ## SEG-2 blocks also list their keyword strings (see the module doc).
  ##
  ## `progress` is called about every MiB of the file (the share of traces
  ## written, in bytes) and once at the end; when it returns false the
  ## export stops with `SegCancelledError` and nothing is written (like a
  ## failed write, a cancel raises: this call reports by exceptions). A file
  ## that another program cut short while it was open (`cutShort`) stops it
  ## with `SegTruncatedError`, also when the export finds the cut, and
  ## nothing is written.
  f.requireOpen()
  f.requireUncut()
  if not f.inMemory and (
    path == f.path or (fileExists(path) and sameFile(path, f.path))
  ):
    raise newException(ValueError, "the output " & path & " is the seismic file itself")
  var o = NifOut()
  for k in HeaderBlock:
    o.names[k] = fieldNames(k)
  withTempOutput(path, tmp):
    o.f = openFileShared(tmp, fmWrite)
    withCheckedClose(o.f, path):
      o.put "(.nif27)\n(.vendor \"parseSEG\")\n(headers\n (standard " &
        standardName(f.kind) & ")\n (traces " & $f.len & ")\n"
      let records = if f.kind == skSegd: f.index.segdRecords.len else: 0
      o.put " (records " & $records & ")"
      let seg2 = f.kind == skSeg2
      let bin = f.index.locateBlock(hsFile, 0, if seg2: "file" else: "binary")
      if bin.error.len == 0:
        o.put "\n (file\n"
        if seg2:
          var held: Hold
            # unmapped: up to the first trace block, as `fileBlockSize` reads
          f.holdBytes(held, 0, seg2FileBlockEnd(f))
          let size = fileBlockSize(
            f.unsafeMemory.toOpenArray(0, int(f.mappedSize) - 1), f.index.seg2
          )
          o.putBlock(f, bin.blk, raw, "  ", f.index.seg2.strings, size)
        else:
          o.putBlock(f, bin.blk, raw, "  ")
        o.put ")"
      for r in 0 ..< records:
        o.put "\n (record " & $r
        for blk in f.recordBlocks(r):
          o.put "\n"
          o.putBlock(f, blk, raw, "  ")
        o.put ")"
      let size = f.mappedSize
      var tk = initProgressTicker(progress, size)
      for t in 0 ..< f.len:
        if not tk.tick(int64(t) * size div f.len):
          raiseCancelled()
        o.put "\n (trace " & $t
        for name in ["trace", "ext1"]:
          let b = f.index.locateBlock(hsTrace, t, name)
          if b.error.len == 0:
            o.put "\n"
            if seg2:
              o.putBlock(f, b.blk, false, "  ", f.seg2Strings(t))
            else:
              o.putBlock(f, b.blk, false, "  ")
        if raw and f.index.entries[t].headerBytes > 0:
          template e(): untyped =
            f.index.entries[t]

          var held: Hold
          f.holdBytes(held, e.offset, e.offset + int64(e.headerBytes))
          o.put "\n  (raw \"" &
            hexOf(
              f.unsafeMemory.toOpenArray(
                int(e.offset), int(e.offset) + int(e.headerBytes) - 1
              )
            ) & "\")"
        o.put ")"
      o.put ")\n"
      if not tk.finish():
        raiseCancelled()
      f.requireUncut()
        # before a byte reaches the output: what was read past a cut is zeros
      o.f.write o.buf

# --------------------------------------------------------------- document --
# Read with the strict tokenizer of `common/niftext`, streamed from the file.

proc value(n: var NifIn): FieldValue =
  let t = n.next
  case t.kind
  of ntInt:
    toFieldValue(t.i)
  of ntFloat:
    toFieldValue(t.f)
  of ntStr:
    toFieldValue(t.s)
  of ntOpen:
    let v =
      case t.s
      of "nan":
        NaN
      of "inf":
        Inf
      of "neginf":
        NegInf
      else:
        n.docError("unexpected (" & t.s & " as a value")
    n.expectClose("(" & t.s)
    toFieldValue(v)
  else:
    n.docError("expected a field value")

type DocFacts = object
  standard: string
  traces, records: int64

iterator entries(
    n: var NifIn, facts: var DocFacts
): (HeaderScope, int64, string, FieldValue) =
  ## Every `(f ...)` of the document, with its scope, index and name; `facts`
  ## holds `(standard)`, `(traces)`, `(records)` once read.
  var t = n.next
  while t.kind == ntOpen and t.s.startsWith("."): # directives
    n.skipTree(1)
    t = n.next
  if t.kind != ntOpen or t.s != "headers":
    n.docError("expected (headers")
  facts = DocFacts(traces: -1, records: -1)
  var done = false
  while not done:
    t = n.next
    case t.kind
    of ntClose:
      done = true
    of ntOpen:
      case t.s
      of "standard":
        let x = n.next
        if x.kind != ntIdent:
          n.docError("expected segy, segd or seg2")
        facts.standard = x.s
        n.expectClose("(standard")
      of "traces":
        facts.traces = n.expectInt("a trace count")
        n.expectClose("(traces")
      of "records":
        facts.records = n.expectInt("a record count")
        n.expectClose("(records")
      of "file", "record", "trace":
        let scope = parseEnum[HeaderScope](t.s)
        let index =
          if scope == hsFile:
            0'i64
          else:
            n.expectInt("a record or trace index")
        var inScope = true
        while inScope:
          let b = n.next
          case b.kind
          of ntClose:
            inScope = false
          of ntOpen:
            if b.s == "block":
              let bn = n.next
              if bn.kind != ntIdent:
                n.docError("expected a block name")
              var inBlock = true
              while inBlock:
                let e = n.next
                case e.kind
                of ntClose:
                  inBlock = false
                of ntOpen:
                  if e.s == "f":
                    let fname = n.next
                    if fname.kind != ntIdent:
                      n.docError("expected a field name")
                    let v = n.value
                    n.expectClose("a field value")
                    yield (scope, index, bn.s & "." & fname.s, v)
                  else:
                    n.skipTree(4) # (raw ...) and anything newer
                of ntEof:
                  n.docError("unexpected end of the document")
                else:
                  n.docError("unexpected token in (block")
            else:
              n.skipTree(3)
          of ntEof:
            n.docError("unexpected end of the document")
          else:
            n.docError("unexpected token in (" & t.s)
      else:
        n.skipTree(2)
    of ntEof:
      n.docError("unexpected end of the document")
    else:
      n.docError("unexpected token in (headers")

# ----------------------------------------------------------------- import --

proc checkFacts(
    facts: DocFacts, f: SeismicFile, force: bool, nifPath: string, log: var DiagLog
): bool =
  ## False (with a fatal diagnostic) when the document describes another file.
  var problems: seq[string]
  let std = standardName(f.kind)
  if facts.standard.len > 0 and facts.standard != std:
    problems.add "the document is " & facts.standard & ", the file " & std
  if facts.traces >= 0 and facts.traces != f.len:
    problems.add "the document has " & $facts.traces & " traces, the file " & $f.len
  let recs = if f.kind == skSegd: f.index.segdRecords.len else: 0
  if facts.records >= 0 and facts.records != recs:
    problems.add "the document has " & $facts.records & " records, the file " & $recs
  if problems.len == 0:
    return true
  let msg = "the document was not made from this file: " & problems.join("; ")
  if force:
    log.report(
      sevWarning,
      dcValidation,
      msg & " (applied anyway: force)",
      loc = Location(file: nifPath),
    )
    true
  else:
    log.report(
      sevFatal,
      dcValidation,
      msg & "; nothing written (force applies it anyway)",
      loc = Location(file: nifPath),
    )
    false

func normalized(v, cur: FieldValue): FieldValue =
  # An integral float for an integer field, or an integer for a float one.
  result = v
  if cur.kind == fvInt and v.kind == fvFloat and v.floatVal == trunc(v.floatVal) and
      abs(v.floatVal) < 9.2e18:
    result = toFieldValue(int64(v.floatVal))
  elif cur.kind == fvFloat and v.kind == fvInt:
    result = toFieldValue(float64(v.intVal))

proc sameFileAs(a, b: string): bool =
  # An unreadable path is not the same file (its open fails later).
  a.len > 0 and b.len > 0 and (
    a == b or (
      fileExists(a) and fileExists(b) and (
        try:
          sameFile(a, b)
        except OSError:
          false
      )
    )
  )

func code(cause: StopCause): DiagCode =
  # A shrink is the file's truncation; anything else that stopped writes is I/O.
  if cause == scShrink: dcTruncated else: dcIo

proc importHeaders*(
    path, nifPath: string, opts = ImportOptions()
): ImportResult {.raises: [].} =
  ## Applies the headers document `nifPath` to `path` as a patch: each entry
  ## is compared with the file as edited so far and written only when it
  ## differs, through the journaled editor (batched: one journal sync per few
  ## thousand edits). With `opts.outPath`, `path` is copied there first and
  ## the copy is edited (a journal left from an earlier copy is discarded).
  ## A failed copy, its final flush included, is a fatal diagnostic and
  ## leaves `outPath` incomplete (on Windows it is removed).
  ## A document whose `(standard)`, `(traces)` or `(records)` disagree with
  ## the file is refused unless `opts.force`. Only the blocks the editor's
  ## setters name (`trace`, `ext1`, `gh1`, Rev 1/2 `gh3..`, `binary`) can be
  ## patched, and no SEG-2 block. Entry errors (unknown fields or
  ## traces) are logged, the first 50 one by one; refused edits are errors.
  ## Never raises: I/O and document problems are fatal diagnostics, and an
  ## import stopped by one keeps the edits written before it (journaled);
  ## a stop found before a batch's first write drops that batch's edits. A
  ## read that meets the file's stop (another program cut it short, or a
  ## read of it failed) ends the import with a fatal diagnostic at the file,
  ## not the document. The counts are the final outcomes, also when the
  ## import ends early: `applied` the fields that reached the file, and
  ## `refused` each field the editor refused, dropped (a failed journal
  ## sync, or a stop found before the batch's first write) or did not bring
  ## to the file (a write that failed or met the stop: the journal keeps
  ## it), once; a fatal diagnostic says how many accepted edits were not
  ## written, the field whose own call failed at the flush it caused among
  ## them (as the editor's line counts it). A field the editor accepts with
  ## nothing to write (a value finer than the field stores) already holds
  ## it: it counts as applied.
  template fatal(msg: string, at = nifPath) =
    result.log.report(sevFatal, dcValidation, msg, loc = Location(file: at))
    return

  if not fileExists(nifPath):
    fatal("no such document")
  let size =
    try:
      fileSizeShared(nifPath)
    except OSError:
      -1
  if size < 0:
    fatal("cannot read the document")
  if size == 0:
    fatal("the document is empty")
  let target = if opts.outPath.len > 0 and not opts.dryRun: opts.outPath else: path
  let journal =
    if opts.journal.len > 0:
      opts.journal
    else:
      target & ".edits.nif"
  if opts.outPath.len > 0:
    if sameFileAs(opts.outPath, path):
      fatal("the output is the input file", opts.outPath)
    if sameFileAs(opts.outPath, nifPath):
      fatal("the output is the document", opts.outPath)
  if not opts.dryRun:
    for (p, what) in [(path, "input"), (nifPath, "document")]:
      if sameFileAs(journal, p):
        fatal("the journal is the " & what & " file", journal)
  var n: NifIn
  try:
    n = openNifIn(nifPath)
  except IOError:
    fatal("cannot read the document")
  var entryErrors = 0
  var tried = 0 # fields the editor was asked to change
  var noops = 0 # of them, accepted with nothing to write
  var rejected = 0 # of them, refused (false) before the editor took them
  try:
    var f: SeismicFile
    var ed: HeaderEditor
    template stopReported(): bool =
      # A read that met the seismic file's stop: its words, at the file.
      let cause = if opts.dryRun: f.stopCause else: ed.file.stopCause
      if cause != scNone:
        result.log.report(
          sevFatal,
          cause.code,
          target & ": " & $cause & " during the import",
          loc = Location(file: target),
        )
      cause != scNone

    if opts.dryRun:
      f = openSeismic(path)
    else:
      if opts.outPath.len > 0:
        copyFileShared(path, opts.outPath)
        if fileExists(journal):
          removeFile(journal)
          result.log.report(
            sevInfo,
            dcValidation,
            "an earlier journal " & journal &
              " belonged to an earlier copy and was discarded",
            loc = Location(file: journal),
          )
      ed = openEditor(target, journal)
      ed.beginBatch()
    try:
      var facts: DocFacts
      var checked = false
      for scope, index, name, v in n.entries(facts):
        if not checked:
          checked = true
          let same =
            if opts.dryRun:
              checkFacts(facts, f, opts.force, nifPath, result.log)
            else:
              checkFacts(facts, ed.file, opts.force, nifPath, result.log)
          if not same:
            return
        let i = int(clamp(index, -1, int64(high(int32))))
        var cur: FieldValue
        var err = ""
        try:
          cur =
            if opts.dryRun:
              case scope
              of hsFile:
                f.fileField(name)
              of hsRecord:
                f.recordField(i, name)
              of hsTrace:
                f.traceField(i, name)
            else:
              case scope
              of hsFile:
                ed.currentFileField(name)
              of hsRecord:
                ed.currentRecordField(i, name)
              of hsTrace:
                ed.currentTraceField(i, name)
        except ValueError as e:
          err = e.msg
        if err.len > 0:
          inc entryErrors
          if entryErrors <= MaxLoggedErrors:
            result.log.report(
              sevError,
              dcValidation,
              "line " & $n.line & ": " & $scope & " " & $index & ": " & err,
              loc = Location(file: nifPath, field: name),
            )
        else:
          let nv = normalized(v, cur)
          if not sameValue(cur, nv):
            let c = HeaderChange(scope: scope, index: i, name: name, old: cur, new: nv)
            var ok = true
            if opts.dryRun:
              inc result.applied
            else:
              inc tried
              let before = ed.edits
              privateAccess(HeaderEditor)
              let taken = ed.batched
              ok =
                case scope
                of hsFile:
                  ed.setFileField(name, nv)
                of hsRecord:
                  ed.setRecordField(i, name, nv)
                of hsTrace:
                  ed.setTraceField(i, name, nv)
              # False after the editor took it: the flush it caused failed,
              # and the field is accepted, dropped or not written with its batch.
              if not ok:
                if ed.batched == taken:
                  inc rejected
              elif ed.edits == before:
                inc noops
            if ok and opts.onChange != nil:
              opts.onChange(c)
    except SegTruncatedError as e:
      if not stopReported():
        raise e
    except IOError as e:
      if not stopReported():
        raise e
    finally:
      if not opts.dryRun:
        discard ed.endBatch() # a failure is logged
        # The final outcome of each field: every changed one is one span,
        # which landed, was dropped or stayed unwritten (`edits` counts the
        # landed and unwritten spans alike).
        privateAccess(HeaderEditor)
        result.applied = ed.landed + noops
        result.refused = tried - result.applied
        let missed = tried - rejected - result.applied # accepted, not written
        let cause = ed.file.stopCause
        result.log.add ed.log
        if missed > 0:
          result.log.report(
            sevFatal,
            cause.code,
            $missed & " accepted edits were not " & "written (see the errors above)",
            loc = Location(file: target),
          )
        try:
          ed.close()
        except IOError as e: # about the file, as the editor's own lines
          result.log.report(sevFatal, cause.code, e.msg, loc = Location(file: target))
  except IOError as e:
    result.log.report(sevFatal, dcIo, e.msg, loc = Location(file: nifPath))
  except CatchableError as e:
    result.log.report(sevFatal, dcValidation, e.msg, loc = Location(file: nifPath))
  finally:
    n.close()
  if entryErrors > MaxLoggedErrors:
    result.log.report(
      sevError,
      dcValidation,
      $(entryErrors - MaxLoggedErrors) &
        " more entries name fields or traces the file does not have",
      loc = Location(file: nifPath),
    )

# ------------------------------------------------------------------ patch --

func validName(name: string): bool =
  # `<block>.<field>`, both NIF identifiers.
  let dot = name.find('.')
  dot > 0 and dot < name.len - 1 and name.rfind('.') == dot and name[0] in NifIdentStart and
    name[dot + 1] in NifIdentStart and name.allCharsInSet(NifIdentChars)

proc checkChange(scope: HeaderScope, index: int, name: string) =
  if not validName(name):
    raise newException(ValueError, "expected <block>.<field>, not " & name.escape)
  if index < 0 or (scope == hsFile and index != 0):
    raise newException(
      ValueError, name & ": index " & $index & " is not a " & $scope & " index"
    )

proc initHeaderChange*(
    scope: HeaderScope, index: int, name: string, value: FieldValue
): HeaderChange =
  ## A change of field `name` (`<block>.<field>`, as in the listings) of the
  ## file (`hsFile`, index 0), record `index` or trace `index` to `value`, for
  ## `writeHeaderPatch`. A later change of the same field wins when the patch
  ## is imported. Raises `ValueError` for a malformed name or index.
  checkChange(scope, index, name)
  HeaderChange(scope: scope, index: index, name: name, new: value)

proc writeHeaderPatch*(changes: openArray[HeaderChange], path: string) =
  ## Writes `changes` (their `new` values) as a NIF patch in the
  ## `exportHeaders` format, for `importHeaders` (a dry run first,
  ## preferably into a copy with `outPath`). The patch names no standard or
  ## counts, so `importHeaders` checks only its fields against the file.
  ## Consecutive changes of one block share a `(block ...)`. Written to
  ## a new temporary file next to `path` and renamed when complete. Raises
  ## `ValueError` for a malformed name or index (nothing is written) and
  ## `IOError` if writing or the final flush fails, leaving `path` as it was.
  for c in changes:
    checkChange(c.scope, c.index, c.name)
  var s = "(.nif27)\n(.vendor \"parseSEG\")\n(headers"
  var i = 0
  while i < changes.len:
    let c = changes[i]
    s.add "\n (" & $c.scope & (if c.scope == hsFile: ""
    else: " " & $c.index)
    while i < changes.len and changes[i].scope == c.scope and changes[i].index == c.index:
      let blk = changes[i].name.split('.')[0]
      s.add " (block " & blk
      while i < changes.len and changes[i].scope == c.scope and
          changes[i].index == c.index and changes[i].name.split('.')[0] == blk:
        s.add " (f " & changes[i].name.split('.')[1] & " " & nifValue(changes[i].new) &
          ")"
        inc i
      s.add ")"
    s.add ")"
  s.add ")\n"
  withTempOutput(path, tmp):
    writeFileChecked(tmp, s)
