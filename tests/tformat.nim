## Checks formatting of config.nims and .nim and .nims files under src/, tests/, tools/ and bench/.
## Run `nim fmt` to format those files. The nimble file stays out because atlas.lock holds a copy.
##
## nph 0.7 cannot read syntax new in Nim 2.4, and skips a file whose result it cannot read back:
## name such a file in `unreadable`. (Its own `exclude` settings do nothing in 0.7.0.)

## Seen failing on the unformatted tree and when `RecordRuns.scattered` in survey/join.nim
## had an indented doc comment nph could not read back after formatting.
## With nph 0.7.9 on PATH, the version check failed before checking any files.

import std/[os, osproc, strutils]

const
  nphVersion = "0.7.0"
  folders = ["src", "tests", "tools", "bench"]
  unreadable: seq[string] = @[]
    ## Files nph cannot format, from the project's folder with `/`, and beside each why.

proc nimFiles(root: string): seq[string] =
  ## config.nims and every Nim file of `folders`, but the `unreadable` ones.
  if "config.nims" notin unreadable:
    result.add "config.nims"
  for folder in folders:
    for path in walkDirRec(root / folder, relative = true):
      let file = folder & "/" & path.replace('\\', '/')
      if file.splitFile.ext in [".nim", ".nims"] and file notin unreadable:
        result.add file

proc main(write: bool) =
  if findExe("nph").len == 0:
    # CI installs nph on Linux only; x86-64 Linux is enough for a check of the text. nph 0.7.0 has
    # no program for arm64 (contrib/devcontainer on a computer with an Apple processor).
    doAssert not write and not (defined(linux) and defined(amd64)),
      "nph, the formatter, is not installed: version " & nphVersion & " from " &
        "https://github.com/arnetheduck/nph/releases, or use contrib/devcontainer"
    echo "nph is not installed: formatting not checked here"
    return
  let (output, code) = execCmdEx("nph --version")
  var version = output.strip
  version.removePrefix("v")
  doAssert code == 0 and
    (version == nphVersion or version.startsWith(nphVersion & "-0-g")),
    "expected nph " & nphVersion & ", but nph --version reported " & output.strip
  let root = currentSourcePath().parentDir.parentDir
  for file in unreadable:
    doAssert fileExists(root / file), "listed in `unreadable` and gone: " & file
  let
    files = nimFiles(root)
    step = 100 # a command line has a limit
  var failed = false
  var bad = ""
  for first in countup(0, files.high, step):
    let
      some = files[first .. min(first + step, files.len) - 1]
      options =
        if write:
          @["nph"]
        else:
          @["nph", "--check"]
      (output, code) = execCmdEx(quoteShellCommand(options & some), workingDir = root)
    if code != 0:
      failed = true
      bad.add output
  doAssert not failed,
    (
      if write: "nph could not format every file:\n"
      else: "not formatted (run `nim fmt`):\n"
    ) & bad

proc main*() =
  ## Checks the repository's Nim formatting without changing files.
  main(write = false)

when isMainModule:
  main(write = commandLineParams() == @["--write"])
