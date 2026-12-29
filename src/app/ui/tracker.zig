//! The tracker: the notes of the open clip as rows of time and columns of voices,
//! written with the keys. It is a second way into the same notes that the piano roll
//! shows, not a sequencer of its own. With the keys on the drum lane of a track with a
//! drum rack, each column is a pad. Elsewhere eight columns take the notes of the lane
//! of the keys.
//!
//! Beside the key and the velocity, a cell says how late in its row a note begins, how
//! long it is, how often it plays, how many hits it is rolled into, and for a sampler
//! where in the sound it begins and which way it runs.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const Module = @import("../../rack/module.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const clip = @import("clip.zig");
const notes = @import("notes.zig");
const Area = style.Area;
const Note = Track.Clip.Played;

const beat = 4 * Track.ticks_per_step;
/// What a row can be, and how many of them make a beat.
const sizes = [_]struct { name: []const u8, per_beat: u32 }{
    .{ .name = "1/16", .per_beat = 4 },
    .{ .name = "1/32", .per_beat = 8 },
    .{ .name = "1/16 T", .per_beat = 6 },
    .{ .name = "1/8 T", .per_beat = 3 },
    .{ .name = "1/8", .per_beat = 2 },
};
/// The columns of a track that is no drum rack.
pub const voices = 8;
const most_columns = @max(voices, Drum.pads);

pub const Field = enum { note, vel, delay, length, chance, repeats, offset, backwards, condition, chance_group };
const fields = std.enums.values(Field);
/// How many letters each one is wide, what stands above it, and what it says.
const shapes = std.enums.EnumArray(Field, struct { wide: i32, head: []const u8, says: []const u8 }).init(.{
    .note = .{ .wide = 3, .head = "KEY", .says = "A to ; write. Z, X: octave." },
    .vel = .{ .wide = 3, .head = "VEL", .says = "Velocity, 1 to 127." },
    .delay = .{ .wide = 2, .head = "DL", .says = "How late in its row, 0 to 99." },
    .length = .{ .wide = 3, .head = "LEN", .says = "Length in rows." },
    .chance = .{ .wide = 3, .head = "CHN", .says = "Plays this many times in 100." },
    .repeats = .{ .wide = 2, .head = "RT", .says = "Hits spread over its length." },
    .offset = .{ .wide = 2, .head = "OF", .says = "Sampler start, 0 to 99." },
    .condition = .{ .wide = 3, .head = "CYC", .says = "Loop condition, 0 for every pass." },
    .chance_group = .{ .wide = 1, .head = "G", .says = "Shared probability group 1 to 7, 0 for independent." },
    .backwards = .{ .wide = 1, .head = "<", .says = "1: a sampler runs backwards." },
});

pub const State = struct {
    /// Instead of the rest of the clip view.
    on: bool = false,
    size: usize = 0,
    /// The cursor.
    row: u32 = 0,
    column: usize = 0,
    field: Field = .note,
    /// The first row and column in sight.
    top: u32 = 0,
    left: usize = 0,
    /// How many rows the cursor goes down after a note.
    step: u32 = 1,
    /// The rows go along while the clip plays.
    follow: bool = true,
    /// What has been typed into the field under the cursor.
    typed: ?u32 = null,
    /// The key that sounds while one is held down.
    held: ?u7 = null,
    /// A cell that was copied.
    shelf: ?Note = null,
    copied: Track.Mpe.Gesture = .{},
    /// What the wheel has turned since the last whole row.
    turned: i32 = 0,
};

const row_h = 13;
const letter = 6;
const number_w = 30;

