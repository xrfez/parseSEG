## The per-trace geometry keys (`TraceKeys`) and their helpers, apart from
## the code that reads them from each standard (`model/keys`, which
## re-exports this module), so the library's SEG-Y key reader
## (`private/segykeys`) can build them.

import std/[math, options]

type
  TraceStatus* = enum
    ## What a trace holds (`TraceKeys.status`).
    tsUnknown ## The headers do not say (SEG-Y trace code 0, -1 or an optional code).
    tsLive ## Seismic data.
    tsDead
      ## Dead or intentionally zeroed (SEG-Y codes 2 and 3, SEG-D trace edit 1 and 2
      ## and the codes of a vendor map's `(deadTraceEdit)`, SEG-2 `TRACE_TYPE DEAD`).
    tsAuxiliary
      ## Not seismic data: SEG-Y time break, uphole, sweep, timing, water break,
      ## gun signature, vibrator and velocity/depth pair codes; SEG-D channel types
      ## other than seismic (and EM); SEG-2 `TEST_DATA` and `UPHOLE`.

  TraceCodeRev* = enum
    ## The SEG-Y revision a `TraceKeys.traceCode` is numbered in.
    tcrCaller ## The caller's code, in the numbering of the file it is written to.
    tcrRev0 ## Read from a Rev 0 file (codes 1-8 defined).
    tcrRev1 ## Read from a Rev 1 file (codes 1-22 defined).
    tcrRev2 ## Read from a Rev 2 file (codes 1-41 defined).

  SensorClass* = enum
    ## Which SPS receiver point-code letter a trace matches (`sensorClass`).
    scUnknown = "unknown" ## Sensor not identified: matches no letter.
    scHydrophone = "hydrophone" ## Pressure / hydrophone: `H*`.
    scGeophone = "geophone" ## Geophone or particle motion: `G*`.
    scOther = "other" ## Another identified receiver: `R*`.

  TimeOrigin* = enum
    ## Where `TraceKeys.time` came from. `toNone` for keys a caller built
    ## (`initTraceKeys`) and when the headers did not give a time.
    toNone ## Unknown, or not recorded.
    toFirstSample ## SEG-D Rev 3 Timestamp (0x42) plus first timing word and skew.
    toRecordTimeZero ## SEG-D Rev 3 GH#3 time zero (microseconds).
    toHeaderSeconds
      ## Header clock of whole seconds (SEG-D GH#1, SEG-Y without a fraction).
    toHeaderSubsec ## Header clock with a sub-second part (SEG-Y nanoseconds).

  TraceKeys* = object
    ## Geometry of one trace (NaN / 0 where unknown), 184 bytes. SEG-Y values
    ## come through the file's layout. A SEG-D Rev 3 source Position attaches
    ## only to the Source Description that was chosen as the trace's source,
    ## not to a later one; a Position in the trace extensions that follows no
    ## source description is the receiver's, even when the only source
    ## description is in the general header.
    record*: float64 ## SEG-Y field record number; SEG-D file number.
    ensemble*: float64 ## SEG-Y ensemble (CDP) number; NaN for SEG-D.
    offset*: float64 ## SEG-Y source-receiver offset; NaN for SEG-D.
    srcLine*, srcPoint*: float64
      ## The source station. SEG-Y has a point only (the energy source point,
      ## or the scaled shotpoint when that is the same point with its
      ## fraction), unless the file's Layout stanza names `sht_line`,
      ## `sht_point`, `sht_index` (as a SEG-D file converted by this library
      ## does).
    srcX*, srcY*: float64
      ## Source position, scaled, in the file's (or survey's) coordinate units.
    rcvLine*, rcvPoint*: float64
      ## The receiver station; SEG-Y: only from a Layout stanza's `rec_line`,
      ## `rec_point`, `rec_index`.
    rcvX*, rcvY*: float64 ## Receiver position, as `srcX`, `srcY`.
    srcZ*, rcvZ*: float64
      ## Source and receiver elevation (SEG-Y scaled; SEG-D coordinate 3).
    cmpX*, cmpY*: float64
      ## Midpoint: SEG-Y CDP X/Y, else halfway between source and receiver.
    srcIndex*: int16 ## SEG-D source point index.
    rcvIndex*: int16 ## SEG-D receiver point index.
    depthIndex*, reshootIndex*: uint8 ## SEG-D Rev 3 THE#1 bytes 10 and 8.
    sensorType*: uint8 ## SEG-D THE#1 byte 21.
    component*: uint8 ## Distinguishes the components of one station (see module doc).
    traceCode*: int16
      ## SEG-Y trace identification code (the layout's `trctype`: bytes 29-30
      ## unless a Layout stanza moves it) as stored; 0 when unknown and for
      ## SEG-D and SEG-2.
    status*: TraceStatus ## Live, dead or auxiliary (see `TraceStatus`).
    traceCodeRev*: TraceCodeRev
      ## The revision `traceCode` is numbered in: the SEG-Y reader sets it to
      ## the file's, so the writer can tell a code the source revision left
      ## undefined (status unknown) from one the output revision defines
      ## differently, and does not carry it over. `tcrCaller` (the default,
      ## also for SEG-D and SEG-2) is a code the caller chose for the output.
    timePack: uint32
      # Origin (3 bits), microseconds within 32 seconds (25 bits) and
      # the float's rounding error (4 bits). Fits the padding before channel.
    channel*: float64
      ## Channel (trace) number in the field record: SEG-Y the layout's `chan`
      ## (bytes 13-16; NaN when 0, and when a Layout stanza keeps something
      ## else there), SEG-D the demux trace number (Rev 3: extended when
      ## `FFFF`). Survey relation records (SPS X) map (record, channel) to
      ## stations.
    time*: float64
      ## When the trace was recorded, in UTC POSIX seconds (fractional); NaN if
      ## unknown. SEG-Y: the layout's date and time fields (trace bytes
      ## 157-168) in their time basis; SEG-D: GH#1, for Rev 3 the trace's
      ## corrected Timestamp or the GH#3 time zero (see the module documentation).
      ## `timeOrigin` distinguishes sample 0 from time zero. A relative Timestamp
      ## leaves the UTC clock unknown.
      ## Changing `time` by a microsecond or more replaces the recorded
      ## fraction for `firstSampleUs` and writing. The origin stays the same.
    t0Ms*: float64
      ## Time of sample 0 in ms (in ms also for SEG-Y depth data, whose "time"
      ## fields hold depths). SEG-Y: the delay recording time (the layout's
      ## `delay`: bytes 109-110) times the time scalar (bytes 215-216, Rev 1
      ## and later; 0 means 1). SEG-D uses the channel set's start time. With
      ## a Rev 3 Timestamp and zero set start, it uses sample 0 minus the
      ## trace's own source time (a zero source time means record zero when
      ## it follows the trace's named source description), or zero if sample 0
      ## equals record zero. The same rules apply to relative Timestamps.
      ## SEG-2 uses DELAY × 1000. NaN when the headers cannot give a delay.
    intervalUs*: float64
      ## The trace's sample interval in µs (Hz or m/ft for SEG-Y non-time
      ## data), exactly as `sampleIntervalUs(f, trace)` resolves it; NaN when
      ## the headers cannot give it. SEG-Y traces with no interval of their
      ## own use the binary header's interval.
    inline*, crossline*: float64
      ## SEG-Y: the layout's `iline` and `xline` (Rev 1 and later: bytes 189 and
      ## 193, unless a Layout stanza or vendor map moves them); 0 counts as
      ## unset. NaN when unset, and for SEG-D and SEG-2.

