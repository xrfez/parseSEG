## Writing a processed result "like" its input: the same
## standard, revision, byte order and headers, with new samples.
##
## ```nim
## var f = openSeismic("line.sgy")
## var w = openSeismicWriter("line_gain.sgy", like = f)
## for i in 0 ..< f.len:
##   let x = 2'f32 * f.readTraces(i..i) # a [1, maxSamples] tensor
##   w.writeTrace(f, i, x, 0)            # trace i's headers, the row's samples
## let log = w.close()                 # renames the output into place
## ```
##
## `openSeismicWriter` takes the file-level headers from `like`: the SEG-Y
## tape label, textual, binary and extended textual headers and trailer; the
## SEG-D storage unit label; the SEG-2 File Descriptor Block. A non-empty
## `fullText` replaces the SEG-Y textual header. `segyRevision` writes a
## SEG-Y `like` file as another revision (the source headers, rewritten as
## `convertSegy` rewrites them); `none` or the source's own revision leaves
## the bytes unchanged. What that revision cannot hold is either refused
## before any file exists or dropped and listed by `revisionNotes` (see
## `openSeismicWriter`). `writeTrace`
## copies trace `trace` of `src` (usually `like` itself) with its headers
## unchanged, except for what the new samples change:
##
## - the sample format, when one is chosen (`segyFormat`, `segdFormat`,
##   `seg2Format`; "keep" by default);
## - SEG-Y and SEG-2: the sample count, which may differ from the input's.
##   SEG-Y updates the trace header (Trace Header Extension 1 when it holds
##   the count or the count exceeds 65535) and the binary header, which gets
##   the count of the traces written (the largest when they differ; left as
##   the source wrote it when every trace was skipped, because a variable
##   file's flag does not require 0); a fixed-length file needs one count
##   for all traces. The Rev 2 trace count (binary bytes 3513-3520), when
##   the input declares one, becomes the number written.
## - SEG-D: the sample count of a record, taken from the first trace written
##   to it. Every later trace of that record must have the same count, unless
##   it is written with its own source count and the traces so far were too
##   (accepted even when channel sets differ). The record length, the end time of each
##   channel set that has channels and the sample count in an existing trace
##   header extension follow. A count of 0 is refused. A channel set with no
##   channels is left unchanged. A trace written with its own count leaves
##   those headers unchanged. Rev 3 sets with Timestamps keep both set times.
##
## `overrides` (`HeaderOverride`) change named header fields of the written
## trace, so the input trace serves as a template: a stacked trace with a
## source trace's headers and its own CDP, fold, offset and coordinates.
## SEG-D overrides named `vendor.<field>` set a field of a vendor header map
## in the trace's extension blocks (`useVendorMaps`; `HeaderOverride`).
##
## `writeTrace(w, src, trace, samples, keys)` writes the geometry of `keys`
## into the template's headers first, where it differs from what they hold:
## keys joined from survey files (`applySurvey`) or edited in memory are not
## in the mapped headers. The slots are those of write-back (`writeGeometry`);
## values with no slot are reported by `close`.
##
## Without a template: `openSeismicWriter(path, SegyOutputOptions(...))`
## writes a new SEG-Y file whose file headers come from the options, and
## `writeTrace(w, keys, samples, overrides)` builds each trace's headers
## from its `TraceKeys` (e.g. a stack of SEG-D or SEG-2 data; any SEG-Y
## writer takes these traces). `openSeismicWriter(path,
## SegdOutputOptions(...))` does the same for a new SEG-D Rev 3 file:
## traces are grouped into records by `keys.record`, one channel set per
## channel type, and `close` writes each record whole. `receiverGather`
## makes each record one receiver, with each trace's source in its header
## extensions; the default is one source per record.
##
## SEG-D rule: records are written whole, and each record's traces in input
## order. A record starts with its first trace and ends when a trace of
## another record arrives, or on `close`; it must then have all its traces
## (`ValueError` otherwise: write the missing traces, or drop the writer).
## Records may be skipped, repeated or reordered. A record's traces may have
## a new sample count: the first trace's count is the record's, and every
## later trace must match it (`ValueError`, naming the record and the counts,
## otherwise, and nothing of that record is written), unless that trace is
## written with its own source count and the traces so far were too (accepted
## even when channel sets differ). The record length (the
## longest, over channel sets that have channels, of the trace length and the
## end time, so a negative start still covers the trace; a negative end time
## is written as it is), each unstamped set's end time (start plus count times
## the interval) and the sample count in each existing trace header extension
## follow; a count the headers cannot hold, or a count of 0, is refused the
## same way (a short-form record length of 000 is indeterminate, not 0). A
## channel set with no channels is left unchanged. A written SEG-D 8015 count still
## needs a multiple of 4 (the source count is not checked at open). A trace
## written with its own count leaves those headers unchanged. The record
## headers and trailer come from the trace's own record in `src`; a
## new format sets the format code and, for Rev 3, the General Header #3 data
## and record sizes. Multiplexed SEG-D input is refused (convert it first).
##
## `startSubset` writes a record from some of one source record's traces
## instead: its channel set counts, a changed set's sample count and end time,
## the record length and the Rev 3 sizes follow the traces kept.
##
## The output goes to a temporary file next to `path`, renamed when `close`
## succeeds. A writer dropped without `close`, or whose `close` raises,
## leaves no output file; nor does one whose `writeTrace` raised `IOError`
## (a full disk): it is closed, and its `close` raises `ValueError`. The
## per-standard writers validate as usual: spec-invalid output raises
## `SegFormatError` (see `segy/writer`, `segd/writer`, `seg2/writer`); a
## value the format cannot hold raises `SegFormatError` from the encoder
## and writes nothing. Caller errors (a trace out of range, another
## standard, a closed file, a broken SEG-D record rule) raise `ValueError`.

import std/[math, options, os]
import ../common/[diagnostics, endians, outputfile, seismickind]
import ../io/[records, diskio, memsink]
import
  ../segy/[
    reader as segyreader,
    writer as segywriter,
    binheader,
    traceheader,
    samples as segysamples,
    textheader,
    exttext,
  ]
import ../segd/[reader as segdreader, writer as segdwriter]
import ../vendor/apply as vendorapply
import ../seg2/[reader as seg2reader, writer as seg2writer]
import ../convert
import std/strutils
import ./[traceindex, fieldvalues, keytypes, writeoptions, writesegd]
from ./summary import CoordinateUnits
from ./keys import traceKeys
from ../survey/join import GeometryFields
from ../survey/writeback import planKeys, finishKeys
import ../common/tensors
import ../private/[tensorrows, fieldaccess, segyencode, segyrev, sharedfile, writestate]
import ../version

export
  HeaderOverride, SubsetPatch, SegyOutputOptions, SegdChannelType, SegdOutputOptions,
  TraceOrientation, headerOverride, initTraceOrientation

type
  NullSink {.acyclic.} = ref object of RecordSink
    ## Discards what it is given: `openSeismicWriter` validates the SEG-Y
    ## file headers with it before the first trace fixes the sample count.

  SeismicWriter* = object
    ## Writes traces "like" an input file; create with `openSeismicWriter`,
    ## finish with `close`. Not copyable. The output is a temporary file that
    ## `close` renames into place: a writer dropped without `close`, or whose
    ## `writeTrace` raised `IOError`, leaves no output file.
    s: WriterState

const
  binaryDerived = [
    ("sampleInterval", "the writer sets it from the traces' interval"),
    ("extSampleInterval", "the writer sets it from the traces' interval"),
  ]
  # Fields only Rev 2 has (the others set by name are in every revision).
  binaryRev2Only = [
    "extDataTracesPerEnsemble", "extAuxTracesPerEnsemble", "extSamplesPerTraceOrig",
    "extSampleIntervalOrig", "extEnsembleFold", "timeBasisCode",
  ]

proc withBinaryOverrides(
    b: SegyBinaryHeader, rev: SegyRevision, overrides: openArray[HeaderOverride]
): SegyBinaryHeader =
  # `b` with the binary header fields `overrides` (`binary.<field>`) set; a refusal
  # names the override. The by-name setter alone would take a field of any
  # revision and write its bytes whatever the revision says.
  result = b
  for o in overrides:
    let (blk, field) = splitName(o)
    if blk != "binary":
      refuse(o.name & ": the binary file header's fields are binary.<field>")
    if field in structural(hbSegyBinary):
      refuse(
        o.name & ": changes the file's structure (sizes, counts or the revision); " &
          "it cannot be overridden"
      )
    for (name, why) in binaryDerived:
      if field == name:
        refuse(o.name & ": " & why & "; it cannot be overridden")
    if field in binaryRev2Only and rev.major < 2:
      refuse(o.name & ": is a Rev 2 field, and the output is Rev " & $rev)
    var err = ""
    if not setByName(result, field, o.value, err):
      refuse(o.name & ": " & err)
  # A Rev 2 extended twin that is set hides its 16-bit field (`effective...`): judged
  # on the finished header, so the order of the overrides does not matter.
  for o in overrides:
    let field = splitName(o)[1]
    let hidden =
      rev.major >= 2 and (
        (field == "dataTracesPerEnsemble" and result.extDataTracesPerEnsemble != 0) or
        (field == "auxTracesPerEnsemble" and result.extAuxTracesPerEnsemble != 0) or
        (field == "ensembleFold" and result.extEnsembleFold != 0) or
        (field == "samplesPerTraceOrig" and result.extSamplesPerTraceOrig != 0) or (
          field == "sampleIntervalOrig" and
          usableExtInterval(result.extSampleIntervalOrig)
        )
      )
    if hidden:
      refuse(
        o.name & ": the extended field binary.ext" & toUpperAscii(field[0]) &
          field[1 .. ^1] & " is set and overrides it; set that one instead"
      )

method writeRecordImpl(s: NullSink, data: openArray[byte]) {.gcsafe, raises: [].} =
  s.offset += data.len

method writeTapeMarkImpl(s: NullSink) {.gcsafe, raises: [].} =
  discard

proc makeSink(s: var WriterState) =
  # The output's sink: the temporary file's, or the memory buffer.
  if s.memory:
    s.mem = openMemSink(s.path)
    s.sink = s.mem
  else:
    s.sink = openDiskSink(s.tmp)

proc `=destroy`(w: SeismicWriter) =
  # `discardOutput` and the field's generic `=destroy` take `var`: the
  # address gives that view of the writer being destroyed.
  let s = addr w.s
  if s.open:
    s[].discardOutput()
  `=destroy`(s[])

proc `=copy`(dst: var SeismicWriter, src: SeismicWriter) {.error.}
  # A copy would share the temporary file and finish it twice.

