//! Runs an Audio Unit from another maker as a module of the rack.
//!
//! The main thread loads and frees the unit and talks to its window. The audio
//! thread renders it. Eight knobs of the panel point at parameters of the unit,
//! and follow when those are moved in the unit's own window. If the unit is not
//! installed, the module keeps its place and everything that was saved with it.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Pair = sig.Pair;
const both = sig.both;
const Atomic = std.atomic.Value;
const Plugin = @This();

pub const Unit = *anyopaque;
pub const Component = *anyopaque;
const Ref = *anyopaque;
const Description = extern struct { type: u32, subtype: u32, maker: u32, flags: u32 = 0, mask: u32 = 0 };
const Format = extern struct { rate: f64, id: u32 = code("lpcm"), flags: u32 = 1 | 8 | 32, packet_bytes: u32 = 4, packet_frames: u32 = 1, frame_bytes: u32 = 4, channels: u32, bits: u32 = 32, reserved: u32 = 0 };
const Stamp = extern struct { sample: f64, host: u64 = 0, speed: f64 = 0, word: u64 = 0, smpte: [6]u32 = @splat(0), flags: u32 = 1, reserved: u32 = 0 };
const Buffer = extern struct { channels: u32 = 1, bytes: u32, data: ?[*]f32 };
const Buffers = extern struct { count: u32, list: [2]Buffer };
const Callback = extern struct { run: *const fn (*Plugin, *u32, *const Stamp, u32, u32, ?*Buffers) callconv(.c) i32, context: *Plugin };
const Info = extern struct { name: [52]u8, unit_name: ?Ref, clump: u32, cf_name: ?Ref, unit: u32, min: f32, max: f32, initial: f32, flags: u32 };
const Host = extern struct {
    context: *Plugin,
    beat: *const fn (*Plugin, ?*f64, ?*f64) callconv(.c) i32 = &tellBeat,
    bar: *const fn (*Plugin, ?*u32, ?*f32, ?*u32, ?*f64) callconv(.c) i32 = &tellBar,
    transport: *const fn (*Plugin, ?*u8, ?*u8, ?*f64, ?*u8, ?*f64, ?*f64) callconv(.c) i32 = &tellTransport,
    transport2: *const fn (*Plugin, ?*u8, ?*u8, ?*u8, ?*f64, ?*u8, ?*f64, ?*f64) callconv(.c) i32 = &tellTransport2,
};
const Address = extern struct { unit: Unit, id: u32, scope: u32 = 0, element: u32 = 0 };

extern fn AudioComponentFindNext(after: ?Component, d: *const Description) ?Component;
extern fn AudioComponentGetDescription(c: Component, out: *Description) i32;
extern fn AudioComponentCopyName(c: Component, out: *?Ref) i32;
extern fn AudioComponentInstanceNew(c: Component, out: *?Unit) i32;
extern fn AudioComponentInstanceDispose(u: Unit) i32;
extern fn AudioUnitInitialize(u: Unit) i32;
extern fn AudioUnitUninitialize(u: Unit) i32;
extern fn AudioUnitSetProperty(u: Unit, id: u32, scope: u32, element: u32, data: *const anyopaque, size: u32) i32;
extern fn AudioUnitGetProperty(u: Unit, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) i32;
extern fn AudioUnitGetPropertyInfo(u: Unit, id: u32, scope: u32, element: u32, size: ?*u32, writable: ?*u8) i32;
extern fn AudioUnitSetParameter(u: Unit, id: u32, scope: u32, element: u32, value: f32, offset: u32) i32;
extern fn AudioUnitGetParameter(u: Unit, id: u32, scope: u32, element: u32, value: *f32) i32;
extern fn AudioUnitRender(u: Unit, flags: *u32, stamp: *const Stamp, bus: u32, frames: u32, out: *Buffers) i32;
extern fn MusicDeviceMIDIEvent(u: Unit, status: u32, a: u32, b: u32, offset: u32) i32;
extern fn AUParameterListenerNotify(listener: ?Ref, object: ?*anyopaque, parameter: *const Address) i32;
extern fn CFRelease(r: Ref) void;
extern fn CFGetTypeID(r: Ref) usize;
extern fn CFDictionaryGetTypeID() usize;
extern fn CFStringGetCString(s: Ref, out: [*]u8, size: isize, encoding: u32) u8;
extern fn CFDataCreate(alloc: ?Ref, bytes: [*]const u8, n: isize) ?Ref;
extern fn CFDataGetBytePtr(d: Ref) [*]const u8;
extern fn CFDataGetLength(d: Ref) isize;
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
    const longest = 14;
    const input = 23;
    const host = 27;
};
const scope = struct {
    const global = 0;
    const input = 1;
    const output = 2;
};

