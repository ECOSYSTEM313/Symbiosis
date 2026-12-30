//! The devices as Audio Units of version 2, the format that comes with the Mac. The system
//! asks for functions by number, see `AUComponent.h` and `AudioUnitProperties.h`.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Shelf = @import("shelf.zig");
const Core = @import("core.zig");
const cocoa = @import("../app/cocoa.zig");
const window = @import("window.zig");
const heap = std.heap.smp_allocator;
const Ref = *anyopaque;
const Status = i32;

pub fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}
/// Who has made it. Apple keeps those without a large letter for itself.
pub const maker = code("Symb");
/// 0.1.0
pub const version = 0x000100;
pub fn sortOf(d: *const Shelf.Device) u32 {
    return if (d.instrument()) code("aumu") else code("aufx");
}

const Description = extern struct { type: u32, subtype: u32, maker: u32, flags: u32 = 0, mask: u32 = 0 };
const Format = extern struct { rate: f64, id: u32 = code("lpcm"), flags: u32 = 1 | 8 | 32, packet_bytes: u32 = 4, packet_frames: u32 = 1, frame_bytes: u32 = 4, channels: u32, bits: u32 = 32, reserved: u32 = 0 };
const Buffer = extern struct { channels: u32 = 1, bytes: u32, data: ?[*]f32 };
const Buffers = extern struct { count: u32, list: [2]Buffer };
const Render = *const fn (?Ref, *u32, *const anyopaque, u32, u32, ?*Buffers) callconv(.c) Status;
const Callback = extern struct { run: ?Render = null, context: ?Ref = null };
const Connection = extern struct { source: ?Ref, output: u32, input: u32 };
const Info = extern struct { name: [52]u8 = @splat(0), unit_name: ?Ref = null, clump: u32 = 0, cf_name: ?Ref = null, unit: u32 = 0, min: f32 = 0, max: f32, initial: f32, flags: u32 };
const Said = extern struct { id: u32, value: ?*const f32, text: ?Ref };
const Meant = extern struct { id: u32, text: ?Ref, value: f32 };
const Preset = extern struct { number: i32, name: ?Ref };
const Views = extern struct { place: ?Ref, class: ?Ref };
const Channels = extern struct { ins: i16, outs: i16 };
const Moved = extern struct { scope: u32, element: u32, id: u32, kind: u32, value: extern union { now: extern struct { offset: u32, value: f32 }, ramp: extern struct { offset: i32, length: u32, from: f32, to: f32 } } };
const Address = extern struct { unit: ?Ref, id: u32, scope: u32 = 0, element: u32 = 0 };
const News = extern struct { kind: u32, what: Address };
const Host = extern struct {
    context: ?Ref = null,
    beat: ?*const fn (?Ref, ?*f64, ?*f64) callconv(.c) Status = null,
    bar: ?Ref = null,
    transport: ?*const fn (?Ref, ?*u8, ?*u8, ?*f64, ?*u8, ?*f64, ?*f64) callconv(.c) Status = null,
    transport2: ?Ref = null,
};
extern fn AudioUnitRender(u: Ref, flags: *u32, stamp: *const anyopaque, bus: u32, frames: u32, out: *Buffers) Status;
extern fn AudioUnitGetProperty(u: Ref, id: u32, scope: u32, element: u32, data: *anyopaque, size: *u32) Status;
extern fn AUEventListenerNotify(listener: ?Ref, object: ?Ref, event: *const News) Status;
extern fn AUParameterListenerNotify(listener: ?Ref, object: ?Ref, parameter: *const Address) Status;
extern fn CFRelease(r: Ref) void;
extern fn CFRetain(r: Ref) Ref;
extern fn CFStringCreateWithBytes(alloc: ?Ref, bytes: [*]const u8, n: isize, encoding: u32, external: u8) ?Ref;
extern fn CFStringGetCString(s: Ref, out: [*]u8, size: isize, encoding: u32) u8;
extern fn CFArrayCreate(alloc: ?Ref, values: [*]const ?Ref, n: isize, calls: *const anyopaque) ?Ref;
extern fn CFDictionaryCreateMutable(alloc: ?Ref, room: isize, keys: *const anyopaque, values: *const anyopaque) ?Ref;
extern fn CFDictionarySetValue(d: Ref, key: Ref, value: Ref) void;
extern fn CFDictionaryGetValue(d: Ref, key: Ref) ?Ref;
extern fn CFGetTypeID(r: Ref) usize;
extern fn CFDictionaryGetTypeID() usize;
extern fn CFNumberGetTypeID() usize;
extern fn CFDataGetTypeID() usize;
extern fn CFStringGetTypeID() usize;
extern fn CFNumberCreate(alloc: ?Ref, kind: isize, value: *const anyopaque) ?Ref;
extern fn CFNumberGetValue(n: Ref, kind: isize, out: *anyopaque) u8;
extern fn CFDataCreate(alloc: ?Ref, bytes: [*]const u8, n: isize) ?Ref;
extern fn CFDataGetBytePtr(d: Ref) [*]const u8;
extern fn CFDataGetLength(d: Ref) isize;
extern fn CFURLCreateFromFileSystemRepresentation(alloc: ?Ref, path: [*]const u8, n: isize, folder: u8) ?Ref;
extern const kCFTypeArrayCallBacks: anyopaque;
extern const kCFTypeDictionaryKeyCallBacks: anyopaque;
extern const kCFTypeDictionaryValueCallBacks: anyopaque;
const utf8 = 0x08000100;

