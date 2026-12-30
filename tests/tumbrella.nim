## Compiles the umbrella module, so every public module (including the
## platform tape backend) stays importable together.
## Seen failing when the name scanner skipped an indented `type Name* = ...`.

import std/[algorithm, assertions, os, macros]

import parseSEG

import ./utils/srcnames
import ./utils/testutils

const privateDir = block:
  # Read at compile time, so opened by the build host: in a build for Windows
  # from a POSIX host `parentDir` and `/` give a path with `\`, which that
  # host cannot open. Every system opens this one.
  const here = currentSourcePath()
  var cut = here.len
  for _ in 0 .. 1: # the file's name, then `tests`
    dec cut
    while cut > 0 and here[cut - 1] notin {'/', '\\'}:
      dec cut
  here[0 ..< cut] & "src/parseSEG/private/"

proc main*() =
  block private_type_layouts:
    const header = "when defined(windows):\n"
    const section = header & "  type\n    FileMap* = object\n      size*: int\n"
    const inlineType = header & "  type FileMap* = object\n    size*: int\n"
    doAssert exportedNames(section) == @["FileMap"]
    doAssert exportedNames(inlineType) == @["FileMap"],
      "the scanner missed the private module's inline type declaration"

  doAssert TraceHeaderSize == 240

  doAssert SegdTraceHeaderSize == 20 and traceHeaderFields.len > 0 and
    segdTraceHeaderFields.len > 0

  # The stable surface does not export the field-layout pragmas (which clash
  # with Arraymancer's `at`); they are in parseSEG/codecs.
  doAssert not declared(bcdAt) and not declared(fix40)

  # Files change only on an explicit write: the raw mapped pointer is internal,
  # so a caller cannot write through it and bypass the editor's journal.
  # `copyBytes` gives raw bytes as a copy.
  doAssert not declared(unsafeMemory)

  doAssert declared(copyBytes) and declared(isOpen)

  block private_modules_stay_private:
    # `src/parseSEG/private/` holds the library's internal helpers: library
    # modules import them, no module re-exports them, so `import parseSEG`
    # cannot reach them whatever the re-export graph does.
    const privateMods = [
      "bytestore", "checks", "coordscalar", "decodeentry", "fieldaccess", "filemap",
      "indexcache", "mapguard", "netfs", "pagehints", "progressticker", "readcache",
      "recordstate", "sampleconv", "seg2conv", "segyencode", "segyfixed",
      "segyinterval", "segykeys", "segyrev", "segywalk", "sharedfile", "tapewritestate",
      "tensorrows", "textlabel", "writestate",
    ]
    doAssert sorted(privateModules()) == @privateMods,
      "update privateMods (and the hidden-name check below) for " & $privateModules()
    for path in sourceFiles():
      for st in exportStatements(readFile(path)):
        for w in words(st):
          doAssert w notin privateMods and w != "private",
            path & " re-exports a private module: " & st
    # Every name a private module exports is undeclared here. Names that a
    # public overload shares are checked by signature instead (below).
    const shared = ["finish", "blockStrings"]
    macro assertPrivateHidden(
        mods: static openArray[string], skip: static openArray[string]
    ): untyped =
      result = newStmtList()
      for m in mods:
        for n in exportedNames(staticRead(privateDir & m & ".nim")):
          if n notin skip:
            result.add newCall(
              bindSym"doAssert",
              newCall(bindSym"not", newCall(bindSym"declared", ident(n))),
              newLit(m & "." & n & " leaks"),
            )

    assertPrivateHidden(privateMods, shared)
    var sf: SeismicFile
    doAssert not compiles(sf.blockStrings(BlockRef()))
    doAssert not declared(ProgressTicker)
      # so `finish(var ProgressTicker)` is unreachable

  block exported_internals_stay_hidden:
    # The internals still exported by public modules: the `*Raw` decoders
    # (behind `except` lists in the umbrella and the readers) and the helpers
    # that need a type's private fields (traceindex, edit, convert; left off
    # the umbrella's allowlists, which tdocs checks). Check each name here.
    const hidden = [
      "decodeSamplesRaw",
      "convertJoined",
      "convertSegdToSegyJoined",
      "GeometryJoin",
      "unsafeMemory",
      "mappedSize",
      "MapPin",
      "pinMap",
      "openSeismicRw",
      "remapWritable",
      "requireOpen",
      "requireTrace",
      "requireKind",
      "requireUncut",
      "cutSeen",
      "unsafeGuard",
      # Seen fail first with memsource exported wholesale: StopCause leaked.
      "StopCause",
      "scShrink",
      "scReadFailed",
      "scNone",
      "stopCause",
      "stopSeen",
      "remapSource",
      "mapGuard",
      "requireUncutFirst",
      "unsafeCache",
      "holdBytes",
      "coverBytes",
      "coverSeg2Block",
      "coverHeaders",
      "seg2FileBlockEnd",
      "writeFileBytes",
      "readCache",
      "endWalk",
      "resolveAccess",
      "walkError",
      "withHeld",
      "flushPending",
      "batching",
      "logVar",
    ]
    macro assertHidden(names: static openArray[string]): untyped =
      result = newStmtList()
      for n in names:
        result.add newCall(
          bindSym"doAssert",
          newCall(bindSym"not", newCall(bindSym"declared", ident(n))),
          newLit(n & " leaks"),
        )

    assertHidden(hidden)
    # Names that public overloads elsewhere share (system's `flush(File)` and
    # `writeBytes(File, ...)`, memsource's `flush`): check the hidden overload
    # itself.
    var sf: SeismicFile
    var ed: HeaderEditor
    doAssert not compiles(sf.flush())
    doAssert not compiles(ed.writeBytes(0'i64, [1'u8], "x", Location()))

  block copy_bytes_is_a_bounds_checked_copy:
    const sample = exampleDir / "63.sgd"
    if fileExists(sample):
      var f = openSeismic(sample)
      doAssert not compiles(f.memory) and not compiles(f.unsafeMemory)
      var b = f.copyBytes(0, 32)
      doAssert b.len == 32
      b[0] = not b[0] # the copy, not the file
      doAssert f.copyBytes(0, 1)[0] == not b[0]
      doAssertRaises(ValueError):
        discard f.copyBytes(getFileSize(sample) - 1, 2)
      f.close()
      doAssert not f.isOpen
      doAssertRaises(ValueError):
        discard f.copyBytes(0, 1)
    else:
      skipped("copy_bytes_is_a_bounds_checked_copy")

when isMainModule:
  main()
