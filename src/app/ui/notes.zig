//! The piano roll: the notes of a clip that are written or played by hand. It
//! edits those on the lane of the keys. The other lanes, and what the sequencer
//! adds, shine through behind them.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Screen = @import("../screen.zig");
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const Module = @import("../../rack/module.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const clip = @import("clip.zig");
const wheels = @import("wheels.zig");
const Segments = @import("segments.zig");
const Control = @import("control.zig");
const Area = style.Area;
const Note = Track.Clip.Played;
const most = Track.Clip.max_played;
test {
    _ = @import("note_tool_tests.zig");
}

/// Room for the piano keys at the left.
pub const keys_w = 48;
pub const row = 11;
const beat = 4 * Track.ticks_per_step;
/// Grid positions are stable, independent of the order on the GRID button.
const steps = [_]struct { []const u8, u32 }{
    .{ "1/16", beat / 4 },
    .{ "1/32", beat / 8 },
    .{ "1/1", 4 * beat },
    .{ "1/4", beat },
    .{ "1/8", beat / 2 },
    .{ "1/8 T", beat / 3 },
    .{ "1/16 T", beat / 6 },
    .{ "OFF", 1 },
    .{ "1/2", 2 * beat },
    .{ "2/1", 8 * beat },
    .{ "4/1", 16 * beat },
    .{ "8/1", 32 * beat },
    .{ "1/4 T", 2 * beat / 3 },
    .{ "1/32 T", beat / 12 },
};
pub const step_count = steps.len;
const step_order = [step_count]usize{ 0, 1, 7, 13, 6, 5, 4, 12, 3, 8, 2, 9, 10, 11 };
const shortest = 15;
/// With so much room all of the commands stand side by side, in one row with the rest.
pub const all_tools = 1780;

pub const State = struct {
    /// The pointer can reveal the grip without changing the selection.
    hovered: ?usize = null,
    on_edge: bool = false,
    expression: ?u3 = null,
    /// Instead of the four lanes one below the other.
    on: bool = false,
    step: usize = 0,
    /// The lowest key in sight.
    low: i32 = 48,
    /// Keys outside the key of the song are dimmed, and notes land inside it.
    keyed: bool = false,
    words: [96]u8 = undefined,
    /// The clips of the other tracks in the same row are in sight, and what is
    /// marked in them is moved and taken away together with the rest.
    others: bool = false,
    /// How far the mouse has carried the marked notes, for those other clips.
    by_ticks: i64 = 0,
    by_keys: i32 = 0,
    by_twin: bool = false,
    /// Where notes are pasted, in ticks.
    at: u32 = 0,
    /// That is the start of a segment, because it was chosen.
    whole: bool = false,
    /// The clip as it was when the mouse went down.
    base: [most]Note = undefined,
    base_count: usize = 0,
    /// The key that the mouse holds down.
    held: ?u7 = null,
    /// What was copied, with the first note at the start.
    shelf: [most]Note = undefined,
    copied: Mpe.Bank = .{},
    shelf_count: usize = 0,
    /// How far into its segment the first of them was, if a segment was in sight.
    lead: u32 = 0,
    /// Which of the commands a window shows that has no room for all.
    page: Page = .stabs,
    /// How often notes were made uneven, so that each time is another one.
    throws: u32 = 0,
};
pub const Page = enum { stabs, edit, add };
pub const How = enum { move, stretch, velocity, band, expression };
/// Where the mouse took hold, and where it is.
pub const Grip = struct { clip: u32, created: bool = false, how: How, grabbed: usize = 0, x: i32, y: i32, to_x: i32, to_y: i32, tick: f64, low: i32 };

pub fn stepName(ui: *const Ui) []const u8 {
    return steps[ui.roll.step][0];
}
/// Choose a straight or triplet division without depending on its saved index.
pub fn setGrid(ui: *Ui, ticks: u32) void {
    for (steps, 0..) |entry, i| if (entry[1] == ticks) {
        ui.roll.step = i;
        return;
    };
}
pub fn nextStep(ui: *Ui) void {
    const at = std.mem.findScalar(usize, &step_order, ui.roll.step).?;
    ui.roll.step = step_order[(at + 1) % step_count];
}
pub fn gridOf(ui: *const Ui) u32 {
    return steps[ui.roll.step][1];
}
/// The lines behind the notes, in ticks.
pub fn stepOf(ui: *const Ui) u32 {
    const by = gridOf(ui);
    return if (by > 1) by else beat / 4;
}
fn snap(ui: *const Ui, tick: f64) f64 {
    const by: f64 = @floatFromInt(gridOf(ui));
    return @round(tick / by) * by;
}
/// The rows of keys, and if there is room, a strip below them for the velocities
/// or for a wheel.
const Shape = struct { field: Area, strip: ?Area };
pub fn shape(ui: *const Ui, s: *const Session) Shape {
    const r = clip.roll(ui, s);
    if (r.h < 130) return .{ .field = r, .strip = null };
    // An even strip puts a bipolar wheel's zero on a whole screen point.
    // Otherwise the rounding of a drag from centre adds half a point.
    const h = std.math.clamp(@divTrunc(r.h, 8) * 2, 38, 96);
    return .{ .field = .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h - h - 4 }, .strip = .{ .x = r.x, .y = r.y + r.h - h, .w = r.w, .h = h } };
}
fn yOf(f: Area, low: i32, pitch: i32) i32 {
    return f.y + f.h - (pitch - low + 1) * row;
}
fn pitchAt(f: Area, low: i32, y: i32) i32 {
    return low + @divFloor(f.y + f.h - 1 - y, row);
}
fn rows(f: Area) i32 {
    return @divTrunc(f.h, row);
}
/// How many keys are in sight.
pub fn visible(ui: *const Ui, s: *const Session) i32 {
    return @max(1, rows(shape(ui, s).field));
}
fn clipOf(s: *const Session) ?*Track.Clip {
    return if (s.slot()) |n| &n.clip else null;
}
/// Whether a note is marked and can be seen as such.
fn on(s: *const Session, m: Note) bool {
    return m.marked and m.lane == s.lane();
}
/// The key of the marked notes, if they all lie on the same one.
pub fn keyOf(s: *const Session) ?u7 {
    const c = clipOf(s) orelse return null;
    var key: ?u7 = null;
    for (c.notes()) |n| if (on(s, n)) {
        if (key != null and key != n.pitch) return null;
        key = n.pitch;
    };
    return key;
}
/// Whether there is anything that the keys would change.
pub fn any(s: *const Session) bool {
    const c = clipOf(s) orelse return false;
    for (c.notes()) |m| if (on(s, m)) return true;
    return false;
}
/// Turns the rows to where the notes are.
pub fn center(ui: *Ui, s: *const Session) void {
    const c = clipOf(s) orelse return;
    var lo: i32 = 127;
    var hi: i32 = 0;
    for (c.notes()) |m| if (m.lane == s.lane()) {
        lo = @min(lo, m.pitch);
        hi = @max(hi, m.pitch);
    };
    if (lo > hi) if (c.sequencer) for (ui.work.sequenceAt(c, clip.passOf(s, c), clip.songOrigin(s))) |m| if (m.lane == s.lane()) {
        lo = @min(lo, m.pitch);
        hi = @max(hi, m.pitch);
    };
    if (lo > hi) {
        // Where such notes usually are.
        lo = ([Track.lanes]i32{ 60, 36, 55, Drum.first_key })[s.lane()];
        hi = lo + 12;
    }
    const n = rows(shape(ui, s).field);
    ui.roll.low = if (hi - lo + 1 > n) lo else @divTrunc(lo + hi - n + 1, 2);
    scroll(ui, s, 0);
}
/// In keys, upwards.
pub fn scroll(ui: *Ui, s: *const Session, by: i32) void {
    ui.roll.low = std.math.clamp(ui.roll.low + by, 0, @max(0, 128 - rows(shape(ui, s).field)));
}

/// The key that the notes of the open clip are meant to be in.
fn songKey(s: *const Session) @TypeOf(Ui.Score.keyOf(s)) {
    return Ui.Score.rowKey(s) orelse Ui.Score.keyOf(s);
}
/// Whether notes of the open lane are held to the key. Drums never are.
fn holds(ui: *const Ui, s: *const Session) bool {
    return ui.roll.keyed and s.lane() != Track.drum_lane;
}
/// The nearest key of the scale, looking first the way that `toward` points.
pub fn fitted(ui: *const Ui, s: *const Session, pitch: i32, toward: i32) i32 {
    return fittedOn(ui, s, s.lane(), pitch, toward);
}
fn fittedOn(ui: *const Ui, s: *const Session, lane: usize, pitch: i32, toward: i32) i32 {
    if (!ui.roll.keyed or lane == Track.drum_lane) return pitch;
    const k = songKey(s);
    for (0..12) |i| {
        const by: i32 = @as(i32, @intCast(i)) * @as(i32, if (toward < 0) -1 else 1);
        for ([_]i32{ pitch + by, pitch - by }) |p| {
            if (p >= 0 and p <= 127 and k.has(@intCast(@mod(p, 12)))) return p;
        }
    }
    return pitch;
}

