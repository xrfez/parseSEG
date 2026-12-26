## SPS (Shell Processing Support) survey files: Rev 1.0 (1993) and Rev 2.1
## (2006). Spec note: `docs/spec/sps.md`.
##
## An SPS survey is a set of files that share one block of header (H)
## records: receiver points (R), source points (S), relations (X: field
## record and channel → source and receiver stations; O: the same layout in
## the receiver domain, see `SpsRelation`) and, optionally, comments (C).
## `readSps` reads any mix into one `SpsFile`. `writeSps` preserves raw records
## and encodes edits to standard-column records. A record of a kind read with
## the caller's columns is written only from its raw text; otherwise the
## whole write is withheld.
##
## Reading continues after a bad record. Each diagnostic in `SpsFile.log`
## gives the 0-based line number (`record`) and, for a field, its range
## (`column`..`lastColumn`). Every record keeps its raw text, so an unedited
## record is written back byte for byte. `SpsOptions.keepRaw = false` reads
## only the values and uses less memory. The reader processes the file in
## chunks and parses each record in place at about 200 MB/s.
##
## Decisions on the spec's open points (`docs/spec/sps.md` §11):
## - Rev 2.1 F10.2 fields without a `.` read as integers (`5646` = 5646.0);
##   `SpsOptions.strictImpliedDecimals` reads them the FORTRAN way (56.46).
## - Rev 1.0 line and point names are text; `line`/`point` hold their numeric
##   value when the name is a number, else NaN (see `survey/join` for line
##   name maps).
## - The revision comes from H00 (`SPS 2.1` / `SPS001`, also `SPS V1.0`,
##   `SPS REV 2.1`), else from the column layout of the first data records
##   (a warning says which was taken), unless the caller sets it.

import std/[options, streams, strutils, math, os]
import ../common/[coordref, diagnostics, errors, outputfile, progress]
import ../private/progressticker
import ../private/sharedfile
import ./[textrec, cards, linespans]

export textrec, diagnostics, coordref

type
  SpsRevision* = enum
    ## The SPS format revision, which fixes the record columns.
    spsAuto = "auto" ## Detect (only as an option).
    sps10 = "1.0" ## SEG 1993 (original Shell format).
    sps21 = "2.1" ## Rev 2.1 (2006).

  SpsHeader* = object
    ## An H record: `code` is cols 2-4 trimmed (`"00"`, `"021"`, `"400"`).
    code*: string
    description*: string ## Cols 5-32, trailing blanks trimmed.
    data*: string ## Cols 33-80, trailing blanks trimmed (H26: cols 5-80).
    raw*: string ## The line as read; "" for a built record.

  SpsPointKind* = enum
    ## The record type of a point record (column 1). It also says what the
    ## points of a P1 file are (`addP1`).
    pkReceiver = "R"
    pkSource = "S"

  SpsPoint* = object
    ## An R (receiver) or S (source) point record. Missing numbers are NaN,
    ## missing day/time parts -1.
    kind*: SpsPointKind
    lineName*: string ## The line field as text (trimmed).
    pointName*: string ## The point field as text (trimmed).
    line*, point*: float64 ## Numeric line and point; NaN for non-numeric 1.0 names.
    index*: int ## Point index 1-9 (blank reads as 1).
    code*: string ## Point code (A2, trimmed).
    staticCorrection*: float64 ## ms.
    pointDepth*: float64 ## Depth below the surface to the top of the charge or array.
    seismicDatum*: float64 ## Datum relative to the H17 vertical datum, + above.
    upholeTime*: float64 ## ms.
    waterDepth*: float64
      ## Water surface above the bottom; 1.0 in metres, 2.1 header units.
    easting*, northing*: float64 ## Grid units (H20).
    elevation*: float64 ## Surface elevation (m) relative to the H17 vertical datum.
    dayOfYear*: int
    hour*, minute*, second*: int
    raw*: string

  SpsRelation* = object
    ## An X record: channels `fromChannel..toChannel` (step
    ## `channelIncrement`) of field record `fieldRecord` were recorded from
    ## receivers `fromReceiver..toReceiver` on `rcvLine`, shot at
    ## (`srcLine`, `srcPoint`, `srcIndex`).
    ##
    ## An O record (receiver domain, `recordType` `'O'`) has the same layout
    ## with the roles swapped: traces `fromChannel..toChannel` of gather
    ## `fieldRecord` were recorded at the receiver in the source fields, from
    ## the sources `fromReceiver..toReceiver` on `rcvLine` (see
    ## `survey/join`). Files ending in `.o`, `.o01` or `.ops` can hold O
    ## relations as `X` records.
    recordType*: char = 'X' ## `X`, or `O` for a receiver-domain record.
    fieldTape*: string
    fieldRecord*: int64
    recordIncrement*: int ## Step between consecutive records of one shot and spread.
    instrumentCode*: char ## Code of the instrument in the header tables.
    srcLineName*, srcPointName*: string
    srcLine*, srcPoint*: float64
    srcIndex*: int ## The source's point index (as `SpsPoint.index`).
    fromChannel*, toChannel*: int64
    channelIncrement*: int ## Channel step from one receiver to the next.
    rcvLineName*, fromReceiverName*, toReceiverName*: string
    rcvLine*, fromReceiver*, toReceiver*: float64
    rcvIndex*: int ## The receivers' point index.
    raw*: string

  GridUnit* = object
    ## The unit of an SPS survey's grid coordinates (easting, northing): H20
    ## and H201. Coordinates are never rescaled; this says what they are in.
    name*: string ## H20, as written (`feet`, `Metres`); "" when not given.
    metres*: float64 = NaN ## H201: metres per grid unit; NaN when not given.

  SpsFile* = object ## The records of one or more SPS files, in file order per kind.
    name*: string ## Path or name, for diagnostics.
    revision*: SpsRevision = sps21
      ## The layout of the records: `sps10` or `sps21` (a built file is 2.1
      ## unless it says otherwise; `spsAuto` counts as 2.1).
    revisionDeclared*: bool ## The revision came from H00.
    layout*: TextLayout
    crlf*: bool ## Lines ended in CR LF (the spec's disk layout).
    headers*: seq[SpsHeader]
    points*: seq[SpsPoint] ## R and S records.
    relations*: seq[SpsRelation] ## X records.
    comments*: seq[string] ## C records (cols 2-80).
    others*: seq[string] ## Blank, `EOF` and unknown lines, kept raw.
    options*: SpsOptions ## How the file was read (decimals mode, revision).
    finalNewline*: bool = true ## The last line had a terminator.
    order*: seq[SpsEntry] ## Every record in file order, for writing.
    log*: DiagLog

  SpsEntryKind* = enum
    ## The list a record of the file went to (see `SpsEntry`).
    seHeader ## `headers`
    sePoint ## `points`
    seRelation ## `relations`
    seComment ## `comments`
    seOther ## `others`

  SpsEntry* = object
    ## Where record N of the file went: `kind` and the index in its list.
    ## `seOther` lines (blank, `EOF`, unparsable) are kept in `others`.
    kind*: SpsEntryKind
    at*: int

  Columns* = object
    ## Columns `first..last` of a record, 1-based and inclusive, as the
    ## specification numbers them. `first` = 0: the field is not in the file
    ## (it reads as missing).
    first*, last*: int

  SpsPointField* = enum
    ## A field of an R or S record. The string values are the names the
    ## reader's diagnostics give the field (`R.easting`).
    pfLine = "line"
    pfPoint = "point"
    pfIndex = "index"
    pfCode = "code"
    pfStatic = "staticCorrection"
    pfDepth = "pointDepth"
    pfDatum = "seismicDatum"
    pfUphole = "upholeTime"
    pfWater = "waterDepth"
    pfEasting = "easting"
    pfNorthing = "northing"
    pfElevation = "elevation"
    pfDay = "dayOfYear"
    pfTime = "time" ## hhmmss: six columns.

  SpsRelationField* = enum
    ## A field of an X or O record. The string values are the names the
    ## reader's diagnostics give the field (`X.fieldRecord`).
    rfTape = "fieldTape"
    rfRecord = "fieldRecord"
    rfRecordIncrement = "recordIncrement"
    rfInstrument = "instrumentCode" ## One column.
    rfSrcLine = "srcLine"
    rfSrcPoint = "srcPoint"
    rfSrcIndex = "srcIndex"
    rfFromChannel = "fromChannel"
    rfToChannel = "toChannel"
    rfChannelIncrement = "channelIncrement"
    rfRcvLine = "rcvLine"
    rfFromReceiver = "fromReceiver"
    rfToReceiver = "toReceiver"
    rfRcvIndex = "rcvIndex"

  # Arrays alone are interchangeable when their index enums have the same length.
  ColumnMap[F: SpsPointField | SpsRelationField] = object
    ranges: array[F, Columns]

  SpsPointColumns* = ColumnMap[SpsPointField]
    ## R and S ranges indexed by `SpsPointField`. Start with `specPointColumns`.
  SpsRelationColumns* = ColumnMap[SpsRelationField]
    ## X and O ranges indexed by `SpsRelationField`. Start with `specRelationColumns`.

  SpsReadAs* = enum
    ## What a data line is (`SpsOptions.readAs`).
    sraLetter = "letter" ## Its column 1 says: R, S, X or O.
    sraReceivers = "receivers" ## A receiver point, whatever column 1 holds.
    sraSources = "sources" ## A source point, whatever column 1 holds.
    sraRelation = "relation" ## A relation (X; O when column 1 says O).

  ColumnProblemKind* = enum
    ## Why column ranges cannot be read with (`check`).
    cpOverlap = "overlap" ## Two fields share a column.
    cpMissing = "missing" ## A field the reader needs is not in the file.
    cpInverted = "inverted" ## `last` before `first`.
    cpOutside = "outside" ## Past column 80 or in column 1 when `readAs = sraLetter`.
    cpWidth = "width" ## Not the width the field's format has (time, instrument code).

  ColumnProblem* = object
    ## One problem of column ranges (`check`); `$` says it in words.
    kind*: ColumnProblemKind
    field*: string ## The field's name (`easting`).
    columns*: Columns ## Its columns.
    other*: string ## `cpOverlap`: the field it shares a column with.
    otherColumns*: Columns ## `cpOverlap`: that field's columns.

  SpsOptions* = object ## How `readSps` reads a file.
    revision*: SpsRevision = spsAuto ## Force a revision.
    strictImpliedDecimals*: bool ## F10.2 without `.`: FORTRAN-implied decimals.
    layout*: TextLayout = tlLines ## Used only with `forceLayout`.
    forceLayout*: bool ## Don't detect the layout.
    keepRaw*: bool = true
      ## Keep the text of every R, S, X and O record (`raw`), so that
      ## `writeSps` writes unedited records back byte for byte. Without it a
      ## read takes about half the memory, and the writer can encode records
      ## read with standard columns from their values. A record of the kind
      ## whose columns were set (`pointColumns` for points, `relationColumns`
      ## for relations) is written only from its raw text, so `keepRaw: false`
      ## refuses only records of that kind.
      ## `SurveyGeometry.addSps(path)` reads that way.
    skipBinary*: bool
      ## Pass by lines that hold bytes no text holds (a NUL or another
      ## control character but tab, form feed and CR, or DEL; bytes above 127
      ## are text and never count): they are not read as records, a warning
      ## names each of the first few by its line and one counts them all, and
      ## each is an empty entry of `others` (so such a file is not written
      ## back byte for byte). Off: they are read as the records they start like.
    maxJunkBytes*: int64
      ## Stop reading once more than this many bytes in a row hold no SPS record: lines
      ## of an unknown record type, binary lines, pieces of over-long lines
      ## (blank lines neither end such a run nor count in it). The file turns
      ## into other data there: an error says from which byte, and `others`
      ## keeps at most about this much of it. 0 (the default): no bound.
    keepNames*: bool = true
      ## Keep the text of every line and point field (`lineName`,
      ## `pointName`, `srcLineName`, ...). Without it a field that reads as
      ## a number (every one in Rev 2.1) has its value and "" as its text,
      ## so a large relation file is read with a sixth of the strings: what
      ## a reader of the values (a join, a map) needs. A name that is not a
      ## number is kept either way. `writeSps` still writes unedited records
      ## (with `keepRaw`) back byte for byte.
    pointColumns*: Option[SpsPointColumns]
      ## Where the fields of point records stand, for a file that does not
      ## keep to the format; none (the default): the specification's for the
      ## file's revision (`specPointColumns`). Ranges that fail `check` raise
      ## `ValueError` before anything is read. The revision still decides how
      ## numbers read (1.0 names, 2.1 implied decimals); records read with
      ## these columns do not vote for it (see `readSps`). A point record of
      ## this kind can be written only from its raw text; otherwise the whole
      ## write is withheld.
    relationColumns*: Option[SpsRelationColumns]
      ## Where the fields of relation records stand; as `pointColumns`
      ## (`specRelationColumns`). A relation record of this kind can be
      ## written only from its raw text; otherwise the whole write is withheld.
    headerLines*: Natural
      ## The first n lines are the file's header: its H records are parsed,
      ## its other lines are kept raw in `others` (an info diagnostic counts
      ## them) and no line of it is read as data. Below them (with the
      ## default 0, everywhere) H records are header records with `sraLetter`.
    readAs*: SpsReadAs
      ## `sraLetter` (the default): column 1 says what a line is (H, R, S, X,
      ## O, C). Else every line below the `headerLines` but blank ones and
      ## `EOF` alone (the end marker) is a record of that kind, whatever
      ## column 1 holds (a relation is O when column 1 says O, else X).

