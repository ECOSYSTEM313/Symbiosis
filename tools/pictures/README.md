# Pictures of the README

The pictures in [src/app/assets](../../src/app/assets) are drawn by the window code, not photographed from a screen. So they can be drawn again when a name or a panel changes.

## Whole pages

The app draws them itself:

```
zig-out/Symbiosis.app/Contents/MacOS/Symbiosis picture FILE.bmp [BEAT] [VIEW] [TAB] [WIDTHxHEIGHT] [PROJECT]
```

| Picture | Arguments after the file |
| --- | --- |
| session-view, timeline | `8 session` and `8 timeline` |
| mix | `8 grid mix 1500x940` |
| chrono, chrono-tracks, canyon | `8 grid chrono`, `8 grid chrono-tracks`, `8 grid canyon` |
| rack | `8 rack devices 1200x760` |
| controls, controls-mixer, controls-steps | the view of that name with `Docs/Controls.symbiosis` |
| canyon48-controls | `8 controls` with `Docs/Canyon48.symbiosis` |
| celestial, cabinets | `8 grid devices 1720x800` and `8 grid devices 1500x800` with the song of that name in `Docs` |

A picture has two pixels for each point. Scale those that are wider than 2000 pixels down to that and save them as PNG.

## Devices

[devices.zig](devices.zig) puts devices into the rack, with the settings that the captions name, and [crop.py](crop.py) cuts them out. It is a test only because tests may build a window without a screen. Work in a copy of the repository:

1. Copy `devices.zig` to `src/app/ui/zz_pictures.zig`, and add `test { _ = @import("zz_pictures.zig"); }` to `src/app/ui/tests.zig`.
2. `mkdir -p /tmp/symbiosis-pictures`
3. `zig build test-app -Doptimize=ReleaseSafe -- "zz_pictures"`
4. `python3 tools/pictures/crop.py /tmp/symbiosis-pictures OUT`

Look at each picture before it replaces an old one. Those with a state of their own, such as takes, lyrics, a DJ set or hardware, are not in here and were made by hand.
