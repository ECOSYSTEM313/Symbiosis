//! Push follows the same pad as the rack panel and Drum Station.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Hands = Session.Hands;
const Drum = @import("../../rack/drum.zig");
const Module = @import("../../rack/module.zig");
const Canyon = @import("canyon.zig");

pub const Status = struct {
    present: bool = false,
    mute: bool = false,
    solo: bool = false,
    chosen: bool = false,
    sound: ?*const Module = null,
};

pub fn status(s: *const Session, kit: *const Module, pad: u8) Status {
    if (kit.kind == .pigeon and pad < Session.padCount(kit))
        return .{ .present = true, .chosen = kit.chosen == pad };
    if (kit.kind != .drums or pad >= Drum.pads) return .{};
    const sound = s.patch.onPad(kit.id, pad);
    return .{
        .present = sound != null,
        .mute = kit.nearest(Drum.control(Drum.mute, pad)) != 0,
        .solo = kit.nearest(Drum.control(Drum.solo, pad)) != 0,
        .chosen = kit.chosen == pad,
        .sound = sound,
    };
}

pub fn name(s: *const Session, kit: *const Module, pad: u8, buf: *[48]u8) []const u8 {
    if (kit.kind == .pigeon and pad < Session.padCount(kit))
        return Session.externalPadName(kit, pad, buf);
    const sound = status(s, kit, pad).sound orelse return "Empty";
    return Drum.padTitle(sound, buf);
}

/// MIDI already sounds the hit. Selecting the pad must never audition it again.
pub fn choose(ui: *Ui, s: *Session, kit: *Module, pad: u8) void {
    if (kit.kind == .pigeon and pad < Session.padCount(kit)) {
        kit.chosen = pad;
        return;
    }
    if (kit.kind != .drums or pad >= Drum.pads) return;
    kit.chosen = pad;
    if (s.stripOf(kit.id) != s.open.strip) return;
    ui.canyon.preferred = kit.id;
    // Use the editor's bank action to keep even a shortened grid scrolled
    // to the new row and to cancel any pending replacement of the old pad.
    Canyon.press(ui, s, .{ .bank = .{ .id = kit.id, .index = pad / Drum.bank } }, 0, false);
}

pub fn toggle(s: *Session, kit: *Module, pad: u8, solo: bool) void {
    if (kit.kind != .drums or pad >= Drum.pads) return;
    const index = Drum.control(if (solo) Drum.solo else Drum.mute, pad);
    Hands.pick(s, .{ .id = kit.id, .index = @intCast(index) }, @intFromBool(kit.baseNearest(index) == 0));
}

const mix = [_]usize{ Drum.level, Drum.side, Drum.attack, Drum.sustain, Drum.choke };
const quick = [_][]const []const u8{
    &.{ "TUNE", "PITCH HZ", "PITCH", "ROOT", "SIZE" },
    &.{ "DECAY", "DECAY MS", "RING MS", "BODY DEC", "OPEN DEC" },
    &.{ "CUTOFF", "TONE", "BRIGHT", "METAL", "BEND", "FM", "STICK" },
};

/// Keep tuning, decay and tone in familiar places, filling any gaps with
/// other controls from this voice. Never show the same knob twice in a row.
fn shortcut(sound: *const Module, count: usize, column: usize) ?usize {
    var picks: [quick.len]usize = @splat(count);
    for (quick, &picks) |names, *pick| {
        for (names) |label| {
            const i = sound.settingIndex(label) orelse continue;
            if (i >= count or sound.hides(i)) continue;
            pick.* = i;
            break;
        }
    }
    var next: usize = 0;
    for (&picks) |*pick| {
        if (pick.* != count) continue;
        while (next < count) : (next += 1) {
            if (sound.hides(next) or std.mem.findScalar(usize, &picks, next) != null) continue;
            pick.* = next;
            break;
        }
    }
    return if (picks[column] < count) picks[column] else null;
}

/// Bank zero is always available, even while waiting for a sample. The
/// following banks mirror the sound's panel, including the three shortcuts.
pub fn banks(s: *const Session, kit: *const Module, pad: u8) usize {
    if (kit.kind != .drums or pad >= Drum.pads) return 0;
    const sound = s.patch.onPad(kit.id, pad) orelse return 1;
    const count = Drum.onPad(Module.synthOf(sound.kind).?, sound.params.len);
    var visible: usize = 0;
    for (0..count) |i| visible += @intFromBool(!sound.hides(i));
    return 1 + (visible + 7) / 8;
}

