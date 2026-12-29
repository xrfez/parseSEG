## The package as Nimble installs it: what lies under `src/` at its top, the
## nimble file beside it, nothing else. A program that imports parseSEG is
## compiled and run from such a copy, this repository's `src/` not on the
## path.
##
## Seen failing with the leap-second table back in `data/` (read by
## `staticRead("../../../data/leapseconds.nif")`): "cannot open file". With
## `version.nim` taking `-d:NimblePkgVersion` again: "parseSEG version 0.1.0".
## With its installed-layout place removed: "parseSEG version unknown". With its
## source-tree place removed: "version in the source tree".

import std/[assertions, os, osproc, strutils, tempfiles]

const
  Root = currentSourcePath().parentDir.parentDir
  # Nimble defines this for the build of a user's program: that program's
  # version, not parseSEG's.
  UsersDefine = "-d:NimblePkgVersion=0.1.0"
  UserProgram = """
import parseSEG

var fdb = initSeg2File(boLittle)
fdb.traceCount = 1
var w = openSeg2Writer("one.sg2", fdb)
var t = Seg2Trace(formatCode: 4)
t["SAMPLE_INTERVAL"] = "0.001"
w.writeTrace(t, @[1'f32, 2, 3])
w.close()
var f = openSeismic("one.sg2")
echo "version ", PackageVersion
echo "utcMinusGps ", utcMinusGps(1_700_000_000_000_000'i64)
echo "traces ", f.len
f.close()
"""

proc packageVersion(): string =
  result = ""
  for line in lines(Root / "parseSEG.nimble"):
    let parts = line.split('=', maxsplit = 1)
    if parts.len == 2 and parts[0].strip == "version":
      result = parts[1].strip.strip(chars = {'"'})

proc dependencyPaths(tmp: string): string =
  ## The `--path` lines of nim.cfg, each directory copied under `tmp`. From
  ## inside this repository they would show the compiler its other files: it
  ## looks a `staticRead` path up along the search paths too.
  result = ""
  for line in lines(Root / "nim.cfg"):
    if line.startsWith("--path:"):
      let dir = line["--path:".len .. ^1].strip(chars = {'"'})
      copyDir(Root / dir, tmp / dir)
      result.add " " & quoteShell("--path:" & tmp / dir)

proc nim(dir, args: string): tuple[output: string, exitCode: int] =
  ## Runs the compiler in `dir`, without configuration files from outside it.
  execCmdEx(getCurrentCompilerExe().quoteShell & " " & args, workingDir = dir)

proc main*() =
  let version = packageVersion()
  doAssert version.len > 0, "no version in parseSEG.nimble"
  let tmp = createTempDir("parseseg-package-", "")
  defer:
    removeDir(tmp)
  let
    pkg = tmp / "parseSEG"
    user = tmp / "user"
    flags =
      " --noNimblePath --skipUserCfg --skipParentCfg --hints:off --warnings:off " &
      UsersDefine & dependencyPaths(tmp)
  copyDir(Root / "src", pkg)
  copyFile(Root / "parseSEG.nimble", pkg / "parseSEG.nimble")
  createDir(user)

  block installed_package:
    writeFile(user / "user.nim", UserProgram)
    let (output, code) = nim(
      user,
      "c -r" & flags & " " & quoteShell("--path:" & pkg) & " " &
        quoteShell("--nimcache:" & tmp / "nimcache") & " user.nim",
    )
    doAssert code == 0, output
    let lines = output.splitLines
    doAssert "version " & version in lines, "parseSEG " & output
    doAssert "utcMinusGps -18" in lines, output
    doAssert "traces 1" in lines, output

  block source_tree:
    # A clone, or an Atlas dependency: the nimble file is above `src/`.
    writeFile(
      user / "tree.nim",
      "import parseSEG/version\nstatic: doAssert PackageVersion == \"" & version &
        "\", \"version in the source tree: \" & PackageVersion\n",
    )
    let (output, code) = nim(
      user,
      "check" & flags & " " & quoteShell("--path:" & Root / "src") & " " &
        quoteShell("--nimcache:" & tmp / "nimcachetree") & " tree.nim",
    )
    doAssert code == 0, output

when isMainModule:
  main()
