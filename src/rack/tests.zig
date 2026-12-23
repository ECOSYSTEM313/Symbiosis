const std = @import("std");
const chrono = @import("clip");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const Module = @import("module.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Session = @import("../app/session.zig");
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const reference = @embedFile("techno");

const Rig = struct {
    engine: Engine,
    patch: Patch,
    fn init(rate: f32) Rig {
        return .{ .engine = .{ .alloc = alloc, .rate = rate }, .patch = .{ .alloc = alloc, .rate = rate } };
    }
    fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
};
/// Sends one full-scale sample through a patch, using a delay's own line.
fn click(m: *Module) void {
    const d = &m.state.delay;
    d.line[d.line.len - 1] = sig.both(1);
}

test "signal crosses a chain in the same frame, whatever order it was built in" {
    var r = Rig.init(1000);
    defer r.deinit();
    const out = try r.patch.add(.out);
    const amp = try r.patch.add(.amp);
    const mix = try r.patch.add(.mix);
    const source = try r.patch.add(.delay);
    for ([_]*Module{ amp, mix, out }) |m| m.set(0, 100);
    amp.set(1, 0);
    source.set(0, 1);
    try r.patch.connect(amp, 0, out, 0);
    try r.patch.connect(mix, 0, amp, 0);
    try r.patch.connect(source, 0, mix, 0);
    try r.engine.publish(&r.patch);
    click(source);
    var buf: [100]Pair = undefined;
    r.engine.render(&buf);
    for (buf, 0..) |x, i| try equal(@as(f32, if (i == 0) 1 else 0), x[0]);
}

test "a feedback loop repeats every delay plus one sample, at any buffer size" {
    for ([_]usize{ 1, 7, 64, 100, 512 }) |size| {
        var r = Rig.init(1000);
        defer r.deinit();
        const source = try r.patch.add(.delay);
        const mix = try r.patch.add(.mix);
        const delay = try r.patch.add(.delay);
        const out = try r.patch.add(.out);
        source.set(0, 1);
        delay.set(0, 90);
        mix.set(3, 50);
        out.set(0, 100);
        try r.patch.connect(delay, 0, mix, 3);
        try r.patch.connect(source, 0, mix, 0);
        try r.patch.connect(mix, 0, delay, 0);
        try r.patch.connect(mix, 0, out, 0);
        try r.engine.publish(&r.patch);
        click(source);
        var buf: [600]Pair = undefined;
        var i: usize = 0;
        while (i < buf.len) : (i += size) r.engine.render(buf[i..@min(buf.len, i + size)]);
        for (buf, 0..) |x, k| {
            const want: f32 = if (k % 91 == 0) std.math.pow(f32, 0.5, @floatFromInt(k / 91)) else 0;
            try std.testing.expectApproxEqAbs(want, x[0], 0.000001);
        }
    }
}

test "cables only join ports that fit, and a removed module takes its cables along" {
    var r = Rig.init(48000);
    defer r.deinit();
    const clip = try r.patch.add(.track);
    const grain = try r.patch.add(.grain);
    const amp = try r.patch.add(.amp);
    try std.testing.expectError(error.TypeMismatch, r.patch.connect(clip, 0, amp, 0));
    try std.testing.expectError(error.TypeMismatch, r.patch.connect(grain, 0, grain, 0));
    try std.testing.expectError(error.NoSuchPort, r.patch.connect(clip, 9, grain, 0));
    try r.patch.connect(clip, 0, grain, 0);
    try std.testing.expectError(error.AlreadyConnected, r.patch.connect(clip, 0, grain, 0));
    try r.patch.connect(clip, Track.phase, grain, 1);
    try r.patch.connect(grain, 0, amp, 0);
    try r.engine.publish(&r.patch);
    r.patch.remove(grain.id);
    try equal(0, r.patch.cables.items.len);
    // The old plan still plays the removed module until the next block.
    var buf: [256]Pair = undefined;
    r.engine.render(&buf);
    try r.engine.publish(&r.patch);
    r.engine.render(&buf);
    r.engine.collect();
    try equal(1, r.engine.plans.items.len);
}

const Heard = struct { start: i64, lane: u8, pitch: u8, velocity: u8, end: i64 };
fn before(_: void, a: Heard, b: Heard) bool {
    inline for (.{ "start", "lane", "pitch" }) |f| if (@field(a, f) != @field(b, f)) return @field(a, f) < @field(b, f);
    return false;
}
/// Follows what leaves the jacks of a track, in frames.
const Listener = struct {
    open: [4][128]?Heard = @splat(@splat(null)),
    notes: std.ArrayList(Heard) = .empty,
    fn deinit(l: *Listener) void {
        l.notes.deinit(alloc);
    }
    fn hear(l: *Listener, m: *const Module, at: usize, frames: usize) !void {
        var total: usize = 0;
        for (m.out[Track.first_lane..][0..4], 0..) |*o, lane| {
            var previous: usize = 0;
            total += o.notes.count;
            for (o.notes.slice()) |e| {
                try expect(e.frame >= previous and e.frame < frames and e.lane == lane);
                previous = e.frame;
                const slot = &l.open[lane][e.pitch];
                const now: i64 = @intCast(at + e.frame);
                if (e.on) {
                    try expect(slot.* == null);
                    slot.* = .{ .start = now, .lane = @intCast(lane), .pitch = e.pitch, .velocity = e.velocity, .end = 0 };
                } else {
                    var h = slot.*.?;
                    h.end = now;
                    slot.* = null;
                    try l.notes.append(alloc, h);
                }
            }
        }
        // The first jack carries the same as all the others together.
        try equal(total, m.out[Track.all].notes.count);
    }
    fn end(l: *Listener) ![]Heard {
        for (l.open) |lane| for (lane) |slot| try expect(slot == null);
        std.mem.sort(Heard, l.notes.items, {}, before);
        return l.notes.items;
    }
};
/// Plays a clip from the start. Stopping releases everything.
fn play(c: *const Track.Clip, sizes: []const usize, frames: usize, increment: f64, l: *Listener) !void {
    const m = try Module.create(alloc, .track, 1, 48000);
    defer m.release();
    const t = m.state.track;
    t.queued.store(c.id, .release);
    t.exchange.publish(c);
    var at: usize = 0;
    var i: usize = 0;
    while (at < frames + 1) : (i += 1) {
        const n = @min(sizes[i % sizes.len], frames - @min(frames, at));
        const last = n == 0;
        t.process(&m.out, &.{ .rate = 48000, .tempo = 120, .playing = !last, .jump = at == 0, .position = @as(f64, @floatFromInt(at)) * increment, .increment = increment, .frames = @max(1, n) });
        try l.hear(m, at, @max(1, n));
        at += @max(1, n);
    }
}

test "a clip plays exactly the notes that the original sequencer exports" {
    const d = try alloc.create(Track.Clip);
    defer alloc.destroy(d);
    d.* = .styled(.techno, 8222);
    var l = Listener{};
    defer l.deinit();
    // One frame is one tick, so frames can be compared with the file.
    const total: usize = @intCast(2 * @as(i64, d.settings.steps()) * 240);
    try play(d, &.{ 64, 1, 13, 40 }, total, 1, &l);
    const heard = try l.end();
    var lines = std.mem.tokenizeScalar(u8, reference, '\n');
    var i: usize = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        var want: [5]i64 = undefined;
        for (&want) |*w| w.* = try std.fmt.parseInt(i64, words.next().?, 10);
        try expect(i < heard.len);
        const h = heard[i];
        try equal(want, [5]i64{ h.start, h.lane, h.pitch, h.velocity, h.end });
        i += 1;
    }
    try expect(i > 100);
    try equal(i, heard.len);
}

