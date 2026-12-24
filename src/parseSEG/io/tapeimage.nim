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
## class; class 0 is good data. Any other class, and a trailer word that
## differs from its header word, raise `SegUnlocatableError` (`dcTapeLayout`):
## where the next record starts is then unknown, so readers stop there with a
## fatal entry.

from std/strutils import toHex
import ../common/[errors, diagnostics, outputfile]
import records
import ../private/sharedfile

const
  TapMark = 0x0000_0000'u32
  TapEndOfMedium = 0xFFFF_FFFF'u32
  TapGap = 0xFFFF_FFFE'u32
  TapHalfGap = 0xFFFE_FFFF'u32 # the second half of a gap marker, the first half of the next
  TapClassMask = 0xF000_0000'u32

type
  TapeImageSource* {.acyclic.} = ref object of RecordSource
    ## Acyclic: it may be released on another thread than the one that opened it.
    f: File
    padOdd: bool

  TapeImageSink* {.acyclic.} = ref object of RecordSink
    ## Acyclic, as `TapeImageSource`.
    f: File
    padOdd: bool
    failed: bool

func le32(b: openArray[byte]): uint32 =
  uint32(b[0]) or (uint32(b[1]) shl 8) or (uint32(b[2]) shl 16) or (uint32(b[3]) shl 24)

proc openTapeImageSource*(path: string; padOdd = true): TapeImageSource =
  ## Opens a tape image for reading. Raises `IOError` if it cannot be opened.
  ## `padOdd` false reads E11 images, whose odd records have no pad byte.
  var f: File
  if not openShared(f, path, fmRead):
    raise newException(IOError, "cannot open for reading: " & path)
  TapeImageSource(f: f, name: path, padOdd: padOdd)

proc readWord(s: TapeImageSource; what: string; atEofOk: bool; word: var uint32): bool =
  ## Reads a length word into `word`. Returns false at a clean end of file
  ## when `atEofOk`; raises `SegTruncatedError` on a partial word.
  var w: array[4, byte]
  let n = readBuffer(s.f, addr w[0], 4)
  if n == 0 and atEofOk:
    result = false
  elif n < 4:
    raiseTruncated("tape image ends inside " & what, s.offset)
  else:
    s.offset += 4
    word = le32(w)
    result = true

method readRecordImpl*(s: TapeImageSource; buf: var seq[byte]; maxLen: int): RecordKind {.
    raises: [CatchableError].} =
  ## Returns one whole record, whatever `maxLen`. Raises `SegTruncatedError` for an image
  ## that ends inside a record and `SegUnlocatableError` for a bad record class or trailer
  ## word.
  result = rkEndOfData
  var done = false
  while not done:
    let start = s.offset
    var word = 0'u32
    let ok = s.readWord("a record header", atEofOk = true, word)
    done = true
    if not ok or word == TapEndOfMedium:
      result = rkEndOfData
    elif word == TapGap:
      done = false
    elif word == TapHalfGap:
      # Back to the middle of the word: the next gap marker starts there.
      setFilePos(s.f, -2, fspCur)
      s.offset -= 2
      done = false
    elif word == TapMark:
      result = rkTapeMark
    elif (word and TapClassMask) != 0:
      # The length of such a record is not known to be one, so the next
      # record cannot be located: readers stop (a fatal `tapeLayout` entry).
      raiseUnlocatable(dcTapeLayout, "tape image record class 0x" & toHex(word shr 28, 1) &
        " (bad or private record) is not supported", start)
    else:
      let n = int(word)
      buf.setLenUninit n # filled by the read
      s.dataOffset = s.offset
      if readBuffer(s.f, addr buf[0], n) < n:
        raiseTruncated("tape image ends inside a " & $n & "-byte record", s.dataOffset)
      s.offset += n
      if s.padOdd and (n and 1) == 1:
        var pad: byte
        if readBuffer(s.f, addr pad, 1) < 1:
          raiseTruncated("tape image ends inside record padding", s.offset)
        s.offset += 1
      var trailer = 0'u32
      discard s.readWord("a record trailer", atEofOk = false, trailer)
      if trailer != word:
        raiseUnlocatable(dcTapeLayout, "tape image record trailer " & $trailer &
          " does not match header " & $word, s.offset - 4)
      result = rkData

method close*(s: TapeImageSource) {.raises: [CatchableError].} =
  ## Closes the file; harmless when already closed.
  if s.f != nil:
    close(s.f)
    s.f = nil

proc openTapeImageSink*(path: string; padOdd = true): TapeImageSink =
  ## Creates (or truncates) a tape image for writing. Raises `IOError` on failure.
  ## `padOdd` false writes E11 images, without a pad byte after odd records.
  var f: File
  if not open(f, path, fmWrite):
    raise newException(IOError, "cannot open for writing: " & path)
  TapeImageSink(f: f, name: path, padOdd: padOdd)

proc writeBytes(s: TapeImageSink; p: pointer; n: int) =
  try:
    if n > 0 and writeBuffer(s.f, p, n) != n:
      raise newException(IOError, "write failed: " & s.name)
  except IOError:
    s.failed = true
    raise
  s.offset += n

proc writeWord(s: TapeImageSink; w: uint32) =
  var b = [byte(w and 0xFF), byte((w shr 8) and 0xFF), byte((w shr 16) and 0xFF),
    byte(w shr 24)]
  s.writeBytes(addr b[0], 4)

method writeRecordImpl*(s: TapeImageSink; data: openArray[byte]) {.raises: [CatchableError].} =
  ## Writes one record. Raises `SegFormatError` for an empty one or one over 268435455
  ## bytes, `IOError` on a write failure.
  if data.len == 0 or uint64(data.len) >= uint64(TapClassMask):
    raiseFormat("tape image records must hold 1..268435455 bytes, got " & $data.len, s.offset)
  s.writeWord uint32(data.len)
  s.writeBytes(addr data[0], data.len)
  if s.padOdd and (data.len and 1) == 1:
    var pad = 0'u8
    s.writeBytes(addr pad, 1)
  s.writeWord uint32(data.len)

method writeTapeMarkImpl*(s: TapeImageSink) {.raises: [CatchableError].} =
  ## Writes a zero length word.
  s.writeWord TapMark

method close*(s: TapeImageSink) {.raises: [CatchableError].} =
  ## Flushes and closes the image. Raises `IOError` if the last bytes could
  ## not be written. The handle is released even on failure. Repeated close
  ## calls and cleanup after a reported write failure do not raise.
  if s.f != nil:
    let f = s.f
    s.f = nil
    if s.failed:
      close(f) # The failing write already reported the error.
    else:
      closeChecked(f, s.name)
