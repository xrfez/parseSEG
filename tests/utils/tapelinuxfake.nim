## Exercises Linux tape positioning with scripted MTIOCTOP and MTIOCGET results.
## Removing the errno, status, or direction checks misclassifies a failed skip.
## Accepting only `TapeEndError` at position zero refuses a one-section tape whose file
## number the driver does not know.
##
## Of two marks of which one landed, st 6.12 reports `EIO` and clears its end-of-medium flag:
## "linuxOneOfTwoLanded". "linuxMarkLanded" and "linuxFinalLanded" are defensive: they pair a
## landed mark with an `EIO` that has the flag, which that driver does not do.

import std/[assertions, strutils]
import parseSEG/io/[tapedevice, tapeappend, records]
from std/posix import
  errno, EIO, ENOSPC, ENOTTY, EACCES, EINVAL, EROFS, O_RDWR, O_RDONLY

var motionOp: cshort
var motionCount: cint
var motionError, statusError: cint
var statusBits: clong
var openError, openFlags, writeError: cint
var writeSize = -1

var
  medium {.threadvar.}: MemoryTape
  fileNumber, blockNumber: clong
  eomAt = -1
  runToStart, positionFails, fastEom: bool
  dataPending: bool
  markFailure: cint
  landedMarks: int ## Marks that reach the tape although the call fails.
  flagCleared: bool ## The failed mark call leaves the end-of-medium flag unset.

proc tapeOpen(path: cstring, flags: cint): cint =
  openFlags = flags
  errno = openError
  if openError == 0: 7 else: -1

proc tapeWrite(
  fd: cint, buf: pointer, len: int
): int {.gcsafe, raises: [CatchableError].}

proc motion(op: cshort, count: int): cint {.gcsafe, raises: [CatchableError].}
proc tapeRead(
  fd: cint, buf: pointer, len: int
): int {.gcsafe, raises: [CatchableError].}

proc fakeIoctl[T](fd: cint, request: culong, arg: ptr T): cint =
  when compiles(arg.mt_op):
    motionOp = arg.mt_op
    motionCount = arg.mt_count
    errno =
      if medium == nil:
        motionError
      else:
        motion(motionOp, motionCount)
  elif not compiles(arg.mt_gstat):
    arg.mt_blkno = if medium == nil: 0 else: medium.pos
    errno = if positionFails: EIO else: 0
  else:
    arg.mt_gstat = statusBits
    arg.mt_fileno = fileNumber
    arg.mt_blkno = blockNumber
    errno = statusError
  result = if errno == 0: 0 else: -1

template ioctl(fd, request, arg: untyped): untyped =
  when typeof(arg[]) is MtPos:
    doAssert request == MTIOCPOS
  fakeIoctl(fd, request, arg)

include ../../src/parseSEG/io/tape_linux

proc tapeWrite(fd: cint, buf: pointer, len: int): int =
  errno = writeError
  if writeError != 0:
    result = -1
  elif writeSize >= 0:
    result = writeSize
  else:
    if medium != nil:
      medium.writeBlock(cast[ptr UncheckedArray[byte]](buf).toOpenArray(0, len - 1))
      dataPending = true
    result = len

