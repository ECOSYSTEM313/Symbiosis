# Rev and Great Basin

Double-click **Open Rev and Great Basin.command** in the CL1 folder. The local preview is a debug build. Use the three rows to hear the same short A3 through the dry track, Rev and Great Basin. Each row lasts eight seconds. Allow the previous tail to fade between rows. The two effects sit in series and clip automation turns up just one Mix knob to 35% at a time. The dry row includes the instrument’s own release.

To use **Rev** in your own project, search for Rev under Space. The existing Great Basin appears as **Basin R03**. Use the Rev preset in CL1/Presets for the demo settings. Start around 25–35% Mix on an insert or 100% on a dedicated return.

- **Room W, D and H** set the width, depth and height in metres. The room determines echo timings and predicted decay. Change these slowly to hear the reflections move.
- **Walls, Floor and Ceiling** each select Concrete, Brick, Glass, Wood, Carpet, Curtain, Foam, Steel or Ceramic. Try wood walls and a glass ceiling, then switch the floor from concrete to carpet. On a short drum hit, listen for the change in brightness after the attack.
- **Resonance** brings out each surface’s ringing tone in the early echoes. Try Steel at 80 and compare it with Foam. Turn Early up to hear more. At zero Resonance the materials still shape the tail.
- **Decay** scales the three predicted times together. 100 is the model estimate. **Pre MS** separates the dry hit and the room. **Diffuse** smears the input to the late field. **Width** adjusts stereo spread.

Rev uses a small, frozen neural model trained on simulated rooms. The materials are sound design choices. They are not laboratory measurements. Great Basin keeps its existing manual band times and controls. Neither device trains on your session.

## Build and listen

From the Symbiosis repository run the following for an optimized build in the same preview location.

```sh
CL1/Tools/zig build install -p zig-out/cl1-rev
CL1/Tools/zig build test-fx -Doptimize=Debug -- 'Rev '
CL1/Tools/zig build test-fx -Doptimize=Debug -- 'Great Basin'
```

The launcher opens a new application instance. Save a copy of the starter project before experimenting. The three-row render can be regenerated locally with the command below.

```sh
zig-out/cl1-rev/Symbiosis.app/Contents/MacOS/Symbiosis render \
  "zig-out/cl1-rev/Rev and Great Basin.wav" 4 "$PWD/CL1/Rev and Great Basin.symbiosis" saved
```

[Calibrate Rev](Rev%202.md) from a selected room impulse response and save an editable preset.
