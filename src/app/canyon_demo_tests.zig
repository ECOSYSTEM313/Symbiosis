const std = @import("std");
const Project = @import("project.zig");
const Session = @import("session.zig");
const Drum = @import("../rack/drum.zig");
const Steps = @import("../performance/steps.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn checkKit(s: *Session) !void {
    var steps = Steps{};
    try equal(Drum.pads, steps.view(s).lanes);
    try expect(!s.surface.bubble);
    const clip = &s.slot().?.clip;
    try expect(!clip.sequencer and clip.notes().len == 0);
    steps.press(s, .{ .lane = 47 });
    steps.press(s, .{ .step = 0 });
    try equal(83, clip.notes()[0].pitch);
    steps.press(s, .{ .step = 0 });
    try equal(0, clip.notes().len);

    const rack = for (s.patch.modules.items) |m| {
        if (m.kind == .drums) break m;
    } else return error.MissingRack;
    try equal(0, rack.get(Drum.legacy));
    for (0..48) |i| {
        const m = s.patch.onPad(rack.id, @intCast(i));
        if (i == 14 or i == 15 or i == 31 or (i >= 42 and i < 47)) {
            try equal(null, m);
            continue;
        }
        const pad = m orelse return error.MissingPad;
        if (i >= 6 and i < 12) {
            const names = [_][]const u8{ "Bass 36.5 Hz", "Snare 212 Hz", "Tom 98 Hz", "Tom 131 Hz", "Tom 165 Hz", "Tom 220 Hz" };
            var buf: [48]u8 = undefined;
            try expect(pad.kind == .drumskin);
            try std.testing.expectEqualStrings(names[i - 6], Drum.padTitle(pad, &buf));
        }
        if (i >= 16 and i < 31) {
            try expect(pad.kind == .wolf16);
            try equal(@as(i32, @intCast(i - 16 + 9)), pad.get(0));
        }
    }

    for (&s.surface.banks, 0..) |*bank, b| {
        for (&bank.slots, 0..) |*slot, i| {
            const m = slot.resolve(s) orelse return error.MissingControl;
            try expect(slot.name.len != 0 and s.patch.leader(m.id, slot.index) == null);
            if (b == 0) {
                try expect(m.kind == .macros and slot.index == i);
                var links: usize = 0;
                for (s.patch.reins.items) |r| {
                    if (r.from == m.id and r.macro == i and r.low != r.high) links += 1;
                }
                try expect(links >= 2);
            }
        }
    }

    // Audition the top pad while changing both kick envelopes.
    const weight = &s.surface.banks[0].slots[0];
    @import("../performance/bindings.zig").set(s, weight, 127);
    rack.poked.store(@as(u64, 1) << 47, .monotonic);
    var out: [1024]@import("../rack/signal.zig").Pair = undefined;
    s.engine.render(&out);
    var peak: f32 = 0;
    for (&out) |y| peak = @max(peak, @reduce(.Max, @abs(y)));
    try expect(peak > 0.001 and std.math.isFinite(peak));
    for (s.patch.reins.items) |r| {
        if (r.from != weight.id or r.macro != weight.index) continue;
        const m = s.patch.find(r.to).?;
        try std.testing.expectApproxEqAbs(m.valueAt(r.index, r.high), m.heard(r.index), 0.01);
    }
}

test "Canyon 48 demo keeps the top pad playable and all controls mapped after saving" {
    const s = try Project.load(std.testing.io, alloc, 48000, "Docs/Canyon48.symbiosis");
    defer s.destroy();
    try checkKit(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 44100, text);
    defer copy.destroy();
    try checkKit(copy);
}
