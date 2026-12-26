## The parseSEG benchmark suite (task 13.2). Reads the files `bench/gen`
## writes and prints Markdown tables (also saved as
## `<data dir>/results-<scale>-<build>.md`).
##
##   suite [--scale=small|full] [--dir=DIR] [section ...]
##
## Sections: `baseline`, `index`, `decode`, `latency`, `threads`, `prefetch`,
## `write`; all of them when none is named. `PARSESEG_BENCH_ACCESS=unmapped`
## (or `mapped`) opens every file so (`OpenOptions.access`; the report's
## name gets the access too). `nim bench` builds this (by
## default `-d:danger -march=native`; `PARSESEG_BENCH_BUILD=release` for the
## shipped x86-64-v3 build) and runs it; see `docs/benchmarks.md` for the
## method.
##
## Warm runs read the file once first so it is in the page cache; cold runs
## drop the file's pages first (`posix_fadvise(POSIX_FADV_DONTNEED)`, after
## unmapping them), so they read from the disk.

import
  std/[
    os, strformat, strutils, random, parseopt, monotimes, times, math, sequtils,
    typedthreads, memfiles, osproc,
  ]
import parseSEG
import parseSEG/model/traceindex as ti
import parseSEG/private/readcache
import ./[specs, harness]

var
  dir = dataDir()
  sc = scale()
  rep: Report
  warmOnly = getEnv("PARSESEG_BENCH_WARM_ONLY") == "1"
    ## Skip the cold (disk-bound) runs, e.g. for before/after builds.
  build = getEnv("PARSESEG_BENCH_BUILD", "danger")
    ## The build `nim bench` made (`danger`, `release` or `portable`).
  access =
    case getEnv("PARSESEG_BENCH_ACCESS")
    of "unmapped": faUnmapped
    of "mapped": faMapped
    else: faAuto
    ## How the files are opened (`OpenOptions.access`): `PARSESEG_BENCH_ACCESS`
    ## is `mapped`, `unmapped` or unset (`faAuto`).

proc benchOpts(verify = vfSampled): OpenOptions =
  OpenOptions(verify: verify, access: access)

const ChunkBytes = 4_000_000
  ## Decode chunks hold this many bytes of float32 samples (1000 traces of
  ## 1000 samples), so files with longer traces compare like with like.

proc pathOf(name: string): string =
  find(name).path(dir, sc)

proc present(name: string): bool =
  let s = find(name)
  s.traces(sc) > 0 and fileExists(s.path(dir, sc))

proc dropCache(f: SeismicFile) =
  ## Cold state for an open file: unmap its pages here (unmapped: empty its
  ## read cache), drop them from the page cache.
  let c = ti.unsafeCache(f)
  if c != nil:
    c.dropUnpinned()
  else:
    dropMapping(ti.unsafeMemory(f), int(ti.mappedSize(f)))
  evict(f.path)

proc samplesOf(f: SeismicFile): float =
  var n = 0
  for e in f.index.entries:
    n += int(e.numSamples)
  float(n)

func formatName(s: Spec): string =
  case s.container
  of cSegy:
    let names = ["", "IBM float", "int32", "int16", "", "IEEE float"]
    "SEG-Y " & $s.format & " (" & names[s.format] & (if s.littleEndian: ", LE" else: "") &
      ")"
  of cSegd21:
    "SEG-D 2.1 " & $s.format & (if s.noise: " (random samples)" else: "")
  of cSegd30:
    "SEG-D 3.0 " & $s.format
  of cSeg2:
    "SEG-2 " & $s.format & " (float32, LE)"

# --------------------------------------------------------------- baseline --

var memcpyRate, readRate: float # GB/s, single thread (for the decode table)

proc copyWorker(
    a: (ptr UncheckedArray[byte], ptr UncheckedArray[byte], int)
) {.thread.} =
  copyMem(a[1], a[0], a[2])

