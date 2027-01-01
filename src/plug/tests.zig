const std = @import("std");
const Core = @import("core.zig");
const Shelf = @import("shelf.zig");
const Module = @import("../rack/module.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn plays(c: *Core, song: Core.Song, frames: usize, in: ?*const [2][512]f32) !f32 {
    var out: [2][512]f32 = undefined;
    var peak: f32 = 0;
    var beat = song.beat orelse 0;
    var left = frames;
    while (left > 0) {
        const n = @min(left, 512);
        c.run(n, .{ .playing = song.playing, .beat = beat, .tempo = song.tempo }, if (in) |x| &.{ &x[0], &x[1] } else &.{}, &.{ &out[0], &out[1] });
        for (out) |ch| for (ch[0..n]) |x| {
            try expect(std.math.isFinite(x));
            peak = @max(peak, @abs(x));
        };
        beat += @as(f64, @floatFromInt(n)) / 48000 * song.tempo / 60;
        left -= n;
    }
    return peak;
}
const parts = 8;
/// Every plug-in starts, is heard, and comes back from what it has saved.
fn tour(comptime share: usize) !void {
    var in: [2][512]f32 = undefined;
    var random = std.Random.DefaultPrng.init(5);
    var quiet = false;
    for (&in) |*c| for (c) |*x| {
        x.* = (random.random().float(f32) - 0.5) * 0.5;
    };
    for (Shelf.all, 0..) |*d, number| {
        if (number % parts != share) continue;
        errdefer std.debug.print("{s}\n", .{d.word});
        const c = try Core.create(alloc, d, 48000);
        defer c.destroy();
        if (d.sort == .synth or d.sort == .sampler) {
            const voices = for (c.params) |*p| {
                const index = Module.voiceIndex(d.part(p.part).?) orelse continue;
                if (p.index == index) break p.about;
            } else return error.MissingVoiceControl;
            const required: i32 = if (d.item == .kind and d.item.kind == .cl1_morph) Module.Cl1Morph.capacity else 8;
            try expect(voices.min <= 1 and voices.max >= required);
        }
        for (c.params, 0..) |*p, i| {
            for (c.params[0..i]) |*q| if (p.id == q.id) {
                std.debug.print("{s} and {s}\n", .{ p.name.text(), q.name.text() });
                return error.Twice;
            };
            var buf: [16]u8 = undefined;
            try expect(c.say(i, c.shareOf(i), &buf).len > 0);
        }
        // Low and high, for whatever drum is where.
        if (d.instrument()) for ([_]u7{ 36, 38, 42, 60 }) |k| c.note(10, true, 0, k, 0.9);
        const peak = try plays(c, .{ .playing = true }, 48000, &in);
        if (peak < 0.001) {
            std.debug.print("{s} is silent\n", .{d.word});
            quiet = true;
        }
        for (0..c.params.len) |k| c.set(k, random.random().float(f32));
        const text = try c.save(alloc);
        defer alloc.free(text);
        const other = try Core.create(alloc, d, 44100);
        defer other.destroy();
        try other.load(text);
        for (c.params, c.told, other.told) |*p, *a, *b| if (a.load(.monotonic) != b.load(.monotonic)) {
            std.debug.print("{s}: {d} became {d}\n", .{ p.name.text(), a.load(.monotonic), b.load(.monotonic) });
            return error.Changed;
        };
    }
    if (quiet) return error.Silent;
}
test "the plug-ins of share 0 start, are heard, and come back from what they have saved" {
    try tour(0);
}
test "the plug-ins of share 1 start, are heard, and come back from what they have saved" {
    try tour(1);
}
test "the plug-ins of share 2 start, are heard, and come back from what they have saved" {
    try tour(2);
}
test "the plug-ins of share 3 start, are heard, and come back from what they have saved" {
    try tour(3);
}
test "the plug-ins of share 4 start, are heard, and come back from what they have saved" {
    try tour(4);
}
test "the plug-ins of share 5 start, are heard, and come back from what they have saved" {
    try tour(5);
}
test "the plug-ins of share 6 start, are heard, and come back from what they have saved" {
    try tour(6);
}
test "the plug-ins of share 7 start, are heard, and come back from what they have saved" {
    try tour(7);
}
test "with nothing to do an effect hands on what comes, at any length of a buffer" {
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    const c = try Core.create(alloc, Shelf.byWord("utility").?, 48000);
    defer c.destroy();
    var in: [2][700]f32 = undefined;
    var out: [2][700]f32 = undefined;
    // The gain of the channel glides to where it is.
    _ = try plays(c, .{}, 24000, null);
    for (0..60) |_| {
        const n = 1 + r.uintLessThan(usize, 700);
        for (&in) |*x| for (x) |*y| {
            y.* = r.float(f32) * 4 - 2;
        };
        c.run(n, .{}, &.{ &in[0], &in[1] }, &.{ &out[0], &out[1] });
        for (in, out) |a, b| for (a[0..n], b[0..n]) |x, y| try std.testing.expectApproxEqAbs(x, y, 0.0001);
    }
    // The same place for both, as many hosts do it.
    const was = in;
    c.run(700, .{}, &.{ &in[0], &in[1] }, &.{ &in[0], &in[1] });
    for (in, was) |a, b| for (a, b) |x, y| try std.testing.expectApproxEqAbs(x, y, 0.0001);
}
test "host voice counts change during playback and survive state recall" {
    for ([_][]const u8{ "sh101", "reef", "grain", "bison", "cl1_morph" }) |word| {
        const d = Shelf.byWord(word).?;
        const c = try Core.create(alloc, d, 48000);
        defer c.destroy();
        const k = for (c.params, 0..) |p, i| {
            if (std.mem.eql(u8, p.about.name, "VOICES")) break i;
        } else return error.MissingVoiceControl;
        const p = &c.params[k];
        const capacity: i32 = if (std.mem.eql(u8, word, "cl1_morph")) Module.Cl1Morph.capacity else 8;
        try equal(capacity, p.about.max);
        try equal(@as(u32, @intCast(capacity - p.about.min)), p.steps());
        const m = c.module(p.part).?;
        const mono = m.shareAt(p.index, 1);
        c.set(k, mono);
        try equal(1, m.get(p.index));
        c.note(0, true, 0, 58, 0.5);
        c.turn(64, k, 1);
        _ = try plays(c, .{}, 256, null);
        try equal(capacity, m.get(p.index));
        const saved = try c.save(alloc);
        defer alloc.free(saved);
        c.set(k, mono);
        try c.load(saved);
        try equal(capacity, c.module(p.part).?.get(p.index));
    }
}
test "a key begins on its frame, wherever the buffers end" {
    var first: ?usize = null;
    for ([_]usize{ 1000, 64, 333, 1 }) |size| {
        const c = try Core.create(alloc, Shelf.byWord("sh101").?, 48000);
        defer c.destroy();
        const at = 777;
        var done: usize = 0;
        var began: ?usize = null;
        var out: [2][1000]f32 = undefined;
        while (done < 4000) : (done += size) {
            if (at >= done and at < done + size) c.note(at - done, true, 0, 60, 1);
            c.run(size, .{}, &.{}, &.{ &out[0], &out[1] });
            for (out[0][0..size], done..) |x, i| if (began == null and @abs(x) > 0.0001) {
                began = i;
            };
        }
        try expect(began.? >= at and began.? < at + 200);
        // A block ends with the buffer, so that is not the same to the last frame.
        if (first) |f| try expect(@max(f, began.?) - @min(f, began.?) <= 4) else first = began;
    }
}
test "the host turns a knob between its steps, and a hand in the window is told to the host" {
    const c = try Core.create(alloc, Shelf.byWord("utility").?, 48000);
    defer c.destroy();
    const Heard = struct {
        log: [64]u8 = undefined,
        n: usize = 0,
        share: f32 = 0,
        k: usize = 0,
        fn put(x: *anyopaque, ch: u8, k: usize) void {
            const h: *@This() = @ptrCast(@alignCast(x));
            h.log[h.n] = ch;
            h.n += 1;
            h.k = k;
        }
        fn hold(x: *anyopaque, k: usize) void {
            put(x, '(', k);
        }
        fn turn(x: *anyopaque, k: usize, v: f32) void {
            put(x, 't', k);
            const h: *@This() = @ptrCast(@alignCast(x));
            h.share = v;
        }
        fn let(x: *anyopaque, k: usize) void {
            put(x, ')', k);
        }
        fn renewed(x: *anyopaque) void {
            put(x, 'n', 0);
        }
        fn changed(x: *anyopaque) void {
            put(x, 'c', 0);
        }
        fn late(x: *anyopaque) void {
            put(x, 'l', 0);
        }
    };
    var h = Heard{};
    c.pulse(false);
    c.host = .{ .context = &h, .hold = &Heard.hold, .turn = &Heard.turn, .leave = &Heard.let, .renewed = &Heard.renewed, .changed = &Heard.changed, .late = &Heard.late };
    const k = for (c.params, 0..) |*p, i| {
        if (p.steps() == 0) break i;
    } else unreachable;
    const p = &c.params[k];
    const m = c.module(0).?;
    // A third of a step.
    const step = m.shareAt(p.index, @floatFromInt(p.about.min + 7)) - m.shareAt(p.index, @floatFromInt(p.about.min + 6));
    const share = m.shareAt(p.index, @floatFromInt(p.about.min + 6)) + step / 3;
    c.turn(10, k, share);
    _ = try plays(c, .{}, 512, null);
    try equal(p.about.min + 6, m.get(p.index));
    try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(p.about.min)) + 6.333, m.heard(p.index), 0.01);
    try std.testing.expectApproxEqAbs(share, c.shareOf(k), 0.00001);
    // The host knows that by itself.
    c.pulse(false);
    try equal(0, h.n);
    // After a while it rests on the whole value.
    _ = try plays(c, .{}, 60000, null);
    try equal(@as(f32, @floatFromInt(p.about.min + 6)), m.heard(p.index));
    // Somebody turns it in the window, holds it and lets go.
    m.set(p.index, p.about.min + 20);
    c.pulse(true);
    m.set(p.index, p.about.min + 21);
    c.pulse(true);
    c.pulse(false);
    try std.testing.expectEqualStrings("(tt)", h.log[0..4]);
    try equal(k, h.k);
    try std.testing.expectApproxEqAbs(m.shareAt(p.index, @floatFromInt(p.about.min + 21)), h.share, 0.00001);
    // The switch goes both ways as well.
    h.n = 0;
    c.turn(0, c.params.len, 1);
    _ = try plays(c, .{}, 512, null);
    try expect(m.off.load(.monotonic));
    c.pulse(false);
    try equal(0, h.n);
    m.off.store(false, .monotonic);
    c.pulse(false);
    try std.testing.expectEqualStrings("(t)", h.log[0..3]);
    try equal(c.params.len, h.k);
}
test "a gate listens to its side as soon as something is there, and that is saved" {
    const c = try Core.create(alloc, Shelf.byWord("gate").?, 48000);
    defer c.destroy();
    var loud: [512]f32 = undefined;
    for (&loud, 0..) |*x, i| x.* = @sin(@as(f32, @floatFromInt(i)) * 0.1);
    const still: [512]f32 = @splat(0);
    var out: [2][512]f32 = undefined;
    const peak = struct {
        fn f(x: *const [2][512]f32) f32 {
            var v: f32 = 0;
            for (x[0]) |y| v = @max(v, @abs(y));
            return v;
        }
    }.f;
    // Silence at the side is no side.
    for (0..100) |_| c.run(512, .{}, &.{ &loud, &loud, &still, &still }, &.{ &out[0], &out[1] });
    try expect(peak(&out) > 0.5);
    c.run(512, .{}, &.{ &loud, &loud, &loud, &loud }, &.{ &out[0], &out[1] });
    // From now on silence there closes it.
    for (0..200) |_| c.run(512, .{}, &.{ &loud, &loud, &still, &still }, &.{ &out[0], &out[1] });
    try expect(peak(&out) < 0.1);
    const text = try c.save(alloc);
    defer alloc.free(text);
    const other = try Core.create(alloc, c.device, 48000);
    defer other.destroy();
    try other.load(text);
    try expect(other.sided.load(.monotonic));
}
test "what is saved by another plug-in or damaged changes nothing" {
    const c = try Core.create(alloc, Shelf.byWord("echo").?, 48000);
    defer c.destroy();
    const other = try Core.create(alloc, Shelf.byWord("reverb").?, 48000);
    defer other.destroy();
    const wrong = try other.save(alloc);
    defer alloc.free(wrong);
    const right = try c.save(alloc);
    defer alloc.free(right);
    const s = c.session;
    try std.testing.expectError(error.NotAProject, c.load(wrong));
    try std.testing.expectError(error.NotAProject, c.load(""));
    // The word of this one, and the song of that one.
    const cut = std.mem.findScalarPos(u8, wrong, 19, '\n').?;
    const mixed = try std.mem.concat(alloc, u8, &.{ "Symbiosis device 1\necho", wrong[cut..] });
    defer alloc.free(mixed);
    try std.testing.expectError(error.NotAProject, c.load(mixed));
    var random = std.Random.DefaultPrng.init(3);
    for (0..60) |_| {
        const bad = try alloc.dupe(u8, right);
        defer alloc.free(bad);
        for (0..3) |_| bad[random.random().uintLessThan(usize, bad.len)] = random.random().int(u8);
        // Either it is taken as a whole or not at all.
        c.load(bad) catch {};
        _ = try plays(c, .{ .playing = true }, 700, null);
        try expect(c.module(0).?.kind == .echo);
    }
    try expect(c.session == s);
    try c.load(right);
}
test "the song of the host leads, wherever it jumps and however it goes" {
    var random = std.Random.DefaultPrng.init(11);
    const r = random.random();
    var in: [2][512]f32 = undefined;
    for (&in) |*x| for (x) |*y| {
        y.* = r.float(f32) - 0.5;
    };
    for ([_][]const u8{ "echo", "auto_pan", "beat_repeat", "twin_delay", "undertow", "sh101", "grain", "katydid", "ricochet", "flecks" }) |word| {
        errdefer std.debug.print("{s}\n", .{word});
        const c = try Core.create(alloc, Shelf.byWord(word).?, 48000);
        defer c.destroy();
        for (0..60) |_| {
            for (0..3) |_| c.turn(r.uintLessThan(usize, 512), r.uintLessThan(usize, c.params.len + 1), r.float(f64));
            c.message(r.uintLessThan(usize, 100), .{ 0x80 | r.int(u8), r.int(u7), r.int(u7) });
            const odd = [_]f64{ std.math.nan(f64), std.math.inf(f64), -4, 0, 1e9 };
            const song = Core.Song{ .playing = r.boolean(), .beat = if (r.uintLessThan(u8, 4) == 0) odd[r.uintLessThan(usize, odd.len)] else r.float(f64) * 400 - 20, .tempo = if (r.uintLessThan(u8, 6) == 0) odd[r.uintLessThan(usize, odd.len)] else 20 + r.float(f64) * 400 };
            _ = try plays(c, song, 1 + r.uintLessThan(usize, 3000), &in);
        }
        c.silence();
        _ = try plays(c, .{}, 512, null);
        for (c.down) |x| try equal(0, x);
        // While it stands, the engine is at the beat of the host.
        _ = try plays(c, .{ .playing = true, .beat = 16, .tempo = 90 }, 512, &in);
        try std.testing.expectApproxEqAbs(@as(f64, 16 * 960 + 512 * 90 * 16.0 / 48000.0), c.session.engine.where().?, 0.1);
    }
}
test "an instrument follows whoever leads the tuning in another program" {
    const Mts = @import("../rack/mts.zig");
    if (Mts.part != .client) return error.SkipZigTest;
    const F = Mts.Fake;
    F.begin();
    defer F.begin();
    const c = try Core.create(alloc, Shelf.byWord("sh101").?, 48000);
    try expect(F.clients == 1);
    const other = try Core.create(alloc, c.device, 48000);
    try expect(F.clients == 1);
    const e = &c.session.engine;
    _ = try plays(c, .{}, 8192, null);
    try equal(0, e.tuned.off[60]);
    F.master = true;
    F.hertz[60] = 270;
    F.filtered[61] = true;
    _ = try plays(c, .{}, 8192, null);
    try std.testing.expectApproxEqRel(270, e.tuned.hertz(60), 1e-5);
    try expect(!e.tuned.plays(61));
    // The other one is at its own pace.
    try equal(0, other.session.engine.tuned.off[60]);
    _ = try plays(other, .{}, 8192, null);
    try std.testing.expectApproxEqRel(270, other.session.engine.tuned.hertz(60), 1e-5);
    F.master = false;
    _ = try plays(c, .{}, 8192, null);
    try expect(e.tuned.off[60] == 0 and e.tuned.plays(61));
    other.destroy();
    try expect(F.clients == 1);
    c.destroy();
    try expect(F.clients == 0);
}
test "an Audio Unit says that its values have words, and a host that asks gets them" {
    if (comptime @import("builtin").os.tag != .macos) return error.SkipZigTest;
    const visit = @import("visit.zig");
    const common = @import("../rack/plugin/common.zig");
    // Lists of the host go with this. The plug-ins have a memory of their own.
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "utility", "sh101", "gate" }) |word| {
        const d = Shelf.byWord(word).?;
        var desk = common.Desk{};
        const x = try visit.unitOf(a, d, &desk);
        defer x.close();
        // Another one of the same kind, to know what the words should be.
        const c = try Core.create(a, d, 48000);
        defer c.destroy();
        const all = try x.survey();
        var worded: usize = 0;
        for (all, 0..) |*q, i| {
            const k = c.indexOf(q.id) orelse continue;
            var buf: [16]u8 = undefined;
            const want = c.say(k, c.shareOf(k), &buf);
            errdefer std.debug.print("{s} of {s}: {s}\n", .{ q.name.text(), word, want });
            try expect(want.len > 0);
            try std.testing.expectEqualStrings(want, x.says(i, x.value(i)).text());
            worded += 1;
        }
        try equal(c.params.len, worded);
    }
}

