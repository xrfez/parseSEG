## Reverting the typed errors breaks the protection, capacity and adapter cases.
## Replacing recovery with a refusal leaves the partial third file on the tape.
## Forgetting that the failed write was a mark drops a file whose closing mark landed.
## Removing the write history or position checks allows recovery from an unproven head.

import std/[assertions, os, tempfiles]
import parseSEG
from ../tools/demofiles import writeRecordSegd, writeSurveySegy

when defined(linux):
  from ./utils/tapelinuxfake import testLinuxTapeWriteErrors, testLinuxTapeRecovery
when not defined(windows):
  from ./utils/tapewinfake import
    testWindowsTapeWriteErrors, testWindowsTapeRecovery, testWindowsBoundaryRecovery,
    testWindowsMarkRecovery, testWindowsMixedRecovery, testWindowsFinalMark,
    testWindowsMarkQuery, testWindowsWriterRecovery

proc main*() =
  let which = getEnv("PARSESEG_TAPE_CASE")
  template run(name: string, body: untyped) =
    if which.len == 0 or which == name:
      body

  run("memoryProtection"):
    let tape = newMemoryTape(name = "protected")
    tape.writeProtected = true
    for mark in [false, true]:
      try:
        if mark:
          tape.writeTapeMarks(1)
        else:
          tape.writeBlock([1'u8])
        doAssert false, "the protected tape accepted a write"
      except TapeProtectedError as err:
        doAssert err.msg == "protected: tape is write protected"
    doAssert tape.len == 0

  run("memoryFull"):
    let tape = newMemoryTape(name = "small")
    tape.capacity = 4
    tape.writeBlock([1'u8, 2, 3])
    doAssertRaises TapeFullError:
      tape.writeBlock([4'u8, 5])
    doAssert tape.status.atEndOfMedium, "a refused block can leave unused capacity"
    doAssert tape.len == 1 and tape.position == 1
    tape.writeTapeMarks(1)
    doAssert not tape.status.atEndOfMedium,
      "a successful mark clears the refused-write status"
    tape.rewind()
    doAssertRaises TapeFullError:
      tape.writeBlock([1'u8, 2, 3, 4, 5])
    doAssert tape.len == 2 and tape.position == 0,
      "the refused write must preserve old data"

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
    defer:
      removeDir(tmp)
    let segdPath = tmp / "record.sgd"
    let segyPath = tmp / "survey.sgy"
    writeRecordSegd(segdPath)
    writeSurveySegy(segyPath)
    let tape = newMemoryTape()
    tape.capacity = 1
    let sink = newDeviceSink(tape)
    doAssertRaises TapeFullError:
      discard writeSegd(sink, readSegd(segdPath))
    let segy = readSegy(segyPath)
    doAssertRaises TapeFullError:
      discard openSegyWriter(sink, segy.file, initSegyWriteOptions(segy.file))
    doAssertRaises TapeFullError:
      discard copySegd(segdPath, sink)
    doAssertRaises TapeFullError:
      discard copySegy(segyPath, sink)
    doAssert tape.len == 0 and sink.offset == 0

  run("twoWholeFiles"):
    let tape = newMemoryTape(name = "three files")
    let sink = newDeviceSink(tape)
    tape.capacity = 5
    for byteValue in [1'u8, 2]:
      sink.writeRecord([byteValue, byteValue])
      sink.writeTapeMark()
    sink.writeRecord([3'u8])
    doAssertRaises TapeFullError:
      sink.writeRecord([3'u8, 3])
    endAfterLastFile(tape)
    doAssert tape.position == 5 and tape.len == 5
    tape.rewind()
    let source = newDeviceSource(tape)
    var buf: seq[byte]
    for byteValue in [1'u8, 2]:
      doAssert source.readRecord(buf) == rkData and buf == @[byteValue, byteValue]
      doAssert source.readRecord(buf) == rkTapeMark
    doAssert source.readRecord(buf) == rkEndOfData

  run("readOnlyRecovery"):
    let tape = newMemoryTape(@[dataBlock([1'u8]), tapeMark(), dataBlock([2'u8])])
    var buf: array[1, byte]
    var n = 0
    doAssert tape.readBlock(buf, n) == rkData
    doAssert tape.readBlock(buf, n) == rkTapeMark
    doAssert tape.readBlock(buf, n) == rkData
    try:
      endAfterLastFile(tape)
      doAssert false, "recovery accepted a tape this handle only read"
    except IOError as err:
      doAssert err.msg == "memory: no completed tape file to recover after a full write"
    doAssert tape.len == 3 and tape.position == 3 and tape[2].data == @[2'u8]

  run("noWholeFile"):
    let tape = newMemoryTape()
    tape.capacity = 1
    tape.writeBlock([1'u8])
    doAssertRaises TapeFullError:
      tape.writeBlock([2'u8])
    try:
      endAfterLastFile(tape)
      doAssert false, "recovery accepted a partial first file"
    except IOError as err:
      doAssert err.msg == "memory: no completed tape file to recover after a full write"
    doAssert tape.len == 1 and tape.position == 1

  run("withoutCurrentFull"):
    let tape = newMemoryTape()
    tape.capacity = 3
    tape.writeBlock([1'u8])
    tape.writeTapeMarks(1)
    tape.writeBlock([2'u8])
    try:
      endAfterLastFile(tape)
      doAssert false, "recovery accepted a run without a full write"
    except IOError as err:
      doAssert err.msg == "memory: no completed tape file to recover after a full write"
    doAssert tape.len == 3 and tape[2].data == @[2'u8]
    doAssertRaises TapeFullError:
      tape.writeBlock([3'u8, 4])
    tape.writeBlock([3'u8])
    doAssertRaises TapeFullError:
      tape.writeBlock([4'u8])
    try:
      endAfterLastFile(tape)
      doAssert false, "recovery used a checkpoint from before writing past the warning"
    except IOError as err:
      doAssert err.msg == "memory: no completed tape file to recover after a full write"
    doAssert tape.len == 4 and tape[3].data == @[3'u8]

  run("movedBeforeFull"):
    let tape = newMemoryTape()
    tape.capacity = 2
    tape.writeBlock([1'u8])
    tape.writeTapeMarks(1)
    tape.pos = 1
    tape.writeBlock([2'u8])
    doAssertRaises TapeFullError:
      tape.writeBlock([3'u8])
    try:
      endAfterLastFile(tape)
      doAssert false, "recovery used a mark that was overwritten after a head move"
    except IOError as err:
      doAssert err.msg == "memory: no completed tape file to recover after a full write"
    doAssert tape.len == 2 and tape[1].data == @[2'u8]

  run("movedSinceFull"):
    for motion in 0 .. 4:
      let tape = newMemoryTape()
      tape.capacity = 2
      tape.writeBlock([1'u8])
      tape.writeTapeMarks(1)
      tape.writeBlock([2'u8])
      doAssertRaises TapeFullError:
        tape.writeBlock([3'u8])
      case motion
      of 0:
        tape.rewind()
      of 1:
        tape.spaceFiles(-1)
      of 2:
        tape.spaceToEndOfData()
      of 3:
        var buf: array[1, byte]
        var n = 0
        discard tape.readBlock(buf, n)
      else:
        tape.close()
      try:
        endAfterLastFile(tape)
        doAssert false, "recovery accepted stale write history"
      except IOError as err:
        doAssert err.msg ==
          "memory: no completed tape file to recover after a full write"
      doAssert tape.len == 3 and tape[2].data == @[2'u8]
    let tape = newMemoryTape()
    tape.capacity = 2
    tape.writeBlock([1'u8])
    tape.writeTapeMarks(1)
    tape.writeBlock([2'u8])
    doAssertRaises TapeFullError:
      tape.writeBlock([3'u8])
    tape.pos = 2 # The writable memory-tape head bypasses the motion methods.
    try:
      endAfterLastFile(tape)
      doAssert false, "recovery accepted a changed head"
    except IOError as err:
      doAssert err.msg == "memory: tape head moved after the full write"
    doAssert tape.len == 3 and tape[2].data == @[2'u8]

  run("fullAtMarkBoundary"):
    let tape = newMemoryTape()
    tape.capacity = 1
    tape.writeBlock([1'u8])
    tape.writeTapeMarks(1)
    doAssertRaises TapeFullError:
      tape.writeBlock([2'u8])
    endAfterLastFile(tape)
    doAssert tape.len == 3 and tape[1].kind == tiMark and tape[2].kind == tiMark
    when not defined(windows):
      testWindowsBoundaryRecovery()

  when defined(linux):
    for name in ["linuxOpen", "linuxData", "linuxMarks"]:
      run(name):
        testLinuxTapeWriteErrors(name)
    for name in [
      "linuxRecovery", "linuxRecoveryFull", "linuxMarkLanded", "linuxFinalLanded",
      "linuxUnknownMark", "linuxOneOfTwoLanded",
    ]:
      run(name):
        testLinuxTapeRecovery(name)
  when not defined(windows):
    for name in ["windowsOpen", "windowsData", "windowsMarks"]:
      run(name):
        testWindowsTapeWriteErrors(name)
    for name in [
      "windowsRecovery", "windowsMarkLanded", "windowsBothMarksLanded",
      "windowsMarkMissing", "windowsBlockRecovery", "windowsRecoveryFailure",
      "windowsMovedEnd", "windowsStalledBack", "windowsMissedMark",
      "windowsStalledForward",
    ]:
      run(name):
        testWindowsTapeRecovery(name)
    for name in ["windowsSecondMark", "windowsFirstFileMark"]:
      run(name):
        testWindowsMarkRecovery(name)
    for name in [
      "windowsRetriedMark", "windowsNothingLanded", "windowsUnreadablePosition",
      "windowsBlockThenMark", "windowsMarkThenBlock",
    ]:
      run(name):
        testWindowsMixedRecovery(name)
    for name in [
      "windowsFinalLanded", "windowsFinalBehindLanded", "windowsFinalMissing",
      "windowsFinalUnproved",
    ]:
      run(name):
        testWindowsFinalMark(name)
    for name in ["windowsNoLogicalPosition", "windowsLostPosition"]:
      run(name):
        testWindowsMarkQuery(name)
    run("windowsWriters"):
      let scratch = currentSourcePath().parentDir.parentDir / ".scratch"
      createDir(scratch)
      let tmp = createTempDir("tapewriters-", "", scratch)
      defer:
        removeDir(tmp)
      let segdPath = tmp / "record.sgd"
      let segyPath = tmp / "survey.sgy"
      writeRecordSegd(segdPath)
      writeSurveySegy(segyPath)
      let segd = readSegd(segdPath)
      let segy = readSegy(segyPath)
      testWindowsWriterRecovery(
        proc(sink: RecordSink) =
          discard writeSegd(sink, segd)
      )
      testWindowsWriterRecovery(
        proc(sink: RecordSink) =
          var writer = openSegyWriter(sink, segy.file, initSegyWriteOptions(segy.file))
          writer.writeTrace(segy.traces[0])
          writer.close()
      )
      testWindowsWriterRecovery(
        proc(sink: RecordSink) =
          discard copySegd(segdPath, sink)
      )
      testWindowsWriterRecovery(
        proc(sink: RecordSink) =
          discard copySegy(segyPath, sink)
      )
      testWindowsWriterRecovery(
        proc(sink: RecordSink) =
          let source =
            newMemoryTape(@[dataBlock([2'u8]), dataBlock([3'u8, 4]), tapeMark()])
          discard copySection(source, sink, maxBlockSize = 4)
          sink.writeTapeMark()
      )

when isMainModule:
  main()
