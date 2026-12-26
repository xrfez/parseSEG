## A real failed read of a mapped file, which only a real Windows gives: the
## disk under the file is detached while the file is read (wine raises an
## access violation for a failed read, never the in-page error 0xC0000006
## the guard of `private/mapguard` takes). The workflow's `vhd` job runs it
## on a virtual disk it makes; without `PARSESEG_VHD_DIR` it is skipped.
##
## - `PARSESEG_VHD_DIR`: a directory on the disk that will go.
## - `PARSESEG_VHD_DETACH`: the command that detaches that disk.
## - `PARSESEG_VHD_ATTACH`: the command that attaches it again at the same
##   place. With it the disk is detached and attached once after the file is
##   written, so that no page of the file is left in the system's cache: a
##   page in memory is read without the disk and nothing fails.
##
## It writes a SEG-Y file of 2048 traces (33 MB; each sample holds its
## trace's number) into the directory and opens it `faMapped`. A thread
## reads it trace by trace, the first half only; once 64 traces are read the
## disk is detached under that thread, which goes on reading what it has
## read; then it reads the second half, which no one has read. Asserted:
## the process lives; no row holds other values than its trace's without
## being counted as failed; after the first failed row every row fails;
## `readFailed`, not `cutShort`, the cut 0 and the error's status kept; every
## row then fails with `dcIo` and a header call raises `SegTruncatedError`;
## the view's range reads as zeros; `close` works; opening the file again
## raises a catchable error, which names the status when it is the open's
## failed mapped read.
##
## Exit codes: 0 with "twinvhd: ok"; 1 an assertion; 3 the disk could not be
## detached or attached (the test proved nothing); 4 the disk went and no
## read failed (nothing was read from the disk after it went: nothing
## proved either). Any other code is the process ended by the exception.
##
## With `-d:parseSegGuardTestHook` (an access violation in a live view is a
## failed read) the disk stays and the second half of the view is set
## `PAGE_NOACCESS` instead: the same walk and the same checks run under
## wine and on any directory, but for the last (the file is still there: a
## reopen reads every trace). Seen failing so under wine, with the cut not
## stored in the handler (`lowerCut(0)` taken out of `replaceView`): "trace
## 1027 read as 1028.0 .. 0.0 and was not counted as failed". There an open
## also fails before it returns: its progress callback sets the open's view
## (found by its first bytes) `PAGE_NOACCESS` and reads it, and the open's
## `IOError` names the status. Seen failing under wine with `statusNote`
## taken out of the open's error (`requireWholeOpen`).

import parseSEG/private/mapguard

