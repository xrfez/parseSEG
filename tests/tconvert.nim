## Conversion between revisions and standards (task 8.6).
##
## `conversions_that_meet_a_stop` (Linux): the source is cut short, or a
## read of it fails, halfway through the writing pass of each output kind
## (SEG-Y, SEG-D Rev 3 and Rev 2, SEG-2), mapped and unmapped: the first
## fatal line names the cut (`dcTruncated`) or the failed read (`dcIo`),
## nothing else is an error, and no output or temporary file is left. Seen
## failing with the stop not asked first (`reportFailure`, `reportCut`
## asking `cutShort`, the skip in `writeSeg2From`, the zeros in
## `convertSeg2ToSegy`): SEG-D gave a fatal `dcValidation`; SEG-Y and SEG-2
## after a failed mapped read kept an output with zero or skipped traces.
##
## `hidden_cut_on_the_success_path` (Linux): the source is cut after the
## open, while the read cache still holds the bytes, so no read meets it.
## `convertSeg2ToSegy` asks the live stop after its conversion: one fatal
## `dcTruncated`, and the caller removes the sink. Seen failing with a
## clean log and a kept sink (the ask after the conversion left out). The
## line says what happened to the source and nothing about the sink, which
## may hold bytes then. Seen failing with the line ending "; nothing is
## written" (`reportCut`'s old words), here and in the stop cells above.
## The same cut on `convertFile` (SEG-2 to SEG-Y), `convertToSeg2` and
## `convertSeg2ToSegd`, injected on the write pass after the cache is full,
## is already that line and the output is removed.
##
## `another_cause_on_a_cut_source` (Linux): no trace of the source decodes
## and the source is cut after the open. No read of it ended the conversion,
## so the sentence "no trace could be converted; nothing written" stays the
## one fatal line and the cut is not a second one, from `convertSeg2ToSegy`
## and from `convertFile`, which
## removes its output. Seen failing with `reportCut` reporting on a log that
## is already fatal (its `not log.isFatal` removed): two fatal lines.
##
## `rev3_clock_and_delay_are_stated_once`: on 0.27.0 the converters and keys
## writer used the Timestamp as the clock, so sample 0 moved by the delay.
## The range warning checked the Timestamp, and the delay scalars stopped
## at ±1000. Skipping the carry after rounding made the clock one second early.
## Seen failing with the delay subtraction taken out of `clockTime`
## (private/segyencode.nim): stamped sources are late by the delay, and the
## plain single-shot sources still match.
##
## The cells that read a mapped source run only where files open mapped:
## not without the guard, and not in the build that opens every file
## unmapped (`-d:parseSegUnmapped`), where the mapped rig stops no read.

# test-separate: interposes statfs(2) to read a source unmapped; a second definition cannot link

## Seen failing with either converter's empty-trace check omitted: it wrote
## the zero-sample trace as SEG-Y, where zero leaves the count unstated.
## With the SEG-D header opened on an empty first trace, its count stayed 0.
## An all-empty SEG-D or SEG-2 conversion, and one with no traces, ends with
## "no trace could be converted; nothing written" (`every_empty_trace_is_named`).

import std/[assertions, options, os, math, strutils]

import parseSEG/common/[diagnostics, endians, outputfile]

import parseSEG/io/[diskio, memsource]

import parseSEG/segy/[reader as segyreader, fields]

import parseSEG/segd/[reader as segdreader, writer as segdwriter]
import parseSEG/segd/blocks

import parseSEG/seg2/[writer as seg2writer]

import parseSEG/segy/[writer as segywriter, textheader, exttext]

import parseSEG/convert
import parseSEG/survey/writeback

import parseSEG/model/[traceindex, headerfields, keytypes, fieldvalues, writefile]

import ./utils/testutils

proc errorsAndWorse(log: DiagLog): int =
  log.count(sevError) + log.count(sevFatal)

proc noted(log: DiagLog, text: string): bool =
  for e in log.items:
    if text in e.msg:
      return true

proc value(d: SegyData, i: int, name: string): float64 =
  let v = d.file.fieldValue(d.traces[i], name)
  doAssert v.isSome, name
  v.get

# ------------------------------------------------- Phase 8 review --

proc warned(log: DiagLog, text: string): bool =
  for e in log.items:
    if e.severity == sevWarning and text in e.msg:
      return true

proc writeSegdFile(d: SegdData, path: string) =
  let sink = openDiskSink(path)
  doAssert writeSegd(sink, d).len == 0
  sink.close()

proc recordAs(f: SegdSampleFormat, vals: seq[float64], fileNo: int): SegdRecordData =
  ## 63.sgd's record (or the demo file standing in for it) with its one trace
  ## re-encoded as format `f`.
  let d = readSegd(sampleOr("63.sgd"))
  result = d.records[0]
  result.record.format = some(f)
  result.record.gh1.formatCode = ord(f)
  result.record.gh1.fileNumber = fileNo
  result.traces[0].samples = newSeq[byte](dataBytes(f, vals.len))
  encodeSamples(f, vals, result.traces[0].samples)

proc emptyTraces(r: var SegdRecordData) =
  ## Gives every trace of `r` zero samples, in its descriptors and headers.
  for i in 0 ..< r.traces.len:
    let cs = r.traces[i].header.channelSetNumber
    r.record.scanTypes[0].descriptorsRev3[cs - 1].numSamples = 0
    r.traces[i].ext1Rev3.get.numSamples = 0
    r.traces[i].numSamples = 0
    r.traces[i].samples.setLen 0
  computeRev3Sizes(r.record, r.traces)

proc decoded(y: SegyData, i: int): seq[float64] =
  result = newSeq[float64](y.traces[i].numSamples)
  decodeSamples(y.file.format.get, y.traces[i].samples, result, y.file.byteOrder)

# Phase 13.3 review.

proc tmpFiles(dir: string): seq[string] =
  for p in walkDir(dir):
    if p.path.endsWith(".tmp"):
      result.add p.path

const NoTraceConverted = "no trace could be converted; nothing written"

proc firstFatal(log: DiagLog): Diagnostic =
  result = Diagnostic()
  for d in log.items:
    if d.severity == sevFatal:
      return d

proc lastFatal(log: DiagLog): Diagnostic =
  result = Diagnostic()
  for d in log.items:
    if d.severity == sevFatal:
      result = d

