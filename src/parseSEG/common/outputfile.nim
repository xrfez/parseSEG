## Output files written through a temporary file: the data goes to a new
## file next to the output, `<path>.<random>.tmp`, which is renamed to
## `path` only when the write is complete, so a failed write leaves an
## existing `path` untouched and no partial file behind. Used by the
## file-level writers and converters; not re-exported.
##
## The temporary name is unique and the file is created exclusively, so
## concurrent writers of one output never share it, a file or symlink
## planted under that name is never opened or followed, and the temporary
## file can never be the input (13.3 R4-4).

import std/[os, streams]
import ./[diagcodes, diagnostics]
import ../private/sharedfile
export closeChecked

proc createTempFor*(path: string): string {.raises: [IOError].} =
  ## Creates an empty, unique temporary file next to `path`, or raises `IOError`.
  createTempOutput(path)

proc createTempFor*(path: string, log: var DiagLog): string {.raises: [].} =
  ## `createTempFor`, with a failure logged as fatal (`dcIo`): then "".
  try:
    result = createTempFor(path)
  except IOError as e:
    log.report(sevFatal, dcIo, e.msg, loc = Location(file: path))

proc isDirectory*(dst: string, log: var DiagLog): bool {.raises: [].} =
  ## True, with a fatal diagnostic, when the output path `dst` is an
  ## existing directory: for converters to refuse it before they read the
  ## input (`createTempFor` refuses it too, but only when the writing starts).
  result = dirExists(dst)
  if result:
    log.report(
      sevFatal, dcIo, "the output path is a directory", loc = Location(file: dst)
    )

proc sameAsInput*(src, dst: string, log: var DiagLog): bool {.raises: [].} =
  ## True, with a fatal diagnostic, when `dst` is the existing file `src`:
  ## writing it would destroy the input.
  try:
    result = fileExists(dst) and sameFile(src, dst)
  except OSError:
    result = false # `src` cannot be inspected; reading it reports why
  if result:
    log.report(
      sevFatal,
      dcValidation,
      "the output is the input file; refusing to overwrite it",
      loc = Location(file: dst),
    )

proc finishOutput*(tmp, path: string, keep: bool, log: var DiagLog) {.raises: [].} =
  ## Renames the complete output `tmp` (from `createTempFor`) to `path` when
  ## `keep`, else removes `tmp`. A failure to do either is logged as fatal,
  ## also a `tmp` to keep that no longer exists (another program removed
  ## it: `path` is as it was); an output that cannot be moved into place is
  ## removed.
  try:
    if not fileExists(tmp):
      if keep:
        log.report(
          sevFatal,
          dcIo,
          "cannot move the output into place: " & tmp & " no longer exists",
          loc = Location(file: path),
        )
    elif keep:
      moveFileShared(tmp, path)
    else:
      removeFile(tmp)
  except OSError, IOError:
    let what =
      if keep:
        "cannot move the output into place: "
      else:
        "cannot remove the incomplete output: "
    log.report(
      sevFatal, dcIo, what & getCurrentExceptionMsg(), loc = Location(file: path)
    )
    if keep:
      discard tryRemoveFile(tmp) # nobody else knows its random name

proc writeStreamOutput*(
    path: string, write: proc(s: Stream): DiagLog {.gcsafe.}
): DiagLog =
  ## Writes via a FileStream and installs the output only after validation
  ## and checked close. An I/O failure is a fatal diagnostic at `path`.
  let tmp = createTempFor(path, result)
  if tmp.len > 0:
    try:
      let f = openFileShared(tmp, fmWrite)
      withCheckedClose(f, path):
        result = write(newFileStream(f))
    except CatchableError as e:
      result.report(sevFatal, dcIo, e.msg, loc = Location(file: path))
    finishOutput(tmp, path, keep = not result.hasErrors, result)