proc baseline() =
  rep.heading "Baselines: memory and disk on this machine"
  const N = 1 shl 30
  var src = newSeq[byte](N)
  var dst = newSeq[byte](N)
  for i in countup(0, N - 1, 4096):
    src[i] = byte(i shr 12)
  copyMem(addr dst[0], addr src[0], N) # fault the pages in
  let tCopy = best(5):
    copyMem(addr dst[0], addr src[0], N)
  var acc = 0'u64
  let words = cast[ptr UncheckedArray[uint64]](addr src[0])
  let tRead = best(5):
    var s = 0'u64
    for i in 0 ..< N div 8:
      s += words[i]
    acc += s
  memcpyRate = N / tCopy / 1e9
  readRate = N / tRead / 1e9
  rep.table ["what", "GB/s"]
  rep.row ["memcpy 1 GiB, 1 thread (bytes copied)", gbps(N, tCopy)]
  rep.row ["sum of uint64 over 1 GiB, 1 thread (bytes read)", gbps(N, tRead)]
  for threads in [4, 16, 32]:
    let part = N div threads
    var th =
      newSeq[Thread[(ptr UncheckedArray[byte], ptr UncheckedArray[byte], int)]](threads)
    let t = best(3):
      for k in 0 ..< threads:
        createThread(
          th[k],
          copyWorker,
          (
            cast[ptr UncheckedArray[byte]](addr src[k * part]),
            cast[ptr UncheckedArray[byte]](addr dst[k * part]),
            part,
          ),
        )
      joinThreads(th)
    rep.row [&"memcpy 1 GiB, {threads} threads", gbps(N, t)]
  src = @[]
  dst = @[]
  if present("y-ieee"):
    let p = pathOf("y-ieee")
    let size = float(getFileSize(p))
    proc sumMapped(p: string): uint64 =
      var m = memfiles.open(p)
      defer:
        m.close()
      let w = cast[ptr UncheckedArray[uint64]](m.mem)
      for i in 0 ..< m.size div 8:
        result += w[i]

    warm(p)
    let tMapWarm = best(3):
      acc += sumMapped(p)
    evict(p)
    let tMapCold = timed:
      acc += sumMapped(p)
    evict(p)
    let tReadCold = timed:
      warm(p)
    let tReadWarm = best(3):
      warm(p)
    rep.row ["y-ieee, warm: mmap + sum (fresh map each run)", gbps(size, tMapWarm)]
    rep.row ["y-ieee, warm: read() 8 MiB blocks", gbps(size, tReadWarm)]
    rep.row ["y-ieee, cold: mmap + sum", gbps(size, tMapCold)]
    rep.row ["y-ieee, cold: read() 8 MiB blocks", gbps(size, tReadCold)]
  if acc == 42:
    echo ""
    # keep the sums

# ------------------------------------------------------------------ index --

proc index() =
  rep.heading "Index build and keys (openSeismic)"
  rep.line "Cold: the file's pages dropped first. Warm: best of 3 with the file cached. " &
    "Open: the default `openSeismic` (fixed-length SEG-Y: sampled, O(1)); walk: " &
    "`verify = vfFull` (every header). Memory: managed heap growth (`getOccupiedMem`) " &
    "of the open file, per trace."
  rep.line()
  rep.table [
    "file", "traces", "GB", "cold open ms", "cold first trace ms", "cold walk ms",
    "warm open ms", "walk ms", "ns/trace walk", "keys ms", "ns/trace keys",
    "heap B/trace", "keys heap B/trace", "gathers ms",
  ]
  for name in [
    "y-ieee", "d21-8058", "y-ieee-1m", "d21-8058-1m", "y-ieee-10m", "d21-8058-10m",
    "y-ieee-big",
  ]:
    if not present(name):
      continue
    let p = pathOf(name)
    let size = float(getFileSize(p))
    if warmOnly and find(name).role == rBig:
      continue
    var n = 0
    var cells: seq[string]
    if warmOnly:
      var f = openSeismic(p, opts = benchOpts())
      n = f.len
      f.close()
      cells = @[name, $n, gb(size), "-", "-", "-"]
    else:
      evict(p)
      let tCold = timed:
        var f = openSeismic(p, opts = benchOpts())
        n = f.len
        f.close()
      evict(p)
      let tFirst = timed:
        var f = openSeismic(p, opts = benchOpts())
        discard f.readTraces(0 .. 0)
        f.close()
      evict(p)
      let tWalkCold = timed:
        var f = openSeismic(p, opts = benchOpts(vfFull))
        f.close()
      cells = @[name, $n, gb(size), ms(tCold), ms(tFirst), ms(tWalkCold)]
    if find(name).role == rBig:
      cells.add ["-", "-", "-", "-", "-", "-", "-", "-"]
        # larger than the free page cache
    else:
      warm(p)
      let runs = if n >= 5_000_000: 2 else: 3
      let tWarm = best(runs):
        var f = openSeismic(p, opts = benchOpts())
        f.close()
      let tWalk = best(runs):
        var f = openSeismic(p, opts = benchOpts(vfFull))
        f.close()
      let tKeys = best(runs):
        var f = openSeismic(p, keys = true, opts = benchOpts())
        f.close()
      let m0 = getOccupiedMem()
      var f = openSeismic(p, opts = benchOpts())
      let m1 = getOccupiedMem()
      f.close()
      f = openSeismic(p, keys = true, opts = benchOpts())
      let m2 = getOccupiedMem()
      var gs: seq[Gather]
      let tGathers = timed:
        gs = f.gathers
      f.close()
      cells.add [
        ms(tWarm),
        ms(tWalk),
        &"{tWalk / float(n) * 1e9:.0f}",
        ms(tKeys),
        &"{tKeys / float(n) * 1e9:.0f}",
        &"{float(m1 - m0) / float(n):.1f}",
        &"{float(m2 - m1) / float(n):.1f}",
        &"{ms(tGathers)} ({gs.len})",
      ]
    rep.row cells

