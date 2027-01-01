const std = @import("std");
const chrono = @import("clip");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const Module = @import("module.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Inlet = @import("inlet.zig");
const Session = @import("../app/session.zig");
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const reference = @embedFile("techno");

test {
    _ = @import("favorites_tests.zig");
    _ = @import("tuning_tests.zig");
    _ = @import("voltage_tests.zig");
    _ = @import("cv_input_tests.zig");
    _ = @import("parameter_cv_tests.zig");
    _ = @import("jack_tests.zig");
}

pub const Rig = struct {
    engine: Engine,
    patch: Patch,
    pub fn init(rate: f32) Rig {
        return .{ .engine = .{ .alloc = alloc, .rate = rate }, .patch = .{ .alloc = alloc, .rate = rate } };
    }
    pub fn deinit(r: *Rig) void {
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

test "empty audio callbacks leave the plan, MIDI and transport for the next buffer" {
    var r = Rig.init(48000);
    defer r.deinit();
    _ = try r.patch.add(.out);
    const e = &r.engine;
    try e.publish(&r.patch);
    e.time = .{ .now = 1, .heard = 1, .frame = 1 };
    try expect(e.inbox.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 80 }));
    var buf: [64]Pair = undefined;
    e.render(buf[0..0]);
    try expect(!e.inbox.empty());
    try expect(e.plan == null and e.pending == null);
    try equal(0, e.frames.load(.monotonic));
    e.render(&buf);
    try expect(e.inbox.empty());
    try expect(e.plan != null);
    try equal(buf.len, e.frames.load(.monotonic));
}

test "edits coalesce while audio is stopped and a claimed plan survives replacement" {
    var r = Rig.init(48000);
    defer r.deinit();
    const out = try r.patch.add(.out);
    const e = &r.engine;
    for (0..100) |_| try e.publish(&r.patch);
    try equal(1, e.plans.items.len);
    const claimed = e.staged().?;
    for (0..100) |_| try e.publish(&r.patch);
    try equal(2, e.plans.items.len);
    try expect(claimed == e.staged().?);
    try equal(100, claimed.serial);
    try expect(claimed.outputs[0] == out);
    var buf: [64]Pair = undefined;
    e.render(&buf);
    e.collect();
    try equal(1, e.plans.items.len);
    try equal(200, e.plan.?.serial);
    for (0..100) |_| try e.publish(&r.patch);
    try equal(2, e.plans.items.len);
    try equal(200, e.plan.?.serial);
    e.render(&buf);
    e.collect();
    try equal(1, e.plans.items.len);
    try equal(300, e.plan.?.serial);
}

test "edits arriving during a song fade only activate the latest waiting patch" {
    var r = Rig.init(48000);
    defer r.deinit();
    _ = try r.patch.add(.out);
    const e = &r.engine;
    try e.publish(&r.patch);
    var buf: [64]Pair = undefined;
    e.render(&buf);
    var other = Patch{ .alloc = alloc, .rate = 48000 };
    defer other.deinit();
    const master = try other.add(.out);
    try e.publish(&other);
    e.render(&buf);
    try equal(1, e.plan.?.serial);
    try equal(2, e.pending.?.serial);
    for (0..40) |_| {
        try e.publish(&other);
        try equal(3, e.plans.items.len);
    }
    for (0..4) |_| e.render(&buf);
    e.collect();
    try equal(1, e.plans.items.len);
    try equal(42, e.plan.?.serial);
    try expect(e.plan.?.outputs[0] == master);
    try expect(e.pending == null);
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
                    try expect(h.start < now);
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
        t.process(m.out, &.{ .rate = 48000, .tempo = 120, .playing = !last, .jump = at == 0, .position = @as(f64, @floatFromInt(at)) * increment, .increment = increment, .frames = @max(1, n) });
        try l.hear(m, at, @max(1, n));
        at += @max(1, n);
    }
}

test "a note comes as often as its chance says, the same each time, and in as many hits as it is rolled into" {
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .sequencer = false, .steps = 4 };
    const passes = 200;
    const perhaps = Track.Clip.Played{ .start = 0, .length = 100, .lane = 0, .pitch = 40, .velocity = 90, .chance = 50 };
    try expect(c.add(perhaps));
    try expect(c.add(.{ .start = 240, .length = 480, .lane = 1, .pitch = 41, .velocity = 80, .repeats = 4 }));
    var once: [passes]bool = undefined;
    for (0..2) |run| {
        var l = Listener{};
        defer l.deinit();
        try play(c, &.{ 64, 9 }, passes * 960, 1, &l);
        var came: [passes]bool = @splat(false);
        var rolls: usize = 0;
        for (try l.end()) |n| {
            const at = @mod(n.start, 960);
            if (n.pitch == 40) {
                came[@intCast(@divFloor(n.start, 960))] = true;
                try equal(0, at);
                continue;
            }
            // Four hits, one after the other without a gap.
            try equal(240 + 120 * @as(i64, @intCast(rolls % 4)), at);
            try equal(120, n.end - n.start);
            try equal(80, n.velocity);
            rolls += 1;
        }
        try equal(4 * passes, rolls);
        var count: usize = 0;
        for (came, 0..) |x, pass| {
            try equal(perhaps.comes(@intCast(pass)), x);
            count += @intFromBool(x);
        }
        try expect(count > 70 and count < 130);
        if (run == 0) once = came else try std.testing.expectEqualSlices(bool, &once, &came);
    }
}

