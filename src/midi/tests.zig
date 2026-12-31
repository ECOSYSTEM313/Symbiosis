const std = @import("std");
const midi = @import("root.zig");
const flow = @import("flow.zig");
const steps = @import("steps.zig");
const shape = @import("shape.zig");
const theory = @import("theory");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const alloc = std.testing.allocator;

const rate = 48000;
/// 125 beats per minute make a beat of 23040 frames, or 24 frames per tick.
const tick = 24;
const Event = struct { at: usize, on: bool, pitch: u7, velocity: u7 = 100, lane: u4 = 0 };

/// Runs one device and keeps what comes out, as a listener would take it.
const Bench = struct {
    device: midi.Any,
    values: [32]i32 = undefined,
    kind: midi.Kind,
    playing: bool = true,
    started: bool = false,
    off: bool = false,
    rewired: bool = false,
    now: usize = 0,
    chords: ?*const theory.Harmony = null,
    /// The size of the next blocks.
    block: usize = 64,
    heard: std.ArrayList(Event) = .empty,
    down: [midi.lanes][128]bool = @splat(@splat(false)),

    fn init(kind: midi.Kind) !Bench {
        var b = Bench{ .device = try midi.create(alloc, kind), .kind = kind };
        for (midi.params(kind), b.values[0..midi.params(kind).len]) |p, *v| v.* = p.initial;
        return b;
    }
    fn deinit(b: *Bench) void {
        midi.destroy(b.device, alloc);
        b.heard.deinit(alloc);
    }
    fn set(b: *Bench, name: []const u8, value: i32) void {
        for (midi.params(b.kind), 0..) |p, i| if (std.mem.eql(u8, p.name, name)) {
            std.debug.assert(value >= p.min and value <= p.max);
            b.values[i] = value;
            return;
        };
        unreachable;
    }
    /// Plays these events, which are in order, up to a time.
    fn run(b: *Bench, events: []const Event, until: usize) !void {
        var i: usize = 0;
        while (i < events.len and events[i].at < b.now) i += 1;
        while (b.now < until) {
            const n = @min(b.block, until - b.now);
            var in = midi.Notes{};
            while (i < events.len and events[i].at < b.now + n) : (i += 1) {
                const e = events[i];
                try expect(in.push(.{ .frame = @intCast(e.at - b.now), .on = e.on, .lane = e.lane, .pitch = e.pitch, .velocity = if (e.on) e.velocity else 0, .drum = e.lane == 3 }));
            }
            var out: [1 + midi.lanes]midi.Notes = @splat(.{});
            var to: midi.Out = undefined;
            for (&to, &out) |*a, *o| a.* = o;
            const clock = midi.Clock{ .rate = rate, .playing = b.playing, .jump = b.playing and !b.started, .position = @as(f64, @floatFromInt(b.now)) / tick, .step = 1.0 / @as(f64, tick), .frames = n, .place = @as(f64, @floatFromInt(b.now)) / tick, .chords = b.chords };
            b.started = b.playing;
            midi.run(b.device, b.values[0..midi.params(b.kind).len], &.{&in}, &clock, b.rewired, b.off, &to);
            b.rewired = false;
            try b.listen(&out, n);
            b.now += n;
        }
    }
    fn listen(b: *Bench, out: *const [1 + midi.lanes]midi.Notes, frames: usize) !void {
        var apart: usize = 0;
        for (out[1..], 0..) |*o, lane| {
            apart += o.count;
            for (o.slice()) |n| try expectEqual(lane, n.lane);
        }
        try expectEqual(out[0].count, apart);
        try expect(out[0].count < out[0].items.len);
        var last: usize = 0;
        for (out[0].slice()) |n| {
            try expect(n.frame >= last and n.frame < frames);
            last = n.frame;
            try expectEqual(n.lane == 3, n.drum);
        }
        // Whoever listens takes the ends on a frame first. No key may begin
        // twice, or end twice.
        for (0..frames) |f| for ([_]bool{ false, true }) |on| for (out[0].slice()) |n| {
            if (n.frame != f or n.on != on) continue;
            const key = &b.down[n.lane][n.pitch];
            try expect(key.* != on);
            key.* = on;
            try expect(!on or n.velocity > 0);
            try b.heard.append(alloc, .{ .at = b.now + f, .on = on, .pitch = n.pitch, .velocity = n.velocity, .lane = n.lane });
        };
    }
    fn silent(b: *const Bench) bool {
        for (b.down) |lane| for (lane) |on| if (on) return false;
        return true;
    }
    /// Pitches in the order in which they begin.
    fn melody(b: *const Bench, out: []u7) []const u7 {
        var n: usize = 0;
        for (b.heard.items) |e| if (e.on and n < out.len) {
            out[n] = e.pitch;
            n += 1;
        };
        return out[0..n];
    }
    fn begins(b: *const Bench, i: usize) Event {
        var n: usize = 0;
        for (b.heard.items) |e| if (e.on) {
            if (n == i) return e;
            n += 1;
        };
        unreachable;
    }
    /// How long the note lasts that begins as number `i`.
    fn length(b: *const Bench, i: usize) usize {
        const a = b.begins(i);
        for (b.heard.items) |e| if (!e.on and e.pitch == a.pitch and e.lane == a.lane and e.at > a.at) return e.at - a.at;
        unreachable;
    }
};
const sixteenth = 240 * tick;
fn held(comptime pitches: []const u7, at: usize, until: usize) [2 * pitches.len]Event {
    var a: [2 * pitches.len]Event = undefined;
    for (pitches, 0..) |p, i| {
        a[i] = .{ .at = at, .on = true, .pitch = p };
        a[pitches.len + i] = .{ .at = until, .on = false, .pitch = p };
    }
    return a;
}

