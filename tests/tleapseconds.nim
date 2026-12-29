## Leap-second table as a .nif file a caller can replace.
## Windows compile regression reproduced by restoring assignments to stdout and stderr.
## CLI capture collision reproduced by restoring the leap-cli-out.txt basename.
## Invalid descriptor regression reproduced by removing the assertion in checkedDescriptor.
## With retention removed, leak checking can find a replaced copy that lost its last root.
## Freeing the shipped table on first replacement breaks later default-table reads.

import std/[assertions, atomics, options, os, strutils, tempfiles, typedthreads]

import parseSEG
import parseSEG/cli
import parseSEG/common/years

when defined(windows):
  proc dup(fd: cint): cint {.importc: "_dup", cdecl, header: "<io.h>".}
  proc dup2(src, dest: cint): cint {.importc: "_dup2", cdecl, header: "<io.h>".}
  proc close(fd: cint): cint {.importc: "_close", cdecl, header: "<io.h>".}
else:
  from std/posix import close, dup, dup2

proc checkedDescriptor(fd: cint): cint =
  doAssert fd >= 0, "could not duplicate a CLI output descriptor"
  fd

proc replaceDescriptor(stream: File, fd: cint) =
  stream.flushFile()
  discard checkedDescriptor(dup2(fd, cint getFileHandle(stream)))

const oldDays = [
  (1972, 6, 30),
  (1972, 12, 31),
  (1973, 12, 31),
  (1974, 12, 31),
  (1975, 12, 31),
  (1976, 12, 31),
  (1977, 12, 31),
  (1978, 12, 31),
  (1979, 12, 31),
  (1981, 6, 30),
  (1982, 6, 30),
  (1983, 6, 30),
  (1985, 6, 30),
  (1987, 12, 31),
  (1989, 12, 31),
  (1990, 12, 31),
  (1992, 6, 30),
  (1993, 6, 30),
  (1994, 6, 30),
  (1995, 12, 31),
  (1997, 6, 30),
  (1998, 12, 31),
  (2005, 12, 31),
  (2008, 12, 31),
  (2012, 6, 30),
  (2015, 6, 30),
  (2016, 12, 31),
]

proc startOf(y, m, d: int): tuple[y, m, d: int] =
  if (m, d) == (6, 30):
    (y, 7, 1)
  else:
    (y + 1, 1, 1)

proc nif(entries: openArray[(int, int, int, int)], checked = (2016, 12, 31)): string =
  result =
    "(leapSeconds (version 1) (checkedTo " & $checked[0] & " " & $checked[1] & " " &
    $checked[2] & ")"
  for (y, m, d, off) in entries:
    result.add " (leap (date " & $y & " " & $m & " " & $d & ") (gpsMinusUtc " & $off &
      "))"
  result.add ")"

proc mentions(problems: seq[string], needle: string): bool =
  for p in problems:
    if p.find(needle) >= 0:
      return true

const MaxProbe = (1 shl 20) + 1

var sawLong, sawShort, readerStarted: Atomic[int]
var readerStop: Atomic[bool]

proc reader() {.thread.} =
  let boundary = daysFromCivil(2018, 1, 1) * 86400 * 1_000_000
  readerStarted.store(1, moRelease)
  while not readerStop.load(moAcquire):
    let t = currentLeapTable()
    if t.entries.len == 28 and t.entries[^1].gpsMinusUtc == 18:
      sawShort.store(1, moRelease)
    elif t.entries.len == 29 and t.entries[^1].gpsMinusUtc == 19 and
        t.entries[^1].year == 2018:
      sawLong.store(1, moRelease)
    else:
      doAssert false, "torn leap table: " & $t.entries.len
    doAssert t.checkedTo == LeapDate(year: 2026, month: 6, day: 30)
    doAssert leapKnownAt(boundary)
    doAssert utcMinusGps(boundary) in [-18, -19]