test "a note is as short and as loud as the score says it is touched" {
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .sequencer = false, .steps = 16 };
    const touches = std.enums.values(Track.Touch);
    for (touches, 0..) |t, i| try expect(c.add(.{ .start = @intCast(i * 480), .length = 400, .lane = 0, .pitch = @intCast(40 + i), .velocity = 90, .touch = t }));
    // A rolled one spreads its hits over what is left of it.
    try expect(c.add(.{ .start = 3000, .length = 400, .lane = 1, .pitch = 70, .velocity = 120, .touch = .staccato, .repeats = 2 }));
    var l = Listener{};
    defer l.deinit();
    try play(c, &.{ 64, 9 }, 3840, 1, &l);
    const heard = try l.end();
    try equal(touches.len + 2, heard.len);
    for (touches, heard[0..touches.len]) |t, h| {
        const long: i64, const loud: u8 = switch (t) {
            .plain, .tenuto => .{ 400, 90 },
            .staccato => .{ 200, 90 },
            .accent => .{ 400, 108 },
            .marcato => .{ 300, 118 },
            .staccatissimo => .{ 100, 90 },
        };
        try equal(long, h.end - h.start);
        try equal(loud, h.velocity);
    }
    for (heard[touches.len..], [_]i64{ 3000, 3100 }) |h, at| {
        try equal(at, h.start);
        try equal(100, h.end - h.start);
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
        if (wired == 1) try s.patch.connect(s.strip().module, Track.phase, first(s, .grain), 1);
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
    const pattern = &s.slot().?.clip.pattern;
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

test "rendering uses no session heap across plan changes, seeks and irregular callbacks" {
    // All session allocations pass through this counter. Edits can use the
    // heap, but adopting the new plan and retiring the old one must not.
    var heap = std.testing.FailingAllocator.init(alloc, .{});
    const s = try Session.create(heap.allocator(), 48000);
    defer s.destroy();
    var buf: [1024]Pair = undefined;
    var heard: f32 = 0;
    s.toggle();
    for (0..8) |pass| {
        s.setLength(@intCast(8 + pass));
        try s.engine.publish(&s.patch);
        if (pass % 2 == 1) s.engine.hop.store(@intCast(pass * 240), .release);
        const usage = .{ heap.allocations, heap.resize_index, heap.deallocations };
        for ([_]usize{ 1, 31, 64, 127, 512, 1024 }) |n| {
            s.engine.render(buf[0..n]);
            heard += energy(buf[0..n]);
        }
        try equal(usage[0], heap.allocations);
        try equal(usage[1], heap.resize_index);
        try equal(usage[2], heap.deallocations);
        s.engine.collect();
    }
    try expect(heard > 0);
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
        if (i % 50 == 0) s.newClip(.{ .strip = 0, .scene = i / 50 }) catch unreachable;
        if (i % 13 == 0) s.launch(.{ .strip = 0, .scene = i % Session.scenes });
        if (i % 40 == 5) s.addStrip(.synth) catch unreachable;
        if (i % 40 == 25) s.removeStrip(1) catch unreachable;
        const extra = s.patch.add(if (i % 2 == 0) .grain else .voices) catch unreachable;
        s.patch.connect(s.strip().module, @intCast(i % 5), extra, 0) catch unreachable;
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
pub const Hand = struct {
    in: Module.Inputs = undefined,
    pub fn run(h: *Hand, m: *Module, voices: usize, frames: usize) void {
        h.in.voices = voices;
        h.in.note_count = 0;
        h.in.part_count = 0;
        h.in.rewired = false;
        h.in.asleep = 0;
        h.in.pads = &@splat(null);
        m.process(&h.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = frames }, 0, frames);
    }
    pub fn hold(h: *Hand, jack: usize, voice: usize, v: f32) void {
        for (&h.in.values[jack][voice]) |*x| x.* = sig.both(v);
    }
};
const oscillators = [_]Module.Kind{ .analog, .fm, .space, .wavetable, .terrain, .granular, .string, .chip, .arcade, .model_d, .vesta1_vco, .cem3340, .ssm2030, .discrete_vco, .juno_dco, .acid_vco, .ms_vco, .cem3394, .katydid, .aspen_grove, .opal, .ruby, .tumbleweed, .lark, .ammonite, .driftwood, .gossamer, .bulrush, .chameleon };

test "an oscillator plays a sound of its own as soon as it has one" {
    const synth = @import("synth");
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    // A square wave of a kilohertz, which no built-in table or grain is.
    var x: [24000]f32 = undefined;
    for (&x, 0..) |*v, i| v.* = if (i % 48 < 24) 0.8 else -0.8;
    for ([_]Module.Kind{ .wavetable, .granular }) |kind| {
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        h.in.count = @splat(0);
        h.in.count[1] = 1;
        h.hold(1, 0, 1);
        var heard: [2][4800]f32 = undefined;
        for (&heard, 0..) |*out, round| {
            // The second time round it has a sound, and nothing else is turned.
            if (round == 1) switch (kind) {
                .wavetable => Session.setTable(m, try synth.Table.init(alloc, "square", 48000, x[0..48])),
                else => try Session.setClip(m, try synth.Clip.init(alloc, "square", 48000, &x)),
            };
            var i: usize = 0;
            while (i < 9600) : (i += 64) {
                h.run(m, 1, 64);
                if (i >= 4800) for (m.out[0].audio.data[0], out[i - 4800 ..][0..64]) |from, *to| {
                    to.* = from[0];
                };
            }
        }
        var moved: f32 = 0;
        for (heard[0], heard[1]) |a, b| moved += @abs(a - b);
        try expect(moved > 100);
    }
}
test "every oscillator is a module that plays the pitch it is given, on each voice" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    const frames = 9600;
    const heard = try alloc.alloc(f32, frames);
    defer alloc.free(heard);
    for (oscillators) |kind| for ([_]usize{ 0, 5 }) |voice| {
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        // No detune, and nothing an octave below.
        if (kind == .analog) m.set(8, 0);
        if (kind == .juno_dco) try expect(m.setNamed("SUB", 0));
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
                // CV Out has no rack output. Its private bus is checked in voltage_tests.zig.
                if (m.out.len == 0) continue;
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
    var out: [6]sig.Signal = @splat(.silent(.cv));
    const on = struct {
        fn f(frame: u16, down: bool, pitch: u7) sig.Note {
            return .{ .frame = frame, .on = down, .lane = 0, .pitch = pitch, .velocity = 127, .drum = false };
        }
    }.f;
    var notes = sig.Notes{};
    const run = struct {
        fn f(x: *Voices, n: *sig.Notes, o: *[6]sig.Signal) void {
            x.process(&.{ .used = 2, .glide = 1, .legato = false }, &.{n}, o, 16);
            n.clear();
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

/// Keys that go down and up, and after each of them what each card has: the
/// pitch in semitones from middle C, or nothing.
const Cards = struct {
    const Voices = @import("voices.zig");
    v: Voices = .{},
    out: [6]sig.Signal = @splat(.silent(.cv)),
    used: usize = 3,

    fn play(c: *Cards, down: bool, pitch: u7) [3]?i32 {
        var notes = sig.Notes{};
        _ = notes.push(.{ .frame = 0, .on = down, .lane = 0, .pitch = pitch, .velocity = 100, .drum = false });
        c.v.process(&.{ .used = c.used, .glide = 1, .legato = false }, &.{&notes}, &c.out, 4);
        var got: [3]?i32 = @splat(null);
        for (0..c.used) |i| if (c.out[1].cv.data[i][3] > 0) {
            got[i] = @intFromFloat(@round(c.out[0].cv.data[i][3] * 12));
        };
        return got;
    }
    /// Three keys one after another, and then up again, the first one last.
    fn begin(c: *Cards) void {
        for ([_]u7{ 60, 62, 64 }) |k| _ = c.play(true, k);
        for ([_]u7{ 62, 64, 60 }) |k| _ = c.play(false, k);
    }
};

test "of the cards that rest, CARDS says which one takes the next note" {
    const expectCards = std.testing.expectEqualDeep;
    for ([_]struct { Cards.Voices.Cards, [3]?i32 }{
        // The second card was let go first, so it has rested longest.
        .{ .rested, .{ null, 7, null } },
        // The three began in turn, so the first one is next again.
        .{ .turn, .{ 7, null, null } },
        .{ .lowest, .{ 7, null, null } },
        // None of them played this key, so it goes to the one that rested longest.
        .{ .same, .{ null, 7, null } },
    }) |case| {
        var c = Cards{ .v = .{ .cards = case[0] } };
        c.begin();
        try expectCards(case[1], c.play(true, 67));
    }
    var c = Cards{ .v = .{ .cards = .same } };
    c.begin();
    try expectCards([3]?i32{ null, null, 4 }, c.play(true, 64));
    // In turn, one key that is played over and over walks around all of them.
    c = .{ .v = .{ .cards = .turn } };
    for (0..7) |n| {
        const got = c.play(true, 60);
        for (got, 0..) |x, i| try equal(i == n % 3, x != null);
        _ = c.play(false, 60);
    }
    // By chance, every card gets its share, and the same song gets the same cards.
    var shares: [3]u32 = @splat(0);
    c = .{ .v = .{ .cards = .random } };
    var again = Cards{ .v = .{ .cards = .random } };
    for (0..300) |_| {
        const got = c.play(true, 60);
        try expectCards(got, again.play(true, 60));
        for (got, &shares) |x, *n| n.* += @intFromBool(x != null);
        _ = c.play(false, 60);
        _ = again.play(false, 60);
    }
    for (shares) |n| try expect(n > 60);
}

test "when all cards are busy, KEEP says which keys go on sounding" {
    const expectCards = std.testing.expectEqualDeep;
    for ([_]struct { Cards.Voices.Keep, [3]?i32, [3]?i32, [3]?i32 }{
        // What the three cards have after a low key and after a high one, on top
        // of 0, 2 and 4, and then once the key that is on the third card is let go.
        .{ .last, .{ -5, 2, 4 }, .{ -5, 7, 4 }, .{ -5, 7, 2 } },
        .{ .low, .{ 0, 2, -5 }, .{ 0, 2, -5 }, .{ 0, 2, 4 } },
        .{ .high, .{ 0, 2, 4 }, .{ 7, 2, 4 }, .{ 7, 2, 0 } },
        .{ .first, .{ 0, 2, 4 }, .{ 0, 2, 4 }, .{ 0, 2, -5 } },
    }) |case| {
        var c = Cards{ .v = .{ .keep = case[0] } };
        for ([_]u7{ 60, 62, 64 }) |k| _ = c.play(true, k);
        try expectCards(case[1], c.play(true, 55));
        const full = c.play(true, 67);
        try expectCards(case[2], full);
        const third = full[2].?;
        try expectCards(case[3], c.play(false, @intCast(60 + third)));
    }
    // With one card this is the order of keys of an old synthesizer.
    var mono = Cards{ .used = 1, .v = .{ .keep = .low } };
    try equal(4, mono.play(true, 64)[0].?);
    try equal(0, mono.play(true, 60)[0].?);
    try equal(0, mono.play(true, 67)[0].?);
    try equal(4, mono.play(false, 60)[0].?);
    try equal(7, mono.play(false, 64)[0].?);
    try equal(null, mono.play(false, 67)[0]);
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

test "Coral Reef takes the keys itself, bends with the wheel and ends with its cable" {
    var r = Rig.init(48000);
    defer r.deinit();
    const track = try r.patch.add(.track);
    const reef = try r.patch.add(.reef);
    const out = try r.patch.add(.out);
    try r.patch.connect(track, 0, reef, 0);
    try r.patch.connect(reef, 0, out, 0);
    try expect(reef.setNamed("RELEASE", 100));
    try r.engine.publish(&r.patch);
    var buf: [4800]Pair = undefined;
    r.engine.render(&buf);
    try equal(0, energy(&buf));
    // Twelve keys at once are more than the eight voices of any other instrument.
    for (0..12) |n| _ = r.engine.inbox.push(.{ .time = 0, .on = true, .pitch = @intCast(48 + n), .velocity = 100 });
    r.engine.render(&buf);
    r.engine.render(&buf);
    const voice = &reef.state.reef.voice;
    for (48..60) |k| try expect(voice.level[k] > 0.1);
    try expect(energy(&buf) > 1);
    // Out of the middle of the chord only one key goes.
    _ = r.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 53 });
    for (0..20) |_| r.engine.render(&buf);
    try equal(0, voice.level[53]);
    try expect(voice.level[52] > 0.1 and voice.level[54] > 0.1);
    r.patch.disconnect(r.patch.cables.items[0]);
    try r.engine.publish(&r.patch);
    for (0..3) |_| r.engine.render(&buf);
    try equal(0, energy(&buf));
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

test "a module that was away comes back without its notes, however quickly the rack changes" {
    var r = Rig.init(48000);
    defer r.deinit();
    const track = try r.patch.add(.track);
    const voices = try r.patch.add(.voices);
    try r.patch.connect(track, 0, voices, 0);
    const cable = r.patch.cables.items[0];
    var buf: [256]Pair = undefined;
    const gates = &voices.out[1].cv.data;
    for ([_]usize{ 1, 3 }) |times| {
        try r.engine.publish(&r.patch);
        _ = r.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 100 });
        r.engine.render(&buf);
        var open: f32 = 0;
        for (gates) |g| open += g[63];
        try equal(1, open);
        // Somebody else holds on to it, as undo does.
        voices.refs += 1;
        r.patch.remove(voices.id);
        try r.engine.publish(&r.patch);
        _ = r.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 60, .velocity = 0 });
        r.engine.render(&buf);
        try r.patch.modules.append(alloc, voices);
        try r.patch.cables.append(alloc, cable);
        // The audio thread only sees the last one of these.
        for (0..times) |_| try r.engine.publish(&r.patch);
        r.engine.render(&buf);
        for (gates) |g| try equal(0, g[63]);
    }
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
    try s.newClip(.{ .strip = 0, .scene = 1 });
    s.slot().?.clip.steps = 5;
    // An open clip does not play by itself.
    s.commit();
    try expect(!s.waits(0));
    s.launch(s.open);
    try expect(s.waits(0));
    try expect(s.where() == null);
    for (0..45) |_| s.engine.render(&buf);
    try expect(s.waits(0));
    for (0..2) |_| s.engine.render(&buf);
    try expect(!s.waits(0));
    try std.testing.expectApproxEqAbs(1000 * 0.04, s.where().?, 0.01);
    try equal(3840, s.strip().module.state.track.began.load(.monotonic));
    // The empty clip plays a note that is added ahead of the playhead.
    try expect(s.slot().?.clip.add(.{ .start = 60, .length = 240, .lane = 0, .pitch = 70, .velocity = 100 }));
    s.commit();
    s.engine.render(&buf);
    try equal(1, s.strip().module.state.track.total);
}

test "keys are recorded where the player heard them" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.tempo.store(120, .monotonic); // 25 frames are one tick
    s.slot().?.clip.sequencer = false;
    s.slot().?.clip.steps = 32;
    s.commit();
    s.snap = false;
    s.nextLane();
    try s.record();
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
    const n = s.slot().?.clip.notes()[0];
    try equal(1, s.slot().?.clip.count);
    try std.testing.expectApproxEqAbs(480, @as(f64, @floatFromInt(n.start)), 1);
    try std.testing.expectApproxEqAbs(480, @as(f64, @floatFromInt(n.length)), 1);
    try equal(1, n.lane);
    try equal(64, n.pitch);
    try equal(77, n.velocity);
    // It plays the next time around, and is gone once cleared.
    while (s.where().? < 32 * 240 + 600) s.engine.render(&buf);
    try equal(1, s.strip().module.state.track.total);
    s.clearPlayed();
    try equal(0, s.slot().?.clip.count);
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
        const m = s.strips.items[0].module;
        const e = &s.engine;
        switch (r.uintLessThan(u32, 200)) {
            0 => s.setLength(r.intRangeAtMost(i32, 1, 70)),
            1 => s.newSeed(),
            2 => s.nextStyle(1),
            3 => s.launch(.{ .strip = 0, .scene = r.uintLessThan(usize, Session.scenes) }),
            4 => try s.newClip(.{ .strip = 0, .scene = r.uintLessThan(usize, Session.scenes) }),
            41 => s.removeClip(),
            42 => s.copyClip() catch {},
            43 => try s.moveClip(s.open, .{ .strip = 0, .scene = r.uintLessThan(usize, Session.scenes) }),
            5 => s.toggleSequencer(),
            6 => try s.record(),
            7 => s.nextLane(),
            8 => if (r.uintLessThan(u32, 4) == 0) s.toggle(),
            9 => e.tempo.store(@floatFromInt(r.intRangeAtMost(u32, 40, 240)), .monotonic),
            10 => s.clearPlayed(),
            11...40 => _ = e.inbox.push(.{ .time = 0, .on = r.boolean(), .pitch = r.intRangeAtMost(u7, 50, 60), .velocity = 90, .port = if (r.boolean()) 0 else sig.computer, .channel = if (r.boolean()) 0 else 9 }),
            44 => {
                s.ports[0] = if (r.boolean()) .from("Keys") else .{};
                s.strip().source.from = r.enumValue(Session.Ears.Source.From);
                s.arm();
            },
            else => {},
        }
        _ = s.collect();
        // Only the track runs, so that a long session passes quickly.
        const playing = e.playing.load(.monotonic);
        const increment = @as(f64, e.tempo.load(.monotonic)) * 960 / (60 * 48000.0) * 8;
        var live: [16]sig.Live = undefined;
        var n: usize = 0;
        while (n < live.len) : (n += 1) {
            const p = e.inbox.pop() orelse break;
            // Now and then several arrive on one frame.
            live[n] = .{ .frame = @intCast(n / 3 * 12), .on = p.on, .pitch = p.pitch, .velocity = p.velocity, .late = 300, .port = p.port, .channel = p.channel };
        }
        const jump = playing and !e.running;
        if (jump) e.position = 0;
        e.running = playing;
        m.state.track.process(m.out, &.{ .rate = 48000, .tempo = 120, .playing = playing, .jump = jump, .position = e.position, .increment = increment, .frames = 64, .live = live[0..n] });
        if (playing) e.position += 64 * increment;
        try l.hear(m, at, 64);
        at += 64;
    }
    try expect(l.notes.items.len > 1000);
    // Keys up and Stop.
    var live: [44]sig.Live = undefined;
    for (&live, 0..) |*x, p| x.* = .{ .frame = 0, .on = false, .pitch = @intCast(50 + p / 4), .velocity = 0, .port = if (p % 2 == 0) 0 else sig.computer, .channel = if (p % 4 < 2) 0 else 9 };
    for ([_][]const sig.Live{ &live, &.{} }) |keys| {
        s.strip().module.state.track.process(s.strip().module.out, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 1, .frames = 64, .live = keys });
        try l.hear(s.strip().module, at, 64);
        at += 64;
    }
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

