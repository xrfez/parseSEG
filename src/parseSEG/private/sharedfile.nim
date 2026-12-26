## Shared file access, checked output and replacement of completed files.
##
## Not Windows: the plain `std/syncio` and `std/os` calls (POSIX lets other
## programs write, rename and delete a file that is open).
##
## Windows: `fopen`, which `std/syncio.open` calls, opens a file with
## `FILE_SHARE_READ or FILE_SHARE_WRITE` but not `FILE_SHARE_DELETE`, so
## while a file is open here no other program can rename or delete it.
## `openShared` opens it with `CreateFileW` and all three, then wraps the
## handle in a `File`. A link is followed. And `os.moveFile` fails with
## access denied, a sharing violation or a lock violation (the errors 5, 32
## and 33) while another program (a reader of the file, a virus scanner, the
## search indexer) has the target open: `moveFileShared` tries again for
## about a fifth of a second before it gives up.
##
## Temporary outputs are created exclusively next to the destination and
## installed after their checked close. Concurrent writers use separate paths.

import std/[os, streams, syncio]
when defined(posix):
  import std/[posix, random, times]

  var nameRand {.threadvar.}: Rand
  var nameRandReady {.threadvar.}: bool
else:
  import std/tempfiles
when defined(windows):
  import std/[oserrors, winlean, widestrs]

