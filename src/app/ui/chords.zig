//! The chords of the song and its key: one round of bars that goes on and on, under the
//! grid and under the timeline. Chords come from the scale, from what could follow or
//! stand in their place, from a list of well-known rows, by their names, or out of a
//! clip. They go back into a clip as notes, and the MIDI device Flyway follows them.
const std = @import("std");
const theory = @import("theory");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Screen = @import("../screen.zig");
const Tools = @import("tools.zig");
const Score = @import("score.zig");
const style = @import("style.zig");
const clip = @import("clip.zig");
const Midi = @import("../midi.zig");
const Area = style.Area;
const Chord = theory.Chord;
pub const Harmony = theory.Harmony;
const Key = theory.Key;
const voices = theory.voices;
const ways = theory.ways;
const State = @This();

const bar = Harmony.bar;
const beat = theory.write.beat;
const line = 24;

/// Where the next chord goes, in the round. Right behind its end is a place as well.
at: u32 = 0,
/// How far the bars are scrolled, in points, and how far the list of ideas, in rows.
from: i32 = 0,
under: i32 = 0,
turned: i32 = 0,
/// What could stand in the place of a chord, and not what could come there.
swaps: bool = false,
/// Entry, generation and arrow keys share the same rhythmic subdivision.
grid: usize = 0,
form: ways.Form = .flow,
zoom: i8 = 0,
shape: ways.Shape = .arch,
/// In quarters: how far from the key the chords go that are written.
daring: u8 = 1,
seed: u64 = 1,
/// One of the well-known rows.
row: usize = 0,
/// All of them are heard, one after the other, and this is the next one.
tour: ?struct { next: usize, due: u64, serial: u32 } = null,
tour_keys: [Harmony.most]voices.Keys = undefined,
words: [160]u8 = undefined,

const grids = [_]struct { []const u8, u32 }{
    .{ "1/1", bar },        .{ "1/2", bar / 2 },   .{ "1/4", beat },
    .{ "1/8", beat / 2 },   .{ "1/8T", beat / 3 }, .{ "1/16", beat / 4 },
    .{ "1/16T", beat / 6 }, .{ "1/32", beat / 8 },
};
pub fn gridTicks(t: *const State) u32 {
    return grids[t.grid][1];
}
fn dragTicks(t: *const State) u32 {
    return @min(beat, t.gridTicks());
}

pub const Press = union(enum) {
    sheet,
    /// The beginning of a chord.
    edge: usize,
    tail: usize,
    grid: i32,
    zoom: i32,
    page: i32,
    duplicate,
    duration: i32,
    extend: i32,
    invert: i32,
    bars,
    form,
    score,
    chip: Chord,
    tonic: i32,
    scale: i32,
    /// The key is the one that the chords are in.
    found,
    ideas,
    hear,
    notes,
    listen,
    move: i32,
    clear,
    count,
    lay,
    bass,
    long: enum { half, less, more, twice },
    shape: i32,
    daring,
    write: enum { all, gaps },
    row: i32,
    use,
};
pub const Grip = struct { index: usize, x: i32, origin: u32, width: i32, tail: bool, moved: bool = false };

pub fn reset(t: *State) void {
    t.at = 0;
    t.from = 0;
    t.under = 0;
    t.tour = null;
}
/// The chord that sounds at the cursor, wherever it has begun.
fn here(ui: *const Ui, s: *const Session) ?usize {
    return if (ui.chords.at < s.chords.long) s.chords.find(@floatFromInt(ui.chords.at)) else null;
}
// Return leaves the cursor at the empty cell following the final chord.
// A voicing or duration command should still work on the chord just entered.
fn selected(ui: *const Ui, s: *const Session) ?usize {
    if (s.chords.count > 0 and ui.chords.at == s.chords.long) return s.chords.count - 1;
    return here(ui, s);
}
/// The same, if it begins right there.
fn begins(ui: *const Ui, s: *const Session) ?usize {
    const i = here(ui, s) orelse return null;
    return if (s.chords.steps[i].at == ui.chords.at) i else null;
}
fn neighbors(ui: *const Ui, s: *const Session) [2]?Chord {
    const all = s.chords.list();
    if (all.len == 0) return .{ null, null };
    var before: ?Chord = null;
    var after: ?Chord = null;
    for (all) |x| {
        if (x.at < ui.chords.at) before = x.chord;
        if (x.at > ui.chords.at and after == null) after = x.chord;
    }
    // It goes round.
    if (before == null and all[all.len - 1].at > ui.chords.at) before = all[all.len - 1].chord;
    if (after == null and all[0].at < ui.chords.at) after = all[0].chord;
    return .{ before, after };
}