test "keys from a thread that does not play begin on their frame, and keep their order" {
    const d = Shelf.byWord("sh101").?;
    const direct = try Core.create(alloc, d, 48000);
    defer direct.destroy();
    const posted = try Core.create(alloc, d, 48000);
    defer posted.destroy();
    var out: [2][2][512]f32 = undefined;
    var peak: f32 = 0;
    for (0..8) |block| {
        if (block == 1) {
            direct.message(300, .{ 0x90, 60, 127 });
            posted.post(300, .{ 0x90, 60, 127 });
            // Nothing happens before the buffer.
            try equal(0, posted.down[0]);
        }
        direct.run(512, .{}, &.{}, &.{ &out[0][0], &out[0][1] });
        posted.run(512, .{}, &.{}, &.{ &out[1][0], &out[1][1] });
        for (0..2) |ch| try std.testing.expectEqualSlices(f32, &out[0][ch], &out[1][ch]);
        for (out[1][0]) |v| peak = @max(peak, @abs(v));
        if (block == 0) try equal(0, peak);
    }
    try expect(peak > 0.001);
    try equal(@as(u128, 1) << 60, posted.down[0]);
    // A key, then the wish for silence, then another key: only the last one stays down.
    posted.post(0, .{ 0x90, 62, 100 });
    posted.calm();
    posted.post(5, .{ 0x90, 64, 100 });
    // A buffer without frames only turns knobs.
    posted.run(0, .{}, &.{}, &.{});
    try expect(!posted.mail.empty());
    posted.run(64, .{}, &.{}, &.{ &out[1][0], &out[1][1] });
    try equal(@as(u128, 1) << 64, posted.down[0]);
    try expect(posted.mail.empty());
    // Another rate leaves nothing of what was said before.
    posted.post(0, .{ 0x90, 70, 100 });
    try posted.prepare(44100);
    posted.run(64, .{}, &.{}, &.{ &out[1][0], &out[1][1] });
    try equal(0, posted.down[0]);
}

