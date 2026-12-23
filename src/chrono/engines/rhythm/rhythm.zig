const std = @import("std");
pub const ppq: u64 = 960;
pub const max_steps: usize = 256;
pub const max_absolute_step: u64 = 1_000_000_000;
pub const Category = enum { dance, rudiment, world, jazz, funk, rock, electronic, broken, odd, euclidean };
pub const Voice = enum { pulse, kick, snare, clap, hat_closed, hat_open, hat_pedal, ride, crash, tom, rim, claves, bell, shaker, conga, perc };
pub const Hand = enum { none, right, left };
pub const Step = struct {
    hit: bool = false,
    velocity: u7 = 100,
    gate: u8 = 75,
    probability: u8 = 100,
    ratchets: u8 = 1,
    micro_ticks: i16 = 0,
    grace: u8 = 0, // 1 flam, 2 drag; approximate timed grace attacks
    hand: Hand = .none,
};
pub const Grid = struct {
    beats: u8 = 4,
    denominator: u8 = 4,
    subdivisions: u8 = 4, // per denominator unit
    swing: u8 = 50,
};
pub const Pattern = struct {
    id: []const u8,
    name: []const u8,
    category: Category,
    grid: Grid,
    voice: Voice,
    steps: []const Step,
    description: []const u8 = "",
};
pub const GroovePoint = struct { ticks: i16 = 0, velocity: i8 = 0 };
pub const Config = struct {
    seed: u64 = 1,
    lane_id: u16 = 0,
    rotation: i16 = 0,
    swing_override: ?u8 = null,
    groove: []const GroovePoint = &.{},
    human_ticks: u8 = 0,
    human_velocity: u8 = 0,
    ratchet_decay: u7 = 0,
    grace_ticks: u8 = 24,
};
pub const Trigger = struct {
    on_tick: u64,
    off_tick: u64,
    velocity: u7,
    voice: Voice,
    lane_id: u16,
    absolute_step: u64,
    ratchet_index: u8,
    hand: Hand,
    grace: bool,
};
pub const Error = error{ InvalidGrid, InvalidPattern, InvalidStep, InvalidRange, BufferTooSmall, InvalidEuclidean, LengthMismatch, Overflow };

pub fn validateGrid(g: Grid) Error!void {
    if (g.beats == 0 or g.subdivisions == 0 or g.subdivisions > 32 or g.swing < 50 or g.swing > 75) return error.InvalidGrid;
    switch (g.denominator) {
        1, 2, 4, 8, 16 => {},
        else => return error.InvalidGrid,
    }
    if (g.swing != 50 and g.subdivisions % 2 != 0) return error.InvalidGrid;
}
pub fn validate(p: Pattern) Error!void {
    try validateGrid(p.grid);
    if (p.steps.len == 0 or p.steps.len > max_steps) return error.InvalidPattern;
    for (p.steps) |s| {
        if (s.hit and (s.velocity == 0 or s.gate == 0 or s.gate > 100 or s.probability > 100 or s.ratchets == 0 or s.ratchets > 8 or s.grace > 2)) return error.InvalidStep;
    }
}
// Validated grids and absolute steps <= max_absolute_step+1. Integer rounding is
// relative to absolute origin; no cumulative error with tuplets or odd cycles.
pub fn tickAt(g: Grid, k: u64) u64 {
    const beat = ppq * 4 / @as(u64, g.denominator);
    const sub: u64 = g.subdivisions;
    if (g.swing == 50 or k % 2 == 0) return k * beat / sub;
    const start = (k - 1) * beat / sub;
    const end = (k + 1) * beat / sub;
    return start + (end - start) * @as(u64, g.swing) / 100;
}
pub fn barTicks(g: Grid) u64 {
    return ppq * 4 / @as(u64, g.denominator) * @as(u64, g.beats);
}