fn cf(text: []const u8) ?Ref {
    return CFStringCreateWithBytes(null, text.ptr, @intCast(text.len), utf8, 0);
}
fn textOf(r: Ref, buf: []u8) []const u8 {
    if (CFGetTypeID(r) != CFStringGetTypeID() or CFStringGetCString(r, buf.ptr, @intCast(buf.len), utf8) == 0) return "";
    return std.mem.sliceTo(buf, 0);
}

const wrong = struct {
    const property: Status = -10879;
    const parameter: Status = -10878;
    const element: Status = -10877;
    const connection: Status = -10876;
    const start: Status = -10875;
    const frames: Status = -10874;
    const format: Status = -10868;
    const stopped: Status = -10867;
    const scope: Status = -10866;
    const fixed: Status = -10865;
    const value: Status = -10851;
    const running: Status = -10849;
    const argument: Status = -50;
    const memory: Status = -108;
};
const global = 0;
const input = 1;
const output = 2;
const property = struct {
    const state = 0;
    const connection = 1;
    const rate = 2;
    const parameters = 3;
    const parameter = 4;
    const format = 8;
    const elements = 11;
    const latency = 12;
    const channels = 13;
    const longest = 14;
    const words = 16;
    const tail = 20;
    const bypass = 21;
    const trouble = 22;
    const feed = 23;
    const host = 27;
    const view = 31;
    const says = 33;
    const preset = 36;
    const offline = 37;
    const means = 38;
    /// Only this file asks for it: an `Own`.
    const own = 64257;
};