test "no device leaves a note hanging, whatever the settings, the keys and the blocks" {
    var random = std.Random.DefaultPrng.init(5);
    const r = random.random();
    for (std.enums.values(midi.Kind)) |kind| for (0..24) |round| {
        var b = try Bench.init(kind);
        defer b.deinit();
        b.playing = round % 3 != 0;
        // Only one of them hears the chords. They change every few hundred frames.
        var chords = theory.Harmony{ .long = 640 };
        for (0..40) |_| _ = chords.put(r.uintLessThan(u32, 640), .{ .root = r.uintLessThan(u4, 12), .kind = r.enumValue(theory.Chord.Kind) });
        chords.long = 640;
        if (round % 4 != 0) b.chords = &chords;
        var events: [400]Event = undefined;
        var n: usize = 0;
        var at: usize = 0;
        var down: [midi.lanes][128]bool = @splat(@splat(false));
        for (0..12) |_| {
            for (midi.params(kind), b.values[0..midi.params(kind).len]) |p, *v| if (r.boolean()) {
                v.* = r.intRangeAtMost(i32, p.min, p.max);
                // Seconds of echoes would only take long.
                if (std.mem.endsWith(u8, p.name, " MS")) v.* = @min(v.*, 300);
            };
            b.block = r.intRangeAtMost(usize, 1, 64);
            n = 0;
            const end = b.now + 3000;
            at = b.now;
            while (n < 30) {
                at += r.intRangeAtMost(usize, 1, 160);
                if (at >= end) break;
                const lane = r.uintLessThan(u4, 4);
                const pitch = r.intRangeAtMost(u7, 40, 70);
                const key = &down[lane][pitch];
                key.* = !key.*;
                events[n] = .{ .at = at, .on = key.*, .lane = lane, .pitch = pitch, .velocity = r.intRangeAtMost(u7, 1, 127) };
                n += 1;
            }
            try b.run(events[0..n], end);
            if (r.uintLessThan(u32, 8) == 0) b.rewired = true;
            if (r.uintLessThan(u32, 8) == 0) b.off = !b.off;
        }
        // Everything is let go, and the last echo fades.
        for (midi.params(kind), 0..) |p, i| if (std.mem.eql(u8, p.name, "HOLD")) {
            b.values[i] = 0;
        };
        n = 0;
        for (down, 0..) |lane, l| for (lane, 0..) |on, p| if (on) {
            events[n] = .{ .at = b.now, .on = false, .lane = @intCast(l), .pitch = @intCast(p) };
            n += 1;
        };
        b.block = 64;
        var left: usize = 200;
        try b.run(events[0..n], b.now + 64);
        while (!b.silent() and left > 0) : (left -= 1) try b.run(&.{}, b.now + 48000);
        if (!b.silent()) std.debug.print("{t} round {d} off {} values {any}\n", .{ kind, round, b.off, b.values[0..midi.params(kind).len] });
        try expect(b.silent());
    };
}
test "the size of the blocks changes nothing" {
    for (std.enums.values(midi.Kind)) |kind| for ([_]bool{ false, true }) |playing| {
        var a = try Bench.init(kind);
        defer a.deinit();
        var b = try Bench.init(kind);
        defer b.deinit();
        a.playing = playing;
        b.playing = playing;
        const events = held(&.{ 60, 64, 67 }, 100, 5 * sixteenth + 7) ++ held(&.{ 61, 64 }, 6 * sixteenth, 9 * sixteenth);
        try a.run(&events, 20 * sixteenth);
        for ([_]usize{ 1, 63, 17, 64, 5 }, 1..) |size, i| {
            b.block = size;
            try b.run(&events, 4 * i * sixteenth);
        }
        try expect(a.heard.items.len > 0);
        try std.testing.expectEqualSlices(Event, a.heard.items, b.heard.items);
    };
}
test "a device that is off changes nothing" {
    for (std.enums.values(midi.Kind)) |kind| {
        var b = try Bench.init(kind);
        defer b.deinit();
        b.off = true;
        const events = held(&.{ 60, 64 }, 100, 9000) ++ [_]Event{ .{ .at = 9500, .on = true, .pitch = 36, .lane = 3, .velocity = 7 }, .{ .at = 9600, .on = false, .pitch = 36, .lane = 3 } };
        try b.run(&events, 20000);
        try expectEqual(events.len, b.heard.items.len);
        for (events, b.heard.items) |x, y| {
            try expect(x.at == y.at and x.on == y.on and x.pitch == y.pitch and x.lane == y.lane);
            if (x.on) try expectEqual(x.velocity, y.velocity);
        }
        // Switched on in the middle of a note, it lets go of it.
        try b.run(&.{.{ .at = 21000, .on = true, .pitch = 50 }}, 22000);
        try expect(!b.silent());
        b.off = false;
        try b.run(&.{}, 22064);
        try expect(b.silent());
    }
}
test "the arpeggiator walks through the chord" {
    const Case = struct { style: i32, want: [9]u7 };
    for ([_]Case{
        .{ .style = 0, .want = .{ 60, 64, 67, 71, 60, 64, 67, 71, 60 } },
        .{ .style = 1, .want = .{ 71, 67, 64, 60, 71, 67, 64, 60, 71 } },
        .{ .style = 2, .want = .{ 60, 64, 67, 71, 67, 64, 60, 64, 67 } },
        .{ .style = 3, .want = .{ 71, 67, 64, 60, 64, 67, 71, 67, 64 } },
        .{ .style = 4, .want = .{ 60, 71, 64, 67, 60, 71, 64, 67, 60 } },
        .{ .style = 5, .want = .{ 67, 64, 71, 60, 67, 64, 71, 60, 67 } },
        .{ .style = 6, .want = .{ 67, 60, 71, 64, 67, 60, 71, 64, 67 } },
    }) |c| {
        var b = try Bench.init(.arpeggiator);
        defer b.deinit();
        b.set("STYLE", c.style);
        b.set("OCTAVES", 1);
        const events = held(&.{ 67, 60, 71, 64 }, 0, 9 * sixteenth - 100);
        try b.run(&events, 20 * sixteenth);
        var room: [20]u7 = undefined;
        try std.testing.expectEqualSlices(u7, &c.want, b.melody(&room));
        for (0..9) |i| {
            try expectEqual(i * sixteenth, b.begins(i).at);
            try expectEqual(sixteenth * 7 / 10, b.length(i));
        }
        try expect(b.silent());
    }
    // Every index comes up equally often, and ends turn around without repeating.
    var random = flow.Random{};
    for (0..6) |style| for (1..9) |n| {
        const round = if (style == 2 or style == 3) @max(1, 2 * n - 2) else n;
        var hits: [8]usize = @splat(0);
        for (0..round) |i| hits[steps.Arpeggiator.pick(@intCast(style), n, i + 3 * round, &random)] += 1;
        for (hits[0..n], 0..) |h, i| try expectEqual(@as(usize, if (round > n and i > 0 and i < n - 1) 2 else 1), h);
    };
}
test "octaves, swing, triplets and chords of the arpeggiator" {
    var b = try Bench.init(.arpeggiator);
    defer b.deinit();
    b.set("OCTAVES", 3);
    b.set("SWING", 50);
    const events = held(&.{ 60, 67 }, 10, 8 * sixteenth);
    try b.run(&events, 10 * sixteenth);
    var room: [20]u7 = undefined;
    try std.testing.expectEqualSlices(u7, &.{ 60, 67, 72, 79, 84, 91, 60 }, b.melody(&room));
    // The keys went down just after a step, so the next one begins, which swings.
    for (0..7) |i| try expectEqual((i + 1) * sixteenth + (i + 1) % 2 * sixteenth / 2, b.begins(i).at);
    // The highest keys have no octave above them.
    var top = try Bench.init(.arpeggiator);
    defer top.deinit();
    try top.run(&held(&.{ 120, 100 }, 0, 4 * sixteenth), 8 * sixteenth);
    try std.testing.expectEqualSlices(u7, &.{ 100, 120, 112 }, top.melody(&room));
    var chord = try Bench.init(.arpeggiator);
    defer chord.deinit();
    chord.set("STYLE", 8);
    chord.set("RATE", 9);
    try chord.run(&held(&.{ 60, 67 }, 0, 960 * tick), 1200 * tick);
    try std.testing.expectEqualSlices(u7, &.{ 60, 67, 72, 79, 60, 67 }, chord.melody(&room));
    for (0..6) |i| try expectEqual(i / 2 * 320 * tick, chord.begins(i).at);
}
test "an arpeggio follows new keys, holds them, and keeps to its lane" {
    var room: [32]u7 = undefined;
    {
        var b = try Bench.init(.arpeggiator);
        defer b.deinit();
        b.set("OCTAVES", 1);
        b.set("HOLD", 1);
        // One chord is let go and plays on until the next one.
        const events = held(&.{ 60, 64 }, 0, sixteenth / 2) ++ held(&.{ 50, 53 }, 3 * sixteenth, 3 * sixteenth + 50);
        try b.run(&events, 6 * sixteenth);
        try std.testing.expectEqualSlices(u7, &.{ 60, 64, 60, 50, 53, 50 }, b.melody(&room));
        b.set("HOLD", 0);
        try b.run(&.{}, 9 * sixteenth);
        try expectEqual(6, b.melody(&room).len);
        try expect(b.silent());
    }
    {
        // A step of the song decides when it plays, and which note comes next.
        var b = try Bench.init(.arpeggiator);
        defer b.deinit();
        b.set("OCTAVES", 1);
        b.set("RESTART", 2);
        try b.run(&held(&.{ 60, 62, 64 }, 14 * sixteenth - 9, 19 * sixteenth - 9), 20 * sixteenth);
        try std.testing.expectEqualSlices(u7, &.{ 64, 60, 60, 62, 64 }, b.melody(&room));
    }
    {
        // While the song stands still, the first key begins at once.
        var b = try Bench.init(.arpeggiator);
        defer b.deinit();
        b.playing = false;
        const events = [_]Event{ .{ .at = 1234, .on = true, .pitch = 60 }, .{ .at = 1300, .on = true, .pitch = 55, .lane = 1 }, .{ .at = 1400, .on = true, .pitch = 36, .lane = 3 }, .{ .at = 1500, .on = false, .pitch = 36, .lane = 3 } };
        try b.run(&events, 1234 + 2 * sixteenth);
        try expectEqual(1234, b.begins(0).at);
        // Drums are not part of any chord.
        try expectEqual(Event{ .at = 1400, .on = true, .pitch = 36, .lane = 3 }, b.begins(1));
        // The other lane joins in on the next step.
        const second = [_]Event{ b.begins(2), b.begins(3) };
        for (second) |e| try expectEqual(1234 + sixteenth, e.at);
        try expect(second[0].lane == 0 and second[0].pitch == 72 and second[1].lane == 1 and second[1].pitch == 55);
    }
}
test "a Euclidean rhythm is as even as it can be" {
    const E = steps.Euclid;
    const shown = struct {
        fn f(pulses: i32, n: i32, rotate: i32) [32]u8 {
            var a: [32]u8 = @splat(' ');
            for (0..@intCast(n)) |i| a[i] = if (E.hit(@intCast(i), pulses, n, rotate)) 'x' else '.';
            return a;
        }
    }.f;
    try std.testing.expectEqualStrings("x..x..x.", shown(3, 8, 0)[0..8]);
    try std.testing.expectEqualStrings("x.x.xx.x", shown(5, 8, 0)[0..8]);
    try std.testing.expectEqualStrings("x...x...x...x...", shown(4, 16, 0)[0..16]);
    for (1..33) |n| for (0..33) |p| for ([_]i32{ 0, 7 }) |rotate| {
        const all = shown(@intCast(p), @intCast(n), rotate);
        const want = @min(p, n);
        try expectEqual(want, std.mem.countScalar(u8, all[0..n], 'x'));
        if (want == 0) continue;
        if (rotate == 0) try expectEqual('x', all[0]);
        const first = std.mem.findScalar(u8, all[0..n], 'x').?;
        var gap: usize = 0;
        for (first + 1..first + n + 1) |i| {
            gap += 1;
            if (all[i % n] != 'x') continue;
            try expect(gap == n / want or gap == (n + want - 1) / want);
            gap = 0;
        }
    };
    var b = try Bench.init(.euclid);
    defer b.deinit();
    b.set("PULSES", 3);
    b.set("STEPS", 8);
    b.set("ACCENT", 100);
    try b.run(&held(&.{ 60, 67 }, 0, 10 * sixteenth), 12 * sixteenth);
    for ([_]usize{ 0, 3, 6, 8 }, 0..) |k, i| for (0..2) |note| {
        const e = b.begins(2 * i + note);
        try expectEqual(k * sixteenth, e.at);
        try expectEqual(@as(u7, if (k % 8 == 0) 100 else 30), e.velocity);
    };
    try expectEqual(8, b.heard.items.len / 2);
}
test "a chord grows from one key and ends with it" {
    var room: [16]u7 = undefined;
    const Case = struct { kind: i32, invert: i32 = 0, want: []const u7 };
    for ([_]Case{
        .{ .kind = 5, .want = &.{ 60, 63, 67 } },
        .{ .kind = 4, .want = &.{ 60, 64, 67 } },
        .{ .kind = 4, .invert = 1, .want = &.{ 72, 64, 67 } },
        .{ .kind = 4, .invert = 2, .want = &.{ 72, 76, 67 } },
        .{ .kind = 11, .want = &.{ 60, 63, 67, 70, 74 } },
        .{ .kind = 1, .want = &.{ 60, 72 } },
    }) |c| {
        var b = try Bench.init(.chord);
        defer b.deinit();
        b.set("TYPE", c.kind);
        b.set("INVERT", c.invert);
        try b.run(&held(&.{60}, 100, 5000), 4000);
        try std.testing.expectEqualSlices(u7, c.want, b.melody(&room));
        try expectEqual(100, b.begins(0).velocity);
        try expectEqual(85, b.begins(1).velocity);
        // The knobs move while the key is down.
        b.set("TYPE", 0);
        b.set("SHIFT 1", -12);
        b.set("INVERT", 0);
        try b.run(&held(&.{60}, 100, 5000), 6000);
        try expect(b.silent());
        for (b.heard.items[c.want.len..]) |e| try expectEqual(5000, e.at);
        try b.run(&held(&.{60}, 7000, 7100), 8000);
        try expectEqual(48, b.begins(c.want.len + 1).pitch);
    }
    var b = try Bench.init(.chord);
    defer b.deinit();
    b.set("STRUM MS", 10);
    try b.run(&held(&.{60}, 0, 30), 5000);
    for (0..3) |i| {
        try expectEqual(i * 480, b.begins(i).at);
        try expectEqual(30, b.length(i));
    }
}
test "two keys that lead to one note share it" {
    var b = try Bench.init(.scale);
    defer b.deinit();
    b.set("KEY", 0);
    b.set("SCALE", 0);
    // C sharp turns into C, which is down already.
    const events = [_]Event{ .{ .at = 0, .on = true, .pitch = 60 }, .{ .at = 100, .on = true, .pitch = 61 }, .{ .at = 200, .on = false, .pitch = 60 }, .{ .at = 300, .on = false, .pitch = 61 } };
    try b.run(&events, 400);
    try std.testing.expectEqualSlices(Event, &.{
        .{ .at = 0, .on = true, .pitch = 60 },
        .{ .at = 100, .on = false, .pitch = 60, .velocity = 0 },
        .{ .at = 100, .on = true, .pitch = 60 },
        .{ .at = 300, .on = false, .pitch = 60, .velocity = 0 },
    }, b.heard.items);
}
test "every key ends up in the scale" {
    var scale: i32 = 0;
    while (scale <= midi.params(.scale)[1].max) : (scale += 1) for (0..4) |others| {
        var b = try Bench.init(.scale);
        defer b.deinit();
        b.set("KEY", 9);
        b.set("SCALE", scale);
        b.set("OTHERS", @intCast(others));
        var seen: [12]bool = @splat(false);
        for (30..90) |p| {
            const n = b.heard.items.len;
            try b.run(&.{ .{ .at = b.now, .on = true, .pitch = @intCast(p) }, .{ .at = b.now + 10, .on = false, .pitch = @intCast(p) } }, b.now + 64);
            if (b.heard.items.len == n) {
                try expectEqual(3, others);
                continue;
            }
            const q = b.heard.items[n].pitch;
            seen[(q + 3) % 12] = true;
            if (others == 1) try expect(q <= p);
            if (others == 2) try expect(q >= p);
            if (others == 3) try expectEqual(p, q);
        }
        // Minor, from A.
        if (scale == 1) try expectEqual([12]bool{ true, false, true, true, false, true, false, true, true, false, true, false }, seen);
        try expect(seen[0]);
    };
}
test "pitch and velocity" {
    var room: [16]u7 = undefined;
    {
        var b = try Bench.init(.pitch);
        defer b.deinit();
        b.set("SHIFT", 5);
        b.set("LOWEST", 60);
        b.set("HIGHEST", 71);
        const events = held(&.{ 50, 55, 66, 67 }, 0, 100) ++ held(&.{ 50, 55, 66, 67 }, 300, 400) ++ [_]Event{ .{ .at = 500, .on = true, .pitch = 36, .lane = 3 }, .{ .at = 510, .on = false, .pitch = 36, .lane = 3 } };
        try b.run(&events, 200);
        try std.testing.expectEqualSlices(u7, &.{ 60, 71 }, b.melody(&room));
        b.set("OUTSIDE", 1);
        try b.run(&events, 600);
        // The lowest and the highest key meet at one pitch.
        try std.testing.expectEqualSlices(u7, &.{ 60, 71, 67, 60, 71, 36 }, b.melody(&room));
    }
    var b = try Bench.init(.velocity);
    defer b.deinit();
    const Case = struct { drive: i32 = 0, low: i32 = 1, high: i32 = 127, mode: i32 = 0, in: u7, want: u7 };
    for ([_]Case{
        .{ .in = 127, .want = 127 },
        .{ .in = 1, .want = 2 },
        .{ .in = 64, .want = 64 },
        .{ .in = 64, .low = 40, .high = 80, .want = 60 },
        .{ .in = 64, .low = 80, .high = 40, .want = 60 },
        .{ .in = 8, .drive = 100, .want = 64 },
        .{ .in = 107, .drive = -100, .want = 64 },
        .{ .in = 9, .mode = 1, .high = 99, .want = 99 },
    }) |c| {
        for ([_][]const u8{ "DRIVE", "LOWEST", "HIGHEST", "MODE" }, [_]i32{ c.drive, c.low, c.high, c.mode }) |name, v| b.set(name, v);
        const at = b.now;
        const n = b.heard.items.len;
        try b.run(&.{ .{ .at = at, .on = true, .pitch = 60, .velocity = c.in }, .{ .at = at + 5, .on = false, .pitch = 60 } }, at + 64);
        try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(c.want)), @as(f32, @floatFromInt(b.heard.items[n].velocity)), 1);
    }
}
test "chance decides for a whole chord, and counts" {
    const press = struct {
        fn f(b: *Bench, times: usize) !usize {
            const n = b.heard.items.len;
            for (0..times) |_| {
                const at = b.now;
                try b.run(&.{ .{ .at = at, .on = true, .pitch = 60 }, .{ .at = at, .on = true, .pitch = 64 }, .{ .at = at + 20, .on = false, .pitch = 60 }, .{ .at = at + 20, .on = false, .pitch = 64 } }, at + 64);
                try expectEqual(0, (b.heard.items.len - n) % 4);
            }
            return (b.heard.items.len - n) / 4;
        }
    }.f;
    var b = try Bench.init(.chance);
    defer b.deinit();
    b.set("CHANCE", 30);
    const passed = try press(&b, 2000);
    try expect(passed > 520 and passed < 680);
    b.set("CHANCE", 100);
    try expectEqual(50, try press(&b, 50));
    b.set("EVERY", 4);
    try expectEqual(10, try press(&b, 40));
    b.set("CHANCE", 0);
    try expectEqual(0, try press(&b, 40));
    // Random notes stay on the keyboard, and as far apart as they should.
    var x = try Bench.init(.random);
    defer x.deinit();
    x.set("CHANCE", 50);
    x.set("CHOICES", 3);
    x.set("INTERVAL", 5);
    x.set("SIGN", 2);
    var hits: [128]usize = @splat(0);
    for (0..3000) |_| {
        const at = x.now;
        const n = x.heard.items.len;
        try x.run(&.{ .{ .at = at, .on = true, .pitch = 60 }, .{ .at = at + 9, .on = false, .pitch = 60 } }, at + 64);
        hits[x.heard.items[n].pitch] += 1;
    }
    try expect(hits[60] > 1350 and hits[60] < 1650);
    for ([_]usize{ 45, 50, 55, 65, 70, 75 }) |p| try expect(hits[p] > 180 and hits[p] < 330);
}
test "note length, echo and ratchet keep time" {
    {
        var b = try Bench.init(.note_length);
        defer b.deinit();
        try b.run(&(held(&.{60}, 0, 90000) ++ held(&.{62}, 95000, 95010)), 120000);
        for (0..2) |i| try expectEqual(sixteenth, b.length(i));
        b.set("SYNC", 0);
        b.set("LENGTH MS", 50);
        b.set("GATE", 200);
        try b.run(&held(&.{64}, 120000, 120001), 130000);
        try expectEqual(4800, b.length(2));
    }
    {
        var b = try Bench.init(.note_echo);
        defer b.deinit();
        b.set("SYNC", 0);
        b.set("TIME MS", 100);
        b.set("REPEATS", 3);
        b.set("FEEDBACK", 50);
        b.set("PITCH", 7);
        // The note is longer than the echo takes, and the knob turns meanwhile.
        try b.run(&held(&.{60}, 10, 7010), 5000);
        b.set("TIME MS", 300);
        try b.run(&held(&.{60}, 10, 7010), 40000);
        try expectEqual(8, b.heard.items.len);
        for ([_]u7{ 100, 50, 25, 12 }, 0..) |velocity, i| {
            const e = b.begins(i);
            try expectEqual(Event{ .at = 10 + 4800 * i, .on = true, .pitch = @intCast(60 + 7 * i), .velocity = velocity }, e);
            try expectEqual(7000, b.length(i));
        }
        b.set("ORIGINAL", 1);
        try b.run(&held(&.{60}, 40000, 40100), 100000);
        try expectEqual(40000 + 14400, b.begins(4).at);
        try expectEqual(67, b.begins(4).pitch);
        try expect(b.silent());
    }
    {
        var b = try Bench.init(.ratchet);
        defer b.deinit();
        b.set("CHANCE", 100);
        b.set("HITS", 4);
        b.set("RAMP", -60);
        const gap = 480 * tick / 4;
        try b.run(&held(&.{60}, 0, 5 * gap), 9 * gap);
        for ([_]u7{ 100, 80, 60, 40 }, 0..) |velocity, i| {
            const e = b.begins(i);
            try expectEqual(i * gap, e.at);
            try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(velocity)), @as(f32, @floatFromInt(e.velocity)), 1);
            try expectEqual(@as(usize, if (i == 3) 2 * gap else gap * 6 / 10), b.length(i));
        }
        // Let go early, the roll still comes to its end.
        try b.run(&held(&.{60}, 9 * gap, 9 * gap + 5), 20 * gap);
        try expectEqual(gap * 6 / 10, b.length(7));
        try expect(b.silent());
    }
}
test "too many notes at once are dropped, not stuck" {
    var b = try Bench.init(.note_echo);
    defer b.deinit();
    b.set("REPEATS", 16);
    b.set("FEEDBACK", 100);
    var events: [240]Event = undefined;
    for (events[0..120], events[120..], 0..) |*on, *off, i| {
        on.* = .{ .at = 0, .on = true, .pitch = @intCast(i) };
        off.* = .{ .at = 30, .on = false, .pitch = @intCast(i) };
    }
    for (0..5) |_| {
        for (&events) |*e| e.at += b.now;
        try b.run(&events, b.now + 640);
        for (&events, 0..) |*e, i| e.at = if (i < 120) 0 else 30;
    }
    try b.run(&.{}, b.now + 48000 * 10);
    try expect(b.silent());
}
test "every device hands the wheels on, whether it is on or off" {
    for (std.enums.values(midi.Kind)) |kind| for ([_]bool{ false, true }) |off| {
        const d = try midi.create(alloc, kind);
        defer midi.destroy(d, alloc);
        var values: [32]i32 = undefined;
        for (midi.params(kind), values[0..midi.params(kind).len]) |p, *v| v.* = p.initial;
        var lists: [5]midi.Notes = @splat(.{});
        var out: midi.Out = undefined;
        for (&out, &lists) |*o, *l| o.* = l;
        var in: [2]midi.Notes = @splat(.{});
        const clock = midi.Clock{ .rate = rate, .step = 0.04, .frames = 64 };
        for (0..3) |round| {
            for (&in) |*x| x.clear();
            const turn = midi.Turn{ .frame = 9, .lane = 2, .number = midi.bend, .value = 0.5 };
            if (round == 1) try expect(in[1].turn(turn));
            midi.run(d, values[0..midi.params(kind).len], &.{ &in[0], &in[1] }, &clock, round == 0, off, &out);
            for (&lists, 0..) |*l, i| {
                try expectEqual(@as(usize, if (round == 1 and (i == 0 or i == 3)) 1 else 0), l.moves().len);
                for (l.moves()) |t| try expectEqual(turn, t);
            }
        }
    };
}
test "a wheel as a device sends it" {
    const Turn = midi.Turn;
    for ([_]struct { Turn, [3]u8 }{
        .{ .{ .frame = 0, .lane = 0, .number = midi.bend, .value = 0 }, .{ 0xe3, 0, 64 } },
        .{ .{ .frame = 0, .lane = 0, .number = midi.bend, .value = 1 }, .{ 0xe3, 127, 127 } },
        .{ .{ .frame = 0, .lane = 0, .number = midi.bend, .value = -1 }, .{ 0xe3, 0, 0 } },
        .{ .{ .frame = 0, .lane = 0, .number = midi.bend, .value = 9 }, .{ 0xe3, 127, 127 } },
        .{ .{ .frame = 0, .lane = 0, .number = 74, .value = 0.5 }, .{ 0xb3, 74, 64 } },
        .{ .{ .frame = 0, .lane = 0, .number = 0, .value = -4 }, .{ 0xb3, 0, 0 } },
        .{ .{ .frame = 0, .lane = 0, .number = midi.pressure, .value = 1 }, .{ 0xd3, 127, 0 } },
        .{ .{ .frame = 0, .lane = 0, .number = midi.pressure, .value = 1, .pitch = 5 }, .{ 0xa3, 5, 127 } },
    }) |x| try expectEqual(x[1], x[0].message(3));
}

