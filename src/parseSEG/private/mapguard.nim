## A mapped file cut short while it is mapped must not end the program. On
## POSIX a read of a mapped page that lies wholly past the file's end raises
## `SIGBUS`, and another program (a recorder, a copy over the file, a sync
## tool) can cut a file at any time. Every map of a `MemFileSource` is
## registered here, with the file's descriptor. A `SIGBUS` handler, installed
## with the first map, finds the map the faulting address lies in, lowers its
## `cut` (the bytes still in the file: the least of the faulting page's
## offset and the file's size now) and maps anonymous zero pages over the
## map from that page to its end, so the read goes on over zeros. Readers
## compare what they read with `guardCut` afterwards and fail what lies past
## it. A fault at any other address, and a `SIGBUS` that a program sent
## (`kill`, `sigqueue`), goes to the handler installed before this one
## (Nim's, a sanitizer's, the default).
##
## A read racing the close of its own file (a caller's bug) must not make
## the handler map zero pages over memory that the close unmapped and the
## process reused: the handler counts itself into the slot (`busy`) and
## loads `base` again before it maps, and `unguard` clears `base` and waits
## for `busy` to be 0 (for at most `UnguardWaitMs`; past that the map is
## left mapped and the slot is never reused: a leak instead of zeros over
## another map, for a handler stopped in `fstat` on a hung share).
##
## The fast path costs one atomic load per check (`guardCut`). The handler
## makes no managed memory, no Nim stack frame (also in a debug build: its
## atomics are the C compiler's builtins) and these system calls only:
## `fstat`, `sigaction` and `raise`, which POSIX lists as async-signal-safe,
## and `mmap`, which it does not list but which is a plain system call on
## Linux and macOS.
##
## Windows refuses to cut a mapped file, but a view's read can still fail
## (an in-page error: a disk or a share gone, a detached virtual disk). Every
## view is registered there too, with its file's handle and the `state` of
## its range. A vectored exception handler, installed with the first map,
## answers an in-page error inside a live view by setting the cut to 0 and
## the failed flag (POSIX lowers the cut to the faulting page), stores the
## NTSTATUS beside them in the open's stop (`guardStatus`), unmaps the view and
## reserves its range so the faulting read goes on over zeros. The whole file
## then reads as gone until it is opened again (readable 0; every read fails).
## Any other exception passes on to the handlers after it. Seen on
## windows-latest with a detached virtual disk (status 0xC000026E). `unguard`
## returns how the range is to be released, read after its wait, and the close
## does that.
##
## The OS gives zeros, not a fault, for the bytes between a new end and the
## end of its page: a read of those alone is not seen as cut until some read
## reaches a page past them, or `lowerGuardCut` is told the size.
##
## `-d:parseSegNoMapGuard` leaves the handler out, for a program that owns
## `SIGBUS` (or, on Windows, its exception chain) itself (a JVM, a Go runtime,
## a crash reporter that must see every fault first): POSIX makes no
## `sigaction`, Windows installs no exception handler, and a read past a cut,
## or of a page the OS cannot read, ends the program as in parseSEG 0.11.
## Every map still gets its slot and keeps its file (`mapsTracked`), so
## a cut that `lowerGuardCut` is told of (`cutShort` asks the size) fails the
## reads past it as with the guard.

import std/[atomics, strutils]
when defined(posix):
  import std/[locks, posix]
elif defined(windows):
  import std/[locks, monotimes, times, winlean]

const
  mapsTracked* = (defined(posix) or defined(windows)) and not defined(nimscript)
    ## Maps are registered with their file (POSIX: its descriptor; Windows:
    ## its handle) on this platform.
  mapsGuarded* = mapsTracked and not defined(parseSegNoMapGuard)
    ## A fault handler guards the registered maps (POSIX: `SIGBUS`; Windows:
    ## a vectored exception handler for an in-page error), not with
    ## `-d:parseSegNoMapGuard`.

when defined(parseSegGuardTestHook):
  type GuardWaitState* = enum
    ## The close's progress while a handler holds the slot.
    gwIdle ## The close has yet to wait for the handler.
    gwWaiting ## The close entered the wait.
    gwTimedOut ## The close gave up and left the slot and range in place.