func initSpsPoint*(kind = pkSource): SpsPoint =
  ## A point with every value missing (index 1).
  SpsPoint(
    kind: kind,
    line: NaN,
    point: NaN,
    index: 1,
    staticCorrection: NaN,
    pointDepth: NaN,
    seismicDatum: NaN,
    upholeTime: NaN,
    waterDepth: NaN,
    easting: NaN,
    northing: NaN,
    elevation: NaN,
    dayOfYear: -1,
    hour: -1,
    minute: -1,
    second: -1,
  )

func initSpsRelation*(): SpsRelation =
  ## A relation with every value missing (increments and indices 1).
  SpsRelation(
    recordType: 'X',
    fieldRecord: MissingInt,
    recordIncrement: 1,
    instrumentCode: '1',
    srcLine: NaN,
    srcPoint: NaN,
    srcIndex: 1,
    fromChannel: MissingInt,
    toChannel: MissingInt,
    channelIncrement: 1,
    rcvLine: NaN,
    fromReceiver: NaN,
    toReceiver: NaN,
    rcvIndex: 1,
  )

func headerValue(data: string): string =
  # An H record's value: up to the 2.1 terminator `;`, blanks trimmed; ""
  # for `N/A`.
  let i = data.find(';')
  result = (if i >= 0: data[0 ..< i] else: data).strip
  if cmpIgnoreCase(result, "N/A") == 0:
    result = ""

func gridUnit*(f: SpsFile): GridUnit =
  ## The grid unit the file's H20 (description) and H201 (factor to metres)
  ## give: the first of each; a value that is `N/A` or not a positive number
  ## is not given.
  result = GridUnit()
  var named, factored = false
  for h in f.headers:
    if h.code == "20" and not named:
      named = true
      result.name = headerValue(h.data)
    elif h.code == "201" and not factored:
      factored = true
      try:
        let v = parseFloat(headerValue(h.data))
        if v > 0 and v < Inf:
          result.metres = v
      except ValueError:
        discard

func known*(u: GridUnit): bool {.inline.} =
  ## The file gives a unit (a name or a positive factor).
  u.name.len > 0 or u.metres > 0

func measurementSystem*(u: GridUnit): int16 =
  ## The SEG-Y measurement system (binary header 3255-3256) of the unit: 1
  ## for metres, 2 for feet (international or US survey: H201 0.3048 or
  ## 0.3048006096, or a name such as `feet`, `ft`, `US survey feet` without a
  ## factor), 0 for anything else.
  const feet = [0.3048, 1200.0 / 3937.0]
  if u.metres > 0:
    if abs(u.metres - 1) <= 1e-9:
      return 1
    for f in feet:
      if abs(u.metres - f) <= 1e-9:
        return 2
    return 0
  let n = u.name.toLowerAscii
  if n in ["m", "meter", "meters", "metre", "metres"]:
    1
  elif n in ["ft", "foot", "feet"] or n.endsWith(" feet") or n.endsWith(" foot"):
    2
  else:
    0

# ------------------------------------------------------- coordinate reference --

func headerNumber(s: string): float64 =
  # A real of an H record ("" and N/A: NaN).
  let t = s.strip
  if t.len == 0 or cmpIgnoreCase(t, "N/A") == 0:
    return NaN
  try:
    result = parseFloat(t)
    if result.classify notin {fcNormal, fcZero, fcNegZero}:
      result = NaN
  except ValueError:
    result = NaN

func unsignedPart(s: openArray[char], point: bool): bool =
  # `s` is blanks, then digits (at least one), and with `point` a `.` and
  # digits after them: an I or F field as Fortran writes it, no sign.
  var i = 0
  while i < s.len and s[i] == ' ':
    inc i
  var digits = 0
  while i < s.len and s[i] in Digits:
    (inc i; inc digits)
  if point and i < s.len and s[i] == '.':
    inc i
    while i < s.len and s[i] in Digits:
      (inc i; inc digits)
  digits > 0 and i == s.len

func headerAngle(s: string): float64 =
  # `I3,I2,F6.3,A1`: degrees, minutes, seconds and N, S, E or W (S and W
  # negative): as in its 12 columns (blanks as Fortran writes them, or
  # zeros: `  5 0 0.000N`, `0153000.000E`), or the three parts separated by
  # blanks. NaN for anything else, never another reading: decimal degrees,
  # a sign, 60 minutes or seconds or more, more than 90° N/S or 180° E/W.
  let t = s.strip
  if t.len < 2 or cmpIgnoreCase(t, "N/A") == 0:
    return NaN
  let hemi = t[^1].toUpperAscii
  if hemi notin {'N', 'S', 'E', 'W'}:
    return NaN
  let body = t[0 ..< ^1]
  var d, m, sec = NaN
  if body.len <= 11:
    let f = align(body, 11) # back in its columns: the strip took leading blanks only
    if f[7] == '.' and f.toOpenArray(0, 2).unsignedPart(false) and
        f.toOpenArray(3, 4).unsignedPart(false) and
        (f[5 .. 6].strip.len == 0 or f.toOpenArray(5, 6).unsignedPart(false)) and
        f[8] in Digits and f[9] in Digits and f[10] in Digits:
      (d, m, sec) =
        (headerNumber(f[0 .. 2]), headerNumber(f[3 .. 4]), headerNumber(f[5 .. 10]))
  if d.isNaN:
    let parts = body.splitWhitespace
    if parts.len == 3 and parts[0].unsignedPart(false) and parts[1].unsignedPart(false) and
        parts[2].unsignedPart(true):
      (d, m, sec) =
        (headerNumber(parts[0]), headerNumber(parts[1]), headerNumber(parts[2]))
  if d.isNaN or m.isNaN or sec.isNaN or m >= 60 or sec >= 60:
    return NaN
  result = d + m / 60 + sec / 3600
  if result > (if hemi in {'N', 'S'}: 90.0 else: 180.0):
    return NaN
  if hemi in {'S', 'W'}:
    result = -result

func gridValue(s: string, letter: char): float64 =
  # F11.2,A1 of H232: a decimal without exponent and the letter `letter`
  # (E or N), which may be left out. NaN otherwise.
  var t = s.strip
  if t.len > 0 and t[^1] in Letters:
    if t[^1].toUpperAscii != letter:
      return NaN
    t.setLen t.len - 1
  var i = 0
  if i < t.len and t[i] in {'+', '-'}:
    inc i
  if not t.toOpenArray(i, t.len - 1).unsignedPart(true):
    return NaN
  headerNumber(t)

func headerFields(h: SpsHeader, n: int): seq[string] =
  # The data of `h` (columns 33 on) up to the 2.1 terminator `;`, as fields:
  # separated by commas (the free format), else `n` fields of 12 columns
  # each counted from column 33 before anything is stripped; each field
  # stripped. Empty for `N/A` or no data.
  let i = h.data.find(';')
  let d =
    if i >= 0:
      h.data[0 ..< i]
    else:
      h.data
  let all = d.strip
  if all.len == 0 or cmpIgnoreCase(all, "N/A") == 0:
    return
  if ',' in d:
    for p in d.split(','):
      result.add p.strip
  else:
    for k in 0 ..< n:
      result.add (
        if 12 * k < d.len: d[12 * k ..< min(d.len, 12 * k + 12)].strip
        else: ""
      )

func spsDatum(h: SpsHeader): GeodeticDatum =
  # H12, `3A4,3A4,F12.3,F12.7`: datum 33-44, spheroid 45-56, a 57-68, 1/f
  # 69-80; or the four separated by commas. The examples write it with
  # blanks between words instead (SPS 1.0 [p.15] `RD datum Bessel 1841
  # 6377397.155 299.15281`): when a column boundary cuts a word, the text
  # runs past column 80, or a and 1/f are not numbers in range, the record
  # is read by its tokens: the last two, if numbers in range, are a and 1/f,
  # and the names are unknown (which words name which is not said). Range:
  # a 6 350 000 - 6 400 000 m, 1/f 250 - 350 or 0 for a sphere (SEG-D Rev
  # 3.0 App. D table 1.2).
  result = GeodeticDatum()
  func axis(v: float64): bool =
    v >= 6_350_000.0 and v <= 6_400_000.0
  func flattening(v: float64): bool =
    v == 0 or (v >= 250.0 and v <= 350.0)
  let i = h.data.find(';')
  let raw = (if i >= 0: h.data[0 ..< i] else: h.data).strip(leading = false)
  if raw.strip.len == 0 or cmpIgnoreCase(raw.strip, "N/A") == 0:
    return
  if ',' in raw:
    let f = h.headerFields(4)
    template part(k: int): string =
      (if k < f.len: headerValue(f[k]) else: "")

    result.name = part(0)
    result.ellipsoid = part(1)
    result.semiMajorAxis = headerNumber(part(2))
    result.inverseFlattening = headerNumber(part(3))
    return
  template col(k: int): string =
    (if 12 * k < raw.len: raw[12 * k ..< min(raw.len, 12 * k + 12)]
    else: "")

  var columns = raw.len <= 48
  for b in [12, 24, 36]:
    if b < raw.len and raw[b - 1] != ' ' and raw[b] != ' ':
      columns = false
  let a = headerNumber(col(2))
  let f = headerNumber(col(3))
  if columns and (headerValue(col(2)).len == 0 or a.axis) and
      (headerValue(col(3)).len == 0 or f.flattening):
    result.name = headerValue(col(0))
    result.ellipsoid = headerValue(col(1))
    result.semiMajorAxis = a
    result.inverseFlattening = f
    return
  let t = raw.splitWhitespace
  if t.len >= 2:
    let (a2, f2) = (headerNumber(t[^2]), headerNumber(t[^1]))
    if a2.axis and f2.flattening:
      result.semiMajorAxis = a2
      result.inverseFlattening = f2

func namesProjection(s: string): bool =
  # H18 names a map projection: a word of the SPS 1.0 [p.7] list (Transverse
  # Mercator, UTM, Stereographic, Oblique Mercator, Lambert Conical) or of
  # another common family. Never a geographic CRS (latitude, longitude) or
  # a name it does not know (a local grid).
  var words: seq[string]
  for w in s.toLowerAscii.split({' ', '\t', '-', '/', '(', ')', ',', '.', '_'}):
    if w.len > 0:
      words.add w
  if "geographic" in words or "geographical" in words:
    return false
  for w in words:
    if w in [
      "mercator", "utm", "tm", "stereographic", "lambert", "conic", "conical", "albers",
      "cassini", "polyconic", "gauss", "kruger", "krovak", "azimuthal", "rso",
    ]:
      return true

func crs*(f: SpsFile): CoordinateReference =
  ## The coordinate reference system the header records give, the first of
  ## each: H12 (geodetic datum and spheroid: names, semi-major axis, inverse
  ## flattening), H17 (vertical datum, as written), H18 (projection type, as
  ## `projection.name`) and H19 (zone), and as projection parameters H210
  ## (standard parallels), H220 (central meridian), H231 (grid origin, in
  ## degrees, south and west negative), H232 (false easting and northing, in
  ## grid units) and H241 (scale factor). Fields are read by their columns
  ## (12 each from column 33, as the formats give them) or, where commas
  ## separate them, by the commas; H12 written with blanks between words
  ## gives its a and 1/f only (see `spsDatum`). `N/A`, and a field that does
  ## not read as its format (decimal degrees for dddmmss.sss, an exponent, a
  ## sign), are unknown, never read another way. The kind is `ckProjected`
  ## when H18 names a map projection (Transverse Mercator, UTM,
  ## Stereographic, Lambert, ...), else unknown (`Geographic`, a local
  ## grid). H14 (datum transformation), H242 and H256-H259 are not read;
  ## `gridUnit` gives the grid unit.
  result = CoordinateReference()
  var seen: seq[string]
  let units = f.gridUnit.name
  template param(label, units: string, v: float64) =
    # (not `name`, `unit`: a template parameter would replace the field names too)
    if not v.isNaN:
      result.projection.parameters.add CrsParameter(name: label, value: v, unit: units)

  for h in f.headers:
    if h.code in seen:
      continue
    seen.add h.code
    let data = headerValue(h.data)
    case h.code
    of "12":
      result.datum = spsDatum(h)
    of "17":
      result.verticalDatum = data
    of "18":
      result.projection.name = data
    of "19":
      result.projection.zone = data
    of "210":
      let a = h.headerFields(2)
      if a.len > 0:
        param("latitude of 1st standard parallel", "degree", headerAngle(a[0]))
      if a.len > 1:
        param("latitude of 2nd standard parallel", "degree", headerAngle(a[1]))
    of "220":
      param("longitude of central meridian", "degree", headerAngle(data))
    of "231":
      let a = h.headerFields(2)
      if a.len > 0:
        param("latitude of grid origin", "degree", headerAngle(a[0]))
      if a.len > 1:
        param("longitude of grid origin", "degree", headerAngle(a[1]))
    of "232":
      # 2(F11.2,A1): the values and their E / N letters.
      let a = h.headerFields(2)
      if a.len > 0:
        param("false easting", units, gridValue(a[0], 'E'))
      if a.len > 1:
        param("false northing", units, gridValue(a[1], 'N'))
    of "241":
      param("scale factor", "unity", headerNumber(data))
    else:
      discard
  if result.projection.name.namesProjection:
    result.kind = ckProjected

