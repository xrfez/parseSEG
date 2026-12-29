## Tape-image files in the SIMH `.tap` format, which preserve record lengths
## and tape marks.
##
## Layout: each record is `len (u32 LE) | data | len (u32 LE)`; a tape mark is
## a single zero length word; `0xFFFFFFFF` marks end of medium and
## `0xFFFFFFFE` an erase gap (skipped). A gap overwritten off the 4-byte
## grid leaves half a gap marker, read as `0xFFFEFFFF` with the first half
## of the next: 2 bytes are passed and the read is aligned again (SIMH's
## `MTR_GAP` and `MTR_FHGAP`). In the standard SIMH format odd
## records are padded with one zero byte (not counted in `len`); E11 images
## are not padded (`padOdd = false`). The top 4 bits of `len` are a record
## class; class 0 is good data. For a `TapeImageSource`, any other class and
## a trailer word that differs from its header word raise `SegUnlocatableError` (`dcTapeLayout`):
## where the next record starts is then unknown, so readers stop there with a
## fatal entry.

from std/strutils import toHex
import ../common/[errors, diagnostics]
import records, tapedevice
import ../private/sharedfile

const
  TapMark = 0x0000_0000'u32
  TapEndOfMedium = 0xFFFF_FFFF'u32
  TapGap = 0xFFFF_FFFE'u32
  TapHalfGap = 0xFFFE_FFFF'u32
    # the second half of a gap marker, the first half of the next
  TapClassMask = 0xF000_0000'u32

type
  SinkState = enum
    ssClosed
    ssOpen
    ssFailed

  TapeImageSource* {.acyclic.} = ref object of RecordSource
    ## Acyclic: it may be released on another thread than the one that opened it.
    f: File
    padOdd: bool

  TapeImageSink* {.acyclic.} = ref object of RecordSink ## Acyclic, as `TapeImageSource`.
    f: File
    padOdd: bool
    state: SinkState

  ImageTape* {.acyclic.} = ref object of TapeDevice
    ## Read-only tape device backed by a SIMH or E11 image. Reads report every tape mark.
    f: File
    padOdd: bool
    size, offset: int64
    marks: seq[int64] # header offsets of the marks on the BOT side of the head
    blocks: int # blocks passed in the current section; -1 after a backward seek

proc requireOpen(s: TapeImageSource | TapeImageSink) {.inline.} =
  let unavailable =
    when s is TapeImageSink:
      s.state != ssOpen
    else:
      s.f == nil
  if unavailable:
    when s is TapeImageSink:
      if s.state == ssFailed:
        raise
          newException(IOError, "an earlier write failed: " & s.name & " is incomplete")
    raise newException(IOError, s.name & ": the file is closed")

func le32(b: openArray[byte]): uint32 =
  uint32(b[0]) or (uint32(b[1]) shl 8) or (uint32(b[2]) shl 16) or (uint32(b[3]) shl 24)

proc openImageFile(path: string): File =
  if not openShared(result, path, fmRead):
    raise newException(IOError, "cannot open for reading: " & path)

proc openTapeImageSource*(path: string, padOdd = true): TapeImageSource =
  ## Opens a tape image for reading. Raises `IOError` if it cannot be opened.
  ## `padOdd` false reads E11 images, whose odd records have no pad byte.
  TapeImageSource(f: openImageFile(path), name: path, padOdd: padOdd)

proc readWord(
    f: File, offset: var int64, what: string, atEofOk: bool, word: var uint32
): bool =
  ## Reads a length word into `word`. Returns false at a clean end of file
  ## when `atEofOk`; raises `SegTruncatedError` on a partial word.
  var w: array[4, byte]
  let n = readBuffer(f, addr w[0], w.len)
  if n == 0 and atEofOk:
    result = false
  elif n < w.len:
    raiseTruncated("tape image ends inside " & what, offset)
  else:
    offset += w.len
    word = le32(w)
    result = true

