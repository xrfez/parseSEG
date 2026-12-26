## A geometry write whose output stops while its pages are flushed (a mapped
## read that fails inside the flush, which still returns) is not kept:
## `copyWithGeometry` and `convertWithGeometry` ask the stop after the flush,
## say that a read failed and leave the destination as it was. The stop is
## recorded by a hook at the end of the flush (`afterFlush`), so the flush
## itself succeeds and only the check after it can refuse.
## Seen failing with the check after `f.flush()` taken out of `writeInPlace`:
## "the output was kept: @[... geometry written ...]".
##
## Separate binary: needs -d:parseSegFlushHook (tgeomflush.nims), which no combined build has.

# test-separate: needs -d:parseSegFlushHook from tgeomflush.nims

import std/[assertions, options, os, strutils]

import parseSEG
import parseSEG/io/memsource
import parseSEG/private/mapguard

import ./utils/testutils

var stopped = 0

proc failOnce(g: MapGuard) {.nimcall, gcsafe, raises: [].} =
  # The first flush only: the read of the output fails as it ends.
  afterFlush = nil
  inc stopped
  g.noteFailedView()

proc rec(first: char, fields: openArray[(int, string)]): string =
  result = repeat(' ', 80)
  result[0] = first
  for (c, t) in fields:
    result[c - 1 ..< c - 1 + t.len] = t

proc point(kind: char, line, point, e, n, z: string): string =
  ## An SPS 2.1 R or S record.
  rec(
    kind,
    [
      (2, line.align(10)),
      (12, point.align(10)),
      (24, "1G1"),
      (47, e.align(9)),
      (56, n.align(10)),
      (66, z.align(6)),
      (72, " 18213250"),
    ],
  )

proc relation(
    record: int, srcLine, srcPoint: string, toCh: int, rcvLine, fromR, toR: string
): string =
  ## An SPS 2.1 X record: channels 1..`toCh` of `record`.
  rec(
    'X',
    [
      (2, "T1"),
      (8, align($record, 8)),
      (16, "1"),
      (17, "1"),
      (18, srcLine.align(10)),
      (28, srcPoint.align(10)),
      (38, "1"),
      (39, align("1", 5)),
      (44, align($toCh, 5)),
      (49, "1"),
      (50, rcvLine.align(10)),
      (60, fromR.align(10)),
      (70, toR.align(10)),
      (80, "1"),
    ],
  )

proc segyFile(path: string) =
  ## A small SEG-Y file: field record 10, channels 1..4, no coordinates.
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
    samplesPerTrace: 10,
    sampleInterval: 1000,
    measurementSystem: 1,
  )
  let sink = openDiskSink(path)
  var w = openSegyWriter(sink, f, initSegyWriteOptions(f, lenient = true))
  for i in 0 ..< 4:
    var t = SegyTrace(numSamples: 10, sampleInterval: 1000, samples: newSeq[byte](40))
    t.header = SegyTraceHeader(
      fieldRecord: 10,
      traceNumberInField: int32(i + 1),
      numSamples: 10,
      sampleInterval: 1000,
    )
    w.writeTrace(t)
  w.close()
  sink.close()

proc main*() =
  let tmp = scratchDir("parseseg_tgeomflush")
  let path = tmp / "line.sgy"
  segyFile(path)
  let spsPath = tmp / "line.sps"
  writeFile(
    spsPath,
    [
      "H00 SPS format version number   SPS 2.1;",
      point('S', "20", "205", "500000.5", "6000400.0", "10.0"),
      point('R', "10", "101", "500100.0", "6000000.0", "12.5"),
      point('R', "10", "102", "500125.0", "6000000.0", "12.6"),
      point('R', "10", "103", "500150.0", "6000000.0", "12.7"),
      point('R', "10", "104", "500175.0", "6000000.0", "12.8"),
      relation(10, "20", "205", 4, "10", "101", "104"),
    ].join("\n") & "\n",
  )
  var g = initSurveyGeometry()
  g.addSps(spsPath)
  doAssert not g.log.hasErrors, $g.log
  for conv in [false, true]:
    # Without the hook the write lands: the survey does change the file.
    let plain = tmp / ("plain_" & $conv & ".sgy")
    let ok =
      if conv:
        convertWithGeometry(path, plain, g)
      else:
        copyWithGeometry(path, plain, g).log
    doAssert ok.has("geometry written", sevInfo) and fileExists(plain), $ok
    let dst = tmp / ("out_" & $conv & ".sgy")
    stopped = 0
    afterFlush = failOnce
    var changes = GeometryChanges()
    var log: DiagLog
    if conv:
      log = convertWithGeometry(path, dst, g)
    else:
      let r = copyWithGeometry(path, dst, g)
      changes = r.changes
      log = r.log
    afterFlush = nil
    doAssert stopped == 1, "the output was not flushed once: " & $stopped
    doAssert not log.has("geometry written", sevInfo), "the output was kept: " & $log
    doAssert log.has("a read failed while it was written", sevFatal), $log
    doAssert changes.traces == 0, $changes
    doAssert not fileExists(dst), "the output is in place"
    for t in walkFiles(dst & ".*"):
      doAssert false, "left: " & t

when isMainModule:
  main()
