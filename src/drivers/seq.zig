//! ALSA Sequencer MIDI 1.0 ports for the Linux player. A single control thread
//! owns the client. Audio callbacks never touch libasound or its event buffer.
const std = @import("std");
const drivers = @import("root.zig");
const Seq = @This();

pub const Message = struct { bytes: [3]u8, len: u8 };
const Client = opaque {};
const ClientInfo = opaque {};
const PortInfo = opaque {};
const Address = extern struct { client: u8, port: u8 };

// snd_seq_event_t in alsa/seq_event.h. Only fixed length MIDI events are
// decoded. The note, controller and subscription records share the same union.
const Event = extern struct {
    kind: u8,
    flags: u8 = 0,
    tag: u8 = 0,
    queue: u8 = 253, // SND_SEQ_QUEUE_DIRECT
    time: [2]u32 = .{ 0, 0 },
    source: Address = .{ .client = 0, .port = 0 },
    dest: Address = .{ .client = 254, .port = 253 }, // snd_seq_ev_set_subs
    data: extern union {
        note: extern struct { channel: u8, key: u8, velocity: u8, reserved: [9]u8 = @splat(0) },
        control: extern struct { channel: u8 = 0, unused: [3]u8 = @splat(0), param: u32 = 0, value: i32 = 0 },
        connection: extern struct { sender: Address, dest: Address },
    } = .{ .control = .{} },
};
comptime {
    std.debug.assert(@sizeOf(Event) == 28 and @offsetOf(Event, "data") == 16);
}

const Api = struct {
    open: *const fn (*?*Client, [*:0]const u8, c_int, c_int) callconv(.c) c_int,
    close: *const fn (*Client) callconv(.c) c_int,
    set_client_name: *const fn (*Client, [*:0]const u8) callconv(.c) c_int,
    client_id: *const fn (*Client) callconv(.c) c_int,
    create_simple_port: *const fn (*Client, [*:0]const u8, c_uint, c_uint) callconv(.c) c_int,
    connect_from: *const fn (*Client, c_int, c_int, c_int) callconv(.c) c_int,
    connect_to: *const fn (*Client, c_int, c_int, c_int) callconv(.c) c_int,
    event_input: *const fn (*Client, *?*Event) callconv(.c) c_int,
    event_output_direct: *const fn (*Client, *Event) callconv(.c) c_int,
    free_event: *const fn (*Event) callconv(.c) c_int,
    client_info_malloc: *const fn (*?*ClientInfo) callconv(.c) c_int,
    client_info_free: *const fn (*ClientInfo) callconv(.c) void,
    client_info_get_client: *const fn (*const ClientInfo) callconv(.c) c_int,
    client_info_get_name: *const fn (*ClientInfo) callconv(.c) ?[*:0]const u8,
    client_info_set_client: *const fn (*ClientInfo, c_int) callconv(.c) void,
    query_next_client: *const fn (*Client, *ClientInfo) callconv(.c) c_int,
    port_info_malloc: *const fn (*?*PortInfo) callconv(.c) c_int,
    port_info_free: *const fn (*PortInfo) callconv(.c) void,
    port_info_get_port: *const fn (*const PortInfo) callconv(.c) c_int,
    port_info_get_name: *const fn (*const PortInfo) callconv(.c) ?[*:0]const u8,
    port_info_get_capability: *const fn (*const PortInfo) callconv(.c) c_uint,
    port_info_set_client: *const fn (*PortInfo, c_int) callconv(.c) void,
    port_info_set_port: *const fn (*PortInfo, c_int) callconv(.c) void,
    query_next_port: *const fn (*Client, *PortInfo) callconv(.c) c_int,

    var loaded: ?Api = null;
    fn load() !*const Api {
        if (loaded == null) loaded = try drivers.Library(Api, "snd_seq_").find(&.{"libasound.so.2"});
        return &loaded.?;
    }
};

