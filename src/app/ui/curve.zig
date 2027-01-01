//! One curve that the mouse draws. The strip below the piano roll and the
//! automation view show it. It goes in steps of the grid, freely with Shift and
//! straight with Option, or with the tool that is chosen. A double click sets a
//! corner or takes one away.
const std = @import("std");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const clip = @import("clip.zig");
const grid = @import("grid.zig");
const notes = @import("notes.zig");
const wheels = @import("wheels.zig");
const Area = style.Area;
const Curves = Track.Curves;
const Wheel = Curves.Wheel;
const Point = Curves.Point;
const most = Curves.most;
const full = Curves.full;

pub const State = struct {
    /// The code of the wheel in the strip. Without one there are velocities.
    shows: ?u9 = null,
    /// The corners as they were when the mouse went down.
    base: [most]Point = undefined,
    count: usize = 0,
};
/// What a curve moves: a wheel of the clip, or a knob of the rack.
pub const Which = union(enum) { wheel: Wheel, knob: Curves.Knob };
/// How the mouse draws. Curves are lines that begin or end slowly.
pub const Tool = enum { step, line, curve, free };
const Mark = struct { tick: f64, value: i16 };
/// What the mouse does: it draws, it moves a corner, or it bends a line.
pub const Grip = struct {
    clip: u32,
    which: Which,
    how: enum { draw, corner, bend } = .draw,
    /// The corner, or the one where the line begins.
    index: usize = 0,
    /// Where it went down, and where it is.
    x: i32,
    y: i32,
    to_x: i32,
    to_y: i32,
    from: Mark,
    /// How far the line is drawn, and which part of the clip it has touched.
    to: Mark,
    first: u32 = std.math.maxInt(u32),
    last: u32 = 0,
    moved: bool = false,
};
pub const taken = "This clip is full. No more corners fit into it.";
/// Room above and below, so that corners at both ends can be seen. In device pixels.
const margin = 6;
/// A corner's place for the mouse, in points.
const handle = 9;
/// How much the tool for curves bends its lines.
const bow = 48;

fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
fn round(v: f64) i16 {
    return @intFromFloat(@round(v));
}

