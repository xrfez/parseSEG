## The form of `statusNote`: "" when no status is stored, otherwise
## ", status 0x" and eight hex digits of the stored NTSTATUS. Seen failing
## with the suffix built beside the helper (the comma and "0x" left out):
## a stored 0xC000026E came out as "status C000026E".
##
## The status is kept for the whole open: a registration that shares the
## stop (a writable remap by `openEditor(f)`, the file `release` returns)
## reports the status stored through another. Seen failing with the status
## kept per registration (`GuardSlot`): "the editor's map lost the status".

import std/[assertions, os]

import parseSEG
from parseSEG/model/traceindex import unsafeGuard
import parseSEG/private/mapguard

import ./utils/testutils

const Detached = 0xC000026E'u32 # STATUS_DEVICE_REMOVED: a detached virtual disk

proc main*() =
  block status_note_names_a_stored_status:
    let g = newTrackSlot()
    doAssert statusNote(g) == ""
    g.noteGuardStatus(0xC000026E'u32)
    doAssert g.guardStatus == 0xC000026E'u32
    doAssert statusNote(g) == ", status 0xC000026E"
    g.noteGuardStatus(1)
    doAssert statusNote(g) == ", status 0x00000001"
    g.noteGuardStatus(0)
    doAssert statusNote(g) == ""
    freeTrackSlot(g)

  block a_status_is_kept_for_every_registration_of_the_open:
    let g = newTrackSlot()
    let shared = newTrackSlot(g)
    g.noteGuardStatus(Detached)
    doAssert shared.guardStatus == Detached, "the shared stop lost the status"
    doAssert statusNote(shared) == ", status 0xC000026E"
    let other = newTrackSlot()
    doAssert other.guardStatus == 0, "another open got the status"
    freeTrackSlot(other)
    freeTrackSlot(shared)
    freeTrackSlot(g)

  block the_editors_map_and_the_released_file_report_it:
    let dir = scratchDir("parseseg_tstatusnote")
    let path = dir / "survey.sgy"
    copyFile(demoDir() / "survey.sgy", path)
    var f = openSeismic(path)
    let first = f.unsafeGuard
    doAssert first != nil
    first.noteGuardStatus(Detached)
    var ed = openEditor(move f)
    doAssert ed.file.unsafeGuard != first, "openEditor(f) did not remap"
    doAssert ed.file.unsafeGuard.guardStatus == Detached,
      "the editor's map lost the status"
    var r = release(move ed)
    doAssert r.unsafeGuard.guardStatus == Detached, "the released file lost the status"
    r.close()

when isMainModule:
  main()
