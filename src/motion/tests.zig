const std = @import("std");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const sig = @import("../rack/signal.zig");
const Bench = @import("../rack/vintage_tests.zig").Bench;
const Ui = @import("../app/ui.zig");
const Test = @import("../app/ui/tests.zig").Test;
const Project = @import("../app/project.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;
fn block(b: Bench, position: usize, frames: usize, playing: bool) void {
    const in = &b.hand.in;
    in.voices = 1;
    in.note_count = 0;
    in.rewired = false;
    const ctx = sig.Context{ .position = @as(f64, @floatFromInt(position)) * 0.04, .tempo = 120, .rate = 48000, .increment = 0.04, .frames = frames, .playing = playing, .jump = position == 0 };
    b.m.process(in, &ctx, 0, frames);
}
test "motion sequencers produce balanced notes independent of host block size" {
    for (std.enums.values(Module.Kind)) |kind| {
        const k = Module.motionOf(kind) orelse continue;
        if (k.family() != .event) continue;
        errdefer std.debug.print("sequencer {t}\n", .{kind});
        var hash: ?u64 = null;
        for ([_]usize{ 64, 19 }) |size| {
            const b = try Bench.init(kind);
            defer b.deinit();
            var count: usize = 0;
            var active: [128]bool = @splat(false);
            var start: usize = 0;
            var h: u64 = 0;
            while (start <= 96000) {
                const frames = if (start == 96000) 1 else @min(size, 96000 - start);
                block(b, start, frames, start < 96000);
                defer start += frames;
                const all = &b.m.out[0].notes;
                try equal(all.count, b.m.out[1].notes.count);
                for (all.slice()) |n| {
                    try expect(n.on != active[n.pitch]);
                    active[n.pitch] = n.on;
                    count += 1;
                    h = h *% 1000003 +% (start + n.frame) * 256 +% @as(usize, n.pitch) * 2 +% @as(usize, @intFromBool(n.on));
                }
            }
            try expect(count >= 2);
            for (active) |on| try expect(!on);
            if (hash) |prev| try equal(prev, h);
            hash = h;
        }
    }
}
test "motion field resets and replays all 256 particles, at any block size" {
    const a = try Bench.init(.motion_field);
    defer a.deinit();
    const b = try Bench.init(.motion_field);
    defer b.deinit();
    for ([_]Bench{ a, b }) |device| {
        device.set("PARTICLES", 256);
        device.set("SPACE", 1);
        device.set("FOLLOW", 256);
    }
    block(b, 0, 64, true);
    var moved = false;
    for (0..60) |i| {
        block(a, i * 64, 64, true);
        block(b, i * 64, 31, true);
        for (a.m.out, b.m.out) |*x, *y| for (0..31) |j| {
            try equal(x.cv.data[0][j], y.cv.data[0][j]);
        };
        block(b, i * 64 + 31, 33, true);
        for (a.m.out, b.m.out) |*x, *y| for (0..33) |j| {
            const z = x.cv.data[0][j + 31];
            try expect(@abs(z) <= 1);
            try equal(z, y.cv.data[0][j]);
        };
        if (a.m.out[0].cv.data[0][0] != a.m.out[0].cv.data[0][63]) moved = true;
    }
    try expect(moved);
}
test "motion matrix maps the same source to several destinations and samples on rising edges" {
    const b = try Bench.init(.mod_matrix);
    defer b.deinit();
    const x = b.plug("X", 1);
    const ctrl = b.plug("Control", 1);
    b.set("B FROM", 0);
    b.set("B DEPTH", -50);
    b.set("C FROM", 0);
    b.set("C MODE", 3);
    b.set("D FROM", 0);
    b.set("D MODE", 1);
    b.hand.hold(x, 0, 0.5);
    b.hand.hold(ctrl, 0, 1);
    block(b, 0, 64, true);
    for (b.m.out, [_]f32{ 0.5, -0.25, 0.5, 0.75 }) |*out, value| try equal(value, out.cv.data[0][0]);
    b.hand.hold(x, 0, -1);
    block(b, 64, 64, true);
    try equal(0.5, b.m.out[2].cv.data[0][63]);
}
test "motion capture button leaves existing clips intact and saves editable notes, curves and drawn points" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.tab = .devices;
    t.ui.low = true;
    const prev = s.open;
    try s.newClip(prev);
    const id = s.at(prev).?.id();
    const notes = try s.load(prev.strip, .{ .kind = .memory_seq }, null);
    const curve = try s.load(prev.strip, .{ .kind = .curve_lab }, null);
    curve.set(Module.Motion.curve_start + 3, -70);
    try std.testing.expectError(error.NoMotion, s.captureMotion(notes.id));
    s.engine.playing.store(true, .release);
    var pairs: [1024]sig.Pair = undefined;
    for (0..18) |_| s.engine.render(&pairs);
    Ui.devices.reveal(t.ui, s, notes.id);
    try t.click(.{ .capture_motion = notes.id });
    try equal(id, s.at(prev).?.id());
    const spot = s.open;
    const clip = &s.at(spot).?.body.notes.clip;
    try expect(clip.count >= 3);
    try expect(!clip.sequencer and clip.played[0].length > 0);
    try s.captureMotion(curve.id);
    const cv = s.open;
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(clip.count, again.at(spot).?.body.notes.clip.count);
    try equal(-70, again.patch.find(curve.id).?.get(Module.Motion.curve_start + 3));
    for (1..4) |i| try expect(again.at(cv).?.body.notes.clip.curves.of(.of(0, @intCast(i), null)).len > 4);
}

