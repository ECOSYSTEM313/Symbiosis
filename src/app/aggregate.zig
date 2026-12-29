//! A process-private Core Audio input device. Only the main thread calls HAL.
//! The order in 'grup' determines the channel numbering. No changes to default
//! devices, rates, or interfaces managed by Audio MIDI Setup are made here.
//! See AudioHardware.h, AudioAggregateDevice / AudioSubDevice, and
//! https://support.apple.com/en-us/102171 for the clocking rules.
const std = @import("std");
const mac = @import("builtin").os.tag == .macos;
const Hardware = @import("hardware.zig");
const Device = Hardware.Device;
const Uid = Hardware.Uid;
const Label = @import("../rack/label.zig");
const capacity = @import("../rack/signal.zig").inputs;
const Aggregate = @This();
pub const max_members = 8;
const prefix = "com.deastrobooking.symbiosis.inputs.";

id: u32 = 0,
uid: Uid = .{},
external: bool = false,
owned: bool = false,

fn code(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}

pub fn privateUid(uid: *const Uid) bool {
    return uid.len <= uid.bytes.len and std.mem.startsWith(u8, uid.text(), prefix);
}

pub fn accepts(d: *const Device) bool {
    return d.id != 0 and d.ins > 0 and d.transport != code("grup") and
        d.uid.len > 0 and d.uid.len <= d.uid.bytes.len and !privateUid(&d.uid) and
        std.mem.findScalar(u8, d.uid.text(), 0) == null and std.unicode.utf8ValidateSlice(d.uid.text());
}

pub fn validate(devices: []const Device) !u32 {
    if (devices.len < 2 or devices.len > max_members) return error.InvalidCount;
    var width: u32 = 0;
    for (devices, 0..) |*d, i| {
        if (!accepts(d)) return error.InvalidMember;
        for (devices[0..i]) |*other| {
            if (d.id == other.id or d.uid.is(&other.uid)) return error.DuplicateMember;
        }
        if (!(d.rate >= 8000 and d.rate <= 384000) or d.rate != devices[0].rate) return error.RateMismatch;
        if (d.ins > capacity - width) return error.TooManyChannels;
        width += d.ins;
    }
    return width;
}

const Ref = *anyopaque;
extern fn CFRelease(r: Ref) void;
extern fn CFStringCreateWithBytes(alloc: ?Ref, bytes: [*]const u8, n: isize, encoding: u32, external: u8) ?Ref;
extern fn CFStringGetCString(Ref, [*]u8, isize, u32) u8;
extern fn CFNumberCreate(alloc: ?Ref, kind: isize, value: *const anyopaque) ?Ref;
extern fn CFDictionaryCreateMutable(alloc: ?Ref, most: isize, keys: *const anyopaque, values: *const anyopaque) ?Ref;
extern fn CFDictionarySetValue(d: Ref, key: Ref, value: Ref) void;
extern const kCFTypeDictionaryKeyCallBacks: anyopaque;
extern const kCFTypeDictionaryValueCallBacks: anyopaque;
extern const kCFTypeArrayCallBacks: anyopaque;
extern fn CFArrayCreateMutable(alloc: ?Ref, most: isize, callbacks: *const anyopaque) ?Ref;
extern fn CFArrayAppendValue(list: Ref, value: Ref) void;
extern fn CFArrayGetCount(list: Ref) isize;
extern fn CFArrayGetValueAtIndex(list: Ref, index: isize) ?Ref;
extern fn AudioHardwareCreateAggregateDevice(description: Ref, id: *u32) i32;
extern fn AudioHardwareDestroyAggregateDevice(id: u32) i32;
const Address = extern struct { what: u32, scope: u32 = Hardware.global, element: u32 = 0 };
extern fn AudioObjectGetPropertyData(object: u32, address: *const Address, qualifier_size: u32, qualifier: ?*const anyopaque, size: *u32, data: *anyopaque) i32;
extern "c" fn arc4random_buf(*anyopaque, usize) void;

const utf8 = 0x08000100;
fn string(s: []const u8) !Ref {
    return CFStringCreateWithBytes(null, s.ptr, @intCast(s.len), utf8, 0) orelse error.OutOfMemory;
}
fn dict() !Ref {
    return CFDictionaryCreateMutable(null, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks) orelse error.OutOfMemory;
}
fn put(d: Ref, key: []const u8, value: Ref) !void {
    const k = try string(key);
    defer CFRelease(k);
    CFDictionarySetValue(d, k, value);
}
fn text(d: Ref, key: []const u8, value: []const u8) !void {
    const s = try string(value);
    defer CFRelease(s);
    try put(d, key, s);
}
fn flag(d: Ref, key: []const u8, value: bool) !void {
    const n: i32 = @intFromBool(value);
    const v = CFNumberCreate(null, 3, &n) orelse return error.OutOfMemory; // kCFNumberSInt32Type
    defer CFRelease(v);
    try put(d, key, v);
}

