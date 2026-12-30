## Synthetic multiplexed SEG-D scan records with independently computed sample values.

import std/[math, options]
import parseSEG/segd/[blocks, headers, mux, samples]

type
  MuxSet* = object ## One channel set in a multiplexed scan.
    channels*: int ## Channels in the set.
    subExp*: int ## Log2 of samples per channel in a scan.
    channelType*: uint8 ## SEG-D channel type code.

  MuxSpec* = object ## Layout and scan counts for one test shot.
    code*: int ## Multiplexed sample format code.
    sets*: seq[seq[MuxSet]] ## Channel sets per scan type.
    scans*: seq[int] ## Scans per scan type.
    window*: seq[int] ## Scans the channel set windows announce (default: `scans`).
    bsi16*: int ## Base scan interval in 1/16 ms.
    bytesPerScan*: int ## GH#1 bytes 20-22; -1 = computed.
    twiFrom*: int ## First scan with TWI = 1; -1 = never.
    dpToggles*: bool ## Toggle DP at each new scan type.
    cutLastScan*: int ## Bytes cut off the last scan.

func initSpec*(code: int, sets: seq[seq[MuxSet]], scans: seq[int]): MuxSpec =
  ## Sets matching scan windows, a 2 ms base interval and default timing flags.
  MuxSpec(
    code: code,
    sets: sets,
    scans: scans,
    window: scans,
    bsi16: 32,
    bytesPerScan: -1,
    twiFrom: 2,
    dpToggles: true,
  )

func bsiMs*(s: MuxSpec): float64 =
  ## The base scan interval in milliseconds.
  float64(s.bsi16) / 16

func exponent0015(st, cs, ch, j: int): int =
  (st + 2 * cs + ch + j) mod 16

func fraction0015(st, cs, ch, j: int): int =
  ## A 14-bit one's complement fraction (as a signed integer), both signs.
  let m = (st * 977 + cs * 331 + ch * 97 + j * 1013) mod 16383
  if (ch + j) mod 2 == 1:
    -m
  else:
    m

func value0015*(st, cs, ch, j: int): float64 =
  ## What a 0015 sample is worth: S.Q × 2^C, hand-computed from the spec.
  float64(fraction0015(st, cs, ch, j)) / 16384.0 *
    float64(1 shl exponent0015(st, cs, ch, j))

func word0015(m: int): uint16 =
  ## Sign and 14-bit one's complement fraction, LSB 0 (`segd_rev0.md` §5.1).
  if m >= 0:
    uint16(m shl 1)
  else:
    uint16(0x8000 or (((-m) xor 0x3FFF) shl 1))

func valueOf*(code, st, cs, ch, j: int): float64 =
  ## The value a channel's sample holds, exact in every format but 0022/0042.
  let x = float64((st * 31 + cs * 17 + ch * 7 + j * 3) mod 41 - 20)
  case code
  of 22, 42:
    x / 4
  of 36, 38:
    x * 1000 + float64(ch)
  else:
    x / 8

func twinOf*(code: int): SegdSampleFormat =
  ## The corresponding demultiplexed sample format.
  toSegdFormat(8000 + code).get

proc sampleBytes*(code, st, cs, ch, j: int): seq[byte] =
  ## One sample in the twin's bytes, which are the multiplexed bytes too.
  result = newSeq[byte](dataBytes(twinOf(code), 1))
  encodeSamples(twinOf(code), [valueOf(code, st, cs, ch, j)], result)

func bcd6*(n: int): array[3, byte] =
  ## Encodes six BCD digits for the general header scan size.
  var v = n
  for i in countdown(2, 0):
    result[i] = byte((v mod 10) or ((v div 10 mod 10) shl 4))
    v = v div 100

func layoutBytes*(s: MuxSpec, st: int): int =
  ## Bytes in a scan of type `st`, including its fixed header.
  result = ScanHeaderSize
  for c in s.sets[st]:
    result += (1 shl c.subExp) * muxBytes(s.code, c.channels)

func samplesPerScan(s: MuxSpec, st: int): int =
  for c in s.sets[st]:
    result += (1 shl c.subExp) * c.channels

func skewByte*(st, i: int): byte =
  ## Synthetic sample-skew byte `i` for scan type `st`.
  byte((st * 50 + i * 3 + 1) mod 256)