pub fn mix(v: u64) u64 {
    var x = v +% 0x9e3779b97f4a7c15;
    x = (x ^ (x >> 30)) *% 0xbf58476d1ce4e5b9;
    x = (x ^ (x >> 27)) *% 0x94d049bb133111eb;
    return x ^ (x >> 31);
}
pub fn randomKey(seed: u64, lane: u16, k: u64, stream: u64) u64 {
    return mix(seed ^ mix(@as(u64, lane) +% 0xa0761d6478bd642f) ^ mix(k +% 0xe7037ed1a0b428db) ^ mix(stream +% 0xd1b54a32d192ed03));
}
fn jitter(key: u64, amount: u8) i64 {
    const a: i64 = amount;
    return @as(i64, @intCast(key % (@as(u64, amount) * 2 + 1))) - a;
}
fn boundVelocity(v: i64) u7 {
    return @intCast(std.math.clamp(v, 1, 127));
}
fn handOther(h: Hand) Hand {
    return switch (h) {
        .none => .none,
        .left => .right,
        .right => .left,
    };
}
fn less(_: void, a: Trigger, b: Trigger) bool {
    if (a.on_tick != b.on_tick) return a.on_tick < b.on_tick;
    if (a.lane_id != b.lane_id) return a.lane_id < b.lane_id;
    if (a.absolute_step != b.absolute_step) return a.absolute_step < b.absolute_step;
    if (a.grace != b.grace) return a.grace;
    return a.ratchet_index < b.ratchet_index;
}
pub fn sortTriggers(events: []Trigger) void {
    std.mem.sort(Trigger, events, {}, less);
}

// Euclidean mechanical-word construction, equivalent to an evenly distributed
// pulse pattern up to orientation. Positive rotation moves attacks later.
pub fn euclidean(out: []Step, pulses: usize, rotation: i16) Error!void {
    const n = out.len;
    if (n == 0 or n > max_steps or pulses > n) return error.InvalidEuclidean;
    for (0..n) |i| {
        const source: usize = @intCast(@mod(@as(i32, @intCast(i)) - @as(i32, rotation), @as(i32, @intCast(n))));
        out[i] = .{ .hit = (source * pulses) % n < pulses };
    }
}
pub fn rotate(src: []const Step, dst: []Step, amount: i16) Error!void {
    if (src.len != dst.len or src.len == 0 or src.len > max_steps) return error.LengthMismatch;
    // caller-provided arrays may alias; snapshot bounded stack storage
    var copy: [max_steps]Step = undefined;
    @memcpy(copy[0..src.len], src);
    for (dst, 0..) |*s, i| s.* = copy[@intCast(@mod(@as(i32, @intCast(i)) - @as(i32, amount), @as(i32, @intCast(src.len))))];
}
pub fn reverse(steps: []Step) void {
    std.mem.reverse(Step, steps);
}
pub fn complement(steps: []Step) void {
    for (steps) |*s| {
        s.* = .{ .hit = !s.hit };
    }
}
pub fn mask(steps: []Step, gate_mask: []const bool) Error!void {
    if (gate_mask.len == 0) return error.LengthMismatch;
    for (steps, 0..) |*s, i| s.hit = s.hit and gate_mask[i % gate_mask.len];
}
pub fn accentEvery(steps: []Step, period: usize, velocity: u7) Error!void {
    if (period == 0 or velocity == 0) return error.InvalidStep;
    var hits: usize = 0;
    for (steps) |*s| {
        if (s.hit) {
            if (hits % period == 0) s.velocity = velocity;
            hits += 1;
        }
    }
}
pub fn gcd(a: u64, b: u64) u64 {
    var x = a;
    var y = b;
    while (y != 0) {
        const q = x % y;
        x = y;
        y = q;
    }
    return x;
}
pub fn lcm(a: u64, b: u64) Error!u64 {
    if (a == 0 or b == 0) return 0;
    const r = @mulWithOverflow(a / gcd(a, b), b);
    if (r[1] != 0) return error.Overflow;
    return r[0];
}