// The names of the ALSA capabilities describe what other clients can do.
const readable = (1 << 0) | (1 << 5); // READ | SUBS_READ
const writable = (1 << 1) | (1 << 6); // WRITE | SUBS_WRITE
const midi_application = (1 << 1) | (1 << 20);
const again = -11;
const interrupted = -4;
const no_entry = -2;

api: *const Api,
client: *Client,
client_id: u8,
input_port: ?u8 = null,
output_port: ?u8 = null,
/// The ports that were asked for by name. A virtual port has none.
source: ?Address = null,
destination: ?Address = null,
/// How often a program that listens to the output was too full to take a message.
missed: u32 = 0,

fn start(api: *const Api) !Seq {
    var handle: ?*Client = null;
    switch (api.open(&handle, "default", 3, 1)) { // duplex, nonblocking
        -13, -1 => return error.NotAllowed,
        else => |rc| if (rc < 0) return error.NoMidiDevice,
    }
    const client = handle orelse return error.NoMidiDevice;
    errdefer _ = api.close(client);
    const id = api.client_id(client);
    if (id <= 0 or id >= 253 or api.set_client_name(client, "Symbiosis") < 0) return error.NoMidiDevice;
    return .{ .api = api, .client = client, .client_id = @intCast(id) };
}

pub fn open(input: ?[]const u8, output: ?[]const u8) !Seq {
    return openWith(try Api.load(), input, output);
}
fn openWith(api: *const Api, input: ?[]const u8, output: ?[]const u8) !Seq {
    var seq = try start(api);
    errdefer seq.close();
    if (input) |name| seq.input_port = try seq.attach(true, name);
    if (output) |name| seq.output_port = try seq.attach(false, name);
    return seq;
}
pub fn close(seq: *Seq) void {
    // ALSA also tears down all ports and subscriptions owned by this client.
    _ = seq.api.close(seq.client);
}

fn attach(seq: *Seq, input: bool, name: []const u8) !u8 {
    const virtual = std.mem.eql(u8, name, "virtual");
    // Linux checks WRITE before delivering a direct unsubscription notice
    // to an output. Keep SUBS_WRITE off so it cannot become an input.
    const caps: c_uint = if (input) writable else if (virtual) readable else readable | (1 << 1);
    const local = seq.api.create_simple_port(seq.client, if (input) "Symbiosis In" else "Symbiosis Out", caps, midi_application);
    if (local < 0 or local > 255) return error.MidiPortUnavailable;
    if (!virtual) {
        const address = try seq.resolve(name);
        const connect = if (input) seq.api.connect_from else seq.api.connect_to;
        if (connect(seq.client, local, address.client, address.port) < 0) return error.MidiPortUnavailable;
        if (input) seq.source = address else seq.destination = address;
    }
    return @intCast(local);
}

fn digits(text: []const u8) bool {
    for (text) |c| if (!std.ascii.isDigit(c)) return false;
    return text.len > 0;
}
fn number(text: []const u8) !u8 {
    if (!digits(text)) return error.InvalidMidiAddress;
    return std.fmt.parseInt(u8, text, 10) catch error.InvalidMidiAddress;
}
fn resolve(seq: *Seq, name: []const u8) !Address {
    // Require the whole name. ALSA's convenience parser also accepts a
    // prefix, silently chooses its first match, and truncates numeric IDs.
    const colon = std.mem.findScalarLast(u8, name, ':') orelse return error.InvalidMidiAddress;
    const client = name[0..colon];
    if (client.len == 0) return error.InvalidMidiAddress;
    const port = try number(name[colon + 1 ..]);
    const id = if (digits(client)) try number(client) else try seq.findNamed(client);
    if (id == 0 or id == seq.client_id or id >= 253) return error.InvalidMidiAddress;
    return .{ .client = id, .port = port };
}

