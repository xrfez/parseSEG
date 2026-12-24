## Exercises Linux tape positioning with scripted MTIOCTOP and MTIOCGET results.

import std/assertions

var motionOp: cshort
var motionCount: cint

proc fakeIoctl[T](fd: cint; request: culong; arg: ptr T): cint =
  when compiles(arg.mt_op):
    motionOp = arg.mt_op
    motionCount = arg.mt_count
  result = 0

template ioctl(fd, request, arg: untyped): untyped = fakeIoctl(fd, request, arg)

include ../../src/parseSEG/io/tape_linux

proc testLinuxTapeJump*() =
  ## Checks the end-of-data move through TapeDevice dispatch.
  let tape: TapeDevice = LinuxTape(fd: -1, name: "fake Linux tape")
  tape.spaceToEndOfData()
  doAssert motionOp == MTEOM and motionCount == 1, "Linux EOD must use MTEOM"
