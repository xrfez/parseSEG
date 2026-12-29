## The package version, defined once: in `parseSEG.nimble`, which every build
## reads at compile time.
##
## `-d:NimblePkgVersion` is not read: Nimble sets it to the version of the
## package it builds, which is the user's program.

import std/strutils
from std/os import fileExists

proc nimbleVersion(): string {.compileTime.} =
  # The path is cut and joined by hand with "/": in a cross-build for
  # Windows this runs on the build host, where `std/os` (`parentDir`, `/`)
  # would write the target's backslashes and find no file. Every host's
  # compiler-side file calls take "/" (Windows hosts accept it too).
  result = "unknown"
  let here = currentSourcePath().replace('\\', '/')
  let dir = here[0 ..< here.rfind('/')] # .../parseSEG
  # Nimble installs what lies under `src/` with the nimble file at its top;
  # in a clone the file is one level higher, above `src/`.
  for up in ["/..", "/../.."]:
    let path = dir & up & "/parseSEG.nimble"
    if fileExists(path):
      for line in staticRead(path).splitLines:
        let parts = line.split('=', maxsplit = 1)
        if parts.len == 2 and parts[0].strip == "version":
          return parts[1].strip.strip(chars = {'"'})

const PackageVersion* = nimbleVersion() ## The package version, e.g. "0.4.0".