proc `=dup`(src: SeismicWriter): SeismicWriter {.error.}

func len*(w: SeismicWriter): int {.inline.} =
  ## Counts traces written or buffered. `abandonRecord` removes the dropped
  ## SEG-D record's traces from the count.
  w.s.written

func path*(w: SeismicWriter): lent string {.inline.} =
  ## The output path (written by `close`); for a writer of bytes
  ## (`openSeismicWriterBytes`) its display name.
  w.s.path

func segyRevision*(w: SeismicWriter): Option[SegyRevision] {.inline.} =
  ## Returns the SEG-Y revision of the output, or `none` for SEG-D and SEG-2.
  ## The value remains available after `close`, `finishBytes`, or a failure
  ## that discards the output.
  if w.s.kind == skSegy:
    some(w.s.segyFile.revision)
  else:
    none(SegyRevision)

func revisionNotes*(w: SeismicWriter): lent DiagLog {.inline.} =
  ## What a `segyRevision` change dropped or could not write, in
  ## `convertSegy`'s words. File-level notes are there after open, including a
  ## warning quoting a card 39 or 40 that held other text; a skipped
  ## trace's error after that `writeTrace`; the Rev 0 time-clamp warning after
  ## `close` or `finishBytes`. Empty when `segyRevision` was not set, or was
  ## the source revision. `close`'s log does not include these.
  w.s.segyRevLog

# ------------------------------------------------------------------ open --

{.push warning[HoleEnumConv]: off.}
func toSampleFormat(t: SegyTargetFormat): SampleFormat {.inline.} =
  # The ordinal of a target other than `stKeep` is its format code.
  SampleFormat(ord(t))
{.pop.}

func revisionCard(rev: SegyRevision): string =
  revisionCardText(rev)

func endCard(): string =
  endCardText()

func linesAfterFix(lines: openArray[string], rev: SegyRevision): seq[string] =
  # The lines `fillFullText` writes when `fixCards` is set: caller cards,
  # then the standard cards 39 and 40.
  result = newSeq[string](CardCount)
  let n = min(lines.len, CardCount)
  for i in 0 ..< n:
    result[i] = lines[i]
  result[38] = revisionCard(rev)
  result[39] = endCard()

func textFault(
    lines: openArray[string], rev: SegyRevision, encoding: TextEncoding, fixCards: bool
): string =
  # The first length, character or read-back fault, or "" when `lines` may
  # be written. Read-back is judged on the bytes actually written.
  let problems = checkTextHeader(lines, rev, encoding)
  for p in problems:
    if p.kind in {thfTooManyLines, thfLineTooLong, thfBadCharacter}:
      return p.message
  if not fixCards:
    for p in problems:
      if p.kind == thfReadBack:
        return p.message
    return ""
  for p in checkTextHeader(linesAfterFix(lines, rev), rev, encoding):
    if p.kind == thfReadBack:
      return p.message

proc fillFullText(
    h: var SegyTextHeader, lines: openArray[string], rev: SegyRevision, fixCards: bool
) =
  # `lines` already fit. Each line is written as given and padded with spaces.
  var body = newString(TextHeaderSize)
  for i in 0 ..< TextHeaderSize:
    body[i] = ' '
  let n = min(lines.len, CardCount)
  for i in 0 ..< n:
    let line = lines[i]
    let start = i * CardWidth
    let take = min(line.len, CardWidth)
    for j in 0 ..< take:
      body[start + j] = line[j]
  h.text = body
  if fixCards:
    h.setCard(39, revisionCard(rev))
    h.setCard(40, endCard())

proc openSegy(
    s: var WriterState,
    like: SeismicFile,
    format: SegyTargetFormat,
    fullText: seq[string],
    fixCards: bool,
    binaryOverrides: openArray[HeaderOverride],
) =
  var f = if s.segyRevOn: s.segyFile else: like.index.segy
  if not s.segyRevOn:
    let fmt =
      if format == stKeep:
        f.format
      else:
        some(format.toSampleFormat)
    if fmt.isNone:
      refuse(
        "the input's SEG-Y format code " & $f.binary.formatCode & " is undefined; " &
          "choose a segyFormat"
      )
    if fmt.get.isRev2Format and f.revision.major < 2:
      refuse(
        "SEG-Y format " & $ord(fmt.get) & " needs Rev 2; the input is Rev " & $f.revision
      )
    if sampleSize(fmt.get) == 3 and f.byteOrder == boPairSwapped:
      refuse("the 3-byte SEG-Y format " & $ord(fmt.get) & " cannot be pair-swapped")
    f.binary.formatCode = int16(ord(fmt.get))
    f.format = fmt
    if fullText.len > 0:
      fillFullText(f.text, fullText, f.revision, fixCards)
  f.binary = f.binary.withBinaryOverrides(f.revision, binaryOverrides)
  # The post-rewrite count: 0 when the target cleared it, so `close` does not
  # restore a count that revision does not hold.
  s.segyNumTraces = f.binary.numTraces
  f.binary.numTraces = 0 # set by `close` when the input declares one
  s.segyFixed = f.revision.major >= 1 and f.binary.fixedLengthTraces == 1
  s.segyCount = -1
  # Validate now; the real writer opens at the first trace.
  discard
    openSegyWriter(NullSink(name: s.path), f, initSegyWriteOptions(f, s.segyLenient))
  s.segyFile = f
  s.makeSink()

proc openSegd(s: var WriterState, like: SeismicFile, format: SegdTargetFormat) =
  if format != tfKeep:
    let fmt = segdSampleFormats[ord(format) - 1]
    for rec in like.index.segdRecords:
      if not fmt.definedIn(rec.revision):
        refuse(
          "SEG-D format " & $format & " is not defined in Rev " & $rec.revision &
            " (record " & $rec.index & ")"
        )
    s.segdFormat = some(fmt)
  s.makeSink()
  s.segd = openSegdWriter(s.sink, SegdWriteOptions(), like.index.segdLabel)

proc prepareLikeRevision(
    path: string,
    like: SeismicFile,
    format: SegyTargetFormat,
    fullText: seq[string],
    fixCards: bool,
    target: SegyRevision,
    f: var SegyFile,
    rw: var RevRewrite,
    log: var DiagLog,
) =
  # Fatals of a revision change, in `convertSegy`'s words, before any file exists.
  let fault = revisionFault(target)
  if fault.len > 0:
    refuse(fault)
  let order = like.index.segy.byteOrder
  let fmt =
    if format == stKeep:
      like.index.segy.format
    else:
      some(format.toSampleFormat)
  if fmt.isNone:
    refuse(
      "the input's SEG-Y format code " & $like.index.segy.binary.formatCode &
        " is undefined; choose a segyFormat"
    )
  if format != stKeep:
    let ff = chosenFormatFault(target, fmt.get, $format, order)
    if ff.len > 0:
      refuse(ff)
  let endian = endianFault(target, order)
  if endian.len > 0:
    refuse(endian)
  if format == stKeep:
    let ff = keptFormatFault(target, fmt.get, order)
    if ff.len > 0:
      refuse(ff)
  f = like.index.segy
  let fatal = prepareRevision(f, target, log, Location(file: path), rw)
  if fatal.len > 0:
    refuse(fatal)
  f.binary.formatCode = int16(ord(fmt.get))
  f.format = fmt
  if fullText.len > 0:
    fillFullText(f.text, fullText, target, fixCards)

proc openLike(
    path: string,
    memory: bool,
    like: SeismicFile,
    segyFormat: SegyTargetFormat,
    segdFormat: SegdTargetFormat,
    seg2Format: Seg2TargetFormat,
    fullText: seq[string],
    fixCards: bool,
    segyRevision: Option[SegyRevision],
    binaryOverrides: openArray[HeaderOverride],
): SeismicWriter =
  # `openSeismicWriter(path, like)` and `openSeismicWriterBytes(like)`; see there.
  let kind = like.kind
  if binaryOverrides.len > 0 and kind != skSegy:
    refuse("binaryOverrides applies only to a SEG-Y like file, not " & $kind)
  if segyRevision.isSome and kind != skSegy:
    refuse("segyRevision applies only to a SEG-Y like file, not " & $kind)
  let changing =
    kind == skSegy and segyRevision.isSome and
    segyRevision.get != like.index.segy.revision
  let textRev =
    if kind == skSegy and segyRevision.isSome:
      segyRevision.get
    elif kind == skSegy:
      like.index.segy.revision
    else:
      SegyRevision()
  if fullText.len > 0:
    if kind != skSegy:
      refuse("a full textual header is only written for SEG-Y, not " & $kind)
    let fault = textFault(fullText, textRev, like.index.segy.text.encoding, fixCards)
    if fault.len > 0:
      refuse(fault)
  if kind == skUnknown:
    refuse("the file " & like.path & " is not SEG-Y, SEG-D or SEG-2")
  if like.demuxPath.len > 0:
    refuse(
      like.path & " holds multiplexed SEG-D; convert it to a demultiplexed file " &
        "first (`convertSegdRevision`)"
    )
  if (segyFormat != stKeep and kind != skSegy) or
      (segdFormat != tfKeep and kind != skSegd) or
      (seg2Format != s2tKeep and kind != skSeg2):
    refuse(
      "a sample format was chosen for another standard than the input's (" & $kind & ")"
    )
  if memory and kind == skSeg2:
    refuse(
      "SEG-2 cannot be written to memory (its writer needs a file); write it to a path"
    )
  var same = false
  if not memory and not like.inMemory:
    try:
      same = fileExists(path) and sameFile(like.path, path)
    except OSError:
      discard
  if same:
    refuse("the output " & path & " is the input file")
  var prepared: SegyFile
  var rw: RevRewrite
  var revLog: DiagLog
  if changing:
    prepareLikeRevision(
      path, like, segyFormat, fullText, fixCards, segyRevision.get, prepared, rw, revLog
    )
  if kind == skSegy:
    # Refused here, before the output exists; `openSegy` applies them.
    discard (if changing: prepared else: like.index.segy).binary.withBinaryOverrides(
      if changing: segyRevision.get else: like.index.segy.revision, binaryOverrides
    )
  result = SeismicWriter(
    s: WriterState(
      kind: kind,
      path: path,
      open: true,
      memory: memory,
      tmp:
        if memory:
          ""
        else:
          createTempFor(path),
    )
  )
  if changing:
    result.s.segyRevOn = true
    result.s.segyRev = rw
    result.s.segyRevLog = revLog
    result.s.segyLenient = true
    result.s.segyFile = prepared
  try:
    case kind
    of skSegy:
      result.s.openSegy(like, segyFormat, fullText, fixCards, binaryOverrides)
    of skSegd:
      result.s.openSegd(like, segdFormat)
    of skSeg2:
      if seg2Format != s2tKeep:
        result.s.seg2Format = toSeg2Format(ord(seg2Format))
      result.s.seg2 = openSeg2Writer(result.s.tmp, like.index.seg2)
    of skUnknown:
      discard
  except CatchableError:
    result.s.discardOutput()
    raise