proc motion(op: cshort, count: int): cint =
  statusBits = 0
  if op == MTWEOF:
    if markFailure != 0:
      if landedMarks > 0:
        medium.writeTapeMarks(landedMarks)
        dataPending = false
      statusBits = if flagCleared: 0 else: GmtEot
      result = markFailure
    else:
      medium.writeTapeMarks(count)
      dataPending = false
  elif op == MTEOM:
    medium.spaceToEndOfData()
    dataPending = false
    # MT_ST_FAST_MTEOM forgets the file number. Otherwise st counts on from a known one.
    if fastEom:
      fileNumber = -1
    elif fileNumber >= 0:
      fileNumber = medium.status().fileNumber
    blockNumber = -1
    statusBits = GmtEod
  elif op == MTREW:
    medium.rewind()
    fileNumber = 0
    blockNumber = 0
    statusBits = GmtBot
  else:
    doAssert op == MTBSF or op == MTFSF
    let forward = op == MTFSF
    # st tries to write an automatic mark before backspacing from write mode.
    doAssert forward or not dataPending,
      "Linux recovery must leave write mode before backspacing"
    let delta =
      if forward:
        count
      else:
        -count
    try:
      if runToStart and not forward:
        medium.rewind()
      else:
        medium.spaceFiles(delta)
      # st subtracts the requested count even if the head actually ran on to BOT.
      if fileNumber >= 0:
        fileNumber += delta
      blockNumber = if forward: 0 else: -1
      if forward:
        statusBits = GmtEof
    except TapeEndError:
      if forward:
        statusBits = GmtEod # BLANK_CHECK leaves ST_EOD until the next motion.
        blockNumber = -1
      else:
        # st reports block zero as BOT only in file zero. In an unknown file it is GMT_EOF.
        if fileNumber >= 0:
          fileNumber = 0
        blockNumber = 0
        statusBits = if fileNumber == 0: GmtBot else: GmtEof
      result = EIO

proc tapeRead(fd: cint, buf: pointer, len: int): int =
  if medium.pos == eomAt:
    # Zero-transfer SENSE_EOM after a mark leaves ST_EOD_2 and block number zero.
    statusBits = GmtEod
    result = 0
  elif statusBits == GmtEod:
    errno = EIO
    result = -1
  else:
    var n: int
    case medium.readBlock(
      cast[ptr UncheckedArray[byte]](buf).toOpenArray(0, len - 1), n
    )
    of rkData:
      inc blockNumber
      statusBits = 0
      result = n
    of rkTapeMark:
      if fileNumber >= 0:
        inc fileNumber
      blockNumber = 0
      statusBits = GmtEof
      result = 0
    of rkEndOfData:
      if statusBits == GmtEof:
        statusBits = GmtEod
        blockNumber = -1
        result = 0
      else:
        errno = EIO
        result = -1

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

  proc expectOSError(count: int, code: cint, why: string) =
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
  doAssert motionOp == MTFSF and motionCount == 2,
    "Linux must space again after an error"