type
  MapFile* = (when defined(windows): Handle else: cint)
    ## The mapped file as the OS knows it: a descriptor (POSIX), a handle (Windows).

  ViewState* = enum
    ## What a map's range holds. The Windows handler, inside the slot, is
    ## what moves a view from `vsLive` (on an in-page error); a POSIX map
    ## stays `vsLive` (its zero pages go with its unmap).
    vsLive ## the map as it was mapped
    vsReplacing ## a handler is replacing the view: unmapped, its range not yet reserved
    vsZeroed ## the handler reserved the view's range: memory of its own (zeros)
    vsLost ## another allocation took the range before the handler reserved it

  MapRelease* = enum
    ## How a map is released once `unguard` let go of it.
    mrUnmap ## unmap it (and close its file)
    mrFree ## its range is the guard's own memory (`vsZeroed`): free that, close the file
    mrLeave ## leave the range and the file as they are, for good

  StopState = object
    owners: Atomic[int] # registrations, including those held by old pins
    cut: Atomic[int64] # bytes still in the file; high(int64) until a cut is seen
    shortened: Atomic[bool] # a shorter file was seen, even if a read also failed
    failed: Atomic[bool] # a mapped or positional read failed
    status: Atomic[uint32]
      # Windows: the NTSTATUS of the last failed mapped read; 0 until one

  GuardSlot = object
    used: bool # taken; read and changed under `guardLock`
    span: uint # bytes of the map, rounded up to whole pages
    fd: MapFile # the mapped file, for its size
    writable: bool # the map is writable: the zero pages are too
    stop: ptr StopState # retained before publication, until all handlers leave
    state: Atomic[ViewState] # what the range holds; set by a handler inside the slot
    base: Atomic[uint]
      # the map's address, a generation in its low (page offset) bits; 0
      # while the slot is free: a slot reused for a map at the same address
      # has another value
    busy: Atomic[int32] # handlers inside the slot; `unguard` waits for none
    when defined(parseSegGuardTestHook):
      waitState: Atomic[GuardWaitState]
    gen: uint # the generation of the last map; under `guardLock`

  MapGuard* = ptr GuardSlot
    ## A registered map (nil: not registered: an empty file, a platform
    ## that tracks no maps).

const SlotsPerBlock = 64

type SlotBlock = object
  slots: array[SlotsPerBlock, GuardSlot]
  next: Atomic[ptr SlotBlock] # blocks are added at the end and never freed

when mapsTracked:
  var
    guardLock: Lock # guards `used`, adding blocks and the installation
    installed: bool # under `guardLock`
    firstBlock: SlotBlock # the handler walks the blocks from here
    pageMask: uint

  initLock(guardLock)

  when defined(windows):
    type SystemInfo {.importc: "SYSTEM_INFO", header: "<windows.h>".} = object
      dwPageSize: uint32

    proc getSystemInfo(
      info: ptr SystemInfo
    ) {.stdcall, importc: "GetSystemInfo", header: "<windows.h>".}

  proc pageSize(): uint =
    when defined(windows):
      var info: SystemInfo
      getSystemInfo(addr info)
      uint(info.dwPageSize)
    else:
      uint(sysconf(SC_PAGESIZE))

when defined(posix):
  template regularStat*(fd: cint, st: var Stat): bool =
    ## `fstat(fd)` into `st` succeeded on a regular file: only its size can
    ## confirm a shrink (a character device reports 0). A template with the
    ## mode test inline (`S_ISREG` is a call), as the signal handler needs.
    fstat(fd, st) == 0 and (cast[cint](st.st_mode) and S_IFMT) == S_IFREG

when mapsGuarded:
  import std/oserrors
  when defined(parseSegGuardTestHook):
    # Tests: the handler waits here, counted into its slot, while a flag is
    # set (`tests/tguardslot`, `tests/twinguardslot`).
    {.
      emit: """
int parsesegHoldHandler = 0, parsesegInHandler = 0;
static void parsesegGuardHook(void) {
  __atomic_store_n(&parsesegInHandler, 1, __ATOMIC_SEQ_CST);
  while (__atomic_load_n(&parsesegHoldHandler, __ATOMIC_SEQ_CST)) {}
}
"""
    .}
    proc parsesegGuardHook() {.importc, nodecl.}