# ----------------------------------------------------------------- decode --

func chunkTraces(f: SeismicFile): int =
  ## Traces per decode chunk: `ChunkBytes` of float32 samples.
  max(1, ChunkBytes div (max(1, f.maxSamples) * sizeof(float32)))

proc readAll[T](f: SeismicFile, t: var Tensor[T]): int =
  ## Decodes the whole file, `t.shape[0]` traces at a time.
  let chunk = t.shape[0]
  var i = 0
  while i < f.len:
    let n = min(chunk, f.len - i)
    result += f.readTracesInto(i ..< i + n, t)
    i += n

proc decode() =
  rep.heading "Sequential decode throughput (readTracesInto, 4 MB chunks, 1 thread)"
  rep.line &"GB/s of file bytes. Chunks of {ChunkBytes div 1_000_000} MB of float32 samples " &
    "(1000 traces of 1000 samples, 250 of the SEG-2 file's 4000). First pass: right after " &
    "`openSeismic` (pages not touched yet fault in); mapped: best of 3 later passes. " &
    "memcpy baseline: " & &"{memcpyRate:.1f} GB/s, read baseline {readRate:.1f} GB/s."
  rep.line()
  rep.table [
    "file", "format", "GB", "cold GB/s", "first pass GB/s", "mapped GB/s", "Msamples/s",
    "% of memcpy", "float64 GB/s",
  ]
  for s in benchFiles:
    if s.role != rFormat or not present(s.name):
      continue
    let p = s.path(dir, sc)
    let size = float(getFileSize(p))
    var f = openSeismic(p, opts = benchOpts())
    doAssert f.log.count(sevError) + f.log.count(sevFatal) == 0,
      s.name & ": " & $f.log[0]
    let samples = f.samplesOf
    var t = newTraceTensor[float32](f.chunkTraces, f.maxSamples)
    var cold = "-"
    if not warmOnly:
      f.dropCache()
      let tCold = timed:
        doAssert f.readAll(t) == 0
      cold = gbps(size, tCold)
    f.close()
    warm(p)
    f = openSeismic(p, opts = benchOpts())
    let tFirst = timed:
      doAssert f.readAll(t) == 0
    let tMapped = best(3):
      doAssert f.readAll(t) == 0
    var t64 = newTraceTensor[float64](f.chunkTraces, f.maxSamples)
    let t64Mapped = best(3):
      doAssert f.readAll(t64) == 0
    f.close()
    rep.row [
      s.name,
      formatName(s),
      gb(size),
      cold,
      gbps(size, tFirst),
      gbps(size, tMapped),
      msps(samples, tMapped),
      &"{size / tMapped / 1e9 / memcpyRate * 100:.0f}",
      gbps(size, t64Mapped),
    ]
  if present("y-ieee-big") and not warmOnly:
    let p = pathOf("y-ieee-big")
    let size = float(getFileSize(p))
    evict(p)
    var f = openSeismic(p, opts = benchOpts())
    var t = newTraceTensor[float32](f.chunkTraces, f.maxSamples)
    f.dropCache()
    let tCold = timed:
      doAssert f.readAll(t) == 0
    f.close()
    rep.line()
    rep.line &"y-ieee-big ({gb(size)} GB, larger than the free page cache), cold, " &
      &"1 thread: {gbps(size, tCold)} GB/s."

