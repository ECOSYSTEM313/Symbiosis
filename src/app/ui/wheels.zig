//! The strip below the piano roll while it shows how a wheel of the clip moves
//! on the lane of the keys. `curve.zig` draws it.
const std = @import("std");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const style = @import("style.zig");
const notes = @import("notes.zig");
const editor = @import("curve.zig");
const Area = style.Area;
const Curves = Track.Curves;
const Wheel = Curves.Wheel;

/// Those that most devices and plug-ins have.
const usual = [_]u9{ midi.bend, midi.modulation, midi.pressure, midi.pedal, 2, 7, 10, 11, 71, 74 };
const hint = "Drag to draw it: in steps of the grid, freely with Shift, straight with Option. A double click sets a corner or takes it away.";
const elsewhere = "This one is for plug-ins and for your devices. The built-in instruments hear the bend, the modulation, the pressure and the pedal.";

fn clipOf(s: *const Session) ?*Track.Clip {
    return if (s.slot()) |n| &n.clip else null;
}
/// The wheel in sight, on the lane of the keys.
pub fn seen(ui: *const Ui, s: *const Session) ?Wheel {
    return .{ .lane = @intCast(s.lane()), .code = ui.curve.shows orelse return null };
}
pub fn sheet(ui: *const Ui, s: *const Session) ?editor.Sheet {
    return .of(s, .{ .wheel = seen(ui, s) orelse return null }, notes.shape(ui, s).strip orelse return null);
}
pub const most = Curves.codes;
/// What can move on a lane: what does so already, then the usual ones, and the pressure
/// of the key that is chosen.
pub fn choices(c: *const Track.Clip, lane: u2, key: ?u7, out: *[most]u9) []const u9 {
    var n: usize = 0;
    var i: usize = 0;
    while (c.curves.from(i)) |curve| : (i += curve.len) {
        const w = curve[0].wheel;
        // The knobs of the rack come after all wheels.
        if (w.knob) break;
        if (w.lane != lane) continue;
        out[n] = w.code;
        n += 1;
    }
    for (usual) |code| if (c.curves.of(.{ .code = code, .lane = lane }).len == 0) {
        out[n] = code;
        n += 1;
    };
    if (key) |k| {
        const w = Wheel.of(lane, midi.pressure, k);
        if (c.curves.of(w).len == 0) {
            out[n] = w.code;
            n += 1;
        }
    }
    return out[0..n];
}
/// The velocities come first, and after the last wheel.
pub fn next(ui: *Ui, s: *const Session, by: i32) void {
    const c = clipOf(s) orelse return;
    var room: [most]u9 = undefined;
    const list = choices(c, @intCast(s.lane()), notes.keyOf(s), &room);
    const n: i32 = if (notes.expressive(s, c)) notes.axes.len else 0;
    const now: i32 = if (ui.curve.shows == null and n != 0 and ui.roll.expression != null) @as(i32, ui.roll.expression.?) + 1 else for (list, 1..) |x, i| {
        if (x == ui.curve.shows) break @as(i32, @intCast(i)) + n;
    } else 0;
    const to = @mod(now + by, @as(i32, @intCast(list.len + 1)) + n);
    ui.roll.expression = if (to > 0 and to <= n) @intCast(to - 1) else null;
    ui.curve.shows = if (to <= n) null else list[@intCast(to - n - 1)];
    if (ui.roll.expression != null) ui.status = "Select a note and draw on its strip. Double-click the strip to clear just that gesture.";
    if (seen(ui, s)) |w| ui.status = if (heard(w)) hint else elsewhere;
}
/// Whether the built-in instruments do anything with it.
pub fn heard(w: Wheel) bool {
    return switch (w.number()) {
        midi.bend, midi.modulation, midi.pressure, midi.pedal => true,
        else => false,
    };
}
/// Turns to a wheel that has just been recorded for the first time. Many
/// keyboards feel some pressure with every key, so that alone does not count.
pub fn reveal(ui: *Ui, s: *const Session, w: Wheel) void {
    if (w.lane != s.lane() or w.number() == midi.pressure) return;
    ui.curve.shows = w.code;
    ui.roll.expression = null;
    if (!ui.auto.on) return;
    Ui.Automation.choose(ui, s, .{ .wheel = w });
    ui.auto.seek = .lane;
}

/// At most eight letters, for there is no room for more.
pub fn nameOf(code: ?u9, buf: *[12]u8) []const u8 {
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
/// At the left: what the strip shows, and the way to the others. `says` takes
/// the place of the name while the mouse holds something.
pub fn drawName(ui: *Ui, s: *const Session, c: *const Track.Clip, z: Area, says: ?[]const u8) void {
    const x = z.x - notes.keys_w;
    const w = seen(ui, s);
    var buf: [12]u8 = undefined;
    ui.screen.text(.small, x, z.y + 2, if (says != null) style.bright else style.dim, says orelse if (notes.shownAxis(ui, s, c)) |axis| notes.axes[axis] else nameOf(ui.curve.shows, &buf));
    ui.hit(x, z.y, notes.keys_w - 2, 17, .{ .shows = 1 });
    // Lit if there is something to be found.
    const others = for (c.curves.all()) |p| {
        if (!p.wheel.knob and p.wheel.lane == s.lane() and p.wheel.code != ui.curve.shows) break true;
    } else false;
    const color: u32 = if (others or notes.expressive(s, c)) style.lanes[s.lane()] else style.dim;
    ui.small(x, z.y + 18, 14, 17, "←", color, false, .{ .shows = -1 });
    ui.small(x + 16, z.y + 18, 14, 17, "→", color, false, .{ .shows = 1 });
    if (w != null and c.curves.of(w.?).len > 0) ui.small(x + 32, z.y + 18, 14, 17, "×", style.red, false, .wipe);
}
pub fn draw(ui: *Ui, s: *const Session, c: *const Track.Clip) void {
    const x = sheet(ui, s) orelse return;
    editor.draw(ui, s, &x);
    var buf: [16]u8 = undefined;
    drawName(ui, s, c, x.z, if (editor.holding(ui, s, &x)) |g| x.says(@floatFromInt(g.to.value), &buf) else null);
}