when mapsGuarded and defined(posix):
  var previous: Sigaction # the SIGBUS action before ours
  var errnoVar {.importc: "errno", header: "<errno.h>".}: cint
  proc c_raise(sig: cint): cint {.importc: "raise", header: "<signal.h>".}
  proc c_sigaction(
    sig: cint, act, old: ptr Sigaction
  ): cint {.importc: "sigaction", header: "<signal.h>".}
    # `std/posix` has no form that only reads the action (`act` nil).

  when defined(linux):
    var busAdrErr {.importc: "BUS_ADRERR", header: "<signal.h>".}: cint
      # The code of a fault on a page the file no longer backs (or cannot be read).

when mapsTracked:
  # The handler's atomics are the C compiler's builtins (POSIX: gcc or clang),
  # on the same words as the `Atomic` fields: `std/atomics`' procs are Nim
  # procs, which push a stack frame in a debug build.
  var
    atomicRelaxed {.importc: "__ATOMIC_RELAXED", nodecl.}: cint
    atomicAcquire {.importc: "__ATOMIC_ACQUIRE", nodecl.}: cint
    atomicSeqCst {.importc: "__ATOMIC_SEQ_CST", nodecl.}: cint
  proc atomicLoad(p: ptr uint, order: cint): uint {.importc: "__atomic_load_n", nodecl.}
  proc atomicLoad(
    p: ptr int64, order: cint
  ): int64 {.importc: "__atomic_load_n", nodecl.}

  proc atomicCas(
    p, expected: ptr int64, desired: int64, weak: bool, success, failure: cint
  ): bool {.importc: "__atomic_compare_exchange_n", nodecl.}

  proc atomicStore(
    p: ptr bool, value: bool, order: cint
  ) {.importc: "__atomic_store_n", nodecl.}

  proc atomicAdd(
    p: ptr int32, v: int32, order: cint
  ): int32 {.importc: "__atomic_add_fetch", nodecl.}

  proc atomicLoad(
    p: ptr ViewState, order: cint
  ): ViewState {.importc: "__atomic_load_n", nodecl.}

  proc atomicStore(
    p: ptr ViewState, value: ViewState, order: cint
  ) {.importc: "__atomic_store_n", nodecl.}

  proc atomicStore(
    p: ptr uint32, value: uint32, order: cint
  ) {.importc: "__atomic_store_n", nodecl.}

  proc atomicCas(
    p, expected: ptr ViewState, desired: ViewState, weak: bool, success, failure: cint
  ): bool {.importc: "__atomic_compare_exchange_n", nodecl.}

  static:
    doAssert sizeof(Atomic[uint]) == sizeof(uint) and sizeof(Atomic[int64]) == 8 and
      sizeof(Atomic[ptr SlotBlock]) == sizeof(uint) and
      sizeof(Atomic[bool]) == sizeof(bool)
    doAssert sizeof(Atomic[ViewState]) == sizeof(ViewState) and
      sizeof(Atomic[uint32]) == sizeof(uint32)

  {.push stackTrace: off, lineTrace: off, checks: off.}

  proc lowerCut(s: ptr GuardSlot, cut: int64) {.inline, raises: [].} =
    let p = cast[ptr int64](addr s.stop.cut)
    var cur = atomicLoad(p, atomicRelaxed)
    while cut < cur and
        not atomicCas(p, addr cur, cut, true, atomicSeqCst, atomicRelaxed):
      discard

  proc countIn(s: ptr GuardSlot, raw: uint): bool {.inline, raises: [].} =
    # A handler that found its address in the slot whose `base` was `raw`:
    # counted in, then the slot checked again. Either `unguard` sees this
    # handler and waits, or this handler sees the slot cleared (or reused:
    # another generation), counts out (false) and leaves it alone.
    let busy = cast[ptr int32](addr s.busy)
    discard atomicAdd(busy, 1, atomicSeqCst)
    result = atomicLoad(cast[ptr uint](addr s.base), atomicSeqCst) == raw
    if not result:
      discard atomicAdd(busy, -1, atomicSeqCst)

  proc countOut(s: ptr GuardSlot) {.inline, raises: [].} =
    discard atomicAdd(cast[ptr int32](addr s.busy), -1, atomicSeqCst)

  {.pop.}

  when defined(parseSegGuardTestHook):
    proc slotBase*(g: MapGuard): uint =
      ## Tests: the slot's `base` as a handler loads it before it counts in.
      g.base.load(moAcquire)

    proc enterSlot*(g: MapGuard, raw: uint): bool =
      ## Tests: counts into the slot of `g` as a handler that loaded `raw`
      ## from it (`slotBase`) does; false when the slot was let go
      ## (`unguard`) or reused since. `leaveSlot` counts out.
      raw != 0 and g.countIn(raw)

    proc leaveSlot*(g: MapGuard) =
      ## Tests: counts out of the slot of `g` (after `enterSlot`).
      g.countOut()

    proc setGuardState*(g: MapGuard, state: ViewState) =
      ## Tests: sets what the range of `g` holds, as a handler inside its slot would.
      g.state.store(state, moRelease)

