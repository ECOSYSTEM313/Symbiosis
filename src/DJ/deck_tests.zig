const std = @import("std");
const Deck = @import("deck.zig");
const sig = @import("../rack/signal.zig");
const Sound = @import("../rack/recording.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn record(rate: usize) !*Sound {
    const data = try alloc.alloc(sig.Pair, rate * 4);
    for (data) |*p| p.* = .{ 1, -1 };
    return Sound.init(alloc, "deck", @floatFromInt(rate), data);
}

fn context(rate: f64) sig.Context {
    return .{ .rate = rate, .tempo = 120, .increment = 2 * 960 / rate, .frames = sig.block, .jump = false, .playing = false, .position = 0 };
}

fn run(d: *Deck, ctx: *sig.Context, frames: usize) void {
    var left = frames;
    while (left != 0) {
        var block = @as([sig.block]sig.Pair, @splat(sig.both(0)));
        const n = @min(left, sig.block);
        d.mix(ctx, 0, block[0..n]);
        ctx.position += @as(f64, @floatFromInt(n)) * ctx.increment;
        ctx.performance = ctx.position;
        left -= n;
    }
}

test "DJ deck retains a recording until the callback gives it back" {
    var d = Deck{};
    defer d.deinit();
    var ctx = context(8000);
    const s = try record(8000);
    defer s.release();
    try d.load(alloc, s);
    d.set(.{});
    d.send(.toggle);
    run(&d, &ctx, 4000);
    try equal(0.5, d.status().seconds);
    try equal(2, s.refs);
    try d.load(alloc, null);
    d.collect();
    try equal(2, s.refs);
    run(&d, &ctx, 64);
    d.collect();
    try equal(1, s.refs);
    try expect(!d.awake());
}

const near = std.testing.expectApproxEqAbs;
fn prepare(d: *Deck, options: Deck.Settings) !void {
    const s = try record(8000);
    defer s.release();
    try d.load(alloc, s);
    d.set(options);
}

test "DJ deck launch respects split blocks, the live clock and exact beat boundaries" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{ .quantize = true });
    var ctx = context(8000);
    ctx.performance = 960 - 23 * ctx.increment;
    d.send(.{ .launch = 1.25 });
    run(&d, &ctx, 23);
    try expect(d.status().queued and !d.status().playing);
    ctx.performance = 960;
    var block: [64]sig.Pair = @splat(sig.both(0));
    d.mix(&ctx, 0, block[0..11]);
    try expect(block[0][0] > 0);
    try near(1.25 + 11.0 / 8000.0, d.status().seconds, 1e-10);
    d.send(.{ .play = false });
    run(&d, &ctx, 64);
    ctx.playing = true;
    ctx.position = 1920 - 17 * ctx.increment;
    d.send(.{ .launch = 2 });
    @memset(&block, sig.both(0));
    d.mix(&ctx, 9, block[9..38]);
    for (block[0..17]) |v| try equal(0, v[0]);
    try expect(block[17][0] > 0 and block[38][0] == 0);
    try near(2 + 21.0 / 8000.0, d.status().seconds, 1e-10);
    d.send(.{ .play = false });
    d.send(.{ .launch = 3 });
    ctx.position = 2400;
    run(&d, &ctx, 64);
    try expect(d.status().queued);
    ctx.jump = true;
    ctx.position = 3840;
    run(&d, &ctx, 64);
    try expect(!d.status().queued and !d.status().playing);
}

test "DJ deck SNAP uses the Link beat across local transport changes and split blocks" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{ .quantize = true });
    var ctx = context(8000);
    const step = ctx.increment;
    // The local position and free-running performance clock both begin on
    // a beat. Link's first beat is still 33 frames away.
    ctx.link_ticks = -33 * step;
    ctx.increment *= 0.98;
    d.send(.{ .launch = 1.25 });
    var out: [64]sig.Pair = @splat(sig.both(0));
    d.mix(&ctx, 0, out[0..8]);
    try expect(d.status().queued and !d.status().playing);
    ctx.playing = true;
    ctx.jump = true;
    ctx.link_ticks = -25 * step;
    d.mix(&ctx, 0, out[8..16]);
    try expect(d.status().queued);
    ctx.jump = false;
    ctx.playing = false;
    ctx.link_ticks = -17 * step;
    d.mix(&ctx, 0, out[16..25]);
    d.mix(&ctx, 9, out[25..]);
    for (out[0..33]) |v| try equal(0, v[0]);
    try expect(out[33][0] > 0 and !d.status().queued);
    try near(1.25 + 31.0 / 8000.0, d.status().seconds, 1e-10);
    try equal(0, ctx.performance);
}

