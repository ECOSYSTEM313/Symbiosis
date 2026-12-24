//! MIDI devices through CoreMIDI. What comes in is sorted on CoreMIDI's own
//! thread: keys and wheels go to the tracks, clocks to the song, and what is
//! mapped goes to the window. Another thread writes, so that the audio thread
//! never talks to the system.
const std = @import("std");
const midi = @import("midi");
const sig = @import("../rack/signal.zig");
const Engine = @import("../rack/engine.zig");
const Label = @import("../rack/label.zig");
const Ring = @import("../rack/ring.zig").Ring;
const Follower = @import("../rack/sync.zig");
const Remote = @import("remote.zig");
const Project = @import("project.zig");
const Midi = @This();
const Atomic = std.atomic.Value;
const Text = *anyopaque;
const Timebase = extern struct { numer: u32, denom: u32 };
const List = extern struct {
    count: u32 = 1,
    /// The time, the length and the bytes, without the padding that Zig would add.
    packet: [14]u8 = @splat(0),
};
const Reader = *const fn (*const anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) void;
extern fn mach_timebase_info(*Timebase) i32;
extern fn mach_absolute_time() u64;
extern fn dispatch_semaphore_create(isize) ?*anyopaque;
extern fn dispatch_semaphore_signal(*anyopaque) isize;
extern fn dispatch_semaphore_wait(*anyopaque, u64) isize;
extern fn dispatch_release(*anyopaque) void;
extern fn CFStringCreateWithCString(?*anyopaque, [*:0]const u8, u32) Text;
extern fn CFStringGetCString(Text, [*]u8, isize, u32) u8;
extern fn CFRelease(*anyopaque) void;
extern fn MIDIClientCreate(Text, ?*const fn (*const Notice, ?*anyopaque) callconv(.c) void, ?*anyopaque, *u32) i32;
extern fn MIDIClientDispose(u32) i32;
extern fn MIDIInputPortCreate(u32, Text, Reader, ?*anyopaque, *u32) i32;
extern fn MIDIOutputPortCreate(u32, Text, *u32) i32;
extern fn MIDISourceCreate(u32, Text, *u32) i32;
extern fn MIDIDestinationCreate(u32, Text, Reader, ?*anyopaque, *u32) i32;
extern fn MIDIPortConnectSource(u32, u32, ?*anyopaque) i32;
extern fn MIDIPortDisconnectSource(u32, u32) i32;
extern fn MIDIGetNumberOfSources() usize;
extern fn MIDIGetSource(usize) u32;
extern fn MIDIGetNumberOfDestinations() usize;
extern fn MIDIGetDestination(usize) u32;
extern fn MIDIObjectGetStringProperty(u32, Text, *?Text) i32;
extern fn MIDIObjectGetIntegerProperty(u32, Text, *i32) i32;
extern fn MIDIReceived(u32, *const List) i32;
extern fn MIDISend(u32, u32, *const List) i32;
extern const kMIDIPropertyDisplayName: Text;
extern const kMIDIPropertyUniqueID: Text;
const utf8 = 0x08000100;
const Notice = extern struct { id: i32, size: u32 };

pub const most = sig.devices;
pub const Side = enum { in, out };
/// What a device is there for. Each of them has a side that listens to it and
/// one that tells it something.
pub const Use = packed struct(u8) {
    /// Its keys and wheels play tracks. It plays what the tracks play.
    notes: bool = false,
    /// The song may follow its clock. It gets the clock of the song.
    sync: bool = false,
    /// Its knobs turn what is on the screen. Its lights show it.
    remote: bool = false,
    _: u5 = 0,
};
pub const What = enum { notes, sync, remote };
/// A device keeps its place, and with it its switches, while it is unplugged.
pub const Slot = struct {
    name: Label = .{},
    /// Zero while it is not there.
    endpoint: u32 = 0,
    /// How the system tells two devices of the same kind apart.
    unique: i32 = 0,
    use: Use = .{},
    /// In milliseconds: how much later than this leader the song is heard, or
    /// how much later than the song this device plays.
    offset: i32 = 0,
};
pub const Slots = struct {
    items: [most]Slot = @splat(.{}),
    count: usize = 0,
    pub fn slice(x: *Slots) []Slot {
        return x.items[0..x.count];
    }
};
/// The first place on both sides is Symbiosis itself, as other programs see it.
pub const own = 0;
pub const own_name = "Other programs";
pub const offsets = [2]i32{ -50, 300 };
/// Another program or device that plays now, with what the threads need of it.
const Port = struct { endpoint: Atomic(u32) = .init(0), use: Atomic(u8) = .init(0), offset: Atomic(i32) = .init(0), seen: Atomic(u32) = .init(0) };
pub const Light = struct { port: u8, message: [3]u8 };

