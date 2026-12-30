//! What the sound of the tracks is made of, for the window that shows it. Everything here
//! runs on the main thread, on copies that the taps of the channels keep.
//!
//! Each look takes the last 8192 frames apart for low frequencies and the last 2048 for
//! high ones, so that a bass has a pitch and a hi-hat has a moment. Both are gathered in
//! bands of a twelfth of an octave. Pink noise is a level line in these, and a sine shows
//! at its own level, whichever of the two has seen it.
const std = @import("std");
const fx = @import("fx");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Tap = Module.Tap;
const Pair = @import("../rack/signal.zig").Pair;
const Emerald = @This();

pub const bands = 512;
/// So many looks are kept.
pub const history = 512;
/// Frames between two looks.
pub const hop = 1024;
pub const lowest = 20.0;
pub const highest = 20000.0;
pub const octaves = @log2(highest / lowest);
/// In dB. Nothing below this is shown.
pub const floor = -110.0;
/// What a row of the history can hold, in dB. A band of a loud mix rarely gets above the
/// second.
pub const cold = -90.0;
pub const hot = -12.0;
const many = 8192;
const few = 2048;
/// Below the first only the long look counts, and above the second only the short one.
const between = [2]f32{ 500, 1500 };
/// The most tracks at once. The master is always there.
pub const room = 8;
/// Besides them the master, and one that is only picked.
const slots = room + 2;

pub fn hertz(at: f32) f32 {
    return lowest * @exp2(at * octaves);
}
/// From 0 to 1 along the axis.
pub fn along(hz: f32) f32 {
    return @log2(@max(hz, 1) / lowest) / octaves;
}

/// The transforms with all that depends on the rate alone.
pub const Look = struct {
    long: fx.spectrum.Transform(many),
    short: fx.spectrum.Transform(few),
    re: [many]f32,
    im: [many]f32,
    sum: [many / 2 + 2]f64,
    rate: f32 = 0,

    pub fn init(l: *Look, rate: f32) void {
        l.long.init();
        l.short.init();
        l.rate = rate;
    }
    /// The level of every band in dB.
    pub fn of(l: *Look, x: *const [many]Pair, out: *[bands]f32) void {
        var low: [bands]f32 = undefined;
        l.part(many, &l.long, x, &low);
        l.part(few, &l.short, x[many - few ..], out);
        for (out, low, 0..) |*y, a, i| {
            const hz = hertz(@as(f32, @floatFromInt(i)) / (bands - 1));
            const t = std.math.clamp(@log2(hz / between[0]) / @log2(between[1] / between[0]), 0, 1);
            y.* = @max(floor, 10 * std.math.log10(@max(1e-12, a * (1 - t) + y.* * t)));
        }
    }
    fn part(l: *Look, comptime n: usize, f: *const fx.spectrum.Transform(n), x: *const [n]Pair, out: *[bands]f32) void {
        const re = l.re[0..n];
        const im = l.im[0..n];
        for (x, re, im, f.window) |y, *a, *b, w| {
            a.* = y[0] * w * w;
            b.* = y[1] * w * w;
        }
        f.run(re, im);
        // Both sides went through as one complex sound. Their powers together are in each
        // frequency and its mirror image.
        const unit = 4 * 4 / @as(f64, n * n) / 4;
        l.sum[0] = 0;
        for (0..n / 2 + 1) |k| {
            const m = (n - k) % n;
            const p = @as(f64, re[k]) * re[k] + @as(f64, im[k]) * im[k] + @as(f64, re[m]) * re[m] + @as(f64, im[m]) * im[m];
            l.sum[k + 1] = l.sum[k] + p * unit;
        }
        const wide = l.rate / n;
        for (out, 0..) |*y, i| {
            const at = hertz(@as(f32, @floatFromInt(i)) / (bands - 1)) / wide;
            const half = @max(0.75, at * (@exp2(1.0 / 24.0) - 1));
            // How much of a sine in the middle its band catches.
            const share = 1 + 0.5 * @min(1, half - 0.5);
            y.* = @floatCast(@max(0, l.upTo(n, at + half) - l.upTo(n, at - half)) / share);
        }
    }
    /// All power below a place between two frequencies. Each reaches half way to the next.
    fn upTo(l: *const Look, comptime n: usize, at: f32) f64 {
        const x = std.math.clamp(at + 0.5, 0, @as(f32, n / 2) + 0.999);
        const i: usize = @intFromFloat(x);
        return l.sum[i] + (l.sum[i + 1] - l.sum[i]) * (x - @as(f32, @floatFromInt(i)));
    }
};

