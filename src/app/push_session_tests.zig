const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Drum = @import("../rack/drum.zig");
const Track = @import("../rack/track.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "Push 1 Session launches three empty two-bar rows and keeps every drum pad after saving" {
    const alloc = std.testing.allocator;
    const original = try Project.load(std.testing.io, alloc, 48000, "Docs/Push 1 Session.symbiosis");
    defer original.destroy();
    const saved = try Project.write(alloc, original);
    defer alloc.free(saved);
    const copy = try Project.read(alloc, 44100, saved);
    defer copy.destroy();

    for ([_]*Session{ original, copy }) |s| {
        try equal(8, s.strips.items.len);
        try equal(0, s.open.strip);
        try equal(Track.drum_lane, s.lane());
        var room: [Session.longest]u32 = undefined;
        const kit = s.patch.find(s.instrument(0, &room)[0]).?;
        try equal(.drums, kit.kind);
        // Supplied performance has 48 populated pads.
        for (0..48) |i| {
            const drum = s.patch.onPad(kit.id, @intCast(i)) orelse return error.EmptyPad;
            try equal(i, Drum.padFor(kit, @intCast(Drum.first_key + i)));
            if (Session.sampler(drum)) |wolf| try expect(wolf.latest == null);
        }
        for (s.instrument(5, &room)) |id| {
            const m = s.patch.find(id).?;
            if (m.kind != .protein_osc) continue;
            try std.testing.expectEqualStrings("Glass Reed", m.title());
            break;
        } else return error.MissingProtein;

        for ("ABC", 0..) |letter, row| {
            s.launchScene(row);
            for (s.strips.items) |*strip| {
                try expect(strip.name.len > 0);
                try equal(row, strip.launched.?);
                const slot = strip.clips[row].?;
                try expect(slot.name.len > 0 and slot.name.text()[0] == letter);
                try equal(32, slot.steps());
                const clip = &slot.body.notes.clip;
                try expect(!clip.sequencer and !Session.played(clip));
            }
        }
    }
}