test "DJ deck SNAP keeps a cue on the next beat through Link changes and honors a pause" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{ .quantize = true });
    var ctx = context(8000);
    ctx.performance = 120;
    d.send(.{ .launch = 2 });
    run(&d, &ctx, 1);
    for ([_]f64{ 96000 + 60, -9600 + 360, 96000 + 120 }) |at| {
        ctx.link_ticks = at;
        run(&d, &ctx, 1);
        try expect(d.status().queued and !d.status().playing);
    }
    ctx.link_ticks = -960 - 4 * ctx.increment;
    run(&d, &ctx, 5);
    try near(2 + 1.0 / 8000.0, d.status().seconds, 1e-10);
    ctx.link_ticks = -950;
    d.send(.{ .launch = 3 });
    run(&d, &ctx, 1);
    try expect(d.status().queued);
    ctx.link_ticks = null;
    ctx.performance = 960 - 4 * ctx.increment;
    run(&d, &ctx, 5);
    try near(3 + 1.0 / 8000.0, d.status().seconds, 1e-10);
    ctx.link_ticks = 240;
    d.send(.{ .launch = 1 });
    run(&d, &ctx, 1);
    try expect(d.status().queued);
    d.send(.{ .play = false });
    ctx.link_ticks = 960;
    run(&d, &ctx, 4);
    try expect(!d.status().queued and !d.status().playing);
}

test "DJ deck PHASE follows Link while the song rests and free speed stays independent" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{ .sync = true, .phase = true });
    var ctx = context(8000);
    ctx.link_ticks = 240;
    d.send(.toggle);
    run(&d, &ctx, 1);
    try near(1.03, d.status().speed, 1e-8);
    ctx.link_ticks = -240;
    ctx.playing = true;
    ctx.tempo = 150;
    run(&d, &ctx, 1);
    try near(1.25 * 0.97, d.status().speed, 1e-8);
    d.set(.{ .speed = 0.87 });
    run(&d, &ctx, 1);
    try near(0.87, d.status().speed, 1e-8);
}

test "DJ deck pitch fader and tempo sync share the source clock across rates" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{ .speed = 1.5 });
    var ctx = context(48000);
    d.send(.toggle);
    run(&d, &ctx, 24000);
    try near(0.75, d.status().seconds, 1e-8);
    d.set(.{ .bpm = 150, .sync = true });
    run(&d, &ctx, 48000);
    try near(1.55, d.status().seconds, 1e-8);
    try near(1.55, d.status().captured, 1e-8);
    d.send(.{ .jump = -1 });
    ctx.tempo = 150;
    run(&d, &ctx, 4800);
    try near(1.25, d.status().seconds, 1e-8);
    try near(0.1, d.status().captured, 1e-8);
    d.set(.{ .bpm = 150, .sync = true, .phase = true });
    ctx.performance = 0.5 * 960;
    run(&d, &ctx, 1);
    try near(1.03, d.status().speed, 1e-8);
    d.send(.{ .seek = 3.99 });
    run(&d, &ctx, 4096);
    try equal(4, d.status().seconds);
    try expect(!d.awake());
}

test "DJ deck rolls and scratching return to the moving slip head" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{});
    var ctx = context(8000);
    d.send(.{ .launch = 1 });
    d.send(.{ .roll = 0.5 });
    run(&d, &ctx, 5600);
    try near(1.2, d.status().seconds, 1e-10);
    try equal(0, d.status().captured);
    try equal(1, d.status().loop_start);
    try equal(0.5, d.status().loop_beats);
    try expect(d.status().rolling);
    d.send(.{ .roll = 0 });
    run(&d, &ctx, 800);
    try near(1.8, d.status().seconds, 1e-10);
    d.send(.{ .touch = true });
    d.send(.{ .jog = -0.2 });
    run(&d, &ctx, 1600);
    try expect(d.status().touching);
    try near(1.6, d.status().seconds, 1e-6);
    d.send(.{ .touch = false });
    run(&d, &ctx, 800);
    try near(2.1, d.status().seconds, 1e-10);
    try near(0.1, d.status().captured, 1e-10);
    d.set(.{ .slip = false });
    d.send(.{ .touch = true });
    d.send(.{ .jog = -0.2 });
    run(&d, &ctx, 1600);
    d.send(.{ .touch = false });
    run(&d, &ctx, 800);
    try near(2, d.status().seconds, 1e-6);
    d.send(.{ .loop = 1 });
    run(&d, &ctx, 8800);
    try expect(d.status().looping);
    try near(2.1, d.status().seconds, 1e-6);
    try near(0.1, d.status().captured, 1e-6);
    d.send(.{ .loop = 0 });
    run(&d, &ctx, 4800);
    try near(2.7, d.status().seconds, 1e-6);
}

