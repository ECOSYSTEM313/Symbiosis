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
| [Circuit 16 lanes](../../Docs/Circuit16Steps.png), [Chrono drum clip](../../Docs/ChronoDrums.png) | `0 grid canyon 1520x900` and `0 grid chrono 1520x900` with `Instruments/Drums/Circuit 16.symbiosis` |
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

## Drum Station

Capture the modular panels and detached sequencer with the built app. These commands light the keys in a temporary copy of a project. Factory projects retain their empty clips.

```sh
python3 tools/pictures/drum_rack.py
python3 tools/pictures/drum_rack.py --view drum-chrono --image Docs/Foundry16.png
python3 tools/pictures/drum_rack.py --view rack-steps --image Docs/KitSteps.png
```

To capture [the grid](../../Docs/DrumStation.png), [rack strip](../../Docs/DrumStationStrip.png), [two-row strip](../../Docs/DrumStationPair.png) and [touch sequencer](../../Docs/DrumStationTouch.png), follow steps 1–2 above with [drum_station.zig](drum_station.zig), then run

```sh
CL1/Tools/zig build test-app -Doptimize=Debug -- "Drum Station picture"
for view in grid strip pair chrono touch; do
  case "$view" in
    grid) suffix= tag= ;;
    strip) suffix=-strip tag=Strip ;;
    pair) suffix=-pair tag=Pair ;;
    chrono) suffix=-chrono tag=Chrono ;;
    touch) suffix=-touch tag=Touch ;;
  esac
  ffmpeg -y -i "/tmp/symbiosis-pictures/drum-station$suffix.ppm" -vf scale=2000:-1:flags=lanczos -frames:v 1 "Docs/DrumStation$tag.png"
done
ffmpeg -y -i /tmp/symbiosis-pictures/keys-chrono.ppm -frames:v 1 Docs/DrumKeysChrono.png
ffmpeg -y -i /tmp/symbiosis-pictures/keys-classic.ppm -i /tmp/symbiosis-pictures/keys-neon.ppm -i /tmp/symbiosis-pictures/keys-rainbow.ppm -filter_complex 'vstack=inputs=3' -frames:v 1 Docs/DrumKeys.png
```

## Native effects

[eighties.zig](eighties.zig) draws both panel sizes for all thirteen 80s effects, eight 70s pedals, three modern pedals, Pedalboard and Board Return, three selected preamps, the chamber and D1 Pressure. It also renders the wide live tools and Transient D15. In a disposable source copy use the same import described above with this file in place of `devices.zig`. The test writes cropped PPM images directly. On macOS, run the following from that copy.

```sh
mkdir -p /tmp/symbiosis-pictures /tmp/symbiosis-png
CL1/Tools/zig build test-app -- "80s FX panel pictures"
sips -s format png /tmp/symbiosis-pictures/*.ppm --out /tmp/symbiosis-png
```

Compare the full and 3U titles, parameter labels, socket rows and values at native size before copying the PNGs into [EffectPanels](../../Docs/EffectPanels/). For the starter pictures use the executable built by `CL1/Tools/zig build install`.

```sh
zig-out/Symbiosis.app/Contents/MacOS/Symbiosis picture /tmp/neon-current.bmp 0 rack-zoom=90 devices 2220x986 "src/fx/Pedals/Modern/Neon Current.symbiosis"
zig-out/Symbiosis.app/Contents/MacOS/Symbiosis picture /tmp/signal-garden.bmp 0 rack-zoom=75 devices 2610x978 "src/fx/Pedals/Signal Garden.symbiosis"
zig-out/Symbiosis.app/Contents/MacOS/Symbiosis picture /tmp/witch-king-tide.bmp 0 rack-zoom=105 devices 2496x967 "src/fx/Pedals/70s/Witch King Tide.symbiosis"
zig-out/Symbiosis.app/Contents/MacOS/Symbiosis picture /tmp/chain.bmp 0 rack-zoom=55 devices 1960x712 "CL1/CL1 Signal Chain.symbiosis"
sips -s format png /tmp/chain.bmp --out /tmp/Signal-Chain.png
```

When replacing the CL1 starter preview, update the corresponding entry in [the checksum list](../../CL1/SHA256SUMS). Check the README galleries with `python3 tools/check_panels.py`.