# ------------------------------------------------------------- column maps --

const SpsRecordColumns* = 80 ## The columns of an SPS record (a card).

func `[]`*[F](c: ColumnMap[F], field: F): lent Columns {.inline.} =
  ## The range of `field` in a point or relation map.
  c.ranges[field]

func `[]`*[F](c: var ColumnMap[F], field: F): var Columns {.inline.} =
  ## Edit either endpoint of the range of `field` in place.
  c.ranges[field]

func `[]=`*[F](c: var ColumnMap[F], field: F, value: Columns) {.inline.} =
  ## Set the range of `field`. Use `check` after editing the map.
  c.ranges[field] = value

iterator items*[F](c: ColumnMap[F]): Columns =
  ## The ranges in field order, including absent fields.
  for x in c.ranges:
    yield x

iterator pairs*[F](c: ColumnMap[F]): (F, Columns) =
  ## Each field and its range, in field order.
  for field, x in c.ranges:
    yield (field, x)

iterator mitems*[F](c: var ColumnMap[F]): var Columns =
  ## The ranges in field order, to edit in place. Use `check` after editing the map.
  for x in c.ranges.mitems:
    yield x

iterator mpairs*[F](c: var ColumnMap[F]): (F, var Columns) =
  ## Each field and its range to edit in place, in field order.
  for field, x in c.ranges.mpairs:
    yield (field, x)

func len*[F](c: ColumnMap[F]): int {.inline.} =
  ## The number of fields of the map: every value of `F`, in the file or not.
  c.ranges.len

func cols(first, last: int): Columns =
  Columns(first: first, last: last)

const
  specPoint: array[sps10 .. sps21, array[SpsPointField, Columns]] = [
    [
      pfLine: cols(2, 17),
      pfPoint: cols(18, 25),
      pfIndex: cols(26, 26),
      pfCode: cols(27, 28),
      pfStatic: cols(29, 32),
      pfDepth: cols(33, 36),
      pfDatum: cols(37, 40),
      pfUphole: cols(41, 42),
      pfWater: cols(43, 46),
      pfEasting: cols(47, 55),
      pfNorthing: cols(56, 65),
      pfElevation: cols(66, 71),
      pfDay: cols(72, 74),
      pfTime: cols(75, 80),
    ],
    [
      pfLine: cols(2, 11),
      pfPoint: cols(12, 21),
      pfIndex: cols(24, 24),
      pfCode: cols(25, 26),
      pfStatic: cols(27, 30),
      pfDepth: cols(31, 34),
      pfDatum: cols(35, 38),
      pfUphole: cols(39, 40),
      pfWater: cols(41, 46),
      pfEasting: cols(47, 55),
      pfNorthing: cols(56, 65),
      pfElevation: cols(66, 71),
      pfDay: cols(72, 74),
      pfTime: cols(75, 80),
    ],
  ]
  specRelation: array[sps10 .. sps21, array[SpsRelationField, Columns]] = [
    [
      rfTape: cols(2, 7),
      rfRecord: cols(8, 11),
      rfRecordIncrement: cols(12, 12),
      rfInstrument: cols(13, 13),
      rfSrcLine: cols(14, 29),
      rfSrcPoint: cols(30, 37),
      rfSrcIndex: cols(38, 38),
      rfFromChannel: cols(39, 42),
      rfToChannel: cols(43, 46),
      rfChannelIncrement: cols(47, 47),
      rfRcvLine: cols(48, 63),
      rfFromReceiver: cols(64, 71),
      rfToReceiver: cols(72, 79),
      rfRcvIndex: cols(80, 80),
    ],
    [
      rfTape: cols(2, 7),
      rfRecord: cols(8, 15),
      rfRecordIncrement: cols(16, 16),
      rfInstrument: cols(17, 17),
      rfSrcLine: cols(18, 27),
      rfSrcPoint: cols(28, 37),
      rfSrcIndex: cols(38, 38),
      rfFromChannel: cols(39, 43),
      rfToChannel: cols(44, 48),
      rfChannelIncrement: cols(49, 49),
      rfRcvLine: cols(50, 59),
      rfFromReceiver: cols(60, 69),
      rfToReceiver: cols(70, 79),
      rfRcvIndex: cols(80, 80),
    ],
  ]
  pointRequired = {pfLine, pfPoint, pfEasting, pfNorthing}
  relationRequired = {
    rfRecord, rfSrcLine, rfSrcPoint, rfFromChannel, rfToChannel, rfRcvLine,
    rfFromReceiver, rfToReceiver,
  }
  timeColumns = 6 # hhmmss

func specPointColumns*(rev: SpsRevision): SpsPointColumns =
  ## The columns the specification gives the fields of R and S records in
  ## revision `rev` (`spsAuto`: 2.1). Easting to time (47-80) are the same
  ## in both revisions.
  SpsPointColumns(ranges: specPoint[if rev == sps10: sps10 else: sps21])

func specRelationColumns*(rev: SpsRevision): SpsRelationColumns =
  ## The columns the specification gives the fields of X and O records in
  ## revision `rev` (`spsAuto`: 2.1).
  SpsRelationColumns(ranges: specRelation[if rev == sps10: sps10 else: sps21])

func `$`*(c: Columns): string =
  ## `47-55`, `24` for one column, `-` for a field not in the file.
  if c.first == 0:
    "-"
  elif c.first == c.last:
    $c.first
  else:
    $c.first & "-" & $c.last

func `$`*[F](c: ColumnMap[F]): string =
  ## The ranges by field name: `line 2-11, point 12-21, ...` (`-`: not in the file).
  for field, x in c.ranges:
    if result.len > 0:
      result.add ", "
    result.add $field & " " & $x

func `$`*(p: ColumnProblem): string =
  ## The problem in words: `easting (columns 47-56) overlaps northing (columns 56-65)`.
  let at = p.field & " (columns " & $p.columns & ")"
  case p.kind
  of cpOverlap:
    at & " overlaps " & p.other & " (columns " & $p.otherColumns & ")"
  of cpMissing:
    p.field & " is needed and not in the file"
  of cpInverted:
    at & ": the last column is before the first"
  of cpOutside:
    at & " reaches outside columns 1-" & $SpsRecordColumns &
      " (column 1 is the record letter unless `readAs` says the kind)"
  of cpWidth:
    at & " is not " & (if p.field == $pfTime: $timeColumns else: "1") & " columns wide"

func checkColumns[F: enum](
    c: array[F, Columns],
    required: set[F],
    width: openArray[(F, int)],
    readAs: SpsReadAs,
): seq[ColumnProblem] =
  # `check` of either kind of record: each field alone, then each pair that
  # shares a column (fields that are in the file and not inverted).
  result = @[]
  let firstColumn = if readAs == sraLetter: 2 else: 1
  var usable: set[F] = {}
  for f, x in c:
    if x.first == 0:
      if f in required:
        result.add ColumnProblem(kind: cpMissing, field: $f, columns: x)
    elif x.last < x.first:
      result.add ColumnProblem(kind: cpInverted, field: $f, columns: x)
    elif x.first < firstColumn or x.last > SpsRecordColumns:
      result.add ColumnProblem(kind: cpOutside, field: $f, columns: x)
    else:
      usable.incl f
      for (g, w) in width:
        if g == f and x.last - x.first + 1 != w:
          result.add ColumnProblem(kind: cpWidth, field: $f, columns: x)
  for f in usable:
    for g in usable:
      if f < g and c[f].first <= c[g].last and c[g].first <= c[f].last:
        result.add ColumnProblem(
          kind: cpOverlap, field: $f, columns: c[f], other: $g, otherColumns: c[g]
        )

func check*[F](c: ColumnMap[F], readAs = sraLetter): seq[ColumnProblem] =
  ## The problems that keep a reader from reading records with columns `c`
  ## (`SpsPointColumns` or `SpsRelationColumns`): fields that overlap, a
  ## field the reader needs not in the file, a range whose last column is
  ## before its first, a range past column 80 or in column 1 (the record
  ## letter, unless `readAs` says the kind of every line), a field not as
  ## wide as its format (time: six columns, hhmmss; instrument code: one).
  ## `@[]` when they can be read with. The fields a reader needs: the line,
  ## point, easting and northing of a point; the field record, source line
  ## and point, channels and receiver line and range of a relation.
  when F is SpsPointField:
    checkColumns(c.ranges, pointRequired, [(pfTime, timeColumns)], readAs)
  else:
    checkColumns(c.ranges, relationRequired, [(rfInstrument, 1)], readAs)

type
  PointCols = array[SpsPointField, Slice[int]]
    # The columns of each field as the record loop reads them; a field not
    # in the file is `absent`.
  RelCols = array[SpsRelationField, Slice[int]]

const absent = (high(int) div 2) .. (high(int) div 2 - 1)
  # A field not in the file: columns past the end of every line, so it reads
  # as a blank field (no test per record).

func slices[F: enum](c: array[F, Columns]): array[F, Slice[int]] =
  for f, x in c:
    result[f] =
      if x.first == 0:
        absent
      else:
        x.first .. x.last

const
  pointCols: array[sps10 .. sps21, PointCols] =
    [slices(specPoint[sps10]), slices(specPoint[sps21])]
  relCols: array[sps10 .. sps21, RelCols] =
    [slices(specRelation[sps10]), slices(specRelation[sps21])]

# ------------------------------------------------------------------ reading --

type Ctx = object
  ## Where a record is being parsed; problems go to the `log` passed along,
  ## the first few of each code and field (`cap`).
  name: string
  offset: int64 ## Of the record in the stream.
  index: int ## 0-based record (line) number.
  opts: SpsOptions
  cap: RepeatCap
  points: PointCols ## The columns of point fields this read uses.
  relations: RelCols ## The columns of relation fields this read uses.

func initCtx(name: string, opts: SpsOptions, rev: SpsRevision): Ctx =
  # A read of revision `rev` (1.0 or 2.1) with `opts`: the columns resolved
  # once, so the record loop reads them as it reads the specification's.
  Ctx(
    name: name,
    opts: opts,
    points:
      if opts.pointColumns.isSome:
        slices(opts.pointColumns.get.ranges)
      else:
        pointCols[rev],
    relations:
      if opts.relationColumns.isSome:
        slices(opts.relationColumns.get.ranges)
      else:
        relCols[rev],
  )

const noColumns = 0 .. 0 # a diagnostic of a whole record: no columns

template problem(
    x: var Ctx,
    log: var DiagLog,
    sev: Severity,
    code: DiagCode,
    where, msg: string,
    cols = noColumns,
) =
  # A diagnostic for field `where`, in columns `cols`, of the current record;
  # `msg` is built only when it is logged.
  if x.cap.admit(code, where):
    log.report(
      sev,
      code,
      msg,
      x.offset,
      Location(
        file: x.name, record: x.index, field: where, column: cols.a, lastColumn: cols.b
      ),
    )

# The field readers take the record as a view and a field as its columns,
# and name it by a record letter and a suffix (`'R'`, `".easting"`), so a
# good field costs no string: a padded copy of the columns and a label per
# field were most of the parse.