func initTraceKeys*(): TraceKeys =
  ## All values unknown.
  TraceKeys(
    record: NaN,
    ensemble: NaN,
    offset: NaN,
    srcLine: NaN,
    srcPoint: NaN,
    srcX: NaN,
    srcY: NaN,
    rcvLine: NaN,
    rcvPoint: NaN,
    rcvX: NaN,
    rcvY: NaN,
    srcZ: NaN,
    rcvZ: NaN,
    cmpX: NaN,
    cmpY: NaN,
    channel: NaN,
    time: NaN,
    t0Ms: NaN,
    intervalUs: NaN,
    inline: NaN,
    crossline: NaN,
  )

func segyStatus*(code: int16, major: int): TraceStatus =
  ## The status a SEG-Y trace identification code gives (`TraceStatus`).
  ## This is the rule used by `TraceKeys.status`. Rev 0 admits codes 1-8,
  ## Rev 1 admits 1-22, and Rev 2 admits 1-41 after clearing the interpolation
  ## bit (16384) on nonnegative codes. Within those ranges, 2 and 3 are
  ## `tsDead`, 1, 11-17, 25 and 27-41 are `tsLive`, and the other codes are
  ## `tsAuxiliary`. Codes outside the revision's range are `tsUnknown`.
  let base =
    if code >= 0 and major >= 2:
      int(code) and 0x3FFF
    else:
      int(code)
  let last =
    if major == 0:
      8
    elif major == 1:
      22
    else:
      41
  if base < 1 or base > last:
    return tsUnknown
  case base
  of 1, 11 .. 17, 25, 27 .. 41:
    # seismic, sensors, depth-domain seismic, EM, rotational
    tsLive
  of 2, 3:
    tsDead
  else:
    tsAuxiliary # time break ... water break, gun signatures, vibrator, pairs, gravity

