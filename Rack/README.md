# Symbiosis modular rack

[Browse full panels](../Docs/RackPanels.md)

Follow the [macOS setup](../README.md) for Zig 0.17.1. Build from the Symbiosis repository root with `zig build install`. Open a family below and double-click its **Open** launcher, or open a `.symbiosis` file directly. Select **Rack → 3U** to use the panels.

[Witch King (Bass Synth)](Witch%20King/README.md) · [Open mono bass](Witch%20King/Open%20Witch%20King.command) · [Circuit Bench](../Docs/CircuitBench.md)

[BODE 21](BODE%2021/README.md) · [Choir vocoder](BODE%2021/Preview/BODE%2021%20Choir.png) · [Open BODE 21](BODE%2021/Open%20BODE%2021.command)

[Daphne EX](Daphne%20EX/README.md) · [Optical score and tape cabinet](Daphne%20EX/Preview/Daphne%20EX.png) · [Open Daphne EX](Daphne%20EX/Open%20Daphne%20EX.command)

[Digitalis X](Digitalis%20X/README.md) · [Substation 01](Substation%2001/README.md) · [Scorpio 900](Scorpio%20900/README.md)

[Faraday 1X](Faraday%201X/README.md) · [VIDAR E1](VIDAR%20E1/README.md) · [Build your own module](Workshop.md) · [Install editable examples](Install%20Workshop.command)

[Open King Fly](King%20Fly/Open%20King%20Fly.command) · [Four patchable monosynths](King%20Fly/README.md) · [Panel](King%20Fly/Preview/King%20Fly.png)

[Open Apollo1](Apollo1/Open%20Apollo1.command) · [Two-layer pressure synth](Apollo1/README.md) · [Panel](Apollo1/Preview/Apollo1.png)

[Open Primo1](Primo1/Open%20Primo1.command) · [Capacitor oscillators and stereo filter](Primo1/README.md) · [Panel](Primo1/Preview/Primo1.png)

[Open Minerva1](Minerva1/Open%20Minerva1.command) · [Triangle cores, relay, stepped voltage and multimode filter](Minerva1/README.md)

[Open Romulus1](Romulus1/Open%20Romulus1.command) · [Analog voice and modulation matrix](Romulus1/README.md) · [Paired strings and soundboard](Romulus1/Strings.md)

[Open Vulcan1](Vulcan1/Open%20Vulcan1.command) · [Nine-module guide](Vulcan1/README.md) · [Rack](Vulcan1/Preview/Vulcan1.png) · [Listen to all five patches](Vulcan1/Preview/Vulcan1-A3.wav)

[Open Consus7](Consus7/Open%20Consus7.command) · [Module guide](Consus7/README.md) · [Panels](Consus7/Preview/Consus7-Panels.png) · [Listen](Consus7/Preview/Consus7-A3.wav)

[Open Fons4](Fons4/Open%20Fons4.command) · [Fons4 pinboard guide](Fons4/README.md) · [See the panel](Fons4/Preview/Fons4.png) · [Hear four patches](Fons4/Preview/Fons4-A3.wav)

[Cardea6 Matrix](Cardea6/Open%20Cardea6%20Matrix.command) · [Cardea6 Wire](Cardea6/Open%20Cardea6%20Wire.command) · [Two front panels and eight presets](Cardea6/README.md) · [Compare the filters](Cardea6/Preview/Cardea6-A3.wav)

[Open Pales3](Pales3/Open%20Pales3.command) · [West Coast modular guide](Pales3/README.md) · [Listen to A3](Pales3/Preview/Pales3-A3.wav)

[Pluto1 and Vesta1 panels](Panels.md) · [Pluto1 close-up](Pluto1/Preview/Pluto1-Panels.png) · [Vesta1 close-up](Vesta1/Preview/Vesta1-Panels.png)

[Open Pluto1](Pluto1/Open%20Pluto1.command) · [Six mono patches and two switchable circuit modules](Pluto1/README.md)

[Open Vesta1 Orbit](Vesta1/Open%20Vesta1%20Orbit.command) · [Six oscillators, sequencing and spring routing](Vesta1/Vesta1%20Orbit.md)

[Open Vesta1 Brass](Vesta1/Open%20Vesta1%20Brass.command) · [Modular cabinet patch and controls](Vesta1/Vesta1%20Brass.md)

## Presets

Run `Rack/install_presets.sh` from the repository root on macOS. The installer places each preset under `~/Music/Symbiosis/Presets/<device>/Rack/` and keeps local edits. The starter projects already contain their wiring and settings.

## Source

Each [device folder](../src/rack/devices/) contains the family’s synthesis code and patches. Vesta1 and Pluto1 share [panel controls](../src/rack/devices/classic_panel.zig). Vesta1 also uses the [analog circuit library](../src/analog/vesta1/). The [rack module registry](../src/rack/module.zig) connects the devices to the app.

Run `zig build test-app -- rack.devices` and `zig build test-analog` from the repository root. Verify the bundled content with `(cd Rack && shasum -a 256 -c SHA256SUMS)`.
