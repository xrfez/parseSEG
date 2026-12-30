# Format and operation support

Every seismic format below reads samples and named headers from disk, exposes available
geometry in trace keys, joins survey data, and converts to SEG-Y and SEG-2. Writing, editing, and tape and memory
access depend on the format and revision.

| Format | Rev ID | Write like | From arrays | Edit + undo | To SEG-D | Geometry back | Tape image | Memory read / write |
|---|---|---|---|---|---|---|---|---|
| SEG-Y Rev 0 | yes | yes | yes | yes | no | yes (D) | yes (F) | yes / yes |
| SEG-Y Rev 1 | yes | yes | yes | yes | no | yes (D) | yes (F) | yes / yes |
| SEG-Y Rev 2.0 | yes | yes | yes | yes | no | yes (D) | yes (F) | yes / yes |
| SEG-Y Rev 2.1 | yes | yes | yes | yes | no | yes (D) | yes (F) | yes / yes |
| SEG-D Rev 0 | yes | yes (A) | no | yes | yes | no | yes (F) | yes / yes |
| SEG-D Rev 1 | not yet (E) | yes (A) | no | yes | yes | yes (D) | yes (F) | yes / yes |
| SEG-D Rev 2.0 | yes | yes (A) | no | yes | yes | yes (D) | yes (F) | yes / yes |
| SEG-D Rev 2.1 | yes | yes (A) | no | yes | yes | yes (D) | yes (F) | yes / yes |
| SEG-D Rev 3.0 | yes | yes (A) | yes | yes | yes | yes (D) | yes (F) | yes / yes |
| SEG-D Rev 3.1 | yes | yes (A) | yes | yes | yes | yes (D) | yes (F) | yes / yes |
| Multiplexed SEG-D | yes | no (B) | no | no (B) | yes | no (B) | yes (B) | no / no |
| SEG-2 | yes | yes | yes (C) | no | yes | no (C) | no | yes / no |

Conversion targets are SEG-Y Rev 0, 1, 2.0 and 2.1, demultiplexed SEG-D Rev 2.0, 2.1, 3.0
and 3.1, and SEG-2. The trace index takes memory. [Large-file tests](../tests/tlargefile.nim)
use sparse SEG-Y Rev 1 and SEG-D Rev 2.0 files beyond 4 GiB.

SPS and SEG P1 can be read and written on disk or in memory, built from typed records, and
joined to seismic traces. They contain survey records and have no seismic editing or tape API.

| Survey | Convert revision |
|---|---|
| SPS 1993 | yes (G) |
| SPS 2.1 | yes (G) |
| SEG P1 | no (H) |

- **A. SEG-D templates.** Write whole records with traces in source order.
- **B. Multiplexed SEG-D.** Disk opens index a temporary demultiplexed copy. Tape-image streams
  can read multiplexed scans. Convert to demultiplexed SEG-D to write a copy or edit it.
- **C. SEG-2.** Supply file and trace descriptors to `openSeg2Writer`. To save joined geometry,
  write a separate file with `openSeismicWriter(path, like = f)` and pass joined keys to `writeTrace`.
- **D. Geometry write-back.** Uses existing slots. SEG-Y Rev 0 and 1 use scaled integers.
  SEG-D Rev 1 and 2 write receiver line, point and index in extension 1. Rev 3 uses existing
  position blocks.
- **E. Rev 1 ID.** The reader reports the standard Rev 1 revision word as 0.1. It reads the
  trace data and receiver stations.
- **F. Tape.** Record sources and sinks work with SIMH images. Open existing tape images for
  reading and create new images for writing. Drives use the Linux or Windows adapter.
- **G. SPS conversion.** Write the same survey using the other revision's column layout.
- **H. SEG P1.** The 1983 format joins sources by default or receivers on request. P1/90 and
  P1/11 are outside this support.

[tsupport.nim](../tests/tsupport.nim) exercises each cell on generated files on every push to
main or devel, on Linux and Windows.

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
