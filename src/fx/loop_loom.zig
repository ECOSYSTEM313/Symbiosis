//! A live stereo loop with sample-quantized transport and one overdub of undo.
//! The audio thread owns the tape. The UI sees only atomic display values.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Self = @This();
const Word = std.atomic.Value(u32);

pub const info = d.Info{
    .name = "Loop Loom",
    .what = "Live looper",
    .words = "live record punch loop overdub reverse undo pedal quantized beat sync guitar sampler",
    .cv = "Punch",
    .whole = true,
    .params = &.{
        d.choice("QUANT", &.{ "Free", "Beat", "Bar" }, 0),
        d.choice("SYNC", &.{ "Off", "Tempo" }, 1),
        d.toggle("REVERSE", false),
        d.knob("MONITOR", 100),
        d.tenths("LOOP DB", -600, 60, 0),
        d.knob("FEEDBACK", 100),
        d.range("SEAM MS", 0, 30, 3),
    },
};

pub const Command = enum(u8) { record, play, dub, stop, undo, clear };
pub const Mode = enum(u8) { empty, recording, playing, overdub, stopped };
pub const bars = 96;
pub const Snapshot = struct {
    mode: Mode,
    pending: ?Command,
    can_undo: bool,
    frames: u32,
    cursor: u32,
    capacity: u32,
    rate: f32,
    trace: [bars]u32,
};

const page = 256;
const maximum = 60 * 48000;
const Map = std.StaticBitSet((maximum + page - 1) / page);

tape: [2][]Pair,
pages: Map = .empty,
prior: Map = .empty,
undoable: bool = false,
mode: Mode = .empty,
length: usize = 0,
cursor: f64 = 0,
beats: f64 = 0,
rate: f32,
quant: f64 = 0,
step: f64 = 0,
beat: f64 = 0,
pending: ?Command = null,
boundary: f64 = 0,
sync: bool = false,
reverse: bool = false,
monitor: f32 = 1,
level: f32 = 1,
feedback: f32 = 1,
seam: f32 = 0,
gate: bool = false,

// Single UI producer, single audio consumer. Keep the number of commands
// consumed on a block boundary bounded even if the producer keeps posting.
queue: [16]Command = undefined,
sent: Word = .init(0),
taken: Word = .init(0),
flags: Word = .init(0),
frames: Word = .init(0),
head: Word = .init(0),
trace: [bars]Word = @splat(.init(0)),
write: Word = .init(0),
elapsed: u32 = 0,
interval: u32,
peak: f32 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Self {
    const n: usize = @intFromFloat(@min(rate * 60, maximum));
    const a = try alloc.alloc(Pair, n);
    errdefer alloc.free(a);
    return .{
        .rate = rate,
        .tape = .{ a, try alloc.alloc(Pair, n) },
        .interval = @intFromFloat(@max(1, rate * 0.0125)),
    };
}

pub fn deinit(s: *Self, alloc: std.mem.Allocator) void {
    for (s.tape) |t| alloc.free(t);
}

/// Audio thread only. A queued press must wake a stopped, silent track, and
/// an armed punch must keep advancing its clock while waiting for the beat.
pub fn awake(s: *const Self) bool {
    if (s.pending != null or s.sent.load(.acquire) != s.taken.load(.monotonic)) return true;
    return switch (s.mode) {
        .recording, .playing, .overdub => true,
        .empty, .stopped => false,
    };
}

pub fn post(s: *Self, command: Command) bool {
    const next = s.sent.load(.monotonic);
    if (next -% s.taken.load(.acquire) >= s.queue.len) return false;
    s.queue[next % s.queue.len] = command;
    s.sent.store(next +% 1, .release);
    return true;
}

pub fn snapshot(s: *const Self) Snapshot {
    const flags = s.flags.load(.acquire);
    const armed = (flags >> 8) & 255;
    var result = Snapshot{
        .mode = @fromBackingInt(@intCast(flags & 255)),
        .pending = if (armed == 0) null else @fromBackingInt(@intCast(armed - 1)),
        .can_undo = flags & 65536 != 0,
        .frames = s.frames.load(.monotonic),
        .cursor = s.head.load(.monotonic),
        .capacity = @intCast(s.tape[0].len),
        .rate = s.rate,
        .trace = undefined,
    };
    const next = s.write.load(.acquire);
    for (&result.trace, 0..) |*v, i| v.* = s.trace[(next + i) % bars].load(.monotonic);
    return result;
}

fn publish(s: *Self) void {
    const cmd: u32 = if (s.pending) |a| @as(u32, @backingInt(a)) + 1 else 0;
    s.frames.store(@intCast(s.length), .monotonic);
    s.head.store(@intFromFloat(s.cursor), .monotonic);
    s.flags.store(@as(u32, @backingInt(s.mode)) | (cmd << 8) | (@as(u32, @intFromBool(s.undoable)) << 16), .release);
}

