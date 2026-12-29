//! Finds controllers that cannot call out by themselves: tablets on a USB cable, and
//! those that may only be found by Bonjour, as an iPad. It asks the services that this
//! computer has for that anyway, and its thread may wait for them. Nothing is started
//! that does not run already.
const std = @import("std");
const builtin = @import("builtin");
const c = std.c;
const lan = @import("lan.zig");
const Network = @import("network.zig");
const Bonjour = @import("bonjour.zig");
const Finder = @This();
const darwin = builtin.os.tag.isDarwin();
const ms = std.time.ns_per_ms;

pub const Options = struct {
    /// What iPads and iPhones are reached through on a Mac.
    mux: ?[]const u8 = if (darwin) "/var/run/usbmuxd" else null,
    /// Where the tool of Android listens, if somebody has started it.
    adb: ?u16 = 5037,
    /// Where the app on the tablet listens.
    port: u16 = lan.port,
    bonjour: bool = darwin,
    /// Tests stay on this computer.
    local: bool = false,
};
const Cable = struct {
    id: u64,
    way: union(enum) { apple: u32, android: Serial },
};
pub const Serial = struct {
    bytes: [64]u8 = undefined,
    len: u8 = 0,
    fn text(s: *const Serial) []const u8 {
        return s.bytes[0..s.len];
    }
};
pub const most = 8;

net: *Network,
how: Options,
quit: std.atomic.Value(bool) = .init(false),
pipe: [2]c.fd_t = .{ -1, -1 },
thread: ?std.Thread = null,
cables: [most]Cable = undefined,
count: usize = 0,

pub fn open(alloc: std.mem.Allocator, net: *Network, how: Options) !*Finder {
    const f = try alloc.create(Finder);
    errdefer alloc.destroy(f);
    f.* = .{ .net = net, .how = how };
    if (c.pipe(&f.pipe) != 0) return error.Network;
    errdefer for (f.pipe) |fd| {
        _ = c.close(fd);
    };
    for (f.pipe) |fd| if (!Network.calm(fd)) return error.Network;
    f.thread = try std.Thread.spawn(.{}, run, .{f});
    return f;
}
/// Before the network goes.
pub fn close(f: *Finder, alloc: std.mem.Allocator) void {
    f.quit.store(true, .release);
    f.wake();
    f.thread.?.join();
    for (f.pipe) |fd| _ = c.close(fd);
    alloc.destroy(f);
}
/// Any thread: somebody wants a way through a cable.
pub fn wake(f: *Finder) void {
    _ = c.write(f.pipe[1], "x", 1);
}

fn run(f: *Finder) void {
    var bonjour = Bonjour.Browser{};
    if (f.how.bonjour) bonjour.open(f.how.local);
    defer bonjour.close();
    var next: u64 = 0;
    while (!f.quit.load(.acquire)) {
        const at = Network.now();
        if (at >= next) {
            next = at + 1000 * ms;
            f.look();
            bonjour.tell(f.net);
        }
        for (f.cables[0..f.count]) |*x| if (f.net.wanted(x.id)) f.net.adopt(x.id, f.way(x));
        var fds = [_]c.pollfd{ .{ .fd = f.pipe[0], .events = c.POLL.IN, .revents = 0 }, .{ .fd = bonjour.socket(), .events = c.POLL.IN, .revents = 0 } };
        _ = c.poll(&fds, fds.len, @intCast(@min(1000, (next -| Network.now()) / ms + 1)));
        var junk: [64]u8 = undefined;
        while (c.read(f.pipe[0], &junk, junk.len) > 0) {}
        if (fds[1].revents != 0) bonjour.hear(f.net, &f.quit);
    }
}
fn look(f: *Finder) void {
    var now: [most]Cable = undefined;
    var n: usize = 0;
    if (f.how.mux) |path| {
        var room: [most]Apple = undefined;
        if (apples(path, &room)) |all| {
            for (all) |*a| add(&now, &n, .{ .id = a.id, .way = .{ .apple = a.number } });
        } else |e| if (e != error.NotThere) f.keep(.apple, &now, &n);
    }
    if (f.how.adb) |port| {
        var room: [most]Serial = undefined;
        if (androids(port, &room)) |all| {
            for (all) |*s| add(&now, &n, .{ .id = idOf("android", s.text()), .way = .{ .android = s.* } });
        } else |e| if (e != error.NotThere) f.keep(.android, &now, &n);
    }
    for (f.cables[0..f.count]) |*old| {
        for (now[0..n]) |*x| {
            if (x.id == old.id) break;
        } else f.net.lose(old.id);
    }
    @memcpy(f.cables[0..n], now[0..n]);
    f.count = n;
    for (now[0..n]) |*x| {
        var p = Network.Peer{ .id = x.id, .data = .{ .ip = @splat(0), .port = 0 }, .control = f.how.port, .cable = true };
        p.call(if (x.way == .apple) "iPad or iPhone" else "Android");
        f.net.sight(p);
    }
}
fn add(to: *[most]Cable, n: *usize, x: Cable) void {
    if (n.* == most) return;
    to[n.*] = x;
    n.* += 1;
}
/// A service that is busy says nothing about cables, so they stay.
fn keep(f: *const Finder, kind: std.meta.Tag(@FieldType(Cable, "way")), to: *[most]Cable, n: *usize) void {
    for (f.cables[0..f.count]) |*x| if (x.way == kind) add(to, n, x.*);
}
fn way(f: *const Finder, x: *const Cable) ?c.fd_t {
    return switch (x.way) {
        .apple => |number| appleWay(f.how.mux orelse return null, number, f.how.port),
        .android => |*s| androidWay(f.how.adb orelse return null, s.text(), f.how.port),
    } catch null;
}
/// The same device has the same number on every day and on every computer.
fn idOf(kind: []const u8, serial: []const u8) u64 {
    var h = std.hash.Wyhash.init(0x5359);
    h.update(kind);
    h.update(serial);
    return h.final();
}

