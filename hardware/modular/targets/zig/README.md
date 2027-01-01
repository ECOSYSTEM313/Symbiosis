# A Zig device

Run these commands from the exported project with Zig 0.17.1.

```sh
zig build test
zig build native
```

For the desktop target, `zig build` also builds the native object. Link `zig-out/lib/sym-device.o` into an existing C or C++ project and include `zig-out/include/sym_zig.h`. Call `sym_zig_init` once. The audio thread owns the single instance. Feed queued DIN bytes or USB packets before calling `sym_zig_sample` per frame. After input loss, call `sym_zig_panic` to reset held notes and parser state.

In Zig, import `device.zig`, make one `Voice.init(sample_rate)` per voice, then call `process(knobs, hz, gate, stereo_input)` once per frame. The four knobs are normalized. Start with `defaults`. The returned pair is bounded to ±1. Voice exports add a 4 ms attack and 30 ms gate release. The host can instead call `sample(knobs, hz, gate)` for a generator.

For Scalar-style last-note priority, feed `voice.router.setCv(hz, gate)` and `voice.router.usb(packet)` four-byte USB MIDI packets on the same audio owner, then use `voice.tick(knobs, stereo_input)`. Set the zero-based MIDI channel before playing. Call `voice.router.disconnect()` when unplugging. The held CV resumes when all MIDI keys lift. No driver or event queue is included.

Edit the wrapper in `device.zig` or change the Lab text in `source.protein` and export to a new directory. `dsp.zig` is the generated Zig translation of the bounded C header. Its math comes from the Lab program. `panel.json` records how physical controls map to the original knob slots.

## Optional C++ filter example

In a desktop export, run `zig build -Ddaisysp=/absolute/path/to/DaisySP` with Python 3 and a C++17 compiler. The example sends the Zig device through two instances of the [DaisySP state variable filter](https://github.com/daisyaudio/DaisySP/tree/2c72eaf9eac5fc0dca1919d65d606da907832618/Source/Filters), one per side. It compiles the filter from your checkout, runs a short signal test and puts the executable and the upstream license in `zig-out/daisysp/`. Edit `daisysp.cpp` to try a different insert. The board projects have separate hardware build steps.