proc numberAt(
    x: var Ctx,
    log: var DiagLog,
    line: openArray[char],
    f, cols: Slice[int],
    kind: char,
    name: string,
    decimals: int,
    rev: SpsRevision,
): float64 =
  ## A real field, `f` being its `trimmed` columns; bad text is a warning and
  ## NaN. In Rev 2.1, `decimals` only applies in strict mode (else a value
  ## without `.` is an integer).
  let d = if rev == sps21 and not x.opts.strictImpliedDecimals: 0 else: decimals
  if not line.fortranFloat(f, d, result):
    result = NaN
    var dashes = true # "----": undefined
    for i in f.a .. f.b:
      if line[i] != '-':
        dashes = false
    if not dashes:
      x.problem(
        log,
        sevWarning,
        dcBadValue,
        kind & name,
        "not a number: '" & line.fieldText(f) & "'",
        cols,
      )

proc numberField(
    x: var Ctx,
    log: var DiagLog,
    line: openArray[char],
    cols: Slice[int],
    kind: char,
    name: string,
    decimals: int,
    rev: SpsRevision,
): float64 {.inline.} =
  x.numberAt(log, line, line.trimmed(cols.a, cols.b), cols, kind, name, decimals, rev)

proc intField(
    x: var Ctx,
    log: var DiagLog,
    line: openArray[char],
    cols: Slice[int],
    kind: char,
    name: string,
    default: int64,
): int64 =
  let f = line.trimmed(cols.a, cols.b)
  if not line.fortranInt(f, result):
    x.problem(
      log,
      sevWarning,
      dcBadValue,
      kind & name,
      "not an integer: '" & line.fieldText(f) & "'",
      cols,
    )
    result = MissingInt
  elif result == MissingInt:
    result = default

proc smallField(
    x: var Ctx,
    log: var DiagLog,
    line: openArray[char],
    cols: Slice[int],
    kind: char,
    name: string,
    default: int,
): int =
  let v = x.intField(log, line, cols, kind, name, default)
  if v == MissingInt:
    default
  else:
    int(v)

proc nameField(
    x: var Ctx,
    log: var DiagLog,
    line: openArray[char],
    cols: Slice[int],
    kind: char,
    name: string,
    rev: SpsRevision,
    text: var string,
    value: var float64,
) =
  ## A line or point: text in 1.0 (numeric value when it is a number), F10.2
  ## in 2.1.
  let f = line.trimmed(cols.a, cols.b)
  if rev == sps10:
    if not line.fortranFloat(f, 0, value):
      value = NaN
  else:
    value = x.numberAt(log, line, f, cols, kind, name, 2, rev)
  text =
    if x.opts.keepNames or value.isNaN:
      line.fieldText(f)
    else:
      ""

proc parsePoint(
    x: var Ctx,
    log: var DiagLog,
    line: openArray[char],
    rev: SpsRevision,
    kind: SpsPointKind,
    keepRaw = true,
): SpsPoint =
  template cols(): untyped =
    x.points

  let k = if kind == pkReceiver: 'R' else: 'S'
  result = initSpsPoint(kind)
  x.nameField(log, line, cols[pfLine], k, ".line", rev, result.lineName, result.line)
  x.nameField(
    log, line, cols[pfPoint], k, ".point", rev, result.pointName, result.point
  )
  # (a number read is a field given, also when its text is not kept: `keepNames`)
  if result.lineName.len == 0 and result.line.isNaN:
    x.problem(log, sevWarning, dcBadValue, k & ".line", "no line", cols[pfLine])
  if result.pointName.len == 0 and result.point.isNaN:
    x.problem(log, sevWarning, dcBadValue, k & ".point", "no point", cols[pfPoint])
  result.index = x.smallField(log, line, cols[pfIndex], k, ".index", 1)
  result.code = line.fieldText(line.trimmed(cols[pfCode].a, cols[pfCode].b))
  result.staticCorrection =
    x.numberField(log, line, cols[pfStatic], k, ".staticCorrection", 0, rev)
  result.pointDepth = x.numberField(log, line, cols[pfDepth], k, ".pointDepth", 1, rev)
  result.seismicDatum =
    x.numberField(log, line, cols[pfDatum], k, ".seismicDatum", 0, rev)
  result.upholeTime = x.numberField(log, line, cols[pfUphole], k, ".upholeTime", 0, rev)
  # 1.0 writes water depth as "99.9" or "999" (no implied decimal).
  result.waterDepth = x.numberField(
    log, line, cols[pfWater], k, ".waterDepth", (if rev == sps10: 0 else: 1), rev
  )
  result.easting = x.numberField(log, line, cols[pfEasting], k, ".easting", 1, rev)
  result.northing = x.numberField(log, line, cols[pfNorthing], k, ".northing", 1, rev)
  result.elevation =
    x.numberField(log, line, cols[pfElevation], k, ".elevation", 1, rev)
  result.dayOfYear = x.smallField(log, line, cols[pfDay], k, ".dayOfYear", -1)
  var t: array[timeColumns, char] # blank past the end of the line
  var blank = true
  for i in 0 ..< timeColumns:
    t[i] = line.colChar(cols[pfTime].a + i)
    if t[i] != ' ':
      blank = false
  if not blank:
    # 3I2: a blank stands for a leading zero (" 91530" is 09:15:30).
    var parts: array[3, int]
    var valid = true
    for i in 0 .. 2:
      let (a, b) = (t[2 * i], t[2 * i + 1])
      if b in Digits and a in Digits + {' '}:
        parts[i] = (if a == ' ': 0 else: ord(a) - ord('0')) * 10 + ord(b) - ord('0')
      elif a == ' ' and b == ' ':
        parts[i] = 0
      else:
        valid = false
    if valid:
      (result.hour, result.minute, result.second) = (parts[0], parts[1], parts[2])
      if result.hour > 23 or result.minute > 59 or result.second > 59:
        x.problem(
          log,
          sevWarning,
          dcBadValue,
          k & ".time",
          "time out of range: " & t.join,
          cols[pfTime],
        )
    else:
      x.problem(
        log,
        sevWarning,
        dcBadValue,
        k & ".time",
        "not hhmmss: '" & t.join & "'",
        cols[pfTime],
      )
  if result.index notin 1 .. 9:
    x.problem(
      log,
      sevWarning,
      dcBadValue,
      k & ".index",
      "point index " & $result.index & " is not 1-9",
      cols[pfIndex],
    )
  if result.easting.isNaN or result.northing.isNaN:
    x.problem(
      log,
      sevWarning,
      dcBadValue,
      k & ".easting",
      "no coordinates",
      if result.easting.isNaN:
        cols[pfEasting]
      else:
        cols[pfNorthing],
    )
  if keepRaw:
    result.raw = line.fieldText(0 .. line.high)

proc parseRelation(
    x: var Ctx,
    log: var DiagLog,
    line: openArray[char],
    rev: SpsRevision,
    keepRaw = true,
): SpsRelation =
  template cols(): untyped =
    x.relations

  const k = 'X' # O records are reported under the X names too
  result = initSpsRelation()
  result.recordType = if line[0] == 'O': 'O' else: 'X'
  result.fieldTape = line.fieldText(line.trimmed(cols[rfTape].a, cols[rfTape].b))
  result.fieldRecord =
    x.intField(log, line, cols[rfRecord], k, ".fieldRecord", MissingInt)
  result.recordIncrement =
    x.smallField(log, line, cols[rfRecordIncrement], k, ".recordIncrement", 1)
  let ic = line.colChar(cols[rfInstrument].a)
  result.instrumentCode = if ic == ' ': '1' else: ic
  x.nameField(
    log, line, cols[rfSrcLine], k, ".srcLine", rev, result.srcLineName, result.srcLine
  )
  x.nameField(
    log,
    line,
    cols[rfSrcPoint],
    k,
    ".srcPoint",
    rev,
    result.srcPointName,
    result.srcPoint,
  )
  result.srcIndex = x.smallField(log, line, cols[rfSrcIndex], k, ".srcIndex", 1)
  result.fromChannel =
    x.intField(log, line, cols[rfFromChannel], k, ".fromChannel", MissingInt)
  result.toChannel =
    x.intField(log, line, cols[rfToChannel], k, ".toChannel", MissingInt)
  result.channelIncrement =
    x.smallField(log, line, cols[rfChannelIncrement], k, ".channelIncrement", 1)
  x.nameField(
    log, line, cols[rfRcvLine], k, ".rcvLine", rev, result.rcvLineName, result.rcvLine
  )
  x.nameField(
    log,
    line,
    cols[rfFromReceiver],
    k,
    ".fromReceiver",
    rev,
    result.fromReceiverName,
    result.fromReceiver,
  )
  x.nameField(
    log,
    line,
    cols[rfToReceiver],
    k,
    ".toReceiver",
    rev,
    result.toReceiverName,
    result.toReceiver,
  )
  result.rcvIndex = x.smallField(log, line, cols[rfRcvIndex], k, ".rcvIndex", 1)
  if result.fieldRecord == MissingInt:
    x.problem(
      log,
      sevWarning,
      dcBadValue,
      "X.fieldRecord",
      "no field record number",
      cols[rfRecord],
    )
  if result.fromChannel == MissingInt or result.toChannel == MissingInt:
    x.problem(
      log,
      sevWarning,
      dcBadValue,
      "X.fromChannel",
      "no channel range",
      if result.fromChannel == MissingInt:
        cols[rfFromChannel]
      else:
        cols[rfToChannel],
    )
  elif result.channelIncrement < 1:
    x.problem(
      log,
      sevWarning,
      dcBadValue,
      "X.channelIncrement",
      "channel increment " & $result.channelIncrement & " is not 1-9",
      cols[rfChannelIncrement],
    )
  elif result.toChannel < result.fromChannel or
      (result.toChannel - result.fromChannel) mod result.channelIncrement != 0:
    x.problem(
      log,
      sevWarning,
      dcInconsistent,
      "X.toChannel",
      "channels " & $result.fromChannel & ".." & $result.toChannel &
        " are not a run with increment " & $result.channelIncrement,
      cols[rfToChannel],
    )
  if keepRaw:
    result.raw = line.fieldText(0 .. line.high)

proc parseHeader(line: string): SpsHeader =
  result.code = line.col(2, 4).strip
  if result.code == "26":
    result.data = line.col(5, max(80, line.len)).strip(leading = false)
  else:
    result.description = line.col(5, 32).strip(leading = false)
    result.data = line.col(33, max(80, line.len)).strip(leading = false)
  result.raw = line

func revisionFromH00(data: string): (bool, SpsRevision) =
  ## The revision an H00 record declares: `SPS001,<date>` (1.0) or `SPS 2.1;`
  ## (2.1), and the spellings in use (`SPS 1.0`, `SPS V1.0`, `SPS REV 2.1`,
  ## `SPS Revision 2.1`); blanks and case are ignored. 1.0 dates such as
  ## `12.10.90` contain "2.1", so the number is matched right after its
  ## `SPS` prefix.
  var d = ""
  for c in data:
    if c != ' ':
      d.add c.toUpperAscii
  if not d.startsWith("SPS"):
    return (false, sps21)
  var i = 3
  for word in ["REVISION", "VERSION", "REV", "VER", "V"]:
    if i == 3 and d.continuesWith(word, i):
      i += word.len
  if i > 3 and i < d.len and d[i] == '.':
    inc i
    # "REV. 1.0"
  let next =
    if i + 1 < d.len:
      d[i + 1]
    else:
      ';'
  if d.continuesWith("001", i):
    (true, sps10)
  elif d.continuesWith("2.1", i) and (i + 3 >= d.len or d[i + 3] notin Digits):
    (true, sps21)
  elif d.continuesWith("1", i) and next notin Digits:
    (true, sps10) # "1.0", "1,", "1;"
  else:
    (false, sps21)

func declaredRevision(line: string): (bool, SpsRevision) =
  ## The revision record `line` declares when it is an H00: `revisionFromH00`
  ## of its data, columns 33 on, as `parseHeader` reads them. The one rule of
  ## `readSps` and `looksLikeSps`.
  if line.len > 0 and line[0] == 'H' and line.col(2, 4).strip == "00":
    revisionFromH00(line.col(33, max(80, line.len)))
  else:
    (false, sps21)

func rightInt(line: string, first, last: int): bool =
  # An `Iw` field in columns `first..last`: digits ending in the last
  # column, with at most a sign and blanks before them.
  if line.colChar(last) notin Digits:
    return false
  var i = last
  while i >= first and line.colChar(i) in Digits:
    dec i
  if i >= first and line.colChar(i) in {'-', '+'}:
    dec i
  while i >= first:
    if line.colChar(i) != ' ':
      return false
    dec i
  true

