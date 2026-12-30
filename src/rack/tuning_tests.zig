//! Instruments that follow the tuning of the song, and drums that do not.
const std = @import("std");
const Module = @import("module.zig");
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
const Mts = @import("mts.zig");
const sig = @import("signal.zig");
const synth = @import("synth");
const Tuning = @import("theory").Tuning;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

const Player = struct {
    m: *Module,
    in: *Module.Inputs,
    list: sig.Notes = .{},
    fn init(p: *Player, kind: Module.Kind, voices: ?i32) !void {
        p.* = .{ .m = try Module.create(alloc, kind, 1, 48000), .in = try alloc.create(Module.Inputs) };
        p.in.count = @splat(0);
        p.in.voices = 1;
        p.in.part_count = 0;
        p.in.asleep = 0;
        p.in.pads = &@splat(null);
        p.in.notes[0] = &p.list;
        p.in.note_count = 1;
        p.in.rewired = false;
        if (voices) |n| try expect(p.m.setNamed("VOICES", n));
    }
    fn deinit(p: *Player) void {
        p.m.release();
        alloc.destroy(p.in);
    }
    fn key(p: *Player, pitch: u7, on: bool) void {
        _ = p.list.push(.{ .frame = 0, .on = on, .lane = 0, .pitch = pitch, .velocity = if (on) 100 else 0, .drum = false });
    }
    fn block(p: *Player, table: *const sig.Table) void {
        p.m.process(p.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64, .tuning = table }, 0, 64);
        p.list = .{};
    }
    /// The cycle of what sounds, in hertz.
    fn hertz(p: *Player, table: *const sig.Table) !f64 {
        var x: [64 * 256]f32 = undefined;
        for (0..256) |i| {
            p.block(table);
            for (x[64 * i ..][0..64], p.m.out[0].audio.data[0]) |*to, y| to.* = y[0] + y[1];
        }
        return 48000 / (synth.pitch.find(&x, 48000) orelse return error.NoPitch);
    }
};
fn moved(by: f32) sig.Table {
    var t = sig.Table{ .serial = 5 };
    t.off = @splat(by);
    return t;
}

