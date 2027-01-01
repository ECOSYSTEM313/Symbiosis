//! How the clock of another computer stands to ours. Nobody sets a clock. Both count
//! nanoseconds from a moment of their own, and a question with its answer tells the
//! difference, except for what the way there and the way back do not have in common.
const std = @import("std");
const Clock = @This();
const ms = std.time.ns_per_ms;
/// Two crystals may drift apart by this share, and we follow no faster than that.
const drift = 100e-6;
const slew = 500e-6;
const Sample = struct { at: u64, offset: i64, trip: u64 };

samples: [32]Sample = undefined,
count: usize = 0,
next: usize = 0,
/// Theirs less ours, and when that was worked out.
offset: f64 = 0,
at: u64 = 0,
/// The shortest way there and back that counts now.
trip: u64 = 0,
/// How much faster their crystal runs than ours, as a share. Zero until it is known.
rate: f64 = 0,
/// The quickest answer of each second, over the last minute, to see the drift in.
long: [64]Sample = undefined,
long_count: usize = 0,
long_next: usize = 0,
second: ?Sample = null,
since: u64 = 0,

pub fn ready(c: *const Clock) bool {
    return c.count >= 4;
}
/// We asked at `t0` and heard the answer at `t3`. They heard it at `t1` and answered at
/// `t2`, by their clock.
pub fn add(c: *Clock, t0: u64, t1: u64, t2: u64, t3: u64) void {
    if (t3 < t0 or t2 < t1 or t3 - t0 > 500 * ms) return;
    const trip = (t3 - t0) -| (t2 - t1);
    const twice = @as(i128, t1) - t0 + t2 - t3;
    const new = Sample{ .at = t3, .offset = std.math.cast(i64, @divFloor(twice, 2)) orelse return, .trip = trip };
    // An answer is off by half of its way at most. If it is off by more, one of the two
    // clocks has stood still, as when a computer sleeps, and all from before is worthless.
    if (c.count > 0) {
        const expected = c.offset + c.rate * @as(f64, @floatFromInt(t3 -| c.at));
        const room: f64 = @floatFromInt((trip + c.trip) / 2 + 5 * ms);
        if (@abs(@as(f64, @floatFromInt(new.offset)) - expected) > room) c.* = .{};
    }
    c.samples[c.next] = new;
    c.next = (c.next + 1) % c.samples.len;
    c.count = @min(c.count + 1, c.samples.len);
    c.watch(c.samples[(c.next + c.samples.len - 1) % c.samples.len]);
    // The quickest answer has the least room for an error, but an old one has drifted.
    var best = c.samples[0];
    for (c.samples[1..c.count]) |x| if (doubt(&x, t3) < doubt(&best, t3)) {
        best = x;
    };
    c.trip = best.trip;
    // What an old answer said then has moved on by the drift since.
    const to = @as(f64, @floatFromInt(best.offset)) + c.rate * @as(f64, @floatFromInt(t3 -| best.at));
    const passed: f64 = @floatFromInt(t3 -| c.at);
    c.at = t3;
    // At first it jumps, which is also what somebody who has slept begins with. Else the
    // song would hear it.
    c.offset = if (!c.ready() or @abs(to - c.offset) > 5 * ms) to else c.offset + c.rate * passed + std.math.clamp(to - c.offset - c.rate * passed, -slew * passed, slew * passed);
}
/// Fits a line through the quick answers of the last minute. Its slope is the drift.
fn watch(c: *Clock, x: Sample) void {
    if (c.second) |best| {
        if (x.trip < best.trip) c.second = x;
    } else {
        c.second = x;
        c.since = x.at;
    }
    if (x.at -| c.since < std.time.ns_per_s) return;
    c.long[c.long_next] = c.second.?;
    c.long_next = (c.long_next + 1) % c.long.len;
    c.long_count = @min(c.long_count + 1, c.long.len);
    c.second = null;
    if (c.long_count < 10) return;
    const first = c.long[0];
    var quickest = first.trip;
    for (c.long[0..c.long_count]) |s| quickest = @min(quickest, s.trip);
    var n: f64 = 0;
    var sx: f64 = 0;
    var sy: f64 = 0;
    var sxx: f64 = 0;
    var sxy: f64 = 0;
    for (c.long[0..c.long_count]) |s| {
        // A slow answer says too little.
        if (s.trip > 2 * quickest + ms) continue;
        const t: f64 = @floatFromInt(@as(i128, s.at) - first.at);
        const y: f64 = @floatFromInt(s.offset - first.offset);
        n += 1;
        sx += t;
        sy += y;
        sxx += t * t;
        sxy += t * y;
    }
    const spread = n * sxx - sx * sx;
    if (n < 8 or spread <= 0) return;
    c.rate = std.math.clamp((n * sxy - sx * sy) / spread, -slew, slew);
}
fn doubt(x: *const Sample, now: u64) f64 {
    return @as(f64, @floatFromInt(x.trip)) / 2 + drift * @as(f64, @floatFromInt(now -| x.at));
}
/// A beat may have been set before our clock began.
pub fn signedTime(c: *const Clock, theirs: u64) i128 {
    return @as(i128, theirs) - @as(i128, @intFromFloat(@round(c.offset)));
}
/// One of their moments, by our clock.
pub fn ours(c: *const Clock, theirs: u64) u64 {
    return @intCast(std.math.clamp(c.signedTime(theirs), 0, std.math.maxInt(u64)));
}

