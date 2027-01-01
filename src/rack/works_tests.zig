const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Works = @import("works.zig");
const Rig = @import("tests.zig").Rig;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// A module whose outputs are heard one at a time.
fn listen(r: *Rig, m: *Module, output: u8, seconds: f32) ![]f32 {
    const out = try r.patch.add(.out);
    out.set(0, 100);
    try r.patch.connect(m, output, out, 0);
    try r.engine.publish(&r.patch);
    const buf = try alloc.alloc(Pair, @intFromFloat(48000 * seconds));
    defer alloc.free(buf);
    r.engine.render(buf);
    r.patch.remove(out.id);
    const y = try alloc.alloc(f32, buf.len);
    for (y, buf) |*a, b| a.* = b[0];
    return y;
}
/// Where it goes from low to high.
fn rises(x: []const f32, list: *std.ArrayList(usize)) !void {
    var up = false;
    for (x, 0..) |v, i| {
        if (v >= 0.5 and !up) try list.append(alloc, i);
        up = v >= 0.5;
    }
}

test "Orb Weaver walks its web forward, backward, to and fro and along two sides" {
    const cases = [_]struct { Works.Walk, u32, []const u32 }{
        .{ .forward, 3, &.{ 0, 1, 2, 0, 1, 2 } },
        .{ .backward, 3, &.{ 2, 1, 0, 2, 1, 0 } },
        .{ .to_and_fro, 4, &.{ 0, 1, 2, 3, 2, 1, 0, 1 } },
        .{ .to_and_fro, 1, &.{ 0, 0, 0 } },
        // A row is five ticks long here and a side four steps, so they drift.
        .{ .grid, 16, &.{ 0, 1, 2, 3, 0, 5, 6, 7, 4, 5, 10, 11 } },
    };
    for (cases) |c| for (c[2], 0..) |want, n| try equal(want, Works.stepAt(c[0], n, n / 5, c[1]));
    // By chance, but the same every time, and every step has its turn.
    var seen: u16 = 0;
    for (0..400) |n| {
        const k = Works.stepAt(.random, n, 0, 16);
        try equal(k, Works.stepAt(.random, n, 0, 16));
        seen |= @as(u16, 1) << @intCast(k);
    }
    try equal(0xffff, seen);
}
test "hits are spread as evenly as they can be" {
    var line: [8]u8 = undefined;
    for (&line, 0..) |*c, i| c.* = if (Works.falls(i, 3, 8, 0)) 'x' else '.';
    try std.testing.expectEqualStrings("x..x..x.", &line);
    for (0..33) |hits| {
        var n: usize = 0;
        for (0..16) |i| n += @intFromBool(Works.falls(i, @intCast(hits), 16, 5));
        try equal(@min(hits, 16), n);
    }
}
test "Orb Weaver plays its notes in time with the song, and lands on the same step wherever it starts" {
    var r = Rig.init(48000);
    defer r.deinit();
    const m = try r.patch.add(.orb_weaver);
    try expect(m.setNamed("SYNC", 3) and m.setNamed("STEPS", 4));
    for ([_]i32{ 0, 12, -12, 6 }, 1..) |note, i| {
        var name: [12]u8 = undefined;
        try expect(m.setNamed(try std.fmt.bufPrint(&name, "NOTE {d}", .{i}), note));
        try expect(m.setNamed(try std.fmt.bufPrint(&name, "CHANCE {d}", .{i}), if (i == 4) 0 else 100));
    }
    r.engine.playing.store(true, .release);
    const eighth: f64 = 48000 * 30 / r.engine.tempo.load(.monotonic);
    const y = try listen(&r, m, 0, 2);
    defer alloc.free(y);
    // The fourth step is silent, and the third note stays.
    for ([_]f32{ 0, 1, -1, -1, 0, 1 }, 0..) |want, k| {
        const at: usize = @intFromFloat((@as(f64, @floatFromInt(k)) + 0.5) * eighth);
        try near(want, y[at], 0.001);
    }
}
test "a gate opens for as long as LENGTH says, and not on a step without a chance" {
    var r = Rig.init(48000);
    defer r.deinit();
    const m = try r.patch.add(.orb_weaver);
    try expect(m.setNamed("SYNC", 0) and m.setNamed("RATE HZ", 1000) and m.setNamed("STEPS", 2) and m.setNamed("LENGTH", 25));
    try expect(m.setNamed("CHANCE 1", 100) and m.setNamed("CHANCE 2", 0));
    const y = try listen(&r, m, 1, 1);
    defer alloc.free(y);
    var open: usize = 0;
    for (y) |x| open += @intFromFloat(x);
    // Ten steps a second, every other one, for a quarter of each.
    try near(5 * 1200, @as(f32, @floatFromInt(open)), 20);
}
test "Cicada divides its clock, swings, and drives a sequencer with it" {
    var r = Rig.init(48000);
    defer r.deinit();
    const m = try r.patch.add(.cicada);
    try expect(m.setNamed("SYNC", 0) and m.setNamed("RATE HZ", 1000) and m.setNamed("DIVIDE C", 3));
    var found: std.ArrayList(usize) = .empty;
    defer found.deinit(alloc);
    const a = try listen(&r, m, 0, 2);
    defer alloc.free(a);
    try rises(a, &found);
    try expect(found.items.len == 20 or found.items.len == 21);
    for (found.items[1..], found.items[0 .. found.items.len - 1]) |x, before| try near(4800, @as(f32, @floatFromInt(x - before)), 2);
    found.clearRetainingCapacity();
    const c = try listen(&r, m, 2, 2);
    defer alloc.free(c);
    try rises(c, &found);
    // The first of them may have been on already.
    for (found.items[2..], found.items[1 .. found.items.len - 1]) |x, before| try near(3 * 4800, @as(f32, @floatFromInt(x - before)), 3);
    // With swing, long and short steps take turns.
    try expect(m.setNamed("SWING", 100));
    found.clearRetainingCapacity();
    const b = try listen(&r, m, 0, 2);
    defer alloc.free(b);
    try rises(b[24000..], &found);
    const one = found.items[2] - found.items[1];
    const two = found.items[3] - found.items[2];
    try near(9600, @as(f32, @floatFromInt(one + two)), 4);
    try near(7200, @as(f32, @floatFromInt(@max(one, two))), 4);
    // Five steps of a sequencer for each round of five.
    try expect(m.setNamed("SWING", 0));
    const web = try r.patch.add(.orb_weaver);
    try expect(web.setNamed("STEPS", 5));
    try r.patch.connect(m, 0, web, 0);
    found.clearRetainingCapacity();
    const round = try listen(&r, web, 2, 2);
    defer alloc.free(round);
    try rises(round, &found);
    errdefer std.debug.print("{any}\n", .{found.items});
    // The knob for the swing still glides at the beginning.
    try expect(found.items.len >= 4);
    for (found.items[3..], found.items[2 .. found.items.len - 1]) |x, before| try near(5 * 4800, @as(f32, @floatFromInt(x - before)), 4);
}
test "Stepping Stones puts any voltage on a note of its scale and holds on to it" {
    var r = Rig.init(48000);
    defer r.deinit();
    const wave = try r.patch.add(.lfo);
    const m = try r.patch.add(.stepping_stones);
    try expect(wave.setNamed("RATE HZ", 100) and m.setNamed("SCALE", 1) and m.setNamed("ROOT", 2));
    try r.patch.connect(wave, 0, m, 0);
    const y = try listen(&r, m, 0, 2);
    defer alloc.free(y);
    var notes: u32 = 0;
    for (y, 0..) |x, i| {
        const half = x * 12;
        try near(@round(half), half, 0.001);
        const key: usize = @intCast(@mod(@as(i32, @intFromFloat(@round(half))) - 2, 12));
        try expect(std.mem.findScalar(usize, &.{ 0, 2, 4, 5, 7, 9, 11 }, key) != null);
        notes += @intFromBool(i > 0 and y[i] != y[i - 1]);
    }
    // Two rounds of a wave over two octaves go up and down fourteen notes each.
    try expect(notes >= 48 and notes <= 60);
}
test "Beaver decides once however much a voltage trembles, and Estuary adds, turns and moves" {
    var r = Rig.init(48000);
    defer r.deinit();
    const wave = try r.patch.add(.lfo);
    const shake = try r.patch.add(.lfo);
    const mix = try r.patch.add(.estuary);
    const m = try r.patch.add(.beaver);
    try expect(wave.setNamed("RATE HZ", 200) and shake.setNamed("RATE HZ", 5000) and shake.setNamed("AMOUNT", 4));
    try r.patch.connect(wave, 0, mix, 0);
    try r.patch.connect(shake, 0, mix, 1);
    try r.patch.connect(mix, 4, m, 0);
    try expect(m.setNamed("OVER A", 0) and m.setNamed("MARGIN", 20) and m.setNamed("LOGIC", 1));
    var found: std.ArrayList(usize) = .empty;
    defer found.deinit(alloc);
    const y = try listen(&r, m, 0, 2);
    defer alloc.free(y);
    try rises(y, &found);
    try expect(found.items.len >= 4 and found.items.len <= 5);
    found.clearRetainingCapacity();
    // Turned over at every other time.
    const flip = try listen(&r, m, 3, 2);
    defer alloc.free(flip);
    try rises(flip, &found);
    try expect(found.items.len == 2 or found.items.len == 3);
    // An offset alone, upside down.
    const still = try r.patch.add(.estuary);
    try expect(still.setNamed("PLUS 3", 40) and still.setNamed("PLUS 1", 20));
    const z = try listen(&r, still, 5, 0.1);
    defer alloc.free(z);
    try near(-0.6, z[4000], 0.0001);
}
test "Whirlpool goes round without end, never the same way twice, and its circle is a true one" {
    var r = Rig.init(48000);
    defer r.deinit();
    const m = try r.patch.add(.whirlpool);
    for ([_]i32{ 1, 2, 3 }) |shape| for ([_]i32{ 0, 50, 100 }) |chaos| {
        errdefer std.debug.print("shape {d} chaos {d}\n", .{ shape, chaos });
        try expect(m.setNamed("SHAPE", shape) and m.setNamed("RATE HZ", 5000) and m.setNamed("CHAOS", chaos));
        const y = try listen(&r, m, 0, 3);
        defer alloc.free(y);
        var low: f32 = 1;
        var high: f32 = -1;
        var turns: u32 = 0;
        for (y[48000..], y[47999 .. y.len - 1]) |x, before| {
            try expect(@abs(x) <= 1 and @abs(x - before) < 0.1);
            low = @min(low, x);
            high = @max(high, x);
            turns += @intFromBool(x > 0.1 and before <= 0.1);
        }
        try expect(high - low > 0.4 and high < 1.0001);
        // About fifty rounds a second, some of which stay on one side.
        try expect(turns > 10 and turns < 160);
    };
    try expect(m.setNamed("SHAPE", 0));
    const x = try listen(&r, m, 0, 0.5);
    defer alloc.free(x);
    var top: f32 = 0;
    for (x[12000..]) |v| top = @max(top, @abs(v));
    try near(1, top, 0.001);
}
test "Braided River sends every sound where its knobs say, and back into itself" {
    var r = Rig.init(48000);
    defer r.deinit();
    const wave = try r.patch.add(.lfo);
    const still = try r.patch.add(.estuary);
    const m = try r.patch.add(.braided_river);
    _ = wave;
    try expect(still.setNamed("PLUS 1", 50) and still.setNamed("PLUS 2", 20));
    try r.patch.connect(still, 0, m, 0);
    try r.patch.connect(still, 1, m, 1);
    try expect(m.setNamed("1 TO C", 50) and m.setNamed("2 TO C", -100));
    const y = try listen(&r, m, 2, 0.2);
    defer alloc.free(y);
    try near(0.05, y[9000], 0.0001);
    // Half of what leaves comes back in: twice as much in the end.
    try r.patch.connect(m, 0, m, 3);
    try expect(m.setNamed("4 TO A", 50));
    const z = try listen(&r, m, 0, 1);
    defer alloc.free(z);
    try near(1, z[47000], 0.01);
}

