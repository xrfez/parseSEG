## Whether a file lies on a network file system, for `FileAccess.faAuto`:
## a mapped read of such a file is a page fault that the OS answers over the
## network, so a share that fails or hangs makes it fail or wait there.
##
## - Linux: `statfs` `f_type`: NFS, SMB, CIFS and SMB2/3, AFS, Coda, NCP,
##   Ceph, 9P (WSL's Windows drives, VM shares), Lustre, OrangeFS, BeeGFS,
##   GPFS, OCFS2, GFS2, and FUSE (sshfs, rclone, gvfs, s3fs, virtiofs: a
##   daemon in user space that can fail or hang like a server).
## - macOS and the BSDs: `statfs` without `MNT_LOCAL`, or a file system type
##   of nfs, smbfs, afpfs, webdav, cifs, ftp or a FUSE one (macfuse,
##   osxfuse, fusefs).
## - Windows: local only on a fixed drive or a RAM disk (`GetDriveTypeW` of
##   the volume, `GetVolumePathNameW`, of the path made absolute,
##   `GetFullPathNameW`, after a ``\\?\`` or ``\\?\UNC\`` prefix is taken off;
##   a `subst` drive by its folder, `QueryDosDeviceW`). Mapping also needs
##   a fixed drive (no RAM disk) with a direct drive letter whose device
##   says that neither it nor its media can be hot-plugged
##   (`IOCTL_STORAGE_GET_HOTPLUG_INFO`), on a bus other than USB, 1394, SD
##   and MMC (`IOCTL_STORAGE_QUERY_PROPERTY`): RAID, SCSI and SAS disks
##   map, a Thunderbolt enclosure or an eSATA bay does not. A query that
##   fails gives `naUnknown`, except a fixed iSCSI disk whose device query
##   already answered bus 9: a failed or short hot-plug query is still
##   `naNetwork`. A path the OS cannot make absolute is `naUnknown`.
##   A remote drive, a UNC path, a drive letter a network redirector serves
##   and a cloud placeholder (offline or recalled on access) count as network
##   storage, and so is an iSCSI disk. A removable drive, a CD-ROM and an
##   inconclusive probe are `naUnknown`.
##   A local path through a directory junction or a symbolic link is placed
##   again by its final target (`GetFinalPathNameByHandleW`): one into a share
##   is network storage, and one whose target cannot be found is `naUnknown`.
##
## `faAuto` reads unmapped on a network file system, and also when the
## answer is `naUnknown` where the OS cannot place the file with certainty
## (`unmappedByDefault`): on Windows a failed read of a map is guarded now, but
## a disk that can be unplugged would stop the whole file at its first
## failed read, so only a file known to lie on a disk that cannot be unplugged
## is mapped there. Elsewhere a file the OS cannot place is mapped.
##
## The probe takes a path. On Windows it briefly opens the volume device.

import std/strutils

type NetworkAnswer* = enum
  ## What `onNetworkFileSystem` found.
  naUnknown
    ## The OS could not tell (the call failed, or no probe here); on
    ## Windows also a drive the OS cannot identify as internal.
  naLocal ## A local file system.
  naNetwork ## A network (or user-space) file system, or a cloud placeholder.

const mapsUnknown* = not defined(windows)
  ## Whether `faAuto` maps a file whose answer is `naUnknown`: everywhere
  ## but Windows, where a disk that can be unplugged is read unmapped.

func unmappedByDefault*(answer: NetworkAnswer, mapUnknown = mapsUnknown): bool =
  ## Whether `faAuto` reads a file with this answer unmapped: on a network
  ## file system, and when the OS cannot tell unless `mapUnknown`.
  case answer
  of naNetwork:
    true
  of naLocal:
    false
  of naUnknown:
    not mapUnknown