test "two threads send keys and silence while a third one plays, and no key stays down" {
    const c = try Core.create(alloc, Shelf.byWord("sh101").?, 48000);
    defer c.destroy();
    const Hand = struct {
        fn keys(x: *Core, quit: *std.atomic.Value(bool)) void {
            var i: usize = 0;
            while (!quit.load(.acquire)) : (i += 1) {
                const pitch: u8 = @intCast(36 + i % 48);
                x.post(i % 64, .{ 0x90, pitch, 100 });
                x.post(i % 64, .{ 0x80, pitch, 0 });
            }
        }
        fn rests(x: *Core, quit: *std.atomic.Value(bool)) void {
            while (!quit.load(.acquire)) x.calm();
        }
    };
    var quit = std.atomic.Value(bool).init(false);
    var out: [2][256]f32 = undefined;
    {
        const a = try std.Thread.spawn(.{}, Hand.keys, .{ c, &quit });
        const b = try std.Thread.spawn(.{}, Hand.rests, .{ c, &quit });
        defer {
            quit.store(true, .release);
            a.join();
            b.join();
        }
        for (0..300) |_| {
            c.run(256, .{}, &.{}, &.{ &out[0], &out[1] });
            for (out) |ch| for (ch) |v| try expect(std.math.isFinite(v));
        }
    }
    // What still waits, and then silence for certain.
    c.run(256, .{}, &.{}, &.{ &out[0], &out[1] });
    c.calm();
    c.run(256, .{}, &.{}, &.{ &out[0], &out[1] });
    for (c.down) |keys| try equal(0, keys);
    try expect(c.mail.empty() and c.count == 0);
}

