//! Starling on the screen: it hears the notes in the open sound clip and puts them on
//! a track of their own. How that is done is in `app/starling.zig`.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recorder = @import("../recorder.zig");
const Ear = @import("../starling.zig");
const Tape = @import("../../rack/module.zig").Tape;
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const grid = @import("grid.zig");
const Birds = @This();

/// What to listen for, more or less of what was heard, the wheel, and the end of it.
pub const Press = enum {
    melody,
    bass,
    chords,
    hits,
    cl1,
    cl1_pitch,
    cl1_voice,
    fewer,
    more,
    bends,
    stop,
    fn way(p: Press) ?Ear.Way {
        return switch (p) {
            .melody, .cl1_pitch, .cl1_voice => .melody,
            .bass => .bass,
            .chords => .chords,
            .hits => .hits,
            else => null,
        };
    }
};
/// Under way, and what was heard last.
job: ?*Ear = null,
last: ?*Ear = null,
cl1: bool = false,
/// Another project is open by now.
left: bool = false,
title: Label = .{},
words: [200]u8 = undefined,
seen: u32 = 0,
/// Sounds that are still to be heard, one after the other: the streams of a sound
/// that was taken apart. Their notes go to muted tracks.
queue: [4]Next = undefined,
waiting: u8 = 0,
/// Whether the job under way is one of them, and how many of them have notes.
queued: bool = false,
written: u8 = 0,
pub const Next = struct { clip: u32, way: Ear.Way };

pub fn deinit(x: *Birds) void {
    if (x.job) |j| j.destroy();
    if (x.last) |j| j.destroy();
    x.* = .{};
}
/// Another project comes.
pub fn part(ui: *Ui) void {
    const x = &ui.birds;
    if (x.last) |j| j.destroy();
    x.last = null;
    x.waiting = 0;
    x.written = 0;
    const j = x.job orelse return;
    j.watch.enough.store(true, .monotonic);
    x.left = true;
}
pub fn press(ui: *Ui, s: *Session, what: Press) void {
    const x = &ui.birds;
    if (what == .cl1) {
        x.cl1 = !x.cl1;
        ui.status = if (x.cl1) "CL1 preview · Pitch for a solo instrument, Voice for a solo singer. Both create MIDI." else "Starling · Choose melody, bass, chords or drums.";
        return;
    }
    if (what.way()) |way| return ui.say(begin(ui, s, way, switch (what) {
        .cl1_pitch => .cl1_pitch,
        .cl1_voice => .cl1_voice,
        else => .starling,
    }));
    if (what == .stop) {
        x.waiting = 0;
        if (x.job) |j| j.watch.enough.store(true, .monotonic);
        return;
    }
    const j = x.last orelse return;
    const by: f32 = switch (what) {
        .fewer => -0.1,
        .more => 0.1,
        else => 0,
    };
    j.again(s, j.sense + by, if (what == .bends) !j.bends else j.bends) catch |e| return ui.say(e);
    x.tell(ui, s, j);
}
fn begin(ui: *Ui, s: *Session, way: Ear.Way, method: Ear.Method) !void {
    const x = &ui.birds;
    if (x.job != null) return error.StillListening;
    // What comes out of it goes into the song, and this is not the song.
    if (s.looking) return error.EarlierVersion;
    const j = try Ear.create(s, if (s.opened()) |c| c.id() else null, way);
    errdefer j.destroy();
    j.method = method;
    j.bends = method != .starling;
    var buf: [32]u8 = undefined;
    x.title = .from(grid.clipName(s.clipBy(j.clip).?, &buf));
    try j.start();
    x.job = j;
    x.queued = false;
    x.left = false;
    x.seen = 0;
    ui.status = style.print(&x.words, "{s} listens to {s}.", .{ if (method == .starling) "STARLING" else j.trackName(), style.fit(x.title.text(), 40) });
}
/// Hears these as soon as it has time, in this order.
pub fn later(ui: *Ui, all: []const Next) void {
    const x = &ui.birds;
    for (all) |n| if (x.waiting < x.queue.len) {
        x.queue[x.waiting] = n;
        x.waiting += 1;
    };
}
/// The next one that is still there. One that is gone, was taken back meanwhile.
fn take(ui: *Ui, s: *Session) bool {
    const x = &ui.birds;
    while (x.waiting > 0) {
        const n = x.queue[0];
        x.waiting -= 1;
        std.mem.copyForwards(Next, x.queue[0..x.waiting], x.queue[1..][0..x.waiting]);
        const j = Ear.create(s, n.clip, n.way) catch |e| {
            if (e == error.NoSoundToHear or e == error.NothingHeard) continue;
            x.waiting = 0;
            ui.say(e);
            return true;
        };
        j.muted = true;
        var buf: [32]u8 = undefined;
        x.title = .from(grid.clipName(s.clipBy(j.clip).?, &buf));
        j.start() catch |e| {
            j.destroy();
            x.waiting = 0;
            ui.say(e);
            return true;
        };
        x.job = j;
        x.queued = true;
        x.left = false;
        x.seen = 0;
        ui.status = style.print(&x.words, "STARLING writes down the notes of the {s}.", .{said(n.way)});
        return true;
    }
    if (x.written > 0) {
        ui.status = "The notes are on muted tracks beside their sounds. Unmute one to hear it.";
        x.written = 0;
        return true;
    }
    return false;
}
fn said(way: Ear.Way) []const u8 {
    return switch (way) {
        .melody => "voice",
        .bass => "bass",
        .chords => "rest",
        .hits => "drums",
    };
}
/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const x = &ui.birds;
    const j = x.job orelse return take(ui, s);
    if (!j.over()) {
        const now = j.share();
        defer x.seen = now;
        return x.seen != now;
    }
    // A late cancel still takes precedence while the UI is waiting to insert.
    if (j.watch.enough.load(.monotonic)) j.trouble = error.Enough;
    // The song stays as it is while somebody holds something.
    if (!x.left and j.trouble == null and (s.looking or s.hands.writing() or ui.drag != .none or ui.typing == .track or ui.typing == .clip or Recorder.runOf(s, j.clip) != null)) return false;
    x.job = null;
    if (x.left or j.trouble != null) {
        defer j.destroy();
        if (x.left) return false;
        // A stream without notes is no trouble.
        if (x.queued and j.trouble.? == error.NoNotes) return true;
        if (j.trouble.? == error.Enough) ui.status = "Nobody listens any more." else ui.say(j.trouble.?);
        return true;
    }
    j.insert(s) catch |e| {
        j.destroy();
        if (x.queued and e == error.NoNotes) return true;
        x.waiting = 0;
        ui.say(e);
        return true;
    };
    if (x.last) |old| old.destroy();
    x.last = j;
    if (x.queued) x.written += 1 else x.tell(ui, s, j);
    ui.mark(s);
    return true;
}
fn tell(x: *Birds, ui: *Ui, s: *const Session, j: *const Ear) void {
    const n = s.clipBy(j.made).?.body.notes.clip.count;
    const spot = s.spotOf(j.made);
    var buf: [48]u8 = undefined;
    const after = if (spot) |k| if (s.strips.items[k.strip].launched != k.scene) style.print(&buf, " Launch scene {d} to hear both.", .{k.scene + 1}) else "" else "";
    ui.status = style.print(&x.words, "{d} {s} of {s} on the track {s}.{s}", .{ n, if (n == 1) "note" else "notes", style.fit(x.title.text(), 30), j.trackName(), after });
}

