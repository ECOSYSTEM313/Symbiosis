//! Tests of clips with several takes, and of recording one after the other.
const std = @import("std");
const sig = @import("signal.zig");
const Tape = @import("tape.zig");
const Comp = Tape.Comp;
const Sound = Tape.Sound;
const Pair = sig.Pair;
const rigs = @import("tape_tests.zig");
const Rig = rigs.Rig;
const Studio = rigs.Studio;
const sine = rigs.sine;
const noise = rigs.noise;
const same = rigs.same;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const bar = 96000;

/// A sound that is not like any other.
fn hiss(frames: usize, seed: u64) !*Sound {
    const x = try alloc.alloc(Pair, frames);
    var random = std.Random.DefaultPrng.init(seed);
    for (x) |*y| y.* = .{ random.random().float(f32) - 0.5, random.random().float(f32) - 0.5 };
    return .init(alloc, "hiss", 48000, x);
}
/// Two takes. The second one is heard from one beat on to the third.
fn pair(a: *Sound, b: *Sound) !Comp {
    var x = Comp.one(.{ .sound = a });
    try x.put(960, 2880, try x.add(.{ .sound = b, .from = 700 }));
    return x;
}
/// What should be heard: `a`, and from one frame to another `b`, with borders of
/// so many frames.
fn mix(i: usize, a: Pair, b: Pair, from: usize, to: usize, n: usize) Pair {
    const share = struct {
        fn f(x: usize, at: usize, long: usize) [2]f32 {
            const first = at - long / 2;
            if (x < first) return .{ 0, 1 };
            if (x >= first + long) return .{ 1, 0 };
            const p = (@as(f32, @floatFromInt(x - first)) + 0.5) / @as(f32, @floatFromInt(long)) * std.math.pi / 2;
            return .{ @sin(p), @cos(p) };
        }
    }.f;
    const in = share(i, from, n);
    const out = share(i, to, n);
    return if (i < (from + to) / 2) a * sig.both(in[1]) + b * sig.both(in[0]) else b * sig.both(out[1]) + a * sig.both(out[0]);
}
fn close(a: Pair, b: Pair) bool {
    return @reduce(.Max, @abs(a - b)) < 0.0001;
}

