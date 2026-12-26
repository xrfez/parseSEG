## How `faAuto` decides, as far as it can be checked on any OS: the Windows
## rule is pure functions of what the system calls answer (`GetDriveTypeW`,
## `GetFileAttributesW`, `QueryDosDeviceW`, `DeviceIoControl`) and of the path, tested as
## tables; twincross compiles the calls for Windows. On Windows a file is
## mapped only on a fixed drive that cannot be unplugged when it is no cloud
## placeholder: a failed mapped read stops the whole file until reopened, so
## an unpluggable disk is not mapped; elsewhere an answer the OS cannot give
## still maps (the `SIGBUS` guard takes a failed read). Seen failing with
## 0.12.0's rule in `driveAnswer` (all but `DRIVE_REMOTE` local):
## "placeholder (on access): naLocal". The whole Windows probe
## (`windowsAnswer`) runs here against a made-up machine (its current
## directory on a mapped drive or a share, a `subst` drive onto a share, a
## placeholder); seen failing with the path given to `GetVolumePathNameW` as
## it is: "cwd Z:\: x.sgy: naLocal" (a relative path is taken as one on the
## boot volume). Ignoring the bus mapped a fixed USB disk. Overriding a
## network answer hid a cloud placeholder on USB.
## Without the volume query a USB disk mapped. Accepting a folder or a
## subst queried the wrong volume. Ignoring open, query or length failures
## used an invalid handle or trusted a partial reply. Omitting the close
## leaked a handle, and ignoring removable media mapped an external disk.
## Ignoring the hot-plug answer mapped a Thunderbolt enclosure ("bus 1,
## hpUnknown"); a bus check without USB, 1394, SD and MMC mapped a card
## reader ("bus 4, hpFixed"), and taking any drive type a RAM disk.
## Without the hot-plug query a Thunderbolt enclosure mapped ("T:\x.sgy:
## naLocal"); ignoring its failure or length trusted a partial reply.
## A directory junction or symbolic link (`finalPath`, GetFinalPathNameByHandleW)
## is placed by its final target: seen failing with the volume of the path
## as given ("cwd C:\work: j\x.sgy: naLocal"); with a target that cannot be
## found taken as no link ("gone\x.sgy: naLocal"); resolving any answer, not
## only a local one, mapped a subst ("L:\x.sgy: naLocal"); and placing a path
## that is no link twice opened its volume twice. An iSCSI disk (bus 9) is
## network storage: seen failing with it taken as any internal bus ("bus 9,
## hpUnknown"), and with the rule on any drive type ("RAM disk bus 9").
## Dropping the bus when the hot-plug query failed or answered short left an
## iSCSI disk unknown ("iSCSI, hot-plug ok false"); `finalPathVia` seen
## failing with the invalid-handle check removed ("named invalid handle"),
## the buffer retry removed ("buffer retry"), the close removed ("closed 0"),
## and `windowsAnswer` with a case-sensitive comparison of the final path
## ("a case-only variant: volume opened 2 times"). Leaving the result-clearing
## guard out of `finalPathVia` kept the partial text ("still too small after
## the retry: \\?\C:\partial").
## Linux `statfs` magics: OrangeFS and BeeGFS are network file systems, and an
## unknown number stays local. Seen failing with those two left out of the
## list ("OrangeFS: naLocal", "BeeGFS: naLocal") and with the default flipped
## to network ("unknown ext: naNetwork").

import std/[assertions, os, strutils]

import parseSEG

import parseSEG/io/memsource

import parseSEG/private/netfs

import ./utils/testutils

