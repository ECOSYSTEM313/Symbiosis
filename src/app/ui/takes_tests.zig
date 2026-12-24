//! Tests of the take lanes, with the mouse and the keys.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recorder = @import("../recorder.zig");
const Module = @import("../../rack/module.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const style = @import("style.zig");
const Takes = Session.Takes;
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Part = Ui.takes.Part;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const silence = Takes.silence;

const step = 240;
/// A clip of one bar on an audio track, with some takes that are all in one sound.
const View = struct {
    t: Test,
    spot: Session.Spot,
    const rate = 8000;
    const bar = 2 * rate;
    fn init(count: usize) !View {
        const t = try Test.init();
        errdefer t.deinit();
        const s = t.s;
        s.engine.tempo.store(120, .monotonic);
        const spot = Session.Spot{ .strip = try s.addTrack(.audio), .scene = 0 };
        const frames = try alloc.alloc(Pair, 5 * bar);
        for (frames, 0..) |*f, k| f.* = @splat(@sin(@as(f32, @floatFromInt(k)) * 0.05 * @as(f32, @floatFromInt(1 + k / bar))) * 0.7);
        try s.addSound(spot, try .init(alloc, "Sung", rate, frames));
        const c = &s.at(spot).?.body.sound;
        c.steps = 16;
        c.comp.takes[0].tempo = 12000;
        for (1..count) |k| {
            const y = c.comp.first().?;
            y.refs += 1;
            _ = try c.comp.add(.{ .sound = y, .from = @intCast(k % 4 * bar) });
        }
        s.show(spot);
        t.ui.tab = .clip;
        t.ui.low = true;
        t.ui.draw(s);
        try s.history.mark(s);
        return .{ .t = t, .spot = spot };
    }
    fn deinit(v: View) void {
        v.t.deinit();
    }
    fn clip(v: View) *Tape.Clip {
        return &v.t.s.at(v.spot).?.body.sound;
    }
    fn comp(v: View) *Comp {
        return &v.clip().comp;
    }
    fn area(v: View, action: Ui.Action) !style.Area {
        v.t.ui.draw(v.t.s);
        for (v.t.ui.hits[0..v.t.ui.count]) |*h| if (std.meta.eql(h.action, action)) return h.at;
        return error.NotOnScreen;
    }
    /// A place in the lane of a take, or in what is heard of them, so many
    /// sixteenths from the left.
    fn at(v: View, take: ?u8, steps: f64) ![2]i32 {
        const a = try v.area(if (take) |i| .{ .take_of = .{ .index = i, .what = .lane } } else .comp);
        return .{ @divFloor(Ui.clip.scale(v.t.ui, v.t.s).x(steps * step), 2), a.y + @divTrunc(a.h, 2) };
    }
    fn click(v: View, p: [2]i32, clicks: usize) void {
        for (1..clicks + 1) |n| {
            v.t.ui.down(v.t.s, p[0], p[1], n);
            v.t.ui.up(v.t.s, p[0], p[1]);
        }
    }
    fn head(v: View, take: u8, what: Part) Ui.Action {
        _ = v;
        return .{ .take_of = .{ .index = take, .what = what } };
    }
    /// The sections: with which sixteenth each one begins, and the index of its take.
    fn has(v: View, want: []const [2]u32) !void {
        const x = v.comp();
        errdefer for (x.parts[0..x.cuts]) |p| std.debug.print("{d}: {d}\n", .{ p.at, p.take });
        try equal(want.len, x.cuts);
        for (want, x.parts[0..x.cuts]) |w, p| {
            try equal(w[0] * step, p.at);
            try equal(w[1], p.take);
        }
    }
    fn keys(v: View, text: []const u8) void {
        for (text) |ch| _ = v.t.ui.key(v.t.s, ch, .{ .shift = std.ascii.isUpper(ch) });
    }
    fn arrow(v: View, ch: u16, shift: bool) void {
        _ = v.t.ui.key(v.t.s, ch, .{ .shift = shift });
    }
    fn undo(v: View) void {
        v.t.ui.command(v.t.s, .undo);
    }
};
const up = 0xf700;
const below = 0xf701;
const left = 0xf702;
const right = 0xf703;

test "a take is heard wherever the mouse is drawn across it" {
    const v = try View.init(4);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    // All sixteenths that it touches, in either direction.
    v.t.drag(try v.at(2, 4.5), try v.at(2, 7.2));
    try v.has(&.{ .{ 0, 0 }, .{ 4, 2 }, .{ 8, 0 } });
    try expect(v.comp().chosen == 2 and ui.focus == .takes);
    v.t.drag(try v.at(1, 12.5), try v.at(1, 9.9));
    try v.has(&.{ .{ 0, 0 }, .{ 4, 2 }, .{ 8, 0 }, .{ 9, 1 }, .{ 13, 0 } });
    // Each of them is one step.
    v.undo();
    try v.has(&.{ .{ 0, 0 }, .{ 4, 2 }, .{ 8, 0 } });
    v.undo();
    try v.has(&.{.{ 0, 0 }});
    // On the way back it gives back what it had taken.
    const a = try v.at(3, 4.5);
    ui.down(s, a[0], a[1], 1);
    for ([_]f64{ 10.5, 13.5, 1.5, 5.5 }, [_][2]u32{ .{ 4, 11 }, .{ 4, 14 }, .{ 1, 5 }, .{ 4, 6 } }) |to, want| {
        const b = try v.at(3, to);
        ui.move(s, b[0], b[1]);
        try v.has(&.{ .{ 0, 0 }, .{ want[0], 3 }, .{ want[1], 0 } });
    }
    // Past the ends it is the first or the last section.
    ui.move(s, a[0] + 3000, a[1]);
    try v.has(&.{ .{ 0, 0 }, .{ 4, 3 } });
    ui.move(s, a[0] - 3000, a[1]);
    try v.has(&.{ .{ 0, 3 }, .{ 5, 0 } });
    // With Shift it goes as it likes.
    ui.fine = true;
    const b = try v.at(3, 6.3);
    ui.move(s, b[0], b[1]);
    ui.fine = false;
    const parts = v.comp().parts;
    try expect(v.comp().cuts == 3 and @abs(@as(i64, parts[1].at) - 1080) < 8 and @abs(@as(i64, parts[2].at) - 1512) < 8);
    ui.up(s, b[0], b[1]);
    // A click gives it the whole section.
    v.click(try v.at(1, 5.5), 1);
    try expect(v.comp().parts[1].take == 1 and v.comp().cuts == 3);
    // On the take that is heard there it changes nothing, and is no step.
    v.click(try v.at(0, 15), 1);
    try equal(0, v.comp().chosen);
    try equal(2, Takes.section(v.clip()));
    v.undo();
    try equal(3, v.comp().parts[1].take);
}
test "what is heard is split, and its seams are dragged and taken away" {
    const v = try View.init(3);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    // The nearest sixteenth.
    v.click(try v.at(null, 6.3), 2);
    try v.has(&.{ .{ 0, 0 }, .{ 6, 0 } });
    try equal(1, Takes.section(v.clip()));
    v.click(try v.at(2, 9), 1);
    try v.has(&.{ .{ 0, 0 }, .{ 6, 2 } });
    // A click on what is heard goes to its take and its section.
    v.click(try v.at(null, 2), 1);
    try expect(v.comp().chosen == 0 and Takes.section(v.clip()) == 0);
    v.click(try v.at(null, 12), 1);
    try expect(v.comp().chosen == 2 and Takes.section(v.clip()) == 1);
    // The seam goes with the mouse, and stops short of the ends.
    const to = struct {
        fn f(w: View, steps: f64) !void {
            const q = try w.t.spot(.{ .seam = 1 });
            const r = try w.at(null, steps);
            w.t.drag(q, .{ r[0], q[1] });
        }
    }.f;
    try to(v, 9.2);
    try v.has(&.{ .{ 0, 0 }, .{ 9, 2 } });
    v.undo();
    try v.has(&.{ .{ 0, 0 }, .{ 6, 2 } });
    const p = try v.t.spot(.{ .seam = 1 });
    v.t.drag(p, .{ p[0] + 4000, p[1] });
    try equal(3840 - Comp.least, v.comp().parts[1].at);
    const q = try v.t.spot(.{ .seam = 1 });
    v.t.drag(q, .{ q[0] - 4000, q[1] });
    try equal(Comp.least, v.comp().parts[1].at);
    // Two clicks, and the section before goes on.
    try v.t.press(.{ .seam = 1 }, 2);
    try v.has(&.{.{ 0, 0 }});
    try v.t.gone(.{ .seam = 1 });
    // With Shift the cut is where the mouse is.
    ui.fine = true;
    v.click(try v.at(null, 6.4), 2);
    ui.fine = false;
    try expect(v.comp().cuts == 2 and @abs(@as(i64, v.comp().parts[1].at) - 1536) < 8);
    // Too close to an end there is nothing to cut.
    ui.status = "";
    v.click(try v.at(null, 0.1), 2);
    try expect(v.comp().cuts == 2 and ui.status.len > 0);
    // The rest of the row does it as well.
    s.toggle();
    s.toggle();
    try v.t.click(.{ .takes = .join });
    try v.has(&.{.{ 0, 0 }});
    try v.t.click(.{ .takes = .split });
    try equal(2, v.comp().cuts);
}
test "the head of a take listens to it, mutes it, likes it and takes it away" {
    const v = try View.init(4);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    try v.t.click(v.head(2, .name));
    try expect(v.comp().chosen == 2 and v.comp().parts[0].take == 0);
    try v.t.press(v.head(2, .name), 2);
    try v.has(&.{.{ 0, 2 }});
    try v.t.click(v.head(1, .listen));
    try expect(Takes.heard(s) == 2 and v.comp().chosen == 1);
    v.t.render(4);
    try v.t.click(v.head(3, .listen));
    try equal(4, Takes.heard(s));
    try v.t.click(v.head(3, .listen));
    try equal(null, Takes.heard(s));
    try v.t.click(v.head(3, .listen));
    try v.t.click(.hear_all);
    try equal(null, Takes.heard(s));
    try v.t.click(v.head(2, .mute));
    try v.t.click(v.head(0, .like));
    try expect(v.comp().takes[2].muted and v.comp().takes[0].liked);
    // Nothing is heard of it now, and it says so.
    v.t.render(4);
    ui.draw(s);
    v.undo();
    try expect(v.comp().takes[2].muted and !v.comp().takes[0].liked);
    try v.t.click(v.head(2, .mute));
    try v.t.click(v.head(2, .remove));
    try expect(v.comp().count == 3 and v.comp().find(3) == null);
    try v.has(&.{.{ 0, 1 }});
    v.undo();
    try v.has(&.{.{ 0, 2 }});
    try equal(4, v.comp().count);
    // What nobody uses goes, and the last one stays.
    try v.t.click(.{ .takes = .tidy });
    try expect(v.comp().count == 1 and v.comp().takes[0].number == 3);
    try v.t.gone(v.head(0, .remove));
    ui.command(s, .delete);
    try expect(v.comp().count == 1 and ui.status.len > 0);
}
test "a take slides below its clip, and the others stay" {
    const v = try View.init(3);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    const before = v.comp().takes;
    for ([_]bool{ false, true }) |back| {
        v.clip().reverse = back;
        const a = try v.at(1, 8);
        // With Option.
        ui.twin = true;
        ui.down(s, a[0], a[1], 1);
        ui.move(s, a[0] - 30, a[1]);
        ui.up(s, a[0] - 30, a[1]);
        ui.twin = false;
        const x = v.comp().takes;
        try expect(if (back) x[1].from < before[1].from else x[1].from > before[1].from);
        try expect(x[0].from == before[0].from and x[2].from == before[2].from);
        try v.has(&.{.{ 0, 0 }});
        // Its tempo is only its own, too.
        try v.t.click(.{ .tempo_times = .half });
        try expect(v.comp().takes[1].tempo == 6000 and v.comp().takes[0].tempo == 12000);
        v.undo();
        v.undo();
        try equal(before[1].from, v.comp().takes[1].from);
    }
    // The crossfade is there as soon as there are takes.
    const p = try v.t.spot(.{ .clip_knob = .fade });
    v.t.drag(p, .{ p[0], p[1] - 900 });
    try equal(Comp.longest, v.comp().fade);
    try v.t.press(.{ .clip_knob = .fade }, 2);
    try equal(10, v.comp().fade);
}
test "the keys choose, cut and put together, and go back to the grid" {
    const v = try View.init(4);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    // T brings the keys to the takes.
    try expect(ui.focus != .takes);
    v.keys("t");
    try expect(ui.focus == .takes);
    v.arrow(below, false);
    v.arrow(below, false);
    v.arrow(up, false);
    try equal(1, v.comp().chosen);
    v.keys("s2");
    try v.has(&.{ .{ 0, 0 }, .{ 8, 1 } });
    v.arrow(left, true);
    v.arrow(left, true);
    v.arrow(right, true);
    try v.has(&.{ .{ 0, 0 }, .{ 7, 1 } });
    v.arrow(left, false);
    v.keys("4");
    v.arrow(right, false);
    v.keys("0");
    try v.has(&.{ .{ 0, 3 }, .{ 7, silence } });
    v.arrow(up, false);
    v.keys("u");
    try v.has(&.{ .{ 0, 3 }, .{ 7, 2 } });
    v.keys("lxf");
    try expect(Takes.heard(s) == 3 and v.comp().takes[2].muted and v.comp().takes[2].liked);
    v.keys("xj");
    try v.has(&.{.{ 0, 3 }});
    v.keys("U");
    try v.has(&.{.{ 0, 2 }});
    // Letters that mean something else are still there.
    const playing = s.engine.playing.load(.monotonic);
    _ = ui.key(s, ' ', .{});
    try expect(playing != s.engine.playing.load(.monotonic));
    ui.command(s, .cut);
    try expect(ui.status.len > 0 and s.at(v.spot) != null);
    ui.command(s, .delete);
    try equal(3, v.comp().count);
    // Esc or T, and the arrows go through the grid again.
    v.keys("lt");
    try expect(ui.focus == .clip and Takes.heard(s) == null);
    v.arrow(below, false);
    try expect(s.open.scene == 1 and s.open.strip == v.spot.strip);
    v.arrow(up, false);
    v.keys("t");
    _ = ui.key(s, 0x1b, .{});
    try expect(ui.focus == .clip);
    // Out of sight, the keys are not about them.
    v.keys("t");
    ui.tab = .devices;
    v.arrow(below, false);
    try expect(ui.focus != .takes and s.open.scene == 1);
    // There are none on a MIDI track.
    ui.select(s, 0);
    try expect(!ui.key(s, 't', .{}) and ui.focus != .takes);
}
test "a single take has a lane only when it is asked for, or has been cut" {
    const v = try View.init(1);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    try v.t.gone(v.head(0, .lane));
    _ = try v.t.spot(.wave);
    try v.t.gone(.{ .clip_knob = .fade });
    v.keys("t");
    _ = try v.t.spot(v.head(0, .lane));
    try v.t.gone(.wave);
    v.keys("t");
    _ = try v.t.spot(.wave);
    // With a part of it silent there is something to see.
    v.keys("ts0t");
    try v.has(&.{ .{ 0, 0 }, .{ 8, silence } });
    _ = try v.t.spot(v.head(0, .lane));
    // The automation has the same place.
    try v.t.click(.automate);
    try v.t.gone(v.head(0, .lane));
    v.keys("t");
    try v.t.click(.automate);
    _ = try v.t.spot(v.head(0, .lane));
    try expect(!s.engine.playing.load(.monotonic) and !ui.auto.on);
}
test "backwards, everything on the screen is where it is heard" {
    const v = try View.init(3);
    defer v.deinit();
    v.clip().reverse = true;
    v.t.s.commit();
    // Heard first, but the end of the take.
    v.t.drag(try v.at(1, 0.5), try v.at(1, 3.5));
    try v.has(&.{ .{ 0, 0 }, .{ 12, 1 } });
    v.t.drag(try v.at(2, 9.5), try v.at(2, 7.5));
    try v.has(&.{ .{ 0, 0 }, .{ 6, 2 }, .{ 9, 0 }, .{ 12, 1 } });
    v.click(try v.at(null, 1), 1);
    try expect(v.comp().chosen == 1 and Takes.section(v.clip()) == 3);
    // Its seam goes to the right, and begins earlier in the take.
    const p = try v.t.spot(.{ .seam = 3 });
    const q = try v.at(null, 5);
    v.t.drag(p, .{ q[0], p[1] });
    try v.has(&.{ .{ 0, 0 }, .{ 6, 2 }, .{ 9, 0 }, .{ 11, 1 } });
    // What is heard before it goes on.
    try v.t.press(.{ .seam = 3 }, 2);
    try v.has(&.{ .{ 0, 0 }, .{ 6, 2 }, .{ 9, 1 } });
    v.click(try v.at(null, 13), 2);
    try v.has(&.{ .{ 0, 0 }, .{ 3, 0 }, .{ 6, 2 }, .{ 9, 1 } });
    // The keys are about what is heard after the cut.
    try equal(0, Takes.section(v.clip()));
}
test "many takes scroll in the smallest window, and stay below each other" {
    const v = try View.init(Comp.most);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    ui.screen.resize(1000, 640);
    try v.t.click(v.head(0, .name));
    const lanes = struct {
        /// The lanes in sight, from the first one to the last.
        fn f(w: View) ![2]usize {
            w.t.ui.draw(w.t.s);
            const d = w.t.ui.areas().detail;
            var first: usize = Comp.most;
            var last: usize = 0;
            var bottom: i32 = 0;
            for (w.t.ui.hits[0..w.t.ui.count]) |*h| if (h.action == .take_of) {
                try expect(h.at.x >= d.x and h.at.y >= d.y and h.at.x + h.at.w <= d.x + d.w and h.at.y + h.at.h <= d.y + d.h);
                if (h.action.take_of.what != .lane) continue;
                try expect(h.at.y >= bottom);
                bottom = h.at.y + h.at.h;
                first = @min(first, h.action.take_of.index);
                last = @max(last, h.action.take_of.index);
            };
            return .{ first, last };
        }
    }.f;
    const top = try lanes(v);
    try expect(top[0] == 0 and top[1] >= 2 and top[1] < 12);
    // The keys bring the chosen one into sight, all the way down and up.
    for (0..70) |k| {
        v.arrow(below, false);
        const now = try lanes(v);
        const chosen = v.comp().chosen;
        try equal(@min(k + 1, Comp.most - 1), chosen);
        try expect(now[0] <= chosen and now[1] >= chosen);
    }
    for (0..70) |_| v.arrow(up, false);
    try equal(0, (try lanes(v))[0]);
    // So does the wheel, and not too far.
    const p = try v.at(1, 4);
    ui.wheel(s, p[0], p[1], 0, 100);
    try expect((try lanes(v))[0] > 0);
    ui.wheel(s, p[0], p[1], 0, 100000);
    try equal(Comp.most - 1, (try lanes(v))[1]);
    // What the mouse draws stays with its take while the lanes move below it.
    const a = try v.at(Comp.most - 1, 2.5);
    ui.down(s, a[0], a[1], 1);
    ui.move(s, a[0] + 40, a[1]);
    ui.wheel(s, a[0] + 40, a[1], 0, -200);
    ui.up(s, a[0] + 40, a[1]);
    try expect(v.comp().parts[1].take == Comp.most - 1 and v.comp().cuts == 3);
    // Zoomed in, a section is still where the mouse is.
    ui.zoom(s, a[0], a[1], 4);
    const chosen = v.comp().parts[1];
    v.click(try v.at(null, @as(f64, @floatFromInt(chosen.at)) / step + 0.2), 1);
    try equal(1, Takes.section(v.clip()));
}
test "more takes come in below the others, and the mouse can go on meanwhile" {
    const v = try View.init(2);
    defer v.deinit();
    const ui = v.t.ui;
    const s = v.t.s;
    const c = v.clip();
    try Recorder.setSource(s, v.spot.strip, .master);
    try s.history.mark(s);
    const go = struct {
        fn f(w: View, beats: f64) void {
            var buf: [250]Pair = undefined;
            for (0..@intFromFloat(beats * 24000 / buf.len)) |_| {
                w.t.s.engine.render(&buf);
                w.t.s.engine.collect();
                _ = w.t.ui.tick(w.t.s);
            }
        }
    }.f;
    s.launch(v.spot);
    go(v, 1);
    try v.t.click(.{ .takes = .record });
    try expect(Recorder.runOf(s, c.id) != null and ui.focus == .takes);
    // With the next time around, and one more after that.
    go(v, 1);
    ui.draw(s);
    go(v, 7);
    ui.draw(s);
    try equal(2, v.comp().count);
    // A stroke that began before they are there ends with them.
    const a = try v.at(1, 4.5);
    ui.down(s, a[0], a[1], 1);
    ui.move(s, a[0] + 30, a[1]);
    try equal(3, v.comp().cuts);
    // Whoever listens hears the clip as long as something comes in.
    try v.t.click(v.head(0, .listen));
    try equal(null, Takes.heard(s));
    ui.down(s, a[0], a[1], 1);
    ui.move(s, a[0] + 30, a[1]);
    try s.recordTakes();
    go(v, 0.2);
    const count = v.comp().count;
    try expect(count == 3 or count == 4);
    try expect(ui.drag == .takes);
    ui.move(s, a[0] + 60, a[1]);
    try expect(ui.drag == .none);
    ui.up(s, a[0] + 60, a[1]);
    try equal(count, v.comp().count);
    ui.draw(s);
    try expect(Recorder.runOf(s, c.id) == null);
}