// The mouse. While it holds notes, each move starts again from how they were.
fn begin(ui: *Ui, s: *const Session, c: *const Track.Clip, how: How, grabbed: usize, x: i32, y: i32) void {
    keep(ui, c);
    const n = &ui.roll;
    const tick = clip.scale(ui, s).tickAt(x);
    ui.drag = .{ .notes = .{ .clip = c.id, .how = how, .grabbed = grabbed, .x = x, .y = y, .to_x = x, .to_y = y, .tick = tick, .low = n.low } };
}
/// Remembers how the notes were when the mouse went down.
pub fn keep(ui: *Ui, c: *const Track.Clip) void {
    const n = &ui.roll;
    @memcpy(n.base[0..c.count], c.notes());
    n.base_count = c.count;
    n.by_ticks = 0;
    n.by_keys = 0;
    n.by_twin = false;
}
const Bounds = struct {
    // Drawing uses half points. Mouse coordinates are in whole points.
    x: i32,
    w: i32,
    fn of(k: clip.Scale, m: *const Note) Bounds {
        const x = k.x(fl(m.start));
        return .{ .x = x, .w = @max(6, k.x(fl(m.start + m.length)) - x - 1) };
    }
    fn right(b: Bounds) i32 {
        return @divFloor(b.x + b.w + 1, 2);
    }
};
/// On a note, on its end, or on its velocity.
pub fn grab(ui: *Ui, s: *Session, index: usize, how: How, x: i32, y: i32, twice: bool) void {
    const c = clipOf(s) orelse return;
    if (index >= c.count) return;
    var i = index;
    // Of notes that begin together, the marked one is meant.
    if (how == .velocity and !on(s, c.played[i])) for (c.notes(), 0..) |m, k| {
        if (on(s, m) and m.start == c.played[index].start) i = k;
    };
    ui.focus = .notes;
    const m = &c.played[i];
    if (twice and how != .velocity) {
        // The grip extends into empty space for easy dragging. A double
        // click on that space still writes the next note.
        if (how == .stretch and x >= Bounds.of(clip.scale(ui, s), m).right())
            return touch(ui, s, x, y, true);
        unmark(c);
        unmarkOthers(ui, s);
        m.marked = true;
        return erase(s);
    }
    if (!on(s, m.*)) {
        if (!ui.fine) {
            unmark(c);
            unmarkOthers(ui, s);
        }
        m.marked = true;
    } else if (ui.fine and how == .move) {
        m.marked = false;
        return;
    }
    put(ui, m.start);
    hold(ui, s, m.pitch, m.velocity);
    begin(ui, s, c, how, i, x, y);
}
/// On the bare part of the roll.
pub fn touch(ui: *Ui, s: *Session, x: i32, y: i32, twice: bool) void {
    const c = clipOf(s) orelse return;
    const f = shape(ui, s).field;
    ui.focus = .notes;
    const by = stepOf(ui);
    const at = @max(0, clip.scale(ui, s).tickAt(x));
    const tick = @as(u32, @intFromFloat(@floor(at / fl(by)))) * by;
    put(ui, tick);
    if (!ui.fine) {
        unmark(c);
        unmarkOthers(ui, s);
    }
    if (!twice) return begin(ui, s, c, .band, 0, x, y);
    if (at >= fl(@intCast(c.length()))) {
        ui.status = "The clip ends before this. Make it longer first.";
        return;
    }
    const new = Note{ .start = tick, .length = by, .lane = @intCast(s.lane()), .pitch = @intCast(fitted(ui, s, std.math.clamp(pitchAt(f, ui.roll.low, y), 0, 127), 0)), .velocity = 100, .marked = true };
    if (!c.add(new)) {
        ui.status = full;
        return;
    }
    s.commit();
    hold(ui, s, new.pitch, new.velocity);
    // The mouse goes on with its end.
    for (c.notes(), 0..) |m, i| if (std.meta.eql(m, new)) {
        begin(ui, s, c, .stretch, i, x, y);
        ui.drag.notes.created = true;
        return;
    };
}
pub const full = "This clip is full.";
/// Something is about this place now, and not about a whole segment.
pub fn put(ui: *Ui, tick: u32) void {
    ui.roll.at = tick;
    ui.roll.whole = false;
}
fn unmark(c: *Track.Clip) void {
    for (c.played[0..c.count]) |*m| m.marked = false;
}
/// A key at the side, or a note that is grabbed, sounds while it is held.
pub fn hold(ui: *Ui, s: *Session, pitch: u7, velocity: u7) void {
    letGo(ui, s);
    ui.roll.held = pitch;
    _ = s.engine.typed.push(.{ .time = Midi.now(), .on = true, .pitch = pitch, .velocity = velocity, .trial = true });
}
pub fn letGo(ui: *Ui, s: *Session) void {
    const pitch = ui.roll.held orelse return;
    ui.roll.held = null;
    _ = s.engine.typed.push(.{ .time = Midi.now(), .on = false, .pitch = pitch, .velocity = 0, .trial = true });
}
/// Presses the key at the side where the mouse is.
pub fn press(ui: *Ui, s: *Session, y: i32) void {
    const pitch: u7 = @intCast(std.math.clamp(pitchAt(shape(ui, s).field, ui.roll.low, y), 0, 127));
    if (ui.roll.held != pitch) hold(ui, s, pitch, 100);
}
/// Puts the notes back in their order.
fn write(s: *Session, c: *Track.Clip, notes: []const Note) void {
    arrange(c, notes);
    s.commit();
}
fn arrange(c: *Track.Clip, notes: []const Note) void {
    @memcpy(c.played[0..notes.len], notes);
    c.count = notes.len;
    std.mem.sort(Note, c.played[0..c.count], {}, struct {
        fn before(_: void, a: Note, b: Note) bool {
            return a.start < b.start;
        }
    }.before);
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const c = clipOf(s) orelse return;
    const n = &ui.roll;
    const g = &ui.drag.notes;
    // Somebody may open another clip meanwhile.
    if (c.id != g.clip) return;
    g.to_x = x;
    g.to_y = y;
    // The rows and the time may have moved under the mouse.
    const tick = clip.scale(ui, s).tickAt(x);
    if (g.how == .expression) return paint(ui, s, c, g.grabbed, tick, y);
    const up = @divFloor(g.y - y + row / 2, row) + n.low - g.low;
    const base = n.base[0..n.base_count];
    if (g.how == .band) {
        const f = shape(ui, s).field;
        const from = @min(g.tick, tick);
        const to = @max(g.tick, tick);
        const a = pitchAt(f, g.low, g.y);
        const b = pitchAt(f, n.low, y);
        for (c.played[0..c.count], 0..) |*m, i| {
            const inside = m.lane == s.lane() and m.pitch >= @min(a, b) and m.pitch <= @max(a, b) and fl(m.start + m.length) > from and fl(m.start) < to;
            m.marked = inside or i < base.len and on(s, base[i]);
        }
        return;
    }
    // A hand that trembles moves nothing.
    var dt = if (@abs(x - g.x) < 3) 0 else tick - g.tick;
    if (g.how == .stretch and !g.created and dt < 0) {
        // A note can run beyond the visible segment or even the whole
        // loop. Pull its clipped grip inward to bring the end into view.
        const m = &base[g.grabbed];
        const f = shape(ui, s).field;
        if (Bounds.of(clip.scale(ui, s), m).right() > f.x + f.w)
            dt = tick - fl(m.start + m.length);
    }
    const louder = if (g.how != .velocity) 0 else if (shape(ui, s).strip) |z| @as(f64, @floatFromInt((g.y - y) * 127)) / @as(f64, @floatFromInt(z.h)) else 0;
    shift(ui, s, g.how, g.grabbed, dt, up, louder);
}
/// Changes what is marked, counted from how it was when it was taken hold of: by so
/// many ticks, so many keys or so much velocity.
pub fn shift(ui: *Ui, s: *Session, how: How, grabbed: usize, dt: f64, up: i32, louder: f64) void {
    const c = clipOf(s) orelse return;
    const n = &ui.roll;
    const base = n.base[0..n.base_count];
    const held = base[grabbed];
    var list: [2 * most]Note = undefined;
    @memcpy(list[0..base.len], base);
    var count = base.len;
    switch (how) {
        .band, .expression => unreachable,
        .move => {
            var first: u32 = std.math.maxInt(u32);
            var last: u32 = 0;
            var lo: i32 = 127;
            var hi: i32 = 0;
            for (base) |m| if (on(s, m)) {
                first = @min(first, m.start);
                last = @max(last, m.start);
                lo = @min(lo, m.pitch);
                hi = @max(hi, m.pitch);
            };
            // The first and the last one stop at the ends of the clip, on a
            // line of the grid.
            const grid = fl(steps[n.step][1]);
            const start = fl(held.start);
            var least = @ceil((start - fl(first)) / grid) * grid;
            var end = @floor((@max(fl(last), fl(@intCast(c.length() - 1))) - fl(last) + start) / grid) * grid;
            for (0..s.strips.items.len) |i| {
                const o = beside(ui, s, i) orelse continue;
                for (o.notes()) |m| if (litOn(s, i, m)) {
                    least = @max(least, @ceil((start - fl(m.start)) / grid) * grid);
                    end = @min(end, @floor((@max(fl(m.start), fl(@intCast(o.length() - 1))) - fl(m.start) + start) / grid) * grid);
                    lo = @min(lo, m.pitch);
                    hi = @max(hi, m.pitch);
                };
            }
            const by = if (dt == 0 or end < least) 0 else std.math.clamp(snap(ui, start + dt), least, end) - start;
            const higher = std.math.clamp(up, -lo, 127 - hi);
            const twin = ui.twin and (by != 0 or higher != 0);
            n.by_ticks = @intFromFloat(by);
            n.by_keys = higher;
            n.by_twin = twin;
            for (list[0..base.len]) |*m| if (on(s, m.*)) {
                if (twin) {
                    // The old one stays where it is.
                    list[count] = m.*;
                    list[count].marked = false;
                    count += 1;
                }
                m.start = @intFromFloat(fl(m.start) + by);
                m.pitch = @intCast(if (higher == 0) m.pitch else fitted(ui, s, @as(i32, m.pitch) + higher, higher));
            };
            const pitch: u7 = @intCast(if (higher == 0) held.pitch else fitted(ui, s, @as(i32, held.pitch) + higher, higher));
            if (n.held != null and n.held != pitch) hold(ui, s, pitch, held.velocity);
        },
        .stretch => {
            const end = fl(held.start + held.length);
            // Keep the grab offset. A short drag across an off-grid end
            // must never shorten a note when the pointer moves right.
            const precise = (ui.drag == .notes or ui.drag == .row_notes) and ui.fine;
            const by = if (precise) @round(dt) else if (dt > 0) @max(0, snap(ui, end + dt) - end) else if (dt < 0) @min(0, snap(ui, end + dt) - end) else 0;
            const least = if (precise) shortest else fl(@max(shortest, @min(steps[n.step][1], held.length)));
            for (list[0..base.len]) |*m| if (on(s, m.*)) {
                m.length = @intFromFloat(@round(std.math.clamp(fl(m.length) + by, @min(least, fl(m.length)), Track.Clip.max_steps * Track.ticks_per_step)));
                // A controller changes both in one go.
                m.velocity = @intFromFloat(@round(std.math.clamp(fl(m.velocity) + louder, 1, 127)));
            };
        },
        .velocity => {
            for (list[0..base.len]) |*m| if (on(s, m.*)) {
                const v = @as(f64, @floatFromInt(m.velocity)) + louder;
                m.velocity = @intFromFloat(@round(std.math.clamp(v, 1, 127)));
            };
        },
    }
    if (count > most) {
        count = base.len;
        ui.status = full;
    }
    write(s, c, list[0..count]);
}
fn fl(x: u32) f64 {
    return @floatFromInt(x);
}
pub fn drop(ui: *Ui, s: *Session, grip: Grip) void {
    letGo(ui, s);
    if (grip.how != .move and grip.how != .stretch) return;
    const c = clipOf(s) orelse return;
    if (c.id != grip.clip) return;
    if (grip.how == .stretch and !grip.created) {
        if (c.count != ui.roll.base_count) return;
        // Hovering or clicking a grip must not erase an overlapping note.
        for (c.notes(), ui.roll.base[0..c.count]) |m, before| {
            if (m.length != before.length) break;
        } else return;
    }
    settle(s);
    if (grip.how == .move and (ui.roll.by_ticks != 0 or ui.roll.by_keys != 0)) {
        _ = carry(ui, s, ui.roll.by_ticks, ui.roll.by_keys, ui.roll.by_twin);
        ui.roll.by_ticks = 0;
        ui.roll.by_keys = 0;
    }
}