/// One track, or the master.
pub const Source = struct {
    /// Its channel, or zero if nobody uses this one.
    id: u32 = 0,
    /// How far its tap had come at the last turn.
    seen: u32 = 0,
    now: [bands]f32,
    /// The highest of the last moments, and what was usual in the last two seconds.
    peak: [bands]f32,
    held: [bands]u16,
    usual: [bands]f32,
    rows: [history][bands]u8,
    /// No two rows of all sources have the same.
    serials: [history]u32,

    fn clear(x: *Source, id: u32) void {
        x.id = id;
        x.seen = 0;
        x.now = @splat(floor);
        x.peak = @splat(floor);
        x.held = @splat(0);
        x.usual = @splat(0);
        for (&x.rows) |*row| row.* = @splat(0);
        x.serials = @splat(0);
    }
    pub fn mean(x: *const Source, i: usize) f32 {
        return @max(floor, 10 * std.math.log10(@max(1e-12, x.usual[i])));
    }
};
/// Two tracks that are about as loud as each other in the same range.
pub const Meeting = struct { a: usize, b: usize, from: usize, to: usize, weight: f32 };

look: Look,
sources: [slots]Source,
/// The tracks to show, by their channels. Nobody has chosen any yet, or somebody has.
shown: [room]u32 = @splat(0),
chosen: bool = false,
/// Whose history and wave there is to see. The master, unless it is one of the tracks.
picked: u32 = 0,
/// How far the master was looked at.
at: u32 = 0,
begun: bool = false,
still: u32 = 0,
/// Nothing moves any more.
calm: bool = true,
frozen: bool = false,
/// The next row to write, and so many there are.
row: usize = 0,
serial: u32 = 0,
/// The last sound of what is picked.
wave: [many]Pair,

pub fn create(alloc: std.mem.Allocator, rate: f32) !*Emerald {
    const e = try alloc.create(Emerald);
    e.* = .{ .look = undefined, .sources = undefined, .wave = undefined };
    e.look.init(rate);
    e.wave = @splat(@splat(0));
    for (&e.sources) |*x| x.clear(0);
    return e;
}
/// The song is another one, and its channels may have the numbers of those before.
pub fn restart(e: *Emerald) void {
    for (&e.sources) |*x| x.clear(0);
    e.wave = @splat(@splat(0));
    e.shown = @splat(0);
    e.chosen = false;
    e.picked = 0;
    e.begun = false;
    e.calm = false;
}
/// The song must still be there, for its channels stop copying what they play.
pub fn destroy(e: *Emerald, alloc: std.mem.Allocator, s: *Session) void {
    for (s.patch.modules.items) |m| if (tapOf(m)) |t| t.watch(false);
    alloc.destroy(e);
}
fn tapOf(m: *Module) ?*Tap {
    return switch (m.state) {
        .channel => |c| &c.seen,
        .out => |o| &o.analysis.tap,
        else => null,
    };
}
fn heard(s: *Session, id: u32) ?*Tap {
    return tapOf(s.patch.find(id) orelse return null);
}
pub fn sourceOf(e: *Emerald, id: u32) ?*Source {
    for (&e.sources) |*x| if (x.id == id and id != 0) return x;
    return null;
}
pub fn shows(e: *const Emerald, id: u32) bool {
    return std.mem.findScalar(u32, &e.shown, id) != null;
}
/// Another track, or one less. Nothing happens if there are enough of them.
pub fn toggle(e: *Emerald, id: u32) bool {
    e.chosen = true;
    e.calm = false;
    const from: u32, const to: u32 = if (e.shows(id)) .{ id, 0 } else .{ 0, id };
    const i = std.mem.findScalar(u32, &e.shown, from) orelse return false;
    e.shown[i] = to;
    return true;
}
/// Keeps up with the tracks of the song. True if something else is to be seen now.
fn follow(e: *Emerald, s: *Session) bool {
    var changed = false;
    if (!e.chosen) {
        var first: [room]u32 = @splat(0);
        var n: usize = 0;
        for (s.strips.items) |*x| if (x.under == 0 and !x.group and n < room) {
            first[n] = x.channel.id;
            n += 1;
        };
        if (!std.mem.eql(u32, &first, &e.shown)) changed = true;
        e.shown = first;
    }
    for (&e.shown) |*id| if (id.* != 0 and heard(s, id.*) == null) {
        id.* = 0;
        changed = true;
    };
    if (heard(s, e.picked) == null) {
        e.picked = s.out.id;
        changed = true;
    }
    for (&e.sources) |*x| if (x.id != 0 and x.id != s.out.id and !e.shows(x.id) and x.id != e.picked) {
        if (heard(s, x.id)) |t| t.watch(false);
        x.id = 0;
        changed = true;
    };
    for ([_]u32{ s.out.id, e.picked } ++ e.shown) |id| if (id != 0 and e.sourceOf(id) == null) {
        const x = for (&e.sources) |*x| {
            if (x.id == 0) break x;
        } else unreachable;
        x.clear(id);
        changed = true;
    };
    for (&e.sources) |*x| if (x.id != 0) {
        const t = heard(s, x.id).?;
        if (!t.on.load(.monotonic)) {
            t.watch(true);
            x.seen = t.count.load(.acquire);
        }
    };
    return changed;
}

