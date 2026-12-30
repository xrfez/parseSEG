# Editing headers: in place, journaled, as patches

Updating coordinates, statics or a job id in the headers of a 40 GB file should not mean
rewriting 40 GB. parseSEG edits header fields **in place**, through a read-write map, and
journals every edit first so it can be undone. Larger changes go through header documents
(export, edit, import as a patch) or a full rewrite ([conversion.md](conversion.md)).

The rule behind all of it: files change only on an explicit write. Opening, reading and
joining geometry never change a byte; the calls on this page do, and only these.

## The editor

`openEditor(path, journalPath)` maps the file read-write and opens the journal (default
`<path>.edits.nif`). Each `setTraceField` / `setRecordField` / `setFileField` returns `true`
when the edit was written, or `false` with the reason in `ed.log`; it never raises for a
refused edit. The log holds the first 1000 refusals of a session; a script that keeps trying
gets `false` each time, and `close` adds how many were not logged. Field names are the ones
the header listings show (`<block>.<field>`).

```nim
import std/os
import parseSEG

copyFile("survey.sgy", "line.sgy")

var ed = openEditor("line.sgy", "line.sgy.journal.nif")
doAssert ed.setTraceField(5, "trace.sourceX", 1_700_000)
doAssert ed.setTraceField(7, "trace.groupStatic", -12)
doAssert ed.setFileField("binary.jobId", 4242)
doAssert ed.setTraceField(0, "trace.headerName", "ABC")       # text fields take strings

# Refused: a value that does not fit the field, and a field that sizes the file.
doAssert not ed.setTraceField(5, "trace.groupStatic", 100_000)  # 2-byte field
doAssert not ed.setTraceField(5, "trace.numSamples", 10)
for d in ed.log: echo "refused: ", d.msg

echo "trace 5 sourceX is now ", ed.currentTraceField(5, "trace.sourceX")
echo ed.edits, " edits accepted"
ed.close()

var f = openSeismic("line.sgy")
doAssert f.traceField(5, "trace.sourceX").intVal == 1_700_000
doAssert f.fileField("binary.jobId").intVal == 4242
```

What the editor refuses, and why:

- values that do not fit the field (width, sign, BCD digits, nibble, range);
- fields that size the file's structure: sample counts, formats, header and extension
  counts, channel set references, revision and byte-order fields (changing them needs a
  rewrite);
- SEG-2 headers (keyword strings are variable length: rewrite the file), multiplexed SEG-D
  (`openEditor` raises `ValueError`: convert to a demultiplexed file first), tape;
- blocks without editable fields. The editor names `trace`, `ext1` (SEG-Y and SEG-D),
  `binary` (SEG-Y), `gh1`, and for SEG-D Rev 1/2 the source headers `gh3`, `gh4`, ...
  (`setRecordField`). The textual header is not a field block; `replaceTextHeader`
  replaces it whole.

## The textual header

The SEG-Y textual header is not a named field. `replaceTextHeader(ed, lines)` replaces its
3200 bytes in place, after a tape label when the file has one, with up to 40 lines of up to
80 characters. All 40 lines are replaced; a shorter line is padded with spaces and a missing
line becomes blank. Cards 39 and 40 are whatever `lines` says; a caller who wants the
standard's cards passes them. By default the bytes are written in the
encoding the file already uses (EBCDIC or ASCII); `some(teEbcdic)` or `some(teAscii)` forces
one (`import std/options`). An encoding the reader would not detect, forced or the file's
own, raises `ValueError` before any write (start line 1 with `C`). More than 40 lines, a
line longer than 80 characters, or a control character (the message names the line), raises
`ValueError` before any byte changes. If the reader would take the replacement at byte zero
for a tape label, the editor raises `ValueError` before writing to the file or journal.
Another standard is refused (`false`, the reason in `ed.log`). An open batch is flushed
first. A write that does not reach the file returns `false` and leaves the open view
unchanged. The edit is journaled, so `rollbackJournal` undoes it. Extended textual headers,
the binary header and traces are left alone.