test "a key that is tuned a half step higher sounds exactly like the next one" {
    const up = moved(1);
    const Case = struct { Module.Kind, ?i32 };
    for ([_]Case{ .{ .voices, null }, .{ .sh101, 1 }, .{ .sh101, 4 }, .{ .mega_parsec, null }, .{ .nimbus, null }, .{ .grain, null } }) |c| {
        var tuned: Player = undefined;
        try tuned.init(c[0], c[1]);
        defer tuned.deinit();
        var plain: Player = undefined;
        try plain.init(c[0], c[1]);
        defer plain.deinit();
        var loud: f32 = 0;
        for (0..300) |i| {
            if (i == 2) {
                tuned.key(60, true);
                plain.key(61, true);
            }
            if (i == 200) {
                tuned.key(60, false);
                plain.key(61, false);
            }
            tuned.block(&up);
            plain.block(&.usual);
            if (c[0] == .voices) {
                try equal(plain.m.out[0].cv.data[0], tuned.m.out[0].cv.data[0]);
                loud = 1;
            } else for (plain.m.out[0].audio.data[0], tuned.m.out[0].audio.data[0]) |a, b| {
                loud = @max(loud, @abs(a[0]));
                try std.testing.expectApproxEqAbs(a[0], b[0], 1e-6);
                try std.testing.expectApproxEqAbs(a[1], b[1], 1e-6);
            }
        }
        try expect(loud > 0.001);
    }
}
test "held keys go along when the tuning changes, and keys without a note stay silent" {
    const Case = struct { Module.Kind, ?i32 };
    for ([_]Case{ .{ .sh101, 1 }, .{ .sh101, 4 }, .{ .reef, null } }) |c| {
        var p: Player = undefined;
        try p.init(c[0], c[1]);
        defer p.deinit();
        for ([_][]const u8{ "DRIFT", "AGE" }) |name| _ = p.m.setNamed(name, 0);
        p.key(69, true);
        for (0..40) |_| p.block(&.usual);
        const before = try p.hertz(&.usual);
        var other = Tuning{ .hz = 432 };
        var table = other.table();
        table.serial = 9;
        for (0..40) |_| p.block(&table);
        const after = try p.hertz(&table);
        try std.testing.expectApproxEqRel(432.0 / 440.0, after / before, 0.0015);
        p.key(69, false);
        for (0..3000) |_| p.block(&table);
        // Only the white keys have a note now.
        try other.keyboard("12\n0\n127\n60\n69\n440\n12\n0\nx\n2\nx\n4\n5\nx\n7\nx\n9\nx\n11");
        table = other.table();
        table.serial = 10;
        p.key(61, true);
        for (0..50) |_| {
            p.block(&table);
            for (p.m.out[0].audio.data[0]) |x| try expect(@abs(x[0]) < 1e-4);
        }
        p.key(61, false);
        p.key(62, true);
        var loud: f32 = 0;
        for (0..50) |_| {
            p.block(&table);
            for (p.m.out[0].audio.data[0]) |x| loud = @max(loud, @abs(x[0]));
        }
        try expect(loud > 0.001);
    }
}
test "Coral Reef takes the scale of the song instead of its own temperament" {
    var p: Player = undefined;
    try p.init(.reef, null);
    defer p.deinit();
    try expect(p.m.setNamed("DRIFT", 0) and p.m.setNamed("TEMPER", 2));
    var t = Tuning{};
    t.choose(.meantone);
    var table = t.table();
    table.serial = 1;
    var found: [2]f64 = undefined;
    for (&found, [_]u7{ 60, 67 }) |*hz, k| {
        p.key(k, true);
        for (0..40) |_| p.block(&table);
        hz.* = try p.hertz(&table);
        p.key(k, false);
        for (0..3000) |_| p.block(&table);
    }
    try std.testing.expectApproxEqAbs(696.578, 1200 * @log2(found[1] / found[0]), 1.5);
}
test "the sampler and the drums keep their pitch, whatever the tuning says" {
    const far = moved(3);
    for ([_]Module.Kind{ .wolf16, .drumskin }) |kind| {
        var a: Player = undefined;
        try a.init(kind, null);
        defer a.deinit();
        var b: Player = undefined;
        try b.init(kind, null);
        defer b.deinit();
        for (0..100) |i| {
            if (i == 1) for ([_]*Player{ &a, &b }) |p| p.key(48, true);
            a.block(&far);
            b.block(&.usual);
            try equal(b.m.out[0].audio.data[0], a.m.out[0].audio.data[0]);
        }
    }
}
test "a song keeps its tuning, undo has the one before, and a song without one is written as it always was" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    {
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try expect(std.mem.find(u8, text, "\"tuning\"") == null and std.mem.find(u8, text, "\"symbiosis\":31") == null);
    }
    s.tuning.choose(.werckmeister);
    s.tuning.hz = 415;
    try s.tuning.keyboard("12\n0\n100\n62\n69\n415\n12\n0\nx\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11");
    Session.Timeline.tell(s);
    try std.testing.expectApproxEqAbs(415, s.engine.tuned.hertz(69), 1e-4);
    try equal(1, s.engine.tuned.serial);
    // The same once more is no news for anybody who plays.
    Session.Timeline.tell(s);
    try equal(1, s.engine.tuned.serial);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.find(u8, text, "\"symbiosis\":31") != null);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    try expect(other.tuning.same(&s.tuning));
    try expect(other.engine.tuned.same(&s.engine.tuned));
    for ([_][2][]const u8{ .{ "\"hz\":415", "\"hz\":0" }, .{ "\"steps\":[", "\"steps\":[1e300," }, .{ "\"first\":0,\"last\":100", "\"first\":101,\"last\":100" }, .{ "\"again\":12", "\"again\":60000" } }) |swap| {
        const bad = try std.mem.replaceOwned(u8, alloc, text, swap[0], swap[1]);
        defer alloc.free(bad);
        try expect(!std.mem.eql(u8, bad, text));
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, bad));
    }
}

