//! Front-panel client for one WING over OSC. Owned by the UI only, never called
//! from the audio thread. Use connect(ip), tick(first, ms) or tickUsb(first, ms)
//! every UI frame, disconnect() when closing. All indices are one-based.
//! Polling only reads. Every change requires an explicit set or patchLocal call.
//! WING Remote Protocols 3.1 pp. 19–24, 39–40, 45, 47. UDP/2223, single OSC messages,
//! typed leaf reads, node writes. The raw slider fraction in numeric replies is
//! distinct from the engineering units used by writes. The final word is dB,
//! signed pan or an integer. See the manufacturer protocol reference at
//! https://cdn-media.empowertribe.com/2106004e217b8eb2639d93672823eef5/WING_Remote-Protocols-3.1-03.pdf
//!
//! Read status(ms) to gate the UI, then channel(n, ms) or usb(n, ms). A
//! missing value means unconfirmed or older than two seconds. The UI should
//! reset control permission when status leaves .online. For patching, review
//! current usb() values with the operator. After each patchLocal(), wait for
//! patchStatus() == .verified before moving to the next reviewed output. A
//! .failed outcome can mean a dropped acknowledgement, so re-read the desk.
//! Time arguments are from the same monotonic clock in milliseconds.
const std = @import("std");
const builtin = @import("builtin");
const c = std.c;
const Wing = @This();
const supported = builtin.os.tag == .macos or builtin.os.tag == .linux;
pub const port = 2223;
pub const Status = enum { disconnected, waiting, online, stale };
pub const PatchStatus = enum { idle, pending, verified, failed };
pub const Change = union(enum) { fader: f32, pan: f32, mute: bool };
pub const Channel = struct {
    fader: ?f32 = null,
    pan: ?f32 = null,
    mute: ?bool = null,
    /// Borrowed until the next tick.
    name: []const u8 = "",
};
pub const Route = struct {
    /// Static string, safe to retain in a review of the previous patch.
    group: []const u8,
    input: u8,
};
const groups = [_][]const u8{ "OFF", "LCL", "AUX", "A", "B", "C", "SC", "USB", "CRD", "MOD", "PLAY", "AES", "USR", "OSC", "BUS", "MAIN", "MTX", "SEND", "MON" };
const timeout = 2000;
const Field = enum { fdr, pan, mute, @"$name" };
const Label = struct {
    bytes: [64]u8 = @splat(0),
    len: u8 = 0,
    fn store(l: *Label, t: []const u8) void {
        l.len = @intCast(@min(t.len, l.bytes.len));
        for (l.bytes[0..l.len], t[0..l.len]) |*b, ch| b.* = if (std.ascii.isPrint(ch)) ch else '?';
    }
    fn text(l: *const Label) []const u8 {
        return l.bytes[0..l.len];
    }
};
fn fresh(at: ?u64, ms: u64) bool {
    const t = at orelse return false;
    return ms >= t and ms - t < timeout;
}
const Strip = struct {
    fader: f32 = 0,
    pan: f32 = 0,
    mute: bool = false,
    label: Label = .{},
    at: [4]?u64 = @splat(null),
    fn has(s: *const Strip, field: Field, ms: u64) bool {
        return fresh(s.at[@backingInt(field)], ms);
    }
};
const Source = struct {
    label: Label = .{},
    at: ?u64 = null,
};
const Output = struct {
    group: []const u8 = "",
    input: u8 = 0,
    group_at: ?u64 = null,
    input_at: ?u64 = null,
    state: PatchStatus = .idle,
    started: u64 = 0,
    ack: bool = false,
    fn local(o: *const Output, n: usize) bool {
        return eq(o.group, "LCL") and o.input == n;
    }
};
fd: c_int = -1,
started: ?u64 = null,
seen: ?u64 = null,
identity: Label = .{},
firmware: Label = .{},
serial: Label = .{},
replaced: bool = false,
local_count: usize = 24,
previous: ?u64 = null,
probe_at: u64 = 0,
poll_at: u64 = 0,
start: usize = 0,
routing: bool = false,
cursor: usize = 0,
strips: [40]Strip = @splat(.{}),
outputs: [48]Output = @splat(.{}),
sources: [24]Source = @splat(.{}),

