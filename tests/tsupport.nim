## Seen failing after renaming a test link and hiding the SEG-Y Rev 2.1 and SEG-D Rev 3.1 rows.
## The converters validate revisions before reading input, so no sample file is needed.

import std/[assertions, os, sequtils, strutils]
import parseSEG
import parseSEG/io/[memsink, memsource]
import parseSEG/private/segyrev

proc main*() =
  let root = currentSourcePath().parentDir.parentDir
  let page = readFile(root / "docs" / "support.md")
  for link in page.split("](../tests/")[1 .. ^1]:
    let name = link.split(')', 1)[0]
    doAssert fileExists(root / "tests" / name), "support.md names missing test " & name

  let rows = page.split("\n## ", 1)[0].splitLines
  for major in low(uint8) .. high(uint8):
    for minor in low(uint8) .. high(uint8):
      let y = SegyRevision(major: major, minor: minor)
      if revisionFault(y).len == 0:
        let rev =
          if major < 2 and minor == 0:
            $major
          else:
            $y
        let label = "SEG-Y Rev " & rev
        doAssert rows.anyIt(it.startsWith("| " & label & " |")),
          "support.md lacks " & label

      let d = SegdRevision(major: major, minor: minor)
      let src = openMemorySource(@[], "empty SEG-D")
      let dst = openMemSink("converted SEG-D")
      let log = convertSegdRevision(src, dst, SegdConvertOptions(revision: d))
      if (major < 2 and minor == 0) or not log.isFatal:
        let rev =
          if major < 2 and minor == 0:
            $major
          else:
            $d
        let label = "SEG-D Rev " & rev
        doAssert rows.anyIt(it.startsWith("| " & label & " |")),
          "support.md lacks " & label

when isMainModule:
  main()
