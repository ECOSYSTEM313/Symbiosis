//! Which keys play a chord. Every chord of a row has many ways to lie on the
//! keyboard. This finds the row of them where the voices move the least, all chords
//! at once and not one after the other, and round to the first one if it repeats.
const std = @import("std");
const Chord = @import("chord.zig");

pub const most = 7;
pub const longest = 256;
pub const Lay = enum { close, open, wide };
pub const Style = struct {
    /// How many keys, without the bass.
    count: u8 = 4,
    lay: Lay = .close,
    /// The keys that they stay between, and one more for the bass, if it is wanted.
    low: u7 = 52,
    high: u7 = 76,
    bass: bool = true,
    /// Voices go the shortest way. Without it, every chord stands on its root.
    lead: bool = true,
    /// After the last chord comes the first one again.
    round: bool = true,
};
pub const Keys = struct {
    items: [most + 1]u7 = undefined,
    count: usize = 0,
    /// The first one is the bass.
    based: bool = false,
    pub fn slice(k: *const Keys) []const u7 {
        return k.items[0..k.count];
    }
    fn upper(k: *const Keys) []const u7 {
        return k.items[@intFromBool(k.based)..k.count];
    }
};
/// How far apart the bass is, at the most, and where it is at home.
const bass_low = 36;

fn bit(class: u4) u12 {
    return @as(u12, 1) << class;
}
/// Use distinct pitch classes until they run out. Keep the defining extension
/// and guide tones even in small arrangements. A separate bass already covers
/// its pitch class, including a slash bass on the third or fifth.
fn chosen(c: Chord, n: usize, based: bool) u12 {
    const list = c.tones();
    var set: u12 = if (based) 0 else bit(c.lowest());
    if (n > 1 and c.lowest() != c.root) set |= bit(c.root);
    for (0..7) |rank| for (list, 0..) |tone, i| {
        if (@popCount(set) >= n) return set;
        const class = Chord.up(c.root, tone[0]);
        const priority: usize = if (based and class == c.lowest()) 6 else switch (tone[1]) {
            1, 2, 3 => 0, // third or suspension
            5, 6 => 1, // sixth or seventh
            0 => 2,
            4 => if (tone[0] == 7) 5 else 1,
            else => if (i == list.len - 1) 2 else 3, // highest extension before inner colors
        };
        if (priority == rank) set |= bit(class);
    };
    return set;
}
const Ways = struct { list: [96]Keys = undefined, count: usize = 0 };

fn stack(start: u8, n: usize, set: u12, bass: ?u7) ?Keys {
    var k = Keys{ .based = bass != null };
    if (bass) |low| {
        k.items[0] = low;
        k.count = 1;
    }
    const end = k.count + n;
    var p = start;
    while (p <= 127) : (p += 1) {
        if (set & bit(@intCast(p % 12)) == 0) continue;
        k.items[k.count] = @intCast(p);
        k.count += 1;
        if (k.count == end) return k;
    }
    return null;
}

