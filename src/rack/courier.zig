//! MIDI Control. A knob has a stable automation address even if the player
//! changes the message it sends. The audio thread sees only compiled messages.
const std = @import("std");
const midi = @import("midi");
const Phrase = midi.Phrase;
const Module = @import("module.zig");
const Label = @import("label.zig");
const Exchange = @import("exchange.zig").Exchange;
const Courier = @This();

pub const count = 8;
pub const full = 16383;
pub const Mode = enum { off, cc, pair, nrpn, sysex };
pub const Style = enum { knob, fader, button };
pub const Slot = struct {
    mode: Mode = .off,
    number: u14 = 0,
    pattern: Label = .{},
    name: Label = .{},
    style: Style = .knob,
    column: ?u3 = null,
};
pub const Config = struct {
    /// Only name identifies the output port.
    name: Label = .{},
    title: Label = .{},
    accent: u32 = 0,
    channel: u4 = 0,
    slots: [count]Slot = @splat(.{}),

    /// Column to original slot. The first request for a column wins.
    /// Fill the gaps in slot order, preserving every automation address.
    pub fn order(cfg: *const Config) [count]u3 {
        var result: [count]u3 = undefined;
        var taken: [count]bool = @splat(false);
        var waiting: [count]u3 = undefined;
        var n: usize = 0;
        for (&cfg.slots, 0..) |*slot, i| {
            if (slot.column) |col| {
                if (!taken[col]) {
                    result[col] = @intCast(i);
                    taken[col] = true;
                    continue;
                }
            }
            waiting[n] = @intCast(i);
            n += 1;
        }
        var next: usize = 0;
        for (&result, taken) |*index, placed| if (!placed) {
            index.* = waiting[next];
            next += 1;
        };
        return result;
    }

    fn sameMessages(cfg: *const Config, other: *const Config) bool {
        if (cfg.channel != other.channel or !std.mem.eql(u8, cfg.name.text(), other.name.text())) return false;
        for (&cfg.slots, &other.slots) |*a, *b| {
            if (a.mode != b.mode or a.number != b.number or !std.mem.eql(u8, a.pattern.text(), b.pattern.text())) return false;
        }
        return true;
    }
};

const params = blk: {
    var a: [count]Module.Param = undefined;
    for (&a, 1..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("KNOB {d}", .{i}), .initial = 0, .max = full };
    break :blk a;
};
pub const about: Module.Descriptor = .{
    .name = "MIDI Control",
    .what = "Hardware knobs",
    .words = "midi out cc controller control change pair 14 bit nrpn sysex external instrument hardware automation",
    .in = &.{.{ .name = "Notes", .type = .notes }},
    .out = &.{
        .{ .name = "All", .type = .notes },
        .{ .name = "Melody", .type = .notes },
        .{ .name = "Bass", .type = .notes },
        .{ .name = "Chords", .type = .notes },
        .{ .name = "Drums", .type = .notes },
    },
    .params = &params,
};

pub const Packet = struct {
    port: u8,
    endpoint: u32,
    bytes: [Phrase.most]u8 = undefined,
    len: u8,
};

