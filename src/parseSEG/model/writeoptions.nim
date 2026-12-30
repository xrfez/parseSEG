## What a caller tells a writer (`openSeismicWriter`, `startSubset`, `writeTrace`):
## the options of a file not modelled on an input, the header fields to change, and
## a trace's channel type and orientation.

import ../common/endians
import ../segy/[binheader, textheader]
import ../segd/reader as segdreader
import ../convert
import ./fieldvalues
from ./summary import CoordinateUnits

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
      ## Rev 3 traces that keep the Timestamp made from `time` must belong to
      ## one shot: `writeTrace` compares each input Timestamp, minus its channel
      ## set's start, with that of the first such trace of the record, and
      ## raises `ValueError` naming both traces and the difference in
      ## microseconds. No bytes of the record are written. To give traces of
      ## several segments one record time, override `timestamp.timeZeroOfData`
      ## in the `writeTrace` of each: such a trace is not compared, nor is one
      ## without a Timestamp.
      ##
      ## A Rev 3 record in relative time (General Header #3, `relativeTimeMode`
      ## 1) takes no new time: the first `writeTrace` of the subset raises
      ## `ValueError` naming the record, and leaves no record.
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
      ## Defaults to Rev 2.1. For sharing, set `SegyRevision(major: 1)`. See
      ## [reader compatibility](https://github.com/xrfez/parseSEG/blob/devel/docs/support.md).
    byteOrder*: ByteOrder = boBig ## Little-endian and pair-swapped need Rev 2.
    format*: SegyTargetFormat = st5
      ## The sample format; `stKeep` means 5 (IEEE float32).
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
    traceSorting*: int16 = 0
      ## Binary 3229-3230: 1 as recorded, 2 CDP ensembles, 4 stack, ...
    measurementSystem*: int16 = 0 ## Binary 3255-3256: 1 metres, 2 feet, 0 unknown.
    binaryOverrides*: seq[HeaderOverride]
      ## Further binary file header fields by name, `binary.<field>` (see
      ## `HeaderOverride`; e.g. `binary.jobId`, `binary.sweepLength`), applied after
      ## `traceSorting` and `measurementSystem` (which they replace) and written
      ## exactly. Refused (`ValueError`, before any file is created): fields that size
      ## the file or that the writer sets from the data or the revision, an unknown
      ## field, a value outside the field's range and a field the revision lacks.
    stationHeader*: bool = false
      ## Writes stations, sensor type and component in the `PSEGD001` trace
      ## extension, with a `((SEG:Layout))` stanza describing the fields.
      ## `traceKeys` then reads back the source and receiver line, point and index.
      ## Switch it on when the traces come from SEG-D (or keys with lines and
      ## points) and the file is to be joined to survey files again, or its
      ## stations read back.
      ## Raises `ValueError` when opened below Rev 2 or when a second Layout
      ## stanza is added with `addStanza` or `addTextStanza`.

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
    numSamples*: int ## Samples of every trace. A channel set has this one count.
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
    rotationApplied*: bool ## Byte 27: bytes 1-12 are already applied to the samples.
    rotationNorthApplied*: bool
      ## Byte 28: already rotated to true north. The spec requires
      ## `rotationApplied` as well.
    time*: float64 = NaN
      ## UTC POSIX seconds the rotation applies to. NaN (the default) writes
      ## the trace's shot time.

func headerOverride*(name: string, value: FieldValue): HeaderOverride {.inline.} =
  ## A `HeaderOverride` of field `name`.
  HeaderOverride(name: name, value: value)

func headerOverride*(
    name: string, value: SomeNumber | string
): HeaderOverride {.inline.} =
  ## A `HeaderOverride` of field `name` with a plain number or text.
  HeaderOverride(name: name, value: toFieldValue(value))

func initTraceOrientation*(
    rotationX, rotationY, rotationZ: float32,
    referenceOrientation: float32 = 0,
    orientationType: uint8 = 0,
    refOrientationValid = false,
    rotationApplied = false,
    rotationNorthApplied = false,
    time = NaN,
): TraceOrientation {.inline.} =
  ## An orientation to pass to `writeTrace`. `time` of NaN uses the trace's
  ## shot time.
  TraceOrientation(
    rotationX: rotationX,
    rotationY: rotationY,
    rotationZ: rotationZ,
    referenceOrientation: referenceOrientation,
    orientationType: orientationType,
    refOrientationValid: refOrientationValid,
    rotationApplied: rotationApplied,
    rotationNorthApplied: rotationNorthApplied,
    time: time,
  )
