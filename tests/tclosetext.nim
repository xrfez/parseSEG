## The three small NIF writers and the index cache trailer can fit within
## stdio's buffer. The original unchecked flushes returned success with a
## short file and replaced the old output when the last byte did not fit.
## Ignoring the trailer flush before fsync reproduces the index-cache failure.
## The log and the vendor map go into the existing file: installed by rename,
## they replaced a symlink and changed a 0640 file to 0644. `closeChecked` is
## imported from the public module, which did not compile while only the
## private one had it. The vendormap scaffold run (`cliOk`) has its prints on
## /dev/null under the size limit: without that, its echo of the path fails with
## errno 27 and the test exits 1 when the suite's log is over the limit.

import std/[assertions, os, strutils]

import parseSEG
import parseSEG/cli as cli
from parseSEG/common/outputfile import closeChecked

import ./utils/[inplacefile, testutils]

when defined(posix):
  import ./utils/filesizelimit

type WriteOutput = proc(path: string): bool

proc writeOk(write: proc()): bool =
  try:
    write()
    result = true
  except IOError:
    discard

proc cliOk(args: varargs[string]): bool =
  ## True when the CLI exits 0. Under the size limit its prints would fail, so they go to /dev/null.
  when defined(posix):
    withStdioOutsideLimit:
      result = cli.run(@args) == 0
  else:
    result = cli.run(@args) == 0

proc testOutput(
    path: string, write: WriteOutput, failures: var seq[string], writtenInto = false
) =
  doAssert write(path) and fileExists(path), path & ": normal write failed"
  when defined(posix):
    let size = int(getFileSize(path))
    writeFile(path, "old file")
    var accepted: bool
    withFileSizeLimit(size - 1):
      accepted = write(path)
    if accepted:
      failures.add path.extractFilename & ": final flush failure was not reported"
    if writtenInto:
      if not fileExists(path) or getFileSize(path) != size - 1:
        failures.add path.extractFilename &
          ": final flush did not leave the incomplete file"
      failures.add replacedParts(
        path.parentDir,
        path.extractFilename,
        proc(dest: string) =
          doAssert write(dest), dest & ": normal write failed"
        ,
      )
    elif not fileExists(path) or readFile(path) != "old file":
      failures.add path.extractFilename & ": final flush changed the destination"
    for part in walkFiles(path & ".*.tmp"):
      failures.add path.extractFilename & ": final flush left " & part.extractFilename

proc main*() =
  let tmp = scratchDir("parseseg_tclosetext")
  var failures: seq[string]
  let changes = [initHeaderChange(hsTrace, 0, "trace.sourceX", toFieldValue(42))]
  testOutput(
    tmp / "patch.nif",
    proc(path: string): bool =
      writeOk(
        proc() =
          writeHeaderPatch(changes, path)
      ),
    failures,
  )

  var log: DiagLog
  log.report(sevWarning, dcIo, "test diagnostic")
  testOutput(
    tmp / "log.nif",
    proc(path: string): bool =
      writeOk(
        proc() =
          log.writeNif(path)
      ),
    failures,
    writtenInto = true,
  )

  let src = tmp / "input.sgy"
  var bytes = readFile(demoDir() / "survey.sgy")
  bytes[TextHeaderSize + 340] = '\x07' # Unassigned binary header byte.
  writeFile(src, bytes)
  testOutput(
    tmp / "map.nif",
    proc(path: string): bool =
      cliOk("vendormap", "scaffold", src, "-o", path),
    failures,
    writtenInto = true,
  )

  var f = openSeismic(src)
  defer:
    f.close()
  testOutput(
    tmp / "index.pidx",
    proc(path: string): bool =
      writeOk(
        proc() =
          f.saveIndex(path)
      ),
    failures,
  )

  block public_close_checked:
    let close: proc(f: File, name: string) {.nimcall, raises: [IOError].} = closeChecked
    testOutput(
      tmp / "closed.txt",
      proc(path: string): bool =
        writeOk(
          proc() =
            let f = open(path, fmWrite)
            f.write "text"
            close(f, path)
        ),
      failures,
      writtenInto = true,
    )

  doAssert failures.len == 0, failures.join("\n")

when isMainModule:
  main()
