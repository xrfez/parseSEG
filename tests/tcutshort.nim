## Not on Windows: it cuts a mapped file with truncate(2) and reads the map past the cut
## (SIGBUS); Windows refuses to cut a file that has a mapped view.
##
## A mapped file cut short by another program (a recorder, a copy over the
## file) while it is open must not end the program: on POSIX a read of a
## page past the new end raised SIGBUS. Each block cuts a fresh copy of a
## demo file with `truncate` and reads it the way a viewer does: samples
## (ranges, lists, the prefetcher, also while it runs), headers, keys,
## fields and bytes, the open walk, the editor, the record reader, SEG-D
## and SEG-2. Removing the cut check after reading `componentSource` let it
## return without raising `SegTruncatedError`.
## Removing its check before reading ended the child with SIGBUS in an
## unguarded build after `cutShort` had already found the cut.
## Without the guard (`private/mapguard`) every block dies with
## "Bus error"; seen failing with the guard off (`guardMap` returning nil),
## without the re-check of rows read before a cut was found
## (`cut_inside_the_last_page`), without the check after a header read
## (`a_header_call_that_meets_the_cut_raises`), without the check at the
## end of an open (`cut_while_opening`), without the editor's refusal
## (`editor`) and with the handler returning instead of chaining
## (`a_fault_outside_parseSEG_still_ends_the_process`). Seen failing with the
## `AddressSanitizer: BUS` clause of `endedBySigbus` removed: the `nim asan`
## build's foreign child then fails.
##
## Built with `-d:parseSegNoMapGuard` (`nim testNoGuard`) there is no
## handler: each read past a cut that nothing found yet must end a child
## with `SIGBUS`, as in parseSEG 0.11, except the editor's edits (its setters,
## the flush, undo, redo and close), which ask the size before they edit and
## refuse (exit 1, `IOError`). The calls made once `cutShort` found the cut
## must fail as documented without a fault. Seen failing
## with the `{.importc.}` resource constants declared inside `main` (they
## are locals, not the C constants): that build killed the child (exit
## 137) instead of SIGBUS. `gettid` from `<unistd.h>` is undeclared unless
## `_GNU_SOURCE` is set before that include (implicit declaration of
## `gettid`): the queued signal asks for the thread id with
## `syscall(SYS_gettid)`.

# test-separate: re-executes itself (getAppFilename, paramStr); it must be the main module

import std/[assertions, os, osproc, sequtils, streams, strutils, times]

import parseSEG

from parseSEG/model/traceindex import
  unsafeMemory,
  unsafeCache,
  stopCause,
  stopSeen # the map's address, an unmapped file's cache, the stop's cause
from parseSEG/private/mapguard import StopCause
from parseSEG/model/edit import writeBytes, batching
import parseSEG/private/readcache

import ./utils/testutils

when not defined(posix):
  discard
else:
  import std/[memfiles, posix]

# An `{.importc.}` var inside `main` is a local, not the C constant:
# `setrlimit` then got resource 0 and the child was killed instead of faulting.
var rlimitCore {.importc: "RLIMIT_CORE", header: "<sys/resource.h>".}: cint

proc noCoreReport() =
  # A core_pattern pipe is still invoked when RLIMIT_CORE is 0; the kernel
  # skips that hand-off only when the limit is 1 (the sentinel it sets on
  # the handler so a dump cannot recurse). At a hard limit of 0 the limit of 1
  # is refused, so the child also clears its dumpable flag (Linux only, no
  # privilege needed): a process that is not dumpable gets no handler either.
  var one = RLimit(rlim_cur: 1, rlim_max: 1)
  discard setrlimit(rlimitCore, one)
  when defined(linux):
    proc prctl(option: cint, arg: culong): cint {.importc, header: "<sys/prctl.h>".}
    const PrSetDumpable = 4
    discard prctl(PrSetDumpable, 0)

proc endedBySigbus(code: int, output: string): bool =
  # The plain build ends the child with SIGBUS: the wait status is 128 + SIGBUS,
  # or Nim's handler prints "SIGBUS". The `nim asan` build has AddressSanitizer
  # take the signal instead: it prints "AddressSanitizer: BUS" and exits 1.
  code == 128 + SIGBUS or "SIGBUS" in output or "AddressSanitizer: BUS" in output

when defined(linux):
  var sysTgSigqueueinfo {.importc: "SYS_rt_tgsigqueueinfo", header: "<sys/syscall.h>".}:
    clong
  # gettid() is declared only under _GNU_SOURCE; SYS_gettid is not.
  var sysGettid {.importc: "SYS_gettid", header: "<sys/syscall.h>".}: clong
  proc syscall(n: clong): clong {.importc, header: "<unistd.h>", varargs.}

var tmp: typeof(
  scratchDir(
    if paramCount() == 1: "parseseg_tcutshort_child" else: "parseseg_tcutshort"
  )
)

var copies: typeof(0)

proc fresh(name: string): string =
  ## A copy of demo file `name`, for one block to cut.
  inc copies
  result = tmp / ($copies & "_" & name)
  copyFile(demoDir() / name, result)

proc cut(path: string, size: int64) =
  doAssert posix.truncate(path.cstring, Off(size)) == 0, "truncate " & path

proc sampleEnd(f: SeismicFile, i: int): int64 =
  ## Where trace `i`'s samples end.
  f.traceEntry(i).sampleOffset + int64(f.index.dataBytes(i))

proc pastCut(f: SeismicFile, size: int64): seq[int] =
  ## The traces whose samples reach past a cut at `size`.
  for i in 0 ..< f.len:
    if f.sampleEnd(i) > size:
      result.add i

proc zeroRow(t: Tensor[float32], r: int): bool =
  for c in 0 ..< t.shape[1]:
    if t[r, c] != 0:
      return false
  true

proc sameRow(a: Tensor[float32], ra: int, b: Tensor[float32], rb: int): bool =
  for c in 0 ..< a.shape[1]:
    if a[ra, c] != b[rb, c]:
      return false
  true

const guarded = not defined(parseSegNoMapGuard)
  ## Built with the guard. Without it (`-d:parseSegNoMapGuard`) a read past a
  ## cut ends the program with `SIGBUS`, as in parseSEG 0.11: those reads run
  ## in children here (`without_the_guard_a_read_past_a_cut_ends_the_program`),
  ## and the calls made once `cutShort` found the cut must not fault.

proc c_sigaction(
  sig: cint, act, old: ptr Sigaction
): cint {.importc: "sigaction", header: "<signal.h>".}

proc busAction(): pointer =
  ## The `SIGBUS` handler installed now.
  var a: Sigaction
  doAssert c_sigaction(SIGBUS, nil, addr a) == 0
  cast[pointer](a.sa_handler)