const
  OriginBits = 3
  OriginMask = 0x7'u32
  WindowSeconds = 32
  WindowUs = WindowSeconds * 1_000_000
  ErrorShift = OriginBits + 25
  ErrorBias = 8

static:
  doAssert sizeof(TraceKeys) == 184

func timeOrigin*(k: TraceKeys): TimeOrigin {.inline.} =
  ## Where `time` came from. `toNone` for keys a caller built and when the
  ## headers did not give a time.
  TimeOrigin(k.timePack and OriginMask)

func clockStep(time: float64): float64 {.inline.} =
  # The float can round to a different microsecond than the header. Measure
  # that error in quarter microseconds, widening the step with the float's
  # own spacing at distant dates. Even three half-ULPs in the GPS conversion
  # take at most six steps. Subtract the whole seconds before the fraction.
  0.25e-6 + abs(time) / float64(1'i64 shl 54)

proc noteRecordedTime*(k: var TraceKeys, origin: TimeOrigin, utcUs: int64) =
  ## Records where `time` came from and the exact microsecond of the
  ## recorded instant `utcUs` (UTC microseconds since 1970). Set `time`
  ## first. A caller who only sets `time` leaves the origin `toNone`.
  let sub = floorMod(utcUs, WindowUs.int64)
  let base = float64(floorDiv(utcUs, WindowUs.int64)) * WindowSeconds
  let offset = (k.time - base) - float64(sub) * 1e-6
  let error = round(offset / clockStep(k.time))
  k.timePack =
    uint32(origin.ord) or (uint32(sub) shl OriginBits) or
    (uint32(int(error + ErrorBias) and 15) shl ErrorShift)

func recordedUs(k: TraceKeys): Option[int64] {.inline.} =
  if k.timeOrigin == toNone or k.time.isNaN:
    return none(int64)
  let sub = int64((k.timePack and ((1'u32 shl ErrorShift) - 1)) shr OriginBits)
  let fraction = float64(sub) * 1e-6
  # Recover the nearest window even if the float crossed its boundary.
  let base = round((k.time - fraction) / WindowSeconds) * WindowSeconds
  let error = int(k.timePack shr ErrorShift) - ErrorBias
  let step = clockStep(k.time)
  let offset = (k.time - base) - fraction
  # Allow half a step of quantization plus rounding at the halfway point.
  if abs(offset - float64(error) * step) <= 0.51 * step:
    result = some(int64(base) * 1_000_000 + sub)
  else:
    result = some(int64(round(k.time * 1e6)))

func delayUs(k: TraceKeys): Option[int64] {.inline.} =
  if k.t0Ms.isNaN:
    return none(int64)
  some(int64(round(k.t0Ms * 1000.0)))

func firstSampleUs*(k: TraceKeys): Option[int64] {.inline.} =
  ## UTC microseconds since 1970 of sample 0, exact where the file is exact.
  ## An edit of at least one microsecond to `time` uses the new value
  ## rounded once to microseconds (within 1 µs). Assigning the same value keeps the
  ## file's exact instant.
  ## A first-sample timestamp (`toFirstSample`) is that instant; a time-zero
  ## source (`toRecordTimeZero`, `toHeaderSeconds`, `toHeaderSubsec`) adds
  ## `t0Ms`, rounded to the nearest microsecond. None when the time is
  ## unknown, the origin was not recorded (`toNone`, the default for keys a
  ## caller built), or a time-zero source has no `t0Ms`.
  ##
  ## A SEG-D Rev 3 Timestamp includes the first timing word and sample skew.
  ## Relative Timestamps have no UTC clock. Time-drift blocks are ignored.
  let rec = k.recordedUs
  if rec.isNone:
    return none(int64)
  if k.timeOrigin == toFirstSample:
    return rec
  let extra = k.delayUs
  if extra.isNone:
    return none(int64)
  some(rec.get + extra.get)

func sampleTimeUs*(k: TraceKeys, n: int64): Option[int64] =
  ## UTC microseconds of sample `n` (0 is sample 0): `firstSampleUs` plus
  ## `n` sample intervals, rounded to the nearest microsecond. None when the
  ## first-sample UTC time or the interval is unknown.
  let t0 = k.firstSampleUs
  if t0.isNone or k.intervalUs.isNaN:
    return none(int64)
  some(t0.get + int64(round(float64(n) * k.intervalUs)))

func sampleAtUs*(k: TraceKeys, us: int64): float64 =
  ## Fractional sample index of UTC microseconds `us` (0 is sample 0). NaN
  ## when the first-sample time is unknown or the interval is unknown or 0.
  ## The inverse of `sampleTimeUs` when `n` times the interval is a whole
  ## number of microseconds.
  let t0 = k.firstSampleUs
  if t0.isNone or k.intervalUs.isNaN or k.intervalUs == 0.0:
    return NaN
  float64(us - t0.get) / k.intervalUs

func isSeismic*(k: TraceKeys): bool {.inline.} =
  ## The trace is not auxiliary (live, dead or of unknown status).
  k.status != tsAuxiliary

func hasSourceXY*(k: TraceKeys): bool {.inline.} =
  ## Both source coordinates are known.
  not (k.srcX.isNaN or k.srcY.isNaN)

func hasReceiverXY*(k: TraceKeys): bool {.inline.} =
  ## Both receiver coordinates are known.
  not (k.rcvX.isNaN or k.rcvY.isNaN)

func classOfSegd(t: uint8): SensorClass {.inline.} =
  case t
  of 1: scHydrophone
  of 2 .. 9: scGeophone
  of 21, 22: scOther
  else: scUnknown

func classOfSegy(code: int, rev: TraceCodeRev): SensorClass {.inline.} =
  # Rev 2 bit 14 is the interpolated flag, not part of the identification.
  # Rev 0, Rev 1 and a caller-supplied code are used as stored.
  let base =
    if rev == tcrRev2 and code >= 0:
      code and 0x3FFF
    else:
      code
  case base
  of 11: scHydrophone
  of 12 .. 17, 39 .. 41: scGeophone
  of 27 .. 38: scOther
  else: scUnknown

func sensorClass*(k: TraceKeys): SensorClass =
  ## The sensor class of a trace, for matching an SPS receiver point code
  ## (`H*` hydrophone, `G*` geophone or other particle-motion sensor, `R*`
  ## any other identified receiver). Unknown matches no letter.
  ##
  ## SEG-D `sensorType` (THE#1 byte 21), when it is not 0, decides and
  ## `component` is not consulted (Rev 3 stores a group index there):
  ## 1 hydrophone; 2-5 geophone and 6-9 accelerometer (particle motion);
  ## 21 (0x15) electric dipole and 22 (0x16) magnetic coil (other). Any
  ## other non-zero value is unknown.
  ##
  ## Otherwise the SEG-Y trace identification code (`traceCode`; Rev 2
  ## clears bit 14, the interpolated flag, when the code is non-negative;
  ## Rev 0, Rev 1 and a caller-supplied code are used as stored), or
  ## `component` when `traceCode` is 0 and `component` holds a component
  ## code (SEG-2 writes 12, 13 or 14): 11 pressure sensor (hydrophone);
  ## 12-17 vertical, cross-line, in-line and rotated particle motion, and
  ## 39-41 rotational pitch, roll and yaw (geophone); 27-38 electric and
  ## magnetic field components (other). Anything else, including 0, -1 and
  ## 1 (seismic, sensor not named), is unknown.
  if k.sensorType != 0:
    return classOfSegd(k.sensorType)
  if k.traceCode != 0:
    return classOfSegy(int(k.traceCode), k.traceCodeRev)
  classOfSegy(int(k.component), tcrCaller)

func deriveGeometry*(k: var TraceKeys, overwrite = false) =
  ## Fills `offset` (the source-receiver distance) and the midpoint from the
  ## coordinates when both ends are known. An existing non-zero offset (e.g.
  ## SEG-Y's signed header offset) and midpoint are kept unless `overwrite`;
  ## a zero offset counts as unset (SEG-Y headers hold 0 when not filled).
  if k.hasSourceXY and k.hasReceiverXY:
    if overwrite or k.offset.isNaN or k.offset == 0:
      k.offset = hypot(k.rcvX - k.srcX, k.rcvY - k.srcY)
    if overwrite or k.cmpX.isNaN or k.cmpY.isNaN:
      k.cmpX = (k.srcX + k.rcvX) / 2
      k.cmpY = (k.srcY + k.rcvY) / 2