// The clips beside the open one.
/// The clip of another track in the same row, while those are in sight.
fn beside(ui: *const Ui, s: *const Session, i: usize) ?*Track.Clip {
    if (!(ui.roll.others or ui.row.view.open(ui, s)) or s.time.front or s.time.open != null or i == s.open.strip) return null;
    const x = s.at(.{ .strip = i, .scene = s.open.scene }) orelse return null;
    return if (x.body == .notes) &x.body.notes.clip else null;
}
/// Marked, on the lane that would be in sight if that clip were the open one.
fn litOn(s: *const Session, i: usize, m: Note) bool {
    return m.marked and m.lane == s.strips.items[i].keys;
}
/// Nothing is marked any more in any clip of the row.
pub fn clear(ui: *const Ui, s: *Session) void {
    none(s);
    unmarkOthers(ui, s);
}
fn unmarkOthers(ui: *const Ui, s: *Session) void {
    for (0..s.strips.items.len) |i| if (beside(ui, s, i)) |c| unmark(c);
}
fn anyOthers(ui: *const Ui, s: *const Session) bool {
    for (0..s.strips.items.len) |i| if (beside(ui, s, i)) |c| for (c.notes()) |m| if (litOn(s, i, m)) return true;
    return false;
}
/// Moves what is marked in the other clips. False if one of them has no room,
/// and then none of its notes has moved.
fn carry(ui: *Ui, s: *Session, by: i64, up: i32, twin: bool) bool {
    var all_fit = true;
    for (0..s.strips.items.len) |i| {
        const c = beside(ui, s, i) orelse continue;
        var list: [2 * most]Note = undefined;
        @memcpy(list[0..c.count], c.notes());
        var count = c.count;
        var moved = false;
        const fits = for (list[0..c.count]) |*m| {
            if (!litOn(s, i, m.*)) continue;
            const start = m.start + by;
            const pitch = if (up == 0) m.pitch else fittedOn(ui, s, m.lane, @as(i32, m.pitch) + up, up);
            if (start < 0 or start >= c.length() or pitch < 0 or pitch > 127) break false;
            if (twin) {
                list[count] = m.*;
                list[count].marked = false;
                count += 1;
            }
            m.start = @intCast(start);
            m.pitch = @intCast(pitch);
            moved = true;
        } else true;
        if (!fits or count > most) {
            all_fit = false;
            continue;
        }
        if (!moved) continue;
        arrange(c, list[0..count]);
        _ = settleNotes(c, s.strips.items[i].keys);
        s.changed(c.id);
    }
    return all_fit;
}
/// Delete, over all clips that are in sight.
pub fn eraseAll(ui: *Ui, s: *Session) void {
    for (0..s.strips.items.len) |i| {
        const c = beside(ui, s, i) orelse continue;
        var count: usize = 0;
        for (0..c.count) |k| {
            if (litOn(s, i, c.played[k])) continue;
            c.played[count] = c.played[k];
            count += 1;
        }
        if (count == c.count) continue;
        c.count = count;
        s.changed(c.id);
    }
    erase(s);
}
/// A click on a note of another clip opens that one, with the note in hand.
pub fn visit(ui: *Ui, s: *Session, strip: usize, index: usize, x: i32, y: i32) void {
    const c = beside(ui, s, strip) orelse return;
    if (index >= c.count) return;
    const lane = c.played[index].lane;
    const kept = litOn(s, strip, c.played[index]);
    if (!ui.fine and !kept) {
        none(s);
        unmarkOthers(ui, s);
    }
    // What is marked on a lane that is not in sight stays out of this.
    if (clipOf(s)) |was| for (was.played[0..was.count]) |*m| {
        if (m.lane != s.lane()) m.marked = false;
    };
    s.show(.{ .strip = strip, .scene = s.open.scene });
    s.pickLane(lane);
    // A click on a marked note takes all the marked ones along.
    if (kept) {
        ui.focus = .notes;
        put(ui, c.played[index].start);
        hold(ui, s, c.played[index].pitch, c.played[index].velocity);
        return begin(ui, s, c, .move, index, x, y);
    }
    grab(ui, s, index, .move, x, y, false);
}
/// The button that shows them.
pub fn showOthers(ui: *Ui, s: *Session) void {
    unmarkOthers(ui, s);
    ui.roll.others = !ui.roll.others;
    unmarkOthers(ui, s);
    ui.status = if (ui.roll.others) "The other clips of this row are in sight. Click a note of one to edit it. Moving and Delete take all marked notes." else "Only the open clip is in sight.";
}
pub fn gripHint(ui: *const Ui, s: *const Session, buf: []u8) ?[]const u8 {
    if (ui.tab != .clip or !ui.low or !clip.rolls(ui, s)) return null;
    const c = clipOf(s) orelse return null;
    const dragging = ui.drag == .notes and ui.drag.notes.how == .stretch and ui.drag.notes.clip == c.id;
    const i = if (dragging) ui.drag.notes.grabbed else ui.roll.hovered orelse return null;
    if (i >= c.count or c.played[i].lane != s.lane()) return null;
    if (!dragging and !ui.roll.on_edge) return "Drag to move or drag the right edge to resize. - and + change length. Hold Shift for fine edits.";
    const ticks = c.played[i].length;
    return style.print(buf, "Length  {d:.3} beats   {d} ticks    {s}", .{ fl(ticks) / beat, ticks, if (ui.fine) "Free resize" else "Shift for free resize" });
}
/// Where a marked note lies over another one of its key, the other gives way.
pub fn settle(s: *Session) void {
    const c = clipOf(s) orelse return;
    if (settleNotes(c, s.lane())) s.commit();
}
fn settleNotes(c: *Track.Clip, lane: usize) bool {
    var list: [most]Note = undefined;
    var count: usize = 0;
    var changed = false;
    for (c.notes()) |m| {
        var kept = m;
        const covered = for (c.notes()) |o| {
            if ((m.marked and m.lane == lane) or !(o.marked and o.lane == lane) or o.lane != m.lane or o.pitch != m.pitch) continue;
            if (o.expression.member.id != 0 or m.expression.member.id != 0) continue;
            if (m.start >= o.start and m.start < o.start + o.length) break true;
            if (m.start < o.start and m.start + kept.length > o.start) kept.length = o.start - m.start;
        } else false;
        changed = changed or covered or kept.length != m.length;
        if (covered) continue;
        list[count] = kept;
        count += 1;
    }
    if (changed) arrange(c, list[0..count]);
    return changed;
}

