# Timing and live monitoring in Symbiosis

Open **Settings → Audio → Latency**. On macOS, **⌘,** opens Settings. Click **Latency** again to return to device routing.

![Live monitoring in a simulated session](../Preview/PDC.png)

Here a limiter adds 287 frames to one branch. Live removes 287 frames of waiting from the selected synth feed, saving 5.98 ms at 48 kHz. The simulated session has no hardware output attached, so the interface contribution reads zero.

## A quick monitor check

1. Start in **Studio**. Play a backing track through a lookahead limiter. Route a separate input track straight to the master.
2. Find the input track among the master feeds at the top. Check **Wait**. This is how many frames the track waits at the final sum. If it reads zero, switching modes will save nothing on that route.
3. Click **Select** on that feed, then **Live**. Check **Saved** and the estimate at the top. At 48 kHz, saving 240 frames removes 5 ms of waiting.
4. Click **Budget** to cycle through 5, 10 and 20 ms. The warning compares the estimate to your target. It leaves the signal path and every effect enabled.
5. Return to **Studio** for mixing. Click the selected feed again to clear the selection.

**Use a dedicated feed.** Live advances everything coming from the selected module into the main sum, including recorded clips or a whole group. Parallel returns elsewhere in the rack retain their timing, so mixing those returns with the advanced signal can change the tone. With a shared master effects chain there may be no final wait to remove. Choose a smaller device buffer or reduce upstream lookahead if necessary.

The choice belongs to this running engine. It is absent from the saved song. A private offline bounce uses Studio compensation. Real-time capture hears the running mix, including Live timing.

## Read the table

The master estimate uses the longest path. With a feed selected the estimate uses that path through the master. Both include the output delay reported by the active interface when available. Input device latency, converters and external gear are excluded. Treat this as an estimate of part of the monitoring path. A loopback measurement is needed for round-trip latency.

| Column | Meaning in frames |
| --- | --- |
| Arrive | Timing at the input before this join adds waiting |
| Wait | Compensation applied on this connection |
| Device | Destination processing latency including any feedback block |
| Worker | Isolated plug-in buffering, counted separately from Device |
| Thru | Cumulative time through this destination on the displayed path |
| Saved | Final alignment wait removed in Live |

Read one row at a time. Adding cumulative values from successive rows counts the same delay repeatedly. The table describes the latest successfully published plan. It can lead the sound by a block or by the duration of a transition. A failed publication leaves the previous plan available. Feedback and tape routing have their own timing rules. The table describes the compiled scheduling values for those rows.

## Implementation and limits

- The [transport](../../src/rack/transport.zig) records tempo, ramp, loop offset, cycle bounds and meter changes in a 512-segment history. The [compiler](../../src/rack/patch.zig) sorts distinct positive arrivals. The renderer splits blocks when a past boundary reaches a delayed input. Arrangement automation and the plug-in clock follow that input. Plug-in preroll stays at zero before song start. Seeking resets the history.
- A compensation change uses two read positions and a 64-frame linear crossfade in a single pass. The plan reserves 2,048 frames of history plus a processing block per active line. Selected zero-delay audio connections at adjustable joins share a 16 MiB spare-history budget. A larger change may need to warm up before the fade. Rapid changes can use the last audible sample to smooth the transition. A plug-in that resets its own delay can still produce a discontinuity.
- [Offline bounces](../../src/app/bounce.zig) on macOS can dispatch adjacent independent pairs of delay, limiter and Polyfusion 2010, 2012, 2020 and 2030 modules. Each job has private input scratch. The jobs finish before downstream summation in cable order. Feedback, hosted plug-ins, drum pads and voice-demand traversal stay serial. Live playback never enters this dispatch path. Small workloads may cost more to schedule than they save.
- [Host tests](../../src/rack/plugin/tests.zig) exercise a 71-frame delay crossing frame 24,000 at 48 kHz. The new beat or tempo must reach the effect at 24,071. [Rack tests](../../src/rack/late_tests.zig) cover retiming, mode selection, offline isolation and byte comparison with serial DSP. [Preferences tests](../../src/app/ui/preferences_tests.zig) use the on-screen hit targets.

For the original failure cases see the [pre-change review](PDC-review.md). Before extending parallelism to live playback, measure worst-case callback times and underruns under load on target machines. Before relying on reported latency for recording, check an actual interface loopback and third-party plug-ins with changing lookahead.

## Reproduce the offline comparison

**Parallel Bounce (Beta)** in the macOS Latency panel opts the next offline exports into the paired scheduler until switched off or the engine is replaced. Serial is the default. The setting has no effect on the live callback. A graph with no supported adjacent pairs stays serial.

From the Symbiosis repository run the following command without opening an audio device.

```sh
CL1/Tools/zig build bench-graph -- mode=pdc blocks=10000
```

The benchmark feeds a seeded noise generator into two low-pass filters. A limiter delays one branch by 71 frames. The other branch waits at the master. The benchmark checks that the output is audible and finite, compares the output hashes and reports render-only durations. The separate rack regression compares every byte.

On the development Mac at 48 kHz with 64-frame blocks, one ReleaseSafe run produced the following results while a build was running.

| Scheduler | Median | 99th percentile | Maximum |
| --- | ---: | ---: | ---: |
| Serial | 55.04 µs | 62.25 µs | 141.25 µs |
| Paired | 63.46 µs | 70.96 µs | 186.71 µs |

Three more 5,000-block runs gave median times of 55.0–55.6 µs serial and 63.2–63.4 µs paired. With the opt-in switch in place, four 10,000-block repeats measured 55.0–56.5 µs serial and 57.5–63.0 µs paired. The output hashes matched in every comparison. For this small patch the scheduling overhead outweighed the benefit. These numbers cover one graph and exclude hardware I/O. Keep the serial default until a larger workload shows a repeatable benefit.
