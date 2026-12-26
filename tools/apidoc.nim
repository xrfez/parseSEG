## Writes docs/api.md: every symbol `import parseSEG` brings in, with its signature and its doc comment,
## as plain text for an editor, a repository page or a coding agent. It opens with a list of the
## modules, each with its first sentence and a link to its section. The source is the doc comments:
## change those, then run `nim apidoc`. tests/tpages.nim fails when the page is out of date.
##
##   nim apidoc          # or: nim r tools/apidoc.nim
##
## What is public is found by following the `export` statements from src/parseSEG.nim: whole modules,
## modules with `except`, single names (with or without the module's name before them), module
## aliases, the statements inside a `when`, and what an exported module exports in turn. Names from
## the standard library and from dependencies are left out.

import std/[algorithm, json, os, osproc, sequtils, sets, strutils, tables]

const
  Main = "parseSEG"
  LinuxTapeModule = "parseSEG/io/tape_linux"
  WindowsTapeModule = "parseSEG/io/tape_windows"

type
  Name* = tuple[module, name: string]
    ## A public name and the module that declares it, as a path below src/ without `.nim`.
  Module = object
    imports: OrderedTable[string, string] ## name in the importing module → module path
    exports: seq[string]

proc statements(source, keyword: string): seq[string] =
  ## Each `keyword` statement of `source` on one line, without the keyword.
  var open = -1 # the indent of the statement being read
  for raw in source.splitLines:
    let line = raw.split('#')[0]
    let bare = line.strip
    let indent = line.len - line.strip(trailing = false).len
    if bare == keyword or bare.startsWith(keyword & " "):
      result.add bare[keyword.len .. ^1].strip
      open = indent
    elif bare.len > 0:
      if open >= 0 and indent > open:
        result[^1].add " " & bare
      else:
        open = -1

proc imported(src, module, source: string): OrderedTable[string, string] =
  ## The modules of this library that `module` imports: `import a/[b, c as d]` gives b → a/b and
  ## d → a/c.
  let folder = module.parentDir
  for text in source.statements("import"):
    var prefix = ""
    for part in text.replace("[", "[,").split(','):
      let item = part.strip
      if item.endsWith("["):
        prefix = item[0 .. ^2]
        continue
      let words = item.strip(chars = {']', ' '}).split(" as ")
      if words[0].len > 0:
        let path = (prefix & words[0].strip).replace(" ", "")
        # Relative to the importing module first, as the compiler looks.
        for candidate in [normalizedPath(folder / path), normalizedPath(path)]:
          if fileExists(src / candidate & ".nim"):
            result[words[^1].strip.split('/')[^1]] = candidate.replace(DirSep, '/')
            break
      if item.endsWith("]"):
        prefix = ""

proc publicNames*(root: string, declared: Table[string, seq[string]]): HashSet[Name] =
  ## What `import parseSEG` gives from this library. `declared` holds the names each module
  ## declares with `*`, by module path.
  let src = root / "src"
  var cache: Table[string, HashSet[Name]]

  proc exposed(module: string): HashSet[Name] =
    if module notin cache:
      cache[module] = initHashSet[Name]() # ends an import cycle
      let source = readFile(src / module & ".nim")
      let this = Module(
        imports: imported(src, module, source), exports: source.statements("export")
      )
      var names: HashSet[Name]
      for name in declared.getOrDefault(module):
        names.incl (module, name)
      for text in this.exports:
        let halves = text.split(" except ")
        let left =
          if halves.len == 2:
            halves[1].split(',').mapIt(it.strip.strip(chars = {'`'}))
          else:
            @[]
        for item in halves[0].split(','):
          let parts = item.strip.split('.')
          let last = parts[^1].strip(chars = {'`'})
          if parts.len == 1 and last in this.imports:
            for entry in exposed(this.imports[last]):
              if entry.name notin left:
                names.incl entry
          else:
            # One name, of the module written before it or of any imported one.
            for alias, path in this.imports:
              if parts.len == 1 or alias == parts[0]:
                for entry in exposed(path):
                  if entry.name == last:
                    names.incl entry
      cache[module] = names
    result = cache[module]

  result = exposed(Main)

proc unescapeHtml(text: string): string =
  text.multiReplace(
    ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")
  )

