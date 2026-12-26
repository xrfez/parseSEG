## A process-local file size limit for testing write and close failures.

when defined(posix):
  import std/[assertions, posix]

  var RLIMIT_FSIZE {.importc, header: "<sys/resource.h>".}: cint
  proc c_sigaction(
    sig: cint, act, old: ptr Sigaction
  ): cint {.importc: "sigaction", header: "<signal.h>".}

  template withFileSizeLimit*(bytes: int, body: untyped) =
    ## Makes writes over the cap fail with EFBIG and restores process state. Standard output is
    ## flushed first, under the old cap, so text written before the call is not lost.
    block:
      flushFile(stdout)
      var originalLimit, capped: RLimit
      doAssert getrlimit(RLIMIT_FSIZE, originalLimit) == 0
      capped = originalLimit
      capped.rlim_cur = bytes
      var ignore, originalAction: Sigaction
      ignore.sa_handler = SIG_IGN
      doAssert sigemptyset(ignore.sa_mask) == 0
      doAssert c_sigaction(SIGXFSZ, addr ignore, addr originalAction) == 0
      defer:
        doAssert c_sigaction(SIGXFSZ, addr originalAction, nil) == 0
      doAssert setrlimit(RLIMIT_FSIZE, capped) == 0
      defer:
        doAssert setrlimit(RLIMIT_FSIZE, originalLimit) == 0
      body

  template withStdioOutsideLimit*(body: untyped) =
    ## Runs the body with standard output and error on /dev/null, so a size limit does not
    ## stop their writes when they go to a file over it. Restores both descriptors after the
    ## body, also when it raises, and leaves no descriptor open.
    block:
      flushFile(stdout)
      flushFile(stderr)
      let nullFd = open("/dev/null", O_WRONLY)
      doAssert nullFd >= 0
      let savedOut = dup(1.cint)
      let savedErr = dup(2.cint)
      doAssert savedOut >= 0 and savedErr >= 0
      doAssert dup2(nullFd, 1.cint) == 1 and dup2(nullFd, 2.cint) == 2
      doAssert close(nullFd) == 0
      defer:
        flushFile(stdout)
        flushFile(stderr)
        doAssert dup2(savedOut, 1.cint) == 1 and dup2(savedErr, 2.cint) == 2
        doAssert close(savedOut) == 0 and close(savedErr) == 0
      body
