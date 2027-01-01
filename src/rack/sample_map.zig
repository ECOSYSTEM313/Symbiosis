//! What a sampling keyboard plays: sounds, and for each of them the keys and the strengths
//! it is there for, its own tuning in cents, the part that is heard and the loop in it.
//! A map never changes. Who moves something makes another one, which shares the sounds.
//! All of it happens on the main thread; the audio thread only looks up a zone.
const std = @import("std");
const synth = @import("synth");
const Wolf = @import("drums").Wolf16;
pub const Own = Wolf.Own;
const Map = @This();

pub const Zone = struct {
    own: *Own,
    low: u7 = 0,
    high: u7 = 127,
    soft: u7 = 1,
    loud: u7 = 127,
    /// The key that plays it as it is, with its cents behind the point.
    root: f32 = 60,
    /// The first frame that is heard and the one after the last.
    from: u32 = 0,
    to: u32 = 0,
    loop: ?[2]u32 = null,
    /// In decibels.
    gain: f32 = 0,
    /// From -1, which is left, to 1.
    pan: f32 = 0,
    /// Every key plays it as it is.
    fixed: bool = false,
    /// Zones on the same keys take turns. Those of another layer sound along with them.
    layer: u2 = 0,

    pub fn has(z: *const Zone, key: u7, strength: u7) bool {
        return key >= z.low and key <= z.high and strength >= z.soft and strength <= z.loud;
    }
    pub fn frames(z: *const Zone) u32 {
        return @intCast(z.own.sample.clean.len);
    }
    /// How many frames one cycle has, going by the root.
    pub fn cycle(z: *const Zone) f32 {
        return z.own.sample.rate / (440 * @exp2((z.root - 69) / 12));
    }
    /// Whatever somebody typed, dragged or read from a file becomes a zone that can sound.
    pub fn mend(z: *Zone) void {
        if (z.high < z.low) std.mem.swap(u7, &z.low, &z.high);
        if (z.loud < z.soft) std.mem.swap(u7, &z.soft, &z.loud);
        z.soft = @max(1, z.soft);
        z.loud = @max(1, z.loud);
        z.root = if (std.math.isFinite(z.root)) std.math.clamp(z.root, 0, 127) else 60;
        z.gain = if (std.math.isFinite(z.gain)) std.math.clamp(z.gain, -36, 36) else 0;
        z.pan = if (std.math.isFinite(z.pan)) std.math.clamp(z.pan, -1, 1) else 0;
        const n = z.frames();
        if (z.to == 0 or z.to > n) z.to = n;
        if (z.from + least > z.to) {
            z.from = z.to -| least;
            z.to = @min(n, z.from + least);
        }
        if (z.loop) |*l| {
            l[0] = @max(l[0], z.from);
            l[1] = @min(l[1], z.to);
            if (l[1] < l[0] +| least) z.loop = null;
        }
    }
};
/// A part or a loop shorter than this is none.
pub const least = 8;
pub const most = 512;
pub const layers = 4;

alloc: std.mem.Allocator,
/// Main thread: modules and steps of the history that have it.
refs: u32 = 1,
zones: []Zone,

