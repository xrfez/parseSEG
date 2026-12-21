## The form of `statusNote`: "" when no status is stored, otherwise
## ", status 0x" and eight hex digits of the stored NTSTATUS. Seen failing
## with the suffix built beside the helper (the comma and "0x" left out):
## a stored 0xC000026E came out as "status C000026E".

import std/assertions

import parseSEG/private/mapguard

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

when isMainModule: main()