/// A curve on the screen, whether the clip has it already or not.
pub const Sheet = struct {
    which: Which,
    z: Area,
    color: u32,
    /// Where it stands without a curve, if anybody knows.
    rest: ?i16,
    /// The module of a knob.
    m: ?*const Module = null,

    pub fn of(s: *const Session, which: Which, z: Area) ?Sheet {
        switch (which) {
            .wheel => |w| return .{ .which = which, .z = z, .color = style.lanes[w.lane], .rest = if (w.rest()) |r| Curves.valueOf(r) else null },
            .knob => |k| {
                const m = s.patch.find(k.id) orelse return null;
                if (!m.moves(k.index)) return null;
                return .{ .which = which, .z = z, .color = colorOf(s, m), .rest = Curves.valueOf(m.shareAt(k.index, @floatFromInt(s.hands.standing(m, k.index)))), .m = m };
            },
        }
    }
    /// Under which name the clip has it, if it does.
    fn find(x: *const Sheet, c: *const Curves) ?Wheel {
        return switch (x.which) {
            .wheel => |w| w,
            .knob => |k| c.lookup(k),
        };
    }
    /// The same, with a new name if there is one left.
    pub fn place(x: *const Sheet, c: *Curves) ?Wheel {
        return switch (x.which) {
            .wheel => |w| w,
            .knob => |k| c.place(k, x.holds()),
        };
    }
    pub fn curve(x: *const Sheet, c: *const Curves) []const Point {
        return c.of(x.find(c) orelse return &.{});
    }
    fn param(x: *const Sheet) ?*const Module.Param {
        return if (x.m) |m| &m.about.params[x.which.knob.index] else null;
    }
    /// It jumps from one value to the next.
    pub fn holds(x: *const Sheet) bool {
        return switch (x.which) {
            .wheel => |w| w.steps(),
            .knob => x.param().?.labels != null,
        };
    }
    fn least(x: *const Sheet) i16 {
        return switch (x.which) {
            .wheel => |w| w.least(),
            .knob => 0,
        };
    }
    /// What goes to both sides is lit from there.
    fn middle(x: *const Sheet) i16 {
        const p = x.param() orelse return 0;
        return if (p.min < 0 and p.max > 0) Curves.valueOf(x.m.?.shareAt(x.which.knob.index, 0)) else 0;
    }
    /// A value that the wheel or the knob can have. The middle is easy to find,
    /// but not in the way of whoever holds Shift.
    pub fn tidy(x: *const Sheet, fine: bool, value: f64) i16 {
        const v = std.math.clamp(value, fl(x.least()), full);
        switch (x.which) {
            .wheel => |w| {
                if (switches(w)) return if (v < full / 2) 0 else full;
                if (w.least() < 0 and !fine and @abs(v) < full / 16) return 0;
            },
            .knob => |k| {
                const m = x.m.?;
                const p = x.param().?;
                if (p.labels) |all| {
                    const n = fl(@max(1, all.len - 1));
                    return round(@round(v / full * n) / n * full);
                }
                if (fine) return round(v);
                // Semitones and the like are whole numbers.
                if (!p.log and p.digits == 0 and p.max - p.min <= 64) return Curves.valueOf(m.shareAt(k.index, @round(m.valueAt(k.index, Curves.shareOf(v)))));
                // So are zero and zero decibels.
                const zero = if (m.fades(k.index)) Curves.valueOf(m.shareAt(k.index, 100)) else x.middle();
                if (zero > 0 and @abs(v - fl(zero)) < full / 50) return zero;
            },
        }
        return round(v);
    }
    /// How far on its way a value is, and the value there.
    pub fn share(x: *const Sheet, value: f64) f32 {
        return @floatCast((value - fl(x.least())) / fl(full - @as(i32, x.least())));
    }
    pub fn at(x: *const Sheet, much: f32) f64 {
        return fl(x.least()) + much * fl(full - @as(i32, x.least()));
    }
    /// One step up or down from a value, or ten of them.
    pub fn next(x: *const Sheet, value: f64, up: i32, far: bool) i16 {
        if (x.which == .wheel and switches(x.which.wheel)) return if (up > 0) full else 0;
        const p = x.param();
        const words = if (p) |y| y.labels else null;
        const n: f64 = if (words) |all| fl(@max(1, all.len - 1)) else if (p) |y| (if (y.log or x.m.?.fades(x.which.knob.index) or y.max - y.min > 400) 100 else fl(y.max - y.min)) else 127;
        const by = fl(if (far and words == null) up * 10 else up);
        return round(x.at(@floatCast(std.math.clamp(@round(x.share(value) * n) + by, 0, n) / n)));
    }
    /// Where the knob is right now, whoever moves it. Nobody knows it of a wheel.
    pub fn heard(x: *const Sheet) ?f64 {
        const m = x.m orelse return null;
        const i = x.which.knob.index;
        return fl(Curves.valueOf(m.shareAt(i, m.baseValue(i))));
    }
    /// A value as devices and musicians write it.
    pub fn says(x: *const Sheet, value: f64, buf: *[16]u8) []const u8 {
        switch (x.which) {
            .wheel => |w| {
                if (switches(w)) return if (value < full / 2) "UP" else "DOWN";
                if (w.number() == midi.bend) return style.print(buf, "{s}{d} %", .{ if (value > 0) "+" else "", round(value * 100 / full) });
                return style.print(buf, "{d}", .{round(value * 127 / full)});
            },
            .knob => |k| return panel.worded(x.m.?, k.index, Curves.shareOf(value), buf),
        }
    }
};
/// Pedals are up or down.
fn switches(w: Wheel) bool {
    return w.number() >= midi.pedal and w.number() <= midi.pedal + 5;
}
/// A mixer has the color of its track.
pub fn colorOf(s: *const Session, m: *const Module) u32 {
    return if (m.kind == .channel or m.kind == .out) grid.colorAt(s, s.homeOf(m) orelse s.strips.items.len) else style.colorFor(m);
}
/// The clip whose curve is drawn. Nobody can change one that is recorded.
pub const Document = struct {
    all: *Curves,
    number: u32,
    ticks: i64,
    pub fn id(d: Document) u32 {
        return d.number;
    }
    pub fn length(d: Document) i64 {
        return d.ticks;
    }
    pub fn curves(d: Document) *Curves {
        return d.all;
    }
};
pub fn clipOf(s: *const Session) ?Document {
    if (s.time.write_song) return .{ .all = @constCast(&s.time.lanes), .number = 0, .ticks = Session.Timeline.longest };
    const c = s.opened() orelse return null;
    if (c.recording()) return null;
    return .{ .all = c.curves(), .number = c.id(), .ticks = c.length() };
}
/// The curve that the mouse finds, wherever it is.
pub fn sheet(ui: *const Ui, s: *const Session) ?Sheet {
    if (clipOf(s) == null) return null;
    return if (ui.auto.on) Ui.Automation.sheet(ui, s) else wheels.sheet(ui, s);
}

