//! The whole way through the bands and back, without the network: its files are
//! large, and nobody has them just because they have this program. The filters here
//! are of the same kind as its own, and who hears the bands only looks at which
//! band it is.
const std = @import("std");
const Bank = @import("bank.zig");
const Watershed = @import("root.zig");
const Frame = Watershed.Frame;
const Set = Watershed.Set;
const Watch = Watershed.Watch;
const count = Watershed.count;
const testing = std.testing;
const alloc = testing.allocator;

/// Everything below an edge in Hertz, and nothing from a little above it on.
fn low(to: []f32, edge: f64, slope: f64, add: f32) void {
    const middle: isize = @intCast(to.len / 2);
    const reach = @min(middle - 1, @as(isize, @intFromFloat(@ceil(52.0 / 2.285 / (2 * std.math.pi * 2 * slope / Bank.rate) / 2))));
    var i = -reach;
    while (i <= reach) : (i += 1) {
        const x: f64 = @floatFromInt(i);
        const w = 0.5 + 0.5 * @cos(std.math.pi * x / @as(f64, @floatFromInt(reach + 1)));
        const v = if (i == 0) 2 * edge / Bank.rate else @sin(2 * std.math.pi * edge * x / Bank.rate) / (std.math.pi * x);
        to[@intCast(middle + i)] += add * @as(f32, @floatCast(v * w));
    }
}
/// Where a band ends. High ones are wider, as with the network.
fn edgeOf(k: usize) f64 {
    const x = @as(f64, @floatFromInt(k)) / Bank.bands;
    return Bank.rate / 2 * (0.9 * x * x + 0.1 * x);
}
const Rig = struct {
    w: Watershed,
    fn init(judge: Watershed.Judge) !Rig {
        const F = Bank.Filters;
        const in = try alloc.alloc(f32, Bank.bands * F.long_in);
        defer alloc.free(in);
        const out = try alloc.alloc(f32, F.long_out);
        defer alloc.free(out);
        var middle: [Bank.bands]f32 = undefined;
        @memset(in, 0);
        @memset(out, 0);
        for (0..Bank.bands) |k| {
            const row = in[k * F.long_in ..][0..F.long_in];
            const a = edgeOf(k);
            const b = edgeOf(k + 1);
            // Two neighbours have the same slope between them.
            if (k + 1 < Bank.bands) low(row, b, 10 + b / 130, 1) else row[F.long_in / 2] += 1;
            if (k > 0) low(row, a, 10 + a / 130, -1);
            middle[k] = @floatCast((a + b) / 2);
        }
        low(out, 399.5, 28, 1);
        return .{ .w = try .init(alloc, .{ .in = in, .out = out, .middle = &middle }, judge) };
    }
    fn deinit(r: *Rig) void {
        r.w.close();
    }
};
/// Gives each band to one stream, or does what a network should not do.
const Bands = struct {
    /// The first band of each stream after the first one.
    edges: [count - 1]usize = .{ 30, 60, 90 },
    /// Who gets what: bass is low, and the voice is on top.
    who: [count]Watershed.Stream = .{ .bass, .drums, .rest, .voice },
    /// How much of everything the others hear, too.
    shade: f32 = 0,
    heard: std.atomic.Value(u32) = .init(0),
    /// How loud the first piece was.
    level: f64 = 0,
    /// After so many pieces something happens.
    after: u32 = std.math.maxInt(u32),
    then: enum { stop, fail, spoil, confuse } = .fail,
    watch: ?*Watch = null,

    fn judge(b: *Bands) Watershed.Judge {
        return .{ .ctx = b, .hear = hear };
    }
    fn hear(ctx: *const anyopaque, features: []f32, masks: []f32) anyerror!void {
        const b: *Bands = @ptrCast(@alignCast(@constCast(ctx)));
        std.debug.assert(features.len * count == masks.len);
        const n = b.heard.fetchAdd(1, .monotonic);
        if (n == 0) for (features) |x| {
            b.level += @as(f64, x) * x;
        };
        var gains: [count][Bank.bands]f32 = @splat(@splat(b.shade));
        for (0..Bank.bands) |k| {
            const part = for (b.edges, 0..) |e, i| {
                if (k < e) break i;
            } else count - 1;
            gains[@backingInt(b.who[part])][k] = 1;
        }
        if (n >= b.after) switch (b.then) {
            .stop => b.watch.?.enough.store(true, .monotonic),
            .fail => return error.NetworkFailed,
            .spoil => gains[0][64] = std.math.nan(f32),
            .confuse => gains = @splat(@splat(-3)),
        };
        // Lines of the first half of each number, then of the second one.
        for (0..count) |s| for (0..Bank.lines) |l| for (0..Bank.moments) |m| {
            const row = masks[((s * Bank.lines + l) * Bank.moments + m) * Bank.bands ..][0..Bank.bands];
            if (l & 1 == 0) row.* = gains[s] else @memset(row, 0);
        };
    }
};
/// Four tones that swell and fade, one for each stream.
const tones = [count]f64{ 14000, 97, 3000, 7800 };
fn tone(s: usize, second: f64) Frame {
    const swell = 0.2 * (1.1 + @sin(2 * std.math.pi * (0.7 + 0.31 * @as(f64, @floatFromInt(s))) * second));
    const angle = 2 * std.math.pi * tones[s] * second;
    return .{ @floatCast(swell * @sin(angle)), @floatCast(0.6 * swell * @cos(angle)) };
}
fn song(rate: f64, seconds: f64) ![]Frame {
    const x = try alloc.alloc(Frame, @intFromFloat(rate * seconds));
    for (x, 0..) |*y, i| {
        y.* = @splat(0);
        for (0..count) |s| {
            if (tones[s] < rate * 0.45) y.* += tone(s, @as(f64, @floatFromInt(i)) / rate);
        }
    }
    return x;
}
/// How many decibels one is below the other.
fn below(what: f64, whole: f64) f64 {
    return 10 * std.math.log10(@max(what, 1e-30) / whole);
}
fn power(x: Frame) f64 {
    return @as(f64, x[0]) * x[0] + @as(f64, x[1]) * x[1];
}
const Streams = struct {
    all: [count][]Frame,
    fn init(n: usize) !Streams {
        var x: Streams = undefined;
        for (&x.all) |*y| y.* = try alloc.alloc(Frame, n);
        return x;
    }
    fn deinit(x: *Streams) void {
        for (x.all) |y| alloc.free(y);
    }
};

