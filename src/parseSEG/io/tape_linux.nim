## Linux SCSI tape drives through the `st(4)` driver.
##
## Open the non-rewinding device (`/dev/nst0`) so that closing between files
## does not rewind. The drive must be in variable-block mode (the default for
## most drives; `mt -f /dev/nst0 setblk 0`), so that each `read()`/`write()`
## transfers exactly one tape block.
## End-of-data positioning and spacing errors are untried on a physical drive.

when not defined(linux):
  {.error: "tape_linux is only available on Linux".}

import std/[importutils, os]
import std/posix except ioctl
import ./[tapedevice, records]
import ../private/tapewritestate

privateAccess(TapeDevice)

when not declared(tapeRead):
  template tapeRead(fd, buf, len: untyped): untyped =
    posix.read(fd, buf, len)

when not declared(tapeWrite):
  template tapeWrite(fd, buf, len: untyped): untyped =
    posix.write(fd, buf, len)

when not declared(tapeOpen):
  template tapeOpen(path, flags: untyped): untyped =
    posix.open(path, flags)

when not declared(ioctl):
  from std/posix import ioctl

type
  MtOp {.importc: "struct mtop", header: "<sys/mtio.h>".} = object
    mt_op: cshort
    mt_count: cint

  MtPos {.importc: "struct mtpos", header: "<sys/mtio.h>".} = object
    mt_blkno: clong

  MtGet {.importc: "struct mtget", header: "<sys/mtio.h>".} = object
    mt_gstat: clong
    mt_fileno: clong
    mt_blkno: clong

var
  MTIOCTOP {.importc, header: "<sys/mtio.h>".}: culong
  MTIOCPOS {.importc, header: "<sys/mtio.h>".}: culong
  MTIOCGET {.importc, header: "<sys/mtio.h>".}: culong
  MTFSF {.importc, header: "<sys/mtio.h>".}: cshort
  MTBSF {.importc, header: "<sys/mtio.h>".}: cshort
  MTWEOF {.importc, header: "<sys/mtio.h>".}: cshort
  MTREW {.importc, header: "<sys/mtio.h>".}: cshort
  MTEOM {.importc, header: "<sys/mtio.h>".}: cshort

const # mt_gstat bits (GMT_* macros in <sys/mtio.h>)
  GmtEof = 0x8000_0000
  GmtBot = 0x4000_0000
  GmtEot = 0x2000_0000
  GmtEod = 0x0800_0000
  GmtWrProt = 0x0400_0000
  GmtOnline = 0x0100_0000

type LinuxTape* = ref object of TapeDevice
  ## A tape drive of the Linux `st` driver (`openLinuxTape`).
  fd: cint
  writable: bool

proc fail(t: LinuxTape, what: string) {.noinline, noreturn.} =
  let err = osLastError()
  raiseOSError(err, t.name & ": " & what)

proc openLinuxTape*(path = "/dev/nst0", write = false): LinuxTape =
  ## Opens a tape drive. A write open on protected media raises `TapeProtectedError`.
  ## Other open failures raise `OSError`.
  let flags = if write: O_RDWR else: O_RDONLY
  let fd = tapeOpen(path.cstring, flags)
  if fd < 0:
    let err = errno
    if write and err == EROFS:
      raise newException(TapeProtectedError, path & ": tape is write protected")
    raiseOSError(OSErrorCode(err), "cannot open tape device " & path)
  LinuxTape(fd: fd, name: path, writable: write)

proc op(t: LinuxTape, code: cshort, count: int, what: string) =
  var m = MtOp(mt_op: code, mt_count: cint(count))
  if ioctl(t.fd, MTIOCTOP, addr m) < 0:
    t.fail(what)

proc rawStatus(t: LinuxTape): MtGet =
  if ioctl(t.fd, MTIOCGET, addr result) < 0:
    t.fail("MTIOCGET")

proc linuxStatus(t: LinuxTape): TapeStatus =
  # Statically bound, so `readBlock` does not go through method dispatch.
  let g = t.rawStatus()
  let s = int(g.mt_gstat)
  TapeStatus(
    fileNumber: int(g.mt_fileno),
    blockNumber: int(g.mt_blkno),
    atBeginning: (s and GmtBot) != 0,
    atTapeMark: (s and GmtEof) != 0,
    atEndOfData: (s and GmtEod) != 0,
    atEndOfMedium: (s and GmtEot) != 0,
    writeProtected: (s and GmtWrProt) != 0,
    online: (s and GmtOnline) != 0,
  )

method position*(t: LinuxTape): int64 {.gcsafe, raises: [CatchableError].} =
  ## Asks the drive for its position with `MTIOCPOS`. Raises `OSError` on ioctl failure
  ## or `IOError` if the reported address is negative.
  var pos: MtPos
  if ioctl(t.fd, MTIOCPOS, addr pos) < 0:
    t.fail("MTIOCPOS")
  if pos.mt_blkno < 0:
    raise newException(IOError, t.name & ": the drive cannot report its position")
  result = pos.mt_blkno

method status*(t: LinuxTape): TapeStatus {.gcsafe, raises: [CatchableError].} =
  ## The drive's state from the `st` driver.
  t.linuxStatus()

