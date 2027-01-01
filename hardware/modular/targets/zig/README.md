# A Zig device

Run `zig test device.zig` with Zig 0.17.1. Import `device.zig`, make one `Voice.init(sample_rate)` per voice, then call `process(knobs, hz, gate, stereo_input)` once per frame. The four knobs are normalized. Start with `defaults`. The returned pair is bounded to ±1. Voice exports add a 4 ms attack and 30 ms gate release. The host can instead call `sample(knobs, hz, gate)` for a generator.

For Scalar-style last-note priority, feed `voice.router.setCv(hz, gate)` and `voice.router.usb(packet)` four-byte USB MIDI packets on the same audio owner, then use `voice.tick(knobs, stereo_input)`. Set the zero-based MIDI channel before playing. Call `voice.router.disconnect()` when unplugging. The held CV resumes when all MIDI keys lift. No driver or event queue is included.

Edit the wrapper in `device.zig` or change the Lab text in `source.protein` and export to a new directory. `dsp.zig` is the generated Zig translation of the bounded C header. Its math comes from the Lab program. `panel.json` records how physical controls map to the original knob slots.
