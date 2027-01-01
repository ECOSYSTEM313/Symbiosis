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
pub const Mode = enum { off, cc, pair, nrpn, sysex, xd_user, xd_cc, pro800_cc, pro800_switch, dm_nrpn, bend };
pub const Style = enum { knob, fader, button };

/// Factory PRO-800 continuous CCs. The fine column skips 96–99 and the
/// coarse column skips 38 (Data Entry LSB). See the QSG, pp. 106–109.
pub fn pro800Fine(number: u14) ?u7 {
    return switch (number) {
        8...23 => @intCast(number + 72),
        24...37 => @intCast(number + 76),
        39...42 => @intCast(number + 75),
        else => null,
    };
}

/// The two-position subset of the stock PRO-800 stepped controls.
/// CC 49 is available for manual assignments despite its ambiguous label.
pub fn pro800Switch(number: u14) bool {
    return switch (number) {
        48...56, 58, 61...63, 65, 72, 74...77, 79 => true,
        else => false,
    };
}

/// Keep automation on the same 14-bit scale as every other knob. Tide Pool
/// exposes six unipolar percentages. Round to the nearest point both ways.
pub fn xdValue(percent: u8) u14 {
    return @intCast((@as(u32, @min(100, percent)) * full + 50) / 100);
}
pub fn xdPercent(value: u14) u8 {
    return @intCast((@as(u32, value) * 100 + full / 2) / full);
}

/// Repeat the high four bits so that 1023 reaches the end of the knob.
pub fn xdCCValue(value: u10) u14 {
    return @as(u14, value) << 4 | (value >> 6);
}
pub fn xdCCNumber(number: u14) bool {
    return switch (number) {
        43, 44, 54, 104 => true,
        else => false,
    };
}