# ---------------------------------------------------------------- latency --

template sample(xs: var seq[float], body: untyped) =
  xs.add timed(body)

proc row(r: var Report, what: string, xs: openArray[float]) =
  let s = stats(xs)
  r.row [what, $s.n, us(s.p50), us(s.p90), us(s.p99), us(s.max)]

proc latency(name: string) =
  if not present(name):
    return
  let p = pathOf(name)
  warm(p)
  var f = openSeismic(p, opts = benchOpts())
  let n = f.len
  let ns = f.maxSamples
  let per = find(name).perRecord
  var r = initRand(13)
  rep.heading &"Viewer latency on {name} ({n} traces of {ns} samples)"
  rep.line "Warm: file cached (first touch of a page in this map still faults it in). " &
    "Cold: the file's pages dropped from the cache before the run (`dropCache`)."
  rep.line()
  rep.table ["operation", "runs", "p50 µs", "p90 µs", "p99 µs", "max µs"]
  var one = newTraceTensor[float32](1, ns)
  var xs: seq[float]
  for _ in 0 ..< 20_000:
    let i = r.rand(n - 1)
    xs.sample:
      discard f.readTracesInto(i .. i, one)
  rep.row("random single trace, warm (readTracesInto)", xs)
  xs.setLen 0
  for _ in 0 ..< 5_000:
    let i = r.rand(n - 1)
    xs.sample:
      discard f.readTraces(i .. i)
  rep.row("random single trace, warm (readTraces, new tensor)", xs)
  var shot = newTraceTensor[float32](per, ns)
  xs.setLen 0
  for _ in 0 ..< 500:
    let g = r.rand(n div per - 1)
    xs.sample:
      discard f.readTracesInto(g * per ..< (g + 1) * per, shot)
  rep.row(&"shot gather ({per} consecutive traces), warm", xs)
  # A receiver gather: the same channel of every shot (strided traces).
  let shots = min(n div per, 1000)
  var rcv = newTraceTensor[float32](shots, ns)
  xs.setLen 0
  for _ in 0 ..< 200:
    let ch = r.rand(per - 1)
    let sel = toSeq(0 ..< shots).mapIt(it * per + ch)
    xs.sample:
      discard f.readTracesInto(sel, rcv)
  rep.row(&"receiver gather ({shots} traces {per} apart), warm", xs)
  # A time window across many traces: samples 100..199 of 10 000 traces. The
  # API decodes whole traces (the tensor holds samples 0 ..< 200 here), so
  # the window costs the traces' first 200 samples.
  let wt = min(10_000, n)
  var win = newTraceTensor[float32](wt, min(200, ns))
  xs.setLen 0
  for _ in 0 ..< 100:
    let a = r.rand(n - wt)
    xs.sample:
      discard f.readTracesInto(a ..< a + wt, win)
  rep.row(&"window: samples 0..199 of {wt} traces, warm", xs)
  var full = newTraceTensor[float32](wt, ns)
  xs.setLen 0
  for _ in 0 ..< 100:
    let a = r.rand(n - wt)
    xs.sample:
      discard f.readTracesInto(a ..< a + wt, full)
  rep.row(&"{wt} whole traces, warm", xs)
  xs.setLen 0
  for _ in 0 ..< 5_000:
    let i = r.rand(n - 1)
    xs.sample:
      discard f.traceHeaders(i)
  rep.row("trace header listing (traceHeaders), warm", xs)
  let field = if f.kind == skSegy: "trace.sourceX" else: "ext1.receiverPointNumber"
  xs.setLen 0
  for _ in 0 ..< 100:
    let a = r.rand(n - 1000)
    xs.sample:
      for i in a ..< a + 1000:
        discard f.traceField(i, field)
  rep.row(&"header field loop: traceField(i, {field}) for 1000 traces, warm", xs)
  var col = newSeq[float64](1000)
  xs.setLen 0
  for _ in 0 ..< 1000:
    let a = r.rand(n - 1000)
    xs.sample:
      f.traceFieldColumnInto(field, a ..< a + 1000, col)
  rep.row(&"header column: traceFieldColumnInto({field}) of 1000 traces, warm", xs)
  # Cold: drop the pages, then each run touches pages no earlier run touched.
  f.dropCache()
  xs.setLen 0
  for _ in 0 ..< 300:
    let i = r.rand(n - 1)
    xs.sample:
      discard f.readTracesInto(i .. i, one)
  rep.row("random single trace, cold", xs)
  f.dropCache()
  xs.setLen 0
  for _ in 0 ..< 50:
    let g = r.rand(n div per - 1)
    xs.sample:
      discard f.readTracesInto(g * per ..< (g + 1) * per, shot)
  rep.row(&"shot gather ({per} traces), cold", xs)
  f.dropCache()
  xs.setLen 0
  for _ in 0 ..< 20:
    let ch = r.rand(per - 1)
    let sel = toSeq(0 ..< shots).mapIt(it * per + ch)
    xs.sample:
      discard f.readTracesInto(sel, rcv)
  rep.row(&"receiver gather ({shots} traces), cold", xs)
  f.dropCache()
  xs.setLen 0
  for _ in 0 ..< 300:
    let i = r.rand(n - 1)
    xs.sample:
      discard f.traceHeaders(i)
  rep.row("trace header listing, cold", xs)
  f.close()

