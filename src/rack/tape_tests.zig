const std = @import("std");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Tape = @import("tape.zig");
const Sound = Tape.Sound;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// An audio track that leads straight to the output.
pub const Rig = struct {
    engine: Engine,
    patch: Patch,
    tape: *Tape = undefined,
    pub fn init(r: *Rig, tempo: u32) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        const m = try r.patch.add(.tape);
        const out = try r.patch.add(.out);
        out.set(0, 100);
        try r.patch.connect(m, 0, out, 0);
        r.tape = m.state.tape;
        r.engine.tempo.store(@floatFromInt(tempo), .monotonic);
        try r.engine.publish(&r.patch);
    }
    pub fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    pub fn render(r: *Rig, out: []Pair, size: usize) void {
        r.engine.playing.store(true, .release);
        var i: usize = 0;
        while (i < out.len) : (i += size) r.engine.render(out[i..@min(out.len, i + size)]);
    }
};
pub fn sine(rate: f32, frames: usize, hz: f32, level: f32) !*Sound {
    const x = try alloc.alloc(Pair, frames);
    for (x, 0..) |*y, i| {
        const turns = @as(f64, @floatFromInt(i)) * hz / rate;
        const v: f32 = @floatCast(level * @sin(2 * std.math.pi * (turns - @floor(turns))));
        y.* = .{ v, -v };
    }
    return .init(alloc, "sine", rate, x);
}
pub fn noise(frames: usize) !*Sound {
    const x = try alloc.alloc(Pair, frames);
    var random = std.Random.DefaultPrng.init(4);
    for (x) |*y| y.* = .{ random.random().float(f32) - 0.5, random.random().float(f32) - 0.5 };
    return .init(alloc, "noise", 48000, x);
}
fn pitch(x: []const Pair) f32 {
    var first: ?f32 = null;
    var last: f32 = 0;
    var n: f32 = 0;
    for (x[1..], x[0 .. x.len - 1], 0..) |b, a, i| if (a[0] < 0 and b[0] >= 0) {
        // Between the two frames.
        last = @as(f32, @floatFromInt(i)) + a[0] / (a[0] - b[0]);
        if (first == null) first = last else n += 1;
    };
    return n * 48000 / (last - first.?);
}