method readBlock*(
    t: LinuxTape, buf: var openArray[byte], n: var int
): RecordKind {.gcsafe, raises: [CatchableError].} =
  ## Reads one block. Raises `IOError` for a block larger than `buf` and `OSError` for a
  ## drive failure.
  t.writeRun = TapeWriteRun()
  n = 0
  let got = tapeRead(
    t.fd,
    if buf.len > 0:
      addr buf[0]
    else:
      nil,
    buf.len,
  )
  if got > 0:
    n = got
    result = rkData
  elif got == 0:
    # 0 bytes is a tape mark, unless the drive reports blank tape.
    result = if t.linuxStatus.atEndOfData: rkEndOfData else: rkTapeMark
  else:
    let err = errno
    if err == ENOMEM:
      raise newException(
        IOError, t.name & ": block exceeds the " & $buf.len & "-byte read buffer"
      )
    if (err == EIO or err == ENOSPC) and
        (let s = t.linuxStatus; s.atEndOfData or s.atEndOfMedium):
      result = rkEndOfData
    else:
      t.fail("read")

proc reports(t: LinuxTape, flag: int): bool =
  try:
    result = (int(t.rawStatus().mt_gstat) and flag) != 0
  except OSError:
    result = false

proc failWrite(t: LinuxTape, err: cint, what: string, marks = 0) {.noreturn.} =
  ## `marks`: the number of marks that failed, zero for a block.
  if err == ENOSPC:
    if marks > 0:
      t.writeRun.refuseMarks(marks)
    else:
      t.writeRun.refuseBlock(1)
    raise newException(TapeFullError, t.name & ": tape is full (end of medium)")
  t.writeRun = TapeWriteRun()
  if err == EROFS or (err == EACCES and (t.writable or t.reports(GmtWrProt))):
    raise newException(TapeProtectedError, t.name & ": tape is write protected")
  raiseOSError(OSErrorCode(err), t.name & ": " & what)

method writeBlock*(
    t: LinuxTape, data: openArray[byte]
) {.gcsafe, raises: [CatchableError].} =
  ## Reports the early warning on `ENOSPC`. A short write only reports a full tape
  ## when the driver also reports end of medium. Other errors keep their I/O type.
  let n = tapeWrite(
    t.fd,
    if data.len > 0:
      addr data[0]
    else:
      nil,
    data.len,
  )
  if n < 0:
    t.failWrite(errno, "write")
  if n != data.len:
    if t.reports(GmtEot):
      t.failWrite(ENOSPC, "write")
    t.writeRun = TapeWriteRun()
    raise newException(
      IOError, t.name & ": short write (" & $n & " of " & $data.len & " bytes)"
    )
  t.writeRun.acceptBlock()

method writeTapeMarks*(
    t: LinuxTape, count: Positive
) {.gcsafe, raises: [CatchableError].} =
  ## Writes `count` marks. Linux st can report a mark that does not fit as `EIO`
  ## with its end-of-medium flag set. Some of the marks can be on the tape after the error.
  var m = MtOp(mt_op: MTWEOF, mt_count: cint(count))
  if ioctl(t.fd, MTIOCTOP, addr m) < 0:
    let err = errno
    t.failWrite(if err == EIO and t.reports(GmtEot): ENOSPC else: err, "MTWEOF", count)
  let at =
    try:
      t.position()
    except CatchableError:
      -1'i64 # The marks are written all the same.
  t.writeRun.acceptMark(at)

method rewind*(t: LinuxTape) {.gcsafe, raises: [CatchableError].} =
  ## Rewinds to BOT. Raises `OSError` on failure.
  t.writeRun = TapeWriteRun()
  t.op(MTREW, 1, "MTREW")

method spaceToEndOfData*(t: LinuxTape) {.gcsafe, raises: [CatchableError].} =
  ## Positions at recorded end of data with the Linux `st(4)` `MTEOM` command.
  t.writeRun = TapeWriteRun()
  t.op(MTEOM, 1, "MTEOM")

method spaceFiles*(t: LinuxTape, count: int) {.gcsafe, raises: [CatchableError].} =
  ## Spaces over tape marks. Raises `TapeEndError` where the recorded data or the tape ends
  ## first, and `OSError` on another failure or where the driver does not know its file number.
  t.writeRun = TapeWriteRun()
  try:
    if count > 0:
      t.op(MTFSF, count, "MTFSF")
    elif count < 0:
      t.op(MTBSF, -count, "MTBSF")
  except OSError as err:
    if err.errorCode == EIO or err.errorCode == ENOSPC:
      let s =
        try:
          t.linuxStatus()
        except OSError:
          raise err
      if count > 0 and s.atEndOfData:
        raise newException(TapeEndError, t.name & ": end of data while spacing forward")
      if count < 0 and s.atBeginning:
        raise newException(
          TapeEndError, t.name & ": beginning of tape while spacing backward"
        )
    raise

method close*(t: LinuxTape) {.gcsafe, raises: [CatchableError].} =
  ## Closes the device without rewinding.
  t.writeRun = TapeWriteRun()
  if t.fd >= 0:
    discard posix.close(t.fd)
    t.fd = -1
