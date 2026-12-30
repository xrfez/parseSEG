## The trace index's data: where each trace lives (`TraceEntry`), how its
## samples are encoded (`TraceCodec`), and the whole index with the file
## headers (`TraceIndex`). `model/traceindex` builds and reads it and
## re-exports this module.

import ../common/[endians, diagnostics, seismickind]
import ../io/memsource
import ../vendor/maps
import ../segy/[reader as segyreader]
import ../segd/[reader as segdreader]
import ../seg2/[reader as seg2reader]
import ./keys

type
  VerifyMode* = enum
    ## How `openSeismic` checks the trace headers of a fixed-length SEG-Y
    ## file (Rev 1 or later, binary header bytes 3503-3504 = 1).
    vfSampled ## Index computed from the file size; a sample of headers checked.
    vfFull ## Every trace header walked, as for any other file.

  OpenOptions* = object
    ## The rarely changed settings of `openSeismic` (see there). The
    ## defaults suit almost every open.
    verify*: VerifyMode = vfSampled
      ## `vfSampled`: a fixed-length SEG-Y file is indexed from its size,
      ## with a sample of its headers checked; `vfFull` walks every header.
    cache*: string ## An index cache written by `saveIndex`; "" for none.
    demuxDir*: string
      ## Where a multiplexed SEG-D file's demultiplexed copy goes; "" for the
      ## OS temp directory.
    twosComplement8015*: bool ## Read SEG-2 format-3 mantissas as two's complement.
    kind*: SeismicKind = skUnknown
      ## The standard to read the file as, without detecting it: for a file
      ## `detectKind` does not recognize, or takes for another standard.
      ## `skUnknown`, the default, detects.
    vendors*: VendorRegistry
      ## Vendor maps whose `(layout)` entries go over a SEG-Y file's own layout
      ## when the map applies to it (`vendorLayout`): the keys and `fieldValue` then
      ## read the bytes and divisors the map names. An index cache is not used when a
      ## map has a layout (the keys it holds were read without it). The trace edit codes
      ## of a map's `(deadTraceEdit)` count as dead in the SEG-D records it applies to
      ## (`SegdRecord.deadTraceEdits`, `TraceKeys.status`); a cache holds the codes its keys
      ## were read under and is used only under the same ones.
    access*: FileAccess = DefaultAccess
      ## How the file's bytes are reached. `faAuto` (the default) reads
      ## network files unmapped. On Windows it also reads USB and
      ## hot-pluggable disks and volumes it cannot query unmapped (see
      ## `FileAccess`).
      ## `faMapped` maps it; `faUnmapped` reads it with `pread` into
      ## parseSEG's own cache, where a failed read fails its call and the
      ## next call tries again (see `FileAccess`). `SeismicFile.access` says
      ## which one the open used.
      ## `openSeismicBytes` takes no access: its file reports `faMapped`.

  TraceEntry* = object ## Where one trace lives (24 bytes).
    offset*: int64 ## Medium offset of the trace header.
    headerBytes*: uint32 ## Header bytes before the samples (incl. extensions).
    numSamples*: uint32 ## Samples in the trace.
    record*: uint32
      ## Indexes `codecs`: the SEG-D record index, 0 for SEG-Y, the codec of
      ## the trace's sample format for SEG-2 (a SEG-2 file is one record).
    channelSet*: uint16
      ## 0-based SEG-D channel set index, `NoChannelSet` if unknown (and for
      ## SEG-Y); see `channelSetIndex`.
    scanType*: int8 ## 0-based SEG-D scan type index (BCD, < 100), -1 if unknown (SEG-Y).
    channelType*: uint8
      ## SEG-D channel type of the trace's channel set (Rev 1/2 nibble, 1 =
      ## seismic; Rev 3 byte, 0x10 = seismic); 0 for SEG-Y and unknown sets.
      ## SEG-2: 1 + the `Seg2TraceType` ordinal of TRACE_TYPE, 0 if none.

  TraceCodec* = object
    ## How the samples of one SEG-Y file, SEG-D record or SEG-2 sample
    ## format are encoded.
    kind*: SeismicKind ## The standard, which says which format field applies.
    segyFormat*: Option[SampleFormat]
      ## SEG-Y format, when `kind == skSegy`; none if not decodable.
    order*: ByteOrder ## SEG-Y and SEG-2 byte order.
    segdFormat*: Option[SegdSampleFormat]
      ## SEG-D format, when `kind == skSegd`; none if not decodable.
    seg2Format*: Option[Seg2SampleFormat]
      ## SEG-2 format, when `kind == skSeg2`; none if not decodable.
    twosComplement8015*: bool
      ## SEG-D 8015 (and SEG-2 format 3) mantissas read as two's complement.

  JoinGroup* = enum
    ## The `TraceKeys` values a join can change, in the groups it changes
    ## them by (a `set[JoinGroup]` is two bytes).
    jgSourceXy ## `srcX`, `srcY`.
    jgReceiverXy ## `rcvX`, `rcvY`.
    jgSourceZ ## `srcZ`.
    jgReceiverZ ## `rcvZ`.
    jgOffset ## `offset`: distance between the two ends.
    jgSourceStation ## `srcLine`, `srcPoint`, `srcIndex`.
    jgReceiverStation ## `rcvLine`, `rcvPoint`, `rcvIndex`.
    jgComponent ## `component`.
    jgMidpoint ## `cmpX`, `cmpY`: midpoint of the two ends.

  TraceIndex* = object ## Every trace's location plus the file-level headers.
    kind*: SeismicKind ## The standard the file was read as.
    vendorLayout*: bool
      ## A vendor map's layout went over the file's (`OpenOptions.vendors`): its keys
      ## were read through it, so `saveIndex` refuses it.
    entries*: seq[TraceEntry] ## One per trace, in file order.
    codecs*: seq[TraceCodec]
      ## One per SEG-D record; one for SEG-Y; one per sample format for SEG-2.
    contiguous*: bool
      ## Offsets are byte offsets in a plain file, so each trace's headers and
      ## samples are contiguous there (false for tape images and devices, and
      ## for multiplexed SEG-D).
    maxSamples*: int ## Largest `numSamples`.
    segy*: SegyFile ## SEG-Y file headers, when `kind == skSegy`.
    segdLabel*: Option[SegdStorageUnitLabel] ## The SEG-D storage unit label, if any.
    segdRecords*: seq[SegdRecord] ## SEG-D record headers and trailers, by record index.
    segdToc*: seq[SegdToc] ## SEG-D Rev 3 Table of Contents files met.
    seg2*: Seg2File
      ## The SEG-2 File Descriptor Block, when `kind == skSeg2` (trace
      ## descriptors are re-read from the map: `SeismicFile.seg2Trace`).
    log*: DiagLog ## Diagnostics of the walk.
    detected*: bool ## The stream was identified as `kind` and walked.
    keys*: seq[TraceKeys]
      ## Per-trace geometry, parallel to `entries`; empty unless the index was
      ## built with `keys = true` (184 bytes per trace).
    segyIntervalUs*: float64
      ## SEG-Y: the effective sample interval every trace shares (µs for time
      ## data), NaN when unknown, when traces differ or when there are none. For
      ## SEG-D this field is 0 (see `summary`).
    joined*: bool
      ## `keys` were changed by `applyGeometry` or `applySurvey`, so they are
      ## no longer the file's own (`saveIndex` refuses such an index).
    joinedTraces*: seq[set[JoinGroup]]
      ## Per trace, the groups of keys a join (`applyGeometry`, `applySurvey`)
      ## wrote (`writtenGroups`); empty until a join changes a trace. A
      ## `HeaderEditor` keeps these values when it refreshes a trace's keys
      ## from its edited headers; the trace's other keys follow the headers.
    keysRevision*: int
      ## 0 as opened; goes up whenever `keys` change (`ensureKeys`,
      ## `applyGeometry`, `applySurvey`, `HeaderEditor` writes). Data derived
      ## from the keys can be tagged with it and rebuilt when it changes.

