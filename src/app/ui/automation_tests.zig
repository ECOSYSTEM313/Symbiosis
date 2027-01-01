//! Tests of the automation view, with the mouse, the keys and a MIDI device.
const std = @import("std");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Drum = @import("../../rack/drum.zig");
const Track = @import("../../rack/track.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const style = @import("style.zig");
const panel = @import("panel.zig");
const Automation = Ui.Automation;
const Hands = Session.Hands;
const Curves = Track.Curves;
const Which = Ui.editor.Which;
const full = Curves.full;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// The last tick of the clip.
const end = 32 * 240 - 1;
/// How much a line of the tool for curves is bent.
const bow = 48;
/// A clip of two bars on a track with an echo, and everything that moves with it.
const View = struct {
    t: Test,
    echo: *Module,
    fn init() !View {
        const t = try Test.init();
        errdefer t.deinit();
        // Without the instrument there is less to go through.
        try t.s.unload(0);
        const echo = try t.s.load(0, .{ .kind = .echo }, null);
        try t.s.newClip(.{ .strip = 0, .scene = 3 });
        t.s.setLength(32);
        try t.click(.automate);
        try t.s.history.mark(t.s);
        return .{ .t = t, .echo = echo };
    }
    fn deinit(x: View) void {
        x.t.deinit();
    }
    /// A knob of the echo.
    fn knob(x: View, name: []const u8) Which {
        return .{ .knob = .{ .id = x.echo.id, .index = @intCast(index(x.echo, name)) } };
    }
    fn show(x: View, what: Which) void {
        Automation.choose(x.t.ui, x.t.s, what);
    }
    fn curves(x: View) *Curves {
        return x.t.s.at(x.t.s.open).?.curves();
    }
    /// The lane in sight.
    fn curve(x: View) []const Curves.Point {
        return Automation.sheet(x.t.ui, x.t.s).?.curve(x.curves());
    }
    /// Where a tick and a share of the way are.
    fn at(x: View, tick: f64, share: f64) [2]i32 {
        x.t.ui.draw(x.t.s);
        const z = Ui.clip.roll(x.t.ui, x.t.s);
        return .{ @divFloor(Ui.clip.scale(x.t.ui, x.t.s).x(tick), 2), z.y + 3 + @as(i32, @intFromFloat(@round((1 - share) * @as(f64, @floatFromInt(z.h - 6))))) };
    }
    /// From one place to the next with the mouse button down.
    fn drag(x: View, places: []const [2]f64) void {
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
    fn twice(x: View, p: [2]i32) void {
        for (1..3) |n| {
            x.t.ui.down(x.t.s, p[0], p[1], n);
            x.t.ui.up(x.t.s, p[0], p[1]);
        }
    }
    fn key(x: View, ch: u16) !void {
        try expect(x.t.ui.key(x.t.s, ch, .{}));
    }
    /// Ticks, shares of the way and bends. The mouse is not better than that.
    fn stands(x: View, want: []const struct { i64, f64, i8 }, ticks: u32) !void {
        errdefer for (x.curve()) |p| std.debug.print("{d}, {d:.3}, {d}\n", .{ p.at, @as(f64, @floatFromInt(p.value)) / full, p.bend });
        try equal(want.len, x.curve().len);
        for (want, x.curve()) |w, p| {
            try expect(@abs(w[0] - p.at) <= ticks);
            try near(w[1], @as(f64, @floatFromInt(p.value)) / full, 0.01);
            try equal(w[2], p.bend);
        }
    }
    /// The rows of the list that can be seen, of one sort.
    fn rows(x: View, comptime sort: std.meta.Tag(Ui.Action), out: *[256]@FieldType(Ui.Action, @tagName(sort))) []const @FieldType(Ui.Action, @tagName(sort)) {
        x.t.ui.draw(x.t.s);
        var n: usize = 0;
        for (x.t.ui.hits[0..x.t.ui.count]) |*h| if (h.action == sort) {
            out[n] = @field(h.action, @tagName(sort));
            n += 1;
        };
        return out[0..n];
    }
};
fn index(m: *const Module, name: []const u8) usize {
    return for (m.about.params, 0..) |*p, i| {
        if (std.mem.eql(u8, p.name, name)) break i;
    } else unreachable;
}

test "the automation opens with a button, a key and the menu, and leads back to the notes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.newClip(.{ .strip = 0, .scene = 3 });
    try t.gone(.{ .tool = .line });
    try t.click(.automate);
    // The level of the track comes first.
    const level = Which{ .knob = .{ .id = s.strips.items[0].channel.id } };
    try expect(t.ui.focus == .lane and std.meta.eql(Automation.seen(t.ui, s), level));
    _ = try t.spot(.{ .tool = .line });
    _ = try t.spot(.curve);
    try t.gone(.clear);
    try t.click(.automate);
    try expect(!t.ui.auto.on and t.ui.focus == .clip);
    // With its key from wherever somebody is.
    t.ui.tab = .devices;
    t.ui.low = false;
    try expect(t.ui.key(s, 'a', .{}));
    try expect(Automation.inSight(t.ui, s) and t.ui.focus == .lane);
    t.ui.command(s, .tab);
    try expect(!Automation.inSight(t.ui, s) and t.ui.focus == .clip);
    t.ui.command(s, .automation);
    try expect(Automation.inSight(t.ui, s));
    t.ui.command(s, .automation);
    try expect(!t.ui.auto.on);
    // Escape closes it, and NOTES leads to the piano roll.
    try expect(t.ui.key(s, 'A', .{}));
    try expect(t.ui.key(s, 0x1b, .{}) and !t.ui.auto.on);
    try t.click(.automate);
    try t.click(.roll);
    try expect(!t.ui.auto.on and t.ui.roll.on and t.ui.focus == .notes);
    _ = try t.spot(.notes);
    // An empty place has nothing to move, and says so.
    s.show(.{ .strip = 0, .scene = 9 });
    t.ui.command(s, .automation);
    try expect(t.ui.auto.on and !Automation.inSight(t.ui, s) and t.ui.focus == .clip and t.ui.status.len > 0);
    try t.gone(.{ .tool = .line });
    _ = try t.spot(.new_clip);
    t.ui.reset(s);
    try expect(t.ui.auto.on and t.ui.auto.chosen == null);
}
test "the list has everything on the tracks that moves, and nothing else" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    _ = try s.load(0, .{ .kind = .arpeggiator }, null);
    const synth = try s.load(0, .{ .kind = .sh101 }, null);
    const drums = try s.addTrack(.midi);
    const rack = try s.load(drums, .{ .kind = .drums }, null);
    s.show(.{ .strip = 0, .scene = 3 });
    // So that nothing has to be scrolled.
    t.ui.screen.resize(1280, 2400);
    t.ui.tall.set(.clip, 1700);
    var room: [256]Automation.Fold = undefined;
    var some: [256]Which = undefined;
    const folds = x.rows(.unfold, &room);
    // The MIDI, the mixer, and the three devices in the order of the sound.
    try equal(5, folds.len);
    for (folds, [_]u32{ 0, s.strips.items[0].channel.id, 0, synth.id, x.echo.id }) |f, id| try expect(id == 0 or f.module == id);
    var all: usize = 0;
    var copy = room;
    for (copy[0..5]) |f| {
        if (!std.meta.eql(f, t.ui.auto.open)) try t.click(.{ .unfold = f });
        const inside = x.rows(.ride, &some);
        all += inside.len;
        if (f == .midi) {
            try expect(inside.len == 10 and inside[0].wheel.code == midi.bend);
            continue;
        }
        const m = s.patch.find(f.module).?;
        var n: usize = 0;
        for (m.about.params, 0..) |*p, i| {
            // Nobody hears a send without a return.
            const offered = m.moves(i) and !p.hidden and !(m.kind == .channel and (Module.Strip.sendSlot(i) != null or Module.Strip.tapSlot(i) != null));
            if (!offered) continue;
            try equal(Hands.Knob{ .id = m.id, .index = @intCast(i) }, inside[n].knob);
            n += 1;
        }
        try expect(n == inside.len and n > 2);
        // Once more puts them away.
        try t.click(.{ .unfold = f });
        try equal(0, x.rows(.ride, &some).len);
    }
    try expect(all > 60);
    // SOLO is for the ears, and CUT is what it does to the others.
    const channel = s.strips.items[0].channel;
    for ([_]u16{ 3, 4 }) |i| try expect(!channel.moves(i));
    _ = try s.addTrack(.back);
    s.show(.{ .strip = 0, .scene = 3 });
    try t.click(.{ .unfold = .{ .module = channel.id } });
    const lanes = x.rows(.ride, &some);
    try equal(16 + Module.Strip.extra_start - Module.Strip.desk_start, lanes.len);
    for (lanes[16..], Module.Strip.desk_start..) |lane, i| {
        try equal(Hands.Knob{ .id = channel.id, .index = @intCast(i) }, lane.knob);
    }
    try expect(some[3].knob.index == Module.first_send);
    // The knobs of other tracks, of a return and of the master.
    try t.click(.{ .rides_of = 1 });
    copy = room;
    const pads = x.rows(.unfold, &room);
    try expect(pads.len > 1 and pads[0].module == s.strips.items[drums].channel.id and pads[1].pad.id == rack.id);
    try t.click(.{ .unfold = pads[1] });
    const kick = x.rows(.ride, &some);
    // Seven mixer controls per pad, followed by the pad's synth controls.
    const banks = Drum.controls;
    try expect(kick.len > banks.len + 5);
    for (banks, kick[0..banks.len]) |bank, item| {
        try equal(rack.id, item.knob.id);
        try equal(Drum.control(bank, pads[1].pad.index), item.knob.index);
    }
    const voice = s.patch.onPad(rack.id, @intCast(pads[1].pad.index)).?;
    try equal(voice.id, kick[banks.len].knob.id);
    const control = kick[banks.len + 1];
    try t.click(.{ .ride = control });
    try expect(std.meta.eql(Automation.seen(t.ui, s), control) and t.ui.focus == .lane);
    try t.click(.{ .rides_of = 1 });
    try equal(s.strips.items[2].channel.id, x.rows(.unfold, &room)[0].module);
    try t.click(.{ .rides_of = 1 });
    try equal(s.out.id, x.rows(.unfold, &room)[0].module);
    try t.click(.{ .rides_of = 1 });
    try equal(5, x.rows(.unfold, &room).len);
}
test "automation lists each available send and tap through P even after deleting return E" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const channel = s.strip().channel;
    for (0..Module.sends) |_| _ = try s.addTrack(.back);
    try s.removeStrip(5);
    s.show(.{ .strip = 0, .scene = 3 });
    t.ui.screen.resize(1280, 2400);
    t.ui.tall.set(.clip, 1700);
    x.show(.{ .knob = .{ .id = channel.id, .index = @intCast(Module.Strip.sendIndex(15)) } });
    var some: [256]Which = undefined;
    var listed: [Module.Strip.params.len]bool = @splat(false);
    for (x.rows(.ride, &some)) |lane| {
        try equal(channel.id, lane.knob.id);
        listed[lane.knob.index] = true;
    }
    for (0..Module.sends) |slot| {
        try equal(slot != 4, listed[Module.Strip.sendIndex(slot)]);
        try equal(slot != 4, listed[Module.Strip.tapIndex(slot)]);
    }
    try expect(listed[Module.Strip.trim] and listed[Module.Strip.vca] and listed[Module.Strip.preamp]);
}
test "steps, lines, curves and whatever a hand draws" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    x.show(x.knob("FEEDBACK"));
    // It stands at 45 of 120.
    const rest = 45.0 / 120.0;
    x.drag(&.{ .{ 500, 0.8 }, .{ 700, 0.8 }, .{ 730, 0.2 }, .{ 900, 0.2 } });
    try x.stands(&.{ .{ 479, rest, 0 }, .{ 480, 0.8, 0 }, .{ 719, 0.8, 0 }, .{ 720, 0.2, 0 }, .{ 959, 0.2, 0 }, .{ 960, rest, 0 } }, 0);
    // One undo for all that the hand did.
    t.ui.command(s, .undo);
    try equal(0, x.curve().len);
    // From where the mouse went down to where it is, whatever it did meanwhile.
    try x.key('2');
    try expect(t.ui.auto.tool == .line and std.mem.startsWith(u8, t.ui.status, "LINE"));
    x.drag(&.{ .{ 1000, 0.1 }, .{ 4000, 0.9 }, .{ 2900, 0.7 } });
    try x.stands(&.{ .{ 959, rest, 0 }, .{ 960, 0.1, 0 }, .{ 2880, 0.7, 0 }, .{ 2881, rest, 0 } }, 0);
    // A line that is bent, up and down.
    try t.click(.{ .tool = .curve });
    x.drag(&.{ .{ 0, 0 }, .{ 1900, 1 } });
    x.drag(&.{ .{ 3840, 1 }, .{ 7000, 0 }, .{ 9000, 0 } });
    try x.stands(&.{ .{ 0, 0, bow }, .{ 1920, 1, 0 }, .{ 1921, 0.4, 0 }, .{ 2880, 0.7, 0 }, .{ 2881, rest, 0 }, .{ 3839, rest, 0 }, .{ 3840, 1, -bow }, .{ end, 0, 0 } }, 0);
    try near(0.1 * full, Curves.at(x.curve(), 960) * 1, 0.09 * full);
    // By hand. A few corners do for it.
    try t.click(.wipe);
    try x.key('4');
    x.drag(&.{ .{ 100, 0.1 }, .{ 500, 0.3 }, .{ 900, 0.5 }, .{ 1300, 0.7 }, .{ 1700, 0.2 } });
    try expect(x.curve().len <= 6);
    try near(0.4, Curves.at(x.curve(), 700) / full, 0.02);
    try near(0.45, Curves.at(x.curve(), 1500) / full, 0.02);
    // Option draws a line with every tool, and Shift goes freely.
    try t.click(.wipe);
    try x.key('1');
    t.ui.twin = true;
    x.drag(&.{ .{ 0, 0.5 }, .{ 950, 0.9 }, .{ 1900, 1 } });
    t.ui.twin = false;
    try x.stands(&.{ .{ 0, 0.5, 0 }, .{ 1920, 1, 0 }, .{ 1921, rest, 0 } }, 0);
    t.ui.fine = true;
    x.drag(&.{ .{ 3000, 0.2 }, .{ 3100, 0.2 } });
    t.ui.fine = false;
    try expect(x.curve().len == 7 and x.curve()[4].at % 240 != 0);
}
test "what has a few positions only knows steps, and whole numbers stay whole" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    x.show(x.knob("MODE"));
    try t.click(.{ .tool = .line });
    // The others would do nothing here.
    x.drag(&.{ .{ 500, 0.8 }, .{ 900, 0.6 } });
    try x.stands(&.{ .{ 0, 0, 0 }, .{ 480, 1, 0 }, .{ 960, 0, 0 } }, 0);
    try expect(x.curve()[0].wheel.holds);
    t.ui.draw(t.s);
    for (t.ui.hits[0..t.ui.count]) |*h| try expect(h.action != .flex);
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("Ping pong", Automation.sheet(t.ui, t.s).?.says(full, &buf));
    // Nothing hits five and a half times.
    const player = try t.s.load(0, .{ .kind = .euclid }, null);
    const pulses = index(player, "PULSES");
    x.show(.{ .knob = .{ .id = player.id, .index = @intCast(pulses) } });
    x.drag(&.{ .{ 10, 5.4 / 32.0 }, .{ 200, 5.4 / 32.0 } });
    try near(5, player.valueAt(pulses, Curves.shareOf(@floatFromInt(x.curve()[0].value))), 0.01);
    // Zero decibels are easy to find, but not in the way of Shift.
    x.show(.{ .knob = .{ .id = t.s.strips.items[0].channel.id } });
    const level = t.s.strips.items[0].channel;
    const none = level.shareAt(0, 100);
    x.drag(&.{ .{ 10, none + 0.012 }, .{ 200, none + 0.012 } });
    try equal(Curves.valueOf(none), x.curve()[0].value);
    t.ui.fine = true;
    x.drag(&.{ .{ 1000, none + 0.012 }, .{ 1100, none + 0.012 } });
    try expect(Curves.valueOf(none) != x.curve()[x.curve().len - 2].value);
}
test "a line is bent at its middle, and a double click makes it straight" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    x.show(x.knob("MIX"));
    try t.click(.{ .tool = .line });
    x.drag(&.{ .{ 0, 0.1 }, .{ 3840, 0.9 } });
    try expect(x.curve().len == 3);
    // Down from the middle it starts more slowly.
    const mid = try t.spot(.{ .flex = 0 });
    const way = x.at(0, 0.1)[1] - x.at(0, 0.9)[1];
    t.drag(mid, .{ mid[0], mid[1] + @divTrunc(way, 4) });
    const p = x.curve()[0];
    try near(@as(f64, @floatFromInt(Curves.bendFor(0.25))), @as(f64, @floatFromInt(p.bend)), 2);
    try near(0.3, Curves.at(x.curve(), 1920) / full, 0.01);
    // The handle stays on the line.
    const now = try t.spot(.{ .flex = 0 });
    try expect(@abs(now[1] - mid[1] - @divTrunc(way, 4)) <= 1);
    t.drag(now, .{ now[0], now[1] - way });
    try expect(x.curve()[0].bend < -80);
    t.ui.command(s, .undo);
    try equal(p.bend, x.curve()[0].bend);
    x.twice(try t.spot(.{ .flex = 0 }));
    try equal(0, x.curve()[0].bend);
    // Near the middle it is straight as well.
    const flat = try t.spot(.{ .flex = 0 });
    t.drag(flat, .{ flat[0], flat[1] + 4 });
    try equal(0, x.curve()[0].bend);
    // What is level or steep cannot be bent.
    try t.gone(.{ .flex = 1 });
    try t.gone(.{ .flex = 2 });
}
test "the title of a lane goes out of the way of its curve" {
    const x = try View.init();
    defer x.deinit();
    const g = &x.t.ui.screen;
    x.show(x.knob("MIX"));
    const color = Automation.sheet(x.t.ui, x.t.s).?.color;
    // At the top, where the title is otherwise, and at the bottom.
    for ([_]f64{ 1, 0, 1 }) |share| {
        x.drag(&.{ .{ 0, share }, .{ end, share } });
        try x.stands(&.{ .{ 0, share, 0 }, .{ 31 * 240, share, 0 } }, 0);
        const p = x.at(300, share);
        try equal(color, g.pixels[@as(usize, @intCast(p[1] * 2)) * g.columns + @as(usize, @intCast(p[0] * 2))]);
    }
}
test "corners go by the grid, also by whole bars" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    x.show(x.knob("MIX"));
    x.twice(x.at(1000, 0.7));
    try x.stands(&.{.{ 960, 0.7, 0 }}, 0);
    for (0..Ui.notes.step_count - 4) |_| try t.click(.next_step);
    try std.testing.expectEqualStrings("1/1", Ui.notes.stepName(t.ui));
    const a = x.at(960, 0.7);
    t.drag(a, .{ x.at(3300, 0)[0], a[1] });
    try x.stands(&.{.{ 3840, 0.7, 0 }}, 0);
    x.twice(x.at(200, 0.2));
    x.twice(x.at(7000, 0.4));
    try x.stands(&.{ .{ 0, 0.2, 0 }, .{ 3840, 0.7, 0 }, .{ end, 0.4, 0 } }, 0);
    // Not past its neighbours, and not out of the clip.
    const b = x.at(3840, 0.7);
    t.drag(b, .{ x.at(end, 0)[0] + 90, b[1] });
    try expect(x.curve().len == 3 and x.curve()[1].at < end and x.curve()[1].at > 3840);
    x.twice(x.at(@floatFromInt(x.curve()[1].at), 0.7));
    try equal(2, x.curve().len);
    // Behind the clip nothing can be drawn.
    const far = x.at(end + 500, 0.5);
    t.ui.down(t.s, far[0], far[1], 1);
    try expect(t.ui.drag == .none and t.ui.status.len > 0);
}
test "clip automation shares long note grids and clamps the last corner to the clip" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    t.s.setLength(256);
    x.show(x.knob("MIX"));
    for (0..Ui.notes.step_count - 1) |_| try t.click(.next_step);
    try std.testing.expectEqualStrings("8/1", Ui.notes.stepName(t.ui));
    const middle = 8 * Track.bar;
    const last = 16 * Track.bar - 1;
    x.twice(x.at(28000, 0.7));
    x.twice(x.at(60000, 0.2));
    try x.stands(&.{ .{ middle, 0.7, 0 }, .{ last, 0.2, 0 } }, 0);
    Automation.nudge(t.ui, t.s, -1, 0, false);
    try equal(middle, t.ui.auto.at);
    Automation.nudge(t.ui, t.s, -1, 0, false);
    try equal(0, t.ui.auto.at);
    Automation.nudge(t.ui, t.s, 1, 0, false);
    try equal(middle, t.ui.auto.at);
    t.ui.fine = true;
    try equal(28001, Ui.editor.snap(t.ui, t.s, 28001));
}