/// Both ends of the MIDI port agree on what sounds.
const Outside = struct {
    on: [16][128]bool = @splat(@splat(false)),
    fn read(o: *Outside, e: *Engine) !void {
        while (e.outbox.pop()) |m| {
            const slot = &o.on[m.message[0] & 15][m.message[1]];
            const down = m.message[0] & 0xf0 == 0x90;
            try expect(slot.* != down);
            slot.* = down;
        }
    }
    fn count(o: *const Outside, channel: usize) usize {
        var n: usize = 0;
        for (o.on[channel]) |x| n += @intFromBool(x);
        return n;
    }
};
test "tracks have their own MIDI channels, and a removed one ends its notes" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.sending.store(true, .release);
    try s.addStrip(.synth);
    s.stop(0);
    var o = Outside{};
    var buf: [512]Pair = undefined;
    // The keys play the track that is selected, and only that one.
    _ = s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 100 });
    s.engine.render(&buf);
    try o.read(&s.engine);
    try equal(1, o.count(3));
    s.show(.{ .strip = 0, .scene = 0 });
    _ = s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 62, .velocity = 100 });
    s.engine.render(&buf);
    try o.read(&s.engine);
    try equal(1, o.count(0));
    try equal(1, o.count(3));
    // Its key is still down.
    try s.removeStrip(1);
    s.engine.render(&buf);
    try o.read(&s.engine);
    try equal(0, o.count(3));
    try equal(1, o.count(0));
}
test "two tracks that share a drum key do not cut each other off" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.sending.store(true, .release);
    try s.addStrip(.synth);
    for (0..2) |i| {
        try s.newClip(.{ .strip = i, .scene = 1 });
        const long: u32 = if (i == 0) 2000 else 400;
        try expect(s.slot().?.clip.add(.{ .start = 0, .length = long, .lane = 3, .pitch = 36, .velocity = 100 }));
    }
    s.launchScene(1);
    var o = Outside{};
    var buf: [500]Pair = undefined;
    while ((s.engine.where() orelse 0) < 1000) s.engine.render(&buf);
    try o.read(&s.engine);
    try equal(1, o.count(9));
    while (s.engine.where().? < 2200) s.engine.render(&buf);
    try o.read(&s.engine);
    try equal(0, o.count(9));
}
test "a channel sets level and side, and solo silences the others" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const buf = try alloc.alloc(Pair, 24000);
    defer alloc.free(buf);
    s.toggle();
    const channel = s.strip().channel;
    channel.set(1, 100);
    s.engine.render(buf);
    var sides = sig.both(0);
    for (buf) |x| sides += x * x;
    try equal(0, sides[0]);
    try expect(sides[1] > 1);
    try s.addStrip(.synth);
    s.strips.items[1].channel.set(3, 1);
    s.balance();
    for (0..2) |_| s.engine.render(buf);
    try expect(energy(buf) < 0.0001);
    s.strips.items[1].channel.set(3, 0);
    s.balance();
    s.engine.render(buf);
    try expect(energy(buf) > 1);
}

const Project = @import("../app/project.zig");
/// The drum rack of a track.
fn drumsOf(s: *const Session, strip: usize) *Module {
    for (s.patch.modules.items) |m| if (m.kind == .drums and s.stripOf(m.id) == strip) return m;
    unreachable;
}
test "the keys play the drums of a drum track, and the melody of a synth" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try equal(0, s.lane());
    try s.addStrip(.drums);
    try equal(Track.drum_lane, s.lane());
    // Only the drums of its clips sound.
    try s.newClip(s.open);
    try equal(0b0111, s.slot().?.clip.silent);
    try s.addStrip(.synth);
    try equal(0, s.lane());
    try s.newClip(s.open);
    try equal(0b1000, s.slot().?.clip.silent);
    // Every track remembers its own.
    s.nextLane();
    s.show(.{ .strip = 0, .scene = 0 });
    try equal(0, s.lane());
    s.show(.{ .strip = 2, .scene = 0 });
    try equal(1, s.lane());
}
test "a saved project comes back the same, and sounds the same" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    for (0..7) |_| try s.addStrip(.synth);
    try s.removeStrip(2);
    try s.addStrip(.drums);
    const rack_id = drumsOf(s, 7).id;
    try s.setPad(rack_id, 4, null);
    try s.setPad(rack_id, 9, .ton618);
    try expect(s.patch.onPad(rack_id, 9).?.setNamed("RATIO", 777));
    try s.newClip(.{ .strip = 3, .scene = 4 });
    s.nextStyle(5);
    s.toggleSequencer();
    s.toggleLane(2);
    s.setLength(37);
    s.nextLane();
    try expect(s.slot().?.clip.add(.{ .start = 77, .length = 300, .lane = 2, .pitch = 61, .velocity = 99 }));
    s.launch(s.open);
    s.toggle();
    s.engine.tempo.store(97, .monotonic);
    first(s, .filter).set(0, 20);
    s.moveModule(first(s, .amp).id, 7, null);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    // Modules are numbered anew, so the second copy has to match the third.
    const second = try Project.write(alloc, t);
    defer alloc.free(second);
    const u = try Project.read(alloc, 48000, second);
    defer u.destroy();
    const third = try Project.write(alloc, u);
    defer alloc.free(third);
    try std.testing.expectEqualStrings(second, third);
    try equal(s.patch.modules.items.len, t.patch.modules.items.len);
    try equal(s.patch.cables.items.len, t.patch.cables.items.len);
    try equal(s.open, t.open);
    try equal(37, t.slot().?.clip.steps);
    try expect(t.patch.onPad(drumsOf(t, 7).id, 4) == null);
    try equal(777, t.patch.onPad(drumsOf(t, 7).id, 9).?.get(19));
    try equal(s.slot().?.clip.silent, t.slot().?.clip.silent);
    try equal(s.slot().?.clip.notes()[0], t.slot().?.clip.notes()[0]);
    var a: [4096]Pair = undefined;
    var b: [4096]Pair = undefined;
    s.toggle();
    t.toggle();
    for (0..12) |_| {
        s.engine.render(&a);
        t.engine.render(&b);
        for (a, b) |x, y| try std.testing.expectApproxEqAbs(x[0], y[0], 0.0001);
    }
}
test "modules keep their numbers in a file, so that each circuit has the same parts again" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    // The first ones go, and a new one comes to stand before the others.
    for ([_]usize{ 0, 0 }) |_| try s.removeModule(s.places.items[1].id);
    try s.addStrip(.synth);
    const own = s.strip().module.id;
    _ = try s.load(s.open.strip, .{ .ready = .redwood }, null);
    const early = try s.addModule(.delay, 0);
    s.moveModule(early.id, 0, s.places.items[0].id);
    s.launch(.{ .strip = 0, .scene = 0 });
    try s.newClip(.{ .strip = s.open.strip, .scene = 0 });
    s.slot().?.clip.sequencer = true;
    s.dress();
    s.launch(s.open);
    s.engine.playing.store(false, .release);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    for (s.places.items, t.places.items) |x, y| {
        try equal(x, y);
        try equal(s.patch.find(x.id).?.kind, t.patch.find(y.id).?.kind);
    }
    try expect(t.stripOf(t.patch.find(own).?.id) != null);
    // No number is there twice, and new modules get others.
    for (t.patch.modules.items, 0..) |m, i| for (t.patch.modules.items[0..i]) |o| try expect(m.id != o.id);
    const more = try t.addModule(.delay, 0);
    for (t.patch.modules.items) |m| try expect(m == more or m.id < more.id);
    try t.removeModule(more.id);
    var a: [4096]Pair = undefined;
    var b: [4096]Pair = undefined;
    s.toggle();
    t.toggle();
    for (0..24) |_| {
        s.engine.render(&a);
        t.engine.render(&b);
        for (a, b) |x, y| try std.testing.expectApproxEqAbs(x[0], y[0], 0.0001);
    }
    try expect(energy(&a) > 0.001);
    // Whoever writes odd numbers gets others.
    const odd = try std.mem.replaceOwned(u8, alloc, text, "\"output\":", "\"output\":4000000000");
    defer alloc.free(odd);
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, odd));
}
test "opening a project while another one plays" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.sending.store(true, .release);
    try s.addStrip(.synth);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    s.toggle();
    var o = Outside{};
    var buf: [512]Pair = undefined;
    for (0..60) |_| s.engine.render(&buf);
    try o.read(&s.engine);
    try s.become(try Project.read(alloc, 48000, text));
    for (0..3) |_| s.engine.render(&buf);
    try o.read(&s.engine);
    for (0..16) |c| try equal(0, o.count(c));
    try expect(s.engine.where() == null);
    s.toggle();
    for (0..60) |_| s.engine.render(&buf);
    try expect(energy(&buf) > 0.01);
    s.engine.collect();
    try equal(1, s.engine.plans.items.len);
}
test "a damaged file is refused and nothing leaks" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try s.addStrip(.synth);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, ""));
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, text[0 .. text.len / 2]));
    var random = std.Random.DefaultPrng.init(5);
    const r = random.random();
    const copy = try alloc.dupe(u8, text);
    defer alloc.free(copy);
    var opened: usize = 0;
    var buf: [256]Pair = undefined;
    for (0..150) |_| {
        @memcpy(copy, text);
        // Another digit is still valid JSON, which gets further than noise.
        for (0..r.intRangeAtMost(usize, 1, 6)) |_| {
            const i = r.uintLessThan(usize, copy.len);
            const from = std.mem.findAnyPos(u8, copy, i, "0123456789") orelse continue;
            copy[from] = r.intRangeAtMost(u8, '0', '9');
        }
        const t = Project.read(alloc, 48000, copy) catch |e| {
            try expect(e == error.NotAProject or e == error.NewerVersion);
            continue;
        };
        defer t.destroy();
        opened += 1;
        t.toggle();
        for (0..3) |_| t.engine.render(&buf);
        for (buf) |x| try expect(@reduce(.Max, @abs(x)) <= 1);
    }
    try expect(opened > 10);
}
test "every setting of a module has a name of its own, because files use it" {
    for (std.enums.values(Module.Kind)) |kind| {
        const params = Module.describe(kind).params;
        for (params, 0..) |a, i| for (params[i + 1 ..]) |b| {
            errdefer std.debug.print("{t}: {s}\n", .{ kind, a.name });
            try expect(!std.mem.eql(u8, a.name, b.name));
        };
    }
}

