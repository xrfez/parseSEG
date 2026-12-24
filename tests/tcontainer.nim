## Guard test: contrib/devcontainer, the container for people who use this repository, keeps up with
## CI. It fails when the Dockerfile's Nim differs from a `nim-version` of ci.yml, when ci.yml
## installs a system package the Dockerfile lacks (only the Linux jobs use apt-get; a line that ends
## in `# container: not needed` is left out: a job the container does not do), when a README no
## longer names what is there, or when ci.yml does not build the folder. CI's job `container` is
## what builds the image and runs the suite in it.
##
## Seen failing: with ci.yml's first `nim-version` at 2.4.2; with `apt-get install -y libfoo-dev`
## in a step of ci.yml's linux job; with the container README naming Nim 2.4.2; with
## `contrib/devcontainer` taken out of README.md; with the job's `docker build` line removed.

import std/[os, strutils]

proc installed(text: string): seq[string] =
  ## The packages of every `apt-get install` in `text`, continuation lines included.
  for line in text.replace("\\\n", " ").splitLines:
    if "# container: not needed" notin line:
      for command in line.split("&&"):
        let at = command.find("apt-get install")
        if at >= 0:
          for word in command[at + "apt-get install".len .. ^1].splitWhitespace:
            if not word.startsWith("-"):
              result.add word

proc main*() =
  let root = currentSourcePath().parentDir.parentDir
  let folder = root / "contrib" / "devcontainer"

  proc text(path: string): string =
    # A Windows checkout may end lines with CR LF.
    readFile(path).replace("\r\n", "\n")

  let dockerfile = text(folder / "Dockerfile")
  let ci = text(root / ".github" / "workflows" / "ci.yml")

  var nim = ""
  for line in dockerfile.splitLines:
    if line.startsWith("ARG NIM_VERSION="):
      nim = line.split('=')[1].strip
  doAssert nim.len > 0, "the Dockerfile has no ARG NIM_VERSION"

  var seen = 0
  var built = false
  for line in ci.splitLines:
    let code = line.split('#')[0]
    let at = code.find("nim-version:")
    if at >= 0:
      let version = code[at + "nim-version:".len .. ^1].strip(chars = {' ', '\'', '"', '}'})
      doAssert version == nim, "ci.yml uses Nim " & version & ", the Dockerfile " & nim
      inc seen
    if "docker build" in code and "contrib/devcontainer" in code:
      built = true
  doAssert seen > 0, "ci.yml names no nim-version"

  let there = dockerfile.installed
  for package in ci.installed:
    doAssert package in there, "CI installs " & package & ", the Dockerfile does not"

  doAssert "Nim " & nim in text(folder / "README.md"),
    "contrib/devcontainer/README.md does not name Nim " & nim
  doAssert "contrib/devcontainer" in text(root / "README.md"),
    "README.md does not tell of contrib/devcontainer"
  doAssert built, "CI does not build contrib/devcontainer"

when isMainModule:
  main()