pub fn knob(s: *const Session, kit: *const Module, pad: u8, bank: usize, column: u8) ?Hands.Knob {
    if (kit.kind != .drums or pad >= Drum.pads or column >= 8) return null;
    if (bank == 0 and column < mix.len) return .{ .id = kit.id, .index = @intCast(Drum.control(mix[column], pad)) };
    const sound = s.patch.onPad(kit.id, pad) orelse return null;
    const count = Drum.onPad(Module.synthOf(sound.kind).?, sound.params.len);
    if (bank == 0) {
        const i = shortcut(sound, count, column - mix.len) orelse return null;
        return .{ .id = sound.id, .index = @intCast(i) };
    }
    if (bank > (count + 7) / 8) return null;
    var left = (bank - 1) * 8 + column;
    for (0..count) |i| {
        if (sound.hides(i)) continue;
        if (left == 0) return .{ .id = sound.id, .index = @intCast(i) };
        left -= 1;
    }
    return null;
}

test "Push drums select the last pad in Drum Station without a second hit and switch just its mute and solo" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    const kit = s.patch.find(Ui.notes.kitOf(s).?.id).?;
    const pad = Drum.pads - 1;
    var buf: [48]u8 = undefined;
    try std.testing.expectEqualStrings("Empty", name(s, kit, pad, &buf));
    try std.testing.expectEqual(1, banks(s, kit, pad));
    try std.testing.expect(knob(s, kit, pad, 0, 5) == null);
    try s.setPad(kit.id, pad, .dust_kick);
    Canyon.open(t.ui, s, kit.id);
    choose(t.ui, s, kit, pad);
    try std.testing.expectEqual(pad, kit.chosen);
    try std.testing.expectEqual(0, kit.poked.load(.monotonic));
    _ = try t.spot(.{ .pad = .{ .id = kit.id, .index = pad } });
    const selected = status(s, kit, pad);
    try std.testing.expect(selected.present and selected.chosen and !selected.mute and !selected.solo);
    try std.testing.expectEqualStrings(selected.sound.?.title(), name(s, kit, pad, &buf));
    toggle(s, kit, pad, false);
    toggle(s, kit, pad, true);
    try std.testing.expect(status(s, kit, pad).mute and status(s, kit, pad).solo);
    try std.testing.expect(!status(s, kit, 15).mute and !status(s, kit, 15).solo);
    toggle(s, kit, pad, false);
    try std.testing.expect(!status(s, kit, pad).mute and status(s, kit, pad).solo);
    choose(t.ui, s, kit, Drum.pads);
    try std.testing.expectEqual(pad, kit.chosen);
}

test "Push drums follow the pad mixer and the replacement sound's visible panel" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    const kit = Ui.notes.kitOf(s).?;
    const pad = 21;
    try s.setPad(kit.id, pad, .wolf16);
    const wolf = s.patch.onPad(kit.id, pad).?;
    for (mix, 0..) |base, column| {
        const k = knob(s, kit, pad, 0, @intCast(column)).?;
        try std.testing.expectEqual(kit.id, k.id);
        try std.testing.expectEqual(Drum.control(base, pad), k.index);
    }
    for ([_][]const u8{ "TUNE", "DECAY", "CUTOFF" }, 5..) |label, column| {
        const k = knob(s, kit, pad, 0, @intCast(column)).?;
        try std.testing.expectEqual(wolf.id, k.id);
        try std.testing.expectEqualStrings(label, wolf.about.params[k.index].name);
    }
    for ([_]@import("drums").Kind{ .wolf16, .butterfly_snare, .dust_hat }) |kind| {
        if (kind != .wolf16) try s.setPad(kit.id, pad, kind);
        const sound = s.patch.onPad(kit.id, pad).?;
        var n: usize = 0;
        for (0..Drum.onPad(kind, sound.params.len)) |i| {
            if (sound.hides(i)) continue;
            const k = knob(s, kit, pad, 1 + n / 8, @intCast(n % 8)).?;
            try std.testing.expectEqual(sound.id, k.id);
            try std.testing.expectEqual(i, k.index);
            n += 1;
        }
        try std.testing.expectEqual(1 + (n + 7) / 8, banks(s, kit, pad));
        try std.testing.expect(knob(s, kit, pad, 1 + n / 8, @intCast(n % 8)) == null);
    }
}
