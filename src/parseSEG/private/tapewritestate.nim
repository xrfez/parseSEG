## Write history used to recover an interrupted write on the same tape handle.

type TapeWriteRun* = object
  ## The last completed file and the writes since its mark.
  mark*: int64 = -1      ## The drive position after that mark, or -1 if unknown.
  blocks*: int64         ## Successful blocks since the mark.
  fullAdvance*: int = -1 ## Maximum items the failed write could have added.

proc acceptBlock*(run: var TapeWriteRun) =
  ## A successful write after a full result starts a new run at an uncertain position.
  if run.fullAdvance >= 0:
    run = TapeWriteRun()
  inc run.blocks

proc acceptMark*(run: var TapeWriteRun; dev: auto) =
  ## Remember the drive's actual position without making a successful write fail.
  mixin position
  run = TapeWriteRun()
  try:
    run.mark = dev.position()
  except CatchableError:
    discard
