## A drive reports a reset or a changed tape once. Without the remembered loss the next block
## goes out at the head's new place, the beginning of the tape, over the first file.
## Removing the check from `writeBlock`, `writeTapeMarks` or `endAfterLastFile`, or the note of
## the loss for one of `status`'s three queries or for the calls that raise, fails its case.
## Ending the refusal before the move has succeeded fails "kept", never ending it "ended-".
## Noting any other error as a loss fails "noLoss".
## Not on Windows: the Win32 calls are scripted on a POSIX host.

import std/[assertions, os, tempfiles]
import parseSEG
from ../tools/demofiles import writeRecordSegd, writeSurveySegy
from ./utils/tapewinfake import
  testWindowsLossTaken, testWindowsLossKept, testWindowsLossEnded, testWindowsNoLoss,
  testWindowsLossInWriter, testWindowsLossBetweenTraces

proc main*() =
  let which = getEnv("PARSESEG_TAPE_CASE")
  template run(name: string, body: untyped) =
    if which.len == 0 or which == name:
      body

  for name in [
    "status", "statusMedia", "statusPosition", "position", "read", "space", "rewind",
    "endOfData", "block", "mark", "markQuery", "recovery",
  ]:
    run(name):
      testWindowsLossTaken(name)
  run("kept"):
    testWindowsLossKept()
  for name in ["rewind", "endOfData", "proof", "reopen"]:
    run("ended-" & name):
      testWindowsLossEnded(name)
  run("noLoss"):
    testWindowsNoLoss()

  run("writers"):
    let scratch = currentSourcePath().parentDir.parentDir / ".scratch"
    createDir(scratch)
    let tmp = createTempDir("tapereset-", "", scratch)
    defer:
      removeDir(tmp)
    let segdPath = tmp / "record.sgd"
    let segyPath = tmp / "survey.sgy"
    writeRecordSegd(segdPath)
    writeSurveySegy(segyPath)
    let segd = readSegd(segdPath)
    let segy = readSegy(segyPath)
    testWindowsLossInWriter(
      proc(sink: RecordSink) =
        discard writeSegd(sink, segd)
    )
    testWindowsLossInWriter(
      proc(sink: RecordSink) =
        discard openSegyWriter(sink, segy.file, initSegyWriteOptions(segy.file))
    )
    testWindowsLossInWriter(
      proc(sink: RecordSink) =
        discard copySegd(segdPath, sink)
    )
    testWindowsLossInWriter(
      proc(sink: RecordSink) =
        discard copySegy(segyPath, sink)
    )
    testWindowsLossInWriter(
      proc(sink: RecordSink) =
        let source = newMemoryTape(@[dataBlock([2'u8]), tapeMark()])
        discard copySection(source, sink, maxBlockSize = 4)
    )
    testWindowsLossBetweenTraces(
      proc(sink: RecordSink): proc(closing: bool) =
        let writer = new SegyWriter
        writer[] = openSegyWriter(sink, segy.file, initSegyWriteOptions(segy.file))
        result = proc(closing: bool) =
          if closing:
            writer[].close()
          else:
            writer[].writeTrace(segy.traces[0])
    )

when isMainModule:
  main()
