## **Internal.** The SEG-D part of `model/writefile`: records written like a
## source file's, whole or as a subset (`writeSegd`, `finishRecord`), and Rev 3
## records built from keys (`writeSegdKeys`). `model/writefile` opens the writer,
## checks its callers' arguments and holds the public documentation.

import std/[math, options, sets, strutils]
import ../common/[diagnostics, endians, years]
import ../io/[records, memsink]
import ../segy/samples as segysamples
import ../segd/[reader as segdreader, writer as segdwriter]
import ../vendor/apply as vendorapply
import ./[traceindex, fieldvalues, keytypes, writeoptions]
from ./summary import CoordinateUnits
from ./keys import traceShotTime
from ../survey/join import GeometryFields
from ../survey/writeback import planKeys
import ../private/[fieldaccess, segyencode, writestate]

proc loadSegdTrace(
    src: SeismicFile, trace: int, rec: SegdRecord, mem: openArray[byte]
): SegdTrace =
  # Trace `trace`'s headers from `mem` (its header bytes), as the reader
  # gives them.
  let e = src.index.entries[trace]
  let hb = int(e.headerBytes)
  result = SegdTrace(layout: rec.layout)
  result.header =
    decodeBlock[SegdTraceHeader](mem.toOpenArray(0, SegdTraceHeaderSize - 1))
  let b1 = SegdTraceHeaderSize
  let extra = hb - SegdTraceHeaderSize - SegdBlockSize
  if extra >= 0:
    case rec.layout
    of slRev2:
      result.ext1 = some(
        decodeBlock[SegdTraceHeaderExt1](mem.toOpenArray(b1, b1 + SegdBlockSize - 1))
      )
    of slRev3:
      result.ext1Rev3 = some(
        decodeBlock[SegdTraceHeaderExt1Rev3](
          mem.toOpenArray(b1, b1 + SegdBlockSize - 1)
        )
      )
  if extra > 0:
    result.extensions = newSeq[byte](extra)
    copyMem(addr result.extensions[0], addr mem[b1 + SegdBlockSize], extra)
  result.offset = e.offset
  result.scanType = int(e.scanType)
  result.channelSet = e.channelSetIndex
  result.numSamples = int(e.numSamples)

proc segdRec*(recNo: int, path: string): string =
  ## **Internal.** How messages name a record of a file.
  "SEG-D record " & $recNo & " of " & path

proc refuse8015(trace: int, path: string, n: int) =
  refuse(
    "SEG-D format 8015 holds samples in groups of 4; trace " & $trace & " of " & path &
      " has " & $n
  )

proc refuseTraceCount(recNo, n: int, path: string) =
  refuse(
    segdRec(recNo, path) & ": " & $n & " samples do not fit the trace header extension"
  )

func traceCountFits(t: SegdTrace, n: int): bool =
  case t.layout
  of slRev2:
    t.ext1.isNone or n <= 0x00_FF_FFFF
  of slRev3:
    n >= 0 and n <= int(high(uint32))

proc setTraceCount(t: var SegdTrace, n: int) =
  t.numSamples = n
  case t.layout
  of slRev2:
    if t.ext1.isSome:
      var x = t.ext1.get
      x.samplesPerTrace = uint32(n)
      t.ext1 = some(x)
  of slRev3:
    if t.ext1Rev3.isSome:
      var x = t.ext1Rev3.get
      x.numSamples = uint32(n)
      t.ext1Rev3 = some(x)

proc setRev2ExtLength(rec: var SegdRecord, ms, recNo: int, path: string) =
  if rec.gh2.isNone:
    refuse(
      segdRec(recNo, path) & " has no General Header #2 for a record length of " & $ms &
        " ms"
    )
  if ms < 0 or ms > 0xFFFFFF:
    refuse(
      segdRec(recNo, path) & ": a record length of " & $ms &
        " ms does not fit General Header #2"
    )
  var g2 = rec.gh2.get
  g2.extRecordLength = uint32(ms)
  rec.gh2 = some(g2)

proc setRev2RecordLength(rec: var SegdRecord, ms, recNo: int, path: string) =
  # `lengthenRev2Record` (`convert/tosegd.nim`) has the same rule for a record
  # that is too short: change both together.
  if ms < 0:
    refuse(segdRec(recNo, path) & ": a record length of " & $ms & " ms is negative")
  if rec.gh1.recordLength == BcdAllF:
    setRev2ExtLength(rec, ms, recNo, path)
    return
  let ms64 = int64(ms)
  if ms64 * 10 mod 1024 == 0:
    let tenths = ms64 * 10 div 1024
    if tenths <= 999:
      rec.gh1.recordLength = int(tenths)
      return
  rec.gh1.recordLength = BcdAllF
  setRev2ExtLength(rec, ms, recNo, path)

proc setRev3RecordLength(rec: var SegdRecord, us: int64, recNo: int, path: string) =
  if us < 0 or us > int64(high(uint32)):
    refuse(
      segdRec(recNo, path) & ": a record length of " & $us &
        " µs does not fit General Header #2"
    )
  if rec.gh1.recordLength == BcdAllF:
    rec.gh2Rev3.extRecordLength = uint32(us)
    return
  if us mod 102400 == 0:
    let tenths = us div 102400
    if tenths <= 999:
      rec.gh1.recordLength = int(tenths)
      return
  rec.gh1.recordLength = BcdAllF
  rec.gh2Rev3.extRecordLength = uint32(us)

proc setName(scan, ch: int): string =
  "channel set " & $ch & " of scan type " & $scan

proc setLabel(rec: SegdRecord, i, j: int): string =
  # A channel set by its own numbers, as `applySegdCount` names it.
  case rec.layout
  of slRev2:
    let c = rec.scanTypes[i].descriptors[j]
    setName(
      if c.scanTypeNumber > 0:
        c.scanTypeNumber
      else:
        i + 1,
      if c.channelSetNumber > 0:
        c.channelSetNumber
      else:
        j + 1,
    )
  of slRev3:
    let c = rec.scanTypes[i].descriptorsRev3[j]
    setName(
      if c.scanTypeNumber > 0:
        c.scanTypeNumber
      else:
        i + 1,
      if c.channelSetNumber > 0:
        int(c.channelSetNumber)
      else:
        j + 1,
    )

proc setRev2End(
    c: var SegdChannelSetDescriptor, g1: SegdGeneralHeader1, n: int, which: string
) =
  # End time is an exact multiple of 2 ms: start + n * BSI / (32 * 2^exp).
  if c.subscanExponent < 0 or c.subscanExponent > 9 or int(g1.baseScanInterval16) <= 0:
    refuse(which & " has no usable sample interval")
  let denom = 32 * (1 shl c.subscanExponent)
  let num = int64(n) * int64(g1.baseScanInterval16)
  if num mod int64(denom) != 0:
    refuse(which & ": an end time for " & $n & " samples is not a multiple of 2 ms")
  let endAt = int64(c.startTime) + num div int64(denom)
  if endAt < 0 or endAt > int64(high(uint16)):
    refuse(
      which & ": an end time of " & $endAt & " (2 ms units) does not fit a channel set"
    )
  c.endTime = uint16(endAt)
  let si = c.sampleIntervalMs(g1)
  let window =
    if si > 0:
      int(round((c.endTimeMs - c.startTimeMs) / si))
    else:
      -1
  if window != n:
    refuse(which & ": the channel set window would not read back as " & $n & " samples")

const TimestampBlockType = 0x42'u8

proc setRev3End(
    c: var SegdChannelSetDescriptorRev3, n: int, which: string, stamped: bool
) =
  if n < 0 or n > int(high(uint32)):
    refuse(which & ": " & $n & " samples do not fit a channel set")
  let interval = int64(c.samplingInterval)
  if interval <= 0:
    refuse(which & " has no sample interval")
  let endAt = int64(c.startTime) + int64(n) * interval
  if endAt < int64(low(int32)) or endAt > int64(high(int32)):
    refuse(which & ": an end time of " & $endAt & " µs does not fit a channel set")
  # Keep the source window beside Timestamps, including legacy nonzero starts.
  if not stamped:
    c.endTime = int32(endAt)
  c.numSamples = uint32(n)

proc applySegdCount(
    rec: var SegdRecord, n, recNo: int, path: string, stamped = default(StampedSets)
) =
  # Rewrites the headers a new sample count changes. The caller passes a copy.
  if n == 0:
    refuse(segdRec(recNo, path) & ": a sample count of 0 cannot be written")
  if rec.isRev3 and rec.gh3.extendedRecordingMode == 1:
    refuse(
      segdRec(recNo, path) & " is in extended recording mode, which keeps the " &
        "record length at 0, so the sample count cannot change"
    )
  if rec.scanTypes.len == 0:
    refuse(
      segdRec(recNo, path) &
        " has no channel set, so a new sample count cannot be written"
    )
  case rec.layout
  of slRev2:
    if n > 0x00_FF_FFFF:
      for s in rec.scanTypes:
        if s.layout != slRev2:
          continue
        for c in s.descriptors:
          if c.channelCount > 0 and c.traceHeaderExtensions > 0:
            refuseTraceCount(recNo, n, path)
    var longest = 0
    var any = false
    for i in 0 ..< rec.scanTypes.len:
      if rec.scanTypes[i].layout != slRev2:
        refuse(
          segdRec(recNo, path) & " has a channel set the record's revision cannot update"
        )
      for j in 0 ..< rec.scanTypes[i].descriptors.len:
        let c = addr rec.scanTypes[i].descriptors[j]
        if c.channelCount > 0:
          any = true
          let st =
            if c.scanTypeNumber > 0:
              c.scanTypeNumber
            else:
              i + 1
          let cs =
            if c.channelSetNumber > 0:
              c.channelSetNumber
            else:
              j + 1
          setRev2End(c[], rec.gh1, n, segdRec(recNo, path) & ", " & setName(st, cs))
          longest = max(longest, int(c.endTime) * 2)
    if not any:
      refuse(
        segdRec(recNo, path) &
          " has no channel set, so a new sample count cannot be written"
      )
    setRev2RecordLength(rec, longest, recNo, path)
  of slRev3:
    var longest = low(int64)
    var any = false
    for i in 0 ..< rec.scanTypes.len:
      if rec.scanTypes[i].layout != slRev3:
        refuse(
          segdRec(recNo, path) & " has a channel set the record's revision cannot update"
        )
      for j in 0 ..< rec.scanTypes[i].descriptorsRev3.len:
        let c = addr rec.scanTypes[i].descriptorsRev3[j]
        if c.channelsInSet > 0:
          any = true
          let st =
            if c.scanTypeNumber > 0:
              c.scanTypeNumber
            else:
              i + 1
          let cs =
            if c.channelSetNumber > 0:
              int(c.channelSetNumber)
            else:
              j + 1
          setRev3End(
            c[], n, segdRec(recNo, path) & ", " & setName(st, cs), (i, j) in stamped
          )
          let span = int64(n) * int64(c.samplingInterval)
          longest = max(longest, max(span, int64(c.endTime)))
    if not any:
      refuse(
        segdRec(recNo, path) &
          " has no channel set, so a new sample count cannot be written"
      )
    setRev3RecordLength(rec, longest, recNo, path)

