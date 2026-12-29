//! A controller on the network or on a USB cable: it says that it is here, and plays up
//! to four computers that call it. No thread. Whoever draws it calls `poll` with every
//! picture and `flush` after every touch.
const std = @import("std");
const builtin = @import("builtin");
const c = std.c;
const wire = @import("wire.zig");
const lan = @import("lan.zig");
const Device = @import("device.zig");
const Network = @import("network.zig");
const Bonjour = @import("bonjour.zig");
const Station = @This();
const darwin = builtin.os.tag.isDarwin();
const second = std.time.ns_per_s;
pub const most = 4;

pub const Options = struct {
    name: []const u8 = "Tablet",
    /// The same on every day, so that computers know it again.
    id: u64,
    /// A cable leads to this port. If somebody else has it, any other one will do for
    /// the network.
    port: u16 = lan.port,
    broadcast: bool = !darwin,
    bonjour: bool = darwin,
    local: bool = false,
    wants: wire.Wants = .{},
};
pub const Link = struct {
    fd: c.fd_t,
    since: u64,
    device: Device,
    in: [1 + wire.most_frame]u8 = undefined,
    in_len: usize = 0,
    out: [1 + wire.most_frame]u8 = undefined,
    out_len: usize = 0,
};

how: Options,
name: wire.Text = .{},
door: c.fd_t = -1,
port: u16 = 0,
/// Only for shouting.
air: c.fd_t = -1,
air_port: u16 = 0,
sign: Bonjour.Sign = .{},
links: [most]?Link = @splat(null),
announced: u64 = 0,

pub fn open(how: Options) !Station {
    var s = Station{ .how = how, .name = .from(how.name) };
    s.how.name = "";
    errdefer s.close();
    try s.unlock();
    if (how.broadcast) {
        s.air = try Network.datagrams(0, false);
        s.air_port = try Network.portOf(s.air);
    }
    return s;
}
pub fn close(s: *Station) void {
    for (&s.links) |*l| if (l.* != null) hangUp(l);
    if (s.air >= 0) {
        var buf: [lan.most]u8 = undefined;
        Network.shout(s.air, lan.write(&buf, .{ .bye = s.how.id }));
        _ = c.close(s.air);
        s.air = -1;
    }
    s.lock();
}
fn lock(s: *Station) void {
    s.sign.close();
    if (s.door >= 0) _ = c.close(s.door);
    s.door = -1;
}
fn unlock(s: *Station) !void {
    s.lock();
    s.door = listen(s.how.port) catch try listen(0);
    s.port = try Network.portOf(s.door);
    if (s.how.bonjour) s.sign.open(s.name.text(), s.how.id, s.port, s.how.local);
}
fn listen(port: u16) !c.fd_t {
    const fd = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    if (fd < 0) return error.Network;
    errdefer _ = c.close(fd);
    if (!Network.calm(fd)) return error.Network;
    const yes: c_int = 1;
    _ = c.setsockopt(fd, c.SOL.SOCKET, c.SO.REUSEADDR, &yes, @sizeOf(c_int));
    const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, port), .addr = 0 };
    if (c.bind(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0 or c.listen(fd, most) != 0) return error.PortTaken;
    return fd;
}
fn hangUp(l: *?Link) void {
    _ = c.close(l.*.?.fd);
    l.* = null;
}

/// Everything that has to happen now. Never waits.
pub fn poll(s: *Station, now: u64) void {
    s.accept(now);
    for (&s.links) |*l| if (l.* != null) s.hear(l, now);
    s.flush();
    if (s.air >= 0 and now -| s.announced >= second) {
        s.announced = now;
        var buf: [lan.most]u8 = undefined;
        Network.shout(s.air, lan.write(&buf, .{ .announce = .{ .id = s.how.id, .leads = false, .data = s.air_port, .control = s.port, .name = s.name.text() } }));
    }
}
fn accept(s: *Station, now: u64) void {
    while (true) {
        const fd = c.accept(s.door, null, null);
        if (fd < 0) {
            if (Network.waits() or c.errno(@as(c_int, -1)) == .CONNABORTED) return;
            // The system closes the door of an app that has slept for long.
            if (now -| s.announced >= second) {
                s.announced = now;
                s.unlock() catch {};
            }
            return;
        }
        const place = for (&s.links) |*l| {
            if (l.* == null) break l;
        } else {
            _ = c.close(fd);
            continue;
        };
        if (!Network.calm(fd)) {
            _ = c.close(fd);
            continue;
        }
        Network.prompt(fd);
        watch(fd);
        place.* = .{ .fd = fd, .since = now, .device = .{ .name = s.name } };
        place.*.?.device.begin(s.how.wants);
    }
}
/// A computer that vanished without a word is noticed after about ten seconds.
fn watch(fd: c.fd_t) void {
    const yes: c_int = 1;
    _ = c.setsockopt(fd, c.SOL.SOCKET, c.SO.KEEPALIVE, &yes, @sizeOf(c_int));
    const tcp = 6;
    for (if (darwin) [_][2]c_int{ .{ 0x10, 4 }, .{ 0x101, 2 }, .{ 0x102, 3 } } else [_][2]c_int{ .{ 4, 4 }, .{ 5, 2 }, .{ 6, 3 } }) |x| _ = c.setsockopt(fd, tcp, @intCast(x[0]), &x[1], @sizeOf(c_int));
}
fn hear(_: *Station, l: *?Link, now: u64) void {
    const x = &l.*.?;
    // Somebody who does not know our language has no business here.
    if (!x.device.ready() and now -| x.since > 5 * second) return hangUp(l);
    // A full picture of the song has about 60 frames.
    for (0..256) |_| {
        const need = if (x.in_len == 0) 1 else 1 + @as(usize, x.in[0]);
        if (x.in_len < need) {
            const k = c.recv(x.fd, x.in[x.in_len..].ptr, need - x.in_len, 0);
            if (k == 0 or k < 0 and !Network.waits()) return hangUp(l);
            if (k < 0) return;
            x.in_len += @intCast(k);
            if (x.in[0] == 0 or x.in[0] > wire.most_frame) return hangUp(l);
            continue;
        }
        x.device.receive(x.in[1..][0..x.in[0]]);
        x.in_len = 0;
    }
}
/// What was touched leaves now.
pub fn flush(s: *Station) void {
    for (&s.links) |*l| if (l.*) |*x| while (true) {
        if (x.out_len == 0) {
            const frame = x.device.next(x.out[1..]) orelse break;
            x.out[0] = @intCast(frame.len);
            x.out_len = 1 + frame.len;
        }
        const k = c.send(x.fd, &x.out, x.out_len, if (darwin) 0 else c.MSG.NOSIGNAL);
        // `hear` finds out if it is gone.
        if (k <= 0) break;
        const done: usize = @intCast(k);
        std.mem.copyForwards(u8, x.out[0 .. x.out_len - done], x.out[done..x.out_len]);
        x.out_len -= done;
        if (x.out_len > 0) break;
    };
}
/// The controller for one computer, if it is there and has said yes.
pub fn device(s: *Station, i: usize) ?*Device {
    const x = if (s.links[i]) |*x| x else return null;
    return if (x.device.ready()) &x.device else null;
}