test "the streams are what belongs to them at every rate, at the right place, and together the sound" {
    var bands = Bands{};
    var rig = try Rig.init(bands.judge());
    defer rig.deinit();
    const Case = struct { rate: f64, seconds: f64, from: f64, to: f64 };
    for ([_]Case{
        // The whole of it, with the silence before and after.
        .{ .rate = 48000, .seconds = 5.3, .from = 0, .to = 5.3 },
        .{ .rate = 44100, .seconds = 5.3, .from = 0, .to = 5.3 },
        // Some of the middle, up to the end, and very little.
        .{ .rate = 44100, .seconds = 9, .from = 2.7, .to = 6.1 },
        .{ .rate = 96000, .seconds = 4, .from = 1.2, .to = 4 },
        .{ .rate = 22050, .seconds = 4, .from = 0.4, .to = 3.7 },
        .{ .rate = 48000, .seconds = 3, .from = 1, .to = 1.01 },
    }) |c| {
        const sound = try song(c.rate, c.seconds);
        defer alloc.free(sound);
        const from: usize = @intFromFloat(c.from * c.rate);
        const to = @min(sound.len, @as(usize, @intFromFloat(c.to * c.rate)));
        var out = try Streams.init(to - from);
        defer out.deinit();
        var watch = Watch{};
        const got = try rig.w.run(sound, c.rate, from, &out.all, .full, &watch);
        try testing.expectEqual(1000, watch.share.load(.monotonic));
        var most: f64 = 0;
        var wrong: f64 = 0;
        var all: f64 = 0;
        var bad: [count]f64 = @splat(0);
        var good: [count]f64 = @splat(0);
        // Where the sound begins and ends all at once, that is heard in every band.
        const edge: usize = @intFromFloat(@min(0.1 * c.rate, @as(f64, @floatFromInt(to - from)) / 4));
        for (sound[from..to], 0..) |x, i| {
            var sum: Frame = @splat(0);
            for (out.all) |y| sum += y[i];
            wrong += power(x - sum);
            all += power(x);
            most = @max(most, power(x));
            if (i < edge or i + edge >= to - from) continue;
            for (&bad, &good, out.all, 0..) |*b, *g, y, s| {
                const want = tone(s, @as(f64, @floatFromInt(from + i)) / c.rate);
                b.* += power(y[i] - want);
                g.* += power(want);
            }
        }
        try testing.expect(below(wrong, all) < -130);
        for (0..count) |s| {
            const there = tones[s] < c.rate * 0.45;
            try testing.expectEqual(there, got.contains(@fromBackingInt(@intCast(s))));
            if (there) try testing.expect(below(bad[s], good[s]) < -45);
        }
    }
}
test "what nobody wants by itself stays in the rest, and a shadow is nothing" {
    // There is nothing for the drums, and all hear a little of everything.
    var bands = Bands{ .who = .{ .bass, .bass, .rest, .voice }, .shade = 0.001 };
    var rig = try Rig.init(bands.judge());
    defer rig.deinit();
    const sound = try song(48000, 3);
    defer alloc.free(sound);
    var out = try Streams.init(sound.len);
    defer out.deinit();
    for ([_]Set{ .full, .init(.{ .voice = true, .rest = true }), .init(.{ .voice = true }), .init(.{ .drums = true }), .init(.{ .drums = true, .bass = true }) }, [_]Set{
        .init(.{ .voice = true, .bass = true, .rest = true }),
        .init(.{ .voice = true, .rest = true }),
        .init(.{ .voice = true, .rest = true }),
        .init(.{ .rest = true }),
        .init(.{ .bass = true, .rest = true }),
    }) |wanted, want| {
        var watch = Watch{};
        const got = try rig.w.run(sound, 48000, 0, &out.all, wanted, &watch);
        try testing.expect(got.eql(want));
        var all: f64 = 0;
        var wrong: f64 = 0;
        for (sound, 0..) |x, i| {
            var sum: Frame = @splat(0);
            for (out.all, 0..) |y, s| if (got.contains(@fromBackingInt(@intCast(s)))) {
                sum += y[i];
            };
            wrong += power(x - sum);
            all += power(x);
        }
        try testing.expect(below(wrong, all) < -130);
    }
    // What is soft is there all the same.
    bands.shade = 0.04;
    {
        var watch = Watch{};
        try testing.expect((try rig.w.run(sound, 48000, 0, &out.all, .full, &watch)).eql(.full));
    }
    bands.shade = 0.001;
    // If everything belongs to one, nothing is left for the rest.
    bands.who = @splat(.voice);
    var watch = Watch{};
    try testing.expect((try rig.w.run(sound, 48000, 0, &out.all, .full, &watch)).eql(.init(.{ .voice = true })));
    // Silence has nothing in it.
    @memset(sound, @splat(0));
    try testing.expect((try rig.w.run(sound, 48000, 0, &out.all, .full, &watch)).eql(.empty));
}
test "the network hears a quiet sound as well as a loud one, and the streams are as quiet as it" {
    var bands = Bands{};
    var rig = try Rig.init(bands.judge());
    defer rig.deinit();
    const sound = try song(48000, 3);
    defer alloc.free(sound);
    var out = try Streams.init(sound.len);
    defer out.deinit();
    var watch = Watch{};
    try testing.expect((try rig.w.run(sound, 48000, 0, &out.all, .full, &watch)).eql(.full));
    const level = bands.level;
    var other = try Streams.init(sound.len);
    defer other.deinit();
    const soft = try alloc.alloc(Frame, sound.len);
    defer alloc.free(soft);
    for ([_]f32{ 0.002, 3 }) |gain| {
        for (soft, sound) |*y, x| y.* = x * @as(Frame, @splat(gain));
        bands.heard = .init(0);
        bands.level = 0;
        try testing.expect((try rig.w.run(soft, 48000, 0, &other.all, .full, &watch)).eql(.full));
        try testing.expectApproxEqRel(level, bands.level, 1e-4);
        for (out.all, other.all) |a, b| {
            var all: f64 = 0;
            var wrong: f64 = 0;
            for (a, b) |x, y| {
                all += power(x);
                wrong += power(y / @as(Frame, @splat(gain)) - x);
            }
            try testing.expect(below(wrong, all) < -100);
        }
    }
}
test "it stops when nobody wants it any more, and says so when something is wrong" {
    var watch = Watch{};
    var bands = Bands{ .watch = &watch };
    var rig = try Rig.init(bands.judge());
    defer rig.deinit();
    const sound = try song(48000, 6);
    defer alloc.free(sound);
    var out = try Streams.init(sound.len);
    defer out.deinit();
    bands.after = 1;
    bands.then = .stop;
    try testing.expectError(error.Enough, rig.w.run(sound, 48000, 0, &out.all, .full, &watch));
    try testing.expectEqual(2, bands.heard.load(.monotonic));
    try testing.expect(watch.share.load(.monotonic) < 700);
    watch.enough.store(false, .monotonic);
    bands.then = .fail;
    try testing.expectError(error.NetworkFailed, rig.w.run(sound, 48000, 0, &out.all, .full, &watch));
    for ([_]@TypeOf(bands.then){ .spoil, .confuse }) |then| {
        bands.heard = .init(0);
        bands.then = then;
        try testing.expectError(error.BrokenResult, rig.w.run(sound, 48000, 0, &out.all, .full, &watch));
    }
    // And after all that it still works.
    bands.after = std.math.maxInt(u32);
    try testing.expect((try rig.w.run(sound, 48000, 0, &out.all, .full, &watch)).eql(.full));
}
test "the network is found in the folder that somebody chooses, right inside of it, or around it" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const top = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const one = try std.fs.path.join(a, &.{ top, "One" });
    const two = try std.fs.path.join(a, &.{ top, "Two" });
    try testing.expect(!Watershed.holds(io, "") and !Watershed.holds(io, one));
    try testing.expectEqual(null, try Watershed.find(io, a, one));
    for (Watershed.files, 0..) |name, i| {
        for ([_][]const u8{ one, two }) |folder| {
            const path = try std.fs.path.join(a, &.{ folder, name });
            try std.Io.Dir.cwd().createDirPath(io, std.fs.path.dirname(path).?);
            // The other one is never complete.
            if (i > 0 or folder.ptr == one.ptr) try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = name });
        }
        try testing.expectEqual(i + 1 == Watershed.files.len, Watershed.holds(io, one));
    }
    for ([_][]const u8{ one, top, try std.fs.path.join(a, &.{ one, "mask.mlmodelc" }) }) |chosen| try testing.expectEqualStrings(one, (try Watershed.find(io, a, chosen)).?);
    try testing.expectEqual(null, try Watershed.find(io, a, two));
    // Nobody can tell which of two is meant.
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ two, Watershed.files[0] }), .data = "" });
    try testing.expectEqual(null, try Watershed.find(io, a, top));
    try testing.expectEqualStrings(two, (try Watershed.find(io, a, two)).?);
}
test "a folder without the network, or with another one, is told apart" {
    if (!Watershed.suits()) return error.SkipZigTest;
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const folder = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    try testing.expectError(error.NoNetwork, Watershed.open(io, alloc, folder));
    try testing.expectError(error.NoNetwork, Watershed.open(io, alloc, try std.fs.path.join(a, &.{ folder, "nowhere" })));
    for (Watershed.files, 0..) |name, i| {
        if (std.fs.path.dirname(name)) |d| try tmp.dir.createDirPath(io, d);
        try tmp.dir.writeFile(io, .{ .sub_path = name, .data = "This is no network." });
        if (i + 1 < Watershed.files.len) try testing.expectError(error.NoNetwork, Watershed.look(io, alloc, folder));
    }
    const one = try Watershed.look(io, alloc, folder);
    // What stands before the numbers has to be true.
    const right = "\"up\":{\"dtype\":\"F32\",\"shape\":[12000],\"data_offsets\":[0,48000]},\"f_center\":{\"dtype\":\"F32\",\"shape\":[128],\"data_offsets\":[0,512]}";
    for ([_][]const u8{
        "",
        "{}",
        "{\"w\":7}",
        "{\"w\":{\"dtype\":\"F16\",\"shape\":[128,48000],\"data_offsets\":[0,24576000]}," ++ right ++ "}",
        "{\"w\":{\"dtype\":\"F32\",\"shape\":[128,4800],\"data_offsets\":[0,2457600]}," ++ right ++ "}",
        "{\"w\":{\"dtype\":\"F32\",\"shape\":[128,48000],\"data_offsets\":[24576000,0]}," ++ right ++ "}",
        "{\"w\":{\"dtype\":\"F32\",\"shape\":[128,48000],\"data_offsets\":[18446744073685000000,18446744073709551615]}," ++ right ++ "}",
        "{\"w\":{\"dtype\":\"F32\",\"shape\":[128,48000],\"data_offsets\":[0,24576000]}," ++ right ++ "}",
    }) |head| {
        var long: [8]u8 = undefined;
        std.mem.writeInt(u64, &long, head.len, .little);
        try tmp.dir.writeFile(io, .{ .sub_path = Watershed.files[0], .data = try std.mem.concat(a, u8, &.{ &long, head, "too short" }) });
        try testing.expectError(error.OtherNetwork, Watershed.open(io, alloc, folder));
        try testing.expect(!std.mem.eql(u8, &one, &try Watershed.look(io, alloc, folder)));
    }
}