/// Looks at what has been played since the last time. True if there is something new.
pub fn tick(e: *Emerald, s: *Session) bool {
    const rate: f32 = @floatCast(s.engine.rate);
    if (rate != e.look.rate) e.look.rate = rate;
    const changed = e.follow(s);
    if (changed) e.calm = false;
    const master = tapOf(s.out).?;
    const now = master.count.load(.acquire);
    if (!e.begun or e.frozen) {
        e.begun = true;
        e.at = now;
        return changed;
    }
    var turns = (now -% e.at) / hop;
    var silent = false;
    if (turns == 0) {
        // The song and with it the taps may rest. Then everything sinks by itself.
        e.still += 1;
        if (e.still < 10 or e.calm) return changed;
        silent = true;
        turns = 1;
    } else {
        e.still = 0;
        // After a pause of the window, what is gone is gone.
        if (turns > 5) {
            e.at = now -% 5 * hop;
            turns = 5;
        }
    }
    var moved: [slots]bool = @splat(false);
    var ends: [slots]u32 = @splat(0);
    if (!silent) for (&e.sources, &moved, &ends) |*x, *m, *end| if (x.id != 0) {
        end.* = heard(s, x.id).?.count.load(.acquire);
        // One that rests while the others play has nothing new to say.
        m.* = end.* != x.seen;
        x.seen = end.*;
    };
    var fresh = false;
    for (0..turns) |_| {
        if (!silent) e.at +%= hop;
        const behind = now -% e.at;
        var loud = false;
        var bins: [slots]?[bands]f32 = @splat(null);
        for (&e.sources, moved, ends, &bins) |*x, m, end, *bin| if (x.id != 0) {
            var wave: [many]Pair = @splat(@splat(0));
            const new = m and !silent and heard(s, x.id).?.last(end -% behind, &wave);
            var top: f32 = 0;
            if (new) for (wave) |y| {
                top = @max(top, @max(@abs(y[0]), @abs(y[1])));
            };
            if (x.id == e.picked) e.wave = if (new) wave else @splat(@splat(0));
            if (top < 1e-5) continue;
            loud = true;
            var out: [bands]f32 = undefined;
            e.look.of(&wave, &out);
            bin.* = out;
        };
        if (!loud and e.calm) continue;
        var rest = true;
        for (&e.sources, bins) |*x, bin| if (x.id != 0) {
            if (!e.learn(x, if (bin) |*b| b else null)) rest = false;
        };
        e.row = (e.row + 1) % history;
        e.calm = !loud and rest;
        fresh = true;
    }
    return changed or fresh;
}
/// True if it has sunk to the ground.
fn learn(e: *Emerald, x: *Source, new: ?*const [bands]f32) bool {
    const seconds = hop / e.look.rate;
    var rest = true;
    const slow = 1 - @exp(-seconds / 2.0);
    e.serial +%= 1;
    x.serials[e.row] = e.serial;
    for (&x.now, &x.peak, &x.held, &x.usual, &x.rows[e.row], 0..) |*y, *peak, *held, *usual, *cell, i| {
        const v = if (new) |n| n[i] else floor;
        // It jumps up and sinks by 60 dB in a second.
        y.* = if (v > y.*) y.* + (v - y.*) * 0.8 else @max(v, y.* - 60 * seconds);
        if (y.* >= peak.*) {
            peak.* = y.*;
            held.* = @intFromFloat(1.5 / seconds);
        } else if (held.* > 0) held.* -= 1 else peak.* = @max(y.*, peak.* - 24 * seconds);
        usual.* += (@exp(v * (std.math.ln10 / 10.0)) - usual.*) * slow;
        // Curved, so that quiet things stay dark and loud ones stand out.
        const warm = std.math.clamp((v - cold) / (hot - cold), 0, 1);
        cell.* = @intFromFloat(warm * warm * @sqrt(warm) * 255);
        if (peak.* > floor + 0.5) rest = false;
    }
    return rest;
}
/// The row of the history that many looks ago, and what it is known by.
pub fn past(e: *const Emerald, x: *const Source, ago: usize) struct { *const [bands]u8, u32 } {
    const i = (e.row + 2 * history - 1 - ago) % history;
    return .{ &x.rows[i], x.serials[i] };
}

