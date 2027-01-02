//! A controller on the network or on a USB cable: it says that it is here, and plays up
//! to four computers that call it. No thread. Whoever draws it calls `poll` with every
//! picture and `flush` after every touch.
const std = @import("std");
const builtin = @import("builtin");
const io = @import("station_io.zig");
const wire = @import("wire.zig");
const lan = @import("lan.zig");
const Device = @import("device.zig");
const Bonjour = @import("bonjour.zig");
const Seal = @import("seal.zig");
const Station = @This();
const darwin = builtin.os.tag.isDarwin();
const second = std.time.ns_per_s;
pub const most = 4;

pub const Options = struct {
    name: []const u8 = "Tablet",
    /// What a computer has to know before it is listened to. Somebody reads it here
    /// and types it there.
    code: Seal.Code,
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
    fd: io.Socket,
    since: u64,
    device: Device,
    seal: Seal,
    in: [1 + Seal.most_body]u8 = undefined,
    in_len: usize = 0,
    out: [1 + Seal.most_body]u8 = undefined,
    out_len: usize = 0,
};

how: Options,
name: wire.Text = .{},
door: io.Socket = -1,
port: u16 = 0,
/// Only for shouting.
air: io.Socket = -1,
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
        s.air = try io.datagrams();
        s.air_port = try io.portOf(s.air);
    }
    return s;
}
pub fn close(s: *Station) void {
    for (&s.links) |*l| if (l.* != null) hangUp(l);
    if (s.air >= 0) {
        var buf: [lan.most]u8 = undefined;
        io.shout(s.air, lan.port, lan.write(&buf, .{ .bye = s.how.id }));
        io.close(s.air);
        s.air = -1;
    }
    s.lock();
}
fn lock(s: *Station) void {
    s.sign.close();
    if (s.door >= 0) io.close(s.door);
    s.door = -1;
}
fn unlock(s: *Station) !void {
    s.lock();
    s.door = io.listen(s.how.port, most) catch try io.listen(0, most);
    s.port = try io.portOf(s.door);
    if (s.how.bonjour) s.sign.open(s.name.text(), s.how.id, s.port, s.how.local);
}
fn hangUp(l: *?Link) void {
    io.close(l.*.?.fd);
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
        io.shout(s.air, lan.port, lan.write(&buf, .{ .announce = .{ .id = s.how.id, .leads = false, .data = s.air_port, .control = s.port, .name = s.name.text() } }));
    }
}
fn accept(s: *Station, now: u64) void {
    // Bound connection churn per UI frame.
    for (0..most * 2) |_| {
        const fd = (io.accept(s.door) catch {
            if (now -| s.announced >= second) {
                s.announced = now;
                s.unlock() catch {};
            }
            return;
        }) orelse return;
        const place = for (&s.links) |*l| {
            if (l.* == null) break l;
        } else s.spare() orelse {
            io.close(fd);
            continue;
        };
        var nonce: [16]u8 = undefined;
        io.nonce(&nonce) catch {
            io.close(fd);
            return;
        };
        place.* = .{ .fd = fd, .since = now, .device = .{ .name = s.name }, .seal = .init(.controller, s.how.code, nonce) };
        const x = &place.*.?;
        x.device.begin(s.how.wants);
        say(x, x.seal.greet(x.out[1..]));
    }
}
/// When every place is taken, the one that has waited longest for its welcome gives way.
/// So somebody who only knocks cannot keep a computer out. A computer that was welcomed
/// stays.
fn spare(s: *Station) ?*?Link {
    var oldest: ?*?Link = null;
    for (&s.links) |*l| if (!l.*.?.device.ready() and (oldest == null or l.*.?.since < oldest.?.*.?.since)) {
        oldest = l;
    };
    if (oldest) |l| hangUp(l);
    return oldest;
}
fn hear(_: *Station, l: *?Link, now: u64) void {
    const x = &l.*.?;
    // Somebody who does not know our language has no business here.
    if (!x.device.ready() and now -| x.since > 5 * second) return hangUp(l);
    // A full picture of the song has about 60 frames.
    for (0..256) |_| {
        const need = if (x.in_len == 0) 1 else 1 + @as(usize, x.in[0]);
        if (x.in_len < need) {
            const k = io.read(x.fd, x.in[x.in_len..need]) catch return hangUp(l);
            if (k == 0) return;
            x.in_len += k;
            if (x.in[0] == 0 or x.in[0] > Seal.most_body) return hangUp(l);
            continue;
        }
        var answer: [Seal.most_body]u8 = undefined;
        const heard = x.seal.hear(x.in[1..][0..x.in[0]], &answer);
        x.in_len = 0;
        switch (heard) {
            .frame => |frame| x.device.receive(frame),
            .answer => |a| {
                if (x.out_len != 0) return hangUp(l);
                @memcpy(x.out[1..][0..a.len], a);
                say(x, x.out[1..][0..a.len]);
            },
            .done => {},
            .stranger => return hangUp(l),
        }
    }
}
/// Puts the length in front of what already lies behind it, and lets it leave.
fn say(x: *Link, body: []const u8) void {
    x.out[0] = @intCast(body.len);
    x.out_len = 1 + body.len;
}
/// What was touched leaves now.
pub fn flush(s: *Station) void {
    for (&s.links) |*l| if (l.*) |*x| while (true) {
        if (x.out_len == 0) {
            if (!x.seal.sealed()) break;
            var buf: [wire.most_frame]u8 = undefined;
            say(x, x.seal.put(x.device.next(&buf) orelse break, x.out[1..]));
        }
        const done = io.write(x.fd, x.out[0..x.out_len]) catch {
            hangUp(l);
            break;
        };
        if (done == 0) break;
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
