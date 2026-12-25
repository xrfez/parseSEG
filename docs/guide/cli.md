# The command line tool

Build it with `nim cli` (output `bin/parseSEG`, for x86-64-v3); `nim nimPortable` builds for
any x86-64.

```sh
parseSEG info line.sgy --keys                    # standard, revision, format, traces, gathers
parseSEG dump line.sgy --traces=0..9 --fields=trace.sourceX,trace.groupX
parseSEG dump shot.sgd --traces=3 --all          # every header field, with byte offsets
parseSEG diag shot.sgd --min=warning             # diagnostics (--nif for machine-readable)
parseSEG convert shot.sgd shot.sgy --rev=2.1     # also --to=segd / --to=seg2, SEG-D revisions
parseSEG edit line.sgy t5:trace.sourceX=1200 file:binary.jobId=7      # in place, journaled
parseSEG headers export line.sgy -o h.nif        # edit h.nif, then:
parseSEG headers import line.sgy h.nif -o fixed.sgy
parseSEG journal rollback line.sgy line.sgy.edits.nif
parseSEG keys shot.sgd --sps=line.r01,line.s01,line.x01   # geometry joined from SPS
parseSEG survey-apply shot.sgd --sps=... -o shot_geo.sgd
parseSEG vendormap scaffold shot.sgd -o vendor.nif        # map vendor header blocks
```

`parseSEG help` lists every command and option. The exit status is 0 on success, 1 when the
command reported errors, and 2 for a usage error.

`convert`, `info` and `dump` read no vendor maps for dead traces: a trace that only a map's
`(deadTraceEdit)` calls dead is live in their results. To convert with maps, call the library
(`ConvertOptions.vendors`, see [conversion](conversion.md)).