// ---- Sockets that may wait, but not for long.

fn patient(fd: c.fd_t) void {
    const wait = c.timeval{ .sec = 1, .usec = 0 };
    for ([_]u32{ c.SO.RCVTIMEO, c.SO.SNDTIMEO }) |x| _ = c.setsockopt(fd, c.SOL.SOCKET, x, &wait, @sizeOf(c.timeval));
    Network.prompt(fd);
    _ = c.fcntl(fd, c.F.SETFD, @as(c_int, c.FD_CLOEXEC));
}
fn put(fd: c.fd_t, bytes: []const u8) !void {
    var done: usize = 0;
    while (done < bytes.len) {
        const k = c.send(fd, bytes[done..].ptr, bytes.len - done, if (darwin) 0 else c.MSG.NOSIGNAL);
        if (k <= 0) return error.Closed;
        done += @intCast(k);
    }
}
fn get(fd: c.fd_t, to: []u8) !void {
    var done: usize = 0;
    while (done < to.len) {
        const k = c.recv(fd, to[done..].ptr, to.len - done, 0);
        if (k <= 0) return error.Closed;
        done += @intCast(k);
    }
}

// ---- usbmuxd. Requests and answers are property lists behind four numbers.

pub const Apple = struct { id: u64, number: u32 };
const longest_answer = 1 << 16;