test "every style keeps its timing at any buffer size and leaves no note hanging" {
    const d = try alloc.create(Track.Clip);
    defer alloc.destroy(d);
    for (std.enums.values(chrono.Flavor.Id)) |id| {
        d.* = .styled(id, 4711);
        var a = Listener{};
        defer a.deinit();
        var b = Listener{};
        defer b.deinit();
        // 138 BPM at 44.1 kHz. A tick is about 20 frames.
        const increment = 138.0 * 960 / (60.0 * 44100.0);
        try play(d, &.{64}, 400000, increment, &a);
        try play(d, &.{ 1, 63, 17, 5 }, 400000, increment, &b);
        try expect((try a.end()).len > 20);
        try std.testing.expectEqualSlices(Heard, a.notes.items, try b.end());
    }
}

fn energy(buf: []const Pair) f32 {
    var sum: f32 = 0;
    for (buf) |x| sum += @reduce(.Add, x * x);
    return sum;
}
fn first(s: *const Session, kind: Module.Kind) *Module {
    for (s.patch.modules.items) |m| if (m.kind == kind) return m;
    unreachable;
}
test "the first track sounds, stays in range, echoes, and falls silent after Stop" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const buf = try alloc.alloc(Pair, 48000);
    defer alloc.free(buf);
    s.engine.render(buf);
    try equal(0, energy(buf));
    s.toggle();
    for (0..4) |_| {
        s.engine.render(buf);
        try expect(energy(buf) > 1);
        for (buf) |x| try expect(@reduce(.Max, @abs(x)) <= 1);
    }
    s.toggle();
    for (0..12) |_| {
        s.engine.render(buf);
        if (energy(buf) < 0.001) break;
    } else return error.NeverSilent;
    // The window may stop drawing.
    try expect(!s.busy());
}