/// Only continuous 0..255 parameters in the DeepMind 12 NRPN chart.
/// Enumerations, switches, triggers and arbitrary NRPNs cannot use this scale.
pub fn dmNumber(n: u14) bool {
    return switch (n) {
        0, 1, 6...8, 13, 21, 23...31, 33, 34, 39...45, 47...49, 53...56, 58...60, 62...65, 67...69, 71...74, 76...78, 80...83, 87...91, 95, 98, 101, 104, 107, 110, 113, 116 => true,
        else => false,
    };
}
pub fn dmRaw(value: u14) u8 {
    return @intCast((@as(u32, value) * 255 + full / 2) / full);
}
pub fn dmValue(value: u8) u14 {
    return @intCast((@as(u32, value) * full + 127) / 255);
}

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
    fine: u7 = 0,
    /// Changes to unused bits don't consume any bandwidth.
    mask: u14 = full,
    phrase: Phrase = .{},

    /// Compare what the receiving synth can actually distinguish.
    fn position(c: *const Control, value: u14) u14 {
        return switch (c.mode) {
            .xd_user => xdPercent(value),
            .dm_nrpn => dmRaw(value),
            else => value & c.mask,
        };
    }

    fn init(slot: *const Slot) !Control {
        var c = Control{ .mode = slot.mode, .number = slot.number };
        switch (slot.mode) {
            .off, .nrpn => {},
            .bend => if (slot.number != 0) return error.BadControlNumber,
            .dm_nrpn => if (!dmNumber(slot.number)) return error.BadControlNumber,
            .cc => {
                // The last eight numbers are channel mode commands.
                if (slot.number >= 120) return error.BadControlNumber;
                c.mask = 0x3f80;
            },
            .pair => c.fine = if (slot.number < 32) @intCast(slot.number + 32) else return error.BadControlNumber,
            .pro800_cc => c.fine = pro800Fine(slot.number) orelse return error.BadControlNumber,
            .pro800_switch => {
                if (!pro800Switch(slot.number)) return error.BadControlNumber;
                c.mask = 0x2000;
            },
            .xd_user => if (slot.number < 1 or slot.number > 6) return error.BadControlNumber,
            .xd_cc => {
                if (!xdCCNumber(slot.number)) return error.BadControlNumber;
                c.mask = 0x3ff0;
            },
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
        const wire = if (c.mode == .dm_nrpn) dmRaw(value) else value;
        const msb: u8 = @intCast(wire >> 7);
        const lsb: u8 = @intCast(wire & 127);
        switch (c.mode) {
            .off => return out[0..0],
            .bend => {
                out[0..3].* = .{ @as(u8, 0xe0) | channel, lsb, msb };
                return out[0..3];
            },
            .cc => {
                out[0..3].* = .{ status, @intCast(c.number), msb };
                return out[0..3];
            },
            .pro800_switch => {
                out[0..3].* = .{ status, @intCast(c.number), msb & 64 };
                return out[0..3];
            },
            .pair, .pro800_cc => {
                out[0..6].* = .{ status, @intCast(c.number), msb, status, c.fine, lsb };
                return out[0..6];
            },
            .xd_cc => {
                // minilogue xd MIDI Implementation 1.01, *5-4. The shared
                // low bits arrive first, followed by the actual knob CC.
                out[0..6].* = .{ status, 63, lsb >> 4, status, @intCast(c.number), msb };
                return out[0..6];
            },
            .nrpn, .dm_nrpn => {
                out[0..12].* = .{
                    status, 99, @intCast(c.number >> 7),
                    status, 98, @intCast(c.number & 127),
                    status, 6,  msb,
                    status, 38, lsb,
                };
                return out[0..12];
            },
            .xd_user => {
                // minilogue xd MIDI Implementation 1.01, *3-2. USER 1–6 are
                // NRPN 0x48–0x4d. CC 63 must precede the CC 6 that commits it.
                const percent = xdPercent(value);
                out[0..12].* = .{
                    status, 99, 0,
                    status, 98, @intCast(0x48 + c.number - 1),
                    status, 63, percent & 7,
                    status, 6,  percent >> 3,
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
    baseline: ?[count]u14 = null,
    channel: u4 = 0,
    controls: [count]Control = @splat(.{}),
};
const idle = full + 1;
const receiving = full + 2;

// Main thread. Only config belongs in projects, presets or history.
config: Config = .{},
setup: Setup = .{},
output_uid: i32 = 0,
exchange: Exchange(Setup) = .{ .slots = @splat(.{}) },
// A mapped hardware turn changes the displayed value, but the synth already
// has that position. An input in progress defers only its own output slot.
input: [count]std.atomic.Value(u16) = @splat(.init(idle)),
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
    c.routeOutput(port, endpoint, 0);
}
/// A MIDI system can recycle both the index and endpoint on a hot swap.
pub fn routeOutput(c: *Courier, port: ?u8, endpoint: u32, uid: i32) void {
    const to = if (endpoint != 0) port else null;
    const id = if (to == null) 0 else endpoint;
    if (to == c.setup.port and id == c.setup.endpoint and uid == c.output_uid) return;
    c.output_uid = uid;
    c.setup.port = to;
    c.setup.endpoint = id;
    c.setup.live = false;
    c.setup.baseline = null;
    c.exchange.publish(&c.setup);
}

pub fn arm(c: *Courier, on: bool) void {
    if (on == c.setup.live or c.setup.port == null) return;
    c.setup.live = on;
    c.setup.baseline = null;
    c.exchange.publish(&c.setup);
}

/// Snapshot at the button press, even if the next audio block or the MIDI
/// port is busy. A movement before the first poll still counts.
pub fn armChanges(c: *Courier, m: *const Module) void {
    if (c.setup.live or c.setup.port == null or m.kind != .courier or m.state.courier != c) return;
    var start: [count]u14 = undefined;
    for (&start, &c.setup.controls, 0..) |*v, *control, i| {
        v.* = control.position(@intCast(std.math.clamp(m.nearest(i), 0, full)));
        c.input[i].store(idle, .release);
    }
    c.setup.live = true;
    c.setup.baseline = start;
    c.exchange.publish(&c.setup);
}
pub fn changesOnly(c: *const Courier) bool {
    return c.setup.baseline != null;
}
/// Main thread. Bracket an absolute update from the matching synth. Only
/// the latest turn matters, just as for a coalesced automation lane.
pub fn beginInput(c: *Courier, i: usize) void {
    if (c.changesOnly()) c.input[i].store(receiving, .release);
}
pub fn endInput(c: *Courier, i: usize, value: u14) void {
    if (c.changesOnly()) c.input[i].store(c.setup.controls[i].position(value), .release);
}
pub fn armed(c: *const Courier) bool {
    return c.setup.live;
}
pub fn resend(c: *Courier) void {
    if (!c.setup.live) return;
    c.setup.baseline = null;
    c.exchange.publish(&c.setup);
}

/// Once per rendered block, whether or not the destination has room.
pub fn advance(c: *Courier, frames: usize) void {
    if (c.exchange.take()) |setup| {
        if (setup.baseline) |start| {
            for (&c.last, start) |*last, v| last.* = v;
        } else c.last = @splat(null);
    }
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
        if (setup.baseline != null) {
            const input = c.input[i].load(.acquire);
            if (input == receiving) continue;
            if (input != idle) {
                if (c.input[i].cmpxchgStrong(input, idle, .acq_rel, .acquire) != null) continue;
                c.last[i] = @intCast(input);
            }
        }
        const value: u14 = @intCast(std.math.clamp(m.nearest(i), 0, full));
        const sent = control.position(value);
        if (c.last[i] == sent) continue;
        if (setup.baseline != null and c.input[i].load(.acquire) != idle) continue;
        var packet = Packet{ .port = setup.port.?, .endpoint = setup.endpoint, .len = 0 };
        packet.len = @intCast(control.write(setup.channel, value, &packet.bytes).len);
        c.last[i] = sent;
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
