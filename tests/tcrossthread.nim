## A file opened on one thread and released on another (a viewer opens on a
## job thread and closes on the UI thread), with and without prefetchers,
## needs no `clearCycleRoots`: the record sources and sinks cannot form
## cycles and say so (`{.acyclic.}`), so ORC never lists them as possible
## cycle roots on the thread that made them. Before, `MemFileSource` was
## listed on the opening thread, and releasing it on another made ORC write
## outside that thread's list (AddressSanitizer: heap-buffer-overflow).
## Seen failing with `{.acyclic.}` taken off `MemFileSource`, `DiskSource`,
## `DiskSink`, `TapeImageSource`, `TapeImageSink` or `ImageTape` (the opening thread's
## roots: 1, not 0), and with the `MapRef` of `openMapped` made before the
## source that raised (1000 failed opens: 96 000 bytes left). `nim asan`
## runs this file under ASan/LSan; it also passes under TSan.
## With `gcsafe` absent from the record and tape base methods, Nim reports
## "'writeFiles' is not GC-safe as it calls 'readSegy'".
## Using `std/times.utc` to encode trace or acquisition timestamps left
## a timezone allocation behind on each writer thread under LSan.

import std/[assertions, atomics, os]

import parseSEG

import ./utils/testutils

type Job = object
  path: string
  file: ptr SeismicFile # moved out of the job's thread
  prefetch: bool # also read through a prefetcher on the job's thread
  keys: bool
  roots: Atomic[int] # ORC's possible cycle roots on the job's thread at its end

proc opener(j: ptr Job) {.thread.} =
  j.file[] = openSeismic(j.path, keys = j.keys)
  if j.prefetch:
    var p = newPrefetcher[float32](j.file[], 0 ..< j.file[].len, chunkTraces = 16)
    var c: PrefetchChunk[float32]
    var n = 0
    while p.nextInto(c):
      n += c.count
    doAssert n == j.file[].len
    p.close()
  let roots = GC_prepareOrc()
  j.roots.store(roots)
  # Nothing is listed, but ORC keeps the thread's root buffer (16 KiB) once
  # anything was listed and unlisted on it: std/xmlparser's StringStream,
  # reading the Layout stanza of `survey.sgy`, does that. A collection with
  # an empty list frees it; without one LSan reports it when the process ends.
  if roots == 0:
    GC_runOrc()

proc openOn(path: string, prefetch, keys: bool): (ptr SeismicFile, int) =
  ## Opens `path` on a thread of its own; the file, moved to the caller, and
  ## the roots ORC listed on that thread.
  let slot = createShared(SeismicFile)
  var j = Job(path: path, file: slot, prefetch: prefetch, keys: keys)
  var th: Thread[ptr Job]
  createThread(th, opener, addr j)
  joinThread(th)
  (slot, j.roots.load())

proc release(slot: ptr SeismicFile) =
  reset(slot[]) # destroys the file here: the map, the source, the index
  deallocShared(slot)

type
  ImageSink = ref object of RecordSink
    image: TapeImageSink

  ImageDevice = ref object of TapeDevice
    image: ImageTape

method writeRecordImpl(s: ImageSink, data: openArray[byte]) {.gcsafe.} =
  s.image.writeRecord(data)
  s.offset = s.image.offset

method writeTapeMarkImpl(s: ImageSink) {.gcsafe.} =
  s.image.writeTapeMark()
  s.offset = s.image.offset

method close(s: ImageSink) {.gcsafe.} =
  s.image.close()

method readBlock(
    d: ImageDevice, buf: var openArray[byte], n: var int
): RecordKind {.gcsafe.} =
  d.image.readBlock(buf, n)

method close(d: ImageDevice) {.gcsafe.} =
  d.image.close()

proc checkTrace(f: SeismicFile, kind: SeismicKind, row: array[2, float32]) =
  doAssert f.kind == kind and f.len == 1, $f.log
  let samples = f.readTraces(0 .. 0)
  doAssert samples.shape == [1, row.len]
  for i in 0 ..< row.len:
    doAssert samples[0, i] == row[i]