fn openClip(s: *const Session) ?*Track.Clip {
    return if (s.slot()) |n| &n.clip else null;
}
/// The drum rack whose pads are the columns on this lane.
pub fn drumKit(s: *const Session) ?*const Module {
    return if (s.lane() == Track.drum_lane) notes.kitOf(s) else null;
}
pub fn drums(s: *const Session) bool {
    return drumKit(s) != null;
}
pub const alias_warning = "Load a sound on this pad first. This kit uses GM aliases.";
fn canWrite(ui: *Ui, rack: ?*const Module) bool {
    const kit = rack orelse return true;
    const pad = ui.tracker.column;
    if (Drum.padFor(kit, @intCast(Drum.first_key + pad)) == pad) return true;
    ui.status = alias_warning;
    ui.tracker.typed = null;
    return false;
}
pub fn columns(s: *const Session) usize {
    return if (drums(s)) Drum.pads else voices;
}
fn laneOf(s: *const Session) u2 {
    return @intCast(s.lane());
}
/// Ticks of a row.
pub fn rowTicks(ui: *const Ui) u32 {
    return beat / sizes[ui.tracker.size].per_beat;
}
pub fn sizeName(ui: *const Ui) []const u8 {
    return sizes[ui.tracker.size].name;
}
pub fn rows(ui: *const Ui, c: *const Track.Clip) u32 {
    return @intCast(@divTrunc(c.length() + rowTicks(ui) - 1, rowTicks(ui)));
}
fn first(kit: bool) Field {
    return if (kit) .vel else .note;
}
/// Keeps the cursor inside of what there is.
pub fn settle(ui: *Ui, s: *const Session) void {
    const t = &ui.tracker;
    const c = openClip(s) orelse return;
    t.row = @min(t.row, rows(ui, c) -| 1);
    t.column = @min(t.column, columns(s) - 1);
    t.left = @min(t.left, t.column);
    const low = first(drums(s));
    if (@backingInt(t.field) < @backingInt(low)) t.field = low;
}

/// The notes of one row, by their column, and where more are than can be seen.
const Line = struct {
    at: [most_columns]?usize = @splat(null),
    more: [most_columns]bool = @splat(false),
};
fn lineOf(ui: *const Ui, s: *const Session, rack: ?*const Module, c: *const Track.Clip, row: u32) Line {
    const by = rowTicks(ui);
    const kit = rack != null;
    const lane = laneOf(s);
    var line = Line{};
    // The first note of the row, as they are in the order of their start.
    var low: usize = 0;
    var high = c.count;
    while (low < high) {
        const mid = (low + high) / 2;
        if (c.played[mid].start < row * by) low = mid + 1 else high = mid;
    }
    for (c.notes()[low..], low..) |n, i| {
        if (n.start >= (row + 1) * by) break;
        if (n.lane != lane) continue;
        var column: usize = if (kit) Drum.padFor(rack.?, n.pitch) else n.voice;
        // A column that is taken hands the note on to the next one.
        if (!kit) for (0..voices) |k| {
            const there = (n.voice + k) % voices;
            if (line.at[there] == null) {
                column = there;
                break;
            }
        };
        if (line.at[column] == null) line.at[column] = i else line.more[column] = true;
    }
    return line;
}
/// The note under the cursor.
pub fn chosen(ui: *const Ui, s: *const Session) ?usize {
    const c = openClip(s) orelse return null;
    return lineOf(ui, s, drumKit(s), c, ui.tracker.row).at[ui.tracker.column];
}

pub fn noteHere(ui: *const Ui, s: *const Session) ?Note {
    return openClip(s).?.played[chosen(ui, s) orelse return null];
}

pub fn maximum(n: Field, by: u32) u32 {
    return switch (n) {
        .note => 127,
        .vel => 127,
        .delay, .offset => 99,
        .length => @intCast(Track.Clip.max_steps * Track.ticks_per_step / by),
        .chance => 100,
        .repeats => 16,
        .condition => Note.conditions.len - 1,
        .chance_group => 7,
        .backwards => 1,
    };
}
pub fn valueOf(by: u32, n: Note, field: Field) u32 {
    return switch (field) {
        .note => n.pitch,
        .vel => n.velocity,
        .delay => (n.start % by) * 100 / by,
        .length => @max(1, (n.length + by / 2) / by),
        .chance => n.chance,
        .repeats => n.repeats,
        .offset => n.offset,
        .condition => n.condition,
        .chance_group => n.chance_group,
        .backwards => @intFromBool(n.backwards),
    };
}
pub fn set(by: u32, n: *Note, field: Field, value: u32) void {
    const v = @min(value, maximum(field, by));
    switch (field) {
        .note => n.pitch = @intCast(v),
        .vel => n.velocity = @intCast(@max(1, v)),
        .delay => n.start = n.start / by * by + (v * by + 99) / 100,
        .length => n.length = @max(1, v) * by,
        .chance => n.chance = @intCast(@max(1, v)),
        .repeats => n.repeats = @intCast(@max(1, v)),
        .offset => n.offset = @intCast(v),
        .condition => n.condition = @intCast(v),
        .chance_group => n.chance_group = @intCast(v),
        .backwards => n.backwards = v != 0,
    }
}
pub fn resting(field: Field) u32 {
    return switch (field) {
        .note => 60,
        .vel => 100,
        .delay, .offset, .backwards, .condition, .chance_group => 0,
        .length, .repeats => 1,
        .chance => 100,
    };
}