fn clients(seq: *Seq) !*ClientInfo {
    var info: ?*ClientInfo = null;
    if (seq.api.client_info_malloc(&info) < 0) return error.OutOfMemory;
    seq.api.client_info_set_client(info.?, -1);
    return info.?;
}
fn next(seq: *Seq, info: *ClientInfo) !?u8 {
    while (true) {
        const rc = seq.api.query_next_client(seq.client, info);
        if (rc == no_entry) return null;
        if (rc < 0) return error.MidiDeviceLost;
        const id = seq.api.client_info_get_client(info);
        if (id > 0 and id < 253 and id != seq.client_id) return @intCast(id);
    }
}
fn findNamed(seq: *Seq, name: []const u8) !u8 {
    const info = try seq.clients();
    defer seq.api.client_info_free(info);
    var found: ?u8 = null;
    while (try seq.next(info)) |id| {
        const full = seq.api.client_info_get_name(info) orelse continue;
        if (!std.mem.eql(u8, name, std.mem.span(full))) continue;
        if (found != null) return error.AmbiguousMidiClient;
        found = id;
    }
    return found orelse error.MidiPortUnavailable;
}

/// Show capabilities from the point of view of the player.
pub fn list() !void {
    var seq = try start(try Api.load());
    defer seq.close();
    const api = seq.api;
    const client = try seq.clients();
    defer api.client_info_free(client);
    var info: ?*PortInfo = null;
    if (api.port_info_malloc(&info) < 0) return error.OutOfMemory;
    const port = info.?;
    defer api.port_info_free(port);
    var any = false;
    while (try seq.next(client)) |id| {
        api.port_info_set_client(port, id);
        api.port_info_set_port(port, -1);
        while (true) {
            const rc = api.query_next_port(seq.client, port);
            if (rc == no_entry) break;
            if (rc < 0) return error.MidiDeviceLost;
            const caps = api.port_info_get_capability(port);
            if (caps & ((1 << 7) | (1 << 8)) != 0) continue; // private or inactive
            const in = caps & readable == readable;
            const out = caps & writable == writable;
            if (!in and !out) continue;
            std.debug.print("{d}:{d}  {s}  {s} / {s}\n", .{ id, api.port_info_get_port(port), if (in and out) "in/out" else if (in) "in" else "out", api.client_info_get_name(client) orelse "?", api.port_info_get_name(port) orelse "?" });
            any = true;
        }
    }
    if (!any) std.debug.print("No ALSA MIDI ports available. Use virtual to create a port.\n", .{});
}

/// Ignore unsupported input (including SysEx) with a bounded amount of work
/// per turn. A sender disappearing or overflowing its queue can lose note offs.
pub fn read(seq: *Seq) !?Message {
    // Output-only clients also receive subscription notifications.
    if (seq.input_port == null and seq.destination == null) return null;
    for (0..16) |_| {
        var e: ?*Event = null;
        switch (seq.api.event_input(seq.client, &e)) {
            again, interrupted => return null,
            -28 => return error.InputOverflow,
            else => |rc| if (rc < 0) return error.MidiDeviceLost,
        }
        const event = e orelse return null;
        defer _ = seq.api.free_event(event);
        if (event.flags & 0x2c != 0) continue; // variable length or UMP
        if (event.kind == 67 and event.source.client == 0) {
            const link = event.data.connection;
            if (link.dest.client == seq.client_id and link.dest.port == seq.input_port) {
                // Anybody may play into the port as well, and leave again. That is no
                // loss of the source that was asked for.
                if (seq.source) |from| if (!std.meta.eql(link.sender, from)) return error.InputSenderLeft;
                return error.InputDisconnected;
            }
            if (seq.destination) |dest| {
                if (link.sender.client == seq.client_id and link.sender.port == seq.output_port and std.meta.eql(link.dest, dest)) return error.MidiDeviceLost;
            }
        }
        if (event.dest.port != seq.input_port) continue;
        if (decode(event)) |msg| return msg;
    }
    return null;
}