// What a controller does. Its cursor is where notes are pasted.
/// The note under the cursor: one that begins there, or else one that goes on there.
pub fn under(ui: *const Ui, s: *const Session, pitch: i32) ?usize {
    const c = clipOf(s) orelse return null;
    const at = ui.roll.at;
    var found: ?usize = null;
    for (c.notes(), 0..) |m, i| {
        if (m.lane != s.lane() or m.pitch != pitch or m.start >= at + stepOf(ui)) continue;
        if (m.start >= at) return i;
        if (m.start + m.length > at) found = i;
    }
    return found;
}
/// Writes one that is as long as a step.
pub fn add(ui: *Ui, s: *Session, pitch: u7, velocity: u7) ?usize {
    return addLength(ui, s, pitch, velocity, stepOf(ui));
}
pub fn addLength(ui: *Ui, s: *Session, pitch: u7, velocity: u7, length: u32) ?usize {
    const c = clipOf(s) orelse return null;
    const new = Note{ .start = ui.roll.at, .length = length, .lane = @intCast(s.lane()), .pitch = pitch, .velocity = velocity };
    if (!c.add(new)) {
        ui.status = full;
        return null;
    }
    s.commit();
    return for (c.notes(), 0..) |m, i| {
        if (std.meta.eql(m, new)) break i;
    } else null;
}
/// Marks a note and no other, lets it sound, and remembers how all of them were.
pub fn take(ui: *Ui, s: *Session, i: usize) void {
    const c = clipOf(s) orelse return;
    unmark(c);
    c.played[i].marked = true;
    @memcpy(ui.roll.base[0..c.count], c.notes());
    ui.roll.base_count = c.count;
    put(ui, c.played[i].start);
    hold(ui, s, c.played[i].pitch, c.played[i].velocity);
}
pub fn marked(s: *const Session) ?Note {
    const c = clipOf(s) orelse return null;
    return for (c.notes()) |m| {
        if (on(s, m)) break m;
    } else null;
}
pub fn remove(s: *Session, i: usize) void {
    const c = clipOf(s) orelse return;
    unmark(c);
    c.played[i].marked = true;
    erase(s);
}

// What the keys and the menus do.
pub fn erase(s: *Session) void {
    const c = clipOf(s) orelse return;
    var count: usize = 0;
    for (0..c.count) |i| {
        if (on(s, c.played[i])) continue;
        c.played[count] = c.played[i];
        count += 1;
    }
    c.count = count;
    s.commit();
}
/// All of the lane, or of its segment that is in sight.
pub fn all(ui: *Ui, s: *Session) void {
    const c = clipOf(s) orelse return;
    // Where the clips are stacked, all means all of them.
    if (ui.focus == .notes and ui.row.view.open(ui, s)) for (0..s.strips.items.len) |i| if (beside(ui, s, i)) |o| for (o.played[0..o.count]) |*m| {
        m.marked = m.lane == s.strips.items[i].keys;
    };
    const part = Segments.chosen(ui, s);
    for (c.played[0..c.count]) |*m| m.marked = m.lane == s.lane() and (part == null or m.start < c.length() and Segments.of(ui, s, m.start) == part.?);
}
pub fn none(s: *Session) void {
    if (clipOf(s)) |c| unmark(c);
}
/// Moves what is marked by steps of the grid and by keys, or else the place
/// where notes are pasted and what is in sight.
pub fn nudge(ui: *Ui, s: *Session, right: i32, up: i32) void {
    const c = clipOf(s) orelse return;
    const by: i64 = @as(i64, right) * (if (steps[ui.roll.step][1] > 1) steps[ui.roll.step][1] else shortest);
    if (!any(s) and !anyOthers(ui, s)) {
        put(ui, @intCast(std.math.clamp(ui.roll.at + by, 0, c.length() - 1)));
        return scroll(ui, s, up);
    }
    var list: [most]Note = undefined;
    @memcpy(list[0..c.count], c.notes());
    for (list[0..c.count]) |*m| if (on(s, m.*)) {
        const start = m.start + by;
        // In the key, one arrow is one step of the scale.
        const pitch = if (up == 0) m.pitch else fitted(ui, s, @as(i32, m.pitch) + up, up);
        // All of them or none.
        if (start < 0 or start >= c.length() or pitch < 0 or pitch > 127) return;
        m.start = @intCast(start);
        m.pitch = @intCast(pitch);
    };
    write(s, c, list[0..c.count]);
    settle(s);
    if (!carry(ui, s, by, up, false)) ui.status = "The notes of another clip have no room to move there.";
}

pub const Tool = enum { shorter, longer, quarters, offbeats, tresillo, clave, legato, reverse, humanize, third, fifth, octave };

pub fn toolKey(ui: *Ui, s: *Session, ch: u16, shift_held: bool) bool {
    const tool: Tool = switch (ch) {
        '-', '_' => .shorter,
        '=', '+' => .longer,
        '1' => .quarters,
        '2' => .offbeats,
        '3' => .tresillo,
        '4' => .clave,
        '5' => .legato,
        '6' => .reverse,
        '7' => .humanize,
        '8' => .third,
        '9' => .fifth,
        '0' => .octave,
        else => return false,
    };
    applyTool(ui, s, tool, shift_held);
    return true;
}

pub fn pressTool(ui: *Ui, s: *Session, tool: Tool) void {
    applyTool(ui, s, tool, ui.fine);
}

pub fn nextPage(ui: *Ui) void {
    ui.roll.page = switch (ui.roll.page) {
        .stabs => .edit,
        .edit => .add,
        .add => .stabs,
    };
}

fn applyTool(ui: *Ui, s: *Session, tool: Tool, fine: bool) void {
    const c = clipOf(s) orelse return;
    if (ui.drag == .notes) return;
    switch (tool) {
        .legato, .third, .fifth, .octave => if (Ui.Chrono.rhythmOnly(s, s.open.strip)) return,
        else => {},
    }
    ui.focus = .notes;
    const first = marked(s) orelse {
        ui.status = if (c.sequencer) "Select played notes first. TO NOTES makes the sequencer editable." else "Select notes in the piano roll first.";
        return;
    };
    switch (tool) {
        .shorter, .longer => resizeSelected(ui, s, c, tool == .longer, fine),
        // Relative sixteenths. Keep the selected attack even for offbeats.
        .quarters => stabs(ui, s, c, first.start, &.{ 4, 8, 12 }),
        .offbeats => stabs(ui, s, c, first.start, &.{ 2, 6, 10, 14 }),
        .tresillo => stabs(ui, s, c, first.start, &.{ 6, 12 }),
        .clave => stabs(ui, s, c, first.start, &.{ 3, 6, 10, 12 }),
        .legato => legato(ui, s, c),
        .reverse => mirror(ui, s, c),
        .humanize => loosen(ui, s, c, fine),
        .third, .fifth, .octave => stack(ui, s, c, tool, fine),
    }
}

fn sameVoice(a: Note, b: Note) bool {
    if (a.lane != b.lane) return false;
    const x = a.expression.member;
    const y = b.expression.member;
    if (x.id != 0 and y.id != 0) return x.channel == y.channel or x.id == y.id;
    return a.pitch == b.pitch;
}

