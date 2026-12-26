## The Windows guard of mapped reads (`private/mapguard`) in a production
## build: one vectored exception handler, installed with the first map. An
## in-page error (0xC0000006, what Windows raises when the read of a mapped
## page fails: a disk or a share gone) at an address inside a live view
## stops the whole file: its cut is 0 and `readFailed` says so, the error's
## status is kept, the view is replaced by reserved memory that reads as
## zeros and the faulting instruction runs on. Every other exception goes
## on to the handlers after it.
##
## - `an_in_page_error_stops_the_whole_file`: the in-page error raised by
##   hand (`RaiseException`; wine gives an access violation for a real
##   failed read, so a real one is seen on Windows only) in the middle of
##   the view: `readable` 0, `readFailed`, the status kept, every sample
##   row fails with `dcIo`, a header call raises `SegTruncatedError`, a
##   read of another part of the range (a real access violation in the
##   reserved range) gives zeros, `close` works and a reopen reads every
##   trace as before.
## - `an_in_page_error_while_the_file_is_opened`: the in-page error raised
##   in the view of an open not yet returned (from its progress callback,
##   the view found by its first bytes): the open raises `IOError`, which
##   names the status. Seen failing under wine with `statusNote` taken out
##   of the open's error (`requireWholeOpen`).
## - `a_replaced_writable_map_is_not_flushed`: the in-page error in a
##   writable map: the replaced range takes writes (zeros committed
##   read-write), `flush` raises `IOError` instead of flushing it, and the
##   file stays as it was.
## - `what_is_not_ours_passes_on`: a handler added after the guard sees each
##   of these, and the files stay as they were: the in-page error at an
##   address in no view; an access violation raised in a live view (a bug,
##   not a failed read); another code (a C++ exception's) in a live view; in
##   a replaced read-only view a write fault, an execute fault and another
##   code; the in-page error at the old address of a closed file.
## - `an_access_violation_in_a_live_view_ends_the_process`: in a child
##   process, a real read of a page of a live view set `PAGE_NOACCESS` must
##   end the child, not read zeros.
##
## Seen failing, one change at a time, under wine: no handler installed (the
## in-page error unhandled: the process ended with 0xC0000006); the cut not
## stored ("the cut is not 0"); an access violation in a live view taken
## as a failed read ("an access violation in a live view was swallowed");
## the write check taken out ("a write fault in a read-only view was
## swallowed"); the check in `flush` taken out ("expected raising
## 'IOError', instead nothing was raised": wine's `FlushViewOfFile` over the
## reserved range reported success). With an access violation in a live
## view taken as a failed read, the child also printed "survived".
##
## Separate binary: runs itself as a child process, which a combined build cannot.

# test-separate: runs itself as a child process (an access violation must end it)

import parseSEG/private/mapguard

when defined(windows) and mapsGuarded:
  import std/[assertions, os, osproc, strutils, volatile]

  import ./utils/[testutils, winview]

  import parseSEG

  from parseSEG/model/traceindex import unsafeMemory, mappedSize, unsafeGuard

  import parseSEG/io/memsource

  type
    ExceptionRecordObj {.importc: "EXCEPTION_RECORD", header: "<windows.h>".} = object
      ExceptionCode: uint32

    ExceptionPointers {.importc: "EXCEPTION_POINTERS", header: "<windows.h>".} = object
      ExceptionRecord: ptr ExceptionRecordObj

    VectoredHandler = proc(info: ptr ExceptionPointers): clong {.stdcall, raises: [].}

  const
    InPageError = 0xC0000006'u32
    AccessViolation = 0xC0000005'u32
    CppException = 0xE06D7363'u32
    DeviceGone = 0xC000009D'u32
      # STATUS_DEVICE_NOT_CONNECTED: the in-page error's own status
    PageNoAccess = 0x01'u32

  proc raiseException(
    code, flags, n: uint32, args: ptr uint
  ) {.stdcall, importc: "RaiseException", header: "<windows.h>".}

  proc addVectoredExceptionHandler(
    first: uint32, handler: VectoredHandler
  ): pointer {.stdcall, importc: "AddVectoredExceptionHandler", header: "<windows.h>".}

  proc removeVectoredExceptionHandler(
    h: pointer
  ): uint32 {.
    stdcall, importc: "RemoveVectoredExceptionHandler", header: "<windows.h>"
  .}

  proc virtualProtect(
    a: pointer, size: csize_t, prot: uint32, old: ptr culong
  ): int32 {.stdcall, importc: "VirtualProtect", header: "<windows.h>".}

  var passedOn: int # the exceptions this test raised that reached `lastHandler`

  proc lastHandler(info: ptr ExceptionPointers): clong {.stdcall, raises: [].} =
    # After the guard: takes what this test raises and the guard passed on.
    let code = info.ExceptionRecord.ExceptionCode
    if code == InPageError or code == AccessViolation or code == CppException:
      inc passedOn
      clong(-1) # EXCEPTION_CONTINUE_EXECUTION: `RaiseException` returns
    else:
      clong(0)

  const
    ReadFault = 0'u
    WriteFault = 1'u
    ExecuteFault = 8'u

  proc raiseAt(code: uint32, at: pointer, kind = ReadFault) =
    var args = [kind, cast[uint](at), uint(DeviceGone)]
    raiseException(code, 0, 3, addr args[0])

  proc readAll(f: SeismicFile): (Tensor[float32], DiagLog, int) =
    var t = newTraceTensor[float32](f.len, f.maxSamples)
    var log: DiagLog
    let failed = f.readTracesInto(0 ..< f.len, t, log)
    (t, log, failed)

  proc untouched(f: SeismicFile): bool =
    not f.readFailed and f.unsafeGuard.guardCut == high(int64) and readAll(f)[2] == 0

