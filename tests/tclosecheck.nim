## A final short flush must fail before a path writer publishes its output,
## and must be reported by the calls that write into the existing file.
## On the original code, plain close published short exports, surveys,
## geometry copies (with and without progress), and User Data attachments.
## Also exercises the CLI dispatcher for the header and survey writers
## and the shared copy used by importHeaders and survey-apply.
## Removing temporary-file cleanup leaves parts after failures. Omitting
## close on the earlier error leaks a descriptor. Publishing on a fatal log
## (checking only sevError) replaces the earlier survey output. Leaving a
## refused rename untranslated raises OSError where the API expects IOError.
## A header import into a copy and extractUserData that installed their output
## by rename replaced a symlink and changed a 0640 file to 0644; with plain
## close in either (or in copyFileShared) the final flush went unreported.

import std/[assertions, os, strutils]

import parseSEG
import parseSEG/cli as cli
import parseSEG/private/sharedfile

import ./utils/[inplacefile, testutils]

when defined(posix):
  import std/posix
  import ./utils/filesizelimit

type
  WriteOutput = proc (dest: string): string {.closure.}
  Target = enum
    keptWhole   ## written beside the output and renamed when complete
    writtenInto ## written into the existing file, incomplete after a failure

when defined(posix):
  proc openDescriptors(): int =
    for fd in 0.cint..<64.cint:
      if fcntl(fd, F_GETFD) != -1: inc result

proc ioMessage(log: DiagLog): string =
  doAssert log.count(sevFatal) <= 1, "more than one fatal diagnostic for one failed output"
  for entry in log:
    if entry.severity == sevFatal and entry.code == dcIo:
      return entry.msg

proc fatalMessage(log: DiagLog): string =
  for entry in log:
    if entry.severity == sevFatal: result = entry.msg

proc ioMessage(write: proc ()): string =
  try:
    write()
  except IOError as e:
    result = e.msg

proc cliMessage(args: varargs[string]): string =
  let status = cli.run(@args)
  doAssert status in [0, 1], "unexpected CLI exit status " & $status
  result = if status == 1: "failed" else: ""

proc checkOutput(dir, name: string, write: WriteOutput, failures: var seq[string],
    flushMessage = "write failed (close)", target = keptWhole) =
  let dest = dir / name
  doAssert write(dest).len == 0, name & ": normal write failed"
  when defined(posix):
    let size = int(getFileSize(dest))
    for (limit, phase) in [(size - 1, "final flush"), (1, "write")]:
      if phase == "final flush" or size > 8192:
        writeFile(dest, "old file")
        let descriptors = openDescriptors()
        var msg: string
        withFileSizeLimit(limit):
          try:
            msg = write(dest)
          except IOError, OSError:
            failures.add name & ": " & phase & " raised instead of returning a fatal log: " &
              getCurrentExceptionMsg()
        if openDescriptors() != descriptors:
          failures.add name & ": " & phase & " left a file open"
        if msg.len == 0 or (phase == "final flush" and flushMessage notin msg):
          failures.add name & ": " & phase & " failure was not reported: " & msg
        case target
        of keptWhole:
          if not fileExists(dest) or readFile(dest) != "old file":
            failures.add name & ": " & phase & " changed the destination"
        of writtenInto:
          if not fileExists(dest) or getFileSize(dest) > limit:
            failures.add name & ": " & phase & " did not leave the incomplete file"
        for part in walkFiles(dest & ".*.tmp"):
          failures.add name & ": " & phase & " left " & part.extractFilename
  if target == writtenInto:
    failures.add replacedParts(dir, name, proc (path: string) =
      doAssert write(path).len == 0, name & ": normal write failed")
  when defined(posix):
    # A folder that takes no new file, and a file that takes no write.
    let readOnly = dir / (name & "-readonly")
    createDir(readOnly)
    let existing = readOnly / name
    writeFile(existing, "old file")
    setFilePermissions(existing, {fpUserRead})
    let original = getFilePermissions(readOnly)
    setFilePermissions(readOnly, {fpUserRead, fpUserExec})
    try:
      var probe: File
      if open(probe, readOnly / "probe", fmWrite):
        # Privileged test runners may write here even without directory write permission.
        probe.close()
      elif write(existing).len == 0 or readFile(existing) != "old file":
        failures.add name & ": an output in a read-only directory was not refused"
    finally:
      setFilePermissions(readOnly, original)
  elif defined(windows):
    writeFile(dest, "old file")
    let original = getFilePermissions(dest)
    setFilePermissions(dest, {fpUserRead})
    try:
      if write(dest).len == 0 or readFile(dest) != "old file":
        failures.add name & ": a read-only target was not left in place"
    finally:
      setFilePermissions(dest, original)
  removeFile(dest)
  createDir(dest)
  writeFile(dest / "old", "old file")
  if write(dest).len == 0 or readFile(dest / "old") != "old file":
    failures.add name & ": an existing directory was not refused"
  for part in walkFiles(dest & ".*.tmp"):
    failures.add name & ": refusing a destination left " & part.extractFilename

