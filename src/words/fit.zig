//! Syllables and notes: which notes of a melody a syllable is sung on, and a rhythm and a
//! melody for words that have none yet. All times are ticks of 1/960 beat.
const std = @import("std");
const theory = @import("theory");
const Key = theory.Key;
const Chord = theory.Chord;
const beat = 960;

pub const Note = struct { start: u32, length: u32, pitch: u7 = 60, velocity: u7 = 90 };
/// One syllable. `weight` is how much it wants a strong beat, from 0 to 1.
pub const Unit = struct { weight: f32, last_of_line: bool = false, last_of_word: bool = true };
pub const Meter = struct {
    bar: u32 = 4 * beat,
    beat: u32 = beat,
};
/// How strong a place in the bar is, from 0 to 1.
pub fn strength(at: u32, m: Meter) f32 {
    const x = at % m.bar;
    if (x == 0) return 1;
    const beats = m.bar / m.beat;
    if (beats % 2 == 0 and x == m.bar / 2) return 0.8;
    if (x % m.beat == 0) return 0.55;
    if (x % (m.beat / 2) == 0) return 0.3;
    return 0.12;
}
/// How much a note stands out: by its place, how loud and long it is, and whether it is
/// higher than its neighbours.
fn accent(notes: []const Note, i: usize, m: Meter) f32 {
    const n = notes[i];
    const long: f32 = @min(1, @as(f32, @floatFromInt(n.length)) / @as(f32, @floatFromInt(2 * m.beat)));
    const loud: f32 = std.math.clamp((@as(f32, @floatFromInt(n.velocity)) - 40) / 80, 0, 1);
    const left: i32 = if (i > 0) notes[i - 1].pitch else n.pitch;
    const right: i32 = if (i + 1 < notes.len) notes[i + 1].pitch else n.pitch;
    const high = std.math.clamp(@as(f32, @floatFromInt(2 * @as(i32, n.pitch) - left - right)) / 14 + 0.5, 0, 1);
    return 0.5 * strength(n.start, m) + 0.15 * loud + 0.2 * long + 0.15 * high;
}
/// How much of a pause comes after a note, from 0 to 1.
fn pause(notes: []const Note, i: usize, m: Meter) f32 {
    if (i + 1 >= notes.len) return 1;
    const n = notes[i];
    const gap: f32 = @floatFromInt(notes[i + 1].start -| (n.start + n.length));
    const long: f32 = @floatFromInt(n.length);
    const b: f32 = @floatFromInt(m.beat);
    return @min(1, gap / b * 1.6 + @max(0, long / b - 1) * 0.35);
}
/// So many notes one syllable can be sung on.
const widest = 8;
/// Lays the syllables on the notes: each of them gets one or more that follow each other.
/// `out` gets the first note of each. If there are more syllables than notes, the first
/// ones get one each. Says how many have a note.
pub fn lay(alloc: std.mem.Allocator, units: []const Unit, notes: []const Note, m: Meter, out: []u32) !usize {
    const s = units.len;
    const n = notes.len;
    if (s >= n) {
        const both = @min(s, n);
        for (out[0..both], 0..) |*x, i| x.* = @intCast(i);
        return both;
    }
    if (s == 0) return 0;
    const never = 1e9;
    const accents = try alloc.alloc(f32, n);
    defer alloc.free(accents);
    const pauses = try alloc.alloc(f32, n);
    defer alloc.free(pauses);
    for (accents, pauses, 0..) |*a, *p, i| {
        a.* = accent(notes, i, m);
        p.* = pause(notes, i, m);
    }
    var now = try alloc.alloc(f32, n + 1);
    defer alloc.free(now);
    var next = try alloc.alloc(f32, n + 1);
    defer alloc.free(next);
    // How many notes the syllable got that ends here.
    const from = try alloc.alloc(u16, s * (n + 1));
    defer alloc.free(from);
    @memset(now, never);
    now[0] = 0;
    // Notes that are too many for all syllables go to the last ones, or stay without any.
    for (units, 0..) |u, i| {
        @memset(next, never);
        const row = from[i * (n + 1) ..][0 .. n + 1];
        for (i..n) |a| {
            if (now[a] >= never) continue;
            var inner: f32 = 0;
            for (1..widest + 1) |k| {
                const z = a + k;
                if (z > n) break;
                // A pause within a syllable is hardly ever meant.
                if (k > 1) inner += 0.3 + 1.6 * pauses[z - 2] + 0.25 * (1 - u.weight);
                var cost = now[a] + 2 * @abs(u.weight - accents[a]) + inner;
                if (u.last_of_line) cost += 1.2 * (1 - pauses[z - 1]) else if (pauses[z - 1] > 0.4) cost += @as(f32, if (u.last_of_word) 0.5 else 1.3) * pauses[z - 1];
                if (cost < next[z]) {
                    next[z] = cost;
                    row[z] = @intCast(k);
                }
            }
        }
        std.mem.swap([]f32, &now, &next);
    }
    var end: usize = n;
    for (s..n + 1) |z| if (now[z] + 0.35 * @as(f32, @floatFromInt(n - z)) < now[end] + 0.35 * @as(f32, @floatFromInt(n - end))) {
        end = z;
    };
    var i = s;
    while (i > 0) {
        i -= 1;
        end -= from[i * (n + 1) + end];
        out[i] = @intCast(end);
    }
    return s;
}
/// How well the words lie on their notes, from 0 to 1: whether what is strong in the one
/// is strong in the other.
pub fn agreement(units: []const Unit, notes: []const Note, on: []const u32, m: Meter) f32 {
    if (on.len == 0) return 1;
    var far: f32 = 0;
    for (units[0..on.len], on) |u, i| far += @abs(u.weight - accent(notes, i, m));
    return @max(0, 1 - far / @as(f32, @floatFromInt(on.len)));
}