test "motion bypass releases a held key and a patched trigger only fires on its edge" {
    const b = try Bench.init(.markov_seq);
    defer b.deinit();
    const trig = b.plug("Trigger", 1);
    b.hand.hold(trig, 0, 0);
    for (17..64) |i| b.hand.in.values[trig][0][i] = sig.both(1);
    block(b, 0, 64, true);
    const out = &b.m.out[0].notes;
    try equal(1, out.count);
    const first = out.items[0];
    try expect(first.on and first.frame == 17);
    b.m.off.store(true, .monotonic);
    block(b, 64, 64, true);
    try equal(1, out.count);
    try expect(!out.items[0].on and first.pitch == out.items[0].pitch and out.items[0].frame == 0);
    block(b, 128, 64, true);
    try equal(0, out.count);
}

test "motion capture after ring wrap trims to four bars" {
    const c = try alloc.create(Module.Motion.Capture);
    defer alloc.destroy(c);
    c.* = .{};
    for (0..2304) |i| c.cv(@intCast(i * 60), 0, 1, -1);
    c.end.store(2304 * 60, .release);
    const clip = try alloc.create(Track.Clip);
    defer alloc.destroy(clip);
    clip.* = .{ .sequencer = false };
    try c.write(clip);
    try equal(64, clip.steps);
    for (1..4) |i| {
        const line = clip.curves.of(.of(0, @intCast(i), null));
        try equal(256, line.len);
        try equal(0, line[0].at);
        try equal(255 * 60, line[255].at);
    }
}

test "motion generators all advance and stay finite, including attractor changes" {
    var seen: usize = 0;
    for (std.enums.values(Module.Kind)) |kind| {
        const k = Module.motionOf(kind) orelse continue;
        seen += 1;
        if (k.family() == .event or k.family() == .signal) continue;
        errdefer std.debug.print("device {t}\n", .{kind});
        const b = try Bench.init(kind);
        defer b.deinit();
        b.set("RATE HZ", 2000);
        var first: f32 = 0;
        var change = false;
        for (0..400) |j| {
            if (k == .attractor and j % 100 == 0) b.set("SYSTEM", @intCast(j / 100));
            block(b, j * 64, 64, true);
            const z = b.m.out[0].cv.data[0][63];
            if (j == 0) first = z;
            if (@abs(z - first) > 0.00001) change = true;
            for (b.m.out) |*out| try expect(std.math.isFinite(out.cv.data[0][63]));
        }
        try expect(change);
    }
    try equal(48, seen);
}

test "motion matrix route tabs leave the other routes available to clips" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.view = .rack;
    t.ui.low = false;
    const m = try t.s.load(t.s.open.strip, .{ .kind = .mod_matrix }, null);
    Ui.rack.reveal(t.ui, t.s, m.id);
    for (0..4) |route| {
        try t.click(.{ .matrix_route = .{ .id = m.id, .route = @intCast(route) } });
        for (0..44) |j| {
            try equal(j / 11 != route, m.hides(j));
            try expect(m.moves(j));
        }
        _ = try t.spot(.{ .knob = .{ .id = m.id, .index = route * 11 + 1 } });
    }
}

