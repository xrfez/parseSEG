## SEG-Y textual file header: 3200 bytes, 40 card images of 80 columns,
## EBCDIC or ASCII (spec note `segy_rev1.md` §3.1, `segy_rev2_1.md` §3.1).
##
## The raw bytes are kept as read, so a round trip is byte-identical whatever
## the content. Text is exposed as Latin-1 strings. Text blocks are never
## byte-swapped. `checkTextHeader` reports faults in lines a caller means to
## write as this header; it never raises and never changes the lines.

import std/strutils
import ../common/ebcdic
import ../private/textlabel
from ./binheader import SegyRevision

const
  TextHeaderSize* = 3200 ## Bytes in a textual header or extended textual record.
  CardWidth* = 80 ## Columns per card image.
  CardCount* = 40 ## Card images in the textual file header.

type
  TextEncoding* = enum
    ## Character set of a text block.
    teEbcdic = "ebcdic" ## IBM code page 037 (the traditional encoding).
    teAscii = "ascii" ## ASCII / Latin-1 (allowed since Rev 1).

  CardNumber* = range[1 .. CardCount] ## A 1-based card image number.

  SegyTextHeader* = object ## A 3200-byte textual file header.
    data*: array[TextHeaderSize, byte] ## Raw bytes as stored in the file.
    encoding*: TextEncoding ## Character set of `data`.

func isAsciiText(c: byte): bool {.inline.} =
  c in {0x20'u8 .. 0x7E'u8, 0x0A, 0x0D}

func isEbcdicText(c: byte): bool {.inline.} =
  # Space, punctuation, letters and digits of cp037 (spec App. F).
  c in {
    0x40'u8,
    0x4A .. 0x50,
    0x5A .. 0x61,
    0x6A .. 0x6F,
    0x79 .. 0x7F,
    0x81 .. 0x89,
    0x91 .. 0x99,
    0xA1 .. 0xA9,
    0xC0 .. 0xC9,
    0xD0 .. 0xD9,
    0xE0,
    0xE2 .. 0xE9,
    0xF0 .. 0xF9,
    0x0D,
    0x25,
  }

func detectTextEncoding*(b: openArray[byte]): TextEncoding =
  ## Detects the character set of a text block. A leading `C` decides it
  ## (EBCDIC 0xC3, ASCII 0x43); otherwise the set under which more bytes are
  ## printable wins, with ties going to EBCDIC.
  if b.len > 0 and b[0] == 0xC3:
    result = teEbcdic
  elif b.len > 0 and b[0] == 0x43:
    result = teAscii
  else:
    var ascii, ebcdic = 0
    for c in b:
      if isAsciiText(c):
        inc ascii
      if isEbcdicText(c):
        inc ebcdic
    result = if ascii > ebcdic: teAscii else: teEbcdic

