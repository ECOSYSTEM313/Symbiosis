//! DICE: a stutter that is patched. It throws at places of the song, or whenever a
//! cable says so. A throw takes a slice of the sound and plays it again and again, on
//! a grid, until its time is over or a held cable is let go of. Sixteen bars on the
//! panel say how high each repeat is and which of them are silent. Five dice may change
//! what a throw does: another grid, a repeat left out, turned around, at another
//! pitch or from another place. With KEEP they fall the same way again after some
//! bars, and the same SEED always does the same at the same place of a song.
//!
//! While a slice is played, nothing is written over it. So it can be held for as long
//! as somebody likes. Repeats always end where the grid does, whatever their pitch.
const std = @import("std");
const fx = @import("fx");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const lot = @import("works.zig").lot;
const Svf = fx.dsp.Svf;
const Pair = sig.Pair;
const both = sig.both;
const Dice = @This();

const throws = [_]f64{ 0.25, 0.5, 1, 2, 4, 8, 16 };
const grids = [_]f64{ 1.0 / 16.0, 1.0 / 8.0, 1.0 / 6.0, 0.25, 1.0 / 3.0, 0.5, 1, 2 };
const keeps = [_]f64{ 0, 4, 8, 16, 32 };
const jumps = [_]f32{ -12, 12, 7, -5 };
/// The steps of the pattern. They are drawn on the panel and not turned.
pub const first = 23;
pub const steps = 16;
/// A step that is silent.
pub const rest = -25;
pub const count_at = 13;
const Out = enum { insert, mix, only };

fn knob(name: []const u8, initial: i32) Module.Param {
    return .{ .name = name, .initial = initial };
}
fn swing(name: []const u8, far: i32) Module.Param {
    return .{ .name = name, .min = -far, .max = far, .initial = 0 };
}
fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Module.Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
const params = blk: {
    var a: [first + steps]Module.Param = undefined;
    a[0] = choice("THROW", &.{ "By cable", "1/16", "1/8", "1/4", "1/2", "1 bar", "2 bars", "4 bars" }, 5);
    a[1] = .{ .name = "OFFSET", .max = 63, .initial = 12 };
    a[2] = knob("CHANCE", 100);
    a[3] = choice("GRID", &.{ "1/64", "1/32", "1/16T", "1/16", "1/8T", "1/8", "1/4", "1/2" }, 3);
    a[4] = .{ .name = "LASTS", .min = 1, .max = 64, .initial = 4 };
    a[5] = choice("CATCH", &.{ "Next", "Last" }, 0);
    a[6] = swing("HURRY", 100);
    a[7] = swing("CLIMB", 12);
    a[8] = swing("TAPE", 100);
    a[9] = swing("FADE", 100);
    a[10] = swing("TONE", 100);
    a[11] = knob("SPREAD", 0);
    a[12] = .{ .name = "SMOOTH", .min = 2, .max = 300, .initial = 30, .digits = 1, .log = true };
    a[count_at] = .{ .name = "STEPS", .min = 1, .max = steps, .initial = steps };
    a[14] = knob("GRIDS", 0);
    a[15] = knob("SKIPS", 0);
    a[16] = knob("BACKS", 0);
    a[17] = knob("JUMPS", 0);
    a[18] = knob("PLACES", 0);
    a[19] = choice("KEEP", &.{ "Never", "1 bar", "2 bars", "4 bars", "8 bars" }, 0);
    a[20] = .{ .name = "SEED", .max = 999, .initial = 1 };
    a[21] = choice("OUT", &.{ "Insert", "Mix", "Only" }, 0);
    a[22] = knob("LEVEL", 100);
    for (0..steps) |i| a[first + i] = .{ .name = std.fmt.comptimePrint("STEP {d}", .{i + 1}), .min = rest, .max = 24, .initial = 0, .hidden = true };
    break :blk a;
};
const In = enum(u8) { sound, throw, hold, grid, pitch, place, luck };
const Jack = enum(u8) { out, repeats, gate, hit, step, dice };
pub const about = Module.Descriptor{
    .name = "DICE",
    .what = "Modular stutter",
    .words = "beat repeat stutter glitch slices ratchet retrigger freeze roll random probability gross stutter edit",
    .in = &.{ .{ .name = "In", .type = .audio }, .{ .name = "Throw", .type = .cv }, .{ .name = "Hold", .type = .cv }, .{ .name = "Grid", .type = .cv }, .{ .name = "Pitch", .type = .cv }, .{ .name = "Place", .type = .cv }, .{ .name = "Luck", .type = .cv } },
    .out = &.{ .{ .name = "Out", .type = .audio }, .{ .name = "Repeats", .type = .audio }, .{ .name = "Gate", .type = .cv }, .{ .name = "Hit", .type = .cv }, .{ .name = "Step", .type = .cv }, .{ .name = "Dice", .type = .cv } },
    .params = &params,
};
/// How long a slice may be, and how far back in the sound another place may lie.
const slice_seconds = 4;
const place_beats = 2;
const place_seconds = 3;

