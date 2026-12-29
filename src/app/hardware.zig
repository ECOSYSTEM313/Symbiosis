//! What Core Audio says about the audio devices of this computer. Nothing is opened
//! here, and nobody is asked for permission.
const std = @import("std");
const stream_capacity = @import("../rack/signal.zig").inputs;
const Label = @import("../rack/label.zig");

const Address = extern struct { what: u32, scope: u32, element: u32 = 0 };
const Listener = *const fn (u32, u32, *const anyopaque, ?*anyopaque) callconv(.c) i32;
extern fn AudioObjectGetPropertyData(object: u32, address: *const Address, qualifier_size: u32, qualifier: ?*const anyopaque, size: *u32, data: *anyopaque) i32;
extern fn AudioObjectSetPropertyData(object: u32, address: *const Address, qualifier_size: u32, qualifier: ?*const anyopaque, size: u32, data: *const anyopaque) i32;
extern fn AudioObjectAddPropertyListener(object: u32, address: *const Address, run: Listener, context: ?*anyopaque) i32;
extern fn AudioObjectRemovePropertyListener(object: u32, address: *const Address, run: Listener, context: ?*anyopaque) i32;
extern fn CFStringGetCString(*anyopaque, [*]u8, isize, u32) u8;
extern fn CFRelease(*anyopaque) void;

/// The name by which a device is known when it comes back.
pub const Uid = struct {
    bytes: [160]u8 = @splat(0),
    len: usize = 0,
    /// One that does not fit would never be found again, so it is none.
    pub fn from(s: []const u8) Uid {
        var u = Uid{};
        if (s.len > u.bytes.len) return u;
        @memcpy(u.bytes[0..s.len], s);
        u.len = s.len;
        return u;
    }
    pub fn text(u: *const Uid) []const u8 {
        return u.bytes[0..u.len];
    }
    pub fn is(u: *const Uid, other: *const Uid) bool {
        return std.mem.eql(u8, u.text(), other.text());
    }
};
/// The rates that there are to choose from.
pub const rates = [_]u32{ 44100, 48000, 88200, 96000, 176400, 192000 };
pub const Device = struct {
    /// Its number, which is another one when it comes back.
    id: u32,
    uid: Uid = .{},
    name: Label = .{},
    ins: u32 = 0,
    outs: u32 = 0,
    transport: u32 = 0,
    /// Candidate line outputs, bit 0 = channel 1. No claim about DC
    /// coupling, voltage range or the interface's own patch bay.
    permitted: u64 = 0,
    rate: f64 = 0,
    /// Which of `rates` it can have, one bit each.
    can: u8 = 0,
    /// Frames that it asks for at once, and the fewest and the most of that.
    frames: u32 = 0,
    least: u32 = 0,
    most: u32 = 0,
    /// Frames between a buffer and the jacks on the back.
    late_in: u32 = 0,
    late_out: u32 = 0,

    fn physical(d: *const Device) bool {
        switch (d.transport) {
            code("usb "), code("thun"), code("1394"), code("pci ") => {},
            else => return false,
        }
        return d.id != 0 and d.uid.len > 0;
    }
    pub fn cvInput(d: *const Device) bool {
        return d.physical() and d.ins > 0 and d.ins <= 64;
    }
    fn external(d: *const Device) bool {
        return d.physical() and d.outs >= 3 and d.outs <= 64 and !playback(d.name.text());
    }

    pub fn cvCapable(d: *const Device) bool {
        if (!d.external()) return false;
        const valid = @as(u64, std.math.maxInt(u64)) >> @as(u6, @intCast(64 - d.outs));
        return d.permitted & valid & ~@as(u64, 3) != 0;
    }
};
pub const most = 32;

fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}
pub const global = code("glob");
pub const inward = code("inpt");
pub const outward = code("outp");
pub fn all(comptime T: type, object: u32, comptime what: *const [4]u8, scope: u32, to: []T) []T {
    var size: u32 = @intCast(to.len * @sizeOf(T));
    if (AudioObjectGetPropertyData(object, &.{ .what = code(what), .scope = scope }, 0, null, &size, @ptrCast(to.ptr)) != 0) return to[0..0];
    return to[0..@min(to.len, size / @sizeOf(T))];
}
pub fn one(comptime T: type, object: u32, comptime what: *const [4]u8, scope: u32) ?T {
    var value: [1]T = undefined;
    return if (all(T, object, what, scope, &value).len == 1) value[0] else null;
}
/// A text that a device says about itself.
pub fn says(object: u32, comptime what: *const [4]u8, buf: []u8) []const u8 {
    return textAt(object, .{ .what = code(what), .scope = global }, buf);
}
fn textAt(object: u32, address: Address, buf: []u8) []const u8 {
    var value: ?*anyopaque = null;
    var size: u32 = @sizeOf(@TypeOf(value));
    if (AudioObjectGetPropertyData(object, &address, 0, null, &size, @ptrCast(&value)) != 0 or size != @sizeOf(@TypeOf(value))) return "";
    const s = value orelse return "";
    defer CFRelease(s);
    if (CFStringGetCString(s, buf.ptr, @intCast(buf.len), 0x08000100) == 0) return "";
    return buf[0 .. std.mem.findScalar(u8, buf, 0) orelse 0];
}
/// How many channels a device has on one side.
pub fn channels(device: u32, scope: u32) u32 {
    var counts: [stream_capacity]u32 = undefined;
    var count: u32 = 0;
    for (layout(device, scope, &counts)) |n| count +|= n;
    return count;
}
fn layout(device: u32, scope: u32, counts: *[stream_capacity]u32) []const u32 {
    // A list of buffers, one for each stream: how many there are, and for each its
    // channels, its size and where it is.
    var words: [2 + 4 * stream_capacity]u32 align(8) = undefined;
    const got = all(u32, device, "slay", scope, &words);
    if (got.len < 2 or got[0] > (got.len - 2) / 4) return &.{};
    for (counts[0..got[0]], 0..) |*n, i| n.* = got[2 + 4 * i];
    return counts[0..got[0]];
}

