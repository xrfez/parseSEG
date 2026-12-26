## The SEG-2 converters' shared state (`convert/toseg2`, `convert/tosegd`):
## information-loss notes, inexact traces, unmapped trace strings, progress.

import std/[math, strutils]
import ../common/[errors, diagnostics]
import ../model/traceindex
import ../version
import ./[decodeentry, progressticker]
from ./mapguard import StopCause, statusNote

type
  Seg2Note* = enum
    # Kinds of information a conversion drops; each is noted once.
    snSegyHeaders
    snSegyExtended
    snSegyTrailer
    snSegyExtensions
    snSegdHeaders
    snSegdGeneral
    snSegdTrailer
    snSegdExtensions
    snTraceSort
    snIntervalRounded
    snDelayRounded
    snLocalCoordinates
    snReordered
    snNoInterval
    snSegdUnknownDelay

  Seg2Conv* = object
    log*: DiagLog
    seen*: set[Seg2Note]
    loc*: Location
    inexact*, firstInexact*: int
    unmapped*: seq[string] ## Keywords without a slot, in order of first sight.
    tk*: ProgressTicker ## The writing pass's progress.

const ConverterName* = "parseSEG " & PackageVersion

proc note*(c: var Seg2Conv, kind: Seg2Note, msg: string) =
  if kind notin c.seen:
    c.seen.incl kind
    c.log.report(sevInfo, dcValidation, msg, loc = c.loc)

proc inexactTrace*(c: var Seg2Conv, trace: int) =
  if c.inexact == 0:
    c.firstInexact = trace
  inc c.inexact

proc reportInexact*(c: var Seg2Conv, what: string) =
  if c.inexact > 0:
    c.log.report(
      sevWarning,
      dcValidation,
      $c.inexact & " traces (the first is trace " & $c.firstInexact &
        ") could not be written exactly in " & what & "; choose a wider format",
      loc = c.loc,
    )

proc unmappedKey*(c: var Seg2Conv, key: string) =
  let k = key.toUpperAscii
  if k notin c.unmapped:
    c.unmapped.add k

proc reportUnmapped*(c: var Seg2Conv, target: string) =
  if c.unmapped.len > 0:
    c.log.report(
      sevInfo,
      dcValidation,
      "SEG-2 trace strings with no " & target & " slot " & "are not carried: " &
        c.unmapped.join(", "),
      loc = c.loc,
    )

func finite*(x: float64): bool {.inline.} =
  not (x.isNaN or x == Inf or x == -Inf)

proc tickTrace*(c: var Seg2Conv, f: SeismicFile, k: int) =
  # Progress after `k` of the file's traces; raises when cancelled.
  if not c.tk.tick(int64(k) * f.mappedSize div max(f.len, 1)):
    raiseCancelled()

proc reportCut*(log: var DiagLog, f: SeismicFile, loc: Location) {.raises: [].} =
  # A fatal diagnostic when reads of `f` stopped while it was converted
  # (`stopCause`, which asks the OS once): another program cut it short, or
  # a read failed. What was read past the stop is zeros or nothing, so the
  # output is not kept; the line says only what happened to the source: who
  # owns the output knows what became of it. Nothing more when the log is
  # already fatal: a conversion that ended for another cause keeps that cause.
  if not log.isFatal:
    case f.stopCause
    of scReadFailed:
      log.report(
        sevFatal,
        dcIo,
        "a read of " & f.path & " failed while it was converted " &
          "(an I/O error: a network share or disk that failed" & f.unsafeGuard.statusNote &
          ")",
        loc = loc,
      )
    of scShrink:
      log.report(
        sevFatal,
        dcTruncated,
        f.path & " was cut short by another program while " & "it was converted",
        loc = loc,
      )
    of scNone:
      discard

proc closeQuietly*(f: var SeismicFile) {.raises: [].} =
  # Unmaps a read-only input; a failure there loses nothing.
  try:
    f.close()
  except CatchableError:
    discard

proc decodeFloat64*(f: SeismicFile, i: int, vals: var seq[float64]) =
  # Trace `i`'s samples as float64; raises like `decodeEntry`.
  let e = f.index.entries[i]
  # Checked before the buffer: no format packs a sample in under a byte.
  if int64(e.numSamples) > f.mappedSize:
    raiseTruncated("trace samples lie past the end of the file", e.offset)
  vals.setLen int(e.numSamples)
  if vals.len > 0:
    decodeEntry(
      f.unsafeMemory,
      f.mappedSize,
      f.unsafeGuard,
      e,
      f.index.codecs[e.record],
      cast[ptr UncheckedArray[float64]](addr vals[0]),
      vals.len,
      cache = f.unsafeCache,
    )

proc reportFailure*(c: var Seg2Conv, f: SeismicFile, e: ref CatchableError) =
  # The conversion of `f` ended with `e`: a cancel, else the source's stop
  # when its reads stopped (a read past the stop raises a generic error),
  # else `e` itself.
  if e of SegCancelledError:
    c.log.reportCancelled(c.loc.file)
  elif f.stopCause != scNone:
    c.log.reportCut(f, c.loc)
  else:
    c.log.report(
      sevFatal, (if e of IOError: dcIo else: dcValidation), e.msg, loc = c.loc
    )