proc openSeismicWriter*(
    path: string,
    like: SeismicFile,
    segyFormat = stKeep,
    segdFormat = tfKeep,
    seg2Format = s2tKeep,
    fullText: seq[string] = @[],
    fixCards = true,
    segyRevision: Option[SegyRevision] = none(SegyRevision),
    binaryOverrides: openArray[HeaderOverride] = [],
): SeismicWriter =
  ## A writer of a file at `path` in `like`'s standard, revision and byte
  ## order, with `like`'s file-level headers: the SEG-Y tape label, textual,
  ## binary and extended textual headers and trailer; the SEG-D storage unit
  ## label; the SEG-2 File Descriptor Block. The
  ## sample format is the input's unless `segyFormat`, `segdFormat` or
  ## `seg2Format` (for `like`'s standard only) names one. A non-empty
  ## `fullText` replaces the SEG-Y textual header: up to 40 lines of up to
  ## 80 characters, written as given and padded with spaces. `fixCards`
  ## (true by default) then sets cards 39 and 40 to the standard strings for
  ## the file's revision; false writes `fullText` untouched. Only `like`'s
  ## index is used, so it may be closed.
  ##
  ## `segyRevision` (`none`, the default) writes a SEG-Y `like` file as
  ## another revision: the source headers, rewritten as `convertSegy`
  ## rewrites them. `none`, or the source's own revision, leaves the bytes
  ## as a writer without the parameter writes them. Cards 39 and 40 name the
  ## target revision when it differs. `fixCards` false leaves the caller's
  ## cards 39 and 40 untouched only when `fullText` replaces the header;
  ## without `fullText`, a differing revision always rewrites them.
  ## A trace identification code is kept as stored. What the target drops
  ## (extended text, trailers, Trace Header Extension 1, a survey type, a
  ## time rounded or clamped, a card 39 or 40 that held other text) is listed
  ## by `revisionNotes`, in `convertSegy`'s
  ## words, not by `close`. A variable-length trace whose count or interval
  ## does not fit is skipped: an error in `revisionNotes`, and it is not
  ## counted. A fixed-length count or interval that does not fit is refused.
  ##
  ## `binaryOverrides` set named fields of the SEG-Y binary file header
  ## (`binary.<field>`, e.g. `binary.jobId`), after the revision change and
  ## written exactly; they apply to a SEG-Y `like` only. Refused: the fields
  ## that size the file or name the revision (`samplesPerTrace`, `formatCode`,
  ## `extSamplesPerTrace`, `byteOrderMarker`, `segyMajor`, `segyMinor`,
  ## `fixedLengthTraces`, `numExtTextHeaders`, `maxAddlTraceHeaders`,
  ## `numTraces`, `firstTraceOffset`, `numTrailerRecords`), the sample interval
  ## fields the writer sets (`sampleInterval`, `extSampleInterval`), an unknown
  ## field, a value outside the field's range, a Rev 2 field when the output is
  ## Rev 0 or 1, and a 16-bit field whose Rev 2 extended twin is set and would hide it
  ## (the message names the `binary.ext...` field to set instead).
  ##
  ## Raises `ValueError` for an unrecognized or
  ## multiplexed SEG-D `like`, a refused `binaryOverrides` entry, `binaryOverrides` on a non-SEG-Y `like`, a format for another standard or one the
  ## revision lacks, `path` being `like`'s file, `fullText` on a non-SEG-Y
  ## `like`, a `fullText` that `checkTextHeader` faults for length,
  ## characters or a header the reader would misread, `segyRevision` set on
  ## a non-SEG-Y `like` (the message names the parameter), a `segyRevision`
  ## other than 0, 1, 2.0 or 2.1, a sample format or byte order that
  ## revision cannot hold, or a fixed-length count or interval that does not
  ## fit it (each of these before any file is
  ## created); `SegFormatError` for
  ## file headers the writer refuses; `IOError` when the output cannot be
  ## created.
  openLike(
    path, false, like, segyFormat, segdFormat, seg2Format, fullText, fixCards,
    segyRevision, binaryOverrides,
  )

proc openSeismicWriterBytes*(
    like: SeismicFile,
    name = "memory",
    segyFormat = stKeep,
    segdFormat = tfKeep,
    fullText: seq[string] = @[],
    fixCards = true,
    segyRevision: Option[SegyRevision] = none(SegyRevision),
    binaryOverrides: openArray[HeaderOverride] = [],
): SeismicWriter =
  ## `openSeismicWriter(path, like)` that collects the file in memory:
  ## `finishBytes` returns its bytes, and nothing touches the disk. `name`
  ## is the display name in diagnostics and `path`. SEG-Y and SEG-D only
  ## (`ValueError` for SEG-2 `like`: its writer needs a file); otherwise the
  ## same checks and refusals as the file writer, except those about the
  ## output file. `fullText`, `fixCards`, `segyRevision` and `binaryOverrides` are
  ## as for the file writer. `like` may itself be a file in memory.
  openLike(
    name, true, like, segyFormat, segdFormat, s2tKeep, fullText, fixCards, segyRevision,
    binaryOverrides,
  )

func textCard(s: string): string =
  # A line as card text: printable ASCII only, cut to the card after its prefix.
  result = s[0 ..< min(s.len, CardWidth - 4)]
  for ch in result.mitems:
    if ch notin {' ' .. '~'}:
      ch = ' '

proc openNewSegy(path: string, memory: bool, opts: SegyOutputOptions): SeismicWriter =
  # `openSeismicWriter(path, opts)` and `openSeismicWriterBytes(opts)`; see there.
  let rev = opts.revision
  if not (
    rev.major in 0'u8 .. 1'u8 and rev.minor == 0 or rev.major == 2 and rev.minor <= 1
  ):
    refuse("SEG-Y Rev " & $rev & " cannot be written (0, 1, 2.0 or 2.1)")
  if opts.stationHeader and rev.major < 2:
    refuse("SEG-Y station header needs Rev 2. The output is Rev " & $rev)
  let fmt = if opts.format == stKeep: sfFloat32 else: opts.format.toSampleFormat
  if fmt.isRev2Format and rev.major < 2:
    refuse("SEG-Y format " & $ord(fmt) & " needs Rev 2; the output is Rev " & $rev)
  if sampleSize(fmt) == 3 and opts.byteOrder == boPairSwapped:
    refuse("the 3-byte SEG-Y format " & $ord(fmt) & " cannot be pair-swapped")
  if rev.major < 2 and opts.byteOrder != boBig:
    refuse(
      $opts.byteOrder & " output needs Rev 2 (only its byte-order marker declares it)"
    )
  if opts.fullText.len > 0:
    let fault = textFault(opts.fullText, rev, opts.textEncoding, opts.fixCards)
    if fault.len > 0:
      refuse(fault)
  elif opts.text.len > 38:
    refuse("the textual header holds 38 lines of text, not " & $opts.text.len)
  var f = SegyFile(
    byteOrder: opts.byteOrder,
    format: some(fmt),
    revision: rev,
    extended: initExtendedTextHeader(),
    trailer: initExtendedTextHeader(),
    text: initTextHeader(opts.textEncoding),
  )
  if opts.fullText.len > 0:
    fillFullText(f.text, opts.fullText, rev, opts.fixCards)
  else:
    let lines =
      if opts.text.len > 0:
        opts.text
      else:
        @["WRITTEN BY parseSEG " & PackageVersion]
    for i, line in lines:
      f.text.setCard(i + 1, cardPrefix(i + 1) & line.textCard)
    f.text.setCard(39, revisionCard(rev))
    f.text.setCard(40, endCard())
  f.binary = SegyBinaryHeader(
    formatCode: int16(ord(fmt)),
    segyMajor: rev.major,
    segyMinor: rev.minor,
    traceSorting: opts.traceSorting,
    measurementSystem: opts.measurementSystem,
    sampleInterval: 1000,
    samplesPerTrace: 1,
  )
  if rev.major >= 2:
    f.binary.byteOrderMarker = ByteOrderMarker
    f.binary.maxAddlTraceHeaders = if opts.stationHeader: 2 else: 1
    if opts.stationHeader:
      f.extended.addText("SEG", "Layout", stationLayout, "text/xml")
    f.extended.addEndText()
    f.binary.numExtTextHeaders = int16(f.extended.recordCount)
  f.binary = f.binary.withBinaryOverrides(rev, opts.binaryOverrides)
  result = SeismicWriter(
    s: WriterState(
      kind: skSegy,
      path: path,
      tmp:
        if memory:
          ""
        else:
          createTempFor(path),
      open: true,
      memory: memory,
      segyFresh: true,
      segyStationHeader: opts.stationHeader,
      segyCount: -1,
    )
  )
  try:
    # Validate now (with a placeholder interval); the real writer opens at the first trace.
    discard openSegyWriter(NullSink(name: path), f, initSegyWriteOptions(f))
    result.s.segyFile = f
    result.s.makeSink()
  except CatchableError:
    result.s.discardOutput()
    raise

proc openSeismicWriter*(path: string, opts: SegyOutputOptions): SeismicWriter =
  ## A writer of a new SEG-Y file at `path`, with file headers from `opts`
  ## rather than an input file, for traces built from `TraceKeys`
  ## (`writeTrace(w, keys, samples)`): e.g. a stack of SEG-D or SEG-2 data.
  ## The binary header's sample interval is the first trace's and its count
  ## the largest of the traces written (set by `close`); traces are
  ## variable-length. Rev 2 traces carry Trace
  ## Header Extension 1. Raises `ValueError` for a format the revision lacks
  ## (8-byte and 3-byte formats need Rev 2), a 3-byte format pair-swapped,
  ## a byte order other than big-endian or a station header before Rev 2, or a revision other
  ## than 0, 1, 2.0 or 2.1, or a `fullText` that `checkTextHeader` faults
  ## for length, characters or a header the reader would misread, or a
  ## refused `binaryOverrides` entry (before any file is created); `IOError` when the output cannot be created.
  openNewSegy(path, false, opts)

proc openSeismicWriterBytes*(opts: SegyOutputOptions, name = "memory"): SeismicWriter =
  ## `openSeismicWriter(path, opts)` that collects the new SEG-Y file in memory
  ## instead of a file: `finishBytes` returns its bytes, byte for byte what the file
  ## writer writes, and nothing touches the disk. `name` is the display name in
  ## diagnostics and `path`. The same checks and refusals as the file writer (`ValueError`,
  ## `SegFormatError`), except those about the output file.
  openNewSegy(name, true, opts)

