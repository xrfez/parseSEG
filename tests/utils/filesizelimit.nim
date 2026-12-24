## A process-local file size limit for testing write and close failures.

when defined(posix):
  import std/[assertions, posix]

  var RLIMIT_FSIZE {.importc, header: "<sys/resource.h>".}: cint
  proc c_sigaction(sig: cint, act, old: ptr Sigaction): cint {.
    importc: "sigaction", header: "<signal.h>".}

  template withFileSizeLimit*(bytes: int, body: untyped) =
    ## Makes writes over the cap fail with EFBIG and restores process state.
    block:
      var originalLimit, capped: RLimit
      doAssert getrlimit(RLIMIT_FSIZE, originalLimit) == 0
      capped = originalLimit
      capped.rlim_cur = bytes
      var ignore, originalAction: Sigaction
      ignore.sa_handler = SIG_IGN
      doAssert sigemptyset(ignore.sa_mask) == 0
      doAssert c_sigaction(SIGXFSZ, addr ignore, addr originalAction) == 0
      defer: doAssert c_sigaction(SIGXFSZ, addr originalAction, nil) == 0
      doAssert setrlimit(RLIMIT_FSIZE, capped) == 0
      defer: doAssert setrlimit(RLIMIT_FSIZE, originalLimit) == 0
      body