proc readHeader(f: File, offset: var int64, word: var uint32): RecordKind =
  while true:
    let start = offset
    let ok = readWord(f, offset, "a record header", atEofOk = true, word)
    if not ok or word == TapEndOfMedium:
      return rkEndOfData
    case word
    of TapGap:
      discard
    of TapHalfGap:
      # Back to the middle of the word: the next gap marker starts there.
      setFilePos(f, -2, fspCur)
      offset -= 2
    of TapMark:
      return rkTapeMark
    else:
      if (word and TapClassMask) != 0:
        raiseUnlocatable(
          dcTapeLayout,
          "tape image record class 0x" & toHex(word shr 28, 1) &
            " (bad or private record) is not supported",
          start,
        )
      return rkData

proc truncatedBlock(n: int, offset: int64) {.noreturn.} =
  raiseTruncated("tape image ends inside a " & $n & "-byte record", offset)

proc readPayload(f: File, offset: var int64, data: pointer, n: int) =
  if readBuffer(f, data, n) < n:
    truncatedBlock(n, offset)
  offset += n

proc readTrailer(f: File, offset: var int64, word: uint32, padOdd: bool) =
  if padOdd and (word and 1) == 1:
    var pad: byte
    if readBuffer(f, addr pad, 1) < 1:
      raiseTruncated("tape image ends inside record padding", offset)
    inc offset
  var trailer = 0'u32
  let trailerOffset = offset
  discard readWord(f, offset, "a record trailer", atEofOk = false, trailer)
  if trailer != word:
    raiseUnlocatable(
      dcTapeLayout,
      "tape image record trailer " & $trailer & " does not match header " & $word,
      trailerOffset,
    )

method readRecordImpl*(
    s: TapeImageSource, buf: var seq[byte], maxLen: int
): RecordKind {.raises: [CatchableError].} =
  ## Returns one whole record, whatever `maxLen`. Raises `SegTruncatedError` for an image
  ## that ends inside a record and `SegUnlocatableError` for a bad record class or trailer
  ## word. Raises `IOError` after close.
  s.requireOpen()
  var offset = s.offset
  var word: uint32
  result = readHeader(s.f, offset, word)
  if result == rkData:
    let n = int(word)
    let dataOffset = offset
    buf.setLenUninit n # filled by the read
    readPayload(s.f, offset, addr buf[0], n)
    readTrailer(s.f, offset, word, s.padOdd)
    s.dataOffset = dataOffset
  s.offset = offset

method seekForward*(s: TapeImageSource, n: int64): int64 {.raises: [CatchableError].} =
  ## Returns -1 because records cannot be skipped by byte count. Raises `IOError` after close.
  s.requireOpen()
  -1

method close*(s: TapeImageSource) {.raises: [CatchableError].} =
  ## Closes the file; harmless when already closed.
  if s.f != nil:
    close(s.f)
    s.f = nil
    s.markClosed()

proc openImageTape*(path: string, padOdd = true): ImageTape =
  ## Opens an image at the beginning of tape. Use `padOdd = false` for E11 images.
  ## Read and spacing operations raise `IOError` with the file and byte on damaged framing.
  ## The size is taken here: an image that grows later reads as cut.
  ## Close the device when done.
  let f = openImageFile(path)
  try:
    result = ImageTape(f: f, name: path, size: getFileSize(f), padOdd: padOdd)
  except IOError as e:
    close(f)
    raise newException(IOError, path & ": cannot size tape image: " & e.msg)

proc requireOpen(t: ImageTape) =
  if t.f == nil:
    raise newException(IOError, t.name & ": tape image is closed")

proc imageError(t: ImageTape, offset: int64, message: string): ref IOError =
  newException(IOError, t.name & ": byte " & $offset & ": " & message)

proc skipPayload(t: ImageTape, offset: var int64, n: int) =
  if t.size - offset < n:
    truncatedBlock(n, offset)
  offset += n
  setFilePos(t.f, offset)

