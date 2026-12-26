## Guard test: the pages people and coding agents read (README.md and docs/) are true. It fails when
## a link or image leads nowhere (a file or a heading),
## when a page cannot be reached from docs/index.md,
## when README.md grows past `ReadmeLines` or does not lead to docs/index.md, and when docs/api.md
## is not what `nim apidoc` writes. The examples of the pages are tests/tdocs.nim's to run.
## Use inline Markdown links with a destination on the same line. The guard refuses
## reference-style link definitions and ignores code spans and fenced examples.
##
## Seen failing with a link to a page, or to a heading, that is not there added to docs/index.md,
## with a new page under docs/ that nothing links to, and with a doc comment changed and docs/api.md
## not written again; with each exception of `firstSentence` taken out in turn.
## Seen failing after formatting moved the PackageVersion doc comment into the value expression.
## The old host-only API omitted the other system's tape adapter. Without decoding HTML entities
## in names, the headings for the revision comparison operators were escaped.
## The old page checks rejected a newline-terminated 150-line README, accepted a path in a code
## span in place of the index link, and accepted a reference link with a missing destination.
## Seen failing with `![x](docs/none.png)` in README.md: image targets were not checked.
## Seen failing with the only README link to docs/index.md replaced by
## `![docs/index.md](docs/index.md)`, and with that image as the only link from
## docs/index.md to a page: an image counted as navigation.

import std/[os, sequtils, sets, strutils, tables]
from std/unicode import Rune, `$`, `==`, isAlpha, runes, size, toLower
import ../tools/apidoc

const ReadmeLines = 150

type Place = enum
  text ## an ordinary line
  fence ## the line that opens or closes a code block
  code ## a line of a code block

iterator linePlaces(body: string): (Place, string) =
  ## Each line of `body` with where it stands. A block opens with three or more backticks or
  ## tildes and closes with at least as many of the same; its first word is the language.
  var open = ""
  for line in body.splitLines:
    let bare = line.strip
    var mark = ""
    if bare.startsWith("```") or bare.startsWith("~~~"):
      mark =
        bare[0].repeat(bare.len - bare.strip(trailing = false, chars = {bare[0]}).len)
    let info = bare[mark.len .. ^1].splitWhitespace
    if open.len == 0 and mark.len > 0:
      open = mark
      yield (fence, line)
    elif open.len > 0 and mark.startsWith(open) and info.len == 0:
      open = ""
      yield (fence, line)
    elif open.len > 0:
      yield (code, line)
    else:
      yield (text, line)

iterator places(page: string): (Place, string) =
  for place, line in linePlaces(readFile(page)):
    yield (place, line)

type Target = object
  image: bool
  path: string

proc targets(body, name: string): seq[Target] =
  ## Inline link and image destinations in `body`, including heading fragments.
  ## `name` names the page in an error.
  for place, line in body.linePlaces:
    if place == text:
      let bare = line.strip
      let labelEnd = bare.find(']')
      doAssert not (
        bare.startsWith("[") and labelEnd > 0 and bare.continuesWith("]:", labelEnd)
      ), name & " uses a reference-style link definition. Use an inline link"
      var prose = ""
      var quoted = false # inside a `code span`, where `[x](y)` is Nim, not a link
      for c in line:
        if c == '`':
          quoted = not quoted
        elif not quoted:
          prose.add c
      var start = 0
      var at = prose.find("](")
      while at >= 0:
        let stop = prose.find(')', at)
        if stop < 0:
          break
        let open = prose.rfind('[', start, at)
        if open >= start:
          if prose.find(']', open + 1) == at and (open == 0 or prose[open - 1] != '\\'):
            let target = prose[at + 2 ..< stop]
            if target.len > 0 and ":" notin target:
              result.add Target(
                image: open > 0 and prose[open - 1] == '!', path: target
              )
        start = stop + 1
        at = prose.find("](", start)

proc linkPaths(found: seq[Target]): seq[string] =
  ## Inline link destinations. An image is not a link: it does not reach a page
  ## and it is not the README's link to the index.
  for t in found:
    if not t.image:
      result.add t.path