test "Tributary mixes each voice by its own voltage" {
    const b = try Bench.init(.tributary);
    defer b.deinit();
    const in = &b.hand.in;
    in.voices = 2;
    in.note_count = 0;
    in.rewired = false;
    @memset(&in.count, 0);
    in.count[0] = 1;
    in.count[1] = 2;
    in.count[5] = 2;
    for (0..64) |i| {
        in.values[0][0][i] = sig.both(0.5);
        in.values[1][0][i] = sig.both(1);
        in.values[1][1][i] = sig.both(1);
        in.values[5][0][i] = sig.both(0.25);
        // No level goes above what its knob says, or turns a sound over.
        in.values[5][1][i] = sig.both(-3);
    }
    b.set("LEVEL 1", 100);
    b.set("LEVEL 2", 100);
    b.set("PAN 1", -100);
    b.run(2);
    const out = b.m.out[0].audio;
    try equal(2, out.voices);
    try near(0.75, out.data[0][63][0], 0.0001);
    try near(0.25, out.data[0][63][1], 0.0001);
    try near(0.5, out.data[1][63][0], 0.0001);
    // The master shuts all of it.
    in.count[8] = 1;
    @memset(&in.values[8][0], sig.both(0));
    b.run(2);
    try near(0, b.m.out[0].audio.data[0][63][0], 0.0001);
}
test "the voices of a cable come apart and together again in another order" {
    var r = Rig.init(48000);
    defer r.deinit();
    const p = &r.patch;
    const still = try p.add(.estuary);
    const join = try p.add(.confluence);
    const apart = try p.add(.river_delta);
    const back = try p.add(.confluence);
    for ([_][]const u8{ "PLUS 1", "PLUS 2", "PLUS 3" }, [_]i32{ 10, 20, 40 }) |name, v| try expect(still.setNamed(name, v));
    for (0..3) |k| try p.connect(still, @intCast(k), join, @intCast(k));
    try p.connect(join, 0, apart, 0);
    try p.connect(apart, 2, back, 0);
    try p.connect(apart, 0, back, 1);
    // Nobody is there, so nothing comes.
    try p.connect(apart, 5, back, 4);
    const y = try listen(&r, apart, 1, 0.1);
    defer alloc.free(y);
    try near(0.2, y[4000], 0.0001);
    try equal(3, join.out[0].audio.voices);
    try equal(5, back.out[0].audio.voices);
    for ([_]f32{ 0.4, 0.1, 0, 0, 0 }, 0..) |want, v| try near(want, back.out[0].audio.data[v][0][0], 0.0001);
}

