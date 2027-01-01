//! Instruments in the formats of others: what is read from them, and that what is written
//! comes back.
const std = @import("std");
const Instruments = @import("instruments.zig");
const Map = @import("../rack/sample_map.zig");
const Archive = @import("dawproject/archive.zig");
const Own = Map.Own;
const testing = std.testing;
const expect = testing.expect;
const equal = testing.expectEqual;
const io = testing.io;
const a = testing.allocator;

/// A folder that goes away again, with files and paths in it.
const Place = struct {
    tmp: testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    fn init() Place {
        return .{ .tmp = testing.tmpDir(.{}), .arena = .init(a) };
    }
    fn deinit(p: *Place) void {
        p.arena.deinit();
        p.tmp.cleanup();
    }
    fn path(p: *Place, name: []const u8) ![]const u8 {
        return std.fmt.allocPrint(p.arena.allocator(), ".zig-cache/tmp/{s}/{s}", .{ p.tmp.sub_path, name });
    }
    fn put(p: *Place, name: []const u8, data: []const u8) ![]const u8 {
        if (std.fs.path.dirname(name)) |d| try p.tmp.dir.createDirPath(io, d);
        try p.tmp.dir.writeFile(io, .{ .sub_path = name, .data = data });
        return p.path(name);
    }
    /// A wave whose first frame tells which one it is.
    fn sound(p: *Place, name: []const u8, mark: f32) !void {
        const own = try tone(mark, false);
        defer own.destroy();
        _ = try p.put(name, try Instruments.wav(p.arena.allocator(), own));
    }
};
fn tone(mark: f32, wide: bool) !*Own {
    var x: [4000]f32 = undefined;
    var y: [4000]f32 = undefined;
    for (&x, &y, 0..) |*l, *r, i| {
        l.* = 0.5 * @sin(@as(f32, @floatFromInt(i)) * 0.1);
        r.* = if (wide) -l.* else l.*;
    }
    x[0] = mark;
    y[0] = mark;
    return Own.light(a, "Tone", 44100, &x, &y);
}
fn markOf(z: *const Map.Zone) f32 {
    return @as(f32, @floatFromInt(z.own.sample.clean[0])) / 32768;
}
fn setting(f: *const Instruments.Found, name: []const u8) ?i32 {
    for (f.settings[0..f.count]) |s| if (std.mem.eql(u8, s.name, name)) return s.value;
    return null;
}

test "an SFZ says where its sounds lie, with what it defines, includes and leaves to other levels" {
    var p = Place.init();
    defer p.deinit();
    try p.sound("Sounds/Low one.wav", 0.1);
    try p.sound("Sounds/high.wav", 0.2);
    try p.sound("Sounds/hard.wav", 0.3);
    _ = try p.put("parts/more.txt", "<region> sample=$HIGH lokey=c4 hikey=127 pitch_keycenter=C#5 tune=-30 offset=10 end=2999 loop_mode=loop_continuous loop_start=1000 loop_end=1999\n");
    const path = try p.put("My piano.sfz",
        \\/* A comment over
        \\ two lines sample=no.wav */
        \\<control> default_path=Sounds\ // the folder
        \\#define $HIGH high.wav
        \\#define $HI wrong
        \\<global> ampeg_release=0.5 ampeg_attack=0.01 cutoff=2000 amp_veltrack=70
        \\<group> volume=-6 hivel=100
        \\<region> sample=Low one.wav lokey=0 hikey=59 pitch_keycenter=48 pan=-50
        \\#include "parts\more.txt"
        \\<group>
        \\<region> sample=hard.wav key=50 lovel=101 transpose=12
        \\<region> sample=Low one.wav trigger=release
        \\<region> sample=*sine key=3
        \\<region> sample=gone.wav key=4
        \\<region> sample=hard.wav key=5 locc64=64
    );
    var f = try Instruments.read(io, a, path);
    defer f.map.destroy();
    const z = f.map.zones;
    try equal(3, z.len);
    try expect(z[0].low == 0 and z[0].high == 59 and z[0].root == 48 and z[0].soft == 1 and z[0].loud == 100);
    try expect(z[0].gain == -6 and z[0].pan == -0.5 and z[0].loop == null);
    try testing.expectApproxEqAbs(0.1, markOf(&z[0]), 0.001);
    try expect(z[1].low == 60 and z[1].high == 127 and z[1].from == 10 and z[1].to == 3000);
    try testing.expectApproxEqAbs(73.3, z[1].root, 0.001);
    try equal([2]u32{ 1000, 2000 }, z[1].loop.?);
    try testing.expectApproxEqAbs(0.2, markOf(&z[1]), 0.001);
    try expect(z[2].low == 50 and z[2].high == 50 and z[2].root == 38 and z[2].soft == 101 and z[2].gain == 0);
    for (z) |x| try equal(0, x.layer);
    try expect(f.releases == 1 and f.others == 1 and f.missing == 1);
    try equal(500, setting(&f, "RELEASE").?);
    try equal(10, setting(&f, "ATTACK").?);
    try equal(2000, setting(&f, "CUTOFF").?);
    try equal(70, setting(&f, "TOUCH").?);
    var buf: [200]u8 = undefined;
    try expect(std.mem.find(u8, f.tell(&buf), "1 files are missing") != null);
}