/// Where a value is, in device pixels.
fn yOf(z: Area, least: i16, value: f64) f64 {
    return fl(z.y * 2 + margin) + (full - value) / fl(full - @as(i32, least)) * fl(z.h * 2 - 2 * margin);
}
/// What one point of the picture is worth.
fn worth(x: *const Sheet) f64 {
    return fl(full - @as(i32, x.least())) / fl(x.z.h - margin);
}
fn valueAt(ui: *const Ui, x: *const Sheet, y: i32) i16 {
    return x.tidy(ui.fine, full - fl(2 * (y - x.z.y) - margin) / 2 * worth(x));
}
/// What draws now. Below the piano roll there are only the keys to choose with,
/// and what has no values in between only knows steps.
fn toolOf(ui: *const Ui, x: *const Sheet) Tool {
    const tool: Tool = if (ui.twin) .line else if (ui.auto.on) ui.auto.tool else .step;
    if (tool == .free or x.holds() or tool == .step) return if (ui.fine or tool == .free) .free else .step;
    return tool;
}
/// As wide as the steps are, in ticks.
fn stepOf(ui: *const Ui, tool: Tool) u32 {
    return if (ui.fine or tool == .free) 1 else notes.gridOf(ui);
}
pub fn snap(ui: *const Ui, s: *const Session, tick: f64) f64 {
    if (s.time.write_song and tick >= 0) {
        const pair = s.time.meters.grid(@intFromFloat(tick), stepOf(ui, ui.auto.tool));
        return if (tick - fl(pair[0]) < fl(pair[1]) - tick) fl(pair[0]) else fl(pair[1]);
    }
    const by = fl(stepOf(ui, if (ui.auto.on) ui.auto.tool else .step));
    return @round(tick / by) * by;
}
/// What was drawn is heard, whoever has turned the knob before.
pub fn done(s: *Session, which: Which) void {
    if (s.time.write_song) Session.Timeline.publishLanes(s) else s.commit();
    if (which == .knob) if (s.patch.find(which.knob.id)) |m| m.yield(which.knob.index);
}