# Linux: `statfs` `f_type` values of network file systems, as a pure function
# (tested on every OS). Any other number is a local file system.
const networkMagics = [
  0x6969'u32, # NFS
  0x517B'u32, # SMB (smbfs)
  0xFF534D42'u32, # CIFS
  0xFE534D42'u32, # SMB2/3
  0x5346414F'u32, # AFS (kAFS)
  0x6B414653'u32, # AFS (OpenAFS)
  0x73757245'u32, # Coda
  0x564C'u32, # NCP (NetWare)
  0x00C36400'u32, # Ceph
  0x01021997'u32, # 9P (v9fs)
  0x0BD00BD0'u32, # Lustre
  0x20030528'u32, # OrangeFS
  0x19830326'u32, # BeeGFS
  0x47504653'u32, # GPFS
  0x7461636F'u32, # OCFS2
  0x01161970'u32, # GFS2
  0x65735546'u32,
] # FUSE

func linuxMagicAnswer*(fType: uint32): NetworkAnswer =
  ## What a Linux `statfs` `f_type` says. A listed network file system is
  ## `naNetwork`; any other number is `naLocal` (the default).
  if fType in networkMagics: naNetwork else: naLocal

# Windows: the decisions, as pure functions (tested on every OS).
const
  DriveRemovable* = 2'u32
  DriveFixed* = 3'u32
  DriveRemote* = 4'u32
  DriveCdrom* = 5'u32
  DriveRamdisk* = 6'u32
  AttrOffline* = 0x1000'u32
  AttrRecallOnOpen* = 0x40000'u32
  AttrRecallOnDataAccess* = 0x400000'u32
  InvalidAttributes* = 0xFFFF_FFFF'u32

func driveAnswer*(driveType, attributes: uint32): NetworkAnswer =
  ## Windows: what a `GetDriveTypeW` result and the file's
  ## `GetFileAttributesW` say. Local only on a fixed drive or a RAM disk,
  ## for a file that is no cloud placeholder (offline, or recalled on open
  ## or on access: a sync provider fetches its data, and can fail).
  if driveType == DriveRemote:
    naNetwork
  elif driveType != DriveFixed and driveType != DriveRamdisk:
    naUnknown
  elif attributes == InvalidAttributes:
    naUnknown
  elif (attributes and (AttrOffline or AttrRecallOnOpen or AttrRecallOnDataAccess)) != 0:
    naNetwork
  else:
    naLocal

type Hotplug* = enum
  ## Windows: what `IOCTL_STORAGE_GET_HOTPLUG_INFO` says of a volume's device.
  hpUnknown ## The query (or the bus query on the same handle) failed.
  hpFixed ## Neither the device nor its media can be hot-plugged.
  hpMedia ## Its media can be removed or hot-plugged.
  hpDevice ## The device can be hot-plugged.

func driveAnswer*(driveType, attributes, bus: uint32, hotplug: Hotplug): NetworkAnswer =
  ## Windows: the answer for mapping. Local only for a file that is no cloud
  ## placeholder on a fixed drive (not a RAM disk) whose device can be
  ## hot-plugged neither itself nor in its media (`hotplug` is `hpFixed`), on
  ## a bus that is not a removable one; anything else is `naUnknown`. A fixed
  ## iSCSI disk is network storage: a network serves its blocks.
  ## `bus` is the raw STORAGE_BUS_TYPE, so later values count as well.
  const
    BusTypeUnknown = 0'u32
    BusType1394 = 4'u32
    BusTypeUsb = 7'u32
    BusTypeIscsi = 9'u32
    BusTypeSd = 12'u32
    BusTypeMmc = 13'u32
    BusTypeMaxReserved = 127'u32
  # Unknown (0) and MaxReserved (127) or above are a bus query that gave no
  # answer. Every other bus (RAID, SCSI and SAS, virtual disks among them)
  # maps when its device says it cannot be unplugged.
  result = driveAnswer(driveType, attributes)
  if result == naLocal and driveType == DriveFixed and bus == BusTypeIscsi:
    result = naNetwork
  elif result == naLocal and (
    driveType != DriveFixed or hotplug != hpFixed or
    bus in [BusTypeUnknown, BusType1394, BusTypeUsb, BusTypeSd, BusTypeMmc] or
    bus >= BusTypeMaxReserved
  ):
    result = naUnknown

