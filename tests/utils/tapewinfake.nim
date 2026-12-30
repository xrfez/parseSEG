## Exercises the Windows tape methods with scripted Win32 results on a POSIX host.
## Removing the two named boundary statuses fails the typed-error assertions.
## With the count updates removed the rewind, mark and movement assertions fail.
## Ignoring query errors or either position word gives incorrect BOT or a stale count.
## `scriptLoss` lets one call take a drive's report of a lost position, as a drive gives it:
## once, with the head at the beginning of the tape and the call itself not carried out.

import std/[assertions, widestrs]
from std/posix import errno
import parseSEG/io/[tapedevice, tapeappend, records]

const
  Win32TapeFake = true
  INVALID_HANDLE_VALUE = -1
  GENERIC_READ = 1'i32
  GENERIC_WRITE = 2'i32
  OPEN_EXISTING = 3'i32

type
  Handle = int
  DWORD = int32
  WINBOOL = int32
  FakeCall = enum
    fcStatus
    fcMedia
    fcPosition
    fcMove
    fcRead
    fcWrite
    fcMark

var positionMethod, positionError, statusError, readError, writeError, markError: DWORD
var openError, lastError: DWORD
var mediaError, positionQueryError, positionType, blockLow, blockHigh: DWORD
var medium {.threadvar.}: MemoryTape
var resetAfterBack: bool
var recoveryMotion {.threadvar.}: string
var partialMarks: int
var marksBeforeFull = -1
  ## Good marks before the scripted `markError`. -1: `markError` holds.
var queryErrorAfterMark: DWORD
var offset: int64
var readSize: int32
var writeSize = -1'i32
var lossCode: DWORD ## The lost position still to be reported, zero for none.
var lossCall: FakeCall ## The call that takes the report.
var callCount: array[FakeCall, int]

proc scriptLoss(code: DWORD, call: FakeCall) =
  lossCode = code
  lossCall = call

proc takeLoss(call: FakeCall): DWORD =
  ## Counts `call` and hands it the scripted report, if it is the one to take it.
  inc callCount[call]
  result = 0
  if lossCode != 0 and call == lossCall:
    result = lossCode
    lossCode = 0
    lastError = result
    if medium != nil:
      medium.pos = 0

proc createFileW(
    path: WideCString,
    access, share: DWORD,
    security: pointer,
    disposition, flags: DWORD,
    templateFile: Handle,
): Handle =
  lastError = openError
  errno = openError
  if openError == 0: 1 else: INVALID_HANDLE_VALUE

proc closeHandle(h: Handle): WINBOOL =
  1

proc getLastError(): DWORD =
  lastError

proc readFile(
    h: Handle, buf: pointer, len: DWORD, got: ptr DWORD, overlapped: pointer
): WINBOOL =
  got[] = 0
  if takeLoss(fcRead) != 0:
    return 0
  if medium != nil:
    var n: int
    let item =
      medium.readBlock(cast[ptr UncheckedArray[byte]](buf).toOpenArray(0, len - 1), n)
    readSize = int32(n)
    readError =
      case item
      of rkData: 0
      of rkTapeMark: 1101
      of rkEndOfData: 1104
  lastError = readError
  got[] = readSize
  WINBOOL(readError == 0)

proc writeFile(
    h: Handle, buf: pointer, len: DWORD, written: ptr DWORD, overlapped: pointer
): WINBOOL =
  written[] = 0
  if takeLoss(fcWrite) != 0:
    return 0
  written[] = if writeSize == -1: len else: writeSize
  lastError = writeError
  errno = writeError
  if medium != nil and written[] == len:
    medium.writeBlock(cast[ptr UncheckedArray[byte]](buf).toOpenArray(0, len - 1))
  WINBOOL(writeError == 0)

proc writeTapemark(h: Handle, kind, count: DWORD, immediate: WINBOOL): DWORD =
  let loss = takeLoss(fcMark)
  if loss != 0:
    return loss
  result = if marksBeforeFull > 0: 0'i32 else: markError
  if marksBeforeFull > 0:
    dec marksBeforeFull
  if medium != nil:
    if result == 0:
      medium.writeTapeMarks(count)
    elif partialMarks > 0:
      medium.writeTapeMarks(partialMarks)
  if queryErrorAfterMark != 0:
    positionQueryError = queryErrorAfterMark

proc getTapeStatus(h: Handle): DWORD =
  result = takeLoss(fcStatus)
  if result == 0:
    result = statusError

proc getTapeParameters(h: Handle, op: DWORD, size: ptr DWORD, info: pointer): DWORD =
  result = takeLoss(fcMedia)
  if result == 0:
    result = mediaError

proc getTapePosition(h: Handle, kind: DWORD, partition, low, high: ptr DWORD): DWORD =
  let loss = takeLoss(fcPosition)
  if loss != 0:
    return loss
  positionType = kind
  partition[] = 7
  if medium != nil:
    # Even plausible output words cannot authorize a write on a failed query.
    low[] = DWORD(medium.pos)
    high[] = 0
  elif positionQueryError == 0:
    low[] = blockLow
    high[] = blockHigh
  positionQueryError