proc noteRev3Sizes(rec: var SegdRecord, traces: openArray[SegdTrace]) =
  # GH#3 sizes from the bytes about to be written. A zero stays zero.
  if not rec.isRev3:
    return
  var data = rec.headerBytes
  for t in traces:
    var hdr = SegdTraceHeaderSize
    if t.ext1Rev3.isSome:
      hdr += SegdBlockSize
    hdr += t.extensions.len
    data += int64(hdr) + int64(t.samples.len)
  if rec.gh3.dataSize != 0:
    rec.gh3.dataSize = uint64(data)
  if rec.gh3.recordSize != 0:
    rec.gh3.recordSize = uint64(data + int64(rec.trailerRev3.len))

proc rebuildSkew(rec: var SegdRecord, sets: openArray[SubsetSet]) =
  # Rev 2 skew blocks hold one byte per channel and subscan of each channel set, in
  # scan order. A kept channel keeps its own byte; the blocks are as many as
  # the longest scan type needs.
  if rec.layout != slRev2 or rec.gh1.skewBlocks <= 0 or rec.gh1.skewBlocks == BcdAllF:
    return
  var dropped = false
  for ss in sets:
    if ss.kept != max(rec.scanTypes[ss.scan].descriptors[ss.chan].channelCount, 0):
      dropped = true
  for i in 0 ..< rec.scanTypes.len:
    for j in 0 ..< rec.scanTypes[i].descriptors.len:
      var any = false
      for ss in sets:
        if ss.scan == i and ss.chan == j:
          any = true
      if not any and rec.scanTypes[i].descriptors[j].channelCount > 0:
        dropped = true
  if not dropped:
    return
  var fresh = newSeq[seq[byte]](rec.scanTypes.len)
  var most = 0
  for i in 0 ..< rec.scanTypes.len:
    var at = 0
    for j in 0 ..< rec.scanTypes[i].descriptors.len:
      let c = rec.scanTypes[i].descriptors[j]
      let subs = 1 shl (if c.subscanExponent in 0 .. 9: c.subscanExponent else: 0)
      let have = max(c.channelCount, 0)
      var kept: seq[int] = @[]
      for ss in sets:
        if ss.scan == i and ss.chan == j:
          kept = ss.chans
      for sub in 0 ..< subs:
        for ch in kept:
          let from1 = at + sub * have + ch
          fresh[i].add(
            if ch < have and from1 < rec.scanTypes[i].skew.len:
              rec.scanTypes[i].skew[from1]
            else:
              0'u8
          )
      at += subs * have
    most = max(most, (fresh[i].len + SegdBlockSize - 1) div SegdBlockSize)
  for i in 0 ..< rec.scanTypes.len:
    fresh[i].setLen most * SegdBlockSize
    rec.scanTypes[i].skew = fresh[i]
  rec.gh1.skewBlocks = most

proc applySubset(
    rec: var SegdRecord,
    sets: openArray[SubsetSet],
    recNo: int,
    path: string,
    stamped = default(StampedSets),
) =
  # Headers a subset changes: each channel set's channel count (0 when no kept
  # trace is in it), the Rev 2 skew bytes, the end time of a set whose count
  # changed, and, when a count changed or a set emptied, the record
  # length. A set whose count is not known yet (-1) keeps its own. The
  # caller passes a copy.
  var recompute = false
  var longest = low(int64)
  template find(i, j: int): int =
    var at = -1
    for k in 0 ..< sets.len:
      if sets[k].scan == i and sets[k].chan == j:
        at = k
    at

  for ss in sets:
    if ss.n == 0:
      refuse(segdRec(recNo, path) & ": a sample count of 0 cannot be written")
    if ss.n > 0 and ss.n != ss.srcN:
      recompute = true
  rebuildSkew(rec, sets)
  case rec.layout
  of slRev2:
    for i in 0 ..< rec.scanTypes.len:
      for j in 0 ..< rec.scanTypes[i].descriptors.len:
        let c = addr rec.scanTypes[i].descriptors[j]
        let at = find(i, j)
        if at < 0:
          if c.channelCount > 0:
            recompute = true
          c.channelCount = 0
        else:
          c.channelCount = sets[at].kept
          if sets[at].n > 0 and sets[at].n != sets[at].srcN:
            setRev2End(
              c[],
              rec.gh1,
              sets[at].n,
              segdRec(recNo, path) & ", " & setLabel(rec, i, j),
            )
    for s in rec.scanTypes:
      for c in s.descriptors:
        if c.channelCount > 0:
          longest = max(longest, int64(c.endTime) * 2)
  of slRev3:
    for i in 0 ..< rec.scanTypes.len:
      for j in 0 ..< rec.scanTypes[i].descriptorsRev3.len:
        let c = addr rec.scanTypes[i].descriptorsRev3[j]
        let at = find(i, j)
        if at < 0:
          if c.channelsInSet > 0:
            recompute = true
          c.channelsInSet = 0
        else:
          c.channelsInSet = uint32(sets[at].kept)
          if sets[at].n > 0 and sets[at].n != sets[at].srcN:
            setRev3End(
              c[],
              sets[at].n,
              segdRec(recNo, path) & ", " & setLabel(rec, i, j),
              (i, j) in stamped,
            )
    for k in 0 ..< sets.len:
      # The trace length, whether the count changed or not: a set that starts
      # at a negative time ends before its traces do.
      let c = rec.scanTypes[sets[k].scan].descriptorsRev3[sets[k].chan]
      let n =
        if sets[k].n > 0:
          sets[k].n
        else:
          sets[k].srcN
      longest =
        max(longest, max(int64(n) * int64(c.samplingInterval), int64(c.endTime)))
  if recompute:
    case rec.layout
    of slRev2:
      setRev2RecordLength(rec, int(longest), recNo, path)
    of slRev3:
      setRev3RecordLength(rec, longest, recNo, path)

proc resetSegdKeys(s: var WriterState) =
  s.segdPending.setLen 0
  s.segdHaveRec = false
  s.segdRecNo = s.segdLastRecNo
  s.segdRecTime = NaN
  s.segdZeroUtcUs = 0
  s.segdExternal.setLen 0
  s.segdSource = SegdSourceFix()
  s.segdReceiver = SegdReceiverFix()
  s.segdSetT0.setLen 0
  s.segdChannels.setLen 0
  s.segdPendingNoZ = 0

proc dropRecord*(s: var WriterState) =
  ## **Internal.** Forgets the buffered record and any pending subset, including the
  ## keys writer's pending elevation count. Removes the dropped traces from `written`.
  s.written -= s.likeTraces.len + s.segdPending.len
  s.resetSegdKeys()
  s.likeTraces.setLen 0
  s.inRecord = false
  s.subset.setLen 0
  s.likeKept.setLen 0
  s.likeSets.setLen 0
  s.likeSetOf.setLen 0
  s.likePos = 0
  s.likeN = 0
  s.likeSame = true

proc finishRecord*(s: var WriterState) =
  ## **Internal.** The like: path buffers a record so a later count mismatch can be refused
  ## before any byte of it is written. Headers go out only when it is complete.
  if not s.inRecord:
    return
  if s.likeKept.len > 0:
    if s.likePos != s.likeKept.len:
      refuse(
        "SEG-D record " & $s.recIndex & " of " & s.recPath & " is incomplete: " &
          $s.likePos & " of the " & $s.likeKept.len &
          " traces of its subset were written"
      )
    var rec = s.likeRec
    applySubset(rec, s.likeSets, s.recIndex, s.recPath, s.likeStamped)
    if rec.isRev3:
      noteRev3Sizes(rec, s.likeTraces)
    s.segd.writeRecordHeaders(rec)
    for t in s.likeTraces:
      s.segd.writeTrace(t)
    s.segd.endRecord()
    s.inRecord = false
    s.likeTraces.setLen 0
    s.likeKept.setLen 0
    s.likeSets.setLen 0
    s.likeSetOf.setLen 0
    s.likePos = 0
    s.likeN = 0
    s.likeSame = true
    return
  if s.nextTrace != s.recLast + 1:
    refuse(
      "SEG-D record " & $s.recIndex & " of " & s.recPath & " is incomplete: traces " &
        $s.recFirst & ".." & $(s.nextTrace - 1) & " of " & $s.recFirst & ".." &
        $s.recLast & " were written (records are written whole)"
    )
  var rec = s.likeRec
  if not s.likeSame:
    applySegdCount(rec, s.likeN, s.recIndex, s.recPath, s.likeStamped)
    for t in s.likeTraces.mitems:
      setTraceCount(t, s.likeN)
    if rec.isRev3:
      noteRev3Sizes(rec, s.likeTraces)
  s.segd.writeRecordHeaders(rec)
  for t in s.likeTraces:
    s.segd.writeTrace(t)
  s.segd.endRecord()
  s.inRecord = false
  s.likeTraces.setLen 0
  s.likeN = 0
  s.likeSame = true

