//! Bonjour, as far as it is needed to find a tablet. iOS lets no app shout into the
//! network without a permission that Apple has to grant, but it announces a service for
//! everybody. Only on systems of Apple. Elsewhere all of this does nothing.
const std = @import("std");
const builtin = @import("builtin");
const c = std.c;
const Network = @import("network.zig");
const darwin = builtin.os.tag.isDarwin();
const Ref = ?*anyopaque;
const Text = [*:0]const u8;
pub const kind = "_symbiosis._tcp";
/// Not beyond this computer.
const at_home: u32 = @bitCast(@as(i32, -1));

const api = struct {
    extern "c" fn DNSServiceRegister(*Ref, u32, u32, ?Text, Text, ?Text, ?Text, u16, u16, ?*const anyopaque, ?*const anyopaque, ?*anyopaque) i32;
    extern "c" fn DNSServiceBrowse(*Ref, u32, u32, Text, ?Text, *const fn (Ref, u32, u32, i32, Text, Text, Text, ?*anyopaque) callconv(.c) void, ?*anyopaque) i32;
    extern "c" fn DNSServiceResolve(*Ref, u32, u32, Text, Text, Text, *const fn (Ref, u32, u32, i32, Text, Text, u16, u16, ?[*]const u8, ?*anyopaque) callconv(.c) void, ?*anyopaque) i32;
    extern "c" fn DNSServiceGetAddrInfo(*Ref, u32, u32, u32, Text, *const fn (Ref, u32, u32, i32, Text, ?*const c.sockaddr, u32, ?*anyopaque) callconv(.c) void, ?*anyopaque) i32;
    extern "c" fn DNSServiceRefSockFD(Ref) c_int;
    extern "c" fn DNSServiceProcessResult(Ref) i32;
    extern "c" fn DNSServiceRefDeallocate(Ref) void;
};

/// The side of the tablet: says that it is here, and where.
pub const Sign = struct {
    ref: Ref = null,
    pub fn open(s: *Sign, name: []const u8, id: u64, port: u16, local: bool) void {
        if (!darwin) return;
        var text: [64:0]u8 = @splat(0);
        const cut = @import("wire.zig").Text.cut(name, 63);
        @memcpy(text[0..cut.len], cut);
        var buf: [32]u8 = undefined;
        const entry = std.fmt.bufPrint(buf[1..], "id={x:0>16}", .{id}) catch unreachable;
        buf[0] = @intCast(entry.len);
        if (api.DNSServiceRegister(&s.ref, 0, if (local) at_home else 0, &text, kind, null, null, std.mem.nativeToBig(u16, port), @intCast(1 + entry.len), &buf, null, null) != 0) s.ref = null;
    }
    pub fn close(s: *Sign) void {
        if (!darwin) return;
        if (s.ref) |r| api.DNSServiceRefDeallocate(r);
        s.ref = null;
    }
};

