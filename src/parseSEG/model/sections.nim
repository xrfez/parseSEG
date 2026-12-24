## Identifies what lies between two tape marks from the section's first blocks.

import std/options
import ../common/[bcd, endians, seismickind]
import ../segd/[headers, rev3]
from ../segy/reader import TapeLabelSize
from ../segy/textheader import CardCount, CardWidth
from ./indexwalk import hasSegyTapeLabel, looksLikeSegdGh1, looksLikeSegyText

type
  SectionKind* = enum
    ## Content identified at the start of a tape section.
    sckUnknown ## The opening bytes did not identify the content.
    sckEmpty   ## The section had no data blocks.
    sckLabel   ## A storage unit label, with no record recognized behind it.
    sckSegd    ## The first record is SEG-D.
    sckSegy    ## The first record is a SEG-Y file header.
    sckToc     ## The first record is a SEG-D Table of Contents.

  SectionContent* = object
    ## What the opening blocks state about a tape section: its storage unit
    ## label (`labelKind` and the text fields) and its first record (`kind`
    ## and `firstShot`), each when found.
    kind*: SectionKind              ## The first record, also behind a label.
    labelKind*: SeismicKind         ## The label's format, or skUnknown without a label.
    serialNumber*: string           ## The label's serial number.
    revision*: string               ## The label's revision text, such as SD3.1 or SY2.1.
    structure*: string              ## The label's structure text, such as RECORD or FIXREC.
    maxShotsPerFieldRecord*: string ## The SEG-D label's stated maximum, as written.
    firstShot*: Option[int64]       ## First SEG-D record's file number, if available.

func recordContent(head: openArray[byte]): SectionContent {.raises: [].} =
  if isTocFile(head):
    result = SectionContent(kind: sckToc)
  elif looksLikeSegyText(head, 0):
    result = SectionContent(kind: sckSegy)
  elif looksLikeSegdGh1(head):
    result = SectionContent(kind: sckSegd)
    if not isAllF(head, 0, 4):
      # The GH#1 test has already checked these BCD digits.
      var shot = 0'i64
      for n in 0..3: shot = shot * 10 + int64(nibble(head, n))
      result.firstShot = some(shot)
    elif nibble(head, 22) > 0 and head.len >= 2 * SegdBlockSize:
      # GH#2 starts with the same 24-bit field in every revision that has it.
      result.firstShot = some(int64(beU24(head, SegdBlockSize)))

func isPadding(b: openArray[byte]): bool =
  # NULs and blanks (ASCII or EBCDIC) only; also true of no bytes at all.
  result = true
  for x in b:
    if x notin {0x00'u8, 0x20'u8, 0x40'u8}: return false

func sectionContent*(blocks: openArray[seq[byte]]): SectionContent {.raises: [].} =
  ## Identifies a section's storage unit label and first record from its
  ## opening blocks. Pass no blocks for an empty section, and otherwise the
  ## first two: the record behind a label is in the label's own block (from
  ## byte 129) or, when the label says FIXREC or only NULs and blanks follow
  ## it, in the next one. Later records are never reported.
  if blocks.len == 0:
    result = SectionContent(kind: sckEmpty)
  else:
    let head = blocks[0]
    var labelKind = skUnknown
    if head.len >= TapeLabelSize:
      if isStorageUnitLabel(head): labelKind = skSegd
      elif hasSegyTapeLabel(head): labelKind = skSegy
    if labelKind == skUnknown:
      result = recordContent(head)
    else:
      # Both label formats place these fields at the same offsets.
      result = SectionContent(kind: sckLabel, labelKind: labelKind,
        revision: asciiText(head, 5, 9), structure: asciiText(head, 10, 15),
        serialNumber: asciiText(head, 51, 62))
      if labelKind == skSegd:
        result.maxShotsPerFieldRecord = asciiText(head, 119, 128)
      var record = SectionContent()
      if result.structure == "FIXREC" or isPadding(head.toOpenArray(TapeLabelSize, head.high)):
        if blocks.len > 1: record = recordContent(blocks[1])
      else:
        record = recordContent(head.toOpenArray(TapeLabelSize, head.high))
      if record.kind != sckUnknown:
        result.kind = record.kind
        result.firstShot = record.firstShot

func startsSegyFile*(data: openArray[byte]): bool {.raises: [].} =
  ## Tests for a SEG-Y textual file header at a tape block boundary.
  ## All 40 card images must start with C in the same encoding, ASCII or EBCDIC.
  if looksLikeSegyText(data, 0):
    let first = data[0]
    for card in 1..<CardCount:
      if data[card * CardWidth] != first: return false
    result = true
