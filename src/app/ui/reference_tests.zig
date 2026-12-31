//! The reference page of the mix, driven by clicks.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Writer = @import("../writer.zig");
const Test = @import("tests.zig").Test;
const Pair = @import("../../rack/signal.zig").Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn wait(t: Test) !void {
    for (0..20_000) |_| {
        _ = Ui.Versus.tick(t.ui, t.s);
        if (t.ui.versus.it.?.stage() == .ready) return;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.TookTooLong;
}

test "the reference page loads a dropped song, switches to it and compares" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(folder);
    const wav = try std.fmt.allocPrint(alloc, "{s}/Theirs.wav", .{folder});
    defer alloc.free(wav);
    const frames = try alloc.alloc(Pair, 48000);
    defer alloc.free(frames);
    for (frames, 0..) |*x, i| x.* = @splat(0.25 * @sin(std.math.tau * 1000 * @as(f32, @floatFromInt(i)) / 48000));
    {
        const file = try std.Io.Dir.cwd().createFile(io, wav, .{});
        defer file.close(io);
        var head: [94]u8 = undefined;
        const front = Writer.header(&head, 48000, 32, frames.len, 0, true);
        try file.writePositionalAll(io, front, 0);
        try file.writePositionalAll(io, std.mem.sliceAsBytes(frames), front.len);
    }
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.recorder.io = io;
    s.recorder.folder = folder;
    t.ui.versus.folder = folder;
    try t.click(.{ .tab = .mix });
    try t.click(.{ .versus = .show });
    // Nothing to switch to yet.
    try t.click(.{ .versus = .{ .hear = true } });
    try expect(!Ui.Versus.other(s));
    const main = t.ui.areas().detail;
    t.ui.drop(s, main.x + 40, main.y + 60, &.{wav});
    try wait(t);
    try std.testing.expectEqualStrings("Theirs", t.ui.versus.it.?.title());
    t.ui.command(s, .versus);
    try expect(Ui.Versus.other(s));
    try t.click(.{ .versus = .flip });
    try expect(!Ui.Versus.other(s));
    const tone = try alloc.alloc(Pair, 96000);
    for (tone, 0..) |*x, i| x.* = @splat(0.5 * @sin(std.math.tau * 80 * @as(f32, @floatFromInt(i)) / 48000));
    const sound = try s.recorder.store(alloc, "Song", "low", 48000, tone);
    for (s.strips.items) |*x| x.channel.set(2, 1);
    const track = try s.addTrack(.audio);
    try s.addSound(.{ .strip = track, .scene = 0 }, sound);
    s.strips.items[track].launched = 0;
    try t.click(.{ .versus = .compare });
    try wait(t);
    const r = &t.ui.versus.it.?;
    try expect(r.findings.count > 0);
    try equal(.no_network, r.missing);
    for ([_]?@import("../advice.zig").Part{ .drums, null }) |p| try t.click(.{ .versus = .{ .part = p } });
    try t.click(.{ .versus = .clear });
    try expect(r.record == null);
    try t.click(.{ .versus = .hide });
    try t.gone(.{ .versus = .load });
}
