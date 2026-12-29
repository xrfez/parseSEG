## ImageTape positions and reads must match MemoryTape, including after errors
## and across two consecutive marks. Fixtures include SIMH framing and sparse
## records whose trailers and marks lie beyond 4 GiB.
## Removing the short-buffer check fails positioning. Ending the read at the
## second mark fails the middle-mark read. Omitting the end-of-data jump fails
## the random walk. Removing the framing checks breaks the gap and damage fixtures.
## Propagating a damaged next header from status loses the known position.
## Checking the buffer before the image size reports a cut record as oversized.
## Removing the record backends' open checks crashes reads and writes after close.
## Removing the failed-sink check accepts a small record after /dev/full rejects a
## large one. Adding a close check before cached end-of-data or to the inherited
## seek makes either operation raise after close.

import std/[assertions, os, random, strutils, tempfiles]
import parseSEG

template expectIo(message: string, body: untyped) =
  block:
    try:
      body
      doAssert false, "expected IOError from " & astToStr(body)
    except IOError as e:
      doAssert e.msg == message, e.msg

proc writeImage(path: string, items: openArray[TapeItem], padOdd = true) =
  let sink = openTapeImageSink(path, padOdd)
  defer:
    sink.close()
  for item in items:
    case item.kind
    of tiBlock:
      sink.writeRecord(item.data)
    of tiMark:
      sink.writeTapeMark()

proc referenceTape(items: seq[TapeItem]): TapeDevice =
  let tape = newMemoryTape(items)
  tape.writeProtected = true
  result = tape

proc compareStatus(image, memory: TapeDevice, context: string) =
  let actual = image.status()
  let expected = memory.status()
  doAssert actual == expected, context & ": " & $actual & " != " & $expected

proc compareRead(image, memory: TapeDevice, capacity: int, context: string) =
  var a = newSeq[byte](capacity)
  var b = newSeq[byte](capacity)
  var n = -1
  var m = -1
  var expected = rkEndOfData
  var oversized = false
  try:
    expected = memory.readBlock(b, m)
  except IOError:
    oversized = true
  if oversized:
    try:
      discard image.readBlock(a, n)
      doAssert false, context & ": oversized block must raise"
    except IOError as e:
      doAssert "read buffer" in e.msg, e.msg
  else:
    doAssert image.readBlock(a, n) == expected, context & ": record kind"
  doAssert n == m and a == b, context & ": block bytes or length"
  compareStatus(image, memory, context)

proc compareSpace(image, memory: TapeDevice, count: int, context: string) =
  var ended = false
  try:
    memory.spaceFiles(count)
  except TapeEndError:
    ended = true
  if ended:
    doAssertRaises TapeEndError:
      image.spaceFiles(count)
  else:
    image.spaceFiles(count)
  compareStatus(image, memory, context)

proc checkDamage(image: TapeDevice, path: string, offset: int, reason: string) =
  var n = -1
  var buf: array[16, byte]
  let expected = TapeStatus(fileNumber: 1, blockNumber: 1, writeProtected: true)
  for operation in 0 .. 2:
    image.rewind()
    doAssert image.readBlock(buf, n) == rkTapeMark
    doAssert image.readBlock(buf, n) == rkData
    doAssert image.status() == expected, reason & ": position before damage"
    try:
      case operation
      of 0:
        discard image.readBlock(buf, n)
      of 1:
        image.spaceFiles(1)
      else:
        image.spaceToEndOfData()
      doAssert false, reason & ": damaged image must raise"
    except TapeEndError:
      doAssert false, reason & ": damage reported as an end of tape"
    except IOError as e:
      doAssert path & ": byte " & $offset & ":" in e.msg and reason in e.msg, e.msg
    doAssert image.status() == expected,
      reason & ": position after failed operation " & $operation