proc openNewSegd(path: string, memory: bool, opts: SegdOutputOptions): SeismicWriter =
  # `openSeismicWriter(path, opts)` and `openSeismicWriterBytes(opts)`; see there.
  let rev = opts.revision
  if rev.major != 3 or rev.minor > 1:
    refuse("SEG-D Rev " & $rev & " cannot be written from keys (3.0 or 3.1)")
  if not opts.format.definedIn(rev):
    refuse("SEG-D format " & $ord(opts.format) & " is not defined in Rev " & $rev)
  let dt = wholeInterval(opts.sampleIntervalUs)
  if dt.isNaN or dt <= 0 or dt != round(dt) or dt > float64(high(uint32)):
    refuse(
      "SegdOutputOptions.sampleIntervalUs must be a whole number of microseconds " &
        "from 1 to " & $high(uint32) & ", not " & $opts.sampleIntervalUs
    )
  if opts.numSamples <= 0 or opts.numSamples > int(high(uint32)):
    refuse("SegdOutputOptions.numSamples must be at least 1, not " & $opts.numSamples)
  let window = dt * float64(opts.numSamples)
  if window > float64(high(uint32)):
    refuse(
      "a window of " & $opts.numSamples & " samples at " & $dt & " µs is " & $window &
        " µs, longer than a SEG-D Rev 3 channel set can hold (" & $high(uint32) &
        " µs)"
    )
  if opts.format == sd8015 and opts.numSamples mod 4 != 0:
    refuse(
      "SEG-D format 8015 holds samples in groups of 4; numSamples is " & $opts.numSamples
    )
  if opts.units notin {cuUnknown, cuMeters, cuFeet}:
    refuse("SEG-D coordinates are in metres or feet, not " & $opts.units)
  if not opts.time.isNaN:
    checkRecordingTime(opts.time, "SegdOutputOptions.time")
  var fixed = opts
  fixed.sampleIntervalUs = dt
  result = SeismicWriter(
    s: WriterState(
      kind: skSegd,
      path: path,
      tmp:
        if memory:
          ""
        else:
          createTempFor(path),
      open: true,
      memory: memory,
      segdFresh: true,
      segdOpts: fixed,
      segdLastRecNo: -1,
      segdRecTime: NaN,
    )
  )
  try:
    result.s.makeSink()
    result.s.segd = openSegdWriter(result.s.sink, SegdWriteOptions())
  except CatchableError:
    result.s.discardOutput()
    raise

proc openSeismicWriter*(path: string, opts: SegdOutputOptions): SeismicWriter =
  ## A writer of a new SEG-D Rev 3 file at `path`, for traces built from
  ## `TraceKeys` (`writeTrace(w, keys, samples)`), grouped into records by
  ## `keys.record`. The sample interval, sample count and sample format come
  ## from `opts`; a record is buffered until a trace with a higher record
  ## number passes validation or until `close`, then written whole. Raises
  ## `ValueError` for a revision other than 3.0 or 3.1, a format that revision
  ## lacks, a sample interval that is not a whole number of microseconds
  ## from 1 to 2^32-1, a sample count
  ## below 1, a window (count times the interval) longer than
  ## 2^32-1 µs, format 8015 with a count that is not a multiple of 4,
  ## coordinate units other than metres, feet or unknown, or a `time` that
  ## is set but not a finite UTC time in 1950-2049; `IOError` when the
  ## output cannot be created.
  openNewSegd(path, false, opts)

proc openSeismicWriterBytes*(opts: SegdOutputOptions, name = "memory"): SeismicWriter =
  ## `openSeismicWriter(path, opts)` that collects the new SEG-D Rev 3 file in memory
  ## instead of a file: `finishBytes` returns its bytes, byte for byte what the file
  ## writer writes, and nothing touches the disk. `name` is the display name in
  ## diagnostics and `path`. The same checks and refusals as the file writer (`ValueError`,
  ## `SegFormatError`), except those about the output file.
  openNewSegd(name, true, opts)

# ----------------------------------------------------------------- SEG-Y --

proc setTraceCount(t: var SegyTrace, n: int) =
  # The trace headers' sample count.
  if not t.setSampleCount(n):
    refuse(
      "a trace of " & $n & " samples needs Trace Header Extension 1 (SEG-Y Rev 2), " &
        "which this trace lacks"
    )

proc setFileCount(b: var SegyBinaryHeader, n: int) =
  # The binary header's samples per trace.
  if not b.setBinarySampleCount(n):
    refuse($n & " samples per trace need SEG-Y Rev 2")

proc loadSegyTrace(src: SeismicFile, trace: int, h: openArray[byte], t: var SegyTrace) =
  # Trace `trace`'s headers from `h` (its header bytes), as the reader
  # gives them.
  let e = src.index.entries[trace]
  let hb = int(e.headerBytes)
  let order = src.index.segy.byteOrder
  t.header = decodeTraceHeader(h.toOpenArray(0, TraceHeaderSize - 1), order)
  t.hasExt1 = hb >= 2 * TraceHeaderSize
  if t.hasExt1:
    t.ext1 = decodeTraceHeaderExt1(
      h.toOpenArray(TraceHeaderSize, 2 * TraceHeaderSize - 1), order
    )
  let extra = max(hb - 2 * TraceHeaderSize, 0)
  t.proprietary.setLen extra
  if extra > 0:
    copyMem(addr t.proprietary[0], addr h[2 * TraceHeaderSize], extra)
  t.numSamples = int(e.numSamples)
  t.offset = e.offset

proc noteCount(s: var WriterState, n: int) =
  # A trace of `n` samples was written.
  s.segyCount = if s.segyCount == -1 or s.segyCount == n: n else: -2
  s.segyMax = max(s.segyMax, n)

proc applyStanzas(s: var WriterState) =
  # The stanzas `addStanza` collected go into the extended header, once: before
  # a final EndText record, which is put back after them, with the binary
  # header's record count (and a set first trace offset) following.
  if s.segyStanzas.len == 0:
    return
  template f(): untyped =
    s.segyFile

  let had = f.extended.recordCount
  let hadEnd = f.extended.hasEndText
  var ext = f.extended.withoutEndText()
  for st in s.segyStanzas:
    let before = ext.stanzas.len
    ext.addStanza(st.company, st.name, st.data, st.contentType, st.binary)
    # What the reader finds must be the stanza as given.
    let want = normalizeStanzaName(st.company & ":" & st.name)
    var found = false
    for k in before ..< ext.stanzas.len:
      let sn = ext.stanzas[k]
      if sn.key == want and sn.isBinary == st.binary and
          (not st.binary or sn.byteCount == st.data.len):
        found = true
    if not found:
      refuse(
        "the stanza " & st.company & ":" & st.name & " does not read back as written"
      )
  if hadEnd:
    ext.addEndText()
  let added = ext.recordCount - had
  f.extended = ext
  if f.binary.numExtTextHeaders >= 0:
    f.binary.numExtTextHeaders = int16(ext.recordCount)
  if f.binary.firstTraceOffset != 0:
    f.binary.firstTraceOffset += uint64(added * TextHeaderSize)
  s.segyStanzas = @[]

proc startSegy(s: var WriterState) =
  s.applyStanzas()
  s.segy =
    openSegyWriter(s.sink, s.segyFile, initSegyWriteOptions(s.segyFile, s.segyLenient))
  s.segyStarted = true

proc overrideSegy(t: var SegyTrace, overrides: openArray[HeaderOverride]) =
  for o in overrides:
    let (blk, field) = splitName(o)
    case blk
    of "trace":
      t.header.setOverride(hbSegyTrace, field, o)
    of "ext1":
      if not t.hasExt1:
        refuse(o.name & ": the trace has no Trace Header Extension 1")
      t.ext1.setOverride(hbSegyExt1, field, o)
    else:
      refuse(o.name & ": SEG-Y trace blocks are trace and ext1")

proc writeSegy[T: SampleType](
    s: var WriterState,
    src: SeismicFile,
    trace: int,
    samples: openArray[T],
    overrides: openArray[HeaderOverride],
    keys: ptr TraceKeys,
    fields: GeometryFields,
): bool =
  # False when a revision change skips the trace (`convertSegy` would): not
  # written, and the caller must not count it.
  result = true
  if s.segyFresh:
    # Its binary header (interval, Ext1 count) is made for traces from keys;
    # a template trace's headers would disagree with it.
    refuse(
      "a writer opened from SegyOutputOptions takes traces from keys " &
        "(writeTrace(w, keys, samples)), not template traces"
    )
  let n = samples.len
  if n == 0:
    refuse("a SEG-Y trace needs at least one sample")
  template t(): untyped =
    s.segyTrace

  s.copyTemplateHeaders(src, trace, TraceHeaderSize)
  if keys != nil:
    s.keysPlan.planKeys(src, trace, keys[], s.hdr, fields)
  loadSegyTrace(src, trace, s.hdr, t)
  if s.segyRevOn:
    t.sampleInterval = readSampleInterval(src.index.segy, t)
    if n != t.numSamples:
      t.numSamples = n
    let fileLoc = Location(file: s.path)
    let traceLoc = Location(file: s.path, trace: trace)
    if not rewriteTrace(s.segyRev, t, s.segyFixed, s.segyRevLog, fileLoc, traceLoc):
      return false
  t.overrideSegy(overrides)
  # Also when the headers do not say what the reader took: a Rev 0 trace
  # may give 0 samples and leave the count to the binary header.
  if n != t.numSamples or (not s.segyFixed and declaredSamples(t) != n):
    t.setTraceCount(n)
  if s.segyFixed:
    if not s.segyStarted:
      s.segyFile.binary.setFileCount(n)
    elif n != s.segyCount:
      refuse(
        "the file has fixed-length traces (binary byte 3503) of " & $s.segyCount &
          " samples; trace " & $trace & " has " & $n
      )
  let fmt = s.segyFile.format.get
  t.samples.setLen n * sampleSize(fmt)
  encodeSamples(fmt, samples, t.samples, s.segyFile.byteOrder)
  t.numSamples = n
  t.index = s.written
  if not s.segyStarted:
    s.startSegy()
  s.segy.writeTrace(t)
  s.noteCount(n)