proc startRecord(s: var WriterState, src: SeismicFile, trace, n: int, t: SegdTrace) =
  # Checks that `trace` can start its record and ends the record in progress.
  # Headers wait until the record's last trace (`finishRecord`).
  template entries(): untyped =
    src.index.entries

  let r = int(entries[trace].record)
  if trace > 0 and int(entries[trace - 1].record) == r:
    var first = trace
    while first > 0 and int(entries[first - 1].record) == r:
      dec first
    refuse(
      "SEG-D record " & $r & " must start with its first trace, " & $first &
        ", not trace " & $trace & " (records are written whole, in input order)"
    )
  var rec = src.index.segdRecords[r]
  if rec.format.isNone:
    refuse(
      "SEG-D record " & $r & " has the undefined format code " & $rec.gh1.formatCode
    )
  let fOut = s.segdFormat.get(rec.format.get)
  if not fOut.definedIn(rec.revision):
    refuse(
      "SEG-D format " & $ord(fOut) & " is not defined in Rev " & $rec.revision &
        " (record " & $r & ")"
    )
  var last = trace
  while last + 1 < entries.len and int(entries[last + 1].record) == r:
    inc last
  let srcN = int(entries[trace].numSamples)
  # An 8015 source written with its own count keeps whatever count it has;
  # a count that is new, or a conversion to 8015, must fill whole groups.
  if fOut == sd8015 and n mod 4 != 0 and (rec.format.get != sd8015 or n != srcN):
    refuse8015(trace, src.path, n)
  if n != srcN:
    var trial = rec
    applySegdCount(trial, n, r, src.path)
    if not traceCountFits(t, n):
      refuseTraceCount(r, n, src.path)
  if s.inRecord:
    s.finishRecord()
  if fOut != rec.format.get:
    rec.gh1.formatCode = ord(fOut)
    rec.format = some(fOut)
    if rec.isRev3:
      var data = rec.headerBytes
      for k in trace .. last:
        data +=
          int64(entries[k].headerBytes) + dataBytes(fOut, int(entries[k].numSamples))
      if rec.gh3.dataSize != 0:
        rec.gh3.dataSize = uint64(data)
      if rec.gh3.recordSize != 0:
        rec.gh3.recordSize = uint64(data + rec.trailerRev3.len)
  s.likeRec = rec
  s.likeStamped.clear()
  s.likeN = n
  s.likeSame = n == srcN
  s.likeTraces.setLen 0
  s.inRecord = true
  s.recPath = src.path
  s.recOpen = src.openId
  s.recIndex = r
  s.recFirst = trace
  s.recLast = last
  s.nextTrace = trace
  s.recFormat = fOut

func isSourceBlock(b: uint8): bool {.inline.} =
  b in 0x15'u8 .. 0x19'u8 or b == 0x1F'u8

proc patchBlocks(bytes: var seq[byte], fileNo: int64, gps: int64) =
  # Rev 3 header blocks of 32 bytes: a Source Description holds the file number,
  # a Timestamp the instant of the first sample. Negative values keep.
  var a = 0
  while a + SegdBlockSize <= bytes.len:
    let kind = bytes[a + SegdBlockSize - 1]
    if fileNo >= 0 and isSourceBlock(kind):
      var b =
        decodeBlock[SegdSourceDescription](bytes.toOpenArray(a, a + SegdBlockSize - 1))
      b.extFileNumber = uint32(fileNo)
      let e = b.encoded
      for q in 0 ..< SegdBlockSize:
        bytes[a + q] = e[q]
    elif gps != low(int64) and kind == TimestampBlockType:
      var b =
        decodeBlock[SegdTimestampHeader](bytes.toOpenArray(a, a + SegdBlockSize - 1))
      b.timeZeroOfData = gps
      let e = b.encoded
      for q in 0 ..< SegdBlockSize:
        bytes[a + q] = e[q]
    a += SegdBlockSize

proc checkRecordingTime*(t: float64, what: string) {.gcsafe.}

proc applyRecordPatch*(rec: var SegdRecord, p: SubsetPatch) =
  ## **Internal.** The record's headers with the patch; ValueError for a name or a value
  ## that does not fit.
  if p.fileNumber < -1 or p.fileNumber > 0xFF_FFFF:
    refuse(
      "a file number of " & $p.fileNumber & " does not fit: 0..16777215, or -1 to keep"
    )
  if not p.time.isNaN:
    checkRecordingTime(p.time, "the subset's time")
  for o in p.headers:
    let (blk, field) = splitName(o)
    let digits =
      if blk.len > 2 and blk.startsWith("gh"):
        blk[2 .. ^1]
      else:
        ""
    let num =
      if digits.len in 1 .. 6 and digits.allCharsInSet({'0' .. '9'}):
        parseInt(digits)
      else:
        -1
    if blk == "gh1":
      if field in ["fileNumber", "year", "julianDay", "hour", "minute", "second"]:
        refuse(
          o.name & ": the file number and the time are set with SubsetPatch.fileNumber " &
            "and SubsetPatch.time, which change every place that holds them"
        )
      rec.gh1.setOverride(hbSegdGh1, field, o)
    elif rec.layout == slRev2 and num >= 3 and num - 3 < rec.sourceHeaders.len:
      rec.sourceHeaders[num - 3].setOverride(hbSegdGhN, field, o)
    else:
      refuse(
        o.name &
          ": the record fields are gh1 and, in Rev 2, the source headers gh3, gh4, ..."
      )
  if p.headers.len > 0:
    # A value that a field cannot hold (a BCD field of too few digits) comes back changed.
    template holds(h, what: untyped) =
      try:
        let e = h.encoded
        var back = decodeBlock[typeof(h)](e)
        back.raw = h.raw
        if back != h:
          refuse("a header value does not fit its field in " & what)
      except SegFormatError as err:
        refuse("a header value does not fit its field in " & what & ": " & err.msg)

    holds(rec.gh1, "General Header #1")
    if rec.layout == slRev2:
      for h in rec.sourceHeaders:
        holds(h, "a source header")
  if p.fileNumber >= 0:
    let n = p.fileNumber
    rec.gh1.fileNumber =
      if n < 10000:
        int(n)
      else:
        BcdAllF
    case rec.layout
    of slRev2:
      if rec.gh2.isSome:
        var g = rec.gh2.get
        g.extFileNumber = uint32(n)
        rec.gh2 = some(g)
      for h in rec.sourceHeaders.mitems:
        h.extFileNumber = uint32(n)
    of slRev3:
      rec.gh2Rev3.extFileNumber = uint32(n)
      patchBlocks(rec.generalBlocks, n, low(int64))
  if not p.time.isNaN:
    let civil = utcFields(int64(floor(p.time)))
    rec.gh1.year = civil.year mod 100
    rec.gh1.julianDay = civil.yearday + 1
    rec.gh1.hour = civil.hour
    rec.gh1.minute = civil.minute
    rec.gh1.second = civil.second
    if rec.layout == slRev3:
      rec.gh3.timeZero = unixToTimestamp(p.time)

proc applyTracePatch(t: var SegdTrace, p: SubsetPatch, startUs: int64) =
  # The subset's file number and, in Rev 3, its time plus the channel set's start.
  if p.fileNumber >= 0:
    t.header.fileNumber =
      if p.fileNumber < 10000:
        int(p.fileNumber)
      else:
        BcdAllF
    t.header.extFileNumber = uint32(p.fileNumber)
  if t.layout == slRev3:
    var gps = low(int64)
    if not p.time.isNaN:
      gps = unixToTimestamp(p.time) + startUs
    patchBlocks(t.extensions, p.fileNumber, gps)

proc beginSubset(s: var WriterState, src: SeismicFile, trace: int) =
  # Starts the record of the traces `startSubset` listed, at its first.
  if src.openId != s.subOpen:
    if src.path != s.subPath:
      refuse("the subset was listed for " & s.subPath & ", not " & src.path)
    s.subRelist = true
    refuse(
      "the subset was listed for another open of " & s.subPath &
        "; list it again (startSubset) or abandonRecord"
    )
  if trace != s.subset[0]:
    refuse("the subset starts with trace " & $s.subset[0] & ", not trace " & $trace)
  template entries(): untyped =
    src.index.entries

  let r = int(entries[trace].record)
  var rec = src.index.segdRecords[r]
  if rec.format.isNone:
    refuse(
      "SEG-D record " & $r & " has the undefined format code " & $rec.gh1.formatCode
    )
  let fOut = s.segdFormat.get(rec.format.get)
  if not fOut.definedIn(rec.revision):
    refuse(
      "SEG-D format " & $ord(fOut) & " is not defined in Rev " & $rec.revision &
        " (record " & $r & ")"
    )
  var sets: seq[SubsetSet] = @[]
  var setOf: seq[int] = @[]
  # Each kept trace's channel: its place among the record's traces of its set. Only a
  # Rev 2 skew rebuild reads it; the walk over the record is kept for the next subset.
  let wantChans = rec.layout == slRev2 and rec.gh1.skewBlocks in 1 .. 98
  if wantChans and not (s.chOpen == src.openId and s.chRec == r and s.chIdx.len > 0):
    var first = trace
    while first > 0 and int(entries[first - 1].record) == r:
      dec first
    var counts: seq[tuple[key, n: int]] = @[]
    s.chIdx.setLen 0
    var at0 = first
    while at0 < entries.len and int(entries[at0].record) == r:
      let key = int(entries[at0].scanType) * 65536 + entries[at0].channelSet.int
      var c = -1
      for q in 0 ..< counts.len:
        if counts[q].key == key:
          c = q
      if c < 0:
        counts.add (key: key, n: 0)
        c = counts.high
      s.chIdx.add int32(counts[c].n)
      inc counts[c].n
      inc at0
    s.chOpen = src.openId
    s.chRec = r
    s.chFirst = first
  for pos, k in s.subset:
    let e = entries[k]
    let (st, cs) = (int(e.scanType), e.channelSetIndex)
    let known =
      st >= 0 and st < rec.scanTypes.len and cs >= 0 and
      cs < (
        if rec.layout == slRev2: rec.scanTypes[st].descriptors.len
        else: rec.scanTypes[st].descriptorsRev3.len
      )
    if not known:
      refuse("trace " & $k & " of " & src.path & " has no known channel set")
    var at = -1
    for i in 0 ..< sets.len:
      if sets[i].scan == st and sets[i].chan == cs:
        at = i
    if at < 0:
      sets.add SubsetSet(scan: st, chan: cs, n: -1, srcN: int(e.numSamples))
      at = sets.high
    inc sets[at].kept
    sets[at].chans.add(
      if wantChans:
        int(s.chIdx[k - s.chFirst])
      else:
        0
    )
    setOf.add at
  if fOut != rec.format.get:
    rec.gh1.formatCode = ord(fOut)
    rec.format = some(fOut)
  rec.applyRecordPatch(s.subPatch)
  s.likeRec = rec
  s.likeStamped.clear()
  s.vctxKey = ""
  s.likeSets = sets
  s.likeSetOf = setOf
  s.likeKept = s.subset
  s.likeShot = none(KeptShot)
  s.subset.setLen 0
  s.likePos = 0
  s.likeN = 0
  s.likeSame = false
  s.likeTraces.setLen 0
  s.inRecord = true
  s.recPath = src.path
  s.recOpen = src.openId
  s.recIndex = r
  s.recFirst = s.likeKept[0]
  s.recLast = s.likeKept[^1]
  s.nextTrace = s.recFirst
  s.recFormat = fOut

