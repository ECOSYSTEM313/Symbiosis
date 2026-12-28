//! Read-only performer display. This window owns its drawing and lyric caches.
//! It never opens a clip, moves the playhead or registers input targets.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Sung = @import("../sung.zig");
const style = @import("style.zig");

const background = 0x07080c;
const margin = 36;

/// Call on opening the window and replacing a project. A grid selection is
/// useful here, but later selections in the editor must never steal the words.
pub fn open(ui: *Ui, s: *const Session) void {
    ui.stage.deinit();
    ui.stage = .{ .pinned = gridSource(s) };
    ui.verse.reset(s.engine.alloc);
}

fn sings(slot: *const Session.Slot) bool {
    if (slot.body == .notes) for (slot.body.notes.clip.notes()) |note| {
        if (note.sung.on()) return true;
    };
    return false;
}

fn gridSource(s: *const Session) ?u32 {
    if (s.open.strip < s.strips.items.len and s.open.scene < Session.scenes) {
        if (s.at(s.open)) |clip| if (sings(clip)) return clip.id();
    }
    for (s.strips.items) |*strip| for (strip.clips) |entry| {
        if (entry) |clip| if (sings(clip)) return clip.id();
    };
    return null;
}

fn timelineSings(s: *const Session) bool {
    for (s.strips.items) |*strip| for (strip.line.items) |*b| {
        if (sings(&b.leaf.slot)) return true;
    };
    return false;
}

/// Only rebuild on edits, including undo. On songs without timed words avoid
/// expanding every MIDI block and automation curve just to discover that.
fn refresh(ui: *Ui, s: *const Session) void {
    const t = &ui.stage;
    const revision = [3]u64{ s.history.count + 1, s.history.now, 0 };
    if (std.mem.eql(u64, &revision, &t.seen)) return;
    t.seen = revision;
    if (t.all != null) t.at = 0;
    t.deinit();
    t.whole = true;
    if (timelineSings(s)) {
        t.all = Sung.gather(s.engine.alloc, s, &ui.work, true) catch null;
        if (t.all) |*all| if (all.items.len != 0) return;
        t.deinit();
    }
    if (t.pinned == null) t.pinned = gridSource(s);
    const spot = s.spotOf(t.pinned orelse return) orelse return;
    t.whole = false;
    t.all = Sung.gatherFrom(s.engine.alloc, s, &ui.work, .{ .grid = spot }) catch null;
    if (t.all) |*all| if (all.items.len == 0) t.deinit();
}

fn gridTick(s: *const Session, id: u32) ?f64 {
    const elapsed = s.passed(id) orelse return null;
    const slot = s.clipBy(id) orelse return null;
    return @mod(elapsed, @as(f64, @floatFromInt(@max(1, slot.length()))));
}

// Set-list order can differ from timeline order. An explicitly launched
// reprise wins over other rows starting at the same tick.
fn section(s: *const Session, tick: i64, queued: ?usize) ?usize {
    const set = &s.time.set;
    if (set.index(s.engine.on_stage.load(.acquire))) |i| return i;
    if (queued) |i| return i;
    var best: ?usize = null;
    for (set.all(), 0..) |*row, i| {
        if (row.at <= tick and (best == null or row.at > set.rows[best.?].at)) best = i;
    }
    return best;
}

/// A complete cue (96 bytes) fits in two rows even on the smallest screen.
fn cueLines(text: []const u8, width: i32) [2][]const u8 {
    const room: usize = @intCast(@divTrunc(width, 16));
    const first = style.fit(text, room);
    if (first.len == text.len) return .{ first, "" };
    if (std.mem.findScalarLast(u8, first, ' ')) |i| {
        const rest = text[i + 1 ..];
        if (i != 0 and style.fit(rest, room).len == rest.len) return .{ text[0..i], rest };
    }
    return .{ first, text[first.len..] };
}

