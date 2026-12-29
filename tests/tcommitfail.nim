## A read cache whose memory cannot be committed (Windows: `VirtualAlloc
## (MEM_COMMIT)` at the commit limit; injected here, `-d:parseSegFailCommits`)
## fails the hold, so no reader reads an uncommitted block: for blocks past a
## cut already known (their zeros need committed memory) and for blocks to
## be read. A later hold tries again. Seen failing with a commit past the cut
## that failed silently: "past a known cut: rsCut" (the hold said the bytes
## were there; on Windows a read of them is an access violation).
##
## A write that lands only its prefix updates a pinned block, then discards it
## when the last hold ends. Without copying the prefix, the pinned bytes are stale.
## Without discarding the block on release, the next hold reuses it.
## Copying the whole write also makes the suffix stale. Marking an empty block
## for discard makes a subsequent successful read give back its fresh bytes.
## Marking successful writes for discard loses a block the cache would keep.
##
## Separate binary: needs -d:parseSegFailCommits (tcommitfail.nims), which no combined build has.

# test-separate: needs -d:parseSegFailCommits from tcommitfail.nims

import std/[assertions, atomics, os, strutils]

import parseSEG
import parseSEG/private/[mapguard, readcache]
from parseSEG/model/edit import writeBytes
from parseSEG/model/traceindex import unsafeCache, stopCause

import ./utils/testutils

when defined(posix):
  import std/posix
  import ./utils/filesizelimit

proc main*() =
  let dir = scratchDir("parseseg_tcommitfail")

  when defined(posix):
    block partial_write_with_a_pinned_block:
      const
        size = 131072
        limit = 100000
        at = limit - 100
      let path = dir / "partial.bin"
      let original = repeat('a', size)
      let bytes = repeat('b', 200)
      writeFile(path, original)
      let g = newTrackSlot()
      let c = openReadCache(path, true, g)
      defer:
        c.closeCache()
        freeTrackSlot(g)
      c.setBudget(4) # Retain released blocks even in the stress build.
      let stop = at + bytes.len
      var h, other: Hold
      doAssert c.hold(at, stop, h) == rsOk
      doAssert c.hold(at, stop, other) == rsOk
      var ok: bool
      var err: int32
      withFileSizeLimit(limit):
        ok = c.writeAt(at, addr bytes[0], bytes.len, err)
      doAssert not ok and err == EFBIG
      let written = readFile(path)
      doAssert written ==
        original[0 ..< at] & bytes[0 ..< (limit - at)] & original[limit ..^ 1]
      for i in at ..< stop:
        doAssert c.region[i] == byte(written[i]), "stale byte under a hold at " & $i
      h.drop()
      doAssert c.holds(at, stop), "a live hold lost its block"
      other.drop()
      doAssert not c.holds(at, stop), "the last hold kept the failed write's block"
      doAssert c.hold(at, stop, h) == rsOk
      for i in at ..< stop:
        doAssert c.region[i] == byte(written[i]), "stale byte under a new hold at " & $i
      h.drop()

      c.dropUnpinned()
      failCommits.store(1)
      withFileSizeLimit(limit):
        ok = c.writeAt(at, addr bytes[0], bytes.len, err)
      doAssert not ok and err == EFBIG and failCommits.load == 0
      doAssert c.hold(at, stop, h) == rsOk
      h.drop()
      doAssert c.holds(at, stop), "a fresh read inherited the failed write's discard"
      doAssert c.writeAt(at, addr bytes[0], bytes.len, err)
      doAssert c.holds(at, stop), "a successful write discarded a loaded block"

  let path = dir / "four.bin"

  var bytes = newSeq[byte](4 * BlockBytes)

  for i in 0 ..< bytes.len:
    bytes[i] = byte(i mod 251 + 1)

  writeBytes(path, bytes)

  let g = newTrackSlot()

  let c = openReadCache(path, false, g)

  block a_block_to_read:
    var h: Hold
    failCommits.store(1)
    let st = c.hold(0, BlockBytes, h)
    doAssert st == rsFailed, "reading a block: " & $st
    doAssert not c.holds(0, BlockBytes)
    doAssert failCommits.load == 0
    doAssert c.hold(0, BlockBytes, h) == rsOk # the next hold reads it
    doAssert c.holds(0, BlockBytes)
    doAssert c.region[0] == 1 and c.region[BlockBytes - 1] == bytes[BlockBytes - 1]
    h.drop()

  block past_a_known_cut:
    lowerGuardCut(g, 2 * BlockBytes) # as a short read or `cutShort` finds it
    var h: Hold
    failCommits.store(1)
    let st = c.hold(2 * BlockBytes, 3 * BlockBytes, h)
    doAssert st == rsFailed, "past a known cut: " & $st
    doAssert not c.holds(2 * BlockBytes, 3 * BlockBytes)
    doAssert c.hold(2 * BlockBytes, 3 * BlockBytes, h) == rsCut # the next commits
    doAssert c.holds(2 * BlockBytes, 3 * BlockBytes)
    for i in 2 * BlockBytes ..< 3 * BlockBytes:
      doAssert c.region[i] == 0, $i
    h.drop()

  block straddling_the_cut:
    # A hold that reads a block before the cut and commits one past it: the
    # failed commit fails it, the read block is kept.
    var h: Hold
    failCommits.store(1)
    let st = c.hold(BlockBytes, 4 * BlockBytes, h)
    doAssert st == rsFailed, "across the cut: " & $st
    doAssert c.holds(BlockBytes, 2 * BlockBytes)
    doAssert c.region[BlockBytes] == bytes[BlockBytes]
    doAssert not c.holds(2 * BlockBytes, 4 * BlockBytes) # the block whose commit failed
    doAssert c.hold(BlockBytes, 4 * BlockBytes, h) == rsCut
    doAssert c.holds(BlockBytes, 4 * BlockBytes)
    h.drop()

  closeCache(c)

  freeTrackSlot(g)

  block an_edit_whose_read_cannot_commit:
    # A failed hold that records no stop (the commit failed, the file is
    # whole) refuses the edit with the hold's words and keeps editing. Seen
    # failing with the refusal dropped: false with nothing in `log`.
    let p = dir / "commit.sgy"
    copyFile(demoDir() / "survey.sgy", p)
    var ed = openEditor(p, access = faUnmapped)
    ed.file.unsafeCache.setBudget(0) # every read commits a block
    let last = ed.file.len - 1
    ed.beginBatch()
    failCommits.store(1)
    doAssert not ed.setTraceField(last, "trace.sourceX", 4242)
    doAssert ed.log.len == 1 and "could not be read" in ed.log[0].msg, $ed.log
    failCommits.store(1)
    let at = ed.file.traceEntry(0).offset
    doAssert not ed.writeBytes(
      at, [1'u8, 2], "trace 0 bytes", Location(file: p, trace: 0)
    )
    doAssert ed.log.len == 2 and "trace 0 bytes: " in ed.log[1].msg, $ed.log
    doAssert ed.file.stopCause == scNone and
      ed.setTraceField(last, "trace.sourceX", 4242)
    doAssert ed.endBatch(), $ed.log
    ed.close()

  echo "tcommitfail: ok"

when isMainModule:
  main()
