## What the parts of the "like" writer share: `model/writefile` (opening, SEG-Y,
## SEG-2, the public calls) and `model/writesegd` (SEG-D). The option and
## override types, which `model/writefile` re-exports by name, the state of an
## open writer (`WriterState`) and the helpers both sides call.

import std/[options, os, sets, strutils]
import ../common/[diagnostics, endians, seismickind]
import ../io/[records, memsink]
import ../segy/[reader as segyreader, writer as segywriter, textheader]
import ../segd/[reader as segdreader, writer as segdwriter]
import ../seg2/[reader as seg2reader, writer as seg2writer]
import ../vendor/apply as vendorapply
import ../convert
import ../model/[traceindex, fieldvalues, keytypes]
from ../model/summary import CoordinateUnits
from ../survey/writeback import KeysPlan
import ./[fieldaccess, readcache, segyrev]

type
  HeaderOverride* = object
    ## A header field to change in a trace written from a template trace
    ## (`writeTrace`'s `overrides`).
    name*: string
      ## `trace.<field>` or `ext1.<field>`, with the field names of the
      ## header types (as `HeaderEditor.setTraceField`); SEG-2:
      ## `trace.<KEYWORD>`, a trace string. SEG-D: `vendor.<field>`, a field
      ## of a vendor header map in the trace's extension blocks (see
      ## `useVendorMaps`); an integer value (`fvInt`) is passed exactly.
      ## The binary file header of a SEG-Y output (`SegyOutputOptions.binaryOverrides`,
      ## `binaryOverrides` of the like SEG-Y writers): `binary.<field>`.
    value*: FieldValue ## The value as stored (SEG-Y: before its scalar).

  SubsetPatch* = object
    ## What a subset record (`startSubset`) changes of its source record's
    ## identity; the defaults keep the source's.
    fileNumber*: int64 = -1
      ## The file number, 0..16777215 (-1 keeps it). It goes into General
      ## Header #1 (BCD up to 9999, else `FFFF` and the extended number),
      ## General Header #2 and the source headers' extended numbers, each
      ## trace header, and, in Rev 3, the file number of the Source
      ## Description blocks.
    time*: float64 = NaN
      ## The record's time, UTC POSIX seconds, 1950 to 2049 (NaN keeps it).
      ## General Header #1 holds whole seconds (the fraction is dropped there).
      ## Rev 3 General Header #3 holds the time zero to the microsecond. Each
      ## kept trace's Timestamp becomes `time` plus its channel set's start.
      ## For a Rev 3 set starting at zero, `writeTrace` raises `ValueError`
      ## if the input trace states its shot time before geometry write-back.
      ## The error names the trace. No bytes of the record are written.
      ##
      ## The first timing word and other block times stay as stored. Override
      ## a nonzero first timing word if sample zero should match the Timestamp.
    headers*: seq[HeaderOverride]
      ## Record header fields by name, applied before `fileNumber` and `time`:
      ## `gh1.<field>` (not the file number or the time fields `year`, `julianDay`,
      ## `hour`, `minute`, `second`: use `fileNumber` and `time`) and, in Rev 2,
      ## `gh3.<field>`, `gh4.<field>`, ... (the source headers), with the field
      ## names `recordField` uses. Fields that size the file are refused.

  SegyOutputOptions* = object
    ## A SEG-Y file not modelled on an input (`openSeismicWriter(path,
    ## opts)`). The defaults give Rev 2.1, big-endian, IEEE float32 samples
    ## and an EBCDIC textual header.
    revision*: SegyRevision = SegyRevision(major: 2, minor: 1)
    byteOrder*: ByteOrder = boBig ## Little-endian and pair-swapped need Rev 2.
    format*: SegyTargetFormat = st5 ## The sample format; `stKeep` means 5 (IEEE float32).
    textEncoding*: TextEncoding = teEbcdic
    text*: seq[string]
      ## Textual header lines, cards 1-38 (longer ones are cut to the card,
      ## characters outside ASCII 32-126 become spaces). Empty: one card
      ## naming the writer. Cards 39 and 40 are the revision and
      ## `END TEXTUAL HEADER`. Ignored when `fullText` is set.
    fullText*: seq[string]
      ## The whole textual header: up to 40 lines of up to 80 characters,
      ## written exactly as given and padded with spaces. No card prefix is
      ## added. Non-empty replaces `text`. Empty means unset.
    fixCards*: bool = true
      ## With a non-empty `fullText`, true (the default) sets cards 39 and 40
      ## to the standard revision and end-marker strings for `revision`.
      ## False writes `fullText` untouched. Ignored when `fullText` is empty.
    traceSorting*: int16 = 0 ## Binary 3229-3230: 1 as recorded, 2 CDP ensembles, 4 stack, ...
    measurementSystem*: int16 = 0 ## Binary 3255-3256: 1 metres, 2 feet, 0 unknown.
    binaryOverrides*: seq[HeaderOverride]
      ## Further binary file header fields by name, `binary.<field>` (see
      ## `HeaderOverride`; e.g. `binary.jobId`, `binary.sweepLength`), applied after
      ## `traceSorting` and `measurementSystem` (which they replace) and written
      ## exactly. Refused (`ValueError`, before any file is created): fields that size
      ## the file or that the writer sets from the data or the revision, an unknown
      ## field, a value outside the field's range and a field the revision lacks.

  SegdChannelType* = enum
    ## A Rev 3 channel type (channel set descriptor byte 4). The codes are
    ## those `channelType` reads (`docs/spec/segd_rev3_0_b.md` §4.12); none
    ## are invented. Seismic (0x10) and electromagnetic (0x11) read back as
    ## live or dead; every other code reads back as auxiliary. `TraceKeys`
    ## has no channel-type field, so `writeTrace` takes one (`sctSeismic`
    ## when omitted).
    sctUnused = 0x00
    sctSeismic = 0x10
    sctEm = 0x11
    sctTimeBreak = 0x20
    sctClockTimeBreak = 0x21
    sctFieldTimeBreak = 0x22
    sctUpHole = 0x30
    sctWaterBreak = 0x40
    sctTimeCounter = 0x50
    sctExternalData = 0x60
    sctAcousticRange = 0x61
    sctAcousticRefMeasured = 0x62
    sctAcousticRefNominal = 0x63
    sctOther = 0x70
    sctSignatureUnfiltered = 0x80
    sctSignatureFiltered = 0x90
    sctSourceSigUnfiltered = 0x91
    sctSourceSigFiltered = 0x92
    sctSourceSigEstimated = 0x93
    sctSourceSigMeasured = 0x94
    sctSourceBasePlate = 0x95
    sctSourceRefSweep = 0x96
    sctSourceOther = 0x97
    sctSourceRefPilot = 0x98
    sctSourceMass = 0x99
    sctSourceExcitation = 0x9A
    sctSourceValve = 0x9B
    sctSourceOverload = 0x9C
    sctAuxDataTrailer = 0xA0
    sctTrueRefSweep = 0xB0
    sctRadioRefSweep = 0xB1
    sctRadioSimilarity = 0xB2
    sctWirelineRefSweep = 0xB3
    sctDepth = 0xC0
    sctWind = 0xC1
    sctCurrent = 0xC2
    sctVoltage = 0xC3
    sctVelocity = 0xC4
    sctAcceleration = 0xC5
    sctPressure = 0xC6
    sctTension = 0xC7
    sctTilt = 0xC8
    sctAngle = 0xC9
    sctCalibration = 0xF0

  SegdOutputOptions* = object
    ## A SEG-D Rev 3 file not modelled on an input
    ## (`openSeismicWriter(path, opts)`), for traces built from `TraceKeys`.
    revision*: SegdRevision = SegdRevision(major: 3, minor: 0)
      ## 3.0 or 3.1. The little-endian formats (9036, 9038, 9058, 9080) need 3.1.
    format*: SegdSampleFormat = sd8058
      ## Sample format of every trace. `sd8058` is IEEE float32, bit-exact
      ## for float32 samples. Also 8036, 8038, 8048, 8080 (IEEE float64), the
      ## Rev 3.1 little-endian twins, and the quantizing formats 8015, 8022,
      ## 8024, 8042 and 8044.
    sampleIntervalUs*: float64
      ## Sample interval in µs, a whole number, written into every channel set.
    numSamples*: int
      ## Samples of every trace. A channel set has this one count.
    units*: CoordinateUnits = cuMeters
      ## Metres or feet. With an empty `crsText`, written as a P1/11 axis
      ## record, which `summary.coordinateUnits` reads. Coordinates are not
      ## rescaled.
    crsText*: string
      ## CRS text written in 0x55 blocks, as the reader concatenates them (a
      ## Location Data stanza or P1/11 records). Empty: a P1/11 fragment
      ## naming `units`, or none when `units` is unknown.
    time*: float64 = NaN
      ## Fallback recording time, UTC POSIX seconds, for a record whose first
      ## trace has no `keys.time`. NaN (the default) means not set. The writer
      ## never invents a time.
    receiverGather*: bool = false
      ## When true, each record is one receiver and each trace carries its own
      ## source (a receiver gather). When false (the default), each record is
      ## one source. Not inferred from the traces. The file keeps
      ## write order; sort by source line then source point before writing.

  TraceOrientation* = object
    ## Attitude of one trace, written as a SEG-D Rev 3 Orientation header
    ## (0x60, `SegdOrientation`). Rotations are radians, about X, Y and Z
    ## (X inline, Y crossline, Z positive down).
    rotationX*, rotationY*, rotationZ*: float32
    referenceOrientation*: float32
      ## Rotation about Z so that X points to true north. 0 when unknown.
    orientationType*: uint8
      ## Spec §4.19: 0 unknown, 1 true north, 2 cable direction, 3 sensor
      ## housing, 4 survey, 5 magnetic north, 9 other.
    refOrientationValid*: bool ## Byte 26: the reference orientation is valid.
    rotationApplied*: bool     ## Byte 27: bytes 1-12 are already applied to the samples.
    rotationNorthApplied*: bool
      ## Byte 28: already rotated to true north. The spec requires
      ## `rotationApplied` as well.
    time*: float64 = NaN
      ## UTC POSIX seconds the rotation applies to. NaN (the default) writes
      ## the trace's shot time.

  SegdKeyTrace* = object
    ## A SEG-D trace from keys, buffered until its record is written.
    keys*: TraceKeys
    channelType*: SegdChannelType
    timestampOverride*: bool
    samples*: seq[byte]
    overrides*: seq[HeaderOverride]
    orientation*: Option[TraceOrientation]
    t0Us*: int32
    channel*: int ## The trace number in its channel set (assigned when kept).
    sample0GpsUs*: int64

  SegdSetChannels* = object
    ## The trace numbers a record's channel set has taken.
    channelType*: SegdChannelType
    used*: HashSet[int]
    nextFree*: int ## The lowest number not in `used`.

  SegdSourceFix* = object
    ## The one source of a shot record from keys, from the traces so far.
    seen*, hasStation*, hasXY*: bool
    line*, point*, x*, y*, z*: float64
    index*: int16

  SegdReceiverFix* = object
    ## The one receiver of a receiver-gather record from keys.
    seen*, hasStation*, hasXY*: bool
    line*, point*, x*, y*, z*: float64
    index*: int16

  SegdSetT0* = object
    ## The start time the traces of a channel set share.
    channelType*: SegdChannelType
    t0Us*: int32

  Seg2NoSlot* = enum
    ## SEG-2 key values that have no string to go in (`writeTrace` with keys).
    nsLine = "a source line other than the receiver line (SEG-2 has one LINE_ID)"
    nsZ = "an elevation without its location's X/Y"

  StampedSets* = HashSet[(int, int)]
    ## Scan type and descriptor indexes.

  SubsetSet* = object
    ## A channel set of a SEG-D record written from some of its traces.
    scan*, chan*: int ## 0-based indexes of its scan type and descriptor.
    kept*: int        ## Traces of the set in the subset.
    n*: int           ## The sample count its traces share; -1 until one is written.
    srcN*: int        ## The source count of its first kept trace.
    chans*: seq[int]  ## The source channel (its place in the set) of each kept trace.

  PendingStanza* = object
    ## A stanza `addStanza` took, until the first trace writes the headers.
    company*, name*, contentType*: string
    data*: seq[byte]
    binary*: bool

  WriterState* = object
    ## What a `SeismicWriter` holds: the output, and the state of its standard.
    kind*: SeismicKind
    path*, tmp*: string   ## The output, and its temporary file ("" once gone, or in memory).
    memory*: bool         ## The output is collected in `mem`, not written to `tmp`.
    mem*: MemSink         ## `sink` when `memory`; keeps the bytes after the sink is closed.
    open*: bool           ## Set by `openSeismicWriter`; false once closed (and when zeroed).
    written*: int
    sink*: RecordSink     ## SEG-Y and SEG-D output (nil once closed).
    # SEG-Y
    segyFile*: SegyFile   ## The file headers to write.
    segy*: SegyWriter
    segyStarted*: bool    ## `segy` is open on `sink` (from the first trace).
    segyStanzas*: seq[PendingStanza]
      ## Added by `addStanza`, put into the header at the first trace.
    segyStanzaRecords*: int ## The records they will take.
    segyFixed*: bool      ## Fixed-length traces (Rev 1+, binary 3503 = 1).
    segyCount*: int       ## The sample count of every trace so far; -1 none, -2 mixed.
    segyMax*: int         ## The largest sample count so far.
    segyNumTraces*: uint64 ## The input's declared Rev 2 trace count.
    segyTrace*: SegyTrace ## Reused.
    segyFresh*: bool      ## Opened from `SegyOutputOptions`: the first trace sets the interval.
    segyRevOn*: bool      ## `segyRevision` names a revision other than the source's.
    segyRev*: RevRewrite  ## That rewrite; file notes already in `segyRevLog`.
    segyRevLog*: DiagLog  ## `revisionNotes`: `convertSegy`'s words for the rewrite.
    segyLenient*: bool    ## A changed revision is validated as `convertSegy` validates.
    # SEG-D
    segd*: SegdWriter
    segdFormat*: Option[SegdSampleFormat] ## none: each record's own.
    segdFresh*: bool      ## Opened from `SegdOutputOptions`: traces come from keys.
    segdOpts*: SegdOutputOptions
    segdHaveRec*: bool    ## A record from keys is in progress (buffered).
    segdRecNo*: int64
    segdRecTime*: float64                   ## First trace's clock or option in POSIX seconds.
    segdZeroUtcUs*: int64
    segdPending*: seq[SegdKeyTrace]
    segdExternal*: seq[byte] ## The buffered record's external header (set by its first trace).
    segdSource*: SegdSourceFix
    segdReceiver*: SegdReceiverFix
    segdSetT0*: seq[SegdSetT0]
    segdChannels*: seq[SegdSetChannels]
    segdNoZ*: int         ## Traces whose elevation has no X/Y, so is not written.
    inRecord*: bool
    recPath*: string      ## The record in progress: its file, index and traces.
    recMem*: int          ## `recPath`'s `memoryId` (0 for a disk file).
    recIndex*, recFirst*, recLast*, nextTrace*: int
    recFormat*: SegdSampleFormat
    likeStamped*: StampedSets
    likeTraces*: seq[SegdTrace] ## Buffered traces of the like: record; written at its end.
    likeN*: int                ## The count the record's traces must share.
    likeSame*: bool            ## Every buffered trace kept its source count.
    likeRec*: SegdRecord       ## Headers to write; a new format is already applied.
    vendor*: VendorRegistry    ## From `useVendorMaps`: the maps `vendor.<field>` overrides use.
    chOpen*, chRec*, chFirst*: int ## The source record `chIdx` was worked out for: the open
                               ## file (`openId`), its record number and first trace.
    chIdx*: seq[int32]         ## Of each of its traces, the place among those of its channel set.
    vctx*: VendorContext       ## The vendor context of the record being written,
    vctxKey*: string           ## made when an override needs it, for the record `vctxKey` names.
    subset*: seq[int]          ## From `startSubset`: the source traces of the next record.
    subPath*: string           ## That subset's file and `memoryId`.
    subMem*: int
    subPatch*: SubsetPatch     ## The patch of the subset listed, and of its record.
    likeKept*: seq[int]        ## The record in progress is these source traces; empty: whole.
    likeSets*: seq[SubsetSet]  ## Its channel sets with a kept trace.
    likeSetOf*: seq[int]       ## For each kept trace, its index in `likeSets`.
    likePos*: int              ## Kept traces written.
    # SEG-2
    seg2*: Seg2Writer
    seg2Format*: Option[Seg2SampleFormat] ## none: each trace's own.
    # Traces written with keys (`writeTrace(w, src, trace, samples, keys)`)
    keysPlan*: KeysPlan   ## Write-back's planner for the template file.
    hdr*: seq[byte]       ## A template trace's header bytes, reused.
    seg2NoSlot*: array[Seg2NoSlot, int]  ## SEG-2 key values without a string to go in.
    seg2NoSlotFirst*: array[Seg2NoSlot, int] ## The first trace of each.