/// What is heard: the sound as it comes, or a slice of it.
const Head = struct {
    live: bool = true,
    /// Belongs to a throw, even if it is still the sound as it comes.
    wet: bool = false,
    silent: bool = false,
    start: u64 = 0,
    at: f64 = 0,
    speed: f64 = 1,
    /// After so many frames it turns around, so that it never leaves the slice.
    bound: f64 = 1,
    backward: bool = false,
    gain: Pair = both(1),
    filter: Svf = .{},
    setup: Svf.Setup = .{},
    filters: bool = false,
};
/// The sound as it comes, the same while it belongs to a throw, and what is played again.
const Part = enum(u8) { dry, live, again };
const Throw = struct {
    id: u64,
    now: f64 = 0,
    length: f64,
    hits: u32,
    /// The hit that is on, and where the next one begins.
    hit: u32 = 0,
    next: f64 = 0,
    /// Where the slice begins, and how much of it there will be.
    start: u64,
    slice: f64,
    fresh: bool,
    held: bool,
    /// Counts on when a held throw begins again.
    round: u32 = 0,
};

alloc: std.mem.Allocator,
rate: f32,
data: []Pair,
/// Frames written since it was made, and how many of the last ones have no gap.
written: u64 = 0,
whole: u64 = 0,
throw: ?Throw = null,
head: Head = .{},
tail: Head = .{},
/// How far the head has come in, from 0 to 1.
come: f32 = 1,
/// In beats, if the song stands still.
free: f64 = 0,
last: i64 = 0,
new: bool = true,
was_playing: bool = false,
thrown: bool = false,
held: bool = false,
turn: u64 = 0,
/// The memory stands still. The sound since then has not been written.
stopped: bool = false,
/// What a fade had not yet taken away when the next one began, and what is left of it.
lost: [3]Pair = @splat(both(0)),
left: [3]Pair = @splat(both(0)),
/// How quickly the head comes in: always before its hit is over.
rise: f32 = 1,
ring: u32 = 0,
rolled: f32 = 0,
number: u32 = 0,
shown: std.atomic.Value(u32) = .init(std.math.maxInt(u32)),

pub fn create(alloc: std.mem.Allocator, rate: f32) !*Dice {
    const s = try alloc.create(Dice);
    errdefer alloc.destroy(s);
    const n = try std.math.ceilPowerOfTwo(usize, @intFromFloat(@ceil(rate * (2 * slice_seconds + 0.5))));
    const data = try alloc.alloc(Pair, n);
    @memset(data, both(0));
    s.* = .{ .alloc = alloc, .rate = rate, .data = data };
    return s;
}
pub fn destroy(s: *Dice, alloc: std.mem.Allocator) void {
    alloc.free(s.data);
    alloc.destroy(s);
}

