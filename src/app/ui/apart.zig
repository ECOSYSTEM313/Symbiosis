//! Watershed on the screen: it takes the open sound clip apart, says how far that
//! is, and puts what came out of it into the song. How the work is done is in
//! `app/apart.zig`.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recorder = @import("../recorder.zig");
const Apart = @import("../apart.zig");
const Label = @import("../../rack/label.zig");
const Tape = @import("../../rack/module.zig").Tape;
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const grid = @import("grid.zig");
const Timeline = Session.Timeline;
const Streams = @This();
pub const Want = Apart.Want;
/// What tracks can be for: the same that comes out of it.
pub const roles = Apart.order;
pub fn nameOf(role: Session.Stem) []const u8 {
    return Apart.names.get(role);
}

/// What somebody asks for: the open clip in one of three ways, the end of that, or
/// to see the clip that it is about.
pub const Press = enum { all, voice, drums, stop, show, notes };

/// Under way, or done and waiting for a good moment.
job: ?*Apart = null,
/// Another project is open by now, so nobody needs it any more.
left: bool = false,
/// Whether Starling writes down the notes of the streams afterwards.
notes: bool = true,
/// The folder of the network that somebody has chosen, and the usual one. Both
/// belong to the window.
chosen: []const u8 = "",
/// The one that came with the program, if it did.
bundled: []const u8 = "",
usual: []const u8 = "",
network: Apart.Network = .{ .folder = "" },
/// The clip that waits until somebody has said where the network is.
next: ?struct { clip: u32, want: Want } = null,
/// What the clip was called when this began, and what is said about it.
title: Label = .{},
words: [240]u8 = undefined,
/// What was drawn last, and whether somebody knows what it waits for.
seen: u32 = 0,
told: bool = false,

/// Before the session goes. What is under way ends, and nothing comes of it.
pub fn deinit(x: *Streams) void {
    if (x.job) |j| j.destroy();
    x.* = .{};
}
/// Another project comes. The work ends as soon as it can, and nobody waits for
/// that.
pub fn part(ui: *Ui, s: *Session) void {
    const x = &ui.streams;
    x.next = null;
    s.parting = null;
    const j = x.job orelse return;
    j.stop();
    x.left = true;
}
/// The one that is about this song.
fn current(ui: *const Ui) ?*Apart {
    return if (ui.streams.left) null else ui.streams.job;
}

pub fn press(ui: *Ui, s: *Session, what: Press) void {
    const x = &ui.streams;
    switch (what) {
        .all, .voice, .drums => {
            const want: Want = switch (what) {
                .all => .all,
                .voice => .voice,
                .drums => .drums,
                else => unreachable,
            };
            const open = if (s.opened()) |c| c.id() else null;
            const j = x.job orelse return ui.say(begin(ui, s, open, want));
            const mine = open == j.clip;
            // Once more ends it.
            if (mine and j.want == want and !x.left) return j.stop();
            ui.status = if (x.left) "The last project is still ending something. Try again in a moment." else style.print(&x.words, "One clip at a time. {s} is still being taken apart.", .{style.fit(x.title.text(), 30)});
        },
        .stop => if (x.job) |j| j.stop(),
        .notes => {
            x.notes = !x.notes;
            ui.status = if (x.notes) "Each stream also gets its notes, on a muted track of their own." else "Only the sounds are taken apart.";
        },
        .show => if (current(ui)) |j| if (s.clipBy(j.clip) != null) {
            if (ui.navigationBlocked()) return;
            ui.master = false;
            ui.focus = .clip;
            ui.low = true;
            ui.tab = .clip;
            const spot = s.spotOf(j.clip);
            const page: Ui.View = if (spot != null) .grid else .timeline;
            if (ui.view != .rack) ui.visit(s, page) else ui.page = page;
            if (spot) |k| s.show(k) else Timeline.show(s, j.clip) catch |e| return ui.say(e);
            if (ui.view == .grid) grid.reveal(ui, s);
            if (ui.view == .timeline) Ui.Timeline.lookAt(ui, s, j.clip);
        },
    }
}
fn begin(ui: *Ui, s: *Session, clip: ?u32, want: Want) !void {
    const x = &ui.streams;
    const io = ui.io orelse return error.NoNetwork;
    // What comes out of it goes into the song, and this is not the song.
    if (s.looking) return error.EarlierVersion;
    // CL1 has a pinned, embedded model and needs no Core ML installation.
    const here = if (want == .drums) true else for ([_][]const u8{ x.chosen, x.bundled, x.usual }) |folder| {
        x.network.folder = folder;
        if (try x.network.here(io, folder)) break true;
    } else false;
    // Whether the clip can be taken apart at all comes first.
    const j = try Apart.create(io, s, clip, want, x.network);
    errdefer j.destroy();
    if (!here) {
        x.next = .{ .clip = j.clip, .want = want };
        ui.wants = .network;
        return j.destroy();
    }
    try j.start();
    var buf: [32]u8 = undefined;
    x.title = .from(grid.clipName(s.clipBy(j.clip).?, &buf));
    x.job = j;
    x.left = false;
    x.told = false;
    x.seen = 0;
    s.parting = want;
    ui.status = if (want == .drums) "CL1 is separating drums and the remainder on this Mac." else style.print(&x.words, "{s} is being taken apart. You can play on.", .{style.fit(x.title.text(), 40)});
}
/// Somebody has said where the network is, and the clip that waited for it is
/// taken apart.
pub fn proceed(ui: *Ui, s: *Session) void {
    const n = ui.streams.next orelse return;
    ui.streams.next = null;
    if (s.clipBy(n.clip) != null) ui.say(begin(ui, s, n.clip, n.want));
}

