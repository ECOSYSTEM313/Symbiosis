//! Effects that look ahead are late. Everything that meets them has to wait.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Session = @import("../app/session.zig");
const Pair = sig.Pair;
const both = sig.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

/// A rack that is set up by hand. The master is a plain output.
const Rig = struct {
    engine: Engine = .{ .alloc = alloc, .rate = 48000 },
    patch: Patch = .{ .alloc = alloc, .rate = 48000 },
    out: *Module = undefined,
    fn init(r: *Rig) !void {
        r.* = .{};
        r.out = try r.add(.out);
        r.out.set(0, 100);
    }
    fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    fn add(r: *Rig, kind: Module.Kind) !*Module {
        return r.patch.add(kind);
    }
    /// Noise that begins once every knob has come to rest.
    fn noise(r: *Rig, seed: u64) !*Module {
        const m = try r.add(.delay);
        m.set(0, 1000);
        var random = std.Random.DefaultPrng.init(seed);
        const line = m.state.delay.line;
        @memset(line, both(0));
        for (line[line.len - 48000 + pause ..]) |*x| x.* = .{ (random.random().float(f32) - 0.5) * 0.2, (random.random().float(f32) - 0.5) * 0.2 };
        return m;
    }
    const pause = 4800;
    fn join(r: *Rig, from: *const Module, output: u8, to: *const Module, input: u8) !void {
        try r.patch.connect(from, output, to, input);
    }
    fn plan(r: *const Rig) *const Patch.Plan {
        return r.engine.plans.getLast();
    }
    fn render(r: *Rig, out: []Pair) void {
        var i: usize = 0;
        // Blocks of any length, as a device may ask for them.
        const sizes = [_]usize{ 512, 1, 64, 37, 300 };
        var k: usize = 0;
        while (i < out.len) : (k += 1) {
            const n = @min(sizes[k % sizes.len], out.len - i);
            r.engine.render(out[i..][0..n]);
            i += n;
        }
    }
};
/// Whether `y` is `x`, so many frames later.
fn later(x: []const Pair, y: []const Pair, frames: usize, within: f32) !void {
    var loud = false;
    for (y) |v| loud = loud or @reduce(.Max, @abs(v)) > 0.01;
    try expect(loud);
    for (x[0 .. y.len - frames], y[frames..], 0..) |a, b, i| if (@reduce(.Max, @abs(a - b)) > within) {
        std.debug.print("frame {d}: {any} instead of {any}\n", .{ i, b, a });
        return error.Different;
    };
}

fn parallelPaths(r: *Rig) !void {
    const source = try r.add(.delay);
    const limit = try r.add(.limiter);
    const mix = try r.add(.mix);
    try r.join(source, 0, limit, 0);
    try r.join(limit, 0, mix, 0);
    try r.join(source, 0, mix, 1);
    try r.join(source, 0, mix, 2);
    try r.join(mix, 0, r.out, 0);
}

fn compileWith(a: std.mem.Allocator, patch: *const Patch) !void {
    var borrowed = patch.*;
    borrowed.alloc = a;
    const plan = try borrowed.compile();
    plan.destroy();
}

test "a failed compile frees partial delay rings and leaves the playing plan intact" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try parallelPaths(&r);
    try r.engine.publish(&r.patch);
    var buf: [64]Pair = undefined;
    r.render(&buf);
    const playing = r.engine.plan.?;
    const refs = r.out.refs;
    try std.testing.checkAllAllocationFailures(alloc, compileWith, .{&r.patch});
    try equal(refs, r.out.refs);
    r.render(&buf);
    try expect(r.engine.plan.? == playing);
}

