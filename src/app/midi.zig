//! MIDI devices through CoreMIDI. Notes come in on CoreMIDI's own thread and
//! wait in the engine's inbox. A second thread empties the outbox, so the
//! audio thread never talks to the system.
const std = @import("std");
const Engine = @import("../rack/engine.zig");
const Midi = @This();
const Text = *anyopaque;
const Timebase = extern struct { numer: u32, denom: u32 };
const List = extern struct {
    count: u32 = 1,
    /// The time, the length and the bytes, without the padding that Zig would add.
    packet: [14]u8 = @splat(0),
};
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
extern fn MIDIInputPortCreate(u32, Text, *const fn (*const anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) void, ?*anyopaque, *u32) i32;
extern fn MIDIOutputPortCreate(u32, Text, *u32) i32;
extern fn MIDISourceCreate(u32, Text, *u32) i32;
extern fn MIDIPortConnectSource(u32, u32, ?*anyopaque) i32;
extern fn MIDIPortDisconnectSource(u32, u32) i32;
extern fn MIDIGetNumberOfSources() usize;
extern fn MIDIGetSource(usize) u32;
extern fn MIDIGetNumberOfDestinations() usize;
extern fn MIDIGetDestination(usize) u32;
extern fn MIDIObjectGetStringProperty(u32, Text, *?Text) i32;
extern fn MIDIReceived(u32, *const List) i32;
extern fn MIDISend(u32, u32, *const List) i32;
extern const kMIDIPropertyDisplayName: Text;
const utf8 = 0x08000100;
const Notice = extern struct { id: i32, size: u32 };

pub const max_ports = 32;
pub const Port = struct { endpoint: u32, name: [48]u8, len: usize };
/// The devices that are there now, as the menus show them. Main thread.
pub const Ports = struct {
    items: [max_ports]Port = undefined,
    count: usize = 0,
    pub fn slice(p: *const Ports) []const Port {
        return p.items[0..p.count];
    }
};

engine: *Engine,
client: u32 = 0,
in_port: u32 = 0,
out_port: u32 = 0,
/// What other programs see as a device called Symbiosis.
source: u32 = 0,
inputs: Ports = .{},
outputs: Ports = .{},
/// Null listens to every device.
input: ?u32 = null,
listening: bool = true,
/// The devices came or went.
stale: bool = false,
/// Where notes go: nowhere, to `source`, or to a device.
target: std.atomic.Value(u32) = .init(0),
semaphore: *anyopaque,
thread: std.Thread = undefined,
quit: std.atomic.Value(bool) = .init(false),

// Only the thread that reads the devices. The pedal keeps notes down.
pedal: bool = false,
kept: u128 = 0,
down: u128 = 0,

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
pub fn open(alloc: std.mem.Allocator, engine: *Engine) !*Midi {
    const m = try alloc.create(Midi);
    errdefer alloc.destroy(m);
    m.* = .{ .engine = engine, .semaphore = dispatch_semaphore_create(0) orelse return error.Midi };
    errdefer dispatch_release(m.semaphore);
    const name = text("Symbiosis");
    defer CFRelease(name);
    if (MIDIClientCreate(name, &changed, m, &m.client) != 0) return error.Midi;
    errdefer _ = MIDIClientDispose(m.client);
    if (MIDIInputPortCreate(m.client, name, &receive, m, &m.in_port) != 0 or
        MIDIOutputPortCreate(m.client, name, &m.out_port) != 0 or
        MIDISourceCreate(m.client, name, &m.source) != 0) return error.Midi;
    m.thread = try std.Thread.spawn(.{}, deliver, .{m});
    m.send(m.source);
    m.scan();
    return m;
}
/// The audio device must have stopped.
pub fn close(m: *Midi, alloc: std.mem.Allocator) void {
    m.quit.store(true, .release);
    m.wake();
    m.thread.join();
    _ = MIDIClientDispose(m.client);
    dispatch_release(m.semaphore);
    alloc.destroy(m);
}
/// Audio thread: there is something in the outbox.
pub fn wake(m: *Midi) void {
    _ = dispatch_semaphore_signal(m.semaphore);
}
fn changed(_: *const Notice, context: ?*anyopaque) callconv(.c) void {
    const m: *Midi = @ptrCast(@alignCast(context.?));
    m.stale = true;
}