/// The first four are what the system knows of it.
const Unit = extern struct {
    open: *const fn (*Unit, Ref) callconv(.c) Status = &opened,
    close: *const fn (*Unit) callconv(.c) Status = &closed,
    lookup: *const fn (i16) callconv(.c) ?*const anyopaque = &method,
    reserved: ?Ref = null,
    me: *Instance,
};
const Listener = struct { id: u32, run: *const fn (?Ref, ?Ref, u32, u32, u32) callconv(.c) void, context: ?Ref };
const Feed = struct {
    from: union(enum) { none, call: Callback, unit: Connection } = .none,
    channels: u32 = 2,
    room: [2][]f32 = @splat(&.{}),
};
const Instance = struct {
    unit: Unit,
    handle: ?Ref = null,
    core: *Core,
    rate: f64 = 44100,
    longest: u32 = 1156,
    up: bool = false,
    /// The sound, and the side.
    feeds: [2]Feed = @splat(.{}),
    outs: u32 = 2,
    room: [2][]f32 = @splat(&.{}),
    host: Host = .{},
    trouble: Status = 0,
    offline: u32 = 0,
    listeners: std.ArrayList(Listener) = .empty,
    watchers: [16]?Callback = @splat(null),
    preset: ?Ref = null,
    /// What the host has said in its own numbers, and the shares that it became.
    said: []Mine,
    panes: window.Panes = .{},

    const Mine = struct { value: f32 = 0, share: f32 = -1 };
    fn ins(x: *const Instance) u32 {
        const d = x.core.device;
        return if (d.instrument()) 0 else if (d.side() != null) 2 else 1;
    }
    fn elements(x: *const Instance, scope: u32) ?u32 {
        return switch (scope) {
            global => 1,
            input => x.ins(),
            output => 1,
            else => null,
        };
    }
    /// How far a setting goes in its own numbers.
    fn scale(x: *const Instance, k: usize) f32 {
        return std.math.pow(f32, 10, @floatFromInt(x.core.params[k].about.digits));
    }
    fn valueOf(x: *const Instance, k: usize, share: f32) f32 {
        const p = &x.core.params[k];
        const m = x.core.module(p.part) orelse return 0;
        const v = m.valueAt(p.index, share);
        return (if (p.steps() > 0) @round(v) else v) / x.scale(k);
    }
    fn shareFor(x: *const Instance, k: usize, value: f32) f32 {
        const p = &x.core.params[k];
        const m = x.core.module(p.part) orelse return 0;
        return m.shareAt(p.index, std.math.clamp(value * x.scale(k), @as(f32, @floatFromInt(p.about.min)), @as(f32, @floatFromInt(p.about.max))));
    }
    fn keep(x: *Instance, k: usize, value: f32, share: f32) void {
        const p = &x.core.params[k].about;
        const by = x.scale(k);
        x.said[k] = .{ .value = std.math.clamp(value, @as(f32, @floatFromInt(p.*.min)) / by, @as(f32, @floatFromInt(p.*.max)) / by), .share = share };
    }
    /// Audio thread.
    fn put(x: *Instance, k: usize, frame: usize, value: f32) void {
        if (!std.math.isFinite(value)) return;
        const share = x.shareFor(k, value);
        x.keep(k, value, share);
        x.core.turn(frame, k, share);
    }
    fn fail(x: *Instance, why: Status) Status {
        x.trouble = why;
        return why;
    }
    fn play(x: *Instance, flags: *u32, stamp: *const anyopaque, frames: u32, to: *Buffers) Status {
        var in: [4]?[*]const f32 = @splat(null);
        var ways: usize = 0;
        for (x.feeds[0..x.ins()], 0..) |*f, i| {
            if (f.from == .none) {
                if (i == 0) return wrong.connection;
                break;
            }
            var buffers = Buffers{ .count = f.channels, .list = undefined };
            for (buffers.list[0..f.channels], f.room[0..f.channels]) |*b, y| b.* = .{ .bytes = frames * 4, .data = y.ptr };
            var own: u32 = 0;
            const said = switch (f.from) {
                .none => unreachable,
                .call => |y| y.run.?(y.context, &own, stamp, @intCast(i), frames, &buffers),
                .unit => |y| AudioUnitRender(y.source.?, &own, stamp, y.output, frames, &buffers),
            };
            if (said != 0) {
                if (i == 0) return said;
                break;
            }
            in[2 * i] = buffers.list[0].data;
            in[2 * i + 1] = buffers.list[f.channels - 1].data;
            ways = 2 * (i + 1);
        }
        var song = Core.Song{};
        if (x.host.beat) |ask| {
            var beat: f64 = 0;
            var tempo: f64 = 0;
            if (ask(x.host.context, &beat, &tempo) == 0) {
                song.beat = beat;
                if (tempo > 0) song.tempo = tempo;
            }
        }
        if (x.host.transport) |ask| {
            var playing: u8 = 0;
            var other: u8 = 0;
            var place: [3]f64 = @splat(0);
            if (ask(x.host.context, &playing, &other, &place[0], &other, &place[1], &place[2]) == 0) song.playing = playing != 0;
        }
        var out: [2]?[*]f32 = @splat(null);
        for (to.list[0..x.outs], x.room[0..x.outs], out[0..x.outs]) |*b, y, *z| {
            // The host may leave it to us where the sound goes.
            if (b.data == null) b.data = y.ptr;
            b.bytes = frames * 4;
            z.* = b.data;
        }
        x.core.run(frames, song, in[0..ways], out[0..x.outs]);
        flags.* &= ~@as(u32, 1 << 4);
        return 0;
    }
    fn tell(x: *Instance, id: u32, scope: u32, element: u32) void {
        for (x.listeners.items) |l| if (l.id == id) l.run(l.context, x.handle, id, scope, element);
    }
};

/// What the system calls for each new one.
pub fn factory(d: *const Description) callconv(.c) ?*Unit {
    var letters: [4]u8 = undefined;
    std.mem.writeInt(u32, &letters, d.subtype, .big);
    const device = Shelf.byCode(letters) orelse return null;
    if (d.type != sortOf(device)) return null;
    const x = heap.create(Instance) catch return null;
    const core = Core.create(heap, device, 44100) catch {
        heap.destroy(x);
        return null;
    };
    const said = heap.alloc(Instance.Mine, core.params.len) catch {
        core.destroy();
        heap.destroy(x);
        return null;
    };
    @memset(said, .{});
    x.* = .{ .unit = .{ .me = x }, .core = core, .said = said };
    core.trusts = true;
    core.host = .{ .context = x, .hold = &hold, .turn = &turn, .leave = &leave, .renewed = &renewed, .changed = &changed, .late = &late };
    return &x.unit;
}
fn opened(u: *Unit, handle: Ref) callconv(.c) Status {
    u.me.handle = handle;
    return 0;
}
fn closed(u: *Unit) callconv(.c) Status {
    const x = u.me;
    x.core.host = null;
    x.panes.close();
    dry(x);
    if (x.preset) |p| CFRelease(p);
    x.listeners.deinit(heap);
    heap.free(x.said);
    x.core.destroy();
    heap.destroy(x);
    return 0;
}
fn method(which: i16) callconv(.c) ?*const anyopaque {
    return switch (which) {
        0x1 => &initialize,
        0x2 => &uninitialize,
        0x3 => &propertyInfo,
        0x4 => &getProperty,
        0x5 => &setProperty,
        0x6 => &getParameter,
        0x7 => &setParameter,
        0x9 => &reset,
        0xa => &listen,
        0xb => &unlisten,
        0xe => &render,
        0xf => &watch,
        0x10 => &unwatch,
        0x11 => &schedule,
        0x12 => &unlistenOne,
        0x101 => &event,
        0x102 => &sysex,
        else => null,
    };
}

