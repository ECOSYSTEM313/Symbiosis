//! An Audio Unit, the format that comes with the Mac.
const std = @import("std");
const sig = @import("../signal.zig");
const common = @import("common.zig");
const Label = @import("../label.zig");
const Entry = @import("../plugin.zig").Entry;
const Parameter = common.Parameter;
const Desk = common.Desk;
const Unit = @This();

pub const Handle = *anyopaque;
const Component = *anyopaque;
const Ref = *anyopaque;
const Description = extern struct { type: u32, subtype: u32, maker: u32, flags: u32 = 0, mask: u32 = 0 };
const Format = extern struct { rate: f64, id: u32 = code("lpcm"), flags: u32 = 1 | 8 | 32, packet_bytes: u32 = 4, packet_frames: u32 = 1, frame_bytes: u32 = 4, channels: u32, bits: u32 = 32, reserved: u32 = 0 };
const Stamp = extern struct { sample: f64, host: u64 = 0, speed: f64 = 0, word: u64 = 0, smpte: [6]u32 = @splat(0), flags: u32 = 1, reserved: u32 = 0 };
const Buffer = extern struct { channels: u32 = 1, bytes: u32, data: ?[*]f32 };
const Buffers = extern struct { count: u32, list: [2]Buffer };
const Callback = extern struct { run: ?*const fn (*Unit, *u32, *const Stamp, u32, u32, ?*Buffers) callconv(.c) i32, context: *Unit };
const Info = extern struct { name: [52]u8, unit_name: ?Ref, clump: u32, cf_name: ?Ref, unit: u32, min: f32, max: f32, initial: f32, flags: u32 };
const Said = extern struct { id: u32, value: *const f32, text: ?Ref };
const Host = extern struct {
    context: *Unit,
    beat: *const fn (*Unit, ?*f64, ?*f64) callconv(.c) i32 = &tellBeat,
    bar: *const fn (*Unit, ?*u32, ?*f32, ?*u32, ?*f64) callconv(.c) i32 = &tellBar,
    transport: *const fn (*Unit, ?*u8, ?*u8, ?*f64, ?*u8, ?*f64, ?*f64) callconv(.c) i32 = &tellTransport,
    transport2: *const fn (*Unit, ?*u8, ?*u8, ?*u8, ?*f64, ?*u8, ?*f64, ?*f64) callconv(.c) i32 = &tellTransport2,
};
const Address = extern struct { unit: Handle, id: u32, scope: u32 = 0, element: u32 = 0 };

extern fn AudioComponentFindNext(after: ?Component, d: *const Description) ?Component;
extern fn AudioComponentGetDescription(c: Component, out: *Description) i32;
extern fn AudioComponentCopyName(c: Component, out: *?Ref) i32;
extern fn AudioComponentInstanceNew(c: Component, out: *?Handle) i32;
extern fn AudioComponentInstanceDispose(u: Handle) i32;
extern fn AudioUnitInitialize(u: Handle) i32;
extern fn AudioUnitUninitialize(u: Handle) i32;
extern fn AudioUnitSetProperty(u: Handle, id: u32, scope: u32, element: u32, data: *const anyopaque, size: u32) i32;
extern fn AudioUnitGetProperty(u: Handle, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) i32;
extern fn AudioUnitGetPropertyInfo(u: Handle, id: u32, scope: u32, element: u32, size: ?*u32, writable: ?*u8) i32;
extern fn AudioUnitSetParameter(u: Handle, id: u32, scope: u32, element: u32, value: f32, offset: u32) i32;
extern fn AudioUnitGetParameter(u: Handle, id: u32, scope: u32, element: u32, value: *f32) i32;
extern fn AudioUnitRender(u: Handle, flags: *u32, stamp: *const Stamp, bus: u32, frames: u32, out: *Buffers) i32;
extern fn MusicDeviceMIDIEvent(u: Handle, status: u32, a: u32, b: u32, offset: u32) i32;
extern fn AUParameterListenerNotify(listener: ?Ref, object: ?*anyopaque, parameter: *const Address) i32;
extern fn CFRelease(r: Ref) void;
extern fn CFGetTypeID(r: Ref) usize;
extern fn CFDictionaryGetTypeID() usize;
extern fn CFStringGetCString(s: Ref, out: [*]u8, size: isize, encoding: u32) u8;
extern fn CFDataCreate(alloc: ?Ref, bytes: [*]const u8, n: isize) ?Ref;
extern fn CFDataGetBytePtr(d: Ref) [*]const u8;
extern fn CFDataGetLength(d: Ref) isize;
extern fn CFArrayGetCount(list: Ref) isize;
extern fn CFArrayGetValueAtIndex(list: Ref, i: isize) ?*const Preset;
extern fn CFPropertyListCreateData(alloc: ?Ref, list: Ref, format: isize, options: usize, e: ?*?Ref) ?Ref;
extern fn CFPropertyListCreateWithData(alloc: ?Ref, data: Ref, options: usize, format: ?*isize, e: ?*?Ref) ?Ref;

