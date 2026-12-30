# Diagnostics: how problems are reported, and what to do about them

`openSeismic` records indexing problems in `f.log`. Sample reads let you choose between
diagnostics and the strict `readTraces` overloads. Check the log or exception from the
call you used.

## Four kinds of outcome

| What happened | How you learn it | Where |
|---|---|---|
| The file breaks a rule (bad value, unknown block, truncated data) | A `Diagnostic` in a `DiagLog` | `f.log`, a read's `log`, a result's `log` |
| You passed a bad argument (trace out of range, closed file, unknown field name, missing keys) | An exception | `ValueError` |
| The OS refused (missing file, permissions, disk full) | An exception or diagnostic | `IOError` / `OSError`, or `dcIo` in the log |
| Your `Progress` hook returned false | A fatal `dcCancelled` diagnostic from a conversion, `readSps` or `readP1`, or `SegCancelledError` from calls such as `openSeismic`, `buildIndex`, `ensureKeys` and `exportHeaders` | The returned log or the exception |

`openSeismic` can return an index with fatal diagnostics for damaged or unrecognized
content. It can also raise if the source cannot be opened or fails during the open.

```nim
import std/os
import parseSEG

# Not seismic data at all: a fatal diagnostic, not an exception.
writeFile("junk.bin", newString(5000))
var j = openSeismic("junk.bin")
doAssert j.kind == skUnknown and j.len == 0 and j.log.isFatal
echo j.log[0]

# A file that does not exist is the operating system's problem: an exception.
try:
  discard openSeismic("missing.sgy")
  doAssert false
except IOError, OSError:
  echo "cannot open: ", getCurrentExceptionMsg()

# A bad argument is the caller's problem: ValueError, with the reason.
var f = openSeismic("survey.sgy")
try:
  discard f.traceField(0, "trace.noSuchField")
  doAssert false
except ValueError as e:
  echo "bad call: ", e.msg
```

## What an entry says

A `Diagnostic` has:

- `severity`: `sevInfo` (noteworthy but valid, e.g. a vendor block kept raw), `sevWarning`
  (spec-invalid or suspicious, but decoded), `sevError` (a part could not be decoded and
  was kept raw, a trace was left as zeros, or a write or an edit was refused), `sevFatal`
  (the operation stopped early);
- `code`: a `DiagCode` (stable names, also in NIF);
- `offset`: the absolute byte offset in the file (-1 if unknown);
- `loc`: file, record, channel set, trace, header block index and field name, each -1 or
  empty when not applicable;
- `msg`: a sentence for humans.

`$d` gives a one-line form (`warning badValue @4340 [record.sgd, record 0, field ...]: ...`).
A `DiagLog` has `len`, `[]`, `items`, `count(severity)`, `hasErrors` (an error or fatal
entry), `isFatal`, and `toNif` / `writeNif` (and `readDiagnostics` / `parseDiagnostics` to
read them back). `writeNif` raises `IOError` on a write or final flush failure,
which leaves the file incomplete.

In SEG-D Rev 0, a nonzero trace header extension count warns at byte 10 of the trace
header. The reader still uses the stated count to locate the samples. Rev 1 trace header
extensions have no count in the channel set descriptor. Starting with Rev 2, a mismatch
between the trace and descriptor counts warns.

Demultiplexing a Rev 0 file can add an extension to store the measured sample count.
The same warning appears when the copy is reopened, including the copy made by `openSeismic`.

## A damaged file, end to end

Here the last trace of a copy of `survey.sgy` is cut short, as an interrupted copy
would leave it. The index walk stops at the cut with a `fatal` `truncated` entry that names
the trace and the byte offset; the index holds every trace before it, and those read
normally.