func layoutScore(line: string, kind: char): int =
  ## 1 when a data record's columns fit the Rev 2.1 layout better, -1 for
  ## Rev 1.0, 0 when they fit both alike. Each layout has structural rules
  ## (where its fields end, which columns are blank, digits or letters), and
  ## the record votes for the layout whose rules it satisfies more of.
  ## Counting numeric fields instead read 1.0 files with numeric line names,
  ## five-digit points or relation records as 2.1.
  var s21, s10 = 0
  template rule(v: var int, cond: bool) =
    if cond:
      inc v

  const digitOrBlank = Digits + {' '}
  case kind
  of 'R', 'S':
    # 2.1: F10.2 line and point right-justified in 2-11 and 12-21, 22-23
    # blank, index 24, code 25-26, static I4 27-30.
    let line21 = parseFortranFloat(line.col(2, 11)).get(NaN)
    rule s21, line.colChar(11) != ' '
    rule s21, line.colChar(21) != ' '
    rule s21, line.col(22, 23).isBlank
    rule s21, line.colChar(24) in digitOrBlank
    rule s21, line.colChar(25) in Letters
    rule s21, line.colChar(27) notin Letters
    rule s21, line21.classify == fcNormal or line.col(2, 11).strip == "0"
    # 1.0: line name left-justified from 2, point right-justified in 18-25,
    # index 26, code 27-28.
    rule s10, line.colChar(2) != ' '
    rule s10, line.colChar(25) != ' ' or line.colChar(18) != ' '
    rule s10, line.colChar(26) in digitOrBlank
    rule s10, line.colChar(27) in Letters
    rule s10, line.colChar(28) != ' '
    rule s10, line.col(12, 17).isBlank or line.colChar(11) != ' '
      # a name has no inner gap
    rule s10, line.colChar(25) notin Letters or line.colChar(24) in Letters
  of 'X', 'O':
    # 2.1: record I8 in 8-15, increment 16, line F10.2 ending in 27,
    # channels I5 in 39-43 and 44-48, increment 49, receivers ending in 59, 69.
    rule s21, rightInt(line, 8, 15)
    rule s21, line.colChar(16) in digitOrBlank
    rule s21, line.colChar(27) != ' '
    rule s21, rightInt(line, 39, 43)
    rule s21, rightInt(line, 44, 48)
    rule s21, line.colChar(49) in digitOrBlank
    rule s21, line.colChar(59) != ' '
    rule s21, line.colChar(69) != ' '
    # 1.0: record I4 in 8-11, increment 12, line name from 14, channels I4
    # in 39-42 and 43-46, increment 47, receiver line name from 48.
    rule s10, rightInt(line, 8, 11)
    rule s10, line.colChar(12) in digitOrBlank
    rule s10, line.colChar(14) != ' '
    rule s10, rightInt(line, 39, 42)
    rule s10, rightInt(line, 43, 46)
    rule s10, line.colChar(47) in digitOrBlank
    rule s10, line.colChar(48) != ' '
    rule s10, line.colChar(71) != ' '
  else:
    discard
  cmp(s21, s10)

func isEof(line: openArray[char]): bool {.inline.} =
  line.len >= 3 and line[0] == 'E' and line[1] == 'O' and line[2] == 'F'

func inHeaderBlock(
    line: openArray[char], index: int, opts: SpsOptions
): bool {.inline.} =
  # Line `index` (0-based, not blank) is a line of the header block
  # (`SpsOptions.headerLines`) that is not an H record.
  index < opts.headerLines and line[0] != 'H'

func isEofAlone(line: openArray[char]): bool {.inline.} =
  # `EOF` and blanks: the end marker of a file read with `SpsOptions.readAs`.
  line.isEof and line.toOpenArray(3, line.high).allBlank

func recordId(line: openArray[char], index: int, opts: SpsOptions): char {.inline.} =
  # What line `index` (0-based, not blank, not `inHeaderBlock`) is, as the
  # letter of its record type: its column 1, or with `opts.readAs` the kind
  # every data line below the `headerLines` is (column 1 is not looked at).
  if opts.readAs == sraLetter or index < opts.headerLines or line.isEofAlone:
    line[0]
  else:
    case opts.readAs
    of sraReceivers: 'R'
    of sraSources: 'S'
    of sraRelation, sraLetter: 'X'

type RevisionVote = object
  # The revision of a file read without `SpsOptions.revision`: its H00, else
  # the vote of its first data records read with the specification's columns.
  found: SpsRevision ## The H00's; `spsAuto` while none was seen.
  score, seen: int ## The sum of the votes (`layoutScore`) and their count.

const RevisionVotes = 50 # data records that decide the revision without H00

func vote(v: var RevisionVote, line: string, index: int, opts: SpsOptions): bool =
  # Takes line `index` (0-based, not empty) of the file; true once the
  # revision is decided: by an H00, or by `RevisionVotes` records.
  let (found, rv) = declaredRevision(line)
  if found:
    v.found = rv
    true
  else:
    # Records read with the caller's columns say nothing of the
    # specification's layouts: they do not vote.
    let id =
      if inHeaderBlock(line, index, opts):
        'H'
      else:
        recordId(line, index, opts)
    if (id in {'R', 'S'} and opts.pointColumns.isNone) or
        (id in {'X', 'O'} and opts.relationColumns.isNone):
      v.score += layoutScore(line, id)
      inc v.seen
    v.seen >= RevisionVotes

func declared(v: RevisionVote): bool {.inline.} =
  v.found != spsAuto

func revision(v: RevisionVote): SpsRevision =
  # The H00's revision, else the vote's (a tie is 2.1).
  if v.declared:
    v.found
  elif v.score >= 0:
    sps21
  else:
    sps10

const binaryLine = "binary data (bytes no text holds); passed by, not read as a record"

template unknownType(letter: char): string =
  # (a template: as a call, it cost the record loop an instruction a line)
  "unknown record type '" & letter & "'; kept raw"

proc requireColumns(opts: SpsOptions) =
  # Raises `ValueError` for column ranges a reader cannot read with.
  var problems: seq[string] = @[]
  if opts.pointColumns.isSome:
    for p in check(opts.pointColumns.get, opts.readAs):
      problems.add "pointColumns: " & $p
  if opts.relationColumns.isSome:
    for p in check(opts.relationColumns.get, opts.readAs):
      problems.add "relationColumns: " & $p
  if problems.len > 0:
    raise newException(ValueError, "SpsOptions." & problems.join("; SpsOptions."))

proc readRecords(
    s: Stream,
    name: string,
    opts: SpsOptions,
    expected: int,
    progress: Progress,
    total: int64,
): SpsFile =
  # `readSps`; `expected` is about how many records the stream holds (0 if
  # unknown), to size the lists once; `total` its size in bytes (-1 if
  # unknown), for `progress`.
  requireColumns(opts)
  result = SpsFile(name: name)
  skipBom(s)
  result.layout =
    if opts.forceLayout:
      opts.layout
    else:
      openLayout(s)
  # The revision is needed before data records are parsed: decide it from
  # H00 or the first data records, then rewind. At most `RevisionScan`
  # records, and those starting in the first `RevisionScanBytes`, are looked
  # at: this pass reports no progress and cannot be cancelled, and a file
  # without either would be read through (without line ends, a record is a
  # 64 KiB piece: 5000 of them were 320 MB).
  const RevisionScan = 5000
  const RevisionScanBytes = 4'i64 shl 20
  let start = s.getPosition
  var rev = opts.revision
  if rev == spsAuto:
    var v = RevisionVote()
    var scanned = 0
    for r in textRecords(s, result.layout):
      if r.text.len > 0 and v.vote(r.text, r.index, opts):
        break
      inc scanned
      if scanned >= RevisionScan or r.offset - int64(start) >= RevisionScanBytes:
        break
    rev = v.revision
    result.revisionDeclared = v.declared
    if not v.declared:
      # A guess the caller should see: the two layouts share few columns,
      # so a wrong one reads every line, point and channel from other bytes.
      result.log.report(
        sevWarning,
        dcUnsupportedRevision,
        "no SPS revision in H00; read as " & $rev &
          " from the column layout (set SpsOptions.revision to choose)",
        loc = Location(file: name),
      )
    s.setPosition(start)
  result.revision = rev
  result.options = opts
  result.options.revision = rev
  var x = initCtx(name, opts, rev)
  let first = start # the stream offset `progress` counts from
  var tk = initProgressTicker(progress, total)
  var binary = 0 # binary lines passed by (`skipBinary`)
  var headerOthers = 0 # lines of the header block that are not H records
  let byLetter = opts.headerLines == 0 and opts.readAs == sraLetter # column 1 says
  var junk = 0'i64 # bytes in a row that hold no record (`maxJunkBytes`)
  var junkFrom = -1'i64 # where that run started
  var stopped = false # by the bound (`maxJunkBytes`)
  var cancelled = false # by `progress`
  template ticked(lineOffset: int64, lineNumber: int): bool =
    # Progress before the record at `lineOffset` is taken; false (and a fatal
    # diagnostic) when it cancels, so the records kept are those before it.
    if tk.tick(lineOffset - first):
      true
    else:
      result.log.report(
        sevFatal,
        dcCancelled,
        "cancelled by the progress callback; the " & "records before byte " &
          $(lineOffset - first) & " were read",
        lineOffset,
        Location(file: name, record: lineNumber),
      )
      cancelled = true
      false

  template take(
      line: untyped,
      lineOffset: int64,
      lineNumber: int,
      isCrlf, isTerminated, isCut: bool,
  ) =
    # One record: `line` is a view of its text.
    (x.offset, x.index) = (lineOffset, lineNumber)
    if lineNumber == 0:
      result.crlf = isCrlf
    result.finalNewline = isTerminated
    let isBinary = (opts.skipBinary or opts.maxJunkBytes > 0) and line.looksBinary
    var isJunk = isCut or isBinary
    if isCut and not (opts.skipBinary and isBinary):
      x.problem(
        result.log,
        sevWarning,
        dcBadValue,
        "",
        "line longer than " & $MaxLineBytes &
          " bytes; cut into records (is this a text file?)",
      )
    if opts.skipBinary and isBinary:
      inc binary
      x.problem(result.log, sevWarning, dcBadValue, "line", binaryLine)
      result.order.add SpsEntry(kind: seOther, at: result.others.len)
      result.others.add ""
    elif line.len == 0 or line.allBlank:
      result.order.add SpsEntry(kind: seOther, at: result.others.len)
      result.others.add line.fieldText(0 .. line.high)
    elif not byLetter and inHeaderBlock(line, lineNumber, opts):
      inc headerOthers
      result.order.add SpsEntry(kind: seOther, at: result.others.len)
      result.others.add line.fieldText(0 .. line.high)
    else:
      let id =
        if byLetter:
          line[0]
        else:
          recordId(line, lineNumber, opts)
      case id
      of 'H':
        result.order.add SpsEntry(kind: seHeader, at: result.headers.len)
        result.headers.add parseHeader(line.fieldText(0 .. line.high))
      of 'R', 'S':
        if result.points.len == 0 and expected > result.order.len:
          result.points = newSeqOfCap[SpsPoint](expected - result.order.len)
        result.order.add SpsEntry(kind: sePoint, at: result.points.len)
        result.points.add x.parsePoint(
          result.log, line, rev, if id == 'R': pkReceiver else: pkSource, opts.keepRaw
        )
      of 'X', 'O':
        if result.relations.len == 0 and expected > result.order.len:
          result.relations = newSeqOfCap[SpsRelation](expected - result.order.len)
        result.order.add SpsEntry(kind: seRelation, at: result.relations.len)
        result.relations.add x.parseRelation(result.log, line, rev, opts.keepRaw)
      of 'C':
        result.order.add SpsEntry(kind: seComment, at: result.comments.len)
        result.comments.add line.fieldText(1 .. line.high)
      else:
        if not line.isEof:
          isJunk = true
          x.problem(
            result.log, sevWarning, dcBadValue, "recordId", unknownType(line[0]), 1 .. 1
          )
        result.order.add SpsEntry(kind: seOther, at: result.others.len)
        result.others.add line.fieldText(0 .. line.high)
      if line.len > SpsRecordColumns and
          not line.toOpenArray(SpsRecordColumns, line.high).allBlank:
        x.problem(
          result.log,
          sevInfo,
          dcBadValue,
          "",
          "record longer than 80 columns (" & $line.len & ")",
          SpsRecordColumns + 1 .. line.len,
        )
      if not isJunk:
        junk = 0 # a record ends a run of junk
    if isJunk:
      if junk == 0:
        junkFrom = lineOffset
      junk += int64(line.len) + 1
      if opts.maxJunkBytes > 0 and junk > opts.maxJunkBytes:
        result.log.report(
          sevError,
          dcBadValue,
          "the file turns into other data from byte " & $junkFrom & " (" & $junk &
            " bytes in a row hold no SPS record); read no further " &
            "(SpsOptions.maxJunkBytes)",
          junkFrom,
          Location(file: name, record: lineNumber),
        )
        stopped = true

  try:
    # A file of one kind of record is the rule: room for its records at once
    # (a seq that grows by doubling held three times its final size meanwhile).
    if expected > 0:
      result.order = newSeqOfCap[SpsEntry](expected)
    if result.layout == tlLines:
      # Each line parsed where it lies in the chunk it was read in.
      var buf: string
      for span in lineSpans(s, buf, MaxLineBytes):
        if not ticked(span.offset, span.index):
          break
        take(
          buf.toOpenArray(span.lo, span.hi),
          span.offset,
          span.index,
          span.crlf,
          span.terminated,
          span.cut,
        )
        if stopped:
          break
    else:
      for r in textRecords(s, result.layout):
        if not ticked(r.offset, r.index):
          break
        take(
          r.text.toOpenArray(0, r.text.high),
          r.offset,
          r.index,
          r.crlf,
          r.terminated,
          r.cut,
        )
        if stopped:
          break
    # The final call also after the junk bound stopped the read; not after a cancel.
    if not cancelled and not tk.finish():
      result.log.report(
        sevFatal,
        dcCancelled,
        "cancelled by the progress callback at the end",
        loc = Location(file: name),
      )
  except IOError, OSError:
    result.log.report(
      sevFatal, dcIo, getCurrentExceptionMsg(), loc = Location(file: name)
    )
  x.cap.summarize(result.log, name)
  if headerOthers > 0:
    result.log.report(
      sevInfo,
      dcUnknownBlock,
      $headerOthers & " of the first " & $opts.headerLines &
        " lines (SpsOptions.headerLines) are not H records; kept raw",
      loc = Location(file: name),
    )
  if binary > 0:
    result.log.report(
      sevWarning,
      dcBadValue,
      (if binary == 1: "1 line holds" else: $binary & " lines hold") &
        " binary data (bytes no text holds); passed by",
      loc = Location(file: name),
    )

