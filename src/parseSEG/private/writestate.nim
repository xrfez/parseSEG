## What the parts of the "like" writer share: `model/writefile` (opening, SEG-Y,
## SEG-2, the public calls) and `model/writesegd` (SEG-D). The state of an open
## writer (`WriterState`) and the helpers both sides call. What a caller tells a
## writer is in `model/writeoptions`.

import std/[options, os, sets, strutils]
import ../common/[diagnostics, seismickind]
import ../io/[records, memsink]
import ../segy/[reader as segyreader, writer as segywriter]
import ../segd/[reader as segdreader, writer as segdwriter]
import ../seg2/[reader as seg2reader, writer as seg2writer]
import ../vendor/apply as vendorapply
import ../model/[traceindex, fieldvalues, keytypes, writeoptions]
from ../survey/writeback import KeysPlan
import ./[fieldaccess, readcache, segyrev]

type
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

  SegdSetChannels* = object ## The trace numbers a record's channel set has taken.
    channelType*: SegdChannelType
    used*: HashSet[int]
    nextFree*: int ## The lowest number not in `used`.

  SegdSourceFix* = object
    ## The one source of a shot record from keys, from the traces so far.
    seen*, hasStation*, hasXY*: bool
    line*, point*, x*, y*, z*: float64
    index*: int16

  SegdReceiverFix* = object ## The one receiver of a receiver-gather record from keys.
    seen*, hasStation*, hasXY*: bool
    line*, point*, x*, y*, z*: float64
    index*: int16

  SegdSetT0* = object ## The start time the traces of a channel set share.
    channelType*: SegdChannelType
    t0Us*: int32

  Seg2NoSlot* = enum
    ## SEG-2 key values that have no string to go in (`writeTrace` with keys).
    nsLine = "a source line other than the receiver line (SEG-2 has one LINE_ID)"
    nsZ = "an elevation without its location's X/Y"

  StampedSets* = HashSet[(int, int)] ## Scan type and descriptor indexes.

  SubsetSet* = object
    ## A channel set of a SEG-D record written from some of its traces.
    scan*, chan*: int ## 0-based indexes of its scan type and descriptor.
    kept*: int ## Traces of the set in the subset.
    n*: int ## The sample count its traces share; -1 until one is written.
    srcN*: int ## The source count of its first kept trace.
    chans*: seq[int] ## The source channel (its place in the set) of each kept trace.

  KeptShot* = object ## The shot of a subset's trace, as its Timestamp gives it.
    trace*: int ## The source trace.
    us*: int64 ## The input Timestamp minus the channel set's start, microseconds.

  PendingStanza* = object
    ## A stanza `addStanza` took, until the first trace writes the headers.
    company*, name*, contentType*: string
    data*: seq[byte]
    binary*: bool

  WriterState* = object
    ## What a `SeismicWriter` holds: the output, and the state of its standard.
    kind*: SeismicKind
    path*, tmp*: string
      ## The output, and its temporary file ("" once gone, or in memory).
    memory*: bool ## The output is collected in `mem`, not written to `tmp`.
    mem*: MemSink ## `sink` when `memory`; keeps the bytes after the sink is closed.
    open*: bool ## Set by `openSeismicWriter`; false once closed (and when zeroed).
    written*: int
    sink*: RecordSink ## SEG-Y and SEG-D output (nil once closed).
    # SEG-Y
    segyFile*: SegyFile ## The file headers to write.
    segy*: SegyWriter
    segyStarted*: bool ## `segy` is open on `sink` (from the first trace).
    segyStanzas*: seq[PendingStanza]
      ## Added by `addStanza`, put into the header at the first trace.
    segyStanzaRecords*: int ## The records they will take.
    segyFixed*: bool ## Fixed-length traces (Rev 1+, binary 3503 = 1).
    segyCount*: int ## The sample count of every trace so far; -1 none, -2 mixed.
    segyMax*: int ## The largest sample count so far.
    segyNumTraces*: uint64 ## The input's declared Rev 2 trace count.
    segyTrace*: SegyTrace ## Reused.
    segyFresh*: bool
      ## Opened from `SegyOutputOptions`: the first trace sets the interval.
    segyStationHeader*: bool
      ## A fresh writer adds the station extension and Layout stanza.
    segyRevOn*: bool ## `segyRevision` names a revision other than the source's.
    segyRev*: RevRewrite ## That rewrite; file notes already in `segyRevLog`.
    segyRevLog*: DiagLog ## `revisionNotes`: `convertSegy`'s words for the rewrite.
    segyLenient*: bool ## A changed revision is validated as `convertSegy` validates.
    # SEG-D
    segd*: SegdWriter
    segdFormat*: Option[SegdSampleFormat] ## none: each record's own.
    segdFresh*: bool ## Opened from `SegdOutputOptions`: traces come from keys.
    segdOpts*: SegdOutputOptions
    segdHaveRec*: bool ## A record from keys is in progress (buffered).
    segdRecNo*: int64
    segdLastRecNo*: int64
      ## Last record from keys written; -1 before the first, as 0 is a valid number.
    segdRecTime*: float64 ## First trace's clock or option in POSIX seconds.
    segdZeroUtcUs*: int64
    segdPending*: seq[SegdKeyTrace]
    segdExternal*: seq[byte]
      ## The buffered record's external header (set by its first trace).
    segdSource*: SegdSourceFix
    segdReceiver*: SegdReceiverFix
    segdSetT0*: seq[SegdSetT0]
    segdChannels*: seq[SegdSetChannels]
    segdNoZ*: int ## Written traces whose elevation has no X/Y.
    segdPendingNoZ*: int ## Such traces in the buffered record.
    inRecord*: bool
    recPath*: string ## The path of the record in progress, for messages.
    recOpen*: int ## The record's source `openId`.
    recIndex*, recFirst*, recLast*, nextTrace*: int
    recFormat*: SegdSampleFormat
    likeStamped*: StampedSets
    likeTraces*: seq[SegdTrace]
      ## Buffered traces of the like: record; written at its end.
    likeN*: int ## The count the record's traces must share.
    likeSame*: bool ## Every buffered trace kept its source count.
    likeRec*: SegdRecord ## Headers to write; a new format is already applied.
    vendor*: VendorRegistry
      ## From `useVendorMaps`: the maps `vendor.<field>` overrides use.
    chOpen*, chRec*, chFirst*: int
      ## The source record `chIdx` was worked out for: the open
      ## file (`openId`), its record number and first trace.
    chIdx*: seq[int32]
      ## Of each of its traces, the place among those of its channel set.
    vctx*: VendorContext ## The vendor context of the record being written,
    vctxKey*: string ## made when an override needs it, for the record `vctxKey` names.
    subset*: seq[int] ## From `startSubset`: the source traces of the next record.
    subPath*: string ## The subset's source path, for messages.
    subOpen*: int ## The subset's source `openId`.
    subRelist*: bool ## A same-path refusal lets `startSubset` replace this pending list.
    subPatch*: SubsetPatch ## The patch of the subset listed, and of its record.
    likeKept*: seq[int] ## The record in progress is these source traces; empty: whole.
    likeSets*: seq[SubsetSet] ## Its channel sets with a kept trace.
    likeSetOf*: seq[int] ## For each kept trace, its index in `likeSets`.
    likePos*: int ## Kept traces written.
    likeShot*: Option[KeptShot]
      ## With a new time: of the first of them whose Timestamp the
      ## caller did not override; the others must agree with it.
    # SEG-2
    seg2*: Seg2Writer
    seg2Format*: Option[Seg2SampleFormat] ## none: each trace's own.
    # Traces written with keys (`writeTrace(w, src, trace, samples, keys)`)
    keysPlan*: KeysPlan ## Write-back's planner for the template file.
    hdr*: seq[byte] ## A template trace's header bytes, reused.
    seg2NoSlot*: array[Seg2NoSlot, int] ## SEG-2 key values without a string to go in.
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
    refuse(
      o.name & (
        if field == "blockType":
          ": is the block's type byte, which says what the block is; it cannot be overridden"
        else:
        ": changes the file's structure (sizes or counts); it cannot be overridden"
      )
    )
  var err = ""
  if not setByName(h, field, o.value, err):
    refuse(o.name & ": " & err)

proc discardOutput*(s: var WriterState) {.raises: [].} =
  ## Closes what is still open and removes the temporary file; once.
  if s.sink != nil:
    try:
      s.sink.close()
    except CatchableError:
      discard
    s.sink = nil
  s.seg2.abandon() # the output is dropped: no pointers to write
  if s.tmp.len > 0:
    discard tryRemoveFile(s.tmp)
  s.tmp = ""
  s.open = false

func definedIn*(f: SegdSampleFormat, r: SegdRevision): bool =
  ## Whether format `f` exists in revision `r` (8080 from 3.0, 90xx from 3.1).
  if f.isLittleEndian:
    SegdRevision(major: 3, minor: 1) <= r
  elif f == sd8080:
    r.major >= 3
  else:
    true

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