when mapsGuarded and defined(posix):
  {.push stackTrace: off, lineTrace: off, checks: off.}

  proc chain(sig: cint, info: ptr SigInfo, ctx: pointer) {.raises: [].} =
    # The fault is not ours: what the action before ours would have done.
    # A C signal handler raises no Nim exception (Nim's own ends the process).
    type
      InfoHandler =
        proc(sig: cint, info: ptr SigInfo, ctx: pointer) {.noconv, raises: [].}
      PlainHandler = proc(sig: cint) {.noconv, raises: [].}

    if (previous.sa_flags and SA_SIGINFO) != 0:
      # `sa_sigaction` is a template on Linux (a union member in C).
      let h = cast[InfoHandler](previous.sa_sigaction)
      if h != nil:
        h(sig, info, ctx)
        return
    else:
      let h = previous.sa_handler
      if h != SIG_DFL and h != SIG_IGN and h != nil:
        cast[PlainHandler](h)(sig)
        return
    # The default action, restored, and the signal raised again: blocked
    # while this handler runs, it ends the process when the handler returns.
    var dfl: Sigaction
    dfl.sa_handler = SIG_DFL
    discard sigemptyset(dfl.sa_mask)
    discard c_sigaction(SIGBUS, addr dfl, nil)
    discard c_raise(sig)

  proc sentByTheKernel(info: ptr SigInfo): bool {.inline.} =
    # A fault of this thread's access, whose `si_addr` is the address: not a
    # `SIGBUS` a program sent (`kill`, `sigqueue`, `raise`), whose `si_addr`
    # is other data (Linux: the sender's pid and uid) and may lie in a map.
    when defined(linux):
      info.si_code == busAdrErr
    else:
      info.si_code < 0x10000 # BSD and macOS: `SI_USER` and the like are 0x1000x

  proc onBus(sig: cint, info: ptr SigInfo, ctx: pointer) {.noconv, raises: [].} =
    let saved = errnoVar
    if info != nil and info.sentByTheKernel:
      let a = cast[uint](info.si_addr)
      var b = addr firstBlock
      while b != nil:
        for i in 0 ..< SlotsPerBlock:
          let s = addr b.slots[i]
          let raw = atomicLoad(cast[ptr uint](addr s.base), atomicAcquire)
          let base = raw and not pageMask
          if raw != 0 and a >= base and a - base < s.span:
            if not s.countIn(raw):
              b = nil
              break
            when defined(parseSegGuardTestHook):
              parsesegGuardHook()
            let page = (a - base) and not pageMask
            var cut = int64(page)
            var st: Stat
            if regularStat(s.fd, st) and int64(st.st_size) <= cut:
              atomicStore(cast[ptr bool](addr s.stop.shortened), true, atomicSeqCst)
              cut = int64(st.st_size) # a regular file, and shorter: cut short
            else:
              # The file still holds the page (or cannot say): the OS could
              # not read it, an I/O error (a network share gone, a disk).
              atomicStore(cast[ptr bool](addr s.stop.failed), true, atomicSeqCst)
            s.lowerCut(cut)
            let prot =
              if s.writable:
                PROT_READ or PROT_WRITE
              else:
                PROT_READ
            let mapped =
              mmap(
                cast[pointer](base + page),
                int(s.span - page),
                prot,
                MAP_PRIVATE or MAP_ANONYMOUS or MAP_FIXED,
                -1,
                0,
              ) != MAP_FAILED
            s.countOut()
            if mapped:
              errnoVar = saved
              return # the faulting access runs again, over zeros
            b = nil # could not map: the fault ends the process as before
            break
        if b != nil:
          b =
            cast[ptr SlotBlock](atomicLoad(cast[ptr uint](addr b.next), atomicAcquire))
    errnoVar = saved
    chain(sig, info, ctx)

  {.pop.}

  proc install() =
    # Under `guardLock`. The previous action is read first, so it is in
    # place before the handler can run.
    if c_sigaction(SIGBUS, nil, addr previous) != 0:
      raiseOSError(osLastError(), "sigaction")
    var act: Sigaction
    act.sa_sigaction = onBus
    act.sa_flags = SA_SIGINFO or SA_ONSTACK
    discard sigemptyset(act.sa_mask)
    if c_sigaction(SIGBUS, addr act, nil) != 0:
      raiseOSError(osLastError(), "sigaction")
    installed = true

