## Splits traces into gathers and groups multi-component traces.
##
## The library never assumes shot gathers: node data is often packed as
## receiver gathers in standard SEG-D or SEG-Y with minimal header changes.
## `gathers` splits an index (built with `keys = true`) into gathers and
## derives each one's kind from its geometry:
##
## - at most one known source and several receivers: a shot (common
##   source) gather;
## - one receiver and several sources: a receiver gather;
## - one receiver, at most one source: a shot if it is a single trace or one
##   trace per component; a receiver gather when the traces' times differ
##   (repeated shots at one source point, recorded by one receiver, also a
##   continuous record of one receiver); else
##   `gkUnknown` (equal times, the keys cannot tell). Time is not part of
##   the source identity: a shot whose traces carry different timestamps is
##   still one source;
## - several of both: `gkOther`.
##
## A SEG-Y sorting code of CMP (2, 3, 8, 9) or common offset (7) names the
## gathers outright. Common receiver (6) does unless the geometry is plainly
## a shot (one source, several receivers).
##
## A SEG-Y file with sorting code 4 (stacked) is split into sections of kind
## `gkStack`, whatever its ensemble numbers are. A section is a run of traces
## with the same inline number or the same crossline number, whichever gives
## fewer runs (inline if equal). A trace without a line number (0 or NaN)
## belongs to the run before it, or to the first run at the start of the file.
## So a line numbered 0 is not told apart: its traces join the line before it,
## or the first line with another number. When no trace states a line number,
## or no run has two traces that do, the whole file is one section. Sources
## and receivers are not counted.
##
## Nothing is assumed: a gather whose keys cannot tell (e.g. a SEG-D 2.x
## receiver gather whose sources live only in vendor blocks) is `gkUnknown`.
##
## A SEG-D record is one gather. Outside stacked sections, the SEG-Y trace
## sorting code (binary 3229-3230) picks the key whose changes
## separate gathers: the ensemble number for sorted data (2-4, 6, 8, 9), the
## offset for common-offset data (7), else the field record number. A key
## that never changes falls back to the receiver station (sort 6) or the
## field record. SEG-2 files split the same way, with TRACE_SORT read as the
## SEG-Y code it names (AS_ACQUIRED 1, CDP_GATHER 2, CDP_STACK 4,
## COMMON_SOURCE 5, COMMON_RECEIVER 6, COMMON_OFFSET 7); the record key is
## SHOT_SEQUENCE_NUMBER.
##
## Only seismic traces count: SEG-D auxiliary channel sets and SEG-2
## TEST_DATA / UPHOLE traces are ignored when classifying and grouping.
## Stations are compared on every known key (line, point, index,
## coordinates); unknown values (NaN) match each other.
##
## `componentGroups` collects the traces of one station recorded from one
## source: the components of a multi-component receiver (Rev 3 group index,
## else the sensor type; SEG-Y trace identification codes 11-17 and 27-41).

import std/[tables, sets, math, options]
import ./[traceindex, keys]
import ../private/checks
from ../seg2/headers import Seg2TraceType, Seg2TraceSort, traceSort
from ../segd/reader import isRev3

type
  GatherKind* = enum
    ## What a gather holds, from its geometry and declared sorting.
    gkUnknown = "unknown" ## The keys cannot tell.
    gkShot = "shot" ## Common source.
    gkReceiver = "receiver" ## Common receiver.
    gkCmp = "cmp" ## Common midpoint (CDP) grouping.
    gkOffset = "offset" ## Common offset (declared by SEG-Y).
    gkOther = "other" ## Several sources and several receivers.
    gkStack = "stack" ## A section of a stacked SEG-Y file: one line, or the whole file.

  Gather* = object ## A run of consecutive traces that form one gather.
    kind*: GatherKind
    traces*: Slice[int] ## Trace indices into the index.
    sources*: int
      ## Distinct known sources among its seismic traces. 0 for `gkStack`,
      ## where they are not counted.
    receivers*: int
      ## Distinct known receiver stations among its seismic traces. 0 for
      ## `gkStack`, where they are not counted.

  ComponentGroup* = object ## The traces of one receiver station from one source.
    station*: TraceKeys ## Keys of the group's first trace.
    traces*: seq[int] ## Trace indices, in file order.
    components*: seq[uint8] ## Component of each trace (parallel to `traces`).

  StationId = array[5, uint64]

  SplitKey = enum
    ## The key whose changes separate SEG-Y gathers.
    byRecord
    byEnsemble
    byOffset
    byReceiver

