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
    sckUnknown      ## The opening bytes did not identify the content.
    sckEmpty        ## The section had no data blocks.
    sckLabel        ## A storage unit label alone.
    sckLabelAndData ## A storage unit label followed by more bytes.
    sckSegd         ## A SEG-D General Header #1.
    sckSegy         ## A SEG-Y textual file header.
    sckToc          ## A SEG-D Table of Contents.

  SectionContent* = object
    ## What the opening blocks state about a tape section.
    kind*: SectionKind              ## What starts the section.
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

func sectionContent*(blocks: openArray[seq[byte]]): SectionContent {.raises: [].} =
  ## Identifies the section from the first block and, after a separate label, the next block.
  ## Pass no blocks for an empty section. Only the first SEG-D record's shot is reported.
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
      if head.len > TapeLabelSize:
        result.kind = sckLabelAndData
        result.firstShot = recordContent(head.toOpenArray(TapeLabelSize, head.high)).firstShot
      elif blocks.len > 1:
        result.kind = sckLabelAndData
        result.firstShot = recordContent(blocks[1]).firstShot

func startsSegyFile*(data: openArray[byte]): bool {.raises: [].} =
  ## Tests for a SEG-Y textual file header at a tape block boundary.
  ## All 40 card images must start with C in the same encoding, ASCII or EBCDIC.
  if looksLikeSegyText(data, 0):
    let first = data[0]
    for card in 1..<CardCount:
      if data[card * CardWidth] != first: return false
    result = true
