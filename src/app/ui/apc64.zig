//! Original implementation of the APC64 DAW host messages documented at
//! https://github.com/esazhin/apc64-control/blob/main/PROTOCOL-SPEC.md
//! Only ephemeral session commands belong here. Never send editor settings.
const std = @import("std");
const Midi = @import("../midi.zig");
const Model = @import("../surface/model.zig");
const Apc = @This();

pub const on = [_]u8{ 0xf0, 0x47, 0, 0x53, 0x1c, 0, 1, 1, 0xf7 };
pub const off = Midi.apc_off;
pub const session = [_]u8{ 0xf0, 0x47, 0, 0x53, 0x19, 0, 1, 0, 0xf7 };
pub const Event = @import("../surface/apc64_report.zig").Event;
pub const Row = [14]u8;
pub const blank: Row = @splat(' ');
pub const Strips = enum(u8) { pan = 0, sends = 1, device = 3, level = 4, channel = 5, off = 6 };

input: u32 = 0,
output: u32 = 0,
phase: enum { idle, waiting, matched, active } = .idle,
view: u7 = 0,
start_session: bool = false,
last_request: u64 = 0,
attempts: u8 = 0,
warned: bool = false,
strips: Strips = .level,
send_index: u8 = 0,
rows: [2]?Row = .{ null, null },
strip_state: [8]?u16 = @splat(null),

pub fn request(a: *Apc, m: *Midi, out: u8) void {
    if (a.output == 0 or a.input == 0 or a.attempts >= 3) return;
    const now = Midi.now();
    if (a.attempts > 0 and now -| a.last_request < @as(u64, @intFromFloat(Midi.second()))) return;
    if (m.inquire(out, a.output)) {
        a.last_request = now;
        a.phase = .waiting;
        a.attempts += 1;
    }
}

pub fn write(a: *const Apc, m: *Midi, out: u8, data: []const u8) bool {
    return m.surfaceMessage(out, a.output, data);
}

pub fn ready(a: *Apc, m: *Midi, out: u8) bool {
    if (a.output == 0 or m.endpoint(out) != a.output) return false;
    switch (a.phase) {
        .idle, .waiting => a.request(m, out),
        .matched => if (a.write(m, out, &on)) {
            a.phase = .active;
            a.start_session = true;
        },
        .active => {},
    }
    if (a.start_session) {
        if (!a.write(m, out, &session)) return false;
        a.view = 0;
        a.start_session = false;
    }
    return a.phase == .active;
}

pub fn close(a: *Apc, m: *Midi, out: u8) void {
    if (a.phase == .active) m.releaseApc64(out, a.output);
    a.* = .{};
}

pub fn invalidate(a: *Apc) void {
    a.rows = .{ null, null };
    a.strip_state = @splat(null);
}

pub const Report = enum { ignore, verified, unfamiliar, view };

pub fn receive(a: *Apc, event: Event, time: u64) Report {
    if (time != 0 and time < a.last_request) return .ignore;
    switch (event) {
        .identity => |known| {
            if (a.phase != .waiting) return .ignore;
            a.phase = .matched;
            return if (known) .verified else .unfamiliar;
        },
        .view => |view| {
            if (a.phase != .active) return .ignore;
            a.start_session = false;
            a.view = view;
            a.invalidate();
            return .view;
        },
    }
}

pub fn label(src: []const u8) Row {
    var row = blank;
    var j: usize = 0;
    for (src) |byte| {
        if (j == row.len) break;
        if (byte & 0xc0 == 0x80) continue;
        row[j] = if (std.ascii.isPrint(byte)) byte else '?';
        j += 1;
    }
    return row;
}

/// Fixed widths erase the tail of the previous title. Keep failed rows dirty.
pub fn display(a: *Apc, m: *Midi, out: u8, rows: [2]Row) void {
    for (rows, 0..) |row, i| {
        if (a.rows[i]) |sent| if (std.mem.eql(u8, &sent, &row)) continue;
        var msg: [24]u8 = undefined;
        msg[0..8].* = .{ 0xf0, 0x47, 0, 0x53, 0x10, 0, 16, @intCast(i) };
        msg[8..22].* = row;
        msg[22..24].* = .{ 0, 0xf7 };
        if (!a.write(m, out, &msg)) return;
        a.rows[i] = row;
    }
}

pub fn strip(a: *Apc, m: *Midi, out: u8, i: u8, color: u7, mode: u7) bool {
    const state = @as(u16, color) << 8 | mode;
    if (a.strip_state[i] == state) return true;
    if (m.lights.free() < 2) return false;
    if (!a.write(m, out, &.{ 0xb0, 112 + i, color }) or !a.write(m, out, &.{ 0xb0, 104 + i, mode })) return false;
    a.strip_state[i] = state;
    return true;
}

/// Palette and behavior are independent. Monochrome buttons have velocity
/// one and use the status nibble for brightness, pulse or blink.
pub fn led(a: *const Apc, m: *Midi, out: u8, c: *const Model.Control, lamp: anytype, palette: u7) bool {
    const n = c.at.number;
    if (lamp.role == .dark) return a.write(m, out, &.{ 0x90, n, 0 });
    const behavior: u8 = switch (lamp.beat) {
        .pulse => 9,
        .blink => 13,
        .still => if (lamp.role == .dim or (c.paint == .colors and c.job != .pad)) 0 else 6,
    };
    return a.write(m, out, &.{ 0x90 | behavior, n, if (c.paint == .colors) palette else 1 });
}