test "a track that joins late starts with the current bar and not with the past" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.tempo.store(120, .monotonic);
    s.toggle();
    var buf: [1000]Pair = undefined;
    for (0..310) |_| s.engine.render(&buf); // bars are 96 buffers long
    try s.addStrip(.synth);
    s.engine.render(&buf);
    const t = s.strip().module.state.track;
    try equal(3 * Track.bar, t.began.load(.monotonic));
    try equal(0, t.current.load(.monotonic));
    try equal(0, t.total);
    try expect(t.next > 3);
}

test "skipping voices that nobody hears does not change what is heard" {
    // The second rack listens to every oscillator and filter all the time,
    // through a mix whose output is turned down.
    const kinds = [_]Module.Kind{ .analog, .fm, .space, .wavetable, .terrain, .granular, .string };
    for (kinds) |kind| {
        var outs: [2][]Pair = undefined;
        for (&outs) |*o| o.* = try alloc.alloc(Pair, 24000);
        defer for (outs) |o| alloc.free(o);
        for (&outs, 0..) |*o, watched| {
            var r = Rig.init(48000);
            defer r.deinit();
            const track = try r.patch.add(.track);
            const voices = try r.patch.add(.voices);
            const osc = try r.patch.add(kind);
            const filter = try r.patch.add(.filter);
            const amp = try r.patch.add(.amp);
            const adsr = try r.patch.add(.adsr);
            const out = try r.patch.add(.out);
            const spy = try r.patch.add(.mix);
            spy.set(0, 0);
            adsr.set(3, 30);
            try r.patch.connect(track, 0, voices, 0);
            for ([_]u8{ 0, 1 }) |j| try r.patch.connect(voices, j, osc, j);
            try r.patch.connect(voices, 1, adsr, 0);
            try r.patch.connect(osc, 0, filter, 0);
            try r.patch.connect(filter, 0, amp, 0);
            try r.patch.connect(adsr, 0, amp, 1);
            try r.patch.connect(amp, 0, out, 0);
            if (watched == 1) {
                try r.patch.connect(osc, 0, spy, 0);
                try r.patch.connect(filter, 0, spy, 0);
                try r.patch.connect(spy, 0, out, 0);
            }
            try r.engine.publish(&r.patch);
            // Each voice is new, so nothing runs before its first note but
            // the oscillator's own phase.
            _ = r.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = 100 });
            _ = r.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 64, .velocity = 100 });
            r.engine.render(o.*[0..8000]);
            _ = r.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57, .velocity = 0 });
            r.engine.render(o.*[8000..]);
            const idle = osc.out[0].audio.data[7][0];
            if (watched == 0) try equal(sig.both(0), idle);
        }
        try expect(energy(outs[0]) > 0.1);
        for (outs[0], outs[1]) |x, y| {
            errdefer std.debug.print("{t}\n", .{kind});
            try expect(@reduce(.Max, @abs(x - y)) < 0.00001);
        }
    }
}