fn playback(name: []const u8) bool {
    for ([_][]const u8{ "speaker", "headset", "phone", "display", "hdmi", "bluetooth", "airpods", "soundbar", "monitor" }) |word| {
        if (std.ascii.findIgnoreCase(name, word) != null) return true;
    }
    return false;
}
fn line(terminal: u32, stream: []const u8, channel: []const u8) bool {
    // A digital stream can have a name like "Analog 3". Require either
    // a line terminal, or an explicit analog label on an unknown terminal.
    if (terminal != code("line") and terminal != 0) return false;
    var analog = terminal == code("line");
    for ([_][]const u8{ stream, channel }) |name| {
        if (playback(name)) return false;
        for ([_][]const u8{ "digital", "spdif", "s/pdif", "adat", "aes", "madi", "optical", "dante", "avb", "loopback", "control room", "foldback" }) |word| {
            if (std.ascii.findIgnoreCase(name, word) != null) return false;
        }
        var words = std.mem.tokenizeAny(u8, name, " /_-.0123456789");
        while (words.next()) |word| {
            for ([_][]const u8{ "HP", "SPK", "Main", "Cue" }) |kind| {
                if (std.ascii.eqlIgnoreCase(word, kind)) return false;
            }
            for ([_][]const u8{ "line", "analog", "analogue", "CV" }) |kind| {
                if (std.ascii.eqlIgnoreCase(word, kind)) analog = true;
            }
        }
    }
    return analog;
}
// The ES-9 ships with a headphone mix on 3/4 and digital ports on
// 5–8. Its internal mixer can still be changed by the user.
fn possible(d: *const Device) u64 {
    for ([_][]const u8{ d.name.text(), d.uid.text() }) |name| {
        if (std.ascii.findIgnoreCase(name, "ES-9") != null) return 0xff00;
    }
    return ~@as(u64, 3);
}
fn lineOutputs(d: *const Device) u64 {
    if (one(u32, d.id, "livn", global) != 1) return 0;
    var ids: [64]u32 = undefined;
    var counts: [stream_capacity]u32 = undefined;
    const streams = all(u32, d.id, "stm#", outward, &ids);
    const sizes = layout(d.id, outward, &counts);
    if (streams.len != sizes.len) return 0;
    const stereo = one([2]u32, d.id, "dch2", outward) orelse [2]u32{ 1, 2 };
    var at: u32 = 0;
    var mask: u64 = 0;
    for (streams, sizes) |id, count| {
        // A hot swap can invalidate the stream list mid-query. Demand a
        // contiguous, consistent mapping to the host's interleaved buffer.
        if (count == 0 or count > d.outs - at or one(u32, id, "schn", global) != at + 1 or one(u32, id, "sdir", global) != 0) return 0;
        defer at += count;
        if (one(u32, id, "sact", global) != 1) continue;
        const terminal = one(u32, id, "term", global) orelse continue;
        var room: [512]u8 = undefined;
        const stream = says(id, "lnam", &room);
        for (at..at + count) |i| {
            const n: u32 = @intCast(i + 1);
            if (n <= 2 or n == stereo[0] or n == stereo[1]) continue;
            var buf: [512]u8 = undefined;
            const channel = textAt(d.id, .{ .what = code("lchn"), .scope = outward, .element = n }, &buf);
            if (line(terminal, stream, channel)) mask |= @as(u64, 1) << @intCast(i);
        }
    }
    return if (at == d.outs) mask & possible(d) else 0;
}
/// Frames between the converter and what a device says about its time.
pub fn way(device: u32, scope: u32) u32 {
    var streams: [stream_capacity]u32 = undefined;
    const found = all(u32, device, "stm#", scope, &streams);
    return (one(u32, device, "ltnc", scope) orelse 0) +| if (found.len > 0) one(u32, found[0], "ltnc", global) orelse 0 else 0;
}
/// The device that the user has chosen for all programs, or 0.
pub fn usual(scope: u32) u32 {
    return (if (scope == inward) one(u32, 1, "dIn ", global) else one(u32, 1, "dOut", global)) orelse 0;
}
/// Alert sounds have their own destination on macOS.
pub fn systemOutput() u32 {
    return one(u32, 1, "sOut", global) orelse 0;
}
pub fn look(id: u32) ?Device {
    var d = Device{ .id = id, .ins = channels(id, inward), .outs = channels(id, outward), .rate = one(f64, id, "nsrt", global) orelse 0 };
    // Some only stand for others that are not there.
    if (d.ins == 0 and d.outs == 0 or !(d.rate >= 1000 and d.rate <= 1e6)) return null;
    var buf: [512]u8 = undefined;
    d.uid = .from(says(id, "uid ", &buf));
    if (d.uid.len == 0) return null;
    d.name = .from(says(id, "lnam", &buf));
    d.transport = one(u32, id, "tran", global) orelse 0;
    if (d.external()) d.permitted = lineOutputs(&d);
    var ranges: [64][2]f64 = undefined;
    for (all([2]f64, id, "nsr#", global, &ranges)) |r| for (rates, 0..) |v, i| {
        const x: f64 = @floatFromInt(v);
        if (x >= r[0] and x <= r[1]) d.can |= @as(u8, 1) << @intCast(i);
    };
    d.frames = one(u32, id, "fsiz", global) orelse 0;
    if (one([2]f64, id, "fsz#", global)) |r| if (r[0] >= 1 and r[1] >= r[0] and r[1] < 1e6) {
        d.least = @intFromFloat(r[0]);
        d.most = @intFromFloat(r[1]);
    };
    d.late_in = way(id, inward) +| (one(u32, id, "saft", inward) orelse 0);
    d.late_out = way(id, outward) +| (one(u32, id, "saft", outward) orelse 0);
    return d;
}
/// All that are there and have a channel.
pub fn list(to: *[most]Device) usize {
    var ids: [128]u32 = undefined;
    var n: usize = 0;
    for (all(u32, 1, "dev#", global, &ids)) |id| {
        if (n == most) break;
        to[n] = look(id) orelse continue;
        n += 1;
    }
    return n;
}
/// The device takes a moment for that.
pub fn setRate(id: u32, rate: f64) bool {
    return AudioObjectSetPropertyData(id, &.{ .what = code("nsrt"), .scope = global }, 0, null, 8, &rate) == 0;
}
/// Only for this program. Others keep theirs.
pub fn setFrames(id: u32, frames: u32) bool {
    return AudioObjectSetPropertyData(id, &.{ .what = code("fsiz"), .scope = global }, 0, null, 4, &frames) == 0;
}
/// Counts how often the device did not get its sound in time, until `leave`.
pub fn heed(id: u32, count: *std.atomic.Value(u32)) void {
    _ = AudioObjectAddPropertyListener(id, &.{ .what = code("over"), .scope = global }, &missed, count);
}
pub fn leave(id: u32, count: *std.atomic.Value(u32)) void {
    _ = AudioObjectRemovePropertyListener(id, &.{ .what = code("over"), .scope = global }, &missed, count);
}
fn missed(_: u32, _: u32, _: *const anyopaque, context: ?*anyopaque) callconv(.c) i32 {
    const count: *std.atomic.Value(u32) = @ptrCast(@alignCast(context.?));
    _ = count.fetchAdd(1, .monotonic);
    return 0;
}

