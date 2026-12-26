//! From one chord to the next: what could follow, what could stand in its place, and
//! whole rows of chords that rise and fall in tension as somebody wants it.
const std = @import("std");
const chrono = @import("chrono");
const keys = @import("key.zig");
const Key = keys.Key;
const Chord = @import("chord.zig");
const engine = chrono.engines.harmony;
pub const library = &chrono.engines.harmony_catalog.progressions;

/// From 0 for a chord that rests to about 1 for one that wants to go on: how rough its
/// notes are against each other, how many are not in the key, and how far from home
/// its step is.
pub fn tension(c: Chord, key: Key) f32 {
    const rough = [7]f32{ 0, 1, 0.42, 0.14, 0.1, 0.06, 0.62 };
    const bits = c.mask();
    var sum: f32 = 0;
    var pairs: f32 = 0;
    for (0..12) |a| for (a + 1..12) |b| if (bits >> @intCast(a) & 1 != 0 and bits >> @intCast(b) & 1 != 0) {
        const d = b - a;
        sum += rough[@min(d, 12 - d)];
        pairs += 1;
    };
    const outside: f32 = @floatFromInt(@popCount(bits & ~key.mask()));
    const away: f32 = switch (c.role(key)) {
        .home => if (c.root == key.tonic) 0 else 0.12,
        .away => 0.24,
        .back => 0.4,
        .leads => 0.42,
        .borrowed => 0.32,
        .foreign => 0.4,
    };
    return @min(1, (if (pairs > 0) sum / pairs else 0) * 1.1 + 0.06 * outside + away);
}
/// How many steps two chords are apart if every note goes the shortest way.
fn apart(a: Chord, b: Chord) f32 {
    var sum: f32 = 0;
    var n: f32 = 0;
    for ([2]u12{ a.mask(), b.mask() }, [2]u12{ b.mask(), a.mask() }) |x, y| for (0..12) |i| if (x >> @intCast(i) & 1 != 0) {
        var least: u4 = 6;
        for (0..12) |j| if (y >> @intCast(j) & 1 != 0) {
            const d: u4 = @intCast(if (i > j) i - j else j - i);
            least = @min(least, @min(d, 12 - d));
        };
        sum += @floatFromInt(least);
        n += 1;
    };
    return sum / @max(1, n);
}
/// How usual it is to go from one chord to the other, from 0 to about 1.
pub fn follows(a: Chord, b: Chord, key: Key) f32 {
    if (a.same(b)) return 0.1;
    const down = Chord.up(a.root, -@as(i32, b.root));
    var x: f32 = 0.25;
    // A fifth down is the strongest step, most of all after a seventh.
    x += switch (down) {
        7 => @as(f32, if (a.leads()) 0.45 else 0.2),
        // A fifth up, a third down, and by step.
        5 => 0.14,
        3, 4 => 0.14,
        2, 10 => 0.12,
        8, 9 => 0.04,
        else => 0,
    };
    // A seventh with its tritone wants to be answered, and also takes the way by a semitone.
    if (a.leads() and down == 1) x += 0.35;
    if (a.leads() and down != 7 and down != 1) x -= 0.12;
    if ((a.kind == .dim or a.kind == .dim7) and down == 11) x += 0.45;
    const from = a.role(key);
    const to = b.role(key);
    x += switch (from) {
        .home => @as(f32, switch (to) {
            .away => 0.22,
            .back => 0.12,
            .home => 0.1,
            .leads => 0.1,
            .borrowed => 0,
            .foreign => -0.12,
        }),
        .away, .borrowed => switch (to) {
            .back => 0.26,
            .home => 0.12,
            .away => 0.06,
            .leads => 0.04,
            .borrowed => 0.06,
            .foreign => -0.08,
        },
        .back => switch (to) {
            .home => if (b.root == key.tonic) 0.36 else 0.12,
            .away => -0.02,
            .back => 0,
            .leads => 0,
            .borrowed => 0.02,
            .foreign => -0.12,
        },
        .leads => if (a.target(key) == b.root) 0.3 else -0.14,
        .foreign => 0,
    };
    return @max(0, x - 0.06 * apart(a, b));
}

