# Reel Mist 80

[80s FX](../README.md) · [Rack panel](../../../../Docs/EffectPanels.md#reel_mist80) · [Zig source](reel_mist.zig)

Capture a moving slice of stereo audio, then loop it backward or change its playback speed. Two overlapping read heads smooth the loop boundary.

## Try it on a drum fill

Set **STATE** to Roll, **PLAY** to Reverse, **LENGTH MS** to 500, **OFFSET** to 0%, **TAPS** to 30% and **MIX** to 50%. Play the fill, then switch to **Hold** just after the last hit. Turn **MIX** up to hear the loop alone. Try **Half** before switching back to Roll.

## Controls

- **Roll** records continuously. **Hold** stops recording and feedback writes while playback continues. Let the buffer fill before holding.
- **LENGTH MS** sets the 60–2,000 ms window. **OFFSET** moves it up to one second farther into the recorded past.
- **PLAY** selects Reverse, Half, Double or normal-speed Tape. **PITCH** changes speed by up to an octave either way. At 100% **CV AMT**, **Speed CV** doubles the speed at +1 or halves it at −1.
- **TAPS** blends in a second channel-swapped tap. **FEEDBACK** returns up to 72% across channels during Roll. **TONE** darkens playback and **WIDTH** controls wet stereo spread.

Pitch and playback speed move together. A held loop stays in working memory only.
