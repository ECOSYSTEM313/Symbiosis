//! Freezing on the screen: a button behind the devices of a track, how far it is, and
//! what a frozen track shows in their place. How it is done is in `app/freeze.zig`.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Freeze = @import("../freeze.zig");
const Screen = @import("../screen.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const Groups = Session.Groups;
const Ice = @This();

/// What somebody asks for: the open track is frozen or comes back, only its sound stays,
/// or the work ends.
pub const Press = enum { freeze, commit, stop };

/// Under way, or done and waiting for a good moment.
job: ?*Freeze = null,
/// Another project is open by now.
left: bool = false,
title: Label = .{},
words: [200]u8 = undefined,
seen: u32 = 0,

pub fn deinit(x: *Ice) void {
    if (x.job) |j| j.destroy();
    x.* = .{};
}
/// Another project comes.
pub fn part(ui: *Ui) void {
    const x = &ui.ice;
    const j = x.job orelse return;
    j.stop();
    x.left = true;
}
fn current(ui: *const Ui) ?*Freeze {
    return if (ui.ice.left) null else ui.ice.job;
}
pub fn press(ui: *Ui, s: *Session, what: Press) void {
    if (what == .stop) {
        if (ui.ice.job) |j| j.stop();
        return;
    }
    ui.say(begin(ui, s, if (what == .commit) .commit else .freeze));
}
fn begin(ui: *Ui, s: *Session, way: Freeze.Way) !void {
    const x = &ui.ice;
    // What comes out of it goes into the song, and this is not the song.
    if (s.looking) return error.EarlierVersion;
    if (ui.master) return error.NoFreeze;
    const i = Groups.awake(s, s.open.strip);
    var room: [Label.room + 8]u8 = undefined;
    if (Groups.below(s, i) != null) {
        x.title = .from(s.called(i, &room));
        if (way == .commit) {
            try s.history.mark(s);
            try Freeze.commit(s, i);
            ui.status = style.print(&x.words, "{s} is only its sound now. Undo brings its devices back.", .{style.fit(x.title.text(), 40)});
        } else {
            _ = try Freeze.thaw(s, i);
            ui.status = style.print(&x.words, "{s} plays by itself again.", .{style.fit(x.title.text(), 40)});
        }
        return ui.mark(s);
    }
    if (x.job != null) return error.StillFreezing;
    const io = ui.io orelse return error.NoFolder;
    const j = try Freeze.create(io, s, i, way);
    x.title = .from(s.called(i, &room));
    x.job = j;
    x.left = false;
    x.seen = 0;
    ui.status = style.print(&x.words, "{s} is being {s}. You can play on.", .{ style.fit(x.title.text(), 40), if (way == .commit) "turned into sound" else "frozen" });
}
/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const x = &ui.ice;
    const j = x.job orelse return false;
    j.tend();
    if (!j.over()) {
        const now = j.share();
        defer x.seen = now;
        return x.seen != now;
    }
    const good = j.trouble == null and !j.stopped;
    // The song stays as it is while somebody holds something.
    if (!x.left and good and (s.looking or s.hands.writing() or s.trail.on() or ui.drag != .none or ui.typing != .none)) return false;
    x.job = null;
    defer j.destroy();
    if (x.left) return false;
    if (j.trouble) |e| {
        ui.say(e);
        return true;
    }
    if (j.stopped) {
        ui.status = style.print(&x.words, "{s} stays as it is.", .{style.fit(x.title.text(), 60)});
        return true;
    }
    const open = s.strip().module.id;
    j.insert(s) catch |e| {
        ui.say(e);
        return true;
    };
    // Whoever has gone to another track meanwhile stays there.
    if (open != j.track) for (s.strips.items, 0..) |*y, i| if (y.module.id == open) s.pick(i);
    ui.status = style.print(&x.words, "{s} {s}", .{ style.fit(x.title.text(), 40), if (j.way == .commit) "is only its sound now. Undo brings its devices back." else "is frozen. Its devices rest, and UNFREEZE brings them back." });
    ui.mark(s);
    return true;
}

/// How far it is, at the foot of the window.
pub fn brief(ui: *const Ui, buf: *[32]u8) ?[]const u8 {
    const j = current(ui) orelse return null;
    return if (j.over()) "freeze: waits" else style.print(buf, "freeze: {d} %", .{j.share() / 10});
}

pub const wide = 150;
/// In the place of the devices of a frozen track.
pub fn draw(ui: *Ui, s: *const Session, i: usize, x: i32, y: i32, h: i32) void {
    const o = Groups.below(s, i) orelse return;
    const g = &ui.screen;
    g.rect(x, y, wide - 6, h, style.panel);
    g.frame(x, y, wide - 6, h, style.cv);
    flake(g, x + 13, y + 13, style.cv);
    g.text(.body, x + 25, y + 6, style.bright, "Frozen");
    var n: usize = 0;
    for (s.places.items) |p| n += @intFromBool(p.owner == s.strips.items[o].module.id);
    // The track and its fader are none of them.
    n -|= 2;
    var buf: [40]u8 = undefined;
    g.text(.small, x + 10, y + 30, style.dim, style.print(&buf, "{d} {s}", .{ n, if (n == 1) "device rests" else "devices rest" }));
    ui.small(x + 10, y + 50, wide - 26, 22, "UNFREEZE", style.cv, false, .{ .ice = .freeze });
    ui.small(x + 10, y + 78, wide - 26, 22, "KEEP THE SOUND", style.audio, false, .{ .ice = .commit });
}
/// Behind the devices of any other track.
pub fn drawButton(ui: *Ui, s: *const Session, i: usize, x: i32, y: i32) void {
    if (i >= s.strips.items.len or !s.strips.items[i].sort().plays() or Groups.below(s, i) != null) return;
    const g = &ui.screen;
    if (current(ui)) |j| if (j.track == s.strips.items[i].module.id) {
        g.rect(x, y, 100, 20, style.deep);
        g.tint(x + 1, y + 1, @intCast(98 * j.share() / 1000), 18, style.cv, 110);
        g.frame(x, y, 100, 20, style.cv);
        g.center(.small, x + 50, y + 10, style.bright, if (j.over()) "WAITS" else "FREEZES", 0);
        return ui.small(x, y + 24, 100, 20, "CANCEL", style.cv, false, .{ .ice = .stop });
    };
    ui.small(x, y, 100, 20, "FREEZE", style.cv, false, .{ .ice = .freeze });
}
/// The sign of a frozen track: a small crystal.
pub fn flake(g: *Screen, x: i32, y: i32, color: u32) void {
    const at: f32 = @floatFromInt(2 * x);
    const up: f32 = @floatFromInt(2 * y);
    for (0..3) |k| {
        const turn = std.math.pi * (@as(f32, @floatFromInt(k)) / 3 + 0.5);
        const dx = 10 * @cos(turn);
        const dy = 10 * @sin(turn);
        g.line(at - dx, up - dy, at + dx, up + dy, 2, color);
    }
}