// What somebody does in the window. Main thread.
fn announce(o: *anyopaque, kind: u32, k: usize) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    if (k == x.core.params.len) return if (kind == 0) x.tell(property.bypass, global, 0);
    _ = AUEventListenerNotify(null, x, &.{ .kind = kind, .what = .{ .unit = x.handle, .id = x.core.params[k].id } });
}
fn hold(o: *anyopaque, k: usize) void {
    announce(o, 1, k);
}
fn turn(o: *anyopaque, k: usize, _: f32) void {
    announce(o, 0, k);
}
fn leave(o: *anyopaque, k: usize) void {
    announce(o, 2, k);
}
fn renewed(o: *anyopaque) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    // This one means all of them.
    _ = AUParameterListenerNotify(null, x, &.{ .unit = x.handle, .id = 0xffffffff });
}
fn changed(o: *anyopaque) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    x.tell(property.state, global, 0);
}
fn late(o: *anyopaque) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    x.tell(property.latency, global, 0);
}

fn dry(x: *Instance) void {
    for (&x.feeds) |*f| for (&f.room) |*r| {
        heap.free(r.*);
        r.* = &.{};
    };
    for (&x.room) |*r| {
        heap.free(r.*);
        r.* = &.{};
    }
}
fn initialize(u: *Unit) callconv(.c) Status {
    const x = u.me;
    if (x.up) return 0;
    if (x.ins() > 0 and x.feeds[0].channels > x.outs) return wrong.format;
    if (x.rate != x.core.rate) x.core.prepare(x.rate) catch return wrong.start;
    for (0..2) |i| {
        x.room[i] = heap.realloc(x.room[i], x.longest) catch return wrong.memory;
        for (&x.feeds) |*f| f.room[i] = heap.realloc(f.room[i], x.longest) catch return wrong.memory;
    }
    x.up = true;
    return 0;
}
fn uninitialize(u: *Unit) callconv(.c) Status {
    const x = u.me;
    if (!x.up) return 0;
    x.up = false;
    x.core.heed();
    // A host may still be playing on another thread, so the keys are not touched here.
    x.core.calm();
    dry(x);
    return 0;
}
fn reset(u: *Unit, _: u32, _: u32) callconv(.c) Status {
    u.me.core.calm();
    return 0;
}