test "delay rings move with their ports, never across songs or rates" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try parallelPaths(&r);
    const next = try r.patch.compile();
    defer next.destroy();
    {
        const old = try r.patch.compile();
        defer old.destroy();
        try equal(2, old.lines.len);
        for (old.lines, 1..) |l, i| {
            l.data[0] = both(@floatFromInt(i));
            l.at = i;
            l.last = 1;
        }
        const first = old.lines[0].data.ptr;
        next.enter(old);
        try expect(next.lines[0].data.ptr == first);
    }
    for (next.lines, 1..) |l, i| {
        try equal(i, l.input);
        try equal(i, l.at);
        try equal(1, l.last);
        try equal(@as(f32, @floatFromInt(i)), l.data[0][0]);
    }
    var other: Rig = undefined;
    try other.init();
    defer other.deinit();
    try parallelPaths(&other);
    const song = try other.patch.compile();
    defer song.destroy();
    song.enter(next);
    r.patch.rate = 44100;
    const retimed = try r.patch.compile();
    defer retimed.destroy();
    retimed.enter(next);
    for ([_]*Patch.Plan{ song, retimed }) |p| {
        try equal(2, p.lines.len);
        for (p.lines) |l| for (l.data) |frame| try equal(both(0), frame);
    }
}

test "a sound and late copies of it meet again on the same frame" {
    // The limiter lets it through as it was, 71 frames later. Two in a row take
    // 142, and a saturator 15.
    var bufs: [2][12000]Pair = undefined;
    for (&bufs, 0..) |*buf, late| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const source = try r.noise(1);
        const mix = try r.add(.mix);
        for (0..4) |i| mix.set(i, 100);
        try r.join(mix, 0, r.out, 0);
        try r.join(source, 0, mix, 0);
        if (late == 1) {
            const one = try r.add(.limiter);
            const two = try r.add(.limiter);
            const three = try r.add(.saturator);
            try expect(three.setNamed("MIX", 0));
            try r.join(source, 0, one, 0);
            try r.join(one, 0, two, 0);
            try r.join(source, 0, three, 0);
            for ([_]*Module{ one, two, three }, 1..) |m, k| try r.join(m, 0, mix, @intCast(k));
        } else for (1..4) |k| try r.join(source, 0, mix, @intCast(k));
        try r.engine.publish(&r.patch);
        try equal(@as(u32, if (late == 1) 142 else 0), r.plan().late);
        try equal(@as(usize, if (late == 1) 3 else 0), r.plan().lines.len);
        r.render(buf);
    }
    try later(&bufs[0], &bufs[1], 142, 0);
}
test "voices, their envelopes and the song itself wait for a late sound" {
    // A sound goes through a filter that eight envelopes open, a gate that
    // follows the song, and an amp with envelopes of its own.
    const ways = [_]Module.Kind{ .limiter, .saturator };
    for (ways) |kind| {
        var bufs: [2][24000]Pair = undefined;
        var late: u32 = 0;
        for (&bufs, 0..) |*buf, on| {
            var r: Rig = undefined;
            try r.init();
            defer r.deinit();
            const source = try r.noise(2);
            const m = try r.add(kind);
            _ = m.setNamed("MIX", 0);
            m.off.store(on == 0, .monotonic);
            const track = try r.add(.track);
            const voices = try r.add(.voices);
            const adsr = try r.add(.adsr);
            const lfo = try r.add(.lfo);
            const filter = try r.add(.filter);
            const amp = try r.add(.amp);
            const pan = try r.add(.auto_pan);
            const beats = try r.add(.beat_repeat);
            adsr.set(3, 30);
            // In time with the song.
            lfo.set(1, 5);
            try expect(pan.setNamed("SYNC", 6) and beats.setNamed("CHANCE", 100));
            try r.join(track, 0, voices, 0);
            try r.join(voices, 1, adsr, 0);
            try r.join(source, 0, m, 0);
            try r.join(m, 0, filter, 0);
            try r.join(adsr, 0, filter, 1);
            try r.join(lfo, 0, filter, 1);
            try r.join(voices, 0, filter, 2);
            try r.join(filter, 0, amp, 0);
            try r.join(adsr, 0, amp, 1);
            try r.join(amp, 0, pan, 0);
            try r.join(pan, 0, beats, 0);
            try r.join(beats, 0, r.out, 0);
            try r.engine.publish(&r.patch);
            late = r.plan().late;
            try equal(m.late(), late);
            try equal(on == 1, late > 0);
            r.engine.playing.store(true, .release);
            // The knobs come to rest first.
            r.render(buf[0..Rig.pause]);
            for ([_]u7{ 57, 60, 64, 69 }) |pitch| _ = r.engine.typed.push(.{ .time = 0, .on = true, .pitch = pitch, .velocity = 100 });
            r.render(buf[Rig.pause..15000]);
            for ([_]u7{ 57, 64 }) |pitch| _ = r.engine.typed.push(.{ .time = 0, .on = false, .pitch = pitch, .velocity = 0 });
            r.render(buf[15000..]);
        }
        errdefer std.debug.print("{t}\n", .{kind});
        try later(bufs[0][Rig.pause..], bufs[1][Rig.pause..], late, 0.000001);
    }
}
test "what enters a loop waits before it, and the loop stays as long as it was" {
    var bufs: [2][24000]Pair = undefined;
    for (&bufs, 0..) |*buf, late| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const source = try r.noise(3);
        const mix = try r.add(.mix);
        const delay = try r.add(.delay);
        const lfo = try r.add(.lfo);
        for (0..3) |i| mix.set(i, 40);
        delay.set(0, 50);
        try r.join(source, 0, mix, 0);
        if (late == 1) {
            const m = try r.add(.limiter);
            try r.join(source, 0, m, 0);
            try r.join(m, 0, mix, 1);
        } else try r.join(source, 0, mix, 1);
        // Something that only bends the time inside the loop.
        try r.join(lfo, 0, mix, 3);
        mix.set(3, 1);
        try r.join(delay, 0, mix, 2);
        try r.join(mix, 0, delay, 0);
        try r.join(delay, 0, r.out, 0);
        lfo.set(1, 3);
        try r.engine.publish(&r.patch);
        try equal(@as(usize, if (late == 1) 2 else 0), r.plan().lines.len);
        r.engine.playing.store(true, .release);
        r.render(buf);
    }
    try later(bufs[0][Rig.pause..], bufs[1][Rig.pause..], 71, 0.000001);
}
test "a late effect inside a loop is late for what comes after the loop" {
    var bufs: [2][24000]Pair = undefined;
    for (&bufs, 0..) |*buf, late| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const source = try r.noise(8);
        const loop = try r.add(.mix);
        const delay = try r.add(.delay);
        const m = try r.add(if (late == 1) .limiter else .utility);
        const next = try r.add(.utility);
        const mix = try r.add(.mix);
        for ([_]*Module{ loop, mix }) |x| for (0..2) |i| x.set(i, 50);
        delay.set(0, 100);
        try r.join(source, 0, loop, 0);
        try r.join(loop, 0, m, 0);
        try r.join(m, 0, next, 0);
        try r.join(next, 0, delay, 0);
        try r.join(delay, 0, loop, 1);
        // What comes out behind it has been through it once, and then meets the
        // sound that it was.
        try r.join(next, 0, mix, 0);
        try r.join(source, 0, mix, 1);
        try r.join(mix, 0, r.out, 0);
        try r.engine.publish(&r.patch);
        try equal(@as(u32, if (late == 1) 71 else 0), r.plan().late);
        try equal(@as(usize, if (late == 1) 1 else 0), r.plan().lines.len);
        r.render(buf);
    }
    // Before the loop comes around for the first time.
    try later(bufs[0][Rig.pause..], bufs[1][Rig.pause..][0..4600], 71, 0.000001);
}
test "a patch may change while sounds wait in it, and none of them is lost" {
    // The second time another module comes or goes after every few blocks.
    var bufs: [2][24000]Pair = undefined;
    for (&bufs, 0..) |*buf, busy| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const source = try r.noise(4);
        const mix = try r.add(.mix);
        const filter = try r.add(.filter);
        const lfo = try r.add(.lfo);
        const m = try r.add(.limiter);
        for (0..4) |i| mix.set(i, 100);
        lfo.set(2, 700);
        try r.join(source, 0, m, 0);
        try r.join(m, 0, filter, 0);
        // Several that wait for the same module, each with its own sound.
        try r.join(lfo, 0, filter, 1);
        try r.join(source, 0, filter, 3);
        try r.join(filter, 0, mix, 0);
        try r.join(source, 0, mix, 1);
        try r.join(lfo, 0, mix, 2);
        mix.set(2, 3);
        try r.join(mix, 0, r.out, 0);
        try r.engine.publish(&r.patch);
        var other: ?u32 = null;
        for (0..80) |i| {
            r.render(buf[i * 300 ..][0..300]);
            if (busy == 0) continue;
            if (other) |id| r.patch.remove(id);
            other = if (other == null) blk: {
                const x = try r.add(.utility);
                try r.join(source, 0, x, 0);
                break :blk x.id;
            } else null;
            try r.engine.publish(&r.patch);
        }
    }
    try later(&bufs[0], &bufs[1], 0, 0);
}
test "a limiter that looks further ahead is waited for as soon as its knob has moved" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    // The same patch in a session, which looks after it, and in a plain rack.
    var ends: [2]*Module = undefined;
    for ([_]*Patch{ &s.patch, &r.patch }, &ends, 0..) |p, *end, plain| {
        const source = try p.add(.delay);
        source.set(0, 1000);
        var random = std.Random.DefaultPrng.init(5);
        for (source.state.delay.line) |*x| x.* = .{ (random.random().float(f32) - 0.5) * 0.2, (random.random().float(f32) - 0.5) * 0.2 };
        const mix = try p.add(.mix);
        mix.set(1, 100);
        mix.set(0, 100);
        const m = try p.add(.limiter);
        if (plain == 0) try p.connect(source, 0, m, 0);
        try p.connect(if (plain == 0) m else source, 0, mix, 0);
        try p.connect(source, 0, mix, 1);
        try p.connect(mix, 0, if (plain == 0) s.out else r.out, 0);
        end.* = m;
    }
    s.out.set(0, 100);
    try s.engine.publish(&s.patch);
    try r.engine.publish(&r.patch);
    var bufs: [2][40000]Pair = undefined;
    r.engine.render(&bufs[0]);
    const m = ends[0];
    var at: usize = 0;
    for ([_]struct { look: i32, off: bool, late: u32 }{
        .{ .look = 0, .off = false, .late = 71 },
        .{ .look = 2, .off = false, .late = 287 },
        .{ .look = 1, .off = false, .late = 143 },
        .{ .look = 1, .off = true, .late = 0 },
        .{ .look = 0, .off = false, .late = 71 },
    }) |x| {
        try expect(m.setNamed("LOOK", x.look));
        m.off.store(x.off, .monotonic);
        _ = s.collect();
        const n = 8000;
        s.engine.render(bufs[1][at..][0..n]);
        s.engine.collect();
        try equal(1, s.engine.plans.items.len);
        try equal(x.late, s.engine.plans.getLast().late);
        // Nothing to do as long as it stays there.
        const serial = s.engine.serial;
        _ = s.collect();
        try equal(serial, s.engine.serial);
        errdefer std.debug.print("late by {d}\n", .{x.late});
        // It fades when it is switched off, and the way to the next one is long.
        try later(bufs[0][at + 5000 - x.late ..], bufs[1][at + 5000 ..][0 .. n - 5000], 0, 0.0001);
        at += n;
    }
}
test "a sound that waits for longer or shorter than before goes on with what it has" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const source = try r.noise(9);
    const mix = try r.add(.mix);
    const m = try r.add(.limiter);
    for (0..2) |i| mix.set(i, @intCast(100 * i));
    try r.join(source, 0, m, 0);
    try r.join(m, 0, mix, 0);
    try r.join(source, 0, mix, 1);
    try r.join(mix, 0, r.out, 0);
    try r.engine.publish(&r.patch);
    var plain: Rig = undefined;
    try plain.init();
    defer plain.deinit();
    const same = try plain.noise(9);
    const other = try plain.add(.mix);
    for (0..2) |i| other.set(i, @intCast(100 * i));
    try plain.join(same, 0, other, 1);
    try plain.join(other, 0, plain.out, 0);
    try plain.engine.publish(&plain.patch);
    var want: [20000]Pair = undefined;
    plain.render(&want);
    var at: usize = 0;
    // Only the sound that waits is heard, not the limiter itself.
    for ([_]i32{ 0, 1, 0, 2, 1, 0 }, [_]usize{ 71, 143, 71, 287, 143, 71 }, [_]usize{ 0, 71, 143, 71, 287, 143 }) |look, wait, before| {
        try expect(m.setNamed("LOOK", look));
        try r.engine.publish(&r.patch);
        try equal(wait, r.plan().late);
        var buf: [3000]Pair = undefined;
        r.render(&buf);
        // Check every frame including the previously missing 152 samples.
        for (buf, at..) |x, i| if (i >= wait) {
            errdefer std.debug.print("from {d} to {d}, frame {d}\n", .{ before, wait, i - at });
            const target = want[i - wait];
            const mix_old = if (before != 0 and i - at < 64) @as(f32, @floatFromInt(64 - (i - at))) / 64 else 0;
            const expected = target + (want[i - before] - target) * both(mix_old);
            try expect(@reduce(.Max, @abs(x - expected)) < 0.0000001);
        };
        at += buf.len;
    }
    try expect(m.setNamed("LOOK", 2));
    try r.engine.publish(&r.patch);
    var short: [13]Pair = undefined;
    r.render(&short);
    try expect(m.setNamed("LOOK", 1));
    try r.engine.publish(&r.patch);
    var next: [80]Pair = undefined;
    r.render(&next);
    try expect(@reduce(.Max, @abs(short[12])) > 0.0001);
    try expect(@reduce(.Max, @abs(next[0] - short[12])) < 0.000001);
    try expect(@reduce(.Max, @abs(next[64] - want[at + 13 + 64 - 143])) < 0.000001);
}
test "an audio track is in time whatever leads to it, and records all of that together" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const source = try r.noise(10);
    const m = try r.add(.limiter);
    const tape = try r.add(.tape);
    try r.join(source, 0, m, 0);
    try r.join(m, 0, tape, 0);
    try r.join(source, 0, tape, 0);
    try r.join(tape, 0, r.out, 0);
    try r.join(source, 0, r.out, 0);
    try r.engine.publish(&r.patch);
    try equal(0, r.plan().late);
    try equal(1, r.plan().lines.len);
    try equal(1, r.plan().taps.len);
    try equal(71, r.plan().taps[0].late);
    // Both ways arrive as one, twice as loud.
    var buf: [12000]Pair = undefined;
    var most: f32 = 0;
    var loud: f32 = 0;
    for (0..12000 / 64) |i| {
        r.engine.render(buf[i * 64 ..][0..64]);
        buf[i * 64 ..][0..64].* = source.out[0].audio.data[0];
        if (i * 64 < Rig.pause + 71 + 64) continue;
        const all = r.engine.plan.?.inputs.values[0][0][0..64];
        for (all, buf[i * 64 - 71 ..][0..64]) |x, y| most = @max(most, @reduce(.Max, @abs(x - y - y)));
        loud = @max(loud, @reduce(.Max, @abs(all[0])));
    }
    try expect(most < 0.0000001 and loud > 0.05);
}
test "voices that sound later than now are not skipped" {
    // The second rack listens to every oscillator all the time.
    var bufs: [2][24000]Pair = undefined;
    for (&bufs, 0..) |*buf, watched| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const track = try r.add(.track);
        const voices = try r.add(.voices);
        const osc = try r.add(.analog);
        const amp = try r.add(.amp);
        const filter = try r.add(.filter);
        const adsr = try r.add(.adsr);
        const source = try r.noise(6);
        const m = try r.add(.limiter);
        const spy = try r.add(.mix);
        try expect(m.setNamed("LOOK", 2));
        spy.set(0, 0);
        // Short, so that a voice falls silent while its last sound waits.
        for ([_]i32{ 1, 5, 0, 1 }, 0..) |v, i| adsr.set(i, v);
        try r.join(track, 0, voices, 0);
        for ([_]u8{ 0, 1 }) |j| try r.join(voices, j, osc, j);
        try r.join(voices, 1, adsr, 0);
        try r.join(source, 0, m, 0);
        try r.join(m, 0, filter, 1);
        try r.join(osc, 0, amp, 0);
        try r.join(adsr, 0, amp, 1);
        // The filter moves with something late, so the voices have to wait.
        try r.join(amp, 0, filter, 0);
        try r.join(osc, 0, filter, 0);
        try r.join(filter, 0, r.out, 0);
        if (watched == 1) {
            try r.join(osc, 0, spy, 0);
            try r.join(amp, 0, spy, 0);
            try r.join(spy, 0, r.out, 0);
        }
        try r.engine.publish(&r.patch);
        try equal(287, r.plan().late);
        r.render(buf[0..Rig.pause]);
        var at: usize = Rig.pause;
        var on = false;
        while (at < buf.len) : (at += 960) {
            on = !on;
            for ([_]u7{ 57, 64 }) |pitch| _ = r.engine.typed.push(.{ .time = 0, .on = on, .pitch = pitch, .velocity = 100 });
            r.render(buf[at..][0..960]);
        }
    }
    try later(&bufs[0], &bufs[1], 0, 0.00001);
}
test "an oscillator that waits for a late gate runs before the gate opens" {
    var bufs: [2][24000]Pair = undefined;
    for (&bufs, 0..) |*buf, watched| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const lfo = try r.add(.lfo);
        const m = try r.add(.limiter);
        const osc = try r.add(.analog);
        const amp = try r.add(.amp);
        const adsr = try r.add(.adsr);
        const spy = try r.add(.mix);
        try expect(m.setNamed("LOOK", 2));
        spy.set(0, 0);
        for ([_]i32{ 1, 5, 100, 1 }, 0..) |v, i| adsr.set(i, v);
        // Open and shut twenty times per second.
        try expect(lfo.setNamed("SHAPE", 4) and lfo.setNamed("RATE HZ", 2000) and lfo.setNamed("RANGE", 1));
        try r.join(lfo, 0, m, 0);
        try r.join(m, 0, adsr, 0);
        try r.join(adsr, 0, amp, 1);
        try r.join(osc, 0, amp, 0);
        try r.join(amp, 0, r.out, 0);
        if (watched == 1) {
            try r.join(osc, 0, spy, 0);
            try r.join(spy, 0, r.out, 0);
        }
        try r.engine.publish(&r.patch);
        try equal(287, r.plan().late);
        try equal(1 + watched, r.plan().lines.len);
        r.render(buf);
    }
    try later(bufs[0][Rig.pause..], bufs[1][Rig.pause..], 0, 0.00001);
}
test "an amp whose envelope waits lets nothing be skipped" {
    var bufs: [2][24000]Pair = undefined;
    for (&bufs, 0..) |*buf, watched| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const track = try r.add(.track);
        const voices = try r.add(.voices);
        const osc = try r.add(.analog);
        const amp = try r.add(.amp);
        const adsr = try r.add(.adsr);
        const source = try r.noise(7);
        const m = try r.add(.limiter);
        const spy = try r.add(.mix);
        try expect(m.setNamed("LOOK", 2));
        spy.set(0, 0);
        for ([_]i32{ 1, 5, 0, 1 }, 0..) |v, i| adsr.set(i, v);
        try r.join(track, 0, voices, 0);
        for ([_]u8{ 0, 1 }) |j| try r.join(voices, j, osc, j);
        try r.join(voices, 1, adsr, 0);
        try r.join(source, 0, m, 0);
        // The oscillator itself is late here, and only the envelope waits.
        try r.join(m, 0, osc, 2);
        try r.join(osc, 0, amp, 0);
        try r.join(adsr, 0, amp, 1);
        try r.join(amp, 0, r.out, 0);
        if (watched == 1) {
            try r.join(osc, 0, spy, 0);
            try r.join(spy, 0, r.out, 0);
        }
        try r.engine.publish(&r.patch);
        try equal(287, r.plan().late);
        r.render(buf[0..Rig.pause]);
        var at: usize = Rig.pause;
        var on = false;
        while (at < buf.len) : (at += 960) {
            on = !on;
            for ([_]u7{ 57, 64 }) |pitch| _ = r.engine.typed.push(.{ .time = 0, .on = on, .pitch = pitch, .velocity = 100 });
            r.render(buf[at..][0..960]);
        }
    }
    try later(&bufs[0], &bufs[1], 0, 0.00001);
}
test "keys count from what was heard, and notes go out to be heard together with the rack" {
    const Out = struct { time: u64, message: [3]u8 };
    var sent: [2]std.ArrayList(Out) = @splat(.empty);
    defer for (&sent) |*x| x.deinit(alloc);
    for (&sent, 0..) |*list, late| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        if (late == 1) _ = try s.load(s.strips.items.len, .{ .kind = .limiter }, null);
        const behind: u64 = if (late == 1) 71 else 0;
        s.engine.tempo.store(120, .monotonic); // 25 frames are one tick
        s.engine.sending.store(true, .release);
        s.slot().?.clip.steps = 32;
        s.commit();
        s.snap = false;
        s.nextLane();
        try s.record();
        // One unit of the clock is one frame, and sound leaves 700 frames after
        // it was asked for. The keys are struck with what is heard.
        const played = [_]struct { u64, bool }{ .{ 12_000 + 700 + behind, true }, .{ 24_000 + 700 + behind, false } };
        var next: usize = 0;
        var now: u64 = 0;
        var buf: [500]Pair = undefined;
        while (now < 90_000) : (now += buf.len) {
            while (next < played.len and played[next][0] < now) : (next += 1) _ = s.engine.inbox.push(.{ .time = played[next][0], .on = played[next][1], .pitch = 100, .velocity = 77 });
            s.engine.time = .{ .now = now, .heard = now + 700, .frame = 1 };
            s.engine.render(&buf);
            while (s.engine.outbox.pop()) |m| {
                try expect(m.time >= now + 700 + behind and m.time < now + 700 + behind + buf.len);
                // Not the key itself, which goes out at once.
                if (m.message[1] != 100) try list.append(alloc, .{ .time = m.time - behind, .message = m.message });
            }
        }
        try expect(s.collect());
        const n = for (s.slot().?.clip.notes()) |n| {
            if (n.pitch == 100) break n;
        } else return error.Lost;
        try std.testing.expectApproxEqAbs(480, @as(f64, @floatFromInt(n.start)), 1);
        try std.testing.expectApproxEqAbs(480, @as(f64, @floatFromInt(n.length)), 1);
    }
    try expect(sent[0].items.len > 50);
    try equal(sent[0].items.len, sent[1].items.len);
    for (sent[0].items, sent[1].items) |a, b| try equal(a, b);
}