/// A name that fits on a panel. Text from a unit may be anything.
pub const Label = struct {
    bytes: [96]u8 = undefined,
    len: usize = 0,
    fn from(str: []const u8) Label {
        var l = Label{};
        if (!std.unicode.utf8ValidateSlice(str)) return l;
        var it = std.unicode.Utf8View.initUnchecked(str).iterator();
        while (it.nextCodepointSlice()) |c| {
            if (c.len == 1 and c[0] < ' ') continue;
            if (l.len + c.len > l.bytes.len) break;
            @memcpy(l.bytes[l.len..][0..c.len], c);
            l.len += c.len;
        }
        return l;
    }
    fn fromRef(r: Ref) Label {
        var buf: [512]u8 = undefined;
        if (CFStringGetCString(r, &buf, buf.len, 0x08000100) == 0) return .{};
        return .from(std.mem.sliceTo(&buf, 0));
    }
    pub fn text(l: *const Label) []const u8 {
        return l.bytes[0..l.len];
    }
};
/// What names a unit on any computer.
pub const Id = struct {
    type: u32,
    subtype: u32,
    maker: u32,
    pub fn instrument(id: Id) bool {
        return id.type == code("aumu");
    }
};
/// An installed unit.
pub const Entry = struct {
    id: Id,
    maker: Label,
    name: Label,
    /// Every word of the search is somewhere in the name or the maker.
    pub fn matches(e: *const Entry, search: []const u8) bool {
        var words = std.mem.tokenizeScalar(u8, search, ' ');
        while (words.next()) |w| {
            if (std.ascii.findIgnoreCase(e.name.text(), w) == null and std.ascii.findIgnoreCase(e.maker.text(), w) == null) return false;
        }
        return true;
    }
};
/// Every effect and instrument that is installed, without loading any.
pub fn list(alloc: std.mem.Allocator) ![]Entry {
    var all: std.ArrayList(Entry) = .empty;
    errdefer all.deinit(alloc);
    for ([_]u32{ code("aumu"), code("aumf"), code("aufx") }) |t| {
        var c: ?Component = null;
        while (true) {
            c = AudioComponentFindNext(c, &.{ .type = t, .subtype = 0, .maker = 0 }) orelse break;
            var d: Description = undefined;
            if (AudioComponentGetDescription(c.?, &d) != 0) continue;
            // These can only be loaded in a way that lets the caller go on meanwhile.
            if (d.flags & 8 != 0) continue;
            const whole = nameOf(c.?);
            const at = std.mem.find(u8, whole.text(), ": ");
            try all.append(alloc, .{
                .id = .{ .type = d.type, .subtype = d.subtype, .maker = d.maker },
                .maker = .from(if (at) |i| whole.text()[0..i] else ""),
                .name = .from(if (at) |i| whole.text()[i + 2 ..] else whole.text()),
            });
        }
    }
    std.mem.sort(Entry, all.items, {}, struct {
        fn before(_: void, a: Entry, b: Entry) bool {
            const o = std.ascii.orderIgnoreCase(a.maker.text(), b.maker.text());
            return if (o == .eq) std.ascii.lessThanIgnoreCase(a.name.text(), b.name.text()) else o == .lt;
        }
    }.before);
    return all.toOwnedSlice(alloc);
}
fn nameOf(c: Component) Label {
    var r: ?Ref = null;
    if (AudioComponentCopyName(c, &r) != 0) return .{};
    defer if (r) |x| CFRelease(x);
    return if (r) |x| .fromRef(x) else .{};
}