func bitsOf(x: float64): uint64 {.inline.} =
  # Bit pattern with one NaN and one zero, so equal keys hash equally.
  if x.isNaN:
    0x7FF8_0000_0000_0000'u64
  else:
    cast[uint64](x + 0.0)

func sourceId(k: TraceKeys): StationId =
  [
    bitsOf(k.srcLine),
    bitsOf(k.srcPoint),
    uint64(cast[uint16](k.srcIndex)),
    bitsOf(k.srcX),
    bitsOf(k.srcY),
  ]

func receiverId(k: TraceKeys): StationId =
  [
    bitsOf(k.rcvLine),
    bitsOf(k.rcvPoint),
    uint64(cast[uint16](k.rcvIndex)),
    bitsOf(k.rcvX),
    bitsOf(k.rcvY),
  ]

func knownSource(k: TraceKeys): bool =
  not (k.srcLine.isNaN and k.srcPoint.isNaN and k.srcX.isNaN and k.srcY.isNaN)

func knownReceiver(k: TraceKeys): bool =
  not (k.rcvLine.isNaN and k.rcvPoint.isNaN and k.rcvX.isNaN and k.rcvY.isNaN)

func isSeismic*(ix: TraceIndex, i: int): bool =
  ## False for auxiliary traces. With keys, `TraceKeys.isSeismic` (status
  ## not `tsAuxiliary`: SEG-Y auxiliary trace codes included). Without keys,
  ## from the index entry alone: false for SEG-D channel types other than
  ## seismic or EM and SEG-2 TEST_DATA and UPHOLE traces; true for SEG-Y and
  ## for traces of unknown channel sets.
  if ix.keys.len == ix.entries.len:
    return ix.keys[i].isSeismic
  let e = ix.entries[i]
  if ix.kind == skSeg2:
    e.channelType notin {uint8(ord(ttTestData) + 1), uint8(ord(ttUphole) + 1)}
  elif ix.kind == skSegy or e.channelSet == NoChannelSet:
    true
  elif ix.segdRecords[e.record].isRev3:
    e.channelType in {0x10'u8, 0x11'u8}
  else:
    e.channelType == 1

const SmallCount = 8
  ## Distinct stations that are told apart by comparing them, before a hash
  ## set is made.

type StationCount = object
  # The first few distinct stations are kept in an array and compared one
  # by one. The ninth makes the hash set.
  n: int ## Stations in `first`; `SmallCount + 1` once `more` holds them all.
  first: array[SmallCount, StationId]
  more: HashSet[StationId]

proc incl(c: var StationCount, id: StationId) =
  if c.n > SmallCount:
    c.more.incl id
  else:
    for i in 0 ..< c.n:
      if c.first[i] == id:
        return
    if c.n < SmallCount:
      c.first[c.n] = id
    else:
      for x in c.first:
        c.more.incl x
      c.more.incl id
    inc c.n

func len(c: StationCount): int {.inline.} =
  if c.n > SmallCount: c.more.len else: c.n

