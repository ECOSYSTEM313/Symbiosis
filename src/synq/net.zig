//! The little of the network that SynQ needs: a clock, datagrams that never wait, and
//! a way to call everybody who is near.
const std = @import("std");
const builtin = @import("builtin");
const c = std.c;
const mac = builtin.os.tag.isDarwin();

extern "c" fn clock_gettime_nsec_np(u32) u64;
extern "c" fn getifaddrs(*?*Interface) c_int;
extern "c" fn freeifaddrs(?*Interface) void;
extern "c" fn arc4random_buf(*anyopaque, usize) void;
const Interface = extern struct { next: ?*Interface, name: [*:0]const u8, flags: c_uint, address: ?*c.sockaddr, mask: ?*c.sockaddr, broadcast: ?*c.sockaddr, data: ?*anyopaque };

/// Our clock in nanoseconds. On a Mac it is the one of the sound devices.
pub fn now() u64 {
    if (mac) return clock_gettime_nsec_np(8);
    var x: c.timespec = undefined;
    _ = c.clock_gettime(.MONOTONIC, &x);
    return @as(u64, @intCast(x.sec)) * std.time.ns_per_s + @as(u64, @intCast(x.nsec));
}
/// What nobody can guess.
pub fn random(to: []u8) void {
    if (mac) arc4random_buf(to.ptr, to.len) else _ = c.getrandom(to.ptr, to.len, 0);
}

pub const Address = struct {
    ip: [4]u8,
    port: u16,
    pub fn raw(a: Address) c.sockaddr.in {
        return .{ .port = std.mem.nativeToBig(u16, a.port), .addr = @bitCast(a.ip) };
    }
    pub fn from(x: *const c.sockaddr.in) Address {
        return .{ .ip = @bitCast(x.addr), .port = std.mem.bigToNative(u16, x.port) };
    }
    /// The same computer, whatever the port.
    pub fn at(a: Address, ip: [4]u8) bool {
        return std.mem.eql(u8, &a.ip, &ip);
    }
};

/// It never waits, and no other program inherits it.
pub fn calm(fd: c.fd_t) bool {
    const nonblock: c_int = @bitCast(c.O{ .NONBLOCK = true });
    const was = c.fcntl(fd, c.F.GETFL, @as(c_int, 0));
    return was >= 0 and c.fcntl(fd, c.F.SETFL, was | nonblock) == 0 and c.fcntl(fd, c.F.SETFD, @as(c_int, c.FD_CLOEXEC)) == 0;
}
pub fn set(fd: c.fd_t, level: i32, what: u32) void {
    const yes: c_int = 1;
    _ = c.setsockopt(fd, level, what, &yes, @sizeOf(c_int));
}
pub fn datagrams(port: u16, shared: bool) !c.fd_t {
    const fd = c.socket(c.AF.INET, c.SOCK.DGRAM, 0);
    if (fd < 0) return error.Network;
    errdefer _ = c.close(fd);
    if (!calm(fd)) return error.Network;
    set(fd, c.SOL.SOCKET, c.SO.BROADCAST);
    // Two of us on one computer both hear broadcasts.
    if (shared) for ([_]u32{ c.SO.REUSEADDR, c.SO.REUSEPORT }) |x| set(fd, c.SOL.SOCKET, x);
    const a = (Address{ .ip = @splat(0), .port = port }).raw();
    if (c.bind(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0) return error.PortTaken;
    return fd;
}
pub fn portOf(fd: c.fd_t) !u16 {
    var a: c.sockaddr.in = undefined;
    var len: c.socklen_t = @sizeOf(c.sockaddr.in);
    if (c.getsockname(fd, @ptrCast(&a), &len) != 0) return error.Network;
    return Address.from(&a).port;
}
pub fn post(fd: c.fd_t, to: Address, packet: []const u8) void {
    const a = to.raw();
    _ = c.sendto(fd, packet.ptr, packet.len, 0, @ptrCast(&a), @sizeOf(c.sockaddr.in));
}
/// To everybody on every network of this computer.
pub fn shout(fd: c.fd_t, port: u16, packet: []const u8) void {
    var first: ?*Interface = null;
    if (getifaddrs(&first) != 0) return;
    defer freeifaddrs(first);
    var next = first;
    while (next) |x| : (next = x.next) {
        // It is up and knows broadcasts, and has an address of the usual kind.
        if (x.flags & 3 != 3) continue;
        const a = x.address orelse continue;
        const b = x.broadcast orelse continue;
        if (a.family != c.AF.INET) continue;
        const raw: *align(1) const c.sockaddr.in = @ptrCast(b);
        const in = raw.*;
        post(fd, .{ .ip = @bitCast(in.addr), .port = port }, packet);
    }
}