test "a cable moves Grain's playhead" {
    var results: [2]f32 = undefined;
    for (&results, 0..) |*result, wired| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        if (wired == 1) try s.patch.connect(s.track, Track.phase, first(s, .grain), 1);
        try s.engine.publish(&s.patch);
        s.toggle();
        const buf = try alloc.alloc(Pair, 96000);
        defer alloc.free(buf);
        s.engine.render(buf);
        result.* = energy(buf);
    }
    try expect(results[0] != results[1]);
}

test "a full patch with nuance renders on the small stack of an audio thread" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const pattern = &s.slot().clip.pattern;
    for (pattern.nuance[0..4]) |*n| n.edit(.{ .set = .{ .tool = .groove, .value = 60 } });
    try expect(pattern.nuance[0].active());
    s.commit();
    s.toggle();
    const run = struct {
        fn f(e: *Engine, sum: *f32) void {
            var buf: [512]Pair = undefined;
            for (0..400) |_| {
                e.render(&buf);
                sum.* += energy(&buf);
            }
        }
    }.f;
    var sum: f32 = 0;
    const t = try std.Thread.spawn(.{ .stack_size = 256 * 1024 }, run, .{ &s.engine, &sum });
    t.join();
    try expect(sum > 1);
}

test "patch and clip edits during playback never disturb the audio thread" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.toggle();
    var stop = std.atomic.Value(bool).init(false);
    var bad = std.atomic.Value(u32).init(0);
    const run = struct {
        fn f(e: *Engine, quit: *std.atomic.Value(bool), wrong: *std.atomic.Value(u32)) void {
            var buf: [128]Pair = undefined;
            while (!quit.load(.acquire)) {
                e.render(&buf);
                for (buf) |x| if (!(@reduce(.Max, @abs(x)) <= 1)) {
                    _ = wrong.fetchAdd(1, .monotonic);
                };
            }
        }
    }.f;
    const t = try std.Thread.spawn(.{}, run, .{ &s.engine, &stop, &bad });
    for (0..300) |i| {
        if (i % 7 == 0) s.setLength(@intCast(1 + i % 40));
        if (i % 50 == 0) s.newClip() catch unreachable;
        if (i % 13 == 0) s.launch(i % s.clips.items.len);
        const extra = s.patch.add(if (i % 2 == 0) .grain else .voices) catch unreachable;
        s.patch.connect(s.track, @intCast(i % 5), extra, 0) catch unreachable;
        s.patch.connect(extra, 0, first(s, .mix), 0) catch unreachable;
        s.engine.publish(&s.patch) catch unreachable;
        if (i % 10 == 0) s.newSeed();
        s.patch.remove(extra.id);
        s.engine.publish(&s.patch) catch unreachable;
    }
    stop.store(true, .release);
    t.join();
    try equal(0, bad.load(.monotonic));
    try expect(s.engine.frames.load(.monotonic) > 0);
}

/// Runs a single module with inputs that the test writes itself.
const Hand = struct {
    in: Module.Inputs = undefined,
    fn run(h: *Hand, m: *Module, voices: usize, frames: usize) void {
        h.in.voices = voices;
        h.in.note_count = 0;
        h.in.rewired = false;
        m.process(&h.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = frames }, 0, frames);
    }
    fn hold(h: *Hand, jack: usize, voice: usize, v: f32) void {
        for (&h.in.values[jack][voice]) |*x| x.* = sig.both(v);
    }
};
const oscillators = [_]Module.Kind{ .analog, .fm, .space, .wavetable, .terrain, .granular, .string };

