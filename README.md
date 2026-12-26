# parseSEG

A fast Nim library and command line tool for seismic data: SEG-Y (Rev 0 to 2.1), SEG-D
(Rev 0 to 3.1, multiplexed or not) and SEG-2, from disk and from tape, with geometry from SPS
and SEG P1 survey files. One `openSeismic` call handles all three standards, so your program
needs no parser of its own per format.

- **Any file size.** One pass over the headers builds an index of about 24 bytes per trace,
  without loading the file. Network files are read unmapped
  ([how](docs/guide/viewer.md#files-on-a-network-drive)).
- **Samples go straight into tensors:** Arraymancer `Tensor[float32]` or `float64` shaped
  `[traces, samples]`, for a range, a list of traces or a sample window, from several threads.
- **Headers by name,** per-trace geometry, gathers, and the SEG-Y textual header.
- **Safe writes.** Header edits are journaled and can be undone; writers produce files like
  the input; conversions report what they lose.
- **Diagnostics for file problems.** Check `f.log` after opening. Strict `readTraces`
  raises on undecodable samples. Pass a log to get zero rows and diagnostics.
  Check `g.log` when combining SPS and SEG P1 receiver positions
  ([survey guide](docs/guide/conversion.md#survey-files-give-the-traces-their-geometry)).
- **Files in memory** can be written and read with no temporary file.
- **Tape images** can be opened read-only with `openImageTape` to navigate and copy sections.

**Measured:** a fixed-length SEG-Y file of 10 M traces (12.4 GB) opens in about 20 ms when
it is already in the page cache ([method and machine](docs/benchmarks.md)).

## Install

parseSEG needs **Nim 2.4 or later** and depends on
[Arraymancer](https://github.com/mratsim/Arraymancer). With
[Atlas](https://github.com/nim-lang/atlas):

```sh
atlas use https://github.com/xrfez/parseSEG
```

With Nimble, in your `.nimble` file:

```nims
requires "https://github.com/xrfez/parseSEG >= 0.31.0"
```

Use [contrib/devcontainer](contrib/devcontainer/README.md) with a dev container editor or with
Docker alone. Releases are git tags. For speed, see the [build flags](docs/guide/building.md).

## Example

`nim c -r --path:src tools/demofiles.nim demo` writes `survey.sgy` into `demo/`; run this
there.

```nim
import parseSEG

var f = openSeismic("survey.sgy")          # SEG-Y, SEG-D or SEG-2: detected
echo f.kind, ": ", f.len, " traces of ", f.maxSamples, " samples"  # SEG-Y: 200 traces of 2001 samples
let a = f.readTraces(0 ..< 100)            # Tensor[float32], shape [100, maxSamples]
echo a.shape                               # [100, 2001]
for d in f.log: echo d                     # notes and problems from reading the file
```

## Command line tool

`nim cli` builds `bin/parseSEG`, which inspects, converts and edits files; `parseSEG help`
lists the commands, and [the guide page](docs/guide/cli.md) shows them.

## Documentation

[docs/index.md](docs/index.md) says which page to read for each task, for people and for
coding agents.

## License

[MIT](LICENSE) © Joshua Fenner