engine: *Engine,
client: u32 = 0,
in_port: u32 = 0,
out_port: u32 = 0,
/// What other programs see as a device called Symbiosis, on both sides.
source: u32 = 0,
destination: u32 = 0,
// Main thread.
slots: std.enums.EnumArray(Side, Slots) = .initFill(.{}),
/// Something has changed about which device plays what.
news: bool = true,
takeover: Remote.Takeover = .jump,
/// Where the switches are remembered.
io: ?std.Io = null,
file: []const u8 = "",
// Shared.
ports: std.enums.EnumArray(Side, [most]Port) = .initFill(@splat(.{})),
/// Devices came or went.
stale: Atomic(bool) = .init(false),
/// Which messages the mapping takes away from the tracks, and whether it wants
/// all of them, because it learns.
taken: [most][16][Remote.words]Atomic(u64) = @splat(@splat(@splat(.init(0)))),
learning: Atomic(bool) = .init(false),
calls: Ring(Remote.Call, 1024) = .{},
/// Wakes the main thread, so that it looks at the calls at once.
bell: Atomic(?*const fn () void) = .init(null),
/// From the main thread to the lamps of devices.
lights: Ring(Light, 1024) = .{},
/// Who leads, if anybody does, and how many ticks have come from there.
lead: Atomic(u8) = .init(nobody),
ticks: Atomic(u32) = .init(0),
semaphore: ?*anyopaque = null,
thread: ?std.Thread = null,
quit: Atomic(bool) = .init(false),
/// Only one thread at a time may put something into the queues.
lock: std.c.os_unfair_lock = .{},
// Behind the lock.
hands: [most][16]Hand = @splat(@splat(.{})),
/// When the leader was heard last, and whether it plays.
led: u64 = 0,
rolls: bool = false,
/// Whether anything but keys has moved, whether the pedal is down, and the keys
/// that are.
const Hand = struct { moved: bool = false, pedal: bool = false, down: u128 = 0 };
pub const nobody = 255;