fn song(comptime text: []const []const u8) theory.Harmony {
    var h = theory.Harmony{};
    for (text, 0..) |x, i| std.debug.assert(h.put(@intCast(i * 3840), theory.Chord.read(x).?));
    return h;
}
const bar = 3840 * tick;
test "Flyway plays the notes of the chord that sounds, and what is held goes along" {
    var chords = song(&.{ "C", "F", "G7", "Am" });
    var out: [16]u7 = undefined;
    var b = try Bench.init(.flyway);
    defer b.deinit();
    b.chords = &chords;
    // F sharp is no note of any of them. It is held over all four bars.
    try b.run(&held(&.{66}, 10, 4 * bar - 10), 4 * bar);
    try std.testing.expectEqualSlices(u7, &.{ 67, 65, 64 }, b.melody(&out));
    // The F of G7 was there already.
    try expectEqual(3 * bar, b.begins(2).at);
    try expectEqual(bar, b.begins(1).at);
    try expect(b.silent());
}
test "with HOLD a note stays until its key goes up, and with AGAIN each chord strikes it once more" {
    var chords = song(&.{ "C", "Am" });
    for ([_]i32{ 0, 1, 2 }, [_]usize{ 1, 1, 2 }) |change, many| {
        var b = try Bench.init(.flyway);
        defer b.deinit();
        b.chords = &chords;
        b.set("CHANGE", change);
        try b.run(&held(&.{60}, 0, 2 * bar - 10), 2 * bar);
        var out: [16]u7 = undefined;
        try expectEqual(many, b.melody(&out).len);
        try expect(b.silent());
    }
}
test "one key plays a whole chord, and its voices go short ways to the next" {
    var chords = song(&.{ "C", "F", "G7", "C" });
    var b = try Bench.init(.flyway);
    defer b.deinit();
    b.chords = &chords;
    b.set("PLAYS", 3);
    b.set("VOICES", 3);
    b.set("DEEP BASS", 1);
    try b.run(&held(&.{60}, 0, 4 * bar - 10), 4 * bar);
    // What is down at the middle of each bar, from the lowest up.
    const wanted = [4][]const u7{ &.{ 36, 55, 60, 64 }, &.{ 41, 57, 60, 65 }, &.{ 43, 55, 59, 65 }, &.{ 36, 55, 60, 64 } };
    for (wanted, 0..) |w, i| {
        var down: [128]bool = @splat(false);
        for (b.heard.items) |e| if (e.at <= i * bar + bar / 2) {
            down[e.pitch] = e.on;
        };
        var n: usize = 0;
        for (down, 0..) |on, p| if (on) {
            try expect(n < w.len);
            try expectEqual(w[n], p);
            n += 1;
        };
        try expectEqual(w.len, n);
    }
}
test "somebody who is a little early means the next chord, and without chords all goes through" {
    var chords = song(&.{ "C", "Db" });
    for ([_]i32{ 0, 2 }, [_]u7{ 60, 61 }) |early, wanted| {
        var b = try Bench.init(.flyway);
        defer b.deinit();
        b.chords = &chords;
        b.set("CHANGE", 0);
        b.set("EARLY", early);
        try b.run(&held(&.{60}, bar - 100 * tick, bar + 500), 2 * bar);
        try expectEqual(wanted, b.begins(0).pitch);
    }
    var b = try Bench.init(.flyway);
    defer b.deinit();
    try b.run(&held(&.{61}, 0, 500), 1000);
    try expectEqual(61, b.begins(0).pitch);
}
test "a melody moves along with the roots, within the key" {
    var chords = song(&.{ "C", "F", "G" });
    chords.key = .{};
    chords.touched();
    var b = try Bench.init(.flyway);
    defer b.deinit();
    b.chords = &chords;
    b.set("PLAYS", 4);
    b.set("CHANGE", 0);
    // The same three notes in each bar: the tonic, the third and the fifth.
    var events: [18]Event = undefined;
    for (0..3) |i| for ([_]u7{ 60, 64, 67 }, 0..) |p, k| {
        const at = i * bar + k * 960 * tick;
        events[2 * (3 * i + k)] = .{ .at = at, .on = true, .pitch = p };
        events[2 * (3 * i + k) + 1] = .{ .at = at + 480 * tick, .on = false, .pitch = p };
    };
    try b.run(&events, 3 * bar);
    var out: [16]u7 = undefined;
    // Up a fourth, and down a fourth.
    try std.testing.expectEqualSlices(u7, &.{ 60, 64, 67, 65, 69, 72, 55, 59, 62 }, b.melody(&out));
}

