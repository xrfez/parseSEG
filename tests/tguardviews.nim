## The guard's registry on every platform that tracks maps, Windows views
## included (where no handler is installed): a map is registered, its slot
## counted into by a handler (here a thread standing in for one), and
## `unguard` waits for that handler before it returns how the map is to be
## released, read after the wait; `close` does what it returns.
##
## Built with `-d:parseSegGuardTestHook` (tguardviews.nims): `enterSlot` and
## `leaveSlot` count a thread into and out of a slot as a handler does, and
## `setGuardState` sets what a handler would have left in the range. On
## Windows the thread does to the view what a handler will (unmaps it and
## reserves its range), and the test asks `VirtualQuery` what `close` left.
## Runs under wine (`nim c --os:windows --cc:clang` with `zig cc -target
## x86_64-windows-gnu`).
##
## Seen failing, one change at a time: the Windows wait in `unguard` taken
## out, and the state read before the wait ("unguard decided before the
## handler left: mrUnmap"); `vsLost` released as `mrUnmap` ("vsLost:
## mrUnmap"); `close` unmapping on `mrFree` or on `mrLeave` (Windows: "error
## closing mapping": the range is no view; Linux, `mrLeave`: "the view was
## released under a holder still inside its slot"); `countIn` without the
## reload of `base` ("a handler counted into a slot let go").
##
## A 250 ms pause before the holder left broke the old elapsed-time check.
## The holder now leaves when close enters the wait, and the test checks
## what close released. A timeout earns a fresh attempt with a new view.
## With an immediate return from `unguard`, close fails its wait check.
##
## Separate binary: needs -d:parseSegGuardTestHook (tguardviews.nims), which no combined build has.

# test-separate: needs -d:parseSegGuardTestHook from tguardviews.nims

import std/[assertions, atomics, monotimes, os, strutils, times]

import parseSEG/io/memsource

import parseSEG/private/mapguard

import ./utils/testutils

when defined(windows):
  import std/winlean

  type MemoryBasicInformation {.
    importc: "MEMORY_BASIC_INFORMATION", header: "<windows.h>"
  .} = object
    State: uint32
    Type: uint32

  const
    MemCommit = 0x1000'u32
    MemReserve = 0x2000'u32
    MemRelease = 0x8000'u32
    MemFree = 0x10000'u32
    MemMapped = 0x40000'u32
    PageNoAccess = 0x01'u32
    PageReadWrite = 0x04'u32

  proc virtualQuery(
    a: pointer, info: ptr MemoryBasicInformation, n: csize_t
  ): csize_t {.stdcall, importc: "VirtualQuery", header: "<windows.h>".}

  proc virtualAlloc(
    a: pointer, size: csize_t, kind, protect: uint32
  ): pointer {.stdcall, importc: "VirtualAlloc", header: "<windows.h>".}

  proc virtualFree(
    a: pointer, size: csize_t, kind: uint32
  ): int32 {.stdcall, importc: "VirtualFree", header: "<windows.h>".}

  proc query(p: pointer): MemoryBasicInformation =
    result = MemoryBasicInformation()
    doAssert virtualQuery(p, addr result, csize_t(sizeof(result))) != 0

  proc isView(p: pointer): bool =
    ## `p` lies in a mapped view.
    let q = query(p)
    q.State == MemCommit and q.Type == MemMapped

  proc replace(p: pointer, size: int) =
    ## What a handler does to a view whose read failed: unmaps it and
    ## reserves its range in its place.
    doAssert unmapViewOfFile(p) != 0
    doAssert virtualAlloc(p, csize_t(size), MemReserve, PageNoAccess) == p,
      "the view's range could not be reserved"

else:
  import std/posix

  proc isView(p: pointer): bool =
    ## `p` lies in a mapping of this process (`/proc/self/maps`).
    let a = cast[uint](p)
    for line in lines("/proc/self/maps"):
      let r = line.split(' ')[0].split('-')
      if fromHex[uint](r[0]) <= a and a < fromHex[uint](r[1]):
        return true
    false