const Control = struct {
    mode: Mode = .off,
    number: u14 = 0,
    /// Changes to unused bits don't consume any bandwidth.
    mask: u14 = full,
    phrase: Phrase = .{},

    fn init(slot: *const Slot) !Control {
        var c = Control{ .mode = slot.mode, .number = slot.number };
        switch (slot.mode) {
            .off, .nrpn => {},
            .cc => {
                // The last eight numbers are channel mode commands.
                if (slot.number >= 120) return error.BadControlNumber;
                c.mask = 0x3f80;
            },
            .pair => if (slot.number >= 32) return error.BadControlNumber,
            .sysex => try c.compile(slot.pattern.text()),
        }
        return c;
    }

    /// Exactly one complete SysEx message. The manufacturer ID is fixed, so
    /// a sweep can't address a different family of equipment.
    fn compile(c: *Control, pattern: []const u8) !void {
        c.phrase = Phrase.read(pattern) catch return error.BadSysEx;
        const parts = c.phrase.parts[0..c.phrase.count];
        if (parts.len < 4 or parts[0].what != .byte or parts[0].byte != 0xf0 or
            parts[parts.len - 1].what != .byte or parts[parts.len - 1].byte != 0xf7 or
            parts[1].what != .byte) return error.BadSysEx;
        const first: usize = if (parts[1].byte == 0) 4 else 2;
        if (parts.len < first + 2) return error.BadSysEx;
        for (parts[1..first]) |p| if (p.what != .byte or p.byte >= 0x80) return error.BadSysEx;
        c.mask = 0;
        for (parts[first .. parts.len - 1]) |*p| switch (p.what) {
            .byte, .nibble => if (p.byte >= 0x80) return error.BadSysEx,
            .v, .msb => {
                // Phrase's {v} expects seven bits. Here the source always
                // has fourteen, including in mixed-resolution templates.
                p.what = .msb;
                c.mask |= 0x3f80;
            },
            .lsb => c.mask |= 0x007f,
            .n3 => c.mask |= 0x3000,
            .n2 => c.mask |= 0x0f00,
            .n1 => c.mask |= 0x00f0,
            .n0 => c.mask |= 0x000f,
            .num, .id => if (c.number > 127) return error.BadControlNumber,
            .ch, .nmsb, .nlsb, .begin, .sum, .xor => {},
            .text, .r, .g, .b => return error.BadSysEx,
        };
        if (c.mask == 0) return error.BadSysEx;
    }

    /// Every multi-part message goes to the output worker as a single packet.
    fn write(c: *const Control, channel: u4, value: u14, out: *[Phrase.most]u8) []const u8 {
        const status = @as(u8, 0xb0) | channel;
        const msb: u8 = @intCast(value >> 7);
        const lsb: u8 = @intCast(value & 127);
        switch (c.mode) {
            .off => return out[0..0],
            .cc => {
                out[0..3].* = .{ status, @intCast(c.number), msb };
                return out[0..3];
            },
            .pair => {
                out[0..6].* = .{ status, @intCast(c.number), msb, status, @intCast(c.number + 32), lsb };
                return out[0..6];
            },
            .nrpn => {
                out[0..12].* = .{
                    status, 99, @intCast(c.number >> 7),
                    status, 98, @intCast(c.number & 127),
                    status, 6,  msb,
                    status, 38, lsb,
                };
                return out[0..12];
            },
            .sysex => return c.phrase.write(&.{ .channel = channel, .value = value, .number = c.number, .id = @truncate(c.number) }, out),
        }
    }
};

/// A preview uses the same encoder as a message sent to a real port.
pub fn encode(slot: Slot, channel: u4, value: u14, out: *[Phrase.most]u8) ![]const u8 {
    const control = try Control.init(&slot);
    return control.write(channel, value, out);
}
pub fn validate(cfg: Config) !void {
    if (cfg.accent > 0xffffff) return error.BadWidgetColor;
    for (&cfg.slots) |*slot| _ = try Control.init(slot);
}

const Setup = struct {
    port: ?u8 = null,
    endpoint: u32 = 0,
    live: bool = false,
    channel: u4 = 0,
    controls: [count]Control = @splat(.{}),
};

// Main thread. Only config belongs in projects, presets or history.
config: Config = .{},
setup: Setup = .{},
exchange: Exchange(Setup) = .{ .slots = @splat(.{}) },
// Audio thread.
last: [count]?u14 = @splat(null),
next: usize = 0,
wait: usize = 0,
held: [(midi.Notes{}).items.len]Held = undefined,
active: usize = 0,
pedal: [midi.lanes]bool = @splat(false),

const Key = packed struct { member: midi.Mpe.Member, lane: u4, pitch: u7, drum: bool };
const Held = packed struct { key: Key, presses: u16 = 1 };

/// Keep the original note, including its release velocity, sample position,
/// direction and delay. Only the identity is needed if the cable goes away.
fn send(m: *Module, n: midi.Note) void {
    _ = m.out[0].notes.push(n);
    _ = m.out[1 + @as(usize, n.lane)].notes.push(n);
}

fn note(c: *Courier, m: *Module, event: midi.Note) void {
    var n = event;
    n.lane = @min(n.lane, midi.lanes - 1);
    const key = Key{ .member = n.member, .lane = n.lane, .pitch = n.pitch, .drum = n.drum };
    for (c.held[0..c.active]) |*h| {
        if (h.key != key) continue;
        // Several cables can hold the same key. Only the last one lets it go.
        if (n.on) {
            h.presses +|= 1;
            return;
        }
        h.presses -= 1;
        if (h.presses != 0) return;
        c.active -= 1;
        h.* = c.held[c.active];
        return send(m, n);
    }
    // Reserve room to release every key, even if all cables play at once.
    if (!n.on or m.out[0].notes.count + c.active + 2 > c.held.len) return;
    c.held[c.active] = .{ .key = key };
    c.active += 1;
    send(m, n);
}

