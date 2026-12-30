//! Makes one instrument out of many sound files: which keys each of them is for, and for
//! how strong a hand. What a file says about itself counts first, then its name, then
//! what it is heard to play. Main thread only.
const std = @import("std");
const synth = @import("synth");
const Wolf = @import("drums").Wolf16;
const Sound = @import("sound.zig");
const Own = Wolf.Own;
const Zone = Wolf.Zone;

/// What sound files say about themselves, in the chunks that samplers write.
pub const Tag = struct {
    /// The key that plays it as it is, with its cents behind the point.
    root: ?f32 = null,
    keys: ?[2]u7 = null,
    strengths: ?[2]u7 = null,
    /// The first frame and the one after the last.
    loop: ?[2]u32 = null,

    /// A file without any of it, or one that cannot be read, says nothing.
    pub fn read(io: std.Io, path: []const u8) Tag {
        const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch return .{};
        defer file.close(io);
        return look(.{ .io = io, .file = file }) catch .{};
    }
    const Source = struct {
        io: std.Io,
        file: std.Io.File,
        fn get(s: Source, out: []u8, at: u64) !usize {
            return s.file.readPositionalAll(s.io, out, at);
        }
    };
    fn look(from: Source) !Tag {
        var t = Tag{};
        var head: [12]u8 = undefined;
        if (try from.get(&head, 0) < 12) return t;
        const wave = std.mem.eql(u8, head[0..4], "RIFF") and std.mem.eql(u8, head[8..12], "WAVE");
        if (!wave and !(std.mem.eql(u8, head[0..4], "FORM") and std.mem.cutPrefix(u8, head[8..12], "AIF") != null)) return t;
        var marks: [64]struct { id: i16, at: u32 } = undefined;
        var known: usize = 0;
        var ends: ?[2]i16 = null;
        var at: u64 = 12;
        for (0..200) |_| {
            var chunk: [8]u8 = undefined;
            if (try from.get(&chunk, at) < 8) break;
            const size = std.mem.readInt(u32, chunk[4..8], if (wave) .little else .big);
            var room: [2048]u8 = undefined;
            const name = chunk[0..4];
            const wanted = for ([_][]const u8{ "smpl", "inst", "INST", "MARK" }) |w| {
                if (std.mem.eql(u8, name, w)) break true;
            } else false;
            const x = if (wanted) room[0..try from.get(room[0..@min(room.len, size)], at + 8)] else room[0..0];
            if (wave and std.mem.eql(u8, name, "smpl") and x.len >= 36) {
                const key = std.mem.readInt(u32, x[12..16], .little);
                const cents = std.mem.readInt(u32, x[16..20], .little);
                // Many programs write middle C without having listened.
                if (key < 128 and !(key == 60 and cents == 0)) t.root = @as(f32, @floatFromInt(key)) - @as(f32, @floatFromInt(cents)) / 4294967296.0;
                if (std.mem.readInt(u32, x[28..32], .little) > 0 and x.len >= 60) {
                    const a = std.mem.readInt(u32, x[44..48], .little);
                    const b = std.mem.readInt(u32, x[48..52], .little);
                    if (b > a and b < std.math.maxInt(u32)) t.loop = .{ a, b + 1 };
                }
            } else if (wave and std.mem.eql(u8, name, "inst") and x.len >= 7) {
                t.range(x[0], @bitCast(x[1]), x[3..7]);
            } else if (!wave and std.mem.eql(u8, name, "INST") and x.len >= 14) {
                t.range(x[0], @bitCast(x[1]), x[2..6]);
                if (std.mem.readInt(i16, x[8..10], .big) != 0) ends = .{ std.mem.readInt(i16, x[10..12], .big), std.mem.readInt(i16, x[12..14], .big) };
            } else if (!wave and std.mem.eql(u8, name, "MARK") and x.len >= 2) {
                var k: usize = 2;
                for (0..std.mem.readInt(u16, x[0..2], .big)) |_| {
                    if (k + 7 > x.len or known == marks.len) break;
                    marks[known] = .{ .id = std.mem.readInt(i16, x[k..][0..2], .big), .at = std.mem.readInt(u32, x[k + 2 ..][0..4], .big) };
                    known += 1;
                    // The name behind it fills up to an even place.
                    k += 6 + (@as(usize, x[k + 6]) + 2) / 2 * 2;
                }
            }
            at += 8 + @as(u64, size) + size % 2;
        }
        if (ends) |e| {
            var place: [2]?u32 = @splat(null);
            for (marks[0..known]) |m| for (e, &place) |id, *p| if (m.id == id) {
                p.* = m.at;
            };
            if (place[0] != null and place[1] != null and place[1].? > place[0].?) t.loop = .{ place[0].?, place[1].? };
        }
        return t;
    }
    fn range(t: *Tag, key: u8, cents: i8, x: *const [4]u8) void {
        if (key < 128 and (key != 60 or cents != 0) and t.root == null) t.root = @as(f32, @floatFromInt(key)) - @as(f32, @floatFromInt(cents)) / 100;
        for (x) |v| if (v > 127) return;
        // All keys and all strengths is what those write that do not know.
        if (x[0] <= x[1] and x[1] > 0 and (x[0] > 0 or x[1] < 127)) t.keys = .{ @intCast(x[0]), @intCast(x[1]) };
        if (x[2] <= x[3] and x[3] > 0 and (x[2] > 1 or x[3] < 127)) t.strengths = .{ @intCast(@max(1, x[2])), @intCast(x[3]) };
    }
};

