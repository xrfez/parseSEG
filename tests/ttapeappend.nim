## A short jump, a false blank with the end flag set and a backward skip past the
## requested mark used to permit a write in front of data. Passing only the kind
## also let a moved head join two sections. Removing each position comparison
## separately breaks the boundary, mark, opening, skip or final position checks.
## Without its range check the proof moves the head for a point the caller changed, and
## `low(int64)` ends in an `OverflowDefect`.

import std/[assertions, os, strutils, tempfiles]
import parseSEG/io/[tapedevice, tapeappend, tapeimage, records]
import parseSEG/segd/headers
from parseSEG/model/sections import sectionContent

when defined(linux):
  from ./utils/tapelinuxfake import testLinuxAppend
when not defined(windows):
  from ./utils/tapewinfake import testWindowsAppend

const ChangedTape = "The tape is not where it was left. Nothing was written."

type
  Fault = enum
    none
    failure
    boundary
    falseBlank
    toStart
    tooFar
    noMove
    shortJump

  Script = ref object of TapeDevice
    tape: MemoryTape
    calls, faultAt, reads, jumps: int
    fault: Fault
    blank, ignoreMarks, unknown, startFailed: bool

proc step(d: Script): Fault =
  inc d.calls
  result = if d.calls == d.faultAt: d.fault else: none
  case result
  of failure:
    raise newException(IOError, "drive failure")
  of boundary:
    raise newException(TapeEndError, "unexpected boundary")
  else:
    discard

method spaceToEndOfData(d: Script) {.gcsafe, raises: [CatchableError].} =
  inc d.jumps
  case d.step()
  of noMove:
    discard
  of shortJump:
    d.tape.pos = max(0, d.tape.len - 1)
  of toStart:
    d.tape.pos = 0
  else:
    d.tape.spaceToEndOfData()

method spaceFiles(d: Script, count: int) {.gcsafe, raises: [CatchableError].} =
  if count < 0 and d.tape.pos == 0 and d.calls + 1 == d.faultAt:
    d.startFailed = true
  case d.step()
  of noMove:
    discard
  of toStart:
    d.tape.pos = 0
  of tooFar:
    d.tape.spaceFiles(count + (if count > 0: 1 else: -1))
  else:
    d.tape.spaceFiles(count)

method position(d: Script): int64 {.gcsafe, raises: [CatchableError].} =
  discard d.step()
  result = d.tape.position()
  if d.ignoreMarks:
    result -= d.tape.status().fileNumber

method status(d: Script): TapeStatus {.gcsafe, raises: [CatchableError].} =
  discard d.step()
  result = d.tape.status()
  if d.blank:
    result.atEndOfData = true
  if d.unknown:
    result.fileNumber = -1

method readBlock(
    d: Script, buf: var openArray[byte], n: var int
): RecordKind {.gcsafe, raises: [CatchableError].} =
  doAssert d.tape.pos < d.tape.len, "read at recorded end"
  inc d.reads
  case d.step()
  of falseBlank:
    d.blank = true
    n = 0
    result = rkEndOfData
  of noMove:
    let at = d.tape.pos
    result = d.tape.readBlock(buf, n)
    d.tape.pos = at
  else:
    result = d.tape.readBlock(buf, n)

proc findFailure(dev: TapeDevice): string =
  try:
    discard dev.findAppendPoint()
  except IOError as err:
    result = err.msg

proc proveFailure(dev: TapeDevice, point: TapeAppendPoint): string =
  try:
    dev.proveAppendPoint(point)
  except IOError as err:
    result = err.msg