/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const x = &ui.streams;
    const j = x.job orelse return false;
    if (!j.over()) {
        const now = j.share();
        defer x.seen = now;
        return x.seen != now;
    }
    if (!x.left and !j.stopped() and j.trouble == null and busy(ui, s, j)) {
        defer x.told = true;
        if (!x.told and s.looking) ui.status = style.print(&x.words, "What was in {s} is ready. It comes as soon as the song is back.", .{style.fit(x.title.text(), 30)});
        return !x.told;
    }
    x.job = null;
    defer j.destroy();
    if (x.left) return false;
    s.parting = null;
    if (j.trouble) |e| {
        if (e == error.OneStream) ui.status = lonely(j) else ui.say(e);
        return true;
    }
    if (j.stopped()) {
        ui.status = style.print(&x.words, "{s} stays as it is.", .{style.fit(x.title.text(), 60)});
        return true;
    }
    j.insert(s) catch |e| {
        ui.say(e);
        return true;
    };
    ui.status = x.tell(s, j);
    if (x.notes) listen(ui, j);
    reveal(ui, s, j);
    ui.mark(s);
    return true;
}
/// Has the notes of each stream written down.
fn listen(ui: *Ui, j: *const Apart) void {
    var all: [Apart.order.len]Ui.Birds.Next = undefined;
    var n: usize = 0;
    for ([_]Session.Stem{ .drums, .bass, .rest, .voice }) |stream| if (j.made.get(stream)) |clip| {
        all[n] = .{ .clip = clip, .way = switch (stream) {
            .voice => .melody,
            .bass => .bass,
            .drums => .hits,
            .rest => .chords,
        } };
        n += 1;
    };
    Ui.Birds.later(ui, all[0..n]);
}
/// The song stays as it is while somebody holds something, gives a name, writes
/// automation, records into this clip or looks at an earlier version.
fn busy(ui: *const Ui, s: *const Session, j: *const Apart) bool {
    return s.looking or s.hands.writing() or ui.drag != .none or ui.typing == .track or ui.typing == .clip or Recorder.runOf(s, j.clip) != null;
}
/// Who has the new tracks in sight already need not look for them.
fn reveal(ui: *Ui, s: *const Session, j: *const Apart) void {
    if (ui.master) return;
    if (ui.view == .timeline and s.time.open == j.clip) {
        const own = s.open.strip;
        const b = Timeline.at(s, Timeline.find(s, j.clip).?);
        for (0..s.strips.items.len) |i| if (s.leads(i) == Session.bit(own)) Ui.Timeline.reveal(ui, s, i, b.at, b.end());
        return Ui.Timeline.reveal(ui, s, own, b.at, b.end());
    }
    if (ui.view != .grid) return;
    const spot = s.spotOf(j.clip) orelse return;
    if (!std.meta.eql(spot, s.open)) return;
    var last = spot.strip;
    for (0..s.strips.items.len) |i| if (s.leads(i) == Session.bit(spot.strip)) {
        last = i;
    };
    const area = grid.shape(ui).area;
    const right = grid.left(ui, s, last) + grid.step;
    if (right > area.x + area.w) grid.scroll(ui, s, right - area.x - area.w, 0);
    // The clip itself matters more.
    grid.reveal(ui, s);
}