test "each section plays its take, and two of them share the border" {
    const a = try hiss(2 * bar, 1);
    defer a.release();
    const b = try hiss(2 * bar, 2);
    defer b.release();
    const out = try alloc.alloc(Pair, 2 * bar);
    defer alloc.free(out);
    for (std.enums.values(Tape.Warp)) |warp| for ([_]bool{ false, true }) |back| {
        if (warp == .texture) continue;
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        r.tape.give(&.{ .id = 1, .comp = try pair(a, b), .warp = warp, .reverse = back });
        r.render(out, 470);
        for (out, 0..) |y, i| {
            const k = i % bar;
            const at = if (back) bar - 1 - k else k;
            var want = mix(k, a.frames[at], b.frames[700 + at], 24000, 72000, 480);
            // At the start of the next round the one before fades out. Backwards the
            // sound begins in its middle, and fades in.
            if (back and k < 256) continue;
            if (i >= bar and k < 256) want += a.frames[bar + k] * sig.both(0.5 + 0.5 * @cos(std.math.pi * @as(f32, @floatFromInt(k + 1)) / 257));
            if (!close(y, want)) {
                std.debug.print("{t} {} frame {d}: {any} instead of {any}\n", .{ warp, back, i, y, want });
                return error.Different;
            }
        }
    };
}
test "a crossfade has the length that it was given, but none is longer than its sections" {
    const a = try hiss(2 * bar, 1);
    defer a.release();
    const b = try hiss(2 * bar, 2);
    defer b.release();
    const out = try alloc.alloc(Pair, bar);
    defer alloc.free(out);
    for ([_]u16{ 1, 35, 500 }) |ms| for ([_]u32{ 960, 60 }) |long| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        var x = Comp.one(.{ .sound = a });
        try x.put(1920, 1920 + long, try x.add(.{ .sound = b, .from = 700 }));
        x.fade = ms;
        r.tape.give(&.{ .id = 1, .comp = x });
        r.render(out, 512);
        for (out, a.frames[0..bar], b.frames[700..][0..bar], 0..) |y, p, q, i| try expect(close(y, mix(i, p, q, 48000, 48000 + 25 * long, @min(48 * @as(usize, ms), 25 * long))));
    };
}
test "muted takes and silence leave a gap, and the clip still plays" {
    const a = try hiss(2 * bar, 1);
    defer a.release();
    const b = try hiss(2 * bar, 2);
    defer b.release();
    const out = try alloc.alloc(Pair, bar);
    defer alloc.free(out);
    for ([_]bool{ false, true }) |muted| {
        var r: Studio = undefined;
        try r.init(120, false);
        defer r.deinit();
        // What comes in is only heard while it plays nothing.
        r.patch.modules.items[1].set(0, @backingInt(Tape.Monitor.auto));
        r.tape.armed.store(true, .monotonic);
        r.player.give(&.{ .id = 1, .comp = .one(.{ .sound = b }) });
        var x = try pair(a, b);
        if (muted) x.takes[1].muted = true else x.parts[1].take = Comp.silence;
        r.tape.give(&.{ .id = 2, .comp = x });
        r.render(out, 512);
        for (out, a.frames[0..bar], 0..) |y, p, i| try expect(close(y, mix(i, p, sig.both(0), 24000, 72000, 480)));
        // One that has no sound at all is no clip.
        r.tape.give(&.{ .id = 3, .comp = .one(.{}) });
        r.render(out, 512);
        for (out[20000..], b.frames[20000..bar]) |y, p| try expect(close(y, p));
    }
}
test "an edit of the takes is only heard where it was made" {
    const a = try sine(48000, 4 * bar, 200, 0.4);
    defer a.release();
    const b = try sine(44100, 4 * bar, 330, 0.4);
    defer b.release();
    const c = try hiss(4 * bar, 3);
    defer c.release();
    var outs: [2][]Pair = undefined;
    for (&outs) |*o| o.* = try alloc.alloc(Pair, bar);
    defer for (outs) |o| alloc.free(o);
    for (std.enums.values(Tape.Warp)) |warp| {
        for (outs, 0..) |out, later| {
            var r: Rig = undefined;
            try r.init(133);
            defer r.deinit();
            var x = try pair(a, b);
            _ = try x.add(.{ .sound = c });
            x.fade = 100;
            var clip = Tape.Clip{ .id = 1, .comp = x, .warp = warp };
            // The first time all of it is there from the beginning, the second time
            // one thing after the other. A bar at 133 has 86617 frames.
            const Edit = struct { at: usize, from: u32, to: ?u32, take: u8 };
            for ([_]Edit{ .{ .at = 5000, .from = 3000, .to = null, .take = 2 }, .{ .at = 21000, .from = 2000, .to = 2400, .take = 0 }, .{ .at = 40000, .from = 3500, .to = null, .take = Comp.silence } }, 0..) |e, k| {
                if (later == 1) {
                    r.tape.give(&clip);
                    r.render(out[if (k == 0) 0 else ([_]usize{ 5000, 21000 })[k - 1]..e.at], 500);
                }
                try clip.comp.put(e.from, e.to, e.take);
            }
            r.tape.give(&clip);
            if (later == 0) r.render(out, 500) else r.render(out[40000..], 500);
        }
        try std.testing.expectEqualSlices(Pair, outs[0], outs[1]);
    }
}
test "another take under the playhead comes in without a click, and where it belongs" {
    const a = try sine(48000, 4 * bar, 100, 0.5);
    defer a.release();
    const b = try sine(48000, 4 * bar, 100, 0.5);
    defer b.release();
    const out = try alloc.alloc(Pair, bar);
    defer alloc.free(out);
    for (std.enums.values(Tape.Warp)) |warp| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        var clip = Tape.Clip{ .id = 1, .comp = try pair(a, b), .warp = warp };
        r.tape.give(&clip);
        r.render(out[0..10000], 512);
        clip.comp.everywhere(1);
        r.tape.give(&clip);
        r.render(out[10000..20000], 512);
        // Away with one of them, while it fades out.
        clip.comp = try pair(b, a);
        r.tape.give(&clip);
        r.render(out[20000..24000], 512);
        clip.comp = .one(.{ .sound = b });
        r.tape.give(&clip);
        r.render(out[24000..], 512);
        for (out[1..], out[0 .. out.len - 1], 1..) |y, x, i| if (@abs(y[0] - x[0]) > 0.03) {
            std.debug.print("{t} frame {d}: {d} to {d}\n", .{ warp, i, x[0], y[0] });
            return error.Click;
        };
        if (warp != .texture) for (out[25000..], b.frames[25000..bar]) |y, x| try expect(close(y, x));
    }
    for ([_]*Sound{ a, b }) |s| try expect(s.refs <= 4);
}
test "who listens to one take hears nothing else, not even what the clip leaves out" {
    const a = try hiss(2 * bar, 1);
    defer a.release();
    const b = try hiss(2 * bar, 2);
    defer b.release();
    const out = try alloc.alloc(Pair, 3 * bar);
    defer alloc.free(out);
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    var x = Comp.one(.{ .sound = a });
    _ = try x.add(.{ .sound = b, .muted = true });
    r.tape.give(&.{ .id = 5, .comp = x });
    r.render(out[0..10240], 512);
    r.tape.only.store(5 << 32 | 2, .monotonic);
    r.render(out[10240..bar], 512);
    // Of another clip, or one that is gone.
    r.tape.only.store(6 << 32 | 2, .monotonic);
    r.render(out[bar..][0..10240], 512);
    r.tape.only.store(5 << 32 | 9, .monotonic);
    r.render(out[bar + 10240 ..][0..10240], 512);
    // It keeps its number when another one goes.
    r.tape.only.store(5 << 32 | 2, .monotonic);
    r.render(out[bar + 20480 .. 2 * bar], 512);
    _ = try x.remove(0);
    r.tape.give(&.{ .id = 5, .comp = x });
    r.render(out[2 * bar ..], 512);
    for (out, 0..) |y, i| {
        const k = i % bar;
        // Where it changes, both are heard for a moment.
        const second = i >= 10240 and i < bar or i >= bar + 20480;
        for ([_]usize{ 10240, bar, bar + 20480, 2 * bar }) |at| {
            if (i >= at and i < at + 256) break;
        } else try expect(close(y, if (second) b.frames[k] else a.frames[k]));
    }
}
test "a clip that plays once begins again when it is given again for that" {
    const a = try hiss(bar, 1);
    defer a.release();
    const out = try alloc.alloc(Pair, 4 * bar);
    defer alloc.free(out);
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const clip = Tape.Clip{ .id = 5, .comp = .one(.{ .sound = a }), .steps = 4, .loop = false };
    r.tape.give(&clip);
    r.render(out[0 .. bar + 5000], 512);
    // Only an edit.
    r.tape.give(&clip);
    r.render(out[bar + 5000 .. 2 * bar + 5000], 512);
    r.tape.again.store(true, .release);
    r.tape.give(&clip);
    r.render(out[2 * bar + 5000 ..], 512);
    for (out, 0..) |y, i| {
        const k = i % bar;
        const played = i / bar == 0 or i / bar == 3;
        if (k >= 24000 and k < 24256) continue;
        try expect(close(y, if (played and k < 24000) a.frames[k] else sig.both(0)));
    }
    try equal(3 * 3840, r.tape.began.load(.monotonic));
}

