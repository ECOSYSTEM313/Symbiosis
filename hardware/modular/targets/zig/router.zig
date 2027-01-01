//! Scalar's monophonic panel rules, expressed for a single Zig audio owner.
//! The caller serializes CV and USB-MIDI events at their frame boundaries.
const std = @import("std");

pub const Note = struct {
    hz: f32 = 130.81278,
    velocity: f32 = 1,
    on: bool = false,
    retrigger: bool = false,
};

pub const Router = struct {
    channel: u4 = 0,
    cv: Note = .{},
    current: Note = .{},
    held: [128]u7 = undefined,
    velocity: [128]u7 = undefined,
    count: usize = 0,
    bend: f32 = 0,

    pub fn setCv(self: *Router, hz: f32, gate: bool) void {
        if (std.math.isFinite(hz) and hz > 0) self.cv.hz = hz;
        self.cv.on = gate;
        if (self.count != 0) return;
        const trigger = gate and (!self.current.on or self.current.retrigger);
        self.current = .{
            .hz = self.cv.hz,
            .on = gate,
            .retrigger = trigger,
        };
    }

    pub fn take(self: *Router) Note {
        const note = self.current;
        self.current.retrigger = false;
        return note;
    }

    fn play(self: *Router, attack: bool) void {
        if (self.count == 0) {
            self.current = self.cv;
            self.current.retrigger = self.cv.on;
            return;
        }
        const key = self.held[self.count - 1];
        const semitones = @as(f32, @floatFromInt(key)) - 69 + self.bend;
        self.current = .{
            .hz = 440 * @exp2(semitones / 12),
            .velocity = @as(f32, @floatFromInt(self.velocity[key])) / 127,
            .on = true,
            .retrigger = attack or self.current.retrigger,
        };
    }

    pub fn disconnect(self: *Router) void {
        self.bend = 0;
        if (self.count == 0) return;
        self.count = 0;
        self.play(false);
    }

    pub fn usb(self: *Router, packet: [4]u8) void {
        const status = packet[1] >> 4;
        if (packet[0] != status or packet[1] & 15 != self.channel or packet[2] >= 128 or packet[3] >= 128) return;
        const key: u7 = @intCast(packet[2]);
        const value: u7 = @intCast(packet[3]);
        switch (status) {
            8, 9 => {
                const top = self.count != 0 and self.held[self.count - 1] == key;
                if (std.mem.findScalar(u7, self.held[0..self.count], key)) |i| {
                    self.count -= 1;
                    std.mem.copyForwards(u7, self.held[i..self.count], self.held[i + 1 ..][0 .. self.count - i]);
                }
                if (status == 9 and value != 0) {
                    self.velocity[key] = value;
                    self.held[self.count] = key;
                    self.count += 1;
                    self.play(true);
                } else if (top) self.play(true);
            },
            11 => switch (key) {
                120, 123 => self.disconnect(),
                121 => {
                    self.bend = 0;
                    if (self.count != 0) self.play(false);
                },
                else => {},
            },
            14 => {
                const wheel = @as(u14, value) << 7 | key;
                self.bend = (@as(f32, @floatFromInt(wheel)) - 8192) / 4096;
                if (self.count != 0) self.play(false);
            },
            else => {},
        }
    }
};

test "CV still tracks under MIDI, repeated notes and bend" {
    var r = Router{};
    r.setCv(110, true);
    try std.testing.expect(r.take().retrigger);
    r.usb(.{ 9, 0x90, 69, 82 });
    try std.testing.expectEqual(440, r.take().hz);
    r.usb(.{ 14, 0xe0, 127, 127 });
    try std.testing.expect(r.current.hz > 493 and !r.current.retrigger);
    r.usb(.{ 11, 0xb0, 121, 0 });
    r.usb(.{ 9, 0x90, 69, 127 });
    r.usb(.{ 9, 0x90, 81, 127 });
    try std.testing.expectEqual(2, r.count);
    r.setCv(220, true);
    r.usb(.{ 9, 0x91, 20, 100 });
    r.usb(.{ 0x19, 0x90, 52, 80 });
    r.usb(.{ 9, 0x90, 199, 1 });
    try std.testing.expectEqual(880, r.take().hz);
    r.usb(.{ 9, 0x90, 81, 0 });
    try std.testing.expectEqual(440, r.take().hz);
    r.usb(.{ 8, 0x80, 69, 0 });
    try std.testing.expectEqual(220, r.current.hz);
    try std.testing.expect(r.take().retrigger);
    r.usb(.{ 9, 0x90, 81, 127 });
    r.setCv(std.math.nan(f32), false);
    r.disconnect();
    try std.testing.expect(!r.current.on);
    try std.testing.expectEqual(220, r.current.hz);
}

test "all keys held and reordered without overflow" {
    var r = Router{};
    for (0..3) |_| for (0..128) |n| r.usb(.{ 9, 0x90, @intCast(n), 1 });
    try std.testing.expectEqual(128, r.count);
    r.usb(.{ 11, 0xb0, 123, 0 });
    try std.testing.expectEqual(0, r.count);
    try std.testing.expect(!r.current.on);
}