proc latency() =
  latency("y-ieee-10m")
  latency("d21-8058-10m")

# ---------------------------------------------------------------- threads --

type Job = object
  f: ptr SeismicFile
  first, stop: int
  chunk: int
  failed: int

proc readRange(j: ptr Job) {.thread.} =
  var t = newTraceTensor[float32](j.chunk, j.f[].maxSamples)
  var i = j.first
  while i < j.stop:
    let n = min(j.chunk, j.stop - i)
    j.failed += j.f[].readTracesInto(i ..< i + n, t)
    i += n

proc parallelRead(f: var SeismicFile, threads: int): float =
  var jobs = newSeq[Job](threads)
  var th = newSeq[Thread[ptr Job]](threads)
  let per = (f.len + threads - 1) div threads
  # Per-thread tensors of 1 MB, 256 KB from 16 threads: two SMT siblings
  # share one 512 KB L2, and larger outputs spill from it (perf audit item 10).
  let bytes =
    if threads >= 16:
      256 shl 10
    else:
      1 shl 20
  let chunk = max(1, bytes div (max(1, f.maxSamples) * sizeof(float32)))
  result = timed:
    for k in 0 ..< threads:
      jobs[k] = Job(
        f: addr f,
        first: min(f.len, k * per),
        stop: min(f.len, (k + 1) * per),
        chunk: chunk,
      )
      createThread(th[k], readRange, addr jobs[k])
    joinThreads(th)
  for j in jobs:
    doAssert j.failed == 0

proc threads() =
  rep.heading "Multi-thread scaling: N threads, disjoint trace ranges, one SeismicFile"
  rep.line "Aggregate GB/s of file bytes; each thread decodes into its own tensor: 1 MB " &
    "(256 traces of 1000 samples) up to 8 threads, 256 KB (64 traces) from 16, so two " &
    "SMT siblings' outputs fit their shared L2. Warm: mapped, best of 3. Cold: pages " &
    "dropped before each run."
  rep.line()
  const counts = [1, 2, 4, 8, 16, 32]
  var cols = @["file", "state"]
  for c in counts:
    cols.add $c
  rep.table cols
  for name in ["y-ieee", "y-ibm", "y-int16", "d21-8015", "d21-8058"]:
    if not present(name):
      continue
    let p = pathOf(name)
    let size = float(getFileSize(p))
    warm(p)
    var f = openSeismic(p, opts = benchOpts())
    discard f.parallelRead(8) # map every page
    var cells = @[name, "warm"]
    for c in counts:
      var b = Inf
      for _ in 1 .. 3:
        b = min(b, f.parallelRead(c))
      cells.add gbps(size, b)
    rep.row cells
    if name in ["y-ieee", "d21-8015"]:
      cells = @[name, "cold"]
      for c in counts:
        f.dropCache()
        cells.add gbps(size, f.parallelRead(c))
      rep.row cells
    f.close()