proc closeSegy(s: var WriterState, log: var DiagLog) =
  if s.segyRevOn:
    finishRevision(s.segyRev, s.segyRevLog, Location(file: s.path))
  if not s.segyStarted:
    s.startSegy()
  s.segy.close()
  log.add s.segy.log
  s.sink.close()
  s.sink = nil
  # The binary header's counts, now known. Same bytes as `convertSegy`.
  var b = s.segyFile.binary
  let bytes = writtenCountBytes(
    b, s.written, s.segyMax, s.segyCount != -1, s.segyNumTraces, s.segyFile.byteOrder
  )
  if bytes.len > 0:
    if s.memory:
      s.mem.patch(s.segyFile.tapeLabel.len + TextHeaderSize, bytes)
      return
    var f: File
    if not open(f, s.tmp, fmReadWriteExisting):
      raise newException(IOError, "cannot reopen " & s.tmp)
    try:
      f.setFilePos(s.segyFile.tapeLabel.len + TextHeaderSize)
      if f.writeBytes(bytes, 0, bytes.len) != bytes.len:
        raise newException(IOError, "cannot write the binary header of " & s.tmp)
    except IOError:
      f.close()
      raise
    closeChecked(f, s.tmp)

# ------------------------------------------------------- SEG-Y from keys --

proc writeSegyKeys[T: SampleType](
    s: var WriterState,
    k: TraceKeys,
    samples: openArray[T],
    overrides: openArray[HeaderOverride],
) =
  let n = samples.len
  if n == 0:
    refuse("a SEG-Y trace needs at least one sample")
  let dt = wholeInterval(k.intervalUs) # 1000.9999999999999 is 1001 (ms × 1000)
  if dt.isNaN or dt <= 0 or dt > 4.0e9:
    refuse("the keys give no usable sample interval (intervalUs " & $dt & ")")
  let rev = s.segyFile.revision
  if rev.major < 2 and dt != round(dt):
    refuse("SEG-Y Rev " & $rev & " holds whole-microsecond intervals, not " & $dt)
  if rev.major < 2 and dt > 65535:
    refuse("SEG-Y Rev " & $rev & " holds intervals up to 65535 µs, not " & $dt)
  if rev.major == 0 and abs(round(k.t0Ms)) > 32767:
    refuse(
      "SEG-Y Rev 0 holds start times of up to ±32767 ms (it has no time scalar), not " &
        $k.t0Ms
    )
  template b(): untyped =
    s.segyFile.binary

  let ext1 = rev.major >= 2 and b.maxAddlTraceHeaders > 0
  if n > int(high(uint16)) and not ext1:
    refuse("a trace of " & $n & " samples needs Trace Header Extension 1 (SEG-Y Rev 2)")
  template t(): untyped =
    s.segyTrace

  t.keysToHeaders(k, n, s.written + 1, rev, ext1)
  if s.segyStationHeader:
    # Keys hold no SEG-D record index, channel set or channel type: 0, -1 and 0, as
    # the SEG-2 conversion writes them.
    t.writeStationHeader(k, 0, -1, 0, s.segyFile.byteOrder)
  t.overrideSegy(overrides)
  if s.segyFixed:
    if not s.segyStarted:
      b.setFileCount(n)
    elif n != s.segyCount:
      refuse(
        "the file has fixed-length traces (binary byte 3503) of " & $s.segyCount &
          " samples; this trace has " & $n
      )
  if s.segyFresh and not s.segyStarted:
    b.setFileCount(n)
    let whole = dt == round(dt) and dt <= 65535
    b.sampleInterval = uint16(if whole: dt else: 0)
    if not whole:
      b.extSampleInterval = dt
  let fmt = s.segyFile.format.get
  t.samples.setLen n * sampleSize(fmt)
  encodeSamples(fmt, samples, t.samples, s.segyFile.byteOrder)
  t.numSamples = n
  t.index = s.written
  if not s.segyStarted:
    s.startSegy()
  s.segy.writeTrace(t)
  s.noteCount(n)

# ----------------------------------------------------------------- SEG-2 --

func seg2Number(v: float64): string =
  # A SEG-2 number string: whole values without a fraction.
  if v == round(v) and abs(v) < 1e15:
    $int64(v)
  else:
    $v

proc seg2Geometry(
    s: var WriterState,
    src: SeismicFile,
    trace: int,
    t: var Seg2Trace,
    k: TraceKeys,
    fields: GeometryFields,
) =
  # The keys' geometry into the trace's strings, where it differs from what
  # they hold: SOURCE_/RECEIVER_LOCATION (x y, and z less DATUM),
  # SOURCE_/RECEIVER_STATION_NUMBER, and LINE_ID when both lines are one.
  let cur = traceKeys(src.index.seg2, t)
  let datum = block:
    let d = t.number("DATUM")
    if d.isSome:
      d.get
    else:
      let fd = src.index.seg2.number("DATUM")
      if fd.isSome: fd.get else: 0.0
  template known(v: float64): bool =
    not v.isNaN

  template same(a, b: float64): bool =
    a == b or (a.isNaN and b.isNaN)

  template noSlot(why: Seg2NoSlot) =
    if s.seg2NoSlot[why] == 0:
      s.seg2NoSlotFirst[why] = trace
    inc s.seg2NoSlot[why]

  template location(key: string, x, y, z, cx, cy, cz: float64, writeXy: bool) =
    let nx = if writeXy and known(x) and known(y): x else: cx
    let ny = if writeXy and known(x) and known(y): y else: cy
    let nz = if fields.elevations and known(z): z else: cz
    if not (same(nx, cx) and same(ny, cy) and same(nz, cz)):
      if known(nx) and known(ny):
        t[key] =
          seg2Number(nx) & " " & seg2Number(ny) &
          (if known(nz): " " & seg2Number(nz - datum) else: "")
      else:
        noSlot(nsZ)

  location(
    "SOURCE_LOCATION", k.srcX, k.srcY, k.srcZ, cur.srcX, cur.srcY, cur.srcZ,
    fields.sourceXy,
  )
  location(
    "RECEIVER_LOCATION", k.rcvX, k.rcvY, k.rcvZ, cur.rcvX, cur.rcvY, cur.rcvZ,
    fields.receiverXy,
  )
  if fields.stations:
    if known(k.srcPoint) and not same(k.srcPoint, cur.srcPoint):
      t["SOURCE_STATION_NUMBER"] = seg2Number(k.srcPoint)
    if known(k.rcvPoint) and not same(k.rcvPoint, cur.rcvPoint):
      t["RECEIVER_STATION_NUMBER"] = seg2Number(k.rcvPoint)
    let line = if known(k.rcvLine): k.rcvLine else: k.srcLine
    if known(line) and not same(line, cur.rcvLine):
      if known(k.srcLine) and known(k.rcvLine) and k.srcLine != k.rcvLine:
        noSlot(nsLine)
      else:
        t["LINE_ID"] = seg2Number(line)

proc writeSeg2[T: SampleType](
    s: var WriterState,
    src: SeismicFile,
    trace: int,
    samples: openArray[T],
    overrides: openArray[HeaderOverride],
    keys: ptr TraceKeys,
    fields: GeometryFields,
) =
  var t = src.seg2Trace(trace)
  if keys != nil:
    s.seg2Geometry(src, trace, t, keys[], fields)
  for o in overrides:
    let (blk, field) = splitName(o)
    if blk != "trace":
      refuse(o.name & ": the SEG-2 trace block is trace (trace.<KEYWORD>)")
    t[field.toUpperAscii] =
      if o.value.kind == fvText:
        o.value.text
      else:
        $o.value
  if s.seg2Format.isSome:
    t.formatCode = uint8(ord(s.seg2Format.get))
  let twos = src.index.codecs[src.index.entries[trace].record].twosComplement8015
  s.seg2.writeTrace(t, samples, twos)

# ------------------------------------------------------------ public API --

proc writeLike[T: SampleType](
    w: var SeismicWriter,
    src: SeismicFile,
    trace: int,
    samples: openArray[T],
    overrides: openArray[HeaderOverride],
    keys: ptr TraceKeys,
    fields: GeometryFields,
) =
  # Trace `trace` of `src` as the template; with `keys`, their geometry
  # written into its headers first.
  if not w.s.open:
    refuse("the writer is closed")
  if src.kind != w.s.kind:
    refuse("the output is " & $w.s.kind & ", " & src.path & " is " & $src.kind)
  if not src.isOpen:
    refuse("the file " & src.path & " is closed")
  discard src.traceEntry(trace) # ValueError out of range
  try:
    case w.s.kind
    of skSegy:
      if not w.s.writeSegy(src, trace, samples, overrides, keys, fields):
        return
    of skSegd:
      w.s.writeSegd(src, trace, samples, overrides, keys, fields)
    of skSeg2:
      w.s.writeSeg2(src, trace, samples, overrides, keys, fields)
    of skUnknown:
      discard
  except IOError:
    # Part of the trace may be in the file: no later `close` may install it.
    w.s.discardOutput()
    raise
  inc w.s.written

