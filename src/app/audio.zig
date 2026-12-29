//! What plays the rack: a unit of Core Audio that hands sound to one device, on as many
//! channels as that has, and converts from the rate of the rack if it has to. Which
//! device that is gets decided in `interface.zig`.
const std = @import("std");
const builtin = @import("builtin");
const Engine = @import("../rack/engine.zig");
const Midi = @import("midi.zig");
const Hardware = @import("hardware.zig");
const sig = @import("../rack/signal.zig");
const Pair = @import("../rack/signal.zig").Pair;
const Audio = @This();
const Headroom = @import("headroom.zig");
const CvOutput = @import("cv_output.zig");
const max_outputs = 2 * sig.pairs;
pub const Unit = *anyopaque;
const Description = extern struct { type: u32, subtype: u32, maker: u32, flags: u32 = 0, mask: u32 = 0 };
pub const Format = extern struct {
    rate: f64,
    id: u32 = code("lpcm"),
    flags: u32 = 1 | 8, // native float, packed
    packet_bytes: u32 = 8,
    packet_frames: u32 = 1,
    frame_bytes: u32 = 8,
    channels: u32 = 2,
    bits: u32 = 32,
    reserved: u32 = 0,
};
/// The start of Core Audio's time stamp. `flags` says which parts are filled in.
pub const Stamp = extern struct { sample: f64, host: u64, speed: f64, word: u64, smpte: [6]u32, flags: u32, reserved: u32 };
/// A list with one buffer. Each of them begins at a multiple of eight bytes.
pub const Buffers = extern struct { count: u32 = 1, gap: u32 = 0, channels: u32, bytes: u32, data: ?[*]f32 };
pub const Callback = extern struct { run: *const fn (*anyopaque, *u32, *const Stamp, u32, u32, ?*Buffers) callconv(.c) i32, context: *anyopaque };
extern fn AudioComponentFindNext(after: ?*anyopaque, d: *const Description) ?*anyopaque;
extern fn AudioComponentInstanceNew(component: *anyopaque, out: *?Unit) i32;
extern fn AudioComponentInstanceDispose(unit: Unit) i32;
extern fn AudioUnitInitialize(unit: Unit) i32;
extern fn AudioUnitUninitialize(unit: Unit) i32;
extern fn AudioUnitSetProperty(unit: Unit, id: u32, scope: u32, element: u32, data: *const anyopaque, size: u32) i32;
extern fn AudioUnitGetProperty(unit: Unit, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) i32;
extern fn AudioOutputUnitStart(unit: Unit) i32;
extern fn AudioOutputUnitStop(unit: Unit) i32;
extern fn clock_gettime_nsec_np(clock: c_int) u64;
pub fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}
fn check(status: i32) !void {
    if (status != 0) return error.AudioDevice;
}
/// A unit that talks to a device, and does nothing yet.
pub fn make(comptime kind: *const [4]u8) !Unit {
    const component = AudioComponentFindNext(null, &.{ .type = code("auou"), .subtype = code(kind), .maker = code("appl") }) orelse return error.AudioDevice;
    var unit: ?Unit = null;
    try check(AudioComponentInstanceNew(component, &unit));
    return unit.?;
}
/// A property of a unit. The scopes are 0 for all of it, 1 for what goes in and
/// 2 for what comes out.
pub fn set(unit: Unit, id: u32, scope: u32, element: u32, value: anytype) !void {
    try check(AudioUnitSetProperty(unit, id, scope, element, value, @sizeOf(@TypeOf(value.*))));
}
pub fn get(comptime T: type, unit: Unit, id: u32, scope: u32, element: u32) ?T {
    var value: T = undefined;
    var size: u32 = @sizeOf(T);
    return if (AudioUnitGetProperty(unit, id, scope, element, &value, &size) == 0 and size == @sizeOf(T)) value else null;
}
pub fn run(unit: Unit) !void {
    try check(AudioUnitInitialize(unit));
    try check(AudioOutputUnitStart(unit));
}
/// Returns once the last callback has finished.
pub fn dispose(unit: Unit) void {
    _ = AudioOutputUnitStop(unit);
    _ = AudioUnitUninitialize(unit);
    _ = AudioComponentInstanceDispose(unit);
}