proc checkAbsolute(s: WriterState, src: SeismicFile) =
  # Refuses a new time for the subset just begun when its record is in relative time.
  template rec(): untyped =
    src.index.segdRecords[s.recIndex]

  if rec.isRev3 and not s.subPatch.time.isNaN and rec.gh3.relativeTimeMode == 1:
    refuse(
      "SubsetPatch.time: " & segdRec(s.recIndex, src.path) & " is in relative time " &
        "(General Header #3, byte 30) and takes no absolute time"
    )

func setsTimestamp(overrides: openArray[HeaderOverride]): bool =
  result = false
  for o in overrides:
    if o.name == "timestamp.timeZeroOfData":
      return true

proc checkShot(
    s: WriterState, t: SegdTrace, trace: int, startUs: int64
): Option[KeptShot] =
  # The shot of a subset's trace by its input Timestamp, none without one. Refuses a trace
  # of another shot than the record's first: one new time does not fit both.
  result = none(KeptShot)
  let at =
    if t.layout == slRev3:
      findBlock(t.extensions, TimestampBlockType)
    else:
      -1
  if at >= 0:
    let stamp = decodeBlock[SegdTimestampHeader](
      t.extensions.toOpenArray(at, at + SegdBlockSize - 1)
    ).timeZeroOfData
    # Wraps, as the file may hold any Timestamp; a difference that fits int64 stays exact.
    let shot = KeptShot(trace: trace, us: stamp -% startUs)
    if s.likeShot.isSome:
      let first = s.likeShot.get
      if shot.us != first.us:
        refuse(
          "SubsetPatch.time: trace " & $trace & " of " & s.recPath &
            " belongs to another " & "shot than trace " & $first.trace &
            " (its Timestamp minus its channel set's start " & "differs by " &
            $(shot.us -% first.us) & " microseconds): one new time does not fit both"
        )
    result = some(shot)

const NoVendorMaps = VendorRegistry()

proc vendorOverride(
    t: var SegdTrace,
    o: HeaderOverride,
    field: string,
    reg: VendorRegistry,
    ctx: VendorContext,
) =
  # Writes a vendor map field into the trace's extension blocks: the first block
  # (Rev 2: by extension number from 2; Rev 3: by type byte) where it applies.
  if reg.maps.len == 0:
    refuse(
      o.name & ": no vendor maps are set: vendor overrides need a writer opened like " &
        "a SEG-D file (openSeismicWriter(path, like = f)) and useVendorMaps"
    )
  let v =
    case o.value.kind
    of fvInt:
      VendorValue(kind: vvInt, intVal: o.value.intVal)
    of fvFloat:
      VendorValue(kind: vvFloat, floatVal: o.value.floatVal)
    of fvText:
      VendorValue(kind: vvText, text: o.value.text)
  var why: seq[string]
  var done = false
  var at = 0
  var k = 0
  while not done and at + SegdBlockSize <= t.extensions.len:
    var span = SegdBlockSize
    var area =
      VendorArea(kind: vtTraceExt, blockIndex: -1, blockType: -1, extIndex: k + 2)
    if t.layout == slRev3:
      let ty = t.extensions[at + 31]
      area = VendorArea(
        kind: vtBlock,
        blockIndex: -1,
        blockType: int(ty),
        where: "traceHeader",
        extIndex: -1,
      )
      if ty == BlockTypePosition1 and at + 96 <= t.extensions.len and
          t.extensions[at + 63] == BlockTypePosition2 and
          t.extensions[at + 95] == BlockTypePosition3:
        span = 3 * SegdBlockSize
    try:
      reg.setVendorField(
        ctx, area, t.extensions.toOpenArray(at, at + span - 1), field, v
      )
      done = true
    except VendorFieldAbsentError as e:
      if e.msg notin why:
        why.add e.msg
    except ValueError as e:
      # The field is decoded here: a value that does not fit is refused, not tried elsewhere.
      refuse(o.name & ": " & e.msg)
    at += span
    inc k
  if not done:
    refuse(
      o.name & ": " &
        (if why.len == 0: "the trace has no extension blocks"
        else: why.join("; "))
    )

func hasVendorOverride(overrides: openArray[HeaderOverride]): bool =
  for o in overrides:
    if o.name.startsWith("vendor."):
      return true

proc ensureVendorContext(s: var WriterState, key: string, rec: SegdRecord) =
  # The context `(when (record ...))` reads, for the record as it will be written
  # (the source headers as encoded, after a subset's patch); made once per record.
  if s.vctxKey != key:
    let blocks = s.vendor.usesRecordBlocks
    s.vctx = vendorContext(rec, blocks)
    if blocks and rec.layout == slRev2:
      s.vctx.general.setLen 0
      for g in rec.sourceHeaders:
        s.vctx.general.add g.encoded
    s.vctxKey = key

proc overrideSegd(
    t: var SegdTrace,
    overrides: openArray[HeaderOverride],
    reg: VendorRegistry = NoVendorMaps,
    ctx: VendorContext = VendorContext(),
) =
  for o in overrides:
    let (blk, field) = splitName(o)
    case blk
    of "trace":
      t.header.setOverride(hbSegdTrace, field, o)
    of "ext1":
      case t.layout
      of slRev2:
        if t.ext1.isNone:
          refuse(o.name & ": the trace has no Trace Header Extension #1")
        var x = t.ext1.get
        x.setOverride(hbSegdExt1, field, o)
        t.ext1 = some(x)
      of slRev3:
        if t.ext1Rev3.isNone:
          refuse(o.name & ": the trace has no Trace Header Extension #1")
        var x = t.ext1Rev3.get
        x.setOverride(hbSegdExt1Rev3, field, o)
        t.ext1Rev3 = some(x)
    of "vendor":
      t.vendorOverride(o, field, reg, ctx)
    of "timestamp":
      # Rev 3: the Timestamp block's fields, e.g. the instant of the first sample.
      let at =
        if t.layout == slRev3:
          findBlock(t.extensions, TimestampBlockType)
        else:
          -1
      if at < 0:
        refuse(o.name & ": the trace has no Timestamp block")
      var x = decodeBlock[SegdTimestampHeader](
        t.extensions.toOpenArray(at, at + SegdBlockSize - 1)
      )
      x.setOverride(hbSegdTimestamp, field, o)
      if field == "timeZeroOfData" and x.timeZeroOfData == 0:
        let channel = traceNumber(t.header, t.ext1Rev3.get(SegdTraceHeaderExt1Rev3()))
        refuse(o.name & ": zero means not set for trace channel " & $channel)
      let e = x.encoded
      for q in 0 ..< SegdBlockSize:
        t.extensions[at + q] = e[q]
    else:
      refuse(
        o.name & ": SEG-D trace blocks are trace, ext1, vendor and (Rev 3) timestamp"
      )

