const std = @import("std");
const h = @import("harmony.zig");
pub const Config = struct {
    low: u7 = 36,
    high: u7 = 84,
    voices: u8 = 4,
    min_spacing: u8 = 1,
    max_span: u8 = 36,
    required: ?h.Mask = null, // null -> all chord pitch classes
    bass_pc: ?h.Pc = null, // overrides chord slash bass when supplied
    leap_threshold: u8 = 7,
    leap_penalty: u8 = 2,
    budget: u32 = 200000,
};
pub const Voicing = struct {
    notes: [h.max_voices]u7 = @splat(0),
    len: u8 = 0,
    pub fn slice(self: *const Voicing) []const u7 {
        return self.notes[0..self.len];
    }
};
pub const Solution = struct { voicing: Voicing, cost: u32, visited: u32, optimal: bool };
const Search = struct {
    cfg: Config,
    prev: []const u7,
    allowed: h.Mask,
    chord_mask: h.Mask,
    required: h.Mask,
    bass: ?h.Pc,
    work: Voicing,
    best: Voicing,
    best_cost: u32 = std.math.maxInt(u32),
    visited: u32 = 0,
    exhausted: bool = false,
    found: bool = false,
    fn visit(self: *Search, depth: usize, seen: h.Mask, cost: u32) void {
        if (self.visited >= self.cfg.budget) {
            self.exhausted = true;
            return;
        }
        self.visited += 1;
        if (cost >= self.best_cost) return;
        const remaining = @as(usize, self.cfg.voices) - depth;
        if (h.count(self.required & ~seen) > remaining) return;
        if (remaining == 0) {
            if (self.required & ~seen == 0) {
                self.best = self.work;
                self.best_cost = cost;
                self.found = true;
            }
            return;
        }
        const min_pitch: u16 = if (depth == 0) self.cfg.low else @as(u16, self.work.notes[depth - 1]) + @as(u16, self.cfg.min_spacing);
        var max_pitch: u16 = self.cfg.high;
        if (depth > 0) max_pitch = @min(max_pitch, @as(u16, self.work.notes[0]) + @as(u16, self.cfg.max_span));
        const reserve = @as(u16, @intCast(remaining - 1)) * @as(u16, self.cfg.min_spacing);
        if (max_pitch < reserve or min_pitch > max_pitch - reserve) return;
        max_pitch -= reserve;
        var p = min_pitch;
        while (p <= max_pitch) : (p += 1) {
            if (self.exhausted) return;
            const note: u7 = @intCast(p);
            const pitch = h.pc(note);
            const b = h.bit(pitch);
            if (self.allowed & b == 0) continue;
            if (depth == 0 and self.bass != null and pitch != self.bass.?) continue;
            // A nonchord pedal may occur only in the actual bass voice.
            if (depth > 0 and self.chord_mask & b == 0) continue;
            const delta: u32 = if (note > self.prev[depth]) @as(u32, note) - self.prev[depth] else @as(u32, self.prev[depth]) - note;
            const leap = delta -| @as(u32, self.cfg.leap_threshold);
            self.work.notes[depth] = note;
            self.visit(depth + 1, seen | b, cost + delta + leap * @as(u32, self.cfg.leap_penalty));
        }
    }
};
/// Fixed-order voices, strictly ascending pitches, repeats at distinct octaves
/// allowed. Required pitch classes must all be heard. Chord roots without
/// explicit slash bass may occur in any voice. Optimality pertains only to this
/// cost and constraints, and only if search finishes before the node budget.
pub fn lead(chord: h.Chord, previous: []const u7, cfg: Config) h.Error!Solution {
    if (cfg.voices == 0 or cfg.voices > h.max_voices or previous.len != cfg.voices or cfg.low > cfg.high or cfg.min_spacing == 0 or cfg.budget == 0 or chord.mask == 0) return error.InvalidVoicing;
    for (previous, 0..) |n, i| {
        if (i != 0 and n <= previous[i - 1]) return error.InvalidVoicing;
    }
    const bass: ?h.Pc = if (cfg.bass_pc) |b| b else chord.bass_pc;
    if (bass) |b| {
        if (b >= 12) return error.InvalidPitch;
    }
    var allowed = chord.mask;
    if (bass) |b| allowed |= h.bit(b);
    var required = cfg.required orelse chord.mask;
    if (bass) |b| required |= h.bit(b);
    if (required & ~allowed != 0 or h.count(required) > cfg.voices) return error.InvalidVoicing;
    var search: Search = .{ .cfg = cfg, .prev = previous, .allowed = allowed, .chord_mask = chord.mask, .required = required, .bass = bass, .work = .{ .len = cfg.voices }, .best = .{ .len = cfg.voices } };
    search.visit(0, 0, 0);
    if (!search.found) return if (search.exhausted) error.SearchBudgetExceeded else error.NoVoicing;
    return .{ .voicing = search.best, .cost = search.best_cost, .visited = search.visited, .optimal = !search.exhausted };
}
pub const Layout = enum { close, drop2, drop3, drop2_4, spread };
fn sort(v: *Voicing) void {
    std.mem.sort(u7, v.notes[0..v.len], {}, std.sort.asc(u7));
}
/// Ordered explicit MIDI pitches. Drop rules lower selected voices from the top
/// by one octave. Spread raises every other upper voice by one octave.
/// These are voicing transformations, not a no-crossing voice assignment.
pub fn layout(input: []const u7, kind: Layout) h.Error!Voicing {
    if (input.len == 0 or input.len > h.max_voices) return error.InvalidVoicing;
    var v: Voicing = .{ .len = @intCast(input.len) };
    @memcpy(v.notes[0..input.len], input);
    for (input, 0..) |p, i| {
        if (i > 0 and p <= input[i - 1]) return error.InvalidVoicing;
    }
    switch (kind) {
        .close => {}, // retain supplied close-position voicing, no compression
        .drop2, .drop3, .drop2_4 => {
            const n: usize = if (kind == .drop3) 3 else 2;
            if (input.len < n or v.notes[input.len - n] < 12) return error.InvalidVoicing;
            v.notes[input.len - n] -= 12;
            if (kind == .drop2_4) {
                if (input.len < 4 or v.notes[input.len - 4] < 12) return error.InvalidVoicing;
                v.notes[input.len - 4] -= 12;
            }
        },
        .spread => {
            for (1..input.len) |i| {
                if (i % 2 == 1) {
                    if (v.notes[i] > 115) return error.InvalidVoicing;
                    v.notes[i] += 12;
                }
            }
        },
    }
    sort(&v);
    for (v.slice(), 0..) |n, i| {
        if (i != 0 and n == v.notes[i - 1]) return error.InvalidVoicing;
    }
    return v;
}
/// Close-position pitch construction from exact ordered formula intervals,
/// then rotate inversion by moving the lowest tone above the current highest.
/// Returns explicit compound spacing if formula itself is compound.
pub fn fromChord(c: h.Chord, root_midi: u7, inversion: u8) h.Error!Voicing {
    if (c.len == 0 or c.len > h.max_tones or inversion >= c.len or h.pc(root_midi) != c.root) return error.InvalidVoicing;
    var v: Voicing = .{ .len = c.len };
    for (c.tones(), 0..) |x, i| {
        const p = @as(u16, root_midi) + x;
        if (p > 127) return error.InvalidVoicing;
        v.notes[i] = @intCast(p);
    }
    for (0..inversion) |_| {
        var next: u16 = v.notes[0];
        while (next <= v.notes[v.len - 1]) next += 12;
        if (next > 127) return error.InvalidVoicing;
        var j: usize = 0;
        while (j + 1 < v.len) : (j += 1) v.notes[j] = v.notes[j + 1];
        v.notes[v.len - 1] = @intCast(next);
    }
    return v;
}