fn playClock(b: @import("vintage_tests.zig").Bench, position: f64, frames: usize) void {
    b.hand.in.voices = 1;
    b.hand.in.note_count = 0;
    b.hand.in.rewired = false;
    b.m.process(&b.hand.in, &.{ .position = position, .increment = 0.04, .tempo = 120, .rate = 48000, .playing = true, .frames = frames, .jump = position == 0 }, 0, frames);
}

test "Gate Echo D4 preserves pulse widths across blocks, wraps and independent Time inputs" {
    const b = try Bench.init(.gate_echo_d4);
    defer b.deinit();
    const gate = b.plug("Gate", 1);
    const time = b.plug("Time", 2);
    b.set("SYNC", 0);
    b.set("TIME MS", 1);
    b.set("CV AMT", 100);
    b.hand.hold(time, 0, -1);
    b.hand.hold(time, 1, 1);
    // Put the first edge at the very end of the ring.
    const echo = &b.m.state.works.state.gate_echo_d4;
    echo.head = echo.line.len - 62;
    const pulse = struct {
        fn at(frame: usize) bool {
            return frame >= 61 and frame < 66 or frame == 85;
        }
    }.at;
    for (0..8) |block| {
        const start = block * sig.block;
        for (&b.hand.in.values[gate][0], 0..) |*x, i| x.* = sig.both(if (pulse(start + i)) 1 else 0);
        b.run(2);
        for (b.m.out) |*o| try equal(2, o.cv.voices);
        for ([_]usize{ 24, 96 }, 0..) |step, voice| for (0..sig.block) |i| {
            const now = start + i;
            var any = pulse(now);
            for (0..4) |k| {
                const back = step * (k + 1);
                const delayed = now >= back and pulse(now - back);
                try equal(@as(f32, if (delayed) 1 else 0), b.m.out[k].cv.data[voice][i]);
                any = any or delayed;
            }
            // Two overlapping gates stay at one, including the dry gate.
            try equal(@as(f32, if (any) 1 else 0), b.m.out[4].cv.data[voice][i]);
        };
    }
}