proc main*() =
  defer:
    useLeapTable(defaultLeapTable())
  doAssert not declared(leapOffsetAt)

  block default_equals_the_old_table:
    let root = currentSourcePath().parentDir.parentDir
    let fromFile =
      parseLeapTable(readFile(root / "src" / "parseSEG" / "common" / "leapseconds.nif"))
    doAssert fromFile.problems.len == 0, $fromFile.problems
    let t = defaultLeapTable()
    doAssert t == fromFile.table
    doAssert t.checkedTo == LeapDate(year: 2026, month: 6, day: 30)
    doAssert t.entries.len == oldDays.len + 1
    doAssert t.entries[0] ==
      LeapSecond(year: 1972, month: 1, day: 1, gpsMinusUtc: LeapStartOffset)
    for i, (y, m, d) in oldDays:
      let s = startOf(y, m, d)
      let e = t.entries[i + 1]
      doAssert e.year == s.y and e.month == s.m and e.day == s.d
      doAssert e.gpsMinusUtc == (i + 1) - 9

  block nif_round_trip:
    let t = defaultLeapTable()
    let back = parseLeapTable(leapTableNif(t))
    doAssert back.problems.len == 0, $back.problems
    doAssert back.table == t
    let compact = nif([(1980, 1, 6, 0), (1981, 7, 1, 1)])
    let parsed = parseLeapTable(compact)
    doAssert parsed.problems.len == 0, $parsed.problems
    doAssert parseLeapTable(leapTableNif(parsed.table)).table == parsed.table
    let directed = "(.nif27)\n" & compact
    doAssert parseLeapTable(directed).problems.len == 0

  block each_validation_problem:
    doAssert mentions(
      parseLeapTable(nif([(1980, 1, 6, 0), (1979, 1, 1, 1)])).problems, "not in order"
    )
    doAssert mentions(
      parseLeapTable(nif([(1980, 1, 6, 0), (1981, 7, 1, 2)])).problems, "not +1 or -1"
    )
    doAssert mentions(
      parseLeapTable(nif([(1980, 2, 30, 0)])).problems, "not a real date"
    )
    doAssert mentions(
      parseLeapTable(nif([(1980, 13, 1, 0)])).problems, "not a real date"
    )
    doAssert mentions(
      parseLeapTable(nif([(1981, 7, 1, 0)])).problems, "after 1980-01-06"
    )
    doAssert mentions(parseLeapTable(nif([(1980, 1, 6, 5)])).problems, "not 0 or -9")
    # An offset outside -1000..1000 is a problem. Broken by dropping the
    # range check (1001 was accepted).
    doAssert mentions(
      parseLeapTable(nif([(1980, 1, 6, 0), (1981, 7, 1, 1001)])).problems,
      "outside -1000..1000",
    )
    doAssert mentions(
      parseLeapTable(nif([(1980, 1, 6, 0), (1981, 7, 1, -1001)])).problems,
      "outside -1000..1000",
    )
    doAssert mentions(parseLeapTable("(leapSeconds)").problems, "version is missing")
    doAssert mentions(
      parseLeapTable("not a document").problems, "expected (leapSeconds"
    )
    doAssert mentions(parseLeapTable(newString(MaxProbe)).problems, "1 MB")
    let neg = parseLeapTable(nif([(1980, 1, 6, 0), (1981, 7, 1, -1)]))
    doAssert neg.problems.len == 0, $neg.problems
    doAssert neg.table.entries[1].gpsMinusUtc == -1
    let anchor = parseLeapTable(nif([(1972, 1, 1, LeapStartOffset)]))
    doAssert anchor.problems.len == 0, $anchor.problems

  block with_leap_refuses_a_bad_date:
    let base = defaultLeapTable()
    let added = base.withLeap(LeapDate(year: 2018, month: 1, day: 1))
    doAssert added.entries.len == base.entries.len + 1
    doAssert added.entries[^1] ==
      LeapSecond(year: 2018, month: 1, day: 1, gpsMinusUtc: 19)
    doAssert added.checkedTo == base.checkedTo
    doAssert base.entries[^1].gpsMinusUtc == 18
    let march = base.withLeap(LeapDate(year: 2018, month: 3, day: 1))
    doAssert march.entries[^1].month == 3 and march.entries[^1].gpsMinusUtc == 19
    let down = base.withLeap(LeapDate(year: 2018, month: 1, day: 1), step = -1)
    doAssert down.entries[^1].gpsMinusUtc == 17
    doAssertRaises(ValueError):
      discard base.withLeap(LeapDate(year: 2017, month: 1, day: 1))
    doAssertRaises(ValueError):
      discard base.withLeap(LeapDate(year: 2018, month: 6, day: 30))
    doAssertRaises(ValueError):
      discard base.withLeap(LeapDate(year: 2018, month: 1, day: 1), step = 2)
    doAssertRaises(ValueError):
      discard LeapTable().withLeap(LeapDate(year: 2018, month: 1, day: 1))

  block swap_is_one_consistent_table:
    let shipped = defaultLeapTable()
    let added = shipped.withLeap(LeapDate(year: 2018, month: 1, day: 1))
    useLeapTable(added)
    let snapshot = currentLeapTable()
    doAssert snapshot == added
    doAssert defaultLeapTable() == shipped, "replacement changed the shipped table"
    useLeapTable(shipped)
    doAssert currentLeapTable() == shipped
    doAssert snapshot == added
    doAssertRaises(ValueError):
      useLeapTable(LeapTable())
    var th: Thread[void]
    createThread(th, reader)
    while readerStarted.load(moAcquire) == 0:
      discard
    var i = 0
    while sawShort.load(moAcquire) == 0 or sawLong.load(moAcquire) == 0:
      useLeapTable(if i mod 2 == 0: added else: shipped)
      inc i
      doAssert i < 1_000_000, "swap was not observed"
    for swap in 0 ..< 4_096:
      useLeapTable(if swap mod 2 == 0: added else: shipped)
    readerStop.store(true, moRelease)
    joinThread(th)
    useLeapTable(shipped)

  block conversion_follows_the_table:
    let added = defaultLeapTable().withLeap(LeapDate(year: 2018, month: 1, day: 1))
    let down =
      defaultLeapTable().withLeap(LeapDate(year: 2018, month: 1, day: 1), step = -1)
    let boundary = daysFromCivil(2018, 1, 1) * 86400 * 1_000_000
    let before = daysFromCivil(2017, 6, 1) * 86400 * 1_000_000
    let after = daysFromCivil(2018, 6, 1) * 86400 * 1_000_000
    proc keyAt(stamp: int64): TraceKeys =
      var rec = SegdRecord(layout: slRev3)
      var t = SegdTrace(layout: slRev3, channelSet: -1, scanType: -1)
      var ts = SegdTimestampHeader(timeZeroOfData: stamp, blockType: 0x42)
      let raw = ts.encoded
      t.extensions = @raw
      traceKeys(rec, t)

    let stampBefore = utcUsToGpsUs(before)
    let stampAfter = utcUsToGpsUs(after)
    let keyBefore0 = keyAt(stampBefore)
    let keyAfter0 = keyAt(stampAfter)
    let unixAfter0 = timestampToUnix(stampAfter)
    useLeapTable(added)
    doAssert utcMinusGps(boundary - 1) == -18
    doAssert utcMinusGps(boundary) == -19
    doAssert utcMinusGps(boundary + 1) == -19
    doAssert gpsMinusUtc(utcUsToGpsUs(boundary)) == 19
    doAssert gpsUsToUtcUs(utcUsToGpsUs(before)) == before
    doAssert timestampToUnix(utcUsToGpsUs(before)) == float64(before div 1_000_000)
    doAssert gpsUsToUtcUs(stampAfter) == after - 1_000_000
    doAssert timestampToUnix(stampAfter) == unixAfter0 - 1.0
    let keyBefore1 = keyAt(stampBefore)
    let keyAfter1 = keyAt(stampAfter)
    doAssert keyBefore1.time == keyBefore0.time
    doAssert keyBefore1.firstSampleUs.get == keyBefore0.firstSampleUs.get
    doAssert keyAfter1.firstSampleUs.get == keyAfter0.firstSampleUs.get - 1_000_000
    doAssert keyAfter1.time == keyAfter0.time - 1.0
    useLeapTable(down)
    doAssert utcMinusGps(boundary - 1) == -18
    doAssert utcMinusGps(boundary) == -17
    doAssert gpsMinusUtc(utcUsToGpsUs(boundary)) == 17
    doAssert gpsUsToUtcUs(utcUsToGpsUs(before)) == before

  block known_through_checked_to:
    useLeapTable(defaultLeapTable())
    let endDay = daysFromCivil(2026, 6, 30) * 86400 * 1_000_000
    doAssert leapKnownAt(endDay)
    doAssert leapKnownAt(endDay + 86400 * 1_000_000 - 1)
    doAssert not leapKnownAt(endDay + 86400 * 1_000_000)
    doAssert gpsMinusUtc(utcUsToGpsUs(endDay + 86400 * 1_000_000)) == 18
    let added = defaultLeapTable().withLeap(LeapDate(year: 2018, month: 1, day: 1))
    useLeapTable(added)
    doAssert not leapKnownAt(daysFromCivil(2026, 7, 1) * 86400 * 1_000_000)
    var later = added
    later.checkedTo = LeapDate(year: 1969, month: 12, day: 31)
    useLeapTable(later)
    doAssert leapKnownAt(-1)
    doAssert not leapKnownAt(0)
    later.checkedTo = LeapDate(year: 2018, month: 6, day: 30)
    useLeapTable(later)
    doAssert leapKnownAt(daysFromCivil(2018, 6, 30) * 86400 * 1_000_000)
    doAssert not leapKnownAt(daysFromCivil(2018, 7, 1) * 86400 * 1_000_000)
    useLeapTable(defaultLeapTable())

  block invalid_cli_descriptor:
    doAssertRaises(AssertionDefect):
      discard checkedDescriptor(-1)

  block cli_prints_and_checks:
    useLeapTable(defaultLeapTable())
    let tempDir = createTempDir("parseseg-leapseconds-", "")
    defer:
      removeDir(tempDir)
    proc capture(args: varargs[string]): tuple[output: string, code: int] =
      let (f, path) = createTempFile("leap-cli-", ".txt", tempDir)
      defer:
        removeFile(path)
      block:
        defer:
          f.close()
        # MinGW exposes stdout and stderr as macros. Redirect their descriptors.
        let savedOut = checkedDescriptor(dup(cint getFileHandle(stdout)))
        defer:
          discard close(savedOut)
        let savedErr = checkedDescriptor(dup(cint getFileHandle(stderr)))
        defer:
          discard close(savedErr)
        replaceDescriptor(stdout, cint getFileHandle(f))
        defer:
          replaceDescriptor(stdout, savedOut)
        replaceDescriptor(stderr, cint getFileHandle(f))
        defer:
          replaceDescriptor(stderr, savedErr)
        result.code = run(@args)
      result.output = readFile(path)

    let otherCapture = tempDir / "leap-cli-out.txt"
    writeFile(otherCapture, "another CLI capture")
    let shown = capture("leapseconds")
    doAssert readFile(otherCapture) == "another CLI capture",
      "CLI capture replaced another file"
    for _, path in walkDir(tempDir):
      doAssert path == otherCapture, "CLI capture left a temporary file: " & path
    doAssert shown.code == 0, shown.output
    doAssert shown.output.find("checkedTo 2026 6 30") >= 0
    doAssert shown.output.find("(version 1)") >= 0
    let missing = capture("leapseconds", "--file", tempDir / "no-such-leap.nif")
    doAssert missing.code == 2
    let badPath = tempDir / "bad-leap.nif"
    writeFile(badPath, "(leapSeconds)")
    let bad = capture("leapseconds", "--file", badPath)
    doAssert bad.code == 1
    doAssert bad.output.find("version is missing") >= 0
    # `9223372036854775807 - (-9)` overflowed (OverflowDefect), which
    # `{.raises: [].}` and the CLI's `except CatchableError` do not catch.
    # Broken by restoring that subtraction.
    let hugePath = tempDir / "huge-leap.nif"
    writeFile(hugePath, nif([(1972, 1, 1, LeapStartOffset), (1972, 7, 1, high(int))]))
    let huge = capture("leapseconds", "--file", hugePath)
    doAssert huge.code == 1, huge.output
    doAssert huge.output.find("outside -1000..1000") >= 0, huge.output
    let goodPath = tempDir / "good-leap.nif"
    writeFile(goodPath, leapTableNif(defaultLeapTable()))
    let good = capture("--file", goodPath, "leapseconds")
    doAssert good.code == 0, good.output
    doAssert good.output.endsWith(": ok\n") or good.output.endsWith(": ok")
    let dumped = capture("dump", "--file")
    doAssert dumped.code == 2
    doAssert dumped.output.find("expected dump <file>") >= 0
    let flagged = capture("--file", "dump", "missing.sgy")
    doAssert flagged.output.find("unknown command") < 0
    doAssert flagged.output.find("no such file") >= 0

when isMainModule:
  main()