/// Takes a share of each sound.
pub fn create(alloc: std.mem.Allocator, zones: []const Zone) !*Map {
    if (zones.len == 0 or zones.len > most) return error.NotASound;
    const m = try alloc.create(Map);
    errdefer alloc.destroy(m);
    m.* = .{ .alloc = alloc, .zones = try alloc.dupe(Zone, zones) };
    for (m.zones) |*z| {
        _ = z.own.retain();
        z.mend();
    }
    return m;
}
pub fn retain(m: *Map) *Map {
    m.refs += 1;
    return m;
}
pub fn destroy(m: *Map) void {
    m.refs -= 1;
    if (m.refs > 0) return;
    for (m.zones) |z| z.own.destroy();
    m.alloc.free(m.zones);
    m.alloc.destroy(m);
}
/// Audio thread. Those of a layer that lie on each other take turns.
pub fn find(m: *const Map, key: u7, strength: u7, turn: u32, layer: usize) ?*const Zone {
    var n: u32 = 0;
    for (m.zones) |*z| n += @intFromBool(z.layer == layer and z.has(key, strength));
    if (n == 0) return null;
    var left = turn % n;
    for (m.zones) |*z| if (z.layer == layer and z.has(key, strength)) {
        if (left == 0) return z;
        left -= 1;
    };
    unreachable;
}
/// One sound over the whole keyboard. `root` is what the file says about itself.
pub fn single(alloc: std.mem.Allocator, own: *Own, root: ?f32) !*Map {
    const z = try prepared(alloc, .{ .own = own, .root = root orelse 60, .loop = own.loop }, root == null, true);
    return create(alloc, &.{z});
}
/// Many sounds, as a loader has laid them out.
pub fn many(alloc: std.mem.Allocator, pack: *const Wolf.Pack) !*Map {
    var zones: [most]Zone = undefined;
    for (pack.zones, zones[0..pack.zones.len]) |*p, *z| {
        // A sound for one key only is a drum or an effect, which has no place to go round.
        z.* = try prepared(alloc, .{ .own = p.own, .low = p.low, .high = p.high, .soft = p.soft, .loud = p.loud, .root = p.root, .loop = p.own.loop }, false, p.low != p.high);
    }
    return create(alloc, zones[0..pack.zones.len]);
}
/// Another sound for a map that is there already, on the key that it plays or on `key`.
/// All the keys are shared out anew.
pub fn with(m: *const Map, alloc: std.mem.Allocator, own: *Own, root: ?f32, key: ?u7) !*Map {
    if (m.zones.len == most) return error.TooManySounds;
    var zones: [most]Zone = undefined;
    @memcpy(zones[0..m.zones.len], m.zones);
    var z = try prepared(alloc, .{ .own = own, .root = root orelse 60, .loop = own.loop }, root == null, true);
    if (key) |k| z.root = octave(z.root, k);
    zones[m.zones.len] = z;
    const all = zones[0 .. m.zones.len + 1];
    spread(all);
    return create(alloc, all);
}
/// The same note in the octave that is nearest to a key, so that a sound put on a key that
/// is not its own stays in tune.
fn octave(root: f32, key: u7) f32 {
    const k: f32 = @floatFromInt(key);
    const there = root + 12 * @round((k - root) / 12);
    return if (there < 0) there + 12 else if (there > 127) there - 12 else there;
}
/// Each sound gets the keys up to the middle between it and its neighbors.
pub fn spread(zones: []Zone) void {
    for (zones) |*z| {
        const mine = near(z);
        var below: ?u8 = null;
        var above: ?u8 = null;
        for (zones) |*o| {
            const other = near(o);
            if (other < mine) below = @max(below orelse 0, other);
            if (other > mine) above = @min(above orelse 127, other);
        }
        z.low = if (below) |b| @intCast((@as(u16, b) + mine) / 2 + 1) else 0;
        z.high = if (above) |a| @intCast((@as(u16, a) + mine) / 2) else 127;
    }
}
fn near(z: *const Zone) u8 {
    return @intFromFloat(@round(z.root));
}
/// Tunes, trims and loops a zone as well as it can be done by listening. What a file has
/// said about itself is not touched.
fn prepared(alloc: std.mem.Allocator, from: Zone, unknown: bool, sustains: bool) !Zone {
    var z = from;
    const x = try floats(alloc, z.own);
    defer alloc.free(x);
    if (sustains and isCycle(x, if (z.loop) |l| l[0] == 0 and l[1] == x.len else std.math.isPowerOfTwo(x.len))) {
        // One cycle of a wave goes round as it is, and how long it is tells its key.
        z.root = std.math.clamp(69 + 12 * @log2(z.own.sample.rate / @as(f32, @floatFromInt(x.len)) / 440), 0, 127);
        z.loop = .{ 0, @intCast(x.len) };
        z.mend();
        return z;
    }
    if (heard(x, z.own.sample.rate)) |key| {
        // A name says which key it is, and only the sound says by how many cents it is off.
        if (unknown) z.root = key else if (z.root == @round(z.root)) {
            const off = key - z.root;
            const cents = off - 12 * @round(off / 12);
            if (@abs(cents) < 0.7) z.root += cents;
        }
    }
    const part = trim(x, z.own.sample.rate);
    z.from = part[0];
    z.to = part[1];
    if (z.loop) |l| {
        z.from = @min(z.from, l[0]);
        z.to = @max(z.to, l[1]);
    } else if (sustains) z.loop = loopOf(x, z.own.sample.rate, z.from, z.to, z.cycle(), false, 0);
    z.mend();
    return z;
}
/// Whether a sound is a single cycle, as collections of waves have them: short, as strong at
/// its end as in the middle, and its end goes on into its beginning. That may also jump, as a
/// saw does, if its loop or its length says that it is `meant` so.
fn isCycle(x: []const f32, meant: bool) bool {
    if (x.len < 32 or x.len > 4096) return false;
    var all: f32 = 0;
    var steps: f32 = 0;
    for (x, 0..) |v, i| {
        all += v * v;
        const d = v - x[if (i == 0) x.len - 1 else i - 1];
        if (i > 0) steps = @max(steps, @abs(d));
    }
    if (all / @as(f32, @floatFromInt(x.len)) < 1e-6) return false;
    for (0..4) |k| {
        var part: f32 = 0;
        for (x[k * x.len / 4 .. (k + 1) * x.len / 4]) |v| part += v * v;
        // What dies away is a short hit. Half a pulse wave can well be quiet, but not its ends.
        if (!meant and (k == 0 or k == 3) and part < 0.04 * all) return false;
    }
    if (!meant and @abs(x[0] - x[x.len - 1]) > 1.2 * steps) return false;
    // Several cycles have a pitch that can be heard, which is more exact.
    return synth.pitch.find(x, 44100) == null;
}
/// The louder side, from -1 to 1. The caller owns it.
pub fn floats(alloc: std.mem.Allocator, own: *const Own) ![]f32 {
    const x = own.sample.louder();
    const y = try alloc.alloc(f32, x.len);
    for (y, x) |*to, v| to.* = @as(f32, @floatFromInt(v)) / 32768;
    return y;
}