fn plain(ui: *Ui, s: *const Session, area: style.Area) void {
    // The editor's normal follow operation keeps an undo stack. This
    // display needs only the current page and the most recent text.
    const script = &ui.verse.script;
    const text = s.lyrics.text.items;
    if (!std.mem.eql(u8, script.text.items, text)) script.open(s.engine.alloc, text) catch return;
    Ui.Stage.drawText(ui, s, area);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    if (!g.ensure()) return;
    ui.count = 0;
    ui.window = null;
    g.rect(0, 0, g.w, g.h, background);
    refresh(ui, s);
    const t = &ui.stage;
    const rows = s.time.set.all();
    const queued = s.time.set.index(s.engine.queued_section.load(.acquire));
    const tick = @max(0, Timeline.place(s));
    const current = section(s, tick, queued);
    const row = if (current) |i| &rows[i] else null;
    const start = if (queued != null and queued == current and s.engine.place() == null) rows[queued.?].at else tick;
    const b = s.time.meters.at(start);
    const meter = Timeline.Meter.choices[b.meter];
    const count = s.engine.click.left.load(.monotonic);
    const live = s.engine.playing.load(.monotonic);
    const backup = s.engine.backup.load(.acquire) != 0;
    const color: u32 = if (backup or count > 0) style.cv else if (live) style.teal else style.dim;
    const width = g.w - 2 * margin;
    const center = @divTrunc(g.w, 2);
    var buf: [320]u8 = undefined;

    const state = if (backup) "BACKUP MIX" else if (count > 0) style.print(&buf, "COUNT IN  {d}", .{@divFloor(count + b.unit() - 1, b.unit())}) else if (live) "PLAYING" else "READY";
    g.spaced(.value, margin, 25, color, state, 2);
    const speed = if (live) s.engine.speed() else s.engine.course().at(@floatFromInt(start));
    g.text(.value, g.w - margin - 282, 25, style.bright, style.print(&buf, "{d:.1} BPM    {d}/{d}    BAR {d}.{d}", .{ speed, meter.beats, meter.unit, b.number + 1, b.beat(start) + 1 }));

    var title: []const u8 = if (t.all) |*all| all.name else "Symbiosis";
    if (row) |c| {
        title = if (c.title.len == 0) "Untitled section" else c.title.text();
        g.text(.stage, g.w - margin - 128, 56, style.teal, style.fit(c.key.text(), 8));
    } else if (t.whole) {
        for (s.time.marks.items) |*mark| {
            if (mark.at > tick) break;
            if (mark.name.len > 0) title = mark.name.text();
        }
    }
    g.text(.stage, margin, 56, style.bright, style.fit(title, @intCast(@divTrunc(width - 148, 16))));
    g.rect(margin, 111, width, 3, style.edge);
    if (row) |c| {
        const span = Ui.Show.end(s, c.at) - c.at;
        if (span > 0) g.rect(margin, 111, @intCast(@divFloor(std.math.clamp(start - c.at, 0, span) * width, span)), 3, color);
    }

    const cue = cueLines(if (row) |c| c.cue.text() else "", width);
    const has_cue = cue[0].len != 0;
    const extra: i32 = if (cue[1].len != 0) 40 else 0;
    const lyrics = t.all != null or s.lyrics.on();
    const footer = g.h - @as(i32, if (has_cue and lyrics) 112 + extra else 64);
    const area = style.Area{ .x = margin, .y = 120, .w = width, .h = footer - 126 };
    g.within(area.x, area.y, area.w, area.h);
    if (t.all != null) {
        const now: ?f64 = if (t.whole) s.engine.place() orelse @floatFromInt(start) else gridTick(s, t.pinned.?);
        Ui.Stage.drawSong(ui, now, area);
    } else if (s.lyrics.on()) {
        plain(ui, s, area);
    } else if (!has_cue) {
        g.center(.stage, center, area.y + @divTrunc(area.h, 2), style.dim, "Waiting for lyrics or a cue", 0);
    }
    g.whole();
    g.rect(margin, footer, width, 1, style.edge);
    if (has_cue) {
        const y = if (lyrics) footer + 34 else area.y + @divTrunc(area.h - extra, 2);
        g.center(.stage, center, y, style.cv, cue[0], 0);
        if (extra > 0) g.center(.stage, center, y + extra, style.cv, cue[1], 0);
    }
    const pending = queued != null and queued != current;
    const next = if (pending) queued.? else if (current) |i| i + 1 else 0;
    if (next < rows.len) {
        const name = if (rows[next].title.len == 0) "Untitled section" else rows[next].title.text();
        g.center(.value, center, g.h - 32, if (pending) style.cv else style.dim, style.fit(style.print(&buf, "{s}    {d:0>2}    {s}", .{ if (pending) "QUEUED" else "NEXT", next + 1, name }), @intCast(@divTrunc(width, 8))), 0);
    } else if (row != null) {
        g.center(.value, center, g.h - 32, style.dim, "END OF SET", 1);
    } else {
        const source = if (t.all == null) "STAGE" else if (t.whole) "TIMELINE" else "CLIP";
        g.center(.value, center, g.h - 32, style.dim, source, 2);
    }
}