/// Leave the starts and the normalized MPE points exactly where they are.
/// A length command never erases the next attack of the same voice.
fn resizeSelected(ui: *Ui, s: *Session, c: *Track.Clip, longer: bool, fine: bool) void {
    const by = if (fine or gridOf(ui) == 1) shortest else gridOf(ui);
    var changed = false;
    for (c.played[0..c.count]) |*m| {
        if (!on(s, m.*)) continue;
        const was = m.length;
        if (longer) {
            var end: u32 = @intCast(c.length());
            for (c.notes()) |other| {
                if (other.start <= m.start or !sameVoice(m.*, other)) continue;
                end = @min(end, other.start);
                break;
            }
            m.length = @max(was, @min(was + by, end -| m.start));
        } else m.length = @min(was, @max(shortest, was -| by));
        changed = changed or m.length != was;
    }
    if (changed) s.commit();
    ui.status = if (!changed) "Selected notes are at their length limit." else if (fine or gridOf(ui) == 1) "Length changed by 15 ticks." else "Length changed by one grid step. Hold Shift for 15 ticks.";
}

/// Build the entire rhythm before publishing it. A strummed chord keeps its
/// offsets, dynamics and immutable gesture slices in this clip's MPE bank.
fn stabs(ui: *Ui, s: *Session, c: *Track.Clip, first: u32, offsets: []const u8) void {
    const last = offsets[offsets.len - 1];
    const step = Track.ticks_per_step;
    var selected: usize = 0;
    for (c.notes(), 0..) |m, i| if (on(s, m)) {
        if (m.start - first >= beat / 2) {
            ui.status = "Select one chord with its starts less than an eighth note apart.";
            return;
        }
        for (c.notes()[0..i]) |earlier| if (on(s, earlier) and sameVoice(m, earlier)) {
            ui.status = "Select one attack per pitch or MPE voice.";
            return;
        };
        if (m.start + @as(u32, last) * step >= c.length()) {
            ui.status = "The full rhythm needs more room. Lengthen the clip or move the chord earlier.";
            return;
        }
        selected += 1;
    };
    if (c.count + selected * offsets.len > most) {
        ui.status = "The full rhythm exceeds this clip's note capacity.";
        return;
    }
    var list: [most]Note = undefined;
    @memcpy(list[0..c.count], c.notes());
    var count = c.count;
    for (c.notes(), 0..) |m, i| {
        if (!on(s, m)) continue;
        list[i].length = @min(m.length, @as(u32, offsets[0]) * step);
        for (offsets, 0..) |offset, j| {
            var hit = m;
            hit.start += @as(u32, offset) * step;
            const next = if (j + 1 < offsets.len) offsets[j + 1] else 16;
            const limit = @min(@as(u32, next - offset) * step, @as(u32, @intCast(c.length())) - hit.start);
            hit.length = @min(m.length, limit);
            for (c.notes()) |other| {
                if (other.start >= hit.start + hit.length) break;
                if (on(s, other) or other.start + other.length <= hit.start or !sameVoice(hit, other)) continue;
                ui.status = "That rhythm would cover another note. Move the chord or clear the destination first.";
                return;
            }
            list[count] = hit;
            count += 1;
        }
    }
    write(s, c, list[0..count]);
    put(ui, first);
    ui.status = "Stabs selected. Use - or + to adjust their lengths together.";
}

/// Notes that begin this close together are one chord, also if it is strummed.
const strum = beat / 8;
/// Each chord lasts until the next one, and the last until the clip ends. A chord by
/// itself lasts until whatever comes next on its lane.
fn legato(ui: *Ui, s: *Session, c: *Track.Clip) void {
    const long: u32 = @intCast(c.length());
    var heads: [most]u32 = undefined;
    var n: usize = 0;
    for (c.notes()) |m| if (on(s, m) and m.start < long and (n == 0 or m.start - heads[n - 1] >= strum)) {
        heads[n] = m.start;
        n += 1;
    };
    var last = long;
    if (n == 1) for (c.notes()) |m| if (m.lane == s.lane() and m.start >= heads[0] + strum) {
        last = @min(last, m.start);
        break;
    };
    var changed = false;
    var k: usize = 0;
    for (c.played[0..c.count], 0..) |*m, i| {
        if (!on(s, m.*) or m.start >= long) continue;
        while (k + 1 < n and heads[k + 1] <= m.start) k += 1;
        var end = if (k + 1 < n) heads[k + 1] else last;
        for (c.notes()[i + 1 ..]) |other| if (other.start > m.start and sameVoice(m.*, other)) {
            end = @min(end, other.start);
            break;
        };
        changed = changed or m.length != end - m.start;
        m.length = end - m.start;
    }
    if (changed) s.commit();
    ui.status = if (changed) "Each note now lasts until the next one." else "These notes last until the next one already.";
}

/// Back to front, within the time that the marked notes take up. On drums the hits
/// trade places, for their lengths say little. Elsewhere the ends become the starts.
fn mirror(ui: *Ui, s: *Session, c: *Track.Clip) void {
    const long: u32 = @intCast(c.length());
    const drums = s.lane() == Track.drum_lane;
    var lo: u32 = long;
    var hi: u32 = 0;
    for (c.notes()) |m| if (on(s, m) and m.start < long) {
        lo = @min(lo, m.start);
        hi = @max(hi, if (drums) m.start else @min(long, m.start + m.length));
    };
    var list: [most]Note = undefined;
    @memcpy(list[0..c.count], c.notes());
    var changed = false;
    for (list[0..c.count]) |*m| if (on(s, m.*) and m.start < long) {
        const was = m.start;
        if (!drums) m.length = @min(long, m.start + m.length) - m.start;
        m.start = lo + hi - if (drums) m.start else m.start + m.length;
        m.length = @min(m.length, long - m.start);
        changed = changed or m.start != was;
    };
    if (!changed) {
        ui.status = "Select notes that begin at different times to reverse them.";
        return;
    }
    write(s, c, list[0..c.count]);
    settle(s);
    ui.status = "The selected notes run backwards. Again brings them back.";
}

/// Moves starts and velocities a little, each by another amount. It is written into
/// the notes, so that an export has the same as what was heard.
fn loosen(ui: *Ui, s: *Session, c: *Track.Clip, fine: bool) void {
    const long: i64 = c.length();
    const reach: i64 = if (fine) 6 else 12;
    const force: i64 = if (fine) 5 else 10;
    ui.roll.throws +%= 1;
    var dice = std.Random.DefaultPrng.init(@as(u64, ui.roll.throws) << 32 | c.id);
    const r = dice.random();
    var list: [most]Note = undefined;
    @memcpy(list[0..c.count], c.notes());
    const new = list[0..c.count];
    for (new, c.notes(), 0..) |*m, was, i| {
        if (!on(s, was) or was.start >= long) continue;
        // Two of the same voice never meet, wherever both of them go.
        var free = reach;
        for (c.notes(), 0..) |other, j| if (j != i and sameVoice(was, other)) {
            const apart: i64 = @intCast(@abs(@as(i64, other.start) - was.start));
            free = @min(free, @divFloor(@max(0, apart - 1), 2));
        };
        // Small steps are more likely than large ones.
        const by = @divTrunc(r.intRangeAtMost(i64, -free, free) + r.intRangeAtMost(i64, -free, free), 2);
        m.start = @intCast(std.math.clamp(was.start + by, 0, long - 1));
        const louder = @divTrunc(r.intRangeAtMost(i64, -force, force) + r.intRangeAtMost(i64, -force, force), 2);
        m.velocity = @intCast(std.math.clamp(was.velocity + louder, 1, 127));
    }
    // What did not overlap before does not do so now.
    for (new, c.notes(), 0..) |*m, was, i| {
        if (was.start + was.length <= long) m.length = @min(m.length, @as(u32, @intCast(long)) - m.start);
        for (new, c.notes(), 0..) |after, other, j| if (j != i and other.start >= was.start + was.length and sameVoice(was, other)) {
            m.length = @min(m.length, after.start - m.start);
        };
    }
    write(s, c, new);
    ui.status = if (fine) "Timing and velocity are slightly uneven now." else "Timing and velocity are uneven now. Hold Shift for half as much.";
}