pub fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}
const property = struct {
    const state = 0;
    const parameters = 3;
    const parameter = 4;
    const format = 8;
    const elements = 11;
    const latency = 12;
    const longest = 14;
    const presets = 24;
    const preset = 36;
    const input = 23;
    const host = 27;
    const text = 33;
    const offline = 37;
    const names = 30;
    const midi_out = 48;
};
const scope = struct {
    const global = 0;
    const input = 1;
    const output = 2;
};
fn labelOf(r: Ref) Label {
    var buf: [512]u8 = undefined;
    if (CFStringGetCString(r, &buf, buf.len, 0x08000100) == 0) return .{};
    return .from(std.mem.sliceTo(&buf, 0));
}
/// What names a unit on any computer.
pub const Id = struct { type: u32, subtype: u32, maker: u32 };

/// Adds everything that is installed and makes or changes sounds or notes, without
/// loading any. What only mixes, pans, converts or plays to a speaker is no part of a rack.
pub fn list(alloc: std.mem.Allocator, all: *std.ArrayList(Entry)) !void {
    for ([_]u32{ code("aumu"), code("augn"), code("aumi"), code("aumf"), code("aufx") }) |t| {
        var c: ?Component = null;
        while (true) {
            c = AudioComponentFindNext(c, &.{ .type = t, .subtype = 0, .maker = 0 }) orelse break;
            var d: Description = undefined;
            if (AudioComponentGetDescription(c.?, &d) != 0) continue;
            // These can only be loaded in a way that lets the caller go on meanwhile.
            if (d.flags & 8 != 0) continue;
            // Apple's own generators wait for a program that hands them files or words.
            if (d.type == code("augn") and d.maker == code("appl")) continue;
            const whole = nameOf(c.?);
            const cut = std.mem.find(u8, whole.text(), ": ");
            try all.append(alloc, .{
                .id = .{ .unit = .{ .type = d.type, .subtype = d.subtype, .maker = d.maker } },
                .sort = if (t == code("aumu") or t == code("augn")) .instrument else if (t == code("aumi")) .player else .effect,
                .maker = .from(if (cut) |i| whole.text()[0..i] else ""),
                .name = .from(if (cut) |i| whole.text()[i + 2 ..] else whole.text()),
            });
        }
    }
}
fn nameOf(c: Component) Label {
    var r: ?Ref = null;
    if (AudioComponentCopyName(c, &r) != 0) return .{};
    defer if (r) |x| CFRelease(x);
    return if (r) |x| labelOf(x) else .{};
}
fn get(u: Handle, id: u32, s: u32, out: anytype) !void {
    var size: u32 = @sizeOf(@TypeOf(out.*));
    if (AudioUnitGetProperty(u, id, s, 0, @ptrCast(out), &size) != 0) return error.Plugin;
}
fn put(u: Handle, id: u32, s: u32, v: anytype) !void {
    try putAt(u, id, s, 0, v);
}
fn putAt(u: Handle, id: u32, s: u32, element: u32, v: anytype) !void {
    if (AudioUnitSetProperty(u, id, s, element, @ptrCast(v), @sizeOf(@TypeOf(v.*))) != 0) return error.Plugin;
}

