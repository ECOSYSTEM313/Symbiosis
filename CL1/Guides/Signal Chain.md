# Play S5 through Forge and Pressure

![S5, C4 Forge and D1 Pressure in the main rack](../Preview/Signal-Chain.png)

Double-click [Open CL1 Signal Chain.command](../Open%20CL1%20Signal%20Chain.command) on macOS. Select CL1 Morph on the first track and play a note with a MIDI keyboard or press **M** for keyboard input. The starter has no recorded clips. It opens a new instance of the main Symbiosis build with Amber Current → C4 Soft Iron → D1 Soft Clamp.

Set both **Mix** controls to zero. Hold a low note and raise Forge to 74%, then Pressure to 82%. Compare at similar playback levels. For an existing project, add **C4 Forge** from Drive and **D1 Pressure** from Dynamics. Both run locally and collect no training data.

## Forge

- For a warm pad, start with Soft Iron. Raise Mid dB and leave Clean Bass high. Low Hz and High Hz set the band edges.
- For width, load Side Light. Side dB drives the difference signal in M/S mode. Check the result in mono.
- For sharper edges, try Diode Punch or Broken Glass. Protect brings some of the original attack back. Bias changes asymmetry and Memory makes the transfer curve respond to the preceding waveform.
- Match estimates a shared stereo gain before Out dB. The rack compensates 15 samples of latency from 2× oversampling, including the parallel dry path.

## Pressure

- Input dB drives a fixed −18 dB threshold. Start at 4:1. Lengthen Attack to pass more of the initial hit. Shorten Release for a quicker return. Link keeps the stereo gain changes together.
- Use Color Only at 1:1 to hear Dist 2 or Dist 3 alone. Try Opto Hold for sustained notes and blend Parallel Nuke underneath a drum bus. Disable Match for manual output trims because it measures the output after Out dB.
- To duck a pad, connect a kick send to **Key**. An external key uses forward detection even with Feedback selected. Input affects key sensitivity. Key HP reduces bass triggering and Key Band emphasizes presence. Audio HP filters the audible signal.
- The **GR** jack outputs a control signal from 0 to 1, reaching 1 at 24 dB of gain reduction. The curves are a Distressor-inspired design awaiting hardware measurements.

## Rebuild from the Symbiosis repository

```sh
CL1/Tools/zig build install
CL1/Tools/install_presets.sh
```

The installer preserves edited files under `~/Music/Symbiosis/Presets`. Choose each device’s CL1 folder for its factory sounds. Older preview builds may lack these devices.

## Check the plug-ins

The following commands stage the Symbiosis bundles locally and test the CLAP versions using a diagnostic tone. The plug-in wrapper uses its internal detector until it sees a signal on the side input. The probe activates the key with a quiet pulse, then sends silence followed by a loud signal. The test checks for gain reduction only when the key is loud. No system plug-in directories are changed.

```sh
CL1/Tools/zig build plugins -p zig-out/cl1-fx
for format in clap vst3 component; do
    codesign --verify --strict "zig-out/cl1-fx/Symbiosis.$format" || exit 1
done
CL1/Tools/zig build-exe -lc --dep abi -Mroot=CL1/Tools/probe_chain.zig -Mabi=src/chrono/clap.zig -femit-bin=zig-out/probe-chain
zig-out/probe-chain
```