/// How many semitones a third or a fifth is above or below a key. In the key of the
/// song it counts the letters of the scale, so that each note gets the one that fits.
fn interval(ui: *const Ui, s: *const Session, pitch: i32, tool: Tool, down: bool) i32 {
    const way: i32 = if (down) -1 else 1;
    const plain = way * @as(i32, switch (tool) {
        .third => 4,
        .fifth => 7,
        else => 12,
    });
    if (tool == .octave or !holds(ui, s)) return plain;
    const k = songKey(s);
    const letters = k.degrees();
    const class = @mod(pitch - k.tonic, 12);
    const at = for (letters, 0..) |d, i| {
        if (d == class) break @as(i32, @intCast(i));
    } else return fitted(ui, s, pitch + plain, way) - pitch;
    const to = at + way * @as(i32, if (tool == .third) 2 else 4);
    return letters[@intCast(@mod(to, 7))] + 12 * @divFloor(to, 7) - class;
}
/// Adds a note at an interval to each one that is marked. Those stay marked and the new
/// ones are not, so that a third and a fifth make a chord.
fn stack(ui: *Ui, s: *Session, c: *Track.Clip, tool: Tool, down: bool) void {
    if (s.lane() == Track.drum_lane) {
        ui.status = "Drums have no intervals. Choose another lane.";
        return;
    }
    var list: [most]Note = undefined;
    @memcpy(list[0..c.count], c.notes());
    var count = c.count;
    for (c.notes()) |m| {
        if (!on(s, m)) continue;
        const pitch = m.pitch + interval(ui, s, m.pitch, tool, down);
        if (pitch < 0 or pitch > 127) {
            ui.status = "There is no key that far up or down.";
            return;
        }
        const taken = for (list[0..count]) |o| {
            if (o.lane == m.lane and o.pitch == pitch and o.start < m.start + m.length and m.start < o.start + o.length) break true;
        } else false;
        if (taken) continue;
        if (count == list.len) {
            ui.status = full;
            return;
        }
        var new = m;
        new.pitch = @intCast(pitch);
        new.marked = false;
        // Its name, its word and its own bends belong to the other note.
        new.sign = .auto;
        new.sung = .{};
        new.expression = .{};
        list[count] = new;
        count += 1;
    }
    if (count == c.count) {
        ui.status = "Those notes are there already.";
        return;
    }
    write(s, c, list[0..count]);
    ui.status = if (down) "Added below. The notes you selected stay selected." else "Added above. Hold Shift to add below.";
}

/// Keeps what is marked, for `paste`. False if nothing is.
pub fn copy(ui: *Ui, s: *const Session) bool {
    const c = clipOf(s) orelse return false;
    const n = &ui.roll;
    if (!any(s)) return false;
    n.shelf_count = 0;
    n.copied = c.gestures;
    var first: u32 = 0;
    for (c.notes()) |m| if (on(s, m)) {
        // They are in order.
        if (n.shelf_count == 0) first = m.start;
        n.shelf[n.shelf_count] = m;
        n.shelf[n.shelf_count].start -= first;
        n.shelf_count += 1;
    };
    n.lead = if (Segments.chosen(ui, s)) |i| first -| Segments.start(ui, s, i) else 0;
    return true;
}
/// Puts the copied notes where the mouse was last, on the lane of the keys. In a
/// segment that was just chosen, they lie as they did in their own.
pub fn paste(ui: *Ui, s: *Session) void {
    const c = clipOf(s) orelse return;
    const n = &ui.roll;
    unmark(c);
    var list: [most]Note = undefined;
    @memcpy(list[0..c.count], c.notes());
    var count = c.count;
    const to = n.at + if (n.whole) n.lead else 0;
    for (n.shelf[0..n.shelf_count]) |m| {
        if (to + m.start >= c.length()) break;
        if (count == list.len) {
            ui.status = full;
            break;
        }
        list[count] = m;
        list[count].start += to;
        if (!c.gestures.put(list[0..count], &list[count].expression, &m.expression.read(&n.copied))) {
            ui.status = "The clip has no more room for per-note gestures.";
            break;
        }
        list[count].lane = @intCast(s.lane());
        count += 1;
    }
    write(s, c, list[0..count]);
    settle(s);
}
/// The marked notes once more, right behind themselves.
pub fn duplicate(ui: *Ui, s: *Session) void {
    const c = clipOf(s) orelse return;
    const n = &ui.roll;
    if (!copy(ui, s)) return;
    var first: u32 = std.math.maxInt(u32);
    var end: u32 = 0;
    for (c.notes()) |m| if (on(s, m)) {
        first = @min(first, m.start);
        end = @max(end, m.start + m.length);
    };
    // In whole steps of the grid, so that the rhythm goes on.
    const by = steps[n.step][1];
    const at = first + (end - first + by - 1) / by * by;
    if (at >= c.length()) {
        ui.status = "The clip ends here. Make it longer first.";
        return;
    }
    put(ui, at);
    paste(ui, s);
}
/// Writes down what the sequencer plays, so that every note can be changed.
pub fn freeze(ui: *Ui, s: *Session) void {
    const c = clipOf(s) orelse return;
    const long = c.length();
    const pass = clip.passOf(s, c);
    unmark(c);
    for (ui.work.sequenceAt(c, pass, clip.songOrigin(s))) |m| {
        const start = m.tick - pass * long;
        if (start < 0 or start >= long) continue;
        if (!c.add(.{ .start = @intCast(start), .length = @intCast(std.math.clamp(m.end - m.tick, 1, long)), .lane = @intCast(m.lane), .pitch = m.pitch, .velocity = m.velocity })) {
            ui.status = "Only the first notes fit into this clip.";
            break;
        }
    }
    c.sequencer = false;
    c.version +%= 1;
    s.commit();
}