test "START sets where a lane begins, and CLEAR takes all of it away" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const mix = index(x.echo, "MIX");
    x.show(x.knob("MIX"));
    try t.gone(.wipe);
    // A click takes what the knob says.
    x.echo.set(mix, 40);
    try t.click(.start);
    try x.stands(&.{.{ 0, 0.4, 0 }}, 0);
    try expect(t.ui.focus == .lane);
    // From there it turns like a knob.
    const p = try t.spot(.start);
    t.drag(p, .{ p[0], p[1] - 36 });
    try x.stands(&.{.{ 0, 0.6, 0 }}, 0);
    x.twice(x.at(1920, 0.9));
    try near(0.6, Automation.start(t.ui, s), 0.001);
    try t.press(.start, 2);
    try x.stands(&.{ .{ 0, 0.4, 0 }, .{ 1920, 0.9, 0 } }, 0);
    try equal(40, x.echo.get(mix));
    try t.click(.wipe);
    try expect(x.curve().len == 0 and x.curves().count == 0);
    try t.gone(.wipe);
    t.ui.command(s, .undo);
    try equal(2, x.curve().len);
}
test "the arrows go along a lane and set its corners, and Delete takes them away" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    x.show(x.knob("MIX"));
    const up = 0xf700;
    const down = 0xf701;
    const left = 0xf702;
    const right = 0xf703;
    for (0..3) |_| try x.key(right);
    try equal(720, t.ui.auto.at);
    try x.key(left);
    // It stands at 30 percent.
    for (0..5) |_| try x.key(up);
    try x.stands(&.{.{ 480, 0.35, 0 }}, 0);
    try expect(t.ui.key(s, right, .{ .shift = true }) and t.ui.auto.at == 3840);
    try expect(t.ui.key(s, down, .{ .shift = true }));
    try x.stands(&.{ .{ 480, 0.35, 0 }, .{ 3840, 0.25, 0 } }, 0);
    // The clip still is the same one, and its style, too.
    try expect(s.open.scene == 3);
    // Without a corner here, the lane is meant. With one, only that.
    try x.key(0x7f);
    try x.stands(&.{.{ 480, 0.35, 0 }}, 0);
    try x.key(0x7f);
    try expect(x.curve().len == 0 and t.ui.status.len > 0 and s.at(s.open) != null);
    t.ui.command(s, .undo);
    try equal(1, x.curve().len);
    // To the ends, and no further.
    for (0..3) |_| try expect(t.ui.key(s, right, .{ .shift = true }));
    try equal(end, t.ui.auto.at);
    for (0..4) |_| try expect(t.ui.key(s, left, .{ .shift = true }));
    try equal(0, t.ui.auto.at);
}
test "a track that goes while the mouse is still down leaves no lane to the keys" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    _ = try s.addTrack(.midi);
    s.show(.{ .strip = 0, .scene = 3 });
    x.show(x.knob("MIX"));
    try x.key(0xf700);
    try expect(x.curve().len > 0 and t.ui.focus == .lane);
    const p = try t.spot(.{ .remove_track = 0 });
    t.ui.down(s, p[0], p[1], 1);
    try expect(s.strips.items.len == 1 and s.at(s.open) == null and t.ui.focus == .lane);
    for ([_]u16{ 0x7f, '1', '[', '{', 't', 0xf700, 0xf702 }) |ch| {
        t.ui.focus = .lane;
        _ = t.ui.key(s, ch, .{});
    }
    for ([_]Ui.Command{ .delete, .copy, .cut, .paste }) |c| {
        t.ui.focus = .lane;
        t.ui.command(s, c);
    }
    t.ui.up(s, p[0], p[1]);
    t.ui.draw(s);
    try expect(t.ui.focus == .clip);
}
test "a lane is copied to another knob and into another clip" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    x.show(x.knob("MIX"));
    try t.click(.{ .tool = .curve });
    x.drag(&.{ .{ 0, 0 }, .{ 3840, 1 } });
    t.ui.command(s, .copy);
    // From zero to 120 it goes just as far up.
    x.show(x.knob("FEEDBACK"));
    t.ui.command(s, .paste);
    try x.stands(&.{ .{ 0, 0, bow }, .{ 3840, 1, 0 }, .{ 3841, 0.3, 0 } }, 0);
    try expect(x.curves().count == 6);
    // A choice gets steps of it, and a wheel that goes both ways all of its way.
    x.show(x.knob("MODE"));
    t.ui.command(s, .paste);
    for (x.curve()) |p| try expect((p.value == 0 or p.value == full) and p.bend == 0);
    x.show(.{ .wheel = .of(@intCast(s.lane()), midi.bend, null) });
    t.ui.command(s, .paste);
    try expect(x.curve()[0].value == -full and x.curve()[1].value == full);
    // Cutting takes it out of here.
    x.show(x.knob("MIX"));
    t.ui.command(s, .cut);
    try equal(0, x.curve().len);
    // Into the clip below, which moves the same echo.
    s.show(.{ .strip = 0, .scene = 4 });
    try s.newClip(s.open);
    // Without the view, nobody knows where it should go.
    try t.click(.automate);
    try expect(!t.ui.auto.on);
    t.ui.command(s, .paste);
    try expect(x.curves().count == 0 and t.ui.status.len > 0);
    try t.click(.automate);
    try expect(std.meta.eql(Automation.seen(t.ui, s), x.knob("MIX")));
    t.ui.command(s, .paste);
    try equal(3, x.curve().len);
    // What was copied last is what comes.
    t.ui.focus = .clip;
    t.ui.command(s, .copy);
    s.show(.{ .strip = 0, .scene = 5 });
    t.ui.command(s, .paste);
    try expect(s.at(s.open) != null and x.curves().count == 3);
}
test "the brackets go from knob to knob and from device to device" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const channel = s.strips.items[0].channel.id;
    // Walk the channel, skipping solo, the derived cut and absent returns.
    const knobs = [_]u16{ 1, 2, 9, 10, 11, 12, 13, 19, 20, 21, 22, 23, 24 };
    for (knobs) |idx| {
        try x.key(']');
        try equal(Which{ .knob = .{ .id = channel, .index = idx } }, Automation.seen(t.ui, s));
    }
    const desk = Module.Strip.params[Module.Strip.desk_start..Module.Strip.extra_start];
    for (desk, Module.Strip.desk_start..) |_, i| {
        try x.key(']');
        try equal(Which{ .knob = .{ .id = channel, .index = @intCast(i) } }, Automation.seen(t.ui, s));
    }
    for ([_]Which{ x.knob("MODE"), x.knob("SYNC") }) |want| {
        try x.key(']');
        try equal(want, Automation.seen(t.ui, s));
    }
    for (0..knobs.len + desk.len + 3) |_| try x.key('[');
    // Before the mixer come the wheels, and before those the echo again.
    try expect(Automation.seen(t.ui, s) == .wheel);
    try x.key('}');
    try equal(Which{ .knob = .{ .id = channel } }, Automation.seen(t.ui, s));
    try x.key('}');
    try equal(x.knob("MODE"), Automation.seen(t.ui, s));
    try x.key('}');
    try expect(Automation.seen(t.ui, s) == .wheel);
    try x.key('[');
    try equal(x.echo.about.params.len - 1, Automation.seen(t.ui, s).knob.index);
    // The knob in sight is in sight in the list as well.
    _ = try t.spot(.{ .ride = Automation.seen(t.ui, s) });
    // Without the view they go through the styles.
    try x.key(0x1b);
    const old = s.slot().?.style;
    try x.key(']');
    try expect(s.slot().?.style != old);
    try expect(!t.ui.key(s, '}', .{}) and !t.ui.key(s, 't', .{}) and !t.ui.key(s, '2', .{}));
}
test "whatever is turned comes into sight, and other clips show the same knob of their track" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const channel = s.strips.items[0].channel;
    try t.click(.{ .knob = .{ .id = channel.id, .index = 1 } });
    try equal(Which{ .knob = .{ .id = channel.id, .index = 1 } }, Automation.seen(t.ui, s));
    try t.click(.{ .fader = channel.id });
    try equal(Which{ .knob = .{ .id = channel.id } }, Automation.seen(t.ui, s));
    // What nothing moves is no reason to leave.
    try t.click(.{ .choice = .{ .setting = .{ .id = channel.id, .index = 3 }, .by = 1 } });
    try equal(Which{ .knob = .{ .id = channel.id } }, Automation.seen(t.ui, s));
    t.ui.tab = .devices;
    const feedback = x.knob("FEEDBACK").knob;
    Ui.devices.reveal(t.ui, s, x.echo.id);
    try t.click(.{ .knob = .{ .id = feedback.id, .index = feedback.index } });
    try expect(t.ui.key(s, 'a', .{}));
    try equal(x.knob("FEEDBACK"), Automation.seen(t.ui, s));
    // A track with an echo of its own, and one without.
    const second = try s.addTrack(.midi);
    const other = try s.load(second, .{ .kind = .echo }, null);
    const third = try s.addTrack(.midi);
    for ([_]usize{ second, third }) |i| try s.newClip(.{ .strip = i, .scene = 3 });
    s.show(.{ .strip = 0, .scene = 3 });
    t.ui.draw(s);
    s.show(.{ .strip = second, .scene = 3 });
    t.ui.draw(s);
    try equal(Hands.Knob{ .id = other.id, .index = feedback.index }, Automation.seen(t.ui, s).knob);
    s.show(.{ .strip = third, .scene = 3 });
    t.ui.draw(s);
    try equal(Hands.Knob{ .id = s.strips.items[third].channel.id }, Automation.seen(t.ui, s).knob);
    // An echo that is gone cannot be seen any more.
    s.show(.{ .strip = second, .scene = 3 });
    t.ui.draw(s);
    x.show(.{ .knob = .{ .id = other.id, .index = 0 } });
    try s.removeModule(other.id);
    try equal(s.strips.items[second].channel.id, Automation.seen(t.ui, s).knob.id);
    t.ui.draw(s);
}
test "until somebody chooses a knob, the view opens with one that moves" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const Id = struct {
        fn seen(y: View) Which {
            y.t.ui.draw(y.t.s);
            return Automation.seen(y.t.ui, y.t.s);
        }
    };
    const level = Which{ .knob = .{ .id = s.strips.items[0].channel.id } };
    const first = s.open;
    try expect(std.meta.eql(Id.seen(x), level));
    // Another clip of the track, in which the echo moves.
    try s.newClip(.{ .strip = 0, .scene = 4 });
    const c = x.curves();
    const mix = x.knob("MIX").knob;
    _ = c.set(c.place(mix, false).?, 0, 0, 5).?;
    const other = s.open;
    s.show(first);
    try expect(std.meta.eql(Id.seen(x), level));
    t.ui.auto.under = 1000;
    s.show(other);
    try expect(std.meta.eql(Id.seen(x), .{ .knob = mix }));
    // The list goes to the lanes of the clip, however far down it was.
    try equal(0, t.ui.auto.under);
    // It stays in sight without its lane, too.
    try t.click(.wipe);
    try expect(x.curves().count == 0 and std.meta.eql(Id.seen(x), .{ .knob = mix }));
    // Whatever somebody has turned is there in every clip.
    x.show(x.knob("FEEDBACK"));
    s.show(first);
    try expect(std.meta.eql(Id.seen(x), x.knob("FEEDBACK")));
    s.show(other);
    try expect(std.meta.eql(Id.seen(x), x.knob("FEEDBACK")));
    // On a track without an echo nobody has chosen anything yet.
    const second = try s.addTrack(.midi);
    try s.newClip(.{ .strip = second, .scene = 3 });
    try expect(std.meta.eql(Id.seen(x), .{ .knob = .{ .id = s.strips.items[second].channel.id } }) and !t.ui.auto.meant);
}
test "the lanes of a clip are listed, chosen and taken away" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    var some: [256]Which = undefined;
    const c = x.curves();
    try expect(c.put(.of(2, midi.modulation, null), &.{.{ .at = 0, .value = 50, .wheel = undefined }}));
    // Once the list has been seen, it stays where it is.
    t.ui.draw(s);
    x.show(x.knob("MIX"));
    x.twice(x.at(960, 0.5));
    var gone: [256]Which = undefined;
    const lanes = x.rows(.unride, &gone);
    try expect(lanes.len == 2 and lanes[0].wheel.lane == 2 and std.meta.eql(lanes[1], x.knob("MIX")));
    // The wheel belongs to another lane of the clip, which the keys play then.
    try t.click(.{ .ride = lanes[0] });
    try expect(s.lane() == 2 and Automation.seen(t.ui, s).wheel.lane == 2 and x.curve().len == 1);
    try expect(x.rows(.ride, &some).len >= 12);
    try t.click(.{ .unride = x.knob("MIX") });
    try expect(c.count == 1);
    t.ui.command(s, .undo);
    try expect(x.curves().count == 2);
    // Another lane of the keys means its own wheel.
    s.pickLane(1);
    try expect(Automation.seen(t.ui, s).wheel.lane == 1 and x.curve().len == 0);
}
test "what the clips of a track do is chosen here, in the mixer and with a key" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const strip = &s.strips.items[0];
    for ([_]Hands.Mode{ .touch, .latch, .off, .read }) |mode| {
        try t.click(.{ .mode = mode });
        try expect(strip.mode == mode and t.ui.status.len > 20);
    }
    for ([_]Hands.Mode{ .touch, .latch }) |mode| {
        try t.click(.{ .next_mode = 0 });
        try equal(mode, strip.mode);
    }
    for ([_]Hands.Mode{ .off, .touch_latch, .read }) |mode| {
        try x.key('t');
        try equal(mode, strip.mode);
    }
    // One gesture at a time comes back.
    t.ui.command(s, .undo);
    try equal(.touch_latch, s.strips.items[0].mode);
    // Each place for itself. A return has no clips.
    _ = try s.addTrack(.back);
    try t.gone(.{ .next_mode = 1 });
}
test "what is turned while a track writes goes into its clip, and RESUME gives a knob back" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const fader = s.strips.items[0].channel;
    x.show(.{ .knob = .{ .id = fader.id } });
    s.setMode(0, .touch);
    const play = struct {
        fn f(y: View, ticks: usize) void {
            var buf: [32 * 25]Pair = undefined;
            for (0..ticks / 32) |_| {
                y.t.s.engine.render(&buf);
                _ = y.t.ui.tick(y.t.s);
            }
        }
    }.f;
    s.launch(s.open);
    play(x, 960);
    try t.gone(.regain);
    const p = try t.spot(.{ .fader = fader.id });
    t.ui.down(s, p[0], p[1], 1);
    for (0..10) |i| {
        t.ui.move(s, p[0], p[1] + 4 * @as(i32, @intCast(i + 1)));
        play(x, 64);
    }
    try expect(s.hands.writes(.{ .id = fader.id }));
    // The knob is red meanwhile.
    try equal(style.red, panel.mark(s, fader, 0).?);
    const low = fader.heard(0);
    t.ui.up(s, p[0], p[1] + 40);
    try expect(!s.hands.writing() and x.curve().len > 2 and low < 60);
    try near(low, fader.valueAt(0, Curves.shareOf(Curves.at(x.curve(), 960 + 630))), 2);
    try equal(100, fader.get(0));
    try equal(style.cv, panel.mark(s, fader, 0).?);
    // One undo takes all of it back.
    t.ui.command(s, .undo);
    play(x, 64);
    try expect(x.curve().len == 0 and panel.mark(s, s.strips.items[0].channel, 0) == null);
    t.ui.command(s, .redo);
    // On a track that only reads, a hand is stronger until somebody says otherwise.
    s.setMode(0, .read);
    play(x, 64);
    const now = s.strips.items[0].channel;
    t.drag(p, .{ p[0], p[1] + 20 });
    try expect(Hands.stubborn(s) and t.ui.status.len > 0);
    try equal(style.dim, panel.mark(s, now, 0).?);
    try t.click(.regain);
    try expect(!Hands.stubborn(s));
    try t.gone(.regain);
    // The menu can do the same.
    t.drag(p, .{ p[0], p[1] + 20 });
    try expect(Hands.stubborn(s));
    t.ui.command(s, .regain);
    try expect(!Hands.stubborn(s) and t.ui.status.len == 0);
    t.ui.command(s, .regain);
    try expect(t.ui.status.len > 0);
}
test "a device turns knobs into the clip, and its buttons change what the track does" {
    const x = try View.init();
    defer x.deinit();
    const t = x.t;
    const s = t.s;
    const d = try Desk.init(t);
    defer d.deinit();
    const mix = x.knob("MIX").knob;
    const id = s.strips.items[0].module.id;
    // The rows of the list are blue, too.
    x.show(x.knob("MIX"));
    t.ui.auto.seek = .knob;
    try t.click(.map);
    try t.click(.{ .ride = x.knob("MIX") });
    d.tick();
    d.say(Desk.knobs, &.{ 0xb0, 21, 90 });
    try t.click(.{ .mode = .off });
    d.tick();
    d.say(Desk.knobs, &.{ 0xb0, 22, 90 });
    try t.click(.regain);
    d.tick();
    d.say(Desk.knobs, &.{ 0x90, 60, 100 });
    try expect(s.remote.links.items.len == 3 and s.strips.items[0].mode == .read);
    try t.click(.map);
    // Each mode on the way of a knob.
    for ([_]u7{ 0, 32, 64, 96, 127 }, std.enums.values(Hands.Mode)) |v, mode| {
        d.say(Desk.knobs, &.{ 0xb0, 22, v });
        try equal(mode, s.strips.items[0].mode);
    }
    try expect(s.remote.find(.{ .mode = id }) != null);
    d.say(Desk.knobs, &.{ 0xb0, 22, 45 });
    s.launch(s.open);
    var buf: [256]Pair = undefined;
    for (0..20) |k| {
        d.say(Desk.knobs, &.{ 0xb0, 21, @intCast(40 + 4 * k) });
        s.engine.render(&buf);
    }
    d.tick();
    try expect(s.hands.writes(mix) and x.curve().len > 1);
    // What it turns is in sight.
    try equal(x.knob("MIX"), Automation.seen(t.ui, s));
}
test "sounds move as well, and what they play is seen behind the lane" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.audio);
    const spot = Session.Spot{ .strip = i, .scene = 0 };
    const frames = try std.testing.allocator.alloc(Pair, 48000);
    for (frames, 0..) |*f, k| f.* = @splat(@sin(@as(f32, @floatFromInt(k)) / 20));
    try s.addSound(spot, try .init(std.testing.allocator, "wave", 48000, frames));
    s.show(spot);
    t.ui.master = false;
    const steps = Ui.clip.steps(s);
    try t.click(.automate);
    _ = try t.spot(.curve);
    // No wheels in the list, for there is no device to move them.
    t.ui.draw(s);
    for (t.ui.hits[0..t.ui.count]) |*h| try expect(h.action != .unfold or h.action.unfold != .midi);
    const x = View{ .t = t, .echo = undefined };
    x.twice(x.at(0, 0.2));
    try t.click(.{ .tool = .line });
    x.drag(&.{ .{ 240, 0.2 }, .{ 960, 0.8 } });
    try expect(x.curve().len > 1);
    try equal(steps, Ui.clip.steps(s));
    try t.click(.roll);
    try expect(!t.ui.auto.on);
    _ = try t.spot(.wave);
}

