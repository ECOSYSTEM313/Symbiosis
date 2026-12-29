//! From notes as they are played to notes as they are written. The notes stay what they
//! are: this only decides how to show them. It finds the grid that each beat is played
//! in, gives every note its staff and its voice, cuts it at bars and beats into values
//! that can be written, ties those together, fills the gaps with rests, joins the short
//! ones with beams, and marks what the signature does not say already.
const std = @import("std");
const keys = @import("key.zig");
const Key = keys.Key;
const Name = keys.Name;
const Spelled = keys.Spelled;
const Chord = @import("chord.zig");

pub const beat = 960;
/// The shortest value is a thirty-second.
pub const shortest = beat / 8;

/// How a note is meant to be played. The sound follows it, the length on paper does not.
pub const Touch = enum(u3) { plain, staccato, tenuto, accent, marcato, staccatissimo };
/// The name that somebody gave a note.
pub const Sign = enum(u2) { auto, sharp, flat, natural };

pub const Note = struct {
    start: u32,
    length: u32,
    pitch: u7,
    velocity: u7 = 100,
    touch: Touch = .plain,
    sign: Sign = .auto,
    sung: @import("syllable.zig") = .{},
    /// Which note of the clip this is.
    index: u32 = 0,
};
pub const Meter = struct {
    beats: u8 = 4,
    unit: u8 = 4,
    pub fn bar(m: Meter) u32 {
        return @as(u32, m.beats) * 4 * beat / m.unit;
    }
    /// What is counted: a quarter, or three eighths.
    pub fn pulse(m: Meter) u32 {
        return if (m.triple()) 3 * beat / 2 else 4 * beat / @as(u32, m.unit);
    }
    pub fn triple(m: Meter) bool {
        return m.unit == 8 and m.beats % 3 == 0;
    }
};
pub const meters = [_]Meter{ .{}, .{ .beats = 3 }, .{ .beats = 2 }, .{ .beats = 5 }, .{ .beats = 6, .unit = 8 }, .{ .beats = 7, .unit = 8 }, .{ .beats = 9, .unit = 8 }, .{ .beats = 12, .unit = 8 } };
pub const Clef = enum { treble, bass, drums };
pub const Staves = enum { auto, treble, bass, both };
pub const At = struct { at: u32, chord: Chord };
pub const Options = struct {
    key: Key = .{},
    meter: Meter = .{},
    staves: Staves = .auto,
    drums: bool = false,
    /// The finest straight value: 4 for sixteenths and 8 for thirty-seconds in a beat.
    fine: u8 = 4,
    triplets: bool = true,
    /// Programmed chord durations are deliberate. Include releases when choosing
    /// each beat's grid and leave short written rests intact.
    exact: bool = false,
    /// Eighths that are played long and short are written as even ones.
    swing: bool = false,
    /// So many ticks are written, in whole bars.
    long: u32,
    /// The chords of the song help to name the notes.
    chords: []const At = &.{},
};

/// 0 is a whole note, 1 a half, 2 a quarter, and so on to 5.
pub const Value = struct {
    size: u3 = 2,
    dotted: bool = false,
    triplet: bool = false,
    pub fn ticks(v: Value) u32 {
        var n = @as(u32, 4 * beat) >> v.size;
        if (v.dotted) n += n / 2;
        if (v.triplet) n = n * 2 / 3;
        return n;
    }
    fn of(ticks_long: u32, triplet: bool) ?Value {
        for (0..6) |size| for ([_]bool{ false, true }) |dotted| {
            const v = Value{ .size = @intCast(size), .dotted = dotted, .triplet = triplet };
            if (dotted and (size == 5 or triplet)) continue;
            if (v.ticks() == ticks_long) return v;
        };
        return null;
    }
};
/// More of them at once on one staff than anybody has fingers are not shown.
pub const most_heads = 12;
pub const Head = struct {
    /// Which note this is, by its place in the list that was handed in.
    note: u32,
    /// Letters upwards, with 28 for middle C. For drums, where it stands as if on a
    /// staff with a treble clef.
    place: i32,
    name: Name = .{},
    /// It has to be written before the note, since the signature or the bar say otherwise.
    shown: bool = false,
    /// It goes on into the next one, and was there before.
    tied: bool = false,
    held: bool = false,
    cross: bool = false,
};
/// What stands at one place in one voice: a chord, or a rest if it has no heads.
pub const Item = struct {
    at: u32,
    value: Value,
    staff: u1,
    voice: u1,
    heads: [most_heads]Head = undefined,
    count: u8 = 0,
    up: bool = true,
    touch: Touch = .plain,
    /// The number of its beam in the score, or of its triplet, or 0.
    beam: u16 = 0,
    group: u16 = 0,
    /// The rest is a whole bar.
    whole: bool = false,
    pub fn slice(x: *const Item) []const Head {
        return x.heads[0..x.count];
    }
    pub fn end(x: *const Item) u32 {
        return x.at + if (x.whole) 0 else x.value.ticks();
    }
};
pub const Score = struct {
    arena: std.heap.ArenaAllocator,
    items: []Item = &.{},
    /// One staff or two, from top to bottom.
    clefs: [2]Clef = .{ .treble, .bass },
    staves: u8 = 1,
    signature: i32 = 0,
    key: Key,
    meter: Meter,
    bars: u32 = 0,
    beams: u16 = 0,
    groups: u16 = 0,
    pub fn deinit(s: *Score) void {
        s.arena.deinit();
        s.* = undefined;
    }
    /// The staff that a clef has its lines on: the place of the lowest one.
    pub fn bottom(s: *const Score, which: usize) i32 {
        return bottomOf(s.clefs[which]);
    }
};
pub fn bottomOf(clef: Clef) i32 {
    return switch (clef) {
        .treble, .drums => 30,
        .bass => 18,
    };
}
/// Where the pads of a drum rack are written, by their keys from 36 on, as in most drum
/// books, and which ones have a cross for a head.
pub fn drumPlace(pitch: u7) struct { i32, bool } {
    return switch (pitch) {
        35, 36 => .{ 31, false },
        37 => .{ 35, true },
        38, 39, 40 => .{ 35, false },
        41 => .{ 32, false },
        43 => .{ 33, false },
        42 => .{ 39, true },
        44 => .{ 29, true },
        45 => .{ 34, false },
        46 => .{ 39, true },
        47 => .{ 36, false },
        48 => .{ 36, false },
        49 => .{ 40, true },
        50 => .{ 37, false },
        51 => .{ 38, true },
        else => .{ 30 + @divFloor(@as(i32, pitch % 12) * 9, 12), true },
    };
}
/// The pad for a place, for whoever writes there.
pub fn drumAt(place: i32, cross: bool) ?u7 {
    for ([_]u7{ 36, 38, 42, 46, 49, 51, 41, 43, 45, 47, 50, 37, 44 }) |p| {
        const at, const x = drumPlace(p);
        if (at == place and x == cross) return p;
    }
    return null;
}