alloc: std.mem.Allocator,
desk: *Desk,
handle: Handle,
/// What it calls itself.
name: Label,
ins: u32 = 0,
outs: u32 = 0,
/// It has a second input, which listens to the side, and that is switched on.
side: bool = false,
plugs: common.Plugs = .{},
/// What has a jack of its own besides those, one for each element.
buses: common.Buses = .{},
/// Channels of each output after the first.
wide: [common.more_outs]u8 = @splat(2),
/// Frames by which its sound comes out late, and what it said when it was
/// asked last.
late: u32 = 0,
said: u32 = 0,
/// After a failed restart it stays silent.
up: bool = false,
hears: bool,
/// Shared with the module, which frees them.
parameters: []const Parameter = &.{},
/// Settings whose values are words.
worded: std.DynamicBitSetUnmanaged = .{},
/// Frames that it has rendered.
sample: f64 = 0,

/// Main thread, like everything here that does not say otherwise.
pub fn open(alloc: std.mem.Allocator, id: Id, desk: *Desk) !*Unit {
    const c = AudioComponentFindNext(null, &.{ .type = id.type, .subtype = id.subtype, .maker = id.maker }) orelse return error.PluginMissing;
    var made: ?Handle = null;
    if (AudioComponentInstanceNew(c, &made) != 0) return error.Plugin;
    const u = made orelse return error.Plugin;
    errdefer _ = AudioComponentInstanceDispose(u);
    const x = try alloc.create(Unit);
    errdefer alloc.destroy(x);
    const whole = nameOf(c);
    x.* = .{
        .alloc = alloc,
        .desk = desk,
        .handle = u,
        .name = .from(if (std.mem.find(u8, whole.text(), ": ")) |i| whole.text()[i + 2 ..] else whole.text()),
        .hears = id.type != code("aufx") and id.type != code("augn"),
    };
    if (id.type == code("aumf") or id.type == code("aufx")) {
        get(u, property.elements, scope.input, &x.ins) catch {
            x.ins = 1;
        };
        x.side = x.ins > 1;
        for (2..@max(2, @min(x.ins, 64))) |i| _ = x.buses.add(true, x.called(scope.input, i), 0, 2);
        x.ins = @min(x.ins, 1);
    }
    // Stereo if it can, or else mono.
    x.outs = for ([_]u32{ 2, 1 }) |n| {
        const f = Format{ .rate = desk.rate, .channels = n };
        if (x.ins > 0) put(u, property.format, scope.input, &f) catch continue;
        put(u, property.format, scope.output, &f) catch continue;
        break n;
        // One that only gives notes may have no sound at all.
    } else if (id.type == code("aumi")) 0 else return error.Plugin;
    if (x.ins > 0) x.ins = x.outs;
    var many: u32 = 1;
    get(u, property.elements, scope.output, &many) catch {};
    for (1..@max(1, @min(many, 64))) |i| {
        if (i > common.more_outs) break;
        const n: u8 = for ([_]u8{ 2, 1 }) |n| {
            putAt(u, property.format, scope.output, @intCast(i), &Format{ .rate = desk.rate, .channels = n }) catch continue;
            break n;
        } else break;
        x.wide[x.buses.add(false, x.called(scope.output, i), 0, n).?] = n;
    }
    try put(u, property.longest, scope.global, &@as(u32, 512));
    if (x.ins > 0) try put(u, property.input, scope.input, &Callback{ .run = &feed, .context = x });
    // Not every unit asks where the song is.
    put(u, property.host, scope.global, &Host{ .context = x }) catch {};
    put(u, property.midi_out, scope.global, &Speaker{ .context = x }) catch {};
    if (desk.offline) put(u, property.offline, scope.global, &@as(u32, 1)) catch {};
    x.up = AudioUnitInitialize(u) == 0;
    if (!x.up) return error.Plugin;
    x.late = x.latency();
    return x;
}
/// What an input or an output is called, if it has a name.
fn called(x: *const Unit, s: u32, element: usize) Label {
    var r: ?Ref = null;
    var size: u32 = @sizeOf(?Ref);
    if (AudioUnitGetProperty(x.handle, property.names, s, @intCast(element), @ptrCast(&r), &size) != 0) return .{};
    const name = r orelse return .{};
    defer CFRelease(name);
    return labelOf(name);
}
fn latency(x: *const Unit) u32 {
    var seconds: f64 = 0;
    get(x.handle, property.latency, scope.global, &seconds) catch return 0;
    return common.latency(seconds * x.desk.rate, x.desk.rate);
}
pub fn close(x: *Unit) void {
    if (x.up) _ = AudioUnitUninitialize(x.handle);
    _ = AudioComponentInstanceDispose(x.handle);
    x.worded.deinit(x.alloc);
    x.alloc.destroy(x);
}
/// The parameters that a knob can turn. They belong to the caller, and stay
/// until the unit is closed.
pub fn survey(x: *Unit) ![]Parameter {
    const u = x.handle;
    var out: std.ArrayList(Parameter) = .empty;
    errdefer out.deinit(x.alloc);
    var size: u32 = 0;
    if (AudioUnitGetPropertyInfo(u, property.parameters, scope.global, 0, &size, null) != 0 or size == 0) return out.toOwnedSlice(x.alloc);
    const ids = try x.alloc.alloc(u32, size / 4);
    defer x.alloc.free(ids);
    if (AudioUnitGetProperty(u, property.parameters, scope.global, 0, ids.ptr, &size) != 0) return out.toOwnedSlice(x.alloc);
    try x.worded.resize(x.alloc, ids.len, false);
    for (ids[0..@min(ids.len, size / 4)]) |id| {
        var info: Info = undefined;
        var n: u32 = @sizeOf(Info);
        if (AudioUnitGetProperty(u, property.parameter, scope.global, id, &info, &n) != 0) continue;
        const named = info.flags & 1 << 27 != 0;
        const label: Label = if (named and info.cf_name != null) labelOf(info.cf_name.?) else .from(std.mem.sliceTo(&info.name, 0));
        if (named and info.flags & 1 << 4 != 0) if (info.cf_name) |r| CFRelease(r);
        const readable = info.flags & 1 << 30 != 0;
        const writable = info.flags & 1 << 31 != 0;
        const meter = info.flags & 1 << 15 != 0;
        if (!readable or !(info.max > info.min) or !std.math.isFinite(info.max - info.min)) continue;
        if (info.flags & 1 << 21 != 0) x.worded.set(out.items.len);
        const log = info.flags & 1 << 22 != 0 and info.min > 0;
        // Counted things and switches go in whole steps.
        const counted = (info.unit == 1 or info.unit == 2) and info.max - info.min <= 1000;
        try out.append(x.alloc, .{ .id = id, .min = info.min, .max = info.max, .log = log, .steps = if (counted and !log) @intFromFloat(@round(info.max - info.min)) else 0, .name = label, .reads = !writable or meter });
    }
    const all = try out.toOwnedSlice(x.alloc);
    x.parameters = all;
    return all;
}
/// Any thread.
pub fn value(x: *const Unit, i: usize) f32 {
    var v: f32 = 0;
    _ = AudioUnitGetParameter(x.handle, x.parameters[i].id, scope.global, 0, &v);
    return v;
}
/// Audio thread.
pub fn set(x: *Unit, i: usize, v: f32) void {
    _ = AudioUnitSetParameter(x.handle, x.parameters[i].id, scope.global, 0, v, 0);
}
/// The unit's window shows what a knob did.
pub fn tell(x: *Unit, i: usize) void {
    _ = AUParameterListenerNotify(null, null, &.{ .unit = x.handle, .id = x.parameters[i].id });
}
/// A value in the unit's own words, if it has any.
pub fn says(x: *const Unit, i: usize, v: f32) Label {
    if (!x.worded.isSet(i)) return .{};
    var said = Said{ .id = x.parameters[i].id, .value = &v, .text = null };
    get(x.handle, property.text, scope.global, &said) catch return .{};
    const r = said.text orelse return .{};
    defer CFRelease(r);
    return labelOf(r);
}
/// Audio thread, just before the block is rendered, and in the order of time.
pub fn note(x: *Unit, on: bool, pitch: u7, velocity: u7, time: u32) void {
    x.memberNote(on, pitch, velocity, time, .{});
}
pub fn memberNote(x: *Unit, on: bool, pitch: u7, velocity: u7, time: u32, member: @import("midi").Mpe.Member) void {
    x.desk.record(member, on, time);
    _ = MusicDeviceMIDIEvent(x.handle, @as(u32, if (on) 0x90 else 0x80) | member.channel, pitch, if (on) @max(1, velocity) else velocity, time);
}
pub fn bend(x: *Unit, t: *const sig.Turn, time: u32) void {
    const m = t.message(0);
    _ = MusicDeviceMIDIEvent(x.handle, m[0], m[1], m[2], time);
}
/// Audio thread. False if nothing came out.
pub fn run(x: *Unit, frames: usize) bool {
    defer x.desk.finishBlock();
    const d = x.desk;
    if (!x.up) return false;
    const bytes: u32 = @intCast(frames * 4);
    var buffers = Buffers{ .count = x.outs, .list = .{ .{ .bytes = bytes, .data = &d.output[0] }, .{ .bytes = bytes, .data = &d.output[1] } } };
    var flags: u32 = 0;
    const ok = AudioUnitRender(x.handle, &flags, &.{ .sample = x.sample }, 0, @intCast(frames), &buffers) == 0;
    if (!ok) {
        x.sample += @floatFromInt(frames);
        return false;
    }
    // A unit may answer in memory of its own.
    for (0..2) |c| {
        const source = if (x.outs == 0) null else buffers.list[@min(c, x.outs - 1)].data;
        if (source == null) @memset(d.output[c][0..frames], 0) else if (source.? != &d.output[c]) @memcpy(d.output[c][0..frames], source.?[0..frames]);
    }
    // The others are asked for the same frames, as long as somebody listens.
    for (0..x.buses.out_count) |j| {
        const to = &d.more_out[j];
        if (!x.plugs.out(j)) continue;
        const n = x.wide[j];
        var more = Buffers{ .count = n, .list = .{ .{ .bytes = bytes, .data = &to[0] }, .{ .bytes = bytes, .data = &to[1] } } };
        flags = 0;
        const fine = AudioUnitRender(x.handle, &flags, &.{ .sample = x.sample }, @intCast(j + 1), @intCast(frames), &more) == 0;
        for (0..2) |c| {
            const source = more.list[@min(c, n - 1)].data;
            if (!fine or source == null) @memset(to[c][0..frames], 0) else if (source.? != &to[c]) @memcpy(to[c][0..frames], source.?[0..frames]);
        }
    }
    x.sample += @floatFromInt(frames);
    return true;
}
/// This has nothing to do for a unit.
pub fn rest(_: *Unit) void {}
/// Several times a second. A unit may be later than before at any time. True if
/// it is, and has settled there.
pub fn tick(x: *Unit) bool {
    const before = x.said;
    x.said = x.latency();
    return x.said == before and x.said != x.late;
}
/// While it rests. Cables came or went, or it only comes earlier or later than before.
pub fn restart(x: *Unit, plugs: common.Plugs) void {
    const u = x.handle;
    defer x.late = x.latency();
    const old = x.plugs;
    x.plugs = plugs;
    if (x.up and plugs.ins == old.ins) return;
    if (x.up) _ = AudioUnitUninitialize(u);
    for (0..x.buses.in_count + @intFromBool(x.side)) |i| {
        const on = plugs.ins >> @intCast(i) & 1 != 0;
        if (on == (old.ins >> @intCast(i) & 1 != 0)) continue;
        const element: u32 = @intCast(i + 1);
        if (on) for ([_]u32{ 2, 1 }) |n| {
            putAt(u, property.format, scope.input, element, &Format{ .rate = x.desk.rate, .channels = n }) catch continue;
            break;
        };
        putAt(u, property.input, scope.input, element, &Callback{ .run = if (on) &feed else null, .context = x }) catch {};
    }
    x.up = AudioUnitInitialize(u) == 0;
}
/// Whether it has to rest because of a cable that came or went.
pub fn minds(x: *const Unit, a: common.Plugs, b: common.Plugs) bool {
    return x.side and a.side() != b.side() or a.ins >> 1 != b.ins >> 1 or a.outs != b.outs;
}
/// Everything the unit wants to have saved.
const Preset = extern struct { number: i32 = 0, name: ?Ref = null };
fn factory(x: *const Unit) ?Ref {
    var list_: ?Ref = null;
    get(x.handle, property.presets, scope.global, &list_) catch return null;
    return list_;
}
/// Adds what the presets that it comes with are called.
pub fn programs(x: *const Unit, alloc: std.mem.Allocator, out: *std.ArrayList(Label)) !void {
    const all = x.factory() orelse return;
    defer CFRelease(all);
    for (0..@intCast(@max(0, @min(CFArrayGetCount(all), 4096)))) |i| {
        const p = CFArrayGetValueAtIndex(all, @intCast(i));
        try out.append(alloc, if (p) |y| (if (y.name) |n| labelOf(n) else .{}) else .{});
    }
}
pub fn program(x: *Unit, i: usize) !void {
    const all = x.factory() orelse return error.Plugin;
    defer CFRelease(all);
    if (i >= CFArrayGetCount(all)) return error.Plugin;
    const p = CFArrayGetValueAtIndex(all, @intCast(i)) orelse return error.Plugin;
    try put(x.handle, property.preset, scope.global, p);
}
pub fn save(x: *const Unit, alloc: std.mem.Allocator) ![]u8 {
    var state: ?Ref = null;
    get(x.handle, property.state, scope.global, &state) catch {
        var size: u32 = 0;
        if (AudioUnitGetPropertyInfo(x.handle, property.state, scope.global, 0, &size, null) != 0) return &.{};
        return error.PluginState;
    };
    const s = state orelse return error.PluginState;
    defer CFRelease(s);
    const data = CFPropertyListCreateData(null, s, 200, 0, null) orelse return error.PluginState;
    defer CFRelease(data);
    return alloc.dupe(u8, CFDataGetBytePtr(data)[0..@intCast(CFDataGetLength(data))]);
}
pub fn restore(x: *Unit, state: []const u8) !void {
    const data = CFDataCreate(null, state.ptr, @intCast(state.len)) orelse return error.OutOfMemory;
    defer CFRelease(data);
    const s = CFPropertyListCreateWithData(null, data, 0, null, null) orelse return error.NoPreset;
    defer CFRelease(s);
    if (CFGetTypeID(s) != CFDictionaryGetTypeID()) return error.NoPreset;
    put(x.handle, property.state, scope.global, &s) catch return error.PluginState;
}