proc symbolName(entry: JsonNode): string =
  entry["name"].getStr.strip(chars = {'`'}).unescapeHtml

proc plain(html: string): string =
  ## The doc comment of `nim jsondoc`, back from HTML to Markdown.
  var text = html.multiReplace(
    ("<tt class=\"docutils literal\">", "`"),
    ("<tt>", "`"),
    ("</tt>", "`"),
    ("<li>", "\n- "),
    ("<tr>", "\n| "),
    ("</td>", " | "),
    ("</th>", " | "),
    ("</p>", "\n\n"),
    ("<strong>", "**"),
    ("</strong>", "**"),
    ("<em>", "*"),
    ("</em>", "*"),
    ("<pre", "\n```\n<pre"),
    ("</pre>", "\n```\n"),
  )
  while true:
    let first = text.find('<')
    let last = text.find('>', first + 1)
    if first < 0 or last < 0:
      break
    text.delete(first .. last)
  text = text.unescapeHtml
  while "\n\n\n" in text:
    text = text.replace("\n\n\n", "\n\n")
  text.strip

proc signature(entry: JsonNode): (string, string) =
  ## The declaration without the compiler's notes on effects, and what it raises, in words.
  var code = entry["code"].getStr.strip
  if entry["type"].getStr notin ["skType", "skConst", "skVar", "skLet"]:
    let pragma = code.rfind("{.")
    if pragma > 0:
      let effects = code[pragma .. ^1].splitWhitespace.join(" ")
      let at = effects.find("raises: [")
      if at >= 0:
        let what = effects[at + "raises: [".len .. ^1].split(']')[0]
        result[1] =
          if what.len == 0:
            "Raises nothing."
          else:
            "Raises: " & what & "."
      code = code[0 ..< pragma].strip
  # A field without a default shows the bits of the NaN it starts with, and a long list of enum
  # values with comments leaves the comment markers on lines of their own.
  var lines: seq[string]
  for line in code.replace("0x7FF7FFFFFFFFFFFF'f64", "NaN").splitLines:
    if lines.len > 0 and lines[^1].strip(leading = false).endsWith(" ##") and
        line.strip.startsWith("## "):
      lines[^1] = lines[^1].strip(leading = false) & " " & line.strip[3 .. ^1]
    else:
      lines.add line.strip(leading = false)
  result[0] = lines.join("\n")

proc tables(text: string): string =
  ## The rows of each table of `text` together, with the line Markdown needs under the first.
  var lines: seq[string]
  var rows = 0
  var blank = false
  for line in text.splitLines:
    if line.startsWith("| "):
      lines.add line.strip
      inc rows
      if rows == 1:
        lines.add "|" & " --- |".repeat(line.strip.count(" |"))
      blank = false
    elif rows > 0 and line.strip.len == 0:
      blank = true
    else:
      if blank:
        lines.add ""
      lines.add line
      rows = 0
      blank = false
  lines.join("\n")

proc sourceDoc(source: seq[string], line: int): string =
  ## The doc comment under the signature that starts on `line` (from 1). `nim jsondoc` gives none
  ## for a routine whose body is one expression that returns `lent`.
  var i = line - 1
  while i < source.len and not source[i].split('#')[0].strip.endsWith("="):
    if source[i].strip.len == 0:
      return
    inc i
  inc i
  var lines: seq[string]
  while i < source.len and source[i].strip.startsWith("##"):
    lines.add source[i].strip[2 .. ^1].strip(trailing = false, chars = {' '})
    inc i
  lines.join("\n")

proc firstSentence*(about: string): string =
  ## The first sentence of a module's doc comment, on one line. A period inside a `code span`
  ## or parentheses, or of "e.g." or "i.e.", does not end it.
  let text = about.split("\n\n")[0].splitWhitespace.join(" ")
  var quoted = false
  var depth = 0
  for i, c in text:
    case c
    of '`':
      quoted = not quoted
    of '(':
      if not quoted:
        inc depth
    of ')':
      if not quoted:
        dec depth
    of '.':
      if not quoted and depth == 0 and (i == text.high or text[i + 1] == ' ') and
          not text[0 ..< i].endsWith("e.g") and not text[0 ..< i].endsWith("i.e"):
        return text[0 .. i]
    else:
      discard
  text

proc anchor(module: string): string =
  ## The name a repository page gives the heading of a module's section.
  module.toLowerAscii.replace("/", "")