func looksLikeText*(b: openArray[byte]): bool =
  ## True when at least 90% of `b` is printable text in ASCII or in EBCDIC
  ## (line ends and tabs included), or when `b` is all blanks or NULs
  ## (padding). Used to tell text records from binary trace data.
  var ascii, ebcdic, pad = 0
  for c in b:
    if isAsciiText(c) or c == 0x09:
      inc ascii
    if isEbcdicText(c) or c == 0x05:
      inc ebcdic
    if c in {0x00'u8, 0x20, 0x40}:
      inc pad
  result = pad == b.len or 10 * max(ascii, ebcdic) >= 9 * b.len

func decodeText*(b: openArray[byte], encoding: TextEncoding): string =
  ## Decodes text bytes to a Latin-1 string.
  case encoding
  of teEbcdic:
    result = decodeEbcdic(b)
  of teAscii:
    result = newString(b.len)
    for i, c in b:
      result[i] = char(c)

func encodeText*(s: openArray[char], encoding: TextEncoding): seq[byte] =
  ## Encodes a Latin-1 string to text bytes.
  case encoding
  of teEbcdic:
    result = encodeEbcdic(s)
  of teAscii:
    result = newSeq[byte](s.len)
    for i, c in s:
      result[i] = byte(c)

func cardPrefix*(n: CardNumber): string =
  ## The standard columns 1-4 of card `n`: `C`, the right-justified card
  ## number and a blank, e.g. `"C 1 "` or `"C40 "`.
  result = (if n < 10: "C " else: "C") & $n & " "

func decodeTextHeader*(b: openArray[byte]): SegyTextHeader =
  ## Decodes a textual header from the first 3200 bytes of `b` and detects its
  ## character set.
  doAssert b.len >= TextHeaderSize, "textual header needs 3200 bytes"
  result =
    SegyTextHeader(encoding: detectTextEncoding(b.toOpenArray(0, TextHeaderSize - 1)))
  for i in 0 ..< TextHeaderSize:
    result.data[i] = b[i]

func encode*(h: SegyTextHeader, b: var openArray[byte]) =
  ## Writes the 3200 raw bytes of `h` to the start of `b`.
  doAssert b.len >= TextHeaderSize, "textual header needs 3200 bytes"
  for i in 0 ..< TextHeaderSize:
    b[i] = h.data[i]

proc `text=`*(h: var SegyTextHeader, text: openArray[char]) =
  ## Replaces the whole header with `text` in `h.encoding`, truncated or padded
  ## with blanks to 3200 characters. No card prefixes are added.
  let blank = encodeText([' '], h.encoding)[0]
  let bytes =
    encodeText(text.toOpenArray(0, min(text.len, TextHeaderSize) - 1), h.encoding)
  for i in 0 ..< TextHeaderSize:
    h.data[i] =
      if i < bytes.len:
        bytes[i]
      else:
        blank

func initTextHeader*(encoding = teEbcdic): SegyTextHeader =
  ## A blank header whose cards carry only the standard prefixes `"C 1 "` ..
  ## `"C40 "`.
  result = SegyTextHeader(encoding: encoding)
  var text = newStringOfCap(TextHeaderSize)
  for n in CardNumber.low .. CardNumber.high:
    let prefix = cardPrefix(n)
    text.add prefix
    for _ in prefix.len ..< CardWidth:
      text.add ' '
  result.text = text

func text*(h: SegyTextHeader): string =
  ## The whole header decoded to a 3200-character Latin-1 string.
  decodeText(h.data, h.encoding)

func card*(h: SegyTextHeader, n: CardNumber): string =
  ## Card image `n` (1-based), decoded to 80 Latin-1 characters.
  let start = (n - 1) * CardWidth
  decodeText(h.data.toOpenArray(start, start + CardWidth - 1), h.encoding)

proc setCard*(h: var SegyTextHeader, n: CardNumber, text: openArray[char]) =
  ## Replaces card `n` with `text`, truncated or padded with blanks to 80
  ## columns. The caller supplies columns 1-4 (see `cardPrefix`).
  let start = (n - 1) * CardWidth
  let blank = encodeText([' '], h.encoding)[0]
  let bytes = encodeText(text.toOpenArray(0, min(text.len, CardWidth) - 1), h.encoding)
  for i in 0 ..< CardWidth:
    h.data[start + i] =
      if i < bytes.len:
        bytes[i]
      else:
        blank

type
  TextHeaderFault* = enum
    ## One kind of fault `checkTextHeader` reports.
    thfTooManyLines ## More than 40 lines.
    thfLineTooLong ## A line longer than 80 characters.
    thfBadCharacter ## A character the encoding cannot hold.
    thfRevisionCard ## Card 39 does not name the revision (Rev 1 and later).
    thfEndMarker ## Card 40 is not an end marker (Rev 1 and later).
    thfReadBack ## As written, the reader would misread the header.

  TextHeaderProblem* = object
    ## One fault in a textual header, as `checkTextHeader` reports it.
    line*: int ## 1-based line. `lines.len` when there are more than 40.
    kind*: TextHeaderFault
    message*: string

func standardRevisionText(revision: SegyRevision): string =
  # Card 39 as the standard writes it, without a C39 prefix.
  if revision.major >= 2:
    "SEG-Y_REV" & $revision.major & "." & $revision.minor
  elif revision.major == 1:
    "SEG Y REV1"
  else:
    ""

func badColumn(line: string, encoding: TextEncoding): int =
  # 1-based column of the first character `encoding` cannot hold, or 0.
  case encoding
  of teAscii:
    for i, c in line:
      if c notin {' ' .. '~'}:
        return i + 1
  of teEbcdic:
    let back = decodeText(encodeText(line, teEbcdic), teEbcdic)
    if back != line:
      let n = min(back.len, line.len)
      for i in 0 ..< n:
        if back[i] != line[i]:
          return i + 1
      return n + 1
  0

func paddedCards(lines: openArray[string]): string =
  # Same padding as the writer's fillFullText: spaces, then each line's
  # columns, cut at 80. Missing cards stay blank.
  result = newString(TextHeaderSize)
  for i in 0 ..< result.len:
    result[i] = ' '
  let n = min(lines.len, CardCount)
  for i in 0 ..< n:
    let line = lines[i]
    let start = i * CardWidth
    let take = min(line.len, CardWidth)
    for j in 0 ..< take:
      result[start + j] = line[j]

func readBackName(encoding: TextEncoding): string =
  case encoding
  of teAscii: "ASCII"
  of teEbcdic: "EBCDIC"

func readBackFault(lines: openArray[string], encoding: TextEncoding): string =
  # "" when the reader's own detection would keep this encoding and not
  # assume a tape label. A label wins when both would apply.
  let bytes = encodeText(paddedCards(lines), encoding)
  let tapeFault = tapeLabelReadBackFault(bytes)
  if tapeFault.len > 0:
    return tapeFault
  let detected = detectTextEncoding(bytes)
  if detected != encoding:
    return
      "line 1 should start with C: as written, this header would be " & "read back as " &
      readBackName(detected)

func checkTextHeader*(
    lines: openArray[string], revision: SegyRevision, encoding = teEbcdic
): seq[TextHeaderProblem] {.raises: [].} =
  ## Reports every fault in `lines` as a textual file header of `revision`
  ## in `encoding`. Never raises and never changes `lines`. A line may carry
  ## a `C01` prefix or not; neither is added or required.
  ##
  ## Faults: more than 40 lines; a line over 80 characters; a character
  ## `encoding` cannot hold (ASCII: a byte outside 32..126; EBCDIC: a byte
  ## `encodeText` does not round-trip, which cp037 never does for Latin-1);
  ## for Rev 1 and later, card 39 not containing the revision name the
  ## standard writes (`SEG Y REV1`, or `SEG-Y_REV` plus `major.minor`) and
  ## card 40 containing neither `END TEXTUAL HEADER` nor `END EBCDIC`.
  ## When there is no length or character fault, the cards are padded and
  ## encoded as a writer would (the given encoding, the cards as given) and
  ## checked with the reader's own detection. A different detected encoding,
  ## or a block the reader would take for a tape label, is `thfReadBack` on
  ## line 1.
  var blocked = false
  if lines.len > CardCount:
    result.add TextHeaderProblem(
      line: lines.len,
      kind: thfTooManyLines,
      message: "the textual header has " & $lines.len & " lines, not at most 40",
    )
    blocked = true
  for i, line in lines:
    let n = i + 1
    if line.len > CardWidth:
      result.add TextHeaderProblem(
        line: n,
        kind: thfLineTooLong,
        message:
          "textual header line " & $n & " has " & $line.len &
          " characters, not at most 80",
      )
      blocked = true
    let col = badColumn(line, encoding)
    if col > 0:
      result.add TextHeaderProblem(
        line: n,
        kind: thfBadCharacter,
        message:
          "textual header line " & $n & " column " & $col & " holds a byte " & $encoding &
          " cannot encode",
      )
      blocked = true
  if not blocked:
    let msg = readBackFault(lines, encoding)
    if msg.len > 0:
      result.add TextHeaderProblem(line: 1, kind: thfReadBack, message: msg)
  if revision.major >= 1:
    let name = standardRevisionText(revision)
    let card39 =
      if lines.len >= 39:
        lines[38]
      else:
        ""
    if card39.find(name) < 0:
      result.add TextHeaderProblem(
        line: 39,
        kind: thfRevisionCard,
        message: "textual header line 39 does not name the revision as " & name,
      )
    let card40 =
      if lines.len >= 40:
        lines[39]
      else:
        ""
    if card40.find("END TEXTUAL HEADER") < 0 and card40.find("END EBCDIC") < 0:
      result.add TextHeaderProblem(
        line: 40,
        kind: thfEndMarker,
        message:
          "textual header line 40 is not an end marker " &
          "(END TEXTUAL HEADER or END EBCDIC)",
      )
