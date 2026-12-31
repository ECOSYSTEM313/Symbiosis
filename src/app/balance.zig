//! How loud each track is for an ear, and how far its fader would have to move so that
//! all of them are as loud as each other. That is a place to begin a mix from, and no
//! mix: a lead has to stand out, and a shaker does not. So this only says it.
const std = @import("std");
const Session = @import("session.zig");
const Bounce = @import("bounce.zig");
const Label = @import("../rack/label.zig");
const Balance = @This();

/// The fader of a channel, where 100 is 0 dB, and how far up it goes.
const level = 0;
const top = 125;
/// Less than this is no sound, in LUFS.
const least = -70;

pub const Row = struct {
    strip: usize,
    /// As it comes out of its channel now, in LUFS.
    loud: f32,
    /// What its fader is asked to do, in dB.
    by: f32 = 0,
    /// It would take more than it may.
    held: bool = false,
};
rows: [Session.max_strips]Row = undefined,
count: usize = 0,
/// What all are brought to.
goal: f32 = 0,

pub fn slice(b: *const Balance) []const Row {
    return b.rows[0..b.count];
}
/// Renders every track of the song by itself into `folder`, which has to be new, and
/// takes it away again. The song stays as it is.
pub fn of(io: std.Io, alloc: std.mem.Allocator, s: *Session, folder: []const u8) !Balance {
    const kept = s.bounce;
    defer s.bounce = kept;
    s.bounce = .{};
    const o = &s.bounce;
    _ = o.set(.rate, @as(i32, @intFromFloat(s.engine.rate)));
    _ = o.set(.files, @backingInt(Bounce.Options.Files.stems));
    _ = o.set(.stems, @backingInt(Bounce.Options.Stems.tracks));
    _ = o.set(.bits, 32);
    _ = o.set(.tail, 0);
    _ = o.set(.tags, 0);
    _ = o.set(.what, @backingInt(Bounce.Options.What.timeline));
    const place = Bounce.Place{ .folder = folder, .name = "Track" };
    const j = Bounce.create(io, alloc, s, place) catch |e| blk: {
        if (e != error.NothingToExport) return e;
        _ = o.set(.what, @backingInt(Bounce.Options.What.playing));
        break :blk try Bounce.create(io, alloc, s, place);
    };
    defer j.destroy();
    defer std.Io.Dir.cwd().deleteTree(io, folder) catch {};
    j.run();
    if (j.trouble) |e| return e;
    var b = Balance{};
    for (s.strips.items, 0..) |*x, i| {
        // A return or a group has no sound of its own.
        if (x.under != 0 or x.module == x.channel) continue;
        var room: [24]u8 = undefined;
        const head = std.fmt.bufPrint(&room, "Track {d:0>2} ", .{s.nth(i)}) catch unreachable;
        for (j.made.items) |*made| if (std.mem.startsWith(u8, std.fs.path.basename(made.path), head)) {
            if (made.loudness < least) break;
            b.rows[b.count] = .{ .strip = i, .loud = made.loudness };
            b.count += 1;
            break;
        };
    }
    if (b.count == 0) return error.Silent;
    return b;
}
/// How much further up a fader can go, in dB.
fn space(s: *const Session, r: *const Row) f32 {
    const now: f32 = @floatFromInt(@max(1, s.strips.items[r.strip].channel.get(level)));
    return 20 * @log10(top / now);
}
/// Says what each fader would have to do, by `most` dB at the most. Without a goal it is
/// the one in the middle, or somewhat less if the faders of the quiet ones end before.
pub fn aim(b: *Balance, s: *const Session, goal: ?f32, most: f32) void {
    b.goal = goal orelse blk: {
        var all: [Session.max_strips]f32 = undefined;
        for (b.slice(), all[0..b.count]) |r, *x| x.* = r.loud;
        std.mem.sort(f32, all[0..b.count], {}, std.sort.asc(f32));
        const n = b.count;
        const middle = (all[(n - 1) / 2] + all[n / 2]) / 2;
        var low = middle;
        for (b.slice()) |*r| low = @min(low, r.loud + space(s, r));
        break :blk @max(low, middle - most);
    };
    for (b.rows[0..b.count]) |*r| {
        const wanted = b.goal - r.loud;
        r.by = std.math.clamp(wanted, -most, @max(0, @min(most, space(s, r))));
        r.held = @abs(wanted - r.by) > 0.05;
    }
}
/// Where the fader would stand.
pub fn fader(s: *const Session, r: *const Row) f32 {
    const now: f32 = @floatFromInt(s.strips.items[r.strip].channel.get(level));
    return now * std.math.pow(f32, 10, r.by / 20);
}
pub fn tell(b: *const Balance, s: *const Session, w: *std.Io.Writer) !void {
    try w.print("All to {d:.1} LUFS\n   LUFS     by  fader  track\n", .{b.goal});
    for (b.slice()) |*r| {
        var buf: [Label.room + 8]u8 = undefined;
        try w.print("{d:>7.1} {s}{d:>5.1} {d:>6.0}  {s}{s}\n", .{ r.loud, if (r.by < 0) "-" else "+", @abs(r.by), fader(s, r), s.called(r.strip, &buf), if (r.held) "  (it would take more than its fader can do or may do)" else "" });
    }
}

test "tracks that move their faders as asked are as loud as each other" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    const s = try @import("greeting.zig").demo(alloc, 48000);
    defer s.destroy();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Balance", .{tmp.sub_path});
    defer alloc.free(folder);
    var b = try Balance.of(io, alloc, s, folder);
    try std.testing.expect(b.count >= 3);
    // The song is not touched, and nothing is left on the disk.
    try std.testing.expectError(error.FileNotFound, std.Io.Dir.cwd().access(io, folder, .{}));
    b.aim(s, null, 40);
    var far: f32 = 0;
    for (b.slice()) |*r| {
        far = @max(far, @abs(r.by));
        s.strips.items[r.strip].channel.set(level, @intFromFloat(@round(fader(s, r))));
    }
    try std.testing.expect(far > 2);
    const again = try Balance.of(io, alloc, s, folder);
    try std.testing.expectEqual(b.count, again.count);
    for (again.slice()) |*r| {
        errdefer std.debug.print("track {d}: {d:.2} LUFS, not {d:.2}\n", .{ r.strip, r.loud, b.goal });
        try std.testing.expect(@abs(r.loud - b.goal) < 1);
    }
    // No more than what is allowed.
    b.aim(s, null, 1);
    for (b.slice()) |*r| try std.testing.expect(@abs(r.by) <= 1);
}
