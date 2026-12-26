//! Keys, and the names of their notes. A name is a letter with sharps or flats, so
//! D sharp and E flat are two names of one pitch, and the key decides which is right.
//! Names are counted along the line of fifths: ... B flat, F, C, G, D ... with C at 0.
const std = @import("std");
const chrono = @import("chrono");

pub const scales = chrono.catalog;
/// Letters from C upwards.
pub const letters = "CDEFGAB";
const naturals = [7]u8{ 0, 2, 4, 5, 7, 9, 11 };
/// Where each letter is on the line of fifths.
const line = [7]i8{ 0, 2, 4, -1, 1, 3, 5 };

pub const Name = struct {
    /// From 0 for C to 6 for B.
    step: u3 = 0,
    /// Sharps, or flats if it is negative.
    alter: i8 = 0,

    pub fn at(place: i32) Name {
        const by_fifths = [7]u3{ 3, 0, 4, 1, 5, 2, 6 };
        return .{ .step = by_fifths[@intCast(@mod(place + 1, 7))], .alter = @intCast(@divFloor(place + 1, 7)) };
    }
    /// The name of a pitch class with this letter, as near as it gets.
    pub fn near(step: u3, wanted: u4) Name {
        const by = @mod(@as(i32, wanted) - naturals[step] + 6, 12) - 6;
        return .{ .step = step, .alter = @intCast(by) };
    }
    pub fn fifths(n: Name) i32 {
        return line[n.step] + 7 * @as(i32, n.alter);
    }
    pub fn class(n: Name) u4 {
        return @intCast(@mod(@as(i32, naturals[n.step]) + n.alter, 12));
    }
    pub fn text(n: Name, buf: *[4]u8) []const u8 {
        buf[0] = letters[n.step];
        const many = @min(3, @abs(n.alter));
        for (buf[1..][0..many]) |*c| c.* = if (n.alter > 0) '#' else 'b';
        return buf[0 .. 1 + many];
    }
    /// Reads a letter with sharps or flats, and says how long that was.
    pub fn read(str: []const u8) ?struct { Name, usize } {
        if (str.len == 0) return null;
        const step = std.mem.findScalar(u8, letters, std.ascii.toUpper(str[0])) orelse return null;
        var n = Name{ .step = @intCast(step) };
        var i: usize = 1;
        while (i < str.len and i < 3) : (i += 1) switch (str[i]) {
            '#' => n.alter += 1,
            'b' => n.alter -= 1,
            else => break,
        };
        return .{ n, i };
    }
};
/// A name in its octave. Its place counts letters upwards, with 28 for middle C.
pub const Spelled = struct {
    name: Name,
    place: i32,
    pub fn of(key: u7, name: Name) Spelled {
        const natural = @as(i32, key) - name.alter;
        return .{ .name = name, .place = @divFloor(natural, 12) * 7 + name.step - 7 };
    }
    pub fn octave(s: Spelled) i32 {
        return @divFloor(s.place, 7);
    }
    /// The pitch of a place with so many sharps. Null if there is no such key.
    pub fn pitch(place: i32, alter: i32) ?u7 {
        const p = (@divFloor(place, 7) + 1) * 12 + naturals[@intCast(@mod(place, 7))] + alter;
        return if (p < 0 or p > 127) null else @intCast(p);
    }
};

