//! Which key and which chords some notes make.
const std = @import("std");
const keys = @import("key.zig");
const Key = keys.Key;
const Chord = @import("chord.zig");

/// Ticks, and the key of the piano.
pub const Note = struct { start: u32, length: u32, pitch: u7 };

/// How much each step of the scale is worth in a piece in major and in minor, after
/// the listening tests of Krumhansl and Kessler.
const profiles = [2][12]f32{
    .{ 6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88 },
    .{ 6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17 },
};
/// The key that fits best, or null without any notes.
pub fn keyOf(notes: []const Note) ?Key {
    var w: [12]f32 = @splat(0);
    var last: ?Note = null;
    var first: ?Note = null;
    for (notes) |n| {
        w[n.pitch % 12] += @min(3840, @as(f32, @floatFromInt(n.length)));
        // The deepest note at the beginning and at the end is often the tonic.
        if (first == null or n.start == first.?.start and n.pitch < first.?.pitch) first = n;
        if (last == null or n.start > last.?.start or n.start == last.?.start and n.pitch < last.?.pitch) last = n;
    }
    var sum: f32 = 0;
    for (w) |x| sum += x;
    if (sum <= 0) return null;
    w[first.?.pitch % 12] += sum * 0.06;
    w[last.?.pitch % 12] += sum * 0.06;
    var best = Key{};
    var most: f32 = -2;
    for (&profiles, 0..) |*p, scale| for (0..12) |tonic| {
        const x = alike(&w, p, tonic);
        if (x > most) {
            most = x;
            best = .{ .tonic = @intCast(tonic), .scale = @intCast(scale) };
        }
    };
    return best;
}
fn alike(w: *const [12]f32, p: *const [12]f32, tonic: usize) f32 {
    var a: f32 = 0;
    var b: f32 = 0;
    for (w, p) |x, y| {
        a += x / 12;
        b += y / 12;
    }
    var xy: f32 = 0;
    var xx: f32 = 0;
    var yy: f32 = 0;
    for (0..12) |i| {
        const x = w[(i + tonic) % 12] - a;
        const y = p[i] - b;
        xy += x * y;
        xx += x * x;
        yy += y * y;
    }
    return if (xx == 0) 0 else xy / @sqrt(xx * yy);
}

pub const Found = struct { at: u32, chord: Chord };
const states = 12 * Chord.kinds.len;
const most_parts = 1024;
/// The chords one after the other, on whole parts of `by` ticks. A change has to be
/// worth it, so passing notes do not make one. Parts where nothing sounds belong to the
/// chord before them.
pub fn chordsOf(alloc: std.mem.Allocator, notes: []const Note, long: u32, by: u32, key: ?Key, out: []Found) ![]Found {
    const parts = @min(most_parts, (long + by - 1) / by);
    if (parts == 0 or out.len == 0) return out[0..0];
    const Part = struct { w: [12]f32 = @splat(0), low: u8 = 255, sum: f32 = 0 };
    const list = try alloc.alloc(Part, parts);
    defer alloc.free(list);
    @memset(list, .{});
    for (notes) |n| {
        if (n.start >= long) continue;
        var k = n.start / by;
        const end = @min(long, n.start + n.length);
        while (k < parts and k * by < end) : (k += 1) {
            const over = @min(end, (k + 1) * by) - @max(n.start, k * by);
            // A note that only reaches over from before hardly counts.
            if (over * 8 < by and n.start < k * by) continue;
            const share = @as(f32, @floatFromInt(over)) / @as(f32, @floatFromInt(by));
            const p = &list[k];
            p.w[n.pitch % 12] += @min(1, share + 0.1);
            p.sum += share;
            if (share >= 0.2) p.low = @min(p.low, n.pitch);
        }
    }
    const Cell = struct { score: f32, from: u16 };
    const cells = try alloc.alloc([states]Cell, parts);
    defer alloc.free(cells);
    for (cells, list, 0..) |*row, *p, k| {
        var top: usize = 0;
        if (k > 0) for (cells[k - 1], 0..) |c, i| {
            if (c.score > cells[k - 1][top].score) top = i;
        };
        var own: [states]f32 = @splat(-0.4);
        var room: [states]Chord.Match = undefined;
        if (p.sum == 0) own = @splat(0) else for (Chord.find(&p.w, if (p.low < 128) @intCast(p.low % 12) else null, key, &room)) |m| {
            own[numberOf(m.chord)] = m.score;
        }
        // It changes more easily on every second and every fourth part.
        const price: f32 = if (k % 4 == 0) 0.12 else if (k % 2 == 0) 0.2 else 0.32;
        for (row, own, 0..) |*c, x, i| {
            if (k == 0) {
                c.* = .{ .score = x, .from = @intCast(i) };
                continue;
            }
            const stay = cells[k - 1][i].score;
            const change = cells[k - 1][top].score - price;
            c.* = if (stay >= change) .{ .score = stay + x, .from = @intCast(i) } else .{ .score = change + x, .from = @intCast(top) };
        }
    }
    var i: usize = 0;
    for (cells[parts - 1], 0..) |c, n| if (c.score > cells[parts - 1][i].score) {
        i = n;
    };
    const way = try alloc.alloc(u16, parts);
    defer alloc.free(way);
    var k = parts;
    while (k > 0) {
        k -= 1;
        way[k] = @intCast(i);
        i = cells[k][i].from;
    }
    var n: usize = 0;
    k = 0;
    while (k < parts) {
        var end = k + 1;
        while (end < parts and way[end] == way[k]) end += 1;
        defer k = end;
        // Silence before the first note is no chord.
        var begin = k;
        while (begin < end and list[begin].sum == 0) begin += 1;
        if (begin == end) continue;
        if (n > 0) begin = k;
        var c = Chord{ .root = @intCast(way[k] / Chord.kinds.len), .kind = Chord.kinds[way[k] % Chord.kinds.len] };
        // Its lowest note is that of most of it.
        var lows: [12]u32 = @splat(0);
        for (list[k..end]) |p| if (p.low < 128) {
            lows[p.low % 12] += 1;
        };
        const low: u4 = @intCast(std.mem.findMax(u32, &lows));
        if (low != c.root and lows[low] * 2 > end - k and c.mask() >> low & 1 != 0) c.bass = low;
        // A chord that is broken comes note by note. Within four parts, what is one more
        // note of the same chord is no new one.
        if (n > 0) {
            const old = &out[n - 1];
            const together = old.at / by / 4 == (end - 1) / 4 and old.chord.root == c.root;
            const a = old.chord.mask();
            const b = c.mask();
            if (together and (a & b == a or a & b == b)) {
                if (@popCount(b) > @popCount(a)) old.chord.kind = c.kind;
                continue;
            }
        }
        if (n == out.len) break;
        out[n] = .{ .at = @intCast(begin * by), .chord = c };
        n += 1;
    }
    return out[0..n];
}
fn numberOf(c: Chord) usize {
    return @as(usize, c.root) * Chord.kinds.len + @backingInt(c.kind);
}

