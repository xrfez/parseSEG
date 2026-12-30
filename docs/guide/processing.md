# Recipes for signal processing

A processing library wants every trace of a file as dense arrays, as fast as the disk allows,
on as many cores as it has, and then a way to write its results. This page shows how. Read
[getting-started.md](getting-started.md) first for the model.

Two facts shape everything here:

- **Nothing loads a whole file.** `openSeismic` maps the file and indexes it (24 bytes per
  trace, plus 184 with `keys`); samples are decoded only for the traces you ask for,
  straight from the mapped bytes into your tensor. Files larger than RAM work: the OS pages
  them in and out. (`readSegy`/`readSegd` do load everything; they are for small files and
  tests.)
- **Samples are the recorded values**, decoded to `float32` or `float64`: integer and SEG-D
  formats are not descaled to physical units. `convertFile` with `applyDescale` writes
  millivolts if you need them ([conversion.md](conversion.md)).

## Stream a whole file in chunks

The simplest loop reuses one buffer: decode a chunk, process it, go on. Each chunk costs no
allocation.

```nim
import parseSEG

var f = openSeismic("survey.sgy")
const Chunk = 64
var buf = newTraceTensor[float64](Chunk, f.maxSamples)   # float64: room for any format
var log: DiagLog
var energy = 0.0
var first = 0
while first < f.len:
  let last = min(first + Chunk, f.len) - 1
  let rows = last - first + 1
  discard f.readTracesInto(first .. last, buf, log)
  # Only rows 0 ..< rows hold this chunk: the last chunk may be short.
  energy += sum(buf[0 ..< rows, _] *. buf[0 ..< rows, _])
  first = last + 1
echo "total energy ", energy, ", ", log.len, " traces could not be decoded"
doAssert log.len == 0 and energy > 0
```

`readTracesInto` returns how many traces it left as zero rows because they could not be
decoded, and logs each one (trace index, byte offset, reason) in `log`. Without a `log`
argument it only counts them; `readTraces` without a log raises `SegFormatError` instead.
To skip the damaged rows while processing, pass a `var seq[int]` instead of the log: it is
cleared and gets the position of each trace left zero (0-based in `traces`, ascending, as
`PrefetchChunk.failedRows`), and a list reused across chunks does not allocate. Pick the
form that matches your policy for damaged data.

### Overlap decoding with computing

A `Prefetcher` decodes the next chunks on a worker thread while you process the current one.
`chunks` (or `next` in a loop) waits for each chunk; each chunk's tensor is yours to keep.

```nim
import parseSEG

var f = openSeismic("survey.sgy")
var p = newPrefetcher[float32](f, 0 ..< f.len, chunkTraces = 64, depth = 3)
var peak = 0'f32
var traces = 0
for c in p.chunks:
  peak = max(peak, max(abs(c.samples)))
  traces += c.count - c.failed
p.close()                     # stops and joins the worker
echo traces, " traces, peak amplitude ", peak
doAssert traces == f.len and peak > 0
```

