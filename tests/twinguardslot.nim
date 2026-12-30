## The Windows guard of mapped reads (`private/mapguard`) at a real fault:
## a real instruction inside a read faults in a live view, the vectored
## handler replaces the view and the read goes on over zeros.
##
## Built with `-d:parseSegGuardTestHook` (twinguardslot.nims): an access
## violation in a live view is taken as a failed read (wine raises an access
## violation, not an in-page error, for a read that fails), so a page of the
## view set `PAGE_NOACCESS` stands for a disk gone; and the handler, once
## counted into its slot, spins while `parsesegHoldHandler` is set.
##
## - `a_fault_inside_a_read_with_a_prefetcher_running`: pages of the view
##   set `PAGE_NOACCESS` while two prefetch workers decode every trace; the
##   rows past the fault fail, the file is stopped (`readFailed`, cut 0, the
##   status the access violation), `close` frees the reserved range, and a
##   reopen reads every trace as before.
## - `close_waits_for_a_handler_in_its_slot`: a reader's handler held
##   inside the slot while `close` runs: the close waits for it, then
##   releases what the handler left (reserved memory) with `VirtualFree`.
## - `a_handler_that_stays_keeps_the_range`: held past `UnguardWaitMs`, the
##   close returns and leaves the range for good; the handler then replaces
##   the view, and the reader reads zeros, not memory reused since.
##
## Seen failing, one change at a time, under wine: the handler not counted
## into its slot (the close released the view under the held handler and
## the process ended at an unhandled page fault); `close` unmapping a range
## the handler replaced, as for `mrUnmap`, or leaving it, as for `mrLeave`
## (both: "the reserved range was not freed").
## A 250 ms pause before letting the handler go broke the old elapsed-time
## check. An immediate return from `unguard` fails with "close did not wait
## for the handler inside the slot".
##
## Separate binary: needs -d:parseSegGuardTestHook (twinguardslot.nims), which no combined build has.

# test-separate: needs -d:parseSegGuardTestHook from twinguardslot.nims

import parseSEG/private/mapguard

when defined(windows) and mapsGuarded:
  import std/[assertions, atomics, monotimes, os, strutils, times, volatile]

  import ./utils/testutils

  import parseSEG

  from parseSEG/model/traceindex import unsafeMemory, mappedSize, unsafeGuard

  type MemoryBasicInformation {.
    importc: "MEMORY_BASIC_INFORMATION", header: "<windows.h>"
  .} = object
    State: uint32
    Type: uint32

  const
    AccessViolation = 0xC0000005'u32
    PageNoAccess = 0x01'u32
    MemCommit = 0x1000'u32
    MemFree = 0x10000'u32
    MemMapped = 0x40000'u32
    WaitAttempts = 3

  proc virtualProtect(
    a: pointer, size: csize_t, prot: uint32, old: ptr culong
  ): int32 {.stdcall, importc: "VirtualProtect", header: "<windows.h>".}

  proc virtualQuery(
    a: pointer, info: ptr MemoryBasicInformation, n: csize_t
  ): csize_t {.stdcall, importc: "VirtualQuery", header: "<windows.h>".}

  var holdHandler {.importc: "parsesegHoldHandler".}: cint # in mapguard's C (the hook)

  var inHandler {.importc: "parsesegInHandler".}: cint

  proc atomicStore(
    p: ptr cint, v: cint, order: cint
  ) {.importc: "__atomic_store_n", nodecl.}

  proc atomicLoad(p: ptr cint, order: cint): cint {.importc: "__atomic_load_n", nodecl.}

  const SeqCst = 5 # __ATOMIC_SEQ_CST

  proc store(p: ptr cint, v: cint) =
    atomicStore(p, v, SeqCst)

  proc load(p: ptr cint): cint =
    atomicLoad(p, SeqCst)

  proc query(p: pointer): MemoryBasicInformation =
    result = MemoryBasicInformation()
    doAssert virtualQuery(p, addr result, csize_t(sizeof(result))) != 0

  proc noAccess(p: pointer) =
    var old: culong
    doAssert virtualProtect(p, 1, PageNoAccess, addr old) != 0

  proc readAll(f: SeismicFile): (Tensor[float32], int) =
    var t = newTraceTensor[float32](f.len, f.maxSamples)
    var log: DiagLog
    let failed = f.readTracesInto(0 ..< f.len, t, log)
    for d in log:
      doAssert d.code == dcIo, $d
    (t, failed)

  var reader: Thread[pointer]

  var done: Atomic[bool]

  var seen: Atomic[int]

  proc readOne(p: pointer) {.thread.} =
    # One load of a no-access page: it faults, and the handler holds inside
    # the map's slot. Nothing else of the map is read (a read racing the
    # close of its own file is the caller's bug; what must not happen is a
    # release under the handler).
    seen.store(int(volatileLoad(cast[ptr byte](p))))
    done.store(true)

  proc run(path: string, releaseDuringClose: bool): bool =
    ## Lets the handler go during the wait or after close returns.
    ## Returns true if close waited through to the handler leaving.
    var f = openSeismic(path, opts = OpenOptions(access: faMapped))
    let g = f.unsafeGuard
    let base = f.unsafeMemory
    let at = addr base[f.mappedSize div 2]
    noAccess(at)
    store(addr inHandler, 0)
    store(addr holdHandler, 1)
    done.store(false)
    seen.store(-1)
    createThread(reader, readOne, at)
    let t0 = getMonoTime()
    while load(addr inHandler) == 0:
      doAssert getMonoTime() - t0 < initDuration(seconds = 10), "the read never faulted"
      sleep(1)
    var letGo: Thread[MapGuard]
    proc release(g: MapGuard) {.thread.} =
      while g.guardWaitState == gwIdle:
        sleep(1)
      store(addr holdHandler, 0)

    if releaseDuringClose:
      createThread(letGo, release, g)
    let c0 = getMonoTime()
    f.close() # the reader is inside the handler, counted into the map's slot
    let waited = getMonoTime() - c0
    let wait = g.guardWaitState
    let left = query(base)
    if releaseDuringClose:
      doAssert wait != gwIdle, "close did not wait for the handler inside the slot"
      joinThread(letGo)
    else:
      store(addr holdHandler, 0)
    joinThread(reader)
    doAssert done.load and seen.load == 0 # the read went on over zeros
    result = wait == gwWaiting
    if releaseDuringClose:
      if result:
        doAssert left.State == MemFree, "the reserved range was not freed"
    else:
      let ms = waited.inMilliseconds
      doAssert waited >= initDuration(milliseconds = UnguardWaitMs * 9 div 10),
        "close did not wait for the handler (" & $ms & " ms)"
      doAssert waited < initDuration(seconds = 10),
        "close waited without a bound (" & $ms & " ms)"
      doAssert left.State == MemCommit and left.Type == MemMapped,
        "the view was released under a handler still inside its slot"

