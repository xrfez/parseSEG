## Windows tape drives through the Win32 tape API (`\\.\TAPE0`).
##
## Each `ReadFile`/`WriteFile` transfers one tape block (the drive should be
## in variable-block mode, block size 0). Tape marks surface as
## `ERROR_FILEMARK_DETECTED`, blank tape as `ERROR_NO_DATA_DETECTED`.
## Positioning, boundary errors and position reporting are untried on a physical drive.
##
## A drive reports a reset or a changed tape once, to whichever call comes next, and the head
## can then stand at the beginning of the tape. Once any call has taken that report, writes
## raise `IOError` before anything reaches the drive. `rewind`, `spaceToEndOfData` or
## `proveAppendPoint` ends the refusal when it succeeds, and so does opening the drive anew.
## Reading, `spaceFiles`, `position` and `status` do not end it.

when defined(windows):
  import std/winlean
elif not declared(Win32TapeFake):
  {.error: "tape_windows is only available on Windows".}

import std/[importutils, os]
import ./[tapedevice, records]
import ../private/tapewritestate

privateAccess(TapeDevice)

const
  ErrorMoreData = 234'i32
  ErrorEndOfMedia = 1100'i32
  ErrorFilemarkDetected = 1101'i32
  ErrorBeginningOfMedia = 1102'i32
  ErrorSetmarkDetected = 1103'i32
  ErrorNoDataDetected = 1104'i32
  ErrorMediaChanged = 1110'i32
  ErrorBusReset = 1111'i32
  ErrorNoMediaInDrive = 1112'i32
  ErrorEomOverflow = 1129'i32
  ErrorWriteProtect = 19'i32
  LostPositionErrors = [ErrorMediaChanged, ErrorBusReset, ErrorNoMediaInDrive]
  TapeRewind = 0'i32
  TapeSpaceEndOfData = 4'i32
  TapeSpaceFilemarks = 6'i32
  TapeAbsolutePosition = 0'i32
  TapeLogicalPosition = 1'i32
  TapeFilemarks = 1'i32
  GetTapeMediaInformation = 0'i32

type TapeGetMediaParameters {.pure.} = object
  capacity, remaining: int64
  blockSize, partitionCount: int32
  writeProtected: uint8

when defined(windows):
  proc writeTapemark(
    h: Handle, kind, count: DWORD, immediate: WINBOOL
  ): DWORD {.stdcall, dynlib: "kernel32", importc: "WriteTapemark".}

  proc setTapePosition(
    h: Handle, mode, partition, offsetLow, offsetHigh: DWORD, immediate: WINBOOL
  ): DWORD {.stdcall, dynlib: "kernel32", importc: "SetTapePosition".}

  proc getTapePosition(
    h: Handle, kind: DWORD, partition, offsetLow, offsetHigh: ptr DWORD
  ): DWORD {.stdcall, dynlib: "kernel32", importc: "GetTapePosition".}

  proc getTapeStatus(
    h: Handle
  ): DWORD {.stdcall, dynlib: "kernel32", importc: "GetTapeStatus".}

  proc getTapeParameters(
    h: Handle, op: DWORD, size: ptr DWORD, info: pointer
  ): DWORD {.stdcall, dynlib: "kernel32", importc: "GetTapeParameters".}

type WindowsTape* = ref object of TapeDevice
  ## A Win32 tape handle and the file number tracked since its last successful rewind.
  h: Handle
  fileNumber: int = -1
  positionStatus: DWORD ## Win32 status code describing the most recent position.

proc noteLoss(t: WindowsTape, code: DWORD) =
  # The drive reports a loss once, so the call that takes the report has to remember it.
  if code in LostPositionErrors:
    t.positionLost = true

proc checkPlace(t: WindowsTape) =
  if t.positionLost:
    raise newException(IOError, t.name & ": " & LostPositionRefusal)

proc check(t: WindowsTape, code: DWORD, what: string) =
  t.positionStatus = code
  if code != 0:
    t.noteLoss(code)
    t.writeRun = TapeWriteRun()
    t.fileNumber = -1
    raiseOSError(OSErrorCode(code), t.name & ": " & what)

proc moveFileNumber(t: WindowsTape, count: int) =
  if t.fileNumber >= 0:
    # A drive can move without giving us enough information to verify the count.
    if count >= -t.fileNumber and count <= high(int) - t.fileNumber:
      t.fileNumber += count
    else:
      t.fileNumber = -1