proc startSubset*(
    w: var SeismicWriter,
    src: SeismicFile,
    traces: openArray[int],
    patch = SubsetPatch(),
) =
  ## Starts a SEG-D output record made of some of the traces of one record of
  ## `src`, a file of the writer's standard (normally `like`): the next
  ## `writeTrace(w, src, trace, samples)` calls must name `traces` in this
  ## order, one per trace. The record ends when the next `startSubset`, a
  ## trace that starts a record of a whole-record write, or `close` comes
  ## (`ValueError` when traces of the list are missing). The same source trace
  ## may start any number of output records.
  ## A record is written from one open of its file: the same path opened again is another source.
  ##
  ## The record keeps the source record's headers (the extended header too)
  ## and each kept trace its own header and extension bytes, except what the
  ## subset changes: each channel set's channel count (0 for a set with no
  ## kept trace, which keeps its descriptor); in Rev 2 the skew bytes, which
  ## are rebuilt from the kept channels (each keeps its own byte) with as
  ## many skew blocks as the longest scan type needs; the new sample count
  ## and, for a set without Timestamps, its corresponding end time; the
  ## record length (the longest trace length or end time over the sets that
  ## have traces, recomputed when a count changes or a set empties);
  ## the trace header sample counts of traces written with a new count; and,
  ## in Rev 3, the General Header #3 sizes. The traces of one channel set
  ## share one count; sets may differ. Otherwise the SEG-D rules of
  ## `writeTrace` hold.
  ##
  ## `patch` gives the record its own identity: file number, time and header
  ## fields (`SubsetPatch`). In Rev 3 a new time sets each Timestamp to that
  ## time plus the channel set's start. `writeTrace` refuses a new record
  ## time when a kept trace in a set starting at zero states its own shot in
  ## the input headers, when the Timestamps of kept traces written without
  ## the override below belong to different shots, or when the Rev 3 record
  ## is in relative time (`SubsetPatch.time`). The override
  ## `timestamp.timeZeroOfData` (GPS microseconds, as stored) of a `writeTrace`
  ## sets the trace's Timestamp when the trace has one, after the patch, and
  ## leaves its source time. A missing Timestamp or a zero override raises
  ## `ValueError`, as does a value that does not fit or an unknown field name.
  ##
  ## Nothing of a record is written before it ends. If the first `writeTrace`
  ## uses a different open of the listed path, it raises `ValueError` and
  ## keeps the list pending. Write the listed traces from the original open,
  ## replace the list with `startSubset`, or clear it with `abandonRecord`.
  ## If the first trace starts the record and then fails validation, the
  ## writer drops the record. Retry a refused later trace or drop the
  ## record with `abandonRecord`.
  ##
  ## Raises `ValueError` for a closed writer, a writer or file of another
  ## standard, a SEG-D file from keys, an empty list, an index outside `src`
  ## or in different records, indexes that do not ascend strictly, a record in
  ## Rev 3 extended recording mode (it keeps the record length at 0), an
  ## incomplete record in progress, or a pending list without the same-path
  ## refusal above. `writeTrace` raises `ValueError` for a sample count the
  ## channel set's traces do not share or the revision cannot hold (Rev 2
  ## end times are multiples of 2 ms).
  if not w.s.open:
    refuse("the writer is closed")
  if src.kind != w.s.kind or w.s.kind != skSegd:
    refuse("a subset needs a SEG-D writer and a SEG-D file")
  if w.s.segdFresh:
    refuse("a writer opened from SegdOutputOptions takes traces from keys, not subsets")
  if not src.isOpen:
    refuse("the file " & src.path & " is closed")
  if w.s.subset.len > 0 and not w.s.subRelist:
    refuse(
      "the subset listed for " & w.s.subPath & " has no trace written yet (write " &
        "its traces, or abandonRecord)"
    )
  if traces.len == 0:
    refuse("a subset needs at least one trace")
  let rec = src.traceEntry(traces[0]).record
  for i in 0 ..< traces.len:
    if src.traceEntry(traces[i]).record != rec:
      refuse("trace " & $traces[i] & " is outside the record of trace " & $traces[0])
    if i > 0 and traces[i] <= traces[i - 1]:
      refuse(
        "the subset's traces must ascend: " & $traces[i] & " follows " & $traces[i - 1]
      )
  let head = src.index.segdRecords[int(rec)]
  if head.isRev3 and head.gh3.extendedRecordingMode == 1:
    refuse(
      segdRec(int(rec), src.path) & " is in extended recording mode, which keeps " &
        "the record length at 0: it cannot be written from a subset"
    )
  var probe = head
  probe.applyRecordPatch(patch)
    # ValueError for a patch that does not fit, before any change
  w.s.finishRecord()
  w.s.subPatch = patch
  w.s.subset = @traces
  w.s.subPath = src.path
  w.s.subOpen = src.openId
  w.s.subRelist = false

proc useVendorMaps*(w: var SeismicWriter, reg: VendorRegistry) =
  ## Sets the vendor header maps that `vendor.<field>` overrides of a SEG-D
  ## trace (`HeaderOverride`) use, replacing any set before. The field is
  ## written into the first of the copied trace's extension blocks (Rev 2:
  ## extension numbers 2 and up; Rev 3: every block type, a Position triple as
  ## one block) where the map decodes it, as `setVendorField` does, with the
  ## output record's headers (a subset's patch applied) as the context of
  ## `(when (record ...))`. A value that does not fit the field is refused, not
  ## tried in a later block. A map set after the writer opened serves every
  ## later trace; the registry is copied. Raises `ValueError` for a closed
  ## writer, a SEG-Y or SEG-2 one, or one opened from `SegdOutputOptions`.
  ## With no maps set, or for a field that is unknown or does not apply to the
  ## trace, `writeTrace` raises `ValueError` and writes nothing of it.
  if not w.s.open:
    refuse("the writer is closed")
  if w.s.kind != skSegd or w.s.segdFresh:
    refuse(
      "vendor maps serve a SEG-D writer opened like a SEG-D file " &
        "(openSeismicWriter(path, like = f))"
    )
  w.s.vendor = reg
  w.s.vctxKey = ""
  w.s.vctx = VendorContext()

proc abandonRecord*(w: var SeismicWriter) =
  ## Drops the buffered SEG-D record or the pending `startSubset` list.
  ## Removes the dropped traces from `len`. A writer from keys also drops the
  ## buffered record number and its pending elevation warning count. The next
  ## number can be the dropped one or any number above the last one written.
  ## A joined SEG-D writer's closing diagnostics count traces passed to
  ## `writeTrace` with keys, including traces later refused or abandoned.
  ## A trace refused for its index, or on a closed file or writer, is not
  ## counted.
  ## Does nothing for an open SEG-Y or SEG-2 writer. Raises `ValueError`
  ## for a closed writer.
  if not w.s.open:
    refuse("the writer is closed")
  w.s.dropRecord()

proc writeTrace*[T: SampleType](
    w: var SeismicWriter,
    src: SeismicFile,
    trace: int,
    samples: openArray[T],
    overrides: openArray[HeaderOverride] = [],
) =
  ## Writes trace `trace` of `src` with its headers and `samples`, encoded
  ## in the output's format. Headers are unchanged except what the new
  ## samples change. SEG-Y and SEG-2 traces may change sample count (a
  ## fixed-length SEG-Y file needs one count) and come in any order. SEG-D
  ## records are written whole, each one's traces in input order: a record
  ## ends when a trace of another record arrives, or on `close` (`ValueError`
  ## when incomplete), and its traces share the first trace's sample count,
  ## unless written with their own source counts; the record length, channel
  ## set end times and trace header extension counts follow. A count of 0,
  ## or a SEG-D 8015 count that is not a multiple of 4, is refused. `src`
  ## is a file of the output's standard, normally
  ## `like`, and must be open.
  ## A SEG-Y trace needs at least one sample. Empty `samples` raise
  ## `ValueError` and leave the writer usable with the same `len`.
  ## A record is written from one open of its file: the same path opened again is another source.
  ## Raises `ValueError` for a closed writer or
  ## file, another standard, a trace out of range, a sample count the
  ## output cannot take, a broken SEG-D rule, or a SEG-Y writer opened from
  ## `SegyOutputOptions` (it takes traces from keys) (nothing is written then);
  ## `SegFormatError` for a value the format cannot hold or output the
  ## writer refuses; `IOError` on a write failure, which discards the
  ## output and closes the writer.
  ##
  ## `overrides` change header fields of the written trace (trace `trace`
  ## is then a template): e.g. a stacked trace written with a source trace's
  ## headers and its own CDP, fold, offset and coordinates. Fields that size
  ## the file (sample counts, channel set references, ...) cannot be
  ## overridden; an unknown field, a value that does not fit it or a missing
  ## block raises `ValueError` and nothing is written. SEG-D also refuses
  ## zero for `timestamp.timeZeroOfData` in whole records and subsets. A `segyRevision`
  ## whose target cannot hold this trace's count or interval skips it (see
  ## `openSeismicWriter`): nothing is written, and `len` does not count it.
  w.writeLike(src, trace, samples, overrides, nil, GeometryFields())

proc writeTrace*[T: SampleType](
    w: var SeismicWriter,
    src: SeismicFile,
    trace: int,
    x: Tensor[T],
    row: int,
    count = -1,
    overrides: openArray[HeaderOverride] = [],
) =
  ## `writeTrace` with the first `count` values of row `row` of a
  ## row-major `[traces, samples]` tensor (e.g. from `readTraces`); -1
  ## takes as many as the input trace has. Raises `ValueError` also for
  ## another tensor shape, a row outside it or a row too short.
  if x.rank != 2 or not x.is_C_contiguous:
    refuse("need a row-major [traces, samples] tensor")
  if row notin 0 ..< x.shape[0]:
    refuse("row " & $row & " is outside the tensor")
  let n =
    if count >= 0:
      count
    else:
      int(src.traceEntry(trace).numSamples)
  if n > x.shape[1]:
    refuse($n & " samples were asked for, the tensor rows hold " & $x.shape[1])
  let p = rowPtr(x, row)
  w.writeTrace(src, trace, p.toOpenArray(0, n - 1), overrides)

proc writeTrace*[T: SampleType](
    w: var SeismicWriter,
    src: SeismicFile,
    trace: int,
    samples: openArray[T],
    keys: TraceKeys,
    overrides: openArray[HeaderOverride] = [],
    fields = GeometryFields(),
) =
  ## `writeTrace` like trace `trace` of `src`, with the geometry of `keys`
  ## written into its headers: the template trace's headers, then the
  ## values of `keys` that differ from what they hold (NaN keys leave their
  ## fields alone), then `overrides`. For processed traces whose keys were
  ## joined (`applySurvey`) or edited in memory: the mapped headers do not
  ## hold those. The values and their slots are write-back's
  ## (`writeGeometry`, `GeometryFields` selects them):
  ##
  ## - SEG-Y through the layout: source and receiver X/Y, elevations,
  ##   midpoint, offset, source point, stations where a Layout stanza names
  ##   them, with the coordinate scalar chosen per trace;
  ## - SEG-D: THE#1's receiver line, point and index; Rev 3 also the
  ##   receiver's and the source's Position blocks and the Source
  ##   Description block, where the trace header extensions hold them;
  ## - SEG-2: `SOURCE_LOCATION` and `RECEIVER_LOCATION` (x y, and z less
  ##   `DATUM`), `SOURCE_STATION_NUMBER`, `RECEIVER_STATION_NUMBER`, and
  ##   `LINE_ID` when the source and receiver lines are one.
  ##
  ## A value with no slot in the trace, or too large for its slot, is not
  ## written; `close`'s log reports each kind once, with a count (values
  ## that do not fit are errors there). Otherwise as `writeTrace(w, src,
  ## trace, samples, overrides)`, and the same exceptions.
  w.writeLike(src, trace, samples, overrides, addr keys, fields)

proc writeTrace*[T: SampleType](
    w: var SeismicWriter,
    src: SeismicFile,
    trace: int,
    x: Tensor[T],
    row: int,
    keys: TraceKeys,
    count = -1,
    overrides: openArray[HeaderOverride] = [],
    fields = GeometryFields(),
) =
  ## The keys form of `writeTrace` with the first `count` values of row
  ## `row` of a row-major `[traces, samples]` tensor (-1: as many as the
  ## input trace has).
  if x.rank != 2 or not x.is_C_contiguous:
    refuse("need a row-major [traces, samples] tensor")
  if row notin 0 ..< x.shape[0]:
    refuse("row " & $row & " is outside the tensor")
  let n =
    if count >= 0:
      count
    else:
      int(src.traceEntry(trace).numSamples)
  if n > x.shape[1]:
    refuse($n & " samples were asked for, the tensor rows hold " & $x.shape[1])
  let p = rowPtr(x, row)
  w.writeLike(src, trace, p.toOpenArray(0, n - 1), overrides, addr keys, fields)