/// Puts the notes back in their order.
fn write(s: *Session, c: *Track.Clip) void {
    std.sort.insertion(Note, c.played[0..c.count], {}, struct {
        fn before(_: void, a: Note, b: Note) bool {
            return a.start < b.start;
        }
    }.before);
    s.commit();
}
fn change(ui: *Ui, s: *Session, index: usize, field: Field, value: u32) void {
    const c = openClip(s) orelse return;
    var n = c.played[index];
    set(rowTicks(ui), &n, field, value);
    if (!drums(s)) n.voice = @intCast(ui.tracker.column);
    if (std.meta.eql(n, c.played[index])) return;
    c.played[index] = n;
    write(s, c);
}
/// Writes a new note into the cell under the cursor.
pub fn put(ui: *Ui, s: *Session, pitch: u7, velocity: u7) bool {
    const c = openClip(s) orelse return false;
    const rack = drumKit(s);
    if (!canWrite(ui, rack)) return false;
    const by = rowTicks(ui);
    const t = &ui.tracker;
    if (t.row * by >= c.length()) {
        ui.status = "The clip ends before this. Make it longer first.";
        return false;
    }
    if (!c.add(.{ .start = t.row * by, .length = by, .lane = laneOf(s), .pitch = pitch, .velocity = velocity, .voice = if (rack != null) 0 else @intCast(t.column) })) {
        ui.status = "This clip is full.";
        return false;
    }
    s.commit();
    return true;
}
pub fn erase(ui: *Ui, s: *Session) void {
    // A command may come before the grid was drawn for another lane or clip.
    settle(ui, s);
    const c = openClip(s) orelse return;
    const i = chosen(ui, s) orelse return;
    std.mem.copyForwards(Note, c.played[i .. c.count - 1], c.played[i + 1 .. c.count]);
    c.count -= 1;
    s.commit();
}
pub fn copy(ui: *Ui, s: *const Session) bool {
    settle(ui, s);
    const c = openClip(s) orelse return false;
    const i = chosen(ui, s) orelse return false;
    ui.tracker.shelf = c.played[i];
    ui.tracker.copied = c.played[i].expression.read(&c.gestures);
    return true;
}
/// Puts the copied cell where the cursor is, and goes on by a step.
pub fn paste(ui: *Ui, s: *Session) void {
    settle(ui, s);
    const c = openClip(s) orelse return;
    var n = ui.tracker.shelf orelse return;
    const rack = drumKit(s);
    if (!canWrite(ui, rack)) return;
    const by = rowTicks(ui);
    if (ui.tracker.row * by >= c.length()) return;
    const replacement = chosen(ui, s);
    n.start = ui.tracker.row * by + n.start % by;
    n.lane = laneOf(s);
    n.marked = false;
    if (rack != null) n.pitch = @intCast(Drum.first_key + ui.tracker.column) else n.voice = @intCast(ui.tracker.column);
    if (replacement) |i| {
        // Reserve storage before replacing a cell. If the gesture pool is
        // full, leave the original cell intact.
        const target = &c.played[i].expression;
        if (!c.gestures.put(c.played[0..c.count], target, &ui.tracker.copied)) {
            ui.status = "The clip has no more room for per-note gestures.";
            return;
        }
        n.expression = target.*;
        std.mem.copyForwards(Note, c.played[i .. c.count - 1], c.played[i + 1 .. c.count]);
        c.count -= 1;
        _ = c.add(n);
    } else if (!c.addGesture(n, &ui.tracker.copied)) {
        ui.status = "This clip is full.";
        return;
    }
    s.commit();
    move(ui, s, @intCast(ui.tracker.step));
}

/// Lets the key sound that was written, or the pad of the column.
pub fn hear(ui: *Ui, s: *Session, pitch: u7, velocity: u7) void {
    letGo(ui, s);
    ui.tracker.held = pitch;
    _ = s.engine.typed.push(.{ .time = Midi.now(), .on = true, .pitch = pitch, .velocity = velocity, .trial = true });
}
pub fn letGo(ui: *Ui, s: *Session) void {
    const pitch = ui.tracker.held orelse return;
    ui.tracker.held = null;
    _ = s.engine.typed.push(.{ .time = Midi.now(), .on = false, .pitch = pitch, .velocity = 0, .trial = true });
}