pub const Key = struct {
    tonic: u4 = 0,
    /// The number of a scale in the list that the sequencer has as well.
    scale: u6 = 0,

    pub const major = 0;
    pub const minor = 1;

    pub fn mask(k: Key) u12 {
        return std.math.rotl(u12, scales[k.scale].notes.bits, @as(u32, k.tonic));
    }
    pub fn has(k: Key, class: u4) bool {
        return k.mask() >> class & 1 != 0;
    }
    /// Whether the third above the tonic is a small one.
    pub fn dark(k: Key) bool {
        const bits = scales[k.scale].notes.bits;
        return bits >> 3 & 1 != 0 and bits >> 4 & 1 == 0;
    }
    /// How many semitones above the tonic each of the seven letters is. Scales with
    /// more or fewer notes borrow what they lack from the mode that fits them best.
    pub fn degrees(k: Key) [7]u4 {
        var list: [7]u4 = undefined;
        const bits = scales[k.scale].notes.bits;
        if (@popCount(bits) == 7) {
            var n: usize = 0;
            for (0..12) |i| if (bits >> @intCast(i) & 1 != 0) {
                list[n] = @intCast(i);
                n += 1;
            };
            return list;
        }
        const modes = [_][7]u4{ .{ 0, 2, 4, 5, 7, 9, 11 }, .{ 0, 2, 3, 5, 7, 8, 10 }, .{ 0, 2, 4, 5, 7, 9, 10 }, .{ 0, 2, 3, 5, 7, 9, 10 }, .{ 0, 1, 3, 5, 7, 8, 10 }, .{ 0, 2, 4, 6, 7, 9, 11 }, .{ 0, 1, 3, 5, 6, 8, 10 } };
        var most: u32 = 0;
        for (modes) |m| {
            var set: u12 = 0;
            for (m) |i| set |= @as(u12, 1) << i;
            const n: u32 = @popCount(set & bits);
            if (n > most) {
                most = n;
                list = m;
            }
        }
        return list;
    }
    /// The letter of the tonic. The one with fewer sharps and flats in its scale, and
    /// of F sharp and G flat the sharp one for a major key and the flat one for minor.
    pub fn name(k: Key) Name {
        const own = k.degrees();
        var best = Name{};
        var least: u32 = std.math.maxInt(u32);
        for (0..7) |step| {
            const n = Name.near(@intCast(step), k.tonic);
            if (@abs(n.alter) > 1) continue;
            var sum: u32 = 0;
            for (own, 0..) |by, i| sum += @abs(Name.near(@intCast((step + i) % 7), @intCast((@as(u8, k.tonic) + by) % 12)).alter);
            const wanted = if (k.dark()) n.alter < 0 else n.alter > 0;
            if (sum < least or sum == least and wanted) {
                least = sum;
                best = n;
            }
        }
        return best;
    }
    /// The seven notes with their names.
    pub fn names(k: Key) [7]Name {
        const first = k.name();
        var list: [7]Name = undefined;
        for (&list, k.degrees(), 0..) |*n, by, i| n.* = .near(@intCast((@as(usize, first.step) + i) % 7), @intCast((@as(u8, k.tonic) + by) % 12));
        return list;
    }
    /// The signature: so many sharps, or flats if it is negative. For a scale that no
    /// signature has, the one that leaves the fewest notes to be marked.
    pub fn signature(k: Key) i32 {
        const own = k.names();
        var best: i32 = 0;
        var most: i32 = -1;
        var f: i32 = -7;
        while (f <= 7) : (f += 1) {
            var n: i32 = 0;
            for (own) |x| n += @intFromBool(x.alter == signed(f, x.step));
            if (n > most or n == most and @abs(f) < @abs(best)) {
                most = n;
                best = f;
            }
        }
        return best;
    }
    /// What this pitch class is called. A note between those of the scale leads
    /// upwards as a sharp and downwards as a flat, if it is known where it goes.
    pub fn spell(k: Key, class: u4, going: enum { up, down, nowhere }) Name {
        for (k.names()) |n| if (n.class() == class) return n;
        const home = k.name().fifths();
        const low = home - @as(i32, if (k.dark()) 5 else 4);
        var f = low;
        while (@mod(f * 7, 12) != class) f += 1;
        const usual = Name.at(f);
        const other = Name.at(if (usual.alter > 0) f - 12 else f + 12);
        const wants = switch (going) {
            .up => usual.alter < 0,
            .down => usual.alter > 0,
            .nowhere => false,
        };
        const fine = @abs(other.alter) <= 1 and !(other.alter == 1 and (other.step == 2 or other.step == 6)) and !(other.alter == -1 and (other.step == 0 or other.step == 3));
        return if (wants and fine) other else usual;
    }
    pub fn text(k: Key, buf: []u8) []const u8 {
        var small: [4]u8 = undefined;
        return std.fmt.bufPrint(buf, "{s} {s}", .{ k.name().text(&small), scales[k.scale].name }) catch buf[0..0];
    }
};
/// How a signature alters a letter.
pub fn signed(signature: i32, step: u3) i8 {
    const sharps = [7]i32{ 2, 4, 6, 1, 3, 5, 7 };
    const flats = [7]i32{ 6, 4, 2, 7, 5, 3, 1 };
    if (signature > 0) return if (sharps[step] <= signature) 1 else 0;
    return if (flats[step] <= -signature) -1 else 0;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
fn called(tonic: u4, scale: u6) [7][]const u8 {
    const S = struct {
        var room: [7][4]u8 = undefined;
    };
    var list: [7][]const u8 = undefined;
    for ((Key{ .tonic = tonic, .scale = scale }).names(), &S.room, &list) |n, *buf, *t| t.* = n.text(buf);
    return list;
}
test "every key has seven letters, and the usual signature" {
    for ([_]i32{ 0, -5, 2, -3, 4, -1, 6, 1, -4, 3, -2, 5 }, [_]i32{ -3, 4, -1, -6, 1, -4, 3, -2, 5, 0, -5, 2 }, 0..) |bright, dark, tonic| {
        try equal(bright, (Key{ .tonic = @intCast(tonic) }).signature());
        try equal(dark, (Key{ .tonic = @intCast(tonic), .scale = Key.minor }).signature());
    }
    for (0..12) |tonic| for (0..scales.len) |scale| {
        const k = Key{ .tonic = @intCast(tonic), .scale = @intCast(scale) };
        var seen: u7 = 0;
        for (k.names()) |n| {
            seen |= @as(u7, 1) << n.step;
            try expect(@abs(n.alter) <= 2);
        }
        try equal(127, seen);
        try equal(k.tonic, k.names()[0].class());
        try expect(@abs(k.signature()) <= 7);
        // Every note of the scale has its name, whether it is one of seven or not.
        for (0..12) |c| try equal(@as(u4, @intCast(c)), k.spell(@intCast(c), .nowhere).class());
    };
}
test "notes are called what a musician calls them" {
    const e_flat = called(3, Key.major);
    for (e_flat, [_][]const u8{ "Eb", "F", "G", "Ab", "Bb", "C", "D" }) |a, b| try same(b, a);
    // Harmonic minor of A has a G sharp and no sign for it.
    const a_minor = called(9, 7);
    for (a_minor, [_][]const u8{ "A", "B", "C", "D", "E", "F", "G#" }) |a, b| try same(b, a);
    try equal(0, (Key{ .tonic = 9, .scale = 7 }).signature());
    var buf: [4]u8 = undefined;
    const c = Key{};
    try same("F#", c.spell(6, .nowhere).text(&buf));
    try same("Bb", c.spell(10, .nowhere).text(&buf));
    try same("A#", c.spell(10, .up).text(&buf));
    try same("Db", c.spell(1, .down).text(&buf));
    // Nobody writes E sharp or C flat for a passing note.
    try same("F", (Key{ .tonic = 9 }).spell(5, .nowhere).text(&buf));
    const c_minor = Key{ .scale = Key.minor };
    try same("B", c_minor.spell(11, .nowhere).text(&buf));
    try same("Db", c_minor.spell(1, .nowhere).text(&buf));
}
test "a place on the staff and a pitch belong to each other" {
    try equal(28, Spelled.of(60, .{}).place);
    try equal(4, Spelled.of(60, .{}).octave());
    // B sharp below middle C, and the C flat that sounds like the B below it.
    try equal(27, Spelled.of(60, .{ .step = 6, .alter = 1 }).place);
    try equal(28, Spelled.of(59, .{ .step = 0, .alter = -1 }).place);
    for (0..128) |p| for ([_]Key{ .{}, .{ .tonic = 6 }, .{ .tonic = 3, .scale = Key.minor }, .{ .tonic = 1, .scale = 15 } }) |k| {
        const x = Spelled.of(@intCast(p), k.spell(@intCast(p % 12), .nowhere));
        try equal(@as(?u7, @intCast(p)), Spelled.pitch(x.place, x.name.alter));
    };
    try equal(null, Spelled.pitch(-8, 0));
}