proc section(
    title, about: string, source: seq[string], entries: seq[JsonNode]
): string =
  if entries.len == 0:
    return
  result = "\n## " & title & "\n"
  case title
  of LinuxTapeModule:
    result.add "\nAvailable on Linux.\n"
  of WindowsTapeModule:
    result.add "\nAvailable on Windows.\n"
  else:
    discard
  if about.len > 0:
    result.add "\n" & about & "\n"
  for entry in entries:
    let (code, raises) = entry.signature
    result.add "\n### `" & entry.symbolName & "`\n\n```nim fragment\n" & code & "\n```\n"
    var description = entry{"description"}.getStr.plain.tables
    if description.len == 0 and entry["type"].getStr in ["skProc", "skFunc", "skMethod"]:
      description = source.sourceDoc(entry["line"].getInt)
    if description.len > 0:
      result.add "\n" & description & "\n"
    if raises.len > 0:
      result.add "\n" & raises & "\n"

proc jsonDocs(root, scratch, target: string, args: openArray[string]) =
  let (output, code) = execCmdEx(
    quoteShellCommand(
      @[
        getCurrentCompilerExe(),
        "jsondoc",
        "--os:" & target,
        "--cpu:amd64",
        "--docCmd:skip",
        "--hints:off",
        "--warnings:off",
        "--nimcache:" & scratch / "cache",
        "--outdir:" & scratch / "json",
      ] & @args
    ),
    workingDir = root,
  )
  doAssert code == 0, "nim jsondoc failed:\n" & output

proc apiText*(root: string): string =
  ## The text of docs/api.md for the project at `root`.
  let src = root / "src"
  let scratch = getTempDir() / Main & "-apidoc-" & $getCurrentProcessId()
  defer:
    removeDir(scratch)
  # Use the same target for shared declarations and their inferred effects on every host.
  let linux = scratch / "linux"
  let windows = scratch / "windows"
  jsonDocs(root, linux, "linux", ["--project", src / Main.addFileExt("nim")])
  jsonDocs(root, windows, "windows", [src / WindowsTapeModule.addFileExt("nim")])

  let linuxDocs = linux / "json"
  var documents = @[(WindowsTapeModule, windows / "json" / "tape_windows.json")]
  for path in walkDirRec(linuxDocs):
    if path.endsWith(".json") and path.extractFilename != "theindex.json":
      let module = path.relativePath(linuxDocs).changeFileExt("").replace(DirSep, '/')
      documents.add (module, path)

  var entries: Table[string, seq[JsonNode]]
  var declared: Table[string, seq[string]]
  var about: Table[string, string] # each module's own doc comment
  for (module, path) in documents:
    let doc = parseFile(path)
    entries[module] = doc{"entries"}.getElems
    about[module] = doc{"moduleDescription"}.getStr.plain.tables
    for entry in entries[module]:
      declared.mgetOrPut(module, @[]).add entry.symbolName

  let public = publicNames(root, declared)
  result =
    "# " & Main & ": the API\n\nEverything of this library that `import " & Main &
    "` gives you, by module. It also gives Arraymancer's CPU tensors and\n" &
    "`std/options` where a signature uses them: see their own pages.\n" &
    "Written by `nim apidoc` from the doc comments in `src/`: change those, not this page.\n" &
    "Inferred exceptions for shared modules are from the Linux target.\n" &
    "For tasks and examples start at [index.md](index.md).\n"
  var modules = toSeq(entries.keys)
  modules.sort
  var contents = ""
  var sections = ""
  for module in modules:
    var chosen: seq[JsonNode]
    for entry in entries[module]:
      if (module, entry.symbolName) in public:
        chosen.add entry
    let source = readFile(root / "src" / module & ".nim").splitLines
    let text = section(module, about[module], source, chosen)
    if text.len > 0:
      let summary = about[module].firstSentence
      contents.add "- [" & module & "](#" & module.anchor & ")"
      if summary.len > 0:
        contents.add ": " & summary
      contents.add "\n"
      sections.add text
  result.add "\n" & contents & sections

when isMainModule:
  let root = currentSourcePath().parentDir.parentDir
  createDir(root / "docs")
  writeFile(root / "docs" / "api.md", apiText(root))
  echo "docs/api.md written"