test "Gate Echo D4 resets one voice without clearing another or letting simultaneous gates through" {
    const b = try Bench.init(.gate_echo_d4);
    defer b.deinit();
    const gate = b.plug("Gate", 1);
    const reset = b.plug("Reset", 2);
    b.set("SYNC", 0);
    b.set("TIME MS", 1);
    b.set("DRY", 0);
    b.hand.in.values[gate][0][0] = sig.both(1);
    b.hand.in.values[gate][0][48] = sig.both(1);
    b.hand.in.values[gate][0][54] = sig.both(1);
    @memset(b.hand.in.values[reset][0][48..51], sig.both(1));
    b.run(2);
    const repeats = &b.m.out[4].cv.data;
    try equal(0, repeats[1][0]);
    try equal(0, repeats[0][48]);
    try equal(1, repeats[1][48]);
    b.hand.hold(gate, 0, 0);
    b.hand.hold(reset, 0, 0);
    b.run(2);
    // At 96, both the first tap of the second gate and the second tap of
    // the first would have sounded. A new gate at 54 still lands at 102.
    try equal(0, repeats[0][32]);
    try equal(1, repeats[1][32]);
    try equal(1, repeats[0][38]);
}

test "Gate Echo D4 rounds the four sixteenths separately at 44.1 kHz" {
    const m = try Module.create(alloc, .gate_echo_d4, 3, 44100);
    defer m.release();
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    in.voices = 1;
    in.count = @splat(0);
    in.count[0] = 1;
    @memset(&in.values[0][0], sig.both(0));
    in.values[0][0][0] = sig.both(1);
    const ctx = sig.Context{ .rate = 44100, .tempo = 120, .playing = true, .position = 0, .increment = 1920.0 / 44100.0, .frames = sig.block, .jump = false };
    for (0..346) |block| {
        m.process(in, &ctx, 0, sig.block);
        in.values[0][0][0] = sig.both(0);
        for ([_]usize{ 5513, 11025, 16538, 22050 }, 0..) |tap, k| {
            for (m.out[k].cv.data[0], 0..) |gate, i| try equal(@as(f32, if (tap == block * sig.block + i) 1 else 0), gate);
        }
    }
}

test "Shift R8 shifts on edges, holds, plays a captured loop backwards and resets each voice separately" {
    const b = try Bench.init(.shift_r8);
    defer b.deinit();
    const input = b.plug("In", 2);
    const clock = b.plug("Clock", 1);
    const reset = b.plug("Reset", 2);
    const hold = b.plug("Hold", 1);
    const loop = b.plug("Loop", 1);
    const reverse = b.plug("Reverse", 2);
    const x = &b.hand.in.values;
    for (0..sig.block) |i| {
        // The input keeps moving during each two-frame pulse.
        x[input][0][i] = sig.both(num(i + 4) / 32);
        x[input][1][i] = -x[input][0][i];
        if (i % 4 < 2) x[clock][0][i] = sig.both(1);
        x[reverse][1][i] = sig.both(1);
    }
    x[hold][0][32] = sig.both(1);
    @memset(x[loop][0][36..44], sig.both(1));
    x[reverse][0][40] = sig.both(1);
    @memset(x[reset][0][44..50], sig.both(1));
    b.run(2);
    for (b.m.out, 0..) |*o, k| {
        try equal(2, o.cv.voices);
        const forward = o.cv.data[0];
        const back = o.cv.data[1];
        const recorded = num(8 - k) / 8;
        try equal(recorded, forward[31]);
        try equal(-num(k + 1) / 8, back[31]);
        // Releasing Hold in the middle of a pulse doesn't take another sample.
        try equal(recorded, forward[33]);
        try equal(num(if (k == 0) 1 else 9 - k) / 8, forward[36]);
        try equal(recorded, forward[40]);
        try equal(0, forward[44]);
    }
    // Reset wins the simultaneous tick, then the next edge records as usual.
    try equal(-1.5, b.m.out[7].cv.data[1][44]);
    try equal(1.625, b.m.out[0].cv.data[0][48]);
}