test "every oscillator is a module that plays the pitch it is given, on each voice" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    const frames = 9600;
    const heard = try alloc.alloc(f32, frames);
    defer alloc.free(heard);
    for (oscillators) |kind| for ([_]usize{ 0, 5 }) |voice| {
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        if (kind == .analog) m.set(8, 0); // no detune
        h.in.count = @splat(0);
        h.in.count[0] = 8;
        h.in.count[1] = 8;
        for (0..8) |v| {
            h.hold(0, v, if (v == voice) 1 else 0); // C5
            h.hold(1, v, 0);
        }
        h.run(m, 8, 64);
        for (0..8) |v| h.hold(1, v, 1);
        var i: usize = 0;
        var sum: f32 = 0;
        while (i < frames) : (i += 64) {
            h.run(m, 8, 64);
            try equal(8, m.out[0].audio.voices);
            for (0..8) |v| for (m.out[0].audio.data[v]) |x| try expect(@reduce(.Max, @abs(x)) < 8);
            for (m.out[0].audio.data[voice], heard[i..][0..64]) |x, *y| {
                y.* = x[0];
                sum += x[0] * x[0];
            }
        }
        // Loud enough to hear.
        try expect(sum / frames > 0.0005);
        // Grains are scattered on purpose, so they have no period.
        if (kind == .granular) continue;
        const half = heard[frames / 2 ..];
        const at = struct {
            /// How well a sound repeats after a time that lies between frames.
            fn f(x: []const f32, period: f32) f32 {
                const whole: usize = @intFromFloat(period);
                const part = period - @floor(period);
                var ab: f32 = 0;
                var aa: f32 = 0;
                var bb: f32 = 0;
                for (x[0 .. x.len - whole - 1], 0..) |a, k| {
                    const b = x[k + whole] * (1 - part) + x[k + whole + 1] * part;
                    ab += a * b;
                    aa += a * a;
                    bb += b * b;
                }
                return ab / @sqrt(aa * bb);
            }
        }.f;
        const period = 48000.0 / 523.2511;
        errdefer std.debug.print("{t}: {d} against {d}\n", .{ kind, at(half, period), at(half, period * 1.0595) });
        try expect(at(half, period) > 0.9);
        try expect(at(half, period) > at(half, period * 1.0595));
    };
}

test "each setting of each module stays finite at both ends" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    var random = std.Random.DefaultPrng.init(4);
    const r = random.random();
    for (std.enums.values(Module.Kind)) |kind| {
        const d = Module.describe(kind);
        if (kind == .track or kind == .grain or kind == .voices) continue;
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        for (0..d.params.len * 2 + 40) |n| {
            for (d.params, 0..) |p, i| m.set(i, if (n < 2 * d.params.len) (if (n / 2 != i) p.initial else if (n % 2 == 0) p.min else p.max) else r.intRangeAtMost(i32, p.min, p.max));
            h.in.count = @splat(4);
            for (0..Module.max_in) |jack| for (0..4) |v| h.hold(jack, v, r.float(f32) * 4 - 2);
            for (0..6) |_| {
                h.run(m, 4, 64);
                for (0..m.out[0].count()) |v| for (0..64) |i| {
                    const x = m.out[0].at(v, i);
                    errdefer std.debug.print("{t}, round {d}: {any}\n", .{ kind, n, x });
                    try expect(@reduce(.Max, @abs(x)) < 1000);
                };
            }
        }
    }
}

