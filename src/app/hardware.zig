//! What Core Audio says about the audio devices of this computer. Nothing is opened
//! here, and nobody is asked for permission.
const std = @import("std");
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
    const s = (one(?*anyopaque, object, what, global) orelse return "") orelse return "";
    defer CFRelease(s);
    if (CFStringGetCString(s, buf.ptr, @intCast(buf.len), 0x08000100) == 0) return "";
    return buf[0 .. std.mem.findScalar(u8, buf, 0) orelse 0];
}
/// How many channels a device has on one side.
pub fn channels(device: u32, scope: u32) u32 {
    // A list of buffers, one for each stream: how many there are, and for each its
    // channels, its size and where it is.
    var words: [2 + 4 * 64]u32 align(8) = undefined;
    const got = all(u32, device, "slay", scope, &words);
    var count: u32 = 0;
    if (got.len >= 2) for (0..@min(got[0], (got.len - 2) / 4)) |i| {
        count += got[2 + 4 * i];
    };
    return count;
}
/// Frames between the converter and what a device says about its time.
pub fn way(device: u32, scope: u32) u32 {
    var streams: [64]u32 = undefined;
    const found = all(u32, device, "stm#", scope, &streams);
    return (one(u32, device, "ltnc", scope) orelse 0) +| if (found.len > 0) one(u32, found[0], "ltnc", global) orelse 0 else 0;
}
/// The device that the user has chosen for all programs, or 0.
pub fn usual(scope: u32) u32 {
    return (if (scope == inward) one(u32, 1, "dIn ", global) else one(u32, 1, "dOut", global)) orelse 0;
}
pub fn look(id: u32) ?Device {
    var d = Device{ .id = id, .ins = channels(id, inward), .outs = channels(id, outward), .rate = one(f64, id, "nsrt", global) orelse 0 };
    // Some only stand for others that are not there.
    if (d.ins + d.outs == 0 or !(d.rate >= 1000 and d.rate <= 1e6)) return null;
    var buf: [512]u8 = undefined;
    d.uid = .from(says(id, "uid ", &buf));
    if (d.uid.len == 0) return null;
    d.name = .from(says(id, "lnam", &buf));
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
