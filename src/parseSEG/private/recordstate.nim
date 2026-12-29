## Open checks for disk and tape image records.

type SinkState* = enum
  ## State of a record sink with a file handle.
  ssClosed
  ssOpen
  ssFailed

proc requireOpen*(handle: File | SinkState, name: string) {.inline.} =
  ## Raises `IOError` for a closed file or a failed sink.
  let unavailable =
    when handle is SinkState:
      handle != ssOpen
    else:
      handle == nil
  if unavailable:
    when handle is SinkState:
      if handle == ssFailed:
        raise
          newException(IOError, "an earlier write failed: " & name & " is incomplete")
    raise newException(IOError, name & ": the file is closed")