pub const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
pub fn dark(pitch: i32) bool {
    return switch (@mod(pitch, 12)) {
        1, 3, 6, 8, 10 => true,
        else => false,
    };
}
/// The drum rack that hears the drums of the open track.
pub fn kitOf(s: *const Session) ?*const Module {
    var room: [Session.longest]u32 = undefined;
    for (s.instrument(s.open.strip, &room)) |id| {
        const m = s.patch.find(id).?;
        if (m.kind == .drums) return m;
    }
    return null;
}
/// The notes of the chords of the song are lit, so that it can be seen what fits.
fn drawChords(ui: *Ui, s: *const Session, f: Area, k: clip.Scale, long: i64, what: enum { notes, names }) void {
    const g = &ui.screen;
    const Harmony = Ui.Chords.Harmony;
    var room: [Harmony.most]@import("theory").write.At = undefined;
    const list = Ui.Score.visibleChords(s, @intCast(long), &room);
    const its = Ui.Score.rowKey(s) orelse Ui.Score.keyOf(s);
    var behind = f.x;
    for (list, 0..) |x, i| {
        const from = @max(f.x, @divFloor(k.x(fl(x.at)), 2));
        const to = @min(f.x + f.w, @divFloor(k.x(if (i + 1 < list.len) fl(list[i + 1].at) else @floatFromInt(long)), 2));
        if (to <= from) continue;
        const color = Ui.Chords.colorOf(x.chord, its);
        if (what == .notes) {
            const bits = x.chord.mask();
            var pitch = ui.roll.low;
            while (pitch < 128 and pitch <= ui.roll.low + rows(f)) : (pitch += 1) if (bits >> @intCast(@mod(pitch, 12)) & 1 != 0) g.tint(from, yOf(f, ui.roll.low, pitch), to - from, row - 1, color, if (@mod(pitch, 12) == x.chord.root) 52 else 30);
            continue;
        }
        var buf: [@import("theory").Chord.longest]u8 = undefined;
        const says = x.chord.text(its, &buf);
        if (from + 4 < behind) continue;
        g.text(.small, from + 4, f.y + 1, color, says);
        behind = from + 8 + Screen.measure(.small, says, 0);
    }
}
pub fn draw(ui: *Ui, s: *const Session, c: *const Track.Clip) void {
    const g = &ui.screen;
    const n = &ui.roll;
    const p = shape(ui, s);
    const f = p.field;
    const k = clip.scale(ui, s);
    const lane = s.lane();
    const long = c.length();
    const color = style.lanes[lane];
    drawKeys(ui, s, f, color);
    ui.within(f);
    var pitch = n.low;
    while (pitch < 128 and pitch <= n.low + rows(f)) : (pitch += 1) {
        const y = yOf(f, n.low, pitch);
        g.rect(f.x, y, f.w, row, if (dark(pitch)) style.deep else style.panel);
        if (holds(ui, s)) {
            const k_ = songKey(s);
            if (!k_.has(@intCast(@mod(pitch, 12)))) g.tint(f.x, y, f.w, row, 0, 150) else if (@mod(pitch, 12) == k_.tonic) g.tint(f.x, y, f.w, row, style.teal, 22);
        }
        if (@mod(pitch, 12) == 0) g.rect(f.x, y + row - 1, f.w, 1, style.edge);
    }
    if (lane != Track.drum_lane) drawChords(ui, s, f, k, long, .notes);
    clip.lines(ui, s, f, stepOf(ui));
    if (lane != Track.drum_lane) drawChords(ui, s, f, k, long, .names);
    ui.hit(f.x, f.y, f.w, f.h, .notes);
    // What the sequencer adds, and the other lanes, stay behind.
    const pass = clip.passOf(s, c);
    if (c.sequencer) for (ui.work.sequenceAt(c, pass, clip.songOrigin(s))) |m| {
        shade(ui, f, k, m.pitch, m.tick - pass * long, @min(long, m.end - pass * long), style.lanes[m.lane], if (m.lane == lane) 3 else 2);
    };
    for (c.notes()) |m| if (m.lane != lane) shade(ui, f, k, m.pitch, m.start, m.start + m.length, style.lanes[m.lane], 2);
    drawBeside(ui, s, f, k);
    const end = @divFloor(k.x(@floatFromInt(long)), 2);
    if (end < f.x + f.w) g.tint(@max(f.x, end), f.y, f.x + f.w - @max(f.x, end), f.h, style.back, 150);
    const at = s.where();
    for (c.notes(), 0..) |m, i| if (m.lane == lane) {
        const y = yOf(f, n.low, m.pitch);
        const bounds = Bounds.of(k, &m);
        const x = bounds.x;
        const w = bounds.w;
        const now = if (at) |t| @mod(t, @as(f64, @floatFromInt(long))) else -1;
        const sounds = now >= fl(m.start) and now < fl(m.start + m.length);
        const body = if (m.start >= long) style.edge else if (sounds) 0xffffff else Screen.mix(style.panel, color, 70 + @as(u32, m.velocity), 197);
        g.fine(x, y * 2 + 1, w, row * 2 - 3, if (m.marked) 0xffffff else Screen.mix(body, 0, 1, 3));
        g.fine(x + 2, y * 2 + 3, w - 4, row * 2 - 7, if (m.marked) Screen.mix(body, 0xffffff, 1, 3) else body);
        const left = @divFloor(x, 2);
        const right = @min(bounds.right(), f.x + f.w);
        if (right <= left) continue;
        const wide = right - left;
        ui.hit(left, y, wide, row, .{ .note = i });
        const writes = ui.typing == .sung and m.marked;
        if (m.sung.on() or writes) {
            // What is sung stands over its note.
            var room: [@import("../../rack/label.zig").room + 1]u8 = undefined;
            const says = if (writes) style.print(&room, "{s}_", .{ui.text.text()}) else m.sung.text();
            if (writes) g.rect(left - 2, y - 13, Screen.measure(.small, says, 0) + 5, 13, style.raised);
            g.text(.small, left + 1, y - 13, if (writes) style.cv else if (m.marked) style.bright else Screen.mix(style.panel, style.bright, 3, 4), if (writes) says else style.fit(says, style.small(@max(wide + 12, 20))));
        }
        // Leave the centre for moving even a very short note. The extra
        // reach on the right yields to the next note drawn on this key.
        const tip = std.math.clamp(@divTrunc(wide * 2, 5), 1, 9);
        ui.hit(right - tip, y, tip + 5, row, .{ .note_end = i });
        const dragging = ui.drag == .notes and ui.drag.notes.how == .stretch and ui.drag.notes.clip == c.id;
        const show_grip = if (dragging) ui.drag.notes.grabbed == i else ui.drag == .none and n.hovered == i;
        if (show_grip and wide >= 3) {
            const active = dragging or n.on_edge;
            const ink: u32 = if (active) style.cv else style.bright;
            // Contrast against the selected border as well as white playback.
            const handle = @min(wide, if (active) @as(i32, 5) else 4);
            g.rect(right - handle, y, handle, row, style.deep);
            g.rect(right - handle + 1, y + 1, handle - 2, row - 2, ink);
            if (active) {
                g.rect(right - handle, y - 1, handle, 1, ink);
                g.rect(right - handle, y + row, handle, 1, ink);
            }
        }
    };
    if (ui.drag == .notes and ui.drag.notes.how == .band) {
        const d = ui.drag.notes;
        const x = @divFloor(k.x(d.tick), 2);
        const y = d.y + (n.low - d.low) * row;
        const w: i32 = @intCast(@abs(d.to_x - x));
        const h: i32 = @intCast(@abs(d.to_y - y));
        if (w > 1 and h > 1) {
            g.tint(@min(x, d.to_x), @min(y, d.to_y), w, h, style.bright, 24);
            g.frame(@min(x, d.to_x), @min(y, d.to_y), w, h, style.bright);
        }
    } else if (ui.focus == .notes) g.fine(k.x(fl(n.at)), f.y * 2, 2, f.h * 2, style.cv);
    if (Control.cursor(ui, s)) |key| {
        const x = k.x(fl(n.at));
        const w = k.x(fl(n.at + stepOf(ui))) - x;
        const y = yOf(f, n.low, key) * 2;
        // A cross of light leads the eye to it from both edges.
        g.tint(f.x, @divTrunc(y, 2), f.w, row, style.cv, 26);
        g.tint(@divFloor(x, 2), f.y, @max(1, @divTrunc(w, 2)), f.h, style.cv, 26);
        for ([_][4]i32{ .{ x - 3, y - 3, w + 6, 4 }, .{ x - 3, y + row * 2 - 2, w + 6, 4 }, .{ x - 3, y - 3, 4, row * 2 + 5 }, .{ x + w - 1, y - 3, 4, row * 2 + 5 } }) |b| g.fine(b[0], b[1], b[2], b[3], style.cv);
    }
    clip.drawHead(ui, s, f);
    if (p.strip) |z| if (shownAxis(ui, s, c)) |axis| {
        gestures(ui, s, c, z, k, axis);
    } else if (ui.curve.shows != null) wheels.draw(ui, s, c) else {
        ui.within(z);
        g.rect(z.x, z.y, z.w, z.h, style.deep);
        clip.lines(ui, s, z, stepOf(ui));
        for (c.notes(), 0..) |m, i| if (m.lane == lane) {
            const x = k.x(fl(m.start));
            const h = @divTrunc(@as(i32, m.velocity) * (z.h - 5), 127);
            const shown = if (m.marked) 0xffffff else color;
            g.fine(x, (z.y + z.h - h) * 2, 2, h * 2, shown);
            g.fine(x - 3, (z.y + z.h - h) * 2 - 4, 8, 7, shown);
            ui.hit(@divFloor(x, 2) - 3, z.y, 8, z.h, .{ .velocity = i });
        };
        ui.whole();
        var buf: [8]u8 = undefined;
        const held = if (ui.drag == .notes and ui.drag.notes.how == .velocity and ui.drag.notes.grabbed < c.count) &c.played[ui.drag.notes.grabbed] else null;
        wheels.drawName(ui, s, c, z, if (held) |m| style.print(&buf, "{d}", .{m.velocity}) else null);
    };
    ui.whole();
}
/// The notes of the other clips of the row, each as an outline in the colour of its
/// lane. Marked ones go along while the mouse moves notes.
fn drawBeside(ui: *Ui, s: *const Session, f: Area, k: clip.Scale) void {
    const g = &ui.screen;
    const n = &ui.roll;
    const moving = ui.drag == .notes and ui.drag.notes.how == .move;
    for (0..s.strips.items.len) |i| {
        const c = beside(ui, s, i) orelse continue;
        for (c.notes(), 0..) |m, j| {
            const lit = litOn(s, i, m);
            const along = lit and moving;
            const start = fl(m.start) + if (along) @as(f64, @floatFromInt(n.by_ticks)) else 0;
            const pitch = @as(i32, m.pitch) + if (along) n.by_keys else 0;
            const x = k.x(start);
            const w = @max(6, k.x(start + fl(m.length)) - x - 1);
            const y = yOf(f, n.low, pitch);
            const ink: u32 = if (lit) 0xffffff else Screen.mix(style.panel, style.lanes[m.lane], 5, 8);
            g.fine(x, y * 2 + 2, w, 2, ink);
            g.fine(x, y * 2 + row * 2 - 4, w, 2, ink);
            g.fine(x, y * 2 + 2, 2, row * 2 - 5, ink);
            g.fine(x + w - 2, y * 2 + 2, 2, row * 2 - 5, ink);
            const left = @divFloor(x, 2);
            const wide = @divFloor(w + 1, 2);
            if (left + wide > f.x and left < f.x + f.w) ui.hit(left, y, wide, row, .{ .ghost = .{ @intCast(i), @intCast(j) } });
        }
    }
}
/// The keys at the side. On the lane of the drums they say what is on the pad.
fn drawKeys(ui: *Ui, s: *const Session, f: Area, color: u32) void {
    const g = &ui.screen;
    const n = &ui.roll;
    const kit = if (s.lane() == Track.drum_lane) kitOf(s) else null;
    const x = f.x - keys_w;
    const cursor = Control.cursor(ui, s);
    // Above the keys: hold to the key of the song, and show the other clips of the row.
    if (!Ui.Chrono.rhythmOnly(s, s.open.strip)) ui.small(x, f.y - 19, 23, 17, "KEY", if (n.keyed) style.teal else style.dim, n.keyed, .in_key);
    ui.small(x + 25, f.y - 19, 23, 17, "ROW", if (n.others) style.teal else style.dim, n.others, .others);
    ui.within(.{ .x = x, .y = f.y, .w = keys_w, .h = f.h });
    ui.hit(x, f.y, keys_w, f.h, .piano);
    var pitch = n.low;
    while (pitch < 128 and pitch <= n.low + rows(f)) : (pitch += 1) {
        const y = yOf(f, n.low, pitch);
        const sounds = n.held == @as(?u7, @intCast(pitch)) or cursor == pitch;
        const black = dark(pitch);
        if (kit) |m| {
            const synth = s.patch.onPad(m.id, @intCast(Drum.padFor(m, @intCast(pitch))));
            var caption: [16]u8 = undefined;
            g.rect(x, y, keys_w - 2, row - 1, if (sounds) color else if (synth != null) style.raised else style.deep);
            if (synth) |d| g.center(.small, x + keys_w / 2 - 1, y + row / 2, if (sounds) style.back else style.bright, style.fit(panel.compactPad(d, &caption), style.small(keys_w - 4)), 0);
            continue;
        }
        // Black keys are black in every skin.
        const lit = g.dyed(color);
        const skin = g.bare();
        defer g.ink = skin;
        g.rect(x, y, keys_w - 2, row - 1, if (sounds) lit else if (black) 0x1b1e28 else 0xb8bfd2);
        var buf: [8]u8 = undefined;
        if (@mod(pitch, 12) == 0 or sounds) g.text(.small, x + 4, y - 1, if (black and !sounds or sounds and Screen.Ink.contrast(lit, style.back) < 4.5) style.bright else style.back, style.print(&buf, "{s}{d}", .{ names[@intCast(@mod(pitch, 12))], @divFloor(pitch, 12) - 1 }));
    }
}
fn shade(ui: *Ui, f: Area, k: clip.Scale, pitch: u7, from: i64, to: i64, color: u32, much: u32) void {
    const x = k.x(@floatFromInt(from));
    ui.screen.fine(x, yOf(f, ui.roll.low, pitch) * 2 + 2, @max(4, k.x(@floatFromInt(to)) - x - 1), row * 2 - 5, Screen.mix(style.panel, color, much, 8));
}