pub const knobs = 8;
/// The first two knobs also have a jack.
pub const jacks = 2;
/// Where they begin among the module's own settings.
pub const first_knob = 4;
pub const full = 1000;
pub const params = blk: {
    var a: [first_knob + knobs]Module.Param = undefined;
    a[0] = .{ .name = "MIX", .initial = 100 };
    a[1] = .{ .name = "LEVEL", .max = 200, .initial = 100 };
    a[2] = .{ .name = "CV 1 AMT", .min = -100, .initial = 50 };
    a[3] = .{ .name = "CV 2 AMT", .min = -100, .initial = 50 };
    for (a[first_knob..], 0..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("KNOB {d}", .{i + 1}), .max = full, .initial = 0 };
    break :blk a;
};

pub const Parameter = struct {
    id: u32,
    min: f32,
    max: f32,
    log: bool,
    name: Label,
    fn at(p: *const Parameter, f: f32) f32 {
        return if (p.log) p.min * std.math.pow(f32, p.max / p.min, f) else p.min + f * (p.max - p.min);
    }
    /// As a position of the knob.
    pub fn knob(p: *const Parameter, v: f32) i32 {
        if (!std.math.isFinite(v)) return 0;
        const f = if (p.log) @log(@max(v, p.min) / p.min) / @log(p.max / p.min) else (v - p.min) / (p.max - p.min);
        return @intFromFloat(@round(std.math.clamp(f, 0, 1) * full));
    }
};

alloc: std.mem.Allocator,
// Main thread, and fixed once the module plays.
unit: ?Unit = null,
id: ?Id = null,
name: Label = .{},
parameters: []Parameter = &.{},
/// The state of a unit that is missing, as it was saved.
kept: []u8 = &.{},
/// What the knobs of a missing unit pointed at.
missed: [knobs]?u32 = @splat(null),
rate: f64 = 48000,
ins: u32 = 0,
outs: u32 = 0,
hears_notes: bool = false,
/// Main thread: the knob that waits for a parameter to move, and where all of
/// them were when it began to wait.
learning: ?usize = null,
before: []f32 = &.{},
/// Main thread: what the unit's window last heard about.
told: [knobs]i32 = @splat(-1),
// Shared.
/// The parameter behind each knob, or -1.
aims: [knobs]Atomic(i32) = @splat(.init(-1)),
/// The knob positions that the unit has received.
sent: [knobs]Atomic(i32) = @splat(.init(-1)),
/// A cable moves the parameter, so the knob must not follow it.
driven: [jacks]Atomic(bool) = @splat(.init(false)),
beat: Atomic(f64) = .init(0),
tempo: Atomic(f64) = .init(120),
playing: Atomic(bool) = .init(false),
changed: Atomic(bool) = .init(false),
// Audio thread.
/// Frames that the unit has rendered.
sample: f64 = 0,
held: [128]u8 = @splat(0),
/// Frames gathered so far while the module stands in a loop.
fill: usize = 0,
input: [2][sig.block]f32 = @splat(@splat(0)),
output: [2][sig.block]f32 = @splat(@splat(0)),
mix: Module.Glide = .{},
gain: Module.Glide = .{},

pub fn deinit(p: *Plugin) void {
    if (p.unit) |u| {
        _ = AudioUnitUninitialize(u);
        _ = AudioComponentInstanceDispose(u);
    }
    p.alloc.free(p.parameters);
    p.alloc.free(p.kept);
    p.alloc.free(p.before);
}
fn get(u: Unit, id: u32, s: u32, out: anytype) !void {
    var size: u32 = @sizeOf(@TypeOf(out.*));
    if (AudioUnitGetProperty(u, id, s, 0, @ptrCast(out), &size) != 0) return error.Plugin;
}
fn put(u: Unit, id: u32, s: u32, v: anytype) !void {
    if (AudioUnitSetProperty(u, id, s, 0, @ptrCast(v), @sizeOf(@TypeOf(v.*))) != 0) return error.Plugin;
}

