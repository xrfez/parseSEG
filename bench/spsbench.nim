## The SPS reader on generated survey files: receiver (R), source (S) and
## relation (X) files of Rev 2.1 records, written by the library's own
## encoder (no survey of anybody's).
##
##   spsbench gen DIR [records]      writes DIR/bench.r, bench.s, bench.x
##   spsbench parse FILE [default|spec]
##
## `parse` reads FILE into memory and runs `parseSps` on it once, with the
## default options or with column ranges given equal to the specification's
## (`SpsOptions.pointColumns`, `relationColumns`). Measure it under
## cachegrind (`valgrind --tool=cachegrind`), which counts the instructions
## deterministically, and with hyperfine; see `docs/benchmarks.md`.

import std/[os, strutils, options]
import parseSEG

const DefaultRecords = 200_000

proc header(): string =
  encodeSps(SpsHeader(code: "00", description: "SPS format version", data: "SPS 2.1;")) &
    "\n"

proc genPoints(path: string, kind: SpsPointKind, n: int) =
  var text = header()
  for i in 0 ..< n:
    var p = initSpsPoint(kind)
    p.line = float64(1000 + i div 500)
    p.point = float64(2000 + i mod 500)
    p.code = "G1"
    p.staticCorrection = float64(i mod 7)
    p.pointDepth = float64(i mod 13) / 10
    p.seismicDatum = 100
    p.upholeTime = float64(i mod 31)
    p.waterDepth = float64(i mod 50) / 10
    p.easting = 400_000.0 + float64(i mod 500) * 12.5
    p.northing = 6_200_000.0 + float64(i div 500) * 25.0
    p.elevation = float64(i mod 300) / 10
    p.dayOfYear = 1 + i mod 365
    (p.hour, p.minute, p.second) = (i mod 24, i mod 60, (i * 7) mod 60)
    text.add encodeSps(p, sps21)
    text.add '\n'
  writeFile(path, text)

proc genRelations(path: string, n: int) =
  var text = header()
  for i in 0 ..< n:
    var r = initSpsRelation()
    r.fieldTape = "T" & $(i div 10_000)
    r.fieldRecord = 1 + i div 10
    r.srcLine = float64(1000 + i div 5000)
    r.srcPoint = float64(2000 + (i div 10) mod 500)
    r.fromChannel = 1 + (i mod 10) * 240
    r.toChannel = r.fromChannel + 239
    r.rcvLine = float64(3000 + i mod 10)
    r.fromReceiver = 100
    r.toReceiver = 339
    text.add encodeSps(r, sps21)
    text.add '\n'
  writeFile(path, text)

proc parse(path, mode: string) =
  var opts = SpsOptions()
  if mode == "spec":
    when compiles(opts.pointColumns):
      opts.pointColumns = some(specPointColumns(sps21))
      opts.relationColumns = some(specRelationColumns(sps21))
    else:
      quit "this build has no column options", QuitFailure
  elif mode != "default":
    quit "mode: default or spec", QuitFailure
  let f = parseSps(readFile(path), path, opts)
  echo path,
    ": ", f.points.len, " points, ", f.relations.len, " relations, ", f.log.len,
    " diagnostics"

proc main() =
  let args = commandLineParams()
  if args.len >= 2 and args[0] == "gen":
    let n =
      if args.len > 2:
        parseInt(args[2])
      else:
        DefaultRecords
    createDir(args[1])
    genPoints(args[1] / "bench.r", pkReceiver, n)
    genPoints(args[1] / "bench.s", pkSource, n)
    genRelations(args[1] / "bench.x", n)
  elif args.len >= 2 and args[0] == "parse":
    parse(
      args[1],
      if args.len > 2:
        args[2]
      else:
        "default",
    )
  else:
    quit "spsbench gen DIR [records] | spsbench parse FILE [default|spec]", QuitFailure

when isMainModule:
  main()