proc writeTrace*[T: SampleType](
    w: var SeismicWriter,
    keys: TraceKeys,
    samples: openArray[T],
    overrides: openArray[HeaderOverride] = [],
    channelType: SegdChannelType = sctSeismic,
    orientation: Option[TraceOrientation] = none(TraceOrientation),
    externalHeader: openArray[byte] = [],
) =
  ## Writes a trace whose headers are built from `keys` (no template
  ## trace), with `samples`, then `overrides` applied: a stacked or derived
  ## trace of any input standard. The output is SEG-Y (from
  ## `openSeismicWriter(path, SegyOutputOptions)`, or `like` a SEG-Y file)
  ## or SEG-D Rev 3 (from `SegdOutputOptions`). `channelType` is the SEG-D
  ## channel type (`sctSeismic` when omitted); a SEG-Y writer ignores it.
  ## The SEG-Y fields are those of the standard layout, which `openSeismic`
  ## reads back into the same keys (`record`, `channel`, `ensemble`,
  ## `offset`, `srcPoint`, coordinates, elevations and midpoint, `t0Ms`,
  ## `intervalUs`, `time` (as the shot time for `toFirstSample` keys), and
  ## from Rev 1 `inline` and `crossline`):
  ##
  ## - NaN keys leave their fields 0 (read back as NaN for coordinates,
  ##   points and channels, as 0 for elevations, the record, the ensemble
  ##   and the offset; a point at exactly (0, 0) reads back NaN); values
  ##   are rounded where the field is an integer, coordinates and
  ##   elevations get the finest scalar that fits (Rev 2: also unscaled in
  ##   Trace Header Extension 1, with the offset, record, ensemble, a
  ##   fractional interval and the time's nanoseconds); `t0Ms` gets a time
  ##   scalar chosen for precision;
  ## - Rev 0 has fewer fields: `t0Ms` is a whole ms (rounded) in an int16, a
  ##   fractional source point is rounded, and the midpoint, `inline` and
  ##   `crossline` are not written (bytes 181-240 are unassigned there; the
  ##   midpoint reads back as halfway between source and receiver);
  ## - the trace identification code is `traceCode` when non-zero and
  ##   `status` is the status the code has in the output's revision (so a
  ##   known status changed in the keys wins), or is `tsUnknown`, which says
  ##   nothing: the code is written as given, also one the revision does not
  ##   define (the file then reads back that code's status in its revision:
  ##   code 1 with `tsUnknown` reads back `tsLive`), or is `tsAuxiliary` with
  ##   a code the revision leaves to optional use. Keys read from a SEG-Y file
  ##   (`traceCodeRev`) do not carry an unknown code over into a revision that
  ##   gives that number a meaning (Rev 0 code 12 is not Rev 1's vertical
  ##   geophone): it is written as 0. Otherwise the code is 1 (live), 2
  ##   (dead) or 0 (unknown; also auxiliary, which SEG-Y has no general code
  ##   for). `component` is not written as a code: outside SEG-Y it is a
  ##   group index or sensor type;
  ## - `time` is UTC (basis 4), with the known delay subtracted for `toFirstSample` keys;
  ## - an `intervalUs` within 1e-9 of a whole number is that number (1001 µs
  ##   kept as 1.001 ms and multiplied back is 1000.9999999999999).
  ##
  ## With `SegyOutputOptions.stationHeader` in Rev 2, the file preserves
  ## `srcLine`, `srcPoint`, `srcIndex`, `rcvLine`, `rcvPoint` and `rcvIndex`.
  ## With the option off, the source point uses the standard field. The two
  ## lines, the receiver point and both indices are lost.
  ##
  ## A file `like` an input whose Layout stanza moves these fields reads
  ## them elsewhere: write from keys into `SegyOutputOptions` files. For a
  ## `like` file whose Layout describes `PSEGD001`, writing from keys alone
  ## keeps the stanza and loses the station extension and its stations.
  ## Pass a template trace and the keys to keep both.
  ##
  ## For SEG-Y, raises `ValueError` for a closed writer, keys without a positive
  ## interval, a fractional interval or one over 65535 µs before Rev 2, a
  ## `t0Ms` beyond ±32767 ms in Rev 0, empty `samples`, a count the output
  ## cannot take, or a bad override (nothing is written then). Empty samples
  ## leave the writer usable with the same `len`.
  ##
  ## SEG-D Rev 3 (a writer from `SegdOutputOptions`) groups traces into
  ## records by `keys.record` (the file number), in the order written, and
  ## writes a record when a trace with a higher number passes validation
  ## or on `close`. The next number must be at least the number of the
  ## buffered record. When none is buffered, the next number must be above
  ## the last one written, if any. The first can be any whole number from
  ## 0 to 16777215, inclusive.
  ## When a trace fails validation, the writer retains its state.
  ## One channel set per channel type in a record,
  ## in the order that type first appears; every trace of a set has
  ## `numSamples` samples and the options' interval (a keys `intervalUs`
  ## that differs is refused, a NaN one is left to the options). `channel`
  ## is the trace number (NaN assigns the lowest number the channel set has
  ## not used).
  ## Receiver line and point go in Trace Header Extension #1. With
  ## `receiverGather` false (the default), source line and point go in one
  ## Source Description block in the general header (one source per record;
  ## a trace that names none inherits it on read). With `receiverGather`
  ## true, the record is one receiver: every trace's receiver line, point,
  ## index and coordinates must agree, or this raises `ValueError` naming
  ## that trace's channel. Each trace's source is a Source Description
  ## block (0x1F) in its own header extensions, which is where the reader
  ## and other software take a per-trace source. A Position block for the
  ## source's coordinates follows any Additional Source Info. All traces
  ## of the set have the descriptor's extension count. Missing stations
  ## use 0/0 and missing positions use an invalid position block when
  ## another trace in the set has one. The file keeps write order.
  ## An unset depth index (`depthIndex` 0) is written, and reads back, as 1
  ## (the standard forbids 0; 1 is the shallowest). The source description's
  ## depth index, which the keys do not carry, is written as 1. A reshoot
  ## index of 0 is the first recording, and a point index of 0 is allowed
  ## (not recorded, or a VSP extension of the depth index), so those are
  ## written as given.
  ## Source and receiver coordinates and elevations go in Position blocks
  ## (a shot gather: the general header for the source, the trace extensions
  ## for a receiver; a receiver gather: both in the trace extensions, the
  ## receiver's before the source description). A channel set that has any
  ## receiver position gives every trace of the set one, invalid where the
  ## coordinates are missing. A station of 0/0,
  ## or NaN, reads back NaN. A NaN `t0Ms` reads back 0, and `component` 0
  ## reads back as the `sensorType` value. An elevation with no X/Y is not
  ## written; `close` warns once for the file. `status` of `tsDead` sets the
  ## trace edit flag
  ## (byte 12 = 1) on a seismic or EM channel and reads back `tsDead`;
  ## `tsLive` reads back `tsLive`. `tsUnknown` is stored as a live trace
  ## (trace edit 0), on purpose: SEG-D has no unknown status for a seismic
  ## channel, so `tsUnknown` reads back `tsLive`. An auxiliary channel type
  ## reads back as `tsAuxiliary` (including `tsUnknown`, and `tsAuxiliary`
  ## itself), so `tsLive` or `tsDead` with one is refused, as is
  ## `tsAuxiliary` with seismic or EM. The record's clock comes from the first
  ## trace's `keys.time` when set, otherwise `SegdOutputOptions.time`. A record
  ## with neither is refused. The writer uses exact clocks from the keys when
  ## available and rounds caller clocks to UTC microseconds. Time zero is the
  ## first trace's sample 0 minus its delay, with a NaN `t0Ms` treated as 0.
  ## General Header #1 stores its date and whole second, and General Header #3
  ## stores its timestamp. An undated trace, or a trace with only a float
  ## clock equal to the first trace's, starts at that zero plus its set's delay.
  ## If every trace starts at record time zero plus its channel set's start
  ## to the microsecond, the writer omits Timestamp blocks (0x42). Then
  ## `time` reads back as record time zero (`toRecordTimeZero`). Otherwise,
  ## or with a `timestamp.timeZeroOfData` override (GPS microseconds; zero
  ## means not set and is refused), every trace has a Timestamp and `time`
  ## reads back as the first sample (`toFirstSample`). Then both channel
  ## set times are zero. Each trace has a Source Description followed by
  ## Additional Source Info giving sample 0 minus the delay, even without
  ## a source station. An override must leave the shot time in int64 range.
  ## `orientation` (`some` of a `TraceOrientation`, or none) writes one
  ## Orientation header (0x60) last in that trace's extensions. Its
  ## timestamp uses `orientation.time` rounded to whole UTC microseconds
  ## when set, otherwise the trace's shot time. A trace given none gets
  ## no Orientation block. Every trace of a channel set must be given an
  ## orientation, or none of them: a mix is refused, and the message names
  ## the channel set and the first trace without one (a filler block would
  ## be a fake attitude). Metres or feet are
  ## written as a P1/11 axis record when `crsText` is empty, which
  ## `summary.coordinateUnits` reads; a caller-supplied `crsText` is written
  ## in 0x55 blocks as given. Raises `ValueError` for a closed writer, a
  ## SEG-D writer not opened from `SegdOutputOptions`, a SEG-2 writer, a
  ## record number below the buffered record's or at or below the last one
  ## written when no record is buffered, a sample count other than the options',
  ## a start time that differs inside a channel set, a second source in a
  ## shot record (`receiverGather` false), a receiver that differs inside a
  ## receiver-gather record (the message names the trace's channel), a
  ## station with only a line or only a point, a channel number
  ## used twice in its channel set, a window whose end does not fit the
  ## set's end time, an infinite coordinate or elevation, coordinates with
  ## units unknown and no `crsText`, a record with no recording time, a
  ## recording time outside 1950-2049, a bad override, a NaN or infinite
  ## rotation (the message names the value), `rotationNorthApplied` without
  ## `rotationApplied`, a channel set that mixes traces with and without an
  ## orientation, an orientation time that is not finite or does not
  ## fit a SEG-D timestamp, or an orientation passed to a writer that is not
  ## SEG-D Rev 3 (nothing of that trace is written then); `SegFormatError` for a value
  ## the format cannot hold; `IOError` on a write failure, which discards
  ## the output and closes the writer.
  ##
  ## `externalHeader` (SEG-D Rev 3 from `SegdOutputOptions` only;
  ## `ValueError` for another writer): the record's external header, set by
  ## the record's first trace (whole 32-byte blocks, at most 0xFFFFFF of
  ## them; the reader holds 256 MiB of header areas by default). A later
  ## trace of the record passes nothing or the same bytes, else
  ## `ValueError`. Empty (the default) adds none.
  if not w.s.open:
    refuse("the writer is closed")
  if externalHeader.len > 0 and not w.s.segdFresh:
    refuse(
      "an external header is written only to SEG-D Rev 3 (openSeismicWriter with " &
        "SegdOutputOptions)"
    )
  if w.s.segdFresh:
    try:
      w.s.writeSegdKeys(
        keys, samples, overrides, channelType, orientation, externalHeader
      )
    except IOError:
      w.s.discardOutput()
      raise
    inc w.s.written
    return
  if orientation.isSome:
    refuse(
      "an orientation is written only to SEG-D Rev 3 (openSeismicWriter with " &
        "SegdOutputOptions)"
    )
  if w.s.kind != skSegy:
    refuse(
      "traces from keys are written to SEG-Y, or to SEG-D opened from " &
        "SegdOutputOptions; the output is " & $w.s.kind
    )
  try:
    w.s.writeSegyKeys(keys, samples, overrides)
  except IOError:
    w.s.discardOutput() # as above: the file may be torn
    raise
  inc w.s.written