/// A note with its times on the grid.
const Set = struct { from: u32, to: u32, note: u32, staff: u1 = 0, voice: u1 = 0, place: i32 = 0, name: Name = .{} };
const Grid = struct { step: u32, triplet: bool };

pub fn write(alloc: std.mem.Allocator, notes: []const Note, how: Options) !Score {
    var score = Score{ .arena = .init(alloc), .key = how.key, .meter = how.meter, .signature = if (how.drums) 0 else how.key.signature() };
    errdefer score.deinit();
    const a = score.arena.allocator();
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const tmp = scratch.allocator();
    const bar = how.meter.bar();
    score.bars = @max(1, (how.long + bar - 1) / bar);
    const end = score.bars * bar;

    const grids = try gridsOf(tmp, notes, how, end);
    var sets: std.ArrayList(Set) = .empty;
    for (notes, 0..) |n, i| if (n.start < end) {
        const last = @min(end, @as(u64, n.start) + @max(1, n.length));
        const from = snap(grids, straight(n.start, how.swing));
        if (from >= end) continue;
        var to = snap(grids, straight(@intCast(last), how.swing));
        if (to <= from) to = from + grids[from / beat].step;
        try sets.append(tmp, .{ .from = from, .to = @min(end, to), .note = @intCast(i) });
    };
    std.mem.sort(Set, sets.items, notes, struct {
        fn before(list: []const Note, x: Set, y: Set) bool {
            return if (x.from != y.from) x.from < y.from else list[x.note].pitch < list[y.note].pitch;
        }
    }.before);
    if (how.drums) drumLengths(sets.items, how.meter) else if (!how.exact) tidy(sets.items, grids);
    name(sets.items, notes, how);
    try staff(tmp, &score, sets.items, notes, how);
    var items: std.ArrayList(Item) = .empty;
    for (0..score.staves) |st| try voices(tmp, a, &items, sets.items, notes, @intCast(st), how, grids, score.bars);
    std.mem.sort(Item, items.items, {}, struct {
        fn before(_: void, x: Item, y: Item) bool {
            if (x.at != y.at) return x.at < y.at;
            return if (x.staff != y.staff) x.staff < y.staff else x.voice < y.voice;
        }
    }.before);
    score.items = items.items;
    marks(&score);
    stems(&score);
    beams(&score);
    return score;
}
/// Where a swung eighth would be if it were an even one. The long one of the two takes
/// two thirds of the beat.
pub fn straight(at: u32, swing: bool) u32 {
    if (!swing) return at;
    const in = at % beat;
    const long = beat * 2 / 3;
    return at - in + if (in <= long) in * 3 / 4 else beat / 2 + (in - long) * 3 / 2;
}
/// The way back: where an even eighth is played.
pub fn swung(at: u32, swing: bool) u32 {
    if (!swing) return at;
    const in = at % beat;
    const long = beat * 2 / 3;
    return at - in + if (in <= beat / 2) in * 4 / 3 else long + (in - beat / 2) * 2 / 3;
}
/// For every beat the grid that its notes lie on, with a price for the finer ones.
fn gridsOf(a: std.mem.Allocator, notes: []const Note, how: Options, end: u32) ![]Grid {
    const list = try a.alloc(Grid, end / beat + 2);
    const usual: u32 = beat / @as(u32, @max(1, how.fine));
    const kinds = [_]Grid{ .{ .step = beat / 2, .triplet = false }, .{ .step = beat / 4, .triplet = false }, .{ .step = beat / 3, .triplet = true }, .{ .step = beat / 6, .triplet = true }, .{ .step = beat / 8, .triplet = false } };
    // In what is counted in threes, a triplet makes no sense.
    const threes = how.triplets and how.meter.unit == 4 and !how.swing;
    const errors = try a.alloc([kinds.len]f32, list.len);
    for (errors) |*e| e.* = .{ 0.02, 0.035, 0.05, 0.075, 0.1 };
    const many = try a.alloc(u16, list.len);
    @memset(many, 0);
    for (notes) |n| if (n.start < end) {
        const points = [_]u32{ n.start, @min(end, n.start +| n.length) };
        for (points[0..if (how.exact) @as(usize, 2) else 1]) |point| {
            // Whoever is a little too early means the next beat.
            const at = straight(point, how.swing);
            const k = (at + beat / 16) / beat;
            many[k] +|= 1;
            for (kinds, &errors[k]) |g, *e| {
                const x = @as(i32, @intCast(at)) - @as(i32, @intCast(k * beat));
                const step: i32 = @intCast(g.step);
                const off = @abs(x - @divFloor(x + @divTrunc(step, 2), step) * step);
                const share = @as(f32, @floatFromInt(off)) / beat;
                e.* += share * share * 60;
            }
        }
    };
    for (list, errors, many) |*g, e, m| {
        g.* = .{ .step = usual, .triplet = false };
        if (m == 0) continue;
        var least = std.math.inf(f32);
        for (kinds, e) |x, price| {
            if (x.triplet and !threes or x.step < usual and !x.triplet) continue;
            if (price < least) {
                least = price;
                g.* = x;
            }
        }
        if (!g.triplet) g.step = usual;
    }
    return list;
}
fn snap(grids: []const Grid, at: u32) u32 {
    const k = @min(grids.len - 1, (at + beat / 16) / beat);
    const start: i32 = @intCast(k * beat);
    const step: i32 = @intCast(grids[k].step);
    return @intCast(@max(0, start + @divFloor(@as(i32, @intCast(at)) - start + @divTrunc(step, 2), step) * step));
}
/// People let go of a key a little before the next one. That is no rest.
fn tidy(sets: []Set, grids: []const Grid) void {
    for (sets, 0..) |*x, i| {
        // The next thing that begins after this note has begun.
        var j = i + 1;
        while (j < sets.len and sets[j].from <= x.from) j += 1;
        const next = if (j < sets.len) sets[j].from else (x.to + beat - 1) / beat * beat;
        if (next <= x.to) continue;
        const gap = next - x.to;
        const step = grids[@min(grids.len - 1, x.to / beat)].step;
        if (gap <= step and gap * 2 <= next - x.from) x.to = next;
    }
}
/// A drum has no length. It is written up to the next one, and a beat at most.
fn drumLengths(sets: []Set, meter: Meter) void {
    for (sets, 0..) |*x, i| {
        var j = i + 1;
        while (j < sets.len and sets[j].from <= x.from) j += 1;
        const pulse = meter.pulse();
        const line = (x.from / pulse + 1) * pulse;
        x.to = if (j < sets.len) @min(line, sets[j].from) else line;
    }
}
fn name(sets: []Set, notes: []const Note, how: Options) void {
    for (sets, 0..) |*x, i| {
        const n = &notes[x.note];
        if (how.drums) {
            x.place = drumPlace(n.pitch)[0];
            continue;
        }
        const class: u4 = @intCast(n.pitch % 12);
        const given: ?Name = switch (n.sign) {
            .auto => null,
            inline else => |s| for (0..7) |step| {
                const y = Name.near(@intCast(step), class);
                if (y.alter == @as(i8, switch (s) {
                    .sharp => 1,
                    .flat => -1,
                    else => 0,
                })) break y;
            } else null,
        };
        x.name = given orelse blk: {
            var chord: ?Chord = null;
            for (how.chords) |c| {
                if (c.at > x.from) break;
                chord = c.chord;
            }
            if (how.key.has(class)) break :blk how.key.spell(class, .nowhere);
            if (chord) |c| if (c.mask() >> class & 1 != 0) break :blk c.spell(class, how.key);
            // The next note tells where it leads to, if that is right beside it.
            const next: ?i32 = for (sets[i + 1 ..]) |y| {
                if (y.from == x.from) continue;
                const by = @as(i32, notes[y.note].pitch) - n.pitch;
                if (@abs(by) <= 2) break by;
                if (y.from > x.to) break null;
            } else null;
            break :blk how.key.spell(class, if (next) |by| (if (by == 1) .up else if (by == -1) .down else .nowhere) else .nowhere);
        };
        x.place = Spelled.of(n.pitch, x.name).place;
    }
}
/// Which staves there are, and which one each note is on.
fn staff(a: std.mem.Allocator, score: *Score, sets: []Set, notes: []const Note, how: Options) !void {
    if (how.drums) {
        score.clefs[0] = .drums;
        return;
    }
    var high: f32 = 0;
    var deep: f32 = 0;
    for (sets) |x| {
        const p = notes[x.note].pitch;
        if (p >= 57) high += 1;
        if (p < 53) deep += 1;
    }
    const all: f32 = @floatFromInt(sets.len);
    const which: Staves = if (how.staves != .auto) how.staves else if (all == 0 or deep < 0.04 * all or deep < 1) .treble else if (high < 0.04 * all or high < 1) .bass else .both;
    if (which != .both) {
        score.clefs[0] = if (which == .bass) .bass else .treble;
        return;
    }
    score.staves = 2;
    // Notes that begin together are parted where the widest gap between two hands is.
    _ = a;
    var i: usize = 0;
    var split: i32 = 60;
    while (i < sets.len) {
        var j = i + 1;
        while (j < sets.len and sets[j].from == sets[i].from) j += 1;
        const group = sets[i..j];
        defer i = j;
        const lo: i32 = notes[group[0].note].pitch;
        const hi: i32 = notes[group[group.len - 1].note].pitch;
        if (group.len > 1 and hi - lo > 14) {
            var widest: i32 = 0;
            for (group[0 .. group.len - 1], group[1..]) |x, y| {
                const p: i32 = notes[x.note].pitch;
                const q: i32 = notes[y.note].pitch;
                const middle = @divTrunc(p + q + 1, 2);
                const weight = q - p - @divTrunc(@as(i32, @intCast(@abs(middle - 60))), 2);
                if (weight > widest and middle > 47 and middle < 73) {
                    widest = weight;
                    split = middle;
                }
            }
        } else split = 60;
        for (group) |*x| x.staff = @intFromBool(notes[x.note].pitch < split);
    }
}
/// Chords of one staff, first in one voice and in a second one where two things go on at
/// once, then as written values with rests between them.
fn voices(tmp: std.mem.Allocator, a: std.mem.Allocator, items: *std.ArrayList(Item), sets: []Set, notes: []const Note, st: u1, how: Options, grids: []const Grid, bars: u32) !void {
    const Group = struct { from: u32, to: u32, first: usize, count: usize, voice: u1 = 0 };
    var own: std.ArrayList(Set) = .empty;
    for (sets) |x| if (x.staff == st) try own.append(tmp, x);
    var groups: std.ArrayList(Group) = .empty;
    // What begins at once ends in two ways at the most. The rest goes with the shorter ones.
    var i: usize = 0;
    while (i < own.items.len) {
        var j = i;
        var longest: u32 = 0;
        var least: u32 = std.math.maxInt(u32);
        while (j < own.items.len and own.items[j].from == own.items[i].from) : (j += 1) {
            longest = @max(longest, own.items[j].to);
            least = @min(least, own.items[j].to);
        }
        for (own.items[i..j]) |*x| if (x.to != longest) {
            x.to = least;
        };
        i = j;
    }
    std.mem.sort(Set, own.items, notes, struct {
        fn before(list: []const Note, x: Set, y: Set) bool {
            if (x.from != y.from) return x.from < y.from;
            return if (x.to != y.to) x.to > y.to else list[x.note].pitch < list[y.note].pitch;
        }
    }.before);
    i = 0;
    while (i < own.items.len) {
        const x = own.items[i];
        var j = i + 1;
        while (j < own.items.len and own.items[j].from == x.from and own.items[j].to == x.to and j - i < most_heads) j += 1;
        try groups.append(tmp, .{ .from = x.from, .to = x.to, .first = i, .count = j - i });
        i = j;
    }
    const heightOf = struct {
        fn f(list: []const Set, g: Group) i32 {
            var sum: i32 = 0;
            for (list[g.first..][0..g.count]) |x| sum += x.place;
            return @divFloor(sum * 4, @as(i32, @intCast(g.count)));
        }
    }.f;
    // Each group goes to a voice that is free. Of two that go on together, the higher
    // one is the first voice.
    var ends = [2]u32{ 0, 0 };
    var last: [2]?usize = .{ null, null };
    for (groups.items, 0..) |*g, n| {
        const free = [2]bool{ ends[0] <= g.from, ends[1] <= g.from };
        const v: u1 = if (free[0]) 0 else if (free[1]) 1 else blk: {
            // Both are taken. The one that would end first has to let go for this one,
            // but not if it only just begins.
            const new = [2]bool{ groups.items[last[0].?].from == g.from, groups.items[last[1].?].from == g.from };
            if (new[0] and new[1]) {
                g.to = g.from;
                continue;
            }
            break :blk if (new[0]) 1 else if (new[1]) 0 else @intFromBool(ends[1] < ends[0]);
        };
        if (last[v]) |o| {
            const old = &groups.items[o];
            if (old.to > g.from) old.to = g.from;
        }
        g.voice = v;
        ends[v] = g.to;
        last[v] = n;
    }
    // Two that were put the wrong way round change their places, for as long as the
    // two voices go on together.
    i = 0;
    while (i < groups.items.len) {
        var end = groups.items[i].to;
        var j = i + 1;
        while (j < groups.items.len and groups.items[j].from < end) : (j += 1) end = @max(end, groups.items[j].to);
        var sum = [2]i32{ 0, 0 };
        var count = [2]i32{ 0, 0 };
        for (groups.items[i..j]) |g| {
            sum[g.voice] += heightOf(own.items, g);
            count[g.voice] += 1;
        }
        if (count[0] > 0 and count[1] > 0 and @divFloor(sum[0], count[0]) < @divFloor(sum[1], count[1])) {
            for (groups.items[i..j]) |*g| g.voice = 1 - g.voice;
        }
        i = j;
    }
    const bar = how.meter.bar();
    for (0..bars) |b| {
        const start: u32 = @intCast(b * bar);
        const stop = start + bar;
        var both = false;
        for (groups.items) |g| both = both or g.voice == 1 and g.from < stop and g.to > start and g.to > g.from;
        for (0..2) |v| {
            if (v == 1 and !both) continue;
            var at = start;
            for (groups.items) |g| {
                if (g.voice != v or g.to <= start or g.from >= stop or g.to <= g.from) continue;
                const from = @max(g.from, start);
                const to = @min(g.to, stop);
                if (from > at) try rests(a, items, at, from, st, @intCast(v), how.meter, grids, start);
                var parts: [32]Part = undefined;
                const n = cut(from, to, how.meter, grids, start, &parts, false);
                for (parts[0..n], 0..) |p, k| {
                    var item = Item{ .at = p.at, .value = p.value, .staff = st, .voice = @intCast(v) };
                    for (own.items[g.first..][0..g.count]) |x| {
                        item.heads[item.count] = .{ .note = x.note, .place = x.place, .name = x.name, .tied = k + 1 < n or g.to > stop, .held = k > 0 or g.from < start, .cross = how.drums and drumPlace(notes[x.note].pitch)[1] };
                        item.count += 1;
                        if (g.from == p.at and notes[x.note].touch != .plain) item.touch = notes[x.note].touch;
                    }
                    try items.append(a, item);
                }
                at = to;
            }
            if (at == start) {
                // Nothing at all: one rest for the whole bar, but not in a second voice.
                if (v == 0) try items.append(a, .{ .at = start, .value = .{ .size = 0 }, .staff = st, .voice = 0, .whole = true });
            } else if (at < stop) try rests(a, items, at, stop, st, @intCast(v), how.meter, grids, start);
        }
    }
}
const Part = struct { at: u32, value: Value };
fn rests(a: std.mem.Allocator, items: *std.ArrayList(Item), from: u32, to: u32, st: u1, v: u1, meter: Meter, grids: []const Grid, start: u32) !void {
    var parts: [32]Part = undefined;
    const n = cut(from, to, meter, grids, start, &parts, true);
    for (parts[0..n]) |p| try items.append(a, .{ .at = p.at, .value = p.value, .staff = st, .voice = v });
}
/// Cuts a length into values. A value may not hide where the beats are, unless it is one
/// of the few that everybody reads at a glance.
fn cut(from: u32, to: u32, meter: Meter, grids: []const Grid, bar_start: u32, out: *[32]Part, rest: bool) usize {
    var n: usize = 0;
    var at = from;
    while (at < to and n < out.len) {
        const value, const next = fitting(at, to, meter, grids, bar_start, rest);
        out[n] = .{ .at = at, .value = value };
        n += 1;
        at = next;
    }
    return n;
}
fn fitting(at: u32, to: u32, meter: Meter, grids: []const Grid, bar_start: u32, rest: bool) struct { Value, u32 } {
    const here = grids[@min(grids.len - 1, at / beat)];
    const line = (at / beat + 1) * beat;
    // A triplet stays within its beat.
    if (here.triplet and (at % beat != 0 or to < line)) {
        const stop = @min(to, line);
        var size: usize = 2;
        while (size < 6) : (size += 1) {
            const v = Value{ .size = @intCast(size), .triplet = true };
            const in = at % beat;
            if (at + v.ticks() <= stop and in % (@min(beat / 3, v.ticks())) == 0 and !(size == 2 and in % (beat / 3) != 0)) return .{ v, at + v.ticks() };
        }
        // Less than the smallest one is left.
        return .{ .{ .size = 5, .triplet = true }, stop };
    }
    // Up to the next triplet that does not begin on the beat of this value's end.
    var limit = to;
    if (limit > line) {
        var k = line / beat;
        while (k * beat < limit) : (k += 1) {
            const g = grids[@min(grids.len - 1, k)];
            if (g.triplet and limit < (k + 1) * beat and limit % beat != 0) limit = k * beat;
        }
    }
    const in = at - bar_start;
    const pulse = meter.pulse();
    var size: usize = 0;
    while (size < 6) : (size += 1) for ([_]bool{ true, false }) |dotted| {
        if (dotted and size == 5) continue;
        const v = Value{ .size = @intCast(size), .dotted = dotted };
        const long = v.ticks();
        if (at + long > limit) continue;
        if (allowed(in, long, meter, pulse, dotted, rest)) return .{ v, at + long };
    };
    // Smaller than what can be written, as at the end of a clip of odd length.
    return .{ .{ .size = 5 }, @min(limit, at + shortest) };
}
fn allowed(in: u32, long: u32, meter: Meter, pulse: u32, dotted: bool, rest: bool) bool {
    const bar = meter.bar();
    if (in == 0 and long == bar) return true;
    if (meter.triple()) {
        // Whole pulses from a pulse on, or something within one of them.
        if (in % pulse == 0 and long % pulse == 0) return !rest or long == pulse or bar == long;
        if (in / pulse != (in + long - 1) / pulse) return false;
        const eighth = beat / 2;
        if (long >= eighth) return in % eighth == 0 and !(rest and dotted);
        return in % long == 0 or !dotted and in / eighth == (in + long - 1) / eighth;
    }
    const half: u32 = if (meter.beats == 4 and meter.unit == 4) 2 * beat else bar;
    const crosses = in / half != (in + long - 1) / half;
    if (rest) {
        // Rests show the beats.
        if (dotted) return in % beat == 0 and long < beat;
        return in % long == 0 and !crosses;
    }
    if (in % beat == 0) {
        // From a beat on: up to the middle of the bar, or over it if it ends on a beat and
        // began with the bar.
        if (long % beat == 0) return !crosses or in == 0 or in == beat and long == 2 * beat;
        // A dotted quarter, and what is shorter than a beat.
        return if (long > beat) !crosses else true;
    }
    if (long <= beat and in / beat == (in + long - 1) / beat) {
        const step = if (dotted) long / 3 else long;
        return in % step == 0 or in % (beat / 4) == 0 and long % (beat / 4) == 0;
    }
    // A quarter between two eighths, within one half of the bar.
    if (long == beat and in % (beat / 2) == 0) return !crosses;
    // A dotted quarter that begins after an eighth.
    return long == beat * 3 / 2 and in % beat == beat / 2 and !crosses;
}
/// Which sharps, flats and naturals have to stand before a note.
fn marks(score: *Score) void {
    if (score.clefs[0] == .drums) return;
    const bar = score.meter.bar();
    var in: u32 = std.math.maxInt(u32);
    // What holds in this bar, by staff and place.
    var now: [2][80]i8 = undefined;
    for (score.items) |*x| {
        if (x.at / bar != in) {
            in = x.at / bar;
            for (&now) |*st| for (st, 0..) |*v, place| {
                v.* = keys.signed(score.signature, @intCast(place % 7));
            };
        }
        for (x.heads[0..x.count]) |*h| {
            const v = &now[x.staff][@intCast(std.math.clamp(h.place, 0, 79))];
            // Over a bar line the tie carries the sign along.
            if (h.held) continue;
            h.shown = v.* != h.name.alter;
            v.* = h.name.alter;
        }
    }
}
fn stems(score: *Score) void {
    const bar = score.meter.bar();
    // Two voices point away from each other.
    var i: usize = 0;
    while (i < score.items.len) {
        const b = score.items[i].at / bar;
        var j = i;
        var both = [2]bool{ false, false };
        while (j < score.items.len and score.items[j].at / bar == b) : (j += 1) {
            if (score.items[j].voice == 1) both[score.items[j].staff] = true;
        }
        for (score.items[i..j]) |*x| {
            if (score.clefs[0] == .drums) x.up = true else if (both[x.staff]) x.up = x.voice == 0 else if (x.count > 0) {
                const middle = score.bottom(x.staff) + 4;
                var far: i32 = 0;
                for (x.slice()) |h| if (@abs(h.place - middle) > @abs(far)) {
                    far = h.place - middle;
                };
                x.up = far < 0;
            }
        }
        i = j;
    }
}
/// Joins short notes within what is counted, and the notes of a triplet.
fn beams(score: *Score) void {
    const bar = score.meter.bar();
    const pulse = score.meter.pulse();
    for (0..score.staves) |st| for (0..2) |v| {
        var open: ?struct { first: usize, last: usize, span: u32, count: usize, up: i32 } = null;
        var three: u32 = std.math.maxInt(u32);
        for (score.items, 0..) |*x, i| {
            if (x.staff != st or x.voice != v) continue;
            if (x.value.triplet) {
                if (x.at / beat != three) {
                    three = x.at / beat;
                    score.groups += 1;
                }
                x.group = score.groups;
            } else three = std.math.maxInt(u32);
            // In four quarters, eighths go in pairs of beats, everything else in beats.
            const span = x.at / bar * 1024 + x.at % bar / pulse;
            const joins = x.count > 0 and x.value.size >= 3;
            if (open) |*o| if (!joins or o.span != span) {
                finish(score, st, v, o.first, o.last, o.count, o.up);
                open = null;
            };
            if (!joins) continue;
            const middle = score.bottom(st) + 4;
            var far: i32 = 0;
            for (x.slice()) |h| if (@abs(h.place - middle) > @abs(far)) {
                far = h.place - middle;
            };
            if (open) |*o| {
                o.last = i;
                o.count += 1;
                if (@abs(far) > @abs(o.up)) o.up = far;
            } else open = .{ .first = i, .last = i, .span = span, .count = 1, .up = far };
        }
        if (open) |o| finish(score, st, v, o.first, o.last, o.count, o.up);
    };
}
fn finish(score: *Score, st: usize, v: usize, first: usize, last: usize, count: usize, far: i32) void {
    if (count < 2) return;
    score.beams += 1;
    var two = false;
    const bar = score.meter.bar();
    for (score.items) |x| two = two or x.staff == st and x.voice == 1 and x.at / bar == score.items[first].at / bar;
    for (score.items[first .. last + 1]) |*x| if (x.staff == st and x.voice == v and x.count > 0) {
        x.beam = score.beams;
        if (!two and score.clefs[0] != .drums) x.up = far < 0;
    };
}

