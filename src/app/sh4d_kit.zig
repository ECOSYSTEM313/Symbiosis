//! SH-4d Part R. The 26 keys each select a programmable instrument.
//! Roland's step editor calls note 36 C2. Keys 36–48 were also observed
//! over USB. Continue chromatically for the rest of the default layout.
//! Use slot and pitch labels because the sound depends on the loaded kit.
//! https://static.roland.com/manuals/sh-4d_v200/en-US/8638849186182411.html
const std = @import("std");

pub const Pad = struct {
    note: u7,
    name: []const u8,
};

pub const all: [26]Pad = blk: {
    @setEvalBranchQuota(10000);
    const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    var result: [26]Pad = undefined;
    for (&result, 0..) |*pad, i| {
        const note = 36 + i;
        pad.* = .{
            .note = note,
            .name = std.fmt.comptimePrint("R{d:0>2} {s}{d}", .{ i + 1, names[note % 12], note / 12 - 1 }),
        };
    }
    break :blk result;
};

/// A 4 × 4 grid starts at the lower left and reads across, then up.
pub const pads: [16]Pad = all[0..16].*;

/// The last six cells on the second page have no corresponding key.
pub fn page(index: usize) []const Pad {
    return switch (index) {
        0 => &pads,
        1 => all[pads.len..],
        else => &.{},
    };
}

test "SH-4d rhythm labels follow Roland octave numbers independently of the kit" {
    try std.testing.expectEqualStrings("R01 C2", pads[0].name);
    try std.testing.expectEqualStrings("R13 C3", pads[12].name);
    try std.testing.expectEqualStrings("R16 D#3", pads[15].name);
    try std.testing.expectEqualStrings("R17 E3", page(1)[0].name);
    try std.testing.expectEqualStrings("R26 C#4", all[25].name);
}

test "SH-4d rhythm grid covers each instrument once with a short final page" {
    try std.testing.expectEqual(16, page(0).len);
    try std.testing.expectEqual(10, page(1).len);
    for (all, 0..) |pad, i| {
        try std.testing.expectEqual(36 + i, pad.note);
        try std.testing.expectEqualDeep(pad, page(i / 16)[i % 16]);
    }
    try std.testing.expectEqual(0, page(2).len);
    try std.testing.expectEqual(0, page(std.math.maxInt(usize)).len);
}
