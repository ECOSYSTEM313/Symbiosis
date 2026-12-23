const std = @import("std");
pub const ppq: u32 = 960;
pub const max_tones: usize = 8;
pub const max_voices: usize = 8;
pub const Pc = u4; // 0..11 valid
pub const Mask = u12;
pub const Category = enum { classical, jazz, modal, pop, electronic, chromatic, modulation };
pub const Family = enum { dyad, triad, suspended, added, seventh, altered, extended, synthetic, shell };
pub const Error = error{ InvalidScale, InvalidFormula, InvalidPitch, InvalidStack, InvalidProgression, BufferTooSmall, OutsideScale, InvalidVoicing, NoVoicing, SearchBudgetExceeded, NotTriad, InvalidTimeline };
pub const Scale = struct { id: []const u8, name: []const u8, intervals: []const u8 };
pub const Formula = struct { id: []const u8, symbol: []const u8, intervals: []const u8, family: Family };
pub const Key = struct { tonic: Pc, scale: Scale };
pub const RootMode = enum { degree, dominant_of, leading_of };
pub const Policy = enum { allow_chromatic, strict_scale };

pub fn pc(n: i32) Pc {
    return @intCast(@mod(n, 12));
}
pub fn bit(p: Pc) Mask {
    return @as(Mask, 1) << p;
}
pub fn count(m: Mask) usize {
    return @popCount(m);
}
pub fn validateScale(s: Scale) Error!void {
    if (s.intervals.len == 0 or s.intervals.len > 12 or s.intervals[0] != 0) return error.InvalidScale;
    for (s.intervals, 0..) |v, i| {
        if (v >= 12 or (i != 0 and v <= s.intervals[i - 1])) return error.InvalidScale;
    }
}
pub fn validateFormula(f: Formula) Error!void {
    if (f.intervals.len == 0 or f.intervals.len > max_tones) return error.InvalidFormula;
    for (f.intervals, 0..) |v, i| {
        if (v > 48 or (i != 0 and v <= f.intervals[i - 1])) return error.InvalidFormula;
    }
}
pub fn validateKey(k: Key) Error!void {
    if (k.tonic >= 12) return error.InvalidPitch;
    try validateScale(k.scale);
}
pub fn degreePitch(k: Key, d: i32) i32 {
    // Caller validates key; degree is 0-indexed and signed.
    const len: i32 = @intCast(k.scale.intervals.len);
    return @as(i32, k.tonic) + @as(i32, k.scale.intervals[@intCast(@mod(d, len))]) + 12 * @divFloor(d, len);
}
pub fn scaleMask(k: Key) Mask {
    var m: Mask = 0;
    for (k.scale.intervals) |v| m |= bit(pc(@as(i32, k.tonic) + @as(i32, v)));
    return m;
}
pub const Chord = struct {
    root: Pc,
    intervals: [max_tones]u8 = @splat(0),
    len: u8 = 0,
    mask: Mask = 0,
    bass_pc: ?Pc = null, // can be a nonchord pedal pitch
    pub fn tones(self: *const Chord) []const u8 {
        return self.intervals[0..self.len];
    }
};
pub fn fromFormula(root: Pc, f: Formula, bass_offset: ?i8) Error!Chord {
    if (root >= 12) return error.InvalidPitch;
    try validateFormula(f);
    var c: Chord = .{ .root = root, .len = @intCast(f.intervals.len) };
    @memcpy(c.intervals[0..f.intervals.len], f.intervals);
    for (f.intervals) |v| c.mask |= bit(pc(@as(i32, root) + @as(i32, v)));
    if (bass_offset) |v| c.bass_pc = pc(@as(i32, root) + @as(i32, v));
    return c;
}
pub fn stack(k: Key, root_degree: i32, tone_count: u8, stride: u8) Error!Chord {
    try validateKey(k);
    if (tone_count == 0 or tone_count > max_tones or stride == 0 or stride > 12 or root_degree < -4096 or root_degree > 4096) return error.InvalidStack;
    const base = degreePitch(k, root_degree);
    var c: Chord = .{ .root = pc(base), .len = tone_count };
    for (0..tone_count) |i| {
        const delta = degreePitch(k, root_degree + @as(i32, @intCast(i)) * @as(i32, stride)) - base;
        if (delta < 0 or delta > 255) return error.InvalidStack;
        const b = bit(pc(base + delta));
        if (c.mask & b != 0) return error.InvalidStack; // refuse wrapped duplicate pitches
        c.mask |= b;
        c.intervals[i] = @intCast(delta);
    }
    return c;
}
pub const HarmonyStep = struct {
    degree: i8,
    accidental: i8 = 0,
    root_mode: RootMode = .degree,
    formula: ?Formula = null,
    stack_count: u8 = 3,
    stack_stride: u8 = 2,
    duration_ticks: u32 = ppq * 4,
    bass_offset: ?i8 = null,
    key_delta: i8 = 0, // relative to initial tonic, NOT cumulative
    scale_override: ?Scale = null,
};
pub const Progression = struct { id: []const u8, name: []const u8, category: Category, scale: Scale, steps: []const HarmonyStep, description: []const u8 = "" };
pub const HarmonicEvent = struct { start_tick: u64, end_tick: u64, key: Key, chord: Chord };
pub fn resolve(base: Key, s: HarmonyStep, policy: Policy) Error!HarmonicEvent {
    try validateKey(base);
    const k: Key = .{ .tonic = pc(@as(i32, base.tonic) + @as(i32, s.key_delta)), .scale = s.scale_override orelse base.scale };
    try validateKey(k);
    if (s.duration_ticks == 0) return error.InvalidTimeline;
    const target = degreePitch(k, s.degree) + @as(i32, s.accidental);
    const root = pc(target + @as(i32, switch (s.root_mode) {
        .degree => 0,
        .dominant_of => 7,
        .leading_of => -1,
    }));
    var c: Chord = undefined;
    if (s.formula) |f| {
        c = try fromFormula(root, f, s.bass_offset);
    } else {
        if (s.accidental != 0 or s.root_mode != .degree) return error.InvalidProgression;
        c = try stack(k, s.degree, s.stack_count, s.stack_stride);
        if (s.bass_offset) |v| c.bass_pc = pc(@as(i32, c.root) + @as(i32, v));
    }
    var all = c.mask;
    if (c.bass_pc) |b| all |= bit(b);
    if (policy == .strict_scale and all & ~scaleMask(k) != 0) return error.OutsideScale;
    return .{ .start_tick = 0, .end_tick = s.duration_ticks, .key = k, .chord = c };
}
pub fn renderProgression(p: Progression, tonic: Pc, policy: Policy, out: []HarmonicEvent) Error![]HarmonicEvent {
    if (p.steps.len == 0 or p.steps.len > 256) return error.InvalidProgression;
    if (out.len < p.steps.len) return error.BufferTooSmall;
    var t: u64 = 0;
    for (p.steps, 0..) |s, i| {
        var ev = try resolve(.{ .tonic = tonic, .scale = p.scale }, s, policy);
        ev.start_tick = t;
        t += s.duration_ticks;
        ev.end_tick = t;
        out[i] = ev;
    }
    return out[0..p.steps.len];
}
// Binary search harmonic timeline. Caller uses output of renderProgression.
pub fn eventAt(events: []const HarmonicEvent, tick: u64) ?*const HarmonicEvent {
    var lo: usize = 0;
    var hi = events.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (events[mid].end_tick <= tick) lo = mid + 1 else hi = mid;
    }
    if (lo == events.len or tick < events[lo].start_tick) return null;
    return &events[lo];
}
pub fn transpose(m: Mask, semitones: i32) Mask {
    var result: Mask = 0;
    for (0..12) |p| {
        if (m & bit(@intCast(p)) != 0) result |= bit(pc(@as(i32, @intCast(p)) + pc(semitones)));
    }
    return result;
}
// Reflection is I(p)=axis_sum-p mod 12. For D-axis reflection use axis_sum=4.
// Odd axis_sum supports axes halfway between pitch classes.
pub fn reflect(m: Mask, axis_sum: i32) Mask {
    var result: Mask = 0;
    for (0..12) |p| {
        if (m & bit(@intCast(p)) != 0) result |= bit(pc(@as(i32, pc(axis_sum)) - @as(i32, @intCast(p))));
    }
    return result;
}
pub const Match = struct { root: Pc, formula: Formula };
pub fn identify(m: Mask, formulas: []const Formula, out: []Match) Error![]Match {
    var used: usize = 0;
    for (0..12) |i| {
        for (formulas) |f| {
            const c = try fromFormula(@intCast(i), f, null);
            if (c.mask != m) continue;
            if (used == out.len) return error.BufferTooSmall;
            out[used] = .{ .root = @intCast(i), .formula = f };
            used += 1;
        }
    }
    return out[0..used]; // pitch-class duplicates and enharmonic aliases are intentional
}
pub const TriadQuality = enum { major, minor };
pub const Triad = struct { root: Pc, quality: TriadQuality };
pub const Transform = enum { P, L, R };
pub fn triadMask(t: Triad) Mask {
    const r: i32 = t.root;
    return bit(t.root) | bit(pc(r + @as(i32, if (t.quality == .major) 4 else 3))) | bit(pc(r + 7));
}
pub fn transform(t: Triad, op: Transform) Triad {
    const major = t.quality == .major;
    const delta: i32 = switch (op) {
        .P => 0,
        .L => if (major) 4 else -4,
        .R => if (major) -3 else 3,
    };
    return .{ .root = pc(@as(i32, t.root) + delta), .quality = if (major) .minor else .major };
}
fn triadIndex(t: Triad) usize {
    return @as(usize, t.root) * 2 + @backingInt(t.quality);
}
fn indexTriad(i: usize) Triad {
    return .{ .root = @intCast(i / 2), .quality = @fromBackingInt(@intCast(i % 2)) };
}
// Shortest P/L/R path in the 24-triad graph, with fixed tie-break order P,L,R.
pub fn shortestPath(from: Triad, to: Triad, out: []Transform) Error![]Transform {
    if (from.root >= 12 or to.root >= 12) return error.InvalidPitch;
    const a = triadIndex(from);
    const b = triadIndex(to);
    var prev: [24]?usize = @splat(null);
    var via: [24]Transform = undefined;
    var queue: [24]usize = undefined;
    var head: usize = 0;
    var tail: usize = 1;
    queue[0] = a;
    prev[a] = a;
    while (head < tail and prev[b] == null) {
        const cur = queue[head];
        head += 1;
        for ([_]Transform{ .P, .L, .R }) |op| {
            const next = triadIndex(transform(indexTriad(cur), op));
            if (prev[next] != null) continue;
            prev[next] = cur;
            via[next] = op;
            queue[tail] = next;
            tail += 1;
        }
    }
    if (prev[b] == null) return error.NotTriad;
    var tmp: [24]Transform = undefined;
    var n: usize = 0;
    var pos = b;
    while (pos != a) {
        tmp[n] = via[pos];
        n += 1;
        pos = prev[pos].?;
    }
    if (out.len < n) return error.BufferTooSmall;
    for (0..n) |i| out[i] = tmp[n - 1 - i];
    return out[0..n];
}
// Deterministic functional phrase; designed for heptatonic modes. Cadential
// function/quality remains mode-dependent. Use explicit formulas for a tonal V7.
fn mix(v: u64) u64 {
    var x = v +% 0x9e3779b97f4a7c15;
    x = (x ^ (x >> 30)) *% 0xbf58476d1ce4e5b9;
    x = (x ^ (x >> 27)) *% 0x94d049bb133111eb;
    return x ^ (x >> 31);
}
pub fn generateFunctional(out: []HarmonyStep, seed: u64, tone_count: u8) Error!void {
    if (out.len < 3 or out.len > 32 or tone_count < 3 or tone_count > 7) return error.InvalidProgression;
    var state: u8 = 0;
    for (out, 0..) |*s, i| {
        const pick = mix(seed +% @as(u64, @intCast(i))) % 4;
        const d: i8 = if (i == 0 or i == out.len - 1) 0 else if (i == out.len - 2) 4 else switch (state) {
            0 => if (pick < 2) 5 else if (pick == 2) 3 else 1,
            1 => if (pick < 3) 4 else 3,
            else => if (pick < 3) 0 else 5,
        };
        state = if (d == 0 or d == 5) 0 else if (d == 4) 2 else 1;
        s.* = .{ .degree = d, .stack_count = tone_count, .duration_ticks = ppq * 4 };
    }
}
