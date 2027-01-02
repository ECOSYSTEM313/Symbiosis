# Bass decay and hold

[Research index](../../../Research.md) · [Glass Nave 80](../../GlassNave.md) · [Vesper R12](../../vesper80.zig)

## Bass and midrange decay

Can bass sustain grow independently of perceived hall size? Use a single pulse at `MIX` 100. Set `SIZE` 65 and `DECAY MS` 2400. Compare `BASS MULT` 100 and 160 at a fixed input level and damping.

- In Vesper R12, use `MODE` Grand Hall and `MOD` 0.
- In Glass Nave 80, use `MODE` Concert, `MOTION` 0 and `COLOR` 0. For a musical example, try **Detroit Cathedral** separately. Its Random Hall settings also change size and damping.

Filter each stereo return near 125 Hz and 1 kHz. Sum the squared channel amplitudes backward from the end of the capture. Fit the energy curve from −5 to −25 dB relative to its starting value, staying above the noise floor. Compare the slopes and check that the first arrival stays fixed.

## Freeze a populated space

Load **Frozen Atmosphere** in Glass Nave 80 and reset `MIX` to 100. The preset opens with `HOLD` off. Send a short burst, wait 500 ms, then engage `HOLD` for two seconds. Repeat from a fresh instance with an extra pulse in the middle of the hold. Subtract the aligned wet recordings during hold to check rejection of new input.

Motion stops during hold. Energy can move between the eight delay lines, so the stereo meter can fluctuate. Release `HOLD` to hear decay resume. Reloading a preset restores controls only. To compare two independent spaces, use two parallel rack returns with each `MIX` at 100.