proc writeSegd*[T: SampleType](
    s: var WriterState,
    src: SeismicFile,
    trace: int,
    samples: openArray[T],
    overrides: openArray[HeaderOverride],
    keys: ptr TraceKeys,
    fields: GeometryFields,
) =
  ## **Internal.** Writes trace `trace` of `src` like itself: checks it, puts `keys` and
  ## `overrides` into its headers and buffers it until its record ends.
  if s.segdFresh:
    refuse(
      "a writer opened from SegdOutputOptions takes traces from keys " &
        "(writeTrace(w, keys, samples)), not template traces"
    )
  if src.demuxPath.len > 0:
    refuse(
      src.path & " holds multiplexed SEG-D; convert it to a demultiplexed file first"
    )
  let e = src.index.entries[trace]
  let r = int(e.record)
  let n = samples.len
  let srcN = int(e.numSamples)
  if int(e.headerBytes) < SegdTraceHeaderSize:
    refuse("the headers of trace " & $trace & " lie outside the file")
  s.copyTemplateHeaders(src, trace, SegdTraceHeaderSize)
  template rec(): untyped =
    src.index.segdRecords[r]

  # Read only the original extensions, and only where the reader uses source time.
  let extAt = min(s.hdr.len, SegdTraceHeaderSize + SegdBlockSize)
  let ownShot =
    rec.isRev3 and not s.subPatch.time.isNaN and (
      s.subset.len > 0 or s.likeKept.len > 0
    ) and rec.startTimeMs(int(e.scanType), e.channelSetIndex) == 0 and
    traceShotTime(s.hdr.toOpenArray(extAt, s.hdr.high), rec.gh3.timeZero).isSome
  if keys != nil:
    s.keysPlan.planKeys(src, trace, keys[], s.hdr, fields)
  var t = loadSegdTrace(src, trace, rec, s.hdr)
  # A finished subset record ends when a trace that starts a record comes.
  if s.subset.len == 0 and s.likeKept.len > 0 and s.likePos == s.likeKept.len and
      (trace == 0 or int(src.index.entries[trace - 1].record) != r):
    s.finishRecord()
  # A subset's traces take the record's patch first, then the overrides.
  if s.subset.len == 0 and s.likeKept.len == 0:
    if overrides.hasVendorOverride:
      s.ensureVendorContext($src.openId & ":" & $r, src.index.segdRecords[r])
    t.overrideSegd(overrides, s.vendor, s.vctx)
  let begun = s.subset.len > 0
  if begun:
    s.beginSubset(src, trace)
  let sameRec = s.inRecord and s.recOpen == src.openId and s.recIndex == r
  if s.inRecord and s.recIndex == r and s.recOpen != src.openId and s.recPath == src.path:
    let unfinished =
      if s.likeKept.len > 0:
        s.likePos < s.likeKept.len
      else:
        s.nextTrace <= s.recLast
    # A complete record is not abandoned: it was only not flushed.
    let continued = trace > 0 and int(src.index.entries[trace - 1].record) == r
    if unfinished:
      refuse(
        segdRec(r, s.recPath) &
          " was started from another open of that file; abandonRecord drops it"
      )
    elif continued:
      refuse(segdRec(r, s.recPath) & " was started from another open of that file")
  var flip = false
  var shot = none(KeptShot)
  try:
    if begun:
      s.checkAbsolute(src)
    if s.likeKept.len > 0:
      # A subset record: its traces in the listed order, one count per channel set.
      if not sameRec:
        refuse(
          "SEG-D record " & $s.recIndex & " of " & s.recPath & " is incomplete: " &
            $s.likePos & " of the " & $s.likeKept.len &
            " traces of its subset were written"
        )
      if s.likePos == s.likeKept.len:
        refuse(
          segdRec(r, src.path) & ": all " & $s.likeKept.len & " traces of its subset " &
            "are written (startSubset starts the next record)"
        )
      if trace != s.likeKept[s.likePos]:
        refuse(
          "SEG-D record " & $r & ": trace " & $s.likeKept[s.likePos] &
            " comes next, not " & $trace &
            " (a subset's traces are written in the order listed)"
        )
      let at = s.likeSetOf[s.likePos]
      var sets = s.likeSets
      if sets[at].n >= 0 and sets[at].n != n:
        refuse(
          segdRec(r, src.path) & ": " & setLabel(
            s.likeRec, sets[at].scan, sets[at].chan
          ) & " has " & $sets[at].n & " samples; trace " & $trace & " has " & $n
        )
      if s.recFormat == sd8015 and n mod 4 != 0 and
          (src.index.segdRecords[r].format.get != sd8015 or n != srcN):
        refuse8015(trace, src.path, n)
      if n != srcN and not traceCountFits(t, n):
        refuseTraceCount(r, n, src.path)
      var fresh = false
      if sets[at].n < 0:
        sets[at].n = n
        var trial = s.likeRec
        applySubset(trial, sets, r, src.path)
        fresh = true
      if n != srcN:
        setTraceCount(t, n)
      let startUs =
        if s.likeRec.layout == slRev3:
          int64(
            s.likeRec.scanTypes[sets[at].scan].descriptorsRev3[sets[at].chan].startTime
          )
        else:
          0'i64
      if ownShot:
        refuse("SubsetPatch.time: trace " & $trace & " states its own shot")
      if not s.subPatch.time.isNaN and not overrides.setsTimestamp:
        shot = s.checkShot(t, trace, startUs)
      t.applyTracePatch(s.subPatch, startUs)
      if overrides.hasVendorOverride:
        s.ensureVendorContext("subset", s.likeRec)
      t.overrideSegd(overrides, s.vendor, s.vctx)
      if fresh:
        s.likeSets = sets
    elif sameRec:
      if trace != s.nextTrace:
        refuse(
          "SEG-D record " & $r & ": trace " & $s.nextTrace & " comes next, not " & $trace &
            " (a record's traces are written in input order)"
        )
      if n != s.likeN and not (s.likeSame and n == srcN):
        refuse(
          segdRec(r, src.path) & " has " & $s.likeN & " samples; trace " & $trace &
            " has " & $n
        )
      if s.recFormat == sd8015 and n mod 4 != 0 and
          (src.index.segdRecords[r].format.get != sd8015 or n != srcN):
        refuse8015(trace, src.path, n)
      if s.likeSame and n != srcN:
        var trial = s.likeRec
        applySegdCount(trial, n, r, src.path)
        if not traceCountFits(t, n):
          refuseTraceCount(r, n, src.path)
        flip = true
      elif not s.likeSame and not traceCountFits(t, n):
        refuseTraceCount(r, n, src.path)
    else:
      s.startRecord(src, trace, n, t)
    t.index =
      if s.likeKept.len > 0:
        s.likePos
      else:
        trace - s.recFirst
    t.numSamples = n
    t.samples = newSeq[byte](dataBytes(s.recFormat, n))
    # 8015 fractions as the input was read: its convention is the file's.
    encodeSamples(
      s.recFormat, samples, t.samples, src.index.codecs[r].twosComplement8015
    )
    if t.layout == slRev3 and findBlock(t.extensions, TimestampBlockType) >= 0:
      s.likeStamped.incl (int(e.scanType), e.channelSetIndex)
    s.likeTraces.add t
    if flip:
      s.likeSame = false
    s.nextTrace = trace + 1
    if s.likeKept.len > 0:
      inc s.likePos
      if s.likeShot.isNone:
        s.likeShot = shot # here, as a refused trace may come again
  except CatchableError:
    # A refused first trace leaves nothing of the record: the caller may start another.
    if begun:
      s.dropRecord()
    raise

# ------------------------------------------------------- SEG-D from keys --

const SegdExtNumMax = 0xFF_FFFF ## Extended file and trace numbers are 24-bit.

func segdSeismic(c: SegdChannelType): bool {.inline.} =
  c == sctSeismic or c == sctEm

func crsToWrite(opts: SegdOutputOptions): string =
  if opts.crsText.len > 0:
    opts.crsText
  elif opts.units == cuMeters:
    "((OGP:P1/11 CRS))\nHC,1,6,1,metre\n"
  elif opts.units == cuFeet:
    "((OGP:P1/11 CRS))\nHC,1,6,1,feet\n"
  else:
    ""

proc crsBlockBytes(text: string): seq[byte] =
  result = @[]
  var i = 0
  while i < text.len:
    let n = min(31, text.len - i)
    var b = newSeq[byte](32)
    for k in 0 ..< n:
      b[k] = byte(text[i + k])
    for k in n .. 30:
      b[k] = byte(' ')
    b[31] = BlockTypeCrs
    result.add b
    i += 31

