//! Passive discovery on the UI thread. Each observer follows one input.
//! Keep possible fragments visible as CCs until the device demonstrates
//! a compound message. A solitary CC 6, 38 or 99 can be a mixer fader.
const std = @import("std");
const Remote = @import("remote.zig");
const Midi = @import("midi.zig");
const Call = Remote.Call;
const Observe = @This();

pub const capacity = 512;
entries: [capacity]Item = undefined,
len: usize = 0,
overflow: bool = false,
channels: [16]Channel = @splat(.{}),

pub const Item = struct {
    channel: u4,
    kind: Remote.Kind,
    number: u14,
    value: u14,
    low: u14,
    high: u14,
    count: u32,
    repeats: u8 = 0,
    pulses: u8 = 0,

    /// Like Map.grow, prefer full resolution for MSB-only parameters.
    pub fn top(x: Item) u14 {
        if (x.kind.numbered() and (x.high == 0 or x.high & 127 != 0)) {
            for ([_]u14{ 127, 255, 1023, 4095 }) |limit| if (x.high <= limit) return limit;
        }
        return if (x.kind.wide()) 16383 else 127;
    }

    /// Only infer endless encoders after repeated small, consistent steps.
    /// The three conventions supported by Remote.Link use 1/127, 1/65 or 63/65.
    pub fn relative(x: Item) bool {
        if (x.kind != .control or x.repeats < 2 or x.low == 127) return false;
        return switch (x.pulses) {
            1, 2, 4, 8, 1 | 8, 1 | 4, 2 | 4 => true,
            else => false,
        };
    }

    fn add(x: *Item, value: u14) void {
        if (x.count != 0 and x.value == value) x.repeats +|= 1;
        x.pulses |= switch (value) {
            1...3 => @as(u8, 1),
            61...63 => 2,
            65...67 => 4,
            125...127 => 8,
            else => 16,
        };
        x.count +|= 1;
        x.value = value;
        x.low = @min(x.low, value);
        x.high = @max(x.high, value);
    }
};

pub fn items(o: *const Observe) []const Item {
    return o.entries[0..o.len];
}

/// Snapshots refer to controls by key. Other channels can insert and remove
/// their own temporary entries between two halves of a control.
const Sample = struct { call: Call, before: ?Item };
const Pair = struct {
    first: Sample,
    last: Sample,

    fn join(p: Pair) Call {
        var c = p.first.call;
        if (c.number < 32) {
            c.kind = .fine;
            c.value = c.value << 7 | p.last.call.value;
        } else {
            c.kind = if (c.number >= 100) .rpn else .nrpn;
            const a = c.value;
            const b = p.last.call.value;
            c.number = if (c.number & 1 == 1) a << 7 | b else b << 7 | a;
            c.value = 0;
        }
        return c;
    }
};
const Channel = struct {
    first: ?Sample = null,
    pair: ?Pair = null,
    /// A confirmed 14-bit control can send further LSBs as it moves slowly.
    fine: ?Call = null,
    /// Once confirmed, repeated data entries need no further selection.
    selected: ?Call = null,
};

fn index(o: *const Observe, c: Call) ?usize {
    for (o.items(), 0..) |x, i| {
        if (x.channel == c.channel and x.kind == c.kind and x.number == c.number) return i;
    }
    return null;
}

fn remember(o: *Observe, c: Call) Sample {
    if (o.index(c)) |i| {
        const prev = o.entries[i];
        o.entries[i].add(c.value);
        return .{ .call = c, .before = prev };
    }
    if (o.len < capacity) {
        const x = &o.entries[o.len];
        x.* = .{ .channel = c.channel, .kind = c.kind, .number = c.number, .value = c.value, .low = c.value, .high = c.value, .count = 0 };
        x.add(c.value);
        o.len += 1;
    } else o.overflow = true;
    return .{ .call = c, .before = null };
}

fn retract(o: *Observe, sample: Sample) void {
    const i = o.index(sample.call) orelse return;
    if (sample.before) |prev| {
        o.entries[i] = prev;
    } else {
        std.mem.copyForwards(Item, o.entries[i .. o.len - 1], o.entries[i + 1 .. o.len]);
        o.len -= 1;
    }
}

fn near(a: Call, b: Call, ms: f64) bool {
    if (b.time < a.time) return false;
    return @as(f64, @floatFromInt(b.time - a.time)) <= ms * 0.001 * Midi.second();
}

