## Tape drives as record sources and sinks.
##
## `TapeDevice` is the minimal drive interface (block read/write, tape marks,
## positioning, status). Real drives implement it in `tape_linux` and
## `tape_windows`. `MemoryTape` implements it in memory; it is both the
## memory backend and the mock drive used to test tape logic without
## hardware. `openImageTape` (in `tapeimage`) opens a read-only device backed
## by an image file. `DeviceSource`/`DeviceSink` adapt any `TapeDevice` to the
## record layer.

import records
import ../private/tapewritestate

const DefaultMaxBlockSize* = 4 shl 20
  ## Default read buffer for drives: above every SEG App. F maximum (DST, 1.2 MB).

type
  TapeEndError* = object of IOError
    ## A file skip reached the beginning or end of recorded data before finding all its marks.

  TapeFullError* = object of IOError
    ## A write reached the drive's early warning or physical end of medium.

  TapeProtectedError* = object of IOError ## The medium is write protected.

  TapeStatus* = object
    ## Drive state. Fields a drive cannot report stay at their defaults.
    fileNumber*: int = -1 ## Tape marks between BOT and the head; -1 if unknown.
    blockNumber*: int = -1 ## Block within the current file; -1 if unknown.
    atBeginning*: bool ## At beginning of tape (BOT).
    atTapeMark*: bool ## Just after a tape mark.
    atEndOfData*: bool ## At end of recorded data.
    atEndOfMedium*: bool ## Early-warning or physical end of medium reached.
    writeProtected*: bool ## The medium cannot be written.
    online*: bool = true ## A medium is loaded and the drive is ready.

  TapeDevice* = ref object of RootObj
    ## Base type of tape drives. Use each device from one thread at a time.
    ## A custom drive derives from it and supplies GC-safe overrides (see
    ## `io/records`) for `readBlock`, `writeBlock`, `writeTapeMarks`, `rewind`,
    ## `spaceToEndOfData`, `spaceFiles`, `position`, `status` and `close`.
    ## `endAfterLastFile` always refuses a device derived straight from this type:
    ## only the built-in devices keep the write history it needs.
    name*: string ## Device path (e.g. `/dev/nst0`, `\\.\TAPE0`), for diagnostics.
    writeRun: TapeWriteRun
    positionLost: bool
      ## The drive reported a reset or another tape, and nothing has brought the head to a known
      ## place since. Outlives `writeRun`, which every read and move starts anew.

method readBlock*(
    d: TapeDevice, buf: var openArray[byte], n: var int
): RecordKind {.base, gcsafe, raises: [CatchableError].} =
  ## Reads the next item. For a block, copies it into `buf`, sets `n` to its
  ## length and returns `rkData`; a tape mark returns `rkTapeMark` and the end
  ## of recorded data (blank tape) `rkEndOfData`, both with `n` = 0. Raises
  ## `IOError` if the block is larger than `buf` or the drive fails.
  raiseAssert "readBlock not implemented for this device"

method writeBlock*(
    d: TapeDevice, data: openArray[byte]
) {.base, gcsafe, raises: [CatchableError].} =
  ## Writes one block. Raises `TapeFullError` at the drive's end-of-medium warning
  ## or limit, and `TapeProtectedError` on write-protected media.
  raiseAssert "writeBlock not implemented for this device"

method writeTapeMarks*(
    d: TapeDevice, count: Positive
) {.base, gcsafe, raises: [CatchableError].} =
  ## Writes `count` tape marks. Raises the same media errors as `writeBlock`.
  raiseAssert "writeTapeMarks not implemented for this device"

method rewind*(d: TapeDevice) {.base, gcsafe, raises: [CatchableError].} =
  ## Rewinds to the beginning of tape.
  raiseAssert "rewind not implemented for this device"

method spaceToEndOfData*(d: TapeDevice) {.base, gcsafe, raises: [CatchableError].} =
  ## Positions the head at the end of recorded data.
  raiseAssert "spaceToEndOfData not implemented for this device"

method spaceFiles*(
    d: TapeDevice, count: int
) {.base, gcsafe, raises: [CatchableError].} =
  ## Positive `count`: skips forward past `count` tape marks. Negative: moves
  ## backward over `-count` tape marks and stops on their BOT side.
  ## Raises `TapeEndError` if a boundary the driver recognizes is reached before all marks
  ## are found, and another error where it does not know the boundary.
  raiseAssert "spaceFiles not implemented for this device"

method position*(d: TapeDevice): int64 {.base, gcsafe, raises: [CatchableError].} =
  ## Returns the drive's count of blocks and tape marks before the head, zero at the start.
  ## Raises on failure. Devices without a position query raise `IOError`.
  raise newException(IOError, d.name & ": the drive cannot report its position")