/// Main thread, before the module is in any plan. Fails if the unit is missing
/// or does not start, and leaves the module as it was.
pub fn load(p: *Plugin, m: *Module, id: Id) !void {
    std.debug.assert(p.unit == null);
    const c = AudioComponentFindNext(null, &.{ .type = id.type, .subtype = id.subtype, .maker = id.maker }) orelse return error.PluginMissing;
    var made: ?Unit = null;
    if (AudioComponentInstanceNew(c, &made) != 0) return error.Plugin;
    const u = made orelse return error.Plugin;
    errdefer _ = AudioComponentInstanceDispose(u);
    const rate = m.rate;
    var ins: u32 = 0;
    if (!id.instrument()) {
        get(u, property.elements, scope.input, &ins) catch {
            ins = 1;
        };
        ins = @min(ins, 1);
    }
    // Stereo if it can, or else mono.
    const outs: u32 = for ([_]u32{ 2, 1 }) |n| {
        const f = Format{ .rate = rate, .channels = n };
        if (ins > 0) put(u, property.format, scope.input, &f) catch continue;
        put(u, property.format, scope.output, &f) catch continue;
        break n;
    } else return error.Plugin;
    if (ins > 0) ins = outs;
    try put(u, property.longest, scope.global, &@as(u32, 512));
    if (ins > 0) try put(u, property.input, scope.input, &Callback{ .run = &feed, .context = p });
    // Not every unit asks where the song is.
    put(u, property.host, scope.global, &Host{ .context = p }) catch {};
    if (AudioUnitInitialize(u) != 0) return error.Plugin;
    errdefer _ = AudioUnitUninitialize(u);
    const found = try survey(p.alloc, u);
    errdefer p.alloc.free(found);
    p.before = try p.alloc.alloc(f32, found.len);
    p.parameters = found;
    p.unit = u;
    p.id = id;
    p.rate = rate;
    p.ins = ins;
    p.outs = outs;
    p.hears_notes = id.type != code("aufx");
    const whole = nameOf(c);
    p.name = .from(if (std.mem.find(u8, whole.text(), ": ")) |i| whole.text()[i + 2 ..] else whole.text());
    for (&p.aims, 0..) |*a, k| a.store(if (k < found.len) @intCast(k) else -1, .monotonic);
    p.follow(m);
}
/// The parameters that a knob can turn.
fn survey(alloc: std.mem.Allocator, u: Unit) ![]Parameter {
    var out: std.ArrayList(Parameter) = .empty;
    errdefer out.deinit(alloc);
    var size: u32 = 0;
    if (AudioUnitGetPropertyInfo(u, property.parameters, scope.global, 0, &size, null) != 0 or size == 0) return out.toOwnedSlice(alloc);
    const ids = try alloc.alloc(u32, size / 4);
    defer alloc.free(ids);
    if (AudioUnitGetProperty(u, property.parameters, scope.global, 0, ids.ptr, &size) != 0) return out.toOwnedSlice(alloc);
    for (ids[0..@min(ids.len, size / 4)]) |id| {
        var info: Info = undefined;
        var n: u32 = @sizeOf(Info);
        if (AudioUnitGetProperty(u, property.parameter, scope.global, id, &info, &n) != 0) continue;
        const named = info.flags & 1 << 27 != 0;
        const label: Label = if (named and info.cf_name != null) .fromRef(info.cf_name.?) else .from(std.mem.sliceTo(&info.name, 0));
        if (named and info.flags & 1 << 4 != 0) if (info.cf_name) |r| CFRelease(r);
        const readable = info.flags & 1 << 30 != 0;
        const writable = info.flags & 1 << 31 != 0;
        const meter = info.flags & 1 << 15 != 0;
        if (!readable or !writable or meter or !(info.max > info.min) or !std.math.isFinite(info.max - info.min)) continue;
        const log = info.flags & 1 << 22 != 0 and info.min > 0;
        try out.append(alloc, .{ .id = id, .min = info.min, .max = info.max, .log = log, .name = label });
    }
    return out.toOwnedSlice(alloc);
}
fn value(p: *const Plugin, i: usize) f32 {
    var v: f32 = 0;
    _ = AudioUnitGetParameter(p.unit.?, p.parameters[i].id, scope.global, 0, &v);
    return v;
}
fn aim(p: *const Plugin, k: usize) ?usize {
    const i = p.aims[k].load(.acquire);
    return if (i < 0) null else @intCast(i);
}
/// Puts every knob where its parameter is.
fn follow(p: *Plugin, m: *Module) void {
    for (0..knobs) |k| if (p.aim(k)) |i| m.set(first_knob + k, p.parameters[i].knob(p.value(i)));
}
/// Main thread: points a knob at another parameter while the unit plays.
pub fn point(p: *Plugin, m: *Module, k: usize, to: ?usize) void {
    // The audio thread looks at the aim before and after it reads the knob, so
    // it never sends the new position to the old parameter.
    p.aims[k].store(-1, .release);
    m.params[first_knob + k].store(if (to) |i| p.parameters[i].knob(p.value(i)) else 0, .release);
    if (to) |i| p.aims[k].store(@intCast(i), .release);
}
/// Main thread: the next parameter that moves in the unit's window goes to
/// this knob. Asking twice gives up.
pub fn learn(p: *Plugin, k: usize) void {
    if (p.unit == null or p.learning == k) {
        p.learning = null;
        return;
    }
    p.learning = k;
    for (p.before, 0..) |*v, i| v.* = p.value(i);
}
/// Main thread, a few times per second. Tells the unit's window about the
/// knobs, and the knobs about the window. True if a knob has moved.
pub fn watch(p: *Plugin, m: *Module) bool {
    const u = p.unit orelse return false;
    var moved = false;
    if (p.learning) |k| for (p.before, 0..) |old, i| {
        const steered = for (0..knobs) |j| {
            if (p.aim(j) == i and (j < jacks and p.driven[j].load(.acquire) or m.get(first_knob + j) != p.sent[j].load(.acquire))) break true;
        } else false;
        if (steered or p.value(i) == old) continue;
        p.point(m, k, i);
        p.learning = null;
        moved = true;
        break;
    };
    for (0..knobs) |k| {
        const i = p.aim(k) orelse continue;
        if (k < jacks and p.driven[k].load(.acquire)) continue;
        const now = m.get(first_knob + k);
        // Still on its way to the unit.
        if (now != p.sent[k].load(.acquire)) continue;
        const there = p.parameters[i].knob(p.value(i));
        if (there != now) {
            moved = m.params[first_knob + k].cmpxchgStrong(now, there, .release, .monotonic) == null or moved;
        } else if (p.told[k] != now) {
            p.told[k] = now;
            _ = AUParameterListenerNotify(null, null, &.{ .unit = u, .id = p.parameters[i].id });
        }
    }
    return moved;
}
pub fn knobName(p: *const Plugin, k: usize) ?[]const u8 {
    const i = p.aim(k) orelse return null;
    return p.parameters[i].name.text();
}
/// The value of the parameter with the knob in this position.
pub fn shown(p: *const Plugin, k: usize, position: i32) ?f32 {
    const i = p.aim(k) orelse return null;
    return p.parameters[i].at(@as(f32, @floatFromInt(position)) / full);
}