pub fn feed(o: *Observe, c: Call) void {
    if (c.kind == .note and c.value == 0) return;
    if (c.kind != .control) {
        _ = o.remember(c);
        return;
    }
    if (c.number >= 120 or c.value > 127) return;
    const ch = &o.channels[c.channel];
    const first = ch.first;
    const pair = ch.pair;
    const fine_before = ch.fine;
    ch.first = null;
    ch.pair = null;
    ch.fine = null;

    if (c.number >= 98 and c.number <= 101) {
        ch.selected = null;
        const current = o.remember(c);
        if (first) |a| {
            if (a.call.kind == .control and a.call.number == c.number ^ 1 and near(a.call, c, 50)) {
                if (c.value == 127 and a.call.value == 127) {
                    // RPN or NRPN Null ends the current selection.
                    o.retract(current);
                    o.retract(a);
                } else ch.pair = .{ .first = a, .last = current };
                return;
            }
        }
        ch.first = current;
        return;
    }

    if (c.number == 6 or c.number == 38 or c.number == 96 or c.number == 97) {
        if (pair) |p| {
            if (p.first.call.number >= 98 and near(p.last.call, c, 50)) {
                o.retract(p.last);
                o.retract(p.first);
                ch.selected = p.join();
            }
        }
        if (ch.selected) |*address| {
            address.time = c.time;
            switch (c.number) {
                6 => address.value = c.value << 7,
                38 => {
                    // Complete the provisional data MSB as one observation.
                    if (first) |a| if (a.call.kind.numbered() and near(a.call, c, 10)) o.retract(a);
                    address.value = address.value & ~@as(u14, 127) | c.value;
                },
                96 => address.value +|= 1,
                97 => address.value -|= 1,
                else => unreachable,
            }
            const current = o.remember(address.*);
            if (c.number == 6) ch.first = current;
            return;
        }
    }

    if (c.number < 32) {
        if (pair) |p| {
            if (p.first.call.number == c.number and near(p.last.call, c, 500)) ch.pair = p;
        }
        ch.first = o.remember(c);
        return;
    }
    // Fader dumps can contain an accidental CC n, CC n+32. Wait for the
    // same pair twice in succession on this channel before combining them.
    if (c.number < 64) {
        if (first) |a| {
            if (a.call.kind == .control and a.call.number == c.number - 32 and near(a.call, c, 10)) {
                const current = Pair{ .first = a, .last = o.remember(c) };
                const fine = current.join();
                if (pair == null and o.index(fine) == null) {
                    ch.pair = current;
                    return;
                }
                o.retract(current.last);
                o.retract(a);
                if (pair) |p| {
                    o.retract(p.last);
                    o.retract(p.first);
                    _ = o.remember(p.join());
                }
                _ = o.remember(fine);
                ch.fine = fine;
                return;
            }
        }
        if (fine_before) |prev| {
            if (prev.number == c.number - 32 and near(prev, c, 500)) {
                var fine = prev;
                fine.time = c.time;
                fine.value = prev.value & ~@as(u14, 127) | c.value;
                _ = o.remember(fine);
                ch.fine = fine;
                return;
            }
        }
    }
    _ = o.remember(c);
}

/// Universal non-real-time General Information, Identity Request (all device IDs).
pub const inquiry = [_]u8{ 0xf0, 0x7e, 0x7f, 0x06, 0x01, 0xf7 };

pub const Identity = struct {
    device: u7,
    manufacturer: [3]u8,
    family: u14,
    model: u14,
    revision: [4]u8,

    /// https://midi.org/SysExIDtable
    fn maker(x: *const Identity, buf: *[12]u8) []const u8 {
        const id = x.manufacturer;
        return switch (id[0]) {
            0 => switch (@as(u16, id[1]) << 8 | id[2]) {
                0x2029 => "Novation",
                0x2032 => "Behringer",
                0x203c => "Elektron",
                0x206b => "Arturia",
                0x211d => "Ableton",
                else => std.fmt.bufPrint(buf, "00 {X:0>2} {X:0>2}", .{ id[1], id[2] }) catch unreachable,
            },
            0x41 => "Roland",
            0x42 => "Korg",
            0x43 => "Yamaha",
            0x47 => "Akai",
            else => std.fmt.bufPrint(buf, "Maker {X:0>2}", .{id[0]}) catch unreachable,
        };
    }

    pub fn text(x: *const Identity, buf: *[96]u8) []const u8 {
        var name: [12]u8 = undefined;
        const v = x.revision;
        return std.fmt.bufPrint(buf, "{s}   ID {d}   Family {d}   Model {d}   Rev {X:0>2} {X:0>2} {X:0>2} {X:0>2}", .{
            x.maker(&name), x.device, x.family, x.model, v[0], v[1], v[2], v[3],
        }) catch unreachable;
    }
};

