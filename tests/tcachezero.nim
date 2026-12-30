## A keys cache whose view is zeroed after the checksum has passed and the
## keys' length has been read (a mapped read that failed while those pages
## were read again) is refused as a failed read, not kept with zeroed keys.
## Seen failing with the readable check taken out of `readIndexCache`:
## "the cache was used: srcX 0.0".
##
## A cache save whose read-back records a failed read (`noteFailedView`) and
## leaves the view mapped publishes nothing: the save raises `IOError` and
## leaves neither the cache nor its temporary file. Zeroed bytes are not
## needed: the block proves the save asks the stop after its read-back. On
## Windows a read-only view cannot be made writable, and unmapping it here
## would close a range the guard still calls a view. Seen failing with the
## readable check taken out of `writeIndexCache`: "a cache of a failed
## read-back was saved".
##
## Separate binary: needs -d:parseSegCacheZeroHook (tcachezero.nims), which no combined build has.

# test-separate: needs -d:parseSegCacheZeroHook from tcachezero.nims

import std/[assertions, os, strutils]

import parseSEG
import parseSEG/private/[indexcache, mapguard]

import ./utils/testutils

when defined(windows):
  proc virtualProtect(
    a: pointer, size: csize_t, prot: uint32, old: ptr culong
  ): int32 {.stdcall, importc: "VirtualProtect", header: "<windows.h>", raises: [].}

  proc unmapView(
    a: pointer
  ): int32 {.stdcall, importc: "UnmapViewOfFile", header: "<windows.h>", raises: [].}

  proc virtualAlloc(
    a: pointer, size: csize_t, kind, protect: uint32
  ): pointer {.stdcall, importc: "VirtualAlloc", header: "<windows.h>", raises: [].}

  const
    memCommit = 0x1000'u32
    memReserve = 0x2000'u32
    pageReadWrite = 0x04'u32
else:
  proc mprotect(
    a: pointer, n: int, prot: cint
  ): cint {.importc: "mprotect", header: "<sys/mman.h>", raises: [].}

  proc mmap(
    a: pointer, n: int, prot, flags, fd: cint, off: int
  ): pointer {.importc: "mmap", header: "<sys/mman.h>", raises: [].}

  const
    protRead = 1
    protWrite = 2
    mapPrivate = 2
    mapFixed = 0x10
    mapAnonymous = 0x20

var hooked {.threadvar.}: int

proc pageSpan(mem: pointer, size: int64): (pointer, int) =
  const page = 4096
  let start = cast[uint](mem) and not uint(page - 1)
  let endb = cast[uint](mem) + uint(size)
  (cast[pointer](start), int((endb - start + uint(page - 1)) and not uint(page - 1)))

proc zeroView(mem: ptr UncheckedArray[byte], size: int64, g: MapGuard) {.raises: [].} =
  ## The reviewer's case: the checksum has passed, the keys' length is read,
  ## then the view is zeros and the read is the failure the handler records.
  doAssert g != nil and size > 0 and mem != nil
  let (base, span) = pageSpan(mem, size)
  when defined(windows):
    var old: culong # DWORD: `unsigned long`, 32 bits on Windows
    if virtualProtect(base, csize_t(span), pageReadWrite, addr old) != 0:
      zeroMem(mem, int(size))
    else:
      doAssert unmapView(base) != 0
      doAssert virtualAlloc(base, csize_t(span), memReserve or memCommit, pageReadWrite) ==
        base
  else:
    if mprotect(base, span, cint(protRead or protWrite)) == 0:
      zeroMem(mem, int(size))
    else:
      let p = mmap(
        base, span, cint(protRead), cint(mapPrivate or mapFixed or mapAnonymous), -1, 0
      )
      doAssert p == base
  g.noteFailedView()
  inc hooked

proc noteReadBack(
    mem: ptr UncheckedArray[byte], size: int64, g: MapGuard
) {.raises: [].} =
  ## Records a failed read of the save's read-back and leaves the view mapped.
  doAssert g != nil and size > 0 and mem != nil
  g.noteFailedView()
  inc hooked

proc has(log: DiagLog, text: string): bool =
  for d in log:
    if text in d.msg:
      return true

proc bits(x: float64): uint64 =
  var y = x
  copyMem(addr result, addr y, sizeof(y))

proc main*() =
  let dir = scratchDir("parseseg_tcachezero")
  let path = dir / "survey.sgy"
  copyFile(demoDir() / "survey.sgy", path)
  let cache = path & ".pidx"
  var built = openSeismic(path, keys = true)
  doAssert built.len > 0 and built.hasKeys
  let real = built.index.keys[0].srcX
  let n = built.len
  built.saveIndex(cache)
  built.close()
  onCacheKeysLen = zeroView
  var f = openSeismic(path, keys = true, opts = OpenOptions(cache: cache))
  doAssert hooked == 1, "the view was not zeroed after the keys length"
  doAssert not f.fromCache, "the cache was used: srcX " & $f.index.keys[0].srcX
  doAssert f.log.has("a read failed"), $f.log
  doAssert f.len == n and bits(f.index.keys[0].srcX) == bits(real), "kept zeroed keys"
  f.close()
  onCacheKeysLen = nil

  block a_failed_read_back_publishes_nothing:
    let saved = dir / "saved.pidx"
    var g = openSeismic(path, keys = true)
    onCacheReadBack = noteReadBack
    var msg = ""
    try:
      g.saveIndex(saved)
    except IOError as e:
      msg = e.msg
    onCacheReadBack = nil
    g.close()
    doAssert hooked == 2, "the read-back did not record the failed read"
    doAssert not fileExists(saved), "a cache of a failed read-back was saved"
    doAssert "cannot read back" in msg and "a read failed" in msg, msg
    for _, p in walkDir(dir):
      doAssert not p.extractFilename.startsWith("saved.pidx"), "left behind: " & p

when isMainModule:
  main()
