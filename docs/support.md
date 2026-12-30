# Format and operation support

| Format | Open and read samples | Headers by name | Geometry in keys | Write like a file | Write from own arrays | Edit in place with undo | Convert to | Join survey files | Write geometry back | Disk | Tape and tape images | Memory | Larger than memory |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| SEG-Y Rev 0 | yes | yes | yes, but (A) | yes | yes | yes | yes, but (B) | yes | yes, but (A) | yes | yes, but (C) | yes | not tested |
| SEG-Y Rev 1 | yes | yes | yes, but (A) | yes | yes | yes | yes (B) | yes | yes, but (A) | yes | yes, but (C) | yes | yes (D) |
| SEG-Y Rev 2.0 | yes | yes | yes | yes | yes | not tested | yes, but (B) | not tested | not tested | yes | not tested | yes | not tested |
| SEG-Y Rev 2.1 | yes | yes | yes | yes | yes | yes | yes (B) | yes | yes, but (A) | yes | yes, but (C) | yes | not tested |
| SEG-D Rev 0 | yes | not tested | not tested | not tested | no | not tested | yes, but (B) | not tested | not tested | yes | yes, but (C) | not tested | not tested |
| SEG-D Rev 1 | not tested | not tested | not tested | not tested | no | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested |
| SEG-D Rev 2.0 | yes | yes | yes | yes, but (E) | no | yes | yes (B) | yes | yes, but (A) | yes | yes, but (C) | yes | yes (D) |
| SEG-D Rev 2.1 | yes | not tested | yes | yes, but (E) | no | not tested | yes, but (B) | not tested | not tested | yes | yes, but (C) | yes | not tested |
| SEG-D Rev 3.0 | yes | yes | yes | yes, but (E) | yes | yes | yes (B) | yes | yes, but (A) | yes | yes, but (C) | yes | not tested |
| SEG-D Rev 3.1 | yes | not tested | yes | not tested | yes | not tested | yes, but (B) | not tested | not tested | yes | not tested | yes | not tested |
| Multiplexed SEG-D | yes, but (F) | not tested | yes, but (F) | no | no | no | yes, but (B, F) | not tested | not tested | yes, but (F) | yes, but (C, F) | no | not tested |
| SEG-2 | yes | yes | yes | yes | yes, but (G) | no | yes (B) | yes | no | yes | no | yes, but (G) | not tested |
| SPS 1993 | no | no | no | yes, but (H) | yes, but (H) | no | yes (B) | yes | no | yes | no | yes, but (H) | not tested |
| SPS 2.1 | no | no | no | yes, but (H) | yes, but (H) | no | yes (B) | yes | no | yes | no | yes, but (H) | not tested |
| SEG P1 | no | no | no | yes, but (H) | yes, but (H) | no | no | yes, but (H) | no | yes | no | yes, but (H) | not tested |

**Not tested** means the operation has no cited evidence for that row. **No** includes
operations that do not apply, such as reading samples from survey text.

- **A. Geometry.** Keys expose the positions and station identifiers present in the headers.
  SEG-Y Rev 0 and 1 use scaled integer coordinates. Write-back uses existing header slots,
  including slots named by a SEG-Y Layout stanza. SEG-D Rev 2 can update only receiver line,
  point and index in trace header extension 1. Rev 3 can also update existing position blocks.
- **B. Conversion.** SEG-Y can change to any of its four revisions or to SEG-2. SEG-D can
  change to demultiplexed Rev 2.0, 2.1, 3.0 or 3.1, or to SEG-Y or SEG-2. SEG-2 can be
  rewritten as SEG-2 or converted to SEG-Y or SEG-D (the same four target revisions).
  A qualified cell has evidence for revision conversion only. SPS converts between 1993 and 2.1.
- **C. Tape.** Use the streaming readers and writers with a record source or sink.
  SIMH images can be read and new images created. An image opened as a tape device is
  read-only. Drives use the Linux or Windows adapter. Drive adapters are exercised with [Linux and Windows fakes](../tests/ttapefull.nim).
- **D. Large files.** Disk access with chunked reads keeps samples out of RAM until needed.
  The trace index still takes memory. The cited test reads sparse files beyond 4 GiB.
- **E. SEG-D templates.** Write whole records, with traces in their source order.
  Use a Rev 3.0 or 3.1 writer when building records directly from keys and samples.
- **F. Multiplexed SEG-D.** `openSeismic` indexes a temporary demultiplexed disk copy.
  Stream readers also demultiplex one shot record at a time. Use `demultiplexSegd` to
  create a disk file for editing or writing.