/// Why a chord is offered.
pub const Why = enum { scale, seventh, leads, tritone, borrowed, third, parallel, relative, exchange, slide, negative, colour };
pub const why = std.enums.EnumArray(Why, []const u8).init(.{
    .scale = "from the scale",
    .seventh = "from the scale, with a seventh",
    .leads = "leads to another step",
    .tritone = "a tritone away, same pull",
    .borrowed = "borrowed from the other mode",
    .third = "a third away",
    .parallel = "major and minor swapped",
    .relative = "its relative",
    .exchange = "one note moves a semitone",
    .slide = "same third, new root",
    .negative = "its mirror image",
    .colour = "more colour",
});
pub const Idea = struct { chord: Chord, why: Why, score: f32 = 0 };
pub const most = 64;
const Pool = struct {
    list: []Idea,
    count: usize = 0,
    fn add(p: *Pool, c: Chord, reason: Why) void {
        for (p.list[0..p.count]) |x| if (x.chord.same(c)) return;
        if (p.count == p.list.len) return;
        p.list[p.count] = .{ .chord = c, .why = reason };
        p.count += 1;
    }
};
/// The chord on a step of the scale, made of every second note of it.
pub fn onStep(key: Key, step: usize, notes: usize) ?Chord {
    const own = key.degrees();
    const root = Chord.up(key.tonic, own[step % 7]);
    var bits: u12 = 0;
    for (0..notes) |i| bits |= @as(u12, 1) << Chord.up(key.tonic, own[(step + 2 * i) % 7]);
    return withMask(root, bits);
}
/// The kind of chord on a root that has just these notes.
fn withMask(root: u4, bits: u12) ?Chord {
    for (Chord.kinds) |k| {
        const c = Chord{ .root = root, .kind = k };
        if (c.mask() == bits) return c;
    }
    return null;
}
fn fromScale(p: *Pool, key: Key, reason: Why, notes: usize) void {
    for (0..7) |i| if (onStep(key, i, notes)) |c| p.add(c, reason);
}
fn everything(p: *Pool, key: Key) void {
    fromScale(p, key, .scale, 3);
    // Minor takes its fifth step with a large third.
    if (key.dark()) {
        p.add(.{ .root = Chord.up(key.tonic, 7) }, .scale);
        p.add(.{ .root = Chord.up(key.tonic, 7), .kind = .seventh }, .seventh);
    }
    fromScale(p, key, .seventh, 4);
    for (1..7) |i| {
        const to = Chord.up(key.tonic, key.degrees()[i]);
        const c = Chord{ .root = Chord.up(to, 7), .kind = .seventh };
        if (c.target(key) != null) p.add(c, .leads);
    }
    p.add(.{ .root = Chord.up(key.tonic, 1), .kind = .seventh }, .tritone);
    fromScale(p, .{ .tonic = key.tonic, .scale = if (key.dark()) Key.major else Key.minor }, .borrowed, 3);
}
fn rank(list: []Idea) []Idea {
    std.mem.sort(Idea, list, {}, struct {
        fn before(_: void, a: Idea, b: Idea) bool {
            return a.score > b.score;
        }
    }.before);
    return list;
}
/// What could come between two chords, or after or before one, the most usual first.
pub fn next(before: ?Chord, after: ?Chord, key: Key, list: []Idea) []Idea {
    var p = Pool{ .list = list };
    everything(&p, key);
    for (list[0..p.count]) |*x| {
        x.score = 0;
        if (before) |b| x.score += follows(b, x.chord, key);
        if (after) |a| x.score += follows(x.chord, a, key);
        if (before == null and after == null) x.score = 1 - tension(x.chord, key);
        // Of two that do the same, the plain one comes first.
        if (x.why == .seventh) x.score -= 0.03;
        if (x.why == .tritone) x.score -= 0.05;
    }
    return rank(list[0..p.count]);
}
/// What could stand in the place of a chord.
pub fn instead(c: Chord, key: Key, list: []Idea) []Idea {
    var p = Pool{ .list = list };
    const small = c.dark();
    // Its relatives: each shares two notes with it.
    const near = [_]struct { i32, Chord.Kind, Why }{
        .{ if (small) 3 else -3, if (small) .major else .minor, .relative },
        .{ if (small) -4 else 4, if (small) .major else .minor, .exchange },
        .{ 0, if (small) .major else .minor, .parallel },
        .{ if (small) -1 else 1, if (small) .major else .minor, .slide },
    };
    for (near) |x| p.add(.{ .root = Chord.up(c.root, x[0]), .kind = x[1] }, x[2]);
    if (c.leads()) p.add(.{ .root = Chord.up(c.root, 6), .kind = .seventh }, .tritone);
    if (c.leads() or up5(c) == key.tonic) p.add(.{ .root = Chord.up(c.root, 4), .kind = .dim7 }, .leads);
    p.add(mirror(c, key), .negative);
    for ([_]i32{ 4, -4, 3, -3 }) |by| p.add(.{ .root = Chord.up(c.root, by), .kind = if (small) .minor else .major }, .third);
    const richer: []const Chord.Kind = if (c.leads()) &.{ .ninth, .thirteenth, .seven_flat9, .seven_sharp9, .seven_sus4, .altered } else if (small) &.{ .min7, .min9, .minor_six, .minor_add9, .min11 } else &.{ .maj7, .six, .add9, .maj9, .six_nine, .sus4, .maj7_sharp11 };
    if (c.kind != .dim and c.kind != .dim7 and c.kind != .half_dim) for (richer) |k| p.add(.{ .root = c.root, .kind = k }, .colour);
    var n: usize = 0;
    for (list[0..p.count]) |x| if (!x.chord.same(.{ .root = c.root, .kind = c.kind })) {
        list[n] = x;
        const outside: f32 = @floatFromInt(@popCount(x.chord.mask() & ~key.mask()));
        // Another chord says more than a richer one.
        list[n].score = 1 - 0.25 * apart(c, x.chord) - 0.1 * outside - @as(f32, if (x.why == .colour) 0.2 else 0);
        n += 1;
    };
    return rank(list[0..n]);
}
fn up5(c: Chord) u4 {
    return Chord.up(c.root, 5);
}
/// The chord turned over around the middle between the tonic and its fifth, where a
/// major chord becomes a minor one with the same pull.
pub fn mirror(c: Chord, key: Key) Chord {
    var w: [12]f32 = @splat(0);
    var bits: u12 = 0;
    for (c.tones()) |t| {
        const class = Chord.up(key.tonic, 7 + @as(i32, key.tonic) - Chord.up(c.root, t[0]));
        w[class] = 1;
        bits |= @as(u12, 1) << class;
    }
    // Exactly these notes, if a chord has them.
    var best: ?Chord = null;
    for (0..12) |root| if (withMask(@intCast(root), bits)) |x| {
        if (best == null or @backingInt(x.kind) < @backingInt(best.?.kind)) best = x;
    };
    if (best) |x| return x;
    var list: [1]Chord.Match = undefined;
    const found = Chord.find(&w, null, null, &list);
    return if (found.len > 0) found[0].chord else c;
}