# --------------------------------------------------------------- prefetch --

proc prefetch() =
  rep.heading "Prefetcher vs readTracesInto on the caller's thread"
  rep.line "The consumer only takes chunks (`nextInto`, recycling its buffer). Depth: the " &
    "ring depth used (capped at 4 MB of chunks). Seek: `seek` to a random trace, then " &
    "wait for the first chunk; `quickFirst` makes that chunk a quarter of `chunkTraces`."
  rep.line()
  rep.table [
    "file", "mode", "chunk x depth", "workers", "GB/s", "seek -> first chunk p50 µs",
    "p99 µs",
  ]
  for name in ["y-ieee", "y-ibm", "d21-8015"]:
    if not present(name):
      continue
    let p = pathOf(name)
    let size = float(getFileSize(p))
    warm(p)
    var f = openSeismic(p, opts = benchOpts())
    var t = newTraceTensor[float32](f.chunkTraces, f.maxSamples)
    discard f.readAll(t)
    let tDirect = best(3):
      discard f.readAll(t)
    rep.row [
      name,
      "readTracesInto, caller thread",
      $f.chunkTraces,
      "-",
      gbps(size, tDirect),
      "-",
      "-",
    ]
    for (chunk, depth, workers, quick) in [
      (64, 4, 1, false),
      (256, 4, 1, false),
      (1024, 4, 1, false),
      (256, 16, 1, false),
      (256, 4, 2, false),
      (256, 4, 4, false),
      (256, 4, 1, true),
      (1024, 4, 1, true),
    ]:
      var used = 0
      let tPre = best(3):
        var pf = newPrefetcher[float32](
          f,
          0 ..< f.len,
          chunkTraces = chunk,
          depth = depth,
          workers = workers,
          quickFirst = quick,
        )
        used = pf.depth
        var c: PrefetchChunk[float32]
        var got = 0
        while pf.nextInto(c):
          got += c.count
        doAssert got == f.len
        pf.close()
      var pf = newPrefetcher[float32](
        f,
        0 ..< f.len,
        chunkTraces = chunk,
        depth = depth,
        workers = workers,
        quickFirst = quick,
      )
      var r = initRand(5)
      var xs: seq[float]
      var c: PrefetchChunk[float32]
      for _ in 0 ..< 300:
        let a = r.rand(f.len - 1)
        let t0 = getMonoTime()
        pf.seek(a ..< f.len)
        doAssert pf.nextInto(c)
        xs.add seconds(t0)
      pf.close()
      let s = stats(xs)
      rep.row [
        name,
        if quick: "prefetcher, quickFirst" else: "prefetcher",
        &"{chunk} x {used}",
        $workers,
        gbps(size, tPre),
        us(s.p50),
        us(s.p99),
      ]
    f.close()

# ------------------------------------------------------------------ write --