test "at its own tempo a sound comes out as it is, in every mode, and goes round" {
    for (std.enums.values(Tape.Warp)) |warp| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        const s = try noise(48000);
        defer s.release();
        // A bar of two seconds, of which the sound fills one.
        r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .tempo = 12000 }), .warp = warp });
        const out = try alloc.alloc(Pair, 4 * 48000);
        defer alloc.free(out);
        r.render(out, 480);
        if (warp == .texture) continue;
        for (0..2) |k| {
            for (out[k * 96000 ..][0..48000], s.frames) |a, b| try expect(@reduce(.Max, @abs(a - b)) < 0.00001);
            for (out[k * 96000 + 48000 ..][0..48000]) |a| try expect(@reduce(.Max, @abs(a)) < 0.00001);
        }
        try equal(1, r.tape.current.load(.monotonic));
    }
}
test "a sound follows the tempo with its pitch, or without" {
    for ([_]u32{ 90, 150 }) |tempo| for (std.enums.values(Tape.Warp)) |warp| for ([_]f32{ 48000, 44100 }) |rate| {
        var r: Rig = undefined;
        try r.init(tempo);
        defer r.deinit();
        const s = try sine(rate, @intFromFloat(rate * 8), 441, 0.5);
        defer s.release();
        r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .tempo = 12000 }), .steps = 64, .warp = warp });
        const out = try alloc.alloc(Pair, 3 * 48000);
        defer alloc.free(out);
        r.render(out, 512);
        const song: f32 = @floatFromInt(tempo);
        const want: f32 = if (warp == .repitch) 441 * song / 120 else 441;
        // Grains that fall as they like blur the pitch.
        if (warp != .texture) try near(want, pitch(out[4800..]), @as(f32, if (warp == .tones) 1.5 else 0.05));
        if (warp == .texture) continue;
        // It never gets quiet between grains or slices.
        var i: usize = 0;
        while (i + 480 < out.len) : (i += 240) {
            var top: f32 = 0;
            for (out[i..][0..480]) |x| top = @max(top, @abs(x[0]));
            try expect(top > 0.42 and top < 0.58);
        }
    };
}
test "beats land where the song wants them, and keep their attack" {
    const x = try alloc.alloc(Pair, 48000 * 6);
    @memset(x, sig.both(0));
    // Eighths at 100 beats per minute.
    for (0..20) |k| for (x[k * 14400 ..][0..3000], 0..) |*y, i| {
        const n: f32 = @floatFromInt(i);
        y.* = sig.both(0.8 * @cos(n * 0.2) * @exp(-n / 500));
    };
    const s = try Sound.init(alloc, "clicks", 48000, x);
    defer s.release();
    try near(100, s.tempo, 0.05);
    try equal(20, s.onsets.len);
    for ([_]u32{ 80, 125 }) |tempo| for ([_]i32{ 0, 7 }) |up| {
        var r: Rig = undefined;
        try r.init(tempo);
        defer r.deinit();
        r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .tempo = 10000 }), .steps = 32, .warp = .beats, .transpose = up });
        const out = try alloc.alloc(Pair, 48000 * 2);
        defer alloc.free(out);
        r.render(out, 512);
        const eighth = 48000 * 30 / @as(f32, @floatFromInt(tempo));
        for (0..6) |k| {
            const at: usize = @intFromFloat(@as(f32, @floatFromInt(k)) * eighth);
            var top: f32 = 0;
            for (out[at..][0..60]) |y| top = @max(top, y[0]);
            try expect(top > 0.72);
            if (k == 0) continue;
            for (out[at - 400 ..][0..340]) |y| try expect(@abs(y[0]) < 0.1);
        }
    };
}
test "a part of a sound, louder, higher and backwards" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const s = try noise(120000);
    defer s.release();
    const out = try alloc.alloc(Pair, 96000 + 24000);
    defer alloc.free(out);
    // Four sixteenths are half a second.
    r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .from = 30000 }), .steps = 4, .loop = false, .gain = -6 });
    r.render(out[0..48000], 100);
    for (out[100..24000], s.frames[30100..54000]) |a, b| try expect(@reduce(.Max, @abs(a - b * sig.both(0.5012))) < 0.0001);
    // Once only.
    for (out[24300..48000]) |a| try expect(@reduce(.Max, @abs(a)) == 0);
    r.tape.give(&.{ .id = 2, .comp = .one(.{ .sound = s, .from = 30000 }), .steps = 4, .reverse = true });
    r.render(out, 512);
    // It waits for the next bar.
    for (out[0..48000]) |a| try expect(@reduce(.Max, @abs(a)) == 0);
    for (out[48100..72000], 0..) |a, i| try expect(@reduce(.Max, @abs(a - s.frames[54000 - 1 - 100 - i])) < 0.0001);
    const t = try sine(48000, 96000, 300, 0.5);
    defer t.release();
    r.tape.give(&.{ .id = 3, .comp = .one(.{ .sound = t }), .steps = 16, .transpose = 12, .cents = 0 });
    r.render(out, 512);
    try near(600, pitch(out[25000..70000]), 0.1);
}
test "a sound that ends before its clip gets no louder at its end, in either direction" {
    const s = try sine(48000, 32000, 120, 0.4);
    defer s.release();
    const out = try alloc.alloc(Pair, 60000);
    defer alloc.free(out);
    for ([_]u32{ 97, 125 }) |tempo| for (std.enums.values(Tape.Warp)) |warp| for ([_]bool{ false, true }) |back| {
        var r: Rig = undefined;
        try r.init(tempo);
        defer r.deinit();
        r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .from = 5555 }), .warp = warp, .reverse = back });
        r.render(out, 512);
        for (out) |x| try expect(@abs(x[0]) < 0.6);
        for (out[45000..]) |x| try expect(@abs(x[0]) < 0.00001);
    };
}
test "starting, stopping and editing make no clicks" {
    for (std.enums.values(Tape.Warp)) |warp| {
        var r: Rig = undefined;
        try r.init(133);
        defer r.deinit();
        const s = try sine(48000, 48000 * 4, 100, 0.5);
        defer s.release();
        const out = try alloc.alloc(Pair, 48000 * 2);
        defer alloc.free(out);
        var c = Tape.Clip{ .id = 1, .comp = .one(.{ .sound = s, .from = 1234, .tempo = 12000 }), .steps = 7, .warp = warp };
        r.tape.give(&c);
        r.render(out[0..30000], 512);
        for ([_]u32{ 500, 1700, 1900, 2222, 40000 }, 0..) |from, k| {
            c.comp.takes[0].from = from;
            c.version += 1;
            c.reverse = k % 2 == 0;
            r.tape.give(&c);
            r.render(out[30000 + k * 4000 ..][0..4000], 333);
        }
        c.id = 5;
        c.comp.takes[0].from = 100;
        r.tape.give(&c);
        r.render(out[50000..90000], 512);
        r.engine.playing.store(false, .release);
        r.engine.render(out[90000..]);
        // The steepest a wave of this kind gets is 0.0066 per frame.
        for (out[1..], out[0 .. out.len - 1], 1..) |b, a, i| if (@abs(b[0] - a[0]) > 0.03) {
            std.debug.print("{s} frame {d}: {d} to {d}\n", .{ @tagName(warp), i, a[0], b[0] });
            return error.Click;
        };
        for (out[91000..]) |x| try expect(@reduce(.Max, @abs(x)) == 0);
    }
}
test "the size of the buffers makes no difference" {
    for ([_]Tape.Warp{ .off, .repitch, .beats, .tones }) |warp| {
        const s = try sine(44100, 44100 * 4, 330, 0.5);
        defer s.release();
        var both: [2][]Pair = undefined;
        for (&both, [_]usize{ 512, 77 }) |*out, size| {
            out.* = try alloc.alloc(Pair, 100000);
            var r: Rig = undefined;
            try r.init(97);
            defer r.deinit();
            r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .from = 1234, .tempo = 12000 }), .steps = 5, .warp = warp });
            r.render(out.*, size);
        }
        defer for (both) |x| alloc.free(x);
        var off: usize = 0;
        for (both[0], both[1]) |a, b| off += @intFromBool(@reduce(.Max, @abs(a - b)) > 0.002);
        try expect(off < 100);
    }
}
test "sounds are let go of, and a missing one is silent" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const s = try noise(5000);
    defer s.release();
    const gone = try Sound.missing(alloc, "/not/there.wav");
    defer gone.release();
    var out: [2048]Pair = undefined;
    for (1..20) |i| {
        r.tape.give(&.{ .id = @intCast(i), .comp = .one(.{ .sound = if (i % 3 == 0) null else if (i % 3 == 1) gone else s }) });
        if (i % 2 == 0) r.render(&out, 64);
    }
    try expect(s.refs <= 4 and gone.refs <= 4);
    for (0..3) |_| {
        r.tape.give(&.{});
        r.engine.playing.store(false, .release);
        r.engine.render(&out);
    }
    try equal(1, s.refs);
    r.tape.give(&.{ .id = 99, .comp = .one(.{ .sound = gone }) });
    r.render(&out, 64);
    try equal(99, r.tape.current.load(.monotonic));
    for (out) |x| try expect(@reduce(.Max, @abs(x)) == 0);
}

