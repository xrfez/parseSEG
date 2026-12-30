## In-place header edits on disk, with an undo journal.
##
## Updating positions, coordinates or statics in place is far faster than
## re-exporting a file. A `HeaderEditor` maps the file read-write, locates a
## header through the trace index, and changes one field at a time:
##
## ```nim
## var ed = openEditor("line.sgy")              # journal: line.sgy.edits.nif
## discard ed.setTraceField(17, "trace.sourceX", 512_300)
## discard ed.setFileField("binary.sampleInterval", 2000)
## ed.close()
## echo rollbackJournal("line.sgy", "line.sgy.edits.nif")  # undo everything
## ```
##
## A file already open (`openSeismic`) is taken over with `openEditor(f)`,
## which keeps its index (joined keys included); `release` hands it back.
##
## Every edit is checked and journaled before a byte changes:
## - the field is encoded with the library's own field codecs, so a value
##   that does not fit the field's width, BCD digits, nibble or range is
##   refused;
## - fields that size the file's structure (sample counts, formats, header
##   and extension counts, channel set references, revision and byte-order
##   fields) are refused: such changes need a full rewrite;
## - only the bytes that change are written; a no-op edit writes nothing;
## - the journal entry (offset, original bytes, new bytes) is appended and
##   flushed before the map is written, so an interrupted session can still
##   be rolled back.
##
## A refused edit returns false and leaves a diagnostic in `log` (the first
## 1000 of a session; the rest are counted); it never raises. A journal
## entry that cannot be written or synced to disk refuses its edit (and, in
## a batch, every edit not yet on the map): the map is written only after
## its journal entry is safely on disk, and the entries of refused edits are
## cut from the journal again (if that fails, the editor refuses all further
## edits). The journal sync is the commit point: a shrink or failed read
## found before an edit's (or a batch's) first write drops it whole; one a
## write meets leaves it in the journal, unwritten (see `endBatch`). Either
## way editing stops until the file is opened again. Not available on tape
## (there is no map); `contiguous` sources only.
##
## Fields are named `<block>.<field>`, with the field names of the header
## types:
##
## - SEG-Y: `binary` (`setFileField(name, value)`), `trace` and `ext1` (Trace
##   Header Extension 1);
## - SEG-D: `trace` (demux header) and `ext1` (THE#1, in the Rev 1/2 or Rev 3
##   layout of its record), and via `setRecordField` `gh1` and, for Rev 1/2,
##   `gh3`, `gh4`, ... (source headers).
##
## The SEG-Y textual header is not one of those blocks. `replaceTextHeader`
## replaces its 3200 bytes in place, after a tape label when the file has
## one, journaled like a field edit. More than 40 lines, a line longer than
## 80 characters, a control character, or an encoding the reader would not
## detect, raises `ValueError` before any byte changes. So does a textual
## header at byte zero that the reader would take for a tape label.
##
## The journal is NIF, one entry per line, so it can be read back even when
## the last line was cut short:
##
## ```
## (session (file "line.sgy") (size 2051200))
## (edit 3816 "0007d000" "0007d0f0" "trace 0 trace.sourceX")
## ```
##
## Stored keys (`openSeismic(keys = true)`) follow the edits: a trace,
## record or keyed binary field edit refreshes the keys of the traces it
## touches once its bytes are on the map, including when a full batch writes
## automatically. The refresh bumps `keysRevision` when the keys change.
## Keys a join wrote (`applyGeometry`,
## `applySurvey`: `TraceIndex.joinedTraces`, by `JoinGroup`) keep their joined
## values. When a header edit moves an unjoined end, a joined offset or
## midpoint is derived again if both ends are known. All unmarked keys
## follow the headers.
##
## `rollbackJournal` undoes a journal (newest first), `applyJournal` replays
## it (oldest first); their editor forms do it on the open file and refresh
## its cached headers and keys. Both check each location first: bytes that
## already hold the target are skipped, and so are the bytes of an edit that
## was journaled but never written (an interrupted session), also where that
## edit overlaps or abuts an earlier one. Bytes that hold none of the values
## the journal's edits gave them are a conflict, logged and left alone.

import std/[algorithm, macros, math, options, os, sets, strutils, tables]
when defined(posix):
  import std/posix
import ../common/[endians, errors, diagnostics, fieldlayout, niftext]
import ../segy/[reader as segyreader]
import ../segd/[reader as segdreader]
import ./[traceindex, headerfields]
import ../private/[fieldaccess, readcache]
from ../private/mapguard import statusNote
from ../private/textlabel import tapeLabelReadBackFault
import ../private/sharedfile

type
  JournalFile = object
    ## The open journal: closed when it goes, so an editor dropped without
    ## `close` does not leak its descriptor (the file unmaps on its own).
    f: File

  HeaderEditor* = object
    ## An open file with its journal. Call `close` to flush both.
    ##
    ## Edits are size-preserving and validated. Each is journaled, and synced
    ## to disk, before it is written: an edit whose journal entry cannot be
    ## synced is refused and the entry cut from the journal; when that fails
    ## too, the editor refuses every further edit. `beginBatch` shares one
    ## sync among many edits. The stored keys follow the edits, except values
    ## a survey join wrote, which are kept.
    ## Without stored keys, a trace interval edit reads only the edited trace
    ## headers. A single-trace file reports that trace's interval. In a file
    ## with multiple traces, an unknown interval stays unknown through
    ## trace-only edits.
    file: SeismicFile ## See `file`.
    log: DiagLog ## See `log`.
    journalPath: string ## See `journalPath`.
    journal: JournalFile ## Unbuffered: entries wait in `unsynced` (see `syncJournal`).
    unsynced: string ## Journal lines not yet written and synced.
    journalDead: bool ## The journal could not be cut back after a failed write.
    landed: int ## Journaled edits written to the file.
    unwritten: int
      ## Journaled (synced) edits a write did not bring to the file: an I/O
      ## error, or a write that met the stop and those after it not tried.
    missWhy: string ## Why the last unwritten edit did not reach the file.
    batched: int
      ## Spans ever taken into a batch: a caller tells an edit the editor
      ## took, whose call failed only at the flush it caused, from a refused one.
    stopLogged: bool ## `log` says why editing stopped.
    refusals: int ## Refused edits; the first `MaxRefusalsLogged` are in `log`.
    stale: seq[int]
      ## Traces edited in the batch: their keys are refreshed when it is written.
    staleRecords: seq[StaleRecord]
      ## SEG-D record headers edited in the batch: the index's copies, and the
      ## keys of the records' traces, are refreshed when it is written.
    intervalBase: float64 = NaN
      ## Shared interval at open or after the last binary interval edit.
    intervalDeviations: HashSet[int]
      ## Edited traces whose intervals differ from `intervalBase`.
    intervalStale: HashSet[int] ## Trace interval edits awaiting refresh.
    batch: bool ## Inside `beginBatch` / `endBatch`.
    pending: seq[PendingWrite] ## Batched writes, journaled but not yet on the map.
    pendingPages: Table[int64, seq[int32]]
      ## `pending` indices by the 4 KiB pages their bytes touch, so an edit
      ## finds the pending writes under its block without a scan.

  PendingWrite = object
    at: int64
    bytes: seq[byte]

  StaleRecord = object
    record: int
    blk: BlockRef ## The general header block that was edited.

proc `=destroy`(j: JournalFile) =
  if j.f != nil:
    try:
      j.f.close()
    except CatchableError:
      discard

proc `=copy`(dst: var JournalFile, src: JournalFile) {.error.}
proc `=dup`(src: JournalFile): JournalFile {.error.}

const
  MaxJournalLine = 1 shl 16 ## Longer journal lines are malformed.
  MaxRepeats = 5
    ## Journal diagnostics of one kind logged per call; the rest are counted.
  MaxRefusalsLogged = 1000
    ## Refused edits an editor logs; the rest are counted (a script retrying
    ## a refused edit per trace would grow the log with the file).

# ---------------------------------------------------------------- journal --

func hexOf(b: openArray[byte]): string =
  # Two lowercase digits per byte, from a table: `toHex` and `toLowerAscii`
  # allocate two strings per byte (57 % of a geometry write-back).
  const digits = "0123456789abcdef"
  result = newString(2 * b.len)
  for i, x in b:
    result[2 * i] = digits[int(x shr 4)]
    result[2 * i + 1] = digits[int(x and 15)]

when defined(windows):
  proc c_fileno(f: File): cint {.importc: "_fileno", header: "<stdio.h>".}
  proc c_chsize(fd: cint, size: int64): cint {.importc: "_chsize_s", header: "<io.h>".}

proc journalSize(f: File): int64 =
  # The journal's size on disk; -1 if it cannot be told.
  when defined(posix):
    var st: Stat
    if fstat(getFileHandle(f), st) != 0:
      -1'i64
    else:
      int64(st.st_size)
  else:
    try:
      f.getFileSize
    except IOError:
      -1'i64

