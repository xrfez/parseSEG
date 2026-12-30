# parseSEG: the API

Everything of this library that `import parseSEG` gives you, by module. It also gives Arraymancer's CPU tensors and
`std/options` where a signature uses them: see their own pages.
Written by `nim apidoc` from the doc comments in `src/`: change those, not this page.
Inferred exceptions for shared modules are from the Linux target.
For tasks and examples start at [index.md](index.md).

- [parseSEG/common/coordref](#parsesegcommoncoordref): The coordinate reference system a file names, as structured values: the CRS, its geodetic datum and ellipsoid, the map projection and the vertical datum.
- [parseSEG/common/diagcodes](#parsesegcommondiagcodes): Severity levels and problem codes of the diagnostics log.
- [parseSEG/common/diagnostics](#parsesegcommondiagnostics): Diagnostics: the log that problems in file content are reported in.
- [parseSEG/common/endians](#parsesegcommonendians): Big-endian integer and IEEE float access on byte buffers.
- [parseSEG/common/errors](#parsesegcommonerrors): Exception types shared by all SEG format modules.
- [parseSEG/common/fieldlayout](#parsesegcommonfieldlayout): Declarative fixed-layout headers.
- [parseSEG/common/leapseconds](#parsesegcommonleapseconds): GPS−UTC leap seconds as a NIF document a caller can replace.
- [parseSEG/common/progress](#parsesegcommonprogress): Progress reports and cancellation for long operations: opening (the index walk), converting and exporting.
- [parseSEG/common/seismickind](#parsesegcommonseismickind): The seismic standards a file can be in; shared by the trace index and the vendor maps.
- [parseSEG/common/tensors](#parsesegcommontensors): Trace samples in Arraymancer tensors.
- [parseSEG/convert](#parsesegconvert): Conversion between revisions and standards, one module per target standard: `convert/tosegy` (`convertSegy`, `convertSegdToSegy`, `convertSeg2ToSegy`), `convert/tosegd` (`convertSegdRevision`, `convertSeg2ToSegd`) and `convert/toseg2` (`convertToSeg2`), each documenting its mapping.
- [parseSEG/convert/toseg2](#parsesegconverttoseg2): Conversion to SEG-2.
- [parseSEG/convert/tosegd](#parsesegconverttosegd): Conversion to SEG-D.
- [parseSEG/convert/tosegy](#parsesegconverttosegy): Conversion to SEG-Y.
- [parseSEG/io/diskio](#parsesegiodiskio): Plain disk files as record sources and sinks.
- [parseSEG/io/filecopy](#parsesegiofilecopy): Write the original bytes of disk files as tape blocks.
- [parseSEG/io/memsource](#parsesegiomemsource): Files whose bytes are reached in memory: a disk file mapped (`private/filemap`), or unmapped, read into parseSEG's own cache (`private/readcache`); or no file at all, bytes the caller handed over (`openMemorySource`).
- [parseSEG/io/rawcopy](#parsesegiorawcopy): Copies one section of a tape without interpreting seismic data.
- [parseSEG/io/records](#parsesegiorecords): Record I/O: the medium-independent layer between storage and the SEG format codecs.
- [parseSEG/io/tape_linux](#parsesegiotape_linux): Linux SCSI tape drives through the `st(4)` driver.
- [parseSEG/io/tape_windows](#parsesegiotape_windows): Windows tape drives through the Win32 tape API (`\\.\TAPE0`).
- [parseSEG/io/tapeappend](#parsesegiotapeappend): Locate and recheck a tape append point using the drive's own position.
- [parseSEG/io/tapedevice](#parsesegiotapedevice): Tape drives as record sources and sinks.
- [parseSEG/io/tapeimage](#parsesegiotapeimage): Tape-image files in the SIMH `.tap` format, which preserve record lengths and tape marks.
- [parseSEG/model/edit](#parsesegmodeledit): In-place header edits on disk, with an undo journal.
- [parseSEG/model/fieldvalues](#parsesegmodelfieldvalues): Header field values and block descriptions (`FieldValue`, `HeaderBlock`, `HeaderScope`, `BlockRef`), shared by `model/headerfields`, the editor and the header listings; `model/headerfields` re-exports this module.
- [parseSEG/model/gathers](#parsesegmodelgathers): Splits traces into gathers and groups multi-component traces.
- [parseSEG/model/headerfields](#parsesegmodelheaderfields): Header fields by name: read any header field of a mapped file as `<block>.<field>`, with the field names of the header types.
- [parseSEG/model/headerlist](#parsesegmodelheaderlist): Header listing for a viewer's headers tab: every header of a trace, a SEG-D record or the file as ordered rows of (block, field, value, byte offset, size).
- [parseSEG/model/headernif](#parsesegmodelheadernif): Header export and import as NIF.
- [parseSEG/model/indextypes](#parsesegmodelindextypes): The trace index's data: where each trace lives (`TraceEntry`), how its samples are encoded (`TraceCodec`), and the whole index with the file headers (`TraceIndex`).
- [parseSEG/model/indexwalk](#parsesegmodelindexwalk): Format detection and the index walk: `detectKind` tells SEG-Y, SEG-D and SEG-2 apart from a file's first bytes, and `buildIndex` walks any `RecordSource` (disk, tape image, tape device) with the readers' `headersOnly` mode to index every trace: sample bytes are skipped, by seeking where the source can (a fixed-length SEG-Y file on a `MemFileSource` is indexed from its size when asked for, `vfSampled`, and its keys are then read from the mapped headers).
- [parseSEG/model/keys](#parsesegmodelkeys): Per-trace geometry keys: who shot a trace and where it was recorded.
- [parseSEG/model/keytypes](#parsesegmodelkeytypes): The per-trace geometry keys (`TraceKeys`) and their helpers, apart from the code that reads them from each standard (`model/keys`, which re-exports this module), so the library's SEG-Y key reader (`private/segykeys`) can build them.
- [parseSEG/model/prefetch](#parsesegmodelprefetch): Read-ahead on worker threads.
- [parseSEG/model/sections](#parsesegmodelsections): Identifies what lies between two tape marks from the section's first blocks.
- [parseSEG/model/sorting](#parsesegmodelsorting): Sorting traces by header fields: `sortTraces` returns a permutation, a list of trace indices, and never moves data.
- [parseSEG/model/statics](#parsesegmodelstatics): SEG-Y datum, depth, uphole, statics and weathering fields per trace read on demand: a column set apart from `TraceKeys`, so the stored keys stay small.
- [parseSEG/model/summary](#parsesegmodelsummary): Format-independent file summary: the metadata a viewer or a processing job needs, with no branch on the standard or the revision.
- [parseSEG/model/traceindex](#parsesegmodeltraceindex): Trace index: a header-only walk over a SEG-Y, SEG-D or SEG-2 file that records where every trace lives, so a viewer or a processing job can read any trace range without loading the file.
- [parseSEG/model/tracerows](#parsesegmodeltracerows): Zero-copy views of which trace each row of a block of samples is (`TraceRows`).
- [parseSEG/model/writefile](#parsesegmodelwritefile): Writing a processed result "like" its input: the same standard, revision, byte order and headers, with new samples.
- [parseSEG/model/writeoptions](#parsesegmodelwriteoptions): What a caller tells a writer (`openSeismicWriter`, `startSubset`, `writeTrace`): the options of a file not modelled on an input, the header fields to change, and a trace's channel type and orientation.
- [parseSEG/seg2/headers](#parsesegseg2headers): SEG-2 header model (spec note `seg2.md` §2-§4): the File Descriptor Block (`Seg2File`), the Trace Descriptor Blocks (`Seg2Trace`) and their keyword strings, with typed getters for the standard keywords.
- [parseSEG/seg2/reader](#parsesegseg2reader): SEG-2 reader (spec note `seg2.md` §2, §3, §6): parses the File Descriptor Block, the trace pointers and every Trace Descriptor Block of a SEG-2 file held in memory, and decodes Data Blocks, with every problem logged as a diagnostic.
- [parseSEG/seg2/samples](#parsesegseg2samples): SEG-2 sample codecs on byte buffers (spec note `seg2.md` §4.4, §5).
- [parseSEG/seg2/writer](#parsesegseg2writer): SEG-2 writer (spec note `seg2.md` §2, §3, §6.4): streams a File Descriptor Block and one Trace Descriptor Block plus Data Block per trace to a disk file, then fills in the trace pointers.
- [parseSEG/segd/blocks](#parsesegsegdblocks): The codec shared by every typed SEG-D header block: the Rev 1/2 blocks of `headers` and the Rev 3 blocks of `rev3` (both re-exported).
- [parseSEG/segd/demux](#parsesegsegddemux): Demultiplexed copies of SEG-D streams with multiplexed records (Rev 0 and Rev 1 format codes 0015 ... 0058).
- [parseSEG/segd/headers](#parsesegsegdheaders): SEG-D Rev 1 / 2.x header blocks (spec notes `segd_rev2_0.md` §3, `segd_rev2_1.md`): General Headers #1, #2 and #N, Channel Set Descriptor, Demux Trace Header, Trace Header Extension #1.
- [parseSEG/segd/mux](#parsesegsegdmux): Multiplexed SEG-D (Rev 0 and Rev 1 format codes 0015 ... 0058) on byte buffers: the scan layout, the start-of-scan and timing word, and demultiplexing one channel into the demultiplexed format's bytes (spec notes `segd_rev0.md` §2.3, §3.6, §5, `segd_rev2_1.md` §4).
- [parseSEG/segd/reader](#parsesegsegdreader): SEG-D reader for every revision (Rev 0, 1, 2.x and 3.x): a streaming walk over any `RecordSource` (disk file, tape image, tape device, memory), with every problem logged as a diagnostic (spec notes `segd_rev2_0.md` §2, §6, `segd_rev3_0_a.md` §2).
- [parseSEG/segd/rev3](#parsesegsegdrev3): SEG-D Rev 3.x header blocks (spec notes `segd_rev3_0_a.md` §3, `segd_rev3_0_b.md` §3, `segd_rev3_0_verified.md`).
- [parseSEG/segd/samples](#parsesegsegdsamples): SEG-D demultiplexed sample codecs on byte buffers (spec notes `segd_rev2_0.md` §5, `segd_rev3_0_a.md` §5, `segd_rev3_1_delta.md` §5).
- [parseSEG/segd/writer](#parsesegsegdwriter): SEG-D writer for every revision: emits records read by `segd/reader` (or built in memory) to any `RecordSink`, in the record's own layout (Rev 0-2 or Rev 3).
- [parseSEG/segy/binheader](#parsesegsegybinheader): SEG-Y binary file header: 400 bytes at file bytes 3201-3600 (spec notes `segy_rev1.md` §3.2, `segy_rev2_1.md` §3.2).
- [parseSEG/segy/exttext](#parsesegsegyexttext): SEG-Y extended textual file header: 3200-byte records after the binary header, holding stanzas (spec notes `segy_rev1.md` §3.3, `segy_rev2_1.md` §3.3, §6.3, §7.4).
- [parseSEG/segy/fields](#parsesegsegyfields): Named trace header values resolved through the file's layout.
- [parseSEG/segy/layout](#parsesegsegylayout): SEG-Y trace header layouts: the `((SEG:Layout:text/xml))` stanza (D-8, spec note `segy_rev2_1.md` §7.3) and the standard layouts of Rev 0, 1 and 2.
- [parseSEG/segy/reader](#parsesegsegyreader): SEG-Y reader: a streaming walk over any `RecordSource` (disk file, tape image, tape device, memory), with every problem logged as a diagnostic.
- [parseSEG/segy/samples](#parsesegsegysamples): SEG-Y sample codecs on byte buffers (spec notes `segy_rev1.md` §5, `segy_rev2_1.md` §5).
- [parseSEG/segy/textheader](#parsesegsegytextheader): SEG-Y textual file header: 3200 bytes, 40 card images of 80 columns, EBCDIC or ASCII (spec note `segy_rev1.md` §3.1, `segy_rev2_1.md` §3.1).
- [parseSEG/segy/traceheader](#parsesegsegytraceheader): SEG-Y standard trace header: the first 240 bytes of every trace record (spec notes `segy_rev1.md` §3.4, `segy_rev2_1.md` §3.4).
- [parseSEG/segy/writer](#parsesegsegywriter): SEG-Y writer: emits a `SegyFile` and its traces to any `RecordSink`.
- [parseSEG/survey/join](#parsesegsurveyjoin): Joins survey geometry (SPS, SEG P1) to seismic traces.
- [parseSEG/survey/p1](#parsesegsurveyp1): SEG positional exchange formats P1-P4 (1983).
- [parseSEG/survey/sps](#parsesegsurveysps): SPS (Shell Processing Support) survey files: Rev 1.0 (1993) and Rev 2.1 (2006).
- [parseSEG/survey/textrec](#parsesegsurveytextrec): Card-image text records shared by the survey formats (SPS, SEG P1).
- [parseSEG/survey/writeback](#parsesegsurveywriteback): Explicit write-back of joined survey geometry.
- [parseSEG/vendor/apply](#parsesegvendorapply): Applies vendor maps and decoders to SEG-D and SEG-Y data read by the format readers: builds the matching context and hands each vendor area to `maps.decode`.
- [parseSEG/vendor/columns](#parsesegvendorcolumns): Vendor fields by name: the fields the loaded vendor maps can decode for a file (`vendorFieldNames`) and one field's value for every trace (`vendorColumn`, `vendorColumnInt`), for a display line, a sort key or a file-name token.
- [parseSEG/vendor/maps](#parsesegvendormaps): Vendor maps: declarative NIF descriptions of vendor-specific header areas, loaded at runtime (design: `docs/design/vendor_maps.md`).
- [parseSEG/vendor/scaffold](#parsesegvendorscaffold): Vendor map scaffolding: finds the vendor areas of a file that no loaded map or decoder handles, and writes a skeleton map for them, the starting point for describing a new vendor's layout.
- [parseSEG/version](#parsesegversion): The package version, defined once: in `parseSEG.nimble`, which every build reads at compile time.

## parseSEG/common/coordref

The coordinate reference system a file names, as structured values: the CRS, its geodetic datum and ellipsoid, the map projection and the vertical datum. Read from what the file gives: a SEG-Y Rev 1/2 or SEG-D Rev 3 Location Data stanza or OGP P1/11 header records (`parseCrsText`, and `crs(SeismicFile)` in `model/summary`), or SPS header records (`crs(SpsFile)` in `survey/sps`). `parseAllCrs` and `allCrs` give every system a text or file states, not only one. Nothing is looked up: an EPSG code is the code the file gives, a name the name as written, and whatever the file does not give is unknown (an empty name, code 0, NaN). Nothing is guessed either: a value that does not read as its field's format is unknown, not read some other way.

```
let c = parseCrsText("CRS type = projected\nCRS name = WGS 84 / UTM zone 31N\n" &
  "Geodetic Datum name = World Geodetic System 1984\n")
doAssert c.kind == ckProjected and c.datum.name == "World Geodetic System 1984"
doAssert c.projection.methodName == "" and not c.projection.known
```

### `CrsKind`

```nim fragment
CrsKind = enum
  ckUnknown = "unknown", ckProjected = "projected", ## Map grid: easting, northing.
  ckGeographic2D = "geographic 2D", ## Latitude, longitude.
  ckGeographic3D = "geographic 3D", ## Latitude, longitude, ellipsoidal height.
  ckGeocentric = "geocentric", ckVertical = "vertical", ckEngineering = "engineering", ## A local grid, such as a bin grid.
  ckCompound = "compound"    ## A horizontal CRS with a vertical one.
```

The kind of a coordinate reference system (P1/11 CRS type codes 1-7, the stanzas' `CRS type`).

### `CrsParameter`

```nim fragment
CrsParameter = object
  name*: string              ## As written (`False easting`, `scale factor`).
  value*: float64 = NaN ## In `unit`; NaN when it does not read.
  unit*: string              ## As written (`metre`, `degree`); "" when not given.
  epsg*: int ## EPSG parameter code (8806 false easting, ...); 0 when not given (P1/11
             ## gives it; the stanzas and SPS do not).
```

One parameter of a map projection, as the file gives it.

### `GeodeticDatum`

```nim fragment
GeodeticDatum = object
  name*: string              ## `World Geodetic System 1984`, `ED50`; "" when not given.
  epsg*: int                 ## EPSG datum code; 0 when not given.
  ellipsoid*: string         ## Ellipsoid (SPS: spheroid) name.
  ellipsoidEpsg*: int        ## EPSG ellipsoid code; 0 when not given.
  semiMajorAxis*: float64 = NaN ## In `semiMajorAxisUnit` (metres when that is "").
  semiMajorAxisUnit*: string
  inverseFlattening*: float64 = NaN
  primeMeridian*: string     ## "" when not given (Greenwich, as a rule).
```

A geodetic datum and its ellipsoid.

### `MapProjection`

```nim fragment
MapProjection = object
  name*: string              ## `UTM zone 31N`, `Texas CS27 South Central zone`; SPS: H18 (projection type).
  epsg*: int                 ## EPSG conversion code (16031 UTM zone 31N); 0 when not given.
  zone*: string              ## SPS: H19 (`Zone 30, North`); "" otherwise.
  methodName*: string        ## `Transverse Mercator`, `Lambert Conic Conformal (2SP)`.
  methodEpsg*: int           ## EPSG method code (9807 Transverse Mercator); 0 when not given.
  parameters*: seq[CrsParameter]
```

A map projection: the conversion from the datum's latitude and longitude to the map grid.

### `CoordinateReference`

```nim fragment
CoordinateReference = object
  kind*: CrsKind
  name*: string              ## The CRS name (`WGS 84 / UTM zone 31N`).
  epsg*: int                 ## The EPSG CRS code (32631); 0 when not given.
  horizontalName*: string ## The name of a compound CRS's horizontal part, where the system's own
                          ## text gives it: a stanza's `Horizontal CRS name` (SEG-Y Rev 2, SEG-D
                          ## Rev 3), the name in a P1/11 `HC,1,4,1` record; "" when not given.
  datum*: GeodeticDatum
  projection*: MapProjection
  verticalDatum*: string     ## `Mean Sea Level`; SPS: H17 as written.
  verticalEpsg*: int         ## EPSG vertical datum code; 0 when not given.
```

What a file says its coordinates are referenced to. A field the file does not give is unknown: "" for text, 0 for codes, NaN for numbers.

### `CrsList`

```nim fragment
CrsList = object
  systems*: seq[CoordinateReference] ## In the order stated, each once: two that differ in any field are
                                     ## both listed. At most `MaxCrsSystems`.
  chosen*: int = -1 ## Index in `systems` of the one `parseCrsText` (`crs`) takes; -1 when
                    ## it takes none, or takes a P1/11 CRS that states nothing itself, where
                    ## `crs` may still know the vertical datum of another one. The vertical
                    ## datum of `crs` may differ from the entry's: of P1/11 records `crs`
                    ## has the first one stated, of stanzas the entry's own, else the first
                    ## one stated.
  truncated*: bool ## The list ends early, so the texts may state systems it lacks: they
                   ## state more than `MaxCrsSystems`, or many P1/11 CRSs share the datum
                   ## of one base CRS and its copies would be larger than the text itself.
                   ## `chosen` is listed all the same: last, when it is stated after the cut.
```

The coordinate reference systems that CRS texts state (`parseAllCrs`, `allCrs(SeismicFile)`).

### `MaxCrsSystems`

```nim fragment
MaxCrsSystems = 64
```

The most systems a `CrsList` holds, so that a damaged file cannot make it large: the first ones stated, the last place going to the chosen one when it is stated later.

### `known`

```nim fragment
func known(d: GeodeticDatum): bool
```

The file gives anything of the datum: a name, a code, an ellipsoid, its axis or flattening, or a prime meridian.

Raises nothing.

### `known`

```nim fragment
func known(p: MapProjection): bool
```

The file gives anything of the projection: a name, a zone, a code, a method or a parameter.

Raises nothing.

### `known`

```nim fragment
func known(c: CoordinateReference): bool
```

The file gives anything of its coordinate reference system. The name of a horizontal part alone (`horizontalName`) does not count.

Raises nothing.

### `parameter`

```nim fragment
func parameter(p: MapProjection; name: string): float64
```

The value of the parameter called `name` (case, blanks and the dots of P1/11 padding ignored); NaN when the projection has none of that name.

Raises nothing.

### `kindOf`

```nim fragment
func kindOf(s: string): CrsKind
```

A CRS type as written (`projected`, `projected 2D` (IOGP P1/11 v2), `geographic 2D`, `geographic2D`, `compound`; case and blanks ignored), or a P1/11 type code (1-7). A bare `geographic` (SEG-Y Rev 1 D-1: lat, long, "and in the case of a 3-D CRS additionally ellipsoidal height") says neither 2D nor 3D: unknown.

Raises nothing.

### `parseCrsText`

```nim fragment
proc parseCrsText(text: string): CoordinateReference
```

The coordinate reference system that a CRS text gives (`crsText` of a `SeismicFile`): OGP P1/11 header records (`HC,1,3,0` ... `HC,1,5,2`, told by lines starting `HC,`) or SEG Location Data stanzas (`keyword = value` lines, with or without their `((SEG: ...))` header lines; comments, `&` continuations; a keyword's first value). When the text defines several CRSs, the one returned is the first projected one (else the horizontal part of a compound one, else a geographic one), with its datum (or its base geographic CRS's) and projection; a vertical datum comes from any of them. A compound CRS is itself returned where its horizontal part has no P1/11 records of its own, and from a stanza, with the part's name in `horizontalName`. Unknown (`known` false) for text that gives none of this. Linear in the text's length, in memory about one stanza. A text of 80-column cards without line ends (SEG-Y Rev 0/1) must be cut into lines first; `crs(SeismicFile)` does so.

Raises: ValueError, KeyError.

### `parseAllCrs`

```nim fragment
proc parseAllCrs(texts: varargs[string]): CrsList
```

Every coordinate reference system the CRS texts state (the stanzas and P1/11 records `parseCrsText` reads), in the order stated, at most `MaxCrsSystems`: a full list may lack some (`truncated`). `parseCrsText` gives one of them. `chosen` is the one it takes of the first text. A system a text states twice with the same values is listed once. Each entry holds only what its own stanza or P1/11 records give (a projected P1/11 CRS with the datum of its base CRS). A compound one is listed as stated; the parts of a P1/11 compound one are systems of the list by their own records, and where `parseCrsText` gives its horizontal part, `chosen` is that part. One that gives nothing is left out. Nothing is looked up or corrected. Linear in the texts' length, in time and in memory: a list that would grow past that ends early (`truncated`).

Raises: ValueError, KeyError.

## parseSEG/common/diagcodes

Severity levels and problem codes of the diagnostics log.

Kept apart from `diagnostics` so that `errors` can name a `DiagCode` without importing the log; `diagnostics` re-exports this module.

### `Severity`

```nim fragment
Severity = enum
  sevInfo = "info",         ## Noteworthy but valid, e.g. a vendor block kept raw.
  sevWarning = "warning",   ## Spec-invalid or suspicious, but the data was decoded.
  sevError = "error", ## A part could not be decoded (kept raw, or read as a zero row), an
                       ## edit was refused, or a write was refused.
  sevFatal = "fatal" ## The operation stopped early (I/O failure, truncation, a refusal, a
                     ## cancel).
```

How bad a problem is. Order matters: later members are worse.

### `DiagCode`

```nim fragment
DiagCode = enum
  dcInternal = "internal",  ## Unexpected exception: a library bug or unhandled case.
  dcIo = "io",              ## The operating system reported an I/O failure.
  dcTruncated = "truncated", ## Data ends before an announced structure is complete.
  dcBadValue = "badValue",  ## A field violates the spec; the value is kept as read.
  dcBadBcd = "badBcd",      ## A BCD field holds a non-decimal nibble.
  dcInconsistent = "inconsistent", ## Two header values disagree, e.g. counts vs lengths.
  dcByteOrder = "byteOrder", ## Byte order was inferred rather than declared.
  dcUnsupportedRevision = "unsupportedRevision", ## Unknown revision; parsed as the nearest one.
  dcUnsupportedFormat = "unsupportedFormat", ## A standard, a sample format or a conversion pair is not supported.
                                              ## A fatal one is not a zero row. An indexed trace is a zero row in
                                              ## `readTraces` with a log and in `readTracesInto`; a strict `readTraces`
                                              ## raises `SegFormatError`.
  dcUnknownBlock = "unknownBlock", ## Block type not defined by the spec; kept raw.
  dcVendorBlock = "vendorBlock", ## Vendor block without a registered decoder; kept raw.
  dcVendorMap = "vendorMap", ## A vendor map is malformed or does not fit the data.
  dcTapeLayout = "tapeLayout", ## Tape marks, labels or block sizes deviate from the spec.
  dcValidation = "validation", ## An operation refused data or options, an import stopped, or a
                                ## conversion reported a loss.
  dcMultiplexed = "multiplexed", ## Multiplexed SEG-D data, demultiplexed as it was read.
  dcCancelled = "cancelled", ## A `Progress` hook returned false and the operation stopped.
  dcIndexCache = "indexCache", ## An index cache was missing, stale or unreadable; rebuilt.
  dcIndexSampled = "indexSampled" ## A fixed-length SEG-Y index was computed from the file size and a
                                  ## sample of its trace headers checked (`verify = vfSampled`).
```

Catalog of problem kinds. The string spellings appear in NIF output and are stable; add members, never rename them.

## parseSEG/common/diagnostics

Diagnostics: the log that problems in file content are reported in.

The index walk and the streaming readers record a problem as a `Diagnostic` in a `DiagLog` and go on wherever the rest can be located.

A log serializes to NIF:

```
(.nif27)
(.vendor "parseSEG")
(diagnostics
 (diag warning badValue "format code 0 is not defined"
  (file "63.sgd")
  (offset 4340)
  (record 0)
  (field "GH1.formatCode")))
```

Each entry is severity, code, message, then the optional children (`file`, `offset`, `record`, `channelSet`, `trace`, `blockIndex`, `column` and `lastColumn`, `field`), which are omitted when unknown.

### `Location`

```nim fragment
Location = object
  file*: string              ## Path or name of the file, tape device or stream being read/written.
  record*: int = -1          ## Record (SEG-D shot record, or SEG-Y file) index.
  channelSet*: int = -1      ## SEG-D channel set index within the scan type.
  trace*: int = -1           ## Trace index within the record.
  blockIndex*: int = -1      ## Header block index (e.g. general header N, trace header extension N).
  field*: string             ## Header field name, e.g. "GH1.formatCode".
  column*, lastColumn*: int ## The columns of a text record the problem is in, 1-based and
                            ## inclusive (an SPS field); 0 when not known.
```

Where a problem sits: which file, and where in its logical structure.`-1 / "" mean "not applicable" or "unknown".`

### `Diagnostic`

```nim fragment
Diagnostic = object
  severity*: Severity        ## How bad it is.
  code*: DiagCode            ## The kind of problem.
  offset*: int64 = -1        ## Absolute byte offset in the file or stream; -1 if unknown.
  loc*: Location             ## Where it is.
  msg*: string               ## What is wrong, in words.
```

One problem found while reading or writing.

### `DiagLog`

```nim fragment
DiagLog = object
```

Ordered list of diagnostics with per-severity counts.

### `$`

```nim fragment
func `$`(loc: Location): string
```

Human-readable location such as `record 0, trace 3, field GH1.format` or `record 1204, columns 47-55, field R.easting`.

Raises nothing.

### `$`

```nim fragment
func `$`(d: Diagnostic): string
```

One-line form: `warning badValue @4340 [record 0, trace 3]: message`.

Raises nothing.

### `add`

```nim fragment
proc add(log: var DiagLog; d: sink Diagnostic)
```

Appends `d` to the log.

Raises nothing.

### `add`

```nim fragment
proc add(log: var DiagLog; other: DiagLog)
```

Appends every entry of `other`, in order.

Raises nothing.

### `report`

```nim fragment
proc report(log: var DiagLog; severity: Severity; code: DiagCode; msg: string;
            offset: int64 = -1; loc = Location())
```

Appends a new diagnostic built from the arguments.

Raises nothing.

### `len`

```nim fragment
func len(log: DiagLog): int
```

The number of diagnostics.

Raises nothing.

### `[]`

```nim fragment
func `[]`(log: DiagLog; i: int): lent Diagnostic
```

Diagnostic `i`, oldest first. As for a `seq`, an `i` outside
`0 ..< len` is a bug (`IndexDefect`; unchecked under `-d:danger`).

Raises nothing.

### `items`

```nim fragment
iterator items(log: DiagLog): lent Diagnostic
```

Yields the diagnostics, oldest first.

Raises nothing.

### `pairs`

```nim fragment
iterator pairs(log: DiagLog): (int, lent Diagnostic)
```

Yields `(index, diagnostic)` pairs, oldest first.

Raises nothing.

### `count`

```nim fragment
func count(log: DiagLog; severity: Severity): int
```

Number of entries with exactly `severity`.

Raises nothing.

### `hasErrors`

```nim fragment
func hasErrors(log: DiagLog): bool
```

True if any entry is `sevError` or `sevFatal`.

Raises nothing.

### `isFatal`

```nim fragment
func isFatal(log: DiagLog): bool
```

True if the operation stopped early.

Raises nothing.

### `recordException`

```nim fragment
proc recordException(log: var DiagLog; loc: Location; e: ref CatchableError;
                     fatal = false)
```

Converts a caught exception into a diagnostic. Truncation, unlocatable data and I/O failures are fatal; format violations are errors; anything else is an internal error. With `fatal`, for a failure that ends the operation, the entry is fatal whatever was raised.

Raises nothing.

### `raiseUnlocatable`

```nim fragment
proc raiseUnlocatable(code: DiagCode; msg: string; offset: int64 = -1)
```

Raises `SegUnlocatableError`: the reader cannot locate the rest of the data and stops; `tryRecord` logs it as `fatal` with `code`.

Raises: SegUnlocatableError.

### `tryRecord`

```nim fragment
template tryRecord(log: var DiagLog; loc: Location; body: untyped): bool
```

Runs `body`; if it raises a `CatchableError`, records it in `log` (see `recordException`) and evaluates to false. Evaluates to true on success. Use at the record/trace boundary so one bad part never aborts the read; stop reading when `log.isFatal`. Where any failure ends the read, use `tryRecordFatal`.

### `tryRecordFatal`

```nim fragment
template tryRecordFatal(log: var DiagLog; loc: Location; body: untyped): bool
```

`tryRecord` for a boundary where a failure ends the read: whatever `body` raises is recorded as `fatal` (`recordException` with `fatal`), so a read that stopped early always has `isFatal`. Stop reading when it evaluates to false.

### `toNif`

```nim fragment
proc toNif(log: DiagLog): string
```

Serializes `log` as a NIF document.

Raises nothing.

### `writeNif`

```nim fragment
proc writeNif(log: DiagLog; filename: string)
```

Writes `log` as a NIF file. Raises `IOError` if the file cannot be written, the final flush included, which leaves it incomplete.

Raises: IOError.

### `parseDiagnostics`

```nim fragment
proc parseDiagnostics(nif: string): DiagLog
```

Parses a NIF document written by `toNif`. Raises `SegFormatError` if it is malformed (the message gives the line), whatever its bytes are: documents are untrusted input.

Raises: IOError, SegFormatError, ValueError.

### `readDiagnostics`

```nim fragment
proc readDiagnostics(filename: string): DiagLog
```

Reads a NIF diagnostics file. Raises `IOError` if it cannot be read and `SegFormatError` if it is malformed.

Raises: IOError, SegFormatError, ValueError.

## parseSEG/common/endians

Big-endian integer and IEEE float access on byte buffers.

The SEG specs are big-endian; `getNum`/`putNum` also handle the little-endian and pair-swapped orders seen in SEG-Y files. Positions are 0-based byte offsets into the buffer. Out-of-range access is an index defect: callers check record sizes before decoding a block.

### `beU8`

```nim fragment
func beU8(b: openArray[byte]; pos: int): uint8
```

The big-endian unsigned 8-bit number at byte `pos` of `b`.

Raises nothing.

### `beI8`

```nim fragment
func beI8(b: openArray[byte]; pos: int): int8
```

The big-endian signed 8-bit number at byte `pos` of `b`.

Raises nothing.

### `beU16`

```nim fragment
func beU16(b: openArray[byte]; pos: int): uint16
```

The big-endian unsigned 16-bit number at byte `pos` of `b`.

Raises nothing.

### `beI16`

```nim fragment
func beI16(b: openArray[byte]; pos: int): int16
```

The big-endian signed 16-bit number at byte `pos` of `b`.

Raises nothing.

### `beU24`

```nim fragment
func beU24(b: openArray[byte]; pos: int): uint32
```

The big-endian unsigned 24-bit number at byte `pos` of `b`.

Raises nothing.

### `beI24`

```nim fragment
func beI24(b: openArray[byte]; pos: int): int32
```

Sign-extends a 24-bit two's-complement value.

Raises nothing.

### `beU32`

```nim fragment
func beU32(b: openArray[byte]; pos: int): uint32
```

The big-endian unsigned 32-bit number at byte `pos` of `b`.

Raises nothing.

### `beI32`

```nim fragment
func beI32(b: openArray[byte]; pos: int): int32
```

The big-endian signed 32-bit number at byte `pos` of `b`.

Raises nothing.

### `beU64`

```nim fragment
func beU64(b: openArray[byte]; pos: int): uint64
```

The big-endian unsigned 64-bit number at byte `pos` of `b`.

Raises nothing.

### `beI64`

```nim fragment
func beI64(b: openArray[byte]; pos: int): int64
```

The big-endian signed 64-bit number at byte `pos` of `b`.

Raises nothing.

### `beF32`

```nim fragment
func beF32(b: openArray[byte]; pos: int): float32
```

The big-endian IEEE float32 number at byte `pos` of `b`.

Raises nothing.

### `beF64`

```nim fragment
func beF64(b: openArray[byte]; pos: int): float64
```

The big-endian IEEE float64 number at byte `pos` of `b`.

Raises nothing.

### `putBeU8`

```nim fragment
func putBeU8(b: var openArray[byte]; pos: int; v: uint8)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeI8`

```nim fragment
func putBeI8(b: var openArray[byte]; pos: int; v: int8)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeU16`

```nim fragment
func putBeU16(b: var openArray[byte]; pos: int; v: uint16)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeI16`

```nim fragment
func putBeI16(b: var openArray[byte]; pos: int; v: int16)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeU24`

```nim fragment
func putBeU24(b: var openArray[byte]; pos: int; v: uint32)
```

Writes the low 24 bits of `v`.

Raises nothing.

### `putBeI24`

```nim fragment
func putBeI24(b: var openArray[byte]; pos: int; v: int32)
```

Writes the low 24 bits of `v`; the caller ensures `v` fits in 24 bits.

Raises nothing.

### `putBeU32`

```nim fragment
func putBeU32(b: var openArray[byte]; pos: int; v: uint32)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeI32`

```nim fragment
func putBeI32(b: var openArray[byte]; pos: int; v: int32)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeU64`

```nim fragment
func putBeU64(b: var openArray[byte]; pos: int; v: uint64)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeI64`

```nim fragment
func putBeI64(b: var openArray[byte]; pos: int; v: int64)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeF32`

```nim fragment
func putBeF32(b: var openArray[byte]; pos: int; v: float32)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `putBeF64`

```nim fragment
func putBeF64(b: var openArray[byte]; pos: int; v: float64)
```

Writes `v` at byte `pos` of `b`, big-endian.

Raises nothing.

### `ByteOrder`

```nim fragment
ByteOrder = enum
  boBig = "big",            ## Spec order: most significant byte first.
  boLittle = "little",      ## Every field's bytes reversed.
  boPairSwapped = "pairSwapped" ## Bytes swapped within each 16-bit pair.
```

Byte order of multi-byte binary fields. SEG-Y Rev 2 declares it with the marker 0x01020304 at binary header bytes 3297-3300.

### `swapBytes`

```nim fragment
func swapBytes(x: uint16): uint16
```

`x` with its bytes in reverse order.

Raises nothing.

### `swapBytes`

```nim fragment
func swapBytes(x: uint32): uint32
```

`x` with its bytes in reverse order.

Raises nothing.

### `swapBytes`

```nim fragment
func swapBytes(x: uint64): uint64
```

`x` with its bytes in reverse order.

Raises nothing.

### `getNum`

```nim fragment
func getNum[T: SomeNumber](b: openArray[byte]; pos: int; order: ByteOrder): T
```

Reads a 1, 2, 4 or 8 byte number stored in `order` at byte offset `pos`. Single bytes are never reordered.

### `putNum`

```nim fragment
func putNum[T: SomeNumber](b: var openArray[byte]; pos: int; v: T;
                           order: ByteOrder)
```

Writes `v` in `order` at byte offset `pos`. Single bytes are never reordered.

### `hostOrder`

```nim fragment
hostOrder = boLittle
```

The byte order of this machine.

### `ByteBuf`

```nim fragment
ByteBuf = ptr UncheckedArray[byte]
```

Raw bytes whose length the caller has checked.

### `byteBuf`

```nim fragment
func byteBuf(b: openArray[byte]): ByteBuf
```

The bytes of `b` as a `ByteBuf`; nil when `b` is empty.

Raises nothing.

### `loadNum`

```nim fragment
func loadNum[T: SomeNumber](p: ByteBuf; pos: int; order: static ByteOrder): T
```

Reads a 1, 2, 4 or 8 byte number stored in `order` at byte offset `pos` of `p`, unchecked: the caller guarantees `pos + sizeof(T)` bytes.

### `loadU24`

```nim fragment
func loadU24(p: ByteBuf; pos: int; order: static ByteOrder): uint32
```

Reads an unsigned 24-bit number stored big- or little-endian, unchecked.

### `copyHostOrder`

```nim fragment
func copyHostOrder(d: pointer; s: ByteBuf; bytes: int)
```

Copies `bytes` (a multiple of 4) of samples already in host order, e.g. little-endian IEEE floats on x86-64. With AVX2 a plain vectorized loop beats `memcpy` on trace-sized rows (Zen 2: 35 vs 25 GB/s at 4000 bytes, where glibc picks `rep movsb`); without it `memcpy` is much faster.

Raises nothing.

## parseSEG/common/errors

Exception types shared by all SEG format modules.

Readers and the index walk turn these into diagnostics at the record/trace boundary (see `diagnostics.tryRecord`). Calls that report by exception, such as `readTraces` without a log, raise them.

### `SegError`

```nim fragment
SegError = object of CatchableError
  offset*: int64 = -1        ## Absolute byte offset of the problem; -1 if unknown.
```

Base type of the format errors this library raises. `ValueError`, `KeyError`, `IOError`, `OSError` and `SegCancelledError` are not `SegError`s.

### `SegFormatError`

```nim fragment
SegFormatError = object of SegError
```

The bytes being decoded violate the format specification, or a value cannot be represented in the encoding being written.

### `SegTruncatedError`

```nim fragment
SegTruncatedError = object of SegFormatError
```

The data ends before a structure that the headers announce is complete.

### `SegUnlocatableError`

```nim fragment
SegUnlocatableError = object of SegFormatError
  diagCode*: DiagCode        ## The code to report.
```

The rest of the data cannot be located (e.g. an unknown sample format leaves trace lengths unknown): readers stop. Raise it with `diagnostics.raiseUnlocatable`, which records the diagnostic code.

### `SegCancelledError`

```nim fragment
SegCancelledError = object of CatchableError
```

A `Progress` callback returned false: the caller cancelled the operation (such as `openSeismic`, `buildIndex`, `ensureKeys` and `exportHeaders`). Not a `SegError`, so the readers' format-error boundaries never swallow it.

### `raiseFormat`

```nim fragment
proc raiseFormat(msg: string; offset: int64 = -1)
```

Raises `SegFormatError` with `msg` and the byte `offset` (-1 if unknown).

Raises: SegFormatError.

### `raiseTruncated`

```nim fragment
proc raiseTruncated(msg: string; offset: int64 = -1)
```

Raises `SegTruncatedError` with `msg` and the byte `offset` where data ran out.

Raises: SegTruncatedError.

### `raiseCancelled`

```nim fragment
proc raiseCancelled(msg = "cancelled by the progress callback")
```

Raises `SegCancelledError`.

Raises: SegCancelledError.

## parseSEG/common/fieldlayout

Declarative fixed-layout headers.

A header type declares each field once, with the spec's 1-based byte number as an `at` pragma:

```
type TraceHeader = object
  traceSeqLine* {.at: 1.}: int32
  numSamples* {.at: 115.}: uint16
  headerName* {.at: 233.}: array[8, char]
```

`decodeFields`, `encodeFields` and `fieldTable` are derived from that declaration. The loops unroll at compile time, so decoding is a straight sequence of loads.

Field types:

- 1, 2, 4 or 8 byte integers and floats are numbers in the file's byte order;

- `array[N, byte]` and `array[N, char]` are copied verbatim and never reordered (raw or text bytes).

Fields without a layout pragma are not part of the layout; the owning module decodes them itself.

SEG-D packs fields on nibbles and uses BCD, 24-bit integers and fixed point. Those use the other pragmas (all big-endian; `order` only applies to `at`):

| Pragma | Field type | Bytes |
| --- | --- | --- |
| `bcdAt(b, digits)` / `bcdAtL(b, digits)` | int: BCD digits from the high / low nibble (note 1) | digits nibbles |
| `nibAt(b)` / `nibAtL(b)` | uint8: the high / low nibble of byte b, binary | 1 nibble |
| `at24(b)` | int32 / uint32: 3-byte two's complement / unsigned | 3 |
| `fix40(b)` | float64: `i24.u16` fixed point (note 2); encode rounds to 2^-16 | 5 |
| `fix24(b)` | float64: `u16.u8` fixed point; encode rounds to 2^-8 | 3 |
Note 1: starting at byte b; -1 = all `F` (sentinel), -2 = not BCD. Note 2: signed integer part, binary fraction.

`encodeChanged` writes only the fields that differ from the bytes already in the buffer, so undefined bytes, invalid BCD and vendor quirks in an unedited header survive a round trip unchanged.

### `BcdAllF`

```nim fragment
BcdAllF = -1
```

A BCD field holding only `F` nibbles (a "see extended field" sentinel).

### `BcdInvalid`

```nim fragment
BcdInvalid = -2
```

A BCD field holding a non-decimal nibble.

### `FieldKind`

```nim fragment
FieldKind = enum
  fkInt = "int",            ## Two's-complement integer.
  fkUInt = "uint",          ## Unsigned integer.
  fkFloat = "float",        ## IEEE float.
  fkBytes = "bytes",        ## Raw bytes, never reordered.
  fkText = "text",          ## Characters, never reordered.
  fkBcd = "bcd",            ## Packed BCD digits.
  fkNibble = "nibble",      ## A binary nibble.
  fkFixed = "fixed"          ## Fixed-point binary.
```

How a field's bytes are interpreted.

### `FieldSpec`

```nim fragment
FieldSpec = object
  name*: string              ## Nim field name.
  specByte*: int             ## 1-based spec byte number of the first byte.
  size*: int                 ## Width in bytes (0 for nibble-sized fields; see `nibbles`).
  kind*: FieldKind           ## How the bytes are interpreted.
  firstNibble*: int          ## 0-based nibble index of the first nibble within the block.
  nibbles*: int              ## Width in nibbles.
```

One field of a fixed-layout header.

### `fieldTable`

```nim fragment
func fieldTable(T: typedesc): seq[FieldSpec]
```

The layout of `T`, in declaration order. Use it in a `const`.

## parseSEG/common/leapseconds

GPS−UTC leap seconds as a NIF document a caller can replace.

The form is `(leapSeconds (version 1) (checkedTo 2026 6 30) (leap (date 2017 1 1) (gpsMinusUtc 18)) ...)`. A `;` comment may name the source of the dates. A leading `(.nif27)` directive is ignored. `checkedTo` is the last UTC date the table is known complete. Each `leap` is the UTC date a new offset starts (00:00:00 that day) and the total GPS−UTC in whole seconds from then. Dates are in order, each step is +1 or −1 (a negative leap second is allowed), and every date is a real proleptic Gregorian date, and each offset is inside −1000..1000. The first entry is at or before 1980-01-06, with offset 0 or `LeapStartOffset` (−9: GPS−UTC from 1972-01-01 until the leap of 1972-06-30, which is (TAI−UTC) − 19).

The shipped table is `leapseconds.nif` beside this module (IERS Bulletin C, complete through 2026-06-30), embedded with `staticRead`, so the library works with no file present. `useLeapTable` replaces the table every converter and every reader uses from then on. Keys already read keep the instants they were given: a caller that changes the table re-reads keys.

`leapKnownAt` is false after `checkedTo`. Converters still return the last offset then, so a caller can warn without a different answer.

Readers never lock. Each lookup of the current table uses one acquire load. Writers retain each replaced installed copy for the life of the process (about 1 KB per replacement for a table the size of the shipped one). The shipped table stays available through `defaultLeapTable`, and both the shipped and current tables remain readable by application exit handlers.

### `LeapStartOffset`

```nim fragment
LeapStartOffset = -9
```

GPS−UTC in whole seconds before the leap of 1972-06-30.

### `LeapDate`

```nim fragment
LeapDate = object
  year*, month*, day*: int   ## Month and day count from 1.
```

A UTC calendar date (proleptic Gregorian).

### `LeapSecond`

```nim fragment
LeapSecond = object
  year*, month*, day*: int   ## The UTC date the offset starts.
  gpsMinusUtc*: int          ## GPS − UTC from 00:00:00 UTC of `year`-`month`-`day`.
```

The UTC date a GPS−UTC offset starts, and that offset in whole seconds.

### `LeapTable`

```nim fragment
LeapTable = object
  entries*: seq[LeapSecond]  ## The offsets, oldest first.
  checkedTo*: LeapDate       ## Through the end of this UTC date the list is complete.
```

Leap seconds in date order, and the last date the list is known complete.

### `parseLeapTable`

```nim fragment
proc parseLeapTable(nifText: string): tuple[table: LeapTable,
    problems: seq[string]]
```

Parses a leap-second document. Validation failures and malformed NIF are `problems`, never exceptions. A document longer than 1 MB is refused. `table` may be partial when `problems` is not empty.

Raises nothing.

### `leapTableNif`

```nim fragment
func leapTableNif(t: LeapTable): string
```

`t` as a version-1 leap-second document. `parseLeapTable` of the result is `t` when `t` is valid.

Raises nothing.

### `withLeap`

```nim fragment
proc withLeap(t: LeapTable; date: LeapDate; step = 1): LeapTable
```

A copy of `t` with one leap that takes effect at 00:00:00 UTC of `date`. By convention that is the day after 30 June or 31 December; the first of any month is accepted (the day after that month's previous end). `step` is +1 or −1, added to the last offset. `checkedTo` is unchanged. Raises `ValueError` when `t` has no entries, `date` is not a real first of a month after the last entry, or `step` is not ±1.

Raises: ValueError.

### `defaultLeapTable`

```nim fragment
proc defaultLeapTable(): LeapTable
```

The shipped table, parsed from the embedded `leapseconds.nif`.

Raises nothing.

### `currentLeapTable`

```nim fragment
proc currentLeapTable(): LeapTable
```

A snapshot of the table converters and readers use. The shipped table is current until `useLeapTable`.

Raises nothing.

### `useLeapTable`

```nim fragment
proc useLeapTable(t: LeapTable)
```

Makes `t` the table every converter and every reader uses from then on. Raises `ValueError` when `t` would not parse cleanly (no entries, a bad date, a step other than ±1, an offset outside −1000..1000, a first entry after 1980-01-06 or with an offset other than 0 or `LeapStartOffset`). Each replaced installed copy stays reachable for the life of the process so readers can finish using it without taking a lock. The shipped table remains available through `defaultLeapTable`. Keys already read keep the instants they were given.

Raises: ValueError.

### `leapKnownAt`

```nim fragment
proc leapKnownAt(utcUs: int64): bool
```

True when `utcUs` (UTC microseconds since 1970) falls on or before the end of `currentLeapTable.checkedTo`. Converters still return the last offset after that date; this is how a caller warns.

Raises nothing.

## parseSEG/common/progress

Progress reports and cancellation for long operations: opening (the index walk), converting and exporting.

A `Progress` callback gets the input bytes done so far and the input's size (-1 when unknown: a tape or a pipe), and returns false to cancel. It is called about every `ProgressStep` bytes of input, never per trace, and once more at the end with `done == total`. A nil callback (the default everywhere) costs one comparison per trace.

```
var shown = 0'i64
let bar: Progress = proc (done, total: int64): bool =
  shown = done
  true # false cancels
```

### `Progress`

```nim fragment
Progress = proc (done, total: int64): bool {.closure, gcsafe, raises: [].}
```

Called with the input bytes done and the input's size (-1 if unknown); returns false to cancel the operation. Calls such as `openSeismic`, `buildIndex`, `ensureKeys` and `exportHeaders` then raise `SegCancelledError`. Converters, `readSps` and `readP1` report a fatal `dcCancelled`. Called about every `ProgressStep` bytes and once at the end (`done == total`). It must be gcsafe: capture a parameter or a local `ref`, not a global.

### `ProgressStep`

```nim fragment
ProgressStep = 1048576'i64
```

Input bytes between two calls of a `Progress` callback (1 MiB).

## parseSEG/common/seismickind

The seismic standards a file can be in; shared by the trace index and the vendor maps.

### `SeismicKind`

```nim fragment
SeismicKind = enum
  skUnknown = "unknown",    ## No standard was recognized (see the log).
  skSegy = "SEG-Y", skSegd = "SEG-D", skSeg2 = "SEG-2"
```

The standard of a file or stream.

## parseSEG/common/tensors

Trace samples in Arraymancer tensors.

A gather or trace range is a `Tensor[float32]` (or `float64`) shaped `[traces, samples]`, row-major. The sample codecs write straight into a row's storage; no intermediate `seq` is built. This is the only place the format layers meet Arraymancer. SEG-Y, SEG-D and SEG-2 formats are separate enums, so `decodeTrace` overloads on the format type.

The module re-exports Arraymancer's CPU tensor API (`arraymancer/tensor` without its CUDA and OpenCL backends).

### `newTraceTensor`

```nim fragment
proc newTraceTensor[T: SampleType](traces, samples: Natural): Tensor[T]
```

A zero-filled `[traces, samples]` tensor. Traces shorter than `samples` leave their tail at zero.

### `decodeTrace`

```nim fragment
proc decodeTrace[T: SampleType](t: var Tensor[T]; row: int; f: SampleFormat;
                                src: openArray[byte]; samples: int;
                                order = boBig)
```

Decodes `samples` samples of format `f` from `src` into the start of row `row`. Raises like `decodeSamples`. A tensor of another shape, a row outside it or more samples than its width is an `AssertionDefect`.

### `encodeTrace`

```nim fragment
proc encodeTrace[T: SampleType](t: Tensor[T]; row: int; f: SampleFormat;
                                dst: var openArray[byte]; samples: int;
                                order = boBig)
```

Encodes the first `samples` samples of row `row` as format `f` into `dst`. Raises like `encodeSamples`. A tensor of another shape, a row outside it or more samples than its width is an `AssertionDefect`.

### `decodeTrace`

```nim fragment
proc decodeTrace[T: SampleType](t: var Tensor[T]; row: int; f: SegdSampleFormat;
                                src: openArray[byte]; samples: int;
                                twosComplement8015 = false)
```

Decodes `samples` SEG-D samples of format `f` from `src` into the start of row `row`. Raises like `decodeSamples`. A tensor of another shape, a row outside it or more samples than its width is an `AssertionDefect`.

### `decodeTrace`

```nim fragment
proc decodeTrace[T: SampleType](t: var Tensor[T]; row: int; f: Seg2SampleFormat;
                                src: openArray[byte]; samples: int;
                                order: ByteOrder; twosComplement = false)
```

Decodes `samples` SEG-2 samples of format `f`, stored in `order`, from `src` into the start of row `row`. Raises like `decodeSamples`. A tensor of another shape, a row outside it or more samples than its width is an `AssertionDefect`.

### `encodeTrace`

```nim fragment
proc encodeTrace[T: SampleType](t: Tensor[T]; row: int; f: SegdSampleFormat;
                                dst: var openArray[byte]; samples: int)
```

Encodes the first `samples` samples of row `row` as SEG-D format `f`. A tensor of another shape, a row outside it or more samples than its width is an `AssertionDefect`.

## parseSEG/convert

Conversion between revisions and standards, one module per target standard: `convert/tosegy` (`convertSegy`, `convertSegdToSegy`, `convertSeg2ToSegy`), `convert/tosegd` (`convertSegdRevision`, `convertSeg2ToSegd`) and `convert/toseg2` (`convertToSeg2`), each documenting its mapping. This module re-exports them and adds `convertFile`, which detects the input standard and dispatches on `ConvertOptions.target`: SEG-Y, SEG-D (`convertSegdRevision` for SEG-D input, `convertSeg2ToSegd` for SEG-2) or SEG-2 (`convertToSeg2`, from any standard).

### `convertFile`

```nim fragment
proc convertFile(srcPath, dstPath: string; opts = ConvertOptions();
                 progress: Progress = nil): DiagLog
```

Detects whether `srcPath` is SEG-Y, SEG-D or SEG-2 and converts it to `dstPath` in the standard `opts.target` names: SEG-Y (`convertSegy`, `convertSegdToSegy`, `convertSeg2ToSegy`), SEG-D (`convertSegdRevision` with `opts.segd` for SEG-D input, `convertSeg2ToSegd` for SEG-2; SEG-Y input is refused) or SEG-2 (`convertToSeg2` with `opts.seg2`). Vendor maps in `opts.vendors` decide which SEG-D traces are dead in SEG-Y and SEG-2 output; `opts.seg2.vendors` counts for SEG-2 only when `opts.vendors` has no maps. Never raises: problems, including I/O failures, are in the result. The output is written to a new temporary file next to `dstPath` (`<dstPath>.<random>.tmp`, created exclusively) and renamed when complete, so a failed conversion leaves an existing `dstPath` untouched and no partial file. An input that another program cuts short, or a read of it that fails, while it is converted (SEG-2 input, and any input to SEG-2) gives one fatal line that says so (`dcTruncated` or `dcIo`), whatever read met it, and nothing is written. A cut or failed read met while the input is being opened fails the open instead: one fatal `dcIo` line with the open's words ("... was cut short while it was opened"), and nothing is written. For survey geometry in the output use `convertWithGeometry`. SEG-D and SEG-2 traces with zero samples are skipped with an error when converting to SEG-Y. When every trace was empty, the fatal line says so.

`progress` is called about every MiB of input with the bytes read and the input's size, and once at the end. Conversions that read the input twice (SEG-D with a format chosen from every record, SEG-2 input, SEG-D output) spread both passes over one `0 .. total` run. When it returns false the conversion stops: the result holds a fatal `dcCancelled` diagnostic and nothing is written.

Raises nothing.

## parseSEG/convert/toseg2

Conversion to SEG-2. `convertFile` (`convert.nim`) dispatches here for `target = skSeg2`.

**To SEG-2** (`convertToSeg2`, from SEG-Y, SEG-D or SEG-2): one SEG-2 trace per input trace, in file order. A SEG-2 file holds at most 16383 traces; larger inputs are refused. SEG-2 input is rewritten with its strings unchanged (only the byte order and formats change). Otherwise:

| SEG-2 keyword | From |
| --- | --- |
| CHANNEL_NUMBER | `TraceKeys.channel` (SEG-Y bytes 13-16, SEG-D trace number), else the trace's position |
| SHOT_SEQUENCE_NUMBER | `TraceKeys.record` (field record / file number) |
| CDP_NUMBER | `TraceKeys.ensemble` |
| `SOURCE_` / RECEIVER_STATION_NUMBER, LINE_ID | `TraceKeys` source / receiver point, receiver (else source) line |
| `SOURCE_` / RECEIVER_LOCATION | `TraceKeys` x y (z when known) |
| RECEIVER | component 11 HYDROPHONE, 12 VERTICAL_GEOPHONE, 13 `SH_`, 14 SV_HORIZONTAL_GEOPHONE |
| SAMPLE_INTERVAL | SEG-Y fixed-length binary or trace interval, or SEG-D `sampleIntervalUs` |
| DELAY | SEG-Y scaled delay or SEG-D `TraceKeys.t0Ms` |
| TRACE_TYPE | SEG-Y trace id 2 DEAD, 5 UPHOLE, seismic codes SEISMIC_DATA, other auxiliary codes TEST_DATA; SEG-D seismic / EM SEISMIC_DATA (dead by the trace edit code, `segdStatus`: DEAD), uphole UPHOLE, other channel types TEST_DATA |
| STACK, FIXED_GAIN, `ALIAS_` / `LOW_CUT_` / HIGH_CUT_FILTER, NOTCH_FREQUENCY, STATIC_CORRECTIONS | SEG-Y trace header (vertical sum, gain constant, filters, statics with the time scalar) |
| STACK, DESCALING_FACTOR, `ALIAS_` / LOW_CUT_FILTER, NOTCH_FREQUENCY | SEG-D channel set (Rev 3 filters; MP factor or descale multiplier × STACK: SEG-D descales to the mV of one shot, SEG-2 gives it as sample × DESCALING_FACTOR / STACK) |
| file: ACQUISITION_DATE / _TIME | trace 0's clock |
| file: TRACE_SORT, UNITS | SEG-Y sorting code and measurement system (SEG-D: AS_ACQUIRED, NONE) |
| file: NOTE | where the data came from, then the SEG-Y textual header's non-blank cards |
The clock comes from the SEG-Y trace's date and time in its time basis, or SEG-D's trace keys. A first-sample clock is reduced by its delay and rounded to whole microseconds. An unknown SEG-D delay is written as zero and noted once per file.

Everything else (other SEG-Y header fields, extended text, trailers, SEG-D general/extended/external headers and vendor blocks) is reported once per kind as an info diagnostic. Samples go through float64 and are re-encoded: the default (`format = s2tKeep`) picks per trace a format that holds them exactly (16-bit integers 1; 24/32-bit integers 2; IEEE single and SEG-D exponent formats 4; IBM, IEEE double and 64-bit integers 5); traces not written exactly are counted in one warning.

### `Seg2TargetFormat`

```nim fragment
Seg2TargetFormat = enum
  s2tKeep = (0, "keep"), s2t1 = (1, "1"), s2t2 = (2, "2"), s2t3 = (3, "3"),
  s2t4 = (4, "4"), s2t5 = (5, "5")
```

The SEG-2 sample format `convertToSeg2` writes: "keep" (per trace, one that holds the samples exactly), or a format code.

### `Seg2ConvertOptions`

```nim fragment
Seg2ConvertOptions = object
  byteOrder*: ByteOrder = boLittle ## Little-endian (PC, the usual) or big-endian.
  format*: Seg2TargetFormat = s2tKeep ## Target sample format ("keep": exact per trace).
  vendors*: VendorRegistry ## Vendor maps the input is opened with (`OpenOptions.vendors`), so a SEG-D trace
                           ## that is dead by a map's `(deadTraceEdit)` gets TRACE_TYPE DEAD. `convertFile`
                           ## takes `ConvertOptions.vendors` instead when that has maps.
```

Target settings of a conversion to SEG-2.

### `convertToSeg2`

```nim fragment
proc convertToSeg2(srcPath, dstPath: string; opts = Seg2ConvertOptions();
                   progress: Progress = nil): DiagLog
```

Converts the SEG-Y, SEG-D or SEG-2 file `srcPath` to the SEG-2 file `dstPath`. The file clock comes from trace 0, with its delay removed when its Timestamp gives sample 0. An unknown SEG-D delay is written as zero and noted once per file. Never raises: problems, including I/O failures, are in the result (the input's own diagnostics first). The output is written to a new temporary file next to `dstPath` and renamed when complete. `progress` spans the index walk and the writing pass (see `convertFile`); when it cancels, the result holds a fatal `dcCancelled` diagnostic and nothing is written; so does an input cut short (`dcTruncated`) or one whose read failed (`dcIo`) while it is converted. A cut or failed read met while `srcPath` is opened fails the open instead: a fatal `dcIo` line with the open's words.

Raises nothing.

## parseSEG/convert/tosegd

Conversion to SEG-D. `convertFile` (`convert.nim`) dispatches here for `target = skSegd`.

**SEG-D revisions** (`convertSegdRevision`, tasks 8.7, 5.5): Rev 1 / 2.x to Rev 3.0 or 3.1, Rev 3.x to Rev 2.0 / 2.1, and within a layout (2.x to 2.y, 3.x to 3.y, format changes). The conversion streams record by record, so files of any size convert in bounded memory.

Samples are copied byte for byte: every Rev 2 demultiplexed format is still defined in Rev 3, with the same encoding. They are re-encoded only for `format` (an explicit target format), and for 8080, which Rev 2 lacks (8080 to 8058 by default). Re-encoded traces are decoded back and compared; inexact ones are counted in one warning.

Everything the target cannot hold is logged: an info note once per kind for dropped or approximated values, an error for a record that cannot be represented at all (that record is skipped). Writer validation still applies, so the output is always readable.

Rev 1/2 to Rev 3:

| Rev 3 | From Rev 1/2 |
| --- | --- |
| GH#1 | the same bytes; byte 12H = blocks after #1 (F with GH#2 bytes 23-24 when > 14); format code |
| GH#2 (0x02) | ext file number, ext channel sets, ext extended/external counts (widened), record length (FFF: ms to µs, raised to the longest channel set end, N x dt; GH#1's own length stays), record set number = 2.1 line sequence number, revision 3.0 |
| GH#3 (0x03) | time zero from GH#1's date and time (whole seconds, UTC to GPS); sizes computed |
| Source Description | each GH#N: line, point, index, set number; Vibrator (0x15, with phase control, vibrator type and phase angle) when any of those is set, else Other (0x1F) |
| CSD (96 bytes) | scan type, channel set (resolved), channel type (nibble n to n·0x10; 0xC to 0xA0), start time (µs), end time = start + samples × interval (Rev 3: TE = TF + NS × SR, so a source one sample short is corrected; within Rev 3 a set whose start and end are both 0 keeps them), samples = the traces' (else (end − start) / interval), DSM = 2^MP, channels, interval (µs), array forming, J, EFH, stack, streamer, filters (Hz; notches from tenths) |
| Demux header | the same, with one extension (THE#1) |
| THE#1 (0x40) | receiver line, point, index, extended line/point, sensor type; samples |
| Extended, external, skew | the same bytes |
| Trailer | one user group (0xA0, "SEG-D REV2 TRLR") holding the Rev 2 trailer blocks unchanged |
Dropped: trace header extensions after #1 (Rev 2 blocks carry no type byte, so Rev 3 readers would misread them). Every trace of a channel set gets the set's sample count (Rev 3 requires it): longer traces are cut, shorter ones zero-padded, with a warning.

Rev 3 to Rev 2: the inverse mapping, plus:

- Source Description blocks become GH#N blocks (line, point, index, set; vibrator fields); every other general header block (text, CRS, position, additional source info, vendor) is dropped and listed once by type. GH#3 (time zero, sizes, recording modes) is dropped.

- Trace header blocks after THE#1 (positions, source, time stamp, vendor) are dropped and listed once by type: a Rev 2 extension means something by its position, a Rev 3 block by its type byte, so a reader would take one for something else. THE#1's receiver station and sensor type are written to the Rev 2 extension #1; its Rev 3 fields (reshoot, group, depth index, extended trace number, sensor moving, physical unit) are dropped.

- A trace's start that only its Timestamp states (the channel set starts at 0) becomes the set's start time, rounded to 2 ms, and the end follows (start + samples × interval), when every trace of the set states the same and a header scan says so. A trace that does not keep its start (or loses part of it to the rounding) is counted in one warning per reason. The first timing word and the sample skew stay in the trace header and are not in the set's start, so the Rev 2 file's `t0Ms` is smaller by them. The record is then at least as long as the end of the data of such a set (start plus samples times interval, in whole ms, before the set's end is rounded): a shorter length, also one of 0, is raised and that is noted once. GH#1's length takes it when it can say it, else GH#2's.

- CSD fields Rev 2 has no place for (numSamples, filter phase and delay, physical unit, description) are dropped; MP = log2(DSM) in 1/1024 steps; times in 2 ms units, filters in whole Hz (notch tenths) are rounded.

- A trailer this module wrapped is unwrapped (a lossless round trip); any other Rev 3 trailer is dropped.

- A negative first timing word (signed in Rev 3, unsigned in Rev 2) is written as 0, with one warning giving the number of traces.

- Not representable (the record is skipped): more than 9999 channels in a set, a negative start time, a sample interval that is not the base scan interval / 2^k (k = 0..9), more than 99 skew blocks, more than 65535 extended or external blocks.

**SEG-2 to SEG-D** (`convertSeg2ToSegd`): one Rev 3 record (Rev 3.0 or 3.1 written directly; Rev 2.x through a Rev 3.0 temporary file and `convertSegdRevision`, whose notes apply). Traces sharing a sample interval, sample count, delay, trace type, stack, descaling factor and filters form a channel set; traces are written set by set (an info note says when that changes their order).

| SEG-D | From SEG-2 |
| --- | --- |
| GH#1 file number (GH#2 extended) | SHOT_SEQUENCE_NUMBER (file, else trace 0), else 1 |
| GH#1 date and time, GH#3 time zero | ACQUISITION_DATE / _TIME (UTC assumed) |
| GH#2 dominant sampling interval, record length | the first set's interval; the longest set's end time |
| Source Description (0x15 VIBRATOR, 0x16 DYNAMITE, 0x17 GUN, else 0x1F) + Position | SOURCE, source station / line, SOURCE_LOCATION: in the general header when every trace has the same source, else in each trace's extensions |
| CSD | channel type (0x10 seismic and DEAD, 0x11 RADAR_DATA, 0x30 UPHOLE, 0x70 TEST_DATA), DELAY, interval (whole µs), samples, DESCALING_FACTOR / STACK as the descale multiplier (else 1), STACK, ALIAS_FILTER, LOW_CUT_FILTER, NOTCH_FREQUENCY |
| demux header | CHANNEL_NUMBER (else the position in the file), trace edit 2 for DEAD |
| THE#1 | LINE_ID and RECEIVER_STATION_NUMBER (when numeric), RECEIVER type as sensor type (1 HYDROPHONE, 2 `VERTICAL_`, 3 `SV_` (inline), 4 SH_HORIZONTAL_GEOPHONE (crossline), 6 ACCELEROMETER) |
| Position (trace extension) | RECEIVER_LOCATION (z plus DATUM) |
| external header | every file string, as `KEYWORD value` lines |
Coordinates are SEG-2's local ones (in its UNITS); no CRS block is written. Rev 2.x has no place for the Position blocks, so there the coordinates are dropped and the log says so. Trace strings without a slot are listed in one info note. Format (`SegdConvertOptions.format`, "keep"): 8036 for 16-bit integers, 8038 for 32-bit, 8058 for formats 3 and 4 (and 16-bit integers mixed with them), 8080 for doubles or 32-bit integers mixed with floats (8058 before Rev 3).

### `SegdTargetFormat`

```nim fragment
SegdTargetFormat = enum
  tfKeep = "keep", ## Each record's own (8080 becomes 8058 before Rev 3, 90xx its 80xx twin
                    ## before Rev 3.1).
  tf8015 = "8015", tf8022 = "8022", tf8024 = "8024", tf8036 = "8036",
  tf8038 = "8038", tf8042 = "8042", tf8044 = "8044", tf8048 = "8048",
  tf8058 = "8058", tf8080 = "8080", tf9036 = "9036", tf9038 = "9038",
  tf9058 = "9058", tf9080 = "9080"
```

The sample format `convertSegdRevision` writes: "keep", or a format code. The values' ordinals are not the format codes (they are 0, 1, 2, ...); use the names.

### `SegdConvertOptions`

```nim fragment
SegdConvertOptions = object
  revision*: SegdRevision = (major: 3'u8, minor: 0'u8) ## Target revision: 2.0, 2.1, 3.0 or 3.1.
  format*: SegdTargetFormat = tfKeep ## Target sample format; "keep" keeps each record's (8080 becomes 8058
                                     ## before Rev 3, a 90xx format its 80xx twin before Rev 3.1).
  twosComplement8015*: bool = false ## Decode 8015 as two's complement when re-encoding.
```

Options of `convertSegdRevision`.

### `SegdRecordScan`

```nim fragment
SegdRecordScan = object
  setSamples*: seq[seq[int]] ## Samples per trace of each channel set, `[scan type][set]`: the
                             ## longest trace (-1 when the set has no trace).
  rev2Trailer*: int          ## Rev 3: blocks of a wrapped Rev 2 trailer (see the module doc), or -1.
  orphans*: int              ## Traces naming a channel set no descriptor has (the record is skipped).
  setStartsUs*: seq[seq[float64]] ## Rev 3: the start time that the Timestamp blocks of a channel set's
                                  ## traces state, `[scan type][set]`, in microseconds after the shot
                                  ## (`traceStartUs`: without the first timing word and the sample skew).
                                  ## NaN when the traces differ, when one does not say its shot, or when
                                  ## no trace of the set has a Timestamp. Empty for Rev 1/2.
```

What a record's headers do not say exactly (see `scanSegdRecords`).

### `targetFormat`

```nim fragment
func targetFormat(f: SegdSampleFormat): SegdTargetFormat
```

The target format that writes `f`.

Raises nothing.

### `scanSegdRecords`

```nim fragment
proc scanSegdRecords(src: RecordSource; twosComplement8015 = false;
                     progress: Progress = nil): seq[SegdRecordScan]
```

A headers-only pass over every record. A record's headers are written before its traces and trailer are read, but some header values depend on them: Rev 2 descriptors do not hold sample counts exactly (real data counts both end points), a wrapped Rev 2 trailer sets the Rev 2 trailer block count, and a Rev 3 channel set whose traces have Timestamp blocks leaves its start time to them. Raises `SegCancelledError` when `progress` (called about every MiB, see `Progress`) returns false.

Raises: SegCancelledError, SegTruncatedError.

### `convertSegdRevision`

```nim fragment
proc convertSegdRevision(src: RecordSource; sink: RecordSink;
                         opts = SegdConvertOptions();
                         scan: seq[SegdRecordScan] = @[];
                         progress: Progress = nil): DiagLog
```

Converts the SEG-D stream at `src` to revision `opts.revision` on `sink` (see the module doc). Sample bytes are copied unchanged unless the record's format changes. `scan`, from `scanSegdRecords`, must be of the same data: one of other data writes wrong starts. (`convertSegdRevision(path, ...)` makes its own.) It gives Rev 1/2 to Rev 3 each channel set's exact sample count and Rev 3 to Rev 2 the unwrapped trailer size and the start times that Timestamps state. Without it the descriptors' times decide, traces that differ are adjusted and stated starts are lost (each with a warning), and Rev 3 trailers are dropped. The reader's, the writer's and the conversion's diagnostics are all in the result; a fatal one means the output is incomplete. `progress` is called about every MiB of input (see `Progress`); when it returns false the conversion stops with a fatal `dcCancelled` diagnostic.

Raises: Exception.

### `convertSegdRevision`

```nim fragment
proc convertSegdRevision(srcPath, dstPath: string; opts = SegdConvertOptions();
                         progress: Progress = nil): DiagLog
```

Converts the SEG-D disk file `srcPath` to `dstPath` (see the stream version). Never raises: problems, including I/O failures, are in the result. The output is written to a new temporary file next to `dstPath` and renamed when complete. `progress` spans the header scan and the conversion (see `convertFile`); when it cancels, the result holds a fatal `dcCancelled` diagnostic and nothing is written.

Raises nothing.

### `convertSeg2ToSegd`

```nim fragment
proc convertSeg2ToSegd(srcPath, dstPath: string; opts = SegdConvertOptions();
                       progress: Progress = nil): DiagLog
```

Converts the SEG-2 file `srcPath` to the SEG-D file `dstPath`, Rev 2.0, 2.1, 3.0 or 3.1 (`opts.revision`; see the module doc), as one record (Rev 2: converted from a temporary Rev 3 file). Never raises: problems, including I/O failures, are in the result. The output is written to a new temporary file next to `dstPath` and renamed when complete. `progress` spans every pass (see `convertFile`); when it cancels, the result holds a fatal `dcCancelled` diagnostic and nothing is written; so does an input cut short (`dcTruncated`) or one whose read failed (`dcIo`) while it is converted. A cut or failed read met while `srcPath` is opened fails the open instead: a fatal `dcIo` line with the open's words. A failure closing the output is logged after any write error.

Raises nothing.

## parseSEG/convert/tosegy

Conversion to SEG-Y. `convertFile` (`convert.nim`) dispatches here for `target = skSegy`.
- `convertSegy`: SEG-Y to SEG-Y, with a new revision (0, 1, 2.0 or 2.1), byte order and/or sample format. Headers are carried over. Structures the target revision lacks (extended text before Rev 1; Trace Header Extension 1, proprietary headers and trailers before Rev 2) are dropped, and each kind of loss is logged once. Bytes whose meaning the revision changes are rewritten:
- to a later revision: what the input's revision leaves unassigned and the target defines is cleared (Rev 0: binary header bytes 3261-3600 and trace header bytes 181-240; Rev 1: binary 3261-3300 and 3507-3532), so vendor data there is not read as a field;

- to Rev 0: the time scalar is applied to the times of trace bytes 95-114, which become whole ms (rounded; clamped beyond ±32767, with a warning), and bytes 181-240 are cleared. A Layout stanza is lost with the extended text, with a warning: the fields it moved stay put;

- before Rev 2: a sample count or interval held in the Rev 2 extended fields moves to the 16-bit ones; a trace whose count or interval does not fit them is skipped with an error (a fixed-length file of such traces is refused). The binary header's trace count, when the

input declared one, becomes the number written, and its sample count the largest of the traces written (left as the source wrote it when every trace was skipped: a variable file's flag does not require 0). Cards 39 and 40 name the target revision when it differs from the source. A card that held anything other than blanks or a standard revision or end text is a warning, the old text quoted. A trace identification code is kept as stored.

- `convertSegdToSegy`: SEG-D (Rev 1, 2.x, 3.x) to SEG-Y. Every record's traces go out in file order, one SEG-Y trace per SEG-D trace (auxiliary traces included, with their trace identification code). The mapping is the table below. Dead traces (SEG-D edits 1 and 2 on non-auxiliary channels) keep code 2 in every revision. Everything SEG-Y has no place for (general, extended and external headers, vendor blocks, the general trailer) is reported, once per kind, as an info diagnostic.

- `convertSeg2ToSegy`: SEG-2 to SEG-Y, one SEG-Y trace per SEG-2 trace (table below).

Samples go through float64 (exact for every SEG-D and SEG-Y format) and are re-encoded in the target format. The default (`format = stKeep`) picks a lossless one: 8048 → 1 (IBM), 8036 → 7 (int24, Rev 2) or 2, 8038 → 2, 8080 → 6 (Rev 2) or 5, everything else → 5 (IEEE float32, exact for the SEG-D binary-exponent formats). Values are the recorded ones unless `applyDescale` multiplies by the channel set's MP factor (Rev 1/2) or descale multiplier (Rev 3), giving millivolts. A value that does not fit the target format zeroes its trace, with an error diagnostic.

The trace's `TraceKeys` are written as `writeTrace(w, keys, samples)` writes them (one builder serves both), so `openSeismic` reads the same keys from the output; the fields that are not keys follow:

| SEG-Y field | SEG-D source |
| --- | --- |
| traceSeqLine, traceSeqFile | running trace count (1-based) |
| fieldRecord (Ext1 extFieldRecord) | file number |
| traceNumberInField, traceInEnsemble | trace number (Rev 3: with extTraceNumber) / index in record |
| energySourcePoint, or shotpointNumber with shotpointScalar | source point (a fractional one in the scaled shotpoint alone; Rev 0: rounded) |
| traceIdCode | dead 2, else by channel and sensor (Rev 0 seismic 1, unsupported codes 0) |
| numSamples, sampleInterval (Ext1 `ext*`) | trace sample count, channel set interval (µs) |
| delayRecordingTime, timeScalar | `TraceKeys.t0Ms` (ms; Rev 0: whole ms, no scalar) |
| sourceX/Y, groupX/Y, cdpX/Y, offset (scaled; Ext1 f64) | `TraceKeys` coordinates, offset, midpoint |
| receiverElevation, sourceSurfaceElevation (scaled; Ext1 f64) | `TraceKeys` z |
| year, dayOfYear, hour, minute, second, timeBasisCode (Ext1 nanoseconds) | UTC clock |
The UTC clock comes from the trace keys. For a first-sample clock, subtract the delay. An unknown delay is written as zero and noted once per file.

What a field cannot hold is reported: a start time or source point that was rounded (once, as info), start times beyond the delay recording time (a warning with the number of traces), a trace whose sample count or interval needs Rev 2 (an error; the trace is skipped).

Rev 2 targets also get a proprietary trace header `PSEGD001` and a `((SEG:Layout))` stanza describing it (source/receiver line, point and index; sensor type; component; SEG-D record, channel set and channel type). SEG-Y readers that honour Layout stanzas, this library included (`fieldValue(file, trace, "rec_line")`), read those values back.

SEG-2 to SEG-Y (the SEG-D rules above for formats, losses, Ext1 and the `PSEGD001` header apply; record 0, channel set -1):

| SEG-Y field | SEG-2 source |
| --- | --- |
| fieldRecord, traceNumberInField | SHOT_SEQUENCE_NUMBER; CHANNEL_NUMBER (else the trace's position) |
| ensembleNumber, traceInEnsemble | CDP_NUMBER; CDP_TRACE (else the position) |
| energySourcePoint, or shotpointNumber with its scalar | SOURCE_STATION_NUMBER |
| traceIdCode | TRACE_TYPE: DEAD 2, UPHOLE 5, TEST_DATA -1 (other), else the RECEIVER component (12-14) or 1 (Rev 0: 1 and 0 for the codes it lacks) |
| numVertSummed, instrumentGainConstant | STACK, FIXED_GAIN |
| delayRecordingTime; source/group/totalStatic; timeScalar | DELAY; STATIC_CORRECTIONS (s to ms, with the one time scalar that holds them all; Rev 0: whole ms) |
| alias, low-cut, high-cut, notch filter fields | ALIAS_FILTER, LOW_CUT_FILTER, HIGH_CUT_FILTER, NOTCH_FREQUENCY |
| coordinates, offset, elevations | `TraceKeys` (`SOURCE_` / RECEIVER_LOCATION, z plus DATUM); receiver/sourceDatumElevation: DATUM |
| transduction constant, units (mV) | DESCALING_FACTOR / STACK |
| year ... second (Ext1 nanoseconds) | ACQUISITION_DATE / _TIME (time basis left 0: SEG-2 gives no zone) |
| binary traceSorting, measurementSystem, impulsePolarity | TRACE_SORT, UNITS (METERS 1, FEET 2), trace 0's POLARITY (1 → 2, -1 → 1) |
| textual header | the file strings, one per card (NOTE: one card per line) |
SEG-2 samples go out in one format: their own (1 → 3, 2 → 2, 3 and 4 → 5, 5 → 6 in Rev 2), int32 for mixed integer formats, else float64 (Rev 2) or float32. Trace strings with no slot are listed in one info note.

### `SegyTargetFormat`

```nim fragment
SegyTargetFormat = enum
  stKeep = (0, "keep"), ## SEG-Y input: its own format. SEG-D input: one that holds every
                         ## record's samples exactly (see the module doc).
  st1 = (1, "1"), st2 = (2, "2"), st3 = (3, "3"), st4 = (4, "4"),
  st5 = (5, "5"), st6 = (6, "6"), st7 = (7, "7"), st8 = (8, "8"),
  st9 = (9, "9"), st10 = (10, "10"), st11 = (11, "11"), st12 = (12, "12"),
  st15 = (15, "15"), st16 = (16, "16")
```

The SEG-Y sample format `convertFile` writes: "keep", or a format code (each value's ordinal is its code; 13 and 14 are undefined).

### `ConvertOptions`

```nim fragment
ConvertOptions = object
  revision*: SegyRevision = (major: 2'u8, minor: 1'u8) ## Defaults to Rev 2.1. For sharing, set `SegyRevision(major: 1)`. See
                                                       ## reader compatibility in docs/support.md.
  byteOrder*: ByteOrder = boBig ## Target byte order.
  format*: SegyTargetFormat = stKeep ## Target sample format ("keep": keep or choose).
  textEncoding*: TextEncoding = teEbcdic ## SEG-D → SEG-Y: the textual header's encoding.
  applyDescale*: bool = false ## SEG-D: write millivolts (MP factor / descale multiplier).
  stationHeader*: bool = true ## SEG-D → SEG-Y Rev 2: the `PSEGD001` header and Layout stanza.
  target*: SeismicKind = skSegy ## `convertFile`'s output standard: SEG-Y (the fields above), SEG-D
                                ## (`segd`; from SEG-D or SEG-2 input) or SEG-2 (`seg2`; from any input).
  segd*: SegdConvertOptions  ## SEG-D output: revision and sample format.
  seg2*: Seg2ConvertOptions  ## SEG-2 output: byte order, sample format and vendor maps.
  vendors*: VendorRegistry ## Vendor maps whose `(deadTraceEdit)` codes mean a dead SEG-D trace, as
                           ## `OpenOptions.vendors` reads them: trace identification code 2 in SEG-Y. With
                           ## maps here, `convertFile` uses them for SEG-2 output too, in place of
                           ## `seg2.vendors`. A SEG-D output keeps each trace's edit code. Nothing else of
                           ## a map is used.
```

Target settings. The defaults give SEG-Y Rev 2.1, big-endian, EBCDIC text, a lossless sample format and recorded (not descaled) values.

### `targetFormat`

```nim fragment
func targetFormat(f: SampleFormat): SegyTargetFormat
```

The target format that writes `f`.

Raises nothing.

### `convertSegy`

```nim fragment
proc convertSegy(src: RecordSource; sink: RecordSink; opts = ConvertOptions();
                 progress: Progress = nil): DiagLog
```

Rewrites the SEG-Y file at `src` with the target revision, byte order and format of `opts` (`stKeep` keeps the input format). The reader's, the writer's and the conversion's diagnostics are all in the result; a fatal one means the output is incomplete. `progress` is called about every MiB of input (see `Progress`); when it returns false the conversion stops with a fatal `dcCancelled` diagnostic.

A new revision changes what some header bytes mean, so those are rewritten (see the module doc); what the target cannot hold is reported, never dropped silently. A trace count the input's binary header declared becomes the number of traces written.

Raises: ValueError, ValueError.

### `convertSegdToSegy`

```nim fragment
proc convertSegdToSegy(src: RecordSource; sink: RecordSink;
                       opts = ConvertOptions();
                       recordFormats: set[SegdSampleFormat] = {};
                       progress: Progress = nil): DiagLog
```

Converts the SEG-D stream at `src` to one SEG-Y file (see the module doc for the mapping). Rev 2 targets also carry float64 coordinates, offsets and midpoints in Trace Header Extension 1, and line and point in a `PSEGD001` header (`stationHeader`). A first-sample Timestamp gives the clock after subtracting its known delay. An unknown delay is written as zero and noted once per file. `recordFormats`, the formats of all records (from a header scan; `convertFile` does one), lets the default format choice hold every record exactly. Without it, the first nonempty trace's record decides. Traces with zero samples are skipped with an error. When every trace was empty, the fatal line says so. A stream with no traces keeps "the SEG-D stream has no traces; nothing written". Either way every written trace is checked after encoding, and traces not written exactly are counted in a warning. The reader's, the writer's and the conversion's diagnostics are all in the result; a fatal one means the output is incomplete. `progress` as for `convertSegy`.

Raises: SegTruncatedError, ValueError.

### `convertSeg2ToSegy`

```nim fragment
proc convertSeg2ToSegy(f: SeismicFile; sink: RecordSink;
                       opts = ConvertOptions(); progress: Progress = nil): DiagLog
```

Converts the SEG-2 file `f` (opened with `keys = true`) to one SEG-Y file (see the module doc for the mapping). Undecodable traces and traces with zero samples are skipped with an error. When every trace was empty, the fatal line says so. A file with no decodable traces keeps its line. The index's, the writer's and the conversion's diagnostics are all in the result; a fatal one means the output is incomplete, and the caller removes the sink. However the conversion ended, the source's live stop is asked once after it: a cut or a failed read (`cutShort`, `readFailed`), including one the reads did not meet because the cache still held the bytes, is the one fatal line (`dcTruncated` or `dcIo`), which says what happened to the source and nothing about the sink. A conversion that ended for another cause (a cancel, a write error on the sink, no decodable trace) keeps that cause as its fatal line. Raises `ValueError` when `f` is not SEG-2 or has no keys. `progress` as for `convertSegy` (done: the share of traces written, in bytes of the file).

Raises: ValueError, CatchableError.

## parseSEG/io/diskio

Plain disk files as record sources and sinks.

A disk file is a byte stream with no physical records: reads return chunks of up to `maxLen` bytes, and tape marks written to a disk sink are counted but not stored (SEG disk files have none). For tape layouts on disk, use `tapeimage`.

### `DiskSource`

```nim fragment
DiskSource {.acyclic.} = ref object of RecordSource
```

Reads a disk file as a byte stream, in chunks; seeks to skip. Acyclic (it refers to nothing that could lead back to it): it may be released on another thread than the one that opened it.

### `DiskSink`

```nim fragment
DiskSink {.acyclic.} = ref object of RecordSink
```

Writes records back to back into a disk file; tape marks are dropped. Acyclic, as `DiskSource`. Records are collected in a buffer of `SinkBufferSize` bytes and written when it is full and on `close`, so the file is complete only then.

### `SinkBufferSize`

```nim fragment
SinkBufferSize = 1048576
```

Bytes a `DiskSink` collects before it writes them. One write per record cost two system calls per trace (stdio's own buffer is 4 KiB): 0.96 s of system time per GB of 8 kB traces, against 0.13 s in 1 MiB writes.

### `openDiskSource`

```nim fragment
proc openDiskSource(path: string): DiskSource
```

Opens `path` for reading. Raises `IOError` if it cannot be opened.

Raises: IOError.

### `size`

```nim fragment
func size(s: DiskSource): int64
```

The file's size when opened; -1 for a pipe or device.

Raises nothing.

### `readRecordImpl`

```nim fragment
method readRecordImpl(s: DiskSource; buf: var seq[byte]; maxLen: int): RecordKind
```

Returns up to `maxLen` bytes; `rkEndOfData` at the end of the file. Raises `IOError` after close.

Raises: CatchableError.

### `hasRecordBoundaries`

```nim fragment
method hasRecordBoundaries(s: DiskSource): bool
```

A byte stream.

Raises nothing.

### `seekForward`

```nim fragment
method seekForward(s: DiskSource; n: int64): int64
```

Seeks ahead; -1 for a pipe or device. Raises `IOError` after close.

Raises: CatchableError.

### `close`

```nim fragment
method close(s: DiskSource)
```

Closes the file; harmless when already closed.

Raises: CatchableError.

### `openDiskSink`

```nim fragment
proc openDiskSink(path: string): DiskSink
```

Creates (or truncates) `path` for writing. Raises `IOError` on failure.

Raises: IOError.

### `writeRecordImpl`

```nim fragment
method writeRecordImpl(s: DiskSink; data: openArray[byte])
```

Appends the bytes. Raises `IOError` on a write failure, after failure or after close.

Raises: CatchableError.

### `writeTapeMarkImpl`

```nim fragment
method writeTapeMarkImpl(s: DiskSink)
```

Discards a tape mark. Raises `IOError` after a write failure or close.

Raises: CatchableError.

### `patch`

```nim fragment
proc patch(s: DiskSink; at: int; data: openArray[byte])
```

Overwrites bytes at `at` already accepted by `writeRecord` (the back-patching of counts known at the end, as `MemSink.patch`). Bytes still in the buffer are patched there; bytes already flushed are patched in the file, and the file position returns to the end of what was flushed. Raises `IndexDefect` when the range is outside what was written, and `IOError` on a write failure, after failure or after close.

Raises: IOError, IOError.

### `close`

```nim fragment
method close(s: DiskSink)
```

Writes the buffered records and closes the file. Raises `IOError` when bytes did not reach it, now or in an earlier write (the file is closed all the same). Repeated close calls are harmless.

Raises: CatchableError.

## parseSEG/io/filecopy

Write the original bytes of disk files as tape blocks.

### `copySegd`

```nim fragment
proc copySegd(srcPath: string; sink: RecordSink; tapeMarkPerRecord = true;
              includeLabel = true; progress: Progress = nil): DiagLog
```

Writes each demultiplexed SEG-D shot's headers, individual traces and trailer as separate blocks. Writes a mark after each shot or, with `tapeMarkPerRecord = false`, one after the file. The storage unit label is optional and has its own block. Accepts variable-block input. Each trace block is the size of the trace, including its headers. To read blocks over 4 MiB from a device, increase `maxBlockSize` in `newDeviceSource`. Returns a fatal diagnostic for malformed input, an input with no shots, or cancellation. A cut between whole shots looks complete unless a count is declared. Progress is checked at trace boundaries and at file end. A stop requested during a shot takes effect after that shot and its per-shot mark. Sink exceptions propagate unchanged. The caller owns the sink and its end marks.

Raises: CatchableError, OSError, IOError, CatchableError, Exception.

### `copySegy`

```nim fragment
proc copySegy(srcPath: string; sink: RecordSink; includeLabel = true;
              progress: Progress = nil): DiagLog
```

Copies SEG-Y to blocks: optional tape label, text header, binary header, extended text records, individual traces and trailer records. Emits one file mark after success. Each trace block is the size of the trace, including its headers. To read blocks over 4 MiB from a device, increase `maxBlockSize` in `newDeviceSource`. Returns fatal diagnostics for malformed input or cancellation between blocks. A cut between whole traces looks complete unless the header declares the count. Sink exceptions propagate unchanged. The caller owns the sink and its end-of-data marks.

Raises: CatchableError, OSError, IOError, CatchableError, Exception.

## parseSEG/io/memsource

Files whose bytes are reached in memory: a disk file mapped (`private/filemap`), or unmapped, read into parseSEG's own cache (`private/readcache`); or no file at all, bytes the caller handed over (`openMemorySource`).

A `MemFileSource` is a byte-stream `RecordSource` over such a file: it skips forward in O(1), so a header-only walk touches only the pages that hold headers, and `memory` gives zero-copy access to any byte for random trace reads. Offsets are 64-bit, so files larger than 4 GB (or than RAM) work: the OS pages the mapping in on demand.

How the bytes are reached is a `FileAccess`. Mapped, a read is a page fault the OS answers. A file cut short by another program while it is mapped does not end the program (POSIX): a read of a page past its new end gets zeros instead of `SIGBUS`, and `readable` says where the bytes still in the file end. Record reads stop there. The file's descriptor stays open with the map for this. On Windows a mapped file cannot be cut, and a mapped read that fails (an I/O error) does not end the program either: the whole file reads as gone until it is opened again. Built with `-d:parseSegNoMapGuard` there is no `SIGBUS` handler (Windows: no exception handler): such a read ends the program, and `cutShort` still finds a cut. Unmapped, nothing is mapped from the file: its bytes are read with `pread` (Windows: `ReadFile` at an offset) into a region laid out like the file, in few, large requests, and a read that fails (a network share gone) or meets a cut is a failed read like any other, with no signal involved; a later read tries again.

On Windows both ways open the file shared with every other program (read, write and delete): a recorder may keep writing to it, and it may be renamed or appended to while it is open. A map's reads cover the size at open (`size`); what is appended later is not read. See the viewer guide for what the OS still refuses another program while a map exists.

A source made from bytes (`openMemorySource`) owns them and reads them in place: nothing is copied, mapped or registered with the cut guard (the bytes cannot be cut), and no file system access happens. It reads like a mapped file, from any number of threads.

### `DefaultMapChunk`

```nim fragment
DefaultMapChunk = 65536
```

Largest chunk a read returns. Small chunks keep a header walk from copying (and paging in) the sample bytes it skips.

### `FileAccess`

```nim fragment
FileAccess = enum
  faAuto, ## Reads network files unmapped. Linux and macOS map other files,
           ## including those the OS cannot place. On Windows a failed mapped
           ## read stops the whole file until reopened (POSIX: the cut falls to
           ## the faulting page), yet only a fixed drive with a direct drive
           ## letter whose device cannot be hot-plugged, on a bus other than USB,
           ## FireWire, SD or MMC, qualifies. USB and hot-pluggable disks, RAM
           ## disks, cloud placeholders and volumes the OS cannot query are read
           ## unmapped.
  faMapped, ## Memory-mapped: the OS pages the file in on demand, and reads are
             ## as fast as memory once it is cached. A read the OS cannot do (a
             ## share gone) faults; the guard turns that into failed reads for as
             ## long as the file stays open (`readFailed`), and a read that waits on
             ## a hung share waits inside the fault. On POSIX the cut falls to the
             ## faulting page. On Windows the whole file reads as gone (a vectored
             ## exception handler that keeps the NTSTATUS), except with
             ## `-d:parseSegNoMapGuard`.
  faUnmapped ## Read with `pread` into parseSEG's own cache (64 MiB a file, in
             ## 64 KiB blocks; reads ahead up to 16 MiB while reads go forward, and a
             ## read of many traces is one request per 8 MiB of them). No map, no
             ## fault, no signal handler: a failed read fails that call (sample rows
             ## `dcIo`, header calls `IOError`) and the next call reads again. Costs
             ## a copy of every byte read and a system call per request: on a local
             ## disk slower than a map (see the guide), on a share a small part of
             ## what the round trips and the link cost.
```

How a file's bytes are reached (`OpenOptions.access`, `openMemFileSource`).

### `MemFileSource`

```nim fragment
MemFileSource {.acyclic.} = ref object of RecordSource
```

A disk file, mapped or unmapped. It holds no reference that could lead back to it, and says so (`acyclic`): ORC never lists it as a possible cycle root, so one opened on one thread may be released on another.

### `DefaultAccess`

```nim fragment
DefaultAccess = faAuto
```

The access of an open that names none: `faAuto`, or `faUnmapped` in a build with `-d:parseSegUnmapped` (every file unmapped unless an open says otherwise; `nim testUnmapped` runs the suite so).

### `openMemFileSource`

```nim fragment
proc openMemFileSource(path: string; writable = false; chunk = DefaultMapChunk;
                       access = DefaultAccess): MemFileSource
```

Opens `path` (read-only unless `writable`), mapped or unmapped as `access` says (see `FileAccess`; `faAuto` asks the OS once where the file lies). Raises `IOError` or `OSError` if it cannot be opened, mapped, or its region reserved. An empty file maps nothing and reads as end of data.

Raises: CatchableError, OSError, IOError.

### `access`

```nim fragment
proc access(s: MemFileSource): FileAccess
```

How the file's bytes are reached: `faMapped` or `faUnmapped` (an open with `faAuto` resolved it); `faMapped` for bytes in memory (`isMemory`), which are reached in place.

Raises nothing.

### `size`

```nim fragment
proc size(s: MemFileSource): int64
```

File size in bytes, as mapped.

Raises nothing.

### `readable`

```nim fragment
proc readable(s: MemFileSource): int64
```

The bytes that can be read: `size`, or less once the file was found cut short while mapped (a read reached a page past its new end, or `cutShort` asked). The bytes from there on read as zeros.

Raises nothing.

### `cutShort`

```nim fragment
proc cutShort(s: MemFileSource): bool
```

The file was found shorter than it was opened: this asks the OS for its size (`fstat`, about 0.5 µs) and, when it is less, records the cut as a read past it would (`readable`). Also true when an earlier check already recorded a shorter file. False when a read failed and the size is unchanged (`readFailed`): that is an I/O error, not a cut. False for an empty or closed source, and for a mapped one on Windows (where a mapped file cannot be cut; a failed read there is `readFailed`).

Raises nothing.

### `readFailed`

```nim fragment
proc readFailed(s: MemFileSource): bool
```

Mapped: the bytes from `readable` on are gone because a read of them failed (an I/O error: a network share that went away, a disk error), not because the file is shorter: its size was unchanged when the read faulted. Like a cut, it lasts as long as the map: open the file again. Unmapped: a `pread` that failed; later reads try again, and this stays true: the editor refuses edits until the file is opened again.

Raises nothing.

### `memory`

```nim fragment
proc memory(s: MemFileSource): ptr UncheckedArray[byte]
```

The file's bytes, byte `i` at `memory[i]` (nil for an empty file). Valid until `close`. Bytes from `readable` on read as zeros. Unmapped, only bytes held in `readCache` (`private/readcache.hold`) are the file's.

Raises nothing.

### `flush`

```nim fragment
proc flush(s: MemFileSource)
```

Writes modified pages of a writable mapping back to the file (unmapped: the written bytes to the device, `fsync`; raises `IOError` when it fails). Raises `IOError` when a failed read replaced the map (Windows: its range holds zeros, not the file).

Raises: IOError, OSError.

### `readRecordImpl`

```nim fragment
method readRecordImpl(s: MemFileSource; buf: var seq[byte]; maxLen: int): RecordKind
```

Returns at most `chunk` (and `maxLen`) bytes, stopping at `readable`. Unmapped, raises `IOError` when the read fails.

Raises: CatchableError.

### `hasRecordBoundaries`

```nim fragment
method hasRecordBoundaries(s: MemFileSource): bool
```

A byte stream.

Raises nothing.

### `seekForward`

```nim fragment
method seekForward(s: MemFileSource; n: int64): int64
```

Advances without reading, up to `readable`.

Raises: CatchableError.

### `close`

```nim fragment
method close(s: MemFileSource)
```

Unmaps or frees the bytes; harmless when already closed.

Raises: CatchableError.

## parseSEG/io/rawcopy

Copies one section of a tape without interpreting seismic data.

### `RawCopyEnd`

```nim fragment
RawCopyEnd = enum
  rceIncomplete,            ## No end reached (the copy failed or was cancelled).
  rceTapeMark,              ## The copy stopped after consuming a tape mark.
  rceBlankTape ## The input reported end of recorded data. Check `blocks`: the
               ## last section may hold data and lack its mark.
```

How far a raw tape copy got.

### `RawCopyResult`

```nim fragment
RawCopyResult = object
  endedBy*: RawCopyEnd       ## How the copy ended.
  bytes*: int64              ## Total payload bytes accepted.
  blocks*: int64             ## Number of data blocks accepted.
  largestBlock*: int         ## Largest data block in bytes, or zero when empty.
```

Data accepted by the sink during this call, excluding tape marks. A sink may buffer: the data is stored only when its `close` returned without an error.

### `copySection`

```nim fragment
proc copySection(dev: TapeDevice; sink: RecordSink; copied: var RawCopyResult;
                 maxBlockSize: Positive = DefaultMaxBlockSize;
                 progress: Progress = nil)
```

Copies blocks from the current head to the next tape mark or blank tape. Consumes a tape mark without writing it. Consecutive marks delimit empty sections. The caller owns both handles.

Resets `copied` on entry and updates it after each successful write. Read and write errors propagate unchanged. A block larger than `maxBlockSize` bytes raises the device's `IOError`.

On return the whole section is in the sink and its mark, if present, is consumed. At `rceBlankTape`, check `blocks`. The last section may hold data and lack its mark. A failed `close` loses only the output.

If the copy raises, including on cancellation, the output is incomplete and the head is inside the section. Discard the output. To retry section `n` (counting from one), call `dev.rewind()`, then `dev.spaceFiles(n - 1)` and copy into a new file.

`progress` reports copied bytes (total unknown) before the first read and about every MiB. Returning false there raises `SegCancelledError` before the next read. A last call with `(-1, -1)` reports completion. Its answer is ignored because the section is complete.

Raises: SegCancelledError, CatchableError.

### `copySection`

```nim fragment
proc copySection(dev: TapeDevice; sink: RecordSink;
                 maxBlockSize: Positive = DefaultMaxBlockSize;
                 progress: Progress = nil): RawCopyResult
```

Copies one tape section and returns its end and block counts. Follows the contract of the overload that takes `copied`. Use that one to retain the counts on failure or cancellation.

On return the whole section is in the sink and its mark, if present, is consumed. At `rceBlankTape`, check `blocks`. The last section may hold data and lack its mark. A failed `close` loses only the output.

If the copy raises, including on cancellation, the output is incomplete and the head is inside the section. Discard the output. To retry section `n` (counting from one), call `dev.rewind()`, then `dev.spaceFiles(n - 1)` and copy into a new file.

Raises: SegCancelledError, CatchableError.

## parseSEG/io/records

Record I/O: the medium-independent layer between storage and the SEG format codecs.

A `RecordSource` yields a sequence of physical records (tape blocks), tape marks and finally end-of-data. A `RecordSink` accepts the same. Disk files have no physical records: their sources return byte chunks (`hasRecordBoundaries` is false) and their sinks ignore tape marks.

Backends subclass `RecordSource`/`RecordSink` and override the `*Impl` methods; the non-virtual `readRecord`/`writeRecord`/`writeTapeMark` procs do the shared bookkeeping (counters, end-of-data detection). Use each backend instance from one thread at a time.

An override must be GC-safe: keep its state in the object's fields, not in a global that uses GC'ed memory (a string, seq, `ref` or `Table`), and declare a callback type it calls `{.gcsafe.}`. One that touches no such global compiles without the pragma. Write `{.gcsafe.}` on it all the same: the compiler then names the global or call it cannot accept, and otherwise says only that the "base method is GC-safe", but the override is not.

Base methods declare `raises: [CatchableError]`: call sites take their exception handling from the base method, so a base that cannot raise makes callers skip cleanup when an override does raise (leaks under ORC).

`RecordCursor` turns a source into a byte stream for the format layer: exact-length reads that may span blocks but never cross a tape mark.

### `DefaultChunkSize`

```nim fragment
DefaultChunkSize = 1048576
```

Chunk size used by byte-stream sources when the caller does not ask for one.

### `RecordKind`

```nim fragment
RecordKind = enum
  rkData,                   ## A data record (or, for byte streams, a chunk of bytes).
  rkTapeMark,               ## A tape mark (file mark).
  rkEndOfData                ## End of recorded data: a double tape mark, end of file or blank tape.
```

What a read of one item gave (`readRecord`, `readBlock`).

### `RecordSource`

```nim fragment
RecordSource = ref object of RootObj
  name*: string              ## File path or device name, for diagnostics.
  offset*: int64             ## Medium offset of the next record (bytes read so far for devices).
  dataOffset*: int64         ## Medium offset of the first data byte of the last record read.
```

Base type of all record readers. The library's own sources hold nothing that leads back to them and are marked `{.acyclic.}`, so one opened on one thread may be released on another (ORC lists an object of a type that may be cyclic on the thread that drops a reference to it). Mark a source of your own `{.acyclic.}` too when it cannot form a cycle. `DeviceSource` is not marked: its `TapeDevice` may be yours.

### `RecordSink`

```nim fragment
RecordSink = ref object of RootObj
  name*: string              ## File path or device name, for diagnostics.
  offset*: int64             ## Medium offset where the next record will be written.
```

Base type of all record writers.

### `recordIndex`

```nim fragment
func recordIndex(s: RecordSource): int
```

Data records returned so far.

Raises nothing.

### `fileIndex`

```nim fragment
func fileIndex(s: RecordSource): int
```

Tape marks passed so far (end-of-data's second mark not included).

Raises nothing.

### `recordIndex`

```nim fragment
func recordIndex(s: RecordSink): int
```

Data records written so far.

Raises nothing.

### `fileIndex`

```nim fragment
func fileIndex(s: RecordSink): int
```

Tape marks written so far.

Raises nothing.

### `readRecordImpl`

```nim fragment
method readRecordImpl(s: RecordSource; buf: var seq[byte]; maxLen: int): RecordKind
```

Backend hook: reads the next item into `buf` (resized to the data length). Record-based media return one whole record regardless of `maxLen`; byte streams return up to `maxLen` bytes. Must set `s.dataOffset` to the data start and advance `s.offset` past the item.

Raises: CatchableError.

### `hasRecordBoundaries`

```nim fragment
method hasRecordBoundaries(s: RecordSource): bool
```

True if records are physical tape blocks; false for byte streams.

Raises nothing.

### `close`

```nim fragment
method close(s: RecordSource)
```

Releases the underlying file or device.

Raises: CatchableError.

### `seekForward`

```nim fragment
method seekForward(s: RecordSource; n: int64): int64
```

Backend hook for byte streams: advances `n` bytes without reading them (fewer at the end of the data) and returns how many were passed, or -1 if the backend cannot seek, so callers read and discard instead. Must advance `s.offset`. Record-based media never seek.

Raises: CatchableError.

### `writeRecordImpl`

```nim fragment
method writeRecordImpl(s: RecordSink; data: openArray[byte])
```

Backend hook: writes one record. Must update `s.offset`.

Raises: CatchableError.

### `writeTapeMarkImpl`

```nim fragment
method writeTapeMarkImpl(s: RecordSink)
```

Backend hook: writes one tape mark. Must update `s.offset`.

Raises: CatchableError.

### `close`

```nim fragment
method close(s: RecordSink)
```

Flushes and releases the underlying file or device.

Raises: CatchableError.

### `readRecord`

```nim fragment
proc readRecord(s: RecordSource; buf: var seq[byte]; maxLen = DefaultChunkSize): RecordKind
```

Reads the next record into `buf`. Two consecutive tape marks are reported as one `rkTapeMark` followed by `rkEndOfData`. After end-of-data every call returns `rkEndOfData` without touching the medium, even after close. Raises `IOError` on a disk or tape image closed before end-of-data, `IOError` or `OSError` on device failures and `SegFormatError` on a corrupt medium.

Raises: CatchableError.

### `atEnd`

```nim fragment
proc atEnd(s: RecordSource): bool
```

True once end-of-data has been returned.

Raises nothing.

### `writeRecord`

```nim fragment
proc writeRecord(s: RecordSink; data: openArray[byte])
```

Writes `data` as one record (appends it, for byte-stream sinks). Disk and tape image sinks raise `IOError` after a write failure or close.

Raises: CatchableError.

### `writeTapeMark`

```nim fragment
proc writeTapeMark(s: RecordSink; count: Positive = 1)
```

Writes `count` tape marks. Write 2 to mark end-of-data on tape. Disk and tape image sinks raise `IOError` after a write failure or close.

Raises: CatchableError.

### `RecordCursor`

```nim fragment
RecordCursor = object
```

Byte-stream view of a `RecordSource`. Reads span record boundaries but stop at tape marks, which the format layer must acknowledge with `skipTapeMark`.

### `initRecordCursor`

```nim fragment
proc initRecordCursor(src: RecordSource; chunkSize = DefaultChunkSize): RecordCursor
```

Creates a cursor reading from `src`.

Raises nothing.

### `source`

```nim fragment
proc source(c: RecordCursor): RecordSource
```

The record source this cursor reads from.

Raises nothing.

### `preferSmallReads`

```nim fragment
proc preferSmallReads(c: var RecordCursor)
```

Refill with what each read needs instead of whole chunks, as after a seek: for header-only walks, which skip most bytes.

Raises nothing.

### `stoppedAt`

```nim fragment
proc stoppedAt(c: var RecordCursor): RecordKind
```

What lies ahead: `rkData` if bytes are available, else the tape mark or end-of-data that blocks the stream.

Raises: CatchableError.

### `skipTapeMark`

```nim fragment
proc skipTapeMark(c: var RecordCursor)
```

Consumes a pending tape mark so reading can continue into the next file.

Raises: CatchableError.

### `offset`

```nim fragment
proc offset(c: RecordCursor): int64
```

Medium offset of the next unread byte (within the image file, for tape images).

Raises nothing.

### `remainingInRecord`

```nim fragment
proc remainingInRecord(c: RecordCursor): int
```

Unread bytes left in the current physical record (0 at a record start).

Raises nothing.

### `atRecordStart`

```nim fragment
proc atRecordStart(c: RecordCursor): bool
```

True if the next byte starts a physical record.

Raises nothing.

### `read`

```nim fragment
proc read(c: var RecordCursor; dst: var openArray[byte]): int
```

Reads up to `dst.len` bytes, stopping early only at a tape mark or end of data. Returns the number of bytes read.

Raises: CatchableError.

### `readExactly`

```nim fragment
proc readExactly(c: var RecordCursor; dst: var openArray[byte])
```

Reads exactly `dst.len` bytes or raises `SegTruncatedError` (with the offset where data ran out).

Raises: CatchableError, SegTruncatedError.

### `skip`

```nim fragment
proc skip(c: var RecordCursor; n: int64): int64
```

Passes over up to `n` bytes, stopping early only at a tape mark or end of data, and returns how many were passed. Byte streams that can seek (disk files, memory maps) skip without reading; other media read and discard.

Raises: CatchableError.

### `readRecordRest`

```nim fragment
proc readRecordRest(c: var RecordCursor): seq[byte]
```

Returns the unread rest of the current physical record (empty if at a record start). Used to keep padding or unparsed tails losslessly.

Raises nothing.

## parseSEG/io/tape_linux

Available on Linux.

Linux SCSI tape drives through the `st(4)` driver.

Open the non-rewinding device (`/dev/nst0`) so that closing between files does not rewind. The drive must be in variable-block mode (the default for most drives; `mt -f /dev/nst0 setblk 0`), so that each `read()`/`write()` transfers exactly one tape block. End-of-data positioning and spacing errors are untried on a physical drive.

### `LinuxTape`

```nim fragment
LinuxTape = ref object of TapeDevice
```

A tape drive of the Linux `st` driver (`openLinuxTape`).

### `openLinuxTape`

```nim fragment
proc openLinuxTape(path = "/dev/nst0"; write = false): LinuxTape
```

Opens a tape drive. A write open on protected media raises `TapeProtectedError`. Other open failures raise `OSError`.

Raises: TapeProtectedError, OSError.

### `position`

```nim fragment
method position(t: LinuxTape): int64
```

Asks the drive for its position with `MTIOCPOS`. Raises `OSError` on ioctl failure or `IOError` if the reported address is negative.

Raises: CatchableError.

### `status`

```nim fragment
method status(t: LinuxTape): TapeStatus
```

The drive's state from the `st` driver.

Raises: CatchableError.

### `readBlock`

```nim fragment
method readBlock(t: LinuxTape; buf: var openArray[byte]; n: var int): RecordKind
```

Reads one block. Raises `IOError` for a block larger than `buf` and `OSError` for a drive failure.

Raises: CatchableError.

### `writeBlock`

```nim fragment
method writeBlock(t: LinuxTape; data: openArray[byte])
```

Reports the early warning on `ENOSPC`. A short write only reports a full tape when the driver also reports end of medium. Other errors keep their I/O type.

Raises: CatchableError.

### `writeTapeMarks`

```nim fragment
method writeTapeMarks(t: LinuxTape; count: Positive)
```

Writes `count` marks. Linux st can report a mark that does not fit as `EIO` with its end-of-medium flag set. Some of the marks can be on the tape after the error.

Raises: CatchableError.

### `rewind`

```nim fragment
method rewind(t: LinuxTape)
```

Rewinds to BOT. Raises `OSError` on failure.

Raises: CatchableError.

### `spaceToEndOfData`

```nim fragment
method spaceToEndOfData(t: LinuxTape)
```

Positions at recorded end of data with the Linux `st(4)` `MTEOM` command.

Raises: CatchableError.

### `spaceFiles`

```nim fragment
method spaceFiles(t: LinuxTape; count: int)
```

Spaces over tape marks. Raises `TapeEndError` where the recorded data or the tape ends first, and `OSError` on another failure or where the driver does not know its file number.

Raises: CatchableError.

### `close`

```nim fragment
method close(t: LinuxTape)
```

Closes the device without rewinding.

Raises: CatchableError.

## parseSEG/io/tape_windows

Available on Windows.

Windows tape drives through the Win32 tape API (`\\.\TAPE0`).

Each `ReadFile`/`WriteFile` transfers one tape block (the drive should be in variable-block mode, block size 0). Tape marks surface as `ERROR_FILEMARK_DETECTED`, blank tape as `ERROR_NO_DATA_DETECTED`. Positioning, boundary errors and position reporting are untried on a physical drive.

A drive reports a reset or a changed tape once, to whichever call comes next, and the head can then stand at the beginning of the tape. Once any call has taken that report, writes raise `IOError` before anything reaches the drive. `rewind`, `spaceToEndOfData` or `proveAppendPoint` ends the refusal when it succeeds, and so does opening the drive anew. Reading, `spaceFiles`, `position` and `status` do not end it.

### `WindowsTape`

```nim fragment
WindowsTape = ref object of TapeDevice
```

A Win32 tape handle and the file number tracked since its last successful rewind.

### `openWindowsTape`

```nim fragment
proc openWindowsTape(path = r"\\.\TAPE0"; write = false): WindowsTape
```

Opens a tape drive. A write open on protected media raises `TapeProtectedError`. Other open failures raise `OSError`.

Raises: TapeProtectedError, OSError.

### `readBlock`

```nim fragment
method readBlock(t: WindowsTape; buf: var openArray[byte]; n: var int): RecordKind
```

Reads one block. Raises `IOError` for a block larger than `buf` and `OSError` for a drive failure.

Raises: CatchableError.

### `writeBlock`

```nim fragment
method writeBlock(t: WindowsTape; data: openArray[byte])
```

Writes one block. Raises `TapeFullError` on the early warning or physical overflow. The warning can accompany a block the drive has already written. Raises `IOError` and writes nothing while the drive's position is lost.

Raises: CatchableError.

### `writeTapeMarks`

```nim fragment
method writeTapeMarks(t: WindowsTape; count: Positive)
```

Writes `count` tape marks and reports the same media errors as `writeBlock`. The warning can accompany marks the drive has already written. Raises `OSError` if the drive reports a reset or another tape after the marks. Raises `IOError` and writes nothing while the drive's position is lost.

Raises: CatchableError.

### `rewind`

```nim fragment
method rewind(t: WindowsTape)
```

Rewinds to BOT. Raises `OSError` on failure.

Raises: CatchableError.

### `spaceToEndOfData`

```nim fragment
method spaceToEndOfData(t: WindowsTape)
```

Positions at recorded end of data with `SetTapePosition(TAPE_SPACE_END_OF_DATA)`.

Raises: CatchableError.

### `spaceFiles`

```nim fragment
method spaceFiles(t: WindowsTape; count: int)
```

Spaces over tape marks. Raises `TapeEndError` where the recorded data or the tape ends first, and `OSError` on another failure.

Raises: CatchableError.

### `position`

```nim fragment
method position(t: WindowsTape): int64
```

Queries the logical position. A failed query forgets the file number and raises `OSError`. A position outside the signed 64-bit range raises `IOError`.

Raises: CatchableError.

### `status`

```nim fragment
method status(t: WindowsTape): TapeStatus
```

Queries absolute tape position for BOT and returns the tracked file number, or -1 if unknown. Does not raise when a query reports a reset or another tape. Later writes are then refused.

Raises: CatchableError.

### `close`

```nim fragment
method close(t: WindowsTape)
```

Closes the drive without rewinding.

Raises: CatchableError.

## parseSEG/io/tapeappend

Locate and recheck a tape append point using the drive's own position. Only matching positions permit a write. A read can only rule it out. If the drive reports a wrong position, or its end of data stands in front of older data (a tape written or erased in its middle), a write can overwrite recorded data.

### `TapeAppendKind`

```nim fragment
TapeAppendKind = enum
  takClosingMarks,          ## Two or more closing marks. Keep the first.
  takBlank,                 ## Blank tape at the beginning.
  takSingleMark,            ## One closing mark. Keep it as the separator.
  takUnterminated            ## Data ends without a mark. Write a separator before appending data.
```

The closing pattern at the end of recorded data.

### `TapeAppendPoint`

```nim fragment
TapeAppendPoint = object
  kind*: TapeAppendKind      ## Closing pattern at the append point.
  endPosition*: int64        ## Blocks and marks before that end.
  position*: int64           ## Blocks and marks to keep before the first write.
  sectionNumber*: int        ## Last nonempty section from one, zero if none, -1 if unknown.
  blocks*: seq[seq[byte]]    ## Up to three opening blocks of that section for `sectionContent`.
```

The end of the recorded data the drive can reach, and how its last section opens.

### `findAppendPoint`

```nim fragment
proc findAppendPoint(dev: TapeDevice): TapeAppendPoint
```

Jumps to the end of the recorded data the drive can reach and checks the closing marks against the drive's position. Reads up to three opening blocks of the last nonempty section. Leaves the head after the first closing mark or at the end if there are none. Raises `IOError` with the reason if the drive cannot report a position, does not count marks or fails a check. On failure the head position is unspecified. Call `proveAppendPoint` with the result immediately before writing.

Raises: IOError.

### `proveAppendPoint`

```nim fragment
proc proveAppendPoint(dev: TapeDevice; point: TapeAppendPoint)
```

Pass the unchanged result of `findAppendPoint` for this tape. Jumps back to the recorded end, compares its position, steps back over any surplus closing marks and verifies the append position without reading. Write only after success. A point whose `position` is outside `0..endPosition` raises `IOError` before any move. A mismatch or drive failure raises `IOError` and leaves the head position unspecified.

Raises: IOError.

## parseSEG/io/tapedevice

Tape drives as record sources and sinks.

`TapeDevice` is the minimal drive interface (block read/write, tape marks, positioning, status). Real drives implement it in `tape_linux` and `tape_windows`. `MemoryTape` implements it in memory; it is both the memory backend and the mock drive used to test tape logic without hardware. `openImageTape` (in `tapeimage`) opens a read-only device backed by an image file. `DeviceSource`/`DeviceSink` adapt any `TapeDevice` to the record layer.

### `DefaultMaxBlockSize`

```nim fragment
DefaultMaxBlockSize = 4194304
```

Default read buffer for drives: above every SEG App. F maximum (DST, 1.2 MB).

### `TapeEndError`

```nim fragment
TapeEndError = object of IOError
```

A file skip reached the beginning or end of recorded data before finding all its marks.

### `TapeFullError`

```nim fragment
TapeFullError = object of IOError
```

A write reached the drive's early warning or physical end of medium.

### `TapeProtectedError`

```nim fragment
TapeProtectedError = object of IOError
```

The medium is write protected.

### `TapeStatus`

```nim fragment
TapeStatus = object
  fileNumber*: int = -1      ## Tape marks between BOT and the head; -1 if unknown.
  blockNumber*: int = -1     ## Block within the current file; -1 if unknown.
  atBeginning*: bool         ## At beginning of tape (BOT).
  atTapeMark*: bool          ## Just after a tape mark.
  atEndOfData*: bool         ## At end of recorded data.
  atEndOfMedium*: bool       ## Early-warning or physical end of medium reached.
  writeProtected*: bool      ## The medium cannot be written.
  online*: bool = true       ## A medium is loaded and the drive is ready.
```

Drive state. Fields a drive cannot report stay at their defaults.

### `TapeDevice`

```nim fragment
TapeDevice = ref object of RootObj
  name*: string              ## Device path (e.g. `/dev/nst0`, `\\.\TAPE0`), for diagnostics.
```

Base type of tape drives. Use each device from one thread at a time. A custom drive derives from it and supplies GC-safe overrides (see `io/records`) for `readBlock`, `writeBlock`, `writeTapeMarks`, `rewind`, `spaceToEndOfData`, `spaceFiles`, `position`, `status` and `close`. `endAfterLastFile` always refuses a device derived straight from this type: only the built-in devices keep the write history it needs.

### `readBlock`

```nim fragment
method readBlock(d: TapeDevice; buf: var openArray[byte]; n: var int): RecordKind
```

Reads the next item. For a block, copies it into `buf`, sets `n` to its length and returns `rkData`; a tape mark returns `rkTapeMark` and the end of recorded data (blank tape) `rkEndOfData`, both with `n` = 0. Raises `IOError` if the block is larger than `buf` or the drive fails.

Raises: CatchableError.

### `writeBlock`

```nim fragment
method writeBlock(d: TapeDevice; data: openArray[byte])
```

Writes one block. Raises `TapeFullError` at the drive's end-of-medium warning or limit, and `TapeProtectedError` on write-protected media.

Raises: CatchableError.

### `writeTapeMarks`

```nim fragment
method writeTapeMarks(d: TapeDevice; count: Positive)
```

Writes `count` tape marks. Raises the same media errors as `writeBlock`.

Raises: CatchableError.

### `rewind`

```nim fragment
method rewind(d: TapeDevice)
```

Rewinds to the beginning of tape.

Raises: CatchableError.

### `spaceToEndOfData`

```nim fragment
method spaceToEndOfData(d: TapeDevice)
```

Positions the head at the end of recorded data.

Raises: CatchableError.

### `spaceFiles`

```nim fragment
method spaceFiles(d: TapeDevice; count: int)
```

Positive `count`: skips forward past `count` tape marks. Negative: moves backward over `-count` tape marks and stops on their BOT side. Raises `TapeEndError` if a boundary the driver recognizes is reached before all marks are found, and another error where it does not know the boundary.

Raises: CatchableError.

### `position`

```nim fragment
method position(d: TapeDevice): int64
```

Returns the drive's count of blocks and tape marks before the head, zero at the start. Raises on failure. Devices without a position query raise `IOError`.

Raises: CatchableError.

### `status`

```nim fragment
method status(d: TapeDevice): TapeStatus
```

Queries the drive state.

Raises: CatchableError.

### `close`

```nim fragment
method close(d: TapeDevice)
```

Releases the drive (does not rewind).

Raises: CatchableError.

### `endAfterLastFile`

```nim fragment
proc endAfterLastFile(dev: TapeDevice)
```

After `TapeFullError`, discards the incomplete file and writes the final mark after the last whole file of this uninterrupted write run. A file is whole when its closing mark is on the tape. If the failed write was that mark, the drive's position decides whether it is there, whatever the error said, and a file so closed is kept. Writes nothing more if two marks already stand behind that file. The drive must count blocks and marks in its position. Raises `IOError` before writing if no mark of this run has a known position, after reading, moving or closing the device, or if a block and a mark both failed and one of them can be on the tape. So the first file of a run is not ended when its own closing mark raised the error: that file stays on the tape as it is, and it can be whole. Raises `IOError` before writing, too, if the drive reported a reset or a changed tape and nothing has brought the head to a known place since. On Linux a `TapeFullError` at a mark can belong to the block before it. The mark is then not on the tape and the file it was to close is discarded, even if all its blocks are there. A block lost at the physical end of the tape raises `OSError` on Linux, not `TapeFullError`, and this call then refuses. It always refuses a device derived straight from `TapeDevice`, which has no write history, whatever is on its tape. A SEG-Y or SEG-D writer that raised `TapeFullError` writes nothing more. Its next `close` raises `IOError` and leaves the tape untouched. This call works before or after that close. Open a fresh writer on the next tape. If you write records yourself or use `copySection`, write no tape mark before this call, not even in a `finally`: the cut file would read as whole, and this call refuses. Keep the same tape loaded and hold exclusive access throughout. A positioning or drive failure propagates unchanged. Raises `TapeFullError` if the final mark is reported full and the position does not show it on the tape. On failure during recovery the head can have moved and the tape may lack its final mark.

Raises: IOError, CatchableError, CatchableError, TapeFullError.

### `DeviceSource`

```nim fragment
DeviceSource = ref object of RecordSource
```

Adapts a `TapeDevice` to the record layer for reading: one block per record. Not `{.acyclic.}` (unlike the other sources): the device may be a type of the caller's that refers back to it.

### `DeviceSink`

```nim fragment
DeviceSink = ref object of RecordSink
```

Adapts a `TapeDevice` to the record layer for writing: one block per record.

### `newDeviceSource`

```nim fragment
proc newDeviceSource(dev: TapeDevice; maxBlockSize = DefaultMaxBlockSize): DeviceSource
```

Reads records from `dev`, one block per record, with a buffer of at least `maxBlockSize` bytes.

Raises nothing.

### `device`

```nim fragment
proc device(s: DeviceSource): TapeDevice
```

The drive this source reads from.

Raises nothing.

### `readRecordImpl`

```nim fragment
method readRecordImpl(s: DeviceSource; buf: var seq[byte]; maxLen: int): RecordKind
```

Returns one block, whatever `maxLen`.

Raises: CatchableError.

### `close`

```nim fragment
method close(s: DeviceSource)
```

Closes the drive.

Raises: CatchableError.

### `newDeviceSink`

```nim fragment
proc newDeviceSink(dev: TapeDevice): DeviceSink
```

Writes records to `dev`, one block per record.

Raises nothing.

### `device`

```nim fragment
proc device(s: DeviceSink): TapeDevice
```

The drive this sink writes to.

Raises nothing.

### `writeRecordImpl`

```nim fragment
method writeRecordImpl(s: DeviceSink; data: openArray[byte])
```

Writes one block.

Raises: CatchableError.

### `writeTapeMarkImpl`

```nim fragment
method writeTapeMarkImpl(s: DeviceSink)
```

Writes one tape mark.

Raises: CatchableError.

### `close`

```nim fragment
method close(s: DeviceSink)
```

Closes the drive.

Raises: CatchableError.

### `TapeItemKind`

```nim fragment
TapeItemKind = enum
  tiBlock,                  ## A data block.
  tiMark                     ## A tape mark.
```

What a `TapeItem` is.

### `TapeItem`

```nim fragment
TapeItem = object
  case kind*: TapeItemKind   ## A block or a tape mark.
  of tiBlock:
    data*: seq[byte]         ## The block's bytes.
  of tiMark:
    nil
```

One item on a `MemoryTape`.

### `MemoryTape`

```nim fragment
MemoryTape = ref object of TapeDevice
  pos*: int ## Index of the next item under the head; a value outside `0 .. items.len`
            ## is clamped into it (past the end: at end of data).
  writeProtected*: bool      ## Writes raise `TapeProtectedError`.
  capacity*: int = -1        ## Maximum stored data bytes, excluding marks. -1 for unlimited.
```

In-memory tape drive. Behaves like a real drive: writing truncates everything after the head, reading past the last item reports end of data, and `writeProtected`/`capacity` simulate media limits.

### `newMemoryTape`

```nim fragment
proc newMemoryTape(items: sink seq[TapeItem] = @[]; name = "memory"): MemoryTape
```

Creates an in-memory tape holding `items`, positioned at BOT.

Raises nothing.

### `len`

```nim fragment
func len(t: MemoryTape): int
```

The number of blocks and tape marks on the tape.

Raises nothing.

### `[]`

```nim fragment
func `[]`(t: MemoryTape; i: Natural): lent TapeItem
```

Item `i` from BOT. Change items only through the device methods.

Raises nothing.

### `items`

```nim fragment
iterator items(t: MemoryTape): lent TapeItem
```

The blocks and tape marks on the tape, from BOT.

Raises nothing.

### `dataBlock`

```nim fragment
func dataBlock(data: openArray[byte]): TapeItem
```

A tape item holding a copy of `data` as one block.

Raises nothing.

### `tapeMark`

```nim fragment
func tapeMark(): TapeItem
```

A tape item for one tape mark.

Raises nothing.

### `readBlock`

```nim fragment
method readBlock(t: MemoryTape; buf: var openArray[byte]; n: var int): RecordKind
```

As the base method: raises `IOError` for a block larger than `buf`.

Raises: CatchableError.

### `writeBlock`

```nim fragment
method writeBlock(t: MemoryTape; data: openArray[byte])
```

Writes at the head, dropping what follows. Raises `TapeFullError` if the block does not fit and `TapeProtectedError` when the tape is write protected.

Raises: CatchableError.

### `writeTapeMarks`

```nim fragment
method writeTapeMarks(t: MemoryTape; count: Positive)
```

Writes at the head, dropping what follows. Marks use no data capacity. Raises `TapeProtectedError` when the tape is write protected.

Raises: CatchableError.

### `rewind`

```nim fragment
method rewind(t: MemoryTape)
```

Moves to BOT.

Raises: CatchableError.

### `spaceToEndOfData`

```nim fragment
method spaceToEndOfData(t: MemoryTape)
```

Positions the head after the last block or tape mark.

Raises: CatchableError.

### `spaceFiles`

```nim fragment
method spaceFiles(t: MemoryTape; count: int)
```

Raises `IOError` when the tape ends first.

Raises: CatchableError.

### `position`

```nim fragment
method position(t: MemoryTape): int64
```

Returns the index of the next item, counting both blocks and marks.

Raises: CatchableError.

### `status`

```nim fragment
method status(t: MemoryTape): TapeStatus
```

The head's position. `atEndOfMedium` marks exhausted capacity or a refused block.

Raises: CatchableError.

## parseSEG/io/tapeimage

Tape-image files in the SIMH `.tap` format, which preserve record lengths and tape marks.

Layout: each record is `len (u32 LE) | data | len (u32 LE)`; a tape mark is a single zero length word; `0xFFFFFFFF` marks end of medium and `0xFFFFFFFE` an erase gap (skipped). A gap overwritten off the 4-byte grid leaves half a gap marker, read as `0xFFFEFFFF` with the first half of the next: 2 bytes are passed and the read is aligned again (SIMH's `MTR_GAP` and `MTR_FHGAP`). In the standard SIMH format odd records are padded with one zero byte (not counted in `len`); E11 images are not padded (`padOdd = false`). The top 4 bits of `len` are a record class; class 0 is good data. For a `TapeImageSource`, any other class and a trailer word that differs from its header word raise `SegUnlocatableError` (`dcTapeLayout`): where the next record starts is then unknown, so readers stop there with a fatal entry.

### `TapeImageSource`

```nim fragment
TapeImageSource {.acyclic.} = ref object of RecordSource
```

Acyclic: it may be released on another thread than the one that opened it.

### `TapeImageSink`

```nim fragment
TapeImageSink {.acyclic.} = ref object of RecordSink
```

Acyclic, as `TapeImageSource`.

### `ImageTape`

```nim fragment
ImageTape {.acyclic.} = ref object of TapeDevice
```

Read-only tape device backed by a SIMH or E11 image. Reads report every tape mark.

### `openTapeImageSource`

```nim fragment
proc openTapeImageSource(path: string; padOdd = true): TapeImageSource
```

Opens a tape image for reading. Raises `IOError` if it cannot be opened. `padOdd` false reads E11 images, whose odd records have no pad byte.

Raises: IOError.

### `readRecordImpl`

```nim fragment
method readRecordImpl(s: TapeImageSource; buf: var seq[byte]; maxLen: int): RecordKind
```

Returns one whole record, whatever `maxLen`. Raises `SegTruncatedError` for an image that ends inside a record and `SegUnlocatableError` for a bad record class or trailer word. Raises `IOError` after close.

Raises: CatchableError.

### `close`

```nim fragment
method close(s: TapeImageSource)
```

Closes the file; harmless when already closed.

Raises: CatchableError.

### `openImageTape`

```nim fragment
proc openImageTape(path: string; padOdd = true): ImageTape
```

Opens an image at the beginning of tape. Use `padOdd = false` for E11 images. Read and spacing operations raise `IOError` with the file and byte on damaged framing. The size is taken here: an image that grows later reads as cut. Close the device when done.

Raises: IOError, IOError.

### `readBlock`

```nim fragment
method readBlock(t: ImageTape; buf: var openArray[byte]; n: var int): RecordKind
```

Reads a block or mark. A cut payload raises `IOError` before checking the buffer size. A block larger than `buf` raises `IOError` at the same position.

Raises: CatchableError.

### `writeBlock`

```nim fragment
method writeBlock(t: ImageTape; data: openArray[byte])
```

Raises `TapeProtectedError`: an image is read-only.

Raises: CatchableError.

### `writeTapeMarks`

```nim fragment
method writeTapeMarks(t: ImageTape; count: Positive)
```

Raises `TapeProtectedError`: an image is read-only.

Raises: CatchableError.

### `rewind`

```nim fragment
method rewind(t: ImageTape)
```

Moves to the beginning of tape.

Raises: CatchableError.

### `spaceFiles`

```nim fragment
method spaceFiles(t: ImageTape; count: int)
```

Skips forward past marks or backward to their BOT side. Raises `TapeEndError` if the image ends or begins before all marks are found.

Raises: CatchableError.

### `spaceToEndOfData`

```nim fragment
method spaceToEndOfData(t: ImageTape)
```

Positions the head after the last block or tape mark.

Raises: CatchableError.

### `status`

```nim fragment
method status(t: ImageTape): TapeStatus
```

Reports position and write protection. After a backward skip leaves the block number unknown, reads the length words from the start of the section to recover it. A damaged next length word leaves `atEndOfData` false. The next read reports the damage. Raises `IOError` when the image cannot be read or is closed.

Raises: CatchableError.

### `close`

```nim fragment
method close(t: ImageTape)
```

Closes the image. Repeated calls are harmless.

Raises: CatchableError.

### `openTapeImageSink`

```nim fragment
proc openTapeImageSink(path: string; padOdd = true): TapeImageSink
```

Creates (or truncates) a tape image for writing. Raises `IOError` on failure. `padOdd` false writes E11 images, without a pad byte after odd records.

Raises: IOError.

### `writeRecordImpl`

```nim fragment
method writeRecordImpl(s: TapeImageSink; data: openArray[byte])
```

Writes one record. Raises `SegFormatError` for an empty one or one over 268435455 bytes, `IOError` on a write failure, after failure or after close.

Raises: CatchableError.

### `writeTapeMarkImpl`

```nim fragment
method writeTapeMarkImpl(s: TapeImageSink)
```

Writes a zero length word. Raises `IOError` on a write failure, after failure or after close.

Raises: CatchableError.

### `close`

```nim fragment
method close(s: TapeImageSink)
```

Flushes and closes the image. Raises `IOError` if the last bytes could not be written. The handle is released even on failure. Repeated close calls and cleanup after a reported write failure do not raise.

Raises: CatchableError.

## parseSEG/model/edit

In-place header edits on disk, with an undo journal.

Updating positions, coordinates or statics in place is far faster than re-exporting a file. A `HeaderEditor` maps the file read-write, locates a header through the trace index, and changes one field at a time:

```
var ed = openEditor("line.sgy")              # journal: line.sgy.edits.nif
discard ed.setTraceField(17, "trace.sourceX", 512_300)
discard ed.setFileField("binary.sampleInterval", 2000)
ed.close()
echo rollbackJournal("line.sgy", "line.sgy.edits.nif")  # undo everything
```

A file already open (`openSeismic`) is taken over with `openEditor(f)`, which keeps its index (joined keys included); `release` hands it back.

Every edit is checked and journaled before a byte changes:

- the field is encoded with the library's own field codecs, so a value that does not fit the field's width, BCD digits, nibble or range is refused;

- fields that size the file's structure (sample counts, formats, header and extension counts, channel set references, revision and byte-order fields) are refused: such changes need a full rewrite;

- only the bytes that change are written; a no-op edit writes nothing;

- the journal entry (offset, original bytes, new bytes) is appended and flushed before the map is written, so an interrupted session can still be rolled back.

A refused edit returns false and leaves a diagnostic in `log` (the first 1000 of a session; the rest are counted); it never raises. A journal entry that cannot be written or synced to disk refuses its edit (and, in a batch, every edit not yet on the map): the map is written only after its journal entry is safely on disk, and the entries of refused edits are cut from the journal again (if that fails, the editor refuses all further edits). The journal sync is the commit point: a shrink or failed read found before an edit's (or a batch's) first write drops it whole; one a write meets leaves it in the journal, unwritten (see `endBatch`). Either way editing stops until the file is opened again. Not available on tape (there is no map); `contiguous` sources only.

Fields are named `<block>.<field>`, with the field names of the header types:

- SEG-Y: `binary` (`setFileField(name, value)`), `trace` and `ext1` (Trace Header Extension 1);

- SEG-D: `trace` (demux header) and `ext1` (THE#1, in the Rev 1/2 or Rev 3 layout of its record), and via `setRecordField` `gh1` and, for Rev 1/2, `gh3`, `gh4`, ... (source headers).

The SEG-Y textual header is not one of those blocks. `replaceTextHeader` replaces its 3200 bytes in place, after a tape label when the file has one, journaled like a field edit. More than 40 lines, a line longer than 80 characters, a control character, or an encoding the reader would not detect, raises `ValueError` before any byte changes. So does a textual header at byte zero that the reader would take for a tape label.

The journal is NIF, one entry per line, so it can be read back even when the last line was cut short:

```
(session (file "line.sgy") (size 2051200))
(edit 3816 "0007d000" "0007d0f0" "trace 0 trace.sourceX")
```

Stored keys (`openSeismic(keys = true)`) follow the edits: a trace, record or keyed binary field edit refreshes the keys of the traces it touches once its bytes are on the map, including when a full batch writes automatically. The refresh bumps `keysRevision` when the keys change. Keys a join wrote (`applyGeometry`, `applySurvey`: `TraceIndex.joinedTraces`, by `JoinGroup`) keep their joined values. When a header edit moves an unjoined end, a joined offset or midpoint is derived again if both ends are known. All unmarked keys follow the headers.

`rollbackJournal` undoes a journal (newest first), `applyJournal` replays it (oldest first); their editor forms do it on the open file and refresh its cached headers and keys. Both check each location first: bytes that already hold the target are skipped, and so are the bytes of an edit that was journaled but never written (an interrupted session), also where that edit overlaps or abuts an earlier one. Bytes that hold none of the values the journal's edits gave them are a conflict, logged and left alone.

### `HeaderEditor`

```nim fragment
HeaderEditor = object
```

An open file with its journal. Call `close` to flush both.

Edits are size-preserving and validated. Each is journaled, and synced to disk, before it is written: an edit whose journal entry cannot be synced is refused and the entry cut from the journal; when that fails too, the editor refuses every further edit. `beginBatch` shares one sync among many edits. The stored keys follow the edits, except values a survey join wrote, which are kept. Without stored keys, a trace interval edit reads only the edited trace headers. A single-trace file reports that trace's interval. In a file with multiple traces, an unknown interval stays unknown through trace-only edits.

### `beginBatch`

```nim fragment
proc beginBatch(ed: var HeaderEditor)
```

Starts a batch: edits are journaled at once but synced and written to the map together, up to 4096 at a time (one fsync instead of one per edit). The mapped bytes, stored keys and index copies of SEG-D record headers follow when the batch fills, at `endBatch` or during `setFileField`. The `current...Field` readers see pending edits at once.

Raises nothing.

### `endBatch`

```nim fragment
proc endBatch(ed: var HeaderEditor): bool
```

Syncs the journal and writes the batch's edits; ends the batch. The journal sync is the commit point. False when the journal cannot be synced, or a shrink or read failure stopped editing before the first write: the batch is dropped whole (none of it reaches the file or the journal; an error in `log` says "Pending edits were discarded" when there were any). False too when a write meets the stop (a mapped write faults, an unmapped one finds the file shorter or unreadable): that write and those not tried stay in the journal, one error in `log` says "N of M edits did not reach the file: <cause> (the journal has them)", nothing is refreshed, and `close` raises `IOError` with the same words. A plain write error (unmapped: an I/O error, a network share that failed) misses only its own edit: the same line, the other edits are written, the result stays true, and `close` raises as well.

Raises: SegTruncatedError.

### `JournalEdit`

```nim fragment
JournalEdit = object
  offset*: int64             ## Byte offset in the file.
  old*, new*: seq[byte]      ## The bytes before and after; the same length.
  label*: string             ## What was edited, e.g. `trace 0 trace.sourceX`.
  line*: int                 ## Line of the entry in the journal, from 1.
```

One journaled edit.

### `readJournal`

```nim fragment
proc readJournal(journalPath: string; log: var DiagLog): seq[JournalEdit]
```

The edits of a journal, oldest first. Malformed lines (e.g. one cut short by a crash) are logged as errors (the first few; then a count) and skipped; lines longer than 64 KB are malformed and never held whole; `(session ...)` lines are skipped. Raises `IOError` if the journal cannot be read.

Raises: IOError, ValueError.

### `rollbackJournal`

```nim fragment
proc rollbackJournal(path, journalPath: string): DiagLog
```

Undoes the journal's edits on `path`, newest first. Locations already holding their original bytes are skipped (so a rollback can be repeated), also when the session was interrupted before its last edits reached the file; conflicts (bytes that are neither the original nor what one of the journal's edits left there) are logged and left alone.

Raises: Exception, IOError.

### `applyJournal`

```nim fragment
proc applyJournal(path, journalPath: string): DiagLog
```

Replays the journal's edits on `path`, oldest first: redo after a rollback, the same edits on a copy of the file, or the rest of an interrupted session. Locations already holding the edited bytes are skipped; conflicts are logged and left alone.

Raises: Exception, IOError.

### `openEditor`

```nim fragment
proc openEditor(path: string; journalPath = ""; access = DefaultAccess): HeaderEditor
```

Maps `path` read-write, builds its trace index and opens the journal (default `path & ".edits.nif"`) for appending. Raises `IOError`/`OSError` if either cannot be opened, and `ValueError` if the journal is the file itself or the file holds multiplexed SEG-D (convert it to a demultiplexed file first; see `openSeismic`). Problems reading the file are in `file.index.log`; a file whose index has a fatal problem can still be edited where its headers were located. `access` is `OpenOptions.access`: unmapped (also `faAuto` on a network file system), each edit is written to the file with `pwrite`, and one that cannot be (an I/O error) is refused with a diagnostic (its journal entry stays: `applyJournal` writes it later) and makes `close` raise `IOError`. It knows no vendor maps, so `file` reads a map's dead-trace codes as live; pass a file opened with them to `openEditor(f)`, which keeps its reading.

Raises:  OSError, ValueError, CatchableError, IOError, SegCancelledError, SegTruncatedError, SegFormatError.

### `openEditor`

```nim fragment
proc openEditor(f: sink SeismicFile; journalPath = ""): HeaderEditor
```

Takes over the open file `f` (from `openSeismic`) for editing: maps `f.path` read-write in place of its read-only map and keeps its index (entries, codecs, and keys, joined ones included), so the file is not walked again. The new map shares `f`'s stop state: when anything that reads this open (`f`, a prefetcher still pinning its old map, an earlier editor `release` gave it) saw the file cut short or a read fail, even if the file has grown back since, the editor refuses every edit, opens no journal and its `close` raises `IOError`. A prefetcher still running on `f` keeps reading the old map, and sees the edits. Raises `ValueError` for a closed file, a demultiplexed copy of multiplexed SEG-D, or a journal that is the file itself. It refuses a file whose size changed, and a file that another one was renamed over since it was opened, with `ValueError`. A file rewritten in place with the same size is not noticed: its new bytes are edited under the old index. Open it again after any other program wrote to it. Raises `IOError`/`OSError` if the file or the journal cannot be opened. A file in memory (`openSeismicBytes`) is refused with `ValueError` before the disk is touched. On a raise, `f` is closed with it.

Raises: ValueError, OSError, CatchableError, IOError.

### `edits`

```nim fragment
func edits(ed: HeaderEditor): int
```

Edits accepted in this session: those pending in a batch, those written, and those journaled whose write did not reach the file (`close` raises for them; the journal keeps them). No-op edits, refused edits and a batch dropped before its first write are not counted.

Raises nothing.

### `close`

```nim fragment
proc close(ed: var HeaderEditor)
```

Ends a batch, flushes the file and closes it and the journal, even on failure. Raises `IOError` for a failed flush, journal sync or write, or if any view of the file saw a shrink or read failure.

Raises: SegTruncatedError, IOError, OSError.

### `release`

```nim fragment
proc release(ed: sink HeaderEditor): SeismicFile
```

Ends editing as `close` does and returns the same open file and index. On failure the file is closed and `IOError` is raised as for `close`.

Raises: SegTruncatedError, IOError, OSError.

### `file`

```nim fragment
func file(ed: HeaderEditor): lent SeismicFile
```

The mapped file and its index (cached headers refreshed by the edits).
Read-only: change the file through the editor's setters.

Raises nothing.

### `log`

```nim fragment
func log(ed: HeaderEditor): lent DiagLog
```

Refused edits and journal problems. The first 1000 refused edits of a
session are logged; after that they are counted, and `close` or
`release` adds how many were not logged.

Raises nothing.

### `journalPath`

```nim fragment
func journalPath(ed: HeaderEditor): lent string
```

Where the edits are journaled.

Raises nothing.

### `currentTraceField`

```nim fragment
proc currentTraceField(ed: HeaderEditor; trace: int; name: string): FieldValue
```

Reads `trace.<field>` / `ext1.<field>` of trace `trace` as edited so far (a batch's pending edits included, without syncing them). Raises `ValueError` like `traceField`.

Raises: ValueError, SegTruncatedError, IOError.

### `currentRecordField`

```nim fragment
proc currentRecordField(ed: HeaderEditor; record: int; name: string): FieldValue
```

Reads a SEG-D record field as edited so far. Raises like `currentTraceField`.

Raises: ValueError, SegTruncatedError, IOError.

### `currentFileField`

```nim fragment
proc currentFileField(ed: HeaderEditor; name: string): FieldValue
```

Reads a SEG-Y binary header field as edited so far. Raises like `currentTraceField`.

Raises: ValueError, SegTruncatedError, IOError.

### `setTraceField`

```nim fragment
proc setTraceField(ed: var HeaderEditor; trace: int; name: string;
                   value: FieldValue): bool
```

Sets field `name` (`trace.<field>` or `ext1.<field>`) of trace `trace`. Setting an interval updates the stored keys and the shared interval once the edit reaches the file. Zero in bytes 117-118 leaves the interval to the binary header when there is no usable extension value. False, with a diagnostic in `log`, if the edit is refused (an unknown name or a value the field cannot hold included).

Raises: ValueError, SegTruncatedError.

### `setFileField`

```nim fragment
proc setFileField(ed: var HeaderEditor; name: string; value: FieldValue): bool
```

Sets a SEG-Y binary header field (`binary.<field>`); the index's copy of the binary header is refreshed. A change to its effective interval also updates the shared interval and any stored keys that take their interval from the binary header. False, with a diagnostic in `log`, if the edit is refused.

Raises: ValueError, SegTruncatedError, SegTruncatedError.

### `setRecordField`

```nim fragment
proc setRecordField(ed: var HeaderEditor; record: int; name: string;
                    value: FieldValue): bool
```

Sets a SEG-D general header field of record `record`: `gh1.<field>`, or for Rev 1/2 `gh<N>.<field>` (N ≥ 3: the source headers). The index's copy of the record's headers and the stored keys of its traces are refreshed once the edit is on the map: at once, or in a batch when the batch is written, like a trace edit. False, with a diagnostic in `log`, if the edit is refused.

Raises: ValueError, SegTruncatedError.

### `setTraceField`

```nim fragment
proc setTraceField(ed: var HeaderEditor; trace: int; name: string;
                   value: SomeNumber | string): bool
```

`setTraceField` with a plain number or text.

### `setFileField`

```nim fragment
proc setFileField(ed: var HeaderEditor; name: string; value: SomeNumber | string): bool
```

`setFileField` with a plain number or text.

### `setRecordField`

```nim fragment
proc setRecordField(ed: var HeaderEditor; record: int; name: string;
                    value: SomeNumber | string): bool
```

`setRecordField` with a plain number or text.

### `replaceTextHeader`

```nim fragment
proc replaceTextHeader(ed: var HeaderEditor; lines: openArray[string];
                       encoding: Option[TextEncoding] = none(TextEncoding)): bool
```

Replaces the 3200-byte SEG-Y textual header (after a tape label, when the file has one) with up to 40 lines of up to 80 characters. All 40 lines are replaced; a shorter line is padded with spaces and a missing line becomes blank. Cards 39 and 40 are whatever `lines` says; a caller who wants the standard's cards passes them. `encoding` none keeps the file's present encoding; `some(teEbcdic)` or `some(teAscii)` forces one. An encoding the reader would not detect, forced or the file's own, raises `ValueError` before any write. A header at byte zero the reader would take for a tape label raises `ValueError` before any file or journal write. Flushes an open batch, as `beginBatch` documents for `setFileField`. Journaled like a field edit, so `rollbackJournal` undoes it. Extended textual headers, the binary header and traces are left alone. Raises `ValueError` for more lines, a longer line, or a control character (the message names the line), before any byte changes. Another standard is refused (false, a diagnostic in `log`), as is a write the editor cannot make. False also when the flush's writes did not reach the file: the index's copy of the header is left as it was.

Raises: ValueError, SegTruncatedError.

### `rollbackJournal`

```nim fragment
proc rollbackJournal(ed: var HeaderEditor): DiagLog
```

Undoes the editor's journal on its open file, as `rollbackJournal(path, journalPath)` does on disk, then re-reads the index's copies of the edited headers (SEG-Y textual and binary, SEG-D GH#1 and source headers). Refreshes the shared SEG-Y interval and the stored keys (bumping `keysRevision` when they change). A stop found while re-reading is a fatal diagnostic naming it: copies past the stop stay as they were. A batch is written first; when its journal entries cannot be synced, nothing is undone (a fatal diagnostic). The journal keeps its entries for redo with `applyJournal(ed)`. Undo remains available when a failed write could not be cut from the journal. The undo itself is not journaled.

Raises: SegTruncatedError, Exception, ValueError.

### `applyJournal`

```nim fragment
proc applyJournal(ed: var HeaderEditor): DiagLog
```

Replays the editor's journal on its open file (redo after `rollbackJournal(ed)`), refreshing headers, keys and the shared SEG-Y interval as that does. Returns a fatal diagnostic if a failed write could not be cut from the journal.

Raises: SegTruncatedError, Exception, ValueError.

## parseSEG/model/fieldvalues

Header field values and block descriptions (`FieldValue`, `HeaderBlock`, `HeaderScope`, `BlockRef`), shared by `model/headerfields`, the editor and the header listings; `model/headerfields` re-exports this module.

### `FieldValueKind`

```nim fragment
FieldValueKind = enum
  fvInt,                    ## Integers, BCD included.
  fvFloat,                  ## Floats and fixed point.
  fvText                     ## Character fields.
```

The kind of value a header field holds.

### `FieldValue`

```nim fragment
FieldValue = object
  case kind*: FieldValueKind ## Picks the value field below.
  of fvInt:
    intVal*: int64           ## An integer value.
  of fvFloat:
    floatVal*: float64       ## A float value.
  of fvText:
    text*: string            ## A text value.
```

A header field's value: `intVal`, `floatVal` or `text`, by `kind`.

### `HeaderBlock`

```nim fragment
HeaderBlock = enum
  hbSegyBinary = "SEG-Y binary", hbSegyTrace = "SEG-Y trace",
  hbSegyExt1 = "SEG-Y ext1", hbSegdTrace = "SEG-D trace",
  hbSegdExt1 = "SEG-D ext1", hbSegdExt1Rev3 = "SEG-D Rev 3 ext1",
  hbSegdGh1 = "SEG-D gh1", hbSegdGhN = "SEG-D ghN", hbSegdGh2 = "SEG-D gh2",
  hbSegdGh2Rev3 = "SEG-D Rev 3 gh2", hbSegdGh3Rev3 = "SEG-D Rev 3 gh3",
  hbSegdChannelSet = "SEG-D channel set",
  hbSegdChannelSetRev3 = "SEG-D Rev 3 channel set",
  hbSegdPosition = "SEG-D position",
  hbSegdSourceDescription = "SEG-D source description",
  hbSegdAdditionalSourceInfo = "SEG-D additional source info",
  hbSegdSensorInfo = "SEG-D sensor info", hbSegdTimestamp = "SEG-D timestamp",
  hbSegdSensorCalibration = "SEG-D sensor calibration",
  hbSegdTimeDrift = "SEG-D time drift", hbSegdOrientation = "SEG-D orientation",
  hbSegdTrailerDescription = "SEG-D trailer description", hbRaw = "raw", ## A block
                                                                          ## without named fields (listings only).
  hbSeg2File = "SEG-2 file", ## The File Descriptor Block (fixed part and strings).
  hbSeg2Trace = "SEG-2 trace" ## A Trace Descriptor Block (fixed part and strings).
```

The header block types that have named fields. Fields and edits by name reach the first eight; header listings (`model/headerlist`) show them all.

### `HeaderScope`

```nim fragment
HeaderScope = enum
  hsFile = "file", hsRecord = "record", hsTrace = "trace"
```

Where a named field lives: the file (`fileField`), a SEG-D record (`recordField`) or a trace (`traceField`).

### `BlockRef`

```nim fragment
BlockRef = object
  kind*: HeaderBlock         ## The block's type.
  offset*: int64             ## Medium offset of the block's first byte.
  size*: int                 ## Bytes.
  order*: ByteOrder          ## Byte order of its binary fields.
  name*: string              ## The block name as written (`trace`, `gh3`, ...).
  sourceIndex*: int          ## For `hbSegdGhN`: index into `SegdRecord.sourceHeaders`.
```

Where one header block of a file lies.

### `toFieldValue`

```nim fragment
func toFieldValue(v: SomeInteger): FieldValue
```

An integer value (`fvInt`).

### `toFieldValue`

```nim fragment
func toFieldValue(v: SomeFloat): FieldValue
```

A float value (`fvFloat`).

### `toFieldValue`

```nim fragment
func toFieldValue(v: string): FieldValue
```

A text value (`fvText`).

Raises nothing.

### `==`

```nim fragment
func `==`(a, b: FieldValue): bool
```

Same kind and value (floats compare as floats: NaN differs from NaN).

Raises nothing.

### `$`

```nim fragment
func `$`(v: FieldValue): string
```

The value as written in edits and listings: text quoted and escaped.

Raises nothing.

### `toFloat`

```nim fragment
func toFloat(v: FieldValue): float64
```

The value as a number (NaN for text).

Raises nothing.

## parseSEG/model/gathers

Splits traces into gathers and groups multi-component traces.

The library never assumes shot gathers: node data is often packed as receiver gathers in standard SEG-D or SEG-Y with minimal header changes. `gathers` splits an index (built with `keys = true`) into gathers and derives each one's kind from its geometry:

- at most one known source and several receivers: a shot (common source) gather;

- one receiver and several sources: a receiver gather;

- one receiver, at most one source: a shot if it is a single trace or one trace per component; a receiver gather when the traces' times differ (repeated shots at one source point, recorded by one receiver, also a continuous record of one receiver); else `gkUnknown` (equal times, the keys cannot tell). Time is not part of the source identity: a shot whose traces carry different timestamps is still one source;

- several of both: `gkOther`.

A SEG-Y sorting code of CMP (2, 3, 8, 9) or common offset (7) names the gathers outright. Common receiver (6) does unless the geometry is plainly a shot (one source, several receivers).

A SEG-Y file with sorting code 4 (stacked) is split into sections of kind `gkStack`, whatever its ensemble numbers are. A section is a run of traces with the same inline number or the same crossline number, whichever gives fewer runs (inline if equal). A trace without a line number (0 or NaN) belongs to the run before it, or to the first run at the start of the file. So a line numbered 0 is not told apart: its traces join the line before it, or the first line with another number. When no trace states a line number, or no run has two traces that do, the whole file is one section. Sources and receivers are not counted.

Nothing is assumed: a gather whose keys cannot tell (e.g. a SEG-D 2.x receiver gather whose sources live only in vendor blocks) is `gkUnknown`.

A SEG-D record is one gather. Outside stacked sections, the SEG-Y trace sorting code (binary 3229-3230) picks the key whose changes separate gathers: the ensemble number for sorted data (2-4, 6, 8, 9), the offset for common-offset data (7), else the field record number. A key that never changes falls back to the receiver station (sort 6) or the field record. SEG-2 files split the same way, with TRACE_SORT read as the SEG-Y code it names (AS_ACQUIRED 1, CDP_GATHER 2, CDP_STACK 4, COMMON_SOURCE 5, COMMON_RECEIVER 6, COMMON_OFFSET 7); the record key is SHOT_SEQUENCE_NUMBER.

Only seismic traces count: SEG-D auxiliary channel sets and SEG-2 TEST_DATA / UPHOLE traces are ignored when classifying and grouping. Stations are compared on every known key (line, point, index, coordinates); unknown values (NaN) match each other.

`componentGroups` collects the traces of one station recorded from one source: the components of a multi-component receiver (Rev 3 group index, else the sensor type; SEG-Y trace identification codes 11-17 and 27-41).

### `GatherKind`

```nim fragment
GatherKind = enum
  gkUnknown = "unknown",    ## The keys cannot tell.
  gkShot = "shot",          ## Common source.
  gkReceiver = "receiver",  ## Common receiver.
  gkCmp = "cmp",            ## Common midpoint (CDP) grouping.
  gkOffset = "offset",      ## Common offset (declared by SEG-Y).
  gkOther = "other",        ## Several sources and several receivers.
  gkStack = "stack"          ## A section of a stacked SEG-Y file: one line, or the whole file.
```

What a gather holds, from its geometry and declared sorting.

### `Gather`

```nim fragment
Gather = object
  kind*: GatherKind
  traces*: Slice[int]        ## Trace indices into the index.
  sources*: int ## Distinct known sources among its seismic traces. 0 for `gkStack`,
                ## where they are not counted.
  receivers*: int ## Distinct known receiver stations among its seismic traces. 0 for
                  ## `gkStack`, where they are not counted.
```

A run of consecutive traces that form one gather.

### `ComponentGroup`

```nim fragment
ComponentGroup = object
  station*: TraceKeys        ## Keys of the group's first trace.
  traces*: seq[int]          ## Trace indices, in file order.
  components*: seq[uint8]    ## Component of each trace (parallel to `traces`).
```

The traces of one receiver station from one source.

### `isSeismic`

```nim fragment
func isSeismic(ix: TraceIndex; i: int): bool
```

False for auxiliary traces. With keys, `TraceKeys.isSeismic` (status not `tsAuxiliary`: SEG-Y auxiliary trace codes included). Without keys, from the index entry alone: false for SEG-D channel types other than seismic or EM and SEG-2 TEST_DATA and UPHOLE traces; true for SEG-Y and for traces of unknown channel sets.

Raises nothing.

### `classify`

```nim fragment
proc classify(ix: TraceIndex; s: Slice[int]): Gather
```

Counts the distinct sources and receivers of the seismic traces in `s` (all traces, if none is seismic) and derives the gather kind from them; `gkUnknown` when the receivers are unknown.

Raises: ValueError.

### `gathers`

```nim fragment
proc gathers(ix: TraceIndex): seq[Gather]
```

Splits the index into gathers and classifies each; a stacked SEG-Y file gives sections (see the module doc). Needs an index built with `keys = true`.

Raises: ValueError.

### `componentGroups`

```nim fragment
proc componentGroups(ix: TraceIndex; traces: Slice[int]): seq[ComponentGroup]
```

Groups the seismic traces of `traces` by (source, receiver station, depth index, reshoot index), in order of first appearance. Raises `ValueError` for traces outside the index (an empty range must still start in `0 .. ix.len`) or an index built without `keys = true`.

Raises: ValueError.

### `isMultiComponent`

```nim fragment
func isMultiComponent(g: ComponentGroup): bool
```

True when the group holds more than one distinct component.

Raises nothing.

### `gathers`

```nim fragment
proc gathers(f: SeismicFile): seq[Gather]
```

The file's gathers, including sections of stacked SEG-Y files (`f.index.gathers`).

Raises: ValueError.

### `componentGroups`

```nim fragment
proc componentGroups(f: SeismicFile; traces: Slice[int]): seq[ComponentGroup]
```

`f.index.componentGroups(traces)`.

Raises: ValueError.

### `componentGroupIds`

```nim fragment
proc componentGroupIds(f: SeismicFile; traces: Slice[int]): seq[int]
```

The component group of each trace of `traces` (see `componentGroups`), numbered from 0 in order of first appearance; -1 for a trace in none (an auxiliary trace).

Raises: ValueError.

## parseSEG/model/headerfields

Header fields by name: read any header field of a mapped file as `<block>.<field>`, with the field names of the header types. The same names (and this module's block lookup) serve the in-place editor (`model/edit`).
- per trace (`traceField`): `trace` (the SEG-Y trace header or SEG-D demux header) and `ext1` (SEG-Y Trace Header Extension 1; SEG-D THE#1, in the Rev 1/2 or Rev 3 layout of its record);

- per SEG-D record (`recordField`): `gh1`, and for Rev 1/2 `gh3`, `gh4`, ... (source headers);

- per file (`fileField`): the SEG-Y `binary` header.

SEG-2 has one block per trace (`trace`, the Trace Descriptor Block) and one per file (`file`, the File Descriptor Block). Their names are the fixed-part fields (`Seg2TraceFixed`, `Seg2FileFixed`: `trace.numSamples`, `file.revision`, ...) and the block's keyword strings (`trace. SAMPLE_INTERVAL`, `file.UNITS`; matched case-insensitively, the first string with the keyword), whose values come back verbatim as `fvText`. `fieldNames` lists the fixed fields; `seg2Strings` lists the strings of a block. SEG-2 fields are read-only: a string edit changes the block's size, so the editor refuses SEG-2 edits and the file is rewritten instead (`seg2/writer`, `convertFile`).

Values are read from the mapped bytes, so they reflect in-place edits at once. A file that another program cut short while it was open raises `SegTruncatedError` from every call here that reads the map, once a read has found the cut (`cutShort`). Integers (BCD included; -1 = all F, -2 = invalid BCD) come back as `fvInt`, floats and fixed point as `fvFloat`, character fields as `fvText`. Raw byte fields are not fields here.

Lookups come in two forms: `traceField` (and `recordField`, `fileField`) raise `ValueError` when the field cannot be read, for fields the caller requires; `findTraceField` (...) return an `Option` for fields that may be absent.

### `fieldNames`

```nim fragment
func fieldNames(kind: HeaderBlock): lent seq[string]
```

The named fields of block kind `kind`, in layout order (raw byte fields
excluded; none for `hbRaw`). The list is a constant, lent to the
caller: a call allocates nothing, and assigning the result to a `var`
copies it.

Raises nothing.

### `fieldByName`

```nim fragment
proc fieldByName[T](h: T; name: string): Option[FieldValue]
```

The value of layout field `name` of the decoded header `h`; none if `h` has no such field (raw byte fields included).

### `traceField`

```nim fragment
proc traceField(f: SeismicFile; trace: int; name: string): FieldValue
```

A trace header field by name, e.g. "trace.sourceX" or "ext1.receiverLine" (SEG-2: "trace.numSamples", "trace.SAMPLE_INTERVAL"). Raises `ValueError` for an unknown field, a trace out of range or a closed file; the message says which. Raises `SegTruncatedError` for a file found cut short (`cutShort`).

Raises: ValueError, SegTruncatedError, IOError.

### `recordField`

```nim fragment
proc recordField(f: SeismicFile; record: int; name: string): FieldValue
```

A SEG-D record (general header) field by name, e.g. "gh1.formatCode" or "gh3.sourcePointNumber" (Rev 1/2 source headers). Raises `ValueError` for an unknown field or record, or a closed file, and `SegTruncatedError` for a file found cut short.

Raises: ValueError, SegTruncatedError, IOError.

### `fileField`

```nim fragment
proc fileField(f: SeismicFile; name: string): FieldValue
```

A file-level field by name, e.g. "binary.formatCode" (SEG-Y) or "file.UNITS" (SEG-2). Raises `ValueError` for an unknown field or a closed file, and `SegTruncatedError` for a file found cut short.

Raises: ValueError, SegTruncatedError, IOError.

### `findTraceField`

```nim fragment
proc findTraceField(f: SeismicFile; trace: int; name: string): Option[FieldValue]
```

`traceField` as an `Option`: none when the field cannot be read (an unknown name, a trace without that block such as `ext1`, a trace out of range, or a closed file). A file found cut short still raises `SegTruncatedError`.

Raises: ValueError, SegTruncatedError, IOError.

### `findRecordField`

```nim fragment
proc findRecordField(f: SeismicFile; record: int; name: string): Option[
    FieldValue]
```

`recordField` as an `Option`: none when the field cannot be read, including after close. A file found cut short still raises `SegTruncatedError`.

Raises: ValueError, SegTruncatedError, IOError.

### `findFileField`

```nim fragment
proc findFileField(f: SeismicFile; name: string): Option[FieldValue]
```

`fileField` as an `Option`: none when the field cannot be read, including after close. A file found cut short still raises `SegTruncatedError`.

Raises: ValueError, SegTruncatedError, IOError.

### `blockKind`

```nim fragment
proc blockKind(f: SeismicFile; scope: HeaderScope; index: int; blockName: string): Option[
    HeaderBlock]
```

The kind of block `blockName` (`trace`, `ext1`, `gh1`, `binary`, ...) of trace or record `index` (or the file), none if there is no such block; `fieldNames` lists its fields.

Raises: ValueError.

### `seg2Strings`

```nim fragment
proc seg2Strings(f: SeismicFile; trace: int): seq[Seg2String]
```

The keyword strings of SEG-2 trace `trace`, or of the File Descriptor Block when `trace` is -1, in file order. The File Descriptor Block strings come from the index and remain available after close. Raises `ValueError` for a file of another standard, a trace out of range, or a trace lookup on a closed file.

Raises: ValueError, IOError, SegTruncatedError.

### `sampleIntervalUs`

```nim fragment
proc sampleIntervalUs(f: SeismicFile; trace = 0): float64
```

The trace's sample interval in µs (Hz or m/ft for SEG-Y non-time data). SEG-Y fixed-length Rev 1+ files use the binary interval. Other SEG-Y traces use a usable Ext1 interval, then bytes 117-118, then the binary interval if the trace interval is zero. SEG-D uses the trace's channel set (Rev 3 CSD sampling interval or Rev 1/2 base scan interval / 2^subscan), else the base scan interval. SEG-2 uses SAMPLE_INTERVAL (seconds), converted to µs. Returns NaN when the interval is unknown. Raises `ValueError` for a trace out of range or a closed file (the headers are read from the map, as `traceField` does).

Raises: ValueError, IOError, SegTruncatedError.

### `traceFieldColumnInto`

```nim fragment
proc traceFieldColumnInto(f: SeismicFile; name: string; traces: openArray[int];
                          dst: var openArray[float64])
```

`traceFieldColumn` into `dst` (one value per trace of `traces`), reusing the caller's buffer. Raises `ValueError` as `traceFieldColumn` does, or when `dst.len != traces.len`.

Raises: ValueError, IOError, SegTruncatedError.

### `traceFieldColumnInto`

```nim fragment
proc traceFieldColumnInto(f: SeismicFile; name: string; traces: Slice[int];
                          dst: var openArray[float64])
```

`traceFieldColumnInto` for a range of traces.

Raises: ValueError, IOError, SegTruncatedError.

### `traceFieldColumn`

```nim fragment
proc traceFieldColumn(f: SeismicFile; name: string; traces: openArray[int]): seq[
    float64]
```

A numeric trace header field (`traceField` names, e.g. "trace.sourceX", "ext1.receiverLine") of each trace of `traces`, as float64. The field is resolved once and only its bytes are read per trace, so this is much cheaper than a `traceField` loop. A trace without the block (no `ext1`, a SEG-2 trace without a valid descriptor) gives NaN. SEG-2 keyword strings are parsed as numbers (NaN when missing or not a number). Raises `ValueError` for an unknown, text or raw field, a trace out of range or a closed file.

Raises: ValueError, IOError, SegTruncatedError.

### `traceFieldColumn`

```nim fragment
proc traceFieldColumn(f: SeismicFile; name: string; traces: Slice[int]): seq[
    float64]
```

`traceFieldColumn` for a range of traces (an empty range must start in `0 .. f.len`).

Raises: ValueError, IOError, SegTruncatedError.

## parseSEG/model/headerlist

Header listing for a viewer's headers tab: every header of a trace, a SEG-D record or the file as ordered rows of (block, field, value, byte offset, size).

```
let f = openSeismic("shot.sgd")
for row in f.traceHeaders(0):
  echo row.blockName, ".", row.field, " = ", row.value, " @", row.offset
  let hex = f.copyBytes(row.blockOffset, row.blockSize) # for a hex pane
```

The listing is **read-only**: it reads the mapped bytes and never writes. A file that another program cut short while it was open raises `SegTruncatedError` here once a read has found the cut (`cutShort`). A viewer collects its edits as `HeaderChange`s (`initHeaderChange`) and saves them with `writeHeaderPatch`; applying one is a separate, explicit `importHeaders` (a `dryRun` first, preferably with `outPath`).

Block names, in file order:

- trace (`traceHeaders`): `trace`, `ext1`, then `ext2`, `ext3`, ... for the further extensions (SEG-Y: 240-byte proprietary headers; SEG-D Rev 1/2: untyped 32-byte blocks; SEG-D Rev 3: blocks typed by byte 32, a 96-byte Position block counting as three);

- SEG-D record (`recordHeaders`): `gh1`, `gh2`, ... (every general header block; Rev 3 blocks after GH#3 typed by byte 32), `st<s>cs<c>` (the channel set descriptors, both numbered from 1), `st<s>skew`, `extended`, `external`, `trailer`;

- file (`fileHeaders`): SEG-Y `label`, `text`, `binary`, `extended`, `trailer`; SEG-D `label` (storage unit label); SEG-2 `file` (the File Descriptor Block, up to the first Trace Descriptor Block);

- SEG-2 trace: `trace` (its Trace Descriptor Block).

A SEG-2 block (`file` or `trace`) gives one row per fixed-part field (`Seg2FileFixed`, `Seg2TraceFixed`), then one row per keyword string in file order: `field` is the keyword as written, `value` the string's value (`fvText`), `offset`/`size` the string entry (its offset word and terminator included). `blockOffset`/`blockSize` span the whole descriptor block, strings included. Nothing of SEG-2 can be patched: string edits change block sizes, so the editor refuses them (rewrite the file).

Field names are those of `HeaderEditor` and the NIF export (`<block>.<field>`), so a row's `blockName & "." & field` is what an edit or a patch names. The blocks the editor knows (`trace`, `ext1`, `gh1`, `gh3`... of Rev 1/2, `binary`) can be patched; the others are listed for reading (an import refuses patches to them, with the reason in its log).

A block without named fields (raw: text headers, user-defined or undefined SEG-D blocks, untyped extensions) gives one row with an empty `field`, kind `hbRaw` and a text value naming what it is.

### `HeaderRow`

```nim fragment
HeaderRow = object
  blockName*: string         ## The block's name in field names: `trace`, `ext1`, `gh1`, `binary`, ...
  kind*: HeaderBlock         ## The block's type (`fieldNames(kind)` lists its fields); `hbRaw` if none.
  field*: string             ## The field name; empty for a block without named fields.
  value*: FieldValue         ## The value as decoded (a raw block: text naming what it is).
  offset*: int64             ## File offset of the field's first byte.
  size*: int ## Bytes holding the field (a BCD or nibble field: the bytes its
             ## nibbles touch).
  blockOffset*: int64        ## File offset of the block (`copyBytes(blockOffset, blockSize)`).
  blockSize*: int            ## Bytes in the block.
```

One field of a header listing.

### `traceHeaders`

```nim fragment
proc traceHeaders(f: SeismicFile; trace: int): seq[HeaderRow]
```

Every header block of trace `trace`, as rows in file order: `trace`, `ext1` and any further extensions (`ext2`, ...; SEG-D Rev 3 blocks typed by byte 32). Read-only; block and field names are those of `traceField` and the editor. Raw bytes of a block: `copyBytes(row.blockOffset, row.blockSize)`. A SEG-2 trace gives its fixed fields, then one row per keyword string (`field` is the keyword). Raises `ValueError` for a trace out of range or a closed file.

Raises: ValueError, IOError, SegTruncatedError.

### `recordHeaders`

```nim fragment
proc recordHeaders(f: SeismicFile; record: int): seq[HeaderRow]
```

Every header block of SEG-D record `record`, as rows in file order: general headers (`gh1`, `gh2`, ...), channel set descriptors (`st<s>cs<c>`), skew, `extended` and `external` headers, and the `trailer`. Empty for record 0 of a SEG-Y file, which has no record headers. Raises `ValueError` for a record out of range or a closed file.

Raises: ValueError, IOError, SegTruncatedError.

### `fileHeaders`

```nim fragment
proc fileHeaders(f: SeismicFile): seq[HeaderRow]
```

The file-level header blocks, as rows in file order: SEG-Y tape label, textual, binary, extended textual headers and data trailer; SEG-D the storage unit label; SEG-2 the File Descriptor Block (fixed fields and strings). Raises `ValueError` for a closed file.

Raises: ValueError, IOError, SegTruncatedError.

## parseSEG/model/headernif

Header export and import as NIF.

`exportHeaders` streams every named header field of a file to a NIF document, optionally with each block's raw bytes (hex) for a lossless record. `importHeaders` reads such a document back as a *patch*: each field is compared with the file, and only the changed ones are written, through the journaled in-place editor (`model/edit`), into the file itself or into a copy. Edits are size-preserving field edits, so samples never move.

Document layout (field names as in `model/headerfields`):

```
(.nif27)
(headers
 (standard segy) (traces 200) (records 0)
 (file (block binary (f formatCode 1) (f sampleInterval 2000) ... (raw "0001...")))
 (record 0 (block gh1 (f fileNumber 63) ...) (block gh3 ...))          ; SEG-D
 (trace 0 (block trace (f sourceX 1704188) ...) (block ext1 ...) (raw "...")))
```

SEG-2 files have a `file` block (the File Descriptor Block) and a `trace` block per trace: their fixed fields as `(f ...)`, then each keyword string, in file order, as `(s "KEYWORD" "value")`. A block's `(raw ...)` holds the whole descriptor block, strings included. String entries are not imported: SEG-2 headers cannot be edited in place (the editor refuses them, since a string edit changes the block's size).

Values are integer, float (`(nan)`, `(inf)`, `(neginf)` for the special ones) or string literals; strings escape `"`, ``, control and non-ASCII bytes as `\HH`. A trace's `(raw ...)` holds all its header bytes; raw bytes are informational and are not imported.

`writeHeaderPatch` writes a change set (a viewer's edits, `HeaderChange`s from `initHeaderChange`) in the same layout, for `importHeaders`.

Both directions stream: export writes through a buffer, import reads the document with a small strict tokenizer (documents are untrusted input; it bounds nesting, strings and numbers and only raises `SegFormatError`) and applies each entry as it is read, so the last entry for a field wins. Memory does not grow with the file or the document.

### `HeaderChange`

```nim fragment
HeaderChange = object
  scope*: HeaderScope        ## The file, a record or a trace.
  index*: int                ## Record or trace index (0 for the file).
  name*: string              ## `<block>.<field>`.
  old*, new*: FieldValue ## The file's value and the one to write; `old` is unset in a change
                         ## from `initHeaderChange`.
```

One field the import changes (or, in a dry run, would change).

### `ImportOptions`

```nim fragment
ImportOptions = object
  outPath*: string           ## Edit a copy made here instead of the file itself.
  journal*: string           ## Journal path; default `<target>.edits.nif`.
  dryRun*: bool              ## Only list the changes.
  force*: bool               ## Apply a document made from another file.
  onChange*: proc (c: HeaderChange) {.closure, gcsafe, raises: [CatchableError].} ## Called for each change the editor accepts (in a dry run: finds).
                                                                                  ## It must be gcsafe: capture a parameter or a local `ref`, not a global.
                                                                                  ## An exception it raises stops the import as a fatal diagnostic.
                                                                                  ## Accepted edits reach the file after their journal entries are
                                                                                  ## synced; an edit a failed sync or a stop drops, or whose write does
                                                                                  ## not reach the file, is reported in the log and counted in
                                                                                  ## `ImportResult.refused`, not `applied`.
```

Options for applying or previewing a header patch with `importHeaders`.

### `ImportResult`

```nim fragment
ImportResult = object
  applied*: int              ## Fields that reached the file (dry run: would); see `importHeaders`.
  refused*: int              ## Fields refused, dropped or not written, each once (see the log).
  log*: DiagLog              ## The import's problems; `isFatal` when edits were lost or it stopped.
```

Counts of applied and refused fields, and diagnostics from `importHeaders`.

### `exportHeaders`

```nim fragment
proc exportHeaders(f: SeismicFile; path: string; raw = true;
                   progress: Progress = nil)
```

Writes every named header field of `f` to the NIF file `path`, streamed through a buffer (memory does not grow with the file). `raw` adds each block's bytes, and each trace's whole header, as hex. The document is written to a new temporary file next to `path` and renamed when complete. Raises `ValueError` before writing if `f` is closed (even without traces) or `path` is the seismic file itself. Raises `IOError` if writing or the final flush fails. SEG-2 blocks also list their keyword strings (see the module doc).

`progress` is called about every MiB of the file (the share of traces written, in bytes) and once at the end; when it returns false the export stops with `SegCancelledError` and nothing is written (like a failed write, a cancel raises: this call reports by exceptions). A file that another program cut short while it was open (`cutShort`) stops it with `SegTruncatedError`, also when the export finds the cut, and nothing is written.

Raises: ValueError, SegTruncatedError, OSError, IOError, IOError, IOError, ValueError, SegTruncatedError, SegCancelledError, IOError.

### `importHeaders`

```nim fragment
proc importHeaders(path, nifPath: string; opts = ImportOptions()): ImportResult
```

Applies the headers document `nifPath` to `path` as a patch: each entry is compared with the file as edited so far and written only when it differs, through the journaled editor (batched: one journal sync per few thousand edits). With `opts.outPath`, `path` is copied there first and the copy is edited (a journal left from an earlier copy is discarded). A failed copy, its final flush included, is a fatal diagnostic and leaves `outPath` incomplete (on Windows it is removed). A document whose `(standard)`, `(traces)` or `(records)` disagree with the file is refused unless `opts.force`. Only the blocks the editor's setters name (`trace`, `ext1`, `gh1`, Rev 1/2 `gh3..`, `binary`) can be patched, and no SEG-2 block. Entry errors (unknown fields or traces) are logged, the first 50 one by one; refused edits are errors. Never raises: I/O and document problems are fatal diagnostics, and an import stopped by one keeps the edits written before it (journaled); a stop found before a batch's first write drops that batch's edits. A read that meets the file's stop (another program cut it short, or a read of it failed) ends the import with a fatal diagnostic at the file, not the document. The counts are the final outcomes, also when the import ends early: `applied` the fields that reached the file, and `refused` each field the editor refused, dropped (a failed journal sync, or a stop found before the batch's first write) or did not bring to the file (a write that failed or met the stop: the journal keeps it), once; a fatal diagnostic says how many accepted edits were not written, the field whose own call failed at the flush it caused among them (as the editor's line counts it). A field the editor accepts with nothing to write (a value finer than the field stores) already holds it: it counts as applied.

Raises nothing.

### `initHeaderChange`

```nim fragment
proc initHeaderChange(scope: HeaderScope; index: int; name: string;
                      value: FieldValue): HeaderChange
```

A change of field `name` (`<block>.<field>`, as in the listings) of the file (`hsFile`, index 0), record `index` or trace `index` to `value`, for `writeHeaderPatch`. A later change of the same field wins when the patch is imported. Raises `ValueError` for a malformed name or index.

Raises: ValueError.

### `writeHeaderPatch`

```nim fragment
proc writeHeaderPatch(changes: openArray[HeaderChange]; path: string)
```

Writes `changes` (their `new` values) as a NIF patch in the `exportHeaders` format, for `importHeaders` (a dry run first, preferably into a copy with `outPath`). The patch names no standard or counts, so `importHeaders` checks only its fields against the file. Consecutive changes of one block share a `(block ...)`. Written to a new temporary file next to `path` and renamed when complete. Raises `ValueError` for a malformed name or index (nothing is written) and `IOError` if writing or the final flush fails, leaving `path` as it was.

Raises: ValueError, IOError, IOError, IOError.

## parseSEG/model/indextypes

The trace index's data: where each trace lives (`TraceEntry`), how its samples are encoded (`TraceCodec`), and the whole index with the file headers (`TraceIndex`). `model/traceindex` builds and reads it and re-exports this module.

### `VerifyMode`

```nim fragment
VerifyMode = enum
  vfSampled,                ## Index computed from the file size; a sample of headers checked.
  vfFull                     ## Every trace header walked, as for any other file.
```

How `openSeismic` checks the trace headers of a fixed-length SEG-Y file (Rev 1 or later, binary header bytes 3503-3504 = 1).

### `OpenOptions`

```nim fragment
OpenOptions = object
  verify*: VerifyMode = vfSampled ## `vfSampled`: a fixed-length SEG-Y file is indexed from its size,
                                  ## with a sample of its headers checked; `vfFull` walks every header.
  cache*: string             ## An index cache written by `saveIndex`; "" for none.
  demuxDir*: string ## Where a multiplexed SEG-D file's demultiplexed copy goes; "" for the
                    ## OS temp directory.
  twosComplement8015*: bool  ## Read SEG-2 format-3 mantissas as two's complement.
  kind*: SeismicKind = skUnknown ## The standard to read the file as, without detecting it: for a file
                                 ## `detectKind` does not recognize, or takes for another standard.
                                 ## `skUnknown`, the default, detects.
  vendors*: VendorRegistry ## Vendor maps whose `(layout)` entries go over a SEG-Y file's own layout
                           ## when the map applies to it (`vendorLayout`): the keys and `fieldValue` then
                           ## read the bytes and divisors the map names. An index cache is not used when a
                           ## map has a layout (the keys it holds were read without it). The trace edit codes
                           ## of a map's `(deadTraceEdit)` count as dead in the SEG-D records it applies to
                           ## (`SegdRecord.deadTraceEdits`, `TraceKeys.status`); a cache holds the codes its keys
                           ## were read under and is used only under the same ones.
  access*: FileAccess = faAuto ## How the file's bytes are reached. `faAuto` (the default) reads
                               ## network files unmapped. On Windows it also reads USB and
                               ## hot-pluggable disks and volumes it cannot query unmapped (see
                               ## `FileAccess`).
                               ## `faMapped` maps it; `faUnmapped` reads it with `pread` into
                               ## parseSEG's own cache, where a failed read fails its call and the
                               ## next call tries again (see `FileAccess`). `SeismicFile.access` says
                               ## which one the open used.
                               ## `openSeismicBytes` takes no access: its file reports `faMapped`.
```

The rarely changed settings of `openSeismic` (see there). The defaults suit almost every open.

### `TraceEntry`

```nim fragment
TraceEntry = object
  offset*: int64             ## Medium offset of the trace header.
  headerBytes*: uint32       ## Header bytes before the samples (incl. extensions).
  numSamples*: uint32        ## Samples in the trace.
  record*: uint32 ## Indexes `codecs`: the SEG-D record index, 0 for SEG-Y, the codec of
                  ## the trace's sample format for SEG-2 (a SEG-2 file is one record).
  channelSet*: uint16 ## 0-based SEG-D channel set index, `NoChannelSet` if unknown (and for
                      ## SEG-Y); see `channelSetIndex`.
  scanType*: int8            ## 0-based SEG-D scan type index (BCD, < 100), -1 if unknown (SEG-Y).
  channelType*: uint8 ## SEG-D channel type of the trace's channel set (Rev 1/2 nibble, 1 =
                      ## seismic; Rev 3 byte, 0x10 = seismic); 0 for SEG-Y and unknown sets.
                      ## SEG-2: 1 + the `Seg2TraceType` ordinal of TRACE_TYPE, 0 if none.
```

Where one trace lives (24 bytes).

### `TraceCodec`

```nim fragment
TraceCodec = object
  kind*: SeismicKind         ## The standard, which says which format field applies.
  segyFormat*: Option[SampleFormat] ## SEG-Y format, when `kind == skSegy`; none if not decodable.
  order*: ByteOrder          ## SEG-Y and SEG-2 byte order.
  segdFormat*: Option[SegdSampleFormat] ## SEG-D format, when `kind == skSegd`; none if not decodable.
  seg2Format*: Option[Seg2SampleFormat] ## SEG-2 format, when `kind == skSeg2`; none if not decodable.
  twosComplement8015*: bool  ## SEG-D 8015 (and SEG-2 format 3) mantissas read as two's complement.
```

How the samples of one SEG-Y file, SEG-D record or SEG-2 sample format are encoded.

### `JoinGroup`

```nim fragment
JoinGroup = enum
  jgSourceXy,               ## `srcX`, `srcY`.
  jgReceiverXy,             ## `rcvX`, `rcvY`.
  jgSourceZ,                ## `srcZ`.
  jgReceiverZ,              ## `rcvZ`.
  jgOffset,                 ## `offset`: distance between the two ends.
  jgSourceStation,          ## `srcLine`, `srcPoint`, `srcIndex`.
  jgReceiverStation,        ## `rcvLine`, `rcvPoint`, `rcvIndex`.
  jgComponent,              ## `component`.
  jgMidpoint                 ## `cmpX`, `cmpY`: midpoint of the two ends.
```

The `TraceKeys` values a join can change, in the groups it changes them by (a `set[JoinGroup]` is two bytes).

### `TraceIndex`

```nim fragment
TraceIndex = object
  kind*: SeismicKind         ## The standard the file was read as.
  vendorLayout*: bool ## A vendor map's layout went over the file's (`OpenOptions.vendors`): its keys
                      ## were read through it, so `saveIndex` refuses it.
  entries*: seq[TraceEntry]  ## One per trace, in file order.
  codecs*: seq[TraceCodec]   ## One per SEG-D record; one for SEG-Y; one per sample format for SEG-2.
  contiguous*: bool ## Offsets are byte offsets in a plain file, so each trace's headers and
                    ## samples are contiguous there (false for tape images and devices, and
                    ## for multiplexed SEG-D).
  maxSamples*: int           ## Largest `numSamples`.
  segy*: SegyFile            ## SEG-Y file headers, when `kind == skSegy`.
  segdLabel*: Option[SegdStorageUnitLabel] ## The SEG-D storage unit label, if any.
  segdRecords*: seq[SegdRecord] ## SEG-D record headers and trailers, by record index.
  segdToc*: seq[SegdToc]     ## SEG-D Rev 3 Table of Contents files met.
  seg2*: Seg2File ## The SEG-2 File Descriptor Block, when `kind == skSeg2` (trace
                  ## descriptors are re-read from the map: `SeismicFile.seg2Trace`).
  log*: DiagLog              ## Diagnostics of the walk.
  detected*: bool            ## The stream was identified as `kind` and walked.
  keys*: seq[TraceKeys] ## Per-trace geometry, parallel to `entries`; empty unless the index was
                        ## built with `keys = true` (184 bytes per trace).
  segyIntervalUs*: float64 ## SEG-Y: the effective sample interval every trace shares (µs for time
                           ## data), NaN when unknown, when traces differ or when there are none. For
                           ## SEG-D this field is 0 (see `summary`).
  joined*: bool ## `keys` were changed by `applyGeometry` or `applySurvey`, so they are
                ## no longer the file's own (`saveIndex` refuses such an index).
  joinedTraces*: seq[set[JoinGroup]] ## Per trace, the groups of keys a join (`applyGeometry`, `applySurvey`)
                                     ## wrote (`writtenGroups`); empty until a join changes a trace. A
                                     ## `HeaderEditor` keeps these values when it refreshes a trace's keys
                                     ## from its edited headers; the trace's other keys follow the headers.
  keysRevision*: int ## 0 as opened; goes up whenever `keys` change (`ensureKeys`,
                     ## `applyGeometry`, `applySurvey`, `HeaderEditor` writes). Data derived
                     ## from the keys can be tagged with it and rebuilt when it changes.
```

Every trace's location plus the file-level headers.

### `NoChannelSet`

```nim fragment
NoChannelSet = 0xFFFF'u16
```

`TraceEntry.channelSet` of a trace without a known channel set. The reader allows at most 65535 sets per scan type, so index 65535 is free.

### `changedGroups`

```nim fragment
func changedGroups(before, after: TraceKeys): set[JoinGroup]
```

The groups in which `after` differs from `before` (two unknown values, NaN, are the same): what a join changed in a trace's keys. For `markJoined`, a join that replaces known values takes `writtenGroups`.

Raises nothing.

### `writtenGroups`

```nim fragment
func writtenGroups(before, after: TraceKeys; overwrite: bool): set[JoinGroup]
```

Returns the groups a join changed (`changedGroups`) for `markJoined`. When a source or receiver X/Y changed and both ends are known in `after`, also includes each value `deriveGeometry` wrote, even if equal. It writes each with `overwrite` or when unset in `before` (offset NaN or zero, either midpoint coordinate NaN). Empty when nothing changed.

Raises nothing.

### `markJoined`

```nim fragment
proc markJoined(ix: var TraceIndex; trace: int; groups: set[JoinGroup])
```

Records that a join wrote the `groups` of trace `trace`'s keys (`joinedTraces`), for code that joins geometry itself; `writtenGroups` gives them from the keys before and after. For a selective join, pass only the groups whose joined values it kept. Mark only what the join changed, and the offset and midpoint it derived from ends it replaced even if they came out equal: a `HeaderEditor` keeps the marked values over the trace's headers, and lets the rest follow them. It derives each marked offset (`jgOffset`) or midpoint (`jgMidpoint`) again when the header coordinates of an unjoined end change and both ends are known. The joining code bumps `keysRevision` once per join that changed keys.

Raises nothing.

### `joinedGroups`

```nim fragment
func joinedGroups(ix: TraceIndex; trace: int): set[JoinGroup]
```

The groups of trace `trace`'s keys a join wrote (none before a join).

Raises nothing.

### `channelSetIndex`

```nim fragment
func channelSetIndex(e: TraceEntry): int
```

The 0-based channel set index, -1 if unknown.

Raises nothing.

### `len`

```nim fragment
func len(ix: TraceIndex): int
```

The number of traces indexed.

Raises nothing.

### `sampleOffset`

```nim fragment
func sampleOffset(e: TraceEntry): int64
```

Medium offset of the trace's first sample byte.

Raises nothing.

### `known`

```nim fragment
func known(c: TraceCodec): bool
```

True when the samples are decodable (the format is known).

Raises nothing.

### `dataBytes`

```nim fragment
func dataBytes(c: TraceCodec; samples: int): int
```

Bytes holding `samples` samples (0 for an undecodable format).

Raises nothing.

### `dataBytes`

```nim fragment
func dataBytes(ix: TraceIndex; i: int): int
```

Sample bytes of trace `i`.

Raises nothing.

### `prefersFloat64`

```nim fragment
func prefersFloat64(ix: TraceIndex): bool
```

True when some trace's format would lose precision in float32.

Raises nothing.

## parseSEG/model/indexwalk

Format detection and the index walk: `detectKind` tells SEG-Y, SEG-D and SEG-2 apart from a file's first bytes, and `buildIndex` walks any `RecordSource` (disk, tape image, tape device) with the readers' `headersOnly` mode to index every trace: sample bytes are skipped, by seeking where the source can (a fixed-length SEG-Y file on a `MemFileSource` is indexed from its size when asked for, `vfSampled`, and its keys are then read from the mapped headers). Each trace costs one 24-byte `TraceEntry` (room for the entries is reserved from the file size after the first trace), and 184 bytes of `TraceKeys` with `keys`. Header objects are kept per file (SEG-Y, SEG-2) or per record (SEG-D), never per trace. `openSeismic` (`traceindex`) runs it on the file it maps.

### `detectKind`

```nim fragment
func detectKind(head: openArray[byte]): SeismicKind
```

Guesses the standard from the first bytes of a stream (pass at least 3728). SEG-2: the File Descriptor Block ID (`55 3A` or `3A 55`) and the first trace's block ID or a plausible fixed part (`isSeg2`); neither SEG-Y text nor a SEG-D BCD file number can start that way. SEG-D: a storage unit label or a Table of Contents file. SEG-Y: a textual header starting with `C` that is mostly printable EBCDIC or ASCII, possibly after a 128-byte tape label. Otherwise SEG-D if the bytes are a plausible General Header #1 (a SEG-D file number 43xx starts with ASCII `C`, but its next 3200 bytes are not text). Last, SEG-Y whose textual header is not card text (blank, zero-filled, free text, a lower-case `c`): when the 400 bytes behind it, at 3200 or behind a tape label at 3328, are a plausible binary header (`looksLikeBinaryHeader`). `skUnknown` if nothing fits; `OpenOptions.kind` opens such a file as the standard the caller knows it to be.

Raises nothing.

### `buildIndex`

```nim fragment
proc buildIndex(src: RecordSource; kind: SeismicKind;
                twosComplement8015 = false; keys = false;
                progress: Progress = nil; verify = vfFull;
                vendors = VendorRegistry()): TraceIndex
```

Walks the stream at the current position of `src` with headers only and indexes every trace; with `keys`, also collects each trace's geometry (for `gathers` and `componentGroups`). Problems go to `log`, as with the readers. SEG-2 is read from the start of a `MemFileSource` (its pointers are file offsets); `twosComplement8015` then applies to its format 3. Raises `ValueError` for `skUnknown` and for SEG-2 on another source.

The entries of a multiplexed SEG-D record point at its scans (its traces have no bytes of their own), so such an index is not `contiguous` and refuses range reads; `openSeismic` indexes a demultiplexed copy instead.

`progress` is called about every MiB of the walk with the medium offset reached and the source's size (-1 unless it is a `MemFileSource`), and once at the end; when it returns false the walk stops with `SegCancelledError`.

`verify = vfSampled` indexes a fixed-length SEG-Y file on a `MemFileSource` from its size, as `openSeismic` does by default (see there), and with `keys` reads the keys from every mapped trace header; the default walks every trace.

`vendors`: maps whose `(layout)` applies to a SEG-Y file go over its layout, and the `(deadTraceEdit)` codes of those that apply to a SEG-D record go into its `deadTraceEdits` (`OpenOptions.vendors`).

A `MemFileSource` that another program cuts short during the walk gives the index of what the walk saw (zeros past the cut): ask `src.cutShort` afterwards, as `openSeismic` does (it raises `IOError` then).

Raises: IOError, SegCancelledError, SegTruncatedError, ValueError.

## parseSEG/model/keys

Per-trace geometry keys: who shot a trace and where it was recorded.

Gather detection and component grouping (`gathers`) work on these keys instead of on format-specific headers, so they treat SEG-Y, every SEG-D revision and SEG-2 alike. Unknown values are NaN (floats) or 0 (codes).

Where the values come from:

- SEG-Y: the layout-aware `geometry` (source/group coordinates, energy source point or shotpoint, field record, channel, ensemble, offset; zero coordinate pairs and source points count as unknown); the component is the trace identification code when it names a component (11-17, 27-41). The source point is the energy source point (bytes 17-20), or the scaled shotpoint (197-202) when there is no energy source point or the shotpoint is that point with its fraction (99.5 beside 100). Stations come from the names `sht_line`, `sht_point`, `sht_index`, `rec_line`, `rec_point`, `rec_index` when the file's Layout stanza has them (a SEG-D file converted by this library keeps its stations so; a line and point that are both 0 are no station).

- SEG-D Rev 1/2: the source from the record's first General Header #N; the receiver from Trace Header Extension #1 (line, point, point index); the component is the sensor type (byte 21), as 2.x has no group field. In every SEG-D revision a line and point that are both 0 are a header left empty: that station stays unknown (NaN, index 0).

- SEG-D Rev 3: the source from a Source Description block (0x15-0x19, 0x1F) in the trace's extensions, else in the record's general header blocks; a source Position attaches only to that selected description, not to a later one. A Position in the trace extensions that does not follow a source description is the receiver's, even when the only source description is in the general header: that shape is a shot gather's receiver position (description in the general header, position after Trace Header Extension #1). The receiver station is THE#1, plus depth and reshoot indices; the component is THE#1 byte 9 (group index), else the sensor type.

- SEG-2: the trace strings (see `traceKeys(Seg2File, Seg2Trace)`).

Timing and status (`t0Ms`, `intervalUs`, `traceCode`, `status`): SEG-Y from the delay, time scalar, interval and trace identification code fields (`segyStatus`), the delay and the code where the layout has them (a Layout stanza may move them; one that keeps something else in their bytes leaves `t0Ms` NaN and the code 0), the interval always at bytes 117-118 and Extension 1's, where the reader reads it; SEG-D from the trace's channel set (start time, interval, channel type), its own source info for a Rev 3 Timestamp with zero set start, and its trace edit code (`segdStatus`, with the codes a vendor map adds); SEG-2 from DELAY, SAMPLE_INTERVAL and TRACE_TYPE. `inline` and `crossline` are SEG-Y only (the layout's `iline` and `xline`).

The trace time (`time`, UTC POSIX seconds):

- SEG-Y: trace bytes 157-166 (year, day of year, hour, minute, second; Ext1 bytes 141-144 add nanoseconds; elsewhere when a Layout stanza moves them) in the time basis of bytes 167-168, or of binary bytes 3511-3512 (Rev 2 and later) when those are 0. GMT (2) and UTC (4) are taken as they are, GPS (5) is converted to UTC with the leap second table, and an unset basis (0) is read as UTC, as most files leave it unset; local (1) and other (3) times are unknown (NaN). Year 0 is unknown; years 1-99 (Rev 0 files) are 1950-2049.

- SEG-D Rev 1/2: the record's GH#1 date and time (1 s resolution; years 1950-2049).

- SEG-D Rev 3: sample 0 from the trace's Timestamp block (0x42) plus its signed first timing word and sample skew, else the GH#3 time zero (GPS µs), else GH#1 as for Rev 1/2. Relative Timestamps give no UTC clock.

- SEG-2: ACQUISITION_DATE/TIME (`Seg2File.acquisitionTime`).

`timeOrigin` says which of those supplied `time`. `toNone` when it is unknown, for keys a caller built, and for SEG-2 (that reader is not classified). `firstSampleUs` is sample 0 in whole UTC microseconds. It rounds a first-sample clock or adds `t0Ms` to a time-zero clock. Time-drift blocks are ignored.

### `traceKeys`

```nim fragment
proc traceKeys(gr: GeometryReader; t: SegyTrace): TraceKeys
```

The keys of a SEG-Y trace, resolved through its file's layout (`initGeometryReader(file)`, made once per file).

Raises nothing.

### `traceShotTime`

```nim fragment
func traceShotTime(area: openArray[byte]; recordZero: int64): Option[int64]
```

The shot time stated by a Rev 3 trace's own extensions, in microseconds in the file's time scale. Requires a Timestamp and usable Additional Source Info. Zero source time means record zero only in the trace's named source group.

Raises nothing.

### `traceStartUs`

```nim fragment
func traceStartUs(rec: SegdRecord; t: SegdTrace): float64
```

The start time, in microseconds after the trace's shot, that a channel set has to state for this trace: the set's own, or for a stamped Rev 3 trace whose set starts at 0 the Timestamp minus the shot, by the rule that gives `t0Ms`. The first timing word and the sample skew are not in it: they stay in the trace header. NaN when the shot or the channel set is unknown.

Raises: SegTruncatedError.

### `segdStatus`

```nim fragment
func segdStatus(rec: SegdRecord; t: SegdTrace): TraceStatus
```

Auxiliary for a channel set that is not seismic (Rev 1/2 channel type 1, Rev 3 0x10 seismic and 0x11 electromagnetic), also when zeroed; else dead for trace edit codes 1 and 2 (header byte 12: zeroed) and for those a vendor map adds (`rec.deadTraceEdits`), unknown for an unknown channel set, else live.

Raises nothing.

### `ComponentSource`

```nim fragment
ComponentSource = enum
  csNone,                   ## The headers gave no known component.
  csSegyTraceCode,          ## SEG-Y trace identification code.
  csSegdGroupIndex,         ## SEG-D Rev 3 group index in Trace Header Extension #1.
  csSegdSensorType,         ## SEG-D sensor type in Trace Header Extension #1.
  csSeg2Receiver             ## SEG-2 RECEIVER keyword.
```

The header field that supplied a trace's component code.

### `traceKeys`

```nim fragment
proc traceKeys(rec: SegdRecord; t: SegdTrace): TraceKeys
```

The keys of a SEG-D trace in record `rec`. The delay is the channel set's start when the trace has no Timestamp or that start is not zero. A stamped Rev 3 trace with a zero set start gets it from its own source info, or zero if sample 0 equals record zero, else it is unknown (NaN).

Raises: SegTruncatedError.

### `traceKeys`

```nim fragment
proc traceKeys(f: Seg2File; t: Seg2Trace): TraceKeys
```

The keys of a SEG-2 trace, from its keyword strings (`seg2.md` §7.2):
- `record`: SHOT_SEQUENCE_NUMBER (the trace's, else the file's);

- `ensemble`: CDP_NUMBER; `channel`: CHANNEL_NUMBER;

- `srcPoint` / `rcvPoint`: `SOURCE_` / RECEIVER_STATION_NUMBER;

- `srcLine` = `rcvLine`: LINE_ID when it is a number;

- source and receiver x, y, z: `SOURCE_` / RECEIVER_LOCATION, in the file's UNITS (a one-value location is x along the line, y = 0, so offsets still follow); z plus DATUM when DATUM is given;

- `component`: RECEIVER's type as a SEG-Y trace identification code: VERTICAL_GEOPHONE 12 (vertical), SH_HORIZONTAL_GEOPHONE 13 (crossline), SV_HORIZONTAL_GEOPHONE 14 (inline), else 0;

- `time`: the file's ACQUISITION_DATE/TIME (`acquisitionTime`);

- `t0Ms`: DELAY × 1000 (0 without one); `intervalUs`: SAMPLE_INTERVAL;

- `status`: from TRACE_TYPE (`tsUnknown` without one);

- `offset` and the midpoint: derived from the locations.

Raises: ValueError.

### `traceKeys`

```nim fragment
proc traceKeys(f: SegyFile; t: SegyTrace): TraceKeys
```

The keys of a SEG-Y trace (resolves the layout on every call).

Raises nothing.

### `StationKey`

```nim fragment
StationKey = object
  line*, point*: float64     ## Line and point numbers, rounded to 1/100 by `stationKey`.
  index*: int16              ## 0 in a table entry matches any index.
```

A survey station: line, point and point index (see `stationKey`).

### `Coordinates`

```nim fragment
Coordinates = object
  x*, y*, z*: float64        ## z may be NaN.
```

A station's position, in the survey's grid units.

### `GeometryTable`

```nim fragment
GeometryTable = object
  sources*, receivers*: Table[StationKey, Coordinates] ## Positions by `stationKey`.
```

Source and receiver coordinates by station.

### `hash`

```nim fragment
func hash(k: StationKey): Hash
```

Consistent with `==` (0.0 and -0.0 hash alike).

Raises nothing.

### `==`

```nim fragment
func `==`(a, b: StationKey): bool
```

Same line, point and index.

Raises nothing.

### `stationKey`

```nim fragment
func stationKey(line, point: float64; index: int16): StationKey
```

The table key of a station. Line and point are rounded to 1/100, the resolution of survey files (SPS F10.2), so values decoded from binary fractions (SEG-D) match the same station.

Raises nothing.

### `addSource`

```nim fragment
proc addSource(g: var GeometryTable; line, point: float64; index: int16;
               x, y: float64; z = NaN)
```

Adds or replaces a source station; `index` 0 matches any point index.

Raises nothing.

### `addReceiver`

```nim fragment
proc addReceiver(g: var GeometryTable; line, point: float64; index: int16;
                 x, y: float64; z = NaN)
```

Adds or replaces a receiver station; `index` 0 matches any point index.

Raises nothing.

### `applyGeometry`

```nim fragment
proc applyGeometry(k: var TraceKeys; g: GeometryTable; overwrite = false): bool
```

Fills the trace's source and receiver coordinates from `g` (only where unknown, unless `overwrite`), then its offset and midpoint. True if a value changed: a trace that already holds the table's values is not changed, with or without `overwrite`. Line and point are matched rounded to 1/100, and a trace without a point index (0) also matches index 1. A table z of NaN keeps a known elevation. With `overwrite`, the offset and midpoint are recomputed from the new coordinates; otherwise only unknown ones are filled (a signed SEG-Y header offset stays). Workers may share `g` read-only.

Raises nothing.

## parseSEG/model/keytypes

The per-trace geometry keys (`TraceKeys`) and their helpers, apart from the code that reads them from each standard (`model/keys`, which re-exports this module), so the library's SEG-Y key reader (`private/segykeys`) can build them.

### `TraceStatus`

```nim fragment
TraceStatus = enum
  tsUnknown,                ## The headers do not say (SEG-Y trace code 0, -1 or an optional code).
  tsLive,                   ## Seismic data.
  tsDead, ## Dead or intentionally zeroed (SEG-Y codes 2 and 3, SEG-D trace edit 1 and 2
           ## and the codes of a vendor map's `(deadTraceEdit)`, SEG-2 `TRACE_TYPE DEAD`).
  tsAuxiliary ## Not seismic data: SEG-Y time break, uphole, sweep, timing, water break,
              ## gun signature, vibrator and velocity/depth pair codes; SEG-D channel types
              ## other than seismic (and EM); SEG-2 `TEST_DATA` and `UPHOLE`.
```

What a trace holds (`TraceKeys.status`).

### `TraceCodeRev`

```nim fragment
TraceCodeRev = enum
  tcrCaller,                ## The caller's code, in the numbering of the file it is written to.
  tcrRev0,                  ## Read from a Rev 0 file (codes 1-8 defined).
  tcrRev1,                  ## Read from a Rev 1 file (codes 1-22 defined).
  tcrRev2                    ## Read from a Rev 2 file (codes 1-41 defined).
```

The SEG-Y revision a `TraceKeys.traceCode` is numbered in.

### `SensorClass`

```nim fragment
SensorClass = enum
  scUnknown = "unknown",    ## Sensor not identified: matches no letter.
  scHydrophone = "hydrophone", ## Pressure / hydrophone: `H*`.
  scGeophone = "geophone",  ## Geophone or particle motion: `G*`.
  scOther = "other"          ## Another identified receiver: `R*`.
```

Which SPS receiver point-code letter a trace matches (`sensorClass`).

### `TimeOrigin`

```nim fragment
TimeOrigin = enum
  toNone,                   ## Unknown, or not recorded.
  toFirstSample,            ## SEG-D Rev 3 Timestamp (0x42) plus first timing word and skew.
  toRecordTimeZero,         ## SEG-D Rev 3 GH#3 time zero (microseconds).
  toHeaderSeconds,          ## Header clock of whole seconds (SEG-D GH#1, SEG-Y without a fraction).
  toHeaderSubsec             ## Header clock with a sub-second part (SEG-Y nanoseconds).
```

Where `TraceKeys.time` came from. `toNone` for keys a caller built (`initTraceKeys`) and when the headers did not give a time.

### `TraceKeys`

```nim fragment
TraceKeys = object
  record*: float64           ## SEG-Y field record number; SEG-D file number.
  ensemble*: float64         ## SEG-Y ensemble (CDP) number; NaN for SEG-D.
  offset*: float64           ## SEG-Y source-receiver offset; NaN for SEG-D.
  srcLine*, srcPoint*: float64 ## The source station. SEG-Y has a point only (the energy source point,
                               ## or the scaled shotpoint when that is the same point with its
                               ## fraction), unless the file's Layout stanza names `sht_line`,
                               ## `sht_point`, `sht_index` (as a SEG-D file converted by this library
                               ## does).
  srcX*, srcY*: float64      ## Source position, scaled, in the file's (or survey's) coordinate units.
  rcvLine*, rcvPoint*: float64 ## The receiver station; SEG-Y: only from a Layout stanza's `rec_line`,
                               ## `rec_point`, `rec_index`.
  rcvX*, rcvY*: float64      ## Receiver position, as `srcX`, `srcY`.
  srcZ*, rcvZ*: float64      ## Source and receiver elevation (SEG-Y scaled; SEG-D coordinate 3).
  cmpX*, cmpY*: float64      ## Midpoint: SEG-Y CDP X/Y, else halfway between source and receiver.
  srcIndex*: int16           ## SEG-D source point index.
  rcvIndex*: int16           ## SEG-D receiver point index.
  depthIndex*, reshootIndex*: uint8 ## SEG-D Rev 3 THE#1 bytes 10 and 8.
  sensorType*: uint8         ## SEG-D THE#1 byte 21.
  component*: uint8          ## Distinguishes the components of one station (see module doc).
  traceCode*: int16 ## SEG-Y trace identification code (the layout's `trctype`: bytes 29-30
                    ## unless a Layout stanza moves it) as stored; 0 when unknown and for
                    ## SEG-D and SEG-2.
  status*: TraceStatus       ## Live, dead or auxiliary (see `TraceStatus`).
  traceCodeRev*: TraceCodeRev ## The revision `traceCode` is numbered in: the SEG-Y reader sets it to
                              ## the file's, so the writer can tell a code the source revision left
                              ## undefined (status unknown) from one the output revision defines
                              ## differently, and does not carry it over. `tcrCaller` (the default,
                              ## also for SEG-D and SEG-2) is a code the caller chose for the output.
  channel*: float64 ## Channel (trace) number in the field record: SEG-Y the layout's `chan`
                    ## (bytes 13-16; NaN when 0, and when a Layout stanza keeps something
                    ## else there), SEG-D the demux trace number (Rev 3: extended when
                    ## `FFFF`). Survey relation records (SPS X) map (record, channel) to
                    ## stations.
  time*: float64 ## When the trace was recorded, in UTC POSIX seconds (fractional); NaN if
                 ## unknown. SEG-Y: the layout's date and time fields (trace bytes
                 ## 157-168) in their time basis; SEG-D: GH#1, for Rev 3 the trace's
                 ## corrected Timestamp or the GH#3 time zero (see the module documentation).
                 ## `timeOrigin` distinguishes sample 0 from time zero. A relative Timestamp
                 ## leaves the UTC clock unknown.
                 ## Changing `time` by a microsecond or more replaces the recorded
                 ## fraction for `firstSampleUs` and writing. The origin stays the same.
  t0Ms*: float64 ## Time of sample 0 in ms (in ms also for SEG-Y depth data, whose "time"
                 ## fields hold depths). SEG-Y: the delay recording time (the layout's
                 ## `delay`: bytes 109-110) times the time scalar (bytes 215-216, Rev 1
                 ## and later; 0 means 1). SEG-D uses the channel set's start time. With
                 ## a Rev 3 Timestamp and zero set start, it uses sample 0 minus the
                 ## trace's own source time (a zero source time means record zero when
                 ## it follows the trace's named source description), or zero if sample 0
                 ## equals record zero. The same rules apply to relative Timestamps.
                 ## SEG-2 uses DELAY × 1000. NaN when the headers cannot give a delay.
  intervalUs*: float64 ## The trace's sample interval in µs (Hz or m/ft for SEG-Y non-time
                       ## data), exactly as `sampleIntervalUs(f, trace)` resolves it; NaN when
                       ## the headers cannot give it. SEG-Y traces with no interval of their
                       ## own use the binary header's interval.
  inline*, crossline*: float64 ## SEG-Y: the layout's `iline` and `xline` (Rev 1 and later: bytes 189 and
                               ## 193, unless a Layout stanza or vendor map moves them); 0 counts as
                               ## unset. NaN when unset, and for SEG-D and SEG-2.
```

Geometry of one trace (NaN / 0 where unknown), 184 bytes. SEG-Y values come through the file's layout. A SEG-D Rev 3 source Position attaches only to the Source Description that was chosen as the trace's source, not to a later one; a Position in the trace extensions that follows no source description is the receiver's, even when the only source description is in the general header.

### `initTraceKeys`

```nim fragment
func initTraceKeys(): TraceKeys
```

All values unknown.

Raises nothing.

### `segyStatus`

```nim fragment
func segyStatus(code: int16; major: int): TraceStatus
```

The status a SEG-Y trace identification code gives (`TraceStatus`). This is the rule used by `TraceKeys.status`. Rev 0 admits codes 1-8, Rev 1 admits 1-22, and Rev 2 admits 1-41 after clearing the interpolation bit (16384) on nonnegative codes. Within those ranges, 2 and 3 are `tsDead`, 1, 11-17, 25 and 27-41 are `tsLive`, and the other codes are `tsAuxiliary`. Codes outside the revision's range are `tsUnknown`.

Raises nothing.

### `timeOrigin`

```nim fragment
func timeOrigin(k: TraceKeys): TimeOrigin
```

Where `time` came from. `toNone` for keys a caller built and when the headers did not give a time.

Raises nothing.

### `noteRecordedTime`

```nim fragment
proc noteRecordedTime(k: var TraceKeys; origin: TimeOrigin; utcUs: int64)
```

Records where `time` came from and the exact microsecond of the recorded instant `utcUs` (UTC microseconds since 1970). Set `time` first. A caller who only sets `time` leaves the origin `toNone`.

Raises nothing.

### `firstSampleUs`

```nim fragment
func firstSampleUs(k: TraceKeys): Option[int64]
```

UTC microseconds since 1970 of sample 0, exact where the file is exact. An edit of at least one microsecond to `time` uses the new value rounded once to microseconds (within 1 µs). Assigning the same value keeps the file's exact instant. A first-sample timestamp (`toFirstSample`) is that instant; a time-zero source (`toRecordTimeZero`, `toHeaderSeconds`, `toHeaderSubsec`) adds `t0Ms`, rounded to the nearest microsecond. None when the time is unknown, the origin was not recorded (`toNone`, the default for keys a caller built), or a time-zero source has no `t0Ms`.

A SEG-D Rev 3 Timestamp includes the first timing word and sample skew. Relative Timestamps have no UTC clock. Time-drift blocks are ignored.

Raises nothing.

### `sampleTimeUs`

```nim fragment
func sampleTimeUs(k: TraceKeys; n: int64): Option[int64]
```

UTC microseconds of sample `n` (0 is sample 0): `firstSampleUs` plus `n` sample intervals, rounded to the nearest microsecond. None when the first-sample UTC time or the interval is unknown.

Raises nothing.

### `sampleAtUs`

```nim fragment
func sampleAtUs(k: TraceKeys; us: int64): float64
```

Fractional sample index of UTC microseconds `us` (0 is sample 0). NaN when the first-sample time is unknown or the interval is unknown or 0. The inverse of `sampleTimeUs` when `n` times the interval is a whole number of microseconds.

Raises nothing.

### `isSeismic`

```nim fragment
func isSeismic(k: TraceKeys): bool
```

The trace is not auxiliary (live, dead or of unknown status).

Raises nothing.

### `hasSourceXY`

```nim fragment
func hasSourceXY(k: TraceKeys): bool
```

Both source coordinates are known.

Raises nothing.

### `hasReceiverXY`

```nim fragment
func hasReceiverXY(k: TraceKeys): bool
```

Both receiver coordinates are known.

Raises nothing.

### `sensorClass`

```nim fragment
func sensorClass(k: TraceKeys): SensorClass
```

The sensor class of a trace, for matching an SPS receiver point code (`H*` hydrophone, `G*` geophone or other particle-motion sensor, `R*` any other identified receiver). Unknown matches no letter.

SEG-D `sensorType` (THE#1 byte 21), when it is not 0, decides and `component` is not consulted (Rev 3 stores a group index there): 1 hydrophone; 2-5 geophone and 6-9 accelerometer (particle motion); 21 (0x15) electric dipole and 22 (0x16) magnetic coil (other). Any other non-zero value is unknown.

Otherwise the SEG-Y trace identification code (`traceCode`; Rev 2 clears bit 14, the interpolated flag, when the code is non-negative; Rev 0, Rev 1 and a caller-supplied code are used as stored), or `component` when `traceCode` is 0 and `component` holds a component code (SEG-2 writes 12, 13 or 14): 11 pressure sensor (hydrophone); 12-17 vertical, cross-line, in-line and rotated particle motion, and 39-41 rotational pitch, roll and yaw (geophone); 27-38 electric and magnetic field components (other). Anything else, including 0, -1 and 1 (seismic, sensor not named), is unknown.

Raises nothing.

### `deriveGeometry`

```nim fragment
func deriveGeometry(k: var TraceKeys; overwrite = false)
```

Fills `offset` (the source-receiver distance) and the midpoint from the coordinates when both ends are known. An existing non-zero offset (e.g. SEG-Y's signed header offset) and midpoint are kept unless `overwrite`; a zero offset counts as unset (SEG-Y headers hold 0 when not filled).

Raises nothing.

## parseSEG/model/prefetch

Read-ahead on worker threads.

A `Prefetcher` decodes a trace range of a `SeismicFile` in chunks of `chunkTraces` traces, ahead of the consumer, into a bounded ring of `depth` chunks, on `workers` threads (1 by default; more for the slow formats: IBM float, SEG-D 8015/8024). Chunks still reach the consumer in order. The ring is capped at `maxRingBytes` (4 MiB by default), so the chunk just decoded is still in the CPU cache when it is taken. The consumer (e.g. a viewer's UI thread) polls with `tryNext` (never blocks) or waits with `next`; `seek` jumps elsewhere (chunks decoded for the old position are dropped). With `quickFirst`, the first chunk of the range and of every `seek` holds a quarter of `chunkTraces`, so it is decoded about 4 times sooner; the rest follow at full size.

```
var f = openSeismic("survey.sgd")
var p = newPrefetcher[float32](f, 0 ..< f.len, chunkTraces = 512, depth = 4)
for c in p.chunks:             # or `while p.next(c)`, or `tryNext` to poll
  show(c.first, c.samples)      # [c.count, cols] tensor, owned by the caller
  for d in c.log: echo d.msg    # one error per trace that could not be decoded
p.close()
```

Each chunk says which trace each row is (`rows`, a `TraceRows`: trace, keys, sample count, channel set) and which rows failed (`failedRows`). With `uniform`, chunks are cut short where the channel set or the sample interval changes, so each has one interval. A `transform` hook (`ChunkTransform`) processes each chunk on its worker thread right after it is decoded, while it is still in the CPU cache.

A consumer that is done with each chunk before it takes the next can hand its buffer back, so a steady scroll allocates nothing: `nextInto` / `tryNextInto` swap the caller's previous `samples` into the slot, and `recycle` returns a tensor for a later `next` to reuse.

```
var c: PrefetchChunk[float32]
while p.nextInto(c):           # c's previous buffer becomes a decode target
  show(c.first, c.samples)
```

Ownership: the workers share no managed memory with the consumer, and make no managed objects at all (decode failures are statuses). They read the file's map and index through raw pointers, decode into slot buffers that the consumer thread allocated (`tryDecodeEntry`), one chunk per slot claimed under the lock, and note the rows that failed in a plain array of the slot; the consumer turns those into the chunk's diagnostics. When the consumer takes a chunk, it takes the slot's tensor and gives the slot another one, so a tensor returned by `next` is never written again. That one is fresh, or one the caller gave up: the previous chunk's with `nextInto`, a `recycle`d one. Only tensors of the slot shape whose storage they own alone (no copy, view or `fromBuffer` shares it) are reused; others are dropped. A chunk shorter than `chunkTraces` (the first with `quickFirst`, the last of a range, a `uniform` cut) gets the slot's tensor as well: its `samples` are a view of the first `count` rows, nothing is copied. Given back (`nextInto`, `recycle`), that buffer is a slot buffer again; kept, it keeps the whole `chunkTraces × cols` buffer alive, so `clone` a short chunk that is kept for long.

Lifetime: the prefetcher pins the file's map, so `f.close()`, the file going out of scope, or handing it to an editor (`openEditor(f)`) while it runs is safe: the map and the index tables the prefetcher reads (trace entries, codecs and stored keys) stay alive until the prefetcher's `close`. From then on the prefetcher reads its own copy of those tables: its chunks' `rows` show the keys as they were when the file was closed or handed over, not later edits, until the prefetcher is made again. What remains a rule: do not change the file's index (`applySurvey`, `applyGeometry`, assigning to `f.index`) while a prefetcher runs, and stop every reader that was made after `openEditor` before the editor writes: an edit refreshes the stored keys in place, under a transform that may be reading them. `ensureKeys` is the one change a running prefetcher survives, but it does not see the new keys (see `newPrefetcher`).

Closing never waits without bound for a worker stopped in a read (a network share that does not answer): past `closeTimeout` the prefetcher gives up on it (`close` returns false) and hands it what it may still touch; `reapPrefetchers` frees that once the worker has returned.

Threads: a prefetcher belongs to one thread: call its consumer procs, `close` included, from the thread that made it. Several threads may each make, use and close prefetchers of their own on one open file at the same time (a background job beside the UI's read-ahead), and read it with `readTracesInto` meanwhile. While another thread reads the file or has a prefetcher on it, no thread may change its index (`ensureKeys`, `applySurvey`, `applyGeometry`, a `HeaderEditor`), close it, hand it to an editor or let it go out of scope: closing a file before its prefetchers is for the thread that opened it and the prefetchers it made itself.

### `ChunkTransform`

```nim fragment
ChunkTransform[T] = proc (worker: int; samples: ptr UncheckedArray[T];
                          rows, cols: int; traces: TraceRows;
                          failed: openArray[int]; user: pointer) {.nimcall,
    gcsafe, raises: [].}
```

A per-chunk hook (`newPrefetcher`'s `transform`), run on the worker thread right after the chunk is decoded, while it is still in the CPU cache: `worker` is the worker's index (`0 ..< workers`, e.g. for per-worker scratch), `samples` the `rows × cols` row-major chunk (it may change them in place), `traces` the chunk's rows, `failed` the rows that could not be decoded (left zero), `user` the pointer given to `newPrefetcher`. It must not raise, and may reach only memory that outlives the prefetcher through raw pointers (no closures: it may capture nothing ref-counted).

A `Defect` raised in the hook ends the process: it is raised on a worker thread, where nothing can catch it (an index out of bounds, an overflow in a checked build, a failed `doAssert`, `keysAt` on rows without keys). Every kernel reached from the hook must therefore be free of Defects for any samples and keys: check sizes and `hasKeys` before the prefetcher is made, and treat bad data as data.

A chunk that a `seek` or a `close` dropped while it was decoded is not transformed, so the hook cannot be used to count chunks decoded.

### `Prefetcher`

```nim fragment
Prefetcher[T] = object
```

Read-ahead state; not copyable, and it belongs to the thread that made it. Call `close` when done. Several threads may each make and close prefetchers on one open file, but its index must not change, nor the file be closed, while another thread uses it.

### `PrefetchChunk`

```nim fragment
PrefetchChunk[T] = object
  first*: int ## Position of the chunk's first row: its trace index, or in selection
              ## mode its position in the selection (`traceAt` maps it).
  count*: int                ## Traces in the chunk.
  samples*: Tensor[T] ## `[count, cols]`; shorter traces are zero-padded. The caller's: no
                      ## worker writes it again. For a chunk shorter than `chunkTraces` it is
                      ## a view of the first rows of a whole chunk buffer (see the module
                      ## documentation).
  failed*: int               ## Traces that could not be decoded (left zero).
  failedRows*: seq[int]      ## Those traces' rows (0-based in the chunk), ascending.
  firstSample*: int ## The trace sample in column 0: the prefetcher's `firstSample` (0
                    ## unless it decodes a sample window).
  log*: DiagLog ## One error per trace that could not be decoded: its trace index
                ## (`loc.trace`), record, byte offset and the reason.
  rows*: TraceRows ## Which trace each row is, with its keys (when the file has stored
                   ## keys), sample count and channel set, in place in the index: no
                   ## `traceAt` needed. Valid until the prefetcher's `close`, also when
                   ## the file is closed, destroyed or handed to an editor first (the
                   ## keys are then those of that moment).
```

One decoded run of consecutive positions, as `next` and `tryNext` give it.

### `reapPrefetchers`

```nim fragment
proc reapPrefetchers(): int
```

Frees what the prefetchers that `close` (or their destructor) gave up on still held, once their workers have returned from the reads they were stopped in, and returns how many still wait for such a worker. Every `newPrefetcher` and `close` calls it too; call it from any thread. What is freed is dropped on the calling thread: the last pin of a file closed meanwhile unmaps it (waiting up to 2 s for a fault in flight in the map) and closes its descriptor, which on a share may wait for the server.

Raises nothing.

### `DefaultRingBytes`

```nim fragment
DefaultRingBytes = 4194304
```

`newPrefetcher`'s default cap on the ring's slot buffers: decoded chunks stay in the CPU cache until taken (16 MB rings fell to about 60 % of the throughput).

### `DefaultCloseTimeout`

```nim fragment
DefaultCloseTimeout = (seconds: 2'i64, nanosecond: 0)
```

How long a prefetcher's `close` (and its destructor) waits for a worker that is stopped in a read before it gives up on it.

### `newPrefetcher`

```nim fragment
proc newPrefetcher[T: SampleType](f: SeismicFile; traces: Slice[int];
                                  chunkTraces = 256; depth = 4; cols = -1;
                                  firstSample = 0; workers = 1;
                                  quickFirst = false;
                                  maxRingBytes = DefaultRingBytes;
                                  uniform = false;
                                  transform: ChunkTransform[T] = nil;
                                  user: pointer = nil;
                                  closeTimeout = DefaultCloseTimeout): Prefetcher[
    T]
```

Starts decoding `traces` on `workers` threads, `chunkTraces` at a time, at most `depth` chunks ahead; chunks are delivered in order whatever the number of workers. The ring holds at most `maxRingBytes` of chunks (`chunkTraces * cols * sizeof(T)` each), but at least `workers + 1` and at most `depth`: `p.depth` is the depth used. With `quickFirst`, the first chunk of the range and after each `seek` has `chunkTraces div 4` traces (at least 1), so it arrives sooner; later chunks start right after it. Rows hold samples `firstSample ..< firstSample + cols` of each trace, zero past its end (`cols` -1: up to the end of the range's largest trace), as the windowed `readTracesInto`. `f` may be closed meanwhile (the prefetcher keeps the map until its `close`), but its index must not change. Raises `ValueError` for traces outside the file (an empty range must still start in `0 .. f.len`), a closed or tape file, a non-positive chunk size, depth or worker count, a negative `firstSample`, or a window or chunk size beyond the `int` range.

Each chunk's `rows` says which trace each row is, with the trace's keys when `f` has stored keys now: a prefetcher made before `ensureKeys` never gets them (its chunks' `rows.hasKeys` stays false), so close it and make a new one after `ensureKeys`. With `uniform`, a chunk never spans two channel sets or sample intervals (`TraceKeys.intervalUs`): it is cut short at the boundary, so every chunk has one interval; it needs stored keys (`ValueError` otherwise). `transform` runs on the worker after each chunk is decoded (see `ChunkTransform`), with `user` passed through. `closeTimeout` bounds how long `close` and the destructor wait for a worker stopped in a read (a hung network share) before they give up on it (see `close`).

### `newPrefetcher`

```nim fragment
proc newPrefetcher[T: SampleType](f: SeismicFile; traces: sink seq[int];
                                  chunkTraces = 256; depth = 4; cols = -1;
                                  firstSample = 0; workers = 1;
                                  quickFirst = false;
                                  maxRingBytes = DefaultRingBytes;
                                  uniform = false;
                                  transform: ChunkTransform[T] = nil;
                                  user: pointer = nil;
                                  closeTimeout = DefaultCloseTimeout): Prefetcher[
    T]
```

Read-ahead over a list of trace indices (a gather, a component group, a sort order), decoded in list order. Positions (`seek`) index the list; `traceAt` maps them to traces. The list is fixed for the prefetcher's life (for another list, make another prefetcher).

### `depth`

```nim fragment
func depth[T](p: Prefetcher[T]): int
```

The ring's depth: `newPrefetcher`'s `depth`, or less under its `maxRingBytes` cap (0 after `close`).

### `len`

```nim fragment
func len[T](p: Prefetcher[T]): int
```

The number of positions `seek` accepts: the file's trace count, or the selection's length.

### `traceAt`

```nim fragment
proc traceAt[T](p: Prefetcher[T]; pos: int): int
```

The trace index at position `pos` (the position itself in range mode). Raises `ValueError` for a position outside `0 ..< p.len`.

### `recycle`

```nim fragment
proc recycle[T](p: var Prefetcher[T]; t: sink Tensor[T])
```

Gives a chunk's tensor back: a later chunk is decoded into it instead of a fresh allocation. The caller gives the buffer up (pass it with `move`; its raw data must not be used again). Dropped, as if destroyed, unless it has the chunk shape `[chunkTraces, cols]` (or is the last short chunk taken) and nothing else shares its storage (a copy, a view), or when `depth` buffers are already spare.

### `recycle`

```nim fragment
proc recycle[T](p: var Prefetcher[T]; c: sink PrefetchChunk[T])
```

`recycle(p, c.samples)`.

### `atEnd`

```nim fragment
func atEnd[T](p: Prefetcher[T]): bool
```

True when every chunk of the range has been taken (or after `close`).

### `tryNext`

```nim fragment
proc tryNext[T](p: var Prefetcher[T]; c: var PrefetchChunk[T]): bool
```

Takes the next chunk if it is decoded; never blocks. False if it is not ready yet, the range is done (see `atEnd`) or the prefetcher is closed.

### `next`

```nim fragment
proc next[T](p: var Prefetcher[T]; c: var PrefetchChunk[T]): bool
```

Takes the next chunk, waiting until it is decoded. False when the range is done (or the prefetcher is closed).

### `tryNextInto`

```nim fragment
proc tryNextInto[T](p: var Prefetcher[T]; c: var PrefetchChunk[T]): bool
```

`tryNext`, but the caller gives up `c`'s previous `samples`: when the next chunk is taken, that buffer becomes a decode target (as `recycle`). On false, `c` is unchanged.

### `nextInto`

```nim fragment
proc nextInto[T](p: var Prefetcher[T]; c: var PrefetchChunk[T]): bool
```

`next`, but the caller gives up `c`'s previous `samples`: if it has the chunk shape and nothing else shares it, the slot decodes into it next (no allocation); otherwise it is recycled or dropped. A copy or view of it that the caller kept only prevents the reuse (they share its storage), but a raw pointer into it must not outlive the call.

### `chunks`

```nim fragment
iterator chunks[T](p: var Prefetcher[T]): PrefetchChunk[T]
```

Yields the chunks of the current range in order, waiting for each (`next` in a loop). Do not `seek` or `close` inside the loop.

### `seek`

```nim fragment
proc seek[T](p: var Prefetcher[T]; span: Slice[int])
```

Restarts read-ahead over the positions `span` (traces in range mode). Chunks decoded for the old positions are dropped, and a worker inside one gives it up within 8 traces (before the `transform`), so the first chunk of the new span arrives as fast as after an idle seek. A no-op after `close`. Raises `ValueError` for positions out of range (an empty span must still start in `0 .. len`).

### `close`

```nim fragment
proc close[T](p: var Prefetcher[T]; timeout: Duration): bool
```

Stops the workers (one inside a chunk gives it up within 8 traces) and frees the ring; true. A worker that has not returned within `timeout` (stopped in a read: a network share that does not answer) is given up on: `close` returns false, and the shared state, the slot buffers and the pin on the file's map or read cache stay alive until that worker has returned and `reapPrefetchers` (or any later `newPrefetcher` or `close`) frees them. The prefetcher is closed either way, and the caller may close the file and open it again. A worker inside the `transform` is waited for, however long: it is the caller's code, and may use `user`. A worker given up on never runs the `transform` again. The chunks taken stay valid. Idempotent (true after the first).

The result is `discardable`: `p.close()` is a statement. The compiler does not discard it where the call is the value of a block, such as the last statement of a `{.cast(...).}:` block that ends a proc; write `discard p.close()` there. `close`, `newPrefetcher` and `reapPrefetchers` are GC-safe: a `{.gcsafe.}` proc or a thread calls them without a cast.

### `close`

```nim fragment
proc close[T](p: var Prefetcher[T]): bool
```

`close` with the prefetcher's `closeTimeout` (`newPrefetcher`; 2 s by default). Its result is `discardable` (as the last statement of a block whose value is used, write `discard p.close()`).

## parseSEG/model/sections

Identifies what lies between two tape marks from the section's first blocks.

### `SectionKind`

```nim fragment
SectionKind = enum
  sckUnknown,               ## The opening bytes did not identify the content.
  sckEmpty,                 ## The section had no data blocks.
  sckLabel,                 ## A storage unit label, with no record recognized behind it.
  sckSegd,                  ## The first record is SEG-D.
  sckSegy,                  ## The first record is a SEG-Y file header.
  sckToc                     ## The first record is a SEG-D Table of Contents.
```

Content identified at the start of a tape section.

### `SectionContent`

```nim fragment
SectionContent = object
  kind*: SectionKind         ## The first record, also behind a label.
  labelKind*: SeismicKind    ## The label's format, or skUnknown without a label.
  serialNumber*: string      ## The label's serial number.
  revision*: string          ## The label's revision text, such as SD3.1 or SY2.1.
  structure*: string         ## The label's structure text, such as RECORD or FIXREC.
  maxShotsPerFieldRecord*: string ## The SEG-D label's stated maximum, as written.
  firstShot*: Option[int64]  ## First SEG-D record's file number, if available.
```

The label and the first record that a tape section's opening blocks state.

### `sectionContent`

```nim fragment
func sectionContent(blocks: openArray[seq[byte]]): SectionContent
```

Identifies a section's storage unit label and first record from its opening blocks. Pass no blocks for an empty section, and otherwise the first two: the record behind a label is in the label's own block (from byte 129) or, when the label says FIXREC or only NULs and blanks follow it, in the next one. Later records are never reported.

A SEG-Y file whose textual header is not card text (blank, zero-filled, free text) is known by its binary header alone, which on tape is the block behind the text: with one block it stays `sckUnknown`, and behind a label in a block of its own it takes three.

Raises nothing.

### `startsSegyFile`

```nim fragment
func startsSegyFile(data: openArray[byte]): bool
```

Tests for a SEG-Y textual file header at a tape block boundary. All 40 card images must start with C in the same encoding, ASCII or EBCDIC, and hold mostly printable text; NULs that fill a card up count as padding.

Raises nothing.

## parseSEG/model/sorting

Sorting traces by header fields: `sortTraces` returns a permutation, a list of trace indices, and never moves data. Decode a sorted view with the list forms of `readTracesInto` / `newPrefetcher`.

```
var f = openSeismic("line.sgy")
let order = f.sortTraces(["trace.ensembleNumber", "trace.offset"]) # CMP gathers by offset
let first = f.readTraces(order[0 ..< 100])
f.close()
```

Each key is read once as a float64 column (`traceFieldColumn`), mapped to an order-preserving 64-bit integer, and the trace positions are sorted by a stable LSD radix sort, last key first. Nothing is compared through the field names, so 10 million traces sort in well under a second per key (plus the column read); memory is about 32 bytes per trace.

### `sortOrder`

```nim fragment
proc sortOrder(columns: openArray[seq[float64]]): seq[int]
```

The positions `0 ..< n` of `n` rows sorted by the columns (one value per row, the first column first), with the rules of `sortTraces`: ascending, stable, NaN last, -0 equal to 0. For keys that are no header field, such as `TraceKeys` (`traceKeys(f, traces)`) or survey values. No columns give an empty result. Raises `ValueError` when the columns differ in length.

Raises: ValueError.

### `sortTraces`

```nim fragment
proc sortTraces(f: SeismicFile; by: openArray[string]; traces: openArray[int]): seq[
    int]
```

The traces of `traces` sorted by the numeric header fields `by` (names as in `traceFieldColumn`, e.g. "trace.ensembleNumber", "ext1.receiverLine"), the first key first: ascending, stable (equal keys keep their order in `traces`), NaN (a trace without the field's block, a SEG-2 keyword that is missing or not a number) after every number, and -0 equal to 0. The result is a list of trace indices: a permutation of `traces` that moves no data (decode it with `readTracesInto(f, order, ...)`). No keys give `traces` unchanged. Raises `ValueError` as `traceFieldColumn` does: an unknown, text or raw field, a trace out of range or a closed file.

Raises: ValueError, IOError, SegTruncatedError.

### `sortTraces`

```nim fragment
proc sortTraces(f: SeismicFile; by: openArray[string]; traces: Slice[int]): seq[
    int]
```

`sortTraces` over a range of traces (an empty range must start in `0 .. f.len`).

Raises: ValueError, IOError, SegTruncatedError.

### `sortTraces`

```nim fragment
proc sortTraces(f: SeismicFile; by: openArray[string]): seq[int]
```

Every trace of the file sorted by `by`; see the list form.

Raises: ValueError, IOError, SegTruncatedError.

## parseSEG/model/statics

SEG-Y datum, depth, uphole, statics and weathering fields per trace read on demand: a column set apart from `TraceKeys`, so the stored keys stay small. Values are scaled as the standard says (elevations and depths by bytes 69-70, times by the time scalar of bytes 215-216 from Rev 1 on) and Trace Header Extension 1's copies override the standard fields when non-zero. NaN where unknown, and for SEG-D and SEG-2. The two datum elevations are unknown when both standard fields (bytes 53-60) are 0, which is how a header that was never given a datum looks (a zero pair is "not set", as for coordinates), unless Extension 1 gives them: a datum at elevation 0 beside a known one, or in Extension 1, is still read as 0. The headers are read from the map: a file that another program cut short while it was open raises `SegTruncatedError` once a read has found the cut (`cutShort`).

```
var f = openSeismic("line.sgy")
let st = f.traceStatics(0 ..< f.len)
echo st[0].srcStatic, " ms, datum ", st[0].srcDatum
```

### `TraceStatics`

```nim fragment
TraceStatics = object
  srcDepth*: float64         ## Source depth below the surface (bytes 49-52; Ext1 57-64).
  rcvDepth*: float64         ## Receiver depth below its surface (Ext1 41-48 only).
  rcvDatum*: float64 ## Seismic datum elevation at the receiver (53-56; Ext1 65-72); NaN with
                     ## `srcDatum` when both standard fields are 0 (unset).
  srcDatum*: float64         ## Seismic datum elevation at the source (57-60; Ext1 73-80).
  weatheringVelocity*, subweatheringVelocity*: float64 ## Bytes 91-92, 93-94 (ft/s or m/s).
  srcUphole*, rcvUphole*: float64 ## Uphole times at source and group, ms (95-96, 97-98).
  srcStatic*, rcvStatic*: float64 ## Source and group statics, ms (99-100, 101-102).
  totalStatic*: float64      ## Total static applied, ms (103-104; 0 = none).
```

The elevation and statics fields of one SEG-Y trace, scaled; depths and elevations in the file's length unit. NaN where unknown, and every value for SEG-D, SEG-2 and headers that lie outside the file.

### `initTraceStatics`

```nim fragment
func initTraceStatics(): TraceStatics
```

All values unknown.

Raises nothing.

### `traceStaticsInto`

```nim fragment
proc traceStaticsInto(f: SeismicFile; traces: openArray[int];
                      dst: var openArray[TraceStatics])
```

The statics of each trace of `traces` into `dst` (`dst.len == traces.len`). Raises `ValueError` for a trace out of range, a closed file or a `dst` of the wrong length. A trace whose headers lie outside the file gets unknown values.

Raises: ValueError, SegTruncatedError, IOError.

### `traceStaticsInto`

```nim fragment
proc traceStaticsInto(f: SeismicFile; traces: Slice[int];
                      dst: var openArray[TraceStatics])
```

`traceStaticsInto` for a range of traces (an empty range must start in `0 .. len`).

Raises: ValueError, SegTruncatedError, IOError.

### `traceStatics`

```nim fragment
proc traceStatics(f: SeismicFile; traces: Slice[int]): seq[TraceStatics]
```

The statics of a range of traces (see `traceStaticsInto`).

Raises: ValueError, SegTruncatedError, IOError.

### `traceStatics`

```nim fragment
proc traceStatics(f: SeismicFile; traces: openArray[int]): seq[TraceStatics]
```

The statics of a list of traces (see `traceStaticsInto`).

Raises: ValueError, SegTruncatedError, IOError.

## parseSEG/model/summary

Format-independent file summary: the metadata a viewer or a processing job needs, with no branch on the standard or the revision.

```
let f = openSeismic("line.sgd")
let s = f.summary
echo s.standard, " rev ", s.revision, ", ", s.traceCount, " traces @ ",
  s.sampleIntervalUs, " µs"
for cs in f.channelSets: echo cs.channelSet, ": ", cs.sampleIntervalUs
```

Where the values come from:

| value | SEG-Y | SEG-D |
| --- | --- | --- |
| revision | binary 3501-3502 (as applied) | GH#2 bytes 11-12 (first record) |
| format code | binary 3225-3226 | GH#1 bytes 3-4 |
| field records | trace bytes 9-12, first/last | file number, first/last record |
| sample interval | each trace's effective one | each trace's channel set |
| record length | samples × interval | GH#1 / GH#2 record length |
| coordinate units | trace 89-90, binary 3255-3256 | CRS text (Rev 3), else unknown |
| CRS text | P1/11 or Location Data stanza | 0x55 blocks of the general header |
SEG-2: the File Descriptor Block revision and byte order, the format code when every trace shares one, SHOT_SEQUENCE_NUMBER of the first and last trace, SAMPLE_INTERVAL, and UNITS (meters or feet; no CRS text).

SEG-Y and SEG-D are read from the index and from at most two trace headers, so a summary costs no walk over the file; SEG-2 re-reads each Trace Descriptor Block for its sample interval.

### `CoordinateUnits`

```nim fragment
CoordinateUnits = enum
  cuUnknown = "unknown", cuMeters = "meters", cuFeet = "feet", cuLength = "length", ## SEG-Y trace code 1 (length) with no measurement system.
  cuArcSeconds = "arcSeconds", ## SEG-Y trace code 2 (deprecated in Rev 2).
  cuDegrees = "degrees",    ## Decimal degrees.
  cuDms = "dms"              ## SEG-Y trace code 4: degrees, minutes, seconds.
```

Units of a file's coordinates.

### `StandardRevision`

```nim fragment
StandardRevision = object
  major*, minor*: int        ## 2.1 is major 2, minor 1.
```

A revision of the standard, e.g. 2.1.

### `FileSummary`

```nim fragment
FileSummary = object
  standard*: SeismicKind     ## `skUnknown` for an unrecognized file.
  revision*: StandardRevision ## SEG-Y: the revision whose rules were applied. SEG-D: the first
                              ## record's (0.0 for Rev 0); see `mixedRevisions`.
  mixedRevisions*: bool      ## SEG-D records of more than one revision.
  byteOrder*: ByteOrder      ## Of binary fields and samples (SEG-D: always big).
  formatCode*: int ## The sample format code (SEG-Y 1-16, SEG-D 8058, ...); -1 when SEG-D
                   ## records differ or there are none.
  decodable*: bool           ## Every trace's sample format can be decoded.
  traceCount*, recordCount*: int ## Traces and records in the index.
  firstFieldRecord*, lastFieldRecord*: int64 ## SEG-Y: field record numbers of the first and last trace; SEG-D: file
                                             ## numbers of the first and last record; -1 when there are none.
  sampleIntervalUs*: float64 ## The interval every trace shares (µs; SEG-Y non-time data: Hz or
                             ## m/ft); NaN when unknown or when traces differ (SEG-D: see `channelSets`).
  samplesPerTrace*: int      ## Samples every trace has; -1 when they differ.
  recordLengthMs*: float64 ## SEG-Y: samples × interval when both are uniform (a length is N × dt: 4000
                           ## samples at 1 ms are 4000 ms, the last sample at 3999 ms). SEG-D: the
                           ## general header's record length when every record has the same (NaN
                           ## for 0, "indeterminate", and for a field that is not valid BCD).
  coordinateUnits*: CoordinateUnits ## `cuUnknown` when the headers do not say.
  crsFormat*: CrsTextFormat  ## Format of `crsText`; `ctNone` when there is none.
```

A file's common metadata, the same for every standard and revision. Unknown or non-uniform numbers are NaN (floats) or -1 (integers).

### `ChannelSetSummary`

```nim fragment
ChannelSetSummary = object
  record*: int               ## 0-based record index.
  scanType*: int             ## 0-based scan type index.
  channelSet*: int           ## 0-based index within the scan type.
  number*: int               ## The channel set number in the headers.
  channelType*: int          ## Rev 1/2 nibble (1 = seismic) or Rev 3 byte (0x10 = seismic).
  traceCount*: int           ## Traces of this set in the index.
  samplesPerTrace*: int      ## Samples of its longest trace; 0 when it has none.
  sampleIntervalUs*: float64 ## The set's sample interval in µs.
  startTimeMs*, endTimeMs*: float64 ## The set's start and end times in the record, in ms.
```

One SEG-D channel set of one record.

### `$`

```nim fragment
func `$`(r: StandardRevision): string
```

`major.minor`, e.g. `2.1`.

Raises nothing.

### `crsText`

```nim fragment
proc crsText(f: SeismicFile): string
```

The coordinate reference system text, as stored: SEG-Y, the first P1/11 or Location Data stanza of the extended textual header (its data); SEG-D Rev 3, the 0x55 blocks of the first record that has them (from `((SEG:` or `((OGP:`). Empty when the file has none; `summary` says which format it is in.

Raises nothing.

### `crs`

```nim fragment
proc crs(f: SeismicFile): CoordinateReference
```

The coordinate reference system `crsText` gives, as values: the CRS, its datum and ellipsoid, the map projection and the vertical datum (`parseCrsText`). Unknown (`known` false) when the file has no CRS text or it gives none of these; nothing is looked up. Works on a closed file. A SEG-Y Rev 0/1 Location Data stanza is read by its 80-column cards too (a line ends at every 80th column), as Rev 1 writes them without line ends. Of a SEG-Y file with several CRS stanzas only the first is read (within it a projected system comes before a compound or geographic one); `allCrs` gives the others.

Raises: ValueError, KeyError.

### `allCrs`

```nim fragment
proc allCrs(f: SeismicFile): CrsList
```

Every coordinate reference system the file states, in the order stated, and which of them `crs` takes (`parseAllCrs`). At most `MaxCrsSystems`: a full list may lack some (`truncated`). SEG-Y, those of every P1/11 and Location Data stanza of the extended textual header; SEG-D, those of the text `crsText` gives. The list is empty for a file that states none. Works on a closed file.

Raises: ValueError, KeyError.

### `summary`

```nim fragment
proc summary(f: SeismicFile): FileSummary
```

The file's common metadata: standard, revision, byte order, sample format, trace and record counts, first and last field record, sample interval, samples per trace, record length, coordinate units and the CRS text's format. Reads the index and at most two trace headers. An unrecognized file gives `standard == skUnknown` and zero counts. Raises `ValueError` for a closed SEG-Y or SEG-2 file with traces (their trace headers are read from the file).

Raises: ValueError, SegTruncatedError, IOError.

### `channelSets`

```nim fragment
proc channelSets(f: SeismicFile): seq[ChannelSetSummary]
```

Every channel set of every SEG-D record, in record, scan type and channel set order, with its sample interval, timing and the traces the index holds for it. Empty for SEG-Y.

Raises nothing.

## parseSEG/model/traceindex

Trace index: a header-only walk over a SEG-Y, SEG-D or SEG-2 file that records where every trace lives, so a viewer or a processing job can read any trace range without loading the file.

```
var f = openSeismic("line.sgd")       # memory-mapped, index built
echo f.len, " traces"
let gather = f.readTraces(1000..1999)  # Tensor[float32], [1000, maxSamples]
f.close()
```

`buildIndex` (`indexwalk`, re-exported here) walks any `RecordSource` (disk, tape image, tape device) with the readers' `headersOnly` mode. Each trace costs one 24-byte `TraceEntry`, so 10 million traces take 240 MB, and 184 bytes of `TraceKeys` with `keys`. The index cache format (`saveIndex`) is in `private/indexcache`.

SEG-2 uses file offsets to find each trace. Indexing it requires random access through a `MemFileSource`, which `openSeismic` opens mapped or unmapped and `openSeismicBytes` opens over the supplied bytes. `offset` is the Trace Descriptor Block, `headerBytes` its size, and `record` indexes one codec per sample format met.

For mapped files, `openSeismic` keeps the mapping, so range reads decode straight from the mapped bytes into the tensor's buffer (`decodeEntry`), with no intermediate copy. The OS pages the file in on demand, and all offsets are 64-bit, so files larger than RAM work.

A SEG-D file with multiplexed records (Rev 0/1 formats 0015 ... 0058) has no contiguous bytes per trace, so `openSeismic` demultiplexes it once into a temporary demultiplexed copy (`segd/demux`) and maps and indexes that instead (`demuxPath`); the copy is deleted on `close`.

### `SeismicFile`

```nim fragment
SeismicFile = object
```

An open file with its trace index: a disk file (mapped or unmapped) or bytes in memory (`openSeismicBytes`). See the thread rules in `docs/guide/getting-started.md#thread-rules` for supported concurrent reads and their lifetime requirements. A file that goes out of scope releases its mapping unless a prefetcher still pins it.

### `index`

```nim fragment
func index(f: SeismicFile): lent TraceIndex
```

The file's trace index, read-only: the entries, keys, the standard's
own headers (`f.index.segy`, `f.index.segdRecords`, `f.index.seg2`)
and the log. Change it through the procs that take the file
(`applySurvey`, `applyGeometry`, `ensureKeys`, the header editor), which
keep the keys, the revision and the layout plan in step.

Raises nothing.

### `access`

```nim fragment
proc access(f: SeismicFile): FileAccess
```

How the file's bytes are reached: `faMapped` or `faUnmapped` (`OpenOptions.access`, with `faAuto` resolved when it was opened); `faMapped` also for a file opened from bytes (`openSeismicBytes`: its bytes are reached in place; `inMemory` tells them apart). `faAuto` for a closed file.

Raises nothing.

### `cutShort`

```nim fragment
proc cutShort(f: SeismicFile): bool
```

The file was cut short by another program since it was opened: an earlier read or size check found it so, through any map of this open (an editor's from `openEditor(f)`, a prefetcher's old one), or this call does (it asks the OS for the file's size, about 0.5 µs). Stays true after that even if the file grows back. From then on, the traces past the cut are zero rows with `dcTruncated` in `readTraces` with a log and in `readTracesInto`; a strict `readTraces` and calls that read headers, keys or raw bytes from the file raise `SegTruncatedError`: close it and open it again. False for a closed file, on Windows for a cut (a mapped file cannot be cut; a failed read there is `readFailed`), and when a read failed with the size unchanged (`readFailed`): that is an I/O error, not a cut. A read past a cut does not end the program with `SIGBUS`, except in a build with `-d:parseSegNoMapGuard`, where a read past a cut that nothing has found yet does. The editor then refuses edits.

Raises nothing.

### `readFailed`

```nim fragment
proc readFailed(f: SeismicFile): bool
```

A read of the file failed (an I/O error: a network share or disk that failed) and its size was unchanged. Mapped, on Windows: the whole file reads as gone (readable 0; every read fails) until it is opened again. Mapped, on POSIX: reads fail from the faulting page on until then. Either way, rows with `dcIo` and `SegTruncatedError` from header calls. Unmapped: that read failed and later reads try again. It stays true for this open, through any map of it, as `cutShort` does, and either flag stops the editor: open the file again to edit it. No system call.

Raises nothing.

### `readUnderOtherDeadCodes`

```nim fragment
func readUnderOtherDeadCodes(f: SeismicFile; vendors: VendorRegistry): bool
```

Whether some SEG-D record of `f` was read under other dead-trace codes (`(deadTraceEdit)`) than `vendors` gives it. Then the file's keys do not follow `vendors`: open it again with them. Every record is compared, since maps can differ by record. Layouts and other clauses of the maps are not compared. False for SEG-Y and SEG-2. Answers for a closed file too.

Raises nothing.

### `openSeismic`

```nim fragment
proc openSeismic(path: string; keys = false; progress: Progress = nil;
                 opts = OpenOptions()): SeismicFile
```

Opens the disk file `path` read-only (mapped or unmapped, `opts.access`), detects SEG-Y, SEG-D or SEG-2 (`opts.kind` names the standard instead), and builds the trace index (24 bytes a trace, plus `TraceKeys`, 184, when `keys`). Format problems are in `index.log`; an undetectable file gives a fatal diagnostic and an empty index. Raises `IOError`/`OSError` if the file cannot be opened or mapped, and `IOError` for a failed unmapped read or a file cut short or unreadable while it was opened. To change headers in place, use `openEditor` (`model/edit`), which refuses a multiplexed SEG-D file.

`progress` is called about every MiB of the index walk with the bytes walked and the file's size, and once at the end (a multiplexed file: of the demultiplexed copy's walk). When it returns false the walk stops and `SegCancelledError` is raised; the file is unmapped.

`opts` holds the rarely changed settings (`OpenOptions`):

`verify` (`vfSampled` by default): a fixed-length SEG-Y file (Rev 1 or later, binary bytes 3503-3504 = 1) is indexed from its size, without walking the trace headers: 10 M traces in milliseconds, and only the pages of the sampled headers are read. Up to 64 headers, the first, the last and the rest spread between, must have the binary header's sample count and interval; the log then has an info diagnostic (`dcIndexSampled`) with the number checked. The entries are the walk's, but the per-trace warnings of headers not sampled (a fixed-length mismatch) are not made. With `keys`, the keys are then read from every trace header in one pass over the map: the same keys as the walk makes (the same header bytes), again without the walk's per-trace warnings, and `progress` reports that pass. When any sampled header disagrees, and for Rev 2 additional headers or trailer records, a trace count or file size that does not fit, and every other file, the headers are walked. `vfFull` always walks them.

`cache` names an index cache that `saveIndex` wrote: when it was saved for this file as it is now (path, size, modification time, its first and last 64 KiB, the same `twosComplement8015`, keys when asked for) by this version of parseSEG, and is intact, the index is read from it instead of walking the file (`fromCache`). A mapped read that failed while the cache was read is not intact. Otherwise the file is indexed as without `cache`, with an info diagnostic (`dcIndexCache`) saying why; the cache is never written here. A cache saved from a sampled open is not used with `verify = vfFull`.

A SEG-D file with multiplexed records is demultiplexed once into a temporary copy in `demuxDir` (default: the OS temp directory), which is mapped and indexed instead (`demuxPath`, a warning in `log`) and deleted on `close`; the file itself is never changed.

`twosComplement8015` also reads SEG-2 format-3 mantissas as two's complement.

`vendors`: the trace edit codes of the most specific map with a `(deadTraceEdit)` that applies to a SEG-D record mean dead there, besides 1 and 2 (`TraceKeys.status`; `deadByVendorMap` tells which of the two it is), and the `(layout)` entries of the most specific map that applies to a SEG-Y file go over its layout (`vendorLayout`).

Raises: CatchableError, OSError, IOError, SegCancelledError, SegTruncatedError, ValueError, SegFormatError.

### `openSeismicBytes`

```nim fragment
proc openSeismicBytes(bytes: sink seq[byte]; name: string; keys = false;
                      progress: Progress = nil; opts = OpenOptions()): SeismicFile
```

Opens a SEG-Y, SEG-D or SEG-2 file that lives in memory: `bytes`, the whole file, which the result takes over: moved in, with no copy, when this call is the argument's last use or it is passed with `move` (the caller's `seq` is then empty); a `seq` used again later is copied, as Nim does for any `sink` parameter. Everything after the open is as for `openSeismic`, from `bytes`: detection, the index, headers, keys, sample reads, gathers and summaries. The same thread rules apply (see `SeismicFile`). `name` is a display name or virtual path for messages, diagnostics and `path`. It is never looked up on disk. Give files that are written side by side different names, for the messages' sake.

`opts` is as for `openSeismic`, except that `access` has no effect (the file is reached in place, `faMapped`) and `cache` is not used: the index is always walked, with an info diagnostic (`dcIndexCache`) saying so, and nothing is read from disk. What needs a disk file is refused in plain words, with `ValueError`: `saveIndex`, `openEditor(f)` (edits go to a disk file) and a multiplexed SEG-D file, which `openSeismic` demultiplexes through a temporary file (convert it to a demultiplexed file first). Bytes that are no seismic file, or a truncated one, give the library's usual diagnostics and errors, never a crash. Empty `bytes` give an unrecognized file with a fatal diagnostic.

The bytes live until `close` (a running prefetcher keeps them until its own `close`); no other copy of them is made. A borrowed view of the caller's memory is not offered: a prefetcher outlives `close`, so the caller could not know when the memory may go.

Raises:  OSError, SegCancelledError, IOError, SegTruncatedError, ValueError, CatchableError, SegFormatError.

### `inMemory`

```nim fragment
func inMemory(f: SeismicFile): bool
```

The file was opened from bytes (`openSeismicBytes`), not from a disk file: `path` is only a display name. `cutShort` and `readFailed` are false for it.

Raises nothing.

### `close`

```nim fragment
proc close(f: var SeismicFile)
```

Unmaps the file and deletes a demultiplexed copy (`demuxPath`). The index stays usable; range reads do not. A prefetcher still running on the file keeps the map until its own `close`. Idempotent.

Raises nothing.

### `path`

```nim fragment
func path(f: SeismicFile): lent string
```

The file's path, as opened.

Raises nothing.

### `fromCache`

```nim fragment
func fromCache(f: SeismicFile): bool
```

The index was read from the index cache given to `openSeismic`.

Raises nothing.

### `demuxPath`

```nim fragment
func demuxPath(f: SeismicFile): lent string
```

The temporary demultiplexed copy that is mapped and indexed instead of a
multiplexed SEG-D file ("" for any other file); deleted on `close`.
Index offsets and `copyBytes` refer to it.

Raises nothing.

### `len`

```nim fragment
func len(f: SeismicFile): int
```

The number of traces.

Raises nothing.

### `kind`

```nim fragment
func kind(f: SeismicFile): SeismicKind
```

SEG-Y, SEG-D or SEG-2; `skUnknown` when the file was not recognized.

Raises nothing.

### `log`

```nim fragment
func log(f: SeismicFile): lent DiagLog
```

Every problem found while indexing.

Raises nothing.

### `recordCount`

```nim fragment
func recordCount(f: SeismicFile): int
```

SEG-D records; 1 for SEG-Y and SEG-2; 0 for an unrecognized file.

Raises nothing.

### `maxSamples`

```nim fragment
func maxSamples(f: SeismicFile): int
```

Samples in the longest trace.

Raises nothing.

### `traceEntry`

```nim fragment
func traceEntry(f: SeismicFile; trace: int): TraceEntry
```

Where trace `trace` lives: header offset, header bytes, samples, record, channel set, scan type and channel type. Raises `ValueError` for a trace out of range.

Raises: ValueError.

### `hasKeys`

```nim fragment
func hasKeys(f: SeismicFile): bool
```

The index holds per-trace geometry (`openSeismic(keys = true)`).

Raises nothing.

### `traceKeys`

```nim fragment
func traceKeys(f: SeismicFile; trace: int): TraceKeys
```

A trace's geometry (NaN or 0 where unknown). Raises `ValueError` for a trace out of range or a file opened without `keys`.

Raises: ValueError.

### `seg2Trace`

```nim fragment
proc seg2Trace(f: SeismicFile; trace: int): Seg2Trace
```

The SEG-2 Trace Descriptor Block of trace `trace` (fixed part and keyword strings), re-read from the map. Raises `ValueError` for a file that is not SEG-2 or is closed, or a trace out of range, and `SegTruncatedError` for a file found cut short (`cutShort`).

Raises: ValueError, IOError, SegTruncatedError.

### `textHeader`

```nim fragment
func textHeader(f: SeismicFile): string
```

SEG-Y: the 3200-byte textual file header decoded (EBCDIC or ASCII, as detected) to 40 lines of 80 Latin-1 characters joined by 'n', with no trailing newline. Works on a closed file. Raises `ValueError` for a file that is not SEG-Y.

Raises: ValueError.

### `extendedTextHeaders`

```nim fragment
proc extendedTextHeaders(f: SeismicFile): seq[string]
```

SEG-Y Rev 1+: each extended textual header record after the binary header, decoded in its own detected character set, as 40 lines of 80 characters joined by 'n' (the stanzas parsed from them are in `f.index.segy.extended`). Empty when there are none. Records of binary stanzas come out as their bytes in Latin-1. Raises `ValueError` for a file that is not SEG-Y, or a closed one when the records were too large to keep in memory (and `SegTruncatedError` when such a file was found cut short, `cutShort`).

Raises: ValueError, IOError, SegTruncatedError.

### `isOpen`

```nim fragment
func isOpen(f: SeismicFile): bool
```

The file is open (not yet closed), so range reads work.

Raises nothing.

### `copyBytes`

```nim fragment
proc copyBytes(f: SeismicFile; offset: int64; n: Natural): seq[byte]
```

A copy of `n` raw bytes at `offset` in the file (e.g. a header for a hex view). Raises `ValueError` if the file is closed or the range lies outside it, and `SegTruncatedError` for a file found cut short (`cutShort`). Changing the copy never changes the file.

Raises: ValueError, IOError, SegTruncatedError.

### `componentSource`

```nim fragment
proc componentSource(f: SeismicFile; trace: int): ComponentSource
```

The header field that supplies `TraceKeys.component` for trace `trace`. Reads the trace's headers even when `joinStations` filled its component from a survey. Returns `csNone` when the headers gave no known component. Works without stored keys. Raises `ValueError` for a trace out of range, a closed file or headers outside the file, and `SegTruncatedError` for a file cut short while open (`cutShort`).

Raises: ValueError, IOError, SegTruncatedError.

### `traceKeysInto`

```nim fragment
proc traceKeysInto(f: SeismicFile; traces: openArray[int];
                   dst: var openArray[TraceKeys])
```

The keys of each trace of `traces` into `dst` (`dst.len == traces.len`). A file opened with `keys = true` copies its stored keys (with any `applyGeometry` or `applySurvey` changes); otherwise the keys are made on demand from the held file's headers, as `openSeismic(keys = true)` makes them. Use `headerKeysInto` to decode the headers regardless of stored keys. On demand costs about what the index walk spends per trace, but only for the traces asked for. Raises `ValueError` for a trace out of range, a closed file or a `dst` of the wrong length, and on demand `SegTruncatedError` for a file found cut short (`cutShort`).

Raises: ValueError, IOError, SegTruncatedError.

### `traceKeysInto`

```nim fragment
proc traceKeysInto(f: SeismicFile; traces: Slice[int];
                   dst: var openArray[TraceKeys])
```

`traceKeysInto` for a range of traces (an empty range must start in `0 .. f.len`).

Raises: ValueError, IOError, SegTruncatedError.

### `headerKeysInto`

```nim fragment
proc headerKeysInto(f: SeismicFile; traces: openArray[int];
                    dst: var openArray[TraceKeys])
```

Decodes each selected trace's keys from the held file's headers into `dst` (`dst.len == traces.len`), regardless of stored keys. Reads the map, unmapped handle, demultiplexed copy or held bytes without opening the path. Raises `ValueError` for a trace out of range, a closed file with a nonempty selection or a buffer of the wrong length. Raises `SegTruncatedError` for a file found cut short (`cutShort`).

Raises: ValueError, IOError, SegTruncatedError.

### `headerKeysInto`

```nim fragment
proc headerKeysInto(f: SeismicFile; traces: Slice[int];
                    dst: var openArray[TraceKeys])
```

Decodes a range of trace headers from the held file without opening the path, as the list overload does. An empty range must start in `0 .. f.len`. Raises `SegTruncatedError` for a file found cut short.

Raises: ValueError, IOError, SegTruncatedError.

### `ensureKeys`

```nim fragment
proc ensureKeys(f: var SeismicFile; progress: Progress = nil)
```

Builds the stored keys of a file opened without them, exactly as `openSeismic(keys = true)` would (from the mapped headers, also for an index loaded from a cache), and bumps `keysRevision`; does nothing when the file has them. A viewer can open a large file fast and build keys when geometry is first needed. `progress` reports the trace header bytes read; when it cancels, `SegCancelledError` is raised and the file stays without keys. Raises `ValueError` for a closed file or headers that lie outside it, and `SegTruncatedError` (the file stays without keys) for a file found cut short (`cutShort`).

Whatever was made from the file before this call still has no keys: a `TraceRows` view (`rowsOf`; its `hasKeys` stays false and `traceKeys` raises) and a `Prefetcher` (its chunks' `rows` likewise). They hold pointers taken when they were made, so make them again: `rowsOf` once more, and `close` the prefetcher and call `newPrefetcher`. A prefetcher of this thread may keep running during the call; no other thread may use the file meanwhile.

Raises: ValueError, SegTruncatedError, IOError, SegCancelledError.

### `keysRevision`

```nim fragment
func keysRevision(f: SeismicFile): int
```

0 as opened; goes up whenever the stored keys change (`ensureKeys`, `applyGeometry`, `applySurvey`, `HeaderEditor` writes). Tag data derived from keys (moveout overlays, binning) with it and rebuild it when the revision changes. Views and prefetchers made while the file had stored keys read them in place and so see every later change; those made before `ensureKeys` have no keys and must be made again (see `ensureKeys`).

Raises nothing.

### `startTimeMsInto`

```nim fragment
proc startTimeMsInto(f: SeismicFile; traces: openArray[int];
                     dst: var openArray[float64])
```

The time of sample 0 (`TraceKeys.t0Ms`, ms) of each trace of `traces` into `dst` (`dst.len == traces.len`); for a file opened without keys, read from the headers as `traceKeysInto` does. Raises like `traceKeysInto`.

Raises: ValueError, IOError, SegTruncatedError.

### `startTimeMsInto`

```nim fragment
proc startTimeMsInto(f: SeismicFile; traces: Slice[int];
                     dst: var openArray[float64])
```

`startTimeMsInto` for a range of traces (an empty range must start in `0 .. len`).

Raises: ValueError, IOError, SegTruncatedError.

### `startTimeMs`

```nim fragment
proc startTimeMs(f: SeismicFile; trace: int): float64
```

The time of sample 0 of trace `trace` in ms (`TraceKeys.t0Ms`), also for a file opened without keys. Raises `ValueError` for a trace out of range or a closed file.

Raises: ValueError, IOError, SegTruncatedError.

### `recordTimeZeroUs`

```nim fragment
proc recordTimeZeroUs(f: SeismicFile; trace: int): Option[int64]
```

Deprecated. Read SEG-D Rev 3 record zero from GH#3. When a delay is known, `firstSampleUs` minus `t0Ms` gives the trace's reference instant.

The UTC microsecond instant of the time zero of trace `trace`'s record.

SEG-D Rev 3: General Header #3 `timeZero`, converted with `gpsUsToUtcUs`, when that field is non-zero (one-microsecond resolution); `none` when it is zero. SEG-D Rev 0-2: the General Header #1 clock, which holds a whole second, as microseconds since the Unix epoch; `none` when that clock is unset. SEG-Y: the header clock the keys already use, the same instant `firstSampleUs` minus the delay recording time gives (whole seconds in Rev 0 and Rev 1; microseconds, from nanoseconds rounded to the nearest microsecond, in Rev 2); `none` when the file gives no time. Any other format: `none`.

Does not need `keys = true`. Raises `ValueError` for a trace out of range, and, when SEG-Y keys are read from the map, for a closed file; `SegTruncatedError` if that read finds the file cut short.

Raises: ValueError, IOError, SegTruncatedError.

### `traceOrientation`

```nim fragment
proc traceOrientation(f: SeismicFile; trace: int): Option[SegdOrientation]
```

The SEG-D Rev 3 Orientation header (0x60) of trace `trace`; none when the trace has no such block, including SEG-Y, SEG-2 and SEG-D before Rev 3. Taken from the trace header extensions, wherever in them another writer placed it: a scan of those 32-byte blocks, cheap enough to call for every trace of a record. The first block wins. A second block is not reported: indexing does not walk a trace's header extensions, and a query does not write the log. A 0x60 in the general header is not used here: the spec does not say that block applies to traces without their own ("A block (e.g. Position 50-52, Additional Source Info 20, Aux Channel Ref 21) applies to the preceding Source Description block"), so it is `recordOrientation`. Raises `ValueError` for a trace out of range, a closed file, or headers that lie outside the file, and `SegTruncatedError` for a file cut short while open (`cutShort`).

Raises: ValueError, SegTruncatedError, IOError.

### `traceTimeDrift`

```nim fragment
proc traceTimeDrift(f: SeismicFile; trace: int): Option[SegdTimeDrift]
```

The first SEG-D Rev 3 Time Drift header (0x44) in the trace header extensions of trace `trace`, with the values as stored in the file. Returns none if the trace has no such block, including SEG-Y, SEG-2 and SEG-D before Rev 3. Scans only this trace's extensions and needs no stored keys. Raises `ValueError` for a trace out of range, a closed file, or headers that lie outside the file, and `SegTruncatedError` for a file cut short while open (`cutShort`).

Raises: ValueError, SegTruncatedError, IOError.

### `deadByVendorMap`

```nim fragment
proc deadByVendorMap(f: SeismicFile; trace: int): bool
```

Whether trace `trace` is dead only because a vendor map says so: its trace edit code is one of its record's `deadTraceEdits` (`OpenOptions.vendors`) and its channel is not auxiliary. False for a live trace, for one that is dead by the standard's codes 1 and 2, and for SEG-Y and SEG-2. Reads the trace's header, so it needs no `keys = true` and costs a call per trace shown, not per trace of the file. Raises `ValueError` for a trace out of range, a closed file, or headers that lie outside the file, and `SegTruncatedError` for a file cut short while open (`cutShort`).

Raises: ValueError, SegTruncatedError, IOError.

### `recordOrientation`

```nim fragment
proc recordOrientation(f: SeismicFile; record: int): Option[SegdOrientation]
```

The first Orientation header (0x60) in SEG-D record `record`'s general header blocks; none when that record has none, or the file is not SEG-D Rev 3. Table 2 allows the block in the general header, but the text does not say it applies to every trace without its own, so `traceOrientation` does not return it. The first block wins. A second block is not reported: a query does not write the log. Raises `ValueError` for a record out of range or a closed file.

Raises: ValueError, SegTruncatedError.

### `unitSerial`

```nim fragment
proc unitSerial(f: SeismicFile; trace: int): Option[string]
```

Deprecated: the library delivers the header rows (`traceHeaders`); an application reads the Sensor Info block's `serialNumber` field itself.

The serial number of the unit that recorded trace `trace`: bytes 14-31 of the SEG-D Rev 3 Sensor Info header (0x41) in the trace header extensions, trimmed of blanks and NULs. None when the trace has no such block, the field is blank, it holds a byte that is not printable ASCII, or the file is not SEG-D Rev 3 (SEG-D before Rev 3, SEG-Y, SEG-2). The first block wins. It does not fall back to the general header, to `gh1.manufacturerSerial` (the recording system's serial) or to the storage unit label's serial (an archive id). Scans the extensions as `traceOrientation` does; does not need `keys = true`. Raises `ValueError` for a trace out of range, a closed file, or headers that lie outside the file, and `SegTruncatedError` for a file cut short while open (`cutShort`).

Raises: ValueError, IOError, SegTruncatedError.

### `recordSensorSerial`

```nim fragment
proc recordSensorSerial(f: SeismicFile; record: int): Option[string]
```

Deprecated: the library delivers the record's header rows; an application reads the Sensor Info block's `serialNumber` field itself.

The serial in the first Sensor Info header (0x41) of SEG-D record `record`'s general header blocks (bytes 14-31, trimmed); none when that record has none, the field is blank or not printable ASCII, or the file is not SEG-D Rev 3. Separate from `unitSerial`, which never falls back to it. Raises `ValueError` for a record out of range or a closed file.

Raises: ValueError.

### `traceKeys`

```nim fragment
proc traceKeys(f: SeismicFile; traces: openArray[int]): seq[TraceKeys]
```

The keys of each trace of `traces` (see `traceKeysInto`); works on a file opened without `keys = true`.

Raises: ValueError, IOError, SegTruncatedError.

### `traceKeys`

```nim fragment
proc traceKeys(f: SeismicFile; traces: Slice[int]): seq[TraceKeys]
```

The keys of a range of traces (see `traceKeysInto`).

Raises: ValueError, IOError, SegTruncatedError.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: Slice[int];
                                   dst: var Tensor[T]; log: var DiagLog; row = 0): int
```

Decodes `traces` into rows `row ..< row + traces.len` of `dst` (a row-major `[rows, samples]` tensor), each truncated or zero-padded to `dst.shape[1]`. A trace that cannot be decoded is left zero, logged in `log`, and counted in the result; so is a trace past the end of a file that another program cut short while it was open (`dcTruncated`, see `cutShort`): POSIX gives zeros there instead of ending the program with `SIGBUS`, and each trace is checked against the cut after it is decoded. Raises `ValueError` for traces outside the file (an empty range must still start in `0 .. f.len`), a closed file or a tensor without room. A large or scattered read whose pages are not in memory first asks the OS to read them all ahead (POSIX `madvise(MADV_WILLNEED)`), so a cold gather waits for the disk once rather than once per trace. That is done for 32 traces or 1 MB and up, mapped files only, when the traces probed are not in memory and the range does not continue a sequential read.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: openArray[int];
                                   dst: var Tensor[T]; log: var DiagLog; row = 0): int
```

Decodes the selected traces, in list order, into rows `row ..< row + traces.len` of `dst`: a gather, a component group, or a sort order (a sort is a list of trace indices; no data is moved). Otherwise as the `Slice` form.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: Slice[int];
                                   dst: var Tensor[T]; row = 0): int
```

As above, without a log: returns the number of traces that could not be decoded (left zero); pass a log to learn which and why.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: openArray[int];
                                   dst: var Tensor[T]; row = 0): int
```

As above, without a log: returns the number of traces that could not be decoded (left zero).

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: Slice[int];
                                   samples: Slice[int]; dst: var Tensor[T];
                                   log: var DiagLog; row = 0): int
```

Decodes samples `samples` (0-based, `a..b`) of each trace of `traces` into rows `row ..< row + traces.len` of `dst`, whose `shape[1]` must be `samples.len`: a viewer's visible time window. Only the window's bytes are read (SEG-D 8015 and SEG-2 format 3 pack 4 samples in 10 bytes: a window starting inside a group also decodes the rest of that group). Past a trace's end the row is zero, so a window starting past it gives a zero row. A trace that cannot be decoded (the whole trace is checked) is left zero, logged in `log`, and counted in the result. Raises `ValueError` for a window that is empty or starts below 0, a tensor of another width or without room, traces outside the file or a closed file.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: openArray[int];
                                   samples: Slice[int]; dst: var Tensor[T];
                                   log: var DiagLog; row = 0): int
```

The sample window of the selected traces, in list order (a gather, a sort order); otherwise as the `Slice` form.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: Slice[int];
                                   samples: Slice[int]; dst: var Tensor[T];
                                   row = 0): int
```

As above, without a log: returns the number of traces that could not be decoded (left zero).

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: openArray[int];
                                   samples: Slice[int]; dst: var Tensor[T];
                                   row = 0): int
```

As above, without a log: returns the number of traces that could not be decoded (left zero).

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: Slice[int];
                                   dst: var Tensor[T]; failedRows: var seq[int];
                                   row = 0): int
```

As the form with a log, but reports which traces could not be decoded in `failedRows` instead: it is cleared first (also when the arguments are rejected), then gets each such trace's position in `traces` (0-based, so row `row + k` of `dst`), ascending, as `PrefetchChunk.failedRows` does. Nothing is logged and the list keeps its capacity, so a caller that reuses it does not allocate, even when traces fail. Returns `failedRows.len`.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: openArray[int];
                                   dst: var Tensor[T]; failedRows: var seq[int];
                                   row = 0): int
```

The selected traces, in list order, with their failed positions in `failedRows`; see the `Slice` form.

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: Slice[int];
                                   samples: Slice[int]; dst: var Tensor[T];
                                   failedRows: var seq[int]; row = 0): int
```

The sample window `samples` of `traces` (see the windowed form with a log), with the failed positions in `failedRows` (see the `failedRows` form without a window).

### `readTracesInto`

```nim fragment
proc readTracesInto[T: SampleType](f: SeismicFile; traces: openArray[int];
                                   samples: Slice[int]; dst: var Tensor[T];
                                   failedRows: var seq[int]; row = 0): int
```

The sample window of the selected traces, in list order, with the failed positions in `failedRows`; see the `Slice` form.

### `maxSamples`

```nim fragment
func maxSamples(f: SeismicFile; traces: Slice[int]): int
```

Largest sample count in the trace range (0 when empty). Raises `ValueError` for traces outside the file (an empty range must still start in `0 .. f.len`).

Raises: ValueError.

### `maxSamples`

```nim fragment
func maxSamples(f: SeismicFile; traces: openArray[int]): int
```

Largest sample count of the selected traces. Raises `ValueError` for a trace outside the file.

Raises: ValueError.

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: Slice[int]; log: var DiagLog;
                T: typedesc[SampleType] = float32): Tensor[T]
```

`traces` as a new `[traces.len, maxSamples]` tensor (shorter traces are zero-padded). A trace that cannot be decoded stays zero and is logged in `log`. Raises `ValueError` for traces outside the file (an empty range must still start in `0 .. f.len`) or a closed file.

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: openArray[int]; log: var DiagLog;
                T: typedesc[SampleType] = float32): Tensor[T]
```

The selected traces, in list order, as a new `[traces.len, maxSamples]` tensor; otherwise as the `Slice` form.

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: Slice[int]; samples: Slice[int];
                log: var DiagLog; T: typedesc[SampleType] = float32): Tensor[T]
```

Samples `samples` of `traces` as a new `[traces.len, samples.len]` tensor (zero past a trace's end); see the windowed `readTracesInto`. A trace that cannot be decoded stays zero and is logged in `log`. Raises `ValueError` also for a window whose tensor would not fit an `int` of bytes (`1000 .. high(int)`).

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: openArray[int]; samples: Slice[int];
                log: var DiagLog; T: typedesc[SampleType] = float32): Tensor[T]
```

The sample window of the selected traces, in list order; otherwise as the `Slice` form.

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: Slice[int];
                T: typedesc[SampleType] = float32): Tensor[T]
```

`traces` as a new `[traces.len, maxSamples]` tensor (shorter traces are zero-padded). Raises `ValueError` for traces outside the file (an empty range must still start in `0 .. f.len`) or a closed file, and `SegFormatError` (`SegTruncatedError` for samples past the end of the file), naming the first such trace, when a trace cannot be decoded: pass a `log` to get zero rows and diagnostics instead.

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: openArray[int];
                T: typedesc[SampleType] = float32): Tensor[T]
```

The selected traces, in list order, as a new `[traces.len, maxSamples]` tensor; otherwise as the `Slice` form.

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: Slice[int]; samples: Slice[int];
                T: typedesc[SampleType] = float32): Tensor[T]
```

Samples `samples` of `traces` as a new `[traces.len, samples.len]` tensor. Raises like the full `readTraces` when a trace cannot be decoded, and `ValueError` for an empty window or one starting below 0.

### `readTraces`

```nim fragment
proc readTraces(f: SeismicFile; traces: openArray[int]; samples: Slice[int];
                T: typedesc[SampleType] = float32): Tensor[T]
```

The sample window of the selected traces, in list order; otherwise as the `Slice` form.

### `applyGeometry`

```nim fragment
proc applyGeometry(ix: var TraceIndex; g: GeometryTable; overwrite = false): int
```

Joins external geometry (survey files, a host's database) to every trace's keys on (line, point, index); see `keys.applyGeometry`. Returns the number of traces changed. Raises `ValueError` for an index built without `keys = true`.

Raises: ValueError.

### `applyGeometry`

```nim fragment
proc applyGeometry(f: var SeismicFile; g: GeometryTable; overwrite = false): int
```

`applyGeometry` on the file's index (its stored keys): the number of traces changed. Line and point are matched rounded to 1/100; a trace without a point index also matches index 1. Raises `ValueError` for a file opened without keys.

Raises: ValueError.

### `saveIndex`

```nim fragment
proc saveIndex(f: SeismicFile; path: string)
```

Writes `f`'s index to the index cache `path`, for `openSeismic(path, opts = OpenOptions(cache: path))` to read back instead of walking the file again: a viewer's second open of a large file is then about as fast as reading the cache. The cache holds everything the walk found (entries, codecs, file and record headers, the walk's diagnostics, keys when the file was opened with them), about 24 bytes per trace (plus 184 with keys), and stamps of the held file (see `openSeismic`). Written through a new temporary file next to `path`, synced to disk (POSIX) and renamed when complete, so a crash leaves the previous cache or a whole new one.

Raises `ValueError` for a closed or unrecognized file, a demultiplexed copy (`demuxPath`), a file whose keys were read through a vendor map's layout (`OpenOptions.vendors`: a cache is read without the map), keys changed by `applyGeometry`/`applySurvey` (the cache holds the file's own index), a held file whose size or modification time changed since it was opened, a file found cut short or with a failed read (`stopCause`), a file in memory (`openSeismicBytes`), or `path` naming the file itself; `IOError`/`OSError` if the cache cannot be written, flushed or read back: then nothing is published.

Raises: ValueError, OSError, IOError, CatchableError.

## parseSEG/model/tracerows

Zero-copy views of which trace each row of a block of samples is (`TraceRows`).

A tensor or buffer of decoded samples has one row per trace. A `TraceRows` says which trace each row is and gives that trace's keys, sample count and channel set straight from the file's trace index: nothing is copied, so the index stays the only copy of per-trace metadata.

```
var f = openSeismic("line.sgy", keys = true)
let x = f.readTraces(100 ..< 200, 0 ..< 500)
let rows = f.rowsOf(100 ..< 200)
for row in 0 ..< rows.len:
  echo rows.traceOf(row), " ", rows.traceKeys(row).offset, " ", rows.numSamples(row)
```

A view of a file without stored keys still gives each row's trace, sample count and channel set; its `traceKeys` raises (`hasKeys`). It stays without keys when the file builds them later (`ensureKeys`): make the view again then. `keysAt` is the non-raising form, for code that checked `hasKeys` once and must not raise (a `{.raises: [].}` kernel, a `ChunkTransform`).

**Lifetime.** A view holds raw pointers into the index (or into the arrays it was made from) and is valid while they stay alive and keep their size: until the file is closed, and, for a selection, while the trace list lives. Keys may change in place under a view (`applySurvey`, `applyGeometry`, editor writes); `keysRevision` says that they did. The `rows` of a prefetcher's chunks live as long as the prefetcher, and show the keys as they were when the file was closed or handed to an editor before it.

**Threads.** A view is a plain object with no reference-counted parts: it can be copied into worker threads, and any number of threads may read through it at once. Whatever changes keys (`applySurvey`, `applyGeometry`, a `HeaderEditor`) needs those readers stopped first.

### `TraceRows`

```nim fragment
TraceRows = object
```

A view of `len` rows: row `i` is trace `traceOf(i)`. It holds raw pointers into the index (or the caller's arrays) and no reference counts, so it can be copied into worker threads, which may read through it at once. Valid while the file stays open (and a selection's list lives). Stop the readers before anything changes keys (`applySurvey`, `applyGeometry`, a `HeaderEditor`).

### `len`

```nim fragment
func len(r: TraceRows): int
```

The number of rows.

Raises nothing.

### `traceOf`

```nim fragment
func traceOf(r: TraceRows; row: int): int
```

The trace of row `row` (for a synthetic view: its index in the arrays the view was made from). An `IndexDefect` for a row outside `0 ..< len` (with bound checks on).

Raises nothing.

### `hasKeys`

```nim fragment
func hasKeys(r: TraceRows): bool
```

The view gives keys: it was made from a file with stored keys (or from synthetic keys).

Raises nothing.

### `traceKeys`

```nim fragment
func traceKeys(r: TraceRows; row: int): lent TraceKeys
```

The keys of row `row`'s trace, in place (no copy). Raises `ValueError`
for a view without keys (`hasKeys`).

Raises: ValueError.

### `keysAt`

```nim fragment
func keysAt(r: TraceRows; row: int): lent TraceKeys
```

The keys of row `row`'s trace, in place, like `traceKeys` but without
raising: for callers that checked `hasKeys` once, such as a
`{.raises: [].}` kernel or a `ChunkTransform`. A view without keys is a
precondition violation: an `AssertionDefect` with bound checks on,
undefined behaviour without (`-d:danger`). A row outside `0 ..< len` is an
`IndexDefect` with bound checks on, as for `traceOf`.

Raises nothing.

### `numSamples`

```nim fragment
func numSamples(r: TraceRows; row: int): int
```

The sample count of row `row`'s trace (its live length; a tensor's rows may be longer).

Raises nothing.

### `channelSetIndex`

```nim fragment
func channelSetIndex(r: TraceRows; row: int): int
```

The 0-based SEG-D channel set of row `row`'s trace; -1 when unknown, for SEG-Y and SEG-2, and for a synthetic view.

Raises nothing.

### `sub`

```nim fragment
func sub(r: TraceRows; rows: Slice[int]): TraceRows
```

The rows `rows` of `r` as a view of their own (row 0 is `r`'s row `rows.a`), for splitting work. Raises `ValueError` for rows outside `0 ..< len` (an empty slice may start at `len`).

Raises: ValueError.

### `rowsOf`

```nim fragment
func rowsOf(f: SeismicFile; traces: Slice[int]): TraceRows
```

A view of the traces `traces`, in order: row `i` is trace `traces.a + i`. Its `traceKeys` needs the file's stored keys (`openSeismic(keys = true)` or `ensureKeys` before the view is made; see `hasKeys`); the sample counts and channel sets need none. Raises `ValueError` for traces out of range.

Raises: ValueError.

### `rowsOf`

```nim fragment
func rowsOf(f: SeismicFile; traces: openArray[int]): TraceRows
```

A view of the listed traces: row `i` is trace `traces[i]`. The list is not copied: it must outlive the view and keep its size (never pass a temporary, such as `f.rowsOf(@[1, 2])`: the view would dangle at once). Raises `ValueError` like the range form.

Raises: ValueError.

### `rowsOf`

```nim fragment
func rowsOf(keys: openArray[TraceKeys]; numSamples: openArray[int]): TraceRows
```

A view of synthetic traces with no file: row `i` has `keys[i]` and `numSamples[i]` samples (`traceOf(i) == i`, no channel set). Neither array is copied: both must outlive the view (no temporaries). Raises `ValueError` when their lengths differ.

Raises: ValueError.

### `uniformRuns`

```nim fragment
iterator uniformRuns(f: SeismicFile; traces: Slice[int]): Slice[int]
```

Splits `traces` into runs of consecutive traces that share one channel set, sample interval and sample count, in order: each run can be read into one tensor with one `dt` and no padding (for callers that read without a `Prefetcher`, whose `uniform` chunks split on channel set and interval but not on sample count). The interval comes from the stored keys, else from the headers (`sampleIntervalUs`). Raises `ValueError` for traces out of range (an empty range must start in `0 .. len`) or a closed file without stored keys.

Raises: ValueError, IOError, SegTruncatedError.

### `uniformRuns`

```nim fragment
iterator uniformRuns(f: SeismicFile; traces: openArray[int]): Slice[int]
```

`uniformRuns` over a list of traces (a gather, a sort order): yields runs of positions in the list, whose traces share one channel set, sample interval and sample count. Raises `ValueError` for a trace out of range.

Raises: ValueError, IOError, SegTruncatedError.

## parseSEG/model/writefile

Writing a processed result "like" its input: the same standard, revision, byte order and headers, with new samples.

```
var f = openSeismic("line.sgy")
var w = openSeismicWriter("line_gain.sgy", like = f)
for i in 0 ..< f.len:
  let x = 2'f32 * f.readTraces(i..i) # a [1, maxSamples] tensor
  w.writeTrace(f, i, x, 0)            # trace i's headers, the row's samples
let log = w.close()                 # renames the output into place
```

`openSeismicWriter` takes the file-level headers from `like`: the SEG-Y tape label, textual, binary and extended textual headers and trailer; the SEG-D storage unit label; the SEG-2 File Descriptor Block. A non-empty `fullText` replaces the SEG-Y textual header. `segyRevision` writes a SEG-Y `like` file as another revision (the source headers, rewritten as `convertSegy` rewrites them); `none` or the source's own revision leaves the bytes unchanged. What that revision cannot hold is either refused before any file exists or dropped and listed by `revisionNotes` (see `openSeismicWriter`). `writeTrace` copies trace `trace` of `src` (usually `like` itself) with its headers unchanged, except for what the new samples change:

- the sample format, when one is chosen (`segyFormat`, `segdFormat`, `seg2Format`; "keep" by default);

- SEG-Y and SEG-2: the sample count, which may differ from the input's. SEG-Y updates the trace header (Trace Header Extension 1 when it holds the count or the count exceeds 65535) and the binary header, which gets the count of the traces written (the largest when they differ; left as the source wrote it when every trace was skipped, because a variable file's flag does not require 0); a fixed-length file needs one count for all traces. The Rev 2 trace count (binary bytes 3513-3520), when the input declares one, becomes the number written.

- SEG-D: the sample count of a record, taken from the first trace written to it. Every later trace of that record must have the same count, unless it is written with its own source count and the traces so far were too (accepted even when channel sets differ). The record length, the end time of each channel set that has channels and the sample count in an existing trace header extension follow. A count of 0 is refused. A channel set with no channels is left unchanged. A trace written with its own count leaves those headers unchanged. Rev 3 sets with Timestamps keep both set times.

`overrides` (`HeaderOverride`) change named header fields of the written trace, so the input trace serves as a template: a stacked trace with a source trace's headers and its own CDP, fold, offset and coordinates. SEG-D overrides named `vendor.<field>` set a field of a vendor header map in the trace's extension blocks (`useVendorMaps`; `HeaderOverride`).

`writeTrace(w, src, trace, samples, keys)` writes the geometry of `keys` into the template's headers first, where it differs from what they hold: keys joined from survey files (`applySurvey`) or edited in memory are not in the mapped headers. The slots are those of write-back (`writeGeometry`); values with no slot are reported by `close`.

Without a template: `openSeismicWriter(path, SegyOutputOptions(...))` writes a new SEG-Y file whose file headers come from the options, and `writeTrace(w, keys, samples, overrides)` builds each trace's headers from its `TraceKeys` (e.g. a stack of SEG-D or SEG-2 data; any SEG-Y writer takes these traces). `openSeismicWriter(path, SegdOutputOptions(...))` does the same for a new SEG-D Rev 3 file: traces are grouped into records by `keys.record`, one channel set per channel type, and `close` writes each record whole. `receiverGather` makes each record one receiver, with each trace's source in its header extensions; the default is one source per record.

SEG-D rule: records are written whole, and each record's traces in input order. A record starts with its first trace and ends when a trace of another record arrives, or on `close`; it must then have all its traces (`ValueError` otherwise: write the missing traces, or drop the writer). Records may be skipped, repeated or reordered. A record's traces may have a new sample count: the first trace's count is the record's, and every later trace must match it (`ValueError`, naming the record and the counts, otherwise, and nothing of that record is written), unless that trace is written with its own source count and the traces so far were too (accepted even when channel sets differ). The record length (the longest, over channel sets that have channels, of the trace length and the end time, so a negative start still covers the trace; a negative end time is written as it is), each unstamped set's end time (start plus count times the interval) and the sample count in each existing trace header extension follow; a count the headers cannot hold, or a count of 0, is refused the same way (a short-form record length of 000 is indeterminate, not 0). A channel set with no channels is left unchanged. A written SEG-D 8015 count still needs a multiple of 4 (the source count is not checked at open). A trace written with its own count leaves those headers unchanged. The record headers and trailer come from the trace's own record in `src`; a new format sets the format code and, for Rev 3, the General Header #3 data and record sizes. Multiplexed SEG-D input is refused (convert it first).

`startSubset` writes a record from some of one source record's traces instead: its channel set counts, a changed set's sample count and end time, the record length and the Rev 3 sizes follow the traces kept.

The output goes to a temporary file next to `path`, renamed when `close` succeeds. A writer dropped without `close`, or whose `close` raises, leaves no output file; nor does one whose `writeTrace` raised `IOError` (a full disk): it is closed, and its `close` raises `ValueError`. The per-standard writers validate as usual: spec-invalid output raises `SegFormatError` (see `segy/writer`, `segd/writer`, `seg2/writer`); a value the format cannot hold raises `SegFormatError` from the encoder and writes nothing. Caller errors (a trace out of range, another standard, a closed file, a broken SEG-D record rule) raise `ValueError`.

### `SeismicWriter`

```nim fragment
SeismicWriter = object
```

Writes traces "like" an input file; create with `openSeismicWriter`, finish with `close`. Not copyable. The output is a temporary file that `close` renames into place: a writer dropped without `close`, or whose `writeTrace` raised `IOError`, leaves no output file.

### `len`

```nim fragment
func len(w: SeismicWriter): int
```

Counts traces written or buffered. `abandonRecord` removes the dropped SEG-D record's traces from the count.

Raises nothing.

### `path`

```nim fragment
func path(w: SeismicWriter): lent string
```

The output path (written by `close`); for a writer of bytes
(`openSeismicWriterBytes`) its display name.

Raises nothing.

### `segyRevision`

```nim fragment
func segyRevision(w: SeismicWriter): Option[SegyRevision]
```

Returns the SEG-Y revision of the output, or `none` for SEG-D and SEG-2. The value remains available after `close`, `finishBytes`, or a failure that discards the output.

Raises nothing.

### `revisionNotes`

```nim fragment
func revisionNotes(w: SeismicWriter): lent DiagLog
```

What a `segyRevision` change dropped or could not write, in
`convertSegy`'s words. File-level notes are there after open, including a
warning quoting a card 39 or 40 that held other text; a skipped
trace's error after that `writeTrace`; the Rev 0 time-clamp warning after
`close` or `finishBytes`. Empty when `segyRevision` was not set, or was
the source revision. `close`'s log does not include these.

Raises nothing.

### `openSeismicWriter`

```nim fragment
proc openSeismicWriter(path: string; like: SeismicFile; segyFormat = stKeep;
                       segdFormat = tfKeep; seg2Format = s2tKeep;
                       fullText: seq[string] = @[]; fixCards = true;
                       segyRevision: Option[SegyRevision] = none(SegyRevision);
                       binaryOverrides: openArray[HeaderOverride] = []): SeismicWriter
```

A writer of a file at `path` in `like`'s standard, revision and byte order, with `like`'s file-level headers: the SEG-Y tape label, textual, binary and extended textual headers and trailer; the SEG-D storage unit label; the SEG-2 File Descriptor Block. The sample format is the input's unless `segyFormat`, `segdFormat` or `seg2Format` (for `like`'s standard only) names one. A non-empty `fullText` replaces the SEG-Y textual header: up to 40 lines of up to 80 characters, written as given and padded with spaces. `fixCards` (true by default) then sets cards 39 and 40 to the standard strings for the file's revision; false writes `fullText` untouched. Only `like`'s index is used, so it may be closed.

`segyRevision` (`none`, the default) writes a SEG-Y `like` file as another revision: the source headers, rewritten as `convertSegy` rewrites them. `none`, or the source's own revision, leaves the bytes as a writer without the parameter writes them. Cards 39 and 40 name the target revision when it differs. `fixCards` false leaves the caller's cards 39 and 40 untouched only when `fullText` replaces the header; without `fullText`, a differing revision always rewrites them. A trace identification code is kept as stored. What the target drops (extended text, trailers, Trace Header Extension 1, a survey type, a time rounded or clamped, a card 39 or 40 that held other text) is listed by `revisionNotes`, in `convertSegy`'s words, not by `close`. A variable-length trace whose count or interval does not fit is skipped: an error in `revisionNotes`, and it is not counted. A fixed-length count or interval that does not fit is refused.

`binaryOverrides` set named fields of the SEG-Y binary file header (`binary.<field>`, e.g. `binary.jobId`), after the revision change and written exactly; they apply to a SEG-Y `like` only. Refused: the fields that size the file or name the revision (`samplesPerTrace`, `formatCode`, `extSamplesPerTrace`, `byteOrderMarker`, `segyMajor`, `segyMinor`, `fixedLengthTraces`, `numExtTextHeaders`, `maxAddlTraceHeaders`, `numTraces`, `firstTraceOffset`, `numTrailerRecords`), the sample interval fields the writer sets (`sampleInterval`, `extSampleInterval`), an unknown field, a value outside the field's range, a Rev 2 field when the output is Rev 0 or 1, and a 16-bit field whose Rev 2 extended twin is set and would hide it (the message names the `binary.ext...` field to set instead).

Raises `ValueError` for an unrecognized or multiplexed SEG-D `like`, a refused `binaryOverrides` entry, `binaryOverrides` on a non-SEG-Y `like`, a format for another standard or one the revision lacks, `path` being `like`'s file, `fullText` on a non-SEG-Y `like`, a `fullText` that `checkTextHeader` faults for length, characters or a header the reader would misread, `segyRevision` set on a non-SEG-Y `like` (the message names the parameter), a `segyRevision` other than 0, 1, 2.0 or 2.1, a sample format or byte order that revision cannot hold, or a fixed-length count or interval that does not fit it (each of these before any file is created); `SegFormatError` for file headers the writer refuses; `IOError` when the output cannot be created.

Raises: ValueError, IOError, CatchableError.

### `openSeismicWriterBytes`

```nim fragment
proc openSeismicWriterBytes(like: SeismicFile; name = "memory";
                            segyFormat = stKeep; segdFormat = tfKeep;
                            fullText: seq[string] = @[]; fixCards = true;
    segyRevision: Option[SegyRevision] = none(SegyRevision);
                            binaryOverrides: openArray[HeaderOverride] = []): SeismicWriter
```

`openSeismicWriter(path, like)` that collects the file in memory: `finishBytes` returns its bytes, and nothing touches the disk. `name` is the display name in diagnostics and `path`. SEG-Y and SEG-D only (`ValueError` for SEG-2 `like`: its writer needs a file); otherwise the same checks and refusals as the file writer, except those about the output file. `fullText`, `fixCards`, `segyRevision` and `binaryOverrides` are as for the file writer. `like` may itself be a file in memory.

Raises: ValueError, IOError, CatchableError.

### `openSeismicWriter`

```nim fragment
proc openSeismicWriter(path: string; opts: SegyOutputOptions): SeismicWriter
```

A writer of a new SEG-Y file at `path`, with file headers from `opts` rather than an input file, for traces built from `TraceKeys` (`writeTrace(w, keys, samples)`): e.g. a stack of SEG-D or SEG-2 data. The binary header's sample interval is the first trace's and its count the largest of the traces written (set by `close`); traces are variable-length. Rev 2 traces carry Trace Header Extension 1. Raises `ValueError` for a format the revision lacks (8-byte and 3-byte formats need Rev 2), a 3-byte format pair-swapped, a byte order other than big-endian or a station header before Rev 2, or a revision other than 0, 1, 2.0 or 2.1, or a `fullText` that `checkTextHeader` faults for length, characters or a header the reader would misread, or a refused `binaryOverrides` entry (before any file is created); `IOError` when the output cannot be created.

Raises: ValueError, IOError, CatchableError.

### `openSeismicWriterBytes`

```nim fragment
proc openSeismicWriterBytes(opts: SegyOutputOptions; name = "memory"): SeismicWriter
```

`openSeismicWriter(path, opts)` that collects the new SEG-Y file in memory instead of a file: `finishBytes` returns its bytes, byte for byte what the file writer writes, and nothing touches the disk. `name` is the display name in diagnostics and `path`. The same checks and refusals as the file writer (`ValueError`, `SegFormatError`), except those about the output file.

Raises: ValueError, IOError, CatchableError.

### `openSeismicWriter`

```nim fragment
proc openSeismicWriter(path: string; opts: SegdOutputOptions): SeismicWriter
```

A writer of a new SEG-D Rev 3 file at `path`, for traces built from `TraceKeys` (`writeTrace(w, keys, samples)`), grouped into records by `keys.record`. The sample interval, sample count and sample format come from `opts`; a record is buffered until a trace with a higher record number passes validation or until `close`, then written whole. Raises `ValueError` for a revision other than 3.0 or 3.1, a format that revision lacks, a sample interval that is not a whole number of microseconds from 1 to 2^32-1, a sample count below 1, a window (count times the interval) longer than 2^32-1 µs, format 8015 with a count that is not a multiple of 4, coordinate units other than metres, feet or unknown, or a `time` that is set but not a finite UTC time in 1950-2049; `IOError` when the output cannot be created.

Raises: ValueError, IOError, CatchableError.

### `openSeismicWriterBytes`

```nim fragment
proc openSeismicWriterBytes(opts: SegdOutputOptions; name = "memory"): SeismicWriter
```

`openSeismicWriter(path, opts)` that collects the new SEG-D Rev 3 file in memory instead of a file: `finishBytes` returns its bytes, byte for byte what the file writer writes, and nothing touches the disk. `name` is the display name in diagnostics and `path`. The same checks and refusals as the file writer (`ValueError`, `SegFormatError`), except those about the output file.

Raises: ValueError, IOError, CatchableError.

### `startSubset`

```nim fragment
proc startSubset(w: var SeismicWriter; src: SeismicFile; traces: openArray[int];
                 patch = SubsetPatch())
```

Starts a SEG-D output record made of some of the traces of one record of `src`, a file of the writer's standard (normally `like`): the next `writeTrace(w, src, trace, samples)` calls must name `traces` in this order, one per trace. The record ends when the next `startSubset`, a trace that starts a record of a whole-record write, or `close` comes (`ValueError` when traces of the list are missing). The same source trace may start any number of output records. A record is written from one open of its file: the same path opened again is another source.

The record keeps the source record's headers (the extended header too) and each kept trace its own header and extension bytes, except what the subset changes: each channel set's channel count (0 for a set with no kept trace, which keeps its descriptor); in Rev 2 the skew bytes, which are rebuilt from the kept channels (each keeps its own byte) with as many skew blocks as the longest scan type needs; the new sample count and, for a set without Timestamps, its corresponding end time; the record length (the longest trace length or end time over the sets that have traces, recomputed when a count changes or a set empties); the trace header sample counts of traces written with a new count; and, in Rev 3, the General Header #3 sizes. The traces of one channel set share one count; sets may differ. Otherwise the SEG-D rules of `writeTrace` hold.

`patch` gives the record its own identity: file number, time and header fields (`SubsetPatch`). In Rev 3 a new time sets each Timestamp to that time plus the channel set's start. `writeTrace` refuses a new record time when a kept trace in a set starting at zero states its own shot in the input headers, when the Timestamps of kept traces written without the override below belong to different shots, or when the Rev 3 record is in relative time (`SubsetPatch.time`). The override `timestamp.timeZeroOfData` (GPS microseconds, as stored) of a `writeTrace` sets the trace's Timestamp when the trace has one, after the patch, and leaves its source time. A missing Timestamp or a zero override raises `ValueError`, as does a value that does not fit or an unknown field name.

Nothing of a record is written before it ends. If the first `writeTrace` uses a different open of the listed path, it raises `ValueError` and keeps the list pending. Write the listed traces from the original open, replace the list with `startSubset`, or clear it with `abandonRecord`. If the first trace starts the record and then fails validation, the writer drops the record. Retry a refused later trace or drop the record with `abandonRecord`.

Raises `ValueError` for a closed writer, a writer or file of another standard, a SEG-D file from keys, an empty list, an index outside `src` or in different records, indexes that do not ascend strictly, a record in Rev 3 extended recording mode (it keeps the record length at 0), an incomplete record in progress, or a pending list without the same-path refusal above. `writeTrace` raises `ValueError` for a sample count the channel set's traces do not share or the revision cannot hold (Rev 2 end times are multiples of 2 ms).

Raises: ValueError, Exception, SegTruncatedError, SegFormatError, IOError, CatchableError.

### `useVendorMaps`

```nim fragment
proc useVendorMaps(w: var SeismicWriter; reg: VendorRegistry)
```

Sets the vendor header maps that `vendor.<field>` overrides of a SEG-D trace (`HeaderOverride`) use, replacing any set before. The field is written into the first of the copied trace's extension blocks (Rev 2: extension numbers 2 and up; Rev 3: every block type, a Position triple as one block) where the map decodes it, as `setVendorField` does, with the output record's headers (a subset's patch applied) as the context of `(when (record ...))`. A value that does not fit the field is refused, not tried in a later block. A map set after the writer opened serves every later trace; the registry is copied. Raises `ValueError` for a closed writer, a SEG-Y or SEG-2 one, or one opened from `SegdOutputOptions`. With no maps set, or for a field that is unknown or does not apply to the trace, `writeTrace` raises `ValueError` and writes nothing of it.

Raises: ValueError.

### `abandonRecord`

```nim fragment
proc abandonRecord(w: var SeismicWriter)
```

Drops the buffered SEG-D record or the pending `startSubset` list. Removes the dropped traces from `len`. A writer from keys also drops the buffered record number and its pending elevation warning count. The next number can be the dropped one or any number above the last one written. A joined SEG-D writer's closing diagnostics count traces passed to `writeTrace` with keys, including traces later refused or abandoned. A trace refused for its index, or on a closed file or writer, is not counted. Does nothing for an open SEG-Y or SEG-2 writer. Raises `ValueError` for a closed writer.

Raises: ValueError.

### `writeTrace`

```nim fragment
proc writeTrace[T: SampleType](w: var SeismicWriter; src: SeismicFile;
                               trace: int; samples: openArray[T];
                               overrides: openArray[HeaderOverride] = [])
```

Writes trace `trace` of `src` with its headers and `samples`, encoded in the output's format. Headers are unchanged except what the new samples change. SEG-Y and SEG-2 traces may change sample count (a fixed-length SEG-Y file needs one count) and come in any order. SEG-D records are written whole, each one's traces in input order: a record ends when a trace of another record arrives, or on `close` (`ValueError` when incomplete), and its traces share the first trace's sample count, unless written with their own source counts; the record length, channel set end times and trace header extension counts follow. A count of 0, or a SEG-D 8015 count that is not a multiple of 4, is refused. `src` is a file of the output's standard, normally `like`, and must be open. A SEG-Y trace needs at least one sample. Empty `samples` raise `ValueError` and leave the writer usable with the same `len`. A record is written from one open of its file: the same path opened again is another source. Raises `ValueError` for a closed writer or file, another standard, a trace out of range, a sample count the output cannot take, a broken SEG-D rule, or a SEG-Y writer opened from `SegyOutputOptions` (it takes traces from keys) (nothing is written then); `SegFormatError` for a value the format cannot hold or output the writer refuses; `IOError` on a write failure, which discards the output and closes the writer.

`overrides` change header fields of the written trace (trace `trace` is then a template): e.g. a stacked trace written with a source trace's headers and its own CDP, fold, offset and coordinates. Fields that size the file (sample counts, channel set references, ...) cannot be overridden; an unknown field, a value that does not fit it or a missing block raises `ValueError` and nothing is written. SEG-D also refuses zero for `timestamp.timeZeroOfData` in whole records and subsets. A `segyRevision` whose target cannot hold this trace's count or interval skips it (see `openSeismicWriter`): nothing is written, and `len` does not count it.

### `writeTrace`

```nim fragment
proc writeTrace[T: SampleType](w: var SeismicWriter; src: SeismicFile;
                               trace: int; x: Tensor[T]; row: int; count = -1;
                               overrides: openArray[HeaderOverride] = [])
```

`writeTrace` with the first `count` values of row `row` of a row-major `[traces, samples]` tensor (e.g. from `readTraces`); -1 takes as many as the input trace has. Raises `ValueError` also for another tensor shape, a row outside it or a row too short.

### `writeTrace`

```nim fragment
proc writeTrace[T: SampleType](w: var SeismicWriter; src: SeismicFile;
                               trace: int; samples: openArray[T];
                               keys: TraceKeys;
                               overrides: openArray[HeaderOverride] = [];
                               fields = GeometryFields())
```

`writeTrace` like trace `trace` of `src`, with the geometry of `keys` written into its headers: the template trace's headers, then the values of `keys` that differ from what they hold (NaN keys leave their fields alone), then `overrides`. For processed traces whose keys were joined (`applySurvey`) or edited in memory: the mapped headers do not hold those. The values and their slots are write-back's (`writeGeometry`, `GeometryFields` selects them):
- SEG-Y through the layout: source and receiver X/Y, elevations, midpoint, offset, source point, stations where a Layout stanza names them, with the coordinate scalar chosen per trace;

- SEG-D: THE#1's receiver line, point and index; Rev 3 also the receiver's and the source's Position blocks and the Source Description block, where the trace header extensions hold them;

- SEG-2: `SOURCE_LOCATION` and `RECEIVER_LOCATION` (x y, and z less `DATUM`), `SOURCE_STATION_NUMBER`, `RECEIVER_STATION_NUMBER`, and `LINE_ID` when the source and receiver lines are one.

A value with no slot in the trace, or too large for its slot, is not written; `close`'s log reports each kind once, with a count (values that do not fit are errors there). Otherwise as `writeTrace(w, src, trace, samples, overrides)`, and the same exceptions.

### `writeTrace`

```nim fragment
proc writeTrace[T: SampleType](w: var SeismicWriter; src: SeismicFile;
                               trace: int; x: Tensor[T]; row: int;
                               keys: TraceKeys; count = -1;
                               overrides: openArray[HeaderOverride] = [];
                               fields = GeometryFields())
```

The keys form of `writeTrace` with the first `count` values of row `row` of a row-major `[traces, samples]` tensor (-1: as many as the input trace has).

### `writeTrace`

```nim fragment
proc writeTrace[T: SampleType](w: var SeismicWriter; keys: TraceKeys;
                               samples: openArray[T];
                               overrides: openArray[HeaderOverride] = [];
                               channelType: SegdChannelType = sctSeismic;
    orientation: Option[TraceOrientation] = none(TraceOrientation);
                               externalHeader: openArray[byte] = [])
```

Writes a trace whose headers are built from `keys` (no template trace), with `samples`, then `overrides` applied: a stacked or derived trace of any input standard. The output is SEG-Y (from `openSeismicWriter(path, SegyOutputOptions)`, or `like` a SEG-Y file) or SEG-D Rev 3 (from `SegdOutputOptions`). `channelType` is the SEG-D channel type (`sctSeismic` when omitted); a SEG-Y writer ignores it. The SEG-Y fields are those of the standard layout, which `openSeismic` reads back into the same keys (`record`, `channel`, `ensemble`, `offset`, `srcPoint`, coordinates, elevations and midpoint, `t0Ms`, `intervalUs`, `time` (as the shot time for `toFirstSample` keys), and from Rev 1 `inline` and `crossline`):
- NaN keys leave their fields 0 (read back as NaN for coordinates, points and channels, as 0 for elevations, the record, the ensemble and the offset; a point at exactly (0, 0) reads back NaN); values are rounded where the field is an integer, coordinates and elevations get the finest scalar that fits (Rev 2: also unscaled in Trace Header Extension 1, with the offset, record, ensemble, a fractional interval and the time's nanoseconds); `t0Ms` gets a time scalar chosen for precision;

- Rev 0 has fewer fields: `t0Ms` is a whole ms (rounded) in an int16, a fractional source point is rounded, and the midpoint, `inline` and `crossline` are not written (bytes 181-240 are unassigned there; the midpoint reads back as halfway between source and receiver);

- the trace identification code is `traceCode` when non-zero and `status` is the status the code has in the output's revision (so a known status changed in the keys wins), or is `tsUnknown`, which says nothing: the code is written as given, also one the revision does not define (the file then reads back that code's status in its revision: code 1 with `tsUnknown` reads back `tsLive`), or is `tsAuxiliary` with a code the revision leaves to optional use. Keys read from a SEG-Y file (`traceCodeRev`) do not carry an unknown code over into a revision that gives that number a meaning (Rev 0 code 12 is not Rev 1's vertical geophone): it is written as 0. Otherwise the code is 1 (live), 2 (dead) or 0 (unknown; also auxiliary, which SEG-Y has no general code for). `component` is not written as a code: outside SEG-Y it is a group index or sensor type;

- `time` is UTC (basis 4), with the known delay subtracted for `toFirstSample` keys;

- an `intervalUs` within 1e-9 of a whole number is that number (1001 µs kept as 1.001 ms and multiplied back is 1000.9999999999999).

With `SegyOutputOptions.stationHeader` in Rev 2, the file preserves `srcLine`, `srcPoint`, `srcIndex`, `rcvLine`, `rcvPoint` and `rcvIndex`. With the option off, the source point uses the standard field. The two lines, the receiver point and both indices are lost.

A file `like` an input whose Layout stanza moves these fields reads them elsewhere: write from keys into `SegyOutputOptions` files. For a `like` file whose Layout describes `PSEGD001`, writing from keys alone keeps the stanza and loses the station extension and its stations. Pass a template trace and the keys to keep both.

For SEG-Y, raises `ValueError` for a closed writer, keys without a positive interval, a fractional interval or one over 65535 µs before Rev 2, a `t0Ms` beyond ±32767 ms in Rev 0, empty `samples`, a count the output cannot take, or a bad override (nothing is written then). Empty samples leave the writer usable with the same `len`.

SEG-D Rev 3 (a writer from `SegdOutputOptions`) groups traces into records by `keys.record` (the file number), in the order written, and writes a record when a trace with a higher number passes validation or on `close`. The next number must be at least the number of the buffered record. When none is buffered, the next number must be above the last one written, if any. The first can be any whole number from 0 to 16777215, inclusive. When a trace fails validation, the writer retains its state. One channel set per channel type in a record, in the order that type first appears; every trace of a set has `numSamples` samples and the options' interval (a keys `intervalUs` that differs is refused, a NaN one is left to the options). `channel` is the trace number (NaN assigns the lowest number the channel set has not used). Receiver line and point go in Trace Header Extension #1. With `receiverGather` false (the default), source line and point go in one Source Description block in the general header (one source per record; a trace that names none inherits it on read). With `receiverGather` true, the record is one receiver: every trace's receiver line, point, index and coordinates must agree, or this raises `ValueError` naming that trace's channel. Each trace's source is a Source Description block (0x1F) in its own header extensions, which is where the reader and other software take a per-trace source. A Position block for the source's coordinates follows any Additional Source Info. All traces of the set have the descriptor's extension count. Missing stations use 0/0 and missing positions use an invalid position block when another trace in the set has one. The file keeps write order. An unset depth index (`depthIndex` 0) is written, and reads back, as 1 (the standard forbids 0; 1 is the shallowest). The source description's depth index, which the keys do not carry, is written as 1. A reshoot index of 0 is the first recording, and a point index of 0 is allowed (not recorded, or a VSP extension of the depth index), so those are written as given. Source and receiver coordinates and elevations go in Position blocks (a shot gather: the general header for the source, the trace extensions for a receiver; a receiver gather: both in the trace extensions, the receiver's before the source description). A channel set that has any receiver position gives every trace of the set one, invalid where the coordinates are missing. A station of 0/0, or NaN, reads back NaN. A NaN `t0Ms` reads back 0, and `component` 0 reads back as the `sensorType` value. An elevation with no X/Y is not written; `close` warns once for the file. `status` of `tsDead` sets the trace edit flag (byte 12 = 1) on a seismic or EM channel and reads back `tsDead`; `tsLive` reads back `tsLive`. `tsUnknown` is stored as a live trace (trace edit 0), on purpose: SEG-D has no unknown status for a seismic channel, so `tsUnknown` reads back `tsLive`. An auxiliary channel type reads back as `tsAuxiliary` (including `tsUnknown`, and `tsAuxiliary` itself), so `tsLive` or `tsDead` with one is refused, as is `tsAuxiliary` with seismic or EM. The record's clock comes from the first trace's `keys.time` when set, otherwise `SegdOutputOptions.time`. A record with neither is refused. The writer uses exact clocks from the keys when available and rounds caller clocks to UTC microseconds. Time zero is the first trace's sample 0 minus its delay, with a NaN `t0Ms` treated as 0. General Header #1 stores its date and whole second, and General Header #3 stores its timestamp. An undated trace, or a trace with only a float clock equal to the first trace's, starts at that zero plus its set's delay. If every trace starts at record time zero plus its channel set's start to the microsecond, the writer omits Timestamp blocks (0x42). Then `time` reads back as record time zero (`toRecordTimeZero`). Otherwise, or with a `timestamp.timeZeroOfData` override (GPS microseconds; zero means not set and is refused), every trace has a Timestamp and `time` reads back as the first sample (`toFirstSample`). Then both channel set times are zero. Each trace has a Source Description followed by Additional Source Info giving sample 0 minus the delay, even without a source station. An override must leave the shot time in int64 range. `orientation` (`some` of a `TraceOrientation`, or none) writes one Orientation header (0x60) last in that trace's extensions. Its timestamp uses `orientation.time` rounded to whole UTC microseconds when set, otherwise the trace's shot time. A trace given none gets no Orientation block. Every trace of a channel set must be given an orientation, or none of them: a mix is refused, and the message names the channel set and the first trace without one (a filler block would be a fake attitude). Metres or feet are written as a P1/11 axis record when `crsText` is empty, which `summary.coordinateUnits` reads; a caller-supplied `crsText` is written in 0x55 blocks as given. Raises `ValueError` for a closed writer, a SEG-D writer not opened from `SegdOutputOptions`, a SEG-2 writer, a record number below the buffered record's or at or below the last one written when no record is buffered, a sample count other than the options', a start time that differs inside a channel set, a second source in a shot record (`receiverGather` false), a receiver that differs inside a receiver-gather record (the message names the trace's channel), a station with only a line or only a point, a channel number used twice in its channel set, a window whose end does not fit the set's end time, an infinite coordinate or elevation, coordinates with units unknown and no `crsText`, a record with no recording time, a recording time outside 1950-2049, a bad override, a NaN or infinite rotation (the message names the value), `rotationNorthApplied` without `rotationApplied`, a channel set that mixes traces with and without an orientation, an orientation time that is not finite or does not fit a SEG-D timestamp, or an orientation passed to a writer that is not SEG-D Rev 3 (nothing of that trace is written then); `SegFormatError` for a value the format cannot hold; `IOError` on a write failure, which discards the output and closes the writer.

`externalHeader` (SEG-D Rev 3 from `SegdOutputOptions` only; `ValueError` for another writer): the record's external header, set by the record's first trace (whole 32-byte blocks, at most 0xFFFFFF of them; the reader holds 256 MiB of header areas by default). A later trace of the record passes nothing or the same bytes, else `ValueError`. Empty (the default) adds none.

### `addStanza`

```nim fragment
proc addStanza(w: var SeismicWriter; company, name: string;
               data: openArray[byte]; contentType = "application/octet-stream")
```

Adds a binary stanza `((company:name:contentType:length))` and `data` to the SEG-Y file's extended textual header, as `ExtendedTextHeader.addStanza` writes it and `openSeismic` reads it (`index.segy.extended.stanzas`, and a vendor map's `stanza` target). It starts a record of its own and is padded with NULs to whole 3200-byte records; the binary header's extended-record count (and, when it was set, the first trace offset) are updated. Call it any number of times before the first trace; the stanzas come in call order, ahead of the `((SEG:EndText))` record that Rev 2 files end with. Names are matched without case or spaces, as the standard says. Works for a writer of a file and of bytes, from `SegyOutputOptions` or `like` a SEG-Y file (whose own extended header comes first). Raises `ValueError` after the first trace, for a writer of another standard (SEG-D, SEG-2), for SEG-Y Rev 0 (no extended textual header), for an empty `company` or `name` or one with a character a stanza header cannot carry (`:`, `(`, `)`, non-printable), for the `((SEG:EndText))` stanza under any spelling the reader matches (it ends the header and the writer writes it), for a `like` file whose extended header was only indexed, for more than 32767 records, and when the stanza would not read back as written. With `SegyOutputOptions.stationHeader`, also raises `ValueError` for `((SEG:Layout))` under any spelling the reader matches, since `stationHeader` writes that stanza itself and another one would replace it (the last one counts), so that the stations would not be read. Each call costs its own size: the stanzas are kept and put into the header once, at the first trace (or `finishBytes`/`close`), so thousands of them are cheap.

Raises: ValueError.

### `addTextStanza`

```nim fragment
proc addTextStanza(w: var SeismicWriter; company, name, text: string;
                   contentType = "text/plain")
```

`addStanza` for a text stanza `((company:name:contentType))` followed by `text` (ASCII; padded with blanks to whole records). The reader gives it no byte count (`isBinary` false). The same rules and refusals.

Raises: ValueError.

### `close`

```nim fragment
proc close(w: var SeismicWriter): DiagLog
```

Finishes the output: ends the SEG-D record in progress, writes the SEG-Y trailer and final counts or the SEG-2 trace pointers, and renames the temporary file to the output path. Returns the writer's diagnostics: warnings only, since every failure raises and discards the output (`ValueError` for an incomplete SEG-D record, a SEG-D file from keys with no traces, `SegFormatError` for output the writer refuses, e.g. a SEG-2 file without traces, `IOError` when the last bytes cannot be written or the file cannot be moved into place). Raises `ValueError` when already closed, or for a writer of bytes (`finishBytes` finishes that one).

Raises: ValueError, CatchableError, IOError.

### `finishBytes`

```nim fragment
proc finishBytes(w: var SeismicWriter; log: var DiagLog): seq[byte]
```

Finishes a writer made by `openSeismicWriterBytes` and returns the bytes of the file, moved out of the writer (no copy). Does what `close` does except the move into place: ends the SEG-D record in progress, writes the SEG-Y trailer, and patches the counts known at the end into the buffer as a file is patched, so the bytes equal what the file writer writes for the same traces. The writer's diagnostics (warnings only, see `close`) are added to `log`. Raises as `close` does (`ValueError` for an incomplete SEG-D record or a SEG-D file with no traces, `SegFormatError`), and `ValueError` for a writer opened on a path or already finished; a raise discards the output.

Raises: ValueError, CatchableError.

### `finishBytes`

```nim fragment
proc finishBytes(w: var SeismicWriter): seq[byte]
```

`finishBytes(w, log)` without the diagnostics: they are warnings only (values that had no slot in the headers), which this drops.

Raises: ValueError, CatchableError.

## parseSEG/model/writeoptions

What a caller tells a writer (`openSeismicWriter`, `startSubset`, `writeTrace`): the options of a file not modelled on an input, the header fields to change, and a trace's channel type and orientation.

### `HeaderOverride`

```nim fragment
HeaderOverride = object
  name*: string ## `trace.<field>` or `ext1.<field>`, with the field names of the
                ## header types (as `HeaderEditor.setTraceField`); SEG-2:
                ## `trace.<KEYWORD>`, a trace string. SEG-D: `vendor.<field>`, a field
                ## of a vendor header map in the trace's extension blocks (see
                ## `useVendorMaps`); an integer value (`fvInt`) is passed exactly.
                ## The binary file header of a SEG-Y output (`SegyOutputOptions.binaryOverrides`,
                ## `binaryOverrides` of the like SEG-Y writers): `binary.<field>`.
  value*: FieldValue         ## The value as stored (SEG-Y: before its scalar).
```

A header field to change in a trace written from a template trace (`writeTrace`'s `overrides`).

### `SubsetPatch`

```nim fragment
SubsetPatch = object
  fileNumber*: int64 = -1 ## The file number, 0..16777215 (-1 keeps it). It goes into General
                          ## Header #1 (BCD up to 9999, else `FFFF` and the extended number),
                          ## General Header #2 and the source headers' extended numbers, each
                          ## trace header, and, in Rev 3, the file number of the Source
                          ## Description blocks.
  time*: float64 = NaN ## The record's time, UTC POSIX seconds, 1950 to 2049 (NaN keeps it).
                                          ## General Header #1 holds whole seconds (the fraction is dropped there).
                                          ## Rev 3 General Header #3 holds the time zero to the microsecond. Each
                                          ## kept trace's Timestamp becomes `time` plus its channel set's start.
                                          ## For a Rev 3 set starting at zero, `writeTrace` raises `ValueError`
                                          ## if the input trace states its shot time before geometry write-back.
                                          ## The error names the trace. No bytes of the record are written.
                                          ## Rev 3 traces that keep the Timestamp made from `time` must belong to
                                          ## one shot: `writeTrace` compares each input Timestamp, minus its channel
                                          ## set's start, with that of the first such trace of the record, and
                                          ## raises `ValueError` naming both traces and the difference in
                                          ## microseconds. No bytes of the record are written. To give traces of
                                          ## several segments one record time, override `timestamp.timeZeroOfData`
                                          ## in the `writeTrace` of each: such a trace is not compared, nor is one
                                          ## without a Timestamp.
                                          ## A Rev 3 record in relative time (General Header #3, `relativeTimeMode`
                                          ## 1) takes no new time: the first `writeTrace` of the subset raises
                                          ## `ValueError` naming the record, and leaves no record.
                                          ## The first timing word and other block times stay as stored. Override
                                          ## a nonzero first timing word if sample zero should match the Timestamp.
  headers*: seq[HeaderOverride] ## Record header fields by name, applied before `fileNumber` and `time`:
                                ## `gh1.<field>` (not the file number or the time fields `year`, `julianDay`,
                                ## `hour`, `minute`, `second`: use `fileNumber` and `time`) and, in Rev 2,
                                ## `gh3.<field>`, `gh4.<field>`, ... (the source headers), with the field
                                ## names `recordField` uses. Fields that size the file are refused.
```

What a subset record (`startSubset`) changes of its source record's identity; the defaults keep the source's.

### `SegyOutputOptions`

```nim fragment
SegyOutputOptions = object
  revision*: SegyRevision = (major: 2'u8, minor: 1'u8) ## Defaults to Rev 2.1. For sharing, set `SegyRevision(major: 1)`. See
                                                       ## reader compatibility in docs/support.md.
  byteOrder*: ByteOrder = boBig ## Little-endian and pair-swapped need Rev 2.
  format*: SegyTargetFormat = st5 ## The sample format; `stKeep` means 5 (IEEE float32).
  textEncoding*: TextEncoding = teEbcdic
  text*: seq[string] ## Textual header lines, cards 1-38 (longer ones are cut to the card,
                     ## characters outside ASCII 32-126 become spaces). Empty: one card
                     ## naming the writer. Cards 39 and 40 are the revision and
                     ## `END TEXTUAL HEADER`. Ignored when `fullText` is set.
  fullText*: seq[string] ## The whole textual header: up to 40 lines of up to 80 characters,
                         ## written exactly as given and padded with spaces. No card prefix is
                         ## added. Non-empty replaces `text`. Empty means unset.
  fixCards*: bool = true ## With a non-empty `fullText`, true (the default) sets cards 39 and 40
                         ## to the standard revision and end-marker strings for `revision`.
                         ## False writes `fullText` untouched. Ignored when `fullText` is empty.
  traceSorting*: int16 = 0   ## Binary 3229-3230: 1 as recorded, 2 CDP ensembles, 4 stack, ...
  measurementSystem*: int16 = 0 ## Binary 3255-3256: 1 metres, 2 feet, 0 unknown.
  binaryOverrides*: seq[HeaderOverride] ## Further binary file header fields by name, `binary.<field>` (see
                                        ## `HeaderOverride`; e.g. `binary.jobId`, `binary.sweepLength`), applied after
                                        ## `traceSorting` and `measurementSystem` (which they replace) and written
                                        ## exactly. Refused (`ValueError`, before any file is created): fields that size
                                        ## the file or that the writer sets from the data or the revision, an unknown
                                        ## field, a value outside the field's range and a field the revision lacks.
  stationHeader*: bool = false ## Writes stations, sensor type and component in the `PSEGD001` trace
                               ## extension, with a `((SEG:Layout))` stanza describing the fields.
                               ## `traceKeys` then reads back the source and receiver line, point and index.
                               ## Switch it on when the traces come from SEG-D (or keys with lines and
                               ## points) and the file is to be joined to survey files again, or its
                               ## stations read back.
                               ## Raises `ValueError` when opened below Rev 2 or when a second Layout
                               ## stanza is added with `addStanza` or `addTextStanza`.
```

A SEG-Y file not modelled on an input (`openSeismicWriter(path, opts)`). The defaults give Rev 2.1, big-endian, IEEE float32 samples and an EBCDIC textual header.

### `SegdChannelType`

```nim fragment
SegdChannelType = enum
  sctUnused = 0, sctSeismic = 16, sctEm = 17, sctTimeBreak = 32,
  sctClockTimeBreak = 33, sctFieldTimeBreak = 34, sctUpHole = 48,
  sctWaterBreak = 64, sctTimeCounter = 80, sctExternalData = 96,
  sctAcousticRange = 97, sctAcousticRefMeasured = 98,
  sctAcousticRefNominal = 99, sctOther = 112, sctSignatureUnfiltered = 128,
  sctSignatureFiltered = 144, sctSourceSigUnfiltered = 145,
  sctSourceSigFiltered = 146, sctSourceSigEstimated = 147,
  sctSourceSigMeasured = 148, sctSourceBasePlate = 149, sctSourceRefSweep = 150,
  sctSourceOther = 151, sctSourceRefPilot = 152, sctSourceMass = 153,
  sctSourceExcitation = 154, sctSourceValve = 155, sctSourceOverload = 156,
  sctAuxDataTrailer = 160, sctTrueRefSweep = 176, sctRadioRefSweep = 177,
  sctRadioSimilarity = 178, sctWirelineRefSweep = 179, sctDepth = 192,
  sctWind = 193, sctCurrent = 194, sctVoltage = 195, sctVelocity = 196,
  sctAcceleration = 197, sctPressure = 198, sctTension = 199, sctTilt = 200,
  sctAngle = 201, sctCalibration = 240
```

A Rev 3 channel type (channel set descriptor byte 4). The codes are those `channelType` reads (`docs/spec/segd_rev3_0_b.md` §4.12); none are invented. Seismic (0x10) and electromagnetic (0x11) read back as live or dead; every other code reads back as auxiliary. `TraceKeys` has no channel-type field, so `writeTrace` takes one (`sctSeismic` when omitted).

### `SegdOutputOptions`

```nim fragment
SegdOutputOptions = object
  revision*: SegdRevision = (major: 3'u8, minor: 0'u8) ## 3.0 or 3.1. The little-endian formats (9036, 9038, 9058, 9080) need 3.1.
  format*: SegdSampleFormat = sd8058 ## Sample format of every trace. `sd8058` is IEEE float32, bit-exact
                                     ## for float32 samples. Also 8036, 8038, 8048, 8080 (IEEE float64), the
                                     ## Rev 3.1 little-endian twins, and the quantizing formats 8015, 8022,
                                     ## 8024, 8042 and 8044.
  sampleIntervalUs*: float64 ## Sample interval in µs, a whole number, written into every channel set.
  numSamples*: int           ## Samples of every trace. A channel set has this one count.
  units*: CoordinateUnits = cuMeters ## Metres or feet. With an empty `crsText`, written as a P1/11 axis
                                     ## record, which `summary.coordinateUnits` reads. Coordinates are not
                                     ## rescaled.
  crsText*: string ## CRS text written in 0x55 blocks, as the reader concatenates them (a
                   ## Location Data stanza or P1/11 records). Empty: a P1/11 fragment
                   ## naming `units`, or none when `units` is unknown.
  time*: float64 = NaN ## Fallback recording time, UTC POSIX seconds, for a record whose first
                                          ## trace has no `keys.time`. NaN (the default) means not set. The writer
                                          ## never invents a time.
  receiverGather*: bool = false ## When true, each record is one receiver and each trace carries its own
                                ## source (a receiver gather). When false (the default), each record is
                                ## one source. Not inferred from the traces. The file keeps
                                ## write order; sort by source line then source point before writing.
```

A SEG-D Rev 3 file not modelled on an input (`openSeismicWriter(path, opts)`), for traces built from `TraceKeys`.

### `TraceOrientation`

```nim fragment
TraceOrientation = object
  rotationX*, rotationY*, rotationZ*: float32
  referenceOrientation*: float32 ## Rotation about Z so that X points to true north. 0 when unknown.
  orientationType*: uint8 ## Spec §4.19: 0 unknown, 1 true north, 2 cable direction, 3 sensor
                          ## housing, 4 survey, 5 magnetic north, 9 other.
  refOrientationValid*: bool ## Byte 26: the reference orientation is valid.
  rotationApplied*: bool     ## Byte 27: bytes 1-12 are already applied to the samples.
  rotationNorthApplied*: bool ## Byte 28: already rotated to true north. The spec requires
                              ## `rotationApplied` as well.
  time*: float64 = NaN ## UTC POSIX seconds the rotation applies to. NaN (the default) writes
                                          ## the trace's shot time.
```

Attitude of one trace, written as a SEG-D Rev 3 Orientation header (0x60, `SegdOrientation`). Rotations are radians, about X, Y and Z (X inline, Y crossline, Z positive down).

### `headerOverride`

```nim fragment
func headerOverride(name: string; value: FieldValue): HeaderOverride
```

A `HeaderOverride` of field `name`.

Raises nothing.

### `headerOverride`

```nim fragment
func headerOverride(name: string; value: SomeNumber | string): HeaderOverride
```

A `HeaderOverride` of field `name` with a plain number or text.

### `initTraceOrientation`

```nim fragment
func initTraceOrientation(rotationX, rotationY, rotationZ: float32;
                          referenceOrientation: float32 = 0.0;
                          orientationType: uint8 = 0;
                          refOrientationValid = false; rotationApplied = false;
                          rotationNorthApplied = false; time = NaN): TraceOrientation
```

An orientation to pass to `writeTrace`. `time` of NaN uses the trace's shot time.

Raises nothing.

## parseSEG/seg2/headers

SEG-2 header model (spec note `seg2.md` §2-§4): the File Descriptor Block (`Seg2File`), the Trace Descriptor Blocks (`Seg2Trace`) and their keyword strings, with typed getters for the standard keywords.

Byte positions in this module are 0-based, as the SEG-2 paper numbers them, and every binary field is in the file's byte order: the File Descriptor Block ID `0x3A55` reads `55 3A` in a little-endian (PC) file and `3A 55` in a big-endian one.

Strings are kept verbatim and in file order (`Seg2String`: keyword as written, value with the terminators stripped), so vendor keywords, mixed-case keywords and unsorted lists survive. Lookups match keywords case-insensitively and take the first match; `[]=` sets a value (the first match, else a new string at the end) and `formatNumber` writes numbers as the standard spells them.

`Seg2FileFixed` and `Seg2TraceFixed` describe the fixed parts as layout types, for named header fields (`model/headerfields`).

### `Seg2FileBlockId`

```nim fragment
Seg2FileBlockId = 0x3A55'u16
```

File Descriptor Block ID, in file byte order.

### `Seg2TraceBlockId`

```nim fragment
Seg2TraceBlockId = 0x4422'u16
```

Trace Descriptor Block ID, in file byte order.

### `Seg2FixedSize`

```nim fragment
Seg2FixedSize = 32
```

Bytes of the fixed part of either descriptor block.

### `Seg2MaxTraces`

```nim fragment
Seg2MaxTraces = 16383
```

Largest trace count the standard allows.

### `Seg2String`

```nim fragment
Seg2String = object
  key*: string               ## The keyword as written (uppercase per the spec; case kept).
  value*: string             ## The text after the keyword's separator, terminators stripped.
```

One keyword string of a descriptor block.

### `Seg2File`

```nim fragment
Seg2File = object
  order*: ByteOrder          ## From the block ID: `boLittle` or `boBig`.
  revision*: uint16          ## Bytes 2-3; 1 for the 1990 standard.
  pointerBytes*: uint16      ## Bytes 4-5 (M): size of the Trace Pointer Subblock.
  traceCount*: uint16        ## Bytes 6-7 (N) as written; `pointers` may hold fewer.
  stringTerm*: string        ## Bytes 8-10: the String Terminator (1 or 2 chars).
  lineTerm*: string          ## Bytes 11-13: the Line Terminator inside NOTE (1 or 2 chars).
  pointers*: seq[uint32]     ## File offsets of the Trace Descriptor Blocks, in pointer order.
  strings*: seq[Seg2String]  ## The file strings, in file order.
```

The File Descriptor Block: fixed part, trace pointers and file strings.

### `Seg2Trace`

```nim fragment
Seg2Trace = object
  offset*: int64             ## File offset of the block (its trace pointer).
  valid*: bool ## The block lies in the file and has the `0x4422` ID. An invalid trace
               ## is still indexed (so trace numbers match the pointers) but not decoded.
  blockSize*: uint16         ## Bytes 2-3: the whole block, strings and padding included.
  dataSize*: uint32          ## Bytes 4-7: the Data Block's size in bytes.
  numSamples*: uint32        ## Bytes 8-11, as written.
  formatCode*: uint8         ## Byte 12: the sample format code.
  strings*: seq[Seg2String]  ## The trace strings, in file order.
```

One Trace Descriptor Block (its Data Block follows it).

### `Seg2Header`

```nim fragment
Seg2Header = Seg2File | Seg2Trace
```

Either descriptor block (both hold strings).

### `Seg2FileFixed`

```nim fragment
Seg2FileFixed = object
  blockId* {.at: 0.}: uint16 ## `Seg2FileBlockId`.
  revision* {.at: 2.}: uint16 ## 1 for the 1990 standard.
  pointerBytes* {.at: 4.}: uint16 ## Size of the Trace Pointer Subblock (M).
  traceCount* {.at: 6.}: uint16 ## Number of traces (N).
  stringTermLength* {.at: 8.}: uint8 ## 1 or 2.
  stringTerm* {.at: 9.}: array[2, char] ## The String Terminator.
  lineTermLength* {.at: 11.}: uint8 ## 1 or 2.
  lineTerm* {.at: 12.}: array[2, char] ## The Line Terminator inside NOTE.
```

The fixed part of the File Descriptor Block as a layout (0-based bytes): the named fields `file.<field>`.

### `Seg2TraceFixed`

```nim fragment
Seg2TraceFixed = object
  blockId* {.at: 0.}: uint16 ## `Seg2TraceBlockId`.
  blockSize* {.at: 2.}: uint16 ## Bytes of the whole descriptor block.
  dataSize* {.at: 4.}: uint32 ## Bytes of the Data Block.
  numSamples* {.at: 8.}: uint32 ## Samples in the Data Block.
  formatCode* {.at: 12.}: uint8 ## Sample format code (1-5).
```

The fixed part of a Trace Descriptor Block as a layout (0-based bytes): the named fields `trace.<field>`.

### `Seg2Location`

```nim fragment
Seg2Location = object
  x*, y*, z*: float64 ## A one-value location (x along the line) has y = 0 and z = NaN; z is
                      ## relative to `DATUM`.
  values*: int               ## How many coordinates were given (1 to 3).
```

A `SOURCE_LOCATION` / `RECEIVER_LOCATION` value, in the file's `UNITS`.

### `Seg2TraceSort`

```nim fragment
Seg2TraceSort = enum
  tsAsAcquired = "AS_ACQUIRED", tsCdpGather = "CDP_GATHER",
  tsCdpStack = "CDP_STACK", tsCommonOffset = "COMMON_OFFSET",
  tsCommonReceiver = "COMMON_RECEIVER", tsCommonSource = "COMMON_SOURCE"
```

The file's `TRACE_SORT`.

### `Seg2Units`

```nim fragment
Seg2Units = enum
  unFeet = "FEET", unMeters = "METERS", unInches = "INCHES",
  unCentimeters = "CENTIMETERS", unNone = "NONE"
```

The file's `UNITS` (linear units of every coordinate).

### `Seg2TraceType`

```nim fragment
Seg2TraceType = enum
  ttSeismicData = "SEISMIC_DATA", ttDead = "DEAD", ttTestData = "TEST_DATA",
  ttUphole = "UPHOLE", ttRadarData = "RADAR_DATA"
```

A trace's `TRACE_TYPE`.

### `initSeg2File`

```nim fragment
func initSeg2File(order = boLittle): Seg2File
```

An empty File Descriptor Block for writing: revision 1, `order` (PC files are little-endian), NUL as String Terminator and CR LF as Line Terminator (the standard's usual choices). Set `traceCount` (or `pointerBytes`) to size the trace pointers before writing.

Raises nothing.

### `seg2Order`

```nim fragment
func seg2Order(b: openArray[byte]): Option[ByteOrder]
```

The byte order the first two bytes declare (`55 3A` little-endian, `3A 55` big-endian); none when they are not a SEG-2 block ID.

Raises nothing.

### `isSeg2`

```nim fragment
func isSeg2(head: openArray[byte]): bool
```

Guesses whether `head` (the first bytes of a stream; 32 suffice, more let the first trace's block ID be checked) is SEG-2: the File Descriptor Block ID, then either the Trace Descriptor Block ID at the first trace pointer, or (when that pointer lies past `head` or is damaged) a plausible fixed part: M a non-zero multiple of 4, 1 <= N <= M/4 and terminator lengths of 1 or 2.

Raises nothing.

### `toSeg2String`

```nim fragment
func toSeg2String(text: string): Seg2String
```

Splits the text of one string entry (terminators already stripped) into keyword and value: the keyword runs to the first space or tab, the value starts after the following spaces and tabs. Trailing spaces, tabs and NULs are dropped from the value.

Raises nothing.

### `find`

```nim fragment
func find(s: openArray[Seg2String]; key: string): int
```

The index of the first string with keyword `key` (case-insensitive), -1 if none.

Raises nothing.

### `value`

```nim fragment
func value(h: Seg2Header; key: string): Option[string]
```

The value of keyword `key` (case-insensitive, first match); none when the block has no such string.

### `contains`

```nim fragment
func contains(h: Seg2Header; key: string): bool
```

The block has a string with keyword `key` (case-insensitive).

### `[]=`

```nim fragment
proc `[]=`(h: var Seg2Header; key, value: string)
```

Sets keyword `key`'s value: the first string with that keyword (case-insensitive) gets `value`, else a string is appended (the writer keeps the order; `sortStrings` puts it where the standard wants it).

### `sortStrings`

```nim fragment
proc sortStrings(s: var seq[Seg2String])
```

Orders a string list as the standard wants: by keyword, `NOTE` last. The sort is stable, so repeated keywords keep their order.

Raises nothing.

### `formatNumber`

```nim fragment
func formatNumber(x: float64): string
```

`x` as a SEG-2 decimal number: an integer without a point when `x` is integral (below 1e15), else the shortest text that reads back exactly, with an `E` exponent (`0.001`, `1.5E-30`). NaN and infinities have no SEG-2 spelling: the result is empty.

Raises nothing.

### `numbers`

```nim fragment
func numbers(h: Seg2Header; key: string): seq[float64]
```

The leading numeric words of keyword `key`'s value, in order (empty when the string is missing or starts with text). Brackets and a `n/N` element prefix (`[2/4] x y z`, as RECEIVER_GEOMETRY and SOURCE_GEOMETRY may write) are not numbers and stop the list.

### `number`

```nim fragment
func number(h: Seg2Header; key: string): Option[float64]
```

The first number of keyword `key`'s value; none when missing or not numeric.

### `integer`

```nim fragment
func integer(h: Seg2Header; key: string): Option[int64]
```

The first number of keyword `key`'s value when it is integral; none otherwise. Large values (station numbers past 32767) are accepted.

### `noteLines`

```nim fragment
func noteLines(h: Seg2Header; lineTerm: string): seq[string]
```

The `NOTE` string split at the Line Terminator `lineTerm` (the file's `Seg2File.lineTerm`); empty without a NOTE.

### `sampleInterval`

```nim fragment
func sampleInterval(t: Seg2Trace): Option[float64]
```

`SAMPLE_INTERVAL`: the sample period in seconds.

Raises nothing.

### `delay`

```nim fragment
func delay(t: Seg2Trace): Option[float64]
```

`DELAY`: seconds from the start pulse to the first sample.

Raises nothing.

### `channelNumber`

```nim fragment
func channelNumber(t: Seg2Trace): Option[int64]
```

`CHANNEL_NUMBER`: the recording channel.

Raises nothing.

### `receiverLocation`

```nim fragment
func receiverLocation(t: Seg2Trace): Option[Seg2Location]
```

`RECEIVER_LOCATION`: x, or x y z, in the file's `UNITS`.

Raises nothing.

### `sourceLocation`

```nim fragment
func sourceLocation(t: Seg2Trace): Option[Seg2Location]
```

`SOURCE_LOCATION`: x, or x y z, in the file's `UNITS`.

Raises nothing.

### `traceType`

```nim fragment
func traceType(t: Seg2Trace): Option[Seg2TraceType]
```

`TRACE_TYPE`; none when missing or not a standard value.

Raises nothing.

### `format`

```nim fragment
func format(t: Seg2Trace): Option[Seg2SampleFormat]
```

The sample format; none for an undefined code.

Raises nothing.

### `traceSort`

```nim fragment
func traceSort(f: Seg2File): Option[Seg2TraceSort]
```

`TRACE_SORT`; none when missing or not a standard value.

Raises nothing.

### `units`

```nim fragment
func units(f: Seg2File): Option[Seg2Units]
```

`UNITS`; none when missing or not a standard value.

Raises nothing.

### `acquisitionTime`

```nim fragment
proc acquisitionTime(f: Seg2File): Option[float64]
```

`ACQUISITION_DATE` and `ACQUISITION_TIME` as UTC seconds since 1970 (the standard gives no time zone; UTC is assumed). Day first: `dd/mm/yyyy`, `dd/mm/yy` (50-99 are 19xx) or `dd/MMM/yyyy`. Without a time, midnight. None when the date is missing or unparsable; the raw strings stay in `strings`.

Raises: ValueError.

## parseSEG/seg2/reader

SEG-2 reader (spec note `seg2.md` §2, §3, §6): parses the File Descriptor Block, the trace pointers and every Trace Descriptor Block of a SEG-2 file held in memory, and decodes Data Blocks, with every problem logged as a diagnostic.

```
var f = openSeismic("shot.dat")      # detects SEG-2, maps the file
let samples = f.readTraces(0 ..< f.len)
```

SEG-2 is a random-access disk format: the File Descriptor Block points at each trace, in any order. The procs here therefore work on the whole file as an `openArray[byte]`, normally the read-only memory map that `openSeismic` keeps (`model/traceindex`), so nothing is copied and the OS pages in only what is touched. `readSeg2` parses the file block, `traces` walks the trace blocks (headers only), `readSamples` decodes one Data Block.

Nothing here raises on format problems except `readSamples`: a damaged block is logged and kept (`Seg2Trace.valid` false), so trace numbers stay those of the pointer table.

### `dataOffset`

```nim fragment
func dataOffset(t: Seg2Trace): int64
```

File offset of the trace's Data Block (right after its descriptor).

Raises nothing.

### `sampleCount`

```nim fragment
func sampleCount(t: Seg2Trace): int
```

The samples a reader decodes: `numSamples`, bounded by what `dataSize` holds; `numSamples` for an undefined format (indexed, not decoded); 0 for an invalid block.

Raises nothing.

### `sampleCount`

```nim fragment
func sampleCount(t: Seg2Trace; fileSize: int64): int
```

`sampleCount`, at most the bytes from the Data Block to the end of a file of `fileSize` bytes (no format stores a sample in less than one): what a reader may allocate for the trace, also when `numSamples` and `dataSize` are damaged. A trace that is cut short keeps its count (and reads as truncated).

Raises nothing.

### `blockStrings`

```nim fragment
proc blockStrings(data: openArray[byte]; first, limit: int; f: Seg2File): seq[
    Seg2String]
```

The string list starting at byte `first` of `data` and ending before `limit` (a Trace Descriptor Block's strings start at its byte 32, the file strings at `32 + pointerBytes`), parsed as the reader does, without diagnostics.

Raises nothing.

### `blockStrings`

```nim fragment
proc blockStrings(data: openArray[byte]; first, limit: int; f: Seg2File;
                  spans: var seq[Slice[int]]): seq[Seg2String]
```

`blockStrings`, with `spans` set to each string entry's bytes in `data` (offset word and terminator included), one per string.

Raises nothing.

### `stringListEnd`

```nim fragment
func stringListEnd(data: openArray[byte]; first, limit: int; order: ByteOrder): int
```

Where the string list at `first` ends: past its 0 end word, rounded up to 4 bytes and bounded by `limit` (`limit` when the list is damaged).

Raises nothing.

### `fileBlockSize`

```nim fragment
func fileBlockSize(data: openArray[byte]; f: Seg2File): int
```

Bytes of the File Descriptor Block of the file `data`: fixed part, trace pointers and the padded file strings (ending at the first trace block at the latest).

Raises nothing.

### `readSeg2`

```nim fragment
proc readSeg2(data: openArray[byte]; log: var DiagLog; name = ""): Seg2File
```

Parses the File Descriptor Block at the start of `data` (the whole file): fixed part, trace pointers, file strings. Problems go to `log` (`name` is the file name in each entry); a block that is not SEG-2 or is cut off gives a fatal entry and a file without pointers. More than M/4 traces are clamped to M/4.

Raises nothing.

### `readSeg2Trace`

```nim fragment
proc readSeg2Trace(data: openArray[byte]; f: Seg2File; i: int; log: var DiagLog;
                   name = ""): Seg2Trace
```

Parses the Trace Descriptor Block of trace `i` (pointer `f.pointers[i]`) of the file `data`. A pointer outside the file, a wrong block ID or a block size that does not fit gives an error entry and a trace with `valid` false; an undefined format code gives a valid trace that is not decoded (`format` none). Raises `ValueError` for `i` outside `f.pointers`.

Raises: ValueError.

### `traces`

```nim fragment
iterator traces(data: openArray[byte]; f: Seg2File; log: var DiagLog; name = ""): Seg2Trace
```

Every trace's descriptor, in pointer order (see `readSeg2Trace`). Also checks what spans traces: string style (info, once per file), a `CHANNEL_NUMBER` in only some traces, and blocks that overlap.

Raises nothing.

### `readSamples`

```nim fragment
proc readSamples[T: Seg2SampleType](data: openArray[byte]; f: Seg2File;
                                    t: Seg2Trace; dst: var openArray[T];
                                    twosComplement = false)
```

Decodes trace `t` of the file `data` into `dst`: the first `min(t.sampleCount, dst.len)` samples, then zeros. `twosComplement` reads format-3 mantissas as two's complement. Raises `SegFormatError` for an invalid block or undefined format, and `SegTruncatedError` when the Data Block lies past the end of `data`.

## parseSEG/seg2/samples

SEG-2 sample codecs on byte buffers (spec note `seg2.md` §4.4, §5).
| Code | Format | Bytes |
| --- | --- | --- |
| 1 | 16-bit two's complement integer | 2 |
| 2 | 32-bit two's complement integer | 4 |
| 3 | 20-bit floating point (exponent word + 4 mantissa words) | 10 per 4 samples |
| 4 | IEEE single | 4 |
| 5 | IEEE double | 8 |
Every 16, 32 and 64-bit unit is stored in the file's byte order (set by the File Descriptor Block ID). Format 3 is SEG-2's own variant of SEG-D 8015: the exponent of sample k of a group is bits 4k..4k+3 of the first word (sample 1 in the low nibble of the low byte), and each mantissa word is a 15-bit one's complement *integer* with a sign bit, so a value is `mantissa * 2^exponent` (at most 32767 * 2^15). No format-3 sample file exists yet; `twosComplement` reads the mantissas as two's complement, for writers that use it. `encodeSamples` is the inverse. This module has no Arraymancer dependency.

### `Seg2SampleFormat`

```nim fragment
Seg2SampleFormat = enum
  s2Int16 = 1,              ## 16-bit two's complement integer.
  s2Int32 = 2,              ## 32-bit two's complement integer.
  s2Float20 = 3,            ## 20-bit floating point: 4 samples in 10 bytes.
  s2Float32 = 4,            ## IEEE single.
  s2Float64 = 5              ## IEEE double.
```

A SEG-2 sample format, by its code (Trace Descriptor Block byte 12).

### `Seg2SampleType`

```nim fragment
Seg2SampleType = float32 | float64
```

Sample types the codecs decode into.

### `toSeg2Format`

```nim fragment
func toSeg2Format(code: int): Option[Seg2SampleFormat]
```

The sample format of a format code; none for codes outside 1..5.

Raises nothing.

### `dataBytes`

```nim fragment
func dataBytes(f: Seg2SampleFormat; samples: int): int
```

Bytes holding `samples` samples (without the Data Block's padding to a multiple of 4). Format 3 packs 4 samples in 10 bytes; a count that is not a multiple of 4 (spec-invalid) is rounded up to whole groups.

Raises nothing.

### `samplesIn`

```nim fragment
func samplesIn(f: Seg2SampleFormat; bytes: int): int
```

How many whole samples (format 3: whole groups of 4) `bytes` bytes hold.

Raises nothing.

### `prefersFloat64`

```nim fragment
func prefersFloat64(f: Seg2SampleFormat): bool
```

True when float32 cannot hold the format's values without losing precision: IEEE double.

Raises nothing.

### `decodeSamples`

```nim fragment
proc decodeSamples[T: Seg2SampleType](f: Seg2SampleFormat; src: openArray[byte];
                                      dst: var openArray[T]; order: ByteOrder;
                                      twosComplement = false)
```

Decodes `dst.len` samples of format `f`, stored in `order`, from the start of `src`. `twosComplement` reads format-3 mantissas as two's complement instead of the spec's one's complement. Raises `SegTruncatedError` if `src` is shorter than `dataBytes(f, dst.len)`.

### `encodeSamples`

```nim fragment
proc encodeSamples[T: Seg2SampleType](f: Seg2SampleFormat; src: openArray[T];
                                      dst: var openArray[byte];
                                      order: ByteOrder; twosComplement = false)
```

Encodes `src` as format `f`, stored in `order`, into the start of `dst` (at least `dataBytes(f, src.len)` bytes). Integer formats round to nearest; format 3 picks per sample the smallest exponent that holds the rounded mantissa (so integers up to 32767 are exact), with one's complement mantissas unless `twosComplement`, and zero-fills a last partial group. Raises `SegFormatError` for a value the format cannot hold (NaN or out of range in an integer format or format 3) and `ValueError` when `dst` is too short.

## parseSEG/seg2/writer

SEG-2 writer (spec note `seg2.md` §2, §3, §6.4): streams a File Descriptor Block and one Trace Descriptor Block plus Data Block per trace to a disk file, then fills in the trace pointers.

```
var fdb = initSeg2File()
fdb.traceCount = 24          # sizes the Trace Pointer Subblock
fdb["UNITS"] = "METERS"
var w = openSeg2Writer("shot.dat", fdb)
var t = Seg2Trace(formatCode: 4)
t["SAMPLE_INTERVAL"] = formatNumber(0.00025)
w.writeTrace(t, samples)     # floats, encoded in the trace's format
w.close()                    # writes N and the pointers
```

`abandon` closes a writer whose output is to be thrown away.

Layout (the same bytes a reader of this module's output writes back, so a file read and rewritten is byte-identical):

- the fixed parts are written from `Seg2File` / `Seg2Trace` (order, revision, terminators, sizes, format code); reserved bytes are 0;

- the Trace Pointer Subblock has M = `max(pointerBytes, 4 * traceCount)` bytes, rounded up to 4; unused pointers are 0;

- each string is `KEYWORD value` (one space; the keyword alone when the value is empty), then the String Terminator; its offset word is the entry's length, these 2 bytes included; the list ends with a 0 word and is zero-padded to 4 bytes;

- traces follow each other in the order written, each Data Block zero-padded to 4 bytes.

Strings keep the order given (`sortStrings` gives the standard's order).

Validation: output a reader would misread or the standard forbids (a keyword with blanks or a value holding the String Terminator, a block or entry too large for its 16-bit size, an undefined format code, too many traces) is refused with `SegFormatError` unless `lenient`; then it is logged as a warning and written as asked. Caller errors (more traces than the pointer subblock holds, too few sample bytes) raise `ValueError`.

### `Seg2WriteOptions`

```nim fragment
Seg2WriteOptions = object
  lenient*: bool             ## Log problems instead of refusing to write.
```

Options of `openSeg2Writer`.

### `Seg2Writer`

```nim fragment
Seg2Writer = object
```

Move-only writer state created by `openSeg2Writer`. A live writer must end in `close` or `abandon`. A file it wrote, read and written back, is byte-identical; other writers' files may differ in padding and pointer layout.

### `log`

```nim fragment
func log(w: Seg2Writer): lent DiagLog
```

The problems logged so far (warnings, unless a write was refused).

Raises nothing.

### `len`

```nim fragment
func len(w: Seg2Writer): int
```

Traces written so far.

Raises nothing.

### `openSeg2Writer`

```nim fragment
proc openSeg2Writer(path: string; f: Seg2File; opts = Seg2WriteOptions()): Seg2Writer
```

Creates `path` and writes the File Descriptor Block of `f`: its order, revision, terminators and strings, and a Trace Pointer Subblock of `max(f.pointerBytes, 4 * f.traceCount)` bytes (rounded up to 4), which bounds the traces the file can take. `f.pointers` is ignored: `close` writes the real ones. Raises `ValueError` when that size is 0 or above 65532, `IOError` when `path` cannot be written, and `SegFormatError` for a block the standard forbids (unless `opts.lenient`).

Raises: ValueError, SegFormatError, IOError, IOError.

### `writeTrace`

```nim fragment
proc writeTrace(w: var Seg2Writer; t: Seg2Trace; data: openArray[byte])
```

Writes trace `t` with `data` as its Data Block (padded to 4 bytes): its strings, `formatCode` and `numSamples` are written as they are; `offset`, `blockSize` and `dataSize` follow from the layout. Raises `ValueError` when the file is full or, for a defined format, `data` is shorter than `numSamples` samples; `IOError` on a write failure; `SegFormatError` for a block the standard forbids (unless lenient). A refused trace leaves the writer usable. After a write failure it is failed for good: every later `writeTrace` raises `IOError`.

Raises: IOError, ValueError, SegFormatError.

### `writeTrace`

```nim fragment
proc writeTrace[T: Seg2SampleType](w: var Seg2Writer; t: Seg2Trace;
                                   samples: openArray[T]; twosComplement = false)
```

Writes trace `t` with `samples` encoded in its format (`numSamples` is `samples.len`; `twosComplement` writes format-3 mantissas as two's complement). Raises `SegFormatError` for a value the format cannot hold or an undefined format code, otherwise like the raw `writeTrace`.

### `abandon`

```nim fragment
proc abandon(w: var Seg2Writer)
```

Closes the file as it is, without the trace count and pointers: for output that is being discarded (the caller removes the file). Does nothing on a closed writer.

Raises nothing.

### `close`

```nim fragment
proc close(w: var Seg2Writer)
```

Writes the trace count and pointers into the File Descriptor Block and closes the file. The file is closed even when that fails: `IOError`, also when the last bytes did not reach the file (a full disk). A file without traces is refused (`SegFormatError`) unless lenient. After a failed `writeTrace` write, closes the file without the count and pointers and raises `IOError`. Does nothing on a closed writer.

Raises: IOError, CatchableError.

## parseSEG/segd/blocks

The codec shared by every typed SEG-D header block: the Rev 1/2 blocks of `headers` and the Rev 3 blocks of `rev3` (both re-exported).

A decoded block keeps the bytes it was decoded from (`raw`), and `encode` re-encodes only the fields whose values changed, so an unedited block is reproduced byte for byte.

### `SegdBlock`

```nim fragment
SegdBlock = SegdHeaderBlock | SegdRev3Block
```

Every typed SEG-D block, of any revision.

### `decodeBlock`

```nim fragment
func decodeBlock[T: SegdBlock](b: openArray[byte]): T
```

Decodes a block of type `T` from the start of `b` and keeps its bytes.

### `encode`

```nim fragment
proc encode[T: SegdBlock](h: T; b: var openArray[byte])
```

Writes `h` to the start of `b`: its raw bytes, with every changed field re-encoded. Raises `SegFormatError` for a value a field cannot hold.

### `encoded`

```nim fragment
proc encoded[T: SegdBlock](h: T): typeof(h.raw)
```

The block's bytes as `encode` writes them.

### `invalidBcdFields`

```nim fragment
func invalidBcdFields[T: SegdBlock](h: T): seq[string]
```

Names of BCD fields holding a non-decimal nibble.

## parseSEG/segd/demux

Demultiplexed copies of SEG-D streams with multiplexed records (Rev 0 and Rev 1 format codes 0015 ... 0058).

`demultiplexSegd` reads a stream with the reader, which demultiplexes multiplexed records as it reads them (`segd/reader`, `segd/mux`), and writes it as a demultiplexed SEG-D stream that any SEG-D reader can index: every header is kept, except that a multiplexed record's format code becomes the demultiplexed twin (0015 → 8015, ...) and its multiplexed fields (GH#1 bytes per scan, S/B, S/BX) become 0. `openSeismic` uses it for multiplexed files (a temporary copy); the original is never changed.

The trace length of a demultiplexed Rev 0-2 trace without extensions comes from its channel set window, `(end − start) / sample interval`. When the scans give another length (the spec leaves open whether the window's end is inclusive), the copy's traces of that channel set carry a Trace Header Extension #1 with the sample count, and its descriptor announces it (an info diagnostic says which).

### `demultiplexedRecord`

```nim fragment
func demultiplexedRecord(rec: SegdRecord): SegdRecord
```

The headers of `rec` as a demultiplexed record: GH#1's format code is the demultiplexed twin and its bytes per scan, S/B and S/BX are 0. `rec` itself when it is not multiplexed.

Raises nothing.

### `demultiplexSegd`

```nim fragment
proc demultiplexSegd(src: RecordSource; sink: RecordSink;
                     twosComplement8015 = false): DiagLog
```

Copies the SEG-D stream at the current position of `src` to `sink`, demultiplexing its multiplexed records (see the module docs); demultiplexed records are copied unchanged. A multiplexed record is held in memory while it is copied. Returns the reader's diagnostics, then the copy's: a record the writer refuses (as it would refuse to write it from memory) ends the copy with a fatal entry, and the copy lacks every record from there on. `twosComplement8015` reads 0015 words as two's complement (the copy then needs the same option for 8015).

Raises: ValueError, SegFormatError, CatchableError, IOError.

### `demultiplexSegd`

```nim fragment
proc demultiplexSegd(srcPath, dstPath: string; twosComplement8015 = false): DiagLog
```

Writes a demultiplexed copy of the SEG-D disk file `srcPath` to `dstPath` (see above). Raises `IOError`/`OSError` if either file cannot be opened. A failure closing the output is logged after any write error.

Raises:  IOError, IOError, ValueError, SegFormatError, CatchableError, IOError.

## parseSEG/segd/headers

SEG-D Rev 1 / 2.x header blocks (spec notes `segd_rev2_0.md` §3, `segd_rev2_1.md`): General Headers #1, #2 and #N, Channel Set Descriptor, Demux Trace Header, Trace Header Extension #1.

Each block keeps the bytes it was decoded from (`raw`) and `encode` writes only the fields whose values changed, so an unedited block is reproduced byte for byte, including undefined bytes, invalid BCD and the extended copies that real files fill in. Field byte numbers follow the spec (1-based within the block). BCD fields hold `BcdAllF` (-1) for an all-`F` sentinel and `BcdInvalid` (-2) for a non-decimal nibble.

### `SegdBlockSize`

```nim fragment
SegdBlockSize = 32
```

Bytes in a general header, CSD, extension or trailer block.

### `SegdTraceHeaderSize`

```nim fragment
SegdTraceHeaderSize = 20
```

Bytes in a demux trace header.

### `SegdGeneralHeader1`

```nim fragment
SegdGeneralHeader1 = object
  fileNumber* {.bcdAt(1, 4).}: int ## 0-9999; `BcdAllF`: see GH#2 extFileNumber.
  formatCode* {.bcdAt(3, 4).}: int ## e.g. 8058.
  generalConstants* {.at: 5.}: array[6, byte] ## K1-K12 (BCD, raw).
  year* {.bcdAt(11, 2).}: int ## Last two digits.
  additionalGhBlocks* {.nibAt(12).}: uint8 ## General header blocks after #1 (binary).
  julianDay* {.bcdAtL(12, 3).}: int ## Day of the year, 1-366.
  hour* {.bcdAt(14, 2).}: int ## UTC (GMT in Rev 0).
  minute* {.bcdAt(15, 2).}: int
  second* {.bcdAt(16, 2).}: int
  manufacturerCode* {.bcdAt(17, 2).}: int ## Manufacturer code (spec list).
  manufacturerSerial* {.bcdAt(18, 4).}: int ## Manufacturer's serial number.
  unused20* {.at: 20.}: array[3, byte] ## "Record as zero" (Rev 2); Rev 0 multiplexed: bytes per scan, see `bytesPerScan`.
  baseScanInterval16* {.at: 23.}: uint8 ## Base scan interval in 1/16 ms.
  polarity* {.nibAt(24).}: uint8 ## 0 untested, 1 zero, 2-8 45° to 315° in 45° steps.
  unused24L* {.nibAtL(24).}: uint8 ## Rev 0: S/BX, see `scansPerBlock`.
  unused25* {.at: 25.}: uint8 ## Rev 0: S/B, see `scansPerBlock`.
  recordType* {.nibAt(26).}: uint8 ## 8 = normal record.
  recordLength* {.bcdAtL(26, 3).}: int ## RR.R × 1.024 s, as tenths; `BcdAllF`: see GH#2.
  scanTypesPerRecord* {.bcdAt(28, 2).}: int ## Scan types in the record.
  channelSetsPerScanType* {.bcdAt(29, 2).}: int ## `BcdAllF`: see GH#2.
  skewBlocks* {.bcdAt(30, 2).}: int ## 32-byte skew blocks after each scan type's descriptors.
  extendedHeaderBlocks* {.bcdAt(31, 2).}: int ## `BcdAllF`: see GH#2.
  externalHeaderBlocks* {.bcdAt(32, 2).}: int ## `BcdAllF`: see GH#2.
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

General Header Block #1.

### `SegdGeneralHeader2`

```nim fragment
SegdGeneralHeader2 = object
  extFileNumber* {.at24(1).}: uint32 ## File number, used when GH#1's is `FFFF`.
  extChannelSetsPerScanType* {.at: 4.}: uint16 ## Used when GH#1's count is `FF`.
  extExtendedHeaderBlocks* {.at: 6.}: uint16 ## Used when GH#1's count is `FF`.
  extExternalHeaderBlocks* {.at: 8.}: uint16 ## Used when GH#1's count is `FF`.
  undef10* {.at: 10.}: uint8 ## Undefined; kept as read.
  revisionMajor* {.at: 11.}: uint8 ## SEG-D major revision. Rev 1 states one 16-bit number in bytes 11-12, so
                                   ## its `00 01` reads as 0 here and 1 in `revisionMinor`; `SegdRecord.revision`
                                   ## is 1.0 for it.
  revisionMinor* {.at: 12.}: uint8 ## Rev 2.0: binary fraction; 2.1: minor number.
  generalTrailerBlocks* {.at: 13.}: uint16 ## General trailer blocks after the last trace.
  extRecordLength* {.at24(15).}: uint32 ## ms; used when GH#1 recordLength is `FFF`.
  undef18* {.at: 18.}: uint8
  blockNumber* {.at: 19.}: uint8 ## 2.
  undef20* {.at: 20.}: uint8
  lineSequenceNumber* {.at: 21.}: uint16 ## Rev 2.1; undefined (kept raw) in 2.0.
  undef23* {.at: 23.}: array[10, byte]
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

General Header Block #2 (Rev 1 and later).

### `SegdGeneralHeaderN`

```nim fragment
SegdGeneralHeaderN = object
  extFileNumber* {.at24(1).}: uint32 ## File number of the source event.
  sourceLineNumber* {.fix40(4).}: float64
  sourcePointNumber* {.fix40(9).}: float64
  sourcePointIndex* {.at: 14.}: uint8 ## From 1, one more at each move of the source; 0 = not recorded.
  phaseControl* {.at: 15.}: uint8 ## 0 none, 1 baseplate accel., 2 reaction mass, 3 weighted sum, 4 direct force.
  vibratorType* {.at: 16.}: uint8 ## 0 not recorded, 1 P wave, 2 shear wave, 3 marine.
  phaseAngle* {.at: 17.}: int16 ## Degrees.
  blockNumber* {.at: 19.}: uint8 ## N.
  sourceSetNumber* {.at: 20.}: uint8 ## Source set of the event.
  undef21* {.at: 21.}: array[12, byte]
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

General Header Block #N, N ≥ 3: a source position.

### `SegdChannelSetDescriptor`

```nim fragment
SegdChannelSetDescriptor = object
  scanTypeNumber* {.bcdAt(1, 2).}: int ## 1-99.
  channelSetNumber* {.bcdAt(2, 2).}: int ## `BcdAllF`: see extChannelSetNumber.
  startTime* {.at: 3.}: uint16 ## × 2 ms.
  endTime* {.at: 5.}: uint16 ## × 2 ms.
  mpRaw* {.at: 7.}: array[2, byte] ## MP factor, sign-magnitude; see `mpFactor`.
  channelCount* {.bcdAt(9, 4).}: int ## 0 = unused (dummy) descriptor.
  channelType* {.nibAt(11).}: uint8 ## 1 = seis, 9 = signature filtered, ...
  zero11L* {.nibAtL(11).}: uint8
  subscanExponent* {.bcdAt(12, 1).}: int ## Sample interval = BSI / 2^this.
  gainControl* {.nibAtL(12).}: uint8
  aliasFilterFreq* {.bcdAt(13, 4).}: int ## Hz.
  zero15H* {.nibAt(15).}: uint8
  aliasFilterSlope* {.bcdAtL(15, 3).}: int ## dB/octave.
  lowCutFreq* {.bcdAt(17, 4).}: int ## Hz.
  zero19H* {.nibAt(19).}: uint8
  lowCutSlope* {.bcdAtL(19, 3).}: int ## dB/octave.
  notch1Freq* {.bcdAt(21, 4).}: int ## Tenths of Hz.
  notch2Freq* {.bcdAt(23, 4).}: int
  notch3Freq* {.bcdAt(25, 4).}: int
  extChannelSetNumber* {.at: 27.}: uint16 ## The full channel set number; used when byte 2 is `FF`.
  extendedHeaderFlag* {.nibAt(29).}: uint8 ## 1 = the extended header says more about this set.
  traceHeaderExtensions* {.nibAtL(29).}: uint8 ## 0-15 per trace of this set.
  verticalStack* {.at: 30.}: uint8 ## 0 = data intentionally zeroed, 1 = no stack, n = stack order.
  streamerNumber* {.at: 31.}: uint8 ## Starboard-most = 1; 0 = not recorded.
  arrayForming* {.at: 32.}: uint8 ## 0x01 none, 0x0N = N groups summed, 0x1N = N groups weighted.
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Channel Set Descriptor (one per channel set and scan type).

### `SegdTraceHeader`

```nim fragment
SegdTraceHeader = object
  fileNumber* {.bcdAt(1, 4).}: int ## `BcdAllF`: see extFileNumber.
  scanTypeNumber* {.bcdAt(3, 2).}: int
  channelSetNumber* {.bcdAt(4, 2).}: int ## `BcdAllF`: see extChannelSetNumber.
  traceNumber* {.bcdAt(5, 4).}: int
  firstTimingWord* {.fix24(7).}: float64 ## ms.
  traceHeaderExtensions* {.at: 10.}: uint8 ## Trace header extension blocks that follow.
  sampleSkew* {.at: 11.}: uint8 ## /256 of the base scan interval.
  traceEdit* {.at: 12.}: uint8 ## 0 none, 1 roll-on/off zeroed, 2 zeroed, 3 edited by the recording system.
  timeBreakWindow* {.fix24(13).}: float64 ## ms.
  extChannelSetNumber* {.at: 16.}: uint16 ## The full channel set number; used when byte 4 is `FF`.
  extFileNumber* {.at24(18).}: uint32 ## File number, used when bytes 1-2 are `FFFF`.
  raw*: array[SegdTraceHeaderSize, byte] ## The header as read; `encode` rewrites only changed fields.
```

Demux Trace Header (20 bytes).

### `SegdTraceHeaderExt1`

```nim fragment
SegdTraceHeaderExt1 = object
  receiverLineNumber* {.at24(1).}: int32 ## -1 (`FFFFFF`): see extReceiverLineNumber.
  receiverPointNumber* {.at24(4).}: int32 ## -1 (`FFFFFF`): see extReceiverPointNumber.
  receiverPointIndex* {.at: 7.}: int8 ## From 1, one more at each move of the receiver.
  samplesPerTrace* {.at24(8).}: uint32 ## Samples in the trace.
  extReceiverLineNumber* {.fix40(11).}: float64 ## Used when the short line number is -1.
  extReceiverPointNumber* {.fix40(16).}: float64 ## Used when the short point number is -1.
  sensorType* {.at: 21.}: uint8 ## 1 hydrophone, 2-5 geophone, 6-9 accelerometer.
  undef22* {.at: 22.}: array[11, byte]
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Trace Header Extension #1 (Rev 1 / 2.x layout).

### `bytesPerScan`

```nim fragment
func bytesPerScan(g: SegdGeneralHeader1): int
```

Rev 0 multiplexed data: GH1 bytes 20-22, the bytes in one scan (6-digit BCD; 0 for demultiplexed data). -1 if not BCD.

Raises nothing.

### `scansPerBlock`

```nim fragment
func scansPerBlock(g: SegdGeneralHeader1): int
```

Rev 0 multiplexed data: scans per tape block, S/B × 2^S/BX (GH1 byte 25 and the low nibble of 24); 0 means gapless (one block per record).

Raises nothing.

### `segdGeneralHeader1Fields`

```nim fragment
segdGeneralHeader1Fields = [(name: "fileNumber", specByte: 1, size: 0,
                             kind: fkBcd, firstNibble: 0, nibbles: 4), (
    name: "formatCode", specByte: 3, size: 0, kind: fkBcd, firstNibble: 4,
    nibbles: 4), (name: "generalConstants", specByte: 5, size: 6, kind: fkBytes,
                  firstNibble: 8, nibbles: 12), (name: "year", specByte: 11,
    size: 0, kind: fkBcd, firstNibble: 20, nibbles: 2), (
    name: "additionalGhBlocks", specByte: 12, size: 0, kind: fkNibble,
    firstNibble: 22, nibbles: 1), (name: "julianDay", specByte: 12, size: 0,
                                   kind: fkBcd, firstNibble: 23, nibbles: 3), (
    name: "hour", specByte: 14, size: 0, kind: fkBcd, firstNibble: 26,
    nibbles: 2), (name: "minute", specByte: 15, size: 0, kind: fkBcd,
                  firstNibble: 28, nibbles: 2), (name: "second", specByte: 16,
    size: 0, kind: fkBcd, firstNibble: 30, nibbles: 2), (
    name: "manufacturerCode", specByte: 17, size: 0, kind: fkBcd,
    firstNibble: 32, nibbles: 2), (name: "manufacturerSerial", specByte: 18,
                                   size: 0, kind: fkBcd, firstNibble: 34,
                                   nibbles: 4), (name: "unused20", specByte: 20,
    size: 3, kind: fkBytes, firstNibble: 38, nibbles: 6), (
    name: "baseScanInterval16", specByte: 23, size: 1, kind: fkUInt,
    firstNibble: 44, nibbles: 2), (name: "polarity", specByte: 24, size: 0,
                                   kind: fkNibble, firstNibble: 46, nibbles: 1), (
    name: "unused24L", specByte: 24, size: 0, kind: fkNibble, firstNibble: 47,
    nibbles: 1), (name: "unused25", specByte: 25, size: 1, kind: fkUInt,
                  firstNibble: 48, nibbles: 2), (name: "recordType",
    specByte: 26, size: 0, kind: fkNibble, firstNibble: 50, nibbles: 1), (
    name: "recordLength", specByte: 26, size: 0, kind: fkBcd, firstNibble: 51,
    nibbles: 3), (name: "scanTypesPerRecord", specByte: 28, size: 0,
                  kind: fkBcd, firstNibble: 54, nibbles: 2), (
    name: "channelSetsPerScanType", specByte: 29, size: 0, kind: fkBcd,
    firstNibble: 56, nibbles: 2), (name: "skewBlocks", specByte: 30, size: 0,
                                   kind: fkBcd, firstNibble: 58, nibbles: 2), (
    name: "extendedHeaderBlocks", specByte: 31, size: 0, kind: fkBcd,
    firstNibble: 60, nibbles: 2), (name: "externalHeaderBlocks", specByte: 32,
                                   size: 0, kind: fkBcd, firstNibble: 62,
                                   nibbles: 2)]
```

GH#1 field table.

### `segdGeneralHeader2Fields`

```nim fragment
segdGeneralHeader2Fields = [(name: "extFileNumber", specByte: 1, size: 3,
                             kind: fkUInt, firstNibble: 0, nibbles: 6), (
    name: "extChannelSetsPerScanType", specByte: 4, size: 2, kind: fkUInt,
    firstNibble: 6, nibbles: 4), (name: "extExtendedHeaderBlocks", specByte: 6,
                                  size: 2, kind: fkUInt, firstNibble: 10,
                                  nibbles: 4), (name: "extExternalHeaderBlocks",
    specByte: 8, size: 2, kind: fkUInt, firstNibble: 14, nibbles: 4), (
    name: "undef10", specByte: 10, size: 1, kind: fkUInt, firstNibble: 18,
    nibbles: 2), (name: "revisionMajor", specByte: 11, size: 1, kind: fkUInt,
                  firstNibble: 20, nibbles: 2), (name: "revisionMinor",
    specByte: 12, size: 1, kind: fkUInt, firstNibble: 22, nibbles: 2), (
    name: "generalTrailerBlocks", specByte: 13, size: 2, kind: fkUInt,
    firstNibble: 24, nibbles: 4), (name: "extRecordLength", specByte: 15,
                                   size: 3, kind: fkUInt, firstNibble: 28,
                                   nibbles: 6), (name: "undef18", specByte: 18,
    size: 1, kind: fkUInt, firstNibble: 34, nibbles: 2), (name: "blockNumber",
    specByte: 19, size: 1, kind: fkUInt, firstNibble: 36, nibbles: 2), (
    name: "undef20", specByte: 20, size: 1, kind: fkUInt, firstNibble: 38,
    nibbles: 2), (name: "lineSequenceNumber", specByte: 21, size: 2,
                  kind: fkUInt, firstNibble: 40, nibbles: 4), (name: "undef23",
    specByte: 23, size: 10, kind: fkBytes, firstNibble: 44, nibbles: 20)]
```

GH#2 field table.

### `segdGeneralHeaderNFields`

```nim fragment
segdGeneralHeaderNFields = [(name: "extFileNumber", specByte: 1, size: 3,
                             kind: fkUInt, firstNibble: 0, nibbles: 6), (
    name: "sourceLineNumber", specByte: 4, size: 5, kind: fkFixed,
    firstNibble: 6, nibbles: 10), (name: "sourcePointNumber", specByte: 9,
                                   size: 5, kind: fkFixed, firstNibble: 16,
                                   nibbles: 10), (name: "sourcePointIndex",
    specByte: 14, size: 1, kind: fkUInt, firstNibble: 26, nibbles: 2), (
    name: "phaseControl", specByte: 15, size: 1, kind: fkUInt, firstNibble: 28,
    nibbles: 2), (name: "vibratorType", specByte: 16, size: 1, kind: fkUInt,
                  firstNibble: 30, nibbles: 2), (name: "phaseAngle",
    specByte: 17, size: 2, kind: fkInt, firstNibble: 32, nibbles: 4), (
    name: "blockNumber", specByte: 19, size: 1, kind: fkUInt, firstNibble: 36,
    nibbles: 2), (name: "sourceSetNumber", specByte: 20, size: 1, kind: fkUInt,
                  firstNibble: 38, nibbles: 2), (name: "undef21", specByte: 21,
    size: 12, kind: fkBytes, firstNibble: 40, nibbles: 24)]
```

GH#N field table.

### `segdChannelSetDescriptorFields`

```nim fragment
segdChannelSetDescriptorFields = [(name: "scanTypeNumber", specByte: 1, size: 0,
                                   kind: fkBcd, firstNibble: 0, nibbles: 2), (
    name: "channelSetNumber", specByte: 2, size: 0, kind: fkBcd, firstNibble: 2,
    nibbles: 2), (name: "startTime", specByte: 3, size: 2, kind: fkUInt,
                  firstNibble: 4, nibbles: 4), (name: "endTime", specByte: 5,
    size: 2, kind: fkUInt, firstNibble: 8, nibbles: 4), (name: "mpRaw",
    specByte: 7, size: 2, kind: fkBytes, firstNibble: 12, nibbles: 4), (
    name: "channelCount", specByte: 9, size: 0, kind: fkBcd, firstNibble: 16,
    nibbles: 4), (name: "channelType", specByte: 11, size: 0, kind: fkNibble,
                  firstNibble: 20, nibbles: 1), (name: "zero11L", specByte: 11,
    size: 0, kind: fkNibble, firstNibble: 21, nibbles: 1), (
    name: "subscanExponent", specByte: 12, size: 0, kind: fkBcd,
    firstNibble: 22, nibbles: 1), (name: "gainControl", specByte: 12, size: 0,
                                   kind: fkNibble, firstNibble: 23, nibbles: 1), (
    name: "aliasFilterFreq", specByte: 13, size: 0, kind: fkBcd,
    firstNibble: 24, nibbles: 4), (name: "zero15H", specByte: 15, size: 0,
                                   kind: fkNibble, firstNibble: 28, nibbles: 1), (
    name: "aliasFilterSlope", specByte: 15, size: 0, kind: fkBcd,
    firstNibble: 29, nibbles: 3), (name: "lowCutFreq", specByte: 17, size: 0,
                                   kind: fkBcd, firstNibble: 32, nibbles: 4), (
    name: "zero19H", specByte: 19, size: 0, kind: fkNibble, firstNibble: 36,
    nibbles: 1), (name: "lowCutSlope", specByte: 19, size: 0, kind: fkBcd,
                  firstNibble: 37, nibbles: 3), (name: "notch1Freq",
    specByte: 21, size: 0, kind: fkBcd, firstNibble: 40, nibbles: 4), (
    name: "notch2Freq", specByte: 23, size: 0, kind: fkBcd, firstNibble: 44,
    nibbles: 4), (name: "notch3Freq", specByte: 25, size: 0, kind: fkBcd,
                  firstNibble: 48, nibbles: 4), (name: "extChannelSetNumber",
    specByte: 27, size: 2, kind: fkUInt, firstNibble: 52, nibbles: 4), (
    name: "extendedHeaderFlag", specByte: 29, size: 0, kind: fkNibble,
    firstNibble: 56, nibbles: 1), (name: "traceHeaderExtensions", specByte: 29,
                                   size: 0, kind: fkNibble, firstNibble: 57,
                                   nibbles: 1), (name: "verticalStack",
    specByte: 30, size: 1, kind: fkUInt, firstNibble: 58, nibbles: 2), (
    name: "streamerNumber", specByte: 31, size: 1, kind: fkUInt,
    firstNibble: 60, nibbles: 2), (name: "arrayForming", specByte: 32, size: 1,
                                   kind: fkUInt, firstNibble: 62, nibbles: 2)]
```

CSD field table.

### `segdTraceHeaderFields`

```nim fragment
segdTraceHeaderFields = [(name: "fileNumber", specByte: 1, size: 0, kind: fkBcd,
                          firstNibble: 0, nibbles: 4), (name: "scanTypeNumber",
    specByte: 3, size: 0, kind: fkBcd, firstNibble: 4, nibbles: 2), (
    name: "channelSetNumber", specByte: 4, size: 0, kind: fkBcd, firstNibble: 6,
    nibbles: 2), (name: "traceNumber", specByte: 5, size: 0, kind: fkBcd,
                  firstNibble: 8, nibbles: 4), (name: "firstTimingWord",
    specByte: 7, size: 3, kind: fkFixed, firstNibble: 12, nibbles: 6), (
    name: "traceHeaderExtensions", specByte: 10, size: 1, kind: fkUInt,
    firstNibble: 18, nibbles: 2), (name: "sampleSkew", specByte: 11, size: 1,
                                   kind: fkUInt, firstNibble: 20, nibbles: 2), (
    name: "traceEdit", specByte: 12, size: 1, kind: fkUInt, firstNibble: 22,
    nibbles: 2), (name: "timeBreakWindow", specByte: 13, size: 3, kind: fkFixed,
                  firstNibble: 24, nibbles: 6), (name: "extChannelSetNumber",
    specByte: 16, size: 2, kind: fkUInt, firstNibble: 30, nibbles: 4), (
    name: "extFileNumber", specByte: 18, size: 3, kind: fkUInt, firstNibble: 34,
    nibbles: 6)]
```

Demux trace header field table.

### `segdTraceHeaderExt1Fields`

```nim fragment
segdTraceHeaderExt1Fields = [(name: "receiverLineNumber", specByte: 1, size: 3,
                              kind: fkInt, firstNibble: 0, nibbles: 6), (
    name: "receiverPointNumber", specByte: 4, size: 3, kind: fkInt,
    firstNibble: 6, nibbles: 6), (name: "receiverPointIndex", specByte: 7,
                                  size: 1, kind: fkInt, firstNibble: 12,
                                  nibbles: 2), (name: "samplesPerTrace",
    specByte: 8, size: 3, kind: fkUInt, firstNibble: 14, nibbles: 6), (
    name: "extReceiverLineNumber", specByte: 11, size: 5, kind: fkFixed,
    firstNibble: 20, nibbles: 10), (name: "extReceiverPointNumber",
                                    specByte: 16, size: 5, kind: fkFixed,
                                    firstNibble: 30, nibbles: 10), (
    name: "sensorType", specByte: 21, size: 1, kind: fkUInt, firstNibble: 40,
    nibbles: 2), (name: "undef22", specByte: 22, size: 11, kind: fkBytes,
                  firstNibble: 42, nibbles: 22)]
```

THE#1 field table.

### `baseScanIntervalMs`

```nim fragment
func baseScanIntervalMs(g1: SegdGeneralHeader1): float64
```

Base scan interval in ms (byte 23 counts 1/16 ms).

Raises nothing.

### `generalHeaderCount`

```nim fragment
func generalHeaderCount(g1: SegdGeneralHeader1): int
```

General header blocks including #1.

Raises nothing.

### `fileNumber`

```nim fragment
func fileNumber(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2): int64
```

The file number: GH#1's BCD field, or GH#2's extended one when it is `FFFF`.

Raises nothing.

### `channelSetsPerScanType`

```nim fragment
func channelSetsPerScanType(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2): int
```

Channel sets per scan type: GH#1's, or GH#2's extended count when it is `FF`.

Raises nothing.

### `extendedHeaderBlocks`

```nim fragment
func extendedHeaderBlocks(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2): int
```

Extended header blocks: GH#1's, or GH#2's extended count when it is `FF`.

Raises nothing.

### `externalHeaderBlocks`

```nim fragment
func externalHeaderBlocks(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2): int
```

External header blocks: GH#1's, or GH#2's extended count when it is `FF`.

Raises nothing.

### `recordLengthMs`

```nim fragment
func recordLengthMs(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2): float64
```

Record length in ms (0 = indeterminate): GH#1's BCD RR.R × 1.024 s, or GH#2's ms when it is `FFF`. NaN when GH#1's field is not valid BCD.

Raises nothing.

### `mpFactor`

```nim fragment
func mpFactor(c: SegdChannelSetDescriptor): float64
```

The MP factor: samples × 2^mpFactor = millivolts. Byte 8 holds the sign and the high bits, byte 7 the low bits (LSB = 2^-10).

Raises nothing.

### `mpFactor=`

```nim fragment
func mpFactor=(c: var SegdChannelSetDescriptor; mp: float64)
```

Sets the MP factor, rounded to the nearest 2^-10 and clamped to ±31.9990234375.

Raises nothing.

### `channelSetNumber`

```nim fragment
func channelSetNumber(c: SegdChannelSetDescriptor): int
```

The channel set number: BCD byte 2, or bytes 27-28 when it is `FF`.

Raises nothing.

### `startTimeMs`

```nim fragment
func startTimeMs(c: SegdChannelSetDescriptor): float64
```

Channel set start time in ms.

Raises nothing.

### `endTimeMs`

```nim fragment
func endTimeMs(c: SegdChannelSetDescriptor): float64
```

Channel set end time in ms.

Raises nothing.

### `sampleIntervalMs`

```nim fragment
func sampleIntervalMs(c: SegdChannelSetDescriptor; g1: SegdGeneralHeader1): float64
```

Base scan interval / 2^subscanExponent.

Raises nothing.

### `fileNumber`

```nim fragment
func fileNumber(t: SegdTraceHeader): int64
```

The file number: BCD bytes 1-2, or bytes 18-20 when they are `FFFF`.

Raises nothing.

### `channelSetNumber`

```nim fragment
func channelSetNumber(t: SegdTraceHeader): int
```

The channel set number: BCD byte 4, or bytes 16-17 when it is `FF`.

Raises nothing.

### `receiverLine`

```nim fragment
func receiverLine(e: SegdTraceHeaderExt1): float64
```

Receiver line number, from the extended fixed-point field when bytes 1-3 are `FFFFFF`.

Raises nothing.

### `receiverPoint`

```nim fragment
func receiverPoint(e: SegdTraceHeaderExt1): float64
```

Receiver point number, from the extended fixed-point field when bytes 4-6 are `FFFFFF`.

Raises nothing.

### `SegdTrailerBlock`

```nim fragment
SegdTrailerBlock = object
  trailerNumber* {.at: 1.}: uint16 ## Number of this block in the general trailer.
  undef3* {.at: 3.}: array[8, byte]
  channelType* {.nibAt(11).}: uint8 ## 0xC for a general trailer.
  undef11L* {.nibAtL(11).}: uint8
  undef12* {.at: 12.}: array[21, byte]
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

General Trailer block (32 bytes); bytes other than 1-2 and 11H are manufacturer or user defined.

### `SegdStorageUnitLabel`

```nim fragment
SegdStorageUnitLabel = object
  storageUnitSeqNum*: string ## Field 1, bytes 1-4.
  revision*: string          ## Field 2, bytes 5-9: `SD2.0`, `SD2.1`, `SD3.0`, ...
  structure*: string         ## Field 3, bytes 10-15: `RECORD` or `FIXREC`.
  bindingEdition*: string    ## Field 4, bytes 16-19.
  maxBlockSize*: int64       ## Field 5, bytes 20-29; 0 = undeclared.
  producerOrgCode*: string   ## Field 6, bytes 30-39.
  creationDate*: string      ## Field 7, bytes 40-50, `dd-MMM-yyyy`.
  serialNumber*: string      ## Field 8, bytes 51-62.
  externalLabelName*: string ## Field 10a, bytes 69-80.
  recordingEntityName*: string ## Field 10b, bytes 81-104.
  userDefined*: string       ## Field 10c, bytes 105-118.
  maxShotsPerFieldRecord*: string ## Field 10d, bytes 119-128.
  raw*: array[128, byte]     ## The label's 128 bytes as read.
```

Storage Unit Label (128 ASCII bytes), the first record of a SEG-D tape (rarely present in disk files). Fields are the trimmed text.

### `SegdHeaderBlock`

```nim fragment
SegdHeaderBlock = SegdGeneralHeader1 | SegdGeneralHeader2 | SegdGeneralHeaderN |
    SegdChannelSetDescriptor |
    SegdTraceHeader |
    SegdTraceHeaderExt1 |
    SegdTrailerBlock
```

The typed Rev 1/2 blocks (Rev 3 keeps GH#1 and the demux trace header).

### `segdTrailerBlockFields`

```nim fragment
segdTrailerBlockFields = [(name: "trailerNumber", specByte: 1, size: 2,
                           kind: fkUInt, firstNibble: 0, nibbles: 4), (
    name: "undef3", specByte: 3, size: 8, kind: fkBytes, firstNibble: 4,
    nibbles: 16), (name: "channelType", specByte: 11, size: 0, kind: fkNibble,
                   firstNibble: 20, nibbles: 1), (name: "undef11L",
    specByte: 11, size: 0, kind: fkNibble, firstNibble: 21, nibbles: 1), (
    name: "undef12", specByte: 12, size: 21, kind: fkBytes, firstNibble: 22,
    nibbles: 42)]
```

Trailer block field table.

### `isStorageUnitLabel`

```nim fragment
func isStorageUnitLabel(b: openArray[byte]): bool
```

True when bytes 5-9 read `SD<digit>.<digit>`: a SEG-D label rather than General Header #1.

Raises nothing.

### `asciiText`

```nim fragment
func asciiText(b: openArray[byte]; first, last: int): string
```

The ASCII text of bytes `first`..`last` (1-based, inclusive; bytes past the end of `b` are ignored), NULs dropped and blanks trimmed.

Raises nothing.

### `decodeLabel`

```nim fragment
func decodeLabel(b: openArray[byte]): SegdStorageUnitLabel
```

Decodes a 128-byte storage unit label. Text fields are trimmed; a non-numeric maximum block size reads as -1.

Raises: ValueError.

### `encoded`

```nim fragment
proc encoded(l: SegdStorageUnitLabel): array[128, byte]
```

The label's bytes: `raw` when the fields are unchanged since `decodeLabel`, else rebuilt from the fields (numbers right-justified, text left-justified, blanks elsewhere). Raises `SegFormatError` for a field that does not fit.

Raises: ValueError, SegFormatError.

### `isFixedRecord`

```nim fragment
func isFixedRecord(l: SegdStorageUnitLabel): bool
```

Device structure C: every shot padded to `maxBlockSize`.

Raises nothing.

## parseSEG/segd/mux

Multiplexed SEG-D (Rev 0 and Rev 1 format codes 0015 ... 0058) on byte buffers: the scan layout, the start-of-scan and timing word, and demultiplexing one channel into the demultiplexed format's bytes (spec notes `segd_rev0.md` §2.3, §3.6, §5, `segd_rev2_1.md` §4).

A multiplexed data body is a sequence of scans of `bytesPerScan` bytes (GH#1 bytes 20-22). Each scan starts with a 4-byte start-of-scan code and a 4-byte timing word, then holds, for each channel set of the scan type in descriptor order, `2^subscanExponent` subscans of one sample per channel.

Each multiplexed code has a demultiplexed twin (0015 → 8015, 0022 → 8022, ...). Except for 0015, a sample has the same bytes in both, so demultiplexing only regroups bytes. 0015 packs four *channels* in 10 bytes and its 15-bit word does not use the LSB; 8015 packs four *samples* and uses it. `demuxChannel` transcodes 0015 to 8015 exactly (see there), so the 8015 decoders give the 0015 values.

| Code | Format (as 80xx) | Bytes per sample |
| --- | --- | --- |
| 0015 | 20-bit binary exponent | 10 per 4 channels |
| 0022 / 0024 | quaternary exponent | 1 / 2 |
| 0036 / 0038 | two's complement integer (Rev 1) | 3 / 4 |
| 0042 / 0044 | hexadecimal exponent | 1 / 2 |
| 0048 | hexadecimal excess-64 | 4 |
| 0058 | IEEE single (Rev 1) | 4 |

### `ScanHeaderSize`

```nim fragment
ScanHeaderSize = 8
```

Start-of-scan code (4 bytes) plus timing word (4 bytes).

### `ScanHeader`

```nim fragment
ScanHeader = object
  twi*: bool                 ## Time-break window indicator: 1 after the time-break window closed.
  itb*: bool                 ## Internal time break (abnormal sync condition).
  dp*: bool                  ## Dynamic parameter change: toggles at each new scan type.
  timing*: array[3, byte]    ## Timing word, `u16.u8` ms (wraps after 65,536 ms).
  byte8*: uint8              ## Byte 8, which the spec sets to 0.
```

The start-of-scan code and timing word that begin a multiplexed scan.

### `MuxChannelSet`

```nim fragment
MuxChannelSet = object
  offset*: int               ## Byte offset of its first subscan within the scan.
  channels*: int             ## Channels (0 for a dummy descriptor).
  subscans*: int             ## Subscans per scan, 2^subscanExponent.
  subscanBytes*: int         ## Bytes of one subscan (all channels).
  firstSample*: int ## Index of its first sample in the scan's sample order, which is also
                    ## the index of its first skew byte.
```

Where one channel set's samples lie in a multiplexed scan.

### `MuxScanLayout`

```nim fragment
MuxScanLayout = object
  channelSets*: seq[MuxChannelSet] ## One per channel set descriptor.
  bytesPerScan*: int         ## Bytes the layout needs, start of scan and timing word included.
```

The layout of one scan type's scans.

### `isMultiplexedCode`

```nim fragment
func isMultiplexedCode(code: int): bool
```

True for the multiplexed codes 0015 ... 0058 that this module demultiplexes.

Raises nothing.

### `demuxFormat`

```nim fragment
func demuxFormat(code: int): Option[SegdSampleFormat]
```

The demultiplexed twin of a multiplexed format code (0015 → 8015, ...); none for any other code.

Raises nothing.

### `muxBytes`

```nim fragment
func muxBytes(code, channels: int): int
```

Bytes holding one sample of each of `channels` channels in format `code` (0015 packs four channels in 10 bytes; a count that is not a multiple of 4, which the spec forbids, is rounded up). 0 for a code that is not multiplexed.

Raises nothing.

### `muxLayout`

```nim fragment
func muxLayout(code: int; descriptors: openArray[SegdChannelSetDescriptor]): MuxScanLayout
```

The scan layout of a scan type with these channel set descriptors, in format `code`. A descriptor whose channel count is 0 or not BCD adds no bytes; a subscan exponent outside 0-9 counts as 0.

Raises nothing.

### `isStartOfScan`

```nim fragment
func isStartOfScan(b: openArray[byte]; pos = 0): bool
```

True when `b[pos ..< pos + 4]` is a start-of-scan code: `FF FF FF`, then a byte whose two low bits are `01`.

Raises nothing.

### `scanHeader`

```nim fragment
func scanHeader(b: openArray[byte]; pos = 0): ScanHeader
```

Decodes the start-of-scan flags and the timing word of the scan at `pos` (call `isStartOfScan` first).

Raises nothing.

### `timingMs`

```nim fragment
func timingMs(h: ScanHeader): float64
```

The timing word in ms.

Raises nothing.

### `demuxChannel`

```nim fragment
proc demuxChannel(code: int; scans: openArray[byte]; stride, nScans: int;
                  cs: MuxChannelSet; channel: int; dst: var openArray[byte];
                  twosComplement = false)
```

Writes channel `channel` (0-based) of channel set `cs` from `nScans` scans of `stride` bytes, starting at `scans[0]`, into `dst` in the demultiplexed twin's layout: `nScans * cs.subscans` samples, scan by scan and subscan by subscan. `dst` must hold `dataBytes(demuxFormat(code), nScans * cs.subscans)` bytes.

0015 becomes 8015: the channel's exponent nibble and word are moved into 8015's groups of four samples, and the word's LSB is set so that 8015's 15-bit fraction gives 0015's 14-bit value (with `twosComplement`, as the readers' `twosComplement8015` option reads 8015, the LSB is cleared instead). The rest of a last, partial 8015 group is zero.

Raises nothing.

### `decodeMux0015`

```nim fragment
proc decodeMux0015[T: SegdSampleType](group: openArray[byte];
                                      dst: var openArray[T];
                                      twosComplement = false)
```

Decodes one 10-byte 0015 group: one sample of each of up to four channels (`dst.len` ≤ 4), `S.Q × 2^C` with a 14-bit one's complement fraction (two's complement with `twosComplement`). A reference for the 0015 layout; readers demultiplex to 8015 instead.

### `muxTraceHeader`

```nim fragment
func muxTraceHeader(gh1: SegdGeneralHeader1; gh2: Option[SegdGeneralHeader2];
                    c: SegdChannelSetDescriptor; channel: int;
                    firstTiming: array[3, byte]; skew: uint8;
                    timeBreakWindow: array[3, byte]): SegdTraceHeader
```

The demultiplexed trace header of channel `channel` (0-based) of the channel set described by `c`, as a demultiplexing system writes it (`segd_rev0.md` §3.7): file number from GH#1 (and GH#2's extended one), scan type and channel set numbers from the descriptor, trace number `channel + 1`, the timing word of the scan type's first scan, the channel's skew byte, and the timing word of the scan in which the time-break window closed. No trace header extensions.

Raises: SegFormatError, SegTruncatedError.

## parseSEG/segd/reader

SEG-D reader for every revision (Rev 0, 1, 2.x and 3.x): a streaming walk over any `RecordSource` (disk file, tape image, tape device, memory), with every problem logged as a diagnostic (spec notes `segd_rev2_0.md` §2, §6, `segd_rev3_0_a.md` §2).

```
var r = openSegd(openDiskSource("line.sgd"))
while r.nextRecord():
  var t: SegdTrace
  while r.readTrace(t):
    echo r.record.gh1.fileNumber, " ", t.header.traceNumber, " ", t.numSamples
```

A stream holds an optional storage unit label, then shot records, each: general headers, scan type headers (channel set descriptors and skew blocks), extended and external headers, traces, general trailer blocks. Tape marks may separate records; a FIXREC label pads every record to the label's block size. In a byte stream, the FIXREC label may occupy just 128 bytes or a full block. Every trace is sized from its own header: extension count (byte 10), sample count from Trace Header Extension #1, else from its channel set's descriptor.

The record's `layout` says which header layout it has: `slRev2` (Rev 0, 1 and 2.x) or `slRev3` (Rev 3.x: General Header #3, 96-byte channel set descriptors, typed 32-byte blocks). The layout-specific blocks are the branches of `SegdRecord`, `SegdScanType` and `SegdTrace`; accessors such as `sampleIntervalUs` and `channelType` resolve a value for either.

Multiplexed records (Rev 0 and Rev 1 format codes 0015 ... 0058, see `segd/mux`) are demultiplexed as they are read: the reader walks the record's scans (start-of-scan codes and timing words, GH#1 bytes per scan), splits them into scan types, and `readTrace` gives one demultiplexed trace per channel, in the demultiplexed twin format (8015 for 0015, ...), with the trace header a demultiplexing system writes. The record is flagged `multiplexed`, and its headers stay as read (GH#1 still says 0015). A record's scans are held in memory while its traces are read.

Like the SEG-Y reader it never raises on format problems; reading stops only when the rest cannot be located (truncation, an unknown sample format, an unsized trace), logged as `fatal`. Headers and traces keep their bytes. The writer emits a full label block for FIXREC.

### `DefaultMaxHeaderBytes`

```nim fragment
DefaultMaxHeaderBytes = 268435456
```

Extended/external headers, trailers and TOC files larger than this are skipped (not held in memory; the record is marked `incomplete`).

### `DefaultMaxTraceBytes`

```nim fragment
DefaultMaxTraceBytes = 2147483648'i64
```

A trace larger than this stops the read (a corrupt sample count would otherwise pull the rest of a huge stream into memory).

### `UnknownTrailerBlocks`

```nim fragment
UnknownTrailerBlocks = 0xFFFFFFFF'u32
```

Rev 3 GH#2: the trailer size is not given.

### `SegdRevision`

```nim fragment
SegdRevision = object
  major*, minor*: uint8      ## The two bytes: `2.1` is major 2, minor 1.
```

From General Header #2 bytes 11-12; 0.0 for Rev 0 records (no GH#2).

### `SegdLayout`

```nim fragment
SegdLayout = enum
  slRev2 = "Rev 0-2", ## Rev 0, 1 and 2.x: 32-byte channel set descriptors, untyped
                       ## trace header extensions, General Header #N source blocks.
  slRev3 = "Rev 3" ## Rev 3.x: General Header #3, 96-byte channel set descriptors,
                   ## blocks typed by their byte 32.
```

The header layout of a record, which its revision decides.

### `SegdScanType`

```nim fragment
SegdScanType = object
  skew*: seq[byte]           ## Skew blocks, raw (32 bytes each).
  case layout*: SegdLayout   ## The record's layout; picks the fields below.
  of slRev2:
    descriptors*: seq[SegdChannelSetDescriptor] ## One per channel set.
  of slRev3:
    descriptorsRev3*: seq[SegdChannelSetDescriptorRev3] ## One per channel set.
```

The scan type header of one scan type.

### `SegdRecord`

```nim fragment
SegdRecord = object
  index*: int                ## 0-based record index in the stream.
  offset*: int64             ## Medium offset of General Header #1.
  gh1*: SegdGeneralHeader1   ## General Header #1, decoded.
  revision*: SegdRevision    ## The record's SEG-D revision.
  scanTypes*: seq[SegdScanType] ## Each of the record's layout.
  extended*: seq[byte]       ## Extended header blocks, raw.
  external*: seq[byte]       ## External header blocks, raw.
  format*: Option[SegdSampleFormat] ## The sample format of the traces; none if not decodable. For a
                                    ## `multiplexed` record, the demultiplexed twin of GH#1's code.
  multiplexed*: bool ## The record's data is multiplexed (GH#1 format 0015 ... 0058); the
                     ## reader gives its traces demultiplexed (see the module docs).
  traceCount*: int           ## Traces announced by the channel set descriptors.
  incomplete*: bool          ## A header area or the trailer was too large to hold and was skipped.
  deadTraceEdits*: set[uint8] ## Trace edit codes that say a trace of this record is dead, besides the standard's
                              ## 1 and 2: from the vendor map the record was read under, not from its bytes. Empty
                              ## without one.
  case layout*: SegdLayout   ## Which header fields below the record has.
  of slRev2:
    gh2*: Option[SegdGeneralHeader2] ## None for Rev 0 records.
    sourceHeaders*: seq[SegdGeneralHeaderN] ## General Headers #3 and later.
    trailer*: seq[SegdTrailerBlock] ## General trailer, after the last trace.
  of slRev3:
    gh2Rev3*: SegdGeneralHeader2Rev3 ## General Header #2.
    gh3*: SegdGeneralHeader3 ## General Header #3.
    generalBlocks*: seq[byte] ## General header blocks after GH#3, raw (32 bytes each).
    trailerRev3*: seq[byte]  ## General trailer, raw (32-byte blocks).
```

One shot record's headers and trailer.

### `SegdTrace`

```nim fragment
SegdTrace = object
  header*: SegdTraceHeader   ## The 20-byte demux trace header, decoded.
  extensions*: seq[byte]     ## Trace header extensions after #1, raw (32 bytes each; Rev 3: typed by byte 32).
  numSamples*: int           ## Samples the trace holds (set with `headersOnly` too).
  samples*: seq[byte] ## Raw sample bytes (of a multiplexed record: demultiplexed, in the
                      ## record's `format`).
  scanType*: int             ## 0-based scan type index, -1 if unknown.
  channelSet*: int           ## 0-based index into that scan type's descriptors, -1 if unknown.
  index*: int                ## 0-based trace index within the record.
  offset*: int64 ## Medium offset of the trace header (of a multiplexed record, which has
                 ## none: of the first scan of the trace's scan type).
  case layout*: SegdLayout   ## The layout of the trace's record.
  of slRev2:
    ext1*: Option[SegdTraceHeaderExt1] ## Trace Header Extension #1, if the trace has one.
  of slRev3:
    ext1Rev3*: Option[SegdTraceHeaderExt1Rev3] ## Trace Header Extension #1; none when the trace has none (Rev 3 requires one).
```

One trace. `readTrace` reuses the buffers of the trace it is given.

### `SegdChannelSetRef`

```nim fragment
SegdChannelSetRef = object
  scanType*: int             ## 0-based scan type index.
  channelSet*: int           ## 0-based index into that scan type's descriptors.
```

Where a trace's channel set descriptor is (see `findChannelSet`).

### `SegdReader`

```nim fragment
SegdReader = object
  twosComplement8015*: bool  ## Read 8015 fractions as two's complement.
  maxHeaderBytes*: int64     ## See `DefaultMaxHeaderBytes`.
  maxTraceBytes*: int64      ## See `DefaultMaxTraceBytes`.
```

Streaming reader state.

### `$`

```nim fragment
func `$`(r: SegdRevision): string
```

`major.minor`, e.g. `2.1`.

Raises nothing.

### `<`

```nim fragment
func `<`(a, b: SegdRevision): bool
```

Revision order (major, then minor).

Raises nothing.

### `<=`

```nim fragment
func `<=`(a, b: SegdRevision): bool
```

Revision order (major, then minor).

Raises nothing.

### `isRev3`

```nim fragment
func isRev3(rec: SegdRecord): bool
```

True for the Rev 3 layout (`layout == slRev3`).

Raises nothing.

### `record`

```nim fragment
func record(r: SegdReader): lent SegdRecord
```

The current record (after `nextRecord`).

Raises nothing.

### `setDeadTraceEdits`

```nim fragment
proc setDeadTraceEdits(r: var SegdReader; codes: set[uint8])
```

Sets the current record's `deadTraceEdits` (after `nextRecord`, before its traces): `r.setDeadTraceEdits(vendors.deadTraceEdits(r.record))` for a vendor map's codes. The next record starts without any. Codes 0 to 2 are the standard's and do not belong in `codes` (0 would make every live trace dead); they are not checked.

Raises nothing.

### `label`

```nim fragment
func label(r: SegdReader): lent Option[SegdStorageUnitLabel]
```

The storage unit label, if the stream starts with one.

Raises nothing.

### `log`

```nim fragment
func log(r: SegdReader): lent DiagLog
```

Every diagnostic of the read so far.

Raises nothing.

### `toc`

```nim fragment
func toc(r: SegdReader): lent seq[SegdToc]
```

The Rev 3 Table of Contents files met in the stream so far.

Raises nothing.

### `channelSetCount`

```nim fragment
func channelSetCount(s: SegdScanType): int
```

Channel set descriptors of the scan type.

Raises nothing.

### `generalHeaderCount`

```nim fragment
func generalHeaderCount(rec: SegdRecord): int
```

General header blocks including #1 (Rev 3: GH#2 bytes 23-24 when GH#1 byte 12H is `F`).

Raises nothing.

### `fileNumber`

```nim fragment
func fileNumber(rec: SegdRecord): int64
```

The file number, from GH#2 when GH#1's is `FFFF`.

Raises nothing.

### `channelSetsPerScanType`

```nim fragment
func channelSetsPerScanType(rec: SegdRecord): int
```

Channel sets per scan type, from GH#2 when GH#1's is `FF`.

Raises nothing.

### `skewBlocks`

```nim fragment
func skewBlocks(rec: SegdRecord): int
```

Skew blocks per scan type (Rev 3: from GH#2 when GH#1's is `FF`).

Raises nothing.

### `extendedHeaderBlocks`

```nim fragment
func extendedHeaderBlocks(rec: SegdRecord): int
```

Extended header blocks, from GH#2 when GH#1's is `FF`.

Raises nothing.

### `externalHeaderBlocks`

```nim fragment
func externalHeaderBlocks(rec: SegdRecord): int
```

External header blocks, from GH#2 when GH#1's is `FF`.

Raises nothing.

### `baseScanIntervalUs`

```nim fragment
func baseScanIntervalUs(rec: SegdRecord): float64
```

The base scan interval in µs (Rev 3: GH#2's when GH#1 byte 23 is `FF`).

Raises nothing.

### `headerBytes`

```nim fragment
func headerBytes(rec: SegdRecord): int64
```

Bytes of the record's header blocks, from the blocks it holds: general headers, scan type headers, extended and external headers (for Rev 3, what GH#3's header size gives).

Raises nothing.

### `announcedTraces`

```nim fragment
func announcedTraces(rec: SegdRecord): int
```

Traces the channel set descriptors announce (what `traceCount` holds after a read).

Raises nothing.

### `findChannelSet`

```nim fragment
func findChannelSet(rec: SegdRecord; h: SegdTraceHeader): Option[
    SegdChannelSetRef]
```

The channel set descriptor that trace header `h` names (its scan type and channel set number); none when the record has no such descriptor.

Raises nothing.

### `channelType`

```nim fragment
func channelType(rec: SegdRecord; scanType, channelSet: int): int
```

The channel type code of a channel set (Rev 1/2: 1 = seis, 9 = signature filtered, ...; Rev 3: 0x10 seis, 0x20-0x70 auxiliary, ...); 0 when `channelSet` is -1.

Raises nothing.

### `channelType`

```nim fragment
func channelType(rec: SegdRecord; t: SegdTrace): int
```

The channel type code of the trace's channel set (see above).

Raises nothing.

### `sampleIntervalUs`

```nim fragment
func sampleIntervalUs(rec: SegdRecord; scanType, channelSet: int): float64
```

The sample interval of a channel set in µs (Rev 3: its sampling interval; Rev 1/2: base scan interval / 2^subscan), or the record's base scan interval when `channelSet` is -1.

Raises nothing.

### `sampleIntervalUs`

```nim fragment
func sampleIntervalUs(rec: SegdRecord; t: SegdTrace): float64
```

The trace's sample interval in µs (see above).

Raises nothing.

### `startTimeMs`

```nim fragment
func startTimeMs(rec: SegdRecord; scanType, channelSet: int): float64
```

The start time of a channel set in ms; 0 when `channelSet` is -1.

Raises nothing.

### `startTimeMs`

```nim fragment
func startTimeMs(rec: SegdRecord; t: SegdTrace): float64
```

The start time of the trace's channel set in ms; 0 when it is unknown.

Raises nothing.

### `descaleFactor`

```nim fragment
func descaleFactor(rec: SegdRecord; scanType, channelSet: int): float64
```

Millivolts per recorded unit of a channel set: 2^MP factor (Rev 1/2) or the descale multiplier (Rev 3; 1 when it is 0 or NaN). 1 when `channelSet` is -1.

Raises nothing.

### `descaleFactor`

```nim fragment
func descaleFactor(rec: SegdRecord; t: SegdTrace): float64
```

Millivolts per recorded unit of the trace's channel set (see above); 1 when the channel set is unknown.

Raises nothing.

### `openSegd`

```nim fragment
proc openSegd(src: RecordSource; twosComplement8015 = false; headersOnly = false): SegdReader
```

Opens a SEG-D stream positioned at its start and reads the storage unit label if there is one. A FIXREC byte stream may start its data blocks after the 128-byte label or after a full label block. The reader checks for a record header or a Table of Contents signature after the label. When short padding yields two plausible headers, the full label block takes precedence. Call `nextRecord` for each shot record.

With `headersOnly`, `readTrace` skips the sample bytes (seeking on disk, reading and discarding on tape): `samples` stays empty, `numSamples` and the offsets are set, and a trace cut short still ends the read.

Raises nothing.

### `readTrace`

```nim fragment
proc readTrace(r: var SegdReader; t: var SegdTrace): bool
```

Reads the next trace of the current record into `t`. Returns false after the record's last trace (its general trailer is then in `record`), or when the read had to stop (see `log`).

Raises nothing.

### `nextRecord`

```nim fragment
proc nextRecord(r: var SegdReader): bool
```

Reads the next shot record's headers into `record`. Traces left unread in the previous record are skipped. Returns false at the end of the data (or when the read had to stop; see `log`).

Raises nothing.

### `isDone`

```nim fragment
func isDone(r: SegdReader): bool
```

True once the stream has ended (or the read had to stop).

Raises nothing.

### `headersOnly`

```nim fragment
func headersOnly(r: SegdReader): bool
```

True when the reader skips sample bytes (see `openSegd`).

Raises nothing.

### `decodeInto`

```nim fragment
proc decodeInto[T: SegdSampleType](rec: SegdRecord; t: SegdTrace;
                                   dst: var Tensor[T]; row: int;
                                   twosComplement8015 = false)
```

Decodes the trace's samples into row `row` of `dst` (recorded values; multiply by `descaleFactor` for millivolts). Raises `SegFormatError` for an undecodable format or a trace read with `headersOnly`.

### `SegdRecordData`

```nim fragment
SegdRecordData = object
  record*: SegdRecord        ## The record's headers and trailer.
  traces*: seq[SegdTrace]    ## Its traces, in file order.
  samples*: Tensor[float32]  ## `[traces, maxSamples]`, zero-padded.
```

One shot record in memory.

### `SegdData`

```nim fragment
SegdData = object
  label*: Option[SegdStorageUnitLabel] ## The storage unit label, if any.
  records*: seq[SegdRecordData] ## The records, in stream order.
  log*: DiagLog              ## The reader's diagnostics.
```

A whole SEG-D stream in memory.

### `readSegd`

```nim fragment
proc readSegd(src: RecordSource; twosComplement8015 = false; headersOnly = false): SegdData
```

Reads every record of a SEG-D stream into memory. Meant for small files and tests; large files should be walked record by record.

With `headersOnly`, every header is read and the sample bytes are skipped (seeking on disk): each record's `samples` is `[traces, 0]` and each trace's `samples` is empty.

Raises nothing.

### `readSegd`

```nim fragment
proc readSegd(path: string; twosComplement8015 = false; headersOnly = false): SegdData
```

Reads a SEG-D disk file into memory; see `readSegd(RecordSource)`.

Raises: CatchableError.

### `readSegdHeaders`

```nim fragment
proc readSegdHeaders(path: string; twosComplement8015 = false): SegdData
```

Every header of a SEG-D disk file, samples skipped (`readSegd` with `headersOnly`).

Raises: CatchableError.

## parseSEG/segd/rev3

SEG-D Rev 3.x header blocks (spec notes `segd_rev3_0_a.md` §3, `segd_rev3_0_b.md` §3, `segd_rev3_0_verified.md`).

Rev 3 keeps General Header #1 and the 20-byte Demux Trace Header of Rev 2 (`headers.nim`), and changes General Header #2, adds General Header #3, a 96-byte Channel Set Descriptor and a new Trace Header Extension #1. Every other block is 32 bytes with its type in byte 32 and may appear in the general header, trace headers and trailer in any order; such blocks are kept raw (`Segd3Block`) and decoded on demand into the typed objects below. Like the Rev 2 blocks, typed blocks keep `raw` and re-encode only changed fields.

### `SegdGeneralHeader2Rev3`

```nim fragment
SegdGeneralHeader2Rev3 = object
  extFileNumber* {.at24(1).}: uint32 ## File number, used when GH#1's is `FFFF`.
  extChannelSetsPerScanType* {.at: 4.}: uint16 ## Used when GH#1's count is `FF`.
  extExtendedHeaderBlocks* {.at24(6).}: uint32 ## Used when GH#1's count is `FF`.
  extSkewBlocks* {.at: 9.}: uint16 ## Used when GH#1's count is `FF`.
  revisionMajor* {.at: 11.}: uint8 ## SEG-D major revision.
  revisionMinor* {.at: 12.}: uint8 ## SEG-D minor revision.
  generalTrailerBlocks* {.at: 13.}: uint32 ## 0xFFFFFFFF = unknown.
  extRecordLength* {.at: 17.}: uint32 ## µs.
  recordSetNumber* {.at: 21.}: uint16 ## Record set number.
  extAdditionalGhBlocks* {.at: 23.}: uint16 ## Used when GH#1 byte 12H = F.
  dominantSamplingInterval* {.at24(25).}: uint32 ## µs; used when GH#1 byte 23 = FF.
  extExternalHeaderBlocks* {.at24(28).}: uint32 ## Used when GH#1's count is `FF`.
  undef31* {.at: 31.}: uint8
  blockType* {.at: 32.}: uint8 ## 0x02.
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

General Header Block #2 (block type 0x02), Rev 3 layout.

### `SegdGeneralHeader3`

```nim fragment
SegdGeneralHeader3 = object
  timeZero* {.at: 1.}: int64 ## SEG-D timestamp (µs since the GPS epoch).
  recordSize* {.at: 9.}: uint64 ## 0 = unknown.
  dataSize* {.at: 17.}: uint64 ## Headers + traces; offset of the trailer.
  headerSize* {.at: 25.}: uint32 ## Offset of the first trace.
  extendedRecordingMode* {.at: 29.}: uint8 ## 1 = extended recording mode.
  relativeTimeMode* {.at: 30.}: uint8 ## 1 = no absolute timestamps: times are relative to the record start.
  undef31* {.at: 31.}: uint8
  blockType* {.at: 32.}: uint8 ## 0x03.
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

General Header Block #3 (0x03): time zero and sizes.

### `SegdChannelSetDescriptorRev3`

```nim fragment
SegdChannelSetDescriptorRev3 = object
  scanTypeNumber* {.bcdAt(1, 2).}: int
  channelSetNumber* {.at: 2.}: uint16
  channelType* {.at: 4.}: uint8 ## e.g. 0x10 seis, 0x20-0x70 auxiliary.
  startTime* {.at: 5.}: int32 ## µs.
  endTime* {.at: 9.}: int32  ## µs.
  numSamples* {.at: 13.}: uint32 ## Samples per trace.
  descaleMultiplier* {.at: 17.}: float32 ## mV per unit (DSM).
  channelsInSet* {.at24(21).}: uint32 ## Traces in this set; 0 = unused.
  samplingInterval* {.at24(24).}: uint32 ## µs.
  arrayForming* {.at: 27.}: uint8 ## 0x01 none, 0x0N = N groups summed, 0x1N = N groups weighted.
  traceHeaderExtensions* {.at: 28.}: uint8 ## Extension blocks per trace.
  extendedHeaderFlag* {.nibAt(29).}: uint8 ## 1 = the extended header says more about this set.
  channelGainControl* {.nibAtL(29).}: uint8 ## 1 individual AGC, 2 ganged AGC, 3 fixed, 4 programmed, 8 binary, 9 IFP gain.
  verticalStack* {.at: 30.}: uint8 ## 0 = data intentionally zeroed, 1 = no stack, n = stack order.
  streamerNumber* {.at: 31.}: uint8
  blockType1* {.at: 32.}: uint8 ## 0x30.
  aliasFilterFreq* {.at: 33.}: float32 ## Hz.
  lowCutFilterFreq* {.at: 37.}: float32
  aliasFilterSlope* {.at: 41.}: float32 ## dB/octave.
  lowCutFilterSlope* {.at: 45.}: float32
  notch1Freq* {.at: 49.}: float32
  notch2Freq* {.at: 53.}: float32
  notch3Freq* {.at: 57.}: float32
  filterPhase* {.at: 61.}: uint8 ## 0 unknown, 1 minimum, 2 linear, 3 zero, 4 mixed, 5 maximum.
  physicalUnit* {.at: 62.}: uint8 ## Sample unit: 0 unknown, 1 mbar, 3 mm/s, 4 m/s, 6 m/s², 15 V (spec table).
  undef63* {.at: 63.}: uint8
  blockType2* {.at: 64.}: uint8 ## 0x31.
  filterDelay* {.at: 65.}: uint32 ## µs.
  description* {.at: 69.}: array[27, char]
  blockType3* {.at: 96.}: uint8 ## 0x32.
  raw*: array[96, byte]      ## The descriptor as read; `encode` rewrites only changed fields.
```

Channel Set Descriptor, Rev 3 (96 bytes: block types 0x30, 0x31, 0x32).

### `SegdTraceHeaderExt1Rev3`

```nim fragment
SegdTraceHeaderExt1Rev3 = object
  receiverLineNumber* {.at24(1).}: int32 ## -1 (`FFFFFF`): see extReceiverLineNumber.
  receiverPointNumber* {.at24(4).}: int32 ## -1 (`FFFFFF`): see extReceiverPointNumber.
  receiverPointIndex* {.at: 7.}: int8
  reshootIndex* {.at: 8.}: uint8 ## 0 = first recording.
  groupIndex* {.at: 9.}: uint8 ## Component number in multi-component data.
  depthIndex* {.at: 10.}: uint8 ## 1 = shallowest, increasing downward; 0 is not allowed.
  extReceiverLineNumber* {.fix40(11).}: float64
  extReceiverPointNumber* {.fix40(16).}: float64
  sensorType* {.at: 21.}: uint8 ## Sensor code: 1 hydrophone, 2-5 geophone, 6-9 accelerometer, 15 electric, 16
                                ## magnetic.
  extTraceNumber* {.at24(22).}: uint32 ## Used when the demux trace number is `FFFF`.
  numSamples* {.at: 25.}: uint32 ## Samples in the trace; equals the channel set's count.
  sensorMoving* {.at: 29.}: uint8 ## 1 = moving, 0 = stationary.
  undef30* {.at: 30.}: uint8
  physicalUnit* {.at: 31.}: uint8 ## Unit code as in the channel set's `physicalUnit`.
  blockType* {.at: 32.}: uint8 ## 0x40.
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Trace Header Extension #1 (0x40), Rev 3 layout; required on every trace.

### `SegdPositionBlock`

```nim fragment
SegdPositionBlock = object
  timeOfPosition* {.at: 1.}: int64 ## SEG-D timestamp (GPS µs) of the position.
  timeOfMeasurement* {.at: 9.}: int64 ## SEG-D timestamp (GPS µs) of the measurement.
  verticalError* {.at: 17.}: float32
  horizErrorSemiMajor* {.at: 21.}: float32
  horizErrorSemiMinor* {.at: 25.}: float32
  horizErrorOrientation* {.at: 29.}: uint16
  positionType* {.at: 31.}: uint8 ## 1 planned, 2 measured, 3 processed, 4 final, 15 unknown.
  blockType1* {.at: 32.}: uint8
  tuple1Coord1* {.at: 33.}: float64
  tuple1Coord2* {.at: 41.}: float64
  tuple1Coord3* {.at: 49.}: float64
  stanzaId1* {.at: 57.}: uint16
  position1Valid* {.at: 59.}: uint8 ## 1 = tuple 1 is valid.
  position1Quality* {.at: 60.}: uint8 ## Tuple 1: 0 not present, 1 good, 2 uncertain, 3 bad.
  undef61* {.at: 61.}: array[3, byte]
  blockType2* {.at: 64.}: uint8
  tuple2Coord1* {.at: 65.}: float64
  tuple2Coord2* {.at: 73.}: float64
  tuple2Coord3* {.at: 81.}: float64
  stanzaId2* {.at: 89.}: uint16
  position2Valid* {.at: 91.}: uint8 ## 1 = tuple 2 is valid.
  position2Quality* {.at: 92.}: uint8 ## Tuple 2: 0 not present, 1 good, 2 uncertain, 3 bad.
  undef93* {.at: 93.}: array[3, byte]
  blockType3* {.at: 96.}: uint8
  raw*: array[96, byte]      ## The block as read; `encode` rewrites only changed fields.
```

Position Block (96 bytes: 0x50, 0x51, 0x52); coordinates per the CRS (0x55 blocks). IEEE +Inf is used in practice for "not set".

### `SegdSourceDescription`

```nim fragment
SegdSourceDescription = object
  extFileNumber* {.at24(1).}: uint32 ## File number of the source event.
  sourceLineNumber* {.fix40(4).}: float64
  sourcePointNumber* {.fix40(9).}: float64
  sourcePointIndex* {.at: 14.}: uint8 ## 0 = not set.
  typeSpecific15* {.at: 15.}: array[4, byte] ## Bytes 15-18; meaning depends on the source type.
  sourceId* {.at: 19.}: uint8 ## 0 = not set.
  sourceSetNumber* {.at: 20.}: uint8 ## 0 = not set.
  reshootIndex* {.at: 21.}: uint8 ## 0 = first.
  groupIndex* {.at: 22.}: uint8
  depthIndex* {.at: 23.}: uint8 ## 0 is not allowed.
  offsetCrossline* {.at: 24.}: int16 ## cm; -32768 = unknown.
  offsetInline* {.at: 26.}: int16 ## cm; -32768 = unknown.
  typeSpecific28* {.at: 28.}: array[2, byte] ## Bytes 28-29: the source size (`size`).
  offsetDepth* {.at: 30.}: int16 ## cm, positive up; -32768 = unknown.
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Source Description block (0x15 vibrator, 0x16 explosive, 0x17 airgun, 0x18 watergun, 0x19 EM, 0x1F other). Bytes 15-18 and 28-29 are type-specific: see the accessors.

### `SegdAdditionalSourceInfo`

```nim fragment
SegdAdditionalSourceInfo = object
  time* {.at: 1.}: int64     ## SEG-D timestamp (GPS µs) of the source event.
  sourceStatus* {.at: 9.}: uint8 ## 0 unknown, 1 fired OK, 0x12-0x18 failures, 0xFF unknown error.
  sourceId* {.at: 10.}: uint8
  sourceMoving* {.at: 11.}: uint8 ## 1 = moving, 0 = stationary.
  errorDescription* {.at: 12.}: array[20, char]
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Additional Source Info (0x20; 0x1A in a 3.0 table typo).

### `SegdSensorInfo`

```nim fragment
SegdSensorInfo = object
  instrumentTestTime* {.at: 1.}: int64 ## SEG-D timestamp (GPS µs); 0 = not recorded.
  sensorSensitivity* {.at: 9.}: float32 ## Physical value = sample / sensitivity; 0 = unknown.
  instrumentTestResult* {.at: 13.}: uint8 ## 0 untested, 1 passed, 2 failed, 3 uncertain.
  serialNumber* {.at: 14.}: array[18, char]
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Sensor Info header extension (0x41).

### `SegdTimestampHeader`

```nim fragment
SegdTimestampHeader = object
  timeZeroOfData* {.at: 1.}: int64 ## SEG-D timestamp (µs) of the data's time zero; see the type.
  undef9* {.at: 9.}: array[23, byte]
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Timestamp header (0x42). Add the first timing word and sample skew for sample 0. The value is GPS microseconds in absolute mode and microseconds from record zero in relative mode.

### `SegdSensorCalibration`

```nim fragment
SegdSensorCalibration = object
  frequency1* {.at: 1.}: float32 ## 0 = triplet unused.
  amplitude1* {.at: 5.}: float32
  phase1* {.at: 9.}: float32
  frequency2* {.at: 13.}: float32 ## 0 = triplet unused.
  amplitude2* {.at: 17.}: float32
  phase2* {.at: 21.}: float32
  calibrationApplied* {.at: 25.}: uint8 ## 1 = the trace is already corrected.
  undef26* {.at: 26.}: array[6, byte]
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Sensor Calibration header (0x43): two (frequency, amplitude, phase) triplets.

### `SegdTimeDrift`

```nim fragment
SegdTimeDrift = object
  timeOfDeployment* {.at: 1.}: int64 ## SEG-D timestamp (GPS µs).
  timeOfRetrieval* {.at: 9.}: int64 ## SEG-D timestamp (GPS µs).
  timeOffsetDeployment* {.at: 17.}: int32 ## µs.
  timeOffsetRetrieval* {.at: 21.}: int32 ## µs.
  timeDriftCorrected* {.at: 25.}: uint8 ## 1 = corrected.
  correctionMethod* {.at: 26.}: uint8 ## 0 uncorrected, 1 linear (values in this header), 0xFF other.
  undef27* {.at: 27.}: array[5, byte]
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Time Drift header (0x44).

### `SegdOrientation`

```nim fragment
SegdOrientation = object
  rotationX* {.at: 1.}: float32 ## radians.
  rotationY* {.at: 5.}: float32
  rotationZ* {.at: 9.}: float32
  referenceOrientation* {.at: 13.}: float32
  timestamp* {.at: 17.}: int64 ## SEG-D timestamp (GPS µs) the rotation applies to; 0 = first sample.
  orientationType* {.at: 25.}: uint8 ## 0 unknown, 1 true north, 2 cable, 3 sensor housing, 4 survey, 5 magnetic, 9
                                     ## other.
  refOrientationValid* {.at: 26.}: uint8 ## 1 = `referenceOrientation` is valid.
  rotationApplied* {.at: 27.}: uint8 ## 1 = the samples are already rotated.
  rotationNorthApplied* {.at: 28.}: uint8 ## 1 = already rotated to true north.
  undef29* {.at: 29.}: array[3, byte]
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

Orientation header (0x60): sensor attitude and the rotation flags used for multi-component data.

### `SegdTrailerDescription`

```nim fragment
SegdTrailerDescription = object
  trailerBlockType* {.at: 1.}: uint8
  asciiOrBinary* {.at: 2.}: uint8 ## 1 binary, 2 ASCII.
  zero3* {.at: 3.}: uint16
  blockSize* {.at: 5.}: uint32 ## 32-byte data blocks that follow.
  description* {.at: 9.}: array[16, char]
  zero25* {.at: 25.}: array[7, byte]
  blockType* {.at: 32.}: uint8
  raw*: array[SegdBlockSize, byte] ## The block as read; `encode` rewrites only changed fields.
```

General Trailer Description block (0x70).

### `SegdRev3Block`

```nim fragment
SegdRev3Block = SegdGeneralHeader2Rev3 | SegdGeneralHeader3 |
    SegdChannelSetDescriptorRev3 |
    SegdTraceHeaderExt1Rev3 |
    SegdPositionBlock |
    SegdSourceDescription |
    SegdAdditionalSourceInfo |
    SegdSensorInfo |
    SegdTimestampHeader |
    SegdSensorCalibration |
    SegdTimeDrift |
    SegdOrientation |
    SegdTrailerDescription
```

The typed Rev 3 blocks.

### `BlockTypeGeneralHeader2`

```nim fragment
BlockTypeGeneralHeader2 = 0x02'u8
```

General Header #2.

### `BlockTypeGeneralHeader3`

```nim fragment
BlockTypeGeneralHeader3 = 0x03'u8
```

General Header #3.

### `BlockTypeChannelSet1`

```nim fragment
BlockTypeChannelSet1 = 0x30'u8
```

First block of a channel set descriptor.

### `BlockTypeChannelSet2`

```nim fragment
BlockTypeChannelSet2 = 0x31'u8
```

Second block of a channel set descriptor.

### `BlockTypeChannelSet3`

```nim fragment
BlockTypeChannelSet3 = 0x32'u8
```

Third block of a channel set descriptor.

### `BlockTypeTraceHeaderExt1`

```nim fragment
BlockTypeTraceHeaderExt1 = 0x40'u8
```

Trace Header Extension #1.

### `BlockTypePosition1`

```nim fragment
BlockTypePosition1 = 0x50'u8
```

First block of a Position block.

### `BlockTypePosition2`

```nim fragment
BlockTypePosition2 = 0x51'u8
```

Second block of a Position block.

### `BlockTypePosition3`

```nim fragment
BlockTypePosition3 = 0x52'u8
```

Third block of a Position block.

### `BlockTypeCrs`

```nim fragment
BlockTypeCrs = 0x55'u8
```

Coordinate Reference System text.

### `BlockTypeOrientation`

```nim fragment
BlockTypeOrientation = 0x60'u8
```

Orientation header.

### `BlockTypeTrailerDescription`

```nim fragment
BlockTypeTrailerDescription = 0x70'u8
```

General Trailer Description.

### `segdGeneralHeader2Rev3Fields`

```nim fragment
segdGeneralHeader2Rev3Fields = [(name: "extFileNumber", specByte: 1, size: 3,
                                 kind: fkUInt, firstNibble: 0, nibbles: 6), (
    name: "extChannelSetsPerScanType", specByte: 4, size: 2, kind: fkUInt,
    firstNibble: 6, nibbles: 4), (name: "extExtendedHeaderBlocks", specByte: 6,
                                  size: 3, kind: fkUInt, firstNibble: 10,
                                  nibbles: 6), (name: "extSkewBlocks",
    specByte: 9, size: 2, kind: fkUInt, firstNibble: 16, nibbles: 4), (
    name: "revisionMajor", specByte: 11, size: 1, kind: fkUInt, firstNibble: 20,
    nibbles: 2), (name: "revisionMinor", specByte: 12, size: 1, kind: fkUInt,
                  firstNibble: 22, nibbles: 2), (name: "generalTrailerBlocks",
    specByte: 13, size: 4, kind: fkUInt, firstNibble: 24, nibbles: 8), (
    name: "extRecordLength", specByte: 17, size: 4, kind: fkUInt,
    firstNibble: 32, nibbles: 8), (name: "recordSetNumber", specByte: 21,
                                   size: 2, kind: fkUInt, firstNibble: 40,
                                   nibbles: 4), (name: "extAdditionalGhBlocks",
    specByte: 23, size: 2, kind: fkUInt, firstNibble: 44, nibbles: 4), (
    name: "dominantSamplingInterval", specByte: 25, size: 3, kind: fkUInt,
    firstNibble: 48, nibbles: 6), (name: "extExternalHeaderBlocks",
                                   specByte: 28, size: 3, kind: fkUInt,
                                   firstNibble: 54, nibbles: 6), (
    name: "undef31", specByte: 31, size: 1, kind: fkUInt, firstNibble: 60,
    nibbles: 2), (name: "blockType", specByte: 32, size: 1, kind: fkUInt,
                  firstNibble: 62, nibbles: 2)]
```

GH#2 (Rev 3) field table.

### `segdGeneralHeader3Fields`

```nim fragment
segdGeneralHeader3Fields = [(name: "timeZero", specByte: 1, size: 8,
                             kind: fkInt, firstNibble: 0, nibbles: 16), (
    name: "recordSize", specByte: 9, size: 8, kind: fkUInt, firstNibble: 16,
    nibbles: 16), (name: "dataSize", specByte: 17, size: 8, kind: fkUInt,
                   firstNibble: 32, nibbles: 16), (name: "headerSize",
    specByte: 25, size: 4, kind: fkUInt, firstNibble: 48, nibbles: 8), (
    name: "extendedRecordingMode", specByte: 29, size: 1, kind: fkUInt,
    firstNibble: 56, nibbles: 2), (name: "relativeTimeMode", specByte: 30,
                                   size: 1, kind: fkUInt, firstNibble: 58,
                                   nibbles: 2), (name: "undef31", specByte: 31,
    size: 1, kind: fkUInt, firstNibble: 60, nibbles: 2), (name: "blockType",
    specByte: 32, size: 1, kind: fkUInt, firstNibble: 62, nibbles: 2)]
```

GH#3 field table.

### `segdChannelSetDescriptorRev3Fields`

```nim fragment
segdChannelSetDescriptorRev3Fields = [(name: "scanTypeNumber", specByte: 1,
                                       size: 0, kind: fkBcd, firstNibble: 0,
                                       nibbles: 2), (name: "channelSetNumber",
    specByte: 2, size: 2, kind: fkUInt, firstNibble: 2, nibbles: 4), (
    name: "channelType", specByte: 4, size: 1, kind: fkUInt, firstNibble: 6,
    nibbles: 2), (name: "startTime", specByte: 5, size: 4, kind: fkInt,
                  firstNibble: 8, nibbles: 8), (name: "endTime", specByte: 9,
    size: 4, kind: fkInt, firstNibble: 16, nibbles: 8), (name: "numSamples",
    specByte: 13, size: 4, kind: fkUInt, firstNibble: 24, nibbles: 8), (
    name: "descaleMultiplier", specByte: 17, size: 4, kind: fkFloat,
    firstNibble: 32, nibbles: 8), (name: "channelsInSet", specByte: 21, size: 3,
                                   kind: fkUInt, firstNibble: 40, nibbles: 6), (
    name: "samplingInterval", specByte: 24, size: 3, kind: fkUInt,
    firstNibble: 46, nibbles: 6), (name: "arrayForming", specByte: 27, size: 1,
                                   kind: fkUInt, firstNibble: 52, nibbles: 2), (
    name: "traceHeaderExtensions", specByte: 28, size: 1, kind: fkUInt,
    firstNibble: 54, nibbles: 2), (name: "extendedHeaderFlag", specByte: 29,
                                   size: 0, kind: fkNibble, firstNibble: 56,
                                   nibbles: 1), (name: "channelGainControl",
    specByte: 29, size: 0, kind: fkNibble, firstNibble: 57, nibbles: 1), (
    name: "verticalStack", specByte: 30, size: 1, kind: fkUInt, firstNibble: 58,
    nibbles: 2), (name: "streamerNumber", specByte: 31, size: 1, kind: fkUInt,
                  firstNibble: 60, nibbles: 2), (name: "blockType1",
    specByte: 32, size: 1, kind: fkUInt, firstNibble: 62, nibbles: 2), (
    name: "aliasFilterFreq", specByte: 33, size: 4, kind: fkFloat,
    firstNibble: 64, nibbles: 8), (name: "lowCutFilterFreq", specByte: 37,
                                   size: 4, kind: fkFloat, firstNibble: 72,
                                   nibbles: 8), (name: "aliasFilterSlope",
    specByte: 41, size: 4, kind: fkFloat, firstNibble: 80, nibbles: 8), (
    name: "lowCutFilterSlope", specByte: 45, size: 4, kind: fkFloat,
    firstNibble: 88, nibbles: 8), (name: "notch1Freq", specByte: 49, size: 4,
                                   kind: fkFloat, firstNibble: 96, nibbles: 8), (
    name: "notch2Freq", specByte: 53, size: 4, kind: fkFloat, firstNibble: 104,
    nibbles: 8), (name: "notch3Freq", specByte: 57, size: 4, kind: fkFloat,
                  firstNibble: 112, nibbles: 8), (name: "filterPhase",
    specByte: 61, size: 1, kind: fkUInt, firstNibble: 120, nibbles: 2), (
    name: "physicalUnit", specByte: 62, size: 1, kind: fkUInt, firstNibble: 122,
    nibbles: 2), (name: "undef63", specByte: 63, size: 1, kind: fkUInt,
                  firstNibble: 124, nibbles: 2), (name: "blockType2",
    specByte: 64, size: 1, kind: fkUInt, firstNibble: 126, nibbles: 2), (
    name: "filterDelay", specByte: 65, size: 4, kind: fkUInt, firstNibble: 128,
    nibbles: 8), (name: "description", specByte: 69, size: 27, kind: fkText,
                  firstNibble: 136, nibbles: 54), (name: "blockType3",
    specByte: 96, size: 1, kind: fkUInt, firstNibble: 190, nibbles: 2)]
```

CSD (Rev 3) field table.

### `segdTraceHeaderExt1Rev3Fields`

```nim fragment
segdTraceHeaderExt1Rev3Fields = [(name: "receiverLineNumber", specByte: 1,
                                  size: 3, kind: fkInt, firstNibble: 0,
                                  nibbles: 6), (name: "receiverPointNumber",
    specByte: 4, size: 3, kind: fkInt, firstNibble: 6, nibbles: 6), (
    name: "receiverPointIndex", specByte: 7, size: 1, kind: fkInt,
    firstNibble: 12, nibbles: 2), (name: "reshootIndex", specByte: 8, size: 1,
                                   kind: fkUInt, firstNibble: 14, nibbles: 2), (
    name: "groupIndex", specByte: 9, size: 1, kind: fkUInt, firstNibble: 16,
    nibbles: 2), (name: "depthIndex", specByte: 10, size: 1, kind: fkUInt,
                  firstNibble: 18, nibbles: 2), (name: "extReceiverLineNumber",
    specByte: 11, size: 5, kind: fkFixed, firstNibble: 20, nibbles: 10), (
    name: "extReceiverPointNumber", specByte: 16, size: 5, kind: fkFixed,
    firstNibble: 30, nibbles: 10), (name: "sensorType", specByte: 21, size: 1,
                                    kind: fkUInt, firstNibble: 40, nibbles: 2), (
    name: "extTraceNumber", specByte: 22, size: 3, kind: fkUInt,
    firstNibble: 42, nibbles: 6), (name: "numSamples", specByte: 25, size: 4,
                                   kind: fkUInt, firstNibble: 48, nibbles: 8), (
    name: "sensorMoving", specByte: 29, size: 1, kind: fkUInt, firstNibble: 56,
    nibbles: 2), (name: "undef30", specByte: 30, size: 1, kind: fkUInt,
                  firstNibble: 58, nibbles: 2), (name: "physicalUnit",
    specByte: 31, size: 1, kind: fkUInt, firstNibble: 60, nibbles: 2), (
    name: "blockType", specByte: 32, size: 1, kind: fkUInt, firstNibble: 62,
    nibbles: 2)]
```

THE#1 (Rev 3) field table.

### `segdPositionBlockFields`

```nim fragment
segdPositionBlockFields = [(name: "timeOfPosition", specByte: 1, size: 8,
                            kind: fkInt, firstNibble: 0, nibbles: 16), (
    name: "timeOfMeasurement", specByte: 9, size: 8, kind: fkInt,
    firstNibble: 16, nibbles: 16), (name: "verticalError", specByte: 17,
                                    size: 4, kind: fkFloat, firstNibble: 32,
                                    nibbles: 8), (name: "horizErrorSemiMajor",
    specByte: 21, size: 4, kind: fkFloat, firstNibble: 40, nibbles: 8), (
    name: "horizErrorSemiMinor", specByte: 25, size: 4, kind: fkFloat,
    firstNibble: 48, nibbles: 8), (name: "horizErrorOrientation", specByte: 29,
                                   size: 2, kind: fkUInt, firstNibble: 56,
                                   nibbles: 4), (name: "positionType",
    specByte: 31, size: 1, kind: fkUInt, firstNibble: 60, nibbles: 2), (
    name: "blockType1", specByte: 32, size: 1, kind: fkUInt, firstNibble: 62,
    nibbles: 2), (name: "tuple1Coord1", specByte: 33, size: 8, kind: fkFloat,
                  firstNibble: 64, nibbles: 16), (name: "tuple1Coord2",
    specByte: 41, size: 8, kind: fkFloat, firstNibble: 80, nibbles: 16), (
    name: "tuple1Coord3", specByte: 49, size: 8, kind: fkFloat, firstNibble: 96,
    nibbles: 16), (name: "stanzaId1", specByte: 57, size: 2, kind: fkUInt,
                   firstNibble: 112, nibbles: 4), (name: "position1Valid",
    specByte: 59, size: 1, kind: fkUInt, firstNibble: 116, nibbles: 2), (
    name: "position1Quality", specByte: 60, size: 1, kind: fkUInt,
    firstNibble: 118, nibbles: 2), (name: "undef61", specByte: 61, size: 3,
                                    kind: fkBytes, firstNibble: 120, nibbles: 6), (
    name: "blockType2", specByte: 64, size: 1, kind: fkUInt, firstNibble: 126,
    nibbles: 2), (name: "tuple2Coord1", specByte: 65, size: 8, kind: fkFloat,
                  firstNibble: 128, nibbles: 16), (name: "tuple2Coord2",
    specByte: 73, size: 8, kind: fkFloat, firstNibble: 144, nibbles: 16), (
    name: "tuple2Coord3", specByte: 81, size: 8, kind: fkFloat,
    firstNibble: 160, nibbles: 16), (name: "stanzaId2", specByte: 89, size: 2,
                                     kind: fkUInt, firstNibble: 176, nibbles: 4), (
    name: "position2Valid", specByte: 91, size: 1, kind: fkUInt,
    firstNibble: 180, nibbles: 2), (name: "position2Quality", specByte: 92,
                                    size: 1, kind: fkUInt, firstNibble: 182,
                                    nibbles: 2), (name: "undef93", specByte: 93,
    size: 3, kind: fkBytes, firstNibble: 184, nibbles: 6), (name: "blockType3",
    specByte: 96, size: 1, kind: fkUInt, firstNibble: 190, nibbles: 2)]
```

Position block field table.

### `blockTypeName`

```nim fragment
func blockTypeName(t: uint8): string
```

The spec name of a block type (byte 32).

Raises nothing.

### `isUserBlock`

```nim fragment
func isUserBlock(t: uint8): bool
```

Block types 0xB0-0xFF are manufacturer or user defined.

Raises nothing.

### `isDefinedBlock`

```nim fragment
func isDefinedBlock(t: uint8): bool
```

True for a block type the spec defines (user types included).

Raises nothing.

### `blocks`

```nim fragment
iterator blocks(area: openArray[byte]): (int, uint8)
```

The 32-byte blocks of `area` as (byte offset, block type).

Raises nothing.

### `findBlock`

```nim fragment
func findBlock(area: openArray[byte]; blockType: uint8; start = 0): int
```

Byte offset of the first block of `blockType` at or after `start`, or -1.

Raises nothing.

### `blockText`

```nim fragment
func blockText(b: openArray[byte]; first = 1; last = 31): string
```

ASCII text of bytes `first`..`last` (1-based) of a block, NULs dropped and trimmed.

Raises nothing.

### `descriptionText`

```nim fragment
func descriptionText(c: SegdChannelSetDescriptorRev3): string
```

The descriptor's description (bytes 69-95), NULs dropped and trimmed.

Raises nothing.

### `crsText`

```nim fragment
func crsText(area: openArray[byte]): string
```

The Coordinate Reference System text: bytes 1-31 of every 0x55 block of `area`, concatenated (one Location Data stanza may span many blocks).

Raises nothing.

### `CrsTextFormat`

```nim fragment
CrsTextFormat = enum
  ctNone = "none",          ## No CRS text.
  ctStanza = "stanza",      ## SEG Location Data stanzas (3.0; deprecated in 3.1).
  ctP1_11 = "P1/11",        ## OGP P1/11 header records (3.1 App. D1).
  ctUnknown = "unknown"      ## Text in neither format.
```

The format of a record's CRS text (`crsFormat`).

### `crsFormat`

```nim fragment
func crsFormat(text: string): CrsTextFormat
```

Which format a `crsText` is in (`segd_rev3_1_delta.md` §6.3): text starting with `((OGP:P1/11 CRS))` (case and blanks ignored) is P1/11, `((SEG:` starts a stanza. Position blocks' bytes 57-58 / 89-90 then name a P1/11 CRS number or a stanza ID.

Raises nothing.

### `channelSetsPerScanType`

```nim fragment
func channelSetsPerScanType(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): int
```

Channel sets per scan type: GH#1's, or GH#2's extended count when it is `FF`.

Raises nothing.

### `skewBlocks`

```nim fragment
func skewBlocks(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): int
```

Skew blocks per scan type: GH#1's, or GH#2's extended count when it is `FF`.

Raises nothing.

### `extendedHeaderBlocks`

```nim fragment
func extendedHeaderBlocks(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): int
```

Extended header blocks: GH#1's, or GH#2's extended count when it is `FF`.

Raises nothing.

### `externalHeaderBlocks`

```nim fragment
func externalHeaderBlocks(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): int
```

External header blocks: GH#1's, or GH#2's extended count when it is `FF`.

Raises nothing.

### `generalHeaderCount`

```nim fragment
func generalHeaderCount(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): int
```

General header blocks including #1.

Raises nothing.

### `fileNumber`

```nim fragment
func fileNumber(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): int64
```

The file number: GH#1's BCD field, or GH#2's extended one when it is `FFFF`.

Raises nothing.

### `baseScanIntervalUs`

```nim fragment
func baseScanIntervalUs(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): float64
```

Base scan interval in µs (GH#1 byte 23 in 1/16 ms, or GH#2 bytes 25-27).

Raises nothing.

### `recordLengthUs`

```nim fragment
func recordLengthUs(g1: SegdGeneralHeader1; g2: SegdGeneralHeader2Rev3): float64
```

GH#1's BCD RR.R × 1.024 s (as in Rev 2; `segd_rev3_0_b.md` §3.1), or GH#2's µs when it is `FFF`. NaN when GH#1's field is not valid BCD.

Raises nothing.

### `traceNumber`

```nim fragment
func traceNumber(t: SegdTraceHeader; e: SegdTraceHeaderExt1Rev3): int64
```

The trace number: BCD bytes 5-6 of the demux header, or THE#1's extended one when they are `FFFF`.

Raises nothing.

### `receiverLine`

```nim fragment
func receiverLine(e: SegdTraceHeaderExt1Rev3): float64
```

Receiver line number, from the extended fixed-point field when bytes 1-3 are `FFFFFF`.

Raises nothing.

### `receiverPoint`

```nim fragment
func receiverPoint(e: SegdTraceHeaderExt1Rev3): float64
```

Receiver point number, from the extended fixed-point field when bytes 4-6 are `FFFFFF`.

Raises nothing.

### `traceBytes`

```nim fragment
func traceBytes(c: SegdChannelSetDescriptorRev3; dataBytes: int): int
```

Bytes of one trace of this set, given its sample data size.

Raises nothing.

### `phaseAngle`

```nim fragment
func phaseAngle(s: SegdSourceDescription): int16
```

Vibrator (0x15): phase angle, bytes 17-18.

Raises nothing.

### `vibratorType`

```nim fragment
func vibratorType(s: SegdSourceDescription): uint8
```

Vibrator (0x15): vibrator type, byte 16.

Raises nothing.

### `phaseControl`

```nim fragment
func phaseControl(s: SegdSourceDescription): uint8
```

Vibrator (0x15): phase control, byte 15.

Raises nothing.

### `depth`

```nim fragment
func depth(s: SegdSourceDescription): uint16
```

Explosive, airgun, watergun (0x16-0x18): depth, bytes 15-16.

Raises nothing.

### `size`

```nim fragment
func size(s: SegdSourceDescription): int32
```

Source size, bytes 28-29 (unsigned for vibrators, signed otherwise).

Raises nothing.

### `GpsEpochUnix`

```nim fragment
GpsEpochUnix = 315964800'i64
```

POSIX seconds of 1980-01-06T00:00:00.

### `gpsUsToUtcUs`

```nim fragment
proc gpsUsToUtcUs(gpsUs: int64): int64
```

UTC microseconds since 1970 of a SEG-D timestamp `gpsUs` (GPS microseconds since 1980-01-06), in integer arithmetic, never through float64 seconds. Before 1980-01-06 `gpsUs` is negative; table entries before the epoch apply, and GPS−UTC is 0 at the epoch. Inside an inserted leap second, `utcUsToGpsUs` of this result differs by one second (the round trip is not the identity). An input within one day of either `int64` end is not supported: this saturates to that end and raises nothing. A product that does not fit saturates the same way, so a release or danger build does not overflow. The offset is `currentLeapTable` (shipped complete through 2026-06-30; `useLeapTable` replaces it). After `checkedTo` the last offset is still used.

Raises nothing.

### `utcUsToGpsUs`

```nim fragment
proc utcUsToGpsUs(utcUs: int64): int64
```

The SEG-D timestamp (GPS microseconds since 1980-01-06) of UTC microseconds `utcUs` (since 1970), in integer arithmetic. Before 1980-01-06 the timestamp is negative; table entries before the epoch apply, and GPS−UTC is 0 at the epoch. Inside an inserted leap second, `gpsUsToUtcUs` of this result differs by one second. An input within one day of either `int64` end is not supported: this saturates to that end and raises nothing. A product that does not fit saturates the same way. The offset is `currentLeapTable`. After `checkedTo` the last offset is still used.

Raises nothing.

### `gpsMinusUtc`

```nim fragment
proc gpsMinusUtc(gpsUs: int64): int
```

GPS − UTC in whole seconds at `gpsUs`, a SEG-D timestamp (GPS microseconds since 1980-01-06, not microseconds since 1970). 18 since 2017-01-01 on the shipped table. Before 1980-01-06 the timestamp is negative and earlier table entries apply; at the epoch the offset is 0. Inside an inserted second, `utcUsToGpsUs(gpsUsToUtcUs(gpsUs))` differs from `gpsUs` by one second. An input within one day of either `int64` end is not supported: `gpsUsToUtcUs` saturates it, and this returns the offset at that end. The offset is `currentLeapTable`.

Raises nothing.

### `utcMinusGps`

```nim fragment
proc utcMinusGps(utcUs: int64): int
```

UTC − GPS in whole seconds at UTC microseconds `utcUs` (since 1970, POSIX). The inverse of `gpsMinusUtc`: `utcMinusGps(gpsUsToUtcUs(gpsUs)) == -gpsMinusUtc(gpsUs)`. Before 1980-01-06 earlier table entries apply, and the offset is 0 at the epoch. Inside an inserted second the GPS round trip is not the identity, by one second. An input within one day of either `int64` end is not supported; this raises nothing and returns the offset at that second.

Raises nothing.

### `timestampToUnix`

```nim fragment
proc timestampToUnix(ts: int64): float64
```

UTC POSIX seconds of a SEG-D timestamp (GPS µs). The seconds stay the historical two-step float expression, so a value already stored does not move, including inside an inserted leap second. The offset is `currentLeapTable` (the same table as the integer converters).

Raises nothing.

### `unixToTimestamp`

```nim fragment
proc unixToTimestamp(unix: float64): int64
```

The SEG-D timestamp (GPS µs) of UTC POSIX seconds `unix`. The offset comes from `utcUsToGpsUs`; the rounding stays the historical one.

Raises nothing.

### `generalHeaderUtc`

```nim fragment
func generalHeaderUtc(g1: SegdGeneralHeader1; century: int): float64
```

UTC POSIX seconds of GH#1's BCD date and time (1-second resolution), with its two-digit year in `century` (1900, 2000). NaN when a field is not valid BCD or is out of range.

Raises nothing.

### `generalHeaderUtc`

```nim fragment
func generalHeaderUtc(g1: SegdGeneralHeader1): float64
```

UTC POSIX seconds of GH#1's BCD date and time (1-second resolution), with its two-digit year read as 1950-2049: 50-99 are 19xx and 0-49 20xx, as the trace keys and the converters read it. NaN when a field is not valid BCD or is out of range. For another reading of the year, give the century.

Raises nothing.

### `TocHeaderSize`

```nim fragment
TocHeaderSize = 448
```

Bytes in a TOC file header.

### `TocEntrySize`

```nim fragment
TocEntrySize = 128
```

Bytes in a TOC entry.

### `TocIdentifier`

```nim fragment
TocIdentifier = "SEGD TOC FILE"
```

The text a TOC file starts with.

### `SegdTocEntry`

```nim fragment
SegdTocEntry = object
  mediaFileNumber*, recordWithinFile*, timeOfShot*, segdFileNumber*: string
  recordId*, recordSetNumber*, lineId*, userDefined*: string
```

One TOC entry: where a record is on the media. Fields are trimmed text (numbers stay text, as written).

### `SegdToc`

```nim fragment
SegdToc = object
  revision*, serialNumber*, clientId*, vesselCrewId*, country*, region*: string
  blockName*, surveyAreaName*, contractNumber*, licenseId*, surveyType*: string
  acquisitionContractor*, acquisitionDates*, jobId*, mediaSeqInRecordSet*: string
  dataTypeId*: string
  entries*: seq[SegdTocEntry]
  raw*: seq[byte]            ## The whole file as read.
```

A Table of Contents file.

### `isTocFile`

```nim fragment
func isTocFile(b: openArray[byte]): bool
```

True when `b` starts with `SEGD TOC FILE`.

Raises nothing.

### `tocEntryCount`

```nim fragment
func tocEntryCount(header: openArray[byte]): int
```

The entry count of a TOC header (bytes 439-448), -1 if not a number.

Raises: ValueError.

### `decodeToc`

```nim fragment
func decodeToc(b: openArray[byte]): SegdToc
```

Decodes a TOC file (header plus as many whole entries as `b` holds).

Raises nothing.

## parseSEG/segd/samples

SEG-D demultiplexed sample codecs on byte buffers (spec notes `segd_rev2_0.md` §5, `segd_rev3_0_a.md` §5, `segd_rev3_1_delta.md` §5). All formats are big-endian except Rev 3.1's 90xx, the little-endian twins of 8036/8038/8058/8080.

Decoders give the recorded value; multiply by `2^mpFactor` (Rev 2 CSD) for millivolts. Rev 2 multiplexed codes (0015 ... 0058) are not supported: `toSegdFormat` rejects them and readers keep such traces raw.

| Code | Format | Bytes |
| --- | --- | --- |
| 8015 | 20-bit binary exponent, one's complement fraction | 10 per 4 samples |
| 8022 / 8024 | quaternary exponent, one's complement 4 / 12-bit fraction | 1 / 2 |
| 8042 / 8044 | hexadecimal exponent, sign-magnitude 5 / 13-bit fraction | 1 / 2 |
| 8048 | hexadecimal excess-64 (IBM-like, 23-bit fraction) | 4 |
| 8036 / 8038 | two's complement integer | 3 / 4 |
| 8058 / 8080 | IEEE single / double (8080 from Rev 3.0) | 4 / 8 |
| 9036 / 9038 / 9058 / 9080 | as 80xx, little-endian (Rev 3.1) | 3 / 4 / 4 / 8 |

### `SegdSampleFormat`

```nim fragment
SegdSampleFormat = enum
  sd8015 = 8015, sd8022 = 8022, sd8024 = 8024, sd8036 = 8036, sd8038 = 8038,
  sd8042 = 8042, sd8044 = 8044, sd8048 = 8048, sd8058 = 8058, sd8080 = 8080,
  sd9036 = 9036, sd9038 = 9038, sd9058 = 9058, sd9080 = 9080
```

A demultiplexed sample format, by its code (GH#1 bytes 3-4).

### `SegdSampleType`

```nim fragment
SegdSampleType = float32 | float64
```

Sample types the codecs decode into.

### `segdSampleFormats`

```nim fragment
segdSampleFormats = [sd8015, sd8022, sd8024, sd8036, sd8038, sd8042, sd8044,
                     sd8048, sd8058, sd8080, sd9036, sd9038, sd9058, sd9080]
```

Every supported code (the enum has holes and cannot be iterated).

### `isLittleEndian`

```nim fragment
func isLittleEndian(f: SegdSampleFormat): bool
```

The Rev 3.1 little-endian formats (90xx).

Raises nothing.

### `bigEndianOf`

```nim fragment
func bigEndianOf(f: SegdSampleFormat): SegdSampleFormat
```

The big-endian twin of a 90xx format (8036 for 9036, ...); `f` itself for the others.

Raises nothing.

### `toSegdFormat`

```nim fragment
func toSegdFormat(code: int): Option[SegdSampleFormat]
```

The sample format of a format code; none for undefined or multiplexed codes.

Raises nothing.

### `dataBytes`

```nim fragment
func dataBytes(f: SegdSampleFormat; samples: int): int
```

Bytes holding `samples` samples. 8015 packs 4 samples in 10 bytes; a count that is not a multiple of 4 (spec-invalid) is rounded up.

Raises nothing.

### `prefersFloat64`

```nim fragment
func prefersFloat64(f: SegdSampleFormat): bool
```

True when float32 would lose precision: 8080 and 32-bit integers.

Raises nothing.

### `decodeSamples`

```nim fragment
proc decodeSamples[T: SegdSampleType](f: SegdSampleFormat; src: openArray[byte];
                                      dst: var openArray[T];
                                      twosComplement8015 = false)
```

Decodes `dst.len` samples of format `f` from the start of `src`. `twosComplement8015` reads 8015 fractions as two's complement, as some field systems write them (the spec says one's complement). Raises `SegTruncatedError` if `src` is too short.

### `encodeSamples`

```nim fragment
proc encodeSamples[T: SegdSampleType](f: SegdSampleFormat; src: openArray[T];
                                      dst: var openArray[byte];
                                      twosComplement8015 = false)
```

Encodes `src` as format `f` into the start of `dst` (at least `dataBytes(f, src.len)` bytes). The exponent formats and 8048 quantize (rounding to nearest), the integer formats round. Raises `SegFormatError` for a value the format cannot hold, NaN and the infinities included (only the IEEE formats hold those): beyond ±32767 in 8015, ±15360 in 8022, ±16380 in 8024, 3968 and -3840 in 8042, 4095.5 and -4095 in 8044 (all ones is not a code), about ±7.237e75 in 8048, and the integer range in 8036 and 8038. Raises `ValueError` when `dst` is too short. `twosComplement8015` writes 8015 fractions as two's complement, the inverse of the decoders' option (the spec says one's complement); it reaches -32768.

## parseSEG/segd/writer

SEG-D writer for every revision: emits records read by `segd/reader` (or built in memory) to any `RecordSink`, in the record's own layout (Rev 0-2 or Rev 3).

Device structures (spec note `segd_rev2_0.md` §2.2):

- RECORD (the default, and every disk file without a FIXREC label): the record headers are one block, each trace is a block, the general trailer is a block. Disk sinks concatenate them.

- FIXREC (a label with `structure = FIXREC` and a block size): the record is cut into blocks of exactly that size, the last one zero-padded. A trace that fits in one block never crosses a block boundary (the rest of the block is zero-padded instead), per Rev 2.0 "block boundaries may not occur within a trace"; readers skip such padding. Rev 3 starts the first trace and the trailer on a block boundary.

Header blocks keep the bytes they were read from and re-encode only edited fields, so a stream read and written back is byte-identical.

Validation: output the reader could not decode as intended (counts that disagree with the blocks present, a trace whose size or extension count disagrees with its headers, an undefined format) is refused with `SegFormatError` unless `lenient`; then it is logged as a warning. Calls out of order (a trace without a record, a record inside a record, ...) raise `ValueError`.

### `MaxFixedBlock`

```nim fragment
MaxFixedBlock = 268435456
```

Largest FIXREC block size the writer accepts.

### `SegdWriteOptions`

```nim fragment
SegdWriteOptions = object
  lenient*: bool             ## Log problems instead of refusing to write.
  tapeMarkPerRecord*: bool   ## Write a tape mark after each record (tape only).
```

Options of `openSegdWriter`.

### `SegdWriter`

```nim fragment
SegdWriter = object
```

Move-only writer state; create with `openSegdWriter`. Writes raise `ValueError` after close and `IOError` after a sink write failure.

### `log`

```nim fragment
func log(w: SegdWriter): lent DiagLog
```

The problems logged so far (all of them warnings unless a write was refused).

Raises nothing.

### `openSegdWriter`

```nim fragment
proc openSegdWriter(sink: RecordSink; opts = SegdWriteOptions();
                    label = none(SegdStorageUnitLabel)): SegdWriter
```

Starts a SEG-D stream; with a `label`, writes the storage unit label first (its own block; padded to the block size for FIXREC). Raises `SegFormatError` for a label readers would not recognize.

Raises: ValueError, SegFormatError, CatchableError.

### `writeRecordHeaders`

```nim fragment
proc writeRecordHeaders(w: var SegdWriter; rec: SegdRecord)
```

Validates `rec` and writes its general headers, scan type headers, extended and external headers. Then write its traces and call `endRecord`. Raises `ValueError` while a record is in progress, and `SegFormatError` for a validation failure unless `lenient` (also for a record read with parts too large to hold, always). A format refusal names revision 1.0 for either Rev 1 header word, `00 01` or `01 00`.

Raises:  ValueError, IOError, SegFormatError, SegTruncatedError, CatchableError.

### `writeTrace`

```nim fragment
proc writeTrace(w: var SegdWriter; t: SegdTrace)
```

Validates and writes one trace of the current record. Raises `ValueError` without a record in progress, and `SegFormatError` for a validation failure unless `lenient`.

Raises: ValueError, IOError, SegFormatError, SegTruncatedError, CatchableError.

### `setRev3Trailer`

```nim fragment
proc setRev3Trailer(w: var SegdWriter; trailer: sink seq[byte])
```

Rev 3: replaces the general trailer (`trailerRev3`) of the record in progress, for a trailer known only after its traces. GH#2 and GH#3 were written with the record headers, so it must have the size they announce (`endRecord` checks). Raises `ValueError` without a Rev 3 record in progress.

Raises: ValueError, IOError.

### `endRecord`

```nim fragment
proc endRecord(w: var SegdWriter; trailer: openArray[SegdTrailerBlock] = [])
```

Finishes the record: checks the trace count (and, for Rev 3, the GH#3 sizes), writes the general trailer (Rev 0-2: `trailer`, or the record's own when empty; Rev 3: `trailerRev3`, set with `setRev3Trailer`; `trailer` is ignored), pads a FIXREC block and writes a tape mark if `tapeMarkPerRecord`. Raises `ValueError` without a record in progress, and `SegFormatError` for a validation failure unless `lenient`.

Raises:  ValueError, IOError, SegFormatError, SegTruncatedError, CatchableError, CatchableError.

### `computeRev3Sizes`

```nim fragment
proc computeRev3Sizes(rec: var SegdRecord; traces: openArray[SegdTrace])
```

Sets a Rev 3 record's GH#3 header, data and record sizes and its GH#2 trailer block count from its blocks and `traces` (for records built in memory). Raises `ValueError` for a record in the Rev 0-2 layout.

Raises: ValueError.

### `close`

```nim fragment
proc close(w: var SegdWriter)
```

Marks the end of data: two tape marks (one if a record just ended with one). Disk sinks ignore tape marks. The sink stays open. Raises `ValueError` while a record is in progress. After a sink write failure, closes the writer and raises `IOError` without writing. Repeated calls after the writer is closed do nothing.

Raises: IOError, ValueError, CatchableError.

### `writeSegd`

```nim fragment
proc writeSegd(sink: RecordSink; d: SegdData; opts = SegdWriteOptions()): DiagLog
```

Writes a whole in-memory stream (see `readSegd`); returns the writer log. Raises as the `SegdWriter` calls do; I/O errors propagate.

Raises:  ValueError, SegFormatError, CatchableError, IOError, SegTruncatedError.

## parseSEG/segy/binheader

SEG-Y binary file header: 400 bytes at file bytes 3201-3600 (spec notes `segy_rev1.md` §3.2, `segy_rev2_1.md` §3.2).

One type covers every revision. All 400 bytes are mapped, using the Rev 2.1 layout, so a decode/encode round trip is byte-identical for any revision and any content. The fields that Rev 2 added are meaningful only when `revision.major >= 2`; the `effective*` accessors apply that rule. The field names and byte numbers follow the spec notes.

Rev 2.0 differs from 2.1 only in bytes 3507-3510: one u32 maximum number of additional trace headers, where 2.1 has a u16 count plus a u16 survey type. `decodeBinaryHeader` and `encode` branch on the revision bytes for that.

### `BinaryHeaderSize`

```nim fragment
BinaryHeaderSize = 400
```

Bytes in the binary file header.

### `SegyRevision`

```nim fragment
SegyRevision = object
  major*, minor*: uint8
```

SEG-Y revision from bytes 3501 (major) and 3502 (minor). 0.0 is the traditional 1975 format.

### `SegyBinaryHeader`

```nim fragment
SegyBinaryHeader = object
  jobId* {.at: 3201.}: int32
  lineNumber* {.at: 3205.}: int32
  reelNumber* {.at: 3209.}: int32
  dataTracesPerEnsemble* {.at: 3213.}: int16
  auxTracesPerEnsemble* {.at: 3215.}: int16
  sampleInterval* {.at: 3217.}: uint16 ## µs (time), Hz or m/ft; primary trace set.
  sampleIntervalOrig* {.at: 3219.}: uint16 ## Of the original field recording.
  samplesPerTrace* {.at: 3221.}: uint16 ## Primary trace set.
  samplesPerTraceOrig* {.at: 3223.}: uint16 ## Of the original field recording.
  formatCode* {.at: 3225.}: int16 ## Data sample format code.
  ensembleFold* {.at: 3227.}: int16
  traceSorting* {.at: 3229.}: int16 ## 6 = common receiver point.
  verticalSumCode* {.at: 3231.}: int16
  sweepFreqStart* {.at: 3233.}: int16 ## Hz.
  sweepFreqEnd* {.at: 3235.}: int16 ## Hz.
  sweepLength* {.at: 3237.}: int16 ## ms.
  sweepType* {.at: 3239.}: int16
  sweepChannel* {.at: 3241.}: int16
  sweepTaperStart* {.at: 3243.}: int16 ## ms.
  sweepTaperEnd* {.at: 3245.}: int16 ## ms.
  taperType* {.at: 3247.}: int16
  correlated* {.at: 3249.}: int16 ## 1 = no, 2 = yes.
  binaryGainRecovered* {.at: 3251.}: int16 ## 1 = yes, 2 = no.
  amplitudeRecovery* {.at: 3253.}: int16
  measurementSystem* {.at: 3255.}: int16 ## 1 = meters, 2 = feet.
  impulsePolarity* {.at: 3257.}: int16
  vibratoryPolarity* {.at: 3259.}: int16
  extDataTracesPerEnsemble* {.at: 3261.}: uint32 ## Rev 2: overrides 3213 if non-zero.
  extAuxTracesPerEnsemble* {.at: 3265.}: uint32 ## Rev 2: overrides 3215 if non-zero.
  extSamplesPerTrace* {.at: 3269.}: uint32 ## Rev 2: overrides 3221 if non-zero.
  extSampleInterval* {.at: 3273.}: float64 ## Rev 2: overrides 3217 if non-zero.
  extSampleIntervalOrig* {.at: 3281.}: float64 ## Rev 2: overrides 3219 if non-zero.
  extSamplesPerTraceOrig* {.at: 3289.}: uint32 ## Rev 2: overrides 3223 if non-zero.
  extEnsembleFold* {.at: 3293.}: uint32 ## Rev 2: overrides 3227 if non-zero.
  byteOrderMarker* {.at: 3297.}: uint32 ## Rev 2: 0x01020304 written in the file's byte order; 0 before Rev 2.
  unassigned1* {.at: 3301.}: array[200, byte]
  segyMajor* {.at: 3501.}: uint8
  segyMinor* {.at: 3502.}: uint8
  fixedLengthTraces* {.at: 3503.}: int16 ## 1 = every trace has the file's ns and dt.
  numExtTextHeaders* {.at: 3505.}: int16 ## -1 = variable, ended by EndText.
  maxAddlTraceHeaders*: uint32 ## Maximum additional 240-byte trace headers per trace: u16 at 3507 in
                               ## Rev 2.1, u32 at 3507-3510 in Rev 2.0.
  surveyType*: uint16        ## Rev 2.1, byte 3509; 0 in Rev 2.0.
  timeBasisCode* {.at: 3511.}: int16
  numTraces* {.at: 3513.}: uint64 ## Rev 2: 0 = unknown.
  firstTraceOffset* {.at: 3521.}: uint64 ## Rev 2: 0 = unknown.
  numTrailerRecords* {.at: 3529.}: int32 ## Rev 2: -1 = unknown.
  unassigned2* {.at: 3533.}: array[68, byte]
```

The binary file header. Each field carries its spec byte number.

### `ByteOrderMarker`

```nim fragment
ByteOrderMarker = 0x01020304'u32
```

Value of bytes 3297-3300 in every byte order.

### `binaryHeaderFields`

```nim fragment
binaryHeaderFields = [(name: "jobId", specByte: 3201, size: 4, kind: fkInt,
                       firstNibble: 6400, nibbles: 8), (name: "lineNumber",
    specByte: 3205, size: 4, kind: fkInt, firstNibble: 6408, nibbles: 8), (
    name: "reelNumber", specByte: 3209, size: 4, kind: fkInt, firstNibble: 6416,
    nibbles: 8), (name: "dataTracesPerEnsemble", specByte: 3213, size: 2,
                  kind: fkInt, firstNibble: 6424, nibbles: 4), (
    name: "auxTracesPerEnsemble", specByte: 3215, size: 2, kind: fkInt,
    firstNibble: 6428, nibbles: 4), (name: "sampleInterval", specByte: 3217,
                                     size: 2, kind: fkUInt, firstNibble: 6432,
                                     nibbles: 4), (name: "sampleIntervalOrig",
    specByte: 3219, size: 2, kind: fkUInt, firstNibble: 6436, nibbles: 4), (
    name: "samplesPerTrace", specByte: 3221, size: 2, kind: fkUInt,
    firstNibble: 6440, nibbles: 4), (name: "samplesPerTraceOrig",
                                     specByte: 3223, size: 2, kind: fkUInt,
                                     firstNibble: 6444, nibbles: 4), (
    name: "formatCode", specByte: 3225, size: 2, kind: fkInt, firstNibble: 6448,
    nibbles: 4), (name: "ensembleFold", specByte: 3227, size: 2, kind: fkInt,
                  firstNibble: 6452, nibbles: 4), (name: "traceSorting",
    specByte: 3229, size: 2, kind: fkInt, firstNibble: 6456, nibbles: 4), (
    name: "verticalSumCode", specByte: 3231, size: 2, kind: fkInt,
    firstNibble: 6460, nibbles: 4), (name: "sweepFreqStart", specByte: 3233,
                                     size: 2, kind: fkInt, firstNibble: 6464,
                                     nibbles: 4), (name: "sweepFreqEnd",
    specByte: 3235, size: 2, kind: fkInt, firstNibble: 6468, nibbles: 4), (
    name: "sweepLength", specByte: 3237, size: 2, kind: fkInt,
    firstNibble: 6472, nibbles: 4), (name: "sweepType", specByte: 3239, size: 2,
                                     kind: fkInt, firstNibble: 6476, nibbles: 4), (
    name: "sweepChannel", specByte: 3241, size: 2, kind: fkInt,
    firstNibble: 6480, nibbles: 4), (name: "sweepTaperStart", specByte: 3243,
                                     size: 2, kind: fkInt, firstNibble: 6484,
                                     nibbles: 4), (name: "sweepTaperEnd",
    specByte: 3245, size: 2, kind: fkInt, firstNibble: 6488, nibbles: 4), (
    name: "taperType", specByte: 3247, size: 2, kind: fkInt, firstNibble: 6492,
    nibbles: 4), (name: "correlated", specByte: 3249, size: 2, kind: fkInt,
                  firstNibble: 6496, nibbles: 4), (name: "binaryGainRecovered",
    specByte: 3251, size: 2, kind: fkInt, firstNibble: 6500, nibbles: 4), (
    name: "amplitudeRecovery", specByte: 3253, size: 2, kind: fkInt,
    firstNibble: 6504, nibbles: 4), (name: "measurementSystem", specByte: 3255,
                                     size: 2, kind: fkInt, firstNibble: 6508,
                                     nibbles: 4), (name: "impulsePolarity",
    specByte: 3257, size: 2, kind: fkInt, firstNibble: 6512, nibbles: 4), (
    name: "vibratoryPolarity", specByte: 3259, size: 2, kind: fkInt,
    firstNibble: 6516, nibbles: 4), (name: "extDataTracesPerEnsemble",
                                     specByte: 3261, size: 4, kind: fkUInt,
                                     firstNibble: 6520, nibbles: 8), (
    name: "extAuxTracesPerEnsemble", specByte: 3265, size: 4, kind: fkUInt,
    firstNibble: 6528, nibbles: 8), (name: "extSamplesPerTrace", specByte: 3269,
                                     size: 4, kind: fkUInt, firstNibble: 6536,
                                     nibbles: 8), (name: "extSampleInterval",
    specByte: 3273, size: 8, kind: fkFloat, firstNibble: 6544, nibbles: 16), (
    name: "extSampleIntervalOrig", specByte: 3281, size: 8, kind: fkFloat,
    firstNibble: 6560, nibbles: 16), (name: "extSamplesPerTraceOrig",
                                      specByte: 3289, size: 4, kind: fkUInt,
                                      firstNibble: 6576, nibbles: 8), (
    name: "extEnsembleFold", specByte: 3293, size: 4, kind: fkUInt,
    firstNibble: 6584, nibbles: 8), (name: "byteOrderMarker", specByte: 3297,
                                     size: 4, kind: fkUInt, firstNibble: 6592,
                                     nibbles: 8), (name: "unassigned1",
    specByte: 3301, size: 200, kind: fkBytes, firstNibble: 6600, nibbles: 400), (
    name: "segyMajor", specByte: 3501, size: 1, kind: fkUInt, firstNibble: 7000,
    nibbles: 2), (name: "segyMinor", specByte: 3502, size: 1, kind: fkUInt,
                  firstNibble: 7002, nibbles: 2), (name: "fixedLengthTraces",
    specByte: 3503, size: 2, kind: fkInt, firstNibble: 7004, nibbles: 4), (
    name: "numExtTextHeaders", specByte: 3505, size: 2, kind: fkInt,
    firstNibble: 7008, nibbles: 4), (name: "timeBasisCode", specByte: 3511,
                                     size: 2, kind: fkInt, firstNibble: 7020,
                                     nibbles: 4), (name: "numTraces",
    specByte: 3513, size: 8, kind: fkUInt, firstNibble: 7024, nibbles: 16), (
    name: "firstTraceOffset", specByte: 3521, size: 8, kind: fkUInt,
    firstNibble: 7040, nibbles: 16), (name: "numTrailerRecords", specByte: 3529,
                                      size: 4, kind: fkInt, firstNibble: 7056,
                                      nibbles: 8), (name: "unassigned2",
    specByte: 3533, size: 68, kind: fkBytes, firstNibble: 7064, nibbles: 136)]
```

Layout of the `at` fields. 3507-3510 are handled separately.

### `revision`

```nim fragment
func revision(h: SegyBinaryHeader): SegyRevision
```

The revision as stored at bytes 3501-3502, whatever it says; see `rulesRevision` for the one whose rules apply.

Raises nothing.

### `revision=`

```nim fragment
func revision=(h: var SegyBinaryHeader; r: SegyRevision)
```

Sets bytes 3501-3502.

Raises nothing.

### `<`

```nim fragment
func `<`(a, b: SegyRevision): bool
```

Orders revisions by major, then minor number.

Raises nothing.

### `<=`

```nim fragment
func `<=`(a, b: SegyRevision): bool
```

Orders revisions by major, then minor number.

Raises nothing.

### `$`

```nim fragment
func `$`(r: SegyRevision): string
```

`major.minor`, e.g. `2.1`.

Raises nothing.

### `rulesRevision`

```nim fragment
func rulesRevision(h: SegyBinaryHeader): SegyRevision
```

The revision whose rules apply to the file, which may differ from the bytes at 3501-3502:
- `00 01`: Rev 1's u16 0x0100 written little-endian, read as 1.0;

- `00 02` / `01 02`: Rev 2.0 / 2.1 written as a swapped u16;

- 2.x with x > 1: a later 2.x, read as 2.1;

- a claimed Rev 1/2 whose fixed-length flag, extended count or Rev 2 byte-order marker make no sense: vendor data in a Rev 0 header;

- anything else undefined (e.g. blanks in a Rev 0 header): Rev 0 rules, which ignore bytes 3261-3600.

Raises nothing.

### `decodeBinaryHeader`

```nim fragment
func decodeBinaryHeader(b: openArray[byte]; order: ByteOrder): SegyBinaryHeader
```

Decodes a binary header from the first 400 bytes of `b` (file offset 3200), with numbers in `order`.

Raises: SegTruncatedError.

### `encode`

```nim fragment
func encode(h: SegyBinaryHeader; b: var openArray[byte]; order: ByteOrder)
```

Writes `h` to the first 400 bytes of `b`, with numbers in `order`. Outside Rev 2.0, `maxAddlTraceHeaders` is stored in 16 bits and saturates at 65535 (`validate` reports such values; only a lenient writer gets this far).

Raises nothing.

### `usableExtInterval`

```nim fragment
func usableExtInterval(x: float64): bool
```

Whether `x`, read from a Rev 2 extended sample interval (binary header bytes 3273-3280 and 3281-3288, Trace Header Extension 1 bytes 145-152), overrides its 16-bit field: when it is non-zero, as the standard says, and a number. A NaN there is damage, and the interval is then the 16-bit field's, not NaN. The binary header, the reader and the trace keys all decide with this.

Raises nothing.

### `effectiveSamplesPerTrace`

```nim fragment
func effectiveSamplesPerTrace(h: SegyBinaryHeader): uint32
```

Samples per trace of the primary trace set.

Raises nothing.

### `effectiveSampleInterval`

```nim fragment
func effectiveSampleInterval(h: SegyBinaryHeader): float64
```

Sample interval of the primary trace set (µs for time data): the Rev 2 extended interval when it is usable (`usableExtInterval`), else the 16-bit field.

Raises nothing.

### `effectiveSamplesPerTraceOrig`

```nim fragment
func effectiveSamplesPerTraceOrig(h: SegyBinaryHeader): uint32
```

Samples per trace of the original field recording.

Raises nothing.

### `effectiveSampleIntervalOrig`

```nim fragment
func effectiveSampleIntervalOrig(h: SegyBinaryHeader): float64
```

Sample interval of the original field recording.

Raises nothing.

### `effectiveDataTracesPerEnsemble`

```nim fragment
func effectiveDataTracesPerEnsemble(h: SegyBinaryHeader): int64
```

Data traces per ensemble.

Raises nothing.

### `effectiveAuxTracesPerEnsemble`

```nim fragment
func effectiveAuxTracesPerEnsemble(h: SegyBinaryHeader): int64
```

Auxiliary traces per ensemble.

Raises nothing.

### `effectiveEnsembleFold`

```nim fragment
func effectiveEnsembleFold(h: SegyBinaryHeader): int64
```

Ensemble fold.

Raises nothing.

### `bytesPerSample`

```nim fragment
func bytesPerSample(formatCode: int; rev: SegyRevision): int
```

Bytes per sample of `formatCode` in revision `rev`, or 0 if the code is not defined there. Codes 6, 7 and 9-16 exist from Rev 2 on.

Raises nothing.

### `validate`

```nim fragment
proc validate(h: SegyBinaryHeader; log: var DiagLog; severity = sevWarning;
              loc = Location(); headerOffset: int64 = 3200)
```

Reports spec violations in `h` to `log` at `severity`: readers use warnings, writers use errors. `loc` supplies the file name and record. Offsets are file offsets of the fields, given that the header starts at `headerOffset` (3328 when a tape label precedes the file).

Raises nothing.

### `ByteOrderDetection`

```nim fragment
ByteOrderDetection = object
  order*: ByteOrder
  fromMarker*: bool          ## The Rev 2 marker at 3297-3300 declared the order.
  plausible*: bool           ## The header decodes to plausible values in `order`.
```

Result of `detectByteOrder`.

### `detectByteOrder`

```nim fragment
func detectByteOrder(b: openArray[byte]): ByteOrderDetection
```

Detects the byte order of a binary header (the first 400 bytes of `b`). The Rev 2 marker decides when present; otherwise each order is scored on the plausibility of the format code, sample count and interval and other fields, and big-endian wins ties, then little-endian. Without the marker, pair-swapping is only recognized when the Rev 2 extended sample count is set, since it matches little-endian on every 16-bit field. `plausible` is false when even the best order has an undefined format code.

Raises: SegTruncatedError.

### `looksLikeBinaryHeader`

```nim fragment
func looksLikeBinaryHeader(b: openArray[byte]): bool
```

True when the first 400 bytes of `b` are a plausible binary header in some byte order (`detectByteOrder`): a defined format code, and a sample interval and a sample count above 0. It is what tells a SEG-Y file whose textual header is not `C` card text (blank, zero-filled, free text) from other data. False for fewer than 400 bytes.

Raises nothing.

## parseSEG/segy/exttext

SEG-Y extended textual file header: 3200-byte records after the binary header, holding stanzas (spec notes `segy_rev1.md` §3.3, `segy_rev2_1.md` §3.3, §6.3, §7.4). The same layout serves Rev 2 data trailers.

Records arrive one at a time (`add`), so the same code serves disk files and tape, where each record is one tape block. The walker is a streaming state machine: positions are offsets in the concatenated record stream, and record bytes are kept only up to `maxRetained`. Beyond that, stanzas and User Data attachments are still indexed, but their bytes must be read from the medium (see `reader.extractUserData`).

Stanza rules:

- a stanza header `((COMPANY:NAME[:CONTENTTYPE][:BYTES]))` starts a record (Rev 2.1) or, in Rev 0/1, any line (an 80-column card or the start after a line feed);

- a binary stanza (BYTES given) covers exactly that many bytes after its header, and its continuation records are never scanned for `((`;

- a User Data stanza (`((SEG:UserData))`, `((SEG:User Data ver 1.0))`, `((SEG:UserHeader))`) is a chain of XML description blocks, each followed by `blocksize` bytes of data, ending with zero padding. The chain is walked by `blocksize`, so attachment bytes are never scanned either;

- a text stanza runs to the next stanza header.

With a count of -1 the header ends with the `((SEG:EndText))` record.

### `Stanza`

```nim fragment
Stanza = object
  company*: string           ## Organization, e.g. `SEG`, as written (trimmed).
  name*: string              ## Data name, e.g. `Layout` or `Location Data ver 1.0`.
  contentType*: string       ## IANA media type, "" if absent.
  byteCount*: int            ## Declared data size of a binary stanza; -1 if not declared.
  encoding*: TextEncoding    ## Character set of the stanza header.
  headerStart*: int          ## Offset of `((`.
  dataStart*: int            ## Offset just after `))`.
  dataEnd*: int              ## Offset after the last data byte (padding included for text).
```

One stanza. Offsets are positions in the record stream.

### `UserDataBlock`

```nim fragment
UserDataBlock = object
  stanza*: int               ## Index of the containing stanza.
  version*: string           ## Description block format version ("1").
  blockSize*: int64          ## Data bytes.
  dataFormat*: string        ## e.g. `text-xml`, `bin-tar`, `bin-le-other`.
  dataLabel*: string         ## e.g. `ObsLog`; unique per creator.
  description*: string
  creationTime*: string      ## UTC `YYYY-MM-DD hh:mm:ssZ`.
  creator*: string
  dataVersion*: string       ## Defaults to "1".
  compression*: string       ## e.g. `gzip`; "" or `none` for uncompressed.
  descStart*: int            ## Stream offset of `<segydescblock>`.
  dataStart*: int            ## Stream offset of the first data byte.
  mediumOffset*: int64 ## File offset of the first data byte when the records were read from a
                       ## byte stream (disk); -1 otherwise.
  available*: int64 ## Data bytes actually inside the records (less than `blockSize` when
                    ## the block overruns the header or trailer; set by `finish`).
```

One User Data attachment (D-9): its description and where its bytes are.

### `UserDataItem`

```nim fragment
UserDataItem = object
  desc*: UserDataBlock       ## `blockSize` and the offsets are set by `addUserData`.
  data*: seq[byte]
```

One attachment for `addUserData`: its description and its bytes.

### `ExtTextIssue`

```nim fragment
ExtTextIssue = object
  pos*: int                  ## Stream offset.
  msg*: string
```

Something malformed found while walking the records.

### `ExtendedTextHeader`

```nim fragment
ExtendedTextHeader = object
  data*: seq[byte]           ## The records, concatenated, as far as retained (see `isComplete`).
  stanzas*: seq[Stanza]
  userData*: seq[UserDataBlock]
  issues*: seq[ExtTextIssue]
```

Extended textual header (or trailer) records, the stanzas and the User Data attachments found in them.

### `initExtendedTextHeader`

```nim fragment
func initExtendedTextHeader(rev1Lines = false; maxRetained = high(int)): ExtendedTextHeader
```

An empty extended header. `rev1Lines` enables the Rev 0/1 rule that a stanza may start on any line inside a record. Record bytes are kept while their total stays within `maxRetained`.

Raises nothing.

### `streamLimit=`

```nim fragment
func streamLimit=(h: var ExtendedTextHeader; limit: int64)
```

Declares where the medium ends, counted from the first record (a disk file's size minus the header's offset). Binary lengths reaching beyond it are reported as corrupt instead of swallowing the rest of the file.

Raises nothing.

### `recordCount`

```nim fragment
func recordCount(h: ExtendedTextHeader): int
```

Records added, whether retained in `data` or only indexed.

Raises nothing.

### `isComplete`

```nim fragment
func isComplete(h: ExtendedTextHeader): bool
```

True when `data` holds every record (nothing was dropped by `maxRetained`).

Raises nothing.

### `hasEndText`

```nim fragment
func hasEndText(h: ExtendedTextHeader): bool
```

True when the last record added is `((SEG:EndText))`.

Raises nothing.

### `inBinaryStanza`

```nim fragment
func inBinaryStanza(h: ExtendedTextHeader): bool
```

True while binary data (a binary stanza or a User Data block) continues into the next record.

Raises nothing.

### `inUserDataChain`

```nim fragment
func inUserDataChain(h: ExtendedTextHeader): bool
```

True while a User Data chain is open at the end of the records added.

Raises nothing.

### `normalizeStanzaName`

```nim fragment
func normalizeStanzaName(s: string): string
```

Upper case with spaces removed: the spec's matching rule.

Raises nothing.

### `key`

```nim fragment
func key(s: Stanza): string
```

Normalized `COMPANY:NAME`, e.g. `SEG:ENDTEXT` or `SEG:LOCATIONDATAVER1.0`.

Raises nothing.

### `isEndText`

```nim fragment
func isEndText(s: Stanza): bool
```

True for the `((SEG:EndText))` stanza.

Raises nothing.

### `isBinary`

```nim fragment
func isBinary(s: Stanza): bool
```

True for a binary stanza (its header declares a byte count).

Raises nothing.

### `isUserData`

```nim fragment
func isUserData(s: Stanza): bool
```

A D-9 User Data stanza (any of the spellings the spec uses).

Raises nothing.

### `startsStanza`

```nim fragment
func startsStanza(rec: openArray[byte]): bool
```

True when `rec` begins with a well-formed stanza header `((...))`.

Raises: ValueError.

### `continuesUserData`

```nim fragment
func continuesUserData(h: ExtendedTextHeader; rec: openArray[byte]): bool
```

True when `rec` would continue an open User Data chain: it starts with a description block, or it is text completing one split across records.

Raises nothing.

### `startsStanzaRecord`

```nim fragment
func startsStanzaRecord(rec: openArray[byte]): bool
```

True when `rec` plausibly is the first record of a stanza: a well-formed stanza header followed by text, by a User Data description block, or declaring a binary byte count. Used to tell trailer records from trace data, whose first bytes may look like `((` by chance.

Raises: ValueError.

### `add`

```nim fragment
proc add(h: var ExtendedTextHeader; rec: openArray[byte]; recOffset: int64 = -1)
```

Appends one 3200-byte record and indexes the stanzas and User Data blocks that start in it. `recOffset` is the record's file offset when reading a byte stream (disk), used for `UserDataBlock.mediumOffset`.

Raises: ValueError.

### `finish`

```nim fragment
proc finish(h: var ExtendedTextHeader)
```

Call after the last record: sets each User Data block's `available` bytes and reports blocks and binary stanzas that overrun the records, and a description block left unterminated.

Raises: ValueError.

### `needsMore`

```nim fragment
func needsMore(h: ExtendedTextHeader; count: int): bool
```

Whether more records belong to a header whose declared count is `count` (binary header bytes 3505-3506): exactly `count` records when positive, up to the EndText record when -1, none when 0 or below -1. Records inside binary data are never taken for EndText.

Raises nothing.

### `stanzaBytes`

```nim fragment
func stanzaBytes(h: ExtendedTextHeader; s: Stanza): seq[byte]
```

The stanza's data bytes, as far as retained.

Raises nothing.

### `stanzaText`

```nim fragment
func stanzaText(h: ExtendedTextHeader; s: Stanza): string
```

The stanza's data decoded with its header's character set, trailing blanks and NULs removed.

Raises nothing.

### `find`

```nim fragment
func find(h: ExtendedTextHeader; key: string): int
```

Index of the last stanza whose `key` matches `key` after normalization (the spec says the last one wins), or -1.

Raises nothing.

### `isRetained`

```nim fragment
func isRetained(h: ExtendedTextHeader; b: UserDataBlock): bool
```

True when the attachment's bytes are all in `data`.

Raises nothing.

### `userDataBytes`

```nim fragment
func userDataBytes(h: ExtendedTextHeader; b: UserDataBlock): seq[byte]
```

The attachment's bytes from memory. Raises `ValueError` if the block overruns the records (see `finish`) or was not retained (use `reader.extractUserData` on the file instead).

Raises: ValueError.

### `addStanza`

```nim fragment
proc addStanza(h: var ExtendedTextHeader; company, name: string;
               data: openArray[byte]; contentType = ""; binary = false;
               encoding = teAscii)
```

Appends a stanza starting on a new record, padded to whole records with blanks (text) or NULs (binary), per Rev 2.1. A binary stanza declares its byte count in the header.

Raises: ValueError.

### `addText`

```nim fragment
proc addText(h: var ExtendedTextHeader; company, name, text: string;
             contentType = ""; encoding = teAscii)
```

Appends a text stanza.

Raises: ValueError.

### `addEndText`

```nim fragment
proc addEndText(h: var ExtendedTextHeader; encoding = teAscii)
```

Appends the `((SEG:EndText))` record.

Raises: ValueError.

### `withoutEndText`

```nim fragment
proc withoutEndText(h: ExtendedTextHeader): ExtendedTextHeader
```

A copy of `h` without a final `((SEG:EndText))` record (as is when it has none), for stanzas to be appended in place before the record is put back with `addEndText`. `h` must hold all its records (`isComplete`), else `ValueError`. The records are indexed again.

Raises: ValueError.

### `stanzaRecordCount`

```nim fragment
func stanzaRecordCount(company, name: string; dataLen: int; contentType = "";
                       binary = false): int
```

The records `addStanza` appends for a stanza of `dataLen` data bytes (ASCII header, as `addStanza` writes by default): the header and data, padded to whole records.

Raises nothing.

### `toDescXml`

```nim fragment
func toDescXml(b: UserDataBlock): string
```

The description block for `b` (single-level XML, ASCII, lower-case tags).

Raises nothing.

### `addUserData`

```nim fragment
proc addUserData(h: var ExtendedTextHeader; items: openArray[UserDataItem];
                 stanzaName = "UserData")
```

Appends a User Data stanza holding `items`. Each description's `blockSize` is set from its data. The stanza starts on a new record and the last record is padded with zeros.

Raises: ValueError.

## parseSEG/segy/fields

Named trace header values resolved through the file's layout.

`fieldValue(file, trace, "iline")` reads the inline number from wherever the file keeps it: the standard bytes, a Layout stanza's bytes, or Trace Header Extension 1 when its value is non-zero, with scalars applied (`coor4` by `co_scal`, `elev4` by `ed_scal`, `time2` by `tm_scal`, `spnum4` by `sp_scal`). `geometry` collects the common values of a trace.

### `TraceGeometry`

```nim fragment
TraceGeometry = object
  fieldRecord*, channel*, energySourcePoint*: float64 ## Field record number, trace number in it, energy source point number.
  ensemble*, traceInEnsemble*: float64 ## CDP number and trace number within it.
  inline*, crossline*: float64 ## 3-D line numbers.
  offset*: float64           ## Source to receiver group distance, as stored (no scalar).
  sourceX*, sourceY*, groupX*, groupY*, cdpX*, cdpY*: float64 ## In the units `coordinateUnits` names.
  receiverElevation*, sourceSurfaceElevation*, sourceDepth*: float64 ## Receiver group elevation, surface elevation at the source, source depth.
  coordinateUnits*: float64  ## The header's code: 1 length, 2 arc seconds, 3 degrees, 4 DMS.
  shotpoint*: float64        ## Shotpoint number.
```

Common per-trace values, NaN where the layout has no entry (or the entry's header is absent). Coordinates and elevations are scaled. With the standard Rev 0 layout the inline, crossline, CDP X/Y and shotpoint values are NaN.

### `GeometryReader`

```nim fragment
GeometryReader = GeometryPlan
```

The layout lookups of `geometry`, resolved once per file: reading a trace's geometry then does no name lookups and no allocation.

### `fieldValue`

```nim fragment
proc fieldValue(f: SegyFile; t: SegyTrace; name: string): Option[float64]
```

Resolves the layout entry `name` (e.g. `iline`, `cdp_x`, `ffid`) for trace `t`, scaled; none if the layout has no applicable entry. For many traces of the common values, use a `GeometryReader`.

Raises nothing.

### `initGeometryReader`

```nim fragment
func initGeometryReader(f: SegyFile): GeometryReader
```

Resolves the file's layout for `geometry`.

Raises nothing.

### `timeBasis`

```nim fragment
func timeBasis(g: GeometryReader): int16
```

The file's time basis code (binary 3511-3512; 0 before Rev 2, where those bytes are unassigned). A trace's own code (bytes 167-168) overrides it when non-zero.

Raises nothing.

### `geometry`

```nim fragment
proc geometry(g: GeometryReader; t: SegyTrace): TraceGeometry
```

The common values of trace `t` of the file `g` was made for.

Raises nothing.

### `geometry`

```nim fragment
proc geometry(f: SegyFile; t: SegyTrace): TraceGeometry
```

The common values of trace `t`, resolved through the file's layout. For many traces, make one `initGeometryReader(f)` and use it instead.

Raises nothing.

## parseSEG/segy/layout

SEG-Y trace header layouts: the `((SEG:Layout:text/xml))` stanza (D-8, spec note `segy_rev2_1.md` §7.3) and the standard layouts of Rev 0, 1 and 2.

Many real files keep values in non-standard trace header bytes (e.g. the Inglewood sample stores the inline number at byte 13 and CDP X/Y at 73/77) and say so in a Layout stanza. The reader merges that stanza over the standard layout of the file's revision, so named values (`iline`, `cdp_x`, ...) come from the right bytes; see `fields.fieldValue` and `fields.geometry`.

Entry names follow the spec's Fig. 3 (`ffid`, `chan`, `iline`, `xline`, `sht_x`, `rec_y`, `cdp_x`, ...), lower case. `inline` is accepted for `iline` (D-8.1 uses both).

### `LayoutType`

```nim fragment
LayoutType = enum
  ltInt2 = "int2", ltInt4 = "int4", ltInt8 = "int8", ltUInt2 = "uint2",
  ltUInt4 = "uint4", ltUInt8 = "uint8", ltIbmFp = "ibmfp", ltIeee32 = "ieee32",
  ltIeee64 = "ieee64", ltLineTrc = "linetrc", ltReelTrc = "reeltrc", ## u32
  ltLineTrc8 = "linetrc8", ltReelTrc8 = "reeltrc8", ## u64
  ltCoor4 = "coor4",        ## i32 scaled by `co_scal`.
  ltElev4 = "elev4",        ## i32 scaled by `ed_scal`.
  ltTime2 = "time2",        ## i16 scaled by `tm_scal`.
  ltSpNum4 = "spnum4",      ## i32 scaled by `sp_scal`.
  ltScale6 = "scale6"        ## i32 mantissa × 10^(i16 exponent).
```

Entry value types (D-8 Table 13).

### `LayoutEntry`

```nim fragment
LayoutEntry = object
  name*: string              ## Lower case, e.g. `iline`.
  extension*: string         ## "" for the standard header, else the header name, e.g. `SEG00001`.
  bytePos*: int              ## 1-based byte within its 240-byte header.
  kind*: LayoutType
  ifNonZero*: bool           ## Overrides earlier entries of the same name only when non-zero.
  divisor*: int ## The stored number is this many times the value (0 and 1: it is the
                ## value): `divisor="100"` for a point number stored as 100.5 x 100 =
                ## 10050. The readers divide the stored number, so a whole result is exact.
                ## Read only: `writeGeometry` gives such a value no slot. Auxiliary traces
                ## get no receiver station from entries with a divisor.
```

Where one named value lives.

### `TraceLayout`

```nim fragment
TraceLayout = object
  name*: string
  desc*: string
  entries*: seq[LayoutEntry]
```

An ordered set of entries; for a repeated name the last applicable one wins.

### `size`

```nim fragment
func size(kind: LayoutType): int
```

Bytes occupied by a value of `kind`.

Raises nothing.

### `normalizeEntryName`

```nim fragment
func normalizeEntryName(s: string): string
```

Lower case, with `inline` mapped to `iline`.

Raises nothing.

### `standardLayout`

```nim fragment
func standardLayout(rev: SegyRevision): lent TraceLayout
```

The standard layout of a revision: Fig. 3 (Rev 2), Fig. 4 (Rev 1: without Extension 1) or Fig. 5 (Rev 0: bytes 1-179 only, times unscaled). Revisions after 2.1 get the Rev 2.1 layout.

Raises nothing.

### `parseLayout`

```nim fragment
proc parseLayout(xml: string): TraceLayout
```

Parses a D-8 layout document. Raises `ValueError` for malformed XML or entries (bad byte, unknown type, an entry that does not fit its header).

Raises: ValueError, ValueError.

### `merge`

```nim fragment
func merge(base, file: TraceLayout): TraceLayout
```

`file` (a Layout stanza) over `base` (a standard layout): file entries come last, so they win for their names, and base entries whose bytes a file entry reuses for something else are dropped (Inglewood puts CDP X at byte 73, so the standard `sht_x` there no longer applies).

Raises nothing.

### `entriesFor`

```nim fragment
iterator entriesFor(layout: TraceLayout; name: string): lent LayoutEntry
```

The entries for `name` (normalized, see `normalizeEntryName`) in order; the last applicable one wins.

Raises nothing.

## parseSEG/segy/reader

SEG-Y reader: a streaming walk over any `RecordSource` (disk file, tape image, tape device, memory), with every problem logged as a diagnostic.

```
var r = openSegy(openDiskSource("line.sgy"))
var t: SegyTrace
while r.readTrace(t):
  echo t.header.fieldRecord, " ", t.numSamples
echo r.log.toNif
```

The reader never raises on format problems. Header values that violate the spec are kept as read and logged; the read stops early only when it physically cannot go on (truncation, I/O failure, unknown trace length), which is logged as `fatal`.

Traces keep their raw sample bytes, so a read/write round trip is byte-identical; decode them into a Tensor with `decodeInto`. `readSegy` is a convenience that loads a whole (small) file. Large files should be walked trace by trace.

Spec rules applied (notes `segy_rev1.md` §6, `segy_rev2_1.md` §6):

- optional 128-byte tape label before the textual header (a separate tape record, or copied in front of a disk file);

- byte order from the Rev 2 marker, else inferred (logged as info);

- Rev 0 ignores bytes 3503-3506; Rev 2 `firstTraceOffset` overrides the extended header count;

- fixed-length flag 1 gives every trace the file's sample count and interval;

- a trace whose own sample count is 0 has the binary header's (a warning);

- Rev 2 additional trace headers (count from Ext1 bytes 157-158, else binary 3507), Ext1 sample count and interval overrides;

- a trace with no interval uses the binary header's, independently of how its sample count is determined;

- traces end at the declared trace count, at an Ext1 "last trace in file" flag, at a trailer record, at a tape mark or at the end of data.

### `TapeLabelSize`

```nim fragment
TapeLabelSize = 128
```

Bytes in a SEG-Y tape label.

### `MaxLayoutBytes`

```nim fragment
MaxLayoutBytes = 1048576
```

Larger Layout stanzas are ignored (with a warning).

### `DefaultMaxRetained`

```nim fragment
DefaultMaxRetained = 268435456
```

Extended header and trailer bytes kept in memory by default. Beyond it, stanzas and User Data are only indexed; extract attachments from disk.

### `SegyFile`

```nim fragment
SegyFile = object
  tapeLabel*: seq[byte]      ## Raw 128-byte label, or empty.
  text*: SegyTextHeader      ## The 3200-byte textual header.
  binary*: SegyBinaryHeader  ## The binary file header, decoded.
  revision*: SegyRevision ## The revision whose rules were applied (`rulesRevision`); the raw
                          ## bytes are `binary.revision`.
  extended*: ExtendedTextHeader ## Extended textual header records.
  trailer*: ExtendedTextHeader ## Rev 2 data trailer records.
  byteOrder*: ByteOrder      ## Byte order of binary fields and samples.
  byteOrderDeclared*: bool   ## The Rev 2 marker declared `byteOrder`.
  format*: Option[SampleFormat] ## None when the format code is undefined.
  firstTraceOffset*: int64   ## Medium offset of the first trace.
  stanzaNames*: seq[string] ## The entry names of the file's own Layout stanza: a vendor map's layout does
                            ## not replace them (`overlayLayout`).
  layout*: TraceLayout ## Effective trace header layout: the revision's standard layout with
                       ## the file's Layout stanza merged over it. Empty for files built in
                       ## memory (`layoutOf` then gives the standard layout).
```

The file-level part of a SEG-Y file.

### `SegyTrace`

```nim fragment
SegyTrace = object
  header*: SegyTraceHeader   ## The standard 240-byte trace header, decoded.
  hasExt1*: bool             ## The trace has Rev 2 additional headers.
  ext1*: SegyTraceHeaderExt1 ## Trace Header Extension 1, valid when `hasExt1`.
  proprietary*: seq[byte] ## Raw proprietary 240-byte headers after Ext1, in the file's byte order
                          ## (their layout is user-defined; see `headerBlockName`).
  numSamples*: int           ## Samples in `samples`.
  sampleInterval*: float64   ## Effective sample interval (µs for time data), or 0 when unspecified.
  samples*: seq[byte]        ## Raw sample bytes in the file's byte order.
  index*: int                ## 0-based trace index in the file.
  offset*: int64             ## Medium offset of the trace header.
```

One trace record. `readTrace` reuses the buffers of the `SegyTrace` it is given, so a loop over one variable allocates once.

### `SegyReader`

```nim fragment
SegyReader = object
```

Streaming reader state; create with `openSegy`.

### `file`

```nim fragment
func file(r: SegyReader): lent SegyFile
```

The file-level headers, filled by `openSegy`.

Raises nothing.

### `overlayLayout`

```nim fragment
proc overlayLayout(r: var SegyReader; entries: openArray[LayoutEntry]): bool
```

Puts `entries` over the file's layout as a Layout stanza's would be (`merge`): they win for their names, and standard entries on their bytes are dropped. An entry whose name the file's own Layout stanza defines is left out: the file says better than a map. For a vendor map's layout (`vendorLayout`), before any trace is read. Returns whether any entry went in.

Raises nothing.

### `log`

```nim fragment
func log(r: SegyReader): lent DiagLog
```

Every diagnostic of the read so far.

Raises nothing.

### `isBinaryAsRead`

```nim fragment
func isBinaryAsRead(f: SegyFile): bool
```

True when the binary header, encoded in `byteOrder`, is byte-identical to the one read from the file (false for files built in memory).

Raises nothing.

### `layoutOf`

```nim fragment
func layoutOf(f: SegyFile): lent TraceLayout
```

The file's effective layout, or the standard one of its revision for a file built in memory.

Raises nothing.

### `binaryAsRead`

```nim fragment
func binaryAsRead(f: SegyFile): lent seq[byte]
```

The raw binary header bytes as read (in `byteOrder`); empty for files
built in memory.

Raises nothing.

### `isExtendedAsRead`

```nim fragment
func isExtendedAsRead(f: SegyFile): bool
```

True when the extended textual records are unchanged since the read.

Raises nothing.

### `isTrailerAsRead`

```nim fragment
func isTrailerAsRead(f: SegyFile): bool
```

True when the trailer records are unchanged since the read (an empty trailer counts as unchanged for a file that was read).

Raises nothing.

### `openSegy`

```nim fragment
proc openSegy(src: RecordSource; maxRetained = DefaultMaxRetained;
              headersOnly = false): SegyReader
```

Reads the file headers from `src`, positioned at the start of a SEG-Y file. Check `log.isFatal` for a file whose traces cannot be read. Whatever headers were read before a failure are kept in `file`. Extended header and trailer bytes are held in memory up to `maxRetained` bytes each; beyond that they are only indexed.

With `headersOnly`, `readTrace` skips the sample bytes (seeking on disk, reading and discarding on tape): `samples` stays empty, `numSamples` and the offsets are set, and a trace cut short still ends the read.

Raises nothing.

### `readTrace`

```nim fragment
proc readTrace(r: var SegyReader; t: var SegyTrace): bool
```

Reads the next trace into `t`, reusing its buffers. Returns false when the traces have ended (or the read had to stop; see `log`). After the last trace, any data trailer is in `file.trailer`.

Raises nothing.

### `isDone`

```nim fragment
func isDone(r: SegyReader): bool
```

True once `readTrace` has returned false (or the headers could not be read).

Raises nothing.

### `headersOnly`

```nim fragment
func headersOnly(r: SegyReader): bool
```

True when the reader skips sample bytes (see `openSegy`).

Raises nothing.

### `tracesRead`

```nim fragment
func tracesRead(r: SegyReader): int
```

Traces read so far.

Raises nothing.

### `decodeInto`

```nim fragment
proc decodeInto[T: SampleType](file: SegyFile; trace: SegyTrace;
                               t: var Tensor[T]; row: int)
```

Decodes the trace's samples into row `row` of `t`. Raises like `decodeSamples` (`SegFormatError` for an undecodable format).

### `SegyData`

```nim fragment
SegyData = object
  file*: SegyFile            ## The file-level headers.
  traces*: seq[SegyTrace]    ## Every trace read, in file order.
  samples*: Tensor[float32] ## `[traces, maxSamples]`; shorter traces are zero-padded and
                            ## undecodable ones stay zero (each has a diagnostic).
  log*: DiagLog              ## The reader's diagnostics.
```

A whole SEG-Y file in memory: headers, raw traces and decoded samples.

### `readSegy`

```nim fragment
proc readSegy(src: RecordSource; maxRetained = DefaultMaxRetained;
              headersOnly = false): SegyData
```

Reads every trace of the SEG-Y file at the current position of `src` into memory. Meant for small files and tests; it holds the file twice (raw and decoded).

With `headersOnly`, every header is read and the sample bytes are skipped (seeking on disk): `samples` is `[traces, 0]` and each trace's `samples` is empty. This is the cheap way to scan a large file's headers.

Raises nothing.

### `readSegy`

```nim fragment
proc readSegy(path: string; maxRetained = DefaultMaxRetained;
              headersOnly = false): SegyData
```

Reads a SEG-Y disk file into memory; see `readSegy(RecordSource)`. A file that cannot be opened gives a fatal diagnostic.

Raises: CatchableError.

### `readSegyHeaders`

```nim fragment
proc readSegyHeaders(path: string; maxRetained = DefaultMaxRetained): SegyData
```

Every header of a SEG-Y disk file, samples skipped (`readSegy` with `headersOnly`).

Raises: CatchableError.

### `extractUserData`

```nim fragment
proc extractUserData(path: string; b: UserDataBlock; dest: string)
```

Copies a User Data attachment from the disk file `path` to the file `dest`, in 4 MB chunks, without holding it in memory. Raises `ValueError` if the attachment's file offset is unknown (it was read from tape) or the attachment exceeds its records, and `IOError` on I/O failure, the final flush and close of `dest` included, or a short file. Writes into an existing `dest`; a failed write leaves the file incomplete.

Raises: ValueError, IOError, IOError, IOError.

## parseSEG/segy/samples

SEG-Y sample codecs on byte buffers (spec notes `segy_rev1.md` §5, `segy_rev2_1.md` §5).

Decoders convert stored samples to `float32` or `float64` in a caller-provided buffer (e.g. a Tensor row), with no intermediate `seq`. Encoders convert back and refuse values that do not fit the format (`SegFormatError`: nothing is clamped). This module has no Arraymancer dependency; `model/tensors` builds on it.

In a non-big-endian file each sample is reordered like any header field. Pair-swapping is undefined for 3-byte samples (formats 7 and 15), which are rejected in that order.

### `SampleFormat`

```nim fragment
SampleFormat = enum
  sfIbm32 = 1,              ## IBM hexadecimal float, 4 bytes.
  sfInt32 = 2,              ## Two's complement, 4 bytes.
  sfInt16 = 3,              ## Two's complement, 2 bytes.
  sfFixedGain = 4,          ## Fixed point with gain (obsolete, Rev 0-1), 4 bytes.
  sfFloat32 = 5,            ## IEEE single, 4 bytes.
  sfFloat64 = 6,            ## IEEE double, 8 bytes (Rev 2).
  sfInt24 = 7,              ## Two's complement, 3 bytes (Rev 2).
  sfInt8 = 8,               ## Two's complement, 1 byte.
  sfInt64 = 9,              ## Two's complement, 8 bytes (Rev 2).
  sfUInt32 = 10,            ## Unsigned, 4 bytes (Rev 2).
  sfUInt16 = 11,            ## Unsigned, 2 bytes (Rev 2).
  sfUInt64 = 12,            ## Unsigned, 8 bytes (Rev 2).
  sfUInt24 = 15,            ## Unsigned, 3 bytes (Rev 2).
  sfUInt8 = 16               ## Unsigned, 1 byte (Rev 2).
```

SEG-Y data sample format codes (binary header bytes 3225-3226).

### `SampleType`

```nim fragment
SampleType = float32 | float64
```

The element types samples decode to.

### `definedSampleFormats`

```nim fragment
definedSampleFormats = [sfIbm32, sfInt32, sfInt16, sfFixedGain, sfFloat32,
                        sfFloat64, sfInt24, sfInt8, sfInt64, sfUInt32, sfUInt16,
                        sfUInt64, sfUInt24, sfUInt8]
```

Every format code, in code order (codes 13 and 14 are undefined, so the enum has holes and cannot be iterated directly).

### `toSampleFormat`

```nim fragment
func toSampleFormat(code: int): Option[SampleFormat]
```

Converts a format code; none if the code is not defined in any revision.

Raises nothing.

### `sampleSize`

```nim fragment
func sampleSize(f: SampleFormat): int
```

Bytes per stored sample.

Raises nothing.

### `isRev2Format`

```nim fragment
func isRev2Format(f: SampleFormat): bool
```

True for codes that SEG-Y Rev 0 and Rev 1 do not define.

Raises nothing.

### `prefersFloat64`

```nim fragment
func prefersFloat64(f: SampleFormat): bool
```

True when float32 cannot hold the format's values without losing precision in common data: 8-byte formats.

Raises nothing.

### `decodeSamples`

```nim fragment
proc decodeSamples[T: SampleType](f: SampleFormat; src: openArray[byte];
                                  dst: var openArray[T]; order = boBig)
```

Decodes `dst.len` samples of format `f` from the start of `src`. Raises `SegTruncatedError` if `src` is too short, and `SegFormatError` for a 3-byte format in pair-swapped order.

### `encodeSamples`

```nim fragment
proc encodeSamples[T: SampleType](f: SampleFormat; src: openArray[T];
                                  dst: var openArray[byte]; order = boBig)
```

Encodes `src` as format `f` into the start of `dst` (at least `src.len * sampleSize(f)` bytes). Integer formats round to nearest. Raises `SegFormatError` for a value the format cannot hold (NaN or out of range in an integer format or format 4; NaN, an infinity or a magnitude beyond about 7.237e75 in format 1, IBM float) and for a 3-byte format in pair-swapped order; `ValueError` when `dst` is too short. Format 1 goes through float32, except for doubles beyond its range; format 4 picks the largest gain per sample; the IEEE formats hold every value (a double beyond float32 becomes an infinity in format 5).

## parseSEG/segy/textheader

SEG-Y textual file header: 3200 bytes, 40 card images of 80 columns, EBCDIC or ASCII (spec note `segy_rev1.md` §3.1, `segy_rev2_1.md` §3.1).

The raw bytes are kept as read, so a round trip is byte-identical whatever the content. Text is exposed as Latin-1 strings. Text blocks are never byte-swapped. `checkTextHeader` reports faults in lines a caller means to write as this header; it never raises and never changes the lines.

### `TextHeaderSize`

```nim fragment
TextHeaderSize = 3200
```

Bytes in a textual header or extended textual record.

### `CardWidth`

```nim fragment
CardWidth = 80
```

Columns per card image.

### `CardCount`

```nim fragment
CardCount = 40
```

Card images in the textual file header.

### `TextEncoding`

```nim fragment
TextEncoding = enum
  teEbcdic = "ebcdic",      ## IBM code page 037 (the traditional encoding).
  teAscii = "ascii"          ## ASCII / Latin-1 (allowed since Rev 1).
```

Character set of a text block.

### `CardNumber`

```nim fragment
CardNumber = range[1 .. CardCount]
```

A 1-based card image number.

### `SegyTextHeader`

```nim fragment
SegyTextHeader = object
  data*: array[TextHeaderSize, byte] ## Raw bytes as stored in the file.
  encoding*: TextEncoding    ## Character set of `data`.
```

A 3200-byte textual file header.

### `detectTextEncoding`

```nim fragment
func detectTextEncoding(b: openArray[byte]): TextEncoding
```

Detects the character set of a text block. A leading `C` decides it (EBCDIC 0xC3, ASCII 0x43); otherwise the set under which more bytes are printable wins, with ties going to EBCDIC.

Raises nothing.

### `looksLikeText`

```nim fragment
func looksLikeText(b: openArray[byte]): bool
```

True when at least 90% of `b` is printable text in ASCII or in EBCDIC (line ends and tabs included), or when `b` is all blanks or NULs (padding). Used to tell text records from binary trace data.

Raises nothing.

### `decodeText`

```nim fragment
func decodeText(b: openArray[byte]; encoding: TextEncoding): string
```

Decodes text bytes to a Latin-1 string.

Raises nothing.

### `encodeText`

```nim fragment
func encodeText(s: openArray[char]; encoding: TextEncoding): seq[byte]
```

Encodes a Latin-1 string to text bytes.

Raises nothing.

### `cardPrefix`

```nim fragment
func cardPrefix(n: CardNumber): string
```

The standard columns 1-4 of card `n`: `C`, the right-justified card number and a blank, e.g. `"C 1 "` or `"C40 "`.

Raises nothing.

### `decodeTextHeader`

```nim fragment
func decodeTextHeader(b: openArray[byte]): SegyTextHeader
```

Decodes a textual header from the first 3200 bytes of `b` and detects its character set.

Raises nothing.

### `encode`

```nim fragment
func encode(h: SegyTextHeader; b: var openArray[byte])
```

Writes the 3200 raw bytes of `h` to the start of `b`.

Raises nothing.

### `text=`

```nim fragment
proc text=(h: var SegyTextHeader; text: openArray[char])
```

Replaces the whole header with `text` in `h.encoding`, truncated or padded with blanks to 3200 characters. No card prefixes are added.

Raises nothing.

### `initTextHeader`

```nim fragment
func initTextHeader(encoding = teEbcdic): SegyTextHeader
```

A blank header whose cards carry only the standard prefixes `"C 1 "` .. `"C40 "`.

Raises nothing.

### `text`

```nim fragment
func text(h: SegyTextHeader): string
```

The whole header decoded to a 3200-character Latin-1 string.

Raises nothing.

### `card`

```nim fragment
func card(h: SegyTextHeader; n: CardNumber): string
```

Card image `n` (1-based), decoded to 80 Latin-1 characters.

Raises nothing.

### `setCard`

```nim fragment
proc setCard(h: var SegyTextHeader; n: CardNumber; text: openArray[char])
```

Replaces card `n` with `text`, truncated or padded with blanks to 80 columns. The caller supplies columns 1-4 (see `cardPrefix`).

Raises nothing.

### `TextHeaderFault`

```nim fragment
TextHeaderFault = enum
  thfTooManyLines,          ## More than 40 lines.
  thfLineTooLong,           ## A line longer than 80 characters.
  thfBadCharacter,          ## A character the encoding cannot hold.
  thfRevisionCard,          ## Card 39 does not name the revision (Rev 1 and later).
  thfEndMarker,             ## Card 40 is not an end marker (Rev 1 and later).
  thfReadBack                ## As written, the reader would misread the header.
```

One kind of fault `checkTextHeader` reports.

### `TextHeaderProblem`

```nim fragment
TextHeaderProblem = object
  line*: int                 ## 1-based line. `lines.len` when there are more than 40.
  kind*: TextHeaderFault
  message*: string
```

One fault in a textual header, as `checkTextHeader` reports it.

### `checkTextHeader`

```nim fragment
func checkTextHeader(lines: openArray[string]; revision: SegyRevision;
                     encoding = teEbcdic): seq[TextHeaderProblem]
```

Reports every fault in `lines` as a textual file header of `revision` in `encoding`. Never raises and never changes `lines`. A line may carry a `C01` prefix or not; neither is added or required.

Faults: more than 40 lines; a line over 80 characters; a character `encoding` cannot hold (ASCII: a byte outside 32..126; EBCDIC: a byte `encodeText` does not round-trip, which cp037 never does for Latin-1); for Rev 1 and later, card 39 not containing the revision name the standard writes (`SEG Y REV1`, or `SEG-Y_REV` plus `major.minor`) and card 40 containing neither `END TEXTUAL HEADER` nor `END EBCDIC`. When there is no length or character fault, the cards are padded and encoded as a writer would (the given encoding, the cards as given) and checked with the reader's own detection. A different detected encoding, or a block the reader would take for a tape label, is `thfReadBack` on line 1.

Raises nothing.

## parseSEG/segy/traceheader

SEG-Y standard trace header: the first 240 bytes of every trace record (spec notes `segy_rev1.md` §3.4, `segy_rev2_1.md` §3.4).

All 240 bytes are mapped, so a decode/encode round trip is byte-identical for any revision. In Rev 0, bytes 181-240 were free for vendor use: they still decode into the Rev 1+ fields and re-encode unchanged. Bytes 233-240 (`headerName`) are text and are never byte-swapped.

The Rev 2 Trace Header Extension 1 (`SEG00001`) is `SegyTraceHeaderExt1`, also fully mapped.

### `TraceHeaderSize`

```nim fragment
TraceHeaderSize = 240
```

Bytes in a standard trace header (and in each extension).

### `SegyTraceHeader`

```nim fragment
SegyTraceHeader = object
  traceSeqLine* {.at: 1.}: int32
  traceSeqFile* {.at: 5.}: int32
  fieldRecord* {.at: 9.}: int32
  traceNumberInField* {.at: 13.}: int32
  energySourcePoint* {.at: 17.}: int32
  ensembleNumber* {.at: 21.}: int32
  traceInEnsemble* {.at: 25.}: int32
  traceIdCode* {.at: 29.}: int16
  numVertSummed* {.at: 31.}: int16
  numHorzStacked* {.at: 33.}: int16
  dataUse* {.at: 35.}: int16 ## 1 = production, 2 = test.
  offset* {.at: 37.}: int32  ## Source to receiver group distance.
  receiverElevation* {.at: 41.}: int32 ## ×E.
  sourceSurfaceElevation* {.at: 45.}: int32 ## ×E.
  sourceDepth* {.at: 49.}: int32 ## ×E.
  receiverDatumElevation* {.at: 53.}: int32 ## ×E.
  sourceDatumElevation* {.at: 57.}: int32 ## ×E.
  sourceWaterDepth* {.at: 61.}: int32 ## ×E.
  groupWaterDepth* {.at: 65.}: int32 ## ×E.
  elevationScalar* {.at: 69.}: int16
  coordinateScalar* {.at: 71.}: int16
  sourceX* {.at: 73.}: int32 ## ×C.
  sourceY* {.at: 77.}: int32 ## ×C.
  groupX* {.at: 81.}: int32  ## ×C.
  groupY* {.at: 85.}: int32  ## ×C.
  coordinateUnits* {.at: 89.}: int16 ## 1 length, 2 arc seconds, 3 degrees, 4 DMS.
  weatheringVelocity* {.at: 91.}: int16
  subweatheringVelocity* {.at: 93.}: int16
  upholeTimeSource* {.at: 95.}: int16 ## ms ×T.
  upholeTimeGroup* {.at: 97.}: int16 ## ms ×T.
  sourceStatic* {.at: 99.}: int16 ## ms ×T.
  groupStatic* {.at: 101.}: int16 ## ms ×T.
  totalStatic* {.at: 103.}: int16 ## ms ×T.
  lagTimeA* {.at: 105.}: int16 ## ms ×T.
  lagTimeB* {.at: 107.}: int16 ## ms ×T.
  delayRecordingTime* {.at: 109.}: int16 ## ms ×T; may be negative.
  muteStart* {.at: 111.}: int16 ## ms ×T.
  muteEnd* {.at: 113.}: int16 ## ms ×T.
  numSamples* {.at: 115.}: uint16 ## Samples in this trace.
  sampleInterval* {.at: 117.}: uint16 ## µs (time), Hz or m/ft.
  gainType* {.at: 119.}: int16
  instrumentGainConstant* {.at: 121.}: int16 ## dB.
  instrumentInitialGain* {.at: 123.}: int16 ## dB.
  correlated* {.at: 125.}: int16 ## 1 = no, 2 = yes.
  sweepFreqStart* {.at: 127.}: int16 ## Hz.
  sweepFreqEnd* {.at: 129.}: int16 ## Hz.
  sweepLength* {.at: 131.}: int16 ## ms.
  sweepType* {.at: 133.}: int16
  sweepTaperStart* {.at: 135.}: int16 ## ms.
  sweepTaperEnd* {.at: 137.}: int16 ## ms.
  taperType* {.at: 139.}: int16
  aliasFilterFreq* {.at: 141.}: int16 ## Hz.
  aliasFilterSlope* {.at: 143.}: int16 ## dB/octave.
  notchFilterFreq* {.at: 145.}: int16 ## Hz.
  notchFilterSlope* {.at: 147.}: int16 ## dB/octave.
  lowCutFreq* {.at: 149.}: int16 ## Hz.
  highCutFreq* {.at: 151.}: int16 ## Hz.
  lowCutSlope* {.at: 153.}: int16 ## dB/octave.
  highCutSlope* {.at: 155.}: int16 ## dB/octave.
  year* {.at: 157.}: int16   ## 4 digits from Rev 1; Rev 0 may have 2.
  dayOfYear* {.at: 159.}: int16
  hour* {.at: 161.}: int16
  minute* {.at: 163.}: int16
  second* {.at: 165.}: int16
  timeBasisCode* {.at: 167.}: int16 ## 1 local, 2 GMT, 3 other, 4 UTC, 5 GPS.
  traceWeightingFactor* {.at: 169.}: int16 ## LSB = 2^-N volts.
  rollSwitchGroup* {.at: 171.}: int16
  firstTraceGroup* {.at: 173.}: int16
  lastTraceGroup* {.at: 175.}: int16
  gapSize* {.at: 177.}: int16
  overTravel* {.at: 179.}: int16 ## 1 down/behind, 2 up/ahead.
  cdpX* {.at: 181.}: int32   ## ×C.
  cdpY* {.at: 185.}: int32   ## ×C.
  inlineNumber* {.at: 189.}: int32
  crosslineNumber* {.at: 193.}: int32
  shotpointNumber* {.at: 197.}: int32 ## Scaled by `shotpointScalar`.
  shotpointScalar* {.at: 201.}: int16 ## 0 = not scaled.
  traceValueUnit* {.at: 203.}: int16
  transductionMantissa* {.at: 205.}: int32
  transductionExponent* {.at: 209.}: int16
  transductionUnits* {.at: 211.}: int16
  deviceTraceId* {.at: 213.}: int16
  timeScalar* {.at: 215.}: int16
  sourceTypeOrientation* {.at: 217.}: int16
  sourceEnergyDirVert* {.at: 219.}: int16 ## Tenths of a degree (Rev 2 layout).
  sourceEnergyDirXline* {.at: 221.}: int16 ## Tenths of a degree.
  sourceEnergyDirInline* {.at: 223.}: int16 ## Tenths of a degree.
  sourceMeasurementMantissa* {.at: 225.}: int32
  sourceMeasurementExponent* {.at: 229.}: int16
  sourceMeasurementUnit* {.at: 231.}: int16
  headerName* {.at: 233.}: array[8, char] ## Rev 2: `SEG00000` (ASCII or EBCDIC) or 8 zero bytes. Unassigned in Rev 1.
```

The standard trace header. Each field carries its spec byte number. Scalars: E = `elevationScalar`, C = `coordinateScalar`, T = `timeScalar`.

### `traceHeaderFields`

```nim fragment
traceHeaderFields = [(name: "traceSeqLine", specByte: 1, size: 4, kind: fkInt,
                      firstNibble: 0, nibbles: 8), (name: "traceSeqFile",
    specByte: 5, size: 4, kind: fkInt, firstNibble: 8, nibbles: 8), (
    name: "fieldRecord", specByte: 9, size: 4, kind: fkInt, firstNibble: 16,
    nibbles: 8), (name: "traceNumberInField", specByte: 13, size: 4,
                  kind: fkInt, firstNibble: 24, nibbles: 8), (
    name: "energySourcePoint", specByte: 17, size: 4, kind: fkInt,
    firstNibble: 32, nibbles: 8), (name: "ensembleNumber", specByte: 21,
                                   size: 4, kind: fkInt, firstNibble: 40,
                                   nibbles: 8), (name: "traceInEnsemble",
    specByte: 25, size: 4, kind: fkInt, firstNibble: 48, nibbles: 8), (
    name: "traceIdCode", specByte: 29, size: 2, kind: fkInt, firstNibble: 56,
    nibbles: 4), (name: "numVertSummed", specByte: 31, size: 2, kind: fkInt,
                  firstNibble: 60, nibbles: 4), (name: "numHorzStacked",
    specByte: 33, size: 2, kind: fkInt, firstNibble: 64, nibbles: 4), (
    name: "dataUse", specByte: 35, size: 2, kind: fkInt, firstNibble: 68,
    nibbles: 4), (name: "offset", specByte: 37, size: 4, kind: fkInt,
                  firstNibble: 72, nibbles: 8), (name: "receiverElevation",
    specByte: 41, size: 4, kind: fkInt, firstNibble: 80, nibbles: 8), (
    name: "sourceSurfaceElevation", specByte: 45, size: 4, kind: fkInt,
    firstNibble: 88, nibbles: 8), (name: "sourceDepth", specByte: 49, size: 4,
                                   kind: fkInt, firstNibble: 96, nibbles: 8), (
    name: "receiverDatumElevation", specByte: 53, size: 4, kind: fkInt,
    firstNibble: 104, nibbles: 8), (name: "sourceDatumElevation", specByte: 57,
                                    size: 4, kind: fkInt, firstNibble: 112,
                                    nibbles: 8), (name: "sourceWaterDepth",
    specByte: 61, size: 4, kind: fkInt, firstNibble: 120, nibbles: 8), (
    name: "groupWaterDepth", specByte: 65, size: 4, kind: fkInt,
    firstNibble: 128, nibbles: 8), (name: "elevationScalar", specByte: 69,
                                    size: 2, kind: fkInt, firstNibble: 136,
                                    nibbles: 4), (name: "coordinateScalar",
    specByte: 71, size: 2, kind: fkInt, firstNibble: 140, nibbles: 4), (
    name: "sourceX", specByte: 73, size: 4, kind: fkInt, firstNibble: 144,
    nibbles: 8), (name: "sourceY", specByte: 77, size: 4, kind: fkInt,
                  firstNibble: 152, nibbles: 8), (name: "groupX", specByte: 81,
    size: 4, kind: fkInt, firstNibble: 160, nibbles: 8), (name: "groupY",
    specByte: 85, size: 4, kind: fkInt, firstNibble: 168, nibbles: 8), (
    name: "coordinateUnits", specByte: 89, size: 2, kind: fkInt,
    firstNibble: 176, nibbles: 4), (name: "weatheringVelocity", specByte: 91,
                                    size: 2, kind: fkInt, firstNibble: 180,
                                    nibbles: 4), (name: "subweatheringVelocity",
    specByte: 93, size: 2, kind: fkInt, firstNibble: 184, nibbles: 4), (
    name: "upholeTimeSource", specByte: 95, size: 2, kind: fkInt,
    firstNibble: 188, nibbles: 4), (name: "upholeTimeGroup", specByte: 97,
                                    size: 2, kind: fkInt, firstNibble: 192,
                                    nibbles: 4), (name: "sourceStatic",
    specByte: 99, size: 2, kind: fkInt, firstNibble: 196, nibbles: 4), (
    name: "groupStatic", specByte: 101, size: 2, kind: fkInt, firstNibble: 200,
    nibbles: 4), (name: "totalStatic", specByte: 103, size: 2, kind: fkInt,
                  firstNibble: 204, nibbles: 4), (name: "lagTimeA",
    specByte: 105, size: 2, kind: fkInt, firstNibble: 208, nibbles: 4), (
    name: "lagTimeB", specByte: 107, size: 2, kind: fkInt, firstNibble: 212,
    nibbles: 4), (name: "delayRecordingTime", specByte: 109, size: 2,
                  kind: fkInt, firstNibble: 216, nibbles: 4), (
    name: "muteStart", specByte: 111, size: 2, kind: fkInt, firstNibble: 220,
    nibbles: 4), (name: "muteEnd", specByte: 113, size: 2, kind: fkInt,
                  firstNibble: 224, nibbles: 4), (name: "numSamples",
    specByte: 115, size: 2, kind: fkUInt, firstNibble: 228, nibbles: 4), (
    name: "sampleInterval", specByte: 117, size: 2, kind: fkUInt,
    firstNibble: 232, nibbles: 4), (name: "gainType", specByte: 119, size: 2,
                                    kind: fkInt, firstNibble: 236, nibbles: 4), (
    name: "instrumentGainConstant", specByte: 121, size: 2, kind: fkInt,
    firstNibble: 240, nibbles: 4), (name: "instrumentInitialGain",
                                    specByte: 123, size: 2, kind: fkInt,
                                    firstNibble: 244, nibbles: 4), (
    name: "correlated", specByte: 125, size: 2, kind: fkInt, firstNibble: 248,
    nibbles: 4), (name: "sweepFreqStart", specByte: 127, size: 2, kind: fkInt,
                  firstNibble: 252, nibbles: 4), (name: "sweepFreqEnd",
    specByte: 129, size: 2, kind: fkInt, firstNibble: 256, nibbles: 4), (
    name: "sweepLength", specByte: 131, size: 2, kind: fkInt, firstNibble: 260,
    nibbles: 4), (name: "sweepType", specByte: 133, size: 2, kind: fkInt,
                  firstNibble: 264, nibbles: 4), (name: "sweepTaperStart",
    specByte: 135, size: 2, kind: fkInt, firstNibble: 268, nibbles: 4), (
    name: "sweepTaperEnd", specByte: 137, size: 2, kind: fkInt,
    firstNibble: 272, nibbles: 4), (name: "taperType", specByte: 139, size: 2,
                                    kind: fkInt, firstNibble: 276, nibbles: 4), (
    name: "aliasFilterFreq", specByte: 141, size: 2, kind: fkInt,
    firstNibble: 280, nibbles: 4), (name: "aliasFilterSlope", specByte: 143,
                                    size: 2, kind: fkInt, firstNibble: 284,
                                    nibbles: 4), (name: "notchFilterFreq",
    specByte: 145, size: 2, kind: fkInt, firstNibble: 288, nibbles: 4), (
    name: "notchFilterSlope", specByte: 147, size: 2, kind: fkInt,
    firstNibble: 292, nibbles: 4), (name: "lowCutFreq", specByte: 149, size: 2,
                                    kind: fkInt, firstNibble: 296, nibbles: 4), (
    name: "highCutFreq", specByte: 151, size: 2, kind: fkInt, firstNibble: 300,
    nibbles: 4), (name: "lowCutSlope", specByte: 153, size: 2, kind: fkInt,
                  firstNibble: 304, nibbles: 4), (name: "highCutSlope",
    specByte: 155, size: 2, kind: fkInt, firstNibble: 308, nibbles: 4), (
    name: "year", specByte: 157, size: 2, kind: fkInt, firstNibble: 312,
    nibbles: 4), (name: "dayOfYear", specByte: 159, size: 2, kind: fkInt,
                  firstNibble: 316, nibbles: 4), (name: "hour", specByte: 161,
    size: 2, kind: fkInt, firstNibble: 320, nibbles: 4), (name: "minute",
    specByte: 163, size: 2, kind: fkInt, firstNibble: 324, nibbles: 4), (
    name: "second", specByte: 165, size: 2, kind: fkInt, firstNibble: 328,
    nibbles: 4), (name: "timeBasisCode", specByte: 167, size: 2, kind: fkInt,
                  firstNibble: 332, nibbles: 4), (name: "traceWeightingFactor",
    specByte: 169, size: 2, kind: fkInt, firstNibble: 336, nibbles: 4), (
    name: "rollSwitchGroup", specByte: 171, size: 2, kind: fkInt,
    firstNibble: 340, nibbles: 4), (name: "firstTraceGroup", specByte: 173,
                                    size: 2, kind: fkInt, firstNibble: 344,
                                    nibbles: 4), (name: "lastTraceGroup",
    specByte: 175, size: 2, kind: fkInt, firstNibble: 348, nibbles: 4), (
    name: "gapSize", specByte: 177, size: 2, kind: fkInt, firstNibble: 352,
    nibbles: 4), (name: "overTravel", specByte: 179, size: 2, kind: fkInt,
                  firstNibble: 356, nibbles: 4), (name: "cdpX", specByte: 181,
    size: 4, kind: fkInt, firstNibble: 360, nibbles: 8), (name: "cdpY",
    specByte: 185, size: 4, kind: fkInt, firstNibble: 368, nibbles: 8), (
    name: "inlineNumber", specByte: 189, size: 4, kind: fkInt, firstNibble: 376,
    nibbles: 8), (name: "crosslineNumber", specByte: 193, size: 4, kind: fkInt,
                  firstNibble: 384, nibbles: 8), (name: "shotpointNumber",
    specByte: 197, size: 4, kind: fkInt, firstNibble: 392, nibbles: 8), (
    name: "shotpointScalar", specByte: 201, size: 2, kind: fkInt,
    firstNibble: 400, nibbles: 4), (name: "traceValueUnit", specByte: 203,
                                    size: 2, kind: fkInt, firstNibble: 404,
                                    nibbles: 4), (name: "transductionMantissa",
    specByte: 205, size: 4, kind: fkInt, firstNibble: 408, nibbles: 8), (
    name: "transductionExponent", specByte: 209, size: 2, kind: fkInt,
    firstNibble: 416, nibbles: 4), (name: "transductionUnits", specByte: 211,
                                    size: 2, kind: fkInt, firstNibble: 420,
                                    nibbles: 4), (name: "deviceTraceId",
    specByte: 213, size: 2, kind: fkInt, firstNibble: 424, nibbles: 4), (
    name: "timeScalar", specByte: 215, size: 2, kind: fkInt, firstNibble: 428,
    nibbles: 4), (name: "sourceTypeOrientation", specByte: 217, size: 2,
                  kind: fkInt, firstNibble: 432, nibbles: 4), (
    name: "sourceEnergyDirVert", specByte: 219, size: 2, kind: fkInt,
    firstNibble: 436, nibbles: 4), (name: "sourceEnergyDirXline", specByte: 221,
                                    size: 2, kind: fkInt, firstNibble: 440,
                                    nibbles: 4), (name: "sourceEnergyDirInline",
    specByte: 223, size: 2, kind: fkInt, firstNibble: 444, nibbles: 4), (
    name: "sourceMeasurementMantissa", specByte: 225, size: 4, kind: fkInt,
    firstNibble: 448, nibbles: 8), (name: "sourceMeasurementExponent",
                                    specByte: 229, size: 2, kind: fkInt,
                                    firstNibble: 456, nibbles: 4), (
    name: "sourceMeasurementUnit", specByte: 231, size: 2, kind: fkInt,
    firstNibble: 460, nibbles: 4), (name: "headerName", specByte: 233, size: 8,
                                    kind: fkText, firstNibble: 464, nibbles: 16)]
```

Layout of the standard trace header.

### `decodeTraceHeader`

```nim fragment
func decodeTraceHeader(b: openArray[byte]; order: ByteOrder): SegyTraceHeader
```

Decodes a trace header from the first 240 bytes of `b`, with numbers in `order`.

Raises: SegTruncatedError.

### `encode`

```nim fragment
func encode(h: SegyTraceHeader; b: var openArray[byte]; order: ByteOrder)
```

Writes `h` to the first 240 bytes of `b`, with numbers in `order`.

Raises nothing.

### `applyScalar`

```nim fragment
func applyScalar(value: SomeNumber; scalar: int16): float64
```

Applies a SEG-Y scalar: positive multiplies, negative divides, 0 means 1.

### `scaleElevation`

```nim fragment
func scaleElevation(h: SegyTraceHeader; value: SomeNumber): float64
```

Applies the elevation scalar (bytes 69-70) to one of bytes 41-68.

### `scaleCoordinate`

```nim fragment
func scaleCoordinate(h: SegyTraceHeader; value: SomeNumber): float64
```

Applies the coordinate scalar (bytes 71-72) to one of bytes 73-88 or 181-188.

### `scaleTime`

```nim fragment
func scaleTime(h: SegyTraceHeader; value: SomeNumber): float64
```

Applies the time scalar (bytes 215-216) to one of bytes 95-114, giving ms.

### `shotpoint`

```nim fragment
func shotpoint(h: SegyTraceHeader): float64
```

The shotpoint number (197-200) with its scalar (201-202) applied.

Raises nothing.

### `SegyTraceHeaderExt1`

```nim fragment
SegyTraceHeaderExt1 = object
  extTraceSeqLine* {.at: 1.}: uint64
  extTraceSeqFile* {.at: 9.}: uint64
  extFieldRecord* {.at: 17.}: int64
  extEnsembleNumber* {.at: 25.}: int64
  extReceiverElevation* {.at: 33.}: float64
  receiverDepth* {.at: 41.}: float64 ## Below the receiver's surface; no std counterpart.
  extSourceSurfaceElevation* {.at: 49.}: float64
  extSourceDepth* {.at: 57.}: float64
  extReceiverDatumElevation* {.at: 65.}: float64
  extSourceDatumElevation* {.at: 73.}: float64
  extSourceWaterDepth* {.at: 81.}: float64
  extGroupWaterDepth* {.at: 89.}: float64
  extSourceX* {.at: 97.}: float64
  extSourceY* {.at: 105.}: float64
  extGroupX* {.at: 113.}: float64
  extGroupY* {.at: 121.}: float64
  extOffset* {.at: 129.}: float64
  extNumSamples* {.at: 137.}: uint32
  nanoseconds* {.at: 141.}: int32 ## Added to `second`; may be negative.
  extSampleInterval* {.at: 145.}: float64
  cableNumber* {.at: 153.}: int32 ## Cable, or recording device/sensor ID.
  numAddlTraceHeaders* {.at: 157.}: uint16 ## Including this one; 0 = binary 3507.
  lastTraceFlag* {.at: 159.}: uint16 ## 1 ensemble, 2 line, 4 file, 8 survey.
  extCdpX* {.at: 161.}: float64
  extCdpY* {.at: 169.}: float64
  reserved* {.at: 177.}: array[56, byte]
  headerName* {.at: 233.}: array[8, char] ## `SEG00001`, ASCII or EBCDIC.
```

Trace Header Extension 1 (`SEG00001`), the first additional 240-byte header of a Rev 2 trace. The `ext*` fields override their standard header counterparts when non-zero; the f64 fields are unscaled.

### `traceHeaderExt1Fields`

```nim fragment
traceHeaderExt1Fields = [(name: "extTraceSeqLine", specByte: 1, size: 8,
                          kind: fkUInt, firstNibble: 0, nibbles: 16), (
    name: "extTraceSeqFile", specByte: 9, size: 8, kind: fkUInt,
    firstNibble: 16, nibbles: 16), (name: "extFieldRecord", specByte: 17,
                                    size: 8, kind: fkInt, firstNibble: 32,
                                    nibbles: 16), (name: "extEnsembleNumber",
    specByte: 25, size: 8, kind: fkInt, firstNibble: 48, nibbles: 16), (
    name: "extReceiverElevation", specByte: 33, size: 8, kind: fkFloat,
    firstNibble: 64, nibbles: 16), (name: "receiverDepth", specByte: 41,
                                    size: 8, kind: fkFloat, firstNibble: 80,
                                    nibbles: 16), (
    name: "extSourceSurfaceElevation", specByte: 49, size: 8, kind: fkFloat,
    firstNibble: 96, nibbles: 16), (name: "extSourceDepth", specByte: 57,
                                    size: 8, kind: fkFloat, firstNibble: 112,
                                    nibbles: 16), (
    name: "extReceiverDatumElevation", specByte: 65, size: 8, kind: fkFloat,
    firstNibble: 128, nibbles: 16), (name: "extSourceDatumElevation",
                                     specByte: 73, size: 8, kind: fkFloat,
                                     firstNibble: 144, nibbles: 16), (
    name: "extSourceWaterDepth", specByte: 81, size: 8, kind: fkFloat,
    firstNibble: 160, nibbles: 16), (name: "extGroupWaterDepth", specByte: 89,
                                     size: 8, kind: fkFloat, firstNibble: 176,
                                     nibbles: 16), (name: "extSourceX",
    specByte: 97, size: 8, kind: fkFloat, firstNibble: 192, nibbles: 16), (
    name: "extSourceY", specByte: 105, size: 8, kind: fkFloat, firstNibble: 208,
    nibbles: 16), (name: "extGroupX", specByte: 113, size: 8, kind: fkFloat,
                   firstNibble: 224, nibbles: 16), (name: "extGroupY",
    specByte: 121, size: 8, kind: fkFloat, firstNibble: 240, nibbles: 16), (
    name: "extOffset", specByte: 129, size: 8, kind: fkFloat, firstNibble: 256,
    nibbles: 16), (name: "extNumSamples", specByte: 137, size: 4, kind: fkUInt,
                   firstNibble: 272, nibbles: 8), (name: "nanoseconds",
    specByte: 141, size: 4, kind: fkInt, firstNibble: 280, nibbles: 8), (
    name: "extSampleInterval", specByte: 145, size: 8, kind: fkFloat,
    firstNibble: 288, nibbles: 16), (name: "cableNumber", specByte: 153,
                                     size: 4, kind: fkInt, firstNibble: 304,
                                     nibbles: 8), (name: "numAddlTraceHeaders",
    specByte: 157, size: 2, kind: fkUInt, firstNibble: 312, nibbles: 4), (
    name: "lastTraceFlag", specByte: 159, size: 2, kind: fkUInt,
    firstNibble: 316, nibbles: 4), (name: "extCdpX", specByte: 161, size: 8,
                                    kind: fkFloat, firstNibble: 320, nibbles: 16), (
    name: "extCdpY", specByte: 169, size: 8, kind: fkFloat, firstNibble: 336,
    nibbles: 16), (name: "reserved", specByte: 177, size: 56, kind: fkBytes,
                   firstNibble: 352, nibbles: 112), (name: "headerName",
    specByte: 233, size: 8, kind: fkText, firstNibble: 464, nibbles: 16)]
```

Layout of Trace Header Extension 1.

### `LastInEnsemble`

```nim fragment
LastInEnsemble = 1'u16
```

`lastTraceFlag` bit: last trace of its ensemble.

### `LastInLine`

```nim fragment
LastInLine = 2'u16
```

`lastTraceFlag` bit: last trace of its line.

### `LastInFile`

```nim fragment
LastInFile = 4'u16
```

`lastTraceFlag` bit: last trace of the file (readers stop here).

### `LastInSurvey`

```nim fragment
LastInSurvey = 8'u16
```

`lastTraceFlag` bit: last trace of the survey.

### `decodeTraceHeaderExt1`

```nim fragment
func decodeTraceHeaderExt1(b: openArray[byte]; order: ByteOrder): SegyTraceHeaderExt1
```

Decodes Extension 1 from the first 240 bytes of `b`.

Raises: SegTruncatedError.

### `encode`

```nim fragment
func encode(h: SegyTraceHeaderExt1; b: var openArray[byte]; order: ByteOrder)
```

Writes Extension 1 to the first 240 bytes of `b`.

Raises nothing.

### `headerNameText`

```nim fragment
func headerNameText(h: SegyTraceHeader): string
```

`headerName` as text: ASCII as stored, EBCDIC decoded, or "" when it is all zero bytes.

Raises nothing.

### `headerNameText`

```nim fragment
func headerNameText(h: SegyTraceHeaderExt1): string
```

`headerName` as text (normally `SEG00001`).

Raises nothing.

### `initTraceHeaderExt1`

```nim fragment
func initTraceHeaderExt1(): SegyTraceHeaderExt1
```

An empty Extension 1 named `SEG00001` (ASCII).

Raises nothing.

### `headerBlockName`

```nim fragment
func headerBlockName(b: openArray[byte]): string
```

Name (bytes 233-240) of a raw 240-byte additional header, e.g. a proprietary extension; "" for zero bytes.

Raises nothing.

## parseSEG/segy/writer

SEG-Y writer: emits a `SegyFile` and its traces to any `RecordSink`.

Each SEG-Y record (tape label, textual header, binary header, each extended or trailer record, each trace) is written as one record, which is the unblocked tape layout; disk sinks simply concatenate them. A file read with `reader` and written back in its own byte order is byte-identical.

Validation comes first, in two classes:

- output that a reader could not decode correctly (counts that disagree with the records, sample counts that disagree with the data, ...) is refused with `SegFormatError` unless `lenient`;

- values the spec forbids but readers can cope with (little-endian Rev 0/1, a zero sample interval, an undefined revision, a missing EndText, ...) are warnings when they are unchanged from what was read, so any file can be written back as it came in, and errors when they are new or edited.

With `lenient`, every problem is a warning in `log`.

`byteOrder` chooses the output order (default: the file's). Header fields, Trace Header Extension 1 and samples are reordered; text blocks never are. Proprietary trace headers have no known layout: changing their byte order is refused unless lenient (they are then copied unchanged).

### `SegyWriteOptions`

```nim fragment
SegyWriteOptions = object
  byteOrder*: ByteOrder      ## Output byte order; set it from the file to keep the input order.
  lenient*: bool             ## Log validation problems instead of refusing to write.
```

Output settings of `openSegyWriter`; `initSegyWriteOptions` keeps the file's byte order.

### `SegyWriter`

```nim fragment
SegyWriter = object
```

Move-only writer state; create with `openSegyWriter`.

### `log`

```nim fragment
func log(w: SegyWriter): lent DiagLog
```

Every diagnostic of the write so far.

Raises nothing.

### `initSegyWriteOptions`

```nim fragment
func initSegyWriteOptions(file: SegyFile; lenient = false): SegyWriteOptions
```

Options that keep `file`'s byte order.

Raises nothing.

### `openSegyWriter`

```nim fragment
proc openSegyWriter(sink: RecordSink; file: SegyFile; opts: SegyWriteOptions): SegyWriter
```

Validates `file` and writes its tape label, textual, binary and extended textual headers. Raises `SegFormatError` if validation fails and `opts.lenient` is false; I/O errors propagate.

Raises: SegFormatError, CatchableError.

### `writeTrace`

```nim fragment
proc writeTrace(w: var SegyWriter; t: SegyTrace)
```

Validates and writes one trace record. Raises `SegFormatError` if the trace is inconsistent with the file headers (unless lenient) or cannot be expressed in the output byte order. Raises `ValueError` after close and `IOError` after a sink write failure.

Raises: ValueError, IOError, SegFormatError, CatchableError.

### `close`

```nim fragment
proc close(w: var SegyWriter; endOfData = true)
```

Writes the data trailer records, then a tape mark (two when `endOfData`, marking the end of recorded data). Disk sinks ignore tape marks. The sink stays open. Raises `SegFormatError` (unless lenient) when the number of traces written differs from a declared Rev 2 trace count. After a sink write failure, closes the writer and raises `IOError` without writing. Repeated calls after the writer is closed do nothing.

Raises: IOError, SegFormatError, CatchableError.

### `tracesWritten`

```nim fragment
func tracesWritten(w: SegyWriter): int
```

Traces written so far.

Raises nothing.

## parseSEG/survey/join

Joins survey geometry (SPS, SEG P1) to seismic traces.

A `SurveyGeometry` collects station coordinates (a `GeometryTable`) and the relations between field records and stations:

- **X records** (source domain, `rdSource`): channels of a source's field record → receivers;

- **O records** (receiver domain, `rdReceiver`): the X layout with the roles swapped, traces of a receiver's gather → sources. See `receiverRelations` to build them from X. Files ending in `.o`, `.o01` or `.ops` may use the X letter for these relations.

**Traces are matched by their stations** (line, point, index); the record number is a fallback for traces whose headers carry no station. `joinStations` fills the stations a header lacks, and never replaces one it has (header stations are the truth: field record numbers and channel numbers often differ from the relation file's). Per trace:

- source and receiver station in the header: nothing to fill;

- source station only: the X records **of that source station** give the receiver of the trace's channel (the record equal to the trace's own record number when there are several; else they must agree);

- receiver station only: the O gathers of that receiver station give the source likewise; without O records, the X relation of the trace's record and channel, only if its receiver is the header's;

- no station: the relation of the trace's record and channel (X, then O).

A relation is used only when it agrees with every station the header has. A station is known when both its line and its point are. A header with only one of them (e.g. a SEG-Y shotpoint without a line) has the station filled whole, when the relation agrees with the part the header has: the same value to 1/100, or the relation's as a whole number (an integer header field holds point 99.5 as 100; the survey's 99.5 then replaces it). A relation that contradicts the part (header shotpoint 2345, relation 13/99.5) is a conflict (`jmConflict`): nothing is filled, as for a whole station. `applySurvey` then takes coordinates from the table by station (`keys.applyGeometry`), then the offset and midpoint. A receiver row keeps its SPS point code: several codes at one station are matched by `sensorClass` (hydrophone last `H*`; geophone last `G*` else last `R*`; other last `R*` else last `G*`; else the later row). One row is taken as stored; `KL` and `PM` still replace the station. The row each class gets is decided when the rows are loaded. `pointCodeWarnings` derives, from the rows held, the stations where that choice is not clear; a join does not log and does not mutate the geometry. `receiverPointCode` is that code when the join would apply the row (not an auxiliary trace, and not a kept header position). Source rows are unchanged. Auxiliary traces are left alone. The channel → station step (2-4) assumes the recorder numbers channels as the relation file does; when headers carry both stations, channel numbers are never used.

Relations are stored as runs (one per X/O record), never expanded per channel. `relationRuns` yields them (a channel range on evenly spaced stations of one line), for code that walks a record station by station instead of asking per channel.

Line names that are not numbers (SPS 1.0, P1) go through the geometry's `lineNames` (a caller-supplied name → number map, see `mapLine`), then (with `trailingDigits`) the trailing digits of the name (`CLT4960` → 4960).

### `RelationDomain`

```nim fragment
RelationDomain = enum
  rdSource = "source",      ## X: a source's field record; channels → receivers.
  rdReceiver = "receiver"    ## O: a receiver's gather; traces → sources.
```

The domain of a relation record.

### `RelationRun`

```nim fragment
RelationRun = object
  fromChannel*: int64        ## The channel of the first station.
  toChannel*: int64          ## The last channel of the last station.
  channelStep*: int64        ## Channels from one station to the next.
  stations*: int             ## Stations in the run.
  components*: int ## Channels per station: 1, or `channelStep` in a multi-component
                   ## survey (`SurveyGeometry.multiComponent`).
  fixed*: StationKey         ## X: the record's source; O: the gather's receiver.
  line*: float64             ## The line of the run's stations (X: receivers; O: sources).
  firstPoint*, lastPoint*: float64 ## The points of the first and the last station.
  pointStep*: float64        ## Point increment per station: negative when descending, 0 for one.
  index*: int16              ## The point index of the run's stations.
```

One run of a record's relations (an X or O record of the survey file), as `relationRuns` yields it: `stations` evenly spaced stations of one line. Station `i` (0-based) is `station(run, i)`, at point `firstPoint + i * pointStep`. Its channel (for an O record: its trace in the gather) is `fromChannel + i * channelStep`, the first of `components` consecutive channels. A record whose last channel is not a station's first ends with its last whole station, here and in every lookup.

### `SurveyGeometry`

```nim fragment
SurveyGeometry = object
  table*: GeometryTable
  multiComponent*: bool ## X records with a channel increment k > 1 cover k consecutive
                        ## channels per station (components 1..k, SPS 1.0 §"X" note); else
                        ## only every k-th channel is in the run.
  tape*: string              ## Only X records of this field tape ("" = all).
  lineNames*: Table[string, float64] ## Text line name → line number (see `mapLine`).
  gridUnit*: GridUnit ## The unit of the station coordinates: the first SPS file's that gives
                      ## one (H20, H201); a later file with another is a warning (nothing is
                      ## rescaled). Write-back records it in SEG-Y output (`measurementSystem`).
  trailingDigits*: bool      ## Unmapped line names use their trailing digits.
```

Station coordinates and channel relations from survey files. Relations are kept per domain (X, O) at 56 bytes a run, and may be added in any order. A value: a copy does not share stations, coded rows or the log.

### `GeometryFields`

```nim fragment
GeometryFields = object
  sourceXy* = true           ## Source X/Y.
  receiverXy* = true         ## Receiver (group) X/Y.
  elevations* = true         ## Source and receiver elevation.
  midpoints* = true          ## Midpoint (SEG-Y CDP X/Y), with the coordinates.
  offsets* = true            ## Source-receiver offset (SEG-Y), with the coordinates.
  stations* = true           ## Source and receiver line, point and point index.
```

Which joined values are written to a file (`writeGeometry`, `copyWithGeometry`, `convertWithGeometry`); all by default.

### `StationRelation`

```nim fragment
StationRelation = object
  source*, receiver*: StationKey
  component*: int            ## 1-based within the station (multi-component), else 0.
```

The stations one channel of a field record (X) or one trace of a receiver gather (O) was recorded from.

### `JoinMatch`

```nim fragment
JoinMatch = enum
  jmStations = "by stations", ## Both stations were in the header.
  jmSource = "via the source", ## Receiver from the X records of the source station.
  jmReceiver = "via the receiver", ## Source from the O gathers of the receiver station.
  jmRecord = "by record number", ## Record and channel (no station, or checked by one).
  jmAmbiguous = "ambiguous", ## The station's records disagree on the channel.
  jmConflict = "conflicting", ## The relation contradicts a header station, or the line or point the
                               ## header has of one.
  jmUnmatched = "unmatched", ## No relation found.
  jmAuxiliary = "auxiliary"  ## Not seismic: left alone.
```

How `joinStations` matched a trace (see the module documentation).

### `JoinStats`

```nim fragment
JoinStats = object
  traces*: int               ## Traces seen.
  changed*: int              ## Traces whose keys changed.
  matches*: array[JoinMatch, int] ## Traces by how they matched.
  noSourceXy*, noReceiverXy*: int ## Seismic traces left without source / receiver coordinates (a
                                  ## station missing from the survey, or no station at all).
```

What `applySurvey` did to a file's traces.

### `log`

```nim fragment
func log(g: SurveyGeometry): lent DiagLog
```

Problems met while adding survey files, among them a station given
twice. Receiver point codes are not judged here: `pointCodeWarnings`
derives those warnings from the rows finally held. A join does not
append. A copy has its own log.

Raises nothing.

### `relationCount`

```nim fragment
func relationCount(g: SurveyGeometry; domain = rdSource): int
```

The number of relation runs (X records, or O records) loaded.

Raises nothing.

### `recordCount`

```nim fragment
func recordCount(g: SurveyGeometry; domain = rdSource): int
```

The number of field records (X) or gathers (O) that have relations: as many as `records` yields, without sorting them.

Raises nothing.

### `reserveRelations`

```nim fragment
proc reserveRelations(g: var SurveyGeometry; runs: int; domain = rdSource)
```

Room for `runs` more relation runs (X or O records) of `domain`, so that a large relation file's runs are not copied as their list grows (with Nim's allocator the memory of the copies stays with the program: a viewer reading an X file of 3 million records held about three times what it kept). `addSps(g, path)` reserves for the file's records itself.

Raises nothing.

### `initSurveyGeometry`

```nim fragment
func initSurveyGeometry(): SurveyGeometry
```

An empty geometry: no stations, no relations.

Raises nothing.

### `sourceCount`

```nim fragment
func sourceCount(g: SurveyGeometry): int
```

Source stations held.

Raises nothing.

### `receiverCount`

```nim fragment
func receiverCount(g: SurveyGeometry): int
```

Receiver stations held.

Raises nothing.

### `addSource`

```nim fragment
proc addSource(g: var SurveyGeometry; line, point: float64; index: int16;
               x, y: float64; z = NaN)
```

Adds or replaces a source station; index 0 matches any point index.

Raises nothing.

### `addReceiver`

```nim fragment
proc addReceiver(g: var SurveyGeometry; line, point: float64; index: int16;
                 x, y: float64; z = NaN)
```

Adds or replaces a receiver station; index 0 matches any point index. The station's rows from SPS, and their point codes, are dropped: this coordinate is the one `applySurvey` uses.

Raises nothing.

### `mapLine`

```nim fragment
proc mapLine(g: var SurveyGeometry; name: string; line: float64)
```

Maps a text line name (SPS 1.0, P1) to a line number, for the files added later. Raises `ValueError` for an empty name or a NaN line.

Raises: ValueError.

### `resolveLine`

```nim fragment
proc resolveLine(g: SurveyGeometry; name: string; numeric: float64): Option[
    float64]
```

The numeric line of a line field: its value when numeric, else the `lineNames` map, else (with `trailingDigits`) the trailing digits; none when none applies.

Raises: ValueError.

### `sameStation`

```nim fragment
func sameStation(a, b: StationKey): bool
```

Same line and point (to 1/100), and the same point index unless either is 0 (unknown: SEG-D headers often leave it 0 where survey files write 1).

Raises nothing.

### `relationDomainOf`

```nim fragment
func relationDomainOf(path: string): RelationDomain
```

The domain of the `X` records of a file, by its name: `rdReceiver` for a name ending in `.o`, `.o01` or `.ops` (any case), `rdSource` for any other. `O` records are receiver-domain whatever the name.

Raises nothing.

### `addSps`

```nim fragment
proc addSps(g: var SurveyGeometry; f: SpsFile; xDomain = rdSource)
```

Adds the stations (R and S records) and relations of `f`. `O` records are receiver-domain relations; `X` records are of `xDomain` (pass `rdReceiver` for O relations written as `X`, as in `.o`, `.o01` or `.ops` files). Grid coordinates are taken as they are (units of H20); z is the surface elevation. Records whose line or point cannot be made numeric are skipped, with one warning per line name. A source given before is replaced and reported. A receiver with the same point code is too; a different code is kept beside it, and decides which row each sensor class gets (`pointCodeWarnings` names the stations where that is not clear; nothing about point codes goes to `g.log`). `KL` and `PM` still replace the station. A warning when the later coordinates differ, an info when they are the same. Once `addP1` has added receivers, an index-1 receiver at another position than the index-0 one of its line and point gives a warning too (see `addP1`). A relation that shares the first channel of a station with an earlier one of its field record or gather gets a warning (component channels are not compared). It is compared with the first 1,024 of them; where a record has more and their channels overlap or interleave, one warning per file and record says that the check is not complete there. `g.log` gets the first few reports of each kind per file, then a count (the count names how many were not logged); line names and incomplete overlap checks are reported once each, however many there are.

Raises: ValueError.

### `addP1`

```nim fragment
proc addP1(g: var SurveyGeometry; f: P1File; elevation = false; kind = pkSource)
```

Adds the points of the P1 logical files in `f` as stations of `kind`. SEG P1 does not say whether its points are sources or receivers, so the caller does; neither the header's words nor the file's name are read for it. One call adds one kind: a file that holds both is added by a caller who splits it (`P1File.files`, or their records). The reshoot code is the point index (blank 0 = any, `A` 2, `B` 3, ...). Columns 62-66 are z only with `elevation` (the header says whether they hold elevation or water depth); otherwise z is unknown. A repeated source replaces the earlier row. A repeated receiver without a point code replaces the earlier uncoded row and is reported in `g.log`. A row with an SPS point code stays beside the P1 row at the same station, subject to the `addSps` rules for KL and PM. A blank reshoot code adds an index-0 station alongside the SPS station of index 1; a trace takes the one of its own index. If their positions differ (z counts only where both have one), `g.log` warns, with the same cap as for repeated receivers. Record numbers in the receiver reports count from zero across logical files.

Raises: ValueError.

### `addSps`

```nim fragment
proc addSps(g: var SurveyGeometry; path: string; opts = SpsOptions();
            xDomain = relationDomainOf(path))
```

Reads the SPS file (Rev 1.0 or 2.1) at `path` and adds it; its diagnostics go to `g.log`. By default, `relationDomainOf` assigns `X` records in `.o`, `.o01` and `.ops` files to the receiver domain. Uses the same overlap checks as the `SpsFile` overload. Raises `IOError` if the file cannot be read, and `ValueError` for column ranges in `opts` that fail `check` (`SpsOptions.pointColumns`, `relationColumns`: the fields where the caller says, as `readSps`). The records are read without their text (`SpsOptions.keepRaw` and `keepNames` are not used: nothing is written back from here).

Raises: ValueError, IOError, OSError.

### `addP1`

```nim fragment
proc addP1(g: var SurveyGeometry; path: string; opts = P1Options();
           elevation = false; kind = pkSource)
```

Reads the SEG P1 file at `path` (`readP1` with `opts`: the implicit decimals of the grid and depth/elevation fields, which the file's header gives, and the angle unit) and adds its points as stations of `kind` (the file does not say which they are; see the `P1File` overload); with `elevation`, columns 62-66 are z. Raises `IOError` if the file cannot be read, `ValueError` for decimals outside 0..8.

Raises: ValueError, IOError, OSError.

### `relation`

```nim fragment
proc relation(g: SurveyGeometry; record, channel: int64; domain = rdSource): Option[
    StationRelation]
```

The stations channel `channel` of field record `record` (X, `rdSource`) or trace `channel` of gather `record` (O, `rdReceiver`) was recorded from; none if no run covers it. A binary search of the record's runs when they ascend without overlap (`relationsDisjoint`), else a scan in file order (the first run covering the channel has it).

Raises nothing.

### `records`

```nim fragment
iterator records(g: SurveyGeometry; domain = rdSource): int64
```

The field records (X) or gathers (O) that have relations, ascending.

Raises nothing.

### `relations`

```nim fragment
iterator relations(g: SurveyGeometry; record: int64; domain = rdSource): tuple[
    channel: int64, relation: StationRelation]
```

Every channel of `record` with its stations, run by run in file order. A channel several runs cover belongs to the fixed station (the source in X) of the earliest of them, as in `relation`: another station's runs never yield it, and each run of that station does (a station listed twice under the record, as after a counter reset, keeps both spreads). `relationRuns` gives the same run by run, without the per-channel work.

Raises nothing.

### `relationsDisjoint`

```nim fragment
func relationsDisjoint(g: SurveyGeometry; record: int64; domain = rdSource): bool
```

Whether the runs of `record` ascend by channel and no two share one (also true for a record without relations). Then `relationRuns` gives every channel of the record exactly once; otherwise some of its runs overlap or are out of order, and only `relations` and `relation` say which run a shared channel belongs to (the earlier one; `relations` also yields it for later runs of that run's fixed station).

Raises nothing.

### `station`

```nim fragment
func station(run: RelationRun; i: int): StationKey
```

Station `i` (0-based, below `run.stations`) of the run: exactly the station `relations` gives for its channels (line and point rounded as `stationKey` does).

Raises nothing.

### `relationRuns`

```nim fragment
iterator relationRuns(g: SurveyGeometry; record: int64; domain = rdSource): RelationRun
```

The relation runs of field record `record` (X, `rdSource`) or gather `record` (O, `rdReceiver`), in file order; nothing for a record without relations. One run is one X or O record of the survey file: a range of channels on evenly spaced stations of one line (see `RelationRun`), so a consumer can walk a record station by station along each line (fold, patch description, completeness) instead of asking per channel.

Runs are yielded as the file gives them. When `relationsDisjoint` is false for the record, two runs may cover the same channel; use `relations` for such a record if that matters.

Raises nothing.

### `expectedChannels`

```nim fragment
proc expectedChannels(g: SurveyGeometry; record: int64; domain = rdSource): int
```

The number of channels (X) or traces (O) `record` has relations for, as `relations` yields them: a channel of a fixed station listed twice under the record counts once for each listing.

Raises nothing.

### `recordsAt`

```nim fragment
proc recordsAt(g: SurveyGeometry; station: StationKey; domain = rdSource): seq[
    int64]
```

The field records of a source station (X, `rdSource`) or the gathers of a receiver station (O, `rdReceiver`), ascending: several for repeated or reshot points. Index 0 on either side matches any index.

Raises nothing.

### `channelOf`

```nim fragment
proc channelOf(g: SurveyGeometry; record: int64; station: StationKey;
               domain = rdSource): Option[int64]
```

The channel of field record `record` recorded at receiver `station` (X), or the trace of gather `record` from source `station` (O); the first component's channel for multi-component runs. None if the record does not list the station.

Raises nothing.

### `joinStations`

```nim fragment
proc joinStations(k: var TraceKeys; g: SurveyGeometry): JoinMatch
```

Fills the source and receiver stations (line, point, index) and the component a trace's header lacks, from the relations, by the rules in the module documentation. Stations the header has are never changed; a relation that contradicts the line or the point a header has of a station is a conflict and fills nothing. Auxiliary traces are left alone. Workers may share `g` read-only.

Raises nothing.

### `receiverPointCode`

```nim fragment
func receiverPointCode(g: SurveyGeometry; k: TraceKeys; overwrite = false): string
```

The SPS point code of the receiver row `applySurvey` would apply to `k` ("" when it would not: an auxiliary trace, a header receiver position kept because `overwrite` is false, or no coded row). `overwrite` is the same flag as `applySurvey`. One row is returned as stored. Several are matched by `sensorClass`: a hydrophone takes the last `H*`, a geophone the last `G*` else the last `R*`, another identified receiver the last `R*` else the last `G*`. Unknown, or none of those rows, is the later row (two rows of one letter use the later one). The choice was made when the rows were loaded.

Raises nothing.

### `pointCodeWarnings`

```nim fragment
func pointCodeWarnings(g: SurveyGeometry): DiagLog
```

Warnings for the receiver stations whose point codes leave a sensor class without a clear row, derived from the rows `g` holds now: a letter given twice (`G1`, `G2`: the later is used), or a hydrophone, geophone or other receiver with none of the rows its rule names (it takes the later row). One per station, sorted by line, point and index, naming the codes and the row each class gets: `receiver 10.0/104.0/1 has several point codes (G1, G2, H1): hydrophone H1, geophone G2, other G2, unknown H1`. The first 5, then an info with the count of the rest. The same rows give the same warnings in whatever order the stations were loaded; a row replaced later (`KL`, `addReceiver`) is not judged. `copyWithGeometry` and `convertWithGeometry` add these to their log; `g.log` does not hold them.

Raises nothing.

### `applySurvey`

```nim fragment
proc applySurvey(k: var TraceKeys; g: SurveyGeometry; overwrite = false): bool
```

Fills `k` from the survey: the stations its header lacks (`joinStations`), then coordinates by station, offset and midpoint. `overwrite` replaces known coordinates and recomputes offset and midpoint when both ends are known. Header stations take precedence. True if a value changed (false for a trace that already holds the survey's values). A receiver station with several point codes is matched by `sensorClass` (see `receiverPointCode`); one row is taken whatever its code. No unique class match uses the later candidate (`pointCodeWarnings` lists those stations). Workers may share `g` read-only.

Raises nothing.

### `applySurvey`

```nim fragment
proc applySurvey(k: var TraceKeys; stations, relations: SurveyGeometry;
                 overwrite = false): bool
```

`applySurvey` with the stations' coordinates of one geometry and the relations (and `multiComponent`) of another: a survey whose relation file is held already (a viewer's map keeps it) is joined without reading that file again. The same as one geometry holding both. The receiver point codes are those of `stations` (`pointCodeWarnings(stations)`). Workers may share both geometries read-only.

Raises nothing.

### `applySurvey`

```nim fragment
proc applySurvey(ix: var TraceIndex; stations, relations: SurveyGeometry;
                 stats: var JoinStats; overwrite = false): int
```

`applySurvey` on every trace, with the stations of `stations` and the relations of `relations` (see `applySurvey` of trace keys); returns the traces changed, and how they matched in `stats`. A join that changes no trace leaves the index as it was (`keysRevision`, `joined`). Raises `ValueError` for an index built without `keys = true`.

Raises: ValueError.

### `applySurvey`

```nim fragment
proc applySurvey(ix: var TraceIndex; g: SurveyGeometry; stats: var JoinStats;
                 overwrite = false): int
```

`applySurvey` on every trace; returns the traces changed, and how they matched in `stats`. A join that changes no trace leaves the index as it was (`keysRevision`, `joined`). Raises `ValueError` for an index built without `keys = true`.

Raises: ValueError.

### `applySurvey`

```nim fragment
proc applySurvey(ix: var TraceIndex; g: SurveyGeometry; overwrite = false): int
```

`applySurvey` on every trace; returns the traces changed. Raises `ValueError` for an index built without `keys = true`.

Raises: ValueError.

### `applySurvey`

```nim fragment
proc applySurvey(ix: var TraceIndex; stations, relations: SurveyGeometry;
                 overwrite = false): int
```

`applySurvey` on every trace with the stations of `stations` and the relations of `relations`; returns the traces changed. Raises `ValueError` for an index built without `keys = true`.

Raises: ValueError.

### `applySurvey`

```nim fragment
proc applySurvey(f: var SeismicFile; g: SurveyGeometry; stats: var JoinStats;
                 overwrite = false): int
```

Fills the trace keys from the survey, in memory only: the file does not change. Returns the traces changed, and how they matched in `stats`. Raises `ValueError` for a file opened without `keys = true`.

Raises: ValueError.

### `applySurvey`

```nim fragment
proc applySurvey(f: var SeismicFile; g: SurveyGeometry; overwrite = false): int
```

Fills the trace keys from the survey, in memory only: the file does not change. Returns the traces changed. Raises `ValueError` for a file opened without `keys = true`.

Raises: ValueError.

### `applySurvey`

```nim fragment
proc applySurvey(f: var SeismicFile; stations, relations: SurveyGeometry;
                 stats: var JoinStats; overwrite = false): int
```

`applySurvey` with the stations' coordinates of `stations` and the relations (and `multiComponent`) of `relations`: a survey whose relation file is held already is joined without reading it again. The same as one geometry holding both. In memory only.

Raises: ValueError.

### `applySurvey`

```nim fragment
proc applySurvey(f: var SeismicFile; stations, relations: SurveyGeometry;
                 overwrite = false): int
```

`applySurvey` with the stations' coordinates of `stations` and the relations of `relations`, in memory only; returns the traces changed. Raises `ValueError` for a file opened without `keys = true`.

Raises: ValueError.

### `$`

```nim fragment
func `$`(s: JoinStats): string
```

One line: traces, changed, the matches that occurred, missing coordinates.

Raises nothing.

### `applySurvey`

```nim fragment
proc applySurvey(k: var TraceKeys; g: SurveyGeometry; fields: GeometryFields;
                 overwrite = false): bool
```

`applySurvey`, keeping only the joined values `fields` selects (the others stay as they were). True if anything changed.

Raises nothing.

### `receiverRelations`

```nim fragment
proc receiverRelations(g: SurveyGeometry; firstGather = 1'i64; recordType = 'O'): seq[
    SpsRelation]
```

The receiver-domain (O) records of the X relations: one gather per receiver station, numbered from `firstGather` in receiver line, point order; its traces 1..n are the sources that recorded it, by source line and point, as runs along source lines; a repeated source point (one X record per repeat, or one listed twice under one record) is one more trace, after the first ones, so each X pair appears once (the channels of the record as `relations` gives them). Components are not represented (one trace per source and receiver station). Write them with `writeSps` (records start with `recordType`: `O`, or `X` for software that expects X records in `.o`, `.o01` or `.ops` files, which `addSps(g, path)` reads as receiver-domain by default). Works one receiver line at a time, so memory follows the largest line, not the survey. Raises `ValueError` for a `recordType` other than `X` or `O`.

Raises: ValueError, KeyError.

## parseSEG/survey/p1

SEG positional exchange formats P1-P4 (1983). Spec note: `docs/spec/p1_p2_p3.md`.

A file holds one or more logical files, each a block of 20-record header card images (an `H` in column 1 of a block's first record, free text otherwise) followed by data records. P1 (postplot shotpoint positions) is decoded field by field; P2 (marine field data), P3 (land survey observations) and P4 (Transit Doppler) are recognised and kept as raw records, which the writer re-emits unchanged.

Decisions on the spec's open points (`docs/spec/p1_p2_p3.md` §9):

- Implicit decimals of the `F8.X`/`F5.X` fields (grid, depth/elevation) come from `P1Options` (default 0); they are never guessed from the header text.

- Latitude/longitude are DMS unless the option says grads; `auAuto` decides once per file, from its first P1 records: grads when a good part of their angles is not valid DMS (minutes or seconds of 60 or more), else DMS. (In a grads file four angles in ten also read as valid DMS, so the unit cannot be told per angle.)

- Headers: lenient. After an `H` record, every record is header text until the first record that validates as data; an `H` after data starts a new logical file.

- Two-digit years: < 50 is 20YY, else 19YY.

### `PFormat`

```nim fragment
PFormat = enum
  pfUnknown = "unknown", pfP1 = "P1", ## Postplot location data.
  pfP2 = "P2",              ## Marine positioning field data.
  pfP3 = "P3",              ## Land survey field data.
  pfP4 = "P4"                ## Transit Doppler satellite field data.
```

Which of the P1-P4 formats a logical file is.

### `AngleUnit`

```nim fragment
AngleUnit = enum
  auAuto = "auto", ## `readP1`: decided once per file from its first records (grads when
                    ## many of their angles are not valid DMS, else DMS). For one record
                    ## (`encodeP1`, a built file): DMS.
  auDms = "dms",            ## Degrees, minutes, seconds (implicit 2 decimals).
  auGrads = "grads"          ## Grads to 5 decimals.
```

How P1 latitude and longitude are written.

### `P1Record`

```nim fragment
P1Record = object
  raw*: string
  lineName*: string          ## Cols 2-17, trimmed.
  pointName*: string         ## Cols 18-25, trimmed.
  point*: float64            ## Numeric point; NaN if not a number.
  reshoot*: char             ## Col 26: ' ' original, 'A' first reshoot, ...
  latitude*, longitude*: float64 ## Degrees, negative south / west.
  angleUnit*: AngleUnit      ## How the latitude/longitude were (or will be) written.
  easting*, northing*: float64 ## Grid coordinates, in the header's units.
  depthOrElevation*: float64
  year*, dayOfYear*, hour*, minute*, second*: int
```

A data record. `raw` always holds the text as read; the decoded fields are set for P1 records only. Missing numbers are NaN, missing time parts -1.

### `PLogicalFile`

```nim fragment
PLogicalFile = object
  format*: PFormat
  header*: seq[string]       ## Header records as read (an `H` in col 1 of the first).
  records*: seq[P1Record]
```

One logical file: its header text and data records.

### `P1File`

```nim fragment
P1File = object
  name*: string              ## Path or name, for diagnostics.
  layout*: TextLayout
  crlf*: bool
  finalNewline*: bool = true ## The last line had a terminator.
  files*: seq[PLogicalFile]
  options*: P1Options ## How the file was read: the implicit decimals, which the writer
                      ## also uses (set them to re-encode with other decimals), and the
                      ## angle unit (the one decided, when the option was `auAuto`).
  log*: DiagLog
```

The logical files of one P1-P4 file.

### `P1Options`

```nim fragment
P1Options = object
  gridDecimals*: int = 0     ## Implicit decimals of easting/northing (F8.X).
  depthDecimals*: int = 0    ## Implicit decimals of depth/elevation (F5.X).
  angleUnit*: AngleUnit = auAuto
  layout*: TextLayout = tlLines ## Used only with `forceLayout`.
  forceLayout*: bool
```

How `readP1` decodes (and the writer encodes) P1 records.

### `initP1Record`

```nim fragment
func initP1Record(): P1Record
```

A P1 record with every value missing.

Raises nothing.

### `readP1`

```nim fragment
proc readP1(s: Stream; name = ""; opts = P1Options(); progress: Progress = nil): P1File
```

Reads P1-P4 logical files from `s`. Problems are in `result.log` (the first few of each kind, then a count); the read stops early only on an I/O failure (fatal) or a cancel. A read that finds no data record says so, and why when it can (records with grid coordinates only are not recognised); records that look like P1 data in a logical file taken as another format are reported too. With `auAuto` the angle unit is decided once for the file (`result.options.angleUnit` holds it; an info says when it is grads). `progress` is called about every MiB with the bytes read (the size of a stream is not known: -1) and once at the end; when it returns false the read stops, with the records read so far and a fatal `dcCancelled` in the log.

Raises: IOError, OSError.

### `readP1`

```nim fragment
proc readP1(path: string; opts = P1Options(); progress: Progress = nil): P1File
```

Reads the P1-P4 file at `path` (streamed). `progress` is called about every MiB with the bytes read and the file's size, and once at the end; returning false stops the read, as for a stream.

Raises: IOError, OSError.

### `parseP1`

```nim fragment
proc parseP1(text: string; name = ""; opts = P1Options()): P1File
```

Reads P1-P4 records from a string.

Raises: IOError, OSError.

### `encodeP1`

```nim fragment
proc encodeP1(r: P1Record; opts = P1Options()): string
```

The 80-column text of a P1 record; raises `SegFormatError` when a value does not fit its field.

Raises: SegFormatError.

### `P1WriteOptions`

```nim fragment
P1WriteOptions = object
  lineEnding*: string        ## "" keeps the file's (CR LF if it had them, else LF).
  lenient*: bool             ## Write records that fail to encode as read.
  padHeaders*: bool          ## Pad header blocks to 20 records (the spec's tape blocking).
```

How `writeP1` and `p1Text` write.

### `writeP1`

```nim fragment
proc writeP1(f: P1File; s: Stream; opts = P1WriteOptions()): DiagLog
```

Writes every logical file of `f`: header records (padded to blocks of 20 with `padHeaders`; the first gets an `H` in column 1), then the data records. Unchanged records are written byte for byte. A value that does not fit its field is an error and nothing is written, unless `lenient`.

Raises: IOError, OSError.

### `writeP1`

```nim fragment
proc writeP1(f: P1File; path: string; opts = P1WriteOptions()): DiagLog
```

Writes `f` to `path` through a new temporary file next to it, renamed on success. An I/O failure, including the final flush, logs a fatal `dcIo`.

Raises: Exception.

### `p1Text`

```nim fragment
proc p1Text(f: P1File; opts = P1WriteOptions()): SurveyText
```

`f` written to a string, with the writer's diagnostics.

Raises: IOError, OSError.

## parseSEG/survey/sps

SPS (Shell Processing Support) survey files: Rev 1.0 (1993) and Rev 2.1 (2006). Spec note: `docs/spec/sps.md`.

An SPS survey is a set of files that share one block of header (H) records: receiver points (R), source points (S), relations (X: field record and channel → source and receiver stations; O: the same layout in the receiver domain, see `SpsRelation`) and, optionally, comments (C). `readSps` reads any mix into one `SpsFile`. `writeSps` preserves raw records and encodes edits to standard-column records. A record of a kind read with the caller's columns is written only from its raw text; otherwise the whole write is withheld.

Reading continues after a bad record. Each diagnostic in `SpsFile.log` gives the 0-based line number (`record`) and, for a field, its range (`column`..`lastColumn`). Every record keeps its raw text, so an unedited record is written back byte for byte. `SpsOptions.keepRaw = false` reads only the values and uses less memory. The reader processes the file in chunks and parses each record in place at about 200 MB/s.

Decisions on the spec's open points (`docs/spec/sps.md` §11):

- Rev 2.1 F10.2 fields without a `.` read as integers (`5646` = 5646.0); `SpsOptions.strictImpliedDecimals` reads them the FORTRAN way (56.46).

- Rev 1.0 line and point names are text; `line`/`point` hold their numeric value when the name is a number, else NaN (see `survey/join` for line name maps).

- The revision comes from H00 (`SPS 2.1` / `SPS001`, also `SPS V1.0`, `SPS REV 2.1`), else from the column layout of the first data records (a warning says which was taken), unless the caller sets it.

### `SpsRevision`

```nim fragment
SpsRevision = enum
  spsAuto = "auto",         ## Detect (only as an option).
  sps10 = "1.0",            ## SEG 1993 (original Shell format).
  sps21 = "2.1"              ## Rev 2.1 (2006).
```

The SPS format revision, which fixes the record columns.

### `SpsHeader`

```nim fragment
SpsHeader = object
  code*: string
  description*: string       ## Cols 5-32, trailing blanks trimmed.
  data*: string              ## Cols 33-80, trailing blanks trimmed (H26: cols 5-80).
  raw*: string               ## The line as read; "" for a built record.
```

An H record: `code` is cols 2-4 trimmed (`"00"`, `"021"`, `"400"`).

### `SpsPointKind`

```nim fragment
SpsPointKind = enum
  pkReceiver = "R", pkSource = "S"
```

The record type of a point record (column 1). It also says what the points of a P1 file are (`addP1`).

### `SpsPoint`

```nim fragment
SpsPoint = object
  kind*: SpsPointKind
  lineName*: string          ## The line field as text (trimmed).
  pointName*: string         ## The point field as text (trimmed).
  line*, point*: float64     ## Numeric line and point; NaN for non-numeric 1.0 names.
  index*: int                ## Point index 1-9 (blank reads as 1).
  code*: string              ## Point code (A2, trimmed).
  staticCorrection*: float64 ## ms.
  pointDepth*: float64       ## Depth below the surface to the top of the charge or array.
  seismicDatum*: float64     ## Datum relative to the H17 vertical datum, + above.
  upholeTime*: float64       ## ms.
  waterDepth*: float64       ## Water surface above the bottom; 1.0 in metres, 2.1 header units.
  easting*, northing*: float64 ## Grid units (H20).
  elevation*: float64        ## Surface elevation (m) relative to the H17 vertical datum.
  dayOfYear*: int
  hour*, minute*, second*: int
  raw*: string
```

An R (receiver) or S (source) point record. Missing numbers are NaN, missing day/time parts -1.

### `SpsRelation`

```nim fragment
SpsRelation = object
  recordType*: char = 'X'    ## `X`, or `O` for a receiver-domain record.
  fieldTape*: string
  fieldRecord*: int64
  recordIncrement*: int      ## Step between consecutive records of one shot and spread.
  instrumentCode*: char      ## Code of the instrument in the header tables.
  srcLineName*, srcPointName*: string
  srcLine*, srcPoint*: float64
  srcIndex*: int             ## The source's point index (as `SpsPoint.index`).
  fromChannel*, toChannel*: int64
  channelIncrement*: int     ## Channel step from one receiver to the next.
  rcvLineName*, fromReceiverName*, toReceiverName*: string
  rcvLine*, fromReceiver*, toReceiver*: float64
  rcvIndex*: int             ## The receivers' point index.
  raw*: string
```

An X record: channels `fromChannel..toChannel` (step `channelIncrement`) of field record `fieldRecord` were recorded from receivers `fromReceiver..toReceiver` on `rcvLine`, shot at (`srcLine`, `srcPoint`, `srcIndex`).

An O record (receiver domain, `recordType` `'O'`) has the same layout with the roles swapped: traces `fromChannel..toChannel` of gather `fieldRecord` were recorded at the receiver in the source fields, from the sources `fromReceiver..toReceiver` on `rcvLine` (see `survey/join`). Files ending in `.o`, `.o01` or `.ops` can hold O relations as `X` records.

### `GridUnit`

```nim fragment
GridUnit = object
  name*: string              ## H20, as written (`feet`, `Metres`); "" when not given.
  metres*: float64 = NaN ## H201: metres per grid unit; NaN when not given.
```

The unit of an SPS survey's grid coordinates (easting, northing): H20 and H201. Coordinates are never rescaled; this says what they are in.

### `SpsFile`

```nim fragment
SpsFile = object
  name*: string              ## Path or name, for diagnostics.
  revision*: SpsRevision = sps21 ## The layout of the records: `sps10` or `sps21` (a built file is 2.1
                                 ## unless it says otherwise; `spsAuto` counts as 2.1).
  revisionDeclared*: bool    ## The revision came from H00.
  layout*: TextLayout
  crlf*: bool                ## Lines ended in CR LF (the spec's disk layout).
  headers*: seq[SpsHeader]
  points*: seq[SpsPoint]     ## R and S records.
  relations*: seq[SpsRelation] ## X records.
  comments*: seq[string]     ## C records (cols 2-80).
  others*: seq[string]       ## Blank, `EOF` and unknown lines, kept raw.
  options*: SpsOptions       ## How the file was read (decimals mode, revision).
  finalNewline*: bool = true ## The last line had a terminator.
  order*: seq[SpsEntry]      ## Every record in file order, for writing.
  log*: DiagLog
```

The records of one or more SPS files, in file order per kind.

### `SpsEntryKind`

```nim fragment
SpsEntryKind = enum
  seHeader,                 ## `headers`
  sePoint,                  ## `points`
  seRelation,               ## `relations`
  seComment,                ## `comments`
  seOther                    ## `others`
```

The list a record of the file went to (see `SpsEntry`).

### `SpsEntry`

```nim fragment
SpsEntry = object
  kind*: SpsEntryKind
  at*: int
```

Where record N of the file went: `kind` and the index in its list. `seOther` lines (blank, `EOF`, unparsable) are kept in `others`.

### `Columns`

```nim fragment
Columns = object
  first*, last*: int
```

Columns `first..last` of a record, 1-based and inclusive, as the specification numbers them. `first` = 0: the field is not in the file (it reads as missing).

### `SpsPointField`

```nim fragment
SpsPointField = enum
  pfLine = "line", pfPoint = "point", pfIndex = "index", pfCode = "code",
  pfStatic = "staticCorrection", pfDepth = "pointDepth",
  pfDatum = "seismicDatum", pfUphole = "upholeTime", pfWater = "waterDepth",
  pfEasting = "easting", pfNorthing = "northing", pfElevation = "elevation",
  pfDay = "dayOfYear", pfTime = "time" ## hhmmss: six columns.
```

A field of an R or S record. The string values are the names the reader's diagnostics give the field (`R.easting`).

### `SpsRelationField`

```nim fragment
SpsRelationField = enum
  rfTape = "fieldTape", rfRecord = "fieldRecord",
  rfRecordIncrement = "recordIncrement", rfInstrument = "instrumentCode", ## One column.
  rfSrcLine = "srcLine", rfSrcPoint = "srcPoint", rfSrcIndex = "srcIndex",
  rfFromChannel = "fromChannel", rfToChannel = "toChannel",
  rfChannelIncrement = "channelIncrement", rfRcvLine = "rcvLine",
  rfFromReceiver = "fromReceiver", rfToReceiver = "toReceiver",
  rfRcvIndex = "rcvIndex"
```

A field of an X or O record. The string values are the names the reader's diagnostics give the field (`X.fieldRecord`).

### `SpsPointColumns`

```nim fragment
SpsPointColumns = ColumnMap[SpsPointField]
```

R and S ranges indexed by `SpsPointField`. Start with `specPointColumns`.

### `SpsRelationColumns`

```nim fragment
SpsRelationColumns = ColumnMap[SpsRelationField]
```

X and O ranges indexed by `SpsRelationField`. Start with `specRelationColumns`.

### `SpsReadAs`

```nim fragment
SpsReadAs = enum
  sraLetter = "letter",     ## Its column 1 says: R, S, X or O.
  sraReceivers = "receivers", ## A receiver point, whatever column 1 holds.
  sraSources = "sources",   ## A source point, whatever column 1 holds.
  sraRelation = "relation"   ## A relation (X; O when column 1 says O).
```

What a data line is (`SpsOptions.readAs`).

### `ColumnProblemKind`

```nim fragment
ColumnProblemKind = enum
  cpOverlap = "overlap",    ## Two fields share a column.
  cpMissing = "missing",    ## A field the reader needs is not in the file.
  cpInverted = "inverted",  ## `last` before `first`.
  cpOutside = "outside",    ## Past column 80 or in column 1 when `readAs = sraLetter`.
  cpWidth = "width"          ## Not the width the field's format has (time, instrument code).
```

Why column ranges cannot be read with (`check`).

### `ColumnProblem`

```nim fragment
ColumnProblem = object
  kind*: ColumnProblemKind
  field*: string             ## The field's name (`easting`).
  columns*: Columns          ## Its columns.
  other*: string             ## `cpOverlap`: the field it shares a column with.
  otherColumns*: Columns     ## `cpOverlap`: that field's columns.
```

One problem of column ranges (`check`); `$` says it in words.

### `SpsOptions`

```nim fragment
SpsOptions = object
  revision*: SpsRevision = spsAuto ## Force a revision.
  strictImpliedDecimals*: bool ## F10.2 without `.`: FORTRAN-implied decimals.
  layout*: TextLayout = tlLines ## Used only with `forceLayout`.
  forceLayout*: bool         ## Don't detect the layout.
  keepRaw*: bool = true ## Keep the text of every R, S, X and O record (`raw`), so that
                        ## `writeSps` writes unedited records back byte for byte. Without it a
                        ## read takes about half the memory, and the writer can encode records
                        ## read with standard columns from their values. A record of the kind
                        ## whose columns were set (`pointColumns` for points, `relationColumns`
                        ## for relations) is written only from its raw text, so `keepRaw: false`
                        ## refuses only records of that kind.
                        ## `SurveyGeometry.addSps(path)` reads that way.
  skipBinary*: bool ## Pass by lines that hold bytes no text holds (a NUL or another
                    ## control character but tab, form feed and CR, or DEL; bytes above 127
                    ## are text and never count): they are not read as records, a warning
                    ## names each of the first few by its line and one counts them all, and
                    ## each is an empty entry of `others` (so such a file is not written
                    ## back byte for byte). Off: they are read as the records they start like.
  maxJunkBytes*: int64 ## Stop reading once more than this many bytes in a row hold no SPS record: lines
                       ## of an unknown record type, binary lines, pieces of over-long lines
                       ## (blank lines neither end such a run nor count in it). The file turns
                       ## into other data there: an error says from which byte, and `others`
                       ## keeps at most about this much of it. 0 (the default): no bound.
  keepNames*: bool = true ## Keep the text of every line and point field (`lineName`,
                          ## `pointName`, `srcLineName`, ...). Without it a field that reads as
                          ## a number (every one in Rev 2.1) has its value and "" as its text,
                          ## so a large relation file is read with a sixth of the strings: what
                          ## a reader of the values (a join, a map) needs. A name that is not a
                          ## number is kept either way. `writeSps` still writes unedited records
                          ## (with `keepRaw`) back byte for byte.
  pointColumns*: Option[SpsPointColumns] ## Where the fields of point records stand, for a file that does not
                                         ## keep to the format; none (the default): the specification's for the
                                         ## file's revision (`specPointColumns`). Ranges that fail `check` raise
                                         ## `ValueError` before anything is read. The revision still decides how
                                         ## numbers read (1.0 names, 2.1 implied decimals); records read with
                                         ## these columns do not vote for it (see `readSps`). A point record of
                                         ## this kind can be written only from its raw text; otherwise the whole
                                         ## write is withheld.
  relationColumns*: Option[SpsRelationColumns] ## Where the fields of relation records stand; as `pointColumns`
                                               ## (`specRelationColumns`). A relation record of this kind can be
                                               ## written only from its raw text; otherwise the whole write is withheld.
  headerLines*: Natural ## The first n lines are the file's header: its H records are parsed,
                        ## its other lines are kept raw in `others` (an info diagnostic counts
                        ## them) and no line of it is read as data. Below them (with the
                        ## default 0, everywhere) H records are header records with `sraLetter`.
  readAs*: SpsReadAs ## `sraLetter` (the default): column 1 says what a line is (H, R, S, X,
                     ## O, C). Else every line below the `headerLines` but blank ones and
                     ## `EOF` alone (the end marker) is a record of that kind, whatever
                     ## column 1 holds (a relation is O when column 1 says O, else X).
```

How `readSps` reads a file.

### `initSpsPoint`

```nim fragment
func initSpsPoint(kind = pkSource): SpsPoint
```

A point with every value missing (index 1).

Raises nothing.

### `initSpsRelation`

```nim fragment
func initSpsRelation(): SpsRelation
```

A relation with every value missing (increments and indices 1).

Raises nothing.

### `gridUnit`

```nim fragment
func gridUnit(f: SpsFile): GridUnit
```

The grid unit the file's H20 (description) and H201 (factor to metres) give: the first of each; a value that is `N/A` or not a positive number is not given.

Raises nothing.

### `known`

```nim fragment
func known(u: GridUnit): bool
```

The file gives a unit (a name or a positive factor).

Raises nothing.

### `measurementSystem`

```nim fragment
func measurementSystem(u: GridUnit): int16
```

The SEG-Y measurement system (binary header 3255-3256) of the unit: 1 for metres, 2 for feet (international or US survey: H201 0.3048 or 0.3048006096, or a name such as `feet`, `ft`, `US survey feet` without a factor), 0 for anything else.

Raises nothing.

### `crs`

```nim fragment
func crs(f: SpsFile): CoordinateReference
```

The coordinate reference system the header records give, the first of each: H12 (geodetic datum and spheroid: names, semi-major axis, inverse flattening), H17 (vertical datum, as written), H18 (projection type, as `projection.name`) and H19 (zone), and as projection parameters H210 (standard parallels), H220 (central meridian), H231 (grid origin, in degrees, south and west negative), H232 (false easting and northing, in grid units) and H241 (scale factor). Fields are read by their columns (12 each from column 33, as the formats give them) or, where commas separate them, by the commas; H12 written with blanks between words gives its a and 1/f only (see `spsDatum`). `N/A`, and a field that does not read as its format (decimal degrees for dddmmss.sss, an exponent, a sign), are unknown, never read another way. The kind is `ckProjected` when H18 names a map projection (Transverse Mercator, UTM, Stereographic, Lambert, ...), else unknown (`Geographic`, a local grid). H14 (datum transformation), H242 and H256-H259 are not read; `gridUnit` gives the grid unit.

Raises nothing.

### `SpsRecordColumns`

```nim fragment
SpsRecordColumns = 80
```

The columns of an SPS record (a card).

### `[]`

```nim fragment
func `[]`[F](c: ColumnMap[F]; field: F): lent Columns
```

The range of `field` in a point or relation map.

### `[]`

```nim fragment
func `[]`[F](c: var ColumnMap[F]; field: F): var Columns
```

Edit either endpoint of the range of `field` in place.

### `[]=`

```nim fragment
func `[]=`[F](c: var ColumnMap[F]; field: F; value: Columns)
```

Set the range of `field`. Use `check` after editing the map.

### `items`

```nim fragment
iterator items[F](c: ColumnMap[F]): Columns
```

The ranges in field order, including absent fields.

### `pairs`

```nim fragment
iterator pairs[F](c: ColumnMap[F]): (F, Columns)
```

Each field and its range, in field order.

### `mitems`

```nim fragment
iterator mitems[F](c: var ColumnMap[F]): var Columns
```

The ranges in field order, to edit in place. Use `check` after editing the map.

### `mpairs`

```nim fragment
iterator mpairs[F](c: var ColumnMap[F]): (F, var Columns)
```

Each field and its range to edit in place, in field order.

### `len`

```nim fragment
func len[F](c: ColumnMap[F]): int
```

The number of fields of the map: every value of `F`, in the file or not.

### `specPointColumns`

```nim fragment
func specPointColumns(rev: SpsRevision): SpsPointColumns
```

The columns the specification gives the fields of R and S records in revision `rev` (`spsAuto`: 2.1). Easting to time (47-80) are the same in both revisions.

Raises nothing.

### `specRelationColumns`

```nim fragment
func specRelationColumns(rev: SpsRevision): SpsRelationColumns
```

The columns the specification gives the fields of X and O records in revision `rev` (`spsAuto`: 2.1).

Raises nothing.

### `$`

```nim fragment
func `$`(c: Columns): string
```

`47-55`, `24` for one column, `-` for a field not in the file.

Raises nothing.

### `$`

```nim fragment
func `$`[F](c: ColumnMap[F]): string
```

The ranges by field name: `line 2-11, point 12-21, ...` (`-`: not in the file).

### `$`

```nim fragment
func `$`(p: ColumnProblem): string
```

The problem in words: `easting (columns 47-56) overlaps northing (columns 56-65)`.

Raises nothing.

### `check`

```nim fragment
func check[F](c: ColumnMap[F]; readAs = sraLetter): seq[ColumnProblem]
```

The problems that keep a reader from reading records with columns `c` (`SpsPointColumns` or `SpsRelationColumns`): fields that overlap, a field the reader needs not in the file, a range whose last column is before its first, a range past column 80 or in column 1 (the record letter, unless `readAs` says the kind of every line), a field not as wide as its format (time: six columns, hhmmss; instrument code: one). `@[]` when they can be read with. The fields a reader needs: the line, point, easting and northing of a point; the field record, source line and point, channels and receiver line and range of a relation.

### `readSps`

```nim fragment
proc readSps(s: Stream; name = ""; opts = SpsOptions(); progress: Progress = nil): SpsFile
```

Reads SPS records from `s`. Problems are in `result.log` (the first few of each code and field, then a count); only an I/O failure ends the read early (fatal), or a cancel, or `opts.maxJunkBytes`. `progress` is called about every MiB with the bytes read from `s` (its size is not known: -1) and once at the end; when it returns false the read stops, with the records read so far and a fatal `dcCancelled` in the log. Blank integers read as `MissingInt`, blank reals as NaN; `inf`, `nan` and overflowing exponents are not numbers. A UTF-8 byte order mark is skipped.

`opts.pointColumns` and `relationColumns` read the fields where the caller says, `headerLines` and `readAs` say which lines are header lines and what kind the others are; the defaults read the file as the specification lays it out. Column ranges that fail `check` raise `ValueError` before anything is read. Without H00 the revision is voted by the records read with the specification's columns only (ones read with the caller's say nothing of its layouts); none: 2.1, with the warning.

Raises: ValueError, IOError, OSError.

### `looksLikeSps`

```nim fragment
proc looksLikeSps(s: Stream; maxRecords = 200; opts = SpsOptions()): bool
```

Whether `s` holds SPS rather than SEG P1 records, judged from the data records of its first `maxRecords` records: SPS point records have a record letter (R, S) and grid coordinates in columns 47-65, relation records (X) channel numbers in 39-48; P1 data records start with a blank and have hemisphere letters in columns 35 and 45. A head with no data record of either (SPS header records often fill more than 4 KiB) is SPS when an H00 record names SPS (`SPS 2.1`, `SPS001`, ...: what `readSps` takes the revision from). Rewinds `s`.

`opts` judges the records as `readSps` would read them: the easting and northing of `pointColumns`, the columns from `fromChannel` to `toChannel` of `relationColumns`, no data in the `headerLines`, and the kind `readAs` says (a line that has P1's hemisphere letters is still P1); so a file whose fields the caller has placed is not refused for not keeping to the specification's columns. Column ranges that fail `check` raise `ValueError`.

Raises: ValueError, IOError, OSError.

### `readSps`

```nim fragment
proc readSps(path: string; opts = SpsOptions(); progress: Progress = nil): SpsFile
```

Reads the SPS file at `path` (streamed, never loaded whole). A file that cannot be opened gives a fatal diagnostic and no records. `progress` is called about every MiB with the bytes read and the file's size, and once at the end; returning false stops the read, as for a stream (a viewer reads large files in the background this way). Column ranges in `opts` that fail `check` raise `ValueError`, before the file is opened.

Raises: ValueError, ValueError, IOError, OSError.

### `parseSps`

```nim fragment
proc parseSps(text: string; name = ""; opts = SpsOptions()): SpsFile
```

Reads SPS records from a string.

Raises: ValueError, IOError, OSError.

### `SpsLineKind`

```nim fragment
SpsLineKind = enum
  slHeaderLine = "header line", ## In the `headerLines` and not an H record: passed over.
  slHeader = "H",           ## An H record.
  slPoint = "point",        ## An R or S record.
  slRelation = "relation",  ## An X or O record.
  slComment = "comment",    ## A C record.
  slOther = "other"          ## Blank, `EOF`, binary data (`skipBinary`) or an unknown record type: kept raw.
```

What the reader takes a line for (`SpsPreviewLine.kind`).

### `SpsLineVerdict`

```nim fragment
SpsLineVerdict = enum
  lvNone = "none", ## A line the reader takes as a header or passes over: a header
                    ## line, an H record it reads as one, a blank, a comment or EOF;
                    ## not a line flagged as binary, which is `lvUnread`.
  lvData = "data",          ## A data line with no field warning.
  lvWarned = "warned",      ## A data line with a field warning.
  lvUnread = "unread"        ## A record line that did not qualify as data.
```

How the reader counted a preview line.

### `SpsPreviewField`

```nim fragment
SpsPreviewField = object
  name*: string              ## The name diagnostics give it (`easting`, `fieldRecord`).
  columns*: Columns          ## Where it is read (`first` 0: not in the file).
  text*: string              ## Its characters without the blanks around them ("" when blank).
  value*: float64 ## What the reader made of it, as a number: NaN when it is blank or
                  ## does not read (but a blank or bad index or increment is 1, as read),
                  ## and for a field of text (point code, field tape, instrument code, a
                  ## Rev 1.0 line or point name that is no number: `text` has it). A day
                  ## of the year that is not given is NaN; a time is hh * 10000 + mm *
                  ## 100 + ss.
  problem*: string ## What the reader says of it (the messages of its diagnostics, "; "
                   ## between them); "" when it reads.
```

A field of a point or relation line as the reader takes it.

### `SpsPreviewLine`

```nim fragment
SpsPreviewLine = object
  number*: int               ## 1-based (the pieces of a line cut at `MaxLineBytes` share it).
  text*: string              ## As read, without its line end (EBCDIC translated).
  kind*: SpsLineKind
  verdict*: SpsLineVerdict ## `lvNone` for a line the reader takes as a header or passes over (an H
                           ## record it reads as one, a blank, a comment or EOF; a line flagged as binary
                           ## is `lvUnread`); `lvData` for a data
                           ## line without a field warning; `lvWarned` for a data line with a field
                           ## warning; `lvUnread` for a record line without the needed values, an
                           ## unknown record type or binary data flagged by the reader.
  recordType*: char ## The record type it is read as: `R`, `S`, `X`, `O` (the kind
                    ## `SpsOptions.readAs` says, when it says one), `H` or `C`; a blank for
                    ## a header line and other lines.
  fields*: seq[SpsPreviewField] ## A point's in `SpsPointField` order, a relation's in
                                ## `SpsRelationField` order (`[]` picks one); empty for other lines.
  problem*: string           ## Of the line as a whole: an unknown record type, binary data.
```

A line of the file and what the reader takes from it.

### `SpsPreview`

```nim fragment
SpsPreview = object
  revision*: SpsRevision     ## The revision they are read in (`sps10` or `sps21`).
  revisionDeclared*: bool    ## An H00 among them says it.
  layout*: TextLayout
  headerLines*: int ## Detected: the lines above the first data line (H records, a
                    ## title, blank lines, comments and lines taken as points or
                    ## relations that are no data alike), whatever `SpsOptions.headerLines`
                    ## says; 0 when the previewed lines hold no data line. Proposed, not
                    ## applied: pass it as `headerLines` and preview again.
  headerOthers*: int ## Of those detected header lines, the ones that are neither H records
                     ## nor blank: a reader given `headerLines` passes them over and says
                     ## how many.
  dataLines*: int ## Data lines: points whose easting and northing hold a value (a
                  ## number), whatever the line and point names hold, and relations
                  ## whose field record, source line and point, first and last channel,
                  ## receiver line and first and last receiver all hold a value (a
                  ## number; in Rev 1.0 a line or point name may be any text). A
                  ## warning on another field does not matter. The reader says what is
                  ## wrong with a name.
  warnedLines*: int          ## Of the data lines, the ones with a field warning (`not reads`).
  unreadLines*: int ## Record lines that are no data lines: a point whose easting or
                    ## northing is blank or not a number, a relation with a needed field
                    ## blank or not a number, lines of an unknown record type and binary
                    ## data. H records, comments, blank lines and `EOF` are not.
  truncated*: bool           ## The file has more lines than were previewed.
  lines*: seq[SpsPreviewLine]
```

The first lines of a survey file as `readSps` would take them with the same options (`previewSps`).

### `[]`

```nim fragment
func `[]`(l: SpsPreviewLine; f: SpsPointField): lent SpsPreviewField
```

Field `f` of a point line; `ValueError` for a line of another kind.

Raises: ValueError.

### `[]`

```nim fragment
func `[]`(l: SpsPreviewLine; f: SpsRelationField): lent SpsPreviewField
```

Field `f` of a relation line; `ValueError` for a line of another kind.

Raises: ValueError.

### `reads`

```nim fragment
func reads(l: SpsPreviewLine): bool
```

A point or relation whose every field reads (no `problem`). A warning alone does not keep it out of `dataLines` or the detected header: a point whose easting or northing has no value does, and so does a relation field the reader needs that has none.

Raises nothing.

### `previewSps`

```nim fragment
proc previewSps(s: Stream; opts = SpsOptions(); maxLines: Natural = 200): SpsPreview
```

The first `maxLines` lines of the survey file in `s`, each as `readSps` would take it with `opts`: its kind and, for a point or relation, each field's columns, text, value and problem, read by the reader's own field readers (what the preview says of a field is what the read gives). Reads `maxLines` lines and one more (`truncated`), never the rest; rewinds `s`. The revision is the one these lines give (H00, else the vote of their data records, as `readSps`), the layout `s`'s (or `opts.layout` with `forceLayout`).

A data line is a point whose easting and northing hold values, whatever its names hold, or a relation whose needed fields all hold values (`dataLines` counts them). Each line's `verdict` records how it was counted. Nothing in the file raises: a data line with a field warning is counted (`warnedLines`), a record line that is no data line too (`unreadLines`), and their fields say why. A text that is no survey file gives lines of kind `slOther`. `headerLines` proposes the header: the lines above the first data line; 0 when the previewed lines hold none. Column ranges in `opts` that fail `check` raise `ValueError`, as the readers do; an I/O error of `s` raises.

Raises: ValueError, IOError, OSError.

### `previewSps`

```nim fragment
proc previewSps(text: string; opts = SpsOptions(); maxLines: Natural = 200): SpsPreview
```

`previewSps` of the text of a survey file (or of its head: a window reads the first few hundred KiB and previews them again, in memory, each time the user changes a range).

Raises: ValueError, IOError, OSError.

### `SpsWriteOptions`

```nim fragment
SpsWriteOptions = object
  revision*: SpsRevision = spsAuto ## Target revision; `spsAuto` keeps the file's.
  lineEnding*: string        ## "" keeps the file's (CR LF if it had them, else LF).
  lenient*: bool             ## Write records that fail to encode as read (raw).
```

How `writeSps` and `spsText` write.

### `encodeSps`

```nim fragment
proc encodeSps(p: SpsPoint; rev: SpsRevision): string
```

The 80-column text of `p` in revision `rev`; raises `SegFormatError` when a value does not fit its field, `ValueError` for `spsAuto`.

Raises: ValueError, SegFormatError.

### `encodeSps`

```nim fragment
proc encodeSps(r: SpsRelation; rev: SpsRevision): string
```

The 80-column text of `r` in revision `rev`; raises `SegFormatError` when a value does not fit its field, `ValueError` for `spsAuto`.

Raises: ValueError, SegFormatError.

### `encodeSps`

```nim fragment
proc encodeSps(h: SpsHeader): string
```

The text of an H record (data past column 80 is kept).

Raises: SegFormatError.

### `writeSps`

```nim fragment
proc writeSps(f: SpsFile; s: Stream; opts = SpsWriteOptions()): DiagLog
```

Writes `f` to `s`: records in file order (`f.order`), then any records added to the lists since. Records are validated first: a value that does not fit its field is an error, and nothing is written unless `opts.lenient` (then the record is written as read, or skipped if it has no raw text). Unchanged records are written byte for byte. A point record read with `pointColumns` or relation record read with `relationColumns` can be written only from its raw text. If it cannot, the diagnostic says "<kind> record <n> cannot be written from its raw text (none, changed values, or another revision); a record read with its own columns is written only from its raw text". The whole write is withheld, even in lenient mode. Output is always text lines (fixed 80-byte or EBCDIC input comes back as lines). A file built by hand is written like one that was read; its records are Rev 2.1 unless `f.revision` says 1.0.

Raises: ValueError, IOError, OSError.

### `writeSps`

```nim fragment
proc writeSps(f: SpsFile; path: string; opts = SpsWriteOptions()): DiagLog
```

Writes `f` to `path` through a temporary file next to it, renamed on success. Validation errors leave the destination untouched. This includes a picked-columns record with no raw text to write. An I/O failure, including the final flush, logs a fatal `dcIo`.

Raises: Exception.

### `spsText`

```nim fragment
proc spsText(f: SpsFile; opts = SpsWriteOptions()): SurveyText
```

`f` written to a string, with the writer's diagnostics.

Raises: ValueError, IOError, OSError.

## parseSEG/survey/textrec

Card-image text records shared by the survey formats (SPS, SEG P1).

Survey files are 80-column card images (SPS and P1 data records may be longer). On disk they come as newline-terminated lines (LF or CRLF, trailing blanks often trimmed), or as fixed 80-byte records with no line terminators, in ASCII or EBCDIC. `textRecords` reads all of these from a stream, one record at a time, so a file is never loaded whole.

An all-blank numeric field is missing: NaN for reals, `MissingInt` for integers.

### `TextLayout`

```nim fragment
TextLayout = enum
  tlLines = "lines",        ## Terminated by LF, CR LF or a lone CR.
  tlFixed80 = "fixed80",    ## Fixed 80-byte ASCII records, no terminators.
  tlEbcdic80 = "ebcdic80"    ## Fixed 80-byte EBCDIC records (tape copies).
```

How the records of a survey file are stored.

### `TextRecord`

```nim fragment
TextRecord = object
  text*: string
  offset*: int64             ## Byte offset of the record in the stream.
  index*: int                ## 0-based record (line) number; the pieces of a cut line share it.
  crlf*: bool                ## The line ended in CR LF (`tlLines`).
  terminated*: bool          ## A line terminator followed (always true for fixed records).
  cut*: bool ## The line was longer than `MaxLineBytes` and was cut there; the rest
             ## follows as the next record, with the same `index`. A reader should
             ## report it.
```

One record as read: its text (without the terminator, EBCDIC already translated) and where it starts.

### `CardWidth`

```nim fragment
CardWidth = 80
```

Columns of a card image.

### `MaxLineBytes`

```nim fragment
MaxLineBytes = 65536
```

Longer "lines" are cut (a binary file, or fixed records with a stray LF).

### `detectLayout`

```nim fragment
proc detectLayout(head: openArray[char]): TextLayout
```

Guesses the storage from the first bytes of a file: any CR or LF means lines; else EBCDIC when the bytes look like EBCDIC text (blanks are 0x40, letters >= 0x81), else fixed 80-byte ASCII.

Raises nothing.

### `textRecords`

```nim fragment
iterator textRecords(s: Stream; layout: TextLayout): TextRecord
```

The records of `s`. With `tlLines`, a record ends at LF, CR LF or a lone CR (the terminator is not part of the text); NUL and other bytes are data. A final line without a terminator is still a record (with `terminated` false), but an empty one at the very end is not.

Raises: IOError, OSError.

### `openLayout`

```nim fragment
proc openLayout(s: Stream): TextLayout
```

Detects the layout of `s` from its first 4 KB, then rewinds to where it was.

Raises: IOError, OSError.

### `MissingInt`

```nim fragment
MissingInt = -9223372036854775808'i64
```

An `Iw` integer field that was blank (e.g. `SpsRelation.fieldRecord`).

### `SurveyText`

```nim fragment
SurveyText = object
  text*: string              ## The records, as the file would hold them.
  log*: DiagLog              ## The writer's diagnostics.
```

A survey file written to a string (`spsText`, `p1Text`).

## parseSEG/survey/writeback

Explicit write-back of joined survey geometry.

`applySurvey` changes only the in-memory `TraceKeys`. The calls here persist them, and nothing else does (files change only on an explicit write):

- `writeGeometry(editor, ix, fields)` writes them in place through the journaled `HeaderEditor`: same-size header fields only, every change journaled first, so `rollbackJournal` undoes it;

- `copyWithGeometry` writes a copy of the file (same standard and layout) with the geometry, `convertWithGeometry` a converted SEG-Y file (new files: written without a journal, and dropped whole on a failure);

- `geometryChanges` only reports what would change.

A value is written when the joined key differs from what the trace's headers hold (as `traceKeys` reads them); unknown (NaN) values are never written. Midpoints and offsets follow the coordinates: they are written only for traces whose source or receiver X/Y change. Values with no slot in the file, or too large for theirs, are counted (`unwritable`) and reported in the log, one warning per kind, never dropped silently.

The counts (`GeometryChanges`) say what the headers hold differently afterwards, per kind of value, for the traces whose writes reached the file (copies: once the output is in place): a source point 99.5 written into an integer field that already holds 100 is no change. A "rounded" warning is given per kind for the traces where a value was written and none of its fields holds it exactly (the point 99.5 in `espnum` is not reported while `sp`, with its scalar, holds 99.5).

Where the values go:

| File | Slots |
| --- | --- |
| SEG-Y | through the file's layout (`layoutOf`): `sht_x`/`sht_y`, `rec_x`/`rec_y`, `cdp_x`/`cdp_y` (`coor4`, with the coordinate scalar `co_scal`), `selev`/`relev` (`elev4`, `ed_scal`), `offset`; the source point in `espnum` and `sp` (`spnum4`, `sp_scal`); Rev 2 Trace Header Extension 1 `ieee64` copies where they are in use (non-zero); line, point and index in `sht_line`, `sht_point`, `sht_index`, `rec_line`, `rec_point`, `rec_index` where a Layout stanza defines them (e.g. the `PSEGD001` header `convertFile` writes) |
| SEG-D Rev 1/2 | THE#1 receiver line, point and point index (the extended fixed-point fields when the integer ones are `FFFFFF` or cannot hold the value); no coordinate fields |
| SEG-D Rev 3 | THE#1 as above; the receiver's and the source's Position blocks and the source's Source Description block, only where they already are in the trace header extensions. A source position follows the description `sourceFrom` selects |
The SEG-Y coordinate scalar: the file's own when it holds every value of the trace's `coor4` fields exactly in 4 bytes, else the coarsest of 1,

`-10, ..., -10000 that does, else the finest that fits (a precision`
warning), else 10 ... 10000 (a warning); values too large even for that are refused (an error). Coordinates the survey does not change are rescaled with it, so they keep their values. Elevations and `ed_scal`, and the source point and `sp_scal`, work the same way.

Record-level values are not written per trace: the source of a SEG-D Rev 1/2 record (General Header #N) and a Rev 3 source described only in the general header blocks. SEG-2 files are refused for now.

### `GeometryChanges`

```nim fragment
GeometryChanges = object
  traces*: int               ## Traces with at least one changed value.
  sourceXy*, receiverXy*: int ## Traces whose source / receiver X/Y change.
  sourceZ*, receiverZ*: int  ## Traces whose source / receiver elevation changes.
  midpoints*, offsets*: int  ## Traces whose midpoint / offset changes.
  sourceStations*, receiverStations*: int ## Traces whose source / receiver line, point or index change.
  unwritable*: int ## Values (one per kind and trace) the file has no slot for, or that
                   ## do not fit theirs; the log says which.
```

What `writeGeometry` changed (or `geometryChanges` would change), in traces per kind of value: a kind counts for a trace when its headers hold another value afterwards.

### `GeometryCopy`

```nim fragment
GeometryCopy = object
  changes*: GeometryChanges  ## What was written into the copy; nothing unless it is in place.
  log*: DiagLog ## Problems, with an info summary; fatal when nothing usable was
                ## written (`dstPath` is then untouched).
```

The outcome of `copyWithGeometry`.

### `$`

```nim fragment
func `$`(c: GeometryChanges): string
```

A one-line summary: traces changed per kind, and the values with no slot.

Raises nothing.

### `geometryChanges`

```nim fragment
proc geometryChanges(f: SeismicFile; fields: GeometryFields; log: var DiagLog): GeometryChanges
```

What `writeGeometry` would change in `f`, a file opened with `keys = true` whose keys were joined (`applySurvey`); nothing is written. The reports (values without a slot, values that do not fit) go to `log`. Raises `ValueError` for a file without keys, a closed file, SEG-2 (not supported yet) or an unrecognized file.

Raises: ValueError, SegTruncatedError, IOError.

### `geometryChanges`

```nim fragment
proc geometryChanges(f: SeismicFile; fields = GeometryFields()): GeometryChanges
```

What `writeGeometry` would change in `f` (opened with `keys = true`, its keys joined by `applySurvey`); nothing is written. Pass a log for the reports; `$` summarizes the result. Raises `ValueError` for a file without keys, a closed file, SEG-2 (not supported yet) or an unrecognized file.

Raises: ValueError, SegTruncatedError, IOError.

### `writeGeometry`

```nim fragment
proc writeGeometry(ed: var HeaderEditor; ix: TraceIndex;
                   fields = GeometryFields()): GeometryChanges
```

Writes the joined geometry of `ix` (the index of the same file, opened with `keys = true` and joined by `applySurvey`) into the editor's file, in place: only the header bytes that change, each span journaled first, so `rollbackJournal` undoes it. A value is written when it differs from what the headers hold; NaN never. Slots: SEG-Y through the file's layout (`sht_x`, `rec_x`, `cdp_x` with a coordinate scalar that keeps the precision in 4 bytes; `selev`/`relev`; `offset`; `espnum`/`sp`; Trace Header Extension 1 copies in use; `sht_line`, `rec_point`, ... where a Layout stanza defines them). SEG-D Rev 1/2: the THE#1 receiver line, point and index only. Rev 3: THE#1 and the Position and Source Description blocks already in the trace header extensions; a source position is written only when it follows the description that `traceKeys` reads the source from. Values without a slot and values that do not fit are reported in `ed.log`; refused writes (a journal problem) too. Batched: one journal sync per few thousand traces; inside the caller's batch its pending edits are written first, and the batch goes on. The counts are of the traces whose span reached the file, each with its own values: a span dropped (a journal that cannot be synced, a stop before the batch's first write) or not written (a write error, or the stop met by a write: see `endBatch`) counts nothing. Once a stop is recorded, the spans tried before it are read back, so a miss before the stop is not counted as landed, and a read that fails stops that read. A fatal line in `ed.log` says how many, also when this call raises, and how many of them were written but could not be read back ("not confirmed": they may be in the file). Raises `ValueError` for an index without keys or of another trace count, SEG-2 (not supported yet) or a closed file, and `SegTruncatedError` when a header read meets a cut.

Raises:  ValueError, SegTruncatedError, ValueError, SegTruncatedError, IOError.

### `writeGeometry`

```nim fragment
proc writeGeometry(ed: var HeaderEditor; fields = GeometryFields()): GeometryChanges
```

Writes the joined geometry of the editor's own index into its file, in place: for an editor made from an open file (`openEditor(f)`) whose keys were joined by `applySurvey`. As `writeGeometry(ed, ix, fields)` otherwise. Raises `ValueError` when the editor's index holds no keys (open the file with `keys = true`), for SEG-2 or a closed file, and `SegTruncatedError` when a header read meets a cut.

Raises: ValueError, SegTruncatedError, IOError.

### `copyWithGeometry`

```nim fragment
proc copyWithGeometry(srcPath, dstPath: string; g: SurveyGeometry;
                      fields = GeometryFields(); overwrite = false;
                      progress: Progress = nil): GeometryCopy
```

Writes a copy of `srcPath` to `dstPath`, in the same standard and layout, with the survey geometry `g` joined (`applySurvey`, `overwrite` as there) and written (`writeGeometry`; `result.changes` says what changed). Multiplexed SEG-D is written demultiplexed. `srcPath` is never changed. SEG-2 is not supported yet (a fatal diagnostic). Never raises: problems are in `result.log`, with an info summary; the join adds the survey's `pointCodeWarnings` there once. SEG-Y output gets the survey's grid unit (when known) in the binary header's measurement system (bytes 3255-3256), with an info entry when that changes it; in-place `writeGeometry` leaves the binary header alone. The output goes through a new temporary file next to `dstPath` and is renamed when complete; `result.changes`, the "geometry written" summary and the binary header's measurement system line are given only once it is in place (a write or final flush failure, a stop, or a failed rename leaves `dstPath` as it was). `progress` spans the passes over the input (index, copy, index of the copy; see `convertFile`); when it cancels, `result.log` holds a fatal `dcCancelled` diagnostic and nothing is written.

Raises nothing.

### `convertWithGeometry`

```nim fragment
proc convertWithGeometry(srcPath, dstPath: string; g: SurveyGeometry;
                         opts = ConvertOptions(); fields = GeometryFields();
                         overwrite = false; progress: Progress = nil): DiagLog
```

`convertFile` with the survey geometry `g` joined (`applySurvey`, `overwrite` as there) and written into the SEG-Y output: SEG-D keys are joined before they become SEG-Y headers; SEG-Y output is written with `writeGeometry` before it is moved into place; its "geometry written" summary is given only once it is (as `copyWithGeometry`). Never raises: problems are in the result, among them the survey's `pointCodeWarnings` (once, when the join runs). `progress` as for `convertFile` (SEG-Y input: the conversion, then the index of the output).

Raises nothing.

## parseSEG/vendor/apply

Applies vendor maps and decoders to SEG-D and SEG-Y data read by the format readers: builds the matching context and hands each vendor area to `maps.decode`. Raw bytes stay in the records; the decoded blocks are returned beside them.

### `vendorContext`

```nim fragment
func vendorContext(rec: SegdRecord; blocks = true): VendorContext
```

Matching facts of a SEG-D record: revision, manufacturer code and serial, and (`blocks`) copies of the extended header, external header and general header blocks after GH#2 that `hasBlock` and `(when (record ...))` read. `decodeVendorAreas` copies them only when a loaded map reads them.

Raises nothing.

### `usesRecordBlocks`

```nim fragment
func usesRecordBlocks(reg: VendorRegistry): bool
```

True when a loaded map reads the record-level blocks of the context.

Raises nothing.

### `vendorContext`

```nim fragment
func vendorContext(f: SegyFile): VendorContext
```

Matching facts of a SEG-Y file: revision, textual header, byte order.

Raises nothing.

### `deadTraceEdits`

```nim fragment
func deadTraceEdits(reg: VendorRegistry; rec: SegdRecord): set[uint8]
```

The trace edit codes that the maps of `reg` call dead in the SEG-D record `rec`, besides 1 and 2 (`(deadTraceEdit)`). A file opened with `OpenOptions.vendors` holds them in each record's `deadTraceEdits`: where that differs from this answer, the file was read under other codes (`readUnderOtherDeadCodes` asks this of a whole file), and only opening it again brings its keys up to date.

Raises nothing.

### `decodeVendorAreas`

```nim fragment
proc decodeVendorAreas(reg: VendorRegistry; rec: SegdRecord; log: var DiagLog;
                       file = ""): seq[VendorBlock]
```

Decodes a SEG-D record's extended and external headers (whole area and each 32-byte block), its other general header blocks (Rev 1/2: GH#3 and later as `generalHeader`, by number; Rev 3: `block`, by type, where `generalHeader`) and its general trailer, wherever a map or decoder applies. A target with `(match ...)` and no `blockIndex` is tried on every 32-byte block of the extended and external header; each block it holds for is its own `VendorBlock`, with its number in `blockNumber`. A trailing part of the area shorter than 32 bytes is not offered as a block. `file` names the file in the diagnostics.

Raises nothing.

### `decodeVendorAreas`

```nim fragment
proc decodeVendorAreas(reg: VendorRegistry; ctx: VendorContext; rec: SegdRecord;
                       t: SegdTrace; log: var DiagLog; file = ""): seq[
    VendorBlock]
```

Decodes a SEG-D trace's header extensions #2 and later: Rev 1/2 by position (`traceExt`, `(extension k)`), Rev 3 by block type (`block`, `(type 0xB0) (where traceHeader)`). `file` names the file in the diagnostics. `ctx` is `vendorContext(rec, reg.usesRecordBlocks)`, built once per record: a caller that decodes many traces of a record should pass it.

Raises nothing.

### `decodeVendorAreas`

```nim fragment
proc decodeVendorAreas(reg: VendorRegistry; rec: SegdRecord; t: SegdTrace;
                       log: var DiagLog; file = ""): seq[VendorBlock]
```

`decodeVendorAreas` for one trace, building the context itself. For many traces of one record, build `vendorContext(rec, reg.usesRecordBlocks)` once and call the overload that takes it (this one copies the record's header blocks for every trace when a map reads them).

Raises nothing.

### `decodeVendorAreas`

```nim fragment
proc decodeVendorAreas(reg: VendorRegistry; f: SegyFile; log: var DiagLog;
                       file = ""): seq[VendorBlock]
```

Decodes the SEG-Y binary header (`binaryHeaderBytes`, the whole 400 bytes; fields are addressed 1-400) and stanzas (`stanza`, by `COMPANY:NAME`) of the extended header and trailer. `file` names the file in the diagnostics.

Raises nothing.

### `decodeVendorAreas`

```nim fragment
proc decodeVendorAreas(reg: VendorRegistry; f: SegyFile; t: SegyTrace;
                       log: var DiagLog; file = ""): seq[VendorBlock]
```

Decodes a SEG-Y trace's standard header bytes (`traceHeaderBytes`, addressed 1-240) and proprietary trace headers (`traceHeaderBlock`, by name). `file` names the file in the diagnostics.

Raises nothing.

## parseSEG/vendor/columns

Vendor fields by name: the fields the loaded vendor maps can decode for a file (`vendorFieldNames`) and one field's value for every trace (`vendorColumn`, `vendorColumnInt`), for a display line, a sort key or a file-name token.

```
let ctx = vendorContext(f.index.segdRecords[0])
for info in reg.vendorFieldNames(ctx): echo info.name, " ", info.kind, " ", info.unit
let col = f.vendorColumn(reg, "batteryV")
echo col.numbers[0], " (", col.absent, " traces without it)"
```

A field is addressed by its bare name when only one field of the maps that apply has it, else as `<block>.<name>`, where `<block>` is the `(name ...)` of the map's `(target ...)` (the target kind's name, such as `traceExt`, when it has none). A repeat's field is listed once under its bare name (`isRepeat`) and asked for as `name[i]`.

A column decodes only the target that holds the field, from the mapped header bytes of each trace (SEG-D Rev 2 extension blocks by number, Rev 3 blocks by type, SEG-Y trace headers and proprietary headers by name), with the same map choice, `(match)`, `(when)`, sentinel, scale and offset as `decodeAll`. A numeric field of a trace block allocates nothing per trace. A text, bytes or repeat field allocates its strings (a repeat decodes its whole target). Code decoders (`registerVendorDecoder`) have no field plans and are not consulted.

### `VendorLevel`

```nim fragment
VendorLevel = enum
  vlRecord, ## A file or record block (SEG-D general, extended, external headers and
             ## trailer; SEG-Y binary header and stanzas): one value per record.
  vlTrace                    ## A trace block: SEG-D trace header extensions, SEG-Y trace headers.
```

Where a field lives.

### `VendorFieldInfo`

```nim fragment
VendorFieldInfo = object
  name*: string              ## How a caller addresses it (see the module documentation).
  blockName*: string         ## The target's name.
  fieldName*: string         ## The field's own name (without `[i]`).
  map*: string               ## The first loaded map that defines it.
  kind*: VendorValueKind     ## `vvInt`, `vvFloat`, `vvText` or `vvBytes`.
  unit*: string              ## The map's unit text, "" for none.
  hasLabels*: bool           ## The field has `(enum ...)` labels.
  level*: VendorLevel        ## One value per record or per trace.
  isRepeat*: bool            ## A field of a `(repeat)`: address an element as `name[i]`.
```

One field a map can decode.

### `VendorColumn`

```nim fragment
VendorColumn = object
  name*: string              ## The name asked for.
  kind*: VendorValueKind     ## `vvInt`, `vvFloat`, `vvText` or `vvBytes`.
  unit*: string              ## The map's unit text, "" for none.
  level*: VendorLevel        ## One value per record or per trace (the column is per trace either way).
  numbers*: seq[float64]     ## `vvInt` and `vvFloat`: a value per trace, NaN where absent.
  texts*: seq[string]        ## `vvText` and `vvBytes` (as lowercase hex): "" where absent.
  absent*: int ## Traces with no value: the field's `(when)` is off, it holds its
               ## sentinel, the block is missing or short, or no map applies.
  stopped*: bool             ## `stop` returned true: the column is empty.
  mixed*: bool               ## Records disagree about the field (see `vendorColumn`).
  mixedWhy*: string          ## What differs, for the first record that disagrees.
```

One field's value for every trace.

### `VendorColumnInt`

```nim fragment
VendorColumnInt = object
  name*: string              ## The name asked for.
  unit*: string              ## The map's unit text, "" for none.
  level*: VendorLevel        ## One value per record or per trace.
  values*: seq[int64]        ## 0 where absent (see `present`).
  present*: seq[bool]        ## Per trace: whether it has a value.
  absent*: int               ## Traces with no value, as `VendorColumn.absent`.
  stopped*: bool             ## `stop` returned true: the column is empty.
  mixed*: bool               ## As `VendorColumn.mixed`.
  mixedWhy*: string
```

An integer field's value for every trace, exact.

### `vendorFieldNames`

```nim fragment
proc vendorFieldNames(reg: VendorRegistry; ctx: VendorContext): seq[
    VendorFieldInfo]
```

The fields the maps that apply to `ctx` can decode, in map order, then target order, then field order (a repeat's fields after the target's own). A field named by several targets (the same block name and field name) is listed once, with the kind and unit of the first. `name` is the bare field name when no other listed field has it, else `<block>.<name>` with the target's `(name ...)` as block. A repeat's fields are listed once (`isRepeat`), not expanded. Code decoders are not listed.

Raises: KeyError.

### `vendorFieldNames`

```nim fragment
proc vendorFieldNames(reg: VendorRegistry; f: SeismicFile): seq[VendorFieldInfo]
```

`vendorFieldNames` for an open file's first record (SEG-D) or the file (SEG-Y). Raises `ValueError` for a closed file and for SEG-2.

Raises: ValueError, KeyError.

### `vendorColumn`

```nim fragment
proc vendorColumn(f: SeismicFile; reg: VendorRegistry; name: string;
                  stop: proc (): bool {.gcsafe.} = nil): VendorColumn
```

The value of the vendor field `name` (see the module documentation) for every trace of `f`: `numbers` for an integer or float field (NaN where absent), `texts` for a text field or bytes (as lowercase hex; "" where absent), with the field's `kind`, `unit`, `level` and the count of traces with no value (`absent`).

Only the target that holds the field is decoded, from that trace's mapped header bytes; the map is chosen per block as `decodeAll` chooses it. The name is resolved among the maps that apply to the file's first record (SEG-D) or the file (SEG-Y); other records use the maps that apply to them, so a record no map applies to gives absent values. A record-level field gives its record's value for each of the record's traces. A trace (for a record-level field, a record) reads the first block its target is for, in the order `decodeVendorAreas` decodes them (as `decodeAll` does for "the first block of that name"): when the field is off there (its `(when)`, its sentinel) a later block that has it is not looked at. The value is that target's own field, also when targets without `(match)` share the block and another of them has a field of the same name. `absent` counts the traces with no value; a field that holds NaN (a float with that value) is present and reads NaN in `numbers` as an absent one does.

`kind`, `unit` and `level` are those of the first record's map. When a later record's map defines the same name with another kind or level, that record's values are absent (never converted); with another unit they are kept; either way `mixed` is set and `mixedWhy` says what differs. An integer beyond 2^53 loses its low bits as a float64: use `vendorColumnInt`. `stop` is asked every 4096 traces (a record-level field: once per record); when it returns true the column is empty and `stopped` is set. It must be gcsafe: capture a parameter or a local `ref`, not a global. Raises `ValueError` for an unknown or ambiguous name, a repeat field named without `[i]`, a closed file, SEG-2, and headers that lie outside the file, and `SegTruncatedError` for a file cut short.

Raises: ValueError, KeyError, Exception, IOError, SegTruncatedError.

### `vendorColumnInt`

```nim fragment
proc vendorColumnInt(f: SeismicFile; reg: VendorRegistry; name: string;
                     stop: proc (): bool {.gcsafe.} = nil): VendorColumnInt
```

`vendorColumn` for an unscaled integer field, exactly: `values` holds the raw integer (an unsigned 64-bit field as the int64 `decode` gives) and `present` says which traces have one (`values` is 0 elsewhere), so a microsecond time keeps every digit. Raises `ValueError` as `vendorColumn` does, and for a field that is not an integer or has a `scale` or `offset` (its shown value is a float).

Raises: ValueError, KeyError, Exception, IOError, SegTruncatedError.

## parseSEG/vendor/maps

Vendor maps: declarative NIF descriptions of vendor-specific header areas, loaded at runtime (design: `docs/design/vendor_maps.md`).

```
(.nif27)
(vendormap "acme-extended" (version 1)
  (match (format segd) (rev 2.0 2.1) (manufacturer 99))
  (doc "ACME record info in the SEG-D extended header")
  (target (kind extendedHeader) (blockIndex 1) (name acmeRecordInfo)
    (field crewName (at 1) (len 16) (enc ascii) (trim right))
    (field status (at 17) (enc u8) (bits (0 clipped) (1 dead)))
    (field unitSn (at 18) (len 4 n) (enc bcd))
    (field tilt (at 20) (enc i16) (scale 0.01) (unit "deg"))
    (repeat (count (ref nChannels)) (stride 8) (at 33)
      (field chanId (at 1) (enc u32)) (field gain (at 5) (enc f32)))))
```

- Offsets are 1-based within the target, like the spec tables. `(len 4 n)` is a length in nibbles; `(nibble low)` starts a field at the low nibble. Hex numbers may be written `0xB0` or `"0xB0"`; `(len 4n)` = `(len 4 n)`. `;` starts a comment. Maps are limited to 1 MB, nesting depth 64 and offsets/lengths/counts of 1,000,000.

- Encodings: `u8 u16 u24 u32 u64 i8 i16 i24 i32 i64 f32 f64 ibm32 bcd fixedpt ascii ebcdic raw unibble inibble` (`fixedpt` = `i24.u16`, 5 bytes; `unibble`/`inibble` = unsigned/signed binary of `(len N n)` nibbles, 1..16, from the high or the `(nibble low)` nibble: 4-bit and 12-bit fields).

- Per field: `byteOrder` (big/little; default: the file's), `scale`, `offset`, `unit`, `enum`, `bits`, `sentinel` (a raw value meaning "absent"), `trim` (left/right/both, text).

- `repeat` decodes a group `count` times (a number or `(ref field)`), at `at + i * stride`; its fields are named `name[i]`.

- `(match (at N) (bytes b...))` in a target: the block must hold those bytes. Without `blockIndex` the target applies to every block of its area (32-byte blocks of the SEG-D extended and external header, each general header block and trace header extension) that holds them, wherever it sits; each such target gives a `VendorBlock` of its own (`decodeAll`).

- `(when <source> <test>)` on a field, and `(group (when ...) (field ...)...)` for several: the field is decoded only if the source has the value; otherwise it is absent, without a diagnostic. Source: `(field earlier)`, `(byte N)`, `(highNibble N)`, `(lowNibble N)`, or the same byte in a block of the record's extended/external/general headers, `(record <area> (match ...) (byte N))`. Test: `(is v)`, `(in v...)`, `(range lo hi)`. A field whose own conditions failed is absent for the conditions that name it.

- `(layout (entry name (at N) (type int4) (divisor D)) ...)`: SEG-Y trace header entries that go over the file's layout when the map applies (`vendorLayout`, `OpenOptions.vendors`); `divisor`: the stored number is D times the value. A map with a layout needs no target.

- `(deadTraceEdit N ...)`: SEG-D trace edit codes (trace header byte 12) from 3 to 255 that say, in the files the map applies to, that a trace is dead, besides the standard's 1 and 2 (`deadTraceEdits`). A map with this clause needs no target.

- In the map's `(match ...)`: `(hasBlock <area> (match ...))` requires such a block in `extendedHeader`, `externalHeader` or `generalHeader`; each counts one in the specificity.

Loading compiles each map into flat field plans, so decoding is a loop over precomputed offsets. Nothing here is fatal: malformed maps and fields that do not fit the data become diagnostics, and raw bytes are always kept by the format readers.

### `VendorTargetKind`

```nim fragment
VendorTargetKind = enum
  vtExtendedHeader = "extendedHeader", ## SEG-D extended header (whole area or a block).
  vtExternalHeader = "externalHeader", ## SEG-D external header.
  vtGeneralHeader = "generalHeader", ## SEG-D GH#N, N ≥ 3, non-standard.
  vtBlock = "block",        ## SEG-D 3.x 32-byte block by type byte.
  vtTraceExt = "traceExt",  ## SEG-D trace header extension #k, k ≥ 2.
  vtTrailer = "trailer",    ## SEG-D general trailer blocks.
  vtBinaryHeaderBytes = "binaryHeaderBytes", ## SEG-Y unassigned binary header bytes.
  vtTraceHeaderBytes = "traceHeaderBytes", ## SEG-Y unassigned trace header bytes.
  vtTraceHeaderBlock = "traceHeaderBlock", ## SEG-Y proprietary 240-byte trace header.
  vtStanza = "stanza"        ## SEG-Y extended text / trailer stanza.
```

Where vendor data lives (design table "What a map can target").

### `VendorEncoding`

```nim fragment
VendorEncoding = enum
  veU8 = "u8", veU16 = "u16", veU24 = "u24", veU32 = "u32", veU64 = "u64",
  veI8 = "i8", veI16 = "i16", veI24 = "i24", veI32 = "i32", veI64 = "i64",
  veF32 = "f32", veF64 = "f64", veIbm32 = "ibm32", veBcd = "bcd",
  veFixedPt = "fixedpt", veAscii = "ascii", veEbcdic = "ebcdic", veRaw = "raw",
  veUNib = "unibble", veINib = "inibble" ## `unibble` / `inibble`: an unsigned / signed binary number of `(len N n)`
                                         ## nibbles (1..16), from the high or `(nibble low)` nibble of the byte.
```

How a field's bytes are encoded (`(enc ...)`).

### `VendorTrim`

```nim fragment
VendorTrim = enum
  trimNone = "none", trimLeft = "left", trimRight = "right", trimBoth = "both"
```

Which blanks a text field drops (`(trim ...)`).

### `VendorEnumLabel`

```nim fragment
VendorEnumLabel = object
  value*: int64              ## The raw value.
  label*: string             ## Its label.
```

One `(enum ...)` entry: the label of a raw value.

### `VendorBitFlag`

```nim fragment
VendorBitFlag = object
  bit*: int                  ## Bit number.
  name*: string              ## Its name.
```

One `(bits ...)` entry: the name of a bit (0 = least significant).

### `VendorBytesMatch`

```nim fragment
VendorBytesMatch = object
  byteOff*: int              ## 0-based offset within the block.
  bytes*: seq[byte]          ## The bytes the block must hold there.
```

A compiled `(match (at N) (bytes b...))`: the block must hold `bytes` from `byteOff`. A block too short for it does not match.

### `VendorCondSource`

```nim fragment
VendorCondSource = enum
  csField,                  ## The raw value of an earlier field of the same target.
  csByte,                   ## A raw byte of the block.
  csHighNibble,             ## The high nibble of a raw byte.
  csLowNibble                ## The low nibble of a raw byte.
```

What a `(when ...)` condition reads.

### `VendorCondition`

```nim fragment
VendorCondition = object
  source*: VendorCondSource  ## What is read.
  fieldName*: string         ## `csField`: the field read.
  fieldIndex*: int           ## `csField`: its index in the target's `fields`.
  byteOff*: int              ## Other sources: 0-based byte offset.
  recordArea*: Option[VendorTargetKind] ## Some: read the byte in the first block of
                                        ## this record-level area (see `VendorContext`) holding `recordMatch`.
  recordMatch*: seq[VendorBytesMatch] ## Byte runs the `recordArea` block must hold.
  isRange*: bool             ## `(range lo hi)`; otherwise `(is v)` or `(in v...)` in `values`.
  values*: seq[int64]        ## The values of `(is v)` or `(in v...)`.
  lo*, hi*: int64            ## The bounds of `(range lo hi)`, both included.
  line*: int                 ## Line in the map, for messages.
```

A compiled `(when <source> <test>)`. Several conditions on a field all have to hold; a field whose condition fails is absent, without a diagnostic.

### `VendorFieldPlan`

```nim fragment
VendorFieldPlan = object
  name*: string              ## The field's name.
  byteOff*: int              ## 0-based byte offset within the target (or repeat element).
  lowNibble*: bool           ## Starts at the low nibble of `byteOff`.
  len*: int                  ## Bytes (nibbles for `bcd` given in nibbles; see `nibbles`).
  nibbles*: int              ## Length in nibbles (2 per byte for byte-sized fields).
  enc*: VendorEncoding       ## How the bytes are encoded.
  order*: Option[ByteOrder]  ## The field's own byte order; none: the file's.
  scale*, offset*: float64   ## Value = raw × scale + offset, when `scaled`.
  scaled*: bool              ## `scale` or `offset` was given.
  unit*: string              ## The unit text, "" for none.
  enums*: seq[VendorEnumLabel] ## Labels of raw values.
  bits*: seq[VendorBitFlag]  ## Names of bits.
  sentinel*: Option[int64]   ## A raw value meaning "absent".
  trim*: VendorTrim          ## Text fields only.
  conds*: seq[VendorCondition] ## `(when ...)` (own and of enclosing `(group)`s); all must hold.
```

A compiled field.

### `VendorRepeatPlan`

```nim fragment
VendorRepeatPlan = object
  count*: int                ## Fixed count, or -1 when `countRef` names a field.
  countRef*: string          ## The field holding the count, or "".
  stride*: int               ## Bytes per element.
  byteOff*: int              ## 0-based offset of element 0.
  fields*: seq[VendorFieldPlan] ## Offsets within an element.
```

A compiled `(repeat ...)` group.

### `VendorTarget`

```nim fragment
VendorTarget = object
  kind*: VendorTargetKind    ## Which vendor area the data is in.
  name*: string              ## Name of the decoded block.
  blockIndex*: int           ## 1-based block within the area; -1 (omitted) = the whole area.
  blockType*: int            ## SEG-D 3.x block type byte; -1 = any.
  where*: string             ## e.g. `traceHeader`, `generalHeader`; "" = any.
  headerName*: string        ## SEG-Y proprietary trace header name; "" = any.
  stanza*: string            ## SEG-Y stanza `COMPANY:NAME`; "" = any.
  extIndex*: int             ## SEG-D trace header extension number k; -1 = any.
  fields*: seq[VendorFieldPlan] ## Fields at fixed offsets.
  repeats*: seq[VendorRepeatPlan] ## Repeated groups of fields.
  matches*: seq[VendorBytesMatch] ## `(match ...)`: with no `blockIndex`, every block of the
                                  ## area whose bytes hold all of these; with one, that block if it does.
```

A compiled `(target ...)`: where the data is and its fields.

### `VendorRevision`

```nim fragment
VendorRevision = object
  major*, minor*: int        ## E.g. 2.1 is major 2, minor 1.
```

A revision as major.minor (minor 10 is not 1.0 more than 9).

### `VendorRevisionRange`

```nim fragment
VendorRevisionRange = object
  first*, last*: VendorRevision ## Both included.
```

Revisions `first .. last`, both included.

### `VendorBlockMatch`

```nim fragment
VendorBlockMatch = object
  area*: VendorTargetKind    ## `vtExtendedHeader`, `vtExternalHeader` or `vtGeneralHeader`.
  matches*: seq[VendorBytesMatch] ## Byte runs one block must all hold.
```

A map-level `(hasBlock <area> (match ...)...)`: some block of a record-level area holds all the byte runs.

### `VendorMatch`

```nim fragment
VendorMatch = object
  format*: Option[SeismicKind] ## `skSegd` or `skSegy`; none = any.
  revisions*: Option[VendorRevisionRange] ## The `(rev min [max])` clause; none = any.
  manufacturers*: seq[int]   ## SEG-D manufacturer codes; empty = any.
  serialMin*, serialMax*: int64 ## -1 = unbounded.
  textContains*: seq[string] ## Texts the SEG-Y textual header must hold.
  blocks*: seq[VendorBlockMatch] ## `hasBlock` clauses; each counts one in the specificity.
```

A map's `(match ...)`: the files it applies to.

### `VendorMap`

```nim fragment
VendorMap = object
  name*: string              ## The map's name.
  version*: int              ## The map's own version number.
  doc*: string               ## The map's description.
  source*: string            ## File the map was loaded from.
  match*: VendorMatch        ## Which files the map applies to.
  targets*: seq[VendorTarget] ## Where the data is and how to decode it.
  layout*: seq[LayoutEntry] ## The map's `(layout ...)`: SEG-Y trace header entries that go over the file's own
                            ## layout (`vendorLayout`), so the keys and `fieldValue` read them.
  deadTraceEdits*: set[uint8] ## The map's `(deadTraceEdit ...)`: SEG-D trace edit codes that mean a dead trace,
                              ## besides 1 and 2; empty without the clause.
```

A loaded vendor map.

### `VendorContext`

```nim fragment
VendorContext = object
  format*: SeismicKind       ## `skSegd` or `skSegy`.
  revision*: VendorRevision  ## e.g. 2.1.
  manufacturer*: int         ## SEG-D GH#1 manufacturer code; -1 if unknown.
  serial*: int64             ## Manufacturer serial number; -1 if unknown.
  text*: string              ## SEG-Y textual header (for `textContains`).
  byteOrder*: ByteOrder      ## The file's byte order (default for fields).
  extended*: seq[byte]       ## SEG-D extended header, whole 32-byte blocks (for `hasBlock`).
  external*: seq[byte]       ## SEG-D external header, whole 32-byte blocks.
  general*: seq[byte]        ## SEG-D general header blocks after GH#2, 32 bytes each.
```

Facts about a file that maps are matched against.

### `VendorArea`

```nim fragment
VendorArea = object
  kind*: VendorTargetKind    ## Which vendor area the bytes are.
  blockIndex*: int           ## 1-based block within the area, -1 for the whole area.
  blockType*: int            ## SEG-D 3.x block type byte, -1 if none.
  where*: string             ## SEG-D 3.x: `generalHeader` or `traceHeader`.
  headerName*: string        ## SEG-Y proprietary trace header name.
  stanza*: string            ## SEG-Y stanza `COMPANY:NAME`.
  extIndex*: int             ## SEG-D trace header extension number k, -1 if none.
```

A vendor area handed to `decode`.

### `VendorValueKind`

```nim fragment
VendorValueKind = enum
  vvInt, vvFloat, vvText, vvBytes
```

The kind of a decoded value.

### `VendorValue`

```nim fragment
VendorValue = object
  case kind*: VendorValueKind ## Picks the value field below.
  of vvInt:
    intVal*: int64           ## An integer value.
  of vvFloat:
    floatVal*: float64       ## A float value (also a scaled integer).
  of vvText:
    text*: string            ## A text value.
  of vvBytes:
    bytes*: seq[byte]        ## The raw bytes.
  unit*: string              ## The field's unit text, "" for none.
  label*: string             ## Enum label, if the value has one.
  flags*: seq[string]        ## Names of set bits, for `bits` fields.
```

A decoded field value.

### `VendorField`

```nim fragment
VendorField = object
  name*: string              ## The field's name (`name[i]` inside a repeat).
  value*: VendorValue        ## Its decoded value.
```

One decoded field of a `VendorBlock`.

### `VendorBlock`

```nim fragment
VendorBlock = object
  mapName*: string           ## The map (or code decoder) that decoded it.
  name*: string              ## The target's name.
  blockNumber*: int = -1 ## The block it was decoded from: its 1-based number in the area
                         ## (general header: GH#N), or the trace header extension number;
                         ## -1 for a whole area or a block with no number.
  fields*: seq[VendorField]  ## The decoded fields, in target order.
```

Decoded vendor data, beside the raw bytes the readers keep.

### `VendorDecoder`

```nim fragment
VendorDecoder = proc (bytes: openArray[byte]; area: VendorArea;
                      ctx: VendorContext): Option[VendorBlock] {.nimcall,
    gcsafe, raises: [CatchableError].}
```

A code decoder: the decoded block (its `mapName` is set to the name the decoder was registered under), or none if it does not handle these bytes. It must be gcsafe: it cannot use a global that holds GC'ed memory (a string, seq, `ref` or `Table`).

### `VendorFieldAbsentError`

```nim fragment
VendorFieldAbsentError = object of ValueError
```

`setVendorField` and `clearVendorField`: no map applies to the area or the field is not decoded there (unknown, its `(when)` fails, beyond the area, or a repeat's element is missing), as against a value that cannot be written.

### `VendorRegistry`

```nim fragment
VendorRegistry = object
  maps*: seq[VendorMap]      ## Loaded maps, in load order.
```

Loaded maps and registered code decoders.

### `VendorBlockSize`

```nim fragment
VendorBlockSize = 32
```

Bytes of a block that a content `match` is tried on (SEG-D).

### `usesRecordBlocks`

```nim fragment
func usesRecordBlocks(m: VendorMap): bool
```

True when the map reads the record-level blocks of `VendorContext` (`hasBlock`, `(when (record ...))`).

Raises nothing.

### `loadVendorMap`

```nim fragment
proc loadVendorMap(nif: string; source = ""): VendorMap
```

Parses and compiles one vendor map. Raises `ValueError` (with a line number) for a malformed map.

Raises: ValueError.

### `checkVendorMap`

```nim fragment
proc checkVendorMap(m: VendorMap): seq[string]
```

Problems that do not stop a map from loading: overlapping fields within a target (bit-level reuse is sometimes intended; fields under `(when)` are not compared, as they may exclude each other), and content `match` clauses and conditions that read beyond the 32-byte blocks of SEG-D (they can never hold, or the field is never decoded), and two targets that can decode one block and give the same field name.

Raises nothing.

### `vendorSearchPath`

```nim fragment
proc vendorSearchPath(): seq[string]
```

The built-in `vendormaps/` directory of the repository, then the directories in `PARSESEG_VENDOR_PATH` (separated by the platform's path separator).

Raises nothing.

### `addMap`

```nim fragment
proc addMap(reg: var VendorRegistry; m: sink VendorMap)
```

Adds a loaded map to the registry.

Raises nothing.

### `loadVendorMaps`

```nim fragment
proc loadVendorMaps(reg: var VendorRegistry; paths: openArray[string];
                    log: var DiagLog)
```

Loads every `*.nif` file in `paths` (directories or files). A map that does not load is reported (`dcVendorMap`) and skipped.

Raises nothing.

### `registerVendorDecoder`

```nim fragment
proc registerVendorDecoder(reg: var VendorRegistry; manufacturer: int;
                           kind: VendorTargetKind; name: string;
                           decoder: VendorDecoder)
```

Registers a code decoder for (manufacturer, kind); -1 = any manufacturer. Code decoders are tried before maps.

Raises nothing.

### `decodeTarget`

```nim fragment
proc decodeTarget(t: VendorTarget; b: openArray[byte]; order: ByteOrder;
                  blk: var VendorBlock; problems: var seq[string];
                  ctx: VendorContext = VendorContext())
```

Decodes `t`'s fields from `b` into `blk`; fields that do not fit are listed in `problems` (sentinel values and fields whose `(when)` fails are simply absent; a condition on a field that is absent for its own conditions fails). `ctx` supplies the record-level blocks of `(when (record ...))` conditions.

Raises nothing.

### `vendorLayout`

```nim fragment
func vendorLayout(reg: VendorRegistry; ctx: VendorContext): seq[LayoutEntry]
```

The `(layout)` entries of the most specific map with a layout that applies to `ctx` (the one loaded first when equally specific); empty when none does. `openSeismic` merges them over a SEG-Y file's layout (`OpenOptions.vendors`).

Raises nothing.

### `applies`

```nim fragment
func applies(m: VendorMap; ctx: VendorContext): bool
```

True when every clause of the map's `match` holds for `ctx`.

Raises nothing.

### `decodeAll`

```nim fragment
proc decodeAll(reg: VendorRegistry; ctx: VendorContext; area: VendorArea;
               bytes: openArray[byte]; log: var DiagLog; loc = Location()): seq[
    VendorBlock]
```

Decodes a vendor area: a registered code decoder for (manufacturer, kind) first, then the most specific matching map with a target for the area. Empty when nothing applies (the caller keeps the raw bytes and may report `dcVendorBlock`). The targets without `match` give one block together (first); each target with `match` that holds gives a block of its own, so two targets never merge their fields. Problems become diagnostics.

Raises nothing.

### `decode`

```nim fragment
proc decode(reg: VendorRegistry; ctx: VendorContext; area: VendorArea;
            bytes: openArray[byte]; log: var DiagLog; loc = Location()): Option[
    VendorBlock]
```

`decodeAll`'s first block, or none when nothing applies. Use `decodeAll` when a map has several targets with `match`.

Raises nothing.

### `setVendorField`

```nim fragment
proc setVendorField(reg: VendorRegistry; ctx: VendorContext; area: VendorArea;
                    bytes: var openArray[byte]; field: string;
                    value: VendorValue)
```

Sets the field `field` (`name[i]` inside a repeat) in the bytes of a vendor area, as `decode` would read it back: the same map and target are chosen (code decoders are not consulted: they have no field plans), `scale` and `offset` are inverted, and only the field's own bytes change. The target is the first one, in the order `decodeAll` reads them (those without `match`, then those with), where the field is decoded: a target whose `(when)` for it fails is skipped, so reading the block back gives the value written. Text shorter than the field is padded with spaces (on the left under `(trim left)`), so under `(trim none)` it reads back padded; bytes 128 to 255 are written as they are. A 64-bit unsigned field takes the int64 `decode` gives. Raises `ValueError`, leaving `bytes` as they were, when no map or target applies, the field is unknown or not decoded here (its `(when)` fails, or a repeat's element is not among those `decode` gives), the area is too short, the value does not fit, equals the field's `sentinel` (use `clearVendorField`), or the encoding cannot be written (`ibm32`, `fixedpt`). A map or field that does not apply raises `VendorFieldAbsentError`, a `ValueError`; the others are plain `ValueError`.

Raises: VendorFieldAbsentError, ValueError.

### `clearVendorField`

```nim fragment
proc clearVendorField(reg: VendorRegistry; ctx: VendorContext; area: VendorArea;
                      bytes: var openArray[byte]; field: string)
```

Writes the field's `sentinel` into the bytes, so `decode` finds no value. Raises `ValueError` as `setVendorField` does, and when the field has no sentinel.

Raises: VendorFieldAbsentError, ValueError.

### `[]`

```nim fragment
func `[]`(blk: VendorBlock; name: string): lent VendorValue
```

The value of field `name`. Raises `KeyError` if it was not decoded.

Raises: KeyError.

### `contains`

```nim fragment
func contains(blk: VendorBlock; name: string): bool
```

True when field `name` was decoded (`name in blk`).

Raises nothing.

### `toFloat`

```nim fragment
func toFloat(v: VendorValue): float64
```

A numeric value as float64; NaN for text and bytes.

Raises nothing.

## parseSEG/vendor/scaffold

Vendor map scaffolding: finds the vendor areas of a file that no loaded map or decoder handles, and writes a skeleton map for them, the starting point for describing a new vendor's layout.

Areas looked at:

- SEG-D: extended and external header blocks (by block index), Rev 3 general header and trace header blocks of user (0xB0-0xFF) or undefined types (by type), Rev 1/2 trace header extensions #2 and later (by position).

- SEG-Y: the binary header's unassigned bytes and the trace header's (181-240) when they are not all zero, and proprietary trace header blocks (by name).

Each area's bytes are compared over every occurrence (every record or trace), and its skeleton target lists runs of bytes that never change (with their value), runs that vary, and text-looking runs, as `raw` and `ascii` fields. The result loads as a map (`loadVendorMap`), so it can be checked and applied at once, then refined by hand.

### `VendorScaffold`

```nim fragment
VendorScaffold = object
  format*: SeismicKind       ## `skSegd` or `skSegy`.
  revision*: VendorRevision  ## The file's revision, for the map's `match`.
  manufacturer*: int         ## SEG-D manufacturer code, -1 for SEG-Y.
  source*: string            ## The file scanned.
```

Unmapped vendor areas of a file, ready to write as a skeleton map.

### `scaffoldVendorMap`

```nim fragment
proc scaffoldVendorMap(path: string; reg: VendorRegistry): VendorScaffold
```

The unmapped vendor areas of the SEG-D or SEG-Y file `path` (areas that `reg` already decodes are left out). Raises `IOError` if `path` cannot be read and `ValueError` if it is neither standard (SEG-2 has no vendor maps yet).

Raises: IOError, IOError, CatchableError, ValueError.

### `len`

```nim fragment
func len(s: VendorScaffold): int
```

Unmapped areas found.

Raises nothing.

### `toNif`

```nim fragment
proc toNif(s: VendorScaffold; name = ""): string
```

The skeleton map as NIF text (it loads with `loadVendorMap`); "" when there is no unmapped area (a map needs at least one target).

Raises nothing.

## parseSEG/version

The package version, defined once: in `parseSEG.nimble`, which every build reads at compile time.

`-d:NimblePkgVersion` is not read: Nimble sets it to the version of the package it builds, which is the user's program.

### `PackageVersion`

```nim fragment
PackageVersion = "0.33.1"
```

The package version, e.g. "0.4.0".