test "CL1 Repeat host recalls controls without restoring captured audio" {
    const device = Shelf.byWord("cl1_repeat") orelse return error.NoRepeat;
    try expect(!device.instrument());
    const c = try Core.create(alloc, device, 48000);
    defer c.destroy();
    var in: [2][512]f32 = @splat(@splat(0.25));
    var mode: ?usize = null;
    for (c.params, 0..) |*p, i| {
        if (std.mem.eql(u8, p.about.name, "MODE")) mode = i;
        if (std.mem.eql(u8, p.about.name, "BAND")) c.set(i, 0.2);
    }
    try expect(mode != null);
    try expect(try plays(c, .{ .playing = true }, 12000, &in) > 0.1);
    c.set(mode.?, 2.0 / 3.0);
    in = @splat(@splat(0));
    try expect(try plays(c, .{ .playing = true, .beat = 0.5 }, 12000, &in) > 0.05);
    const bytes = try c.save(alloc);
    defer alloc.free(bytes);
    const restored = try Core.create(alloc, device, 44100);
    defer restored.destroy();
    try restored.load(bytes);
    try equal(c.shareOf(mode.?), restored.shareOf(mode.?));
    try equal(@as(f32, 0), try plays(restored, .{ .playing = true }, 12000, &in));
    c.set(mode.?, 0);
    try equal(@as(f32, 0), try plays(c, .{ .playing = true, .beat = 1 }, 12000, &in));
}

