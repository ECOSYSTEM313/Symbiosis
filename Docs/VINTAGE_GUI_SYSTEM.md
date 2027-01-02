# Skins and their files

How skins work, how to write one by hand, and where the shapes of the knobs come from. How to use them stands in the [guide](GUIDE.md#skins).

## What a skin is

A skin has 19 colors and five parts: a knob, a fader, a meter, a face for the session clips and an outline. The same skin can be worn by the whole window, by a track or by one device. A device wins over its track, and a track over the window.

| Color | Where it is |
| --- | --- |
| `well`, `back`, `panel`, `raised`, `edge` | The five shades that things lie on, from the deepest to the lines around them |
| `off`, `soft`, `text` | What is switched off, small words, and titles and values |
| `teal`, `blue`, `yellow`, `red`, `orange`, `violet`, `pink`, `green` | Tracks, buttons and lamps. `teal` is play, `blue` audio, `yellow` control and solo, and `red` record |
| `body`, `cap`, `mark` | What the knobs and faders are made of. Without them, the kit decides |

Sixteen kits put parts together. Each part can also be chosen alone.

| Kit | Knob | Fader | Meter | After |
| --- | --- | --- | --- | --- |
| `sixties` | Bakelite | Wedge | Needle | Bakelite skirts, brass and warm paper behind a needle |
| `seventies` | Fluted | Chrome | Plasma | Fluted aluminium, curved chrome and neon bars |
| `eighties` | Soft Cap | Saddle | LED Ladder | Matte colored caps, rings of light and rows of lamps |
| `nineties` | Lamp Ring | Wood | LCD | Endless knobs with lamps around them, dark segments on lit paper |
| `modern` | Neon Ring | Ribbed Neon | Bar | The standard look: a matte cap in a tube of light |
| `toy` | Bubble | Pebble | Dots | Round, soft and colorful |
| `fifties` | Chicken Head | Wedge | Magic Eye | Valve radios |
| `hifi` | Knurled | Knife | VFD | Machined metal and blue-green glass, with glass clips |
| `console` | Top Hat | British | Twin | Mixing desks, with striped clips |
| `synthwave` | Halo | Neon | Neon Tube | Fading clips in a bloom of light |
| `industrial` | Hex Nut | Block | Blocks | Block clips with hairline outlines |
| `minimal` | Disc | Hairline | Hairline | No outlines at all |
| `laboratory` | Dial | Lens | Needle | Test gear, with striped clips |
| `arcade` | Jewel | Candy | Pearls | Candy clips with neon outlines |
| `cyber` | Segments | Ribbon | Spectrum | Wire clips with brackets at their corners |
| `signals` | Signal | Field | Needle | Field radios and service sets: pointers over engraved scales, screws |

Some parts belong to no kit and can only be chosen alone: the knobs **Arc**, **Skirt**, **Pointer**, **Ivory**, **Notch**, **Dome**, **Cup** and **Screw**, the faders **Flat**, **Broadcast**, **Lever**, **Tee**, **Dome** and **Stripe**. All meters read sample peaks on the same scale, whatever they look like.

The faces are **Solid**, **Tinted**, **Block**, **Candy**, **Glass**, **Wire**, **Stripe** and **Fade**. The outlines are **Off**, **Faint**, **Neon**, **Bloom**, **Hairline** and **Brackets**.

## The file

A skin is a file named `NAME.skin.json` in `Music/Symbiosis/Skins`:

```json
{
  "symbiosis_skin": 1,
  "name": "Harbor",
  "kit": "seventies",
  "knob": "ivory",
  "face": "solid",
  "edge": "neon",
  "colors": { "back": "0f1c24", "panel": "182a35", "text": "eef4f6", "teal": "5fd3c4" }
}
```

- Whatever is missing comes from the standard skin, so a few colors are enough.
- The names of kits are those of the table. The names of parts are:
  - `knob`: `bakelite`, `fluted`, `skirt`, `soft`, `pointer`, `arc`, `ring`, `ivory`, `notch`, `bubble`, `chicken`, `knurl`, `dome`, `cup`, `disc`, `halo`, `hex`, `dial`, `screw`, `jewel`, `tophat`, `segment`, `neon`, `signal`
  - `fader`: `wedge`, `chrome`, `saddle`, `flat`, `wood`, `pebble`, `broadcast`, `lever`, `british`, `neon`, `tee`, `knife`, `block`, `dome`, `ribbon`, `lens`, `candy`, `stripe`, `hairline`, `ribbed`, `field`
  - `meter`: `needle`, `plasma`, `ladder`, `bar`, `lcd`, `eye`, `dots`, `vfd`, `tube`, `blocks`, `hairline`, `spectrum`, `twin`, `pearls`
- **`face`** sets how the clips and faders of the session are drawn: `solid` (the standard, flat and light with black on it), `tinted` (the dark tinted look), `block`, `candy`, `glass`, `wire`, `stripe` or `fade`.
- **`edge`** sets the light around outlines: `off`, `faint` (the standard), `neon`, `bloom`, `hairline` or `brackets`. Both are also on the LOOK page, as **SESSION** and **OUTLINE**.
- A file that is no skin is passed over. One with the name of another skin gets a number behind it.
- A song keeps a copy of every skin of yours that its tracks and devices wear. Built-in ones are only named.
- A Protein can name its skin in one of its first twelve lines: `# skin Harbor`. If nobody knows that skin, the device looks like its track.

## The library

The parts are modules of their own. A new shape goes into one of them and is then known to every page, every skin file and the LOOK page.

| File in [theme](../src/app/ui/theme) | What is in it |
| --- | --- |
| `knobs.zig`, `faders.zig`, `meters.zig`, `faces.zig` | One list of shapes each, with one drawing per shape |
| `kit.zig` | Which shapes belong together, their own colors, and the outlines |
| `skin.zig` | The built-in skins, each a recipe of a few colors |
| `hardware.zig` | Still parts of a metal faceplate: paint, screws, plates, engraved lines, pilot lamps, counters |
| `root.zig` | What a page calls: `drawKnob`, `drawFader`, `drawMeter` in the skin that is worn |
| `wardrobe.zig` | Own skins on disk |

To add a shape, append it to its list and its names (never in the middle: skin files name them), draw it, and name it here. A kit, if it gets one, needs a name, a line about it, its parts and its colors in `kit.zig`. The tests draw every shape in every skin and hold it to its place.

A faceplate of a device, such as [Daphne EX](../src/rack/devices/daphne_ex/faceplate.zig), is drawn from `hardware.zig` in its own colors.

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
| Service sets | Fluted bakelite pointers over engraved scales | Square bakelite blocks held by screws | Needles on card |
| 1960s | Bakelite skirts and pointers with an ivory line | Heavy wedges | Moving needles on ivory paper with a lamp behind |
| 1970s | Fluted metal with scale marks, wide skirts | Curved chrome with fluted grips | Orange bars of glowing gas |
| 1980s | Matte domed caps, sorted by color | Contoured caps with a line | Rows of green, yellow and red lamps |
| 1990s | Endless knobs that show their value on a ring of lamps | Plain wood and plastic | Liquid crystal segments |

These are drawings after the type, and not after one product. No part carries the name of a maker.

The service electronics come as the skins **Field Radio** (olive drab), **Hammer Grey** and **Night Watch**.

## Housings

The drum modules of 2026-12-30 begin in a skin that suits the time of their circuits:

| Module | Skin | Module | Skin |
| --- | --- | --- | --- |
| Kick Trio X1 | Ember | Noise Drum X1 | Polar Night |
| Bell Rim X1 | Amber Glow | Tube Drum X1 | Volcano |
| Fold FM E1 | Silver | Chip FM E3 | Midnight |
| Sweep Tom X1 | Graphite | Chip Metal E1 | Clear Dark |
| Disco Tom X2 | Neon | String Drum P3 | Walnut |
| Resonant X1 | Blue Steel | Millipede | Rack Grey |

- A skin that you choose for the module goes over its housing. Taking the skin off gives it the look of its track.
- A song only stores a skin if it is not the housing. The sign `-` stands for "no housing".
- To give one to another module, add it to `housing` in [theme/root.zig](../src/app/ui/theme/root.zig).

## Not done

- The workshop for control surfaces wears the skin of the window. A surface has none of its own.
- The stage display, the FM-1 window and the studio consoles keep their colors, and so does the tablet app.
- Skins do not change the size of letters.