/// How a run of takes ends.
const End = enum { enough, stop, clip, room, full, mind };
test "a clip that plays is recorded round after round, and each one lies where it belongs" {
    const s = try hiss(9 * bar, 4);
    defer s.release();
    const old = try hiss(bar, 5);
    defer old.release();
    const out = try alloc.alloc(Pair, 9 * bar);
    defer alloc.free(out);
    // Three beats, so that no round begins with a bar but the first.
    const long = 72000;
    for (std.enums.values(End)) |end| for ([_]usize{ 0, 700 }) |behind| {
        var r: Studio = undefined;
        try r.init(120, false);
        defer r.deinit();
        r.tape.behind.store(@intCast(behind), .monotonic);
        r.player.give(&.{ .id = 1, .comp = .one(.{ .sound = s }), .steps = 9 * 16 });
        const take = try Sound.blank(alloc, "take", 48000, if (end == .room) 2 * long + 10000 else 6 * bar);
        defer take.release();
        const live = &take.live;
        var clip = Tape.Clip{ .id = 7, .comp = .one(.{ .sound = old }), .steps = 12 };
        // So many free places are left for two more.
        if (end == .full) for (1..Comp.most - 2) |_| {
            _ = try clip.comp.add(.{ .sound = old });
        };
        r.tape.give(&clip);
        r.render(out[0..30000], 500);
        // Nothing breaks off when the button is pressed. It goes on to its end.
        clip.record = true;
        clip.into = take;
        r.tape.give(&clip);
        r.render(out[30000..long], 500);
        for (out[0..long], old.frames[0..long]) |y, x| try expect(close(y, x));
        try expect(live.heard.load(.monotonic) == 0 and !live.over.load(.monotonic));
        r.render(out[long .. 3 * long + 20000], 500);
        if (end != .room and end != .full) try equal(2, live.rounds.load(.acquire));
        // An edit of the clip does not disturb it.
        if (end == .enough) {
            clip.version += 1;
            clip.comp.takes[0].from = 5;
            r.tape.give(&clip);
        }
        switch (end) {
            .enough => live.enough.store(true, .release),
            .stop => r.engine.playing.store(false, .release),
            .clip => r.tape.give(&.{ .id = 9, .comp = .one(.{ .sound = old }) }),
            .mind => {
                clip.record = false;
                clip.into = null;
                r.tape.give(&clip);
            },
            .room, .full => {},
        }
        const at = 3 * long + 20000;
        if (end == .stop) {
            for (0..20) |_| r.engine.render(out[0..100]);
        } else r.render(out[at .. 4 * bar], 500);
        try expect(live.over.load(.acquire));
        try equal(2, live.rounds.load(.acquire));
        try equal(long, live.marks[0].load(.monotonic));
        try equal(2 * long, live.marks[1].load(.monotonic));
        const n = live.heard.load(.acquire);
        // In the block in which it ends, or with the bar in which another one begins.
        const want: usize = switch (end) {
            .enough, .stop, .mind => 2 * long + 20000,
            .clip => 3 * bar - long,
            .room => 2 * long + 10000,
            .full => 2 * long,
        };
        try equal(want, n);
        const real = if (end == .stop) n - behind else n;
        try same(s.frames[long + behind ..][0..real], take.frames[0..real]);
        if (end != .mind and end != .room) try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(n - 2 * long)) / 25, @as(f64, @bitCast(live.ticks.load(.monotonic))), 0.001);
        for (out[long + 256 .. 3 * long]) |y| try expect(@reduce(.Max, @abs(y)) == 0);
        if (end == .mind) for (out[at + 300 .. 4 * long], old.frames[20300..long]) |y, x| try expect(close(y, x));
        if (end != .enough) continue;
        // A copy from before the end does not start it again, and the new takes play
        // where the song is by now.
        r.tape.give(&clip);
        r.render(out[0..1000], 500);
        for (out[256..1000]) |y| try expect(@reduce(.Max, @abs(y)) == 0);
        clip.record = false;
        clip.into = null;
        clip.version += 1;
        const real_one = try take.keep(n);
        defer real_one.release();
        const k = try clip.comp.add(.{ .sound = real_one, .from = long });
        clip.comp.everywhere(k);
        r.tape.give(&clip);
        r.render(out[0..30000], 500);
        // The song is 1000 frames behind the fourth bar, and so 25000 into the clip.
        const from = (4 * bar + 1000) % long;
        for (out[300..30000], 0..) |y, i| try expect(close(y, take.frames[long + from + 300 + i]));
    };
}
test "recording into a clip that only now begins starts with its first frame" {
    const s = try hiss(6 * bar, 4);
    defer s.release();
    const old = try hiss(bar, 5);
    defer old.release();
    const out = try alloc.alloc(Pair, 4 * bar);
    defer alloc.free(out);
    // A tempo at which no bar begins with a whole frame.
    for ([_]u32{ 120, 97 }) |tempo| for ([_]bool{ false, true }) |plays| {
        var r: Studio = undefined;
        try r.init(tempo, false);
        defer r.deinit();
        r.player.give(&.{ .id = 1, .comp = .one(.{ .sound = s }), .steps = 6 * 16 });
        const take = try Sound.blank(alloc, "take", 48000, 6 * bar);
        defer take.release();
        var clip = Tape.Clip{ .id = 7, .comp = .one(.{ .sound = old }), .loop = false, .record = true, .into = take };
        if (plays) {
            r.tape.give(&.{ .id = 8, .comp = .one(.{ .sound = old }), .steps = 5 });
            r.render(out[0..4000], 500);
        }
        r.tape.give(&clip);
        r.render(out[if (plays) 4000 else 0 .. 3 * bar], 500);
        // Where a bar begins, in frames.
        const long = 240 * 48000 / @as(f64, @floatFromInt(tempo));
        const first: usize = if (plays) @intFromFloat(@ceil(long)) else 0;
        const n = take.live.rounds.load(.acquire);
        try expect(n >= 1);
        for (0..n) |k| try equal(@as(usize, @intFromFloat(@ceil(long * @as(f64, @floatFromInt(k + 1 + @intFromBool(plays)))))) - first, take.live.marks[k].load(.monotonic));
        const heard = take.live.heard.load(.acquire);
        try equal(3 * bar - first, heard);
        try same(s.frames[first..][0..heard], take.frames[0..heard]);
        // Another clip was there first, and this never comes to its turn.
        const next = try Sound.blank(alloc, "next", 48000, bar);
        defer next.release();
        clip.id = 11;
        clip.into = next;
        r.render(out[0..1000], 500);
        r.tape.give(&clip);
        r.render(out[0..64], 64);
        r.tape.give(&.{});
        r.render(out[0..64], 64);
        try expect(next.live.over.load(.acquire) and next.live.heard.load(.acquire) == 0);
    };
}
test "clips with takes make no clicks, whatever happens to them, and let go of their sounds" {
    // Whole waves, or their ends would click by themselves.
    const sounds = [_]*Sound{ try sine(48000, 4 * bar, 100, 0.4), try sine(44100, 784 * 490, 90, 0.4), try sine(48000, 80 * 400, 120, 0.4), try Sound.missing(alloc, "/not/there.wav") };
    defer for (sounds) |s| s.release();
    const out = try alloc.alloc(Pair, 3 * bar);
    defer alloc.free(out);
    for (std.enums.values(Tape.Warp), 0..) |warp, seed| {
        var prng = std.Random.DefaultPrng.init(seed);
        const random = prng.random();
        var r: Rig = undefined;
        try r.init(125);
        defer r.deinit();
        var clip = Tape.Clip{ .id = 1, .warp = warp, .steps = 9, .comp = .one(.{ .sound = sounds[0] }) };
        for (sounds[1..]) |s| _ = try clip.comp.add(.{ .sound = s, .from = random.uintLessThan(u32, 9000) });
        var at: usize = 0;
        while (at < out.len) {
            const x = &clip.comp;
            switch (random.uintLessThan(usize, 9)) {
                0...3 => {
                    const from = random.uintLessThan(u32, 2100);
                    try x.put(from, from + 1 + random.uintLessThan(u32, 900), if (random.uintLessThan(usize, 5) == 0) Comp.silence else random.uintLessThan(u8, x.count));
                },
                4 => x.shift(random.uintAtMost(usize, x.cuts), random.uintLessThan(u32, 2160), 2160),
                5 => x.takes[random.uintLessThan(usize, x.count)].muted = random.boolean(),
                6 => x.fade = random.intRangeAtMost(u16, 1, Comp.longest),
                7 => r.tape.only.store(@as(u64, 1) << 32 | random.uintLessThan(u32, 6), .monotonic),
                else => {
                    clip.version += 1;
                    clip.reverse = !clip.reverse;
                },
            }
            r.tape.give(&clip);
            const n = @min(out.len - at, 1 + random.uintLessThan(usize, 9000));
            r.render(out[at..][0..n], 512);
            at += n;
        }
        // Two that fade in and out together get no steeper than this.
        for (out[1..], out[0 .. out.len - 1], 1..) |b, a, i| if (@abs(b[0] - a[0]) > 0.05) {
            std.debug.print("{t} frame {d}: {d} to {d}\n", .{ warp, i, a[0], b[0] });
            return error.Click;
        };
    }
    for (sounds) |s| try equal(1, s.refs);
}
test "the size of the buffers makes no difference to where one take follows the other" {
    const a = try sine(44100, 4 * bar, 200, 0.4);
    defer a.release();
    const b = try sine(48000, 4 * bar, 330, 0.4);
    defer b.release();
    for ([_]Tape.Warp{ .off, .repitch, .beats, .tones }) |warp| {
        var outs: [2][]Pair = undefined;
        for (&outs, [_]usize{ 512, 77 }) |*out, size| {
            out.* = try alloc.alloc(Pair, 100000);
            var r: Rig = undefined;
            try r.init(97);
            defer r.deinit();
            var x = try pair(a, b);
            try x.put(1100, 1200, 0);
            r.tape.give(&.{ .id = 1, .comp = x, .steps = 13, .warp = warp });
            r.render(out.*, size);
        }
        defer for (outs) |x| alloc.free(x);
        var off: usize = 0;
        for (outs[0], outs[1]) |x, y| off += @intFromBool(@reduce(.Max, @abs(x - y)) > 0.002);
        try expect(off < 100);
    }
}