/// The next multiple of `by`.
fn whole(x: u32, by: u32) u32 {
    return (x + by - 1) / by * by;
}
/// Whoever has changed the chords ends here.
fn told(s: *Session) void {
    Session.Timeline.tell(s);
}
/// A chord at the cursor, which is heard for a moment.
fn put(ui: *Ui, s: *Session, chord: Chord) bool {
    const t = &ui.chords;
    const append = t.at == s.chords.long;
    const voicing_edit = if (begins(ui, s)) |i| s.chords.steps[i].chord.kind == chord.kind else false;
    if (!s.chords.put(t.at, chord)) {
        ui.status = "There is no room for more chords.";
        return false;
    }
    if (append) s.chords.resize(t.at + t.gridTicks());
    // An explicitly selected extension should be audible even when the
    // initial voicing was a four-part chord.
    if (!voicing_edit and chord.tones().len > 4) s.chords.voicing.count = @max(s.chords.voicing.count, @as(u8, @intCast(@min(voices.most, chord.tones().len))));
    told(s);
    listen(ui, s, chord, neighbors(ui, s)[0]);
    return true;
}
/// Visit existing off-grid chords as well as the selected grid divisions.
fn walk(ui: *Ui, s: *const Session, by: i32) void {
    const t = &ui.chords;
    const step = t.gridTicks();
    var to: u32 = if (by > 0) (t.at / step + 1) * step else if (t.at == 0) 0 else (t.at - 1) / step * step;
    for (s.chords.list()) |x| {
        if (by > 0 and x.at > t.at) to = @min(to, x.at);
        if (by < 0 and x.at < t.at) to = @max(to, x.at);
    }
    t.at = @min(to, s.chords.long);
    t.under = 0;
    reveal(ui, s);
}
pub fn reveal(ui: *Ui, s: *const Session) void {
    const t = &ui.chords;
    const f = strip(ui, s);
    const per = perBar(ui, s, f);
    const x: i32 = @intCast(@divTrunc(@as(i64, t.at) * per, bar));
    if (x < t.from) t.from = x;
    const span = @min(f.w, @max(40, @divTrunc(per * @as(i32, @intCast(t.gridTicks())), bar)));
    if (x + span > t.from + f.w) t.from = x + span - f.w;
}
fn listen(ui: *Ui, s: *Session, chord: Chord, before: ?Chord) void {
    ui.chords.tour = null;
    var how = s.chords.voicing;
    how.round = false;
    var out: [2]voices.Keys = undefined;
    const list = [2]Chord{ before orelse chord, chord };
    voices.lead(s.engine.alloc, &list, how, &out) catch return;
    ui.trial.play(s, out[1].slice(), 84);
}
/// So much has the row of chords to say while it is heard.
pub fn tick(ui: *Ui, s: *Session) bool {
    const t = &ui.chords;
    const x = &(t.tour orelse return false);
    const now = Midi.now();
    if (now < x.due) return false;
    if (x.next >= s.chords.count or ui.tab != .chords or !ui.low) {
        t.tour = null;
        return true;
    }
    const i = x.next;
    // Plan each pass once. A long sequence of thirty-seconds should not
    // run whole-song voice leading on the UI thread for every attack.
    if (x.due == 0 or x.serial != s.chords.serial) {
        var list: [Harmony.most]Chord = undefined;
        for (s.chords.list(), list[0..s.chords.count]) |a, *b| b.* = a.chord;
        voices.lead(s.engine.alloc, list[0..s.chords.count], s.chords.voicing, &t.tour_keys) catch |err| {
            t.tour = null;
            ui.say(err);
            return true;
        };
        x.serial = s.chords.serial;
    }
    const ticks: f64 = @floatFromInt(s.chords.end(i) - s.chords.steps[i].at);
    const long = ticks / beat * 60 / @max(20, s.engine.speed());
    ui.trial.hold(s, t.tour_keys[i].slice(), 80, long * 0.96);
    x.next += 1;
    x.due = @max(x.due, now -| @as(u64, @intFromFloat(0.1 * Midi.second()))) + @as(u64, @intFromFloat(long * Midi.second()));
    t.at = s.chords.steps[i].at;
    reveal(ui, s);
    return true;
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    _ = y;
    const t = &ui.chords;
    const h = &s.chords;
    ui.focus = .chords;
    if (what != .listen) t.tour = null;
    switch (what) {
        .sheet => {
            const f = strip(ui, s);
            const place = @as(i64, @max(0, x - f.x + t.from)) * bar;
            const tick_: u32 = @intCast(@min(@divTrunc(place, perBar(ui, s, f)), h.long));
            const by: u32 = if (ui.fine) @min(t.gridTicks(), beat) else t.gridTicks();
            t.at = if (tick_ == h.long) h.long else tick_ / by * by;
            t.under = 0;
            // A chord that begins within this bar is meant itself.
            if (h.find(@floatFromInt(@min(tick_, h.long -| 1)))) |i| if (tick_ < h.long) {
                t.at = @max(t.at, h.steps[i].at);
                if (!twice) listen(ui, s, h.steps[i].chord, null);
            };
            if (twice) name(ui, s, null);
        },
        .edge, .tail => |i| if (i < h.count) {
            t.at = h.steps[i].at;
            const tail = what == .tail;
            const width = perBar(ui, s, strip(ui, s));
            ui.drag = .{ .chords = .{ .index = i, .x = x, .origin = if (tail) h.end(i) else h.steps[i].at, .width = width, .tail = tail } };
        },
        .grid => |by| {
            t.grid = @intCast(@mod(@as(i32, @intCast(t.grid)) + by, @as(i32, grids.len)));
            reveal(ui, s);
        },
        .page => |by| {
            const f = strip(ui, s);
            t.from = @max(0, t.from + by * @max(1, f.w - 60));
        },
        .zoom => |by| {
            t.zoom = @intCast(std.math.clamp(@as(i32, t.zoom) + by, -2, 3));
            reveal(ui, s);
        },
        .duplicate => duplicate(ui, s),
        .duration => |by| if (selected(ui, s)) |i| {
            const step = t.dragTicks();
            const end = h.end(i);
            const dest = if (by > 0) (end / step + 1) * step else (end - 1) / step * step;
            t.at = h.steps[i].at;
            if (dest <= t.at or (i + 1 < h.count and dest >= h.end(i + 1)) or dest > Harmony.longest) {
                ui.status = "No room at this step. Choose a finer grid or move the next chord.";
                return;
            }
            h.resizeEnd(i, dest);
            told(s);
            reveal(ui, s);
        } else nothing(ui),
        .invert, .extend => |by| if (selected(ui, s)) |i| {
            t.at = h.steps[i].at;
            const c = h.steps[i].chord;
            const changed = if (what == .invert) c.inverted(by) else c.extended(by);
            _ = put(ui, s, changed);
            reveal(ui, s);
        } else nothing(ui),
        .bars => {
            // Quick lengths only grow the arrangement. Use /2 or - to trim.
            const sizes = [_]u32{ 4, 8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256 };
            for (sizes) |n| {
                if (n * bar <= h.long) continue;
                h.resize(n * bar);
                told(s);
                break;
            } else ui.status = "Use + for one more bar or /2 to shorten the progression.";
        },
        .form => t.form = @fromBackingInt(@intCast((@as(u32, @backingInt(t.form)) + 1) % std.enums.values(ways.Form).len)),
        .score => Score.showHarmony(ui, s),
        .chip => |c| if (twice) walk(ui, s, 1) else {
            _ = put(ui, s, c);
        },
        .tonic, .scale => |by| {
            var k = Score.keyOf(s);
            if (what == .tonic) k.tonic = Chord.up(k.tonic, by) else k.scale = @intCast(@mod(@as(i32, k.scale) + by, @as(i32, @intCast(theory.key.scales.len))));
            h.key = k;
            h.touched();
            told(s);
        },
        .found => {
            h.key = if (h.key == null) Score.keyOf(s) else null;
            h.touched();
            told(s);
        },
        .ideas => {
            t.swaps = !t.swaps;
            t.under = 0;
        },
        .hear => hear(ui, s),
        .notes => write(ui, s) catch |e| ui.say(e),
        .listen => if (t.tour != null) {
            t.tour = null;
            ui.trial.end(s);
        } else if (h.on()) {
            t.tour = .{ .next = begins(ui, s) orelse 0, .due = 0, .serial = h.serial };
        } else nothing(ui),
        .move => |by| {
            h.transpose(by);
            told(s);
        },
        .clear => {
            h.clear();
            h.resize(0);
            told(s);
            t.reset();
        },
        .count => {
            h.voicing.count = if (h.voicing.count >= voices.most) 2 else h.voicing.count + 1;
            if (h.voicing.count == 2) h.voicing.bass = false;
        },
        .lay => s.chords.voicing.lay = @fromBackingInt(@intCast((@as(u32, @backingInt(s.chords.voicing.lay)) + 1) % 3)),
        .bass => s.chords.voicing.bass = !s.chords.voicing.bass,
        .long => |how| {
            const n = whole(h.long, bar) / bar;
            switch (how) {
                .half => h.resize(@max(1, n / 2) * bar),
                .less => h.resize(@max(1, n -| 1) * bar),
                .more => h.resize((n + 1) * bar),
                .twice => if (h.long == 0) h.resize(bar) else if (!h.double()) {
                    ui.status = "There is no room for more chords.";
                },
            }
            t.at = @min(t.at, h.long);
            told(s);
        },
        .shape => |by| t.shape = @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(t.shape)) + by, @as(i32, std.enums.values(ways.Shape).len)))),
        .daring => t.daring = (t.daring + 1) % 5,
        .write => |how| invent(ui, s, how == .gaps),
        .row => |by| nextRow(t, Score.keyOf(s).dark(), by),
        .use => use(ui, s),
    }
    if (what == .count or what == .lay or what == .bass) {
        h.touched();
        told(s);
        if (selected(ui, s)) |i| listen(ui, s, h.steps[i].chord, null);
    }
}
pub fn duplicate(ui: *Ui, s: *Session) void {
    const i = selected(ui, s) orelse return nothing(ui);
    const h = &s.chords;
    if (!h.duplicate(i)) {
        ui.status = "No room to duplicate this chord. The progression is unchanged.";
        return;
    }
    ui.chords.tour = null;
    ui.chords.at = h.steps[i + 1].at;
    told(s);
    reveal(ui, s);
    listen(ui, s, h.steps[i + 1].chord, h.steps[i].chord);
}
fn nothing(ui: *Ui) void {
    ui.status = "There are no chords yet. Choose one below, or type a name such as Am7.";
}
/// Types the name of the chord at the cursor.
fn name(ui: *Ui, s: *const Session, first: ?u8) void {
    ui.typing = .chord;
    if (first) |ch| {
        ui.text = .from(&.{ch});
        return;
    }
    var buf: [Chord.longest]u8 = undefined;
    ui.text = .from(if (begins(ui, s)) |i| s.chords.steps[i].chord.text(s.chords.home, &buf) else "");
}
/// What was typed becomes a chord, and the next place comes. Nothing takes one away.
pub fn typed(ui: *Ui, s: *Session, text: []const u8) void {
    const word = std.mem.trim(u8, text, " ");
    if (word.len == 0) return erase(ui, s);
    const c = Chord.read(word) orelse {
        ui.status = style.print(&ui.chords.words, "{s} is no chord. Names go like C, F#m7, Bbmaj9 or G7/B.", .{style.fit(word, 30)});
        return;
    };
    if (put(ui, s, c)) walk(ui, s, 1);
}
pub fn erase(ui: *Ui, s: *Session) void {
    // The one that sounds at the cursor, for that is the one that is lit.
    const i = here(ui, s) orelse return;
    ui.chords.at = s.chords.steps[i].at;
    s.chords.remove(i);
    told(s);
}
/// The chords of the open clip.
fn hear(ui: *Ui, s: *Session) void {
    const c = &(s.slot() orelse {
        ui.status = "Open a MIDI clip first. Its chords come from there.";
        return;
    }).clip;
    const long: u32 = @intCast(c.length());
    var list: std.ArrayList(theory.hear.Note) = .empty;
    const alloc = s.engine.alloc;
    defer list.deinit(alloc);
    for (c.notes()) |m| if (m.lane != Track.drum_lane and m.start < long) list.append(alloc, .{ .start = m.start, .length = m.length, .pitch = m.pitch }) catch return ui.say(error.OutOfMemory);
    if (c.sequencer) for (ui.work.sequenceAt(c, 0, clip.songOrigin(s))) |m| if (m.lane != Track.drum_lane and m.tick >= 0 and m.tick < long) list.append(alloc, .{ .start = @intCast(m.tick), .length = @intCast(@max(1, m.end - m.tick)), .pitch = m.pitch }) catch return ui.say(error.OutOfMemory);
    if (list.items.len == 0) {
        ui.status = "There is nothing in this clip but drums, so it has no chords.";
        return;
    }
    var room: [Harmony.most + 1]theory.hear.Found = undefined;
    const found = theory.hear.chordsOf(alloc, list.items, long, @min(2 * beat, ui.chords.gridTicks()), s.chords.key orelse theory.hear.keyOf(list.items), &room) catch |e| return ui.say(e);
    if (found.len > Harmony.most) {
        ui.status = "More than 256 chords detected. Choose a longer STEP.";
        return;
    }
    if (s.time.front) {
        // Its bars of the song get these chords, and the others keep theirs.
        const from: u32 = @intFromFloat(@min(Score.placeOf(s), Harmony.longest - bar));
        var kept: usize = 0;
        for (s.chords.list()) |x| {
            if (x.at < from or x.at >= from + long) kept += 1;
        }
        if (kept + found.len > Harmony.most or from + long > Harmony.longest) {
            ui.status = "No room for these changes. Existing chords are unchanged.";
            return;
        }
        var i = s.chords.count;
        while (i > 0) {
            i -= 1;
            const at = s.chords.steps[i].at;
            if (at >= from and at < from + long) s.chords.remove(i);
        }
        for (found) |x| _ = s.chords.put(from + x.at, x.chord);
        s.chords.resize(@max(s.chords.long, whole(from + long, bar)));
        ui.chords.at = from;
    } else {
        var steps: [Harmony.most]theory.write.At = undefined;
        for (found, steps[0..found.len]) |x, *y| y.* = .{ .at = x.at, .chord = x.chord };
        s.chords.take(long, steps[0..found.len]);
        ui.chords.at = 0;
    }
    told(s);
    var buf: [64]u8 = undefined;
    ui.status = style.print(&ui.chords.words, "{d} chord{s} in {s}.", .{ found.len, if (found.len == 1) "" else "s", s.chords.home.text(&buf) });
    reveal(ui, s);
}
/// Plan the entire write before changing the destination. The MIDI clip's loop
/// uses sixteenths, while a note can end on any tick, including half a step.
fn write(ui: *Ui, s: *Session) !void {
    const h = &s.chords;
    if (!h.on()) return nothing(ui);
    const dest = s.slot();
    if (dest == null and (s.time.front or s.strip().sort() != .midi or s.at(s.open) != null)) {
        ui.status = "Open a MIDI clip or an empty slot on a MIDI track.";
        return;
    }
    if (s.lane() == Track.drum_lane) {
        ui.status = "Choose a pitched lane in Clip before writing chords.";
        return;
    }
    const initial: u32 = if (dest) |d| if (s.time.front or d.clip.count > 0 or d.clip.sequencer) @intCast(d.clip.length()) else 0 else 0;
    const long: u32 = if (s.time.front) initial else if (initial <= whole(h.long, Track.ticks_per_step)) h.long else initial;
    if (long > Track.Clip.max_steps * Track.ticks_per_step) {
        ui.status = "A MIDI clip holds 64 bars. Open SHEET to export the full progression.";
        return;
    }
    var room: [Harmony.most + 1]theory.write.At = undefined;
    const all = h.over(Score.placeOf(s), long, &room);
    if (all.len > Harmony.most) {
        ui.status = "More than 256 chord attacks in this clip. Use a shorter clip or export from SHEET.";
        return;
    }
    if (all.len == 0) {
        ui.status = "No chord sounds in this part of the song.";
        return;
    }
    var list: [Harmony.most]Chord = undefined;
    for (all, list[0..all.len]) |a, *b| b.* = a.chord;
    var keys: [Harmony.most]voices.Keys = undefined;
    try voices.lead(s.engine.alloc, list[0..all.len], h.voicing, keys[0..all.len]);
    const lane = s.lane();
    var needed: usize = if (dest) |d| d.clip.count else 0;
    for (all, keys[0..all.len]) |a, *k| {
        needed += k.count;
        if (dest) |d| for (k.slice()) |pitch| {
            for (d.clip.notes()) |m| if (m.start == a.at and m.pitch == pitch and m.lane == lane) {
                needed -= 1;
                break;
            };
        };
    }
    if (needed > Track.Clip.max_played) {
        ui.status = "The clip would exceed 1,024 notes. Reduce VOICES or export from SHEET. No notes changed.";
        return;
    }
    if (dest == null) {
        try s.blankClip(s.open);
        s.show(s.open);
    }
    const c = &s.slot().?.clip;
    if (!s.time.front) c.steps = @intCast(whole(long, Track.ticks_per_step) / Track.ticks_per_step);
    for (c.played[0..c.count]) |*m| m.marked = false;
    for (all, keys[0..all.len], 0..) |a, *k, i| {
        const end = if (i + 1 < all.len) all[i + 1].at else long;
        for (k.slice()) |pitch| {
            for (c.played[0..c.count]) |*m| {
                if (m.start == a.at and m.pitch == pitch and m.lane == lane) {
                    m.length = end - a.at;
                    m.marked = true;
                    break;
                }
            } else if (!c.add(.{ .start = a.at, .length = end - a.at, .lane = @intCast(lane), .pitch = pitch, .velocity = 88, .marked = true })) unreachable;
        }
    }
    c.version +%= 1;
    s.commit();
    if (sheetArea(ui, s) == null) Score.showHarmony(ui, s);
    ui.status = style.print(&ui.chords.words, "{d} chord{s} written. SHEET follows the progression. CLIP shows the MIDI notes.", .{ all.len, if (all.len == 1) "" else "s" });
}

