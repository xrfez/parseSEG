# Strict build configuration and task orchestrator for parseSEG

switch("outdir", "bin")

let zigccExe =
  if findExe("zigcc").len > 0:
    "zigcc"
  elif defined(windows):
    "tools/zigcc.cmd"
  else:
    "./tools/zigcc"

const cliMain = "src/parseSEG/cli.nim" ## The `parseSEG` command line tool (Phase 7).

# ---------------------------------------------------------- build caches --
# Release builds never reuse a cache: each gets its own nimcache under
# nimcache/, wiped first, and incremental compilation off. Development builds
# (test, nimDebug, zigDebug) use the default cache, and Nim 2.4's incremental
# compilation when PARSESEG_IC=1 (experimental: it needs working `nifler` and
# `nifmake` next to the compiler).

proc release(name: string): string =
  ## Flags for a release build: a fresh nimcache/<name>, IC off.
  let dir = "nimcache/release-" & name
  rmDir dir
  " --ic:off --nimcache:" & dir & " "

proc dev(): string =
  ## Flags for a development build: IC when PARSESEG_IC=1.
  if getEnv("PARSESEG_IC") == "1": " --ic:on " else: " "

# The CPU baseline of the default builds (owner, 15.3): x86-64-v3 (AVX2,
# Haswell 2013 / Zen 1 2017 and later) on x86-64 hosts, where it decodes
# big-endian IEEE and SEG-D 8058 2x faster than baseline SSE2. Other CPUs
# (arm64) keep the compiler's default. `nimPortable`/`zigPortable` are the
# baseline x86-64 (v1, SSE2) builds for older CPUs; the *Release tasks
# target the build host (-march=native).
const
  cpuTarget = when defined(amd64): " --passC:-march=x86-64-v3 " else: " "
  baseTarget = when defined(amd64): " --passC:-march=x86-64 " else: " "

task cli,
  "Build the parseSEG command line tool (bin/parseSEG, x86-64-v3; `bin/parseSEG help`)":
  selfExec "c -d:release" & cpuTarget & release("cli") & "-o:bin/parseSEG " & cliMain

task nimRelease, "Build native host-optimized binary (aggressive speed, march=native)":
  ## Compiles high-performance binary optimized strictly for the current host CPU.
  selfExec "c -d:release -d:danger --opt:speed --passC:\"-march=native -mtune=native\"" &
    release("nimRelease") & "-o:bin/parseSEG " & cliMain

task nimPortable,
  "Build portable binary for any x86-64 CPU (stripped, baseline x86-64 v1/SSE2)":
  ## Compiles stripped, portable binary for CPUs without AVX2 (slower decodes).
  selfExec "c -d:release --opt:size --passC:\"-mtune=generic\" --passL:\"-s\"" &
    baseTarget & release("nimPortable") & "-o:bin/parseSEG " & cliMain

task nimDebug, "Build debug binary with stack traces and assertions":
  ## Compiles debug binary with full assertions, line tracing, and symbols.
  selfExec "c --debuginfo:on --assertions:on --lineTrace:on --stackTrace:on" & dev() &
    "-o:bin/parseSEG " & cliMain

task zigRelease, "Build native host-optimized binary using Zig CC (O3, march=native)":
  ## Compiles native binary using Zig toolchain with -O3 optimization for host CPU.
  selfExec "c --cc:clang --clang.exe:\"" & zigccExe & "\" --clang.linkerexe:\"" &
    zigccExe & "\" -d:release -d:danger --opt:speed --passC:\"-O3 -march=native\"" &
    release("zigRelease") & "-o:bin/parseSEG " & cliMain

task zigPortable,
  "Build portable binary for any CPU of its kind using Zig CC (stripped, baseline x86-64 v1/SSE2)":
  ## Compiles stripped binary using Zig toolchain for baseline CPUs (no AVX2) and size reduction.
  selfExec "c --cc:clang --clang.exe:\"" & zigccExe & "\" --clang.linkerexe:\"" &
    zigccExe &
    "\" -d:release --opt:size --passC:\"-Oz\" --passC:\"-mcpu=baseline\" --passL:\"-s\"" &
    release("zigPortable") & "-o:bin/parseSEG " & cliMain

task zigDebug, "Build debug binary using Zig CC with debug symbols":
  ## Compiles debug binary using Zig toolchain preserving debug symbols.
  selfExec "c --cc:clang --clang.exe:\"" & zigccExe & "\" --clang.linkerexe:\"" &
    zigccExe & "\" --debuginfo:on" & dev() & "-o:bin/parseSEG " & cliMain

task test, "Run test suite":
  ## Executes unittest suite (PARSESEG_IC=1: incremental compilation).
  selfExec "c -r --hints:off" & dev() & "tests/tester.nim"

task testRelease, "Run the test suite in -d:release and -d:danger builds (as shipped)":
  ## The shipped CLI and the benchmarks are release builds, and the hot
  ## decoders turn their checks off: run every test in both modes too.
  selfExec "c -r --hints:off -d:release" & dev() & "tests/tester.nim"
  selfExec "c -r --hints:off -d:danger" & dev() & "tests/tester.nim"