fn description(devices: []const Device, uid: *const Uid, external: bool) !Ref {
    const d = try dict();
    errdefer CFRelease(d);
    try text(d, "uid", uid.text());
    try text(d, "name", "Symbiosis Inputs");
    try flag(d, "private", true);
    try text(d, "master", devices[0].uid.text());
    const list = CFArrayCreateMutable(null, 0, &kCFTypeArrayCallBacks) orelse return error.OutOfMemory;
    defer CFRelease(list);
    for (devices, 0..) |*member, i| {
        const sub = try dict();
        defer CFRelease(sub);
        try text(sub, "uid", member.uid.text());
        try flag(sub, "drift", i != 0 and !external);
        CFArrayAppendValue(list, sub);
    }
    try put(d, "subdevices", list);
    return d;
}

fn live(d: *const Device) bool {
    var buf: [256]u8 = undefined;
    return Hardware.one(u32, d.id, "livn", Hardware.global) == 1 and
        std.mem.eql(u8, d.uid.text(), Hardware.says(d.id, "uid ", &buf)) and
        Hardware.one(f64, d.id, "nsrt", Hardware.global) == d.rate and
        Hardware.channels(d.id, Hardware.inward) == d.ins;
}

pub fn create(devices: []const Device) !Aggregate {
    return createWithClock(devices, false);
}

/// Use external only when the studio shares a real hardware clock. The
/// aggregate may take several run loop turns to publish its members.
pub fn createWithClock(devices: []const Device, external: bool) !Aggregate {
    if (!mac) return error.UnsupportedPlatform;
    _ = try validate(devices);
    for (devices) |*d| if (!live(d)) return error.DeviceChanged;
    var random: [16]u8 = undefined;
    arc4random_buf(&random, random.len);
    const uid = Uid.from(prefix ++ std.fmt.bytesToHex(random, .lower));
    const config = try description(devices, &uid, external);
    defer CFRelease(config);
    var id: u32 = 0;
    if (AudioHardwareCreateAggregateDevice(config, &id) != 0 or id == 0) return error.AggregateUnavailable;
    return .{ .id = id, .uid = uid, .owned = true, .external = external };
}

fn ours(a: *const Aggregate) bool {
    var buf: [256]u8 = undefined;
    return mac and a.owned and a.id != 0 and privateUid(&a.uid) and
        Hardware.one(u32, a.id, "clas", Hardware.global) == code("aagg") and
        std.mem.eql(u8, a.uid.text(), Hardware.says(a.id, "uid ", &buf));
}

/// The HAL can recycle device IDs across disconnects and service restarts.
/// Never attempt to remove a different aggregate that inherited the ID.
pub fn destroy(a: *Aggregate) void {
    if (mac and a.ours()) _ = AudioHardwareDestroyAggregateDevice(a.id);
    a.* = .{};
}

fn equalString(value: ?Ref, expected: []const u8) bool {
    var buf: [256]u8 = undefined;
    if (CFStringGetCString(value orelse return false, &buf, buf.len, utf8) == 0) return false;
    return std.mem.eql(u8, expected, buf[0 .. std.mem.findScalar(u8, &buf, 0) orelse return false]);
}

/// Read-only draft source. No AudioObjectID or ownership handle travels with a
/// Mac layout. A missing clock is normal for a fully disconnected studio.
pub const Existing = struct {
    name: Label = .{},
    uid: Uid = .{},
    members: [max_members]Uid = @splat(.{}),
    count: usize = 0,
    primary: ?usize = null,
};

fn layout(list: Ref, uid: Uid, name: Label, primary: []const u8) ?Existing {
    const n = CFArrayGetCount(list);
    if (n < 2 or n > max_members or uid.len == 0 or privateUid(&uid)) return null;
    var result = Existing{ .uid = uid, .name = name, .count = @intCast(n) };
    if (result.name.len == 0) result.name = .from("Mac Aggregate");
    for (result.members[0..result.count], 0..) |*member, i| {
        const value = CFArrayGetValueAtIndex(list, @intCast(i)) orelse return null;
        var buf: [161]u8 = undefined;
        if (CFStringGetCString(value, &buf, buf.len, utf8) == 0) return null;
        const s = buf[0 .. std.mem.findScalar(u8, &buf, 0) orelse return null];
        member.* = .from(s);
        if (member.len == 0 or privateUid(member) or uid.is(member)) return null;
        for (result.members[0..i]) |*prev| if (prev.is(member)) return null;
        if (std.mem.eql(u8, s, primary)) result.primary = i;
    }
    return result;
}

