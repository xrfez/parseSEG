# Development

CI builds the command line tool and runs the test suite on Linux and Windows. A container
with everything the suite needs is in
[contrib/devcontainer](../../contrib/devcontainer/README.md).

```sh
atlas rep atlas.lock   # fetch the pinned dependencies into deps/
nim test               # the test suite, compiled once (nim testRelease: release and danger; nim asan: ASan/LSan)
nim c -r tests/tfoo.nim   # one test
nim winCross           # every test built for Windows with zig cc, from any host (none is run)
nim fmt                # format the Nim files in place with nph 0.7.0
nim bench              # benchmarks (../benchmarks.md)
nim apidoc             # write docs/api.md from the doc comments
nim docs               # HTML API docs into htmldocs/
```

Use nph 0.7.0 for formatting and the format check. CI and the x86-64 development container install
that version. The test suite requires it on x86-64 Linux and checks it when installed elsewhere.

Run `git config blame.ignoreRevsFile .git-blame-ignore-revs` to skip the formatting commit.

## Tests

A file `tests/t*.nim` keeps its checks in `proc main*()` and ends with
`when isMainModule: main()`, so `nim c -r tests/tfoo.nim` runs it and the suite can import
it without running it. The runner compiles the suite once and runs each test in its own
process. A test that must be its own program (its own compiler defines, a libc
interposition, or it runs itself again) has one `# test-separate: <reason>` line; that file
is compiled alone. `PARSESEG_TEST_SEPARATE=1 nim test` compiles every file alone.

The real-world sample files are not distributed. Tests that need them are skipped when
`exampleFiles/` is absent; everything else, the examples in the documentation and
CI included, runs on files that `tools/demofiles.nim` generates.

## Documentation

`docs/api.md` is generated: change the doc comments in `src/`, then run `nim apidoc`.
`tests/tpages.nim` fails when it is out of date, when a link leads nowhere, or when a page
cannot be reached from [index.md](../index.md). `tests/tdocs.nim` runs the examples.

## Layout

- `src/parseSEG.nim` is the umbrella module.
- `src/parseSEG/` holds the modules by area: `common`, `io`, `segy`, `segd`, `seg2`,
  `model`, `convert`, `survey` and `vendor`, plus `private` for internals.
- `vendormaps/` holds the built-in vendor header maps.
- `src/parseSEG/common/leapseconds.nif` is the built-in GPS−UTC table. `useLeapTable` installs a
  replacement and keeps the previous one for the life of the process. Readers take no locks.