proc cutJournal(f: File, size: int64): bool =
  # Truncates the journal back to `size` bytes (it is unbuffered, so no
  # stdio buffer holds anything to write later).
  when defined(posix):
    ftruncate(getFileHandle(f), Off(size)) == 0
  elif defined(windows):
    c_chsize(c_fileno(f), size) == 0
  else:
    false

when defined(windows):
  proc commitFd(fd: cint): cint {.importc: "_commit", header: "<io.h>".}

proc syncJournal(ed: var HeaderEditor): bool =
  # Writes the unsynced journal lines and syncs them: they must be on disk
  # before the map is written, as mapped pages can reach the disk any time
  # after. On failure the journal is cut back to its size before them, so
  # it never keeps entries of refused edits, and the result is false. When
  # it cannot be cut back, the editor refuses every further edit.
  if ed.unsynced.len == 0:
    return true
  if ed.journalDead:
    ed.unsynced.setLen 0
    return false
  let f = ed.journal.f
  let mark = journalSize(f)
  var ok = mark >= 0
  if ok:
    try:
      ok = f.writeBuffer(addr ed.unsynced[0], ed.unsynced.len) == ed.unsynced.len
    except IOError:
      ok = false
  when defined(posix):
    if ok:
      ok = fsync(getFileHandle(f)) == 0
  elif defined(windows):
    # The journal is unbuffered, so the bytes are with the OS: `_commit`
    # (`FlushFileBuffers`) puts them on the device, as `fsync` does.
    if ok:
      ok = commitFd(cint(getFileHandle(f))) == 0
  ed.unsynced.setLen 0
  if not ok and mark >= 0 and not cutJournal(f, mark):
    ed.journalDead = true
    ed.log.report(
      sevError,
      dcIo,
      "the journal " & ed.journalPath & " could not be cut " &
        "back after a failed write: it may end in entries of refused edits (remove them " &
        "before applying it); no further edits are made",
      loc = Location(file: ed.file.path),
    )
  ok

proc journalLine(ed: var HeaderEditor, line: string) =
  # Adds a journal line; outside a batch it is synced at once, in a batch the
  # sync waits for `flushBatch` (the map is written only after it). Raises
  # `IOError` when the line cannot be written or synced.
  ed.unsynced.add line
  ed.unsynced.add '\n'
  if not ed.batch and not ed.syncJournal():
    raise newException(IOError, "cannot write or sync the journal " & ed.journalPath)

const MaxPending = 4096 ## Batched edits held before a flush.

proc dropPending(ed: var HeaderEditor) =
  # None of the pending spans reached the map, nor will: they and the
  # refreshes they would have caused go.
  ed.unsynced.setLen 0
  ed.intervalStale.clear()
  ed.pending.setLen 0
  ed.pendingPages.clear()
  ed.stale.setLen 0
  ed.staleRecords.setLen 0

func stopCode(cause: StopCause): DiagCode =
  if cause == scShrink: dcTruncated else: dcIo

proc refreshStopped(ed: var HeaderEditor): bool =
  # The stop is recorded (no system call): a refresh stores nothing more,
  # as what it read may be the zeros past it. Said once.
  result = ed.file.stopSeen
  if result and not ed.stopLogged:
    ed.stopLogged = true
    let cause = ed.file.stopCause
    ed.log.report(
      sevError,
      cause.stopCode,
      $cause & "; the edits reached the file, but the " &
        "index's copies of their headers and keys were not refreshed; open the file again " &
        "before editing",
      loc = Location(file: ed.file.path),
    )

proc refreshEditedIntervals(ed: var HeaderEditor) =
  if ed.intervalStale.len > 0:
    if ed.file.hasKeys:
      ed.file.refreshSegyInterval()
    elif not ed.file.stopSeen and (ed.file.len == 1 or not ed.intervalBase.isNaN):
      try:
        var shared = ed.intervalBase
        for trace in ed.intervalStale:
          let dt = ed.file.segyIntervalOf(trace, readAhead = false)
          if ed.file.len == 1:
            shared = dt
          elif dt == ed.intervalBase:
            ed.intervalDeviations.excl trace
          else:
            ed.intervalDeviations.incl trace
        ed.file.mindex.segyIntervalUs =
          if ed.intervalDeviations.len == 0: shared else: NaN
      except IOError, SegTruncatedError:
        discard # Keep the last shared interval if readback stops.
    reset ed.intervalStale

proc resetSharedInterval(ed: var HeaderEditor) =
  ed.file.refreshSegyInterval()
  ed.intervalBase = ed.file.index.segyIntervalUs
  reset ed.intervalDeviations

proc refreshStale(ed: var HeaderEditor) =
  # The keys of the traces edited since the last refresh, from the map
  # (`refreshKeys` stores none once the stop is recorded).
  if ed.stale.len == 0:
    return
  ed.stale.sort()
  var u = newSeqOfCap[int](ed.stale.len)
  for t in ed.stale:
    if u.len == 0 or u[^1] != t:
      u.add t
  ed.stale.setLen 0
  discard ed.file.refreshKeys(u)
  discard ed.refreshStopped()

func readyToRefresh(ed: HeaderEditor): bool {.inline.} =
  not ed.batch or ed.pending.len == 0

proc keysChanged(ed: var HeaderEditor, trace: int) =
  # Trace `trace`'s headers changed: refresh its keys now, or when the batch
  # reaches the map.
  if trace < 0 or not ed.file.hasKeys:
    return
  ed.stale.add trace
  if ed.readyToRefresh:
    ed.refreshStale()

func recordTraces(ix: TraceIndex, record: int): Slice[int] =
  # The traces of SEG-D record `record`. The entries are in file order,
  # record after record, so they are one run, found by binary search: a scan
  # of every entry per edited record made 500 record edits take 3 s.
  let r = uint32(record)
  var (lo, hi) = (0, ix.entries.len)
  while lo < hi:
    let mid = (lo + hi) shr 1
    if ix.entries[mid].record < r:
      lo = mid + 1
    else:
      hi = mid
  result.a = lo
  hi = ix.entries.len
  while lo < hi:
    let mid = (lo + hi) shr 1
    if ix.entries[mid].record <= r:
      lo = mid + 1
    else:
      hi = mid
  result.b = lo - 1

proc refreshRecords(ed: var HeaderEditor) =
  # The record headers edited since the last refresh, now on the map: the
  # index's copies of the blocks, and the records' traces for `refreshStale`.
  # A flush that met a stop does not reach here. A read-back can still meet a
  # stop the size check missed; then nothing from that decode is stored.
  if ed.staleRecords.len == 0:
    return
  ed.staleRecords.sort(
    proc(a, b: StaleRecord): int =
      cmp(a.record, b.record)
  )
  let mem = ed.file.unsafeMemory
  var last = -1
  var held: Hold
  for s in ed.staleRecords:
    let (a, z) = (int(s.blk.offset), int(s.blk.offset) + s.blk.size - 1)
    try:
      ed.file.holdBytes(held, s.blk.offset, s.blk.offset + s.blk.size)
    except IOError as e:
      # Unmapped: the edited header cannot be read back; its copy in the
      # index stays as it was (the file has the edit). A failed read is the
      # stop: said as one.
      if not ed.refreshStopped():
        ed.log.report(
          sevWarning,
          dcIo,
          e.msg,
          s.blk.offset,
          Location(file: ed.file.path, record: s.record),
        )
      continue
    if s.blk.kind == hbSegdGh1:
      let gh1 = decodeBlock[SegdGeneralHeader1](mem.toOpenArray(a, z))
      if not ed.file.stopSeen:
        ed.file.mindex.segdRecords[s.record].gh1 = gh1
    else:
      let src = decodeBlock[SegdGeneralHeaderN](mem.toOpenArray(a, z))
      if not ed.file.stopSeen:
        ed.file.mindex.segdRecords[s.record].sourceHeaders[s.blk.sourceIndex] = src
    if s.record != last and ed.file.hasKeys:
      for t in ed.file.index.recordTraces(s.record):
        ed.stale.add t
    last = s.record
  ed.staleRecords.setLen 0

proc admitRefusal(ed: var HeaderEditor): bool {.gcsafe, raises: [].}

proc unjournal(ed: var HeaderEditor, mark: int64) =
  # Cuts the journal back to `mark`, its size before entries that were synced
  # but must not stand (editing stopped before their first write), so a later
  # `applyJournal` cannot write them. When it cannot be cut back, the editor
  # refuses every further edit.
  let f = ed.journal.f
  var ok = mark >= 0 and cutJournal(f, mark)
  when defined(posix):
    if ok:
      ok = fsync(getFileHandle(f)) == 0
  elif defined(windows):
    if ok:
      ok = commitFd(cint(getFileHandle(f))) == 0
  if not ok:
    ed.journalDead = true
    ed.log.report(
      sevError,
      dcIo,
      "the journal " & ed.journalPath & " could not be cut " &
        "back after editing stopped: it may end in entries of edits never written (remove " &
        "them before applying it); no further edits are made",
      loc = Location(file: ed.file.path),
    )

