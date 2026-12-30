# Conversion, survey files and geometry

This page covers rewriting data in another standard or revision (SEG-Y, SEG-D, SEG-2), and
giving traces the geometry their headers lack, from SPS or SEG P1 survey files: in memory,
written into the file in place, or written into a copy.

## Convert a file

`convertFile(src, dst, opts)` detects the input standard and writes the one
`opts.target` names. It never raises: everything, I/O failures included, is in the returned
`DiagLog`. The output goes to a new temporary file next to `dst` (`<dst>.<random>.tmp`)
and is renamed when complete, so a failed or cancelled conversion leaves no partial file
and an existing `dst` untouched. A full disk is such a failure (a fatal diagnostic), also
when only the last flush fails; a `dst` that is a directory is refused before the input is
read. A `progress` hook (the last parameter) reports and cancels
long conversions ([processing.md](processing.md#batch-conversions-with-progress-and-cancel)).

For SEG-2 to SEG-D conversion and disk demultiplexing, the log records a write error
before any error closing the output.

```nim
import parseSEG

# SEG-D Rev 3.0 to SEG-Y Rev 2.1 (the defaults: big-endian, EBCDIC, lossless format).
let log = convertFile("shot.sgd", "shot.sgy")
for d in log: echo d                      # what SEG-Y had no place for, once per kind
doAssert not log.isFatal

var a = openSeismic("shot.sgd")
var b = openSeismic("shot.sgy")
doAssert b.kind == skSegy and b.len == a.len
doAssert b.readTraces(0 ..< b.len) == a.readTraces(0 ..< a.len)   # samples are exact
```

What the options choose (`ConvertOptions`):

| Field | Default | Meaning |
|---|---|---|
| `target` | `skSegy` | Output standard: `skSegy`, `skSegd` (from SEG-D or SEG-2 input), `skSeg2` (from any input) |
| `revision` | 2.1 | SEG-Y revision: 0.0, 1.0, 2.0 or 2.1 |
| `byteOrder` | `boBig` | SEG-Y byte order (`boLittle` is allowed from Rev 2) |
| `format` | `stKeep` | SEG-Y sample format: keep the input's, or choose a lossless one for SEG-D; or `st1` .. `st16` (`targetFormat(sfFloat32)` is `st5`) |
| `textEncoding` | `teEbcdic` | SEG-D → SEG-Y textual header encoding |
| `applyDescale` | false | SEG-D → SEG-Y: write millivolts instead of recorded values |
| `stationHeader` | true | SEG-D → SEG-Y Rev 2: line and point in a `PSEGD001` header, described by a Layout stanza |
| `segd` | Rev 3.0, keep format | SEG-D output: `SegdConvertOptions(revision, format)` |
| `seg2` | little-endian, keep format | SEG-2 output: `Seg2ConvertOptions(byteOrder, format, vendors)` |
| `vendors` | none | SEG-D input: vendor maps; a trace whose trace edit code a map's `(deadTraceEdit)` names is written as dead (SEG-Y trace code 2, SEG-2 `TRACE_TYPE DEAD`). With maps here they are used in place of `seg2.vendors`. SEG-D output keeps the edit code |

For sharing, select `revision: SegyRevision(major: 1)` after checking the
[SEG-Y reader compatibility results](../support.md#which-seg-y-revision-opens-in-other-readers).

Losses are reported, never silent: each kind of information the target cannot hold is one
info diagnostic; a sample value that does not fit the target format (NaN and the infinities
too, in every format but the IEEE floats) zeroes its trace with an error; a trace the
target revision cannot hold at all (more than 65535 samples, or a sample interval that is
not a whole number up to 65535, before SEG-Y Rev 2) is skipped with an error.
When converting SEG-D or SEG-2 to SEG-Y, the converter logs an error for each
trace with zero samples and continues with the remaining traces. When no trace
could be converted (every trace empty, none decodable, or none at all), the
last line is "no trace could be converted; nothing written"; the lines before
it say why.

The trace keys survive a conversion to SEG-Y: the converters write them as
`writeTrace(w, keys, samples)` does, so `openSeismic` reads the same `TraceKeys` from the
output, among them a fractional source point (99.5), a start time that is negative,
fractional or beyond 32.767 s (with the time scalar, from Rev 1), and the fraction of the
recording time's second (Rev 2). For a trace whose `time` was its first sample (`toFirstSample`),
`time` reads back as the shot time instead. Rev 0 holds less: whole numbers, whole milliseconds within
±32767 and trace codes 1-8; what was rounded is noted, a start time that was clamped is a
warning.

A new SEG-Y revision changes what some header bytes mean, and `convertFile` rewrites
those:

- to a later revision, the bytes the input's revision leaves unassigned and the target
  defines are cleared (Rev 0: binary header 3261-3600 and trace header 181-240; Rev 1:
  binary header 3261-3300 and 3507-3532), so vendor data there is not read as a field;
- to Rev 0, the time scalar is applied to the times of trace bytes 95-114, which become
  whole milliseconds, and bytes 181-240 are cleared. A Layout stanza is lost with the
  extended textual headers: that is a warning, because the fields it moved are then read
  from their standard bytes;
- before Rev 2, a sample count or interval held in the Rev 2 extended fields moves to the
  16-bit ones; a fixed-length file whose count or interval does not fit them is refused.

### Between SEG-Y revisions, between SEG-D revisions, to and from SEG-2

```nim
import parseSEG

# SEG-Y Rev 2.1 to Rev 1.0, IEEE float.
var log = convertFile("survey.sgy", "rev1.sgy",
  ConvertOptions(revision: SegyRevision(major: 1, minor: 0), format: st5))
echo log.count(sevInfo), " notes on what Rev 1.0 cannot hold"
doAssert not log.isFatal
var r1 = openSeismic("rev1.sgy")
doAssert r1.fileField("binary.formatCode").intVal == 5

# SEG-D Rev 2.0 to Rev 3.0 (and back with revision 2.1): samples copied byte for byte.
log = convertSegdRevision("record.sgd", "record_rev3.sgd",
  SegdConvertOptions(revision: SegdRevision(major: 3, minor: 0)))
doAssert not log.isFatal
var r3 = openSeismic("record_rev3.sgd")
doAssert r3.summary.revision.major == 3
# A Rev 3 file's channel set end is start + samples x interval (TE = TF + NS x SR),
# and its record length follows: a Rev 2 header one sample short is corrected.
# Between Rev 3 revisions, a set whose start and end are both 0 keeps them.

# Any standard to SEG-2, and SEG-2 back to SEG-D.
log = convertFile("shot.sgd", "shot.sg2",
  ConvertOptions(target: skSeg2))
doAssert not log.isFatal
log = convertFile("shot.sg2", "shot_back.sgd", ConvertOptions(target: skSegd))
doAssert not log.isFatal
var s2 = openSeismic("shot.sg2")
doAssert s2.kind == skSeg2 and s2.traceField(0, "trace.SAMPLE_INTERVAL").text == "0.001"
```

SEG-D Rev 3 to Rev 2 drops what Rev 2 has no place for and notes it in the log. That
includes every trace header block after extension #1 (positions, per-trace source, time
stamp, the maker's own blocks), listed once by type: a Rev 2 extension means something by
its position, so a kept block would be read as something else.

A Rev 3 trace may state its start in a Timestamp block instead of its channel set. When every
trace of a set starts the same time after its shot, that becomes the set's start time in Rev 2
(2 ms units, up to 131 s), and the record is at least as long as the end of the data of that set
(start plus samples times interval, in whole ms): a shorter record length is raised to it, a
length of 0 (not stated) too, and an info note says once that lengths were raised. The set's own
end, rounded to 2 ms, can lie 1 ms past it, as for a set that states its start. The first timing
word and the sample skew stay in the trace header and are not in the set's start, so the Rev 2
file's `t0Ms` is smaller by them. Otherwise the set keeps its 0, and one warning per reason says
how many traces do not keep their start: they differ within the set, do not state their shot,
start before it, start or end too late for Rev 2, or are rounded to 2 ms. A stream converted
without `scanSegdRecords` cannot know the start in time and says that too; `convertSegdRevision`
with paths and `convertFile` scan the headers themselves. A negative first timing word, which Rev
2's unsigned field cannot hold, is written as 0, and a warning says in how many traces.

SEG-D Rev 2.0 and 2.1 have no place for SEG-2's source and receiver coordinates: they
are dropped, and the log says so.

The field mappings (which SEG-D field lands in which SEG-Y field, what SEG-2 keyword strings
become) are tabulated in the module docs of `src/parseSEG/convert/`: `tosegy.nim`,
`tosegd.nim` and `toseg2.nim`, one per target standard. Multiplexed SEG-D is
demultiplexed on the way (`demultiplexSegd` does only that).

In every SEG-Y revision, a dead SEG-D trace gets trace identification code 2 (bytes 29–30).
SEG-D trace header byte 12 marks edits 1 and 2 as dead on non-auxiliary channels.
Edit 3 keeps the live sensor code, unless a map of `vendors` calls the code dead
(`(deadTraceEdit)`). Auxiliary traces keep their channel codes even when zeroed.
The dead flag does not change the samples.

`vendors` changes nothing in the input or in a SEG-D output. A SEG-D to SEG-D conversion copies
each trace's edit code, 3 included. A changed revision can take the copy out of the map's reach
(a map with `(rev 3.0)` does not apply to a Rev 3.1 or 2.1 copy), and such a trace then reads
live there.

For a SEG-D Rev 3 first-sample Timestamp, the SEG-Y clock is the Timestamp
minus the known delay. Writing SEG-Y from keys uses the same rule. Rev 1
stores the clock to whole seconds and Rev 2.1 can store its fraction. SEG-2
uses trace 0's clock rounded to whole microseconds for the entire file and
stores each trace's delay separately.

Streams: `convertSegy(src, sink)`, `convertSegdToSegy(src, sink)` and
`convertSegdRevision(src, sink)` work on any `RecordSource`/`RecordSink`, tape images and
tape devices included.

When a SEG-D Rev 3 Timestamp gives the time of the first sample, conversion to SEG-Y and
SEG-2 writes that time minus the known delay as the clock.

Use `copySegd(path, sink)` or `copySegy(path, sink)` to stream the original file bytes to
tape. Each trace, including its headers, occupies one block. For blocks over 4 MiB, raise
`maxBlockSize` when opening the device source for readback. A file cut exactly between
traces or shots looks complete unless its header declares the count. A stop requested
during a SEG-D shot lets that shot finish, including its mark in per-shot mode.

On a tape device, `TapeFullError` reports the drive's early warning or physical capacity.
`TapeProtectedError` reports write protection on a write open or during a write.
Both derive from `IOError` and propagate through the writers and `copySection`.
A drive may report the warning after transferring the block.

If a write raises `TapeFullError`, call `endAfterLastFile(tape)` before moving or reading
from the drive. A failed SEG-Y or SEG-D writer writes nothing more. Its next `close`
raises `IOError` and leaves the tape untouched, so recovery can run before or after that
close. Open a fresh writer on the next tape. If you write records yourself or use
`copySection`, write no tape mark before the recovery, not even in a `finally`: the cut
file would read as a whole one, and the recovery refuses.
`endAfterLastFile` keeps every file whose closing mark is on the tape, discards the
incomplete file after the last of them and adds the final mark. The drive can report a full
tape for a closing mark it has written. The drive's position then shows that the mark is
there, and the file is kept. The same tape must stay mounted with exclusive access.

Recovery refuses before writing if no mark written in the current run has a known position.
This includes a first file whose own closing mark raised the error: the file stays on the
tape as it is, and it can be whole. If the final mark is not on the tape either, the call
raises `TapeFullError`. Positioning and other drive errors also propagate.

On Linux a `TapeFullError` at a mark can belong to the block before it. The mark is then not on
the tape, and `endAfterLastFile` ends the tape before that file, even if all its blocks are
there. A block lost at the physical end of the tape raises `OSError` on Linux, not
`TapeFullError`, and `endAfterLastFile` then refuses.

On Windows a drive reports a reset or a changed tape once, to whichever call comes next, and
the head can then stand at the beginning of the tape. `status()` does not raise for it, the
device's other calls raise `OSError`. After such a report every write raises `IOError` before anything
reaches the drive, also through the writers and `copySection`, and `endAfterLastFile` refuses
too. To write again, call `rewind`, `spaceToEndOfData` or `proveAppendPoint`: the refusal ends
when the call succeeds, and the write goes where that call left the head. Opening the drive
anew also ends it. Reading, `spaceFiles`, `position()` and another `status()` do not. To add to
the recorded data, use `findAppendPoint` and `proveAppendPoint`: a write after `rewind` replaces
what is on the tape.

## Copy a tape section to a file

Pass a `TapeDevice` and a `RecordSink` to `copySection`. It copies blocks from the current
position in order, preserving every payload byte. The result gives the end of the section,
the payload bytes, the block count and the largest block size in bytes.

On return, the whole section is in the sink. At `rceTapeMark` the head has passed one mark.
Two consecutive marks give an empty section on the second call. Keep reading until
`rceBlankTape` to reach data beyond consecutive marks. Even then, check `blocks`. The last
section may hold data and lack its mark. A file is stored only when `close` returned without
an error. If `close` fails, only the output is lost. The tape stays where the copy ended.

If `copySection` raises for any reason, including cancellation, the output is incomplete and
the head is inside the section. Discard the output. To copy section `n` again, counting from
one, call `tape.rewind()`, then `tape.spaceFiles(n - 1)` and copy into a new file. Use a
larger `maxBlockSize` if a block exceeded the read buffer.

The sink below keeps its state (the open file) in its own field, and `{.gcsafe.}` on its method
makes the compiler name any global it cannot accept (see the
[thread rules](getting-started.md#thread-rules)).

This loop creates a new folder and opens each file on the first block. Empty sections keep
their numbers and produce no file. A final section without a mark still gets its file.

```nim
import std/[os, tempfiles]
import parseSEG

type SectionSink = ref object of RecordSink
  disk: DiskSink

method writeRecordImpl(s: SectionSink; data: openArray[byte]) {.gcsafe.} =
  if s.disk == nil:
    s.disk = openDiskSink(s.name)
  s.disk.writeRecord(data)

let tape = newMemoryTape(@[dataBlock([1'u8, 2]), dataBlock([3'u8]), tapeMark(), tapeMark(),
  dataBlock([4'u8, 5])])
let folder = createTempDir("sections-", "", getCurrentDir())
var section = 1
var copied: RawCopyResult
while copied.endedBy != rceBlankTape:
  let path = folder / ("section_" & $section & ".raw")
  let sink = SectionSink(name: path)
  try:
    defer:
      if sink.disk != nil: sink.disk.close()
    copySection(tape, sink, copied)
  except CatchableError:
    removeFile(path)
    raise
  inc section

doAssert readFile(folder / "section_1.raw") == "\1\2\3"
doAssert not fileExists(folder / "section_2.raw")
doAssert readFile(folder / "section_3.raw") == "\4\5"
```

Pass a `var RawCopyResult` as the third argument to keep the counts on failure. The copy
resets it on entry and counts each successful write. The optional `Progress` callback can
cancel before the next read by returning false, which raises `SegCancelledError`. Its last
call, `(-1, -1)`, reports completion and the copy ignores its answer. You own both handles.

### Find and identify a section

Use `openImageTape(path)` to open a SIMH `.tap` image as a read-only `TapeDevice`.
Pass `padOdd = false` for E11 images. The same `copySection` loop works on the image
and keeps the section numbers of consecutive marks. Close the device when finished.
Reads and spacing operations report damaged framing with an `IOError` that gives the image
path and byte offset.

`TapeDevice` can rewind, skip tape marks and jump to the end of recorded data. A skip that runs
out of recorded data or reaches the beginning before finding its marks raises `TapeEndError`,
or `OSError` where the Linux driver does not know its file number and so not the boundary. On
Windows the drive reports whether the head is at the beginning, and the file number is tracked
from rewind. On an image, `status().fileNumber + 1` gives the one-based section number.
If the next length word is damaged, `status()` reports the position with `atEndOfData` false.
The next read reports the damage.

Use `sectionContent` to identify a section from its opening blocks and read its label fields and
first SEG-D shot number when available. `startsSegyFile` recognizes another SEG-Y file at a block
boundary within a section.

### Append after the recorded data

Call `let point = findAppendPoint(tape)` to locate the end of the recorded data
the drive can reach, including anything written after an earlier pair of marks. The
drive's `position()` counts blocks and marks from the start of the tape.
`point.endPosition` is the count at that end. `point.position` is the count to keep when
appending.

| Closing pattern | Append position |
| --- | --- |
| Two or more closing marks | After the first closing mark |
| Blank tape | At the beginning |
| One closing mark | After that mark |
| Data without a closing mark | At the end of the data |

The result includes up to three opening blocks of the last nonempty section for
`sectionContent`. Its section number starts at one, is zero on a blank tape or a tape
with only marks, and can be `-1` when the file number is unknown. The file number
and the drive's end-of-data status cannot establish where it is safe to write.

Ask for confirmation before writing. Keep the same tape mounted and hold exclusive
access through the write. Call `proveAppendPoint(tape, point)` with the unchanged
result immediately before writing. It jumps to the recorded end again, compares the
position, steps back over any surplus closing marks and checks the append position.
This works even if the head moved between the two calls. The proof reads no blocks or
marks. Only a successful proof permits a write. If the tape ends without a mark, its
last record may be incomplete. In that case write a mark before the first new record.

Neither call writes. A failed check raises `IOError`. Appending requires a drive that
reports its position and counts each mark as one item. There is no fallback for a drive
without that capability. Tape images are read-only.

If the drive reports a wrong position, or its end of data stands in front of older data
(a tape written or erased in its middle), a write can overwrite recorded data. A successful
proof does not rule out either fault. Before confirming, compare the last section's content
(`point.blocks` through `sectionContent`) and, where known, `point.sectionNumber` with what
the tape should hold. The number is the driver's own count, so the content decides. On Linux,
call `rewind` before `findAppendPoint` to let the driver count from the start. It stays `-1`
past the first section if the driver option `MT_ST_FAST_MTEOM` is set. On Windows it is
always `-1` past the first section.

## Survey files: give the traces their geometry

SEG-D 2.x headers usually carry station numbers but no coordinates, and some files not even
station numbers per channel. SPS files (Rev 1.0, 2.1) give the coordinates of every source
(S records) and receiver (R records), and X records say which stations each channel of each
field record was recorded from. O records use the X layout with source and receiver swapped,
one gather per receiver. When loading SPS by path, `addSps` treats X records in files ending
in `.o`, `.o01` or `.ops` as receiver-domain relations. It matches these suffixes without
regard to case. O records are receiver-domain regardless of the filename.

SEG P1 files give point coordinates, and the format does not say whether the points are
sources or receivers, so the program is told: `g.addP1(path)` adds sources,
`g.addP1(path, kind = pkReceiver)` receivers. One call adds one kind. Split a file that holds
both by its logical files (`P1File.files`) or their records. The command line's `--p1` adds
sources. An SPS row with a point code stays beside the P1 row at the same station (subject to
the SPS rules for KL and PM), and a blank P1 reshoot code gives index 0 alongside SPS index 1.
At the same line and point these are two stations, and a trace takes the one of its own index.
`g.log` warns when their positions differ (z counts only where both have one).

A `SurveyGeometry` collects them; `applySurvey` joins them to a file's keys **in memory**
(the file does not change). **Traces are matched by their stations** (line, point, index),
not by record number: field record and channel numbers often differ from the relation
file's. Stations a header has are never replaced; the relations only fill the ones it lacks:

- source and receiver station in the header: coordinates by station, nothing else;
- source station only: the X records **of that source station** give the receiver of the
  trace's channel (the one with the trace's record number when there are several repeats,
  else they must agree);
- receiver station only: the O gathers of that receiver give the source likewise (without
  O records, the X relation of the trace's record and channel, if its receiver is the
  header's);
- no station: the trace's record and channel, the fallback.

A header that has only the line or only the point of a station (a SEG-Y shotpoint without a
line) has the station filled whole, when the relation agrees with the part it has: the same
value to 1/100, or the relation's as a whole number (an integer field holds point 99.5 as
100). A relation that contradicts the part is a conflict (`jmConflict`) and fills nothing.

Then coordinates come from the stations, then offset and midpoint. `overwrite` replaces
coordinates already known, never stations. Auxiliary traces are left alone. A `JoinStats`
says how the traces matched and how many changed: a trace that already holds the survey's
values is not a change, so joining the same survey again changes nothing (`keysRevision`
stays, and an index no join changed can still be saved with `saveIndex`).

Receiver point codes stay with each R record. A station with one code is joined as before,
whatever the code; `KL` and `PM` still replace an earlier row at that station. Several codes
are matched to the trace's sensor class (`sensorClass`): a hydrophone takes the last `H*`,
a geophone the last `G*` else the last `R*` (so `R1` then `H1` gives a geophone `R1` and a
hydrophone `H1`, with no warning), another identified receiver the last `R*` else the last
`G*`. Unknown, or none of those rows, takes the later row. The sensor class reads the SEG-Y
trace identification code with bit 14 (the interpolated flag) cleared only for SEG-Y rev 2;
rev 0, rev 1 and a caller-supplied code are used as stored, and a negative code is left
alone. A coded row at another index does not replace an exact table key (`addReceiver` at
index 0 stands against SPS at index 1). Two rows of one letter (`G1`, `G2`) use the later
one. When source coordinates are unknown, the class choice keeps the header offset and
midpoint.

`pointCodeWarnings(g)` says where that choice is not clear: one warning per station whose
letter repeats or whose identified class has none of its rows, naming the codes and what
each class gets (`receiver 10.0/104.0/1 has several point codes (G1, G2, H1): hydrophone
H1, geophone G2, other G2, unknown H1`), sorted by station, the first five and then a
count. It is derived from the rows held when it is called, so a later `KL` row or
`addReceiver` at that station removes the warning; `g.log` holds none of them, and a join
does not log. `copyWithGeometry` and `convertWithGeometry` add them once to the log they
return. `receiverPointCode(g, keys, overwrite = false)` is that code when `applySurvey`
would apply the row, and "" for an auxiliary trace or when the header receiver position is
kept (`overwrite` false, the default). Source rows are unchanged.

To join a chunk from a file opened without stored keys, decode it with `traceKeysInto`
into a reused buffer, then call `applySurvey` on each key. The per-trace join can run in
a `ChunkTransform` or any `{.gcsafe, raises: [].}` proc. Workers can share one filled
`SurveyGeometry` read-only. The whole-file join applies the same rules, counts matches in
`JoinStats` and marks the joined values for writing back.

```nim
import std/math
import parseSEG

# A small SPS 2.1 file: record.sgd's receiver and source, and the relation of
# record 63, channel 1.
writeFile("line.sps", """H00 SPS format version number   SPS 2.1;
R     10.00    104.00  1G1                     500100.0 6000000.0  12.5 18213250
S     20.00     99.50  1V6                     500000.0 6000400.0  10.0 19001150
XT1          6311     20.00     99.501    1    11     10.00    104.00    104.001
""")

var g = initSurveyGeometry()
g.addSps("line.sps")
for d in g.log: echo d                    # problems met in the survey file
echo g.sourceCount, " source(s), ", g.receiverCount, " receiver(s), ",
  g.relationCount, " relation run(s)"

var raw = openSeismic("record.sgd", keys = false)
var chunkKeys: array[128, TraceKeys]
for first in countup(0, raw.len - 1, chunkKeys.len):
  let count = min(chunkKeys.len, raw.len - first)
  raw.traceKeysInto(first ..< first + count, chunkKeys.toOpenArray(0, count - 1))
  for i in 0 ..< count:
    discard chunkKeys[i].applySurvey(g)
    doAssert chunkKeys[i].rcvX == 500100
raw.close()

var f = openSeismic("record.sgd", keys = true)
doAssert f.traceKeys(0).rcvX.isNaN        # the SEG-D 2.0 headers have no coordinates
var stats: JoinStats
let changed = f.applySurvey(g, stats)
echo stats                                # 1 traces, 1 changed; by stations 1
let k = f.traceKeys(0)
echo changed, " trace(s) joined: receiver ", k.rcvLine, "/", k.rcvPoint, " at (", k.rcvX,
  ", ", k.rcvY, "), offset ", round(k.offset, 1)
doAssert changed == 1 and k.rcvX == 500100 and k.srcPoint == 99.5
doAssert stats.matches[jmStations] == 1   # the header's own stations were the key

# The receiver domain: O records built from the X relations, written as an
# .ops file and read back.
let ops = SpsFile(revision: sps21, headers: readSps("line.sps").headers,
  relations: g.receiverRelations())
doAssert not writeSps(ops, "line.ops").hasErrors
var go = initSurveyGeometry()
go.addSps("line.ops")                     # O records are receiver gathers
doAssert go.relationCount(rdReceiver) == 1
doAssert go.recordsAt(stationKey(10, 104, 1), rdReceiver) == @[1'i64]
```

- `records(g)`, `relations(g, record)`, `expectedChannels`, `recordsAt(g, station)` (the
  records of a source station, or the gathers of a receiver) and `channelOf` enumerate and
  look up the relations, in either domain (`rdSource`, `rdReceiver`).
- `relationRuns(g, record)` yields a record's relations run by run, as the survey file's X
  (or O) records give them: a channel range on evenly spaced stations of one line, with the
  fixed station (`RelationRun`; `station(run, i)` is its i-th station). Code that visits
  every station of a survey (fold, patch description) walks the runs instead of asking per
  channel: the pre-plot fold of a 5519-shot, 11-million-trace survey takes a quarter of a
  second that way.
- Line names that are not numbers (SPS 1.0, P1) are mapped with `g.mapLine(name, number)`,
  or by their trailing digits with `g.trailingDigits = true`.
- `g.multiComponent` makes X records with a channel increment cover consecutive component
  channels; `g.tape` restricts relations to one field tape.
- A record whose last channel is not the first of a station (channels 1..10 by 4) relates
  its whole stations only (channels 1..12 multi-component, else 1, 5 and 9), in every
  lookup and in `relationRuns`; the file gets a warning.
- An SPS relation run gets an overlap warning when it shares a whole-station channel
  (the first channel of a station) with an earlier run of the same field record or gather.
  Component channels are not compared. The warning names the new run's range. The first few
  of each kind are logged per file, then a count. A run above or below all channels of its
  record so far is compared with none, any other with the first 1,024 runs at most: where a
  record has more, one warning per file says that its check is not complete. The usual cause
  is a wrong record column (every row under one record number).
- `g.gridUnit` is the unit of the station coordinates, from the SPS header (H20 and H201;
  `measurementSystem`: 1 metres, 2 feet). Coordinates are never rescaled, but SEG-Y written
  with the geometry (`copyWithGeometry`, `convertWithGeometry`) says feet in its binary
  header when the survey is in feet.
- A host with its own coordinate database can fill the table directly:
  `g.addSource(line, point, index, x, y, z)` and `g.addReceiver(...)`.
- `readSps`/`writeSps` and `readP1`/`writeP1` read and write the survey files themselves
  (column-exact, unchanged records byte for byte, Rev 1.0 ↔ 2.1). Their logs hold the first
  five problems of each kind and field and a count of the rest, so a file of bad records
  stays readable. An SPS file without a revision in H00 is read by its column layout, with a
  warning (`SpsOptions(revision: ...)` chooses); a P1 file's angles are read as DMS or grads
  for the whole file (`P1Options.angleUnit`, by default decided from its first records).
  `readSps` keeps the text of every record for the byte-exact write-back;
  `SpsOptions(keepRaw: false)` reads the values only (`g.addSps(path)` does).
  A point record read with `pointColumns` or relation record read with
  `relationColumns` is written only from its raw text; if it cannot, the whole
  write is withheld, including in lenient mode. A kind read with the standard
  columns is written in those columns.
- A station that a survey file gives twice is reported in `g.log`; the later coordinates are
  used.

## Write the geometry into the file

Once the keys are joined, three calls persist them. Each is an explicit write; all of them
first let you see what would change. In place, `openEditor(f)` maps the open file read-write
and keeps its index, joined keys included, so `writeGeometry()` writes them without opening
or walking the file again (`move f` at a module's top level, where `f` is a global).

```nim
import std/os
import parseSEG

writeFile("line.sps", """H00 SPS format version number   SPS 2.1;
R     10.00    104.00  1G1                     500100.0 6000000.0  12.5 18213250
S     20.00     99.50  1V6                     500000.0 6000400.0  10.0 19001150
XT1          6311     20.00     99.501    1    11     10.00    104.00    104.001
""")
var g = initSurveyGeometry()
g.addSps("line.sps")

# 1. In place, journaled and undoable: same-size header fields only. record.sgd's
#    SEG-D 2.0 headers already hold its stations, and have no coordinate fields.
copyFile("record.sgd", "field.sgd")
var f = openSeismic("field.sgd", keys = true)
discard f.applySurvey(g)
var report: DiagLog
let plan = f.geometryChanges(GeometryFields(), report)   # a dry run: nothing is written
echo "would change ", plan                # traces per kind, values with no slot
for d in report: echo "  ", d.msg
doAssert plan.traces == 0 and plan.unwritable > 0
var ed = openEditor(move f)               # takes over the open file and its joined keys
let done = ed.writeGeometry()
ed.close()
doAssert done == plan                     # rollbackJournal undoes a write, if wanted

# 2. Into a copy in the same standard.
let copied = copyWithGeometry("record.sgd", "record_geo.sgd", g)
doAssert not copied.log.hasErrors and copied.changes.traces == 0

# 3. Converted to SEG-Y, which has coordinate fields for everything.
let convLog = convertWithGeometry("record.sgd", "record_geo.sgy", g)
doAssert not convLog.isFatal
var y = openSeismic("record_geo.sgy", keys = true)
doAssert y.traceKeys(0).rcvX == 500100 and y.traceKeys(0).srcPoint == 99.5
```

Where the values go: SEG-Y through the file's layout (source, group and CDP coordinates with
a coordinate scalar chosen to keep the precision in 4 bytes, elevations, offset, shotpoint,
the Ext1 copies in use); SEG-D Rev 1/2 only the THE#1 receiver line, point and index (2.x
trace headers have no coordinate fields: that is what `unwritable` counts); SEG-D Rev 3 the
THE#1 fields and the Position and Source Description blocks the traces already have. SEG-2
is refused for now. `GeometryFields` selects which values to write (`sourceXy`,
`receiverXy`, `elevations`, `midpoints`, `offsets`, `stations`; all by default).

The counts (`GeometryChanges`) say what the headers hold differently afterwards: a source
point 99.5 for an integer field that already holds 100 is no change. A value that a field
cannot hold exactly is written rounded, with one "rounded" warning per kind of value, unless
another field of the same value holds it exactly (the SEG-Y shotpoint with its scalar holds
99.5 beside the energy source point's 100).

The counts are of what reached the file. `writeGeometry` counts a trace only when its header
span was written, with that trace's own values: a span dropped (a journal that cannot be
synced, a file found cut before the batch's first write) or not written (a write error, or
a write that meets a cut or failed read: see the editor's `endBatch`) counts nothing. Once
a stop is recorded the spans tried before it are read back, not credited in order, and a
read that fails stops that read. A fatal line in the editor's log says how many traces'
geometry was not written, also when a header read meets a cut and the call raises
`SegTruncatedError`. Inside the
caller's batch the caller's pending edits are written first and the batch goes on.
`copyWithGeometry` and `convertWithGeometry` report their counts and the "geometry written"
line (and the binary header's measurement system) only once the output is in place: a
write that fails or meets a stop, or a final rename that fails, leaves the destination as
it was, with no changes and a fatal diagnostic.
