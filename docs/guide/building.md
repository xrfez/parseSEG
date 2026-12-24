# Building

parseSEG needs Nim 2.4 or later. No special flags are required: it builds with Nim's
defaults and runs on any CPU. Threads and ORC, which it needs, are on by default in Nim 2.

## Flags for production builds

The library is compiled into your program, so **your** flags decide how fast it runs. For
production builds on x86-64, add these to your project's `config.nims`:

```nims
switch("define", "release")
switch("passC", "-march=x86-64-v3")   # AVX2: Intel 2013+ / AMD Zen 2017+
# or: switch("passC", "-march=native")  -- only if it runs on the build machine
```

With x86-64-v3 the sample decoders run up to about 2x faster than a baseline build:
big-endian IEEE SEG-Y goes from 11 to 22 GB/s, and SEG-D 8058 from 11 to 23 GB/s. Leave the
flag out for CPUs or VMs without AVX2: a v3 build crashes there with an illegal
instruction.

On Windows, use these flags with zig cc or clang, not with MinGW's gcc: a gcc with
[bug 54412](https://gcc.gnu.org/bugzilla/show_bug.cgi?id=54412) does not keep the stack aligned
for AVX code, and the program can crash in unrelated places. With such a gcc, leave the flag out.

The library does not set `-march` itself, because a library's `passC` applies to your whole
program and cannot be undone.