/// Accept only a complete Identity Reply. Other SysEx must never look like
/// a reply, including an echo of our own six-byte request.
pub fn identify(bytes: []const u8) ?Identity {
    if (bytes.len != 15 and bytes.len != 17) return null;
    if (bytes[0] != 0xf0 or bytes[1] != 0x7e or bytes[3] != 6 or bytes[4] != 2 or bytes[bytes.len - 1] != 0xf7) return null;
    for (bytes[2 .. bytes.len - 1]) |v| if (v > 127) return null;
    const extended = bytes[5] == 0;
    if (extended != (bytes.len == 17) or bytes[5] >= 0x7e) return null;
    const data = bytes[bytes.len - 9 ..];
    return .{
        .device = @intCast(bytes[2]),
        .manufacturer = if (extended) bytes[5..8].* else .{ bytes[5], 0, 0 },
        .family = @as(u14, data[1]) << 7 | data[0],
        .model = @as(u14, data[3]) << 7 | data[2],
        .revision = data[4..8].*,
    };
}

const equal = std.testing.expectEqual;
const expect = std.testing.expect;

fn cc(o: *Observe, ch: u4, bytes: []const u8) void {
    var i: usize = 0;
    while (i < bytes.len) : (i += 2) o.feed(Call.from(0, 1, .{ @as(u8, ch) | 0xb0, bytes[i], bytes[i + 1] }).?);
}

test "MIDI observer distinguishes hits, pressure, pitch, programs, channels and drops channel mode" {
    var o = Observe{};
    for ([_][3]u8{
        .{ 0x98, 36, 80 }, .{ 0x88, 36, 12 }, .{ 0x98, 36, 0 }, .{ 0x98, 36, 110 },
        .{ 0xa8, 36, 20 }, .{ 0xd8, 13, 0 },  .{ 0xc8, 56, 0 }, .{ 0xe8, 1, 64 },
        .{ 0x99, 36, 50 },
    }) |bytes| o.feed(Call.from(0, 1, bytes).?);
    o.feed(.{ .kind = .control, .number = 122, .value = 127 });
    const rows = o.items();
    try equal(6, rows.len);
    try equal(.note, rows[0].kind);
    try equal(80, rows[0].low);
    try equal(110, rows[0].high);
    try equal(2, rows[0].count);
    try equal(.touch, rows[1].kind);
    try equal(.pressure, rows[2].kind);
    try equal(.program, rows[3].kind);
    try equal(56, rows[3].number);
    try equal(.bend, rows[4].kind);
    try equal(8193, rows[4].value);
    try equal(9, rows[5].channel);
}

test "MIDI observer confirms compound controls without losing independent mixer controls" {
    var o = Observe{};
    // One mixer dump, including CC6 and CC38, CC99, and PRO-800 style CC100/101.
    cc(&o, 0, &.{ 6, 50, 38, 5, 99, 70, 100, 50, 101, 17, 71, 3 });
    try equal(6, o.items().len);
    for (o.items()) |x| try equal(.control, x.kind);
    // Interleaved channels. The later fine knob does not steal the faders.
    cc(&o, 0, &.{ 6, 4, 38, 9 });
    cc(&o, 1, &.{ 6, 5, 38, 8 });
    cc(&o, 0, &.{ 6, 6, 38, 1 });
    cc(&o, 1, &.{ 6, 7, 38, 2 });
    try equal(8, o.items().len);
    try equal(50, o.entries[0].value);
    try equal(5, o.entries[1].value);
    try equal(1, o.entries[0].count);
    try equal(.fine, o.entries[6].kind);
    try equal(6, o.entries[6].number);
    try equal(4 * 128 + 9, o.entries[6].low);
    try equal(6 * 128 + 1, o.entries[6].high);
    try equal(2, o.entries[6].count);
    try equal(7 * 128 + 2, o.entries[7].value);
    cc(&o, 0, &.{ 6, 1, 38, 7 });
    try equal(1 * 128 + 7, o.entries[6].value);
    try equal(3, o.entries[6].count);
    cc(&o, 0, &.{ 38, 8, 38, 9 });
    try equal(1 * 128 + 9, o.entries[6].value);
    try equal(5, o.entries[6].count);
    // A later touch of the independent CC38 still reaches its own row.
    o.feed(.{ .time = @intFromFloat(Midi.second()), .kind = .control, .number = 38, .value = 14 });
    try equal(14, o.entries[1].value);
}