proc testLinuxAppend*() =
  ## Ignoring MTIOCPOS accepts a backspace to BOT despite the driver's file count.
  let tape: TapeDevice = LinuxTape(fd: -1, name: "Linux")
  let a = dataBlock([1'u8])
  let b = dataBlock([2'u8])
  let c = dataBlock([3'u8])
  let mark = tapeMark()
  defer:
    medium = nil
    statusBits = 0
    blockNumber = 0
    fileNumber = 0
    fastEom = false

  medium = newMemoryTape(@[a, mark, a, mark, b, c])
  eomAt = 4
  try:
    discard tape.findAppendPoint()
    doAssert false, "SENSE_EOM in front of b was accepted"
  except IOError as err:
    doAssert "blank tape" in err.msg, err.msg
  doAssert tape.status().atEndOfData and blockNumber == 0 and medium.pos == 4
  eomAt = -1

  medium = newMemoryTape(@[a, mark, b, mark, mark])
  let point = tape.findAppendPoint()
  runToStart = true
  try:
    tape.proveAppendPoint(point)
    doAssert false, "backspace to BOT accepted"
  except IOError as err:
    doAssert err.msg == "The tape is not where it was left. Nothing was written."
  doAssert medium.pos == 0 and tape.status().fileNumber == 2 and
    not tape.status().atBeginning
  runToStart = false
  positionFails = true
  try:
    discard tape.position()
    doAssert false, "failed MTIOCPOS accepted"
  except OSError as err:
    doAssert err.errorCode == EIO
  doAssertRaises IOError:
    discard tape.findAppendPoint()
  positionFails = false
  medium.pos = -1
  try:
    discard tape.position()
    doAssert false, "negative MTIOCPOS accepted"
  except IOError as err:
    doAssert "cannot report its position" in err.msg

  for items in [@[], @[a], @[a, mark, b, c], @[a, mark, b, c, a, b]]:
    medium = newMemoryTape(items)
    let found = tape.findAppendPoint()
    doAssert found.kind == (if items.len == 0: takBlank else: takUnterminated)
    doAssert found.position == items.len and medium.pos == items.len
    tape.proveAppendPoint(found)
    doAssert medium.pos == items.len

  # The file number is unknown after a bus reset until a rewind, and after every
  # jump with MT_ST_FAST_MTEOM.
  for fast in [false, true]:
    fastEom = fast
    for marks in 0 .. 5:
      var items = @[a, b]
      for _ in 1 .. marks:
        items.add mark
      medium = newMemoryTape(items)
      fileNumber = if fast: 0 else: -1
      let found = tape.findAppendPoint()
      let at = 2 + min(marks, 1)
      let kind = [takUnterminated, takSingleMark, takClosingMarks][min(marks, 2)]
      doAssert found ==
        TapeAppendPoint(
          kind: kind,
          sectionNumber: 1,
          blocks: @[a.data, b.data],
          endPosition: items.len,
          position: at,
        ), $found
      doAssert medium.pos == at and fileNumber == -1
      tape.proveAppendPoint(found)
      doAssert medium.pos == at

    medium = newMemoryTape(@[a, mark, b, mark])
    fileNumber = -1
    doAssert tape.findAppendPoint().sectionNumber == -1
    tape.rewind()
    doAssert tape.findAppendPoint().sectionNumber == (if fast: -1 else: 2)

proc testLinuxTapeWriteErrors*(which: string) =
  ## Drives the adapter through open, write and tape-mark errno paths.
  let path = "linux test drive"
  let tape: TapeDevice = openLinuxTape(path, write = true)
  doAssert openFlags == O_RDWR
  defer:
    openError = 0
    writeError = 0
    writeSize = -1
    motionError = 0
    statusBits = 0
    statusError = 0

  case which
  of "linuxOpen":
    openError = EROFS
    doAssertRaises TapeProtectedError:
      discard openLinuxTape(path, write = true)
    doAssertRaises OSError:
      discard openLinuxTape(path)
    doAssert openFlags == O_RDONLY
    openError = EACCES
    doAssertRaises OSError:
      discard openLinuxTape(path, write = true)
  of "linuxData":
    writeError = ENOSPC
    doAssertRaises TapeFullError:
      tape.writeBlock([1'u8])
    writeError = 0
    tape.writeBlock([2'u8]) # st permits a write following the warning.
    writeError = ENOSPC
    statusBits = GmtEot
    doAssertRaises TapeFullError:
      tape.writeBlock([3'u8])
    writeError = EACCES
    doAssertRaises TapeProtectedError:
      tape.writeBlock([4'u8])
    writeError = EROFS
    doAssertRaises TapeProtectedError:
      tape.writeBlock([4'u8])
    writeError = EIO
    doAssertRaises OSError:
      tape.writeBlock([5'u8]) # st can report lost buffered data.
    writeError = 0
    writeSize = 1
    doAssertRaises TapeFullError:
      tape.writeBlock([6'u8, 7])
    statusBits = 0
    doAssertRaises IOError:
      tape.writeBlock([6'u8, 7])
    statusError = ENOTTY
    doAssertRaises IOError:
      tape.writeBlock([6'u8, 7])
  of "linuxMarks":
    motionError = ENOSPC
    doAssertRaises TapeFullError:
      tape.writeTapeMarks(1)
    motionError = EIO
    statusBits = GmtEot
    doAssertRaises TapeFullError:
      tape.writeTapeMarks(1)
    statusBits = 0
    doAssertRaises OSError:
      tape.writeTapeMarks(1)
    statusError = ENOTTY
    doAssertRaises OSError:
      tape.writeTapeMarks(1)
    statusError = 0
    motionError = EACCES
    doAssertRaises TapeProtectedError:
      tape.writeTapeMarks(1)
    let readOnly: TapeDevice = openLinuxTape(path)
    doAssertRaises OSError:
      readOnly.writeTapeMarks(1)
    statusBits = GmtWrProt
    doAssertRaises TapeProtectedError:
      readOnly.writeTapeMarks(1)
    motionError = EROFS
    doAssertRaises TapeProtectedError:
      tape.writeTapeMarks(1)
    motionError = 0
    tape.writeTapeMarks(1)
    doAssert motionOp == MTWEOF
  else:
    doAssert false, which

proc testLinuxTapeRecovery*(which: string) =
  ## A warning permits a trailer after backing up. An unwriteable trailer propagates.
  ## Two marks in one call of which the first landed still close the second file.
  ## The same without the end-of-medium flag is an I/O error that forgets the write history:
  ## taking every `EIO` for a full tape, or keeping the history, lets recovery write.
  ## A final mark that landed ends the tape: trusting its error alone raises for it.
  ## A mark whose position query fails is written: letting that error out fails the write.
  medium = newMemoryTape()
  let tape: TapeDevice = openLinuxTape("Linux recovery", write = true)
  defer:
    medium = nil
    dataPending = false
    markFailure = 0
    landedMarks = 0
    flagCleared = false
    writeError = 0
    statusBits = 0
    eomAt = -1
    fileNumber = 0
    blockNumber = 0
    positionFails = false
  tape.writeBlock([1'u8])
  positionFails = which == "linuxUnknownMark"
  tape.writeTapeMarks(1)
  positionFails = false
  tape.writeBlock([2'u8])
  if which == "linuxMarkLanded":
    markFailure = EIO
    landedMarks = 1
    doAssertRaises TapeFullError:
      tape.writeTapeMarks(2)
    markFailure = 0
    endAfterLastFile(tape)
    doAssert medium.position == 5 and medium.len == 5,
      "the second whole file was dropped"
    doAssert medium[2].data == @[2'u8] and medium[3].kind == tiMark and
      medium[4].kind == tiMark
    return
  if which == "linuxOneOfTwoLanded":
    markFailure = EIO
    landedMarks = 1
    flagCleared = true
    try:
      tape.writeTapeMarks(2)
      doAssert false, "two marks of which one landed were accepted"
    except OSError as err:
      doAssert err.errorCode == EIO
    markFailure = 0
    # A block that fails afterwards must not bring the forgotten history back.
    for blockFailed in [false, true]:
      if blockFailed:
        writeError = ENOSPC
        doAssertRaises TapeFullError:
          tape.writeBlock([3'u8])
        writeError = 0
      try:
        endAfterLastFile(tape)
        doAssert false, "recovery accepted a write run that ended in an I/O error"
      except IOError as err:
        doAssert err.msg ==
          "Linux recovery: no completed tape file to recover after a full write"
      doAssert medium.position == 4 and medium.len == 4 and medium[3].kind == tiMark
    return
  writeError = ENOSPC
  doAssertRaises TapeFullError:
    tape.writeBlock([3'u8])
  writeError = 0
  if which == "linuxUnknownMark":
    try:
      endAfterLastFile(tape)
      doAssert false, "recovery used a mark without a known position"
    except IOError as err:
      doAssert err.msg ==
        "Linux recovery: no completed tape file to recover after a full write"
    doAssert medium.position == 3 and medium.len == 3 and medium[2].data == @[2'u8]
  elif which == "linuxFinalLanded":
    markFailure = EIO
    landedMarks = 1
    endAfterLastFile(tape)
    doAssert medium.position == 3 and medium.len == 3 and medium[2].kind == tiMark
  elif which == "linuxRecoveryFull":
    markFailure = EIO
    doAssertRaises TapeFullError:
      endAfterLastFile(tape)
    doAssert medium.position == 2 and medium.len == 3 and medium[2].data == @[2'u8]
  else:
    endAfterLastFile(tape)
    doAssert medium.position == 3 and medium.len == 3 and medium[2].kind == tiMark
