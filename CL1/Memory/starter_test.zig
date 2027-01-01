const std = @import("std");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Track = @import("../../rack/track.zig");
const sig = @import("../../rack/signal.zig");
test "CL1 Memory starter roundtrip" {
    const a = std.testing.allocator;
    const s = try Session.blank(a, 48000);
    defer s.destroy();
    const track = try s.put(.track, 0, 0);
    s.places.items[0].owner = track.id;
    const synth = try s.put(.cl1_morph, 0, track.id);
    const effect = try s.put(.cl1_memory, 0, track.id);
    try std.testing.expect(effect.setNamed("MODE", 4));
    const channel = try s.put(.channel, 0, track.id);
    s.out = try s.put(.out, 0, 0);
    try s.patch.connect(track, Track.first_lane, synth, 0);
    try s.patch.connect(synth, 0, effect, 0);
    try s.patch.connect(effect, 0, channel, 0);
    try s.patch.connect(channel, 0, s.out, 0);
    try s.strips.append(a, .{ .module = track, .channel = channel });
    try std.testing.expect(synth.setNamed("MORPH", 42));
    try std.testing.expect(synth.setNamed("DRIVE", 26));
    try std.testing.expect(synth.setNamed("BODY", 56));
    try std.testing.expect(synth.setNamed("STRING", 32));
    s.commit();
    s.arm();
    try s.engine.publish(&s.patch);
    const bytes = try Project.write(a, s);
    defer a.free(bytes);
    const reopened = try Project.read(a, 48000, bytes);
    defer reopened.destroy();
    reopened.arm();
    try std.testing.expect(reopened.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = 96 }));
    var buf: [4096]sig.Pair = undefined;
    reopened.engine.render(&buf);
    var energy: f32 = 0;
    for (buf) |pair| energy += @reduce(.Add, pair * pair);
    try std.testing.expect(energy > 0.01);
    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = "CL1 Memory.symbiosis", .data = bytes });

    const names = [_][]const u8{ "Three Clocks", "Accent Scatter", "Top Stitch", "Triplet Mirror", "Slow Motion", "Glass Orbit", "Manual Layers", "Low Anchor" };
    const settings = [_][15]i32{
        .{ 4, 1, 4, 5, 0, 2, 1, 65, 80, 90, 3, 50, 15, 30, 85 },
        .{ 3, 1, 3, 6, 0, 1, 2, 55, 75, 95, 3, 62, 25, 55, 90 },
        .{ 3, 0, 0, 6, 0, 0, 2, 0, 0, 100, 5, 68, 20, 80, 90 },
        .{ 4, 3, 4, 5, 2, 1, 2, 60, 90, 80, 4, 50, 10, 65, 85 },
        .{ 4, 1, 2, 3, 3, 3, 0, 85, 75, 40, 4, 50, 5, 15, 90 },
        .{ 4, 0, 2, 6, 0, 3, 1, 0, 70, 100, 6, 50, 15, 100, 90 },
        .{ 1, 1, 3, 5, 0, 2, 1, 80, 85, 90, 3, 50, 0, 25, 100 },
        .{ 3, 1, 0, 0, 0, 0, 0, 90, 0, 0, 2, 65, 20, 0, 85 },
    };
    var id = effect.id;
    for (names, settings) |name, values| {
        for (values, 0..) |v, i| effect.set(i, v);
        const preset = try Project.writePreset(a, s, effect.id);
        defer a.free(preset);
        id = try Project.takePreset(a, reopened, id, preset);
        const replacement = reopened.patch.find(id).?;
        for (values, 0..) |v, i| try std.testing.expectEqual(v, replacement.nearest(i));
        const file = try std.fmt.allocPrint(a, "{s}.symbiosis-preset", .{name});
        defer a.free(file);
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = file, .data = preset });
    }
}
