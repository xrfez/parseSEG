# Vendor maps

Drop `.nif` vendor maps here (or in a directory listed in `PARSESEG_VENDOR_PATH`) to decode
manufacturer-specific header areas without recompiling. Format and examples:
`docs/design/vendor_maps.md` and the module documentation of `src/parseSEG/vendor/maps.nim`.
`tests/vendormaps/example.nif` is the reference example.

A map can find a block by its bytes (`(match (at 1) (bytes ...))` in a target, `(hasBlock ...)`
in the map's `match`), decode a field only under `(when ...)` or in a `(group ...)`, and read
4-bit and 12-bit fields (`(enc unibble)`), and say which trace edit codes mean a dead trace
(`(deadTraceEdit 3)`, "Dead traces" there); see "Blocks found by their bytes", "Conditions" and
"Narrow fields" in `docs/design/vendor_maps.md`.

## Shipped maps

| File | Reads | Revision | Manufacturer code |
|---|---|---|---|
| `mfr09-rev2.nif` | Geospace GeoRes System (GeoRes Imagine and XTC) files that carry the Acquisition Detail extended header module: the extended header modules and trace header extensions #2 and #3 | SEG-D Rev 2.0 | 9 |
| `mfr50-rev3.nif` | Trace header extension blocks 0xB0, 0xB4, 0xB7 and 0xB8: recording device and its serial number, GPS lock, start time and its origin, channel, tilt, azimuth, gain, noise, sensor interface and serial number, sensor tests, edit and error bits; trace edit code 3 counts as a dead trace (`(deadTraceEdit 3)`) | SEG-D Rev 3.0 | 50 |
| `mfr50-rev21.nif` | Trace header extensions #2, #3, #7, #10 and #11: recording device and its serial number, GPS lock, start time and its origin, receiver position (Rev 2.1 has no standard place for it), channel, tilt, azimuth, gain, noise, sensor interface and serial number, sensor tests, edit and error bits | SEG-D Rev 2.1 | 50 |
| `mfr50-segy-rev0.nif` | Gain, channel, recording unit serial, device, GPS lock, sensor interface, tilt and first sample time. The textual header must contain both `LINE AND POINT NUMBERS ARE X 100 IN TRACE HEADERS` and `Little Endian` with that capitalization. Only traces whose bytes 179-180 hold 0x93 0x13 (header revision 5011, little-endian) show these fields; a copy of a trace that holds revision 5011 in big-endian order shows nothing. Load with `segy-x100-stations.nif` for station numbers and offset. | little-endian SEG-Y Rev 0 | 50 |
| `segy-x100-stations.nif` | SEG-Y files whose textual header says the source and receiver line and point numbers are times 100 in the trace headers: bytes 181-196 read as `rec_line`, `rec_point`, `sht_line`, `sht_point`, divided by 100, and the offset (bytes 37-40) read through the coordinate scalar (`coor4`), as the coordinates are (a `(layout)`, no target) | SEG-Y Rev 0 | none |

The mfr50 SEG-D maps were checked only on files of device code 0x32, where noise, sensor tests, edit
and error bits, azimuth, the sensor's serial and the built-in test were all zero, and no file had a
serial high byte of 16 (0x10): those, and every other device, follow the description alone and were
tested on synthetic bytes.

The mfr50 SEG-Y map was checked on one file with device code 0x32 and analog sensors. Its
recording unit serials agreed with the SEG-D serials at every shared station, and the first
sample time agreed with the header's UTC time plus the leap seconds. A serial high byte of 16
was checked with synthetic traces.

## Well-known field names

An application reads two field names from a map's trace-level blocks (a trace header block or
a trace header extension); the library only decodes them.

### The sensor serial

A field named `sensorSerial` holds the serial number of the unit that recorded the trace: a
node, a field unit or a digitizer module. Keep it in a trace-level block. A controller or
recorder serial must not use this name. A value that is blank or a declared sentinel is no
serial. The fields of a map may not overlap, so a unit serial has this one name. The mfr50 maps
show the serial's high byte apart, as `sensorSerialHighByte`, only when it is 16 (0x10) and so
part of the number: two units may then differ only there. Its other values are the maker's own
mark and are not shown.

### The first sample time

A field named `firstSampleTime` holds a trace's own start time as a 64-bit count of
microseconds, with the unit text "us GPS" or "us UTC".

The header comment of each map gives its source, what it applies to and what it leaves out.