/// Two audio tracks. The first one plays a sound, and the second one records it.
pub const Studio = struct {
    engine: Engine,
    patch: Patch,
    player: *Tape = undefined,
    tape: *Tape = undefined,
    pub fn init(r: *Studio, tempo: u32, back: bool) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        const a = try r.patch.add(.tape);
        const b = try r.patch.add(.tape);
        const out = try r.patch.add(.out);
        out.set(0, 100);
        // Only what the second one plays is heard, or it records the output.
        b.set(0, 0);
        try r.patch.connect(if (back) out else a, 0, b, 0);
        if (back) try r.patch.connect(a, 0, out, 0);
        try r.patch.connect(b, 0, out, 0);
        r.player = a.state.tape;
        r.tape = b.state.tape;
        r.engine.tempo.store(@floatFromInt(tempo), .monotonic);
        try r.engine.publish(&r.patch);
    }
    pub fn deinit(r: *Studio) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    pub fn render(r: *Studio, out: []Pair, size: usize) void {
        r.engine.playing.store(true, .release);
        var i: usize = 0;
        while (i < out.len) : (i += size) r.engine.render(out[i..@min(out.len, i + size)]);
    }
};
pub fn same(a: []const Pair, b: []const Pair) !void {
    try equal(a.len, b.len);
    for (a, b, 0..) |x, y, i| if (@reduce(.Max, @abs(x - y)) > 0.000001) {
        std.debug.print("frame {d}: {any} instead of {any}\n", .{ i, x, y });
        return error.Different;
    };
}
test "a track records from the next bar on and goes round without a gap" {
    const bar = 96000;
    for ([_]usize{ 0, 1000 }) |behind| for ([_]usize{ 64, 471, 1024 }) |size| {
        var r: Studio = undefined;
        try r.init(120, false);
        defer r.deinit();
        r.tape.behind.store(@intCast(behind), .monotonic);
        const s = try noise(12 * bar);
        defer s.release();
        r.player.give(&.{ .id = 1, .comp = .one(.{ .sound = s }), .steps = 12 * 16 });
        const out = try alloc.alloc(Pair, 6 * bar);
        defer alloc.free(out);
        // Somewhere in the first bar the button is pressed.
        r.render(out[0..30000], size);
        const take = try Sound.blank(alloc, "take", 48000, 1 << 20);
        defer take.release();
        take.ready(0, 4 * bar);
        var c = Tape.Clip{ .id = 7, .comp = .one(.{ .sound = take, .tempo = 12000 }), .record = true, .warp = .beats };
        r.tape.give(&c);
        r.render(out[30000..bar], size);
        try equal(0, take.live.heard.load(.acquire));
        r.render(out[bar..][0 .. bar + 50000], size);
        try equal(bar + 50000 - behind, take.live.heard.load(.acquire));
        try expect(!take.live.over.load(.acquire));
        // In the second bar of the recording somebody has enough.
        take.live.enough.store(true, .release);
        const third = 3 * bar;
        r.render(out[2 * bar + 50000 .. third + 5000], size);
        try expect(take.live.over.load(.acquire));
        try equal(32, take.live.steps.load(.monotonic));
        const n = take.live.heard.load(.acquire);
        try equal(2 * bar, n);
        // What came in late counts from where it belongs.
        try same(s.frames[bar + behind ..][0..n], take.frames[0..n]);
        for (out[0..third]) |x| try expect(@reduce(.Max, @abs(x)) == 0);
        // The main thread puts the real sound in its place.
        const real = try take.keep(n);
        defer real.release();
        c = .{ .id = 7, .comp = .one(.{ .sound = real, .tempo = 12000 }), .steps = 32, .warp = .beats };
        r.tape.give(&c);
        r.render(out[third + 5000 ..], size);
        try same(real.frames, out[third..][0..n]);
        try same(real.frames[0..bar], out[third + n ..][0..bar]);
    };
}
test "the output can be recorded while the track plays into it" {
    const bar = 96000;
    var r: Studio = undefined;
    try r.init(120, true);
    defer r.deinit();
    // This cable leads back, but there is no loop to go through frame by frame.
    for (r.engine.plans.items[0].groups) |g| try expect(!g.loop);
    const s = try noise(4 * bar);
    defer s.release();
    r.player.give(&.{ .id = 1, .comp = .one(.{ .sound = s }), .steps = 64 });
    const out = try alloc.alloc(Pair, 4 * bar);
    defer alloc.free(out);
    const take = try Sound.blank(alloc, "take", 48000, 4 * bar);
    defer take.release();
    r.tape.give(&.{ .id = 7, .comp = .one(.{ .sound = take }), .record = true });
    // One bar, which then sounds along with the next two, and is recorded again.
    r.render(out[0..70000], 512);
    take.live.enough.store(true, .release);
    r.render(out[70000 .. bar + 512], 512);
    try expect(take.live.over.load(.acquire));
    try same(out[0..bar], take.frames[0..bar]);
    const again = try Sound.blank(alloc, "again", 48000, 4 * bar);
    defer again.release();
    r.render(out[bar + 512 .. 2 * bar], 512);
    for (out[bar .. 2 * bar], s.frames[bar .. 2 * bar], s.frames[0..bar]) |x, a, b| try expect(@reduce(.Max, @abs(x - a - b)) < 0.00001);
    // Another one on the same track follows without a break.
    r.tape.give(&.{ .id = 8, .comp = .one(.{ .sound = again }), .record = true });
    r.render(out[2 * bar ..], 512);
    try same(out[2 * bar .. 4 * bar], again.frames[0 .. 2 * bar]);
}
test "recordings end when another clip begins, when the song stops, and when there is no more room" {
    const bar = 96000;
    const out = try alloc.alloc(Pair, 4 * bar);
    defer alloc.free(out);
    const s = try noise(4 * bar);
    defer s.release();
    // How it ends, the sixteenths and the frames that this leaves.
    const End = enum { clip, take, stop, early, room };
    for (std.enums.values(End), [_]u32{ 16, 16, 7, 1, 0 }, [_]usize{ bar, bar, 40064, 0, 50000 }) |end, steps, frames| for ([_]usize{ 0, 700 }) |behind| {
        var r: Studio = undefined;
        try r.init(120, false);
        defer r.deinit();
        r.tape.behind.store(@intCast(behind), .monotonic);
        r.player.give(&.{ .id = 1, .comp = .one(.{ .sound = s }), .steps = 64 });
        const take = try Sound.blank(alloc, "take", 48000, if (end == .room) 50000 else 4 * bar);
        defer take.release();
        const next = try Sound.blank(alloc, "next", 48000, 4 * bar);
        defer next.release();
        if (end == .early) r.render(out[0..64], 64);
        r.tape.give(&.{ .id = 7, .comp = .one(.{ .sound = take }), .record = true });
        r.render(out[0..40064], 64);
        switch (end) {
            .clip => r.tape.give(&.{ .id = 9, .comp = .one(.{ .sound = s }) }),
            .take => r.tape.give(&.{ .id = 9, .comp = .one(.{ .sound = next }), .record = true }),
            .room => {},
            .stop, .early => {
                r.engine.playing.store(false, .release);
                for (0..100) |_| r.engine.render(out[0..64]);
            },
        }
        if (end == .early) {
            // It never began, so the main thread takes it back.
            try expect(!take.live.over.load(.acquire));
            r.tape.give(&.{});
            r.render(out[0 .. bar + 6400], 64);
            try equal(0, take.live.heard.load(.acquire));
            continue;
        }
        if (end != .stop) r.render(out[40064 .. bar + 6400], 64);
        try expect(take.live.over.load(.acquire));
        try equal(steps, take.live.steps.load(.monotonic));
        const n = take.live.heard.load(.acquire);
        try equal(frames, n);
        // After the song has stopped, nothing comes any more.
        const real = if (end == .stop) n - behind else n;
        try same(s.frames[behind..][0..real], take.frames[0..real]);
        if (end == .take) try equal(6400 - behind, next.live.heard.load(.acquire));
        // Nothing of it is still recorded when the song begins again.
        if (end == .stop) {
            r.render(out[0..6400], 64);
            try equal(frames, take.live.heard.load(.acquire));
            try same(take.frames[0..6400], out[0..6400]);
        }
    };
}
test "what comes in is heard as MONITOR says, and in time" {
    const s = try noise(96000);
    defer s.release();
    const out = try alloc.alloc(Pair, 96000);
    defer alloc.free(out);
    for (std.enums.values(Tape.Monitor)) |monitor| for ([_]bool{ false, true }) |armed| {
        var r: Studio = undefined;
        try r.init(120, false);
        defer r.deinit();
        r.patch.modules.items[1].set(0, @backingInt(monitor));
        r.tape.armed.store(armed, .monotonic);
        r.player.give(&.{ .id = 1, .comp = .one(.{ .sound = s }) });
        r.render(out[0..64000], 512);
        const heard = monitor == .on or monitor == .auto and armed;
        for (out[0..64000], s.frames[0..64000]) |x, y| try expect(@reduce(.Max, @abs(x - (if (heard) y else sig.both(0)))) < 0.00001);
        try expect(@as(f32, @bitCast(r.tape.level.load(.monotonic))) > 0.4);
        // An armed track that plays something is no longer heard through.
        const quiet = try Sound.init(alloc, "quiet", 48000, try alloc.dupe(Pair, &@as([64]Pair, @splat(sig.both(0)))));
        defer quiet.release();
        r.tape.give(&.{ .id = 2, .comp = .one(.{ .sound = quiet }) });
        r.render(out[64000..], 512);
        r.player.give(&.{ .id = 3, .comp = .one(.{ .sound = s }), .warp = .repitch });
        r.render(out, 512);
        r.render(out, 512);
        var top: f32 = 0;
        for (out[48000..]) |x| top = @max(top, @reduce(.Max, @abs(x)));
        try expect((top > 0.4) == (monitor == .on));
    };
}
test {
    _ = @import("takes_tests.zig");
}