/// Turns to the cursor.
fn reveal(ui: *Ui, s: *const Session) void {
    const t = &ui.tracker;
    const see = visible(ui, s);
    if (t.row < t.top) t.top = t.row;
    if (t.row >= t.top + see) t.top = t.row + 1 - see;
    if (t.column < t.left) t.left = t.column;
    const a = area(ui, s);
    const kit = drums(s);
    const room = @max(0, a.w - number_w - widthOf(ui, kit, t.column));
    const fit: usize = @intCast(@divFloor(room, narrow(kit)));
    t.left = @max(t.left, t.column -| fit);
}
/// Rows up or down. It goes round at both ends.
fn move(ui: *Ui, s: *Session, by: i64) void {
    const c = openClip(s) orelse return;
    const n: i64 = rows(ui, c);
    ui.tracker.row = @intCast(@mod(ui.tracker.row + by, n));
    ui.tracker.typed = null;
    reveal(ui, s);
}
/// The same in rows and in beats.
pub fn walk(ui: *Ui, s: *Session, by: i32, beats: i32) void {
    settle(ui, s);
    move(ui, s, by + beats * @as(i64, sizes[ui.tracker.size].per_beat));
}
/// Puts the row of a tick at the top, with the cursor in it.
pub fn goTo(ui: *Ui, s: *const Session, tick: u32) void {
    const t = &ui.tracker;
    t.row = tick / rowTicks(ui);
    t.typed = null;
    settle(ui, s);
    t.top = t.row;
}
/// The next size of a row. The cursor stays where it is in time.
pub fn nextSize(ui: *Ui) void {
    const t = &ui.tracker;
    const at = t.row * rowTicks(ui);
    t.size = (t.size + 1) % sizes.len;
    t.row = at / rowTicks(ui);
    t.top = t.row -| 4;
}
/// Fields to the left or right, and on into the next column.
pub fn across(ui: *Ui, s: *const Session, by: i32) void {
    const t = &ui.tracker;
    const low: i32 = @backingInt(first(drums(s)));
    const count = @as(i32, fields.len) - low;
    const total = count * @as(i32, @intCast(columns(s)));
    const at = @mod(@as(i32, @intCast(t.column)) * count + @backingInt(t.field) - low + by, total);
    t.column = @intCast(@divTrunc(at, count));
    t.field = @fromBackingInt(@intCast(low + @mod(at, count)));
    t.typed = null;
    reveal(ui, s);
}
pub fn sideways(ui: *Ui, s: *const Session, by: i32) void {
    const n: i32 = @intCast(columns(s));
    ui.tracker.column = @intCast(@mod(@as(i32, @intCast(ui.tracker.column)) + by, n));
    ui.tracker.typed = null;
    reveal(ui, s);
}

/// A digit goes into the field under the cursor, behind what was typed before as
/// long as that fits.
fn digit(ui: *Ui, s: *Session, d: u32) void {
    const t = &ui.tracker;
    const field = t.field;
    var v = d;
    if (t.typed) |x| {
        if (x * 10 + d <= maximum(field, rowTicks(ui))) v = x * 10 + d;
    }
    v = @min(v, maximum(field, rowTicks(ui)));
    t.typed = v;
    if (chosen(ui, s)) |i| return change(ui, s, i, field, v);
    // On a pad, a velocity is enough for a hit.
    if (drums(s) and field == .vel) {
        const pitch: u7 = @intCast(Drum.first_key + t.column);
        if (v > 0 and put(ui, s, pitch, @intCast(v))) hear(ui, s, pitch, @intCast(v));
        return;
    }
    ui.status = "Put a note here first. The keys A to ; write them.";
}
/// One more or one less, or ten.
fn nudge(ui: *Ui, s: *Session, by: i64) void {
    turn(ui, s, ui.tracker.field, by);
}
/// The same for any field of the cell under the cursor.
pub fn turn(ui: *Ui, s: *Session, field: Field, by: i64) void {
    const c = openClip(s) orelse return;
    const i = chosen(ui, s) orelse return;
    const v: i64 = valueOf(rowTicks(ui), c.played[i], field);
    ui.tracker.typed = null;
    change(ui, s, i, field, @intCast(std.math.clamp(v + by, 0, maximum(field, rowTicks(ui)))));
}
/// A key of the computer's piano was pressed.
fn note(ui: *Ui, s: *Session, k: usize) void {
    const t = &ui.tracker;
    const kit = drums(s);
    const pitch: u7 = if (kit) @intCast(Drum.first_key + t.column) else @intCast(@min(127, 12 * (ui.keys.octave + 1) + @as(i32, @intCast(k))));
    if (chosen(ui, s)) |i| {
        change(ui, s, i, if (kit) .vel else .note, if (kit) ui.keys.velocity else pitch);
    } else if (!put(ui, s, pitch, ui.keys.velocity)) return;
    hear(ui, s, pitch, ui.keys.velocity);
    move(ui, s, t.step);
}

