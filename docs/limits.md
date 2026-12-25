# Limits, errors and common mistakes

## What it does not do

- **No C, Python or other bindings.** It is a Nim library and a command line tool.
- **SEG P1 does not say whether its points are sources or receivers; the program is told**
  (`addP1`'s `kind`, sources when not said). The command line's `--p1` adds sources.
- **SEG-2 header edits require a rewrite.** The editor and `importHeaders` refuse changes
  to SEG-2 headers. Use `openSeg2Writer` to rewrite the descriptors.
- **SEG-2 geometry write-back.** `writeGeometry`, `copyWithGeometry` and
  `convertWithGeometry` refuse SEG-2. For a SEG-2 copy with joined geometry, open a
  disk writer with `openSeismicWriter(path, like = f)` and pass the joined `TraceKeys`
  to `writeTrace`.
- **Vendor maps cover SEG-Y and SEG-D.** Read SEG-2 keywords with `fileField` or
  `traceField`.
- **The SEG-2 writer takes a file path.** The memory writers support SEG-Y and SEG-D.
- **SEG-2 indexing requires random access.** Use `openSeismic` (mapped or unmapped),
  `openSeismicBytes`, or `buildIndex` with a `MemFileSource`. Tape streams lack the
  random access SEG-2 trace pointers need.
- **Multiplexed SEG-D needs demultiplexing before edits or an in-memory open.**
  `openSeismic` reads it through a temporary demultiplexed copy. Use
  `demultiplexSegd` to write a file you can edit.
- **A file opened with `openSeismicBytes` cannot be edited in place or cached on disk.**
  `openEditor(f)` and `saveIndex` refuse these files.
- **`crs` parses the file's coordinate reference text.** Coordinate transformations
  between reference systems are the caller's job.
- **Tape drives** use the Linux or Windows adapter. Both systems can read SIMH tape images.
- **Tape capacity and protection** are reported as `TapeFullError` and `TapeProtectedError`.
  A full-tape error can occur at the drive's early warning, while there is room for closing marks.
  `endAfterLastFile` requires a drive that counts blocks and marks in its position and a mark
  successfully written in the current run. At the physical end, the final mark can still fail.
  On Linux a full-tape error at a mark can belong to the block before it: the mark is then not
  on the tape, and `endAfterLastFile` ends the tape before that file. A block lost at the
  physical end raises `OSError` on Linux, and `endAfterLastFile` then refuses.
  It always refuses a device derived straight from `TapeDevice`: only the built-in devices
  keep the write history it needs.
- **A Windows drive that reported a reset or a changed tape** is not written to until `rewind`,
  `spaceToEndOfData` or `proveAppendPoint` has succeeded, or the drive is opened anew. Until
  then a write raises `IOError`, whichever call took the report.
- **Appending to a tape** requires a drive that reports its position and counts each
  tape mark as one item. `findAppendPoint` checks the closing marks. `proveAppendPoint`
  checks the recorded end and append positions. A tape image is read-only.
  If the drive reports a wrong position, or its end of data stands in front of older data
  (a tape written or erased in its middle), a write can overwrite recorded data. Compare the
  [last section](guide/conversion.md#append-after-the-recorded-data) with what the tape
  should hold before writing.
- See the [thread rules](guide/getting-started.md#thread-rules) before sharing an open file.

## What an error means

The exceptions below can arise from caller input, file reads and writes, or cancellation.

| Exception | What happened | What to do |
|---|---|---|
| `ValueError` | A call refused an argument or state, such as a trace out of range, a closed file, an unknown field in `traceField`, or missing stored keys | Read the message for the argument or state that was refused |
| `KeyError` | `blk[name]` asked a `VendorBlock` for a field it did not decode | Check `name in blk` before indexing |
| `IOError`, `OSError` | A file is missing or cannot be read or written, the disk is full, or a file was cut short or unreadable while it was opened | Fix the path, permissions or space, or copy the file again |
| `SegFormatError` | Strict `readTraces` met a trace it could not decode, or a writer was given a value the format cannot hold | Pass a `log` to `readTraces` for zero rows and diagnostics, or change the value or output format |
| `SegTruncatedError` | The data ran out, the open file was cut short, or a mapped read failed | Check the source, then reopen it or get a complete copy |
| `SegCancelledError` | Your `Progress` hook stopped a call such as `openSeismic`, `buildIndex`, `ensureKeys` or `exportHeaders` | Retry the call when ready |

Use `log.isFatal` to check for a fatal diagnostic and read its message before using the result.

| Fatal code | What happened | What to do |
|---|---|---|
| `dcUnsupportedFormat` | Detection, decoding, or the requested conversion could not handle the input | Check the message and the conversion pairs below. If only detection failed and you know the standard, pass `OpenOptions(kind: ...)` to `openSeismic` |
| `dcTruncated` | The data ended inside a structure | Get a complete copy and check the index and log again |
| `dcIo` | The operating system failed a read or write | Check the path, permissions and space |
| `dcValidation` | The operation refused data or options, or an import stopped | Check the message. Edits from `importHeaders` may already have reached the file. Inspect `applied`, `refused` and the journal before retrying |
| `dcTapeLayout` | A tape image record could not be framed | Check the reported offset and get a fresh copy |
| `dcCancelled` | A `Progress` hook stopped the call | See the `cancelled` row of [guide/diagnostics.md](guide/diagnostics.md#how-to-act-on-each-code) |

`convertFile` accepts SEG-Y, SEG-D and SEG-2 inputs for SEG-Y or SEG-2 output.
For SEG-D output it accepts SEG-D and SEG-2. See the full code table in
[guide/diagnostics.md](guide/diagnostics.md).

## Common mistakes

- **Ignoring the open log.** `openSeismic` can return an index with fatal diagnostics,
  for example when the standard was unrecognized. Check the log after opening.

  ```nim
  import parseSEG

  var f = openSeismic("survey.sgy")
  doAssert not f.log.isFatal and f.len > 0
  ```

- **Ignoring failures in sample reads.** `readTraces` without a log raises for an
  undecodable trace. Pass a `DiagLog` for zero rows and a diagnostic per failed trace.
  Check the returned failure count from `readTracesInto` even when you omit the log.

  ```nim
  import parseSEG

  var f = openSeismic("survey.sgy")
  var log: DiagLog
  let data = f.readTraces(0 ..< 10, log)
  doAssert data.shape[0] == 10 and not log.hasErrors
  ```

- **Treating an optional field lookup as an I/O check.** `findTraceField` gives `none`
  for an unknown or absent field. Truncation and I/O exceptions can still propagate.
- **Asking for stored keys from a file opened without them.** `traceKeys(i)` and
  `gathers` need stored keys. Open with `keys = true` or call `ensureKeys`. The
  range and list forms of `traceKeys` can decode the requested keys on demand.
- **Looping over `traceField`** to read one numeric field of many traces. Use
  `traceFieldColumn` for supported numeric trace fields.
- **Allocating a tensor per chunk.** Read large chunks into a reused tensor
  (`readTracesInto`), or stream with `newPrefetcher(..., workers = N)`.
- **Copying a `SeismicFile`, `Prefetcher`, `SeismicWriter` or `HeaderEditor`.** Transfer
  ownership with `move`. A `TraceRows` view borrows its backing arrays. Keep the file
  or prefetcher and its backing index alive and stable. For a list selection, keep
  the list alive and stable too. For synthetic rows, keep both the keys and sample
  count arrays alive and stable.
- **Keeping data derived from keys after they change.** `keysRevision` goes up when stored
  keys change (`ensureKeys`, `applySurvey`, header edits); tag derived data with it.
- **Importing `parseSEG/private/...`.** `import parseSEG` is the public API.