proc advance(
    t: ImageTape, buf: var openArray[byte], n: var int, reading: static bool
): RecordKind =
  # Commit the logical head only after processing a complete item.
  var offset = t.offset
  var word: uint32
  try:
    setFilePos(t.f, offset)
    result = readHeader(t.f, offset, word)
    case result
    of rkData:
      let len = int(word)
      when reading:
        if t.size - offset < len:
          truncatedBlock(len, offset)
        if len > buf.len:
          raise newException(
            IOError,
            "block of " & $len & " bytes exceeds the " & $buf.len & "-byte read buffer",
          )
        readPayload(t.f, offset, addr buf[0], len)
      else:
        t.skipPayload(offset, len)
      readTrailer(t.f, offset, word, t.padOdd)
      inc t.blocks
      t.offset = offset
      n = len
    of rkTapeMark:
      t.marks.add(offset - sizeof(uint32))
      t.blocks = 0
      t.offset = offset
    of rkEndOfData:
      discard
  except SegError as e:
    raise t.imageError(e.offset, e.msg)
  except IOError as e:
    raise t.imageError(offset, e.msg)

method readBlock*(
    t: ImageTape, buf: var openArray[byte], n: var int
): RecordKind {.raises: [CatchableError].} =
  ## Reads a block or mark. A cut payload raises `IOError` before checking the buffer size.
  ## A block larger than `buf` raises `IOError` at the same position.
  n = 0
  t.requireOpen()
  result = t.advance(buf, n, reading = true)

method writeBlock*(t: ImageTape, data: openArray[byte]) {.raises: [CatchableError].} =
  ## Raises `TapeProtectedError`: an image is read-only.
  raise newException(TapeProtectedError, t.name & ": tape image is write protected")

method writeTapeMarks*(t: ImageTape, count: Positive) {.raises: [CatchableError].} =
  ## Raises `TapeProtectedError`: an image is read-only.
  raise newException(TapeProtectedError, t.name & ": tape image is write protected")

method rewind*(t: ImageTape) {.raises: [CatchableError].} =
  ## Moves to the beginning of tape.
  t.requireOpen()
  t.offset = 0
  t.marks.setLen(0)
  t.blocks = 0

method spaceFiles*(t: ImageTape, count: int) {.raises: [CatchableError].} =
  ## Skips forward past marks or backward to their BOT side.
  ## Raises `TapeEndError` if the image ends or begins before all marks are found.
  t.requireOpen()
  if count > 0:
    var unused: array[0, byte]
    var n: int
    var left = count
    while left > 0:
      case t.advance(unused, n, reading = false)
      of rkData:
        discard
      of rkTapeMark:
        dec left
      of rkEndOfData:
        raise newException(TapeEndError, t.name & ": end of data while spacing forward")
  elif count < 0:
    let target = t.marks.len + count
    if target < 0:
      t.rewind()
      raise newException(
        TapeEndError, t.name & ": beginning of tape while spacing backward"
      )
    t.offset = t.marks[target]
    t.marks.setLen(target)
    t.blocks = -1

method spaceToEndOfData*(t: ImageTape) {.raises: [CatchableError].} =
  ## Positions the head after the last block or tape mark.
  t.requireOpen()
  var unused: array[0, byte]
  var n: int
  while t.advance(unused, n, reading = false) != rkEndOfData:
    discard

