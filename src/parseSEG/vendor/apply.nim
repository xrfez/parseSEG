## Applies vendor maps and decoders to SEG-D and SEG-Y data read by the
## format readers: builds the matching context and hands each vendor area to
## `maps.decode`. Raw bytes stay in the records; the decoded blocks are
## returned beside them.

import ../common/[endians, diagnostics]
import ../segd/reader as segdreader
import ../segy/reader as segyreader
import ./maps
export maps

func vendorContext*(rec: SegdRecord, blocks = true): VendorContext =
  ## Matching facts of a SEG-D record: revision, manufacturer code and serial,
  ## and (`blocks`) copies of the extended header, external header and general
  ## header blocks after GH#2 that `hasBlock` and `(when (record ...))` read.
  ## `decodeVendorAreas` copies them only when a loaded map reads them.
  result = VendorContext(
    format: skSegd,
    revision:
      VendorRevision(major: int(rec.revision.major), minor: int(rec.revision.minor)),
    manufacturer: rec.gh1.manufacturerCode,
    serial: rec.gh1.manufacturerSerial,
    byteOrder: boBig,
  )
  if blocks:
    result.extended = rec.extended
    result.external = rec.external
    case rec.layout
    of slRev2:
      for g in rec.sourceHeaders:
        result.general.add g.raw
    of slRev3:
      result.general = rec.generalBlocks

func usesRecordBlocks*(reg: VendorRegistry): bool =
  ## True when a loaded map reads the record-level blocks of the context.
  for m in reg.maps:
    if m.usesRecordBlocks:
      return true

func vendorContext*(f: SegyFile): VendorContext =
  ## Matching facts of a SEG-Y file: revision, textual header, byte order.
  VendorContext(
    format: skSegy,
    revision: VendorRevision(major: int(f.revision.major), minor: int(f.revision.minor)),
    manufacturer: -1,
    serial: -1,
    text: f.text.text,
    byteOrder: f.byteOrder,
  )

func deadTraceEdits*(reg: VendorRegistry, rec: SegdRecord): set[uint8] =
  ## The trace edit codes that the maps of `reg` call dead in the SEG-D record `rec`,
  ## besides 1 and 2 (`(deadTraceEdit)`). A file opened with `OpenOptions.vendors` holds
  ## them in each record's `deadTraceEdits`: where that differs from this answer, the file
  ## was read under other codes (`readUnderOtherDeadCodes` asks this of a whole file), and only
  ## opening it again brings its keys up to date.
  result = {}
  var has, blocks = false
  for m in reg.maps:
    if m.deadTraceEdits != {}:
      has = true
      if m.match.blocks.len > 0:
        blocks = true
  if has:
    result = reg.deadTraceEditsFor(vendorContext(rec, blocks))

proc addDecoded(
    blocks: var seq[VendorBlock],
    reg: VendorRegistry,
    ctx: VendorContext,
    area: VendorArea,
    bytes: openArray[byte],
    log: var DiagLog,
    loc: Location,
) =
  # Decodes one area and keeps the block, if anything applies.
  blocks.add reg.decodeAll(ctx, area, bytes, log, loc)

template eachBlockArea(k: VendorTargetKind, bytes: untyped, visit: untyped) =
  # The whole area, then each 32-byte block.
  if bytes.len > 0:
    visit(VendorArea(kind: k, blockIndex: -1, blockType: -1, extIndex: -1), bytes)
  for i in 0 ..< bytes.len div SegdBlockSize:
    visit(
      VendorArea(kind: k, blockIndex: i + 1, blockType: -1, extIndex: -1),
      bytes.toOpenArray(i * SegdBlockSize, (i + 1) * SegdBlockSize - 1),
    )

func typedBlockSpan*(area: openArray[byte], i: int): int =
  ## **Internal.** Bytes of the Rev 3 typed block at `i` of `area`: 96 for a Position block
  ## (0x50 0x51 0x52), else 32. The caller checks that 32 bytes remain.
  if area[i + 31] == BlockTypePosition1 and i + 96 <= area.len and
      area[i + 63] == BlockTypePosition2 and area[i + 95] == BlockTypePosition3:
    3 * SegdBlockSize
  else:
    SegdBlockSize