test "the plug-ins follow the song, and the song follows whoever else leads" {
    if (Mts.part != .both) return error.SkipZigTest;
    const F = Mts.Fake;
    F.begin();
    defer F.begin();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    // Nothing needs it, so nothing is opened.
    try expect(!s.attune(false) and Mts.state == .asleep and F.clients == 0);
    try expect(s.attune(true) and Mts.state == .alone and F.clients == 1);
    try expect(!s.attune(true));

    // The song leads.
    s.tuning.choose(.just);
    try std.testing.expect(s.attune(false));
    try expect(Mts.state == .leading and F.master and F.clients == 0);
    const table = s.tuning.table();
    for (F.hertz, 0..) |f, k| try std.testing.expectApproxEqRel(table.hertz(@intCast(k)), f, 1e-6);
    try std.testing.expectEqualStrings(s.tuning.name(), std.mem.sliceTo(&F.called, 0));
    try expect(F.period == 2);
    F.clients = 3;
    try expect(s.attune(false) and Mts.listeners == 3);
    // Keys that do not sound, and then all of them again.
    try s.tuning.keyboard("3\n0\n127\n60\n69\n440\n12\n0\nx\n4\n");
    _ = s.attune(false);
    try expect(!F.filtered[60] and F.filtered[61] and !F.filtered[62]);
    s.tuning.straight();
    _ = s.attune(false);
    try expect(!F.filtered[61]);

    // Without a tuning it lets go, and hears the next one.
    s.tuning = .{};
    F.clients = 0;
    try expect(s.attune(true) and Mts.state == .alone and !F.master);
    F.master = true;
    F.hertz[60] = 270;
    F.filtered[61] = true;
    F.called[0..7].* = "Meadow\x00".*;
    try expect(s.attune(true) and Mts.state == .following);
    try std.testing.expectEqualStrings("Meadow", Mts.name());
    try std.testing.expectApproxEqRel(270, s.engine.tuned.hertz(60), 1e-6);
    try expect(!s.engine.tuned.plays(61) and s.engine.tuned.plays(62) and s.engine.tuned.off[69] == 0);
    // The rest of the song may change, and a copy for the export sounds the same.
    Session.Timeline.tell(s);
    try std.testing.expectApproxEqRel(270, s.engine.tuned.hertz(60), 1e-6);
    const copy = try Project.fork(alloc, s, 48000);
    defer copy.destroy();
    try std.testing.expectApproxEqRel(270, copy.engine.tuned.hertz(60), 1e-6);
    // Broken numbers leave the key where it is.
    F.hertz[62] = std.math.nan(f64);
    F.hertz[63] = 0;
    _ = s.attune(true);
    try expect(s.engine.tuned.off[62] == 0 and s.engine.tuned.off[63] == 0);

    // Its own tuning comes first, but the other one keeps the plug-ins until it is sent away.
    s.tuning.choose(.meantone);
    try expect(s.attune(true) and Mts.state == .apart and Mts.resettable());
    try expect(s.engine.tuned.same(&s.tuning.table()));
    Mts.reset();
    try expect(s.attune(true) and Mts.state == .leading and F.resets == 1);

    // The end leaves nothing behind.
    Mts.quit();
    try expect(!F.master and F.clients == 0 and Mts.followed() == null);
    // Without the library nothing changes.
    s.tuning = .{};
}
test "whoever led when it broke down is cleared away" {
    if (Mts.part != .both) return error.SkipZigTest;
    const F = Mts.Fake;
    F.begin();
    defer F.begin();
    var dir = std.testing.tmpDir(.{});
    defer dir.cleanup();
    var buf: [512]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/leader", .{dir.sub_path});
    Mts.memo = .{ .io = std.testing.io, .path = path };
    defer Mts.memo = null;
    var t = Tuning{};
    t.choose(.just);
    _ = Mts.tend(false, &t);
    try expect(Mts.state == .leading);
    var id: [16]u8 = undefined;
    const mine = try dir.dir.readFile(std.testing.io, "leader", &id);
    try std.testing.expectEqual(std.c.getpid(), try std.fmt.parseInt(std.c.pid_t, mine, 10));
    // Somebody who still runs is left alone.
    Mts.state = .asleep;
    _ = Mts.tend(false, &t);
    try expect(Mts.state == .apart and F.resets == 0);
    // No program has this number.
    try dir.dir.writeFile(std.testing.io, .{ .sub_path = "leader", .data = "99999999" });
    Mts.state = .asleep;
    _ = Mts.tend(false, &t);
    try expect(Mts.state == .leading and F.resets == 1);
    // The same while this one runs.
    F.master = false;
    var none = Tuning{};
    _ = Mts.tend(true, &none);
    F.master = true;
    try dir.dir.writeFile(std.testing.io, .{ .sub_path = "leader", .data = "99999999" });
    for (0..40) |_| _ = Mts.tend(true, &none);
    try expect(Mts.state == .alone and F.resets == 2);
    Mts.quit();
    try std.testing.expectError(error.FileNotFound, dir.dir.readFile(std.testing.io, "leader", &id));
}

