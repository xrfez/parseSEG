## Files whose bytes are reached in memory: a disk file mapped
## (`private/filemap`), or unmapped, read into parseSEG's own cache
## (`private/readcache`); or no file at all, bytes the caller handed over
## (`openMemorySource`).
##
## A `MemFileSource` is a byte-stream `RecordSource` over such a file: it
## skips forward in O(1), so a header-only walk touches only the pages that
## hold headers, and `memory` gives zero-copy access to any byte for random
## trace reads. Offsets are 64-bit, so files larger than 4 GB (or than RAM)
## work: the OS pages the mapping in on demand.
##
## How the bytes are reached is a `FileAccess`. Mapped, a read is a page
## fault the OS answers. A file cut short by another program while it is
## mapped does not end the program (POSIX): a read of a page past its new end
## gets zeros instead of `SIGBUS`, and `readable` says where the bytes still
## in the file end. Record reads stop there. The file's descriptor stays open
## with the map for this. On Windows a mapped file cannot be cut, and a mapped
## read that fails (an I/O error) does not end the program either: the whole
## file reads as gone until it is opened again. Built with
## `-d:parseSegNoMapGuard` there is no `SIGBUS` handler (Windows: no exception
## handler): such a read ends the program, and `cutShort` still finds a cut.
## Unmapped, nothing is mapped from the file:
## its bytes are read with `pread` (Windows: `ReadFile` at an offset) into a
## region laid out like the file, in few, large requests, and a read that
## fails (a network share gone) or meets a cut is a failed read like any
## other, with no signal involved; a later read tries again.
##
## On Windows both ways open the file shared with every other program (read,
## write and delete): a recorder may keep writing to it, and it may be
## renamed or appended to while it is open. A map's reads cover the size at
## open (`size`); what is appended later is not read. See the viewer guide
## for what the OS still refuses another program while a map exists.
##
## A source made from bytes (`openMemorySource`) owns them and reads them in place:
## nothing is copied, mapped or registered with the cut guard (the bytes
## cannot be cut), and no file system access happens. It reads like a
## mapped file, from any number of threads.

import std/os
when defined(windows):
  from std/times import fromWinTime
  import std/winlean
import records
import ../private/[filemap, mapguard, netfs, readcache]
export StopCause

const DefaultMapChunk* = 64 shl 10
  ## Largest chunk a read returns. Small chunks keep a header walk from
  ## copying (and paging in) the sample bytes it skips.

type
  FileAccess* = enum
    ## How a file's bytes are reached (`OpenOptions.access`,
    ## `openMemFileSource`).
    faAuto
      ## Reads network files unmapped. Linux and macOS map other files,
      ## including those the OS cannot place. On Windows a failed mapped
      ## read stops the whole file until reopened (POSIX: the cut falls to
      ## the faulting page), yet only a fixed drive with a direct drive
      ## letter whose device cannot be hot-plugged, on a bus other than USB,
      ## FireWire, SD or MMC, qualifies. USB and hot-pluggable disks, RAM
      ## disks, cloud placeholders and volumes the OS cannot query are read
      ## unmapped.
    faMapped
      ## Memory-mapped: the OS pages the file in on demand, and reads are
      ## as fast as memory once it is cached. A read the OS cannot do (a
      ## share gone) faults; the guard turns that into failed reads for as
      ## long as the file stays open (`readFailed`), and a read that waits on
      ## a hung share waits inside the fault. On POSIX the cut falls to the
      ## faulting page. On Windows the whole file reads as gone (a vectored
      ## exception handler that keeps the NTSTATUS), except with
      ## `-d:parseSegNoMapGuard`.
    faUnmapped
      ## Read with `pread` into parseSEG's own cache (64 MiB a file, in
      ## 64 KiB blocks; reads ahead up to 16 MiB while reads go forward, and a
      ## read of many traces is one request per 8 MiB of them). No map, no
      ## fault, no signal handler: a failed read fails that call (sample rows
      ## `dcIo`, header calls `IOError`) and the next call reads again. Costs
      ## a copy of every byte read and a system call per request: on a local
      ## disk slower than a map (see the guide), on a share a small part of
      ## what the round trips and the link cost.

  MemFileSource* {.acyclic.} = ref object of RecordSource
    ## A disk file, mapped or unmapped. It holds no reference that could
    ## lead back to it, and says so (`acyclic`): ORC never lists it as a
    ## possible cycle root, so one opened on one thread may be released on
    ## another.
    mf: FileMap # in memory: `mem` and `size` of `owned`, nothing else
    owned: seq[byte] # in memory: the bytes (`mf.mem` points into it; never resized)
    mapped: bool # bytes can be read (mapped or unmapped); false once closed or empty
    size: int64
    chunk: int
    guard: MapGuard # the cut: the map's registration, or a slot of its own unmapped
    cache: ptr ReadCache
      # unmapped: the descriptor, the region, the blocks; nil when mapped
    walk: Cursor # unmapped: what the record reads hold
    walkError: string # unmapped: why a record read failed ("" if none did)
    access: FileAccess # in memory: `faMapped` (the bytes are reached in place)
    inMemory: bool # the bytes are `owned`, not a file