/// Of the rack.
rate: f64,
engine: ?*Engine = null,
midi: ?*Midi = null,
/// What runs, if anything does, and on which device.
unit: ?Unit = null,
device: u32 = 0,
/// Channels of the device that are used, and the pair that plays the master.
channels: u32 = 0,
main: std.atomic.Value(u8) = .init(0),
/// How long a frame lasts on the computer's clock.
frame: f64,
/// Only for tests of the device: everything runs, but nothing is heard.
silent: bool = false,
/// One buffer of the device, whole if possible, because what comes in from
/// outside is late by as much as is asked for at once.
scratch: [sig.Sides.room]Pair = undefined,
sides: sig.Sides = .{},
cv: CvOutput = .{},
protection: CvOutput.Protection = .{},
watch: Hardware.Watch = .{},
/// Longest share of its deadline that a callback has used, in thousandths.
load: std.atomic.Value(u32) = .init(0),
peak: std.atomic.Value(u32) = .init(0),
/// Callbacks so far, and how often the device went without.
calls: std.atomic.Value(u32) = .init(0),
drops: std.atomic.Value(u32) = .init(0),
timing: Timing = .{},
invalid: std.atomic.Value(u32) = .init(0),
subnormal: std.atomic.Value(u32) = .init(0),

pub const Deadlines = struct {
    timed: u64 = 0,
    work: Headroom.Work = .{},
    overruns: u64 = 0,
    worst_us: u32 = 0,
    worst_late_us: u32 = 0,
    longest_streak: u32 = 0,
};

const Timing = struct {
    // Only the audio thread writes the totals and streak. Reset advances the
    // requested generation, so even a late publication of old data is ignored.
    requested: std.atomic.Value(u64) = .init(0),
    generation: std.atomic.Value(u64) = .init(0),
    sequence: std.atomic.Value(u64) = .init(0),
    timed: std.atomic.Value(u64) = .init(0),
    spent_ns: std.atomic.Value(u64) = .init(0),
    budget_ns: std.atomic.Value(u64) = .init(0),
    overruns: std.atomic.Value(u64) = .init(0),
    worst_us: std.atomic.Value(u32) = .init(0),
    worst_late_us: std.atomic.Value(u32) = .init(0),
    longest_streak: std.atomic.Value(u32) = .init(0),
    streak: u32 = 0,

    fn read(t: *const Timing) Deadlines {
        return .{
            .timed = t.timed.load(.acquire),
            .work = .{ .spent_ns = t.spent_ns.load(.acquire), .budget_ns = t.budget_ns.load(.acquire) },
            .overruns = t.overruns.load(.acquire),
            .worst_us = t.worst_us.load(.acquire),
            .worst_late_us = t.worst_late_us.load(.acquire),
            .longest_streak = t.longest_streak.load(.acquire),
        };
    }

    fn publish(t: *Timing, generation: u64, d: Deadlines) void {
        const seq = t.sequence.load(.monotonic);
        t.sequence.store(seq +% 1, .release);
        t.timed.store(d.timed, .release);
        t.spent_ns.store(d.work.spent_ns, .release);
        t.budget_ns.store(d.work.budget_ns, .release);
        t.overruns.store(d.overruns, .release);
        t.worst_us.store(d.worst_us, .release);
        t.worst_late_us.store(d.worst_late_us, .release);
        t.longest_streak.store(d.longest_streak, .release);
        t.generation.store(generation, .release);
        t.sequence.store(seq +% 2, .release);
    }
};

/// UI and diagnostics only. Retry if the audio thread published a new
/// measurement during the read. The audio thread never waits on a reader.
pub fn deadlines(self: *const Audio) Deadlines {
    const t = &self.timing;
    while (true) {
        const seq = t.sequence.load(.acquire);
        if (seq & 1 != 0) continue;
        const d = t.read();
        const generation = t.generation.load(.acquire);
        if (seq == t.sequence.load(.acquire))
            return if (generation == t.requested.load(.acquire)) d else .{};
    }
}