/// One frame of the memory, held to what has been written.
fn frame(s: *const Dice, start: u64, i: i64) Pair {
    const at = @min(@as(i64, @intCast(s.written)) - 1, @as(i64, @intCast(start)) + i);
    if (at < 0) return both(0);
    return s.data[@as(usize, @intCast(at)) & (s.data.len - 1)];
}
/// Between frames, along a curve through four of them.
fn read(s: *const Dice, h: *const Head) Pair {
    var p = @mod(h.at, 2 * h.bound);
    if (p > h.bound) p = 2 * h.bound - p;
    if (h.backward) p = @max(0, h.bound - 1 - p);
    const i: i64 = @intFromFloat(@floor(p));
    const t = p - @floor(p);
    const b = s.frame(h.start, i);
    if (t < 1e-9) return b;
    const x = both(@floatCast(t));
    const a = s.frame(h.start, i - 1);
    const c = s.frame(h.start, i + 1);
    const e = s.frame(h.start, i + 2);
    const c1 = (c - a) * both(0.5);
    const c2 = a - b * both(2.5) + c * both(2) - e * both(0.5);
    const c3 = (e - a) * both(0.5) + (b - c) * both(1.5);
    return ((c3 * x + c2) * x + c1) * x + b;
}
fn sound(s: *const Dice, h: *Head, x: Pair) Pair {
    if (h.silent) return both(0);
    const y = if (h.live) x else s.read(h);
    return (if (h.filters) h.filter.tick(&h.setup, y) else y) * h.gain;
}
fn partOf(h: *const Head) usize {
    return @backingInt(@as(Part, if (!h.wet) .dry else if (h.live) .live else .again));
}
/// Another head comes in. If the last fade was not over yet, its rest dies away.
fn change(s: *Dice, h: Head, rise: f32) void {
    if (s.come < 1) for (&s.left, s.lost) |*l, x| {
        l.* += x;
    };
    s.tail = s.head;
    s.head = h;
    s.come = 0;
    s.rise = rise;
}
/// How far back another place may be, in frames.
fn reach(s: *const Dice, set: *const Set) f64 {
    return @min(place_beats * set.beat, place_seconds * @as(f64, s.rate));
}
/// What was written before the memory stood still does not join what comes now.
fn resumeWriting(s: *Dice) void {
    if (s.stopped) s.whole = 0;
    s.stopped = false;
}

/// All that the settings say, once per block.
const Set = struct {
    throws: usize,
    offset: f64,
    chance: f32,
    grid: i32,
    lasts: f64,
    past: bool,
    hurry: f64,
    climb: f64,
    tape: f64,
    fade: f32,
    tone: f32,
    spread: f32,
    come: f32,
    many: u32,
    dice: [5]f32,
    keep: f64,
    seed: u64,
    out: Out,
    level: f32,
    cells: [steps]i32,
    /// Frames in one beat.
    beat: f64,
};
fn setOf(m: *const Module, ctx: *const sig.Context, rate: f32) Set {
    const v = m.smooth;
    var x = Set{
        .throws = @intCast(m.nearest(0)),
        .offset = m.heard(1) / 4,
        .chance = m.heard(2) * 0.01,
        .grid = m.nearest(3),
        .lasts = @as(f64, @round(m.heard(4))) / 4,
        .past = m.nearest(5) == 1,
        .hurry = m.heard(6) * 0.03,
        .climb = m.heard(7),
        .tape = v[8] * 0.01,
        .fade = m.heard(9) * 0.01,
        .tone = m.heard(10) * 0.01,
        .spread = m.heard(11) * 0.01,
        .come = 1 / @max(1, @exp2(v[12]) * 0.0001 * rate),
        .many = @intCast(m.nearest(count_at)),
        .dice = undefined,
        .keep = keeps[@intCast(m.nearest(19))],
        .seed = @intCast(m.nearest(20)),
        .out = @fromBackingInt(@intCast(m.nearest(21))),
        .level = v[22] * 0.01,
        .cells = undefined,
        .beat = 60 / @max(1, ctx.tempo) * rate,
    };
    for (&x.dice, 14..) |*d, i| d.* = m.heard(i) * 0.01;
    for (&x.cells, first..) |*c, i| c.* = m.nearest(i);
    return x;
}
const Cable = struct { grid: f32, pitch: f32, place: f32, luck: f32 };