proc readSps*(
    s: Stream, name = "", opts = SpsOptions(), progress: Progress = nil
): SpsFile =
  ## Reads SPS records from `s`. Problems are in `result.log` (the first few
  ## of each code and field, then a count); only an I/O failure ends the
  ## read early (fatal), or a cancel, or `opts.maxJunkBytes`. `progress` is
  ## called about every MiB with the bytes read from `s` (its size is not
  ## known: -1) and once at the end; when it returns false the read stops,
  ## with the records read so far and a fatal `dcCancelled` in the log.
  ## Blank integers read as `MissingInt`, blank reals as NaN; `inf`, `nan` and
  ## overflowing exponents are not numbers. A UTF-8 byte order mark is skipped.
  ##
  ## `opts.pointColumns` and `relationColumns` read the fields where the
  ## caller says, `headerLines` and `readAs` say which lines are header
  ## lines and what kind the others are; the defaults read the file as the
  ## specification lays it out. Column ranges that fail `check` raise
  ## `ValueError` before anything is read. Without H00 the revision is
  ## voted by the records read with the specification's columns only (ones
  ## read with the caller's say nothing of its layouts); none: 2.1, with the
  ## warning.
  readRecords(s, name, opts, expected = 0, progress, total = -1)

proc looksLikeSps*(s: Stream, maxRecords = 200, opts = SpsOptions()): bool =
  ## Whether `s` holds SPS rather than SEG P1 records, judged from the data
  ## records of its first `maxRecords` records: SPS point records have a
  ## record letter (R, S) and grid coordinates in columns 47-65, relation
  ## records (X) channel numbers in 39-48; P1 data records start with a blank and
  ## have hemisphere letters in columns 35 and 45. A head with no data record
  ## of either (SPS header records often fill more than 4 KiB) is SPS when
  ## an H00 record names SPS (`SPS 2.1`, `SPS001`, ...: what `readSps` takes
  ## the revision from). Rewinds `s`.
  ##
  ## `opts` judges the records as `readSps` would read them: the easting and
  ## northing of `pointColumns`, the columns from `fromChannel` to
  ## `toChannel` of `relationColumns`, no data in the `headerLines`, and the
  ## kind `readAs` says (a line that has P1's hemisphere letters is still
  ## P1); so a file whose fields the caller has placed is not refused for
  ## not keeping to the specification's columns. Column ranges that fail
  ## `check` raise `ValueError`.
  requireColumns(opts)
  let pc = opts.pointColumns.get(specPointColumns(sps21))
  let rc = opts.relationColumns.get(specRelationColumns(sps21))
  let (east, north) = (pc[pfEasting], pc[pfNorthing])
  let channels = cols(
    min(rc[rfFromChannel].first, rc[rfToChannel].first),
    max(rc[rfFromChannel].last, rc[rfToChannel].last),
  )
  let start = s.getPosition
  skipBom(s)
  var sps, p1, n = 0
  var namesSps = false
  for r in textRecords(s, openLayout(s)):
    let t = r.text
    if t.len > 0:
      let isP1 =
        t[0] == ' ' and t.colChar(35) in {'N', 'S'} and t.colChar(45) in {'E', 'W'}
      let id =
        if inHeaderBlock(t, r.index, opts):
          'H'
        elif isP1 and opts.readAs != sraLetter:
          ' '
        else:
          recordId(t, r.index, opts)
      case id
      of 'H':
        if declaredRevision(t)[0]:
          namesSps = true
      of 'R', 'S':
        let (e, n) = (
          parseFortranFloat(t.col(east.first, east.last), 1),
          parseFortranFloat(t.col(north.first, north.last), 1),
        )
        if e.isSome and n.isSome and not (e.get.isNaN or n.get.isNaN):
          inc sps
      of 'X', 'O':
        let c = t.col(channels.first, channels.last).strip
        if c.len > 0 and c.allCharsInSet(Digits + {' '}):
          inc sps
      of ' ':
        if isP1:
          inc p1
      else:
        discard
    inc n # records, not lines: an over-long line's pieces count each
    if n > maxRecords:
      break
  s.setPosition(start)
  sps > p1 or (sps == 0 and p1 == 0 and namesSps)

proc readSps*(path: string, opts = SpsOptions(), progress: Progress = nil): SpsFile =
  ## Reads the SPS file at `path` (streamed, never loaded whole). A file
  ## that cannot be opened gives a fatal diagnostic and no records.
  ## `progress` is called about every MiB with the bytes read and the file's
  ## size, and once at the end; returning false stops the read, as for a
  ## stream (a viewer reads large files in the background this way). Column
  ## ranges in `opts` that fail `check` raise `ValueError`, before the file
  ## is opened.
  requireColumns(opts)
  let s = newFileStreamShared(path, fmRead)
  if s == nil:
    result = SpsFile(name: path)
    result.log.report(sevFatal, dcIo, "cannot open " & path, loc = Location(file: path))
  else:
    try:
      # Cards are 80 columns and a line end. Room for at most `ReserveRecords`
      # up front, the lists grow beyond: a file of many GiB that only starts
      # like SPS reserved one record per 82 bytes of it (160 GB for 64 GiB:
      # out of memory), before the junk bound could stop the read.
      const ReserveRecords = 1'i64 shl 20
      let size =
        try:
          fileSizeShared(path)
        except OSError:
          0'i64
      let expected = int(min(size div 82, ReserveRecords))
      result = readRecords(
        s, path, opts, expected, progress, total = if size > 0: size else: -1
      )
    finally:
      s.close()

proc parseSps*(text: string, name = "", opts = SpsOptions()): SpsFile =
  ## Reads SPS records from a string.
  readSps(newStringStream(text), name, opts)

# ------------------------------------------------------------------ preview --

type
  SpsLineKind* = enum
    ## What the reader takes a line for (`SpsPreviewLine.kind`).
    slHeaderLine = "header line"
      ## In the `headerLines` and not an H record: passed over.
    slHeader = "H" ## An H record.
    slPoint = "point" ## An R or S record.
    slRelation = "relation" ## An X or O record.
    slComment = "comment" ## A C record.
    slOther = "other"
      ## Blank, `EOF`, binary data (`skipBinary`) or an unknown record type: kept raw.

  SpsLineVerdict* = enum ## How the reader counted a preview line.
    lvNone = "none"
      ## A line the reader takes as a header or passes over: a header
      ## line, an H record it reads as one, a blank, a comment or EOF;
      ## not a line flagged as binary, which is `lvUnread`.
    lvData = "data" ## A data line with no field warning.
    lvWarned = "warned" ## A data line with a field warning.
    lvUnread = "unread" ## A record line that did not qualify as data.

  SpsPreviewField* = object
    ## A field of a point or relation line as the reader takes it.
    name*: string ## The name diagnostics give it (`easting`, `fieldRecord`).
    columns*: Columns ## Where it is read (`first` 0: not in the file).
    text*: string ## Its characters without the blanks around them ("" when blank).
    value*: float64
      ## What the reader made of it, as a number: NaN when it is blank or
      ## does not read (but a blank or bad index or increment is 1, as read),
      ## and for a field of text (point code, field tape, instrument code, a
      ## Rev 1.0 line or point name that is no number: `text` has it). A day
      ## of the year that is not given is NaN; a time is hh * 10000 + mm *
      ## 100 + ss.
    problem*: string
      ## What the reader says of it (the messages of its diagnostics, "; "
      ## between them); "" when it reads.

  SpsPreviewLine* = object ## A line of the file and what the reader takes from it.
    number*: int ## 1-based (the pieces of a line cut at `MaxLineBytes` share it).
    text*: string ## As read, without its line end (EBCDIC translated).
    kind*: SpsLineKind
    verdict*: SpsLineVerdict
      ## `lvNone` for a line the reader takes as a header or passes over (an H
      ## record it reads as one, a blank, a comment or EOF; a line flagged as binary
      ## is `lvUnread`); `lvData` for a data
      ## line without a field warning; `lvWarned` for a data line with a field
      ## warning; `lvUnread` for a record line without the needed values, an
      ## unknown record type or binary data flagged by the reader.
    recordType*: char
      ## The record type it is read as: `R`, `S`, `X`, `O` (the kind
      ## `SpsOptions.readAs` says, when it says one), `H` or `C`; a blank for
      ## a header line and other lines.
    fields*: seq[SpsPreviewField]
      ## A point's in `SpsPointField` order, a relation's in
      ## `SpsRelationField` order (`[]` picks one); empty for other lines.
    problem*: string ## Of the line as a whole: an unknown record type, binary data.

  SpsPreview* = object
    ## The first lines of a survey file as `readSps` would take them with the
    ## same options (`previewSps`).
    revision*: SpsRevision ## The revision they are read in (`sps10` or `sps21`).
    revisionDeclared*: bool ## An H00 among them says it.
    layout*: TextLayout
    headerLines*: int
      ## Detected: the lines above the first data line (H records, a
      ## title, blank lines, comments and lines taken as points or
      ## relations that are no data alike), whatever `SpsOptions.headerLines`
      ## says; 0 when the previewed lines hold no data line. Proposed, not
      ## applied: pass it as `headerLines` and preview again.
    headerOthers*: int
      ## Of those detected header lines, the ones that are neither H records
      ## nor blank: a reader given `headerLines` passes them over and says
      ## how many.
    dataLines*: int
      ## Data lines: points whose easting and northing hold a value (a
      ## number), whatever the line and point names hold, and relations
      ## whose field record, source line and point, first and last channel,
      ## receiver line and first and last receiver all hold a value (a
      ## number; in Rev 1.0 a line or point name may be any text). A
      ## warning on another field does not matter. The reader says what is
      ## wrong with a name.
    warnedLines*: int ## Of the data lines, the ones with a field warning (`not reads`).
    unreadLines*: int
      ## Record lines that are no data lines: a point whose easting or
      ## northing is blank or not a number, a relation with a needed field
      ## blank or not a number, lines of an unknown record type and binary
      ## data. H records, comments, blank lines and `EOF` are not.
    truncated*: bool ## The file has more lines than were previewed.
    lines*: seq[SpsPreviewLine]

proc fieldKindError(l: SpsPreviewLine, kind: string) {.noinline, noreturn.} =
  raise
    newException(ValueError, "line " & $l.number & " is " & $l.kind & ", not " & kind)

func `[]`*(l: SpsPreviewLine, f: SpsPointField): lent SpsPreviewField =
  ## Field `f` of a point line; `ValueError` for a line of another kind.
  if l.kind != slPoint:
    fieldKindError(l, "point")
  l.fields[ord(f)]

func `[]`*(l: SpsPreviewLine, f: SpsRelationField): lent SpsPreviewField =
  ## Field `f` of a relation line; `ValueError` for a line of another kind.
  if l.kind != slRelation:
    fieldKindError(l, "relation")
  l.fields[ord(f)]

func reads*(l: SpsPreviewLine): bool =
  ## A point or relation whose every field reads (no `problem`). A warning
  ## alone does not keep it out of `dataLines` or the detected header: a
  ## point whose easting or northing has no value does, and so does a
  ## relation field the reader needs that has none.
  result = l.kind in {slPoint, slRelation}
  for f in l.fields:
    if f.problem.len > 0:
      return false

