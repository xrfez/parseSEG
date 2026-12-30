## The examples of the pages people read (`docs/guide/*.md`, `README.md`,
## `docs/index.md`, `docs/limits.md`): every fenced code block tagged `nim` is
## a complete program, and this test runs each one, so they cannot go stale.
##
## Each block becomes one module (`doc_<page>_<n>.nim`), imported in page
## order by one generated main program: one compile for all of them. It builds
## in a scratch directory of this run's own, removed when all passed. Their
## top-level code runs at start-up, in that order. The program runs in a
## fresh scratch directory that holds the demo files of `tools/demofiles`
## (`survey.sgy`, `shot.sgd`, `record.sgd`, `line.sg2`), written by the
## library's writers, so the examples use the plain names a reader would and
## write their outputs next to themselves. Blocks tagged otherwise (`sh`,
## `text`, `nims`) are not run.
##
## It also checks the umbrella's allowlists, and that no name whose doc comment
## says **Internal.** is public, both read from the sources. Seen failing with
## `traceindex.pinMap` added to the umbrella's allowlist, and with an example of
## docs/limits.md asserting the wrong thing.
## Seen failing when the export scanner read only comma-ended continuations.
## Writing tape sections in the working directory overwrote the older files below.

import std/[algorithm, assertions, os, osproc, sets, strutils, tables, tempfiles]

import ./utils/srcnames

import ../tools/[apidoc, demofiles]

const
  root = currentSourcePath().parentDir.parentDir
  guideDir = root / "docs" / "guide"

type Snippet = object
  page: string ## Page name without `.md`.
  line: int ## 1-based line of the opening fence.
  code: string

proc fail(msg: string) {.noreturn.} =
  quit "tdocs: " & msg

proc mustRun(cmd: string, what: string, dir = "") =
  let (o, code) = execCmdEx(cmd, workingDir = dir)
  if code != 0:
    echo o
    fail what & " failed: " & cmd
  if o.strip.len > 0:
    echo o.strip

proc snippets(path: string): seq[Snippet] =
  ## The `nim` blocks of the Markdown file `path`.
  let page = path.splitFile.name
  var inBlock = false
  var cur: Snippet
  var keep = false
  var indent = 0 # of the opening fence: a block inside a list item is indented
  let lines = readFile(path).splitLines
  for i, line in lines:
    let s = line.strip
    if not inBlock and s.startsWith("```"):
      inBlock = true
      keep = s[3 .. ^1].strip == "nim"
      cur = Snippet(page: page, line: i + 1)
      indent = line.len - line.strip(trailing = false).len
    elif inBlock and s == "```":
      inBlock = false
      if keep:
        result.add cur
    elif inBlock and keep:
      cur.code.add line.substr(min(indent, line.len - line.strip(trailing = false).len)) &
        "\n"
  if inBlock:
    fail path & ": a code block is not closed"

proc ident(s: string): string =
  for c in s:
    result.add(if c in IdentChars: c else: '_')

proc newRunDir(base: string): string =
  ## A fresh scratch directory holding the demo files.
  result = base / "run"
  removeDir(result)
  writeDemoFiles(result)

proc nimPaths(): string =
  ## The project's search paths, absolute, for a program outside the tree.
  result = " --noNimblePath --path:" & quoteShell(root / "src")
  for line in readFile(root / "nim.cfg").splitLines:
    let s = line.strip
    if s.startsWith("--path:"):
      result.add " --path:" &
        quoteShell(root / s["--path:".len .. ^1].strip(chars = {'"'}))

proc internalNames(): seq[Name] =
  ## The declarations under `src/` whose doc comment says **Internal.**.
  for path in sourceFiles():
    let module = path.relativePath(srcDir).changeFileExt("").replace(DirSep, '/')
    let lines = readFile(path).splitLines
    for i, line in lines:
      if line.strip.startsWith("## **Internal.**"):
        for j in countdown(i - 1, 0):
          let names = exportedNames(lines[j])
          if names.len > 0:
            result.add (module, names[0])
            break

