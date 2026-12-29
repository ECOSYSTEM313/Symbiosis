//! Front-panel client for one WING over OSC. Owned by the UI only, never called
//! from the audio thread. Use connect(ip), tick(first, ms) or tickUsb(first, ms)
//! every UI frame, disconnect() when closing. All indices are one-based.
//! Polling only reads. Every change requires an explicit set or patchLocal call.
//! WING Remote Protocols 3.1 pp. 19–24, 45, 47: UDP/2223, single OSC messages,
//! typed leaf reads, node writes. The raw slider fraction in numeric replies is
//! NOT the value used by writes. The final word is actual dB, pan or integer.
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
previous: ?u64 = null,
probe_at: u64 = 0,
poll_at: u64 = 0,
start: usize = 0,
routing: bool = false,
cursor: usize = 0,
strips: [40]Strip = @splat(.{}),
outputs: [48]Output = @splat(.{}),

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
        for (&w.outputs) |*o| o.* = .{ .state = if (o.state == .idle) .idle else .failed };
        w.probe_at = 0;
        w.poll_at = 0;
    }
    var bytes: [513]u8 = undefined;
    for (0..64) |_| {
        const size = c.recv(w.fd, &bytes, bytes.len, 0);
        if (size < 0) break;
        if (resumed or size == bytes.len) continue;
        w.accept(bytes[0..@intCast(size)], ms);
    }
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
        } else if (n <= w.strips.len) {
            for ([_]Field{ .fdr, .pan, .mute, .@"$name" }) |field| w.readChannel(n, @tagName(field));
        }
    }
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
    if (n < 1 or n > 24) return error.OutOfRange;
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
        if (rest.len != 8) return null;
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
        if (w.serial.len != 0 and !eq(serial, w.serial.text())) return;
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
            for (groups) |g| if (eq(r.text, g)) {
                o.group = g;
                o.group_at = ms;
                break;
            } else return;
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
    for ([_][]const u8{ "wing", "0.0.0.0", "1", "255.255.255.255", "224.0.0.1", "127.0.0.1:123", "10.1.300.9" }) |bad| try t.expectError(error.InvalidAddress, w.connect(bad));
    w.tick(1, 0);
    w.tickUsb(41, 0);
    try t.expectEqual(Status.disconnected, w.status(0));
    try t.expectError(error.NoReadback, w.set(1, .{ .fader = -2 }, 0));
    try t.expectError(error.NoReadback, w.patchLocal(1, 0));
    try t.expectError(error.OutOfRange, w.patchLocal(25, 0));
    try t.expectEqual(0, w.name().len + w.version().len);
}