/// UDP connect pins incoming replies to the selected IP and port. No name
/// resolution, multicast, broadcasts, discovery or subscriptions are needed.
pub fn connect(w: *Wing, ip: []const u8) !void {
    try w.open(ip, port);
}
fn open(w: *Wing, ip: []const u8, number: u16) !void {
    w.disconnect();
    if (!supported) return error.Unsupported;
    const addr = std.Io.net.Ip4Address.parse(ip, number) catch return error.InvalidAddress;
    if (addr.bytes[0] == 0 or addr.bytes[0] >= 224) return error.InvalidAddress;
    const fd = try datagram();
    errdefer _ = c.close(fd);
    const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, number), .addr = @bitCast(addr.bytes) };
    if (c.connect(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0) return error.Network;
    w.fd = fd;
}
fn datagram() !c_int {
    const fd = c.socket(c.AF.INET, c.SOCK.DGRAM, 0);
    if (fd < 0) return error.Network;
    errdefer _ = c.close(fd);
    const flags = c.fcntl(fd, c.F.GETFL, @as(c_int, 0));
    const nonblocking: c_int = @bitCast(c.O{ .NONBLOCK = true });
    if (flags < 0 or c.fcntl(fd, c.F.SETFL, flags | nonblocking) != 0 or c.fcntl(fd, c.F.SETFD, @as(c_int, c.FD_CLOEXEC)) != 0) return error.Network;
    return fd;
}
pub fn disconnect(w: *Wing) void {
    if (supported and w.fd >= 0) _ = c.close(w.fd);
    w.* = .{};
}
pub fn status(w: *const Wing, ms: u64) Status {
    if (w.fd < 0) return .disconnected;
    if (w.replaced) return .stale;
    if (w.seen == null) return if (w.started == null or fresh(w.started, ms)) .waiting else .stale;
    return if (fresh(w.seen, ms)) .online else .stale;
}
pub fn name(w: *const Wing) []const u8 {
    return w.identity.text();
}
pub fn version(w: *const Wing) []const u8 {
    return w.firmware.text();
}
pub fn channel(w: *const Wing, n: usize, ms: u64) Channel {
    if (n < 1 or n > w.strips.len or w.status(ms) != .online) return .{};
    const s = &w.strips[n - 1];
    return .{
        .fader = if (s.has(.fdr, ms)) s.fader else null,
        .pan = if (s.has(.pan, ms)) s.pan else null,
        .mute = if (s.has(.mute, ms)) s.mute else null,
        .name = if (s.has(.@"$name", ms)) s.label.text() else "",
    };
}
/// The full-size desks have eight Local In preamps. Their additional AUX
/// inputs use a separate group. Only positively identified full-size model
/// strings are restricted. The Rack and Compact each have 24 local preamps.
pub fn maxLocal(w: *const Wing) usize {
    return w.local_count;
}
/// Physical preamp name, independent of channel-strip assignment. Borrowed
/// until the next tick. The USB page requests LCL n for each direct-route
/// candidate n in the displayed bank.
pub fn localName(w: *const Wing, n: usize, ms: u64) []const u8 {
    if (n < 1 or n > w.maxLocal() or w.status(ms) != .online) return "";
    const source = &w.sources[n - 1];
    return if (fresh(source.at, ms)) source.label.text() else "";
}
pub fn usb(w: *const Wing, n: usize, ms: u64) ?Route {
    if (n < 1 or n > w.outputs.len or w.status(ms) != .online) return null;
    const o = &w.outputs[n - 1];
    if (!fresh(o.group_at, ms) or !fresh(o.input_at, ms)) return null;
    return .{ .group = o.group, .input = o.input };
}
pub fn patchStatus(w: *const Wing, n: usize, ms: u64) PatchStatus {
    if (n < 1 or n > w.outputs.len) return .idle;
    const o = &w.outputs[n - 1];
    return switch (o.state) {
        .pending => if (fresh(o.started, ms) and w.status(ms) == .online) .pending else .failed,
        .verified => if (w.usb(n, ms) != null and o.local(n)) .verified else .failed,
        else => o.state,
    };
}
pub fn tick(w: *Wing, first: usize, ms: u64) void {
    w.poll(first, ms, false);
}
pub fn tickUsb(w: *Wing, first: usize, ms: u64) void {
    w.poll(first, ms, true);
}
fn poll(w: *Wing, first: usize, ms: u64, routing: bool) void {
    if (!supported or w.fd < 0) return;
    if (w.started == null) w.started = ms;
    // Old UDP replies can remain queued when the app slept or hid the panel.
    const resumed = w.previous != null and !fresh(w.previous, ms);
    w.previous = ms;
    if (resumed) {
        w.strips = @splat(.{});
        w.sources = @splat(.{});
        for (&w.outputs) |*o| o.* = .{ .state = if (o.state == .idle) .idle else .failed };
        w.probe_at = 0;
        w.poll_at = 0;
    }
    for (0..64) |_| if (!w.readOne(ms, resumed)) break;
    if (w.replaced) return;
    if (ms >= w.probe_at) {
        w.send("/?\x00\x00") catch {};
        w.probe_at = ms +| 500;
    }
    if (w.status(ms) != .online or first < 1 or first > if (routing) w.outputs.len else w.strips.len) return;
    if (first != w.start or routing != w.routing) {
        w.start = first;
        w.routing = routing;
        w.cursor = 0;
        w.poll_at = 0;
    }
    if (ms < w.poll_at) return;
    w.poll_at = ms +| 40;
    for (0..2) |_| {
        const n = first + w.cursor;
        w.cursor = (w.cursor + 1) % 8;
        if (routing) {
            if (n <= w.outputs.len) w.readRoute(n);
            if (n <= w.maxLocal()) {
                var m: Message = .{};
                m.add("/io/in/LCL/{d}/name", .{n});
                w.send(m.data()) catch {};
            }
        } else if (n <= w.strips.len) {
            for ([_]Field{ .fdr, .pan, .mute, .@"$name" }) |field| w.readChannel(n, @tagName(field));
        }
    }
}
fn readOne(w: *Wing, ms: u64, discard: bool) bool {
    var bytes: [513]u8 = undefined;
    const size = c.recv(w.fd, &bytes, bytes.len, 0);
    if (size < 0) return false;
    if (!discard and size < bytes.len) w.accept(bytes[0..@intCast(size)], ms);
    return true;
}
fn send(w: *Wing, b: []const u8) !void {
    if (!supported or w.fd < 0 or c.send(w.fd, b.ptr, b.len, 0) != b.len) return error.Network;
}
fn readChannel(w: *Wing, n: usize, leaf: []const u8) void {
    var m: Message = .{};
    m.add("/ch/{d}/{s}", .{ n, leaf });
    w.send(m.data()) catch {};
}
fn readRoute(w: *Wing, n: usize) void {
    for ([_][]const u8{ "grp", "in" }) |leaf| {
        var m: Message = .{};
        m.add("/io/out/USB/{d}/{s}", .{ n, leaf });
        w.send(m.data()) catch {};
    }
}
/// Absolute changes only. The displayed state comes from the console's next
/// readback. A dropped datagram is never retried as an unsolicited write.
pub fn set(w: *Wing, n: usize, change: Change, ms: u64) !void {
    const ch = w.channel(n, ms);
    const field: Field = switch (change) {
        .fader => |v| if (ch.fader == null) return error.NoReadback else if (v >= -144 and v <= 10) .fdr else return error.OutOfRange,
        .pan => |v| if (ch.pan == null) return error.NoReadback else if (v >= -100 and v <= 100) .pan else return error.OutOfRange,
        .mute => if (ch.mute != null) .mute else return error.NoReadback,
    };
    var m: Message = .{};
    m.add("/ch/{d}/{s}", .{ n, @tagName(field) });
    switch (change) {
        .mute => |v| {
            m.add(",i", .{});
            m.word(@intFromBool(v));
        },
        .fader, .pan => |v| {
            m.add(",f", .{});
            m.word(@bitCast(v));
        },
    }
    try w.send(m.data());
    w.readChannel(n, @tagName(field));
}
/// Only the direct, same-numbered recording path on a Rack is writable.
/// One node command pairs source group and input. Gate further writes on the
/// node acknowledgement and a fresh read of both leaves, never a local guess.
pub fn patchLocal(w: *Wing, n: usize, ms: u64) !void {
    if (n < 1 or n > w.maxLocal()) return error.OutOfRange;
    for (1..25) |i| if (w.patchStatus(i, ms) == .pending) return error.Busy;
    _ = w.usb(n, ms) orelse return error.NoReadback;
    const o = &w.outputs[n - 1];
    if (o.local(n)) {
        o.state = .verified;
        return;
    }
    var m: Message = .{};
    m.add("/io/out/USB/{d}", .{n});
    m.add(",s", .{});
    m.add("grp=LCL,in={d}", .{n});
    try w.send(m.data());
    o.* = .{ .state = .pending, .started = ms };
}