/// One complete MIDI 1.0 message, for all who listen to the port.
///
/// The system hands it to each listener in turn and goes on when one of them is too
/// full to take it. "Try again" then says only that somebody missed it: the others
/// have it already. Sending it once more would play it twice for them, and for ever
/// while a listener that has stopped reading stays connected. So it counts as sent.
/// The listener is told by the system that it lost something.
pub fn send(seq: *Seq, bytes: []const u8) !void {
    const output = seq.output_port orelse return error.NoMidiOutput;
    var event = try encode(bytes);
    event.source = .{ .client = seq.client_id, .port = output };
    switch (seq.api.event_output_direct(seq.client, &event)) {
        again => seq.missed +|= 1,
        // Nothing has gone out yet.
        interrupted => return error.WouldBlock,
        else => |rc| if (rc < 0) return error.MidiDeviceLost,
    }
}

fn message(status: u8, a: u8, b: u8, len: u8) Message {
    return .{ .bytes = .{ status, a, b }, .len = len };
}

// Single byte messages. Columns are MIDI status and snd_seq_event_type.
const simple = [_][2]u8{ .{ 0xf6, 40 }, .{ 0xf8, 36 }, .{ 0xfa, 30 }, .{ 0xfb, 31 }, .{ 0xfc, 32 }, .{ 0xfe, 42 }, .{ 0xff, 41 } };

fn decode(event: *const Event) ?Message {
    const kind = event.kind;
    for (simple) |pair| if (kind == pair[1]) return message(pair[0], 0, 0, 1);
    if (kind >= 6 and kind <= 8) {
        const n = event.data.note;
        if (n.channel >= 16 or n.key > 127 or n.velocity > 127) return null;
        const status: u8 = switch (kind) {
            6 => if (n.velocity == 0) 0x80 else 0x90,
            7 => 0x80,
            else => 0xa0,
        };
        return message(status | n.channel, n.key, n.velocity, 3);
    }
    const c = event.data.control;
    if (c.channel >= 16) return null;
    const value = c.value;
    if (kind == 13 or kind == 20) {
        const signed = kind == 13;
        if (signed and (value < -8192 or value > 8191) or !signed and (value < 0 or value > 16383)) return null;
        const x: u16 = @intCast(if (signed) value + 8192 else value);
        return message(if (signed) 0xe0 | c.channel else 0xf2, @intCast(x & 127), @intCast(x >> 7), 3);
    }
    if (value < 0 or value > 127) return null;
    const data: u8 = @intCast(value);
    return switch (kind) {
        10 => if (c.param <= 127) message(0xb0 | c.channel, @intCast(c.param), data, 3) else null,
        11 => message(0xc0 | c.channel, data, 0, 2),
        12 => message(0xd0 | c.channel, data, 0, 2),
        21 => message(0xf3, data, 0, 2),
        22 => message(0xf1, data, 0, 2),
        else => null,
    };
}

fn encode(bytes: []const u8) !Event {
    if (bytes.len == 0 or bytes.len > 3 or bytes[0] < 0x80) return error.InvalidMidiMessage;
    const status = bytes[0];
    if (bytes.len == 1) for (simple) |pair| {
        if (status == pair[0]) return .{ .kind = pair[1] };
    };
    const len: u8 = switch (status) {
        0x80...0xbf, 0xe0...0xef, 0xf2 => 3,
        0xc0...0xdf, 0xf1, 0xf3 => 2,
        else => return error.InvalidMidiMessage,
    };
    if (bytes.len != len) return error.InvalidMidiMessage;
    const a = bytes[1];
    const b = if (len == 3) bytes[2] else 0;
    if (a > 127 or b > 127) return error.InvalidMidiMessage;
    const channel = status & 15;
    const kind: u8 = switch (status) {
        0x80...0x8f => 7,
        0x90...0x9f => if (b == 0) 7 else 6,
        0xa0...0xaf => 8,
        0xb0...0xbf => 10,
        0xc0...0xcf => 11,
        0xd0...0xdf => 12,
        0xe0...0xef => 13,
        0xf1 => 22,
        0xf2 => 20,
        0xf3 => 21,
        else => unreachable,
    };
    if (kind <= 8) return .{ .kind = kind, .data = .{ .note = .{ .channel = channel, .key = a, .velocity = b } } };
    const wide = @as(i32, a) + @as(i32, b) * 128;
    const value: i32 = switch (kind) {
        10 => b,
        13 => wide - 8192,
        20 => wide,
        else => a,
    };
    return .{ .kind = kind, .data = .{ .control = .{ .channel = if (status < 0xf0) channel else 0, .param = if (kind == 10) a else 0, .value = value } } };
}