proc main*() =
  when not defined(windows) or not mapsGuarded:
    echo "twinguardslot: skipped: needs the guard (Windows, without -d:parseSegNoMapGuard)"
  else:
    let tmp = scratchDir("parseseg_twinguardslot")
    let src = tmp / "survey.sgy"
    copyFile(demoDir() / "survey.sgy", src)
    let opts = OpenOptions(access: faMapped)

    block a_fault_inside_a_read_with_a_prefetcher_running:
      var f = openSeismic(src, opts = opts)
      let (before, none) = readAll(f)
      doAssert none == 0
      let base = f.unsafeMemory
      let size = f.mappedSize
      for k in 1 .. 3:
        noAccess(addr base[size * k div 4])
      var pf = newPrefetcher[float32](f, 0 ..< f.len, chunkTraces = 8, workers = 2)
      var failed, rows = 0
      for c in pf.chunks:
        failed += c.failed
        rows += c.count
        for d in c.log:
          doAssert d.code == dcIo, $d
      pf.close()
      doAssert rows == f.len
      doAssert failed > 0 and failed < f.len, $failed & " of " & $f.len & " rows failed"
      doAssert f.readFailed and f.unsafeGuard.guardCut == 0
      doAssert f.unsafeGuard.guardStatus == AccessViolation,
        toHex(f.unsafeGuard.guardStatus)
      doAssert readAll(f)[1] == f.len
      f.close()
      doAssert query(base).State == MemFree, "the reserved range was not freed"
      var g = openSeismic(src, opts = opts)
      let (after, again) = readAll(g)
      doAssert again == 0 and after == before, "a reopen did not read the file"
      g.close()

    block close_waits_for_a_handler_in_its_slot:
      for attempt in 1 .. WaitAttempts:
        if run(src, true):
          break
        doAssert attempt < WaitAttempts, "the handler stalled through every close wait"

    block a_handler_that_stays_keeps_the_range:
      # Held past `UnguardWaitMs`: the close returns and leaves the view (a
      # leak); the handler replaces it then, and the reader reads zeros.
      discard run(src, false)

    block other_files_still_work:
      var g = openSeismic(src, opts = opts)
      doAssert readAll(g)[1] == 0
      g.close()

    echo "twinguardslot: ok"

when isMainModule:
  main()
