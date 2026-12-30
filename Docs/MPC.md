# Akai MPC

Symbiosis builds its own devices as plug-ins for standalone Akai MPCs: 73 effects and 24 instruments. They run on the MPC itself, without a computer. The MPC Sample gets the effects.

**None of this was on a real MPC yet.** [What was tried](#what-was-tried-and-what-was-not) says how far it got. An MPC does not survive a plug-in that crashes, so save your project before you try one.

| MPC | Processor | What it loads |
| --- | --- | --- |
| X, X SE, Live, Live II, One, One+, Key 37, Key 61, Force | 32-bit | Effects and instruments |
| Live III, XL | 64-bit | Effects and instruments |
| Sample | 64-bit | Effects, with six settings each |

## Build

```sh
zig build mpc                       # all of them, which takes a while
zig build mpc -Ddevice=two_whales   # one of them
```

Nothing else is needed, no kit of Akai and no Docker. The result is in `zig-out/mpc/VST2 Plugins`, with one folder for each device that holds both processors. The words for `-Ddevice` are in [src/mpc/list.zig](../src/mpc/list.zig).

## Install

On an MPC with a screen, this needs MPC OS 3.10.1 or newer:

1. Copy the folders you want into a folder named `VST2 Plugins` at the top of a USB drive or SD card, and connect it to the MPC.
2. On the MPC, open **Preferences > Enhancements (Beta)** and switch on **Enable Enhancements** and **External Plugin Support**.
3. The devices are under **External Plugins** where you choose an instrument or an insert effect.

On an MPC Sample, this needs firmware 1.4.0 or newer:

1. Switch on **Custom Plug-In Support** under **MIDI Config > Dev Enhancements (Beta)**.
2. Connect it over USB and open **SD Card Access** from the project screen.
3. Copy the folders of effects into `VST2 Plugins` at the top of the card. Eject the card on the computer, then leave SD Card Access.
4. The effects are at the end of the list **FX Select**.

There is no need to open the MPC over the network or to change its system.

## Play

![A page of Two Whales as its file describes it: one of the two bass amplifiers, with a choice and seven knobs](../src/app/assets/mpc-page.png)

- **Pages:** the settings are on pages of 16, in the order of the 4 × 4 knobs beside the screen. The keys below the screen change the page. Each part of an instrument has a page or a row of its own.
- **LEVEL** is the first setting of every device, from silence to +12 dB. **MIX** is beside it where an effect has one.
- **On an MPC Sample**, three settings are on the knobs, and three more while you hold **SHIFT**.
- **In time:** echoes, steps and LFOs with a note value follow the tempo and the place in the song of the MPC.
- **Projects** keep all settings, and each of them can be automated, except the few that change how late the sound comes out.
- An effect sounds as it does in the rack. What needs a cable there is missing: CV jacks and side chains.

## Load

Every device was measured on a Mac with an M3 Pro, with four held notes for the instruments. A 32-bit MPC is about 15 to 25 times slower. **That factor is an estimate**, taken from other processors of its age, and no device was measured on an MPC. Akai advises to stay well below 15 percent of a core for one plug-in.

| Share of a Mac core | On a 32-bit MPC, estimated | Devices |
| --- | --- | --- |
| 3 % and more | Too much. Leave them to a Live III or XL | Twin Buttes Guitar Amps, Two Whales Bass Amps, Arc 10 Arcade FM, Sol 01 Analog Synth, Helix 71 Rotary Organ, Ion 02 FM Synth, Bit 09 Chip Synth, Fossil Convolution, Delphi 31 Two-oscillator Synth, Pedals X06 Circuit Pedals |
| 0.75 to 3 % | 10 to 75 % of a core. One of them, if at all | Chameleon 20 Sound Engines, Katydid 11 Pulsar Synth, Lyra 07 String, Hydra 41 Transistor Synth, Prism 04 Wavetable Synth, Lyra 46 Pulse Synth, Lodestone Tape Machine, Tube Amp X07 Amplifier, Vela 08 Bass Synth, Ivory Gull 53 Piano, Bluebell 52 Electric Piano, 5-Band D04 5-band Comp, Bulrush 19 Blown Pipe, Ion 47 Acid Bass, Vesper 80 Reverb, Gossamer 18 Modelled String, Hot Spring Tank, Frozen Lake Plate |
| 0.25 to 0.75 % | 4 to 20 % of a core. A few at a time | Dual Comp D03 Two Compressors, Driftwood 17 Struck and Bowed, Great Basin Hall, Wildfire 3-band Drive, Glowworm Preamp, Cabinet X08 Speaker Cabinet, Tall Grass Modular Chorus, Horizon 80 Delay, Confluence Console, Crystal Caves Reverb, Sunken Temple Reverb, Mutant K02 Snare, Sarcophagus Resonant Body, Echo Chamber Tile Room, Vintage D02 Vintage Comp, Maple Seed Turning Speaker, Rust Dragon Drive and Fuzz |
| Less | 6 % of a core at most | The other 52 |

## What is left out

- **Vocoder** needs a second sound, and an MPC gives an effect only one. **Loudness** only shows numbers.
- Instruments that play your own samples, and the drum rack. An MPC does that itself.
- Presets. Each device starts as a new one does in Symbiosis.
- Effects get no notes from an MPC, and plug-ins cannot send any.

## What was tried, and what was not

- An MPC made by software loads every effect and three of the instruments the way the documents of Akai describe it. It checks that effects sound like the ones in the rack, that nothing breaks with settings at random, that projects come back as they were, and that the screen can change settings while the sound plays. `zig build test-mpc` repeats that.
- All libraries ran on ARM Linux with the system library of the MPCs (glibc 2.31), in a virtual machine for the 64-bit ones and an emulator for the 32-bit ones. Each was loaded, played, turned to settings at random, saved, loaded again and closed. Both versions sound the same to 0.01 dB.
- The check of Akai's kit finds no error in any of the folders.
- **Not tried:** a real MPC, the look of the pages on its screen, the knobs, and how much of its processor a device takes.

## How it works

The code is in [src/mpc](../src/mpc). It needs no C or C++.

- `abi.zig` describes the part of VST 2.4 that an MPC uses. It is written from the documents of Akai's MPC Plugin Builder SDK, and its layout was compared with the header there.
- `shell.zig` translates between an MPC and a device. An MPC pushes the first setting to one of its ends and back each time it begins to play. That is why the first one is the level, which glides and is back before that can be heard.
- `effect.zig` runs an effect on its own, without the rack. `synth.zig` runs an instrument on a small rack, as the [plug-ins for other programs](../README.md#its-own-devices-in-other-programs) do.
- `list.zig` has the names. `pages.zig` writes what lies beside each library: `plugin.json`, the pages for the screen and the knobs.

Projects on an MPC know a setting by its number. So the order of the settings, the names of the devices and their codes never change. A test holds them. New settings come last.
