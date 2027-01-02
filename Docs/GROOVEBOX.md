# The groovebox and the Behringer KICK

Symbiosis has an editor laid out like a standalone groovebox, and can write drum tracks as a project for the Behringer KICK. It can also use the KICK as a pad controller.

**None of this has been tried on a real KICK.** The box was not available when this was built (31 December 2026).

## The editor

**View → Groovebox**, or **BOX** in **DRUMS**. It is a second face of Drum Station and has no sounds or notes of its own: the pads are the drum rack, the steps are the open clip. The [guide](GUIDE.md#the-groovebox) says what the buttons do.

The arrangement follows the hardware. The drawing and the colors are ours, and there is no logo or picture of the maker in it.

## The export

**File → Export Drums to a Groovebox…**, **MENU** on the box, or:

```
Symbiosis groovebox SONG.symbiosis FOLDER
```

This makes a new folder with `NAME.kickPrj` and a `Samples` folder. Copy the whole folder to `/home/Kick/projects/` on the box and keep its name, because the project names each sound by its full path there.

| In Symbiosis | On the box |
| --- | --- |
| A track with a drum rack | A drum program and a track |
| A pad | A pad with the same number, and one 24-bit WAV file at 48 kHz |
| Attack and sustain of a pad | Part of its WAV file |
| Level, pan, mute, solo, choke group | The same settings of the pad |
| A row of the grid | A sequence called `Row 1`, `Row 2` and so on |
| Velocity, chance, repeats up to 8 | Velocity, probability, ratchet |
| More than 8 repeats | Separate notes |
| Cycles such as 2/4 | A longer sequence, up to 64 bars |
| The clip sequencer | Its notes |

What does not go along:

- Sounds end after five seconds. The box loads no more of a pad's sound.
- The offset and direction of single hits, and shared chance groups.
- **1st** and **>1**, because a sequence has no first time.
- Effects, automation, the timeline, and tracks without a drum rack.

The export tells you how many sounds were cut, how many hits lost something and how many clips repeat sooner.

## As a controller

Choose **Behringer KICK** in the list of devices. Over a MIDI cable the port has the name of your interface, so pick it by hand. Put the box into its MIDI control mode.

These are its stock assignments, all on channel 1:

| Control | Sends | Does here |
| --- | --- | --- |
| Pads 1 to 16 | Notes 0 to 15 | The grid page |
| Knobs 1 to 4 | CC 20 to 23 | Knobs of the open device |
| XY pad | CC 24 and 25 | Two more knobs |
| STEP SEQ, NEXT SEQ, TRACK MUTE | CC 2, 3, 4 | Steps, one row down, mute page |
| SAMPLE EDIT, PROGRAM EDIT, BROWSER | CC 5, 6, 7 | Next page, keys, clips |
| UNDO, TAP, ENTER | CC 8, 9, 10 | Undo, tap tempo, launch |
| ERASE, TRACK MIX, TC, COPY, SAMPLER | CC 12, 13, 14, 16, 18 | Delete, mixer, metronome, duplicate, record |

Known oddities of its software:

- With the stock settings a pad sends nothing. Turn **SET ALL** on for each pad.
- Pad 11 has no note at first. Give it note 10.
- PAD MUTE has the same number as TC.
- Pads send full velocity until **VELOCITY** is on.
- Nothing suggests that its lamps follow MIDI, so Symbiosis sends none.

## Where this comes from

The software of the KICK is [public](https://github.com/MusicTribeOpenSource/0700-AAM) under the AGPL-3.0. Symbiosis is under the MIT licence, so none of that code is in here. Only facts were read from it: names and units in the project file, folder names and MIDI numbers. The box counts 96 ticks to a quarter, and its first bank begins at note 0.

"Behringer" and "KICK" are names of their owner. Symbiosis has no connection to them.

## Next

1. Open an export on a real box and correct what it does not like.
2. Read a `.kickPrj` back into a drum rack and clips.
3. Our devices as CLAP plug-ins for its processor, like those for the MPC. Only a modified version of its software loads such plug-ins.
4. A looper, and some of the effects by Airwindows, which are under the MIT licence.