/// Below what takes a sound apart. Fewer, more and the wheel are beside the heading,
/// so they need the room for it.
pub fn draw(ui: *Ui, s: *const Session, c: *const Tape.Clip, x: i32, y: i32, heading: bool) void {
    const g = &ui.screen;
    const b = &ui.birds;
    const mine = if (b.job) |j| !b.left and j.clip == c.id else false;
    var buf: [64]u8 = undefined;
    if (mine) {
        const j = b.job.?;
        if (heading) g.text(.small, x, y, style.dim, if (j.method == .starling) "STARLING listens" else j.trackName());
        g.rect(x, y + 14, 132, 20, style.deep);
        g.tint(x + 1, y + 15, @intCast(130 * j.share() / 1000), 18, style.teal, 110);
        g.frame(x, y + 14, 132, 20, style.teal);
        ui.small(x + 134, y + 14, 66, 20, "CANCEL", style.teal, false, .{ .bird_job = .stop });
        return;
    }
    const heard: ?*const Ear = if (b.last) |j| if (j.clip == c.id and j.state(s) != .gone) j else null else null;
    if (!heading) {} else if (heard) |j| {
        const n = s.clipBy(j.made).?.body.notes.clip.count;
        g.text(.small, x, y, style.dim, style.print(&buf, "Heard {d} {s}", .{ n, if (n == 1) "note" else "notes" }));
        const there = j.state(s) == .there;
        const color: u32 = if (there) style.teal else style.off;
        if (j.method == .starling) {
            ui.small(x + 90, y - 5, 36, 16, "FEWER", color, false, .{ .bird_job = .fewer });
            ui.small(x + 129, y - 5, 32, 16, "MORE", color, false, .{ .bird_job = .more });
        }
        if (j.way == .melody or j.way == .bass) ui.small(x + 164, y - 5, 36, 16, "BENDS", color, j.bends, .{ .bird_job = .bends });
    } else g.text(.small, x, y, style.dim, if (b.cl1) "CL1 PREVIEW · SOLO AUDIO TO MIDI" else "STARLING · AUDIO TO MIDI");
    const color: u32 = if (b.job == null) style.teal else style.off;
    if (b.cl1) {
        ui.small(x, y + 14, 64, 20, "CL1 PITCH", color, false, .{ .bird_job = .cl1_pitch });
        ui.small(x + 68, y + 14, 64, 20, "CL1 VOICE", color, false, .{ .bird_job = .cl1_voice });
        ui.small(x + 136, y + 14, 64, 20, "STARLING", style.dim, false, .{ .bird_job = .cl1 });
    } else {
        ui.small(x, y + 14, 42, 20, "MELODY", color, false, .{ .bird_job = .melody });
        ui.small(x + 46, y + 14, 32, 20, "BASS", color, false, .{ .bird_job = .bass });
        ui.small(x + 82, y + 14, 42, 20, "CHORDS", color, false, .{ .bird_job = .chords });
        ui.small(x + 128, y + 14, 36, 20, "DRUMS", color, false, .{ .bird_job = .hits });
        ui.small(x + 168, y + 14, 32, 20, "CL1", style.audio, false, .{ .bird_job = .cl1 });
    }
}