test "sounds that take turns stay in one layer, sounds on the same keys lie over each other, and of the ways to play the first counts" {
    var p = Place.init();
    defer p.deinit();
    for ([_][]const u8{ "1.wav", "2.wav", "3.wav" }, [_]f32{ 0.1, 0.2, 0.3 }) |n, m| try p.sound(n, m);
    var f = try Instruments.read(io, a, try p.put("a.sfz",
        \\<global> sw_lokey=24 sw_hikey=25 sw_default=25
        \\<group> sw_last=24 <region> sample=1.wav
        \\<group> sw_last=25 seq_length=2
        \\<region> sample=1.wav seq_position=1
        \\<region> sample=2.wav seq_position=2
        \\<group> sw_last=25
        \\<region> sample=3.wav
        \\<region> sample=3.wav tune=7
    ));
    defer f.map.destroy();
    const z = f.map.zones;
    try expect(z.len == 4 and f.others == 1);
    for (z, [_]u2{ 0, 0, 1, 2 }, 0..) |x, want, i| {
        errdefer std.debug.print("zone {d} in layer {d}\n", .{ i, x.layer });
        try equal(want, x.layer);
    }
    // One file is in memory once, however often it is named.
    try expect(z[2].own == z[3].own);
    try expect(f.map.find(60, 100, 0, 0).?.own != f.map.find(60, 100, 1, 0).?.own);
}

test "an instrument comes back from both formats as it was" {
    var p = Place.init();
    defer p.deinit();
    const one = try tone(0.1, false);
    defer one.destroy();
    const two = try tone(0.2, true);
    defer two.destroy();
    const map = try Map.create(a, &.{
        .{ .own = one, .low = 0, .high = 59, .root = 48.25, .loop = .{ 1000, 2000 }, .gain = -3 },
        .{ .own = two, .low = 60, .high = 127, .loud = 90, .root = 72, .from = 5, .to = 3500 },
        .{ .own = one, .low = 60, .high = 127, .soft = 91, .root = 60, .fixed = true },
        .{ .own = two, .low = 60, .high = 127, .soft = 91, .root = 60 },
    });
    defer map.destroy();
    for ([_][]const u8{ "Back & forth.sfz", "Back & forth.multisample" }) |name| {
        errdefer std.debug.print("{s}\n", .{name});
        const path = try p.path(name);
        try Instruments.write(io, a, map, path);
        var f = try Instruments.read(io, a, path);
        defer f.map.destroy();
        try equal(4, f.map.zones.len);
        for (f.map.zones, map.zones) |x, y| {
            try expect(x.low == y.low and x.high == y.high and x.soft == y.soft and x.loud == y.loud and x.layer == y.layer);
            try expect(x.from == y.from and x.to == y.to and x.fixed == y.fixed);
            try equal(y.loop, x.loop);
            try testing.expectApproxEqAbs(y.root, x.root, 0.006);
            try testing.expectApproxEqAbs(y.gain, x.gain, 0.01);
            try testing.expectEqualSlices(i16, y.own.sample.clean, x.own.sample.clean);
            try equal(y.own.right != null, x.own.right != null);
            if (y.own.right) |r| try testing.expectEqualSlices(i16, r.sample.clean, x.own.right.?.sample.clean);
        }
        try expect(f.map.zones[0].own == f.map.zones[2].own);
    }
    // What is there already is not written over.
    try testing.expectError(error.FolderThere, Instruments.write(io, a, map, try p.path("Back & forth.sfz")));
}