/// Use HAL's full UID list directly. Hardware.list appropriately skips
/// devices with no live streams, including unplugged studio layouts.
pub fn existing(out: []Existing) usize {
    if (!mac or out.len == 0) return 0;
    var ids: [512]u32 = undefined;
    var buf: [512]u8 = undefined;
    var n: usize = 0;
    for (Hardware.all(u32, 1, "dev#", Hardware.global, &ids)) |id| {
        if (Hardware.one(u32, id, "clas", Hardware.global) != code("aagg")) continue;
        const uid = Uid.from(Hardware.says(id, "uid ", &buf));
        if (privateUid(&uid)) continue;
        const list = (Hardware.one(?Ref, id, "grup", Hardware.global) orelse null) orelse continue;
        defer CFRelease(list);
        const name = Label.from(Hardware.says(id, "lnam", &buf));
        const primary = Hardware.says(id, "amst", &buf);
        out[n] = layout(list, uid, name, primary) orelse continue;
        n += 1;
        if (n == out.len) break;
    }
    return n;
}

fn order(list: Ref, active: []const u32, devices: []const Device) bool {
    if (active.len != devices.len or CFArrayGetCount(list) != devices.len) return false;
    for (devices, active, 0..) |*d, id, i| {
        if (d.id != id or !equalString(CFArrayGetValueAtIndex(list, @intCast(i)), d.uid.text())) return false;
    }
    return true;
}

/// 'agrp' lists physical devices. The drift switches instead belong to the
/// AudioSubDevice objects owned by the aggregate. Match those by UID.
fn clocked(a: *const Aggregate, devices: []const Device) bool {
    var buf: [256]u8 = undefined;
    if (!std.mem.eql(u8, devices[0].uid.text(), Hardware.says(a.id, "amst", &buf))) return false;
    const class = code("asub");
    var subs: [max_members + 1]u32 = undefined;
    var size: u32 = @sizeOf(@TypeOf(subs));
    if (AudioObjectGetPropertyData(a.id, &.{ .what = code("ownd") }, 4, &class, &size, &subs) != 0 or size != devices.len * 4) return false;
    var seen: [max_members]bool = @splat(false);
    for (subs[0..devices.len]) |id| {
        const uid = Hardware.says(id, "uid ", &buf);
        const i = for (devices, 0..) |*d, i| {
            if (std.mem.eql(u8, d.uid.text(), uid)) break i;
        } else return false;
        if (seen[i] or Hardware.one(u32, id, "drft", Hardware.global) != @as(u32, @intFromBool(i != 0 and !a.external))) return false;
        seen[i] = true;
    }
    return true;
}

/// Pass the original, ordered device descriptions. Recheck before opening the
/// stream and while running, so the loss of a member cannot renumber a take.
pub fn ready(a: *const Aggregate, devices: []const Device) bool {
    if (!mac or !a.ours()) return false;
    const width = validate(devices) catch return false;
    if (!live(&.{ .id = a.id, .uid = a.uid, .ins = width, .rate = devices[0].rate })) return false;
    const list = (Hardware.one(?Ref, a.id, "grup", Hardware.global) orelse return false) orelse return false;
    defer CFRelease(list);
    var active: [max_members + 1]u32 = undefined;
    if (!order(list, Hardware.all(u32, a.id, "agrp", Hardware.global, &active), devices)) return false;
    for (devices) |*d| if (!live(d)) return false;
    return a.clocked(devices);
}

const example = [_]Device{
    .{ .id = 8, .uid = .from("Focusrite-α"), .ins = 18, .rate = 48000 },
    .{ .id = 91, .uid = .from("Model24-2"), .ins = 24, .rate = 48000 },
    .{ .id = 19, .uid = .from("WING#1"), .ins = 48, .rate = 48000 },
};