func holdValues[F](l: SpsPreviewLine, needed, names: set[F], rev: SpsRevision): bool =
  # Every needed field holds a number, or a line or point name in Rev 1.0
  # any text.
  for f in needed:
    let field = l.fields[ord(f)]
    if field.value.isNaN and not (rev == sps10 and f in names and field.text.len > 0):
      return false
  true

func isData(l: SpsPreviewLine, rev: SpsRevision): bool =
  # A data line: a point whose easting and northing hold values, whatever
  # its line and point names hold (the reader says what is wrong with them),
  # or a relation whose fields that `check` demands columns for all hold
  # values. The reader takes any line by its letter or the forced kind; this
  # asks what the line holds.
  case l.kind
  of slPoint:
    l.holdValues({pfEasting, pfNorthing}, {}, rev)
  of slRelation:
    l.holdValues(
      relationRequired,
      {rfSrcLine, rfSrcPoint, rfRcvLine, rfFromReceiver, rfToReceiver},
      rev,
    )
  else:
    false

func number(v: int64): float64 {.inline.} =
  if v == MissingInt:
    NaN
  else:
    float64(v)

func values(p: SpsPoint): array[SpsPointField, float64] =
  [
    pfLine: p.line,
    pfPoint: p.point,
    pfIndex: float64(p.index),
    pfCode: NaN,
    pfStatic: p.staticCorrection,
    pfDepth: p.pointDepth,
    pfDatum: p.seismicDatum,
    pfUphole: p.upholeTime,
    pfWater: p.waterDepth,
    pfEasting: p.easting,
    pfNorthing: p.northing,
    pfElevation: p.elevation,
    pfDay: (if p.dayOfYear == -1: NaN else: float64(p.dayOfYear)),
    pfTime:
      (if p.hour < 0: NaN
      else: float64(p.hour * 10000 + p.minute * 100 + p.second)),
  ]

func values(r: SpsRelation): array[SpsRelationField, float64] =
  [
    rfTape: NaN,
    rfRecord: number(r.fieldRecord),
    rfRecordIncrement: float64(r.recordIncrement),
    rfInstrument: NaN,
    rfSrcLine: r.srcLine,
    rfSrcPoint: r.srcPoint,
    rfSrcIndex: float64(r.srcIndex),
    rfFromChannel: number(r.fromChannel),
    rfToChannel: number(r.toChannel),
    rfChannelIncrement: float64(r.channelIncrement),
    rfRcvLine: r.rcvLine,
    rfFromReceiver: r.fromReceiver,
    rfToReceiver: r.toReceiver,
    rfRcvIndex: float64(r.rcvIndex),
  ]

func addProblem(s: var string, msg: string) =
  if s.len > 0:
    s.add "; "
  s.add msg

proc previewFields[F](
    l: var SpsPreviewLine,
    cols: array[F, Slice[int]],
    values: array[F, float64],
    log: DiagLog,
) =
  # The fields of a data line: where the reader read them, their text, its
  # values and its diagnostics, each given to the field whose columns it
  # names (the reader names "no coordinates" after the easting, with the
  # columns of the one missing), else the one it names.
  l.fields = newSeqOfCap[SpsPreviewField](cols.len)
  for f, c in cols:
    var field = SpsPreviewField(name: $f, value: values[f])
    if c.a != absent.a:
      field.columns = Columns(first: c.a, last: c.b)
      field.text = l.text.fieldText(l.text.trimmed(c.a, c.b))
    l.fields.add field
  for d in log:
    var at = -1
    for i, field in l.fields:
      if field.columns.first > 0 and field.columns.first == d.loc.column and
          field.columns.last == d.loc.lastColumn:
        at = i
    if at < 0:
      for i, field in l.fields:
        if d.loc.field.endsWith("." & field.name):
          at = i
    if at >= 0:
      l.fields[at].problem.addProblem d.msg
    else:
      l.problem.addProblem d.msg

proc takeLine(x: var Ctx, l: var SpsPreviewLine, rev: SpsRevision) =
  # What `readRecords` makes of line `l`, field by field, with the same
  # tests in the same order and the same field readers.
  let index = l.number - 1
  (l.kind, l.recordType) = (slOther, ' ')
  if x.opts.skipBinary and l.text.looksBinary:
    l.problem = binaryLine
  elif l.text.len == 0 or l.text.allBlank:
    discard
  elif inHeaderBlock(l.text, index, x.opts):
    l.kind = slHeaderLine
  else:
    let id = recordId(l.text, index, x.opts)
    var log = DiagLog()
    (x.index, x.cap) = (index, RepeatCap()) # every problem of the line, none capped
    case id
    of 'H':
      (l.kind, l.recordType) = (slHeader, 'H')
    of 'R', 'S':
      let p = x.parsePoint(
        log, l.text, rev, if id == 'R': pkReceiver else: pkSource, keepRaw = false
      )
      (l.kind, l.recordType) = (slPoint, id)
      l.previewFields(x.points, p.values, log)
    of 'X', 'O':
      let r = x.parseRelation(log, l.text, rev, keepRaw = false)
      (l.kind, l.recordType) = (slRelation, r.recordType)
      l.previewFields(x.relations, r.values, log)
    of 'C':
      (l.kind, l.recordType) = (slComment, 'C')
    else:
      if not l.text.isEof:
        l.problem = unknownType(l.text[0])

proc previewSps*(s: Stream, opts = SpsOptions(), maxLines: Natural = 200): SpsPreview =
  ## The first `maxLines` lines of the survey file in `s`, each as `readSps`
  ## would take it with `opts`: its kind and, for a point or relation, each
  ## field's columns, text, value and problem, read by the reader's own
  ## field readers (what the preview says of a field is what the read
  ## gives). Reads `maxLines` lines and one more (`truncated`), never the
  ## rest; rewinds `s`. The revision is the one these lines give (H00, else
  ## the vote of their data records, as `readSps`), the layout `s`'s (or
  ## `opts.layout` with `forceLayout`).
  ##
  ## A data line is a point whose easting and northing hold values, whatever
  ## its names hold, or a relation whose needed fields all hold values
  ## (`dataLines` counts them). Each line's `verdict` records how it was
  ## counted. Nothing in the file raises: a data line with
  ## a field warning is counted (`warnedLines`), a record line that is no
  ## data line too (`unreadLines`), and their fields say why. A text that
  ## is no survey file gives lines of kind `slOther`. `headerLines` proposes
  ## the header: the lines above the first data line; 0 when the previewed
  ## lines hold none. Column ranges in `opts` that fail `check` raise
  ## `ValueError`, as the readers do; an I/O error of `s` raises.
  requireColumns(opts)
  result = SpsPreview()
  let start = s.getPosition
  skipBom(s)
  result.layout =
    if opts.forceLayout:
      opts.layout
    else:
      openLayout(s)
  for r in textRecords(s, result.layout):
    if result.lines.len == maxLines:
      result.truncated = true
      break
    result.lines.add SpsPreviewLine(number: r.index + 1, text: r.text)
  s.setPosition(start)
  var rev = opts.revision
  if rev == spsAuto:
    var v = RevisionVote()
    for l in result.lines:
      if l.text.len > 0 and v.vote(l.text, l.number - 1, opts):
        break
    (rev, result.revisionDeclared) = (v.revision, v.declared)
  result.revision = rev
  var x = initCtx("", opts, rev)
  for l in result.lines.mitems:
    x.takeLine(l, rev)
    if l.isData(rev):
      if not l.reads:
        l.verdict = lvWarned
        inc result.dataLines
        inc result.warnedLines
      else:
        l.verdict = lvData
        inc result.dataLines
    elif l.kind in {slPoint, slRelation} or l.problem.len > 0:
      l.verdict = lvUnread
      inc result.unreadLines
  # The header proposed: the lines above the first data line, with no
  # header block given (lines in the caller's block are read again so).
  var free = opts
  free.headerLines = 0
  var y = initCtx("", free, rev)
  for l in result.lines:
    var data = l.isData(rev)
    if l.number <= opts.headerLines:
      var again = SpsPreviewLine(number: l.number, text: l.text)
      y.takeLine(again, rev)
      data = again.isData(rev)
    if data:
      result.headerLines = l.number - 1
      break
  free.headerLines = result.headerLines
  for l in result.lines:
    if l.number > result.headerLines:
      break
    if not (opts.skipBinary and l.text.looksBinary) and not l.text.allBlank and
        inHeaderBlock(l.text, l.number - 1, free):
      inc result.headerOthers

proc previewSps*(
    text: string, opts = SpsOptions(), maxLines: Natural = 200
): SpsPreview =
  ## `previewSps` of the text of a survey file (or of its head: a window
  ## reads the first few hundred KiB and previews them again, in memory,
  ## each time the user changes a range).
  runnableExamples:
    var p = initSpsPoint(pkReceiver)
    (p.line, p.point, p.easting, p.northing) = (3000.0, 100.0, 400000.5, 6200000.5)
    p.index = 0
    let warned = encodeSps(p, sps21)
    # an x in column 48, in the easting:
    let bad = warned[0 .. 46] & "x" & warned[48 .. ^1]
    let pv = previewSps(
      "Receivers of line 3000\n" & warned & "\n" & bad & "\n",
      SpsOptions(revision: sps21),
    )
    doAssert pv.lines[0].kind == slPoint # the title, taken as an R: no line number
    doAssert pv.headerLines == 1 and pv.headerOthers == 1 # what the header is
    doAssert pv.lines[1][pfEasting].value == 400000.5 and not pv.lines[1].reads # index 0
    doAssert pv.lines[2][pfEasting].problem == "not a number: 'x00000.5'; no coordinates"
    doAssert pv.dataLines == 1 and pv.warnedLines == 1 and pv.unreadLines == 2
  previewSps(newStringStream(text), opts, maxLines)

# ------------------------------------------------------------------ writing --

type SpsWriteOptions* = object ## How `writeSps` and `spsText` write.
  revision*: SpsRevision = spsAuto ## Target revision; `spsAuto` keeps the file's.
  lineEnding*: string ## "" keeps the file's (CR LF if it had them, else LF).
  lenient*: bool ## Write records that fail to encode as read (raw).

func numText(v: float64): string =
  ## A short text for a numeric name: integers without a fraction.
  if v == round(v) and abs(v) < 1e15:
    $int64(v)
  else:
    $v

proc fixed(v: float64, width, decimals: int, field: string): string =
  fit(formatFixed(v, width, decimals), width, field)

proc whole(v: float64, width: int, field: string): string =
  if v.isNaN:
    repeat(' ', width)
  elif v != round(v):
    raiseFormat(field & ": " & $v & " is not an integer")
  elif abs(v) >= 1e15:
    raiseFormat(field & ": value does not fit in " & $width & " columns")
  else:
    fit(formatInt(int64(v), width), width, field)

proc digit(v: int, field: string): string =
  if v notin 0 .. 9:
    raiseFormat(field & ": " & $v & " is not one digit")
  $v

proc nameText(
    name: string, v: float64, width: int, rev: SpsRevision, left: bool, field: string
): string =
  ## A line or point field: F10.2 in 2.1; in 1.0 the name when it still
  ## matches the value (keeps "0225"), else the number.
  if rev == sps21:
    if v.isNaN:
      raiseFormat(field & ": not numeric ('" & name & "'); Rev 2.1 needs F10.2")
    result = fixed(v, width, 2, field)
  else:
    let keep =
      name.len in 1 .. width and (v.isNaN or parseFortranFloat(name) == some(v))
    let t =
      if keep:
        name
      elif v.isNaN:
        ""
      else:
        numText(v)
    if t.len == 0:
      raiseFormat(field & ": missing")
    result = fit(t, width, field)
    result =
      if left:
        alignLeft(result, width)
      else:
        align(result, width)

proc checkTarget(rev: SpsRevision) =
  if rev notin {sps10, sps21}:
    raise newException(ValueError, "encode for SPS 1.0 or 2.1, not " & $rev)

template put(text: var string, cols: array, f: enum, value: string) =
  # `value` at the first column of field `f`.
  text.putCol(cols[f].a, value)