func win32Path*(path: string): string =
  ## Windows: `path` without a ``\\?\`` or ``\\.\`` prefix, which
  ## `GetVolumePathNameW` does not take: ``\\?\UNC\server\share\x`` is
  ## ``\\server\share\x``, ``\\?\C:\x`` is ``C:\x``. Any other path (a
  ## ``\\?\Volume{...}\`` one among them) is returned as it is.
  if path.len >= 4 and path[0] in {'\\', '/'} and path[1] in {'\\', '/'} and
      path[2] in {'?', '.'} and path[3] in {'\\', '/'}:
    let rest = path.substr(4)
    if rest.len >= 4 and rest.substr(0, 2).cmpIgnoreCase("UNC") == 0 and
        rest[3] in {'\\', '/'}:
      return "\\\\" & rest.substr(4)
    if rest.len >= 2 and rest[1] == ':' and rest[0] in Letters:
      return rest
  path

func redirected*(device: string): bool =
  ## Windows: whether a drive letter's device (`QueryDosDeviceW`) is served
  ## by a network redirector (SMB, WebDAV, a remote desktop's drives; a
  ## letter mapped to a share).
  const redirectors = [
    "\\Device\\Mup\\", "\\Device\\LanmanRedirector\\", "\\Device\\WebDavRedirector\\",
    "\\Device\\RdpDr\\",
  ]
  for r in redirectors:
    if device.len >= r.len and device.substr(0, r.len - 1).cmpIgnoreCase(r) == 0:
      return true
  false

func substTarget*(device: string): string =
  ## Windows: the folder a `subst` drive stands for, from its device
  ## (`QueryDosDeviceW`: ``\??\C:\data``, ``\??\UNC\server\share``), as a
  ## path (``C:\data``, ``\\server\share``); "" for a device that is no
  ## `subst` (a disk volume, a redirector).
  if device.len < 5 or not device.startsWith("\\??\\"):
    return ""
  let rest = device.substr(4)
  if rest.len >= 4 and rest.substr(0, 2).cmpIgnoreCase("UNC") == 0 and rest[3] == '\\':
    "\\\\" & rest.substr(4)
  else:
    rest

type StorageReply* = object
  ## The parts of a STORAGE_DEVICE_DESCRIPTOR used to decide whether to map.
  ok*: bool ## DeviceIoControl succeeded.
  returned*, size*: uint32 ## Bytes returned and descriptor size in bytes.
  bus*: uint32 ## Raw STORAGE_BUS_TYPE.
  removable*: bool ## The device reports removable media.

type HotplugReply* = object
  ## The parts of a STORAGE_HOTPLUG_INFO used to decide whether to map.
  ok*: bool ## DeviceIoControl succeeded.
  returned*, size*: uint32 ## Bytes returned and the structure's size in bytes.
  mediaRemovable*, mediaHotplug*, deviceHotplug*: bool

type WinCalls* = object
  ## Windows: the system calls the probe makes, as procs, so that the probe
  ## (`windowsAnswer`) can be checked with made-up answers on any OS. Each
  ## path query returns "" (or `InvalidAttributes`, or 0 for `driveType`) on failure.
  fullPath*: proc(path: string): string {.closure, gcsafe, raises: [].}
    ## `GetFullPathNameW`: `path` made absolute against the current
    ## directory (a drive's or a share's).
  volumeOf*: proc(path: string): string {.closure, gcsafe, raises: [].}
    ## `GetVolumePathNameW`: the root of the volume `path` lies on.
  driveType*: proc(root: string): uint32 {.closure, gcsafe, raises: [].}
    ## `GetDriveTypeW`.
  dosDevice*: proc(drive: string): string {.closure, gcsafe, raises: [].}
    ## `QueryDosDeviceW` of a drive (`Z:`): the first of its device names.
  attributes*: proc(path: string): uint32 {.closure, gcsafe, raises: [].}
    ## `GetFileAttributesW`.
  openVolume*: proc(device: string): int {.closure, gcsafe, raises: [].} ## Handle or -1.
  queryStorage*: proc(handle: int): StorageReply {.closure, gcsafe, raises: [].}
    ## Device query.
  queryHotplug*: proc(handle: int): HotplugReply {.closure, gcsafe, raises: [].}
    ## Hot-plug query, on the handle of the device query.
  closeVolume*: proc(handle: int) {.closure, gcsafe, raises: [].}
    ## Close a volume handle.
  finalPath*: proc(path: string): string {.closure, gcsafe, raises: [].}
    ## `GetFinalPathNameByHandleW` of `path` opened with its links followed:
    ## the path it reaches through a directory junction or a symbolic link
    ## (``\\?\C:\x``, ``\\?\UNC\server\share\x``).