proc main*() =
  block export_layouts:
    const inlineList = "export model.open,\n  model.close\n"
    const wrappedList = "export\n  model.open, # first name\n\n  model.close\n"
    doAssert allowlist(inlineList, "model") == @["open", "close"]
    doAssert allowlist(wrappedList, "model") == @["open", "close"],
      "the standalone export lost its allowlist"
    const nested =
      "when enabled:\n  export model except\n    hidden,\n    secret\n" &
      "  proc unrelated() =\n    discard\n"
    doAssert exportStatements(nested) == @["export model except hidden, secret"],
      "the nested export lost its exceptions or included the next statement"

  block umbrella_allowlists:
    # `src/parseSEG.nim` re-exports these modules by name. Every name a module
    # exports is either on its allowlist or one of its internals listed here.
    let umbrella = readFile(srcDir / "parseSEG.nim")
    const allowlisted = [
      (
        "traceindex",
        "model/traceindex.nim",
        @[
          "MapPin", "pinMap", "openSeismicRw", "remapWritable", "requireOpen",
          "requireTrace", "requireKind", "unsafeMemory", "mappedSize", "flush",
          "segyIntervalOf", "refreshKeys", "refreshSegyInterval", "mindex",
          "requireUncut", "requireUncutFirst", "cutSeen", "unsafeGuard", "unsafeCache",
          "holdBytes", "coverBytes", "coverSeg2Block", "coverHeaders",
          "seg2FileBlockEnd", "writeFileBytes", "withHeld", "memoryId", "openId",
          "requireEditable", "stopCause", "stopSeen",
        ],
      ),
      (
        "memsource",
        "io/memsource.nim",
        @[
          "mapGuard", "readCache", "endWalk", "resolveAccess", "walkError",
          "openMemorySource", "isMemory", "remapSource", "stopCause", "FileMatch",
          "openFileInfo", "compareFiles",
        ],
      ),
      ("headerfields", "model/headerfields.nim", newSeq[string]()),
      ("edit", "model/edit.nim", @["logVar", "writeBytes", "batching", "flushPending"]),
      ("tosegy", "convert/tosegy.nim", @["GeometryJoin", "convertSegdToSegyJoined"]),
      ("convert", "convert.nim", @["convertJoined"]),
    ]
    for (module, file, internal) in allowlisted:
      let listed = allowlist(umbrella, module)
      let exported = exportedNames(readFile(srcDir / "parseSEG" / file))
      doAssert listed.len > 0, module & ": no allowlist in src/parseSEG.nim"
      for n in listed:
        doAssert n in exported, module & "." & n & " is allowlisted but not exported"
        doAssert n notin internal,
          module & "." & n & " is both allowlisted and internal"
      for n in exported:
        doAssert n in listed or n in internal,
          module & "." & n &
            " is neither on the umbrella's allowlist nor a listed internal"
      for n in internal:
        doAssert n in exported,
          module & "." & n & " is listed as internal but not exported"
    echo "tdocs: umbrella allowlists ok"

  block no_internal_name_is_public:
    var declared: Table[string, seq[string]]
    for path in sourceFiles():
      let module = path.relativePath(srcDir).changeFileExt("").replace(DirSep, '/')
      declared[module] = exportedNames(readFile(path))
    let public = publicNames(root, declared)
    # `export ... except`, and what an exported module exports in turn.
    doAssert ("parseSEG/segy/samples", "decodeSamplesRaw") notin public,
      "apidoc ignores an `except` list"
    doAssert ("parseSEG/common/diagcodes", "DiagCode") in public,
      "apidoc does not follow a module's own exports"
    let internal = internalNames()
    doAssert internal.len > 20, "found only " & $internal.len & " **Internal.** names"
    doAssert ("parseSEG/model/traceindex", "openSeismic") in public
    for it in internal:
      doAssert it notin public,
        it.module & "." & it.name & " says **Internal.** but parseSEG exports it"
    echo "tdocs: no internal name is public"

  let tmp = createTempDir("parseseg_tdocs_", "")

  var all: seq[Snippet]

  var pages: seq[string]

  for f in walkFiles(guideDir / "*.md"):
    pages.add f

  pages.add [
    root / "README.md", root / "docs" / "index.md", root / "docs" / "limits.md"
  ]

  pages.sort()

  for f in pages:
    all.add snippets(f)

  doAssert all.len > 0, "no examples found in " & guideDir

  doAssert snippets(root / "README.md").len > 0, "README.md has no example"

  block nim_examples:
    let gen = tmp / "nim"
    removeDir(gen)
    createDir(gen)
    var main = "## Generated by tests/tdocs.nim: runs every Nim example of the pages.\n"
    var n = 0
    for s in all:
      inc n
      let name = "doc_" & ident(s.page) & "_" & $s.line
      writeFile(
        gen / name & ".nim", "# " & s.page & ".md, line " & $s.line & "\n" & s.code
      )
      main.add "import " & name & "\n"
    writeFile(gen / "docs_main.nim", main)
    let exe = gen / "docs_main".addFileExt(ExeExt)
    mustRun(
      getCurrentCompilerExe().quoteShell & " c --hints:off --warnings:off" & nimPaths() &
        " --nimcache:" & quoteShell(tmp / "nimcache") & " -o:" & quoteShell(exe) & " " &
        quoteShell(gen / "docs_main.nim"),
      "compiling the Nim examples",
    )
    let dir = newRunDir(tmp)
    let older = [dir / "section_1.raw", dir / "section_2.raw"]
    for path in older:
      writeFile(path, "older section")
    mustRun(quoteShell(exe), "running the Nim examples", dir)
    for path in older:
      doAssert fileExists(path) and readFile(path) == "older section",
        "the tape example must leave an older " & path.extractFilename & " untouched"
    echo "tdocs: ", n, " Nim examples ok"

  removeDir(tmp)

when isMainModule:
  main()