test "mix desk clip envelope tracks song time and preserves source polarity" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const sound = try noise(96000);
    defer sound.release();
    const c = Tape.Clip{ .id = 1, .comp = .one(.{ .sound = sound, .tempo = 12000 }), .fade_in = 500, .fade_out = 250, .shape = .power, .inverted = true };
    r.tape.give(&c);
    const out = try alloc.alloc(Pair, 96000);
    defer alloc.free(out);
    r.render(out, 321);
    for ([_]usize{ 0, 24000, 48000, 72000, 84000, 95999 }) |i| {
        const gain = c.envelope(@as(f64, @floatFromInt(i)) / 96000);
        try near(sound.frames[i][0] * gain, out[i][0], 0.0001);
    }
    try near(-@sqrt(@as(f32, 0.5)), c.envelope(0.25), 0.00001);
}

test "timeline edit renders equal power on both sides of the cut and seeks into a crossfade" {
    const S = @import("score.zig").Score(Tape.Clip);
    const drop = struct {
        fn f(_: *anyopaque) void {}
    }.f;
    const left = try noise(48000);
    defer left.release();
    const right = try noise(48000);
    defer right.release();
    @memset(left.frames, Pair{ 0.25, 0 });
    @memset(right.frames, Pair{ 0, 0.25 });
    var a = Tape.Clip{ .id = 1, .comp = .one(.{ .sound = left, .tempo = 12000 }) };
    var b = Tape.Clip{ .id = 2, .comp = .one(.{ .sound = right, .tempo = 12000 }) };
    for ([_]i64{ 0, 360 }) |start| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        r.tape.score.relay.give(try S.create(alloc, &.{
            .{ .at = 0, .end = 240, .origin = 0, .id = 1, .clip = &a, .owner = &a, .fade_in = 120 },
            .{ .at = 240, .end = 720, .origin = 240, .id = 2, .clip = &b, .owner = &b, .blend = 240, .fade_out = 120 },
        }, drop));
        r.tape.give(&Tape.along);
        r.engine.start.store(start, .release);
        const out = try alloc.alloc(Pair, @intCast((720 - start) * 25));
        defer alloc.free(out);
        r.render(out, 137);
        for (out, 0..) |sample, j| {
            if (start != 0 and j < 64) continue;
            const tick = @as(f64, @floatFromInt(start)) + @as(f64, @floatFromInt(j)) / 25;
            const u = std.math.clamp((tick - 240) / 240, 0, 1);
            const angle = u * std.math.pi / 2.0;
            const in = @sin(@min(1, tick / 120) * std.math.pi / 2.0);
            const down = @sin(@min(1, (720 - tick) / 120) * std.math.pi / 2.0);
            try near(0.25 * in * @cos(angle), @as(f64, sample[0]), 0.0001);
            try near(0.25 * down * @sin(angle), @as(f64, sample[1]), 0.0001);
        }
    }
}

