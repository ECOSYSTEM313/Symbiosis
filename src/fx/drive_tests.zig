//! What the pedals, the amplifier, the cabinet and the three echoes do to a
//! sound.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const expect = std.testing.expect;
const rate = 48000;

/// A tone through one effect with some settings: how loud it comes out, and how
/// large the second and third harmonic are beside the tone itself.
const Heard = struct { power: f32, first: f32, second: f32, third: f32 };
fn heard(kind: fx.Kind, settings: []const struct { []const u8, i32 }, hz: f32, level: f32) !Heard {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    var r = try t.Rig.init(kind);
    defer r.deinit();
    for (settings) |v| r.set(v[0], v[1]);
    t.sine(s.x, hz, level);
    r.run(s.x, s.y, .{});
    const y = s.y[rate / 2 ..];
    const first = t.tone(y, hz, 0);
    return .{ .power = t.power(y), .first = first, .second = t.tone(y, 2 * hz, 0) / first, .third = t.tone(y, 3 * hz, 0) / first };
}

test "each pedal clips in its own way, and they are about as loud as each other" {
    var all: [6]Heard = undefined;
    for (&all, 0..) |*h, i| {
        h.* = try heard(.fuzz_pedals, &.{.{ "CIRCUIT", @intCast(i) }}, 220, 0.25);
        errdefer std.debug.print("circuit {d}: {any}\n", .{ i, h.* });
        try expect(h.power > 0.15 and h.power < 0.4);
        try expect(h.third > 0.03);
    }
    // One diode against two bends one half of the wave more than the other,
    // which makes the harmonics that even clipping has none of.
    errdefer std.debug.print("{any}\n", .{all});
    try expect(all[0].second < 0.01);
    try expect(all[1].second > 0.03);
    try expect(all[5].second > 0.03);
}
test "the germanium fuzz cleans up when less plays into it" {
    const soft = try heard(.fuzz_pedals, &.{.{ "CIRCUIT", 5 }}, 220, 0.01);
    const loud = try heard(.fuzz_pedals, &.{.{ "CIRCUIT", 5 }}, 220, 0.25);
    errdefer std.debug.print("{any} {any}\n", .{ soft, loud });
    try expect(soft.second + soft.third < 0.6 * (loud.second + loud.third));
}
test "the germanium fuzz rests near half its battery, and choosing it makes no thump" {
    var z = fx.Porcupine.Fuzz{};
    z.rest(.{ .fuzz = 0.5, .source = 1000, .step = 1.0 / 192000.0 });
    // The collector of the second transistor, of a battery of 9 V.
    try expect(z.x[4] > 4 and z.x[4] < 5.5);
    const s = try t.Sound.init(rate / 2);
    defer s.deinit();
    var r = try t.Rig.init(.fuzz_pedals);
    defer r.deinit();
    r.run(s.x, s.y, .{});
    r.set("CIRCUIT", 5);
    r.run(s.x, s.y, .{});
    for (s.y) |y| try expect(d.loudest(y) < 0.01);
}

test "a pedal gives each side the same whether it is worked out once or twice" {
    const s = try t.Sound.init(rate / 4);
    defer s.deinit();
    const apart = try std.testing.allocator.alloc(Pair, s.x.len);
    defer std.testing.allocator.free(apart);
    for ([_]i32{ 0, 3, 5 }) |circuit| {
        // The same on both sides, and then a second time with the right side
        // silent, so that the two go their own ways.
        var one = try t.Rig.init(.fuzz_pedals);
        defer one.deinit();
        one.set("CIRCUIT", circuit);
        t.sine(s.x, 220, 0.25);
        one.run(s.x, s.y, .{});
        var two = try t.Rig.init(.fuzz_pedals);
        defer two.deinit();
        two.set("CIRCUIT", circuit);
        for (s.x) |*x| x.* = .{ x[0], 0 };
        two.run(s.x, apart, .{});
        for (s.y, apart) |a, b| {
            try std.testing.expectApproxEqAbs(a[0], b[0], 1e-5);
            try std.testing.expectApproxEqAbs(a[0], a[1], 1e-5);
        }
    }
}

