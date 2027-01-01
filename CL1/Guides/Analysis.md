# CL1 clip analysis

Open an audio clip in the [CL1 build](Integration.md#build-and-verify). Start with a short loop. These preview tools run locally when you click them. You can keep playing while they work.

For a quick test, double-click [Open CL1 Analysis.command](../Open%20CL1%20Analysis.command). In the first track, select **A3 test** and click **CL1 → CL1 PITCH** at the lower left of the clip editor. The six-second clip plays the same pitch through changing S5 sounds. Compare the detected notes against A3 (MIDI 57). Copy the new MIDI clip to the empty **CL1 Morph** track to try the synth. Use your own short drum mix to test separation.

![The A3 test clip with CL1 DRUMS and the CL1 selector at the lower left](../Preview/Analysis.png)

| What you have | What to click | What you get |
|---|---|---|
| A full mix | **SPLIT AUDIO → CL1 DRUMS** | Two stereo audio tracks, Drums and Rest |
| One instrument playing one note at a time | **CL1 → CL1 PITCH** in the audio-to-MIDI row | Editable notes with pitch bends |
| One singer or a hummed line | **CL1 → CL1 VOICE** in the same row | Editable notes with vocal phrasing and pitch bends |

**To isolate vocals**, choose **VOICE+REST** first. This uses Watershed. Open the resulting voice clip and try **CL1 VOICE** to turn the performance into MIDI. For chords or drum hits, click **STARLING** to return to the standard choices. The live Starling rack device works as before.

**To compare the drums**, turn off **+ NOTES** if you only want audio. Solo Drums to listen for pitched instruments leaking through. Solo Rest to check for lost bass attacks. The original clip stays in place, muted after a successful split. The new tracks play through its channel. With **+ NOTES** on, Starling also attempts to add muted MIDI tracks. Undo removes those one at a time before undoing the split.

**To compare the MIDI**, alternate between the original audio and the new instrument track. Drag the top edge of the clip panel upward to show **BENDS**. Toggle it before editing notes to compare slides with straight pitches. The bend range is two semitones each way. Use short sections if the notes exceed the clip capacity.

## Which models are in this build

Symbiosis embeds the three [music-preview-01 checkpoints](https://github.com/deastrobooking/CL1/blob/c6764c9531000b30c938d9a533325b8d2a391671/tools/music-preview-01.sha256). The [loader](../../src/cl1/model.zig) checks their SHA-256 digests, file layout, CRC and numeric values. The [Zig inference code](../../src/cl1/) comes from the CL1 audio helpers and inference graphs, adapted for background work and cancellation. The [host adapter](../../src/app/cl1_analysis.zig) returns ordinary MIDI or audio. The drum cache includes the model digest. No training code, separate model installation or upload is needed.

The installed [CL1 Morph](../README.md#cl1-morph) is the S5 instrument. Its `synth4.cl1m` file is intentional. [S5 reuses the S4 controller](https://github.com/deastrobooking/CL1/blob/c6764c9531000b30c938d9a533325b8d2a391671/docs/CL1_Synth_S5.md) with new DSP and controls. Its six native presets and starter are independent of clip analysis.

## Review and next listening tests

The [CL1 prototype measurements](https://github.com/deastrobooking/CL1/blob/c6764c9531000b30c938d9a533325b8d2a391671/docs/CL1_Music_Prototype.md) used generated audio. They do not establish an advantage over Starling or Watershed on recordings.

- **Pitch and Voice**. CL1 marked 5.1% of unvoiced frames as voiced on held-out synthetic timbres, compared with 15.1% for its correlation baseline. Voice scored a note F1 of 0.969 on generated takes. Compare both against Starling on different singers, breath noise, vibrato, slides and low bass. Count corrections per minute, missed attacks and extra notes in rests.
- **Drums**. The fine-tuned real mask scored 4.51 dB for drums and 12.06 dB for the remainder. The complex mask scored 3.19 and 10.74 dB. The [personal and mixed experiments](https://github.com/deastrobooking/CL1/blob/c6764c9531000b30c938d9a533325b8d2a391671/docs/CL1_External_Dataset_Studio.md) improved a second excerpt of one training song but lost ground on generated clips. Keep them in the training project. Compare the stock model and Watershed blind on unrelated songs with original multitracks. Keep whole songs separate across training and evaluation.
- **Kick**. The specialist scored 25.05 dB with an isolated drum bus and only 3.61 dB with estimated drums. Try it on isolated drum recordings first. It shares the Drums architecture identifier, so a separate verified checkpoint and action would be needed.

The integration checks cover timing, cancellation, undo, saving and reopening, and stereo alignment at 44.1, 48 and 96 kHz. The two audio outputs add back to the input because the host subtracts the estimated drums at the original sample rate. This check catches alignment and gain errors. Listening to each output separately is still essential.