/// Audio thread. Keep the maximum separate from the decaying load meter.
pub fn account(self: *Audio, frames: u32, elapsed_ns: u64) void {
    if (frames == 0) return;
    const spent: f64 = @floatFromInt(elapsed_ns);
    const budget = @as(f64, @floatFromInt(frames)) * 1e9 / self.rate;
    const t = &self.timing;
    const generation = t.requested.load(.acquire);
    const fresh = generation != t.generation.load(.monotonic);
    var d = if (fresh) Deadlines{} else t.read();
    d.timed +|= 1;
    // Summing times weights callbacks by the number of samples requested.
    d.work.spent_ns +|= elapsed_ns;
    d.work.budget_ns +|= @intFromFloat(budget + 0.5);
    d.worst_us = @intCast(@max(d.worst_us, @min(std.math.maxInt(u32), (elapsed_ns +| 999) / 1000)));
    if (spent > budget) {
        d.overruns +|= 1;
        t.streak = if (fresh) 1 else t.streak +| 1;
        d.longest_streak = @max(d.longest_streak, t.streak);
        const excess: u32 = @intFromFloat(@min(std.math.maxInt(u32), @ceil((spent - budget) / 1000)));
        d.worst_late_us = @max(d.worst_late_us, excess);
    } else t.streak = 0;
    t.publish(generation, d);
    _ = self.load.fetchMax(@intFromFloat(@min(1e6, spent * 1000 / budget)), .monotonic);
}
/// Classify by bits so this also works with flush-to-zero enabled. Ordinary
/// silence and valid samples keep their exact representation.
pub fn guard(self: *Audio, data: []f32) void {
    var bad: u32 = 0;
    var tiny: u32 = 0;
    // Four absolute IEEE-754 encodings at once. Only exceptional vectors
    // need stores. Subtracting one wraps either signed zero out of the
    // subnormal range. Float loads only need their natural alignment.
    const lanes = 4;
    const Bits = @Vector(lanes, u32);
    var rest = data;
    while (rest.len >= lanes) : (rest = rest[lanes..]) {
        const raw: Bits = @bitCast(rest[0..lanes].*);
        const mag = raw & @as(Bits, @splat(0x7fffffff));
        const nonfinite = mag >= @as(Bits, @splat(0x7f800000));
        const sub = mag -% @as(Bits, @splat(1)) < @as(Bits, @splat(0x007fffff));
        if (@reduce(.Or, nonfinite) or @reduce(.Or, sub)) {
            bad += @popCount(@as(u4, @bitCast(nonfinite)));
            tiny += @popCount(@as(u4, @bitCast(sub)));
            const finite = @select(u32, nonfinite, @as(Bits, @splat(0)), raw);
            rest[0..lanes].* = @bitCast(@select(u32, sub, @as(Bits, @splat(0)), finite));
        }
    }
    for (rest) |*v| {
        const bits = @as(u32, @bitCast(v.*)) & 0x7fffffff;
        if (bits >= 0x7f800000) {
            bad += 1;
            v.* = 0;
        } else if (bits != 0 and bits < 0x00800000) {
            tiny += 1;
            v.* = 0;
        }
    }
    if (bad != 0) _ = self.invalid.fetchAdd(bad, .monotonic);
    if (tiny != 0) _ = self.subnormal.fetchAdd(tiny, .monotonic);
}
pub fn clearStats(self: *Audio) void {
    _ = self.timing.requested.fetchAdd(1, .release);
    for ([_]*std.atomic.Value(u32){ &self.drops, &self.invalid, &self.subnormal }) |v| v.store(0, .monotonic);
}