/// The mouse goes down on the bare sheet.
pub fn touch(ui: *Ui, s: *Session, x: i32, y: i32, twice: bool) void {
    const a = sheet(ui, s) orelse return;
    const c = clipOf(s).?;
    ui.focus = if (ui.auto.on) .lane else .notes;
    const tick = @max(0, clip.scale(ui, s).tickAt(x));
    const last = fl(c.length() - 1);
    if (tick >= last + 1) {
        ui.status = "The clip ends before this. Make it longer first.";
        return;
    }
    const on: u32 = @intFromFloat(@min(snap(ui, s, tick), last));
    ui.auto.at = on;
    const at = Mark{ .tick = @min(tick, last), .value = valueAt(ui, &a, y) };
    if (!twice) return hold(ui, c, &a, .draw, 0, x, y, at);
    // The mouse goes on with the new corner.
    const k = set(s, &a, on, at.value) orelse {
        ui.status = taken;
        return;
    };
    hold(ui, c, &a, .corner, k, x, y, at);
}
/// The mouse goes down on a corner.
pub fn grab(ui: *Ui, s: *Session, index: usize, x: i32, y: i32, twice: bool) void {
    const a = sheet(ui, s) orelse return;
    const c = clipOf(s).?;
    const curve = a.curve(c.curves());
    if (index >= curve.len) return;
    ui.focus = if (ui.auto.on) .lane else .notes;
    ui.auto.at = curve[index].at;
    if (twice) return unset(s, a.which, index);
    // A straight line can begin at a corner.
    const mark = Mark{ .tick = @min(fl(curve[index].at), fl(c.length() - 1)), .value = curve[index].value };
    if (ui.twin and !a.holds()) return hold(ui, c, &a, .draw, 0, x, y, mark);
    hold(ui, c, &a, .corner, index, x, y, .{ .tick = clip.scale(ui, s).tickAt(x), .value = mark.value });
}
/// The mouse goes down on the middle of a line, which begins at this corner. A
/// double click makes it straight.
pub fn flex(ui: *Ui, s: *Session, index: usize, x: i32, y: i32, twice: bool) void {
    const a = sheet(ui, s) orelse return;
    const c = clipOf(s).?;
    const curve = a.curve(c.curves());
    if (index + 1 >= curve.len) return;
    ui.focus = .lane;
    hold(ui, c, &a, .bend, index, x, y, halfway(curve, index));
    if (!twice) return;
    _ = bend(c.curves(), &a, ui.curve.base[0..ui.curve.count], index, 0);
    ui.drag = .none;
    done(s, a.which);
}
/// Where a line is after half of its time.
fn halfway(curve: []const Point, index: usize) Mark {
    const tick = (fl(curve[index].at) + fl(curve[index + 1].at)) / 2;
    return .{ .tick = tick, .value = round(Curves.at(curve, tick)) };
}
fn hold(ui: *Ui, c: Document, a: *const Sheet, how: @FieldType(Grip, "how"), index: usize, x: i32, y: i32, at: Mark) void {
    const curve = a.curve(c.curves());
    @memcpy(ui.curve.base[0..curve.len], curve);
    ui.curve.count = curve.len;
    ui.drag = .{ .curve = .{ .clip = c.id(), .which = a.which, .how = how, .index = index, .x = x, .y = y, .to_x = x, .to_y = y, .from = at, .to = at } };
}
/// Another corner, or another value for the one that is there. Tells which one
/// it is.
pub fn set(s: *Session, a: *const Sheet, tick: u32, value: i16) ?usize {
    const c = (clipOf(s) orelse return null).curves();
    const k = c.set(a.place(c) orelse return null, a.rest orelse 0, tick, value) orelse return null;
    done(s, a.which);
    return k;
}
/// Takes one corner away.
pub fn unset(s: *Session, which: Which, index: usize) void {
    const c = (clipOf(s) orelse return).curves();
    c.unset(switch (which) {
        .wheel => |w| w,
        .knob => |k| c.lookup(k) orelse return,
    }, index);
    done(s, which);
}
/// Puts a copied curve in the place of another one. It goes as far up and down as
/// before, whatever it moves now. False if there is no room.
pub fn replace(s: *Session, x: *const Sheet, from: []const Point) bool {
    const c = (clipOf(s) orelse return false).curves();
    if (from.len > 0 and from[from.len - 1].at >= Track.Clip.max_steps * Track.ticks_per_step and !s.time.write_song) return false;
    const w = x.place(c) orelse return false;
    var list: [most]Point = undefined;
    for (list[0..from.len], from) |*to, p| {
        const least = fl(p.wheel.least());
        to.* = .{ .at = p.at, .value = x.tidy(true, x.at(@floatCast((fl(p.value) - least) / (full - least)))), .wheel = w, .bend = if (x.holds()) 0 else p.bend };
    }
    if (!c.put(w, list[0..from.len])) return false;
    done(s, x.which);
    return true;
}
/// Takes a whole curve out of the open clip.
pub fn remove(s: *Session, which: Which) void {
    const c = (clipOf(s) orelse return).curves();
    _ = c.put(switch (which) {
        .wheel => |w| w,
        .knob => |k| c.lookup(k) orelse return,
    }, &.{});
    done(s, which);
}
pub fn wipe(ui: *Ui, s: *Session) void {
    remove(s, (sheet(ui, s) orelse return).which);
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = &ui.drag.curve;
    const a = sheet(ui, s) orelse return;
    const c = clipOf(s).?;
    // Somebody may open another clip meanwhile, or look at something else.
    if (c.id() != g.clip or !std.meta.eql(a.which, g.which)) return;
    g.to_x = x;
    g.to_y = y;
    // A hand that trembles changes nothing.
    if (!g.moved and @abs(x - g.x) < 3 and @abs(y - g.y) < 3) return;
    g.moved = true;
    const tick = clip.scale(ui, s).tickAt(x);
    const last = c.length() - 1;
    // Its place may have been lost, if somebody else has cleared the lane.
    const fits = if (a.place(c.curves())) |w| switch (g.how) {
        .corner => shift(ui, s, c.curves(), w, last, g, tick, y, &a),
        .bend => bends(ui, c.curves(), g, y, &a),
        .draw => draws(ui, s, c.curves(), w, last, g, .{ .tick = std.math.clamp(tick, 0, fl(last)), .value = valueAt(ui, &a, y) }, &a),
    } else false;
    if (!fits) ui.status = taken;
    if (ui.auto.on and g.how != .bend) ui.auto.at = @intFromFloat(std.math.clamp(snap(ui, s, g.to.tick), 0, fl(last)));
    done(s, a.which);
}
/// Moves a corner, but not past its neighbours. The two corners of a jump go
/// together, unless Shift sets one of them free.
fn shift(ui: *const Ui, s: *const Session, c: *Curves, w: Wheel, last: i64, g: *Grip, tick: f64, y: i32, x: *const Sheet) bool {
    const base = ui.curve.base[0..ui.curve.count];
    const k = g.index;
    var a = k;
    var b = k;
    if (!ui.fine) {
        while (a > 0 and base[a - 1].at + 1 == base[a].at) a -= 1;
        while (b + 1 < base.len and base[b].at + 1 == base[b + 1].at) b += 1;
    }
    const old = base[k];
    // Two ticks are no jump, so nothing sticks to a neighbour.
    const least = if (a > 0) @min(0, fl(base[a - 1].at + 2) - fl(base[a].at)) else -fl(base[0].at);
    const room = if (b + 1 < base.len) @max(0, fl(base[b + 1].at) - 2 - fl(base[b].at)) else std.math.inf(f64);
    const largest = @min(room, fl(last) - fl(base[b].at));
    var by: f64 = 0;
    if (@abs(g.to_x - g.x) >= 3 and largest >= least) {
        // Right before a line of the grid is on it, too.
        const beside = fl(old.at) - snap(ui, s, fl(old.at));
        by = snap(ui, s, fl(old.at) + tick - g.from.tick) + (if (@abs(beside) <= 1) beside else 0) - fl(old.at);
        by = std.math.clamp(by, least, largest);
    }
    var list: [most]Point = undefined;
    @memcpy(list[0..base.len], base);
    for (list[a .. b + 1]) |*p| p.at = @intFromFloat(fl(p.at) + by);
    if (@abs(y - g.y) >= 3) list[k].value = x.tidy(ui.fine, fl(old.value) + fl(g.y - y) * worth(x));
    g.to = .{ .tick = fl(list[k].at), .value = list[k].value };
    return c.put(w, list[0..base.len]);
}
/// Bends a line so that its middle goes with the mouse.
fn bends(ui: *const Ui, c: *Curves, g: *Grip, y: i32, x: *const Sheet) bool {
    const base = ui.curve.base[0..ui.curve.count];
    const a = fl(base[g.index].value);
    const b = fl(base[g.index + 1].value);
    if (a == b) return true;
    const v = fl(g.from.value) + fl(g.y - y) * worth(x);
    var by = Curves.bendFor((v - a) / (b - a));
    // A straight line is easy to find.
    if (!ui.fine and @abs(by) < 5) by = 0;
    const fits = bend(c, x, base, g.index, by);
    g.to = halfway(x.curve(c), g.index);
    return fits;
}
fn bend(c: *Curves, x: *const Sheet, base: []const Point, index: usize, by: i8) bool {
    var list: [most]Point = undefined;
    @memcpy(list[0..base.len], base);
    list[index].bend = by;
    return c.put(x.place(c) orelse return false, list[0..base.len]);
}
/// Goes on from where the pencil was.
fn draws(ui: *const Ui, s: *const Session, c: *Curves, w: Wheel, last: i64, g: *Grip, to: Mark, x: *const Sheet) bool {
    const end: u32 = @intCast(last);
    const tool = toolOf(ui, x);
    defer g.to = to;
    if (tool == .line or tool == .curve) {
        // One line from where the mouse went down, whatever it did since.
        _ = c.put(w, ui.curve.base[0..ui.curve.count]);
        g.first = std.math.maxInt(u32);
        g.last = 0;
        const a: u32 = @intFromFloat(@min(snap(ui, s, g.from.tick), fl(end)));
        const b: u32 = @intFromFloat(@min(snap(ui, s, to.tick), fl(end)));
        return a == b or line(c, w, end, g, a, g.from.value, b, to.value, tool == .curve, x);
    }
    const by = stepOf(ui, tool);
    if (by == 1) return line(c, w, end, g, @intFromFloat(@round(g.to.tick)), g.to.value, @intFromFloat(@round(to.tick)), to.value, false, x);
    if (s.time.write_song) {
        const map = &s.time.meters;
        const a = map.grid(@intFromFloat(g.to.tick), by)[0];
        const b = map.grid(@intFromFloat(to.tick), by)[0];
        var k = a;
        while (true) {
            const pair = map.grid(k, by);
            const share = if (a == b) 1 else fl(k - a) / fl(b - a);
            const value = x.tidy(ui.fine, fl(g.to.value) + fl(to.value - g.to.value) * share);
            if (!line(c, w, end, g, @intCast(k), value, @intCast(@min(pair[1] - 1, end)), value, false, x)) return false;
            if (k == b) return true;
            k = if (b > a) pair[1] else map.grid(k - 1, by)[0];
        }
    }
    const a: i64 = @as(u32, @intFromFloat(g.to.tick)) / by;
    const b: i64 = @as(u32, @intFromFloat(to.tick)) / by;
    var k = a;
    while (true) : (k += if (b > a) 1 else -1) {
        // A quick hand leaves no gaps.
        const share = if (a == b) 1 else fl(k - a) / fl(b - a);
        const value = x.tidy(ui.fine, fl(g.to.value) + (fl(to.value) - fl(g.to.value)) * share);
        const start: u32 = @intCast(k * by);
        if (!line(c, w, end, g, start, value, @min(start + by - 1, end), value, false, x)) return false;
        if (k == b) return true;
    }
}
fn line(c: *Curves, w: Wheel, end: u32, g: *Grip, a: u32, a_value: i16, b: u32, b_value: i16, curved: bool, x: *const Sheet) bool {
    // Nobody knows where some of them are without a curve. They stay where the
    // first line puts them.
    const rest = x.rest orelse b_value;
    g.first = @min(g.first, a, b);
    g.last = @max(g.last, a, b);
    const first, const from, const last, const to = if (a < b) .{ a, a_value, b, b_value } else .{ b, b_value, a, if (a == b) b_value else a_value };
    // What rises begins slowly, and what falls ends slowly.
    return c.bow(w, rest, @as(i64, end) + 1, first, from, last, to, if (!curved or from == to) 0 else if (to > from) bow else -bow);
}
/// The mouse lets go. What it drew needs fewer corners than it made.
pub fn drop(ui: *Ui, s: *Session, g: *const Grip) void {
    const a = sheet(ui, s) orelse return;
    const c = clipOf(s).?;
    if (c.id() != g.clip or !std.meta.eql(a.which, g.which) or g.how != .draw or g.first > g.last) return;
    // With the two corners beside it, from which the old line goes on. The mouse
    // points no better than this.
    c.curves().thin(a.find(c.curves()) orelse return, g.first -| 1, g.last + 1, worth(&a));
    if (s.time.write_song) Session.Timeline.publishLanes(s) else s.commit();
}

