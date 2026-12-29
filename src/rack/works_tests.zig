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

fn playClock(b: @import("vintage_tests.zig").Bench, position: f64, frames: usize) void {
    b.hand.in.voices = 1;
    b.hand.in.note_count = 0;
    b.hand.in.rewired = false;
    b.m.process(&b.hand.in, &.{ .position = position, .increment = 0.04, .tempo = 120, .rate = 48000, .playing = true, .frames = frames, .jump = position == 0 }, 0, frames);
}

test "long sync keeps saved modular clocks and advances Orb Weaver on the selected boundary" {
    const Bench = @import("vintage_tests.zig").Bench;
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
