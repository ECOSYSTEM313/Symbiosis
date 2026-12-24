//! The strip below the piano roll while it shows how a wheel of the clip moves.
//! The mouse draws its curve in steps of the grid, freely with Shift and
//! straight with Option. A double click sets a corner or takes one away.
const std = @import("std");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const notes = @import("notes.zig");
const Area = style.Area;
const Curves = Track.Curves;
const Wheel = Curves.Wheel;
const Point = Curves.Point;
const most = Curves.most;
const full = Curves.full;

pub const State = struct {
    /// The code of the wheel in sight. Without one there are velocities.
    shows: ?u9 = null,
    /// Its corners as they were when the mouse went down.
    base: [most]Point = undefined,
    count: usize = 0,
};
const Mark = struct { tick: f64, value: i16 };
/// What the mouse does: it moves a corner, or it draws.
pub const Grip = struct {
    clip: u32,
    wheel: Wheel,
    corner: ?usize = null,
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
/// Those that most devices and plug-ins have.
const usual = [_]u9{ midi.bend, midi.modulation, midi.pressure, midi.pedal, 2, 7, 10, 11, 71, 74 };
const hint = "Drag to draw it: in steps of the grid, freely with Shift, straight with Option. A double click sets a corner or takes it away.";
const elsewhere = "This one is for plug-ins and for your devices. The built-in instruments hear the bend, the modulation, the pressure and the pedal.";
const taken = "This clip is full. No more corners fit into it.";
/// Room above and below, so that corners at both ends can be seen. In device pixels.
const margin = 6;
/// A corner's place for the mouse, in points.
const handle = 9;

fn clipOf(s: *const Session) ?*Track.Clip {
    return if (s.slot()) |n| &n.clip else null;
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
fn round(v: f64) i16 {
    return @intFromFloat(@round(v));
}
/// The wheel in sight, on the lane of the keys.
pub fn seen(ui: *const Ui, s: *const Session) ?Wheel {
    return .{ .lane = @intCast(s.lane()), .code = ui.curve.shows orelse return null };
}
/// What the strip can show: the velocities, then what moves on this lane, then
/// the usual ones.
fn choices(c: *const Track.Clip, lane: u2, out: *[Curves.codes + 1]?u9) []const ?u9 {
    out[0] = null;
    var n: usize = 1;
    var i: usize = 0;
    while (c.curves.from(i)) |curve| : (i += curve.len) if (curve[0].wheel.lane == lane) {
        out[n] = curve[0].wheel.code;
        n += 1;
    };
    for (usual) |code| if (c.curves.of(.{ .code = code, .lane = lane }).len == 0) {
        out[n] = code;
        n += 1;
    };
    return out[0..n];
}
pub fn next(ui: *Ui, s: *const Session, by: i32) void {
    const c = clipOf(s) orelse return;
    var room: [Curves.codes + 1]?u9 = undefined;
    const list = choices(c, @intCast(s.lane()), &room);
    const now: i32 = for (list, 0..) |x, i| {
        if (x == ui.curve.shows) break @intCast(i);
    } else 0;
    ui.curve.shows = list[@intCast(@mod(now + by, @as(i32, @intCast(list.len))))];
    if (seen(ui, s)) |w| ui.status = switch (w.number()) {
        midi.bend, midi.modulation, midi.pressure, midi.pedal => hint,
        else => elsewhere,
    };
}
/// Turns to a wheel that has just been recorded for the first time. Many
/// keyboards feel some pressure with every key, so that alone does not count.
pub fn reveal(ui: *Ui, s: *const Session, w: Wheel) void {
    if (w.lane == s.lane() and w.number() != midi.pressure) ui.curve.shows = w.code;
}
/// Takes the whole curve away.
pub fn wipe(ui: *Ui, s: *Session) void {
    const c = clipOf(s) orelse return;
    _ = c.curves.put(seen(ui, s) orelse return, &.{});
    s.commit();
}

/// Where a value is, in device pixels.
fn yOf(z: Area, w: Wheel, value: f64) f64 {
    const least = fl(w.least());
    return fl(z.y * 2 + margin) + (full - value) / (full - least) * fl(z.h * 2 - 2 * margin);
}
/// What one point of the picture is worth.
fn worth(z: Area, w: Wheel) f64 {
    return (full - fl(w.least())) / fl(z.h - margin);
}
fn valueAt(ui: *const Ui, z: Area, w: Wheel, y: i32) i16 {
    return tidy(ui, w, full - fl(2 * (y - z.y) - margin) / 2 * worth(z, w));
}
/// A value that the wheel can have. The middle of a pitch wheel is easy to
/// find, but not in the way of whoever holds Shift.
fn tidy(ui: *const Ui, w: Wheel, value: f64) i16 {
    if (switches(w)) return if (value < full / 2) 0 else full;
    if (w.least() < 0 and !ui.fine and @abs(value) < full / 16) return 0;
    return round(std.math.clamp(value, fl(w.least()), full));
}
/// Pedals are up or down.
fn switches(w: Wheel) bool {
    return w.number() >= midi.pedal and w.number() <= midi.pedal + 5;
}
/// As wide as the steps are, in ticks.
fn stepOf(ui: *const Ui) u32 {
    return if (ui.fine) 1 else notes.gridOf(ui);
}
fn snap(ui: *const Ui, tick: f64) f64 {
    const by = fl(stepOf(ui));
    return @round(tick / by) * by;
}

/// The mouse goes down on the bare strip.
pub fn touch(ui: *Ui, s: *Session, x: i32, y: i32, twice: bool) void {
    const c = clipOf(s) orelse return;
    const w = seen(ui, s) orelse return;
    const z = notes.shape(ui, s).strip orelse return;
    ui.focus = .notes;
    const tick = @max(0, clip.scale(ui, s).tickAt(x));
    if (tick >= fl(c.length())) {
        ui.status = "The clip ends before this. Make it longer first.";
        return;
    }
    const at = Mark{ .tick = @min(tick, fl(c.length() - 1)), .value = valueAt(ui, z, w, y) };
    if (!twice) return hold(ui, c, w, null, x, y, at);
    // The mouse goes on with the new corner.
    const k = set(c, w, @min(@as(u32, @intFromFloat(snap(ui, tick))), @as(u32, @intCast(c.length() - 1))), at.value) orelse {
        ui.status = taken;
        return;
    };
    s.commit();
    hold(ui, c, w, k, x, y, at);
}
/// The mouse goes down on a corner.
pub fn grab(ui: *Ui, s: *Session, index: usize, x: i32, y: i32, twice: bool) void {
    const c = clipOf(s) orelse return;
    const w = seen(ui, s) orelse return;
    const curve = c.curves.of(w);
    if (index >= curve.len) return;
    ui.focus = .notes;
    // A straight line can begin at a corner.
    const mark = Mark{ .tick = @min(fl(curve[index].at), fl(c.length() - 1)), .value = curve[index].value };
    if (!twice and ui.twin and !w.steps()) return hold(ui, c, w, null, x, y, mark);
    if (!twice) return hold(ui, c, w, index, x, y, .{ .tick = clip.scale(ui, s).tickAt(x), .value = mark.value });
    var list: [most]Point = undefined;
    @memcpy(list[0..index], curve[0..index]);
    @memcpy(list[index .. curve.len - 1], curve[index + 1 ..]);
    _ = c.curves.put(w, list[0 .. curve.len - 1]);
    s.commit();
}
fn hold(ui: *Ui, c: *const Track.Clip, w: Wheel, corner: ?usize, x: i32, y: i32, at: Mark) void {
    const curve = c.curves.of(w);
    @memcpy(ui.curve.base[0..curve.len], curve);
    ui.curve.count = curve.len;
    ui.drag = .{ .curve = .{ .clip = c.id, .wheel = w, .corner = corner, .x = x, .y = y, .to_x = x, .to_y = y, .from = at, .to = at } };
}
/// One more corner, to which the lines beside it go. What only knows steps gets
/// a new one from here to the next corner. Null if there is no room.
fn set(c: *Track.Clip, w: Wheel, tick: u32, value: i16) ?usize {
    const curve = c.curves.of(w);
    if (curve.len + 2 > most) return null;
    var list: [most]Point = undefined;
    var k: usize = 0;
    while (k < curve.len and curve[k].at < tick) : (k += 1) list[k] = curve[k];
    const after = curve[if (k < curve.len and curve[k].at == tick) k + 1 else k..];
    if (w.steps() and k == 0 and tick > 0) {
        const was: i16 = if (curve.len > 0) curve[0].value else 0;
        if (was != value) {
            list[0] = .{ .at = 0, .value = was, .wheel = w };
            k = 1;
        }
    }
    list[k] = .{ .at = tick, .value = value, .wheel = w };
    @memcpy(list[k + 1 ..][0..after.len], after);
    return if (c.curves.put(w, list[0 .. k + 1 + after.len])) k else null;
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const c = clipOf(s) orelse return;
    const g = &ui.drag.curve;
    const z = notes.shape(ui, s).strip orelse return;
    // Somebody may open another clip meanwhile.
    if (c.id != g.clip) return;
    g.to_x = x;
    g.to_y = y;
    // A hand that trembles changes nothing.
    if (!g.moved and @abs(x - g.x) < 3 and @abs(y - g.y) < 3) return;
    g.moved = true;
    const tick = clip.scale(ui, s).tickAt(x);
    const fits = if (g.corner) |k| shift(ui, c, g, k, tick, y, z) else draws(ui, c, g, .{ .tick = std.math.clamp(tick, 0, fl(c.length() - 1)), .value = valueAt(ui, z, g.wheel, y) });
    if (!fits) ui.status = taken;
    s.commit();
}
/// Moves a corner, but not past its neighbours. The two corners of a jump go
/// together, unless Shift sets one of them free.
fn shift(ui: *const Ui, c: *Track.Clip, g: *Grip, k: usize, tick: f64, y: i32, z: Area) bool {
    const base = ui.curve.base[0..ui.curve.count];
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
    const largest = @min(room, fl(c.length() - 1) - fl(base[b].at));
    var by: f64 = 0;
    if (@abs(g.to_x - g.x) >= 3 and largest >= least) {
        // Right before a line of the grid is on it, too.
        const beside = fl(old.at) - snap(ui, fl(old.at));
        by = snap(ui, fl(old.at) + tick - g.from.tick) + (if (@abs(beside) <= 1) beside else 0) - fl(old.at);
        by = std.math.clamp(by, least, largest);
    }
    var list: [most]Point = undefined;
    @memcpy(list[0..base.len], base);
    for (list[a .. b + 1]) |*p| p.at = @intFromFloat(fl(p.at) + by);
    if (@abs(y - g.y) >= 3) list[k].value = tidy(ui, g.wheel, fl(old.value) + fl(g.y - y) * worth(z, g.wheel));
    g.to = .{ .tick = fl(list[k].at), .value = list[k].value };
    return c.curves.put(g.wheel, list[0..base.len]);
}
/// Goes on from where the pencil was.
fn draws(ui: *const Ui, c: *Track.Clip, g: *Grip, to: Mark) bool {
    const last: u32 = @intCast(c.length() - 1);
    const by = stepOf(ui);
    defer g.to = to;
    if (ui.twin and !g.wheel.steps()) {
        // One line from where the mouse went down, whatever it did since.
        _ = c.curves.put(g.wheel, ui.curve.base[0..ui.curve.count]);
        g.first = std.math.maxInt(u32);
        g.last = 0;
        const a: u32 = @intFromFloat(snap(ui, g.from.tick));
        const b: u32 = @intFromFloat(snap(ui, to.tick));
        return a == b or line(c, g, @min(a, last), g.from.value, @min(b, last), to.value);
    }
    if (by == 1) return line(c, g, @intFromFloat(@round(g.to.tick)), g.to.value, @intFromFloat(@round(to.tick)), to.value);
    const a: i64 = @as(u32, @intFromFloat(g.to.tick)) / by;
    const b: i64 = @as(u32, @intFromFloat(to.tick)) / by;
    var k = a;
    while (true) : (k += if (b > a) 1 else -1) {
        // A quick hand leaves no gaps.
        const share = if (a == b) 1 else fl(k - a) / fl(b - a);
        const value = tidy(ui, g.wheel, fl(g.to.value) + (fl(to.value) - fl(g.to.value)) * share);
        const start: u32 = @intCast(k * by);
        if (!line(c, g, start, value, @min(start + by - 1, last), value)) return false;
        if (k == b) return true;
    }
}
fn line(c: *Track.Clip, g: *Grip, a: u32, a_value: i16, b: u32, b_value: i16) bool {
    const w = g.wheel;
    // Nobody knows where the others are without a curve. They stay where the
    // first line puts them.
    const rest = if (w.rest()) |r| Curves.valueOf(r) else b_value;
    g.first = @min(g.first, a, b);
    g.last = @max(g.last, a, b);
    if (a < b) return c.curves.draw(w, rest, c.length(), a, a_value, b, b_value);
    return c.curves.draw(w, rest, c.length(), b, b_value, a, if (a == b) b_value else a_value);
}
/// The mouse lets go. What it drew needs fewer corners than it made.
pub fn drop(ui: *Ui, s: *Session, g: *const Grip) void {
    const c = clipOf(s) orelse return;
    const z = notes.shape(ui, s).strip orelse return;
    if (c.id != g.clip or g.corner != null or g.first > g.last) return;
    // With the two corners beside it, from which the old line goes on. The mouse
    // points no better than this.
    c.curves.thin(g.wheel, g.first -| 1, g.last + 1, worth(z, g.wheel));
    s.commit();
}

/// At most eight letters, for there is no room for more.
fn nameOf(code: ?u9, buf: *[12]u8) []const u8 {
    const w = Wheel{ .lane = 0, .code = code orelse return "VELOCITY" };
    if (w.key()) |k| return style.print(buf, "KEY {s}{d}", .{ notes.names[k % 12], @as(i32, k / 12) - 1 });
    return switch (w.number()) {
        midi.bend => "BEND",
        midi.modulation => "MOD",
        midi.pressure => "PRESSURE",
        midi.pedal => "PEDAL",
        2 => "BREATH",
        7 => "VOLUME",
        10 => "PAN",
        11 => "EXPRESS",
        else => |n| style.print(buf, "CC {d}", .{n}),
    };
}
/// A value as devices and musicians write it.
fn shown(w: Wheel, value: i16, buf: *[12]u8) []const u8 {
    if (switches(w)) return if (value < full / 2) "UP" else "DOWN";
    if (w.number() == midi.bend) return style.print(buf, "{s}{d} %", .{ if (value > 0) "+" else "", round(fl(value) * 100 / full) });
    return style.print(buf, "{d}", .{round(fl(value) * 127 / full)});
}
/// At the left: what the strip shows, and the way to the others. `says` takes
/// the place of the name while the mouse holds something.
pub fn drawName(ui: *Ui, s: *const Session, c: *const Track.Clip, z: Area, says: ?[]const u8) void {
    const x = z.x - notes.keys_w;
    const w = seen(ui, s);
    var buf: [12]u8 = undefined;
    ui.screen.text(.small, x, z.y + 2, if (says != null) style.bright else style.dim, says orelse nameOf(ui.curve.shows, &buf));
    ui.hit(x, z.y, notes.keys_w - 2, 17, .{ .shows = 1 });
    // Lit if there is something to be found.
    const others = for (c.curves.all()) |p| {
        if (p.wheel.lane == s.lane() and p.wheel.code != ui.curve.shows) break true;
    } else false;
    const color: u32 = if (others) style.lanes[s.lane()] else style.dim;
    ui.small(x, z.y + 18, 14, 17, "←", color, false, .{ .shows = -1 });
    ui.small(x + 16, z.y + 18, 14, 17, "→", color, false, .{ .shows = 1 });
    if (w != null and c.curves.of(w.?).len > 0) ui.small(x + 32, z.y + 18, 14, 17, "×", style.red, false, .wipe);
}
pub fn draw(ui: *Ui, s: *const Session, c: *const Track.Clip, z: Area) void {
    const g = &ui.screen;
    const w = seen(ui, s) orelse return;
    const curve = c.curves.of(w);
    const k = clip.scale(ui, s);
    const color = style.lanes[w.lane];
    const long = c.length();
    ui.within(z);
    g.rect(z.x, z.y, z.w, z.h, style.deep);
    // Lit from the middle of a pitch wheel, or from the bottom.
    const base: i32 = @intFromFloat(yOf(z, w, 0));
    const right = @min((z.x + z.w) * 2, k.x(fl(long)));
    if (curve.len > 0) {
        var x = z.x * 2;
        while (x < right) : (x += 1) {
            const y: i32 = @intFromFloat(yOf(z, w, Curves.at(curve, @max(0, (fl(x) + 0.5 - k.left) / k.per))));
            g.fine(x, @min(y, base), 1, @intCast(@abs(y - base)), Screen.mix(style.deep, color, 1, 6));
        }
    }
    clip.lines(ui, s, z, notes.stepOf(ui));
    g.fine(z.x * 2, base, z.w * 2, 1, 0x3d4459);
    ui.hit(z.x, z.y, z.w, z.h, .curve);
    var buf: [12]u8 = undefined;
    if (curve.len > 0) trace(ui, curve, k, z, color, 3) else {
        var room: [96]u8 = undefined;
        g.center(.small, z.x + @divTrunc(z.w, 2), z.y + @divTrunc(z.h, 2), style.dim, style.print(&room, "No {s} in this clip. Draw it here, or move it while you record.", .{nameOf(w.code, &buf)}), 0);
    }
    if (right < (z.x + z.w) * 2) g.tint(@divFloor(right, 2), z.y, z.x + z.w - @divFloor(right, 2), z.h, style.back, 150);
    const held = if (ui.drag == .curve and ui.drag.curve.clip == c.id and ui.drag.curve.wheel == w) &ui.drag.curve else null;
    for (curve, 0..) |p, i| {
        const x = k.x(fl(p.at));
        if (p.at >= long or x < z.x * 2 - handle or x > (z.x + z.w) * 2 + handle) continue;
        const y: i32 = @intFromFloat(yOf(z, w, fl(p.value)));
        const mine = held != null and held.?.corner == i;
        // In the middle of many that lie closely together, none can be meant.
        if (!mine and i > 0 and near(curve[i - 1], x, y, k, z) and i + 1 < curve.len and near(curve[i + 1], x, y, k, z)) continue;
        g.fine(x - 4, y - 4, 8, 8, if (mine) 0xffffff else color);
        g.fine(x - 2, y - 2, 4, 4, if (mine) color else style.deep);
        ui.hit(@divFloor(x, 2) - handle / 2, @divFloor(y, 2) - handle / 2, handle, handle, .{ .corner = i });
    }
    clip.drawHead(ui, s, z);
    ui.whole();
    drawName(ui, s, c, z, if (held) |h| shown(w, h.to.value, &buf) else null);
}
/// Whether another corner is too near to tell the two apart.
fn near(p: Point, x: i32, y: i32, k: clip.Scale, z: Area) bool {
    const other: i32 = @intFromFloat(yOf(z, p.wheel, fl(p.value)));
    return @abs(k.x(fl(p.at)) - x) < 2 * handle and @abs(other - y) < 2 * handle;
}
/// The line of a curve in an area, as far as the clip goes.
pub fn trace(ui: *Ui, curve: []const Point, k: clip.Scale, z: Area, color: u32, thick: f32) void {
    const w = curve[0].wheel;
    const from = @max(0, k.tickAt(z.x));
    const long: f64 = fl(z.w * 2) / k.per;
    var x: f32 = @floatCast(k.left + from * k.per);
    var y: f32 = @floatCast(yOf(z, w, Curves.at(curve, from)));
    for (curve[Curves.later(curve, from)..]) |p| {
        const to_x: f32 = @floatCast(k.left + fl(p.at) * k.per);
        const to_y: f32 = @floatCast(yOf(z, w, fl(p.value)));
        if (w.steps()) {
            ui.screen.line(x, y, to_x, y, thick, color);
            x = to_x;
        }
        ui.screen.line(x, y, to_x, to_y, thick, color);
        x = to_x;
        y = to_y;
        if (fl(p.at) > from + long) return;
    }
    ui.screen.line(x, y, @floatFromInt((z.x + z.w) * 2), y, thick, color);
}
