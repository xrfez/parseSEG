## Checks that an output is written into the file that is already there.

import std/os

type OutputProc* = proc(path: string) {.closure.}

proc replacedParts*(dir, name: string, write: OutputProc): seq[string] =
  ## Overwrites a file of mode 0640, then the same file through a symlink,
  ## and says what did not stay: the mode, the file itself or the link.
  ## Empty when all did. POSIX only (elsewhere it checks nothing).
  when defined(posix):
    let target = dir / (name & "-target")
    let link = dir / (name & "-link")
    const mode = {fpUserRead, fpUserWrite, fpGroupRead}
    writeFile(target, "old file")
    setFilePermissions(target, mode)
    createSymlink(target, link)
    let id = getFileInfo(target).id
    for path in [target, link]:
      let what = name & " through " & path.extractFilename & ": "
      writeFile(target, "old file")
      write(path)
      if not symlinkExists(link):
        result.add what & "the link was replaced"
      if getFileInfo(target).id != id:
        result.add what & "the file was replaced"
      if getFilePermissions(target) != mode:
        result.add what & "the mode changed"
      if readFile(target) == "old file":
        result.add what & "the target was not written"
    removeFile(link)
    removeFile(target)