fn read(s: *const Self, i: usize) Pair {
    return s.tape[@intFromBool(s.pages.isSet(i / page))][i];
}

fn layer(s: *Self, i: usize, x: Pair) void {
    // Each page is copied only on the first write during an overdub. Starting
    // and undoing a pass only copy a 1.4 KiB bit map, never the recording.
    const block = i / page;
    if (s.pages.isSet(block) == s.prior.isSet(block)) {
        const first = block * page;
        const end = @min(first + page, s.length);
        const bank = @intFromBool(s.pages.isSet(block));
        @memcpy(s.tape[1 - bank][first..end], s.tape[bank][first..end]);
        s.pages.toggle(block);
    }
    const y = &s.tape[@intFromBool(s.pages.isSet(block))][i];
    y.* = d.limit(y.* * d.both(s.feedback) + x, 4);
}

fn rewind(s: *Self) void {
    s.cursor = if (s.reverse and s.length > 0) @floatFromInt(s.length - 1) else 0;
}

fn apply(s: *Self, command: Command) void {
    s.pending = null;
    switch (command) {
        .record => {
            if (s.mode == .recording) return s.apply(.play);
            if (s.length != 0) return s.apply(.dub);
            s.mode = .recording;
            s.pages = .empty;
            s.beats = 0;
            s.cursor = 0;
        },
        .play, .stop, .dub => {
            if (s.length == 0) {
                s.mode = .empty;
                return;
            }
            if (s.mode == .recording or s.mode == .stopped or command == .stop or
                (command == .play and s.mode == .playing)) s.rewind();
            if (command == .stop) {
                s.mode = .stopped;
            } else if (command == .dub and s.mode != .overdub) {
                s.prior = s.pages;
                s.undoable = true;
                s.mode = .overdub;
            } else s.mode = .playing;
        },
        .undo => if (s.undoable) {
            s.pages = s.prior;
            s.undoable = false;
            if (s.mode == .overdub) s.mode = .playing;
        },
        .clear => {
            s.length = 0;
            s.cursor = 0;
            s.beats = 0;
            s.mode = .empty;
            s.undoable = false;
            s.peak = 0;
            for (&s.trace) |*v| v.store(0, .monotonic);
        },
    }
}

fn arm(s: *Self, command: Command) void {
    if (command == .clear or command == .undo or s.quant == 0) return s.apply(command);
    if (s.pending == command or (command == .stop and s.mode == .empty)) {
        s.pending = null;
        return;
    }
    s.pending = command;
    s.boundary = @ceil((s.beat - s.step * 0.5) / s.quant) * s.quant;
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const old_quant = s.quant;
    const previous = s.beat;
    s.beat = c.position;
    s.step = if (c.playing and c.step > 0) c.step else @as(f64, c.tempo) / (60 * s.rate);
    s.quant = if (c.playing and c.step > 0) switch (p.pick("QUANT")) {
        1 => 1,
        2 => 4,
        else => 0,
    } else 0;
    s.sync = p.on("SYNC");
    s.reverse = p.on("REVERSE");
    s.monitor = p.part("MONITOR");
    s.level = p.gain("LOOP DB");
    s.feedback = p.part("FEEDBACK");
    s.seam = p.get("SEAM MS") * s.rate * 0.001;
    if (s.pending) |command| {
        if (s.quant == 0) {
            s.apply(command);
        } else if (s.quant != old_quant or @abs(s.beat - previous) > s.step * 2) {
            // A transport loop or seek can move the pending boundary behind us.
            s.boundary = @ceil((s.beat - s.step * 0.5) / s.quant) * s.quant;
        }
    }
    const end = s.sent.load(.acquire);
    var at = s.taken.load(.monotonic);
    while (at != end) : (at +%= 1) s.arm(s.queue[at % s.queue.len]);
    s.taken.store(end, .release);
    s.publish();
}