const DefaultAccess* = when defined(parseSegUnmapped): faUnmapped else: faAuto
  ## The access of an open that names none: `faAuto`, or `faUnmapped` in a
  ## build with `-d:parseSegUnmapped` (every file unmapped unless an open
  ## says otherwise; `nim testUnmapped` runs the suite so).

proc resolveAccess*(path: string, access: FileAccess): FileAccess =
  ## Resolves `faAuto` for `path` using the file system type or, on Windows,
  ## the drive, file attributes and storage bus (see `FileAccess`).
  ## An explicit choice passes through unchanged.
  if access != faAuto:
    access
  elif unmappedByDefault(onNetworkFileSystem(path)):
    faUnmapped
  else:
    faMapped

proc openDiskSource(
    path: string, writable: bool, chunk: int, access: FileAccess, previous: MapGuard
): MemFileSource =
  let how = resolveAccess(path, access)
  result = MemFileSource(name: path, chunk: max(1, chunk), access: how)
  if how == faUnmapped:
    let g = newTrackSlot(previous)
    try:
      result.cache = openReadCache(path, writable, g)
    except CatchableError:
      freeTrackSlot(g)
      raise
    result.guard = g
    result.size = result.cache.openedSize
    result.mapped = true
  else:
    # An empty file maps nothing. Not Windows: `getFileSize(path)` follows a
    # link. Windows: sized from the opened handle, which follows it too
    # (`getFileSize(path)` there is the link's own size, 0).
    when not defined(windows):
      if getFileSize(path) <= 0:
        return
    # `allowRemap` keeps the descriptor open: the guard asks it for the
    # file's size when a read meets a cut.
    result.mf =
      when defined(windows):
        openFileMap(path, writable)
      else:
        openFileMap(path, writable, allowRemap = mapsTracked)
    if result.mf.size > 0:
      result.mapped = true
      result.size = int64(result.mf.size) # the mapped size, not an earlier stat
      when mapsTracked:
        try:
          result.guard = guardMap(
            result.mf.mem, result.mf.size, result.mf.handle, writable, previous
          )
        except OSError:
          result.mf.close()
          result.mapped = false
          raise

proc openMemFileSource*(
    path: string, writable = false, chunk = DefaultMapChunk, access = DefaultAccess
): MemFileSource =
  ## Opens `path` (read-only unless `writable`), mapped or unmapped as
  ## `access` says (see `FileAccess`; `faAuto` asks the OS once where the
  ## file lies). Raises `IOError` or `OSError` if it cannot be opened, mapped,
  ## or its region reserved. An empty file maps nothing and reads as end of
  ## data.
  openDiskSource(path, writable, chunk, access, nil)

proc remapSource*(s: MemFileSource): MemFileSource =
  ## **Internal** (`remapWritable`; not exported by `parseSEG`). Opens
  ## `s`'s file again, writable and with `s`'s access, as a source that
  ## shares `s`'s stop state: a cut or failed read either one sees stops
  ## both (`cutShort`, `readFailed`), for as long as either is open. Call it
  ## while `s` is still open. Raises as `openMemFileSource` does.
  openDiskSource(s.name, true, s.chunk, s.access, s.guard)

type FileMatch* {.pure.} = enum
  ## **Internal.** The outcome of comparing two open disk sources.
  Unknown ## No usable identity: the query failed, or a device or file number is 0.
  Same ## The handles identify the same file.
  Different ## The handles identify different files.

proc openFileInfo*(s: MemFileSource): FileInfo =
  ## **Internal.** Reads `id`, `size` and `lastWriteTime` from the held disk handle.
  ## Call on an open disk source with a handle. Raises `OSError` if the query fails.
  let h = if s.cache != nil: s.cache.fileHandle else: s.mf.handle
  when defined(windows):
    template joinDwords(hi, lo: DWORD): int64 =
      (int64(cast[uint32](hi)) shl 32) or int64(cast[uint32](lo))

    var info: BY_HANDLE_FILE_INFORMATION
    if getFileInformationByHandle(h, addr info) == 0:
      raiseOSError(osLastError(), s.name)
    result = FileInfo(
      id:
        (info.dwVolumeSerialNumber, joinDwords(info.nFileIndexHigh, info.nFileIndexLow)),
      size: joinDwords(info.nFileSizeHigh, info.nFileSizeLow),
      lastWriteTime: fromWinTime(rdFileTime(info.ftLastWriteTime)),
    )
  else:
    result = getFileInfo(FileHandle(h))