const testing = std.testing;
test "sequencer channel messages, transport and clock convert both ways" {
    const cases = [_]struct { []const u8, u8 }{
        .{ &.{ 0x8f, 69, 127 }, 7 }, .{ &.{ 0x94, 0, 70 }, 6 },   .{ &.{ 0xa7, 64, 0 }, 8 },
        .{ &.{ 0xb9, 123, 0 }, 10 }, .{ &.{ 0xc1, 27 }, 11 },     .{ &.{ 0xd3, 127 }, 12 },
        .{ &.{ 0xe8, 0, 0 }, 13 },   .{ &.{ 0xe0, 0, 64 }, 13 },  .{ &.{ 0xef, 127, 127 }, 13 },
        .{ &.{ 0xf1, 1 }, 22 },      .{ &.{ 0xf2, 7, 105 }, 20 }, .{ &.{ 0xf3, 127 }, 21 },
        .{ &.{0xf6}, 40 },           .{ &.{0xf8}, 36 },           .{ &.{0xfa}, 30 },
        .{ &.{0xfb}, 31 },           .{ &.{0xfc}, 32 },           .{ &.{0xfe}, 42 },
        .{ &.{0xff}, 41 },
    };
    for (cases) |case| {
        const event = try encode(case[0]);
        try testing.expectEqual(case[1], event.kind);
        const m = decode(&event).?;
        try testing.expectEqualSlices(u8, case[0], m.bytes[0..m.len]);
    }
    for ([_]u8{ 0, 64, 127 }, [_]i32{ -8192, 0, 8064 }) |high, value| {
        const event = try encode(&.{ 0xe0, 0, high });
        try testing.expectEqual(value, event.data.control.value);
    }
    const off = try encode(&.{ 0x91, 65, 0 });
    try testing.expectEqual(7, off.kind);
    const m = decode(&.{ .kind = 6, .data = .{ .note = .{ .channel = 1, .key = 65, .velocity = 0 } } }).?;
    try testing.expectEqual([3]u8{ 0x81, 65, 0 }, m.bytes);
}

test "sequencer rejects malformed and unsupported messages before conversion" {
    for ([_][]const u8{ &.{}, &.{0x7f}, &.{ 0x80, 1 }, &.{ 0x90, 250, 4 }, &.{ 0xa0, 4, 232 }, &.{ 0xc1, 1, 0 }, &.{ 0xf0, 1, 0xf7 }, &.{ 0xff, 0 }, &.{0xf9} }) |bytes| {
        try testing.expectError(error.InvalidMidiMessage, encode(bytes));
    }
    try testing.expectEqual(null, decode(&.{ .kind = 6, .data = .{ .note = .{ .channel = 16, .key = 0, .velocity = 1 } } }));
    try testing.expectEqual(null, decode(&.{ .kind = 10, .data = .{ .control = .{ .param = 128 } } }));
    try testing.expectEqual(null, decode(&.{ .kind = 13, .data = .{ .control = .{ .value = std.math.maxInt(i32) } } }));
    try testing.expectEqual(null, decode(&.{ .kind = 20, .data = .{ .control = .{ .value = -1 } } }));
}

