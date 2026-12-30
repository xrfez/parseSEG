## SEG-Y interval resolution through the reader, index, editor and cache.
## On devel the count and interval fallbacks disagreed, and zero meant a
## measured interval on some paths. Reverting each precedence check also
## fails the corresponding fixed, extended, standard or binary case below.
## The original editor refresh loaded unrelated headers after a trace edit
## and recovered agreement by scanning even when the file opened mixed.
## With interval refresh deferred for the filling edit, the stored keys and
## shared interval still report the original interval on return.
## With an unknown baseline excluded, a singleton stayed unknown after editing.
## Tracking only replay writes missed the net-zero binary entries on undo.
## Refreshing on the field name alone made unchanged intervals load distant headers.

import std/[assertions, importutils, math, options, os, sets, strutils]

import parseSEG
import parseSEG/io/memsink
import parseSEG/model/indextypes
from parseSEG/model/traceindex import unsafeCache
from parseSEG/private/readcache import BlockBytes, dropUnpinned, holds

import ./utils/testutils

type TraceSpec = tuple[ns, dt: uint16, extDt: float64]

proc fixture(
    path: string,
    major: uint8,
    order: ByteOrder,
    traces: openArray[TraceSpec],
    fixed = false,
    extensions = false,
    binaryDt = 2000'u16,
    binaryExtDt = 0.0,
) =
  let f = SegyFile(
    byteOrder: order,
    revision: SegyRevision(major: major, minor: uint8(major == 2)),
    format: some(sfInt16),
    text: initTextHeader(teAscii),
    binary: SegyBinaryHeader(
      segyMajor: major,
      segyMinor: uint8(major == 2),
      formatCode: 3,
      samplesPerTrace: 2,
      sampleInterval: binaryDt,
      extSampleInterval: binaryExtDt,
      fixedLengthTraces: int16(fixed),
      maxAddlTraceHeaders: uint32(extensions),
      byteOrderMarker: ByteOrderMarker,
    ),
  )
  let sink = openDiskSink(path)
  var w = openSegyWriter(sink, f, SegyWriteOptions(byteOrder: order, lenient: true))
  for i, spec in traces:
    var t = SegyTrace(
      index: i,
      numSamples: int(if spec.ns == 0 or fixed: 2'u16 else: spec.ns),
      header: SegyTraceHeader(numSamples: spec.ns, sampleInterval: spec.dt),
      hasExt1: extensions,
    )
    if extensions:
      t.ext1 = initTraceHeaderExt1()
      t.ext1.extSampleInterval = spec.extDt
    t.samples = newSeq[byte](t.numSamples * 2)
    w.writeTrace(t)
  w.close()
  sink.close()

proc check(actual, expected: float64, where: string, failures: var seq[string]) =
  if not (actual == expected or (actual.isNaN and expected.isNaN)):
    failures.add where & " expected " & $expected & ", got " & $actual

proc checkFile(
    path: string,
    expected: openArray[float64],
    common: float64,
    sampled: bool,
    failures: var seq[string],
) =
  let name = path.extractFilename
  let src = openDiskSource(path)
  var r = openSegy(src)
  var t: SegyTrace
  for i, dt in expected:
    doAssert r.readTrace(t), name & " reader missed trace " & $i & ": " & $r.log
    check(t.sampleInterval, if dt.isNaN: 0.0 else: dt, name & " reader " & $i, failures)
    check(traceKeys(r.file, t).intervalUs, dt, name & " decoded keys " & $i, failures)
  doAssert not r.readTrace(t) and not r.log.isFatal, $r.log
  src.close()
  for mode in [vfFull, vfSampled]:
    var f = openSeismic(path, opts = OpenOptions(verify: mode))
    var stored = openSeismic(path, keys = true, opts = OpenOptions(verify: mode))
    let label = name & " " & $mode
    doAssert f.len == expected.len and stored.len == f.len, label & ": " & $f.log
    var wasSampled = false
    for d in f.log:
      if d.code == dcIndexSampled:
        wasSampled = true
    doAssert wasSampled == (sampled and mode == vfSampled), label
    check(f.index.segyIntervalUs, common, label & " index", failures)
    check(f.summary.sampleIntervalUs, common, label & " summary", failures)
    let rows = stored.rowsOf(0 ..< f.len)
    for i, dt in expected:
      check(f.sampleIntervalUs(i), dt, label & " accessor " & $i, failures)
      check(f.traceKeys(i .. i)[0].intervalUs, dt, label & " on demand " & $i, failures)
      check(stored.traceKeys(i).intervalUs, dt, label & " keys at open " & $i, failures)
      check(rows.traceKeys(i).intervalUs, dt, label & " rows " & $i, failures)
    f.ensureKeys()
    for i, dt in expected:
      check(f.traceKeys(i).intervalUs, dt, label & " ensureKeys " & $i, failures)
    stored.close()
    f.close()

proc main*() =
  let tmp = scratchDir("parseseg_toneinterval")
  var failures: seq[string]
  for major in [0'u8, 1, 2]:
    for order in [boBig, boLittle]:
      let path = tmp / ("regular-" & $major & "-" & $ord(order) & ".sgy")
      fixture(path, major, order, [(2'u16, 0'u16, 0.0), (0'u16, 0'u16, 0.0)])
      checkFile(path, [2000.0, 2000.0], 2000, false, failures)
      let unknown = tmp / ("unknown-" & $major & "-" & $ord(order) & ".sgy")
      fixture(unknown, major, order, [(2'u16, 0'u16, 0.0)], binaryDt = 0)
      checkFile(unknown, [NaN], NaN, false, failures)
  let rev0 = tmp / "rev0-ignores-fixed-flag.sgy"
  fixture(rev0, 0, boBig, [(2'u16, 1250'u16, 0.0)], fixed = true)
  var rev0Bytes = readFile(rev0)
  rev0Bytes[3503] = '\1' # Rev 0 leaves these bytes unassigned.
  writeFile(rev0, rev0Bytes)
  checkFile(rev0, [1250.0], 1250, false, failures)
  let ext = tmp / "extensions.sgy"
  fixture(
    ext,
    2,
    boLittle,
    [(2'u16, 1250'u16, 500.5), (3'u16, 1250'u16, NaN), (1'u16, 0'u16, NaN)],
    extensions = true,
    binaryExtDt = 2000.5,
  )
  checkFile(ext, [500.5, 1250, 2000.5], NaN, false, failures)
  let sampled = tmp / "fixed-sampled.sgy"
  fixture(sampled, 1, boBig, [(2'u16, 0'u16, 0.0)], fixed = true, binaryDt = 0)
  checkFile(sampled, [NaN], NaN, true, failures)
  let fixed = tmp / "fixed.sgy"
  fixture(
    fixed,
    2,
    boBig,
    [(2'u16, 1250'u16, 500.5)],
    fixed = true,
    extensions = true,
    binaryExtDt = 2000.5,
  )
  checkFile(fixed, [2000.5], 2000.5, false, failures)

  block empty_fixed_editor:
    let path = tmp / "empty.sgy"
    fixture(path, 1, boBig, [], fixed = true)
    var ed = openEditor(path)
    doAssert ed.setFileField("binary.sampleInterval", 3000)
    check(ed.file.index.segyIntervalUs, NaN, "empty fixed edit", failures)
    ed.close()

  block interval_edits_without_keys:
    for access in [faMapped, faUnmapped]:
      let path = tmp / ("edit-interval-" & $access & ".sgy")
      fixture(path, 2, boLittle, [(2'u16, 0'u16, 0.0), (2'u16, 0'u16, 0.0)])
      var ed = openEditor(path, access = access)
      doAssert ed.setTraceField(0, "trace.sampleInterval", 3000)
      check(ed.file.index.segyIntervalUs, NaN, "one trace away", failures)
      doAssert ed.setTraceField(0, "trace.sampleInterval", 0)
      check(ed.file.index.segyIntervalUs, 2000, "one trace back", failures)
      doAssert ed.setTraceField(0, "trace.sampleInterval", 3000)
      doAssert ed.setTraceField(1, "trace.sampleInterval", 4000)
      doAssert ed.setTraceField(1, "trace.sampleInterval", 0)
      check(ed.file.index.segyIntervalUs, NaN, "one of two traces back", failures)
      ed.beginBatch()
      doAssert ed.setTraceField(0, "trace.sampleInterval", 0)
      doAssert ed.setTraceField(1, "trace.sampleInterval", 3000)
      doAssert ed.setTraceField(1, "trace.sampleInterval", 0)
      check(ed.file.index.segyIntervalUs, NaN, "batch before flush", failures)
      doAssert ed.endBatch()
      check(ed.file.index.segyIntervalUs, 2000, "batch restores agreement", failures)
      let field =
        if access == faMapped: "binary.sampleInterval" else: "binary.extSampleInterval"
      doAssert ed.setFileField(field, 4000)
      doAssert ed.setTraceField(0, "trace.sampleInterval", 2000)
      check(
        ed.file.index.segyIntervalUs, NaN, "differs from the new baseline", failures
      )
      doAssert ed.setTraceField(0, "trace.sampleInterval", 0)
      check(ed.file.index.segyIntervalUs, 4000, "new binary baseline", failures)
      doAssert not ed.rollbackJournal().hasErrors
      check(
        ed.file.index.segyIntervalUs, 2000, "binary rollback resets baseline", failures
      )
      doAssert not ed.applyJournal().hasErrors
      check(
        ed.file.index.segyIntervalUs, 4000, "binary replay resets baseline", failures
      )
      ed.close()

  block unknown_interval_editor:
    privateAccess(HeaderEditor)
    let path = tmp / "mixed-edit.sgy"
    fixture(path, 1, boBig, [(2'u16, 0'u16, 0.0), (2'u16, 3000'u16, 0.0)])
    var ed = openEditor(path)
    doAssert ed.setTraceField(1, "trace.sampleInterval", 0)
    check(
      ed.file.index.segyIntervalUs, NaN, "initially mixed after trace edit", failures
    )
    doAssert ed.intervalDeviations.len == 0,
      "an unknown baseline accumulated deviations"
    doAssert not ed.rollbackJournal().hasErrors
    doAssert not ed.applyJournal().hasErrors
    check(
      ed.file.index.segyIntervalUs, NaN, "initially mixed after trace redo", failures
    )
    ed.close()
    ed = openEditor(path)
    check(ed.file.index.segyIntervalUs, 2000, "agreement after reopen", failures)
    ed.close()

  block singleton_interval_editor:
    let path = tmp / "single-edit.sgy"
    fixture(path, 2, boLittle, [(2'u16, 0'u16, 0.0)], extensions = true)
    var ed = openEditor(path)
    doAssert ed.setTraceField(0, "ext1.extSampleInterval", 3000.5)
    check(ed.file.index.segyIntervalUs, 3000.5, "singleton extension edit", failures)
    doAssert ed.setFileField("binary.timeBasisCode", 1)
    check(ed.file.index.segyIntervalUs, 3000.5, "unrelated binary edit", failures)
    doAssert not ed.rollbackJournal().hasErrors
    check(ed.file.index.segyIntervalUs, 2000, "singleton extension rollback", failures)
    doAssert not ed.applyJournal().hasErrors
    check(ed.file.index.segyIntervalUs, 3000.5, "singleton extension replay", failures)
    ed.close()
    let unknown = tmp / "single-unknown-edit.sgy"
    fixture(unknown, 1, boBig, [(2'u16, 0'u16, 0.0)], binaryDt = 0)
    ed = openEditor(unknown)
    doAssert ed.setTraceField(0, "trace.sampleInterval", 2000)
    check(
      ed.file.index.segyIntervalUs, 2000, "singleton with unknown starting interval",
      failures,
    )
    doAssert not ed.rollbackJournal().hasErrors
    check(ed.file.index.segyIntervalUs, NaN, "unknown singleton undo", failures)
    doAssert not ed.applyJournal().hasErrors
    check(ed.file.index.segyIntervalUs, 2000, "unknown singleton redo", failures)
    ed.close()

  block binary_interval_replay_with_a_net_zero_change:
    let path = tmp / "net-zero-binary-interval.sgy"
    fixture(path, 1, boBig, [(2'u16, 0'u16, 0.0), (2'u16, 0'u16, 0.0)])
    let original = readFile(path)
    var ed = openEditor(path)
    doAssert ed.setTraceField(0, "trace.sampleInterval", 3000)
    doAssert ed.setFileField("binary.sampleInterval", 4000)
    doAssert ed.setFileField("binary.sampleInterval", 2000)
    doAssert not ed.rollbackJournal().hasErrors
    doAssert readFile(path) == original
    check(ed.file.index.segyIntervalUs, 2000, "net-zero binary interval undo", failures)
    doAssert not ed.applyJournal().hasErrors
    check(ed.file.index.segyIntervalUs, NaN, "net-zero binary interval redo", failures)
    ed.close()

  block interval_at_the_batch_limit:
    let path = tmp / "interval-batch-limit.sgy"
    var traces = newSeq[TraceSpec](4096)
    for spec in traces.mitems:
      (spec.ns, spec.dt) = (2'u16, 3000'u16)
    traces[^1].dt = 0
    fixture(path, 1, boBig, traces)
    var ed = openEditor(openSeismic(path, keys = true))
    let last = ed.file.len - 1
    ed.beginBatch()
    for i in 0 ..< last:
      doAssert ed.setTraceField(i, "trace.sourceX", 1)
    doAssert ed.setTraceField(last, "trace.sampleInterval", 3000)
    check(
      ed.file.traceKeys(last).intervalUs,
      3000,
      "stored key at the batch limit",
      failures,
    )
    check(
      ed.file.index.segyIntervalUs, 3000, "shared interval at the batch limit", failures
    )
    doAssert ed.endBatch()
    ed.close()

  when not defined(parseSegReadCacheStress):
    block trace_edits_load_only_local_headers:
      let path = tmp / "distant-interval-edit.sgy"
      const batchLimit = 4096 # The editor automatically flushes at this many writes.
      var traces = newSeq[TraceSpec](batchLimit)
      for spec in traces.mitems:
        spec.ns = 2
      fixture(path, 2, boBig, traces, binaryExtDt = 2000)
      var ed = openEditor(openSeismic(path, opts = OpenOptions(access: faUnmapped)))
      let cache = ed.file.unsafeCache
      let last = ed.file.len - 1
      let distant = ed.file.traceEntry(last div 2).offset
      cache.dropUnpinned()
      doAssert not cache.holds(distant, distant + TraceHeaderSize)
      doAssert ed.setFileField("binary.sampleInterval", 2000)
      check(ed.file.index.segyIntervalUs, 2000, "unchanged binary interval", failures)
      if cache.holds(distant, distant + TraceHeaderSize):
        failures.add "unchanged binary interval loaded a distant trace header"
        cache.dropUnpinned()
      doAssert ed.setFileField("binary.timeBasisCode", 1)
      doAssert not cache.holds(distant, distant + TraceHeaderSize),
        "changing binary time basis loaded a distant trace header"
      doAssert ed.setTraceField(last, "trace.sampleInterval", 3000)
      check(ed.file.index.segyIntervalUs, NaN, "distant edit", failures)
      doAssert not cache.holds(distant, distant + TraceHeaderSize),
        "a single trace interval edit loaded a distant trace header"
      ed.beginBatch()
      doAssert ed.setTraceField(last, "trace.sampleInterval", 0)
      doAssert ed.endBatch()
      check(
        ed.file.index.segyIntervalUs, 2000, "distant batch restores agreement", failures
      )
      doAssert not cache.holds(distant, distant + TraceHeaderSize),
        "a batched trace interval edit loaded a distant trace header"
      doAssert not ed.rollbackJournal().hasErrors
      doAssert not ed.applyJournal().hasErrors
      doAssert ed.setTraceField(last, "trace.sampleInterval", 3500)
      doAssert not ed.rollbackJournal().hasErrors
      check(ed.file.index.segyIntervalUs, 2000, "distant trace undo", failures)
      doAssert not cache.holds(distant, distant + TraceHeaderSize),
        "a trace-only journal rollback loaded a distant trace header"
      doAssert not ed.applyJournal().hasErrors
      check(ed.file.index.segyIntervalUs, NaN, "distant trace redo", failures)
      doAssert not cache.holds(distant, distant + TraceHeaderSize),
        "a trace-only journal replay loaded a distant trace header"
      cache.dropUnpinned()
      let local = last div 4
      let nextBlock = (ed.file.traceEntry(local).offset div BlockBytes + 1) * BlockBytes
      doAssert ed.setTraceField(local, "trace.sampleInterval", 3500)
      doAssert not cache.holds(nextBlock, nextBlock + 1),
        "a trace interval refresh read ahead into the next cache block"
      doAssert not ed.rollbackJournal().hasErrors
      ed.beginBatch()
      for trace in 0 ..< last:
        doAssert ed.setTraceField(trace, "trace.sourceX", 1)
      doAssert ed.setTraceField(last, "trace.sampleInterval", 3500)
      check(ed.file.index.segyIntervalUs, NaN, "interval at batch limit", failures)
      doAssert ed.endBatch()
      cache.dropUnpinned()
      doAssert ed.setFileField("binary.sampleInterval", 4000)
      doAssert ed.file.index.segy.binary.sampleInterval == 4000
      check(
        ed.file.index.segyIntervalUs, NaN, "unchanged effective binary interval",
        failures,
      )
      if cache.holds(distant, distant + TraceHeaderSize):
        failures.add "overridden binary interval loaded a distant trace header"
      ed.close()

  block edit_and_copy:
    let path = tmp / "edit.sgy"
    fixture(path, 1, boBig, [(2'u16, 0'u16, 0.0), (2'u16, 3000'u16, 0.0)])
    let original = readFile(path)
    let sink = openMemSink("copy")
    doAssert not copySegy(path, sink).isFatal
    doAssert sink.takeBytes() == readBytes(path)
    for keys in [false, true]:
      var ed = openEditor(openSeismic(path, keys = keys), tmp / ($keys & ".nif"))
      let rows = ed.file.rowsOf(0 .. 1)
      let intervalAt = int(ed.file.traceEntry(1).offset) + 116
      doAssert ed.file.traceField(0, "trace.sampleInterval").toFloat == 0
      doAssert ed.setFileField("binary.sampleInterval", 3000)
      check(ed.file.sampleIntervalUs(0), 3000, "single binary edit accessor", failures)
      check(ed.file.index.segyIntervalUs, 3000, "single binary edit index", failures)
      if keys:
        check(
          rows.traceKeys(0).intervalUs, 3000, "single binary edit stored keys", failures
        )
        check(float64(ed.file.keysRevision), 1, "single binary edit revision", failures)
      doAssert ed.setTraceField(1, "trace.sampleInterval", 0)
      check(
        ed.file.traceKeys(1 .. 1)[0].intervalUs,
        3000,
        "single trace edit to zero",
        failures,
      )
      ed.beginBatch()
      doAssert ed.setTraceField(1, "trace.sampleInterval", 3500)
      doAssert ed.setFileField("binary.sampleInterval", 4000)
      doAssert ed.endBatch()
      check(
        ed.file.traceKeys(0 .. 0)[0].intervalUs, 4000, "batch binary edit", failures
      )
      check(
        ed.file.traceKeys(1 .. 1)[0].intervalUs,
        3500,
        "batch trace edit from zero",
        failures,
      )
      check(ed.file.summary.sampleIntervalUs, NaN, "batch edit summary", failures)
      if keys:
        check(float64(ed.file.keysRevision), 3, "batch binary edit revision", failures)
      ed.beginBatch()
      doAssert ed.setTraceField(1, "trace.sampleInterval", 0)
      doAssert ed.endBatch()
      check(
        ed.file.summary.sampleIntervalUs,
        if keys: 4000.0 else: NaN,
        "batch trace edit after a mixed binary refresh",
        failures,
      )
      var edited = original
      edited[3216] = char(4000 shr 8)
      edited[3217] = char(4000 and 255)
      edited[intervalAt] = '\0'
      edited[intervalAt + 1] = '\0'
      doAssert readFile(path) == edited
      doAssert not ed.rollbackJournal().hasErrors
      check(ed.file.traceKeys(0 .. 0)[0].intervalUs, 2000, "undo stored keys", failures)
      check(ed.file.index.segyIntervalUs, NaN, "undo index", failures)
      if keys:
        check(float64(ed.file.keysRevision), 5, "undo revision", failures)
      doAssert not ed.applyJournal().hasErrors
      check(ed.file.traceKeys(0 .. 0)[0].intervalUs, 4000, "redo stored keys", failures)
      check(ed.file.index.segyIntervalUs, 4000, "redo index", failures)
      doAssert not ed.rollbackJournal().hasErrors
      ed.close()
      doAssert readFile(path) == original

  block saved_index:
    let path = tmp / ("regular-1-" & $ord(boBig) & ".sgy")
    let cache = path & ".pidx"
    var f = openSeismic(path, keys = true)
    f.saveIndex(cache)
    f.close()
    f = openSeismic(path, keys = true, opts = OpenOptions(cache: cache))
    doAssert "was not used" notin $f.log, $f.log
    check(f.traceKeys(0).intervalUs, 2000, "saved keys", failures)
    check(f.index.segyIntervalUs, 2000, "saved index", failures)
    f.close()
    let bytes = readFile(cache)
    if "(version 6)" in bytes:
      writeFile(cache, bytes.replace("(version 6)", "(version 5)"))
    f = openSeismic(path, keys = true, opts = OpenOptions(cache: cache))
    if "another version" notin $f.log:
      failures.add "version 5 cache was accepted"
    check(f.traceKeys(0).intervalUs, 2000, "rebuilt keys", failures)
    f.close()

  block conversion:
    let src = tmp / ("regular-1-" & $ord(boBig) & ".sgy")
    let segy = tmp / "converted.sgy"
    let log = convertFile(src, segy, ConvertOptions(revision: SegyRevision(major: 2)))
    doAssert not log.hasErrors, $log
    var f = openSeismic(segy)
    # On disk only the trace that also leaves the count to the binary header
    # gets its interval filled by the revision converter.
    doAssert f.traceField(0, "trace.sampleInterval").toFloat == 0,
      "revision conversion filled an explicit-count trace interval"
    doAssert f.traceField(1, "trace.sampleInterval").toFloat == 2000
    f.close()
    let seg2 = tmp / "converted.sg2"
    let seg2Log = convertToSeg2(src, seg2)
    doAssert not seg2Log.isFatal, $seg2Log
    f = openSeismic(seg2)
    for i in 0 .. 1:
      doAssert f.sampleIntervalUs(i) == 0, "SEG-2 conversion changed SAMPLE_INTERVAL"
    f.close()

  doAssert failures.len == 0, "\n" & failures.join("\n")

when isMainModule:
  main()