```nim
import parseSEG

let whole = readFile("survey.sgy")
writeFile("cut.sgy", whole[0 ..< whole.len - 1000])   # lose the last 1000 bytes

var f = openSeismic("cut.sgy")
for d in f.log: echo d
let last = f.log[f.log.len - 1]
doAssert f.log.isFatal and last.code == dcTruncated and last.loc.trace == 199
doAssert f.len == 199                                # every complete trace is indexed

var log: DiagLog
let data = f.readTraces(0 ..< f.len, log)            # the healthy part reads cleanly
doAssert log.len == 0 and data.shape == [199, 2001]
```

When an index has a fatal diagnostic, use `f.len` and the entry's location to see how
much was indexed. The example above can still read the complete traces.

### Traces that cannot be decoded

A trace that is indexed but cannot be decoded (a sample format the library does not support,
or samples past the end of the mapped file) is handled by the read call, and you choose the
policy:

- `readTraces(f, traces, log)` and `readTracesInto(f, traces, dst, log, row)`: read past it.
  The trace is a zero row, `readTracesInto` counts it in its result, and `log` gets one
  `error` entry with the trace index, byte offset and reason. A `Prefetcher` does the same
  per chunk (`c.failed`, `c.log`).
- `readTraces(f, traces)` without a log: refuse damaged data. It raises `SegFormatError`
  (`SegTruncatedError` for samples past the end) naming the first such trace.
- Check the returned count of failed rows when calling `readTracesInto(f, traces, dst)`.
- `f.summary.decodable` says up front whether every trace's format can be decoded.

## How to act on each code

The table gives each code's stable name (as `$` and NIF print it); the `DiagCode` value is
`dc` and the name capitalized (`cancelled` is `dcCancelled`, `badValue` is `dcBadValue`).