- **G. SEG-2.** Supply file and trace descriptors to `openSeg2Writer` when writing from arrays.
  Rewrite the descriptors to edit headers. The editor and `importHeaders` refuse in-place edits.
  Indexing needs random access through `openSeismic`, `openSeismicBytes` or
  `buildIndex` with a `MemFileSource`. To persist joined geometry, pass the joined
  keys to `writeTrace` on a disk writer opened with `openSeismicWriter(path, like = f)`.
- **H. Survey text.** Use `readSps`/`writeSps` or `readP1`/`writeP1` for disk or streams,
  `parseSps`/`spsText` or `parseP1`/`p1Text` for strings, and typed records for new data.
  Join SPS or SEG P1 (1983) to seismic traces with `applySurvey`. `addP1` takes sources
  by default or receivers when requested. P1/90 and P1/11 are outside this support.

## Tests behind the table

| Rows | Operations and evidence |
|---|---|
| All SEG-Y revisions | Disk and memory read/write and arrays in [tinmemory.nim](../tests/tinmemory.nim). Templates, keys and revision conversion in [twritelikerev.nim](../tests/twritelikerev.nim). Named header lookup in [theaderfields.nim](../tests/theaderfields.nim) and revision-specific fields in [tsegyrevconvert.nim](../tests/tsegyrevconvert.nim). |
| SEG-Y Rev 0 | Edits and undo in [tedit.nim](../tests/tedit.nim), joins and write-back in [tgeomwrite.nim](../tests/tgeomwrite.nim), and image round trips in [tsegyreader.nim](../tests/tsegyreader.nim). |
| SEG-Y Rev 1 | Edits and undo in [tedit.nim](../tests/tedit.nim), joins and geometry write-back in [tgeomwrite.nim](../tests/tgeomwrite.nim), SEG-2 conversion in [tseg2.nim](../tests/tseg2.nim), tape in [tfilecopy.nim](../tests/tfilecopy.nim), and large files in [tlargefile.nim](../tests/tlargefile.nim). |
| SEG-Y Rev 2.1 | Edits and undo in [tedit.nim](../tests/tedit.nim), joins and write-back via the Rev 2 Layout in [tgeomwrite.nim](../tests/tgeomwrite.nim), SEG-2 conversion in [tseg2.nim](../tests/tseg2.nim) and [tconvert.nim](../tests/tconvert.nim), and image round trips in [tsegyreader.nim](../tests/tsegyreader.nim). |
| SEG-D Rev 0 | Disk samples and conversion in [tsegdrevconvert.nim](../tests/tsegdrevconvert.nim), tape image read/write in [tsegdmux.nim](../tests/tsegdmux.nim). |
| SEG-D Rev 2.0 | Disk samples in [tsegdreader.nim](../tests/tsegdreader.nim), templates and memory in [tinmemory.nim](../tests/tinmemory.nim), named fields in [theaderfields.nim](../tests/theaderfields.nim), keys and joins in [teditkeys.nim](../tests/teditkeys.nim), undo in [tedit.nim](../tests/tedit.nim), geometry write-back in [tgeomwrite.nim](../tests/tgeomwrite.nim), conversion in [tsegdrevconvert.nim](../tests/tsegdrevconvert.nim), [tconvert.nim](../tests/tconvert.nim) and [tseg2.nim](../tests/tseg2.nim), tape in [tfilecopy.nim](../tests/tfilecopy.nim), and large files in [tlargefile.nim](../tests/tlargefile.nim). |
| SEG-D Rev 2.1 | Samples, disk and revision conversion in [tsegdrevconvert.nim](../tests/tsegdrevconvert.nim), templates, keys and memory in [twritelikesegd.nim](../tests/twritelikesegd.nim), and tape streams in [tfilecopy.nim](../tests/tfilecopy.nim) and [tsegdrevconvert.nim](../tests/tsegdrevconvert.nim). |
| SEG-D Rev 3.0 | Disk, arrays and memory in [tinmemory.nim](../tests/tinmemory.nim), templates in [twritelikesegd.nim](../tests/twritelikesegd.nim), named fields in [theaderfields.nim](../tests/theaderfields.nim), geometry keys, joins and write-back in [tgeomwrite.nim](../tests/tgeomwrite.nim) and [twritejoined.nim](../tests/twritejoined.nim), undo in [tedit.nim](../tests/tedit.nim), conversion in [tconvert.nim](../tests/tconvert.nim), [tsegdrevconvert.nim](../tests/tsegdrevconvert.nim) and [tseg2.nim](../tests/tseg2.nim), and tape images in [tsegdrev3io.nim](../tests/tsegdrev3io.nim). |
| SEG-D Rev 3.1 | Disk, samples, keys, arrays and memory in [tinmemory.nim](../tests/tinmemory.nim), revision conversion in [tsegdrevconvert.nim](../tests/tsegdrevconvert.nim). |
| Multiplexed SEG-D | Disk, tape images, samples, keys and demultiplexed conversion in [tsegdmux.nim](../tests/tsegdmux.nim). |
| SEG-2 | Disk, samples, names, keys, descriptors, writes and conversion in [tseg2.nim](../tests/tseg2.nim), template writes with joined keys in [twritejoined.nim](../tests/twritejoined.nim), joins in [teditkeys.nim](../tests/teditkeys.nim), and memory reads in [tinmemory.nim](../tests/tinmemory.nim). |
| SPS 1993, SPS 2.1 and SEG P1 | Reading, typed records, round trips, SPS revision conversion and joins in [tsurvey.nim](../tests/tsurvey.nim), disk readers in [tsurveyread.nim](../tests/tsurveyread.nim), and SPS column layouts in [tspscolumns.nim](../tests/tspscolumns.nim). |