/// A drum rack that is fed by hand.
const Drums = struct {
    rig: Rig,
    rack: *Module,
    in: *Module.Inputs,
    notes: *sig.Notes,
    pads: [@import("drum.zig").pads]?*Module = @splat(null),
    fn init() !Drums {
        var rig = Rig.init(48000);
        const rack = try rig.patch.add(.drums);
        const in = try alloc.create(Module.Inputs);
        const notes = try alloc.create(sig.Notes);
        notes.* = .{};
        in.count = @splat(0);
        in.voices = 1;
        in.rewired = false;
        in.asleep = 0;
        in.notes[0] = notes;
        in.note_count = 1;
        return .{ .rig = rig, .rack = rack, .in = in, .notes = notes };
    }
    fn deinit(d: *Drums) void {
        alloc.destroy(d.in);
        alloc.destroy(d.notes);
        d.rig.deinit();
    }
    fn put(d: *Drums, pad: u8, kind: Module.Kind) !*Module {
        d.pads[pad] = (try d.rig.patch.setPad(d.rack, pad, kind)).?;
        return d.pads[pad].?;
    }
    /// One block, with these notes on its first frame.
    fn run(d: *Drums, keys: []const u7) f32 {
        d.notes.count = 0;
        for (keys) |k| _ = d.notes.push(.{ .frame = 0, .on = true, .lane = Track.drum_lane, .pitch = k, .velocity = 100, .drum = true });
        d.in.pads = &d.pads;
        d.rack.process(d.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64 }, 0, 64);
        return energy(d.rack.out[0].audio.data[0][0..64]);
    }
};
test "every drum synth sounds on a pad and falls silent by itself" {
    for (std.enums.values(Module.Kind)) |kind| {
        if (Module.synthOf(kind) == null) continue;
        var d = try Drums.init();
        defer d.deinit();
        const m = try d.put(3, kind);
        errdefer std.debug.print("{t}\n", .{kind});
        // Other keys leave it alone.
        for (0..20) |_| try equal(0, d.run(&.{38}));
        var sum = d.run(&.{39});
        for (0..300) |_| sum += d.run(&.{});
        try expect(sum > 1);
        for (0..48000 * 20 / 64) |_| {
            _ = d.run(&.{});
            if (!m.state.drum.awake) break;
        } else return error.NeverSilent;
        try equal(0, d.run(&.{}));
        // And again, as loud as before.
        var second = d.run(&.{39});
        for (0..300) |_| second += d.run(&.{});
        try expect(second > sum * 0.3);
    }
}
test "every model of Butterfly Nest sounds on a pad and falls silent by itself" {
    for (0..28) |model| {
        var d = try Drums.init();
        defer d.deinit();
        const m = try d.put(3, .butterfly_nest);
        m.set(0, @intCast(model));
        errdefer std.debug.print("{d}\n", .{model});
        var sum = d.run(&.{39});
        for (0..300) |_| sum += d.run(&.{});
        try expect(sum > 1);
        for (0..48000 * 20 / 64) |_| {
            _ = d.run(&.{});
            if (!m.state.drum.awake) break;
        } else return error.NeverSilent;
    }
}
test "a hit silences the other pads of its choke group" {
    for ([_]i32{ 0, 2 }) |group| {
        var d = try Drums.init();
        defer d.deinit();
        const open = try d.put(10, .monster_hat);
        const closed = try d.put(6, .monster_hat);
        d.rack.set(32 + 10, group);
        d.rack.set(32 + 6, group);
        _ = d.run(&.{46});
        for (0..60) |_| _ = d.run(&.{});
        try expect(open.state.drum.awake);
        _ = d.run(&.{42});
        for (0..12) |_| _ = d.run(&.{});
        try equal(group == 0, open.state.drum.awake);
        try expect(closed.state.drum.awake);
        // The choked pad plays again.
        try expect(d.run(&.{46}) > 0.001);
        try expect(open.state.drum.awake);
    }
}
test "level and side of a pad, and a pad that is hit with the mouse" {
    var d = try Drums.init();
    defer d.deinit();
    _ = try d.put(0, .butterfly_fm);
    d.rack.set(16, -100);
    _ = d.rack.poked.fetchOr(1, .monotonic);
    var side = Pair{ 0, 0 };
    for (0..100) |_| {
        _ = d.run(&.{});
        for (d.rack.out[0].audio.data[0]) |x| side += @abs(x);
    }
    try expect(side[0] > 1 and side[1] == 0);
    d.rack.set(0, 0);
    for (0..50) |_| _ = d.run(&.{});
    try expect(d.run(&.{36}) < 0.0001);
}
test "a drum synth on its own takes notes of its key, and a gate" {
    const m = try Module.create(alloc, .mutant_snare, 1, 48000);
    defer m.release();
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    h.in.count = @splat(0);
    h.in.count[1] = 1;
    h.hold(1, 0, 0);
    h.run(m, 1, 64);
    try equal(0, energy(m.out[0].audio.data[0][0..64]));
    h.hold(1, 0, 1);
    h.run(m, 1, 64);
    try expect(energy(m.out[0].audio.data[0][0..64]) > 0);
    try expect(m.state.drum.awake);
}
test "a drum rack takes its pads along, and swapping one during playback is safe" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const rack = first(s, .drums);
    const count = s.patch.modules.items.len;
    s.toggle();
    var buf: [512]Pair = undefined;
    var random = std.Random.DefaultPrng.init(9);
    for (0..300) |i| {
        s.engine.render(&buf);
        for (buf) |x| try expect(@reduce(.Max, @abs(x)) <= 1);
        const r = random.random();
        if (i % 5 == 0) try s.setPad(rack.id, r.uintLessThan(u8, 16), if (r.boolean()) r.enumValue(@import("drums").Kind) else null);
        if (i % 7 == 0) _ = rack.poked.fetchOr(r.int(u16), .monotonic);
    }
    for (0..16) |i| try s.setPad(rack.id, @intCast(i), .vampyre);
    try equal(count, s.patch.modules.items.len);
    try s.removeModule(rack.id);
    try equal(count - 17, s.patch.modules.items.len);
    for (0..3) |_| s.engine.render(&buf);
}
test "a pad that is hit wakes a rack that rests" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var buf: [4096]Pair = undefined;
    for (0..150) |_| s.engine.render(&buf);
    try expect(s.engine.quiet > 10);
    _ = first(s, .drums).poked.fetchOr(1, .monotonic);
    s.engine.render(&buf);
    try expect(energy(&buf) > 0.01);
}
test "an LFO keeps its rate, starts again with a gate, and follows the song when it is in time with it" {
    var r = Rig.init(48000);
    defer r.deinit();
    const m = try r.patch.add(.lfo);
    const gate = try r.patch.add(.delay);
    const out = try r.patch.add(.out);
    out.set(0, 100);
    m.set(0, 2); // a ramp from -1 to 1
    m.set(2, 400);
    try r.patch.connect(m, 0, out, 0);
    try r.patch.connect(gate, 0, m, 0);
    // The gate opens after half a second. A cycle is a quarter of one.
    gate.set(0, 1000);
    const line = gate.state.delay.line;
    @memset(line[line.len - 48000 + 25000 ..][0..1000], sig.both(1));
    try r.engine.publish(&r.patch);
    const buf = try alloc.alloc(Pair, 48000);
    defer alloc.free(buf);
    r.engine.render(buf);
    for ([_][2]usize{ .{ 3000, 3000 }, .{ 15000, 3000 }, .{ 25000, 0 }, .{ 31000, 6000 }, .{ 40000, 3000 } }) |x| {
        try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(x[1])) / 6000 - 1, buf[x[0]][0], 0.002);
    }
    // One bar in four beats, whatever happened before.
    m.set(1, 7);
    r.engine.tempo.store(120, .monotonic);
    r.engine.playing.store(true, .release);
    r.engine.render(buf[0..500]);
    r.engine.render(buf);
    for ([_]usize{ 0, 12000, 47000 }) |i| try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(i + 500)) / 48000 - 1, buf[i][0], 0.0005);
}
test "a transient stage lifts the start of a sound, and says when it was hit" {
    var r = Rig.init(48000);
    defer r.deinit();
    const source = try r.patch.add(.delay);
    const m = try r.patch.add(.transient);
    const out = try r.patch.add(.out);
    out.set(0, 100);
    m.set(0, 100);
    source.set(0, 1000);
    const line = source.state.delay.line;
    @memset(line[line.len - 48000 + 10000 ..], sig.both(0.2));
    try r.patch.connect(source, 0, m, 0);
    try r.patch.connect(m, 0, out, 0);
    try r.engine.publish(&r.patch);
    const buf = try alloc.alloc(Pair, 47000);
    defer alloc.free(buf);
    r.engine.render(buf[0..10000]);
    try equal(0, energy(buf[0..10000]));
    r.engine.render(buf[0..128]);
    try expect(buf[127][0] > 0.5);
    try expect(m.out[1].cv.data[0][63] > 0.6);
    r.engine.render(buf[0..36000]);
    try std.testing.expectApproxEqAbs(0.2, buf[35999][0], 0.002);
    try expect(m.out[1].cv.data[0][0] < 0.05);
}
test "a chip plays its chord step by step, and starts it again with each gate" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .chip, 1, 48000);
    defer m.release();
    try expect(m.setNamed("CHORD", 3)); // an octave up on every other step
    try expect(m.setNamed("SEQ HZ", 10));
    h.in.count = @splat(0);
    h.in.count[0] = 1;
    h.in.count[1] = 1;
    h.hold(0, 0, 0);
    for (0..2) |_| {
        h.hold(1, 0, 0);
        h.run(m, 1, 64);
        h.hold(1, 0, 1);
        // How often the wave rises in each step of 4800 frames.
        var rises: [2]f32 = @splat(0);
        var last: f32 = 0;
        for (0..150) |block| {
            h.run(m, 1, 64);
            for (m.out[0].audio.data[0]) |x| {
                if (last <= 0 and x[0] > 0) rises[block / 75] += 1;
                last = x[0];
            }
        }
        try std.testing.expectApproxEqAbs(26, rises[0], 2);
        try std.testing.expectApproxEqAbs(52, rises[1], 2);
        // Off the start of the sequence, so that the next gate has to go back.
        for (0..40) |_| h.run(m, 1, 64);
    }
}
test "each operator of the arcade FM fades by itself, and all of them end with the gate" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .arcade, 1, 48000);
    defer m.release();
    try expect(m.setNamed("ALGO", 7)); // all four side by side
    try expect(m.setNamed("RELEASE", 20));
    for (1..5) |i| {
        var name: [8]u8 = undefined;
        try expect(m.setNamed(try std.fmt.bufPrint(&name, "SUS {d}", .{i}), if (i == 4) 100 else 0));
        try expect(m.setNamed(try std.fmt.bufPrint(&name, "DEC MS {d}", .{i}), 50));
    }
    const loud = struct {
        fn f(hand: *Hand, x: *Module, blocks: usize) f32 {
            var sum: f32 = 0;
            for (0..blocks) |_| {
                hand.run(x, 1, 64);
                sum += energy(&x.out[0].audio.data[0]);
            }
            return sum / @as(f32, @floatFromInt(blocks));
        }
    }.f;
    h.in.count = @splat(0);
    h.hold(0, 0, 0);
    // Without a gate it sounds all the time.
    h.in.count[0] = 1;
    _ = loud(h, m, 100);
    try expect(loud(h, m, 50) > 0.1);
    h.in.count[1] = 1;
    h.hold(1, 0, 0);
    h.run(m, 1, 64);
    h.hold(1, 0, 1);
    const start = loud(h, m, 20);
    _ = loud(h, m, 60);
    const later = loud(h, m, 50);
    try expect(later > 0.1 and later < start * 0.6);
    h.hold(1, 0, 0);
    _ = loud(h, m, 30);
    try equal(0, loud(h, m, 20));
}
test "the filters of Z1 follow the cutoff, and are silent soon after their input" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    for (0..20) |model| {
        const m = try Module.create(alloc, .z1_filter, 1, 48000);
        defer m.release();
        m.set(0, @intCast(model));
        m.set(2, 18000);
        m.set(3, 100);
        h.in.count = @splat(0);
        h.in.count[0] = 1;
        var random = std.Random.DefaultPrng.init(4);
        for (0..200) |_| {
            for (&h.in.values[0][0]) |*x| x.* = sig.both(random.random().float(f32) - 0.5);
            h.run(m, 1, 64);
            for (m.out[0].audio.data[0]) |x| try expect(@reduce(.Max, @abs(x)) < 1.6);
        }
        h.hold(0, 0, 0);
        for (0..400) |_| h.run(m, 1, 64);
        try equal(0, energy(&m.out[0].audio.data[0]));
        // Sound comes through again.
        for (0..20) |_| {
            for (&h.in.values[0][0]) |*x| x.* = sig.both(random.random().float(f32) - 0.5);
            h.run(m, 1, 64);
        }
        try expect(energy(&m.out[0].audio.data[0]) > 0.01);
    }
}
test "a track sounds through each effect, and after it has gone" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.playing.store(true, .release);
    // Longer than the one that comes latest.
    const buf = try alloc.alloc(Pair, 12000);
    defer alloc.free(buf);
    for (std.enums.values(Module.Kind)) |kind| {
        if (!Module.inserts(kind)) continue;
        const m = try s.addModule(kind, 0);
        errdefer std.debug.print("{t}\n", .{kind});
        s.engine.render(buf);
        try expect(energy(buf) > 0.0001);
        for (buf) |x| try expect(@reduce(.Max, @abs(x)) <= 1);
        try equal(1, m.out[0].count());
        try s.removeModule(m.id);
        s.engine.render(buf[0..3000]);
        try expect(energy(buf[0..3000]) > 0.0001);
        s.engine.collect();
    }
}
test "a compressor is ducked through its side jack, and says by how much" {
    var r = Rig.init(48000);
    defer r.deinit();
    const quiet = try r.patch.add(.delay);
    const loud = try r.patch.add(.delay);
    const m = try r.patch.add(.compressor);
    const out = try r.patch.add(.out);
    out.set(0, 100);
    for ([_]*Module{ quiet, loud }, [_]f32{ 0.05, 1 }) |d, level| {
        d.set(0, 1000);
        const line = d.state.delay.line;
        for (line, 0..) |*x, i| x.* = sig.both(if (i / 24 % 2 == 0) level else -level);
    }
    for ([_][]const u8{ "MAKEUP", "KNEE" }) |name| try expect(m.setNamed(name, 0));
    try expect(m.setNamed("THRESH", -200));
    try r.patch.connect(quiet, 0, m, 0);
    try r.patch.connect(m, 0, out, 0);
    try r.engine.publish(&r.patch);
    const buf = try alloc.alloc(Pair, 20000);
    defer alloc.free(buf);
    r.engine.render(buf);
    const before_it = energy(buf[15000..]);
    try r.patch.connect(loud, 0, m, 1);
    try r.engine.publish(&r.patch);
    r.engine.render(buf);
    try expect(energy(buf[15000..]) < before_it * 0.1);
    try std.testing.expectApproxEqAbs(15.0 / 24.0, m.out[1].cv.data[0][0], 0.05);
}
test "effects keep their settings and their place in a saved project" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.addModule(.eq8, 0);
    try expect(m.setNamed("FREQ 7", 4321));
    try expect(m.setNamed("TYPE 7", 5));
    m.off.store(true, .monotonic);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    const same = for (other.patch.modules.items) |x| {
        if (x.kind == .eq8) break x;
    } else return error.Lost;
    for (0..Module.describe(.eq8).params.len) |i| try equal(m.get(i), same.get(i));
    try expect(same.off.load(.monotonic));
    try equal(s.patch.cables.items.len, other.patch.cables.items.len);
}
test "an effect that is off lets the sound through unchanged, and changes over without a click" {
    var r = Rig.init(48000);
    defer r.deinit();
    const source = try r.patch.add(.delay);
    const m = try r.patch.add(.utility);
    const out = try r.patch.add(.out);
    out.set(0, 100);
    // A steady level, so that any step is the switch.
    source.set(0, 1000);
    @memset(source.state.delay.line, sig.both(0.25));
    try expect(m.setNamed("GAIN DB", -120));
    try r.patch.connect(source, 0, out, 0);
    try r.engine.publish(&r.patch);
    var plain: [4800]Pair = undefined;
    r.engine.render(&plain);
    r.patch.disconnect(r.patch.cables.items[r.patch.cables.items.len - 1]);
    try r.patch.connect(source, 0, m, 0);
    try r.patch.connect(m, 0, out, 0);
    try r.engine.publish(&r.patch);
    var buf: [9600]Pair = undefined;
    r.engine.render(&buf);
    const on = buf[9599][0];
    try expect(on < plain[4799][0] * 0.5);
    m.off.store(true, .monotonic);
    r.engine.render(&buf);
    try std.testing.expectApproxEqAbs(plain[4799][0], buf[9599][0], 1e-4);
    var last = on;
    for (buf) |x| {
        try expect(@abs(x[0] - last) < 0.01);
        last = x[0];
    }
}
test "a loaded sample is saved with the project, on a pad and on its own" {
    const Own = @import("drums").Wolf16.Own;
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var x: [5000]f32 = undefined;
    for (&x, 0..) |*y, i| y.* = @sin(@as(f32, @floatFromInt(i)) * 0.07);
    const alone = try s.addModule(.wolf16, 0);
    Session.setSample(alone, try Own.init(alloc, "Kuh \"Elsa\"", 44100, &x));
    try expect(alone.setNamed("DRIVE", 77));
    const kit = for (s.patch.modules.items) |m| {
        if (m.kind == .drums) break m;
    } else return error.NoKit;
    try s.setPad(kit.id, 5, .wolf16);
    Session.setSample(s.patch.onPad(kit.id, 5).?, try Own.init(alloc, "Pad", 32000, x[0..1000]));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    const again = try Project.write(alloc, other);
    defer alloc.free(again);
    // Modules get new numbers, but there are as many letters or nearly.
    try expect(@abs(@as(i64, @intCast(text.len)) - @as(i64, @intCast(again.len))) < 200);
    var found: usize = 0;
    for (other.patch.modules.items) |m| if (Session.sampler(m)) |w| if (w.latest) |own| {
        found += 1;
        const from = Session.sampler(if (m.parent == 0) alone else s.patch.onPad(kit.id, 5).?).?.latest.?;
        try std.testing.expectEqualStrings(from.name(), own.name());
        try std.testing.expectEqualSlices(i16, from.sample.data, own.sample.data);
        // The sixteen bits that the other models read come back as well.
        try std.testing.expectEqualSlices(i16, from.sample.clean, own.sample.clean);
        try expect(!std.mem.eql(i16, own.sample.data, own.sample.clean));
        try equal(from.sample.rate, own.sample.rate);
        try equal(@as(i32, @backingInt(@import("drums").Wolf16.Source.own)), m.get(0));
        if (m.parent == 0) try equal(77, m.get(for (Module.describe(.wolf16).params, 0..) |p, i| {
            if (std.mem.eql(u8, p.name, "DRIVE")) break i;
        } else unreachable)) else try equal(5, m.pad);
    };
    try equal(2, found);
    // A damaged sample does not get in.
    for ([_][2][]const u8{ .{ "\"pcm\":\"", "\"pcm\":\"*" }, .{ "\"samples\":5000", "\"samples\":5999" }, .{ "\"rate\":44100", "\"rate\":0" }, .{ "\"rate\":44100,\"samples\":5000,\"data\":\"", "\"rate\":44100,\"samples\":5000,\"data\":\"*" } }) |swap| {
        const bad = try std.mem.replaceOwned(u8, alloc, text, swap[0], swap[1]);
        defer alloc.free(bad);
        try expect(!std.mem.eql(u8, bad, text));
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, bad));
    }
}
test "a sound of two sides is saved with the song, alone and in a pack, and a sound of one as it always was" {
    const Wolf = @import("drums").Wolf16;
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var sides: [2][5000]f32 = undefined;
    for (&sides[0], &sides[1], 0..) |*a, *b, i| {
        a.* = @sin(@as(f32, @floatFromInt(i)) * 0.07);
        b.* = 0.4 * @sin(@as(f32, @floatFromInt(i)) * 0.031);
    }
    const alone = try s.addModule(.wolf16, 0);
    Session.setSample(alone, try Wolf.Own.init(alloc, "One", 44100, &sides[0]));
    {
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try expect(std.mem.find(u8, text, "\"right") == null);
        try expect(std.mem.find(u8, text, "\"symbiosis\":30") == null);
        const one = try Project.writePreset(alloc, s, alone.id);
        defer alloc.free(one);
        try expect(std.mem.startsWith(u8, one, "{\"symbiosis_preset\":1,"));
    }
    Session.sampler(alone).?.load(try Wolf.Own.pair(alloc, "Two", 44100, &sides[0], &sides[1]));
    const many = try s.addModule(.wolf16, 0);
    const own = try Wolf.Own.pair(alloc, "Key", 32000, sides[1][0..900], sides[0][0..900]);
    defer own.destroy();
    Session.setPack(many, try .create(alloc, &.{ .{ .own = own, .high = 59 }, .{ .own = Session.sampler(alone).?.latest.?, .low = 60 } }));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.find(u8, text, "\"symbiosis\":30") != null);
    const preset = try Project.writePreset(alloc, s, alone.id);
    defer alloc.free(preset);
    try expect(std.mem.startsWith(u8, preset, "{\"symbiosis_preset\":5,"));
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    const same = struct {
        fn f(a: *const Wolf.Own, b: *const Wolf.Own) !void {
            for ([_]*const Wolf.Own{ a, a.right.? }, [_]*const Wolf.Own{ b, b.right.? }) |x, y| {
                try std.testing.expectEqualSlices(i16, x.sample.clean, y.sample.clean);
                try std.testing.expectEqualSlices(i16, x.sample.data, y.sample.data);
            }
            try std.testing.expectEqualSlices(u8, &a.sample.outline, &b.sample.outline);
        }
    }.f;
    var found: usize = 0;
    for (other.patch.modules.items) |m| if (Session.sampler(m)) |w| if (w.latest) |x| {
        found += 1;
        if (w.pack.raw) |p| {
            try equal(2, p.zones.len);
            for (p.zones, Session.sampler(many).?.pack.raw.?.zones) |*a, *b| try same(b.own, a.own);
        } else try same(Session.sampler(alone).?.latest.?, x);
    };
    try equal(2, found);
    // The other side has to fit the one that is there.
    for ([_][2][]const u8{ .{ "\"right\":\"", "\"right\":\"*" }, .{ "\"right\":\"", "\"right\":\"AAAA" }, .{ "\"right_pcm\":\"", "\"right_pcm\":\"AAAA" } }) |swap| {
        const bad = try std.mem.replaceOwned(u8, alloc, text, swap[0], swap[1]);
        defer alloc.free(bad);
        try expect(!std.mem.eql(u8, bad, text));
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, bad));
    }
}
test "each model of the sampler reads the sound in its own way, and a hit can say where to begin" {
    const Wolf16 = @import("drums").Wolf16;
    const w = try alloc.create(Wolf16);
    defer alloc.destroy(w);
    w.* = .{};
    w.prepare(48000);
    var x: [16000]f32 = undefined;
    for (&x, 0..) |*y, i| y.* = 0.02 * @sin(@as(f32, @floatFromInt(i)) * 0.05);
    w.load(try .init(alloc, "Quiet", 32000, &x));
    defer w.deinit();
    w.parameters = .{ .source = .own, .drive = 0, .drop = 0, .cutoff = 1, .resonance = 0, .decay = 5000 };
    var heard: [std.enums.values(Wolf16.Model).len][4000]f64 = undefined;
    for (std.enums.values(Wolf16.Model), &heard) |model, *out| {
        w.reset();
        w.parameters.model = model;
        w.trigger(1);
        var most: f64 = 0;
        for (out) |*y| {
            y.* = w.next()[0];
            try expect(std.math.isFinite(y.*) and @abs(y.*) < 1);
            most = @max(most, @abs(y.*));
        }
        try expect(most > 0.005);
    }
    // No two of them give the same.
    for (heard, 0..) |a, i| for (heard[i + 1 ..]) |b| {
        var apart: f64 = 0;
        for (a, b) |p, q| apart += @abs(p - q);
        try expect(apart > 0.01);
    };
    w.parameters.model = .console;
    w.reset();
    w.triggerAs(1, .{ .offset = 50 });
    try equal(7999, w.voices[0].position);
    w.triggerAs(1, .{ .offset = 50, .backwards = true });
    try equal(15999, w.voices[0].position);
    _ = w.next();
    try expect(w.voices[0].position < 15999);
    // Without a cue it is the knobs that say.
    w.trigger(1);
    try equal(0, w.voices[0].position);
}
/// A sampler by itself, with a tone of 480 Hz that lasts for a second.
const Pipe = struct {
    m: *Module,
    in: *Module.Inputs,
    notes: *sig.Notes,
    fn init() !Pipe {
        const m = try Module.create(alloc, .wolf16, 1, 48000);
        const x = try alloc.alloc(f32, 48000);
        defer alloc.free(x);
        for (x, 0..) |*y, i| y.* = 0.5 * @sin(std.math.tau * 0.01 * @as(f32, @floatFromInt(i % 100)));
        Session.setSample(m, try .init(alloc, "Tone", 48000, x));
        const in = try alloc.create(Module.Inputs);
        const notes = try alloc.create(sig.Notes);
        notes.* = .{};
        in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        in.notes[0] = notes;
        return .{ .m = m, .in = in, .notes = notes };
    }
    fn deinit(p: Pipe) void {
        p.m.release();
        alloc.destroy(p.in);
        alloc.destroy(p.notes);
    }
    fn key(p: Pipe, on: bool, pitch: u7, lane: u2) void {
        _ = p.notes.push(.{ .frame = 0, .on = on, .lane = lane, .pitch = pitch, .velocity = 100, .drum = lane == Track.drum_lane });
    }
    /// The next 9600 frames. The notes come with the first block.
    fn hear(p: Pipe) [9600]f32 {
        var heard: [9600]f32 = undefined;
        for (0..150) |n| {
            p.m.process(p.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 }, 0, 64);
            for (heard[n * 64 ..][0..64], p.m.out[0].audio.data[0]) |*y, x| y.* = x[0];
            p.notes.clear();
        }
        return heard;
    }
    /// How much of a frequency there is, after the beginning.
    fn strength(heard: *const [9600]f32, hz: f32) f32 {
        var sum: [2]f32 = @splat(0);
        for (heard[4800..], 0..) |v, i| {
            const t = std.math.tau * @mod(hz * @as(f32, @floatFromInt(i)) / 48000, 1);
            sum[0] += v * @cos(t);
            sum[1] += v * @sin(t);
        }
        return @sqrt(sum[0] * sum[0] + sum[1] * sum[1]) / 2400;
    }
    fn silence(p: Pipe) !void {
        _ = p.hear();
        for (p.hear()) |x| try equal(0, x);
    }
};
test "a sampler plays each key at its pitch, and a chord on as many voices" {
    const p = try Pipe.init();
    defer p.deinit();
    for ([_]u7{ 60, 72, 48, 67, 41, 84 }) |key| {
        p.key(true, key, 0);
        const hz = 480 * @exp2((@as(f32, @floatFromInt(key)) - 60) / 12);
        const heard = p.hear();
        errdefer std.debug.print("key {d}\n", .{key});
        const loud = Pipe.strength(&heard, hz);
        try expect(loud > 0.2);
        for ([_]f32{ 0.5, 2 }) |off| try expect(Pipe.strength(&heard, hz * off) < 0.1 * loud);
        p.key(false, key, 0);
        try p.silence();
    }
    // The same key in two lanes is two notes, and each ends on its own.
    const chord = [_]struct { u7, u2, f32 }{ .{ 60, 0, 480 }, .{ 64, 2, 604.8 }, .{ 67, 2, 719.2 }, .{ 48, 1, 240 }, .{ 60, 2, 480 } };
    for (chord) |x| p.key(true, x[0], x[1]);
    var heard = p.hear();
    for (chord) |x| try expect(Pipe.strength(&heard, x[2]) > 0.1);
    p.key(false, 64, 2);
    p.key(false, 60, 2);
    heard = p.hear();
    for (chord) |x| try expect((Pipe.strength(&heard, x[2]) > 0.1) == (x[0] != 64));
    // With one voice, a key takes the place of the one before, whose end is of
    // no use any more.
    p.in.rewired = true;
    _ = p.hear();
    p.in.rewired = false;
    try p.silence();
    try expect(p.m.setNamed("VOICES", 1));
    p.key(true, 60, 0);
    p.key(true, 72, 0);
    p.key(false, 60, 0);
    heard = p.hear();
    try expect(Pipe.strength(&heard, 480) < 0.02 and Pipe.strength(&heard, 960) > 0.2);
}
test "a sampler keeps the pitch of its sound for drums, one key, the gate, the mouse and its Fixed" {
    const p = try Pipe.init();
    defer p.deinit();
    for (0..6) |way| {
        errdefer std.debug.print("way {d}\n", .{way});
        switch (way) {
            0 => p.key(true, 72, Track.drum_lane),
            1 => {
                try expect(p.m.setNamed("KEY", 72));
                p.key(true, 71, 0);
                p.key(true, 72, 0);
            },
            2 => {
                try expect(p.m.setNamed("KEY", 0) and p.m.setNamed("PITCH", 1));
                p.key(true, 72, 0);
            },
            3 => {
                try expect(p.m.setNamed("PITCH", 0));
                p.m.poked.store(1, .monotonic);
            },
            4 => {
                p.in.count[1] = 1;
                for (&p.in.values[1][0]) |*x| x.* = sig.both(1);
            },
            // The other end of the gate.
            else => p.in.count[1] = 0,
        }
        const heard = p.hear();
        const loud = Pipe.strength(&heard, 480);
        try expect(if (way == 5) loud < 0.01 else loud > 0.2);
        for ([_]f32{ 240, 906, 960 }) |hz| try expect(Pipe.strength(&heard, hz) < 0.1 * 0.2);
        if (way == 4) continue;
        p.key(false, 72, if (way == 0) Track.drum_lane else 0);
        // Nobody lets go of the mouse, so that one plays to the end.
        if (way == 3) for (0..5) |_| {
            _ = p.hear();
        };
        try p.silence();
    }
    // On the pads, keys mean sounds.
    var d = try Drums.init();
    defer d.deinit();
    for ([_]u8{ 3, 9 }) |pad| {
        const m = try d.put(pad, .wolf16);
        const own = Session.sampler(p.m).?.latest.?;
        Session.setSample(m, try .restore(alloc, "Tone", 48000, own.sample.data.len, own.bytes));
        // They are there, but nobody sees them.
        try expect(m.setNamed("PITCH", 0) and m.setNamed("VOICES", 8));
        var heard: [9600]f32 = undefined;
        for (0..150) |n| {
            _ = d.run(if (n == 0) &.{36 + @as(u7, @intCast(pad))} else &.{});
            for (heard[n * 64 ..][0..64], d.rack.out[0].audio.data[0]) |*y, x| y.* = x[0];
        }
        try expect(Pipe.strength(&heard, 480) > 0.2);
        d.rack.poked.store(0, .monotonic);
        m.state.drum.synth.reset();
    }
}
test "a sampler waits through the pauses of its sound" {
    const p = try Pipe.init();
    defer p.deinit();
    const x = try alloc.alloc(f32, 96000);
    defer alloc.free(x);
    // Longer than the other drums get to say that they are done.
    for (x, 0..) |*y, i| y.* = if (i < 72000) 0 else 0.5 * @sin(std.math.tau * 0.01 * @as(f32, @floatFromInt(i % 100)));
    Session.setSample(p.m, try .init(alloc, "Late", 48000, x));
    p.key(true, 60, 0);
    var heard: [9600]f32 = undefined;
    for (0..9) |k| {
        heard = p.hear();
        try expect((Pipe.strength(&heard, 480) > 0.2) == (k == 8 or k == 7));
    }
}
test "a song from before samplers had a pitch for each key still plays them at one" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.addModule(.wolf16, 0);
    try expect(m.setNamed("PITCH", 0) and m.setNamed("VOICES", 5) and m.setNamed("TUNE", 30));
    const now = try Project.write(alloc, s);
    defer alloc.free(now);
    var old: []u8 = try alloc.dupe(u8, now);
    defer alloc.free(old);
    for ([_][]const u8{ "{\"name\":\"PITCH\",\"value\":0},", "{\"name\":\"VOICES\",\"value\":5}," }) |x| {
        try equal(1, std.mem.count(u8, old, x));
        const next = try std.mem.replaceOwned(u8, alloc, old, x, "");
        alloc.free(old);
        old = next;
    }
    for ([_][]const u8{ now, old }, [_][2]i32{ .{ 0, 5 }, .{ 1, 1 } }) |text, want| {
        const other = try Project.read(alloc, 48000, text);
        defer other.destroy();
        const y = for (other.patch.modules.items) |y| {
            if (y.kind == .wolf16) break y;
        } else return error.NoSampler;
        for (Module.describe(.wolf16).params, 0..) |p, i| {
            const v = if (std.mem.eql(u8, p.name, "PITCH")) want[0] else if (std.mem.eql(u8, p.name, "VOICES")) want[1] else m.get(i);
            try equal(v, y.get(i));
        }
    }
}
test "samples can be loaded while another thread plays them" {
    const Own = @import("drums").Wolf16.Own;
    var d = try Drums.init();
    defer d.deinit();
    const m = try d.put(3, .wolf16);
    var stop = std.atomic.Value(bool).init(false);
    const player = try std.Thread.spawn(.{}, struct {
        fn f(x: *Drums, end: *std.atomic.Value(bool)) void {
            while (!end.load(.acquire)) _ = x.run(&.{39});
        }
    }.f, .{ &d, &stop });
    var x: [3000]f32 = undefined;
    for (0..400) |k| {
        for (&x, 0..) |*y, i| y.* = @sin(@as(f32, @floatFromInt(i * (k % 9 + 1))) * 0.03);
        Session.setSample(m, try Own.init(alloc, "New", 48000, x[0 .. 100 + k * 7]));
        try std.Thread.yield();
    }
    stop.store(true, .release);
    player.join();
    try expect(d.run(&.{39}) >= 0);
}
test "the audio input gives each jack its channels, and keeps the rack awake" {
    Inlet.prepare();
    const inlet = try alloc.create(Inlet);
    defer alloc.destroy(inlet);
    const size = 480;
    const long = 500 * size;
    for ([_]u32{ 1, 3, 4 }) |count| {
        inlet.* = .{};
        var r = Rig.init(48000);
        defer r.deinit();
        r.engine.inlet = inlet;
        defer r.engine.inlet = null;
        const in = try r.patch.add(.input);
        const out = try r.patch.add(.out);
        try r.patch.connect(in, 0, out, 0);
        try r.engine.publish(&r.patch);
        const device = Inlet.Device{ .run = 1, .frame = 500, .count = count, .same = true };
        const quiet = 1300;
        for (0..3700) |k| {
            const now = 1_000_000_000 + k * long;
            // Silence that is longer than the rack would wait for, and then a sound.
            var data: [4 * size]f32 = undefined;
            for (&data, 0..) |*v, i| v.* = if (k < quiet) 0 else @as(f32, @floatFromInt(i % 4 + 1)) * 0.1;
            // The device goes in the end.
            if (k < 2000) inlet.write(&device, now - long, now, &data, 4);
            if (k == 1500) in.set(0, 6);
            r.engine.time = .{ .now = now, .heard = now + long, .frame = 500 };
            var buf: [size]Pair = undefined;
            r.engine.render(&buf);
            const heard = @reduce(.Max, @abs(buf[size - 1]));
            if (k < quiet) try equal(0, heard);
            if (k == quiet + 6) try expect(heard > 0.05 and r.engine.quiet == 0);
            if (k != quiet + 100 and k != 1900) continue;
            const gain: f32 = if (k == 1900) 1.9953 else 1;
            for (Module.ways, in.out[0..Module.ways.len], 0..) |way, *jack, n| {
                const x: [2]f32 = jack.audio.data[0][31];
                for (way, 0..) |channel, side| {
                    // A pair without its second channel has the first on both sides.
                    const from: u32 = if (channel < count) channel else way[0];
                    const want: f32 = if (from < count) @as(f32, @floatFromInt(from + 1)) * 0.1 * gain else 0;
                    if (@abs(x[side] - want) > 0.0002) {
                        std.debug.print("{d} channels, jack {d}, side {d}: {d} instead of {d}\n", .{ count, n, side, x[side], want });
                        return error.Different;
                    }
                }
            }
        }
        // Now nothing is left to wait for.
        try expect(r.engine.quiet > 10 and inlet.delay.load(.monotonic) == 0);
    }
}
test "one slope sets off the next, and both go to the output as any voltage does" {
    var r = Rig.init(48000);
    defer r.deinit();
    const round = try r.patch.add(.foothills);
    const answer = try r.patch.add(.foothills);
    const out = try r.patch.add(.out);
    out.set(0, 100);
    try expect(round.setNamed("MODE", 1));
    try expect(round.setNamed("RISE MS", 100));
    try expect(round.setNamed("FALL MS", 100));
    try expect(answer.setNamed("RISE MS", 10));
    try expect(answer.setNamed("FALL MS", 40));
    // Its top is reached, and the second one starts.
    try r.patch.connect(round, 1, answer, 1);
    try r.patch.connect(answer, 0, out, 0);
    try r.engine.publish(&r.patch);
    const buf = try alloc.alloc(Pair, 48000);
    defer alloc.free(buf);
    r.engine.render(buf);
    var tops: u32 = 0;
    var up = false;
    for (buf) |x| {
        if (x[0] > 0.9 and !up) tops += 1;
        if (x[0] > 0.9) up = true;
        if (x[0] < 0.1) up = false;
    }
    // Five rounds of a fifth of a answer.
    try equal(5, tops);
}
test "random voltages keep the time of the song" {
    var r = Rig.init(48000);
    defer r.deinit();
    const chance = try r.patch.add(.dandelion);
    const out = try r.patch.add(.out);
    out.set(0, 100);
    // Quarter notes, and no gliding.
    try expect(chance.setNamed("SYNC", 4));
    try r.patch.connect(chance, 0, out, 0);
    try r.engine.publish(&r.patch);
    r.engine.playing.store(true, .release);
    const buf = try alloc.alloc(Pair, 48000 * 4);
    defer alloc.free(buf);
    r.engine.render(buf);
    var changes: u32 = 0;
    for (buf[1..], buf[0 .. buf.len - 1], 1..) |x, last, i| if (x[0] != last[0]) {
        const beat = 48000.0 * 60.0 / @as(f64, r.engine.tempo.load(.monotonic));
        // Each new value falls on a beat.
        try expect(@abs(@as(f64, @floatFromInt(i)) - beat * @round(@as(f64, @floatFromInt(i)) / beat)) < 4);
        changes += 1;
    };
    try expect(changes >= 5);
}
test "a wave folder and a gate that are switched off let the sound through" {
    for ([_]Module.Kind{ .fiddlehead, .moonflower }) |kind| {
        var r = Rig.init(48000);
        defer r.deinit();
        const source = try r.patch.add(.delay);
        const m = try r.patch.add(kind);
        const out = try r.patch.add(.out);
        out.set(0, 100);
        source.set(0, 1000);
        for (source.state.delay.line, 0..) |*x, i| x.* = sig.both(if (i / 48 % 2 == 0) 0.5 else -0.5);
        if (kind == .fiddlehead) try expect(m.setNamed("FOLD", 80)) else try expect(m.setNamed("OPEN", 0));
        try r.patch.connect(source, 0, m, 0);
        try r.patch.connect(m, 0, out, 0);
        try r.engine.publish(&r.patch);
        var buf: [4096]Pair = undefined;
        r.engine.render(&buf);
        const changed = for (buf[2048..]) |x| {
            if (@abs(@abs(x[0]) - 0.5) > 0.05) break true;
        } else false;
        try expect(changed);
        m.off.store(true, .monotonic);
        r.engine.render(&buf);
        r.engine.render(&buf);
        for (buf[3000..]) |x| try std.testing.expectApproxEqAbs(0.5, @abs(x[0]), 0.001);
    }
}

