# Symbiosis plug-in delay compensation review

**Historical review.** The measurements below precede the changes. See [current behavior and limits](PDC.md).

**Recommendation.** Keep the existing graph compiler. Fix delayed transport and latency transitions before adding a live policy or parallel rendering. This review leaves the production PDC code unchanged.

## Reproduced failures

At 48 kHz, the test graph ran a source through a 71-frame limiter, an instrumented test effect and the master. Each callback had 64 frames. The built-in AU, CLAP and VST3 test effects all returned the values below. These tests measure host behavior with test doubles. They do not measure external hardware or commercial plug-ins.

### 1. The loop offset changes before the delayed audio wraps

At 120 BPM, loop ticks 0–960. The timeline wraps at frame 24,000. The effect receives that boundary at 24,071.

| Frame at block start | Expected local beat | Reported beat in all three formats |
|---|---:|---:|
| 23,936 | 0.9943750 | 0.9943750 |
| 24,000 | 0.9970417 | 0 |
| 24,064 | 0.9997083 | 0 |
| 24,128 | 0.0023750 | 0.0023750 |

[Transport](../../src/rack/transport.zig#L290) advances the loop offset. [Node dispatch](../../src/rack/patch.zig#L718) restores historical position, tempo, increment and slope while retaining the current shift and leap. The diagnostic measured 957.16 ticks minus 960 at frame 24,000. [Host dispatch](../../src/rack/plugin.zig#L1288) clamps the resulting negative beat to zero. A tempo-synced effect can restart early even though the parallel samples line up.

### 2. A tempo change inside the delayed block arrives late

Without looping, change 120 to 60 BPM at tick 960. The node needs seven samples at 120 BPM starting at frame 24,064, then 57 samples at 60. All three hosts supplied 120 for that whole block. The first 60 BPM report came at 24,128, **57 frames late**. This concerns the reported tempo during the crossing. Subsequent beat positions recover.

**First upgrade.** Extend [tempo history](../../src/rack/tempo.zig#L192) with the local timeline offset and discontinuities. Resolve meter and bar from the delayed timeline position. Split processing where delayed boundaries land or deliver exact in-block timing events where supported. Keep continuous hardware counters monotonic. Test delays of 0, 1, 63, 64, 71 and 1,000 frames with loops starting at zero and elsewhere, tempo steps, ramps, jumps and odd meters. Check that event offsets are rebased exactly once.

### 3. Increasing lookahead can insert silence

The [existing retiming test](../../src/rack/late_tests.zig#L392) passes because it explicitly skips unavailable history. Measuring those samples during its 71 → 287 frame transition revealed **152 consecutive silent stereo frames** on the compensated branch, about 3.17 ms. The first reference sample had magnitude 0.0942 on the left. Other branches could mask this in a full mix.

[Ring capacity](../../src/rack/patch.zig#L359) was 71 + 64 = 135 frames. [Transfer](../../src/rack/patch.zig#L557) can preserve only those 135. The new read needs 287. The deficit is 152. A resized ring also copies history during audio-thread plan entry. The cost grows with delay, voice count and affected routes. No callback deadline miss was measured.

**Second upgrade.** Budget history storage before playback. Warm new reads while the old path is valid. Transition the affected taps together, with one execution of each stateful node per interval. Where advance history is unavailable, define a deferred or faded transition explicitly. A causal engine cannot recover missing past samples. Check continuous tones for dropouts and discontinuities, then verify impulse alignment after the transition. Include 0 → 2,048 → 0, bypass, rapid reports and plan replacement.

## What already works

- [Graph compilation](../../src/rack/patch.zig#L1056) computes the latest input arrival per group. Earlier audio and CV routes receive the difference in delay. The same path covers audio sidechain ports. Feedback groups preserve causal edges and account for an extra block for plug-ins inside loops. Replacing this with a plain cycle-rejecting sort would remove supported patches.
- [Plan publication](../../src/rack/engine.zig#L239) compiles on the control thread. Atomic exchange stages a plan. The renderer [enters it](../../src/rack/engine.zig#L587) and acknowledges its serial before old plans are collected. Equal-length compatible delay rings transfer by swapping storage. Keep a single advancing state per instrument, plug-in, delay and envelope.
- [Tempo history](../../src/rack/tempo.zig#L192) already evaluates prior positions on tempo ramps. The existing map defines slope against musical position. A quadratic time-based ramp from the notes would change the sound of existing projects.
- [Recording](../../src/app/recorder.zig#L173) and [outlet capture](../../src/rack/outlet.zig#L149) already track path offsets. Verify these independently from monitoring when changing latency policy. Applying a second master offset indiscriminately would move recorded material.
- [Plug-in reporting](../../src/rack/plugin.zig#L462) includes worker delay. [Isolated monitoring](../../src/rack/plugin/live.zig#L21) adds its own buffering. Include that cost in any live estimate.

## Additional findings from source inspection

| Area | Observation | Recommended acceptance test |
|---|---|---|
| Meter and transport | [VST3](../../src/rack/plugin/vst3.zig#L451) and [CLAP](../../src/rack/plugin/clap.zig#L461) use four-beat bar math. [AU](../../src/rack/plugin/unit.zig#L461) returns 4/4, zero next-beat offset and inactive cycling. The engine has a [meter map](../../src/rack/meter.zig). | Compare beat, bar, meter and loop state in 3/4 and 7/8 against the timeline, including changes under delay. |
| Preroll and ramps | [Plug-in dispatch](../../src/rack/plugin.zig#L1286) clamps negative beats and seconds. CLAP leaves tempo increment at zero. [Worker packets](../../src/rack/plugin/worker.zig#L175) carry limited context. | Preserve signed internal time. Test format-specific preroll handling, ramp endpoints, continuous device counters and isolated hosts. |
| Automation and CV | [Clip automation](../../src/rack/patch.zig#L523) evaluates at the last frame of a compensated slice. [Parameter CV](../../src/rack/patch.zig#L309) samples the first. Native signal jacks can carry per-sample values. | Compare the same hard parameter edge through each route at block lengths 1, 17, 64 and 512. Determine the intended resolution before promising sample accuracy. |
| MIDI into effects | [Waiting rules](../../src/rack/patch.zig#L1116) exclude notes. [Note inputs](../../src/rack/patch.zig#L694) pass the event list directly. Source notes and external hardware have separate scheduling logic. | Feed one delayed audio impulse and one simultaneous MIDI trigger into an effect. Specify whether the event follows input audio or the live player. Avoid delaying every note globally. |
| Error handling | [Latency reports](../../src/rack/plugin/common.zig#L87) outside 0–2 seconds map to zero. [Republishing](../../src/app/session.zig#L2043) silently catches compile failure. | Retain the last usable plan and expose the affected device, old/new delay and failure to the user. Exercise invalid reports, exhausted memory and rapid changes. |

## Decisions on the supplied prototypes

1. Preserve the present Studio alignment as the default. A Live option needs a path budget including interface and worker buffering. Keep playback and export aligned. Treat monitoring as a separate destination where paths meet. A live flag propagated into a shared bus could bypass processing on unrelated playback. Show the affected route and ask for a user choice before bypassing effects.
2. Retain [the existing serial render](../../src/rack/patch.zig#L393) as the reference oracle. The proposed worker barrier waits indefinitely for a descheduled worker. The remaining-job counter can reach zero while a worker still holds an old slice and is about to claim another index. Resetting that index for a new wave risks a stale claim. Require generation-owned work, private scratch, deterministic reductions and measured worst-case callback times before enabling parallelism.
3. For graph edits, never tick both full graphs through the same mutable plug-in. Avoid reading a previous block as a substitute for a missing topological dependency. It silently adds a buffer of delay. Keep the current feedback semantics.
4. Add a route inspector showing upstream, device, worker, alignment and total frames at the current rate. Report stale plans and latency changes. Use local test traces only.

## Verification scope

The focused timing run passed 30 tests including 14 delay tests, seven tempo tests, plug-in timing, automation and two incidental controls. A separate rack run passed 43 tests. The runs overlap. The measurement probes below log observed behavior and do not assert ideal behavior. Test code ran in a disposable source copy. The complete project suite, hardware loopback, isolated process timing and a third-party plug-in matrix remain unverified.

### Reproduction

In a disposable copy of Symbiosis, apply the following diagnostic diff and run the application tests with `CL1/Tools/zig build test-app -Doptimize=Debug`. Select the tests named `PDC diagnostic` and `a sound that waits for longer or shorter than before goes on with what it has` if filtering locally. Inspect FORMAT and GAP in the test runner output.

```diff
--- a/src/rack/late_tests.zig
+++ b/src/rack/late_tests.zig
@@ -423,6 +423,14 @@
         r.render(&buf);
         // A block more than it waited is all that is still known.
         const missing = if (before == 0) wait else wait -| (before + sig.block);
+        if (before == 71 and wait == 287) {
+            var zeros: usize = 0;
+            for (buf) |sample| {
+                if (@reduce(.Max, @abs(sample)) > 0.0000001) break;
+                zeros += 1;
+            }
+            std.debug.print("GAP silence={d} expectedSourceLevel={d}\n", .{ zeros, @abs(want[at - wait][0]) });
+        }
         for (buf[missing..], at + missing..) |x, i| if (i >= wait) {
             errdefer std.debug.print("from {d} to {d}, frame {d}\n", .{ before, wait, i - at });
             try expect(@reduce(.Max, @abs(x - want[i - wait])) < 0.0000001);
--- a/src/rack/plugin/tests.zig
+++ b/src/rack/plugin/tests.zig
@@ -2112,3 +2112,30 @@
     try equal(.effect, list[0].sort);
     try same("bare.one", list[0].id.clap.text());
 }
+test "PDC diagnostic" {
+    for (formats) |f| for ([_]bool{ true, false }) |wrap| {
+        try fake.reset();
+        var e = Engine{ .alloc = alloc, .rate = 48000 };
+        defer e.deinit();
+        var patch = Patch{ .alloc = alloc, .rate = 48000 };
+        defer patch.deinit();
+        const source = try patch.add(.delay);
+        const lim = try patch.add(.limiter);
+        const plugin = try patch.add(.plugin);
+        const out = try patch.add(.out);
+        try plugin.state.plugin.load(plugin, &fake.entry(f, .effect));
+        try patch.connect(source, 0, lim, 0);
+        try patch.connect(lim, 0, plugin, 0);
+        try patch.connect(plugin, 0, out, 0);
+        e.tempo.store(120, .monotonic);
+        if (wrap) e.loop.store(@bitCast(Engine.Loop{ .from = 0, .to = 960 }), .release) else try e.chart(&.{.{ .at = 960, .bpm = 60 }});
+        try e.publish(&patch);
+        e.playing.store(true, .release);
+        var buf: [64]Pair = undefined;
+        for (0..378) |j| {
+            e.render(&buf);
+            if (j >= 374) std.debug.print("FORMAT {t} loop={} frame={d} latency={d} beat={d:.7} bpm={d}\n", .{ f, wrap, j * 64, e.behind(), fake.body(0).beat, fake.body(0).tempo });
+        }
+        try fair(fake.body(0));
+    };
+}
```