func scanTiming*(s: MuxSpec, scan: int): array[3, byte] =
  ## Encodes the scan timing word in units of 1/256 ms.
  let t = uint32(round(float64(scan) * s.bsiMs * 256))
  [byte(t shr 16), byte((t shr 8) and 0xFF), byte(t and 0xFF)]

proc headerBlock*(s: MuxSpec): seq[byte] =
  ## Encodes the general header, channel set descriptors and skew bytes.
  let nST = s.sets.len
  let nCS = s.sets[0].len
  let nSK = (s.samplesPerScan(0) + 31) div 32
  let b =
    if s.bytesPerScan >= 0:
      s.bytesPerScan
    else:
      s.layoutBytes(0)
  let g = SegdGeneralHeader1(
    fileNumber: 12,
    formatCode: s.code,
    year: 85,
    julianDay: 123,
    hour: 10,
    minute: 20,
    second: 30,
    manufacturerCode: 9,
    baseScanInterval16: uint8(s.bsi16),
    unused20: bcd6(b),
    recordType: 8,
    recordLength: 1,
    scanTypesPerRecord: nST,
    channelSetsPerScanType: nCS,
    skewBlocks: nSK,
  )
  result.add g.encoded
  var firstScan = 0
  for st in 0 ..< nST:
    let tf = int(round(float64(firstScan) * s.bsiMs / 2))
    for cs, c in s.sets[st]:
      let te = tf + int(round(float64(s.window[st]) * s.bsiMs / 2))
      let d = SegdChannelSetDescriptor(
        scanTypeNumber: st + 1,
        channelSetNumber: cs + 1,
        startTime: uint16(tf),
        endTime: uint16(te),
        channelCount: c.channels,
        channelType: c.channelType,
        subscanExponent: c.subExp,
        gainControl: 3,
      )
      result.add d.encoded
    for i in 0 ..< 32 * nSK:
      result.add skewByte(st, i)
    firstScan += s.scans[st]

proc scanBytes*(s: MuxSpec, st, scan, absScan: int): seq[byte] =
  ## Scan `scan` of scan type `st` (`absScan` within the record).
  var flags = 0x01'u8
  if s.twiFrom >= 0 and absScan >= s.twiFrom:
    flags = flags or 0x40
  if s.dpToggles and st mod 2 == 1:
    flags = flags or 0x10
  result = @[0xFF'u8, 0xFF, 0xFF, flags]
  result.add s.scanTiming(absScan)
  result.add 0
  for cs, c in s.sets[st]:
    let sub = 1 shl c.subExp
    for k in 0 ..< sub:
      let j = scan * sub + k
      if s.code == 15:
        for g in 0 ..< (c.channels + 3) div 4:
          var e: array[4, int]
          var w: array[4, uint16]
          for p in 0 .. 3:
            let ch = 4 * g + p
            if ch < c.channels:
              e[p] = exponent0015(st, cs, ch, j)
              w[p] = word0015(fraction0015(st, cs, ch, j))
          result.add byte((e[0] shl 4) or e[1])
          result.add byte((e[2] shl 4) or e[3])
          for p in 0 .. 3:
            result.add byte(w[p] shr 8)
            result.add byte(w[p] and 0xFF)
      else:
        for ch in 0 ..< c.channels:
          result.add sampleBytes(s.code, st, cs, ch, j)
  let b = if s.bytesPerScan > 0: s.bytesPerScan else: result.len
  while result.len < b:
    result.add 0xEE
    # unused tail of a scan

proc muxRecord*(s: MuxSpec): seq[byte] =
  ## A whole multiplexed record: header block, then every scan.
  result = s.headerBlock
  var abs = 0
  for st in 0 ..< s.sets.len:
    for scan in 0 ..< s.scans[st]:
      result.add s.scanBytes(st, scan, abs)
      inc abs
  result.setLen result.len - s.cutLastScan

proc expectedTraces*(s: MuxSpec): int =
  ## Number of channels across all scan types and sets.
  for st in 0 ..< s.sets.len:
    for c in s.sets[st]:
      result += c.channels

proc oneSet*(code: int, channels = 4, scans = 6): MuxSpec =
  ## Builds a single seismic channel set.
  initSpec(code, @[@[MuxSet(channels: channels, channelType: 1)]], @[scans])