fn text(s: [*:0]const u8) Text {
    return CFStringCreateWithCString(null, s, utf8);
}
/// The computer's own clock, which sound devices go by as well.
pub fn now() u64 {
    return mach_absolute_time();
}
/// Its ticks in a second.
pub fn second() f64 {
    var base = Timebase{ .numer = 1, .denom = 1 };
    _ = mach_timebase_info(&base);
    return 1e9 * @as(f64, @floatFromInt(base.denom)) / @as(f64, @floatFromInt(base.numer));
}
/// Without any device, as tests and pictures use it.
pub fn init(m: *Midi, engine: *Engine) void {
    m.* = .{ .engine = engine };
    const use = Use{ .notes = true, .sync = true, .remote = true };
    m.slots.getPtr(.in).items[own] = .{ .name = .from(own_name), .use = use };
    m.slots.getPtr(.out).items[own] = .{ .name = .from(own_name), .use = .{ .notes = true } };
    for (std.enums.values(Side)) |side| m.slots.getPtr(side).count = 1;
}
pub fn open(alloc: std.mem.Allocator, engine: *Engine) !*Midi {
    const m = try alloc.create(Midi);
    errdefer alloc.destroy(m);
    m.init(engine);
    m.semaphore = dispatch_semaphore_create(0) orelse return error.Midi;
    errdefer dispatch_release(m.semaphore.?);
    const name = text("Symbiosis");
    defer CFRelease(name);
    if (MIDIClientCreate(name, &changed, m, &m.client) != 0) return error.Midi;
    errdefer _ = MIDIClientDispose(m.client);
    if (MIDIInputPortCreate(m.client, name, &receive, m, &m.in_port) != 0 or
        MIDIOutputPortCreate(m.client, name, &m.out_port) != 0 or
        MIDISourceCreate(m.client, name, &m.source) != 0 or
        MIDIDestinationCreate(m.client, name, &receiveOwn, m, &m.destination) != 0) return error.Midi;
    m.slots.getPtr(.in).items[own].endpoint = m.destination;
    m.slots.getPtr(.out).items[own].endpoint = m.source;
    m.thread = try std.Thread.spawn(.{}, deliver, .{m});
    m.scan();
    return m;
}
/// The audio device must have stopped.
pub fn close(m: *Midi, alloc: std.mem.Allocator) void {
    m.quit.store(true, .release);
    m.wake();
    m.thread.?.join();
    _ = MIDIClientDispose(m.client);
    dispatch_release(m.semaphore.?);
    alloc.destroy(m);
}
/// Any thread: there is something to write.
pub fn wake(m: *Midi) void {
    if (m.semaphore) |s| _ = dispatch_semaphore_signal(s);
}
fn changed(_: *const Notice, context: ?*anyopaque) callconv(.c) void {
    const m: *Midi = @ptrCast(@alignCast(context.?));
    m.stale.store(true, .release);
}