test "Shift R8 samples one tap on the song grid and recirculates its stored value independently of glide" {
    const b = try Bench.init(.shift_r8);
    defer b.deinit();
    const input = b.plug("In", 1);
    b.set("STEPS", 1);
    b.set("SYNC", 2);
    b.set("FEEDBACK", 50);
    b.set("GLIDE MS", 100);
    b.hand.hold(input, 0, 1);
    playClock(b, 0, 1);
    const first = b.m.out[0].cv.data[0][0];
    try expect(first > 0 and first < 0.5);
    b.set("GLIDE MS", 0);
    _ = b.m.follow(48000);
    b.hand.hold(input, 0, 0);
    playClock(b, 240 - 0.04, 2);
    try equal(0.5, b.m.out[0].cv.data[0][0]);
    try equal(0.25, b.m.out[0].cv.data[0][1]);
    b.set("MODE", 1);
    playClock(b, 480, 1);
    try equal(0.25, b.m.out[0].cv.data[0][0]);
    for (b.m.out[1..]) |*o| try equal(0, o.cv.data[0][0]);
}

test "Fan Q7 rotates four offsets around a shared input and mirrors the spread by voice" {
    const b = try Bench.init(.fan_q7);
    defer b.deinit();
    b.hand.hold(b.plug("In", 1), 0, 0.5);
    b.hand.hold(b.plug("Spread", 2), 1, -1);
    const rotate = b.plug("Rotate", 1);
    for (0..sig.block) |i| b.hand.in.values[rotate][0][i] = sig.both(num(i) / sig.block);
    b.set("SHIFT", 25);
    b.set("OFFSET A", -100);
    b.set("ROTATE", 1);
    b.run(2);
    const offsets = [_]f32{ -1, -0.25, 0.25, 0.75 };
    for (b.m.out, 0..) |*o, k| {
        try equal(2, o.cv.voices);
        for (0..sig.block) |i| {
            const offset = offsets[(k + 1 + i / 16) % 4];
            try near(0.75 + 0.5 * offset, o.cv.data[0][i], 0.00001);
            try near(0.75 - 0.5 * offset, o.cv.data[1][i], 0.00001);
        }
    }
}

test "Fan Q7 clips, wraps or folds voltages for a sample position" {
    const b = try Bench.init(.fan_q7);
    defer b.deinit();
    const input = b.plug("In", 1);
    b.set("SPREAD", 0);
    b.hand.in.values[input][0][0] = sig.both(-1.25);
    b.hand.in.values[input][0][1] = sig.both(1.25);
    for ([_][2]f32{ .{ -1.25, 1.25 }, .{ -1, 1 }, .{ 0, 1 }, .{ 0.75, 0.25 }, .{ 0.75, 0.75 } }, 0..) |want, limit| {
        b.set("LIMIT", @intCast(limit));
        b.run(1);
        try std.testing.expectEqualSlices(f32, &want, b.m.out[0].cv.data[0][0..2]);
    }
}

test "Shuffle S6 delays only the offbeats, with independent swing and wrapping offset per voice" {
    const b = try Bench.init(.shuffle_s6);
    defer b.deinit();
    const phase = b.plug("Phase", 1);
    const offset = b.plug("Offset", 2);
    b.hand.hold(offset, 0, -0.25);
    b.hand.hold(offset, 1, 0.75);
    b.hand.hold(b.plug("Swing", 2), 1, 0.5);
    b.set("OFFSET", 25);
    b.set("PAIRS", 2);
    b.set("SWING", 0);
    for (0..sig.block) |i| b.hand.in.values[phase][0][i] = sig.both(num(i) / 64);
    b.run(2);
    const out = b.m.out;
    for (0..sig.block) |i| {
        try equal(num(i) / 64, out[0].cv.data[0][i]);
        try equal(num(i % 16) / 16, out[4].cv.data[0][i]);
        for (0..2) |v| {
            const even = out[2].cv.data[v][i];
            const odd = out[3].cv.data[v][i];
            try equal(even + odd, out[1].cv.data[v][i]);
            try equal(0, even * odd);
        }
    }
    for ([_]usize{ 0, 32 }) |start| {
        try equal(1, out[2].cv.data[1][start]);
        try equal(1, out[3].cv.data[0][start + 16]);
        try equal(0, out[3].cv.data[1][start + 23]);
        try equal(1, out[3].cv.data[1][start + 24]);
    }
}