/// What a name says. A note has a letter and an octave, with C4 as middle C.
pub const Name = struct {
    note: ?i32 = null,
    /// The last number that could be a key.
    number: ?u7 = null,
    strength: ?u16 = null,
    /// One of several that take turns.
    turn: ?u16 = null,

    pub fn read(name: []const u8) Name {
        var n = Name{};
        var i: usize = 0;
        while (i < name.len) {
            const from = i;
            if (!std.ascii.isAlphanumeric(name[i])) {
                i += 1;
                continue;
            }
            while (i < name.len and (std.ascii.isAlphanumeric(name[i]) or name[i] == '#')) i += 1;
            // Minus one is an octave too: "C-1".
            if (std.mem.cutPrefix(u8, name[i..], "-1")) |rest| if (rest.len == 0 or !std.ascii.isAlphanumeric(rest[0])) if (letter(name[from..i])) |c| {
                n.note = c;
                i += 2;
                continue;
            };
            n.word(name[from..i]);
        }
        return n;
    }
    fn word(n: *Name, w: []const u8) void {
        const digits = std.mem.findAny(u8, w, "0123456789") orelse {
            const marks = [_][]const u8{ "ppp", "pp", "p", "mp", "mf", "f", "ff", "fff" };
            for (marks, 0..) |m, k| if (std.ascii.eqlIgnoreCase(w, m)) {
                n.strength = @intCast(16 * k + 8);
            };
            return;
        };
        const value = std.fmt.parseInt(u16, w[digits..], 10) catch return;
        const before = w[0..digits];
        if (before.len == 0) {
            if (value < 128) n.number = @intCast(value);
            return;
        }
        if (letter(before)) |c| {
            if (value <= 9 and w.len - digits == 1) n.note = 12 * (@as(i32, value) + 1) + c;
            return;
        }
        for ([_][]const u8{ "v", "vel", "velocity", "layer", "dyn" }) |m| if (std.ascii.eqlIgnoreCase(before, m)) {
            n.strength = value;
        };
        for ([_][]const u8{ "rr", "r", "take", "round", "alt" }) |m| if (std.ascii.eqlIgnoreCase(before, m)) {
            n.turn = value;
        };
    }
    /// Half steps above C.
    fn letter(w: []const u8) ?i32 {
        if (w.len == 0 or w.len > 2) return null;
        const base: i32 = switch (std.ascii.toLower(w[0])) {
            'c' => 0,
            'd' => 2,
            'e' => 4,
            'f' => 5,
            'g' => 7,
            'a' => 9,
            'b' => 11,
            else => return null,
        };
        if (w.len == 1) return base;
        return switch (w[1]) {
            '#', 's', 'S' => base + 1,
            'b' => base - 1,
            else => null,
        };
    }
};

/// One file on its way into a pack.
pub const Part = struct {
    own: *Own,
    tag: Tag = .{},
    name: Name = .{},
    /// What it is heard to play, and how loud it is.
    heard: ?f32 = null,
    loud: f32 = 0,

    pub fn listen(own: *Own, tag: Tag) Part {
        var p = Part{ .own = own, .tag = tag, .name = .read(own.name()) };
        const x = own.sample.louder();
        var sum: f64 = 0;
        const some = x[0..@min(x.len, @as(usize, @intFromFloat(own.sample.rate)))];
        for (some) |v| sum += @as(f64, @floatFromInt(v)) * @as(f64, @floatFromInt(v));
        p.loud = @floatCast(@sqrt(sum / @as(f64, @floatFromInt(some.len))));
        const y = own.alloc.alloc(f32, x.len) catch return p;
        defer own.alloc.free(y);
        for (y, x) |*to, v| to.* = @as(f32, @floatFromInt(v)) / 32768;
        if (synth.pitch.find(y, own.sample.rate)) |cycle| p.heard = 69 + 12 * @log2(own.sample.rate / cycle / 440);
        return p;
    }
};

