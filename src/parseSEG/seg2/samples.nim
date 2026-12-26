## SEG-2 sample codecs on byte buffers (spec note `seg2.md` §4.4, §5).
##
## | Code | Format | Bytes |
## |---|---|---|
## | 1 | 16-bit two's complement integer | 2 |
## | 2 | 32-bit two's complement integer | 4 |
## | 3 | 20-bit floating point (exponent word + 4 mantissa words) | 10 per 4 samples |
## | 4 | IEEE single | 4 |
## | 5 | IEEE double | 8 |
##
## Every 16, 32 and 64-bit unit is stored in the file's byte order (set by
## the File Descriptor Block ID). Format 3 is SEG-2's own variant of SEG-D
## 8015: the exponent of sample k of a group is bits 4k..4k+3 of the first
## word (sample 1 in the low nibble of the low byte), and each mantissa word
## is a 15-bit one's complement *integer* with a sign bit, so a value is
## `mantissa * 2^exponent` (at most 32767 * 2^15). No format-3 sample file
## exists yet; `twosComplement` reads the mantissas as two's complement, for
## writers that use it. `encodeSamples` is the inverse. This module has
## no Arraymancer dependency.

import std/[math, options]
import ../common/[endians, errors]
import ../private/bytestore
export options

type
  Seg2SampleFormat* = enum
    ## A SEG-2 sample format, by its code (Trace Descriptor Block byte 12).
    s2Int16 = 1 ## 16-bit two's complement integer.
    s2Int32 = 2 ## 32-bit two's complement integer.
    s2Float20 = 3 ## 20-bit floating point: 4 samples in 10 bytes.
    s2Float32 = 4 ## IEEE single.
    s2Float64 = 5 ## IEEE double.

  Seg2SampleType* = float32 | float64 ## Sample types the codecs decode into.

func toSeg2Format*(code: int): Option[Seg2SampleFormat] =
  ## The sample format of a format code; none for codes outside 1..5.
  if code in ord(low(Seg2SampleFormat)) .. ord(high(Seg2SampleFormat)):
    some(Seg2SampleFormat(code))
  else:
    none(Seg2SampleFormat)

func dataBytes*(f: Seg2SampleFormat, samples: int): int =
  ## Bytes holding `samples` samples (without the Data Block's padding to a
  ## multiple of 4). Format 3 packs 4 samples in 10 bytes; a count that is
  ## not a multiple of 4 (spec-invalid) is rounded up to whole groups.
  case f
  of s2Int16:
    2 * samples
  of s2Int32, s2Float32:
    4 * samples
  of s2Float64:
    8 * samples
  of s2Float20:
    (samples + 3) div 4 * 10

func samplesIn*(f: Seg2SampleFormat, bytes: int): int =
  ## How many whole samples (format 3: whole groups of 4) `bytes` bytes hold.
  let b = max(bytes, 0)
  case f
  of s2Int16:
    b div 2
  of s2Int32, s2Float32:
    b div 4
  of s2Float64:
    b div 8
  of s2Float20:
    b div 10 * 4

func prefersFloat64*(f: Seg2SampleFormat): bool {.inline.} =
  ## True when float32 cannot hold the format's values without losing
  ## precision: IEEE double.
  f == s2Float64