proc openWindowsTape*(path = r"\\.\TAPE0", write = false): WindowsTape =
  ## Opens a tape drive. A write open on protected media raises `TapeProtectedError`.
  ## Other open failures raise `OSError`.
  let access =
    if write:
      GENERIC_READ or GENERIC_WRITE
    else:
      GENERIC_READ
  let h = createFileW(newWideCString(path), access, 0, nil, OPEN_EXISTING, 0, 0)
  if h == INVALID_HANDLE_VALUE:
    let code = getLastError()
    if write and code == ErrorWriteProtect:
      raise newException(TapeProtectedError, path & ": tape is write protected")
    raiseOSError(OSErrorCode(code), "cannot open tape device " & path)
  WindowsTape(h: h, name: path)

method readBlock*(
    t: WindowsTape, buf: var openArray[byte], n: var int
): RecordKind {.gcsafe, raises: [CatchableError].} =
  ## Reads one block. Raises `IOError` for a block larger than `buf` and `OSError` for a
  ## drive failure.
  t.writeRun = TapeWriteRun()
  var got = 0'i32
  let ok = readFile(
    t.h,
    if buf.len > 0:
      addr buf[0]
    else:
      nil,
    int32(buf.len),
    addr got,
    nil,
  )
  t.positionStatus =
    if ok != 0:
      0'i32
    else:
      getLastError()
  n = 0
  case t.positionStatus
  of 0:
    # A successful zero-byte read is a tape mark too.
    n = int(max(got, 0))
    result = if n > 0: rkData else: rkTapeMark
  of ErrorFilemarkDetected, ErrorSetmarkDetected:
    result = rkTapeMark
  of ErrorNoDataDetected, ErrorEndOfMedia:
    t.fileNumber = -1
    result = rkEndOfData
  of ErrorMoreData:
    t.fileNumber = -1
    raise newException(
      IOError, t.name & ": block exceeds the " & $buf.len & "-byte read buffer"
    )
  else:
    t.check(t.positionStatus, "read")
  if result == rkTapeMark:
    t.positionStatus = ErrorFilemarkDetected
    t.moveFileNumber(1)

proc checkWrite(t: WindowsTape, code: DWORD, what: string, marks = 0) =
  ## `marks`: the number of marks `code` is the result for, zero for a block.
  case code
  of ErrorEndOfMedia, ErrorEomOverflow:
    if marks > 0:
      t.writeRun.refuseMarks(marks)
    else:
      t.writeRun.refuseBlock(1)
    t.fileNumber = -1
    t.positionStatus = code
    raise newException(TapeFullError, t.name & ": tape is full (end of medium)")
  of ErrorWriteProtect:
    t.writeRun = TapeWriteRun()
    t.fileNumber = -1
    t.positionStatus = code
    raise newException(TapeProtectedError, t.name & ": tape is write protected")
  else:
    t.check(code, what)

method writeBlock*(
    t: WindowsTape, data: openArray[byte]
) {.gcsafe, raises: [CatchableError].} =
  ## Writes one block. Raises `TapeFullError` on the early warning or physical overflow.
  ## The warning can accompany a block the drive has already written. Raises `IOError` and
  ## writes nothing while the drive's position is lost.
  t.checkPlace()
  var n = 0'i32
  if writeFile(
    t.h,
    if data.len > 0:
      addr data[0]
    else:
      nil,
    int32(data.len),
    addr n,
    nil,
  ) == 0:
    t.checkWrite(getLastError(), "write")
  if n != data.len:
    t.writeRun = TapeWriteRun()
    t.fileNumber = -1
    t.positionStatus = 0
    raise newException(
      IOError, t.name & ": short write (" & $n & " of " & $data.len & " bytes)"
    )
  t.positionStatus = 0
  t.writeRun.acceptBlock()

proc queryPosition(t: WindowsTape, at: var int64): DWORD =
  ## Sets `at` to the logical position on success. Leaves the tracked state alone.
  var partition, low, high: DWORD
  result =
    getTapePosition(t.h, TapeLogicalPosition, addr partition, addr low, addr high)
  if result == 0:
    at = (int64(high) shl 32) or int64(cast[uint32](low))

method writeTapeMarks*(
    t: WindowsTape, count: Positive
) {.gcsafe, raises: [CatchableError].} =
  ## Writes `count` tape marks and reports the same media errors as `writeBlock`.
  ## The warning can accompany marks the drive has already written. Raises `OSError` if the
  ## drive reports a reset or another tape after the marks. Raises `IOError` and writes
  ## nothing while the drive's position is lost.
  t.checkPlace()
  t.checkWrite(
    writeTapemark(t.h, TapeFilemarks, DWORD(count), 0), "WriteTapemark", count
  )
  t.moveFileNumber(count)
  t.positionStatus = ErrorFilemarkDetected
  # A drive without a logical position still counts marks, so another failure is ignored.
  var at = -1'i64
  let code = t.queryPosition(at)
  if code in LostPositionErrors:
    t.check(code, "GetTapePosition after WriteTapemark")
  t.writeRun.acceptMark(at)