proc volumeType(calls: WinCalls, full: string, depth: int, drive: var string): uint32 =
  # The drive type of the volume of `full` (an absolute path), a `subst`
  # drive's by its folder, `DriveRemote` for a letter a redirector serves;
  # 0 (`DRIVE_UNKNOWN`) when a call fails.
  let root = calls.volumeOf(win32Path(full))
  if root.len == 0:
    return 0
  result = calls.driveType(root)
  if result != DriveRemote and root.len == 3 and root[1] == ':' and depth < 4:
    let d = calls.dosDevice(root.substr(0, 1))
    if redirected(d):
      return DriveRemote
    let target = substTarget(d)
    if target.len > 0:
      let t = calls.fullPath(target)
      return
        if t.len == 0:
          0'u32
        else:
          volumeType(calls, t, depth + 1, drive)
    # Only a direct drive letter identifies a volume we can query. In
    # particular, a subst folder may itself contain a mounted volume.
    if depth == 0 and d.len > 0 and root[0] in Letters and root[2] == '\\':
      drive = root.substr(0, 1)

proc volumeDevice(
    calls: WinCalls, drive: string, bus: var uint32
): Hotplug {.raises: [].} =
  # What the device of a drive (`Z:`) says of hot-plugging, and its `bus`;
  # `hpUnknown` when the volume cannot be opened or either query fails, with
  # `bus` set whenever the device query answered in full.
  # BusType ends at byte 32 of STORAGE_DEVICE_DESCRIPTOR,
  # before the variable-length data; DeviceHotplug at byte 7 of
  # STORAGE_HOTPLUG_INFO.
  const
    busEnd = 32'u32
    hotplugEnd = 7'u32
  let handle = calls.openVolume(r"\\.\" & drive)
  if handle == -1:
    return hpUnknown
  defer:
    calls.closeVolume(handle)
  let reply = calls.queryStorage(handle)
  if not reply.ok or min(reply.returned, reply.size) < busEnd:
    return hpUnknown
  bus = reply.bus # known before the hot-plug query: an iSCSI disk is network storage
  let plug = calls.queryHotplug(handle)
  if not plug.ok or min(plug.returned, plug.size) < hotplugEnd:
    return hpUnknown
  result =
    if plug.deviceHotplug:
      hpDevice
    elif plug.mediaHotplug or plug.mediaRemovable or reply.removable:
      hpMedia
    else:
      hpFixed

type FinalPathCalls* = object
  ## Windows: the handle calls of the final-path lookup (`finalPathVia`), as
  ## procs, so that its guards can be checked with made-up answers on any OS.
  open*: proc(path: string): int {.closure, gcsafe, raises: [].}
    ## `CreateFileW` of `path` with no access and its links followed: the
    ## handle, or -1.
  name*: proc(handle: int, size: int, text: var string): uint32 {.
    closure, gcsafe, raises: []
  .}
    ## `GetFinalPathNameByHandleW` into a buffer of `size` units: the length
    ## written, or the size needed when `size` is too small, or 0 on failure;
    ## `text` holds what was written.
  close*: proc(handle: int) {.closure, gcsafe, raises: [].} ## `CloseHandle`.

proc finalPathVia*(path: string, calls: FinalPathCalls): string {.raises: [].} =
  ## Windows: the final path of `path` by `calls`; "" when it cannot be
  ## opened or named. The handle is closed once when it was opened. The size
  ## needed is returned when the buffer is too small, so a second call fits.
  let handle = calls.open(path)
  if handle == -1:
    return ""
  defer:
    calls.close(handle)
  var size = max(path.len + 2, 1024)
  var n = calls.name(handle, size, result)
  if n >= uint32(size):
    size = int(n) + 1
    n = calls.name(handle, size, result)
  if n == 0 or n >= uint32(size):
    result = ""

proc placeAnswer(calls: WinCalls, full, path: string): NetworkAnswer =
  # Where the absolute path `full` lies, by its volume and the attributes of
  # `path` (the same file).
  var drive: string
  let kind = volumeType(calls, full, 0, drive)
  let attrs =
    if kind == DriveRemote:
      0'u32
    else:
      calls.attributes(path)
  var bus = 0'u32
  var plug = hpUnknown
  if drive.len > 0 and driveAnswer(kind, attrs) == naLocal:
    plug = calls.volumeDevice(drive, bus)
  driveAnswer(kind, attrs, bus, plug)

proc windowsAnswer*(path: string, calls: WinCalls): NetworkAnswer =
  ## Windows: where `path` lies, from what `calls` answer (see the module
  ## documentation). The path is made absolute first (`fullPath`):
  ## `GetVolumePathNameW` takes a path without a volume (`x.sgy`,
  ## ``\data\x.sgy``) as one on the boot volume, also when the current
  ## directory is on a share. When it cannot be made absolute: `naUnknown`.
  ## A local answer holds only when the path's final target (`finalPath`,
  ## through a directory junction or a symbolic link) is local too; when the
  ## final target cannot be found: `naUnknown`.
  let full = calls.fullPath(path)
  if full.len == 0:
    return naUnknown
  result = calls.placeAnswer(full, path)
  if result == naLocal:
    let target = win32Path(calls.finalPath(full))
    if target.len == 0:
      result = naUnknown
    elif target.cmpIgnoreCase(win32Path(full)) != 0:
      result = calls.placeAnswer(target, target)

when defined(linux):
  type StatFs {.importc: "struct statfs", header: "<sys/vfs.h>".} = object
    f_type: clong

  proc c_statfs(
    path: cstring, buf: ptr StatFs
  ): cint {.importc: "statfs", header: "<sys/vfs.h>".}

  proc onNetworkFileSystem*(path: string): NetworkAnswer {.raises: [].} =
    ## Where `path` lies (see the module documentation).
    var st: StatFs
    if c_statfs(path.cstring, addr st) != 0:
      return naUnknown
    linuxMagicAnswer(uint32(st.f_type))

elif defined(macosx) or defined(freebsd) or defined(openbsd) or defined(netbsd):
  type StatFs {.importc: "struct statfs", header: "<sys/mount.h>".} = object
    f_flags: uint64
    f_fstypename: array[16, char]

  var mntLocal {.importc: "MNT_LOCAL", header: "<sys/mount.h>".}: cint
  proc c_statfs(
    path: cstring, buf: ptr StatFs
  ): cint {.importc: "statfs", header: "<sys/mount.h>".}

  proc onNetworkFileSystem*(path: string): NetworkAnswer {.raises: [].} =
    ## Where `path` lies (see the module documentation).
    var st: StatFs
    if c_statfs(path.cstring, addr st) != 0:
      return naUnknown
    var name = ""
    for c in st.f_fstypename:
      if c == '\0':
        break
      name.add c
    if (st.f_flags and uint64(mntLocal)) == 0 or
        name in [
          "nfs", "smbfs", "afpfs", "webdav", "cifs", "ftp", "macfuse", "osxfuse",
          "fusefs",
        ]: naNetwork else: naLocal

elif defined(windows):
  from std/winlean import
    createFileW, closeHandle, FILE_SHARE_READ, FILE_SHARE_WRITE, FILE_SHARE_DELETE,
    OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, INVALID_HANDLE_VALUE

  type
    StorageQuery {.importc: "STORAGE_PROPERTY_QUERY", header: "<winioctl.h>".} = object
    DeviceDescriptor {.importc: "STORAGE_DEVICE_DESCRIPTOR", header: "<winioctl.h>".} = object
      size {.importc: "Size".}: uint32
      bus {.importc: "BusType".}: uint32
      removable {.importc: "RemovableMedia".}: uint8

    HotplugInfo {.importc: "STORAGE_HOTPLUG_INFO", header: "<winioctl.h>".} = object
      size {.importc: "Size".}: uint32
      mediaRemovable {.importc: "MediaRemovable".}: uint8
      mediaHotplug {.importc: "MediaHotplug".}: uint8
      deviceHotplug {.importc: "DeviceHotplug".}: uint8

  var queryProperty {.importc: "IOCTL_STORAGE_QUERY_PROPERTY", header: "<winioctl.h>".}:
    uint32
  var getHotplugInfo {.
    importc: "IOCTL_STORAGE_GET_HOTPLUG_INFO", header: "<winioctl.h>"
  .}: uint32

  proc deviceIoControl(
    handle: pointer,
    code: uint32,
    input: pointer,
    inputSize: uint32,
    output: pointer,
    outputSize: uint32,
    returned: ptr culong,
    overlapped: pointer,
  ): int32 {.stdcall, importc: "DeviceIoControl", header: "<windows.h>".}

  proc getFullPathNameW(
    name: WideCString, len: uint32, buffer: ptr Utf16Char, filePart: pointer
  ): uint32 {.stdcall, importc: "GetFullPathNameW", header: "<windows.h>".}

  proc getVolumePathNameW(
    fileName: WideCString, volume: ptr Utf16Char, len: uint32
  ): int32 {.stdcall, importc: "GetVolumePathNameW", header: "<windows.h>".}

  proc getDriveTypeW(
    root: WideCString
  ): uint32 {.stdcall, importc: "GetDriveTypeW", header: "<windows.h>".}

  proc queryDosDeviceW(
    name: WideCString, target: ptr Utf16Char, len: uint32
  ): uint32 {.stdcall, importc: "QueryDosDeviceW", header: "<windows.h>".}

  proc getFileAttributesW(
    name: WideCString
  ): uint32 {.stdcall, importc: "GetFileAttributesW", header: "<windows.h>".}

  proc getFinalPathNameByHandleW(
    handle: pointer, path: ptr Utf16Char, len, flags: uint32
  ): uint32 {.stdcall, importc: "GetFinalPathNameByHandleW", header: "<windows.h>".}

  proc fullPathOf(path: string): string {.raises: [].} =
    # `GetFullPathNameW`: the size needed is returned when the buffer is too
    # small (the current directory can be long), so a second call fits.
    let wide = newWideCString(path)
    var buf = newSeq[Utf16Char](max(path.len + 2, 1024))
    var n = getFullPathNameW(wide, uint32(buf.len), addr buf[0], nil)
    if n >= uint32(buf.len):
      buf.setLen(int(n) + 1)
      n = getFullPathNameW(wide, uint32(buf.len), addr buf[0], nil)
    if n == 0 or n >= uint32(buf.len):
      return ""
    $cast[WideCString](addr buf[0])

  proc volumeOfPath(path: string): string {.raises: [].} =
    # UTF-16 units <= UTF-8 bytes
    var volume = newSeq[Utf16Char](max(path.len + 2, 1024))
    if getVolumePathNameW(newWideCString(path), addr volume[0], uint32(volume.len)) == 0:
      return ""
    $cast[WideCString](addr volume[0])

  proc driveTypeOf(root: string): uint32 {.raises: [].} =
    getDriveTypeW(newWideCString(root))

  proc dosDeviceOf(drive: string): string {.raises: [].} =
    var device: array[1024, Utf16Char]
    if queryDosDeviceW(newWideCString(drive), addr device[0], uint32(device.len)) == 0:
      return ""
    $cast[WideCString](addr device[0]) # the first of its names

  proc attributesOf(path: string): uint32 {.raises: [].} =
    getFileAttributesW(newWideCString(path))

  proc openVolume(device: string): int {.raises: [].} =
    # No data access or elevated privileges needed for a property query.
    createFileW(
      newWideCString(device),
      0,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
      nil,
      OPEN_EXISTING,
      0,
      0,
    )

  proc queryStorage(handle: int): StorageReply {.raises: [].} =
    # A zeroed query selects StorageDeviceProperty and PropertyStandardQuery.
    # Leave room for the strings trailing the fixed descriptor.
    var query: StorageQuery
    var buffer: array[1024, uint32]
    var returned: culong
    let ok = deviceIoControl(
      cast[pointer](handle),
      queryProperty,
      addr query,
      uint32(sizeof(query)),
      addr buffer,
      uint32(sizeof(buffer)),
      addr returned,
      nil,
    )
    let descriptor = cast[ptr DeviceDescriptor](addr buffer)
    result = StorageReply(
      ok: ok != 0,
      returned: uint32(returned),
      size: descriptor.size,
      bus: descriptor.bus,
      removable: descriptor.removable != 0,
    )

  proc queryHotplug(handle: int): HotplugReply {.raises: [].} =
    # No input; FILE_ANY_ACCESS, so the zero-access volume handle serves.
    var info: HotplugInfo
    var returned: culong
    let ok = deviceIoControl(
      cast[pointer](handle),
      getHotplugInfo,
      nil,
      0,
      addr info,
      uint32(sizeof(info)),
      addr returned,
      nil,
    )
    HotplugReply(
      ok: ok != 0,
      returned: uint32(returned),
      size: info.size,
      mediaRemovable: info.mediaRemovable != 0,
      mediaHotplug: info.mediaHotplug != 0,
      deviceHotplug: info.deviceHotplug != 0,
    )

  proc closeVolume(handle: int) {.raises: [].} =
    discard closeHandle(handle)

  proc openFinal(path: string): int {.raises: [].} =
    # A directory opens with FILE_FLAG_BACKUP_SEMANTICS.
    let handle = createFileW(
      newWideCString(path),
      0,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
      nil,
      OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS,
      0,
    )
    if handle == INVALID_HANDLE_VALUE:
      -1
    else:
      int(handle)

  proc nameFinal(handle: int, size: int, text: var string): uint32 {.raises: [].} =
    var buf = newSeq[Utf16Char](size)
    result =
      getFinalPathNameByHandleW(cast[pointer](handle), addr buf[0], uint32(size), 0)
    if result > 0 and result < uint32(size):
      text = $cast[WideCString](addr buf[0])

  proc closeFinal(handle: int) {.raises: [].} =
    discard closeHandle(handle)

  proc finalPathOf(path: string): string {.raises: [].} =
    # `GetFinalPathNameByHandleW` (normalized, with a drive letter) of `path`.
    finalPathVia(
      path, FinalPathCalls(open: openFinal, name: nameFinal, close: closeFinal)
    )

  proc onNetworkFileSystem*(path: string): NetworkAnswer {.raises: [].} =
    ## Where `path` lies (see the module documentation).
    windowsAnswer(
      path,
      WinCalls(
        fullPath: fullPathOf,
        volumeOf: volumeOfPath,
        driveType: driveTypeOf,
        dosDevice: dosDeviceOf,
        attributes: attributesOf,
        openVolume: openVolume,
        queryStorage: queryStorage,
        queryHotplug: queryHotplug,
        closeVolume: closeVolume,
        finalPath: finalPathOf,
      ),
    )

else:
  proc onNetworkFileSystem*(path: string): NetworkAnswer {.raises: [].} =
    ## No probe on this OS: `naUnknown`.
    naUnknown