template eachTypedBlock(bytes: untyped, place: string, visit: untyped) =
  # Rev 3 typed blocks by type byte. A Position block (0x50 0x51 0x52) is
  # offered as its 96 bytes, under type 0x50.
  var i = 0
  while i + SegdBlockSize <= bytes.len:
    let span = bytes.typedBlockSpan(i)
    visit(
      VendorArea(
        kind: vtBlock,
        blockIndex: -1,
        blockType: int(bytes[i + 31]),
        where: place,
        extIndex: -1,
      ),
      bytes.toOpenArray(i, i + span - 1),
    )
    i += span

template eachRev3TrailerBlock(tb: untyped, visit: untyped) =
  # Each description block's data, by trailer block type.
  var i = 0
  while i + SegdBlockSize <= tb.len and tb[i + 31] == BlockTypeTrailerDescription and
      i + SegdBlockSize + SegdBlockSize * int(beU32(tb, i + 4)) <= tb.len:
    let n = SegdBlockSize * int(beU32(tb, i + 4))
    visit(
      VendorArea(
        kind: vtTrailer,
        blockIndex: -1,
        blockType: int(tb[i]),
        where: blockText(tb.toOpenArray(i, i + 31), 9, 24),
        extIndex: -1,
      ),
      tb.toOpenArray(i + SegdBlockSize, i + SegdBlockSize + n - 1),
    )
    i += SegdBlockSize + n

template eachRecordArea*(rec: SegdRecord, visit: untyped) =
  ## **Internal.** Calls `visit(area, bytes)` for each vendor area of a SEG-D record, in
  ## the order `decodeVendorAreas` decodes them (it and `vendorColumn` share this walk).
  case rec.layout
  of slRev2:
    eachBlockArea(vtExtendedHeader, rec.extended, visit)
    eachBlockArea(vtExternalHeader, rec.external, visit)
    for i, g in rec.sourceHeaders:
      visit(
        VendorArea(
          kind: vtGeneralHeader, blockIndex: i + 3, blockType: -1, extIndex: -1
        ),
        g.raw,
      )
    var trailer: seq[byte]
    for t in rec.trailer:
      trailer.add t.raw
    eachBlockArea(vtTrailer, trailer, visit)
  of slRev3:
    eachTypedBlock(rec.generalBlocks, "generalHeader", visit)
    eachRev3TrailerBlock(rec.trailerRev3, visit)
    eachBlockArea(vtExtendedHeader, rec.extended, visit)
    eachBlockArea(vtExternalHeader, rec.external, visit)

template eachFileArea*(f: SegyFile, visit: untyped) =
  ## **Internal.** Calls `visit(area, bytes, key)` for the SEG-Y binary header (`key`
  ## "binary") and each stanza of the extended header and trailer (`key` the stanza's), in
  ## the order `decodeVendorAreas` decodes them.
  var bin = newSeq[byte](BinaryHeaderSize)
  f.binary.encode(bin, f.byteOrder)
  visit(
    VendorArea(kind: vtBinaryHeaderBytes, blockIndex: -1, blockType: -1, extIndex: -1),
    bin,
    "binary",
  )
  for h in [f.extended, f.trailer]:
    for s in h.stanzas:
      visit(
        VendorArea(
          kind: vtStanza,
          blockIndex: -1,
          blockType: -1,
          extIndex: -1,
          stanza: s.company & ":" & s.name,
        ),
        h.stanzaBytes(s),
        s.key,
      )

proc decodeVendorAreas*(
    reg: VendorRegistry, rec: SegdRecord, log: var DiagLog, file = ""
): seq[VendorBlock] =
  ## Decodes a SEG-D record's extended and external headers (whole area and
  ## each 32-byte block), its other general header blocks (Rev 1/2: GH#3 and
  ## later as `generalHeader`, by number; Rev 3: `block`, by type, where
  ## `generalHeader`) and its general trailer, wherever a map or decoder
  ## applies. A target with `(match ...)` and no `blockIndex` is tried on every
  ## 32-byte block of the extended and external header; each block it holds
  ## for is its own `VendorBlock`, with its number in `blockNumber`. A
  ## trailing part of the area shorter than 32 bytes is not offered as a
  ## block. `file` names the file in the diagnostics.
  let ctx = vendorContext(rec, reg.usesRecordBlocks)
  let loc = Location(file: file, record: rec.index)
  template decodeOne(area: VendorArea, bytes: untyped) =
    result.addDecoded(reg, ctx, area, bytes, log, loc)

  eachRecordArea(rec, decodeOne)