test "aggregate input checks prevent partial, nested and duplicate device merges" {
    const t = std.testing;
    var devices = example;
    try t.expectEqual(90, try validate(&devices));
    try t.expectError(error.InvalidCount, validate(devices[0..1]));
    try t.expectError(error.InvalidCount, validate(&@as([max_members + 1]Device, @splat(devices[0]))));
    devices[2].ins = 256 - 42;
    try t.expectEqual(256, try validate(&devices));
    devices[2].ins = std.math.maxInt(u32);
    try t.expectError(error.TooManyChannels, validate(&devices));
    devices[2].ins = 0;
    try t.expectError(error.InvalidMember, validate(&devices));
    devices[2] = example[2];
    devices[1].rate = 44100;
    try t.expectError(error.RateMismatch, validate(&devices));
    devices[1].rate = std.math.nan(f64);
    try t.expectError(error.RateMismatch, validate(&devices));
    devices[1] = example[1];
    devices[1].id = devices[0].id;
    try t.expectError(error.DuplicateMember, validate(&devices));
    devices[1].id = example[1].id;
    devices[1].uid = devices[0].uid;
    try t.expectError(error.DuplicateMember, validate(&devices));
    for ([_][]const u8{ "", "xyz\x00abc", "\xff", prefix ++ "private" }) |bad| {
        devices[1].uid = .from(bad);
        try t.expectError(error.InvalidMember, validate(&devices));
    }
    devices[1] = example[1];
    devices[1].transport = code("grup");
    try t.expectError(error.InvalidMember, validate(&devices));
    var borrowed: Aggregate = .{ .id = 9, .uid = .from(prefix ++ "borrowed") };
    try t.expect(!borrowed.ready(&example));
    borrowed.destroy();
    try t.expectEqual(0, borrowed.id);
}

test "aggregate description stays private, preserves order and honours the external clock switch" {
    if (!mac) return error.SkipZigTest;
    const cf = struct {
        extern fn CFDictionaryGetValue(d: Ref, key: Ref) ?Ref;
        extern fn CFNumberGetValue(n: Ref, kind: isize, dst: *i32) u8;
        fn get(d: Ref, key: []const u8) !Ref {
            const k = try string(key);
            defer CFRelease(k);
            return CFDictionaryGetValue(d, k) orelse error.MissingKey;
        }
        fn check(d: Ref, key: []const u8, expected: bool) !void {
            var n: i32 = -1;
            try std.testing.expect(CFNumberGetValue(try get(d, key), 3, &n) != 0);
            try std.testing.expectEqual(@as(i32, @intFromBool(expected)), n);
        }
    };
    const expect = std.testing.expect;
    const uid = Uid.from(prefix ++ "test");
    for ([_]bool{ false, true }) |external| {
        const d = try description(&example, &uid, external);
        defer CFRelease(d);
        try cf.check(d, "private", true);
        try expect(equalString(try cf.get(d, "uid"), uid.text()));
        try expect(equalString(try cf.get(d, "master"), example[0].uid.text()));
        const members = try cf.get(d, "subdevices");
        try expect(CFArrayGetCount(members) == example.len);
        const list = CFArrayCreateMutable(null, 0, &kCFTypeArrayCallBacks) orelse return error.OutOfMemory;
        defer CFRelease(list);
        for (&example, 0..) |*member, i| {
            const sub = CFArrayGetValueAtIndex(members, @intCast(i)) orelse return error.NoMember;
            const sub_uid = try cf.get(sub, "uid");
            try expect(equalString(sub_uid, member.uid.text()));
            try cf.check(sub, "drift", !external and i > 0);
            CFArrayAppendValue(list, sub_uid);
        }
        try expect(order(list, &.{ 8, 91, 19 }, &example));
        try expect(!order(list, &.{ 8, 19, 91 }, &example));
        try expect(!order(list, &.{ 8, 19 }, &example));
        var changed = example;
        changed[0].uid = .from("Focusrite-α v2");
        try expect(!order(list, &.{ 8, 91, 19 }, &changed));
    }
}

test "existing aggregate import uses every configured source even when none are active" {
    if (!mac) return error.SkipZigTest;
    const t = std.testing;
    const list = CFArrayCreateMutable(null, 0, &kCFTypeArrayCallBacks) orelse return error.OutOfMemory;
    defer CFRelease(list);
    const uid = Uid.from("Mac-USB");
    for (example[0..], 0..) |member, i| {
        const s = try string(member.uid.text());
        defer CFRelease(s);
        CFArrayAppendValue(list, s);
        if (i == 0) try t.expect(layout(list, uid, .{}, "") == null);
    }
    const draft = layout(list, uid, .from("Mac live room"), "") orelse return error.NoLayout;
    try t.expectEqualStrings("Mac live room", draft.name.text());
    try t.expect(draft.uid.is(&uid));
    try t.expectEqual(example.len, draft.count);
    try t.expect(draft.primary == null);
    for (draft.members[0..draft.count], 0..) |*member, i| try t.expect(member.is(&example[i].uid));
    const with_clock = layout(list, uid, .{}, example[2].uid.text()) orelse return error.NoLayout;
    try t.expectEqual(@as(?usize, 2), with_clock.primary);
    try t.expect(layout(list, .from(prefix ++ "private"), .{}, "") == null);
    try t.expect(layout(list, example[0].uid, .{}, "") == null);
    CFArrayAppendValue(list, CFArrayGetValueAtIndex(list, 0).?);
    try t.expect(layout(list, uid, .{}, "") == null);
}
