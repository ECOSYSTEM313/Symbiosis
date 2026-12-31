//! Ethernet and Wi-Fi. A thread of its own waits for packets, because every
//! millisecond that one lies around makes the clocks disagree. It finds others by
//! broadcasts, which pass every switch. A controller is always called from here, and
//! only after somebody has chosen it: nobody can come in from outside. A controller
//! and a computer whose clock we follow have to know the same code as we do, see
//! seal.zig. There is no encryption, so this belongs on networks that one trusts.
const std = @import("std");
const builtin = @import("builtin");
const wire = @import("wire.zig");
const lan = @import("lan.zig");
const Clock = @import("clock.zig");
const Seal = @import("seal.zig");
const Network = @This();
const c = std.c;
const mac = builtin.os.tag.isDarwin();
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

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
    return @as(u64, @intCast(x.sec)) * second + @as(u64, @intCast(x.nsec));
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
/// Somebody whom we hear.
pub const Peer = struct {
    id: u64,
    name: [lan.longest_name]u8 = @splat(0),
    len: u8 = 0,
    data: Address,
    control: u16 = 0,
    leads: bool = false,
    seen: u64 = 0,
    /// It hangs on a USB cable of this computer.
    cable: bool = false,
    pub fn text(p: *const Peer) []const u8 {
        return p.name[0..p.len];
    }
    pub fn call(p: *Peer, name: []const u8) void {
        const x = wire.Text.cut(name, p.name.len);
        @memcpy(p.name[0..x.len], x);
        p.len = @intCast(x.len);
    }
};
pub const most_peers = 32;
pub const most_links = 4;
pub const most_followers = 16;
/// So many of the list may come from one address, and so many of those who follow. Else
/// one stranger could take every place.
pub const most_from_one = 4;
const gone = 6 * second;

/// Calls from the thread of the network. They must not wait and not call back.
pub const Hooks = struct {
    context: ?*anyopaque = null,
    /// A pulse of the song that we follow, by our clock, at the moment when it is due.
    pulse: *const fn (?*anyopaque, *const lan.Pulse) void = struct {
        fn f(_: ?*anyopaque, _: *const lan.Pulse) void {}
    }.f,
    /// Somebody follows us from now on and has to hear where the song is.
    recall: *const fn (?*anyopaque) void = nothing,
    /// Something waits in `take`.
    ring: *const fn (?*anyopaque) void = nothing,
    /// A way through a cable is wanted.
    seek: *const fn (?*anyopaque) void = nothing,
    fn nothing(_: ?*anyopaque) void {}
};
pub const Options = struct {
    name: []const u8 = "Symbiosis",
    /// Where to listen for others. Tests take any free port.
    port: u16 = lan.port,
    broadcast: bool = true,
    hooks: Hooks = .{},
};
/// What came from a controller that was called.
pub const Incoming = struct {
    id: u64,
    /// `refused`: it went, or we did, before the two knew that they have the same code.
    what: enum { opened, closed, refused, frame } = .frame,
    len: u8 = 0,
    bytes: [wire.most_frame]u8 = undefined,
    pub fn frame(x: *const Incoming) []const u8 {
        return x.bytes[0..x.len];
    }
};
const Link = struct {
    id: u64,
    /// Below 0 as long as nobody has found the way through a cable.
    fd: c.fd_t,
    open: bool = false,
    since: u64,
    seal: Seal,
    in: [1 + Seal.most_body]u8 = undefined,
    in_len: usize = 0,
    out: [1 + Seal.most_body]u8 = undefined,
    out_len: usize = 0,
    /// It could not be closed yet, because nobody had room to hear of it.
    broken: bool = false,
};
const Follower = struct { id: u64, to: Address, seen: u64 };
pub const Leader = struct { id: u64, code: Seal.Code };
pub const Status = struct {
    /// How many follow us, and whether our leader is there.
    followers: usize = 0,
    /// `wrong`: what comes from there does not fit the code that we have.
    leader: enum { none, seeking, locked, wrong } = .none,
    /// The quickest way to the leader and back, in microseconds.
    trip: u32 = 0,
};

