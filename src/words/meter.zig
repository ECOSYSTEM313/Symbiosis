//! The beat of a line of verse: which foot it walks on, how many of them it has, and how
//! well it keeps to them.
const std = @import("std");

pub const Foot = enum {
    iamb,
    trochee,
    anapest,
    dactyl,
    amphibrach,
    pub fn beats(f: Foot) []const u1 {
        return switch (f) {
            .iamb => &.{ 0, 1 },
            .trochee => &.{ 1, 0 },
            .anapest => &.{ 0, 0, 1 },
            .dactyl => &.{ 1, 0, 0 },
            .amphibrach => &.{ 0, 1, 0 },
        };
    }
    pub fn adjective(f: Foot) []const u8 {
        return switch (f) {
            .iamb => "iambic",
            .trochee => "trochaic",
            .anapest => "anapestic",
            .dactyl => "dactylic",
            .amphibrach => "amphibrachic",
        };
    }
    /// How it goes, for somebody who has not learned the names.
    pub fn tune(f: Foot) []const u8 {
        return switch (f) {
            .iamb => "da DUM",
            .trochee => "DUM da",
            .anapest => "da da DUM",
            .dactyl => "DUM da da",
            .amphibrach => "da DUM da",
        };
    }
};
pub const lengths = [_][]const u8{ "", "monometer", "dimeter", "trimeter", "tetrameter", "pentameter", "hexameter", "heptameter", "octameter" };
const most = 64;
/// How well a line goes on this foot, from 0 to 1. `weights` say how much each syllable
/// wants to be strong, from 0 to 1, with 0.5 for one that does not mind. A line can have
/// one weak syllable more or less at its beginning, at its end, and now and then within.
pub fn fit(weights: []const f32, foot: Foot) f32 {
    if (weights.len == 0) return 0;
    const p = foot.beats();
    const all = weights[0..@min(weights.len, most)];
    var best: f32 = 1e9;
    for (0..p.len) |first| {
        // What it costs to be at each place of the foot.
        var cost: [3]f32 = @splat(1e9);
        // Beginning within a foot is a little less regular.
        cost[first] = if (first == 0) 0 else 0.25;
        for (all) |w| {
            var next: [3]f32 = @splat(1e9);
            for (0..p.len) |i| {
                const err = @abs(w - @as(f32, @floatFromInt(p[i])));
                const to = (i + 1) % p.len;
                next[to] = @min(next[to], cost[i] + err);
                // A weak one too many.
                if (p[i] == 0) next[i] = @min(next[i], cost[i] + w + 0.9);
                // One is left out.
                const after = (i + 1) % p.len;
                if (p[i] == 0) next[(after + 1) % p.len] = @min(next[(after + 1) % p.len], cost[i] + 0.9 + @abs(w - @as(f32, @floatFromInt(p[after]))));
            }
            cost = next;
        }
        for (cost[0..p.len], 0..) |x, i| best = @min(best, x + @as(f32, if (i == 0) 0 else 0.1));
    }
    return std.math.clamp(1 - best / @as(f32, @floatFromInt(all.len)), 0, 1);
}
pub const Found = struct { foot: Foot, feet: u8, fit: f32 };
/// The foot that suits all of these lines best. Null if none does.
pub fn find(lines: []const []const f32) ?Found {
    var best: ?Found = null;
    var many: f32 = 0;
    var feet: f32 = 0;
    for (std.enums.values(Foot)) |f| {
        var sum: f32 = 0;
        many = 0;
        feet = 0;
        var n: f32 = 0;
        for (lines) |l| if (l.len > 1) {
            const x: f32 = @floatFromInt(l.len);
            sum += fit(l, f) * x;
            many += x;
            feet += @round(x / @as(f32, @floatFromInt(f.beats().len)));
            n += 1;
        };
        if (many == 0) return null;
        // Feet of three are rarer, and fit nearly anything.
        const how = sum / many - @as(f32, if (f.beats().len == 3) 0.05 else 0);
        if (best == null or how > best.?.fit) best = .{ .foot = f, .feet = @intFromFloat(@min(20, @round(feet / n))), .fit = how };
    }
    return if (best.?.fit < 0.62) null else best;
}

const expect = std.testing.expect;
test "the usual feet are told apart" {
    const a = [_]f32{ 0, 1, 0, 1, 0, 1, 0, 1, 0, 1 };
    const b = [_]f32{ 1, 0, 1, 0, 1, 0, 1 };
    const c = [_]f32{ 0, 0, 1, 0, 0, 1, 0, 0, 1 };
    const d = [_]f32{ 1, 0, 0, 1, 0, 0, 1, 0, 0 };
    try expect(find(&.{ &a, &a }).?.foot == .iamb and find(&.{&a}).?.feet == 5);
    try expect(find(&.{&b}).?.foot == .trochee);
    try expect(find(&.{&c}).?.foot == .anapest and find(&.{&d}).?.foot == .dactyl);
    try expect(find(&.{}) == null and fit(&.{}, .iamb) == 0);
    // Anything at all stays within its bounds.
    var random = std.Random.DefaultPrng.init(3);
    for (0..500) |_| {
        var w: [70]f32 = undefined;
        const n = random.random().uintAtMost(usize, 70);
        for (w[0..n]) |*x| x.* = random.random().float(f32);
        for (std.enums.values(Foot)) |f| {
            const x = fit(w[0..n], f);
            try expect(x >= 0 and x <= 1);
        }
    }
}