method status*(d: TapeDevice): TapeStatus {.base, gcsafe, raises: [CatchableError].} =
  ## Queries the drive state.
  TapeStatus()

method close*(d: TapeDevice) {.base, gcsafe, raises: [CatchableError].} =
  ## Releases the drive (does not rewind).
  d.writeRun = TapeWriteRun()

proc endAfterLastFile*(dev: TapeDevice) =
  ## After `TapeFullError`, discards the incomplete file and writes the final mark
  ## after the last whole file of this uninterrupted write run. A file is whole when its
  ## closing mark is on the tape. If the failed write was that mark, the drive's position
  ## decides whether it is there, whatever the error said, and a file so closed is kept.
  ## Writes nothing more if two marks already stand behind that file.
  ## The drive must count blocks and marks in its position. Raises `IOError` before writing
  ## if no mark of this run has a known position, after reading, moving or closing the
  ## device, or if a block and a mark both failed and one of them can be on the tape.
  ## So the first file of a run is not ended when its own closing mark raised the
  ## error: that file stays on the tape as it is, and it can be whole.
  ## Raises `IOError` before writing, too, if the drive reported a reset or a changed tape and
  ## nothing has brought the head to a known place since.
  ## On Linux a `TapeFullError` at a mark can belong to the block before it. The mark is then
  ## not on the tape and the file it was to close is discarded, even if all its blocks are
  ## there. A block lost at the physical end of the tape raises `OSError` on Linux, not
  ## `TapeFullError`, and this call then refuses.
  ## It always refuses a device derived straight from `TapeDevice`, which has no write
  ## history, whatever is on its tape.
  ## A SEG-Y or SEG-D writer that raised `TapeFullError` writes nothing more. Its next
  ## `close` raises `IOError` and leaves the tape untouched. This call works before or
  ## after that close. Open a fresh writer on the next tape.
  ## If you write records yourself or use `copySection`, write no tape mark before this
  ## call, not even in a `finally`: the cut file would read as whole, and this call refuses.
  ## Keep the same tape loaded and hold exclusive access throughout.
  ## A positioning or drive failure propagates unchanged. Raises `TapeFullError` if the final
  ## mark is reported full and the position does not show it on the tape. On failure during
  ## recovery the head can have moved and the tape may lack its final mark.
  if dev.positionLost:
    raise newException(IOError, dev.name & ": " & LostPositionRefusal)
  let run = dev.writeRun
  if run.mark <= 0 or not run.full:
    raise newException(
      IOError,
      dev.name & (
        if run.fullMarks > 0:
          ": cannot tell whether the last tape mark was written, no earlier mark has a known position"
        else: ": no completed tape file to recover after a full write"
      ),
    )
  dev.writeRun = TapeWriteRun()
  let at = dev.position()
  # Items beyond the accepted blocks were added by the writes that failed.
  let added = at - run.mark - run.blocks
  if added notin 0 .. (run.fullBlocks + run.fullMarks):
    raise newException(IOError, dev.name & ": tape head moved after the full write")
  if added > 0 and run.fullBlocks > 0 and run.fullMarks > 0:
    raise newException(
      IOError,
      dev.name & ": cannot tell whether a block or a tape mark was written last",
    )
  let landedMarks = if run.fullMarks > 0: added else: 0
  if landedMarks == 0 and at != run.mark:
    # Linux st leaves write mode on MTEOM. Backspacing directly from write
    # mode can try to write an extra mark at the very place that ran out of room.
    dev.spaceToEndOfData()
    if dev.position() != at:
      raise newException(IOError, dev.name & ": the end of recorded tape moved")
    var before = at
    while before >= run.mark:
      dev.spaceFiles(-1)
      let pos = dev.position()
      if pos >= before:
        raise newException(IOError, dev.name & ": the tape did not move backward")
      before = pos
    if before != run.mark - 1:
      raise
        newException(IOError, dev.name & ": the head missed the last written tape mark")
    dev.spaceFiles(1)
    if dev.position() != run.mark:
      raise newException(
        IOError, dev.name & ": the head missed the position after the last mark"
      )
  # With no block between them, the mark at `run.mark` and a landed one are the two closing marks.
  if landedMarks == 0 or (landedMarks == 1 and run.blocks > 0):
    let ending = if landedMarks > 0: at else: run.mark
    try:
      dev.writeTapeMarks(1)
    except TapeFullError as err:
      # The warning can accompany a mark that is on the tape: the position decides here too.
      let now =
        try:
          dev.position()
        except CatchableError:
          ending
      if now != ending + 1:
        raise err
      dev.writeRun = TapeWriteRun()

# ------------------------------------------------------ record adapters --