elif mapsGuarded and defined(windows):
  type
    ExceptionRecordObj {.importc: "EXCEPTION_RECORD", header: "<windows.h>".} = object
      ExceptionCode: uint32
      NumberParameters: uint32
      ExceptionInformation: array[15, uint]

    ExceptionPointers {.importc: "EXCEPTION_POINTERS", header: "<windows.h>".} = object
      ExceptionRecord: ptr ExceptionRecordObj

    VectoredHandler = proc(info: ptr ExceptionPointers): clong {.stdcall, raises: [].}

  const
    StatusAccessViolation = 0xC0000005'u32
    StatusInPageError = 0xC0000006'u32
    ContinueExecution = clong(-1)
    ContinueSearch = clong(0)
    WriteFault = 1'u # `ExceptionInformation[0]` of a write
    ExecuteFault = 8'u # `ExceptionInformation[0]` of a data execution prevention fault
    MemCommit = 0x1000'u32
    MemReserve = 0x2000'u32
    PageNoAccess = 0x01'u32
    PageReadOnly = 0x02'u32
    PageReadWrite = 0x04'u32
    CommitBytes = 64'u shl 10 # what one fault in a reserved range commits
    AccessFaultFails = defined(parseSegGuardTestHook)
      # Tests: an access violation in a live view is taken as a failed read
      # (a page the test set `PAGE_NOACCESS`), as wine cannot give an in-page error.

  proc addVectoredExceptionHandler(
    first: uint32, handler: VectoredHandler
  ): pointer {.stdcall, importc: "AddVectoredExceptionHandler", header: "<windows.h>".}

  proc unmapView(
    a: pointer
  ): int32 {.stdcall, importc: "UnmapViewOfFile", header: "<windows.h>".}

  proc virtualAlloc(
    a: pointer, size: csize_t, kind, protect: uint32
  ): pointer {.stdcall, importc: "VirtualAlloc", header: "<windows.h>".}

  proc switchToThread(): int32 {.
    stdcall, importc: "SwitchToThread", header: "<windows.h>"
  .}

  {.push stackTrace: off, lineTrace: off, checks: off.}

  proc replaceView(
      s: ptr GuardSlot, base: uint, status: uint32
  ) {.inline, raises: [].} =
    # The handler that moved the slot from `vsLive` to `vsReplacing`: the
    # stop first (a reader that meets the zeros finds it), then the view
    # unmapped and its range reserved, which no other allocation may take
    # meanwhile (else `vsLost`: the range is not ours, the fault passes on).
    atomicStore(cast[ptr uint32](addr s.stop.status), status, atomicSeqCst)
    atomicStore(cast[ptr bool](addr s.stop.failed), true, atomicSeqCst)
    s.lowerCut(0)
    let at = cast[pointer](base)
    let kept =
      unmapView(at) != 0 and
      virtualAlloc(at, csize_t(s.span), MemReserve, PageNoAccess) == at
    atomicStore(
      cast[ptr ViewState](addr s.state), if kept: vsZeroed else: vsLost, atomicSeqCst
    )

  proc commitAt(s: ptr GuardSlot, base, a: uint): bool {.inline, raises: [].} =
    # The 64 KiB around `a` in a range the handler reserved, committed: it
    # reads zeros (a commit of pages committed already changes nothing).
    let at = (a - base) and not (CommitBytes - 1)
    let prot = if s.writable: PageReadWrite else: PageReadOnly
    virtualAlloc(
      cast[pointer](base + at), csize_t(min(CommitBytes, s.span - at)), MemCommit, prot
    ) != nil

  proc onException(info: ptr ExceptionPointers): clong {.stdcall, raises: [].} =
    # An in-page error in a live view replaces the view (`replaceView`); an
    # access in a range a handler reserved commits zeros there. Everything
    # else goes on to the next handler: other codes (C++ exceptions, guard
    # pages, stack overflows) at once, then an address in no slot, an access
    # violation in a live view (a bug), a write to a read-only map, a range
    # lost to another allocation, a commit that failed.
    result = ContinueSearch
    let r = info.ExceptionRecord
    let code = r.ExceptionCode
    if (code == StatusInPageError or code == StatusAccessViolation) and
        r.NumberParameters >= 2 and r.ExceptionInformation[0] != ExecuteFault:
      let a = r.ExceptionInformation[1]
      var b = addr firstBlock
      while b != nil:
        for i in 0 ..< SlotsPerBlock:
          let s = addr b.slots[i]
          let raw = atomicLoad(cast[ptr uint](addr s.base), atomicAcquire)
          let base = raw and not pageMask
          if raw != 0 and a >= base and a - base < s.span:
            if s.countIn(raw):
              when defined(parseSegGuardTestHook):
                parsesegGuardHook()
              let state = cast[ptr ViewState](addr s.state)
              var now = atomicLoad(state, atomicSeqCst)
              if now == vsLive and (code == StatusInPageError or AccessFaultFails):
                if atomicCas(
                  state, addr now, vsReplacing, false, atomicSeqCst, atomicSeqCst
                ):
                  s.replaceView(
                    base,
                    if r.NumberParameters >= 3:
                      uint32(r.ExceptionInformation[2])
                    else:
                      code,
                  )
                now = atomicLoad(state, atomicSeqCst)
              while now == vsReplacing: # another handler is replacing the view
                discard switchToThread()
                now = atomicLoad(state, atomicSeqCst)
              # A write to a read-only map faults on its zeros too: not ours.
              if now == vsZeroed and
                  (s.writable or r.ExceptionInformation[0] != WriteFault) and
                  s.commitAt(base, a):
                result = ContinueExecution # the faulting access runs again, over zeros
              s.countOut()
            b = nil # the address lies in one slot at most
            break
        if b != nil:
          b =
            cast[ptr SlotBlock](atomicLoad(cast[ptr uint](addr b.next), atomicAcquire))

  {.pop.}

  proc install() =
    # Under `guardLock`. First in the chain: it passes on what is not its own.
    if addVectoredExceptionHandler(1, onException) == nil:
      raiseOSError(osLastError(), "AddVectoredExceptionHandler")
    installed = true