proc main*() =
  when not defined(windows) or not mapsGuarded:
    echo "twinguard: skipped: needs the guard (Windows, without -d:parseSegNoMapGuard)"
  else:
    let tmp = scratchDir("parseseg_twinguard")
    let src = tmp / "survey.sgy"
    copyFile(demoDir() / "survey.sgy", src)
    let opts = OpenOptions(access: faMapped)

    if paramCount() == 1 and paramStr(1) == "noaccess":
      # The child of `an_access_violation_in_a_live_view_ends_the_process`.
      var f = openSeismic(src, opts = opts)
      let at = addr f.unsafeMemory[f.mappedSize div 2]
      var old: culong
      doAssert virtualProtect(at, 1, PageNoAccess, addr old) != 0
      echo "read ", volatileLoad(cast[ptr byte](at))
      echo "survived"
      quit 0

    block an_in_page_error_stops_the_whole_file:
      var f = openSeismic(src, opts = opts)
      let (before, _, none) = readAll(f)
      doAssert none == 0
      let mem = f.unsafeMemory
      let size = f.mappedSize
      raiseAt(InPageError, addr mem[size div 2])
      let g = f.unsafeGuard
      doAssert g.guardCut == 0, "the cut is not 0: " & $g.guardCut
      doAssert f.readFailed and not f.cutShort
      doAssert g.guardStatus == DeviceGone, "status " & toHex(g.guardStatus)
      let (_, log, failed) = readAll(f)
      doAssert failed == f.len, $failed & " of " & $f.len & " rows failed"
      for d in log:
        doAssert d.code == dcIo, $d
      try:
        discard f.traceHeaders(0)
        doAssert false, "a header of a file whose read failed"
      except SegTruncatedError as e:
        doAssert "could not be read past byte 0" in e.msg, e.msg
        doAssert (", status 0x" & toHex(g.guardStatus.BiggestInt, 8)) in e.msg, e.msg
      # Other parts of the range: reserved, not committed; a read commits zeros.
      doAssert volatileLoad(addr mem[0]) == 0 and volatileLoad(addr mem[size - 1]) == 0
      f.close()
      var h = openSeismic(src, opts = opts)
      let (after, _, again) = readAll(h)
      doAssert again == 0 and after == before, "a reopen did not read the file"
      h.close()

    block an_in_page_error_while_the_file_is_opened:
      let head = readBytes(src)[0 ..< 3600] # the textual and binary headers
      var fired = false
      let atEnd: Progress = proc(done, total: int64): bool =
        if not fired and done == total:
          fired = true
          let view = findView(head)
          doAssert view != nil, "the view of the open was not found"
          raiseAt(InPageError, addr view[total div 2])
        true
      var msg = ""
      try:
        var g = openSeismic(src, progress = atEnd, opts = opts)
        g.close()
      except IOError as e:
        msg = e.msg
      doAssert fired, "the progress callback was not called at the end of the walk"
      doAssert "while it was opened" in msg, "the open did not fail: " & msg
      doAssert (", status 0x" & toHex(DeviceGone.BiggestInt, 8)) in msg, msg

    block a_replaced_writable_map_is_not_flushed:
      let bytes = readBytes(src)
      var s = openMemFileSource(src, writable = true, access = faMapped)
      let mem = s.memory
      raiseAt(InPageError, addr mem[0])
      doAssert s.readFailed and s.mapGuard.viewReplaced
      mem[s.size - 1] = 7 # the replaced range of a writable map takes writes
      doAssert mem[s.size - 1] == 7
      doAssertRaises(IOError):
        s.flush()
      s.close()
      doAssert readBytes(src) == bytes, "a replaced map reached the file"

    block what_is_not_ours_passes_on:
      let last = addVectoredExceptionHandler(0, lastHandler)
      doAssert last != nil
      var f = openSeismic(src, opts = opts)
      let mem = f.unsafeMemory
      let mid = addr mem[f.mappedSize div 2]
      var outside = 0'u64
      raiseAt(InPageError, addr outside)
      doAssert passedOn == 1, "an in-page error in no view was not passed on"
      raiseAt(AccessViolation, mid)
      doAssert passedOn == 2, "an access violation in a live view was swallowed"
      raiseAt(CppException, mid)
      doAssert passedOn == 3, "another code in a live view was swallowed"
      doAssert f.untouched, "the file was stopped by what was not a failed read"
      # A replaced read-only view reads zeros; a write to it, an execution
      # in it and another code are not ours.
      var g = openSeismic(src, opts = opts)
      let other = g.unsafeMemory
      raiseAt(InPageError, addr other[0])
      doAssert passedOn == 3 and g.readFailed
      raiseAt(AccessViolation, addr other[g.mappedSize - 1], WriteFault)
      doAssert passedOn == 4, "a write fault in a read-only view was swallowed"
      raiseAt(AccessViolation, addr other[g.mappedSize - 1], ExecuteFault)
      doAssert passedOn == 5, "an execute fault in a replaced view was swallowed"
      raiseAt(CppException, addr other[g.mappedSize - 1])
      doAssert passedOn == 6, "another code in a replaced view was swallowed"
      g.close()
      f.close()
      raiseAt(InPageError, mid)
      doAssert passedOn == 7,
        "an in-page error at a closed file's address was swallowed"
      doAssert removeVectoredExceptionHandler(last) != 0

    block an_access_violation_in_a_live_view_ends_the_process:
      let (output, code) = execCmdEx(quoteShell(getAppFilename()) & " noaccess")
      doAssert code != 0 and "survived" notin output,
        "a child read a no-access page of a live view and went on (exit " & $code & "): " &
          output

    echo "twinguard: ok"

when isMainModule:
  main()