test "song lanes draw without clips, survive undo, project reload and export copy" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.visit(s, .timeline);
    try expect(s.opened() == null);
    try t.click(.song_lanes);
    try expect(s.time.write_song and Automation.inSight(ui, s));
    const z = Ui.clip.roll(ui, s);
    try t.click(.{ .tool = .line });
    t.drag(.{ z.x + 30, z.y + 22 }, .{ z.x + 268, z.y + z.h - 40 });
    try expect(s.time.lanes.count >= 2);
    ui.command(s, .undo);
    try equal(0, s.time.lanes.count);
    ui.command(s, .redo);
    try expect(s.time.lanes.count >= 2);
    const sheet = Automation.sheet(ui, s).?;
    const long = Track.Clip.max_steps * Track.ticks_per_step + 960;
    try expect(Ui.editor.set(s, &sheet, long, full) != null);
    const Project = @import("../project.zig");
    const a = std.testing.allocator;
    const text = try Project.write(a, s);
    defer a.free(text);
    const loaded = try Project.read(a, 48000, text);
    defer loaded.destroy();
    try expect(!loaded.time.write_song);
    const copy = try Project.fork(a, s, 44100);
    defer copy.destroy();
    Project.steady(copy, 115);
    for ([_]*Session{ loaded, copy }) |other| {
        const lane = other.time.lanes.of(other.time.lanes.lookup(.{ .id = other.strip().channel.id }).?);
        try equal(long, lane[lane.len - 1].at);
        try equal(full, lane[lane.len - 1].value);
    }
    try expect(ui.key(s, 'A', .{ .shift = true }));
    try expect(!s.time.write_song);
}