test "DJ deck cue is pre-fader and cannot leak into the main bus" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{});
    var ctx = context(8000);
    run(&d, &ctx, 64);
    const sides = try alloc.create(sig.Sides);
    defer alloc.destroy(sides);
    sides.* = .{ .count = 2 };
    sides.begin(128);
    sides.at = 32;
    ctx.sides = sides;
    ctx.cues[0] = 1;
    d.set(.{ .cross = 1, .side = .left, .cue = true });
    d.send(.toggle);
    var block: [64]sig.Pair = @splat(sig.both(0.25));
    d.mix(&ctx, 7, block[7..]);
    for (block) |v| try equal(0.25, v[0]);
    const cue = sides.of(1).?;
    try equal(0, cue[38][0]);
    try equal(1, cue[95][0]);
    try equal(-1, cue[95][1]);
    try equal(0, cue[96][0]);
    ctx.cues[0] = 0;
    d.mix(&ctx, 0, &block);
    try equal(2, sides.used);
    d.set(.{ .level = 0.5 });
    run(&d, &ctx, 4000);
    d.mix(&ctx, 0, block[3..]);
    for (block[3..]) |v| {
        try equal(0.75, v[0]);
        try equal(-0.25, v[1]);
    }
    for (0..101) |i| {
        const x = @as(f32, @floatFromInt(i)) / 100;
        const a = (Deck.Settings{ .side = .left, .cross = x }).gain();
        const b = (Deck.Settings{ .side = .right, .cross = x }).gain();
        try near(1, a * a + b * b, 0.000001);
    }
}

test "DJ deck controls do not survive a record change or a dropped release" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{});
    const s = d.sound.?;
    d.send(.{ .launch = 1 });
    try d.load(alloc, s);
    var ctx = context(8000);
    run(&d, &ctx, 64);
    try expect(!d.status().playing and d.status().seconds == 0);
    d.set(.{ .speed = std.math.nan(f64), .cross = std.math.inf(f32) });
    try equal(1, d.settings.speed);
    d.send(.{ .seek = std.math.inf(f64) });
    d.send(.toggle);
    d.send(.{ .touch = true });
    run(&d, &ctx, 64);
    for (0..64) |_| d.send(.{ .jog = 0.001 });
    d.send(.{ .touch = false });
    run(&d, &ctx, 64);
    try expect(d.status().dropped > 0 and !d.status().touching and !d.status().playing);
    try equal(64.0 / 8000.0, d.status().seconds); // slip advanced for one block
}

test "DJ deck key lock keeps stereo pitch at multiple rates and bounded extremes" {
    const src = 44100;
    const data = try alloc.alloc(sig.Pair, src * 3);
    for (data, 0..) |*p, i| {
        const v: f32 = @floatCast(0.6 * @sin(2.0 * std.math.pi * 440 * @as(f64, @floatFromInt(i)) / src));
        p.* = .{ v, -v };
    }
    const s = try Sound.init(alloc, "tone", src, data);
    defer s.release();
    for ([_]usize{ 44100, 48000, 96000 }) |rate| {
        var ctx = context(@floatFromInt(rate));
        for ([_]f64{ 0.5, 0.8, 1.25, 2 }) |speed| {
            var d = Deck{};
            defer d.deinit();
            try d.load(alloc, s);
            d.set(.{ .speed = speed, .lock = true });
            d.send(.toggle);
            var last: f32 = 0;
            var crossings: usize = 0;
            var left = rate;
            while (left > 0) {
                const n = @min(left, 61);
                var block: [61]sig.Pair = @splat(sig.both(0));
                d.mix(&ctx, 0, block[0..n]);
                for (block[0..n]) |v| {
                    if (v[0] > 0 and last <= 0) crossings += 1;
                    // Both sides go through the same transform, up to rounding.
                    try near(v[0], -v[1], 1e-6);
                    last = v[0];
                }
                left -= n;
            }
            try near(440, @as(f64, @floatFromInt(crossings)), 3);
            try near(speed, d.status().seconds, 1e-8);
            try equal(0, d.status().fallback);
            try expect(d.status().locked);
            d.set(.{ .lock = true, .speed = 2.5 });
            run(&d, &ctx, 61);
            try expect(!d.status().locked);
            try equal(61, d.status().fallback);
        }
    }
}