/// How the tension goes from the first chord to the last.
pub const Shape = enum { rising, falling, arch, waves, level };
pub fn wanted(shape: Shape, at: f32) f32 {
    return switch (shape) {
        .rising => 0.15 + 0.5 * at,
        .falling => 0.6 - 0.45 * at,
        .arch => 0.15 + 0.5 * @sin(at * std.math.pi),
        .waves => 0.35 - 0.25 * @cos(at * 4 * std.math.pi),
        .level => 0.25,
    };
}
/// Writes a row of chords. Chords that are given stay where they are. The same seed
/// makes the same row, and `daring` from 0 to 1 lets in chords from outside of the key.
pub fn write(key: Key, shape: Shape, daring: f32, seed: u64, fixed: []const ?Chord, out: []Chord) void {
    std.debug.assert(fixed.len == out.len and out.len <= 64);
    if (out.len == 0) return;
    var random = std.Random.DefaultPrng.init(seed);
    const r = random.random();
    var room: [most]Idea = undefined;
    var p = Pool{ .list = &room };
    everything(&p, key);
    const pool = room[0..p.count];
    const Cell = struct { score: f32, from: u8 };
    var cells: [64][most]Cell = undefined;
    // What a chord brings at a place, apart from what is before it.
    var own: [64][most]f32 = undefined;
    for (own[0..out.len], 0..) |*row, i| for (row[0..pool.len], pool) |*x, idea| {
        const at = if (out.len > 1) @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(out.len - 1)) else 0;
        const far = @abs(tension(idea.chord, key) - wanted(shape, at));
        x.* = r.float(f32) * 0.8 - far * 1.1;
        x.* += if (idea.chord.diatonic(key)) 0 else if (idea.chord.role(key) == .back) -0.1 else daring * 1.2 - 0.9;
        if (idea.chord.kind == .dim) x.* -= 0.2;
        if (idea.chord.root == key.tonic) x.* += if (i == 0) 0.4 else 0.1;
    };
    for (0..out.len) |i| for (0..pool.len) |j| {
        const here = fixed[i] orelse pool[j].chord;
        if (i == 0) {
            cells[0][j] = .{ .score = if (fixed[0] == null) own[0][j] else 0, .from = 0 };
            continue;
        }
        var best = Cell{ .score = -std.math.inf(f32), .from = 0 };
        for (0..pool.len) |k| {
            const former = fixed[i - 1] orelse pool[k].chord;
            const same: f32 = if (former.root == here.root) 0.5 else 0;
            const x = cells[i - 1][k].score + follows(former, here, key) - same;
            if (x > best.score) best = .{ .score = x, .from = @intCast(k) };
        }
        if (fixed[i] == null) best.score += own[i][j];
        cells[i][j] = best;
    };
    var j: usize = 0;
    const last = out.len - 1;
    // It goes round, so the end should lead back to the beginning.
    var top = -std.math.inf(f32);
    const first = fixed[0] orelse Chord{ .root = key.tonic, .kind = if (key.dark()) .minor else .major };
    for (0..pool.len) |k| {
        const x = cells[last][k].score + 0.6 * follows(fixed[last] orelse pool[k].chord, first, key);
        if (x > top) {
            top = x;
            j = k;
        }
    }
    var i = out.len;
    while (i > 0) {
        i -= 1;
        out[i] = fixed[i] orelse pool[j].chord;
        j = cells[i][j].from;
    }
}