proc positionBlock(x, y, z: float64, valid: bool, stanza: uint16): SegdPositionBlock =
  let zz = if z.isNaN or not valid: Inf else: z
  let xx = if valid: x else: Inf
  let yy = if valid: y else: Inf
  SegdPositionBlock(
    tuple1Coord1: xx,
    tuple1Coord2: yy,
    tuple1Coord3: zz,
    stanzaId1: (if valid: stanza else: 0'u16),
    position1Valid: uint8(ord(valid)),
    position1Quality: uint8(ord(valid)),
    tuple2Coord1: Inf,
    tuple2Coord2: Inf,
    tuple2Coord3: Inf,
    blockType1: BlockTypePosition1,
    blockType2: BlockTypePosition2,
    blockType3: BlockTypePosition3,
  )

const
  SegdTimeMin = -631152000.0 ## 1950-01-01T00:00:00 UTC: the earliest GH#1 year.
  SegdTimeMax = 2524608000.0 ## 2050-01-01T00:00:00 UTC: past the latest GH#1 year.
  BlockTypeSourceInfo = 0x20'u8 ## Additional Source Info: source event time.

func segdExtCount(hasPos, hasOrient, hasSrc, hasSrcPos, stamped: bool): int {.inline.} =
  # THE#1 plus the optional blocks. Each Position takes three blocks.
  1 + 3 * ord(hasPos) + ord(hasSrc) + 3 * ord(hasSrcPos) + 2 * ord(stamped) +
    ord(hasOrient)

proc checkRotation(v: float32, what: string) =
  if v.isNaN or v == Inf or v == -Inf:
    refuse(what & " is not a finite rotation (" & $v & ")")

proc checkOrientation(o: TraceOrientation) =
  checkRotation(o.rotationX, "rotationX")
  checkRotation(o.rotationY, "rotationY")
  checkRotation(o.rotationZ, "rotationZ")
  checkRotation(o.referenceOrientation, "referenceOrientation")
  if o.rotationNorthApplied and not o.rotationApplied:
    refuse("rotationNorthApplied is set but rotationApplied is not")
  if o.time.isNaN:
    return
  if o.time == Inf or o.time == -Inf:
    refuse("orientation time is not finite (" & $o.time & ")")
  let us = (o.time - float64(GpsEpochUnix)) * 1e6
  if us < -9.0e18 or us > 9.0e18:
    refuse("orientation time does not fit a SEG-D timestamp (" & $o.time & ")")

proc orientationBlock(o: TraceOrientation, shotGpsUs: int64): SegdOrientation =
  let stamp =
    if o.time.isNaN:
      shotGpsUs
    else:
      utcUsToGpsUs(int64(round(o.time * 1e6)))
  SegdOrientation(
    rotationX: o.rotationX,
    rotationY: o.rotationY,
    rotationZ: o.rotationZ,
    referenceOrientation: o.referenceOrientation,
    timestamp: stamp,
    orientationType: o.orientationType,
    refOrientationValid: uint8(ord(o.refOrientationValid)),
    rotationApplied: uint8(ord(o.rotationApplied)),
    rotationNorthApplied: uint8(ord(o.rotationNorthApplied)),
    blockType: BlockTypeOrientation,
  )

proc checkRecordingTime*(t: float64, what: string) {.gcsafe.} =
  ## **Internal.** General Header #1 holds a two-digit year read as 1950-2049. A time outside
  ## that, or one that is not finite, cannot be written.
  if t.isNaN or t == Inf or t == -Inf:
    refuse(what & " is not a finite recording time (" & $t & ")")
  if t < SegdTimeMin or t >= SegdTimeMax:
    refuse(what & " does not fit a SEG-D General Header #1 year (1950-2049), not " & $t)

proc recordingTime(k: TraceKeys, opts: SegdOutputOptions, recNo: int64): float64 =
  # The record's time: the first trace's keys, else the option. Never invented.
  if not k.time.isNaN:
    checkRecordingTime(k.time, "keys.time")
    return k.time
  if not opts.time.isNaN:
    checkRecordingTime(opts.time, "SegdOutputOptions.time")
    return opts.time
  refuse(
    "SEG-D record " & $recNo & " has no recording time: set keys.time or " &
      "SegdOutputOptions.time"
  )

proc fileNumberOf(k: TraceKeys): int64 =
  let r = k.record
  if r.isNaN or r < 0 or r > float64(SegdExtNumMax) or r != round(r):
    refuse(
      "the keys give no SEG-D file number (record " & $r & "; a whole number 0.." &
        $SegdExtNumMax & ")"
    )
  int64(r)

proc t0Of(k: TraceKeys): int32 =
  if k.t0Ms.isNaN:
    return 0
  let us = round(k.t0Ms * 1000)
  if us < float64(low(int32)) or us > float64(high(int32)):
    refuse("start time " & $k.t0Ms & " ms does not fit a SEG-D Rev 3 channel set")
  int32(us)

proc checkStation(line, point: float64, what: string): bool =
  # True when the station is known. A line and a point that are both 0, or
  # both NaN, are unknown (the reader gives NaN back).
  let ln = not line.isNaN
  let pn = not point.isNaN
  if ln != pn:
    refuse("a " & what & " station needs both a line and a point")
  if not ln:
    return false
  if line <= -8388608.0 or line >= 8388608.0 or point <= -8388608.0 or point >= 8388608.0:
    refuse(
      what & " station " & $line & "/" & $point & " does not fit a SEG-D Rev 3 field"
    )
  not (line == 0 and point == 0)

proc setReceiverStation(e: var SegdTraceHeaderExt1Rev3, line, point: float64) =
  proc one(whole: var int32, ext: var float64, v: float64) =
    let r = round(v)
    if v == r and r >= -8388607 and r <= 8388607 and int32(r) != -1:
      whole = int32(r)
    else:
      whole = -1
      ext = v

  if line == 0 and point == 0:
    return
  one(e.receiverLineNumber, e.extReceiverLineNumber, line)
  one(e.receiverPointNumber, e.extReceiverPointNumber, point)

proc newSetT0(s: WriterState, ct: SegdChannelType, t0: int32): bool =
  # Check the set's start and say whether the accepted trace would set it.
  for c in s.segdSetT0:
    if c.channelType == ct:
      if c.t0Us != t0:
        refuse(
          "SEG-D channel set " & $ct & " has one start time, " &
            $(float64(c.t0Us) / 1000) & " ms; this trace has " & $(float64(t0) / 1000) &
            " ms (a channel set has one sample window)"
        )
      return false
  true

proc sameNum(a, b: float64): bool {.inline.} =
  a == b or (a.isNaN and b.isNaN)

proc noteSource(
    src: var SegdSourceFix, k: TraceKeys, hasSt, hasXY: bool, recNo: int64
) =
  if not hasSt and not hasXY:
    return
  if not src.seen:
    src = SegdSourceFix(
      seen: true,
      hasStation: hasSt,
      hasXY: hasXY,
      line: k.srcLine,
      point: k.srcPoint,
      x: k.srcX,
      y: k.srcY,
      z: k.srcZ,
      index: k.srcIndex,
    )
    return
  let stationDiff =
    hasSt != src.hasStation or (
      hasSt and
      not (
        sameNum(k.srcLine, src.line) and sameNum(k.srcPoint, src.point) and
        k.srcIndex == src.index
      )
    )
  let xyDiff =
    hasXY != src.hasXY or (
      hasXY and
      not (sameNum(k.srcX, src.x) and sameNum(k.srcY, src.y) and sameNum(k.srcZ, src.z))
    )
  if stationDiff or xyDiff:
    refuse(
      "SEG-D record " & $recNo & " has one source (the general header); " &
        "this trace's source differs"
    )

func knownStation(line, point: float64): bool {.inline.} =
  # True when checkStation would accept the station. A partial station was
  # already refused at write time.
  not line.isNaN and not point.isNaN and not (line == 0.0 and point == 0.0)

proc noteReceiver(
    r: var SegdReceiverFix,
    k: TraceKeys,
    hasSt, hasXY: bool,
    recNo: int64,
    channel: int,
    ct: SegdChannelType,
) =
  # A receiver gather is one receiver. The first trace fixes it; a later
  # trace that differs is the caller's error, named by its channel.
  if not r.seen:
    r = SegdReceiverFix(
      seen: true,
      hasStation: hasSt,
      hasXY: hasXY,
      line: k.rcvLine,
      point: k.rcvPoint,
      x: k.rcvX,
      y: k.rcvY,
      z: k.rcvZ,
      index: k.rcvIndex,
    )
    return
  let stationDiff =
    hasSt != r.hasStation or (
      hasSt and
      not (
        sameNum(k.rcvLine, r.line) and sameNum(k.rcvPoint, r.point) and
        k.rcvIndex == r.index
      )
    )
  let xyDiff =
    hasXY != r.hasXY or (
      hasXY and
      not (sameNum(k.rcvX, r.x) and sameNum(k.rcvY, r.y) and sameNum(k.rcvZ, r.z))
    )
  if stationDiff or xyDiff:
    refuse(
      "SEG-D record " & $recNo & " is one receiver; trace channel " & $channel & " (" &
        $ct & ") has a different receiver"
    )

proc sourceExtBytes(
    k: TraceKeys, fileNo, shotGpsUs: int64, stanza: uint16, stamped, hasSrcPos: bool
): seq[byte] =
  # This trace's source, in the order the reader and the standard use: a
  # Source Description, Additional Source Info, then the source Position.
  # A 0/0 station leaves the source unnamed without losing its shot time.
  let hasSt = knownStation(k.srcLine, k.srcPoint)
  let sb = SegdSourceDescription(
    extFileNumber: uint32(fileNo),
    sourceLineNumber: if hasSt: k.srcLine else: 0.0,
    sourcePointNumber: if hasSt: k.srcPoint else: 0.0,
    sourcePointIndex:
      if hasSt:
        uint8(k.srcIndex)
      else:
        0'u8,
    sourceSetNumber: 1,
    depthIndex: 1,
    blockType: 0x1F,
  )
  result = @(sb.encoded)
  if stamped:
    var info = SegdAdditionalSourceInfo(time: shotGpsUs, blockType: BlockTypeSourceInfo)
    for i in 0 ..< info.errorDescription.len:
      info.errorDescription[i] = ' '
    result.add info.encoded
  if hasSrcPos:
    if k.hasSourceXY:
      result.add positionBlock(k.srcX, k.srcY, k.srcZ, true, stanza).encoded
    else:
      result.add positionBlock(0, 0, NaN, false, 0).encoded

proc checkFinite(v: float64, what: string) =
  # NaN is an unknown coordinate; an infinite one reads back as no position.
  if v == Inf or v == -Inf:
    refuse(
      what & " is infinite (" & $v &
        "); a coordinate or elevation is a number, or NaN for unknown"
    )

proc checkSegdStatus(k: TraceKeys, ct: SegdChannelType) =
  if segdSeismic(ct) and k.status == tsAuxiliary:
    refuse("an auxiliary trace needs an auxiliary SEG-D channel type, not " & $ct)
  if not segdSeismic(ct) and k.status in {tsLive, tsDead}:
    refuse("channel type " & $ct & " reads back as auxiliary, not " & $k.status)

func depthIndexOf(k: TraceKeys): uint8 =
  # A receiver depth index is never 0 (1 = shallowest). The keys leave it 0
  # when unset. The field is a byte, as the keys hold it, so every other
  # value fits.
  if k.depthIndex == 0: 1'u8 else: k.depthIndex

proc channelOf(k: TraceKeys): int =
  if k.channel.isNaN:
    return -1
  if k.channel < 1 or k.channel > float64(SegdExtNumMax) or k.channel != round(
    k.channel
  ):
    refuse(
      "channel " & $k.channel & " is not a SEG-D trace number (a whole number 1.." &
        $SegdExtNumMax & ")"
    )
  int(k.channel)

proc setBcdOrExt(small: var int, ext: var uint32, n: int64, digits: int) =
  # `digits` BCD digits, or all-F plus the extended field.
  var lim = 1
  for i in 1 .. digits:
    lim *= 10
  if n < lim:
    small = int(n)
  else:
    small = BcdAllF
    ext = uint32(n)

proc chNumber(s: WriterState, ct: SegdChannelType, ch: int): int =
  # The trace number for a trace of channel set `ct`: `ch` (-1 for NaN),
  # refused when the set has it already; for NaN the lowest number the set
  # has not used. Nothing is recorded until the trace is kept (`noteChannel`).
  for c in s.segdChannels:
    if c.channelType == ct:
      if ch < 0:
        return c.nextFree
      if ch in c.used:
        refuse(
          "channel " & $ch & " is already used in SEG-D channel set " & $ct &
            " (a trace number is unique in a channel set)"
        )
      return ch
  if ch < 0: 1 else: ch

proc noteChannel(s: var WriterState, ct: SegdChannelType, n: int) =
  var i = -1
  for j, c in s.segdChannels:
    if c.channelType == ct:
      i = j
  if i < 0:
    s.segdChannels.add SegdSetChannels(channelType: ct, nextFree: 1)
    i = s.segdChannels.high
  s.segdChannels[i].used.incl n
  while s.segdChannels[i].nextFree in s.segdChannels[i].used:
    inc s.segdChannels[i].nextFree

proc flushSegdKeys(s: var WriterState) =
  # Writes the buffered record and forgets it. A failure while writing
  # discards the output: the record headers are already in the file.
  if s.segdPending.len == 0:
    s.segdHaveRec = false
    return
  let opts = s.segdOpts
  let fileNo = s.segdRecNo
  let fmt = opts.format
  let crs = crsToWrite(opts)
  let stanza: uint16 = if crs.len > 0: 1 else: 0
  doAssert not s.segdRecTime.isNaN,
    "a SEG-D record was buffered without a recording time"
  let tzGps = utcUsToGpsUs(s.segdZeroUtcUs)
  var stamped = false
  var setType: seq[SegdChannelType] = @[]
  var setCount: seq[int] = @[]
  var setT0: seq[int32] = @[]
  var setPos: seq[bool] = @[]
  var setOf = newSeq[int](s.segdPending.len)
  for i, p in s.segdPending:
    var found = -1
    for j, ct in setType:
      if ct == p.channelType:
        found = j
    if found < 0:
      setType.add p.channelType
      setCount.add 0
      setT0.add p.t0Us
      setPos.add false
      found = setType.len - 1
    setOf[i] = found
    # The whole record can use set starts only if they give every first sample.
    stamped = stamped or p.timestampOverride or p.sample0GpsUs != tzGps + setT0[found]
    inc setCount[found]
    if p.keys.hasReceiverXY:
      setPos[found] = true
  let rg = opts.receiverGather
  # One skeleton per channel set: Rev 3 requires every trace of a set to
  # carry the same number of header extensions, equal to the descriptor.
  var setSrc = newSeq[bool](setType.len)
  var setSrcPos = newSeq[bool](setType.len)
  var setOrient = newSeq[bool](setType.len)
  for j, ct in setType:
    var anyOrient = false
    var missing = -1
    for i, p in s.segdPending:
      if setOf[i] != j:
        continue
      if rg:
        if knownStation(p.keys.srcLine, p.keys.srcPoint) or p.keys.hasSourceXY:
          setSrc[j] = true
        if p.keys.hasSourceXY:
          setSrcPos[j] = true
      if p.orientation.isSome:
        anyOrient = true
      elif missing < 0:
        missing = i
    if anyOrient and missing >= 0:
      refuse(
        "SEG-D channel set " & $ct &
          ": give every trace of a channel set an orientation, or none; trace channel " &
          $s.segdPending[missing].channel & " has none"
      )
    setOrient[j] = anyOrient
    setSrc[j] = stamped or setSrc[j]
  var traces = newSeq[SegdTrace](s.segdPending.len)
  for i, p in s.segdPending:
    let si = setOf[i]
    let exts =
      segdExtCount(setPos[si], setOrient[si], setSrc[si], setSrcPos[si], stamped)
    let ch = p.channel
    var t = SegdTrace(layout: slRev3, index: i, numSamples: opts.numSamples)
    var hdr = SegdTraceHeader(
      scanTypeNumber: 1,
      traceHeaderExtensions: uint8(exts),
      traceEdit:
        case p.keys.status
        of tsDead:
          1'u8
        of tsUnknown:
          # stored as live: SEG-D has no unknown seismic status
          0'u8
        of tsLive, tsAuxiliary:
          0'u8,
    )
    var fileSmall = 0
    var fileExt = 0'u32
    setBcdOrExt(fileSmall, fileExt, fileNo, 4)
    hdr.fileNumber = fileSmall
    hdr.extFileNumber = fileExt
    let csNo = si + 1
    var csSmall = 0
    var csExt = 0'u32
    setBcdOrExt(csSmall, csExt, int64(csNo), 2)
    hdr.channelSetNumber = csSmall
    hdr.extChannelSetNumber = uint16(csNo)
    var trSmall = 0
    var trExt = 0'u32
    setBcdOrExt(trSmall, trExt, int64(ch), 4)
    hdr.traceNumber = trSmall
    t.header = hdr
    var e = SegdTraceHeaderExt1Rev3(
      numSamples: uint32(opts.numSamples),
      sensorType: p.keys.sensorType,
      groupIndex: p.keys.component,
      depthIndex: depthIndexOf(p.keys),
      reshootIndex: p.keys.reshootIndex,
      extTraceNumber: uint32(ch),
      blockType: BlockTypeTraceHeaderExt1,
    )
    if checkStation(p.keys.rcvLine, p.keys.rcvPoint, "receiver"):
      e.setReceiverStation(p.keys.rcvLine, p.keys.rcvPoint)
      e.receiverPointIndex = int8(p.keys.rcvIndex)
    t.ext1Rev3 = some(e)
    var extBytes = newSeq[byte]()
    if setPos[si]:
      let k = p.keys
      let pos =
        if k.hasReceiverXY:
          positionBlock(k.rcvX, k.rcvY, k.rcvZ, true, stanza)
        else:
          positionBlock(0, 0, NaN, false, 0)
      extBytes.add pos.encoded
    # A position after the source description belongs to the source.
    let shotGpsUs = p.sample0GpsUs - p.t0Us
    if setSrc[si]:
      extBytes.add sourceExtBytes(
        p.keys, fileNo, shotGpsUs, stanza, stamped, setSrcPos[si]
      )
    if stamped:
      extBytes.add SegdTimestampHeader(
        timeZeroOfData: p.sample0GpsUs, blockType: TimestampBlockType
      ).encoded
    if setOrient[si]:
      extBytes.add orientationBlock(p.orientation.get, shotGpsUs).encoded
    t.extensions = extBytes
    t.samples = p.samples
    t.overrideSegd(p.overrides)
    traces[i] = t
  var rec = SegdRecord(layout: slRev3, format: some(fmt), revision: opts.revision)
  rec.generalBlocks = crsBlockBytes(crs)
  let src = s.segdSource
  if src.hasStation:
    # The keys' depth index is the receiver's (THE#1). The source description
    # has its own, which the keys do not carry, and 0 is not allowed there
    # either: 1 is the shallowest.
    let sb = SegdSourceDescription(
      extFileNumber: uint32(fileNo),
      sourceLineNumber: src.line,
      sourcePointNumber: src.point,
      sourcePointIndex: uint8(src.index),
      sourceSetNumber: 1,
      depthIndex: 1,
      blockType: 0x1F,
    )
    rec.generalBlocks.add @(sb.encoded)
  if src.hasXY:
    rec.generalBlocks.add @(positionBlock(src.x, src.y, src.z, true, stanza).encoded)
  let nOpt = rec.generalBlocks.len div SegdBlockSize
  let additional = 2 + nOpt
  let civil = utcFields(floorDiv(s.segdZeroUtcUs, 1_000_000'i64))
  var gh1 = SegdGeneralHeader1(
    formatCode: ord(fmt),
    recordType: 8,
    recordLength: BcdAllF,
    year: civil.year mod 100,
    julianDay: civil.yearday + 1,
    hour: civil.hour,
    minute: civil.minute,
    second: civil.second,
    scanTypesPerRecord: 1,
    skewBlocks: 0,
    extendedHeaderBlocks: 0,
    externalHeaderBlocks: 0,
  )
  var extSmall = 0
  var extBig = 0'u32
  setBcdOrExt(extSmall, extBig, int64(s.segdExternal.len div SegdBlockSize), 2)
  gh1.externalHeaderBlocks = extSmall
  rec.external = move s.segdExternal
  var fileSmall = 0
  var fileExt = 0'u32
  setBcdOrExt(fileSmall, fileExt, fileNo, 4)
  gh1.fileNumber = fileSmall
  if additional <= 14:
    gh1.additionalGhBlocks = uint8(additional)
  else:
    gh1.additionalGhBlocks = 0xF
  let nCS = setType.len
  if nCS <= 99:
    gh1.channelSetsPerScanType = nCS
  else:
    gh1.channelSetsPerScanType = BcdAllF
  let span = opts.sampleIntervalUs * float64(opts.numSamples)
  # The short field holds only these intervals (1/16 ms units); any other
  # is 0xFF, with the µs value in General Header #2.
  const ShortScanIntervals = [1.0, 2.0, 4.0, 8.0, 16.0, 32.0, 64.0, 128.0]
  let sixteenths = opts.sampleIntervalUs / 62.5
  if sixteenths in ShortScanIntervals:
    gh1.baseScanInterval16 = uint8(sixteenths)
  else:
    gh1.baseScanInterval16 = 0xFF
  rec.gh1 = gh1
  var gh2 = SegdGeneralHeader2Rev3(
    extFileNumber: uint32(fileNo),
    revisionMajor: opts.revision.major,
    revisionMinor: opts.revision.minor,
    blockType: BlockTypeGeneralHeader2,
  )
  if additional > 14:
    gh2.extAdditionalGhBlocks = uint16(additional)
  if nCS > 99:
    gh2.extChannelSetsPerScanType = uint16(nCS)
  gh2.extExternalHeaderBlocks = extBig
  if gh1.baseScanInterval16 == 0xFF:
    gh2.dominantSamplingInterval = uint32(opts.sampleIntervalUs)
  var longest = span
  for t0 in setT0:
    longest = max(longest, float64(t0) + span)
  # in range: writeSegdKeys refuses a window whose end does not fit an int32
  gh2.extRecordLength = uint32(longest)
  rec.gh2Rev3 = gh2
  rec.gh3 = SegdGeneralHeader3(timeZero: tzGps, blockType: BlockTypeGeneralHeader3)
  var descs: seq[SegdChannelSetDescriptorRev3] = @[]
  for j, ct in setType:
    var d = SegdChannelSetDescriptorRev3(
      scanTypeNumber: 1,
      channelSetNumber: uint16(j + 1),
      channelType: uint8(ord(ct)),
      numSamples: uint32(opts.numSamples),
      descaleMultiplier: 1.0,
      channelsInSet: uint32(setCount[j]),
      samplingInterval: uint32(opts.sampleIntervalUs),
      arrayForming: 1,
      traceHeaderExtensions:
        uint8(segdExtCount(setPos[j], setOrient[j], setSrc[j], setSrcPos[j], stamped)),
      verticalStack: 1,
      blockType1: BlockTypeChannelSet1,
      blockType2: BlockTypeChannelSet2,
      blockType3: BlockTypeChannelSet3,
    )
    for i in 0 ..< d.description.len:
      d.description[i] = ' '
    if not stamped:
      d.startTime = setT0[j]
      d.endTime = int32(float64(setT0[j]) + span)
    descs.add d
  rec.scanTypes = @[SegdScanType(layout: slRev3, descriptorsRev3: descs)]
  computeRev3Sizes(rec, traces)
  rec.traceCount = traces.len
  try:
    s.segd.writeRecordHeaders(rec)
    for t in traces:
      s.segd.writeTrace(t)
    s.segd.endRecord()
  except CatchableError:
    s.discardOutput()
    raise
  s.segdLastRecNo = fileNo
  s.segdNoZ += s.segdPendingNoZ
  s.resetSegdKeys()

const MaxExternalHeader = 0xFF_FFFF * SegdBlockSize
  ## Bytes of a SEG-D external header the writer accepts: General Header #2's extended
  ## external header block count is 24 bits (and GH#3's 32-bit header size holds a header
  ## this long). The reader holds at most `DefaultMaxHeaderBytes` (256 MiB) of header
  ## areas by default; a longer header reads back `incomplete`.

proc checkExternal(s: WriterState, h: openArray[byte], sameRecord: bool) =
  # An external header of the keys form: its length, and agreement with the
  # one the record's first trace set. Nothing is changed.
  if h.len == 0:
    return
  if h.len mod SegdBlockSize != 0:
    refuse(
      "an external header is whole 32-byte blocks; this one has " & $h.len & " bytes"
    )
  if h.len > MaxExternalHeader:
    refuse(
      "an external header of " & $h.len & " bytes is longer than " & $MaxExternalHeader &
        " (General Header #2's 24-bit block count could not hold it)"
    )
  if sameRecord and (
    h.len != s.segdExternal.len or
    not equalMem(unsafeAddr h[0], unsafeAddr s.segdExternal[0], h.len)
  ):
    refuse(
      "the external header differs from the one the first trace of SEG-D record " &
        $s.segdRecNo &
        " set (a record has one external header: pass it with the first trace, " &
        "and nothing or the same bytes with the others)"
    )

proc writeSegdKeys*[T: SampleType](
    s: var WriterState,
    k: TraceKeys,
    samples: openArray[T],
    overrides: openArray[HeaderOverride],
    channelType: SegdChannelType,
    orientation: Option[TraceOrientation],
    externalHeader: openArray[byte],
) =
  ## **Internal.** Validates a trace built from keys before flushing or changing its record.
  let n = s.segdOpts.numSamples
  if samples.len != n:
    refuse(
      "a SEG-D channel set has one sample count, " & $n &
        " (SegdOutputOptions.numSamples); this trace has " & $samples.len
    )
  let recNo = fileNumberOf(k)
  # The buffered record takes more traces of its number, a written one takes none.
  if recNo <= s.segdLastRecNo or recNo < s.segdRecNo:
    refuse(
      "SEG-D records are written in order; record " & $recNo & " follows record " &
        $s.segdRecNo
    )
  if not s.open:
    return
  let sameRecord = s.segdHaveRec and recNo == s.segdRecNo
  checkExternal(s, externalHeader, sameRecord)
  if not k.intervalUs.isNaN and
      wholeInterval(k.intervalUs) != s.segdOpts.sampleIntervalUs:
    refuse(
      "the keys' sample interval is " & $wholeInterval(k.intervalUs) &
        " µs, the output's is " & $s.segdOpts.sampleIntervalUs
    )
  checkSegdStatus(k, channelType)
  for (v, what) in [
    (k.srcX, "source X"),
    (k.srcY, "source Y"),
    (k.srcZ, "source elevation"),
    (k.rcvX, "receiver X"),
    (k.rcvY, "receiver Y"),
    (k.rcvZ, "receiver elevation"),
  ]:
    checkFinite(v, what)
  if (k.hasSourceXY or k.hasReceiverXY) and crsToWrite(s.segdOpts).len == 0:
    refuse(
      "coordinates need a CRS in the file: set SegdOutputOptions.units (metres or feet) " &
        "or crsText"
    )
  let ch = channelOf(k)
  let num =
    if sameRecord:
      s.chNumber(channelType, ch)
    else:
      max(ch, 1)
  let t0 = t0Of(k)
  let dt = s.segdOpts.sampleIntervalUs
  if float64(t0) + dt * float64(n) > float64(high(int32)):
    refuse(
      "a window of " & $n & " samples at " & $dt & " µs from " & $(float64(t0) / 1000) &
        " ms does not fit a SEG-D Rev 3 channel set end time"
    )
  let hasRcv = checkStation(k.rcvLine, k.rcvPoint, "receiver")
  let hasSrc = checkStation(k.srcLine, k.srcPoint, "source")
  if hasRcv and (k.rcvIndex < -128 or k.rcvIndex > 127):
    refuse("receiver point index " & $k.rcvIndex & " does not fit a SEG-D Rev 3 int8")
  if hasSrc and (k.srcIndex < 0 or k.srcIndex > 255):
    refuse("source point index " & $k.srcIndex & " does not fit a SEG-D Rev 3 byte")
  var recTime: float64
  var src: SegdSourceFix
  var rcv: SegdReceiverFix
  if sameRecord:
    if not k.time.isNaN:
      checkRecordingTime(k.time, "keys.time")
    recTime = s.segdRecTime
    src = s.segdSource
    rcv = s.segdReceiver
  else:
    recTime = recordingTime(k, s.segdOpts, recNo)
  let recorded = if k.time.isNaN: recTime else: k.time
  if orientation.isSome:
    checkOrientation(orientation.get)
  if s.segdOpts.receiverGather:
    rcv.noteReceiver(k, hasRcv, k.hasReceiverXY, recNo, num, channelType)
  else:
    src.noteSource(k, hasSrc, k.hasSourceXY, recNo)
  let addSetT0 = not sameRecord or s.newSetT0(channelType, t0)
  # A bad override fails here, before the trace joins the record.
  var probe = SegdTrace(layout: slRev3, ext1Rev3: some(SegdTraceHeaderExt1Rev3()))
  for o in overrides:
    if o.name.startsWith("timestamp."):
      probe.extensions = @(SegdTimestampHeader(blockType: TimestampBlockType).encoded)
      break
  probe.header.traceNumber = num
  probe.overrideSegd(overrides)
  var raw = newSeq[byte](dataBytes(s.segdOpts.format, n))
  encodeSamples(s.segdOpts.format, samples, raw)
  var ov = newSeq[HeaderOverride](overrides.len)
  for i, o in overrides:
    ov[i] = o
  # An unknown delay is stored as zero. Use that delay for exact clocks too.
  let exact =
    if k.t0Ms.isNaN:
      var timed = k
      timed.t0Ms = 0
      timed.firstSampleUs
    else:
      k.firstSampleUs
  let sample0UtcUs =
    if exact.isSome:
      exact.get
    elif sameRecord and recorded == recTime:
      s.segdZeroUtcUs + t0
    else:
      int64(round(recorded * 1e6)) + t0
  let sampleGps =
    if probe.extensions.len > 0:
      beI64(probe.extensions, 0)
    else:
      utcUsToGpsUs(sample0UtcUs)
  if sampleGps < low(int64) + max(t0, 0) or sampleGps > high(int64) + min(t0, 0):
    refuse("SEG-D shot time does not fit a timestamp for trace channel " & $num)
  # A refusal must leave even a preceding record buffered.
  if s.segdHaveRec and recNo > s.segdRecNo:
    s.flushSegdKeys()
  if not sameRecord:
    # Keep record zero in UTC, but subtract the trace delay on the file clock.
    s.segdRecTime = recTime
    s.segdZeroUtcUs = sample0UtcUs - t0
    s.segdExternal = @externalHeader # the record's first trace sets it
  s.segdSource = src
  s.segdReceiver = rcv
  if addSetT0:
    s.segdSetT0.add SegdSetT0(channelType: channelType, t0Us: t0)
  if (not k.rcvZ.isNaN and not k.hasReceiverXY) or
      (not k.srcZ.isNaN and not k.hasSourceXY):
    inc s.segdPendingNoZ
  s.noteChannel(channelType, num)
  s.segdPending.add SegdKeyTrace(
    keys: k,
    channelType: channelType,
    samples: raw,
    timestampOverride: probe.extensions.len > 0,
    overrides: ov,
    orientation: orientation,
    t0Us: t0,
    channel: num,
    sample0GpsUs: sampleGps,
  )
  s.segdHaveRec = true
  s.segdRecNo = recNo

proc closeSegd*(s: var WriterState, log: var DiagLog) =
  ## **Internal.** Ends the record in progress and closes the sink.
  if s.segdFresh:
    if s.written == 0:
      refuse("no traces were written")
    s.flushSegdKeys()
  elif s.subset.len > 0:
    refuse(
      "the subset listed for " & s.subPath & " has no trace written (write its " &
        "traces, or abandonRecord)"
    )
  elif s.inRecord:
    s.finishRecord()
  if s.segdNoZ > 0:
    log.report(
      sevWarning,
      dcValidation,
      "not written: an elevation without its location's " & "X/Y, in " & $s.segdNoZ &
        " traces",
      loc = Location(file: s.path),
    )
  s.segd.close()
  log.add s.segd.log
  s.sink.close()
  s.sink = nil