/// Where tracks get in each other's way, the worst first: ranges of a quarter of an octave
/// or more in which two of them are usually loud and within 9 dB of each other. If a track
/// is picked, only those with it. A return plays what the tracks send there, so it always
/// meets them, and does not count.
pub fn meetings(e: *const Emerald, s: *const Session, out: *[3]Meeting) []Meeting {
    const near = 9.0;
    const least: usize = @intFromFloat(0.25 * bands / octaves);
    var n: usize = 0;
    var levels: [slots][bands]f32 = undefined;
    var tops: [slots]f32 = @splat(floor);
    for (&e.sources, &levels, &tops) |*x, *l, *top| if (x.id != 0) {
        for (l, 0..) |*y, i| {
            y.* = x.mean(i);
            top.* = @max(top.*, y.*);
        }
    };
    var counts: [slots]bool = @splat(false);
    for (s.strips.items) |*strip| if (strip.sort() == .midi or strip.sort() == .audio) {
        for (&e.sources, &counts) |*x, *c| if (x.id == strip.channel.id and e.shows(x.id)) {
            c.* = true;
        };
    };
    const one = for (&e.sources, 0..) |*x, i| {
        if (x.id == e.picked and e.shows(x.id)) break i;
    } else null;
    for (0..e.sources.len) |a| for (a + 1..e.sources.len) |b| {
        if (!counts[a] or !counts[b]) continue;
        if (one) |k| if (a != k and b != k) continue;
        var worst: ?Meeting = null;
        var from: usize = 0;
        var weight: f32 = 0;
        for (0..bands + 1) |i| {
            if (i < bands) {
                const x = levels[a][i];
                const y = levels[b][i];
                if (x > @max(-54, tops[a] - 18) and y > @max(-54, tops[b] - 18) and @abs(x - y) < near) {
                    weight += @min(x, y) + 60;
                    continue;
                }
            }
            if (i - from >= least and (worst == null or weight > worst.?.weight)) worst = .{ .a = a, .b = b, .from = from, .to = i - 1, .weight = weight };
            from = i + 1;
            weight = 0;
        }
        const found = worst orelse continue;
        var k = n;
        while (k > 0 and out[k - 1].weight < found.weight) k -= 1;
        if (k == out.len) continue;
        n = @min(n + 1, out.len);
        std.mem.copyBackwards(Meeting, out[k + 1 .. n], out[k .. n - 1]);
        out[k] = found;
    };
    return out[0..n];
}
/// How alike both sides of the picked sound are, from -1 to 1. Zero for silence.
pub fn alike(e: *const Emerald) f32 {
    var sum: [3]f64 = @splat(0);
    for (e.wave) |x| {
        sum[0] += x[0] * x[0];
        sum[1] += x[1] * x[1];
        sum[2] += x[0] * x[1];
    }
    const scale = @sqrt(sum[0] * sum[1]);
    return if (scale > 1e-9) @floatCast(sum[2] / scale) else 0;
}
/// Where a wave begins, so that it stands still on the screen: the steepest way up through
/// zero that leaves room for `length` frames after it.
pub fn trigger(e: *const Emerald, length: usize) usize {
    var low: f32 = 0;
    var before: f32 = 0;
    var top: f32 = 0;
    var best: usize = many - length;
    var steep: f32 = 0;
    const k = 1 - @exp(-std.math.tau * 400 / e.look.rate);
    const from = many - length - @min(many - length, 2048);
    for (e.wave[from .. many - length], from..) |x, i| {
        low += ((x[0] + x[1]) * 0.5 - low) * k;
        top = @max(top, low);
        // The first one is as good as any later one that is not clearly steeper.
        if (before <= 0 and low > 0 and low - before > steep * 1.2) {
            steep = low - before;
            best = i;
        }
        before = low;
    }
    return best;
}