/// How long a property is and whether it can be changed.
fn propertyInfo(u: *Unit, id: u32, scope: u32, element: u32, size: ?*u32, writable: ?*u8) callconv(.c) Status {
    const x = u.me;
    const n = x.elements(scope) orelse return wrong.scope;
    const instrument = x.core.device.instrument();
    const long: usize, const can: bool = switch (id) {
        property.state => .{ 8, true },
        property.connection => .{ @sizeOf(Connection), true },
        property.rate => .{ 8, true },
        property.parameters => .{ if (scope == global) 4 * x.core.params.len else 0, false },
        property.parameter => .{ @sizeOf(Info), false },
        property.format => .{ @sizeOf(Format), true },
        property.elements => .{ 4, false },
        property.latency, property.tail => .{ 8, false },
        property.channels => .{ @sizeOf(Channels) * @as(usize, if (instrument) 2 else 3), false },
        property.longest => .{ 4, true },
        property.words => .{ 8, false },
        property.bypass => .{ 4, true },
        property.trouble => .{ 4, false },
        property.feed => .{ @sizeOf(Callback), true },
        property.host => .{ @sizeOf(Host), true },
        property.view => .{ @sizeOf(Views), false },
        property.says => .{ @sizeOf(Said), false },
        property.means => .{ @sizeOf(Meant), false },
        property.preset => .{ @sizeOf(Preset), true },
        property.offline => .{ 4, true },
        property.own => .{ @sizeOf(Own), false },
        else => return wrong.property,
    };
    switch (id) {
        property.rate, property.elements, property.parameters => {},
        property.format => if (scope == global) return wrong.scope,
        property.connection, property.feed => {
            if (instrument) return wrong.property;
            if (scope != input) return wrong.scope;
        },
        property.bypass => if (instrument) return wrong.property else if (scope != global) return wrong.scope,
        property.view => if (!window.available) return wrong.property,
        property.parameter => if (scope != global) return wrong.scope else if (x.core.indexOf(element) == null) return wrong.parameter,
        property.words => {
            if (scope != global) return wrong.scope;
            if (x.core.params[x.core.indexOf(element) orelse return wrong.parameter].about.labels == null) return wrong.property;
        },
        else => if (scope != global) return wrong.scope,
    }
    if (id != property.parameter and id != property.words and id != property.elements and element >= @max(1, n)) return wrong.element;
    if (scope == input and n == 0 and id != property.elements and id != property.parameters) return wrong.element;
    if (size) |to| to.* = @intCast(long);
    if (writable) |to| to.* = @intFromBool(can);
    return 0;
}
fn getProperty(u: *Unit, id: u32, scope: u32, element: u32, out: ?*anyopaque, size: ?*u32) callconv(.c) Status {
    var need: u32 = 0;
    const known = propertyInfo(u, id, scope, element, &need, null);
    if (known != 0) return known;
    const room = size orelse return wrong.argument;
    const to: [*]u8 = @ptrCast(out orelse {
        room.* = need;
        return 0;
    });
    const x = u.me;
    const c = x.core;
    // Lists may be cut off.
    if (room.* < need and id != property.parameters and id != property.channels) return wrong.value;
    const long = @min(room.*, need);
    room.* = long;
    switch (id) {
        property.state => return give(to, saved(x) orelse return wrong.memory),
        property.rate => write(to, x.rate),
        property.parameters => for (c.params[0 .. long / 4], 0..) |*p, i| write(to + 4 * i, p.id),
        property.parameter => return give(to, describe(x, c.indexOf(element).?)),
        property.format => write(to, Format{ .rate = x.rate, .channels = if (scope == input) x.feeds[element].channels else x.outs }),
        property.elements => write(to, x.elements(scope).?),
        property.latency => write(to, @as(f64, @floatFromInt(c.behind())) / c.rate),
        property.tail => write(to, @as(f64, Shelf.tail)),
        property.channels => {
            const all: []const Channels = if (c.device.instrument()) &.{ .{ .ins = 0, .outs = 2 }, .{ .ins = 0, .outs = 1 } } else &.{ .{ .ins = 2, .outs = 2 }, .{ .ins = 1, .outs = 1 }, .{ .ins = 1, .outs = 2 } };
            @memcpy(to[0..long], std.mem.sliceAsBytes(all)[0..long]);
        },
        property.longest => write(to, x.longest),
        property.words => {
            const all = c.params[c.indexOf(element).?].about.labels.?;
            var made: [256]?Ref = undefined;
            const n = @min(all.len, made.len);
            for (all[0..n], made[0..n]) |l, *y| y.* = cf(l);
            defer for (made[0..n]) |y| if (y) |z| CFRelease(z);
            return give(to, CFArrayCreate(null, &made, @intCast(n), &kCFTypeArrayCallBacks) orelse return wrong.memory);
        },
        property.bypass => write(to, @as(u32, @intFromBool(c.shareOf(c.params.len) >= 0.5))),
        property.trouble => {
            write(to, x.trouble);
            x.trouble = 0;
        },
        property.host => write(to, x.host),
        property.connection, property.feed => return wrong.property,
        property.view => return give(to, views() orelse return wrong.property),
        property.says => {
            const ask: *align(1) Said = @ptrCast(to);
            const k = c.indexOf(ask.id) orelse return wrong.parameter;
            var buf: [16]u8 = undefined;
            const share = if (ask.value) |v| x.shareFor(k, v.*) else c.shareOf(k);
            ask.text = cf(c.say(k, share, &buf));
        },
        property.means => {
            const ask: *align(1) Meant = @ptrCast(to);
            const k = c.indexOf(ask.id) orelse return wrong.parameter;
            var buf: [128]u8 = undefined;
            ask.value = x.valueOf(k, c.understand(k, textOf(ask.text orelse return wrong.argument, &buf)) orelse return wrong.value);
        },
        property.preset => return give(to, Preset{ .number = -1, .name = if (x.preset) |p| CFRetain(p) else cf("Untitled") }),
        property.offline => write(to, x.offline),
        property.own => write(to, Own{ .x = x, .view = &paneOf }),
        else => return wrong.property,
    }
    return 0;
}
/// Writes it down, wherever that is.
fn write(to: [*]u8, v: anytype) void {
    @memcpy(to[0..@sizeOf(@TypeOf(v))], std.mem.asBytes(&v));
}
fn give(to: [*]u8, v: anytype) Status {
    write(to, v);
    return 0;
}
fn describe(x: *Instance, k: usize) Info {
    const p = &x.core.params[k];
    const by = x.scale(k);
    const readable = 1 << 30;
    const writable = 1 << 31;
    var info = Info{
        .cf_name = cf(p.name.text()),
        .min = @as(f32, @floatFromInt(p.about.min)) / by,
        .max = @as(f32, @floatFromInt(p.about.max)) / by,
        .initial = x.valueOf(k, p.begins),
        // It has a long name, and the host lets go of it. Each of its values can be said
        // in words, and understood from them: see `property.says` and `property.means`.
        .flags = @as(u32, readable | writable | 1 << 27 | 1 << 4 | 1 << 21),
    };
    if (p.steps() > 0) info.unit = 1 else {
        info.flags |= 1 << 23 | 1 << 25;
        if (p.about.log and p.about.min > 0) info.flags |= 1 << 22;
    }
    const short = p.name.text();
    const n = @min(short.len, info.name.len - 1);
    @memcpy(info.name[0..n], short[0..n]);
    return info;
}
fn take(comptime T: type, data: ?*const anyopaque, size: u32) ?T {
    const from: [*]const u8 = @ptrCast(data orelse return null);
    if (size < @sizeOf(T)) return null;
    var v: T = undefined;
    @memcpy(std.mem.asBytes(&v), from[0..@sizeOf(T)]);
    return v;
}
fn setProperty(u: *Unit, id: u32, scope: u32, element: u32, data: ?*const anyopaque, size: u32) callconv(.c) Status {
    var can: u8 = 0;
    const known = propertyInfo(u, id, scope, element, null, &can);
    if (known != 0) return known;
    const x = u.me;
    const c = x.core;
    if (id == property.elements) return if ((take(u32, data, size) orelse return wrong.value) == x.elements(scope).?) 0 else wrong.fixed;
    if (can == 0) return wrong.fixed;
    switch (id) {
        property.state => return restore(x, take(?Ref, data, size) orelse return wrong.value),
        property.rate => return rated(x, take(f64, data, size) orelse return wrong.value, scope, element),
        property.format => {
            const f = take(Format, data, size) orelse return wrong.value;
            // Numbers from -1 to 1, each channel on its own.
            if (f.id != code("lpcm") or f.flags & 1 == 0 or f.flags & 2 != 0 or f.flags & 32 == 0 or f.bits != 32 or f.frame_bytes != 4 or f.packet_frames != 1 or f.channels < 1 or f.channels > 2) return wrong.format;
            const to = if (scope == input) &x.feeds[element].channels else &x.outs;
            if (x.up and (f.rate != x.rate or f.channels != to.*)) return wrong.running;
            const said = rated(x, f.rate, scope, element);
            if (said != 0) return said;
            to.* = f.channels;
            x.tell(property.format, scope, element);
        },
        property.longest => {
            const n = take(u32, data, size) orelse return wrong.value;
            if (n == x.longest) return 0;
            if (x.up) return wrong.running;
            if (n == 0 or n > 1 << 20) return wrong.value;
            x.longest = n;
            x.tell(id, global, 0);
        },
        property.bypass => {
            c.ask(c.params.len, if ((take(u32, data, size) orelse return wrong.value) != 0) 1 else 0);
            if (!x.up) c.heed();
            x.tell(id, global, 0);
        },
        property.feed => {
            const from = take(Callback, data, size) orelse return wrong.value;
            x.feeds[element].from = if (from.run == null) .none else .{ .call = from };
            if (element == 1 and from.run == null) c.unplug();
        },
        property.connection => {
            const from = take(Connection, data, size) orelse return wrong.value;
            if (from.input >= x.ins()) return wrong.element;
            x.feeds[from.input].from = if (from.source == null) .none else .{ .unit = from };
            if (from.input == 1 and from.source == null) c.unplug();
        },
        property.host => {
            // Older hosts know fewer of them.
            var h = Host{};
            const n = @min(size, @sizeOf(Host));
            if (data) |from| @memcpy(std.mem.asBytes(&h)[0..n], @as([*]const u8, @ptrCast(from))[0..n]);
            x.host = h;
        },
        property.preset => {
            const p = take(Preset, data, size) orelse return wrong.value;
            // There are none of its own.
            if (p.number >= 0) return wrong.value;
            name(x, p.name);
        },
        property.offline => x.offline = take(u32, data, size) orelse return wrong.value,
        else => return wrong.property,
    }
    return 0;
}
fn name(x: *Instance, to: ?Ref) void {
    if (to) |y| _ = CFRetain(y);
    if (x.preset) |old| CFRelease(old);
    x.preset = to;
    x.tell(property.preset, global, 0);
}
/// All ways in and out have the same rate.
fn rated(x: *Instance, rate: f64, scope: u32, element: u32) Status {
    if (rate == x.rate) return 0;
    if (x.up) return wrong.running;
    if (!(rate >= 8000 and rate <= 768000)) return wrong.format;
    x.rate = rate;
    x.tell(property.rate, scope, element);
    return 0;
}
/// How CoreFoundation calls a number of 32 bits.
const number = 3;
/// What the host keeps: who it is from, and our own text.
fn saved(x: *Instance) ?Ref {
    if (!x.up) x.core.heed();
    const text = x.core.save(heap) catch return null;
    defer heap.free(text);
    const d = CFDictionaryCreateMutable(null, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks) orelse return null;
    const set = struct {
        fn f(to: Ref, key: []const u8, value: ?Ref) void {
            const k = cf(key) orelse return;
            defer CFRelease(k);
            const v = value orelse return;
            CFDictionarySetValue(to, k, v);
            CFRelease(v);
        }
    }.f;
    const numbers = [_]i32{ 0, @bitCast(sortOf(x.core.device)), @bitCast(std.mem.readInt(u32, &x.core.device.code(), .big)), @bitCast(maker) };
    for ([_][]const u8{ "version", "type", "subtype", "manufacturer" }, &numbers) |key, *n| set(d, key, CFNumberCreate(null, number, n));
    set(d, "name", if (x.preset) |p| CFRetain(p) else cf("Untitled"));
    set(d, "data", CFDataCreate(null, text.ptr, @intCast(text.len)));
    return d;
}
fn restore(x: *Instance, from: ?Ref) Status {
    const d = from orelse return wrong.value;
    if (CFGetTypeID(d) != CFDictionaryGetTypeID()) return wrong.value;
    const at = struct {
        fn f(all: Ref, key: []const u8) ?Ref {
            const k = cf(key) orelse return null;
            defer CFRelease(k);
            return CFDictionaryGetValue(all, k);
        }
    }.f;
    for ([_][]const u8{ "type", "subtype", "manufacturer" }, [_]u32{ sortOf(x.core.device), std.mem.readInt(u32, &x.core.device.code(), .big), maker }) |key, want| {
        const n = at(d, key) orelse return wrong.value;
        var got: i32 = 0;
        if (CFGetTypeID(n) != CFNumberGetTypeID() or CFNumberGetValue(n, number, &got) == 0 or @as(u32, @bitCast(got)) != want) return wrong.value;
    }
    const data = at(d, "data") orelse return wrong.value;
    if (CFGetTypeID(data) != CFDataGetTypeID()) return wrong.value;
    x.core.load(CFDataGetBytePtr(data)[0..@intCast(CFDataGetLength(data))]) catch return wrong.value;
    if (at(d, "name")) |n| if (CFGetTypeID(n) == CFStringGetTypeID()) name(x, n);
    return 0;
}