method status*(t: ImageTape): TapeStatus {.raises: [CatchableError].} =
  ## Reports position and write protection. After a backward skip leaves the block number
  ## unknown, reads the length words from the start of the section to recover it.
  ## A damaged next length word leaves `atEndOfData` false. The next read reports the damage.
  ## Raises `IOError` when the image cannot be read or is closed.
  t.requireOpen()
  var offset = t.offset
  var word: uint32
  try:
    if t.blocks < 0:
      offset =
        if t.marks.len == 0:
          0'i64
        else:
          t.marks[^1] + sizeof(uint32)
      setFilePos(t.f, offset)
      var blocks = 0
      while offset < t.offset:
        if readHeader(t.f, offset, word) != rkData:
          break
        t.skipPayload(offset, int(word))
        readTrailer(t.f, offset, word, t.padOdd)
        inc blocks
      t.blocks = blocks
    offset = t.offset
    setFilePos(t.f, offset)
    let atEndOfData =
      try:
        readHeader(t.f, offset, word) == rkEndOfData
      except SegError:
        false
    result = TapeStatus(
      fileNumber: t.marks.len,
      blockNumber: t.blocks,
      atBeginning: t.marks.len == 0 and t.blocks == 0,
      atTapeMark: t.marks.len != 0 and t.blocks == 0,
      atEndOfData: atEndOfData,
      writeProtected: true,
    )
  except SegError as e:
    raise t.imageError(e.offset, e.msg)
  except IOError as e:
    raise t.imageError(offset, e.msg)

method close*(t: ImageTape) {.raises: [CatchableError].} =
  ## Closes the image. Repeated calls are harmless.
  close(t.f)
  t.f = nil
  t.marks = @[]

proc openTapeImageSink*(path: string, padOdd = true): TapeImageSink =
  ## Creates (or truncates) a tape image for writing. Raises `IOError` on failure.
  ## `padOdd` false writes E11 images, without a pad byte after odd records.
  var f: File
  if not open(f, path, fmWrite):
    raise newException(IOError, "cannot open for writing: " & path)
  TapeImageSink(f: f, name: path, padOdd: padOdd, state: ssOpen)

proc writeBytes(s: TapeImageSink, p: pointer, n: int) =
  try:
    if n > 0 and writeBuffer(s.f, p, n) != n:
      raise newException(IOError, "write failed: " & s.name)
  except IOError:
    s.state = ssFailed
    raise

proc writeWord(s: TapeImageSink, w: uint32) =
  var b = [
    byte(w and 0xFF),
    byte((w shr 8) and 0xFF),
    byte((w shr 16) and 0xFF),
    byte(w shr 24),
  ]
  s.writeBytes(addr b[0], 4)

method writeRecordImpl*(
    s: TapeImageSink, data: openArray[byte]
) {.raises: [CatchableError].} =
  ## Writes one record. Raises `SegFormatError` for an empty one or one over 268435455
  ## bytes, `IOError` on a write failure, after failure or after close.
  s.requireOpen()
  if data.len == 0 or uint64(data.len) >= uint64(TapClassMask):
    raiseFormat(
      "tape image records must hold 1..268435455 bytes, got " & $data.len, s.offset
    )
  s.writeWord uint32(data.len)
  s.writeBytes(addr data[0], data.len)
  var size = data.len + 2 * sizeof(uint32)
  if s.padOdd and (data.len and 1) == 1:
    var pad = 0'u8
    s.writeBytes(addr pad, 1)
    inc size
  s.writeWord uint32(data.len)
  s.offset += size

method writeTapeMarkImpl*(s: TapeImageSink) {.raises: [CatchableError].} =
  ## Writes a zero length word. Raises `IOError` on a write failure, after failure or after close.
  s.requireOpen()
  s.writeWord TapMark
  s.offset += sizeof(uint32)

method writeTapeMarksImpl(
    s: TapeImageSink, count: Positive
): bool {.raises: [CatchableError].} =
  ## Writes a batch of marks. Raises `IOError` on a write failure, after failure or after close.
  s.requireOpen()
  for _ in 1 .. count:
    s.writeWord TapMark
  s.offset += int64(count) * sizeof(uint32)
  true

method close*(s: TapeImageSink) {.raises: [CatchableError].} =
  ## Flushes and closes the image. Raises `IOError` if the last bytes could
  ## not be written. The handle is released even on failure. Repeated close
  ## calls and cleanup after a reported write failure do not raise.
  if s.f != nil:
    let f = s.f
    s.f = nil
    let failed = s.state == ssFailed
    s.state = ssClosed
    if failed:
      close(f) # The failing write already reported the error.
    else:
      closeChecked(f, s.name)
