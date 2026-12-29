//! Tests of the stick of a vector synth: the square of its mixer, the points of
//! its path, and the lights of the voices.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Curves = @import("../../rack/curves.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const devices = @import("devices.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

/// How far the ends of the way are inside of the frame.
const margin = 9;
/// Four Winds on the first track, with one of its modules in sight.
const Pad = struct {
    t: Test,
    id: u32,
    fn init(kind: Module.Kind) !Pad {
        const t = try Test.init();
        errdefer t.deinit();
        _ = try t.s.load(0, .{ .ready = .four_winds }, null);
        const id = for (t.s.patch.modules.items) |m| {
            if (m.kind == kind) break m.id;
        } else unreachable;
        t.ui.tab = .devices;
        t.ui.low = true;
        t.ui.draw(t.s);
        devices.reveal(t.ui, t.s, id);
        try t.s.history.mark(t.s);
        return .{ .t = t, .id = id };
    }
    fn deinit(p: Pad) void {
        p.t.deinit();
    }
    fn module(p: Pad) *Module {
        return p.t.s.patch.find(p.id).?;
    }
    /// Where a point of the picture answers.
    fn area(p: Pad, first: u8) !Ui.Hit {
        p.t.ui.draw(p.t.s);
        for (p.t.ui.hits[0..p.t.ui.count]) |h| {
            if (h.action == .stick and h.action.stick.id == p.id and h.action.stick.first == first) return h;
        }
        return error.NotOnScreen;
    }
    /// A place on the square of the mixer, for X and Y in percent.
    fn at(p: Pad, x: i32, y: i32) ![2]i32 {
        const h = try p.area(0);
        const way = h.at.w - 1 - 2 * margin;
        return .{ h.at.x + margin + @divTrunc((x + 100) * way, 200), h.at.y + margin + @divTrunc((100 - y) * way, 200) };
    }
    fn stands(p: Pad, first: usize, x: i32, y: i32) !void {
        const m = p.module();
        errdefer std.debug.print("{d}, {d}\n", .{ m.get(first), m.get(first + 1) });
        // A point of the screen is almost two percent.
        try expect(@abs(m.get(first) - x) <= 2 and @abs(m.get(first + 1) - y) <= 2);
    }
    fn play(p: Pad, blocks: usize) void {
        var buf: [256]Pair = undefined;
        for (0..blocks) |_| p.t.s.engine.render(&buf);
        _ = p.t.ui.tick(p.t.s);
    }
};

test "the stick jumps to the mouse and follows it, and one step brings it back" {
    const p = try Pad.init(.vector_mixer);
    defer p.deinit();
    const ui = p.t.ui;
    const s = p.t.s;
    try p.stands(0, 0, 0);
    const a = try p.at(50, -50);
    ui.down(s, a[0], a[1], 1);
    try p.stands(0, 50, -50);
    const b = try p.at(-100, 100);
    ui.move(s, b[0], b[1]);
    try p.stands(0, -100, 100);
    // Outside of the square it waits at the edge.
    ui.move(s, b[0] - 300, b[1] - 300);
    try equal(-100, p.module().get(0));
    try equal(100, p.module().get(1));
    ui.up(s, b[0] - 300, b[1] - 300);
    ui.command(s, .undo);
    try p.stands(0, 0, 0);
    ui.command(s, .redo);
    try p.stands(0, -100, 100);
    // Two clicks bring it to the middle, wherever they are.
    const c = try p.at(70, 70);
    for (1..3) |n| {
        ui.down(s, c[0], c[1], n);
        ui.up(s, c[0], c[1]);
    }
    try equal(0, p.module().get(0));
    try equal(0, p.module().get(1));
    // With Shift it goes a tenth as far.
    const d = try p.at(0, 0);
    const way = (try p.area(0)).at.w - 1 - 2 * margin;
    ui.down(s, d[0], d[1], 1);
    ui.fine = true;
    ui.move(s, d[0] + way, d[1]);
    ui.up(s, d[0] + way, d[1]);
    try p.stands(0, 20, 0);
}

test "a point of a path that a cable moves is taken from where its knobs stand" {
    const p = try Pad.init(.vector_path);
    defer p.deinit();
    const ui = p.t.ui;
    const s = p.t.s;
    const m = p.module();
    var before: [15]i32 = undefined;
    for (&before, 0..) |*b, i| b.* = m.get(i);
    // What a cable would add at this moment, to X and to Y of every point.
    for (0..5) |i| for (0..2) |axis| m.modulate(3 * i + axis, if (before[3 * i + axis] > 0) -0.2 else 0.2);
    const h = try p.area(0);
    const x = h.at.x + 3;
    const y = h.at.y + 4;
    ui.down(s, x, y, 1);
    const grip = ui.drag.stick;
    try expect(m.heard(grip.first) != @as(f32, @floatFromInt(before[grip.first])));
    const to: i32 = if (before[grip.first] > 0) -10 else 10;
    ui.move(s, x + to, y);
    ui.up(s, x + to, y);
    const share = 200.0 * 10.0 / @as(f32, @floatFromInt(grip.size - 1 - 2 * margin));
    for (before, 0..) |b, k| {
        const by: f32 = if (k != grip.first) 0 else if (to > 0) share else -share;
        try near(@as(f32, @floatFromInt(b)) + by, @as(f32, @floatFromInt(m.get(k))), @as(f32, if (by == 0) 0 else 1));
    }
    ui.command(s, .undo);
    for (before, 0..) |b, k| try equal(b, p.module().get(k));
}

