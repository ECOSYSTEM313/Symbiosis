//! Core Audio's default output. It follows the system's choice of device and
//! converts from the rate the engine was opened at.
const std = @import("std");
const builtin = @import("builtin");
const Engine = @import("../rack/engine.zig");
const Midi = @import("midi.zig");
const Pair = @import("../rack/signal.zig").Pair;
const Audio = @This();
const Unit = *anyopaque;
const Description = extern struct { type: u32, subtype: u32, maker: u32, flags: u32 = 0, mask: u32 = 0 };
const Format = extern struct {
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
const Stamp = extern struct { sample: f64, host: u64, speed: f64, word: u64, smpte: [6]u32, flags: u32, reserved: u32 };
const Buffers = extern struct { count: u32, channels: u32, bytes: u32, data: ?[*]f32 };
const Callback = extern struct { run: *const fn (*anyopaque, *u32, *const Stamp, u32, u32, ?*Buffers) callconv(.c) i32, context: *anyopaque };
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
fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}
fn check(status: i32) !void {
    if (status != 0) return error.AudioDevice;
}

unit: Unit,
rate: f64,
engine: ?*Engine = null,
midi: ?*Midi = null,
/// Host ticks per nanosecond.
speed: f64 = 1,
/// Only for tests of the device: everything runs, but nothing is heard.
silent: bool = false,
scratch: [1024]Pair = undefined,
/// Longest share of its deadline that a callback has used, in thousandths.
load: std.atomic.Value(u32) = .init(0),
peak: std.atomic.Value(u32) = .init(0),

pub fn open(alloc: std.mem.Allocator) !*Audio {
    const component = AudioComponentFindNext(null, &.{ .type = code("auou"), .subtype = code("def "), .maker = code("appl") }) orelse return error.AudioDevice;
    var unit: ?Unit = null;
    try check(AudioComponentInstanceNew(component, &unit));
    errdefer _ = AudioComponentInstanceDispose(unit.?);
    var rate: f64 = 0;
    var size: u32 = @sizeOf(f64);
    // The rate on the device's side of the unit.
    if (AudioUnitGetProperty(unit.?, 2, 2, 0, &rate, &size) != 0 or !(rate >= 8000 and rate <= 384000)) rate = 48000;
    try check(AudioUnitSetProperty(unit.?, 8, 1, 0, &Format{ .rate = rate }, @sizeOf(Format)));
    const self = try alloc.create(Audio);
    self.* = .{ .unit = unit.?, .rate = rate };
    return self;
}
pub fn start(self: *Audio, engine: *Engine, midi: ?*Midi) !void {
    self.engine = engine;
    self.midi = midi;
    if (midi) |m| self.speed = m.speed;
    try check(AudioUnitSetProperty(self.unit, 23, 1, 0, &Callback{ .run = &render, .context = self }, @sizeOf(Callback)));
    try check(AudioUnitInitialize(self.unit));
    try check(AudioOutputUnitStart(self.unit));
}
/// Returns once the last callback has finished.
pub fn close(self: *Audio, alloc: std.mem.Allocator) void {
    _ = AudioOutputUnitStop(self.unit);
    _ = AudioUnitUninitialize(self.unit);
    _ = AudioComponentInstanceDispose(self.unit);
    alloc.destroy(self);
}
fn render(context: *anyopaque, _: *u32, stamp: *const Stamp, _: u32, frames: u32, list: ?*Buffers) callconv(.c) i32 {
    const self: *Audio = @ptrCast(@alignCast(context));
    const began = clock_gettime_nsec_np(8);
    // Decaying echoes reach numbers so small that the processor slows down.
    if (builtin.cpu.arch == .aarch64) asm volatile ("msr fpcr, %[v]"
        :
        : [v] "r" (@as(u64, 1 << 24)),
    );
    const data = (list orelse return 0).data orelse return 0;
    var peak: f32 = 0;
    var done: usize = 0;
    while (done < frames) {
        const n = @min(self.scratch.len, frames - done);
        const part = self.scratch[0..n];
        const engine = self.engine.?;
        if (self.midi != null) {
            const frame = 1e9 / self.rate * self.speed;
            const now = Midi.now();
            const heard = if (stamp.flags & 2 != 0) @max(now, stamp.host) else now;
            const offset: u64 = @intFromFloat(@as(f64, @floatFromInt(done)) * frame);
            engine.time = .{ .now = now, .heard = heard + offset, .frame = frame };
        }
        engine.render(part);
        for (part, done..) |x, i| {
            peak = @max(peak, @reduce(.Max, @abs(x)));
            data[2 * i] = if (self.silent) 0 else x[0];
            data[2 * i + 1] = if (self.silent) 0 else x[1];
        }
        done += n;
    }
    if (self.midi) |m| if (!self.engine.?.outbox.empty()) m.wake();
    _ = self.peak.fetchMax(@intFromFloat(peak * 1000), .monotonic);
    const spent: f64 = @floatFromInt(clock_gettime_nsec_np(8) - began);
    _ = self.load.fetchMax(@intFromFloat(@min(1e6, spent * self.rate / (@as(f64, @floatFromInt(frames)) * 1e6))), .monotonic);
    return 0;
}
