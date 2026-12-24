# Conventions

Rules that hold throughout the library. [../api.md](../api.md) has the signatures.

- **Reads never raise on file content.** Problems go into a `DiagLog` (`f.log`, or a read's
  `log`) with a severity, code, byte offset and location
  ([diagnostics.md](diagnostics.md)). A read ends early only when it cannot go on
  (truncation, an I/O failure), and that is logged as `fatal`. A sample read without a log
  argument is the strict form: it raises `SegFormatError` for a trace it cannot decode.
- **Bad arguments raise `ValueError`:** a trace or range out of range, a closed file, or a
  file opened without `keys` where keys are needed.
- **Lookups: a raising form for required data, an `Option` for optional data.**
  `traceField(f, trace, name)` raises `ValueError` with the reason when the field cannot be
  read; `findTraceField(f, trace, name)` returns none. `findChannelSet`, `fieldValue`,
  `resolveLine` and `relation` return an `Option` too. No lookup fills a `var` result.
- **Trace ranges are `Slice[int]`** (`0 ..< f.len`; both ends are included, as in Nim) and
  selections are `openArray[int]`; both parameters are named `traces`. An empty range
  (`a > b`) must still start in `0 .. f.len`: `f.len .. f.len - 1` is valid, `7..6` on five
  traces raises `ValueError`.
- **Sorting is a selection:** a sort gives a list of trace indices, and no data is moved.
- **Samples are Arraymancer tensors** shaped `[traces, samples]` (`float32`, or `float64`
  where it matters). Headers are plain objects that keep their raw bytes, so a write then
  read round trip is byte-identical.
- **Offsets are 64-bit**, and nothing loads a whole file unless asked to (`readSegy`,
  `readSegd`).

## What to import

- `import parseSEG` gives the whole public API. `PackageVersion` is the package version.
- `parseSEG/codecs` holds the byte codecs (BCD, IBM float, EBCDIC) and the field-layout
  pragmas, which the umbrella leaves out.
- The `parseSEG/<area>/<module>` paths can also be imported one by one.
- `parseSEG/private/` is the library's own: do not import it. A doc comment that starts
  **Internal.** marks a proc a module exports only for the library's use; the umbrella does
  not pass it on.