```nim
import std/os
import parseSEG

copyFile("survey.sgy", "text.sgy")
var ed = openEditor("text.sgy")
doAssert ed.replaceTextHeader(["C 1 replaced textual header"])
ed.close()
var f = openSeismic("text.sgy")
doAssert f.textHeader[0 .. 26] == "C 1 replaced textual header"
f.close()
```

## Editing a file that is already open

A viewer has the file open already (`openSeismic`, maybe with joined keys). `openEditor(f)`
takes it over: it maps the same path read-write in place of the read-only map and keeps the
index, so nothing is walked twice; journal and refusals are those of `openEditor(path)`. It
refuses (`ValueError`) a closed file, a demultiplexed copy of multiplexed SEG-D, and a file
whose size changed or that another one was renamed over since it was opened. A file rewritten
in place with the same size is not noticed: its new bytes are edited under the old index.
Open it again after any other program wrote to it.

`release(ed)` ends the session like `close` but hands the file back, still mapped and
showing the edits. A prefetcher running on the file keeps
its own map and sees the edits too.

Use only one editor per file at a time across all programs, since a second editor goes undetected.

```nim
import std/os
import parseSEG

copyFile("survey.sgy", "view.sgy")
var f = openSeismic("view.sgy")
echo "trace 2 static: ", f.traceField(2, "trace.totalStatic")
var ed = openEditor(move f)                 # `move`: `f` is a global here
doAssert ed.setTraceField(2, "trace.totalStatic", 9)
f = release(move ed)                        # the same file, as edited, still open
doAssert f.traceField(2, "trace.totalStatic").intVal == 9
f.close()
doAssert rollbackJournal("view.sgy", "view.sgy.edits.nif").len == 0
```

### Keys follow the edits

When the file has stored keys, they follow the edits: a trace, record or keyed binary field
edit refreshes the affected traces' keys once the bytes are on the map, including when a
batch fills and writes automatically. The `keysRevision` starts at 0 on every open and
goes up when the stored keys change. Values that a survey or table
join wrote stay as joined, group by group (`JoinGroup` includes source X/Y, receiver X/Y,
each elevation, the offset, the midpoint, each station and the component). The trace's
other keys follow its headers.
If a join fills the midpoint and leaves the offset as it was, an edit of the header's
offset shows in the keys and survives `writeGeometry(ed)`. When a join changes an end's X/Y
and both ends are known afterwards, it marks each offset or midpoint it derives, even if
the number stays the same (`overwrite` or an unset value before the join). When a header edit
moves an end the join left to the headers, any joined offset or midpoint is derived again if
both ends are known. On the open editor,
`rollbackJournal(ed)` and `applyJournal(ed)` undo and redo the session's journal and refresh
the cached headers and keys too. A re-read that meets a stop is a fatal line; copies past
the stop stay as they were.

For a SEG-Y file without stored keys, an interval edit to a trace, including undo or redo,
reads only the affected trace headers. A single-trace file reports that trace's interval.
In a file with multiple traces, the index and summary show NaN while any edited trace
differs from the starting interval. If the starting interval was NaN, trace edits keep it
NaN. Reopening the file, changing the effective binary interval or replaying a journal
with a binary interval entry recomputes the shared interval from the headers.

```nim
import std/os
import parseSEG

copyFile("survey.sgy", "keys.sgy")
var ed = openEditor(openSeismic("keys.sgy", keys = true))
doAssert ed.setTraceField(4, "trace.delayRecordingTime", 120)
doAssert ed.file.traceKeys(4).t0Ms == 120 and ed.file.keysRevision == 1
discard ed.rollbackJournal()                # undo on the open file
doAssert ed.file.traceKeys(4).t0Ms == 0 and ed.file.keysRevision == 2
ed.close()
```

## Many edits: batches

