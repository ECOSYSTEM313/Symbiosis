//! Single-instance C ABI for a board support package. Native Zig hosts may
//! also use device.Voice directly, once per instrument or polyphonic voice.
const std = @import("std");
const Voice = @import("device.zig").Voice;
var voice: Voice = undefined;
var parser: Parser = .{};
var rate: f32 = 48000;

const Parser = struct {
    status: u8 = 0,
    data: ?u8 = null,

    fn feed(p: *Parser, byte: u8) ?[4]u8 {
        // Clocks and active sensing may occur between any two data bytes.
        if (byte >= 0xf8) return null;
        if (byte >= 0x80) {
            // System Common and SysEx cancel running status. One-byte voice
            // commands replace it but have no effect on this mono router.
            p.* = .{ .status = if (byte < 0xf0) byte else 0 };
            return null;
        }
        const kind = p.status >> 4;
        if (kind == 0 or kind == 12 or kind == 13) return null;
        if (p.data) |first| {
            p.data = null;
            return .{ kind, p.status, first, byte };
        }
        p.data = byte;
        return null;
    }
};

export fn sym_zig_init(sample_rate: f32) void {
    rate = if (sample_rate >= 8000 and sample_rate <= 384000) sample_rate else 48000;
    sym_zig_panic();
}
export fn sym_zig_panic() void {
    voice = Voice.init(rate);
    parser = .{};
}
export fn sym_zig_midi(packet: *const [4]u8) void {
    voice.router.usb(packet.*);
}
export fn sym_zig_midi_byte(byte: u8) void {
    if (byte == 0xff) return sym_zig_panic();
    if (parser.feed(byte)) |packet| voice.router.usb(packet);
}
export fn sym_zig_sample(knobs: *const [4]f32, hz: f32, gate: c_int, l: f32, r: f32, left: *f32, right: *f32) void {
    voice.router.setCv(hz, gate != 0);
    const pair = voice.tick(knobs.*, .{ l, r });
    left.* = pair[0];
    right.* = pair[1];
}

test "DIN running status, realtime, system messages and dropped-byte recovery" {
    const expect = std.testing.expect;
    sym_zig_init(48000);
    for ([_]u8{ 0x90, 60, 0xf8, 80, 0xfe, 69, 100 }) |b| sym_zig_midi_byte(b);
    try expect(voice.router.count == 2 and voice.router.current.hz == 440);
    for ([_]u8{ 69, 0, 0xc0, 1, 10, 20, 0xf0, 1, 2, 0xf7, 3, 4 }) |b| sym_zig_midi_byte(b);
    try expect(voice.router.count == 1);
    sym_zig_midi_byte(0x90);
    sym_zig_midi_byte(70);
    sym_zig_panic();
    for ([_]u8{ 100, 61, 127 }) |b| sym_zig_midi_byte(b);
    try expect(voice.router.count == 0);
    sym_zig_midi(&.{ 9, 0x90, 60, 127 });
    try expect(voice.router.current.on);
    sym_zig_midi_byte(0xff);
    try expect(!voice.router.current.on);
}