when defined(windows) and mapsGuarded:
  import
    std/[assertions, atomics, monotimes, options, os, osproc, strutils, times, volatile]

  import parseSEG

  from parseSEG/model/traceindex import unsafeMemory, mappedSize, unsafeGuard

  const
    Traces = 2048
    Samples = 4000
    ReadFirst = 64 # traces read before the disk goes
    HoldAt = Traces div 2 # the reader goes no further until the disk is gone
    DiskFailed = 3 # exit code: the disk commands failed
    NoFault = 4 # exit code: the disk went and no read failed
    WaitSeconds = 60
    simulated = defined(parseSegGuardTestHook)

  when simulated:
    import ./utils/winview

    const
      PageNoAccess = 0x01'u32
      AccessViolation = 0xC0000005'u32 # the status of a failed read here

    proc virtualProtect(
      a: pointer, size: csize_t, prot: uint32, old: ptr culong
    ): int32 {.stdcall, importc: "VirtualProtect", header: "<windows.h>".}

  type Walk = object
    f: ptr SeismicFile
    failed: int # reads that failed
    firstFailed: int # the trace of the first of them; -1: none
    wrong: string # the first read that broke a promise; "": none

  var
    reader: Thread[ptr Walk]
    walked: Atomic[int] # traces the reader has read going forward
    gone: Atomic[bool] # the disk is detached (or could not be): hold no more

  proc say(s: string) =
    # Flushed: a process the exception ends must have said how far it came.
    echo "twinvhd: ", s
    flushFile(stdout)

  proc writeLine(path: string) =
    ## The file: `Traces` traces of `Samples` IEEE samples, each sample its
    ## trace's number, from 1 (no row of a read that succeeded is zeros).
    var f = SegyFile(
      text: initTextHeader(teEbcdic),
      byteOrder: boBig,
      format: some(sfFloat32),
      revision: SegyRevision(major: 1),
      extended: initExtendedTextHeader(),
      trailer: initExtendedTextHeader(),
    )
    f.binary = SegyBinaryHeader(
      formatCode: 5,
      segyMajor: 1,
      samplesPerTrace: Samples,
      sampleInterval: 1000,
      measurementSystem: 1,
    )
    let sink = openDiskSink(path)
    var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
    for i in 0 ..< Traces:
      var t = SegyTrace(
        numSamples: Samples, sampleInterval: 1000, samples: newSeq[byte](4 * Samples)
      )
      let bits = cast[uint32](float32(i + 1))
      for s in 0 ..< Samples:
        for b in 0 .. 3:
          t.samples[4 * s + b] = byte((bits shr (24 - 8 * b)) and 0xFF)
      t.header = SegyTraceHeader(
        fieldRecord: 1,
        traceNumberInField: int32(i + 1),
        numSamples: Samples,
        sampleInterval: 1000,
      )
      w.writeTrace(t)
    w.close()
    sink.close()

  proc walk(w: ptr Walk) {.thread.} =
    # Forward through the first half, a trace a millisecond; there it reads
    # the first traces again (they are in memory) until the disk is gone;
    # then the second half, unread until now.
    var row = newTraceTensor[float32](1, Samples)
    var again = 0
    var i = 0
    while i < Traces:
      let waiting = not gone.load
      let trace =
        if waiting and i >= HoldAt:
          again mod ReadFirst
        else:
          i
      var log: DiagLog
      let failed = w.f[].readTracesInto(trace .. trace, row, log)
      let want = float32(trace + 1)
      if failed > 0:
        if w.firstFailed < 0:
          w.firstFailed = trace
        inc w.failed
        for d in log:
          if d.code != dcIo and w.wrong.len == 0:
            w.wrong = "trace " & $trace & ": " & $d
      elif w.wrong.len == 0:
        if w.firstFailed >= 0:
          w.wrong =
            "trace " & $trace & " was read after the read of trace " & $w.firstFailed &
            " failed"
        elif row[0, 0] != want or row[0, Samples - 1] != want:
          w.wrong =
            "trace " & $trace & " read as " & $row[0, 0] & " .. " & $row[0, Samples - 1] &
            " and was not counted as failed"
      if trace == i:
        inc i
        walked.store(i)
      else:
        inc again
      if waiting:
        sleep(1)

  proc command(cmd, what: string) =
    ## Runs a disk command; ends the test with `DiskFailed` when it fails.
    say what & ": " & cmd
    let (output, code) = execCmdEx(cmd)
    if code != 0:
      gone.store(true)
      quit(
        "twinvhd: could not " & what & " the disk (exit " & $code & "): " & output,
        DiskFailed,
      )
    say what & " said: " & output.strip.splitLines[^1]

  proc waitFor(what: string, cond: proc(): bool) =
    let t0 = getMonoTime()
    while not cond():
      if getMonoTime() - t0 > initDuration(seconds = WaitSeconds):
        gone.store(true)
        quit("twinvhd: " & what & " after " & $WaitSeconds & " s", DiskFailed)
      sleep(20)

  proc run(dir: string) =
    let path = dir / "line.sgy"
    let opts = OpenOptions(access: faMapped)
    writeLine(path)
    say "wrote " & path & " (" & $getFileSize(path) & " bytes)"
    when not simulated:
      let detach = getEnv("PARSESEG_VHD_DETACH")
      if detach.len == 0:
        quit("twinvhd: PARSESEG_VHD_DETACH is not set", DiskFailed)
      let attach = getEnv("PARSESEG_VHD_ATTACH")
      if attach.len > 0:
        command(detach, "detach")
        command(attach, "attach")
        waitFor(
          "the file did not come back at " & path,
          proc(): bool =
            fileExists(path),
        )
      var probe = openSeismic(path)
      say "faAuto reads a file on this disk " & $probe.access
      probe.close()
    var f = openSeismic(path, opts = opts)
    doAssert f.access == faMapped and f.len == Traces,
      $f.access & ", " & $f.len & " traces"
    let mem = f.unsafeMemory
    let size = f.mappedSize
    var w = Walk(f: addr f, firstFailed: -1)
    createThread(reader, walk, addr w)
    waitFor(
      "the reader did not read " & $ReadFirst & " traces",
      proc(): bool =
        walked.load >= ReadFirst,
    )
    when simulated:
      # The second half of the view, from a page boundary: unread so far.
      let start = (size div 2 + 65536) and not 4095'i64
      var old: culong
      doAssert virtualProtect(
        addr mem[start], csize_t(size - start), PageNoAccess, addr old
      ) != 0
      say "the second half of the view is set PAGE_NOACCESS (no disk is detached)"
    else:
      command(detach, "detach")
    say "the disk is gone at trace " & $walked.load & " of the reader"
    gone.store(true)
    joinThread(reader)
    doAssert w.wrong.len == 0, w.wrong
    if w.failed == 0:
      quit(
        "twinvhd: no read failed after the disk went: " & (
          if fileExists(path): "the file is still there, so the disk is not detached"
          else: "every page that was read was in memory"
        ),
        NoFault,
      )
    let g = f.unsafeGuard
    say "the read of trace " & $w.firstFailed & " failed, " & $w.failed &
      " reads in all; status 0x" & toHex(g.guardStatus)
    doAssert g.guardCut == 0, "the cut is not 0: " & $g.guardCut
    doAssert f.readFailed, "readFailed is false"
    doAssert not f.cutShort, "the failed read is called a cut"
    when not simulated:
      doAssert g.guardStatus != 0, "the status of the failed read is not kept"
    var all = newTraceTensor[float32](Traces, Samples)
    var log: DiagLog
    let failed = f.readTracesInto(0 ..< Traces, all, log)
    doAssert failed == Traces, $failed & " of " & $Traces & " rows failed"
    for d in log:
      doAssert d.code == dcIo, $d
    try:
      discard f.traceHeaders(0)
      doAssert false, "a header of a file whose read failed"
    except SegTruncatedError as e:
      doAssert "could not be read past byte 0" in e.msg, e.msg
      doAssert (", status 0x" & toHex(g.guardStatus.BiggestInt, 8)) in e.msg, e.msg
    doAssert volatileLoad(addr mem[0]) == 0 and volatileLoad(addr mem[size - 1]) == 0,
      "the view's range does not read as zeros"
    f.close()
    say "the file is stopped and closed"
    when simulated:
      let head = readFile(path)[0 ..< 3600] # the textual and binary headers
      var fired = false
      let failing: Progress = proc(done, total: int64): bool =
        if not fired and done == total:
          fired = true
          let view = findView(head.toOpenArrayByte(0, head.len - 1))
          doAssert view != nil, "the view of the open was not found"
          var old: culong
          doAssert virtualProtect(view, csize_t(total), PageNoAccess, addr old) != 0
          discard volatileLoad(addr view[total div 2])
        true
      var msg = ""
      try:
        var o = openSeismic(path, progress = failing, opts = opts)
        o.close()
      except IOError as e:
        msg = e.msg
      doAssert fired, "the progress callback was not called at the end of the walk"
      doAssert "while it was opened" in msg, "the open did not fail: " & msg
      doAssert (", status 0x" & toHex(AccessViolation.BiggestInt, 8)) in msg, msg
      say "an open whose view failed raises: " & msg
      var h = openSeismic(path, opts = opts)
      doAssert h.readTracesInto(0 ..< Traces, all, log) == 0,
        "a reopen did not read the file"
      for i in 0 ..< Traces:
        doAssert all[i, 0] == float32(i + 1), "trace " & $i
      h.close()
    else:
      var opened = false
      try:
        var h = openSeismic(path, opts = opts)
        opened = true
        h.close()
      except CatchableError as e:
        say "opening it again raises " & $e.name & ": " & e.msg
        if "while it was opened" in e.msg: # the open's mapped read failed
          doAssert ", status 0x" in e.msg, e.msg
      doAssert not opened, "a file on a detached disk was opened"
    say "ok"

proc main*() =
  when not defined(windows) or not mapsGuarded:
    echo "twinvhd: skipped: needs the guard (Windows, without -d:parseSegNoMapGuard)"
  else:
    let dir = getEnv("PARSESEG_VHD_DIR")
    if dir.len == 0:
      echo "twinvhd: skipped: PARSESEG_VHD_DIR names no directory on a disk to detach"
    else:
      run(dir)

when isMainModule:
  main()