Each edit is journaled and synced to disk before the file changes. For thousands of edits,
put them in a batch to share one sync. Trace and SEG-D record edits wait for the batch
alike. The file, stored keys and index copies of the record headers update when the batch
writes at 4096 edits, at `endBatch` or during `setFileField`.
`currentTraceField` and `currentRecordField` show an edit at once. If the
journal cannot be synced, the batch's edits are not written (`endBatch` returns `false`,
and `ed.log` says how many were dropped).

If the file shrinks or a read fails (through any view of the open) before a batch's first
write, the editor drops the **whole pending batch**: none of it reaches the file, and its
journal entries are never kept (also when the stop is found just after their sync).
`endBatch` returns `false` and one line in `ed.log` names the cause, with "Pending edits were
discarded" when there were any.

The sync is the batch's commit point. A write after it that meets the stop (a mapped page
that faults, or an unmapped write that finds the file shorter) is a write error: that edit
and those not tried stay in the journal, the edits written before it are on the file, and one
line says "N of M edits did not reach the file: <cause> (the journal has them)". `endBatch`
returns `false`, nothing is read back (keys, cached headers), and `close` and `release` raise
`IOError` with the same words; `applyJournal` on the restored file writes the batch. A
read-back of a header just written that itself meets a stop stores nothing from that decode;
the index's copy stays as it was. An unmapped read-back that fails (also the header re-read
after `rollbackJournal(ed)` or `applyJournal(ed)`) is that stop: its line says to open the file
again (fatal in the replay's result). An unmapped read the cache cannot hold for want of memory
(Windows at its commit limit) records no stop: that edit is refused with the read's words and
editing goes on. An unbatched edit whose write meets the stop says the
same with 1 of 1. A plain write error on an unmapped file (an I/O error, the file whole)
misses only its own edit: the same line, the other edits are written, `endBatch` stays
`true` and editing goes on, but `close` raises.

`dcTruncated` ("cut short") means a read or size check found a shorter file; `dcIo` ("a read
failed") a read that failed with the size unchanged; when both happened the shrink is named.
The editor then refuses every later edit, undo and redo, even if the file grows back; a
replay that meets the stop ends there. Open the file again before editing it. `ed.edits`
counts the accepted edits: pending, written, and journaled but not written.

```nim
import std/os
import parseSEG

copyFile("survey.sgy", "statics.sgy")
var ed = openEditor("statics.sgy")
ed.beginBatch()
for i in 0 ..< ed.file.len:
  doAssert ed.setTraceField(i, "trace.totalStatic", i mod 7)
doAssert ed.endBatch()
ed.close()                                  # also ends an open batch
doAssert fileExists("statics.sgy.edits.nif")
var f = openSeismic("statics.sgy")
doAssert f.traceField(13, "trace.totalStatic").intVal == 13 mod 7
```

## Undo and redo: the journal

The journal is a NIF file, one entry per edit (offset, original bytes, new bytes), written
before the edit, so even an interrupted session can be rolled back. `rollbackJournal` undoes
a journal newest first; `applyJournal` replays it oldest first (redo, or the same edits on
a copy). Both skip locations that already hold the target bytes and log conflicts (bytes
that hold neither the original nor the edited value) instead of overwriting them.
If an unmapped write fails part-way, some of its bytes may already be on disk.
Undo and redo check the resulting bytes against the journal. A partial write that matches
a recorded state can be replayed from that state. Other byte combinations are reported as
conflicts.

If a failed sync leaves entries the editor could not cut back, `applyJournal(ed)` returns a
fatal diagnostic before replaying anything. `rollbackJournal(ed)` can still undo landed edits.

```nim
import std/os
import parseSEG

copyFile("survey.sgy", "undo.sgy")
let original = readFile("undo.sgy")
var ed = openEditor("undo.sgy")
doAssert ed.setTraceField(0, "trace.sourceX", 250)
ed.close()
echo readFile("undo.sgy.edits.nif")

let undo = rollbackJournal("undo.sgy", "undo.sgy.edits.nif")
doAssert undo.len == 0 and readFile("undo.sgy") == original
let redo = applyJournal("undo.sgy", "undo.sgy.edits.nif")
doAssert redo.len == 0 and readFile("undo.sgy") != original
```

## Header documents: export, edit, import as a patch

`exportHeaders(f, path)` streams every named header field of a file (and, with `raw`, each
block's bytes in hex) to a NIF document. A closed file raises `ValueError` before any output is
written, even if the file has no traces. Edit the document with any tool, then `importHeaders` applies
it as a **patch**: each field is compared with the file and only the changed ones are
written, through the journaled editor, into the file itself or into a copy (`outPath`).
Start with a dry run.

```nim
import std/[os, strutils]
import parseSEG

var f = openSeismic("record.sgd")
exportHeaders(f, "record.headers.nif", raw = false)
f.close()

# Change one value in the document, as a user or a script would.
var doc = readFile("record.headers.nif")
doAssert "(f receiverPointNumber 104)" in doc
doc = doc.replace("(f receiverPointNumber 104)", "(f receiverPointNumber 105)")
writeFile("record.headers.nif", doc)

let plan = importHeaders("record.sgd", "record.headers.nif",
  ImportOptions(dryRun: true))
echo "a dry run would change ", plan.applied, " field(s)"

# Apply it to a copy: the original file stays as it is.
let done = importHeaders("record.sgd", "record.headers.nif",
  ImportOptions(outPath: "record_fixed.sgd",
    onChange: proc (c: HeaderChange) = echo "  ", c.name, ": ", c.old, " -> ", c.new))
for d in done.log: echo d
doAssert plan.applied == 1 and done.applied == 1 and done.refused == 0
var g = openSeismic("record_fixed.sgd")
doAssert g.traceField(0, "ext1.receiverPointNumber").intVal == 105
```

A document made from another file (different standard, trace or record count) is refused
unless `force`. Entries that name fields the file lacks are errors in the result's log.
`importHeaders` never raises: I/O and document problems are fatal diagnostics. `applied`
counts the fields that reached the file; `refused` counts each field the editor refused,
dropped or did not bring to the file (see the editor's journal sync above), once, also when
the import ends early; a fatal line says how many accepted edits were not written, counted as
the editor counts them. A file cut short or unreadable while the import reads it is a fatal
diagnostic at the file, not the document.

### Patches from a viewer

`writeHeaderPatch` with a list of `HeaderChange`s (made with `initHeaderChange`) writes the same layout
with only the changed fields and no standard or counts, so `importHeaders` checks only the
fields themselves. This is how a viewer saves a user's pending edits without touching the
file ([viewer.md](viewer.md)).

```nim
import std/os
import parseSEG

writeHeaderPatch([
  initHeaderChange(hsTrace, 5, "trace.sourceX", toFieldValue(1_700_000)),
  initHeaderChange(hsFile, 0, "binary.jobId", toFieldValue(7))], "pending.nif")

copyFile("survey.sgy", "patched.sgy")
let r = importHeaders("survey.sgy", "pending.nif")         # in place, journaled
doAssert r.applied == 2 and fileExists("survey.sgy.edits.nif")
var f = openSeismic("survey.sgy")
doAssert f.fileField("binary.jobId").intVal == 7
```

The command line tool applies a patch too
(`parseSEG headers import <file> <patch> [-o copy]`).

## Geometry write-back

Joined survey coordinates are written with the same editor (`writeGeometry`), so they are
journaled and undoable too; see [conversion.md](conversion.md#write-the-geometry-into-the-file).
Its counts are of the traces whose spans reached the file, each with its own values; spans
dropped or left unwritten (as `endBatch` describes) count nothing. Once a stop is recorded the
spans tried before it are read back, not credited in order. A fatal line says how many,
also when a header read meets a cut and the call raises `SegTruncatedError`; when a read-back
fails, the spans written but not read back are named "not confirmed": they may be in the file.
