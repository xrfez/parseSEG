# Getting started

This page takes you from nothing to decoded samples, and explains the model that every
other guide builds on.

## Build and import

parseSEG needs Nim 2.4 and Arraymancer (the dependency checkouts are pinned in `atlas.lock`;
on a fresh clone run `atlas rep atlas.lock`). From Nim, add `src/` to the search path and
`import parseSEG`: the umbrella module re-exports the whole public API (`docs/api.md`).

```sh
nim test                # the test suite, compiled once; these guides' examples included
nim c -r tests/tfoo.nim # one test file
nim cli                 # bin/parseSEG (command line tool)
```

**CPU target.** parseSEG is compiled into your application, so your build flags decide
its speed. On x86-64, build with `--passC:-march=x86-64-v3` (AVX2, any CPU since Intel
Haswell 2013 / AMD Zen 1 2017) or `--passC:-march=native` for the build machine: the
sample decoders run up to about 2x faster than in a baseline x86-64 build (big-endian
IEEE SEG-Y: 11 → 22 GB/s, SEG-D 8058: 11 → 23 GB/s, little-endian IEEE and 9058: 17 → 23
GB/s, one thread). Use the baseline (no `-march`, or `-march=x86-64`) only for CPUs or VMs
without AVX2, and on Windows with MinGW's gcc (its bug 54412 crashes AVX code; zig cc and
clang are fine). `nim cli` builds for x86-64-v3; `nim nimPortable` is the baseline build.

The examples use four small files that `tools/demofiles.nim` writes with the library's own
writers (`nim c -r --path:src tools/demofiles.nim <dir>`; `tests/tdocs.nim` writes them next
to the examples before it runs them):

| File | What it is |
|---|---|
| `survey.sgy` | SEG-Y Rev 2.1, big-endian, IBM float: a post-stack line of 200 traces of 2001 samples at 2 ms (inline 1001, crosslines 1-200, in trace bytes 13 and 17 as its Layout stanza says) |
| `shot.sgd` | SEG-D Rev 3.0, format 8058, one shot record: 3 auxiliary and 2 seismic traces of 4001 samples at 1 ms, with source and receiver positions |
| `record.sgd` | SEG-D Rev 2.0, format 8058, record 63: one seismic trace of 1000 samples at 2 ms, station numbers but no coordinates, two out-of-range values (info diagnostics) |
| `line.sg2` | SEG-2, little-endian, float32: 24 traces of 1000 samples at 0.5 ms |

## A first program

```nim
import parseSEG

var f = openSeismic("shot.sgd")
echo f.kind, ": ", f.len, " traces in ", f.recordCount, " record(s), up to ",
  f.maxSamples, " samples"
let s = f.summary
echo "revision ", s.revision.major, ".", s.revision.minor, ", format ", s.formatCode,
  ", ", s.sampleIntervalUs, " us"

let samples = f.readTraces(3..4)      # Tensor[float32], shape [2, 4001]
echo samples.shape, " first sample of trace 3: ", samples[0, 0]
for d in f.log: echo d                # problems found while indexing (none here)
f.close()

doAssert f.kind == skSegd and f.len == 5 and samples.shape == [2, 4001]
```