pub const Mode = enum { sing, speak };
pub const Options = struct {
    meter: Meter = .{},
    /// Beats for each line. Zero lets the number of syllables decide.
    beats: u32 = 0,
    mode: Mode = .sing,
    key: Key = .{},
    /// The chords of the song, whose round begins `at` ticks before the first line.
    chords: ?*const theory.Harmony = null,
    at: f64 = 0,
    /// Where the voice is at home, and how far it goes to both sides.
    middle: u7 = 67,
    reach: u7 = 8,
    seed: u32 = 1,
};
/// So many bars are enough for a line at an easy pace.
fn barsFor(count: usize, o: *const Options) u32 {
    if (o.beats > 0) return @max(1, (o.beats * o.meter.beat + o.meter.bar - 1) / o.meter.bar);
    // Whoever sings takes about an eighth and a half for a syllable, and whoever speaks one
    // sixteenth or a little more.
    const one: u32 = if (o.mode == .sing) o.meter.beat * 3 / 4 else o.meter.beat * 3 / 8;
    const wants = @as(u32, @intCast(count)) * one + o.meter.beat / 2;
    var bars: u32 = 1;
    while (bars * o.meter.bar < wants and bars < 8) bars *= 2;
    return bars;
}
const most_slots = 256;
/// The rhythm of one line: which steps of the grid its syllables begin on.
fn rhythm(units: []const Unit, slots: usize, grid: u32, o: *const Options, r: std.Random, out: []u16) void {
    const n = units.len;
    const never = 1e9;
    var cost: [most_slots]f32 = undefined;
    // For each syllable and each slot where it can be, the slot of the one before it.
    var from: [most_slots][most_slots]u8 = undefined;
    // A breath before the next line, if there is time for one.
    const free = slots - n;
    const rest = @min(free, @max(1, slots / 8));
    const last = slots - 1 - rest;
    const even: f32 = @as(f32, @floatFromInt(last)) / @as(f32, @floatFromInt(@max(1, n - 1)));
    for (0..slots) |p| cost[p] = if (p + n <= last + 1) want(units[0], p, grid, o, r) + 0.35 * @as(f32, @floatFromInt(p * grid)) / beat else never;
    for (units[1..], 1..) |u, i| {
        var next: [most_slots]f32 = undefined;
        for (0..slots) |p| {
            next[p] = never;
            if (p < i or p + (n - i) > last + 1) continue;
            const own = want(u, p, grid, o, r);
            for (i - 1..p) |q| {
                if (cost[q] >= never) continue;
                const step: f32 = @floatFromInt(p - q);
                // What belongs to one word stays together.
                const loose: f32 = if (units[i - 1].last_of_word) 0.16 else 0.4;
                const wide = @abs(step - @min(even, 4)) * loose;
                const x = cost[q] + own + wide;
                if (x < next[p]) {
                    next[p] = x;
                    from[i][p] = @intCast(q);
                }
            }
        }
        cost = next;
    }
    var at: usize = 0;
    for (0..slots) |p| if (cost[p] < cost[at] or cost[at] >= never) {
        at = p;
    };
    var i = n;
    while (i > 0) {
        i -= 1;
        out[i] = @intCast(at);
        if (i > 0) at = from[i][at];
    }
}
fn want(u: Unit, slot: usize, grid: u32, o: *const Options, r: std.Random) f32 {
    const s = strength(@intCast(slot * grid), o.meter);
    return 1.7 * @abs(u.weight - s) + 0.5 * r.float(f32);
}
/// Writes one note for each syllable. `lines` says how many syllables each line has. Lines
/// that come in pairs share a melody and end it in two ways, like a question and its
/// answer. Says how many ticks all of it takes.
pub fn compose(alloc: std.mem.Allocator, units: []const Unit, lines: []const u32, o: Options, out: *std.ArrayList(Note)) !u32 {
    var random = std.Random.DefaultPrng.init(o.seed);
    var at: u32 = 0;
    var first: usize = 0;
    // The two melodies, as steps of the scale from the middle, and what they were made for.
    var tunes: [2][64]i8 = @splat(@splat(0));
    var known: [2]usize = @splat(0);
    var beats: [2][64]u16 = undefined;
    var last: u7 = o.middle;
    for (lines, 0..) |count, k| {
        defer first += count;
        if (count == 0) continue;
        const own = units[first..][0..count];
        const bars = barsFor(count, &o);
        const long = bars * o.meter.bar;
        var grid: u32 = if (o.mode == .sing) o.meter.beat / 2 else o.meter.beat / 4;
        while (long / grid < count + @max(1, count / 5) and grid > 60) grid /= 2;
        const slots = long / grid;
        if (count > slots or slots > most_slots) return error.TooManySyllables;
        const steps = try alloc.alloc(u16, count);
        defer alloc.free(steps);
        const pair = k % 2;
        if (k >= 2 and known[pair] == count and count <= 64) @memcpy(steps, beats[pair][0..count]) else {
            rhythm(own, slots, grid, &o, random.random(), steps);
            if (count <= 64) @memcpy(beats[pair][0..count], steps);
        }
        const answer = k % 2 == 1 or k + 1 == lines.len;
        for (own, steps, 0..) |u, p, i| {
            const start = at + @as(u32, p) * grid;
            const until = if (i + 1 < count) at + @as(u32, steps[i + 1]) * grid else at + long;
            var length = until - start;
            // The last one is held for a while, and leaves time for a breath.
            if (i + 1 == count) length = @max(grid, @min(length - @min(length / 2, o.meter.beat / 2), 2 * o.meter.beat));
            if (u.last_of_word and i + 1 < count) length = @min(length, 2 * o.meter.beat);
            var note = Note{ .start = start, .length = length, .velocity = @intFromFloat(72 + 34 * u.weight) };
            if (o.mode == .speak) {
                note.pitch = o.middle;
                note.length = @max(60, length * 7 / 8);
            } else {
                const again: ?i8 = if (k >= 2 and i < known[pair] and i < 64) tunes[pair][i] else null;
                const place = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, count - 1)));
                note.pitch = pitch(&o, start, u, last, place, i + 1 == count, answer, again, random.random());
                if (k < 2 and i < 64) tunes[pair][i] = @intCast(@as(i32, note.pitch) - o.middle);
            }
            last = note.pitch;
            try out.append(alloc, note);
        }
        if (k < 2) known[pair] = @min(64, count);
        at += long;
    }
    return at;
}
fn pitch(o: *const Options, start: u32, u: Unit, last: u7, place: f32, end: bool, answer: bool, again: ?i8, r: std.Random) u7 {
    const chord: ?Chord = if (o.chords) |h| if (h.on()) (if (h.find(h.within(o.at + @as(f64, @floatFromInt(start))))) |i| h.steps[i].chord else null) else null else null;
    const tones: u12 = if (chord) |c| c.mask() else blk: {
        // Without chords there is still the one of the key.
        const dark = o.key.dark();
        const set: u12 = if (dark) 0b10001001 else 0b10010001;
        break :blk std.math.rotl(u12, set, @as(u32, o.key.tonic));
    };
    // A line rises to its middle and comes down again.
    const arch = @sin(place * std.math.pi) * 4 - 1;
    var best: u7 = o.middle;
    var least: f32 = 1e9;
    const low = @max(0, @as(i32, o.middle) - o.reach);
    const high = @min(127, @as(i32, o.middle) + o.reach);
    var p: i32 = low;
    while (p <= high) : (p += 1) {
        const class: u4 = @intCast(@mod(p, 12));
        const in_chord = tones >> class & 1 != 0;
        if (!in_chord and !o.key.has(class)) continue;
        var x: f32 = 0;
        if (!in_chord) x += 0.4 + 2.2 * u.weight;
        if (end) {
            if (!in_chord) x += 3;
            if (answer and class != o.key.tonic) x += 1.6;
            if (!answer and class == o.key.tonic) x += 1.2;
        }
        const leap: f32 = @floatFromInt(@abs(p - last));
        x += if (leap == 0) 0.55 else if (leap <= 2) 0 else if (leap <= 5) 0.35 + 0.1 * leap else 0.25 * leap;
        x += 0.13 * @abs(@as(f32, @floatFromInt(p - o.middle)) - arch);
        if (again) |z| if (!end) {
            x += 0.9 * @abs(@as(f32, @floatFromInt(p - o.middle - z)));
        };
        x += 0.7 * r.float(f32);
        if (x < least) {
            least = x;
            best = @intCast(p);
        }
    }
    return best;
}