test "a swung eighth finds back to its even place" {
    for (0..4 * beat / 30) |i| {
        const at: u32 = @intCast(i * 30);
        try equal(at, straight(swung(at, true), true));
        try expect(i == 0 or swung(at, true) > swung(at - 30, true));
        try equal(at, swung(at, false));
    }
    try equal(640, swung(480, true));
}
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const says = std.testing.expectEqualStrings;
const alloc_t = std.testing.allocator;
/// A score as a line of text: the values with their dots and threes, the notes, and
/// what stands beside them.
fn told(s: *const Score, buf: []u8) ![]const u8 {
    var w = std.Io.Writer.fixed(buf);
    var bar: u32 = 0;
    for (s.items, 0..) |x, i| {
        if (x.at / s.meter.bar() != bar) {
            bar = x.at / s.meter.bar();
            try w.writeAll("| ");
        }
        _ = i;
        if (x.staff == 1) try w.writeAll("_");
        if (x.voice == 1) try w.writeAll("^");
        if (x.whole) {
            try w.writeAll("R ");
            continue;
        }
        try w.print("{d}{s}{s}", .{ @as(u32, 1) << x.value.size, if (x.value.dotted) "." else "", if (x.value.triplet) "t" else "" });
        if (x.count == 0) try w.writeAll("r");
        for (x.slice()) |h| {
            var small: [4]u8 = undefined;
            const n = h.name.text(&small);
            try w.print("{s}{c}{s}{d}{s}", .{ if (h.held) "~" else "", std.ascii.toLower(n[0]), if (h.shown) (if (n.len > 1) n[1..] else "=") else "", @divFloor(h.place, 7), if (h.tied) "~" else "" });
        }
        try w.writeByte(' ');
    }
    return std.mem.trimEnd(u8, w.buffered(), " ");
}
fn look(notes: []const Note, how: Options, wants: []const u8) !void {
    var s = try write(alloc_t, notes, how);
    defer s.deinit();
    var buf: [2048]u8 = undefined;
    try says(wants, try told(&s, &buf));
}
test "programmed chords keep a short rest and a final triplet release" {
    for ([_]u32{ 120, 160, 320, 640, 840, 3840 + 320 }) |ticks| {
        var score = try write(alloc_t, &.{.{ .start = 0, .length = ticks, .pitch = 60 }}, .{ .long = ticks, .fine = 8, .exact = true });
        defer score.deinit();
        var duration: u32 = 0;
        for (score.items) |item| {
            if (item.count > 0) duration += item.value.ticks();
        }
        try std.testing.expectEqual(ticks, duration);
    }
}
test "lengths become values that show the beats" {
    const bar = 4 * beat;
    const q = beat;
    const e = beat / 2;
    const x = beat / 4;
    try look(&.{}, .{ .long = bar }, "R");
    try look(&.{.{ .start = 0, .length = bar, .pitch = 60 }}, .{ .long = bar }, "1c4");
    try look(&.{.{ .start = 0, .length = 3 * q, .pitch = 60 }}, .{ .long = bar }, "2.c4 4r");
    // An eighth late: the middle of the bar stays in sight.
    try look(&.{.{ .start = e, .length = 3 * q, .pitch = 60 }}, .{ .long = bar }, "8r 4.c4~ 4.~c4 8r");
    try look(&.{ .{ .start = 0, .length = e, .pitch = 60 }, .{ .start = e, .length = q, .pitch = 62 }, .{ .start = e + q, .length = e, .pitch = 64 } }, .{ .long = bar }, "8c4 4d4 8e4 2r");
    try look(&.{ .{ .start = 0, .length = 3 * x, .pitch = 60 }, .{ .start = 3 * x, .length = x, .pitch = 62 } }, .{ .long = bar }, "8.c4 16d4 4r 2r");
    // Over the bar line it is tied.
    try look(&.{.{ .start = 3 * q, .length = 2 * q, .pitch = 60 }}, .{ .long = 2 * bar }, "2r 4r 4c4~ | 4~c4 4r 2r");
    try look(&.{.{ .start = 0, .length = 5 * x, .pitch = 60 }}, .{ .long = bar }, "4c4~ 16~c4 16r 8r 2r");
}
test "played notes become the ones that were meant" {
    // A little early, a little late, and let go too soon.
    try look(&.{ .{ .start = 12, .length = 800, .pitch = 60 }, .{ .start = 930, .length = 850, .pitch = 62 }, .{ .start = 1960, .length = 1700, .pitch = 64 } }, .{ .long = 3840 }, "4c4 4d4 2e4");
    // Three in the time of two, and then two again.
    try look(&.{ .{ .start = 5, .length = 300, .pitch = 60 }, .{ .start = 325, .length = 300, .pitch = 62 }, .{ .start = 636, .length = 300, .pitch = 64 }, .{ .start = 960, .length = 460, .pitch = 65 }, .{ .start = 1440, .length = 470, .pitch = 67 } }, .{ .long = 3840 }, "8tc4 8td4 8te4 8f4 8g4 2r");
    try look(&.{ .{ .start = 0, .length = 640, .pitch = 60 }, .{ .start = 640, .length = 320, .pitch = 62 } }, .{ .long = 3840 }, "4tc4 8td4 4r 2r");
    // Swung eighths are even ones on paper.
    try look(&.{ .{ .start = 0, .length = 620, .pitch = 60 }, .{ .start = 640, .length = 300, .pitch = 62 }, .{ .start = 960, .length = 640, .pitch = 60 }, .{ .start = 1600, .length = 320, .pitch = 62 } }, .{ .long = 3840, .swing = true }, "8c4 8d4 8c4 8d4 2r");
}
test "a sign stands only where it says something new" {
    const e = beat / 2;
    const g = Key{ .tonic = 7 };
    // F sharp is in the signature, F natural is not, and holds until the bar ends.
    var notes: [10]Note = undefined;
    for ([_]u7{ 66, 65, 65, 66, 67, 68, 69, 69, 65, 65 }, &notes, 0..) |p, *n, i| n.* = .{ .start = @intCast(i * e), .length = e, .pitch = p };
    try look(&notes, .{ .long = 2 * 3840, .key = g }, "8f4 8f=4 8f4 8f#4 8g4 8g#4 8a4 8a4 | 8f=4 8f4 4r 2r");
    // Somebody wants a flat there.
    try look(&.{.{ .start = 0, .length = 3840, .pitch = 66, .sign = .flat }}, .{ .long = 3840 }, "1gb4");
    // And a chord knows its own names.
    try look(&.{.{ .start = 0, .length = 3840, .pitch = 68 }}, .{ .long = 3840 }, "1ab4");
    try look(&.{.{ .start = 0, .length = 3840, .pitch = 68 }}, .{ .long = 3840, .chords = &.{.{ .at = 0, .chord = Chord.read("E7").? }} }, "1g#4");
}
test "two hands get two staves, and two things at once two voices" {
    try look(&.{ .{ .start = 0, .length = 3840, .pitch = 36 }, .{ .start = 0, .length = 3840, .pitch = 64 }, .{ .start = 0, .length = 3840, .pitch = 67 } }, .{ .long = 3840 }, "1e4g4 _1c2");
    try look(&.{ .{ .start = 0, .length = 3840, .pitch = 60 }, .{ .start = 0, .length = 1920, .pitch = 72 }, .{ .start = 1920, .length = 1920, .pitch = 74 } }, .{ .long = 3840 }, "2c5 ^1c4 2d5");
    try look(&.{.{ .start = 0, .length = 3840, .pitch = 40 }}, .{ .long = 3840 }, "1e2");
    try look(&.{.{ .start = 0, .length = 3840, .pitch = 40 }}, .{ .long = 3840, .staves = .both }, "R _1e2");
}
test "beats in threes, sevens and fives fill their bars" {
    const e = beat / 2;
    try look(&.{ .{ .start = 0, .length = 3 * e, .pitch = 60 }, .{ .start = 3 * e, .length = 2 * e, .pitch = 62 }, .{ .start = 5 * e, .length = e, .pitch = 64 } }, .{ .long = 6 * e, .meter = .{ .beats = 6, .unit = 8 } }, "4.c4 4d4 8e4");
    try look(&.{.{ .start = 0, .length = 3 * beat, .pitch = 60 }}, .{ .long = 3 * beat, .meter = .{ .beats = 3 } }, "2.c4");
}
test "drums stand where drummers look for them" {
    const e = beat / 2;
    try look(&.{ .{ .start = 0, .length = 10, .pitch = 36 }, .{ .start = 0, .length = 10, .pitch = 42 }, .{ .start = e, .length = 10, .pitch = 42 }, .{ .start = beat, .length = 10, .pitch = 38 } }, .{ .long = 3840, .drums = true }, "8c4c5 8c5 4c5 2r");
}
test "whatever is played, every bar is full and no note is lost" {
    var random = std.Random.DefaultPrng.init(12);
    const r = random.random();
    for (0..600) |round| {
        var notes: [60]Note = undefined;
        const any = r.uintAtMost(usize, notes.len);
        const long = 1 + r.uintLessThan(u32, 12 * beat);
        // As dense as two hands can play.
        const n = @min(any, 4 + long / 120);
        for (notes[0..n]) |*x| x.* = .{ .start = r.uintLessThan(u32, long + 100), .length = r.uintLessThan(u32, 3 * beat), .pitch = r.int(u7), .sign = r.enumValue(Sign), .touch = r.enumValue(Touch) };
        const meter = meters[r.uintLessThan(usize, meters.len)];
        var s = try write(alloc_t, notes[0..n], .{ .long = long, .meter = meter, .key = .{ .tonic = r.uintLessThan(u4, 12), .scale = r.uintLessThan(u6, keys.scales.len) }, .staves = r.enumValue(Staves), .drums = round % 7 == 0, .fine = if (r.boolean()) 4 else 8, .swing = r.boolean(), .triplets = r.boolean() });
        defer s.deinit();
        var at: [2][2]u32 = @splat(@splat(0));
        const bar = meter.bar();
        for (s.items) |*x| {
            const t = &at[x.staff][x.voice];
            // The second voice may leave out bars.
            if (x.voice == 1 and x.at % bar == 0) t.* = x.at;
            try equal(t.*, x.at);
            t.* = if (x.whole) x.at + bar else x.end();
            try expect(x.count == 0 or x.at / bar == (x.end() - 1) / bar);
            for (x.slice()) |h| if (!round_drums(round)) try equal(@as(?u7, notes[h.note].pitch), Spelled.pitch(h.place, h.name.alter));
        }
        try equal(s.bars * bar, at[0][0]);
        if (s.staves == 2) try equal(s.bars * bar, at[1][0]);
        // More than two things at once are cut short, but each of them begins somewhere.
        for (notes[0..n], 0..) |x, i| if (x.start + beat < s.bars * bar) {
            const seen = for (s.items) |*y| {
                if (for (y.slice()) |h| {
                    if (h.note == i) break true;
                } else false) break true;
            } else false;
            try expect(seen);
        };
    }
}
fn round_drums(round: usize) bool {
    return round % 7 == 0;
}
