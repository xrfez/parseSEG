## Output that cannot be completed: a full disk (a write or the last flush
## fails) or a destination that cannot be replaced. Nothing is installed,
## nothing is left behind, and the failure is reported: `IOError` from the
## writers, a fatal diagnostic from the converters.
##
## The full disk is a file size limit (RLIMIT_FSIZE, with SIGXFSZ ignored so
## that the write fails with EFBIG instead of ending the process): POSIX only.
## Seen failing with the checked flush after `writeBytes` removed: a 400-byte
## `patch` of a read-only descriptor returned, and `close` did too.
## An unchecked flush before the patch lost pending record data and still
## let the patch overwrite a byte within the file size limit.
## The failed SEG-2 writer block was seen failing on the writer that listed the
## trace before writing it and stayed usable: `len` was 1 after the failure.
## Removing the backend open checks crashes the readers or lets writers finish
## on a closed sink. Removing the failed-disk check accepts another tape mark.

import std/[assertions, options, os, strutils]

import parseSEG

import ./utils/testutils

var tmp: typeof(scratchDir("parseseg_twritefail"))

proc noTempFiles() =
  for p in walkDir(tmp):
    doAssert not p.path.endsWith(".tmp"), "left behind: " & p.path

proc liveKeys(): TraceKeys =
  result = initTraceKeys()
  result.intervalUs = 2000
  result.status = tsLive

proc isEmptyDir(dir: string): bool =
  result = dirExists(dir)
  for _ in walkDir(dir):
    return false

when defined(posix):
  import std/posix

  var RLIMIT_FSIZE {.importc, header: "<sys/resource.h>".}: cint

  proc limitFileSize(bytes: int) =
    ## Writes past `bytes` into any file fail with EFBIG; a negative `bytes`
    ## lifts the limit.
    var lim: RLimit
    doAssert getrlimit(RLIMIT_FSIZE, lim) == 0
    lim.rlim_cur = if bytes < 0: lim.rlim_max else: bytes
    doAssert setrlimit(RLIMIT_FSIZE, lim) == 0

  proc openFiles(): int =
    ## Open descriptors of this process (0 where /proc is absent).
    for _ in walkDir("/proc/self/fd"):
      inc result

  template failsUnder(limit: int, dst: string, body: untyped) =
    ## `body` writes `dst` through to its `close`: under a file size limit of
    ## `limit` bytes it must raise `IOError` and leave no file.
    var raised = false
    limitFileSize(limit)
    try:
      body
    except IOError:
      raised = true
    finally:
      limitFileSize(-1)
    doAssert raised, dst & ": no IOError under a limit of " & $limit & " bytes"
    doAssert not fileExists(dst),
      dst & " was installed, " & $getFileSize(dst) & " bytes"
    noTempFiles()

  proc writeLike(src, dst: string) =
    # Every trace of `src`, written like `src`.
    var f = openSeismic(src)
    var w = openSeismicWriter(dst, like = f)
    let x = f.readTraces(0 ..< f.len)
    for i in 0 ..< f.len:
      w.writeTrace(f, i, x, i)
    discard w.close()

  proc readOnlyBehind(path: string) =
    # The sink's descriptor, replaced by a read-only open of the same file.
    let abs = absolutePath(path)
    let ro = posix.open(cstring(abs), O_RDONLY)
    doAssert ro >= 0, "cannot open read-only: " & abs
    var hit = 0
    for _, p in walkDir("/proc/self/fd"):
      let name = extractFilename(p)
      if name == $int(ro):
        discard
      elif expandSymlink(p) == abs:
        let fd = cint(parseInt(name))
        doAssert dup2(ro, fd) == fd, "dup2 failed for " & name
        inc hit
    discard posix.close(ro)
    doAssert hit == 1, "descriptors for " & abs & ": " & $hit

else:
  discard