/// What the knobs point at, for a file.
pub fn targets(p: *const Plugin) [knobs]?u32 {
    if (p.unit == null) return p.missed;
    var out: [knobs]?u32 = @splat(null);
    for (&out, 0..) |*x, k| if (p.aim(k)) |i| {
        x.* = p.parameters[i].id;
    };
    return out;
}
/// Main thread: everything the unit wants to have saved.
pub fn save(p: *const Plugin, alloc: std.mem.Allocator) ![]u8 {
    const u = p.unit orelse return alloc.dupe(u8, p.kept);
    var state: ?Ref = null;
    get(u, property.state, scope.global, &state) catch return alloc.alloc(u8, 0);
    const s = state orelse return alloc.alloc(u8, 0);
    defer CFRelease(s);
    const data = CFPropertyListCreateData(null, s, 200, 0, null) orelse return alloc.alloc(u8, 0);
    defer CFRelease(data);
    return alloc.dupe(u8, CFDataGetBytePtr(data)[0..@intCast(CFDataGetLength(data))]);
}
/// Main thread, before the module is in any plan. A unit that is missing
/// leaves a module that holds its place.
pub fn restore(p: *Plugin, m: *Module, id: Id, name: []const u8, aimed: []const ?u32, state: []const u8) !void {
    p.load(m, id) catch |e| {
        if (e == error.OutOfMemory) return e;
        p.id = id;
        p.name = .from(name);
        for (p.missed[0..@min(knobs, aimed.len)], aimed[0..@min(knobs, aimed.len)]) |*a, b| a.* = b;
        p.kept = try p.alloc.dupe(u8, state);
        return;
    };
    if (state.len > 0) {
        const data = CFDataCreate(null, state.ptr, @intCast(state.len)) orelse return error.OutOfMemory;
        defer CFRelease(data);
        if (CFPropertyListCreateWithData(null, data, 0, null, null)) |s| {
            defer CFRelease(s);
            if (CFGetTypeID(s) == CFDictionaryGetTypeID()) put(p.unit.?, property.state, scope.global, &s) catch {};
        }
    }
    for (&p.aims, 0..) |*a, k| {
        a.store(-1, .monotonic);
        const wanted = (if (k < aimed.len) aimed[k] else null) orelse continue;
        for (p.parameters, 0..) |*x, i| if (x.id == wanted) a.store(@intCast(i), .monotonic);
    }
    p.follow(m);
}