fn feed(x: *Unit, _: *u32, _: *const Stamp, element: u32, frames: u32, data: ?*Buffers) callconv(.c) i32 {
    const to_unit = data orelse return -50;
    if (frames > sig.block) return -10874;
    if (element > 1 + common.more_ins) return -10877;
    const input = if (element == 0) &x.desk.input else if (element == 1) &x.desk.side else &x.desk.more_in[element - 2];
    for (0..@min(to_unit.count, 2)) |c| {
        const b = &to_unit.list[c];
        b.bytes = frames * 4;
        if (to_unit.count == 1) Desk.mono(input, (b.data orelse return -50)[0..frames]) else if (b.data) |to| @memcpy(to[0..frames], input[c][0..frames]) else b.data = &input[c];
    }
    return 0;
}
/// Notes and wheels that the unit plays itself.
const Speaker = extern struct { run: *const fn (*Unit, *const Stamp, u32, *const Packets) callconv(.c) i32 = &spoken, context: *Unit };
const Packets = extern struct { count: u32, first: [4]u8 align(4) };
/// Each one is eight bytes of time and two for its length, and then the bytes themselves.
/// On newer Macs the next one begins where a number of four bytes may.
fn spoken(x: *Unit, _: *const Stamp, _: u32, list_: *const Packets) callconv(.c) i32 {
    var at: [*]const u8 = &list_.first;
    for (0..list_.count) |_| {
        const time = std.mem.readInt(u64, at[0..8], .native);
        const n = std.mem.readInt(u16, at[8..10], .native);
        const bytes = at[10..][0..n];
        // Here a time is a frame of the block.
        const frame: u32 = @intCast(@min(time, sig.block - 1));
        var i: usize = 0;
        while (i < n) {
            const long: usize = switch (bytes[i]) {
                0x80...0xbf, 0xe0...0xef => 3,
                0xc0...0xdf => 2,
                // The rest is nothing that a cable carries.
                else => break,
            };
            if (i + long > n) break;
            x.desk.message(.{ bytes[i], bytes[i + 1], if (long == 3) bytes[i + 2] else 0 }, frame);
            i += long;
        }
        at = @ptrFromInt(std.mem.alignForward(usize, @intFromPtr(at) + 10 + n, if (@import("builtin").cpu.arch == .aarch64) 4 else 1));
    }
    return 0;
}
fn tellBeat(x: *Unit, beat: ?*f64, tempo: ?*f64) callconv(.c) i32 {
    if (beat) |to| to.* = x.desk.beat.load(.monotonic);
    if (tempo) |to| to.* = x.desk.tempo.load(.monotonic);
    return 0;
}
fn tellBar(x: *Unit, next: ?*u32, upper: ?*f32, lower: ?*u32, start: ?*f64) callconv(.c) i32 {
    const beat = x.desk.beat.load(.monotonic);
    const music = x.desk.musical.get();
    if (next) |to| {
        const bpm = @max(1, x.desk.tempo.load(.monotonic));
        to.* = @intFromFloat(@round((@ceil(beat) - beat) * 60 * x.desk.rate / bpm));
    }
    if (upper) |to| to.* = @floatFromInt(music.upper);
    if (lower) |to| to.* = music.lower;
    if (start) |to| to.* = music.bar;
    return 0;
}
fn tellTransport(x: *Unit, playing: ?*u8, changed: ?*u8, sample: ?*f64, cycling: ?*u8, start: ?*f64, end: ?*f64) callconv(.c) i32 {
    return tellTransport2(x, playing, null, changed, sample, cycling, start, end);
}
fn tellTransport2(x: *Unit, playing: ?*u8, recording: ?*u8, changed: ?*u8, sample: ?*f64, cycling: ?*u8, start: ?*f64, end: ?*f64) callconv(.c) i32 {
    const d = x.desk;
    if (playing) |to| to.* = @intFromBool(d.playing.load(.monotonic));
    const music = d.musical.get();
    if (recording) |to| to.* = @intFromBool(music.recording);
    if (changed) |to| to.* = @intFromBool(d.changed.load(.monotonic));
    if (sample) |to| to.* = d.second.load(.monotonic) * d.rate;
    if (cycling) |to| to.* = @intFromBool(music.end > music.start);
    if (start) |to| to.* = music.start;
    if (end) |to| to.* = music.end;
    return 0;
}