test "DJ deck key lock pins a sparse transient to one output sample" {
    const data = try alloc.alloc(sig.Pair, 48000);
    @memset(data, sig.both(0));
    data[12480] = .{ 0.8, -0.8 };
    const s = try Sound.init(alloc, "pulse", 48000, data);
    defer s.release();
    for ([_]f64{ 0.8, 1.25 }) |speed| {
        var d = Deck{};
        defer d.deinit();
        try d.load(alloc, s);
        d.set(.{ .speed = speed, .lock = true });
        d.send(.toggle);
        const ctx = context(48000);
        var pulses: usize = 0;
        for (0..400) |k| {
            var block: [64]sig.Pair = @splat(sig.both(0));
            d.mix(&ctx, 0, &block);
            for (block, 0..) |v, i| if (@abs(v[0]) > 0.01) {
                pulses += 1;
                try equal(@as(usize, @intFromFloat(@round(12480 / speed))), k * 64 + i);
                try near(0.8, v[0], 0.001);
            };
        }
        try equal(1, pulses);
    }
}

test "DJ deck shortening a loop keeps beat one and a roll returns to it" {
    var d = Deck{};
    defer d.deinit();
    try prepare(&d, .{});
    var ctx = context(8000);
    d.send(.{ .launch = 0.5 });
    d.send(.{ .loop = 4 });
    run(&d, &ctx, 10000);
    d.send(.{ .loop = 2 });
    run(&d, &ctx, 800);
    try equal(0.5, d.status().loop_start);
    try equal(2, d.status().loop_beats);
    try near(0.85, d.status().seconds, 1e-8);
    d.send(.{ .roll = 0.25 });
    run(&d, &ctx, 7200);
    d.send(.{ .roll = 0 });
    run(&d, &ctx, 400);
    try expect(d.status().looping);
    try near(0.8, d.status().seconds, 1e-8);
    d.send(.{ .touch = true });
    d.send(.{ .jog = -0.25 });
    run(&d, &ctx, 8000);
    d.send(.{ .touch = false });
    run(&d, &ctx, 400);
    try expect(d.status().looping);
    try near(0.85, d.status().seconds, 1e-8);
}

test "DJ deck concurrent loads, commands and collection keep both recordings alive" {
    const Reader = struct {
        fn runDeck(deck: *Deck, done: *std.atomic.Value(bool)) void {
            var ctx = context(8000);
            while (!done.load(.acquire)) run(deck, &ctx, 64);
        }
    };
    const a = try record(8000);
    defer a.release();
    const b = try record(8000);
    defer b.release();
    var d = Deck{};
    defer d.deinit();
    var done = std.atomic.Value(bool).init(false);
    const reader = try std.Thread.spawn(.{}, Reader.runDeck, .{ &d, &done });
    {
        defer {
            done.store(true, .release);
            reader.join();
        }
        for (0..2000) |i| {
            try d.load(alloc, if (i % 2 == 0) a else b);
            d.set(.{ .sync = true, .cue = i % 3 == 0 });
            d.send(.{ .launch = 0.5 });
            d.send(.{ .jog = -0.003 });
            _ = d.status();
            d.collect();
        }
    }
    try d.load(alloc, null);
    var ctx = context(8000);
    run(&d, &ctx, 64);
    d.collect();
    try equal(1, a.refs);
    try equal(1, b.refs);
}