proc main*() =
  block drive_answers:
    const normal = 0x80'u32 # FILE_ATTRIBUTE_NORMAL
    const archive = 0x20'u32 # FILE_ATTRIBUTE_ARCHIVE
    for (kind, attrs, want, what) in [
      (DriveFixed, normal, naLocal, "fixed"),
      (DriveFixed, archive, naLocal, "fixed, archive"),
      (DriveRamdisk, normal, naLocal, "RAM disk"),
      (DriveRemote, normal, naNetwork, "remote"),
      (DriveRemote, InvalidAttributes, naNetwork, "remote, no attributes"),
      (
        DriveFixed,
        archive or AttrRecallOnDataAccess,
        naNetwork,
        "placeholder (on access)",
      ),
      (DriveFixed, AttrRecallOnOpen, naNetwork, "placeholder (on open)"),
      (DriveFixed, AttrOffline, naNetwork, "offline"),
      (DriveRamdisk, AttrRecallOnDataAccess, naNetwork, "RAM disk placeholder"),
      (DriveFixed, InvalidAttributes, naUnknown, "fixed, attributes failed"),
      (DriveRemovable, normal, naUnknown, "removable"),
      (DriveCdrom, normal, naUnknown, "CD-ROM"),
      (0'u32, normal, naUnknown, "DRIVE_UNKNOWN (and a failed probe)"),
      (1'u32, normal, naUnknown, "DRIVE_NO_ROOT_DIR"),
      (7'u32, normal, naUnknown, "a type of a later Windows"),
    ]:
      let got = driveAnswer(kind, attrs)
      doAssert got == want, what & ": " & $got

  block buses_and_hotplug:
    # Every STORAGE_BUS_TYPE (0-20, 127) and values beyond, with each hot-plug
    # answer: only a fixed drive whose device cannot be unplugged, on a bus
    # that is not USB (7), 1394 (4), SD (12) or MMC (13), maps. A fixed
    # iSCSI disk (9), whatever its hot-plug answer, is network storage.
    const removable = [4'u32, 7, 12, 13]
    const unanswered = [0'u32, 127, 128, high(uint32)]
    var buses: seq[uint32] = @[]
    for bus in 0'u32 .. 20'u32:
      buses.add bus
    buses.add [21'u32, 126, 127, 128, high(uint32)]
    for bus in buses:
      for plug in Hotplug:
        let mapped = plug == hpFixed and bus notin removable and bus notin unanswered
        let want =
          if bus == 9:
            naNetwork
          elif mapped:
            naLocal
          else:
            naUnknown
        let what = "bus " & $bus & ", " & $plug
        doAssert driveAnswer(DriveFixed, 0x80, bus, plug) == want, what
        doAssert driveAnswer(DriveRamdisk, 0x80, bus, plug) == naUnknown,
          "RAM disk " & what
        for kind in [DriveRemovable, DriveCdrom, 0'u32, 1, 7]:
          doAssert driveAnswer(kind, 0x80, bus, plug) == naUnknown, $kind & " " & what
        doAssert driveAnswer(DriveRemote, 0x80, bus, plug) == naNetwork,
          "remote " & what
        doAssert driveAnswer(DriveFixed, AttrOffline, bus, plug) == naNetwork,
          "placeholder " & what
        doAssert driveAnswer(DriveFixed, InvalidAttributes, bus, plug) == naUnknown,
          "no attributes " & what
    # RAID (8), SCSI (1) and SAS (10) disks that cannot be unplugged map; a
    # Thunderbolt NVMe enclosure (17) or an eSATA bay (11) says it can.
    for bus in [8'u32, 1, 10, 3, 11, 17]:
      doAssert driveAnswer(DriveFixed, 0x20, bus, hpFixed) == naLocal,
        "internal " & $bus
      doAssert driveAnswer(DriveFixed, 0x20, bus, hpDevice) == naUnknown,
        "hot-plug " & $bus

  block what_auto_does_with_an_answer:
    # Windows (unpluggable): only a local answer maps.
    doAssert unmappedByDefault(naNetwork, mapUnknown = false)
    doAssert unmappedByDefault(naUnknown, mapUnknown = false)
    doAssert not unmappedByDefault(naLocal, mapUnknown = false)
    # POSIX (the guard): only a network answer reads unmapped, as in 0.12.0.
    doAssert unmappedByDefault(naNetwork, mapUnknown = true)
    doAssert not unmappedByDefault(naUnknown, mapUnknown = true)
    doAssert not unmappedByDefault(naLocal, mapUnknown = true)
    doAssert mapsUnknown == not defined(windows)

  block windows_paths:
    for (path, want) in [
      (r"\\?\C:\data\x.sgy", r"C:\data\x.sgy"),
      (r"\\?\UNC\server\share\x.sgy", r"\\server\share\x.sgy"),
      (r"\\?\unc\server\share", r"\\server\share"),
      (r"\\.\D:\x", r"D:\x"),
      (r"//?/C:/data/x.sgy", r"C:/data/x.sgy"),
      (
        r"\\?\Volume{0b1c2d3e-0000-0000-0000-100000000000}\x.sgy",
        r"\\?\Volume{0b1c2d3e-0000-0000-0000-100000000000}\x.sgy",
      ),
      (r"\\?\UNCX\x", r"\\?\UNCX\x"),
      (r"\\?\", r"\\?\"),
      (r"C:\data\x.sgy", r"C:\data\x.sgy"),
      (r"\\server\share\x.sgy", r"\\server\share\x.sgy"),
      (r"relative\x.sgy", r"relative\x.sgy"),
      ("", ""),
    ]:
      doAssert win32Path(path) == want, path & ": " & win32Path(path)

  block drive_letter_devices:
    for (device, target, remote) in [
      (r"\??\C:\data", r"C:\data", false),
      (r"\??\UNC\server\share\dir", r"\\server\share\dir", false),
      (r"\??\unc\server\share", r"\\server\share", false),
      (r"\??\Z:\projects", r"Z:\projects", false),
      (r"\Device\HarddiskVolume3", "", false),
      (r"\Device\CdRom0", "", false),
      (r"\Device\LanmanRedirector\;Z:000000000001a2b3\server\share", "", true),
      (r"\Device\Mup\;LanmanRedirector\;Z:000000000001a2b3\server\share", "", true),
      (r"\device\mup\;RdpDr\;:1\tsclient\C", "", true),
      (r"\Device\WebDavRedirector\;W:0000\host\DavWWWRoot", "", true),
      (r"\Device\RdpDr\;:1\tsclient\C", "", true),
      (r"\Device\Mupx", "", false),
      ("", "", false),
    ]:
      doAssert substTarget(device) == target, device & ": " & substTarget(device)
      doAssert redirected(device) == remote, device

  proc windowsMachine(cwd: string): WinCalls =
    ## A made-up Windows machine whose current directory is `cwd` (a drive's,
    ## `C:\work`, or a share's, `\\server\share\dir`). Drives: C: fixed
    ## (NVMe), R: RAID, V: a VM's SCSI disk, T: a Thunderbolt NVMe enclosure,
    ## B: an eSATA bay, U: a USB disk and K: a card reader that say they cannot
    ## be unplugged, I: an iSCSI disk, M: a RAM disk, E: removable, Z: mapped
    ## to `\\server\share` (remote), S: a `subst` of
    ## `\\server\share\proj` that the drive type calls fixed (the worst case),
    ## L: a `subst` of `C:\data`. `GetVolumePathNameW` gives the boot volume for
    ## a path without a volume, as Microsoft documents. A path "bad" cannot be
    ## made absolute.
    proc root(p: string): string =
      # The volume part of an absolute path: `C:\` or `\\server\share\`.
      if p.len >= 3 and p[1] == ':' and p[2] == '\\':
        return p.substr(0, 2)
      if p.startsWith("\\\\"):
        let parts = p.substr(2).split('\\')
        if parts.len >= 2:
          return "\\\\" & parts[0] & "\\" & parts[1] & "\\"
      ""

    result.fullPath = proc(p: string): string =
      if p == "bad":
        ""
      elif p.startsWith("\\\\") or (p.len >= 3 and p[1] == ':' and p[2] == '\\'):
        p
      elif p.startsWith("\\"):
        root(cwd).substr(0, root(cwd).len - 2) & p # rooted: cwd's volume
      else:
        cwd & "\\" & p
    result.volumeOf = proc(p: string): string =
      if p.startsWith(r"C:\mount\"):
        r"C:\mount\"
      elif p.startsWith(r"\\?\Volume{abc}\"):
        r"\\?\Volume{abc}\"
      elif p.startsWith("\\\\?\\") or p.startsWith("\\\\.\\"):
        "" # not taken
      elif root(p).len == 0:
        "C:\\" # no volume: the boot volume
      else:
        root(p)
    result.driveType = proc(r: string): uint32 =
      case r.toUpperAscii
      of r"C:\", r"L:\", r"S:\", r"U:\", r"D:\", r"R:\", r"V:\", r"T:\", r"B:\", r"K:\",
          r"I:\", r"C:\MOUNT\", r"\\?\VOLUME{ABC}\":
        DriveFixed
      of "M:\\":
        DriveRamdisk
      of "E:\\":
        DriveRemovable
      of "Z:\\":
        DriveRemote
      of "\\\\SERVER\\SHARE\\":
        DriveRemote
      else:
        1'u32 # DRIVE_NO_ROOT_DIR
    result.dosDevice = proc(d: string): string =
      case d.toUpperAscii
      of "C:", "E:", "U:", "R:", "V:", "T:", "B:", "K:", "M:", "I:":
        "\\Device\\HarddiskVolume3"
      of "Z:":
        "\\Device\\LanmanRedirector\\;Z:000000000001a2b3\\server\\share"
      of "S:":
        "\\??\\UNC\\server\\share\\proj"
      of "L:":
        "\\??\\C:\\data"
      else:
        ""
    result.attributes = proc(p: string): uint32 =
      if p.endsWith("online-only.sgy"):
        0x20'u32 or AttrRecallOnDataAccess
      else:
        0x80'u32
    const devices = "CRVTBUKMI" # handle 1 is C:
    const buses = [17'u32, 8, 1, 17, 11, 7, 12, 14, 9]
    result.openVolume = proc(device: string): int =
      let i = devices.find(device[^2])
      doAssert device.len == 6 and device.startsWith(r"\\.\") and i >= 0,
        "unexpected volume " & device
      i + 1
    result.queryStorage = proc(handle: int): StorageReply =
      StorageReply(ok: true, returned: 100, size: 100, bus: buses[handle - 1])
    result.queryHotplug = proc(handle: int): HotplugReply =
      HotplugReply(
        ok: true,
        returned: 8,
        size: 8,
        deviceHotplug: devices[handle - 1] == 'T',
        mediaHotplug: devices[handle - 1] == 'B',
      )
    result.closeVolume = proc(handle: int) =
      discard
    result.finalPath = proc(p: string): string =
      # Links on C:: `j` a junction and `link` a symbolic link onto the share,
      # `usb` a junction onto U:, `iscsi` onto I:, `self` onto C:\data, `gone` one whose
      # target cannot be found; `x-link.sgy` a file link onto the share.
      # Any other path gives itself (with `\\?\`), a subst drive its folder's,
      # a volume without a letter none.
      const links = [
        (r"C:\work\j\", r"\\server\share\proj\"),
        (r"C:\work\link\", r"\\server\share\"),
        (r"C:\work\usb\", r"U:\data\"),
        (r"C:\work\self\", r"C:\data\"),
        (r"C:\work\gone\", ""),
        (r"C:\work\iscsi\", r"I:\"),
        (r"C:\work\x-link.sgy", r"\\server\share\x.sgy"),
      ]
      var final = win32Path(p)
      for (link, target) in links:
        if final.toUpperAscii.startsWith(link.toUpperAscii):
          final =
            if target.len == 0:
              ""
            else:
              target & final.substr(link.len)
      if final.toUpperAscii.startsWith(r"L:\"):
        final = r"C:\data" & final.substr(2)
      elif final.toUpperAscii.startsWith(r"S:\"):
        final = r"\\server\share\proj" & final.substr(2)
      if final.len == 0 or final.startsWith(r"\\?\Volume"):
        ""
      elif final.startsWith("\\\\"):
        r"\\?\UNC\" & final.substr(2)
      else:
        r"\\?\" & final

  block the_windows_probe:
    for (cwd, path, want) in [
      (r"C:\work", r"x.sgy", naLocal),
      (r"C:\work", r"C:\data\x.sgy", naLocal),
      (r"C:\work", r"\\?\C:\data\x.sgy", naLocal),
      (r"Z:\", r"x.sgy", naNetwork), # a relative path, cwd on a mapped drive
      (r"Z:\proj", r"\data\x.sgy", naNetwork), # rooted, cwd on a mapped drive
      (r"\\server\share\dir", r"x.sgy", naNetwork), # cwd on a share
      (r"\\server\share\dir", r"\data\x.sgy", naNetwork),
      (r"C:\work", r"Z:\x.sgy", naNetwork),
      (r"C:\work", r"\\server\share\x.sgy", naNetwork),
      (r"C:\work", r"\\?\UNC\server\share\x.sgy", naNetwork),
      (r"C:\work", r"S:\x.sgy", naNetwork), # subst onto a share
      (r"C:\work", r"R:\x.sgy", naLocal), # RAID (Intel RST)
      (r"C:\work", r"V:\x.sgy", naLocal), # a VM's SCSI disk
      (r"C:\work", r"T:\x.sgy", naUnknown), # Thunderbolt: device hot-plug
      (r"C:\work", r"B:\x.sgy", naUnknown), # eSATA bay: media hot-plug
      (r"C:\work", r"U:\x.sgy", naUnknown), # fixed USB disk
      (r"C:\work", r"K:\x.sgy", naUnknown), # SD card reader
      (r"C:\work", r"I:\x.sgy", naNetwork), # an iSCSI disk
      (r"C:\work", r"iscsi\x.sgy", naNetwork), # a junction onto it
      (r"C:\work", r"M:\x.sgy", naUnknown), # RAM disk
      (r"C:\work", r"L:\x.sgy", naUnknown), # subst onto a local folder
      (r"C:\work", r"C:\mount\x.sgy", naUnknown),
      (r"C:\work", r"\\?\Volume{abc}\x.sgy", naUnknown),
      (r"C:\work", r"D:\x.sgy", naUnknown), # QueryDosDevice failed
      (r"C:\work", r"E:\x.sgy", naUnknown), # removable
      (r"C:\work", r"Q:\x.sgy", naUnknown), # no such drive
      (r"C:\work", r"online-only.sgy", naNetwork), # a placeholder
      (r"Z:\", r"bad", naUnknown), # not made absolute
      (r"C:\work", r"j\x.sgy", naNetwork), # a junction onto the share
      (r"C:\work", r"C:\work\J\x.sgy", naNetwork),
      (r"C:\work\j", r"x.sgy", naNetwork), # cwd inside the junction
      (r"C:\work", r"\\?\C:\work\j\x.sgy", naNetwork),
      (r"C:\work", r"link\x.sgy", naNetwork), # a symbolic link onto the share
      (r"C:\work", r"x-link.sgy", naNetwork), # a file link onto the share
      (r"C:\work", r"usb\x.sgy", naUnknown), # a junction onto a USB disk
      (r"C:\work", r"gone\x.sgy", naUnknown), # no final path: never local
      (r"C:\work", r"self\x.sgy", naLocal),
    ]: # a junction onto the same disk
      let got = windowsAnswer(path, windowsMachine(cwd))
      doAssert got == want, "cwd " & cwd & ": " & path & ": " & $got
      doAssert unmappedByDefault(got, mapUnknown = false) == (want != naLocal)

  block final_target:
    # A path that is no link is placed once; one through a link, again by
    # its target.
    var calls = windowsMachine(r"C:\work")
    var opens = 0
    let open = calls.openVolume
    calls.openVolume = proc(device: string): int =
      inc opens
      open(device)
    doAssert windowsAnswer(r"C:\data\x.sgy", calls) == naLocal
    doAssert opens == 1, "a path that is no link: volume opened " & $opens & " times"
    doAssert windowsAnswer(r"self\x.sgy", calls) == naLocal
    doAssert opens == 3,
      "a junction onto the same disk: volume opened " & $(opens - 1) & " times"

  block final_target_case:
    # Windows normalizes the case of the final path: a path that is no link
    # comes back as a case-only variant and is still placed once.
    var calls = windowsMachine(r"C:\work")
    var opens = 0
    let open = calls.openVolume
    let final = calls.finalPath
    calls.openVolume = proc(device: string): int =
      inc opens
      open(device)
    calls.finalPath = proc(p: string): string =
      final(p).toUpperAscii
    doAssert windowsAnswer(r"C:\data\x.sgy", calls) == naLocal
    doAssert opens == 1, "a case-only variant: volume opened " & $opens & " times"

  block final_path_handle:
    var opened, named, closed = 0
    var handle = -1
    var needed = 0'u32 # what the first call answers: 0 fails, else the size needed
    var calls = FinalPathCalls()
    calls.open = proc(path: string): int =
      inc opened
      handle
    calls.name = proc(h: int, size: int, text: var string): uint32 =
      doAssert h == 7, "named invalid handle"
      inc named
      if needed == 0:
        return 0
      if size <= int(needed):
        return needed # too small: the size needed
      text = r"\\?\C:\x"
      uint32(text.len)
    calls.close = proc(h: int) =
      doAssert h == 7, "closed invalid handle"
      inc closed
    doAssert finalPathVia("x", calls) == "" and opened == 1 and named == 0 and
      closed == 0, "invalid handle"
    handle = 7
    doAssert finalPathVia("x", calls) == "" and named == 1 and closed == 1,
      "name failed"
    needed = 5000
    doAssert finalPathVia("x", calls) == r"\\?\C:\x", "buffer retry"
    doAssert named == 3 and closed == 2,
      "retry: named " & $named & ", closed " & $closed
    calls.name = proc(h: int, size: int, text: var string): uint32 =
      text = r"\\?\C:\partial" # oversized reply still wrote a path
      uint32(size + 5)
    let over = finalPathVia("x", calls)
    doAssert over == "", "still too small after the retry: " & over
    doAssert closed == 3, "closed " & $closed

  block volume_query:
    var calls = windowsMachine(r"C:\work")
    var opens, queries, plugQueries, closes = 0
    var handle = -1
    var reply = StorageReply(ok: true, returned: 64, size: 64, bus: 11)
    var plug = HotplugReply(ok: true, returned: 8, size: 8)
    calls.openVolume = proc(device: string): int =
      inc opens
      handle
    calls.queryStorage = proc(h: int): StorageReply =
      doAssert h == 42, "queried invalid handle"
      inc queries
      reply
    calls.queryHotplug = proc(h: int): HotplugReply =
      doAssert h == 42, "asked hot-plug of invalid handle"
      inc plugQueries
      plug
    calls.closeVolume = proc(h: int) =
      doAssert h == 42, "closed invalid handle"
      inc closes
    for path in [
      r"L:\x", r"C:\mount\x", r"\\?\Volume{abc}\x", r"D:\x", r"E:\x", r"Z:\x",
      "online-only.sgy",
    ]:
      discard windowsAnswer(path, calls)
      doAssert opens == 0, "queried " & path
    doAssert windowsAnswer("x", calls) == naUnknown, "open failed"
    doAssert opens == 1 and queries == 0 and plugQueries == 0 and closes == 0
    handle = 42
    for (ok, returned, size, removable, want, what) in [
      (false, 64'u32, 64'u32, false, naUnknown, "query failed"),
      (true, 31'u32, 64'u32, false, naUnknown, "short reply"),
      (true, 64'u32, 31'u32, false, naUnknown, "short descriptor"),
      (true, 64'u32, 64'u32, true, naUnknown, "removable media"),
      (true, 64'u32, 64'u32, false, naLocal, "internal SATA"),
    ]:
      reply = StorageReply(
        ok: ok, returned: returned, size: size, bus: 11, removable: removable
      )
      let asked = plugQueries
      doAssert windowsAnswer("x", calls) == want, what
      doAssert queries == opens - 1 and closes == queries, "volume handle leaked"
      doAssert (plugQueries > asked) == (ok and min(returned, size) >= 32),
        "hot-plug " & what
    # An iSCSI disk is network storage whatever its hot-plug query says.
    reply = StorageReply(ok: true, returned: 64, size: 64, bus: 9)
    for (plugOk, returned) in [(false, 8'u32), (true, 6'u32), (true, 8'u32)]:
      plug = HotplugReply(ok: plugOk, returned: returned, size: 8)
      doAssert windowsAnswer("x", calls) == naNetwork, "iSCSI, hot-plug ok " & $plugOk
    reply = StorageReply(ok: true, returned: 64, size: 64, bus: 11)
    for (plugOk, returned, size, removable, media, device, want, what) in [
      (false, 8'u32, 8'u32, false, false, false, naUnknown, "hot-plug query failed"),
      (true, 6'u32, 8'u32, false, false, false, naUnknown, "short hot-plug reply"),
      (true, 8'u32, 6'u32, false, false, false, naUnknown, "short hot-plug info"),
      (true, 8'u32, 8'u32, true, false, false, naUnknown, "media removable"),
      (true, 8'u32, 8'u32, false, true, false, naUnknown, "media hot-plug"),
      (true, 8'u32, 8'u32, false, false, true, naUnknown, "device hot-plug"),
      (true, 7'u32, 7'u32, false, false, false, naLocal, "not hot-pluggable"),
    ]:
      plug = HotplugReply(
        ok: plugOk,
        returned: returned,
        size: size,
        mediaRemovable: removable,
        mediaHotplug: media,
        deviceHotplug: device,
      )
      let asked = plugQueries
      doAssert windowsAnswer("x", calls) == want, what
      doAssert plugQueries == asked + 1, "hot-plug not asked: " & what
      doAssert queries == opens - 1 and closes == queries,
        "volume handle leaked: " & what

  block linux_statfs_magics:
    # Each listed `f_type` is a network file system. An unknown number (ext2)
    # stays local, the default.
    for (magic, name) in [
      (0x6969'u32, "NFS"),
      (0x517B'u32, "SMB"),
      (0xFF534D42'u32, "CIFS"),
      (0xFE534D42'u32, "SMB2"),
      (0x5346414F'u32, "AFS"),
      (0x6B414653'u32, "OpenAFS"),
      (0x73757245'u32, "Coda"),
      (0x564C'u32, "NCP"),
      (0x00C36400'u32, "Ceph"),
      (0x01021997'u32, "9P"),
      (0x0BD00BD0'u32, "Lustre"),
      (0x20030528'u32, "OrangeFS"),
      (0x19830326'u32, "BeeGFS"),
      (0x47504653'u32, "GPFS"),
      (0x7461636F'u32, "OCFS2"),
      (0x01161970'u32, "GFS2"),
      (0x65735546'u32, "FUSE"),
    ]:
      doAssert linuxMagicAnswer(magic) == naNetwork,
        name & ": " & $linuxMagicAnswer(magic)
    doAssert linuxMagicAnswer(0xEF53'u32) == naLocal,
      "unknown ext: " & $linuxMagicAnswer(0xEF53'u32)

  block resolve_on_this_os:
    let local = demoDir() / "survey.sgy"
    doAssert resolveAccess(local, faMapped) == faMapped
    doAssert resolveAccess(local, faUnmapped) == faUnmapped
    when defined(windows):
      let answer = onNetworkFileSystem(local)
      doAssert resolveAccess(local, faAuto) ==
        (if answer == naLocal: faMapped else: faUnmapped)
      doAssert resolveAccess(local / "none", faAuto) == faUnmapped
    when defined(linux):
      # A local disk maps; a path the OS cannot place (statfs fails) maps too:
      # the guard takes a failed read (unchanged from 0.12.0).
      let answer = onNetworkFileSystem(local)
      if answer == naLocal:
        doAssert resolveAccess(local, faAuto) == faMapped
      doAssert onNetworkFileSystem(local / "none") == naUnknown
      doAssert resolveAccess(local / "none", faAuto) == faMapped

  echo "tnetfs: ok"

when isMainModule:
  main()
