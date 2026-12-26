## Skip the tape-mark stop or report blank tape as a mark to break section boundaries.
## Remove the cancellation check before a read to break the cancel tests.
## Obey the answer of the completion call to break `completion_answer_ignored`.
## Omitting rewind loses blocks on retry. Omitting spaceFiles copies section 1 for section 2.

import std/[assertions, os, tempfiles]

import parseSEG
import parseSEG/io/memsink
import ../tools/demofiles

proc sectionItems(): seq[TapeItem] =
  @[
    dataBlock([1'u8, 2, 3]),
    tapeMark(),
    tapeMark(),
    dataBlock([4'u8, 5]),
    tapeMark(),
    tapeMark(),
  ]

proc checkSections(src: TapeDevice, dir: string) =
  for i, data in ["\1\2\3", "", "\4\5", ""]:
    let path = dir / ("section-" & $i)
    let sink = openDiskSink(path)
    let copied = copySection(src, sink)
    sink.close()
    doAssert copied.endedBy == rceTapeMark, "each section ends at its own mark"
    doAssert copied.blocks == int64(data.len > 0), "each mark delimits one section"
    doAssert copied.bytes == data.len and copied.largestBlock == data.len
    doAssert readFile(path) == data, "each sink holds only its section's blocks"
    doAssert sink.fileIndex == 0, "section copy leaves the mark out of the sink"
  let sink = openMemSink("section")
  doAssert copySection(src, sink) == RawCopyResult(endedBy: rceBlankTape),
    "blank tape follows the last mark"

proc checkCompletion(src: TapeDevice, expected: RawCopyResult) =
  ## Copies with a callback that refuses only the completion call.
  var completions = 0
  let progress: Progress = proc(done, total: int64): bool =
    if done < 0:
      inc completions
    done >= 0
  let sink = newDeviceSink(newMemoryTape())
  var copied: RawCopyResult
  try:
    copySection(src, sink, copied, progress = progress)
  except SegCancelledError:
    doAssert false, "a finished copy has nothing left to cancel"
  doAssert copied == expected
  doAssert completions == 1, "the completion call is made once"

proc main*() =
  let scratch = currentSourcePath().parentDir.parentDir / ".scratch"
  createDir(scratch)
  let tmp = createTempDir("rawcopy-", "", scratch)
  defer:
    removeDir(tmp)

  block sections:
    let tape = newMemoryTape(sectionItems())
    tape.checkSections(tmp)
    tape.rewind()
    tape.spaceFiles(2)
    let sink = openMemSink("section")
    let copied = copySection(tape, sink)
    doAssert copied.endedBy == rceTapeMark and sink.takeBytes() == @[4'u8, 5]

  block blank_and_unterminated:
    let sink = openMemSink("section")
    doAssert copySection(newMemoryTape(), sink) == RawCopyResult(endedBy: rceBlankTape),
      "a blank tape ends without a mark"
    let tape =
      newMemoryTape(@[dataBlock([9'u8]), dataBlock([8'u8, 7, 6]), dataBlock([5'u8])])
    doAssert copySection(tape, sink) ==
      RawCopyResult(endedBy: rceBlankTape, bytes: 5, blocks: 3, largestBlock: 3),
      "blank tape can end a section that holds data"
    doAssert sink.takeBytes() == @[9'u8, 8, 7, 6, 5]

  block oversized_block:
    let tape =
      newMemoryTape(@[dataBlock([1'u8]), dataBlock([2'u8, 3, 4])], "small buffer")
    let sink = openMemSink("section")
    var copied = RawCopyResult(bytes: 99)
    try:
      copySection(tape, sink, copied, maxBlockSize = 2)
      doAssert false, "the device's oversized-block error must escape"
    except IOError as err:
      doAssert err.msg == "small buffer: block of 3 bytes exceeds the 2-byte read buffer"
    doAssert copied == RawCopyResult(bytes: 1, blocks: 1, largestBlock: 1)
    doAssert sink.len == 1 and sink.recordIndex == 1

  block retry_by_section_number:
    # Blocks of 2, 3 and 4 bytes let the read buffer or the sink fail at any block.
    let items = @[
      dataBlock([1'u8, 2]),
      dataBlock([3'u8, 4, 5]),
      dataBlock([6'u8, 7, 8, 9]),
      tapeMark(),
      dataBlock([11'u8, 12]),
      dataBlock([13'u8, 14, 15]),
      dataBlock([16'u8, 17, 18, 19]),
      tapeMark(),
    ]
    let expected = ["\1\2\3\4\5\6\7\8\9", "\11\12\13\14\15\16\17\18\19"]
    for n in 1 .. 2:
      for i, prefix in [0, 2, 5]:
        let readError =
          "source: block of " & $(i + 2) & " bytes exceeds the " & $(i + 1) &
          "-byte read buffer"
        let failures =
          [(i + 1, -1, readError), (4, prefix, "sink: tape is full (end of medium)")]
        for (size, capacity, message) in failures:
          let tape = newMemoryTape(items, "source")
          tape.spaceFiles(n - 1)
          let dest = newMemoryTape(name = "sink")
          dest.capacity = capacity
          var copied: RawCopyResult
          try:
            copySection(tape, newDeviceSink(dest), copied, maxBlockSize = size)
            doAssert false, "the read or write error must escape"
          except IOError as err:
            doAssert err.msg == message
          doAssert copied ==
            RawCopyResult(bytes: prefix, blocks: i, largestBlock: [0, 2, 3][i])
          doAssert dest.len == i
          doAssert tape.pos in (n - 1) * 4 ..< n * 4,
            "the head must stay inside the section"

          tape.rewind()
          tape.spaceFiles(n - 1)
          let path = tmp / ("retry-" & $n & "-" & $i & "-" & $size)
          let sink = openDiskSink(path)
          try:
            copied = copySection(tape, sink, maxBlockSize = 4)
          finally:
            sink.close()
          doAssert copied ==
            RawCopyResult(endedBy: rceTapeMark, bytes: 9, blocks: 3, largestBlock: 4),
            "retry must copy the whole section"
          doAssert readFile(path) == expected[n - 1],
            "retry must copy the requested section"

  block cancel_before_next_block:
    let tape =
      newMemoryTape(@[dataBlock(newSeq[byte](int(ProgressStep))), dataBlock([1'u8])])
    let sink = openMemSink("section")
    var copied: RawCopyResult
    var calls = 0
    let progress: Progress = proc(done, total: int64): bool =
      doAssert total == -1
      inc calls
      done < ProgressStep
    try:
      copySection(tape, sink, copied, progress = progress)
      doAssert false, "the byte progress callback must cancel before the next read"
    except SegCancelledError:
      discard
    doAssert copied ==
      RawCopyResult(bytes: ProgressStep, blocks: 1, largestBlock: int(ProgressStep))
    doAssert calls == 2 and tape.pos == 1 and sink.len == ProgressStep,
      "a cancelled progress tick leaves the next block unread"

  block completion_answer_ignored:
    let items = @[dataBlock([1'u8, 2]), tapeMark(), dataBlock([3'u8])]
    let atMark =
      RawCopyResult(endedBy: rceTapeMark, bytes: 2, blocks: 1, largestBlock: 2)
    let atBlank =
      RawCopyResult(endedBy: rceBlankTape, bytes: 1, blocks: 1, largestBlock: 1)
    let tape = newMemoryTape(items)
    tape.checkCompletion(atMark)
    tape.checkCompletion(atBlank)

  block segd_writer_sections:
    let first = tmp / "shot.sgd"
    let second = tmp / "record.sgd"
    writeShotSegd(first)
    writeRecordSegd(second)
    var d = readSegd(first)
    d.records.add readSegd(second).records
    let tape = newMemoryTape()
    doAssert not writeSegd(
      newDeviceSink(tape), d, SegdWriteOptions(tapeMarkPerRecord: true)
    ).isFatal
    tape.rewind()
    for i, original in [first, second]:
      let path = tmp / ("copied" & $i & ".sgd")
      let sink = openDiskSink(path)
      let copied = copySection(tape, sink)
      sink.close()
      doAssert copied.endedBy == rceTapeMark and copied.blocks > 1
      doAssert copied.bytes == getFileSize(original)
      doAssert readFile(path) == readFile(original)
    let sink = openMemSink("section")
    doAssert copySection(tape, sink) == RawCopyResult(endedBy: rceTapeMark)
    doAssert copySection(tape, sink) == RawCopyResult(endedBy: rceBlankTape)

  block segy_writer_section:
    let original = tmp / "survey.sgy"
    writeSurveySegy(original)
    let d = readSegy(original)
    doAssert not d.log.isFatal
    let tape = newMemoryTape()
    var writer =
      openSegyWriter(newDeviceSink(tape), d.file, initSegyWriteOptions(d.file))
    for trace in d.traces:
      writer.writeTrace(trace)
    writer.close()
    tape.rewind()
    let path = tmp / "copied.sgy"
    let sink = openDiskSink(path)
    let copied = copySection(tape, sink)
    sink.close()
    doAssert copied.endedBy == rceTapeMark and copied.blocks > 1
    doAssert copied.bytes == getFileSize(original)
    doAssert readFile(path) == readFile(original)

when isMainModule:
  main()