fn getParameter(u: *Unit, id: u32, scope: u32, element: u32, out: ?*f32) callconv(.c) Status {
    const x = u.me;
    if (scope != global) return wrong.scope;
    if (element != 0) return wrong.element;
    const k = x.core.indexOf(id) orelse return wrong.parameter;
    const share = x.core.shareOf(k);
    // What the host has said comes back as it was.
    (out orelse return wrong.argument).* = if (x.said[k].share == share) x.said[k].value else x.valueOf(k, share);
    return 0;
}
fn setParameter(u: *Unit, id: u32, scope: u32, element: u32, value: f32, _: u32) callconv(.c) Status {
    const x = u.me;
    if (scope != global) return wrong.scope;
    if (element != 0) return wrong.element;
    const k = x.core.indexOf(id) orelse return wrong.parameter;
    if (!std.math.isFinite(value)) return wrong.value;
    const share = x.shareFor(k, value);
    x.keep(k, value, share);
    x.core.ask(k, share);
    // Without sound there is no other thread that would do it.
    if (!x.up) x.core.heed();
    return 0;
}
/// Audio thread, right before a buffer.
fn schedule(u: *Unit, all: ?[*]const Moved, n: u32) callconv(.c) Status {
    const x = u.me;
    for ((all orelse return wrong.argument)[0..n]) |*e| {
        if (e.scope != global) return wrong.scope;
        const k = x.core.indexOf(e.id) orelse return wrong.parameter;
        switch (e.kind) {
            1 => x.put(k, e.value.now.offset, e.value.now.value),
            2 => {
                const r = &e.value.ramp;
                // In steps as long as a block of the rack. It may have begun before.
                var at: i64 = @max(0, r.offset);
                const end = @as(i64, r.offset) + r.length;
                while (at < @min(end, x.longest)) : (at += sig.block) x.put(k, @intCast(at), r.from + (r.to - r.from) * @as(f32, @floatFromInt(at - r.offset)) / @as(f32, @floatFromInt(@max(1, r.length))));
                if (end >= 0 and end <= x.longest) x.put(k, @intCast(end), r.to);
            },
            else => return wrong.argument,
        }
    }
    return 0;
}