id: u64,
hooks: Hooks,
name: [lan.longest_name]u8 = @splat(0),
name_len: usize = 0,
broadcast: bool,
/// Another place to announce ourselves, for networks that pass no broadcasts on.
extra: ?Address = null,
beacon: c.fd_t = -1,
data: c.fd_t = -1,
data_port: u16 = 0,
pipe: [2]c.fd_t = .{ -1, -1 },
thread: ?std.Thread = null,
quit: std.atomic.Value(bool) = .init(false),
/// Holds everything below. The audio thread never comes here.
mutex: c.pthread_mutex_t = .{},
peers: [most_peers]Peer = undefined,
peer_count: usize = 0,
links: [most_links]?Link = @splat(null),
arrived: [64]Incoming = undefined,
arrived_from: usize = 0,
arrived_count: usize = 0,
announced: u64 = 0,
// Leading.
leads: bool = false,
/// Marks what we say as the leader.
mine: Seal.Key = undefined,
followers: [most_followers]Follower = undefined,
follower_count: usize = 0,
past: [lan.repeat]lan.Pulse = undefined,
past_count: usize = 0,
/// The number of the next pulse.
number: u32 = 0,
// Following.
leader: ?u64 = null,
/// What the leader and we mark our packets with.
theirs: Seal.Key = undefined,
/// When we asked last, and which question was answered last. An old answer that
/// somebody says again is not taken.
asked: u64 = 0,
answered: u64 = 0,
wrong: bool = false,
clock: Clock = .{},
pinged: u64 = 0,
heard: u64 = 0,
expects: ?u32 = null,
lost: bool = false,
rolls: bool = false,
due: [64]lan.Pulse = undefined,
due_count: usize = 0,

