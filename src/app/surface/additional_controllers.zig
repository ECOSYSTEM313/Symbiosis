//! MIDI surfaces with no vendor mode change or configuration writes.
const makers = @import("makers.zig");
const Kit = makers.Kit;
const Model = @import("model.zig");
const seq = makers.seq;
const many = makers.many;

// The Korg editor's four hardware scenes are four pairs of Session rows.
// Both nanoPAD profiles are chosen manually so connecting a performance pad
// for ordinary drumming never steals its notes or launches clips.
pub fn nanoPad(k: *Kit) void {
    k.m.whole = false;
    // User-programmed template for the original twelve-pad unit. Assign
    // momentary notes 36..83 on channel 1 in reading order, scene by scene.
    k.grid(.{ .number = 36 }, .{ .number = 1 }, .{ .number = 6 }, 6, 8, 0, 0, .{});
}

pub fn nanoPad2(k: *Kit) void {
    k.m.whole = false;
    // Factory KONTROL Editor scenes. In each pair of rows the first note
    // is at the bottom left. The next note is directly above it.
    for (0..8) |row| {
        var notes: [8]u7 = undefined;
        var jobs: [8]Model.Job = undefined;
        for (0..8) |col| {
            notes[col] = @intCast(36 + 16 * (row / 2) + 2 * col + 1 - row % 2);
            jobs[col] = .{ .pad = .{ @intCast(col), @intCast(row) } };
        }
        k.line(.note, 0, &notes, &jobs, 0, @intCast(row * 4), .{});
    }
}

/// Original nine-strip nanoKONTROL, factory Scene 1. Its addresses differ
/// from the eight-strip nanoKONTROL2, which has its own native handshake.
pub fn nanoKontrol(k: *Kit) void {
    k.ports("nanoKONTROL !2 !Studio", "");
    k.m.whole = false;
    const knob = Kit.Look{ .shape = .knob, .dx = 7 };
    const fader = Kit.Look{ .shape = .fader, .h = 12, .w = 3, .dx = 7 };
    const button = Kit.Look{ .w = 3, .dx = 7 };
    k.line(.control, 0, &.{ 47, 45, 48 }, &.{ .before, .play, .after }, 0, 4, .{});
    k.line(.control, 0, &.{ 49, 46, 44 }, &.{ .loop, .halt, .record }, 0, 9, .{});
    k.line(.control, 0, &seq(14, 1, 8), &many(.pan, 8, 0), 16, 0, knob);
    k.line(.control, 0, &.{ 2, 3, 4, 5, 6, 8, 9, 12 }, &many(.level, 8, 0), 16, 5, fader);
    k.line(.control, 0, &seq(23, 1, 8), &many(.mute, 8, 0), 13, 5, button);
    k.line(.control, 0, &seq(33, 1, 8), &many(.solo, 8, 0), 13, 10, button);
    k.one(.control, 0, 22, .{ .knob = 0 }, 72, 0, knob);
    k.one(.control, 0, 13, .master, 72, 5, fader);
    k.one(.control, 0, 31, .bank_left, 69, 5, button);
    k.one(.control, 0, 41, .bank_right, 69, 10, button);
}

/// Small USB-MIDI builds can populate just the controls that exist on the
/// board. Never auto-claim generic Arduino, Teensy or USB MIDI ports.
pub fn diy(k: *Kit) void {
    const port = "\"Symbiosis DIY 8x8\"";
    k.ports(port, port);
    k.m.whole = false;
    // Channel 1, note 36 at bottom left. Host LEDs use velocity 0 for
    // dark, 1 for playback, 3 for recording and 5 for a populated slot.
    k.grid(.{ .number = 92 }, .{ .number = 1 }, .{ .number = -8 }, 8, 8, 0, 5, .{ .paint = .traffic });
    const button = Kit.Look{ .paint = .onoff };
    k.line(.control, 0, &seq(16, 1, 8), &many(.select, 8, 0), 0, 0, button);
    k.line(.control, 0, &seq(24, 1, 8), &many(.scene, 8, 0), 33, 5, .{ .paint = .onoff, .dx = 0, .dy = 4 });
    k.line(.control, 0, &seq(40, 1, 4), &.{ .session, .keys, .steps, .mixer }, 38, 0, button);
    k.line(.control, 0, &seq(44, 1, 4), &.{ .left, .right, .up, .down }, 38, 5, button);
    k.line(.control, 0, &seq(48, 1, 4), &.{ .select_only, .shift, .page_up, .page_down }, 38, 10, button);
    k.line(.control, 0, &seq(52, 1, 4), &.{ .play, .halt, .record, .stop_all }, 38, 15, button);
    k.line(.control, 0, &seq(80, 1, 8), &many(.pan, 8, 0), 0, 38, .{ .shape = .knob });
    k.line(.control, 0, &seq(70, 1, 8), &many(.level, 8, 0), 0, 43, .{ .shape = .fader, .h = 12 });
    k.one(.control, 0, 78, .master, 33, 43, .{ .shape = .fader, .h = 12 });
}