/// The largest step from one frame to the next.
fn largestStep(x: []const Pair) f32 {
    var most: f32 = 0;
    for (x[1..], x[0 .. x.len - 1]) |b, a| most = @max(most, @max(@abs(b[0] - a[0]), @abs(b[1] - a[1])));
    return most;
}
/// Two steady sounds, one on each side, with a crossfade from tick 240 to 480. Playback
/// stops or begins again at a tick.
fn stepAt(how: enum { stop, loop }, at: i64) !f32 {
    const S = @import("score.zig").Score(Tape.Clip);
    const drop = struct {
        fn f(_: *anyopaque) void {}
    }.f;
    const left = try noise(48000);
    defer left.release();
    const right = try noise(48000);
    defer right.release();
    @memset(left.frames, Pair{ 0.25, 0 });
    @memset(right.frames, Pair{ 0, 0.25 });
    var a = Tape.Clip{ .id = 1, .comp = .one(.{ .sound = left, .tempo = 12000 }) };
    var b = Tape.Clip{ .id = 2, .comp = .one(.{ .sound = right, .tempo = 12000 }) };
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    r.tape.score.relay.give(try S.create(alloc, &.{
        .{ .at = 0, .end = 240, .origin = 0, .id = 1, .clip = &a, .owner = &a, .fade_in = 120 },
        .{ .at = 240, .end = 1440, .origin = 240, .id = 2, .clip = &b, .owner = &b, .blend = 240 },
    }, drop));
    r.tape.give(&Tape.along);
    if (how == .loop) r.engine.loop.store(@bitCast(Engine.Loop{ .from = 0, .to = @intCast(at) }), .release);
    const n: usize = @intCast(at * 25);
    const out = try alloc.alloc(Pair, n + 4000);
    defer alloc.free(out);
    r.render(out[0..n], 100);
    if (how == .stop) r.engine.playing.store(false, .release);
    var i: usize = n;
    while (i < out.len) : (i += 100) r.engine.render(out[i..@min(out.len, i + 100)]);
    return largestStep(out);
}
test "playback that stops or jumps inside a crossfade does not click" {
    inline for (.{ .stop, .loop }) |how| for ([_]i64{ 260, 360, 460, 600 }) |at| {
        try expect(try stepAt(how, at) < 0.02);
    };
}

