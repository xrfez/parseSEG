## Locate and recheck a tape append point using the drive's own position.
## Only matching positions permit a write. A read can only rule it out.
## If the drive reports a wrong position, or its end of data stands in front of older data
## (a tape written or erased in its middle), a write can overwrite recorded data.

import records, tapedevice

type
  TapeAppendKind* = enum
    ## The closing pattern at the end of recorded data.
    takClosingMarks ## Two or more closing marks. Keep the first.
    takBlank ## Blank tape at the beginning.
    takSingleMark ## One closing mark. Keep it as the separator.
    takUnterminated ## Data ends without a mark. Write a separator before appending data.

  TapeAppendPoint* = object
    ## The end of the recorded data the drive can reach, and how its last section opens.
    kind*: TapeAppendKind ## Closing pattern at the append point.
    endPosition*: int64 ## Blocks and marks before that end.
    position*: int64 ## Blocks and marks to keep before the first write.
    sectionNumber*: int ## Last nonempty section from one, zero if none, -1 if unknown.
    blocks*: seq[seq[byte]]
      ## Up to three opening blocks of that section for `sectionContent`.

const
  OpeningBlockCount = 3
  MarkCountError = "the drive's position does not count tape marks"
  ChangedTape = "The tape is not where it was left. Nothing was written."

func inWords(kind: RecordKind): string =
  case kind
  of rkData: "a data block"
  of rkTapeMark: "a tape mark"
  of rkEndOfData: "blank tape"

proc readItem(
    dev: TapeDevice, buf: var seq[byte], expected: RecordKind, at: int64
): int =
  let item = dev.readBlock(buf, result)
  if item != expected:
    raise newException(
      IOError,
      if expected == rkTapeMark:
        MarkCountError
      else:
        "expected a data block, read " & item.inWords,
    )
  if dev.position() != at + 1:
    raise newException(
      IOError,
      if expected == rkTapeMark:
        MarkCountError
      else:
        "the drive's position did not advance by one block",
    )

proc lastSection(
    dev: TapeDevice, buf: var seq[byte], ending: int64, marks: var int
): int64 =
  # A one-item backward skip crosses a closing mark. A longer skip lands before
  # the mark that opens the last section. Only a boundary at zero starts section one.
  var at = ending
  while true:
    try:
      dev.spaceFiles(-1)
    except CatchableError:
      # At the start of the tape a driver that lost its file number reports a plain I/O error.
      if dev.position() != 0:
        raise
      return 0
    let before = dev.position()
    if before >= at:
      raise newException(IOError, MarkCountError)
    if before != at - 1:
      discard dev.readItem(buf, rkTapeMark, before)
      return before + 1
    inc marks
    at = before

proc readOpening(
    dev: TapeDevice,
    buf: var seq[byte],
    start, finish: int64,
    closed: bool,
    blocks: var seq[seq[byte]],
) =
  for i in 0 ..< min(finish - start, OpeningBlockCount):
    let size = dev.readItem(buf, rkData, start + i)
    blocks.add buf[0 ..< size]

  var reachedEnd = false
  try:
    dev.spaceFiles(1)
  except TapeEndError:
    reachedEnd = true
  if reachedEnd == closed:
    raise newException(IOError, "the last section did not end as expected")
  if dev.position() != finish + ord(closed):
    raise newException(IOError, "the forward skip missed the end of the last section")
  if closed:
    # The skip passed the first closing mark. Include it in the forward check.
    dev.spaceFiles(-1)
    if dev.position() != finish:
      raise newException(IOError, MarkCountError)

proc restore(dev: TapeDevice, point: TapeAppendPoint) =
  # A second jump also catches a short initial jump during discovery.
  dev.spaceToEndOfData()
  if dev.position() != point.endPosition:
    raise newException(IOError, "the end position changed")
  let back = point.endPosition - point.position
  if back > 0:
    dev.spaceFiles(-int(back))
  if dev.position() != point.position:
    raise newException(IOError, "the head missed the append point")

proc findAppendPoint*(dev: TapeDevice): TapeAppendPoint =
  ## Jumps to the end of the recorded data the drive can reach and checks the closing
  ## marks against the drive's position. Reads up to three opening blocks of the last
  ## nonempty section. Leaves the head after the first closing mark or at the end if
  ## there are none.
  ## Raises `IOError` with the reason if the drive cannot report a position, does
  ## not count marks or fails a check. On failure the head position is unspecified.
  ## Call `proveAppendPoint` with the result immediately before writing.
  try:
    dev.spaceToEndOfData()
    result = TapeAppendPoint(endPosition: dev.position())
    var buf = newSeqUninit[byte](DefaultMaxBlockSize)
    var marks = 0
    let start = dev.lastSection(buf, result.endPosition, marks)
    let finish = result.endPosition - marks
    if start < finish:
      let file =
        if start == 0:
          0
        else:
          dev.status().fileNumber
      result.sectionNumber =
        if file < 0:
          -1
        else:
          file + 1
      dev.readOpening(buf, start, finish, marks > 0, result.blocks)
    for at in finish ..< result.endPosition:
      discard dev.readItem(buf, rkTapeMark, at)

    result.kind =
      if marks >= 2:
        takClosingMarks
      elif marks == 1:
        takSingleMark
      elif result.endPosition == 0:
        takBlank
      else:
        takUnterminated
    result.position = result.endPosition - max(marks - 1, 0)
    dev.restore(result)
  except CatchableError as err:
    raise newException(
      IOError, "The end of the data could not be found (" & err.msg & ").", err
    )

proc proveAppendPoint*(dev: TapeDevice, point: TapeAppendPoint) =
  ## Pass the unchanged result of `findAppendPoint` for this tape. Jumps back to the
  ## recorded end, compares its position, steps back over any surplus closing marks
  ## and verifies the append position without reading. Write only after success.
  ## A point whose `position` is outside `0..endPosition` raises `IOError` before any move.
  ## A mismatch or drive failure raises `IOError` and leaves the head position unspecified.
  try:
    if point.position notin 0'i64 .. point.endPosition:
      raise
        newException(IOError, "the append point is not between the start and the end")
    dev.restore(point)
  except CatchableError as err:
    raise newException(IOError, ChangedTape, err)