proc retainStop(previous: MapGuard): ptr StopState {.raises: [].} =
  # The previous registration is still owned by the file during a remap.
  if previous == nil:
    result = createShared(StopState)
    result.cut.store(high(int64), moRelaxed)
  else:
    result = previous.stop
  discard result.owners.fetchAdd(1, moRelaxed)

proc dropStop(g: MapGuard) {.raises: [].} =
  if g.stop.owners.fetchSub(1, moAcquireRelease) == 1:
    freeShared(g.stop)

proc guardMap*(
    mem: pointer, len: int, fd: MapFile, writable: bool, previous: MapGuard = nil
): MapGuard =
  ## Registers the map `mem[0 ..< len]` of the open file `fd`, which stays
  ## open until `unguard`. nil where maps are not tracked, or for an empty
  ## map. The registration shares the stop state (the cut and both bits) of
  ## `previous`, a live registration of the same open (a writable map that
  ## replaces it), or starts a clean one for nil. Raises `OSError` if the
  ## handler cannot be installed. With `-d:parseSegNoMapGuard` the map
  ## gets its slot (its cut, its file, its `vsLive` state) but no handler:
  ## a fault in it ends the program.
  when mapsTracked:
    if mem == nil or len <= 0:
      return nil
    acquire(guardLock)
    try:
      if pageMask == 0:
        pageMask = pageSize() - 1
      when mapsGuarded:
        if not installed:
          install()
      var b = addr firstBlock
      while result == nil:
        for i in 0 ..< SlotsPerBlock:
          if not b.slots[i].used:
            result = addr b.slots[i]
            break
        if result == nil:
          var next = b.next.load(moAcquire)
          if next == nil:
            next = createShared(SlotBlock) # zeroed: every slot free
            b.next.store(next, moRelease)
          b = next
      result.used = true
      result.span = (uint(len) + pageMask) and not pageMask
      result.fd = fd
      result.writable = writable
      result.stop = retainStop(previous)
      result.state.store(vsLive, moRelaxed)
      result.busy.store(0, moRelaxed)
      when defined(parseSegGuardTestHook):
        result.waitState.store(gwIdle, moRelaxed)
      result.gen = (result.gen + 1) and pageMask
      # Last: the handler may see it now. A map's address is page aligned, so
      # the generation goes in the bits below.
      result.base.store(cast[uint](mem) or result.gen, moRelease)
    finally:
      release(guardLock)
  else:
    nil