/// The keys, while the tracker has them. False for those that are not its own.
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    if (openClip(s) == null or !ui.tracker.on or ui.tab != .clip or !ui.low) return false;
    settle(ui, s);
    const t = &ui.tracker;
    const per_beat: i64 = sizes[t.size].per_beat;
    switch (ch) {
        0xf700 => move(ui, s, if (mods.shift) -per_beat else -1),
        0xf701 => move(ui, s, if (mods.shift) per_beat else 1),
        0xf72c => move(ui, s, -4 * per_beat),
        0xf72d => move(ui, s, 4 * per_beat),
        0xf729 => move(ui, s, -@as(i64, t.row)),
        0xf72b => move(ui, s, @as(i64, rows(ui, openClip(s).?)) - 1 - t.row),
        0xf702 => if (mods.shift) sideways(ui, s, -1) else across(ui, s, -1),
        0xf703 => if (mods.shift) sideways(ui, s, 1) else across(ui, s, 1),
        0x7f, 0xf728 => {
            t.typed = null;
            const i = chosen(ui, s) orelse return true;
            // On the key and the velocity the note goes, elsewhere the field rests.
            if (t.field == .note or t.field == .vel) {
                erase(ui, s);
                move(ui, s, t.step);
            } else change(ui, s, i, t.field, resting(t.field));
        },
        '=' => nudge(ui, s, 1),
        '+' => nudge(ui, s, if (t.field == .note) 12 else 10),
        '-' => nudge(ui, s, -1),
        '_' => nudge(ui, s, if (t.field == .note) -12 else -10),
        '0'...'9' => if (t.field == .note) return false else digit(ui, s, ch - '0'),
        'z', 'Z' => ui.keys.octave = @max(0, ui.keys.octave - 1),
        'x', 'X' => ui.keys.octave = @min(8, ui.keys.octave + 1),
        else => {
            const k = Ui.keyAt(ch) orelse return false;
            // A pad takes its hit from any field, a key only into its own.
            if (!drums(s) and t.field != .note) return false;
            note(ui, s, k);
        },
    }
    return true;
}