/// The number of slots is explicit. Never silently regenerate a shorter
/// progression or discard hand-edited changes that fall between divisions.
fn invent(ui: *Ui, s: *Session, gaps: bool) void {
    const t = &ui.chords;
    const h = &s.chords;
    const step = t.gridTicks();
    const long = if (h.long == 0) 4 * bar else h.long;
    const n = whole(long, step) / step;
    if (n > Harmony.most) {
        ui.status = "More than 256 chord positions. Choose a longer STEP or fewer bars.";
        return;
    }
    var fixed: [Harmony.most]?Chord = @splat(null);
    var free: usize = n;
    if (gaps) for (h.list()) |x| {
        if (fixed[x.at / step] == null) free -= 1;
        fixed[x.at / step] = x.chord;
    };
    if (free == 0) {
        ui.status = "Every step has a chord. Remove one or choose a finer STEP, then FILL GAPS.";
        return;
    }
    if (gaps and h.count + free > Harmony.most) {
        ui.status = "No room for more chords. The progression is unchanged.";
        return;
    }
    t.seed +%= 1;
    var out: [Harmony.most]Chord = undefined;
    ways.arrange(Score.keyOf(s), t.shape, @as(f32, @floatFromInt(t.daring)) / 4, t.seed, t.form, fixed[0..n], out[0..n]);
    // Merge sorted changes, retaining even several hand-placed chords per cell.
    var changes: [Harmony.most]theory.write.At = undefined;
    var count: usize = 0;
    var old: usize = 0;
    for (out[0..n], fixed[0..n], 0..) |chord, existing, i| {
        if (existing != null) {
            while (old < h.count and h.steps[old].at / step == i) : (old += 1) {
                changes[count] = h.steps[old];
                count += 1;
            }
        } else {
            changes[count] = .{ .at = @intCast(i * step), .chord = chord };
            count += 1;
        }
    }
    @memcpy(h.steps[0..count], changes[0..count]);
    h.count = @intCast(count);
    h.long = long;
    h.touched();
    told(s);
    t.at = @min(t.at, h.long);
    reveal(ui, s);
}
/// The next one of the list for a key like this, for a light one goes nowhere in minor.
fn nextRow(t: *State, dark: bool, by: i32) void {
    const n: i32 = @intCast(ways.library.len);
    for (0..ways.library.len) |_| {
        t.row = @intCast(@mod(@as(i32, @intCast(t.row)) + by, n));
        if (ways.isDark(t.row) == dark) return;
    }
}
fn rowOf(t: *State, key_: Key) usize {
    if (ways.isDark(t.row) != key_.dark()) nextRow(t, key_.dark(), 1);
    return t.row;
}
/// Lays the chosen row from the cursor on over what is there.
fn use(ui: *Ui, s: *Session) void {
    const t = &ui.chords;
    const h = &s.chords;
    const k = Score.keyOf(s);
    var room: [64]ways.Step = undefined;
    const steps = ways.fromLibrary(rowOf(t, k), k.tonic, &room);
    var long: u32 = 0;
    for (steps) |x| long += x.ticks;
    var kept: usize = 0;
    for (h.list()) |x| {
        if (x.at < t.at or x.at >= t.at + long) kept += 1;
    }
    if (kept + steps.len > Harmony.most or t.at + long > Harmony.longest) {
        ui.status = "No room for this row. Existing chords are unchanged.";
        return;
    }
    var i = h.count;
    while (i > 0) {
        i -= 1;
        if (h.steps[i].at >= t.at and h.steps[i].at < t.at + long) h.remove(i);
    }
    // Before there were chords, the row decides how long the round is.
    const before = if (h.count == 0) 0 else h.long;
    var at = t.at;
    for (steps) |x| {
        if (!h.put(at, x.chord)) unreachable;
        at += x.ticks;
    }
    h.resize(@max(before, whole(at, bar)));
    told(s);
    reveal(ui, s);
}

