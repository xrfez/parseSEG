## Section classification. Seen failing with the classification, label, first-shot and
## textual-header checks removed individually. File-start tests also fail with the
## text check or the check for C at every card start removed. The label cases fail when
## a FIXREC label's padding, or NULs and blanks behind a label, are taken for the record,
## and when an unrecognized record replaces the label's kind. The text without cards
## fails without the binary header test in the same block, in the next one, or the
## SEG-2 check before it. The free text that is no label fails when any of the three
## revision characters of a SEG-Y label is not checked. NUL-padded cards fail when their
## padding counts as unprintable, and the trace block when NULs between values are padding.

import std/[assertions, options, os, random, sequtils]
import parseSEG
import parseSEG/segy/textheader as segytext
import ./utils/testutils

proc labelBytes(revision, structure, shots: string): seq[byte] =
  result = newSeq[byte](128)
  for b in result.mitems:
    b = byte(' ')
  for (pos, field) in [(4, revision), (9, structure), (50, "ABC123"), (118, shots)]:
    for i, c in field:
      result[pos + i] = byte(c)

proc gh1Shot(): seq[byte] =
  result = @[0x10'u8, 0x36, 0x80, 0x58]
  result.setLen SegdBlockSize

proc textHeader(encoding: TextEncoding): seq[byte] =
  let text = initTextHeader(encoding)
  result = @(text.data)

proc writtenSection(
    label: SegdStorageUnitLabel, shots: openArray[int]
): seq[seq[byte]] =
  ## The blocks before the first tape mark of a tape image that the library's
  ## SEG-D writer made: the label and one record without traces per shot.
  let path = scratchDir("parseseg_tsections") / "section.tap"
  let sink = openTapeImageSink(path)
  var w = openSegdWriter(sink, label = some(label))
  for shot in shots:
    w.writeRecordHeaders(
      SegdRecord(
        format: some(sd8058),
        gh1: SegdGeneralHeader1(fileNumber: shot, formatCode: 8058),
      )
    )
    w.endRecord()
  w.close()
  sink.close()
  let src = openTapeImageSource(path)
  var data: seq[byte]
  while src.readRecord(data) == rkData:
    result.add data
  src.close()

proc main*() =
  block section_kinds:
    doAssert sectionContent([]).kind == sckEmpty, "empty section"
    doAssert sectionContent([newSeq[byte](0)]).kind == sckUnknown, "empty data block"
    doAssert sectionContent([@[0x10'u8, 0x36, 0x80, 0x58]]).kind == sckUnknown,
      "short GH1"
    doAssert sectionContent([newSeq[byte](TextHeaderSize)]).kind == sckUnknown, "noise"
    doAssert sectionContent([gh1Shot()]).kind == sckSegd, "SEG-D section"
    for encoding in [teAscii, teEbcdic]:
      var text = textHeader(encoding)
      doAssert sectionContent([text]).kind == sckSegy, "SEG-Y " & $encoding
      doAssert detectKind(text) == skUnknown,
        "disk detection requires the whole binary header"
      doAssert sectionContent([text[0 ..^ 2]]).kind == sckUnknown,
        "short textual header"
      text[0] = text[^1]
      doAssert sectionContent([text]).kind == sckUnknown, "no leading SEG-Y C"
    var binary = newSeq[byte](TextHeaderSize)
    binary[0] = byte('C')
    doAssert sectionContent([binary]).kind == sckUnknown, "binary data starts with C"
    var toc = newSeq[byte](TocHeaderSize)
    for i, c in TocIdentifier:
      toc[i] = byte(c)
    doAssert sectionContent([toc]).kind == sckToc, "table of contents"

  block labels:
    for (revision, kind, structure, shots) in [
      ("SD3.1", skSegd, "FIXREC", "4294967295"),
      ("SD2.0", skSegd, "RECORD", "0"),
      ("SY2.1", skSegy, "RECORD", "123"),
    ]:
      let label = labelBytes(revision, structure, shots)
      let summary = sectionContent([label])
      doAssert summary.kind == sckLabel, "label alone " & revision
      doAssert summary.labelKind == kind and summary.serialNumber == "ABC123",
        "label identity"
      doAssert summary.revision == revision and summary.structure == structure,
        "label fields"
      doAssert summary.maxShotsPerFieldRecord == (if kind == skSegd: shots else: ""),
        "SEG-D shots field"
      doAssert summary.firstShot.isNone, "label alone has no first shot"
      doAssert sectionContent([label[0 ..^ 2]]).kind == sckUnknown,
        "short label " & revision
      let data =
        if kind == skSegd:
          gh1Shot()
        else:
          textHeader(teAscii)
      let padded = label & newSeq[byte](512)
      var layouts = @[@[label, data], @[padded, data]]
      if structure != "FIXREC":
        layouts.add @[label & data]
      for blocks in layouts:
        let combined = sectionContent(blocks)
        doAssert combined.kind == (if kind == skSegd: sckSegd else: sckSegy),
          "record behind label " & revision
        doAssert combined.labelKind == kind and combined.serialNumber == "ABC123",
          "leading label"
        doAssert combined.firstShot ==
          (if kind == skSegd: some(1036'i64) else: none(int64)),
          "first record after label"
    let label = labelBytes("SD3.1", "RECORD", "")
    for (name, blocks) in {
      "no data": @[label, newSeq[byte](0)],
      "one byte": @[label, @[0'u8]],
      "attached byte": @[label & @[0'u8]],
      "noise": @[label, @[0x81'u8, 0x99]],
      "attached noise": @[label & @[0x81'u8, 0x99], gh1Shot()],
      "a later shot": @[label, @[0'u8], gh1Shot()],
    }:
      let content = sectionContent(blocks)
      doAssert content.kind == sckLabel and content.labelKind == skSegd and
        content.firstShot.isNone, "nothing recognized behind a label: " & name
    var toc = newSeq[byte](TocHeaderSize)
    for i, c in TocIdentifier:
      toc[i] = byte(c)
    let labelled = sectionContent([label, toc])
    doAssert labelled.kind == sckToc and labelled.labelKind == skSegd,
      "contents behind a label"
    for fill in [0x00'u8, 0x20, 0x40]:
      var padded = label
      for i in 0 ..< 100:
        padded.add fill
      doAssert sectionContent([padded]).kind == sckLabel, "padding is no record"
      doAssert sectionContent([padded, gh1Shot()]).firstShot == some(1036'i64),
        "record behind padding " & $fill
    # FIXREC padding need not be zeros: here it would read as a record.
    let fixrec = labelBytes("SD3.1", "FIXREC", "") & gh1Shot()
    doAssert sectionContent([fixrec]).kind == sckLabel,
      "FIXREC padding is never the record"
    doAssert sectionContent([fixrec, toc]).kind == sckToc,
      "record behind FIXREC padding"

  block free_text_that_reads_like_a_label:
    # "SY" in bytes 5-6 is a label's only with a revision such as 2.1 behind it.
    let binary = toBytes(readFile(demoDir() / "survey.sgy"))[
      TextHeaderSize ..< TextHeaderSize + BinaryHeaderSize
    ]
    for start in [
      "    SYNTHETIC SHOT", "1   SYSTEM: SERCEL", "   1SYx.1", "   1SY2 1", "   1SY2.x"
    ]:
      var text = newSeqWith(TextHeaderSize, byte(' '))
      for i, c in start:
        text[i] = byte(c)
      doAssert sectionContent([text]) == SectionContent(), "no label: " & start
      doAssert sectionContent([text, binary]) == SectionContent(kind: sckSegy),
        "SEG-Y: " & start

  block written_labels:
    # Labels, padding and records as the library's own writer lays them out.
    for (structure, blockSize, shots) in [
      ("FIXREC", 65536, @[]), ("FIXREC", 65536, @[12]), ("RECORD", 0, @[12])
    ]:
      let blocks = writtenSection(
        SegdStorageUnitLabel(
          storageUnitSeqNum: "1",
          revision: "SD2.0",
          structure: structure,
          maxBlockSize: blockSize,
          serialNumber: "TAPE01",
        ),
        shots,
      )
      doAssert blocks.len == 1 + shots.len, structure & ": blocks written"
      doAssert blocks[0].len == max(blockSize, 128), structure & ": label block"
      let content = sectionContent(blocks)
      doAssert content.labelKind == skSegd and content.structure == structure and
        content.serialNumber == "TAPE01", "written label"
      if shots.len == 0:
        doAssert content.kind == sckLabel and content.firstShot.isNone, "label alone"
      else:
        doAssert content.kind == sckSegd and content.firstShot == some(12'i64),
          structure & ": shot 12"

  block text_without_cards:
    # The binary header alone says SEG-Y, wherever `detectKind` finds it.
    let survey = toBytes(readFile(demoDir() / "survey.sgy"))
    let binary = survey[TextHeaderSize ..< TextHeaderSize + BinaryHeaderSize]
    let label = labelBytes("SY2.1", "RECORD", "")
    var cards = newSeq[byte](TextHeaderSize)
    var free = cards
    const words = "SEG-Y written by some tool; line 7; no card numbering. "
    for i in 0 ..< TextHeaderSize:
      if i mod segytext.CardWidth == 0:
        cards[i] = byte('C')
      free[i] = byte(words[i mod words.len])
    var lowerCase = textHeader(teAscii)
    for card in 0 ..< segytext.CardCount:
      lowerCase[card * segytext.CardWidth] = byte('c')
    for (name, text) in {
      "ASCII blanks": newSeqWith(TextHeaderSize, 0x20'u8),
      "EBCDIC blanks": newSeqWith(TextHeaderSize, 0x40'u8),
      "zeros": newSeq[byte](TextHeaderSize),
      "free text": free,
      "lower-case c": lowerCase,
      "NUL-padded cards": cards,
    }:
      doAssert detectKind(text & binary) == skSegy, name
      for blocks in [@[text, binary], @[text & binary]]:
        let content = sectionContent(blocks)
        doAssert content.kind == sckSegy and content.labelKind == skUnknown,
          name & " in " & $blocks.len & " blocks"
      for blocks in [
        @[label, text, binary],
        @[label, text & binary],
        @[label & text, binary],
        @[label & text & binary],
      ]:
        let content = sectionContent(blocks)
        doAssert content.kind == sckSegy and content.labelKind == skSegy,
          name & " behind a label in " & $blocks.len & " blocks"
      doAssert sectionContent([text]).kind == sckUnknown,
        name & " without its binary header"
      doAssert sectionContent([text, binary[0 ..^ 2]]).kind == sckUnknown,
        name & ", cut header"
      doAssert sectionContent([text & binary[0 ..^ 2]]).kind == sckUnknown,
        name & ", cut block"
      doAssert sectionContent([text[0 ..^ 2], binary]).kind == sckUnknown,
        name & ", cut text"
      doAssert sectionContent([text, newSeq[byte](BinaryHeaderSize)]).kind == sckUnknown,
        name & " before zeros"
    var segd = gh1Shot()
    segd.setLen TextHeaderSize
    doAssert sectionContent([segd, binary]).kind == sckSegd,
      "SEG-D before the binary header"
    # A SEG-2 file whose bytes at 3200 happen to pass as a binary header.
    var seg2 = toBytes(readFile(demoDir() / "line.sg2"))
    seg2.setLen TextHeaderSize
    doAssert detectKind(seg2 & binary) == skSeg2, "SEG-2 head"
    doAssert sectionContent([seg2 & binary]).kind == sckUnknown, "SEG-2 is not SEG-Y"

  block first_shot:
    var later = gh1Shot()
    later[1] = 0x37
    doAssert sectionContent([gh1Shot(), later]).firstShot == some(1036'i64),
      "Rev 0 first shot"
    for (major, minor) in [
      (1'u8, 0'u8), (2'u8, 0'u8), (2'u8, 1'u8), (3'u8, 0'u8), (3'u8, 1'u8)
    ]:
      var record = gh1Shot()
      record[11] = if major == 3: 0x20 else: 0x10
      record.setLen (if major == 3: 3 else: 2) * SegdBlockSize
      record[SegdBlockSize + 10] = major
      record[SegdBlockSize + 11] = minor
      record[SegdBlockSize + (if major == 3: 31 else: 18)] = 2
      if major == 3:
        record[^1] = 3
      let revision = $major & "." & $minor
      doAssert sectionContent([record]).firstShot == some(1036'i64),
        "BCD shot in Rev " & revision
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
      doAssert startsSegyFile(text & newSeq[byte](BinaryHeaderSize)),
        "text with binary header"
      let otherC =
        if encoding == teAscii:
          0xC3'u8
        else:
          byte('C')
      for card in 0 ..< segytext.CardCount:
        var mixed = text
        mixed[card * segytext.CardWidth] = otherC
        doAssert not startsSegyFile(mixed), "mixed encoding on card " & $(card + 1)
      # Cards filled up with NULs, down to a lone C.
      var padded = text
      for card in 0 ..< segytext.CardCount:
        let start = card * segytext.CardWidth
        for i in start + (if card mod 2 == 0: 1 else: 20) ..< start + segytext.CardWidth:
          padded[i] = 0
      doAssert startsSegyFile(padded), "NUL-padded cards in " & $encoding
      padded[segytext.CardWidth] = otherC
      doAssert not startsSegyFile(padded), "mixed encoding in NUL-padded cards"
      # One damaged card does not hide a header that is text as a whole.
      var damaged = text
      for i in 1 ..< segytext.CardWidth:
        damaged[i] = 0x01
      doAssert startsSegyFile(damaged), "one unreadable card in " & $encoding
    var trace = newSeq[byte](TextHeaderSize)
    # Sample count in the trace header for the trailing four-byte samples.
    const traceSamples = (TextHeaderSize - TraceHeaderSize) div 4
    trace[114] = byte(traceSamples shr 8)
    trace[115] = byte(traceSamples and 0xFF)
    for card in 0 ..< segytext.CardCount:
      trace[card * segytext.CardWidth] = byte('C')
    doAssert not startsSegyFile(trace), "binary trace with C at every card start"
    doAssert not startsSegyFile(textHeader(teAscii)[0 ..^ 2]),
      "incomplete textual header"
    doAssert not startsSegyFile([]), "empty block"
    doAssert not startsSegyFile(newSeq[byte](TextHeaderSize)), "zero-filled block"

  block random_blocks:
    var rng = initRand(0x7132026)
    var blocks = [newSeqOfCap[byte](TextHeaderSize + BinaryHeaderSize)]
    for i in 0 ..< 100_000:
      blocks[0].setLen rng.rand(TextHeaderSize + BinaryHeaderSize)
      for b in blocks[0].mitems:
        b = byte(rng.rand(255))
      discard sectionContent(blocks)
      doAssert not startsSegyFile(blocks[0]), "random block " & $i

when isMainModule:
  main()