const Found = struct {
    name: [64:0]u8 = @splat(0),
    interface: u32 = 0,
    domain: [256:0]u8 = @splat(0),
    /// 0 until it is known who that is and where.
    id: u64 = 0,
    port: u16 = 0,
    ip: ?[4]u8 = null,
    /// It did not answer. The next look asks again.
    tries: u8 = 0,
};
/// The side of the computer that looks for tablets.
pub const Browser = struct {
    ref: Ref = null,
    all: [16]Found = undefined,
    count: usize = 0,

    pub fn open(b: *Browser, local: bool) void {
        if (!darwin) return;
        // The place of `b` must not change from here on.
        if (api.DNSServiceBrowse(&b.ref, 0, if (local) at_home else 0, kind, null, heard, b) != 0) b.ref = null;
    }
    pub fn close(b: *Browser) void {
        if (!darwin) return;
        if (b.ref) |r| api.DNSServiceRefDeallocate(r);
        b.ref = null;
    }
    pub fn socket(b: *const Browser) c.fd_t {
        if (!darwin) return -1;
        return if (b.ref) |r| api.DNSServiceRefSockFD(r) else -1;
    }
    /// Something has come from the service. This may wait for a moment.
    pub fn hear(b: *Browser, net: *Network, quit: *const std.atomic.Value(bool)) void {
        if (!darwin) return;
        if (api.DNSServiceProcessResult(b.ref) != 0) return b.close();
        for (b.all[0..b.count]) |*x| if (x.ip == null and x.tries < 3 and !quit.load(.acquire)) find(x, quit);
        b.tell(net);
    }
    /// Who is still there says nothing, so this has to be told again and again.
    pub fn tell(b: *const Browser, net: *Network) void {
        for (b.all[0..b.count]) |*x| {
            if (x.id == 0 or x.port == 0) continue;
            var p = Network.Peer{ .id = x.id, .data = .{ .ip = x.ip orelse continue, .port = 0 }, .control = x.port };
            p.call(std.mem.sliceTo(&x.name, 0));
            net.sight(p);
        }
    }
    fn heard(_: Ref, flags: u32, interface: u32, err: i32, name: Text, _: Text, domain: Text, context: ?*anyopaque) callconv(.c) void {
        if (err != 0) return;
        const b: *Browser = @ptrCast(@alignCast(context.?));
        const said = std.mem.span(name);
        if (said.len > 63) return;
        // The same one comes once for every network that it is in.
        const i = for (b.all[0..b.count], 0..) |*x, i| {
            if (x.interface == interface and std.mem.eql(u8, std.mem.sliceTo(&x.name, 0), said)) break i;
        } else b.count;
        if (flags & 2 == 0) {
            if (i == b.count) return;
            b.count -= 1;
            b.all[i] = b.all[b.count];
            return;
        }
        if (i == b.all.len) return;
        b.all[i] = .{ .interface = interface };
        @memcpy(b.all[i].name[0..said.len], said);
        const where = std.mem.span(domain);
        @memcpy(b.all[i].domain[0..@min(255, where.len)], where[0..@min(255, where.len)]);
        b.count = @max(b.count, i + 1);
    }
    const Answer = struct { found: *Found, host: [256:0]u8 = @splat(0), done: bool = false };
    fn find(x: *Found, quit: *const std.atomic.Value(bool)) void {
        x.tries += 1;
        var a = Answer{ .found = x };
        var ref: Ref = null;
        if (api.DNSServiceResolve(&ref, 0, x.interface, &x.name, kind, &x.domain, resolved, &a) != 0) return;
        wait(ref, &a, quit);
        if (!a.done or x.id == 0) return;
        a.done = false;
        // Only the older kind of address, as everywhere here.
        if (api.DNSServiceGetAddrInfo(&ref, 0, x.interface, 1, &a.host, addressed, &a) != 0) return;
        wait(ref, &a, quit);
    }
    fn wait(ref: Ref, a: *const Answer, quit: *const std.atomic.Value(bool)) void {
        defer api.DNSServiceRefDeallocate(ref);
        for (0..15) |_| {
            if (a.done or quit.load(.acquire)) return;
            var fd = [1]c.pollfd{.{ .fd = api.DNSServiceRefSockFD(ref), .events = c.POLL.IN, .revents = 0 }};
            if (c.poll(&fd, 1, 100) > 0 and api.DNSServiceProcessResult(ref) != 0) return;
        }
    }
    fn resolved(_: Ref, _: u32, _: u32, err: i32, _: Text, host: Text, port: u16, len: u16, text: ?[*]const u8, context: ?*anyopaque) callconv(.c) void {
        const a: *Answer = @ptrCast(@alignCast(context.?));
        const said = std.mem.span(host);
        if (err != 0 or said.len > 255) return;
        a.found.id = idIn((text orelse return)[0..len]) orelse return;
        a.found.port = std.mem.bigToNative(u16, port);
        @memcpy(a.host[0..said.len], said);
        a.done = true;
    }
    fn addressed(_: Ref, _: u32, _: u32, err: i32, _: Text, address: ?*const c.sockaddr, _: u32, context: ?*anyopaque) callconv(.c) void {
        const a: *Answer = @ptrCast(@alignCast(context.?));
        const x = address orelse return;
        if (err != 0 or x.family != c.AF.INET) return;
        const in: *align(1) const c.sockaddr.in = @ptrCast(x);
        a.found.ip = @bitCast(in.addr);
        a.done = true;
    }
};
/// Entries have their length in front.
pub fn idIn(text: []const u8) ?u64 {
    var left = text;
    while (left.len > 0 and left.len > left[0]) {
        const entry = left[1..][0..left[0]];
        if (std.mem.startsWith(u8, entry, "id=")) return std.fmt.parseInt(u64, entry[3..], 16) catch null;
        left = left[1 + entry.len ..];
    }
    return null;
}
