## A read that faults in a map while another thread closes its file (a
## caller's bug, but one that must not corrupt memory): the SIGBUS handler is
## inside the map's slot when `close` unregisters it. The close must wait for
## the handler to leave (or, past `UnguardWaitMs`, leave the map mapped for
## good) instead of unmapping under it: otherwise the handler then maps zero
## pages over memory the process may have reused.
##
## Built with `-d:parseSegGuardTestHook` (tguardslot.nims): the handler, once
## counted into its slot, spins while `parsesegHoldHandler` is set.
## A 250 ms pause before letting it go broke the old elapsed-time check.
## Seen failing with an immediate return from `unguard`: "close did not
## wait for the handler inside the slot".
##
## Separate binary: needs -d:parseSegGuardTestHook (tguardslot.nims), which no combined build has.

# test-separate: needs -d:parseSegGuardTestHook from tguardslot.nims

import std/[assertions, atomics, monotimes, os, posix, strutils, times, volatile]

import parseSEG

from parseSEG/model/traceindex import unsafeMemory, mappedSize, unsafeGuard

import parseSEG/private/mapguard

import ./utils/testutils

when not defined(linux) or not mapsGuarded:
  discard
else:
  var holdHandler {.importc: "parsesegHoldHandler".}: cint # in mapguard's C (the hook)

  var inHandler {.importc: "parsesegInHandler".}: cint

  proc atomicStore(
    p: ptr cint, v: cint, order: cint
  ) {.importc: "__atomic_store_n", nodecl.}

  proc atomicLoad(p: ptr cint, order: cint): cint {.importc: "__atomic_load_n", nodecl.}

  const
    SeqCst = 5 # __ATOMIC_SEQ_CST
    WaitAttempts = 3

  proc store(p: ptr cint, v: cint) =
    atomicStore(p, v, SeqCst)

  proc load(p: ptr cint): cint =
    atomicLoad(p, SeqCst)

  var tmp: typeof(scratchDir("parseseg_tguardslot"))

  proc mappedAt(a: uint): bool =
    ## Some mapping of this process holds address `a`.
    for line in lines("/proc/self/maps"):
      let r = line.split(' ')[0].split('-')
      if fromHex[uint](r[0]) <= a and a < fromHex[uint](r[1]):
        return true
    false

  var reader: Thread[pointer]

  var done: Atomic[bool]

  var seen: Atomic[int]

  proc readPastTheCut(p: pointer) {.thread.} =
    # One load of a page wholly past the cut: it faults, and the handler holds
    # inside the map's slot. Nothing else of the map is read (a reader racing
    # the close of its own file is the caller's bug; what must not happen is
    # the handler's zero pages landing on memory reused since).
    seen.store(int(volatileLoad(cast[ptr byte](p))))
    done.store(true)

  proc run(releaseDuringClose: bool): bool =
    ## Lets the handler go during the wait or after close returns.
    ## Returns true if close waited through to the handler leaving.
    let p = tmp / "survey.sgy"
    copyFile(demoDir() / "survey.sgy", p)
    var f = openSeismic(p, opts = OpenOptions(access: faMapped))
    let g = f.unsafeGuard
    let base = cast[uint](f.unsafeMemory)
    let size = getFileSize(p)
    store(addr inHandler, 0)
    store(addr holdHandler, 1)
    doAssert posix.truncate(p.cstring, Off(size div 2)) == 0
    done.store(false)
    seen.store(-1)
    createThread(
      reader, readPastTheCut, cast[pointer](base + uint(size - 4096) and not 4095'u)
    )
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
    let mapped = mappedAt(base)
    if releaseDuringClose:
      doAssert wait != gwIdle, "close did not wait for the handler inside the slot"
      joinThread(letGo)
    else:
      store(addr holdHandler, 0)
    joinThread(reader)
    doAssert done.load and seen.load == 0 # the read went on over a zero page
    result = wait == gwWaiting
    if releaseDuringClose:
      if result:
        doAssert not mapped, "a map whose handler left was not unmapped"
    else:
      let ms = waited.inMilliseconds
      doAssert waited >= initDuration(milliseconds = UnguardWaitMs * 9 div 10),
        "close did not wait for the handler (" & $ms & " ms)"
      doAssert waited < initDuration(seconds = 10),
        "close waited without a bound (" & $ms & " ms)"
      doAssert mapped, "the map was unmapped under a handler still inside its slot"

proc main*() =
  when not defined(linux) or not mapsGuarded:
    echo "tguardslot: skipped: needs the guard (Linux, without -d:parseSegNoMapGuard)"

    quit 0
  else:
    tmp = scratchDir("parseseg_tguardslot")

    block a_handler_that_leaves_the_slot_is_waited_for:
      for attempt in 1 .. WaitAttempts:
        if run(true):
          break
        doAssert attempt < WaitAttempts, "the handler stalled through every close wait"

    block a_handler_that_stays_keeps_the_map:
      # Held past `UnguardWaitMs`: the close returns, the map stays (a leak),
      # and the handler's zero pages land on it, not on memory reused since.
      discard run(false)

    block other_files_still_work:
      var g =
        openSeismic(demoDir() / "survey.sgy", opts = OpenOptions(access: faMapped))
      doAssert g.readTraces(0 ..< g.len).shape[0] == g.len
      g.close()

    echo "tguardslot: ok"

when isMainModule:
  main()
