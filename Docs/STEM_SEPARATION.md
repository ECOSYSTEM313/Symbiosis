# Symbiosis can take songs apart itself

**Yes, build it, with the network SubRoFormer, run by Apple's Core ML.** SubRoFormer splits a recording into voice, drums, bass and the rest. It was the best of nine sets of weights on our own electronic pieces, and its authors allow commercial use, conversion and passing on ([checkpoint guide](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md)). A trial in Zig ran it with frameworks of macOS alone, fast enough to take five minutes of music apart in about one minute on an M3 Pro. The first version should be a command on an audio clip that puts four new clips on four new tracks and lets them play through the effects of the old track. The second step turns the bass into notes for Vela 08 and needs no network. Before a release, a lawyer should look at two points: the network learned partly from songs under non-commercial terms, and two companies hold US patents on working with separated parts. The owner's design document is right about most of the structure, but its order of networks should be turned around.

**How to read this.** State: 24 December 2026. *Measured here* means on one Apple M3 Pro with 18 GB of memory and macOS 26.5, in trials that are not in the repository. The export already calls its files *stems*, one for each track, so this report says *parts* for what comes out of a mix. *Weights* are the numbers that a network has learned. *SDR* says in decibels how close a part is to the true one; higher is better. *Five times real time* means five minutes of music in one minute. A network works on short *slices* of the music, and *overlap* is how much neighbouring slices share.

## 1. Seven decisions belong to the owner

| Question | Suggestion |
| --- | --- |
| May Symbiosis offer weights that learned partly from MUSDB18-HQ, a collection of songs under non-commercial terms? | Use them for development now. Ask a lawyer before a release (section 8) |
| Do the patents change what is built? | Ask the lawyer about the first version too, not only about the later steps (section 8) |
| How do the weights reach the user? | In development, choose a folder. In a release, ask once, download, check. Symbiosis would use the internet for the first time (section 3) |
| Does the project keep a copy of them? | Yes, outside the repository, if the first answer allows it. Their page is young and could disappear (section 3) |
| Is macOS 15 acceptable for this one function? | Yes. Everything else stays at macOS 12 |
| Where does it stand on the road map? | Not on it yet. Step 1 needs none of its open items, not even track groups (section 5) |
| What is it called? | *Part* is only a working word, because on the screen it already means MAIN, LIFT, BREAK and PEAK. Ideas for the function: **Watershed** or **Headwaters**, with "takes a sound apart" beside it. Symbiosis uses neither name yet |

## 2. SubRoFormer leads, and behind it our order differs from the published one

Symbiosis played six short pieces for the test (acid, house, techno, synthwave, jungle, dub), once with classic drum machines and once with the kit of its demo song. It can export every track, so the true parts are known exactly. The voice in three of the pieces is a speaking computer. Both SDR columns count whole pieces, but of different music, so compare only downwards.

| Weights | Licence | SDR on our pieces, classic / demo kit (measured here) | SDR published, test set "Multisong" | One slice on the GPU with PyTorch, times real time (measured here) | File |
| --- | --- | --- | --- | --- | --- |
| **SubRoFormer, "perceptual"** | MIT | **7.43 / 7.49** | 10.37 | 2.8 | 207 MB |
| SubRoFormer, base | MIT | 6.59 / 7.45 | 10.45 | 2.8 | 207 MB |
| HTDemucs | none stated | 5.60 / 3.90 | 9.16 | 33 | 84 MB |
| SCNet XL IHF | MIT | 4.21 / not tested | 9.92 | 5.7 | 214 MB |
| BS-RoFormer | MIT | 4.01 / not tested | 9.38 | 3.7 | 527 MB |
| SCNet large | MIT | 2.87 / not tested | 9.28 | 12.6 | 169 MB |
| SCNet small | MIT | 2.32 / 1.45 | 8.87 | 46 | 42 MB |