fn render(u: *Unit, flags_: ?*u32, stamp: ?*const anyopaque, bus: u32, frames: u32, out: ?*Buffers) callconv(.c) Status {
    const x = u.me;
    var none: u32 = 0;
    const flags = flags_ orelse &none;
    const at = stamp orelse return wrong.argument;
    const to = out orelse return wrong.argument;
    if (!x.up) return wrong.stopped;
    if (bus != 0) return wrong.element;
    if (frames > x.longest) return x.fail(wrong.frames);
    if (to.count != x.outs) return x.fail(wrong.argument);
    for (x.watchers) |w| if (w) |y| {
        var before = flags.* | 1 << 2;
        _ = y.run.?(y.context, &before, at, bus, frames, to);
    };
    const said = x.play(flags, at, frames, to);
    for (x.watchers) |w| if (w) |y| {
        var after = flags.* | 1 << 3 | @as(u32, if (said != 0) 1 << 8 else 0);
        _ = y.run.?(y.context, &after, at, bus, frames, to);
    };
    return if (said != 0) x.fail(said) else 0;
}
/// Any thread: hosts send keys from the one that plays, right before a buffer, or from
/// the one that hears a device.
fn event(u: *Unit, status: u32, a: u32, b: u32, offset: u32) callconv(.c) Status {
    if (!u.me.core.device.instrument()) return wrong.property;
    u.me.core.post(offset, .{ @truncate(status), @truncate(a), @truncate(b) });
    return 0;
}
fn sysex(_: *Unit, _: ?[*]const u8, _: u32) callconv(.c) Status {
    return 0;
}

