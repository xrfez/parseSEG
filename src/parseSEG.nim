## parseSEG: read and write SEG-Y and SEG-D seismic data on disk and tape,
## SEG-2 on disk, and the SPS and SEG P1 survey files that give it geometry.
##
## This umbrella module re-exports the stable public API; `docs/api.md`
## lists it, written from the doc comments (`nim apidoc`). The umbrella uses
## allowlists for `traceindex`, `headerfields`, `edit`, `convert` and
## `convert/tosegy`, and re-exports the other public modules whole.
## The library's private helpers live in `parseSEG/private/`.
## The low-level byte codecs (BCD, IBM float, EBCDIC, the field
## layout pragmas) are in `parseSEG/codecs`.

import parseSEG/version
export version

import parseSEG/common/[errors, diagnostics, endians, coordref, leapseconds]
export errors, diagnostics, endians, coordref
export leapseconds except leapOffsetAt

import
  parseSEG/segy/[
    textheader, binheader, traceheader, samples, exttext, layout, reader, writer, fields
  ]
export textheader, binheader, traceheader, exttext, layout, reader, writer, fields
export samples except decodeSamplesRaw

import
  parseSEG/segd/[
    headers as segdheaders,
    samples as segdsamples,
    rev3 as segdrev3,
    reader as segdreader,
    writer as segdwriter,
    mux as segdmux,
    demux as segddemux,
  ]
export segdsamples except decodeSamplesRaw
export segdreader except decodeRevisionWord
export segdheaders, segdrev3, segdwriter, segdmux, segddemux

import
  parseSEG/seg2/[
    headers as seg2headers,
    samples as seg2samples,
    reader as seg2reader,
    writer as seg2writer,
  ]
export seg2samples except decodeSamplesRaw
export seg2headers, seg2reader, seg2writer

import parseSEG/vendor/[maps, apply, scaffold, columns]
export maps except
  NumberRead, nrNone, nrInt, nrFloat, nrOther, readNumber, fieldIsOn, targetMatches,
  decodeField, elementIndex, applicableSpecs, selectMapWith, valueKind,
  deadTraceEditsFor
export apply except
  typedBlockSpan, eachRecordArea, eachFileArea, NumberRead, nrNone, nrInt, nrFloat,
  nrOther, readNumber, fieldIsOn, targetMatches, decodeField, elementIndex,
  applicableSpecs, selectMapWith, valueKind, deadTraceEditsFor
export scaffold, columns

import parseSEG/convert
import parseSEG/convert/[tosegy, tosegd, toseg2]
export
  tosegy.SegyTargetFormat, tosegy.ConvertOptions, tosegy.targetFormat,
  tosegy.convertSegy, tosegy.convertSegdToSegy, tosegy.convertSeg2ToSegy,
  convert.convertFile
export tosegd, toseg2

import
  parseSEG/model/[
    keys, keytypes, indextypes, indexwalk, traceindex, gathers, prefetch, fieldvalues,
    headerfields, edit, headernif, summary, headerlist, sorting, writefile, tracerows,
    statics, sections,
  ]
import parseSEG/common/[seismickind, progress, tensors]
export seismickind, progress, keytypes, indextypes, tensors, fieldvalues
export keys except segdComponent
export indexwalk.detectKind, indexwalk.buildIndex
export
  sections.SectionKind, sections.SectionContent, sections.sectionContent,
  sections.startsSegyFile
# Allowlists: traceindex, edit, convert and tosegy also export helpers that need
# their private fields (for the library's own modules), so their public
# names are listed one by one, as are headerfields'. A new public name goes
# here (tdocs checks it); docs/api.md follows from it (`nim apidoc`).
# Re-exporting the deprecated accessors must not warn; their callers get the warning.
{.push warning[Deprecated]: off.}
export
  traceindex.SeismicFile, traceindex.openSeismic, traceindex.close, traceindex.isOpen,
  traceindex.path, traceindex.fromCache, traceindex.demuxPath, traceindex.len,
  traceindex.kind, traceindex.log, traceindex.recordCount, traceindex.maxSamples,
  traceindex.traceEntry, traceindex.hasKeys, traceindex.traceKeys,
  traceindex.traceKeysInto, traceindex.headerKeysInto, traceindex.startTimeMs,
  traceindex.startTimeMsInto, traceindex.recordTimeZeroUs, traceindex.traceOrientation,
  traceindex.componentSource, traceindex.traceTimeDrift, traceindex.deadByVendorMap,
  traceindex.readUnderOtherDeadCodes, traceindex.recordOrientation,
  traceindex.unitSerial, traceindex.recordSensorSerial, traceindex.ensureKeys,
  traceindex.keysRevision, traceindex.seg2Trace, traceindex.textHeader,
  traceindex.extendedTextHeaders, traceindex.copyBytes, traceindex.readTracesInto,
  traceindex.readTraces, traceindex.applyGeometry, traceindex.saveIndex,
  traceindex.index, traceindex.cutShort, traceindex.readFailed, traceindex.access,
  traceindex.openSeismicBytes, traceindex.inMemory
{.pop.}
export
  headerfields.fieldNames, headerfields.fieldByName, headerfields.traceField,
  headerfields.recordField, headerfields.fileField, headerfields.findTraceField,
  headerfields.findRecordField, headerfields.findFileField, headerfields.blockKind,
  headerfields.seg2Strings, headerfields.sampleIntervalUs,
  headerfields.traceFieldColumn, headerfields.traceFieldColumnInto
export
  edit.HeaderEditor, edit.openEditor, edit.close, edit.release, edit.file, edit.log,
  edit.journalPath, edit.edits, edit.beginBatch, edit.endBatch, edit.currentTraceField,
  edit.currentRecordField, edit.currentFileField, edit.setTraceField,
  edit.setRecordField, edit.setFileField, edit.replaceTextHeader, edit.JournalEdit,
  edit.readJournal, edit.rollbackJournal, edit.applyJournal
export
  gathers, prefetch, headernif, summary, headerlist, sorting, writefile, tracerows,
  statics

import parseSEG/survey/[textrec, sps, p1, join, writeback]
export textrec, sps, p1, join
export writeback except KeysPlan, planKeys, finishKeys # internal: model/writefile

import
  parseSEG/io/
    [records, diskio, memsource, tapeimage, tapedevice, filecopy, rawcopy, tapeappend]
export records, diskio, tapeimage, tapedevice
export filecopy.copySegd, filecopy.copySegy
export rawcopy.RawCopyEnd, rawcopy.RawCopyResult, rawcopy.copySection
export
  tapeappend.TapeAppendKind, tapeappend.TapeAppendPoint, tapeappend.findAppendPoint,
  tapeappend.proveAppendPoint
export
  memsource.DefaultMapChunk, memsource.FileAccess, memsource.MemFileSource,
  memsource.DefaultAccess, memsource.openMemFileSource, memsource.access,
  memsource.size, memsource.readable, memsource.cutShort, memsource.readFailed,
  memsource.memory, memsource.flush, memsource.readRecordImpl,
  memsource.hasRecordBoundaries, memsource.seekForward, memsource.close
when defined(linux):
  import parseSEG/io/tape_linux
  export tape_linux
elif defined(windows):
  import parseSEG/io/tape_windows
  export tape_windows