const Mpe = Track.Mpe;
pub const axes = [_][]const u8{ "PITCH", "PRESS", "TIMBRE", "SLIDE", "RELEASE" };
pub fn expressive(s: *const Session, c: *const Track.Clip) bool {
    if (s.strip().source.zone.mode != .off) return true;
    for (c.notes()) |*n| if (n.lane == s.lane() and n.expression.member.id != 0) return true;
    return false;
}
pub fn shownAxis(ui: *const Ui, s: *const Session, c: *const Track.Clip) ?u3 {
    return if (ui.curve.shows == null and ui.roll.expression != null and expressive(s, c)) ui.roll.expression else null;
}
/// Reserve a free channel over this note's full duration. Never silently bend
/// another key when converting ordinary notes to MPE in the editor.
fn assign(c: *const Track.Clip, n: *const Note, zone: Mpe.Zone) ?Mpe.Member {
    var used: u16 = 0;
    var id: u21 = 1;
    for (c.notes()) |*m| {
        const member = m.expression.member;
        if (member.id == 0) continue;
        id = @max(id, member.id +| 1);
        if (m.start < n.start + n.length and n.start < m.start + m.length) used |= @as(u16, 1) << member.channel;
    }
    if (id == std.math.maxInt(u21)) {
        id = 1;
        find: while (true) : (id += 1) {
            for (c.notes()) |*m| if (m.expression.member.id == id) continue :find;
            break;
        }
    }
    // The one that has been quiet for the longest time. Notes in a row on one channel
    // would end each other while the pedal holds them.
    var best: ?u4 = null;
    var quiet: u64 = 0;
    for (0..zone.members) |i| {
        const ch = zone.channel(@intCast(i));
        if (used >> ch & 1 != 0) continue;
        var until: u64 = 0;
        for (c.notes()) |*m| if (m.expression.member.id != 0 and m.expression.member.channel == ch and m.start < n.start) {
            until = @max(until, @as(u64, m.start) + m.length);
        };
        if (best != null and until >= quiet) continue;
        best = ch;
        quiet = until;
    }
    return .{ .id = id, .channel = best orelse return null, .range = zone.range };
}
pub fn drawGesture(ui: *Ui, s: *Session, index: usize, x: i32, y: i32, twice: bool) void {
    const c = clipOf(s) orelse return;
    const lane = shownAxis(ui, s, c) orelse return;
    if (index >= c.count or c.played[index].lane != s.lane()) return;
    const n = &c.played[index];
    ui.focus = .notes;
    if (!n.marked) {
        unmark(c);
        n.marked = true;
    }
    if (twice) {
        var curve = n.expression.read(&c.gestures);
        if (lane == 4) curve.release = 0 else curve.clear(Mpe.axes[lane]);
        if (!c.gestures.put(c.played[0..c.count], &n.expression, &curve)) return;
        s.commit();
        return;
    }
    begin(ui, s, c, .expression, index, x, y);
    paint(ui, s, c, index, clip.scale(ui, s).tickAt(x), y);
}
fn paint(ui: *Ui, s: *Session, c: *Track.Clip, index: usize, tick: f64, y: i32) void {
    const lane = shownAxis(ui, s, c) orelse return;
    const z = shape(ui, s).strip orelse return;
    if (index >= c.count) return;
    const n = &c.played[index];
    if (n.lane != s.lane()) return;
    const member = if (n.expression.member.id != 0) n.expression.member else assign(c, n, s.strip().source.zone) orelse {
        ui.status = "No free member channel for this note. Widen the MPE zone.";
        return;
    };
    const value = std.math.clamp(@as(f32, @floatFromInt(z.y + z.h - 3 - y)) / @as(f32, @floatFromInt(z.h - 6)), 0, 1);
    if (lane == 4) {
        n.expression.member = member;
        n.expression.release = @intFromFloat(@round(127 * value));
    } else {
        const axis = Mpe.axes[lane];
        const pos = Mpe.Gesture.fraction(tick - fl(n.start), fl(n.length));
        var curve = n.expression.read(&c.gestures);
        curve.member = member;
        curve.put(.{ .axis = axis, .at = pos, .value = @intFromFloat(@round(value * 16383)) });
        if (!c.gestures.put(c.played[0..c.count], &n.expression, &curve)) {
            ui.status = "The clip has no more room for per-note gestures.";
            return;
        }
    }
    s.commit();
}
fn height(z: Area, value: u14) f32 {
    return @as(f32, @floatFromInt(2 * (z.y + z.h - 3))) - @as(f32, @floatFromInt(2 * (z.h - 6))) * @as(f32, @floatFromInt(value)) / 16383;
}
fn gestures(ui: *Ui, s: *const Session, c: *const Track.Clip, z: Area, k: clip.Scale, lane: u3) void {
    const g = &ui.screen;
    ui.within(z);
    g.rect(z.x, z.y, z.w, z.h, style.deep);
    clip.lines(ui, s, z, stepOf(ui));
    if (lane == 0) g.rect(z.x, z.y + @divTrunc(z.h, 2), z.w, 1, style.edge);
    var channel: ?u4 = null;
    // Selected notes draw last and take the hit when several overlap.
    for ([_]bool{ false, true }) |selected| for (c.notes(), 0..) |*n, i| {
        if (n.lane != s.lane() or n.marked != selected) continue;
        const left = k.x(fl(n.start));
        const right = k.x(fl(n.start + n.length));
        if (left >= (z.x + z.w) * 2 or right < z.x * 2) continue;
        const color = if (selected) style.bright else style.lanes[s.lane()];
        const x0 = @divFloor(left, 2);
        const width = @max(2, @divFloor(right - left, 2));
        ui.hit(x0, z.y, width, z.h, .{ .expression = i });
        if (selected) {
            g.tint(x0, z.y, width, z.h, style.cv, 30);
            if (n.expression.member.id != 0) channel = n.expression.member.channel;
        }
        var x: f32 = @floatFromInt(left);
        var y = height(z, if (lane == 0) 8192 else 0);
        if (lane == 4) {
            y = height(z, @as(u14, n.expression.release) * 129);
        } else {
            var fresh = true;
            for (n.expression.points(&c.gestures)) |p| {
                if (p.axis != Mpe.axes[lane]) continue;
                const next: f32 = @floatFromInt(k.x(fl(n.start) + fl(n.length) * fl(p.at) / Mpe.last));
                const h = height(z, p.value);
                g.line(x, y, next, if (fresh) y else h, 2, color);
                g.fine(@as(i32, @intFromFloat(next)) - 3, @as(i32, @intFromFloat(h)) - 3, 6, 6, color);
                x = next;
                y = h;
                fresh = false;
            }
        }
        g.line(x, y, @floatFromInt(right), y, 2, color);
        g.fine(left, @intFromFloat(y - 2), 3, 5, color);
    };
    ui.whole();
    wheels.drawName(ui, s, c, z, null);
    if (z.h > 51) if (channel) |ch| {
        var buf: [8]u8 = undefined;
        g.text(.small, z.x - keys_w, z.y + 38, style.cv, style.print(&buf, "CH {d}", .{@as(u8, ch) + 1}));
    };
}
