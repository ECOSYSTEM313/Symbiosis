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
const Stream = @import("../rack/ring.zig").Stream;
const Follower = @import("../rack/sync.zig");
const Mtc = @import("mtc.zig");
const Tempo = @import("../rack/tempo.zig");
const Remote = @import("remote.zig");
const Project = @import("project.zig");
const Midi = @This();
const Atomic = @import("wide").Value;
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
extern fn dispatch_time(u64, i64) u64;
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
extern "c" fn usleep(u32) c_int;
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
    /// It gets the time of the song as MIDI time code. What comes in is heard
    /// from any device that the song may follow.
    code: bool = false,
    _: u4 = 0,
};
pub const What = enum { notes, sync, remote, code };
/// A device keeps its place, and with it its switches, while it is unplugged.
pub const Slot = struct {
    name: Label = .{},
    /// Zero while it is not there.
    endpoint: u32 = 0,
    /// How the system tells two devices of the same kind apart.
    unique: i32 = 0,
    use: Use = .{},
    /// A temporary WING DAW assignment enabled MAP. Do not persist it.
    wing_map: bool = false,
    /// The control surface that this is, if somebody has chosen one. Without that it goes
    /// by the name, and `-` says that it is none.
    surface: Label = .{},
    /// Its lamps have been switched on once, because it is such a device.
    met: bool = false,
    /// In milliseconds: how much later than this leader the song is heard, or
    /// how much later than the song this device plays.
    offset: i32 = 0,

    pub fn accepts(slot: *const Slot, f: *const Remote.Source) bool {
        if (slot.endpoint == 0 or !slot.use.remote) return false;
        if (f.input) |uid| {
            if (uid != 0) return slot.unique == uid;
        } else if (f.device.len == 0) return true;
        return std.mem.eql(u8, f.device.text(), slot.name.text());
    }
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
/// A message to one device alone. A longer one says how many bytes of `letters` belong
/// to it. A firm one also goes to a device whose lamps have just been switched off,
/// because it says goodbye.
pub const Light = struct { port: u8, expected: u32 = 0, message: [3]u8 = @splat(0), long: u32 = 0, firm: bool = false };
/// Discovery has a private queue. The monitor can still consume its own long
/// messages. No allocations or parsing of manufacturer data on the input thread.
pub const Observation = struct {
    time: u64,
    length: u8,
    bytes: [17]u8 = @splat(0),
};
/// Something that came in, for whoever wants to see all of it. A longer one has its
/// bytes in `tales`.
pub const Heard = struct { port: u8, time: u64, message: [3]u8 = @splat(0), long: u32 = 0 };
/// The longest data that is taken from a device in one piece.
pub const longest = 1 << 15;
/// The key that a pad plays instead of its own number, the channel, and how hard, unless
/// that is up to the pad.
pub const Pad = packed struct(u32) {
    pitch: u7 = 0,
    channel: u4 = 0,
    on: bool = false,
    velocity: u7 = 0,
    /// A select, mute or solo gesture should edit this pad silently.
    editable: bool = false,
    page_key: bool = false,
    _: u11 = 0,
};

/// Input-thread page switching. Only one of the four page controls plays
/// notes. A zero byte denotes a control reserved for a manual mapping.
pub const PadPages = packed struct(u64) {
    note: u8 = 0,
    session: u8 = 0,
    mixer: u8 = 0,
    steps: u8 = 0,
    shift: u8 = 0,
    scales: u8 = 0,
    melodic: bool = false,
    pressure: bool = false,
    bend: bool = false,
    _: u13 = 0,

    fn held(code: u8, buttons: u128) bool {
        return code != 0 and buttons & (@as(u128, 1) << @intCast(code - 1)) != 0;
    }
};

pub const PadMode = enum(u8) {
    silent,
    play,
    split,
    melody,

    pub fn note(old: PadMode, melodic: bool, shifted: bool) PadMode {
        if (!melodic) return .play;
        if (shifted) return if (old == .split) .play else .split;
        return if (old == .play) .melody else .play;
    }
};

/// A track selection and a layout change can arrive in one packet. At
/// that point the parser still knows the previous instrument. Reconcile
/// after handling its calls, without racing a newer packet or waiting for it.
pub fn padLayout(m: *Midi, port: usize, pages: PadPages, mode: PadMode) void {
    m.pad_pages[port].store(@bitCast(pages), .release);
    if (mode == m.pad_notes[port].load(.acquire)) return;
    if (!std.c.os_unfair_lock_trylock(&m.lock)) return;
    defer std.c.os_unfair_lock_unlock(&m.lock);
    if (m.calls.empty()) m.pad_notes[port].store(mode, .release);
}

/// Publish the held Push Repeat button and its division, or zero on release.
/// The audio thread owns the held pitches and all timing.
pub fn padRepeat(m: *Midi, port: usize, ticks: u32) void {
    m.engine.pad_repeat.set(port, ticks);
}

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
/// The outputs that a Hardware Synth plays, one bit each. They get no other notes.
claimed: u32 = 0,
/// Counts these changes.
turns: u32 = 1,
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
// A full lamp queue must never strand an acquired APC64 in DAW mode.
apc_end: [most]Atomic(u32) = @splat(.init(0)),
letters: Stream(1 << 17) = .{},
/// What pads play while they are keys. See `Pad`.
pads: [most][16][128]Atomic(u32) = @splat(@splat(@splat(.init(0)))),
/// Up to three controller numbers that silence editable pads while held.
/// Each byte is CC + 1, or zero when unassigned. The UI publishes them
/// together, so a button and hit in the same incoming packet work too.
pad_modifiers: [most]Atomic(u32) = @splat(.init(0)),
pad_pages: [most]Atomic(u64) = @splat(.init(0)),
pad_notes: [most]Atomic(PadMode) = @splat(.init(.silent)),
/// A lost button-up in a full UI queue must still end a held roll.
repeat_down: [most]Atomic(bool) = @splat(.init(false)),
/// Everything that this device says is also `heard`. Long data always is.
watched: Atomic(u8) = .init(nobody),
survey: u8 = nobody, // protected by lock
observations: Ring(Observation, 2048) = .{},
heard: Ring(Heard, 512) = .{},
tales: Stream(1 << 17) = .{},
/// Another computer on the network gets the clock of the song as well, and may lead
/// instead of all devices. See `nearby.zig`.
outside: ?*const Outside = null,
gate: std.c.os_unfair_lock = .{},
outside_leads: Atomic(bool) = .init(false),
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
/// What every pad began, so that it can end that.
began: [most][16][128]Pad = @splat(@splat(@splat(.{}))),
/// Long data that has begun and not ended.
tale: [most]struct { bytes: [longest]u8 = undefined, count: usize = 0, on: bool = false } = @splat(.{}),
/// Time code that comes in, from which device, and when each one ticked a clock
/// of its own, which counts for more.
reader: Mtc.Reader = .{},
/// Where the tempo of the song changes, for time code. The main thread writes it.
bends: [Tempo.most]Tempo.Step = undefined,
bend_count: usize = 0,
reads: u8 = nobody,
clocked: [most]u64 = @splat(0),
/// Whether the thread that writes has to watch for the end of it.
reading: Atomic(bool) = .init(false),
/// When the leader was heard last, and whether it plays.
led: u64 = 0,
rolls: bool = false,
/// Whether anything but keys has moved, whether the pedal is down, and the keys
/// that are.
const Hand = struct {
    /// Count channel messages even when a particular CC goes straight
    /// to the track. A multipart control must not span those messages.
    ordinal: u32 = 0,
    moved: bool = false,
    pedal: bool = false,
    down: u128 = 0,
    /// Subset of sounding pitches owned by translated pads. A silent
    /// control may have the same raw number as another pad's pitch.
    pad_down: u128 = 0,
    buttons: u128 = 0,
    bent: bool = false,
    pressed: bool = false,
};
pub const nobody = 255;
/// Called on the thread that writes, with every part of the clock and when it is heard.
pub const Outside = struct { context: *anyopaque, send: *const fn (*anyopaque, *const Engine.Sent) void };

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
    // What was just sent, such as the goodbye to a grid, still has to leave the system.
    _ = usleep(50_000);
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
fn nameOf(end: u32) Label {
    var name: ?Text = null;
    if (MIDIObjectGetStringProperty(end, kMIDIPropertyDisplayName, &name) != 0) return .from("Device");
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
    var sync = m.outside != null;
    for (std.enums.values(Side)) |side| for (m.slots.getPtr(side).slice(), m.ports.getPtr(side)[0..m.slots.getPtr(side).count], 0..) |*s, *p, i| {
        const was: Use = @bitCast(p.use.load(.monotonic));
        const use = m.useNow(side, i);
        const moved = p.endpoint.load(.monotonic) != s.endpoint;
        const began = side == .out and s.endpoint != 0 and (s.use.sync and (!was.sync or moved) or s.use.code and (!was.code or moved));
        p.endpoint.store(s.endpoint, .release);
        p.offset.store(s.offset, .monotonic);
        p.use.store(@bitCast(use), .release);
        if (began) m.engine.recall.store(true, .release);
        if (side == .in or s.endpoint == 0) continue;
        notes = notes or use.notes;
        sync = sync or use.sync or use.code;
    };
    m.engine.sending.store(notes, .release);
    m.engine.ticking.store(sync, .release);
    const lead = m.lead.load(.monotonic);
    if (lead != nobody) m.engine.nudge.store(m.slots.getPtr(.in).items[lead].offset, .monotonic);
    m.news = true;
    m.turns +%= 1;
    m.wake();
}
/// What a device is there for right now.
fn useNow(m: *const Midi, side: Side, i: usize) Use {
    const s = &m.slots.getPtrConst(side).items[i];
    if (s.endpoint == 0) return .{};
    var use = s.use;
    if (side == .out and m.takes(i)) use.notes = false;
    return use;
}
/// Whether a Hardware Synth plays this output.
pub fn takes(m: *const Midi, i: usize) bool {
    return m.claimed >> @intCast(i) & 1 != 0;
}
/// Which outputs they play from now on. True if that is something new.
pub fn claim(m: *Midi, all: u32) bool {
    if (all == m.claimed) return false;
    m.claimed = all;
    m.tell();
    return true;
}
/// Turns one of the switches of a device.
pub fn flip(m: *Midi, side: Side, i: usize, what: What) void {
    const s = &m.slots.getPtr(side).items[i];
    if (what == .remote) s.wing_map = false;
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
/// The names of the outputs that are there, by their ports.
pub fn outs(m: *const Midi, to: *[most]Label) void {
    to.* = @splat(.{});
    const all = m.slots.getPtrConst(.out);
    for (all.items[0..all.count], to[0..all.count]) |*s, *l| if (s.endpoint != 0) {
        l.* = s.name;
    };
}
/// Which output is in this place now. Zero if it is gone.
pub fn endpoint(m: *const Midi, port: u8) u32 {
    if (port >= most) return 0;
    return m.ports.getPtrConst(.out)[port].endpoint.load(.acquire);
}
/// The place of a device that is there and may turn knobs or has lamps.
pub fn find(m: *const Midi, side: Side, name: *const Label) ?u8 {
    const all = m.slots.getPtrConst(side);
    for (all.items[0..all.count], 0..) |*s, i| if (s.endpoint != 0 and s.use.remote and std.mem.eql(u8, s.name.text(), name.text())) return @intCast(i);
    return null;
}
pub fn accepts(m: *const Midi, f: *const Remote.Source, port: u8) bool {
    const all = m.slots.getPtrConst(.in);
    return port < all.count and all.items[port].accepts(f);
}
/// The current input, including a device which has exchanged labels with a twin.
pub fn inputFor(m: *const Midi, f: *const Remote.Source) ?u8 {
    const all = m.slots.getPtrConst(.in);
    for (all.items[0..all.count], 0..) |*slot, i| {
        if (slot.accepts(f)) return @intCast(i);
    }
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
/// Any message to one device, also a long one. They arrive in the order in which they
/// were sent, together with the lamps. False if there is no more room.
pub fn send(m: *Midi, port: usize, bytes: []const u8, firm: bool) bool {
    return m.enqueue(port, bytes, firm, 0);
}
/// Messages for an identified surface must never follow a reused slot.
pub fn surfaceMessage(m: *Midi, port: u8, expected: u32, bytes: []const u8) bool {
    if (port == own or expected == 0 or m.endpoint(port) != expected or m.apc_end[port].load(.acquire) != 0) return false;
    return m.enqueue(port, bytes, false, expected);
}

/// A final endpoint-bound clear when LIGHTS has just been switched off.
pub fn finishSurface(m: *Midi, port: u8, expected: u32, bytes: []const u8) bool {
    if (port == own or expected == 0 or m.endpoint(port) != expected) return false;
    return m.enqueue(port, bytes, true, expected);
}
pub const apc_off = [_]u8{ 0xf0, 0x47, 0, 0x53, 0x1c, 0, 1, 0, 0xf7 };

/// Only the matching DAW endpoint may receive the final mode release.
pub fn releaseApc64(m: *Midi, port: u8, expected: u32) void {
    if (expected == 0 or m.endpoint(port) != expected or port == own) return;
    if (!m.enqueue(port, &apc_off, true, expected)) {
        m.apc_end[port].store(expected, .release);
        m.wake();
    }
}
/// Only the universal non-realtime identity inquiry may bypass LIGHTS here.
/// Bind it to this endpoint, even if a different device takes its slot.
pub fn inquire(m: *Midi, port: u8, expected: u32) bool {
    if (port == own or port >= most or expected == 0 or m.endpoint(port) != expected) return false;
    return m.enqueue(port, &@import("midi_observe.zig").inquiry, true, expected);
}
/// Explicitly select an already-installed oscillator. Both CCs travel
/// together and a recycled numeric port cannot take the packet.
pub fn selectXd(m: *Midi, channel: u4, slot: u4) bool {
    const Xd = @import("minilogue.zig");
    const i = Xd.port(m, .out) orelse return false;
    const expected = m.slots.getPtr(.out).items[i].endpoint;
    if (expected == 0 or m.endpoint(i) != expected) return false;
    return m.enqueue(i, &Xd.select(channel, slot), true, expected);
}
/// Only an explicit read on the Symbiosis PRO-8000 panel may issue this query.
pub fn requestPro800(m: *Midi, token: u7) bool {
    const Pro = @import("pro800.zig");
    const p = Pro.Ports.find(m) orelse return false;
    if (m.stale.load(.acquire) or m.endpoint(p.output) != p.destination) return false;
    return m.enqueue(p.output, &Pro.request(token), true, p.destination);
}

/// Read-only transactions have an explicit destination even if the port
/// table changes while their requests are waiting in the output queue.
pub fn requestEdit(m: *Midi, p: @import("synth_editor.zig").Ports, request: []const u8) bool {
    if (!p.connected(m) or m.endpoint(p.output) != p.destination) return false;
    return m.enqueue(p.output, request, true, p.destination);
}

/// Only addressed performance parameters are available on this path.
pub fn modelDSetting(m: *Midi, out: @import("analog_synth.zig").Output, device_id: u4, param: @import("analog_synth.zig").Parameter, value: u7) bool {
    if (!out.current(m, .model_d)) return false;
    const message = param.message(device_id, value) orelse return false;
    return m.enqueue(out.index, &message, true, out.endpoint);
}

/// Explicit WING connection only. The MIDI output thread checks the
/// endpoint again immediately before transmission, including queued SysEx.
pub fn wingMessage(m: *Midi, port: u8, expected: u32, bytes: []const u8) bool {
    if (m.stale.load(.acquire) or port == own or port >= most or expected == 0 or m.endpoint(port) != expected or bytes.len == 0) return false;
    return m.enqueue(port, bytes, true, expected);
}

/// Two volatile voice trims. Keep both NRPNs in one endpoint-bound packet.
pub fn pro800Voices(m: *Midi, ports: @import("pro800.zig").Ports, channel: u4, values: [2]u14) bool {
    if (!ports.connected(m) or m.endpoint(ports.output) != ports.destination) return false;
    var packet: [24]u8 = undefined;
    var room: [midi.Phrase.most]u8 = undefined;
    for (values, 0..) |v, i| {
        const nrpn = @import("../rack/courier.zig").encode(.{ .mode = .nrpn, .number = @intCast(10624 + i) }, channel, v, &room) catch return false;
        @memcpy(packet[i * 12 ..][0..12], nrpn);
    }
    return m.enqueue(ports.output, &packet, true, ports.destination);
}

fn enqueue(m: *Midi, port: usize, bytes: []const u8, firm: bool, expected: u32) bool {
    if (bytes.len == 0) return true;
    if (m.lights.free() == 0) return false;
    var l = Light{ .port = @intCast(port), .firm = firm, .expected = expected };
    if (bytes.len <= 3 and bytes[0] >= 0x80 and bytes[0] < 0xf0 and sizeOf(bytes[0]) == bytes.len) {
        @memcpy(l.message[0..bytes.len], bytes);
    } else {
        if (!m.letters.push(bytes)) return false;
        l.long = @intCast(bytes.len);
    }
    _ = m.lights.push(l);
    m.wake();
    return true;
}
/// The bytes of something long that was `heard`, into `out`. The rest is passed over.
pub fn fetch(m: *Midi, h: *const Heard, out: []u8) []u8 {
    const n = @min(out.len, h.long);
    m.tales.pop(out[0..n]);
    m.tales.skip(h.long - n);
    return out[0..n];
}

const File = struct {
    symbiosis: u32 = 1,
    takeover: []const u8 = "jump",
    inputs: []const Entry = &.{},
    outputs: []const Entry = &.{},
    const Entry = struct { name: []const u8, notes: bool = false, sync: bool = false, map: bool = false, offset: i32 = 0, surface: []const u8 = "", met: bool = false, code: bool = false };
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
        all.items[i].use = .{ .notes = e.notes, .sync = e.sync, .remote = e.map, .code = e.code };
        all.items[i].offset = std.math.clamp(e.offset, offsets[0], offsets[1]);
        all.items[i].surface = .from(e.surface);
        all.items[i].met = e.met;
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
        e.* = .{ .name = s.name.text(), .notes = s.use.notes, .sync = s.use.sync, .map = s.use.remote and !s.wing_map, .code = s.use.code, .offset = s.offset, .surface = s.surface.text(), .met = s.met };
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
/// On ARM each packet begins on a multiple of four. On Intel they lie packed, one right
/// behind the other.
pub const packet_step: usize = if (@import("builtin").cpu.arch == .aarch64) 4 else 1;
fn unpack(m: *Midi, raw: *const anyopaque, port: u8) void {
    m.walk(raw, port, packet_step);
}
/// Packets lie one after another, each on a multiple of `step`. Tests walk both ways.
pub fn walk(m: *Midi, raw: *const anyopaque, port: u8, step: usize) void {
    const bytes: [*]const u8 = @ptrCast(raw);
    var at: usize = 4;
    for (0..std.mem.readInt(u32, bytes[0..4], .little)) |_| {
        const time = std.mem.readInt(u64, bytes[at..][0..8], .little);
        const len = std.mem.readInt(u16, bytes[at + 8 ..][0..2], .little);
        m.parse(port, if (time == 0) now() else time, bytes[at + 10 ..][0..len]);
        at = std.mem.alignForward(usize, at + 10 + len, step);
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
    const tale = &m.tale[port];
    while (i < data.len) {
        const c = data[i];
        // Long data goes on over several packets, and a clock may tick within it.
        if (c == 0xf0) {
            tale.on = true;
            tale.count = 0;
        }
        if (tale.on and (c < 0x80 or c == 0xf0 or c == 0xf7)) {
            // Behind the longest one nothing is kept, not even its end.
            if (tale.count < longest) tale.bytes[tale.count] = c;
            tale.count += 1;
            i += 1;
            if (c == 0xf7) m.finish(port, time);
            continue;
        }
        // Without an end it was broken off.
        if (c < 0xf8) tale.on = false;
        const size = sizeOf(c);
        defer i += size;
        if (i + size > data.len) return;
        var x: [3]u8 = @splat(0);
        @memcpy(x[0..size], data[i..][0..size]);
        if (x[0] < 0x80 or x[1] > 127 or x[2] > 127) continue;
        if (x[0] < 0xf8 and m.watched.load(.monotonic) == port) _ = m.heard.push(.{ .port = port, .time = time, .message = x });
        if (m.survey == port and (x[0] < 0xf0 or x[0] == 0xf8 or x[0] >= 0xfa and x[0] <= 0xfc)) {
            var event = Observation{ .time = time, .length = @intCast(size) };
            @memcpy(event.bytes[0..3], &x);
            _ = m.observations.push(event);
            // Isolate test gestures. Clock and transport still follow the
            // port's SYNC preference, and other devices play normally.
            if (x[0] < 0xf0) continue;
        }
        if (x[0] >= 0xf0) m.beat(port, time, x) else m.hear(port, time, x);
    }
}
/// Long data is complete. The main thread looks at it.
fn finish(m: *Midi, port: u8, time: u64) void {
    const x = &m.tale[port];
    x.on = false;
    _ = m.ports.getPtr(.in)[port].seen.fetchAdd(1, .monotonic);
    if (port == m.survey and x.count <= 17) {
        var event = Observation{ .time = time, .length = @intCast(x.count) };
        @memcpy(event.bytes[0..x.count], x.bytes[0..x.count]);
        _ = m.observations.push(event);
    }
    const all = x.bytes[0..@min(x.count, x.bytes.len)];
    if (x.count == 10 and all[1] == 0x7f and all[3] == 1 and all[4] == 1 and m.heeds(port, time)) {
        m.reads = port;
        for (m.reader.whole(all, time, m.course()).slice()) |p| m.follow(port, p);
        m.reading.store(false, .release);
    }
    // Order view changes with the first press in that view. Monitoring
    // uses a separate queue and may be serviced one refresh later.
    if (x.count <= longest) {
        if (@import("surface/xl.zig").read(all)) |template| {
            if (m.queueCall(.{ .time = time, .port = port, .kind = .note, .value = 0, .xl_template = template })) {
                if (m.bell.load(.acquire)) |ring| ring();
            }
        }
        if (@import("surface/apc64_report.zig").read(all)) |report| {
            if (m.queueCall(.{ .time = time, .port = port, .kind = .note, .value = 0, .apc_report = report })) {
                if (m.bell.load(.acquire)) |ring| ring();
            }
        }
    }
    if (x.count > longest or m.heard.free() == 0 or !m.tales.push(x.bytes[0..x.count])) return;
    _ = m.heard.push(.{ .port = port, .time = time, .long = @intCast(x.count) });
}
fn useOf(m: *const Midi, side: Side, port: u8) Use {
    return @bitCast(m.ports.getPtrConst(side)[port].use.load(.monotonic));
}
/// Clocks. One device leads until it has been silent for a second, or until
/// another one starts while it stands still.
fn beat(m: *Midi, port: u8, time: u64, x: [3]u8) void {
    const what: @FieldType(Follower.Pulse, "what") = switch (x[0]) {
        0xf1 => return m.timecode(port, time, @intCast(x[1])),
        0xf2 => .place,
        0xf8 => .tick,
        0xfa => .start,
        0xfb => .go_on,
        0xfc => .halt,
        else => return,
    };
    if (what == .tick) m.clocked[port] = time;
    m.follow(port, .{ .time = time, .what = what, .place = @intCast(@as(u16, x[2]) << 7 | x[1]) });
}
fn follow(m: *Midi, port: u8, p: Follower.Pulse) void {
    const what = p.what;
    const time = p.time;
    if (!m.useOf(.in, port).sync or m.outside_leads.load(.monotonic)) return;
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
    _ = m.engine.pulses.push(p);
}
/// Whether time code of this device counts: not beside its own clock, and not
/// while another one's rolls.
fn heeds(m: *const Midi, port: u8, time: u64) bool {
    if (!m.useOf(.in, port).sync or m.outside_leads.load(.monotonic)) return false;
    if (m.clocked[port] != 0 and @as(f64, @floatFromInt(time -| m.clocked[port])) < second()) return false;
    return m.reads == port or !m.reader.rolling;
}
fn timecode(m: *Midi, port: u8, time: u64, byte: u7) void {
    if (!m.heeds(port, time)) return;
    m.reads = port;
    const was = m.reader.rolling;
    for (m.reader.quarter(byte, time, m.course(), second()).slice()) |p| m.follow(port, p);
    m.reading.store(m.reader.rolling, .release);
    if (m.reader.rolling and !was) m.wake();
}
fn course(m: *const Midi) Tempo.Course {
    return .{ .base = Tempo.clean(m.engine.tempo.load(.monotonic)), .steps = m.bends[0..m.bend_count] };
}
/// Main thread, again and again: the tempo of the song changes at these places. While time
/// code runs, the song goes by what was there when it began.
pub fn chart(m: *Midi, steps: []const Tempo.Step) void {
    const new = steps[0..@min(steps.len, m.bends.len)];
    // Only this thread writes, so it may look without the lock.
    const same = new.len == m.bend_count and for (new, m.bends[0..new.len]) |a, b| {
        if (!std.meta.eql(a, b)) break false;
    } else true;
    if (same) return;
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    if (m.reader.rolling) return;
    @memcpy(m.bends[0..new.len], new);
    m.bend_count = new.len;
}
/// Any thread: stops the song once the time code has stopped coming.
pub fn watch(m: *Midi, at: u64) void {
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    if (m.reads == nobody) return;
    for (m.reader.quiet(at, second()).slice()) |p| m.follow(m.reads, p);
    m.reading.store(m.reader.rolling, .release);
}
/// Main thread: who gets the clock of the song over the network, if anybody does.
pub fn share(m: *Midi, x: ?*const Outside) void {
    // After this, the thread that writes does not touch the old one any more.
    std.c.os_unfair_lock_lock(&m.gate);
    m.outside = x;
    std.c.os_unfair_lock_unlock(&m.gate);
    if (x != null) m.engine.recall.store(true, .release);
    m.tell();
}
/// Main thread: whether somebody on the network leads, and no device.
pub fn yieldTo(m: *Midi, on: bool) void {
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    m.outside_leads.store(on, .monotonic);
    m.lead.store(nobody, .monotonic);
    m.rolls = false;
    m.reader = .{};
    m.reading.store(false, .release);
    m.engine.nudge.store(0, .monotonic);
}
/// Any thread: the clock of somebody on the network, by our own time.
pub fn pulse(m: *Midi, p: Follower.Pulse) void {
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    if (!m.outside_leads.load(.monotonic)) return;
    if (p.what == .tick) _ = m.ticks.fetchAdd(1, .monotonic);
    _ = m.engine.pulses.push(p);
}
/// Only the playing page passes channel pressure and bend to the instrument.
/// The UI may still be displaying the preceding page in this MIDI packet.
fn playsAxis(m: *Midi, port: u8, status: u8) bool {
    if (status != 0xd0 and status != 0xe0) return false;
    const pages: PadPages = @bitCast(m.pad_pages[port].load(.acquire));
    if (!(if (status == 0xd0) pages.pressure else pages.bend)) return false;
    const mode = m.pad_notes[port].load(.acquire);
    return mode != .silent and !(mode == .melody and pages.melodic) and !m.learning.load(.monotonic);
}

/// Keys, wheels, knobs and buttons.
fn hear(m: *Midi, port: u8, time: u64, x: [3]u8) void {
    _ = m.ports.getPtr(.in)[port].seen.fetchAdd(1, .monotonic);
    const channel: u4 = @truncate(x[0]);
    const a: u7 = @intCast(x[1]);
    const b: u7 = @intCast(x[2]);
    const use = m.useOf(.in, port);
    const hand = &m.hands[port][channel];
    hand.ordinal +%= 1;
    if (x[0] == 0xb0 and a == 56) {
        m.repeat_down[port].store(b != 0, .release);
        if (b == 0) m.padRepeat(port, 0);
    }
    const ours = use.remote and !m.playsAxis(port, x[0]) and m.call(port, time, x);
    if (x[0] & 0xf0 == 0xb0) {
        const buttons = &hand.buttons;
        const mask = @as(u128, 1) << a;
        if (ours and b > 0) buttons.* |= mask else buttons.* &= ~mask;
    }
    if (m.tap(port, time, x, use.notes)) return;
    if (!use.notes) return;
    const bit = @as(u128, 1) << a;
    const from = Engine.Played{ .time = time, .port = port, .channel = channel };
    switch (x[0] & 0xf0) {
        0x90, 0x80 => if (x[0] & 0xf0 == 0x90 and b > 0) {
            if (ours) return;
            if (hand.pad_down & bit != 0) {
                m.play(from, false, a, 0);
                hand.pad_down &= ~bit;
            }
            hand.down |= bit;
            m.play(from, true, a, b);
        } else {
            // Whatever began has to end, whoever wants this key by now.
            if (hand.down & bit == 0 or hand.pad_down & bit != 0) return;
            hand.down &= ~bit;
            m.play(from, false, a, b);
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
        // If a surface takes over during a gesture, still let its release
        // reach the instrument once, like a note-off after changing pages.
        0xd0 => if (!ours or (hand.pressed and a == 0)) {
            hand.pressed = a != 0;
            m.move(from, midi.pressure, unit(a), null);
        },
        0xe0 => if (!ours or (hand.bent and a == 0 and b == 64)) {
            const v = @as(f32, @floatFromInt(@as(i32, b) << 7 | a)) - 8192;
            hand.bent = v != 0;
            m.move(from, midi.bend, v / @as(f32, if (v > 0) 8191 else 8192), null);
        },
        else => {},
    }
}
/// Pads that are keys for now, whatever number they have. True if this is about one of
/// them.
fn tap(m: *Midi, port: u8, time: u64, x: [3]u8, notes: bool) bool {
    const what = x[0] & 0xf0;
    if (what != 0x90 and what != 0x80 and what != 0xa0) return false;
    const old = &m.began[port][x[0] & 15][x[1]];
    const ends = what == 0x80 or what == 0x90 and x[2] == 0;
    const p: Pad = if (ends or what == 0xa0) old.* else @bitCast(m.pads[port][x[0] & 15][x[1]].load(.monotonic));
    if (!p.on or !ends and what != 0xa0 and m.learning.load(.monotonic)) return false;
    // A Push in launcher-only use keeps its MAP controls but sends no
    // instrument notes or pressure. Custom pad maps retain their own routing.
    if (p.page_key and !notes and !ends) return true;
    if (p.page_key and !ends and what == 0x90) {
        const mode = m.pad_notes[port].load(.acquire);
        if (mode == .silent) return true;
        const pages: PadPages = @bitCast(m.pad_pages[port].load(.acquire));
        if (pages.melodic and (mode == .melody or (mode == .split and x[1] >= 68) or PadPages.held(pages.scales, m.hands[port][0].buttons))) return true;
    }
    if (p.editable and !ends and what == 0x90) {
        var codes = m.pad_modifiers[port].load(.monotonic);
        while (codes != 0) : (codes >>= 8) {
            const cc: u8 = @truncate(codes);
            if (cc != 0 and m.hands[port][x[0] & 15].buttons & (@as(u128, 1) << @intCast(cc - 1)) != 0) return true;
        }
    }
    const from = Engine.Played{ .time = time, .port = port, .channel = p.channel, .pad = p.page_key };
    if (what == 0xa0) {
        m.move(from, midi.pressure, unit(@intCast(x[2])), p.pitch);
        return true;
    }
    const hand = &m.hands[port][p.channel];
    const bit = @as(u128, 1) << p.pitch;
    old.* = if (ends) .{} else p;
    // Two pads can be the same key. The last one that is let go ends it.
    if (ends) for (&m.began[port]) |*all| {
        for (all) |other| if (other.on and other.pitch == p.pitch and other.channel == p.channel) return true;
    };
    if (ends and hand.pad_down & bit == 0) return true;
    if (hand.down & bit != 0) m.play(from, false, p.pitch, 0);
    if (ends) {
        hand.down &= ~bit;
        hand.pad_down &= ~bit;
        return true;
    }
    hand.down |= bit;
    hand.pad_down |= bit;
    m.play(from, true, p.pitch, if (p.velocity > 0) p.velocity else @intCast(x[2]));
    return true;
}
fn unit(v: u7) f32 {
    return @as(f32, @floatFromInt(v)) / 127;
}
/// Everything ends, also what the pedal holds.
fn free(m: *Midi, from: Engine.Played, hand: *Hand) void {
    hand.pad_down = 0;
    while (hand.down != 0) : (hand.down &= hand.down - 1) m.play(from, false, @intCast(@ctz(hand.down)), 0);
    if (hand.pedal) m.move(from, midi.pedal, 0, null);
    hand.pedal = false;
}
/// Everything that somebody holds goes back.
fn rest(m: *Midi, from: Engine.Played, hand: *Hand) void {
    if (hand.moved) for ([_]u8{ midi.modulation, midi.pedal, midi.pedal + 1, midi.pedal + 2, midi.pedal + 3, midi.pedal + 4, midi.pedal + 5, midi.pressure, midi.bend }) |n| m.move(from, n, 0, null);
    hand.moved = false;
    hand.bent = false;
    hand.pressed = false;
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
pub fn quiet(m: *Midi, port: u8) void {
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    if (m.survey == port) m.survey = nobody;
    m.releaseHeld(port);
}
/// Exclude packets that straddle an input change. Release already sounding
/// keys before taking the input, so their eventual note-offs cannot get lost.
pub fn listen(m: *Midi, port: u8) void {
    std.c.os_unfair_lock_lock(&m.lock);
    defer std.c.os_unfair_lock_unlock(&m.lock);
    if (port != nobody) {
        m.releaseHeld(port);
        while (m.observations.pop() != null) {}
        m.observations.rejected.store(0, .monotonic);
    }
    m.survey = port;
}
fn releaseHeld(m: *Midi, port: u8) void {
    m.repeat_down[port].store(false, .release);
    m.padRepeat(port, 0);
    m.began[port] = @splat(@splat(.{}));
    m.tale[port].on = false;
    for (&m.hands[port], 0..) |*hand, channel| {
        const from = Engine.Played{ .time = now(), .port = port, .channel = @intCast(channel) };
        hand.buttons = 0;
        m.rest(from, hand);
        m.free(from, hand);
    }
}
fn queueCall(m: *Midi, c: Remote.Call) bool {
    var event = c;
    event.ordinal = m.hands[c.port][c.channel].ordinal;
    event.endpoint = m.ports.getPtr(.in)[c.port].endpoint.load(.acquire);
    return m.calls.push(event);
}
/// Hands a message to the mapping, if it belongs there.
fn call(m: *Midi, port: u8, time: u64, x: [3]u8) bool {
    const c = Remote.Call.from(port, time, x) orelse return false;
    const k = c.key();
    const mine = m.taken[port][c.channel][k / 64].load(.monotonic) >> @intCast(k % 64) & 1 != 0;
    if (!mine and !m.learning.load(.monotonic)) return false;
    if (m.queueCall(c)) {
        // Two presses may be in one packet. Select the prepared note map
        // before the next pad arrives, even if the UI has not woken yet.
        if (x[0] == 0xb0 and x[2] != 0 and !m.learning.load(.monotonic)) {
            const pages: PadPages = @bitCast(m.pad_pages[port].load(.acquire));
            const code = x[1] + 1;
            if (code == pages.note or code == pages.session or code == pages.mixer or code == pages.steps) {
                const buttons = m.hands[port][0].buttons;
                if (!PadPages.held(code, buttons)) {
                    const old = m.pad_notes[port].load(.acquire);
                    const mode = if (code == pages.note) old.note(pages.melodic, PadPages.held(pages.shift, buttons)) else PadMode.silent;
                    m.pad_notes[port].store(mode, .release);
                    if (mode == .silent or mode == .melody) m.padRepeat(port, 0);
                }
            }
        }
        if (m.bell.load(.acquire)) |ring| ring();
    }
    return true;
}

/// What the writing thread knows of a device: the notes that it began there, and
/// it ends them itself before it goes elsewhere.
pub const Mouth = struct {
    endpoint: u32 = 0,
    use: Use = .{},
    held: [16]u128 = @splat(0),
    moved: u16 = 0,
    plays: bool = false,
    busy: u64 = 0,
    due: [16]u64 = @splat(0),
    /// Last broadcast or control on this output. Hardware Synth routes keep their own
    /// deadlines by channel so one instrument cannot slow another down.
    queued: u64 = 0,
    // Keep control messages spaced even if the worker wakes late.
    next_control: u64 = 0,

    fn after(x: *const Mouth, at: u64) u64 {
        return @max(at, x.busy, x.queued, std.mem.max(u64, &x.due));
    }
};
/// Release only what this output was actually told to play.
fn endNotes(m: *Midi, x: *Mouth, last: u64) void {
    const at = x.after(@max(last, now()));
    for (&x.held, 0..) |*keys, channel| while (keys.* != 0) : (keys.* &= keys.* - 1) {
        m.put(x.endpoint, at, .{ 0x80 | @as(u8, @intCast(channel)), @ctz(keys.*), 64 });
    };
    while (x.moved != 0) : (x.moved &= x.moved - 1) m.put(x.endpoint, at, .{ 0xb0 | @as(u8, @ctz(x.moved)), 121, 0 });
}
fn deliver(m: *Midi) void {
    var mouths: [most]Mouth = @splat(.{});
    var last: u64 = 0;
    var room: [1 << 17]u8 = undefined;
    var writer = Mtc.Writer{};
    while (true) {
        // While time code comes in, somebody has to notice that it has stopped.
        const until = if (m.reading.load(.acquire)) dispatch_time(0, 50 * std.time.ns_per_ms) else std.math.maxInt(u64);
        _ = dispatch_semaphore_wait(m.semaphore.?, until);
        m.watch(now());
        const quits = m.quit.load(.acquire);
        const lost = m.engine.lost.swap(false, .acq_rel);
        // Whoever has a greeting for the end still gets it.
        if (quits) m.shine(&mouths, &room);
        for (&mouths, m.ports.getPtr(.out)) |*x, *p| {
            const end = if (quits) 0 else p.endpoint.load(.acquire);
            const use: Use = if (quits) .{} else @bitCast(p.use.load(.acquire));
            if (x.endpoint != end or x.use.notes and !use.notes) m.endNotes(x, last);
            if (x.plays and (x.endpoint != end or !use.sync)) {
                m.put(x.endpoint, now(), .{ 0xfc, 0, 0 });
                x.plays = false;
            }
            if (x.endpoint != end) x.* = .{ .endpoint = end };
            x.use = use;
        }
        if (quits) return;
        while (m.engine.outbox.pop()) |s| {
            const time = if (s.time == 0) now() else s.time;
            if (s.to != Engine.everybody) {
                const x = &mouths[s.to];
                if (x.endpoint == 0 or !holds(x, s.message)) continue;
                // Nothing on its channel overtakes anything else.
                const due = &x.due[s.message[0] & 15];
                due.* = @max(due.*, time);
                m.put(x.endpoint, @max(due.*, x.busy), s.message);
                _ = m.ports.getPtr(.out)[s.to].seen.fetchAdd(1, .monotonic);
                continue;
            }
            if (s.message[0] >= 0xf0) {
                m.give(&s);
                if (s.message[0] == 0xf8) {
                    var quarters: [16]Mtc.Writer.Quarter = undefined;
                    for (writer.tick(s.seconds, s.long, time, second(), &quarters)) |q| {
                        for (&mouths, m.ports.getPtr(.out)) |*x, *p| if (x.endpoint != 0 and x.use.code) {
                            const by: i64 = @intFromFloat(@as(f64, @floatFromInt(p.offset.load(.monotonic))) / 1000 * second());
                            m.put(x.endpoint, @intCast(@max(1, @as(i64, @intCast(q.time)) + by)), .{ 0xf1, q.byte, 0 });
                        };
                    }
                }
            }
            // A release must never overtake its attack.
            if (s.message[0] < 0xf0) last = @max(last, time);
            for (&mouths, m.ports.getPtr(.out)) |*x, *p| if (x.endpoint != 0) {
                const by: i64 = @intFromFloat(@as(f64, @floatFromInt(p.offset.load(.monotonic))) / 1000 * second());
                const at: u64 = @intCast(@max(1, @as(i64, @intCast(if (s.message[0] < 0xf0) last else time)) + by));
                if (if (s.message[0] < 0xf0) take(x, s.message) else goes(x, &s)) {
                    if (s.message[0] < 0xf0) x.queued = @max(x.queued, at);
                    // Only a clock may come in the middle of long data.
                    m.put(x.endpoint, if (s.message[0] >= 0xf8) at else @max(at, x.busy), s.message);
                    if (s.message[0] != 0xf8) _ = p.seen.fetchAdd(1, .monotonic);
                }
            };
        }
        // A release may have been dropped while its attack was still in
        // the outbox. End those notes too, once the outbox has drained.
        if (lost) for (&mouths) |*x| m.endNotes(x, last);
        // A CC pair or NRPN fits in one CoreMIDI packet. No other message
        // can get between its parts, even at the same time.
        while (m.nextControl(&mouths, now())) |c| {
            _ = m.putLong(c.endpoint, c.time, c.bytes[0..c.len]);
            _ = m.ports.getPtr(.out)[c.port].seen.fetchAdd(1, .monotonic);
        }
        m.shine(&mouths, &room);
    }
}
fn give(m: *Midi, s: *const Engine.Sent) void {
    std.c.os_unfair_lock_lock(&m.gate);
    defer std.c.os_unfair_lock_unlock(&m.gate);
    if (m.outside) |x| x.send(x.context, s);
}
/// Explicitly addressed controls go straight to their instrument. They do
/// not use the NOTES or MAP switches or change what the worker must release.
pub fn nextControl(m: *Midi, mouths: *[most]Mouth, at: u64) ?Engine.Control {
    while (m.engine.controls.first()) |head| {
        const end = m.endpoint(head.port);
        // A scan may have published a new destination during this turn.
        // Its wake will refresh the mouths before we use the new output.
        if (end != 0 and end == head.endpoint and mouths[head.port].endpoint != end) return null;
        var c = m.engine.controls.pop().?;
        if (end == 0 or c.endpoint != end or c.len > c.bytes.len) continue;
        if (!controlBytes(c.bytes[0..c.len])) continue;
        const x = &mouths[c.port];
        c.time = x.after(@max(c.time, at, x.next_control));
        x.next_control = c.time +| timeFor(c.len);
        x.queued = c.time;
        return c;
    }
    return null;
}
fn controlBytes(bytes: []const u8) bool {
    if (bytes.len < 3) return false;
    if (bytes[0] == 0xf0) {
        if (bytes[bytes.len - 1] != 0xf7) return false;
        for (bytes[1 .. bytes.len - 1]) |b| if (b >= 0x80) return false;
        return true;
    }
    if (bytes[0] & 0xf0 != 0xb0 or (bytes.len != 3 and bytes.len != 6 and bytes.len != 12)) return false;
    var i: usize = 0;
    while (i < bytes.len) : (i += 3) {
        if (bytes[i] != bytes[0] or bytes[i + 1] >= 120 or bytes[i + 2] >= 128) return false;
    }
    return true;
}
/// The messages for single devices.
fn shine(m: *Midi, mouths: *[most]Mouth, room: []u8) void {
    while (m.lights.pop()) |l| {
        const x = &mouths[l.port];
        const goes_out = x.endpoint != 0 and (x.use.remote or l.firm) and (l.expected == 0 or l.expected == x.endpoint and m.endpoint(l.port) == l.expected);
        if (l.long == 0) {
            if (goes_out) m.put(x.endpoint, @max(now(), x.busy), l.message);
            continue;
        }
        const n = @min(l.long, room.len);
        m.letters.pop(room[0..n]);
        if (goes_out) x.busy = m.putLong(x.endpoint, @max(now(), x.busy), room[0..n]);
        if (goes_out) _ = m.ports.getPtr(.out)[l.port].seen.fetchAdd(1, .monotonic);
    }
    // Drain the emergency release after any queued mode-on, including
    // the last pass of deliver(). A replacement device gets nothing.
    for (&m.apc_end, mouths, 0..) |*pending, *x, i| {
        if (pending.load(.acquire) == 0) continue;
        const endpoint_id = pending.swap(0, .acq_rel);
        if (endpoint_id != 0 and endpoint_id == x.endpoint and endpoint_id == m.endpoint(@intCast(i)))
            x.busy = m.putLong(endpoint_id, @max(now(), x.busy), &apc_off);
    }
}
/// Data of any length, in packets that every driver takes. The system does not wait for
/// slow cables, so what is really long is spread out over the time that one needs. The
/// answer is when all of it is through.
fn putLong(m: *Midi, end: u32, at: u64, bytes: []const u8) u64 {
    const most_bytes = 255;
    const Long = extern struct { count: u32 = 1, packet: [10 + most_bytes]u8 = undefined };
    var l = Long{};
    var from: usize = 0;
    while (from < bytes.len) {
        const n = @min(most_bytes, bytes.len - from);
        std.mem.writeInt(u64, l.packet[0..8], at + timeFor(from), .little);
        std.mem.writeInt(u16, l.packet[8..10], @intCast(n), .little);
        @memcpy(l.packet[10..][0..n], bytes[from..][0..n]);
        const list: *const List = @ptrCast(&l);
        _ = if (end == m.source) MIDIReceived(m.source, list) else MIDISend(m.out_port, end, list);
        from += n;
    }
    return if (bytes.len > most_bytes) at + timeFor(bytes.len) else at;
}
/// How long a cable with five pins takes for so many bytes.
fn timeFor(bytes: usize) u64 {
    return @intFromFloat(@as(f64, @floatFromInt(bytes)) / 3125 * second());
}
/// Whether a device gets this note or this wheel.
pub fn take(x: *Mouth, message: [3]u8) bool {
    return x.use.notes and holds(x, message);
}
/// Remembers what sounds there. A note that it does not know has no end.
fn holds(x: *Mouth, message: [3]u8) bool {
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
fn put(m: *Midi, end: u32, time: u64, message: [3]u8) void {
    if (end == 0) return;
    var l = List{};
    const size = sizeOf(message[0]);
    std.mem.writeInt(u64, l.packet[0..8], time, .little);
    std.mem.writeInt(u16, l.packet[8..10], @intCast(size), .little);
    l.packet[10..13].* = message;
    _ = if (end == m.source) MIDIReceived(m.source, &l) else MIDISend(m.out_port, end, &l);
}
test {
    _ = @import("midi_tests.zig");
    _ = @import("mtc.zig");
    _ = @import("midi_library.zig");
    _ = @import("midi_observe.zig");
    _ = @import("midi_profiles.zig");
    _ = @import("surface/model.zig");
    _ = @import("surface/makers.zig");
}
