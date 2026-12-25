# Vendor maps: declarative NIF plugins for vendor-specific blocks

Goal: support manufacturer-specific header areas **without recompiling**. A vendor map is a
`.nif` file that describes where vendor data lives and how to decode it. Dropping a map into
a search directory is enough to make the library (and the CLI/viewer) decode those blocks.
Programmatic decoders (Nim procs) remain available for layouts that a declarative map can't
express, and both go through the same registry.

## Where vendor data appears (what a map can target)
| Target `kind` | Standard | Identified by |
|---|---|---|
| `extendedHeader` | SEG-D 2.x/3.x | EC × 32 B after the scan type headers. The whole area, or a block index within it |
| `externalHeader` | SEG-D | EX × 32 B. The whole area, or a block index |
| `generalHeader` | SEG-D 2.x | GH#N with N ≥ 3 (when byte 19 = N is not the standard source layout) |
| `block` | SEG-D 3.x | 32 B blocks by **type byte** (byte 32), user range 0xB0-0xFF, in GH or trace header |
| `traceExt` | SEG-D 2.x | trace header extension #k (k ≥ 2), by position |
| `trailer` | SEG-D | general trailer blocks, by description-block type/text |
| `binaryHeaderBytes` | SEG-Y | unassigned binary header ranges (e.g. 3261-3500 in Rev 1) |
| `traceHeaderBytes` | SEG-Y | unassigned trace header bytes (e.g. 181-240 in Rev 1) |
| `traceHeaderBlock` | SEG-Y 2.x | proprietary extra 240 B trace header blocks, by their 8-char name (bytes 233-240) |
| `stanza` | SEG-Y | extended text / trailer stanzas, by `((COMPANY:DATANAME...))` name |

## Matching (when a map applies)
A map applies to a file when every clause in its `match` holds. Possible clauses: `format`
(segd/segy), `rev` range, `manufacturer` code (SEG-D GH1 byte 17), `serial` range,
`textContains` (a SEG-Y textual header substring, e.g. "ACME"), `hasBlock` (below) and
`blockType`. If several maps match, the most specific one wins. Ties raise a diagnostic.

The specificity is the number of clauses that hold: one for `format`, `rev`, `manufacturer`
and `serial`, one for each `textContains` and one for each `hasBlock`. A map that also
requires a block by its bytes therefore beats one with the same other clauses without it.