when defined(posix):
  proc checkLargeImage(path: string) =
    const
      blockSize = 0x0FFF_FFFE
      lengthWord = "\xFE\xFF\xFF\x0F"
      mark = "\0\0\0\0"
      records = 16
    block fixture:
      let f = open(path, fmWrite)
      defer:
        f.close()
      for _ in 1 .. records:
        f.write(lengthWord)
        f.setFilePos(blockSize, fspCur)
        f.write(lengthWord)
      f.write(mark & "\x01\0\0\0z\0\x01\0\0\0" & mark)
    doAssert getFileSize(path) > (1'i64 shl 32)
    let image: ImageTape = openImageTape(path)
    defer:
      image.close()
    image.spaceFiles(1)
    var buf: array[1, byte]
    var n: int
    doAssert image.readBlock(buf, n) == rkData and n == 1 and buf[0] == byte 'z'
    image.spaceFiles(-1)
    doAssert image.status().blockNumber == records, "large image lost its block count"
    doAssert image.readBlock(buf, n) == rkTapeMark, "large image lost its mark offset"
    image.spaceToEndOfData()
    doAssert image.status().fileNumber == 2 and image.status().atEndOfData

proc main*() =
  let tmp = createTempDir("parseseg-timagetape-", "")
  defer:
    removeDir(tmp)
  let path = tmp / "first.tap"

  block closed_image_source:
    writeImage(path, @[TapeItem(kind: tiBlock, data: @[1'u8]), TapeItem(kind: tiMark)])
    let src = openTapeImageSource(path)
    var buf: seq[byte]
    doAssert src.seekForward(1) == -1 and src.offset == 0
    doAssert src.readRecord(buf) == rkData
    src.close()
    src.close()
    let message = path & ": the file is closed"
    expectIo(message):
      discard src.readRecordImpl(buf, 1)
    expectIo(message):
      discard src.readRecord(buf)
    doAssert src.seekForward(1) == -1
    var cursor = initRecordCursor(src)
    expectIo(message):
      discard cursor.skip(1)
    doAssert src.offset == 10 and src.dataOffset == 4
    doAssert src.recordIndex == 1 and src.fileIndex == 0 and buf == @[1'u8]

  block closed_image_source_at_end:
    writeImage(path, @[TapeItem(kind: tiMark), TapeItem(kind: tiMark)])
    let src = openTapeImageSource(path)
    var buf: seq[byte]
    doAssert src.readRecord(buf) == rkTapeMark
    doAssert src.readRecord(buf) == rkEndOfData
    doAssert src.readRecord(buf) == rkEndOfData
    src.close()
    doAssert src.readRecord(buf) == rkEndOfData
    doAssert src.atEnd and src.offset == 8 and src.recordIndex == 0 and
      src.fileIndex == 1

  block closed_image_sink:
    let sink = openTapeImageSink(path)
    sink.writeRecord([1'u8])
    sink.writeTapeMark()
    sink.close()
    sink.close()
    let message = path & ": the file is closed"
    expectIo(message):
      sink.writeRecordImpl([2'u8])
    expectIo(message):
      sink.writeRecord([2'u8])
    expectIo(message):
      sink.writeTapeMarkImpl()
    expectIo(message):
      sink.writeTapeMark(2)
    doAssert sink.offset == 14 and sink.recordIndex == 1 and sink.fileIndex == 1
    doAssert getFileSize(path) == 14

  when defined(linux):
    block failed_image_sink:
      let sink = openTapeImageSink("/dev/full")
      sink.writeTapeMark() # Buffered by stdio before the large record fails.
      doAssertRaises IOError:
        sink.writeRecord(newSeq[byte](1 shl 20))
      let position = (sink.offset, sink.recordIndex, sink.fileIndex)
      const message = "an earlier write failed: /dev/full is incomplete"
      expectIo(message):
        sink.writeRecordImpl([1'u8])
      expectIo(message):
        sink.writeRecord([1'u8])
      expectIo(message):
        sink.writeTapeMarkImpl()
      expectIo(message):
        sink.writeTapeMark()
      expectIo(message):
        sink.writeTapeMark(2)
      doAssert (sink.offset, sink.recordIndex, sink.fileIndex) == position
      sink.close()
      sink.close()
      expectIo("/dev/full: the file is closed"):
        sink.writeRecord([1'u8])

  block positioning:
    let items = @[
      dataBlock([1'u8, 2]),
      tapeMark(),
      dataBlock([3'u8]),
      tapeMark(),
      dataBlock([4'u8, 5, 6]),
      tapeMark(),
      tapeMark(),
    ]
    writeImage(path, items)
    let image: TapeDevice = openImageTape(path)
    defer:
      image.close()
    let memory = referenceTape(items)
    compareStatus(image, memory, "opening")
    compareSpace(image, memory, 2, "forward to section three")
    compareRead(image, memory, 2, "oversized block")
    compareRead(image, memory, 3, "retry block")
    compareSpace(image, memory, -1, "before previous mark")
    compareRead(image, memory, 0, "read previous mark")
    compareSpace(image, memory, 5, "past end of data")
    compareSpace(image, memory, -1, "back from end of data")
    image.rewind()
    memory.rewind()
    compareStatus(image, memory, "rewound")
    compareSpace(image, memory, -1, "past beginning")
    compareSpace(image, memory, 1, "forward after beginning error")
    compareSpace(image, memory, low(int), "largest backward skip")
    image.spaceToEndOfData()
    memory.spaceToEndOfData()
    compareStatus(image, memory, "jump to end of data")
    let original = readFile(path)
    for writeMark in [false, true]:
      try:
        if writeMark:
          image.writeTapeMarks(1)
        else:
          image.writeBlock([0'u8])
        doAssert false, "image write must raise"
      except TapeProtectedError as e: # A plain `IOError` here ends the test.
        doAssert path in e.msg and "write protected" in e.msg, e.msg
    compareStatus(image, memory, "after refused writes")
    doAssert readFile(path) == original
    image.close()
    doAssertRaises IOError:
      discard image.status()

  block consecutive_marks_and_independent_images:
    let items = @[dataBlock([1'u8]), tapeMark(), tapeMark(), dataBlock([2'u8])]
    let second = tmp / "second.tap"
    writeImage(path, items, padOdd = false)
    writeImage(second, [tapeMark()])
    let image: TapeDevice = openImageTape(path, padOdd = false)
    let other: TapeDevice = openImageTape(second)
    defer:
      other.close()
      image.close()
    let memory = referenceTape(items)
    let otherMemory = referenceTape(@[tapeMark()])
    for step in 0 .. 4:
      compareRead(image, memory, 1, "middle marks read " & $step)
      compareRead(other, otherMemory, 0, "one-mark image read " & $step)
    compareSpace(other, otherMemory, -1, "rewind over sole mark")
    compareStatus(image, memory, "other image moved")
    other.close()
    compareRead(image, memory, 1, "first image after closing second")
    image.rewind()
    for (expected, payload) in [
      (rceTapeMark, "\1"), (rceTapeMark, ""), (rceBlankTape, "\2")
    ]:
      let output = tmp / "section.raw"
      let sink = openDiskSink(output)
      let copied = copySection(image, sink)
      sink.close()
      doAssert copied.endedBy == expected and readFile(output) == payload,
        "copySection must read past the empty section"

  block gap_and_medium:
    const
      gap = "\xFE\xFF\xFF\xFF"
      halfAndGap = "\xFF\xFF" & gap
      rec = "\x02\0\0\0ab\x02\0\0\0"
      mark = "\0\0\0\0"
      endMedium = "\xFF\xFF\xFF\xFF"
    writeFile(path, halfAndGap & mark & gap & mark & rec & gap & endMedium & "ignored")
    let image: TapeDevice = openImageTape(path)
    defer:
      image.close()
    let memory =
      referenceTape(@[tapeMark(), tapeMark(), dataBlock([byte 'a', byte 'b'])])
    compareStatus(image, memory, "leading gap")
    compareSpace(image, memory, 2, "spacing past gaps and marks")
    compareSpace(image, memory, -1, "before mark following a gap")
    compareRead(image, memory, 2, "mark following a gap")
    compareRead(image, memory, 2, "block after gaps")
    compareRead(image, memory, 2, "end-of-medium word")
    compareRead(image, memory, 2, "repeated end-of-medium read")
    compareSpace(image, memory, -2, "back across the leading gap")
    compareStatus(image, memory, "before first mark")

  block damaged_images:
    const goodPrefix = "\0\0\0\0\x02\0\0\0ab\x02\0\0\0"
    for (suffix, offset, reason) in [
      ("\xFF\xFF\xFF\x0F", 4, "ends inside a 268435455-byte record"),
      ("\x02\0", 0, "record header"),
      ("\x04\0\0\0ab", 4, "4-byte record"),
      ("\x01\0\0\0a", 5, "record padding"),
      ("\x02\0\0\0ab", 6, "record trailer"),
      ("\x02\0\0\0ab\x02\0", 6, "record trailer"),
      ("\x02\0\0\0ab\x03\0\0\0", 6, "does not match header"),
      ("\x02\0\0\x80", 0, "record class"),
      ("\xFE\xFF\xFF\xFF\xFF\xFF", 4, "record header"),
    ]:
      writeFile(path, goodPrefix & suffix)
      let image: TapeDevice = openImageTape(path)
      defer:
        image.close()
      checkDamage(image, path, goodPrefix.len + offset, reason)
    doAssertRaises IOError:
      discard openImageTape(tmp / "missing.tap")

  block random_walk:
    var rng = initRand(731)
    for fixture in 0 .. 20:
      var items: seq[TapeItem] = @[]
      if fixture > 0:
        for _ in 1 .. rng.rand(20):
          if rng.rand(2) == 0:
            items.add tapeMark()
          else:
            var data = newSeq[byte](rng.rand(1 .. 21))
            for b in data.mitems:
              b = byte(rng.rand(255))
            items.add dataBlock(data)
      let padOdd = fixture mod 2 == 0
      writeImage(path, items, padOdd)
      let image: TapeDevice = openImageTape(path, padOdd)
      defer:
        image.close()
      let memory = referenceTape(items)
      for step in 0 ..< 100:
        let context = "random fixture " & $fixture & ", step " & $step
        case rng.rand(6)
        of 0:
          image.rewind()
          memory.rewind()
        of 1:
          image.spaceToEndOfData()
          memory.spaceToEndOfData()
        of 2, 3, 4:
          compareSpace(image, memory, rng.rand(-4 .. 4), context)
        else:
          compareRead(image, memory, rng.rand(0 .. 24), context)
        compareStatus(image, memory, context)

  when defined(posix):
    checkLargeImage(tmp / "large.tap")

when isMainModule:
  main()