## Sample formats

| Format | Sample codes |
|---|---|
| SEG-Y | 1 (IBM float32), 2/3/8 (signed 32/16/8-bit), 4 (fixed point with gain), 5 (IEEE float32). Rev 2 adds 6 (IEEE float64), 7/9 (signed 24/64-bit), 10/11/12/15/16 (unsigned 32/16/64/24/8-bit). Codec tests in [tsegysamples.nim](../tests/tsegysamples.nim). |
| SEG-D | 8015 (20-bit binary), 8022/8024 (quaternary exponent), 8036/8038 (signed 24/32-bit), 8042/8044 (hexadecimal exponent), 8048 (hexadecimal excess-64), 8058 (IEEE float32). Rev 3.0 adds 8080 (IEEE float64). Rev 3.1 adds little-endian 9036/9038/9058/9080. Codec tests in [tsegdsamples.nim](../tests/tsegdsamples.nim). |
| Multiplexed SEG-D | 0015/0022/0024/0036/0038/0042/0044/0048/0058, demultiplexed to their 80xx equivalents ([tsegdmux.nim](../tests/tsegdmux.nim)). |
| SEG-2 | 1/2 (signed 16/32-bit), 3 (20-bit float), 4/5 (IEEE float32/64), in either byte order ([tseg2.nim](../tests/tseg2.nim)). |
| SPS and SEG P1 | Survey records contain no seismic samples. |

Linux and Windows are build and test targets. macOS is outside the supported platforms.
Physical tape drives and field files for SEG-2, multiplexed SEG-D, SEG-D Rev 3.1, and
SEG P1 have yet to be tried. The corresponding tests use generated data or simulated devices.

## Which SEG-Y revision opens in other readers

On 2026-12-29, files written by parseSEG were checked with ObsPy 1.5.2 and segyio 1.9.16
(with geometry inference off). The check compared every sample in the traces each reader opened.

| What was written | ObsPy 1.5.2 | segyio 1.9.16 |
|---|---|---|
| Rev 0 or 1, equal trace lengths, IBM or IEEE float | Opened with correct samples | Opened with correct samples |
| Rev 0 or 1, variable trace lengths | Opened with correct samples | Refused because the trace lengths varied |
| Rev 2.0 or 2.1, including default output, with a second 240-byte header (Extension 1) per trace | Refused with an extended textual header error | Refused files whose trace count disagreed with the file size. When the sizes fit, returned wrong traces without an error, for example seven traces from a six-trace file |
| Hand-built Rev 2.1 with extended text and no Extension 1 | Refused with an extended textual header error | Opened with correct samples |
| Hand-built Rev 2.1 with neither extended text nor Extension 1 | Opened with correct samples | Opened with correct samples |

For a file you send to someone else, set `revision: SegyRevision(major: 1)` in
`SegyOutputOptions` or `ConvertOptions`. Use one trace length for segyio. With Rev 1,
you give up centimetre precision at UTM-sized coordinates, the fractional part of the
start timestamp's second, and traces longer than 65,535 samples. Use Rev 2 when you
need those fields or the optional station header from `SegyOutputOptions.stationHeader`.