test "song lanes play across empty bars, respect OFF and record touch and latch" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.visit(s, .timeline);
    try t.click(.song_lanes);
    const m = s.strip().channel;
    const key = Curves.Knob{ .id = m.id };
    const sheet = Automation.sheet(t.ui, s).?;
    try expect(Ui.editor.set(s, &sheet, 0, full) != null);
    try expect(Ui.editor.set(s, &sheet, Track.bar * 4, 0) != null);
    var audio: [256]Pair = undefined;
    s.engine.playing.store(true, .release);
    s.engine.render(&audio);
    try expect(m.led(0) != null);
    try near(m.valueAt(0, 1), m.led(0).?, 2);
    s.setMode(s.open.strip, .off);
    s.engine.render(&audio);
    try expect(m.led(0) == null);
    s.setMode(s.open.strip, .touch);
    s.engine.render(&audio);
    const before = m.get(0);
    Hands.hold(s, key, null);
    Hands.turn(s, key, 0.3);
    s.engine.render(&audio);
    Hands.leave(s, key);
    try expect(!s.hands.writing());
    try equal(before, m.get(0));
    try expect(s.time.lanes.count > 2);
    s.setMode(s.open.strip, .latch);
    try expect(Hands.writeAll(s));
    try expect(s.hands.writing());
    s.engine.render(&audio);
    try expect(Hands.follow(s));
    t.ui.songLanes(s);
    try expect(!s.hands.writing() and !s.time.write_song);
}