/// Where hit `k` begins, as a part of the throw from 0 to 1. The last one always
/// ends where the throw does.
fn place(k: u32, hits: u32, hurry: f64) f64 {
    const u = @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(hits));
    if (@abs(hurry) < 0.001) return u;
    return (1 - @exp(-hurry * u)) / (1 - @exp(-hurry));
}
fn begin(s: *Dice, set: *const Set, cable: *const Cable, id: u64, held: bool) void {
    var grid = set.grid + @as(i32, @intFromFloat(@round(cable.grid * 7)));
    if (lot(id, 1, set.seed) < set.dice[0] + cable.luck) grid += ([_]i32{ -2, -1, 1, 2 })[@intFromFloat(lot(id, 2, set.seed) * 3.999)];
    const each = grids[@intCast(std.math.clamp(grid, 0, grids.len - 1))];
    // A held one goes round in pieces of the same length.
    const length = @max(set.lasts, each) * set.beat;
    const hits: u32 = @intFromFloat(std.math.clamp(@round(length / (each * set.beat)), 1, 4096));
    // The longest of its hits is the first or the last.
    const long = length * @max(place(1, hits, set.hurry), 1 - place(hits - 1, hits, set.hurry));
    const slice = @round(@min(slice_seconds * @as(f64, s.rate), @max(32, long)));
    s.resumeWriting();
    // Without enough of a past, it can only take what comes.
    const past = set.past and s.whole >= @as(u64, @intFromFloat(slice)) + 8;
    s.throw = .{
        .id = id,
        .length = @max(64, length),
        .hits = hits,
        .start = if (past) s.written - @as(u64, @intFromFloat(slice)) else s.written,
        .slice = slice,
        .fresh = !past,
        .held = held,
    };
    s.strike(set, cable);
}
/// The next repeat.
fn strike(s: *Dice, set: *const Set, cable: *const Cable) void {
    const t = &s.throw.?;
    const all = t.round *% t.hits +% t.hit;
    const cell = set.cells[all % set.many];
    const salt = set.seed + 1000 * (1 + @as(u64, all));
    const luck = cable.luck;
    const from = place(t.hit, t.hits, set.hurry) * t.length;
    t.next = place(t.hit + 1, t.hits, set.hurry) * t.length;
    const rise = @max(set.come, @as(f32, @floatCast(1 / @max(1, t.next - from))));
    s.rolled = lot(t.id, 0, salt);
    s.number = all;
    s.ring = @intFromFloat(0.005 * s.rate);
    s.shown.store(all % set.many, .monotonic);

    var h = Head{ .wet = true, .silent = cell <= rest or lot(t.id, 3, salt) < set.dice[1] + luck };
    const n: f32 = @floatFromInt(t.hit);
    const left: f32 = @floatFromInt(t.hits - 1 - t.hit);
    const far = n / @as(f32, @floatFromInt(@max(1, t.hits - 1)));
    const loud = std.math.pow(f32, 1 - @abs(set.fade), if (set.fade >= 0) n else left);
    h.gain = both(loud);
    h.gain *= if (all % 2 == 1) Pair{ 1 - set.spread, 1 } else Pair{ 1, 1 - set.spread };
    h.filters = set.tone != 0 and t.hit > 0;
    if (h.filters) h.setup = if (set.tone < 0) .init(.low, 16000 * @exp2(6.5 * set.tone * far), 0.9, 0, s.rate) else .init(.high, 30 * @exp2(7 * set.tone * far), 0.9, 0, s.rate);

    // The first time through, a slice that is yet to come is the sound itself.
    if (t.fresh and all == 0) {
        s.change(h, rise);
        return;
    }
    var pitch = @as(f64, @floatFromInt(@max(rest + 1, cell))) + set.climb * n + 12 * @as(f64, cable.pitch);
    if (lot(t.id, 4, salt) < set.dice[3] + luck) pitch += jumps[@intFromFloat(lot(t.id, 5, salt) * 3.999)];
    h.live = false;
    h.speed = @exp2(std.math.clamp(pitch, -48, 36) / 12);
    h.backward = lot(t.id, 6, salt) < set.dice[2] + luck;
    // From further back in the sound, as far as there is any.
    var back = std.math.clamp(@as(f64, cable.place), 0, 1);
    if (lot(t.id, 7, salt) < set.dice[4] + luck) back = 0.125 * (1 + @floor(lot(t.id, 8, salt) * 7.999));
    const oldest = s.written - @min(s.written, @min(s.whole, s.data.len - 64));
    const steps_back: u64 = @intFromFloat(@round(back * s.reach(set)));
    h.start = @max(oldest, t.start -| steps_back);
    // It turns around where the slice ends. What is not there yet cannot be overtaken.
    const there: f64 = @floatFromInt(s.written - h.start);
    h.bound = @max(32, if (h.speed <= 1 and set.tape <= 0 and !h.backward) t.slice else @min(t.slice, there));
    if (h.backward) h.bound = @max(32, @min(h.bound, (t.next - from) * h.speed));
    s.change(h, rise);
}
fn end(s: *Dice, set: *const Set) void {
    s.throw = null;
    s.change(.{}, set.come);
    s.shown.store(std.math.maxInt(u32), .monotonic);
}
fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) x else 0;
}