test "voices hand each note a pitch, a gate and a velocity, and take the oldest when they run out" {
    const Voices = @import("voices.zig");
    var v = Voices{};
    var out: [3]sig.Signal = @splat(.silent(.cv));
    const on = struct {
        fn f(frame: u16, down: bool, pitch: u7) sig.Note {
            return .{ .frame = frame, .on = down, .lane = 0, .pitch = pitch, .velocity = 127, .drum = false };
        }
    }.f;
    var notes = sig.Notes{};
    const run = struct {
        fn f(x: *Voices, n: *sig.Notes, o: *[3]sig.Signal) void {
            x.process(2, 1, &.{n}, o, 16);
            n.count = 0;
        }
    }.f;
    for ([_]sig.Note{ on(0, true, 60), on(4, true, 72), on(8, true, 48) }) |n| _ = notes.push(n);
    run(&v, &notes, &out);
    try equal(2, out[0].count());
    const pitch = &out[0].cv.data;
    const gate = &out[1].cv.data;
    try equal(1, gate[0][0] + gate[1][0]);
    try equal(2, gate[0][5] + gate[1][5]);
    const taken: usize = if (pitch[0][15] == -1) 0 else 1;
    try equal(-1, pitch[taken][15]);
    try equal(1, pitch[1 - taken][15]);
    // The gate drops for one frame, so an envelope starts again.
    try equal(0, gate[taken][8]);
    try equal(1, gate[taken][9]);
    // The first key is still down and gets its voice back.
    _ = notes.push(on(3, false, 48));
    run(&v, &notes, &out);
    try equal(0, pitch[taken][15]);
    try equal(1, gate[taken][15]);
    for ([_]sig.Note{ on(0, false, 60), on(0, false, 72) }) |n| _ = notes.push(n);
    run(&v, &notes, &out);
    try equal(0, gate[0][15] + gate[1][15]);
}

test "an ADSR opens a filter and an amp, voice by voice" {
    var r = Rig.init(48000);
    defer r.deinit();
    const track = try r.patch.add(.track);
    const voices = try r.patch.add(.voices);
    const osc = try r.patch.add(.wavetable);
    const adsr = try r.patch.add(.adsr);
    const filter = try r.patch.add(.filter);
    const amp = try r.patch.add(.amp);
    const out = try r.patch.add(.out);
    for ([_]i32{ 20, 100, 50, 100 }, 0..) |v, i| adsr.set(i, v);
    try r.patch.connect(track, 0, voices, 0);
    try r.patch.connect(voices, 0, osc, 0);
    try r.patch.connect(voices, 1, adsr, 0);
    try r.patch.connect(osc, 0, filter, 0);
    try r.patch.connect(adsr, 0, filter, 1);
    try r.patch.connect(filter, 0, amp, 0);
    try r.patch.connect(adsr, 0, amp, 1);
    try r.patch.connect(amp, 0, out, 0);
    try r.engine.publish(&r.patch);
    var buf: [4800]Pair = undefined;
    r.engine.render(&buf);
    try equal(0, energy(&buf));
    for ([_]u7{ 48, 55, 64 }) |p| _ = r.engine.inbox.push(.{ .time = 0, .on = true, .pitch = p, .velocity = 100 });
    r.engine.render(&buf);
    try expect(energy(&buf) > 1);
    try equal(8, amp.out[0].count());
    var sounding: usize = 0;
    for (0..8) |v| if (adsr.out[0].cv.data[v][63] > 0.4) {
        sounding += 1;
    };
    try equal(3, sounding);
    for ([_]u7{ 48, 55, 64 }) |p| _ = r.engine.inbox.push(.{ .time = 0, .on = false, .pitch = p, .velocity = 0 });
    for (0..10) |_| r.engine.render(&buf);
    try expect(energy(&buf) < 0.0001);
}

test "a loop of modules with voices keeps them apart, and forgets them with their source" {
    var r = Rig.init(48000);
    defer r.deinit();
    const voices = try r.patch.add(.voices);
    const osc = try r.patch.add(.analog);
    const filter = try r.patch.add(.filter);
    const amp = try r.patch.add(.amp);
    const out = try r.patch.add(.out);
    amp.set(0, 50);
    try r.patch.connect(voices, 0, osc, 0);
    try r.patch.connect(osc, 0, filter, 0);
    try r.patch.connect(filter, 0, amp, 0);
    try r.patch.connect(amp, 0, filter, 0);
    try r.patch.connect(amp, 0, out, 0);
    try r.engine.publish(&r.patch);
    var buf: [4800]Pair = undefined;
    r.engine.render(&buf);
    try equal(8, amp.out[0].count());
    try expect(energy(&buf) > 1);
    r.patch.remove(osc.id);
    try r.engine.publish(&r.patch);
    for (0..10) |_| r.engine.render(&buf);
    try equal(1, amp.out[0].count());
    try expect(energy(&buf) < 0.0001);
}