/// Main thread: look at the devices again, and connect the chosen ones.
pub fn scan(m: *Midi) void {
    m.stale = false;
    for (m.inputs.slice()) |p| _ = MIDIPortDisconnectSource(m.in_port, p.endpoint);
    m.inputs.count = 0;
    m.outputs.count = 0;
    var found = m.input == null;
    // Our own port is left out, or every note would come back.
    for (0..MIDIGetNumberOfSources()) |i| if (MIDIGetSource(i) != m.source) {
        list(&m.inputs, MIDIGetSource(i));
        found = found or MIDIGetSource(i) == m.input.?;
    };
    if (!found) m.input = null;
    found = m.target.load(.monotonic) == 0 or m.target.load(.monotonic) == m.source;
    for (0..MIDIGetNumberOfDestinations()) |i| {
        list(&m.outputs, MIDIGetDestination(i));
        found = found or MIDIGetDestination(i) == m.target.load(.monotonic);
    }
    if (!found) m.send(m.source);
    if (!m.listening) return;
    for (m.inputs.slice()) |p| if (m.input == null or m.input.? == p.endpoint) {
        _ = MIDIPortConnectSource(m.in_port, p.endpoint, null);
    };
}
fn list(ports: *Ports, endpoint: u32) void {
    if (endpoint == 0 or ports.count == max_ports) return;
    const p = &ports.items[ports.count];
    p.* = .{ .endpoint = endpoint, .name = undefined, .len = 0 };
    var name: ?Text = null;
    if (MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name) == 0) if (name) |n| {
        if (CFStringGetCString(n, &p.name, p.name.len, utf8) != 0) p.len = std.mem.findScalar(u8, &p.name, 0) orelse 0;
        CFRelease(n);
    };
    ports.count += 1;
}
fn send(m: *Midi, target: u32) void {
    m.target.store(target, .release);
    m.engine.sending.store(target != 0, .release);
    m.wake();
}
/// Steps through: every device, each device alone, none.
pub fn nextInput(m: *Midi) void {
    const all = m.inputs.slice();
    if (!m.listening) {
        m.listening = true;
        m.input = null;
    } else {
        const at: usize = if (m.input) |e| for (all, 0..) |p, i| {
            if (p.endpoint == e) break i + 1;
        } else 0 else 0;
        // With a single device, that device and all of them are the same.
        if (at < all.len and all.len > 1) m.input = all[at].endpoint else m.listening = false;
    }
    m.scan();
}
/// Steps through: the port that other programs see, each device, none.
pub fn nextOutput(m: *Midi) void {
    const all = m.outputs.slice();
    const t = m.target.load(.monotonic);
    if (t == 0) return m.send(m.source);
    const at: usize = if (t == m.source) 0 else for (all, 0..) |p, i| {
        if (p.endpoint == t) break i + 1;
    } else all.len;
    m.send(if (at < all.len) all[at].endpoint else 0);
}
pub fn inputName(m: *const Midi) []const u8 {
    if (!m.listening) return "OFF";
    if (m.inputs.count == 0) return "NO DEVICE";
    if (m.input == null and m.inputs.count > 1) return "ALL DEVICES";
    for (m.inputs.slice()) |*p| if (m.input == null or p.endpoint == m.input.?) return p.name[0..p.len];
    return "";
}
pub fn outputName(m: *const Midi) []const u8 {
    const t = m.target.load(.monotonic);
    if (t == 0) return "OFF";
    if (t == m.source) return "SYMBIOSIS PORT";
    for (m.outputs.slice()) |*p| if (p.endpoint == t) return p.name[0..p.len];
    return "";
}

/// CoreMIDI's thread. Packets lie one after another, each on a multiple of four.
fn receive(raw: *const anyopaque, context: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    const m: *Midi = @ptrCast(@alignCast(context.?));
    const bytes: [*]const u8 = @ptrCast(raw);
    var at: usize = 4;
    for (0..std.mem.readInt(u32, bytes[0..4], .little)) |_| {
        const time = std.mem.readInt(u64, bytes[at..][0..8], .little);
        const len = std.mem.readInt(u16, bytes[at + 8 ..][0..2], .little);
        m.parse(if (time == 0) now() else time, bytes[at + 10 ..][0..len]);
        at = std.mem.alignForward(usize, at + 10 + len, 4);
    }
}
pub fn parse(m: *Midi, time: u64, data: []const u8) void {
    var i: usize = 0;
    while (i < data.len) {
        const status = data[i];
        const size: usize = switch (status) {
            0x80...0xbf, 0xe0...0xef, 0xf2 => 3,
            0xc0...0xdf, 0xf1, 0xf3 => 2,
            // System exclusive data and anything unknown is passed over.
            else => 1,
        };
        defer i += size;
        if (i + size > data.len) return;
        if (size != 3 or status > 0xbf or data[i + 1] > 127 or data[i + 2] > 127) continue;
        const a: u7 = @intCast(data[i + 1]);
        const b: u7 = @intCast(data[i + 2]);
        const bit = @as(u128, 1) << a;
        switch (status & 0xf0) {
            0x90, 0x80 => if (status & 0xf0 == 0x90 and b > 0) {
                // A key that the pedal still holds is struck again.
                if (m.kept & bit != 0) m.play(time, false, a, 0);
                m.kept &= ~bit;
                m.down |= bit;
                m.play(time, true, a, b);
            } else {
                m.down &= ~bit;
                if (m.pedal) m.kept |= bit else m.play(time, false, a, 0);
            },
            0xb0 => switch (a) {
                64 => {
                    m.pedal = b >= 64;
                    if (!m.pedal) m.free(time, &m.kept);
                },
                120, 123 => {
                    m.free(time, &m.kept);
                    m.free(time, &m.down);
                },
                else => {},
            },
            else => {},
        }
    }
}
fn free(m: *Midi, time: u64, keys: *u128) void {
    while (keys.* != 0) : (keys.* &= keys.* - 1) m.play(time, false, @intCast(@ctz(keys.*)), 0);
}
fn play(m: *Midi, time: u64, on: bool, pitch: u7, velocity: u7) void {
    _ = m.engine.inbox.push(.{ .time = time, .on = on, .pitch = pitch, .velocity = velocity });
}