const testing = std.testing;
const expect = testing.expect;

test {
    _ = @import("ui/emerald.zig");
}
test "a band shows a sine at its level wherever it lies, and pink noise as a level line" {
    const e = try testing.allocator.create(Look);
    defer testing.allocator.destroy(e);
    e.init(48000);
    var x: [many]Pair = undefined;
    var out: [bands]f32 = undefined;
    for ([_]f32{ 41.2, 55, 110, 333, 500, 731, 1000, 1499, 3000, 7040, 15000 }) |hz| {
        for (&x, 0..) |*y, i| y.* = @splat(0.1 * @sin(std.math.tau * hz * @as(f32, @floatFromInt(i)) / 48000));
        e.of(&x, &out);
        const best = std.mem.findMax(f32, &out);
        errdefer std.debug.print("{d} Hz: {d} dB at {d}\n", .{ hz, out[best], hertz(@as(f32, @floatFromInt(best)) / (bands - 1)) });
        // The low ones are blurred by a few hertz.
        try expect(@abs(out[best] + 20) < 1.5);
        try expect(@abs(hertz(@as(f32, @floatFromInt(best)) / (bands - 1)) - hz) < @max(5, hz * 0.045));
        // Two octaves away there is next to nothing.
        for (out, 0..) |y, i| {
            const f = hertz(@as(f32, @floatFromInt(i)) / (bands - 1));
            if (@abs(@log2(f / hz)) > 2) try expect(y < -75);
        }
    }
    // Only on one side it has half the power.
    for (&x, 0..) |*y, i| y.* = .{ @sin(std.math.tau * 1000 * @as(f32, @floatFromInt(i)) / 48000), 0 };
    e.of(&x, &out);
    try expect(@abs(std.mem.max(f32, &out) + 3) < 1);
    // Pink noise: white noise through a row of simple filters (Paul Kellet's numbers).
    var random = std.Random.DefaultPrng.init(5);
    const r = random.random();
    var b: [6]f32 = @splat(0);
    var sum: [bands]f64 = @splat(0);
    const rounds = 60;
    for (0..rounds) |_| {
        for (&x) |*y| {
            const white = r.float(f32) * 2 - 1;
            for (&b, [_]f32{ 0.99886, 0.99332, 0.96900, 0.86650, 0.55000, -0.7616 }, [_]f32{ 0.0555179, 0.0750759, 0.1538520, 0.3104856, 0.5329522, -0.0168980 }) |*z, stay, in| z.* = stay * z.* + white * in;
            var v = white * 0.5362;
            for (b) |z| v += z;
            y.* = @splat(v * 0.05);
        }
        e.of(&x, &out);
        for (&sum, out) |*a, y| a.* += @exp(@as(f64, y) * (std.math.ln10 / 10.0)) / rounds;
    }
    var low: f64 = 1000;
    var high: f64 = -1000;
    const from: usize = @intFromFloat(along(100) * bands);
    const to: usize = @intFromFloat(along(14000) * bands);
    // A third of an octave each.
    var i = from;
    while (i + 17 < to) : (i += 17) {
        var mean: f64 = 0;
        for (sum[i..][0..17]) |y| mean += y / 17;
        const db = 10 * std.math.log10(mean);
        low = @min(low, db);
        high = @max(high, db);
    }
    errdefer std.debug.print("{d} to {d} dB\n", .{ low, high });
    try expect(high - low < 3.5);
}

/// Writes sines into the taps of some channels, as if they had played them.
fn pretend(s: *Session, ids: []const u32, hz: []const f32, frames: usize) void {
    var n: usize = 0;
    while (n < frames) : (n += 64) for (ids, hz) |id, f| {
        var x: [64]Pair = undefined;
        const t = heard(s, id).?;
        for (&x, 0..) |*y, i| y.* = @splat(0.2 * @sin(std.math.tau * f * @as(f32, @floatFromInt((t.count.raw +% i) % 48000)) / 48000));
        t.put(&x);
    };
}