test "pulling a notes cable out ends the notes that came through it" {
    var r = Rig.init(48000);
    defer r.deinit();
    const track = try r.patch.add(.track);
    const voices = try r.patch.add(.voices);
    try r.patch.connect(track, 0, voices, 0);
    try r.engine.publish(&r.patch);
    _ = r.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 100 });
    var buf: [256]Pair = undefined;
    r.engine.render(&buf);
    const gates = &voices.out[1].cv.data;
    var open: f32 = 0;
    for (gates) |g| open += g[63];
    try equal(1, open);
    // An edit elsewhere leaves them alone.
    _ = try r.patch.add(.amp);
    try r.engine.publish(&r.patch);
    r.engine.render(&buf);
    open = 0;
    for (gates) |g| open += g[63];
    try equal(1, open);
    r.patch.disconnect(r.patch.cables.items[0]);
    try r.engine.publish(&r.patch);
    r.engine.render(&buf);
    for (gates) |g| try equal(0, g[63]);
}

test "a clip of any length starts its pattern and its played notes again each time around" {
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    for ([_]u16{ 1, 3, 7, 12, 16, 24, 32, 37, 64, 100 }) |steps| {
        c.* = .styled(.techno, 8222);
        c.steps = steps;
        const length = c.length();
        try expect(c.add(.{ .start = 5, .length = 100, .lane = 0, .pitch = 100, .velocity = 90 }));
        // Lies past the end of the shorter clips.
        try expect(c.add(.{ .start = 10 * 240, .length = 5000, .lane = 1, .pitch = 101, .velocity = 90 }));
        var l = Listener{};
        defer l.deinit();
        try play(c, &.{ 64, 9 }, @intCast(length * 3), 1, &l);
        const heard = try l.end();
        var high: usize = 0;
        for (heard) |n| {
            const pass: usize = @intCast(@divFloor(n.start, length));
            // Nothing sounds past the end of the clip.
            if (@mod(steps, c.settings.steps()) != 0) try expect(n.end <= @as(i64, @intCast(pass + 1)) * length);
            if (n.pitch == 100) {
                try equal(5, @mod(n.start, length));
                try equal(100, n.end - n.start);
            }
            if (n.pitch == 101) {
                high += 1;
                try equal(@min(length, 10 * 240 + 5000), n.end - @as(i64, @intCast(pass)) * length);
            }
        }
        try equal(@as(usize, if (steps > 10) 3 else 0), high);
        // A cut clip plays the pattern from its first step again, one round of
        // the pattern further each time. Only its two edges sound different.
        const native: i64 = c.settings.steps();
        if (@mod(steps, native) == 0 or steps < 4) continue;
        const rounds = @divFloor(@as(i64, steps), native) + 1;
        const w = try alloc.create(Track.Clip);
        defer alloc.destroy(w);
        w.* = .styled(.techno, 8222);
        var whole = Listener{};
        defer whole.deinit();
        try play(w, &.{64}, @intCast(3 * rounds * native * 240), 1, &whole);
        const all = try whole.end();
        for (0..3) |pass| {
            const from = @as(i64, @intCast(pass)) * length;
            const shift = @as(i64, @intCast(pass)) * rounds * native * 240 - from;
            var a: usize = 0;
            var b: usize = 0;
            for (heard) |n| {
                if (n.start < from + 480 or n.start >= from + length - 480 or n.pitch >= 100) continue;
                a += 1;
                for (all) |o| if (o.start == n.start + shift and o.pitch == n.pitch and o.lane == n.lane) {
                    b += 1;
                    break;
                };
            }
            try expect(a > 0);
            try equal(a, b);
            for (all) |o| if (o.start - shift >= from + 480 and o.start - shift < from + length - 480) {
                b -= 1;
            };
            try equal(0, b);
        }
    }
}

test "the editor lists the notes that the track plays" {
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    const lister = try alloc.create(Track.Lister);
    defer alloc.destroy(lister);
    for ([_]chrono.Flavor.Id{ .techno, .house, .acid }) |id| for ([_]u16{ 13, 32 }) |steps| {
        c.* = .styled(id, 99);
        c.steps = steps;
        lister.* = .{};
        var l = Listener{};
        defer l.deinit();
        try play(c, &.{64}, @intCast(3 * c.length()), 1, &l);
        const heard = try l.end();
        const listed = lister.sequence(c, 1);
        var n: usize = 0;
        for (listed) |x| if (x.tick >= c.length() and x.tick < 2 * c.length()) {
            const found = for (heard) |h| {
                if (h.start == x.tick and h.pitch == x.pitch and h.lane == x.lane) break true;
            } else false;
            try expect(found);
            n += 1;
        };
        try expect(n > 0);
    };
}