test "Stutter P4 reverses alternate reads while each repeat keeps its attack and the first takes the accent" {
    const b = try Bench.init(.stutter_p4);
    defer b.deinit();
    const phase = b.plug("Phase", 1);
    for (0..sig.block) |i| b.hand.in.values[phase][0][i] = sig.both(num(i) / 64);
    b.set("REVERSE", 1);
    b.hand.hold(b.plug("Repeats", 2), 1, -1);
    b.hand.hold(b.plug("Offset", 2), 1, 0.25);
    b.run(2);
    const out = b.m.out;
    for (0..sig.block) |i| {
        const raw = num(i % 8) / 8;
        const ramp = if (i % 16 < 8) raw else 1 - raw;
        try equal(ramp, out[0].cv.data[0][i]);
        try equal(@as(f32, if (i % 8 < 4) 1 else 0), out[1].cv.data[0][i]);
        try equal((num(i / 16) + ramp) / 4, out[2].cv.data[0][i]);
        try equal(@as(f32, if (i % 16 < 4) 1 else 0), out[3].cv.data[0][i]);
        // With one repeat, the full ramp follows the shifted source.
        try equal(num((i + 16) % 64) / 64, out[2].cv.data[1][i]);
        try equal(out[1].cv.data[1][i], out[3].cv.data[1][i]);
    }
}

test "Shuffle S6 and Stutter P4 run freely or follow the playhead with no Phase cable" {
    for ([_]Module.Kind{ .shuffle_s6, .stutter_p4 }) |kind| {
        const b = try Bench.init(kind);
        defer b.deinit();
        if (kind == .shuffle_s6) b.set("SWING", 0) else b.set("REPEATS", 1);
        const phase = &b.m.out[if (kind == .shuffle_s6) @as(usize, 0) else 2].cv.data[0];
        b.set("SYNC", 0);
        b.set("RATE HZ", 100);
        b.run(1);
        try near(63.0 / 48000.0, phase[63], 1e-6);
        b.set("SYNC", 6);
        playClock(b, 960, 1);
        try near(0.25, phase[0], 1e-6);
        playClock(b, 3840 - 0.04, 2);
        try expect(phase[0] > 0.999);
        try near(0, phase[1], 1e-6);
    }
}

test "Polar J2 rotates scaled coordinates and returns radius and wrapped angle per voice" {
    const b = try Bench.init(.polar_j2);
    defer b.deinit();
    const x = b.plug("X", 1);
    b.hand.in.values[x][0][0] = sig.both(1);
    b.hand.hold(b.plug("Y", 2), 1, 0.5);
    b.hand.hold(b.plug("Turn", 2), 1, 0.5);
    b.set("TURN", 25);
    b.set("CV AMT", 50);
    b.set("X GAIN", 50);
    b.set("Y GAIN", -100);
    b.run(2);
    const expected = [_][4]f32{ .{ 0, 0.5, 0.5, 0.25 }, .{ -0.5, 0.5, @sqrt(0.5), 0.375 } };
    for (expected, 0..) |want, v| for (b.m.out, want) |*o, value| {
        try near(value, o.cv.data[v][0], 1e-6);
        try equal(0, o.cv.data[0][1]);
    };
}

test "Compand C8 quantizes stereo before decoding and bypasses quantization at 16 bits" {
    const compand = @import("protein").modular.compand;
    for ([_]i32{ 0, 1 }) |law| {
        const b = try Bench.init(.compand_c8);
        defer b.deinit();
        const audio = b.plug("In", 1);
        b.set("LAW", law);
        b.set("CURVE", 100);
        b.set("BITS", 3);
        b.set("DECODE", 0);
        const x = Pair{ 0.01, -0.25 };
        @memset(&b.hand.in.values[audio][0], x);
        b.hand.in.values[b.plug("Curve", 1)][0][1] = sig.both(-1);
        b.run(1);
        const encoded = b.audio(0)[0];
        const family: f32 = @floatFromInt(law);
        inline for (0..2) |k| {
            try near(@round(compand(x[k], 1, family) * 3) / 3, encoded[k], 1e-6);
            try near(@round(x[k] * 3) / 3, b.audio(0)[1][k], 1e-6);
        }
        b.set("DECODE", 1);
        b.run(1);
        inline for (0..2) |k| try near(compand(encoded[k], -1, family), b.audio(0)[0][k], 1e-6);
        b.set("BITS", 16);
        b.run(1);
        inline for (0..2) |k| try near(x[k], b.audio(0)[0][k], 1e-5);
        b.set("BITS", 2);
        b.set("MIX", 0);
        _ = b.m.follow(48000);
        b.run(1);
        try equal(x, b.audio(0)[0]);
    }
}