test "mix desk combines VCA offsets once, keeps pre sends independent, and pans mono at equal power" {
    var r = Rig.init(48000);
    defer r.deinit();
    const master = try r.patch.add(.out);
    const strip = try r.patch.add(.channel);
    const source = try r.patch.add(.delay);
    try r.patch.connect(source, 0, strip, 0);
    try r.patch.connect(strip, 0, master, 0);
    source.set(0, 1);
    master.set(0, 100);
    master.set(1, -60);
    master.set(2, -30);
    strip.set(Module.Strip.vca, 1);
    strip.set(Module.Strip.vca + 1, 1);
    strip.set(Module.Strip.offset, 30);
    strip.set(Module.Strip.polarity, 1);
    strip.set(Module.Strip.format, 1);
    strip.set(Module.Strip.trim, -30);
    strip.set(0, 50);
    strip.set(Module.first_send, 100);
    strip.set(Module.first_send + 1, 100);
    strip.set(Module.Strip.pre, 1);
    try r.engine.publish(&r.patch);
    const line = source.state.delay.line;
    line[line.len - 48] = sig.both(1);
    var buf: [1]Pair = undefined;
    r.engine.render(&buf);
    const d = @import("fx").dsp;
    const pre_level = -d.linear(-3) * @sqrt(@as(f32, 0.5));
    const after = pre_level * 0.5 * d.linear(-6);
    inline for (0..2) |i| {
        try std.testing.expectApproxEqAbs(pre_level, strip.out[1].audio.data[0][0][i], 0.00001);
        try std.testing.expectApproxEqAbs(after, strip.out[2].audio.data[0][0][i], 0.00001);
        try std.testing.expectApproxEqAbs(after, buf[0][i], 0.00001);
    }
}

