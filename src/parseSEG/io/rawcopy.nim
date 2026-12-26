## Copies one section of a tape without interpreting seismic data.

import ../common/progress
import ../private/progressticker
import ./[records, tapedevice]

type
  RawCopyEnd* = enum
    ## How far a raw tape copy got.
    rceIncomplete ## No end reached (the copy failed or was cancelled).
    rceTapeMark ## The copy stopped after consuming a tape mark.
    rceBlankTape
      ## The input reported end of recorded data. Check `blocks`: the
      ## last section may hold data and lack its mark.

  RawCopyResult* = object
    ## Data accepted by the sink during this call, excluding tape marks. A sink
    ## may buffer: the data is stored only when its `close` returned without an
    ## error.
    endedBy*: RawCopyEnd ## How the copy ended.
    bytes*: int64 ## Total payload bytes accepted.
    blocks*: int64 ## Number of data blocks accepted.
    largestBlock*: int ## Largest data block in bytes, or zero when empty.

proc copySection*(
    dev: TapeDevice,
    sink: RecordSink,
    copied: var RawCopyResult,
    maxBlockSize: Positive = DefaultMaxBlockSize,
    progress: Progress = nil,
) =
  ## Copies blocks from the current head to the next tape mark or blank tape.
  ## Consumes a tape mark without writing it. Consecutive marks delimit empty
  ## sections. The caller owns both handles.
  ##
  ## Resets `copied` on entry and updates it after each successful write. Read
  ## and write errors propagate unchanged. A block larger than `maxBlockSize`
  ## bytes raises the device's `IOError`.
  ##
  ## On return the whole section is in the sink and its mark, if present, is
  ## consumed. At `rceBlankTape`, check `blocks`. The last section may hold data
  ## and lack its mark. A failed `close` loses only the output.
  ##
  ## If the copy raises, including on cancellation, the output is incomplete
  ## and the head is inside the section. Discard the output. To retry section
  ## `n` (counting from one), call `dev.rewind()`, then `dev.spaceFiles(n - 1)`
  ## and copy into a new file.
  ##
  ## `progress` reports copied bytes (total unknown) before the first read and
  ## about every MiB. Returning false there raises `SegCancelledError` before the
  ## next read. A last call with `(-1, -1)` reports completion. Its answer is
  ## ignored because the section is complete.
  copied = RawCopyResult()
  var tk = initProgressTicker(progress, -1)
  var buf = newSeqUninit[byte](maxBlockSize)
  while true:
    if not tk.tick(copied.bytes):
      raiseCancelled()
    var n = 0
    case dev.readBlock(buf, n)
    of rkData:
      sink.writeRecord(buf.toOpenArray(0, n - 1))
      copied.bytes += n
      inc copied.blocks
      copied.largestBlock = max(copied.largestBlock, n)
    of rkTapeMark:
      copied.endedBy = rceTapeMark
      break
    of rkEndOfData:
      copied.endedBy = rceBlankTape
      break
  discard tk.finish() # the end is already read: nothing is left to cancel

proc copySection*(
    dev: TapeDevice,
    sink: RecordSink,
    maxBlockSize: Positive = DefaultMaxBlockSize,
    progress: Progress = nil,
): RawCopyResult =
  ## Copies one tape section and returns its end and block counts. Follows the
  ## contract of the overload that takes `copied`. Use that one to retain the
  ## counts on failure or cancellation.
  ##
  ## On return the whole section is in the sink and its mark, if present, is
  ## consumed. At `rceBlankTape`, check `blocks`. The last section may hold data
  ## and lack its mark. A failed `close` loses only the output.
  ##
  ## If the copy raises, including on cancellation, the output is incomplete
  ## and the head is inside the section. Discard the output. To retry section
  ## `n` (counting from one), call `dev.rewind()`, then `dev.spaceFiles(n - 1)`
  ## and copy into a new file.
  copySection(dev, sink, result, maxBlockSize, progress)