test "DJ deck loops with key lock without a click" {
    for ([_]f32{ 48000, 44100 }) |rate| {
        const data = try alloc.alloc(sig.Pair, @intFromFloat(rate * 8));
        for (data, 0..) |*p, i| p.* = sig.both(@floatCast(0.5 * @sin(2 * std.math.pi * 200 * @as(f64, @floatFromInt(i)) / rate)));
        const a = try Sound.init(alloc, "tone", rate, data);
        defer a.release();
        for ([_]f64{ 0.8, 0.92, 1, 1.08 }) |speed| {
            var d = Deck{};
            defer d.deinit();
            try d.load(alloc, a);
            d.set(.{ .bpm = 124.7, .speed = speed, .lock = true });
            d.send(.{ .launch = 1 });
            d.send(.{ .loop = 1 });
            var ctx = context(48000);
            var last: f32 = 0;
            for (0..7500) |_| {
                var out: [64]sig.Pair = @splat(sig.both(0));
                d.mix(&ctx, 0, &out);
                for (out) |x| {
                    try expect(@abs(x[0] - last) < 0.08);
                    last = x[0];
                }
            }
        }
    }
}
test "DJ deck goes on playing when the jog wheel sends more than fits" {
    const data = try alloc.alloc(sig.Pair, 48000 * 4);
    @memset(data, sig.both(0.5));
    const a = try Sound.init(alloc, "flat", 48000, data);
    defer a.release();
    var d = Deck{};
    defer d.deinit();
    try d.load(alloc, a);
    d.set(.{});
    var ctx = context(48000);
    var out: [64]sig.Pair = @splat(sig.both(0));
    d.send(.toggle);
    d.mix(&ctx, 0, &out);
    for (0..70) |_| d.send(.{ .jog = 0.002 });
    d.mix(&ctx, 0, &out);
    try expect(d.status().playing);
}
test "DJ scratch begins without a step in level" {
    const data = try alloc.alloc(sig.Pair, 48000 * 4);
    @memset(data, sig.both(0.5));
    const a = try Sound.init(alloc, "flat", 48000, data);
    defer a.release();
    for ([_]f64{ 1, 12, 36 }) |pixels| {
        var d = Deck{};
        defer d.deinit();
        try d.load(alloc, a);
        d.set(.{});
        var ctx = context(48000);
        d.send(.{ .seek = 2 });
        d.send(.{ .touch = true });
        var last: f32 = 0;
        var most: f32 = 0;
        for (0..60) |k| {
            if (k == 40) d.send(.{ .jog = -pixels / 180 });
            var out: [64]sig.Pair = @splat(sig.both(0));
            d.mix(&ctx, 0, &out);
            for (out) |x| {
                try expect(@abs(x[0] - last) < 0.03);
                last = x[0];
                most = @max(most, last);
            }
        }
        try expect(most > 0.2);
    }
}

test "DJ deck keeps a song that speeds up and slows down in time, and counts its beats" {
    const Pin = @import("../rack/pins.zig").Pin;
    var d = Deck{};
    defer d.deinit();
    const data = try alloc.alloc(sig.Pair, 20 * 48000);
    @memset(data, .{ 0.1, 0.1 });
    const snd = try Sound.init(alloc, "band", 48000, data);
    try d.load(alloc, snd);
    snd.release();
    // 32 beats at 120 on average, but some are longer than others.
    var pins: [33]Pin = undefined;
    var frame: i64 = 4800;
    for (&pins, 0..) |*p, i| {
        p.* = .{ .frame = frame, .at = @floatFromInt(4800 + 24000 * i) };
        frame += if (i % 8 < 4) 23000 else 25000;
    }
    d.set(.{ .bpm = 120, .anchor = 0.1, .sync = true, .quantize = true });
    try d.pin(alloc, &pins);
    const r = d.ruler().?;
    try near(4, r.beatAt(@floatFromInt(pins[4].frame)), 1e-9);
    try near(@as(f64, @floatFromInt(pins[9].frame)), r.frameAt(9), 1e-6);
    // The song goes at 126, so its beats are 22857 frames long.
    var ctx = context(48000);
    ctx.tempo = 126;
    ctx.increment = 126.0 / 60.0 * 960 / 48000.0;
    d.send(.{ .seek = 0.1 });
    d.send(.toggle);
    for (0..10) |k| {
        run(&d, &ctx, 2 * 22857);
        try near(r.frameAt(@floatFromInt(2 * (k + 1))), d.status().seconds * 48000, 120);
    }
    // Four beats back are four beats there, however long they are.
    const before = r.beatAt(d.status().seconds * 48000);
    d.send(.{ .jump = -4 });
    run(&d, &ctx, 1);
    try near(before - 4, r.beatAt(d.status().seconds * 48000), 1e-3);
    d.send(.{ .loop = 4 });
    run(&d, &ctx, 1);
    const x = d.status();
    try near(4, x.loop_beats, 1e-6);
    try near(@round(r.beatAt(x.loop_start * 48000)), r.beatAt(x.loop_start * 48000), 1e-3);
    try near(4, r.beatAt(x.loop_end * 48000) - r.beatAt(x.loop_start * 48000), 1e-6);
    // Another record has its own beats, and nothing of these is left.
    const other = try record(48000);
    defer other.release();
    try d.load(alloc, other);
    try expect(d.pins == null);
    run(&d, &ctx, 1);
    try equal(0, d.head.pins.len);
}