const expect = std.testing.expect;
fn unitsOf(comptime weights: []const f32) [weights.len]Unit {
    var u: [weights.len]Unit = undefined;
    for (&u, weights, 0..) |*x, w, i| x.* = .{ .weight = w, .last_of_line = i + 1 == weights.len };
    return u;
}
test "syllables find their notes, and what is too many for them is sung on one vowel" {
    const alloc = std.testing.allocator;
    // Two lines with a pause between them, and one note more than syllables.
    const u = unitsOf(&.{ 1, 0.1, 1 }) ++ unitsOf(&.{ 1, 0.1, 1 });
    var notes: [7]Note = undefined;
    for ([_]u32{ 0, 480, 960, 3840, 4320, 4800, 5280 }, &notes, 0..) |s, *n, i| n.* = .{ .start = s, .length = if (i == 2) 960 else 480 };
    var on: [6]u32 = undefined;
    try expect(try lay(alloc, &u, &notes, .{}, &on) == 6);
    try expect(on[0] == 0 and on[1] == 1 and on[2] == 2 and on[3] == 3);
    try expect(agreement(&u, &notes, &on, .{}) > 0.6);
    try expect(try lay(alloc, &u, notes[0..4], .{}, &on) == 4);
    try expect(try lay(alloc, &.{}, &notes, .{}, &on) == 0);
}
test "any syllables get notes in order, as long as there are enough" {
    const alloc = std.testing.allocator;
    var random = std.Random.DefaultPrng.init(4);
    const r = random.random();
    for (0..300) |_| {
        var u: [40]Unit = undefined;
        const s = r.uintAtMost(usize, 40);
        for (u[0..s]) |*x| x.* = .{ .weight = r.float(f32), .last_of_line = r.uintLessThan(u32, 6) == 0, .last_of_word = r.boolean() };
        var notes: [90]Note = undefined;
        const n = r.uintAtMost(usize, 90);
        var at: u32 = 0;
        for (notes[0..n]) |*x| {
            x.* = .{ .start = at, .length = r.intRangeAtMost(u32, 1, 2000), .pitch = r.int(u7), .velocity = r.int(u7) };
            at += r.intRangeAtMost(u32, 1, 3000);
        }
        var on: [40]u32 = undefined;
        const k = try lay(alloc, u[0..s], notes[0..n], .{}, &on);
        // Eight notes are the most for one, so there can be some left at the end.
        try expect(k == @min(s, n));
        for (on[0..k], 0..) |x, i| try expect(x < n and (i == 0 or x > on[i - 1]));
    }
}
test "words get a rhythm and a melody that keeps to the bar and to the chords" {
    const alloc = std.testing.allocator;
    var h = theory.Harmony{};
    for ([_][]const u8{ "Am", "F", "C", "G" }, 0..) |c, i| _ = h.put(@intCast(i * 3840), Chord.read(c).?);
    const line = unitsOf(&.{ 0.3, 0.1, 1, 0.05, 0.3, 0.1, 0.85 });
    const u = line ++ line ++ line ++ line;
    for ([_]Mode{ .sing, .speak }) |mode| for (0..40) |seed| {
        var notes: std.ArrayList(Note) = .empty;
        defer notes.deinit(alloc);
        const long = try compose(alloc, &u, &.{ 7, 7, 7, 7 }, .{ .mode = mode, .key = .{ .tonic = 9, .scale = Key.minor }, .chords = &h, .seed = @intCast(seed) }, &notes);
        try expect(notes.items.len == u.len and long % 3840 == 0);
        var strong: f32 = 0;
        for (notes.items, 0..) |x, i| {
            if (i > 0) try expect(x.start >= notes.items[i - 1].start + notes.items[i - 1].length);
            try expect(x.start + x.length <= long and x.pitch >= 59 and x.pitch <= 75);
            if (u[i].weight > 0.8) strong += strength(x.start, .{});
            if (mode == .sing) try expect(h.key == null and (Key{ .tonic = 9, .scale = Key.minor }).has(@intCast(x.pitch % 12)));
        }
        // What has stress is mostly on a beat.
        try expect(strong / 8 > 0.5);
        // The same seed writes the same.
        var again: std.ArrayList(Note) = .empty;
        defer again.deinit(alloc);
        _ = try compose(alloc, &u, &.{ 7, 7, 7, 7 }, .{ .mode = mode, .key = .{ .tonic = 9, .scale = Key.minor }, .chords = &h, .seed = @intCast(seed) }, &again);
        for (notes.items, again.items) |a, b| try expect(std.meta.eql(a, b));
    };
}
test "a rhythm is found for any number of syllables" {
    const alloc = std.testing.allocator;
    var random = std.Random.DefaultPrng.init(9);
    const r = random.random();
    for (0..200) |i| {
        var u: [80]Unit = undefined;
        for (&u) |*x| x.* = .{ .weight = r.float(f32), .last_of_word = r.boolean() };
        const n: u32 = @intCast(1 + i % 60);
        var notes: std.ArrayList(Note) = .empty;
        defer notes.deinit(alloc);
        const bars = [_]Meter{ .{}, .{ .bar = 2880 }, .{ .bar = 2880, .beat = 1440 }, .{ .bar = 3360, .beat = 480 } };
        const o = Options{ .meter = bars[i % 4], .beats = @intCast(4 * (i % 3)), .mode = if (i % 2 == 0) .sing else .speak, .seed = @intCast(i) };
        _ = compose(alloc, u[0..n], &.{n}, o, &notes) catch |e| {
            try expect(e == error.TooManySyllables);
            continue;
        };
        for (notes.items[1..], notes.items[0 .. notes.items.len - 1]) |b, a| try expect(b.start >= a.start + a.length and a.length > 0);
    }
}