proc writeFiles(dir: string) {.thread.} =
  block roundTrips:
    const AcquisitionTime = 1_709_186_828.0 # 2024-02-29 06:07:08 UTC
    let row = [1'f32, 2]
    var k = initTraceKeys()
    k.record = 1
    k.intervalUs = 1000
    k.time = AcquisitionTime
    k.rcvLine = 10
    k.rcvPoint = 20
    k.rcvIndex = 1

    let segy = dir / "keys.sgy"
    var yw = openSeismicWriter(segy, SegyOutputOptions())
    yw.writeTrace(k, row)
    doAssert not yw.close().hasErrors
    var y = openSeismic(segy, keys = true)
    checkTrace(y, skSegy, row)
    doAssert y.traceKeys(0).time == AcquisitionTime
    let cache = dir / "keys.pidx"
    y.saveIndex(cache)
    let like = dir / "like.sgy"
    var lw = openSeismicWriter(like, like = y)
    lw.writeTrace(y, 0, row)
    doAssert not lw.close().hasErrors
    y.close()
    var cached = openSeismic(segy, opts = OpenOptions(cache: cache, access: faUnmapped))
    doAssert cached.fromCache
    checkTrace(cached, skSegy, row)
    cached.close()
    var l = openSeismic(like, keys = true)
    checkTrace(l, skSegy, row)
    doAssert l.traceKeys(0).time == AcquisitionTime
    l.close()

    let opts = SegdOutputOptions(
      sampleIntervalUs: 1000, numSamples: row.len, time: AcquisitionTime
    )
    let segd = dir / "keys.sgd"
    # The template needs a receiver Position block for the joined coordinates.
    (k.rcvX, k.rcvY) = (500_000.0, 6_000_000.0)
    var dw = openSeismicWriter(segd, opts)
    dw.writeTrace(k, row)
    doAssert not dw.close().hasErrors
    var d = openSeismic(segd, keys = true)
    checkTrace(d, skSegd, row)
    doAssert d.traceKeys(0).time == AcquisitionTime
    var survey = initSurveyGeometry()
    survey.addReceiver(k.rcvLine, k.rcvPoint, k.rcvIndex, 500_100, 6_000_000)
    doAssert d.applySurvey(survey, overwrite = true) == 1
    let joined = dir / "joined.sgd"
    var jw = openSeismicWriter(joined, like = d)
    jw.writeTrace(d, 0, row, d.traceKeys(0))
    doAssert not jw.close().hasErrors
    d.close()
    var j = openSeismic(joined, keys = true)
    checkTrace(j, skSegd, row)
    doAssert j.traceKeys(0).rcvX == 500_100
    j.close()

    let seg2 = dir / "trace.sg2"
    var fdb = initSeg2File()
    fdb.traceCount = 1
    fdb["ACQUISITION_DATE"] = "29/02/2024"
    fdb["ACQUISITION_TIME"] = "06:07:08"
    var sw = openSeg2Writer(seg2, fdb)
    var trace = Seg2Trace(formatCode: 4)
    trace["SAMPLE_INTERVAL"] = "0.001"
    trace["DELAY"] = "0"
    sw.writeTrace(trace, row)
    sw.close()
    var s = openSeismic(seg2, keys = true)
    checkTrace(s, skSeg2, row)
    doAssert s.traceKeys(0).time == AcquisitionTime
    s.close()
    for (source, suffix, kind) in [
      (seg2, "sgy", skSegy), (seg2, "sgd", skSegd), (segy, "sg2", skSeg2)
    ]:
      let converted = dir / ("converted." & suffix)
      let log = convertFile(source, converted, ConvertOptions(target: kind))
      doAssert not log.hasErrors, $log
      var c = openSeismic(converted, keys = true)
      checkTrace(c, kind, row)
      doAssert c.traceKeys(0).time == AcquisitionTime
      c.close()

    var mw = openSeismicWriterBytes(opts)
    mw.writeTrace(k, row)
    var m = openSeismicBytes(mw.finishBytes(), dir / "bytes.sgd")
    checkTrace(m, skSegd, row)
    m.close()

    let image = dir / "trace.tap"
    let imageSink: RecordSink = ImageSink(name: image, image: openTapeImageSink(image))
    let tape: TapeDevice = newMemoryTape()
    let deviceSink: RecordSink = newDeviceSink(tape)
    for sink in [imageSink, deviceSink]:
      doAssert not copySegy(segy, sink).hasErrors
      sink.close()
    tape.rewind()
    let imageTape: TapeDevice = ImageDevice(name: image, image: openImageTape(image))
    let imageSource: RecordSource = openTapeImageSource(image)
    for source in [imageSource, newDeviceSource(tape), newDeviceSource(imageTape)]:
      let data = readSegy(source)
      doAssert not data.log.hasErrors and data.traces.len == 1, $data.log
      doAssert data.samples[0, 0] == row[0] and data.samples[0, 1] == row[1]
      source.close()
  GC_runOrc()

proc main*() =
  let survey = demoDir() / "survey.sgy"

  block independent_thread_writers:
    let dir = scratchDir("parseseg_thread_writers")
    defer:
      removeDir(dir)
    var workers: array[3, Thread[string]]
    for i in 0 .. workers.high:
      let workerDir = dir / $i
      createDir(workerDir)
      createThread(workers[i], writeFiles, workerDir)
    joinThreads(workers)

  block open_on_a_thread_close_on_another:
    for (prefetch, keys) in [(false, false), (true, false), (false, true), (true, true)]:
      let (slot, roots) = openOn(survey, prefetch, keys)
      doAssert roots == 0,
        "the opening thread lists " & $roots & " possible cycle roots"
      doAssert slot[].len == 200 and slot[].readTraces(0 ..< 4).shape == [4, 2001]
      slot[].close()
      release(slot)

  block prefetcher_on_the_releasing_thread:
    # Opened on a job thread; read ahead, closed and released here, the file
    # first, so the prefetcher's pin releases the map.
    let (slot, roots) = openOn(survey, false, false)
    doAssert roots == 0
    var p =
      newPrefetcher[float32](slot[], 0 ..< slot[].len, chunkTraces = 32, workers = 2)
    var c: PrefetchChunk[float32]
    doAssert p.next(c) and c.count == 32
    slot[].close()
    release(slot)
    var n = c.count
    while p.next(c):
      n += c.count
    doAssert n == 200
    p.close()

  block released_without_close:
    # Dropped (not closed) on another thread than the one that opened it.
    let (slot, roots) = openOn(survey, true, true)
    doAssert roots == 0
    release(slot)

  block sources_and_sinks_on_a_thread:
    # The record sources and sinks themselves, made on a thread and released
    # here.
    type Made = object
      disk: DiskSource
      mem: MemFileSource
      tapeIn: TapeImageSource
      image: ImageTape
      sink: DiskSink
      tapeOut: TapeImageSink
      roots: Atomic[int]

    let dir = getTempDir() / "parseseg_tcrossthread"
    createDir(dir)
    copyFile(survey, dir / "survey.sgy") # `demoDir` is a global: not for the thread
    proc make(m: ptr Made) {.thread.} =
      let d = getTempDir() / "parseseg_tcrossthread"
      let survey = d / "survey.sgy"
      m.disk = openDiskSource(survey)
      m.mem = openMemFileSource(survey)
      m.sink = openDiskSink(d / "out.bin")
      m.tapeOut = openTapeImageSink(d / "out.tap")
      m.tapeOut.writeRecord([1'u8, 2, 3])
      m.tapeOut.close()
      m.tapeIn = openTapeImageSource(d / "out.tap")
      m.image = openImageTape(d / "out.tap")
      var buf: seq[byte]
      doAssert m.disk.readRecord(buf, 4096) == rkData
      doAssert m.mem.readRecord(buf, 4096) == rkData
      # A second reference to each, dropped again, as a reader's cursor does:
      # ORC lists a ref it may think cyclic as a root when such a drop leaves
      # it alive.
      proc touch(x: RecordSource): int {.noinline.} =
        var held = @[x] # a counted copy of the ref (a plain `let` is a borrow)
        held[0].name.len

      proc touch(x: RecordSink): int {.noinline.} =
        var held = @[x]
        held[0].name.len

      proc touch(x: ImageTape): int {.noinline.} =
        var held = @[x]
        held[0].name.len

      var n = 0
      for _ in 1 .. 3:
        n +=
          touch(m.disk) + touch(m.mem) + touch(m.tapeIn) + touch(m.sink) +
          touch(m.tapeOut)
        n += touch(m.image)
      doAssert n > 0
      m.roots.store(GC_prepareOrc())

    let m = createShared(Made)
    var th: Thread[ptr Made]
    createThread(th, make, m)
    joinThread(th)
    doAssert m.roots.load() == 0, $m.roots.load()
    m.disk.close()
    m.mem.close()
    m.sink.close()
    m.tapeIn.close()
    m.image.close()
    reset(m[])
    deallocShared(m)

  block a_failed_open_leaks_nothing:
    # 1000 opens of a missing file: each raises, and nothing stays allocated
    # (a `MapRef`, 96 bytes, stayed per open; LSan checks it under `nim asan`).
    proc failedOpens(n: int) =
      for _ in 1 .. n:
        try:
          discard openSeismic(getTempDir() / "parseseg_no_such_file.sgy")
          doAssert false
        except IOError, OSError:
          discard

    failedOpens(10) # warm up
    GC_fullCollect()
    let before = getOccupiedMem()
    failedOpens(1000)
    GC_fullCollect()
    let grown = getOccupiedMem() - before
    doAssert grown < 1000 * 48, "1000 failed opens left " & $grown & " bytes"

  echo "tcrossthread: ok"

when isMainModule:
  main()