type
  DeviceSource* = ref object of RecordSource
    ## Adapts a `TapeDevice` to the record layer for reading: one block per record.
    ## Not `{.acyclic.}` (unlike the other sources): the device may be a type of
    ## the caller's that refers back to it.
    dev: TapeDevice
    maxBlock: int

  DeviceSink* = ref object of RecordSink
    ## Adapts a `TapeDevice` to the record layer for writing: one block per record.
    dev: TapeDevice

proc newDeviceSource*(
    dev: TapeDevice, maxBlockSize = DefaultMaxBlockSize
): DeviceSource =
  ## Reads records from `dev`, one block per record, with a buffer of at least
  ## `maxBlockSize` bytes.
  DeviceSource(dev: dev, name: dev.name, maxBlock: maxBlockSize)

proc device*(s: DeviceSource): TapeDevice {.inline.} =
  ## The drive this source reads from.
  s.dev

method readRecordImpl*(
    s: DeviceSource, buf: var seq[byte], maxLen: int
): RecordKind {.gcsafe, raises: [CatchableError].} =
  ## Returns one block, whatever `maxLen`.
  buf.setLenUninit max(s.maxBlock, maxLen) # filled by readBlock
  var n = 0
  result = s.dev.readBlock(buf, n)
  buf.setLen n
  s.dataOffset = s.offset
  s.offset += n

method close*(s: DeviceSource) {.gcsafe, raises: [CatchableError].} =
  ## Closes the drive.
  s.dev.close()

proc newDeviceSink*(dev: TapeDevice): DeviceSink =
  ## Writes records to `dev`, one block per record.
  DeviceSink(dev: dev, name: dev.name)

proc device*(s: DeviceSink): TapeDevice {.inline.} =
  ## The drive this sink writes to.
  s.dev

method writeRecordImpl*(
    s: DeviceSink, data: openArray[byte]
) {.gcsafe, raises: [CatchableError].} =
  ## Writes one block.
  s.dev.writeBlock(data)
  s.offset += data.len

method writeTapeMarkImpl*(s: DeviceSink) {.gcsafe, raises: [CatchableError].} =
  ## Writes one tape mark.
  s.dev.writeTapeMarks(1)

method close*(s: DeviceSink) {.gcsafe, raises: [CatchableError].} = ## Closes the drive.
  s.dev.close()

# ------------------------------------------------------------ memory tape --

type
  TapeItemKind* = enum
    ## What a `TapeItem` is.
    tiBlock ## A data block.
    tiMark ## A tape mark.

  TapeItem* = object ## One item on a `MemoryTape`.
    case kind*: TapeItemKind ## A block or a tape mark.
    of tiBlock:
      data*: seq[byte] ## The block's bytes.
    of tiMark: discard

  MemoryTape* = ref object of TapeDevice
    ## In-memory tape drive. Behaves like a real drive: writing truncates
    ## everything after the head, reading past the last item reports end of
    ## data, and `writeProtected`/`capacity` simulate media limits.
    items: seq[TapeItem]
    used: int ## Data bytes in `items`, kept current by every change.
    refusedBlock: bool ## The last write was too large for the remaining capacity.
    pos*: int
      ## Index of the next item under the head; a value outside `0 .. items.len`
      ## is clamped into it (past the end: at end of data).
    writeProtected*: bool ## Writes raise `TapeProtectedError`.
    capacity*: int = -1 ## Maximum stored data bytes, excluding marks. -1 for unlimited.

func blockBytes(items: openArray[TapeItem]): int =
  result = 0
  for it in items:
    if it.kind == tiBlock:
      result += it.data.len

proc newMemoryTape*(items: sink seq[TapeItem] = @[], name = "memory"): MemoryTape =
  ## Creates an in-memory tape holding `items`, positioned at BOT.
  let used = blockBytes(items)
  MemoryTape(items: items, used: used, name: name)

func len*(t: MemoryTape): int {.inline.} =
  ## The number of blocks and tape marks on the tape.
  t.items.len

func `[]`*(t: MemoryTape, i: Natural): lent TapeItem {.inline.} =
  ## Item `i` from BOT. Change items only through the device methods.
  t.items[i]

iterator items*(t: MemoryTape): lent TapeItem =
  ## The blocks and tape marks on the tape, from BOT.
  for it in t.items:
    yield it

proc clampHead(t: MemoryTape) {.inline.} =
  # `pos` is writable: keep it a valid head position.
  t.pos = clamp(t.pos, 0, t.items.len)

func dataBlock*(data: openArray[byte]): TapeItem =
  ## A tape item holding a copy of `data` as one block.
  TapeItem(kind: tiBlock, data: @data)

func tapeMark*(): TapeItem =
  ## A tape item for one tape mark.
  TapeItem(kind: tiMark)