pub const Found = struct { endpoint: u32, unique: i32 = 0, name: Label };
/// Main thread: looks at the devices again.
pub fn scan(m: *Midi) void {
    m.stale.store(false, .release);
    for (std.enums.values(Side)) |side| {
        var found: [2 * most]Found = undefined;
        var n: usize = 0;
        for (0..if (side == .in) MIDIGetNumberOfSources() else MIDIGetNumberOfDestinations()) |i| {
            const end = if (side == .in) MIDIGetSource(i) else MIDIGetDestination(i);
            // Our own ports are left out, or every note would come back.
            if (end == 0 or end == m.source or end == m.destination or n == found.len) continue;
            found[n] = .{ .endpoint = end, .name = nameOf(end) };
            _ = MIDIObjectGetIntegerProperty(end, kMIDIPropertyUniqueID, &found[n].unique);
            n += 1;
        }
        m.settle(side, found[0..n]);
    }
    m.tell();
}
fn nameOf(endpoint: u32) Label {
    var name: ?Text = null;
    if (MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name) != 0) return .from("Device");
    const n = name orelse return .from("Device");
    defer CFRelease(n);
    var buf: [4 * Label.room]u8 = undefined;
    if (CFStringGetCString(n, &buf, buf.len, utf8) == 0) return .from("Device");
    const l = Label.from(std.mem.sliceTo(&buf, 0));
    return if (l.len == 0) .from("Device") else l;
}
/// Gives every device a place: the one it had, or a new one.
pub fn settle(m: *Midi, side: Side, found: []const Found) void {
    const all = m.slots.getPtr(side);
    var here = std.StaticBitSet(most).empty;
    here.set(own);
    for (all.slice()[1..], 1..) |*s, i| {
        const gone = for (found) |*f| {
            if (f.endpoint == s.endpoint) break false;
        } else true;
        if (gone) m.leave(side, i);
    }
    var places: [2 * most]?usize = @splat(null);
    for (found, places[0..found.len]) |*f, *place| for (all.slice(), 0..) |*s, i| {
        if (f.unique == 0 or s.unique != f.unique or here.isSet(i)) continue;
        // It may have got another name in the meantime.
        if (!std.mem.startsWith(u8, s.name.text(), f.name.text())) continue;
        here.set(i);
        place.* = i;
        break;
    };
    for (found, places[0..found.len]) |*f, *place| {
        if (place.* != null) continue;
        // The second of two that are the same gets a number.
        var name = f.name;
        var k: usize = 2;
        const i = while (true) : (k += 1) {
            const at = for (all.slice(), 0..) |*s, i| {
                if (std.mem.eql(u8, s.name.text(), name.text())) break i;
            } else break m.make(side, name, &here) orelse break null;
            if (!here.isSet(at)) break at;
            var buf: [Label.room + 8]u8 = undefined;
            name = .from(std.fmt.bufPrint(&buf, "{s} {d}", .{ f.name.text()[0..@min(f.name.len, Label.room - 4)], k }) catch unreachable);
            if (k > most) break null;
        } else null;
        if (i) |x| here.set(x);
        place.* = i;
    }
    // One that has another name now has another place, too.
    for (0..all.count) |i| if (!here.isSet(i)) m.leave(side, i);
    for (found, places[0..found.len]) |*f, place| {
        const s = &all.items[place orelse continue];
        s.unique = f.unique;
        if (s.endpoint == f.endpoint) continue;
        if (side == .in and m.client != 0) {
            if (s.endpoint != 0) _ = MIDIPortDisconnectSource(m.in_port, s.endpoint);
            _ = MIDIPortConnectSource(m.in_port, f.endpoint, @ptrFromInt(place.? + 1));
        }
        s.endpoint = f.endpoint;
    }
}
/// A device is not there any more.
fn leave(m: *Midi, side: Side, i: usize) void {
    const s = &m.slots.getPtr(side).items[i];
    if (s.endpoint == 0) return;
    if (side == .in and m.client != 0) _ = MIDIPortDisconnectSource(m.in_port, s.endpoint);
    s.endpoint = 0;
    if (side == .in) m.quiet(@intCast(i));
}
/// A place for a new device. If there is none left, one that is not there loses
/// its own.
fn make(m: *Midi, side: Side, name: Label, here: *const std.StaticBitSet(most)) ?usize {
    const all = m.slots.getPtr(side);
    const i = if (all.count < most) blk: {
        all.count += 1;
        break :blk all.count - 1;
    } else for (0..most) |i| {
        if (!here.isSet(i) and all.items[i].endpoint == 0) break i;
    } else return null;
    all.items[i] = .{ .name = name, .use = if (side == .in) .{ .notes = true, .sync = true, .remote = true } else .{} };
    return i;
}
/// Tells the threads and the engine what every device is there for.
pub fn tell(m: *Midi) void {
    var notes = false;
    var sync = false;
    for (std.enums.values(Side)) |side| for (m.slots.getPtr(side).slice(), m.ports.getPtr(side)[0..m.slots.getPtr(side).count]) |*s, *p| {
        const was: Use = @bitCast(p.use.load(.monotonic));
        const began = side == .out and s.endpoint != 0 and s.use.sync and (!was.sync or p.endpoint.load(.monotonic) != s.endpoint);
        p.endpoint.store(s.endpoint, .release);
        p.offset.store(s.offset, .monotonic);
        p.use.store(@bitCast(if (s.endpoint == 0) Use{} else s.use), .release);
        if (began) m.engine.recall.store(true, .release);
        if (side == .in or s.endpoint == 0) continue;
        notes = notes or s.use.notes;
        sync = sync or s.use.sync;
    };
    m.engine.sending.store(notes, .release);
    m.engine.ticking.store(sync, .release);
    const lead = m.lead.load(.monotonic);
    if (lead != nobody) m.engine.nudge.store(m.slots.getPtr(.in).items[lead].offset, .monotonic);
    m.news = true;
    m.wake();
}
/// Turns one of the switches of a device.
pub fn flip(m: *Midi, side: Side, i: usize, what: What) void {
    const s = &m.slots.getPtr(side).items[i];
    switch (what) {
        inline else => |x| @field(s.use, @tagName(x)) = !@field(s.use, @tagName(x)),
    }
    m.tell();
    // Whatever it still holds has to end.
    if (side == .in and what == .notes and !s.use.notes) m.quiet(@intCast(i));
    if (side == .in and what == .sync and m.lead.load(.monotonic) == i) m.lead.store(nobody, .monotonic);
    m.save();
}
pub fn shift(m: *Midi, side: Side, i: usize, to: i32) void {
    m.slots.getPtr(side).items[i].offset = std.math.clamp(to, offsets[0], offsets[1]);
    m.tell();
}
/// The names of the inputs that play tracks, by their ports.
pub fn names(m: *Midi, to: *[most]Label) void {
    m.news = false;
    to.* = @splat(.{});
    for (m.slots.getPtr(.in).slice(), to[0..m.slots.getPtr(.in).count]) |*s, *l| if (s.endpoint != 0 and s.use.notes) {
        l.* = s.name;
    };
}
/// The place of a device that is there and may turn knobs or has lamps.
pub fn find(m: *const Midi, side: Side, name: *const Label) ?u8 {
    const all = m.slots.getPtrConst(side);
    for (all.items[0..all.count], 0..) |*s, i| if (s.endpoint != 0 and s.use.remote and std.mem.eql(u8, s.name.text(), name.text())) return @intCast(i);
    return null;
}
/// How many messages have passed a port.
pub fn seen(m: *const Midi, side: Side, i: usize) u32 {
    return m.ports.getPtrConst(side)[i].seen.load(.monotonic);
}
/// Asks for the lamp of a device. False if there is no more room.
pub fn light(m: *Midi, port: usize, message: [3]u8) bool {
    if (!m.lights.push(.{ .port = @intCast(port), .message = message })) return false;
    m.wake();
    return true;
}