test "another clip takes over on the bar, and an edit at once" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.tempo.store(120, .monotonic); // a bar is 96000 frames
    s.toggle();
    var buf: [1000]Pair = undefined;
    for (0..50) |_| s.engine.render(&buf);
    try s.newClip();
    s.slot().clip.steps = 5;
    s.commit();
    try expect(s.waits(1));
    try expect(s.where() == null);
    for (0..45) |_| s.engine.render(&buf);
    try expect(s.waits(1));
    for (0..2) |_| s.engine.render(&buf);
    try expect(!s.waits(1));
    try std.testing.expectApproxEqAbs(1000 * 0.04, s.where().?, 0.01);
    try equal(3840, s.track.state.track.began.load(.monotonic));
    // The empty clip plays a note that is added ahead of the playhead.
    try expect(s.slot().clip.add(.{ .start = 60, .length = 240, .lane = 0, .pitch = 70, .velocity = 100 }));
    s.commit();
    s.engine.render(&buf);
    try equal(1, s.track.state.track.total);
}

test "keys are recorded where the player heard them" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.tempo.store(120, .monotonic); // 25 frames are one tick
    s.slot().clip.sequencer = false;
    s.slot().clip.steps = 32;
    s.commit();
    s.snap = false;
    s.nextLane();
    s.record();
    var buf: [500]Pair = undefined;
    // One unit of the clock is one frame. Sound leaves 700 frames after it was asked for.
    const played = [_]struct { u64, bool }{ .{ 12_000 + 700, true }, .{ 24_000 + 700, false } };
    var next: usize = 0;
    var now: u64 = 0;
    while (now < 40_000) : (now += buf.len) {
        // The device writes the keys of the last buffer just before the next one.
        while (next < played.len and played[next][0] < now) : (next += 1) _ = s.engine.inbox.push(.{ .time = played[next][0], .on = played[next][1], .pitch = 64, .velocity = 77 });
        s.engine.time = .{ .now = now, .heard = now + 700, .frame = 1 };
        s.engine.render(&buf);
    }
    try expect(s.collect());
    const n = s.slot().clip.notes()[0];
    try equal(1, s.slot().clip.count);
    try std.testing.expectApproxEqAbs(480, @as(f64, @floatFromInt(n.start)), 1);
    try std.testing.expectApproxEqAbs(480, @as(f64, @floatFromInt(n.length)), 1);
    try equal(1, n.lane);
    try equal(64, n.pitch);
    try equal(77, n.velocity);
    // It plays the next time around, and is gone once cleared.
    while (s.where().? < 32 * 240 + 600) s.engine.render(&buf);
    try equal(1, s.track.state.track.total);
    s.clearPlayed();
    try equal(0, s.slot().clip.count);
}

test "the track sends what it plays to MIDI, and each note ends" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.sending.store(true, .release);
    s.engine.time = .{ .now = 0, .heard = 1000, .frame = 2 };
    s.toggle();
    var on: [16][128]bool = @splat(@splat(false));
    var channels: [16]usize = @splat(0);
    var buf: [512]Pair = undefined;
    for (0..700) |i| {
        if (i == 650) s.toggle();
        s.engine.render(&buf);
        var last: u64 = 0;
        while (s.engine.outbox.pop()) |m| {
            try expect(m.time >= 1000 and m.time < 1000 + 2 * 512 and m.time >= last);
            last = m.time;
            const channel = m.message[0] & 15;
            const down = m.message[0] & 0xf0 == 0x90;
            try expect(on[channel][m.message[1]] != down);
            on[channel][m.message[1]] = down;
            channels[channel] += 1;
        }
    }
    try expect(std.mem.allEqual(bool, @as(*const [16 * 128]bool, @ptrCast(&on)), false));
    for (channels, 0..) |n, i| try equal(i < 3 or i == 9, n > 0);
    try expect(!s.engine.lost.load(.monotonic));
}