const Fault = std.atomic.Value(bool);
/// A change latches the CV output off until the main thread explicitly
/// rechecks the hardware. Listen before the final check, without resetting
/// the latch here. Save the IDs because a removed device loses its streams.
pub const Watch = struct {
    const Binding = struct { object: u32, address: Address };
    const any = Address{ .what = code("****"), .scope = code("****"), .element = 0xffffffff };
    bound: [3 + 64]Binding = undefined,
    n: usize = 0,

    fn bind(w: *Watch, object: u32, address: Address, fault: *Fault) bool {
        if (AudioObjectAddPropertyListener(object, &address, trip, fault) != 0) return false;
        w.bound[w.n] = .{ .object = object, .address = address };
        w.n += 1;
        return true;
    }
    pub fn watch(w: *Watch, id: u32, fault: *Fault) bool {
        if (w.n != 0 or id == 0) return false;
        var ok = false;
        defer if (!ok) w.unwatch(id, fault);
        if (!w.bind(1, .{ .what = code("dOut"), .scope = global }, fault) or
            !w.bind(1, .{ .what = code("sOut"), .scope = global }, fault) or
            !w.bind(id, any, fault)) return false;
        var streams: [64]u32 = undefined;
        const outputs = all(u32, id, "stm#", outward, &streams);
        if (outputs.len == 0) return false;
        for (outputs) |stream| if (!w.bind(stream, any, fault)) return false;
        ok = true;
        return true;
    }
    pub fn unwatch(w: *Watch, _: u32, fault: *Fault) void {
        while (w.n > 0) {
            w.n -= 1;
            const b = &w.bound[w.n];
            _ = AudioObjectRemovePropertyListener(b.object, &b.address, trip, fault);
        }
    }
};

fn trip(_: u32, n: u32, addresses: *const anyopaque, context: ?*anyopaque) callconv(.c) i32 {
    const fault: *Fault = @ptrCast(@alignCast(context.?));
    const changes: [*]const Address = @ptrCast(@alignCast(addresses));
    for (changes[0..n]) |a| switch (a.what) {
        // Default routes, disappearance, reconfiguration or a new identity.
        code("dOut"),
        code("sOut"),
        code("livn"),
        code("diff"),
        code("stpd"),
        code("tran"),
        code("uid "),
        // Layout, clock, stream assignment and terminal type.
        code("nsrt"),
        code("fsiz"),
        code("stm#"),
        code("slay"),
        code("dch2"),
        code("srnd"),
        code("csrc"),
        code("sact"),
        code("sdir"),
        code("term"),
        code("schn"),
        code("sfmt"),
        code("pft "),
        // A level or routing change can invalidate the voltage calibration.
        code("volm"),
        code("vold"),
        code("mute"),
        code("span"),
        code("ssrc"),
        code("ctrl"),
        code("jack"),
        code("lchn"),
        code("lnam"),
        code("****"),
        => {
            fault.store(true, .release);
            break;
        },
        else => {},
    };
    return 0;
}