/// Where the grid is: under the buttons of the clip and the names of the columns.
pub fn area(ui: *const Ui, s: *const Session) Area {
    const d = ui.areas().detail;
    const y = clip.under(ui, s) + 16;
    return .{ .x = d.x + 16, .y = y, .w = d.w - 32, .h = @max(0, d.y + d.h - y - 6) };
}
fn visible(ui: *const Ui, s: *const Session) u32 {
    return @intCast(@max(1, @divTrunc(area(ui, s).h, row_h)));
}
fn narrow(kit: bool) i32 {
    const letters: i32 = if (kit) 6 else 9;
    return letters * letter + 4;
}
/// The column of the cursor shows all of its fields.
fn widthOf(ui: *const Ui, kit: bool, column: usize) i32 {
    if (column != ui.tracker.column) return narrow(kit);
    var w: i32 = 8;
    for (fields[@backingInt(first(kit))..]) |f| w += (shapes.get(f).wide + 1) * letter;
    return w;
}
/// A click in the grid puts the cursor there. A second one puts a note there or
/// takes it away.
pub fn touch(ui: *Ui, s: *Session, x: i32, y: i32, twice: bool) void {
    const c = openClip(s) orelse return;
    settle(ui, s);
    const a = area(ui, s);
    const t = &ui.tracker;
    ui.focus = .tracker;
    t.typed = null;
    const row = t.top + @as(u32, @intCast(@max(0, @divFloor(y - a.y, row_h))));
    if (row >= rows(ui, c)) return;
    t.row = row;
    const kit = drums(s);
    const count: usize = if (kit) Drum.pads else voices;
    var at = a.x + number_w;
    var column = t.left;
    while (column < count) : (column += 1) {
        const w = widthOf(ui, kit, column);
        if (x < at + w) break;
        at += w;
    }
    if (column == count) return;
    if (column == t.column and x >= at) {
        var from = at + 4;
        for (fields[@backingInt(first(kit))..]) |f| {
            const w = (shapes.get(f).wide + 1) * letter;
            t.field = f;
            if (x < from + w) break;
            from += w;
        }
    } else {
        t.column = column;
    }
    if (twice) {
        if (chosen(ui, s) != null) {
            erase(ui, s);
        } else {
            const pitch: u7 = if (kit) @intCast(Drum.first_key + t.column) else @intCast(@min(127, 12 * (ui.keys.octave + 1)));
            _ = put(ui, s, pitch, ui.keys.velocity);
        }
    } else if (kit) {
        if (chosen(ui, s)) |i| hear(ui, s, c.played[i].pitch, c.played[i].velocity);
    }
}
/// Rows go by under the wheel, columns sideways.
pub fn wheel(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    const c = openClip(s) orelse return;
    const t = &ui.tracker;
    if (@abs(dx) > @abs(dy)) {
        t.turned += dx;
        const by = @divTrunc(t.turned, 40);
        t.turned -= by * 40;
        t.left = @intCast(std.math.clamp(@as(i32, @intCast(t.left)) - by, 0, @as(i32, @intCast(columns(s))) - 1));
        return;
    }
    t.turned += dy;
    const by = @divTrunc(t.turned, row_h);
    t.turned -= by * row_h;
    t.top = @intCast(std.math.clamp(@as(i64, t.top) - by, 0, @as(i64, rows(ui, c) -| visible(ui, s))));
}

pub fn pitchName(buf: []u8, pitch: u7) []const u8 {
    const name = notes.names[pitch % 12];
    return style.print(buf, "{s}{s}{d}", .{ name, if (name.len == 1) "-" else "", @as(i32, pitch / 12) - 1 });
}
fn cellText(ui: *const Ui, buf: []u8, n: Note, field: Field) []const u8 {
    if (field == .note) return pitchName(buf, n.pitch);
    const v = valueOf(rowTicks(ui), n, field);
    // What rests is a dot, so what was set stands out.
    return switch (field) {
        .note => unreachable,
        .vel, .length => style.print(buf, "{d}", .{v}),
        .delay, .offset => if (v == 0) "··" else style.print(buf, "{d:0>2}", .{v}),
        .chance => if (v == 100) "···" else style.print(buf, "{d}", .{v}),
        .repeats => if (v == 1) "··" else style.print(buf, "{d}", .{v}),
        .condition => if (v == 0) "···" else Note.conditions[v],
        .chance_group => if (v == 0) "·" else style.print(buf, "{d}", .{v}),
        .backwards => if (v == 0) "·" else "<",
    };
}
/// A mark for what a narrow cell leaves out.
fn marks(n: Note, by: u32) []const u8 {
    if (n.condition != 0) return "%";
    if (n.chance < 100) return "?";
    if (n.repeats > 1) return "r";
    if (n.backwards) return "<";
    if (n.offset > 0) return "o";
    if (n.start % by != 0) return "'";
    return "";
}