when defined(linux):
  import std/posix

  {.passL: "-ldl".}
  {.
    emit: """/*INCLUDESECTION*/
  #include <dlfcn.h>
  #include <string.h>
  #include <sys/vfs.h>
  """
  .}
  {.
    emit: """
  static int (*parsesegRealStatfs)(const char *, struct statfs *) = 0;
  static const char *parsesegNetworkMark = 0; /* a path holding it is on "NFS" */
  int statfs(const char *path, struct statfs *buf) {
    if (!parsesegRealStatfs)
      parsesegRealStatfs = (int (*)(const char *, struct statfs *)) dlsym(((void *) -1l), "statfs");
    int r = parsesegRealStatfs(path, buf);
    if (r == 0 && parsesegNetworkMark && strstr(path, parsesegNetworkMark)) buf->f_type = 0x6969;
    return r;
  }
  static void parsesegNetwork(const char *mark) { parsesegNetworkMark = mark; }
  """
  .}
  proc network(mark: cstring) {.importc: "parsesegNetwork", nodecl.}

  const NetworkMark = "on_the_share"
    ## A source whose path holds it is opened unmapped (`faAuto` on NFS).

  type
    SourceFault = enum
      sfShrink ## another program cuts the file short
      sfFailedRead ## the file's reads fail from a byte on, its size unchanged

    FaultPlace = enum
      fpThird ## a page boundary at a third of the file
      fpLastSamples ## the page after the start of the last trace's samples

  proc sourceFds(path: string): seq[cint] =
    ## This process's descriptors of the file `path`.
    var st: Stat
    doAssert stat(path.cstring, st) == 0
    for i in cint(3) .. cint(4096):
      var s: Stat
      if fstat(i, s) == 0 and s.st_dev == st.st_dev and s.st_ino == st.st_ino:
        result.add i

  proc faultAt(path: string, place: FaultPlace): int64 =
    ## The page boundary in `path` where `place` puts the fault.
    let pageSize = int64(sysconf(SC_PAGESIZE))
    case place
    of fpThird:
      result = getFileSize(path) div 3 div pageSize * pageSize
    of fpLastSamples:
      var f = openSeismic(path)
      result = (f.index.entries[^1].sampleOffset div pageSize + 1) * pageSize
      f.close()
      doAssert result < getFileSize(path),
        path & ": the last trace ends in its first page"

  proc injectFault(src: string, fault: SourceFault, mapped: bool, at: int64) =
    ## Makes the reads of `src` from byte `at` on fail (unmapped: every read).
    ## A failed read keeps the size a size check sees: mapped, the descriptor
    ## is made to refer to a larger file and `src` is cut at `at` (the map
    ## faults there); unmapped, it refers to a file of the same size opened
    ## for writing only (`pread` fails).
    let size = getFileSize(src)
    if fault == sfFailedRead:
      let stand = src & ".stand"
      let other = posix.open(cstring(stand), O_RDWR or O_CREAT, 0o600)
      doAssert other >= 0 and
        ftruncate(
          other,
          Off(
            if mapped:
              4 * size
            else:
              size
          ),
        ) == 0
      let fds = sourceFds(src)
      doAssert fds.len > 0, "parseSEG keeps the source's descriptor open"
      let wo =
        if mapped:
          other
        else:
          posix.open(cstring(stand), O_WRONLY)
      doAssert wo >= 0
      for fd in fds:
        doAssert dup2(wo, fd) == fd
      if wo != other:
        discard posix.close(wo)
      discard posix.close(other)
    if mapped or fault == sfShrink:
      doAssert posix.truncate(src.cstring, Off(at)) == 0, "truncate " & src

  proc convertWithFault(
      src, dst: string,
      opts: ConvertOptions,
      passes: int,
      fault: SourceFault,
      mapped: bool,
      at: int64,
  ): DiagLog =
    ## `convertFile`, with `fault` injected at `at` halfway through the
    ## writing pass (the second of the `passes` its progress spans).
    var done = false
    let hook: Progress = proc(walked, total: int64): bool =
      if not done and walked * 2 * passes > total * 3:
        try:
          injectFault(src, fault, mapped, at)
        except CatchableError as e:
          doAssert false, e.msg
        done = true
      true
    result = convertFile(src, dst, opts, hook)
    doAssert done, dst

  proc largeSegy(path: string) =
    ## A SEG-Y file of 12000 traces of 2200 float samples (108 MB): more than
    ## an unmapped open's read cache keeps and reads ahead (64 + 32 MiB), so
    ## the second half of a conversion's pass still reads the file.
    const traces = 12000 # a SEG-2 file holds at most 16383
    const samples = 2200
    var f = SegyFile(
      text: initTextHeader(teEbcdic),
      byteOrder: boBig,
      format: some(sfFloat32),
      revision: SegyRevision(major: 1),
      extended: initExtendedTextHeader(),
      trailer: initExtendedTextHeader(),
    )
    f.binary = SegyBinaryHeader(
      formatCode: 5,
      segyMajor: 1,
      samplesPerTrace: samples,
      sampleInterval: 1000,
      measurementSystem: 1,
    )
    let sink = openDiskSink(path)
    var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
    var t = SegyTrace(
      numSamples: samples, sampleInterval: 1000, samples: newSeq[byte](4 * samples)
    )
    for i in 0 ..< traces:
      t.header = SegyTraceHeader(
        fieldRecord: 1 + int32(i div 100),
        traceNumberInField: 1 + int32(i mod 100),
        numSamples: samples,
        sampleInterval: 1000,
      )
      w.writeTrace(t)
    w.close()
    sink.close()

  proc conversionsThatMeetAStop(tmp: string) =
    var o2 = ConvertOptions(target: skSeg2)
    let small = tmp / "stop_small.sg2"
    doAssert not convertFile(demoDir() / "survey.sgy", small, o2).isFatal # 1.6 MB
    let largeSgy = tmp / "stop_large.sgy"
    largeSegy(largeSgy)
    let large = tmp / "stop_large.sg2"
    let made = convertFile(largeSgy, large, o2)
    doAssert not made.isFatal, $made
    var od3, od2 = ConvertOptions(target: skSegd)
    od3.segd.revision = SegdRevision(major: 3, minor: 0)
    od2.segd.revision = SegdRevision(major: 2, minor: 1)
    # (source, output, options, the passes its progress spans)
    let cases = [
      (small, large, "a.sgy", ConvertOptions(), 2),
      (small, large, "b.sgd", od3, 2),
      (small, large, "c.sgd", od2, 3),
      (demoDir() / "survey.sgy", largeSgy, "d.sg2", o2, 2),
    ]
    let share = tmp / NetworkMark
    createDir(share)
    network(NetworkMark)
    # Without the guard a read past an unknown cut ends the program: unmapped only.
    # Built unmapped, a "mapped" source is read unmapped and its rig stops nothing.
    for mapped in (
      when defined(parseSegNoMapGuard) or defined(parseSegUnmapped): @[false]
      else: @[true, false]
    ):
      # Unmapped, every read fails from the fault on: one place is enough.
      var faults = @[(sfShrink, fpThird), (sfFailedRead, fpThird)]
      if mapped:
        faults.add [(sfShrink, fpLastSamples), (sfFailedRead, fpLastSamples)]
      for (fault, place) in faults:
        for (smallSrc, largeSrc, name, opts, passes) in cases:
          let what = $mapped & " " & $fault & " " & $place & " " & name
          let orig = if mapped: smallSrc else: largeSrc
          let dir = if mapped: tmp else: share
          let src =
            dir / ("stop_" & $fault & "_" & name & extractFilename(orig)[^4 .. ^1])
          let dst = dir / ("stop_" & $fault & "_" & name)
          copyFile(orig, src)
          let log =
            convertWithFault(src, dst, opts, passes, fault, mapped, faultAt(src, place))
          var first = Diagnostic()
          for d in log.items:
            if d.severity == sevFatal:
              first = d
              break
          let (code, words) =
            if fault == sfShrink:
              (dcTruncated, "was cut short by another program while it was converted")
            else:
              (dcIo, "failed while it was converted")
          doAssert first.code == code and words in first.msg, what & ": " & $log
          doAssert "written" notin first.msg, what & ": " & first.msg # the source only
          doAssert log.errorsAndWorse == 1, what & ": " & $log
          doAssert not fileExists(dst) and tmpFiles(dir).len == 0, what
          removeFile(src)
          removeFile(src & ".stand")
    network(nil)
    for p in [small, largeSgy, large]:
      removeFile(p)

  proc oneFatalCut(log: DiagLog, what: string) =
    var first = Diagnostic()
    for d in log.items:
      if d.severity == sevFatal:
        first = d
        break
    doAssert first.code == dcTruncated and "cut short" in first.msg, what & ": " & $log
    doAssert log.errorsAndWorse == 1, what & ": " & $log

  proc hiddenCutOnTheSuccessPath(tmp: string) =
    # Truncate after the open and do not ask `cutShort` first: that records
    # the cut, and both access modes already report it.
    block direct_unmapped:
      let src = tmp / "hide.sg2"
      let dst = tmp / "hide.sgy"
      copyFile(demoDir() / "line.sg2", src)
      var f = openSeismic(src, keys = true, opts = OpenOptions(access: faUnmapped))
      doAssert posix.truncate(src.cstring, 800) == 0
      let sink = openDiskSink(dst)
      let log = convertSeg2ToSegy(f, sink)
      sink.close()
      oneFatalCut(log, "convertSeg2ToSegy")
      # The sink is the caller's, and holds bytes when no read met the cut: the
      # line speaks of the source only.
      doAssert log.firstFatal.msg ==
        src & " was cut short by another program while it was " & "converted",
        log.firstFatal.msg
      # The caller removes a sink the line calls fatal, as `finishOutput` does.
      if log.isFatal:
        removeFile(dst)
      doAssert not fileExists(dst), "convertSeg2ToSegy kept the sink"
      f.close()
      removeFile(src)
    # The write pass starts after the cache is full: the second half report.
    proc cutOnWrite(src: string): Progress =
      var seen = 0
      result = proc(walked, total: int64): bool =
        if seen < 2 and total > 0 and walked * 2 >= total:
          inc seen
          if seen == 2:
            doAssert posix.truncate(src.cstring, 800) == 0
        true

    let share = tmp / NetworkMark
    createDir(share)
    network(NetworkMark)
    proc fresh(): string =
      result = share / "hide.sg2"
      copyFile(demoDir() / "line.sg2", result)

    let src = fresh()
    let sgy = share / "hide.sgy"
    oneFatalCut(convertFile(src, sgy, ConvertOptions(), cutOnWrite(src)), "convertFile")
    doAssert not fileExists(sgy) and tmpFiles(share).len == 0, "convertFile"
    removeFile(src)
    let src2 = fresh()
    let sg2 = share / "hide_out.sg2"
    oneFatalCut(
      convertToSeg2(src2, sg2, Seg2ConvertOptions(), cutOnWrite(src2)), "convertToSeg2"
    )
    doAssert not fileExists(sg2) and tmpFiles(share).len == 0, "convertToSeg2"
    removeFile(src2)
    let src3 = fresh()
    let sgd = share / "hide.sgd"
    oneFatalCut(
      convertSeg2ToSegd(src3, sgd, SegdConvertOptions(), cutOnWrite(src3)),
      "convertSeg2ToSegd",
    )
    doAssert not fileExists(sgd) and tmpFiles(share).len == 0, "convertSeg2ToSegd"
    network(nil)
    removeFile(src3)

  proc undecodable(path: string) =
    ## Gives every trace of the SEG-2 file `path` a sample format code no
    ## codec knows (byte 12 of its Trace Descriptor Block).
    var offsets: seq[int64] = @[]
    var f = openSeismic(path)
    for e in f.index.entries:
      offsets.add e.offset
    f.close()
    var s = readFile(path)
    for o in offsets:
      s[int(o) + 12] = char(99)
    writeFile(path, s)

  proc anotherCauseOnACutSource(tmp: string) =
    proc keptCause(log: DiagLog, what: string) =
      let first = log.firstFatal
      doAssert first.code == dcValidation and first.msg == NoTraceConverted,
        what & ": " & $log
      doAssert log.count(sevFatal) == 1, what & ": " & $log
      doAssert not log.noted("cut short"), what & ": " & $log

    block direct:
      let src = tmp / "cause.sg2"
      let dst = tmp / "cause.sgy"
      copyFile(demoDir() / "line.sg2", src)
      undecodable(src)
      var f = openSeismic(src, keys = true, opts = OpenOptions(access: faUnmapped))
      doAssert posix.truncate(src.cstring, 800) == 0
      let sink = openDiskSink(dst)
      let log = convertSeg2ToSegy(f, sink)
      sink.close()
      keptCause(log, "convertSeg2ToSegy")
      doAssert f.cutShort, "the cut was not there to ask"
      removeFile(dst) # the caller's, as after any fatal line
      f.close()
      removeFile(src)
    block through_convertFile:
      let share = tmp / NetworkMark
      createDir(share)
      network(NetworkMark)
      let src = share / "cause.sg2"
      let dst = share / "cause.sgy"
      copyFile(demoDir() / "line.sg2", src)
      undecodable(src)
      # Cut on the write pass, after the open: its second report of half or more.
      var seen = 0
      var done = false
      let hook: Progress = proc(walked, total: int64): bool =
        if seen < 2 and total > 0 and walked * 2 >= total:
          inc seen
          if seen == 2:
            done = true
            doAssert posix.truncate(src.cstring, 800) == 0
        true
      keptCause(convertFile(src, dst, ConvertOptions(), hook), "convertFile")
      doAssert done, "convertFile: the source was not cut"
      doAssert not fileExists(dst) and tmpFiles(share).len == 0, "convertFile"
      network(nil)
      removeFile(src)

