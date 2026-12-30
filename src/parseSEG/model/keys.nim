## Per-trace geometry keys: who shot a trace and where it was recorded.
##
## Gather detection and component grouping (`gathers`) work on these keys
## instead of on format-specific headers, so they treat SEG-Y, every SEG-D
## revision and SEG-2 alike. Unknown values are NaN (floats) or 0 (codes).
##
## Where the values come from:
## - SEG-Y: the layout-aware `geometry` (source/group coordinates, energy
##   source point or shotpoint, field record, channel, ensemble, offset; zero
##   coordinate pairs and source points count as unknown); the component is the
##   trace identification code when it names a component (11-17, 27-41).
##   The source point is the energy source point (bytes 17-20), or the
##   scaled shotpoint (197-202) when there is no energy source point or the
##   shotpoint is that point with its fraction (99.5 beside 100). Stations
##   come from the names `sht_line`, `sht_point`, `sht_index`, `rec_line`,
##   `rec_point`, `rec_index` when the file's Layout stanza has them (a
##   SEG-D file converted by this library keeps its stations so; a line and
##   point that are both 0 are no station).
## - SEG-D Rev 1/2: the source from the record's first General Header #N; the
##   receiver from Trace Header Extension #1 (line, point, point index); the
##   component is the sensor type (byte 21), as 2.x has no group field. In
##   every SEG-D revision a line and point that are both 0 are a header left
##   empty: that station stays unknown (NaN, index 0).
## - SEG-D Rev 3: the source from a Source Description block (0x15-0x19,
##   0x1F) in the trace's extensions, else in the record's general header
##   blocks; a source Position attaches only to that selected description,
##   not to a later one. A Position in the trace extensions that does not
##   follow a source description is the receiver's, even when the only
##   source description is in the general header: that shape is a shot
##   gather's receiver position (description in the general header, position
##   after Trace Header Extension #1).
##   The receiver station is THE#1, plus depth and reshoot indices; the
##   component is THE#1 byte 9 (group index), else the sensor type.
## - SEG-2: the trace strings (see `traceKeys(Seg2File, Seg2Trace)`).
##
## Timing and status (`t0Ms`, `intervalUs`, `traceCode`, `status`): SEG-Y
## from the delay, time scalar, interval and trace identification code
## fields (`segyStatus`), the delay and the code where the layout has them
## (a Layout stanza may move them; one that keeps something else in their
## bytes leaves `t0Ms` NaN and the code 0), the interval always at bytes
## 117-118 and Extension 1's, where the reader reads it; SEG-D from the
## trace's channel set (start time, interval, channel type), its own source
## info for a Rev 3 Timestamp with zero set start, and its trace edit code
## (`segdStatus`, with the codes a vendor map adds); SEG-2 from DELAY, SAMPLE_INTERVAL and
## TRACE_TYPE. `inline` and `crossline` are SEG-Y only (the layout's `iline`
## and `xline`).
##
## The trace time (`time`, UTC POSIX seconds):
## - SEG-Y: trace bytes 157-166 (year, day of year, hour, minute, second;
##   Ext1 bytes 141-144 add nanoseconds; elsewhere when a Layout stanza
##   moves them) in the time basis of bytes 167-168,
##   or of binary bytes 3511-3512 (Rev 2 and later) when those are 0.
##   GMT (2) and UTC (4) are taken as they are, GPS (5) is converted to UTC with
##   the leap second table, and an unset basis (0) is read as UTC, as most
##   files leave it unset; local (1) and other (3) times are unknown (NaN).
##   Year 0 is unknown; years 1-99 (Rev 0 files) are 1950-2049.
## - SEG-D Rev 1/2: the record's GH#1 date and time (1 s resolution; years
##   1950-2049).
## - SEG-D Rev 3: sample 0 from the trace's Timestamp block (0x42) plus its
##   signed first timing word and sample skew, else the GH#3 time zero (GPS µs),
##   else GH#1 as for Rev 1/2. Relative Timestamps give no UTC clock.
## - SEG-2: ACQUISITION_DATE/TIME (`Seg2File.acquisitionTime`).
##
## `timeOrigin` says which of those supplied `time`. `toNone` when it is
## unknown, for keys a caller built, and for SEG-2 (that reader is not
## classified). `firstSampleUs` is sample 0 in whole UTC microseconds. It
## rounds a first-sample clock or adds `t0Ms` to a time-zero clock. Time-drift
## blocks are ignored.

