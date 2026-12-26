## Windows tests: finds the view of a file that an open has mapped and not
## yet returned (a progress callback of `openSeismic`), by its first bytes.

type MemoryBasicInformation {.
  importc: "MEMORY_BASIC_INFORMATION", header: "<windows.h>"
.} = object
  BaseAddress, AllocationBase: pointer
  RegionSize: csize_t
  State, Protect, Type: uint32

proc virtualQuery(
  a: pointer, info: ptr MemoryBasicInformation, size: csize_t
): csize_t {.stdcall, importc: "VirtualQuery", header: "<windows.h>", raises: [].}

const
  MemCommit = 0x1000'u32
  MemMapped = 0x40000'u32
  PageReadable = 0xEE'u32
    # PAGE_READONLY, _READWRITE, _WRITECOPY and their EXECUTE_ forms
  PageGuard = 0x100'u32

proc findView*(head: openArray[byte]): ptr UncheckedArray[byte] {.raises: [].} =
  ## The mapped view whose first bytes are `head` (nil: none): the regions
  ## of the address space, from 0, until one is the start of a readable
  ## mapped view that begins so.
  result = nil
  var info: MemoryBasicInformation
  var at = 0'u
  while result == nil and
      virtualQuery(cast[pointer](at), addr info, csize_t(sizeof(info))) != 0:
    let base = cast[uint](info.BaseAddress)
    if info.Type == MemMapped and info.State == MemCommit and
        info.BaseAddress == info.AllocationBase and (info.Protect and PageReadable) != 0 and
        (info.Protect and PageGuard) == 0 and int(info.RegionSize) >= head.len and
        equalMem(info.BaseAddress, addr head[0], head.len):
      result = cast[ptr UncheckedArray[byte]](base)
    at = base + uint(info.RegionSize)