const File = struct {
    symbiosis: u32 = 1,
    takeover: []const u8 = "jump",
    inputs: []const Entry = &.{},
    outputs: []const Entry = &.{},
    const Entry = struct { name: []const u8, notes: bool = false, sync: bool = false, map: bool = false, offset: i32 = 0 };
};
/// Main thread: remembers the switches here from now on, and takes over those of
/// the last time.
pub fn remember(m: *Midi, io: std.Io, alloc: std.mem.Allocator, file: []const u8) void {
    m.io = io;
    m.file = file;
    const said = std.Io.Dir.cwd().readFileAlloc(io, file, alloc, .limited(1 << 20)) catch return;
    defer alloc.free(said);
    const parsed = std.json.parseFromSlice(File, alloc, said, .{ .ignore_unknown_fields = true }) catch return;
    defer parsed.deinit();
    m.takeover = std.meta.stringToEnum(Remote.Takeover, parsed.value.takeover) orelse .jump;
    for (std.enums.values(Side), [_][]const File.Entry{ parsed.value.inputs, parsed.value.outputs }) |side, entries| for (entries) |*e| {
        const all = m.slots.getPtr(side);
        const name = Label.from(e.name);
        const i = for (all.slice(), 0..) |*s, i| {
            if (std.mem.eql(u8, s.name.text(), name.text())) break i;
        } else if (all.count < most) m.make(side, name, &.empty).? else continue;
        all.items[i].use = .{ .notes = e.notes, .sync = e.sync, .remote = e.map };
        all.items[i].offset = std.math.clamp(e.offset, offsets[0], offsets[1]);
    };
    m.tell();
}
pub fn save(m: *Midi) void {
    const io = m.io orelse return;
    m.write(io) catch {};
}
fn write(m: *Midi, io: std.Io) !void {
    var room: [48 * 1024]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&room);
    var lists: [2][most]File.Entry = undefined;
    for (std.enums.values(Side), &lists) |side, *list| for (m.slots.getPtr(side).slice(), list[0..m.slots.getPtr(side).count]) |*s, *e| {
        e.* = .{ .name = s.name.text(), .notes = s.use.notes, .sync = s.use.sync, .map = s.use.remote, .offset = s.offset };
    };
    const said = try std.json.Stringify.valueAlloc(fixed.allocator(), File{ .takeover = @tagName(m.takeover), .inputs = lists[0][0..m.slots.getPtr(.in).count], .outputs = lists[1][0..m.slots.getPtr(.out).count] }, .{ .whitespace = .indent_1 });
    if (std.fs.path.dirname(m.file)) |folder| try std.Io.Dir.cwd().createDirPath(io, folder);
    var names_room: [4096]u8 = undefined;
    var small = std.heap.FixedBufferAllocator.init(&names_room);
    try Project.save(io, small.allocator(), m.file, said);
}

