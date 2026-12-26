## A vendor map's `(deadTraceEdit 3)`: the traces of a SEG-D file that the map calls dead
## are dead on every way to the keys (the index of a mapped, unmapped and in-memory file,
## keys read again, an edited header, `buildIndex`) and in SEG-Y and SEG-2 files made
## from it, and live without the map; an auxiliary trace stays auxiliary. The index cache's
## part is in tindexcache, a multiplexed file's copy in tsegdmux.
## Seen failing: with `segdStatus` not reading the record's codes code 3 stayed live; with
## the codes asked before the channel type the auxiliary traces became dead; with the walk
## not asking the registry, or asking it for the first record only, a record had the wrong
## codes; with `convertSegdToSegy` not asking it the SEG-Y trace code was 1; with
## `convertToSeg2` opening its input without the maps TRACE_TYPE was SEISMIC_DATA; with
## `vendorContext` always built without the record's blocks a `(hasBlock)` map did not apply;
## `deadByVendorMap` was true for a trace with code 2 without its test of the code, and for an
## auxiliary one without its test of the status; and with the clause taken out of the shipped
## map code 3 was live there; it read past the file's end, or gave an answer for a file cut
## short, without its checks of the offset and of the cut. With `convertJoined` handing SEG-2
## only `opts.seg2`, the options' maps left SEG-2 traces live; with its test of
## `opts.vendors.maps` removed, a registry set in `seg2.vendors` alone was lost. With
## `readUnderOtherDeadCodes` comparing the first record only, a change for the second passed.
## With the cut block run under `-d:parseSegNoMapGuard`, the program ended with SIGBUS.

import std/[assertions, os, options, sequtils, strutils]

import parseSEG
import parseSEG/io/[memsink, memsource]
import parseSEG/model/indexwalk
from parseSEG/convert import convertJoined
from parseSEG/convert/tosegy import GeometryJoin

from parseSEG/model/traceindex import mindex # a test puts a trace outside the file

when defined(posix) and not defined(parseSegNoMapGuard):
  from std/posix import truncate

import ./utils/[deadtraces, testutils]

const
  Plain = [tsAuxiliary, tsAuxiliary, tsLive, tsDead, tsDead, tsLive]
    # One record's statuses by the standard's codes alone.
  Mapped = [tsAuxiliary, tsAuxiliary, tsLive, tsDead, tsDead, tsDead]
    # The same traces where code 3 means dead.

proc statuses(f: SeismicFile): seq[TraceStatus] =
  for k in f.index.keys:
    result.add k.status

proc traceTypes(path: string): seq[string] =
  # TRACE_TYPE of every trace of a SEG-2 file.
  var f = openSeismic(path)
  for i in 0 ..< f.len:
    result.add f.seg2Trace(i).value("TRACE_TYPE").get("")
  f.close()

proc traceCodes(path: string): seq[int] =
  # The trace identification codes of a SEG-Y file.
  var f = openSeismic(path)
  for i in 0 ..< f.len:
    result.add int(f.traceField(i, "trace.traceIdCode").toFloat)
  f.close()

