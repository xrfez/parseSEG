## Reverting the typed errors breaks the protection, capacity and adapter cases.

import std/[assertions, os, tempfiles]
import parseSEG
from ../tools/demofiles import writeRecordSegd, writeSurveySegy

when defined(linux):
  from ./utils/tapelinuxfake import testLinuxTapeWriteErrors
when not defined(windows):
  from ./utils/tapewinfake import testWindowsTapeWriteErrors

proc main*() =
  let which = getEnv("PARSESEG_TAPE_CASE")
  template run(name: string; body: untyped) =
    if which.len == 0 or which == name:
      body

  run("memoryProtection"):
    let tape = newMemoryTape(name = "protected")
    tape.writeProtected = true
    for mark in [false, true]:
      try:
        if mark: tape.writeTapeMarks(1)
        else: tape.writeBlock([1'u8])
        doAssert false, "the protected tape accepted a write"
      except TapeProtectedError as err:
        doAssert err.msg == "protected: tape is write protected"
    doAssert tape.len == 0

  run("memoryFull"):
    let tape = newMemoryTape(name = "small")
    tape.capacity = 4
    tape.writeBlock([1'u8, 2, 3])
    doAssertRaises TapeFullError: tape.writeBlock([4'u8, 5])
    doAssert tape.status.atEndOfMedium, "a refused block can leave unused capacity"
    doAssert tape.len == 1 and tape.position == 1
    tape.writeTapeMarks(1)
    doAssert not tape.status.atEndOfMedium, "a successful mark clears the refused-write status"
    tape.rewind()
    doAssertRaises TapeFullError: tape.writeBlock([1'u8, 2, 3, 4, 5])
    doAssert tape.len == 2 and tape.position == 0, "the refused write must preserve old data"

  run("sectionFull"):
    let source = newMemoryTape(@[dataBlock([1'u8]), dataBlock([2'u8, 3]), tapeMark()])
    let tape = newMemoryTape(name = "copy destination")
    tape.capacity = 2
    var copied: RawCopyResult
    doAssertRaises TapeFullError:
      copySection(source, newDeviceSink(tape), copied, maxBlockSize = 4)
    doAssert copied.blocks == 1 and copied.bytes == 1 and source.position == 2

  run("writerFull"):
    let scratch = currentSourcePath().parentDir.parentDir / ".scratch"
    createDir(scratch)
    let tmp = createTempDir("tapefull-", "", scratch)
    defer: removeDir(tmp)
    let segdPath = tmp / "record.sgd"
    let segyPath = tmp / "survey.sgy"
    writeRecordSegd(segdPath)
    writeSurveySegy(segyPath)
    let tape = newMemoryTape()
    tape.capacity = 1
    let sink = newDeviceSink(tape)
    doAssertRaises TapeFullError: discard writeSegd(sink, readSegd(segdPath))
    let segy = readSegy(segyPath)
    doAssertRaises TapeFullError:
      discard openSegyWriter(sink, segy.file, initSegyWriteOptions(segy.file))
    doAssertRaises TapeFullError: discard copySegd(segdPath, sink)
    doAssertRaises TapeFullError: discard copySegy(segyPath, sink)
    doAssert tape.len == 0 and sink.offset == 0

  when defined(linux):
    for name in ["linuxOpen", "linuxData", "linuxMarks"]:
      run(name): testLinuxTapeWriteErrors(name)
  when not defined(windows):
    for name in ["windowsOpen", "windowsData", "windowsMarks"]:
      run(name): testWindowsTapeWriteErrors(name)

when isMainModule:
  main()