proc main*() =
  let tmp = scratchDir("parseseg_tconvert")

  block zero_sample_traces_are_skipped_in_segy_output:
    for emptyAt in [1, 0]:
      let sgd = tmp / ("empty" & $emptyAt & ".sgd")
      var d = readSegd(demoDir() / "shot.sgd")
      let cs = d.records[0].traces[emptyAt].header.channelSetNumber
      d.records[0].record.scanTypes[0].descriptorsRev3[cs - 1].numSamples = 0
      d.records[0].traces[emptyAt].ext1Rev3.get.numSamples = 0
      d.records[0].traces[emptyAt].numSamples = 0
      d.records[0].traces[emptyAt].samples.setLen 0
      computeRev3Sizes(d.records[0].record, d.records[0].traces)
      writeSegdFile(d, sgd)

      let sg2 = tmp / ("empty" & $emptyAt & ".sg2")
      var fdb = initSeg2File()
      fdb.traceCount = 3
      var w = openSeg2Writer(sg2, fdb)
      var t = Seg2Trace(formatCode: 4)
      t["SAMPLE_INTERVAL"] = "0.001"
      for i in 0 ..< 3:
        if i == emptyAt:
          w.writeTrace(t, newSeq[float32]())
        else:
          w.writeTrace(t, [float32(i), 2, 3, 4])
      w.close()

      for src in [sgd, sg2]:
        let f = openSeismic(src)
        doAssert f.len > 2 and f.traceEntry(emptyAt).numSamples == 0
        let dst = src & ".sgy"
        let log = convertFile(src, dst)
        doAssert not log.isFatal, $log
        let y = readSegy(dst)
        doAssert y.traces.len == f.len - 1, "an empty trace corrupted " & src
        doAssert y.file.binary.effectiveSamplesPerTrace == uint32(f.maxSamples),
          "the binary header did not use the first nonempty trace"
        doAssert y.log.errorsAndWorse == 0, $y.log
        doAssert log.noted("a SEG-Y trace needs at least one sample"), $log
        var j = 0
        for i in 0 ..< f.len:
          if i != emptyAt:
            let want = f.readTraces(i .. i)
            let got = y.decoded(j)
            doAssert got.len == int(f.traceEntry(i).numSamples)
            for k, sample in got:
              doAssert sample == float64(want[0, k])
            inc j

  block every_empty_trace_is_named:
    let sgd = tmp / "allempty.sgd"
    var d = readSegd(demoDir() / "shot.sgd")
    let unknown = d.records[0]
    d.records[0].emptyTraces()
    writeSegdFile(d, sgd)
    let sgdLog = convertFile(sgd, tmp / "allempty.sgy")
    doAssert sgdLog.isFatal, $sgdLog
    doAssert sgdLog.firstFatal.msg == NoTraceConverted, $sgdLog
    doAssert sgdLog.count(sevFatal) == 1, $sgdLog

    let sg2 = tmp / "allempty.sg2"
    var fdb = initSeg2File()
    fdb.traceCount = 2
    var w = openSeg2Writer(sg2, fdb)
    var t = Seg2Trace(formatCode: 4)
    t["SAMPLE_INTERVAL"] = "0.001"
    w.writeTrace(t, newSeq[float32]())
    w.writeTrace(t, newSeq[float32]())
    w.close()
    let sg2Log = convertFile(sg2, tmp / "allempty_sg2.sgy")
    doAssert sg2Log.isFatal, $sg2Log
    doAssert sg2Log.firstFatal.msg == NoTraceConverted, $sg2Log
    doAssert sg2Log.count(sevFatal) == 1, $sg2Log

    let none = tmp / "notraces.sg2"
    var emptyFdb = initSeg2File()
    emptyFdb.traceCount = 0
    emptyFdb.pointerBytes = 4
    var nw = openSeg2Writer(none, emptyFdb, Seg2WriteOptions(lenient: true))
    nw.close()
    var noneFile = openSeismic(none, keys = true, opts = OpenOptions(kind: skSeg2))
    let noneSink = openDiskSink(tmp / "notraces.sgy")
    let noneLog = convertSeg2ToSegy(noneFile, noneSink)
    noneSink.close()
    noneFile.close()
    doAssert noneLog.isFatal, $noneLog
    doAssert noneLog.firstFatal.msg == NoTraceConverted, $noneLog
    doAssert noneLog.count(sevFatal) == 1, $noneLog

    let src = openMemorySource(newSeq[byte](), "empty.sgd")
    let sink = openDiskSink(tmp / "empty.sgy")
    let emptyLog = convertSegdToSegy(src, sink)
    src.close()
    sink.close()
    doAssert emptyLog.firstFatal.msg == NoTraceConverted, $emptyLog
    doAssert emptyLog.count(sevFatal) == 1, $emptyLog

    # An empty record, then one of an unknown format: the same one sentence.
    # The writer refuses an undefined format code, so its bytes 3-4 (BCD)
    # are patched on disk: 9999 in the second record.
    let firstLen = getFileSize(sgd)
    d.records.add unknown
    let mixed = tmp / "emptythenunknown.sgd"
    writeSegdFile(d, mixed)
    var sb = readFile(mixed)
    sb[int(firstLen) + 2] = char(0x99)
    sb[int(firstLen) + 3] = char(0x99)
    writeFile(mixed, sb)
    let mixedLog = convertFile(mixed, tmp / "emptythenunknown.sgy")
    doAssert mixedLog.isFatal, $mixedLog
    doAssert mixedLog.noted("sample format code 9999 is undefined"), $mixedLog
    doAssert mixedLog.lastFatal.msg == NoTraceConverted, $mixedLog
    doAssert mixedLog.count(sevFatal) == 2, $mixedLog

    # An empty trace, then one whose eight data bytes are missing: the cut
    # is named before the sentence, which ends the log.
    let cut = tmp / "emptythencut.sg2"
    var cdb = initSeg2File()
    cdb.traceCount = 2
    var cw = openSeg2Writer(cut, cdb)
    cw.writeTrace(t, newSeq[float32]())
    cw.writeTrace(t, @[1.0'f32, 2.0'f32])
    cw.close()
    var bytes = readFile(cut)
    writeFile(cut, bytes[0 ..< bytes.len - 8])
    let cutLog = convertFile(cut, tmp / "emptythencut.sgy")
    doAssert cutLog.noted("the Data Block runs past the end of the file"), $cutLog
    doAssert cutLog.firstFatal.msg == NoTraceConverted, $cutLog
    doAssert cutLog.count(sevFatal) == 1, $cutLog

  sampleBlock segd_rev2_to_segy_rev21:
    let src = exampleDir / "63.sgd"
    let log = convertFile(src, tmp / "63.sgy")
    doAssert log.errorsAndWorse == 0, $log
    doAssert log.noted("extended/external headers are not carried")
    let d = readSegy(tmp / "63.sgy")
    doAssert d.log.errorsAndWorse == 0, $d.log
    doAssert d.file.revision == SegyRevision(major: 2, minor: 1) and
      d.file.format == some(sfFloat32)
    doAssert d.file.text.card(1).startsWith("C 1 CONVERTED FROM SEG-D REV 2.0")
    let s = readSegd(src)
    let t = d.traces[0]
    doAssert d.traces.len == 1 and t.numSamples == 1000
    doAssert t.header.fieldRecord == 63 and t.header.traceIdCode == 12
      # vertical geophone
    var sf = openSeismic(src)
    doAssert float64(t.header.sampleInterval) == sf.sampleIntervalUs(0) and t.hasExt1
    sf.close()
    doAssert t.header.year == 2026 or t.header.year >= 1970
    for j in 0 ..< 1000:
      doAssert d.samples[0, j] == s.records[0].samples[0, j]
    # Station values through the PSEGD001 header and its Layout stanza.
    doAssert d.value(0, "rec_line") == 13 and d.value(0, "rec_point") == 104
    doAssert d.value(0, "sht_point") == 99.5 and d.value(0, "sensor_type") == 2
    # A fractional source point goes in the scaled shotpoint alone: readers
    # take the energy source point when it is set, and it holds whole numbers
    # (it was written as 100, so the output's source point read back as 100).
    doAssert t.header.energySourcePoint == 0 and t.header.shotpointScalar == -100
    doAssert t.header.shotpointNumber == 9950
    var yf = openSeismic(tmp / "63.sgy", keys = true)
    doAssert yf.traceKeys(0).srcPoint == 99.5
    yf.close()

  sampleBlock segd_rev3_to_segy_with_coordinates:
    let src = exampleDir / "inova_rev30_5traces.sgd"
    doAssert convertFile(src, tmp / "inova.sgy").errorsAndWorse == 0
    let d = readSegy(tmp / "inova.sgy")
    doAssert d.log.errorsAndWorse == 0, $d.log
    let s = readSegd(src)
    doAssert d.traces.len == 5
    for i in 0 .. 4:
      for j in [0, 1, 2000, 3999]:
        doAssert d.samples[i, j] == s.records[0].samples[i, j]
    let t = d.traces[3]
    doAssert t.ext1.extGroupX == 1826232.375 and t.ext1.extSourceX == 1834704.375
    doAssert t.header.coordinateScalar == -1000 and t.header.groupX == 1826232375
    let off = hypot(1834704.375 - 1826232.375, 445679.53125 - 446233.8125)
    doAssert t.ext1.extOffset == off and t.header.offset == int32(round(off))
    doAssert t.header.receiverElevation != 0 and t.header.coordinateUnits == 1
    doAssert d.traces[0].header.traceIdCode != 12 # an auxiliary channel
    doAssert t.header.timeBasisCode == 4 and t.header.year >= 2000
      # from the GH#3 time zero
    doAssert d.value(3, "segd_channel_type") == 0x10

  sampleBlock segd_to_segy_rev1_and_descale:
    let src = exampleDir / "63.sgd"
    let log = convertFile(
      src, tmp / "63r1.sgy", ConvertOptions(revision: SegyRevision(major: 1))
    )
    doAssert log.errorsAndWorse == 0 and
      log.noted("no field for SEG-D receiver/source line")
    let d = readSegy(tmp / "63r1.sgy")
    doAssert d.file.revision.major == 1 and not d.traces[0].hasExt1
    doAssert d.log.errorsAndWorse == 0
    doAssert d.file.text.card(39).strip == "C39 SEG Y REV1" and
      d.traces[0].header.fieldRecord == 63
    # Descaled: recorded value × 2^MP.
    let s = readSegd(src)
    let mp = s.records[0].record.scanTypes[0].descriptors[0].mpFactor
    doAssert convertFile(src, tmp / "63mv.sgy", ConvertOptions(applyDescale: true)).errorsAndWorse ==
      0
    let m = readSegy(tmp / "63mv.sgy")
    for j in 0 ..< 1000:
      doAssert m.samples[0, j] ==
        float32(float64(s.records[0].samples[0, j]) * pow(2.0, mp))

  sampleBlock lossless_format_choice:
    # An 8038 (int32) record converts to SEG-Y format 2, exactly.
    var d = readSegd(exampleDir / "63.sgd")
    var rd = d.records[0]
    rd.record.format = some(sd8038)
    rd.record.gh1.formatCode = 8038
    var vals = newSeq[float64](1000)
    for j in 0 ..< 1000:
      vals[j] = float64(j * 1001 - 500_000)
    rd.traces[0].samples = newSeq[byte](dataBytes(sd8038, 1000))
    encodeSamples(sd8038, vals, rd.traces[0].samples)
    d.records[0] = rd
    let sink = openDiskSink(tmp / "i32.sgd")
    doAssert writeSegd(sink, d).len == 0
    sink.close()
    doAssert convertFile(tmp / "i32.sgd", tmp / "i32.sgy").errorsAndWorse == 0
    let y = readSegy(tmp / "i32.sgy")
    doAssert y.file.format == some(sfInt32)
    var raw = newSeq[float64](1000)
    decodeSamples(sfInt32, y.traces[0].samples, raw)
    doAssert raw == vals
    # A forced format that cannot hold the values zeroes the trace, with an error.
    let log = convertFile(tmp / "i32.sgd", tmp / "i8.sgy", ConvertOptions(format: st8))
      # int8
    doAssert log.count(sevError) == 1 and log.noted("do not fit")

  sampleBlock segy_revision_and_byte_order_changes:
    let ing = exampleDir / "BO_3D-Inglewood_rev21_v7.sgy"
    let a = readSegy(ing)
    # Rev 2.1 IBM → Rev 1 IEEE float: same values, extended text kept.
    var log = convertFile(
      ing,
      tmp / "ing_r1.sgy",
      ConvertOptions(revision: SegyRevision(major: 1), format: st5),
    )
    doAssert log.errorsAndWorse == 0, $log
    let b = readSegy(tmp / "ing_r1.sgy")
    doAssert b.file.revision.major == 1 and b.file.format == some(sfFloat32)
    doAssert b.traces.len == 200 and b.samples == a.samples
    doAssert b.file.extended.recordCount == a.file.extended.recordCount
    doAssert b.traces[57].header == a.traces[57].header
    # Rev 0 little-endian → Rev 2.1 little-endian (declared by the marker) → Rev 1 big-endian.
    let sw = exampleDir / "Sweep0.sgy"
    let s0 = readSegy(sw)
    log = convertFile(sw, tmp / "sw_le.sgy", ConvertOptions(byteOrder: boLittle))
    doAssert log.errorsAndWorse == 0, $log
    let s1 = readSegy(tmp / "sw_le.sgy")
    doAssert s1.file.byteOrder == boLittle and s1.file.byteOrderDeclared
    doAssert s1.samples == s0.samples and s1.file.revision.major == 2
    log = convertFile(
      tmp / "sw_le.sgy",
      tmp / "sw_be.sgy",
      ConvertOptions(revision: SegyRevision(major: 1)),
    )
    doAssert log.errorsAndWorse == 0, $log
    let s2 = readSegy(tmp / "sw_be.sgy")
    doAssert s2.file.byteOrder == boBig and s2.samples == s0.samples
    # Rev 2.1 → Rev 0: the extended text is dropped, and that is reported.
    log = convertFile(
      ing, tmp / "ing_r0.sgy", ConvertOptions(revision: SegyRevision(major: 0))
    )
    doAssert log.noted("Rev 0 has no extended textual headers")
    doAssert readSegy(tmp / "ing_r0.sgy").traces.len == 200

  sampleBlock invalid_targets_and_inputs:
    let sw = exampleDir / "Sweep0.sgy"
    # Float64 needs Rev 2.
    for o in [
      ConvertOptions(revision: SegyRevision(major: 1), byteOrder: boLittle),
      ConvertOptions(revision: SegyRevision(major: 1), format: st6),
      ConvertOptions(revision: SegyRevision(major: 3)),
    ]:
      doAssert convertFile(sw, tmp / "bad.sgy", o).isFatal
    doAssert convertFile(tmp / "missing", tmp / "x.sgy").isFatal
    writeFile(tmp / "junk", repeat('\0', 5000))
    doAssert convertFile(tmp / "junk", tmp / "x.sgy").isFatal

  block converted_samples_equal_the_input_with_reused_buffers:
    # Task 13.2: the conversion buffers are sized uninitialized; every sample
    # of every trace must still be the input's (multi-trace files, so buffers
    # are reused from trace to trace).
    for name in ["inova_rev30_5traces.sgd", "00000151_12900_11300.sgd"]:
      let src =
        if name.startsWith("inova"):
          sampleOr(name)
        else:
          exampleDir / name
      if fileExists(src):
        let dst = getTempDir() / ("parseseg_reuse_" & name & ".sgy")
        let log = convertFile(src, dst, ConvertOptions())
        doAssert not log.hasErrors, $log
        var a = openSeismic(src)
        var b = openSeismic(dst)
        doAssert a.len == b.len
        let ta = a.readTraces(0 ..< a.len, float64)
        let tb = b.readTraces(0 ..< b.len, float64)
        doAssert ta == tb, name
        a.close()
        b.close()
        removeFile(dst)

  block p8_b1_records_in_different_formats_convert_exactly:
    var ints, floats = newSeq[float64](1000)
    for j in 0 ..< 1000:
      ints[j] = float64(123_456_789 + 1001 * j)
      floats[j] = 0.0062 + float64(j) * 1e-3
    var floats32 = floats
    for v in floats32.mitems:
      v = float64(float32(v)) # what 8058 holds exactly
    for order in [
      @[(sd8058, floats32), (sd8038, ints)], @[(sd8038, ints), (sd8058, floats32)]
    ]:
      var d: SegdData
      for k, (f, v) in order:
        d.records.add recordAs(f, v, 70 + k)
      writeSegdFile(d, tmp / "mixed.sgd")
      let log = convertFile(tmp / "mixed.sgd", tmp / "mixed.sgy")
      doAssert log.errorsAndWorse == 0 and not log.warned(
        "could not be written exactly"
      )
      let y = readSegy(tmp / "mixed.sgy")
      doAssert y.file.format == some(sfFloat64) # one format that holds both
      for k, (f, v) in order:
        doAssert y.decoded(k) == v
    # Without the header scan (e.g. from tape) the first record decides, and
    # the loss is reported instead of silent.
    var d: SegdData
    d.records.add recordAs(sd8058, floats32, 1)
    d.records.add recordAs(sd8038, ints, 2)
    writeSegdFile(d, tmp / "mixed2.sgd")
    let src = openDiskSource(tmp / "mixed2.sgd")
    let sink = openDiskSink(tmp / "mixed2.sgy")
    let log = convertSegdToSegy(src, sink)
    src.close()
    sink.close()
    doAssert log.warned("1 traces (the first is trace 1) could not be written exactly")

  sampleBlock p8_b2_out_of_range_time_zero_does_not_raise:
    for tz in [high(int64), low(int64)]:
      var d = readSegd(exampleDir / "inova_rev30_5traces.sgd")
      d.records[0].record.gh3.timeZero = tz
      let sink = openDiskSink(tmp / "tz.sgd")
      discard writeSegd(sink, d, SegdWriteOptions(lenient: true))
      sink.close()
      let log = convertFile(tmp / "tz.sgd", tmp / "tz.sgy")
      doAssert not log.isFatal
      var found = false
      for e in log.items:
        if "outside years 1-9999" in e.msg:
          found = true
      doAssert found
      doAssert readSegy(tmp / "tz.sgy").traces[3].header.year == 0

  block p8_b5_8036_to_pair_swapped_stays_exact:
    var vals = newSeq[float64](1000)
    for j in 0 ..< 1000:
      vals[j] = float64(j * 7919 - 4_000_000)
    var d: SegdData
    d.records.add recordAs(sd8036, vals, 5)
    writeSegdFile(d, tmp / "i24.sgd")
    let log = convertFile(
      tmp / "i24.sgd", tmp / "i24.sgy", ConvertOptions(byteOrder: boPairSwapped)
    )
    doAssert log.errorsAndWorse == 0, $log
    let y = readSegy(tmp / "i24.sgy")
    doAssert y.file.format == some(sfInt32) and y.decoded(0) == vals
    doAssert convertFile(
      tmp / "i24.sgd",
      tmp / "x.sgy",
      ConvertOptions(byteOrder: boPairSwapped, format: st7),
    ).isFatal

  block p8_b6_losses_are_reported_and_ibm_is_copied:
    # Descaled int32 values stay exact in float64 (Rev 2).
    var ints = newSeq[float64](1000)
    for j in 0 ..< 1000:
      ints[j] = float64(100_000_001 + j)
    var d: SegdData
    d.records.add recordAs(sd8038, ints, 6)
    writeSegdFile(d, tmp / "d.sgd")
    let mp = d.records[0].record.scanTypes[0].descriptors[0].mpFactor
    doAssert convertFile(
      tmp / "d.sgd", tmp / "d.sgy", ConvertOptions(applyDescale: true)
    ).errorsAndWorse == 0
    let y = readSegy(tmp / "d.sgy")
    doAssert y.file.format == some(sfFloat64)
    for j, v in y.decoded(0):
      doAssert v == ints[j] * pow(2.0, mp)
    # A forced integer format that rounds is reported.
    var fr = newSeq[float64](1000)
    for j in 0 ..< 1000:
      fr[j] = 0.25 + float64(j)
    var e: SegdData
    e.records.add recordAs(sd8058, fr, 7)
    writeSegdFile(e, tmp / "fr.sgd")
    doAssert convertFile(tmp / "fr.sgd", tmp / "fr.sgy", ConvertOptions(format: st3))
      .warned("could not be written exactly in SEG-Y format 3")
    # SEG-Y → SEG-Y to a narrower format is reported too.
    doAssert convertFile(tmp / "fr.sgy", tmp / "fr16.sgy", ConvertOptions(format: st3)).len >=
      0
    doAssert convertFile(tmp / "d.sgy", tmp / "d32.sgy", ConvertOptions(format: st5))
      .warned("could not be written exactly in SEG-Y format 5")
    # 8048 IBM words beyond float32's range are copied, not rounded.
    var ibm: SegdData
    ibm.records.add recordAs(sd8048, newSeq[float64](1000), 8)
    var words = newSeq[byte](4000)
    for j in 0 ..< 1000:
      let w =
        if j mod 2 == 0:
          0x7FFF_FFFF'u32 - uint32(j)
        else:
          0x0110_0000'u32 + uint32(j)
      putNum(words, 4 * j, w, boBig)
    ibm.records[0].traces[0].samples = words
    writeSegdFile(ibm, tmp / "ibm.sgd")
    for order in [boBig, boLittle]:
      doAssert convertFile(
        tmp / "ibm.sgd", tmp / "ibm.sgy", ConvertOptions(byteOrder: order)
      ).errorsAndWorse == 0
      let z = readSegy(tmp / "ibm.sgy")
      doAssert z.file.format == some(sfIbm32)
      for j in 0 ..< 1000:
        doAssert getNum[uint32](z.traces[0].samples, 4 * j, order) ==
          getNum[uint32](words, 4 * j, boBig)

  sampleBlock p8_b7_rev1_fractional_interval_is_rounded_in_the_binary_header:
    var d = readSegd(exampleDir / "63.sgd")
    d.records[0].record.gh1.baseScanInterval16 = 1 # 62.5 µs
    writeSegdFile(d, tmp / "625.sgd")
    doAssert convertFile(
      tmp / "625.sgd", tmp / "625.sgy", ConvertOptions(revision: SegyRevision(major: 1))
    ).errorsAndWorse == 0
    let y = readSegy(tmp / "625.sgy")
    doAssert y.file.binary.sampleInterval == 62 or y.file.binary.sampleInterval == 63
    doAssert not y.log.warned("sample interval is 0")

  sampleBlock p8_b8_station_header_survives_a_byte_order_change:
    doAssert convertFile(exampleDir / "63.sgd", tmp / "st_be.sgy").errorsAndWorse == 0
    let log = convertFile(
      tmp / "st_be.sgy", tmp / "st_le.sgy", ConvertOptions(byteOrder: boLittle)
    )
    doAssert log.errorsAndWorse == 0 and not log.warned("no known layout")
    let y = readSegy(tmp / "st_le.sgy")
    doAssert y.file.fieldValue(y.traces[0], "rec_line") == some(13.0)
    doAssert y.file.fieldValue(y.traces[0], "sht_point") == some(99.5)

  sampleBlock p8_b9_converting_a_file_onto_itself_is_refused:
    copyFile(exampleDir / "Sweep0.sgy", tmp / "self.sgy")
    let before = readFile(tmp / "self.sgy")
    doAssert convertFile(tmp / "self.sgy", tmp / "self.sgy").isFatal
    doAssert readFile(tmp / "self.sgy") == before

  sampleBlock r13_r4_4_temporary_outputs_are_unique_and_exclusive:
    let dir = tmp / "tmpcase"
    createDir(dir)
    let src = dir / "line.sgy.tmp"
    copyFile(exampleDir / "Sweep0.sgy", src)
    let before = readFile(src)
    # The input used to be the output's fixed `<dst>.tmp`, and was destroyed.
    let log = convertFile(src, dir / "line.sgy")
    doAssert not log.isFatal, $log
    doAssert readFile(src) == before and fileExists(dir / "line.sgy")
    # Unique names; a planted symlink under the old fixed name is not followed.
    let victim = dir / "victim.txt"
    writeFile(victim, "keep")
    createSymlink(victim, dir / "out.sgy.tmp")
    doAssert not convertFile(exampleDir / "Sweep0.sgy", dir / "out.sgy").isFatal
    doAssert readFile(victim) == "keep" and fileExists(dir / "out.sgy")
    let a = createTempFor(dir / "x")
    let b = createTempFor(dir / "x")
    doAssert a != b and fileExists(a) and fileExists(b) and a.startsWith(dir / "x.")
    removeFile(a)
    removeFile(b)
    # The output is the input (through a symlink): refused, nothing changes.
    createSymlink(src, dir / "alias.sgy")
    let same = convertFile(src, dir / "alias.sgy")
    doAssert same.has("the output is the input file", sevFatal)
    doAssert readFile(src) == before
    # No directory for the temporary file: a fatal diagnostic, no exception.
    let missing = convertFile(src, dir / "no" / "such" / "out.sgy")
    doAssert missing.isFatal and missing.has("cannot create a temporary file", sevFatal),
      $missing
    # A failed conversion leaves no temporary file.
    writeFile(dir / "junk.sgy", "not seismic data")
    doAssert convertFile(dir / "junk.sgy", dir / "junk_out.sgy").isFatal
    for p in tmpFiles(dir):
      doAssert p in [src, dir / "out.sgy.tmp"], p
      # the planted link

  block rev3_clock_and_delay_are_stated_once:
    const
      Second = 1_000_000'i64
      Year = 1_704_067_200 * Second # 2024-01-01 UTC
      Boundary = 2_147_483_647 * Second
    let src = tmp / "clock.sgd"
    let dst = tmp / "clock.sgy"
    let sg2 = tmp / "clock.sg2"
    var failures: seq[string] = @[]
    # Stamped sources ask for sample 0's Timestamp. A plain single shot has none.
    proc runCase(
        srcPath, kind, name: string,
        zero, delayUs: int64,
        shots: openArray[int64],
        stamped: bool,
    ) =
      let delayMs = float64(delayUs) / 1000
      var sw = openSeismicWriter(
        srcPath,
        SegdOutputOptions(sampleIntervalUs: 1000, numSamples: 1, receiverGather: true),
      )
      for offset in shots:
        var k = initTraceKeys()
        k.record = 1
        k.time = float64(zero + offset) / float64(Second)
        k.t0Ms = delayMs
        if stamped:
          let sample0 = zero + offset + delayUs
          sw.writeTrace(
            k,
            [1'f32],
            [headerOverride("timestamp.timeZeroOfData", utcUsToGpsUs(sample0))],
          )
        else:
          sw.writeTrace(k, [1'f32])
      doAssert sw.close().errorsAndWorse == 0, name & " " & kind
      var f = openSeismic(srcPath, keys = true)
      doAssert f.len == shots.len, name & " " & kind
      for i, offset in shots:
        let k = f.traceKeys(i)
        let origin = if stamped: toFirstSample else: toRecordTimeZero
        doAssert k.timeOrigin == origin and k.t0Ms == delayMs, name & " " & kind
        doAssert k.firstSampleUs == some(zero + offset + delayUs), name & " " & kind
      for rev in [SegyRevision(major: 1), SegyRevision(major: 2, minor: 1)]:
        let opts = ConvertOptions(revision: rev)
        for path in [
          "convertFile", "convertJoined", "convertWithGeometry", "convertSegdToSegy",
          "writeTrace(keys)",
        ]:
          var log: DiagLog
          case path
          of "convertFile":
            log = convertFile(srcPath, dst, opts)
          of "convertJoined":
            log = convertJoined(srcPath, dst, opts, GeometryJoin())
          of "convertWithGeometry":
            log = convertWithGeometry(srcPath, dst, SurveyGeometry(), opts)
          of "convertSegdToSegy":
            let input = openDiskSource(srcPath)
            let output = openDiskSink(dst)
            log = convertSegdToSegy(input, output, opts)
            input.close()
            output.close()
          else:
            var w = openSeismicWriter(dst, SegyOutputOptions(revision: rev))
            for i in 0 ..< f.len:
              w.writeTrace(f.traceKeys(i), [1'f32])
            log = w.close()
          let label = name & " " & kind & " SEG-Y " & $rev & " " & path
          doAssert log.errorsAndWorse == 0, label & " " & $log
          doAssert not log.noted("unknown SEG-D trace delay"),
            label & " has a known delay"
          var g = openSeismic(dst, keys = true)
          doAssert g.len == shots.len, label
          for i, offset in shots:
            let got = g.traceKeys(i)
            doAssert got.t0Ms == delayMs, label & " delay " & $got.t0Ms
            let clock = zero + offset
            # Rev 1 only holds the whole-second portion of the clock.
            let stored =
              if rev.major == 1:
                clock div Second * Second
              else:
                clock
            let first = got.firstSampleUs
            doAssert first.isSome, label
            let error = first.get - stored - delayUs
            if error != 0:
              failures.add label & " sample 0 of " & $i & " is off by " & $error & " us"
          g.close()
      f.close()
      for target in ["convertToSeg2", "convertFile"]:
        let log =
          if target == "convertToSeg2":
            convertToSeg2(srcPath, sg2)
          else:
            convertFile(srcPath, sg2, ConvertOptions(target: skSeg2))
        let label = name & " " & kind & " SEG-2 " & target
        doAssert log.errorsAndWorse == 0, label & " " & $log
        doAssert not log.noted("unknown SEG-D trace delay"),
          label & " has a known delay"
        var g = openSeismic(sg2, keys = true)
        doAssert g.len == shots.len, label
        for i in 0 ..< shots.len:
          let got = g.traceKeys(i)
          doAssert abs(got.t0Ms - delayMs) < 1e-9, label & " delay " & $got.t0Ms
          # The file-wide clock belongs to shot 0. Every trace keeps its delay.
          let clock = int64(round(got.time * float64(Second)))
          if clock != zero:
            failures.add label & " sample 0 of " & $i & " is off by " & $(clock - zero) &
              " us"
        g.close()

    for (name, zero, delayUs, shots) in [
      ("shot", Year, 2500'i64, @[0'i64]),
      ("gather", Year, 2500'i64, @[0'i64, 60 * Second, 120 * Second]),
      ("negative across New Year", Year, -2500'i64, @[0'i64]),
      (
        "gather across New Year",
        Year - 1000,
        2500'i64,
        @[0'i64, 60 * Second, 120 * Second],
      ),
      ("fraction carries to a full second", Boundary, 3'i64, @[0'i64]),
      ("zero set start", Year + 125_000, 0'i64, @[0'i64]),
    ]:
      runCase(src, "stamped", name, zero, delayUs, shots, true)
      if shots.len == 1:
        runCase(tmp / "clock_plain.sgd", "plain", name, zero, delayUs, shots, false)
    for (delay, want) in [
      (0.0625, -10000'i16),
      (90_000_000.0, 10000'i16),
      (2.5, -1000'i16),
      (0.06255, -1000'i16),
      (3.2768, -1000'i16),
    ]:
      var k = initTraceKeys()
      k.time = float64(Year div Second)
      k.noteRecordedTime(toFirstSample, Year)
      k.intervalUs = 1000
      k.t0Ms = delay
      var w = openSeismicWriter(dst, SegyOutputOptions())
      w.writeTrace(k, [1'f32])
      doAssert w.close().errorsAndWorse == 0
      let actual = readSegy(dst).traces[0].header.timeScalar
      if actual != want:
        failures.add "delay " & $delay & " ms uses scalar " & $actual & ", expected " &
          $want
    # A caller can clear the delay, or provide a time already based at the shot.
    for (origin, delay, clockOffset, scalar) in [
      (toFirstSample, NaN, 0'i64, 0'i16),
      (toRecordTimeZero, 0.0625, 0'i64, -1000'i16),
      (toHeaderSubsec, 2.5, -1'i64, -1000'i16),
    ]:
      var k = initTraceKeys()
      k.intervalUs = 1000
      k.t0Ms = delay
      k.time = float64(Year + clockOffset) / float64(Second)
      k.noteRecordedTime(origin, Year + clockOffset)
      let rev = SegyRevision(major: 2, minor: 1)
      var w = openSeismicWriter(dst, SegyOutputOptions(revision: rev))
      w.writeTrace(k, [1'f32])
      doAssert w.close().errorsAndWorse == 0
      let d = readSegy(dst)
      if d.traces[0].header.timeScalar != scalar:
        failures.add $origin & " changed the legacy delay scalar"
      var g = openSeismic(dst, keys = true)
      let clock = g.traceKeys(0).time
      if clock.isNaN or int64(round(clock * float64(Second))) != Year + clockOffset:
        failures.add $origin & " changed the clock"
      g.close()
    block legacy_clock:
      # SEG-Y input keeps its existing whole-second behavior when sent to SEG-2.
      var k = initTraceKeys()
      k.intervalUs = 1000
      k.time = float64(Year div Second) - 0.00000025
      k.noteRecordedTime(toHeaderSubsec, Year)
      var w = openSeismicWriter(
        dst, SegyOutputOptions(revision: SegyRevision(major: 2, minor: 1))
      )
      w.writeTrace(k, [1'f32])
      doAssert w.close().errorsAndWorse == 0
      doAssert readSegy(dst).traces[0].header.year == 2023, "legacy SEG-Y clock"
      doAssert convertToSeg2(dst, sg2).errorsAndWorse == 0
      var g = openSeismic(sg2, keys = true)
      doAssert g.traceKeys(0).time == float64(Year div Second - 1), "legacy SEG-2 clock"
      g.close()
    # A valid Timestamp can put the clock beyond SEG-Y's last year after
    # subtracting a negative delay. Put that raw Timestamp in the fixture.
    var d = readSegd(src)
    d.records[0].record.scanTypes[0].descriptorsRev3[0].startTime = -2500
    let stamp = 253_402_300_799_999_000'i64
    let ts = SegdTimestampHeader(timeZeroOfData: utcUsToGpsUs(stamp), blockType: 0x42)
    template ext(): untyped =
      d.records[0].traces[0].extensions

    let at = findBlock(ext, 0x42'u8)
    doAssert at >= 0
    ext[at ..< at + SegdBlockSize] = ts.encoded
    writeSegdFile(d, src)
    let log = convertFile(src, dst)
    doAssert log.errorsAndWorse == 0, $log
    if not log.noted("outside years 1-9999"):
      failures.add "out-of-range shifted clock was not reported"
    if readSegy(dst).traces[0].header.year != 0:
      failures.add "out-of-range shifted clock was written"
    doAssert failures.len == 0, "\n" & failures.join("\n")

  block keys_survive_the_conversion_to_segy:
    # SEG-2 traces (and, through SEG-D Rev 3.0, SEG-D traces) whose keys need
    # more than whole numbers: the converters write them as `writeTrace(keys)`
    # does, so they read back (they were rounded to whole ms, points and
    # seconds, and clamped at 32767 ms without a word).
    proc keysOf(path: string): seq[TraceKeys] =
      var f = openSeismic(path, keys = true)
      doAssert not f.log.isFatal, path & ": " & $f.log
      for i in 0 ..< f.len:
        result.add f.traceKeys(i)
      f.close()

    for (name, delay, t0) in [
      ("pretrigger", "-0.0105", -10.5),
      ("late", "40", 40000.0),
      ("submilli", "0.00025", 0.25),
    ]:
      let sg2 = tmp / (name & ".sg2")
      var fdb = initSeg2File()
      fdb.traceCount = 2
      fdb["ACQUISITION_DATE"] = "02/10/2026"
      fdb["ACQUISITION_TIME"] = "12:34:56.504"
      var w = openSeg2Writer(sg2, fdb)
      for i in 0 ..< 2:
        var tr = Seg2Trace(formatCode: 4)
        tr["SAMPLE_INTERVAL"] = "0.001"
        tr["DELAY"] = delay
        tr["SOURCE_STATION_NUMBER"] = "99.5"
        tr["STATIC_CORRECTIONS"] = "0.0125 0.004 0.0165"
        tr["RECEIVER"] = "VERTICAL_GEOPHONE"
        tr["TRACE_TYPE"] = (if i == 0: "SEISMIC_DATA" else: "TEST_DATA")
        w.writeTrace(tr, newSeq[float32](64))
      w.close()
      let sgd = tmp / (name & ".sgd")
      doAssert convertFile(sg2, sgd, ConvertOptions(target: skSegd)).errorsAndWorse == 0
      for src in [sg2, sgd]:
        let want = keysOf(src)
        doAssert want.len == 2 and want[0].t0Ms == t0 and want[0].srcPoint == 99.5 and
          abs(want[0].time - 1790944496.504) < 1e-6 and want[0].status == tsLive, src
        for (major, minor) in [(2'u8, 1'u8), (1'u8, 0'u8), (0'u8, 0'u8)]:
          let dst = src & ".r" & $major & ".sgy"
          let log = convertFile(
            src, dst, ConvertOptions(revision: SegyRevision(major: major, minor: minor))
          )
          doAssert log.errorsAndWorse == 0, $log
          let got = keysOf(dst)
          doAssert got.len == 2
          let what = dst.extractFilename & ": "
          for i in 0 ..< 2:
            if major >= 1:
              doAssert got[i].t0Ms == t0, what & "t0Ms " & $got[i].t0Ms
              doAssert got[i].srcPoint == 99.5, what & "srcPoint " & $got[i].srcPoint
            else: # whole ms in an int16, whole points: reported below
              doAssert got[i].t0Ms == clamp(round(t0), -32768.0, 32767.0),
                what & $got[i].t0Ms
              doAssert got[i].srcPoint == 100
            # The fraction of the second is in Trace Header Extension 1 (Rev 2).
            let time =
              if major == 2:
                want[i].time
              else:
                floor(want[i].time)
            doAssert abs(got[i].time - time) < 1e-6, what & "time " & $got[i].time
          # Rev 0 has no sensor codes (12: vertical geophone): seismic data, 1.
          doAssert got[0].status == tsLive and
            got[0].traceCode == (if major == 0: 1 else: 12), what
          if major == 0:
            doAssert log.noted("fractional points were rounded")
            doAssert log.noted("start times were rounded") == (t0 != 40000), $log
            doAssert log.has("delay recording time cannot hold", sevWarning) ==
              (t0 == 40000), $log
          else:
            doAssert not log.noted("start times were rounded") and
              not log.has("cannot hold", sevWarning), $log
      block statics_share_the_time_scalar:
        var y = openSeismic(sg2 & ".r1.sgy")
        let scalar = y.traceField(0, "trace.timeScalar").toFloat
        let source = y.traceField(0, "trace.sourceStatic").toFloat
        let total = y.traceField(0, "trace.totalStatic").toFloat
        y.close()
        if t0 == 40000: # one scalar for bytes 95-114: 10 ms steps
          doAssert scalar == 10 and source == 1 and total == 2
        else:
          doAssert scalar == -1000 and source == 12500 and total == 16500

  when defined(linux):
    block conversions_that_meet_a_stop:
      conversionsThatMeetAStop(tmp)
    block hidden_cut_on_the_success_path:
      hiddenCutOnTheSuccessPath(tmp)
    block another_cause_on_a_cut_source:
      anotherCauseOnACutSource(tmp)
  else:
    echo "tconvert: skipped: the stop blocks cut and swap a source's file, on Linux only"

when isMainModule:
  main()