method readBlock*(
    t: MemoryTape, buf: var openArray[byte], n: var int
): RecordKind {.gcsafe, raises: [CatchableError].} =
  ## As the base method: raises `IOError` for a block larger than `buf`.
  t.writeRun = TapeWriteRun()
  n = 0
  t.clampHead()
  if t.pos >= t.items.len:
    result = rkEndOfData
  elif t.items[t.pos].kind == tiMark:
    inc t.pos
    result = rkTapeMark
  else:
    template data(): untyped =
      t.items[t.pos].data

    if data.len > buf.len:
      raise newException(
        IOError,
        t.name & ": block of " & $data.len & " bytes exceeds the " & $buf.len &
          "-byte read buffer",
      )
    n = data.len
    if n > 0:
      copyMem(addr buf[0], addr data[0], n)
    inc t.pos
    result = rkData

proc checkWritable(t: MemoryTape) =
  if t.writeProtected:
    t.writeRun = TapeWriteRun()
    raise newException(TapeProtectedError, t.name & ": tape is write protected")
  t.clampHead()
  if int64(t.pos) - t.writeRun.mark != t.writeRun.blocks:
    t.writeRun = TapeWriteRun()

proc bytesBeforeHead(t: MemoryTape): int =
  t.used - blockBytes(t.items.toOpenArray(t.pos, t.items.high))

method writeBlock*(
    t: MemoryTape, data: openArray[byte]
) {.gcsafe, raises: [CatchableError].} =
  ## Writes at the head, dropping what follows. Raises `TapeFullError` if the
  ## block does not fit and `TapeProtectedError` when the tape is write protected.
  t.checkWritable()
  let kept = t.bytesBeforeHead()
  if t.capacity >= 0 and data.len > t.capacity - kept:
    t.refusedBlock = true
    t.writeRun.refuseBlock(0)
    raise newException(TapeFullError, t.name & ": tape is full (end of medium)")
  t.items.setLen t.pos
  t.items.add dataBlock(data)
  t.used = kept + data.len
  t.refusedBlock = false
  inc t.pos
  t.writeRun.acceptBlock()

method writeTapeMarks*(
    t: MemoryTape, count: Positive
) {.gcsafe, raises: [CatchableError].} =
  ## Writes at the head, dropping what follows. Marks use no data capacity.
  ## Raises `TapeProtectedError` when the tape is write protected.
  t.checkWritable()
  t.used = t.bytesBeforeHead()
  t.items.setLen t.pos
  for _ in 1 .. count:
    t.items.add tapeMark()
    inc t.pos
  t.refusedBlock = false
  t.writeRun = TapeWriteRun(mark: t.pos)

method rewind*(t: MemoryTape) {.gcsafe, raises: [CatchableError].} =
  ## Moves to BOT.
  t.writeRun = TapeWriteRun()
  t.pos = 0

method spaceToEndOfData*(t: MemoryTape) {.gcsafe, raises: [CatchableError].} =
  ## Positions the head after the last block or tape mark.
  t.writeRun = TapeWriteRun()
  t.pos = t.items.len

method spaceFiles*(t: MemoryTape, count: int) {.gcsafe, raises: [CatchableError].} =
  ## Raises `IOError` when the tape ends first.
  t.writeRun = TapeWriteRun()
  t.clampHead()
  if count > 0:
    var left = count
    while left > 0:
      if t.pos >= t.items.len:
        raise newException(TapeEndError, t.name & ": end of data while spacing forward")
      if t.items[t.pos].kind == tiMark:
        dec left
      inc t.pos
  elif count < 0:
    var left = count
    while left < 0:
      if t.pos == 0:
        raise newException(
          TapeEndError, t.name & ": beginning of tape while spacing backward"
        )
      dec t.pos
      if t.items[t.pos].kind == tiMark:
        inc left

method position*(t: MemoryTape): int64 {.gcsafe, raises: [CatchableError].} =
  ## Returns the index of the next item, counting both blocks and marks.
  t.clampHead()
  result = t.pos

method status*(t: MemoryTape): TapeStatus {.gcsafe, raises: [CatchableError].} =
  ## The head's position. `atEndOfMedium` marks exhausted capacity or a refused block.
  t.clampHead()
  result = TapeStatus(
    atBeginning: t.pos == 0,
    atEndOfData: t.pos >= t.items.len,
    writeProtected: t.writeProtected,
    fileNumber: 0,
    blockNumber: 0,
  )
  for i in 0 ..< t.pos:
    if t.items[i].kind == tiMark:
      inc result.fileNumber
      result.blockNumber = 0
    else:
      inc result.blockNumber
  result.atTapeMark = t.pos > 0 and t.items[t.pos - 1].kind == tiMark
  result.atEndOfMedium = t.refusedBlock or (t.capacity >= 0 and t.used >= t.capacity)