proc compareFiles*(
    a, b: tuple[device: DeviceId, file: FileId]
): FileMatch {.raises: [].} =
  ## **Internal.** Same, different, or unknown from two device and file numbers.
  ## A zero device or file number, on either, is unknown.
  result = FileMatch.Unknown
  if a.device != 0 and a.file != 0 and b.device != 0 and b.file != 0:
    result = if a == b: FileMatch.Same else: FileMatch.Different

proc compareFiles*(a, b: MemFileSource): FileMatch {.raises: [].} =
  ## **Internal.** Compares device and file number on two open disk sources.
  ## Returns `Unknown` when either identity is unavailable, or a device or file
  ## number is 0. A mapped empty file holds no handle, so one empty file
  ## renamed over another is not noticed.
  result = FileMatch.Unknown
  if a.mapped and b.mapped:
    try:
      result = compareFiles(a.openFileInfo.id, b.openFileInfo.id)
    except OSError:
      discard

proc openMemorySource*(
    bytes: sink seq[byte], name: string, chunk = DefaultMapChunk
): MemFileSource =
  ## A source over `bytes`, which it takes over: moved in when this call is the
  ## argument's last use (or it is passed with `move`; the caller's `seq` is then
  ## empty), copied otherwise, as Nim does for any `sink` parameter. `name` is a display name for
  ## messages; no file system access happens for it. Empty `bytes` read as
  ## end of data. The bytes are never changed, and may be read from any
  ## number of threads until `close`.
  result = MemFileSource(
    name: name,
    chunk: max(1, chunk),
    access: faMapped,
    inMemory: true,
    owned: move bytes,
  )
  if result.owned.len > 0:
    result.mf.mem = addr result.owned[0]
    result.mf.size = result.owned.len
    when not defined(windows):
      result.mf.handle = -1
    result.mapped = true
    result.size = int64(result.owned.len)

func isMemory*(s: MemFileSource): bool {.inline.} =
  ## The bytes were handed over (`openMemorySource`), not read from a file.
  s.inMemory

proc access*(s: MemFileSource): FileAccess {.inline.} =
  ## How the file's bytes are reached: `faMapped` or `faUnmapped` (an open
  ## with `faAuto` resolved it); `faMapped` for bytes in memory (`isMemory`),
  ## which are reached in place.
  s.access

proc size*(s: MemFileSource): int64 {.inline.} =
  ## File size in bytes, as mapped.
  s.size

proc readable*(s: MemFileSource): int64 {.inline, raises: [].} =
  ## The bytes that can be read: `size`, or less once the file was found cut
  ## short while mapped (a read reached a page past its new end, or
  ## `cutShort` asked). The bytes from there on read as zeros.
  min(s.size, s.guard.guardCut)

proc cutShort*(s: MemFileSource): bool {.raises: [].} =
  ## The file was found shorter than it was opened: this asks the OS for its
  ## size (`fstat`, about 0.5 µs) and, when it is less, records the cut as a
  ## read past it would (`readable`). Also true when an earlier check already
  ## recorded a shorter file. False when a read failed and the size is
  ## unchanged (`readFailed`): that is an I/O error, not a cut. False for an
  ## empty or closed source, and for a mapped one on Windows (where a mapped
  ## file cannot be cut; a failed read there is `readFailed`).
  if s.mapped:
    let n = if s.cache != nil: s.cache.fileSize else: s.guard.guardedFileSize
    if n >= 0 and n < s.size:
      s.guard.lowerGuardCut(n)
    result = s.guard.guardShortened

proc stopCause*(s: MemFileSource): StopCause {.inline, raises: [].} =
  ## Why reads stop at `readable` (the shrink first when a read also failed),
  ## as `cutShort` and `readFailed` last found. No system call.
  s.guard.stopCause

proc readFailed*(s: MemFileSource): bool {.inline, raises: [].} =
  ## Mapped: the bytes from `readable` on are gone because a read of them
  ## failed (an I/O error: a network share that went away, a disk error),
  ## not because the file is shorter: its size was unchanged when the read
  ## faulted. Like a cut, it lasts as long as the map: open the file again.
  ## Unmapped: a `pread` that failed; later reads try again, and this stays
  ## true: the editor refuses edits until the file is opened again.
  s.guard.guardReadFailed

proc mapGuard*(s: MemFileSource): MapGuard {.inline.} =
  ## **Internal** (not exported by `parseSEG`). The map's registration, for
  ## readers that check what they read against its cut from raw pointers
  ## (`private/decodeentry`).
  s.guard

proc readCache*(s: MemFileSource): ptr ReadCache {.inline.} =
  ## **Internal** (not exported by `parseSEG`). An unmapped file's cache
  ## (nil when mapped or closed): readers hold what they read in it.
  s.cache