/// Finds the keys and strengths for all of them. `out` has as many as `parts`.
pub fn spread(parts: []const Part, out: []Zone) void {
    const n = parts.len;
    std.debug.assert(out.len == n and n <= Wolf.Pack.most);
    var roots: [Wolf.Pack.most]?f32 = undefined;
    const by = kindOf(parts);
    for (parts, roots[0..n]) |*p, *r| r.* = p.tag.root orelse switch (by) {
        .note => |shift| if (p.name.note) |v| @floatFromInt(std.math.clamp(v + shift, 0, 127)) else p.heard,
        .number => if (p.name.number) |v| @floatFromInt(v) else p.heard,
        .ear => p.heard,
        .none => null,
    };
    // What nobody knows lies on the keys from a low C up, one after the other, as drums do.
    var next: u8 = 36;
    var unknown: [Wolf.Pack.most]bool = @splat(false);
    for (parts, roots[0..n], out, unknown[0..n]) |*p, *r, *z, *u| {
        z.* = .{ .own = p.own };
        if (r.* == null) {
            u.* = true;
            r.* = @floatFromInt(@min(next, 127));
            z.low = @intCast(@min(next, 127));
            z.high = z.low;
            next += 1;
        }
        z.root = std.math.clamp(r.*.?, 0, 127);
    }
    for (parts, out, 0..) |*p, *z, i| {
        const key: u7 = @intFromFloat(@round(z.root));
        // Up to the middle between two neighbors.
        if (p.tag.keys) |k| {
            z.low = k[0];
            z.high = k[1];
        } else if (!unknown[i]) {
            var below: ?u7 = null;
            var above: ?u7 = null;
            for (out, 0..) |*o, k| {
                if (k != i and unknown[k]) continue;
                const other: u7 = @intFromFloat(@round(o.root));
                if (other < key) below = @max(below orelse 0, other);
                if (other > key) above = @min(above orelse 127, other);
            }
            z.low = if (below) |b| @intCast((@as(u8, b) + key) / 2 + 1) else 0;
            z.high = if (above) |a| @intCast((@as(u8, a) + key) / 2) else 127;
        }
    }
    // Those on the same key are for weak and strong hands, or take turns.
    var done: [Wolf.Pack.most]bool = @splat(false);
    for (0..n) |i| {
        if (done[i]) continue;
        const key = @round(out[i].root);
        var same: [Wolf.Pack.most]usize = undefined;
        var count: usize = 0;
        for (i..n) |k| if (!done[k] and @round(out[k].root) == key) {
            same[count] = k;
            count += 1;
            done[k] = true;
        };
        strengthen(parts, out, same[0..count]);
    }
}
fn strengthen(parts: []const Part, out: []Zone, same: []usize) void {
    var told = true;
    var turns = same.len > 1;
    for (same) |k| {
        if (parts[k].tag.strengths) |v| {
            out[k].soft = v[0];
            out[k].loud = v[1];
        } else told = false;
        turns = turns and parts[k].name.turn != null;
    }
    if (told or same.len < 2) return;
    // As the names say, or else as loud as they are. Equal ones share.
    var named = true;
    for (same) |k| named = named and parts[k].name.strength != null;
    if (turns and !named) return;
    const By = struct {
        parts: []const Part,
        named: bool,
        fn of(x: @This(), k: usize) f32 {
            return if (x.named) @floatFromInt(x.parts[k].name.strength.?) else x.parts[k].loud;
        }
        fn less(x: @This(), a: usize, b: usize) bool {
            return x.of(a) < x.of(b);
        }
    };
    const by = By{ .parts = parts, .named = named };
    std.mem.sort(usize, same, by, By.less);
    var levels: usize = 1;
    for (same[1..], same[0 .. same.len - 1]) |b, a| levels += @intFromBool(by.of(b) != by.of(a));
    var level: usize = 0;
    for (same, 0..) |k, i| {
        if (i > 0 and by.of(k) != by.of(same[i - 1])) level += 1;
        out[k].soft = @intCast(1 + level * 127 / levels);
        out[k].loud = @intCast((level + 1) * 127 / levels);
    }
}
const Kind = union(enum) { note: i32, number, ear, none };
/// What can be trusted for all of them. Some call middle C C3, and some C4. What is heard
/// tells which it is.
fn kindOf(parts: []const Part) Kind {
    var notes: usize = 0;
    var numbers: usize = 0;
    var heard: usize = 0;
    var up: usize = 0;
    var differ = false;
    var differ_heard = false;
    for (parts) |*p| {
        if (p.name.note) |v| {
            notes += 1;
            if (p.heard) |h| up += @intFromBool(@round((h - @as(f32, @floatFromInt(v))) / 12) == 1);
        }
        if (p.name.number) |v| {
            numbers += 1;
            differ = differ or v != parts[0].name.number orelse 0;
        }
        if (p.heard) |h| {
            heard += 1;
            differ_heard = differ_heard or @round(h) != @round(parts[0].heard orelse -1);
        }
    }
    const most = parts.len - parts.len / 4;
    if (notes >= most) return .{ .note = if (up * 2 > notes) 12 else 0 };
    if (numbers >= most and differ and fits(parts)) return .number;
    if (heard == parts.len and differ_heard) return .ear;
    return .none;
}
/// Numbers that only count the files are no keys. Where a pitch is heard, they have to
/// be about right.
fn fits(parts: []const Part) bool {
    var right: usize = 0;
    var heard: usize = 0;
    var low: u7 = 127;
    for (parts) |*p| {
        const v = p.name.number orelse continue;
        low = @min(low, v);
        const h = p.heard orelse continue;
        heard += 1;
        right += @intFromBool(@abs(@mod(h - @as(f32, @floatFromInt(v)) + 6, 12) - 6) < 0.8);
    }
    return if (heard * 2 > parts.len) right * 2 > heard else low >= 21;
}