pub fn create(alloc: std.mem.Allocator, rate: f64) !*Audio {
    const self = try alloc.create(Audio);
    self.* = .{ .rate = rate, .frame = Midi.second() / rate };
    return self;
}
/// Another rate for the rack. Nothing may run.
pub fn pace(self: *Audio, rate: f64) void {
    std.debug.assert(self.unit == null);
    self.rate = rate;
    self.frame = Midi.second() / rate;
}
/// Before anything runs.
pub fn feed(self: *Audio, engine: *Engine, midi: ?*Midi) void {
    self.engine = engine;
    self.midi = midi;
    engine.sides = &self.sides;
}
/// From now on the device plays what the rack does.
pub fn start(self: *Audio, device: u32, outs: u32) !void {
    std.debug.assert(self.unit == null and outs > 0);
    const unit = try make("ahal");
    errdefer dispose(unit);
    try set(unit, 2000, 0, 0, &device);
    const n: u32 = @min(outs, max_outputs);
    try set(unit, 8, 1, 0, &Format{ .rate = self.rate, .packet_bytes = 4 * n, .frame_bytes = 4 * n, .channels = n });
    // Keep numbered channels one-to-one. CV also requires readback of this
    // exact map and matching client and device formats before it can start.
    if (n == outs and n > 2) {
        var mapping: [max_outputs]i32 = undefined;
        for (mapping[0..n], 0..) |*source, i| source.* = @intCast(i);
        _ = AudioUnitSetProperty(unit, 2002, 2, 0, &mapping, 4 * n);
    }
    // Some devices ask for more at once than a unit expects.
    set(unit, 14, 0, 0, &@as(u32, sig.Sides.room)) catch {};
    try set(unit, 23, 1, 0, &Callback{ .run = &render, .context = self });
    self.channels = n;
    self.sides.count = (n + 1) / 2;
    if (self.device != device) self.clearStats();
    self.device = device;
    try run(unit);
    self.unit = unit;
    Hardware.heed(device, &self.drops);
}
/// Main thread. AUHAL may accept an arbitrary client channel count even on
/// a stereo device. Require the actual device, both sides and every route.
pub fn verify(self: *Audio, d: *const Hardware.Device, confirm: bool) bool {
    const unit = self.unit orelse return false;
    if (self.silent or d.id != self.device or d.outs > max_outputs or d.outs != self.channels or !d.cvCapable()) return false;
    if (confirm) {
        self.watch.unwatch(d.id, &self.cv.fault);
        self.cv.fault.store(false, .release);
        if (!self.watch.watch(d.id, &self.cv.fault)) return false;
    }
    const live = Hardware.look(d.id) orelse return false;
    if (self.cv.fault.load(.acquire) or !live.uid.is(&d.uid) or d.transport != live.transport or
        live.permitted != d.permitted or live.rate != self.rate or live.outs != d.outs or
        get(u32, unit, 2000, 0, 0) != d.id or get(u32, unit, 2001, 0, 0) != 1) return false;
    for ([_]u32{ 1, 2 }) |scope| {
        const format = get(Format, unit, 8, scope, 0) orelse return false;
        if (scope == 1 and (format.flags & 0x3f != 9 or format.bits != 32 or format.frame_bytes != 4 * d.outs)) return false;
        if (format.channels != d.outs or format.rate != self.rate or format.id != code("lpcm")) return false;
    }
    var map: [max_outputs]i32 = undefined;
    var size: u32 = 4 * d.outs;
    if (AudioUnitGetProperty(unit, 2002, 2, 0, &map, &size) != 0 or size != 4 * d.outs) return false;
    for (map[0..d.outs], 0..) |source, i| if (source != i) return false;
    return !self.cv.fault.load(.acquire);
}
/// Only after the hardware callback has stopped.
pub fn resetOutputs(self: *Audio) void {
    self.sides.cv = null;
    self.sides.calibration = null;
    self.protection = .{};
    self.cv = .{};
}
/// Returns once the last callback has finished.
pub fn stop(self: *Audio) void {
    const unit = self.unit orelse return;
    self.cv.fault.store(true, .release);
    self.watch.unwatch(self.device, &self.cv.fault);
    Hardware.leave(self.device, &self.drops);
    dispose(unit);
    self.unit = null;
}
pub fn destroy(self: *Audio, alloc: std.mem.Allocator) void {
    self.stop();
    if (self.engine) |e| e.sides = null;
    alloc.destroy(self);
}
/// Puts the master and all other pairs on their channels, one after the other in every
/// frame. Returns the loudest of it.
pub fn spread(sides: *const sig.Sides, master: []const Pair, main: usize, channels: usize, to: []f32) f32 {
    // A stereo master already fills the whole output. Keep the original
    // zero-addition semantics (including signed zeros) and reduce the peak
    // across channels only once. The device need only provide f32 alignment.
    if (channels == 2 and sides.used == 0) {
        const Four = @Vector(4, f32);
        const Bits = @Vector(4, u32);
        const zero: Four = @splat(0);
        var maxima: Bits = @splat(0);
        var i: usize = 0;
        while (i + 2 <= master.len) : (i += 2) {
            const samples: Four = @bitCast(master[i..][0..2].*);
            const raw: Bits = @bitCast(samples);
            maxima = @max(maxima, raw & @as(Bits, @splat(0x7fffffff)));
            to[2 * i ..][0..4].* = zero + samples;
        }
        // Positive float encodings sort as unsigned integers. A NaN can
        // change a reordered maximum, so retain the original reduction
        // order for any block containing one.
        const high = @reduce(.Max, maxima);
        if (high <= 0x7f800000) {
            const high_float = @max(0.0, @as(f32, @bitCast(high)));
            if (i == master.len) return high_float;
            to[2 * i ..][0..2].* = sig.both(0) + master[i];
            return @max(high_float, @reduce(.Max, @abs(master[i])));
        }
    }
    const n = channels;
    var peak: f32 = 0;
    @memset(to[0 .. master.len * n], 0);
    const put = struct {
        fn f(from: []const Pair, pair: usize, many: usize, out: []f32, most: *f32) void {
            const c = 2 * pair;
            if (c >= many) return;
            for (from, 0..) |x, i| {
                most.* = @max(most.*, @reduce(.Max, @abs(x)));
                // The last channel may stand alone, and gets both.
                if (c + 1 == many) {
                    out[i * many + c] += (x[0] + x[1]) * 0.5;
                } else {
                    out[i * many + c] += x[0];
                    out[i * many + c + 1] += x[1];
                }
            }
        }
    }.f;
    // A device with fewer channels than the one before plays the master first.
    put(master, if (2 * main < n) main else 0, n, to, &peak);
    if (sides.used == 0) return peak;
    var active = sides.used;
    while (active != 0) : (active &= active - 1) {
        const k = @ctz(active);
        put(sides.data[k][0..master.len], k, n, to, &peak);
    }
    for (to[0 .. master.len * n]) |*y| y.* = std.math.clamp(y.*, -1, 1);
    return peak;
}
/// Nothing downstream can mix a control line into another physical output.
pub fn deliver(self: *Audio, to: []f32) void {
    self.guard(to);
    self.protection.filter(self.rate, self.channels, to);
    if (self.silent) return @memset(to, 0);
    self.cv.insert(self.engine.?, &self.sides, self.channels, to);
}
fn render(context: *anyopaque, _: *u32, stamp: *const Stamp, _: u32, frames: u32, list: ?*Buffers) callconv(.c) i32 {
    if (frames == 0) return 0;
    const self: *Audio = @ptrCast(@alignCast(context));
    const began = clock_gettime_nsec_np(8);
    _ = self.calls.fetchAdd(1, .monotonic);
    const wide: usize = self.channels;
    if (list == null or list.?.count != 1 or list.?.data == null) {
        self.cv.fault.store(true, .release);
        return -50;
    }
    const b = list.?;
    const data = b.data.?;
    if (wide == 0 or wide > max_outputs or b.channels != wide or frames > b.bytes / @sizeOf(f32) / wide) {
        self.cv.fault.store(true, .release);
        @memset(data[0 .. b.bytes / @sizeOf(f32)], 0);
        return -50;
    }
    // Decaying echoes reach numbers so small that the processor slows down.
    if (builtin.cpu.arch == .aarch64) asm volatile ("msr fpcr, %[v]"
        :
        : [v] "r" (@as(u64, 1 << 24)),
    );
    var peak: f32 = 0;
    var done: usize = 0;
    while (done < frames) {
        const n = @min(self.scratch.len, frames - done);
        const part = self.scratch[0..n];
        const engine = self.engine.?;
        const now = Midi.now();
        const heard = if (stamp.flags & 2 != 0) @max(now, stamp.host) else now;
        const offset: u64 = @intFromFloat(@as(f64, @floatFromInt(done)) * self.frame);
        engine.time = .{ .now = now, .heard = heard + offset, .frame = self.frame };
        const main = self.main.load(.monotonic);
        self.sides.main = if (main < self.sides.count) main else 0;
        self.cv.begin(&self.sides, self.rate);
        engine.render(part);
        const to = data[done * wide ..][0 .. n * wide];
        peak = @max(peak, spread(&self.sides, part, self.sides.main, wide, to));
        engine.room.listen(@floatCast(engine.rate), self.sides.main, wide, to);
        self.deliver(to);
        done += n;
    }
    if (self.midi) |m| if (!self.engine.?.outbox.empty() or !self.engine.?.controls.empty() or self.engine.?.lost.load(.acquire)) m.wake();
    if (std.math.isFinite(peak)) _ = self.peak.fetchMax(@intFromFloat(@min(1e9, peak * 1000)), .monotonic);
    self.account(frames, clock_gettime_nsec_np(8) - began);
    return 0;
}