test "a voice is tuned to the chord that the song has at that place, and to its tuning" {
    var p: Player = undefined;
    try p.init(.nightingale, null);
    defer p.deinit();
    p.in.note_count = 0;
    p.in.count[0] = 1;
    try expect(p.m.setNamed("FOLLOW", 2));
    try expect(p.m.setNamed("GLIDE MS", 0));
    const theory = @import("theory");
    var song = theory.Harmony{ .long = 2 * theory.Harmony.bar };
    // F major, and in the next bar E minor.
    try expect(song.put(0, theory.Chord.read("F").?) and song.put(theory.Harmony.bar, theory.Chord.read("Em").?));
    song.touched();
    var phase: f32 = 0;
    // An A flat lies between A, G and B.
    const hz = 440 * @exp2(@as(f32, 56.1 - 69) / 12);
    for ([_]struct { f64, f32, f64 }{ .{ 0, 0, 57 }, .{ theory.Harmony.bar, 0, 55 }, .{ 0, -0.4, 56.6 } }) |want| {
        var table = sig.Table{};
        table.off[57] = want[1];
        var x: [64 * 256]f32 = undefined;
        for (0..512) |i| {
            for (&p.in.values[0][0]) |*v| {
                phase += hz / 48000;
                phase -= @floor(phase);
                v.* = @splat(0.4 * @sin(std.math.tau * phase) + 0.2 * @sin(2 * std.math.tau * phase + 1));
            }
            p.m.process(p.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = want[0], .increment = 0, .frames = 64, .tuning = &table, .harmony = &song }, 0, 64);
            if (i >= 256) for (x[64 * (i - 256) ..][0..64], p.m.out[0].audio.data[0]) |*to, y| {
                to.* = y[0];
            };
        }
        const got = 48000 / (synth.pitch.find(&x, 48000) orelse return error.NoPitch);
        try std.testing.expectApproxEqAbs(want[2], 69 + 12 * @log2(got / 440), 0.05);
    }
}

test "a key that loses its voice while it is held does not sound again when the voices come back" {
    for ([_]Module.Kind{ .mega_parsec, .nimbus }) |kind| {
        errdefer std.debug.print("{t}\n", .{kind});
        var p: Player = undefined;
        try p.init(kind, 6);
        defer p.deinit();
        for (0..4) |_| p.block(&.usual);
        for ([_]u7{ 48, 55, 60, 64 }) |k| p.key(k, true);
        for (0..60) |_| p.block(&.usual);
        try expect(p.m.setNamed("VOICES", 1));
        for (0..30) |_| p.block(&.usual);
        for ([_]u7{ 48, 55, 60, 64 }) |k| p.key(k, false);
        for (0..30) |_| p.block(&.usual);
        try expect(p.m.setNamed("VOICES", 6));
        // Long enough for every release and every echo to end.
        for (0..9000) |_| p.block(&.usual);
        var loud: f32 = 0;
        for (0..60) |_| {
            p.block(&.usual);
            for (p.m.out[0].audio.data[0]) |y| loud = @max(loud, @abs(y[0]), @abs(y[1]));
        }
        try expect(loud < 0.003);
    }
}