proc main*() =
  let dir = scratchDir("parseseg_tclosecheck")
  let src = dir / "input.sgy"
  var header = SegyFile(text: initTextHeader(teEbcdic), byteOrder: boBig,
    format: some(sfFloat32), extended: initExtendedTextHeader(), trailer: initExtendedTextHeader())
  header.binary = SegyBinaryHeader(formatCode: 5, segyMajor: 1, samplesPerTrace: 10,
    sampleInterval: 1000, measurementSystem: 1)
  let sink = openDiskSink(src)
  var writer = openSegyWriter(sink, header, initSegyWriteOptions(header, lenient = true))
  for i in 0..<90:
    var t = SegyTrace(numSamples: 10, sampleInterval: 1000, samples: newSeq[byte](40))
    t.header = SegyTraceHeader(fieldRecord: 10, traceNumberInField: int32(i + 1),
      numSamples: 10, sampleInterval: 1000)
    writer.writeTrace(t)
  writer.close()
  sink.close()
  var f = openSeismic(src)
  defer: f.close()

  var failures: seq[string]
  checkOutput(dir, "headers.nif", proc (dest: string): string =
    ioMessage(proc () = exportHeaders(f, dest)), failures)
  checkOutput(dir, "headers-cli.nif", proc (dest: string): string =
    cliMessage("headers", "export", src, "-o", dest), failures, "failed")

  block failedRename:
    let dest = dir / "blocked-rename.nif"
    let blockRename: Progress = proc (done, total: int64): bool =
      if done == total:
        try:
          createDir(dest)
        except CatchableError:
          return false
      result = true
    doAssertRaises IOError:
      exportHeaders(f, dest, progress = blockRename)
    doAssert dirExists(dest)
    for part in walkFiles(dest & ".*.tmp"):
      failures.add "failed rename left " & part.extractFilename

  const spsHeader = "H00 SPS format version number   SPS 2.1;\n"
  const p1Row = " CLT4960            12340B17543354N110445881E  155590  161670  85779197065028"
  for (ext, input) in [("sps", spsHeader & repeat("H01 Statement of data\n", 500)),
      ("p1", "H AREA\n" & repeat(p1Row & "\n", 150))]:
    let path = dir / ("survey." & ext)
    writeFile(path, input)
    if ext == "sps":
      let survey = readSps(path)
      checkOutput(dir, "written.sps", proc (dest: string): string =
        writeSps(survey, dest).ioMessage, failures)
    else:
      let survey = readP1(path)
      checkOutput(dir, "written.p1", proc (dest: string): string =
        writeP1(survey, dest).ioMessage, failures)
    checkOutput(dir, "cli." & ext, proc (dest: string): string =
      cliMessage("survey", path, "-o", dest), failures, "failed")

  let patch = dir / "empty-patch.nif"
  writeFile(patch, "(headers)")
  checkOutput(dir, "import.sgy", proc (dest: string): string =
    importHeaders(src, patch, ImportOptions(outPath: dest)).log.fatalMessage, failures,
    target = writtenInto)
  checkOutput(dir, "import-cli.sgy", proc (dest: string): string =
    cliMessage("headers", "import", src, patch, "-o", dest), failures, "failed", writtenInto)

  checkOutput(dir, "shared-copy.sgy", proc (dest: string): string =
    try:
      copyFileShared(src, dest)
    except IOError, OSError:
      result = getCurrentExceptionMsg(), failures, target = writtenInto)

  block shared_copy_content:
    let dest = dir / "shared-content.sgy"
    writeFile(dest, repeat("a longer old file", 5_000))
    copyFileShared(src, dest)
    doAssert readFile(dest) == readFile(src)
    when defined(windows):
      doAssertRaises(IOError): copyFileShared(dir / "missing.sgy", dest)
    else:
      doAssertRaises(OSError): copyFileShared(dir / "missing.sgy", dest)
    doAssert readFile(dest) == readFile(src), "a missing source changed the destination"

  let geometry = initSurveyGeometry()
  checkOutput(dir, "copy.sgy", proc (dest: string): string =
    copyWithGeometry(src, dest, geometry).log.ioMessage, failures)
  let progress: Progress = proc (done, total: int64): bool = true
  checkOutput(dir, "progress.sgy", proc (dest: string): string =
    copyWithGeometry(src, dest, geometry, progress = progress).log.ioMessage, failures)
  checkOutput(dir, "geometry-cli.sgy", proc (dest: string): string =
    cliMessage("survey-apply", src, "--sps=" & (dir / "survey.sps"), "-o", dest), failures,
    "failed")

  let attachment = UserDataBlock(dataLabel: "blob", blockSize: 13_000, available: 13_000,
    mediumOffset: 0)
  checkOutput(dir, "attachment.bin", proc (dest: string): string =
    ioMessage(proc () = extractUserData(src, attachment, dest)), failures,
    target = writtenInto)

  doAssert failures.len == 0, failures.join("\n")

when isMainModule: main()
