const std = @import("std");
pub const max_slots: usize = 128;
pub const Mask = u12;
pub const Species = enum { first, second, third };
pub const Config = struct {
    species: Species = .first,
    scale_mask: Mask = 0b101010110101, // C major
    above: bool = true,
    low: u7 = 55,
    high: u7 = 84,
    min_distance: u8 = 0,
    max_distance: u8 = 19,
    max_leap: u8 = 7,
    recover_large_leap: bool = true,
    allow_interior_unison: bool = false,
    allow_repeated_notes: bool = false,
    avoid_direct_perfect: bool = true,
    require_open_perfect: bool = true,
    require_final_octave: bool = true,
    require_contrary_step_cadence: bool = true,
    budget: u32 = 500000,
};
pub const Error = error{ InvalidConfig, InvalidCantus, BufferTooSmall, NoSolution, SearchBudgetExceeded };
pub const Result = struct { notes: []const u7, cost: u32, visited: u32, optimal: bool };
pub fn ratio(s: Species) usize {
    return switch (s) {
        .first => 1,
        .second => 2,
        .third => 4,
    };
}
pub fn noteCount(cantus_len: usize, s: Species) Error!usize {
    if (cantus_len < 2 or cantus_len > max_slots) return error.InvalidCantus;
    const n = (cantus_len - 1) * ratio(s) + 1;
    if (n > max_slots) return error.InvalidCantus;
    return n;
}
pub fn pitchBit(p: u7) Mask {
    return @as(Mask, 1) << @as(u4, @intCast(p % 12));
}
pub fn distance(a: u7, b: u7) u8 {
    return if (a > b) @as(u8, a) - b else @as(u8, b) - a;
}
fn interval(a: u7, b: u7) u8 {
    return distance(a, b) % 12;
}
pub fn consonant(a: u7, b: u7) bool {
    return switch (interval(a, b)) {
        0, 3, 4, 7, 8, 9 => true,
        else => false,
    };
}
fn perfect(a: u7, b: u7) bool {
    return switch (interval(a, b)) {
        0, 7 => true,
        else => false,
    };
}
fn motion(a: u7, b: u7) i8 {
    return if (b > a) 1 else if (b < a) -1 else 0;
}
fn step(a: u7, b: u7) bool {
    const d = distance(a, b);
    return d >= 1 and d <= 2;
}
fn cantusAt(cf: []const u7, idx: usize, r: usize) u7 {
    return cf[idx / r];
}
fn validateConfig(cf: []const u7, c: Config) Error!usize {
    const n = try noteCount(cf.len, c.species);
    if (c.low > c.high or c.scale_mask == 0 or c.min_distance > c.max_distance or c.max_leap == 0 or c.budget == 0) return error.InvalidConfig;
    for (cf) |p| {
        if (c.scale_mask & pitchBit(p) == 0) return error.InvalidCantus;
    }
    return n;
}
fn pairOk(old_voice: u7, new_voice: u7, old_cf: u7, new_cf: u7, c: Config) bool {
    const a = motion(old_voice, new_voice);
    const b = motion(old_cf, new_cf);
    if (a != 0 and a == b and perfect(new_voice, new_cf)) {
        if (interval(old_voice, old_cf) == interval(new_voice, new_cf)) return false;
        if (c.avoid_direct_perfect and (if (c.above) distance(old_voice, new_voice) else distance(old_cf, new_cf)) > 2) return false;
    }
    return true;
}
/// Prefix test. Weak dissonance is accepted provisionally only if approached
/// by step from consonance; following step must resolve by passing or neighbor.
fn accepts(cf: []const u7, prefix: []const u7, p: u7, c: Config, n: usize) bool {
    const i = prefix.len;
    const r = ratio(c.species);
    const q = cantusAt(cf, i, r);
    const d = distance(p, q);
    if (p < c.low or p > c.high or c.scale_mask & pitchBit(p) == 0 or d < c.min_distance or d > c.max_distance) return false;
    if ((c.above and p < q) or (!c.above and p > q)) return false;
    if (i > 0 and i + 1 < n and d == 0 and !c.allow_interior_unison) return false;
    if (i == 0 and c.require_open_perfect and !perfect(p, q)) return false;
    const strong = i % r == 0;
    if (strong and !consonant(p, q)) return false;
    if (i + 1 == n and c.require_final_octave and d % 12 != 0) return false;
    if (i > 0) {
        const prev = prefix[i - 1];
        const prev_cf = cantusAt(cf, i - 1, r);
        if (distance(prev, p) > c.max_leap or (!c.allow_repeated_notes and prev == p)) return false;
        if (!pairOk(prev, p, prev_cf, q, c)) return false;
        if (!consonant(p, q) and (!step(prev, p) or !consonant(prev, prev_cf))) return false;
        if (!consonant(prev, prev_cf)) {
            if (i < 2 or !step(prev, p) or !consonant(p, q)) return false;
            const before = prefix[i - 2];
            if (p != before and motion(before, prev) != motion(prev, p)) return false;
        }
        if (i > 1 and c.recover_large_leap and distance(prefix[i - 2], prev) > 4) {
            if (!step(prev, p) or motion(prefix[i - 2], prev) == motion(prev, p)) return false;
        }
        if (strong and i >= r and !pairOk(prefix[i - r], p, cantusAt(cf, i - r, r), q, c)) return false;
        if (i + 1 == n and c.require_contrary_step_cadence) {
            const prior_cf = cf[cf.len - 2];
            if (!step(prev, p) or !step(prior_cf, q) or motion(prev, p) == motion(prior_cf, q)) return false;
        }
    }
    return true;
}
pub fn isValid(cf: []const u7, notes: []const u7, c: Config) bool {
    const n = validateConfig(cf, c) catch return false;
    if (notes.len != n) return false;
    for (notes, 0..) |p, i| {
        if (!accepts(cf, notes[0..i], p, c, n)) return false;
    }
    return true;
}
fn transitionCost(cf: []const u7, prefix: []const u7, p: u7, c: Config) u32 {
    if (prefix.len == 0) return distance(p, @intCast((@as(u16, c.low) + c.high) / 2));
    const i = prefix.len;
    const prev = prefix[i - 1];
    const q = cantusAt(cf, i, ratio(c.species));
    const prev_cf = cantusAt(cf, i - 1, ratio(c.species));
    const d: u32 = distance(prev, p);
    return d + 3 * (d -| 3) + @as(u32, if (p == prev) 4 else 0) + @as(u32, if (motion(prev, p) != 0 and motion(prev, p) == motion(prev_cf, q)) 2 else 0) + @as(u32, if (perfect(p, q) and i % ratio(c.species) == 0) 1 else 0);
}
const Search = struct {
    cf: []const u7,
    c: Config,
    n: usize,
    work: [max_slots]u7 = undefined,
    best: [max_slots]u7 = undefined,
    visited: u32 = 0,
    best_cost: u32 = std.math.maxInt(u32),
    found: bool = false,
    exhausted: bool = false,
    fn visit(self: *Search, i: usize, cost: u32) void {
        if (self.visited >= self.c.budget) {
            self.exhausted = true;
            return;
        }
        self.visited += 1;
        if (cost >= self.best_cost) return;
        if (i == self.n) {
            self.best = self.work;
            self.best_cost = cost;
            self.found = true;
            return;
        }
        // Stable cost-first ordering to get a feasible result early. Stack-only.
        var choices: [128]u7 = undefined;
        var costs: [128]u32 = undefined;
        var count: usize = 0;
        var x: u16 = self.c.low;
        while (x <= self.c.high) : (x += 1) {
            const p: u7 = @intCast(x);
            if (!accepts(self.cf, self.work[0..i], p, self.c, self.n)) continue;
            const v = transitionCost(self.cf, self.work[0..i], p, self.c);
            var j = count;
            while (j > 0 and costs[j - 1] > v) : (j -= 1) {
                choices[j] = choices[j - 1];
                costs[j] = costs[j - 1];
            }
            choices[j] = p;
            costs[j] = v;
            count += 1;
        }
        for (0..count) |j| {
            if (self.exhausted) return;
            self.work[i] = choices[j];
            self.visit(i + 1, cost + costs[j]);
        }
    }
};
pub fn solve(cf: []const u7, c: Config, out: []u7) Error!Result {
    const n = try validateConfig(cf, c);
    if (out.len < n) return error.BufferTooSmall;
    var search: Search = .{ .cf = cf, .c = c, .n = n };
    search.visit(0, 0);
    if (!search.found) return if (search.exhausted) error.SearchBudgetExceeded else error.NoSolution;
    @memcpy(out[0..n], search.best[0..n]);
    return .{ .notes = out[0..n], .cost = search.best_cost, .visited = search.visited, .optimal = !search.exhausted };
}
/// Local fourth-species suspension predicate: prepared consonance, held note
/// across the cantus change, strong dissonance, downward step to consonance.
/// It does not validate an entire fourth-species phrase.
pub fn suspensionOk(prepared_cf: u7, strong_cf: u7, prepared: u7, held: u7, resolved: u7, above: bool) bool {
    if (prepared != held or resolved >= held or !step(held, resolved)) return false;
    if (above and (held < prepared_cf or held < strong_cf or resolved < strong_cf)) return false;
    if (!above and (held > prepared_cf or held > strong_cf or resolved > strong_cf)) return false;
    return consonant(prepared, prepared_cf) and !consonant(held, strong_cf) and consonant(resolved, strong_cf);
}