proc main*() =
  tmp = scratchDir("parseseg_twritefail")

  block streaming_with_closed_backends:
    let path = tmp / "closed"
    for image in [false, true]:
      let sink: RecordSink =
        if image:
          RecordSink(openTapeImageSink(path))
        else:
          RecordSink(openDiskSink(path))
      let segySource = openDiskSource(demoDir() / "survey.sgy")
      var segyReader = openSegy(segySource)
      doAssert not segyReader.log.isFatal
      defer:
        segySource.close()
      var segy =
        openSegyWriter(sink, segyReader.file, initSegyWriteOptions(segyReader.file))
      var segd = openSegdWriter(sink)
      sink.close()
      doAssertRaises IOError:
        segy.close()
      doAssertRaises IOError:
        segd.close()

      let src: RecordSource =
        if image:
          RecordSource(openTapeImageSource(path))
        else:
          RecordSource(openDiskSource(path))
      src.close()
      let message = path & ": the file is closed"
      let y = openSegy(src)
      doAssert y.log.has(message, sevFatal), "SEG-Y did not report its closed source"
      let d = openSegd(src)
      doAssert d.log.has(message, sevFatal), "SEG-D did not report its closed source"

  block a_directory_as_destination_is_refused_before_any_work:
    let dir = tmp / "taken.sgy"
    createDir(dir)
    doAssertRaises(IOError):
      discard openSeismicWriter(dir, SegyOutputOptions())
    for name in ["survey.sgy", "shot.sgd", "line.sg2"]:
      var f = openSeismic(demoDir() / name)
      doAssertRaises(IOError):
        discard openSeismicWriter(dir, like = f)
      for target in [skSegy, skSegd, skSeg2]:
        if not (name == "survey.sgy" and target == skSegd):
          # SEG-Y to SEG-D: unsupported
          var calls = 0
          let log = convertFile(
            demoDir() / name,
            dir,
            ConvertOptions(target: target),
            proc(done, total: int64): bool =
              inc calls
              true,
          )
          doAssert log.isFatal and log.has("is a directory", sevFatal),
            name & ": " & $log
          doAssert calls == 0, name & " to " & $target & ": the input was read first"
    doAssert isEmptyDir(dir)
    noTempFiles()

  block a_failed_rename_leaves_no_temporary_file:
    # The destination turns into a directory while the file is written.
    let dst = tmp / "late.sgy"
    var w = openSeismicWriter(dst, SegyOutputOptions())
    w.writeTrace(liveKeys(), newSeq[float32](100))
    createDir(dst)
    # One error channel: `close` raises for this as for every other failure.
    try:
      discard w.close()
      doAssert false, "close returned"
    except IOError as e:
      doAssert "cannot move the output into place" in e.msg, e.msg
    doAssertRaises(ValueError):
      discard w.close() # closed
    doAssert w.segyRevision == some(SegyOutputOptions().revision)
    doAssert isEmptyDir(dst)
    noTempFiles()
    removeDir(dst)

  block segd_writer_calls_out_of_order_are_value_errors:
    let src = openDiskSource(demoDir() / "record.sgd")
    var r = openSegd(src)
    doAssert r.nextRecord()
    var t: SegdTrace
    doAssert r.readTrace(t)
    let sink = openDiskSink(tmp / "order.sgd")
    var w = openSegdWriter(sink)
    doAssertRaises(ValueError):
      w.writeTrace(t) # no record in progress
    doAssertRaises(ValueError):
      w.endRecord()
    doAssertRaises(ValueError):
      w.setRev3Trailer(@[])
    w.writeRecordHeaders(r.record)
    doAssertRaises(ValueError):
      w.writeRecordHeaders(r.record) # a record inside a record
    doAssertRaises(ValueError):
      w.setRev3Trailer(@[]) # a Rev 2 record
    doAssertRaises(ValueError):
      w.close()
    w.writeTrace(t)
    w.endRecord()
    w.close()
    sink.close()
    src.close()
    doAssert readFile(tmp / "order.sgd") == readFile(demoDir() / "record.sgd")

  block an_abandoned_seg2_writer_writes_no_pointers:
    var fdb = initSeg2File()
    fdb.traceCount = 2
    let path = tmp / "abandoned.sg2"
    var w = openSeg2Writer(path, fdb)
    let t = Seg2Trace(formatCode: 4)
    w.writeTrace(t, [1'f32, 2])
    w.abandon()
    w.abandon() # a closed writer: nothing to do
    w.close()
    doAssertRaises(ValueError):
      w.writeTrace(t, [1'f32])
    let b = readFile(path)
    doAssert b[6] == '\0' and b[7] == '\0' # the trace count was never written
    removeFile(path)

  block a_refused_trace_leaves_the_seg2_writer_usable:
    var fdb = initSeg2File()
    fdb.traceCount = 1
    let path = tmp / "refused.sg2"
    var w = openSeg2Writer(path, fdb)
    let t = Seg2Trace(formatCode: 4, numSamples: 1)
    var long = t
    for i in 0 ..< 3:
      long["NOTE" & $i] = repeat('x', 30000)
    doAssertRaises(SegFormatError):
      w.writeTrace(long, [1'f32]) # too many strings
    doAssertRaises(SegFormatError):
      w.writeTrace(Seg2Trace(formatCode: 9), newSeq[byte](0)) # no such format
    w.writeTrace(t, [1'f32])
    doAssertRaises(ValueError):
      w.writeTrace(t, [1'f32]) # the pointer subblock is full
    doAssert w.len == 1
    w.close()
    removeFile(path)

  block disk_sink_collects_records:
    # Records go out in 1 MiB writes: the file holds them all, in order, once
    # the sink is closed.
    let path = tmp / "sink.bin"
    let sink = openDiskSink(path)
    var want = ""
    var seed = 1'u32
    for n in [
      0,
      1,
      239,
      240,
      8240,
      SinkBufferSize - 9000,
      5,
      SinkBufferSize,
      SinkBufferSize + 7,
      3,
      2 * SinkBufferSize,
      70000,
    ]:
      var rec = newSeq[byte](n)
      for b in rec.mitems:
        seed = seed * 1664525'u32 + 1013904223'u32
        b = byte(seed shr 24)
      sink.writeRecord(rec)
      for b in rec:
        want.add char(b)
      doAssert sink.offset == want.len
    sink.writeTapeMark() # not stored
    doAssert getFileSize(path) < want.len # the tail is still in the buffer
    sink.close()
    sink.close() # closed: nothing to do
    doAssert readFile(path) == want

  when defined(posix):
    signal(SIGXFSZ, SIG_IGN)

    block a_failed_last_flush_raises_and_installs_nothing:
      # The file is some hundred bytes short of the space it needs, so the
      # writes fit the buffers and only the last flush fails.
      block segy_from_keys:
        const traces = 10
        const ns = 1000
        let dst = tmp / "full.sgy"
        let x = newSeq[float32](ns)
        failsUnder(3600 + traces * (240 + 4 * ns) - 900, dst):
          var w = openSeismicWriter(
            dst, SegyOutputOptions(revision: SegyRevision(major: 1, minor: 0))
          )
          for t in 0 ..< traces:
            w.writeTrace(liveKeys(), x)
          discard w.close()
      for name in ["survey.sgy", "shot.sgd", "line.sg2"]:
        let src = demoDir() / name
        let dst = tmp / ("like_" & name)
        writeLike(src, dst)
        let size = int(getFileSize(dst))
        doAssert size == getFileSize(src), name
        removeFile(dst)
        failsUnder(size - 900, dst):
          writeLike(src, dst)

    block a_failed_last_flush_is_fatal_for_convertFile:
      for (name, target) in [
        ("survey.sgy", skSegy),
        ("record.sgd", skSegd),
        ("shot.sgd", skSegd),
        ("survey.sgy", skSeg2),
        ("line.sg2", skSegy),
      ]:
        let src = demoDir() / name
        let dst = tmp / ("conv_" & name & "." & $target)
        let opts = ConvertOptions(target: target)
        doAssert not convertFile(src, dst, opts).isFatal, dst
        let size = int(getFileSize(dst))
        removeFile(dst)
        limitFileSize(size - 900)
        let log = convertFile(src, dst, opts)
        limitFileSize(-1)
        doAssert log.isFatal,
          dst & ": a file " & $(size - 900) & " bytes short is not fatal"
        doAssert not fileExists(dst), dst
        noTempFiles()

    block a_failed_write_discards_the_output:
      # `writeTrace` raises `IOError` when the disk fills up; a `close` after
      # that (say, from a `finally`) must not install the torn file.
      block from_keys:
        let dst = tmp / "torn.sgy"
        var w = openSeismicWriter(dst, SegyOutputOptions())
        let x = newSeq[float32](1000)
        var failedAt = -1
        limitFileSize(3 shl 19) # 1.5 MiB
        try:
          for t in 0 ..< 1000:
            if failedAt < 0:
              try:
                w.writeTrace(liveKeys(), x)
              except IOError:
                failedAt = t
        finally:
          limitFileSize(-1)
        doAssert failedAt > 0, "4 MB were written under a limit of 1.5 MiB"
        doAssert w.segyRevision == some(SegyOutputOptions().revision)
        doAssertRaises(ValueError):
          w.writeTrace(liveKeys(), x)
        doAssertRaises(ValueError):
          discard w.close()
        doAssert not fileExists(dst)
        noTempFiles()
      block like_an_input:
        let dst = tmp / "torn_like.sgy"
        var f = openSeismic(demoDir() / "survey.sgy")
        let x = f.readTraces(0 ..< f.len)
        var w = openSeismicWriter(dst, like = f)
        var failed = false
        limitFileSize(3 shl 19)
        try:
          for pass in 0 ..< 3: # 1.65 MB each
            for i in 0 ..< f.len:
              if not failed:
                try:
                  w.writeTrace(f, i, x, i)
                except IOError:
                  failed = true
        finally:
          limitFileSize(-1)
        doAssert failed, "5 MB were written under a limit of 1.5 MiB"
        doAssertRaises(ValueError):
          discard w.close()
        doAssert not fileExists(dst)
        noTempFiles()

    block a_seg2_writer_that_failed_stays_failed:
      const ns = 1 shl 18 # 1 MiB of float32
      var fdb = initSeg2File()
      fdb.traceCount = 2
      let t = Seg2Trace(formatCode: 4, numSamples: ns)
      let raw = newSeq[byte](4 * ns)
      let samples = newSeq[float32](ns)
      for encoded in [false, true]:
        let path = tmp / "failed.sg2"
        let incomplete = path & " is incomplete"
        let openBefore = openFiles()
        var w = openSeg2Writer(path, fdb)
        template write() =
          if encoded:
            w.writeTrace(t, samples)
          else:
            w.writeTrace(t, raw)

        var raised = false
        limitFileSize(1 shl 16)
        try:
          write()
        except IOError:
          raised = true
        finally:
          limitFileSize(-1)
        doAssert raised, "1 MiB was written under a limit of 64 KiB"
        doAssert w.len == 0, "the failed trace is listed"
        for attempt in 0 .. 1:
          try:
            write()
            doAssert false, "a trace was written after a failed write"
          except IOError as e:
            doAssert e.msg == "an earlier write failed: " & incomplete, e.msg
        try:
          w.close()
          doAssert false, "a failed writer closed without an error"
        except IOError as e:
          doAssert e.msg == "write failed: " & incomplete, e.msg
        doAssert openFiles() == openBefore, "close left the file open"
        w.close() # closed: nothing to do
        w.abandon()
        doAssertRaises(IOError):
          write()
        let b = readFile(path)
        doAssert b[6] == '\0' and b[7] == '\0' # no trace count
        removeFile(path)

    block a_disk_sink_that_failed_stays_failed:
      let path = tmp / "sink_full.bin"
      let sink = openDiskSink(path)
      let rec = newSeq[byte](300_000)
      var failedAt = -1
      limitFileSize(3 shl 19)
      try:
        for i in 0 ..< 12:
          if failedAt < 0:
            try:
              sink.writeRecord(rec)
            except IOError:
              failedAt = i
      finally:
        limitFileSize(-1)
      doAssert failedAt > 0, "3.6 MB were written under a limit of 1.5 MiB"
      # With room again, the missing bytes are still missing.
      let position = (sink.offset, sink.recordIndex, sink.fileIndex)
      doAssertRaises(IOError):
        sink.writeRecord(rec)
      try:
        sink.writeTapeMark()
        doAssert false, "expected IOError from a failed disk sink's tape mark"
      except IOError as e:
        doAssert e.msg == "an earlier write failed: " & path & " is incomplete", e.msg
      doAssertRaises(IOError):
        sink.patch(0, [1'u8])
      doAssert (sink.offset, sink.recordIndex, sink.fileIndex) == position
      doAssertRaises(IOError):
        sink.close()
      sink.close()
      removeFile(path)

    block a_failed_record_flush_before_patching_stays_failed:
      let path = tmp / "record_before_patch.bin"
      let sink = openDiskSink(path)
      let data = newSeq[byte](SinkBufferSize + 19)
      sink.writeRecord(data)
      let written = int(getFileSize(path))
      if written < data.len:
        limitFileSize(written)
        try:
          doAssertRaises(IOError):
            sink.patch(0, [0xA5'u8])
        finally:
          limitFileSize(-1)
        doAssert readFile(path)[0] == '\0',
          "the patch ran after the record flush failed"
        doAssertRaises(IOError):
          sink.close()
        sink.close()
      else:
        sink.close()
        echo "  skipped: stdio left no pending record bytes before the patch"
      removeFile(path)

    block a_patch_flush_that_fits_the_buffer_raises:
      # 400 bytes is the binary-header patch. It fits the stdio buffer, so
      # `writeBytes` succeeds and only the flush can report the refusal.
      let path = tmp / "patch_ro.bin"
      let sink = openDiskSink(path)
      sink.writeRecord(newSeq[byte](SinkBufferSize))
      doAssert getFileSize(path) == SinkBufferSize
      readOnlyBehind(path)
      var data = newSeq[byte](400)
      for i in 0 ..< data.len:
        data[i] = 0xA5
      doAssertRaises(IOError):
        sink.patch(3200, data)
      let b = readFile(path)
      doAssert b.len == SinkBufferSize and b[3200 ..< 3600] == newString(400),
        "the refused patch reached the file"
      doAssertRaises(IOError):
        sink.writeRecord([0'u8])
      doAssertRaises(IOError):
        sink.close()
      removeFile(path)
  else:
    echo "twritefail: the disk-full blocks need POSIX (RLIMIT_FSIZE); skipped"

when isMainModule:
  main()