proc headings(page: string): HashSet[string] =
  ## The names a repository page gives the headings of `page`: small letters, "-" for a space,
  ## other marks left out; the second of the same name ends in "-1".
  var seen: CountTable[string]
  for place, line in page.places:
    let title = line.strip(trailing = false, chars = {'#'})
    if place != text or title.len == line.len or not title.startsWith(" "):
      continue
    var name = ""
    for letter in title.strip.runes:
      if letter == Rune(' '):
        name.add '-'
      elif letter.isAlpha or letter.size > 1 or char(letter) in Digits + {'-', '_'}:
        name.add $letter.toLower
    result.incl(
      if seen[name] == 0:
        name
      else:
        name & "-" & $seen[name]
    )
    seen.inc name

proc main*() =
  let root = currentSourcePath().parentDir.parentDir
  let index = root / "docs" / "index.md"
  var pages = @[root / "README.md"]
  for page in walkDirRec(root / "docs"):
    if page.endsWith(".md"):
      pages.add page

  # A period that does not end the first sentence of a line in api.md's list of modules.
  for whole in [
    "Reads `a . b` files.", "Reads files (see 1. and 2.) whole.",
    "Reads e.g. SEG-Y files.", "Reads one kind, i.e. SEG-Y files.",
  ]:
    doAssert firstSentence(whole & " More.") == whole, "cut short: " & whole

  let imageLink = "![docs/index.md](docs/index.md)"
  doAssert targets(imageLink, "fixture").len == 1 and
    targets(imageLink, "fixture")[0].image and
    targets(imageLink, "fixture")[0].path == "docs/index.md",
    "an image target was not collected"
  doAssert linkPaths(targets(imageLink, "fixture")).len == 0,
    "an image counted as a link to docs/index.md"

  for page in pages:
    for t in targets(readFile(page), page.extractFilename):
      let link = t.path
      let parts = link.split('#')
      let target =
        if parts[0].len == 0:
          page
        else:
          page.parentDir / parts[0]
      doAssert fileExists(target) or dirExists(target),
        page.relativePath(root) & " links to " & link & ", which is not there"
      if parts.len == 2 and target.endsWith(".md"):
        doAssert parts[1] in target.headings,
          page.relativePath(root) & " links to " & link & ", a heading that is not there"

  var reached = [index].toHashSet
  var next = @[index]
  while next.len > 0:
    let page = next.pop
    for link in linkPaths(targets(readFile(page), page.extractFilename)):
      let target = normalizedPath(page.parentDir / link.split('#')[0])
      if target.endsWith(".md") and fileExists(target) and
          not reached.containsOrIncl(target):
        next.add target
  for page in pages[1 .. ^1]:
    doAssert page in reached,
      page.relativePath(root) & " cannot be reached from docs/index.md"

  let readme = root / "README.md"
  var lineCount = 0
  for _ in lines(readme):
    inc lineCount
  doAssert lineCount <= ReadmeLines,
    "README.md has over " & $ReadmeLines & " lines: move detail to docs/"
  doAssert linkPaths(targets(readFile(readme), readme.extractFilename)).anyIt(
    normalizedPath(root / it.split('#', maxsplit = 1)[0]) == index
  ), "README.md needs an inline link to docs/index.md"

  let api = apiText(root)
  for (module, platform, device, opener) in [
    ("tape_linux", "Linux", "LinuxTape", "openLinuxTape"),
    ("tape_windows", "Windows", "WindowsTape", "openWindowsTape"),
  ]:
    let heading = "\n## parseSEG/io/" & module & "\n"
    let start = api.find(heading)
    doAssert start >= 0, "API lacks the " & platform & " tape section"
    let section = api[start + heading.len .. ^1].split("\n## ", maxsplit = 1)[0]
    doAssert "\nAvailable on " & platform & ".\n" in section,
      "API tape section lacks the " & platform & " availability note"
    for name in [
      device, opener, "readBlock", "writeBlock", "writeTapeMarks", "rewind",
      "spaceFiles", "status", "close",
    ]:
      doAssert "\n### `" & name & "`\n" in section, "API " & module & " lacks " & name
  for name in ["<", "<="]:
    doAssert api.count("\n### `" & name & "`\n") == 2,
      "API lacks plain headings for both revision types' " & name & " operator"
  doAssert readFile(root / "docs" / "api.md").replace("\r\n", "\n") == api,
    "docs/api.md is out of date: run `nim apidoc`"

when isMainModule:
  main()