/// Scheduler preparation, not host callback. Render a range of ABSOLUTE grid
/// steps; use one persistent absolute step clock per lane. Output capacity must
/// cover worst-case attacks + graces for this range. A trigger can precede the
/// nominal range if microtiming/grace calls for it; collect with lookahead.
/// Slide/gate note pairing, choke groups and sample-accurate dispatch are host work.
pub fn render(p: Pattern, c: Config, start_step: u64, count: usize, out: []Trigger) Error![]Trigger {
    try validate(p);
    var g = p.grid;
    if (c.swing_override) |s| g.swing = s;
    try validateGrid(g);
    if (count > max_steps or start_step > max_absolute_step or @as(u64, @intCast(count)) > max_absolute_step - start_step or c.grace_ticks == 0 or c.groove.len > max_steps) return error.InvalidRange;
    const n: i64 = @intCast(p.steps.len);
    var needed: usize = 0;
    for (0..count) |i| {
        const k = start_step + @as(u64, @intCast(i));
        const s = p.steps[@intCast(@mod(@as(i64, @intCast(k)) - @as(i64, c.rotation), n))];
        if (s.hit) needed += @as(usize, s.ratchets) + @as(usize, s.grace);
    }
    if (out.len < needed) return error.BufferTooSmall;
    var used: usize = 0;
    for (0..count) |i| {
        const k = start_step + @as(u64, @intCast(i));
        const s = p.steps[@intCast(@mod(@as(i64, @intCast(k)) - @as(i64, c.rotation), n))];
        if (!s.hit or randomKey(c.seed, c.lane_id, k, 0) % 100 >= s.probability) continue;
        const nominal = tickAt(g, k);
        const duration = tickAt(g, k + 1) - nominal;
        const groove: GroovePoint = if (c.groove.len == 0) .{} else c.groove[@intCast(k % @as(u64, @intCast(c.groove.len)))];
        const shift_limit: i64 = @intCast(duration / 4);
        const shift = std.math.clamp(@as(i64, s.micro_ticks) + @as(i64, groove.ticks) + jitter(randomKey(c.seed, c.lane_id, k, 1), c.human_ticks), -shift_limit, shift_limit);
        const onset: u64 = @intCast(@max(0, @as(i64, @intCast(nominal)) + shift));
        const vel = boundVelocity(@as(i64, s.velocity) + @as(i64, groove.velocity) + jitter(randomKey(c.seed, c.lane_id, k, 2), c.human_velocity));
        // Grace attacks precede shifted main onset; omit if before song origin.
        for (0..@as(usize, s.grace)) |j| {
            const delta = @as(u64, @intCast(@as(usize, s.grace) - j)) * @as(u64, c.grace_ticks);
            if (delta > onset) continue;
            const t = onset - delta;
            out[used] = .{ .on_tick = t, .off_tick = t + @max(1, @as(u64, c.grace_ticks) / 2), .velocity = boundVelocity(@divTrunc(@as(i64, vel), 2)), .voice = p.voice, .lane_id = c.lane_id, .absolute_step = k, .ratchet_index = @intCast(j), .hand = handOther(s.hand), .grace = true };
            used += 1;
        }
        // Ratchet count cannot exceed representable distinct integer ticks.
        const r: u64 = @min(@as(u64, s.ratchets), duration);
        for (0..@as(usize, @intCast(r))) |j| {
            const a = @as(u64, @intCast(j)) * duration / r;
            const b = @as(u64, @intCast(j + 1)) * duration / r;
            const t = onset + a;
            out[used] = .{ .on_tick = t, .off_tick = t + @max(1, (b - a) * @as(u64, s.gate) / 100), .velocity = boundVelocity(@as(i64, vel) - @as(i64, @intCast(j)) * @as(i64, c.ratchet_decay)), .voice = p.voice, .lane_id = c.lane_id, .absolute_step = k, .ratchet_index = @intCast(j), .hand = s.hand, .grace = false };
            used += 1;
        }
    }
    sortTriggers(out[0..used]);
    return out[0..used];
}

