//! Tests of the strip below the piano roll, where wheels are drawn.
const std = @import("std");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Midi = @import("../midi.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Roll = @import("tests.zig").Roll;
const Desk = @import("map_tests.zig").Desk;
const Curves = Track.Curves;
const Wheel = Curves.Wheel;
const full = Curves.full;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

/// The last tick of the clip.
const end = 32 * 240 - 1;
/// The strip of an empty clip of two bars, on the lane of the bass.
const Strip = struct {
    r: Roll,
    t: Test,
    fn init(code: ?u9) !Strip {
        const r = try Roll.init();
        r.t.ui.curve.shows = code;
        return .{ .r = r, .t = r.t };
    }
    fn deinit(x: Strip) void {
        x.t.deinit();
    }
    fn wheel(x: Strip) Wheel {
        return Ui.wheels.seen(x.t.ui, x.t.s).?;
    }
    fn curve(x: Strip) []const Curves.Point {
        return x.r.clip().curves.of(x.wheel());
    }
    /// Where a tick and a value are, as a share of the way.
    fn at(x: Strip, tick: f64, value: f64) [2]i32 {
        x.t.ui.draw(x.t.s);
        const z = Ui.notes.shape(x.t.ui, x.t.s).strip.?;
        const share = if (x.wheel().least() < 0) (value + 1) / 2 else value;
        return .{ @divFloor(Ui.clip.scale(x.t.ui, x.t.s).x(tick), 2), z.y + 3 + @as(i32, @intFromFloat(@round((1 - share) * @as(f64, @floatFromInt(z.h - 6))))) };
    }
    /// From one place to the next with the mouse button down.
    fn drag(x: Strip, places: []const [2]f64) void {
        const a = x.at(places[0][0], places[0][1]);
        x.t.ui.down(x.t.s, a[0], a[1], 1);
        var b = a;
        for (places[1..]) |p| {
            b = x.at(p[0], p[1]);
            x.t.ui.move(x.t.s, b[0], b[1]);
        }
        x.t.ui.draw(x.t.s);
        x.t.ui.up(x.t.s, b[0], b[1]);
    }
    fn twice(x: Strip, tick: f64, value: f64) void {
        const p = x.at(tick, value);
        for (1..3) |n| {
            x.t.ui.down(x.t.s, p[0], p[1], n);
            x.t.ui.up(x.t.s, p[0], p[1]);
        }
    }
    /// A corner can be told from the others by the mouse. It is taken along.
    fn pull(x: Strip, k: usize, ticks: f64, value: f64) !void {
        const p = try x.t.spot(.{ .corner = k });
        const from = x.at(0, 0);
        const to = x.at(ticks, value);
        x.t.drag(p, .{ p[0] + to[0] - from[0], p[1] + to[1] - from[1] });
    }
    /// Ticks and shares of the way. One point of the picture is not much of it.
    fn stands(x: Strip, want: []const struct { i64, f64 }, ticks: u32) !void {
        errdefer for (x.curve()) |p| std.debug.print("{d}, {d:.3}\n", .{ p.at, @as(f64, @floatFromInt(p.value)) / full });
        try equal(want.len, x.curve().len);
        for (want, x.curve()) |w, p| {
            try expect(@abs(w[0] - p.at) <= ticks);
            try std.testing.expectApproxEqAbs(w[1], @as(f64, @floatFromInt(p.value)) / full, @as(f64, if (x.wheel().least() < 0) 0.02 else 0.01));
        }
    }
};
test "the strip goes around the velocities, the wheels of the clip and the usual ones" {
    const x = try Strip.init(null);
    defer x.deinit();
    const t = x.t;
    const all = &x.r.clip().curves;
    const point = [1]Curves.Point{.{ .at = 9, .value = 9, .wheel = undefined }};
    for ([_]Wheel{ .of(1, 21, null), .of(1, midi.pressure, 61), .of(2, 30, null) }) |w| try expect(all.put(w, &point));
    // Those of other lanes are not among them.
    var seen: std.ArrayList(?u9) = .empty;
    defer seen.deinit(std.testing.allocator);
    while (true) {
        const code = t.ui.curve.shows;
        // Only what is there can be wiped away.
        if (code == null or all.of(x.wheel()).len == 0) try t.gone(.wipe) else _ = try t.spot(.wipe);
        try seen.append(std.testing.allocator, code);
        try t.click(.{ .shows = 1 });
        if (t.ui.curve.shows == null) break;
        try expect(t.ui.status.len > 0);
    }
    try expect(std.mem.eql(?u9, &.{ null, 21, midi.numbers + 61, midi.bend, midi.modulation, midi.pressure, midi.pedal, 2, 7, 10, 11, 71, 74 }, seen.items));
    try t.click(.{ .shows = -1 });
    try equal(74, t.ui.curve.shows);
    for (0..11) |_| try t.click(.{ .shows = -1 });
    try equal(21, t.ui.curve.shows);
    try t.s.history.mark(t.s);
    try t.click(.wipe);
    try expect(x.curve().len == 0 and all.count == 2);
    // It stays in sight, but it is not one of the usual ones.
    t.ui.draw(t.s);
    t.ui.command(t.s, .undo);
    try equal(1, x.curve().len);
    t.ui.command(t.s, .redo);
    try equal(0, x.curve().len);
    try t.click(.{ .shows = 1 });
    try equal(midi.numbers + 61, t.ui.curve.shows);
    // Without room for a strip nothing is drawn, and nothing breaks.
    t.ui.tall.set(.clip, 0);
    t.ui.screen.resize(t.ui.screen.w, 600);
    t.ui.draw(t.s);
    t.ui.curve.shows = midi.bend;
    t.ui.draw(t.s);
}
test "a wheel is drawn in steps of the grid" {
    const x = try Strip.init(midi.bend);
    defer x.deinit();
    const t = x.t;
    // A click or a trembling hand alone draws nothing.
    x.drag(&.{.{ 500, 0.5 }});
    x.drag(&.{ .{ 500, 0.5 }, .{ 510, 0.5 } });
    try x.stands(&.{}, 0);
    x.drag(&.{ .{ 500, 0.5 }, .{ 600, 0.5 } });
    try x.stands(&.{ .{ 479, 0 }, .{ 480, 0.5 }, .{ 719, 0.5 }, .{ 720, 0 } }, 0);
    // On and on it stays one line.
    x.drag(&.{ .{ 600, 0.5 }, .{ 800, 0.5 }, .{ 1100, 0.5 }, .{ 1300, 0.5 } });
    try x.stands(&.{ .{ 479, 0 }, .{ 480, 0.5 }, .{ 1439, 0.5 }, .{ 1440, 0 } }, 0);
    // A quick hand to the left leaves no gaps.
    x.drag(&.{ .{ 1300, 0.6 }, .{ 500, -0.6 } });
    try x.stands(&.{ .{ 479, 0 }, .{ 480, -0.6 }, .{ 719, -0.6 }, .{ 720, -0.2 }, .{ 959, -0.2 }, .{ 960, 0.2 }, .{ 1199, 0.2 }, .{ 1200, 0.6 }, .{ 1439, 0.6 }, .{ 1440, 0 } }, 0);
    // One gesture at a time comes back.
    t.ui.command(t.s, .undo);
    try equal(4, x.curve().len);
    t.ui.command(t.s, .undo);
    try equal(720, x.curve()[3].at);
    // The middle is easy to find.
    x.drag(&.{ .{ 600, 0.5 }, .{ 640, 0.04 } });
    try x.stands(&.{ .{ 479, 0 }, .{ 720, 0 } }, 0);
    // So are the ends of both ways, and nothing goes past them.
    x.drag(&.{ .{ end - 100, 0.5 }, .{ end - 10, 5 }, .{ end + 5000, 5 } });
    try x.stands(&.{ .{ 479, 0 }, .{ 720, 0 }, .{ end - 240, 0 }, .{ end - 239, 1 } }, 0);
    // Behind the clip there is nothing to draw on.
    x.drag(&.{ .{ end + 200, 0.5 }, .{ 500, 0.5 } });
    try expect(t.ui.status.len > 0 and x.curve().len == 4);
    // Another grid, other steps.
    try t.click(.wipe);
    try t.click(.next_step);
    x.drag(&.{ .{ 500, -1 }, .{ 580, -1 } });
    try x.stands(&.{ .{ 479, 0 }, .{ 480, -1 }, .{ 599, -1 }, .{ 600, 0 } }, 0);
}
test "a wheel is drawn freely with Shift, and straight with Option" {
    const x = try Strip.init(midi.modulation);
    defer x.deinit();
    const ui = x.t.ui;
    ui.fine = true;
    x.drag(&.{ .{ 1000, 0.2 }, .{ 1500, 0.8 }, .{ 2000, 0.4 } });
    try x.stands(&.{ .{ 999, 0 }, .{ 1000, 0.2 }, .{ 1500, 0.8 }, .{ 2000, 0.4 }, .{ 2001, 0 } }, 6);
    // A slow hand makes many corners, and few of them stay.
    var places: [100][2]f64 = undefined;
    for (&places, 0..) |*p, i| p.* = .{ 1000 + @as(f64, @floatFromInt(i)) * 20, 0.1 + @as(f64, @floatFromInt(i)) / 125 };
    x.drag(&places);
    try expect(x.curve().len < 12);
    for (places[1..99]) |p| try std.testing.expectApproxEqAbs(p[1] * full, Curves.at(x.curve(), p[0]), 0.03 * full);
    ui.fine = false;
    ui.twin = true;
    // Whatever the mouse did on its way, only where it went down and where it is
    // now count. Both are on lines of the grid.
    try x.t.click(.wipe);
    x.drag(&.{ .{ 900, 0 }, .{ 5000, 0.3 }, .{ 100, 1 }, .{ 1990, 1 } });
    try x.stands(&.{ .{ 960, 0 }, .{ 1920, 1 }, .{ 1921, 0 } }, 0);
    x.drag(&.{ .{ 3000, 0.5 }, .{ 900, 0.1 }, .{ 2990, 0.7 } });
    try equal(3, x.curve().len);
    // One that begins at a corner goes on from there.
    x.drag(&.{ .{ 1910, 1 }, .{ 2800, 0.2 } });
    try x.stands(&.{ .{ 960, 0 }, .{ 1920, 1 }, .{ 2880, 0.2 }, .{ 2881, 0 } }, 0);
    x.t.ui.command(x.t.s, .undo);
    // To the left as well, and freely if somebody holds both keys.
    ui.fine = true;
    x.drag(&.{ .{ 5000, 0.5 }, .{ 4000, 1 } });
    try x.stands(&.{ .{ 960, 0 }, .{ 1920, 1 }, .{ 1921, 0 }, .{ 3999, 0 }, .{ 4000, 1 }, .{ 5000, 0.5 }, .{ 5001, 0 } }, 6);
    // Where nobody knows what a knob would do otherwise, it stays where it is put.
    ui.twin = false;
    ui.fine = false;
    ui.curve.shows = 7;
    x.drag(&.{ .{ 1000, 0.7 }, .{ 1100, 0.7 } });
    try x.stands(&.{.{ 960, 0.7 }}, 0);
    x.drag(&.{ .{ 2000, 0.3 }, .{ 2100, 0.3 } });
    try x.stands(&.{ .{ 960, 0.7 }, .{ 1919, 0.7 }, .{ 1920, 0.3 }, .{ 2159, 0.3 }, .{ 2160, 0.7 } }, 0);
}
test "corners are set, moved between their neighbours and taken away" {
    const x = try Strip.init(midi.bend);
    defer x.deinit();
    const t = x.t;
    // The first one holds the wheel all along. Lines go to those that follow.
    x.twice(1000, 0.5);
    try x.stands(&.{.{ 960, 0.5 }}, 0);
    x.twice(3000, -0.5);
    x.twice(2000, 1);
    try x.stands(&.{ .{ 960, 0.5 }, .{ 1920, 1 }, .{ 2880, -0.5 } }, 0);
    // The mouse goes on with a new corner until it lets go.
    const p = x.at(5000, 0.3);
    t.ui.down(t.s, p[0], p[1], 1);
    t.ui.up(t.s, p[0], p[1]);
    t.ui.down(t.s, p[0], p[1], 2);
    const q = x.at(6000, 0.7);
    t.ui.move(t.s, q[0], q[1]);
    t.ui.up(t.s, q[0], q[1]);
    try x.stands(&.{ .{ 960, 0.5 }, .{ 1920, 1 }, .{ 2880, -0.5 }, .{ 6000, 0.7 } }, 0);
    // In steps of the grid, freely with Shift, and never past the next one.
    try x.pull(1, 500, 0);
    try x.stands(&.{ .{ 960, 0.5 }, .{ 2400, 1 }, .{ 2880, -0.5 }, .{ 6000, 0.7 } }, 0);
    t.ui.fine = true;
    try x.pull(1, 100, -0.3);
    t.ui.fine = false;
    try x.stands(&.{ .{ 960, 0.5 }, .{ 2500, 0.7 }, .{ 2880, -0.5 }, .{ 6000, 0.7 } }, 6);
    try x.pull(1, 5000, 0);
    try equal(2878, x.curve()[1].at);
    try x.pull(1, -5000, 0);
    try equal(962, x.curve()[1].at);
    try x.pull(3, 9000, 9);
    try expect(x.curve()[3].at == end and x.curve()[3].value == full);
    try x.pull(0, -9000, 0);
    try x.stands(&.{ .{ 0, 0.5 }, .{ 962, 0.7 }, .{ 2880, -0.5 }, .{ end, 1 } }, 0);
    // Up and down alone it keeps its time, and the middle is easy to find.
    try x.pull(2, 0, 0.47);
    try equal(Curves.Point{ .at = 2880, .value = 0, .wheel = x.wheel() }, x.curve()[2]);
    // A double click on one takes it away. The others stay.
    try t.press(.{ .corner = 1 }, 2);
    try x.stands(&.{ .{ 0, 0.5 }, .{ 2880, 0 }, .{ end, 1 } }, 0);
    // Both corners of a jump go together, but each has a value of its own.
    t.ui.twin = true;
    x.drag(&.{ .{ 3900, -0.5 }, .{ 5000, 0.6 } });
    t.ui.twin = false;
    const jump = x.curve()[5].value;
    try expect(x.curve()[5].at == 5041 and jump > full / 4);
    try x.pull(4, 500, 0);
    try x.stands(&.{ .{ 0, 0.5 }, .{ 2880, 0 }, .{ 3839, 0.2 }, .{ 3840, -0.5 }, .{ 5520, 0.6 }, .{ 5521, @as(f64, @floatFromInt(jump)) / full }, .{ end, 1 } }, 0);
    try x.pull(5, -230, -0.7);
    try expect(x.curve()[4].at == 5280 and x.curve()[5].at == 5281 and x.curve()[5].value < jump);
    // Shift sets one of them free.
    t.ui.fine = true;
    try x.pull(4, -300, 0);
    t.ui.fine = false;
    try expect(@abs(@as(i64, x.curve()[4].at) - 4980) < 8 and x.curve()[5].at == 5281);
    for (0..7) |_| try t.press(.{ .corner = 0 }, 2);
    try equal(0, x.curve().len);
    t.ui.command(t.s, .undo);
    try equal(1, x.curve().len);
}
test "a pedal is up or down, from where it was set to the next corner" {
    const x = try Strip.init(midi.pedal);
    defer x.deinit();
    x.twice(1000, 0.9);
    try x.stands(&.{ .{ 0, 0 }, .{ 960, 1 } }, 0);
    x.twice(3000, 0.2);
    x.drag(&.{ .{ 4200, 0.6 }, .{ 5000, 0.7 } });
    try x.stands(&.{ .{ 0, 0 }, .{ 960, 1 }, .{ 2880, 0 }, .{ 4080, 1 }, .{ 5040, 0 } }, 0);
    // Straight lines are not for pedals.
    x.t.ui.twin = true;
    x.drag(&.{ .{ 4400, 0.1 }, .{ 4600, 0.1 } });
    x.t.ui.twin = false;
    try x.stands(&.{ .{ 0, 0 }, .{ 960, 1 }, .{ 2880, 0 }, .{ 4080, 1 }, .{ 4320, 0 }, .{ 4800, 1 }, .{ 5040, 0 } }, 0);
}
test "a clip that is full takes no more corners, and keeps those it has" {
    const x = try Strip.init(midi.bend);
    defer x.deinit();
    const t = x.t;
    const c = x.r.clip();
    var many: [Curves.most - 5]Curves.Point = undefined;
    for (&many, 0..) |*p, i| p.* = .{ .at = @intCast(i), .value = @intCast(i % 2), .wheel = undefined };
    try expect(c.curves.put(.of(3, 1, null), &many));
    x.twice(1000, 0.5);
    x.twice(3000, 0.5);
    x.twice(5000, 0.5);
    try equal(3, x.curve().len);
    for ([_]bool{ false, true }) |free| {
        t.ui.fine = free;
        t.ui.status = "";
        x.drag(&.{ .{ 1500, -0.5 }, .{ 2500, 0.8 } });
        try expect(t.ui.status.len > 0);
        try expect(c.curves.count <= Curves.most and x.curve().len >= 3);
        while (x.curve().len != 3) t.ui.command(t.s, .undo);
    }
    t.ui.fine = false;
    try expect(x.r.clip().curves.put(.of(2, 1, null), many[0..1]));
    try equal(Curves.most - 1, x.r.clip().curves.count);
    // Room for one is left.
    x.twice(6000, 0.5);
    try expect(t.ui.status.len == 0 and x.curve().len == 4);
    x.twice(7000, 0.5);
    try expect(t.ui.status.len > 0 and x.curve().len == 4);
}
test "what the mouse draws goes with the picture, but not into another clip" {
    const x = try Strip.init(midi.modulation);
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const left = x.at(0, 0);
    t.ui.zoom(s, left[0], left[1], 4);
    const p = x.at(500, 0.5);
    t.ui.down(s, p[0], p[1], 1);
    const q = x.at(1000, 0.5);
    t.ui.move(s, q[0], q[1]);
    const far = struct {
        fn far(y: Strip) u32 {
            return y.curve()[y.curve().len - 2].at;
        }
    }.far;
    try equal(1199, far(x));
    // The wheel turns the picture under the mouse, which draws on.
    t.ui.wheel(s, q[0], q[1], 500, 0);
    try expect(far(x) > 1300);
    // Notes that come in meanwhile wait.
    try expect(t.ui.drag == .curve);
    const own = x.r.clip().curves;
    s.show(.{ .strip = 0, .scene = 0 });
    t.ui.move(s, q[0] + 90, q[1]);
    t.ui.up(s, q[0] + 90, q[1]);
    try equal(0, s.slot().?.clip.curves.count);
    s.show(.{ .strip = 0, .scene = 3 });
    try expect(Curves.same(own.all(), x.r.clip().curves.all()));
}
/// Renders so many ticks, as the window looks on.
fn run(t: Test, ticks: f64) void {
    var buf: [256]Pair = undefined;
    const from = t.s.engine.where() orelse 0;
    while ((t.s.engine.where() orelse 0) < from + ticks) {
        t.s.engine.render(&buf);
        _ = t.ui.tick(t.s);
    }
}
test "a recording shows the wheel that moved, and one undo takes all of it away" {
    const x = try Strip.init(null);
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const d = try Desk.init(t);
    defer d.deinit();
    const say = struct {
        fn bend(m: *Midi, value: u7) void {
            m.parse(Desk.keys, Midi.now(), &.{ 0xe0, 0, value });
        }
    };
    try expect(t.ui.key(s, 'r', .{}));
    run(t, 500);
    d.m.parse(Desk.keys, Midi.now(), &.{ 0x90, 60, 100, 0xd0, 50 });
    run(t, 100);
    // Pressure comes with the keys of many devices, so it does not get in the way.
    try expect(x.r.clip().curves.count > 0 and t.ui.curve.shows == null);
    d.m.parse(Desk.keys, Midi.now(), &.{ 0xd0, 0, 0x80, 60, 0 });
    for (0..20) |i| {
        say.bend(d.m, @intCast(64 + 3 * i));
        run(t, 30);
    }
    try equal(midi.bend, t.ui.curve.shows);
    try expect(x.curve().len > 1);
    // Somebody looks at something else, and it is not taken from him.
    t.ui.curve.shows = midi.modulation;
    say.bend(d.m, 10);
    run(t, 30);
    try equal(midi.modulation, t.ui.curve.shows);
    t.ui.curve.shows = midi.bend;
    // It ends while the wheel is still held, and that comes in a moment later.
    try expect(t.ui.key(s, 'r', .{}));
    const before = x.r.clip().curves;
    run(t, 100);
    const after = x.r.clip().curves;
    try expect(!Curves.same(before.all(), after.all()) and x.r.clip().count == 1);
    say.bend(d.m, 64);
    run(t, 100);
    try expect(Curves.same(after.all(), x.r.clip().curves.all()));
    t.ui.command(s, .undo);
    try expect(x.r.clip().count == 0 and x.r.clip().curves.count == 0);
    t.ui.command(s, .redo);
    try expect(x.r.clip().count == 1 and Curves.same(after.all(), x.r.clip().curves.all()));
    // In the picture of all lanes one button is rid of both.
    try t.click(.roll);
    x.r.clip().count = 0;
    try t.click(.clear);
    try equal(0, x.r.clip().curves.count);
    try t.gone(.clear);
}

test "MPE piano roll draws and clears expression on only the selected overlapping note" {
    const x = try Strip.init(null);
    defer x.deinit();
    const t = x.t;
    const c = x.r.clip();
    try expect(c.add(.{ .start = 0, .length = 1200, .pitch = 50, .velocity = 90, .lane = 1, .marked = true }));
    try expect(c.add(.{ .start = 0, .length = 1200, .pitch = 55, .velocity = 100, .lane = 1 }));
    Ui.panel.setMpe(t.ui, t.s, .{ .strip = 0, .what = .mode });
    try equal(.lower, t.s.strip().source.zone.mode);
    Ui.panel.setMpe(t.ui, t.s, .{ .strip = 0, .what = .bend, .by = -1 });
    try equal(24, t.s.strip().source.zone.range);
    try t.click(.{ .shows = 1 });
    try equal(0, t.ui.roll.expression.?);
    const p = try t.spot(.{ .expression = 0 });
    t.drag(p, .{ p[0] + 10, p[1] - 12 });
    try expect(c.played[0].expression.count >= 2);
    try equal(1, c.played[0].expression.member.channel);
    try equal(24, c.played[0].expression.member.range);
    try equal(0, c.played[1].expression.member.id);
    try t.press(.{ .expression = 0 }, 2);
    try equal(0, c.played[0].expression.count);
    for (0..4) |_| try t.click(.{ .shows = 1 });
    try t.click(.{ .expression = 0 });
    try expect(c.played[0].expression.release > 0);
    try equal(0, c.played[1].expression.release);
    try t.click(.{ .shows = 1 });
    try equal(midi.bend, x.wheel().number());
}

test "MPE copy between clips rehomes expression and leaves the source unchanged" {
    const x = try Strip.init(null);
    defer x.deinit();
    const t = x.t;
    const a = x.r.clip();
    var curve = midi.Mpe.Gesture{ .member = .{ .id = 12, .channel = 3 }, .release = 88 };
    curve.put(.{ .axis = .pitch, .at = 240, .value = 5400 });
    try expect(a.addGesture(.{ .start = 0, .length = 480, .lane = 1, .pitch = 44, .velocity = 90, .marked = true }, &curve));
    try expect(Ui.notes.copy(t.ui, t.s));
    try t.s.newClip(.{ .strip = 0, .scene = 4 });
    const b = x.r.clip();
    var other = curve;
    other.member.id = 11;
    other.data[0].value = 9100;
    try expect(b.addGesture(.{ .start = 0, .length = 480, .lane = 1, .pitch = 48, .velocity = 104 }, &other));
    t.ui.roll.at = 960;
    Ui.notes.paste(t.ui, t.s);
    try equal(2, b.count);
    try equal(9100, b.played[0].expression.points(&b.gestures)[0].value);
    try equal(5400, b.played[1].expression.points(&b.gestures)[0].value);
    try equal(88, b.played[1].expression.release);
    try expect(b.gestures.put(b.played[0..2], &b.played[1].expression, &other));
    try equal(5400, a.played[0].expression.points(&a.gestures)[0].value);
}
test "the pressure of a chosen key has a strip of its own" {
    const x = try Strip.init(midi.bend);
    defer x.deinit();
    const t = x.t;
    const c = x.r.clip();
    for ([_]u7{ 61, 61, 64 }, 0..) |p, i| try expect(c.add(.{ .start = @intCast(i * 480), .length = 240, .lane = 1, .pitch = p, .velocity = 90 }));
    var room: [Ui.wheels.most]u9 = undefined;
    for (c.played[0..c.count]) |*n| n.marked = true;
    const without = Ui.wheels.choices(c, 1, Ui.notes.keyOf(t.s), &room).len;
    for (c.played[0..c.count]) |*n| n.marked = n.pitch == 61;
    try equal(61, Ui.notes.keyOf(t.s));
    try equal(without + 1, Ui.wheels.choices(c, 1, Ui.notes.keyOf(t.s), &room).len);
    while (t.ui.curve.shows != @as(?u9, midi.numbers + 61)) try t.click(.{ .shows = 1 });
    try equal(Wheel.of(1, midi.pressure, 61), x.wheel());
    x.drag(&.{ .{ 0, 0.1 }, .{ 480, 0.8 } });
    try expect(x.curve().len > 1);
    try equal(61, x.curve()[0].wheel.key());
    // It is there once and not twice.
    try equal(without + 1, Ui.wheels.choices(c, 1, 61, &room).len);
}