/// What the tone network does to a tone, in dB.
fn network(treble: f64, bass: f64, mid: f64, hz: f64) f64 {
    var s = fx.Elk.Stack{};
    const step = 1.0 / 192000.0;
    s.set(.british, treble, bass, mid, step);
    var most: f64 = 0;
    for (0..96000) |i| {
        const y = s.tick(0, @sin(std.math.tau * hz * @as(f64, @floatFromInt(i)) * step));
        if (i > 48000) most = @max(most, @abs(y));
    }
    return 20 * std.math.log10(most);
}
test "the tone network scoops the middle, and its knobs pull on each other" {
    const low = network(0.5, 0.5, 0.5, 90);
    const middle = network(0.5, 0.5, 0.5, 600);
    const high = network(0.5, 0.5, 0.5, 5000);
    errdefer std.debug.print("{d} {d} {d}\n", .{ low, middle, high });
    try expect(middle < low - 1 and middle < high - 2);
    // Each knob has its own band.
    try expect(network(0.5, 0.95, 0.5, 90) - network(0.5, 0.05, 0.5, 90) > 6);
    try expect(network(0.5, 0.5, 0.95, 600) - network(0.5, 0.5, 0.05, 600) > 5);
    const treble = network(0.95, 0.5, 0.5, 5000) - network(0.05, 0.5, 0.5, 5000);
    try expect(treble > 6);
    // And what one does depends on where another stands.
    try expect(network(0.95, 0.5, 0.05, 5000) - network(0.05, 0.5, 0.05, 5000) > treble + 6);
}
test "every amplifier bends more as its gain goes up" {
    for (0..6) |model| {
        const low = try heard(.tube_amp, &.{ .{ "MODEL", @intCast(model) }, .{ "GAIN", 5 } }, 220, 0.1);
        const high = try heard(.tube_amp, &.{ .{ "MODEL", @intCast(model) }, .{ "GAIN", 95 } }, 220, 0.1);
        errdefer std.debug.print("model {d}: {any} {any}\n", .{ model, low, high });
        try expect(high.second + high.third > low.second + low.third + 0.02);
    }
}
test "the supply of a tube amplifier gives way to what is loud, and not to what is soft" {
    const tweed = struct {
        fn f(sag: i32, level: f32) !f32 {
            return (try heard(.tube_amp, &.{ .{ "MODEL", 1 }, .{ "MASTER", 80 }, .{ "SAG", sag } }, 220, level)).power;
        }
    }.f;
    const soft = [2]f32{ try tweed(0, 0.001), try tweed(100, 0.001) };
    const loud = [2]f32{ try tweed(0, 0.5), try tweed(100, 0.5) };
    errdefer std.debug.print("{any} {any}\n", .{ soft, loud });
    try expect(soft[1] > 0.97 * soft[0]);
    try expect(loud[1] < 0.9 * loud[0]);
}

/// What a cabinet does to a soft tone, in dB.
fn cabinet(settings: []const struct { []const u8, i32 }, hz: f32) !f32 {
    var all: [8]struct { []const u8, i32 } = undefined;
    all[0] = .{ "PUSH", 0 };
    all[1] = .{ "ROOM", 0 };
    @memcpy(all[2..][0..settings.len], settings);
    return d.decibels((try heard(.mic_cabinet, all[0 .. settings.len + 2], hz, 0.1)).first / 0.1);
}
test "each cabinet has no far top and no deep bottom, and the radio has neither bass nor much treble" {
    for (0..6) |cab| {
        const set = [_]struct { []const u8, i32 }{.{ "CAB", @intCast(cab) }};
        const middle = try cabinet(&set, 1000);
        const top = try cabinet(&set, 12000);
        const bottom = try cabinet(&set, 25);
        errdefer std.debug.print("cab {d}: {d} {d} {d}\n", .{ cab, bottom, middle, top });
        try expect(top < middle - 20);
        try expect(bottom < middle - 8);
    }
    try expect(try cabinet(&.{.{ "CAB", 5 }}, 110) < try cabinet(&.{.{ "CAB", 2 }}, 110) - 20);
}
test "the edge of a cone is darker than its middle, and a close microphone has more bass" {
    const middle = try cabinet(&.{.{ "EDGE", 0 }}, 4000);
    const edge = try cabinet(&.{.{ "EDGE", 100 }}, 4000);
    const close = try cabinet(&.{.{ "DIST CM", 1 }}, 120);
    const far = try cabinet(&.{.{ "DIST CM", 60 }}, 120);
    errdefer std.debug.print("{d} {d} {d} {d}\n", .{ middle, edge, close, far });
    try expect(edge < middle - 4);
    try expect(close > far + 3);
}
test "the room of a cabinet hears the speaker, and gives back no bass that it does not make" {
    // The radio makes hardly anything at 100 Hz. With the microphone far away and all of the
    // room, that must still be so.
    const set = [_]struct { []const u8, i32 }{ .{ "CAB", 5 }, .{ "ROOM", 100 }, .{ "DIST CM", 100 } };
    const bass = try cabinet(&set, 100);
    const middle = try cabinet(&set, 1000);
    // Without the room it is the same bass, so the room adds none.
    const dry = try cabinet(&.{ .{ "CAB", 5 }, .{ "DIST CM", 100 } }, 100);
    errdefer std.debug.print("{d} dB at 100 Hz, {d} dB at 1 kHz, {d} dB at 100 Hz without the room\n", .{ bass, middle, dry });
    try expect(bass < middle - 20);
    try expect(bass < dry + 6);
    // The walls are still heard: they change a tone that the speaker does make.
    try expect(@abs(middle - try cabinet(&.{ .{ "CAB", 5 }, .{ "DIST CM", 100 } }, 1000)) > 0.5);
}