const NoChannelSet* = 0xFFFF'u16
  ## `TraceEntry.channelSet` of a trace without a known channel set. The
  ## reader allows at most 65535 sets per scan type, so index 65535 is free.

static:
  doAssert sizeof(TraceEntry) == 24
  doAssert sizeof(set[JoinGroup]) == 2

func changedGroups*(before, after: TraceKeys): set[JoinGroup] =
  ## The groups in which `after` differs from `before` (two unknown values,
  ## NaN, are the same): what a join changed in a trace's keys. For
  ## `markJoined`, a join that replaces known values takes `writtenGroups`.
  func same(x, y: float64): bool {.inline.} =
    x == y or (x.isNaN and y.isNaN)
  result = {}
  template a(): untyped =
    before

  template b(): untyped =
    after

  if not (same(a.srcX, b.srcX) and same(a.srcY, b.srcY)):
    result.incl jgSourceXy
  if not (same(a.rcvX, b.rcvX) and same(a.rcvY, b.rcvY)):
    result.incl jgReceiverXy
  if not same(a.srcZ, b.srcZ):
    result.incl jgSourceZ
  if not same(a.rcvZ, b.rcvZ):
    result.incl jgReceiverZ
  if not same(a.offset, b.offset):
    result.incl jgOffset
  if not (same(a.cmpX, b.cmpX) and same(a.cmpY, b.cmpY)):
    result.incl jgMidpoint
  if not (
    same(a.srcLine, b.srcLine) and same(a.srcPoint, b.srcPoint) and
    a.srcIndex == b.srcIndex
  ):
    result.incl jgSourceStation
  if not (
    same(a.rcvLine, b.rcvLine) and same(a.rcvPoint, b.rcvPoint) and
    a.rcvIndex == b.rcvIndex
  ):
    result.incl jgReceiverStation
  if a.component != b.component:
    result.incl jgComponent

