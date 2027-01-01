//! Note events from a pitch track, by the plan's rules for instrument MIDI:
//! hysteresis to start and end, a split on a settled pitch change or a fresh
//! attack, and a note anchored to its median pitch. The thresholds are
//! starting values that no recorded corpus has tuned.
const std = @import("std");
const pitch = @import("pitch.zig");
const clock = @import("clock.zig");
const midi = @import("midi.zig");
const A = std.mem.Allocator;
const Watch = @import("model.zig").Watch;

pub const Options = struct {
    start: f32 = 0.75,
    start_frames: usize = 3,
    stop: f32 = 0.40,
    stop_frames: usize = 4,
    split: f32 = 0.75,
    split_frames: usize = 5,
    /// Bend range of the receiving instrument, in semitones.
    range: u7 = 2,
};

/// Frames [first, end) and the MIDI note they sound.
pub const Span = struct { first: usize, end: usize, note: u7 };

/// CL1 updates the rounded pitch anchor after each settled frame.
/// Two heaps keep the same exact median without sorting every prefix
/// of a sustained note. The low half owns any unpaired middle element.
const Anchor = struct {
    const Heap = std.PriorityQueue(f32, bool, order);
    low: Heap = .initContext(true),
    high: Heap = .initContext(false),

    fn order(descending: bool, a: f32, b: f32) std.math.Order {
        return if (descending) std.math.order(b, a) else std.math.order(a, b);
    }

    fn deinit(self: *Anchor, gpa: A) void {
        self.low.deinit(gpa);
        self.high.deinit(gpa);
    }

    fn add(self: *Anchor, gpa: A, value: f32) !void {
        if (value <= 0) return;
        if (value <= (self.low.peek() orelse value))
            try self.low.push(gpa, value)
        else
            try self.high.push(gpa, value);
        if (self.low.count() > self.high.count() + 1)
            try self.high.push(gpa, self.low.pop().?)
        else if (self.low.count() < self.high.count())
            try self.low.push(gpa, self.high.pop().?);
    }

    fn note(self: *const Anchor) ?u7 {
        const low = self.low.peek() orelse return null;
        const median = if (self.low.count() == self.high.count()) (low + self.high.peek().?) / 2 else low;
        return @intFromFloat(std.math.clamp(@round(median), 0, 127));
    }

    fn reset(self: *Anchor, gpa: A, frames: []const pitch.Frame) !?u7 {
        self.low.clearRetainingCapacity();
        self.high.clearRetainingCapacity();
        for (frames) |f| try self.add(gpa, f.pitch);
        return self.note();
    }
};

/// Advance only over confirmed frames, so an attack in the pending
/// pitch-change window cannot cut the previous note prematurely.
const Attack = struct {
    cursor: usize,
    peak: f32 = 0,
    dipped: ?usize = null,

    fn advance(self: *Attack, frames: []const pitch.Frame, end: usize) ?usize {
        while (self.cursor < end) : (self.cursor += 1) {
            const level = frames[self.cursor].level;
            if (self.dipped) |low| {
                if (level < frames[low].level) self.dipped = self.cursor;
                if (level > 2 * frames[self.dipped.?].level and level > 0.6 * self.peak) return self.dipped.? + 1;
            } else if (level < 0.5 * self.peak) self.dipped = self.cursor;
            self.peak = @max(self.peak, level);
        }
        return null;
    }
};

/// The caller frees the result.
pub fn segment(gpa: A, frames: []const pitch.Frame, o: Options) ![]Span {
    return segmentWatched(gpa, frames, o, .{});
}