// The simulated client uses libasound's exact C call signatures.
const Fake = struct {
    var client: u8 = 0;
    var ports: [2]c_uint = .{ 0, 0 };
    var count: usize = 0;
    var closed: usize = 0;
    var cursor: c_int = 0;
    var from: [3]c_int = @splat(0);
    var to: [3]c_int = @splat(0);
    var reply: c_int = 0;
    var event: Event = undefined;
    var discarded: usize = 0;
    fn api() Api {
        var calls: Api = undefined;
        calls.open = &begin;
        calls.client_id = &id;
        calls.close = &finish;
        calls.set_client_name = &name;
        calls.create_simple_port = &create;
        calls.connect_from = &subscribe;
        calls.connect_to = &publish;
        calls.event_input = &pull;
        calls.free_event = &discard;
        calls.event_output_direct = &push;
        calls.client_info_malloc = &info;
        calls.client_info_free = &release;
        calls.client_info_set_client = &reset;
        calls.client_info_get_client = &numberOf;
        calls.client_info_get_name = &full;
        calls.query_next_client = &advance;
        return calls;
    }
    fn begin(c: *?*Client, _: [*:0]const u8, mode: c_int, flags: c_int) callconv(.c) c_int {
        if (mode != 3 or flags != 1) return -1;
        count = 0;
        c.* = @ptrCast(&client);
        return 0;
    }
    fn finish(_: *Client) callconv(.c) c_int {
        closed += 1;
        return 0;
    }
    fn id(_: *Client) callconv(.c) c_int {
        return 129;
    }
    fn name(_: *Client, _: [*:0]const u8) callconv(.c) c_int {
        return 0;
    }
    fn create(_: *Client, _: [*:0]const u8, caps: c_uint, kind: c_uint) callconv(.c) c_int {
        if (kind != 0x100002) return -1;
        ports[count] = caps;
        count += 1;
        return @intCast(count - 1);
    }
    fn subscribe(_: *Client, local: c_int, remote: c_int, port: c_int) callconv(.c) c_int {
        from = .{ local, remote, port };
        return 0;
    }
    fn publish(_: *Client, local: c_int, remote: c_int, port: c_int) callconv(.c) c_int {
        to = .{ local, remote, port };
        return if (remote == 99) -1 else 0;
    }
    fn pull(_: *Client, ptr: *?*Event) callconv(.c) c_int {
        if (reply >= 0) ptr.* = &event;
        return reply;
    }
    fn discard(_: *Event) callconv(.c) c_int {
        discarded += 1;
        return 0;
    }
    fn push(_: *Client, ptr: *Event) callconv(.c) c_int {
        event = ptr.*;
        return reply;
    }
    fn info(ptr: *?*ClientInfo) callconv(.c) c_int {
        ptr.* = @ptrCast(&cursor);
        return 0;
    }
    fn release(_: *ClientInfo) callconv(.c) void {}
    fn reset(_: *ClientInfo, i: c_int) callconv(.c) void {
        cursor = i;
    }
    fn numberOf(_: *const ClientInfo) callconv(.c) c_int {
        return cursor;
    }
    fn full(_: *ClientInfo) callconv(.c) ?[*:0]const u8 {
        return if (cursor == 2) "Keys" else "Twin";
    }
    fn advance(_: *Client, _: *ClientInfo) callconv(.c) c_int {
        cursor += 1;
        return if (cursor > 3) no_entry else 0;
    }
};

test "sequencer assigns the right permissions, binds exact names and releases failed subscriptions" {
    const api = Fake.api();
    Fake.closed = 0;
    var seq = try openWith(&api, "Keys:4", "34:7");
    defer seq.close();
    try testing.expectEqual([2]c_uint{ 66, 35 }, Fake.ports);
    try testing.expectEqual([3]c_int{ 0, 2, 4 }, Fake.from);
    try testing.expectEqual([3]c_int{ 1, 34, 7 }, Fake.to);
    try testing.expectError(error.AmbiguousMidiClient, seq.resolve("Twin:1"));
    try testing.expectError(error.MidiPortUnavailable, seq.resolve("Key:1"));
    for ([_][]const u8{ "", ":1", "12", "12:", "256:0", "0:2", "129:1", "254:0", "33:256", "33:-1", "33:1bad" }) |bad| {
        try testing.expectError(error.InvalidMidiAddress, seq.resolve(bad));
    }
    try testing.expectError(error.MidiPortUnavailable, openWith(&api, "virtual", "99:9"));
    try testing.expectEqual(1, Fake.closed);
}

