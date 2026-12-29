## Guard test: contrib/devcontainer, the container for people who use this repository, keeps up
## with CI. It fails when the Dockerfile's Nim (version, release, addresses, checksums) differs from
## ci.yml's, when ci.yml sets Nim up with setup-nim-action, when ci.yml
## installs a system package the Dockerfile lacks (a line of ci.yml that ends in
## `# container: not needed` is left out: a job the container does not do), when a README no
## longer names what is there, when ci.yml no longer builds the image, or when the editor
## container stops fetching the locked dependencies.
##
## Held for each checksum of Nim (Linux x64, Linux arm64, Windows x64): both files name it, with the
## same 64 hexadecimal digits, also where only one of them uses it (arm64 the Dockerfile, Windows
## ci.yml). The nph checksum follows the same rule, and the container README and development guide
## name the pinned nph version. Each download verifies its checksum.
##
## Seen to fail, one at a time: one digit changed in either file in `NIM_VERSION`, `NIM_NIGHTLY` or
## any of the three checksums of Nim; one digit added to a checksum in both files; one character
## changed in any address of Nim; a `setup-nim-action` step left in a job; an added
## `apt-get install` line in ci.yml (also with CRLF line endings, a package on a continuation
## line); "Nim 2.4.4" taken out of contrib/devcontainer/README.md; "contrib/devcontainer" taken
## out of README.md; the `docker build` line taken out of ci.yml; the `postCreateCommand`
## commented out in devcontainer.json. Changing one digit in either nph pin also failed.
## Shortening both nph checksums, or removing the nph version from either page, failed separately.
## The parser checks failed with apt option and comment handling, command splitting, and the
## exemption removed. The Docker build checks failed with continuation or list-prefix handling
## removed, or with a partial command or context match. The README checks failed with partial
## version or folder matches and with sentence-ending periods rejected.

import std/[json, os, sequtils, strutils]

const commandBreaks = [("&&", ";"), ("|", ";")]

proc unixLines(path: string): string =
  ## The file's text with "\n" line ends, so a Windows checkout reads the same.
  readFile(path).replace("\r\n", "\n")

proc installed(text: string): seq[string] =
  ## The packages installed by `apt-get` or `apt` in `text`, with options before or after
  ## `install`, continuation lines included and comments left out.
  for line in text.replace("\\\n", " ").splitLines:
    if "# container: not needed" notin line:
      block commands:
        for command in line.multiReplace(commandBreaks).split(';'):
          var manager, install, optionValue = false
          for word in command.splitWhitespace:
            if word.startsWith("#"):
              break commands
            elif optionValue:
              optionValue = false
            elif manager and word in ["-c", "--config-file", "-o", "--option"]:
              optionValue = true
            elif install and not word.startsWith("-"):
              result.add word
            elif word in ["apt", "apt-get"]:
              manager = true
            elif manager and word == "install":
              install = true

proc buildsContainer(text: string): bool =
  ## Looks for a `docker build` with `contrib/devcontainer` as its context argument.
  for line in text.replace("\\\n", " ").splitLines:
    var code = line.split('#', 1)[0].strip
    code.removePrefix("- ")
    code.removePrefix("run:")
    for command in code.multiReplace(commandBreaks).split(';'):
      let words = command.splitWhitespace
      if words.len >= 3:
        if words[0] == "docker" and words[1] == "build":
          var context = words[^1].strip(chars = {'\'', '"'})
          context.removePrefix("./")
          if context == "contrib/devcontainer":
            return true

proc names(text, name: string): bool =
  ## Matches a whole name in Markdown prose, including before a sentence-ending period.
  const boundaries =
    Whitespace +
    {'`', '\'', '"', '(', ')', '[', ']', '<', '>', ',', ':', ';', '!', '?', '*'}
  var at = text.find(name)
  while at >= 0:
    let stop = at + name.len
    let after =
      if stop < text.len and text[stop] == '.':
        stop + 1
      else:
        stop
    if (at == 0 or text[at - 1] in boundaries) and
        (after == text.len or text[after] in boundaries):
      return true
    at = text.find(name, at + 1)

proc setting(text, start: string): string =
  ## What follows `start` on the first line that begins with it, without quotes; else "".
  result = ""
  for line in text.splitLines:
    if line.startsWith(start):
      result = line[start.len .. ^1].strip(chars = {' ', '\'', '"'})
      break

proc addresses(text: string): seq[string] =
  ## The quoted addresses `text` gets an archive of Nim from, in their order.
  result = @[]
  for part in text.split('"'):
    if part.startsWith("https://") and "/nim-${NIM_VERSION}" in part:
      result.add part

proc wrongSize(text: string): seq[string] =
  ## Lines setting a Nim or nph SHA-256 value that is not 64 hexadecimal digits.
  result = @[]
  for line in text.splitLines:
    let words = line.strip.multiReplace(("ARG ", ""), (": ", "=")).split('=')
    if (words[0].startsWith("NIM_") or words[0].startsWith("NPH_")) and
        "SHA256" in words[0] and words.len == 2:
      if words[1].len != 64 or not words[1].allCharsInSet(HexDigits):
        result.add line.strip