test "MPE member notes keep identity through sustain, transpose and note generators" {
    for ([_]midi.Kind{ .pitch, .velocity, .scale, .chord, .arpeggiator }) |kind| {
        var b = try Bench.init(kind);
        defer b.deinit();
        if (kind == .pitch) b.set("SHIFT", 12);
        var in = midi.Notes{};
        var out: [1 + midi.lanes]midi.Notes = @splat(.{});
        var to: midi.Out = undefined;
        for (&to, &out) |*ptr, *o| ptr.* = o;
        const a = midi.Mpe.Member{ .id = 4, .channel = 9 };
        const c = midi.Mpe.Member{ .id = 5, .channel = 10 };
        for ([_]midi.Mpe.Member{ a, c }) |member| try expect(in.push(.{ .frame = 2, .on = true, .pitch = 60, .velocity = 100, .drum = false, .lane = 1, .member = member }));
        try expect(in.push(.{ .frame = 4, .on = false, .pitch = 60, .velocity = 88, .drum = false, .lane = 1, .member = a }));
        try expect(in.turn(.{ .frame = 1, .number = midi.pedal, .value = 1, .lane = 1 }));
        try expect(in.turn(.{ .frame = 5, .number = 74, .value = 0.8, .pitch = 60, .lane = 1, .member = c }));
        try expect(in.turn(.{ .frame = 9, .number = midi.pedal, .value = 0, .lane = 1 }));
        var pedal = midi.Pedal{};
        pedal.process(&in);
        const clock = midi.Clock{ .rate = 48000, .step = 0.04, .frames = 64 };
        midi.run(b.device, &b.values, &.{&in}, &clock, false, false, &to);
        try expectEqual(3, out[0].count);
        try expectEqual(a, out[0].items[2].member);
        try expectEqual(88, out[0].items[2].velocity);
        try expectEqual(9, out[0].items[2].frame);
        try expectEqual(c, out[0].turned[1].member);
        try expectEqual(@as(u7, if (kind == .pitch) 72 else 60), out[0].turned[1].pitch.?);
        midi.run(b.device, &b.values, &.{}, &clock, true, false, &to);
        try expectEqual(1, out[0].count);
        try expectEqual(c, out[0].items[0].member);
        try expect(!out[0].items[0].on);
    }
}
/// Presses a key further while a device plays it, in blocks of 64 frames.
const Finger = struct {
    b: Bench,
    in: midi.Notes = .{},
    out: [1 + midi.lanes]midi.Notes = @splat(.{}),
    n: usize = 0,
    fn init(kind: midi.Kind) !Finger {
        return .{ .b = try .init(kind) };
    }
    fn note(x: *Finger, on: bool, pitch: u7) !void {
        try expect(x.in.push(.{ .frame = 1, .on = on, .pitch = pitch, .velocity = 90, .drum = false, .lane = 1 }));
    }
    fn press(x: *Finger, pitch: u7, value: f32) !void {
        try expect(x.in.turn(.{ .frame = 9, .lane = 1, .number = midi.pressure, .value = value, .pitch = pitch }));
    }
    fn go(x: *Finger) void {
        for (&x.out) |*o| o.clear();
        var to: midi.Out = undefined;
        for (&to, &x.out) |*a, *o| a.* = o;
        const clock = midi.Clock{ .rate = rate, .playing = true, .jump = x.n == 0, .position = @as(f64, @floatFromInt(x.n * 64)) / tick, .step = 1.0 / @as(f64, tick), .frames = 64, .place = @as(f64, @floatFromInt(x.n * 64)) / tick };
        midi.run(x.b.device, x.b.values[0..midi.params(x.b.kind).len], &.{&x.in}, &clock, false, x.b.off, &to);
        x.in.clear();
        x.n += 1;
    }
    /// The keys that were pressed further, and how far all of them were.
    fn felt(x: *const Finger, value: f32) !std.StaticBitSet(128) {
        var keys = std.StaticBitSet(128).empty;
        try expectEqual(x.out[0].moves().len, x.out[2].moves().len);
        for (x.out[0].moves()) |t| {
            try expectEqual(midi.pressure, t.number);
            try expectEqual(value, t.value);
            try expectEqual(1, t.lane);
            keys.set(t.pitch.?);
        }
        return keys;
    }
};
test "how hard a key is held reaches every note that a device makes of it, and no other" {
    for ([_]midi.Kind{ .pitch, .chord, .scale }) |kind| {
        var x = try Finger.init(kind);
        defer x.b.deinit();
        if (kind == .pitch) x.b.set("SHIFT", 12);
        try x.note(true, 60);
        x.go();
        var first = std.StaticBitSet(128).empty;
        for (x.out[0].slice()) |n| if (n.on) first.set(n.pitch);
        try expect(first.count() > 0);
        try expect(kind != .pitch or first.isSet(72) and first.count() == 1);
        try x.note(true, 90);
        x.go();
        try x.press(60, 0.5);
        x.go();
        try expect((try x.felt(0.5)).eql(first));
        // A key that nobody holds presses nothing.
        try x.press(33, 0.7);
        x.go();
        try expectEqual(0, x.out[0].moves().len);
    }
    // A device that is off leaves the key as it is.
    var x = try Finger.init(.pitch);
    defer x.b.deinit();
    x.b.set("SHIFT", 12);
    x.b.off = true;
    try x.note(true, 60);
    x.go();
    try x.press(60, 0.5);
    x.go();
    try expect((try x.felt(0.5)).isSet(60));
}
test "the notes of an arpeggio begin as hard as their key is held, and a key that comes again begins without" {
    var x = try Finger.init(.arpeggiator);
    defer x.b.deinit();
    try x.note(true, 60);
    try x.note(true, 64);
    x.go();
    try x.press(64, 0.75);
    x.go();
    var begun: usize = 0;
    for (0..400) |_| {
        x.go();
        for (x.out[0].slice()) |n| if (n.on) {
            begun += 1;
            const keys = try x.felt(0.75);
            try expectEqual(n.pitch % 12 == 4, keys.isSet(n.pitch));
        };
    }
    try expect(begun > 3);
    for ([_]u7{ 60, 64 }) |k| try x.note(false, k);
    for (0..400) |_| x.go();
    try x.note(true, 64);
    begun = 0;
    for (0..400) |_| {
        x.go();
        try expectEqual(0, x.out[0].moves().len);
        for (x.out[0].slice()) |n| begun += @intFromBool(n.on);
    }
    try expect(begun > 0);
}