proc memory*(s: MemFileSource): ptr UncheckedArray[byte] {.inline.} =
  ## The file's bytes, byte `i` at `memory[i]` (nil for an empty file).
  ## Valid until `close`. Bytes from `readable` on read as zeros. Unmapped,
  ## only bytes held in `readCache` (`private/readcache.hold`) are the file's.
  if s.cache != nil:
    s.cache.region
  elif s.mapped:
    cast[ptr UncheckedArray[byte]](s.mf.mem)
  else:
    nil

when defined(parseSegFlushHook):
  var afterFlush*: proc(g: MapGuard) {.nimcall, gcsafe, raises: [].}
    ## Tests: called at the end of each `flush` of a disk file that did not
    ## raise, with the file's guard. Nil does nothing.

proc flush*(s: MemFileSource) =
  ## Writes modified pages of a writable mapping back to the file (unmapped:
  ## the written bytes to the device, `fsync`; raises `IOError` when it
  ## fails). Raises `IOError` when a failed read replaced the map (Windows:
  ## its range holds zeros, not the file).
  if s.inMemory:
    return
  if s.cache != nil:
    if not s.cache.sync():
      raise newException(
        IOError,
        "cannot write " & s.name & " to its device: " & osErrorMsg(osLastError()),
      )
  elif s.mapped:
    if s.guard.viewReplaced:
      raise newException(
        IOError,
        "cannot write " & s.name & " back: a read of its map failed and the map is gone" &
          s.guard.statusNote & "; open it again",
      )
    s.mf.flush()
  when defined(parseSegFlushHook):
    if afterFlush != nil:
      afterFlush(s.guard)

proc readFailure(s: MemFileSource, at: int64): ref IOError =
  result = newException(
    IOError,
    s.name & " could not be read at byte " & $at & " (" & s.cache.errorText &
      "); try again",
  )
  s.walkError = result.msg

proc walkError*(s: MemFileSource): lent string {.inline.} =
  ## **Internal.** Unmapped: why a record read failed (an I/O error), the
  ## last one; "" when none did. A walk's reader logs such a failure as a
  ## fatal diagnostic; `openSeismic` raises it instead.
  s.walkError

method readRecordImpl*(
    s: MemFileSource, buf: var seq[byte], maxLen: int
): RecordKind {.gcsafe, raises: [CatchableError].} =
  ## Returns at most `chunk` (and `maxLen`) bytes, stopping at `readable`. Unmapped,
  ## raises `IOError` when the read fails.
  var n = int(max(0'i64, min(int64(min(maxLen, s.chunk)), s.readable - s.offset)))
  buf.setLenUninit n # overwritten by the copy
  if n > 0:
    if s.cache != nil and s.cache.cover(s.walk, s.offset, s.offset + n) == rsFailed and
        not s.cache.holds(s.offset, s.offset + n):
      raise s.readFailure(s.offset)
    copyMem(addr buf[0], addr s.memory[s.offset], n)
    # A cut met by the copy: what lies past it were zeros, not the file.
    let left = s.readable - s.offset
    if n > left:
      n = int(max(0'i64, left))
      buf.setLen n
  s.dataOffset = s.offset
  s.offset += n
  if n > 0: rkData else: rkEndOfData

method hasRecordBoundaries*(s: MemFileSource): bool {.gcsafe, raises: [].} =
  ## A byte stream.
  false

method seekForward*(
    s: MemFileSource, n: int64
): int64 {.gcsafe, raises: [CatchableError].} =
  ## Advances without reading, up to `readable`.
  result = max(0'i64, min(n, s.readable - s.offset))
  s.offset += result

proc endWalk*(s: MemFileSource) {.raises: [].} =
  ## **Internal.** Releases what the record reads hold (after an index walk).
  s.walk.drop()

method close*(s: MemFileSource) {.gcsafe, raises: [CatchableError].} =
  ## Unmaps or frees the bytes; harmless when already closed.
  if s.cache != nil:
    s.walk.drop()
    closeCache(s.cache)
    s.cache = nil
    freeTrackSlot(s.guard)
    s.guard = nil
    s.mapped = false
  elif s.inMemory:
    s.mf = FileMap()
    s.owned = @[]
    s.mapped = false
  elif s.mapped:
    # Unregistered before the release: a fault in it now is no longer ours.
    # `unguard` says how to release it: a range a handler replaced is freed;
    # one a handler did not leave (it would map zero pages over whatever came
    # there next) or that is no longer this map's is left, with its file.
    case unguard(s.guard)
    of mrUnmap:
      s.mf.close()
    of mrFree:
      when defined(windows):
        s.mf.close(replaced = true)
      else:
        s.mf.close() # POSIX: zero pages over a map go with its unmap
    of mrLeave:
      discard
    s.guard = nil
    s.mapped = false
  s.size = 0