/// Their crystal against ours, on a network that delays every packet differently.
fn drifted(fast: f64, known: bool) !struct { worst: f64, rate: f64 } {
    var c = Clock{};
    var random = std.Random.DefaultPrng.init(11);
    const r = random.random();
    var worst: f64 = 0;
    for (1..8 * 90) |i| {
        const now = i * 125 * ms;
        const there = struct {
            fn at(t: u64, share: f64) u64 {
                return t + 7000 * ms + @as(u64, @intFromFloat(@as(f64, @floatFromInt(t)) * share));
            }
        }.at;
        const out = 200_000 + r.uintLessThan(u64, 3 * ms);
        const back = 200_000 + r.uintLessThan(u64, 3 * ms);
        c.add(now, there(now + out, fast), there(now + out, fast), now + out + back);
        if (!known) c.rate = 0;
        // After the first half minute, how far off is a moment a little ahead?
        if (i < 8 * 30) continue;
        const soon = now + 100 * ms;
        worst = @max(worst, @abs(@as(f64, @floatFromInt(c.ours(there(soon, fast)))) - @as(f64, @floatFromInt(soon))));
    }
    return .{ .worst = worst, .rate = c.rate };
}
test "the drift between two crystals is found and allowed for" {
    const with = try drifted(80e-6, true);
    const without = try drifted(80e-6, false);
    errdefer std.debug.print("worst {d} and {d} ns, rate {d}\n", .{ with.worst, without.worst, with.rate });
    try std.testing.expectApproxEqAbs(80e-6, with.rate, 25e-6);
    try std.testing.expect(with.worst < without.worst);
    try std.testing.expect(with.worst < ms);
}
test "a computer that has slept is right at once, and its drift is not made up" {
    var c = Clock{};
    var random = std.Random.DefaultPrng.init(3);
    const r = random.random();
    var now: u64 = 0;
    // A minute, then its clock stands still for ten seconds, or for a twentieth of one.
    for ([_]u64{ 10_000 * ms, 50 * ms }) |sleep| {
        c = .{};
        now = 0;
        var behind: u64 = 0;
        for (0..8 * 90) |i| {
            now += 125 * ms;
            if (i == 8 * 60) behind = sleep;
            // The quickest answers are from before.
            const out = (if (i < 8 * 60) @as(u64, 100_000) else ms) + r.uintLessThan(u64, ms);
            const back = (if (i < 8 * 60) @as(u64, 100_000) else ms) + r.uintLessThan(u64, ms);
            const theirs = now + out + 60_000 * ms - behind;
            c.add(now, theirs, theirs, now + out + back);
            if (i == 8 * 60 + 5) try std.testing.expect(c.ready());
            if (i < 8 * 30 or i >= 8 * 60 and i < 8 * 60 + 5) continue;
            errdefer std.debug.print("answer {d}: rate {d}\n", .{ i, c.rate });
            const off = @as(f64, @floatFromInt(c.ours(now + 60_000 * ms - behind))) - @as(f64, @floatFromInt(now));
            try std.testing.expect(@abs(off) < 2 * ms);
            try std.testing.expect(@abs(c.rate) < 60e-6);
        }
    }
}