template pow2(T: typedesc, e: uint32): untyped =
  # 2^e for e in 0..15, exact, built from the exponent bits.
  when T is float32:
    cast[float32]((127'u32 + e) shl 23)
  else:
    cast[float64](uint64(1023'u32 + e) shl 52)

proc decodeSamplesRaw*[T: Seg2SampleType](
    f: Seg2SampleFormat,
    src: openArray[byte],
    dst: var openArray[T],
    order: ByteOrder,
    twosComplement = false,
) {.raises: [].} =
  ## **Internal.** `decodeSamples` without its checks: `src` must hold the
  ## samples (and, SEG-Y, the format must suit `order`). Raises nothing, so
  ## worker threads make no exceptions (`tryDecodeEntry`).
  let n = dst.len
  if n == 0:
    return
  let s = byteBuf(src)
  let d = cast[ptr UncheckedArray[T]](addr dst[0])
  template loop(o: static ByteOrder) =
    {.push boundChecks: off, overflowChecks: off, rangeChecks: off.}
    # Lengths are checked above; the loops load through unchecked pointers.
    case f
    of s2Int16:
      for i in 0 ..< n:
        d[i] = T(loadNum[int16](s, 2 * i, o))
    of s2Int32:
      for i in 0 ..< n:
        d[i] = T(loadNum[int32](s, 4 * i, o))
    of s2Float32:
      when T is float32 and o == hostOrder:
        copyHostOrder(d, s, 4 * n)
      else:
        for i in 0 ..< n:
          d[i] = T(loadNum[float32](s, 4 * i, o))
    of s2Float64:
      when T is float64 and o == hostOrder:
        copyHostOrder(d, s, 8 * n)
      else:
        for i in 0 ..< n:
          d[i] = T(loadNum[float64](s, 8 * i, o))
    of s2Float20:
      # Groups of 4 samples in 10 bytes: a word of 4 exponent nibbles (sample 0
      # in the low nibble), then 4 mantissa words; a sample is mantissa * 2^e.
      # One's complement without a branch: a negative word is one less than its
      # value, so add the sign (0xFFFF reads as 0). The group is loaded before
      # any store, since `d` may alias `s`.
      template mant(pos: int, twos: static bool): int32 =
        let w = int32(loadNum[int16](s, pos, o))
        when twos:
          w
        else:
          w - (w shr 31)

      template groups(twos: static bool) =
        for g in 0 ..< n div 4:
          let a = 10 * g
          let e = uint32(loadNum[uint16](s, a, o))
          let m0 = mant(a + 2, twos)
          let m1 = mant(a + 4, twos)
          let m2 = mant(a + 6, twos)
          let m3 = mant(a + 8, twos)
          let v0 = T(m0) * pow2(T, e and 0xF)
          let v1 = T(m1) * pow2(T, (e shr 4) and 0xF)
          let v2 = T(m2) * pow2(T, (e shr 8) and 0xF)
          let v3 = T(m3) * pow2(T, e shr 12)
          d[4 * g] = v0
          d[4 * g + 1] = v1
          d[4 * g + 2] = v2
          d[4 * g + 3] = v3
        for i in n div 4 * 4 ..< n:
          let a = 10 * (i div 4)
          let k = i mod 4
          let e = (uint32(loadNum[uint16](s, a, o)) shr (4 * k)) and 0xF
          d[i] = T(mant(a + 2 + 2 * k, twos)) * pow2(T, e)

      if twosComplement:
        groups(true)
      else:
        groups(false)
    {.pop.}

  if order == boLittle:
    loop(boLittle)
  else:
    loop(boBig)

proc decodeSamples*[T: Seg2SampleType](
    f: Seg2SampleFormat,
    src: openArray[byte],
    dst: var openArray[T],
    order: ByteOrder,
    twosComplement = false,
) =
  ## Decodes `dst.len` samples of format `f`, stored in `order`, from the
  ## start of `src`. `twosComplement` reads format-3 mantissas as two's
  ## complement instead of the spec's one's complement. Raises
  ## `SegTruncatedError` if `src` is shorter than `dataBytes(f, dst.len)`.
  let n = dst.len
  let need = dataBytes(f, n)
  if src.len < need:
    raiseTruncated(
      "trace data has " & $src.len & " bytes, " & $need & " needed for " & $n &
        " samples"
    )
  if n == 0:
    return
  decodeSamplesRaw(f, src, dst, order, twosComplement)

proc toInt(x: float64, lo, hi: int64, i: int): int64 =
  # `x` rounded to the nearest integer; raises when it is NaN or outside lo..hi.
  if x.isNaN:
    raiseFormat("sample " & $i & " is NaN, which an integer format cannot hold")
  let r = round(x)
  if r < float64(lo) or r > float64(hi):
    raiseFormat("sample " & $i & " = " & $x & " does not fit " & $lo & ".." & $hi)
  int64(r)

func float20Word(m: int, twosComplement: bool): uint16 {.inline.} =
  # A format-3 mantissa word for |m| <= 32767 (negative zero is never written).
  if m >= 0:
    uint16(m)
  elif twosComplement:
    cast[uint16](int16(m))
  else:
    not uint16(-m) # one's complement

proc float20Parts(x: float64, i: int): (int, int) =
  # (exponent, mantissa) of a format-3 sample: the smallest exponent whose
  # mantissa, rounded to nearest, fits 15 bits.
  if x.isNaN:
    raiseFormat("sample " & $i & " is NaN, which format 3 cannot hold")
  for e in 0 .. 15:
    let m = round(x / float64(1 shl e))
    if abs(m) <= 32767:
      return (e, int(m))
  raiseFormat("sample " & $i & " = " & $x & " exceeds format 3's range (32767 * 2^15)")

proc encodePlain[T: Seg2SampleType](
    f: Seg2SampleFormat,
    src: openArray[T],
    dst: var openArray[byte],
    order: ByteOrder,
    twosComplement: bool,
) =
  # One sample at a time through the checked accessors: format 3, and every
  # trace a kernel of `encodeSamples` flags, for its error (it names the
  # first sample that does not fit).
  let n = src.len
  template loop(o: static ByteOrder) =
    case f
    of s2Int16:
      for i in 0 ..< n:
        putNum(dst, 2 * i, int16(toInt(float64(src[i]), -32768, 32767, i)), o)
    of s2Int32:
      for i in 0 ..< n:
        putNum(
          dst,
          4 * i,
          int32(toInt(float64(src[i]), int64(low(int32)), int64(high(int32)), i)),
          o,
        )
    of s2Float32:
      for i in 0 ..< n:
        putNum(dst, 4 * i, float32(src[i]), o)
    of s2Float64:
      for i in 0 ..< n:
        putNum(dst, 8 * i, float64(src[i]), o)
    of s2Float20:
      for g in 0 ..< (n + 3) div 4:
        var e = 0'u16
        for k in 0 .. 3:
          let i = 4 * g + k
          var w = 0'u16
          if i < n:
            let (ex, m) = float20Parts(float64(src[i]), i)
            e = e or (uint16(ex) shl (4 * k))
            w = float20Word(m, twosComplement)
          putNum(dst, 10 * g + 2 + 2 * k, w, o)
        putNum(dst, 10 * g, e, o)

  if order == boLittle:
    loop(boLittle)
  else:
    loop(boBig)

when defined(gcc):
  # The integer kernels round and clamp without a branch; gcc vectorizes
  # them only when it need not keep the floating-point exception flags as
  # the scalar code would raise them (its default). The values do not
  # depend on it. This C file only.
  {.localPassC: "-fno-trapping-math".}

{.push boundChecks: off, overflowChecks: off, rangeChecks: off.}

proc encodeKernel[T: Seg2SampleType](
    f: Seg2SampleFormat, src: openArray[T], dst: var openArray[byte], order: ByteOrder
): bool {.raises: [].} =
  # The loops of `encodeSamples`, which has checked that `dst` holds the
  # `src.len > 0` samples: unchecked stores, the byte order a constant, as
  # the decoders. True when `encodePlain` must do the trace instead (then
  # `dst` holds clamped values). It raises nothing, so the compiler puts no
  # error check into the loops.
  let n = src.len
  let s = cast[ptr UncheckedArray[T]](addr src[0])
  let d = cast[ByteBuf](addr dst[0])
  var redo = 0 # or-ed flags, no branch per sample
  template loop(o: static ByteOrder) =
    template ints(I: typedesc, put: untyped) =
      # Rounded to nearest, halves away from zero. A value outside `I` (or
      # NaN) is only flagged here, and stored clamped.
      const a = float64(low(I))
      const b = float64(high(I))
      for i {.inject.} in 0 ..< n:
        let r = roundAway(float64(s[i]))
        redo = redo or (ord(not (r >= a)) or ord(not (r <= b)))
        let k {.inject.} = I(truncToInt32(max(a, min(r, b))))
        put

    case f
    of s2Int16:
      ints(int16):
        storeNum(d, 2 * i, k, o)
    of s2Int32:
      ints(int32):
        storeNum(d, 4 * i, k, o)
    of s2Float32:
      when T is float32 and o == hostOrder:
        copyMem(d, s, 4 * n)
      else:
        for i in 0 ..< n:
          storeNum(d, 4 * i, float32(s[i]), o)
    of s2Float64:
      when T is float64 and o == hostOrder:
        copyMem(d, s, 8 * n)
      else:
        for i in 0 ..< n:
          storeNum(d, 8 * i, float64(s[i]), o)
    of s2Float20:
      redo = 1

  if order == boLittle:
    loop(boLittle)
  else:
    loop(boBig)
  redo != 0

proc encodeSamples*[T: Seg2SampleType](
    f: Seg2SampleFormat,
    src: openArray[T],
    dst: var openArray[byte],
    order: ByteOrder,
    twosComplement = false,
) =
  ## Encodes `src` as format `f`, stored in `order`, into the start of `dst`
  ## (at least `dataBytes(f, src.len)` bytes). Integer formats round to
  ## nearest; format 3 picks per sample the smallest exponent that holds the
  ## rounded mantissa (so integers up to 32767 are exact), with one's
  ## complement mantissas unless `twosComplement`, and zero-fills a last
  ## partial group. Raises `SegFormatError` for a value the format cannot
  ## hold (NaN or out of range in an integer format or format 3) and
  ## `ValueError` when `dst` is too short.
  let n = src.len
  let need = dataBytes(f, n)
  if dst.len < need:
    raise newException(
      ValueError,
      "the destination has " & $dst.len & " bytes, " & $need & " needed for " & $n &
        " samples",
    )
  if n > 0 and encodeKernel(f, src, dst, order):
    encodePlain(f, src, dst, order, twosComplement)

{.pop.}