test "motion scope draws its trace inside the panel on a scaled screen" {
    const t = try Test.init();
    defer t.deinit();
    const b = try Bench.init(.universal_lfo);
    defer b.deinit();
    for (0..400) |i| block(b, i * 64, 64, true);
    const screen = &t.ui.screen;
    screen.whole();
    @memset(screen.pixels, 0);
    // The light around a frame lies outside of it. This is about the trace.
    screen.edging = .{};
    @import("../app/ui/motion.zig").draw(t.ui, b.m, 500, 200, 2);
    const scale = @import("../app/screen.zig").scale;
    var pixels: usize = 0;
    for (screen.pixels, 0..) |pixel, i| {
        if (pixel == 0) continue;
        const x = i % screen.columns / scale;
        const y = i / screen.columns / scale;
        try expect(x >= 500 and x < 654 and y >= 200 and y < 308);
        if (pixel == @import("../app/ui/style.zig").teal and y < 280) pixels += 1;
    }
    try expect(pixels > 20);
}

test "motion matrix limits apply after offset and depth" {
    const b = try Bench.init(.mod_matrix);
    defer b.deinit();
    b.hand.hold(b.plug("X", 1), 0, 1);
    b.set("A MAX", 40);
    b.set("A OFFSET", 70);
    block(b, 0, 64, true);
    try std.testing.expectApproxEqAbs(@as(f32, 0.4), b.m.out[0].cv.data[0][0], 0.0001);
}

test "motion export has a duration even before a generator is captured" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const bounce = @import("../app/bounce.zig");
    var room: [@import("../app/session.zig").scenes]bounce.Part = undefined;
    s.remove(s.open);
    try std.testing.expectError(error.NothingToExport, bounce.plan(s, &room, 2));
    const m = try s.load(s.open.strip, .{ .kind = .gravity_seq }, null);
    const parts = try bounce.plan(s, &room, 2);
    try equal(2 * Track.bar, parts[0].ticks);
    m.off.store(true, .release);
    try std.testing.expectError(error.NothingToExport, bounce.plan(s, &room, 2));
}

test "motion capture keeps the grid after more than four bars" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const m = try s.load(s.open.strip, .{ .kind = .memory_seq }, null);
    s.toggle();
    var out: [256]sig.Pair = undefined;
    for (0..2) |_| {
        for (0..900) |_| s.engine.render(&out);
        const clip = try alloc.create(Track.Clip);
        defer alloc.destroy(clip);
        clip.* = .{ .sequencer = false };
        try m.state.motion.capture.write(clip);
        try expect(clip.count > 8);
        for (clip.played[0..clip.count]) |n| try expect((n.start + 1) % 240 < 2);
    }
}
test "motion reaction never comes to rest" {
    for ([_]i32{ 0, 25, 50, 75, 100 }) |amount| for ([_]i32{ 100, 1000 }) |rate| {
        const b = try Bench.init(.reaction);
        defer b.deinit();
        b.set("AMOUNT", amount);
        b.set("RATE HZ", rate);
        const in = &b.hand.in;
        in.voices = 1;
        in.note_count = 0;
        in.rewired = false;
        var last: [4]f32 = @splat(9);
        var moved: [4]usize = @splat(0);
        const blocks = 48000 * 40 / 64;
        for (0..blocks) |j| {
            const ctx = sig.Context{ .position = @as(f64, @floatFromInt(j * 64)) * 0.04, .tempo = 120, .rate = 48000, .increment = 0.04, .frames = 64, .playing = true, .jump = j == 0 };
            b.m.process(in, &ctx, 0, 64);
            for (&last, &moved, 0..) |*x, *at, k| {
                const z = b.m.out[k].cv.data[0][0];
                try expect(z >= -1 and z <= 1);
                if (@abs(z - x.*) > 0.002) {
                    x.* = z;
                    at.* = j;
                }
            }
        }
        for (moved) |at| try expect(at > blocks * 3 / 4);
    };
}

test "long sync runs Motion oscillators and note clocks for eight whole notes" {
    const lfo = try Bench.init(.universal_lfo);
    defer lfo.deinit();
    const seq = try Bench.init(.markov_seq);
    defer seq.deinit();
    lfo.set("SYNC", 9);
    seq.set("CLOCK", 9);
    seq.set("GATE", 50);
    const period = 32 * 24000;
    var start: usize = 0;
    var notes: usize = 0;
    while (start <= period) : (start += sig.block) {
        block(lfo, start, sig.block, true);
        block(seq, start, sig.block, true);
        if (start % (period / 4) == 0) {
            const want = [_]f32{ 0, 1, 0, -1, 0 };
            try std.testing.expectApproxEqAbs(want[start / (period / 4)], lfo.m.out[0].cv.data[0][0], 0.0001);
        }
        for (seq.m.out[0].notes.slice()) |n| {
            const at = start + n.frame;
            const due = notes * (period / 2);
            try expect(at == due or at == due + 1);
            try equal(notes % 2 == 0, n.on);
            notes += 1;
        }
    }
    try equal(3, notes);
}
