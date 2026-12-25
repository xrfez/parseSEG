## Write history used to recover an interrupted write on the same tape handle.

const LostPositionRefusal* = "the drive was reset or its tape changed: rewind, or prove the " &
  "append position, before writing"
  ## Why a write is refused after the drive reported that its position is lost.

type TapeWriteRun* = object
  ## The last completed file and the writes since its mark.
  mark*: int64 = -1 ## The drive position after that mark, or -1 if unknown.
  blocks*: int64    ## Successful blocks since the mark.
  full*: bool       ## A write since the mark reported a full tape.
  fullBlocks*: int  ## Blocks the last failed block write could have added.
  fullMarks*: int   ## Marks the failed mark writes could have added.

proc acceptBlock*(run: var TapeWriteRun) =
  ## A successful write after a full result starts a new run at an uncertain position.
  if run.full:
    run = TapeWriteRun()
  inc run.blocks

proc refuseBlock*(run: var TapeWriteRun; advance: int) =
  ## A full result for a block. Up to `advance` blocks can be on the tape all the same.
  run.full = true
  run.fullBlocks = advance

proc refuseMarks*(run: var TapeWriteRun; count: int) =
  ## A full result for `count` marks. Any number of them can be on the tape all the same.
  run.full = true
  run.fullMarks += count

proc acceptMark*(run: var TapeWriteRun; position: int64) =
  ## A successful mark at the end of a file. `position` is the drive's own position after
  ## it, -1 if the drive cannot tell.
  run = TapeWriteRun(mark: position)