# ------------------------------------------------------------ SEG-Y stanzas --

proc checkStanzaName(what, v: string) =
  if v.len == 0:
    refuse("the stanza's " & what & " is empty")
  for c in v:
    if c notin {' ' .. '~'} or c in {':', '(', ')'}:
      refuse(
        "the stanza's " & what & " \"" & v & "\" holds a character that a stanza header " &
          "cannot carry (only printable ASCII without ':', '(' and ')')"
      )

proc addSegyStanza(
    w: var SeismicWriter,
    company, name: string,
    data: openArray[byte],
    contentType: string,
    binary: bool,
) =
  if not w.s.open:
    refuse("the writer is closed")
  if w.s.kind != skSegy:
    refuse(
      "stanzas are written to SEG-Y extended textual headers; the output is " & $w.s.kind
    )
  if w.s.segyStarted or w.s.written > 0:
    refuse("a stanza is added before the first trace (the headers are already written)")
  template f(): untyped =
    w.s.segyFile

  if f.revision.major == 0:
    refuse("SEG-Y Rev 0 has no extended textual header, so no stanzas (Rev 1 or later)")
  checkStanzaName("company", company)
  checkStanzaName("name", name)
  let want = normalizeStanzaName(company & ":" & name)
  if want == "SEG:ENDTEXT":
    refuse(
      "((SEG:EndText)) ends the extended textual header and is written by the " &
        "writer itself; it cannot be added as a stanza"
    )
  if w.s.segyStationHeader and want == "SEG:LAYOUT":
    refuse(
      "stationHeader writes the ((SEG:Layout)) stanza itself; another one would " &
        "replace it (the last one counts), so that the stations would not be read"
    )
  if contentType.len > 0:
    checkStanzaName("content type", contentType.replace("/", "-"))
  if binary and data.len > 999_999_999_999_999:
    refuse("the stanza is too long")
  let base = f.extended
  if not base.isComplete:
    refuse(
      "the extended textual header was only indexed, not held in memory; a stanza " &
        "cannot be added to it"
    )
  if w.s.segyStanzas.len == 0 and (base.inBinaryStanza or base.inUserDataChain):
    refuse(
      "the extended textual header ends inside an unfinished stanza; a stanza cannot " &
        "follow it"
    )
  let records =
    base.recordCount + w.s.segyStanzaRecords +
    stanzaRecordCount(company, name, data.len, contentType, binary)
  if records > int(high(int16)):
    refuse(
      "the extended textual header would hold " & $records & " records; the binary " &
        "header's count holds up to " & $high(int16)
    )
  # The stanza read on its own is the stanza as given (its data may hold a stanza
  # header at a line start that would end it early).
  var scratch = initExtendedTextHeader()
  scratch.addStanza(company, name, data, contentType, binary)
  var found = false
  for st in scratch.stanzas:
    if st.key == want and st.isBinary == binary and
        (not binary or st.byteCount == data.len):
      found = true
  if not found:
    refuse(
      "the stanza " & company & ":" & name & " would not read back as written " &
        "(its data may hold a stanza header at a line start)"
    )
  w.s.segyStanzaRecords +=
    stanzaRecordCount(company, name, data.len, contentType, binary)
  w.s.segyStanzas.add PendingStanza(
    company: company, name: name, contentType: contentType, data: @data, binary: binary
  )

proc addStanza*(
    w: var SeismicWriter,
    company, name: string,
    data: openArray[byte],
    contentType = "application/octet-stream",
) =
  ## Adds a binary stanza `((company:name:contentType:length))` and `data` to the
  ## SEG-Y file's extended textual header, as `ExtendedTextHeader.addStanza` writes it
  ## and `openSeismic` reads it (`index.segy.extended.stanzas`, and a vendor map's
  ## `stanza` target). It starts a record of its own and is padded with NULs to whole
  ## 3200-byte records; the binary header's extended-record count (and, when it was
  ## set, the first trace offset) are updated. Call it any number of times before the
  ## first trace; the stanzas come in call order, ahead of the `((SEG:EndText))`
  ## record that Rev 2 files end with. Names are matched without case or spaces, as
  ## the standard says. Works for a writer of a file and of bytes, from
  ## `SegyOutputOptions` or `like` a SEG-Y file (whose own extended header comes first).
  ## Raises `ValueError` after the first trace, for a writer of another standard (SEG-D,
  ## SEG-2), for SEG-Y Rev 0 (no extended textual header), for an empty `company` or
  ## `name` or one with a character a stanza header cannot carry (`:`, `(`, `)`,
  ## non-printable), for the `((SEG:EndText))` stanza under any spelling the reader matches
  ## (it ends the header and the writer writes it), for a `like` file whose extended header was only indexed, for more
  ## than 32767 records, and when the stanza would not read back as written.
  ## With `SegyOutputOptions.stationHeader`, also raises `ValueError` for
  ## `((SEG:Layout))` under any spelling the reader matches, since
  ## `stationHeader` writes that stanza itself and another one would replace
  ## it (the last one counts), so that the stations would not be read.
  ## Each call costs its own size: the stanzas are kept and put into the header once, at the
  ## first trace (or `finishBytes`/`close`), so thousands of them are cheap.
  w.addSegyStanza(company, name, data, contentType, true)

proc addTextStanza*(
    w: var SeismicWriter, company, name, text: string, contentType = "text/plain"
) =
  ## `addStanza` for a text stanza `((company:name:contentType))` followed by `text`
  ## (ASCII; padded with blanks to whole records). The reader gives it no byte count
  ## (`isBinary` false). The same rules and refusals.
  w.addSegyStanza(company, name, encodeText(text, teAscii), contentType, false)

proc dropRecordCaches(s: var WriterState) =
  # What was worked out for a source record is not kept past the writer's end.
  s.chIdx = @[]
  s.vctx = VendorContext()
  s.vctxKey = ""

proc finishWork(w: var SeismicWriter, log: var DiagLog) =
  # What `close` and `finishBytes` share: everything up to the last byte
  # going to the sink; a raise discards the output.
  w.s.dropRecordCaches()
  try:
    case w.s.kind
    of skSegy:
      w.s.closeSegy(log)
    of skSegd:
      w.s.closeSegd(log)
    of skSeg2:
      w.s.seg2.close()
      log.add w.s.seg2.log
    of skUnknown:
      discard
    # Traces written with keys: the values that had no slot or did not fit.
    log.add w.s.keysPlan.finishKeys()
    for why in Seg2NoSlot:
      if w.s.seg2NoSlot[why] > 0:
        log.report(
          sevWarning,
          dcValidation,
          "not written: " & $why & ", in " & $w.s.seg2NoSlot[why] &
            " traces (the first is trace " & $w.s.seg2NoSlotFirst[why] & ")",
          loc = Location(file: w.s.path),
        )
  except CatchableError:
    w.s.discardOutput()
    raise
  w.s.open = false

proc close*(w: var SeismicWriter): DiagLog =
  ## Finishes the output: ends the SEG-D record in progress, writes the
  ## SEG-Y trailer and final counts or the SEG-2 trace pointers, and renames
  ## the temporary file to the output path. Returns the writer's
  ## diagnostics: warnings only, since every failure raises and discards
  ## the output (`ValueError` for an incomplete SEG-D record, a SEG-D file
  ## from keys with no traces,
  ## `SegFormatError` for output the writer refuses, e.g. a SEG-2 file
  ## without traces, `IOError` when the last bytes cannot be written or the
  ## file cannot be moved into place). Raises `ValueError` when already
  ## closed, or for a writer of bytes (`finishBytes` finishes that one).
  if not w.s.open:
    refuse("the writer is closed")
  if w.s.memory:
    refuse("a writer of bytes is finished with finishBytes, not close")
  w.finishWork(result)
  var moved: DiagLog
  finishOutput(w.s.tmp, w.s.path, keep = true, moved) # removes what it cannot move
  w.s.tmp = ""
  for d in moved:
    if d.severity == sevFatal:
      raise newException(IOError, d.msg & ": " & w.s.path)

proc finishBytes*(w: var SeismicWriter, log: var DiagLog): seq[byte] =
  ## Finishes a writer made by `openSeismicWriterBytes` and returns the bytes
  ## of the file, moved out of the writer (no copy). Does what `close` does
  ## except the move into place: ends the SEG-D record in progress, writes
  ## the SEG-Y trailer, and patches the counts known at the end into the
  ## buffer as a file is patched, so the bytes equal what the file writer
  ## writes for the same traces. The writer's diagnostics (warnings only,
  ## see `close`) are added to `log`. Raises as `close` does (`ValueError`
  ## for an incomplete SEG-D record or a SEG-D file with no traces,
  ## `SegFormatError`), and `ValueError` for a writer opened on a path or
  ## already finished; a raise discards the output.
  if not w.s.open:
    refuse("the writer is closed")
  if not w.s.memory:
    refuse("a writer of a file is finished with close, not finishBytes")
  w.finishWork(log)
  result = w.s.mem.takeBytes()
  w.s.mem = nil

proc finishBytes*(w: var SeismicWriter): seq[byte] =
  ## `finishBytes(w, log)` without the diagnostics: they are warnings only
  ## (values that had no slot in the headers), which this drops.
  var log: DiagLog
  w.finishBytes(log)