proc refuse*(msg: string) {.noinline, noreturn.} =
  ## Raises the `ValueError` of a caller error.
  raise newException(ValueError, msg)

proc splitName*(o: HeaderOverride): (string, string) =
  ## The block and the field an override's `<block>.<field>` names.
  let dot = o.name.find('.')
  if dot <= 0 or dot == o.name.len - 1:
    refuse(o.name & ": expected <block>.<field>")
  (o.name[0 ..< dot], o.name[dot + 1 .. ^1])

proc setOverride*[H](h: var H, kind: HeaderBlock, field: string, o: HeaderOverride) =
  ## Sets `field` of the header `h`; refuses a field that sizes the file, an
  ## unknown one and a value that does not fit.
  if field in structural(kind):
    refuse(o.name & (if field == "blockType":
      ": is the block's type byte, which says what the block is; it cannot be overridden"
      else: ": changes the file's structure (sizes or counts); it cannot be overridden"))
  var err = ""
  if not setByName(h, field, o.value, err): refuse(o.name & ": " & err)

proc discardOutput*(s: var WriterState) {.raises: [].} =
  ## Closes what is still open and removes the temporary file; once.
  if s.sink != nil:
    try: s.sink.close()
    except CatchableError: discard
    s.sink = nil
  s.seg2.abandon() # the output is dropped: no pointers to write
  if s.tmp.len > 0: discard tryRemoveFile(s.tmp)
  s.tmp = ""
  s.open = false

func definedIn*(f: SegdSampleFormat, r: SegdRevision): bool =
  ## Whether format `f` exists in revision `r` (8080 from 3.0, 90xx from 3.1).
  if f.isLittleEndian: SegdRevision(major: 3, minor: 1) <= r
  elif f == sd8080: r.major >= 3
  else: true

proc headerBytes(src: SeismicFile, trace: int, minimum: int): (int, int) =
  # Where trace `trace`'s header bytes start in the map, and how many there
  # are (at least `minimum`); `ValueError` when they lie outside the file.
  let e = src.index.entries[trace]
  let n = max(int(e.headerBytes), minimum)
  if e.offset < 0 or e.offset + n > src.mappedSize:
    refuse("the headers of trace " & $trace & " lie outside the file")
  (int(e.offset), n)

proc copyTemplateHeaders*(s: var WriterState, src: SeismicFile, trace, minimum: int) =
  ## Copies a trace's header bytes, checking for a cut of the input file.
  let (a, n) = src.headerBytes(trace, minimum)
  src.requireUncutFirst()
  s.hdr.setLen n
  block:
    var held: Hold
    src.holdBytes(held, a, a + n)
    copyMem(addr s.hdr[0], addr src.unsafeMemory[a], n)
  src.requireUncut()
