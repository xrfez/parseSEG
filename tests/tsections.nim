## Section classification. Seen failing with the classification, label, first-shot and
## textual-header checks removed individually. File-start tests also fail with the
## text check or the check for C at every card start removed.

import std/[assertions, options, random]
import parseSEG
import parseSEG/segy/textheader as segytext

proc labelBytes(revision, structure, shots: string): seq[byte] =
  result = newSeq[byte](128)
  for b in result.mitems: b = byte(' ')
  for (pos, field) in [(4, revision), (9, structure), (50, "ABC123"), (118, shots)]:
    for i, c in field: result[pos + i] = byte(c)

proc gh1Shot(): seq[byte] =
  result = @[0x10'u8, 0x36, 0x80, 0x58]
  result.setLen SegdBlockSize

proc textHeader(encoding: TextEncoding): seq[byte] =
  let text = initTextHeader(encoding)
  result = @(text.data)

proc main*() =
  block section_kinds:
    doAssert sectionContent([]).kind == sckEmpty, "empty section"
    doAssert sectionContent([newSeq[byte](0)]).kind == sckUnknown, "empty data block"
    doAssert sectionContent([@[0x10'u8, 0x36, 0x80, 0x58]]).kind == sckUnknown, "short GH1"
    doAssert sectionContent([newSeq[byte](TextHeaderSize)]).kind == sckUnknown, "noise"
    doAssert sectionContent([gh1Shot()]).kind == sckSegd, "SEG-D section"
    for encoding in [teAscii, teEbcdic]:
      var text = textHeader(encoding)
      doAssert sectionContent([text]).kind == sckSegy, "SEG-Y " & $encoding
      doAssert detectKind(text) == skUnknown, "disk detection requires the whole binary header"
      doAssert sectionContent([text[0..^2]]).kind == sckUnknown, "short textual header"
      text[0] = text[^1]
      doAssert sectionContent([text]).kind == sckUnknown, "no leading SEG-Y C"
    var binary = newSeq[byte](TextHeaderSize)
    binary[0] = byte('C')
    doAssert sectionContent([binary]).kind == sckUnknown, "binary data starts with C"
    var toc = newSeq[byte](TocHeaderSize)
    for i, c in TocIdentifier: toc[i] = byte(c)
    doAssert sectionContent([toc]).kind == sckToc, "table of contents"

  block labels:
    for (revision, kind, structure, shots) in [
        ("SD3.1", skSegd, "FIXREC", "4294967295"), ("SD2.0", skSegd, "RECORD", "0"),
        ("SY2.1", skSegy, "RECORD", "123")]:
      let label = labelBytes(revision, structure, shots)
      let summary = sectionContent([label])
      doAssert summary.kind == sckLabel, "label alone " & revision
      doAssert summary.labelKind == kind and summary.serialNumber == "ABC123", "label identity"
      doAssert summary.revision == revision and summary.structure == structure, "label fields"
      doAssert summary.maxShotsPerFieldRecord == (if kind == skSegd: shots else: ""),
        "SEG-D shots field"
      doAssert summary.firstShot.isNone, "label alone has no first shot"
      doAssert sectionContent([label[0..^2]]).kind == sckUnknown, "short label " & revision
      let data = if kind == skSegd: gh1Shot() else: textHeader(teAscii)
      for blocks in [@[label, data], @[label & data]]:
        let combined = sectionContent(blocks)
        doAssert combined.kind == sckLabelAndData, "label and data " & revision
        doAssert combined.labelKind == kind and combined.serialNumber == "ABC123", "leading label"
        doAssert combined.firstShot == (if kind == skSegd: some(1036'i64) else: none(int64)),
          "first record after label"
    let label = labelBytes("SD3.1", "RECORD", "")
    doAssert sectionContent([label, @[0'u8]]).kind == sckLabelAndData, "unidentified data after label"
    doAssert sectionContent([label & @[0'u8]]).kind == sckLabelAndData, "data attached to label"
    doAssert sectionContent([label, @[0'u8], gh1Shot()]).firstShot.isNone, "later shot ignored"

  block first_shot:
    var later = gh1Shot()
    later[1] = 0x37
    doAssert sectionContent([gh1Shot(), later]).firstShot == some(1036'i64), "Rev 0 first shot"
    for (major, minor) in [(1'u8, 0'u8), (2'u8, 0'u8), (2'u8, 1'u8), (3'u8, 0'u8), (3'u8, 1'u8)]:
      var record = gh1Shot()
      record[11] = if major == 3: 0x20 else: 0x10
      record.setLen (if major == 3: 3 else: 2) * SegdBlockSize
      record[SegdBlockSize + 10] = major
      record[SegdBlockSize + 11] = minor
      record[SegdBlockSize + (if major == 3: 31 else: 18)] = 2
      if major == 3: record[^1] = 3
      let revision = $major & "." & $minor
      doAssert sectionContent([record]).firstShot == some(1036'i64), "BCD shot in Rev " & revision
      record[0] = 0xFF
      record[1] = 0xFF
      record[SegdBlockSize] = 0x01
      record[SegdBlockSize + 1] = 0x86
      record[SegdBlockSize + 2] = 0xA0
      let content = sectionContent([record])
      doAssert content.kind == sckSegd and content.firstShot == some(100_000'i64),
        "extended shot in Rev " & revision
      record.setLen(2 * SegdBlockSize - 1)
      doAssert sectionContent([record]).firstShot.isNone, "incomplete GH2"
      record.setLen(2 * SegdBlockSize)
      record[11] = 0
      doAssert sectionContent([record]).firstShot.isNone, "undeclared GH2"

  block segy_file_boundary:
    for encoding in [teAscii, teEbcdic]:
      let text = textHeader(encoding)
      doAssert startsSegyFile(text), "SEG-Y file start in " & $encoding
      doAssert startsSegyFile(text & newSeq[byte](BinaryHeaderSize)), "text with binary header"
      let otherC = if encoding == teAscii: 0xC3'u8 else: byte('C')
      for card in 0..<segytext.CardCount:
        var mixed = text
        mixed[card * segytext.CardWidth] = otherC
        doAssert not startsSegyFile(mixed), "mixed encoding on card " & $(card + 1)
    var trace = newSeq[byte](TextHeaderSize)
    # Sample count in the trace header for the trailing four-byte samples.
    const traceSamples = (TextHeaderSize - TraceHeaderSize) div 4
    trace[114] = byte(traceSamples shr 8)
    trace[115] = byte(traceSamples and 0xFF)
    for card in 0..<segytext.CardCount:
      trace[card * segytext.CardWidth] = byte('C')
    doAssert not startsSegyFile(trace), "binary trace with C at every card start"
    doAssert not startsSegyFile(textHeader(teAscii)[0..^2]), "incomplete textual header"
    doAssert not startsSegyFile([]), "empty block"

  block random_blocks:
    var rng = initRand(0x7132026)
    var blocks = [newSeqOfCap[byte](TextHeaderSize + BinaryHeaderSize)]
    for i in 0..<100_000:
      blocks[0].setLen rng.rand(TextHeaderSize + BinaryHeaderSize)
      for b in blocks[0].mitems: b = byte(rng.rand(255))
      discard sectionContent(blocks)
      doAssert not startsSegyFile(blocks[0]), "random block " & $i

when isMainModule: main()