task testV3,
  "Run the test suite in a -d:release x86-64-v3 (AVX2) build, as the CLI ships":
  ## `nim cli`, the benchmarks and processSEG compile the library for
  ## x86-64-v3: the decoders have AVX2-only paths there, and the C compiler
  ## contracts multiply-adds. `nim test` and `nim testRelease` build for the
  ## baseline CPU, so this is the run that covers the code as shipped. On
  ## other CPUs it is the plain release run.
  selfExec "c -r --hints:off -d:release -d:cpuV3" & dev() & "tests/tester.nim"

task testNoGuard,
  "Run the test suite built with -d:parseSegNoMapGuard (no SIGBUS handler)":
  ## The build for programs that own `SIGBUS` (a JVM, a Go runtime, a crash
  ## reporter): parseSEG installs no handler, and a read past a cut ends the
  ## program as in 0.11 (tcutshort asserts that in children).
  selfExec "c -r --hints:off -d:parseSegNoMapGuard" & dev() & "tests/tester.nim"

task testUnmapped,
  "Run the test suite with every file unmapped, in the read cache's stress build":
  ## `-d:parseSegUnmapped` makes `faUnmapped` the default access, and
  ## `-d:parseSegReadCacheStress` gives the read cache 4 KiB blocks, no
  ## read-ahead and no budget, and fills what it evicts with 0xA5: every value
  ## the suite checks is read through `pread` and holds, and a read outside a
  ## hold decodes garbage.
  selfExec "c -r --hints:off -d:parseSegUnmapped -d:parseSegReadCacheStress" & dev() &
    "tests/tester.nim"

task winCross,
  "Build every test for Windows with zig cc (x86_64-windows-gnu); runs none":
  ## The Windows branches of the tests, compiled against the real `windows.h`
  ## from any host with `zig`: a binding whose pointer types differ from the
  ## header's fails the build. The programs stay in the tester's cache (wine
  ## runs them).
  selfExec "c -r --hints:off" & dev() & "tests/tester.nim --cross-windows"

task asan, "Run the threaded tests under ASan/LSan (any leak or memory error fails)":
  ## Covers threaded decoding and leap-table replacement. Needs gcc or clang
  ## with libasan. Each test gets its own nimcache under nimcache/asan.
  for t in [
    "tleapseconds", "tprefetch", "tsharedreads", "tcolumns", "tviewerreads",
    "tdiagnostics", "ttracerows", "tprefetchrows", "tcutshort", "tcrossthread",
    "tunmapped", "tboundedclose", "tgcsafe", "treadwait", "tcommitfail", "tinmemory",
    "tstanzas", "tvendormatch",
  ]:
    selfExec "c -r --hints:off -d:useMalloc -d:noSignalHandler --debugger:native " &
      "--passC:-fsanitize=address " &
      "--passL:-fsanitize=address --nimcache:nimcache/asan/" & t & " -o:bin/asan/" & t &
      " tests/" & t & ".nim"

task fmt, "Format the Nim files in place with nph":
  selfExec "r --hints:off --warnings:off tests/tformat.nim --write"

task apidoc, "Write docs/api.md from the doc comments":
  selfExec "r --hints:off --warnings:off tools/apidoc.nim"

task docs, "Generate HTML documentation":
  ## Emits HTML documentation into htmldocs directory. A broken link or an
  ## RST style warning fails the build (CI runs it).
  selfExec "doc --project --warningAsError:BrokenLink:on --warningAsError:warnRstStyle:on " &
    "--outdir:htmldocs src/parseSEG.nim"

# ------------------------------------------------------- benchmarks (13.2) --

task bench, "Benchmark suite (bench/, docs/benchmarks.md)":
  ## Builds bench/gen and bench/suite with the nimRelease flags (-d:danger,
  ## -march=native; or the `nim cli` flags, -d:release for x86-64-v3, with
  ## PARSESEG_BENCH_BUILD=release; baseline x86-64 with
  ## PARSESEG_BENCH_BUILD=portable), writes the synthetic files that are
  ## missing (PARSESEG_BENCH_SCALE=small, the default, about 2.6 GB, or full,
  ## about 53 GB; into PARSESEG_BENCH_DIR, default bench/data) and runs the
  ## suite (PARSESEG_BENCH_SECTIONS: a space-separated subset of baseline index
  ## decode latency threads prefetch write; PARSESEG_BENCH_WARM_ONLY=1 skips
  ## the cold runs). The report goes to `<dir>/results-<scale>-<build>.md`.
  let flags =
    case getEnv("PARSESEG_BENCH_BUILD")
    of "release":
      "c -d:release" & cpuTarget
    of "portable":
      "c -d:release" & baseTarget
    else:
      "c -d:release -d:danger --opt:speed --passC:\"-march=native -mtune=native\""
  mkDir "bin/bench"
  selfExec flags & release("benchGen") & "-o:bin/bench/gen bench/gen.nim"
  selfExec flags & release("benchSuite") & "-o:bin/bench/suite bench/suite.nim"
  let sections = getEnv("PARSESEG_BENCH_SECTIONS")
  exec "bin/bench/gen"
  exec "bin/bench/suite " & sections
