# Skins and their files

How skins work, how to write one by hand, and where the shapes of the knobs come from. How to use them stands in the [README](../README.md#skins).

## What a skin is

A skin has 19 colors and three parts: a knob, a fader and a meter. The same skin can be worn by the whole window, by a track or by one device. A device wins over its track, and a track over the window.

| Color | Where it is |
| --- | --- |
| `well`, `back`, `panel`, `raised`, `edge` | The five shades that things lie on, from the deepest to the lines around them |
| `off`, `soft`, `text` | What is switched off, small words, and titles and values |
| `teal`, `blue`, `yellow`, `red`, `orange`, `violet`, `pink`, `green` | Tracks, buttons and lamps. `teal` is play, `blue` audio, `yellow` control and solo, and `red` record |
| `body`, `cap`, `mark` | What the knobs and faders are made of. Without them, the kit decides |

Six kits put parts together. Each part can also be chosen alone.

| Kit | Knob | Fader | Meter | After |
| --- | --- | --- | --- | --- |
| `sixties` | Bakelite | Wedge | Needle | Bakelite skirts, brass and warm paper behind a needle |
| `seventies` | Fluted | Chrome | Plasma | Fluted aluminium, curved chrome and neon bars |
| `eighties` | Soft Cap | Saddle | LED Ladder | Matte colored caps, rings of light and rows of lamps |
| `nineties` | Lamp Ring | Wood | LCD | Endless knobs with lamps around them, dark segments on lit paper |
| `modern` | Arc | Flat | Bar | What Symbiosis began with |
| `toy` | Bubble | Pebble | Dots | Round, soft and colorful |

Four more knobs belong to no kit: **Skirt**, **Pointer**, **Ivory** and **Notch**, and three faders: **Broadcast**, a ribbed round top as in radio houses, **Lever**, a steel blade with ivory tips, and **British**, a tall dished cap with the colour of its channel. The seventh meter is **Magic Eye**. All meters read sample peaks on the same scale, whatever they look like.

## The file

A skin is a file named `NAME.skin.json` in `Music/Symbiosis/Skins`:

```json
{
  "symbiosis_skin": 1,
  "name": "Harbor",
  "kit": "seventies",
  "knob": "ivory",
  "colors": { "back": "0f1c24", "panel": "182a35", "text": "eef4f6", "teal": "5fd3c4" }
}
```

- Whatever is missing comes from the standard skin, so a few colors are enough.
- The names of kits, knobs, faders and meters are those of the tables, in lower case and without spaces: `bakelite`, `fluted`, `skirt`, `soft`, `pointer`, `arc`, `ring`, `ivory`, `notch`, `bubble`; `wedge`, `chrome`, `saddle`, `flat`, `wood`, `pebble`, `broadcast`, `lever`, `british`; `needle`, `plasma`, `ladder`, `bar`, `lcd`, `eye`, `dots`.
- A file that is no skin is passed over. One with the name of another skin gets a number behind it.
- A song keeps a copy of every skin of yours that its tracks and devices wear. Built-in ones are only named.
- A Protein can name its skin in one of its first twelve lines: `# skin Harbor`. If nobody knows that skin, the device looks like its track.

## How it is made

The code is in [src/app/ui/theme](../src/app/ui/theme) and [ink.zig](../src/app/ink.zig).

- **Everything is drawn in the colors of the standard skin.** An `Ink` between the interface and the picture replaces them. So all pages know all skins, including pages that are written later.
- **Mixes stay mixes.** A clip is often one eighth of its track color over the panel. The ink finds out which two colors a mix was made of and mixes what the skin has in their place. That is why tints work on light skins too. A test holds it against every skin.
- **Hardware is not dyed.** Knobs, faders, meters and piano keys have colors of their own.
- **The standard skin has no ink at all**, so its pictures are the same as before, dot by dot.
- **A skin costs nothing to speak of.** On an M3 Pro a picture of the rack takes 5.9 ms without one and 5.9 to 6.0 ms with one.
- **Built-in skins are recipes** of a few colors. The rest is mixed in Oklab, and accents become lighter or darker until they reach a contrast of 4.5 to 1. Clear Dark and Clear Light ask for about 7 to 1. Tests check that for all of them, and that no two tracks look the same.

## What the shapes come from

| Time | Knobs | Faders | Meters |
| --- | --- | --- | --- |
| 1960s | Bakelite skirts and pointers with an ivory line | Heavy wedges | Moving needles on ivory paper with a lamp behind |
| 1970s | Fluted metal with scale marks, wide skirts | Curved chrome with fluted grips | Orange bars of glowing gas |
| 1980s | Matte domed caps, sorted by color | Contoured caps with a line | Rows of green, yellow and red lamps |
| 1990s | Endless knobs that show their value on a ring of lamps | Plain wood and plastic | Liquid crystal segments |

These are drawings after the type, and not after one product. No part carries the name of a maker.

## Housings

The drum modules of 2026-12-30 begin in a skin that suits the time of their circuits:

| Module | Skin | Module | Skin |
| --- | --- | --- | --- |
| Hammerhead | Ember | Gale | Polar Night |
| Cowbird | Amber Glow | Cinder | Volcano |
| Razorbill | Silver | Mantis | Midnight |
| Hailstone | Graphite | Locust | Clear Dark |
| Starfall | Neon | Coyote | Walnut |
| Taiga | Blue Steel | Millipede | Rack Grey |

- A skin that you choose for the module goes over its housing. Taking the skin off gives it the look of its track.
- A song only stores a skin if it is not the housing. The sign `-` stands for "no housing".
- To give one to another module, add it to `housing` in [theme/root.zig](../src/app/ui/theme/root.zig).

## Not done

- The workshop for control surfaces wears the skin of the window. A surface has none of its own.
- The stage display, the FM-1 window and the studio consoles keep their colors, and so does the tablet app.
- Skins do not change the size of letters.