| Code | Typical cause | What to do |
|---|---|---|
| `io` | The OS failed a read or write | Check the path, permissions, free space; usually `fatal` |
| `truncated` | The data ends inside an announced structure (cut copy, interrupted transfer) | Traces before the cut are fine. A SEG-Y or SEG-D trace already cut when the file is opened is left out of the index. A zero row is only a detected cut in `readTraces` with a log or in `readTracesInto`: a SEG-2 trace cut before open, or a trace cut after open once `cutShort` or a read past the new end has found it. A strict `readTraces` raises `SegTruncatedError`. Until the cut is known, a mapped page can still hold the old bytes ([viewer.md](viewer.md#a-file-cut-short-while-it-is-open)). Re-copy the file if you can |
| `badValue` | A field outside the spec's range (often harmless, e.g. a GH#3 source set number of 0) | `info`/`warning`: the value is kept as read. Decide per field whether your code relies on it |
| `badBcd` | A BCD field holds a non-decimal nibble | The field reads as -2; fix it with the editor if it matters |
| `inconsistent` | Two headers disagree (counts vs lengths, ...). Also a trace whose own sample count is 0 where the file gives one: it is sized from the SEG-Y binary header, or from its SEG-D channel set's window, in any revision | The message names the values that disagree; check the trace count against what you expect |
| `byteOrder` | The byte order was inferred, not declared (common for little-endian Rev 0/1 SEG-Y) | `info`: nothing to do unless the samples look wrong |
| `unsupportedRevision` | An unknown revision number | Parsed as the nearest known revision; check the summary |
| `unsupportedFormat` | A sample format the library cannot decode | A fatal failure is not a zero row: SEG-Y format 99 stops the index with no traces. An indexed trace is a zero row (`error`) in `readTraces` with a log and in `readTracesInto`; a strict `readTraces` raises `SegFormatError` |
| `unknownBlock` | A header block type the standard does not define | Kept raw (listed as `hbRaw`); nothing is lost |
| `vendorBlock` | A vendor block with no registered decoder | Kept raw; add a vendor map (`docs/design/vendor_maps.md`) to decode it |
| `vendorMap` | A vendor map is malformed or does not fit | Fix the map; the block stays raw |
| `tapeLayout` | Tape marks, labels or block sizes off the spec; a tape image (`.tap`) with a record it cannot frame (a bad record class, a trailer word that differs from its header) | `warning`: usually harmless on disk copies of tapes. `fatal`: the image is damaged there, and the read has what came before |
| `validation` | An operation refused data or options, an import stopped, or a conversion reported loss (`info`) | Read the message. For an import, check `applied`, `refused` and the journal before retrying |
| `multiplexed` | The file holds multiplexed SEG-D, demultiplexed into a temporary copy | `warning`: reads and keys use the copy (`f.demuxPath`); edits need a demultiplexed file |
| `cancelled` | A `Progress` hook returned false during a conversion, or during `readSps` or `readP1`, which keep the records read so far | Transactional path conversions such as `convertFile` leave the destination untouched. A conversion into a caller-supplied sink can leave partial output |
| `indexCache` | `openSeismic(opts = OpenOptions(cache: ...))` did not use the index cache (none, stale, damaged, or a failed read; the message says which) | `info`: the file was indexed; `saveIndex` writes a fresh cache |
| `indexSampled` | `openSeismic` indexed a fixed-length SEG-Y file from its size and checked a sample of its trace headers (the default `verify = vfSampled`; the message says how many) | `info`: nothing to do. Open with `verify = vfFull` to check every header |
| `internal` | A library bug | Please report it with the message |

## Where logs come from

| Operation | Log | Fatal means |
|---|---|---|
| `openSeismic`, `buildIndex` | `f.log` (`f.index.log`) | Not recognized, or the walk stopped (truncation, I/O); the index has what came before |
| `readTraces(..., log)`, `readTracesInto(..., log)` | your `log` | (errors only: one per undecodable trace) |
| `Prefetcher` | each chunk's `c.log` | (errors only, one per failed row) |
| Streaming readers (`openSegy`, `openSegd`) and writers | `r.log`, `w.log` | The stream ended early |
| `HeaderEditor` | `ed.log` | Refused edits (`error`) and journal problems |
| `importHeaders` | `result.log` | The import stopped. Check `applied`, `refused` and the journal for edits that may already have reached the file |
| `convertFile`, `convertSegdRevision` with paths, `copyWithGeometry` (its `log`), `convertWithGeometry` | the returned `DiagLog` | The temporary output was not published to the destination |
| `convertSegy`, `convertSegdRevision` with a sink | the returned `DiagLog` | The sink may hold partial output |
| `rollbackJournal`, `applyJournal` | the returned `DiagLog` | Replay stopped. Read the message and check the file before retrying |
| `SurveyGeometry.addSps` / `addP1`, `readSps`, `readP1` | `g.log`, the file's `log` | |

## Logs as files

Logs serialize to NIF, a small S-expression format, so a batch job can keep them next to its
outputs and a viewer can show them later.

```nim
import parseSEG

var f = openSeismic("record.sgd")
f.log.writeNif("record.diagnostics.nif")
echo readFile("record.diagnostics.nif")
let back = readDiagnostics("record.diagnostics.nif")
doAssert back.len == f.log.len and back.count(sevInfo) == 2
```

A log file is input like any other: `readDiagnostics` raises `IOError` when the file cannot
be read, and it and `parseDiagnostics` raise `SegFormatError`, with the line, for a document
that is damaged or is not a diagnostics log.

```nim
import parseSEG

try:
  discard parseDiagnostics("(.nif27)\n(diagnostics\n (diag warning badValue \"cut sho")
  doAssert false
except SegFormatError as e:
  echo "not a diagnostics log: ", e.msg
```

## A disk that fills at the last write

A disk that fills when the last bytes are written is reported like any other write error.
Header exports, NIF patches, SPS and P1 files, geometry copies and index caches then leave
the existing file as it was. A header import into a copy, a SEG-Y User Data extraction, a
diagnostic log and a vendor-map scaffold are written into the existing file, which a failed
write leaves incomplete (on Windows a failed import copy is removed).