test "song lanes take priority while a clip retains its own curve" {
    const v = try View.init();
    defer v.deinit();
    const t = v.t;
    const s = t.s;
    const m = s.strip().channel;
    v.show(.{ .knob = .{ .id = m.id } });
    Automation.setStart(t.ui, s, 0.25);
    const before = v.curve()[0].value;
    try expect(Automation.copy(t.ui, s));
    try t.click(.song_lanes);
    Automation.paste(t.ui, s);
    try equal(before, s.time.lanes.points[0].value);
    Automation.setStart(t.ui, s, 0.8);
    t.ui.songLanes(s);
    try equal(before, v.curve()[0].value);
    s.launch(s.open);
    s.engine.playing.store(true, .release);
    var audio: [256]Pair = undefined;
    s.engine.render(&audio);
    try near(m.valueAt(0, 0.8), m.led(0).?, 2);
    t.ui.songLanes(s);
    Ui.editor.remove(s, .{ .knob = .{ .id = m.id } });
    s.engine.render(&audio);
    try near(m.valueAt(0, 0.25), m.led(0).?, 2);
}

test "song lanes move and smooth a selected interval without losing neighbouring points" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .timeline);
    try t.click(.song_lanes);
    const sheet = Automation.sheet(ui, s).?;
    for ([_]i16{ 0, 0, full, 0, 0, full }, [_]u32{ 0, 960, 1440, 1919, 1920, 6000 }) |v, tick| try expect(Ui.editor.set(s, &sheet, tick, v) != null);
    ui.timeline.range = .{ .first = 0, .last = 0, .from = 960, .to = 1920 };
    try t.click(.lane_range);
    try t.click(.lane_smooth);
    const lane = &s.time.lanes;
    try equal(full / 2, sheet.curve(lane)[2].value);
    try equal(0, sheet.curve(lane)[0].value);
    const before = Curves.at(sheet.curve(lane), 2300);
    ui.command(s, .cut);
    try equal(@as(f64, @floatFromInt(sheet.rest.?)), Curves.at(sheet.curve(lane), 1440));
    try near(before, Curves.at(sheet.curve(lane), 2300), 1);
    ui.auto.at = 3000;
    ui.command(s, .paste);
    try equal(@as(f64, full / 2), Curves.at(sheet.curve(lane), 3480));
    try equal(@as(f64, full), Curves.at(sheet.curve(lane), 6000));
    const n = lane.count;
    ui.auto.at = Session.Timeline.longest - 1;
    Automation.paste(ui, s);
    try equal(n, lane.count);
    try expect(ui.key(s, '5', .{}));
    try expect(ui.auto.span == null);
}