/// Where in a stretch of sound it is loudest.
fn loudest(y: []const Pair, from: usize, to: usize) usize {
    var at = from;
    for (from..to) |i| {
        if (d.loudest(y[i]) > d.loudest(y[at])) at = i;
    }
    return at;
}
/// A count of frames for a count of milliseconds.
fn ms(x: usize) usize {
    return x * rate / 1000;
}
test "the heads of Echo Canyon play where they stand, on tape and on a drum" {
    for ([2]usize{ 380, 400 }, 0..) |second, model| {
        const s = try t.Sound.init(rate);
        defer s.deinit();
        var r = try t.Rig.init(.echo_canyon);
        defer r.deinit();
        r.set("MODEL", @intCast(model));
        r.set("TIME MS", 200);
        for ([_][]const u8{ "FEEDBACK", "WOW", "AGE", "SPREAD" }) |name| r.set(name, 0);
        r.set("MIX", 100);
        s.x[0] = both(0.5);
        r.run(s.x, s.y, .{});
        const one = loudest(s.y, ms(100), ms(290));
        const two = loudest(s.y, ms(290), ms(600));
        errdefer std.debug.print("model {d}: {d} and {d}\n", .{ model, one, two });
        try expect(@abs(@as(i64, @intCast(one)) - @as(i64, @intCast(ms(200)))) < ms(5));
        try expect(@abs(@as(i64, @intCast(two)) - @as(i64, @intCast(ms(second)))) < ms(5));
    }
}
/// The frequency of a tone, from how often it crosses zero on the way up.
fn pitch(y: []const Pair) f32 {
    var first: usize = 0;
    var last: usize = 0;
    var count: usize = 0;
    for (1..y.len) |i| {
        const a: [2]f32 = y[i - 1];
        const b: [2]f32 = y[i];
        if (a[0] < 0 and b[0] >= 0) {
            if (count == 0) first = i;
            last = i;
            count += 1;
        }
    }
    if (count < 2) return 0;
    return @as(f32, @floatFromInt(count - 1)) * rate / @as(f32, @floatFromInt(last - first));
}
test "turning the time of Echo Canyon bends what is on the way, and stopping it ends it" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    var r = try t.Rig.init(.echo_canyon);
    defer r.deinit();
    r.set("HEADS", 0);
    r.set("TIME MS", 200);
    for ([_][]const u8{ "FEEDBACK", "WOW", "AGE", "INERTIA" }) |name| r.set(name, 0);
    r.set("MIX", 100);
    t.sine(s.x, 440, 0.25);
    r.run(s.x[0..rate], s.y[0..rate], .{});
    // The motor at half its speed: what was recorded fast now comes by slowly.
    r.set("TIME MS", 400);
    r.run(s.x[rate..], s.y[rate..], .{});
    const bent = pitch(s.y[rate + ms(60) .. rate + ms(360)]);
    const after = pitch(s.y[rate + ms(600) .. rate * 2]);
    errdefer std.debug.print("{d} then {d}\n", .{ bent, after });
    try expect(@abs(bent - 220) < 8);
    try expect(@abs(after - 440) < 4);
    r.set("STOP", 1);
    r.set("FEEDBACK", 100);
    r.run(s.x, s.y, .{});
    try expect(t.power(s.y[rate..]) < 0.001);
}