/// Audio thread.
pub fn process(p: *Plugin, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const out = &m.out[0].audio.data[0];
    if (p.unit == null) {
        // An effect that is missing lets everything through.
        const through = if (p.id) |id| !id.instrument() else false;
        for (from..to) |i| out[i] = if (through) in.sum(0, i) else both(0);
        return;
    }
    if (from == 0) {
        if (in.rewired) p.quiet();
        p.beat.store(ctx.position / 960, .monotonic);
        p.tempo.store(ctx.tempo, .monotonic);
        if (ctx.playing != p.playing.load(.monotonic) or ctx.jump) p.changed.store(true, .monotonic);
        p.playing.store(ctx.playing, .monotonic);
        if (!in.loop) p.fill = 0;
    }
    if (in.note_count > 0 and p.hears_notes) for (from..to) |i| p.play(in, i, p.fill + i - from);
    if (!in.loop) {
        for (from..to) |i| p.take(i - from, in.sum(0, i));
        p.render(m, in, from, to - from);
        for (from..to) |i| out[i] = .{ p.output[0][i - from], p.output[1][i - from] };
        return;
    }
    // Units work in blocks. In a loop the module hands out the block before
    // while it gathers the next, so a loop through it is that much longer.
    for (from..to) |i| {
        out[i] = .{ p.output[0][p.fill], p.output[1][p.fill] };
        p.take(p.fill, in.sum(0, i));
        p.fill += 1;
        if (p.fill < sig.block) continue;
        p.render(m, in, i, sig.block);
        p.fill = 0;
    }
}
fn take(p: *Plugin, i: usize, x: Pair) void {
    for (&p.input, @as([2]f32, x)) |*to, v| to[i] = if (std.math.isFinite(v)) v else 0;
}
/// Releases come before attacks when several cables deliver on one frame.
fn play(p: *Plugin, in: *const Module.Inputs, frame: usize, offset: usize) void {
    for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |notes| for (notes.slice()) |n| {
        if (n.frame != frame or n.on != on) continue;
        const h = &p.held[n.pitch];
        if (on) {
            h.* +|= 1;
            _ = MusicDeviceMIDIEvent(p.unit.?, 0x90, n.pitch, @max(1, n.velocity), @intCast(offset));
        } else if (h.* > 0) {
            h.* -= 1;
            // Another cable may still hold the same key.
            if (h.* == 0) _ = MusicDeviceMIDIEvent(p.unit.?, 0x80, n.pitch, 0, @intCast(offset));
        }
    };
}
fn quiet(p: *Plugin) void {
    if (p.hears_notes) for (&p.held, 0..) |*h, k| if (h.* > 0) {
        h.* = 0;
        _ = MusicDeviceMIDIEvent(p.unit.?, 0x80, @intCast(k), 0, 0);
    };
}
/// Sends knobs that were turned and cables that move.
fn steer(p: *Plugin, m: *const Module, in: *const Module.Inputs, at: usize) void {
    const u = p.unit.?;
    for (0..knobs) |k| {
        const i = p.aim(k) orelse continue;
        const position = m.params[first_knob + k].load(.acquire);
        if (p.aim(k) != i) continue;
        const x = &p.parameters[i];
        const base = @as(f32, @floatFromInt(position)) / full;
        if (k < jacks and in.count[2 + k] > 0) {
            p.driven[k].store(true, .release);
            const amount = @as(f32, @floatFromInt(m.get(2 + k))) * 0.01;
            const cv = in.sum(2 + k, at)[0];
            const f = base + (if (std.math.isFinite(cv)) cv else 0) * amount;
            _ = AudioUnitSetParameter(u, x.id, scope.global, 0, x.at(std.math.clamp(f, 0, 1)), 0);
            p.sent[k].store(position, .release);
            continue;
        }
        const freed = k < jacks and p.driven[k].load(.monotonic);
        if (!freed and p.sent[k].load(.monotonic) == position) continue;
        // If the unit moved the knob it is there already, and more exactly.
        if (freed or x.knob(p.value(i)) != position) _ = AudioUnitSetParameter(u, x.id, scope.global, 0, x.at(base), 0);
        p.sent[k].store(position, .release);
        if (freed) p.driven[k].store(false, .release);
    }
}
fn render(p: *Plugin, m: *Module, in: *const Module.Inputs, at: usize, frames: usize) void {
    p.steer(m, in, at);
    const bytes: u32 = @intCast(frames * 4);
    var buffers = Buffers{ .count = p.outs, .list = .{ .{ .bytes = bytes, .data = &p.output[0] }, .{ .bytes = bytes, .data = &p.output[1] } } };
    var flags: u32 = 0;
    const ok = AudioUnitRender(p.unit.?, &flags, &.{ .sample = p.sample }, 0, @intCast(frames), &buffers) == 0;
    p.sample += @floatFromInt(frames);
    p.changed.store(false, .monotonic);
    // A unit may answer in memory of its own.
    for (0..2) |c| {
        const source = buffers.list[@min(c, p.outs - 1)].data;
        if (!ok or source == null) @memset(p.output[c][0..frames], 0) else if (source.? != &p.output[c]) @memcpy(p.output[c][0..frames], source.?[0..frames]);
    }
    for (0..frames) |i| {
        const wet = if (p.ins == 0) 1 else p.mix.next(@as(f32, @floatFromInt(m.get(0))) * 0.01, m.rate);
        const gain = p.gain.next(@as(f32, @floatFromInt(m.get(1))) * 0.01, m.rate);
        for (0..2) |c| {
            const y = if (std.math.isFinite(p.output[c][i])) p.output[c][i] else 0;
            p.output[c][i] = gain * (y * wet + p.input[c][i] * (1 - wet));
        }
    }
}
fn feed(p: *Plugin, _: *u32, _: *const Stamp, _: u32, frames: u32, data: ?*Buffers) callconv(.c) i32 {
    const d = data orelse return -50;
    if (frames > sig.block) return -10874;
    for (0..@min(d.count, 2)) |c| {
        const b = &d.list[c];
        b.bytes = frames * 4;
        if (d.count == 1) {
            const to = b.data orelse return -50;
            for (to[0..frames], p.input[0][0..frames], p.input[1][0..frames]) |*x, l, r| x.* = (l + r) * 0.5;
        } else if (b.data) |to| @memcpy(to[0..frames], p.input[c][0..frames]) else b.data = &p.input[c];
    }
    return 0;
}