const UnguardWaitMs* = when defined(parseSegGuardTestHook): 200 else: 2000
  ## How long `unguard` waits for a handler inside the slot.

when defined(parseSegGuardTestHook):
  proc guardWaitState*(g: MapGuard): GuardWaitState =
    ## Reads the close's progress for this registration, until the slot is reused.
    g.waitState.load()

func release(state: ViewState): MapRelease =
  case state
  of vsLive: mrUnmap
  of vsZeroed: mrFree
  of vsReplacing, vsLost: mrLeave
    # not ours to release

proc unguard*(g: MapGuard): MapRelease =
  ## Unregisters a map, before it is released (nil: nothing to do, `mrUnmap`),
  ## waits for a handler still inside its slot (a fault racing the close of
  ## the file) to leave it, and returns how the caller releases the map:
  ## `mrUnmap` as mapped; `mrFree` when a handler replaced the view with
  ## memory of its own (Windows); `mrLeave` when the range is not this
  ## map's any more (Windows), or when a handler did not leave within
  ## `UnguardWaitMs` (stopped in `fstat` on a hung share): then the map and
  ## its file stay as they are for good, and that slot is never reused. A
  ## fault in the map after this call ends the process.
  result = mrUnmap
  when mapsTracked:
    if g == nil:
      return
    g.base.store(0, moSequentiallyConsistent)
    when defined(windows):
      let deadline = getMonoTime() + initDuration(milliseconds = UnguardWaitMs)
    else:
      var waited = 0
    while g.busy.load(moSequentiallyConsistent) != 0:
      when defined(parseSegGuardTestHook):
        g.waitState.store(gwWaiting)
      when defined(windows):
        if getMonoTime() >= deadline:
          when defined(parseSegGuardTestHook):
            g.waitState.store(gwTimedOut)
          return mrLeave # the slot stays `used`
        sleep(1)
      else:
        if waited >= UnguardWaitMs * 10:
          when defined(parseSegGuardTestHook):
            g.waitState.store(gwTimedOut)
          return mrLeave # the slot stays `used`
        var ts = Timespec(tv_sec: posix.Time(0), tv_nsec: 100_000)
        discard nanosleep(ts, ts)
        inc waited
    # Read after the wait: no handler is inside the slot, none comes in now.
    result = release(g.state.load(moAcquire))
    g.dropStop()
    acquire(guardLock)
    g.used = false
    release(guardLock)

proc guardCut*(g: MapGuard): int64 {.inline, raises: [].} =
  ## The bytes still in the file as far as a fault (or `lowerGuardCut`) has shown:
  ## `high(int64)` until the file is seen cut short. The reads made before
  ## the call come first (a fence), so a read that met zero pages mapped by
  ## another thread's fault sees that thread's cut.
  if g == nil:
    return high(int64)
  fence(moAcquire)
  g.stop.cut.load(moAcquire)

proc guardShortened*(g: MapGuard): bool {.inline, raises: [].} =
  ## A size check or a read found a shorter file during this open.
  g != nil and g.stop.shortened.load(moAcquire)

proc guardReadFailed*(g: MapGuard): bool {.inline, raises: [].} =
  ## A mapped fault or failed positional read was seen during this open.
  if g == nil:
    false
  else:
    g.stop.failed.load(moAcquire)