pub fn move(ui: *Ui, s: *Session, x: i32) void {
    const g = &ui.drag.chords;
    if (!g.moved and @abs(x - g.x) < 3) return;
    g.moved = true;
    const h = &s.chords;
    if (g.index >= h.count or g.width <= 0) return;
    const by: i64 = ui.chords.dragTicks();
    const delta = @divTrunc((@as(i64, x) - g.x) * bar, g.width);
    const to = @divFloor(g.origin + delta + @divTrunc(by, 2), by) * by;
    const j = g.index + @as(usize, @intFromBool(g.tail));
    if ((j > 0 and h.steps[j - 1].at >= g.origin) or (j < h.count and h.end(j) <= g.origin)) return;
    const low: i64 = if (j == 0) 0 else h.steps[j - 1].at + @min(by, g.origin - h.steps[j - 1].at);
    const high: i64 = if (j == h.count) Harmony.longest else h.end(j) - @min(by, h.end(j) - g.origin);
    const dest = std.math.clamp(to, low, high);
    if (g.tail) h.resizeEnd(g.index, dest) else h.shift(g.index, dest, 1);
    ui.chords.at = h.steps[g.index].at;
    told(s);
}
pub fn drop(ui: *Ui, s: *Session, g: *const Grip) void {
    if (!g.moved and g.index < s.chords.count) listen(ui, s, s.chords.steps[g.index].chord, null);
}
pub fn wheel(ui: *Ui, s: *const Session, y: i32, dx: i32, dy: i32) void {
    const f = strip(ui, s);
    if (y < f.y + f.h) {
        ui.chords.from +|= if (@abs(dx) > @abs(dy)) dx else dy;
        return;
    }
    if (sheetArea(ui, s)) |sheet| if (y >= sheet.y) return Score.wheelHarmony(ui, dx, dy);
    const t = &ui.chords;
    if (@abs(dx) > @abs(dy)) {
        t.from +|= dx;
        return;
    }
    t.turned += dy;
    const rows = @divTrunc(t.turned, line);
    t.turned -= rows * line;
    t.under += rows;
}
/// The keys, while the chords have them. False for those that are not theirs.
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    if (ui.tab != .chords or !ui.low) return false;
    ui.chords.tour = null;
    switch (ch) {
        'a'...'g', 'A'...'G' => name(ui, s, std.ascii.toUpper(@intCast(ch))),
        '1'...'7' => {
            const step = ch - '1';
            const k = Score.keyOf(s);
            const three = ways.onStep(k, step, 3) orelse return true;
            const now = if (begins(ui, s)) |i| s.chords.steps[i].chord else null;
            _ = put(ui, s, if (now != null and now.?.same(three)) ways.onStep(k, step, 4) orelse three else three);
        },
        '[', ']' => press(ui, s, .{ .duration = if (ch == '[') -1 else 1 }, 0, 0, false),
        'i', 'I' => press(ui, s, .{ .invert = if (mods.shift) -1 else 1 }, 0, 0, false),
        'l', 'L' => press(ui, s, .listen, 0, 0, false),
        0x7f, 0xf728 => erase(ui, s),
        0xf702, 0xf703 => walk(ui, s, if (ch == 0xf702) -1 else 1),
        0xf700, 0xf701 => if (here(ui, s)) |i| {
            const by: i32 = (if (ch == 0xf700) @as(i32, 1) else -1) * @as(i32, if (mods.shift) 7 else 1);
            const c = s.chords.steps[i].chord.moved(by);
            s.chords.set(i, c);
            told(s);
            listen(ui, s, c, null);
        },
        0xf729 => {
            ui.chords.at = 0;
            reveal(ui, s);
        },
        0xf72b => {
            ui.chords.at = s.chords.long;
            reveal(ui, s);
        },
        else => return false,
    }
    return true;
}