fn tellBeat(p: *Plugin, beat: ?*f64, tempo: ?*f64) callconv(.c) i32 {
    if (beat) |x| x.* = p.beat.load(.monotonic);
    if (tempo) |x| x.* = p.tempo.load(.monotonic);
    return 0;
}
fn tellBar(p: *Plugin, next: ?*u32, upper: ?*f32, lower: ?*u32, start: ?*f64) callconv(.c) i32 {
    const beat = p.beat.load(.monotonic);
    if (next) |x| x.* = 0;
    if (upper) |x| x.* = 4;
    if (lower) |x| x.* = 4;
    if (start) |x| x.* = @floor(beat / 4) * 4;
    return 0;
}
fn tellTransport(p: *Plugin, playing: ?*u8, changed: ?*u8, sample: ?*f64, cycling: ?*u8, start: ?*f64, end: ?*f64) callconv(.c) i32 {
    return tellTransport2(p, playing, null, changed, sample, cycling, start, end);
}
fn tellTransport2(p: *Plugin, playing: ?*u8, recording: ?*u8, changed: ?*u8, sample: ?*f64, cycling: ?*u8, start: ?*f64, end: ?*f64) callconv(.c) i32 {
    if (playing) |x| x.* = @intFromBool(p.playing.load(.monotonic));
    if (recording) |x| x.* = 0;
    if (changed) |x| x.* = @intFromBool(p.changed.load(.monotonic));
    if (sample) |x| x.* = p.beat.load(.monotonic) * 60 / p.tempo.load(.monotonic) * p.rate;
    if (cycling) |x| x.* = 0;
    if (start) |x| x.* = 0;
    if (end) |x| x.* = 0;
    return 0;
}