/// All ways that a chord can lie within the style.
fn waysOf(c: Chord, style: *const Style, w: *Ways) void {
    var n: usize = std.math.clamp(style.count, 1, most);
    const dyad = c.tones().len == 2;
    // A two-note symbol stays a pair in a sequence of larger chords. An
    // independent pedal under the pair occupies one additional key.
    if (dyad) n = @min(n, @as(usize, @popCount(c.mask())) - @intFromBool(style.bass));
    const set = chosen(c, n, style.bass);
    const bass: ?u7 = if (style.bass) @as(u7, bass_low) + Chord.up(c.lowest(), -@as(i32, bass_low % 12)) else null;
    // A slash bass stays at the bottom even when drop-two changes the order.
    const bottom: ?u4 = if (!style.bass and (c.bass != null or dyad or n == 2))
        c.lowest()
    else if (!style.lead)
        Chord.up(c.root, for (c.tones()) |tone| {
            if (set & bit(Chord.up(c.root, tone[0])) != 0) break @as(i32, tone[0]);
        } else 0)
    else
        null;
    w.count = 0;
    var start: u8 = style.low;
    while (start <= 127) : (start += 1) {
        if (set & bit(@intCast(start % 12)) == 0) continue;
        var k = stack(start, n, set, bass) orelse break;
        const own = k.items[@intFromBool(style.bass)..k.count];
        switch (style.lay) {
            .close => {},
            .open => if (n > 2 and own[n - 2] >= 12) {
                own[n - 2] -= 12;
            },
            .wide => for (own, 0..) |*x, i| if (i % 2 == 1 and x.* < 116) {
                x.* += 12;
            },
        }
        std.mem.sort(u7, own, {}, std.sort.asc(u7));
        // Shifting octaves can land two copies of a tone on the same key.
        // In that case keep the compact voicing rather than dropping a note.
        for (own[1..], 0..) |note, i| if (note == own[i]) {
            k = stack(start, n, set, bass).?;
            break;
        };
        if (bottom) |required| if (own[0] % 12 != required) continue;
        if (bass) |low| if (own[0] <= low) continue;
        // Close to each other in the depth they only rumble.
        if (n > 1 and own[0] < 48 and own[1] - own[0] < 5) continue;
        const fits = own[0] >= style.low and own[n - 1] <= style.high;
        if (!fits and (w.count > 0 or start + 12 <= style.high)) {
            if (own[0] >= style.low) break;
            continue;
        }
        if (w.count == w.list.len) break;
        w.list[w.count] = k;
        w.count += 1;
        if (!fits) break;
    }
    if (w.count == 0) {
        // Even an impossible register must preserve the inversion, distinct keys
        // and the optional lower bass. Every chord can fit above middle C.
        w.list[0] = stack(60 + @as(u8, bottom orelse 0), n, set, bass).?;
        w.count = 1;
    }
}
/// What a move costs: the way of every voice, with leaps that count more, and less for
/// a voice that stays. Voices in step a fifth or an octave apart sound like one.
fn way(a: *const Keys, b: *const Keys) f32 {
    const x = a.upper();
    const y = b.upper();
    const n = @min(x.len, y.len);
    var sum: f32 = 0;
    for (x[0..n], y[0..n], 0..) |p, q, i| {
        const by = @abs(fl(p) - fl(q));
        sum += by + if (by > 4) (by - 4) * 0.8 else 0;
        if (by == 0) sum -= 0.5;
        // One hears the top one best.
        if (i == n - 1) sum += by * 0.4;
        for (x[i + 1 .. n], y[i + 1 .. n]) |r, s| {
            const gap = r - p;
            if ((gap % 12 == 7 or gap % 12 == 0) and s -% q == gap and p != q) sum += 1.5;
        }
    }
    return sum;
}
fn fl(x: anytype) f32 {
    return @floatFromInt(x);
}
/// How far it is from the middle of its range.
fn rest(k: *const Keys, style: *const Style) f32 {
    const own = k.upper();
    var sum: f32 = 0;
    for (own) |p| sum += fl(p);
    return @abs(sum / fl(own.len) - fl(@as(u8, style.low) + style.high) / 2) * 0.35;
}
/// Fills `out` with the keys of all chords.
pub fn lead(alloc: std.mem.Allocator, chords: []const Chord, style: Style, out: []Keys) !void {
    std.debug.assert(out.len >= chords.len);
    if (chords.len == 0) return;
    if (chords.len > longest) return error.TooLong;
    const ways = try alloc.alloc(Ways, chords.len);
    defer alloc.free(ways);
    for (ways, chords) |*w, c| waysOf(c, &style, w);
    const Mark = struct { cost: f32, from: u8 };
    const marks = try alloc.alloc([96]Mark, chords.len);
    defer alloc.free(marks);
    var least: f32 = std.math.inf(f32);
    // If it goes round, the first chord is given and the way back to it counts.
    const starts = if (style.round and chords.len > 1) ways[0].count else 1;
    for (0..starts) |start| {
        for (ways[0].list[0..ways[0].count], 0..) |*k, i| marks[0][i] = .{ .cost = if (starts > 1 and i != start) std.math.inf(f32) else rest(k, &style), .from = 0 };
        for (1..chords.len) |n| for (ways[n].list[0..ways[n].count], 0..) |*k, i| {
            var best = Mark{ .cost = std.math.inf(f32), .from = 0 };
            for (ways[n - 1].list[0..ways[n - 1].count], 0..) |*j, from| {
                const cost = marks[n - 1][from].cost + way(j, k);
                if (cost < best.cost) best = .{ .cost = cost, .from = @intCast(from) };
            }
            best.cost += rest(k, &style);
            marks[n][i] = best;
        };
        const last = chords.len - 1;
        var end: usize = 0;
        var cost = std.math.inf(f32);
        for (ways[last].list[0..ways[last].count], 0..) |*k, i| {
            const x = marks[last][i].cost + if (starts > 1) way(k, &ways[0].list[start]) else 0;
            if (x < cost) {
                cost = x;
                end = i;
            }
        }
        if (cost >= least) continue;
        least = cost;
        var n = chords.len;
        while (n > 0) {
            n -= 1;
            out[n] = ways[n].list[end];
            end = marks[n][end].from;
        }
    }
}