/// CoreMIDI's thread.
fn receive(raw: *const anyopaque, context: ?*anyopaque, port: ?*anyopaque) callconv(.c) void {
    const m: *Midi = @ptrCast(@alignCast(context.?));
    m.unpack(raw, @intCast(@intFromPtr(port) - 1));
}
fn receiveOwn(raw: *const anyopaque, context: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    const m: *Midi = @ptrCast(@alignCast(context.?));
    m.unpack(raw, own);
}
/// Packets lie one after another, each on a multiple of four.
fn unpack(m: *Midi, raw: *const anyopaque, port: u8) void {
    const bytes: [*]const u8 = @ptrCast(raw);
    var at: usize = 4;
    for (0..std.mem.readInt(u32, bytes[0..4], .little)) |_| {
        const time = std.mem.readInt(u64, bytes[at..][0..8], .little);
        const len = std.mem.readInt(u16, bytes[at + 8 ..][0..2], .little);
        m.parse(port, if (time == 0) now() else time, bytes[at + 10 ..][0..len]);
        at = std.mem.alignForward(usize, at + 10 + len, 4);
    }
}
fn sizeOf(status: u8) usize {
    return switch (status) {
        0x80...0xbf, 0xe0...0xef, 0xf2 => 3,
        0xc0...0xdf, 0xf1, 0xf3 => 2,
        // System exclusive data and anything unknown is passed over.
        else => 1,
    };
}
pub fn parse(m: *Midi, port: u8, time: u64, data: []const u8) void {
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    var i: usize = 0;
    while (i < data.len) {
        const size = sizeOf(data[i]);
        defer i += size;
        if (i + size > data.len) return;
        var x: [3]u8 = @splat(0);
        @memcpy(x[0..size], data[i..][0..size]);
        if (x[0] < 0x80 or x[1] > 127 or x[2] > 127) continue;
        if (x[0] >= 0xf0) m.beat(port, time, x) else m.hear(port, time, x);
    }
}
fn useOf(m: *const Midi, side: Side, port: u8) Use {
    return @bitCast(m.ports.getPtrConst(side)[port].use.load(.monotonic));
}
/// Clocks. One device leads until it has been silent for a second, or until
/// another one starts while it stands still.
fn beat(m: *Midi, port: u8, time: u64, x: [3]u8) void {
    const what: @FieldType(Follower.Pulse, "what") = switch (x[0]) {
        0xf2 => .place,
        0xf8 => .tick,
        0xfa => .start,
        0xfb => .go_on,
        0xfc => .halt,
        else => return,
    };
    if (!m.useOf(.in, port).sync) return;
    if (m.lead.load(.monotonic) != port) {
        const begins = (what == .start or what == .go_on) and !m.rolls;
        if (m.lead.load(.monotonic) != nobody and !begins and @as(f64, @floatFromInt(time -| m.led)) < second()) return;
        m.lead.store(port, .monotonic);
        m.rolls = false;
        m.engine.nudge.store(m.ports.getPtrConst(.in)[port].offset.load(.monotonic), .monotonic);
    }
    m.led = time;
    if (what == .tick) _ = m.ticks.fetchAdd(1, .monotonic);
    if (what == .start or what == .go_on) m.rolls = true;
    if (what == .halt) m.rolls = false;
    _ = m.engine.pulses.push(.{ .time = time, .what = what, .place = @intCast(@as(u16, x[2]) << 7 | x[1]) });
}
/// Keys, wheels, knobs and buttons.
fn hear(m: *Midi, port: u8, time: u64, x: [3]u8) void {
    _ = m.ports.getPtr(.in)[port].seen.fetchAdd(1, .monotonic);
    const channel: u4 = @truncate(x[0]);
    const a: u7 = @intCast(x[1]);
    const b: u7 = @intCast(x[2]);
    const use = m.useOf(.in, port);
    const ours = use.remote and m.call(port, time, x);
    if (!use.notes) return;
    const hand = &m.hands[port][channel];
    const bit = @as(u128, 1) << a;
    const from = Engine.Played{ .time = time, .port = port, .channel = channel };
    switch (x[0] & 0xf0) {
        0x90, 0x80 => if (x[0] & 0xf0 == 0x90 and b > 0) {
            if (ours) return;
            hand.down |= bit;
            m.play(from, true, a, b);
        } else {
            // Whatever began has to end, whoever wants this key by now.
            if (hand.down & bit == 0) return;
            hand.down &= ~bit;
            m.play(from, false, a, 0);
        },
        0xa0 => if (!ours) m.move(from, midi.pressure, unit(b), a),
        0xb0 => switch (a) {
            120, 123...127 => m.free(from, hand),
            121 => m.rest(from, hand),
            122 => {},
            else => if (!ours) {
                m.move(from, a, unit(b), null);
                if (a == midi.pedal) hand.pedal = b > 0;
            },
        },
        0xd0 => if (!ours) m.move(from, midi.pressure, unit(a), null),
        0xe0 => if (!ours) {
            const v = @as(f32, @floatFromInt(@as(i32, b) << 7 | a)) - 8192;
            m.move(from, midi.bend, v / @as(f32, if (v > 0) 8191 else 8192), null);
        },
        else => {},
    }
}
fn unit(v: u7) f32 {
    return @as(f32, @floatFromInt(v)) / 127;
}
/// Everything ends, also what the pedal holds.
fn free(m: *Midi, from: Engine.Played, hand: *Hand) void {
    while (hand.down != 0) : (hand.down &= hand.down - 1) m.play(from, false, @intCast(@ctz(hand.down)), 0);
    if (hand.pedal) m.move(from, midi.pedal, 0, null);
    hand.pedal = false;
}
/// Everything that somebody holds goes back.
fn rest(m: *Midi, from: Engine.Played, hand: *Hand) void {
    if (hand.moved) for ([_]u8{ midi.modulation, midi.pedal, midi.pedal + 1, midi.pedal + 2, midi.pedal + 3, midi.pedal + 4, midi.pedal + 5, midi.pressure, midi.bend }) |n| m.move(from, n, 0, null);
    hand.moved = false;
    hand.pedal = false;
}
fn play(m: *Midi, from: Engine.Played, on: bool, pitch: u7, velocity: u7) void {
    var p = from;
    p.on = on;
    p.pitch = pitch;
    p.velocity = velocity;
    _ = m.engine.inbox.push(p);
}
fn move(m: *Midi, from: Engine.Played, number: u8, value: f32, pitch: ?u7) void {
    var p = from;
    p.move = .{ .number = number, .value = value, .pitch = pitch };
    m.hands[from.port][from.channel].moved = true;
    _ = m.engine.inbox.push(p);
}
/// A device is gone or was switched off.
fn quiet(m: *Midi, port: u8) void {
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    for (&m.hands[port], 0..) |*hand, channel| {
        const from = Engine.Played{ .time = now(), .port = port, .channel = @intCast(channel) };
        m.rest(from, hand);
        m.free(from, hand);
    }
}
/// Hands a message to the mapping, if it belongs there.
fn call(m: *Midi, port: u8, time: u64, x: [3]u8) bool {
    const c = Remote.Call.from(port, time, x) orelse return false;
    const k = c.key();
    const mine = m.taken[port][c.channel][k / 64].load(.monotonic) >> @intCast(k % 64) & 1 != 0;
    if (!mine and !m.learning.load(.monotonic)) return false;
    if (m.calls.push(c)) if (m.bell.load(.acquire)) |ring| ring();
    return true;
}