test "MIDI observer rejects stale and mismatched fragments" {
    var o = Observe{};
    cc(&o, 2, &.{ 1, 55 });
    o.feed(.{ .time = @intFromFloat(Midi.second()), .channel = 2, .kind = .control, .number = 33, .value = 55 });
    cc(&o, 2, &.{ 1, 54, 33, 3, 98, 4, 101, 1, 38, 2 });
    cc(&o, 4, &.{ 99, 1, 98, 3 });
    o.feed(.{ .time = @intFromFloat(Midi.second()), .channel = 4, .kind = .control, .number = 6, .value = 55 });
    try equal(8, o.items().len);
    for (o.items()) |x| try equal(.control, x.kind);
}

test "MIDI observer combines NRPN including DeepMind LSB data and RPN with selection and cancellation" {
    var o = Observe{};
    cc(&o, 1, &.{ 99, 1, 98, 44, 38, 5 });
    cc(&o, 2, &.{ 101, 2, 100, 3, 6, 34, 38, 2 });
    cc(&o, 1, &.{ 38, 116, 97, 0 });
    cc(&o, 2, &.{ 6, 22, 38, 24 });
    cc(&o, 3, &.{ 98, 12, 99, 1, 6, 34 });
    try equal(3, o.items().len);
    const x = o.entries[0];
    try equal(.nrpn, x.kind);
    try equal(172, x.number);
    try equal(115, x.value);
    try equal(116, x.high);
    try equal(3, x.count);
    try equal(127, x.top());
    const y = o.entries[1];
    try equal(.rpn, y.kind);
    try equal(259, y.number);
    try equal(22 * 128 + 24, y.low);
    try equal(34 * 128 + 2, y.high);
    try equal(2, y.count);
    try equal(16383, y.top());
    try equal(140, o.entries[2].number);
    try equal(34 * 128, o.entries[2].value);
    cc(&o, 2, &.{ 101, 127, 100, 127, 6, 9 });
    cc(&o, 1, &.{ 99, 127, 98, 127, 38, 7 });
    try equal(5, o.items().len);
    try equal(.control, o.entries[3].kind);
    try equal(6, o.entries[3].number);
    try equal(.control, o.entries[4].kind);
    try equal(38, o.entries[4].number);
}

test "MIDI observer infers relative encoders conservatively" {
    var o = Observe{};
    for ([_]u8{ 127, 65, 63 }, 0..) |v, ch| {
        const other: u8 = if (v == 63) 65 else 1;
        cc(&o, @intCast(ch), &.{ 17, v, 17, v, 17, other, 17, other });
        try expect(o.entries[ch].relative());
    }
    cc(&o, 4, &.{ 17, 127, 17, 127, 17, 127, 17, 0, 17, 0, 17, 0 });
    cc(&o, 5, &.{ 17, 17, 17, 1, 17, 1, 17, 1 });
    cc(&o, 6, &.{ 17, 1, 17, 2, 17, 3 });
    for (o.items()[3..]) |x| try expect(!x.relative());
}

test "MIDI observer saturates and continues to refine known controls at capacity" {
    var o = Observe{};
    for (0..capacity + 1) |i| o.feed(.{ .kind = .note, .channel = @intCast(i / 128), .number = @intCast(i % 128), .value = 9 });
    try expect(o.overflow);
    try equal(capacity, o.items().len);
    o.feed(.{ .kind = .note, .value = 57 });
    try equal(57, o.entries[0].high);
}

test "MIDI observer accepts only identity replies with exact manufacturer and version fields" {
    try equal([6]u8{ 0xf0, 0x7e, 127, 6, 1, 0xf7 }, inquiry);
    try equal(null, identify(&inquiry));
    var buf: [96]u8 = undefined;
    const short = [_]u8{ 0xf0, 0x7e, 16, 6, 2, 0x41, 0x51, 3, 1, 5, 0, 3, 0, 0, 0xf7 };
    const s = identify(&short).?;
    try equal(16, s.device);
    try equal(3 * 128 + 0x51, s.family);
    try equal(5 * 128 + 1, s.model);
    try equal([4]u8{ 0, 3, 0, 0 }, s.revision);
    try expect(std.mem.startsWith(u8, s.text(&buf), "Roland"));
    const long = [_]u8{ 0xf0, 0x7e, 0, 6, 2, 0, 0x20, 0x32, 3, 0, 5, 0, 1, 2, 3, 4, 0xf7 };
    try expect(std.mem.startsWith(u8, identify(&long).?.text(&buf), "Behringer"));
    for (0..long.len) |n| try equal(null, identify(long[0..n]));
    for (0..long.len) |i| {
        var bad = long;
        bad[i] = 0x80;
        try equal(null, identify(&bad));
    }
    var bad = short;
    bad[5] = 0;
    try equal(null, identify(&bad));
    bad[5] = 0x7e;
    try equal(null, identify(&bad));
}