method rewind*(t: WindowsTape) {.gcsafe, raises: [CatchableError].} =
  ## Rewinds to BOT. Raises `OSError` on failure.
  t.writeRun = TapeWriteRun()
  t.check(setTapePosition(t.h, TapeRewind, 0, 0, 0, 0), "rewind")
  t.positionLost = false
  t.fileNumber = 0

method spaceToEndOfData*(t: WindowsTape) {.gcsafe, raises: [CatchableError].} =
  ## Positions at recorded end of data with `SetTapePosition(TAPE_SPACE_END_OF_DATA)`.
  t.writeRun = TapeWriteRun()
  t.check(setTapePosition(t.h, TapeSpaceEndOfData, 0, 0, 0, 0), "space to end of data")
  t.positionLost = false
  t.fileNumber = -1
  t.positionStatus = ErrorNoDataDetected

method spaceFiles*(t: WindowsTape, count: int) {.gcsafe, raises: [CatchableError].} =
  ## Spaces over tape marks. Raises `TapeEndError` where the recorded data or the tape ends
  ## first, and `OSError` on another failure.
  t.writeRun = TapeWriteRun()
  if count != 0:
    # The two halves of the 64-bit count, as bit patterns: `DWORD` is int32
    # here, and a range conversion raised RangeDefect on a backward space
    # (the low half of a small negative count is 0x8000_0000 or more).
    let c = int64(count)
    let code = setTapePosition(
      t.h,
      TapeSpaceFilemarks,
      0,
      cast[DWORD](uint32(c and 0xFFFF_FFFF)),
      cast[DWORD](uint32((c shr 32) and 0xFFFF_FFFF)),
      0,
    )
    case code
    of ErrorNoDataDetected, ErrorBeginningOfMedia:
      t.positionStatus = code
      t.fileNumber = -1
      let boundary =
        if code == ErrorNoDataDetected: "end of data" else: "beginning of tape"
      raise newException(
        TapeEndError, t.name & ": " & boundary & " while spacing filemarks"
      )
    else:
      t.check(code, "space filemarks")
      t.moveFileNumber(count)
      if count > 0:
        t.positionStatus = ErrorFilemarkDetected

method position*(t: WindowsTape): int64 {.gcsafe, raises: [CatchableError].} =
  ## Queries the logical position. A failed query forgets the file number and raises
  ## `OSError`. A position outside the signed 64-bit range raises `IOError`.
  result = 0
  let code = t.queryPosition(result)
  if code != 0:
    t.check(code, "GetTapePosition")
  if result < 0:
    raise newException(IOError, t.name & ": the logical tape position exceeds int64")

method status*(t: WindowsTape): TapeStatus {.gcsafe, raises: [CatchableError].} =
  ## Queries absolute tape position for BOT and returns the tracked file number, or -1 if unknown.
  ## Does not raise when a query reports a reset or another tape. Later writes are then refused.
  let s = getTapeStatus(t.h)
  var info = TapeGetMediaParameters()
  var size = DWORD(sizeof(info))
  let mediaCode = getTapeParameters(t.h, GetTapeMediaInformation, addr size, addr info)
  var partition, offsetLow, offsetHigh: DWORD
  let positionCode = getTapePosition(
    t.h, TapeAbsolutePosition, addr partition, addr offsetLow, addr offsetHigh
  )
  let online = s == 0 or s == ErrorWriteProtect
  for code in [s, mediaCode, positionCode]:
    t.noteLoss(code)
  if not online or mediaCode in LostPositionErrors or positionCode in LostPositionErrors:
    t.writeRun = TapeWriteRun()
    t.fileNumber = -1
    t.positionStatus = 0
  TapeStatus(
    fileNumber: t.fileNumber,
    online: online,
    writeProtected:
      s == ErrorWriteProtect or (mediaCode == 0 and info.writeProtected != 0),
    atBeginning: positionCode == 0 and (offsetLow or offsetHigh) == 0,
    atTapeMark: t.positionStatus == ErrorFilemarkDetected,
    atEndOfData: t.positionStatus == ErrorNoDataDetected,
    atEndOfMedium: t.positionStatus in [ErrorEndOfMedia, ErrorEomOverflow],
  )

method close*(t: WindowsTape) {.gcsafe, raises: [CatchableError].} =
  ## Closes the drive without rewinding.
  t.writeRun = TapeWriteRun()
  if t.h != INVALID_HANDLE_VALUE:
    discard closeHandle(t.h)
    t.h = INVALID_HANDLE_VALUE