`openSeismic` memory-maps the file, detects the standard (SEG-Y, SEG-D or SEG-2) and walks
the headers once to build the **trace index**. Nothing else is read until you ask for it, so
opening a 40 GB file costs one header walk and about 24 bytes of memory per trace. A
fixed-length SEG-Y file (Rev 1 or later, binary header bytes 3503-3504 = 1) is not walked:
its index is computed from the file size and checked against 64 sampled trace headers, so it
opens in milliseconds whatever its size ([viewer.md](viewer.md#open-a-file-progress-cancel-and-an-index-cache)).

The standard is detected from the file's first bytes, never from its name. A SEG-Y file
whose textual header is not the usual `C` card text (blank, zero-filled, free text) is
recognized by its binary header, and the log has an `info` entry saying so. When a file is
not recognized (`f.kind == skUnknown` and a fatal entry) but you know what it is, name the
standard: `openSeismic(path, opts = OpenOptions(kind: skSegy))` reads it as SEG-Y, and the
log then holds what that reader found.

## The model in ten concepts

**Trace number.** Every trace has one number: its 0-based position in the file, in file
order, across all records. Ranges are Nim slices with both ends included (`0 ..< f.len`,
`1000..1999`); lists of trace numbers (`openArray[int]`, called a *selection*) give any order
you like, such as a gather, a sort order or every other trace. Bad numbers raise
`ValueError`; an empty range must still start inside `0 .. f.len`.

**Record vs trace.** A SEG-D file holds one or more *records* (field records, one per shot
or per acquisition window). Each record has general headers, then its traces. SEG-Y and
SEG-2 files count as one record. `f.recordCount` gives the number of records,
`f.traceEntry(i).record` the record of SEG-D trace `i` (for SEG-2 that field indexes the
sample codec instead), and `recordField(f, record, "gh1.<field>")` reads record headers.

**Channel sets.** Inside a SEG-D record, traces are grouped into channel sets (per scan
type). Each set has a channel type (seismic, or an auxiliary type such as time break or
pilot), a sample interval and a time window. `f.channelSets` describes them;
`f.traceEntry(i).channelSetIndex` and `.channelType` place a trace in one, and
`isSeismic(f.index, i)` tells seismic traces from auxiliary ones. SEG-Y has no channel sets
(`channelSetIndex` is -1).

**The index.** `f.index` (`TraceIndex`) holds one `TraceEntry` per trace (header offset,
header size, sample count, record, channel set, channel type) plus the file-level and
record-level headers, already decoded. It is built once at open and stays in memory. It is
read-only: the procs that take the file (`applySurvey`, `applyGeometry`, `ensureKeys`, the
header editor) change it and keep the keys' revision in step.

**Keys.** `openSeismic(path, keys = true)` also collects each trace's geometry as
`TraceKeys`: source and receiver line, point, index and coordinates, elevations, midpoint,
offset, channel, component and the trace's UTC time; and its timing and kind: the time of
sample 0 (`t0Ms`), the sample interval (`intervalUs`), SEG-Y inline and crossline, the SEG-Y
trace code and a `status` (live, dead, auxiliary or unknown). Values the headers do not give
are NaN (numbers) or 0 (codes). Keys cost 184 bytes per trace and are needed by `gathers`,
`componentGroupIds`, `applySurvey` and the geometry write-back. Without `keys = true`,
`traceKeys(traces)` makes the keys of a few traces on demand, and `ensureKeys` builds them
all later. The stored keys are the one copy of per-trace metadata: a `TraceRows` view
(`rowsOf`) reads them in place for the rows of a sample block.

**Gathers.** `f.gathers` splits the file into runs of traces using the keys and declared sorting.
It recognizes node data packed as receiver gathers. A stacked SEG-Y line such as `survey.sgy`
is one `gkStack` section. A stacked volume has one section per inline, or per crossline when it
is sorted that way. A line numbered 0 counts as unnumbered and joins the line before it (at the
start of the file, the line after it). A section's `sources` and `receivers` are 0: not counted.

**Samples.** Samples come out as Arraymancer tensors shaped `[traces, samples]`, `float32` by
default or `float64` (`readTraces(f, r, float64)`; `f.index.prefersFloat64` says whether
some format would lose precision in float32). Shorter traces are zero-padded to the longest
one in the request. The decoders write straight from the mapped bytes into the tensor.

**Headers by name.** Any header field can be read by name, straight from the map:
`traceField(f, i, "trace.sourceX")`, `recordField(f, r, "gh1.year")`,
`fileField(f, "binary.formatCode")`. `fieldNames(hbSegyTrace)` lists the names of a block
kind. Values are `FieldValue`s (`intVal`, `floatVal` or `text` by `kind`).

**Diagnostics.** Check `f.log` for indexing problems. For samples, choose strict
`readTraces` or pass a log to collect failed trace details while reading. See
[diagnostics.md](diagnostics.md).

**Files change only on an explicit write.** Opening, indexing, reading and joining survey
geometry never touch the file, which is mapped read-only. Bytes on disk change only through
the writers, the converters, or the journaled `HeaderEditor` ([editing.md](editing.md)).

```nim
import std/[math, strutils]
import parseSEG

var f = openSeismic("shot.sgd", keys = true)
for i in 0 ..< f.len:
  let e = f.traceEntry(i)
  let k = f.traceKeys(i)
  echo "trace ", i, ": record ", e.record, ", channel set ", e.channelSetIndex,
    ", type 0x", e.channelType.toHex, (if isSeismic(f.index, i): " seismic" else: " aux"),
    ", receiver ", k.rcvLine, "/", k.rcvPoint
for cs in f.channelSets:
  echo "set ", cs.channelSet, ": type 0x", cs.channelType.toHex(2), ", ", cs.traceCount,
    " traces, ", cs.sampleIntervalUs, " us"
for g in f.gathers:
  echo g.kind, " gather, traces ", g.traces, ", ", g.sources, " source(s), ",
    g.receivers, " receiver(s)"

doAssert not isSeismic(f.index, 0) and isSeismic(f.index, 3)
doAssert f.gathers[0].kind == gkShot and f.traceKeys(3).rcvLine == 100
doAssert not f.traceKeys(0).srcX.isNaN and f.recordField(0, "gh1.fileNumber").intVal == 12
```

## Lifetimes: what you may keep after `close`

A `SeismicFile` owns its mapping. It cannot be copied (the compiler refuses `=copy`), only
moved; when it goes out of scope it unmaps itself, and `close` does that early.

| After `close` | Still works | Raises `ValueError` ("the file is closed") |
|---|---|---|
| In-memory index | `len`, `kind`, `log`, `recordCount`, `maxSamples`, `traceEntry`, `traceKeys(i)` (stored keys), `gathers`, `componentGroupIds`, `textHeader`, `f.index` | |
| Reads from the map | | `readTraces`, `readTracesInto`, `traceField` & co, `traceFieldColumn` & co, `traceKeys(traces)` without stored keys, `sortTraces`, `traceHeaders` & co, `summary`, `sampleIntervalUs`, `copyBytes`, `newPrefetcher`, `saveIndex` |

Tensors, individual `FieldValue`s, header listings and copies made with `copyBytes`
stay valid after the file is closed. `TraceRows` borrows its backing arrays, and
`f.index` is a borrowed reference to the index.

```nim
import parseSEG

var kept: Tensor[float32]
block:
  var f = openSeismic("survey.sgy", keys = true)
  kept = f.readTraces(0..9)
  f.close()
  let sections = f.gathers  # the index outlives the map
  doAssert f.len == 200 and sections.len == 1
  doAssert sections[0].kind == gkStack and sections[0].traces == 0..199
  try:
    discard f.readTraces(0..0)
    doAssert false
  except ValueError as e:
    echo "after close: ", e.msg
echo "the tensor is still ours: ", kept.shape
doAssert kept.shape == [10, 2001]
```

### Ownership and callbacks

| Object | Contract |
|---|---|
| `Prefetcher` | It pins the file's map: closing (or dropping) the file while it runs is safe, and the unmap waits for the prefetcher's `close`. The file's index must not change while it runs (`applySurvey`, `applyGeometry`). |
| `openEditor(f)`, `release(ed)` | Both take ownership (`sink`): the editor takes over the open file, and `release` gives it back. A variable at module top level is a global, so write `openEditor(move f)` and `f = release(move ed)` there ([editing.md](editing.md#editing-a-file-that-is-already-open)). |
| `nextInto`, `tryNextInto`, `recycle` | You hand a chunk's buffer back to the prefetcher, which decodes later chunks into it. In a loop write `p.recycle(move c)`. Keep no raw pointer into a buffer you handed back; a copy or view you kept stays valid (that buffer is just not reused). |
| `Progress`, `ImportOptions.onChange`, `stop` of `vendorColumn` | Each must be `gcsafe`: capture a parameter or a `ref`, not a global (see [viewer.md](viewer.md#open-a-file-progress-cancel-and-an-index-cache)). Each runs on the thread that called the operation. |
| `VendorDecoder` | It must be `gcsafe` too. It is a plain proc and captures nothing: it works from its arguments, not from a global that holds a string, seq, `ref` or `Table`. |

## Thread rules

- These reads may run concurrently on one open `SeismicFile`. This applies to range and
  list overloads.
  - `readTraces` and `readTracesInto`, including sample windows
  - `traceFieldColumnInto`
  - `traceKeysInto` and `headerKeysInto`

  Share the file by pointer. Give each thread its own destination storage, diagnostics
  log and failed-row list as applicable. Keep the file open and its index stable until
  all readers finish. See the [parallel read example](processing.md#read-in-parallel).
- Serialize other read calls, header edits and index changes such as `ensureKeys`,
  `applySurvey` and `applyGeometry`. Use one thread at a time per
  `HeaderEditor` and `SurveyGeometry`.
- Use one thread at a time per writer, file (except for the concurrent reads above) or
  tape device.
- A record or tape backend of your own must have GC-safe methods. Keep its state in the
  object's fields, not in a global that holds a string, seq, `ref` or `Table`, and declare the
  type of a callback it calls `{.gcsafe.}`. An override that touches no such global compiles
  without the pragma. Write `{.gcsafe.}` on it all the same: the compiler then names the global
  or call it cannot accept, instead of saying only that the base method is GC-safe and yours is not.
- Each thread can make and use its own prefetcher on the shared file. A `Prefetcher`
  decodes on its worker thread and has one consumer thread. Call `next`, `tryNext`,
  `nextInto`, `tryNextInto`, `recycle`, `seek` and `close` on that consumer thread.
  See the [read-ahead lifetime rules](viewer.md#read-ahead-without-blocking-the-ui).
- A `Progress` hook is called on the thread that runs the operation (the opening or
  converting thread), never on a worker.

## Where next

- Building a viewer: [viewer.md](viewer.md).
- Batch or HPC processing: [processing.md](processing.md).
- Editing headers in place, patches and journals: [editing.md](editing.md).
- Converting between standards, survey files and geometry: [conversion.md](conversion.md).
- Understanding the diagnostics: [diagnostics.md](diagnostics.md).