proc write() =
  rep.heading "Conversion, in-place header edits and geometry write-back"
  rep.table ["operation", "input", "GB in", "s", "GB/s in", "rate"]
  let outDir = dir / "out"
  createDir(outDir)
  for (name, target, label) in [
    ("y-ibm", "segy-ieee", "SEG-Y IBM -> SEG-Y IEEE"),
    ("y-ieee", "segy-keep", "SEG-Y -> SEG-Y (copy, same format)"),
    ("d21-8058", "segy-keep", "SEG-D 2.1 8058 -> SEG-Y"),
    ("d30-8058", "segy-keep", "SEG-D 3.0 8058 -> SEG-Y"),
    ("d21-8015", "segy-keep", "SEG-D 2.1 8015 -> SEG-Y"),
    ("d21-8058", "segd", "SEG-D 2.1 -> SEG-D 3.0"),
    ("s2-ieee", "segy-keep", "SEG-2 -> SEG-Y"),
  ]:
    if not present(name):
      continue
    let p = pathOf(name)
    let size = float(getFileSize(p))
    warm(p)
    let dst = outDir / ("conv-" & name & (if target == "segd": ".sgd" else: ".sgy"))
    var opts = ConvertOptions()
    case target
    of "segy-ieee":
      opts.format = st5
    of "segd":
      opts.target = skSegd
      opts.segd.revision = SegdRevision(major: 3, minor: 0)
    else:
      discard
    var log: DiagLog
    let cpu0 = userCpu()
    let t = timed:
      log = convertFile(p, dst, opts)
    let cpu = userCpu() - cpu0
    if not fileExists(dst) or log.isFatal or log.hasErrors:
      rep.row [
        label & " (refused: " & (if log.len > 0: log[0].msg else: "?") & ")",
        name,
        gb(size),
        "-",
        "-",
        "-",
      ]
    else:
      rep.row [
        label,
        name,
        gb(size),
        &"{t:.2f}",
        gbps(size, t),
        &"{float(getFileSize(dst)) / t / 1e9:.2f} GB/s out; CPU {cpu:.2f} s " &
          &"({size / cpu / 1e9:.1f} GB/s of CPU)",
      ]
    removeFile(dst)
  # In-place edits on a copy of the 1 M trace file.
  for name in ["y-ieee-1m", "d21-8058-1m"]:
    if not present(name):
      continue
    let src = pathOf(name)
    let copy = outDir / ("edit-" & extractFilename(src))
    copyFile(src, copy)
    let journal = copy & ".edits.nif"
    removeFile(journal)
    let field =
      if name.startsWith("y"): "trace.sourceX" else: "ext1.receiverPointNumber"
    var ed = openEditor(copy, journal)
    let n = ed.file.len
    let single = 200
    let tSingle = timed:
      for i in 0 ..< single:
        doAssert ed.setTraceField(i, field, 1000 + i)
    rep.row [
      &"setTraceField {field}, one synced journal entry per edit",
      name,
      gb(float(getFileSize(src))),
      &"{tSingle:.2f}",
      "-",
      &"{float(single) / tSingle:.0f} edits/s",
    ]
    let tBatch = timed:
      ed.beginBatch()
      for i in 0 ..< n:
        doAssert ed.setTraceField(i, field, 2000 + i mod 5000)
      doAssert ed.endBatch()
    rep.row [
      &"setTraceField {field}, every trace in one batch",
      name,
      "-",
      &"{tBatch:.2f}",
      "-",
      &"{float(n) / tBatch:.0f} edits/s",
    ]
    ed.close()
    removeFile(journal)
    # Geometry write-back: shift every receiver by 1 m, write it.
    var f = openSeismic(copy, keys = true)
    for k in f.mindex.keys.mitems:
      if f.kind == skSegy:
        k.rcvX += 1
        k.rcvY += 1
        k.srcX += 1
      else:
        k.rcvPoint += 1 # SEG-D 2.1 holds stations, not coordinates
    ed = openEditor(copy, journal)
    var ch: GeometryChanges
    let tGeom = timed:
      ch = ed.writeGeometry(f.index)
    ed.close()
    f.close()
    rep.row [
      "writeGeometry (journaled, batched)",
      name,
      "-",
      &"{tGeom:.2f}",
      "-",
      &"{float(n) / tGeom:.0f} traces/s ({ch.traces} changed)",
    ]
    removeFile(journal)
    removeFile(copy)

# ------------------------------------------------------------------- main --

when isMainModule:
  var sections: seq[string]
  for kind, key, val in getopt():
    case kind
    of cmdLongOption:
      case key
      of "scale":
        sc = parseEnum[Scale](val)
      of "dir":
        dir = val
      else:
        quit "unknown option --" & key
    of cmdArgument:
      sections.add key
    else:
      quit "unknown option -" & key
  if sections.len == 0:
    sections =
      @["baseline", "index", "decode", "latency", "threads", "prefetch", "write"]
  rep.line &"# parseSEG benchmarks ({sc} scale, {now().format(\"yyyy-MM-dd HH:mm\")})"
  rep.line()
  rep.line &"{cpuModel()}, {countProcessors()} hardware threads, {memTotalGb():.0f} GB RAM; " &
    &"Nim {NimVersion}; build {build}; data in {dir}."
  for s in sections:
    case s
    of "baseline":
      baseline()
    of "index":
      index()
    of "decode":
      if memcpyRate == 0:
        baseline()
      decode()
    of "latency":
      latency()
    of "threads":
      threads()
    of "prefetch":
      prefetch()
    of "write":
      write()
    else:
      quit "unknown section " & s
  let suffix =
    if access == faAuto:
      ""
    else:
      "-" & $access
  writeFile(dir / &"results-{sc}-{build}{suffix}.md", rep.text)