test "sequencer virtual ports return promptly under floods, backpressure, overflow and loss" {
    const api = Fake.api();
    var seq = try openWith(&api, "virtual", "virtual");
    defer seq.close();
    try testing.expectEqual([2]c_uint{ 66, 33 }, Fake.ports);
    Fake.reply = 28;
    try seq.send(&.{ 0xb2, 74, 127 });
    try testing.expectEqual(253, Fake.event.queue);
    try testing.expectEqual(254, Fake.event.dest.client);
    try testing.expectEqual(1, Fake.event.source.port);
    try testing.expectEqual(74, Fake.event.data.control.param);
    Fake.event.dest.port = 0;
    Fake.reply = 0; // last input event is still a message
    const m = (try seq.read()).?;
    try testing.expectEqual([3]u8{ 0xb2, 74, 127 }, m.bytes);
    Fake.discarded = 0;
    Fake.event.flags = 4;
    try testing.expectEqual(null, try seq.read());
    try testing.expectEqual(16, Fake.discarded);
    Fake.reply = -11;
    try testing.expectEqual(null, try seq.read());
    // A listener that is full has missed it. For the others it is sent.
    try seq.send(&.{0xf8});
    try seq.send(&.{ 0x90, 60, 100 });
    try testing.expectEqual(2, seq.missed);
    Fake.reply = -4;
    try testing.expectError(error.WouldBlock, seq.send(&.{0xf8}));
    try testing.expectEqual(2, seq.missed);
    Fake.reply = -28;
    try testing.expectError(error.InputOverflow, seq.read());
    Fake.reply = 0;
    Fake.event = .{ .kind = 67, .data = .{ .connection = .{ .sender = .{ .client = 17, .port = 1 }, .dest = .{ .client = 129, .port = 0 } } } };
    try testing.expectError(error.InputDisconnected, seq.read());
    Fake.reply = -19;
    try testing.expectError(error.MidiDeviceLost, seq.read());
    try testing.expectError(error.MidiDeviceLost, seq.send(&.{0xfc}));
}

test "sequencer keeps a named source when somebody else leaves its input" {
    const api = Fake.api();
    var seq = try openWith(&api, "Keys:4", null);
    defer seq.close();
    Fake.reply = 0;
    Fake.event = .{ .kind = 67, .data = .{ .connection = .{ .sender = .{ .client = 17, .port = 1 }, .dest = .{ .client = 129, .port = 0 } } } };
    try testing.expectError(error.InputSenderLeft, seq.read());
    Fake.event.data.connection.sender = .{ .client = 2, .port = 5 };
    try testing.expectError(error.InputSenderLeft, seq.read());
    // Not to this port at all.
    Fake.event.data.connection = .{ .sender = .{ .client = 2, .port = 4 }, .dest = .{ .client = 129, .port = 3 } };
    try testing.expectEqual(null, try seq.read());
    Fake.event.data.connection.dest.port = 0;
    try testing.expectError(error.InputDisconnected, seq.read());
}

test "sequencer detects loss of a named destination even without MIDI input" {
    const api = Fake.api();
    var seq = try openWith(&api, null, "Keys:7");
    defer seq.close();
    Fake.reply = 0;
    Fake.event = .{ .kind = 67, .data = .{ .connection = .{ .sender = .{ .client = 129, .port = 0 }, .dest = .{ .client = 2, .port = 7 } } } };
    try testing.expectError(error.MidiDeviceLost, seq.read());
    Fake.event.data.connection.dest.port = 8;
    try testing.expectEqual(null, try seq.read());
}