test "performance counters ignore empty and malformed audio buffers" {
    const T = std.testing;
    const a = try Audio.create(T.allocator, 48000);
    defer a.destroy(T.allocator);
    a.channels = 2;
    var flags: u32 = 0;
    const stamp = std.mem.zeroes(Stamp);
    var data = [_]f32{ 1, 2, 3 };
    var b = Buffers{ .channels = 2, .bytes = 2 * @sizeOf(f32), .data = &data };
    try T.expectEqual(0, render(a, &flags, &stamp, 0, 0, null));
    try T.expectEqual(0, render(a, &flags, &stamp, 0, 0, &b));
    try T.expectEqualSlices(f32, &.{ 1, 2, 3 }, &data);
    try T.expect(!a.cv.fault.load(.acquire));
    try T.expectEqual(0, a.calls.load(.monotonic));

    try T.expectEqual(-50, render(a, &flags, &stamp, 0, std.math.maxInt(u32), &b));
    try T.expectEqualSlices(f32, &.{ 0, 0, 3 }, &data);
    try T.expect(a.cv.fault.load(.acquire));
    b.bytes -= 1;
    data = .{ 1, 2, 3 };
    try T.expectEqual(-50, render(a, &flags, &stamp, 0, 1, &b));
    try T.expectEqualSlices(f32, &.{ 0, 2, 3 }, &data);
    b.data = null;
    try T.expectEqual(-50, render(a, &flags, &stamp, 0, 1, &b));
    try T.expectEqual(-50, render(a, &flags, &stamp, 0, 1, null));
    try T.expectEqual(Deadlines{}, a.deadlines());
}