/// A band: a bass, a chord that is different on both sides, and drums on every eighth.
fn band(rate: f32, seconds: usize) !*Sound {
    const x = try alloc.alloc(Pair, seconds * @as(usize, @intFromFloat(rate)));
    var random = std.Random.DefaultPrng.init(9);
    const eighth: usize = @intFromFloat(rate / 4);
    for (x, 0..) |*y, i| {
        const t = @as(f64, @floatFromInt(i)) / rate;
        const tone = struct {
            fn f(at: f64, hz: f64) f32 {
                return @floatCast(@sin(2 * std.math.pi * @mod(at * hz, 1)));
            }
        }.f;
        const low = 0.25 * tone(t, 41.2) + 0.08 * tone(t, 82.4);
        const gone = @as(f32, @floatFromInt(i % eighth)) * 48000 / rate;
        const kick = if (i / eighth % 2 == 0) 0.5 * @cos(gone * 0.02) * @exp(-gone / 3000) else 0;
        const hit = @as(f32, if (i / eighth % 2 == 1) 0.35 else 0.12) * (random.random().float(f32) - 0.5) * @exp(-gone / 900);
        y.* = sig.both(low + kick + hit + 0.07 * tone(t, 261.63)) + Pair{ 0.07 * (tone(t, 329.63) + tone(t, 1046.5)), 0.07 * (tone(t, 392) + tone(t, 659.3)) };
    }
    return .init(alloc, "band", rate, x);
}
/// How loud a tone is in every twentieth of a second, at least and at most.
fn steady(x: []const Pair, side: usize, hz: f64) [2]f64 {
    var least: f64 = 1e9;
    var most: f64 = 0;
    var i: usize = 9600;
    while (i + 9600 < x.len) : (i += 2400) {
        var c: f64 = 0;
        var s: f64 = 0;
        for (x[i..][0..9600], 0..) |y, k| {
            const n: f64 = @floatFromInt(k);
            const w = 0.5 - 0.5 * @cos(2 * std.math.pi * n / 9600);
            const v: [2]f32 = y;
            c += w * v[side] * @cos(2 * std.math.pi * hz * n / 48000);
            s += w * v[side] * @sin(2 * std.math.pi * hz * n / 48000);
        }
        const loud = @sqrt(c * c + s * s) / 2400;
        least = @min(least, loud);
        most = @max(most, loud);
    }
    return .{ least, most };
}
fn quick(x: []const Pair, i: usize) f64 {
    return x[i][0] - 2 * x[i - 1][0] + x[i - 2][0];
}
test "a whole mix is stretched with a steady bass, even chords and drums as they were" {
    for ([_]u32{ 96, 128, 150 }, [_]f32{ 48000, 48000, 44100 }) |tempo, rate| {
        const s = try band(rate, 8);
        defer s.release();
        var r: Rig = undefined;
        try r.init(tempo);
        defer r.deinit();
        r.tape.give(&.{ .id = 1, .comp = .one(.{ .sound = s, .tempo = 12000 }), .steps = 64, .warp = .mix });
        const out = try alloc.alloc(Pair, 4 * 48000);
        defer alloc.free(out);
        r.render(out, 512);
        for ([_]f64{ 41.2, 329.63, 1046.5, 392, 659.3 }, [_]usize{ 0, 0, 0, 1, 1 }, [_]f64{ 0.25, 0.07, 0.07, 0.07, 0.07 }) |hz, side, level| {
            const v = steady(out, side, hz);
            errdefer std.debug.print("{d} Hz at {d}: {d:.4} to {d:.4}\n", .{ hz, tempo, v[0], v[1] });
            try expect(v[0] > 0.86 * level and v[1] < 1.14 * level);
        }
        // Nothing of the other side comes over.
        try expect(steady(out, 1, 1046.5)[1] < 0.01);
        const step = 12000 * 120 / @as(f64, @floatFromInt(tempo));
        for (2..14) |k| {
            const at: usize = @intFromFloat(@round(@as(f64, @floatFromInt(k)) * step));
            if (at + 700 > out.len) break;
            // It is as sharp as in the source, and on time.
            var before: f64 = 0;
            var hit: f64 = 0;
            for (0..600) |i| {
                before += quick(out, at - 20 - i) * quick(out, at - 20 - i);
                hit += quick(out, at + i) * quick(out, at + i);
            }
            try expect(before < 0.01 * hit);
            if (rate != 48000) continue;
            var least: f64 = 1e9;
            for (0..17) |d| {
                var off: f64 = 0;
                var all: f64 = 0;
                for (0..500) |i| {
                    const x = quick(s.frames, k * 12000 + i);
                    off += std.math.pow(f64, x - quick(out, at + d + i - 8), 2);
                    all += x * x;
                }
                least = @min(least, off / all);
            }
            errdefer std.debug.print("hit {d} at {d}: {d:.3}\n", .{ k, tempo, least });
            try expect(least < 0.05);
        }
    }
}
test "a mix that is edited, cut and moved through goes on without a click" {
    const s = try sine(48000, 48000 * 8, 220, 0.5);
    defer s.release();
    var r: Rig = undefined;
    try r.init(131);
    defer r.deinit();
    var c = Tape.Clip{ .id = 1, .comp = .one(.{ .sound = s, .tempo = 12000 }), .steps = 16, .warp = .mix };
    r.tape.give(&c);
    var last: f32 = 0;
    for (0..1500) |k| {
        // The end of the clip and its level move under it, in the middle of every window.
        if (k % 37 == 5) {
            c.steps = if (c.steps == 16) 15 else 16;
            r.tape.give(&c);
        }
        if (k % 211 == 0) r.engine.tempo.store(if (k % 2 == 0) 109 else 140, .monotonic);
        var out: [64]Pair = undefined;
        r.render(&out, 64);
        for (out) |y| {
            try expect(@abs(y[0]) < 0.75 and @abs(y[0] - last) < 0.045);
            last = y[0];
        }
    }
}