pub const Groove = struct { id: []const u8, points: []const GroovePoint, description: []const u8 };
pub const grooves = [_]Groove{
    .{ .id = "straight", .points = &.{.{}}, .description = "No offsets" },
    .{ .id = "laid_back", .points = &.{ .{}, .{ .ticks = 9, .velocity = -9 }, .{ .ticks = 16, .velocity = -3 }, .{ .ticks = 8, .velocity = -8 } }, .description = "Light delayed inner and offbeat subdivisions" },
    .{ .id = "pushed", .points = &.{ .{}, .{ .ticks = -8, .velocity = -6 }, .{ .ticks = -12, .velocity = 3 }, .{ .ticks = -6, .velocity = -5 } }, .description = "Early subdivisions" },
    .{ .id = "offbeat_lift", .points = &.{ .{ .velocity = -3 }, .{ .velocity = -13 }, .{ .ticks = 7, .velocity = 10 }, .{ .velocity = -13 } }, .description = "Lift offbeats" },
    .{ .id = "tight_machine", .points = &.{ .{ .velocity = 5 }, .{ .velocity = -10 }, .{ .velocity = 0 }, .{ .velocity = -10 } }, .description = "No microtiming, programmed accents" },
    .{ .id = "funk_pocket", .points = &.{ .{ .velocity = 8 }, .{ .ticks = 11, .velocity = -15 }, .{ .ticks = -7, .velocity = 3 }, .{ .ticks = 15, .velocity = -9 } }, .description = "Early/late interleaving" },
    .{ .id = "broken_pocket", .points = &.{ .{}, .{ .ticks = 8, .velocity = -8 }, .{ .ticks = -6 }, .{ .ticks = 13, .velocity = -5 }, .{ .ticks = -3, .velocity = 5 }, .{ .ticks = 9, .velocity = -10 }, .{ .ticks = 4 }, .{ .ticks = -8, .velocity = -9 } }, .description = "Eight-step offsets" },
    .{ .id = "loose_triplet", .points = &.{ .{ .velocity = 5 }, .{ .ticks = 9, .velocity = -8 }, .{ .ticks = -6, .velocity = -3 } }, .description = "Three-step microtiming contour" },
    .{ .id = "accent_332", .points = &.{ .{ .velocity = 8 }, .{ .velocity = -9 }, .{ .velocity = -9 }, .{ .velocity = 8 }, .{ .velocity = -9 }, .{ .velocity = -9 }, .{ .velocity = 8 }, .{ .velocity = -9 } }, .description = "Eight-step additive accents" },
    .{ .id = "ghost_shading", .points = &.{ .{}, .{ .velocity = -24 }, .{ .velocity = -4 }, .{ .velocity = -18 } }, .description = "Soft interior steps" },
    .{ .id = "micro_wave", .points = &.{ .{}, .{ .ticks = 6 }, .{ .ticks = 12 }, .{ .ticks = 6 }, .{}, .{ .ticks = -6 }, .{ .ticks = -12 }, .{ .ticks = -6 } }, .description = "Smooth timing wave" },
    .{ .id = "late_backbeat", .points = &.{ .{}, .{}, .{}, .{}, .{ .ticks = 16, .velocity = 8 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{ .ticks = 16, .velocity = 8 }, .{}, .{}, .{} }, .description = "Delay beat two and four at sixteen-step grid" },
};

// Find first grid boundary >= tick within the supported domain.
fn lowerBound(g: Grid, tick: u64) u64 {
    var lo: u64 = 0;
    var hi: u64 = max_absolute_step;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (tickAt(g, mid) < tick) lo = mid + 1 else hi = mid;
    }
    return lo;
}
pub const max_window_scratch: usize = max_steps * 10;
/// Emits only attacks with on_tick in [start_tick,end_tick). Note-offs can extend
/// past end_tick and must be persisted by host. Early graces and timing shift are
/// recovered by including source steps on both sides. Windows must be small
/// enough to cover <=256 source steps including the guard band.
pub fn renderWindow(p: Pattern, c: Config, start_tick: u64, end_tick: u64, scratch: []Trigger) Error![]Trigger {
    try validate(p);
    var g = p.grid;
    if (c.swing_override) |s| g.swing = s;
    try validateGrid(g);
    if (start_tick >= end_tick or end_tick > tickAt(g, max_absolute_step) -| 1600) return error.InvalidRange;
    // Largest possible cell 3840 ticks; +-25% shift plus up to 510 grace ticks.
    // Ratchets can occur anywhere inside the preceding cell.
    const beat = ppq * 4 / @as(u64, g.denominator);
    const max_cell = (2 * beat + @as(u64, g.subdivisions) - 1) / @as(u64, g.subdivisions);
    const guard = max_cell + max_cell / 4 + 2 * @as(u64, c.grace_ticks) + 2;
    const from = lowerBound(g, start_tick -| guard);
    const to = lowerBound(g, end_tick + guard);
    if (to - from > max_steps) return error.InvalidRange;
    const events = try render(p, c, from, @intCast(to - from), scratch);
    var used: usize = 0;
    for (events) |e| {
        if (e.on_tick >= start_tick and e.on_tick < end_tick) {
            scratch[used] = e;
            used += 1;
        }
    }
    return scratch[0..used];
}

/// Metric modulation helper; old and new pulse lengths are rational quarter
/// notes. Equate their durations and return the new BPM in thousandths.
/// Example: old quarter = new dotted quarter -> new BPM = old BPM * 3/2.
/// This computes a tempo target; it never mutates host transport.
pub fn metricTempoMilli(old_bpm: u32, old_num: u16, old_den: u16, new_num: u16, new_den: u16) Error!u32 {
    if (old_bpm == 0 or old_num == 0 or old_den == 0 or new_num == 0 or new_den == 0) return error.InvalidRange;
    const a = @as(u128, old_bpm) * @as(u128, new_num) * @as(u128, old_den);
    const b = @as(u128, new_den) * @as(u128, old_num);
    const result = (a + b / 2) / b;
    if (result == 0 or result > std.math.maxInt(u32)) return error.Overflow;
    return @intCast(result);
}