proc main*() =
  let tmp = scratchDir("parseseg_tdeadtraceedit")
  let bytes = deadEditFile()
  let path = tmp / "edits.sgd"
  writeBytes(path, bytes)
  let vendors = mapsOf(deadEditMap())
  # The map is for the first record's maker only.
  let withMap = @Mapped & @Plain
  let without = @Plain & @Plain

  block every_way_to_open:
    for access in [faMapped, faUnmapped]:
      for (reg, want) in [(vendors, withMap), (VendorRegistry(), without)]:
        var f = openSeismic(
          path, keys = true, opts = OpenOptions(vendors: reg, access: access)
        )
        doAssert f.log.count(sevError) + f.log.count(sevFatal) == 0, $f.log
        doAssert f.statuses == want, $access & ": " & $f.statuses
        f.close()
    var m = openSeismicBytes(
      bytes, "memory.sgd", keys = true, opts = OpenOptions(vendors: vendors)
    )
    doAssert m.statuses == withMap
    m.close()
    let src = openMemorySource(bytes, "walk.sgd")
    let ix = buildIndex(src, skSegd, keys = true, vendors = vendors)
    doAssert ix.keys.mapIt(it.status) == withMap
    src.close()

  block which_map_counts:
    proc read(maps: varargs[string]): seq[TraceStatus] =
      var f = openSeismic(path, keys = true, opts = OpenOptions(vendors: mapsOf(maps)))
      result = f.statuses
      f.close()

    doAssert read(deadEditMap(maker = 79)) == without # no record matches
    # Two that match: the more specific one alone, whatever the order.
    const general = "(match (format segd)) (deadTraceEdit 9)"
    doAssert read(general, deadEditMap()) == withMap
    doAssert read(deadEditMap(), general) == withMap
    doAssert read("(match (format segd)) (deadTraceEdit 3)") == @Mapped & @Mapped
    # The channel type is asked before the code: 3 is on an auxiliary trace too.
    doAssert withMap[1] == tsAuxiliary and DeadEditCodes[1] == 3

  block a_map_that_matches_by_a_block:
    # `(hasBlock)` reads the record's extended header, which only a map with one needs.
    var d = readSegd(path)
    for r in d.records.mitems:
      r.record.extended = newSeq[byte](32)
      r.record.extended[0] = 0xAB
      r.record.gh1.extendedHeaderBlocks = 1
      computeRev3Sizes(r.record, r.traces)
    let sink = openMemSink("block")
    doAssert writeSegd(sink, d).len == 0
    let reg = mapsOf(
      "(match (hasBlock extendedHeader (match (at 1) (bytes 0xAB)))) " &
        "(deadTraceEdit 3)"
    )
    var f = openSeismicBytes(
      sink.takeBytes(), "block.sgd", keys = true, opts = OpenOptions(vendors: reg)
    )
    doAssert f.statuses == @Mapped & @Mapped, $f.statuses
    f.close()

  block keys_read_again_agree:
    var f = openSeismic(path, opts = OpenOptions(vendors: vendors))
    doAssert not f.hasKeys
    for i in 0 ..< f.len:
      doAssert f.traceKeys([i])[0].status == withMap[i], "trace " & $i
    f.ensureKeys()
    doAssert f.statuses == withMap
    var again = newSeq[TraceKeys](f.len)
    f.headerKeysInto(0 ..< f.len, again)
    doAssert again.mapIt(it.status) == withMap
    f.close()

  block dead_by_the_map_or_by_the_standard:
    for access in [faMapped, faUnmapped]:
      for keys in [true, false]:
        var f = openSeismic(
          path, keys = keys, opts = OpenOptions(vendors: vendors, access: access)
        )
        # What it was read under, record by record; the same as the registry says now.
        doAssert f.index.segdRecords.mapIt(it.deadTraceEdits) == @[{3'u8}, {}]
        for rec in f.index.segdRecords:
          doAssert rec.deadTraceEdits == vendors.deadTraceEdits(rec)
        doAssert f.index.segdRecords[0].deadTraceEdits !=
          mapsOf(deadEditMap(4)).deadTraceEdits(f.index.segdRecords[0])
        # Trace 5 alone: 1 has the code on an auxiliary channel, 3 and 4 have the
        # standard's codes, 7 and 11 are in the record the map does not apply to.
        for i in 0 ..< f.len:
          doAssert f.deadByVendorMap(i) == (i == 5), "trace " & $i
        doAssertRaises ValueError:
          discard f.deadByVendorMap(f.len)
        doAssertRaises ValueError:
          discard f.deadByVendorMap(-1)
        f.close()
        try:
          discard f.deadByVendorMap(5)
          doAssert false, "a closed file gave an answer"
        except ValueError as e:
          doAssert "closed" in e.msg, e.msg
    var plain = openSeismic(path)
    for i in 0 ..< plain.len:
      doAssert not plain.deadByVendorMap(i)
    plain.close()

  block read_under_other_dead_codes:
    const general = "(match (format segd)) (deadTraceEdit 9)"
    var f = openSeismic(path, opts = OpenOptions(vendors: vendors))
    doAssert not f.readUnderOtherDeadCodes(vendors)
    doAssert f.readUnderOtherDeadCodes(VendorRegistry())
    doAssert f.readUnderOtherDeadCodes(mapsOf(deadEditMap(4)))
    # The first record's codes are unchanged; the second's alone differ.
    doAssert f.readUnderOtherDeadCodes(mapsOf(deadEditMap(), general))
    f.close()
    doAssert f.readUnderOtherDeadCodes(VendorRegistry()) # the index stays
    var plain = openSeismic(path)
    doAssert not plain.readUnderOtherDeadCodes(VendorRegistry())
    doAssert plain.readUnderOtherDeadCodes(vendors)
    plain.close()
    let q = tmp / "other.sgy"
    doAssert not convertFile(path, q).isFatal
    var y = openSeismic(q)
    doAssert not y.readUnderOtherDeadCodes(vendors)
    y.close()
    # The by-context lookup is the library's own.
    static:
      doAssert not compiles(deadTraceEditsFor(VendorRegistry(), VendorContext()))

  block dead_by_the_map_asked_of_a_bad_file:
    var f = openSeismic(path, opts = OpenOptions(vendors: vendors))
    f.mindex.entries[5].offset = getFileSize(path) - 3
    doAssertRaises ValueError:
      discard f.deadByVendorMap(5)
    f.close()
    # Not in the build without the guard: a read past the cut ends the program with
    # SIGBUS before anything asks the size (docs/guide/viewer.md).
    when defined(posix) and not defined(parseSegNoMapGuard):
      let p = tmp / "cut.sgd"
      copyFile(path, p)
      var g = openSeismic(p, opts = OpenOptions(vendors: vendors, access: faMapped))
      doAssert truncate(p.cstring, 0) == 0
      doAssertRaises SegTruncatedError:
        discard g.deadByVendorMap(5)
      g.close()

  block the_shipped_map_of_code_50:
    # Its clause holds for the Rev 3.0 files of that manufacturer code and no others.
    var reg: VendorRegistry
    var log: DiagLog
    reg.loadVendorMaps([vendorSearchPath()[0]], log)
    doAssert log.len == 0, $log
    for (maker, revision, codes) in [
      (50, SegdRevision(major: 3), {3'u8}),
      (50, SegdRevision(major: 3, minor: 1), {}),
      (50, SegdRevision(major: 2, minor: 1), {}),
      (77, SegdRevision(major: 3), {}),
    ]:
      var rec = SegdRecord(layout: slRev3, revision: revision)
      rec.gh1.manufacturerCode = maker
      doAssert reg.deadTraceEdits(rec) == codes, $maker & " Rev " & $revision

  block an_edited_header_follows:
    let p = tmp / "edited.sgd"
    copyFile(path, p)
    var f = openSeismic(p, keys = true, opts = OpenOptions(vendors: vendors))
    var ed = openEditor(move f)
    doAssert ed.file.traceKeys(2).status == tsLive
    doAssert ed.setTraceField(2, "trace.traceEdit", 3)
    doAssert ed.file.traceKeys(2).status == tsDead
    ed.close()

  block segy_files_made_from_it:
    # Trace identification codes: 9 other, 2 dead, 12 a live vertical geophone.
    func wanted(status: seq[TraceStatus]): seq[int] =
      for s in status:
        result.add (
          case s
          of tsAuxiliary: 9
          of tsDead: 2
          else: 12
        )
    for major in [1'u8, 2]:
      for (reg, want) in [(vendors, withMap), (VendorRegistry(), without)]:
        let q = tmp / "out.sgy"
        let log = convertFile(
          path, q, ConvertOptions(revision: SegyRevision(major: major), vendors: reg)
        )
        doAssert not log.isFatal, $log
        doAssert traceCodes(q) == want.wanted, "Rev " & $major & ": " & $traceCodes(q)
    # Written from the keys.
    var f = openSeismic(path, keys = true, opts = OpenOptions(vendors: vendors))
    let q = tmp / "keys.sgy"
    var w = openSeismicWriter(q, SegyOutputOptions())
    for i in 0 ..< f.len:
      w.writeTrace(f.traceKeys(i), [1.0'f32, 2, 3, 4])
    discard w.close()
    f.close()
    var g = openSeismic(q, keys = true) # needs no map any more
    for i in 0 ..< g.len:
      doAssert (g.traceKeys(i).status == tsDead) == (withMap[i] == tsDead)
      doAssert not g.deadByVendorMap(i)
    g.close()

  block seg2_files_made_from_it:
    func wanted(status: seq[TraceStatus]): seq[string] =
      for s in status:
        result.add (
          case s
          of tsAuxiliary: "TEST_DATA"
          of tsDead: "DEAD"
          else: "SEISMIC_DATA"
        )
    let q = tmp / "out.sg2"
    for (reg, want) in [(vendors, withMap), (VendorRegistry(), without)]:
      let log = convertToSeg2(path, q, Seg2ConvertOptions(vendors: reg))
      doAssert not log.isFatal, $log
      doAssert traceTypes(q) == want.wanted, $traceTypes(q)
    let log = convertFile(
      path,
      q,
      ConvertOptions(target: skSeg2, seg2: Seg2ConvertOptions(vendors: vendors)),
    )
    doAssert not log.isFatal and traceTypes(q) == withMap.wanted, $log

  block every_target_takes_the_options_maps:
    # `ConvertOptions.vendors` reaches every SEG-D input's target; SEG-2's own registry
    # counts when the options' one has no maps.
    let none = VendorRegistry()
    let other = mapsOf(deadEditMap(maker = 79)) # has maps, none for these records
    for (target, outer, own, want) in [
      (skSegy, vendors, none, withMap),
      (skSegy, none, none, without),
      (skSeg2, vendors, none, withMap),
      (skSeg2, none, vendors, withMap),
      (skSeg2, vendors, other, withMap),
      (skSeg2, other, vendors, without),
      (skSeg2, none, none, without),
      (skSegd, vendors, none, without),
      (skSegd, none, none, without),
    ]:
      let q = tmp / "target.out"
      let opts = ConvertOptions(
        target: target, vendors: outer, seg2: Seg2ConvertOptions(vendors: own)
      )
      for joined in [false, true]:
        let log =
          if joined:
            convertJoined(path, q, opts, GeometryJoin())
          else:
            convertFile(path, q, opts)
        doAssert not log.isFatal, $log
        var got: seq[bool]
        case target
        of skSegy:
          for c in traceCodes(q):
            got.add c == 2
        of skSeg2:
          for t in traceTypes(q):
            got.add t == "DEAD"
        else:
          # SEG-D keeps the edit code: read without maps, only codes 1 and 2 are dead
          var f = openSeismic(q, keys = true)
          for s in f.statuses:
            got.add s == tsDead
          f.close()
        doAssert got == want.mapIt(it == tsDead),
          $target & " " & $outer.maps.len & "/" & $own.maps.len & ": " & $got

when isMainModule:
  main()