proc viewReplaced*(g: MapGuard): bool {.inline, raises: [].} =
  ## Windows: a failed read replaced the map's view (`vsLive` no more): its
  ## range is the guard's memory, or not this map's. Never on POSIX.
  g != nil and g.state.load(moAcquire) != vsLive

proc guardStatus*(g: MapGuard): uint32 {.inline, raises: [].} =
  ## Windows: the NTSTATUS of the last failed read that replaced a view of
  ## this open (the in-page error's own status), kept in the stop that every
  ## registration of the open shares; 0 until one, and on POSIX.
  if g == nil:
    0'u32
  else:
    g.stop.status.load(moAcquire)

func statusNote*(g: MapGuard): string =
  ## The stored NTSTATUS for a message that names a failed mapped read:
  ## "" when none is stored (`guardStatus` 0), otherwise ", status 0x" and
  ## eight hex digits.
  let status = g.guardStatus
  if status == 0:
    ""
  else:
    ", status 0x" & toHex(status.BiggestInt, 8)

proc noteGuardStatus*(g: MapGuard, status: uint32) {.raises: [].} =
  ## Tests: stores `status` as the NTSTATUS of a failed read (`guardStatus`).
  ## The Windows handler stores the real status itself.
  if g != nil:
    g.stop.status.store(status, moRelease)

proc noteReadFailure*(g: MapGuard) {.inline, raises: [].} =
  ## Records an unmapped read (`pread`) that failed: the failure bit only.
  ## The cut stays: a later read of the same bytes may work.
  g.stop.failed.store(true, moRelease)

type StopCause* = enum
  ## Why editing stopped for this disk open.
  scNone = ""
  scShrink = "the file was cut short by another program"
  scReadFailed = "a read failed"

proc stopCause*(g: MapGuard): StopCause {.inline, raises: [].} =
  ## Why `g`'s reads stop at its cut: a shorter file, named first when a
  ## read also failed (`guardShortened`, then `guardReadFailed`). No system
  ## call: a size check that has not run yet is not seen.
  if g.guardShortened:
    scShrink
  elif g.guardReadFailed:
    scReadFailed
  else:
    scNone

when defined(parseSegCacheZeroHook) or defined(parseSegFlushHook):
  proc noteFailedView*(g: MapGuard) {.raises: [].} =
    ## Tests: a mapped read failed and the bytes are gone (cut 0, the failure
    ## recorded, not a shorter file), as the Windows handler records it.
    if g == nil:
      return
    g.stop.failed.store(true, moRelease)
    var cur = g.stop.cut.load(moRelaxed)
    while 0 < cur and
        not g.stop.cut.compareExchangeWeak(cur, 0, moSequentiallyConsistent, moRelaxed):
      discard

proc lowerGuardCut*(g: MapGuard, size: int64) {.raises: [].} =
  ## Lowers the cut to `size` when the file is known to hold no more.
  if g != nil:
    g.stop.shortened.store(true, moRelease)
    var cur = g.stop.cut.load(moRelaxed)
    while size < cur and
        not g.stop.cut.compareExchangeWeak(
          cur, size, moSequentiallyConsistent, moRelaxed
        )
    :
      discard

proc newTrackSlot*(previous: MapGuard = nil): MapGuard {.raises: [].} =
  ## A slot that records a cut and nothing else, for a file read without a
  ## map (`private/readcache`): on every platform, outside the registry, so
  ## no handler ever looks at it. It shares `previous`'s stop state, as
  ## `guardMap` does. Free it with `freeTrackSlot`.
  result = createShared(GuardSlot)
  result.stop = retainStop(previous)

proc freeTrackSlot*(g: MapGuard) {.raises: [].} =
  ## Frees a slot of `newTrackSlot` (nil: nothing to do).
  if g != nil:
    g.dropStop()
    freeShared(g)

proc guardedFileSize*(g: MapGuard): int64 {.raises: [].} =
  ## The file's size now (`fstat` of its descriptor, about 0.5 µs), -1 when
  ## it cannot be had, the descriptor is not a regular file (a character
  ## device reports 0; that is not a cut), the map is not tracked, and on
  ## Windows (where a mapped file cannot be cut).
  when mapsTracked and defined(posix):
    if g == nil:
      return -1
    var st: Stat
    if regularStat(g.fd, st):
      int64(st.st_size)
    else:
      -1
  else:
    -1
