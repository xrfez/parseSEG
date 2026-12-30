## Unblocked demultiplexed SEG-D before Rev 2, with one scan type.

import parseSEG/segd/[blocks, headers, samples]

type EarlySegdTrace* = array[40, float32] ## 80 ms of samples at 2 ms intervals.

proc earlySegd*(major: uint8, rows: openArray[EarlySegdTrace]): seq[byte] =
  ## Rev 0 has only GH#1. Rev 1 adds GH#2 and a receiver station block per trace.
  let gh1 = SegdGeneralHeader1(
    fileNumber: 7,
    formatCode: 8048,
    year: 81,
    julianDay: 100,
    hour: 1,
    manufacturerCode: 1,
    baseScanInterval16: 32,
    recordType: 8,
    recordLength: 1,
    scanTypesPerRecord: 1,
    channelSetsPerScanType: 1,
    additionalGhBlocks: major,
    unused20: (if major == 0: [0x00'u8, 0x01, 0x20] else: [0'u8, 0, 0]),
    unused24L: (if major == 0: 1 else: 0),
    unused25: (if major == 0: 3 else: 0),
  )
  result.add gh1.encoded
  if major == 1:
    result.add SegdGeneralHeader2(revisionMinor: 1, blockNumber: 2).encoded
  result.add SegdChannelSetDescriptor(
    scanTypeNumber: 1,
    channelSetNumber: 1,
    endTime: uint16(EarlySegdTrace.len),
    channelCount: rows.len,
    channelType: 1,
    gainControl: 3,
  ).encoded
  for i, row in rows:
    result.add SegdTraceHeader(
      fileNumber: 7,
      scanTypeNumber: 1,
      channelSetNumber: 1,
      traceNumber: i + 1,
      traceHeaderExtensions: major,
    ).encoded
    if major == 1:
      result.add SegdTraceHeaderExt1(
        receiverLineNumber: 7,
        receiverPointNumber: int32(201 + i),
        receiverPointIndex: 1,
        samplesPerTrace: uint32(row.len),
      ).encoded
    var samples = newSeq[byte](dataBytes(sd8048, row.len))
    encodeSamples(sd8048, row, samples)
    result.add samples
