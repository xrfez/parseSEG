## Exercises Linux tape positioning with scripted MTIOCTOP and MTIOCGET results.
## Removing the errno, status, or direction checks misclassifies a failed skip.

import std/assertions
from std/posix import errno, EIO, ENOSPC, ENOTTY, EACCES, EINVAL

var motionOp: cshort
var motionCount: cint
var motionError, statusError: cint
var statusBits: clong

proc fakeIoctl[T](fd: cint; request: culong; arg: ptr T): cint =
  when compiles(arg.mt_op):
    motionOp = arg.mt_op
    motionCount = arg.mt_count
    errno = motionError
  else:
    arg.mt_gstat = statusBits
    errno = statusError
  result = if errno == 0: 0 else: -1

template ioctl(fd, request, arg: untyped): untyped = fakeIoctl(fd, request, arg)

include ../../src/parseSEG/io/tape_linux

proc testLinuxTapeJump*() =
  ## Checks the end-of-data move through TapeDevice dispatch.
  let tape: TapeDevice = LinuxTape(fd: -1, name: "fake Linux tape")
  tape.spaceToEndOfData()
  doAssert motionOp == MTEOM and motionCount == 1, "Linux EOD must use MTEOM"

proc testLinuxTapeEnds*() =
  ## Checks directional boundaries and preserves other errors through dispatch.
  let tape: TapeDevice = LinuxTape(fd: -1, name: "fake Linux tape")
  motionError = ENOSPC
  statusBits = GmtEod
  doAssertRaises TapeEndError:
    tape.spaceFiles 1
  motionError = EIO
  statusBits = GmtBot
  doAssertRaises TapeEndError:
    tape.spaceFiles -1
  statusBits = GmtBot or GmtEod
  doAssertRaises TapeEndError:
    tape.spaceFiles 1
  doAssertRaises TapeEndError:
    tape.spaceFiles -1

  proc expectOSError(count: int; code: cint; why: string) =
    try:
      tape.spaceFiles count
      doAssert false, why & ": no error"
    except OSError as err:
      doAssert err.errorCode == code, why & ": original errno was lost"
    except TapeEndError:
      doAssert false, why & ": misclassified as TapeEndError"

  statusBits = GmtBot
  expectOSError(1, EIO, "BOT during a forward skip")
  statusBits = GmtEod
  expectOSError(-1, EIO, "EOD during a backward skip")
  statusBits = GmtEot
  expectOSError(1, EIO, "physical EOM alone")
  statusBits = GmtEod
  motionError = EACCES
  expectOSError(1, EACCES, "permission failure at EOD")
  motionError = ENOTTY
  expectOSError(1, ENOTTY, "non-tape ioctl failure")
  motionError = EIO
  statusError = EINVAL
  expectOSError(1, EIO, "unavailable tape status")
  motionError = 0
  statusError = 0
  statusBits = 0
  tape.spaceFiles 2
  doAssert motionOp == MTFSF and motionCount == 2, "Linux must space again after an error"