test "mix desk routes send P through the graph independently of post-fader send E" {
    var r = Rig.init(48000);
    defer r.deinit();
    const master = try r.patch.add(.out);
    const strip = try r.patch.add(.channel);
    const source = try r.patch.add(.delay);
    try r.patch.connect(source, 0, strip, 0);
    try r.patch.connect(strip, 16, master, 0);
    source.set(0, 1);
    master.set(0, 100);
    strip.set(0, 50);
    strip.set(Module.Strip.sendIndex(4), 100);
    strip.set(Module.Strip.sendIndex(15), 100);
    strip.set(Module.Strip.tapIndex(15), 1);
    try r.engine.publish(&r.patch);
    const line = source.state.delay.line;
    const sample = Pair{ 0.5, -0.25 };
    line[line.len - 48] = sample;
    var buf: [1]Pair = undefined;
    r.engine.render(&buf);
    try equal(sample, buf[0]);
    try equal(sample * sig.both(0.5), strip.out[5].audio.data[0][0]);
    try equal(sig.both(0), strip.out[15].audio.data[0][0]);
}

test "mix desk talkback stays on the requested pair and monitor controls leave other outputs untouched" {
    var room = @import("room.zig"){};
    const sides = try alloc.create(sig.Sides);
    defer alloc.destroy(sides);
    sides.* = .{ .count = 3, .main = 1 };
    sides.begin(5);
    sides.at = 2;
    room.pairs[0].store(1, .monotonic);
    room.pairs[1].store(2, .monotonic);
    const cues = room.destinations(sides);
    try equal([2]u8{ 255, 2 }, cues);
    var mic: [sig.inputs][sig.block]f32 = undefined;
    mic[0] = @splat(0.5);
    room.talk.store(true, .monotonic);
    room.talkback(&.{ .rate = 48000, .frames = 3, .position = 0, .increment = 0, .tempo = 120, .playing = false, .jump = false, .input = .{ .data = &mic, .count = 1 }, .sides = sides, .cues = cues });
    try equal(4, sides.used);
    try equal(0, sides.data[2][1][0]);
    try equal(0.25, sides.data[2][2][1]);
    sides.count = 2;
    try equal([2]u8{ 255, 255 }, room.destinations(sides));
    var data = [_]f32{ 0.8, 0.7, 1, 0, 0.4, 0.5 };
    room.dim.store(true, .monotonic);
    room.mono.store(true, .monotonic);
    room.listen(48000, 1, 6, &data);
    try equal(0.8, data[0]);
    try equal(0.5, data[5]);
    try std.testing.expectApproxEqAbs(0.05, data[2], 0.00001);
    try equal(data[2], data[3]);
}

