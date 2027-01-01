# OWL patch

Use the four panel controls A–D in the order listed in `sym_control_names` in
`sym_device.h`. The patch uses the board's sample rate. A voice plays the
most recent MIDI note on any channel. Releasing that note closes its gate.
Hold the pushbutton to try a voice at 220 Hz without MIDI. A processor uses
both audio inputs and outputs. A mono host receives the stereo average.

## Build

Use [OwlProgram](https://github.com/RebelTechnology/OwlProgram/tree/cd989363d489550d8b1a4dd7a9e678bb5b6779b5)
with the pinned owl-dsp submodule, GNU Make and Arm GNU Toolchain. Use paths
without spaces for this SDK. Run these commands in the exported patch folder.

```sh
git clone https://github.com/RebelTechnology/OwlProgram.git ../OwlProgram
git -C ../OwlProgram checkout cd989363d489550d8b1a4dd7a9e678bb5b6779b5
git -C ../OwlProgram submodule update --init Libraries/owl-dsp
make PLATFORM=owl2
```

Use `OWL_SDK=/path/to/OwlProgram` with make for another checkout. Select
`owl1`, `owl2` or `owl3` for your hardware. The output is
`Build/<platform>/patch.bin`. Set `PATCHNAME=Reed` to override the default
device ID on the panel. The build leaves the hardware untouched.

To check registration using a desktop C++ compiler, run
`make PLATFORM=cli && ./Build/cli/patch`. The CLI runs a block with no MIDI
input. A voice should stay silent. The ARM build was checked with GNU Arm
13.3.Rel1. Confirm timing and memory use on your device before performing.

## Compatibility and source

Glass Reed, Tide Pool and Barnacle were cross-compiled for all three OWL
generations. In a desktop OWL harness, 4,608 stereo frames per patch matched
the generated DSP within 0.0001 per sample. The voice check exercised MIDI
note priority, zero-velocity releases, channel-specific All Notes Off and the
pushbutton. Performance on physical hardware remains unmeasured.

The [OwlProgram license](https://github.com/RebelTechnology/OwlProgram/blob/cd989363d489550d8b1a4dd7a9e678bb5b6779b5/LICENSE)
and [owl-dsp license](https://github.com/RebelTechnology/owl-dsp/blob/01a904f48648fa7a5508684eb56d8ae8c4ad9a01/LICENSE)
list GPLv3. The build uses
[owl-dsp revision 01a904f](https://github.com/RebelTechnology/owl-dsp/tree/01a904f48648fa7a5508684eb56d8ae8c4ad9a01)
and the SDK's CMSIS headers. See the
[third-party notices](https://github.com/RebelTechnology/owl-dsp/blob/01a904f48648fa7a5508684eb56d8ae8c4ad9a01/THIRD-PARTY-LICENSES).