pub const Step = struct { chord: Chord, ticks: u32 };
/// One of the rows in the library, on this tonic.
pub fn fromLibrary(index: usize, tonic: u4, out: []Step) []Step {
    var events: [256]engine.HarmonicEvent = undefined;
    const list = engine.renderProgression(library[index], tonic, .allow_chromatic, &events) catch return out[0..0];
    var n: usize = 0;
    for (list) |e| {
        if (n == out.len) break;
        var w: [12]f32 = @splat(0);
        for (0..12) |i| w[i] = if (e.chord.mask >> @intCast(i) & 1 != 0) 1 else 0;
        var c = withMask(e.chord.root, e.chord.mask) orelse blk: {
            var room: [240]Chord.Match = undefined;
            for (Chord.find(&w, e.chord.root, null, &room)) |m| if (m.chord.root == e.chord.root) break :blk m.chord;
            break :blk Chord{ .root = e.chord.root };
        };
        if (e.chord.bass_pc) |b| if (b != c.root) {
            c.bass = b;
        };
        out[n] = .{ .chord = c, .ticks = @intCast(e.end_tick - e.start_tick) };
        n += 1;
    }
    return out[0..n];
}
/// Whether a row of the library is for a minor key.
pub fn isDark(index: usize) bool {
    const s = library[index].scale.intervals;
    return s.len > 2 and std.mem.findScalar(u8, s, 3) != null and std.mem.findScalar(u8, s, 4) == null;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const says = std.testing.expectEqualStrings;
fn rd(t: []const u8) Chord {
    return Chord.read(t).?;
}
fn nameOf(c: Chord, key: Key) []const u8 {
    const S = struct {
        var buf: [Chord.longest]u8 = undefined;
    };
    return c.text(key, &S.buf);
}
test "a chord that pulls is tenser than one that rests" {
    const c = Key{};
    const rows = [_][]const u8{ "C", "Am", "Dm", "G7", "Db7", "G7alt" };
    for (rows[0 .. rows.len - 1], rows[1..]) |a, b| try expect(tension(rd(a), c) < tension(rd(b), c));
}
test "after a chord comes first what most people would play" {
    var list: [most]Idea = undefined;
    const c = Key{};
    try says("C", nameOf(next(rd("G7"), null, c, &list)[0].chord, c));
    try says("Dm", nameOf(next(rd("A7"), null, c, &list)[0].chord, c));
    const between = next(rd("Dm7"), rd("C"), c, &list);
    try equal(7, between[0].chord.root);
    const a = Key{ .tonic = 9, .scale = Key.minor };
    try says("Am", nameOf(next(rd("E7"), null, a, &list)[0].chord, a));
    for (0..12) |tonic| for (0..keys.scales.len) |scale| {
        const key = Key{ .tonic = @intCast(tonic), .scale = @intCast(scale) };
        const ideas = next(null, null, key, &list);
        try expect(ideas.len > 8);
        for (ideas, 0..) |x, i| for (ideas[i + 1 ..]) |y| try expect(!x.chord.same(y.chord));
    };
}
test "what stands in for a chord is near to it" {
    var list: [most]Idea = undefined;
    const c = Key{};
    const Has = struct {
        fn f(ideas: []const Idea, t: []const u8) ?Why {
            for (ideas) |x| if (x.chord.same(rd(t))) return x.why;
            return null;
        }
    };
    const g = instead(rd("G7"), c, &list);
    try equal(.tritone, Has.f(g, "Db7").?);
    try equal(.leads, Has.f(g, "Bdim7").?);
    const major = instead(rd("C"), c, &list);
    try equal(.relative, Has.f(major, "Am").?);
    try equal(.exchange, Has.f(major, "Em").?);
    try equal(.parallel, Has.f(major, "Cm").?);
    try equal(null, Has.f(major, "C"));
    // Seen in the mirror, the way from G to C is that from F minor.
    try says("Fm", nameOf(mirror(rd("G"), c), c));
    try says("Cm", nameOf(mirror(rd("C"), c), c));
    for (0..12) |root| for ([_]Chord.Kind{ .major, .minor }) |k| {
        const x = Chord{ .root = @intCast(root), .kind = k };
        try expect(mirror(mirror(x, c), c).same(x));
    };
}
test "a written row keeps what is given, and rises when it should" {
    const key = Key{ .tonic = 2, .scale = Key.minor };
    var out: [8]Chord = undefined;
    var up_sum: f32 = 0;
    var down_sum: f32 = 0;
    for (0..40) |seed| {
        var fixed: [8]?Chord = @splat(null);
        fixed[3] = rd("Gm9");
        write(key, .rising, 0.2, seed, &fixed, &out);
        try expect(out[3].same(rd("Gm9")));
        up_sum += tension(out[7], key) + tension(out[6], key) - tension(out[0], key) - tension(out[1], key);
        write(key, .falling, 0.2, seed, &@as([8]?Chord, @splat(null)), &out);
        down_sum += tension(out[7], key) + tension(out[6], key) - tension(out[0], key) - tension(out[1], key);
        write(key, .level, 0, seed, &@as([8]?Chord, @splat(null)), &out);
        for (out) |c| try expect(c.diatonic(key) or c.role(key) == .back);
        var again: [8]Chord = undefined;
        write(key, .level, 0, seed, &@as([8]?Chord, @splat(null)), &again);
        for (out, again) |x, y| try expect(x.same(y));
    }
    try expect(up_sum > 8 and down_sum < -4);
    write(key, .arch, 1, 1, &.{null}, out[0..1]);
    write(key, .arch, 1, 1, &.{}, out[0..0]);
}
test "every row of the library becomes chords with the same notes" {
    var out: [256]Step = undefined;
    var exact: usize = 0;
    var all: usize = 0;
    for (0..library.len) |i| {
        const steps = fromLibrary(i, 0, &out);
        try expect(steps.len > 0);
        var events: [256]engine.HarmonicEvent = undefined;
        for (steps, try engine.renderProgression(library[i], 0, .allow_chromatic, &events)) |s, e| {
            all += 1;
            try equal(e.chord.root, s.chord.root);
            exact += @intFromBool((Chord{ .root = s.chord.root, .kind = s.chord.kind }).mask() == e.chord.mask);
        }
    }
    try expect(exact * 100 > all * 95);
}
