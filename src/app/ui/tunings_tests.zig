const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Mts = @import("../../rack/mts.zig");
const Test = @import("tests.zig").Test;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const near = std.testing.expectApproxEqAbs;

fn hears(t: Test, k: u7, hertz: f64) !void {
    try near(hertz, t.s.engine.tuned.hertz(k), hertz * 1e-5);
}
test "the page tunes the song, and Undo takes it back" {
    defer Mts.Fake.begin();
    const t = try Test.init();
    defer t.deinit();
    try t.s.history.mark(t.s);
    t.ui.command(t.s, .tuning);
    try expect(t.ui.tab == .tuning and Ui.Tunings.inSight(t.ui));
    try t.click(.{ .tuning = .{ .known = .just } });
    try hears(t, 60, 264);
    try hears(t, 64, 330);
    // From another key on. A keeps its pitch, and the third above the root is pure.
    try t.click(.{ .tuning = .{ .root = -1 } });
    try equal(71, t.s.tuning.middle);
    try hears(t, 69, 440);
    try near(1.25, t.s.engine.tuned.hertz(75) / t.s.engine.tuned.hertz(71), 1e-5);
    try t.click(.{ .tuning = .{ .root = 1 } });
    try equal(60, t.s.tuning.middle);
    try t.click(.{ .tuning = .{ .hertz = 1 } });
    try equal(441, t.s.tuning.hz);
    t.ui.fine = true;
    try t.click(.{ .tuning = .{ .hertz = -1 } });
    t.ui.fine = false;
    try equal(440.9, t.s.tuning.hz);
    try t.click(.{ .tuning = .usual });
    try equal(440, t.s.tuning.hz);

    try t.click(.{ .tuning = .{ .equal = 19 } });
    try same("19 equal steps", t.s.tuning.name());
    try hears(t, 69 + 19, 880);
    try t.click(.{ .tuning = .{ .more = 1 } });
    try equal(20, t.s.tuning.count);
    t.ui.command(t.s, .undo);
    try equal(19, t.s.tuning.count);
    try hears(t, 69 + 19, 880);
    try t.click(.{ .tuning = .none });
    try hears(t, 60, 261.6256);
    // Only the pitch of the picture moves.
    const from = t.ui.tunings.from;
    try t.click(.{ .tuning = .{ .page = 1 } });
    try equal(from + 12, t.ui.tunings.from);
    try t.click(.{ .tuning = .{ .key = 69 } });
    try same("A4 sounds at 440.00 Hz, which is A4 +0.0 cents.", t.ui.status);
    // The panel for files belongs to the window.
    try t.click(.{ .tuning = .scale });
    try expect(t.ui.wants.? == .tuning and t.ui.wants.?.tuning == .scl);
}
test "files of Scala come in, and others change nothing" {
    defer Mts.Fake.begin();
    const t = try Test.init();
    defer t.deinit();
    t.ui.io = std.testing.io;
    var dir = std.testing.tmpDir(.{});
    defer dir.cleanup();
    const files = [_][2][]const u8{
        .{ "Meadow.scl", "! Meadow.scl\n!\nMeadow of five\n 5\n!\n 9/8\n 5/4\n 3/2\n 7/4\n 2/1\n" },
        .{ "White.KBM", "12\n0\n127\n60\n60\n256\n5\n0\nx\n1\nx\n2\nx\nx\n3\nx\n4\nx\nx\n" },
        .{ "Torn.scl", "Torn\n 5\n 9/8\n" },
        .{ "Notes.txt", "Buy milk" },
    };
    var buf: [files.len][256]u8 = undefined;
    var paths: [files.len][]const u8 = undefined;
    for (files, 0..) |f, i| {
        try dir.dir.writeFile(std.testing.io, .{ .sub_path = f[0], .data = f[1] });
        paths[i] = try std.fmt.bufPrint(&buf[i], ".zig-cache/tmp/{s}/{s}", .{ dir.sub_path, f[0] });
    }
    try expect(Ui.Tunings.kindOf(paths[0]) == .scl and Ui.Tunings.kindOf(paths[1]) == .kbm and Ui.Tunings.kindOf(paths[3]) == null);
    try Ui.Tunings.open(t.ui, t.s, paths[0]);
    try same("Meadow of five, 5 notes.", t.ui.status);
    try expect(t.ui.tab == .tuning);
    try near(1.5, t.s.engine.tuned.hertz(63) / t.s.engine.tuned.hertz(60), 1e-5);
    try Ui.Tunings.open(t.ui, t.s, paths[1]);
    try hears(t, 60, 256);
    try hears(t, 67, 384);
    try hears(t, 72, 512);
    try expect(!t.s.engine.tuned.plays(61));
    const before = t.s.tuning;
    try std.testing.expectError(error.NoTuning, Ui.Tunings.open(t.ui, t.s, paths[2]));
    try std.testing.expectError(error.NoTuning, Ui.Tunings.open(t.ui, t.s, paths[3]));
    try std.testing.expectError(error.FileNotFound, Ui.Tunings.open(t.ui, t.s, ".zig-cache/tmp/nothing.scl"));
    try expect(before.same(&t.s.tuning));
    // Every key has the next note again.
    t.ui.draw(t.s);
    try t.click(.{ .tuning = .straight });
    try expect(t.s.engine.tuned.plays(61));
}
test "the page says who leads the plug-ins, and takes over" {
    if (Mts.part != .both) return error.SkipZigTest;
    const F = Mts.Fake;
    F.begin();
    defer F.begin();
    const t = try Test.init();
    defer t.deinit();
    t.ui.command(t.s, .tuning);
    F.master = true;
    F.hertz[60] = 270;
    for (0..4) |_| _ = t.ui.tick(t.s);
    try expect(Mts.state == .following);
    try hears(t, 60, 270);
    t.ui.draw(t.s);
    try t.click(.{ .tuning = .{ .known = .meantone } });
    try expect(Mts.state == .apart and !std.meta.eql(F.hertz[60], t.s.engine.tuned.hertz(60)));
    t.ui.draw(t.s);
    try t.click(.{ .tuning = .reset });
    try expect(Mts.state == .leading and F.resets == 1);
    try near(F.hertz[60], t.s.engine.tuned.hertz(60), 1e-3);
    // Undo reaches the plug-ins with the next look.
    try t.click(.{ .tuning = .{ .known = .pythagoras } });
    try same("Pythagorean", std.mem.sliceTo(&F.called, 0));
    t.ui.command(t.s, .undo);
    for (0..4) |_| _ = t.ui.tick(t.s);
    try same("Quarter-comma meantone", std.mem.sliceTo(&F.called, 0));
}