/// Draws the sheet: the curve, its corners and where it is played.
pub fn draw(ui: *Ui, s: *const Session, x: *const Sheet) void {
    const g = &ui.screen;
    const c = clipOf(s) orelse return;
    const curve = x.curve(c.curves());
    const k = clip.scale(ui, s);
    const z = x.z;
    const long = c.length();
    const large = ui.auto.on;
    ui.within(z);
    g.rect(z.x, z.y, z.w, z.h, style.deep);
    const base: i32 = @intFromFloat(yOf(z, x.least(), fl(x.middle())));
    const right = @min((z.x + z.w) * 2, k.x(fl(long)));
    if (curve.len > 0) {
        var i = z.x * 2;
        while (i < right) : (i += 1) {
            const y: i32 = @intFromFloat(yOf(z, x.least(), Curves.at(curve, @max(0, (fl(i) + 0.5 - k.left) / k.per))));
            g.fine(i, @min(y, base), 1, @intCast(@abs(y - base)), Screen.mix(style.deep, x.color, 1, 6));
        }
    }
    if (large and !s.time.write_song) clip.shadow(ui, s, z);
    clip.lines(ui, s, z, notes.stepOf(ui));
    if (if (x.param()) |p| p.labels else null) |all| choices(ui, x, all) else g.fine(z.x * 2, base, z.w * 2, 1, 0x3d4459);
    if (s.time.write_song) if (ui.auto.span) |r| {
        const a = std.math.clamp(@divFloor(k.x(fl(r[0])), 2), z.x, z.x + z.w);
        const b = std.math.clamp(@divFloor(k.x(fl(r[1])), 2), z.x, z.x + z.w);
        if (b > a) g.tint(a, z.y, b - a, z.h, style.cv, 40);
    };
    ui.hit(z.x, z.y, z.w, z.h, .curve);
    if (curve.len > 0) trace(ui, curve, k, z, x.color, 3);
    if (right < (z.x + z.w) * 2) g.tint(@divFloor(right, 2), z.y, z.x + z.w - @divFloor(right, 2), z.h, style.back, 150);
    if (curve.len == 0) {
        if (Ui.Automation.ghost(ui, s)) |points| trace(ui, points, k, z, style.teal, 3) else hint(ui, x);
    }
    const held = holding(ui, s, x);
    if (large and ui.focus == .lane) g.fine(k.x(fl(ui.auto.at)), z.y * 2, 2, z.h * 2, style.cv);
    if (large and !x.holds()) for (0..curve.len -| 1) |i| {
        // A line that is long and steep enough can be bent.
        const from = k.x(fl(curve[i].at));
        const to = k.x(fl(curve[i + 1].at));
        if (from >= right or to <= z.x * 2 or to - from < 56 or @abs(fl(curve[i].value) - fl(curve[i + 1].value)) < 16 * worth(x)) continue;
        const mid = halfway(curve, i);
        const mx = k.x(mid.tick);
        const my: i32 = @intFromFloat(yOf(z, x.least(), fl(mid.value)));
        const mine = held != null and held.?.how == .bend and held.?.index == i;
        g.disc(@floatFromInt(mx), @floatFromInt(my), 5, if (mine) 0xffffff else x.color, 1);
        if (!mine) g.disc(@floatFromInt(mx), @floatFromInt(my), 3, style.deep, 1);
        ui.hit(@divFloor(mx, 2) - 5, @divFloor(my, 2) - 5, 11, 11, .{ .flex = i });
    };
    for (curve, 0..) |p, i| {
        const px = k.x(fl(p.at));
        if (p.at >= long or px < z.x * 2 - handle or px > (z.x + z.w) * 2 + handle) continue;
        const y: i32 = @intFromFloat(yOf(z, x.least(), fl(p.value)));
        const mine = held != null and held.?.how == .corner and held.?.index == i;
        // In the middle of many that lie closely together, none can be meant.
        if (!mine and i > 0 and near(curve[i - 1], px, y, k, z) and i + 1 < curve.len and near(curve[i + 1], px, y, k, z)) continue;
        g.fine(px - 4, y - 4, 8, 8, if (mine) 0xffffff else x.color);
        g.fine(px - 2, y - 2, 4, 4, if (mine) x.color else style.deep);
        ui.hit(@divFloor(px, 2) - handle / 2, @divFloor(y, 2) - handle / 2, handle, handle, .{ .corner = i });
    }
    clip.drawHead(ui, s, z);
    ui.whole();
}
/// Whether the curve runs through a part of the picture.
pub fn crosses(ui: *const Ui, s: *const Session, x: *const Sheet, a: Area) bool {
    const c = clipOf(s) orelse return false;
    const curve = x.curve(c.curves());
    const k = clip.scale(ui, s);
    var before: ?f64 = null;
    var i = a.x * 2;
    while (i <= (a.x + a.w) * 2) : (i += 1) {
        const value = if (curve.len > 0) Curves.at(curve, @max(0, (fl(i) - k.left) / k.per)) else fl(x.rest orelse return false);
        const y = yOf(x.z, x.least(), value);
        // With what is between two columns, where it jumps.
        if (@min(y, before orelse y) < fl((a.y + a.h) * 2) and @max(y, before orelse y) > fl(a.y * 2)) return true;
        before = y;
    }
    return false;
}
/// What the mouse holds of this curve, if it does.
pub fn holding(ui: *const Ui, s: *const Session, x: *const Sheet) ?*const Grip {
    const c = clipOf(s) orelse return null;
    return if (ui.drag == .curve and ui.drag.curve.clip == c.id() and std.meta.eql(ui.drag.curve.which, x.which)) &ui.drag.curve else null;
}
/// Where it stands without a curve, and what to do about it.
fn hint(ui: *Ui, x: *const Sheet) void {
    const g = &ui.screen;
    const z = x.z;
    var room: [96]u8 = undefined;
    var buf: [12]u8 = undefined;
    if (x.which == .wheel) return say(g, z, z.y + @divTrunc(z.h, 2), style.print(&room, "No {s} in this clip. Draw it here, or move it while you record.", .{wheels.nameOf(x.which.wheel.code, &buf)}));
    const y: i32 = @intFromFloat(yOf(z, x.least(), fl(x.rest.?)));
    var i = z.x * 2;
    while (i < (z.x + z.w) * 2) : (i += 12) g.fine(i, y, 6, 2, Screen.mix(style.deep, x.color, 5, 8));
    // Not where the line is.
    say(g, z, @divFloor(y, 2) + @as(i32, if (@divFloor(y, 2) > z.y + @divTrunc(z.h, 2)) -22 else 22), "This lane is empty. Draw here, or turn it while the song plays, with TOUCH or LATCH.");
}
/// Words in the middle, which notes and lines leave alone.
fn say(g: *Screen, z: Area, y: i32, words: []const u8) void {
    const mid = z.x + @divTrunc(z.w, 2);
    const w = Screen.measure(.small, words, 0) + 14;
    g.tint(mid - @divTrunc(w, 2), y - 8, w, 17, style.deep, 220);
    g.center(.small, mid, y, style.dim, words, 0);
}
/// The positions of a knob that has only a few, with their names.
fn choices(ui: *Ui, x: *const Sheet, all: []const []const u8) void {
    const g = &ui.screen;
    const z = x.z;
    const each = @divTrunc(z.h * 2 - 2 * margin, @as(i32, @intCast(@max(1, all.len - 1))));
    // Names stay apart from each other.
    const by: usize = @intCast(@max(1, @divTrunc(27, @max(1, each)) + 1));
    for (all, 0..) |name, i| {
        const y: i32 = @intFromFloat(yOf(z, 0, fl(i) / fl(@max(1, all.len - 1)) * full));
        if (each >= 6) g.fine(z.x * 2, y, z.w * 2, 1, 0x3d4459);
        if (i % by != 0) continue;
        const at = std.math.clamp(@divFloor(y, 2) - 13, z.y + 1, z.y + z.h - 13);
        g.text(.small, z.x + z.w - 6 - Screen.measure(.small, name, 0), at, style.dim, name);
    }
}
/// Whether another corner is too near to tell the two apart.
fn near(p: Point, x: i32, y: i32, k: clip.Scale, z: Area) bool {
    const other: i32 = @intFromFloat(yOf(z, p.wheel.least(), fl(p.value)));
    return @abs(k.x(fl(p.at)) - x) < 2 * handle and @abs(other - y) < 2 * handle;
}
/// The line of a curve in an area, as far as the clip goes.
pub fn trace(ui: *Ui, curve: []const Point, k: clip.Scale, z: Area, color: u32, thick: f32) void {
    const w = curve[0].wheel;
    const from = @max(0, k.tickAt(z.x));
    const right: f32 = @floatFromInt((z.x + z.w) * 2);
    var x: f32 = @floatCast(k.left + from * k.per);
    var y: f32 = @floatCast(yOf(z, w.least(), Curves.at(curve, from)));
    const first = Curves.later(curve, from);
    for (curve[first..], first..) |p, i| {
        const to_x: f32 = @floatCast(k.left + fl(p.at) * k.per);
        const to_y: f32 = @floatCast(yOf(z, w.least(), fl(p.value)));
        if (w.steps()) {
            ui.screen.line(x, y, to_x, y, thick, color);
            x = to_x;
        } else if (i > 0 and curve[i - 1].bend != 0) {
            // A bent one is made of many short ones.
            while (x + 5 < @min(to_x, right)) {
                const next_y: f32 = @floatCast(yOf(z, w.least(), Curves.at(curve, (x + 5 - k.left) / k.per)));
                ui.screen.line(x, y, x + 5, next_y, thick, color);
                x += 5;
                y = next_y;
            }
        }
        ui.screen.line(x, y, to_x, to_y, thick, color);
        x = to_x;
        y = to_y;
        if (x > right) return;
    }
    ui.screen.line(x, y, right, y, thick, color);
}