test "Emerald follows the tracks, sees who meets whom, sinks when it is quiet and lets go of all taps" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    while (s.strips.items.len < 12) _ = try s.addTrack(.audio);
    const e = try Emerald.create(testing.allocator, 48000);
    var open = true;
    defer if (open) e.destroy(testing.allocator, s);
    for (s.strips.items) |*x| try expect(!heard(s, x.channel.id).?.on.raw);
    try expect(e.tick(s) and e.picked == s.out.id);
    // Eight of them, and the master.
    var on: usize = 0;
    for (s.strips.items) |*x| on += @intFromBool(heard(s, x.channel.id).?.on.raw);
    try testing.expectEqual(room, on);
    try expect(heard(s, s.out.id).?.on.raw);

    const a = e.shown[0];
    const b = e.shown[1];
    const c = e.shown[2];
    const ids = [_]u32{ s.out.id, a, b, c };
    for (0..200) |_| {
        pretend(s, &ids, &.{ 1000, 100, 104, 1000 }, hop);
        try expect(e.tick(s));
    }
    try expect(!e.calm);
    const x = e.sourceOf(a).?;
    try expect(@abs(x.now[@intFromFloat(along(100) * (bands - 1))] + 14) < 2);
    try expect(e.sourceOf(e.shown[3]).?.now[250] == floor);
    var three: [3]Meeting = undefined;
    const all = e.meetings(s, &three);
    try testing.expectEqual(1, all.len);
    try expect(e.sources[all[0].a].id == a and e.sources[all[0].b].id == b);
    try expect(hertz(@as(f32, @floatFromInt(all[0].from)) / (bands - 1)) < 104 and hertz(@as(f32, @floatFromInt(all[0].to)) / (bands - 1)) > 100);
    // With one that meets nobody there is nothing to say.
    e.picked = c;
    _ = e.tick(s);
    try testing.expectEqual(0, e.meetings(s, &three).len);

    // The full row takes no ninth track, but a track can be looked at without a line.
    const extra = s.strips.items[11].channel.id;
    try expect(!e.shows(extra) and !e.toggle(extra));
    e.picked = extra;
    try expect(e.tick(s) and e.sourceOf(extra) != null);
    try expect(e.toggle(a) and !e.shows(a));
    try expect(e.tick(s) and !heard(s, a).?.on.raw and e.sourceOf(a) == null);

    // A long break of the window is no trouble, and frozen it stays as it is.
    pretend(s, &ids, &.{ 1000, 100, 104, 1000 }, 100 * hop);
    try expect(e.tick(s));
    e.frozen = true;
    const row = e.row;
    pretend(s, &ids, &.{ 1000, 100, 104, 1000 }, 4 * hop);
    try expect(!e.tick(s) and e.row == row);
    e.frozen = false;
    // Nothing plays any more: it sinks, and then nobody has to draw it again.
    for (0..600) |_| _ = e.tick(s);
    try expect(e.calm and !e.tick(s));
    for (&e.sources) |*y| if (y.id != 0) try expect(std.mem.max(f32, &y.peak) <= floor + 0.5);

    // A track goes, and another song comes.
    const gone = for (s.strips.items, 0..) |*y, i| {
        if (y.channel.id == b) break i;
    } else unreachable;
    try s.removeStrip(gone);
    try expect(e.tick(s) and !e.shows(b));
    e.restart();
    try expect(e.tick(s) and e.picked == s.out.id and e.shows(a));
    open = false;
    e.destroy(testing.allocator, s);
    for (s.patch.modules.items) |m| if (tapOf(m)) |tap| try expect(!tap.on.raw);
}

test "the taps of the mixer hold what a playing song sounds like" {
    const s = try @import("greeting.zig").demo(testing.allocator, 48000);
    defer s.destroy();
    const e = try Emerald.create(testing.allocator, 48000);
    defer e.destroy(testing.allocator, s);
    _ = e.tick(s);
    Session.Timeline.begin(s, 0);
    s.engine.playing.store(true, .release);
    var buf: [512]Pair = undefined;
    var rows: usize = 0;
    for (0..300) |_| {
        s.engine.render(&buf);
        const before = e.row;
        _ = e.tick(s);
        rows += (e.row + history - before) % history;
    }
    try expect(rows > 100);
    var loud: usize = 0;
    for (&e.sources) |*x| if (x.id != 0) {
        loud += @intFromBool(std.mem.max(f32, &x.peak) > -50);
    };
    // The master and some of the tracks.
    try expect(loud > 2);
}