pub fn segmentWatched(gpa: A, frames: []const pitch.Frame, o: Options, watch: Watch) ![]Span {
    var out: std.ArrayList(Span) = .empty;
    errdefer out.deinit(gpa);
    var anchor: Anchor = .{};
    defer anchor.deinit(gpa);
    var i: usize = 0;
    var run: usize = 0;
    while (i < frames.len) : (i += 1) {
        if (i % 1024 == 0) try watch.pass(i, frames.len);
        run = if (frames[i].confidence >= o.start) run + 1 else 0;
        if (run < o.start_frames) continue;
        const first = i + 1 - run;
        // The note ends at the last frame that held it.
        var last = i;
        var low: usize = 0;
        var j = i + 1;
        while (j < frames.len and low < o.stop_frames) : (j += 1) {
            if (j % 1024 == 0) try watch.pass(first, frames.len);
            if (frames[j].confidence >= o.stop) {
                last = j;
                low = 0;
            } else low += 1;
        }
        try cut(&out, gpa, &anchor, frames, first, last + 1, o, watch);
        i = last;
        run = 0;
    }
    return out.toOwnedSlice(gpa);
}

/// Splits one voiced stretch at settled pitch changes and new attacks.
fn cut(out: *std.ArrayList(Span), gpa: A, anchor: *Anchor, frames: []const pitch.Frame, first: usize, end: usize, o: Options, watch: Watch) !void {
    var from = first;
    while (from < end) {
        var to = end;
        const head = @min(end, from + o.split_frames);
        var held: f32 = @floatFromInt(try anchor.reset(gpa, frames[from..head]) orelse return);
        var attack: Attack = .{ .cursor = from };
        var again: ?usize = null;
        var away: usize = 0;
        for (head..end) |k| {
            if (k % 1024 == 0) try watch.pass(from, frames.len);
            const p = frames[k].pitch;
            away = if (p > 0 and @abs(p - held) >= o.split) away + 1 else 0;
            if (away == o.split_frames) {
                to = k + 1 - away;
                break;
            }
            try anchor.add(gpa, p);
            if (away == 0) {
                held = @floatFromInt(anchor.note().?);
                again = attack.advance(frames, k + 1);
                if (again != null) break;
            }
        }
        to = again orelse attack.advance(frames, to) orelse to;
        // The lookahead may have included frames from the next note.
        const note = if (to < end) try anchor.reset(gpa, frames[from..to]) else anchor.note();
        if (note) |n| try out.append(gpa, .{ .first = from, .end = to, .note = n });
        from = to;
    }
}

/// Notes and bends in source samples. Velocities map the 10th to 90th
/// percentile of attack level onto 35 to 115.
pub const Performance = struct {
    notes: []midi.Note,
    bends: []midi.Bend,
    /// Frames whose bend exceeded the range.
    clipped: usize,

    pub fn deinit(p: *Performance, gpa: A) void {
        gpa.free(p.notes);
        gpa.free(p.bends);
        p.* = undefined;
    }
};

/// `samples` is the source length and `rate` its sample rate.
pub fn perform(gpa: A, frames: []const pitch.Frame, spans: []const Span, rate: u32, samples: u64, o: Options) !Performance {
    const attacks = try gpa.alloc(f32, spans.len);
    defer gpa.free(attacks);
    for (attacks, spans) |*a, s| {
        a.* = 0;
        for (frames[s.first..@min(s.end, s.first + 4)]) |f| a.* = @max(a.*, f.level);
    }
    const sorted = try gpa.dupe(f32, attacks);
    defer gpa.free(sorted);
    std.mem.sort(f32, sorted, {}, std.sort.asc(f32));
    const low: f32 = if (sorted.len > 0) sorted[(sorted.len - 1) / 10] else 0;
    const high: f32 = if (sorted.len > 0) sorted[(sorted.len - 1) * 9 / 10] else 0;

    var notes: std.ArrayList(midi.Note) = .empty;
    errdefer notes.deinit(gpa);
    var bends: std.ArrayList(midi.Bend) = .empty;
    errdefer bends.deinit(gpa);
    var clipped: usize = 0;
    for (spans, attacks) |s, level| {
        const start = clock.frameSample(0, s.first, rate);
        const end = @min(samples, clock.frameSample(0, s.end, rate));
        if (end <= start) continue;
        const velocity: f32 = if (high > 1.05 * low) 35 + 80 * (level - low) / (high - low) else 80;
        try notes.append(gpa, .{ .start = start, .end = end, .pitch = s.note, .velocity = @intFromFloat(std.math.clamp(@round(velocity), 1, 127)) });
        var held: u14 = midi.centre;
        for (s.first..s.end) |i| {
            const at = clock.frameSample(0, i, rate);
            if (at >= end) break;
            const f = frames[i];
            var value = held;
            if (f.pitch > 0) {
                const b = midi.bend(f.pitch - @as(f32, @floatFromInt(s.note)), o.range);
                value = b.value;
                clipped += @intFromBool(b.clipped);
            }
            // Each note states its bend; after that only changes.
            if (i == s.first or value != held) try bends.append(gpa, .{ .sample = at, .value = value });
            held = value;
        }
    }
    const kept = try notes.toOwnedSlice(gpa);
    errdefer gpa.free(kept);
    return .{ .notes = kept, .bends = try bends.toOwnedSlice(gpa), .clipped = clipped };
}

