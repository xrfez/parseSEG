## Format detection and the index walk: `detectKind` tells SEG-Y, SEG-D
## and SEG-2 apart from a file's first bytes, and `buildIndex` walks any
## `RecordSource` (disk, tape image, tape device) with the readers'
## `headersOnly` mode to index every trace: sample bytes are skipped, by
## seeking where the source can (a fixed-length SEG-Y file on a
## `MemFileSource` is indexed from its size when asked for, `vfSampled`, and
## its keys are then read from the mapped headers). Each trace costs one
## 24-byte `TraceEntry`
## (room for the entries is reserved from the file size after the first
## trace), and 184 bytes of `TraceKeys` with `keys`. Header objects are kept
## per file (SEG-Y, SEG-2) or per record (SEG-D), never per trace.
## `openSeismic` (`traceindex`) runs it on the file it maps.

import ../common/[errors, diagnostics, bcd, seismickind, progress, endians]
import ../io/[records, memsource]
import ../segy/[reader as segyreader, fields]
import ../vendor/[maps, apply]
import ../segd/[reader as segdreader, mux]
import ../seg2/[reader as seg2reader]
import ./[keys, indextypes]
import
  ../private/[progressticker, segykeys, segywalk, segyfixed, segyinterval, readcache]
import ../seg2/headers as seg2headers

# ------------------------------------------------------------- detection --

func looksLikeSegdGh1*(b: openArray[byte]): bool =
  ## Tests for a complete SEG-D GH#1 with a BCD file number (or FFFF) and a
  ## recognized format code. Shared with tape section inspection.
  if b.len < 32:
    return false
  let fileOk =
    isAllF(b, 0, 4) or (
      block:
        var ok = true
        for n in 0 .. 3:
          if nibble(b, n) > 9: ok = false
        ok
    )
  var code = 0
  for n in 4 .. 7:
    let d = int(nibble(b, n))
    if d > 9:
      return false
    code = code * 10 + d
  fileOk and
    (toSegdFormat(code).isSome or code.isMultiplexedCode or code in [1015, 1022])

func printable(b: byte, ebcdic: bool): bool {.inline.} =
  if ebcdic:
    b == 0x40 or b in 0x4A'u8 .. 0x50'u8 or b in 0x5A'u8 .. 0x61'u8 or
      b in 0x6A'u8 .. 0x6F'u8 or b in 0x79'u8 .. 0x7F'u8 or b in 0x81'u8 .. 0x89'u8 or
      b in 0x91'u8 .. 0x99'u8 or b in 0xA1'u8 .. 0xA9'u8 or b in 0xC0'u8 .. 0xC9'u8 or
      b in 0xD0'u8 .. 0xD9'u8 or b in 0xE0'u8 .. 0xE9'u8 or b in 0xF0'u8 .. 0xF9'u8
  else:
    b in 0x20'u8 .. 0x7E'u8

func mostlyPrintable*(b: openArray[byte], ebcdic: bool): bool =
  ## Tests whether at least 60 % of `b` is printable in EBCDIC or ASCII.
  ## Shared with tape section inspection.
  var n = 0
  for x in b:
    if printable(x, ebcdic):
      inc n
  result = n >= b.len * 6 div 10

func looksLikeSegyText*(head: openArray[byte], at: Natural): bool =
  ## Tests for a complete SEG-Y textual header starting with `C` and mostly
  ## printable in its character set. Shared with tape section inspection.
  if at <= head.len - TextHeaderSize:
    if head[at] in {0xC3'u8, 0x43'u8}:
      result =
        mostlyPrintable(head.toOpenArray(at, at + TextHeaderSize - 1), head[at] == 0xC3)

func looksLikeSegy(head: openArray[byte], at: Natural): bool =
  # The binary header is left to the reader so it can diagnose format codes.
  head.len >= at + TextHeaderSize + BinaryHeaderSize and looksLikeSegyText(head, at)