test "CL1 Repeat keeps a tempo-only host moving and respects an explicit seek to zero" {
    const c = try Core.create(alloc, Shelf.byWord("cl1_repeat").?, 48000);
    defer c.destroy();
    var in: [2][120]f32 = @splat(@splat(0.25));
    var out: [2][120]f32 = undefined;
    // The host reports playback and tempo but no position. At 120 BPM, one
    // sixteenth note is 50 of these buffers. Simulate the effect's All band.
    for (c.params, 0..) |p, k| {
        if (std.mem.eql(u8, p.about.name, "BAND")) c.turn(0, k, 0.2);
    }
    for (0..50) |_| c.run(120, .{ .playing = true }, &.{ &in[0], &in[1] }, &.{ &out[0], &out[1] });
    for (c.params, 0..) |p, k| {
        if (std.mem.eql(u8, p.about.name, "MODE")) c.turn(0, k, 2.0 / 3.0);
    }
    in = @splat(@splat(0));
    for (0..4) |_| c.run(120, .{ .playing = true }, &.{ &in[0], &in[1] }, &.{ &out[0], &out[1] });
    try expect(out[0][60] > 0.1);
    try equal(@as(f32, 0), try plays(c, .{ .playing = true, .beat = 0 }, 6000, null));
}

test "CL1 Repeat CLAP and Audio Unit resets clear a frozen slice without changing Hold" {
    for ([_]bool{ false, true }) |queued| {
        const c = try Core.create(alloc, Shelf.byWord("cl1_repeat").?, 48000);
        defer c.destroy();
        var in: [2][512]f32 = @splat(@splat(0.25));
        var mode: ?usize = null;
        for (c.params, 0..) |p, k| {
            if (std.mem.eql(u8, p.about.name, "BAND")) c.turn(0, k, 0.2);
            if (std.mem.eql(u8, p.about.name, "MODE")) mode = k;
        }
        _ = try plays(c, .{ .playing = true, .beat = 0 }, 6000, &in);
        c.turn(0, mode.?, 2.0 / 3.0);
        in = @splat(@splat(0));
        try expect(try plays(c, .{ .playing = true, .beat = 0.25 }, 6000, &in) > 0.1);
        if (queued) c.calm() else c.silence();
        try equal(@as(f32, 0), try plays(c, .{ .playing = true, .beat = 0.5 }, 6000, &in));
        try equal(@as(i32, 2), c.module(0).?.get(c.params[mode.?].index));
    }
}

