## Write the original bytes of disk files as tape blocks.

import std/options
import ../common/[diagnostics, errors, progress]
import ../private/progressticker
import ../segd/[headers, samples as segdsamples, reader as segdreader]
import ../segy/[binheader, exttext, textheader, traceheader, samples as segysamples,
  reader as segyreader]
import ./[memsource, records]

type
  FileCopy = object
    src: MemFileSource
    sink: RecordSink
    buf: seq[byte]
    pos: int64
    ticker: ProgressTicker

proc copyBlock(c: var FileCopy, at, n: int64) =
  if at != c.pos:
    raiseUnlocatable(dcTapeLayout, "bytes between tape blocks have no matching block", c.pos)
  when sizeof(int) < sizeof(int64):
    if n > int64(high(int)):
      raiseUnlocatable(dcTapeLayout, "tape block exceeds the addressable buffer size", at)
  # Borrow the reader's source without disturbing its cursor or its read-ahead.
  let offset = c.src.offset
  let dataOffset = c.src.dataOffset
  c.src.offset = at
  try:
    discard c.src.readRecordImpl(c.buf, int(n))
  finally:
    c.src.offset = offset
    c.src.dataOffset = dataOffset
  if int64(c.buf.len) != n:
    raiseTruncated("file ends inside a tape block", at + c.buf.len)
  c.sink.writeRecord(c.buf)
  c.pos += n

proc copyLabel(c: var FileCopy, n: int, includeLabel: bool) =
  if n > 0:
    if includeLabel:
      c.copyBlock(0, n)
    else:
      c.pos = n

proc checkProgress(c: var FileCopy) =
  if not c.ticker.tick(c.pos): raiseCancelled()

proc finish(c: var FileCopy) =
  if c.pos != c.src.size:
    raiseUnlocatable(dcTapeLayout, "bytes after the last tape block have no matching block", c.pos)
  if not c.ticker.finish(): raiseCancelled()

proc cancelled(log: var DiagLog, c: FileCopy) =
  log.report(sevFatal, dcCancelled, "cancelled by the progress callback", c.pos,
    Location(file: c.sink.name))

proc requireComplete(r: SegdRecord) =
  if r.incomplete:
    raiseUnlocatable(dcTapeLayout, "a SEG-D header or trailer exceeds the reader's size limit",
      r.offset)

proc copySegd*(srcPath: string, sink: RecordSink, tapeMarkPerRecord = true,
    includeLabel = true, progress: Progress = nil): DiagLog =
  ## Writes each demultiplexed SEG-D shot's headers, individual traces and
  ## trailer as separate blocks. Writes a mark after each shot or, with
  ## `tapeMarkPerRecord = false`, one after the file. The storage unit label
  ## is optional and has its own block. Accepts variable-block input. Returns
  ## fatal diagnostics for malformed input or cancellation. Progress is
  ## checked between shots and at file end.
  ## I/O errors can propagate. The caller owns the sink and its end-of-data marks.
  let src = openMemFileSource(srcPath, chunk = high(int))
  defer: src.close()
  var c = FileCopy(src: src, sink: sink, ticker: initProgressTicker(progress, src.size))
  var r = openSegd(src, headersOnly = true)
  defer: result.add r.log
  var t: SegdTrace
  try:
    if r.label.isSome and r.label.get.isFixedRecord:
      raiseUnlocatable(dcTapeLayout, "a FIXREC SEG-D file cannot be copied as variable blocks", 0)
    var more = r.nextRecord()
    if more:
      c.checkProgress()
      c.copyLabel(if r.label.isSome: r.label.get.raw.len else: 0, includeLabel)
    while more:
      c.checkProgress()
      if r.record.multiplexed:
        raiseUnlocatable(dcTapeLayout, "a multiplexed SEG-D record has no individual trace blocks",
          r.record.offset)
      r.record.requireComplete()
      c.copyBlock(r.record.offset, r.record.headerBytes)
      while r.readTrace(t):
        let n = SegdTraceHeaderSize + SegdBlockSize * int64(t.header.traceHeaderExtensions) +
          dataBytes(r.record.format.get, t.numSamples)
        c.copyBlock(t.offset, n)
      if r.log.isFatal: break
      r.record.requireComplete()
      let trailer = case r.record.layout
        of slRev2: int64(r.record.trailer.len) * SegdBlockSize
        of slRev3: int64(r.record.trailerRev3.len)
      if trailer > 0: c.copyBlock(c.pos, trailer)
      if tapeMarkPerRecord: sink.writeTapeMark()
      more = r.nextRecord()
    if not r.log.isFatal:
      c.finish()
      if not tapeMarkPerRecord and c.pos > 0: sink.writeTapeMark()
  except SegCancelledError:
    result.cancelled(c)
  except SegError as e:
    result.recordException(Location(file: srcPath), e, fatal = true)

proc copySegy*(srcPath: string, sink: RecordSink, includeLabel = true,
    progress: Progress = nil): DiagLog =
  ## Copies SEG-Y to blocks: optional tape label, text header, binary header,
  ## extended text records, individual traces and trailer records. Emits one
  ## file mark after success. The caller owns the sink and its end-of-data
  ## marks. Returns fatal diagnostics for malformed input or cancellation
  ## between blocks. I/O errors can propagate.
  let src = openMemFileSource(srcPath, chunk = high(int))
  defer: src.close()
  var c = FileCopy(src: src, sink: sink, ticker: initProgressTicker(progress, src.size))
  var r = openSegy(src, maxRetained = MaxLayoutBytes, headersOnly = true)
  defer: result.add r.log
  var t: SegyTrace
  try:
    if not r.log.isFatal:
      c.checkProgress()
      c.copyLabel(r.file.tapeLabel.len, includeLabel)
      c.copyBlock(c.pos, TextHeaderSize)
      c.copyBlock(c.pos, BinaryHeaderSize)
      for _ in 0..<r.file.extended.recordCount:
        c.checkProgress()
        c.copyBlock(c.pos, TextHeaderSize)
      let width = sampleSize(r.file.format.get)
      while r.readTrace(t):
        c.checkProgress()
        let headers = int64(1 + ord(t.hasExt1)) * TraceHeaderSize + t.proprietary.len
        c.copyBlock(t.offset, headers + int64(t.numSamples) * width)
      if not r.log.isFatal:
        if r.file.revision.major >= 2 and
            (r.file.binary.numTraces > uint64(r.tracesRead) or
             r.file.binary.numTrailerRecords > r.file.trailer.recordCount):
          raiseTruncated("SEG-Y file ends before its declared trace or trailer count", c.pos)
        for _ in 0..<r.file.trailer.recordCount:
          c.checkProgress()
          c.copyBlock(c.pos, TextHeaderSize)
        c.finish()
        sink.writeTapeMark()
  except SegCancelledError:
    result.cancelled(c)
  except SegError as e:
    result.recordException(Location(file: srcPath), e, fatal = true)