test "song lanes follow meter changes and let go of an unplugged device" {
    const v = try View.init();
    defer v.deinit();
    const t = v.t;
    const s = t.s;
    try t.click(.song_lanes);
    const k = v.knob("MIX");
    v.show(k);
    t.ui.roll.step = 5; // Eighth-note triplets restart at the shortened bar.
    try s.time.meters.set(1200, 1);
    try equal(@as(f64, 1200), Ui.editor.snap(t.ui, s, 1201));
    Automation.setStart(t.ui, s, 0.75);
    try expect(s.time.lanes.lookup(k.knob) != null);
    try s.history.mark(s);
    try s.removeModule(v.echo.id);
    t.ui.mark(s);
    try equal(0, s.time.lanes.count);
    t.ui.command(s, .undo);
    try expect(s.time.lanes.lookup(k.knob) != null);
}

test "A1 Motion protects original, keeps a single undoable lane, rejects conflict" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.unload(0);
    const m = try s.load(0, .{ .kind = .cl1_morph }, null);
    try s.newClip(.{ .strip = 0, .scene = 3 });
    s.setLength(64);
    try t.click(.automate);
    const ui = t.ui;
    const k = Curves.Knob{ .id = m.id, .index = @intCast(index(m, "OPEN")) };
    const c = s.at(s.open).?.curves();
    const neighbor = c.place(.{ .id = m.id, .index = @intCast(index(m, "DRIVE")) }, false).?;
    try expect(c.put(neighbor, &.{.{ .wheel = neighbor, .at = 120, .value = 321 }}));
    try s.history.mark(s);
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview == null);
    Automation.choose(ui, s, .{ .knob = k });
    try t.click(.{ .a1 = .start });
    try expect(Automation.ghost(ui, s) != null);
    try t.click(.{ .a1 = .cancel });
    try expect(c.lookup(k) == null);
    try t.click(.{ .a1 = .start });
    try t.click(.{ .a1 = .timing });
    const points = ui.auto.preview.?.points;
    try equal(9600, points[1].at);
    try t.click(.{ .a1 = .keep });
    for (c.of(c.lookup(k).?), points) |p, q| {
        try equal(p.at, q.at);
        try equal(p.value, q.value);
    }
    try equal(321, c.of(neighbor)[0].value);
    const Project = @import("../project.zig");
    const bytes = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(bytes);
    const reopened = try Project.read(std.testing.allocator, 48000, bytes);
    defer reopened.destroy();
    const saved = reopened.at(s.open).?.curves();
    try expect(Curves.same(saved.of(saved.lookup(k).?), c.of(c.lookup(k).?)));
    ui.command(s, .undo);
    try expect(s.at(s.open).?.curves().lookup(k) == null);
    ui.command(s, .redo);
    try expect(s.at(s.open).?.curves().lookup(k) != null);
    ui.command(s, .undo);
    Automation.choose(ui, s, .{ .knob = k });
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview != null);
    const w = s.time.lanes.place(k, false).?;
    try expect(s.time.lanes.put(w, &.{.{ .wheel = w, .at = 0, .value = 15 }}));
    Automation.gesture(ui, s, .keep);
    try expect(s.at(s.open).?.curves().lookup(k) == null);
    try expect(ui.auto.preview == null);
}

