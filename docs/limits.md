# Limits, errors and common mistakes

## What it does not do

- **No C, Python or other bindings.** It is a Nim library and a command line tool.
- **SEG-2 headers cannot be edited in place** (keyword strings are variable length). Rewrite
  the file: the SEG-2 writer, or `convertFile` with target SEG-2.
- **Joined geometry cannot be written to SEG-2 files.** Convert to SEG-Y and write it there
  (`convertWithGeometry`).
- **Vendor maps do not apply to SEG-2.**
- **SEG-2 is not written to memory** (`openSeismicWriterBytes` has no SEG-2 form). Write a
  file.
- **SEG-2 is not streamed from tape:** its index needs a memory-mapped file.
- **Multiplexed SEG-D cannot be edited or opened from bytes.** Opening it from disk makes a
  demultiplexed temporary copy; `demultiplexSegd` or `copyWithGeometry` gives a
  demultiplexed file to edit.
- **A file opened from bytes cannot be edited or cached** (`openEditor`, `saveIndex`).
- **Coordinates are never rescaled** to another grid unit, and no coordinate system is
  looked up or transformed: `crs` returns what the file says.
- **Tape drives** are supported on Linux and Windows. Tape images work everywhere.
- **One open file is not fully thread-safe.** Sample reads and a few column reads may run in
  parallel; see [thread rules](guide/getting-started.md#thread-rules).

## What an error means

Exceptions report a mistake in the call, a refusal by the operating system, or your own
cancel:

| Exception | What happened | What to do |
|---|---|---|
| `ValueError` | A bad argument: trace out of range, closed file, unknown field, missing keys, something the call does not support | Read the message; it says which |
| `IOError`, `OSError` | A file is missing or cannot be read or written, the disk is full, or a file was cut short or unreadable while it was opened | Fix the path, permissions or space, or copy the file again |
| `SegFormatError` | A strict read (no `log`) met a trace it cannot decode, or a writer was given a value the format cannot hold | Read with a `log` to get a zero row instead, or change the value or output format |
| `SegTruncatedError` | The data ran out, or another program cut the open file short | Get a whole copy, then open it again |
| `SegCancelledError` | Your `Progress` hook returned false | Nothing was left behind; run it again |

A `fatal` diagnostic means that an operation stopped early. `log.isFatal` tests for one.

| Fatal code | What happened | What to do |
|---|---|---|
| `dcUnsupportedFormat` | The file or its sample format was not recognized | Check that it is SEG-Y, SEG-D or SEG-2; if it is, name the standard with `OpenOptions(kind: ...)` |
| `dcTruncated` | The data ends inside a structure | Traces before the cut are indexed and read normally; copy the file again |
| `dcIo` | The operating system failed a read or write | Check the path, permissions and space, then retry |
| `dcValidation` | A writer, converter or import was asked for something the target cannot hold, or forbids | Nothing usable was written; change the options or the data as the message says |
| `dcTapeLayout` | A tape image is damaged and cannot be framed past this point | What came before was read; copy the tape again |
| `dcCancelled` | A `Progress` hook stopped a conversion | Nothing was written; run it again |

A read that stops for another reason is `fatal` too, under the code of what stopped it: the
message says what. [guide/diagnostics.md](guide/diagnostics.md) lists every code, errors and warnings included.

## Common mistakes

- **Expecting an exception for a bad file.** Opening a damaged or unrecognized file
  succeeds. Check the log:

  ```nim
  import parseSEG

  var f = openSeismic("survey.sgy")
  doAssert not f.log.isFatal and f.len > 0
  ```

- **Reading damaged data without a log** raises on the first bad trace. Pass a `DiagLog` to
  get zero rows and one entry per trace:

  ```nim
  import parseSEG

  var f = openSeismic("survey.sgy")
  var log: DiagLog
  let data = f.readTraces(0 ..< 10, log)
  doAssert data.shape[0] == 10 and not log.hasErrors
  ```

- **Catching an exception for an optional field.** `traceField` raises when the field cannot
  be read; `findTraceField` returns an `Option`.
- **Asking for keys or gathers from a file opened without them.** Open with `keys = true`
  (or call `ensureKeys`). Leave it off when you need neither: the index is much smaller.
- **Looping over `traceField`** to read one field of many traces. Use `traceFieldColumn`.
- **Allocating a tensor per chunk.** Read large chunks into a reused tensor
  (`readTracesInto`), or stream with `newPrefetcher(..., workers = N)`.
- **Copying a `SeismicFile`, `Prefetcher`, `SeismicWriter` or `HeaderEditor`.** They can only
  be moved (`move f`). Values that reads return are owned copies and stay valid after
  `close`. A `TraceRows` view reads the index in place, so it lives only as long as its file
  or prefetcher.
- **Keeping data derived from keys after they change.** `keysRevision` goes up when stored
  keys change (`ensureKeys`, `applySurvey`, header edits); tag derived data with it.
- **Importing `parseSEG/private/...`.** `import parseSEG` is the public API.