test "performance counters ignore an in-flight publication from before reset" {
    const T = std.testing;
    const a = try Audio.create(T.allocator, 48000);
    defer a.destroy(T.allocator);
    a.account(48, 1000001);
    const old = a.deadlines();
    const old_generation = a.timing.generation.load(.acquire);
    a.clearStats();
    a.timing.publish(old_generation, old);
    try T.expectEqual(Deadlines{}, a.deadlines());
    a.account(48, std.math.maxInt(u64));
    const d = a.deadlines();
    try T.expectEqual(1, d.timed);
    try T.expectEqual(1, d.overruns);
    try T.expectEqual(1, d.longest_streak);
    try T.expectEqual(std.math.maxInt(u32), d.worst_us);
    try T.expectEqual(std.math.maxInt(u32), d.worst_late_us);
}

test "headroom uses the audio duration across unequal callbacks and changes of rate" {
    const T = std.testing;
    const a = try Audio.create(T.allocator, 48000);
    defer a.destroy(T.allocator);
    var room = Headroom{};
    _ = room.sample(0, a.deadlines().work, null);
    a.account(4800, 98_000_000);
    a.account(7200, 90_000_000);
    _ = room.sample(250_000_000, a.deadlines().work, null);
    try T.expectEqual(752, room.rt.?);
    a.pace(96000);
    for (1..4) |i| {
        a.account(24000, 238_000_000);
        _ = room.sample((i + 1) * 250_000_000, a.deadlines().work, null);
    }
    try T.expect(room.full and room.rt.? == 952);
    _ = room.sample(1_250_000_000, null, null);
    try T.expect(!room.full and room.rt == null);
}

