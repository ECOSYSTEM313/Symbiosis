//! The amplifiers against what is known of the real ones: data sheets of the tubes,
//! published voltages, and how many watts such amplifiers have. Then what the two
//! devices make of them.
const std = @import("std");
const amps = @import("amps.zig");
const Cabs = @import("cabs.zig");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const twins = fx.twins;
const Amp = amps.Amp;
const Pair = d.Pair;
const expect = std.testing.expect;
const about = std.testing.expectApproxEqRel;

test "tubes in the amplifiers draw about what their data sheets say" {
    // Grid, plate and screen in volts, and the current in milliamperes.
    for ([_]struct { amps.Bottle, f64, f64, f64 }{
        .{ .v6, -12.5, 250, 45 }, .{ .l6, -14, 250, 72 }, .{ .l84, -7.3, 250, 48 }, .{ .l34, -12.2, 250, 100 }, .{ .big, -14, 250, 140 }, .{ .kt, -15, 250, 140 },
    }) |x| {
        errdefer std.debug.print("{t}: {d} mA\n", .{ x[0], 1000 * x[0].current(x[1], x[2], x[2]) });
        try about(x[3], 1000 * x[0].current(x[1], x[2], x[2]), 0.17);
    }
    for ([_]struct { amps.Small, f64, f64, f64 }{
        .{ .ax7, -2, 250, 1.2 }, .{ .at7, -2, 250, 10 }, .{ .au7, -8.5, 250, 10.5 }, .{ .ay7, -4, 250, 3 }, .{ .sl7, -2, 250, 2.3 },
    }) |x| {
        errdefer std.debug.print("{t}: {d} mA\n", .{ x[0], 1000 * amps.triode(x[0], x[1], x[2]) });
        try about(x[3], 1000 * amps.triode(x[0], x[1], x[2]), 0.3);
    }
}
test "the stages of the high gain amplifier rest at the voltages published for such a one" {
    // From cathode to plate, and from cathode to grid.
    for ([_][2]f64{ .{ 176, 1.5 }, .{ 240, 2 }, .{ 336, 4 } }, 0..) |x, i| {
        const r = amps.resting(.lava_field, i);
        errdefer std.debug.print("stage {d}: {any}\n", .{ i, r });
        try about(x[0], r.plate - r.cathode, 0.08);
        try about(x[1], r.cathode, 0.1);
    }
}
fn own(a: Amp) amps.Build {
    return .{ .front = a, .tone = a, .power = a, .supply = amps.supplyOf(a) };
}
fn driverOf(a: Amp) amps.Driver {
    return Cabs.boxOf(Cabs.own(a)).driver;
}
const quick = 192000;
/// A tone through the output stage alone: its own part of what is on the wires, and how
/// much is added to it.
fn output(h: *amps.Head, level: f64) [2]f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    var sum: f64 = 0;
    const n = 9600;
    for (0..3 * n) |i| {
        const p = std.math.tau * 400 * @as(f64, @floatFromInt(i)) / quick;
        const y = h.power.tick(level * @sin(p)).wire;
        if (i < 2 * n) continue;
        sum += y * y;
        re += y * @sin(p);
        im += y * @cos(p);
    }
    const first = @sqrt(2 * (re * re + im * im)) / n;
    return .{ first, @sqrt(@max(0, sum / n - first * first)) / first };
}
test "each output stage has the watts that such an amplifier has, before it bends by a tenth" {
    for (std.enums.values(Amp), [_][2]f64{
        .{ 10, 20 }, .{ 35, 65 },   .{ 70, 120 }, .{ 25, 50 },  .{ 85, 190 },  .{ 60, 180 },  .{ 85, 190 }, .{ 80, 150 }, .{ 50, 120 },
        .{ 25, 60 }, .{ 200, 350 }, .{ 85, 190 }, .{ 90, 160 }, .{ 150, 260 }, .{ 230, 380 },
    }) |a, range| {
        var h = amps.Head{};
        var most: f64 = 0;
        var level: f64 = 0.2;
        while (level < 200) : (level *= 1.25) {
            h.prepare(own(a), driverOf(a), quick);
            h.turn(.{});
            const y = output(&h, level);
            if (y[1] > 0.1) break;
            most = amps.watts(a, y[0]);
        }
        errdefer std.debug.print("{t}: {d} W\n", .{ a, most });
        try expect(most > range[0] and most < range[1]);
    }
}
test "a soft supply gives way under a loud tone and comes back, and a stiff one stands" {
    var fell: [2]f64 = undefined;
    for ([_]usize{ 0, 4 }, &fell) |supply, *f| {
        var h = amps.Head{};
        var b = own(.wheatfield);
        b.supply = supply;
        h.prepare(b, driverOf(.wheatfield), quick);
        h.turn(.{});
        const rest = h.power.plate;
        _ = output(&h, 6);
        f.* = 1 - h.power.plate / rest;
        for (0..quick / 4) |_| _ = h.power.tick(0);
        try about(rest, h.power.plate, 0.02);
    }
    errdefer std.debug.print("{any}\n", .{fell});
    try expect(fell[0] < 0.01 and fell[1] > 0.1);
}
test "feedback makes an output stage quieter and cleaner" {
    var heard: [2][2]f64 = undefined;
    for ([_]f64{ 0, 1 }, &heard) |back, *y| {
        var h = amps.Head{};
        h.prepare(own(.slate), driverOf(.slate), quick);
        h.turn(.{ .back = back, .presence = 0 });
        y.* = output(&h, if (back == 0) 1 else 2.5);
    }
    errdefer std.debug.print("{any}\n", .{heard});
    // About as loud for 2.5 times the input, with less of what does not belong.
    try expect(heard[1][0] < 1.4 * heard[0][0]);
    try expect(heard[1][1] < 0.7 * heard[0][1]);
}
/// How loud a network lets one frequency through, in dB.
fn through(out: []const f32, hz: f64) f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    for (out, 0..) |y, i| {
        const p = std.math.tau * hz * @as(f64, @floatFromInt(i)) / 192000;
        re += y * @cos(p);
        im += y * @sin(p);
    }
    return 10 * @log10(re * re + im * im);
}
test "the tone networks have the hollow that is published for them, and three knobs that work" {
    var out: [48000]f32 = undefined;
    const lowest = struct {
        fn of(x: []const f32) f64 {
            var low: f64 = 100;
            var hz: f64 = 150;
            while (hz < 2000) : (hz *= 1.1) low = @min(low, through(x, hz));
            return low;
        }
    }.of;
    // With MID up, some 10 dB for the large tweed and 7 for the British one.
    for ([_]Amp{ .wheatfield, .slate }, [_]f64{ -10, -7 }) |a, wish| {
        amps.network(a, a, .{ .bass = 0.5, .mid = 1, .treble = 0.5 }, 192000, &out);
        errdefer std.debug.print("{t}: {d}\n", .{ a, lowest(&out) });
        try std.testing.expectApproxEqAbs(wish, lowest(&out), 1.6);
    }
    for (std.enums.values(Amp)) |a| {
        const hz = [3]f64{ 60, 500, 5000 };
        var ends: [3][2]f64 = undefined;
        for (0..3) |knob| for ([_]f64{ 0, 1 }, 0..) |v, k| {
            var x = amps.Knobs{};
            if (knob == 0) x.bass = v;
            if (knob == 1) x.mid = v;
            if (knob == 2) x.treble = v;
            amps.network(a, a, x, 192000, &out);
            ends[knob][k] = through(&out, hz[knob]);
        };
        errdefer std.debug.print("{t}: {any}\n", .{ a, ends });
        if (amps.hasTones(a)) try expect(ends[0][1] > ends[0][0] + 5 and ends[1][1] > ends[1][0] + 2);
        try expect(ends[2][1] > ends[2][0] + 5);
    }
}