/// Which key a sound plays, to a fraction of a cent if it holds its pitch. The first guess
/// compares one cycle with the next. Then it compares places that are further and further
/// apart, so that the same small error in frames means less and less in pitch.
pub fn heard(x: []const f32, rate: f32) ?f32 {
    const about = synth.pitch.find(x, rate) orelse return null;
    var loud: usize = 0;
    for (x, 0..) |v, i| if (@abs(v) > @abs(x[loud])) {
        loud = i;
    };
    var all: [5]f32 = undefined;
    var n: usize = 0;
    // Behind the stroke that begins it, which has a pitch of its own.
    const settled = loud + @as(usize, @intFromFloat(rate * 0.06));
    for ([_]usize{ settled, settled + @as(usize, @intFromFloat(rate * 0.12)), settled + @as(usize, @intFromFloat(rate * 0.3)), x.len / 3, x.len / 2 }) |at| {
        all[n] = finer(x, at, about) orelse continue;
        n += 1;
    }
    const cycle = if (n == 0) about else blk: {
        std.mem.sort(f32, all[0..n], {}, std.sort.asc(f32));
        break :blk if (n % 2 == 1) all[n / 2] else (all[n / 2 - 1] + all[n / 2]) / 2;
    };
    const key = 69 + 12 * @log2(rate / cycle / 440);
    return if (key >= 0 and key <= 127) key else null;
}
fn finer(x: []const f32, at: usize, about: f32) ?f32 {
    var cycle = about;
    var many_cycles: f32 = 1;
    var sure = false;
    const width: usize = @max(256, @as(usize, @intFromFloat(@ceil(about * 2))));
    // Up to here the two places are close enough to be compared.
    const longest = 24000;
    while (many_cycles <= 64 and many_cycles * cycle < longest) : (many_cycles *= 2) {
        const middle = many_cycles * cycle;
        // A quarter of a cycle to both sides, or it could take the next one for it.
        const side = @max(1.5, cycle * 0.25);
        const low: usize = @intFromFloat(@max(1, @floor(middle - side)));
        const high: usize = @intFromFloat(@ceil(middle + side));
        if (at + high + 1 + width > x.len) break;
        var best = low;
        var least_off = std.math.inf(f64);
        for (low..high + 1) |lag| {
            const off = apart(x, at, lag, width);
            if (off < least_off) {
                least_off = off;
                best = lag;
            }
        }
        if (best == low or best == high) break;
        var energy: f64 = 0;
        for (x[at..][0..width], x[at + best ..][0..width]) |a, b| energy += a * a + b * b;
        // The sound has gone elsewhere in the meantime.
        if (least_off > 0.25 * energy) break;
        const before = apart(x, at, best - 1, width);
        const after = apart(x, at, best + 1, width);
        const bend = before - 2 * least_off + after;
        const between: f64 = if (bend > 1e-12) std.math.clamp(0.5 * (before - after) / bend, -0.5, 0.5) else 0;
        cycle = @floatCast((@as(f64, @floatFromInt(best)) + between) / many_cycles);
        sure = true;
    }
    return if (sure) cycle else null;
}
fn apart(x: []const f32, at: usize, lag: usize, width: usize) f64 {
    const Lanes = @Vector(8, f32);
    var sum: Lanes = @splat(0);
    var i: usize = 0;
    while (i + 8 <= width) : (i += 8) {
        const d = @as(Lanes, x[at + i ..][0..8].*) - @as(Lanes, x[at + lag + i ..][0..8].*);
        sum += d * d;
    }
    return @reduce(.Add, sum);
}

/// The part between the silence in front and the one behind.
pub fn trim(x: []const f32, rate: f32) [2]u32 {
    const n: u32 = @intCast(x.len);
    var peak: f32 = 0;
    for (x) |v| peak = @max(peak, @abs(v));
    if (peak < 1e-4) return .{ 0, n };
    var from: u32 = 0;
    while (@abs(x[from]) < peak * 0.01) from += 1;
    // A breath before it, back to where it crosses the middle.
    const back = from -| @as(u32, @intFromFloat(rate * 0.004));
    while (from > back and from > 0 and x[from - 1] * x[from] > 0) from -= 1;
    var to = n;
    while (to > from + least and @abs(x[to - 1]) < peak * 0.0008) to -= 1;
    return .{ from, @min(n, to + @as(u32, @intFromFloat(rate * 0.005))) };
}

