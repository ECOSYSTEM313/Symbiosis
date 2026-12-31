# Local mix review

**SLM REPORT** saves a small JSON file. An optional Python helper can ask a small language model on your computer for two listening questions based on the measurements, one about the mix and one about the master. You decide what to audition. The helper has no connection back to the DAW.

## Measure a passage

1. Open the **Mixer Window** with **⌥⌘5**. Choose **MASTER** on the pinned strip or in the inspector.
2. Click **RESET**, then play a representative passage. Include the loudest part when checking peak headroom. For a whole-song comparison, play the entire song from the beginning.
3. Click **SLM REPORT** while the section you want to inspect is sounding. Choose a local folder and save **Symbiosis-mix.json**. If the meter has no integrated reading above −70 LUFS, continue playback and try again.

## Read the measurements

Run the commands from the folder containing `tools`, replacing the example paths with your own. Python 3.9 or later can print the measured values and headroom using only the standard library.

```sh
python3 tools/local_mix.py ~/Desktop/Symbiosis-mix.json --measurements-only
```

The reader accepts up to 256 channels. Above 48 channels the prompt summarizes the range of each strip control across the desk to fit smaller models. The saved JSON retains individual strip settings.

## Ask a local model

Use a Python environment with `llama-cpp-python` installed and a trusted instruction-tuned GGUF file with a chat template and support for 4,096 tokens. Supply the existing local file directly. The helper makes no downloads, starts no server and has no cloud fallback. Symbiosis ships no model weights.

```sh
python3 tools/local_mix.py ~/Desktop/Symbiosis-mix.json ~/Models/local-chat.gguf
```

For a particular delivery target, you can include a loudness goal and a comparison ceiling. The default compares peak headroom to −1 dBTP and assumes no loudness goal. Choose values appropriate to the release.

```sh
python3 tools/local_mix.py ~/Desktop/Symbiosis-mix.json ~/Models/local-chat.gguf \
  --target-lufs -14 --ceiling-dbtp -1
```

The helper calculates the gain estimate before asking the model. For example, a measurement of −18 LUFS and −2 dBTP would take about 4 dB of gain to reach −14 LUFS. That would put the estimated peak at +2 dBTP, 3 dB above the example ceiling. A useful comparison is to listen to the loudest passage at matched playback volume before deciding whether any dynamics processing is worthwhile.

## With a reference song

After **COMPARE WITH MY MIX** on the [reference page](GUIDE.md#reference-track), **SLM REPORT** also writes what differs: for each finding its kind, the part, the frequency range and the two measured values. Fixed rules find them. The helper words them from its own list and asks the model only to choose the ones worth trying first and put each as a listening test. The name of the reference and its audio are not in the report.

## What the model knows

- The report holds the master readings before the live ceiling and monitor controls. Integrated loudness, true peak and loudness range cover the measurement period. Short-term and momentary values cover the last 3 seconds and 400 milliseconds. Correlation and crest factor describe just the last 100 milliseconds.
- The three RMS bands are broad approximations over active passages, split around 200 Hz and 4 kHz. A low or high band reading by itself cannot identify a masking problem or a particular instrument.
- Strip indices start at 1 in mixer order, including groups and returns. Each row contains fader, pan, width, trim, offset, mute and solo positions at capture. A fader position does not tell the model how loud an instrument sounded.
- No names, paths, project text, audio, MIDI, plug-in states or automation curves are in the report. The helper validates the schema and passes only measurements and control numbers with its own instructions. Save the report outside synced folders if you want it to stay on one computer.

Model suggestions are experimental and can be wrong. Check any numbers against the printed measurements. Use **PREVIEW MIX** to compare an idea, then **KEEP** or **CANCEL**. The helper cannot change the project, process audio or export a master.

## Checks

Run `zig build test-app -- 'mix report'` for the export and `python3 -B tools/test_local_mix.py` for the reader, gain calculations, input checks and simulated local inference. The automated tests require no model files. Quality and compatibility with an individual GGUF need a listening check on the target machine.