**`(hasBlock <area> (match ...) ...)`** requires that some 32-byte block of a record-level
area (`extendedHeader`, `externalHeader` or `generalHeader`: the GH blocks after GH#2) holds
all the given byte runs (the `(match)` of a target, below). It tells two maps of one
manufacturer apart by what the file contains:
```
(match (format segd) (manufacturer 9)
  (hasBlock extendedHeader (match (at 1) (bytes 0x09 0 0 1 1))))
```
It reads only what `vendorContext(record)` holds (`extended`, `external`, `general` of
`VendorContext`); a SEG-Y file has none, so a map with `hasBlock` does not apply to it.
Without the block, the map does not apply and nothing is logged.

## Blocks found by their bytes
Some manufacturers fill the extended header with 32-byte modules that identify themselves
in their first bytes and come in no fixed order. A target then says what the block holds,
not where it is:
```
(target (kind extendedHeader) (name acmeSource)
  (match (at 1) (bytes 0x09 0 0 2))          ; bytes 1-4 of the block
  (field shot (at 6) (enc u32)))
```
- **Spelling.** `(match (at N) (bytes b...))`: one clause names the whole identifying run
  as the spec tables write it (`09 00 00 02`), and `(at)` is 1-based like every offset. A
  per-byte form (`(byteIs 1 9)`) would need one clause per byte and say less. Several
  `(match)` clauses in a target (at most 16) must all hold, which covers runs that are not
  adjacent. A run holds at most 64 bytes, each 0..255.
- **Meaning.** With `match` and no position, the target applies to **every** block of the
  area whose bytes equal the run, wherever it sits. Two such blocks are two decoded
  `VendorBlock`s, each with its block number in `blockNumber`. A file with no such block
  decodes nothing for the target and logs nothing. `(blockIndex k)` with `match` means: block
  `k`, only if it matches. A target with `match` is never tried on the whole area
  (`blockIndex` -1) of the extended or external header.
- **Block size.** Content is matched on the bytes handed to the decoder: 32-byte blocks for
  the SEG-D extended and external headers (a final part of fewer than 32 bytes is not a block),
  the 32-byte GH blocks, and each trace header extension (`traceExt`, with or without
  `(extension k)`). A run that reaches past the block's end does not match; `vendormap check`
  notes it. The other kinds (`block`, `trailer`, SEG-Y) get the area as it is offered.
- **One block per matched target.** The targets without `match` that hold for a block give one
  `VendorBlock` together, as before. Each target with `match` that holds gives a block of
  its own (`decodeAll`; `decode` returns the first), so a positional and a matched target
  never merge their fields. `vendormap check` warns when two targets of a map can decode one
  block and both give a field of the same name.
- **Writing a field.** `setVendorField` puts one named field (`name[i]` in a repeat) into a
  block's bytes, `clearVendorField` writes its `sentinel`. Both choose the map and target as
  `decode` does, invert `scale` and `offset`, change only the field's own bytes (or nibbles)
  and leave the bytes unchanged when they raise. A map that does not apply, or a field not
  decoded in that area (unknown, a false `(when)`, past the end of the area, a repeat element
  `decode` would not show), raises `VendorFieldAbsentError` (a `ValueError`). A bad value (it
  does not fit or equals the sentinel) and `ibm32`/`fixedpt` fields, which are not written
  yet, raise plain `ValueError`.
- **Fields by name.** `vendorFieldNames(reg, ctx)` lists the fields of the maps that apply
  (name, kind, unit, whether it has enum labels, record or trace level, whether it is a
  repeat's) in map, target, field order. A field is addressed by its bare name when no other
  listed field has it, else `<block>.<name>` with the target's `(name ...)`; a repeat's field is
  listed once and asked for as `name[i]`. `vendorColumn(f, reg, name)` reads one field for every
  trace of an open file: it finds the target in the trace's mapped header bytes (SEG-D Rev 2
  extension blocks by number, Rev 3 blocks by type, SEG-Y trace header bytes and proprietary
  headers by name), chooses the map per block as `decodeAll` does (most specific, first on a
  tie), tests the field's `(when)` conditions and reads only that field, so a numeric field costs
  no allocation per trace (about 30 ns a trace, 100k traces in 3 ms in a release build). Absent
  values (a failed `(when)`, the sentinel, a missing or short block, a record no map applies to,
  a block whose chosen map gives the field another kind or level, which also marks the column
  `mixed`) are NaN, or "" for text, and counted. A record-level field gives its record's value
  for each of its traces, read the same way from the record's areas in decode order. Each
  address reads its own target's field: two targets without `match` on one block give one
  decoded block, and a field name both have is read from the target the address names. A
  trace or record reads the first block its target is for, as decode's first block of that
  name.
  `vendorColumnInt` keeps an unscaled integer exact with a `present` flag per trace. Code
  decoders have no field plans and are not consulted; a map's `(layout)` entries are keys
  (`OpenOptions.vendors`), not vendor fields, and are not listed.
- **Rev 3 trailer.** A target `(kind trailer)` with `match` and no `blockIndex` is tried on
  the data of each Rev 3 trailer description block (matched from its first byte, not limited
  to 32 bytes); the whole trailer area of Rev 0-2 is never offered to it.
- Existing maps are unaffected: a target without `match` behaves as before.

## Conditions: `(when)` and `(group)`
A field is decoded only when its conditions hold. A field whose condition does not hold is
absent, like one holding its sentinel, and nothing is logged. Several `(when)` on a field
all have to hold.
```
(field orientation (at 26) (enc u8) (when (field layout) (is 2)))
(group (when (byte 30) (in 1 2))              ; one condition for several fields
  (field a (at 2) (enc u8))
  (field b (at 3) (enc u16)))
```
- **Source:** `(field name)` is the raw value of an integer or `bcd` field defined **earlier
  in the same target** (read again from the block, even where that field is absent by its
  sentinel; a name that is not defined earlier is a map error with its line). `(byte N)`,
  `(highNibble N)`, `(lowNibble N)` read a raw byte of the block (1-based); one past the end
  of the block makes the condition false.
- **Test:** `(is v)`, `(in v...)` (at most 256 values) or `(range lo hi)` (both included).
- **From another target of the same record:** `(record <area> (match ...) (byte N))`
  (also `highNibble`/`lowNibble`) reads that byte in the **first** block of the record's
  extended header, external header or general header blocks that holds the `(match)` runs.
  The module is looked up in `VendorContext`, so a trace extension layout can depend on a
  version byte of an extended-header module. With no such block the condition is false.
  `decodeVendorAreas` fills the context blocks only when a loaded map uses them
  (`VendorMap.usesRecordBlocks`).
- A condition on `(field x)` fails when `x` is itself absent because its own conditions (or its
  group's) failed, so two alternative layouts do not read each other's bytes. (A field absent
  by its sentinel still counts by its raw value.)
- At most 16 `(when)` clauses per field (its own plus its groups'), and 65,536 in a map;
  more is a map error.
- `(when)` is not supported inside `(repeat)`.

## Narrow fields
`(enc unibble)` and `(enc inibble)` read an unsigned or signed binary number of `(len N n)`
nibbles (1..16), starting at the high or the `(nibble low)` nibble of the byte at `(at)`:
```
(field flags  (at 12) (nibble high) (len 1n) (enc unibble))   ; high 4 bits
(field mode   (at 12) (nibble low)  (len 1n) (enc unibble))   ; low 4 bits
(field digit  (at 13) (nibble low)  (len 1n) (enc bcd))       ; one BCD digit
(field wide   (at 14) (len 3n) (enc unibble))                 ; 12 bits: nibbles 1-3 of bytes 14-15
(field wide2  (at 14) (nibble low) (len 3n) (enc unibble))    ; 12 bits: nibbles 2-4
```
Nibbles are read most significant first; the byte order does not apply. `sentinel`,
`scale`, `enum` and `bits` work as for other integers. A field that does not fit the block
is reported as for any field.

## Layouts: stations and numbers a SEG-Y file stores in its own way
A map may carry a `(layout)`: SEG-Y trace header entries that go over the file's layout when
the map applies, as a `((SEG:Layout))` stanza's would (a Rev 0 or Rev 1 file has no stanza).
The keys (`TraceKeys`) and `fieldValue` then read them; a map with a `(layout)` needs no
target.
```
(vendormap "x100-stations" (version 1)
  (match (format segy) (textContains "LINE AND POINT NUMBERS ARE X 100 IN TRACE HEADERS"))
  (layout
    (entry rec_line  (at 181) (type int4) (divisor 100))
    (entry rec_point (at 185) (type int4) (divisor 100))
    (entry sht_line  (at 189) (type int4) (divisor 100))
    (entry sht_point (at 193) (type int4) (divisor 100))
    (entry offset (at 37) (type coor4))))
```
The shipped `segy-x100-stations.nif` also reads the offset (bytes 37-40) as `coor4`: through
the coordinate scalar, as the coordinates are (seen on one file, where the stored offset is
100 times the distance under the scalar -100), its sign kept; a stored 0 stays unset and the
keys derive the offset from the coordinates. From 0.19.2 this is how such a file's offset is
read (before, it was the stored integer). There is no cache to clear: an index read through a
vendor layout is never cached.
- `(entry name (at N) (type T) [(divisor D)] [(extension NAME)] [(ifNonZero)])`: `name` is a
  layout name (`sht_line`, `sht_point`, `rec_line`, `rec_point`, `iline`, `cdp_x`, ...), `at`
  is 1-based in the 240-byte header, `type` one of the layout types (`int2`, `int4`,
  `uint4`, `ieee32`, ...: D-8 Table 13).
- `(divisor D)` (1..9999999): the stored number is D times the value; the reader divides it.
  One division of two exact numbers is correctly rounded, so a whole result is exact (51900
  with divisor 100 is 519) and a fraction keeps its digits (10050 is 100.5). The same
  `divisor="100"` attribute is accepted on a Layout stanza's `<entry>`.
- Entries replace what the file's layout has for their names, and drop the entries whose
  bytes they use for something else (bytes 189-196 are `iline` and `xline` in Rev 1).
- Order: the standard layout of the file's revision, then the file's own `((SEG:Layout))`
  stanza, then the map's layout, except that an entry whose **name** the stanza defines is
  left out: the file's own word wins over a map matched by a phrase.
- The most specific map with a layout that applies is used (`vendorLayout`); a file no
  map's `match` holds for is read as before. Give such a map a `match` that names what the
  file says (`textContains`): without one it applies to every file.
- It applies where the file is opened: `OpenOptions.vendors` (`openSeismic`) and
  `buildIndex(..., vendors)`. An index cache made without the map is not used for a file the
  map applies to (the keys it holds were read without it), and `saveIndex` refuses an index
  whose keys were read through a map's layout (`TraceIndex.vendorLayout`).
- An auxiliary trace (time break, sweep, ...: `tsAuxiliary`) keeps other data in the bytes of
  the receiver entries that carry a divisor, so it gets no receiver line or point from them
  (the source entries stay).
- A value stored times a divisor is read only: `applySurvey` and `writeGeometry` give such a
  name no slot (reported in the log) rather than write a whole number where a multiple belongs.

## Dead traces: the trace edit codes of a manufacturer
The trace edit code of a SEG-D trace header (byte 12) is 0 for a live trace, 1 or 2 for a
zeroed one, and 3 or more for what the recording system means by it. A map may say which of
those codes mean a dead trace, in the files its `match` holds for:
```
(vendormap "acme-dead" (version 1)
  (match (format segd) (rev 3.0) (manufacturer 99))
  (deadTraceEdit 3))
```
- `(deadTraceEdit N ...)`: one or more codes from 3 to 255. 0, 1, 2 and anything above 255
  are refused with their line, by the loader and by `parseSEG vendormap check`.
- The clause stands beside `(match)` and needs no target.
- Of the maps that apply, the most specific one with the clause counts (`deadTraceEdits`; the
  one loaded first when two are equally specific). Codes of two maps are not joined.
- It applies where the file is opened: `OpenOptions.vendors` (`openSeismic`,
  `openSeismicBytes`) and `buildIndex(..., vendors)`. The registry is asked once for each
  SEG-D record; its answer stays in the record (`SegdRecord.deadTraceEdits`), where
  `segdStatus` reads it, so the index's keys and keys read again agree (`tsDead`).
- An auxiliary channel stays `tsAuxiliary`, whatever its trace edit code.
- Conversions to SEG-Y and SEG-2 take the maps in their options (`ConvertOptions.vendors`,
  `Seg2ConvertOptions.vendors`; `convertFile` hands `ConvertOptions.vendors` to both targets when
  it has maps). The output carries its own standard's code for a dead trace
  and needs no map. A SEG-D to SEG-D conversion copies the code as it is.
- An index cache holds the codes its keys were read under. It is used by an open whose maps
  give every record the same codes, and by no other.
- `deadByVendorMap(f, trace)` tells a trace that is dead by a map from one that is dead by the
  standard's codes. `deadTraceEdits(registry, record)` gives the codes a registry has for a
  record: where they differ from the record's own, the file was read under other maps.

## File format sketch (NIF, `.nif27` header)
```
(.nif27)
(vendormap "acme-traceblocks" (version 1)
  (match (format segd) (rev 3.0 3.1) (manufacturer 99))
  (doc "ACME (a made-up maker) user trace-header blocks")
  (target (kind block) (type 0xC5) (where traceHeader) (name acmeStatus)
    (field battery  (at 1)  (enc f64) (unit "V"))
    (field flags    (at 9)  (enc u8)
      (bits (0 clipped) (1 dead) (2 reversed)))
    (field caseNo   (at 10) (len 4n) (enc bcd))          ; nibble-addressed, like the spec notes
    (field mode     (at 13) (enc u8)
      (enum (0 "normal") (1 "test") (2 "calibration")))
    (field warmth   (at 14) (enc i16) (scale 0.01) (unit "C"))
    (field reserved (at 16) (len 16) (enc raw)))
  (target (kind extendedHeader) (blockIndex 1) (name acmeRecordInfo)
    (field crewName  (at 1)  (len 15) (enc ascii) (trim right))
    (field nChannels (at 16) (enc u8))
    (repeat (count (ref nChannels)) (stride 8) (at 17)       ; repeating groups
      (field chanId (at 1) (enc u32)) (field gain (at 5) (enc f32)))))
```
- Encodings reuse the spec-note vocabulary (`docs/spec/CONVENTIONS.md`): `u8..u64`, `i8..i64`,
  `u24`/`i24`, `bcd`, `f32`, `f64`, `ibm32`, `ascii`, `ebcdic`, `bits`, `fixedpt (i24.u16 ...)`,
  `raw`.
- Optional per field: `byteOrder` (default: the file's), `scale`/`offset`, `unit`, `enum`,
  `bits`, `sentinel` (e.g. FFFFFF = "use extended field"), and `when` (a conditional on
  another field).
- Offsets are 1-based within the target, which matches how the spec tables number bytes.

## Runtime behaviour
- **Search path:** the built-in `vendormaps/` directory in the repo, then the
  `PARSESEG_VENDOR_PATH` directories (colon-separated), then paths passed to `loadVendorMaps()`.
- **Lossless:** raw bytes are always kept. Decoded vendor fields appear beside them as
  `VendorBlock(mapName, name, fields: seq[VendorField])` (each a `name` and a `VendorValue`),
  and writers re-emit the raw bytes.
- **Never fatal:** a malformed map, an out-of-range field or an unmatched block all become
  diagnostics (NIF log) and the raw block is kept.
- **Precedence:** a code decoder registered via `registerVendorDecoder` beats a declarative map
  for the same (manufacturer, target).

## Tooling (CLI subcommands)
| Command | Purpose |
|---|---|
| `parseSEG vendormap check <map.nif>` | validate syntax, overlaps/gaps, encodings, and target sizes |
| `parseSEG vendormap scaffold <data-file> [-o map.nif]` | find every unmapped vendor area in a file and emit a **skeleton map**: targets, sizes, byte ranges that are constant across traces vs varying, and ASCII-looking runs. This is the starting point for integrating a new vendor's layout |
| `parseSEG vendormap apply <data-file> [--map m.nif]` | decode and print the vendor fields (NIF output), for checking a map against real data |
| `parseSEG vendormap list` | the maps found on the search path and which ones match a given file |

## Implementation notes
- NIF I/O needs no package and nothing from the Nim toolchain. Maps are untrusted input,
  so `vendor/maps` reads them with a small tokenizer of its own for the NIF subset they use
  (iterative, bounded nesting, sizes and numbers, `ValueError` for anything else). The
  scaffold writes NIF with `common/niftext`. The toolchain's NIF library is not used: its
  reader can end the process on a damaged document.
- The map loader compiles each map once into a flat field table (offset, length, decoder
  kind). Decoding is then a tight loop with no allocation per field, so it's cheap enough
  for the viewer.
