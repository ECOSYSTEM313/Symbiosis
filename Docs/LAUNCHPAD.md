# Launchpad Programmer mode in Symbiosis

Use this page for a Novation pad grid. The **Launch Control XL** knob and fader unit has its own [two-layer guide](LAUNCH_CONTROL_XL.md).

In **Settings → MIDI**, enable **MAP** on the input below and **LIGHTS** on its matching output. Leave the DAW and DIN ports out of this assignment. Open a session with a clip in the first slot. Tap the upper-left pad to launch it, then the top button on the right to launch that scene.

## Verified layouts

The four Novation diagrams agree with the [built-in profiles](../src/app/surface/makers.zig). This check used the actual diagrams in the linked PDFs. Physical controller testing is still open. Numbers in the layout table are decimal.

| Profile and manual | USB port pair | Extra controls beyond the shared grid |
| --- | --- | --- |
| [Launchpad X, pp. 6–10](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20X%20-%20Programmers%20Reference%20Manual.pdf#page=10) | LPX MIDI | Top controls 95–98 select Session, Keys, Steps and Record. |
| [Launchpad Mini MK3, pp. 6–10](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20Mini%20-%20Programmers%20Reference%20Manual.pdf#page=10) | LPMiniMK3 MIDI | Top controls 95–98 select Session, Keys, Steps and Mixer. Use the upper diagram on page 10. |
| [Launchpad Pro MK3, pp. 18–19](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/LPP3_prog_ref_guide_200415.pdf#page=19) | LPProMK3 MIDI | Shift CC 90, left column CC 80 down to 10 by tens, track select CC 101–108, lower row CC 1–8. |
| [Original Launchpad Pro v1.01, pp. 16–18](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20Pro%20Programmers%20Reference%20Guide%201.01.pdf#page=17) | Standalone, second USB pair | Left column CC 80 down to 10 by tens, lower row CC 1–8. Set the Programmer layout to MIDI channel 1 in [Setup, pp. 4–5](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20Pro%20Programmers%20Reference%20Guide%201.01.pdf#page=5). |

- **Pads** send notes. From left to right the top row is 81–88 and the bottom row is 11–18. Each row down subtracts ten.
- **Buttons** send CCs. The upper row runs 91–98 from left to right. The scene column runs 89, 79, 69, 59, 49, 39, 29, 19 from top to bottom. The modern diagrams also label the corner logo CC 99. Symbiosis leaves it unassigned.
- **Releases** can arrive as Note Off or Note On with velocity zero. The three modern guides specify the latter on page 6.

## What the profile sends

SysEx bytes here are hexadecimal. Each command starts with `F0 00 20 29 02`, followed by the model byte and command, then `F7`.

| Model | Model byte | Start | Release |
| --- | --- | --- | --- |
| Launchpad X | `0C` | `0E 01` | `0E 00` |
| Mini MK3 | `0D` | `0E 01` | `0E 00` |
| Pro MK3 | `0E` | `0E 01` | `0E 00` |
| Original Pro | `10` | `21 01` then `2C 03` in separate messages | `2C 00` |

The original Pro [command table, pp. 26–27](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20Pro%20Programmers%20Reference%20Guide%201.01.pdf#page=26) confirms Standalone followed by Programmer. Release selects Note layout. On modern units the profile switches between Programmer and Live. DAW mode is a separate command, `10 01`, with `10 00` for Standalone. These profiles never request DAW mode. See [X, p. 16](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20X%20-%20Programmers%20Reference%20Manual.pdf#page=16), [Mini, p. 15](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20Mini%20-%20Programmers%20Reference%20Manual.pdf#page=15) and [Pro MK3, p. 14](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/LPP3_prog_ref_guide_200415.pdf#page=14).

The [lighting code](../src/app/ui/surfaces.zig) sends palette values with Note On or CC and times the animation in software. The [shared color table](../src/app/surface/model.zig) approximates the printed swatches. The modern `03` command would allow static, flashing, pulsing or 7-bit RGB entries in batches of up to 81 on [X, p. 15](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20X%20-%20Programmers%20Reference%20Manual.pdf#page=15) and [Mini, p. 14](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20Mini%20-%20Programmers%20Reference%20Manual.pdf#page=14), or 106 on [Pro MK3, pp. 12–13](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/LPP3_prog_ref_guide_200415.pdf#page=12). This is an optional future optimization. The original Pro uses different commands and [6-bit component values, p. 25](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20Pro%20Programmers%20Reference%20Guide%201.01.pdf#page=25).

## Check two devices together

The three modern guides print the same application identity prefix on page 6. A reply by itself cannot identify which physical controller moved. In the MIDI monitor, check the input port as well as the channel, message type and number. Test the same CC on two inputs, assign each to a different parameter, then verify each changes only its own target after reopening the song. Confirm that turning off LIGHTS releases only the selected grid.