func segyBinaryAt(head: openArray[byte], at: int): bool =
  # A plausible binary header behind a 3200-byte textual header at `at`,
  # whatever that header holds (blanks, zeros, free text). The last resort
  # of `detectKind`: it takes 0.04 % of random heads (76 of 200000, the odds
  # of a defined format code), and none of the SEG-D and SEG-2 files tried.
  head.len >= at + TextHeaderSize + BinaryHeaderSize and
    looksLikeBinaryHeader(
      head.toOpenArray(at + TextHeaderSize, at + TextHeaderSize + BinaryHeaderSize - 1)
    )

func hasSegyTapeLabel*(head: openArray[byte]): bool =
  ## Tests the SEG-Y tape label signature (storage unit sequence number and
  ## "SY" in bytes 5-6). Shared with tape section inspection.
  head.len >= 6 and head[0] in {0x20'u8, 0x30'u8 .. 0x39'u8} and head[4] == 0x53 and
    head[5] == 0x59

func detectKind*(head: openArray[byte]): SeismicKind =
  ## Guesses the standard from the first bytes of a stream (pass at least
  ## 3728). SEG-2: the File Descriptor Block ID (`55 3A` or `3A 55`) and the
  ## first trace's block ID or a plausible fixed part (`isSeg2`); neither
  ## SEG-Y text nor a SEG-D BCD file number can start that way. SEG-D: a
  ## storage unit label or a Table of Contents file. SEG-Y: a
  ## textual header starting with `C` that is mostly printable EBCDIC or
  ## ASCII, possibly after a 128-byte tape label. Otherwise SEG-D if the bytes
  ## are a plausible General Header #1 (a SEG-D file number 43xx starts with
  ## ASCII `C`, but its next 3200 bytes are not text). Last, SEG-Y whose
  ## textual header is not card text (blank, zero-filled, free text, a
  ## lower-case `c`): when the 400 bytes behind it, at 3200 or behind a tape
  ## label at 3328, are a plausible binary header (`looksLikeBinaryHeader`).
  ## `skUnknown` if nothing fits; `OpenOptions.kind` opens such a file as
  ## the standard the caller knows it to be.
  if isSeg2(head):
    skSeg2
  elif isStorageUnitLabel(head) or isTocFile(head):
    skSegd
  elif looksLikeSegy(head, 0) or (
    head.len >= 6 and head[4] == 0x53 and head[5] == 0x59 and looksLikeSegy(head, 128)
  ):
    skSegy
  elif looksLikeSegdGh1(head):
    skSegd
  elif segyBinaryAt(head, 0) or
      (hasSegyTapeLabel(head) and segyBinaryAt(head, TapeLabelSize)):
    skSegy
  else:
    skUnknown

# ------------------------------------------------------------------ walk --

proc reserveFor(
    ix: var TraceIndex, src: RecordSource, first: TraceEntry, dataBytes: int, keys: bool
) =
  # After the first trace: room for as many entries (and keys) as the rest of
  # a memory-mapped file holds at this trace's size, so 10 M traces take
  # 24 B each and not the up to 1.5x of a growing seq. Capped at one entry per
  # 64 bytes of file, in case the first trace is unusually short.
  if src of MemFileSource:
    let size = MemFileSource(src).size
    let stride = max(int64(first.headerBytes) + int64(dataBytes), 64)
    let n = int(min((size - first.offset) div stride + 1, size div 64))
    if n > ix.entries.len + 1:
      var e = newSeqOfCap[TraceEntry](n)
      for x in ix.entries:
        e.add x
      ix.entries = move e
      if keys:
        var k = newSeqOfCap[TraceKeys](n)
        for x in ix.keys:
          k.add x
        ix.keys = move k

proc indexFixed(ix: var TraceIndex, r: var SegyReader, src: RecordSource): bool =
  # `vfSampled`: the index of a fixed-length file from its size
  # (`private/segyfixed`), with an info diagnostic; false to walk instead.
  let checked =
    if src of MemFileSource:
      fixedEntries(r, MemFileSource(src), ix.entries)
    else:
      0
  if checked > 0:
    template b(): untyped =
      r.file.binary

    ix.maxSamples = int(b.effectiveSamplesPerTrace)
    ix.segyIntervalUs = knownInterval(b.effectiveSampleInterval)
    ix.segy = r.file
    ix.log = r.takeLog()
    ix.log.report(
      sevInfo,
      dcIndexSampled,
      "fixed-length traces: the " & $ix.entries.len &
        " traces were indexed from the file size, and " & $checked & " of their headers " &
        "checked against the binary header's sample count and interval (verify = vfFull " &
        "reads every header)",
      ix.segy.firstTraceOffset,
      Location(file: src.name),
    )
  checked > 0

proc sampledKeys(ix: var TraceIndex, src: MemFileSource, tk: var ProgressTicker) =
  # The keys of a file that `indexFixed` indexed from its size: read from
  # every mapped trace header, exactly as the walk and `ensureKeys` make
  # them (the same bytes through the same plan), without the walk's reader:
  # 2.3 times fewer ns per trace than walking with keys. Such a file has no
  # Extension 1 or proprietary headers, and every entry lies inside the map.
  let gr = initGeometryReader(ix.segy)
  let mem = src.memory
  let c = src.readCache
  var cur: Cursor # unmapped: the headers held as the pass goes
  ix.keys = newSeqUninit[TraceKeys](ix.entries.len)
  for i, e in ix.entries:
    if c != nil and c.cover(cur, e.offset, e.offset + TraceHeaderSize) == rsFailed and
        not c.holds(e.offset, e.offset + TraceHeaderSize):
      raise newException(
        IOError,
        src.name & " could not be read at byte " & $e.offset & " (" & c.errorText &
          "); try again",
      )
    ix.keys[i] = segyKeys(gr, RawHeaders(std: cast[ByteBuf](addr mem[e.offset])))
    if not tk.tick(e.offset):
      raiseCancelled()

proc indexSegy(
    src: RecordSource,
    keys: bool,
    verify: VerifyMode,
    tk: var ProgressTicker,
    vendors: VendorRegistry,
): TraceIndex =
  var r = openSegyWalk(src)
  var overlaid = false
  if vendors.maps.len > 0:
    # A vendor map's layout over the file's (a Layout stanza's way): for a file
    # that says in its text header that its line and point numbers are times 100.
    overlaid = r.overlayLayout(vendors.vendorLayout(vendorContext(r.file)))
  result = TraceIndex(
    kind: skSegy, contiguous: not src.hasRecordBoundaries, vendorLayout: overlaid
  )
  result.codecs.add TraceCodec(
    kind: skSegy, segyFormat: r.file.format, order: r.file.byteOrder
  )
  if verify == vfSampled and result.indexFixed(r, src):
    if keys:
      result.sampledKeys(MemFileSource(src), tk)
    return
  let gr =
    if keys:
      initGeometryReader(r.file)
    else:
      GeometryReader()
  result.segyIntervalUs = NaN
  var t: SegyTrace
  while r.readTrace(t):
    if not tk.tick(t.offset):
      raiseCancelled()
    if result.entries.len == 0:
      result.segyIntervalUs = knownInterval(t.sampleInterval)
    elif t.sampleInterval != result.segyIntervalUs:
      result.segyIntervalUs = NaN
    let hb =
      TraceHeaderSize + (if t.hasExt1: TraceHeaderSize + t.proprietary.len
      else: 0)
    result.entries.add TraceEntry(
      offset: t.offset,
      headerBytes: uint32(hb),
      numSamples: uint32(t.numSamples),
      channelSet: NoChannelSet,
      scanType: -1,
    )
    result.maxSamples = max(result.maxSamples, t.numSamples)
    if keys:
      result.keys.add segyKeys(gr, r.walkHeaders(t))
    if result.entries.len == 1:
      result.reserveFor(
        src, result.entries[0], result.codecs[0].dataBytes(t.numSamples), keys
      )
  result.segy = r.file
  result.log = r.takeLog()

proc indexSegd(
    src: RecordSource,
    twosComplement8015, keys: bool,
    tk: var ProgressTicker,
    vendors: VendorRegistry,
): TraceIndex =
  var r = openSegd(src, twosComplement8015, headersOnly = true)
  result = TraceIndex(kind: skSegd, contiguous: not src.hasRecordBoundaries)
  while r.nextRecord():
    r.setDeadTraceEdits(vendors.deadTraceEdits(r.record))
    let ri = uint32(result.segdRecords.len)
    var t: SegdTrace
    while r.readTrace(t):
      if not tk.tick(t.offset):
        raiseCancelled()
      let the = int(t.header.traceHeaderExtensions)
      result.entries.add TraceEntry(
        offset: t.offset,
        headerBytes: uint32(SegdTraceHeaderSize + SegdBlockSize * the),
        numSamples: uint32(t.numSamples),
        record: ri,
        channelSet:
          if t.channelSet < 0:
            NoChannelSet
          else:
            uint16(t.channelSet),
        scanType: int8(t.scanType),
        channelType: uint8(r.record.channelType(t)),
      )
      result.maxSamples = max(result.maxSamples, t.numSamples)
      if keys:
        result.keys.add traceKeys(r.record, t)
      if result.entries.len == 1:
        let fmt = r.record.format
        result.reserveFor(
          src,
          result.entries[0],
          if fmt.isSome:
            dataBytes(fmt.get, t.numSamples)
          else:
            0,
          keys,
        )
    result.codecs.add TraceCodec(
      kind: skSegd, segdFormat: r.record.format, twosComplement8015: twosComplement8015
    )
    # A multiplexed record's traces have no bytes of their own to read.
    if r.record.multiplexed:
      result.contiguous = false
    result.segdRecords.add r.record
  result.segdLabel = r.label
  result.segdToc = r.toc
  result.log = r.log

func traceTypeCode(t: Seg2Trace): uint8 =
  # `TraceEntry.channelType` of a SEG-2 trace.
  let tt = t.traceType
  if tt.isSome:
    uint8(ord(tt.get) + 1)
  else:
    0

proc holdSeg2Blocks(src: MemFileSource): seq[Hold] =
  # Unmapped: holds the File Descriptor Block (fixed part, trace pointers,
  # file strings) and every Trace Descriptor Block, not the data blocks: the
  # bytes the walk reads. `IOError` when they cannot be read.
  let c = src.readCache
  let size = src.size
  template mem(): untyped =
    src.memory

  proc fail(c: ptr ReadCache, src: MemFileSource, at: int64) {.noinline, noreturn.} =
    raise newException(
      IOError,
      src.name & " could not be read at byte " & $at & " (" & c.errorText &
        "); try again",
    )

  template holdRange(a, b: int64) =
    var h: Hold
    if c.hold(a, b, h) == rsFailed and not c.holds(a, b):
      fail(c, src, a)
    result.add move(h)

  holdRange(0, min(size, Seg2FixedSize))
  if size < Seg2FixedSize:
    return
  let o = seg2Order(mem.toOpenArray(0, Seg2FixedSize - 1))
  if o.isNone:
    return
  let order = o.get
  let m = int64(getNum[uint16](mem.toOpenArray(0, Seg2FixedSize - 1), 4, order))
  holdRange(0, min(size, Seg2FixedSize + m))
  let n =
    min(int64(getNum[uint16](mem.toOpenArray(0, Seg2FixedSize - 1), 6, order)), m div 4)
  var pointers = newSeq[int64]()
  var limit = size
  for i in 0 ..< int(n):
    let at = Seg2FixedSize + 4 * i
    if at + 4 > size:
      break
    let p = int64(getNum[uint32](mem.toOpenArray(at, at + 3), 0, order))
    pointers.add p
    if p >= Seg2FixedSize + m and p < limit:
      limit = p
  holdRange(0, limit) # the file strings end before the first trace block
  for p in pointers:
    if p < 0 or p >= size:
      continue
    holdRange(p, min(size, p + Seg2FixedSize))
    if p + 4 <= size:
      let bs = int64(getNum[uint16](mem.toOpenArray(int(p), int(p) + 3), 2, order))
      holdRange(p, min(size, p + max(bs, Seg2FixedSize)))

proc indexSeg2(
    src: MemFileSource, twosComplement8015, keys: bool, tk: var ProgressTicker
): TraceIndex =
  # The whole file, from the map: pointers may come in any order.
  result = TraceIndex(kind: skSeg2, contiguous: true)
  let size = src.size
  let held =
    if src.readCache != nil:
      holdSeg2Blocks(src)
    else:
      @[]
  let empty: seq[byte] = @[]
  template data(): untyped =
    (
      if size > 0: src.memory.toOpenArray(0, int(size) - 1)
      else: empty.toOpenArray(0, -1)
    )

  var log: DiagLog
  result.seg2 = readSeg2(data, log, src.name)
  template f(): untyped =
    result.seg2

  let count = max(int64(f.traceCount), 1)
  for t in traces(data, f, log, src.name):
    # Pointers come in any order: the share of traces done, in bytes.
    if not tk.tick(min(int64(result.entries.len) * size div count, size)):
      raiseCancelled()
    let fmt =
      if t.valid:
        t.format
      else:
        none(Seg2SampleFormat)
    var c = 0
    while c < result.codecs.len and result.codecs[c].seg2Format != fmt:
      inc c
    if c == result.codecs.len:
      result.codecs.add TraceCodec(
        kind: skSeg2,
        seg2Format: fmt,
        order: f.order,
        twosComplement8015: twosComplement8015,
      )
    let n = t.sampleCount(size) # bounded by the file (13.3 R4-1)
    result.entries.add TraceEntry(
      offset: t.offset,
      headerBytes:
        if t.valid:
          uint32(t.blockSize)
        else:
          0,
      numSamples: uint32(n),
      record: uint32(c),
      channelSet: NoChannelSet,
      scanType: -1,
      channelType: traceTypeCode(t),
    )
    result.maxSamples = max(result.maxSamples, n)
    if keys:
      result.keys.add traceKeys(f, t)
  result.log = log

proc buildIndex*(
    src: RecordSource,
    kind: SeismicKind,
    twosComplement8015 = false,
    keys = false,
    progress: Progress = nil,
    verify = vfFull,
    vendors = VendorRegistry(),
): TraceIndex =
  ## Walks the stream at the current position of `src` with headers only and
  ## indexes every trace; with `keys`, also collects each trace's geometry
  ## (for `gathers` and `componentGroups`). Problems go to `log`, as with the
  ## readers. SEG-2 is read from the start of a `MemFileSource` (its
  ## pointers are file offsets); `twosComplement8015` then applies to its
  ## format 3. Raises `ValueError` for `skUnknown` and for SEG-2 on another
  ## source.
  ##
  ## The entries of a multiplexed SEG-D record point at its scans (its
  ## traces have no bytes of their own), so such an index is not
  ## `contiguous` and refuses range reads; `openSeismic` indexes a
  ## demultiplexed copy instead.
  ##
  ## `progress` is called about every MiB of the walk with the medium
  ## offset reached and the source's size (-1 unless it is a
  ## `MemFileSource`), and once at the end; when it returns false the walk
  ## stops with `SegCancelledError`.
  ##
  ## `verify = vfSampled` indexes a fixed-length SEG-Y file on a
  ## `MemFileSource` from its size, as `openSeismic` does by default (see
  ## there), and with `keys` reads the keys from every mapped trace header;
  ## the default walks every trace.
  ##
  ## `vendors`: maps whose `(layout)` applies to a SEG-Y file go over its
  ## layout, and the `(deadTraceEdit)` codes of those that apply to a SEG-D
  ## record go into its `deadTraceEdits` (`OpenOptions.vendors`).
  ##
  ## A `MemFileSource` that another program cuts short during the walk gives
  ## the index of what the walk saw (zeros past the cut): ask `src.cutShort`
  ## afterwards, as `openSeismic` does (it raises `IOError` then).
  var tk = initProgressTicker(
    progress,
    if src of MemFileSource:
      MemFileSource(src).size
    else:
      -1,
  )
  result =
    case kind
    of skSegy:
      indexSegy(src, keys, verify, tk, vendors)
    of skSegd:
      indexSegd(src, twosComplement8015, keys, tk, vendors)
    of skSeg2:
      if not (src of MemFileSource):
        raise newException(
          ValueError,
          "SEG-2 is indexed from a memory-mapped file " &
            "(openSeismic or a MemFileSource), not from a stream",
        )
      indexSeg2(MemFileSource(src), twosComplement8015, keys, tk)
    of skUnknown:
      raise newException(ValueError, "buildIndex needs SEG-Y, SEG-D or SEG-2")
  result.detected = true
  if not tk.finish():
    raiseCancelled()