when defined(windows):
  proc openOsfhandle(
    h: Handle, flags: cint
  ): cint {.importc: "_open_osfhandle", header: "<io.h>".}

  proc closeFd(fd: cint): cint {.importc: "_close", header: "<io.h>".}
  proc setvbuf(
    f: File, buf: pointer, mode: cint, size: csize_t
  ): cint {.importc: "setvbuf", header: "<stdio.h>".}

  const
    OAppend = 0x0008.cint
    OBinary = 0x8000.cint
    IoFullBuffer = 0.cint
    IoNoBuffer = 4.cint # _IONBF

  proc openShared*(
      f: var File, path: string, mode: FileMode = fmRead, bufSize: int = -1
  ): bool {.raises: [], tags: [].} =
    ## `open`, with every other program allowed to read, write, rename and
    ## delete the file meanwhile. For `fmRead`, `fmReadWriteExisting` and
    ## `fmAppend`; the other modes make or empty a file and open as `open`
    ## does. False when it cannot be opened (a directory too).
    if mode notin {fmRead, fmReadWriteExisting, fmAppend}:
      return open(f, path, mode, bufSize)
    let access =
      case mode
      of fmRead:
        GENERIC_READ
      of fmReadWriteExisting:
        GENERIC_READ or GENERIC_WRITE
      else:
        GENERIC_WRITE
    let h = createFileW(
      newWideCString(path),
      access,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
      nil,
      if mode == fmAppend: OPEN_ALWAYS else: OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL,
      0,
    )
    if h == INVALID_HANDLE_VALUE:
      return false
    let fd = openOsfhandle(h, OBinary or (if mode == fmAppend: OAppend else: 0.cint))
    if fd < 0:
      discard closeHandle(h)
      return false
    # `open` by descriptor: the handle becomes the `File`'s and is closed
    # with it; if that fails it is ours still.
    if not open(f, FileHandle(fd), mode):
      discard closeFd(fd) # closes the handle too
      return false
    if bufSize > 0:
      discard setvbuf(f, nil, IoFullBuffer, csize_t(bufSize))
    elif bufSize == 0:
      discard setvbuf(f, nil, IoNoBuffer, 0)
    true

  const RetryErrors = [5'i32, 32, 33]

  proc moveFileShared*(
      source, dest: string, attempts = 10, pauseMs = 20
  ) {.raises: [OSError, IOError].} =
    ## `os.moveFile`, tried again (`attempts` times in all, `pauseMs` apart:
    ## about a fifth of a second) when Windows says access denied, sharing
    ## violation or lock violation: another program has `dest` open for a
    ## moment.
    var attempt = 0
    while true:
      try:
        os.moveFile(source, dest)
        return
      except OSError as e:
        inc attempt
        if attempt >= attempts or e.errorCode notin RetryErrors:
          raise
        sleep pauseMs

else:
  proc openShared*(
      f: var File, path: string, mode: FileMode = fmRead, bufSize: int = -1
  ): bool {.raises: [], tags: [].} =
    ## `open`: nothing to share on this platform (see the module's text).
    open(f, path, mode, bufSize)

  proc moveFileShared*(
      source, dest: string, attempts = 10, pauseMs = 20
  ) {.raises: [OSError, IOError].} =
    ## `os.moveFile` (nothing to retry on this platform).
    os.moveFile(source, dest)

proc readFileShared*(path: string): string {.raises: [IOError].} =
  ## `readFile`, with the file opened by `openShared`.
  var f: File
  if not openShared(f, path):
    raise newException(IOError, "cannot open: " & path)
  try:
    result = f.readAll()
  finally:
    close(f)

proc newFileStreamShared*(
    path: string, mode: FileMode = fmRead
): FileStream {.raises: [].} =
  ## `newFileStream`, with the file opened by `openShared`; nil when it
  ## cannot be opened.
  var f: File
  if openShared(f, path, mode):
    newFileStream(f)
  else:
    nil

proc openFileShared*(
    path: string, mode: FileMode = fmRead, bufSize: int = -1
): File {.raises: [IOError].} =
  ## `open(path, mode)` (which raises `IOError`), with the file opened by
  ## `openShared`.
  result = default(File)
  if not openShared(result, path, mode, bufSize):
    raise newException(IOError, "cannot open: " & path)

proc fileSizeShared*(path: string): int64 {.raises: [OSError].} =
  ## The size of the file `path` names, a link followed: `os.getFileSize`
  ## elsewhere, and on Windows the size of the target (where
  ## `os.getFileSize` answers a link's own size, 0). Raises `OSError`.
  when defined(windows):
    result = getFileInfo(path, followSymlink = true).size
  else:
    result = getFileSize(path)

proc c_fflush(f: File): cint {.importc: "fflush", header: "<stdio.h>".}
proc c_fclose(f: File): cint {.importc: "fclose", header: "<stdio.h>".}
proc c_strerror(code: cint): cstring {.importc: "strerror", header: "<string.h>".}
var cErrno {.importc: "errno", header: "<errno.h>".}: cint

proc flushOutputChecked*(f: File, name: string) {.raises: [IOError].} =
  ## Flushes the stdio buffer before a caller syncs the file to disk.
  ## Raises `IOError` if the buffer could not be written.
  if c_fflush(f) != 0:
    let code = cErrno
    raise
      newException(IOError, "write failed (flush): " & name & ": " & $c_strerror(code))

proc closeChecked*(f: File, name: string) {.raises: [IOError].} =
  ## Flushes and closes the output file `f` (named `name` in the message),
  ## which is closed either way; raises `IOError` when its buffered bytes
  ## did not all reach the file (a full disk shows only here when the last
  ## writes fit the buffer). Nim's `close` discards that result.
  let flushed = c_fflush(f) == 0
  let flushError = cErrno
  let closed = c_fclose(f) == 0
  if not (flushed and closed):
    let code = if flushed: cErrno else: flushError
    raise
      newException(IOError, "write failed (close): " & name & ": " & $c_strerror(code))

proc tryCreateTemp(path: string, why: var string): string {.raises: [].} =
  # Creates a new, empty file `<path>.<random>.tmp` and returns its name; ""
  # with the reason in `why` if none can be created. Never opens an existing
  # file: a name that exists (a file, or a symlink, which is not followed) is
  # passed over for another.
  result = ""
  when defined(posix):
    const hex = "0123456789abcdef"
    why = "no free name"
    # The names need not be unpredictable: exclusive creation, not the
    # name, keeps a planted file out (std/sysrand would need macOS's
    # Security framework).
    if not nameRandReady:
      nameRand = initRand(
        getTime().toUnix * 1_000_000_007 + getTime().nanosecond + int64(getpid()) * 7919 +
          cast[int64](addr nameRandReady)
      )
      nameRandReady = true
    for attempt in 0 ..< 16:
      var name = path & "."
      for k in 0 ..< 12:
        name.add hex[nameRand.rand(15)]
      name.add ".tmp"
      # O_EXCL fails on any existing name, a symlink included. The mode is
      # 0666 less the umask, as for any new output file.
      let fd =
        posix.open(cstring(name), O_WRONLY or O_CREAT or O_EXCL or O_CLOEXEC, 0o666)
      if fd >= 0:
        discard posix.close(fd)
        return name
      let err = errno
      why = $strerror(err)
      if err != EEXIST:
        break
  else:
    try:
      # Exclusive (CREATE_NEW), with a random part.
      let (f, name) =
        createTempFile(extractFilename(path) & ".", ".tmp", parentDir(path))
      close(f)
      result = name
    except OSError as e:
      why = e.msg

proc createTempOutput*(path: string): string {.raises: [IOError].} =
  ## Creates a new, empty file next to `path`, named `<path>.<random>.tmp`,
  ## and returns its name. Never opens an existing file: a name that exists
  ## (a file, or a symlink, which is not followed) is passed over for
  ## another. Raises `IOError` if no file can be created there, or if
  ## `path` is a directory (the output could never be renamed to it).
  if dirExists(path):
    raise newException(IOError, "the output path " & path & " is a directory")
  var why = ""
  result = tryCreateTemp(path, why)
  if result.len == 0:
    raise newException(
      IOError, "cannot create a temporary file next to " & path & ": " & why
    )

proc createTempIn*(dir, name: string): string {.raises: [IOError].} =
  ## `createTempOutput` for a file that is no output's and is not renamed: creates
  ## `<name>.<random>.tmp` in the folder `dir`, whatever is called `name` there.
  ## Raises `IOError`, which names the folder, if no file can be created in it.
  var why = ""
  result = tryCreateTemp(dir / name, why)
  if result.len == 0:
    raise newException(
      IOError, "cannot create a temporary file in the folder " & dir & ": " & why
    )

template withCheckedClose*(f: File, path: string, body: untyped) =
  ## Runs `body` with the open output file and consumes its handle. On an
  ## earlier failure preserve that error. Otherwise report a failed close.
  let output = f
  var written = false
  try:
    body
    written = true
  finally:
    if written:
      closeChecked(output, path)
    else:
      close(output)

template withTempOutput*(path: string, temp, body: untyped) =
  ## Gives `body` a temporary output path. Publish it only on success.
  let temp = createTempOutput(path)
  var published = false
  try:
    body
    try:
      moveFileShared(temp, path)
    except OSError as e:
      raise newException(
        IOError, "cannot move the output into place: " & path & ": " & e.msg
      )
    published = true
  finally:
    if not published:
      discard tryRemoveFile(temp)

proc writeFileChecked*(path, text: string) {.raises: [IOError].} =
  ## `writeFile`, which also raises `IOError` when the final flush or close
  ## fails. Writes into an existing file (or the target of a link), so its
  ## mode, owner and links stay; a failed write leaves the file incomplete.
  let f = openFileShared(path, fmWrite)
  withCheckedClose(f, path):
    f.write text

proc copyFileShared*(source, dest: string) {.raises: [OSError, IOError].} =
  ## `os.copyFile`, which also raises `IOError` when the final flush or
  ## close fails. Writes into an existing `dest` (or the target of a link),
  ## so its mode, owner and links stay; a failed write leaves the file
  ## incomplete. On Windows `CopyFileW` does not say how it shares the
  ## source, so there the source is opened by `openShared` (other programs
  ## may write to, rename and delete it meanwhile), the copy gets the
  ## source's modification time, as `CopyFileW` gives it, and a partial copy
  ## is removed when the copy fails.
  template refuse(what, path: string) =
    when defined(windows):
      raise newException(IOError, what & path)
    else:
      raiseOSError(osLastError(), path)

  var i, o: File = nil
  if not openShared(i, source):
    refuse("cannot open for reading: ", source)
  defer:
    close(i)
  if not open(o, dest, fmWrite):
    refuse("cannot write ", dest)
  template copyAll() =
    withCheckedClose(o, dest):
      var buf = newSeq[byte](1 shl 20)
      while true:
        let n = i.readBuffer(addr buf[0], buf.len)
        if n > 0 and o.writeBuffer(addr buf[0], n) != n:
          raise newException(IOError, "write failed: " & dest)
        if n < buf.len:
          break

  when defined(windows):
    try:
      copyAll()
    except IOError:
      discard tryRemoveFile(dest)
      raise
    setLastModificationTime(dest, getLastModificationTime(source))
  else:
    copyAll()