/// Explicit opt-in for reduced jazz voicings. Selects root (if requested and
/// present), third/suspension, seventh, then highest extension, then remaining
/// pitches by descending interval. Not a general theory of chord omissions.
/// limit counts unique pitch classes, and slash-bass requirements are separate.
pub fn essentialMask(c: h.Chord, limit: u8, include_root: bool) h.Error!h.Mask {
    if (limit == 0 or limit > h.max_voices or c.len == 0 or c.len > h.max_tones) return error.InvalidVoicing;
    var m: h.Mask = 0;
    const root_bit = h.bit(c.root);
    if (include_root and (c.mask & root_bit) != 0) m |= root_bit;
    for ([_]u8{ 3, 4, 5, 2, 10, 11, 9 }) |d| {
        if (h.count(m) >= limit) break;
        // Third and seventh candidates use their literal simple intervals.
        for (c.tones()) |x| {
            if (x == d) {
                const b = h.bit(h.pc(@as(i32, c.root) + x));
                if (b != root_bit) m |= b;
                break;
            }
        }
    }
    var i: usize = c.len;
    while (i > 0 and h.count(m) < limit) {
        i -= 1;
        const b = h.bit(h.pc(@as(i32, c.root) + c.intervals[i]));
        if (include_root or b != root_bit) m |= b;
    }
    if (m == 0) return error.InvalidVoicing;
    return m;
}
/// Greedy per-chord optimum/best-so-far along caller-prepared timeline.
/// Each chord uses previous result as reference. This is not global lookahead.
pub fn voiceTimeline(events: []const h.HarmonicEvent, initial: []const u7, cfg: Config, out: []Solution) h.Error![]Solution {
    if (out.len < events.len) return error.BufferTooSmall;
    for (events, 0..) |event, i| {
        const reference = if (i == 0) initial else out[i - 1].voicing.slice();
        out[i] = try lead(event.chord, reference, cfg);
    }
    return out[0..events.len];
}