/// What the writing thread knows of a device: the notes that it began there, and
/// it ends them itself before it goes elsewhere.
pub const Mouth = struct { endpoint: u32 = 0, use: Use = .{}, held: [16]u128 = @splat(0), moved: u16 = 0, plays: bool = false };
fn deliver(m: *Midi) void {
    var mouths: [most]Mouth = @splat(.{});
    var last: u64 = 0;
    while (true) {
        _ = dispatch_semaphore_wait(m.semaphore.?, std.math.maxInt(u64));
        const quits = m.quit.load(.acquire);
        const lost = m.engine.lost.swap(false, .acq_rel);
        for (&mouths, m.ports.getPtr(.out)) |*x, *p| {
            const end = if (quits) 0 else p.endpoint.load(.acquire);
            const use: Use = if (quits) .{} else @bitCast(p.use.load(.acquire));
            if (x.endpoint != end or lost or x.use.notes and !use.notes) {
                const at = @max(last, now());
                for (&x.held, 0..) |*keys, channel| while (keys.* != 0) : (keys.* &= keys.* - 1) {
                    m.put(x.endpoint, at, .{ 0x80 | @as(u8, @intCast(channel)), @ctz(keys.*), 64 });
                };
                while (x.moved != 0) : (x.moved &= x.moved - 1) m.put(x.endpoint, at, .{ 0xb0 | @as(u8, @ctz(x.moved)), 121, 0 });
            }
            if (x.plays and (x.endpoint != end or !use.sync)) {
                m.put(x.endpoint, now(), .{ 0xfc, 0, 0 });
                x.plays = false;
            }
            x.endpoint = end;
            x.use = use;
        }
        if (quits) return;
        while (m.engine.outbox.pop()) |s| {
            const time = if (s.time == 0) now() else s.time;
            // A release must never overtake its attack.
            if (s.message[0] < 0xf0) last = @max(last, time);
            for (&mouths, m.ports.getPtr(.out)) |*x, *p| if (x.endpoint != 0) {
                const by: i64 = @intFromFloat(@as(f64, @floatFromInt(p.offset.load(.monotonic))) / 1000 * second());
                const at: u64 = @intCast(@max(1, @as(i64, @intCast(if (s.message[0] < 0xf0) last else time)) + by));
                if (if (s.message[0] < 0xf0) take(x, s.message) else goes(x, &s)) {
                    m.put(x.endpoint, at, s.message);
                    if (s.message[0] != 0xf8) _ = p.seen.fetchAdd(1, .monotonic);
                }
            };
        }
        while (m.lights.pop()) |l| {
            const x = &mouths[l.port];
            if (x.endpoint != 0 and x.use.remote) m.put(x.endpoint, now(), l.message);
        }
    }
}
/// Whether a device gets this note or this wheel.
pub fn take(x: *Mouth, message: [3]u8) bool {
    if (!x.use.notes) return false;
    const channel: u4 = @truncate(message[0]);
    const keys = &x.held[channel];
    const bit = @as(u128, 1) << @intCast(message[1]);
    switch (message[0] & 0xf0) {
        0x90 => keys.* |= bit,
        0x80 => {
            // A note that began before this device was chosen has no end here.
            if (keys.* & bit == 0) return false;
            keys.* &= ~bit;
        },
        else => x.moved |= @as(u16, 1) << channel,
    }
    return true;
}
/// Whether it gets this part of the clock. Those who play already are not told
/// again where the song is.
pub fn goes(x: *Mouth, s: *const Engine.Sent) bool {
    if (!x.use.sync or s.late and x.plays) return false;
    switch (s.message[0]) {
        0xfa, 0xfb => x.plays = true,
        0xfc => {
            if (!x.plays) return false;
            x.plays = false;
        },
        else => {},
    }
    return true;
}
fn put(m: *Midi, endpoint: u32, time: u64, message: [3]u8) void {
    if (endpoint == 0) return;
    var l = List{};
    const size = sizeOf(message[0]);
    std.mem.writeInt(u64, l.packet[0..8], time, .little);
    std.mem.writeInt(u16, l.packet[8..10], @intCast(size), .little);
    l.packet[10..13].* = message;
    _ = if (endpoint == m.source) MIDIReceived(m.source, &l) else MIDISend(m.out_port, endpoint, &l);
}
test {
    _ = @import("midi_tests.zig");
}