proc stopped(ed: var HeaderEditor, mark = -1'i64, edit = false): bool =
  # Probes the stop (one size check): all views of this open, including a
  # prefetcher on a previous map, can stop the editor, and a retry that
  # works never resumes editing. On a stop the pending batch is dropped
  # whole: its journal lines are never written, or, found after their sync
  # (`mark`: the journal's size before it), cut back out. Logged once, and
  # again for each refused edit (`edit`) and each batch dropped.
  let cause = ed.file.stopCause
  if cause != scNone:
    if mark >= 0:
      ed.unjournal(mark)
    let n = ed.pending.len
    ed.dropPending()
    if (edit or n > 0 or not ed.stopLogged) and ed.admitRefusal():
      let dropped =
        if n > 0:
          ". Pending edits were discarded (" & $n & ")"
        else:
          ""
      ed.log.report(
        sevError,
        cause.stopCode,
        $cause & dropped & "; open the file again before editing",
        loc = Location(file: ed.file.path),
      )
    ed.stopLogged = true
    result = true

proc reportUnwritten(ed: var HeaderEditor, n, total: int, why: string, code: DiagCode) =
  # The one line of writes after the journal sync that did not reach the file.
  ed.unwritten += n
  ed.missWhy = why
  ed.log.report(
    sevError,
    code,
    ed.file.path & ": " & $n & " of " & $total & " edits did " & "not reach the file: " &
      why & " (the journal has them)",
    loc = Location(file: ed.file.path),
  )

proc flushBatch(ed: var HeaderEditor): bool =
  # The batch's settlement: one sync for its journal lines, then the writes.
  # A stop found before the first write (the probes before and after the
  # sync) or a failed sync drops the batch whole: no span reaches the file
  # or the journal. The sync is the commit point: from there each span lands
  # or stays unwritten in the journal. A write that meets the stop (a mapped
  # write faults, an unmapped one's hold finds the file shorter) leaves it
  # and those not tried unwritten, says so in one line, refreshes nothing and
  # makes the result false. A plain write error misses only its own span.
  if ed.stopped():
    return false
  result = true
  if ed.pending.len > 0:
    let mark = journalSize(ed.journal.f)
    if not ed.syncJournal():
      ed.log.report(
        sevError,
        dcIo,
        "the journal " & ed.journalPath & " cannot be synced; " & $ed.pending.len &
          " batched edits were not written",
        loc = Location(file: ed.file.path),
      )
      ed.dropPending()
      return false
    if ed.stopped(mark):
      return false
    let total = ed.pending.len
    var missed = 0
    var why = ""
    var i = 0
    var stop = false
    while i < total and not stop:
      let w = ed.file.writeFileBytes(
        ed.pending[i].at, addr ed.pending[i].bytes[0], ed.pending[i].bytes.len
      )
      stop = ed.file.stopSeen # this write met it: counted with those not tried
      if not stop:
        if w.len > 0:
          inc missed
          why = w
        else:
          inc ed.landed
        inc i
    var code = dcIo
    if stop:
      let cause = ed.file.stopCause
      missed += total - i
      why = $cause
      code = cause.stopCode
    if missed > 0:
      ed.reportUnwritten(missed, total, why, code)
    ed.pending.setLen 0
    ed.pendingPages.clear()
    if stop:
      ed.stopLogged = true
      return false # nothing is read back after the stop
  # The setter that fills the batch tracks and refreshes its edit on return.
  ed.refreshRecords()
  ed.refreshStale()
  ed.refreshEditedIntervals()
  discard ed.refreshStopped()

const PageShift = 12

proc pendingUnder(ed: HeaderEditor, at: int64, size: int): seq[int32] =
  # The pending writes overlapping `at ..< at + size`, oldest first.
  if size <= 0 or ed.pending.len == 0:
    return
  for page in (at shr PageShift) .. ((at + size - 1) shr PageShift):
    for i in ed.pendingPages.getOrDefault(page):
      let p = ed.pending[i]
      if at < p.at + p.bytes.len and p.at < at + size and i notin result:
        result.add i
  result.sort()

proc overlapsPending(ed: HeaderEditor, at: int64, size: int): bool =
  ed.pendingUnder(at, size).len > 0

proc addPending(ed: var HeaderEditor, at: int64, bytes: openArray[byte]) =
  let i = int32(ed.pending.len)
  ed.pending.add PendingWrite(at: at, bytes: @bytes)
  for page in (at shr PageShift) .. ((at + bytes.len - 1) shr PageShift):
    ed.pendingPages.mgetOrPut(page, @[]).add i

proc currentBytes(ed: HeaderEditor, at: int64, size: int): seq[byte] =
  # The bytes `at ..< at + size` as edited so far: the map, with the batch's
  # pending writes laid over it in order.
  let mem = ed.file.unsafeMemory
  result = newSeq[byte](size)
  var held: Hold
  ed.file.holdBytes(held, at, at + size)
  if size > 0:
    copyMem(addr result[0], addr mem[at], size)
  for i in ed.pendingUnder(at, size):
    let p = ed.pending[i]
    let a = max(at, p.at)
    let b = min(at + size, p.at + p.bytes.len)
    copyMem(addr result[a - at], addr p.bytes[a - p.at], b - a)

proc admitRefusal(ed: var HeaderEditor): bool =
  # Counts a refused edit; true while it is one of the first
  # `MaxRefusalsLogged`, which the caller logs. The first one past them is
  # announced once.
  inc ed.refusals
  result = ed.refusals <= MaxRefusalsLogged
  if ed.refusals == MaxRefusalsLogged + 1:
    ed.log.report(
      sevInfo,
      dcValidation,
      "more than " & $MaxRefusalsLogged & " edits were " &
        "refused; further refusals are counted, not logged (each still returns false)",
      loc = Location(file: ed.file.path),
    )

proc countRefusals(ed: var HeaderEditor) =
  # At the end of the session: how many refusals `log` does not hold.
  if ed.refusals > MaxRefusalsLogged:
    ed.log.report(
      sevInfo,
      dcValidation,
      $(ed.refusals - MaxRefusalsLogged) & " refused edits were not logged",
      loc = Location(file: ed.file.path),
    )
    ed.refusals = 0

proc beginBatch*(ed: var HeaderEditor) =
  ## Starts a batch: edits are journaled at once but synced and written to the
  ## map together, up to 4096 at a time (one fsync instead of one per edit).
  ## The mapped bytes, stored keys and index copies of SEG-D record headers
  ## follow when the batch fills, at `endBatch` or during `setFileField`.
  ## The `current...Field` readers see pending edits at once.
  ed.batch = true

proc endBatch*(ed: var HeaderEditor): bool =
  ## Syncs the journal and writes the batch's edits; ends the batch. The
  ## journal sync is the commit point. False when the journal cannot be
  ## synced, or a shrink or read failure stopped editing before the first
  ## write: the batch is dropped whole (none of it reaches the file or the
  ## journal; an error in `log` says "Pending edits were discarded" when
  ## there were any). False too when a write meets the stop (a mapped write
  ## faults, an unmapped one finds the file shorter or unreadable): that
  ## write and those not tried stay in the journal, one error in `log` says
  ## "N of M edits did not reach the file: <cause> (the journal has them)",
  ## nothing is refreshed, and `close` raises `IOError` with the same words.
  ## A plain write error (unmapped: an I/O error, a network share that
  ## failed) misses only its own edit: the same line, the other edits are
  ## written, the result stays true, and `close` raises as well.
  result = ed.flushBatch()
  ed.batch = false

proc openJournal(ed: var HeaderEditor) =
  if not openShared(ed.journal.f, ed.journalPath, fmAppend, bufSize = 0):
    raise newException(IOError, "cannot open the edit journal: " & ed.journalPath)
  ed.journalLine "(session (file " & nifString(ed.file.path) & ") (size " &
    $ed.file.mappedSize & "))"

proc journalEdit(
    ed: var HeaderEditor, at: int64, old, new: openArray[byte], label: string
) =
  ed.journalLine "(edit " & $at & " \"" & hexOf(old) & "\" \"" & hexOf(new) & "\" " &
    nifString(label) & ")"

type JournalEdit* = object ## One journaled edit.
  offset*: int64 ## Byte offset in the file.
  old*, new*: seq[byte] ## The bytes before and after; the same length.
  label*: string ## What was edited, e.g. `trace 0 trace.sourceX`.
  line*: int ## Line of the entry in the journal, from 1.

proc parseString(line: string, i: var int, s: var string): bool =
  # A NIF string literal at `i` with `\hh` escapes.
  while i < line.len and line[i] == ' ':
    inc i
  if i >= line.len or line[i] != '"':
    return false
  inc i
  s = ""
  while i < line.len and line[i] != '"':
    if line[i] == '\\':
      if i + 2 >= line.len or line[i + 1] notin HexDigits or line[i + 2] notin HexDigits:
        return false
      s.add char(fromHex[int](line[i + 1 .. i + 2]))
      i += 3
    else:
      s.add line[i]
      inc i
  if i >= line.len:
    return false
  inc i
  true

func hexVal(c: char): int {.inline.} =
  # The value of a hex digit, -1 for any other character.
  case c
  of '0' .. '9':
    ord(c) - ord('0')
  of 'a' .. 'f':
    ord(c) - ord('a') + 10
  of 'A' .. 'F':
    ord(c) - ord('A') + 10
  else:
    -1

proc parseHexBytes(s: string, b: var seq[byte]): bool =
  if s.len mod 2 != 0:
    return false
  b = newSeq[byte](s.len div 2)
  for k in 0 ..< b.len:
    let (h, l) = (hexVal(s[2 * k]), hexVal(s[2 * k + 1]))
    if h < 0 or l < 0:
      return false
    b[k] = byte(h shl 4 or l)
  true

proc parseEditLine(line: string, e: var JournalEdit): bool =
  # `(edit <offset> "<old hex>" "<new hex>" "<label>")`
  const head = "(edit "
  if not line.startsWith(head):
    return false
  var i = head.len
  var j = i
  while j < line.len and line[j] in Digits:
    inc j
  if j == i or j - i > 18:
    return false
  e.offset = parseBiggestInt(line[i ..< j])
  i = j
  var old, new: string
  if not (
    parseString(line, i, old) and parseString(line, i, new) and
    parseString(line, i, e.label)
  ):
    return false
  if not (parseHexBytes(old, e.old) and parseHexBytes(new, e.new)):
    return false
  if e.old.len != e.new.len or e.old.len == 0:
    return false
  while i < line.len and line[i] == ' ':
    inc i
  i == line.len - 1 and line[i] == ')'

proc capped(
    log: var DiagLog,
    n: var int,
    severity: Severity,
    code: DiagCode,
    msg: string,
    offset: int64,
    loc: Location,
) =
  # Logs the first `MaxRepeats` problems of a kind; `n` counts them all.
  inc n
  if n <= MaxRepeats:
    log.report(severity, code, msg, offset, loc)

proc summarize(log: var DiagLog, n: int, what: string, loc: Location) =
  if n > MaxRepeats:
    log.report(
      sevInfo,
      dcValidation,
      $(n - MaxRepeats) & " more " & what & " were not logged",
      loc = loc,
    )

proc readJournal*(journalPath: string, log: var DiagLog): seq[JournalEdit] =
  ## The edits of a journal, oldest first. Malformed lines (e.g. one cut short
  ## by a crash) are logged as errors (the first few; then a count) and
  ## skipped; lines longer than 64 KB are malformed and never held whole;
  ## `(session ...)` lines are skipped. Raises `IOError` if the journal cannot
  ## be read.
  var f: File
  if not openShared(f, journalPath, fmRead):
    raise newException(IOError, "cannot open the edit journal: " & journalPath)
  defer:
    f.close()
  var bad = 0
  var lineNo = 0
  var line = ""
  var tooLong = false
  var buf {.noinit.}: array[65536, char]
  proc finish(
      line: var string,
      tooLong: var bool,
      lineNo, bad: var int,
      res: var seq[JournalEdit],
      log: var DiagLog,
      journalPath: string,
  ) {.nimcall.} =
    inc lineNo
    if tooLong or not (line.len == 0 or line.startsWith("(session ")):
      var e = JournalEdit(line: lineNo)
      if not tooLong and parseEditLine(line, e):
        res.add e
      else:
        capped(
          log,
          bad,
          sevError,
          dcValidation,
          "malformed journal line " & $lineNo & "; skipped",
          -1,
          Location(file: journalPath, field: "journal"),
        )
    line.setLen 0
    tooLong = false

  while true:
    let n = f.readChars(buf)
    if n == 0:
      break
    for k in 0 ..< n:
      let c = buf[k]
      if c == '\n':
        finish(line, tooLong, lineNo, bad, result, log, journalPath)
      elif not tooLong:
        if line.len >= MaxJournalLine:
          tooLong = true
          line.setLen 0
        elif c != '\r':
          line.add c
  if line.len > 0 or tooLong:
    finish(line, tooLong, lineNo, bad, result, log, journalPath)
  summarize(
    log, bad, "malformed journal lines", Location(file: journalPath, field: "journal")
  )

type
  ReadSpan = proc(at: int64, buf: var seq[byte]): bool {.closure, gcsafe.}
  WriteSpan = proc(at: int64, buf: seq[byte]): bool {.closure, gcsafe.}

const MaxShownBytes = 32 ## Bytes of a conflicting span quoted in its diagnostic.

proc replayOn(
    path, journalPath: string,
    size: int64,
    undo: bool,
    readAt: ReadSpan,
    writeAt: WriteSpan,
    log: var DiagLog,
) =
  # Edits whose spans share a byte form one component, replayed as a chain of
  # states: the original bytes, then the bytes after each edit in journal
  # order. The file may hold any state of the chain (a crash between the
  # journal sync and the map write leaves an earlier one) and is moved to the
  # first state (undo) or the last (apply). A component already there is
  # skipped and one that holds no state of its chain is a conflict, so both
  # operations can be repeated. Spans that only abut share no byte: they are
  # independent, and an interrupted edit beside an earlier one is no conflict.
  #
  # One pass over the edits sorted by offset, with buffers of the largest
  # component: a table entry per journaled byte took 26 KiB and 100 us per
  # trace of a geometry write-back (200 000 traces: 5.3 GiB, 21 s).
  var edits: seq[JournalEdit]
  if not log.tryRecord(
    Location(file: journalPath), (edits = readJournal(journalPath, log))
  ):
    return
  var order = newSeqOfCap[int](edits.len)
  var pastEnd = 0
  for i, e in edits:
    if e.offset + e.old.len > size:
      capped(
        log,
        pastEnd,
        sevError,
        dcInconsistent,
        "journal line " & $e.line & " lies past the end of the file; skipped",
        e.offset,
        Location(file: path, field: e.label),
      )
    else:
      order.add i
  summarize(
    log, pastEnd, "journal lines past the end of the file", Location(file: path)
  )
  order.sort(
    proc(a, b: int): int =
      result = cmp(edits[a].offset, edits[b].offset)
      if result == 0:
        result = cmp(a, b)
  )
  var conflicts = 0
  var cur, first, last: seq[byte]
  var seen: seq[bool]
  var members: seq[int]
  var i = 0
  while i < order.len:
    let lo = edits[order[i]].offset
    var hi = lo + edits[order[i]].old.len
    var j = i + 1
    while j < order.len and edits[order[j]].offset < hi:
      hi = max(hi, edits[order[j]].offset + edits[order[j]].old.len)
      inc j
    members.setLen 0
    for k in i ..< j:
      members.add order[k]
    if members.len > 1:
      members.sort() # journal order
    let n = int(hi - lo)
    cur.setLen n
    if not readAt(lo, cur):
      log.report(sevFatal, dcIo, "short read", lo, Location(file: path))
      return
    # The first state: each byte as the first edit touching it found it.
    first.setLen n
    seen.setLen 0
    seen.setLen n
    for m in members:
      let at = int(edits[m].offset - lo)
      for k, b in edits[m].old:
        if not seen[at + k]:
          first[at + k] = b
          seen[at + k] = true
    # Walk the chain, counting the bytes where the file differs from the
    # state: 0 at any state puts the file on the chain.
    last = first
    var differing = 0
    for k in 0 ..< n:
      if cur[k] != first[k]:
        inc differing
    let atFirst = differing == 0
    var onChain = atFirst
    for m in members:
      let at = int(edits[m].offset - lo)
      for k, b in edits[m].new:
        differing += ord(cur[at + k] != b) - ord(cur[at + k] != last[at + k])
        last[at + k] = b
      if differing == 0:
        onChain = true
    let atTarget =
      if undo:
        atFirst
      else:
        differing == 0
    if atTarget:
      discard "already done"
    elif onChain:
      if not (if undo: writeAt(lo, first) else: writeAt(lo, last)):
        log.report(sevFatal, dcIo, "write failed", lo, Location(file: path))
        return
    else:
      let shown =
        if n <= MaxShownBytes:
          hexOf(cur)
        else:
          hexOf(cur.toOpenArray(0, MaxShownBytes - 1)) & "... (" & $n & " bytes)"
      capped(
        log,
        conflicts,
        sevError,
        dcInconsistent,
        "the file holds " & shown &
          ", neither the original nor the edited bytes; left alone",
        lo,
        Location(file: path, field: edits[members[^1]].label),
      )
    i = j
  summarize(log, conflicts, "conflicts", Location(file: path))

proc replay(path, journalPath: string, undo: bool): DiagLog =
  # `replayOn` the file at `path`, read and written through a `File`.
  var f: File
  if not openShared(f, path, fmReadWriteExisting):
    result.report(sevFatal, dcIo, "cannot open for writing", loc = Location(file: path))
    return
  defer:
    f.close()
  let readAt = proc(at: int64, buf: var seq[byte]): bool =
    f.setFilePos(at)
    f.readBytes(buf, 0, buf.len) == buf.len
  let writeAt = proc(at: int64, buf: seq[byte]): bool =
    f.setFilePos(at)
    f.writeBytes(buf, 0, buf.len) == buf.len
  replayOn(path, journalPath, f.getFileSize, undo, readAt, writeAt, result)

proc rollbackJournal*(path, journalPath: string): DiagLog =
  ## Undoes the journal's edits on `path`, newest first. Locations already
  ## holding their original bytes are skipped (so a rollback can be
  ## repeated), also when the session was interrupted before its last edits
  ## reached the file; conflicts (bytes that are neither the original nor
  ## what one of the journal's edits left there) are logged and left alone.
  replay(path, journalPath, undo = true)

proc applyJournal*(path, journalPath: string): DiagLog =
  ## Replays the journal's edits on `path`, oldest first: redo after a
  ## rollback, the same edits on a copy of the file, or the rest of an
  ## interrupted session. Locations already holding the edited bytes are
  ## skipped; conflicts are logged and left alone.
  replay(path, journalPath, undo = false)

# ------------------------------------------------------------------ edits --

proc journalFor(path, journalPath: string): string =
  # The journal path (default `path & ".edits.nif"`); `ValueError` if it is the file.
  result =
    if journalPath.len > 0:
      journalPath
    else:
      path & ".edits.nif"
  if result == path or
      (fileExists(result) and fileExists(path) and sameFile(result, path)):
    raise
      newException(ValueError, "the journal " & result & " is the file being edited")

proc openEditor*(path: string, journalPath = "", access = DefaultAccess): HeaderEditor =
  ## Maps `path` read-write, builds its trace index and opens the journal
  ## (default `path & ".edits.nif"`) for appending. Raises `IOError`/`OSError`
  ## if either cannot be opened, and `ValueError` if the journal is the file
  ## itself or the file holds multiplexed SEG-D (convert it to a
  ## demultiplexed file first; see `openSeismic`). Problems reading the file
  ## are in `file.index.log`; a file whose index has a fatal problem can
  ## still be edited where its headers were located. `access` is
  ## `OpenOptions.access`: unmapped (also `faAuto` on a network file system),
  ## each edit is written to the file with `pwrite`, and one that cannot be
  ## (an I/O error) is refused with a diagnostic (its journal entry stays:
  ## `applyJournal` writes it later) and makes `close` raise `IOError`.
  ## It knows no vendor maps, so `file` reads a map's dead-trace codes as live; pass a
  ## file opened with them to `openEditor(f)`, which keeps its reading.
  let jp = journalFor(path, journalPath)
  result = HeaderEditor(file: openSeismicRw(path, access), journalPath: jp)
  result.intervalBase = result.file.index.segyIntervalUs
  result.openJournal()

proc openEditor*(f: sink SeismicFile, journalPath = ""): HeaderEditor =
  ## Takes over the open file `f` (from `openSeismic`) for editing: maps
  ## `f.path` read-write in place of its read-only map and keeps its index
  ## (entries, codecs, and keys, joined ones included), so the file is not
  ## walked again. The new map shares `f`'s stop state: when anything that
  ## reads this open (`f`, a prefetcher still pinning its old map, an
  ## earlier editor `release` gave it) saw the file cut short or a read fail,
  ## even if the file has grown back since, the editor refuses every edit,
  ## opens no journal and its `close` raises `IOError`. A prefetcher still
  ## running on `f` keeps reading the old map, and sees the edits. Raises
  ## `ValueError` for a closed file, a demultiplexed copy of multiplexed
  ## SEG-D, or a journal that is the file itself. It refuses a file whose
  ## size changed, and a file that another one was renamed over since it was
  ## opened, with `ValueError`. A file rewritten in place with the same size
  ## is not noticed: its new bytes are edited under the old index. Open it
  ## again after any other program wrote to it. Raises `IOError`/`OSError` if
  ## the file or the journal cannot be opened. A file in memory (`openSeismicBytes`)
  ## is refused with `ValueError` before the disk is touched. On a raise, `f` is closed with it.
  var file = f
  file.requireEditable() # before any disk access: the journal's name is not looked at
  let jp = journalFor(file.path, journalPath)
  file.remapWritable()
  result = HeaderEditor(file: file, journalPath: jp)
  result.intervalBase = result.file.index.segyIntervalUs
  if result.file.stopCause == scNone:
    result.openJournal()

func edits*(ed: HeaderEditor): int {.inline.} =
  ## Edits accepted in this session: those pending in a batch, those written,
  ## and those journaled whose write did not reach the file (`close` raises
  ## for them; the journal keeps them). No-op edits, refused edits and a
  ## batch dropped before its first write are not counted.
  ed.pending.len + ed.landed + ed.unwritten

proc raiseUnwritten(ed: HeaderEditor, cause: StopCause) {.noinline, noreturn.} =
  # The words of `flushBatch`'s line, for the whole session.
  var msg =
    ed.file.path & ": " & $ed.unwritten & " of " & $ed.edits & " edits did not " &
    "reach the file: " & ed.missWhy & " (the journal " & ed.journalPath & " has them)"
  if cause != scNone and ed.missWhy != $cause:
    msg.add "; then " & $cause & " while editing"
  raise newException(IOError, msg)

proc finish(ed: var HeaderEditor) =
  # Ask while the source is still attached. On success release hands the
  # exact same source back, including changes a pinned reader may see later.
  ed.countRefusals()
  try:
    let synced = not ed.batch or ed.endBatch()
    ed.file.flush()
    let cause = ed.file.stopCause
    if ed.unwritten > 0:
      raiseUnwritten(ed, cause)
    if cause != scNone:
      var msg = ed.file.path & ": " & $cause & " while editing"
      if cause == scReadFailed:
        msg.add ed.file.unsafeGuard.statusNote
      raise newException(IOError, msg & "; open the file again")
    if not synced:
      raise newException(
        IOError,
        "the journal " & ed.journalPath &
          " cannot be synced; the batch's pending edits were not written",
      )
  finally:
    if ed.journal.f != nil:
      ed.journal.f.close()
      ed.journal.f = nil

proc close*(ed: var HeaderEditor) =
  ## Ends a batch, flushes the file and closes it and the journal, even on
  ## failure. Raises `IOError` for a failed flush, journal sync or write,
  ## or if any view of the file saw a shrink or read failure.
  try:
    ed.finish()
  finally:
    ed.file.close()

proc release*(ed: sink HeaderEditor): SeismicFile =
  ## Ends editing as `close` does and returns the same open file and index.
  ## On failure the file is closed and `IOError` is raised as for `close`.
  var e = ed
  e.finish()
  result = ensureMove e.file

func file*(ed: HeaderEditor): lent SeismicFile {.inline.} =
  ## The mapped file and its index (cached headers refreshed by the edits).
  ## Read-only: change the file through the editor's setters.
  ed.file

func log*(ed: HeaderEditor): lent DiagLog {.inline.} =
  ## Refused edits and journal problems. The first 1000 refused edits of a
  ## session are logged; after that they are counted, and `close` or
  ## `release` adds how many were not logged.
  ed.log

proc logVar*(ed: var HeaderEditor): var DiagLog {.inline.} =
  ## **Internal** (`writeGeometry`). The editor's log, to report into. Not
  ## exported by `parseSEG`.
  ed.log

func journalPath*(ed: HeaderEditor): lent string {.inline.} =
  ## Where the edits are journaled.
  ed.journalPath

proc commitSpan(
    ed: var HeaderEditor,
    at: int64,
    cur, buf: openArray[byte],
    label: string,
    logged: var bool,
): string =
  # Journals and writes the bytes of `buf` (meant for `at ..< at + buf.len`,
  # inside the map) that differ from `cur`, the bytes there as edited so far
  # (`currentBytes`), as one span from the first to the last changed byte:
  # pending in a batch (settled by `flushBatch`), else settled here as the
  # flush settles a batch of one. "" when done (also when nothing differs),
  # else why not; `logged` when `log` already says it.
  let size = buf.len
  var first = 0
  while first < size and buf[first] == cur[first]:
    inc first
  if first == size:
    return "" # no change
  var last = size - 1
  while buf[last] == cur[last]:
    dec last
  let mark =
    if ed.batch:
      -1'i64
    else:
      journalSize(ed.journal.f)
  try:
    ed.journalEdit(
      at + first, cur.toOpenArray(first, last), buf.toOpenArray(first, last), label
    )
  except IOError as e:
    return "the journal cannot be written (" & e.msg & "); nothing changed"
  if ed.batch:
    ed.addPending(at + first, buf.toOpenArray(first, last))
    inc ed.batched
    if ed.pending.len >= MaxPending and not ed.flushBatch():
      logged = true
      result = "the batch was not written"
  elif ed.stopped(mark, edit = true): # found at the sync: the entry is cut back out
    logged = true
    result = "editing stopped"
  else:
    let w = ed.file.writeFileBytes(at + first, addr buf[first], last - first + 1)
    if ed.file.stopSeen:
      let cause = ed.file.stopCause
      ed.reportUnwritten(1, 1, $cause, cause.stopCode)
      ed.stopLogged = true
      logged = true
      result = "editing stopped"
    elif w.len > 0:
      ed.reportUnwritten(1, 1, w, dcIo)
      logged = true
      result = w
    else:
      inc ed.landed

proc editBlock[T](
    ed: var HeaderEditor,
    b: BlockRef,
    firstByte: static int,
    field: string,
    v: FieldValue,
    loc: Location,
): bool =
  # Decodes the block, sets the field, re-encodes only what changed, journals
  # the changed span and writes it.
  let at = b.offset
  let size = b.size
  template refuse(msg: string) =
    if ed.admitRefusal():
      var l = loc
      l.field = b.name & "." & field
      ed.log.report(sevError, dcValidation, b.name & "." & field & ": " & msg, at, l)
    return false

  if not ed.file.isOpen:
    refuse "the file is closed"
  if not ed.file.index.detected:
    refuse "the file is not SEG-Y, SEG-D or SEG-2"
  if ed.journalDead:
    refuse "the journal could not be cut back after a failed write; no edits"
  if ed.stopped(edit = true):
    return false
  if at < 0 or at + size > ed.file.mappedSize:
    refuse "the header lies outside the file"
  if b.kind in {hbSeg2File, hbSeg2Trace}:
    refuse "SEG-2 headers cannot be edited in place: keyword strings are variable length, " &
      "so a changed value changes the block's size and moves every byte after it (and the " &
      "fixed fields are those sizes and counts); rewrite the file instead (seg2/writer, or " &
      "convertFile with target SEG-2)"
  if field in structural(b.kind):
    refuse (
      if field == "blockType":
      "is the block's type byte, which says what the block is; " &
        "rewrite the file instead"
      else:
        "changes the file's structure (sizes or counts); rewrite the file instead"
    )
  # The block as edited so far (a batch's pending writes included), so
  # several fields of one header in a batch need no flush.
  var cur: seq[byte]
  try:
    cur = ed.currentBytes(at, size)
  except IOError as e:
    # Unmapped: the read failed, which stops editing; the batch drops. A
    # failed hold that records no stop (a commit failure) is refused.
    if not ed.stopped(edit = true):
      refuse e.msg
    return false
  # The read met the stop: its zeros are not the header, and nothing is
  # journaled from them.
  if ed.file.stopSeen and ed.stopped(edit = true):
    return false
  var h: T
  decodeFields(h, cur, firstByte, b.order)
  var err = ""
  if not setByName(h, field, v, err):
    refuse err
  var buf = cur
  try:
    encodeChanged(h, buf, firstByte, b.order)
  except SegFormatError as e:
    refuse e.msg
  let label =
    (
      if loc.trace >= 0: "trace " & $loc.trace & " "
      elif loc.record >= 0: "record " & $loc.record & " "
      else: ""
    ) & b.name & "." & field
  var logged = false
  let failure = ed.commitSpan(at, cur, buf, label, logged)
  if logged:
    return false
  if failure.len > 0:
    refuse failure
  true

proc editLocated(
    ed: var HeaderEditor, b: BlockRef, field: string, v: FieldValue, loc: Location
): bool =
  withBlockType(b.kind):
    result = editBlock[BlockT](ed, b, firstByte, field, v, loc)

proc writeBytes*(
    ed: var HeaderEditor,
    at: int64,
    bytes: openArray[byte],
    label: string,
    loc: Location,
): bool =
  ## **Internal.** Journals and writes the bytes of `bytes` (for the file's
  ## bytes `at ..< at + bytes.len`) that differ from the file, as one span:
  ## for edits that named fields do not cover, such as geometry written
  ## through a SEG-Y Layout stanza (`survey/writeback`). Only the stored keys
  ## of `loc.trace` are refreshed (the span is one trace's headers). The caller encodes
  ## and checks the values and keeps clear of structural fields. A no-op
  ## writes nothing. False, with an error in `log` labelled `label`, when
  ## refused.
  template refuse(msg: string) =
    if ed.admitRefusal():
      var l = loc
      l.field = label
      ed.log.report(sevError, dcValidation, label & ": " & msg, at, l)
    return false

  if not ed.file.isOpen:
    refuse "the file is closed"
  if ed.journalDead:
    refuse "the journal could not be cut back after a failed write; no edits"
  if ed.stopped(edit = true):
    return false
  if bytes.len == 0:
    return true
  if at < 0 or at + bytes.len > ed.file.mappedSize:
    refuse "the bytes lie outside the file"
  var cur: seq[byte]
  try:
    cur = ed.currentBytes(at, bytes.len)
  except IOError as e:
    # Unmapped: the read failed, which stops editing; the batch drops. A
    # failed hold that records no stop (a commit failure) is refused.
    if not ed.stopped(edit = true):
      refuse e.msg
    return false
  if ed.file.stopSeen and ed.stopped(edit = true):
    return false # the read met the stop
  var logged = false
  let failure = ed.commitSpan(at, cur, bytes, label, logged)
  if logged:
    return false
  if failure.len > 0:
    refuse failure
  ed.keysChanged(loc.trace)
  true

func batching*(ed: HeaderEditor): bool {.inline.} =
  ## **Internal.** Inside `beginBatch` / `endBatch`.
  ed.batch

proc flushPending*(ed: var HeaderEditor): bool =
  ## **Internal.** Writes the batch's pending edits now (the batch goes on),
  ## so the map holds every edit made so far. False, like `endBatch`, when
  ## the journal cannot be synced or editing stopped.
  ed.flushBatch()

proc refuseName(ed: var HeaderEditor, name, msg: string, loc: Location): bool =
  if ed.admitRefusal():
    var l = loc
    l.field = name
    ed.log.report(sevError, dcValidation, name & ": " & msg, loc = l)
  false

proc current(
    ed: HeaderEditor, scope: HeaderScope, index: int, name: string
): FieldValue =
  let r = ed.file.index.locate(scope, index, name)
  if r.error.len > 0:
    raise newException(ValueError, name & ": " & r.error)
  ed.file.requireUncutFirst()
  # The block as edited so far: a batch's pending writes laid over the map.
  let inRange = r.blk.offset >= 0 and r.blk.offset + r.blk.size <= ed.file.mappedSize
  let v =
    if ed.batch and inRange and ed.overlapsPending(r.blk.offset, r.blk.size):
      ed.file.readField(r.blk, r.field, ed.currentBytes(r.blk.offset, r.blk.size))
    else:
      ed.file.readField(r.blk, r.field)
  ed.file.requireUncut()
  if v.error.len > 0:
    raise newException(ValueError, name & ": " & v.error)
  v.value

proc currentTraceField*(ed: HeaderEditor, trace: int, name: string): FieldValue =
  ## Reads `trace.<field>` / `ext1.<field>` of trace `trace` as edited so far
  ## (a batch's pending edits included, without syncing them). Raises
  ## `ValueError` like `traceField`.
  ed.current(hsTrace, trace, name)

proc currentRecordField*(ed: HeaderEditor, record: int, name: string): FieldValue =
  ## Reads a SEG-D record field as edited so far. Raises like
  ## `currentTraceField`.
  ed.current(hsRecord, record, name)

proc currentFileField*(ed: HeaderEditor, name: string): FieldValue =
  ## Reads a SEG-Y binary header field as edited so far. Raises like
  ## `currentTraceField`.
  ed.current(hsFile, 0, name)

proc setLocated(
    ed: var HeaderEditor,
    scope: HeaderScope,
    index: int,
    name: string,
    value: FieldValue,
    loc: Location,
    b: var BlockRef,
): bool =
  # Locates `name` and edits it; refuses (false, logged) when it cannot.
  let r = ed.file.index.locate(scope, index, name)
  if r.error.len > 0:
    return ed.refuseName(name, r.error, loc)
  b = r.blk
  ed.editLocated(r.blk, r.field, value, loc)

proc setTraceField*(
    ed: var HeaderEditor, trace: int, name: string, value: FieldValue
): bool =
  ## Sets field `name` (`trace.<field>` or `ext1.<field>`) of trace `trace`.
  ## Setting an interval updates the stored keys and the shared interval
  ## once the edit reaches the file. Zero in bytes 117-118 leaves the
  ## interval to the binary header when there is no usable extension value.
  ## False, with a diagnostic in `log`, if the edit is refused (an unknown
  ## name or a value the field cannot hold included).
  var loc = Location(file: ed.file.path, trace: trace)
  if trace in 0 ..< ed.file.len:
    loc.record = int(ed.file.index.entries[trace].record)
  var b: BlockRef
  result = ed.setLocated(hsTrace, trace, name, value, loc, b)
  if result:
    ed.keysChanged(trace)
    if name in ["trace.sampleInterval", "ext1.extSampleInterval"]:
      ed.intervalStale.incl trace
      # A full batch may have landed inside `setLocated`, before it returned.
      if ed.readyToRefresh:
        ed.refreshEditedIntervals()
        discard ed.refreshStopped()

const binaryIntervalFields = ["binary.sampleInterval", "binary.extSampleInterval"]

proc refreshAllKeys(ed: var HeaderEditor) =
  if not ed.file.hasKeys:
    return
  var all = newSeq[int](ed.file.len)
  for i in 0 ..< all.len:
    all[i] = i
  discard ed.file.refreshKeys(all)

proc setFileField*(ed: var HeaderEditor, name: string, value: FieldValue): bool =
  ## Sets a SEG-Y binary header field (`binary.<field>`); the index's copy of
  ## the binary header is refreshed. A change to its effective interval also updates the
  ## shared interval and any stored keys that take their interval from
  ## the binary header. False, with a diagnostic in `log`, if
  ## the edit is refused.
  var b: BlockRef
  result =
    ed.setLocated(hsFile, 0, name, value, Location(file: ed.file.path), b) and
    ed.flushBatch() # the index copy is refreshed from the map
  if result:
    let before = ed.file.index.segy.binary.effectiveSampleInterval
    var held: Hold
    try:
      ed.file.holdBytes(held, b.offset, b.offset + b.size)
      let binary = decodeBinaryHeader(
        ed.file.unsafeMemory.toOpenArray(int(b.offset), int(b.offset) + b.size - 1),
        b.order,
      )
      if not ed.file.stopSeen:
        ed.file.mindex.segy.binary = binary
    except IOError as e:
      # Unmapped: the edited header cannot be read back; the index's copy
      # stays. A failed read is the stop: said as one.
      if not ed.refreshStopped():
        ed.log.report(sevWarning, dcIo, e.msg, b.offset, Location(file: ed.file.path))
    let timeBasis = name == "binary.timeBasisCode"
    if timeBasis or name in binaryIntervalFields:
      if timeBasis or before != ed.file.index.segy.binary.effectiveSampleInterval:
        # These reads can meet a cut no one saw yet, and then store nothing more.
        ed.refreshAllKeys()
        if ed.file.hasKeys or not timeBasis:
          ed.resetSharedInterval()
      discard ed.refreshStopped()

proc setRecordField*(
    ed: var HeaderEditor, record: int, name: string, value: FieldValue
): bool =
  ## Sets a SEG-D general header field of record `record`: `gh1.<field>`, or
  ## for Rev 1/2 `gh<N>.<field>` (N ≥ 3: the source headers). The index's
  ## copy of the record's headers and the stored keys of its traces are
  ## refreshed once the edit is on the map: at once, or in a batch when the
  ## batch is written, like a trace edit. False, with a
  ## diagnostic in `log`, if the edit is refused.
  var b: BlockRef
  result = ed.setLocated(
    hsRecord, record, name, value, Location(file: ed.file.path, record: record), b
  )
  if result:
    ed.staleRecords.add StaleRecord(record: record, blk: b)
    if ed.readyToRefresh:
      ed.refreshRecords()
      ed.refreshStale()

proc setTraceField*(
    ed: var HeaderEditor, trace: int, name: string, value: SomeNumber | string
): bool {.inline.} =
  ## `setTraceField` with a plain number or text.
  ed.setTraceField(trace, name, toFieldValue(value))

proc setFileField*(
    ed: var HeaderEditor, name: string, value: SomeNumber | string
): bool {.inline.} =
  ## `setFileField` with a plain number or text.
  ed.setFileField(name, toFieldValue(value))

proc setRecordField*(
    ed: var HeaderEditor, record: int, name: string, value: SomeNumber | string
): bool {.inline.} =
  ## `setRecordField` with a plain number or text.
  ed.setRecordField(record, name, toFieldValue(value))

proc checkTextLines(lines: openArray[string]) =
  # `ValueError` before a textual-header edit when `lines` cannot be 40 cards.
  if lines.len > CardCount:
    raise newException(
      ValueError, "the textual header holds " & $CardCount & " lines, not " & $lines.len
    )
  for i, line in lines:
    if line.len > CardWidth:
      raise newException(
        ValueError,
        "a textual header line holds " & $CardWidth & " characters, not " & $line.len,
      )
    for c in line:
      if c < ' ':
        raise newException(
          ValueError, "textual header line " & $(i + 1) & " holds a control character"
        )

func textualHeaderBytes(lines: openArray[string], encoding: TextEncoding): seq[byte] =
  # 40 cards of 80 columns: each given line padded with spaces, the rest blank.
  var text = repeat(' ', TextHeaderSize)
  var at = 0
  for line in lines:
    for j, c in line:
      text[at + j] = c
    at += CardWidth
  encodeText(text, encoding)

proc storeTextHeader(ed: var HeaderEditor, bytes: openArray[byte]) =
  # The index's copy, so `textHeader` shows the edit without a reopen.
  # The bytes were checked to detect as the encoding written, so this agrees
  # with a reopen.
  ed.file.mindex.segy.text = decodeTextHeader(bytes)

func textEncodingName(enc: TextEncoding): string =
  if enc == teEbcdic: "EBCDIC" else: "ASCII"

proc replaceTextHeader*(
    ed: var HeaderEditor,
    lines: openArray[string],
    encoding: Option[TextEncoding] = none(TextEncoding),
): bool =
  ## Replaces the 3200-byte SEG-Y textual header (after a tape label, when
  ## the file has one) with up to 40 lines of up to 80 characters. All 40
  ## lines are replaced; a shorter line is padded with spaces and a missing
  ## line becomes blank. Cards 39 and 40 are whatever `lines` says; a caller
  ## who wants the standard's cards passes them. `encoding` none keeps the
  ## file's present encoding; `some(teEbcdic)` or `some(teAscii)` forces one.
  ## An encoding the reader would not detect, forced or the file's own, raises
  ## `ValueError` before any write. A header at byte zero the reader would
  ## take for a tape label raises `ValueError` before any file or journal write.
  ## Flushes an open batch, as `beginBatch` documents for `setFileField`.
  ## Journaled like a field edit,
  ## so `rollbackJournal` undoes it. Extended textual headers, the binary
  ## header and traces are left alone. Raises `ValueError` for more lines, a
  ## longer line, or a control character (the message names the line), before
  ## any byte changes. Another standard is refused
  ## (false, a diagnostic in `log`), as is a write the editor cannot make.
  ## False also when the flush's writes did not reach the file: the index's
  ## copy of the header is left as it was.
  checkTextLines(lines)
  if ed.file.kind != skSegy:
    return ed.refuseName("text", "not a SEG-Y file", Location(file: ed.file.path))
  let enc = if encoding.isSome: encoding.get else: ed.file.index.segy.text.encoding
  let bytes = textualHeaderBytes(lines, enc)
  let at = int64(ed.file.index.segy.tapeLabel.len)
  if at == 0:
    let fault = tapeLabelReadBackFault(bytes)
    if fault.len > 0:
      raise newException(ValueError, fault)
  let detected = detectTextEncoding(bytes)
  if detected != enc:
    raise newException(
      ValueError,
      "text header: written as " & textEncodingName(enc) & " it would be read back as " &
        textEncodingName(detected) & "; start line 1 with C",
    )
  let before = ed.edits
  let missed = ed.unwritten
  result = ed.writeBytes(at, bytes, "text", Location(file: ed.file.path, field: "text"))
  if result and ed.batch and not ed.flushBatch():
    return false
  if result and ed.unwritten > missed:
    return false
  if result and ed.edits != before:
    ed.storeTextHeader(bytes)

# ------------------------------------------------ journal on an open editor --

proc reloadHeaders(ed: var HeaderEditor) =
  # The index's copies of the headers a journal can touch (the SEG-Y textual
  # and binary headers, SEG-D GH#1 and Rev 1/2 source headers) and the stored
  # keys, re-read from the map after a replay. Once a stop is recorded
  # (`stopSeen`: also one this call's reads find) nothing more is stored:
  # what a read past it gives is zeros. The caller reports that stop.
  if ed.file.stopSeen:
    return
  template ix(): untyped =
    ed.file.mindex

  let mem = ed.file.unsafeMemory
  let size = ed.file.mappedSize
  var held: Hold
  case ix.kind
  of skSegy:
    let textAt = int64(ix.segy.tapeLabel.len)
    if textAt >= 0 and textAt + int64(TextHeaderSize) <= size:
      ed.file.holdBytes(held, textAt, textAt + TextHeaderSize)
      if not ed.file.stopSeen:
        let text = decodeTextHeader(
          mem.toOpenArray(int(textAt), int(textAt) + TextHeaderSize - 1)
        )
        if not ed.file.stopSeen:
          ix.segy.text = text
    if not ed.file.stopSeen:
      let b = ix.locateBlock(hsFile, 0, "binary").blk
      if b.offset >= 0 and b.offset + b.size <= size:
        ed.file.holdBytes(held, b.offset, b.offset + b.size)
        if not ed.file.stopSeen:
          let binary = decodeBinaryHeader(
            mem.toOpenArray(int(b.offset), int(b.offset) + b.size - 1), b.order
          )
          if not ed.file.stopSeen:
            ix.segy.binary = binary
  of skSegd:
    for rec in ix.segdRecords.mitems:
      if ed.file.stopSeen:
        break
      let a = int(rec.offset)
      if a < 0 or a + SegdBlockSize > size:
        continue
      ed.file.holdBytes(
        held, a, min(size, a + SegdBlockSize * (2 + rec.sourceHeaders.len))
      )
      if ed.file.stopSeen:
        break
      let gh1 =
        decodeBlock[SegdGeneralHeader1](mem.toOpenArray(a, a + SegdBlockSize - 1))
      if ed.file.stopSeen:
        break
      rec.gh1 = gh1
      if not rec.isRev3 and rec.gh2.isSome:
        var srcStopped = false
        for n in 0 ..< rec.sourceHeaders.len:
          let at = a + SegdBlockSize * (n + 2) # block gh<n + 3>
          if at + SegdBlockSize <= size:
            let src = decodeBlock[SegdGeneralHeaderN](
              mem.toOpenArray(at, at + SegdBlockSize - 1)
            )
            if ed.file.stopSeen:
              srcStopped = true
              break
            rec.sourceHeaders[n] = src
        if srcStopped:
          break
  else:
    discard
  if ed.file.stopSeen:
    return
  ed.refreshAllKeys()

func fieldBytes(T: typedesc, name: string): Slice[int] =
  for field in fieldTable(T):
    if field.name == name:
      return field.specByte - 1 ..< field.specByte - 1 + field.size
  doAssert false, name

func overlapsField(field: Slice[int], base, a, b: int64): bool {.inline.} =
  a <= base + field.b and base + field.a < b

func replayBinaryIntervalSpan(ix: TraceIndex, a, b: int64): bool =
  const
    binary = fieldBytes(SegyBinaryHeader, "sampleInterval")
    binaryExt = fieldBytes(SegyBinaryHeader, "extSampleInterval")
  let tape = int64(ix.segy.tapeLabel.len)
  binary.overlapsField(tape, a, b) or binaryExt.overlapsField(tape, a, b)

proc replayTraceIntervalSpan(ix: TraceIndex, a, b: int64, traces: var HashSet[int]) =
  const
    standard = fieldBytes(SegyTraceHeader, "sampleInterval")
    extended = fieldBytes(SegyTraceHeaderExt1, "extSampleInterval")

  let after = ix.entries.upperBound(
    a,
    proc(entry: TraceEntry, at: int64): int =
      cmp(entry.offset, at),
  )
  var trace = max(0, after - 1)
  while trace < ix.entries.len and ix.entries[trace].offset < b:
    let e = ix.entries[trace]
    if standard.overlapsField(e.offset, a, b) or (
      e.headerBytes >= 2 * TraceHeaderSize and
      extended.overlapsField(e.offset + TraceHeaderSize, a, b)
    ):
      traces.incl trace
    inc trace

proc replayHere(ed: var HeaderEditor, undo: bool): DiagLog =
  # `replay` on the editor's own map, then the cached headers and keys.
  # Refused on a stop (the flush probes it); a write that meets one ends
  # the replay, and nothing is read back after it.
  let loc = Location(file: ed.file.path)
  if not ed.file.isOpen:
    result.report(sevFatal, dcValidation, "the file is closed", loc = loc)
    return
  if ed.journalDead and not undo:
    result.report(
      sevFatal,
      dcIo,
      "the journal could not be cut back after a failed write; nothing was replayed",
      loc = loc,
    )
    return
  if not ed.flushBatch():
    let cause = ed.file.stopCause
    let why =
      if cause == scNone:
        "the batch's journal entries cannot be synced"
      else:
        $cause
    result.report(sevFatal, cause.stopCode, why & "; nothing was replayed", loc = loc)
    return
  let mem = ed.file.unsafeMemory
  let file = addr ed.file
  let trackIntervals = ed.file.kind == skSegy and not ed.file.hasKeys
  var binaryIntervalSeen = false
  var intervalTraces: HashSet[int]
  let readAt = proc(at: int64, buf: var seq[byte]): bool =
    var held: Hold
    try:
      file[].holdBytes(held, at, at + buf.len)
    except IOError:
      return false
    if buf.len > 0:
      copyMem(addr buf[0], addr mem[at], buf.len)
    # Detect binary interval entries before replay skips spans already at their target.
    if trackIntervals and not binaryIntervalSeen:
      binaryIntervalSeen = file[].index.replayBinaryIntervalSpan(at, at + buf.len)
    not file[].stopSeen # zeros past the stop are not the file's bytes
  let writeAt = proc(at: int64, buf: seq[byte]): bool =
    if trackIntervals and not binaryIntervalSeen:
      file[].index.replayTraceIntervalSpan(at, at + buf.len, intervalTraces)
    buf.len == 0 or file[].writeFileBytes(at, addr buf[0], buf.len).len == 0
  replayOn(
    ed.file.path, ed.journalPath, ed.file.mappedSize, undo, readAt, writeAt, result
  )
  let cause = ed.file.stopCause
  if cause != scNone:
    ed.stopLogged = true
    result.report(
      sevFatal,
      cause.stopCode,
      ed.file.path & ": " & $cause & " during the " &
        "replay: it ended there, and the index's copies of the headers are as before; open " &
        "the file again before editing",
      loc = loc,
    )
  else:
    try:
      ed.reloadHeaders()
      if ed.file.hasKeys or binaryIntervalSeen:
        ed.resetSharedInterval()
      else:
        ed.intervalStale = move intervalTraces
        ed.refreshEditedIntervals()
      let after = ed.file.stopCause
      if after != scNone:
        # The replay's own reads missed it; the header re-read found it.
        ed.stopLogged = true
        result.report(
          sevFatal,
          after.stopCode,
          ed.file.path & ": " & $after &
            " while re-reading the headers after the replay; copies past the stop were not " &
            "stored; open the file again before editing",
          loc = loc,
        )
    except IOError as e: # unmapped: the headers cannot be read back now
      let failed = ed.file.stopCause
      if failed != scNone: # the failed read is the stop: editing ends
        ed.stopLogged = true
        result.report(
          sevFatal,
          failed.stopCode,
          ed.file.path & ": " & $failed &
            " while re-reading the headers after the replay; the index's copies of the " &
            "headers are as before; open the file again before editing",
          loc = loc,
        )
      else:
        result.report(
          sevError,
          dcIo,
          e.msg & "; the index's copies of the headers are as " & "before",
          loc = loc,
        )

proc rollbackJournal*(ed: var HeaderEditor): DiagLog =
  ## Undoes the editor's journal on its open file, as
  ## `rollbackJournal(path, journalPath)` does on disk, then re-reads the
  ## index's copies of the edited headers (SEG-Y textual and binary, SEG-D
  ## GH#1 and source headers). Refreshes the shared SEG-Y interval and the
  ## stored keys (bumping `keysRevision` when they change). A stop found while
  ## re-reading is a fatal diagnostic naming it: copies past the stop stay as they were. A batch
  ## is written first; when its
  ## journal entries cannot be synced, nothing is undone (a fatal
  ## diagnostic). The journal keeps its entries for redo with `applyJournal(ed)`.
  ## Undo remains available when a failed write could not be cut from the journal.
  ## The undo itself is not journaled.
  ed.replayHere(undo = true)

proc applyJournal*(ed: var HeaderEditor): DiagLog =
  ## Replays the editor's journal on its open file (redo after
  ## `rollbackJournal(ed)`), refreshing headers, keys and the shared SEG-Y interval as that does.
  ## Returns a fatal diagnostic if a failed write could not be cut from the journal.
  ed.replayHere(undo = false)