const
  WaitAttempts = 3
  Rounds = 20 # views registered and closed while a holder is inside

  FakeMap = cast[pointer](0x7f00_0000_0000'u)
    # The registry stores an address and never touches what lies there:
    # slots for the release choice are registered at an address no map has.
  FakeLen = 1 shl 20

let noFile = MapFile(when defined(windows): INVALID_HANDLE_VALUE else: -1)

var
  holder: Thread[MapGuard]
  inside, letGo: Atomic[bool]
  wasView: Atomic[bool]
  waitForClose: Atomic[bool]
  replaceSize: Atomic[int]
  setZeroed: Atomic[bool]
  viewAt: Atomic[uint] # the view the holder's slot registers (0: none, a fake address)

proc hold(g: MapGuard) {.thread.} =
  # The holder leaves once close waits or the test lets it go. Before leaving
  # it checks the map and may replace it as a handler of a failed read does.
  doAssert enterSlot(g, slotBase(g)), "the holder could not count into a live slot"
  inside.store(true)
  if waitForClose.load:
    while g.guardWaitState == gwIdle:
      sleep(1)
  else:
    while not letGo.load:
      sleep(1)
  let p = cast[pointer](viewAt.load)
  wasView.store(p == nil or isView(p))
  when defined(windows):
    let n = replaceSize.load
    if n > 0:
      replace(p, n)
  if setZeroed.load:
    setGuardState(g, vsZeroed)
  leaveSlot(g)

proc startHolder(
    g: MapGuard,
    view: pointer = nil,
    replaceBytes = 0,
    zeroed = false,
    releaseDuringClose = true,
) =
  doAssert g.guardWaitState == gwIdle,
    "a new registration retained the last close's wait state"
  viewAt.store(cast[uint](view))
  inside.store(false)
  letGo.store(false)
  waitForClose.store(releaseDuringClose)
  replaceSize.store(replaceBytes)
  setZeroed.store(zeroed)
  createThread(holder, hold, g)
  let t0 = getMonoTime()
  while not inside.load:
    doAssert getMonoTime() - t0 < initDuration(seconds = 10), "the holder never came in"
    sleep(1)

proc main*() =
  doAssert mapsTracked, "maps are not tracked on this platform"
  let tmp = scratchDir("parseseg_tguardviews")
  let path = tmp / "survey.sgy"
  copyFile(demoDir() / "survey.sgy", path)
  let size = int(getFileSize(path))

  block the_release_follows_the_state:
    for (state, want) in [
      (vsLive, mrUnmap), (vsReplacing, mrLeave), (vsZeroed, mrFree), (vsLost, mrLeave)
    ]:
      let g = guardMap(FakeMap, FakeLen, noFile, false)
      doAssert g != nil
      setGuardState(g, state)
      let got = unguard(g)
      doAssert got == want, $state & ": " & $got

  block the_state_is_read_after_the_wait:
    # The handler replaces the view while `unguard` waits: the release must
    # be the one for what it left, not for what was there when the wait began.
    for attempt in 1 .. WaitAttempts:
      let g = guardMap(FakeMap, FakeLen, noFile, false)
      startHolder(g, zeroed = true)
      let got = unguard(g)
      let wait = g.guardWaitState
      doAssert wait != gwIdle, "unguard did not wait for the holder"
      joinThread(holder)
      if wait == gwWaiting:
        doAssert got == mrFree, "unguard decided before the handler left: " & $got
        break
      doAssert attempt < WaitAttempts, "the holder stalled through every unguard wait"

  block a_slot_let_go_takes_no_handler:
    # A handler found its address in the slot, then the close let it go (and
    # the slot was taken again for a map at the same address): it must not
    # count in.
    let g = guardMap(FakeMap, FakeLen, noFile, false)
    let raw = slotBase(g)
    doAssert unguard(g) == mrUnmap
    doAssert not enterSlot(g, raw), "a handler counted into a slot let go"
    let again = guardMap(FakeMap, FakeLen, noFile, false)
    doAssert again == g, "the slot let go was not taken again"
    doAssert not enterSlot(g, raw), "a handler counted into a slot reused since"
    doAssert unguard(again) == mrUnmap

  block close_waits_for_a_holder_then_releases:
    # Views registered and closed in a loop, a holder inside each slot. On
    # Windows every other holder replaces the view first: `close` must free
    # the reserved range, not unmap it.
    for round in 0 ..< Rounds:
      let replaced = defined(windows) and round mod 2 == 1
      for attempt in 1 .. WaitAttempts:
        var s = openMemFileSource(path, access = faMapped)
        let g = s.mapGuard
        doAssert g != nil, "a mapped view has no slot"
        let p = cast[pointer](s.memory)
        startHolder(g, p, replaceBytes = (if replaced: size else: 0), zeroed = replaced)
        s.close()
        let wait = g.guardWaitState
        doAssert wait != gwIdle, "close did not wait for the holder"
        joinThread(holder)
        doAssert wasView.load, "the view was released under a holder inside its slot"
        if wait == gwWaiting:
          when defined(windows):
            doAssert query(p).State == MemFree,
              "round " & $round & ": the range was not released"
          else:
            doAssert not isView(p), "the map was not unmapped"
          break
        doAssert attempt < WaitAttempts,
          "round " & $round & ": the holder stalled through every close wait"

  when defined(windows):
    block close_releases_what_the_state_says:
      # Without a holder: a view left live is unmapped, a range the handler
      # reserved is freed, one another allocation took is left to it.
      for state in [vsLive, vsZeroed, vsLost, vsReplacing]:
        var s = openMemFileSource(path, access = faMapped)
        let p = cast[pointer](s.memory)
        case state
        of vsZeroed:
          replace(p, size)
        of vsLost:
          doAssert unmapViewOfFile(p) != 0
          doAssert virtualAlloc(
            p, csize_t(size), MemReserve or MemCommit, PageReadWrite
          ) == p
        else:
          discard
        setGuardState(s.mapGuard, state)
        s.close()
        let q = query(p)
        case state
        of vsLive, vsZeroed:
          doAssert q.State == MemFree, $state & ": the range was not released"
        of vsLost:
          doAssert q.State == MemCommit and q.Type != MemMapped,
            "vsLost: the range was released"
          doAssert virtualFree(p, 0, MemRelease) != 0
        of vsReplacing:
          doAssert isView(p), "vsReplacing: the view was released"
          doAssert unmapViewOfFile(p) != 0

  block a_holder_that_stays_leaves_the_map:
    # Past `UnguardWaitMs` the close returns, the map stays (a leak) and its
    # slot is never reused.
    var s = openMemFileSource(path, access = faMapped)
    let g = s.mapGuard
    let p = cast[pointer](s.memory)
    startHolder(g, p, releaseDuringClose = false)
    let t0 = getMonoTime()
    s.close()
    let waited = getMonoTime() - t0
    let ms = waited.inMilliseconds
    doAssert waited >= initDuration(milliseconds = UnguardWaitMs * 9 div 10),
      "close did not wait for the holder (" & $ms & " ms)"
    doAssert waited < initDuration(seconds = 10),
      "close waited without a bound (" & $ms & " ms)"
    doAssert isView(p), "the view was released under a holder still inside its slot"
    var others: seq[MemFileSource] = @[]
    for _ in 0 ..< 3:
      others.add openMemFileSource(path, access = faMapped)
      doAssert others[^1].mapGuard != g, "the slot of a map left for good was reused"
    for o in others:
      o.close()
    letGo.store(true)
    joinThread(holder)
    when defined(windows):
      doAssert unmapViewOfFile(p) != 0
    else:
      doAssert munmap(p, size) == 0

  echo "tguardviews: ok"

when isMainModule:
  main()