proc classify*(ix: TraceIndex, s: Slice[int]): Gather =
  ## Counts the distinct sources and receivers of the seismic traces in `s`
  ## (all traces, if none is seismic) and derives the gather kind from them;
  ## `gkUnknown` when the receivers are unknown.
  ix.requireKeys()
  result = Gather(traces: s)
  if s.a == s.b:
    # One trace is a shot when its receiver is known, whether seismic or not.
    template k(): untyped =
      ix.keys[s.a]

    result.sources = ord(knownSource(k))
    result.receivers = ord(knownReceiver(k))
    result.kind = if result.receivers == 0: gkUnknown else: gkShot
    return
  var anySeismic = false
  for i in s:
    if ix.isSeismic(i):
      anySeismic = true
      break
  var src, rcv: StationCount
  var n = 0
  var components: set[uint8]
  var timeSeen = false
  var time0: float64
  var timesDiffer = false
  for i in s:
    if ix.isSeismic(i) or not anySeismic:
      template k(): untyped =
        ix.keys[i]

      if knownSource(k):
        src.incl sourceId(k)
      if knownReceiver(k):
        rcv.incl receiverId(k)
      components.incl k.component
      if not timeSeen:
        time0 = k.time
        timeSeen = true
      elif not (k.time == time0 or (k.time.isNaN and time0.isNaN)):
        timesDiffer = true
      inc n
  result.sources = src.len
  result.receivers = rcv.len
  result.kind =
    if rcv.len == 0:
      gkUnknown
    elif src.len <= 1 and rcv.len > 1:
      gkShot
    elif rcv.len == 1 and src.len > 1:
      gkReceiver
    elif rcv.len == 1:
      # One station, at most one source. A single trace, or one trace per
      # component, is a shot. Repeated shots at that one point, recorded by
      # this receiver, have times that differ: a receiver gather. Equal
      # times stay unknown. Time is not folded into the source identity.
      if n == 1 or components.card == n:
        gkShot
      elif timesDiffer:
        gkReceiver
      else:
        gkUnknown
    else:
      gkOther

func sameKey(a, b: TraceKeys, by: SplitKey): bool =
  case by
  of byRecord:
    bitsOf(a.record) == bitsOf(b.record)
  of byEnsemble:
    bitsOf(a.ensemble) == bitsOf(b.ensemble)
  of byOffset:
    bitsOf(a.offset) == bitsOf(b.offset)
  of byReceiver:
    receiverId(a) == receiverId(b)

proc constantKey(ix: TraceIndex, by: SplitKey): bool =
  result = true
  for i in 1 ..< ix.len:
    if not sameKey(ix.keys[i], ix.keys[0], by):
      return false

func sortingCode(s: Option[Seg2TraceSort]): int =
  # The SEG-Y trace sorting code a SEG-2 TRACE_SORT names; 0 if none.
  if s.isNone:
    0
  else:
    case s.get
    of tsAsAcquired: 1
    of tsCdpGather: 2
    of tsCdpStack: 4
    of tsCommonSource: 5
    of tsCommonReceiver: 6
    of tsCommonOffset: 7

type LineRuns = object # The runs of traces with one line number (inline or crossline).
  stated: int ## Traces that state a number.
  runs: int
  line: float64 ## The number of the current run; 0 before the first.

func startsRun(r: var LineRuns, line: float64): bool {.inline.} =
  # Counts the next trace. An unset number (0 or NaN) continues the current run.
  result = false
  if line != 0 and not line.isNaN:
    inc r.stated
    if line != r.line:
      inc r.runs
      r.line = line
      result = true

proc stackGathers(ix: TraceIndex): seq[Gather] =
  var inlines, crosslines: LineRuns
  for k in ix.keys:
    discard inlines.startsRun(k.inline)
    discard crosslines.startsRun(k.crossline)
  let byCrossline =
    inlines.runs == 0 or (crosslines.runs > 0 and crosslines.runs < inlines.runs)
  let best = if byCrossline: crosslines else: inlines
  var first = 0
  if best.runs < best.stated: # else no run has two traces that state a number
    result = newSeqOfCap[Gather](best.runs)
    var current: LineRuns
    for i in 0 ..< ix.len:
      let line =
        if byCrossline:
          ix.keys[i].crossline
        else:
          ix.keys[i].inline
      if current.startsRun(line) and current.runs > 1:
        result.add Gather(kind: gkStack, traces: first .. i - 1)
        first = i
  result.add Gather(kind: gkStack, traces: first .. ix.len - 1)