const T = std.testing;

fn fill(frames: []pitch.Frame, p: f32, level: f32) void {
    @memset(frames, .{ .pitch = p, .confidence = if (p > 0) 0.95 else 0, .level = level });
}

test "rests, a pitch change and a repeated note become separate events" {
    var f: [120]pitch.Frame = undefined;
    fill(&f, 0, 0);
    fill(f[10..30], 45.1, 0.2); // A
    fill(f[30..50], 48, 0.2); // C, legato
    fill(f[70..100], 50, 0.2); // D twice, with a dip between
    f[84].level = 0.05;
    f[85].level = 0.04;
    const spans = try segment(T.allocator, &f, .{});
    defer T.allocator.free(spans);
    try T.expectEqualSlices(Span, &.{
        .{ .first = 10, .end = 30, .note = 45 },
        .{ .first = 30, .end = 50, .note = 48 },
        .{ .first = 70, .end = 86, .note = 50 },
        .{ .first = 86, .end = 100, .note = 50 },
    }, spans);
    var p = try perform(T.allocator, &f, spans, 48000, 57600, .{});
    defer p.deinit(T.allocator);
    try T.expectEqual(@as(u64, 4800), p.notes[0].start);
    try T.expectEqual(@as(u64, 14400), p.notes[0].end);
    try T.expectEqual(midi.bend(f[10].pitch - 45, 2).value, p.bends[0].value);
    try T.expectEqual(@as(usize, 4), p.bends.len);
    try T.expectEqual(@as(usize, 0), p.clipped);
}

test "a short blip is not a note, and a brief dropout does not end one" {
    var f: [60]pitch.Frame = undefined;
    fill(&f, 0, 0);
    fill(f[5..7], 60, 0.2);
    fill(f[20..50], 60, 0.2);
    f[35].confidence = 0;
    f[36].confidence = 0;
    const spans = try segment(T.allocator, &f, .{});
    defer T.allocator.free(spans);
    try T.expectEqualSlices(Span, &.{.{ .first = 20, .end = 50, .note = 60 }}, spans);
}

test "a long note keeps its fractional median and ignores a transient pitch jump" {
    const frames = try T.allocator.alloc(pitch.Frame, 12000);
    defer T.allocator.free(frames);
    for (frames, 0..) |*f, i| f.* = .{
        .pitch = if (i % 2 == 0) 55.375 else 55.625,
        .confidence = 0.95,
        .level = 0.2,
    };
    fill(frames[5900..5904], 64, 0.2);
    fill(frames[6000..6004], 48, 0.2);
    const spans = try segment(T.allocator, frames, .{});
    defer T.allocator.free(spans);
    try T.expectEqualSlices(Span, &.{.{ .first = 0, .end = frames.len, .note = 56 }}, spans);
}