fn mux(path: []const u8) !c.fd_t {
    var a = std.mem.zeroes(c.sockaddr.un);
    a.family = c.AF.UNIX;
    if (path.len >= a.path.len) return error.NotThere;
    @memcpy(a.path[0..path.len], path);
    const fd = c.socket(c.AF.UNIX, c.SOCK.STREAM, 0);
    if (fd < 0) return error.NotThere;
    errdefer _ = c.close(fd);
    patient(fd);
    if (c.connect(fd, @ptrCast(&a), @sizeOf(c.sockaddr.un)) != 0) return error.NotThere;
    return fd;
}
fn ask(fd: c.fd_t, what: []const u8, extra: []const u8, to: *[longest_answer]u8) ![]const u8 {
    var buf: [1024]u8 = undefined;
    const said = try std.fmt.bufPrint(buf[16..], "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>MessageType</key><string>{s}</string><key>ProgName</key><string>Symbiosis</string><key>ClientVersionString</key><string>1</string>{s}</dict></plist>", .{ what, extra });
    // Length, version, kind (a property list), and a number that comes back.
    for ([_]u32{ @intCast(16 + said.len), 1, 8, 1 }, 0..) |x, i| std.mem.writeInt(u32, buf[4 * i ..][0..4], x, .little);
    try put(fd, buf[0 .. 16 + said.len]);
    var head: [16]u8 = undefined;
    try get(fd, &head);
    const len = std.mem.readInt(u32, head[0..4], .little);
    if (len < 16 or len - 16 > to.len) return error.Strange;
    try get(fd, to[0 .. len - 16]);
    return to[0 .. len - 16];
}
/// The values of a property list in their order, without its tree.
const Keys = struct {
    left: []const u8,
    fn next(k: *Keys) ?struct { []const u8, []const u8 } {
        const a = (std.mem.find(u8, k.left, "<key>") orelse return null) + 5;
        const b = std.mem.findPos(u8, k.left, a, "</key>") orelse return null;
        const name = k.left[a..b];
        k.left = k.left[b + 6 ..];
        const open_at = std.mem.findScalar(u8, k.left, '<') orelse return .{ name, "" };
        const shut = std.mem.findScalarPos(u8, k.left, open_at, '>') orelse return .{ name, "" };
        const tag = k.left[open_at + 1 .. shut];
        if (!std.mem.eql(u8, tag, "string") and !std.mem.eql(u8, tag, "integer")) return .{ name, "" };
        const stop = std.mem.findScalarPos(u8, k.left, shut, '<') orelse return .{ name, "" };
        return .{ name, k.left[shut + 1 .. stop] };
    }
};
pub fn readApples(list: []const u8, to: *[most]Apple) []const Apple {
    var n: usize = 0;
    var number: ?u32 = null;
    var serial: []const u8 = "";
    var usb = false;
    var keys = Keys{ .left = list };
    while (true) {
        const x = keys.next();
        if (x == null or std.mem.eql(u8, x.?[0], "Properties")) {
            // An iPad that is known over Wi-Fi is in this list too, but on no cable.
            if (number != null and serial.len > 0 and usb and n < most) {
                to[n] = .{ .id = idOf("apple", serial), .number = number.? };
                n += 1;
            }
            if (x == null) return to[0..n];
            number = null;
            serial = "";
            usb = false;
            continue;
        }
        const name, const value = x.?;
        if (std.mem.eql(u8, name, "DeviceID")) number = std.fmt.parseInt(u32, value, 10) catch null;
        if (std.mem.eql(u8, name, "SerialNumber")) serial = value;
        if (std.mem.eql(u8, name, "ConnectionType")) usb = std.mem.eql(u8, value, "USB");
    }
}
fn apples(path: []const u8, to: *[most]Apple) ![]const Apple {
    const fd = try mux(path);
    defer _ = c.close(fd);
    var room: [longest_answer]u8 = undefined;
    return readApples(try ask(fd, "ListDevices", "", &room), to);
}
/// From here on the socket is the one that the app on the tablet has accepted.
fn appleWay(path: []const u8, number: u32, port: u16) !c.fd_t {
    const fd = try mux(path);
    errdefer _ = c.close(fd);
    var buf: [128]u8 = undefined;
    const extra = try std.fmt.bufPrint(&buf, "<key>DeviceID</key><integer>{d}</integer><key>PortNumber</key><integer>{d}</integer>", .{ number, std.mem.nativeToBig(u16, port) });
    var room: [longest_answer]u8 = undefined;
    var keys = Keys{ .left = try ask(fd, "Connect", extra, &room) };
    while (keys.next()) |x| if (std.mem.eql(u8, x[0], "Number")) return if (std.mem.eql(u8, x[1], "0")) fd else error.NobodyListens;
    return error.Strange;
}

// ---- The server of adb. Every request has its length in front, in hexadecimal digits.

fn bridge(port: u16) !c.fd_t {
    const fd = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    if (fd < 0) return error.NotThere;
    errdefer _ = c.close(fd);
    patient(fd);
    const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, port), .addr = @bitCast([4]u8{ 127, 0, 0, 1 }) };
    if (c.connect(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0) return error.NotThere;
    return fd;
}
fn request(fd: c.fd_t, what: []const u8) !void {
    var buf: [128]u8 = undefined;
    try put(fd, try std.fmt.bufPrint(&buf, "{x:0>4}{s}", .{ what.len, what }));
    var said: [4]u8 = undefined;
    try get(fd, &said);
    if (!std.mem.eql(u8, &said, "OKAY")) return error.Refused;
}
pub fn readAndroids(list: []const u8, to: *[most]Serial) []const Serial {
    var n: usize = 0;
    var lines = std.mem.tokenizeScalar(u8, list, '\n');
    while (lines.next()) |line| {
        var parts = std.mem.tokenizeAny(u8, line, " \t\r");
        const serial = parts.next() orelse continue;
        // Others have not allowed this computer yet, or are switched off.
        if (!std.mem.eql(u8, parts.next() orelse continue, "device") or serial.len > 64 or n == most) continue;
        to[n] = .{ .len = @intCast(serial.len) };
        @memcpy(to[n].bytes[0..serial.len], serial);
        n += 1;
    }
    return to[0..n];
}
fn androids(port: u16, to: *[most]Serial) ![]const Serial {
    const fd = try bridge(port);
    defer _ = c.close(fd);
    try request(fd, "host:devices");
    var size: [4]u8 = undefined;
    try get(fd, &size);
    var room: [4096]u8 = undefined;
    const len = @min(try std.fmt.parseInt(usize, &size, 16), room.len);
    try get(fd, room[0..len]);
    return readAndroids(room[0..len], to);
}
fn androidWay(port: u16, serial: []const u8, there: u16) !c.fd_t {
    const fd = try bridge(port);
    errdefer _ = c.close(fd);
    var buf: [100]u8 = undefined;
    try request(fd, try std.fmt.bufPrint(&buf, "host:transport:{s}", .{serial}));
    try request(fd, try std.fmt.bufPrint(&buf, "tcp:{d}", .{there}));
    return fd;
}