test "the points of a path wait until the mouse moves, each for itself" {
    const p = try Pad.init(.vector_path);
    defer p.deinit();
    const ui = p.t.ui;
    const s = p.t.s;
    const m = p.module();
    var before: [15]i32 = undefined;
    for (&before, 0..) |*b, i| b.* = m.get(i);
    for (0..5) |i| {
        errdefer std.debug.print("point {d}\n", .{i});
        const first: u8 = @intCast(3 * i);
        const h = try p.area(first);
        // Off the middle, so that a jump would be seen.
        const x = h.at.x + 3;
        const y = h.at.y + 4;
        ui.down(s, x, y, 1);
        // Another point may lie on top of it.
        const grip = ui.drag.stick;
        ui.up(s, x, y);
        for (before, 0..) |b, k| try equal(b, m.get(k));
        ui.down(s, x, y, 1);
        const to_x: i32 = if (before[grip.first] > 0) -10 else 10;
        const to_y: i32 = if (before[grip.first + 1] > 0) 10 else -10;
        ui.move(s, x + to_x, y + to_y);
        ui.up(s, x + to_x, y + to_y);
        const share = 200.0 * 10.0 / @as(f32, @floatFromInt(grip.size - 1 - 2 * margin));
        for (before, 0..) |b, k| {
            const by: f32 = if (k == grip.first) (if (to_x > 0) share else -share) else if (k == grip.first + 1) (if (to_y > 0) -share else share) else 0;
            try near(@as(f32, @floatFromInt(b)) + by, @as(f32, @floatFromInt(m.get(k))), @as(f32, if (by == 0) 0 else 1));
        }
        ui.command(s, .undo);
        for (before, 0..) |b, k| try equal(b, p.module().get(k));
    }
}

test "the stick goes into a clip as two lanes, and stays where it was itself" {
    const p = try Pad.init(.vector_mixer);
    defer p.deinit();
    const ui = p.t.ui;
    const s = p.t.s;
    s.engine.tempo.store(120, .monotonic);
    try s.newClip(.{ .strip = 0, .scene = 0 });
    s.setMode(0, .touch);
    try s.history.mark(s);
    s.launch(.{ .strip = 0, .scene = 0 });
    p.play(40);
    const a = try p.at(60, 40);
    ui.down(s, a[0], a[1], 1);
    p.play(10);
    const b = try p.at(-60, -40);
    ui.move(s, b[0], b[1]);
    p.play(10);
    ui.up(s, b[0], b[1]);
    const c = s.at(.{ .strip = 0, .scene = 0 }).?.curves();
    for (0..2) |i| {
        const lane = c.of(c.lookup(.{ .id = p.id, .index = @intCast(i) }).?);
        var low: i16 = Curves.full;
        var high: i16 = 0;
        for (lane) |x| {
            low = @min(low, x.value);
            high = @max(high, x.value);
        }
        const far: f32 = if (i == 0) 0.3 else 0.2;
        try near(0.5 + far, Curves.shareOf(@floatFromInt(high)), 0.02);
        try near(0.5 - far, Curves.shareOf(@floatFromInt(low)), 0.02);
        try equal(0, p.module().get(i));
    }
}

test "lights show where the voices are, as long as they sound" {
    for ([_]Module.Kind{ .vector_mixer, .vector_path }) |kind| {
        errdefer std.debug.print("{t}\n", .{kind});
        const p = try Pad.init(kind);
        defer p.deinit();
        const s = p.t.s;
        const seen = p.module().state.vintage.seen().?;
        const count = struct {
            fn f(x: @TypeOf(seen)) usize {
                var n: usize = 0;
                for (0..8) |v| n += @intFromBool(x.get(v) != null);
                return n;
            }
        }.f;
        p.play(4);
        try equal(0, count(seen));
        for ([_]u7{ 48, 55 }) |k| {
            _ = s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = k, .velocity = 100 });
            p.play(60);
        }
        try equal(2, count(seen));
        // They began at different times, and are at different places of the way.
        var places: [2][2]f32 = undefined;
        var n: usize = 0;
        for (0..8) |v| if (seen.get(v)) |at| {
            places[n] = at;
            n += 1;
        };
        try expect(@abs(places[0][0] - places[1][0]) + @abs(places[0][1] - places[1][1]) > 0.05);
        p.t.ui.draw(s);
        for ([_]u7{ 48, 55 }) |k| _ = s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = k, .velocity = 0 });
        p.play(1200);
        try equal(0, count(seen));
    }
}