test "long sync keeps saved modular clocks and advances Orb Weaver on the selected boundary" {
    try std.testing.expectEqualSlices(f64, &.{ 0.125, 0.25, 0.5, 1, 2, 4 }, Works.beats[0..6]);
    for ([_][]const u8{ "1/2", "1/1", "2/1", "4/1", "8/1" }, [_]f64{ 1920, 3840, 7680, 15360, 30720 }, 5..) |label, ticks, sync| {
        const b = try Bench.init(.orb_weaver);
        defer b.deinit();
        b.set("SYNC", @intCast(sync));
        b.set("NOTE 2", 12);
        b.set("CHANCE 2", 100);
        try std.testing.expectEqualStrings(label, b.m.about.params[0].labels.?[sync]);
        playClock(b, ticks - 0.04, 2);
        try near(0, b.m.out[0].cv.data[0][0], 0.0001);
        try near(1, b.m.out[0].cv.data[0][1], 0.0001);
    }
}

test "long sync drives Dandelion gate and full length glide past eight seconds" {
    const b = try @import("vintage_tests.zig").Bench.init(.dandelion);
    defer b.deinit();
    b.set("SYNC", 9);
    b.set("CHANCE", 100);
    b.set("SPREAD", 0);
    b.set("BIAS", -100);
    _ = b.m.follow(48000);
    // At 120 BPM the gate stays high for half of a 16 second cycle.
    const period = 16 * 48000;
    var start: usize = 0;
    while (start < period + period / 2) : (start += sig.block) {
        playClock(b, @as(f64, @floatFromInt(start)) * 0.04, sig.block);
        if (start == 0) b.set("BIAS", 100);
        if (start == period / 2 - sig.block) try equal(1, b.m.out[3].cv.data[0][0]);
        if (start == period / 2 + sig.block) try equal(0, b.m.out[3].cv.data[0][0]);
        if (start == period) {
            try equal(1, b.m.out[3].cv.data[0][0]);
            try near(1, b.m.out[0].cv.data[0][0], 0.001);
        }
    }
    try near(0.5, b.m.out[1].cv.data[0][sig.block - 1], 0.001);
}