func writtenGroups*(before, after: TraceKeys, overwrite: bool): set[JoinGroup] =
  ## Returns the groups a join changed (`changedGroups`) for `markJoined`.
  ## When a source or receiver X/Y changed and both ends are known in `after`,
  ## also includes each value `deriveGeometry` wrote, even if equal. It writes
  ## each with `overwrite` or when unset in `before` (offset NaN or zero,
  ## either midpoint coordinate NaN). Empty when nothing changed.
  result = changedGroups(before, after)
  if result * {jgSourceXy, jgReceiverXy} != {} and after.hasSourceXY and
      after.hasReceiverXY:
    if overwrite or before.offset.isNaN or before.offset == 0:
      result.incl jgOffset
    if overwrite or before.cmpX.isNaN or before.cmpY.isNaN:
      result.incl jgMidpoint

proc markJoined*(ix: var TraceIndex, trace: int, groups: set[JoinGroup]) =
  ## Records that a join wrote the `groups` of trace `trace`'s keys
  ## (`joinedTraces`), for code that joins geometry itself; `writtenGroups`
  ## gives them from the keys before and after. For a selective join, pass only
  ## the groups whose joined values it kept. Mark only what the join
  ## changed, and the offset and midpoint it derived from ends it replaced
  ## even if they came out equal: a `HeaderEditor` keeps the marked values
  ## over the trace's headers, and lets the rest follow them. It derives each
  ## marked offset (`jgOffset`) or midpoint (`jgMidpoint`) again when the
  ## header coordinates of an unjoined end change and both ends are known. The
  ## joining code bumps `keysRevision` once per join that changed keys.
  if groups == {}:
    return
  if ix.joinedTraces.len != ix.keys.len:
    ix.joinedTraces.setLen ix.keys.len
  ix.joinedTraces[trace].incl groups

func joinedGroups*(ix: TraceIndex, trace: int): set[JoinGroup] {.inline.} =
  ## The groups of trace `trace`'s keys a join wrote (none before a join).
  if trace < ix.joinedTraces.len:
    ix.joinedTraces[trace]
  else:
    {}

func channelSetIndex*(e: TraceEntry): int {.inline.} =
  ## The 0-based channel set index, -1 if unknown.
  if e.channelSet == NoChannelSet:
    -1
  else:
    int(e.channelSet)

func len*(ix: TraceIndex): int {.inline.} =
  ## The number of traces indexed.
  ix.entries.len

func sampleOffset*(e: TraceEntry): int64 {.inline.} =
  ## Medium offset of the trace's first sample byte.
  e.offset + int64(e.headerBytes)

func known*(c: TraceCodec): bool {.inline.} =
  ## True when the samples are decodable (the format is known).
  case c.kind
  of skSegy: c.segyFormat.isSome
  of skSegd: c.segdFormat.isSome
  of skSeg2: c.seg2Format.isSome
  of skUnknown: false

func dataBytes*(c: TraceCodec, samples: int): int =
  ## Bytes holding `samples` samples (0 for an undecodable format).
  if not c.known:
    0
  else:
    case c.kind
    of skSegy:
      samples * sampleSize(c.segyFormat.get)
    of skSegd:
      dataBytes(c.segdFormat.get, samples)
    of skSeg2:
      dataBytes(c.seg2Format.get, samples)
    of skUnknown:
      0

func dataBytes*(ix: TraceIndex, i: int): int {.inline.} =
  ## Sample bytes of trace `i`.
  ix.codecs[ix.entries[i].record].dataBytes(int(ix.entries[i].numSamples))

func prefersFloat64*(ix: TraceIndex): bool =
  ## True when some trace's format would lose precision in float32.
  for c in ix.codecs:
    if c.known:
      let wide =
        case c.kind
        of skSegy:
          prefersFloat64(c.segyFormat.get)
        of skSegd:
          prefersFloat64(c.segdFormat.get)
        of skSeg2:
          prefersFloat64(c.seg2Format.get)
        of skUnknown:
          false
      if wide:
        return true
