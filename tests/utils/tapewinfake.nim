## Exercises the Windows tape methods with scripted Win32 results on a POSIX host.
## Removing the two named boundary statuses fails the typed-error assertions.

import std/[assertions, widestrs]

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
var offset: int64
var readSize: int32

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
  written[] = len
  WINBOOL(writeError == 0)

proc writeTapemark(h: Handle; kind, count: DWORD; immediate: WINBOOL): DWORD = markError

proc getTapeStatus(h: Handle): DWORD = statusError

proc getTapeParameters(h: Handle; op: DWORD; size: ptr DWORD; info: pointer): DWORD = 0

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
