# parseSEG: where to read what

For people and for coding agents. Start here, and read the one page your task needs.

| You want to | Read |
|---|---|
| use it for the first time, and understand trace numbers, records, keys, lifetimes and threads | [guide/getting-started.md](guide/getting-started.md) |
| check format and operation support or choose a SEG-Y revision for sharing | [support.md](support.md) |
| look up a function, a type or what it raises | [api.md](api.md) |
| know the rules that hold everywhere (errors, lookups, ranges) | [guide/conventions.md](guide/conventions.md) |
| know what it cannot do, what an error means, or the common mistakes | [limits.md](limits.md) |
| open a large file with progress, cancel and an index cache | [guide/viewer.md](guide/viewer.md#open-a-file-progress-cancel-and-an-index-cache) |
| navigate gathers and channel sets, read what is on screen, sort, read ahead | [guide/viewer.md](guide/viewer.md#the-navigation-tree) |
| show headers, the textual header, vendor fields, geometry and time | [guide/viewer.md](guide/viewer.md#the-header-tab-and-the-textual-header) |
| process whole files: chunks, threads, buffer reuse, writing results | [guide/processing.md](guide/processing.md) |
| read or write tape | [streaming guide](guide/processing.md#streaming-seg-y-tape-or-without-an-index), [Linux adapter](api.md#parsesegiotape_linux), [Windows adapter](api.md#parsesegiotape_windows), [append after the recorded data](guide/conversion.md#append-after-the-recorded-data) |
| change headers in place, undo, apply patches | [guide/editing.md](guide/editing.md) |
| convert SEG-Y, SEG-D and SEG-2, join SPS or P1 geometry | [guide/conversion.md](guide/conversion.md) |
| understand diagnostics | [guide/diagnostics.md](guide/diagnostics.md) |
| use the command line tool | [guide/cli.md](guide/cli.md) |
| build fast binaries | [guide/building.md](guide/building.md) |
| change its code, run the tests | [guide/development.md](guide/development.md) |
| see measured speeds and the method | [benchmarks.md](benchmarks.md) |

[api.md](api.md) is long. It opens with a list of the modules, one line and a link each. Search it
instead of reading it: `grep -n "^### " docs/api.md` prints every name with its line number (add
the start of a name, as in ``grep -n '^### `open' docs/api.md``, to narrow it), and
`grep -n "^## " docs/api.md` the modules.

Every `nim` example in the guides, this page, [limits.md](limits.md) and the README is a
whole program, and the test suite runs them all. They use the small demo files that
`nim c -r --path:src tools/demofiles.nim demo` writes into `demo/`.

## Notes for the library's developers

- Vendor header maps: [design/vendor_maps.md](design/vendor_maps.md).
- Notes on the standards: [spec/README.md](spec/README.md),
  [spec/CONVENTIONS.md](spec/CONVENTIONS.md), [spec/sps.md](spec/sps.md),
  [spec/p1_p2_p3.md](spec/p1_p2_p3.md), [spec/seg2.md](spec/seg2.md).
- SEG-Y: [rev 0](spec/segy_rev0.md), [rev 1](spec/segy_rev1.md),
  [rev 2.0 changes](spec/segy_rev2_0_delta.md), [rev 2.1](spec/segy_rev2_1.md).
- SEG-D: [rev 0](spec/segd_rev0.md), [rev 2.0](spec/segd_rev2_0.md),
  [rev 2.0 changes](spec/segd_rev2_0_delta.md), [rev 2.1](spec/segd_rev2_1.md),
  [rev 3.0 part a](spec/segd_rev3_0_a.md), [part b](spec/segd_rev3_0_b.md),
  [verified](spec/segd_rev3_0_verified.md), [rev 3.1 changes](spec/segd_rev3_1_delta.md).
- Audits: [design](design/phase14_audit.md), [idiom](design/phase15_idiom_audit.md),
  [performance](design/phase15_perf_audit.md).