pub fn process(s: *Dice, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const set = setOf(m, ctx, s.rate);
    const jack = struct {
        fn at(p: *const Module.Inputs, which: In, i: usize) f32 {
            return finite(p.cvAt(@backingInt(which), 0, i));
        }
    }.at;
    const forget = @exp(-1 / (0.002 * s.rate));
    for (from..to) |i| {
        const raw = in.sum(0, i);
        const x = Pair{ finite(raw[0]), finite(raw[1]) };
        const cable = Cable{ .grid = std.math.clamp(jack(in, .grid, i), -8, 8), .pitch = jack(in, .pitch, i), .place = jack(in, .place, i), .luck = std.math.clamp(jack(in, .luck, i), 0, 1) };

        // Where the song is, or a song would be.
        if (ctx.playing) s.free = (ctx.position + ctx.increment * @as(f64, @floatFromInt(i))) / 960 else s.free += 1 / set.beat;
        if (ctx.playing != s.was_playing or ctx.jump and i == 0) s.new = true;
        s.was_playing = ctx.playing;
        const hold = jack(in, .hold, i) >= 0.5;
        const kick = jack(in, .throw, i) >= 0.5;
        if (hold and !s.held) {
            s.turn +%= 1;
            s.begin(&set, &cable, s.turn +% (1 << 32), true);
        } else if (!hold and s.held) {
            if (s.throw) |t| if (t.held) s.end(&set);
        } else if (kick and !s.thrown and !hold) {
            s.turn +%= 1;
            if (lot(s.turn, 9, set.seed) < set.chance) s.begin(&set, &cable, s.turn +% (1 << 32), false);
        }
        s.held = hold;
        s.thrown = kick;
        if (set.throws > 0) {
            const period = throws[set.throws - 1];
            const at = (s.free - @mod(set.offset, period)) / period + 1e-7;
            const which: i64 = @intFromFloat(@floor(at));
            // Where the song starts or a loop goes back to may be such a place too.
            const now = if (s.new) ctx.playing and (at - @floor(at)) * period * set.beat < sig.block else which != s.last;
            if (now and !hold) {
                var id = which;
                // After so many bars, the dice fall as they did.
                if (set.keep > 0) id = @mod(which, @as(i64, @intFromFloat(@max(1, @round(set.keep / period)))));
                const key: u64 = @bitCast(id);
                if (lot(key, 9, set.seed) < set.chance) s.begin(&set, &cable, key, false);
            }
            s.last = which;
        }
        s.new = false;

        // What is being played is not written over.
        const full = if (s.throw) |t| s.written - t.start >= @as(u64, @intFromFloat(t.slice)) + 2048 else false;
        if (full) s.stopped = true else {
            s.resumeWriting();
            s.data[@as(usize, @intCast(s.written & (s.data.len - 1)))] = x;
            s.written += 1;
            s.whole += 1;
        }

        const a = s.sound(&s.tail, x);
        const b = s.sound(&s.head, x);
        s.come = @min(1, s.come + s.rise);
        var parts: [3]Pair = @splat(both(0));
        parts[partOf(&s.head)] = b * both(s.come);
        parts[partOf(&s.tail)] += a * both(1 - s.come);
        s.lost = parts;
        s.lost[partOf(&s.head)] -= b;
        for (&parts, &s.left) |*p, *l| {
            p.* += l.*;
            l.* *= both(forget);
        }
        const again = parts[@backingInt(Part.again)] * both(set.level);
        const repeats = parts[@backingInt(Part.live)] * both(set.level) + again;
        m.out[0].audio.data[0][i] = switch (set.out) {
            .insert => parts[@backingInt(Part.dry)] + repeats,
            .mix => x + again,
            .only => repeats,
        };
        m.out[1].audio.data[0][i] = repeats;
        const busy = s.throw != null;
        m.out[2].cv.data[0][i] = if (busy) 1 else 0;
        m.out[3].cv.data[0][i] = if (s.ring > 0) 1 else 0;
        m.out[4].cv.data[0][i] = if (busy) @as(f32, @floatFromInt(s.number % set.many)) / steps else 0;
        m.out[5].cv.data[0][i] = s.rolled;
        s.ring -|= 1;

        // On to the next frame.
        const far = if (s.throw) |t| t.now / t.length else 0;
        const slide = if (set.tape == 0) 1 else if (set.tape < 0) @max(0, 1 + set.tape * far) else @exp2(2 * set.tape * far);
        for ([_]*Head{ &s.tail, &s.head }) |h| if (!h.live) {
            h.at += h.speed * slide;
        };
        if (s.throw) |*t| {
            t.now += 1;
            if (t.now >= t.next - 1e-6) {
                t.hit += 1;
                if (t.hit < t.hits) s.strike(&set, &cable) else if (t.held) {
                    t.now -= t.length;
                    t.hit = 0;
                    t.round +%= 1;
                    s.strike(&set, &cable);
                } else s.end(&set);
            }
        }
    }
}

test {
    _ = @import("dice_tests.zig");
}