/// The best place for a sound to go round in: as long as possible, as even as possible, and
/// the same before both ends. Null if it dies away, because then no loop would be true to
/// it, unless somebody `insists`. What fits best is not always what sounds best, so `other`
/// asks for the next best place, and so on round and round.
pub fn loopOf(x: []const f32, rate: f32, from: u32, to: u32, cycle: f32, insists: bool, other: usize) ?[2]u32 {
    const long = to - from;
    if (@as(f32, @floatFromInt(long)) < rate * 0.12) return null;
    // How loud each fiftieth of a second is.
    const step: u32 = @intFromFloat(rate * 0.02);
    const count = long / step;
    var room: [1600]f32 = undefined;
    const levels = room[0..@min(room.len, count)];
    var top: f32 = 0;
    for (levels, 0..) |*l, i| {
        var sum: f32 = 0;
        for (x[from + i * step ..][0..step]) |v| sum += v * v;
        l.* = @sqrt(sum / @as(f32, @floatFromInt(step)));
        top = @max(top, l.*);
    }
    if (top < 1e-4) return null;
    // Behind the attack: after the loudest place of the first third.
    var first: usize = 0;
    for (levels[0 .. levels.len / 3 + 1], 0..) |l, i| if (l > levels[first]) {
        first = i;
    };
    first = @min(levels.len - 1, @max(first + 2, levels.len / 8));
    // As far as it stays about as loud as it is there.
    var last = first;
    const held = levels[first];
    for (levels[first..], first..) |l, i| {
        if (l > held * 0.5 and l > top * 0.1) last = i + 1 else if (i > last + 3) break;
    }
    const even = last > first and (last - first) * step > @as(u32, @intFromFloat(rate * 0.15));
    if (!even) {
        if (!insists) return null;
        last = levels.len * 9 / 10;
        first = @min(first, last / 2);
    }
    const a0 = from + @as(u32, @intCast(first)) * step;
    const b0 = @min(to, from + @as(u32, @intCast(last)) * step);
    // What is compared before both ends.
    const width: u32 = @min((b0 - a0) / 6, @max(@as(u32, @intFromFloat(rate * 0.03)), @as(u32, @intFromFloat(@min(cycle * 2, rate * 0.06)))));
    if (width < 32) return null;
    const shortest = @max((b0 - a0) / 4, 2 * width);
    const coarse: u32 = @max(1, @min(8, @as(u32, @intFromFloat(cycle / 24))));
    const Place = struct {
        worth: f32,
        at: [2]u32,
        fn before(_: void, p: @This(), q: @This()) bool {
            return p.worth > q.worth;
        }
    };
    var places: [8]Place = undefined;
    var found: usize = 0;
    for (0..places.len) |k| {
        const b = b0 - @as(u32, @intCast(k)) * (b0 - a0) / 24;
        if (b < a0 + width + shortest) break;
        var best = Place{ .worth = -2, .at = undefined };
        var a = a0 + width;
        // A loop that begins later than this would only be shorter.
        const end = @min(b - shortest, a + 2 * @as(u32, @intFromFloat(rate)));
        while (a <= end) : (a += coarse) {
            // Of two that fit about as well, the longer one moves more.
            const worth = likeness(x, a, b, width, 4) + 0.06 * @as(f32, @floatFromInt(b - a)) / @as(f32, @floatFromInt(b0 - a0));
            if (worth > best.worth) best = .{ .worth = worth, .at = .{ a, b } };
        }
        places[found] = best;
        found += 1;
    }
    if (found == 0) return null;
    std.mem.sort(Place, places[0..found], {}, Place.before);
    var l = places[other % found].at;
    // The exact frame.
    var closest: f32 = -2;
    const middle = l[0];
    for (middle - @min(coarse + 2, middle - width)..middle + coarse + 3) |a| {
        const alike = likeness(x, @intCast(a), l[1], width, 1);
        if (alike > closest) {
            closest = alike;
            l[0] = @intCast(a);
        }
    }
    return if (closest > 0.72 or insists) l else null;
}
/// How much the frames before two places are like each other, from -1 to 1.
fn likeness(x: []const f32, a: u32, b: u32, width: u32, stride: u32) f32 {
    var ab: f32 = 0;
    var aa: f32 = 1e-9;
    var bb: f32 = 1e-9;
    var i: u32 = 0;
    while (i < width) : (i += stride) {
        const p = x[a - width + i];
        const q = x[b - width + i];
        ab += p * q;
        aa += p * p;
        bb += q * q;
    }
    return 2 * ab / (aa + bb);
}