const Message = struct {
    bytes: [128]u8 = @splat(0),
    len: usize = 0,
    fn add(m: *Message, comptime format: []const u8, args: anytype) void {
        const t = std.fmt.bufPrint(m.bytes[m.len..], format, args) catch unreachable;
        m.len += (t.len + 4) & ~@as(usize, 3);
    }
    fn word(m: *Message, v: u32) void {
        std.mem.writeInt(u32, m.bytes[m.len..][0..4], v, .big);
        m.len += 4;
    }
    fn data(m: *const Message) []const u8 {
        return m.bytes[0..m.len];
    }
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
fn string(rest: *[]const u8) ?[]const u8 {
    const s = rest.*;
    const n = std.mem.findScalar(u8, s, 0) orelse return null;
    const end = (n + 4) & ~@as(usize, 3);
    if (end > s.len or !std.mem.allEqual(u8, s[n..end], 0)) return null;
    rest.* = s[end..];
    return s[0..n];
}
const Reply = struct {
    path: []const u8,
    text: []const u8,
    value: union(enum) { text, number: f32, integer: i32 },
    fn parse(packet: []const u8) ?Reply {
        if (packet.len > 512 or packet.len % 4 != 0) return null;
        var rest = packet;
        const path = string(&rest) orelse return null;
        const tags = string(&rest) orelse return null;
        const printable = string(&rest) orelse return null;
        var r = Reply{ .path = path, .text = printable, .value = .text };
        if (eq(tags, ",s") and rest.len == 0) return r;
        if (rest.len != 8 or printable.len == 0) return null;
        for (printable) |ch| if (!std.ascii.isPrint(ch)) return null;
        const fraction: f32 = @bitCast(std.mem.readInt(u32, rest[0..4], .big));
        if (!(fraction >= 0 and fraction <= 1)) return null;
        const word = std.mem.readInt(u32, rest[4..8], .big);
        if (eq(tags, ",sfi")) r.value = .{ .integer = @bitCast(word) } else if (eq(tags, ",sff")) r.value = .{ .number = @bitCast(word) } else return null;
        return r;
    }
};
fn index(path: *[]const u8, max: usize) ?usize {
    const s = path.*;
    if (s.len == 0 or s[0] == '0') return null;
    var n: usize = 0;
    for (s, 0..) |v, i| {
        if (!std.ascii.isDigit(v)) {
            if (i == 0 or (v != '/' and v != '*')) return null;
            path.* = s[i..];
            return n;
        }
        n = n * 10 + (v - '0');
        if (n > max) return null;
    }
    return null;
}
fn accept(w: *Wing, b: []const u8, ms: u64) void {
    const r = Reply.parse(b) orelse return;
    var path = r.path;
    if (eq(path, "/?") and r.value == .text) {
        var it = std.mem.splitScalar(u8, r.text, ',');
        if (!eq(it.next() orelse return, "WING")) return;
        _ = it.next() orelse return;
        const desk = it.next() orelse return;
        const model = it.next() orelse return;
        const serial = it.next() orelse return;
        const firmware = it.next() orelse return;
        if (model.len == 0 or firmware.len == 0 or serial.len > 64) return;
        if (w.seen != null and !eq(serial, w.serial.text())) {
            // If the address now belongs to another desk, require reconnection.
            w.replaced = true;
            return;
        }
        w.local_count = if (std.ascii.eqlIgnoreCase(model, "ngc-full") or std.ascii.eqlIgnoreCase(model, "wing-bk")) 8 else 24;
        w.serial.store(serial);
        w.identity.store(if (desk.len == 0) model else desk);
        w.firmware.store(firmware);
        w.seen = ms;
        return;
    }
    if (w.status(ms) != .online) return;
    if (std.mem.startsWith(u8, path, "/ch/")) {
        path = path[4..];
        const n = index(&path, w.strips.len) orelse return;
        const s = &w.strips[n - 1];
        const field = std.meta.stringToEnum(Field, path[1..]) orelse return;
        if (path[0] != '/') return;
        switch (field) {
            .fdr => if (r.value == .number and r.value.number >= -144 and r.value.number <= 10) {
                s.fader = r.value.number;
            } else return,
            .pan => if (r.value == .number and r.value.number >= -100 and r.value.number <= 100) {
                s.pan = r.value.number;
            } else return,
            .mute => if (r.value == .integer and (r.value.integer == 0 or r.value.integer == 1)) {
                s.mute = r.value.integer == 1;
            } else return,
            .@"$name" => if (r.value == .text) {
                s.label.store(r.text);
            } else return,
        }
        s.at[@backingInt(field)] = ms;
    } else if (std.mem.startsWith(u8, path, "/io/in/LCL/")) {
        path = path["/io/in/LCL/".len..];
        const n = index(&path, w.sources.len) orelse return;
        if (!eq(path, "/name") or r.value != .text) return;
        const source = &w.sources[n - 1];
        source.label.store(r.text);
        source.at = ms;
    } else if (std.mem.startsWith(u8, path, "/io/out/USB/")) {
        path = path["/io/out/USB/".len..];
        const n = index(&path, w.outputs.len) orelse return;
        const o = &w.outputs[n - 1];
        if (o.state == .pending and !fresh(o.started, ms)) o.state = .failed;
        if (o.state == .pending and !o.ack) {
            if (!eq(path, "*") or r.value != .text) return;
            if (!eq(r.text, "OK")) {
                o.state = .failed;
                return;
            }
            o.ack = true;
            w.readRoute(n);
            return;
        }
        if (eq(path, "/grp") and r.value == .text) {
            o.group = for (groups) |g| {
                if (eq(r.text, g)) break g;
            } else return;
            o.group_at = ms;
        } else if (eq(path, "/in") and r.value == .integer and r.value.integer >= 1 and r.value.integer <= 64) {
            o.input = @intCast(r.value.integer);
            o.input_at = ms;
        } else return;
        if (o.state == .pending and o.group_at != null and o.input_at != null and o.local(n)) o.state = .verified;
    }
}

test "WING rejects invalid addresses, unobserved changes and out-of-range patches" {
    var w = Wing{};
    defer w.disconnect();
    const t = std.testing;
    if (!supported) return error.SkipZigTest;
    for ([_][]const u8{ "wing", "0.0.0.0", "1", "255.255.255.255", "224.0.0.1", "127.0.0.1:123", "10.1.300.9" }) |bad| try t.expectError(error.InvalidAddress, w.connect(bad));
    w.tick(1, 0);
    w.tickUsb(41, 0);
    try t.expectEqual(Status.disconnected, w.status(0));
    try t.expectError(error.NoReadback, w.set(1, .{ .fader = -2 }, 0));
    try t.expectError(error.NoReadback, w.patchLocal(1, 0));
    try t.expectError(error.OutOfRange, w.patchLocal(25, 0));
    try t.expectEqual(0, w.name().len + w.version().len);
}

// A loopback-only stand-in. These tests never open a remote address or the
// console port. All test clocks and packet payloads are supplied explicitly.
pub const Mock = if (!builtin.is_test) void else struct {
    fd: c_int,
    pub fn open(w: *Wing) !Mock {
        const fd = try datagram();
        errdefer _ = c.close(fd);
        const local = [4]u8{ 127, 0, 0, 1 };
        var a = c.sockaddr.in{ .addr = @bitCast(local), .port = 0 };
        if (c.bind(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0) return error.Loopback;
        var len: c.socklen_t = @sizeOf(c.sockaddr.in);
        if (c.getsockname(fd, @ptrCast(&a), &len) != 0) return error.Loopback;
        try w.open("127.0.0.1", std.mem.bigToNative(u16, a.port));
        errdefer w.disconnect();
        if (c.getsockname(w.fd, @ptrCast(&a), &len) != 0 or c.connect(fd, @ptrCast(&a), len) != 0) return error.Loopback;
        return .{ .fd = fd };
    }
    pub fn close(s: Mock) void {
        _ = c.close(s.fd);
    }
    pub fn readable(fd: c_int) !void {
        var fds = [_]c.pollfd{.{ .fd = fd, .events = c.POLL.IN, .revents = 0 }};
        if (c.poll(&fds, 1, 500) != 1) return error.MissingPacket;
    }
    /// In tests only, await exactly this many replies before examining the UI.
    /// A socket becoming readable guarantees only the first packet is ready.
    pub fn read(w: *Wing, ms: u64, count: usize) !void {
        for (0..count) |_| {
            try readable(w.fd);
            if (!w.readOne(ms, false)) return error.MissingPacket;
        }
    }
    pub fn expect(s: Mock, bytes: []const u8) !void {
        try readable(s.fd);
        var data: [256]u8 = undefined;
        const k = c.recv(s.fd, &data, data.len, 0);
        if (k < 0) return error.MissingPacket;
        try std.testing.expectEqualSlices(u8, bytes, data[0..@intCast(k)]);
    }
    pub fn quiet(s: Mock) !void {
        var data: [256]u8 = undefined;
        try std.testing.expect(c.recv(s.fd, &data, data.len, 0) < 0);
    }
    pub fn query(s: Mock, comptime format: []const u8, args: anytype) !void {
        var m = Message{};
        m.add(format, args);
        try s.expect(m.data());
    }
    pub fn respond(s: Mock, bytes: []const u8) !void {
        if (c.send(s.fd, bytes.ptr, bytes.len, 0) != bytes.len) return error.Loopback;
    }
    pub fn reply(s: Mock, path: []const u8, value: []const u8) !void {
        var m = Message{};
        m.add("{s}", .{path});
        m.add(",s", .{});
        m.add("{s}", .{value});
        try s.respond(m.data());
    }
    pub fn integer(s: Mock, path: []const u8, num: u32) !void {
        var m = Message{};
        m.add("{s}", .{path});
        m.add(",sfi", .{});
        m.add("{d}", .{num});
        m.word(0);
        m.word(num);
        try s.respond(m.data());
    }
    pub fn identify(s: Mock, w: *Wing) !void {
        w.tick(1, 0);
        try s.expect("/?\x00\x00");
        try s.quiet();
        try std.testing.expectEqual(Status.waiting, w.status(0));
        try std.testing.expectEqual(Status.stale, w.status(2001));
        try s.reply("/?", "WING,127.0.0.1,Studio,wing-rack,TEST0001,3.1.0");
        try readable(w.fd);
    }
};

test "WING matches linked names and engineering units, never guesses mute or fader success" {
    if (!supported) return error.SkipZigTest;
    const t = std.testing;
    var w = Wing{};
    defer w.disconnect();
    const desk = try Mock.open(&w);
    defer desk.close();
    try desk.identify(&w);
    w.tick(1, 5);
    try t.expectEqual(Status.online, w.status(5));
    try t.expectEqualStrings("Studio", w.name());
    try t.expectEqualStrings("3.1.0", w.version());
    try desk.expect("/ch/1/fdr\x00\x00\x00");
    try desk.expect("/ch/1/pan\x00\x00\x00");
    try desk.expect("/ch/1/mute\x00\x00");
    try desk.expect("/ch/1/$name\x00");
    for ([_][]const u8{ "fdr", "pan", "mute", "$name" }) |field| try desk.query("/ch/2/{s}", .{field});
    try desk.quiet();
    // Byte-for-byte numeric replies published in WING Remote Protocols 3.1.
    try desk.respond("/ch/1/fdr\x00\x00\x00,sff\x00\x00\x00\x00-oo\x00\x00\x00\x00\x00\xc3\x10\x00\x00");
    try desk.respond("/ch/1/mute\x00\x00,sfi\x00\x00\x00\x001\x00\x00\x00\x3f\x80\x00\x00\x00\x00\x00\x01");
    try desk.respond("/ch/1/pan\x00\x00\x00,sff\x00\x00\x00\x00-50\x00\x3e\x80\x00\x00\xc2\x48\x00\x00");
    try desk.reply("/ch/1/$name", "Bass");
    try Mock.read(&w, 10, 4);
    w.tick(1, 10);
    const ch = w.channel(1, 10);
    try t.expectEqualStrings("Bass", ch.name);
    try t.expectEqual(-144, ch.fader.?);
    try t.expectEqual(-50, ch.pan.?);
    try t.expect(ch.mute.?);
    try t.expectError(error.NoReadback, w.set(2, .{ .mute = false }, 11));
    try t.expectError(error.OutOfRange, w.set(1, .{ .fader = std.math.nan(f32) }, 11));
    try t.expectError(error.OutOfRange, w.set(1, .{ .pan = 101 }, 11));
    try desk.quiet();
    try w.set(1, .{ .fader = -3 }, 11);
    try desk.expect("/ch/1/fdr\x00\x00\x00,f\x00\x00\xc0\x40\x00\x00");
    try desk.expect("/ch/1/fdr\x00\x00\x00");
    try w.set(1, .{ .pan = 100 }, 11);
    try desk.expect("/ch/1/pan\x00\x00\x00,f\x00\x00\x42\xc8\x00\x00");
    try desk.expect("/ch/1/pan\x00\x00\x00");
    try w.set(1, .{ .mute = false }, 11);
    try desk.expect("/ch/1/mute\x00\x00,i\x00\x00\x00\x00\x00\x00");
    try desk.expect("/ch/1/mute\x00\x00");
    try t.expect(w.channel(1, 15).mute.?);
    try desk.integer("/ch/1/mute", 0);
    try Mock.readable(w.fd);
    w.tick(1, 20);
    try t.expect(!w.channel(1, 20).mute.?);
    try desk.quiet();
    try desk.reply("/?", "WING,127.0.0.1,Studio,wing-rack,TEST0002,3.1.0");
    try Mock.readable(w.fd);
    w.tick(1, 21);
    try t.expectEqual(Status.stale, w.status(21));
    try t.expectError(error.NoReadback, w.set(1, .{ .mute = false }, 21));
    try desk.quiet();
}

test "WING Rack sends one USB node change and requires both matching readbacks after acknowledgement" {
    if (!supported) return error.SkipZigTest;
    const t = std.testing;
    var w = Wing{};
    defer w.disconnect();
    const desk = try Mock.open(&w);
    defer desk.close();
    try desk.identify(&w);
    w.tickUsb(17, 2);
    for (17..19) |n| {
        try desk.query("/io/out/USB/{d}/grp", .{n});
        try desk.query("/io/out/USB/{d}/in", .{n});
        try desk.query("/io/in/LCL/{d}/name", .{n});
    }
    try desk.reply("/io/in/LCL/17/name", "Overhead");
    try desk.reply("/io/out/USB/17/grp", "BUS");
    try desk.integer("/io/out/USB/17/in", 4);
    try desk.reply("/io/out/USB/18/grp", "OFF");
    try desk.integer("/io/out/USB/18/in", 1);
    try Mock.read(&w, 6, 5);
    w.tickUsb(17, 6);
    try t.expectEqualStrings("Overhead", w.localName(17, 6));
    try t.expectEqualStrings("", w.localName(17, 2010));
    const old = w.usb(17, 6).?;
    try t.expectEqualStrings("BUS", old.group);
    try t.expectEqual(4, old.input);
    try w.patchLocal(17, 6);
    try desk.expect("/io/out/USB/17\x00\x00,s\x00\x00grp=LCL,in=17\x00\x00\x00");
    try t.expectEqual(PatchStatus.pending, w.patchStatus(17, 6));
    try t.expectError(error.Busy, w.patchLocal(18, 7));
    try desk.reply("/io/out/USB/17/grp", "LCL");
    try desk.integer("/io/out/USB/17/in", 17);
    try desk.reply("/io/out/USB/17*", "OK");
    try Mock.read(&w, 11, 3);
    w.tickUsb(17, 11);
    try desk.query("/io/out/USB/17/grp", .{});
    try desk.query("/io/out/USB/17/in", .{});
    try t.expect(w.usb(17, 11) == null);
    try desk.reply("/io/out/USB/17/grp", "LCL");
    try Mock.readable(w.fd);
    w.tickUsb(17, 13);
    try t.expectEqual(PatchStatus.pending, w.patchStatus(17, 13));
    try desk.integer("/io/out/USB/17/in", 17);
    try Mock.readable(w.fd);
    w.tickUsb(17, 14);
    try t.expectEqual(PatchStatus.verified, w.patchStatus(17, 14));
    try t.expectEqualStrings("BUS", old.group);
    try t.expectEqualStrings("LCL", w.usb(17, 14).?.group);
    try w.patchLocal(17, 15);
    try desk.quiet();
    try w.patchLocal(18, 16);
    try desk.expect("/io/out/USB/18\x00\x00,s\x00\x00grp=LCL,in=18\x00\x00\x00");
    try desk.reply("/io/out/USB/18*", "VALUE ERROR");
    try Mock.readable(w.fd);
    w.tickUsb(17, 17);
    try t.expectEqual(PatchStatus.failed, w.patchStatus(18, 17));
    try desk.quiet();
    try t.expectEqual(Status.stale, w.status(2010));
    try t.expect(w.usb(17, 2010) == null);
    try t.expectError(error.NoReadback, w.patchLocal(17, 2010));
}

test "WING Rack and Compact expose all Local inputs while the full-size desks have eight" {
    const t = std.testing;
    for ([_][]const u8{ "ngc-full", "WING-BK", "wing-rack", "wing-compact", "unrecognized" }, [_]usize{ 8, 8, 24, 24, 24 }) |model, max| {
        var w = Wing{};
        var m = Message{};
        m.add("/?", .{});
        m.add(",s", .{});
        m.add("WING,127.0.0.1,Studio,{s},NO_SERIAL,3.1.0", .{model});
        w.accept(m.data(), 10);
        try t.expectEqual(max, w.maxLocal());
        try t.expectError(error.OutOfRange, w.patchLocal(max + 1, 11));
        try t.expectError(error.NoReadback, w.patchLocal(max, 11));
    }
}

test "WING parser ignores truncated, misaddressed, wrong-type and out-of-range data" {
    const t = std.testing;
    var w = Wing{ .fd = 0, .seen = 100 };
    const packet = "/ch/40/fdr\x00\x00,sff\x00\x00\x00\x00-3.0\x00\x00\x00\x00\x3f\x2c\xcc\xcd\xc0\x40\x00\x00";
    for (0..packet.len) |len| w.accept(packet[0..len], 100);
    try t.expect(w.channel(40, 100).fader == null);
    w.accept(packet, 200);
    try t.expectEqual(-3, w.channel(40, 200).fader.?);
    for ([_]usize{ 0, 4, 5, 6, 10, 11, 15, 16, 21, 24, 28 }) |at| {
        var bad = packet.*;
        bad[at] = 0xff;
        w.accept(&bad, 1200);
    }
    w.accept("/ch/40/fdr\x00\x00,sfi\x00\x00\x00\x001\x00\x00\x00\x3f\x80\x00\x00\x00\x00\x00\x01", 1200);
    w.accept("/ch/40/fdr\x00\x00,sff\x00\x00\x00\x000\x00\x00\x00\x3f\x80\x00\x00\x7f\xc0\x00\x00", 1200);
    w.accept("/ch/40/fdr\x00\x00,sff\x00\x00\x00\x0011\x00\x00\x3f\x80\x00\x00\x41\x30\x00\x00", 1200);
    w.accept("/ch/40/mute\x00,sfi\x00\x00\x00\x002\x00\x00\x00\x3f\x80\x00\x00\x00\x00\x00\x02", 1200);
    w.accept("/ch/0/mute\x00\x00,sfi\x00\x00\x00\x001\x00\x00\x00\x3f\x80\x00\x00\x00\x00\x00\x01", 1200);
    try t.expect(w.channel(40, 1200).mute == null);
    try t.expectEqual(-3, w.channel(40, 1200).fader.?);
    w.seen = 1200;
    try t.expectEqual(Status.online, w.status(2200));
    try t.expect(w.channel(40, 2200).fader == null);
}

test "WING pending USB writes time out without a retry and late packets cannot unlock another change" {
    if (!supported) return error.SkipZigTest;
    const t = std.testing;
    var w = Wing{};
    defer w.disconnect();
    const desk = try Mock.open(&w);
    defer desk.close();
    try desk.identify(&w);
    w.tickUsb(41, 2);
    for (0..4) |bank| {
        const updated = 2 + bank * 50;
        if (bank != 0) w.tickUsb(41, updated);
        for (0..2) |i| {
            const n = 41 + bank * 2 + i;
            try desk.query("/io/out/USB/{d}/grp", .{n});
            try desk.query("/io/out/USB/{d}/in", .{n});
        }
    }
    try desk.reply("/io/out/USB/48/grp", "MAIN");
    try desk.integer("/io/out/USB/48/in", 2);
    try Mock.read(&w, 159, 2);
    w.tickUsb(41, 159);
    try t.expectEqualStrings("MAIN", w.usb(48, 159).?.group);
    try t.expectError(error.OutOfRange, w.patchLocal(48, 159));
    try desk.quiet();
    // Set up a confirmed source without sending any commands to the console.
    w.outputs[0] = .{ .group = "MAIN", .group_at = 159, .input = 1, .input_at = 159 };
    try w.patchLocal(1, 160);
    try desk.expect("/io/out/USB/1\x00\x00\x00,s\x00\x00grp=LCL,in=1\x00\x00\x00\x00");
    try desk.reply("/io/out/USB/1*", "OK");
    try desk.reply("/io/out/USB/1/grp", "LCL");
    try desk.integer("/io/out/USB/1/in", 1);
    try Mock.readable(w.fd);
    w.tickUsb(1, 2300);
    try t.expectEqual(Status.stale, w.status(2300));
    try t.expectEqual(PatchStatus.failed, w.patchStatus(1, 2300));
    try t.expectError(error.NoReadback, w.patchLocal(1, 2300));
    try desk.expect("/?\x00\x00");
    try desk.quiet();
}