pub fn open(alloc: std.mem.Allocator, how: Options) !*Network {
    const n = try alloc.create(Network);
    errdefer alloc.destroy(n);
    var id: u64 = 0;
    random(std.mem.asBytes(&id));
    n.* = .{ .id = id, .hooks = how.hooks, .broadcast = how.broadcast };
    n.name_len = @min(how.name.len, n.name.len);
    // Never half of a letter.
    while (n.name_len > 0 and n.name_len < how.name.len and how.name[n.name_len] & 0xc0 == 0x80) n.name_len -= 1;
    @memcpy(n.name[0..n.name_len], how.name[0..n.name_len]);
    errdefer n.shut();
    if (c.pipe(&n.pipe) != 0) return error.Network;
    for (n.pipe) |fd| if (!calm(fd)) return error.Network;
    n.beacon = try datagrams(how.port, true);
    n.data = try datagrams(0, false);
    n.data_port = try portOf(n.data);
    n.thread = try std.Thread.spawn(.{}, run, .{n});
    return n;
}
pub fn close(n: *Network, alloc: std.mem.Allocator) void {
    n.quit.store(true, .release);
    n.wake();
    n.thread.?.join();
    var buf: [lan.most]u8 = undefined;
    n.announce(lan.write(&buf, .{ .bye = n.id }));
    n.shut();
    alloc.destroy(n);
}
fn shut(n: *Network) void {
    for (&n.links) |*l| if (l.*) |x| {
        if (x.fd >= 0) _ = c.close(x.fd);
        l.* = null;
    };
    for ([_]c.fd_t{ n.beacon, n.data, n.pipe[0], n.pipe[1] }) |fd| if (fd >= 0) {
        _ = c.close(fd);
    };
}
/// Any thread: the thread of the network looks around at once.
fn wake(n: *Network) void {
    _ = c.write(n.pipe[1], "x", 1);
}
fn hold(n: *Network) void {
    _ = c.pthread_mutex_lock(&n.mutex);
}
fn release(n: *Network) void {
    _ = c.pthread_mutex_unlock(&n.mutex);
}
/// It never waits, and no other program inherits it.
pub fn calm(fd: c.fd_t) bool {
    const nonblock: c_int = @bitCast(c.O{ .NONBLOCK = true });
    const was = c.fcntl(fd, c.F.GETFL, @as(c_int, 0));
    return was >= 0 and c.fcntl(fd, c.F.SETFL, was | nonblock) == 0 and c.fcntl(fd, c.F.SETFD, @as(c_int, c.FD_CLOEXEC)) == 0;
}
fn set(fd: c.fd_t, level: i32, what: u32) void {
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
/// Looks for what hangs on a cable, and for those who cannot shout. It has a thread of
/// its own and tells with `sight` and `adopt`.
pub fn sight(n: *Network, p: Peer) void {
    n.hold();
    defer n.release();
    if (p.id == n.id) return;
    const to = n.spot(p.id, p.data.ip, p.cable, most_peers) orelse return;
    to.* = p;
    to.seen = now();
}
/// A cable was pulled.
pub fn lose(n: *Network, id: u64) void {
    n.hold();
    if (n.peer(id)) |p| p.seen = 0;
    n.release();
    n.wake();
}
/// Whether somebody wants to talk through this cable, and nobody has a way yet.
pub fn wanted(n: *Network, id: u64) bool {
    n.hold();
    defer n.release();
    const l = n.link(id) orelse return false;
    return l.fd < 0 and !l.broken;
}
/// The way through a cable, or null if there is none. The network owns it from now on.
pub fn adopt(n: *Network, id: u64, fd: ?c.fd_t) void {
    n.hold();
    const l = n.link(id);
    if (l != null and l.?.fd < 0 and fd != null and calm(fd.?)) {
        prompt(fd.?);
        l.?.fd = fd.?;
    } else {
        if (fd) |x| _ = c.close(x);
        if (l) |x| if (x.fd < 0) {
            x.broken = true;
        };
    }
    n.release();
    n.wake();
}
pub fn portOf(fd: c.fd_t) !u16 {
    var a: c.sockaddr.in = undefined;
    var len: c.socklen_t = @sizeOf(c.sockaddr.in);
    if (c.getsockname(fd, @ptrCast(&a), &len) != 0) return error.Network;
    return Address.from(&a).port;
}

// ---- What the main thread asks for.

/// Everybody who is there now.
pub fn list(n: *Network, to: *[most_peers]Peer) []const Peer {
    n.hold();
    defer n.release();
    @memcpy(to[0..n.peer_count], n.peers[0..n.peer_count]);
    return to[0..n.peer_count];
}
pub fn status(n: *Network) Status {
    n.hold();
    defer n.release();
    return .{
        .followers = n.follower_count,
        .leader = if (n.leader == null) .none else if (n.wrong) .wrong else if (n.clock.ready() and now() -| n.heard < 2 * second) .locked else .seeking,
        .trip = @intCast(@min(n.clock.trip / 1000, std.math.maxInt(u32))),
    };
}
/// With a code, the clock of our song goes to whoever knows it. Null ends it.
pub fn lead(n: *Network, code: ?Seal.Code) void {
    n.hold();
    n.leads = code != null;
    if (code) |x| n.mine = Seal.clockKey(x, n.id);
    n.announced = 0;
    if (code == null) n.follower_count = 0;
    n.release();
    n.wake();
}
pub fn follow(n: *Network, who: ?Leader) void {
    n.hold();
    n.leader = if (who) |x| x.id else null;
    if (who) |x| n.theirs = Seal.clockKey(x.code, x.id);
    n.forget();
    n.release();
    n.wake();
}
fn forget(n: *Network) void {
    n.clock = .{};
    n.pinged = 0;
    n.asked = 0;
    n.answered = 0;
    n.wrong = false;
    n.heard = 0;
    n.expects = null;
    n.lost = false;
    n.rolls = false;
    n.due_count = 0;
}
pub fn also(n: *Network, where: ?Address) void {
    n.hold();
    n.extra = where;
    n.announced = 0;
    n.release();
    n.wake();
}
/// What nobody can guess.
pub fn random(to: []u8) void {
    if (mac) arc4random_buf(to.ptr, to.len) else _ = c.getrandom(to.ptr, to.len, 0);
}
/// Calls a controller with the code that it shows. `take` tells when it is there.
pub fn call(n: *Network, id: u64, code: Seal.Code) !void {
    n.hold();
    defer n.release();
    for (&n.links) |*l| if (l.*) |x| if (x.id == id) return;
    const p = n.peer(id) orelse return error.NotThere;
    if (p.control == 0) return error.NoController;
    const place = for (&n.links) |*l| {
        if (l.* == null) break l;
    } else return error.TooManyControllers;
    var nonce: [16]u8 = undefined;
    random(&nonce);
    const seal = Seal.init(.computer, code, nonce);
    if (p.cable) {
        place.* = .{ .id = id, .fd = -1, .since = now(), .seal = seal };
        n.hooks.seek(n.hooks.context);
        return;
    }
    const fd = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    if (fd < 0) return error.Network;
    errdefer _ = c.close(fd);
    if (!calm(fd)) return error.Network;
    prompt(fd);
    const a = (Address{ .ip = p.data.ip, .port = p.control }).raw();
    if (c.connect(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0 and c.errno(@as(c_int, -1)) != .INPROGRESS) return error.NotThere;
    place.* = .{ .id = id, .fd = fd, .since = now(), .seal = seal };
    n.wake();
}
/// Small messages leave at once, and a cable that is gone raises no signal.
pub fn prompt(fd: c.fd_t) void {
    set(fd, 6, 1);
    if (mac) set(fd, c.SOL.SOCKET, c.SO.NOSIGPIPE);
}
pub fn hangUp(n: *Network, id: u64) void {
    n.hold();
    defer n.release();
    for (&n.links) |*l| if (l.*) |x| if (x.id == id) {
        if (x.fd >= 0) _ = c.close(x.fd);
        l.* = null;
    };
    n.wake();
}
/// Whether a frame to this controller would leave now.
pub fn ready(n: *Network, id: u64) bool {
    n.hold();
    defer n.release();
    const l = n.link(id) orelse return false;
    return l.seal.sealed() and l.out_len == 0;
}
/// False if it is gone or still busy. A frame goes out whole or not at all.
pub fn send(n: *Network, id: u64, frame: []const u8) bool {
    n.hold();
    defer n.release();
    const l = n.link(id) orelse return false;
    if (!l.seal.sealed() or l.out_len != 0 or frame.len == 0 or frame.len > wire.most_frame) return false;
    const body = l.seal.put(frame, l.out[1..]);
    l.out[0] = @intCast(body.len);
    l.out_len = 1 + body.len;
    push(l);
    if (l.out_len != 0) n.wake();
    return true;
}
fn push(l: *Link) void {
    const flags: u32 = if (mac) 0 else c.MSG.NOSIGNAL;
    const k = c.send(l.fd, &l.out, l.out_len, flags);
    if (k < 0) {
        // The other side of the thread sees that it is broken, and says so.
        if (!waits()) l.broken = true;
        return;
    }
    const done: usize = @intCast(k);
    std.mem.copyForwards(u8, l.out[0 .. l.out_len - done], l.out[done..l.out_len]);
    l.out_len -= done;
}
pub fn waits() bool {
    return switch (c.errno(@as(c_int, -1))) {
        .AGAIN, .INTR, .NOBUFS => true,
        else => false,
    };
}
pub fn take(n: *Network) ?Incoming {
    n.hold();
    defer n.release();
    if (n.arrived_count == 0) return null;
    const x = n.arrived[n.arrived_from];
    n.arrived_from = (n.arrived_from + 1) % n.arrived.len;
    n.arrived_count -= 1;
    return x;
}
/// The thread that writes the MIDI clock: a pulse of our song, by our clock.
pub fn tell(n: *Network, p: lan.Pulse) void {
    n.hold();
    defer n.release();
    if (!n.leads) return;
    if (n.past_count == n.past.len) {
        std.mem.copyForwards(lan.Pulse, n.past[0 .. n.past.len - 1], n.past[1..]);
        n.past_count -= 1;
    }
    n.past[n.past_count] = p;
    n.past_count += 1;
    n.number +%= 1;
    var bytes: [lan.repeat * lan.Pulse.size]u8 = undefined;
    for (n.past[0..n.past_count], 0..) |*x, i| x.write(bytes[i * lan.Pulse.size ..][0..lan.Pulse.size]);
    var buf: [lan.most + Seal.mark]u8 = undefined;
    const said = lan.write(buf[0..lan.most], .{ .pulses = .{ .id = n.id, .first = n.number -% @as(u32, @intCast(n.past_count)), .bytes = bytes[0 .. n.past_count * lan.Pulse.size] } });
    const packet = Seal.sign(&n.mine, &buf, said.len);
    for (n.followers[0..n.follower_count]) |*f| n.post(f.to, packet);
}

// ---- The thread.

fn run(n: *Network) void {
    while (!n.quit.load(.acquire)) {
        var fds: [3 + most_links]c.pollfd = undefined;
        fds[0..3].* = .{ .{ .fd = n.pipe[0], .events = c.POLL.IN, .revents = 0 }, .{ .fd = n.beacon, .events = c.POLL.IN, .revents = 0 }, .{ .fd = n.data, .events = c.POLL.IN, .revents = 0 } };
        n.hold();
        const wait = n.pause(now());
        const full = n.arrived_count > n.arrived.len - most_links - 4;
        for (&n.links, fds[3..]) |*l, *p| p.* = if (l.*) |*x| .{
            .fd = x.fd,
            // While nobody takes what has come, the controller has to wait.
            .events = (if (x.open and !full) @as(i16, c.POLL.IN) else 0) | (if (!x.open or x.out_len > 0) @as(i16, c.POLL.OUT) else 0),
            .revents = 0,
        } else .{ .fd = -1, .events = 0, .revents = 0 };
        n.release();
        _ = c.poll(&fds, fds.len, if (full) @min(wait, 10) else wait);
        var junk: [64]u8 = undefined;
        while (c.read(n.pipe[0], &junk, junk.len) > 0) {}
        n.hold();
        const before = n.arrived_count;
        for ([_]c.fd_t{ n.beacon, n.data }) |fd| n.hear(fd);
        for (&n.links, fds[3..]) |*l, *p| if (l.*) |*x| if (x.fd == p.fd) n.serve(l, p.revents);
        n.tick(now());
        const rings = n.arrived_count > before;
        n.release();
        if (rings) n.hooks.ring(n.hooks.context);
    }
}
/// Until something has to happen by itself, in milliseconds.
fn pause(n: *const Network, at: u64) c_int {
    var next = n.announced + second;
    if (n.leader != null) next = @min(next, n.pinged + n.rate());
    for (n.due[0..n.due_count]) |*p| next = @min(next, p.time);
    return @intCast(@min(1000, (next -| at + ms - 1) / ms));
}
/// Many questions at first, so that the song can begin soon.
fn rate(n: *const Network) u64 {
    return if (n.clock.ready()) 125 * ms else 25 * ms;
}
fn tick(n: *Network, at: u64) void {
    var buf: [lan.most]u8 = undefined;
    if (at -| n.announced >= second) {
        n.announced = at;
        n.announce(lan.write(&buf, .{ .announce = .{ .id = n.id, .leads = n.leads, .data = n.data_port, .control = 0, .name = n.name[0..n.name_len] } }));
    }
    var i: usize = 0;
    while (i < n.peer_count) if (at -| n.peers[i].seen > gone) {
        n.peer_count -= 1;
        n.peers[i] = n.peers[n.peer_count];
    } else {
        i += 1;
    };
    i = 0;
    while (i < n.follower_count) if (at -| n.followers[i].seen > 3 * second) {
        n.follower_count -= 1;
        n.followers[i] = n.followers[n.follower_count];
    } else {
        i += 1;
    };
    for (&n.links) |*l| if (l.*) |*x| {
        // A cable that was pulled says nothing. But controllers announce themselves.
        if (x.broken or n.peer(x.id) == null or !x.seal.sealed() and at -| x.since > 5 * second) n.end(l);
    };
    if (n.leader) |id| if (n.peer(id)) |p| if (at -| n.pinged >= n.rate()) {
        n.pinged = at;
        // Our own time comes last, right before it leaves.
        var signed: [lan.most + Seal.mark]u8 = undefined;
        n.asked = now();
        const said = lan.write(signed[0..lan.most], .{ .ping = .{ .id = n.id, .follow = true, .lost = n.lost, .t0 = n.asked } });
        n.post(p.data, Seal.sign(&n.theirs, &signed, said.len));
        n.lost = false;
    };
    n.play(now());
}
fn announce(n: *Network, packet: []const u8) void {
    if (n.extra) |to| n.post(to, packet);
    if (n.broadcast) shout(n.data, lan.port, packet);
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
        const to = (Address{ .ip = @bitCast(in.addr), .port = port }).raw();
        _ = c.sendto(fd, packet.ptr, packet.len, 0, @ptrCast(&to), @sizeOf(c.sockaddr.in));
    }
}
fn post(n: *Network, to: Address, packet: []const u8) void {
    const a = to.raw();
    _ = c.sendto(n.data, packet.ptr, packet.len, 0, @ptrCast(&a), @sizeOf(c.sockaddr.in));
}
fn peer(n: *Network, id: u64) ?*Peer {
    for (n.peers[0..n.peer_count]) |*p| if (p.id == id) return p;
    return null;
}
fn link(n: *Network, id: u64) ?*Link {
    for (&n.links) |*l| if (l.*) |*x| if (x.id == id) return x;
    return null;
}
/// Whether this comes from the one that we follow. Anybody can write its number into a
/// packet, so it also has to come from where the leader is.
fn fromLeader(n: *Network, id: u64, from: Address) bool {
    if (n.leader != id) return false;
    const p = n.peer(id) orelse return false;
    return p.data.at(from.ip);
}
/// Where somebody is written down who says where it is, or null if it may not be. Who
/// is known stays at its address unless the news comes from there: else a stranger could
/// take the number of a controller, and its link with it. Who has really moved is found
/// again once the old place has timed out. Of the new ones only `most` may share an
/// address. Nobody is ever put out for somebody else.
fn spot(n: *Network, id: u64, ip: [4]u8, cable: bool, most: usize) ?*Peer {
    if (n.peer(id)) |p| return if (p.cable == cable and p.data.at(ip)) p else null;
    if (n.peer_count == n.peers.len) return null;
    var same: usize = 0;
    for (n.peers[0..n.peer_count]) |*p| same += @intFromBool(p.data.at(ip));
    if (same >= most) return null;
    n.peer_count += 1;
    return &n.peers[n.peer_count - 1];
}
fn hear(n: *Network, fd: c.fd_t) void {
    // Somebody who shouts does not keep the rest waiting.
    for (0..64) |_| {
        var buf: [1500]u8 = undefined;
        var a: c.sockaddr.in = undefined;
        var len: c.socklen_t = @sizeOf(c.sockaddr.in);
        const k = c.recvfrom(fd, &buf, buf.len, 0, @ptrCast(&a), &len);
        if (k < 0) return;
        const bytes = buf[0..@intCast(k)];
        const p = lan.read(bytes) orelse continue;
        const from = Address.from(&a);
        n.handle(&(n.admit(p, bytes, from) orelse continue), from, now());
    }
}
/// What of a packet may count, by its mark. The clock of a leader and its pulses
/// only with the code, and somebody follows us only with ours.
fn admit(n: *Network, x: lan.Packet, bytes: []const u8, from: Address) ?lan.Packet {
    var p = x;
    switch (p) {
        .ping => |*a| if (!n.leads or !Seal.signed(&n.mine, bytes)) {
            a.follow = false;
        },
        .pong => |a| {
            if (!n.fromLeader(a.id, from)) return null;
            if (!Seal.signed(&n.theirs, bytes)) {
                // Whoever does not lead has nothing to mark it with.
                if (a.leads) n.wrong = true;
                return null;
            }
            if (a.t0 <= n.answered or a.t0 > n.asked) return null;
            n.answered = a.t0;
            n.wrong = false;
        },
        .pulses => |a| if (!n.fromLeader(a.id, from) or !Seal.signed(&n.theirs, bytes)) return null,
        .announce, .bye => {},
    }
    return p;
}
pub fn handle(n: *Network, x: *const lan.Packet, from: Address, at: u64) void {
    switch (x.*) {
        .announce => |a| {
            if (a.id == n.id or a.data == 0) return;
            const p = n.spot(a.id, from.ip, false, most_from_one) orelse return;
            p.* = .{ .id = a.id, .data = .{ .ip = from.ip, .port = a.data }, .control = a.control, .leads = a.leads, .seen = at };
            if (!std.unicode.utf8ValidateSlice(a.name)) return;
            p.call(a.name);
        },
        .ping => |a| {
            if (a.id == n.id) return;
            var buf: [lan.most + Seal.mark]u8 = undefined;
            const said = lan.write(buf[0..lan.most], .{ .pong = .{ .id = n.id, .leads = n.leads, .t0 = a.t0, .t1 = at, .t2 = now() } });
            n.post(from, if (n.leads) Seal.sign(&n.mine, &buf, said.len) else said);
            if (!a.follow or !n.leads) return;
            // A follower is its number at its address. So a stranger who takes the number
            // gets pulses of its own, and not those of somebody else.
            var same: usize = 0;
            for (n.followers[0..n.follower_count]) |*f| if (f.to.at(from.ip)) {
                same += 1;
                if (f.id != a.id) continue;
                f.* = .{ .id = a.id, .to = from, .seen = at };
                if (a.lost) n.hooks.recall(n.hooks.context);
                return;
            };
            if (n.follower_count == n.followers.len or same >= most_from_one) return;
            n.followers[n.follower_count] = .{ .id = a.id, .to = from, .seen = at };
            n.follower_count += 1;
            n.hooks.recall(n.hooks.context);
        },
        .pong => |a| {
            if (!n.fromLeader(a.id, from)) return;
            n.clock.add(a.t0, a.t1, a.t2, at);
            // Whoever leads no longer cannot be followed.
            if (a.leads) n.heard = at;
        },
        .pulses => |a| if (n.fromLeader(a.id, from)) n.pulses(a.first, a.bytes, at),
        // Nobody says goodbye for somebody else, and what hangs on a cable says none.
        .bye => |id| for (n.peers[0..n.peer_count], 0..) |*p, i| if (p.id == id and !p.cable and p.data.at(from.ip)) {
            n.peer_count -= 1;
            n.peers[i] = n.peers[n.peer_count];
            break;
        },
    }
}
/// The song of the leader. Most of a packet has been here before.
fn pulses(n: *Network, first: u32, bytes: []const u8, at: u64) void {
    if (!n.clock.ready()) return;
    const count: u32 = @intCast(bytes.len / lan.Pulse.size);
    if (count == 0) return;
    // Who has just come begins with the newest.
    const expects = n.expects orelse first +% (count - 1);
    const ahead: i32 = @bitCast(first -% expects);
    // Then ticks are missing for good, and nobody can count any more.
    if (ahead > 0) {
        n.lost = true;
        n.rolls = false;
    }
    if (ahead < -1000) {
        // The leader counts anew.
        n.expects = null;
        return;
    }
    for (0..count) |i| {
        const number = first +% @as(u32, @intCast(i));
        if (@as(i32, @bitCast(number -% expects)) < 0) continue;
        n.expects = number +% 1;
        var p = lan.Pulse.read(bytes[i * lan.Pulse.size ..][0..lan.Pulse.size]) orelse continue;
        p.time = n.clock.ours(p.time);
        // Nothing sensible lies that far away.
        if (p.time > at + 2 * second or p.time + 2 * second < at) continue;
        if (n.due_count == n.due.len) n.play(std.math.maxInt(u64));
        n.due[n.due_count] = p;
        n.due_count += 1;
    }
    if (n.lost) n.pinged = 0;
}
/// Hands over what is due, in the order in which it was sent.
fn play(n: *Network, at: u64) void {
    var i: usize = 0;
    while (i < n.due_count and n.due[i].time <= at) : (i += 1) if (n.news(&n.due[i])) n.hooks.pulse(n.hooks.context, &n.due[i]);
    std.mem.copyForwards(lan.Pulse, n.due[0 .. n.due_count - i], n.due[i..n.due_count]);
    n.due_count -= i;
}
/// Those who play already are not told again where the song is.
fn news(n: *Network, p: *const lan.Pulse) bool {
    if (p.late and n.rolls) return false;
    switch (p.status) {
        0xfa, 0xfb => n.rolls = true,
        0xfc => {
            defer n.rolls = false;
            return n.rolls;
        },
        else => {},
    }
    return true;
}
fn arrive(n: *Network, x: Incoming) bool {
    if (n.arrived_count == n.arrived.len) return false;
    n.arrived[(n.arrived_from + n.arrived_count) % n.arrived.len] = x;
    n.arrived_count += 1;
    return true;
}
fn end(n: *Network, l: *?Link) void {
    l.*.?.broken = true;
    // We have shown that we know the code, and nothing that fits has come back.
    if (!n.arrive(.{ .id = l.*.?.id, .what = if (l.*.?.seal.phase == .proving) .refused else .closed })) return;
    if (l.*.?.fd >= 0) _ = c.close(l.*.?.fd);
    l.* = null;
}
fn serve(n: *Network, l: *?Link, events: i16) void {
    const x = &l.*.?;
    if (events == 0 or x.broken) return;
    if (!x.open) {
        var err: c_int = 0;
        var len: c.socklen_t = @sizeOf(c_int);
        if (c.getsockopt(x.fd, c.SOL.SOCKET, c.SO.ERROR, &err, &len) != 0 or err != 0) return n.end(l);
        if (events & c.POLL.OUT == 0) return;
        x.open = true;
        return;
    }
    if (x.out_len > 0 and events & c.POLL.OUT != 0) push(x);
    if (events & (c.POLL.IN | c.POLL.HUP | c.POLL.ERR) == 0) return;
    while (n.arrived_count < n.arrived.len - most_links) {
        const need = if (x.in_len == 0) 1 else 1 + @as(usize, x.in[0]);
        if (x.in_len < need) {
            const k = c.recv(x.fd, x.in[x.in_len..].ptr, need - x.in_len, 0);
            if (k == 0 or k < 0 and !waits()) return n.end(l);
            if (k < 0) return;
            x.in_len += @intCast(k);
            // Such a length does not exist, so this is something else.
            if (x.in[0] == 0 or x.in[0] > Seal.most_body) return n.end(l);
            continue;
        }
        var answer: [Seal.most_body]u8 = undefined;
        const heard = x.seal.hear(x.in[1..][0..x.in[0]], &answer);
        x.in_len = 0;
        switch (heard) {
            .frame => |frame| {
                var got = Incoming{ .id = x.id, .len = @intCast(frame.len) };
                @memcpy(got.bytes[0..got.len], frame);
                _ = n.arrive(got);
            },
            .answer => |a| {
                if (x.out_len != 0) return n.end(l);
                x.out[0] = @intCast(a.len);
                @memcpy(x.out[1..][0..a.len], a);
                x.out_len = 1 + a.len;
                push(x);
            },
            .done => _ = n.arrive(.{ .id = x.id, .what = .opened }),
            .stranger => return n.end(l),
        }
    }
}
