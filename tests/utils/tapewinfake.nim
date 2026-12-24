## Exercises the Windows tape methods with scripted Win32 results on a POSIX host.
## Removing the two named boundary statuses fails the typed-error assertions.
## With the count updates removed the rewind, mark and movement assertions fail.
## Ignoring query errors or either position word gives incorrect BOT or a stale count.

import std/[assertions, widestrs]
from std/posix import errno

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

var positionMethod, positionError, statusError, readError, writeError, markError: DWORD
var mediaError, positionQueryError, positionType, blockLow, blockHigh: DWORD
var offset: int64
var readSize: int32
var writeSize = -1'i32

proc createFileW(path: WideCString; access, share: DWORD; security: pointer;
    disposition, flags: DWORD; templateFile: Handle): Handle = 1

proc closeHandle(h: Handle): WINBOOL = 1
proc getLastError(): DWORD = readError

proc readFile(h: Handle; buf: pointer; len: DWORD; got: ptr DWORD;
    overlapped: pointer): WINBOOL =
  got[] = readSize
  WINBOOL(readError == 0)

proc writeFile(h: Handle; buf: pointer; len: DWORD; written: ptr DWORD;
    overlapped: pointer): WINBOOL =
  written[] = if writeSize == -1: len else: writeSize
  errno = writeError
  WINBOOL(writeError == 0)

proc writeTapemark(h: Handle; kind, count: DWORD; immediate: WINBOOL): DWORD = markError

proc getTapeStatus(h: Handle): DWORD = statusError

proc getTapeParameters(h: Handle; op: DWORD; size: ptr DWORD; info: pointer): DWORD = mediaError

proc getTapePosition(h: Handle; kind: DWORD; partition, low, high: ptr DWORD): DWORD =
  positionType = kind
  if positionQueryError == 0:
    low[] = blockLow
    high[] = blockHigh
  positionQueryError

proc setTapePosition(h: Handle; mode, partition, offsetLow, offsetHigh: DWORD;
    immediate: WINBOOL): DWORD =
  doAssert partition == 0 and immediate == 0
  positionMethod = mode
  offset = (int64(offsetHigh) shl 32) or int64(cast[uint32](offsetLow))
  positionError

include ../../src/parseSEG/io/tape_windows

proc testWindowsTapeJump*() =
  ## Checks the end-of-data move through TapeDevice dispatch.
  let tape: TapeDevice = openWindowsTape()
  tape.spaceToEndOfData()
  doAssert positionMethod == 4 and offset == 0, "Windows EOD must use TAPE_SPACE_END_OF_DATA"
  doAssert tape.status.atEndOfData, "Windows status must report EOD after the jump"
  tape.close()

proc testWindowsTapeEnds*() =
  ## Checks Win32 spacing errors through TapeDevice dispatch.
  let tape: TapeDevice = openWindowsTape()
  positionError = 1104 # ERROR_NO_DATA_DETECTED
  doAssertRaises TapeEndError:
    tape.spaceFiles 1
  doAssert tape.status.atEndOfData, "Windows status must report EOD after the failed skip"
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
  doAssert positionMethod == 6 and offset == -2, "Windows must space again after an error"
  doAssert not tape.status.atEndOfData, "Windows spacing must clear the previous EOD status"
  tape.close()

proc testWindowsTapeCount*() =
  ## Exercises every operation that can change the Windows file number.
  let tape: TapeDevice = openWindowsTape()
  var buf: array[8, byte]
  var n: int

  doAssert tape.status.fileNumber == -1, "opening does not establish a file number"
  doAssert tape.status.atBeginning, "the drive can report BOT before rewind"
  tape.spaceFiles 2
  doAssert tape.status.fileNumber == -1, "successful spacing cannot turn an unknown count into one"
  doAssert tape.readBlock(buf, n) == rkTapeMark and tape.status.fileNumber == -1,
    "reading a mark must preserve an unknown count"

  tape.rewind()
  doAssert tape.status.fileNumber == 0, "rewind must establish file number zero"
  doAssert tape.status.atBeginning and positionType == 0, "BOT needs an absolute position query"
  blockHigh = 1
  doAssert not tape.status.atBeginning, "BOT must check the high position word"
  blockHigh = 0
  blockLow = 1
  doAssert not tape.status.atBeginning, "BOT must check the low position word"
  positionQueryError = 1 # ERROR_INVALID_FUNCTION
  doAssert not tape.status.atBeginning, "an unsuccessful position query cannot report BOT"
  doAssert tape.status.fileNumber == 0, "a drive can count marks without an absolute query"
  positionQueryError = 0

  tape.spaceFiles 3
  doAssert tape.status.fileNumber == 3 and tape.status.atTapeMark, "forward spacing adds marks"
  tape.spaceFiles 0
  doAssert tape.status.fileNumber == 3 and tape.status.atTapeMark, "a zero skip preserves status"
  tape.spaceFiles -2
  doAssert tape.status.fileNumber == 1 and not tape.status.atTapeMark, "backward spacing subtracts"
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
  doAssert tape.status.fileNumber == 6 and tape.status.atTapeMark, "writing marks advances the count"

  tape.spaceToEndOfData()
  doAssert tape.status.fileNumber == -1 and tape.status.atEndOfData, "an EOD jump forgets the count"
  tape.rewind()
  doAssert tape.status.fileNumber == 0 and not tape.status.atEndOfData, "rewind recovers after EOD"

  positionError = 1102
  doAssertRaises TapeEndError:
    tape.spaceFiles -1
  doAssert tape.status.fileNumber == -1, "a boundary skip invalidates the count"
  positionError = 0
  tape.spaceFiles 1
  doAssert tape.status.fileNumber == -1, "a move after an error still has unknown file number"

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
  doAssert tape.status.fileNumber == -1, "inconsistent backward spacing invalidates the count"
  tape.rewind()
  tape.spaceFiles high(int)
  tape.spaceFiles 1
  doAssert tape.status.fileNumber == -1, "a count that would overflow becomes unknown"
  blockLow = 0
  tape.close()