Memory: a prefetcher holds `depth` chunks of `chunkTraces × cols` samples. A loop that is done with
each chunk before the next can give the buffers back (`nextInto`, `recycle(p, move c)`), so
it allocates nothing ([viewer.md](viewer.md#recycle-the-chunk-buffers)).

### Skip auxiliary traces, respect each trace's interval

SEG-D records mix seismic and auxiliary channel sets (time break, pilot, ...), possibly at
different sample intervals. Select the seismic traces with `isSeismic`, and take intervals
per trace or per channel set rather than per file.

```nim
import parseSEG

var f = openSeismic("shot.sgd")
var seismic: seq[int]
for i in 0 ..< f.len:
  if isSeismic(f.index, i): seismic.add i
let data = f.readTraces(seismic, float64)
for k, i in seismic:
  echo "trace ", i, ": ", f.sampleIntervalUs(i), " us, ", f.traceEntry(i).numSamples,
    " samples, rms ", sqrt(mean(data[k, _] *. data[k, _]))
doAssert seismic == @[3, 4] and data.shape == [2, 4001]
```

### Per-trace metadata in place: `TraceRows`

The stored keys (`keys = true`) are the one copy of per-trace metadata: offset, start time
(`t0Ms`), interval (`intervalUs`), status (live, dead or auxiliary), inline and crossline,
next to the geometry. A `TraceRows` view says which trace each row of a sample block is and
reads those keys in place, with no copy; it holds raw pointers only, so it can be handed to
worker threads. A prefetch chunk carries one (`c.rows`), and with `uniform = true` no chunk
mixes channel sets or sample intervals, so each has one `dt`.

```nim
import parseSEG

var f = openSeismic("shot.sgd", keys = true)
var p = newPrefetcher[float32](f, 0 ..< f.len, chunkTraces = 8, uniform = true)
var live = 0
for c in p.chunks:
  for row in 0 ..< c.count:
    let k = c.rows.traceKeys(row)          # in place: nothing is copied
    if k.status == tsLive:
      inc live
      echo "trace ", c.rows.traceOf(row), ": offset ", k.offset, " m, t0 ", k.t0Ms,
        " ms, dt ", k.intervalUs, " us, ", c.rows.numSamples(row), " samples"
p.close()
doAssert live == 2

# Without a prefetcher: runs of traces that share a channel set, interval and length.
for run in f.uniformRuns(0 ..< f.len):
  let x = f.readTraces(run)               # one dt, no padding
  doAssert x.shape[1] == int(f.traceEntry(run.a).numSamples)

# Synthetic data needs no file: a view over the caller's own arrays.
var keys = @[initTraceKeys(), initTraceKeys()]
keys[1].offset = 25
let rows = rowsOf(keys, [100, 100])
doAssert rows.len == 2 and rows.traceKeys(1).offset == 25
```

A `transform` hook (`ChunkTransform`, a `{.nimcall.}` proc with a `user` pointer) processes
each chunk on its worker thread right after decoding, while the samples are still in the CPU
cache. A transform must not raise, so it reads keys with `keysAt(row)`, the non-raising
form of `traceKeys` for code that has checked `hasKeys` once (a view without keys is then a
programming error, an `AssertionDefect` with bound checks on). A `Defect` raised in a
transform ends the process (it is raised on a worker thread, where nothing can catch it), so
the kernels a transform calls must be free of Defects for any input: check sizes and
`hasKeys` before the prefetcher is made. Files opened without keys can build them later with
`ensureKeys`; views and prefetchers made before that call stay without keys, so make them
again. `keysRevision` goes
up whenever keys change (a survey join, a header edit), so derived data can be tagged with it.
SEG-Y datum and statics fields come per trace from `traceStatics(f, traces)`.

## Read in parallel

Share the file by pointer, with a tensor and log per thread as in the
[thread rules](getting-started.md#thread-rules). Compile with `--threads:on` (Nim 2's default).

```nim
import std/typedthreads
import parseSEG

type Job = object
  file: ptr SeismicFile
  traces: Slice[int]
  sumAbs: float64
  failed: int

proc work(job: ptr Job) {.thread.} =
  # Each thread decodes its own share into its own buffer.
  var buf = newTraceTensor[float32](32, job.file[].maxSamples)
  var log: DiagLog
  var first = job.traces.a
  while first <= job.traces.b:
    let last = min(first + 31, job.traces.b)
    job.failed += job.file[].readTracesInto(first .. last, buf, log)
    job.sumAbs += sum(abs(buf[0 .. last - first, _].astype(float64)))
    first = last + 1

var f = openSeismic("survey.sgy")
const Workers = 4
var jobs: array[Workers, Job]
var threads: array[Workers, Thread[ptr Job]]
let share = (f.len + Workers - 1) div Workers
for k in 0 ..< Workers:
  jobs[k] = Job(file: addr f, traces: k * share .. min(f.len, (k + 1) * share) - 1)
  createThread(threads[k], work, addr jobs[k])
joinThreads(threads)

var total = 0.0
for j in jobs: total += j.sumAbs
let serial = sum(abs(f.readTraces(0 ..< f.len).astype(float64)))
echo "parallel ", total, " = serial ", serial
doAssert abs(total - serial) <= 1e-9 * serial
```

Splitting by trace ranges keeps each thread's reads sequential on disk, which is what the OS
read-ahead likes. Splitting by gather (`f.gathers`, with `keys = true`) works the same way.

Size each thread's buffer for the CPU cache. From about 4 threads, decoding IEEE, int16 or
SEG-D 8058 runs at memory bandwidth (about 49 GB/s on a dual-channel DDR4-3200 machine), so
more threads add nothing for those formats; IBM float and SEG-D 8015/8024 keep scaling to
16 threads and more. When you run one thread per SMT thread, two threads share each core's
L2 cache (512 KB on AMD Zen 2), so keep each thread's tensor at about 256 KB (64 traces of
1000 float32 samples). With 1 MB tensors, 32 threads fell to 32 GB/s; with 256 KB tensors
they held 47 GB/s.

## Write results

### Write like the input

`openSeismicWriter(path, like = f)` writes a file in `f`'s standard, revision and byte order,
with `f`'s file headers; `writeTrace(w, f, i, samples)` writes trace `i` of `f` with its
headers and your samples, encoded in the file's format. Only what the samples change is
changed. `close` writes the final counts and renames the output into place: until then the
output is a temporary file, and a writer dropped without `close` leaves nothing behind. The
same code works for SEG-Y, SEG-D and SEG-2. `segyRevision = some(SegyRevision(major: 1))`
(import `std/options`) writes that SEG-Y file as another revision: the source headers,
rewritten as `convertSegy` rewrites them, with the new samples. `none` (the default) or the
source's own revision changes nothing. A revision, format or byte order the target cannot
hold, or a fixed-length count or interval that does not fit, is a `ValueError` before any
file exists; what is dropped is listed by `revisionNotes`. A non-SEG-Y file does not take
`segyRevision`.

`segyRevision(w)` reports the output revision of a SEG-Y writer and returns
`none` for SEG-D and SEG-2. The value is available after `close`, `finishBytes`,
or a failure that discards the output.

A SEG-Y trace needs at least one sample. Empty `samples` raise `ValueError`
whether the trace comes from a template or from keys. The writer stays usable
and its `len` stays the same. A count of 0 in a SEG-Y trace header means
“not stated”, so readers, including parseSEG, take the binary header's count.

`binaryOverrides = [headerOverride("binary.jobId", 7)]` sets named fields of the SEG-Y
binary file header (after any revision change), written exactly; `SegyOutputOptions` has the
same field for a file made from keys. A field that sizes the file or names the revision
(`samplesPerTrace`, `formatCode`, `numTraces`, `segyMajor`, ...), the sample interval fields
the writer sets (`sampleInterval`, `extSampleInterval`), an unknown name, a value out
of range, a Rev 2 field in a Rev 0 or 1 output, or a 16-bit field whose set Rev 2 extended
twin would hide it is a `ValueError` before any file exists.
A non-SEG-Y `like` does not take `binaryOverrides`.

Failures raise, and a failed output never appears under its name: `close` returns the
writer's warnings and raises for everything else (a full disk shows at the latest there, as
`IOError`), and a `writeTrace` that raised `IOError` has already discarded the output and
closed the writer.

```nim
import std/os
import parseSEG

for input in ["survey.sgy", "shot.sgd", "line.sg2"]:
  var f = openSeismic(input)
  let output = "gain_" & input.extractFilename
  var w = openSeismicWriter(output, like = f)
  const Chunk = 64
  var buf = newTraceTensor[float64](Chunk, f.maxSamples)
  var first = 0
  while first < f.len:
    let last = min(first + Chunk, f.len) - 1
    discard f.readTracesInto(first .. last, buf)
    buf.apply_inline(2 * x)                     # the "processing": a gain of 2
    for i in first .. last: w.writeTrace(f, i, buf, i - first)  # row i - first
    first = last + 1
  for d in w.close(): echo d                    # warnings; a failure raises

  var g = openSeismic(output)
  let (a, b) = (f.readTraces(0 ..< f.len, float64), g.readTraces(0 ..< g.len, float64))
  echo output, ": ", g.len, " traces, largest error ", max(abs(b - 2.0 * a))
  doAssert g.len == f.len and max(abs(b - 2.0 * a)) <= 1e-6 * max(abs(b))
```

Options and rules:

- **Geometry held in memory.** The headers written are the input trace's as they lie in
  the file. Keys joined from survey files (`applySurvey`, `applyGeometry`) or changed in
  memory are not in them: pass the keys, `w.writeTrace(f, i, samples, f.index.keys[i])`
  (or `buf, row, keys`), and their geometry is written into the headers as `writeGeometry`
  writes it (SEG-Y through the layout, SEG-D THE#1 and Rev 3 position blocks, SEG-2
  location and station strings). A value with no field in the trace is reported once by
  `close`, with a count; `GeometryFields` (`fields = ...`) selects the values.
  For joined SEG-D, the closing diagnostics count traces passed to `writeTrace` with
  keys, including traces later refused or abandoned. A trace refused for its index,
  or on a closed file or writer, is not counted.
- **Sample format.** `openSeismicWriter(path, f, segyFormat = st5)` (or `segdFormat = tf8048`,
  `seg2Format = s2t4`, for the input's standard) writes another format; the format code is
  the only header change (SEG-D Rev 3 also updates General Header #3's sizes). A value the
  format cannot hold raises `SegFormatError` and writes nothing; nothing is clamped. That
  is a value beyond the range of an integer format or of the SEG-D exponent formats (8015
  ends at ±32767, 8022 at ±15360, 8024 at ±16380, 8042 at 3968, 8044 at 4095.5), and NaN or
  an infinity in every format but the IEEE floats (SEG-Y 5 and 6, SEG-D 8058 and 8080,
  SEG-2 4 and 5). SEG-D 8015 packs four samples into ten bytes, so a written count
  that is not a multiple of 4 is refused; the source count is not checked at open.
- **Sample count.** A SEG-Y or SEG-2 trace may get more or fewer samples than it had (the
  tensor form takes `count = n`: the first `n` of the row). The trace header follows, and
  the SEG-Y binary header gets the count of the traces written (the largest when they
  differ). A fixed-length SEG-Y file needs one count for all traces. A SEG-D record takes
  one count, the first trace written to it; a later trace with another count is
  `ValueError`, and nothing of that record is written, unless that trace is written
  with its own source count and the traces so far were too: those are accepted even
  when channel sets differ. The record length is the longest,
  over channel sets that have channels, of the trace length and the end time, so a
  negative start still covers the trace. Existing trace header extensions get the new
  count. A Rev 3 channel set with Timestamps keeps its original start and end times
  in both whole records and subsets, including nonzero times from older files.
  In either case a `timestamp.timeZeroOfData` override requires an existing Timestamp
  and a nonzero value in GPS microseconds. Otherwise `writeTrace` raises `ValueError`.
  Other sets get the new end time, even when negative. A count of 0 is refused (a
  short-form record length of 000 is indeterminate, not 0), and nothing of that record
  is written. A channel set with no channels is left unchanged. A trace written with its
  own count leaves those headers unchanged.
- **SEG-D source.** A record is written from one open of its file: the same path opened
  again is another source. If the first `writeTrace` uses a different open of the listed
  path, it raises `ValueError` and keeps the subset list. Write the listed traces from the
  original open, replace the list with `startSubset`, or clear it with `abandonRecord`.
  Closing with a pending list raises `ValueError`.
- **A subset's time.** `SubsetPatch.time` sets one time in General Header #1 and, in
  Rev 3, General Header #3. Each kept Timestamp becomes the new time plus its
  channel set's start. For a Rev 3 set starting at zero, `writeTrace` checks the
  input trace's headers before writing geometry from keys. If the trace has a
  Timestamp and states its shot time in its own source info, `writeTrace`
  raises `ValueError` naming the trace before any of the record is written.
  Use `abandonRecord` to drop a buffered record and remove its traces from `len`. The other
  kept traces with Timestamps must belong to one shot: each `writeTrace` compares the input
  Timestamp minus the channel set's start with that of the record's first such trace,
  and raises `ValueError` naming both traces and the difference in microseconds.
  A trace whose `writeTrace` overrides `timestamp.timeZeroOfData` is not compared: do
  this for every trace to give traces cut from several segments one record time.
  A Rev 3 record in relative time (`relativeTimeMode` 1) is refused a new time at the
  subset's first `writeTrace`, naming the record. To move a gather of several shots,
  write it from its keys with the new times.
- **Which traces.** SEG-Y and SEG-2 traces can be written in any order and any subset (a
  declared Rev 2 trace count becomes the number written). SEG-D records are written
  whole, each record's traces in input order: a record ends when a trace of another record
  arrives, or at `close`, and must then be complete. Records may be skipped or reordered.
  Multiplexed SEG-D is refused: convert it to a demultiplexed file first.
- **Textual header.** `fullText` on `openSeismicWriter(path, like, fullText = lines)`
  replaces the copied SEG-Y textual header: up to 40 lines of 80 characters, written as
  given and padded with spaces. `fixCards` (true by default) sets cards 39 and 40 to the
  standard strings for the file's revision; false writes the lines untouched. More than 40
  lines, a line over 80 characters, a character the file's encoding cannot hold, or a
  header the reader would misread raises `ValueError` before any file is created. A
  non-SEG-Y `like` is refused.
- **Errors.** Caller mistakes raise `ValueError` and write nothing: a trace out of range,
  another standard, a closed file, a broken SEG-D rule. Spec-invalid output raises
  `SegFormatError`, as with the per-standard writers. An output path that is a directory
  is refused when the writer opens (`IOError`).

```nim
import parseSEG

# Keep the first 1000 samples of each trace: the headers follow.
var f = openSeismic("survey.sgy")
var w = openSeismicWriter("survey_1000.sgy", like = f)
let x = f.readTraces(0 ..< f.len)
for i in 0 ..< f.len: w.writeTrace(f, i, x, i, count = 1000)
discard w.close()
var g = openSeismic("survey_1000.sgy")
doAssert g.maxSamples == 1000 and g.fileField("binary.samplesPerTrace").intVal == 1000
```

### Streaming SEG-Y (tape, or without an index)


The streaming SEG-Y reader and writer pass every header through unchanged. Decode a trace's
samples, process them, encode them back in the file's format, and write the trace. The
output is a valid SEG-Y file with the input's headers (the writer validates before it
writes and refuses spec-invalid output unless `lenient`). Both `SegyWriter` and `SegdWriter`
are move-only. Pass them by `var` to write through them from another procedure.

```nim
import std/options
import parseSEG

var src = openDiskSource("survey.sgy")
var r = openSegy(src)
let fmt = r.file.format.get                  # format 1 (IBM float) in this file
var sink = openDiskSink("survey_gain.sgy")
var w = openSegyWriter(sink, r.file, initSegyWriteOptions(r.file))
var t: SegyTrace
var x: seq[float32]
while r.readTrace(t):
  x.setLen t.numSamples
  decodeSamples(fmt, t.samples, x, r.file.byteOrder)
  for v in x.mitems: v *= 2                  # the "processing": a gain of 2
  encodeSamples(fmt, x, t.samples, r.file.byteOrder)
  w.writeTrace(t)
w.close()
sink.close()
src.close()
for d in r.log: echo d
for d in w.log: echo d

var a = openSeismic("survey.sgy")
var b = openSeismic("survey_gain.sgy")
let (before, after) = (a.readTraces(100..100), b.readTraces(100..100))
echo "largest change from an exact gain of 2: ", max(abs(after - 2'f32 * before))
doAssert b.len == a.len and max(abs(after - 2'f32 * before)) <= 1e-6 * max(abs(after))
```

To write another sample format, give the writer a copy of the file headers with the new
format code, and encode each trace in that format:

```nim
import std/options
import parseSEG

var src = openDiskSource("survey.sgy")
var r = openSegy(src)
let inFormat = r.file.format.get
var outFile = r.file                       # the headers, with IEEE float samples
outFile.binary.formatCode = 5
outFile.format = some(sfFloat32)
var sink = openDiskSink("survey_f32.sgy")
var w = openSegyWriter(sink, outFile, initSegyWriteOptions(outFile))
var t: SegyTrace
var x: seq[float32]
while r.readTrace(t):
  x.setLen t.numSamples
  decodeSamples(inFormat, t.samples, x, r.file.byteOrder)
  t.samples.setLen t.numSamples * sampleSize(sfFloat32)
  encodeSamples(sfFloat32, x, t.samples, outFile.byteOrder)
  w.writeTrace(t)
w.close()
sink.close()
src.close()

var a = openSeismic("survey.sgy")
var b = openSeismic("survey_f32.sgy")
doAssert b.summary.formatCode == 5 and b.readTraces(0 ..< b.len) == a.readTraces(0 ..< a.len)
```

`encodeSamples` raises `SegFormatError` for a value the format cannot hold: out of range
or NaN in an integer format, NaN or an infinity in IBM float (format 1). It raises
`ValueError` when the destination is too short. A disk sink's `close` raises `IOError`
when the last bytes did not reach the file.

### Derived traces from a template trace

`writeTrace` takes header `overrides`: a stacked or otherwise derived trace is written with
a source trace's headers and its own CDP, fold, offset or coordinates (field names as the
editor uses them, values as stored).

```nim
import parseSEG

var f = openSeismic("survey.sgy")
let stack = f.readTraces(0 ..< 1)          # stands in for a computed stack trace
var w = openSeismicWriter("stack.sgy", like = f)
w.writeTrace(f, 0, stack, 0, overrides = [headerOverride("trace.ensembleNumber", 9001),
  headerOverride("trace.numHorzStacked", 48), headerOverride("trace.offset", 0)])
discard w.close()
var g = openSeismic("stack.sgy", keys = true)
doAssert g.len == 1 and g.traceKeys(0).ensemble == 9001
```

### Traces from keys, without a template

A stack of SEG-D or SEG-2 data has no SEG-Y trace to serve as a template. A writer opened
with `SegyOutputOptions` (revision, byte order, sample format, textual header lines, the
binary header's trace sorting and measurement system) takes traces built from `TraceKeys`:
`writeTrace(w, keys, samples, overrides)` fills the standard layout's fields from the keys
(record, channel, CDP, offset, source point, coordinates, elevations, midpoint, start time
with a time scalar, interval, recording time, inline and crossline), which `openSeismic`
reads back as the same keys (for `toFirstSample` keys `time` reads back as the shot time: the
first sample minus the known delay); overrides then set the rest (the fold, say). The first trace
sets the binary header's interval; its count is that of the traces written (the largest
when they differ).

Set `SegyOutputOptions.stationHeader` in Rev 2.0 or 2.1 to keep source and receiver
line, point and index in a `PSEGD001` extension that `traceKeys` reads through the
writer's Layout stanza. The option is off by default. While it is on, a Layout
stanza of your own is refused.

An interval within 1e-9 of a whole number of microseconds is written as that number (1001 µs
kept as 1.001 ms and multiplied back is 1000.9999999999999). Rev 0 and Rev 1 hold whole
intervals up to 65535 µs only, and Rev 0 has fewer fields: the start time is a whole
millisecond within ±32767 (a later one is refused, as a fractional interval is), a
fractional source point is rounded, and the midpoint, inline and crossline are not written
(the midpoint reads back as halfway between source and receiver).

```nim
import parseSEG

var f = openSeismic("shot.sgd", keys = true)
let x = f.readTraces(3 .. 3)            # stands in for a computed stack trace
var k = f.traceKeys(3)                  # its geometry, as the template
k.ensemble = 1201
k.offset = 0
var w = openSeismicWriter("shot_stack.sgy", SegyOutputOptions(text: @["BRUTE STACK"],
  traceSorting: 4))
var row = newSeq[float32](int(f.traceEntry(3).numSamples))
for j in 0 ..< row.len: row[j] = x[0, j]
w.writeTrace(k, row, overrides = [headerOverride("trace.numHorzStacked", 12)])
discard w.close()
var g = openSeismic("shot_stack.sgy", keys = true)
doAssert g.kind == skSegy and g.traceKeys(0).ensemble == 1201
doAssert g.traceKeys(0).cmpX == k.cmpX and g.traceKeys(0).intervalUs == k.intervalUs
```

`text` is up to 38 lines for cards 1-38 (cut to the card; a character outside ASCII 32-126
becomes a space); cards 39 and 40 are the revision and `END TEXTUAL HEADER`. `fullText`,
when set, is the whole header instead: up to 40 lines of up to 80 characters, written as
given and padded with spaces, and it wins over `text`. `fixCards` (true by default) still
sets cards 39 and 40 to those standard strings; false writes `fullText` untouched. More
than 40 lines, a line over 80 characters, a character the encoding cannot hold, or a
header the reader would misread raises `ValueError` before any file is created.
`checkTextHeader` reports those faults, and for Rev 1 and later a card 39 or 40 not
containing the standard's text, without raising. `thfReadBack` is that misread: the
reader would take the header for a tape label, or detect a different encoding.

The same keys write a SEG-D Rev 3 file. `openSeismicWriter(path, SegdOutputOptions)` takes the
sample interval, sample count and sample format (IEEE float32, `sd8058`, by default; also the
other demultiplexed codes, 90xx on Rev 3.1) from the options. Traces are grouped into records
by `keys.record`, one channel set per channel type, in the order written. `TraceKeys` has no
channel-type field, so pass one (`sctSeismic` when omitted; `sctTimeBreak`, `sctUpHole`,
`sctSourceRefPilot`, `sctSourceRefSweep` and the other Rev 3 codes the reader knows). A record
is held until a trace with a higher record number passes validation or until `close`, then
written whole. The next number must be at least the buffered record's number. When none is
buffered, it must be above the last number written, if any. The first can be any whole number
from 0 to 16777215, inclusive.
`abandonRecord` drops the buffered record's traces, number and pending elevation warning count,
on disk or in memory. The dropped traces are removed from `len` and the dropped number can
be reused.
If `writeTrace` refuses a trace, the writer keeps the buffered record and accepts
subsequent traces as if the refused trace had never arrived. The record's clock comes from
its first trace's `keys.time` when set, otherwise `SegdOutputOptions.time`. A record with
neither is refused. The writer uses exact clocks from
the keys when available and rounds caller clocks to UTC microseconds. Time zero is the first
trace's sample 0 minus its delay, with a NaN `t0Ms` treated as 0. This also applies when that
trace's `time` is at sample 0 (`toFirstSample`). Both general headers use that zero. An
undated trace, or a trace with only a float clock equal to the first trace's, starts at record
time zero plus its channel set's delay.
If every trace starts at record time zero plus its channel set's delay to the
microsecond, the set start alone gives the delay. The writer omits Timestamp blocks (0x42)
and `time` reads back as record time zero (`toRecordTimeZero`). Otherwise, or if you override
`timestamp.timeZeroOfData` (GPS microseconds; zero means not set and is refused), every trace
in the record carries a Timestamp and `time` reads back as the first sample (`toFirstSample`).
Both channel set times are then zero. Each trace carries a Source Description followed by
Additional Source Info with the shot time, even if the source station is unknown. The writer
subtracts the delay from the Timestamp in whole microseconds. An override that puts the
shot time outside the signed 64-bit range raises `ValueError`.
If you change `keys.time` by at least one microsecond, both the SEG-D and SEG-Y writers use
the new clock. The origin still tells them whether it includes the delay.

Metres or feet are written as a P1/11 axis record when no CRS
text is given, which `summary.coordinateUnits` reads.
An unset depth index (0) is written, and reads back, as 1, because the standard forbids 0. A trace
with `status` `tsUnknown` is written as a live trace and reads back `tsLive` on a seismic or EM
channel; on an auxiliary channel type it reads back `tsAuxiliary`. A channel number that is given
twice in one channel set is refused; NaN assigns the lowest number the set has not used. A window
whose end does not fit the channel set's end time is refused, and so is a window longer than
2^32 - 1 µs (refused when the writer opens). Without Timestamps a channel set ends at its
start plus the sample count times the interval. Two samples at 1 ms with a 2.5 ms delay
give set times of 2.5 and 4.5 ms without Timestamps and 0 and 0 with them.
An infinite coordinate or elevation is refused, and so
are coordinates with units unknown and no `crsText`. A recording time outside 1950-2049 is refused.
Pass `orientation = some(att)` to give a trace a SEG-D Orientation header (0x60): the three
rotations and the reference orientation
in radians, the orientation type and the flags (`initTraceOrientation`). Its timestamp is
`att.time` rounded to whole UTC microseconds before conversion to GPS when set. Otherwise
it uses the trace's shot time, even when `keys.time` describes sample 0. A trace given
none gets no Orientation block. Every trace of a channel set
must be given an orientation, or none of them: a mix is refused, and the message names the
channel set and the first trace without one (a filler block would be a fake attitude).
NaN or an infinite rotation is
refused, and so is rotating to north without marking the rotation applied. Read it back
with `traceOrientation` ([the viewer guide](viewer.md#geometry-time-and-annotation)).

Set `receiverGather = true` to write a receiver gather: one record is one receiver, and the
traces are the shots that receiver recorded. The option is explicit (the default is false, a
shot gather, as in 0.14.0, and a second source in a shot record is still refused).
The receiver's line, point, index and coordinates must agree within the record; a trace that
differs is refused, and the message names that trace's channel. Each trace's source line,
point and index go in a Source Description block (0x1F) in that trace's header extensions,
which is where the reader, and other software, take a per-trace source (the general header
holds one source for the whole record, so it cannot). The shot's Position block follows
the description and any Additional Source Info. Rev 3 requires every trace of a channel set to
carry the same header extensions, equal to the descriptor's count, so the writer fixes the
set's skeleton before it writes the first trace (the record is buffered until the next
accepted record number or `close`). If any trace of the set has a source description or a
source position, every trace gets those blocks, with 0/0 and an invalid position where the
trace has none.
A gather with distinct shot times gives each trace a Timestamp for its first sample
and an explicit shot time, including the first shot. The file keeps write order.
Sort by source line then source point before writing if needed. A record of only auxiliary
traces is allowed, for example a
vibrator pilot recorded for several sweeps: pass `sctSourceRefPilot`, `sctSourceRefSweep` or
another auxiliary channel type, and `tsAuxiliary`. The reader reports `gkReceiver` when a
record has one receiver and more than one distinct source station (line, point, index and
coordinates), and when one receiver recorded repeated shots at one source point whose times
differ: also a continuous record of one receiver. A SEG-Y file of that shape (sorting 0) is a
receiver gather too. Equal times stay unknown. Time is not folded into the source identity.

```nim
import parseSEG

var f = openSeismic("shot.sgd", keys = true)
let n = int(f.traceEntry(0).numSamples)
let x = f.readTraces(0 ..< f.len)
# shot.sgd's traces, in file order: time break, reference pilot, up hole, seismic, seismic.
let types = [sctTimeBreak, sctSourceRefPilot, sctUpHole, sctSeismic, sctSeismic]
var row = newSeq[float32](n)
var y = openSeismicWriter("one_shot.sgy", SegyOutputOptions())
var d = openSeismicWriter("one_shot.sgd", SegdOutputOptions(sampleIntervalUs: 1000,
  numSamples: n, time: 1_478_000_000.0))
for i in 0 ..< f.len:
  let k = f.traceKeys(i)
  for j in 0 ..< n: row[j] = x[i, j]
  y.writeTrace(k, row)
  d.writeTrace(k, row, channelType = types[i])
discard y.close()
discard d.close()
var g = openSeismic("one_shot.sgd", keys = true)
doAssert g.len == f.len and g.traceKeys(3).rcvX == f.traceKeys(3).rcvX
doAssert g.traceKeys(0).status == tsAuxiliary and g.traceKeys(3).status == tsLive
doAssert g.readTraces(3 .. 3)[0, 0] == x[3, 0]
g.close()
f.close()
```

```nim
import std/options
import parseSEG

var k = initTraceKeys()
k.record = 4
k.channel = 1
k.intervalUs = 2000
k.time = 1_478_000_000.0
k.status = tsLive
let att = initTraceOrientation(0.0'f32, 0.25'f32, -0.5'f32, orientationType = 4,
  rotationApplied = true)
var w = openSeismicWriter("oriented.sgd", SegdOutputOptions(sampleIntervalUs: 2000,
  numSamples: 2, time: k.time))
w.writeTrace(k, @[1'f32, -1], orientation = some(att))
discard w.close()
var f = openSeismic("oriented.sgd")
doAssert f.traceOrientation(0).get.rotationY == 0.25'f32
doAssert f.traceOrientation(0).get.orientationType == 4
f.close()
```

```nim
import parseSEG

proc shot(record, channel, srcPoint: float64, auxiliary: bool): TraceKeys =
  result = initTraceKeys()
  result.record = record
  result.channel = channel
  result.intervalUs = 1000
  result.time = 1_709_273_228.0 + channel * 60
  result.rcvLine = 500
  result.rcvPoint = 12
  result.rcvIndex = 1
  result.rcvX = 1000
  result.rcvY = 2000
  result.status = if auxiliary: tsAuxiliary else: tsLive
  result.component = 1
  result.sensorType = 1
  result.srcLine = 10
  result.srcPoint = srcPoint
  result.srcIndex = 1
  result.srcX = 5000 + srcPoint
  result.srcY = 6000

var w = openSeismicWriter("receiver_gather.sgd", SegdOutputOptions(sampleIntervalUs: 1000,
  numSamples: 2, time: 1_709_273_228.0, receiverGather: true))
# Write order is kept. Sort by source line then point first if that is the display order.
w.writeTrace(shot(1, 1, 20, false), @[1'f32, 2])
w.writeTrace(shot(1, 2, 10, false), @[3'f32, 4])
w.writeTrace(shot(2, 1, 5, true), @[5'f32, 6], channelType = sctSourceRefPilot)
w.writeTrace(shot(2, 2, 15, true), @[7'f32, 8], channelType = sctSourceRefSweep)
discard w.close()
var f = openSeismic("receiver_gather.sgd", keys = true)
doAssert f.gathers.len == 2
doAssert f.gathers[0].kind == gkReceiver and f.gathers[1].kind == gkReceiver
doAssert f.traceKeys(0).srcPoint == 20 and f.traceKeys(1).srcPoint == 10
doAssert f.traceKeys(0).rcvLine == f.traceKeys(1).rcvLine
doAssert f.traceKeys(1).time == 1_709_273_228.0 + 120
doAssert f.traceEntry(2).channelType == uint8(ord(sctSourceRefPilot))
doAssert f.traceKeys(2).status == tsAuxiliary
f.close()
```

### Results that belong in the headers

Picks, statics, or computed coordinates that fit existing header fields can be written in
place, journaled and undoable, without rewriting the file: see [editing.md](editing.md).

## Batch conversions with progress and cancel

`convertFile`, `convertWithGeometry`, `copyWithGeometry` and the path form of
`convertSegdRevision` take a `Progress` hook as their last parameter
(`progress`). It is called with the input bytes done and the input's size,
about every MiB and once at the end; a conversion that reads its input twice
(a header scan first, SEG-2 input) spreads both passes over one `0 .. total`
run. Returning false cancels: the conversion stops, the returned log holds a
fatal `dcCancelled` diagnostic, and no output is left (an existing `dst` stays
as it was). These path forms never raise, so a batch job checks the log, not
an exception. A conversion into a sink can leave partial output.

```nim
import std/os
import parseSEG

type Job = ref object
  name: string
  lastPercent: int
  stop: bool                  # set by a signal handler, a UI, a deadline ...

proc hook(job: Job): Progress =
  # gcsafe: the closure captures the `ref` parameter, not a global.
  proc (done, total: int64): bool =
    if total > 0: job.lastPercent = int(done * 100 div total)
    not job.stop

let inputs = ["shot.sgd",
  "survey.sgy", "record.sgd"]
for k, input in inputs:
  let job = Job(name: input.extractFilename, stop: k == 2)  # cancel the last one
  let output = "batch_" & job.name.changeFileExt("sgy")
  let log = convertFile(input, output, ConvertOptions(), hook(job))
  if log.isFatal:
    for d in log:
      if d.code == dcCancelled: echo job.name, ": cancelled, nothing written"
    doAssert not fileExists(output)
  else:
    echo job.name, ": done (", job.lastPercent, "%)"
    doAssert job.lastPercent == 100 and fileExists(output)
```

`convertSegdRevision(src, dst, opts, progress)`, `convertWithGeometry(src, dst, g, opts,
fields, overwrite, progress)` and `copyWithGeometry(src, dst, g, fields, overwrite,
progress)` take the hook in the same place and report a cancel the same way
(`copyWithGeometry` in `result.log`). `openSeismic` and `exportHeaders` raise
`SegCancelledError` instead ([viewer.md](viewer.md#open-a-file-progress-cancel-and-an-index-cache)).

## Geometry for processing

`openSeismic(path, keys = true)` gives each trace's source and receiver positions, offset
and midpoint (`traceKeys`). SEG-D 2.x headers often lack coordinates; join them from SPS or
SEG P1 survey files in memory with `applySurvey` ([conversion.md](conversion.md)), then read
the keys as usual. `gathers` and `componentGroupIds` group the traces by what the keys say.

## Sizes and limits

- All offsets are 64-bit; files over 4 GB are tested (sparse synthetic files).
- Index memory: 24 B per trace, plus 184 B with keys (10 M traces: 240 MB, or 2.1 GB with keys).
- A tensor holds only what you asked for; size your chunks to your cache and core count.
- Tape: `buildIndex` and the streaming readers work on tape images and devices, but range
  reads and the prefetcher need a plain disk file (`ValueError` otherwise).
