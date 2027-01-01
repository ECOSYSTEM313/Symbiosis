# Performance and workflow next to other DAWs

A review of 1 January 2027: what slows Symbiosis down in large songs, what it lacks next to Live, Bitwig, Logic, Cubase, Studio One and REAPER, and what to build first. Our side was measured or read in the code. The other programs were not run. What they do is taken from their manuals, reviews and forums, linked below.

## Priorities and progress

| | What | Why | Size |
| --- | --- | --- | --- |
| 1 | [Show the load of each track and device](#1-show-the-load-of-each-track-and-device) | **Implemented.** [LOAD](Load.md) identifies expensive devices during playback | Small to medium |
| 2 | [Let silent effects sleep](#2-let-silent-effects-sleep) | In playback, effects that have nothing to do cost the full price | Medium |
| 3 | [Play live on several cores](#3-play-live-on-several-cores) | The biggest gain, and the biggest job | Large |
| 4 | [Favourites in the browser](#4-favourites-in-the-browser) | The browser has hundreds of entries and no way to keep a short list | Small |
| 5 | [Shortcuts that can be changed](#5-shortcuts-that-can-be-changed) | They are fixed in the code today | Medium |
| 6 | [An edge drag that ripples, and linked timeline blocks](#6-two-steps-on-the-timeline) | Already first and second in [clip editing](CLIP_EDITING.md#what-to-build-next-by-value-for-the-effort) | Medium each |
| 7 | [Play long sounds from disk](#7-play-long-sounds-from-disk) | Every sound is held in memory whole | Large |

Next, verify sleep and wake behavior per effect. Use LOAD to choose a representative song and the overall audio meter to compare callback cost before and after each change.

## Measured

On an M3 Pro, ReleaseSafe, 48 kHz. A block of 512 frames has 10.67 ms.

| What | Result | Verdict |
| --- | --- | --- |
| Drawing a page through Metal | 0.1 to 0.4 ms for the shape list | Fine |
| Opening a song with 12,800 blocks | 0.35 to 0.42 s | Fine |
| One undo step, 128 tracks and 2,048 clips | 13.4 ms before, 2.0 ms now | Fixed in this review |
| Undo itself, same song | 20 ms before, 4.2 ms now | Fixed in this review |
| Drawing the timeline, same song | 4.0 ms before, 0.3 ms now | Fixed in this review |
| Playing 128 tracks | 6.3 to 7 ms of 10.67 | Little room left, on one core |
| 64 audio tracks and 64 synths, 128 frames | [every block late](Optimization.md#reference-run-on-apple-m3-pro) | The limit that 3 is about |

## 1. Show the load of each track and device

The [Audio panel](GUIDE.md#audio-interfaces) shows the load of the whole engine, not where it comes from. Live has a [meter for each track](https://www.ableton.com/en/live-manual/12/computer-audio-resources-and-strategies/), and REAPER's performance meter [lists the tracks one by one](https://www.musicradar.com/tuition/tech/how-to-free-up-cpu-power-in-your-daw-617723).

**Implemented in `5e16d61`.** Turn on [LOAD](Load.md) beside **SETTINGS**. Track bars and device percentages estimate processing time from one in sixteen internal blocks. The **DEVICES** card names the heaviest device and offers **FREEZE** on eligible tracks. A feedback path uses one rotating frame per sampled block, so its estimate is less precise.

## 2. Let silent effects sleep

The rack rests when the song is stopped and silent. While it plays, an effect on a track with nothing to play works as hard as one in use.

A trial gave every effect a burst, 15 seconds of silence and a second burst. An effect was put to sleep after its input and output had been silent for five seconds.

| | Effects | |
| --- | ---: | --- |
| The same after waking, to within -100 dB | 61 | Together 4.4 ms a block awake, 1.3 ms asleep |
| Different after waking | 46 | Mostly choruses, modulated reverbs, phasers and grains, whose movement stood still meanwhile |
| Never slept in the trial | 18 | Some make noise of their own, such as the two amp suites. The others need a closer look |

Fossil went from 0.50 to 0.02 ms and the tube amp from 0.34 to 0.02 ms. Six tests ran side by side, so read the times as rough. The gain depends on how many tracks are silent at once, and a song in which everything plays gains nothing.

Others do this too, and it goes wrong when it is done for everything. Cubase can [suspend VST3 plug-ins](https://www.steinberg.help/r/plug-in-related-performance-issues-and-crashes), and Steinberg's help names it as a setting to turn off when plug-ins misbehave. Studio One has [Plug-in Nap](https://www.soundonsound.com/techniques/studio-one-54-plug-nap-real-time-chord-detection) for effects, with a moon that shows which ones sleep.

**To build:** a list of effects that may sleep, starting with the 61. An effect gets on it only through a test that compares it after waking with one that never slept. For the 46, let the slow movement run on during sleep, one effect at a time. Plug-ins from others stay awake at first. A silence longer than five seconds inside an effect, such as a very long delay, needs its own hold time.

## 3. Play live on several cores

The live engine does all of its work on one core. Only export uses a second one. Live spreads tracks [over the performance cores](https://help.ableton.com/hc/en-us/articles/209067649), and REAPER works [slightly ahead of time](https://www.soundonsound.com/techniques/running-multiple-plug-ins) on tracks that nobody is playing by hand.

**To build:** tracks that only play clips are worked out one block ahead by helpers. Tracks that are armed, monitored or played stay on the audio thread, without added delay. If a helper is late, the audio thread does the work itself. This is the decision in [Realtime scheduling](Realtime_Scheduling.md), which has a tested prototype outside the app. What is hard is everything that changes within that block: a clip that is launched, a knob that is turned, a cable between two tracks.

## 4. Favourites in the browser

The browser has folders and a search that knows the usual words, but nothing remembers what you reach for. Live has [Collections](https://help.ableton.com/hc/articles/360000268570) and [tags of your own](https://help.ableton.com/hc/articles/11425042663708).

**To build:** a star on every device, patch and sound, and a folder **Favourites** at the top, with the last used ones below it. It is saved on the computer, not in the song.

## 5. Shortcuts that can be changed

Live's shortcuts are [fixed as well](https://forum.ableton.com/viewtopic.php?p=1837301), and its users ask for what Logic and REAPER offer. So this would put us ahead of Live.

**To build:** one table of commands that the menus, the keyboard and the ⌘P finder share. Then a page in Settings that searches it, records a new key and warns when it is taken. The table comes first, and is useful without the page.

## 6. Two steps on the timeline

- **Ripple by edge drag.** The ripple commands exist. Dragging the edge of a block leaves its neighbours where they are.
- **Linked blocks.** Clips in the grid can be linked. Blocks on the timeline cannot, so a changed chorus has to be changed everywhere. Bitwig Studio 6 added [clip aliases](https://www.soundonsound.com/reviews/bitwig-studio-6) for this.

## 7. Play long sounds from disk

A minute of stereo takes 23 MB of memory, and a file or recording ends after twelve minutes. Ten stems of ten minutes take 2.3 GB. A whole concert cannot be recorded in one go.

**To build:** keep the beginning of each sound and the places around the play heads in memory, and read the rest ahead. Short sounds stay as they are. [Playback plan](PLAYBACK_PLAN.md) has this as a work package. The sampling keyboard E1 would use the same reader for large instruments.

## Where nothing is missing

Clip grid and timeline with capture, take lanes and comping, follow actions, warping, groups, VCAs, mix scenes, freezing, stem separation, audio to notes, plug-in hosting in three formats, versions and recovery are built. The details are in [feature completeness](DAW_FEATURE_COMPLETENESS.md) and [clip editing](CLIP_EDITING.md).

## Not checked

- The load on Intel and on other Apple chips, and real songs by other people.
- How the other programs perform with the same song. Nothing here says that one is faster.
- Sleep for instruments. The trial covers effects only.