test "broken instruments are refused with a reason" {
    var p = Place.init();
    defer p.deinit();
    try p.sound("1.wav", 0.1);
    for ([_]struct { []const u8, []const u8, anyerror }{
        .{ "empty.sfz", "", error.EmptyInstrument },
        .{ "round.sfz", "#include \"round.sfz\"", error.BadInstrument },
        .{ "gone.sfz", "<region> sample=nowhere.wav", error.SoundsMissing },
        .{ "a.multisample", "not a zip", error.BadInstrument },
    }) |x| try testing.expectError(x[2], Instruments.read(io, a, try p.put(x[0], x[1])));
    // Numbers beyond all reason do no harm.
    const wild = try p.put("wild.sfz", "<region> sample=1.wav lokey=-1e30 hikey=99999999999999 tune=1e300 offset=1e20 end=-0.5 loop_start=9e9 loop_end=1 pan=nan volume=inf pitch_keycenter=H9 <region sample= = =\n<region> sample=1.wav volume=1e9 tune=99999 offset=3999999999 loop_start=3999999999 loop_end=4 pan=5000");
    if (Instruments.read(io, a, wild)) |found| found.map.destroy() else |e| try equal(error.EmptyInstrument, e);
    const path = try p.path("b.multisample");
    for ([_][]const u8{ "<multisample/>", "<other/>", "<multisample><sample file=\"x.wav\"/></multisample>", "<multisample><sample file=\"x.wav\"><key root=\"x\"/></sample></multisample>", "<multisample><sample></multisample>", "<multisample a=\"&nope;\"/>", "<multisample a", "<!DOCTYPE x><multisample/>", "<multisample><!-- <sample> --></multisample>" }, [_]anyerror{ error.EmptyInstrument, error.BadInstrument, error.SoundsMissing, error.BadInstrument, error.BadInstrument, error.BadInstrument, error.BadInstrument, error.BadInstrument, error.EmptyInstrument }) |text, want| {
        try Archive.write(io, a, path, &.{.{ .name = "multisample.xml", .data = text }});
        try testing.expectError(want, Instruments.read(io, a, path));
    }
}

test "too many strengths become fewer, and those that stay cover all of them" {
    var p = Place.init();
    defer p.deinit();
    try p.sound("1.wav", 0.1);
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(a);
    for (0..88) |k| for (0..16) |v| try text.print(a, "<region> sample=1.wav key={d} lovel={d} hivel={d}\n", .{ 21 + k, v * 8, v * 8 + 7 });
    var f = try Instruments.read(io, a, try p.put("big.sfz", text.items));
    defer f.map.destroy();
    try expect(f.map.zones.len <= Map.most and f.map.zones.len >= 88 * 4 and f.strengths > 0);
    for (1..128) |v| {
        var n: usize = 0;
        for (f.map.zones) |*z| n += @intFromBool(z.has(60, @intCast(v)));
        try equal(1, n);
    }
}