test "long sync keeps the original MIDI note values and schedules all eight whole notes" {
    const old = [_]f64{ 3840, 1920, 1440, 1280, 960, 720, 640, 480, 360, 320, 240, 160, 120, 80, 60 };
    try std.testing.expectEqualSlices(f64, &old, flow.ticks[0..old.len]);
    for ([_][]const u8{ "2/1", "4/1", "8/1" }, [_]f64{ 7680, 15360, 30720 }, old.len..) |label, ticks, index| {
        try std.testing.expectEqualStrings(label, flow.values[index]);
        try std.testing.expectEqualStrings(label, flow.or_values[index + 1]);
        try expectEqual(ticks, flow.ticks[index]);
    }
    const span = 8 * 3840 * tick;
    for ([_]midi.Kind{ .arpeggiator, .euclid }) |kind| {
        var b = try Bench.init(kind);
        defer b.deinit();
        b.block = 509;
        b.set("RATE", 17);
        b.set("GATE", 50);
        if (kind == .euclid) b.set("STEPS", 1);
        try b.run(&held(&.{60}, 0, span + 1), span * 3 / 2 + 2);
        try expectEqual(4, b.heard.items.len);
        try expectEqual(span, b.begins(1).at);
        try expectEqual(span / 2, b.length(0));
        try expect(b.silent());
    }
    for ([_]midi.Kind{ .note_length, .note_echo, .ratchet }) |kind| {
        var b = try Bench.init(kind);
        defer b.deinit();
        b.block = 509;
        if (kind == .ratchet) {
            b.set("SPAN", 17);
            b.set("HITS", 2);
            b.set("CHANCE", 100);
            b.set("GATE", 50);
        } else {
            b.set("SYNC", 18);
            if (kind == .note_echo) b.set("REPEATS", 1);
        }
        try b.run(&held(&.{60}, 5, 19), span + 20);
        try expect(b.silent());
        try expectEqual(@as(usize, if (kind == .note_length) 2 else 4), b.heard.items.len);
        switch (kind) {
            .note_length => try expectEqual(span, b.length(0)),
            .note_echo => {
                try expectEqual(span + 5, b.begins(1).at);
                try expectEqual(14, b.length(1));
            },
            .ratchet => {
                try expectEqual(span / 2 + 5, b.begins(1).at);
                try expectEqual(span / 4, b.length(1));
            },
            else => unreachable,
        }
    }
}
test "a scale can go by the key of the song in place of its knobs" {
    var b = try Bench.init(.scale);
    defer b.deinit();
    b.set("KEY", 0);
    b.set("SCALE", 0);
    b.set("FROM", 1);
    // E major, whose tonic is four keys above C.
    const in_e = theory.Harmony{ .home = .{ .tonic = 4, .scale = 0 } };
    b.chords = &in_e;
    const events = [_]Event{ .{ .at = 0, .on = true, .pitch = 60 }, .{ .at = 100, .on = false, .pitch = 60 } };
    try b.run(&events, 200);
    // C is not in it, and the key below is B.
    try std.testing.expectEqualSlices(Event, &.{ .{ .at = 0, .on = true, .pitch = 59 }, .{ .at = 100, .on = false, .pitch = 59, .velocity = 0 } }, b.heard.items);
}
