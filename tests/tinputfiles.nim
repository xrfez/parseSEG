## Removing format detection admits the SPS, empty, and short text files.
## Removing the sampleNames exception drops a listed sample of unknown format.

import std/[assertions, os, sequtils]
import ./utils/testutils

proc main*() =
  ## Checks that inputFiles selects seismic files in directory walk order.
  block mixedFiles:
    let dir = scratchDir("parseseg_tinputfiles")
    defer:
      removeDir(dir)
    var demos: seq[string] = @[]
    for source in walkFiles(demoDir() / "*"):
      let path = dir / source.extractFilename
      copyFile(source, path)
      demos.add path
    doAssert demos.len == 4
    writeFile(dir / "survey.sps", "H00 SPS format\nS1    1001    1\n")
    writeFile(dir / "empty", "")
    writeFile(dir / "notes.sgy", "notes\n")

    let expected = toSeq(walkFiles(dir / "*")).filterIt(it in demos)
    doAssert inputFiles(dir) == expected,
      "only the four demo files should remain in walk order"

  block namedSample:
    let dir = scratchDir("parseseg_tinputfiles_sample")
    defer:
      removeDir(dir)
    let path = dir / sampleNames[0]
    writeFile(path, "notes\n")
    doAssert inputFiles(dir) == @[path],
      "a named sample should survive unknown format detection"

when isMainModule:
  main()