// The picture.
/// What a chord does in the song, as a color.
pub fn colorOf(c: Chord, k: Key) u32 {
    return switch (c.role(k)) {
        .home => style.teal,
        .away => style.audio,
        .back => style.lanes[1],
        .leads => style.cv,
        .borrowed => style.lanes[2],
        .foreign => 0xff8fd8,
    };
}
fn equip(b: *Tools, ui: *const Ui, s: *const Session) void {
    const t = &ui.chords;
    const h = &s.chords;
    const k = Score.keyOf(s);
    var buf: [4]u8 = undefined;
    b.add(.{ .group = .clip, .least = 30, .label = "←", .action = .{ .chords = .{ .tonic = -1 } } });
    b.add(.{ .group = .clip, .least = 30, .label = b.print("{s}", .{k.name().text(&buf)}), .color = style.bright, .sort = .words });
    b.add(.{ .group = .clip, .least = 30, .label = "→", .action = .{ .chords = .{ .tonic = 1 } } });
    b.add(.{ .group = .clip, .least = 30, .label = "←", .action = .{ .chords = .{ .scale = -1 } }, .apart = true });
    b.add(.{ .group = .clip, .least = 104, .label = theory.key.scales[k.scale].name, .color = style.bright, .sort = .words });
    b.add(.{ .group = .clip, .least = 30, .label = "→", .action = .{ .chords = .{ .scale = 1 } } });
    b.add(.{ .group = .clip, .least = 62, .label = "FOUND", .color = style.teal, .lit = h.key == null, .action = .{ .chords = .found } });
    b.add(.{ .group = .tools, .least = 74, .label = if (t.tour != null) "■ LISTEN" else "▶ LISTEN", .color = style.teal, .lit = t.tour != null, .action = .{ .chords = .listen } });
    b.add(.{ .group = .tools, .least = 90, .label = "FROM CLIP", .action = .{ .chords = .hear } });
    b.add(.{ .group = .tools, .least = 82, .label = "TO NOTES", .color = style.teal, .action = .{ .chords = .notes } });
    b.add(.{ .group = .tools, .least = 64, .label = "SHEET", .color = style.teal, .lit = ui.score.harmony, .action = .{ .chords = .score } });
    b.add(.{ .group = .tools, .least = 82, .label = b.print("{d} VOICES", .{s.chords.voicing.count}), .action = .{ .chords = .count }, .apart = true });
    b.add(.{ .group = .tools, .least = 62, .label = b.upper(@tagName(s.chords.voicing.lay)), .action = .{ .chords = .lay } });
    b.add(.{ .group = .tools, .least = 56, .label = "BASS", .color = style.teal, .lit = s.chords.voicing.bass, .action = .{ .chords = .bass } });
    b.add(.{ .group = .tools, .least = 36, .label = "-1", .action = .{ .chords = .{ .move = -1 } }, .apart = true });
    b.add(.{ .group = .tools, .least = 36, .label = "+1", .action = .{ .chords = .{ .move = 1 } } });
    b.add(.{ .group = .tools, .least = 60, .label = "CLEAR", .color = style.red, .action = if (h.count > 0) .{ .chords = .clear } else null });
    const n = h.long / bar;
    const total = if (h.long % bar == 0) b.print("{d} BAR{s}", .{ n, if (n == 1) "" else "S" }) else b.print("{d:.2} BARS", .{@as(f32, @floatFromInt(h.long)) / bar});
    b.add(.{ .group = .length, .least = 40, .label = "/2", .action = .{ .chords = .{ .long = .half } } });
    b.add(.{ .group = .length, .least = 40, .label = "-", .action = .{ .chords = .{ .long = .less } } });
    b.add(.{ .group = .length, .least = 88, .label = total, .color = style.cv, .action = .{ .chords = .bars } });
    b.add(.{ .group = .length, .least = 40, .label = "+", .action = .{ .chords = .{ .long = .more } } });
    b.add(.{ .group = .length, .least = 40, .label = "×2", .action = .{ .chords = .{ .long = .twice } } });
}
const strip_h = 60;
const edit_h = 29;
/// Keep rhythmic entry, editing and navigation visible when the lower half
/// of the editor is displaying sheet music.
fn editRow(ui: *Ui, s: *const Session, f: Area) void {
    const t = &ui.chords;
    const h = &s.chords;
    const compact = f.w < 930;
    const index = selected(ui, s);
    const chord = if (index) |i| h.steps[i].chord else Chord{};
    var grid_text: [32]u8 = undefined;
    var chord_text: [Chord.longest]u8 = undefined;
    var inv: [24]u8 = undefined;
    const step = style.print(&grid_text, "{s}{s}", .{ if (compact) "" else "STEP ", grids[t.grid][0] });
    const inversion = if (chord.inversion()) |n| if (n == 0 and !h.voicing.bass) "AUTO" else style.print(&inv, "INV {d}", .{n}) else "SLASH";
    const Button = struct { width: i32, label: []const u8, action: Press, tint: u32 = style.dim, gap: i32 = 3 };
    const editing = [_]Button{
        .{ .width = 26, .label = "←", .action = .{ .grid = -1 } },
        .{ .width = 84, .label = step, .action = .{ .grid = 1 }, .tint = style.cv },
        .{ .width = 26, .label = "→", .action = .{ .grid = 1 } },
        .{ .width = 55, .label = "DUP", .action = .duplicate, .tint = style.teal, .gap = 12 },
        .{ .width = 56, .label = "LEN -", .action = .{ .duration = -1 } },
        .{ .width = 56, .label = "LEN +", .action = .{ .duration = 1 } },
        .{ .width = 28, .label = "-", .action = .{ .extend = -1 }, .gap = 12 },
        .{ .width = 108, .label = if (index != null) chord.text(h.home, &chord_text) else "EXTEND", .action = .{ .extend = 1 }, .tint = style.teal },
        .{ .width = 28, .label = "+", .action = .{ .extend = 1 } },
        .{ .width = 28, .label = "←", .action = .{ .invert = -1 }, .gap = 12 },
        .{ .width = 66, .label = if (index != null) inversion else "INV", .action = .{ .invert = 1 }, .tint = style.cv },
        .{ .width = 28, .label = "→", .action = .{ .invert = 1 } },
        .{ .width = 94, .label = ways.formName(t.form), .action = .form, .tint = style.teal, .gap = 12 },
        .{ .width = 65, .label = if (compact) "Z -" else "ZOOM -", .action = .{ .zoom = -1 }, .gap = 12 },
        .{ .width = 65, .label = if (compact) "Z +" else "ZOOM +", .action = .{ .zoom = 1 } },
        .{ .width = 33, .label = "←", .action = .{ .page = -1 }, .gap = 12 },
        .{ .width = 33, .label = "→", .action = .{ .page = 1 } },
    };
    var total: i32 = 0;
    for (editing, 0..) |b, i| total += b.width + if (i == 0) @as(i32, 0) else b.gap;
    const width = @min(f.w, 1300);
    const y = f.y - edit_h;
    var u: i32 = 0;
    for (editing, 0..) |b, i| {
        if (i > 0) u += b.gap;
        const x = f.x + @divTrunc(u * width, total);
        u += b.width;
        const w = f.x + @divTrunc(u * width, total) - x;
        ui.small(x, y, w, edit_h - 6, style.fit(b.label, style.small(w - 4)), b.tint, false, .{ .chords = b.action });
    }
    if (f.w - width >= 86) {
        var summary: [48]u8 = undefined;
        const status = style.print(&summary, "{d} / {d}", .{ if (index) |i| i + 1 else 0, h.count });
        ui.screen.center(.small, f.x + width + @divTrunc(f.w - width, 2), y + 11, style.dim, status, 0);
    }
}
fn strip(ui: *const Ui, s: *const Session) Area {
    const d = ui.areas().detail;
    var b = Tools{};
    equip(&b, ui, s);
    return .{ .x = d.x + 16, .y = d.y + 32 + b.rows(d.w - 32) * Tools.row_h + edit_h, .w = d.w - 32, .h = strip_h };
}
/// How wide a bar is. There is always room for one more.
fn perBar(ui: *const Ui, s: *const Session, f: Area) i32 {
    if (ui.drag == .chords) return ui.drag.chords.width;
    const n: i32 = @intCast(@max(4, whole(s.chords.long, bar) / bar + 1));
    // After reopening, the entry grid can be coarser than the saved events.
    var shortest = ui.chords.gridTicks();
    for (s.chords.list(), 0..) |event, i| shortest = @min(shortest, s.chords.end(i) - event.at);
    const slots: i32 = @intCast(bar / @max(beat / 8, shortest));
    const regular = @max(slots * 46, std.math.clamp(@divTrunc(f.w, n), 76, 174));
    const ratio = [_]i32{ 1, 2, 4, 6, 8, 12 };
    return @max(48, @divTrunc(regular * ratio[@intCast(ui.chords.zoom + 2)], 4));
}
/// In a tall Clip workspace keep the chord palette and a live score open
/// together. Compact views can give all the remaining height to either.
pub fn sheetArea(ui: *const Ui, s: *const Session) ?Area {
    if (!ui.low or ui.tab != .chords) return null;
    const f = strip(ui, s);
    const d = ui.areas().detail;
    const top = f.y + f.h + 8;
    const available = d.y + d.h - top - 4;
    if (!ui.score.harmony and (!s.chords.on() or available < 394)) return null;
    const panel = if (ui.score.harmony) @as(i32, 0) else 154;
    return .{ .x = f.x, .y = top + panel, .w = f.w, .h = available - panel };
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const t = &ui.chords;
    const d = ui.areas().detail;
    g.rect(d.x, d.y, d.w, d.h, style.back);
    t.at = @min(t.at, s.chords.long);
    var b = Tools{};
    equip(&b, ui, s);
    b.place(d.x + 16, d.y + 32, d.w - 32);
    b.draw(ui);
    const f = strip(ui, s);
    editRow(ui, s, f);
    drawStrip(ui, s, f);
    const y = f.y + f.h + 8;
    const rest = Area{ .x = f.x, .y = y, .w = f.w, .h = d.y + d.h - y - 4 };
    if (rest.h < 20) return;
    if (ui.score.harmony) return Score.drawHarmony(ui, s, rest);
    const score = sheetArea(ui, s);
    const height = if (score) |area| area.y - y - 6 else rest.h;
    ui.within(.{ .x = rest.x, .y = rest.y, .w = rest.w, .h = height });
    const chip_w = std.math.clamp(@divTrunc(rest.w - 416, 7), 40, 64);
    const left = 7 * chip_w;
    const right = @min(240, @max(204, @divTrunc(rest.w, 4)));
    drawScale(ui, s, rest.x, y, chip_w);
    if (rest.w - left - right >= 122) drawIdeas(ui, s, .{ .x = rest.x + left + 14, .y = y, .w = rest.w - left - right - 28, .h = height });
    drawMakers(ui, s, rest.x + rest.w - right, y, right);
    ui.whole();
    if (score) |area| Score.drawHarmony(ui, s, area);
}
fn drawStrip(ui: *Ui, s: *const Session, f: Area) void {
    const g = &ui.screen;
    const t = &ui.chords;
    const h = &s.chords;
    const k = Score.keyOf(s);
    const per = perBar(ui, s, f);
    const bars: i32 = @intCast(whole(h.long, bar) / bar);
    const tail: i32 = @intCast(@divTrunc(@as(i64, h.long) * per, bar));
    const next = @min(per, 174);
    t.from = std.math.clamp(t.from, 0, @max(0, tail + next - f.w));
    ui.within(f);
    defer ui.whole();
    g.rect(f.x, f.y, f.w, f.h, style.deep);
    ui.hit(f.x, f.y, f.w, f.h, .{ .chords = .sheet });
    const x0 = f.x - t.from;
    const top = f.y + 13;
    const tall = f.h - 13;
    var buf: [Chord.longest]u8 = undefined;
    var small: [Chord.longest]u8 = undefined;
    const now: ?f64 = if (s.engine.place()) |at| if (h.on()) h.within(@max(0, at)) else null else null;
    const sounds = if (now) |at| h.find(at) else null;
    const chosen = here(ui, s);
    var i: i32 = @divTrunc(t.from, per);
    while (i <= bars and x0 + i * per < f.x + f.w) : (i += 1) {
        const x = x0 + i * per;
        g.rect(x, f.y, 1, f.h, style.edge);
        g.text(.small, x + 4, f.y, style.off, style.print(&buf, "{d}", .{i + 1}));
        const step = t.dragTicks();
        var at = step;
        while (at < bar) : (at += step) {
            const px = x + @divTrunc(@as(i32, @intCast(at)) * per, bar);
            if (px >= x0 + tail) break;
            g.rect(px, f.y + 5, 1, 8, if (at % beat == 0) style.dim else style.edge);
        }
    }
    const add_x = x0 + tail + 2;
    g.frame(add_x, top, next - 6, tall, style.edge);
    if (ui.typing != .chord or t.at != h.long) g.center(.body, add_x + @divTrunc(next - 6, 2), top + @divTrunc(tall, 2), style.dim, "+", 0);
    if (h.count == 0) g.text(.body, add_x + next + 12, f.y + 26, style.dim, style.fit("Choose a chord or type its name. Return advances one STEP.", style.body(f.x + f.w - add_x - next - 20)));
    for (h.list(), 0..) |q, n| {
        const x = x0 + @as(i32, @intCast(@divTrunc(@as(i64, q.at) * per, bar)));
        const end = x0 + @as(i32, @intCast(@divTrunc(@as(i64, h.end(n)) * per, bar)));
        if (end < f.x or x > f.x + f.w) continue;
        const color = colorOf(q.chord, k);
        const lit = chosen == n;
        const w: i32 = @max(1, end - x - 2);
        g.rect(x + 1, top, w, tall, Screen.mix(style.panel, color, if (lit) 3 else 1, 8));
        g.rect(x + 1, top, w, 3, color);
        // How much it wants to go on.
        const pull: i32 = @intFromFloat(@round(ways.tension(q.chord, k) * @as(f32, @floatFromInt(tall - 6))));
        g.rect(end - 6, top + tall - pull, 3, pull, Screen.mix(style.panel, color, 5, 8));
        g.text(.body, x + 6, top + 8, if (sounds == n) color else style.bright, style.fit(q.chord.text(k, &buf), style.body(w - 10)));
        g.text(.small, x + 6, top + 27, style.dim, style.fit(q.chord.numeral(k, &small), style.small(w - 12)));
        if (lit) g.frame(x + 1, top, w, tall, style.bright);
        // Adjacent regions meet without overlapping. Grabbing either
        // edge moves the same boundary and keeps the intended chord selected.
        const tip = std.math.clamp(@divTrunc(end - x, 4), 1, 9);
        if (w >= 22) g.rect(end - 5, top + 12, 2, tall - 23, if (lit) style.bright else style.dim);
        ui.hit(x, top, tip, tall, .{ .chords = .{ .edge = n } });
        ui.hit(end - tip, top, tip, tall, .{ .chords = .{ .tail = n } });
    }
    if (now) |at| g.rect(x0 + @as(i32, @intFromFloat(at * @as(f64, @floatFromInt(per)) / bar)), f.y, 2, f.h, style.bright);
    if (ui.focus == .chords) {
        const x = x0 + @as(i32, @intCast(@divTrunc(@as(i64, t.at) * per, bar)));
        g.rect(x, f.y, 2, f.h, style.cv);
        g.rect(x - 2, f.y, 6, 3, style.cv);
        if (ui.typing == .chord) {
            const w = @max(@min(per, 174) - 2, Screen.measure(.body, ui.text.text(), 0) + 24);
            g.rect(x + 1, top, w, tall, style.raised);
            g.frame(x + 1, top, w, tall, style.cv);
            var more: [96]u8 = undefined;
            g.text(.body, x + 7, top + 13, if (ui.text.len == 0 or Chord.read(ui.text.text()) != null) style.bright else style.red, style.print(&more, "{s}_", .{ui.text.text()}));
        }
    }
}
fn chip(ui: *Ui, x: i32, y: i32, w: i32, c: Chord, k: Key, lit: bool) void {
    const g = &ui.screen;
    var buf: [Chord.longest]u8 = undefined;
    const color = colorOf(c, k);
    g.rect(x, y, w, line - 3, if (lit) Screen.mix(style.panel, color, 1, 2) else style.panel);
    g.frame(x, y, w, line - 3, if (lit) style.bright else Screen.mix(style.panel, color, 1, 2));
    g.center(.body, x + @divTrunc(w, 2), y + 10, if (lit) style.bright else color, style.fit(c.text(k, &buf), style.body(w - 2)), 0);
    ui.hit(x, y, w, line - 3, .{ .chords = .{ .chip = c } });
}
fn drawScale(ui: *Ui, s: *const Session, left: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const k = Score.keyOf(s);
    const now: ?Chord = if (here(ui, s)) |i| s.chords.steps[i].chord else null;
    const other = Key{ .tonic = k.tonic, .scale = if (k.dark()) Key.major else Key.minor };
    var buf: [Chord.longest]u8 = undefined;
    for (0..7) |i| {
        const x = left + @as(i32, @intCast(i)) * w;
        const three = ways.onStep(k, i, 3);
        if (three) |c| g.center(.small, x + @divTrunc(w - 4, 2), y + 6, style.dim, c.numeral(k, &buf), 0);
        const four = ways.onStep(k, i, 4);
        // What the scale lacks comes from its brighter or darker sister.
        const lent = ways.onStep(other, i, 3);
        for ([_]?Chord{ three, four, lent }, 0..) |c, r| if (c) |z| {
            if (r == 2 and three != null and three.?.same(z)) continue;
            chip(ui, x, y + 15 + @as(i32, @intCast(r)) * line, w - 4, z, k, now != null and now.?.same(z));
        };
    }
}
fn drawIdeas(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const t = &ui.chords;
    const k = Score.keyOf(s);
    const at = here(ui, s);
    var room: [ways.most]ways.Idea = undefined;
    const near = neighbors(ui, s);
    const all = if (t.swaps) (if (at) |i| ways.instead(s.chords.steps[i].chord, k, &room) else room[0..0]) else ways.next(near[0], near[1], k, &room);
    ui.small(a.x, a.y, @min(130, @divTrunc(a.w, 2)), 13, "COULD COME HERE", style.dim, !t.swaps, .{ .chords = .ideas });
    ui.small(a.x + @min(134, @divTrunc(a.w, 2) + 2), a.y, @min(110, @divTrunc(a.w, 2) - 2), 13, "IN ITS PLACE", style.dim, t.swaps, .{ .chords = .ideas });
    if (all.len == 0) {
        g.text(.small, a.x + 2, a.y + 22, style.off, "Choose a chord above first.");
        return;
    }
    const columns = @max(1, @divTrunc(a.w, 240));
    const w = @divTrunc(a.w, columns);
    const rows = @max(1, @divTrunc(a.h - 15, line));
    const n: i32 = @intCast(all.len);
    t.under = std.math.clamp(t.under, 0, @max(0, @divTrunc(n + columns - 1, columns) - rows));
    var i = t.under * columns;
    var y = a.y + 15;
    const now: ?Chord = if (at) |j| s.chords.steps[j].chord else null;
    while (i < n and y + line - 3 <= a.y + a.h) : (y += line) for (0..@intCast(columns)) |c| {
        if (i >= n) break;
        const x = a.x + @as(i32, @intCast(c)) * w;
        const idea = all[@intCast(i)];
        chip(ui, x, y, 74, idea.chord, k, now != null and now.?.same(idea.chord));
        g.text(.small, x + 80, y + 4, style.dim, style.fit(ways.why.get(idea.why), style.small(w - 84)));
        i += 1;
    };
}
fn drawMakers(ui: *Ui, s: *const Session, left: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const t = &ui.chords;
    const k = Score.keyOf(s);
    var buf: [64]u8 = undefined;
    g.text(.small, left, y, style.dim, "WRITE CHORDS");
    var at = y + 15;
    const h = line - 3;
    ui.small(left, at, 22, h, "←", style.dim, false, .{ .chords = .{ .shape = -1 } });
    drawShape(ui, t.shape, .{ .x = left + 26, .y = at, .w = 78, .h = h });
    ui.small(left + 108, at, 22, h, "→", style.dim, false, .{ .chords = .{ .shape = 1 } });
    ui.small(left + 136, at, w - 136, h, style.print(&buf, "DARING {d} %", .{@as(u32, t.daring) * 25}), style.dim, false, .{ .chords = .daring });
    at += line;
    ui.small(left, at, @divTrunc(w, 2) - 3, h, "WRITE NEW", style.teal, false, .{ .chords = .{ .write = .all } });
    ui.small(left + @divTrunc(w, 2) + 3, at, @divTrunc(w, 2) - 3, h, "FILL GAPS", style.teal, false, .{ .chords = .{ .write = .gaps } });
    at += line + 4;
    const row = rowOf(t, k);
    ui.small(left, at, 22, h, "←", style.dim, false, .{ .chords = .{ .row = -1 } });
    g.center(.small, left + @divTrunc(w - 48, 2), at + 10, style.bright, style.fit(ways.library[row].name, style.small(w - 100)), 0);
    ui.small(left + w - 70, at, 22, h, "→", style.dim, false, .{ .chords = .{ .row = 1 } });
    ui.small(left + w - 44, at, 44, h, "USE", style.teal, false, .{ .chords = .use });
    at += line;
    // What it is made of.
    var room: [64]ways.Step = undefined;
    var x = left;
    for (ways.fromLibrary(row, k.tonic, &room)) |c| {
        var name_: [Chord.longest]u8 = undefined;
        const says = c.chord.text(k, &name_);
        const wide = Screen.measure(.small, says, 0);
        if (x + wide > left + w) break;
        g.text(.small, x, at, colorOf(c.chord, k), says);
        x += wide + 8;
    }
}
/// The way the tension goes, as a line.
fn drawShape(ui: *Ui, shape: ways.Shape, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    var last: [2]f32 = undefined;
    for (0..33) |i| {
        const x = @as(f32, @floatFromInt(i)) / 32;
        const p = [2]f32{ @as(f32, @floatFromInt(a.x * 2 + 6)) + x * @as(f32, @floatFromInt(a.w * 2 - 12)), @as(f32, @floatFromInt((a.y + a.h) * 2 - 6)) - ways.wanted(shape, x) * 1.4 * @as(f32, @floatFromInt(a.h * 2 - 12)) };
        if (i > 0) g.stroke(last[0], last[1], p[0], p[1], 3, style.cv, 1, true);
        last = p;
    }
    ui.hit(a.x, a.y, a.w, a.h, .{ .chords = .{ .shape = 1 } });
}
pub fn hint(ui: *const Ui, s: *const Session) []const u8 {
    _ = s;
    if (ui.typing == .chord) return "Names go like C, F#m7, Bbmaj9, Dsus4 or G7/B. Return takes it and goes on, Esc leaves it.";
    if (ui.focus != .chords) return "Click a bar, then a chord. The key and the chords belong to the whole song, and the MIDI device Flyway follows them.";
    return "STEP sets entry and writing. Drag either edge or use [ ]. Cmd+D duplicates. -/+ changes extensions, I inverts, L listens. SHEET shows notation.";
}