proc setTapePosition(
    h: Handle, mode, partition, offsetLow, offsetHigh: DWORD, immediate: WINBOOL
): DWORD =
  doAssert partition == 0 and immediate == 0
  let loss = takeLoss(fcMove)
  if loss != 0:
    return loss
  positionMethod = mode
  offset = (int64(offsetHigh) shl 32) or int64(cast[uint32](offsetLow))
  if medium != nil:
    case mode
    of 0:
      medium.rewind()
    of 4:
      medium.spaceToEndOfData()
      if recoveryMotion == "windowsMovedEnd":
        dec medium.pos
    of 6:
      try:
        case recoveryMotion
        of "windowsStalledBack":
          recoveryMotion = ""
        of "windowsMissedMark":
          if offset < 0:
            medium.rewind()
          else:
            medium.spaceFiles(int(offset))
        of "windowsStalledForward":
          if offset < 0:
            medium.spaceFiles(int(offset))
        else:
          medium.spaceFiles(int(offset))
        if offset < 0 and resetAfterBack:
          positionQueryError = 1111
      except TapeEndError:
        return if offset < 0: 1102 else: 1104
    else:
      doAssert false, "unexpected Win32 motion"
  result = positionError

include ../../src/parseSEG/io/tape_windows

proc testWindowsTapeJump*() =
  ## Checks the end-of-data move through TapeDevice dispatch.
  let tape: TapeDevice = openWindowsTape()
  tape.spaceToEndOfData()
  doAssert positionMethod == 4 and offset == 0,
    "Windows EOD must use TAPE_SPACE_END_OF_DATA"
  doAssert tape.status.atEndOfData, "Windows status must report EOD after the jump"
  tape.close()

proc testWindowsTapeEnds*() =
  ## Checks Win32 spacing errors through TapeDevice dispatch.
  let tape: TapeDevice = openWindowsTape()
  positionError = 1104 # ERROR_NO_DATA_DETECTED
  doAssertRaises TapeEndError:
    tape.spaceFiles 1
  doAssert tape.status.atEndOfData,
    "Windows status must report EOD after the failed skip"
  positionError = 1102 # ERROR_BEGINNING_OF_MEDIA
  doAssertRaises TapeEndError:
    tape.spaceFiles -1
  positionError = 1104 # A blank tape can report no data in either direction.
  doAssertRaises TapeEndError:
    tape.spaceFiles -1
  for code in [1100'i32, 1117'i32]: # ERROR_END_OF_MEDIA and ERROR_IO_DEVICE
    positionError = code
    try:
      tape.spaceFiles 1
      doAssert false, "Windows skip must propagate unrelated Win32 errors"
    except OSError as err:
      doAssert err.errorCode == code, "Windows skip must preserve the Win32 error code"
    except TapeEndError:
      doAssert false, "Windows skip misclassified an unrelated Win32 error"
  positionError = 0
  tape.spaceFiles -2
  doAssert positionMethod == 6 and offset == -2,
    "Windows must space again after an error"
  doAssert not tape.status.atEndOfData,
    "Windows spacing must clear the previous EOD status"
  tape.close()