/// Reads all of them. The caller owns the pack. What is no sound is left out.
pub fn make(io: std.Io, alloc: std.mem.Allocator, paths: []const []const u8) !*Wolf.Pack {
    var parts: std.ArrayList(Part) = .empty;
    defer {
        for (parts.items) |p| p.own.destroy();
        parts.deinit(alloc);
    }
    for (paths) |path| {
        if (parts.items.len == Wolf.Pack.most) break;
        const x = Sound.read(io, alloc, path) catch |e| if (e == error.OutOfMemory) return e else continue;
        errdefer x.own.destroy();
        try parts.append(alloc, .listen(x.own, .read(io, path)));
    }
    if (parts.items.len == 0) return error.NotASound;
    var zones: [Wolf.Pack.most]Zone = undefined;
    spread(parts.items, zones[0..parts.items.len]);
    return .create(alloc, zones[0..parts.items.len]);
}
/// A loop that lies in the sound.
pub fn loopOf(tag: Tag, own: *const Own) ?[2]u32 {
    const l = tag.loop orelse return null;
    return if (l[1] <= own.sample.data.len and l[1] > l[0] + 16) l else null;
}

test "the names of files tell the key, the strength and the turn" {
    const equal = std.testing.expectEqual;
    try equal(61, Name.read("Piano_C#4_v2").note.?);
    try equal(2, Name.read("Piano_C#4_v2").strength.?);
    try equal(58, Name.read("Rhodes Bb3 mf rr3").note.?);
    try equal(3, Name.read("Rhodes Bb3 mf rr3").turn.?);
    try equal(72, Name.read("Rhodes Bb3 mf rr3").strength.?);
    try equal(0, Name.read("Sub C-1").note.?);
    try equal(48, Name.read("048-Grand").number.?);
    try equal(null, Name.read("Bass Drum").note);
    try equal(null, Name.read("Ace of Bass").note);
    try equal(null, Name.read("808 Kick").number);
}
fn tone(alloc: std.mem.Allocator, name: []const u8, key: f32, loud: f32) !Part {
    var x: [12000]f32 = undefined;
    const hz = 440 * @exp2((key - 69) / 12);
    for (&x, 0..) |*v, i| {
        const t = @as(f32, @floatFromInt(i)) / 48000 * hz;
        v.* = loud * (@sin(std.math.tau * t) + 0.4 * @sin(2 * std.math.tau * t));
    }
    return .listen(try Own.init(alloc, name, 48000, &x), .{});
}
test "files become zones that meet in the middle, with an octave that is heard and not believed" {
    const alloc = std.testing.allocator;
    const equal = std.testing.expectEqual;
    // This maker calls middle C C3.
    var parts: [4]Part = undefined;
    for (&parts, [_][]const u8{ "Reed C2 soft", "Reed C2 hard", "Reed G2", "Reed C3" }, [_]f32{ 48, 48, 55, 60 }, [_]f32{ 0.1, 0.5, 0.3, 0.3 }) |*p, name, key, loud| p.* = try tone(alloc, name, key, loud);
    defer for (parts) |p| p.own.destroy();
    var out: [4]Zone = undefined;
    spread(&parts, &out);
    for (out, [_]f32{ 48, 48, 55, 60 }) |z, key| try equal(key, z.root);
    for (out, [_][2]u7{ .{ 0, 51 }, .{ 0, 51 }, .{ 52, 57 }, .{ 58, 127 } }) |z, keys| try equal(keys, .{ z.low, z.high });
    try equal([2]u7{ 1, 63 }, .{ out[0].soft, out[0].loud });
    try equal([2]u7{ 64, 127 }, .{ out[1].soft, out[1].loud });
    try equal([2]u7{ 1, 127 }, .{ out[2].soft, out[2].loud });
}
test "sounds that nothing is known about lie on the keys one after the other" {
    const alloc = std.testing.allocator;
    var x: [4000]f32 = undefined;
    var random = std.Random.DefaultPrng.init(3);
    for (&x) |*v| v.* = random.random().float(f32) - 0.5;
    var parts: [3]Part = undefined;
    for (&parts, [_][]const u8{ "Crash", "Door", "Rain 2" }) |*p, name| p.* = .listen(try Own.init(alloc, name, 48000, &x), .{});
    defer for (parts) |p| p.own.destroy();
    var out: [3]Zone = undefined;
    spread(&parts, &out);
    for (out, 36..) |z, key| {
        try std.testing.expectEqual(@as(u7, @intCast(key)), z.low);
        try std.testing.expectEqual(z.low, z.high);
        try std.testing.expectEqual(@as(f32, @floatFromInt(key)), z.root);
    }
}
test "WAV and AIFF files tell their key, their range and their loop" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var file: [44 + 4000 + 8 + 60 + 8 + 8]u8 = undefined;
    Sound.wav(file[0..4044], 48000, 1000);
    const put = struct {
        fn u(out: []u8, at: usize, v: u32) void {
            std.mem.writeInt(u32, out[at..][0..4], v, .little);
        }
    }.u;
    @memset(file[4044..], 0);
    @memcpy(file[4044..4048], "smpl");
    for ([_][2]u32{ .{ 4048, 60 }, .{ 4052 + 12, 45 }, .{ 4052 + 28, 1 }, .{ 4052 + 44, 100 }, .{ 4052 + 48, 899 }, .{ 4, file.len - 8 }, .{ 4116, 7 } }) |w| put(&file, w[0], w[1]);
    @memcpy(file[4112..4116], "inst");
    @memcpy(file[4120..4127], &[_]u8{ 45, 0, 0, 40, 50, 1, 90 });
    try tmp.dir.writeFile(io, .{ .sub_path = "a.wav", .data = &file });
    var buf: [200]u8 = undefined;
    const t = Tag.read(io, try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/a.wav", .{tmp.sub_path}));
    try std.testing.expectEqual(45, t.root.?);
    try std.testing.expectEqual([2]u32{ 100, 900 }, t.loop.?);
    try std.testing.expectEqual([2]u7{ 40, 50 }, t.keys.?);
    try std.testing.expectEqual([2]u7{ 1, 90 }, t.strengths.?);
    // Two marks, of which the second has a name of three letters.
    const aiff = "FORM\x00\x00\x00\x46AIFFMARK\x00\x00\x00\x14\x00\x02\x00\x01\x00\x00\x00\x0a\x00\x00\x00\x02\x00\x00\x02\x00\x03end" ++ "INST\x00\x00\x00\x14\x30\x00\x00\x7f\x01\x7f\x00\x00\x00\x01\x00\x01\x00\x02\x00\x00\x00\x00\x00\x00";
    try tmp.dir.writeFile(io, .{ .sub_path = "b.aif", .data = aiff });
    const a = Tag.read(io, try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/b.aif", .{tmp.sub_path}));
    try std.testing.expectEqual(48, a.root.?);
    try std.testing.expectEqual([2]u32{ 10, 512 }, a.loop.?);
    try std.testing.expectEqual(null, a.keys);
    try std.testing.expectEqual(null, Tag.read(io, "nowhere.wav").loop);
}