/// Notes still travel when the hardware controls are disarmed or bypassed.
pub fn forward(c: *Courier, m: *Module, in: []const *const midi.Notes, rewired: bool) void {
    for (m.out) |*o| o.notes.clear();
    const all = &m.out[0].notes;
    if (rewired) {
        for (c.held[0..c.active]) |h| {
            const k = h.key;
            send(m, .{ .frame = 0, .on = false, .lane = k.lane, .pitch = k.pitch, .drum = k.drum, .member = k.member, .velocity = 0 });
        }
        c.active = 0;
        for (c.pedal, 0..) |down, i| if (down) {
            _ = all.turn(.{ .frame = 0, .lane = @intCast(i), .number = midi.pedal, .value = 0 });
        };
    }
    for (in) |list| for (list.moves()) |event| {
        var t = event;
        t.lane = @min(t.lane, midi.lanes - 1);
        _ = all.turn(t);
    };
    all.order();
    for (all.moves()) |t| {
        if (t.number == midi.pedal and t.member.id == 0) c.pedal[t.lane] = t.value >= 0.5;
        _ = m.out[1 + @as(usize, t.lane)].notes.turn(t);
    }
    // Merge ordered note lists by frame, with releases before new attacks.
    if (in.len == 1) {
        for (in[0].slice()) |n| c.note(m, n);
        return;
    }
    var cursor: [Module.Inputs.max_notes]usize = @splat(0);
    while (true) {
        var first: ?usize = null;
        var when: u32 = std.math.maxInt(u32);
        for (in, 0..) |list, i| {
            if (cursor[i] == list.count) continue;
            const n = list.items[cursor[i]];
            const time = @as(u32, n.frame) * 2 + @intFromBool(n.on);
            if (time < when) {
                first = i;
                when = time;
            }
        }
        const i = first orelse break;
        c.note(m, in[i].items[cursor[i]]);
        cursor[i] += 1;
    }
}

/// Reject an invalid edit without touching the current destination or output.
pub fn configure(c: *Courier, cfg: Config) !void {
    if (cfg.accent > 0xffffff) return error.BadWidgetColor;
    // Drawing or renaming a control never resends its value or changes arming.
    if (c.config.sameMessages(&cfg)) {
        c.config = cfg;
        return;
    }
    var setup = Setup{ .channel = cfg.channel };
    if (std.mem.eql(u8, cfg.name.text(), c.config.name.text())) {
        setup.port = c.setup.port;
        setup.endpoint = c.setup.endpoint;
    }
    for (&setup.controls, &cfg.slots) |*control, *slot| control.* = try Control.init(slot);
    c.config = cfg;
    c.setup = setup;
    c.exchange.publish(&c.setup);
}

/// A reused port index may now point to entirely different equipment.
pub fn route(c: *Courier, port: ?u8, endpoint: u32) void {
    const to = if (endpoint != 0) port else null;
    const id = if (to == null) 0 else endpoint;
    if (to == c.setup.port and id == c.setup.endpoint) return;
    c.setup.port = to;
    c.setup.endpoint = id;
    c.setup.live = false;
    c.exchange.publish(&c.setup);
}

pub fn arm(c: *Courier, on: bool) void {
    if (on == c.setup.live or c.setup.port == null) return;
    c.setup.live = on;
    c.exchange.publish(&c.setup);
}
pub fn armed(c: *const Courier) bool {
    return c.setup.live;
}
pub fn resend(c: *Courier) void {
    if (c.setup.live) c.exchange.publish(&c.setup);
}

/// Once per rendered block, whether or not the destination has room.
pub fn advance(c: *Courier, frames: usize) void {
    if (c.exchange.take() != null) c.last = @splat(null);
    c.wait -|= frames;
}
pub fn ready(c: *const Courier) ?u8 {
    const setup = c.exchange.current();
    return if (setup.live and c.wait == 0) setup.port else null;
}
/// Read the latest value only when the destination is free. Leave at least
/// 4 ms between packets and enough time for all bytes on a five-pin cable.
pub fn sample(c: *Courier, m: *const Module) ?Packet {
    if (m.offline or m.off.load(.monotonic)) return null;
    const setup = c.exchange.current();
    for (0..count) |offset| {
        const i = (c.next + offset) % count;
        const control = &setup.controls[i];
        if (control.mode == .off) continue;
        const value: u14 = @intCast(std.math.clamp(m.nearest(i), 0, full));
        if (c.last[i] == value & control.mask) continue;
        var packet = Packet{ .port = setup.port.?, .endpoint = setup.endpoint, .len = 0 };
        packet.len = @intCast(control.write(setup.channel, value, &packet.bytes).len);
        c.last[i] = value & control.mask;
        c.next = (i + 1) % count;
        const seconds = @max(@as(f64, 0.004), @as(f64, @floatFromInt(packet.len)) / 3125);
        c.wait = @intFromFloat(@ceil(seconds * m.rate));
        return packet;
    }
    return null;
}

/// Audio thread, immediately after a queue overflow. The next turn of
/// this knob retries its current value, even if the knob never moved.
pub fn retry(c: *Courier) void {
    c.last[(c.next + count - 1) % count] = null;
}

test {
    _ = @import("courier_tests.zig");
}