when defined(linux):
  # `fstat(2)`, `stat(2)`, `fsync(2)`, `pwrite(2)` and `pread(2)` of this program,
  # interposed for `writes_that_meet_a_stop`: a size check that does not see a cut
  # (but the `SIGBUS` handler does, when asked; `stat` only when asked too), a cut
  # made inside the journal's sync, writes that fail over a range of offsets, a
  # cut after the Nth successful `pwrite`, and reads that fail over a range (armed
  # at once, or after the Nth successful `pwrite`). Off unless armed.
  {.passL: "-ldl".}
  {.
    emit: """/*INCLUDESECTION*/
  #include <dlfcn.h>
  #include <errno.h>
  #include <pthread.h>
  #include <signal.h>
  #include <sys/stat.h>
  #include <sys/types.h>
  #include <unistd.h>
  """
  .}
  {.
    emit: """
  void parsesegOnSync(void);
  static int (*parsesegRealFstat)(int, struct stat *) = 0;
  static int (*parsesegRealFsync)(int) = 0;
  static ssize_t (*parsesegRealPwrite)(int, const void *, size_t, off_t) = 0;
  static dev_t parsesegBlindDev = 0, parsesegSyncDev = 0;
  static ino_t parsesegBlindIno = 0, parsesegSyncIno = 0; /* 0: off */
  static off_t parsesegBlindSize = 0;
  static int parsesegHandlerSees = 0, parsesegBlindStat = 0;
  static int (*parsesegRealStat)(const char *, struct stat *) = 0;
  static long long parsesegFailWritesFrom = -1, parsesegFailWritesTo = 0x7fffffffffffffffll;
  static long long parsesegCutAfter = -1, parsesegCutTo = 0;
  static int parsesegCutLeft = 0;
  static long long parsesegFailReadsFrom = -1, parsesegFailReadsTo = 0;
  static long long parsesegReadFailAfter = -1, parsesegReadFailFrom = -1, parsesegReadFailTo = 0;
  static int parsesegReadFailLeft = 0;
  static ssize_t (*parsesegRealPread)(int, void *, size_t, off_t) = 0;
  int fstat(int fd, struct stat *st) {
    /* The blinded file reports its old size, except inside the SIGBUS
       handler (SIGBUS blocked) when `parsesegHandlerSees`. */
    if (!parsesegRealFstat)
      parsesegRealFstat = (int (*)(int, struct stat *)) dlsym(((void *) -1l), "fstat");
    int r = parsesegRealFstat(fd, st);
    if (r == 0 && parsesegBlindIno != 0 && st->st_ino == parsesegBlindIno &&
        st->st_dev == parsesegBlindDev) {
      int inHandler = 0;
      if (parsesegHandlerSees) {
        sigset_t s;
        inHandler = pthread_sigmask(SIG_BLOCK, 0, &s) == 0 && sigismember(&s, SIGBUS) == 1;
      }
      if (!inHandler) st->st_size = parsesegBlindSize;
    }
    return r;
  }
  int stat(const char *path, struct stat *st) {
    /* The blinded file reports its old size to a stat of its path too, when
       `parsesegBlindStat`. */
    if (!parsesegRealStat)
      parsesegRealStat = (int (*)(const char *, struct stat *)) dlsym(((void *) -1l), "stat");
    int r = parsesegRealStat(path, st);
    if (r == 0 && parsesegBlindStat && parsesegBlindIno != 0 && st->st_ino == parsesegBlindIno &&
        st->st_dev == parsesegBlindDev)
      st->st_size = parsesegBlindSize;
    return r;
  }
  int fsync(int fd) {
    /* The next sync of the armed file (the journal) first calls the test. */
    if (!parsesegRealFsync)
      parsesegRealFsync = (int (*)(int)) dlsym(((void *) -1l), "fsync");
    struct stat s;
    if (parsesegSyncIno != 0 && fstat(fd, &s) == 0 && s.st_ino == parsesegSyncIno &&
        s.st_dev == parsesegSyncDev) {
      parsesegSyncIno = 0;
      parsesegOnSync();
    }
    return parsesegRealFsync(fd);
  }
  ssize_t pwrite(int fd, const void *p, size_t n, off_t at) {
    if (!parsesegRealPwrite)
      parsesegRealPwrite = (ssize_t (*)(int, const void *, size_t, off_t)) dlsym(((void *) -1l),
        "pwrite");
    if (parsesegFailWritesFrom >= 0 && (long long) at + (long long) n > parsesegFailWritesFrom &&
        (long long) at < parsesegFailWritesTo) {
      errno = EIO;
      return -1;
    }
    ssize_t r = parsesegRealPwrite(fd, p, n, at);
    if (r > 0) {
      if (parsesegReadFailAfter >= 0 && --parsesegReadFailLeft == 0) {
        parsesegFailReadsFrom = parsesegReadFailFrom;
        parsesegFailReadsTo = parsesegReadFailTo;
        parsesegReadFailAfter = -1;
      }
      if (parsesegCutAfter >= 0 && --parsesegCutLeft == 0) {
        if (ftruncate(fd, (off_t) parsesegCutTo) != 0) errno = EIO;
        parsesegCutAfter = -1;
      }
    }
    return r;
  }
  ssize_t pread(int fd, void *p, size_t n, off_t at) {
    if (!parsesegRealPread)
      parsesegRealPread = (ssize_t (*)(int, void *, size_t, off_t)) dlsym(((void *) -1l), "pread");
    if (parsesegFailReadsFrom >= 0 && (long long) at + (long long) n > parsesegFailReadsFrom &&
        (long long) at < parsesegFailReadsTo) {
      errno = EIO;
      return -1;
    }
    return parsesegRealPread(fd, p, n, at);
  }
  static void parsesegBlind(dev_t dev, ino_t ino, off_t size, int handlerSees, int byPath) {
    parsesegBlindDev = dev; parsesegBlindSize = size; parsesegHandlerSees = handlerSees;
    parsesegBlindStat = byPath; parsesegBlindIno = ino;
  }
  static void parsesegArmSync(dev_t dev, ino_t ino) {
    parsesegSyncDev = dev; parsesegSyncIno = ino;
  }
  static void parsesegFailWrites(long long from, long long to) {
    parsesegFailWritesFrom = from; parsesegFailWritesTo = to;
  }
  static void parsesegArmCut(long long after, long long size) {
    /* After `after` successful pwrites, truncate that file (`after` < 0: off). */
    parsesegCutAfter = after; parsesegCutLeft = (int) after; parsesegCutTo = size;
  }
  static void parsesegArmReadFail(long long after, long long from, long long to) {
    /* After `after` successful pwrites, preads of `from ..< to` fail. */
    parsesegReadFailAfter = after; parsesegReadFailLeft = (int) after;
    parsesegReadFailFrom = from; parsesegReadFailTo = to; parsesegFailReadsFrom = -1;
  }
  static void parsesegFailReads(long long from, long long to) {
    parsesegFailReadsFrom = from; parsesegFailReadsTo = to;
  }
  """
  .}
  proc blindC(
    dev: Dev, ino: Ino, size: Off, handlerSees, byPath: cint
  ) {.importc: "parsesegBlind", nodecl.}

  proc armSyncC(dev: Dev, ino: Ino) {.importc: "parsesegArmSync", nodecl.}
  proc failWritesC(a, b: int64) {.importc: "parsesegFailWrites", nodecl.}
  proc armCutC(after, size: int64) {.importc: "parsesegArmCut", nodecl.}
  proc armReadFailC(after, a, b: int64) {.importc: "parsesegArmReadFail", nodecl.}
  proc failReadsC(a, b: int64) {.importc: "parsesegFailReads", nodecl.}

  proc failWritesFrom(at: int64) =
    ## From now on a `pwrite` that reaches byte `at` or later fails (-1: none).
    failWritesC(at, high(int64))

  proc failWritesIn(a, b: int64) =
    ## From now on a `pwrite` of bytes in `a ..< b` fails.
    failWritesC(a, b)

  proc resetIoHooks() =
    ## Clears the write, cut-after-write and read-fail hooks.
    failWritesFrom(-1)
    armCutC(-1, 0)
    armReadFailC(-1, -1, 0)
    failReadsC(-1, 0)

  var cutAtSync {.threadvar.}: tuple[path: string, size: int64, cache: ptr ReadCache]
    ## What the armed journal sync does: cut `path` to `size`, and drop what
    ## `cache` holds (so the next write's hold reads the file: cold). A
    ## threadvar, as an `onChange` hook that arms it must be gcsafe; the sync
    ## runs on the thread that armed it.

  proc onSync() {.exportc: "parsesegOnSync", cdecl.} =
    cut(cutAtSync.path, cutAtSync.size)
    if cutAtSync.cache != nil:
      cutAtSync.cache.dropUnpinned()

  proc blindSize(path: string, handlerSees: bool, byPath = false) =
    ## From now on a size check of `path` reports its size now; with
    ## `handlerSees`, the `SIGBUS` handler's still gets the real one; with
    ## `byPath`, a `stat` of its path gets the size now too.
    var st: Stat
    doAssert stat(path.cstring, st) == 0
    blindC(st.st_dev, st.st_ino, st.st_size, cint(ord(handlerSees)), cint(ord(byPath)))

  proc unblind() =
    blindC(Dev(0), Ino(0), Off(0), 0, 0)

  proc armSync(journal, path: string, size: int64, cache: ptr ReadCache) =
    ## The next sync of `journal` first cuts `path` to `size`.
    var st: Stat
    doAssert stat(journal.cstring, st) == 0
    cutAtSync = (path, size, cache)
    armSyncC(st.st_dev, st.st_ino)

  proc manyTraces(path: string, traces: int, fixedLength = false) =
    ## A SEG-Y file of `traces` short traces (10 float samples each);
    ## `fixedLength`: its binary header says so (the interval is the binary's).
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
      samplesPerTrace: 10,
      sampleInterval: 1000,
      measurementSystem: 1,
      fixedLengthTraces: int16(ord(fixedLength)),
    )
    let sink = openDiskSink(path)
    var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
    for i in 0 ..< traces:
      var t = SegyTrace(numSamples: 10, sampleInterval: 1000, samples: newSeq[byte](40))
      t.header = SegyTraceHeader(
        fieldRecord: 10,
        traceNumberInField: int32(i + 1),
        numSamples: 10,
        sampleInterval: 1000,
      )
      w.writeTrace(t)
    w.close()
    sink.close()

  proc writesThatMeetAStop() =
    ## The journal sync is the commit point (D70). A batch's writes run after
    ## it: the file is cut inside that sync, the size checks are blind to it,
    ## and the map write past the cut faults (mapped: as a failed page, or as
    ## a shrink only the fault handler sees) or the write's hold reads past
    ## the end (unmapped, the bytes not held: a cold hold). Either way the
    ## journal keeps the batch, the faulting write and those not tried are
    ## counted unwritten (`edits` counts them all), one line says "K of N
    ## edits did not reach the file: <cause> (the journal has them)", the
    ## door returns false, nothing is refreshed, nothing is written after
    ## the stop (the file is not grown back), later edits are refused,
    ## "discarded" is never said, and close raises with the same words. In
    ## each door (endBatch, close, release, setFileField's flush, a rollback
    ## with a batch pending, the automatic flush at 4096, writeGeometry, an
    ## unbatched edit), with the faulting write first or after one that
    ## lands. Seen failing on the editor before one settlement: endBatch
    ## true with a "cut short ... while a batch was written" line, keys
    ## refreshed from the zero page, a cold unmapped hold growing the file
    ## back with `pwrite`, and close saying "while editing".
    const traces = 5000
    const low = 4095 # traces 0 ..< low lie below the cut
    const blockSize = 65536 # the read cache's block: the cut lies on one
    let model = tmp / "stopwrites.sgy"
    manyTraces(model, traces)
    let original = readFile(model)
    let traceBytes = (original.len - TextHeaderSize - BinaryHeaderSize) div traces
    let lowEnd = TextHeaderSize + BinaryHeaderSize + low * traceBytes
    let cutSize = (lowEnd + blockSize - 1) div blockSize * blockSize
    let high = traces - 1
    doAssert TextHeaderSize + BinaryHeaderSize + high * traceBytes >= cutSize
    let shrink = $scShrink
    let failed = $scReadFailed
    var cell = 0
    for (access, cause) in [
      (faMapped, failed), (faMapped, shrink), (faUnmapped, shrink)
    ]:
      for door in [
        "endBatch", "close", "release", "setFileField", "rollback", "autoflush",
        "geometry", "unbatched",
      ]:
        for later in [false, true]:
          if not (later and door == "unbatched"):
            inc cell
            let what =
              $access & ", " & cause & ", " & door &
              (if later: ", later" else: ", first")
            let p = tmp / ("stopwrites_" & $cell & ".sgy")
            copyFile(model, p)
            var f = openSeismic(p, keys = true, opts = OpenOptions(access: access))
            var ix = f.index
            var ed = openEditor(move f)
            let journal = ed.journalPath
            let revision = ed.file.keysRevision
            let lows =
              if door == "autoflush":
                toSeq(0 ..< low)
              elif later:
                @[0]
              else:
                @[]
            let order =
              if later:
                lows & @[high]
              else:
                @[high] & lows
            var n = order.len
            case door
            of "geometry":
              for t in order:
                ix.keys[t].rcvX = float64(1_000_000 + t)
                ix.keys[t].rcvY = 2_000_000
            of "unbatched":
              discard
            else:
              ed.beginBatch()
              let made =
                if door == "autoflush":
                  order[0 ..^ 2]
                else:
                  order
              for t in made:
                doAssert ed.setTraceField(t, "trace.sourceX", 424242 + t), what
              if door == "setFileField":
                inc n
            let k = n - (if later: lows.len else: 0) # edits that did not reach the file
            if access == faUnmapped:
              # No read-ahead past a write's hold: a stream of writes reads
              # ahead (up to 16 MiB) and finds the cut before the write
              # past it, which is right but leaves `k` to the window.
              ed.file.unsafeCache.setBudget(1)
            blindSize(p, handlerSees = cause == shrink)
            armSync(journal, p, cutSize, ed.file.unsafeCache)
            var closeMsg = ""
            case door
            of "endBatch":
              doAssert not ed.endBatch(), what
            of "close", "release":
              try:
                if door == "close":
                  ed.close()
                else:
                  discard release(move ed)
                doAssert false, what & ": no IOError"
              except IOError as e:
                closeMsg = e.msg
            of "setFileField":
              doAssert not ed.setFileField("binary.jobId", 77), what
            of "rollback":
              doAssert ed.rollbackJournal().isFatal, what
            of "autoflush":
              doAssert not ed.setTraceField(
                order[^1], "trace.sourceX", 424242 + order[^1]
              ), what
            of "geometry":
              # Only the trace below the cut is counted, with its own fields.
              let c = ed.writeGeometry(ix)
              let landed = if later: 1 else: 0
              doAssert c.traces == landed and c.receiverXy == landed and c.sourceXy == 0,
                what & ": " & $c
            of "unbatched":
              doAssert not ed.setTraceField(high, "trace.sourceX", 4242), what
            else:
              doAssert false
            unblind()
            doAssert cutAtSync.path.len > 0 and getFileSize(p) == cutSize,
              what & ": never cut, or grown back after the stop: " & $getFileSize(p)
            cutAtSync = ("", 0'i64, nil)
            let now = readFile(p)
            if later:
              doAssert now != original[0 ..< cutSize], what & ": nothing landed"
            else:
              doAssert now == original[0 ..< cutSize], what & ": written after the stop"
            var jlog: DiagLog
            doAssert readJournal(journal, jlog).len == n and jlog.len == 0, what
            let words = $k & " of " & $n & " edits did not reach the file: " & cause
            if door != "release":
              doAssert ed.edits == n, what & ": edits " & $ed.edits
              if door notin ["close"]:
                doAssert ed.file.keysRevision == revision,
                  what & ": refreshed after the stop"
                # The batch left open ends with no second line: the stop is said.
                if ed.batching:
                  doAssert not ed.endBatch(), what
                # writeGeometry adds its own: the traces it did not write.
                if door == "geometry":
                  doAssert ed.log.len == 2 and
                    ed.log.has("1 traces' geometry was not written", sevFatal),
                    what & ": " & $ed.log
                else:
                  doAssert ed.log.len == 1, what & ": " & $ed.log
                doAssert not ed.setTraceField(1, "trace.sourceX", 5),
                  what & ": edit after the stop"
              var lines = 0
              for d in ed.log:
                doAssert "discarded" notin d.msg, what & ": " & $ed.log
                if "did not reach the file" in d.msg:
                  inc lines
                  doAssert words & " (the journal has them)" in d.msg and
                    d.code == (if cause == shrink: dcTruncated else: dcIo),
                    what & ": " & $ed.log
              doAssert lines == 1, what & ": " & $ed.log
              if door != "close":
                try:
                  ed.close()
                  doAssert false, what & ": close ignored the stop"
                except IOError as e:
                  closeMsg = e.msg
            doAssert words in closeMsg and journal in closeMsg and
              "discarded" notin closeMsg, what & ": " & closeMsg

  proc aStopAtTheSyncDropsTheEditWhole() =
    ## A cut that the size check right after the journal sync sees (before
    ## the first write) drops the edit whole, batched or not: its entry is
    ## cut back out of the journal, `edits` does not count it, nothing is
    ## written (the file is not grown back), and one line says it, naming
    ## the pending edits discarded only when there were any. Seen failing
    ## without that check in the flush and in an unbatched edit (the edit
    ## written into the zero page, the journal 55 bytes longer) and without
    ## the cut-back (the journal kept the entry).
    for access in [faMapped, faUnmapped]:
      for batched in [true, false]:
        let what = $access & (if batched: ", batched" else: ", unbatched")
        let p = fresh("survey.sgy")
        let original = readFile(p)
        var ed = openEditor(p, access = access)
        let journal = readFile(ed.journalPath)
        let size = ed.file.traceEntry(1).offset # trace 0 lies below the cut
        if batched:
          ed.beginBatch()
          doAssert ed.setTraceField(0, "trace.sourceX", 5), what
        armSync(ed.journalPath, p, size, nil)
        if batched:
          doAssert not ed.endBatch(), what
        else:
          doAssert not ed.setTraceField(0, "trace.sourceX", 5), what
        doAssert cutAtSync.path.len > 0 and getFileSize(p) == size,
          what & ": never synced"
        cutAtSync = ("", 0'i64, nil)
        doAssert ed.edits == 0, what & ": " & $ed.edits
        doAssert readFile(ed.journalPath) == journal,
          what & ": the journal kept the edit"
        doAssert readFile(p) == original[0 ..< size], what
        doAssert ed.log.len == 1 and ed.log[0].code == dcTruncated and
          ("Pending edits were discarded (1)" in ed.log[0].msg) == batched,
          what & ": " & $ed.log
        doAssertRaises(IOError):
          ed.close()

  proc aReadThatMeetsTheStopIsNoEdit(pageSize: int64) =
    ## A batched edit whose read of the header (or the bytes) meets a cut no
    ## size check saw (a failed page) journals nothing from its zeros: it is
    ## refused, and the batch is dropped whole. Seen failing without the
    ## check after that read in `editBlock` and in `writeBytes` (the edit
    ## accepted, two entries journaled at `endBatch`).
    for raw in [false, true]:
      let p = fresh("survey.sgy")
      var ed = openEditor(p, access = faMapped)
      let journal = readFile(ed.journalPath)
      let last = ed.file.len - 1
      let entry = ed.file.traceEntry(last)
      let bytes = ed.file.copyBytes(entry.offset, int(entry.headerBytes))
      ed.beginBatch()
      doAssert ed.setTraceField(0, "trace.sourceX", 5)
      blindSize(p, handlerSees = false)
      cut(p, pageSize * 4)
      let ok =
        if raw:
          ed.writeBytes(
            entry.offset, bytes, "raw trace", Location(file: p, trace: last)
          )
        else:
          ed.setTraceField(last, "trace.sourceX", 123456789)
      doAssert not ok and ed.file.readFailed, $raw & ": an edit made from a zero page"
      doAssert not ed.endBatch()
      unblind()
      doAssert ed.edits == 0 and readFile(ed.journalPath) == journal, $raw
      doAssert ed.log.len == 1 and ed.log[0].code == dcIo and
        "a read failed. Pending edits were discarded (1)" in ed.log[0].msg,
        $raw & ": " & $ed.log
      doAssertRaises(IOError):
        ed.close()

  proc aKeyRefreshThatMeetsTheStop() =
    ## A keyed binary edit lands, then its refresh of every trace's keys
    ## meets a cut no size check saw: the keys read past it (zeros) are not
    ## stored, the interval is not recomputed, and the editor says the stop
    ## once. Seen failing without the check before the store in
    ## `refreshKeys` (the last trace's record key 0), without the one in
    ## `refreshSegyInterval` (4000 µs) and without the editor's line.
    for handlerSees in [false, true]:
      let p = tmp / ("keyrefresh_" & $handlerSees & ".sgy")
      manyTraces(p, 300, fixedLength = true)
      var f = openSeismic(p, keys = true, opts = OpenOptions(access: faMapped))
      var ed = openEditor(move f)
      let last = ed.file.len - 1
      let record = ed.file.index.keys[last].record
      let interval = ed.file.index.segyIntervalUs
      blindSize(p, handlerSees)
      cut(p, 65536) # past the binary header, before the last trace
      doAssert ed.setFileField("binary.sampleInterval", 4000), $ed.log
      unblind()
      let cause =
        if handlerSees:
          $scShrink
        else:
          $scReadFailed
      doAssert ed.file.index.keys[last].record == record,
        "keys stored from the zero page"
      doAssert ed.file.index.segyIntervalUs == interval,
        "interval stored after the stop"
      doAssert ed.log.len == 1 and "were not refreshed" in ed.log[0].msg and
        cause in ed.log[0].msg, $ed.log
      doAssertRaises(IOError):
        ed.close()

  proc aSummaryRefreshThatMeetsTheStop() =
    ## With no stored keys, summary refresh reads the trace headers. Without
    ## the exception handler in `refreshSegyInterval`, the read raises at the editor.
    let p = tmp / "summaryrefresh.sgy"
    manyTraces(p, 300)
    var f = openSeismic(p, opts = OpenOptions(access: faMapped))
    var ed = openEditor(move f)
    let interval = ed.file.index.segyIntervalUs
    blindSize(p, handlerSees = false)
    cut(p, 65536)
    doAssert ed.setFileField("binary.sampleInterval", 4000), $ed.log
    unblind()
    doAssert ed.file.index.segyIntervalUs == interval, "interval stored after the stop"
    doAssert ed.log.len == 1 and "were not refreshed" in ed.log[0].msg,
      "summary readback did not report the stop: " & $ed.log
    doAssertRaises(IOError):
      ed.close()

  proc aReplayThatMeetsTheStop() =
    ## A rollback whose last read meets a cut no size check saw ends there:
    ## the zeros are not taken for the file's bytes (no conflict, nothing
    ## written), the result names the stop, and nothing is read back (keys,
    ## headers). Seen failing without the replay read's check (a conflict
    ## logged over the zeros) and without the check after the replay (no
    ## line naming the stop).
    let p = fresh("survey.sgy")
    var f = openSeismic(p, keys = true, opts = OpenOptions(access: faMapped))
    var ed = openEditor(move f)
    let last = ed.file.len - 1
    doAssert ed.setTraceField(0, "trace.sourceX", 5)
    doAssert ed.setTraceField(last, "trace.sourceX", 6)
    let revision = ed.file.keysRevision
    blindSize(p, handlerSees = false)
    cut(p, ed.file.traceEntry(1).offset)
    let r = ed.rollbackJournal()
    unblind()
    doAssert r.isFatal and "a read failed during the replay" in $r, $r
    doAssert "neither the original" notin $r, $r
    doAssert ed.file.keysRevision == revision, "refreshed after the stop"
    doAssertRaises(IOError):
      ed.close()

  proc aReloadAfterUndoMeetsTheStop(pageSize: int64) =
    ## Multi-record SEG-D: undo or redo of an edit below a cut the size check
    ## misses re-reads a later record from the zero page and stores it
    ## (formatCode 0, was 8058; its source point 0) while record 0 is
    ## restored, and the log is empty. Seen failing without the `stopSeen`
    ## recheck before each store in `reloadHeaders`, and without the report
    ## after that reload.
    let one = readFile(demoDir() / "record.sgd")
    for undo in [true, false]:
      let p = tmp / ("reload_" & $undo & ".sgd")
      writeFile(p, one & one & one)
      var ed = openEditor(openSeismic(p, keys = true))
      let hour = ed.file.index.segdRecords[0].gh1.hour
      let later = ed.file.index.segdRecords[1]
      doAssert later.gh1.formatCode == 8058
      doAssert later.sourceHeaders[0].sourcePointNumber != 0
      doAssert ed.setRecordField(0, "gh1.hour", (hour + 1) mod 24)
      if not undo:
        let undone = ed.rollbackJournal()
        doAssert not undone.isFatal, $undone
      let rec1 = ed.file.index.segdRecords[1].offset
      let cutAt = rec1 and not (pageSize - 1) # the page record 1's GH#1 is on
      doAssert ed.file.index.segdRecords[0].offset + 32 <= cutAt and rec1 >= cutAt
      blindSize(p, handlerSees = false)
      cut(p, cutAt)
      let r =
        if undo:
          ed.rollbackJournal()
        else:
          ed.applyJournal()
      unblind()
      let want =
        if undo:
          hour
        else:
          (hour + 1) mod 24
      doAssert ed.file.index.segdRecords[0].gh1.hour == want, $undo
      doAssert ed.file.index.segdRecords[1].gh1.formatCode == 8058,
        $undo & ": zero page"
      doAssert ed.file.index.segdRecords[1].sourceHeaders[0].sourcePointNumber ==
        later.sourceHeaders[0].sourcePointNumber,
        $undo & ": source header from the zero page"
      doAssert r.isFatal and "a read failed" in $r, $undo & ": " & $r
      doAssertRaises(IOError):
        ed.close()

  proc aRefreshThatMeetsTheStop(pageSize: int64) =
    ## A record edit whose write stays on a valid page, then whose read-back
    ## of the whole GH#1 crosses onto a page entirely past a cut the size
    ## check missed: the decoded tail is zeros (manufacturerCode 0, was 20)
    ## and is stored. Seen failing without the `stopSeen` recheck before that
    ## store in `refreshRecords`.
    let one = readFile(demoDir() / "record.sgd")
    let recSize = int64(one.len)
    var copies = 0
    var startMod = 0'i64
    for i in 1 ..< int(pageSize):
      let s = (int64(i) * recSize) mod pageSize
      if s >= pageSize - 16 and s + 13 < pageSize and s + 31 >= pageSize:
        copies = i + 1
        startMod = s
        break
    doAssert copies > 0, "no GH#1 straddles a page with the hour before it"
    var data = newStringOfCap(copies * one.len)
    for i in 0 ..< copies:
      data.add one
    let p = tmp / "refresh_straddle.sgd"
    writeFile(p, data)
    var ed = openEditor(openSeismic(p, keys = true))
    let k = copies - 1
    let rec = ed.file.index.segdRecords[k]
    doAssert rec.offset mod pageSize == startMod, $rec.offset
    doAssert rec.gh1.manufacturerCode == 20
    let boundary = rec.offset - startMod + pageSize
    doAssert rec.offset + 13 < boundary and rec.offset + 16 >= boundary
    let hour = rec.gh1.hour
    blindSize(p, handlerSees = false)
    armSync(ed.journalPath, p, boundary, nil)
    doAssert ed.setRecordField(k, "gh1.hour", (hour + 1) mod 24), $ed.log
    unblind()
    cutAtSync = ("", 0'i64, nil)
    doAssert ed.file.readFailed, "the read-back did not fault"
    doAssert ed.file.index.segdRecords[k].gh1.manufacturerCode == 20, "zero page"
    doAssertRaises(IOError):
      ed.close()

  proc closeStopped(ed: var HeaderEditor) =
    try:
      ed.close()
    except IOError:
      discard # the stop: close says so too

  proc aFailedReadBackIsTheStop() =
    ## Unmapped, a read that fails after a write landed (the header re-read
    ## after a replay, the read-back of a record or binary header edit) is
    ## the stop (D72, Q18): said as one, with "open the file again", never
    ## as a warning to try again. The cache keeps nothing past the edit, so
    ## the read reaches the file. Seen failing with the warning: the replay
    ## said "...; try again; the index's copies of the headers are as
    ## before" as an error, the read-backs only the read's own words.
    let model = tmp / "rereadfail.sgy"
    manyTraces(model, 500) # the last trace is past the cache block of byte 0
    block replay:
      let p = tmp / "rereadfail_replay.sgy"
      copyFile(model, p)
      var ed = openEditor(p, access = faUnmapped)
      doAssert ed.setTraceField(ed.file.len - 1, "trace.sourceX", 4242), $ed.log
      ed.file.unsafeCache.dropUnpinned()
      failReadsC(0, TextHeaderSize + BinaryHeaderSize)
      let r = ed.rollbackJournal()
      resetIoHooks()
      doAssert r.isFatal and "a read failed while re-reading the headers" in $r and
        "open the file again" in $r and "try again" notin $r, $r
      doAssert not ed.setTraceField(0, "trace.sourceX", 1), "editing went on"
      ed.closeStopped()
    block binary_read_back:
      let p = tmp / "rereadfail_binary.sgy"
      copyFile(model, p)
      var ed = openEditor(p, access = faUnmapped)
      ed.file.unsafeCache.setBudget(0)
      armReadFailC(1, TextHeaderSize, TextHeaderSize + BinaryHeaderSize)
      discard ed.setFileField("binary.jobId", 7)
      resetIoHooks()
      doAssert ed.log.has("open the file again", sevError) and
        not ed.log.has("try again", sevWarning), $ed.log
      ed.closeStopped()
    block record_read_back:
      let p = tmp / "rereadfail.sgd"
      copyFile(demoDir() / "record.sgd", p)
      var ed = openEditor(p, access = faUnmapped)
      ed.file.unsafeCache.setBudget(0)
      let rec = ed.file.index.segdRecords[0]
      armReadFailC(1, rec.offset, rec.offset + SegdBlockSize)
      discard ed.setRecordField(0, "gh1.hour", (rec.gh1.hour + 1) mod 24)
      resetIoHooks()
      doAssert ed.log.has("open the file again", sevError) and
        not ed.log.has("try again", sevWarning), $ed.log
      ed.closeStopped()

  proc readBacksPastACutStoreNothing() =
    ## Unmapped, a read-back of an edited header that meets a cut made right
    ## after the write (the size checks blind to it) stores none of the
    ## zeros past it: the binary header's format code, a source header's
    ## source point. Seen failing without the `stopSeen` checks before those
    ## stores in `setFileField` and `refreshRecords`: format code 0, source
    ## point 0.
    block binary:
      let p = tmp / "readbackcut.sgy"
      manyTraces(p, 4)
      var ed = openEditor(p, access = faUnmapped)
      ed.file.unsafeCache.setBudget(0)
      let format = ed.file.index.segy.binary.formatCode
      blindSize(p, handlerSees = false)
      armCutC(1, TextHeaderSize + 10) # the job id lands, the format code goes
      discard ed.setFileField("binary.jobId", 7)
      unblind()
      resetIoHooks()
      doAssert ed.file.stopSeen, "the read-back did not meet the cut"
      doAssert ed.file.index.segy.binary.formatCode == format, "zeros stored"
      ed.closeStopped()
    block source_header:
      let p = tmp / "readbackcut.sgd"
      copyFile(demoDir() / "record.sgd", p)
      var ed = openEditor(p, access = faUnmapped)
      ed.file.unsafeCache.setBudget(0)
      let src = ed.file.index.segdRecords[0].sourceHeaders[0]
      doAssert src.sourcePointNumber != 0
      let gh3 = ed.file.index.segdRecords[0].offset + 2 * SegdBlockSize
      blindSize(p, handlerSees = false)
      armCutC(1, gh3 + 8) # the source line lands, the source point goes
      discard ed.setRecordField(0, "gh3.sourceLineNumber", src.sourceLineNumber + 1)
      unblind()
      resetIoHooks()
      doAssert ed.file.stopSeen, "the read-back did not meet the cut"
      doAssert ed.file.index.segdRecords[0].sourceHeaders[0].sourcePointNumber ==
        src.sourcePointNumber, "zeros stored"
      ed.closeStopped()

  proc aReloadThatMeetsTheStopInASourceHeader(pageSize: int64) =
    ## Multi-record SEG-D, mapped: undo of an edit below a cut the size check
    ## misses re-reads a record whose GH#1 ends before the cut and whose
    ## first source header lies past it (zeros). Seen failing without the
    ## `stopSeen` check before the source header's store in `reloadHeaders`:
    ## source point 0.
    let one = readFile(demoDir() / "record.sgd")
    let recSize = int64(one.len)
    var copies = 0
    for i in 1 ..< int(pageSize):
      let s = (int64(i) * recSize) mod pageSize
      if s + SegdBlockSize <= pageSize and s + 2 * SegdBlockSize >= pageSize:
        copies = i + 1
        break
    doAssert copies > 0, "no record has its GH#1 and its source header on two pages"
    var data = newStringOfCap(copies * one.len)
    for i in 0 ..< copies:
      data.add one
    let p = tmp / "reload_source.sgd"
    writeFile(p, data)
    var ed =
      openEditor(openSeismic(p, keys = true, opts = OpenOptions(access: faMapped)))
    let k = copies - 1
    let rec = ed.file.index.segdRecords[k]
    let cutAt = (rec.offset + 2 * SegdBlockSize) and not (pageSize - 1)
    doAssert rec.offset + SegdBlockSize <= cutAt, "GH#1 is past the cut"
    let point = rec.sourceHeaders[0].sourcePointNumber
    doAssert point != 0
    let hour = ed.file.index.segdRecords[0].gh1.hour
    doAssert ed.setRecordField(0, "gh1.hour", (hour + 1) mod 24), $ed.log
    blindSize(p, handlerSees = false)
    cut(p, cutAt)
    let r = ed.rollbackJournal()
    unblind()
    doAssert r.isFatal, $r
    doAssert ed.file.index.segdRecords[k].sourceHeaders[0].sourcePointNumber == point,
      "source header from the zero page"
    doAssertRaises(IOError):
      ed.close()

  proc aPlainWriteErrorMissesOnlyItsSpan() =
    ## Unmapped, a `pwrite` that fails with the file whole is no stop: only
    ## its span misses (counted unwritten, the journal keeps it), the later
    ## writes land, endBatch stays true, editing goes on, and close raises
    ## with the same words.
    let p = fresh("survey.sgy")
    let original = readFile(p)
    var ed = openEditor(p, access = faUnmapped)
    let last = ed.file.len - 1
    ed.beginBatch()
    doAssert ed.setTraceField(last, "trace.sourceX", 4242)
    doAssert ed.setTraceField(0, "trace.sourceX", 424242)
    failWritesFrom(ed.file.traceEntry(last).offset)
    doAssert ed.endBatch(), $ed.log
    failWritesFrom(-1)
    doAssert readFile(p) != original, "the write after the failed one was not tried"
    doAssert ed.edits == 2 and ed.log.len == 1 and
      "1 of 2 edits did not reach the file: " in ed.log[0].msg, $ed.log
    doAssert ed.setTraceField(1, "trace.sourceX", 7), "a write error stopped editing"
    try:
      ed.close()
      doAssert false, "close ignored the write error"
    except IOError as e:
      doAssert "1 of 3 edits did not reach the file: " in e.msg, e.msg

  proc geometryCountsOnlyLandedTraces() =
    ## `writeGeometry` counts the traces whose span reached the file, each
    ## with its own fields; a `pwrite` that fails with the file whole is no
    ## stop. Three traces change one kind of value each (receiver X/Y,
    ## source X/Y, receiver elevation); the write of the only one changed, or
    ## of the middle one, fails. Alone and inside the caller's batch, whose
    ## pending edit is written first and whose batch goes on. Seen failing
    ## with the counts taken from `edits` (which counts unwritten edits too):
    ## the failed sole trace counted 1 trace, the middle one 3 traces with
    ## source X/Y 1.
    let model = tmp / "geomland.sgy"
    manyTraces(model, 4)
    let original = readFile(model)
    for nested in [false, true]:
      for sole in [true, false]:
        let what = (if nested: "nested, " else: "") & (if sole: "sole" else: "middle")
        let p = tmp / "geomland_now.sgy"
        copyFile(model, p)
        var f = openSeismic(p, keys = true, opts = OpenOptions(access: faUnmapped))
        var ix = f.index
        var ed = openEditor(move f)
        ix.keys[1].srcX = 3_000_000
        ix.keys[1].srcY = 4_000_000
        if not sole:
          ix.keys[0].rcvX = 1_000_000
          ix.keys[0].rcvY = 2_000_000
          ix.keys[2].rcvZ = 55
        if nested:
          ed.beginBatch()
          doAssert ed.setTraceField(3, "trace.fieldRecord", 77), what
        let failed = ed.file.traceEntry(1)
        failWritesIn(failed.offset, failed.offset + int64(failed.headerBytes))
        let c = ed.writeGeometry(ix)
        failWritesFrom(-1)
        doAssert c.sourceXy == 0 and c.sourceZ == 0, what & ": " & $c
        if sole:
          doAssert c.traces == 0 and c.receiverXy == 0 and c.receiverZ == 0,
            what & ": " & $c
        else:
          doAssert c.traces == 2 and c.receiverXy == 1 and c.receiverZ == 1,
            what & ": " & $c
        doAssert ed.log.has("1 traces' geometry was not written", sevFatal),
          what & ": " & $ed.log
        doAssert ed.batching == nested, what
        if nested:
          doAssert ed.endBatch(), what & ": " & $ed.log
        doAssertRaises(IOError):
          ed.close()
        var o = openSeismic(p, keys = true)
        doAssert o.traceKeys(1).srcX != 3_000_000, what & ": the failed write landed"
        if nested:
          doAssert o.traceField(3, "trace.fieldRecord").intVal == 77,
            what & ": caller edit"
        if not sole:
          doAssert o.traceKeys(0).rcvX == 1_000_000 and o.traceKeys(2).rcvZ == 55, what
        else:
          doAssert nested or readFile(p) == original, what
        o.close()

  proc geometryAfterAStopReadsTheSpansBack() =
    ## Unmapped, once a stop is recorded, `writeGeometry` reads the spans tried
    ## before it back instead of crediting the first landed ones in order. Three
    ## traces change one kind of value each (receiver X/Y, source X/Y, elevation).
    ## The first `pwrite` fails with the file whole (no stop), the second lands,
    ## and the file is cut after that write so the third hold finds it shorter.
    ## The cache keeps nothing, so that hold reads the file. Seen failing on
    ## 8f01c6f: receiver X/Y 1 and source X/Y 0, the file holding the source write.
    let model = tmp / "geomstop.sgy"
    manyTraces(model, 3)
    let p = tmp / "geomstop_now.sgy"
    copyFile(model, p)
    var f = openSeismic(p, keys = true, opts = OpenOptions(access: faUnmapped))
    var ix = f.index
    var ed = openEditor(move f)
    ed.file.unsafeCache.setBudget(0)
    ix.keys[0].rcvX = 1_000_000
    ix.keys[0].rcvY = 2_000_000
    ix.keys[1].srcX = 3_000_000
    ix.keys[1].srcY = 4_000_000
    ix.keys[2].rcvZ = 55
    let missed = ed.file.traceEntry(0)
    let cutAt = ed.file.traceEntry(2).offset
    failWritesIn(missed.offset, missed.offset + int64(missed.headerBytes))
    armCutC(1, cutAt) # after the one pwrite that lands
    var c: GeometryChanges
    try:
      c = ed.writeGeometry(ix)
    finally:
      resetIoHooks()
    doAssert c.sourceXy == 1 and c.receiverXy == 0 and c.receiverZ == 0 and c.traces == 1,
      $c
    doAssert ed.log.has("2 traces' geometry was not written", sevFatal), $ed.log
    doAssertRaises(IOError):
      ed.close()
    doAssert getFileSize(p) == cutAt, "the file was grown back past the stop"
    var o = openSeismic(p, keys = true)
    doAssert o.len == 2, "the cut trace is still in the file"
    doAssert o.traceKeys(0).rcvX != 1_000_000, "the failed write was counted as landed"
    doAssert o.traceKeys(1).srcX == 3_000_000, "the write that landed was not counted"
    o.close()

  proc aFailedReadBackStopsTheCount() =
    ## Unmapped, a read-back that fails stops the count: a later span that did
    ## land is not credited. Three changed traces sit in different cache blocks
    ## (so a failed read of the first is not a read of the second). The first two
    ## `pwrite`s land; after the first, a `pread` of the first span fails; after
    ## the second the file is cut, so the third hold finds it shorter. The cache
    ## keeps nothing, so the settlement reads the file. Seen failing if that read
    ## goes on after it fails: source X/Y 1. The fatal line says that the two
    ## landed spans are not confirmed: seen failing with "not written" alone.
    const span = 65536'i64 # at or above the cache's block, stress build included
    let model = tmp / "geomread.sgy"
    manyTraces(model, 500)
    let p = tmp / "geomread_now.sgy"
    copyFile(model, p)
    var f = openSeismic(p, keys = true, opts = OpenOptions(access: faUnmapped))
    var ix = f.index
    proc traceFrom(at: int64): int =
      for t in 0 ..< f.len:
        if f.traceEntry(t).offset >= at:
          return t
      -1

    let t0 = 0
    let t1 = traceFrom(span)
    let t2 = traceFrom(2 * span)
    doAssert t1 > t0 and t2 > t1, "the changed traces share a cache block"
    var ed = openEditor(move f)
    ed.file.unsafeCache.setBudget(0)
    ix.keys[t0].rcvX = 1_000_000
    ix.keys[t0].rcvY = 2_000_000
    ix.keys[t1].srcX = 3_000_000
    ix.keys[t1].srcY = 4_000_000
    ix.keys[t2].rcvZ = 55
    let first = ed.file.traceEntry(t0)
    let cutAt = ed.file.traceEntry(t2).offset
    armReadFailC(1, first.offset, first.offset + int64(first.headerBytes))
    armCutC(2, cutAt)
    var c: GeometryChanges
    try:
      c = ed.writeGeometry(ix)
    finally:
      resetIoHooks()
    doAssert c.traces == 0 and c.receiverXy == 0 and c.sourceXy == 0 and c.receiverZ == 0,
      $c
    doAssert ed.log.has("3 traces' geometry was not written", sevFatal), $ed.log
    doAssert ed.log.has(
      "3 traces' geometry was not written or not confirmed (2 may be " &
        "in the file: reading them back failed)",
      sevFatal,
    ), $ed.log
    doAssertRaises(IOError):
      ed.close()
    doAssert getFileSize(p) == cutAt, "the file was grown back past the stop"
    var o = openSeismic(p, keys = true)
    doAssert o.traceKeys(t1).srcX == 3_000_000, "the later write did not land"
    doAssert o.traceKeys(t0).rcvX == 1_000_000, "the first write did not land"
    o.close()

  proc anAutoFlushStopStillReportsTheTraces() =
    ## 4096 changed traces fill the batch, so the last write flushes it. The
    ## file is cut inside that flush's journal sync, and the size check sees
    ## the cut (not blinded): the batch is dropped, then the pass's last
    ## check raises `SegTruncatedError`. The fatal line is still logged.
    ## Seen failing with that line after the `try`: the error, and no
    ## "4096 traces' geometry was not written".
    const n = 4096
    let model = tmp / "geomflush.sgy"
    manyTraces(model, n)
    for access in [faMapped, faUnmapped]:
      let what = $access
      let p = tmp / "geomflush_now.sgy"
      copyFile(model, p)
      var f = openSeismic(p, keys = true, opts = OpenOptions(access: access))
      var ix = f.index
      var ed = openEditor(move f)
      for t in 0 ..< n:
        ix.keys[t].rcvX = float64(1_000_000 + t)
        ix.keys[t].rcvY = 2_000_000
      let cutAt = ed.file.traceEntry(0).offset
      armSync(ed.journalPath, p, cutAt, nil)
      doAssertRaises(SegTruncatedError):
        discard ed.writeGeometry(ix)
      doAssert ed.log.has("4096 traces' geometry was not written", sevFatal),
        what & ": " & $ed.log
      doAssert cutAtSync.path.len > 0 and getFileSize(p) == cutAt,
        what & ": never cut, or grown back: " & $getFileSize(p)
      cutAtSync = ("", 0'i64, nil)
      doAssertRaises(IOError):
        ed.close()

  proc aFaultOnTheBinaryUpdate() =
    ## `copyWithGeometry` of a SEG-Y file without traces, in metres, joined
    ## to a survey in feet: the only write is the binary header's measurement
    ## system. The copy is cut to nothing when its index pass ends, with the
    ## size checks blind to it (`stat` too: the writable map is made by path),
    ## so that write faults: the output is dropped,
    ## nothing is counted and no line says it was written. Seen failing
    ## without the check of the stop after that write: "geometry written"
    ## and the empty copy moved into place.
    let src = tmp / "binfault.sgy"
    manyTraces(src, 0)
    let dst = tmp / "binfault_out.sgy"
    var g = initSurveyGeometry()
    g.gridUnit = GridUnit(name: "feet", metres: 0.3048006096)
    var cuts = 0
    let r = copyWithGeometry(
      src,
      dst,
      g,
      progress = proc(done, total: int64): bool =
        if done == total and cuts == 0:
          try:
            for t in walkFiles(dst & ".*.tmp"):
              blindSize(t, handlerSees = false, byPath = true)
              cut(t, 0)
              inc cuts
          except CatchableError:
            discard
        true,
    )
    unblind()
    doAssert cuts == 1
    doAssert r.log.isFatal and not r.log.has("geometry written", sevInfo) and
      not r.log.has("binary measurement system", sevInfo), $r.log
    doAssert r.changes.traces == 0 and not fileExists(dst), $r.log
    doAssert toSeq(walkFiles(dst & ".*")).len == 0, "a temporary file is left"

  proc importsThatMeetAStop() =
    ## `importHeaders` counts final outcomes: `applied` the fields that
    ## landed, `refused` each field the editor rejected, dropped or left
    ## unwritten, once, also the one whose own call met the stop (the 4096th,
    ## which writes the batch). The file is cut inside a journal sync whose
    ## size checks are blind to it (a failed page, or a shrink the fault
    ## handler sees): the writes after it fault. Seen failing with the counts
    ## taken from the setters and from drops only (as before): a fault on
    ## write two of two gave applied 2 and refused 0, a fault on the first
    ## write of the automatic flush applied 4095 and refused 1, and a fault
    ## in the final write after an automatic flush that landed applied 4097
    ## and refused 0. The fatal line counts the accepted edits not written as
    ## the editor's own "N of M" line does, the 4096th included: seen failing
    ## with it counted refused, "4095" for a fault on the automatic flush's
    ## first write, and no line for one on its last.
    const traces = 5000
    const low = 4097 # traces 0 ..< low lie below the cut
    const blockSize = 65536 # the read cache's block: the cut lies on one
    let model = tmp / "stopimports.sgy"
    manyTraces(model, traces)
    let original = readFile(model)
    let traceBytes = (original.len - TextHeaderSize - BinaryHeaderSize) div traces
    let lowEnd = TextHeaderSize + BinaryHeaderSize + low * traceBytes
    let cutSize = (lowEnd + blockSize - 1) div blockSize * blockSize
    let high = traces - 1
    doAssert TextHeaderSize + BinaryHeaderSize + high * traceBytes >= cutSize
    let lows = toSeq(0 ..< 4095)
    # (what, traces in document order, the change after which the next sync
    # cuts (1-based; 0: never), blinded, applied, refused, onChange calls,
    # accepted edits not written)
    let cells = [
      ("write two of two", @[0, high], 1, true, 1, 1, 2, 1),
      ("write one of two", @[high, 0], 1, true, 0, 2, 2, 2),
      ("the sync, before any write", @[0, high], 1, false, 0, 2, 2, 2),
      (
        "the automatic flush's first write",
        @[high] & lows,
        1,
        true,
        0,
        4096,
        4095,
        4096,
      ),
      ("the automatic flush's last write", lows & @[high], 1, true, 4095, 1, 4095, 1),
      (
        "the write after an automatic flush",
        lows & @[4095, high],
        4096,
        true,
        4096,
        1,
        4097,
        1,
      ),
      ("no stop", lows & @[4095, 4096], 0, true, 4097, 0, 4097, 0),
    ]
    let shrink = $scShrink
    var cell = 0
    for cause in [$scReadFailed, shrink]:
      for (name, order, armAt, blind, applied, refused, calls, missed) in cells:
        if not (cause != shrink and not blind): # unblinded, the probe sees a shrink
          inc cell
          let what = cause & ", " & name
          let p = tmp / ("stopimport_" & $cell & ".sgy")
          copyFile(model, p)
          var changes: seq[HeaderChange]
          for t in order:
            changes.add initHeaderChange(
              hsTrace, t, "trace.sourceX", toFieldValue(424242 + t)
            )
          let doc = tmp / ("stopimport_" & $cell & ".nif")
          writeHeaderPatch(changes, doc)
          if blind:
            blindSize(p, handlerSees = cause == shrink)
          var seen = 0
          let at = armAt
          let r = importHeaders(
            p,
            doc,
            ImportOptions(
              onChange: proc(c: HeaderChange) =
                inc seen
                if seen == at:
                  armSync(p & ".edits.nif", p, cutSize, nil)
            ),
          )
          unblind()
          let wasCut = cutAtSync.path.len > 0
          cutAtSync = ("", 0'i64, nil)
          doAssert r.applied == applied and r.refused == refused and seen == calls,
            what & ": applied " & $r.applied & ", refused " & $r.refused & ", onChange " &
              $seen & ": " & $r.log
          if armAt > 0:
            doAssert wasCut and getFileSize(p) == cutSize,
              what & ": never cut, or grown back after the stop: " & $getFileSize(p)
            doAssert r.log.isFatal and
              r.log.has($missed & " accepted edits were not written", sevFatal) and
              not r.log.has(" " & $missed & " accepted edits", sevFatal),
              what & ": " & $r.log
          else:
            doAssert not r.log.hasErrors, what & ": " & $r.log

when defined(linux):
  proc unmappedCells() =
    ## The cells that open their files unmapped themselves: they run in the
    ## unmapped build too (`nim testUnmapped`, the read cache's stress build).
    block a_plain_write_error_misses_only_its_span:
      aPlainWriteErrorMissesOnlyItsSpan()

    block geometry_counts_only_landed_traces:
      geometryCountsOnlyLandedTraces()

    block geometry_after_a_stop_reads_the_spans_back:
      geometryAfterAStopReadsTheSpansBack()

    block a_failed_read_back_stops_the_count:
      aFailedReadBackStopsTheCount()

    block a_failed_read_back_is_the_stop:
      aFailedReadBackIsTheStop()

    block read_backs_past_a_cut_store_nothing:
      readBacksPastACutStoreNothing()

proc main*() =
  when not defined(posix):
    echo "tcutshort: skipped: only POSIX can cut a mapped file"

    quit 0

  tmp = scratchDir(
    if paramCount() == 1: "parseseg_tcutshort_child" else: "parseseg_tcutshort"
  )

  createDir(tmp)

  when defined(parseSegUnmapped):
    # Every other open is unmapped in this build (tunmapped covers those).
    when defined(linux) and guarded:
      unmappedCells()
    echo "tcutshort: ok (only the cells that open files unmapped: every file is unmapped)"

    quit 0

  copies = 0

  let pageSize = int64(sysconf(SC_PAGESIZE))

  let busBefore = busAction() # Nim's own, or the default: nothing is open yet

  block foreign:
    # Run as a child by `a_fault_outside_parseSEG_still_ends_the_process`.
    if paramCount() == 1 and paramStr(1) == "foreign":
      noCoreReport()
      var f = openSeismic(fresh("survey.sgy")) # installs parseSEG's handler
      let p = fresh("survey.sgy")
      var m = memfiles.open(p) # a map parseSEG knows nothing of
      cut(p, 1000)
      let mem = cast[ptr UncheckedArray[byte]](m.mem)
      var sum = 0
      for i in countup(0, m.size - 1, 512):
        sum += int(mem[i])
      echo "survived ", sum # never reached: the fault is not parseSEG's
      f.close()
      quit 0
    if paramCount() == 1 and paramStr(1).startsWith("past:"):
      # Run by `without_the_guard_a_read_past_a_cut_ends_the_program`: one read
      # past a cut that nothing has found yet.
      noCoreReport()
      let what = paramStr(1)["past:".len .. ^1]
      let p = fresh("survey.sgy")
      if what == "open":
        proc openWhileCut(p: string) =
          let size = getFileSize(p)
          var done = false
          let hook: Progress = proc(walked, total: int64): bool =
            if not done:
              cut(p, size div 4)
              done = true
            true
          var f = openSeismic(
            p, keys = true, progress = hook, opts = OpenOptions(verify: vfFull)
          )
          f.close()

        openWhileCut(p)
        echo "survived"
        quit 0
      var f = openSeismic(p)
      let last = f.len - 1
      cut(p, getFileSize(p) div 2)
      case what
      of "samples":
        var t = newTraceTensor[float32](f.len, f.maxSamples)
        discard f.readTracesInto(0 ..< f.len, t)
      of "prefetch":
        var pf = newPrefetcher[float32](f, 0 ..< f.len)
        for c in pf.chunks:
          discard
        pf.close()
      of "header":
        discard f.traceHeaders(last)
      of "keys":
        discard f.traceKeys(last - 3 .. last)
      of "component":
        doAssert f.cutShort
        doAssertRaises(SegTruncatedError):
          discard f.componentSource(last)
        quit 0
      of "field":
        discard f.traceField(last, "trace.sourceX")
      of "bytes":
        discard f.copyBytes(f.traceEntry(last).offset, 240)
      of "editor":
        f.close()
        let q = fresh("survey.sgy")
        var ed = openEditor(q, tmp / "past.edits.nif")
        cut(q, getFileSize(q) div 2)
        discard ed.setTraceField(last, "trace.sourceX", toFieldValue(5))
        ed.close()
      else:
        doAssert false, what
      echo "survived"
      quit 0
    when defined(linux):
      if paramCount() == 1 and paramStr(1) == "queued":
        # Run by `a_sigbus_sent_by_a_program_is_no_cut`: a `SIGBUS` queued to
        # this thread whose `si_addr` lies in parseSEG's map is no fault there.
        noCoreReport()
        var f = openSeismic(fresh("survey.sgy"))
        var info: SigInfo
        info.si_signo = SIGBUS
        info.si_code = -1 # SI_QUEUE: sent by a program
        info.si_addr = addr f.unsafeMemory[f.len div 2 * 1000] # inside the map
        doAssert syscall(
          sysTgSigqueueinfo, getpid(), Pid(syscall(sysGettid)), clong(SIGBUS), addr info
        ) == 0
        echo "survived; cutShort=", f.cutShort
          # never reached: the signal was sent, not a fault
        f.close()
        quit 0

  when guarded: # a read past an unknown cut ends the program without the guard
    block samples_after_a_cut:
      # A range and a list, with a log and with failed rows: the traces past the
      # cut are zero rows with `dcTruncated`; the others are what the file held.
      let p = fresh("survey.sgy")
      var f = openSeismic(p)
      let whole = f.readTraces(0 ..< f.len)
      let size = getFileSize(p) div 2
      cut(p, size)
      let gone = f.pastCut(size)
      doAssert gone.len > 0 and gone.len < f.len and gone[^1] == f.len - 1
      var t = newTraceTensor[float32](f.len, f.maxSamples)
      var log: DiagLog
      doAssert f.readTracesInto(0 ..< f.len, t, log) == gone.len
      doAssert log.len == gone.len
      for d in log:
        doAssert d.code == dcTruncated and d.severity == sevError
      doAssert "cut short" in log[0].msg, log[0].msg
      for i in 0 ..< f.len:
        if i in gone:
          doAssert t.zeroRow(i), "trace " & $i & " is past the cut"
        else:
          doAssert sameRow(t, i, whole, i), "trace " & $i & " was in the file"
      doAssert f.cutShort
      # A list, newest first, into failed rows (positions in the list, in order).
      let picks = toSeq(countdown(f.len - 1, 0, 3))
      var u = newTraceTensor[float32](picks.len, f.maxSamples)
      var failedRows: seq[int]
      doAssert f.readTracesInto(picks, u, failedRows) == failedRows.len
      var expected: seq[int]
      for k, i in picks:
        if i in gone:
          expected.add k
        else:
          doAssert sameRow(u, k, whole, i)
      doAssert failedRows == expected, $failedRows & " " & $expected
      # A new tensor, and a sample window: with a log, zero rows; without one,
      # `SegTruncatedError` (as for any trace that cannot be decoded).
      var wlog: DiagLog
      let w = f.readTraces(gone[0] - 2 .. gone[0] + 2, 100 .. 199, wlog)
      doAssert w.shape == [5, 100] and not w.zeroRow(0) and w.zeroRow(2) and w.zeroRow(
        4
      )
      doAssert wlog.len == 3
      doAssertRaises(SegTruncatedError):
        discard f.readTraces(gone[0] .. gone[0])
      f.close()

  block cut_inside_the_last_page:
    # The OS gives zeros, not a fault, for the rest of the page that holds the
    # new end. A cut inside the last page of trace `k`'s samples: read alone
    # before anything found the cut, `k` comes back with zeros at its end (the
    # limit the guide states); read in one call with `k + 1`, whose bytes
    # reach the next page and fault, `k` fails too; and once `cutShort` has
    # asked the OS, `k` fails on its own.
    # Without the guard, "together" and "prefetch" fault: the read reaches a page
    # past the new end that no call has found yet.
    for mode in (
      if guarded: @["together", "prefetch", "alone", "asked"]
      else: @["alone", "asked"]
    ):
      let p = fresh("survey.sgy")
      var f = openSeismic(p)
      let whole = f.readTraces(0 ..< f.len)
      let k = 60
      let lastPage = (f.sampleEnd(k) - 1) div pageSize * pageSize
      let size = max(lastPage, f.traceEntry(k).sampleOffset) + 8
      doAssert size < f.sampleEnd(k) and f.sampleEnd(k + 1) > lastPage + pageSize
      cut(p, size)
      var log: DiagLog
      case mode
      of "together":
        var t = newTraceTensor[float32](2, f.maxSamples)
        doAssert f.readTracesInto(k .. k + 1, t, log) == 2, $log
        doAssert t.zeroRow(0) and t.zeroRow(1)
      of "prefetch":
        var pf = newPrefetcher[float32](f, k - 1 .. k + 1, chunkTraces = 3)
        var c: PrefetchChunk[float32]
        doAssert pf.next(c) and c.count == 3
        doAssert c.failedRows == @[1, 2] and c.log.len == 2, $c.failedRows
        doAssert sameRow(c.samples, 0, whole, k - 1) and c.samples.zeroRow(1)
        pf.close()
      of "alone":
        var t = newTraceTensor[float32](1, f.maxSamples)
        doAssert f.readTracesInto(k .. k, t, log) == 0, "no fault: nothing to see"
        let kept = int(size - f.traceEntry(k).sampleOffset) div 4 # IBM float: 4 bytes
        for c in 0 ..< f.maxSamples:
          doAssert t[0, c] == (if c < kept: whole[k, c] else: 0'f32), $c
        doAssert f.cutShort # asks the OS: from here on `k` fails
        doAssert f.readTracesInto(k .. k, t, log) == 1 and t.zeroRow(0)
      else:
        doAssert f.cutShort
        var t = newTraceTensor[float32](3, f.maxSamples)
        var failedRows: seq[int]
        doAssert f.readTracesInto([k - 1, k, k + 1], t, failedRows) == 2
        doAssert failedRows == @[1, 2] and sameRow(t, 0, whole, k - 1)
      f.close()

  when guarded: # a read past an unknown cut ends the program without the guard
    block prefetch_while_the_file_is_cut:
      # The cut comes while a prefetcher reads ahead: a row it gives either is
      # what the file held or failed (zero, `dcTruncated`), and every trace past
      # the cut that was decoded after it is failed. The ring holds two chunks
      # of 8 traces, so everything from trace 24 on is decoded after the cut.
      let p = fresh("survey.sgy")
      var f = openSeismic(p)
      let whole = f.readTraces(0 ..< f.len)
      let size = getFileSize(p) div 2
      var pf = newPrefetcher[float32](
        f,
        0 ..< f.len,
        chunkTraces = 8,
        depth = 2,
        maxRingBytes = 2 * 8 * f.maxSamples * 4,
      )
      doAssert pf.depth == 2
      var c: PrefetchChunk[float32]
      doAssert pf.next(c) and c.failed == 0
      cut(p, size)
      let gone = f.pastCut(size)
      var failedTraces: seq[int]
      while pf.next(c):
        for d in c.log:
          doAssert d.code == dcTruncated
        doAssert c.log.len == c.failed and c.failedRows.len == c.failed
        for r in 0 ..< c.count:
          let i = c.first + r
          if r in c.failedRows:
            failedTraces.add i
            doAssert c.samples.zeroRow(r)
          else:
            doAssert sameRow(c.samples, r, whole, i), "trace " & $i
      pf.close()
      doAssert failedTraces == gone, $failedTraces & " " & $gone
      # A selection with two workers, after the cut: the same rows fail.
      let sel = toSeq(countdown(f.len - 1, 0, 2))
      var q = newPrefetcher[float32](f, sel, chunkTraces = 16, workers = 2)
      var failedSel: seq[int]
      while q.next(c):
        for r in c.failedRows:
          failedSel.add q.traceAt(c.first + r)
      q.close()
      doAssert failedSel == sel.filterIt(it in gone), $failedSel
      f.close()

  when guarded: # a read past an unknown cut ends the program without the guard
    block a_header_call_that_meets_the_cut_raises:
      # The first read of the file past the cut is a header call: it raises
      # `SegTruncatedError` (it read zeros); so does every later call that reads
      # headers, keys or bytes from the map, wherever they lie.
      template meets(body: untyped) =
        block:
          let p = fresh("survey.sgy")
          var f {.inject.} = openSeismic(p)
          let last {.inject.} = f.len - 1
          cut(p, getFileSize(p) div 2)
          doAssert f.traceHeaders(0).len > 0 # before the cut: answered, nothing seen yet
          doAssertRaises(SegTruncatedError):
            body
          doAssertRaises(SegTruncatedError):
            discard f.traceHeaders(0)
          doAssert f.cutShort
          f.close()

      meets:
        discard f.traceHeaders(last)
      meets:
        discard f.traceKeys(last - 3 .. last)
      meets:
        discard f.traceField(last, "trace.sourceX")
      meets:
        discard f.traceFieldColumn("trace.cdpX", 0 .. last)
      meets:
        discard f.copyBytes(f.traceEntry(last).offset, 240)
      meets:
        discard f.traceStatics(last - 1 .. last)
      meets:
        discard f.startTimeMs(last)
      meets:
        f.ensureKeys()
      meets:
        discard f.sortTraces(["trace.sourceX"])

  block calls_after_a_cut_was_found:
    let p = fresh("survey.sgy")
    var f = openSeismic(p)
    cut(p, getFileSize(p) div 3)
    doAssert f.cutShort
    doAssertRaises(SegTruncatedError):
      discard f.traceHeaders(0)
    doAssertRaises(SegTruncatedError):
      discard f.fileHeaders()
    doAssertRaises(SegTruncatedError):
      discard f.recordHeaders(0)
    doAssertRaises(SegTruncatedError):
      discard f.fileField("binary.formatCode")
    doAssertRaises(SegTruncatedError):
      discard f.findTraceField(0, "trace.sourceX")
    doAssertRaises(SegTruncatedError):
      discard f.copyBytes(0, 16)
    doAssertRaises(SegTruncatedError):
      discard f.traceKeys(0 .. 1)
    doAssertRaises(SegTruncatedError):
      f.exportHeaders(tmp / "cut.nif")
    doAssert not fileExists(tmp / "cut.nif")
    var log: DiagLog
    var t = newTraceTensor[float32](2, f.maxSamples)
    doAssert f.readTracesInto(0 .. 1, t, log) == 0 # samples before the cut still read
    # The traces past a known cut fail unread: also without the guard, where
    # a read of them would fault.
    let gone = f.pastCut(getFileSize(p))
    doAssert gone.len > 0
    var all = newTraceTensor[float32](f.len, f.maxSamples)
    var failedRows: seq[int]
    doAssert f.readTracesInto(0 ..< f.len, all, failedRows) == gone.len and
      failedRows == gone
    var pf = newPrefetcher[float32](f, 0 ..< f.len, chunkTraces = 16)
    var fromPf: seq[int]
    for c in pf.chunks:
      for r in c.failedRows:
        fromPf.add c.first + r
    pf.close()
    doAssert fromPf == gone, $fromPf
    doAssertRaises(SegTruncatedError):
      discard f.traceField(f.len - 1, "trace.sourceX")
    doAssertRaises(SegTruncatedError):
      discard f.traceFieldColumn("trace.cdpX", 0 ..< f.len)
    doAssertRaises(SegTruncatedError):
      discard f.traceStatics(0 ..< f.len)
    doAssertRaises(SegTruncatedError):
      discard f.startTimeMs(f.len - 1)
    f.close()
    doAssert not f.cutShort # closed
    block:
      # The editor of a file whose cut `cutShort` found writes nothing.
      let q = fresh("survey.sgy")
      var ed = openEditor(q, tmp / "known.edits.nif")
      cut(q, getFileSize(q) div 3)
      doAssert ed.file.cutShort
      doAssert not ed.setTraceField(ed.file.len - 1, "trace.sourceX", toFieldValue(5))
      doAssert not ed.setTraceField(0, "trace.sourceX", toFieldValue(5))
      doAssert "cut short" in ed.log[ed.log.len - 1].msg
      doAssertRaises(IOError):
        ed.close()

  when guarded: # a read past an unknown cut ends the program without the guard
    block a_fault_on_a_shrink_outlives_regrowth:
      # Seen fail first with the fault handler's shrink bit not set: the file
      # grew back before any size check, so the takeover found no stop and the
      # edit below the cut landed.
      let p = fresh("survey.sgy")
      let original = readFile(p)
      var f = openSeismic(p, opts = OpenOptions(access: faMapped))
      cut(p, getFileSize(p) div 2)
      var log: DiagLog
      var t = newTraceTensor[float32](f.len, f.maxSamples)
      doAssert f.readTracesInto(0 ..< f.len, t, log) > 0 # a fault: no size check
      writeFile(p, original)
      var ed = openEditor(move f, tmp / "regrown.edits.nif")
      doAssert not ed.setTraceField(0, "trace.sourceX", toFieldValue(5)),
        "edit after regrowth"
      doAssert ed.log[ed.log.len - 1].code == dcTruncated, $ed.log
      doAssertRaises(IOError):
        ed.close()
      doAssert readFile(p) == original

    block non_regular_size_is_unknown:
      # A pipe reports size zero. With no regular-file check both the size
      # probe and the fault handler mistook that for a confirmed shrink.
      for access in [faMapped, faUnmapped]:
        let path = fresh("survey.sgy")
        var f = openSeismic(path, opts = OpenOptions(access: access))
        var st: Stat
        doAssert stat(path.cstring, st) == 0
        var ends: array[2, cint]
        doAssert pipe(ends) == 0
        for fd in cint(3) .. cint(4096):
          var s: Stat
          if fstat(fd, s) == 0 and s.st_dev == st.st_dev and s.st_ino == st.st_ino:
            doAssert dup2(ends[0], fd) == fd
            break
        discard posix.close(ends[0])
        discard posix.close(ends[1])
        doAssert not f.cutShort, "pipe size counted as shrink"
        if access == faMapped:
          cut(path, pageSize)
          doAssertRaises(SegTruncatedError):
            discard f.traceHeaders(f.len - 1)
          doAssert f.readFailed and not f.cutShort, "fault mistook pipe for shrink"
        f.close()

    block a_read_that_fails_is_no_cut:
      # Seen fail first with a failed page taken for a shrink: both flags were
      # set before any shrink was seen.
      # On a network share a mapped read faults (`SIGBUS`) when the share or the
      # server goes away, the file's size unchanged: an I/O error, not a cut.
      # Simulated here: parseSEG's descriptor of the file is made to refer to a
      # larger file (`dup2`), so `fstat` says the file still holds the faulting
      # page, as after an I/O error; the file is cut on a page boundary so that
      # the read faults there. The rows fail with `dcIo`, `readFailed` says so,
      # header calls say "could not be read". Seen failing before the guard
      # recorded the cause: `dcTruncated`, "cut short".
      let p = fresh("survey.sgy")
      var f = openSeismic(p)
      var st: Stat
      doAssert stat(p.cstring, st) == 0
      var fd = cint(-1)
      for i in cint(3) .. cint(4096):
        var s: Stat
        if fstat(i, s) == 0 and s.st_dev == st.st_dev and s.st_ino == st.st_ino:
          fd = i
      doAssert fd >= 0, "parseSEG keeps the file's descriptor open"
      let saved = dup(fd)
      doAssert saved >= 0
      let other = posix.open(cstring(tmp / "larger.bin"), O_RDWR or O_CREAT, 0o600)
      doAssert other >= 0 and ftruncate(other, Off(4 * getFileSize(p))) == 0
      doAssert dup2(other, fd) == fd
      discard posix.close(other)
      let at = getFileSize(p) div 2 div pageSize * pageSize
      cut(p, at)
      var log: DiagLog
      var t = newTraceTensor[float32](f.len, f.maxSamples)
      doAssert f.readTracesInto(0 ..< f.len, t, log) == f.pastCut(at).len
      doAssert f.readFailed and not f.cutShort, "failure reported as shrink"
      doAssert log.len > 0
      for d in log:
        doAssert d.code == dcIo and "I/O error" in d.msg, $d
      try:
        discard f.traceHeaders(f.len - 1)
        doAssert false, "a header past the failed read"
      except SegTruncatedError as e:
        doAssert "could not be read past byte " & $at in e.msg, e.msg
      # Once the real size is visible, the same rows and headers name the shrink.
      doAssert dup2(saved, fd) == fd
      discard posix.close(saved)
      doAssert f.cutShort and f.readFailed, "forgot shrink after failure"
      log = DiagLog()
      doAssert f.readTracesInto(0 ..< f.len, t, log) > 0
      doAssert log[0].code == dcTruncated, "shrink must take precedence"
      try:
        discard f.traceHeaders(f.len - 1)
        doAssert false
      except SegTruncatedError as e:
        doAssert "cut short" in e.msg
      f.close()
      block:
        # A cut is still a cut.
        let q = fresh("survey.sgy")
        var g = openSeismic(q)
        cut(q, getFileSize(q) div 2)
        var log: DiagLog
        var u = newTraceTensor[float32](g.len, g.maxSamples)
        doAssert g.readTracesInto(0 ..< g.len, u, log) > 0 and not g.readFailed
        doAssert log[0].code == dcTruncated
        g.close()

  when guarded: # a read past an unknown cut ends the program without the guard
    block segd_and_seg2:
      for name in ["shot.sgd", "line.sg2"]:
        let p = fresh(name)
        var f = openSeismic(p)
        let whole = f.readTraces(0 ..< f.len)
        let size = getFileSize(p) div 2
        cut(p, size)
        let gone = f.pastCut(size)
        doAssert gone.len > 0 and gone[^1] == f.len - 1 and gone[0] > 0, name
        var t = newTraceTensor[float32](f.len, f.maxSamples)
        var failedRows: seq[int]
        doAssert f.readTracesInto(0 ..< f.len, t, failedRows) == gone.len, name
        doAssert failedRows == gone and sameRow(t, 0, whole, 0)
        doAssertRaises(SegTruncatedError):
          discard f.traceHeaders(f.len - 1)
        doAssertRaises(SegTruncatedError):
          discard f.componentSource(f.len - 1)
        if f.kind == skSeg2:
          doAssertRaises(SegTruncatedError):
            discard f.seg2Trace(0)
        else:
          doAssertRaises(SegTruncatedError):
            discard f.traceKeys(0 ..< f.len)
          doAssertRaises(SegTruncatedError):
            discard f.traceTimeDrift(f.len - 1)
        f.close()

  when guarded: # a read past an unknown cut ends the program without the guard
    block cut_while_opening:
      # The walk (and the sampled index's keys pass) meet the cut, or it comes
      # after them: the open raises `IOError`, nothing stays mapped.
      proc openWhileCut(p: string, verify: VerifyMode, keys: bool): bool =
        # True when the open raised for the cut its progress hook made.
        let size = getFileSize(p)
        var done = false
        let hook: Progress = proc(walked, total: int64): bool =
          if not done:
            cut(p, size div 4)
            done = true
          true
        try:
          var f = openSeismic(p, keys, hook, OpenOptions(verify: verify))
          f.close()
        except IOError as e:
          result = "cut short while it was opened" in e.msg
        doAssert done

      for (verify, keys) in [(vfFull, false), (vfSampled, true), (vfFull, true)]:
        doAssert openWhileCut(fresh("survey.sgy"), verify, keys), $verify & " " & $keys

  when guarded: # a read past an unknown cut ends the program without the guard
    block editor:
      # Edits of a file cut short: the one that meets the cut fails, every later
      # one is refused, and `close` raises `IOError`.
      let p = fresh("survey.sgy")
      var ed = openEditor(p, tmp / "survey.edits.nif")
      let last = ed.file.len - 1
      cut(p, getFileSize(p) div 2)
      doAssert not ed.setTraceField(last, "trace.sourceX", toFieldValue(5))
      doAssert ed.log.len >= 1 and "cut short" in ed.log[ed.log.len - 1].msg, $ed.log
      doAssert not ed.setTraceField(0, "trace.sourceX", toFieldValue(5))
      doAssert "cut short" in ed.log[ed.log.len - 1].msg
      doAssertRaises(IOError):
        ed.close()

  when guarded: # a read past an unknown cut ends the program without the guard
    block record_reader:
      # A streaming read of a `MemFileSource` stops at the cut, as at the end
      # of a short file (a fatal `truncated`).
      let p = fresh("survey.sgy")
      var src = openMemFileSource(p)
      var r = openSegy(src)
      var tr: SegyTrace
      doAssert r.readTrace(tr)
      let size = getFileSize(p) div 2
      cut(p, size)
      var n = 1
      while r.readTrace(tr):
        inc n
      # The traces wholly before the cut, and no trace made of the zeros past it.
      var whole = 0
      block:
        var f = openSeismic(fresh("survey.sgy"))
        for i in 0 ..< f.len:
          if f.sampleEnd(i) <= size:
            inc whole
        f.close()
      doAssert n == whole and src.readable == size and src.cutShort, $n & " " & $whole
      doAssert r.log.isFatal
      src.close()

  when guarded: # a read past an unknown cut ends the program without the guard
    block conversions_of_a_cut_source:
      # Conversions that map their source (SEG-2 input; any input to SEG-2): a
      # cut while they write gives a fatal diagnostic, and nothing is written.
      let big = tmp / "big.sg2"
      var o2 = ConvertOptions(target: skSeg2)
      doAssert not convertFile(demoDir() / "survey.sgy", big, o2).isFatal # 1.6 MB
      proc convertWhileCut(src, dst: string, opts: ConvertOptions): DiagLog =
        let size = getFileSize(src)
        var done = false
        let hook: Progress = proc(walked, total: int64): bool =
          # Past the open (its walk is the first half): the writing pass.
          if not done and walked * 4 > total * 3:
            cut(src, size div 3)
            done = true
          true
        result = convertFile(src, dst, opts, hook)
        doAssert done, dst

      var od = ConvertOptions(target: skSegd)
      od.segd.revision = SegdRevision(major: 3, minor: 0)
      for (src, dst, opts) in [(big, "a.sgy", ConvertOptions()), (big, "b.sgd", od)]:
        let p = tmp / ("cut_" & dst)
        copyFile(src, p)
        let log = convertWhileCut(p, tmp / dst, opts)
        doAssert log.isFatal and "cut short" in $log and not fileExists(tmp / dst),
          dst & ": " & $log
      block:
        let p = tmp / "cut_survey.sgy"
        let big2 = tmp / "big2.sgy"
        doAssert not convertFile(big, big2, ConvertOptions()).isFatal
          # back to SEG-Y, 1.6 MB
        copyFile(big2, p)
        let log = convertWhileCut(p, tmp / "c.sg2", o2)
        doAssert log.isFatal and "cut short" in $log and not fileExists(tmp / "c.sg2"),
          $log

  when defined(linux) and guarded:
    block writes_that_meet_a_stop:
      writesThatMeetAStop()

    unmappedCells()

    block an_auto_flush_stop_still_reports_the_traces:
      anAutoFlushStopStillReportsTheTraces()

    block a_fault_on_the_binary_update:
      aFaultOnTheBinaryUpdate()

    block imports_that_meet_a_stop:
      importsThatMeetAStop()

    block a_stop_at_the_sync_drops_the_edit_whole:
      aStopAtTheSyncDropsTheEditWhole()

    block a_read_that_meets_the_stop_is_no_edit:
      aReadThatMeetsTheStopIsNoEdit(pageSize)

    block a_key_refresh_that_meets_the_stop:
      aKeyRefreshThatMeetsTheStop()
      aSummaryRefreshThatMeetsTheStop()

    block a_replay_that_meets_the_stop:
      aReplayThatMeetsTheStop()

    block a_reload_after_undo_meets_the_stop:
      aReloadAfterUndoMeetsTheStop(pageSize)

    block a_refresh_that_meets_the_stop:
      aRefreshThatMeetsTheStop(pageSize)

    block a_reload_that_meets_the_stop_in_a_source_header:
      aReloadThatMeetsTheStopInASourceHeader(pageSize)

  block the_handler:
    # With the guard, parseSEG's handler takes `SIGBUS` from the first open on;
    # without it, the action is still the one before (Nim's, or the default).
    var f = openSeismic(fresh("survey.sgy"))
    discard f.readTraces(0 ..< f.len)
    f.close()
    if guarded:
      doAssert busAction() != busBefore
    else:
      doAssert busAction() == busBefore

  when not guarded:
    block without_the_guard_a_read_past_a_cut_ends_the_program:
      # As in parseSEG 0.11: each of these reads, past a cut nothing found
      # before, ends the child with `SIGBUS`. The editor's edits are not among
      # them (next block): its setters, the flush, undo, redo and close ask the
      # size before they edit and refuse. Its reads (`writeGeometry`,
      # `current...Field`) are among them.
      for what in ["samples", "prefetch", "header", "keys", "field", "bytes", "open"]:
        let child = startProcess(
          getAppFilename(), args = ["past:" & what], options = {poStdErrToStdOut}
        )
        let output = child.outputStream.readAll()
        let code = child.waitForExit()
        child.close()
        doAssert "survived" notin output and endedBySigbus(code, output),
          what & ": " & $code & ": " & output

    block without_the_guard_component_source_refuses_a_known_cut:
      let child = startProcess(
        getAppFilename(), args = ["past:component"], options = {poStdErrToStdOut}
      )
      let output = child.outputStream.readAll()
      let code = child.waitForExit()
      child.close()
      doAssert code == 0, $code & ": " & output

    block without_the_guard_the_editor_refuses_a_cut_file:
      # Without the guard the editor's size check (`stopped`, model/edit.nim)
      # still finds the cut before any edit reads past it: no `SIGBUS`; the
      # refusal is raised by `close` as `IOError`, and the program exits 1.
      # Seen failing with the editor's `stopped` check removed from
      # `editBlock`: the child ends with `SIGBUS`, not exit 1.
      let child = startProcess(
        getAppFilename(), args = ["past:editor"], options = {poStdErrToStdOut}
      )
      let output = child.outputStream.readAll()
      let code = child.waitForExit()
      child.close()
      doAssert code == 1 and "survived" notin output and "SIGBUS" notin output and
        "the file was cut short by another program while editing; open the file again" in
        output, $code & ": " & output

  block a_fault_outside_parseSEG_still_ends_the_process:
    # The handler only takes faults in parseSEG's maps; any other goes to the
    # handler before it (here the default, or Nim's: the process ends).
    # Seen failing with the child made to `quit 1` before its fault: an exit
    # code is not the signal, so the signal (or its notice on stderr) is checked.
    let child =
      startProcess(getAppFilename(), args = ["foreign"], options = {poStdErrToStdOut})
    let t0 = epochTime()
    while child.running and epochTime() - t0 < 30:
      sleep(20)
    if child.running:
      child.kill()
      doAssert false, "the foreign fault loops instead of ending the process"
    let output = child.outputStream.readAll()
    let code = child.waitForExit()
    child.close()
    doAssert "survived" notin output and endedBySigbus(code, output),
      $code & ": " & output

  block a_sigbus_sent_by_a_program_is_no_cut:
    # A `SIGBUS` a program queues (`si_code` SI_QUEUE) has no fault address:
    # its `si_addr` is other data, here an address in parseSEG's map. The
    # handler passes it on (the process ends, as `kill -BUS` ends it), instead
    # of taking it for a cut and zeroing half the map of an intact file. Seen
    # failing without the `si_code` check: "survived; cutShort=true". Seen
    # failing with the child made to `quit 1` before the signal is sent.
    when defined(linux):
      let child =
        startProcess(getAppFilename(), args = ["queued"], options = {poStdErrToStdOut})
      let output = child.outputStream.readAll()
      let code = child.waitForExit()
      child.close()
      doAssert "survived" notin output and endedBySigbus(code, output),
        $code & ": " & output

  echo "tcutshort: ok"

when isMainModule:
  main()