fn playback(s: *Self, x: Pair) Pair {
    const n: f64 = @floatFromInt(s.length);
    const index: usize = @intFromFloat(s.cursor);
    const after = if (index + 1 == s.length) 0 else index + 1;
    const fraction = s.cursor - @as(f64, @floatFromInt(index));
    const a = s.read(index);
    const signal = a + (s.read(after) - a) * d.both(@floatCast(fraction));
    // Varispeed follows the beat length of the original capture. The bound
    // also limits the number of loop frames written per output sample.
    const ratio = if (s.sync and s.beats > 0) std.math.clamp(s.step * n / s.beats, 0.25, 4) else 1;
    const speed: f64 = if (@abs(ratio - 1) < 1e-8) 1 else ratio;
    if (s.mode == .overdub) {
        // At half speed write every second host sample. At double speed
        // cover both source samples. Feedback applies once per crossing.
        const rev = s.reverse and fraction > 0;
        const part = if (rev) 1 - fraction else fraction;
        const first = if (rev) after else index;
        const count: usize = @intFromFloat(part + speed);
        for (0..@min(count, s.length)) |j| {
            const i = if (s.reverse) (first + s.length - j) % s.length else (first + j) % s.length;
            s.layer(i, x);
        }
    }
    const distance = @min(s.cursor, @max(0, n - 1 - s.cursor));
    const seam = @min(s.seam, @floor(n / 4));
    const gain: f32 = if (seam > 0) @floatCast(@min(1, distance / seam)) else 1;
    s.cursor += if (s.reverse) -speed else speed;
    if (s.cursor < 0 or s.cursor >= n) s.cursor = @mod(s.cursor, n);
    if (s.cursor >= n) s.cursor = 0;
    return signal * d.both(gain * s.level);
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const before = s.mode;
    const armed = s.pending;
    const edge = cv > 0.5 and !s.gate;
    if (cv < 0.2) s.gate = false;
    if (edge) {
        s.gate = true;
        s.arm(switch (s.mode) {
            .empty => .record,
            .recording, .overdub, .stopped => .play,
            .playing => .dub,
        });
    }
    if (s.pending) |a| if (s.beat + 0.5 * s.step >= s.boundary) s.apply(a);
    s.beat += s.step;
    var wet = d.both(0);
    switch (s.mode) {
        .recording => {
            s.tape[0][s.length] = x;
            s.length += 1;
            s.beats += s.step;
            if (s.length == s.tape[0].len) s.apply(.play);
        },
        .playing, .overdub => wet = s.playback(x),
        .empty, .stopped => {},
    }
    const output = x * d.both(s.monitor) + wet;
    s.peak = @max(s.peak, d.loudest(if (s.mode == .recording) x else wet));
    s.elapsed += 1;
    if (s.elapsed >= s.interval) {
        s.elapsed = 0;
        const slot = s.write.load(.monotonic);
        s.trace[slot].store(@intFromFloat(@min(1, s.peak) * 255), .monotonic);
        s.write.store((slot + 1) % bars, .release);
        s.peak = 0;
        s.publish();
    } else if (s.mode != before or s.pending != armed) {
        // A scheduled stop can put the graph to sleep before the next block.
        // Publish the transition now so the panel never stays stuck on QUEUED.
        s.publish();
    }
    return output;
}

fn pulse(s: *Self, command: Command) !void {
    try std.testing.expect(s.post(command));
    s.begin(.{ .v = &.{ 0, 1, 0, 0, 0, 100, 0 } }, &.{ .rate = s.rate });
}

test "Loop Loom partial and full overdubs undo exactly, including repeated passes across pages" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    try pulse(&s, .record);
    for (0..777) |i| _ = s.tick(.{ @floatFromInt(i % 2), 0.125 }, @splat(0), 0);
    try pulse(&s, .play);
    for (0..777) |i| try std.testing.expectEqual(@as(Pair, .{ @floatFromInt(i % 2), 0.125 }), s.tick(@splat(0), @splat(0), 0));
    try pulse(&s, .dub);
    for (0..300) |_| _ = s.tick(.{ 0, 0.25 }, @splat(0), 0);
    try pulse(&s, .play);
    try std.testing.expect(s.read(299)[1] == 0.375 and s.read(300)[1] == 0.125);
    try pulse(&s, .dub);
    for (0..1850) |_| _ = s.tick(@splat(0.2), @splat(0), 0);
    try pulse(&s, .undo);
    for (0..777) |i| try std.testing.expectEqual(@as(Pair, .{ @floatFromInt(i % 2), if (i < 300) 0.375 else 0.125 }), s.read(i));
    try std.testing.expect(!s.snapshot().can_undo and s.mode == .playing);
    try pulse(&s, .stop);
    try std.testing.expectEqual(d.both(0), s.tick(@splat(1), @splat(0), 0));
    try pulse(&s, .clear);
    try std.testing.expect(s.snapshot().frames == 0 and s.snapshot().mode == .empty);
}

