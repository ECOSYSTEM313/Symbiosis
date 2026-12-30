# Pure Data in Symbiosis

Symbiosis plays patches for [Pure Data](https://puredata.info) (Pd) as instruments, effects and note makers. This page is for people who build patches, and for those who work on Symbiosis.

## What a patch can use

| In the patch | What it is in Symbiosis |
|---|---|
| `adc~ 1 2`, `dac~ 1 2` | The sound that goes into the device, and the one that comes out |
| `adc~ 3 4` | **Side**, the side chain |
| `adc~ 5` and up, `dac~ 3` and up | More sounds, in pairs. Give them a jack under **JACKS** |
| `notein`, `ctlin`, `bendin`, `touchin`, `polytouchin` | What the track plays. `bendin` has 8192 in the middle |
| `noteout`, `makenote` | Notes for the next device. A patch without `dac~` goes in front of the instrument |
| `midirealtimein` | The clock of MIDI: 248 comes 24 times in a quarter, 250 or 251 when the song starts, 252 when it stops |
| `receive playhead` | `bpm 120`, `playing 1` or `playing 0`, and `position BEATS SECONDS` with every block |
| `hsl`, `vsl`, `nbx`, `tgl`, `bng`, `hradio`, `vradio`, `floatatom` | A setting of the device |

A setting takes its name from the label of the object, or else from its receive or send name. An underscore becomes a space. Two with the same name get numbers. Songs, clips and macros find a setting by its name, so a new name is a new setting. Number boxes without limits are left out, because a knob would not know where to end. Objects in subpatches count too. Of an abstraction, only what it shows on its parent counts. The first 256 settings are used, those with names first, then from top to bottom.

A patch with `inlet` or `outlet` at the top is a part of another patch, and the browser does not list it.

Pd works in blocks of 64 frames, and so does the rack. A patch adds no delay in normal playback. Notes begin with a block, so up to 1.3 ms early or late at 48 kHz.

## The patch editor

**EDIT** opens the patch on the page **LAB**. The editor is our own and part of the window of Symbiosis. It does not start Pd or Tcl/Tk. What it writes is a normal `.pd` text, and lines that it does not change stay as they were, letter for letter.

### Patching

| To do this | Do this |
|---|---|
| A new box | Double-click a bare place and write, or drag one from the list on the left |
| Find an object | Write what it shall do, such as `reverb` or `filter`. Tab takes the first suggestion |
| A name that the patch has | After `r`, `s`, `throw~`, `catch~`, `delread~`, `tabread` and their like, Tab fills it in |
| A cord | Drag from dot to dot. The dots that can take it light up |
| A new box at the end of a cord | Drag from a dot into the open, and write |
| A box in the middle of a cord | Double-click the cord and write, or drop a box without cords on it |
| Cut cords | Hold Option and drag across them |
| Cords from one box to the next | Choose them and press J, or **JOIN**. A sound goes to both inlets of `dac~` |
| Boxes into one line | Choose them and press T, or **TIDY** |
| Find a box in the patch | Write in the search field on the left. Matching boxes are framed |

J and T do not work while the keys of the computer play notes. **JOIN** and **TIDY** do.


- A new cord or one less is made in the patch that is playing, without a break. Everything else opens the new patch beside the old one, which changes over between two blocks. Delay lines and envelopes begin anew then, and the knobs stay where they are.
- Moving a box does not touch the sound, except for `inlet`, `outlet` and controls without a name. Their order depends on where they are.
- If Pd cannot open what was drawn, the patch from before goes on.
- A box with a red name is an object that this Pd does not have. It keeps its cords.
- Changing an abstraction changes it for every box that uses it. The page shows the first copy of a `clone`.
- A change belongs to the song. A device that followed a file stops doing so, and the file is not written. Undo makes it follow the file again.
- A setting is known by its name, so a control that gets another name is a new setting. Clips and macros that moved the old one do not move it.

Not in the editor yet: drawing into arrays, colors, fonts and places of labels, new abstractions as files of their own, data structures, zoom, and values on a `vu`. **IN PD** opens the patch in Pd for these.

## Where a patch lives

A device that comes from a file follows this file. When you save the file in Pd, the device opens the new patch beside the old one and changes over between two blocks. Abstractions and sounds in the folder count too. As long as the device follows a file, snapshots and steps of Undo only move its knobs.

The song keeps the patch itself, with the abstractions and sounds that it has opened, up to 48 MB. When you open the song again, it plays this copy and does not look for the file. **IN PD** begins to follow the file again if it is still the same, and opens it. If it is gone or has changed, **IN PD** makes a copy of the song's version in `Music/Symbiosis/Patches`. **RELOAD** takes what is in the file now.

Files that a patch writes beside itself while it plays from a song are gone when the song is closed. **IN PD** gives it a folder that stays.

## What is kept from a patch

Patches come from other people, and Pd lets them do a lot. Here they get less:

- **Files and the network.** A patch reads what is in its own folder. For everything else, reading, writing, deleting and connecting are refused until you press **ALLOW**. This holds for exactly this patch and its copies, such as the one that an export plays, until Symbiosis is closed. It is never saved. A patch cannot start programs or change the folder of Symbiosis.
- **Loops without an end.** `until` and messages that are due at once are stopped when a block has taken too long, 10 ms at first and less if it happens again. The sound may stutter once. A line under **JACKS** says so.
- **Memory.** While it plays, a patch takes its memory from a store that is filled up from outside of the audio thread.
- **Pd's own commands**, such as `; pd quit`, do nothing.

What is not kept from it: patches run inside Symbiosis. A mistake in Pd itself, or an extremely long chain of messages that is not a loop, can stop the sound or close the program. This is the same as with a plug-in that does not run in its own process.

## What does not work

- **Externals.** Only the objects of plain Pd are there, with those that come along with it: `bob~`, `bonk~`, `choice`, `fiddle~`, `loop~`, `lrshift~`, `pique`, `sigmund~`, `complex-mod~`, `hilbert~`, `output~` and `rev1~` to `rev3~`. A line under **JACKS** names each object that is missing. Patches for Pd-extended or purr-data often need more.
- **The panel of the patch** is only shown in the editor, where **PLAY** makes its controls work. On the device, they are knobs.
- **What a patch changes in itself** is not saved: numbers in arrays, texts, recorded sounds. Only the settings are.
- Two devices with `fiddle~` can disturb each other's pitch. `sigmund~` does not have this problem.
- MIDI system exclusive data and program changes stay outside.
- Tablet, Windows, MPC and the plug-ins of Symbiosis have no Pd. Exports to DAWproject leave patches out.

## For those who work on Symbiosis

Pd is a pinned dependency in [build.zig.zon](../build.zig.zon), like Ableton Link: the official release 0.57-1, without a change. `-Dpd=false` leaves it out. Everything of ours is in Zig:

- [pd.zig](../src/rack/plugin/pd.zig) is the fourth format of plug-ins beside Audio Units, CLAP and VST3. Everything that the rack does with plug-ins works from there.
- [machine.zig](../src/rack/plugin/pd/machine.zig) is one running patch. Each has an instance of Pd. The wrapper libpd is not used.
- [memory.zig](../src/rack/plugin/pd/memory.zig) replaces the memory of Pd, and [package.zig](../src/rack/plugin/pd/package.zig) is what a song keeps. [draft.zig](../src/rack/plugin/pd/draft.zig) is what Undo keeps.
- [drawing.zig](../src/rack/plugin/pd/drawing.zig) takes the text of a patch apart, changes it and writes it. [pond.zig](../src/app/ui/pond.zig) is the page.

The build gives other names to the system calls in Pd's sources (`-Dopen=symbiosis_pd_open` and so on), which lead to our functions. The same is done with the lock and a few lists that all instances share, because Pd was made for one patch at a time. A new release of Pd needs a look at these places: the function `pureData` in [build.zig](../build.zig), and the layouts of structures at the top of machine.zig. [The tests](../src/rack/plugin/pd_tests.zig) turn every kind of control and read it back, so a layout that has changed is noticed.

Measured on an M3 Pro: Sea Anemone with eight voices takes about 0.4 percent of a processor core. Opening it takes about a millisecond. While another thread opened and closed patches without a pause, a playing one waited 0.2 ms at most. The three patches sound the same on macOS and on ARM Linux with 64 and 32 bits, tried in a virtual machine.

All 379 patches that come with Pd, and 976 others from open collections, were read and written again by the editor without a changed letter.

## Licence

Pd is under the [Standard Improved BSD License](https://github.com/pure-data/pure-data/blob/0.57-1/LICENSE.txt). It allows Symbiosis to include Pd, and asks that its text goes along. It is in the app as `PURE-DATA-LICENSE.txt`, and `zig build player` puts it into `share/doc/symbiosis`. Whoever packs the player for others has to take it along. The packages for the Linux image and for handhelds do so. Tcl/Tk, FFTW and the ASIO SDK of Steinberg are not used.