const expect = std.testing.expect;
const alloc_t = std.testing.allocator;
fn row(comptime list: []const []const u8) [list.len]Chord {
    var out: [list.len]Chord = undefined;
    for (list, &out) |t, *c| c.* = Chord.read(t).?;
    return out;
}
fn pitchClasses(keys: *const Keys) u12 {
    var mask: u12 = 0;
    for (keys.slice()) |p| mask |= bit(@intCast(p % 12));
    return mask;
}
test "dyads stay two notes among full chords, including inversions with and without bass" {
    const chords = row(&.{ "C3", "Cm3/Eb", "C5/G", "Cmaj13/B", "C13/A", "Cm13" });
    for ([_]bool{ false, true }) |bass| for ([_]Lay{ .close, .open, .wide }) |lay| {
        var out: [chords.len]Keys = undefined;
        try lead(alloc_t, &chords, .{ .count = 7, .bass = bass, .lay = lay }, &out);
        for (chords, &out) |c, *k| {
            try std.testing.expectEqual(if (c.tones().len == 2) @as(usize, 2) else 7 + @as(usize, @intFromBool(bass)), k.count);
            try std.testing.expectEqual(c.mask(), pitchClasses(k));
            if (bass or c.bass != null or c.tones().len == 2) try std.testing.expectEqual(c.lowest(), k.items[0] % 12);
            for (k.slice()[1..], 0..) |p, j| try expect(p > k.items[j]);
        }
    };
}
test "a thirteenth retains its highest extension in four voices and a slash pedal stays lowest" {
    const chords = row(&.{ "C13", "Cmaj13", "Cm13", "C/F#" });
    for ([_]bool{ false, true }) |bass| {
        var out: [chords.len]Keys = undefined;
        try lead(alloc_t, &chords, .{ .count = 4, .bass = bass }, &out);
        for (out[0..3]) |*k| try expect(pitchClasses(k) & bit(9) != 0);
        try std.testing.expectEqual(6, out[3].items[0] % 12);
    }
}
test "voices take short ways, and every chord is what it says" {
    const chords = row(&.{ "Cmaj7", "Am7", "Dm7", "G7", "Em7", "A7b9", "Dm9", "G13" });
    for ([_]Lay{ .close, .open, .wide }) |lay| for (3..6) |count| {
        var out: [8]Keys = undefined;
        try lead(alloc_t, &chords, .{ .count = @intCast(count), .lay = lay }, &out);
        var stood: [8]Keys = undefined;
        try lead(alloc_t, &chords, .{ .count = @intCast(count), .lay = lay, .lead = false }, &stood);
        var led: f32 = 0;
        var plain: f32 = 0;
        for (chords, 0..) |c, i| {
            const k = &out[i];
            try std.testing.expectEqual(count + 1, k.count);
            try std.testing.expectEqual(c.lowest(), @as(u4, @intCast(k.items[0] % 12)));
            for (k.slice(), 0..) |p, j| {
                try expect(c.mask() >> @intCast(p % 12) & 1 != 0);
                try expect(j == 0 or p > k.items[j - 1]);
            }
            led += way(k, &out[(i + 1) % 8]);
            plain += way(&stood[i], &stood[(i + 1) % 8]);
        }
        try expect(led < plain * 0.7);
    };
}
test "it finds the best of all rows, also round to the first chord" {
    const chords = row(&.{ "C", "F", "G7", "Am" });
    const style = Style{ .count = 3, .low = 55, .high = 72 };
    var out: [4]Keys = undefined;
    try lead(alloc_t, &chords, style, &out);
    const costOf = struct {
        fn f(k: *const [4]*const Keys, s: *const Style) f32 {
            var sum: f32 = 0;
            for (k, 0..) |x, i| sum += rest(x, s) + way(x, k[(i + 1) % 4]);
            return sum;
        }
    }.f;
    const found = costOf(&.{ &out[0], &out[1], &out[2], &out[3] }, &style);
    var ways: [4]Ways = undefined;
    for (&ways, chords) |*w, c| waysOf(c, &style, w);
    var least = std.math.inf(f32);
    for (ways[0].list[0..ways[0].count]) |*a| for (ways[1].list[0..ways[1].count]) |*b| for (ways[2].list[0..ways[2].count]) |*c| for (ways[3].list[0..ways[3].count]) |*d| {
        least = @min(least, costOf(&.{ a, b, c, d }, &style));
    };
    try std.testing.expectApproxEqAbs(least, found, 0.001);
}
test "every chord finds a place, however little room it has" {
    var random = std.Random.DefaultPrng.init(4);
    const r = random.random();
    for (0..400) |_| {
        var chords: [5]Chord = undefined;
        for (&chords) |*c| c.* = .{ .root = r.uintLessThan(u4, 12), .kind = r.enumValue(Chord.Kind), .bass = if (r.boolean()) r.uintLessThan(u4, 12) else null };
        var out: [5]Keys = undefined;
        try lead(alloc_t, &chords, .{ .count = r.int(u8) % 9, .lay = r.enumValue(Lay), .low = r.int(u7), .high = r.int(u7), .bass = r.boolean(), .lead = r.boolean(), .round = r.boolean() }, &out);
        for (&out, chords) |*k, c| {
            try expect(k.count > 0 and k.count <= most + 1);
            if (k.based or c.bass != null) try std.testing.expectEqual(c.lowest(), k.items[0] % 12);
            for (k.slice()[1..], 0..) |p, j| try expect(p > k.items[j]);
        }
    }
}
