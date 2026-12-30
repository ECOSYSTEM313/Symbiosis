# What the graphics processor is for

**28 December 2026**

Every Mac with Apple silicon has a graphics processor (GPU) that shares its memory with the main processor. This page says which parts of a DAW gain from it, which do not, and what comes next. All numbers were measured on an M3 Pro.

## In short

| Work | Where it belongs | State |
| --- | --- | --- |
| Drawing the windows | GPU | **Built** |
| Taking a sound apart (Watershed) | GPU, through Core ML | Built earlier |
| Live spectra of many tracks with a spectrogram | GPU for the picture, processor for the analysis | **Built**, as [Emerald](../README.md#emerald-the-sound-analyser) |
| Spectrograms of clips | The same | **Next** |
| Windows of our own plug-ins | GPU | Later, with the same code |
| Banks of resonators, strings, plates | Processor, up to about 200,000 resonators | Room for more in Frozen Lake |
| Large simulated membranes and rooms | GPU | Only if a device needs one |
| Synths, filters, mixing, everything you play live | Processor | Stays there |

## Drawing: built

Until now the main processor painted every pixel of a window, 30 times a second. Now it writes a list of a few thousand shapes, and a Metal shader paints them.

| Window, in pixels | Processor alone | With the GPU | of which the main thread works |
| --- | --- | --- | --- |
| 2720 × 1640 | 3.0 to 3.4 ms | 1.5 to 1.9 ms | up to 0.1 ms |
| 5120 × 2880 | 9.3 to 22.1 ms | 4.0 to 6.2 ms | up to 0.2 ms |

These are the times for one picture of the grid, the timeline and the rack. During the rest of each picture the main thread waits for the GPU and uses no power for it. The left column leaves out the last step of the old way, handing the picture to macOS.

In the running program, with a song playing in a window of 2880 × 1778 pixels:

| | Processor alone | With the GPU |
| --- | --- | --- |
| Pictures a second | 30 | 48, as many as this display asked for |
| Main thread, per picture | 4.3 ms | 3.1 ms |
| Whole program, share of one core | 26% | 15% |

- **It looks the same.** The shader does the same arithmetic as the old code. Tests paint whole windows both ways, in every view and three sizes, and no color differs by more than 1 of 255.
- **It follows the display.** The window asks for up to 60 pictures a second and stops when nothing moves.
- **It can fail.** If the GPU gives up, the window goes on without it. Macs without Apple's own GPU never start with it.
- **It can be turned off** with `defaults write com.deastrobooking.symbiosis PlainDrawing -bool YES`, from the next start on.

## Sound: what the measurements say

### The way there and back

An empty job takes 0.4 ms to come back when one is sent every 128 frames, and up to 0.85 ms at worst. At 48 kHz, 128 frames last 2.7 ms. So a GPU can keep up, but it cannot sit in the middle of a chain without making it late. A device would have to hand over its sound one buffer ahead, and that delay would be reported like the one of a limiter.

### Resonators

We expected this to be the best use of a GPU for sound: a hall or a sheet of metal made of a hundred thousand ringing modes. It is not, at least on these chips.

| Resonators | GPU, there and back, for 128 frames | One processor core, for 128 frames |
| --- | --- | --- |
| 32,768 | 0.6 ms | 0.4 ms |
| 131,072 | 1.1 ms, at worst 2.6 ms | 1.8 ms |
| 262,144 | not measured | 3.5 ms, too late |
| 524,288 | too late in 27% of the blocks | not measured |

A single core does 65,536 resonators in a third of its time, with no delay and no surprises. Others have seen the same: a [comparison of modal reverbs](https://www.frontiersin.org/journals/signal-processing/articles/10.3389/frsip.2025.1522604/full) reports 280,000 to 420,000 modes on eight threads of M1 and M2 processors.

Frozen Lake uses at most 2048 modes today. It could have many more without a GPU.

### Membranes and rooms on a grid

A simulated sheet of 256 × 256 points took 1.3 ms for 128 steps, with 2.6 ms at worst. One of 1024 × 1024 was always late. This kind of work does suit a GPU, but none of our devices is built that way. Strings, plates and springs use resonators and delays.

### What stays on the processor

- **Synths, filters and circuits.** Each sample depends on the one before, and a few voices are too little to spread over hundreds of small cores.
- **The mixer.** It is far too little work to be worth the way there.
- **Convolution.** Fossil works in blocks on the processor already. We have not compared it with a GPU.

Some companies do sell GPU effects. [GPU Audio's kit](https://www.soundonsound.com/news/gpu-audios-sdk-released) names buffers down to 96 samples, on Apple silicon too. That is worth another look if a device ever needs more than a few cores.

## What comes next

The spectrum window that stood here first is built since 29 December 2026. The processor takes 0.06 ms for one look at one track, 47 times a second. Each row of the spectrogram is one shape for the shader, with 512 numbers that it turns into colors. A picture has about 4,500 shapes. Writing them down takes 0.1 ms, and the GPU paints them in 1.8 ms at 2800 × 1720 pixels and in 2.5 ms at 5120 × 2880.

1. **Clips as spectrograms.** The same picture inside an audio clip helps to find a breath, a click or a wrong note.
2. **Our own plug-in windows** through the same shader. They still paint on the processor.
3. **More modes in Frozen Lake,** on the processor.

## How it was measured

- Drawing: 140 pictures of the demo song for each view, after 10 to warm up. The program itself was timed for six seconds each way, with its window behind all others and its sound switched off.
- Resonators: the time from handing over a job until its result was there, at the pace of a sound card. On the processor, one thread with four-way vectors in single precision.
- Other programs were running, and the GPU slows its clock when it has little to do. Both make the times longer than they need to be, so take them as cautious.