test "CL1 Memory tempo-only host advances all lanes and reset keeps controls without samples" {
    for ([_]bool{ false, true }) |queued| {
        const c = try Core.create(alloc, Shelf.byWord("cl1_memory").?, 48000);
        defer c.destroy();
        var in: [2][120]f32 = @splat(@splat(0.2));
        var out: [2][120]f32 = undefined;
        var mode: ?usize = null;
        for (c.params, 0..) |p, i| {
            if (std.mem.eql(u8, p.about.name, "MODE")) mode = i;
        }
        const song = Core.Song{ .playing = true };
        for (0..201) |_| c.run(120, song, &.{ &in[0], &in[1] }, &.{ &out[0], &out[1] });
        c.turn(0, mode.?, 0.5);
        in = @splat(@splat(0));
        for (0..5) |_| c.run(120, song, &.{ &in[0], &in[1] }, &.{ &out[0], &out[1] });
        try expect(out[0][60] > 0.06);
        const state = &c.module(0).?.state.fx.fx.cl1_memory.state;
        for (state.lanes, [_]usize{ 24000, 8000, 6000 }) |l, n| try equal(n, l.length);
        const bytes = try c.save(alloc);
        defer alloc.free(bytes);
        const other = try Core.create(alloc, Shelf.byWord("cl1_memory").?, 44100);
        defer other.destroy();
        try other.load(bytes);
        try equal(@as(f32, 0), try plays(other, song, 30000, null));
        if (queued) c.calm() else c.silence();
        c.run(120, song, &.{ &in[0], &in[1] }, &.{ &out[0], &out[1] });
        for (state.lanes) |l| try expect(l.valid <= 120 and l.length == 0);
        try equal(@as(i32, 2), c.module(0).?.get(c.params[mode.?].index));
        try equal(@as(f32, 0), out[0][80]);
    }
}
