//! The controller end of Nearby uses nonblocking sockets on every platform.
//! Keep socket handles pointer-sized on Windows. The window owns Winsock.
const std = @import("std");
const builtin = @import("builtin");
const c = std.c;
const Network = @import("network.zig");
const synq = @import("synq");
const darwin = builtin.os.tag.isDarwin();
const win = builtin.os.tag == .windows;
pub const Socket = if (win) isize else c.fd_t;

extern fn tablet_bind(port: u16, backlog: c_int) Socket;
extern fn tablet_port(Socket) u16;
extern fn tablet_accept(Socket) Socket;
extern fn tablet_close(Socket) void;
extern fn tablet_recv(Socket, [*]u8, c_int) c_int;
extern fn tablet_send(Socket, [*]const u8, c_int) c_int;
extern fn tablet_shout(Socket, u16, [*]const u8, c_int) void;
extern fn tablet_random([*]u8, u32) c_int;

pub fn listen(port: u16, backlog: c_int) !Socket {
    if (win) {
        const fd = tablet_bind(port, backlog);
        if (fd < 0) return error.PortTaken;
        return fd;
    }
    const fd = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    if (fd < 0) return error.Network;
    errdefer close(fd);
    if (!Network.calm(fd)) return error.Network;
    const yes: c_int = 1;
    _ = c.setsockopt(fd, c.SOL.SOCKET, c.SO.REUSEADDR, &yes, @sizeOf(c_int));
    const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, port), .addr = 0 };
    if (c.bind(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0 or c.listen(fd, @intCast(backlog)) != 0) return error.PortTaken;
    return fd;
}

pub fn datagrams() !Socket {
    if (!win) return Network.datagrams(0, false);
    const fd = tablet_bind(0, 0);
    if (fd < 0) return error.Network;
    return fd;
}

pub fn portOf(fd: Socket) !u16 {
    if (!win) return Network.portOf(fd);
    const port = tablet_port(fd);
    if (port == 0) return error.Network;
    return port;
}

pub fn shout(fd: Socket, port: u16, packet: []const u8) void {
    if (win) return tablet_shout(fd, port, packet.ptr, @intCast(packet.len));
    synq.net.shout(fd, port, packet);
}

pub fn close(fd: Socket) void {
    if (win) return tablet_close(fd);
    _ = c.close(fd);
}

/// A transient failure leaves the listener open. All accepted sockets
/// are nonblocking before the caller reads a single byte.
pub fn accept(door: Socket) !?Socket {
    if (win) {
        const fd = tablet_accept(door);
        if (fd == -2) return error.Network;
        return if (fd < 0) null else fd;
    }
    const fd = c.accept(door, null, null);
    if (fd < 0) {
        if (Network.waits() or c.errno(@as(c_int, -1)) == .CONNABORTED) return null;
        return error.Network;
    }
    if (!Network.calm(fd)) {
        close(fd);
        return null;
    }
    Network.prompt(fd);
    const yes: c_int = 1;
    _ = c.setsockopt(fd, c.SOL.SOCKET, c.SO.KEEPALIVE, &yes, @sizeOf(c_int));
    for (if (darwin) [_][2]c_int{ .{ 0x10, 4 }, .{ 0x101, 2 }, .{ 0x102, 3 } } else [_][2]c_int{ .{ 4, 4 }, .{ 5, 2 }, .{ 6, 3 } }) |x| _ = c.setsockopt(fd, 6, @intCast(x[0]), &x[1], @sizeOf(c_int));
    return fd;
}

pub fn nonce(bytes: *[16]u8) !void {
    if (win) {
        if (tablet_random(bytes, bytes.len) == 0) return error.NoEntropy;
    } else Network.random(bytes);
}

/// Both operations return zero for a temporary stall. Hang up on EOF or
/// failure so a dead connection cannot retain a place or a held note.
pub fn read(fd: Socket, to: []u8) !usize {
    const n = if (win) tablet_recv(fd, to.ptr, @intCast(to.len)) else c.recv(fd, to.ptr, to.len, 0);
    if (n < 0 and (if (win) n == -1 else Network.waits())) return 0;
    if (n <= 0) return error.Disconnected;
    return @intCast(n);
}

pub fn write(fd: Socket, from: []const u8) !usize {
    const n = if (win) tablet_send(fd, from.ptr, @intCast(from.len)) else c.send(fd, from.ptr, from.len, if (darwin) 0 else c.MSG.NOSIGNAL);
    if (n < 0 and (if (win) n == -1 else Network.waits())) return 0;
    if (n <= 0) return error.Disconnected;
    return @intCast(n);
}