test "the last physical pair and routes above 64 do not alias lower outputs" {
    const T = std.testing;
    const sides = try T.allocator.create(sig.Sides);
    defer T.allocator.destroy(sides);
    sides.* = .{ .count = sig.pairs };
    const src: [2]Pair = @splat(.{ 0.25, -0.5 });
    var dest: [2 * max_outputs]f32 = undefined;
    sides.begin(src.len);
    for ([_]usize{ 0, 32, 64, 127 }) |slot| sides.add(slot, &src);
    try T.expectEqual(4, @popCount(sides.used));
    _ = spread(sides, &src, 127, max_outputs, &dest);
    for (0..src.len) |i| {
        const row = dest[i * max_outputs ..][0..max_outputs];
        for (0..sig.pairs) |p| {
            const want: [2]f32 = switch (p) {
                0, 32, 64 => .{ 0.25, -0.5 },
                127 => .{ 0.5, -1 },
                else => .{ 0, 0 },
            };
            try T.expectEqualSlices(f32, &want, row[2 * p ..][0..2]);
        }
    }
    // The output protection filter runs after routing, even on a silent
    // device check. Each mono channel needs its own history.
    var protection = CvOutput.Protection{};
    protection.filter(48000, max_outputs, &dest);
    try T.expectEqual(@as(f32, -1), dest[255]);
    try T.expect(dest[511] > -1 and dest[511] < -0.99);
    try T.expectEqual(@as(f32, 0), dest[509]);
}

test "every pair gets to its own channels, and the master to the ones that were chosen" {
    const expect = std.testing.expect;
    const alloc = std.testing.allocator;
    const s = try alloc.create(sig.Sides);
    defer alloc.destroy(s);
    s.* = .{ .count = 3 };
    s.begin(4);
    const master: [4]Pair = @splat(.{ 0.1, 0.2 });
    var to: [4 * 6]f32 = undefined;
    // Nothing but the master, on the second pair.
    try std.testing.expectApproxEqAbs(0.2, spread(s, &master, 1, 6, &to), 0.0001);
    for (0..4) |i| try std.testing.expectEqualSlices(f32, &.{ 0, 0, 0.1, 0.2, 0, 0 }, to[i * 6 ..][0..6]);
    // Two sounds come to the third pair, and one to that of the master.
    s.at = 0;
    s.add(2, &@as([2]Pair, @splat(.{ 0.25, 0.5 })));
    s.at = 2;
    s.add(2, &@as([2]Pair, @splat(.{ 0.25, 0.75 })));
    s.at = 0;
    s.add(2, &@as([4]Pair, @splat(.{ 0.25, 0.5 })));
    s.add(1, &@as([4]Pair, @splat(.{ 0.4, 0.3 })));
    // There is no such pair.
    s.add(3, &@as([4]Pair, @splat(.{ 1, 1 })));
    try expect(s.used == 0b110 and s.of(3) == null);
    _ = spread(s, &master, 1, 6, &to);
    for (0..4) |i| for ([_]f32{ 0, 0, 0.5, 0.5, 0.5, 1 }, to[i * 6 ..][0..6]) |want, have| try std.testing.expectApproxEqAbs(want, have, 0.0001);
    // One loudspeaker plays both sides. The pair of the master is not there any more.
    _ = spread(s, &master, 1, 1, &to);
    for (to[0..4]) |x| try std.testing.expectApproxEqAbs(0.15, x, 0.0001);
    // Three channels: the last one stands alone.
    _ = spread(s, &master, 0, 3, &to);
    for (0..4) |i| for ([_]f32{ 0.1, 0.2, 0.35 }, to[i * 3 ..][0..3]) |want, have| try std.testing.expectApproxEqAbs(want, have, 0.0001);
    // The next buffer begins without them.
    s.begin(4);
    try expect(s.used == 0 and s.of(2).?[3][0] == 0);
}