proc decodeVendorAreas*(
    reg: VendorRegistry,
    ctx: VendorContext,
    rec: SegdRecord,
    t: SegdTrace,
    log: var DiagLog,
    file = "",
): seq[VendorBlock] =
  ## Decodes a SEG-D trace's header extensions #2 and later: Rev 1/2 by
  ## position (`traceExt`, `(extension k)`), Rev 3 by block type (`block`,
  ## `(type 0xB0) (where traceHeader)`). `file` names the file in the
  ## diagnostics. `ctx` is `vendorContext(rec, reg.usesRecordBlocks)`, built once
  ## per record: a caller that decodes many traces of a record should pass it.
  let loc = Location(file: file, record: rec.index, trace: t.index)
  template decodeOne(area: VendorArea, bytes: untyped) =
    result.addDecoded(reg, ctx, area, bytes, log, loc)

  case t.layout
  of slRev2:
    for i in 0 ..< t.extensions.len div SegdBlockSize:
      decodeOne(
        VendorArea(kind: vtTraceExt, blockIndex: -1, blockType: -1, extIndex: i + 2),
        t.extensions.toOpenArray(SegdBlockSize * i, SegdBlockSize * i + 31),
      )
  of slRev3:
    eachTypedBlock(t.extensions, "traceHeader", decodeOne)

proc decodeVendorAreas*(
    reg: VendorRegistry, rec: SegdRecord, t: SegdTrace, log: var DiagLog, file = ""
): seq[VendorBlock] =
  ## `decodeVendorAreas` for one trace, building the context itself. For many
  ## traces of one record, build `vendorContext(rec, reg.usesRecordBlocks)` once
  ## and call the overload that takes it (this one copies the record's header
  ## blocks for every trace when a map reads them).
  reg.decodeVendorAreas(vendorContext(rec, reg.usesRecordBlocks), rec, t, log, file)

proc decodeVendorAreas*(
    reg: VendorRegistry, f: SegyFile, log: var DiagLog, file = ""
): seq[VendorBlock] =
  ## Decodes the SEG-Y binary header (`binaryHeaderBytes`, the whole 400
  ## bytes; fields are addressed 1-400) and stanzas (`stanza`, by
  ## `COMPANY:NAME`) of the extended header and trailer. `file` names the
  ## file in the diagnostics.
  let ctx = vendorContext(f)
  template decodeOne(area: VendorArea, bytes: untyped, key: string) =
    result.addDecoded(reg, ctx, area, bytes, log, Location(file: file, field: key))

  eachFileArea(f, decodeOne)

proc decodeVendorAreas*(
    reg: VendorRegistry, f: SegyFile, t: SegyTrace, log: var DiagLog, file = ""
): seq[VendorBlock] =
  ## Decodes a SEG-Y trace's standard header bytes (`traceHeaderBytes`,
  ## addressed 1-240) and proprietary trace headers (`traceHeaderBlock`, by
  ## name). `file` names the file in the diagnostics.
  let ctx = vendorContext(f)
  let loc = Location(file: file, trace: t.index)
  var hb = newSeq[byte](TraceHeaderSize)
  t.header.encode(hb, f.byteOrder)
  result.addDecoded(
    reg,
    ctx,
    VendorArea(kind: vtTraceHeaderBytes, blockIndex: -1, blockType: -1, extIndex: -1),
    hb,
    log,
    loc,
  )
  for i in 0 ..< t.proprietary.len div TraceHeaderSize:
    template blk(): untyped =
      t.proprietary.toOpenArray(i * TraceHeaderSize, (i + 1) * TraceHeaderSize - 1)

    result.addDecoded(
      reg,
      ctx,
      VendorArea(
        kind: vtTraceHeaderBlock,
        blockIndex: -1,
        blockType: -1,
        extIndex: -1,
        headerName: headerBlockName(blk),
      ),
      blk,
      log,
      loc,
    )