import std/[math, tables, hashes, strutils]
import ../segy/[reader as segyreader, fields]
import ../segd/[reader as segdreader]
import ../seg2/headers as seg2headers
import ../private/segykeys
import ./keytypes
export keytypes

func isSourceBlock(t: uint8): bool {.inline.} =
  t in {0x15'u8 .. 0x19'u8, 0x1F'u8}

proc traceKeys*(gr: GeometryReader, t: SegyTrace): TraceKeys =
  ## The keys of a SEG-Y trace, resolved through its file's layout
  ## (`initGeometryReader(file)`, made once per file).
  withRawHeaders(gr.planOrder, t, h):
    result = segyKeys(gr, h)

func finite(x: float64): bool {.inline.} =
  not x.isNaN and x != Inf and x != -Inf

proc positionOf(area: openArray[byte], at: int, x, y, z: var float64): bool =
  # The first usable tuple of the 96-byte Position block at `at`: valid,
  # not of bad quality (3), with finite coordinates 1-2 (coordinate 3 may be
  # +Inf for a 2-D CRS). Coordinates are kept in the CRS's axis order.
  if at + 96 > area.len or area[at + 63] != 0x51 or area[at + 95] != 0x52:
    return false
  let p = decodeBlock[SegdPositionBlock](area.toOpenArray(at, at + 95))
  template use(c1, c2, c3: float64, valid, quality: uint8) =
    if valid == 1 and quality != 3 and finite(c1) and finite(c2):
      x = c1
      y = c2
      z = if finite(c3): c3 else: NaN
      return true

  use(
    p.tuple1Coord1, p.tuple1Coord2, p.tuple1Coord3, p.position1Valid, p.position1Quality
  )
  use(
    p.tuple2Coord1, p.tuple2Coord2, p.tuple2Coord3, p.position2Valid, p.position2Quality
  )
  false

proc positionsFrom(
    area: openArray[byte], k: var TraceKeys, generalArea: bool, srcAt: int
) =
  # A Position block describes the block it follows: after a source
  # description it is that source's, after a measurement block (0x61) it is
  # the measurement's (ignored), otherwise in a trace header it is the
  # trace's (the receiver). A source position attaches only to the
  # description `sourceFrom` selected (`srcAt`, or -1 when this area has
  # none): a later description's position is not this trace's source. When
  # this area selected no station, a position after a source description is
  # still that source's (coordinates with no station, written as 0/0). In
  # the general headers a position that does not follow a different source
  # description is the source's: real files put it before the
  # description. A trace position that does not follow a local source
  # description is the receiver's, even when the only source description is
  # in the general header: that is a shot gather's receiver position.
  var after = 0'u8
  var describedAt = -1
  for at, bt in blocks(area):
    if bt == 0x50:
      var x, y, z: float64
      if after != 0x61 and positionOf(area, at, x, y, z):
        if isSourceBlock(after):
          let selected = describedAt == srcAt and srcAt >= 0
          if (selected or srcAt < 0) and not k.hasSourceXY:
            (k.srcX, k.srcY, k.srcZ) = (x, y, z)
        elif generalArea:
          if not k.hasSourceXY:
            (k.srcX, k.srcY, k.srcZ) = (x, y, z)
        elif not k.hasReceiverXY:
          (k.rcvX, k.rcvY, k.rcvZ) = (x, y, z)
    elif bt notin {0x51'u8, 0x52'u8, 0x56'u8, 0x20'u8, 0x1A'u8, 0x21'u8}:
      # Position parts, relative positions, and a source's Additional Source
      # Info / Aux Channel Reference blocks (§6.5: they sit between the
      # source description and its position) keep the block described.
      after = bt
      describedAt = at

func isStation(line, point: float64): bool {.inline.} =
  # A line and a point that are both 0 are a header left empty, not station
  # 0/0: the keys stay unknown, as a zero source point and zero coordinate
  # pairs do in SEG-Y. (A join would match such a "station" to whatever the
  # survey has at 0/0, and refuse to fill the real one.)
  not (line == 0 and point == 0)

func sourceFrom(area: openArray[byte], k: var TraceKeys): int =
  # Offset of the first Source Description block of a Rev 3 block area that
  # names a station, or -1. A later description is not selected.
  result = -1
  for at, bt in blocks(area):
    if isSourceBlock(bt):
      let s =
        decodeBlock[SegdSourceDescription](area.toOpenArray(at, at + SegdBlockSize - 1))
      if isStation(s.sourceLineNumber, s.sourcePointNumber):
        k.srcLine = s.sourceLineNumber
        k.srcPoint = s.sourcePointNumber
        k.srcIndex = int16(s.sourcePointIndex)
        return at

const TimestampBlockType = 0x42'u8

func traceShotTime*(
    area: openArray[byte], recordZero: int64
): Option[int64] {.raises: [].} =
  ## The shot time stated by a Rev 3 trace's own extensions, in microseconds
  ## in the file's time scale. Requires a Timestamp and usable Additional Source
  ## Info. Zero source time means record zero only in the trace's named source group.
  if findBlock(area, TimestampBlockType) >= 0:
    {.cast(raises: []).}: # `blocks` supplies the complete blocks the decoders require.
      var k: TraceKeys
      let srcAt = sourceFrom(area, k)
      var namedSource = false
      for at, bt in blocks(area):
        if isSourceBlock(bt):
          namedSource = at == srcAt
        elif bt in {0x20'u8, 0x1A'u8}:
          let info = decodeBlock[SegdAdditionalSourceInfo](
            area.toOpenArray(at, at + SegdBlockSize - 1)
          )
          if info.time != 0:
            return some(info.time)
          if namedSource:
            return some(recordZero)

func sinceUs(stamp, reference: int64, correction: float64): float64 =
  # Subtract in the file's time scale. Splitting at a second avoids both
  # overflowing int64 and losing nearby instants to float cancellation.
  float64(stamp div 1_000_000 - reference div 1_000_000) * 1e6 +
    float64(stamp mod 1_000_000 - reference mod 1_000_000) + correction

func stampTiming(
    t: SegdTrace, at: int, intervalUs: float64
): tuple[stamp: int64, correctionUs: float64] =
  # The Timestamp block at `at` of the trace's extensions, and what the first
  # timing word and the sample skew add to it for sample 0.
  let header = decodeBlock[SegdTimestampHeader](
    t.extensions.toOpenArray(at, at + SegdBlockSize - 1)
  )
  # The header decoder uses the unsigned Rev 1/2 layout. Rev 3 uses i16.u8.
  var wordMs = t.header.firstTimingWord
  if wordMs >= 32768.0:
    wordMs -= 65536.0
  (
    header.timeZeroOfData,
    wordMs * 1000.0 + float64(t.header.sampleSkew) * intervalUs / 256.0,
  )

func stampedShot(
    rec: SegdRecord, t: SegdTrace, stamp: int64, correctionUs: float64
): Option[int64] =
  # The shot of a stamped trace whose channel set starts at 0: the one its own
  # header states, else the record's time zero when sample 0 is that instant.
  result = traceShotTime(t.extensions, rec.gh3.timeZero)
  if result.isNone and sinceUs(stamp, rec.gh3.timeZero, correctionUs) == 0.0:
    result = some(rec.gh3.timeZero)

proc noteSegdTime(rec: SegdRecord, t: SegdTrace, k: var TraceKeys) =
  var at = -1
  if rec.isRev3:
    at = findBlock(t.extensions, TimestampBlockType)
  if at >= 0:
    let intervalUs = if k.intervalUs.isNaN: rec.baseScanIntervalUs else: k.intervalUs
    let (stamp, correction) = stampTiming(t, at, intervalUs)
    if k.t0Ms == 0.0:
      let shot = stampedShot(rec, t, stamp, correction)
      k.t0Ms =
        if shot.isSome:
          sinceUs(stamp, shot.get, correction) / 1000.0
        else:
          NaN
    if rec.gh3.relativeTimeMode != 1:
      let whole = int64(round(correction))
      let corrected =
        clamp(stamp, low(int64) - min(whole, 0), high(int64) - max(whole, 0)) + whole
      let utcUs = gpsUsToUtcUs(corrected)
      if utcUs notin [low(int64), high(int64)]:
        k.time = timestampToUnix(corrected) + (correction - float64(whole)) / 1e6
        k.noteRecordedTime(toFirstSample, utcUs)
  elif rec.isRev3 and rec.gh3.timeZero != 0:
    k.time = timestampToUnix(rec.gh3.timeZero)
    k.noteRecordedTime(toRecordTimeZero, gpsUsToUtcUs(rec.gh3.timeZero))
  else:
    k.time = generalHeaderUtc(rec.gh1)
    if not k.time.isNaN:
      k.noteRecordedTime(toHeaderSeconds, int64(k.time) * 1_000_000)

func knownSet(rec: SegdRecord, t: SegdTrace): bool =
  # The trace's channel set is one of the record's descriptors.
  if t.channelSet < 0 or t.scanType < 0 or t.scanType >= rec.scanTypes.len:
    return false
  template s(): untyped =
    rec.scanTypes[t.scanType]

  case s.layout
  of slRev2:
    t.channelSet < s.descriptors.len
  of slRev3:
    t.channelSet < s.descriptorsRev3.len

const StandardDeadEdits = {1'u8, 2'u8}
  ## Trace edit codes that mean zeroed in every file.

func traceStartUs*(rec: SegdRecord, t: SegdTrace): float64 =
  ## The start time, in microseconds after the trace's shot, that a channel set
  ## has to state for this trace: the set's own, or for a stamped Rev 3 trace
  ## whose set starts at 0 the Timestamp minus the shot, by the rule that gives
  ## `t0Ms`. The first timing word and the sample skew are not in it: they stay
  ## in the trace header. NaN when the shot or the channel set is unknown.
  if knownSet(rec, t):
    result = round(rec.startTimeMs(t) * 1000.0)
    if result == 0.0 and rec.isRev3:
      let at = findBlock(t.extensions, TimestampBlockType)
      if at >= 0:
        let (stamp, correction) = stampTiming(t, at, rec.sampleIntervalUs(t))
        let shot = stampedShot(rec, t, stamp, correction)
        result =
          if shot.isSome:
            sinceUs(stamp, shot.get, 0.0)
          else:
            NaN
  else:
    result = NaN

func segdStatus*(rec: SegdRecord, t: SegdTrace): TraceStatus =
  ## Auxiliary for a channel set that is not seismic (Rev 1/2 channel type
  ## 1, Rev 3 0x10 seismic and 0x11 electromagnetic), also when zeroed; else
  ## dead for trace edit codes 1 and 2 (header byte 12: zeroed) and for those a
  ## vendor map adds (`rec.deadTraceEdits`), unknown for an unknown channel
  ## set, else live.
  let known = knownSet(rec, t)
  if known:
    let ct = rec.channelType(t.scanType, t.channelSet)
    if not (if rec.isRev3: ct in [0x10, 0x11] else: ct == 1):
      return tsAuxiliary
  if t.header.traceEdit in StandardDeadEdits or t.header.traceEdit in rec.deadTraceEdits:
    tsDead
  elif known:
    tsLive
  else:
    tsUnknown

type ComponentSource* = enum
  ## The header field that supplied a trace's component code.
  csNone ## The headers gave no known component.
  csSegyTraceCode ## SEG-Y trace identification code.
  csSegdGroupIndex ## SEG-D Rev 3 group index in Trace Header Extension #1.
  csSegdSensorType ## SEG-D sensor type in Trace Header Extension #1.
  csSeg2Receiver ## SEG-2 RECEIVER keyword.

template segdComponent*(
    e: SegdTraceHeaderExt1 | SegdTraceHeaderExt1Rev3, source: static bool
): untyped =
  ## **Internal.** Selects the component code or its origin from THE#1.
  template sensor(): untyped =
    when source:
      (if e.sensorType == 0: csNone else: csSegdSensorType)
    else:
      e.sensorType

  when e is SegdTraceHeaderExt1Rev3:
    if e.groupIndex != 0:
      when source: csSegdGroupIndex else: e.groupIndex
    else:
      sensor()
  else:
    sensor()

proc traceKeys*(rec: SegdRecord, t: SegdTrace): TraceKeys =
  ## The keys of a SEG-D trace in record `rec`. The delay is the channel
  ## set's start when the trace has no Timestamp or that start is not zero.
  ## A stamped Rev 3 trace with a zero set start gets it from its own source
  ## info, or zero if sample 0 equals record zero, else it is unknown (NaN).
  result = initTraceKeys()
  result.record = float64(rec.fileNumber)
  if knownSet(rec, t):
    result.t0Ms = rec.startTimeMs(t)
    result.intervalUs = rec.sampleIntervalUs(t)
  elif t.channelSet < 0:
    result.intervalUs = rec.baseScanIntervalUs # as `sampleIntervalUs` without a set
  result.status = segdStatus(rec, t)
  if t.header.traceNumber != BcdAllF:
    result.channel = float64(t.header.traceNumber)
  if rec.isRev3:
    let srcInTrace = sourceFrom(t.extensions, result)
    noteSegdTime(rec, t, result)
    let srcAt =
      if srcInTrace >= 0:
        srcInTrace
      else:
        sourceFrom(rec.generalBlocks, result)
    if t.ext1Rev3.isSome:
      let e = t.ext1Rev3.get
      if isStation(e.receiverLine, e.receiverPoint):
        result.rcvLine = e.receiverLine
        result.rcvPoint = e.receiverPoint
        result.rcvIndex = int16(e.receiverPointIndex)
      result.depthIndex = e.depthIndex
      result.reshootIndex = e.reshootIndex
      result.channel = float64(traceNumber(t.header, e))
      result.sensorType = e.sensorType
      result.component = segdComponent(e, false)
    positionsFrom(
      t.extensions,
      result,
      generalArea = false,
      srcAt = if srcInTrace >= 0: srcInTrace else: -1,
    )
    positionsFrom(
      rec.generalBlocks,
      result,
      generalArea = true,
      srcAt = if srcInTrace >= 0: -1 else: srcAt,
    )
    result.deriveGeometry()
  else:
    noteSegdTime(rec, t, result)
    if rec.sourceHeaders.len > 0:
      let s = rec.sourceHeaders[0]
      if isStation(s.sourceLineNumber, s.sourcePointNumber):
        result.srcLine = s.sourceLineNumber
        result.srcPoint = s.sourcePointNumber
        result.srcIndex = int16(s.sourcePointIndex)
    if t.ext1.isSome:
      let e = t.ext1.get
      if isStation(e.receiverLine, e.receiverPoint):
        result.rcvLine = e.receiverLine
        result.rcvPoint = e.receiverPoint
        result.rcvIndex = int16(e.receiverPointIndex)
      result.sensorType = e.sensorType
      result.component = segdComponent(e, false)

proc traceKeys*(f: Seg2File, t: Seg2Trace): TraceKeys =
  ## The keys of a SEG-2 trace, from its keyword strings (`seg2.md` §7.2):
  ## - `record`: SHOT_SEQUENCE_NUMBER (the trace's, else the file's);
  ## - `ensemble`: CDP_NUMBER; `channel`: CHANNEL_NUMBER;
  ## - `srcPoint` / `rcvPoint`: `SOURCE_` / RECEIVER_STATION_NUMBER;
  ## - `srcLine` = `rcvLine`: LINE_ID when it is a number;
  ## - source and receiver x, y, z: `SOURCE_` / RECEIVER_LOCATION, in the
  ##   file's UNITS (a one-value location is x along the line, y = 0, so
  ##   offsets still follow); z plus DATUM when DATUM is given;
  ## - `component`: RECEIVER's type as a SEG-Y trace identification code:
  ##   VERTICAL_GEOPHONE 12 (vertical), SH_HORIZONTAL_GEOPHONE 13
  ##   (crossline), SV_HORIZONTAL_GEOPHONE 14 (inline), else 0;
  ## - `time`: the file's ACQUISITION_DATE/TIME (`acquisitionTime`);
  ## - `t0Ms`: DELAY × 1000 (0 without one); `intervalUs`: SAMPLE_INTERVAL;
  ## - `status`: from TRACE_TYPE (`tsUnknown` without one);
  ## - `offset` and the midpoint: derived from the locations.
  result = initTraceKeys()
  let delay = t.delay
  result.t0Ms =
    if delay.isSome:
      delay.get * 1000
    else:
      0.0
  let si = t.sampleInterval
  if si.isSome:
    result.intervalUs = si.get * 1e6
  let tt = t.traceType
  if tt.isSome:
    result.status =
      case tt.get
      of ttSeismicData, ttRadarData: tsLive
      of ttDead: tsDead
      of ttTestData, ttUphole: tsAuxiliary
  let at = f.acquisitionTime
  if at.isSome:
    result.time = at.get
  template num(key: string): Option[float64] =
    (
      let v = t.number(key)
      if v.isSome: v
      else:
        f.number(key)
    )

  let shot = num("SHOT_SEQUENCE_NUMBER")
  if shot.isSome:
    result.record = shot.get
  let cdp = t.number("CDP_NUMBER")
  if cdp.isSome:
    result.ensemble = cdp.get
  let ch = t.number("CHANNEL_NUMBER")
  if ch.isSome:
    result.channel = ch.get
  let sp = t.number("SOURCE_STATION_NUMBER")
  if sp.isSome:
    result.srcPoint = sp.get
  let rp = t.number("RECEIVER_STATION_NUMBER")
  if rp.isSome:
    result.rcvPoint = rp.get
  let line = t.value("LINE_ID")
  if line.isSome:
    try:
      let x = parseFloat(line.get.strip)
      (result.srcLine, result.rcvLine) = (x, x)
    except ValueError:
      discard # a line name, not a number
  let datum = num("DATUM")
  let dz = if datum.isSome: datum.get else: 0.0
  let src = t.sourceLocation
  if src.isSome:
    (result.srcX, result.srcY, result.srcZ) = (src.get.x, src.get.y, src.get.z + dz)
  let rcv = t.receiverLocation
  if rcv.isSome:
    (result.rcvX, result.rcvY, result.rcvZ) = (rcv.get.x, rcv.get.y, rcv.get.z + dz)
  let r = t.value("RECEIVER")
  if r.isSome:
    let w = r.get.splitWhitespace
    if w.len > 0:
      result.component =
        case w[0].toUpperAscii
        of "VERTICAL_GEOPHONE": 12
        of "SH_HORIZONTAL_GEOPHONE": 13
        of "SV_HORIZONTAL_GEOPHONE": 14
        else: 0
  result.deriveGeometry()

proc traceKeys*(f: SegyFile, t: SegyTrace): TraceKeys =
  ## The keys of a SEG-Y trace (resolves the layout on every call).
  initGeometryReader(f).traceKeys(t)

# ------------------------------------------------------ external geometry --
# Survey files (SPS, SEG P1; Phase 10) or a host's own database give the
# coordinates that SEG-D 2.x headers lack. They are joined to traces on the
# station keys: (line, point, index).

type
  StationKey* = object
    ## A survey station: line, point and point index (see `stationKey`).
    line*, point*: float64 ## Line and point numbers, rounded to 1/100 by `stationKey`.
    index*: int16 ## 0 in a table entry matches any index.

  Coordinates* = object ## A station's position, in the survey's grid units.
    x*, y*, z*: float64 ## z may be NaN.
    codeId: uint32
      # A `SurveyGeometry`'s point code of a receiver row (survey/join),
      # kept with the row so a station with one code costs no other entry.
      # 0: none (a row written here or by hand).

  GeometryTable* = object ## Source and receiver coordinates by station.
    sources*, receivers*: Table[StationKey, Coordinates] ## Positions by `stationKey`.

func hash*(k: StationKey): Hash =
  ## Consistent with `==` (0.0 and -0.0 hash alike).
  var h: Hash = 0
  h = h !& hash(if k.line == 0: 0.0 else: k.line)
  h = h !& hash(if k.point == 0: 0.0 else: k.point)
  h = h !& hash(k.index)
  !$h

func `==`*(a, b: StationKey): bool =
  ## Same line, point and index.
  a.line == b.line and a.point == b.point and a.index == b.index

func stationKey*(line, point: float64, index: int16): StationKey =
  ## The table key of a station. Line and point are rounded to 1/100, the
  ## resolution of survey files (SPS F10.2), so values decoded from binary
  ## fractions (SEG-D) match the same station.
  StationKey(
    line: round(line * 100) / 100, point: round(point * 100) / 100, index: index
  )

proc addSource*(
    g: var GeometryTable, line, point: float64, index: int16, x, y: float64, z = NaN
) =
  ## Adds or replaces a source station; `index` 0 matches any point index.
  g.sources[stationKey(line, point, index)] = Coordinates(x: x, y: y, z: z)

proc addReceiver*(
    g: var GeometryTable, line, point: float64, index: int16, x, y: float64, z = NaN
) =
  ## Adds or replaces a receiver station; `index` 0 matches any point index.
  g.receivers[stationKey(line, point, index)] = Coordinates(x: x, y: y, z: z)

proc lookup(
    t: Table[StationKey, Coordinates],
    line, point: float64,
    index: int16,
    c: var Coordinates,
): bool {.raises: [].} =
  ## Tries the exact station, then an entry for any index (0). A trace with
  ## no index (0) also matches index 1: survey files number the original
  ## position 1 and never write 0.
  if line.isNaN or point.isNaN:
    return false
  let keys = [
    stationKey(line, point, index),
    stationKey(line, point, 0),
    stationKey(line, point, 1),
  ]
  for i in 0 .. (if index == 0: 2 else: 1):
    t.withValue(keys[i], held):
      c = held
      return true

proc applyGeometry*(
    k: var TraceKeys, g: GeometryTable, overwrite = false
): bool {.gcsafe, raises: [].} =
  ## Fills the trace's source and receiver coordinates from `g` (only where
  ## unknown, unless `overwrite`), then its offset and midpoint. True if a
  ## value changed: a trace that already holds the table's values is not
  ## changed, with or without `overwrite`.
  ## Line and point are matched rounded to 1/100, and a trace without a point
  ## index (0) also matches index 1.
  ## A table z of NaN keeps a known elevation. With `overwrite`, the offset
  ## and midpoint are recomputed from the new coordinates; otherwise only
  ## unknown ones are filled (a signed SEG-Y header offset stays).
  ## Workers may share `g` read-only.
  func values(k: TraceKeys): array[9, float64] {.inline.} =
    [k.srcX, k.srcY, k.srcZ, k.rcvX, k.rcvY, k.rcvZ, k.offset, k.cmpX, k.cmpY]
  let before = values(k)
  var c: Coordinates
  var found = false
  if (overwrite or not k.hasSourceXY) and
      g.sources.lookup(k.srcLine, k.srcPoint, k.srcIndex, c):
    (k.srcX, k.srcY) = (c.x, c.y)
    if not c.z.isNaN:
      k.srcZ = c.z
    found = true
  if (overwrite or not k.hasReceiverXY) and
      g.receivers.lookup(k.rcvLine, k.rcvPoint, k.rcvIndex, c):
    (k.rcvX, k.rcvY) = (c.x, c.y)
    if not c.z.isNaN:
      k.rcvZ = c.z
    found = true
  result = false
  if found:
    k.deriveGeometry(overwrite)
    let after = values(k)
    for i in 0 ..< before.len:
      if not (before[i] == after[i] or (before[i].isNaN and after[i].isNaN)):
        return true