test "A1 Motion isolated audition and kept points render identically from clip zero" {
    try compareMotion(.start);
}

test "A2 Motion isolated audition and kept points render identically from clip zero" {
    try compareMotion(.suggest);
}

fn compareMotion(action: Automation.Gesture) !void {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.unload(0);
    const m = try s.load(0, .{ .kind = .cl1_morph }, null);
    try s.newClip(.{ .strip = 0, .scene = 0 });
    s.setLength(16);
    try expect(s.slot().?.clip.add(.{ .start = 0, .length = 3700, .lane = 0, .pitch = 57, .velocity = 90 }));
    try expect(m.setNamed("OPEN", 25));
    try t.click(.automate);
    const k = Curves.Knob{ .id = m.id, .index = @intCast(index(m, "OPEN")) };
    Automation.choose(t.ui, s, .{ .knob = k });
    try t.click(.{ .a1 = action });
    const render = @import("motion_preview.zig").render;
    const original = try render(s, k, null);
    defer original.release();
    const draft = try render(s, k, Automation.ghost(t.ui, s).?);
    defer draft.release();
    try expect(!std.mem.eql(u8, std.mem.sliceAsBytes(original.frames), std.mem.sliceAsBytes(draft.frames)));
    try t.click(.{ .a1 = .keep });
    const kept = try render(s, k, null);
    defer kept.release();
    try expect(std.mem.eql(u8, std.mem.sliceAsBytes(kept.frames), std.mem.sliceAsBytes(draft.frames)));
}

test "A1 Motion rejects stale, missing, occupied, writing and full targets" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.unload(0);
    const m = try s.load(0, .{ .kind = .cl1_morph }, null);
    try s.newClip(.{ .strip = 0, .scene = 0 });
    s.setLength(64);
    try t.click(.automate);
    const k = Curves.Knob{ .id = m.id, .index = @intCast(index(m, "MORPH")) };
    const ui = t.ui;
    Automation.choose(ui, s, .{ .knob = k });
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview != null);
    s.setLength(32);
    Automation.gesture(ui, s, .keep);
    const c = s.opened().?.curves();
    try expect(ui.auto.preview == null and c.count == 0);
    s.setMode(0, .touch);
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview == null);
    s.setMode(0, .read);
    const w = c.place(k, false).?;
    try expect(c.put(w, &.{.{ .at = 1, .value = 44, .wheel = w }}));
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview == null and c.points[0].value == 44);
    try expect(c.put(w, &.{}));
    for (0..Curves.room) |i| {
        const lane = c.place(.{ .id = @intCast(1000 + i), .index = 0 }, false).?;
        try expect(c.put(lane, &.{.{ .at = 0, .value = 100, .wheel = lane }}));
    }
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview == null and c.count == Curves.room);
    c.* = .{};
    const other = c.place(.{ .id = m.id, .index = @intCast(index(m, "LEVEL")) }, false).?;
    for (&c.points, 0..) |*point, i| point.* = .{ .at = @intCast(i), .value = 512, .wheel = other };
    c.count = Curves.most;
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview == null and c.count == Curves.most);
    c.* = .{};
    const bank = try s.load(0, .{ .kind = .macros }, null);
    try s.patch.lead(.{ .from = bank.id, .macro = 0, .to = k.id, .index = k.index });
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview == null);
    s.patch.unlead(k.id, k.index);
    c.* = .{};
    Automation.gesture(ui, s, .start);
    try expect(ui.auto.preview != null);
    try s.unload(0);
    Automation.gesture(ui, s, .keep);
    try expect(ui.auto.preview == null and s.opened().?.curves().count == 0);
}