/// The thread that writes to the devices. It knows which notes it began, and
/// ends them itself before it goes elsewhere.
fn deliver(m: *Midi) void {
    var held: [16]u128 = @splat(0);
    var target: u32 = 0;
    var last: u64 = 0;
    while (true) {
        _ = dispatch_semaphore_wait(m.semaphore, std.math.maxInt(u64));
        const quit = m.quit.load(.acquire);
        const want = if (quit) 0 else m.target.load(.acquire);
        if (want != target or m.engine.lost.swap(false, .acq_rel)) {
            for (&held, 0..) |*keys, channel| while (keys.* != 0) : (keys.* &= keys.* - 1) {
                m.write(target, @max(last, now()), .{ 0x80 | @as(u8, @intCast(channel)), @ctz(keys.*), 64 });
            };
            target = want;
        }
        if (quit) return;
        while (m.engine.outbox.pop()) |s| {
            const keys = &held[s.message[0] & 15];
            const bit = @as(u128, 1) << @intCast(s.message[1]);
            const on = s.message[0] & 0xf0 == 0x90;
            // A note that began before this device was chosen has no end here.
            if (target == 0 or !on and keys.* & bit == 0) continue;
            // A release must never overtake its attack.
            last = @max(last, if (s.time == 0) now() else s.time);
            m.write(target, last, s.message);
            if (on) keys.* |= bit else keys.* &= ~bit;
        }
    }
}
fn write(m: *Midi, target: u32, time: u64, message: [3]u8) void {
    if (target == 0) return;
    var l = List{};
    std.mem.writeInt(u64, l.packet[0..8], time, .little);
    std.mem.writeInt(u16, l.packet[8..10], 3, .little);
    l.packet[10..13].* = message;
    _ = if (target == m.source) MIDIReceived(m.source, &l) else MIDISend(m.out_port, target, &l);
}

test "notes, the pedal and running controllers become plain key presses" {
    var engine = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    var m = Midi{ .engine = &engine, .semaphore = undefined };
    const expect = std.testing.expectEqual;
    m.parse(7, &.{ 0x90, 60, 100, 0xb0, 1, 5, 0x92, 64, 90, 0xf0, 1, 2, 0xf7, 0x90, 60, 0 });
    for ([_]Engine.Played{ .{ .time = 7, .on = true, .pitch = 60, .velocity = 100 }, .{ .time = 7, .on = true, .pitch = 64, .velocity = 90 }, .{ .time = 7, .on = false, .pitch = 60, .velocity = 0 } }) |want| try expect(want, engine.inbox.pop().?);
    m.parse(8, &.{ 0xb0, 64, 127, 0x80, 64, 0 });
    try expect(null, engine.inbox.pop());
    m.parse(9, &.{ 0xb0, 64, 0 });
    try expect(Engine.Played{ .time = 9, .on = false, .pitch = 64, .velocity = 0 }, engine.inbox.pop().?);
    m.parse(10, &.{ 0x90, 61 });
    try expect(null, engine.inbox.pop());
}
// Two programs and a cable between them, without any device.
test "the port that other programs see carries a note with its time" {
    var engine = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    // Machines without a MIDI server cannot run this.
    const m = Midi.open(std.testing.allocator, &engine) catch return error.SkipZigTest;
    defer m.close(std.testing.allocator);
    var other = Engine{ .alloc = std.testing.allocator, .rate = 48000 };
    const n = try Midi.open(std.testing.allocator, &other);
    defer n.close(std.testing.allocator);
    // Listen to the first one only, whatever else is plugged in.
    n.input = m.source;
    n.scan();
    try std.testing.expectEqual(m.source, n.input.?);
    const time = now() + @as(u64, @intFromFloat(0.005 * second()));
    try std.testing.expect(engine.outbox.push(.{ .time = time, .message = .{ 0x90, 72, 99 } }));
    m.wake();
    const got = for (0..2000) |_| {
        if (other.inbox.pop()) |p| break p;
        std.Thread.yield() catch {};
        const until = now() + @as(u64, @intFromFloat(0.001 * second()));
        while (now() < until) std.atomic.spinLoopHint();
    } else return error.NothingArrived;
    try std.testing.expectEqual(Engine.Played{ .time = time, .on = true, .pitch = 72, .velocity = 99 }, got);
    // Turning the output off ends the note.
    m.send(0);
    for (0..2000) |_| {
        if (other.inbox.pop()) |p| return std.testing.expect(!p.on and p.pitch == 72);
        const until = now() + @as(u64, @intFromFloat(0.001 * second()));
        while (now() < until) std.atomic.spinLoopHint();
    }
    return error.NoteHangs;
}