test "keys, clips, lengths and seeds changed at random leave no note hanging" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var random = std.Random.DefaultPrng.init(11);
    const r = random.random();
    var l = Listener{};
    defer l.deinit();
    s.toggle();
    var at: usize = 0;
    for (0..60000) |_| {
        const m = s.track;
        const e = &s.engine;
        switch (r.uintLessThan(u32, 200)) {
            0 => s.setLength(r.intRangeAtMost(i32, 1, 70)),
            1 => s.newSeed(),
            2 => s.nextStyle(1),
            3 => s.launch(r.uintLessThan(usize, s.clips.items.len)),
            4 => if (s.clips.items.len < Session.max_clips) try s.newClip(),
            5 => s.toggleSequencer(),
            6 => s.record(),
            7 => s.nextLane(),
            8 => if (r.uintLessThan(u32, 4) == 0) s.toggle(),
            9 => e.tempo.store(r.intRangeAtMost(u32, 40, 240), .monotonic),
            10 => s.clearPlayed(),
            11...40 => _ = e.inbox.push(.{ .time = 0, .on = r.boolean(), .pitch = r.intRangeAtMost(u7, 50, 60), .velocity = 90 }),
            else => {},
        }
        _ = s.collect();
        // Only the track runs, so that a long session passes quickly.
        const playing = e.playing.load(.monotonic);
        const increment = @as(f64, @floatFromInt(e.tempo.load(.monotonic))) * 960 / (60 * 48000.0) * 8;
        var live: [16]sig.Live = undefined;
        var n: usize = 0;
        while (n < live.len) : (n += 1) {
            const p = e.inbox.pop() orelse break;
            live[n] = .{ .frame = @intCast(n * 4), .on = p.on, .pitch = p.pitch, .velocity = p.velocity, .late = 300 };
        }
        const jump = playing and !e.running;
        if (jump) e.position = 0;
        e.running = playing;
        m.state.track.process(&m.out, &.{ .rate = 48000, .tempo = 120, .playing = playing, .jump = jump, .position = e.position, .increment = increment, .frames = 64, .live = live[0..n] });
        if (playing) e.position += 64 * increment;
        try l.hear(m, at, 64);
        at += 64;
    }
    try expect(l.notes.items.len > 1000);
    // Keys up and Stop.
    var live: [11]sig.Live = undefined;
    for (&live, 50..) |*x, p| x.* = .{ .frame = 0, .on = false, .pitch = @intCast(p), .velocity = 0 };
    s.track.state.track.process(&s.track.out, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 1, .frames = 64, .live = &live });
    try l.hear(s.track, at, 64);
    _ = try l.end();
}

test "a silent rack rests, and a key, a knob, a clip or Play wakes it" {
    var r = Rig.init(8000);
    defer r.deinit();
    const track = try r.patch.add(.track);
    const voices = try r.patch.add(.voices);
    const osc = try r.patch.add(.wavetable);
    const amp = try r.patch.add(.amp);
    const out = try r.patch.add(.out);
    try r.patch.connect(track, 0, voices, 0);
    try r.patch.connect(voices, 0, osc, 0);
    try r.patch.connect(voices, 1, amp, 1);
    try r.patch.connect(osc, 0, amp, 0);
    try r.patch.connect(amp, 0, out, 0);
    try r.engine.publish(&r.patch);
    const e = &r.engine;
    var buf: [800]Pair = undefined;
    const settle = struct {
        fn f(x: *Engine, b: []Pair) void {
            for (0..105) |_| x.render(b);
        }
    }.f;
    const awake = struct {
        fn f(m: *const Module) bool {
            return m.level.load(.monotonic) != 0;
        }
    }.f;
    e.render(&buf);
    try expect(awake(osc));
    settle(e, &buf);
    try expect(!awake(osc));
    // A held note keeps it awake.
    _ = e.inbox.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 100 });
    settle(e, &buf);
    try expect(energy(&buf) > 1);
    _ = e.inbox.push(.{ .time = 0, .on = false, .pitch = 60, .velocity = 0 });
    settle(e, &buf);
    try expect(!awake(osc));
    // A clip arrives without waking anything.
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .styled(.house, 3);
    c.id = 7;
    track.state.track.queued.store(7, .release);
    track.state.track.exchange.publish(c);
    e.render(&buf);
    try equal(7, track.state.track.current.load(.monotonic));
    try expect(!awake(osc));
    amp.set(1, 0);
    e.render(&buf);
    try expect(energy(&buf) > 1);
    amp.set(1, 100);
    settle(e, &buf);
    settle(e, &buf);
    try expect(!awake(osc));
    e.playing.store(true, .release);
    e.render(&buf);
    try expect(awake(osc));
}