fn rig(kind: fx.Kind, settings: []const struct { []const u8, i32 }) !t.Rig {
    var r = try t.Rig.init(kind);
    for (settings) |x| r.set(x[0], x[1]);
    return r;
}
/// A string that is plucked twice a second, about as loud as one that was recorded.
fn pluck(x: []Pair, hz: f64) void {
    for (x, 0..) |*y, i| {
        const at = @as(f64, @floatFromInt(i % 24000)) / 48000;
        const f = hz * std.math.pow(f64, 2, @as(f64, @floatFromInt(i / 24000 % 4 * 5)) / 12);
        var v: f64 = 0;
        for (1..12) |k| {
            const n: f64 = @floatFromInt(k);
            v += @sin(std.math.pi * n * 0.22) / n * @exp(-at * (1.5 + n * 0.9)) * @sin(std.math.tau * f * n * at);
        }
        y.* = d.both(@floatCast(0.3 * v * (1 - @exp(-at * 2000))));
    }
}
const kinds = [_]fx.Kind{ .twin_buttes, .two_whales };
test "every amplifier is about as loud as the others, and all of them push the same way" {
    const s = try t.Sound.init(48000);
    defer s.deinit();
    for (kinds, [_]f64{ 110, 55 }) |kind, hz| {
        pluck(s.x, hz);
        for (0..fx.params(kind)[twins.at(0, .amp)].labels.?.len) |i| {
            var a = try rig(kind, &.{ .{ "MODE", 0 }, .{ "BLEND", 0 }, .{ "AMP A", @intCast(i) }, .{ "ROOM", 0 } });
            defer a.deinit();
            a.run(s.x, s.y, .{});
            const loud = t.power(s.y[12000..]);
            errdefer std.debug.print("{t} {d}: {d}\n", .{ kind, i, loud });
            try expect(loud > 0.17 and loud < 0.31);
            // Beside any other one on the same cabinet, a low tone gets no hole.
            for (0..fx.params(kind)[twins.at(0, .amp)].labels.?.len) |j| {
                var both: [2]f32 = undefined;
                for ([_]i32{ 0, 1 }, &both) |turned, *v| {
                    var b = try rig(kind, &.{ .{ "MODE", 0 }, .{ "AMP A", @intCast(i) }, .{ "AMP B", @intCast(j) }, .{ "PHASE B", turned }, .{ "ROOM", 0 }, .{ "GAIN A", 25 }, .{ "GAIN B", 25 } });
                    defer b.deinit();
                    t.sine(s.x[0..6000], 200, 0.02);
                    b.run(s.x[0..6000], s.y[0..6000], .{});
                    v.* = t.tone(s.y[3600..6000], 200, 0);
                }
                errdefer std.debug.print("{t} {d} with {d}: {any}\n", .{ kind, i, j, both });
                try expect(both[0] > both[1]);
            }
            pluck(s.x, hz);
        }
    }
}
test "mono plays through one cabinet, stereo through one on each side, and the third way keeps left and right apart" {
    const s = try t.Sound.init(24000);
    defer s.deinit();
    t.sine(s.x, 220, 0.1);
    for (kinds) |kind| {
        const run = struct {
            fn f(k: fx.Kind, sound: t.Sound, settings: []const struct { []const u8, i32 }) ![2]f32 {
                var r = try t.Rig.init(k);
                defer r.deinit();
                r.set("ROOM", 0);
                for (settings) |x| r.set(x[0], x[1]);
                r.run(sound.x, sound.y, .{});
                return .{ t.tone(sound.y[12000..], 220, 0), t.tone(sound.y[12000..], 220, 1) };
            }
        }.f;
        const mono = try run(kind, s, &.{.{ "MODE", 0 }});
        try expect(mono[0] == mono[1] and mono[0] > 0.02);
        const stereo = try run(kind, s, &.{});
        try expect(@abs(stereo[0] - stereo[1]) > 0.004 and stereo[0] > 0.02 and stereo[1] > 0.02);
        const only = try run(kind, s, &.{.{ "BLEND", 0 }});
        try expect(only[0] > 0.02 and only[1] < 0.0001);
        const narrow = try run(kind, s, &.{.{ "WIDTH", 0 }});
        try expect(@abs(narrow[0] - narrow[1]) < 0.0001);
        // Only the left cable plays.
        for (s.x) |*x| x.* = .{ x[0], 0 };
        const each = try run(kind, s, &.{.{ "MODE", 2 }});
        try expect(each[0] > 0.02 and each[1] < 0.0001);
        t.sine(s.x, 220, 0.1);
        // The lows go to A, on the left, and the highs to B, on the right.
        const split = try run(kind, s, &.{.{ "SPLIT HZ", 1500 }});
        errdefer std.debug.print("{any}\n", .{split});
        try expect(split[0] > 0.02 and split[1] < 0.1 * split[0]);
        const direct = try run(kind, s, &.{.{ "DIRECT", 100 }});
        try std.testing.expectApproxEqAbs(0.1, direct[0], 0.001);
    }
}
test "whatever is put together plays, stays a number and falls silent" {
    const s = try t.Sound.init(24000);
    defer s.deinit();
    pluck(s.x[0..9600], 82);
    var random = std.Random.DefaultPrng.init(11);
    const r = random.random();
    for (0..90) |round| {
        const kind = kinds[round % 2];
        var a = try t.Rig.init(kind);
        defer a.deinit();
        a.set("MODE", 0);
        a.set("BLEND", 0);
        a.set("ROOM", 0);
        for ([_][]const u8{ "AMP A", "PREAMP A", "TONE A", "POWER A", "TUBES A", "SUPPLY A" }) |name| for (fx.params(kind), 0..) |p, i| if (std.mem.eql(u8, p.name, name)) {
            a.values[i] = @floatFromInt(r.intRangeAtMost(i32, p.min, p.max));
        };
        a.run(s.x, s.y, .{});
        const loud = t.power(s.y[1200..9600]);
        const rest = t.power(s.y[21600..]);
        errdefer std.debug.print("round {d}, {any}: {d}, then {d}\n", .{ round, a.values[10..23], loud, rest });
        try expect(loud > 0.015 and loud < 0.9);
        try expect(rest < 0.02 * loud);
    }
}
test "another amplifier or other tubes come in without a click" {
    const s = try t.Sound.init(4 * 9600);
    defer s.deinit();
    t.sine(s.x, 110, 0.03);
    for (kinds) |kind| {
        var a = try rig(kind, &.{ .{ "ROOM", 0 }, .{ "GAIN A", 20 }, .{ "GAIN B", 20 } });
        defer a.deinit();
        for ([_]struct { []const u8, i32 }{ .{ "LEVEL A", 0 }, .{ "AMP A", 0 }, .{ "TUBES A", 3 }, .{ "MODE", 0 } }, 0..) |x, i| {
            a.set(x[0], x[1]);
            a.run(s.x[i * 9600 ..][0..9600], s.y[i * 9600 ..][0..9600], .{});
        }
        var usual: f32 = 0;
        for (4800..9600) |i| usual = @max(usual, d.loudest(s.y[i] - s.y[i - 1] * d.both(2) + s.y[i - 2]));
        for (9600..s.y.len) |i| {
            const bend = d.loudest(s.y[i] - s.y[i - 1] * d.both(2) + s.y[i - 2]);
            errdefer std.debug.print("{t}: {d} at {d}, usually {d}\n", .{ kind, bend, i, usual });
            try expect(bend < 0.01 + 2 * usual);
        }
    }
}
test "what a panel says about an amplifier fits, and there is something for each" {
    try expect(Amp.names.len == std.enums.values(Amp).len and Amp.hints.len == Amp.names.len and Amp.power.len == Amp.names.len);
    for (Amp.hints, Amp.names) |x, y| try expect(x.len <= 15 and y.len <= 12);
}
test "harmonics that fold back stay far below the note" {
    const s = try t.Sound.init(96000);
    defer s.deinit();
    // A high note of a guitar, and a tone far above its last fret.
    for ([_]f32{ 1174, 4978 }, [_]f32{ -44, -24 }) |note, most| {
        t.sine(s.x, note, 0.1);
        for ([_]i32{ 2, 5, 7 }) |amp| {
            var a = try rig(.twin_buttes, &.{ .{ "MODE", 0 }, .{ "BLEND", 0 }, .{ "AMP A", amp }, .{ "GAIN A", 80 }, .{ "CAB A", 11 } });
            defer a.deinit();
            a.run(s.x, s.y, .{});
            const heard = t.tone(s.y[48000..72000], note, 0);
            var worst: f32 = 0;
            var hz: f32 = 200;
            while (hz < 20000) : (hz += 2) {
                const k = @round(hz / note);
                if (k > 0 and @abs(hz - k * note) < 40) continue;
                worst = @max(worst, t.tone(s.y[48000..72000], hz, 0));
            }
            const below = d.decibels(worst / heard);
            errdefer std.debug.print("folded: amp {d} at {d} Hz: {d:.1} dB\n", .{ amp, note, below });
            try expect(below < most);
        }
    }
}
