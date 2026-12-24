# Conventions

Reading, selecting and writing traces. [The API reference](../api.md) has the signatures.

- **Diagnostics and exceptions.** Check `f.log` after `openSeismic`. The strict
  `readTraces` overloads without a log raise `SegFormatError` for an undecodable trace,
  including `SegTruncatedError` for truncated samples. `readTracesInto` returns the
  number of failed rows even without a log. See [diagnostics](diagnostics.md).
- **Bad selections and missing stored keys.** `readTraces` raises `ValueError` for an
  out-of-range trace. `traceKeys(i)` raises it when keys are absent.
- **Field lookup.** `traceField` raises `ValueError` for an unknown or absent field.
  `findTraceField` gives `none` for either. Both calls can still raise on truncation or
  I/O failures. `findChannelSet`, `fieldValue`, `resolveLine` and `relation` also
  return an `Option`.
- **Trace selection.** `readTraces` and `readTracesInto` accept a `Slice[int]` with
  inclusive endpoints or an `openArray[int]` of trace indices. An empty slice must
  start in `0 .. f.len`. For five traces, `5..4` is valid and `7..6` raises
  `ValueError`.
- **Sorting.** `sortTraces` returns a list of trace indices in sorted order. The
  source file stays in its original order.
- **Sample storage.** `readTraces` returns an Arraymancer tensor shaped
  `[traces, samples]`. Its default element type is `float32`. You can request `float64`.
- **SEG-2 rewrites.** `Seg2Writer` normalizes string spacing, zeros reserved bytes and
  regenerates pointer padding. A file from another writer can differ after a rewrite.
- **File access.** `TraceEntry.offset` is a 64-bit byte offset. `openSeismic` indexes
  headers, and sample reads decode the traces you request.

## What to import

- `import parseSEG` gives the whole public API. `PackageVersion` is the package version.
- `parseSEG/codecs` holds the byte codecs (BCD, IBM float, EBCDIC) and the field-layout
  pragmas, which the umbrella leaves out.
- The `parseSEG/<area>/<module>` paths can also be imported one by one.
- `parseSEG/private/` is the library's own: do not import it. A doc comment that starts
  **Internal.** marks a proc a module exports only for the library's use; the umbrella does
  not pass it on.