const expect = std.testing.expect;
const alloc_t = std.testing.allocator;
const says = std.testing.expectEqualStrings;
test "the key of a tune is found, wherever it is" {
    // Frère Jacques, and the beginning of an old minor tune.
    const bright = [_]u7{ 60, 62, 64, 60, 60, 62, 64, 60, 64, 65, 67, 64, 65, 67, 67, 69, 67, 65, 64, 60, 60, 55, 60 };
    const dark = [_]u7{ 57, 57, 60, 57, 59, 57, 56, 57, 64, 62, 60, 59, 57, 56, 57 };
    for (0..12) |by| for ([_][]const u7{ &bright, &dark }, [_]u4{ 0, 9 }, [_]u6{ Key.major, Key.minor }) |tune, tonic, scale| {
        var notes: [32]Note = undefined;
        for (tune, 0..) |p, i| notes[i] = .{ .start = @intCast(i * 480), .length = 480, .pitch = p + @as(u7, @intCast(by)) };
        const k = keyOf(notes[0..tune.len]).?;
        try std.testing.expectEqual(Key{ .tonic = Chord.up(tonic, @intCast(by)), .scale = scale }, k);
    };
    try std.testing.expectEqual(null, keyOf(&.{}));
}
test "chords are found under a melody and with broken chords" {
    var notes: [128]Note = undefined;
    var n: usize = 0;
    const bar = 3840;
    const wanted = [_][]const u8{ "Dm7", "G7", "Cmaj7", "Am/C" };
    const played = [_][]const u7{ &.{ 38, 57, 60, 65 }, &.{ 43, 59, 62, 65 }, &.{ 36, 59, 64, 67 }, &.{ 36, 57, 64, 69 } };
    for (played, 0..) |list, i| for (list, 0..) |p, j| {
        // The second one is broken, note after note.
        const at: u32 = if (i == 1) @intCast(j * 480) else 0;
        notes[n] = .{ .start = @intCast(i * bar + at), .length = bar - at, .pitch = p };
        n += 1;
    };
    // A melody with notes that pass between.
    for ([_]u7{ 77, 76, 74, 72, 71, 72, 74, 77, 76, 74, 72, 71, 72, 71, 69, 72 }, 0..) |p, i| {
        notes[n] = .{ .start = @intCast(i * 960), .length = 480, .pitch = p };
        n += 1;
    }
    var out: [16]Found = undefined;
    const found = try chordsOf(alloc_t, notes[0..n], 4 * bar, 960, .{}, &out);
    try std.testing.expectEqual(wanted.len, found.len);
    for (found, wanted, 0..) |f, w, i| {
        var buf: [Chord.longest]u8 = undefined;
        try says(w, f.chord.text(.{}, &buf));
        try std.testing.expectEqual(i * bar, f.at);
    }
}
test "strange notes do no harm" {
    var random = std.Random.DefaultPrng.init(8);
    const r = random.random();
    for (0..60) |_| {
        var notes: [40]Note = undefined;
        const n = r.uintAtMost(usize, 40);
        for (notes[0..n]) |*x| x.* = .{ .start = r.uintLessThan(u32, 20000), .length = r.uintLessThan(u32, 9000), .pitch = r.int(u7) };
        var out: [6]Found = undefined;
        const long = r.uintLessThan(u32, 30000);
        const found = try chordsOf(alloc_t, notes[0..n], long, 1 + r.uintLessThan(u32, 4000), null, &out);
        for (found, 0..) |f, i| try expect(f.at < long and (i == 0 or f.at > found[i - 1].at));
        _ = keyOf(notes[0..n]);
    }
}