proc gathers*(ix: TraceIndex): seq[Gather] =
  ## Splits the index into gathers and classifies each; a stacked SEG-Y file
  ## gives sections (see the module doc). Needs an index built with `keys = true`.
  ix.requireKeys()
  if ix.len == 0:
    return
  if ix.kind == skSegd:
    var first = 0
    for i in 1 .. ix.len:
      if i == ix.len or ix.entries[i].record != ix.entries[first].record:
        result.add ix.classify(first .. i - 1)
        first = i
  else:
    let sorting =
      if ix.kind == skSeg2:
        sortingCode(ix.seg2.traceSort)
      else:
        int(ix.segy.binary.traceSorting)
    if sorting == 4 and ix.kind == skSegy:
      result = ix.stackGathers()
    else:
      var declared = gkUnknown
      var by = byRecord
      case sorting
      of 2, 3, 4, 8, 9:
        (declared, by) = (gkCmp, byEnsemble)
      of 6:
        (declared, by) = (gkReceiver, byEnsemble)
      of 7:
        (declared, by) = (gkOffset, byOffset)
      else:
        discard
      if by != byRecord and ix.len > 1 and ix.constantKey(by):
        by = if sorting == 6: byReceiver else: byRecord
      var first = 0
      for i in 1 .. ix.len:
        if i == ix.len or not sameKey(ix.keys[i], ix.keys[first], by):
          var g = ix.classify(first .. i - 1)
          if declared in {gkCmp, gkOffset}:
            g.kind = declared
          elif declared == gkReceiver and not (g.kind == gkShot and g.receivers > 1):
            g.kind = declared # unless the geometry is plainly a shot
          result.add g
          first = i

type GroupKey = (StationId, StationId, uint8, uint8)

func groupKey(k: TraceKeys): GroupKey {.inline.} =
  (sourceId(k), receiverId(k), k.depthIndex, k.reshootIndex)

proc componentGroups*(ix: TraceIndex, traces: Slice[int]): seq[ComponentGroup] =
  ## Groups the seismic traces of `traces` by (source, receiver station,
  ## depth index, reshoot index), in order of first appearance. Raises
  ## `ValueError` for traces outside the index (an empty range must still
  ## start in `0 .. ix.len`) or an index built without `keys = true`.
  ix.requireKeys()
  checkSpan(traces, ix.len)
  var at: Table[GroupKey, int]
  for i in traces:
    if ix.isSeismic(i):
      template k(): untyped =
        ix.keys[i]

      let key = groupKey(k)
      var g = at.getOrDefault(key, -1)
      if g < 0:
        g = result.len
        at[key] = g
        result.add ComponentGroup(station: k)
      result[g].traces.add i
      result[g].components.add k.component

func isMultiComponent*(g: ComponentGroup): bool =
  ## True when the group holds more than one distinct component.
  for c in g.components:
    if c != g.components[0]:
      return true

proc gathers*(f: SeismicFile): seq[Gather] =
  ## The file's gathers, including sections of stacked SEG-Y files (`f.index.gathers`).
  f.index.gathers

proc componentGroups*(
    f: SeismicFile, traces: Slice[int]
): seq[ComponentGroup] {.inline.} =
  ## `f.index.componentGroups(traces)`.
  f.index.componentGroups(traces)

proc componentGroupIds*(f: SeismicFile, traces: Slice[int]): seq[int] =
  ## The component group of each trace of `traces` (see `componentGroups`),
  ## numbered from 0 in order of first appearance; -1 for a trace in none
  ## (an auxiliary trace).
  # One table from group key to id, no per-group objects: 10 M traces with
  # 10 M groups would otherwise build 10 M groups of seqs and key copies.
  template ix(): untyped =
    f.index

  ix.requireKeys()
  checkSpan(traces, ix.len)
  result = newSeq[int](traces.spanLen)
  var at: Table[GroupKey, int]
  for i in traces:
    var g = -1
    if ix.isSeismic(i):
      let key = groupKey(ix.keys[i])
      g = at.getOrDefault(key, -1)
      if g < 0:
        g = at.len
        at[key] = g
    result[i - traces.a] = g