const mill = Works.mill;
const Bench = @import("vintage_tests.zig").Bench;
fn num(x: usize) f32 {
    return @floatFromInt(x);
}
const Said = struct { at: usize, on: bool, key: u8, force: u8 };
/// Everything that it says within so many blocks of 64 frames, at 120 BPM, where a 16th is
/// 6000 frames.
fn listenTo(b: Bench, blocks: usize, playing: bool, out: *std.ArrayList(Said), highs: *[9]usize) !void {
    b.hand.in.voices = 1;
    b.hand.in.note_count = 0;
    b.hand.in.rewired = false;
    @memset(&b.hand.in.count, 0);
    var was: [9]bool = @splat(false);
    for (0..blocks) |k| {
        b.m.process(&b.hand.in, &.{ .position = @as(f64, @floatFromInt(k * 64)) * 0.04, .increment = 0.04, .tempo = 120, .rate = 48000, .playing = playing, .frames = 64, .jump = k == 0 }, 0, 64);
        for (b.m.out[0].notes.slice()) |n| try out.append(alloc, .{ .at = k * 64 + n.frame, .on = n.on, .key = n.pitch, .force = n.velocity });
        for (&was, highs, b.m.out[1..10]) |*w, *n, *o| for (o.cv.data[0][0..64]) |y| {
            const up = y >= 0.5;
            if (up and !w.*) n.* += 1;
            w.* = up;
        };
    }
}
test "Millipede plays its rows as notes and as gates, louder ones higher, and lets every key go" {
    const b = try Bench.init(.millipede);
    defer b.deinit();
    for (0..mill.rows) |row| {
        b.m.set(mill.steps_at(0, row), 0);
        b.m.set(mill.loud_at(0, row), 0);
    }
    b.m.set(mill.steps_at(0, 0), 0b1001);
    b.m.set(mill.loud_at(0, 0), 0b1000);
    b.m.set(mill.steps_at(0, 2), 0b0011);
    b.set("ACCENT", 100);
    b.set("LENGTH", 50);
    var said: std.ArrayList(Said) = .empty;
    defer said.deinit(alloc);
    var highs: [9]usize = @splat(0);
    try listenTo(b, 4 * 6000 / 64, true, &said, &highs);
    const want = [_]struct { usize, bool, u8 }{ .{ 0, true, 36 }, .{ 0, true, 42 }, .{ 3000, false, 36 }, .{ 3000, false, 42 }, .{ 6000, true, 42 }, .{ 9000, false, 42 }, .{ 18000, true, 36 }, .{ 21000, false, 36 } };
    try equal(want.len, said.items.len);
    for (want, said.items) |w, n| {
        try equal(w[1], n.on);
        try equal(w[2], n.key);
        try near(num(w[0]), num(n.at), 1);
    }
    try equal(70, said.items[0].force);
    try equal(127, said.items[6].force);
    try std.testing.expectEqualSlices(usize, &.{ 2, 0, 2, 0, 0, 0, 0, 0, 1 }, &highs);
    // A row that is silent says nothing, and a song that rests plays nothing.
    b.m.set(mill.mutes, 0b101);
    said.clearRetainingCapacity();
    try listenTo(b, 400, true, &said, &highs);
    try equal(0, said.items.len);
    b.m.set(mill.mutes, 0);
    try listenTo(b, 400, false, &said, &highs);
    try equal(0, said.items.len);
    try equal(mill.rests, b.m.state.works.shown.load(.monotonic));
    b.set("RUN", 1);
    try listenTo(b, 400, false, &said, &highs);
    try expect(said.items.len > 6);
}
test "Millipede goes through its patterns in a chain, swings, and counts a clock from a cable" {
    try std.testing.expectEqualSlices(usize, &.{ 2, 2, 2 }, &.{ mill.patternAt(2, 0, 0), mill.patternAt(2, 0, 1), mill.patternAt(2, 0, 7) });
    try std.testing.expectEqualSlices(usize, &.{ 2, 3, 2 }, &.{ mill.patternAt(2, 1, 0), mill.patternAt(2, 1, 1), mill.patternAt(2, 1, 2) });
    try std.testing.expectEqualSlices(usize, &.{ 1, 2, 3, 0, 1 }, &.{ mill.patternAt(1, 2, 0), mill.patternAt(1, 2, 1), mill.patternAt(1, 2, 2), mill.patternAt(1, 2, 3), mill.patternAt(1, 2, 4) });
    const b = try Bench.init(.millipede);
    defer b.deinit();
    for (0..mill.patterns) |p| for (0..mill.rows) |row| b.m.set(mill.steps_at(p, row), if (row == p) 0b11 else 0);
    b.set("STEPS", 2);
    b.set("CHAIN", 2);
    b.set("SWING", 100);
    var said: std.ArrayList(Said) = .empty;
    defer said.deinit(alloc);
    var highs: [9]usize = @splat(0);
    try listenTo(b, 8 * 6000 / 64, true, &said, &highs);
    var hits: usize = 0;
    for (said.items) |n| if (n.on) {
        try equal(mill.map[hits / 2], n.key);
        // The second of two is late by half of a step.
        try near(num(hits / 2 * 12000 + hits % 2 * 9000), num(n.at), 1);
        hits += 1;
    };
    try equal(8, hits);
    // By a clock: one step with every tick, and back to the first after a reset.
    const in = &b.hand.in;
    b.set("CHAIN", 0);
    b.set("STEPS", 16);
    b.m.set(mill.steps_at(0, 0), 0b1);
    @memset(&in.count, 0);
    in.count[0] = 1;
    in.count[1] = 1;
    var kicks: usize = 0;
    for (0..40) |k| {
        for (0..64) |i| {
            in.values[0][0][i] = sig.both(if (i < 20) 1 else 0);
            in.values[1][0][i] = sig.both(if (k == 20 and i < 5) 1 else 0);
        }
        b.m.process(in, &.{ .position = 0, .increment = 0, .tempo = 120, .rate = 48000, .playing = false, .frames = 64, .jump = false }, 0, 64);
        for (b.m.out[0].notes.slice()) |n| if (n.on) {
            kicks += 1;
        };
    }
    // At the 1st and the 17th tick, at the reset, and sixteen after it.
    try equal(4, kicks);
}
test "a voltage at Pitch moves a drum while it rings, its keys play it when they may, and a pad keeps its own" {
    const sounds = struct {
        fn go(b: Bench) void {
            b.m.process(&b.hand.in, &.{ .position = 0, .increment = 0, .tempo = 120, .rate = 48000, .playing = false, .frames = 64, .jump = false }, 0, 64);
        }
        fn hz(b: Bench) f64 {
            var ups: usize = 0;
            var before: f32 = 0;
            for (0..750) |_| {
                b.hand.in.note_count = 0;
                go(b);
                for (b.m.out[0].audio.data[0][0..64]) |y| {
                    if (before <= 0 and y[0] > 0) ups += 1;
                    before = y[0];
                }
            }
            return @floatFromInt(ups);
        }
    };
    const b = try Bench.init(.hammerhead);
    defer b.deinit();
    const in = &b.hand.in;
    in.voices = 1;
    in.note_count = 0;
    in.rewired = false;
    @memset(&in.count, 0);
    b.set("PITCH HZ", 100);
    b.set("SWEEP", 0);
    b.set("DECAY MS", 4000);
    var notes = sig.Notes{};
    notes.clear();
    for ([_]struct { i32, u7, bool, f32, f64 }{ .{ 0, 72, false, 0, 100 }, .{ 1, 72, false, 0, 200 }, .{ 1, 72, true, 0, 100 }, .{ 1, 48, false, 1, 100 }, .{ 0, 60, false, 2, 400 } }) |x| {
        b.set("KEYS", x[0]);
        in.count[3] = if (x[3] == 0) 0 else 1;
        for (0..64) |i| in.values[3][0][i] = sig.both(x[3]);
        notes.clear();
        _ = notes.push(.{ .frame = 0, .on = true, .lane = if (x[2]) 3 else 0, .pitch = x[1], .velocity = 100, .drum = x[2] });
        in.notes[0] = &notes;
        in.note_count = 1;
        sounds.go(b);
        in.note_count = 0;
        try std.testing.expectApproxEqAbs(x[4], sounds.hz(b), 3);
    }
}
