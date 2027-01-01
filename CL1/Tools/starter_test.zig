const std = @import("std");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Track = @import("../../rack/track.zig");
const sig = @import("../../rack/signal.zig");
test "CL1 S5 playable starter roundtrip" {
    const a = std.testing.allocator;
    const s = try Session.blank(a, 48000);
    defer s.destroy();
    const track = try s.put(.track, 0, 0);
    s.places.items[0].owner = track.id;
    const synth = try s.put(.cl1_morph, 0, track.id);
    const channel = try s.put(.channel, 0, track.id);
    s.out = try s.put(.out, 0, 0);
    try s.patch.connect(track, Track.first_lane, synth, 0);
    try s.patch.connect(synth, 0, channel, 0);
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
    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = "CL1 Morph.symbiosis", .data = bytes });

    const names = [_][]const u8{ "Amber", "Cedar", "Alloy", "Amber and Cedar", "Glass String", "Wide Ember" };
    const settings = [_][8]i32{
        .{ 0, 1, 0, 0, 0, 0, 0, 75 },
        .{ 1, 2, 0, 0, 0, 0, 0, 75 },
        .{ 2, 0, 0, 0, 0, 0, 0, 75 },
        .{ 0, 1, 42, 0, 26, 56, 32, 75 },
        .{ 1, 2, 38, 23, 8, 41, 75, 62 },
        .{ 0, 2, 27, 18, 44, 22, 8, 65 },
    };
    var id = synth.id;
    for (names, settings) |name, values| {
        for (values, 0..) |v, i| synth.set(i, v);
        const preset = try Project.writePreset(a, s, synth.id);
        defer a.free(preset);
        id = try Project.takePreset(a, reopened, id, preset);
        const replacement = reopened.patch.find(id).?;
        for (values, 0..) |v, i| try std.testing.expectEqual(v, replacement.nearest(i));
        const file = try std.fmt.allocPrint(a, "{s}.symbiosis-preset", .{name});
        defer a.free(file);
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = file, .data = preset });
    }
}