test "stereo callback packs pairs and meters unclipped peaks exactly like scalar mixing" {
    const T = std.testing;
    const a = try Audio.create(T.allocator, 48000);
    defer a.destroy(T.allocator);
    a.sides.count = 1;
    var prng = std.Random.DefaultPrng.init(0x11442);
    const random = prng.random();
    // Exercise signed zero, overload, nonfinite samples and all four lane
    // positions. The destination starts four bytes past a SIMD boundary.
    var output: [2 * sig.Sides.room + 2]f32 align(16) = undefined;
    for ([_]usize{ 0, 1, 2, 3, 7, 32, 63, 64, 127, 512, sig.Sides.room }) |n| {
        a.sides.begin(n);
        const src = a.scratch[0..n];
        for (src, 0..) |*x, i| x.* = switch (i % 13) {
            0 => .{ -0.0, -1.5 },
            1 => .{ 0.125, -0.5 },
            2 => .{ @bitCast(@as(u32, 1)), 3.0 },
            else => .{ 2 * random.float(f32) - 1, 2 * random.float(f32) - 1 },
        };
        if (n == 3) src[2] = .{ std.math.nan(f32), -0.5 };
        if (n == 7) src[n - 1] = .{ std.math.inf(f32), -std.math.inf(f32) };
        // A signaling NaN paired with the nominal loudest sample is one
        // case where blindly reordering the floating point maximum fails.
        if (n == 127) src[6] = .{ @bitCast(@as(u32, 0x7f800001)), 127 };
        if (n == 512) @memset(src, .{ @bitCast(@as(u32, 1)), @bitCast(@as(u32, 0x807fffff)) });
        @memset(&output, -33);
        const to = output[1..][0 .. 2 * n];
        const peak = spread(&a.sides, src, 17, 2, to);
        var expected: f32 = 0;
        for (src, 0..) |x, i| {
            expected = @max(expected, @reduce(.Max, @abs(x)));
            inline for (0..2) |k| try T.expectEqual(@as(u32, @bitCast(0.0 + x[k])), @as(u32, @bitCast(to[2 * i + k])));
        }
        try T.expectEqual(expected, peak);
        try T.expectEqual(-33, output[0]);
        try T.expectEqual(-33, output[2 * n + 1]);
    }
    // Adding a direct output at the master must still mix and clamp.
    a.sides.begin(1);
    a.sides.add(0, &.{.{ 0.8, -0.5 }});
    const peak = spread(&a.sides, &.{.{ 0.5, -0.75 }}, 0, 2, output[1..3]);
    try T.expectEqual(@as(f32, 0.8), peak);
    try T.expectEqualSlices(f32, &.{ 1, -1 }, output[1..3]);
}

test "callback sample guard matches scalar IEEE classification including partial vectors" {
    const T = std.testing;
    const a = try Audio.create(T.allocator, 48000);
    defer a.destroy(T.allocator);
    const limits = [_]u32{ 0, 0x80000000, 1, 0x80000001, 0x007fffff, 0x807fffff, 0x00800000, 0x80800000, 0x7f7fffff, 0xff7fffff, 0x7f800000, 0xff800000, 0x7fc00001, 0xff800001 };
    var prng = std.Random.DefaultPrng.init(0x35661);
    const random = prng.random();
    var bad: u32 = 0;
    var tiny: u32 = 0;
    var data: [262]f32 align(16) = undefined;
    for (0..258) |n| {
        const offset = n % 4;
        @memset(&data, -31);
        const samples = data[offset..][0..n];
        var want: [257]u32 = undefined;
        for (samples, 0..) |*x, i| {
            const raw = if (i < limits.len) limits[(i + n) % limits.len] else random.int(u32);
            x.* = @bitCast(raw);
            const exponent = (raw >> 23) & 255;
            const sub = exponent == 0 and raw & 0x7fffff != 0;
            bad += @intFromBool(exponent == 255);
            tiny += @intFromBool(sub);
            want[i] = if (exponent == 255 or sub) 0 else raw;
        }
        a.guard(samples);
        try T.expectEqualSlices(u8, std.mem.sliceAsBytes(want[0..n]), std.mem.sliceAsBytes(samples));
        try T.expectEqual(bad, a.invalid.load(.monotonic));
        try T.expectEqual(tiny, a.subnormal.load(.monotonic));
        if (offset > 0) try T.expectEqual(-31, data[offset - 1]);
        try T.expectEqual(-31, data[offset + n]);
    }
}