proc checkWrite(t: MemoryTape, items: seq[TapeItem], at: int, kind: TapeAppendKind) =
  let head = t.pos
  if kind == takUnterminated:
    t.writeTapeMarks(1)
  t.writeBlock([99'u8])
  t.writeTapeMarks(2)
  doAssert head == at, "write at " & $head & " instead of " & $at
  for i in 0 ..< at:
    doAssert t[i].kind == items[i].kind, "changed item " & $i
    if items[i].kind == tiBlock:
      doAssert t[i].data == items[i].data, "changed block " & $i
  let next = at + ord(kind == takUnterminated)
  doAssert t.len == next + 3 and t[next].data == @[99'u8]

proc checkAppend(
    items: seq[TapeItem], kind: TapeAppendKind, section, at: int, prefix: seq[seq[byte]]
) =
  let expected = TapeAppendPoint(
    kind: kind,
    sectionNumber: section,
    blocks: prefix,
    endPosition: items.len,
    position: at,
  )
  var calls = 0
  for moved in 0 .. items.len:
    let d = Script(tape: newMemoryTape(items))
    let point = d.findAppendPoint()
    doAssert point == expected, "wrong append point " & $point
    doAssert d.tape.pos == at, "find left the head in the wrong place"
    d.tape.pos = moved
    let reads = d.reads
    let jumps = d.jumps
    d.proveAppendPoint(point)
    doAssert d.reads == reads and d.jumps == jumps + 1,
      "proof must jump without reading"
    d.tape.checkWrite(items, at, kind)
    calls = d.calls

  # Fault each call on the successful path in turn, including every position query.
  for i in 1 .. calls:
    for fault in failure .. shortJump:
      let d = Script(tape: newMemoryTape(items), faultAt: i, fault: fault)
      try:
        let point = d.findAppendPoint()
        doAssert point.position == at and d.tape.pos == at,
          "find accepted a wrong position"
        d.proveAppendPoint(point)
        d.tape.checkWrite(items, at, point.kind)
        doAssert point == expected, "fault changed the confirmed append point"
        # Position zero proves the start, however the backward skip from there fails.
        doAssert fault != failure or d.startFailed, "drive failure ignored"
      except IOError:
        doAssert d.calls >= i, "fault was never reached"

proc main*() =
  let a = dataBlock([1'u8, 2])
  let b = dataBlock([3'u8])
  let c = dataBlock([4'u8])
  let d = dataBlock([5'u8])
  let mark = tapeMark()
  let label = SegdStorageUnitLabel(
    storageUnitSeqNum: "1",
    revision: "SD2.1",
    structure: "RECORD",
    serialNumber: "ABC123",
  ).encoded()

  when defined(linux):
    testLinuxAppend()
  when not defined(windows):
    testWindowsAppend()

  checkAppend(@[], takBlank, 0, 0, @[])
  let labelled = @[dataBlock(label), mark]
  checkAppend(labelled, takSingleMark, 1, 2, @[@label])
  let point = newMemoryTape(labelled).findAppendPoint()
  doAssert sectionContent(point.blocks).serialNumber == "ABC123"
  checkAppend(@[a], takUnterminated, 1, 1, @[a.data])
  checkAppend(@[a, mark], takSingleMark, 1, 2, @[a.data])
  checkAppend(@[a, mark, mark], takClosingMarks, 1, 2, @[a.data])
  checkAppend(@[a, mark, mark, mark], takClosingMarks, 1, 2, @[a.data])
  checkAppend(@[a, mark, mark, mark, mark, mark], takClosingMarks, 1, 2, @[a.data])
  checkAppend(
    @[a, mark, mark, b, c, d, a, mark, mark],
    takClosingMarks,
    3,
    8,
    @[b.data, c.data, d.data],
  )
  checkAppend(
    @[a, mark, mark, b, c, d, a], takUnterminated, 3, 7, @[b.data, c.data, d.data]
  )
  checkAppend(@[mark], takSingleMark, 0, 1, @[])
  checkAppend(@[mark, mark, mark], takClosingMarks, 0, 1, @[])
  checkAppend(@[a, mark, b, c], takUnterminated, 2, 4, @[b.data, c.data])

  block individualMoves:
    # On one block the first four calls jump, query, backspace to BOT and query.
    let short = @[a]
    let long = @[a, b, c, d]
    let closed = @[a, mark]
    for (items, call, fault, reason) in [
      (short, 3, boundary, "unexpected boundary"),
      (short, 3, failure, "drive failure"),
      (short, 5, noMove, "did not advance by one block"),
      (short, 7, noMove, "last section did not end as expected"),
      (long, 11, noMove, "last section did not end as expected"),
      (long, 11, boundary, "forward skip missed"),
      # Crossing the closing mark adds one more skip and query before the opening.
      (closed, 9, noMove, "forward skip missed"),
      (closed, 11, noMove, "does not count tape marks"),
      (closed, 13, noMove, "does not count tape marks"),
      (closed, 13, falseBlank, "does not count tape marks"),
    ]:
      let dev = Script(tape: newMemoryTape(items), faultAt: call, fault: fault)
      let message = dev.findFailure()
      doAssert reason in message,
        "call " & $call & " expected " & reason & ", got " & message

  block noPosition:
    let dev = TapeDevice(name: "drive")
    try:
      discard dev.position()
      doAssert false, "missing position accepted"
    except IOError as err:
      doAssert err.msg == "drive: the drive cannot report its position"
    let (file, path) = createTempFile("append", ".tap")
    file.close()
    defer:
      removeFile(path)
    let image = openImageTape(path)
    defer:
      image.close()
    doAssert "the drive cannot report its position" in image.findFailure(),
      "image accepted"

  block noMarkCount:
    for items in [@[a, mark], @[mark], @[a, mark, mark], @[a, mark, b, c]]:
      let dev = Script(tape: newMemoryTape(items), ignoreMarks: true)
      doAssert "the drive's position does not count tape marks" in dev.findFailure(),
        "accepted a drive that ignores marks"

  block unknownNumber:
    for items in [@[a, mark, b], @[a, mark, b, mark, mark]]:
      let dev = Script(tape: newMemoryTape(items), unknown: true)
      let point = dev.findAppendPoint()
      doAssert point.sectionNumber == -1 and point.blocks == @[b.data]

  block changedEnd:
    let tape = newMemoryTape(@[a, mark, mark])
    let point = tape.findAppendPoint()
    tape.spaceToEndOfData()
    tape.writeBlock(b.data)
    doAssert tape.proveFailure(point) == ChangedTape, "changed end accepted"
    doAssert tape.pos == tape.len, "backspaced after an end mismatch"

  block changedPoint:
    let dev = Script(tape: newMemoryTape(@[a, mark, mark]))
    let point = dev.findAppendPoint()
    dev.tape.pos = 1
    let calls = dev.calls
    for position in [low(int64), -1'i64, point.endPosition + 1, high(int64)]:
      var changed = point
      changed.position = position
      doAssert dev.proveFailure(changed) == ChangedTape,
        "accepted position " & $position
      doAssert dev.calls == calls and dev.tape.pos == 1,
        "moved for position " & $position
    for ending in [low(int64), -1'i64, point.position - 1]:
      var changed = point
      changed.endPosition = ending
      doAssert dev.proveFailure(changed) == ChangedTape, "accepted end " & $ending
      doAssert dev.calls == calls and dev.tape.pos == 1, "moved for end " & $ending
    dev.proveAppendPoint(point)

  block tooLarge:
    let tape = newMemoryTape(@[dataBlock(newSeq[byte](DefaultMaxBlockSize + 1)), mark])
    doAssert "read buffer" in tape.findFailure(), "oversize opening block accepted"

when isMainModule:
  main()