proc testWindowsTapeCount*() =
  ## Exercises every operation that can change the Windows file number.
  let tape: TapeDevice = openWindowsTape()
  var buf: array[8, byte]
  var n: int

  doAssert tape.status.fileNumber == -1, "opening does not establish a file number"
  doAssert tape.status.atBeginning, "the drive can report BOT before rewind"
  tape.spaceFiles 2
  doAssert tape.status.fileNumber == -1,
    "successful spacing cannot turn an unknown count into one"
  doAssert tape.readBlock(buf, n) == rkTapeMark and tape.status.fileNumber == -1,
    "reading a mark must preserve an unknown count"

  tape.rewind()
  doAssert tape.status.fileNumber == 0, "rewind must establish file number zero"
  doAssert tape.status.atBeginning and positionType == 0,
    "BOT needs an absolute position query"
  blockHigh = 1
  doAssert not tape.status.atBeginning, "BOT must check the high position word"
  blockHigh = 0
  blockLow = 1
  doAssert not tape.status.atBeginning, "BOT must check the low position word"
  positionQueryError = 1 # ERROR_INVALID_FUNCTION
  doAssert not tape.status.atBeginning,
    "an unsuccessful position query cannot report BOT"
  doAssert tape.status.fileNumber == 0,
    "a drive can count marks without an absolute query"
  positionQueryError = 0

  tape.spaceFiles 3
  doAssert tape.status.fileNumber == 3 and tape.status.atTapeMark,
    "forward spacing adds marks"
  tape.spaceFiles 0
  doAssert tape.status.fileNumber == 3 and tape.status.atTapeMark,
    "a zero skip preserves status"
  tape.spaceFiles -2
  doAssert tape.status.fileNumber == 1 and not tape.status.atTapeMark,
    "backward spacing subtracts"
  readError = 1101 # ERROR_FILEMARK_DETECTED
  doAssert tape.readBlock(buf, n) == rkTapeMark and tape.status.fileNumber == 2,
    "a filemark read advances the count"
  readError = 1103 # ERROR_SETMARK_DETECTED
  doAssert tape.readBlock(buf, n) == rkTapeMark and tape.status.fileNumber == 3,
    "a setmark read advances the count"
  readError = 0
  doAssert tape.readBlock(buf, n) == rkTapeMark and tape.status.fileNumber == 4,
    "a zero-byte mark read advances the count"
  readSize = 1
  doAssert tape.readBlock(buf, n) == rkData and tape.status.fileNumber == 4,
    "a data read preserves the count"
  readSize = 0
  tape.writeBlock([1'u8])
  doAssert tape.status.fileNumber == 4, "a data write preserves the count"
  tape.writeTapeMarks 2
  doAssert tape.status.fileNumber == 6 and tape.status.atTapeMark,
    "writing marks advances the count"

  tape.spaceToEndOfData()
  doAssert tape.status.fileNumber == -1 and tape.status.atEndOfData,
    "an EOD jump forgets the count"
  tape.rewind()
  doAssert tape.status.fileNumber == 0 and not tape.status.atEndOfData,
    "rewind recovers after EOD"

  positionError = 1102
  doAssertRaises TapeEndError:
    tape.spaceFiles -1
  doAssert tape.status.fileNumber == -1, "a boundary skip invalidates the count"
  positionError = 0
  tape.spaceFiles 1
  doAssert tape.status.fileNumber == -1,
    "a move after an error still has unknown file number"

  tape.rewind()
  positionError = 1117 # ERROR_IO_DEVICE
  doAssertRaises OSError:
    tape.spaceFiles 1
  doAssert tape.status.fileNumber == -1, "a failed movement invalidates the count"
  positionError = 0

  for code in [1104'i32, 1100'i32]:
    tape.rewind()
    readError = code
    doAssert tape.readBlock(buf, n) == rkEndOfData and tape.status.fileNumber == -1,
      "an EOD or EOM read invalidates the count"
    doAssert tape.status.atEndOfData == (code == 1104) and
      tape.status.atEndOfMedium == (code == 1100),
      "only a no-data read is the end of the data"
  tape.rewind()
  readError = 234 # ERROR_MORE_DATA
  doAssertRaises IOError:
    discard tape.readBlock(buf, n)
  doAssert tape.status.fileNumber == -1, "a short read buffer invalidates the count"
  tape.rewind()
  readError = 1110 # ERROR_MEDIA_CHANGED
  doAssertRaises OSError:
    discard tape.readBlock(buf, n)
  doAssert tape.status.fileNumber == -1, "a failed read invalidates the count"
  readError = 0

  tape.rewind()
  writeError = 1117
  doAssertRaises OSError:
    tape.writeBlock([1'u8])
  doAssert tape.status.fileNumber == -1, "a failed write invalidates the count"
  writeError = 0
  tape.rewind()
  writeSize = 0
  doAssertRaises IOError:
    tape.writeBlock([1'u8])
  doAssert tape.status.fileNumber == -1, "a short write invalidates the count"
  writeSize = -1
  tape.rewind()
  markError = 1117
  doAssertRaises OSError:
    tape.writeTapeMarks 1
  doAssert tape.status.fileNumber == -1, "a failed mark write invalidates the count"
  markError = 0

  for code in [1110'i32, 1111'i32, 1112'i32]: # Changed tape, reset, no tape
    tape.rewind()
    statusError = code
    doAssert tape.status.fileNumber == -1, "GetTapeStatus must invalidate the count"
    statusError = 0
    tape.rewind()
    mediaError = code
    doAssert tape.status.fileNumber == -1, "GetTapeParameters must invalidate the count"
    mediaError = 0
    tape.rewind()
    positionQueryError = code
    doAssert tape.status.fileNumber == -1, "GetTapePosition must invalidate the count"
    positionQueryError = 0
  tape.rewind()
  statusError = 19 # ERROR_WRITE_PROTECT
  doAssert tape.status.fileNumber == 0, "write protection preserves the count"
  statusError = 0

  tape.rewind()
  tape.spaceFiles -2
  doAssert tape.status.fileNumber == -1,
    "inconsistent backward spacing invalidates the count"
  tape.rewind()
  tape.spaceFiles high(int)
  tape.spaceFiles 1
  doAssert tape.status.fileNumber == -1, "a count that would overflow becomes unknown"
  blockLow = 0
  tape.close()

proc testWindowsAppend*() =
  ## Dropping GetTapePosition errors loses a bus reset on the last backspace.
  let tape: TapeDevice = openWindowsTape()
  defer:
    tape.close()
  let a = dataBlock([1'u8])
  let mark = tapeMark()
  medium = newMemoryTape(@[a, mark, a, mark, mark])
  let point = tape.findAppendPoint()
  doAssert point.sectionNumber == -1 and point.blocks == @[a.data]
  resetAfterBack = true
  try:
    tape.proveAppendPoint(point)
    doAssert false, "bus reset accepted"
  except IOError as err:
    doAssert err.msg == "The tape is not where it was left. Nothing was written."
  doAssert medium.pos == 4 and positionQueryError == 1111
  resetAfterBack = false
  positionQueryError = 0
  tape.proveAppendPoint(point)
  doAssert medium.pos == 4
  medium = nil
  readError = 0
  readSize = 0
  blockLow = low(int32)
  blockHigh = 1
  doAssert tape.position() == 0x1_8000_0000'i64 and positionType == 1,
    "logical low/high words"
  blockHigh = -1
  try:
    discard tape.position()
    doAssert false, "negative logical position accepted"
  except IOError:
    discard
  blockLow = 0
  blockHigh = 0
  for code in [1'i32, 1111'i32]:
    tape.rewind()
    positionQueryError = code
    doAssertRaises OSError:
      discard tape.position()
    positionQueryError = 0
    doAssert tape.status().fileNumber == -1,
      "logical position error kept the file number"

proc testWindowsTapeWriteErrors*(which: string) =
  ## Exercises the Win32 errors and a write that succeeds despite the warning.
  let path = "Windows test drive"
  let tape: TapeDevice = openWindowsTape(path, write = true)
  defer:
    openError = 0
    writeError = 0
    writeSize = -1
    markError = 0

  case which
  of "windowsOpen":
    openError = 19 # ERROR_WRITE_PROTECT
    doAssertRaises TapeProtectedError:
      discard openWindowsTape(path, write = true)
    doAssertRaises OSError:
      discard openWindowsTape(path)
    openError = 5 # ERROR_ACCESS_DENIED
    doAssertRaises OSError:
      discard openWindowsTape(path, write = true)
  of "windowsData":
    # The early warning can accompany all bytes transferred. Overflow leaves bytes unwritten.
    writeError = 1100
    doAssertRaises TapeFullError:
      tape.writeBlock([1'u8])
    doAssert tape.status.atEndOfMedium
    writeError = 1129
    writeSize = 0
    doAssertRaises TapeFullError:
      tape.writeBlock([2'u8])
    doAssert tape.status.atEndOfMedium
    writeError = 19
    doAssertRaises TapeProtectedError:
      tape.writeBlock([3'u8])
    writeError = 1117
    doAssertRaises OSError:
      tape.writeBlock([4'u8])
    writeError = 0
    doAssertRaises IOError:
      tape.writeBlock([4'u8])
    writeSize = -1
    tape.writeBlock([4'u8])
    doAssert not tape.status.atEndOfMedium
  of "windowsMarks":
    for code in [1100'i32, 1129'i32]:
      markError = code
      doAssertRaises TapeFullError:
        tape.writeTapeMarks(1)
    markError = 19
    doAssertRaises TapeProtectedError:
      tape.writeTapeMarks(1)
    markError = 1117
    doAssertRaises OSError:
      tape.writeTapeMarks(1)
    markError = 0
    tape.writeTapeMarks(1)
  else:
    doAssert false, which

const FailedMarkCases = [
  "windowsRecovery", "windowsMarkLanded", "windowsBothMarksLanded", "windowsMarkMissing"
]

proc testWindowsTapeRecovery*(which: string) =
  ## Runs recovery after a transferred block warning or a mark write that failed.
  ## Forgetting that the failed write was a mark cuts away the second whole file.
  medium = newMemoryTape()
  let tape: TapeDevice = openWindowsTape("Windows recovery", write = true)
  defer:
    medium = nil
    markError = 0
    partialMarks = 0
    positionError = 0
    recoveryMotion = ""
    writeError = 0
  tape.writeBlock([1'u8])
  tape.writeTapeMarks(1)
  tape.writeBlock([2'u8])
  if which == "windowsBlockRecovery":
    writeError = ErrorEndOfMedia
    doAssertRaises TapeFullError:
      tape.writeBlock([3'u8])
    writeError = 0
  elif which in FailedMarkCases:
    # Requested marks, marks that reached the tape and the error for each case.
    let (count, landed, code) =
      case which
      of "windowsRecovery":
        (2, 1, ErrorEndOfMedia)
      of "windowsMarkLanded":
        (1, 1, ErrorEndOfMedia)
      of "windowsBothMarksLanded":
        (2, 2, ErrorEndOfMedia)
      else:
        (1, 0, ErrorEomOverflow)
    markError = code
    partialMarks = landed
    doAssertRaises TapeFullError:
      tape.writeTapeMarks(count)
  else:
    writeError = ErrorEndOfMedia
    doAssertRaises TapeFullError:
      tape.writeBlock([3'u8])
    writeError = 0
  markError = 0
  partialMarks = 0

  if which in ["windowsRecovery", "windowsMarkLanded", "windowsBothMarksLanded"]:
    # A third mark would fail here: with both on the tape there is nothing left to write.
    if which == "windowsBothMarksLanded":
      markError = ErrorEomOverflow
    endAfterLastFile(tape)
    doAssert medium.position == 5 and medium.len == 5,
      "the second whole file was dropped"
    doAssert medium[2].data == @[2'u8] and medium[3].kind == tiMark and
      medium[4].kind == tiMark
    doAssertRaises IOError:
      endAfterLastFile(tape)
    doAssert medium.len == 5
  elif which in ["windowsMarkMissing", "windowsBlockRecovery"]:
    endAfterLastFile(tape)
    doAssert medium.position == 3 and medium.len == 3 and medium[2].kind == tiMark
  elif which == "windowsRecoveryFailure":
    positionError = 1117
    doAssertRaises OSError:
      endAfterLastFile(tape)
    doAssert medium.len == 4 and medium[2].data == @[2'u8]
  else:
    recoveryMotion = which
    let message =
      case which
      of "windowsMovedEnd":
        "the end of recorded tape moved"
      of "windowsStalledBack":
        "the tape did not move backward"
      of "windowsMissedMark":
        "the head missed the last written tape mark"
      of "windowsStalledForward":
        "the head missed the position after the last mark"
      else:
        raiseAssert which
    try:
      endAfterLastFile(tape)
      doAssert false, "an unverified position permitted a closing mark"
    except IOError as err:
      doAssert err.msg == "Windows recovery: " & message
    doAssert medium.len == 4 and medium[2].data == @[2'u8]

proc testWindowsBoundaryRecovery*() =
  ## Closing at the current mark needs no repositioning.
  medium = newMemoryTape()
  defer:
    medium = nil
    writeError = 0
    writeSize = -1
    positionError = 0
  let tape: TapeDevice = openWindowsTape("Windows boundary", write = true)
  tape.writeBlock([1'u8])
  tape.writeTapeMarks(1)
  writeError = ErrorEomOverflow
  writeSize = 0
  doAssertRaises TapeFullError:
    tape.writeBlock([2'u8])
  positionError = 1117
  endAfterLastFile(tape)
  doAssert medium.position == 3 and medium.len == 3 and medium[2].kind == tiMark

proc testWindowsMarkRecovery*(which: string) =
  ## A failed mark with no block before it, and one with no known mark before its file.
  ## Without the boundary check a third mark is written. Without the known-mark check the
  ## first file is taken for one that lies behind a mark of this run.
  medium = newMemoryTape()
  let tape: TapeDevice = openWindowsTape("Windows marks", write = true)
  defer:
    medium = nil
    markError = 0
    partialMarks = 0
  tape.writeBlock([1'u8])
  if which == "windowsSecondMark":
    tape.writeTapeMarks(1)
  markError = ErrorEndOfMedia
  partialMarks = 1
  doAssertRaises TapeFullError:
    tape.writeTapeMarks(1)
  markError = 0
  partialMarks = 0
  if which == "windowsSecondMark":
    endAfterLastFile(tape)
    doAssert medium.len == 3 and medium.position == 3,
      "the tape already had its two marks"
  else:
    try:
      endAfterLastFile(tape)
      doAssert false, "a mark was proved without a known position before its file"
    except IOError as err:
      doAssert err.msg ==
        "Windows marks: cannot tell whether the last tape mark was written, " &
        "no earlier mark has a known position"
    doAssert medium.len == 2 and medium.position == 2 and medium[0].data == @[1'u8]

proc testWindowsMixedRecovery*(which: string) =
  ## Repeated failures after the first file. Counting only the last failed write takes a
  ## landed block for a mark, or a landed mark for a block, and drops or ends the wrong file.
  medium = newMemoryTape()
  let tape: TapeDevice = openWindowsTape("Windows mixed", write = true)
  defer:
    medium = nil
    markError = 0
    partialMarks = 0
    writeError = 0
    writeSize = -1
    positionQueryError = 0

  proc failBlock(landed: bool) =
    writeError = if landed: ErrorEndOfMedia else: ErrorEomOverflow
    writeSize = if landed: -1 else: 0
    doAssertRaises TapeFullError:
      tape.writeBlock([3'u8])
    writeError = 0
    writeSize = -1

  proc failMark(landed: bool) =
    markError = if landed: ErrorEndOfMedia else: ErrorEomOverflow
    partialMarks = int(landed)
    doAssertRaises TapeFullError:
      tape.writeTapeMarks(1)
    markError = 0
    partialMarks = 0

  tape.writeBlock([1'u8])
  tape.writeTapeMarks(1)
  tape.writeBlock([2'u8])
  case which
  of "windowsRetriedMark":
    failMark(landed = true)
    failMark(landed = true)
    endAfterLastFile(tape)
    doAssert medium.len == 5 and medium[4].kind == tiMark and medium[2].data == @[2'u8]
  of "windowsNothingLanded":
    failBlock(landed = false)
    failMark(landed = false)
    endAfterLastFile(tape)
    doAssert medium.len == 3 and medium[2].kind == tiMark
  of "windowsUnreadablePosition":
    failMark(landed = true)
    positionQueryError = 1 # ERROR_INVALID_FUNCTION
    doAssertRaises OSError:
      endAfterLastFile(tape)
    doAssert medium.len == 4 and medium.position == 4,
      "an unproved mark permitted a write"
  of "windowsBlockThenMark", "windowsMarkThenBlock":
    # One item more than was accepted: the block or the mark.
    for blockLanded in [false, true]:
      let tapeBefore = medium.len
      if which == "windowsBlockThenMark":
        failBlock(blockLanded)
        failMark(not blockLanded)
      else:
        failMark(not blockLanded)
        failBlock(blockLanded)
      doAssert medium.len == tapeBefore + 1
      try:
        endAfterLastFile(tape)
        doAssert false, "recovery guessed which of two failed writes is on the tape"
      except IOError as err:
        doAssert err.msg ==
          "Windows mixed: cannot tell whether a block or a tape mark was " &
          "written last"
      doAssert medium.len == tapeBefore + 1 and medium.position == medium.len
      if not blockLanded:
        tape.writeTapeMarks(1)
        tape.writeBlock([2'u8])
  else:
    doAssert false, which

proc testWindowsFinalMark*(which: string) =
  ## The final mark itself is reported full. Trusting the error raises for a tape that is
  ## ended. Trusting the call without the position accepts a tape with no final mark.
  medium = newMemoryTape()
  let tape: TapeDevice = openWindowsTape("Windows final", write = true)
  defer:
    medium = nil
    markError = 0
    partialMarks = 0
    writeError = 0
    queryErrorAfterMark = 0
    positionQueryError = 0
  tape.writeBlock([1'u8])
  tape.writeTapeMarks(1)
  if which == "windowsFinalBehindLanded":
    tape.writeBlock([2'u8])
    markError = ErrorEndOfMedia
    partialMarks = 1
    doAssertRaises TapeFullError:
      tape.writeTapeMarks(1)
  else:
    writeError = ErrorEndOfMedia
    doAssertRaises TapeFullError:
      tape.writeBlock([2'u8])
    writeError = 0
  markError = ErrorEndOfMedia
  partialMarks = 1
  case which
  of "windowsFinalLanded", "windowsFinalBehindLanded":
    endAfterLastFile(tape)
    let ended = if which == "windowsFinalLanded": 3 else: 5
    doAssert medium.len == ended and medium.position == ended
    doAssert medium[ended - 1].kind == tiMark and medium[ended - 2].kind == tiMark
    markError = 0
    try:
      endAfterLastFile(tape)
      doAssert false, "a second call accepted an ended tape"
    except IOError as err:
      doAssert err.msg ==
        "Windows final: no completed tape file to recover after a full write"
    doAssert medium.len == ended, "a second call wrote to an ended tape"
  of "windowsFinalMissing":
    markError = ErrorEomOverflow
    partialMarks = 0
    doAssertRaises TapeFullError:
      endAfterLastFile(tape)
    doAssert medium.position == 2, "the head stands where the final mark did not fit"
  of "windowsFinalUnproved":
    queryErrorAfterMark = 1117 # ERROR_IO_DEVICE
    doAssertRaises TapeFullError:
      endAfterLastFile(tape)
  else:
    doAssert false, which

proc testWindowsMarkQuery*(which: string) =
  ## The position query after a good mark. Using `position` there forgets the file number of
  ## a drive without a logical position. Ignoring a reset lets the next write start at BOT.
  let tape: TapeDevice = openWindowsTape("Windows query", write = true)
  defer:
    positionQueryError = 0
  tape.rewind()
  tape.writeBlock([1'u8])
  if which == "windowsNoLogicalPosition":
    positionQueryError = 1 # ERROR_INVALID_FUNCTION
    tape.writeTapeMarks(1)
    doAssert tape.status.fileNumber == 1 and tape.status.atTapeMark,
      "a drive without a logical position still counts marks"
  else:
    for code in LostPositionErrors:
      positionQueryError = code
      try:
        tape.writeTapeMarks(1)
        doAssert false, "a lost position went unreported"
      except OSError as err:
        doAssert err.errorCode == code
      positionQueryError = 0
      doAssert tape.status.fileNumber == -1 and not tape.status.atTapeMark
      tape.rewind()

proc testWindowsWriterRecovery*(write: proc(sink: RecordSink)) =
  ## Lets every mark that `write` puts on the tape get a full error, once with the mark on the
  ## tape and once without. Forgetting that the failed write was a mark drops the file closed
  ## by a landed one.
  defer:
    medium = nil
    markError = 0
    partialMarks = 0
    marksBeforeFull = -1
  let whole = newMemoryTape()
  medium = whole
  let reference = newDeviceSink(openWindowsTape("Windows reference", write = true))
  reference.writeRecord([1'u8])
  reference.writeTapeMark()
  write(reference)
  var marks: seq[int] = @[]
  for i in 2 ..< whole.len:
    if whole[i].kind == tiMark:
      marks.add i
  doAssert marks.len > 0
  for n, failed in marks:
    for landed in [true, false]:
      medium = newMemoryTape()
      let tape = openWindowsTape("Windows writer", write = true)
      let sink = newDeviceSink(tape)
      sink.writeRecord([1'u8])
      sink.writeTapeMark()
      markError = if landed: ErrorEndOfMedia else: ErrorEomOverflow
      partialMarks = int(landed)
      marksBeforeFull = n
      doAssertRaises TapeFullError:
        write(sink)
      doAssert medium.len == failed + int(landed)
      markError = 0
      partialMarks = 0
      marksBeforeFull = -1
      endAfterLastFile(tape)
      # The items up to the last mark on the tape stay. One mark more ends the tape.
      let last =
        if landed:
          failed
        elif n > 0:
          marks[n - 1]
        else:
          1
      let ended =
        if landed and whole[last - 1].kind == tiMark:
          last + 1
        else:
          last + 2
      doAssert medium.len == ended and medium.position == ended,
        "a whole file was dropped"
      doAssert medium[ended - 1].kind == tiMark and medium[ended - 2].kind == tiMark
      for i in 0 .. last:
        doAssert medium[i].kind == whole[i].kind
        if whole[i].kind == tiBlock:
          doAssert medium[i].data == whole[i].data

const LostPositionRefusal =
  ": the drive was reset or its tape changed: rewind, or prove the " &
  "append position, before writing"

template expectRefusal(tape: TapeDevice, what: string, body: untyped) =
  ## `body` raises the refusal itself, not a type derived from `IOError` or a wrapper.
  let calls = callCount
  let items = medium.len
  let head = medium.pos
  try:
    body
    doAssert false, what & ": a write went out after a lost position"
  except CatchableError as err:
    doAssert err.name == "IOError" and err.msg == tape.name & LostPositionRefusal,
      what & ": " & $err.name & ": " & err.msg
  doAssert medium.len == items and medium.pos == head and callCount == calls,
    what & ": the refusal reached the drive"

proc expectRefusals(tape: TapeDevice, what: string) =
  expectRefusal(tape, what & ", block"):
    tape.writeBlock([9'u8])
  expectRefusal(tape, what & ", mark"):
    tape.writeTapeMarks(1)
  expectRefusal(tape, what & ", recovery"):
    endAfterLastFile(tape)

proc oneFileAndABlock(): TapeDevice =
  ## `[1] M [2]` with the head at its end, written through the returned device.
  medium = newMemoryTape()
  result = openWindowsTape("Windows reset", write = true)
  result.writeBlock([1'u8])
  result.writeTapeMarks(1)
  result.writeBlock([2'u8])

proc testWindowsLossTaken*(which: string) =
  ## Every call that can take the report, with each of its three codes.
  defer:
    medium = nil
  var buf: array[8, byte]
  var n = 0
  for code in LostPositionErrors:
    let tape = oneFileAndABlock()
    template expectLoss(body: untyped) =
      try:
        body
        doAssert false, which & ": the lost position was not reported"
      except OSError as err:
        doAssert err.errorCode == code

    var items = 3
    case which
    of "status", "statusMedia", "statusPosition":
      scriptLoss(
        code,
        case which
        of "status": fcStatus
        of "statusMedia": fcMedia
        else: fcPosition
        ,
      )
      let s = tape.status()
      doAssert s.fileNumber == -1 and s.online == (which != "status")
    of "position":
      scriptLoss(code, fcPosition)
      expectLoss:
        discard tape.position()
    of "read":
      scriptLoss(code, fcRead)
      expectLoss:
        discard tape.readBlock(buf, n)
    of "space":
      scriptLoss(code, fcMove)
      expectLoss:
        tape.spaceFiles(-1)
    of "rewind":
      scriptLoss(code, fcMove)
      expectLoss:
        tape.rewind()
    of "endOfData":
      scriptLoss(code, fcMove)
      expectLoss:
        tape.spaceToEndOfData()
    of "block":
      scriptLoss(code, fcWrite)
      expectLoss:
        tape.writeBlock([3'u8])
    of "mark":
      scriptLoss(code, fcMark)
      expectLoss:
        tape.writeTapeMarks(1)
    of "markQuery":
      scriptLoss(code, fcPosition)
      expectLoss:
        tape.writeTapeMarks(1)
      items = 4
    of "recovery":
      writeError = ErrorEomOverflow
      writeSize = 0
      doAssertRaises TapeFullError:
        tape.writeBlock([3'u8])
      writeError = 0
      writeSize = -1
      scriptLoss(code, fcPosition)
      expectLoss:
        endAfterLastFile(tape)
    else:
      doAssert false, which
    doAssert lossCode == 0 and medium.pos == 0 and medium.len == items
    expectRefusals(tape, which)
    doAssert medium[0].data == @[1'u8] and medium[2].data == @[2'u8]

proc testWindowsLossKept*() =
  ## Calls that do not bring the tape to a known place leave the refusal standing.
  defer:
    medium = nil
    positionError = 0
    resetAfterBack = false
    positionQueryError = 0
  let tape = oneFileAndABlock()
  var buf: array[8, byte]
  var n = 0
  scriptLoss(ErrorBusReset, fcStatus)
  discard tape.status()
  doAssert tape.readBlock(buf, n) == rkData
  expectRefusals(tape, "after a read")
  tape.spaceFiles(1)
  expectRefusals(tape, "after spacing")
  doAssert tape.position() == 2
  expectRefusals(tape, "after position")
  doAssert tape.status().online
  expectRefusals(tape, "after a second status")
  medium.rewind()
  positionError = 1117 # ERROR_IO_DEVICE
  doAssertRaises OSError:
    tape.rewind()
  expectRefusals(tape, "after a failed rewind")
  doAssertRaises OSError:
    tape.spaceToEndOfData()
  expectRefusals(tape, "after a failed jump")
  positionError = 0

  # The jump inside the proof ends the refusal. A reset behind it brings the refusal back.
  medium = newMemoryTape(@[dataBlock([1'u8]), tapeMark(), tapeMark()])
  let point = tape.findAppendPoint()
  resetAfterBack = true
  doAssertRaises IOError:
    tape.proveAppendPoint(point)
  resetAfterBack = false
  positionQueryError = 0
  expectRefusals(tape, "after a failed proof")

proc testWindowsLossEnded*(which: string) =
  ## Each way to a known place permits a write there. A second reset refuses again.
  defer:
    medium = nil
  var tape = oneFileAndABlock()
  tape.writeTapeMarks(2)
  let point = tape.findAppendPoint()
  for round in 1 .. 2:
    scriptLoss(ErrorBusReset, fcStatus)
    discard tape.status()
    doAssert medium.pos == 0
    expectRefusals(tape, which & " " & $round)
    if round == 1:
      var at = 0
      case which
      of "rewind":
        tape.rewind()
      of "endOfData":
        tape.spaceToEndOfData()
        at = 5
      of "proof":
        tape.proveAppendPoint(point)
        at = 4
      of "reopen":
        tape.close()
        tape = openWindowsTape("Windows reset", write = true)
      else:
        doAssert false, which
      tape.writeBlock([7'u8])
      tape.writeTapeMarks(1)
      doAssert medium.len == at + 2 and medium[at].data == @[7'u8]

proc testWindowsNoLoss*() =
  ## Without a report a write costs no further call and other failures refuse nothing.
  defer:
    medium = nil
    statusError = 0
    positionQueryError = 0
    writeError = 0
    writeSize = -1
  let tape = oneFileAndABlock()
  callCount.reset()
  tape.writeBlock([3'u8])
  doAssert callCount == [
    fcStatus: 0, fcMedia: 0, fcPosition: 0, fcMove: 0, fcRead: 0, fcWrite: 1, fcMark: 0
  ]
  tape.writeTapeMarks(1)
  doAssert callCount[fcMark] == 1 and callCount[fcPosition] == 1 and
    callCount[fcStatus] == 0
  for code in [19'i32, 21]: # ERROR_WRITE_PROTECT and ERROR_NOT_READY
    statusError = code
    discard tape.status()
    statusError = 0
    tape.writeBlock([4'u8])
  positionQueryError = 1 # ERROR_INVALID_FUNCTION
  discard tape.status()
  doAssertRaises OSError:
    discard tape.position()
  tape.writeBlock([5'u8])
  positionQueryError = 0
  writeSize = 0
  for (code, full) in [(ErrorEndOfMedia, true), (ErrorWriteProtect, false)]:
    writeError = code
    if full:
      doAssertRaises TapeFullError:
        tape.writeBlock([6'u8])
    else:
      doAssertRaises TapeProtectedError:
        tape.writeBlock([6'u8])
  writeError = 0
  writeSize = -1
  tape.writeBlock([6'u8])
  doAssert medium[medium.len - 1].data == @[6'u8] and medium.pos == medium.len

proc testWindowsLossInWriter*(write: proc(sink: RecordSink)) =
  ## `write` gives the refusal unwrapped and leaves the tape as it is.
  defer:
    medium = nil
  let tape = oneFileAndABlock()
  scriptLoss(ErrorBusReset, fcStatus)
  discard tape.status()
  expectRefusal(tape, "writer"):
    write(newDeviceSink(tape))

proc testWindowsLossBetweenTraces*(open: proc(sink: RecordSink): proc(closing: bool)) =
  ## `open` starts a file and returns what writes its next trace or closes it.
  defer:
    medium = nil
  let tape = oneFileAndABlock()
  let next = open(newDeviceSink(tape))
  next(closing = false)
  scriptLoss(ErrorBusReset, fcStatus)
  discard tape.status()
  expectRefusal(tape, "next trace"):
    next(closing = false)
  let (calls, items, head) = (callCount, medium.len, medium.pos)
  try:
    next(closing = true)
    doAssert false, "closing accepted a failed writer"
  except IOError as err:
    doAssert err.msg == "an earlier write failed: " & tape.name & " is incomplete",
      err.msg
  next(closing = true)
  doAssert (callCount, medium.len, medium.pos) == (calls, items, head),
    "closing a failed writer reached the drive"