pub fn draw(ui: *Ui, s: *const Session, c: *const Track.Clip) void {
    const g = &ui.screen;
    settle(ui, s);
    const t = &ui.tracker;
    const a = area(ui, s);
    const by = rowTicks(ui);
    const total = rows(ui, c);
    const see = visible(ui, s);
    const long = c.length();
    const playing: ?u32 = if (s.where()) |at| @intCast(@divFloor(@as(i64, @intFromFloat(@mod(at, @as(f64, @floatFromInt(long))))), by)) else null;
    if (playing) |p| if (t.follow and t.held == null) {
        t.top = p -| see / 2;
    };
    t.top = @min(t.top, total -| see);
    const rack = drumKit(s);
    const kit = rack != null;
    const count: usize = if (kit) Drum.pads else voices;
    const color = if (kit) style.drums else style.lanes[s.lane()];
    const mine = ui.focus == .tracker;
    const pass = clip.passOf(s, c);
    const written = if (c.sequencer) ui.work.sequenceAt(c, pass, clip.songOrigin(s)) else &.{};
    g.rect(a.x, a.y - 16, a.w, 16, style.panel);
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    ui.hit(a.x, a.y, a.w, a.h, .tracker);
    var buf: [32]u8 = undefined;

    // The names of the columns, and above the one of the cursor those of its fields.
    var column = t.left;
    var x = a.x + number_w;
    while (column < count and x < a.x + a.w) : (column += 1) {
        const w = widthOf(ui, kit, column);
        g.rect(x, a.y - 16, 1, a.h + 16, style.edge);
        if (column == t.column) {
            g.rect(x + 1, a.y - 16, w - 1, 16, style.raised);
            var at = x + 4;
            for (fields[@backingInt(first(kit))..]) |f| {
                const shape = shapes.get(f);
                g.text(.small, at, a.y - 14, if (mine and f == t.field) style.bright else style.dim, shape.head);
                at += (shape.wide + 1) * letter;
            }
        } else {
            const name: []const u8 = if (!kit) style.print(&buf, "V{d}", .{column + 1}) else if (s.patch.onPad(rack.?.id, @intCast(column))) |m| panel.compactPad(m, &buf) else "···";
            g.text(.small, x + 4, a.y - 14, style.dim, style.fit(name, style.small(w - 6)));
        }
        x += w;
    }

    var row = t.top;
    var y = a.y;
    while (row < total and y + row_h <= a.y + a.h) : ({
        row += 1;
        y += row_h;
    }) {
        const per_beat = sizes[t.size].per_beat;
        const on_beat = row % per_beat == 0;
        if (on_beat) g.rect(a.x, y, a.w, row_h, style.panel);
        if (row == playing) g.rect(a.x, y, a.w, row_h, style.edge);
        if (row == t.row) g.rect(a.x, y, a.w, row_h, style.raised);
        g.text(.small, a.x + 4, y + 1, if (row % (4 * per_beat) == 0) style.bright else style.dim, style.print(&buf, "{d:>3}", .{row + 1}));
        const line = lineOf(ui, s, rack, c, row);
        column = t.left;
        x = a.x + number_w;
        while (column < count and x < a.x + a.w) : (column += 1) {
            const w = widthOf(ui, kit, column);
            defer x += w;
            const here = column == t.column;
            const found: ?Note = if (line.at[column]) |i| c.played[i] else null;
            if (here) {
                var at = x + 4;
                for (fields[@backingInt(first(kit))..]) |f| {
                    const wide = shapes.get(f).wide * letter;
                    const cursor = row == t.row and f == t.field;
                    if (cursor) g.rect(at - 1, y, wide + 2, row_h, if (mine) color else style.dim);
                    const text = if (found) |n| cellText(ui, &buf, n, f) else "··";
                    g.text(.small, at, y + 1, if (cursor) style.back else if (found == null) style.off else if (f == .note or f == .vel) color else style.bright, style.fit(text, @intCast(shapes.get(f).wide)));
                    at += wide + letter;
                }
            } else if (found) |n| {
                const text = if (kit) cellText(ui, &buf, n, .vel) else pitchName(&buf, n.pitch);
                g.text(.small, x + 4, y + 1, color, text);
                if (!kit) {
                    var other: [8]u8 = undefined;
                    g.text(.small, x + 4 + 4 * letter, y + 1, style.bright, cellText(ui, &other, n, .vel));
                    g.text(.small, x + 4 + 7 * letter + 2, y + 1, style.cv, marks(n, by));
                } else g.text(.small, x + 4 + 3 * letter + 2, y + 1, style.cv, marks(n, by));
            } else {
                g.text(.small, x + 4, y + 1, style.off, if (kit) "···" else "··· ···");
            }
            if (line.more[column]) g.rect(x + w - 4, y + 3, 2, row_h - 6, style.red);
            // What the sequencer writes there shines through.
            if (found == null) for (written) |m| {
                const start = m.tick - pass * long;
                if (start < row * by or start >= (row + 1) * by or m.lane != laneOf(s)) continue;
                const its: usize = if (kit) Drum.padFor(rack.?, m.pitch) else 0;
                if (its != column) continue;
                if (here and row == t.row) break;
                g.rect(x + 2, y + 2, 2, row_h - 4, style.lanes[m.lane]);
                break;
            };
        }
    }
}
/// What the field under the cursor is for.
pub fn says(ui: *const Ui) []const u8 {
    return shapes.get(ui.tracker.field).says;
}