test "the patterns of Cricket have their taps where their names say" {
    var at: [8]f32 = undefined;
    const Table = fx.Cricket.Table;
    Table.places(&at, .even, 0);
    for (at, 1..) |x, i| try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(i)) / 8, x, 1e-6);
    // Five taps as evenly as they go into sixteen steps.
    var five: [5]f32 = undefined;
    Table.places(&five, .euclid, 0);
    for (five, [_]f32{ 4, 7, 10, 13, 16 }) |x, step| try std.testing.expectApproxEqAbs(step / 16, x, 1e-6);
    for (std.enums.values(fx.Cricket.Pattern)) |pattern| {
        Table.places(&at, pattern, 3);
        errdefer std.debug.print("{t}: {any}\n", .{ pattern, at });
        for (at, 0..) |x, i| try expect(x > 0 and x <= 1 and (i == 0 or x >= at[i - 1]));
        if (pattern != .scatter) try std.testing.expectApproxEqAbs(@as(f32, 1), at[7], 1e-6);
    }
    var again: [8]f32 = undefined;
    var other: [8]f32 = undefined;
    Table.places(&at, .scatter, 7);
    Table.places(&again, .scatter, 7);
    Table.places(&other, .scatter, 8);
    try std.testing.expectEqualSlices(f32, &at, &again);
    try expect(!std.mem.eql(f32, &at, &other));
}
test "the taps of Cricket sound at their places in the time" {
    const s = try t.Sound.init(rate + 4800);
    defer s.deinit();
    var r = try t.Rig.init(.cricket);
    defer r.deinit();
    r.set("TAPS", 4);
    r.set("SYNC", 0);
    r.set("TIME MS", 1000);
    r.set("SHAPE", 0);
    r.set("TILT", 0);
    r.set("MIX", 100);
    s.x[0] = both(0.5);
    r.run(s.x, s.y, .{});
    for (1..5) |k| {
        const at = loudest(s.y, ms(250 * k - 100), ms(250 * k + 90));
        errdefer std.debug.print("tap {d}: {d}\n", .{ k, at });
        try expect(@abs(@as(i64, @intCast(at)) - @as(i64, @intCast(ms(250 * k)))) < 48);
        try expect(d.loudest(s.y[at]) > 0.05);
    }
    // Nothing between them.
    for (s.y[ms(300)..ms(450)]) |y| try expect(d.loudest(y) < 0.001);
}

/// The strongest frequency in a stretch of sound.
fn strongest(y: []const Pair) f32 {
    var best: f32 = 0;
    var hz: f32 = 200;
    var found: f32 = 0;
    while (hz < 3000) : (hz += 4) {
        const level = t.tone(y, hz, 0);
        if (level > best) {
            best = level;
            found = hz;
        }
    }
    return found;
}
/// A short note of 440 Hz through Mockingbird.
fn called(settings: []const struct { []const u8, i32 }, s: t.Sound) !void {
    var r = try t.Rig.init(.mockingbird);
    defer r.deinit();
    r.set("SYNC", 0);
    r.set("DETUNE", 0);
    r.set("MIX", 100);
    for (settings) |v| r.set(v[0], v[1]);
    t.sine(s.x[0..ms(200)], 440, 0.3);
    r.run(s.x, s.y, .{});
}
test "each repeat of Mockingbird climbs by the interval again" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    try called(&.{ .{ "TIME MS", 500 }, .{ "FEEDBACK", 90 } }, s);
    const first = strongest(s.y[ms(520)..ms(680)]);
    const second = strongest(s.y[ms(1020)..ms(1180)]);
    errdefer std.debug.print("{d} then {d}\n", .{ first, second });
    try expect(@abs(first - 880) < 30);
    try expect(@abs(second - 1760) < 60);
}
test "the four taps of Mockingbird are the notes of the chord" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    try called(&.{ .{ "MODE", 1 }, .{ "CHORD", 0 }, .{ "TIME MS", 300 }, .{ "FEEDBACK", 0 } }, s);
    for ([4]f32{ 4, 7, 12, 16 }, 1..) |steps, k| {
        const want = 440 * @exp2(steps / 12);
        const got = strongest(s.y[ms(300 * k + 20)..ms(300 * k + 180)]);
        errdefer std.debug.print("tap {d}: {d}, not {d}\n", .{ k, got, want });
        try expect(@abs(got - want) < want * 0.03);
    }
}
test "in reverse, what was played later is heard sooner" {
    var out: [2]usize = undefined;
    for ([2]usize{ 12000, 16000 }, &out) |played, *at| {
        const s = try t.Sound.init(rate);
        defer s.deinit();
        var r = try t.Rig.init(.mockingbird);
        defer r.deinit();
        r.set("MODE", 2);
        r.set("SYNC", 0);
        r.set("TIME MS", 500);
        r.set("INTERVAL", 0);
        r.set("DETUNE", 0);
        r.set("FEEDBACK", 0);
        r.set("MIX", 100);
        s.x[played] = both(0.5);
        r.run(s.x, s.y, .{});
        at.* = loudest(s.y, played + 100, rate);
    }
    errdefer std.debug.print("{any}\n", .{out});
    // 4000 frames later in, 4000 frames sooner out.
    try expect(@abs(@as(i64, @intCast(out[0])) - 36000) < 200);
    try expect(@abs(@as(i64, @intCast(out[1])) - 32000) < 200);
}