test "A1 Motion lane changes stop only their own audition" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.unload(0);
    const m = try s.load(0, .{ .kind = .cl1_morph }, null);
    try s.newClip(.{ .strip = 0, .scene = 0 });
    s.setLength(16);
    try expect(s.slot().?.clip.add(.{ .start = 0, .length = 3600, .lane = 0, .pitch = 57, .velocity = 90 }));
    try t.click(.automate);
    const open = Which{ .knob = .{ .id = m.id, .index = @intCast(index(m, "OPEN")) } };
    const morph = Which{ .knob = .{ .id = m.id, .index = @intCast(index(m, "MORPH")) } };
    const bus = &s.engine.preview;
    Automation.choose(t.ui, s, open);
    Automation.gesture(t.ui, s, .start);
    const before = bus.serial;
    Automation.gesture(t.ui, s, .hear);
    try equal(before + 1, bus.serial);
    var audio: [1024]Pair = @splat(@splat(0));
    bus.mix(48000, &audio); // Adopt the audition.
    bus.mix(48000, &audio);
    const silence: [1024]Pair = @splat(@splat(0));
    try expect(!std.mem.eql(u8, std.mem.asBytes(&silence), std.mem.asBytes(&audio)));
    Automation.choose(t.ui, s, morph);
    try equal(before + 2, bus.serial);
    bus.mix(48000, &audio); // Finish the normal preview fade.
    audio = silence;
    bus.mix(48000, &audio);
    try expect(std.mem.eql(u8, std.mem.asBytes(&silence), std.mem.asBytes(&audio)));
    try expect(t.ui.auto.preview == null);
    Automation.gesture(t.ui, s, .start);
    Automation.gesture(t.ui, s, .original);
    try equal(before + 3, bus.serial);
    bus.give(try @import("motion_preview.zig").render(s, open.knob, null));
    Automation.choose(t.ui, s, open);
    try equal(before + 4, bus.serial);
    try expect(t.ui.auto.preview == null);
}

test "A2 Motion ranks a selected phrase, cycles proposals and keeps only on request" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.unload(0);
    const m = try s.load(0, .{ .kind = .cl1_morph }, null);
    try s.newClip(.{ .strip = 0, .scene = 0 });
    s.setLength(64);
    try expect(m.setNamed("OPEN", 50));
    try t.click(.automate);
    const k = Curves.Knob{ .id = m.id, .index = @intCast(index(m, "OPEN")) };
    Automation.choose(t.ui, s, .{ .knob = k });
    try t.click(.{ .a1 = .suggest });
    try expect(t.ui.auto.preview == null);
    const clip = &s.slot().?.clip;
    try expect(clip.add(.{ .start = 0, .length = 2800, .lane = 0, .pitch = 67, .velocity = 120 }));
    try expect(clip.add(.{ .start = 11520, .length = 3500, .lane = 0, .pitch = 50, .velocity = 35 }));
    const c = s.at(s.open).?.curves();
    try s.history.mark(s);
    try t.click(.{ .a1 = .suggest });
    try expect(t.ui.auto.preview.?.request.shape == .dip);
    const first = t.ui.auto.preview.?.points;
    try t.click(.{ .a1 = .next });
    try expect(!Curves.same(&first, Automation.ghost(t.ui, s).?));
    try t.click(.{ .a1 = .cancel });
    try expect(c.lookup(k) == null);
    try t.click(.{ .a1 = .suggest });
    try expect(Curves.same(&first, Automation.ghost(t.ui, s).?));
    try t.click(.{ .a1 = .keep });
    try expect(c.of(c.lookup(k).?).len == 5);
    Automation.gesture(t.ui, s, .suggest);
    try expect(t.ui.auto.preview == null);
    t.ui.command(s, .undo);
    try expect(s.at(s.open).?.curves().lookup(k) == null);
}

test "A3 Motion checks every target, previews the six saved curves and undoes together" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.unload(0);
    const m = try s.load(0, .{ .kind = .cl1_morph }, null);
    try s.newClip(.{ .strip = 0, .scene = 0 });
    s.setLength(16);
    try expect(s.slot().?.clip.add(.{ .start = 0, .length = 3700, .lane = 0, .pitch = 57, .velocity = 90 }));
    try expect(m.setNamed("OPEN", 25));
    try t.click(.automate);
    const k = Curves.Knob{ .id = m.id, .index = @intCast(index(m, "OPEN")) };
    Automation.choose(t.ui, s, .{ .knob = k });
    const c = s.at(s.open).?.curves();
    try t.click(.{ .a1 = .arrange });
    try t.click(.{ .a1 = .cancel });
    try equal(0, c.count);
    try t.click(.{ .a1 = .arrange });
    try expect(m.setNamed("WIDTH", 72));
    Automation.gesture(t.ui, s, .keep);
    try equal(0, c.count);
    try expect(t.ui.auto.preview == null);
    try t.click(.{ .a1 = .arrange });
    const send = Curves.Knob{ .id = m.id, .index = @intCast(index(m, "ROOM SEND")) };
    const w = c.place(send, false).?;
    try expect(c.put(w, &.{.{ .wheel = w, .at = 0, .value = 123 }}));
    Automation.gesture(t.ui, s, .keep);
    try equal(1, c.count);
    try equal(123, c.of(w)[0].value);
    try expect(c.put(w, &.{}));
    try s.history.mark(s);
    try t.click(.{ .a1 = .arrange });
    try t.click(.{ .a1 = .next });
    const lanes = &t.ui.auto.preview.?.group.?.lanes;
    const preview = @import("motion_preview.zig");
    const heard = try preview.renderMany(s, k, null, lanes);
    defer heard.release();
    const single = try preview.render(s, k, Automation.ghost(t.ui, s).?);
    defer single.release();
    try expect(!std.mem.eql(u8, std.mem.sliceAsBytes(heard.frames), std.mem.sliceAsBytes(single.frames)));
    try t.click(.{ .a1 = .keep });
    try equal(30, c.count);
    const kept = try preview.render(s, k, null);
    defer kept.release();
    try expect(std.mem.eql(u8, std.mem.sliceAsBytes(heard.frames), std.mem.sliceAsBytes(kept.frames)));
    const Project = @import("../project.zig");
    const bytes = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(bytes);
    const restored = try Project.read(std.testing.allocator, 48000, bytes);
    defer restored.destroy();
    const saved = restored.at(s.open).?.curves();
    for (@import("../../cl1/ensemble.zig").names) |name| {
        const knob = Curves.Knob{ .id = m.id, .index = @intCast(index(m, name)) };
        try expect(Curves.same(c.of(c.lookup(knob).?), saved.of(saved.lookup(knob).?)));
    }
    t.ui.command(s, .undo);
    try equal(0, s.at(s.open).?.curves().count);
    t.ui.command(s, .redo);
    try equal(30, s.at(s.open).?.curves().count);
}