test "mix desk analysis detects inverted sides, reports true peak and limits suggested gain" {
    var a = Module.Analysis.init(48000);
    for (0..48000) |i| {
        const x = 0.5 * @sin(@as(f32, @floatFromInt(i)) * std.math.tau / 48);
        a.next(.{ x, -x });
    }
    const r = a.readings.take().?.*;
    try expect(r.integrated > -10 and r.integrated < 0);
    try std.testing.expectApproxEqAbs(-1, r.correlation, 0.001);
    try std.testing.expectApproxEqAbs(-6, r.peak, 0.2);
    try std.testing.expectApproxEqAbs(3, r.crest, 0.1);
    try expect(r.bands[1] > r.bands[0] and r.bands[1] > r.bands[2]);
    try std.testing.expectApproxEqAbs(-1, r.advice(0).? + r.peak, 0.001);
    a.enabled.store(true, .monotonic);
    a.reset.store(true, .monotonic);
    try expect(a.begin(48000) and a.readings.take().?.advice(-14) == null);
}

test "North Tuner monitors an input while stopped, passes audio intact, mutes and bypasses without stale CV" {
    var patch = Patch{ .alloc = alloc, .rate = 48000 };
    defer patch.deinit();
    const input = try patch.add(.input);
    const m = try patch.add(.tuner);
    const out = try patch.add(.out);
    out.set(0, 100);
    try patch.connect(input, 0, m, 0);
    try patch.connect(m, 0, out, 0);
    const plan = try patch.compile();
    defer plan.destroy();
    plan.enter(null);
    var samples: [sig.inputs][sig.block]f32 = @splat(@splat(0));
    const ctx = sig.Context{ .rate = 48000, .frames = sig.block, .position = 0, .increment = 0, .jump = false, .playing = false, .tempo = 120, .input = .{ .data = &samples, .count = 2 } };
    var audio: [sig.block]Pair = undefined;
    const last = sig.block - 1;
    const t = m.state.tuner;
    const near = std.testing.expectApproxEqAbs;
    const frequency = 440 * @exp2(@as(f32, 12.5 / 1200.0));
    for (0..700) |block| {
        if (block == 200) try expect(m.setNamed("OUTPUT", 1));
        if (block == 350) try expect(m.setNamed("A4 HZ", 4432));
        if (block == 400) m.off.store(true, .release);
        if (block == 550) {
            m.off.store(false, .release);
            try expect(m.setNamed("INPUT", 1));
        }
        for (0..sig.block) |i| {
            const v = 0.25 * @sin(std.math.tau * frequency * @as(f32, @floatFromInt(block * sig.block + i)) / 48000);
            samples[0][i] = if (block < 200) -v else 0;
            samples[1][i] = v;
        }
        @memset(&audio, sig.both(0));
        plan.run(&ctx, &audio);
        if (block < 200) for (audio, 0..) |f, i| {
            try equal(samples[0][i], f[0]);
            try equal(samples[1][i], f[1]);
        };
        if (block == 199 or block == 349) {
            try near(frequency, t.reading().hz, 0.05);
            try near(@as(f32, 0.75 + 12.5 / 1200.0), m.out[1].cv.data[0][last], 0.0001);
            try equal(1, m.out[2].cv.data[0][last]);
            try near(0.25, m.out[3].cv.data[0][last], 0.01);
            if (block == 349) try equal(0, audio[last][1]);
        }
        if (block == 399) try near(0, m.out[3].cv.data[0][last], 0.01);
        if (block == 549 or block == 699) {
            try equal(0, t.reading().hz);
            try equal(0, m.out[2].cv.data[0][last]);
            try equal(0, m.out[3].cv.data[0][last]);
            if (block == 549) try equal(samples[1][last], audio[last][1]);
        }
    }
}
test "North Tuner targets the closest open string or a fixed reference" {
    const T = Module.Tuner;
    var s = T.Settings{};
    try equal(69, s.note(440).?);
    try equal(null, s.note(0));
    for (T.presets, 0..) |preset, i| {
        s.tuning = i;
        for (preset.keys) |k| {
            const hz = s.frequency(k);
            try equal(k, s.note(hz * 1.01).?);
            try std.testing.expectApproxEqAbs(-20, s.cents(hz * @exp2(@as(f32, -20.0 / 1200.0))), 0.01);
        }
    }
    s.tuning = 2;
    try equal(38, s.note(82.4).?);
    s.lock = 45 - T.offset;
    try equal(45, s.note(0).?);
    try std.testing.expectApproxEqAbs(-1200, s.cents(55), 0.01);
    s.a4 = 432;
    try equal(108, s.frequency(45));
}

test "the modules of the quarry let sound through, stay in bounds and can be taken out again" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    for ([_]Module.Kind{ .icicle, .resin, .mangrove, .toad, .walrus, .shale, .lamprey, .rainfall }) |kind| {
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        if (kind == .toad) try expect(m.setNamed("OPEN", 80));
        h.in.count = @splat(0);
        h.in.count[0] = 1;
        var sum: f32 = 0;
        var t: usize = 0;
        for (0..600) |block| {
            // A square wave of 300 Hz for the first half.
            for (&h.in.values[0][0], 0..) |*x, i| x.* = sig.both(if (block >= 300) 0 else if ((t + i) % 160 < 80) 0.6 else -0.6);
            t += 64;
            h.run(m, 1, 64);
            for (m.out[0].audio.data[0][0..64]) |y| {
                try expect(std.math.isFinite(y[0]) and @abs(y[0]) <= 1.6 and @abs(y[1]) <= 1.6);
                sum += y[0] * y[0];
            }
        }
        errdefer std.debug.print("{t}: {d}\n", .{ kind, sum });
        try expect(sum > 1);
    }
    const c = try Module.create(alloc, .butte, 1, 48000);
    defer c.release();
    try expect(c.setNamed("MODE", 1));
    h.in.count = @splat(0);
    var low = false;
    var high = false;
    for (0..1500) |_| {
        h.run(c, 1, 64);
        for (c.out[0].cv.data[0][0..64]) |v| {
            try expect(v >= 0 and v <= 1);
            low = low or v < 0.05;
            high = high or v > 0.95;
        }
    }
    try expect(low and high);
}

test "the bench: a scope that lets through, a coin, a recorder of voltages and a clock that listens" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    // Dual Scope: what goes in comes out, and it says the pitch of what it sees.
    const scope = try Module.create(alloc, .dual_scope, 1, 48000);
    defer scope.release();
    h.in.count = @splat(0);
    h.in.count[0] = 1;
    var t: usize = 0;
    for (0..400) |_| {
        for (&h.in.values[0][0]) |*x| {
            x.* = sig.both(0.5 * @sin(std.math.tau * 500 * @as(f32, @floatFromInt(t)) / 48000));
            t += 1;
        }
        h.run(scope, 1, 64);
    }
    try equal(h.in.values[0][0][7][0], scope.out[0].audio.data[0][7][0]);
    const hz: f32 = @bitCast(scope.state.bench.state.dual_scope.hz.load(.monotonic));
    try expect(@abs(hz - 500) < 5);
    // Coin Gate: each gate comes out on one side, about as often as CHANCE says.
    const coin = try Module.create(alloc, .coin_gate, 2, 48000);
    defer coin.release();
    try expect(coin.setNamed("CHANCE", 80));
    var heads: usize = 0;
    var tails: usize = 0;
    for (0..1000) |_| {
        for ([_]f32{ 1, 0 }) |gate| {
            for (&h.in.values[0][0]) |*x| x.* = sig.both(gate);
            h.run(coin, 1, 64);
            const a = coin.out[0].cv.data[0][63];
            const b = coin.out[1].cv.data[0][63];
            if (gate == 0) try expect(a == 0 and b == 0) else {
                try expect(a + b == 1);
                if (a == 1) heads += 1 else tails += 1;
            }
        }
    }
    try expect(heads > 740 and heads < 860 and heads + tails == 1000);
    // Volt Recorder: a ramp over one round comes back in the next.
    const volt_recorder = try Module.create(alloc, .volt_recorder, 3, 48000);
    defer volt_recorder.release();
    try expect(volt_recorder.setNamed("BEATS", 0));
    try expect(volt_recorder.setNamed("RECORD", 1));
    // One beat at 120 beats a minute is 24000 frames, or 375 blocks.
    for (0..375) |block| {
        for (&h.in.values[0][0]) |*x| x.* = sig.both(@as(f32, @floatFromInt(block)) / 375);
        h.run(volt_recorder, 1, 64);
    }
    try expect(volt_recorder.setNamed("RECORD", 0));
    for (&h.in.values[0][0]) |*x| x.* = sig.both(0);
    for (0..375) |block| {
        h.run(volt_recorder, 1, 64);
        if (block > 8 and block < 367) try expect(@abs(volt_recorder.out[0].cv.data[0][0] - @as(f32, @floatFromInt(block)) / 375) < 0.02);
    }
    // Clock Multiplier: two ticks for each one, and one that comes later.
    const clock = try Module.create(alloc, .clock_multiplier, 4, 48000);
    defer clock.release();
    var rises = [2]usize{ 0, 0 };
    var was = [2]bool{ false, false };
    t = 0;
    for (0..1500) |_| {
        for (&h.in.values[0][0]) |*x| {
            x.* = sig.both(if (t % 4800 < 100) 1 else 0);
            t += 1;
        }
        h.run(clock, 1, 64);
        for (0..64) |i| for (0..2) |c| {
            const high = clock.out[c].cv.data[0][i] > 0.5;
            if (high and !was[c] and t > 48000) rises[c] += 1;
            was[c] = high;
        };
    }
    // 48000 frames are left out, which are ten ticks of the clock.
    try expect(rises[0] >= 19 and rises[0] <= 22);
    try expect(rises[1] >= 9 and rises[1] <= 11);
    // After a rest the first tick says nothing about the pace. It is passed on as it
    // is, and not stretched over the time in which nothing came.
    for (&h.in.values[0][0]) |*x| x.* = sig.both(0);
    for (0..400) |_| h.run(clock, 1, 64);
    var long: usize = 0;
    t = 0;
    for (0..75) |_| {
        for (&h.in.values[0][0]) |*x| {
            x.* = sig.both(if (t < 100) 1 else 0);
            t += 1;
        }
        h.run(clock, 1, 64);
        for (0..64) |i| long += @intFromBool(clock.out[0].cv.data[0][i] > 0.5);
    }
    try expect(long <= 200);
}