test "Loop Loom quantizes to the exact host frame, and reversing starts at the last sample" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    const clock = d.Clock{ .rate = 8000, .playing = true, .position = 0.99925, .step = 0.00025 };
    try std.testing.expect(s.post(.record));
    s.begin(.{ .v = &.{ 1, 1, 0, 0, 0, 100, 0 } }, &clock);
    try std.testing.expect(s.snapshot().pending == .record);
    for (0..3) |_| _ = s.tick(@splat(1), @splat(0), 0);
    try std.testing.expectEqual(@as(usize, 0), s.length);
    for (0..4) |i| _ = s.tick(@splat(@floatFromInt(i)), @splat(0), 0);
    try std.testing.expectEqual(@as(usize, 4), s.length);
    try std.testing.expect(s.post(.play));
    s.begin(.{ .v = &.{ 0, 1, 1, 0, 0, 100, 0 } }, &clock);
    for (0..4) |i| try std.testing.expectEqual(d.both(@floatFromInt(3 - i)), s.tick(@splat(0), @splat(0), 0));
    // Half tempo reads halfway points between the source frames.
    s.begin(.{ .v = &.{ 0, 1, 1, 0, 0, 100, 0 } }, &.{ .rate = 8000, .tempo = 60 });
    try std.testing.expectEqual(d.both(3), s.tick(@splat(0), @splat(0), 0));
    try std.testing.expectEqual(d.both(2.5), s.tick(@splat(0), @splat(0), 0));
}

test "Loop Loom CV is edge triggered, and filling the tape closes the take" {
    var s = try init(std.testing.allocator, 8);
    defer s.deinit(std.testing.allocator);
    s.begin(.{ .v = &.{ 0, 0, 0, 100, 0, 100, 0 } }, &.{ .rate = 8 });
    for (0..s.tape[0].len) |_| _ = s.tick(.{ 0.5, 0.25 }, @splat(0), 1);
    try std.testing.expectEqual(Mode.playing, s.mode);
    try std.testing.expectEqual(@as(Pair, .{ 0.5, 0.25 }), s.tick(@splat(0), @splat(0), 0));
    _ = s.tick(@splat(0.1), @splat(0), 1);
    try std.testing.expectEqual(Mode.overdub, s.mode);
    _ = s.tick(@splat(0.1), @splat(0), 1);
    try std.testing.expectEqual(Mode.overdub, s.mode);
    _ = s.tick(@splat(0), @splat(0), 0);
    _ = s.tick(@splat(0), @splat(0), 1);
    try std.testing.expectEqual(Mode.playing, s.mode);
}

test "Loop Loom wakes a sleeping track for UI messages, quantized punches and playback" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    try std.testing.expect(!s.awake());
    const clock = d.Clock{ .rate = 8000, .playing = true, .position = 3.9995, .step = 0.00025 };
    try std.testing.expect(s.post(.record) and s.awake());
    s.begin(.{ .v = &.{ 2, 1, 0, 0, 0, 100, 0 } }, &clock);
    try std.testing.expect(s.mode == .empty and s.awake());
    for (0..5) |_| _ = s.tick(@splat(0), @splat(0), 0);
    try std.testing.expect(s.mode == .recording and s.length == 3 and s.awake());
    try pulse(&s, .play);
    try std.testing.expect(s.awake());
    try pulse(&s, .dub);
    try std.testing.expect(s.awake());
    try pulse(&s, .stop);
    try std.testing.expect(!s.awake());
    try std.testing.expect(s.post(.play) and s.awake());
    s.begin(.{ .v = &.{ 2, 1, 0, 0, 0, 100, 0 } }, &clock);
    try std.testing.expect(s.mode == .stopped and s.awake());
    try pulse(&s, .clear);
    try std.testing.expect(!s.awake());
    // A new take after clear must neither retain a page map nor permit undo.
    try pulse(&s, .record);
    _ = s.tick(.{ 0.5, 0.75 }, @splat(0), 0);
    try pulse(&s, .play);
    try std.testing.expectEqual(@as(Pair, .{ 0.5, 0.75 }), s.tick(@splat(0), @splat(0), 0));
    try std.testing.expect(!s.snapshot().can_undo);
}

test "Loop Loom scheduled stop publishes before sleep and pending commands can be cancelled" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    try pulse(&s, .record);
    for (0..20) |_| _ = s.tick(@splat(0.5), @splat(0), 0);
    try pulse(&s, .play);
    const p = d.Reader(info.params){ .v = &.{ 1, 1, 0, 0, 0, 100, 0 } };
    const clock = d.Clock{ .rate = 8000, .playing = true, .position = 0.9995, .step = 0.00025 };
    try std.testing.expect(s.post(.stop) and s.post(.stop));
    s.begin(p, &clock);
    try std.testing.expect(s.snapshot().pending == null);
    try std.testing.expect(s.post(.stop));
    s.begin(p, &clock);
    try std.testing.expect(s.snapshot().pending == .stop);
    for (0..3) |_| _ = s.tick(@splat(0), @splat(0), 0);
    try std.testing.expect(!s.awake());
    try std.testing.expect(s.snapshot().pending == null and s.snapshot().mode == .stopped);
}