The published values come from one training project ([SubRoFormer](https://github.com/ZFTurbo/Music-Source-Separation-Training/releases/tag/v1.0.23), [the others](https://github.com/ZFTurbo/Music-Source-Separation-Training/blob/main/docs/pretrained_models.md)). The licences are what the authors say about their weights ([SubRoFormer](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md), [SCNet](https://github.com/starrytong/SCNet/issues/35#issuecomment-4999873539), [SCNet XL IHF and BS-RoFormer](https://github.com/ZFTurbo/Music-Source-Separation-Training/issues/245#issuecomment-7675052794), [HTDemucs](https://github.com/adefossez/demucs)). Also measured here: Core ML runs SubRoFormer faster than PyTorch does, at 6.8 instead of 2.8 times real time, and two variants of HTDemucs brought no gain. The fine-tuned one reached 5.62 / 4.12 dB in four times the time, the one with six parts 4.67 / 3.90 dB.

**Can one hear the lead?** In listening tests people did not prefer a lead of 0.7 to 0.8 dB ([SDX'23](https://arxiv.org/abs/2308.06979)), but heard a step of 2.4 dB ([HS-TasNet](https://arxiv.org/abs/2402.17701)). SubRoFormer leads HTDemucs by 3.6 dB with the demo kit and by 1.8 dB with the classic kit. Nobody has listened to our results yet. The two SubRoFormer sets are practically equal: "perceptual" is 0.1 to 0.2 dB lower in published tests and 0.4 dB higher on our pieces, so we suggest it. The published tests also rate it as fuller, but with more leakage between the parts ([release](https://github.com/ZFTurbo/Music-Source-Separation-Training/releases/tag/v1.0.23)). Both should be heard before the choice is final.

| SDR by part (measured here) | Drums | Bass | Rest | Voice |
| --- | --- | --- | --- | --- |
| SubRoFormer, classic kit | 5.8 | 4.3 | 6.1 | 13.6 |
| HTDemucs, classic kit | 5.0 | **5.9** | 3.0 | 8.5 |
| SubRoFormer, demo kit | 5.1 | 7.8 | 3.1 | 14.0 |
| HTDemucs, demo kit | 1.8 | 7.1 | 0.7 | 6.1 |

**The weak place is a bass line beside a long, deep kick.** With the classic kit, 24 % of the kick's energy below 120 Hz leaks into the bass part, against 11 % with HTDemucs. In return SubRoFormer finds the hats and cymbals: 95 % of their energy above 4 kHz reaches the drum part, against 22 % (measured here).

**What a network has heard seems to count more than its design.** SCNet and this BS-RoFormer learned from 100 songs ([list](https://github.com/ZFTurbo/Music-Source-Separation-Training/blob/main/docs/pretrained_models.md)), HTDemucs from 800 more ([paper](https://ar5iv.labs.arxiv.org/html/2211.08553)), SubRoFormer from 500 more ([paper](https://arxiv.org/abs/2611.08130)).

## 3. Core ML runs it from Zig, without a foreign library

Two trials show how such a network can run. Numbers without a link are measured here, with a quarter of overlap:

| | SubRoFormer through Core ML | HTDemucs in an engine of our own |
| --- | --- | --- |
| Written for it | about 500 lines of Zig around the network | about 1,200 lines of Zig, the network included |
| Runs on | GPU | processor |
| Whole pieces | 4.6 to 4.9 times real time | 17 to 19 times |
| Five minutes of music (calculated) | about 62 s | about 16 s |
| Memory, not tuned yet | 1.1 GB for a piece of 103 s, 0.6 GB of it for the network | 1.05 GB |
| Difference from the authors' program | 56 to 66 dB below the signal | 112 to 116 dB below |
| Needs | macOS 15 | macOS 12 |

**Take the first way.** It adds only Accelerate and Core ML, both part of macOS. The second can later serve people who bring their own Demucs file or have an older Mac.

**Playing goes on undisturbed.** Beside the job, the audio callback of Symbiosis needed at most 34 % of its time, against 37 % alone, without dropouts. Drawing a whole window took about a tenth longer, for example 4.8 instead of 4.4 ms.

**It needs a fast GPU.** The network takes 669 billion calculations for each second of music, 20 times as many as HTDemucs. On the processor it would hardly be faster than playing (estimate). The Neural Engine took 11.6 s for 2 s of music. Without macOS 15 or a suitable GPU, the command should say why it is missing.

**A quarter of overlap is enough.** Half brought 0.2 dB more for one and a half times the work.

**The other ways cost more.** ONNX Runtime adds 38.7 MB ([releases](https://github.com/microsoft/onnxruntime/releases)), and its way to Apple's GPU also goes through Core ML ([documentation](https://onnxruntime.ai/docs/execution-providers/CoreML-ExecutionProvider.html)). MLX is fast, but brings 47 to 83 MB of GPU code ([package](https://pypi.org/project/mlx-metal/)). ggml needed about 38 s for a minute of music (calculated) on an M4, with the smaller HTDemucs ([report](https://github.com/betweentwomidnights/stems.cpp/blob/main/docs/PARITY.md)). Core AI, Apple's successor to Core ML, needs macOS 27 ([Apple](https://developer.apple.com/documentation/coreai)) and Swift ([Apple](https://developer.apple.com/documentation/coreai/aimodel)). If the network stands behind one narrow door in the code (sound in, four parts out, progress, cancel), any of these can replace Core ML later.

**How the weights arrive.** The authors offer a package for Core ML, `coreml/base-4stem-perceptual-200k-fp16-v1` ([page](https://huggingface.co/archimickey/SubRoformer)): 7 files, 220.4 MB, already compiled. The page gives a checksum (SHA-256) for each large file, and ours matched. But it is young and little used: last changed on 13 December, with 85 downloads and 5 likes on 24 December. So the program should name one exact revision, today `52aec5eb034f06b897421de603b09622d83a9548`, and check every file. The licence also lets the project keep a copy; another project found the account behind its default model deleted ([note](https://github.com/openmirlab/bs-roformer-infer)). Seven files in nested folders are awkward to pick by hand. So a release should ask once, show size, licence and a note on MUSDB18-HQ, and download, as the developer of another AGPL music program describes it ([comment](https://github.com/Anjok07/ultimatevocalremovergui/issues/2185#issuecomment-6359109583)). Afterwards the files must stay in one place, because macOS finds what it has prepared by their path ([guide](https://apple.github.io/coremltools/docs-guides/source/model-prediction.html)).

## 4. Others show what to copy and what to avoid

| | Seen in | For Symbiosis |
| --- | --- | --- |
| **Copy:** work in the background, show the time left, allow cancel | [Bitwig 6.2 beta](https://downloads.bitwig.com/6.2%20Beta%201/Release-Notes-6.2-Beta-1.html) | from the start |
| Compute only what the clip plays | [Live since 12.4](https://www.ableton.com/en/release-notes/live-12/) | the default |
| Keep the source, switched off, and its effects in one place | [Live](https://www.ableton.com/en/live-manual/12/stem-separation/) | section 5 |
| Put everything that was not chosen into one track | [Logic](https://support.apple.com/guide/logicpro/extract-vocal-instrumental-stems-stem-lgcp61bae908/mac) | "voice and rest" |
| **Avoid:** the program stands still, or playing stops | [FL Studio](https://www.image-line.com/fl-studio-learning/fl-studio-online-manual/html/playlist_stemseparation.htm), [Live](https://www.ableton.com/en/live-manual/12/stem-separation/) | background job |
| Broken sound on some newer Macs | [Cubase 16, users](https://forums.steinberg.net/t/corrupted-audio-in-stem-separation-in-cubase-16-trial/1045045) | test each part, on each kind of Mac |
| Parts that drift at 48 kHz | [Logic, repaired in 13.0.1](https://support.apple.com/en-us/109503) | test at 44.1, 48 and 96 kHz |
| Tracks for instruments that are not there | [Logic's drum split, a review](https://www.knuckledustermusic.com/blog/drum-stem-splitter) | leave out silent parts |

## 5. In the first version, four new clips play through the old track

**What the musician does.** Choose the command on an audio clip, pick *voice, drums, bass, rest* or *voice and rest*, and play on. The clip shows the progress and a way to cancel; one job runs at a time. Then new tracks appear beside the old one, with clips in the same row that take over start, tempo, length, loop, warp, gain and pitch. All of that is one step to undo.

**The old track stays the common place.** The new tracks can feed the first effect of the old track by cable, instead of the master. Its effects, level and sends then work on all four, without track groups. We tried this in a copy of the program. With a compressor on the old track, the result differed from the original by −141 dB, which is rounding. With a copy of the compressor on each new track, it differed by −5 dB. The cables are saved with the project. Three things need care. Solo on a new track gives silence today, because it cuts the old track. Removing the old track silences the new ones. And the export by tracks would hold the parts twice (read in the code, not tried).

**The old clip is only switched off.** Symbiosis has no switch for a single clip, but muting its take does the job: the clip plays on silently.

**The parts add up to the original.** The network leaves a remainder that lies 25 to 29 dB below the mix (measured here, twelve pieces). Shared equally among the four parts it costs no quality (7.43 becomes 7.44 dB, and 7.49 becomes 7.50), and the sum is exact. A part that is practically silent should get no share, or a soft copy of the song is heard in it.

**Each part must follow the cuts of its original.** Symbiosis looks for the places where something begins whenever it loads a sound, and the warp mode Beats cuts there. A drum part has other such places than the full mix, and in our test the parts came apart so far that the difference was as loud as the music. The cure is small: a part remembers its original and takes the places of cuts and grains from it. In the copy of the program this took a few lines, and then the sum was exact in Off, Re-pitch, Beats and Tones (−137 dB or better). The project file must keep this link. Texture places its grains by chance, so all four parts need the same chance numbers. The tempo must come from the original too: for one voice part Symbiosis guessed 86 instead of 124.

**Compute only what the clip plays.** Symbiosis keeps whole sounds in memory. Four parts in 32 bits take 92 MB for each minute at 48 kHz, on the disk and in memory: 461 MB for five minutes, but 25 MB for a loop of 16 seconds.

**Results are kept.** The files go where recordings go, so **Collect Sounds** takes them along, and a project opens without the network. A result is found again by the content of the sound, the range, the revision of the weights and the settings. New weights never replace old results.

**Two limits.** There are 16 tracks, returns included, so the program must check for free ones first; other clips of the same track should share the four new ones. And the network works at 48 kHz; converting other rates there and back is not built yet.

## 6. The bass becomes notes first, the drums second

A separated bass is a single line, and a simple pitch tracker can read it. In the full mix the same tracker found less than 1 % of the pitches. From the separated bass, with one decision for each note (measured here, about 600 notes in each row):

| Bass separated by | Kit | Right note | Wrong octave | Not heard |
| --- | --- | --- | --- | --- |
| SubRoFormer | demo | **92.7 %** | 2.2 % | 5.1 % |
| HTDemucs | demo | 85.9 % | 2.2 % | 11.6 % |
| HTDemucs | classic | 76.9 % | 13.6 % | 9.3 % |
| SubRoFormer | classic | 56.8 % | 15.6 % | 24.0 % |

The beginnings and ends of the notes were taken from the true bass. The last row is again the long kick, and the tracker cannot repair it: leaving out the moments of the kick gained less than three points, and three other attempts made it worse.

**We suggest a tracker of our own, of the YIN kind**, which looks for the period of a wave. For electronic bass a researcher preferred this family to a neural tracker ([Araz 2021](https://archives.ismir.net/ismir2021/latebreaking/000016.pdf)). It should decide once for each note, where the pitch line is flattest. Slides become overlapping notes, which Vela 08 plays as a glide. Loudness comes from the part. A preview with a switch for the octave comes first, and nothing is written before the musician agrees. This works on any single line, also without separation, and needs no weights.

**Then the drums, for the drum rack Drum Station.** With kick and snare already separated, simple detection of hits did as well as a trained network; for hats, toms and cymbals it was clearly worse ([paper](https://arxiv.org/html/2608.01093)). Our drum part holds the whole kit, so the first attempt has to sort hits by low, middle and high range. Another system fell from 0.89 to 0.63 (1 is perfect) on a set with electronic drums ([paper](https://arxiv.org/html/2509.24853v1)), so our own drum machines are the right test. Chords need a network; the tiny Basic Pitch, under the Apache licence ([page](https://github.com/spotify/basic-pitch)), would be the first to try.

## 7. The design document has the right structure and the wrong order

The owner wrote a design document before this study. It is not in the repository. These are its main claims:

| What it says | What we found | What follows |
| --- | --- | --- |
| Four parts first; transforms in Zig, only the network outside; compute ahead, and the audio thread never waits | Right, and the most useful part of the document. The trial works this way | Keep |
| SCNet and HTDemucs first, RoFormer later | On our pieces SCNet is weakest, and the HTDemucs weights have no clear licence | SubRoFormer first |
| BS-RoFormer for high quality | The weights of the paper are not public. Those that are came out behind HTDemucs and are slow | Not needed |
| SDR 9.80, 9.00, 9.00 and 7.79 | Quoted correctly, but in another measure than in section 2 (medians of single seconds). The 9.00 of HTDemucs belongs to a fine-tuned version with 800 more songs; without them it is 7.52 ([paper](https://ar5iv.labs.arxiv.org/html/2211.08553)) | Do not choose by this table |
| SCNet needs 48 % of the processor time of HTDemucs | True on the server of the paper ([SCNet](https://ar5iv.labs.arxiv.org/html/2401.13276)). Measured here, it needed more: 255 against 187 ms for each second of music | No reason for SCNet |
| ONNX Runtime first; an engine of our own is a large effort | Neither trial needed ONNX Runtime. The own engine took about 1,200 lines, but runs one network only | Core ML first |
| The parts must add up; share the remainder by the energy of each sample | The idea is right. Weights for single samples add frequencies that are not in the music; the document warns of this itself | Equal shares |
| A Wiener filter afterwards | The authors of Demucs report a clear loss with networks of this kind ([paper](https://arxiv.org/abs/2111.03600)) | Leave it out |
| Find results again by their content | Right. But the folder lies inside one project although others should use it, and one "completed" flag cannot describe half a job | One place for all, a state for each slice |
| Separation with notes goes further than Ableton | Overstated: Ableton names the same use ([blog](https://www.ableton.com/en/blog/live-12-3-is-coming/)) | Our difference is what plays the notes |
| YIN for the bass | Right, but rounding every moment to a semitone gives no usable line | One decision for each note |
| Training on synthetic music alone may carry over badly | Right, even understated (section 8) | Keep the original network beside it |
| A small network for live input | Right direction, but the one it names has no published weights ([paper](https://www.isca-archive.org/interspeech_2025/yang25d_interspeech.pdf)) | Not planned |
| Effects for single parts | Feasible. The document does not mention patents | Section 8 |
| The Zig examples | The formulas are right. `@cImport` is gone in Zig 0.17 ([notes](https://ziglang.org/download/0.17.0/release-notes.html)), and the quality measure rates silence above noise | Do not copy unread |

Its estimates in weeks could not be checked against anything.

## 8. The weights and the patents need a lawyer before a release

This section reports what the texts say. It is no legal advice.

**The weights are free, but the songs behind them are not.** SubRoFormer's authors put their weights under the MIT licence and name commercial use, fine-tuning, conversion, installers and sublicensing. They add that users should check the terms of the training songs themselves ([guide](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md)). Part of these songs is MUSDB18-HQ, which is "for educational purposes only" and not for commercial use without permission ([terms](https://zenodo.org/records/3338373), [page of the collection](https://sigsep.github.io/datasets/musdb.html)); the other 500 are internal and not named. Asked whether the restrictions also apply to commercial use of a finished network, a co-author of the collection answered in October: "yes, they are" ([answer](https://github.com/sigsep/sigsep-mus-db/issues/87#issuecomment-6313958264)). Yet the same group publishes a network trained on it under MIT ([Open-Unmix](https://zenodo.org/records/3370489)). Creative Commons describes the strict reading as the cautious one ([text](https://creativecommons.org/using-cc-licensed-works-for-ai-training-2/)). We found no court decision on such weights.

The question matters because Symbiosis lets everyone use and sell it: under the AGPL when this was written, and under the MIT licence since 31 December 2026. So the suggestion was that the weights should be neither in the repository nor in the app. If the answer is no, it rules out every network in section 2, because all of them learned from MUSDB18-HQ. The only one we found that says it did not is Spleeter ([paper](https://github.com/deezer/spleeter/blob/master/paper.md)), older and far weaker in published tests (not run here). HTDemucs is in a worse place: its author calls the licence of the weights "not clear" and cannot grant one ([page](https://github.com/adefossez/demucs)).

**Four of the six patents below set no condition about time in the claim we read.** They could matter for finished parts too, not only for parts that are computed while the music plays. Google Patents shows all six as active, but calls that an assumption.

| US patent | Holder | What it claims, in short | Tied to time | Function of ours to show the lawyer |
| --- | --- | --- | --- | --- |
| [11,216,244](https://patents.google.com/patent/US11216244B2/en) | Algoriddim | Take the next segment apart while the first one plays; begin with the segment at the chosen start | yes | Playing before the job is done (not planned) |
| [12,361,975](https://patents.google.com/patent/US12361975B1/en) | Moises Systems | Play the parts of some segments while working on their neighbours | yes | The same |
| [12,531,042](https://patents.google.com/patent/US12531042B2/en) | Algoriddim | Three or more tracks from a neural network, two volumes, mixed again and played | no | Steps 1 and 4 |
| [12,640,130](https://patents.google.com/patent/US12640130B2/en) | Algoriddim | An effect on one part under the user's control, none or another on the second | no | Effects on the new tracks |
| [11,462,197](https://patents.google.com/patent/US11462197B2/en) | Algoriddim | Another pitch for one part | no | Pitch of one clip |
| [11,488,568](https://patents.google.com/patent/US11488568B2/en) | Algoriddim | Transport control for one part, such as a loop | no | Launching one clip alone |

European applications of the same family were still open ([example](https://patents.google.com/patent/EP4115629A1/en)). Many programs offer such functions; whether they pay for licences is not public.

**Training of our own comes later, and only as an addition.** Symbiosis can render electronic pieces with exactly known parts, and the licence of SubRoFormer allows fine-tuning. A separator for drum kits gained 6 to 9 dB from such material, though measured on synthetic loops only ([DrumSep v2](https://huggingface.co/gridshiftstudio/drumsep-onnx)). But networks that heard nothing except synthetic music reached about 10 dB on it and only −4 to +2 dB on real songs ([SPDMX](https://arxiv.org/abs/2611.09140)). A fine-tuned SubRoFormer keeps the open question about MUSDB18-HQ.

## 9. Five steps, each useful by itself

| Step | What the musician gets | How it is tested |
| --- | --- | --- |
| **1. Take a clip apart** | Four new clips through the old track's effects | The remainder before it is shared (alarm if louder than about −20 dB, an estimate); each part against a stored reference and against the true part; the sum in every warp mode, also after reopening; start and end at 44.1, 48 and 96 kHz; cancel, undo, save, opening without weights |
| **2. A bass line becomes notes** | A MIDI clip for Vela 08 from the bass part or any single line | Known notes played by our own synthesizers with changing filters, before and after separation: right notes, wrong octaves, beginnings within 10 ms |
| **3. A drum part becomes hits** | A MIDI clip for Drum Station | Known patterns from our own drum machines |
| **4. Switches for the parts inside one clip** | One clip instead of four tracks | No clicks; with all parts on, the original file itself plays |
| **5. Later** | Pieces of the drum kit, guitar and piano, a version tuned to electronic music | Real finished tracks and a blind listening test |

**Since 31 December 2026 the app carries the network**, if it was fetched before the build, against the advice of section 8 to keep the weights out of the app: the owner wants separation to work without a script. The legal questions there are still open. **Steps 2 and 3 exist too**: after taking a clip apart, Starling writes the notes of each stream, with a listening mode for bass lines.

**Step 1 exists since 25 December 2026.** It is called Watershed, and its parts are called *streams* ([how to use it](GUIDE.md#taking-a-sound-apart)). Solo, removing the old track and the export by tracks now follow the cables, so the three problems of section 5 are gone. Very quiet input was a real problem: the network hears little in it. So Watershed first brings every piece to the level of finished music, and the streams back to their own. The rest of section 10 is still open.

The sum of the parts tests the joining and the timing, but not the network: it is exact by design, even if the network fails. Users of Cubase 16 describe parts that sound right together and broken alone ([forum](https://forums.steinberg.net/t/is-the-problem-with-distorted-stems-being-looked-into/1046333)). So each part needs its own check, and a short one can run on every user's Mac before the first job.

Steps 1 and 2 do not depend on each other. If the legal answers take long, step 2 can come out first. Step 4 should wait for the answer about the patents. It is less urgent than it looks, because clips can already automate the mutes of the four tracks. For step 5, a light network with a free licence for guitar and piano is still missing: the one we found takes 1.37 GB ([Mega 53](https://github.com/ZFTurbo/Music-Source-Separation-Training/releases/tag/v1.0.21)).

## 10. What nobody has tested yet

All results come from one Mac, short synthetic pieces and a speaking voice. Missing are finished recordings, singing and a listening test; also a plain M1 (perhaps 1.5 times real time, a guess), Macs with 8 GB or without a fan, and Intel. Mono, a compressed file at 44.1 kHz, a quarter of a second and pure silence went through the trial without trouble, but nobody measured the quality there. Open are very quiet input, and whether macOS shows every picture of the window in time while the GPU is busy. So are finding the beginnings of notes, and hits from the drum part. Cables into the old track and parts that follow their original were only tried in a copy of the program, calculated without its window and without a sound card. We did not look for patents on finding notes.

## 11. Rejected, not adopted: Stem Fission

**Not adopted. SubRoFormer stays.** Meta's [Stem Fission](https://github.com/facebookresearch/stem-fission) puts code and weights under the MIT licence ([weights](https://huggingface.co/facebook/stem-fission)). Its small model, v1-Small, was tried on 31 December 2026 on the M3 Pro, at its "medium" quality, through PyTorch on the GPU. It was never converted to Core ML. The large model was not tried.

The pieces were new, as those of section 2 are gone: six of 12 seconds (acid, house, techno, synthwave, jungle, dub), made from the demo song of Symbiosis, with a computer voice speaking two phrases. SubRoFormer was the package of section 3, run by Watershed through Core ML, on the same mixes. It reached 7.30 dB here, against 7.49 in section 2, so compare only within this table.

| SDR in dB (measured here) | Drums | Bass | Rest | Voice | Mean |
| --- | --- | --- | --- | --- | --- |
| SubRoFormer | 7.1 | **5.4** | 2.6 | 14.1 | 7.30 |
| Stem Fission v1-Small | **9.6** | 3.6 | 4.0 | 14.3 | 7.86 |

- **The bass is the reason.** On the dub and the house piece it was as good as lost (0.0 and 0.1 dB, against 7.3 and 4.5). The house piece was also worse in drums and in the rest.
- **The lead is small.** 0.6 dB on average is below what people preferred in listening tests (section 2). The lead on drums, 2.5 dB, is larger and might be heard.
- **It is heavy.** 1.7 GB of weights against 217 MB. In FP16 one piece took 7 to 8 seconds with 7 GB of GPU memory, about 1.5 to 1.8 times real time. In the usual FP32 it took two to five minutes with 15 GB, apparently short of memory.
- **What the numbers rest on.** Speed in FP16 was measured on the house piece only, where the scores were the same as in FP32 to the tenth of a decibel. The scores of the table come from the FP32 run of all six.

Nobody listened to the results, and no real song or singing was tried. The weights, pieces and results of this run were deleted afterwards. A new look would make sense with a form for Core ML, or for the drums alone.

## Conclusion

The most lasting result may be the test, not the network. By published values SCNet XL IHF and BS-RoFormer stand before HTDemucs; on music of the kind that Symbiosis makes they fall behind it. Because Symbiosis can export the true parts of its own songs, it can judge every new network by its own music. The weights we suggest are not four months old, and better ones will come. With one narrow door in the code and this test beside it, a better network, or one with a clearer licence, becomes an exchange instead of a rebuild.