fn listen(u: *Unit, id: u32, run: @FieldType(Listener, "run"), context: ?Ref) callconv(.c) Status {
    u.me.listeners.append(heap, .{ .id = id, .run = run, .context = context }) catch return wrong.memory;
    return 0;
}
fn unlisten(u: *Unit, id: u32, run: @FieldType(Listener, "run")) callconv(.c) Status {
    const all = &u.me.listeners;
    var i = all.items.len;
    while (i > 0) {
        i -= 1;
        if (all.items[i].id == id and all.items[i].run == run) _ = all.orderedRemove(i);
    }
    return 0;
}
fn unlistenOne(u: *Unit, id: u32, run: @FieldType(Listener, "run"), context: ?Ref) callconv(.c) Status {
    const all = &u.me.listeners;
    var i = all.items.len;
    while (i > 0) {
        i -= 1;
        if (all.items[i].id == id and all.items[i].run == run and all.items[i].context == context) _ = all.orderedRemove(i);
    }
    return 0;
}
fn watch(u: *Unit, run: Render, context: ?Ref) callconv(.c) Status {
    for (&u.me.watchers) |*w| if (w.* == null) {
        w.* = .{ .run = run, .context = context };
        return 0;
    };
    return wrong.memory;
}
fn unwatch(u: *Unit, run: Render, context: ?Ref) callconv(.c) Status {
    for (&u.me.watchers) |*w| if (w.*) |y| if (y.run == run and y.context == context) {
        w.* = null;
    };
    return 0;
}

// The window. The host asks for a class that makes views, and where to load it from.
const Image = extern struct { file: ?cocoa.Text, base: ?Ref, symbol: ?cocoa.Text, at: ?Ref };
extern fn dladdr(at: *const anyopaque, out: *Image) c_int;
fn views() ?Views {
    if (!window.available) return null;
    var image: Image = undefined;
    if (dladdr(@ptrCast(&viewFor), &image) == 0) return null;
    // The bundle has the program in Contents/MacOS.
    var path: []const u8 = std.mem.span(image.file orelse return null);
    for (0..3) |_| path = std.fs.path.dirname(path) orelse return null;
    return .{ .place = CFURLCreateFromFileSystemRepresentation(null, path.ptr, @intCast(path.len), 1), .class = cf("SymbiosisViews") };
}
/// The class may be that of another version of this program, if the host has loaded two. So
/// the plug-in itself says how to make its view.
const Own = extern struct { x: *Instance, view: *const fn (*Instance) callconv(.c) ?Ref };
/// What `class.zig` calls.
fn viewFor(_: Ref, _: Ref, handle: Ref, _: cocoa.Size) callconv(.c) ?Ref {
    var it: Own = undefined;
    var size: u32 = @sizeOf(Own);
    if (AudioUnitGetProperty(handle, property.own, global, 0, @ptrCast(&it), &size) != 0) return null;
    return it.view(it.x);
}
comptime {
    @export(&viewFor, .{ .name = "symbiosisViewFor", .visibility = .hidden });
}
fn paneOf(x: *Instance) callconv(.c) ?Ref {
    const pane = x.panes.open(x.core) catch return null;
    // It is the host's from now on, and says so when it goes.
    return cocoa.call(Ref, pane.view, "autorelease", .{});
}