proc encodeSps*(p: SpsPoint, rev: SpsRevision): string =
  ## The 80-column text of `p` in revision `rev`; raises `SegFormatError`
  ## when a value does not fit its field, `ValueError` for `spsAuto`.
  checkTarget(rev)
  let cols = pointCols[rev]
  let k = $p.kind
  result = repeat(' ', 80)
  result[0] = k[0]
  result.put(
    cols, pfLine, nameText(p.lineName, p.line, cols[pfLine].len, rev, true, k & ".line")
  )
  result.put(
    cols,
    pfPoint,
    nameText(p.pointName, p.point, cols[pfPoint].len, rev, false, k & ".point"),
  )
  result.put(cols, pfIndex, digit(p.index, k & ".index"))
  if p.code.len > 2:
    raiseFormat(k & ".code: more than 2 characters")
  result.put(cols, pfCode, alignLeft(p.code, 2))
  result.put(
    cols,
    pfStatic,
    whole(p.staticCorrection, cols[pfStatic].len, k & ".staticCorrection"),
  )
  result.put(
    cols, pfDepth, fixed(p.pointDepth, cols[pfDepth].len, 1, k & ".pointDepth")
  )
  result.put(
    cols, pfDatum, whole(p.seismicDatum, cols[pfDatum].len, k & ".seismicDatum")
  )
  result.put(cols, pfUphole, whole(p.upholeTime, cols[pfUphole].len, k & ".upholeTime"))
  let water =
    if rev == sps10 and p.waterDepth == round(p.waterDepth) and
        formatFixed(p.waterDepth, 4, 1).len == 0:
      whole(p.waterDepth, 4, k & ".waterDepth") # 1.0: "999"
    else:
      fixed(p.waterDepth, cols[pfWater].len, 1, k & ".waterDepth")
  result.put(cols, pfWater, water)
  result.put(cols, pfEasting, fixed(p.easting, cols[pfEasting].len, 1, k & ".easting"))
  result.put(
    cols, pfNorthing, fixed(p.northing, cols[pfNorthing].len, 1, k & ".northing")
  )
  result.put(
    cols, pfElevation, fixed(p.elevation, cols[pfElevation].len, 1, k & ".elevation")
  )
  result.put(
    cols,
    pfDay,
    whole(
      if p.dayOfYear < 0:
        NaN
      else:
        float64(p.dayOfYear),
      3,
      k & ".dayOfYear",
    ),
  )
  if p.hour >= 0:
    if p.hour > 99 or p.minute notin 0 .. 99 or p.second notin 0 .. 99:
      raiseFormat(k & ".time: not hhmmss")
    result.put(
      cols,
      pfTime,
      align($p.hour, 2, '0') & align($p.minute, 2, '0') & align($p.second, 2, '0'),
    )

proc encodeSps*(r: SpsRelation, rev: SpsRevision): string =
  ## The 80-column text of `r` in revision `rev`; raises `SegFormatError`
  ## when a value does not fit its field, `ValueError` for `spsAuto`.
  checkTarget(rev)
  let cols = relCols[rev]
  if r.recordType notin {'X', 'O'}:
    raiseFormat("X.recordType: '" & $r.recordType & "' is not X or O")
  template integer(v: int64, f: SpsRelationField): string =
    fit(formatInt(v, cols[f].len), cols[f].len, "X." & $f)

  template name(text: string, v: float64, f: SpsRelationField, left: bool): string =
    nameText(text, v, cols[f].len, rev, left, "X." & $f)

  result = repeat(' ', 80)
  result[0] = r.recordType
  result.put(
    cols,
    rfTape,
    alignLeft(
      fit(
        r.fieldTape & (if r.fieldTape.len == 0: " " else: ""),
        cols[rfTape].len,
        "X.fieldTape",
      ),
      cols[rfTape].len,
    ),
  )
  result.put(cols, rfRecord, integer(r.fieldRecord, rfRecord))
  result.put(cols, rfRecordIncrement, digit(r.recordIncrement, "X.recordIncrement"))
  result.put(cols, rfInstrument, $r.instrumentCode)
  result.put(cols, rfSrcLine, name(r.srcLineName, r.srcLine, rfSrcLine, true))
  result.put(cols, rfSrcPoint, name(r.srcPointName, r.srcPoint, rfSrcPoint, false))
  result.put(cols, rfSrcIndex, digit(r.srcIndex, "X.srcIndex"))
  result.put(cols, rfFromChannel, integer(r.fromChannel, rfFromChannel))
  result.put(cols, rfToChannel, integer(r.toChannel, rfToChannel))
  result.put(cols, rfChannelIncrement, digit(r.channelIncrement, "X.channelIncrement"))
  result.put(cols, rfRcvLine, name(r.rcvLineName, r.rcvLine, rfRcvLine, true))
  result.put(
    cols,
    rfFromReceiver,
    name(r.fromReceiverName, r.fromReceiver, rfFromReceiver, false),
  )
  result.put(
    cols, rfToReceiver, name(r.toReceiverName, r.toReceiver, rfToReceiver, false)
  )
  result.put(cols, rfRcvIndex, digit(r.rcvIndex, "X.rcvIndex"))

proc encodeSps*(h: SpsHeader): string =
  ## The text of an H record (data past column 80 is kept).
  if h.code.len == 0 or h.code.len > 3:
    raiseFormat("H.code: '" & h.code & "' is not 2-3 digits")
  result = "H" & alignLeft(h.code, 3)
  if h.code == "26":
    result.add h.data
  else:
    if h.description.len > 28:
      raiseFormat("H" & h.code & ".description: more than 28 columns")
    result.add alignLeft(h.description, 28) & h.data

func quietCtx(opts: SpsOptions, rev: SpsRevision): Ctx =
  # Re-parses a record as the file was read (`opts`: decimals, columns) to
  # compare it; its diagnostics are not made.
  result = initCtx("", opts, rev)
  result.cap.quiet = true

func leaveOutName(name: var string, value: float64, like: string) {.inline.} =
  # A record read without its names (`keepNames = false`) has "" for the
  # text of a numeric field: its raw text then gives the same field.
  if like.len == 0 and not value.isNaN:
    name = ""

proc pointRaw(p: SpsPoint, rev, fileRev: SpsRevision, opts: SpsOptions): string =
  # Raw text is reusable when it parses to the same values in the target revision.
  let kind =
    case opts.readAs
    of sraReceivers:
      pkReceiver
    of sraSources:
      pkSource
    else:
      (if p.raw.len > 0 and p.raw[0] == 'R': pkReceiver else: pkSource)
  if p.raw.len > 0 and rev == fileRev and
      (p.raw[0] in {'R', 'S'} or opts.readAs in {sraReceivers, sraSources}):
    var scratch: DiagLog
    var quiet = quietCtx(opts, rev)
    var read = quiet.parsePoint(scratch, p.raw, rev, kind)
    leaveOutName(read.lineName, read.line, p.lineName)
    leaveOutName(read.pointName, read.point, p.pointName)
    if sameValues(read, p):
      return p.raw

proc relationRaw(r: SpsRelation, rev, fileRev: SpsRevision, opts: SpsOptions): string =
  if r.raw.len > 0 and rev == fileRev and
      (r.raw[0] in {'X', 'O'} or opts.readAs == sraRelation):
    var scratch: DiagLog
    var quiet = quietCtx(opts, rev)
    var read = quiet.parseRelation(scratch, r.raw, rev)
    leaveOutName(read.srcLineName, read.srcLine, r.srcLineName)
    leaveOutName(read.srcPointName, read.srcPoint, r.srcPointName)
    leaveOutName(read.rcvLineName, read.rcvLine, r.rcvLineName)
    leaveOutName(read.fromReceiverName, read.fromReceiver, r.fromReceiverName)
    leaveOutName(read.toReceiverName, read.toReceiver, r.toReceiverName)
    if sameValues(read, r):
      return r.raw

proc headerLine(h: SpsHeader): string =
  if h.raw.len > 0 and h.raw[0] == 'H' and sameValues(parseHeader(h.raw), h):
    h.raw
  else:
    encodeSps(h)

proc writeSps*(f: SpsFile, s: Stream, opts = SpsWriteOptions()): DiagLog =
  ## Writes `f` to `s`: records in file order (`f.order`), then any records
  ## added to the lists since. Records are validated first: a value that does
  ## not fit its field is an error, and nothing is written unless
  ## `opts.lenient` (then the record is written as read, or skipped if it
  ## has no raw text). Unchanged records are written byte for byte. A
  ## point record read with `pointColumns` or relation record read with
  ## `relationColumns` can be written only from its raw text. If it cannot,
  ## the diagnostic says "<kind> record <n> cannot be written from its raw
  ## text (none, changed values, or another revision); a record read with its
  ## own columns is written only from its raw text". The whole write is
  ## withheld, even in lenient mode. Output is always text lines (fixed 80-byte
  ## or EBCDIC input comes back as lines). A file built by hand is written
  ## like one that was read;
  ## its records are Rev 2.1 unless `f.revision` says 1.0.
  let fileRev = if f.revision == spsAuto: sps21 else: f.revision
  let rev = if opts.revision == spsAuto: fileRev else: opts.revision
  let nl =
    if opts.lineEnding.len > 0:
      opts.lineEnding
    elif f.crlf:
      "\r\n"
    else:
      "\n"
  var lines: seq[string]
  var used: array[SpsEntryKind, int]
  # Advances for a refused record too, so a later diagnostic does not name
  # the line of the first refusal.
  var outLine = 0
  proc fail(log: var DiagLog, i: int, msg: string) =
    log.report(
      if opts.lenient: sevWarning else: sevError,
      dcValidation,
      msg,
      loc = Location(file: f.name, record: i),
    )

  proc emit(log: var DiagLog, e: SpsEntry) =
    let i = outLine
    inc outLine
    let size =
      case e.kind
      of seHeader: f.headers.len
      of sePoint: f.points.len
      of seRelation: f.relations.len
      of seComment: f.comments.len
      of seOther: f.others.len
    if e.at notin 0 ..< size:
      log.fail(
        i,
        "order entry " & $e.kind & " " & $e.at & " has no record (" & $size &
          " left); edit `order` together with the record lists",
      )
      return
    try:
      case e.kind
      of seHeader:
        var h = f.headers[e.at]
        if rev != fileRev and h.code == "00":
          h.data = if rev == sps21: "SPS 2.1;" else: "SPS001;"
          h.raw = ""
          log.report(
            sevInfo,
            dcValidation,
            "H00 set to '" & h.data & "' for revision " & $rev,
            loc = Location(file: f.name, record: i),
          )
        lines.add headerLine(h)
      of sePoint:
        let p = f.points[e.at]
        let raw = pointRaw(p, rev, fileRev, f.options)
        if raw.len > 0:
          lines.add raw
        elif f.options.pointColumns.isSome:
          log.report(
            sevError,
            dcValidation,
            "point record " & $(e.at + 1) &
              " cannot be written from its raw text (none, changed values, or another revision); " &
              "a record read with its own columns is written only from its raw text",
            loc = Location(file: f.name, record: i),
          )
        else:
          lines.add encodeSps(p, rev)
      of seRelation:
        let r = f.relations[e.at]
        let raw = relationRaw(r, rev, fileRev, f.options)
        if raw.len > 0:
          lines.add raw
        elif f.options.relationColumns.isSome:
          log.report(
            sevError,
            dcValidation,
            "relation record " & $(e.at + 1) &
              " cannot be written from its raw text (none, changed values, or another revision); " &
              "a record read with its own columns is written only from its raw text",
            loc = Location(file: f.name, record: i),
          )
        else:
          lines.add encodeSps(r, rev)
      of seComment:
        let t = "C" & f.comments[e.at]
        lines.add t
      of seOther:
        lines.add f.others[e.at]
    except SegFormatError as err:
      log.fail(i, err.msg)
      let raw =
        case e.kind
        of seHeader:
          f.headers[e.at].raw
        of sePoint:
          f.points[e.at].raw
        of seRelation:
          f.relations[e.at].raw
        else:
          ""
      if raw.len > 0:
        lines.add raw

  for e in f.order:
    result.emit(e)
    used[e.kind] = max(used[e.kind], e.at + 1)
  for i in used[seHeader] ..< f.headers.len:
    result.emit(SpsEntry(kind: seHeader, at: i))
  for i in used[sePoint] ..< f.points.len:
    result.emit(SpsEntry(kind: sePoint, at: i))
  for i in used[seRelation] ..< f.relations.len:
    result.emit(SpsEntry(kind: seRelation, at: i))
  for i in used[seComment] ..< f.comments.len:
    result.emit(SpsEntry(kind: seComment, at: i))
  if result.count(sevError) == 0:
    for i, l in lines:
      s.write l
      if i < lines.len - 1 or f.finalNewline:
        s.write nl

proc writeSps*(f: SpsFile, path: string, opts = SpsWriteOptions()): DiagLog =
  ## Writes `f` to `path` through a temporary file next to it, renamed on
  ## success. Validation errors leave the destination untouched. This includes
  ## a picked-columns record with no raw text to write.
  ## An I/O failure, including the final flush, logs a fatal `dcIo`.
  writeStreamOutput(
    path,
    proc(s: Stream): DiagLog =
      writeSps(f, s, opts),
  )

proc spsText*(f: SpsFile, opts = SpsWriteOptions()): SurveyText =
  ## `f` written to a string, with the writer's diagnostics.
  let s = newStringStream()
  result.log = writeSps(f, s, opts)
  result.text = s.data