test "PDC Live frees one master input and offline always uses Studio" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const direct = try r.noise(2);
    const other = try r.noise(3);
    const limiter = try r.add(.limiter);
    try r.join(other, 0, limiter, 0);
    for ([_]*Module{ direct, other, limiter }) |m| try r.join(m, 0, r.out, 0);
    try r.engine.publish(&r.patch);
    const late = r.plan().late;
    try expect(late > 0);
    try equal(2, r.plan().lines.len);
    try r.engine.monitor(&r.patch, .{ .live = true, .direct = direct.id });
    try equal(late, r.plan().late);
    try equal(1, r.plan().lines.len);
    var saved: u32 = 0;
    for (r.plan().groups) |g| for (g.nodes) |n| for (n.edges) |e| {
        if (e.from != direct) try equal(0, e.saved);
        saved += e.saved;
    };
    try equal(late, saved);
    r.patch.offline = true;
    try r.engine.publish(&r.patch);
    try equal(2, r.plan().lines.len);
    try expect(!r.plan().policy.live);
}

test "PDC independent offline groups sum exactly like the serial renderer" {
    if (@import("builtin").os.tag != .macos) return error.SkipZigTest;
    var reference: [7680]Pair = undefined;
    var parallel: [reference.len]Pair = undefined;
    for ([_]bool{ false, true }) |use_pairs| {
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        r.patch.offline = true;
        const source = try r.noise(57);
        const a = try r.add(.consus7_lpf);
        const b = try r.add(.consus7_lpf);
        b.set(0, 61);
        for ([_]*Module{ a, b }) |m| {
            try r.join(source, 0, m, 0);
            try r.join(m, 0, r.out, 0);
        }
        try r.engine.publish(&r.patch);
        const plan = r.engine.plans.getLast();
        if (use_pairs) plan.prepareBounce();
        try equal(use_pairs, plan.spare_inputs != null);
        r.render(if (use_pairs) &parallel else &reference);
    }
    try expect(std.mem.allEqual(u8, std.mem.asBytes(&reference), 0) == false);
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&reference), std.mem.asBytes(&parallel));
}