/// "Voice, drums and rest", or "no voice and no bass".
fn list(buf: *[80]u8, all: []const []const u8) []const u8 {
    var n: usize = 0;
    for (all, 0..) |name, i| {
        const between = if (i == 0) "" else if (i + 1 == all.len) " and " else ", ";
        n += style.print(buf[n..], "{s}{s}", .{ between, name }).len;
    }
    return buf[0..n];
}
/// What has come of it.
fn tell(x: *Streams, s: *const Session, j: *const Apart) []const u8 {
    var there: [Apart.order.len][]const u8 = undefined;
    var missing: [Apart.order.len][]const u8 = undefined;
    var n: usize = 0;
    var m: usize = 0;
    for (Apart.order) |stream| if (j.parts.get(stream) != null) {
        there[n] = if (n == 0) Apart.names.get(stream) else @tagName(stream);
        n += 1;
    } else if (j.want == .all) {
        missing[m] = switch (stream) {
            .voice => "no voice",
            .drums => "no drums",
            .bass => "no bass",
            .rest => "nothing else",
        };
        m += 1;
    };
    var buf: [80]u8 = undefined;
    var more: [80]u8 = undefined;
    var end: [100]u8 = undefined;
    const spot = s.spotOf(j.clip);
    const waits = if (spot) |k| s.strips.items[k.strip].launched != k.scene else false;
    const after = if (m > 0) style.print(&end, ". It has {s}.", .{list(&more, missing[0..m])}) else if (waits) style.print(&end, ". Launch scene {d} to hear them together.", .{spot.?.scene + 1}) else ", and go through the old one.";
    return style.print(&x.words, "{s} of {s} have tracks of their own now{s}", .{ list(&buf, there[0..n]), style.fit(x.title.text(), 24), after });
}
/// There was only one stream in it.
fn lonely(j: *const Apart) []const u8 {
    return switch (j.lone) {
        .voice => "This clip has nothing but a voice, so it stays as it is.",
        .drums => "This clip has nothing but drums, so it stays as it is.",
        .bass => "This clip has nothing but a bass, so it stays as it is.",
        .rest => if (j.want == .voice) "This clip has no voice, so it stays as it is." else "This clip has no voice, no drums and no bass, so it stays as it is.",
    };
}

/// How far it is with a clip, in thousandths. Null for all others.
pub fn shareOf(ui: *const Ui, clip: u32) ?u32 {
    const j = current(ui) orelse return null;
    return if (j.clip == clip) j.share() else null;
}
fn state(j: *const Apart, buf: []u8) []const u8 {
    if (j.stopped()) return "ends";
    if (j.over()) return "waits";
    const n = j.share();
    return if (n == 0) "begins" else if (n >= 1000) "writes" else style.print(buf, "{d} %", .{n / 10});
}
/// The same at the foot of the window. Null if there is nothing to say.
pub fn brief(ui: *const Ui, buf: *[32]u8) ?[]const u8 {
    const j = current(ui) orelse return null;
    var more: [8]u8 = undefined;
    return style.print(buf, "apart: {s}", .{state(j, &more)});
}

const wide = 130;
const narrow = 66;
/// Below the knobs of a sound clip.
pub fn draw(ui: *Ui, c: *const Tape.Clip, x: i32, y: i32, heading: bool) void {
    const g = &ui.screen;
    const j = current(ui);
    const mine = j != null and j.?.clip == c.id;
    if (heading) g.text(.small, x, y, style.dim, if (!mine) "SPLIT AUDIO" else if (j.?.want == .drums) "CL1 · DRUMS + REST" else "WATERSHED takes it apart");
    if (heading and !mine) ui.small(x + 150, y - 5, 50, 16, "+ NOTES", style.audio, ui.streams.notes, .{ .apart = .notes });
    if (!mine) {
        const color: u32 = if (j == null) style.audio else style.off;
        ui.small(x, y + 14, 54, 20, "4 STEMS", color, false, .{ .apart = .all });
        ui.small(x + 58, y + 14, 68, 20, "VOICE+REST", color, false, .{ .apart = .voice });
        ui.small(x + 130, y + 14, 70, 20, "CL1 DRUMS", color, false, .{ .apart = .drums });
        return;
    }
    var buf: [8]u8 = undefined;
    var upper: [8]u8 = undefined;
    g.rect(x, y + 14, wide, 20, style.deep);
    g.tint(x + 1, y + 15, @intCast((wide - 2) * j.?.share() / 1000), 18, style.audio, 110);
    g.frame(x, y + 14, wide, 20, style.audio);
    g.center(.small, x + wide / 2, y + 24, style.bright, std.ascii.upperString(&upper, state(j.?, &buf)), 0);
    ui.small(x + wide + 4, y + 14, narrow, 20, "CANCEL", style.audio, false, .{ .apart = .stop });
}
/// On a clip in the grid or on the timeline, behind its name, with a way to end it.
pub fn drawCell(ui: *Ui, a: style.Area, share: u32) void {
    const g = &ui.screen;
    g.tint(a.x, a.y, @intCast(@divTrunc(a.w * @as(i32, @intCast(share)), 1000)), a.h, style.audio, 110);
    g.rect(a.x, a.y + a.h - 2, @intCast(@divTrunc(a.w * @as(i32, @intCast(share)), 1000)), 2, style.audio);
    if (a.w < 40) return;
    g.center(.body, a.x + a.w - 9, a.y + @divTrunc(a.h, 2), style.bright, "×", 0);
    ui.hit(a.x + a.w - 18, a.y, 18, a.h, .{ .apart = .stop });
}
