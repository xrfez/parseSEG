## Resolution of the effective SEG-Y sample interval for decoded and raw headers.

import ../segy/binheader

func usesBinaryInterval*(major: uint8, binary: SegyBinaryHeader): bool {.inline.} =
  ## Whether the fixed-length flag makes the binary interval authoritative.
  major >= 1 and binary.fixedLengthTraces == 1

func knownInterval*(dt: float64): float64 {.inline.} =
  ## Represents a missing SEG-Y interval as NaN for the indexed API.
  if dt == 0: NaN else: dt

template resolveTraceInterval*(
    fixed: bool, binaryUs, extUs: float64, stdUs: uint16
): float64 =
  ## The fixed-length binary interval, usable Extension 1 interval, standard
  ## trace interval or binary fallback, in that order. Header reads are lazy.
  if fixed:
    binaryUs
  else:
    let extended = extUs
    if usableExtInterval(extended):
      extended
    else:
      let standard = stdUs
      if standard != 0:
        float64(standard)
      else:
        binaryUs