proc main*() =
  ## Checks the development container and its documentation against CI.
  doAssert installed("sudo apt-get -y install libfoo-dev") == @["libfoo-dev"],
    "apt-get options before install hide the package"
  doAssert installed("sudo apt install -y libfoo-dev") == @["libfoo-dev"],
    "apt or options after install hide the package"
  doAssert installed("apt-get install -o APT::Install-Recommends=false git") == @["git"],
    "an apt option value was counted as a package"
  doAssert installed("apt-get install git # libfoo-dev && apt install libbar-dev") ==
    @["git"], "a trailing comment contributes packages"
  doAssert installed("# sudo apt-get install libfoo-dev").len == 0,
    "a commented-out install contributes packages"
  doAssert installed(
    "apt-get install git | tee log; apt update; install -m 755 foo bar" &
      " && apt install curl && echo done"
  ) == @["git", "curl"], "commands outside apt install contribute packages"
  doAssert installed("apt install libfoo-dev # container: not needed").len == 0,
    "a container exemption was ignored"
  doAssert buildsContainer(
    "- run: docker build -t parseseg-dev \\\n  './contrib/devcontainer'"
  ), "a continued docker build was missed"
  doAssert not buildsContainer("run: docker build -t dev contrib/devcontainer-old"),
    "a Docker context with a suffix was accepted"
  doAssert not buildsContainer("run: echo docker build contrib/devcontainer") and
    not buildsContainer("run: docker run contrib/devcontainer") and
    not buildsContainer("run: docker"),
    "a different command was accepted as docker build"
  doAssert names("Use Nim 2.4.0.", "Nim 2.4.0"),
    "a full version before a period was missed"
  doAssert not names("Nim 2.4.0-rc1 or Nim 2.4.0.1", "Nim 2.4.0"),
    "a longer version was accepted"
  doAssert not names(
    "contrib/devcontainer-old or other/contrib/devcontainer", "contrib/devcontainer"
  ), "a different README folder was accepted"

  let root = currentSourcePath().parentDir.parentDir
  let folder = root / "contrib" / "devcontainer"
  let dockerfile = unixLines(folder / "Dockerfile")
  let ci = unixLines(root / ".github" / "workflows" / "ci.yml")

  for text in [dockerfile, ci]:
    doAssert text.wrongSize.len == 0, "not a SHA-256: " & text.wrongSize.join(", ")
  for name in [
    "NIM_VERSION", "NIM_NIGHTLY", "NIM_SHA256_LINUX_X64", "NIM_SHA256_LINUX_ARM64",
    "NIM_SHA256_WINDOWS_X64", "NPH_VERSION", "NPH_SHA256",
  ]:
    let
      here = dockerfile.setting("ARG " & name & "=")
      used = ci.setting("  " & name & ": ")
    doAssert here.len > 0, "the Dockerfile has no ARG " & name
    doAssert used == here, name & ": ci.yml has " & used & ", the Dockerfile " & here
  # Windows takes its archive from the same two places, under a name of its own at each.
  let linux = dockerfile.addresses
  doAssert linux.len == 2, "the Dockerfile does not name two places for Nim"
  let expected =
    linux &
    @[
      linux[0].replace("-${a}.tar.xz", "_x64.zip"),
      linux[1].replace("-${a}.tar.xz", "-windows_x64.zip"),
    ]
  # A second job on Linux names the same two again.
  doAssert ci.addresses.deduplicate == expected,
    "ci.yml gets Nim from " & $ci.addresses & ", the Dockerfile from " & $linux
  for line in ci.splitLines:
    doAssert "setup-nim-action" notin line.split('#')[0],
      "ci.yml sets Nim up with setup-nim-action: " & line.strip
  let nim = dockerfile.setting("ARG NIM_VERSION=")
  doAssert ci.buildsContainer, "CI does not build contrib/devcontainer"

  let there = dockerfile.installed
  for package in ci.installed:
    doAssert package in there, "CI installs " & package & ", the Dockerfile does not"

  let containerReadme = unixLines(folder / "README.md")
  let nph = dockerfile.setting("ARG NPH_VERSION=")
  doAssert containerReadme.names("Nim " & nim),
    "contrib/devcontainer/README.md does not name Nim " & nim
  doAssert containerReadme.names("nph " & nph),
    "contrib/devcontainer/README.md does not name nph " & nph
  doAssert unixLines(root / "docs" / "guide" / "development.md").names("nph " & nph),
    "docs/guide/development.md does not name nph " & nph
  doAssert unixLines(root / "README.md").names("contrib/devcontainer"),
    "README.md does not tell of contrib/devcontainer"
  let editor = parseJson(unixLines(folder / "devcontainer.json"))
  doAssert editor{"postCreateCommand"}.getStr == "atlas rep atlas.lock",
    "devcontainer.json does not fetch the dependencies with atlas rep atlas.lock"

when isMainModule:
  main()