test "the devices of this computer can be listed without opening one" {
    var room: [most]Device = undefined;
    for (room[0..list(&room)]) |*d| {
        try std.testing.expect(d.ins + d.outs > 0 and d.uid.len > 0 and d.rate >= 1000 and d.least <= d.most);
        // Asked again, it is the same.
        const again = look(d.id) orelse continue;
        try std.testing.expect(again.uid.is(&d.uid) and again.outs == d.outs);
    }
    try std.testing.expect(look(0) == null);
    try std.testing.expectEqual(0, Uid.from(&@as([161]u8, @splat('x'))).len);
}

test "CV hardware needs an external multichannel interface and a spare line output" {
    const expect = std.testing.expect;
    var d = Device{ .id = 20, .uid = .from("external"), .outs = 8, .permitted = 4 };
    for ([_]u32{ 0, code("blue"), code("blea"), code("hdmi"), code("dprt"), code("bltn"), code("grup"), code("virt"), code("airp"), code("eavb") }) |transport| {
        d.transport = transport;
        try expect(!d.cvCapable());
    }
    for ([_]u32{ code("1394"), code("thun"), code("pci "), code("usb ") }) |transport| {
        d.transport = transport;
        try expect(d.cvCapable());
    }
    for ([_][]const u8{ "USB Headphones", "loudspeakers", "Studio Display", "Bluetooth", "HDMI 8" }) |name| {
        d.name = .from(name);
        try expect(!d.cvCapable());
    }
    d.name = .from("Expert Sleepers ES-9");
    try expect(possible(&d) == 0xff00);
    d.name = .from("Modular");
    d.permitted = 3;
    try expect(!d.cvCapable());
    d.permitted = @as(u64, 1) << 63;
    for ([_]u32{ 0, 2, 63, 65 }) |n| {
        d.outs = n;
        try expect(!d.cvCapable());
    }
    d.outs = 64;
    try expect(d.cvCapable());
    d.uid = .{};
    try expect(!d.cvCapable());
}

test "CV hardware checks the terminal and both names even on mixed interfaces" {
    const expect = std.testing.expect;
    try expect(line(code("line"), "Out", "3"));
    try expect(line(0, "Analog 1-8", "3"));
    try expect(line(0, "Output", "Line Out 4"));
    try expect(!line(0, "", "3"));
    try expect(!line(0, "", "Online"));
    for ([_]u32{ code("spkr"), code("hdph"), code("spdf"), code("lfes"), code("hdmi"), code("dprt"), code("??!!") }) |t| {
        try expect(!line(t, "Line Out", "Analog"));
    }
    for ([_][]const u8{ "Headphones", "HP1", "Monitor L", "Main L", "Cue 2", "SPK 1", "ADAT 1", "Digital out", "S/PDIF", "Loopback" }) |name| {
        try expect(!line(code("line"), name, "Analog"));
        try expect(!line(code("line"), "Line output", name));
    }
}

test "CV hardware changes latch the fault across callbacks" {
    var fault = Fault.init(false);
    var w = Watch{};
    try std.testing.expect(!w.watch(0, &fault));
    w.unwatch(0, &fault);
    const over = Address{ .what = code("over"), .scope = global };
    _ = trip(1, 1, &over, &fault);
    try std.testing.expect(!fault.load(.acquire));
    for ([_]u32{ code("dOut"), code("sOut"), code("livn"), code("slay"), code("stm#"), code("sfmt"), code("term"), code("dch2"), code("volm"), code("nsrt") }) |which| {
        fault.store(false, .release);
        const changes = [_]Address{ over, .{ .what = which, .scope = outward } };
        _ = trip(2, 2, &changes, &fault);
        _ = trip(2, 1, &over, &fault);
        try std.testing.expect(fault.load(.acquire));
    }
}
