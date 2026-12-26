## A made-up SEG-D Rev 3.0 file whose traces carry the trace edit codes 0 to 3, and vendor
## maps that call code 3 (or another) dead, for the tests of `(deadTraceEdit)`.

import std/options

import parseSEG
import parseSEG/io/memsink

const
  DeadEditCodes* = [0'u8, 3, 0, 1, 2, 3]
    ## The trace edit codes of each record's traces: two auxiliary, then four seismic.
  DeadEditAux* = 2 ## Auxiliary traces at the start of each record.
  DeadEditMakers* = [77, 78] ## The manufacturer code of each record.
  DeadEditSamples = 4

proc deadEditRecord(index, maker: int): SegdRecordData =
  var r = SegdRecord(
    layout: slRev3, index: index, format: some(sd8058), revision: SegdRevision(major: 3)
  )
  r.gh1 = SegdGeneralHeader1(
    fileNumber: index + 1,
    formatCode: ord(sd8058),
    year: 26,
    additionalGhBlocks: 2,
    julianDay: 311,
    hour: 12,
    manufacturerCode: maker,
    baseScanInterval16: 16,
    recordType: 8,
    recordLength: BcdAllF,
    scanTypesPerRecord: 1,
    channelSetsPerScanType: 2,
  )
  r.gh2Rev3 = SegdGeneralHeader2Rev3(
    extFileNumber: uint32(index + 1),
    revisionMajor: 3,
    extRecordLength: 1000 * DeadEditSamples,
    blockType: 2,
  )
  r.gh3 = SegdGeneralHeader3(timeZero: 1474994765504000, blockType: 3)
  proc channelSet(
      number: int, kind: uint8, channels: int
  ): SegdChannelSetDescriptorRev3 =
    SegdChannelSetDescriptorRev3(
      scanTypeNumber: 1,
      channelSetNumber: uint16(number),
      channelType: kind,
      endTime: 1000 * (DeadEditSamples - 1),
      numSamples: uint32(DeadEditSamples),
      descaleMultiplier: 1.0,
      channelsInSet: uint32(channels),
      samplingInterval: 1000,
      traceHeaderExtensions: 1,
      blockType1: 0x30,
      blockType2: 0x31,
      blockType3: 0x32,
    )

  r.scanTypes = @[
    SegdScanType(
      layout: slRev3,
      descriptorsRev3: @[
        channelSet(1, 0x90, DeadEditAux),
        channelSet(2, 0x10, DeadEditCodes.len - DeadEditAux),
      ],
    )
  ]
  for i, code in DeadEditCodes:
    let aux = i < DeadEditAux
    var t = SegdTrace(layout: slRev3, index: i, numSamples: DeadEditSamples)
    t.header = SegdTraceHeader(
      fileNumber: index + 1,
      scanTypeNumber: 1,
      channelSetNumber: (if aux: 1 else: 2),
      traceNumber: (if aux: i + 1 else: i - DeadEditAux + 1),
      traceHeaderExtensions: 1,
      traceEdit: code,
    )
    t.ext1Rev3 = some SegdTraceHeaderExt1Rev3(
      receiverLineNumber: 7,
      receiverPointNumber: int32(i),
      numSamples: uint32(DeadEditSamples),
      sensorType: 2,
      groupIndex: 1,
      blockType: 0x40,
    )
    t.samples = newSeq[byte](dataBytes(sd8058, DeadEditSamples))
    encodeSamples(sd8058, [1.0'f32, 2, 3, 4], t.samples)
    result.traces.add t
  computeRev3Sizes(r, result.traces)
  r.traceCount = result.traces.len
  result.record = r

proc deadEditFile*(): seq[byte] =
  ## The file's bytes: one record for each of `DeadEditMakers`, with the same traces.
  var d = SegdData()
  for i, maker in DeadEditMakers:
    d.records.add deadEditRecord(i, maker)
  let sink = openMemSink("deadedits")
  let log = writeSegd(sink, d)
  doAssert log.len == 0, $log
  sink.takeBytes()

proc mapsOf*(maps: varargs[string]): VendorRegistry =
  ## A registry of maps with these bodies (their `(match)` and clauses).
  for i, body in maps:
    result.addMap loadVendorMap("(vendormap \"m" & $i & "\" " & body & ")")

proc deadEditMap*(code = 3, maker = 77): string =
  ## The body of a map that calls `code` dead in files of `maker`.
  "(match (format segd) (rev 3.0) (manufacturer " & $maker & ")) (deadTraceEdit " & $code &
    ")"
