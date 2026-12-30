//! The pitches of the keys: a scale, how it lies on the keyboard, and what one key sounds
//! like. Scales and keyboards come from the files of Scala (.scl and .kbm). What comes out
//! is a table, by which instruments go. Without a tuning every key stays exactly where it is.
const std = @import("std");
const Tuning = @This();

/// So many notes a scale may have before it begins again.
pub const most = 512;
pub const keys = 128;
/// In cents above the first note. The last one is where the scale begins again.
steps: [most]f64 = @splat(0),
count: u16 = 0,
/// What the file calls it.
title: [64]u8 = @splat(0),
letters: u8 = 0,
/// The key on which the scale begins.
middle: u7 = 60,
/// This key has this pitch in hertz, whatever the scale says about the others.
key: u7 = 69,
hz: f64 = 440,
/// Which keys are tuned. The others stay as they are.
first: u7 = 0,
last: u7 = 127,
/// Which note of the scale each key has, over and over, or nothing if they simply follow.
/// `none` is a key that does not sound.
map: [keys]u16 = @splat(0),
mapped: u8 = 0,
/// The note of the scale with which the map begins again.
again: u16 = 0,

pub const none = 0xffff;
pub const lowest = 380;
pub const highest = 500;

/// What the instruments go by. The audio thread reads it, and nobody changes it.
pub const Table = struct {
    /// Goes up with every other table, so that held notes notice.
    serial: u32 = 0,
    /// In half steps, how far from its usual pitch each key is.
    off: [keys]f32 = @splat(0),
    /// Keys that do not sound.
    mute: [2]u64 = @splat(0),

    pub const usual = Table{};
    pub fn plays(t: *const Table, k: u7) bool {
        return t.mute[k >> 6] >> @truncate(k) & 1 == 0;
    }
    pub fn silence(t: *Table, k: u7) void {
        t.mute[k >> 6] |= @as(u64, 1) << @truncate(k);
    }
    pub fn hertz(t: *const Table, k: u7) f64 {
        return 440 * @exp2((@as(f64, @floatFromInt(k)) - 69 + t.off[k]) / 12);
    }
    pub fn same(a: *const Table, b: *const Table) bool {
        return std.mem.eql(f32, &a.off, &b.off) and std.meta.eql(a.mute, b.mute);
    }
};

pub fn name(t: *const Tuning) []const u8 {
    return t.title[0..t.letters];
}
pub fn call(t: *Tuning, text: []const u8) void {
    // As many whole letters as there is room for. Files are in ISO 8859-1 or UTF-8.
    const utf = std.unicode.utf8ValidateSlice(text);
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        var buf: [4]u8 = undefined;
        const long: usize = if (utf) std.unicode.utf8ByteSequenceLength(text[i]) catch break else 1;
        const letter = if (utf) text[i..][0..long] else buf[0 .. std.unicode.utf8Encode(text[i], &buf) catch break];
        i += long;
        if (letter[0] < ' ' or letter[0] == 127) continue;
        if (n + letter.len > t.title.len) break;
        @memcpy(t.title[n..][0..letter.len], letter);
        n += letter.len;
    }
    t.letters = @intCast(n);
    @memset(t.title[n..], 0);
}
/// Whether it changes anything.
pub fn on(t: *const Tuning) bool {
    return t.count > 0 or t.hz != 440 or t.key != 69;
}
pub fn same(a: *const Tuning, b: *const Tuning) bool {
    return std.meta.eql(a.*, b.*);
}
/// How many cents this note of the scale is above the first one. It may lie below.
fn cents(t: *const Tuning, note: i32) f64 {
    const n: i32 = if (t.count == 0) 12 else t.count;
    const round = @divFloor(note, n);
    const i: usize = @intCast(@mod(note, n));
    const period = if (t.count == 0) 1200 else t.steps[t.count - 1];
    const inside: f64 = if (i == 0) 0 else if (t.count == 0) 100 * @as(f64, @floatFromInt(i)) else t.steps[i - 1];
    return @as(f64, @floatFromInt(round)) * period + inside;
}
/// How many cents a key is above the first note, or null if it does not sound.
fn place(t: *const Tuning, k: u7) ?f64 {
    const from = @as(i32, k) - t.middle;
    if (t.mapped == 0) return t.cents(from);
    const note = t.map[@intCast(@mod(from, @as(i32, t.mapped)))];
    if (note == none) return null;
    // Without a number of its own the map begins again with the scale, however many
    // notes that has by now.
    const again: i32 = if (t.again != 0) t.again else if (t.count == 0) 12 else t.count;
    return @as(f64, @floatFromInt(@divFloor(from, @as(i32, t.mapped)))) * t.cents(again) + t.cents(note);
}
/// How far the key that has the pitch is above the first note. If the map leaves that key
/// out, it is where the scale would have it without one.
fn anchor(t: *const Tuning) f64 {
    return t.place(t.key) orelse t.cents(@as(i32, t.key) - t.middle);
}
pub fn table(t: *const Tuning) Table {
    var out = Table{};
    if (!t.on() and t.mapped == 0) return out;
    const zero = 6900 + 1200 * @log2(t.hz / 440) - t.anchor();
    for (0..keys) |i| {
        const k: u7 = @intCast(i);
        if (k < t.first or k > t.last) continue;
        const at = t.place(k) orelse {
            out.silence(k);
            continue;
        };
        const off = (zero + at) / 100 - @as(f64, @floatFromInt(i));
        // Nobody hears a millionth of a cent, and whoever sees zero has less to do.
        out.off[i] = if (@abs(off) < 1e-8) 0 else @floatCast(std.math.clamp(off, -200, 200));
    }
    // A key that is left out has the pitch of the one below, for whoever plays it all the same.
    var last_one: ?usize = null;
    for (0..keys) |i| {
        if (out.plays(@intCast(i))) last_one = i else if (last_one) |k| out.off[i] = out.off[k] - @as(f32, @floatFromInt(i - k));
    }
    return out;
}

/// Equal steps, so many in an octave or in any other interval.
pub fn equal(t: *Tuning, n: u16, period: f64) void {
    t.count = @min(@max(1, n), most);
    for (t.steps[0..t.count], 1..) |*x, i| x.* = period * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(t.count));
    @memset(t.steps[t.count..], 0);
}
fn take(t: *Tuning, steps: []const f64) void {
    t.count = @intCast(steps.len);
    @memcpy(t.steps[0..steps.len], steps);
    @memset(t.steps[steps.len..], 0);
}
fn ratio(a: f64, b: f64) f64 {
    return 1200 * @log2(a / b);
}
/// Temperaments and scales out of the books, all worked out here.
pub const Known = enum {
    just,
    pythagoras,
    meantone,
    werckmeister,
    kirnberger,
    vallotti,
    harmonics,
    pierce,
    pub fn title(k: Known) []const u8 {
        return switch (k) {
            .just => "Just intonation",
            .pythagoras => "Pythagorean",
            .meantone => "Quarter-comma meantone",
            .werckmeister => "Werckmeister III",
            .kirnberger => "Kirnberger III",
            .vallotti => "Vallotti",
            .harmonics => "Harmonics 8 to 16",
            .pierce => "Bohlen-Pierce",
        };
    }
    pub fn about(k: Known) []const u8 {
        return switch (k) {
            .just => "Pure thirds and fifths in one key",
            .pythagoras => "Eleven pure fifths, for melodies",
            .meantone => "Pure thirds, for music before 1700",
            .werckmeister => "Every key can be played, each with a color",
            .kirnberger => "One pure third, and fifths that are nearly pure",
            .vallotti => "Six narrow fifths, for baroque music",
            .harmonics => "Eight notes from the row of overtones",
            .pierce => "Thirteen steps in an octave and a fifth",
        };
    }
};
pub fn choose(t: *Tuning, k: Known) void {
    // Twelve notes made of fifths, from three below the first one to eight above it, each
    // one so many cents narrower than a pure one.
    const comma: f64 = 1200 * (12 * @log2(1.5) - 7);
    const third = ratio(81, 80);
    var narrow: [11]f64 = @splat(0);
    var from: i32 = -3;
    switch (k) {
        .just => t.take(&.{ ratio(16, 15), ratio(9, 8), ratio(6, 5), ratio(5, 4), ratio(4, 3), ratio(45, 32), ratio(3, 2), ratio(8, 5), ratio(5, 3), ratio(9, 5), ratio(15, 8), 1200 }),
        .harmonics => t.take(&.{ ratio(9, 8), ratio(10, 8), ratio(11, 8), ratio(12, 8), ratio(13, 8), ratio(14, 8), ratio(15, 8), 1200 }),
        .pierce => t.equal(13, ratio(3, 1)),
        .pythagoras => {},
        .meantone => narrow = @splat(third / 4),
        // Fifths in the order C G D A E B F# C# G# D# A# F.
        .werckmeister => {
            from = 0;
            for ([_]usize{ 0, 1, 2, 5 }) |i| narrow[i] = comma / 4;
        },
        .kirnberger => {
            from = 0;
            for (0..4) |i| narrow[i] = third / 4;
            // What is left of the comma lies between F# and C#.
            narrow[6] = comma - third;
        },
        .vallotti => {
            // F C G D A E B.
            from = -1;
            for (0..6) |i| narrow[i] = comma / 6;
        },
    }
    switch (k) {
        .just, .harmonics, .pierce => {},
        else => {
            var at: [12]f64 = undefined;
            var now: f64 = 0;
            for (&at, 0..) |*x, i| {
                x.* = now;
                if (i < 11) now += ratio(3, 2) - narrow[i];
            }
            const home = at[@intCast(-from)];
            var steps: [12]f64 = undefined;
            for (at, 0..) |x, i| {
                const note: usize = @intCast(@mod((@as(i32, @intCast(i)) + from) * 7, 12));
                steps[(note + 11) % 12] = if (note == 0) 1200 else @mod(x - home, 1200);
            }
            t.take(&steps);
        },
    }
    t.call(k.title());
}

const Lines = struct {
    rest: []const u8,
    /// The next one that is no remark.
    fn next(l: *Lines) ?[]const u8 {
        while (l.rest.len > 0) {
            const end = std.mem.findAny(u8, l.rest, "\r\n") orelse l.rest.len;
            const line = l.rest[0..end];
            l.rest = l.rest[@min(l.rest.len, end + @as(usize, if (std.mem.startsWith(u8, l.rest[end..], "\r\n")) 2 else 1))..];
            if (line.len == 0 or line[0] != '!') return line;
        }
        return null;
    }
    fn word(line: []const u8) ?[]const u8 {
        var it = std.mem.tokenizeAny(u8, line, " \t");
        return it.next();
    }
    fn number(l: *Lines, comptime T: type) !T {
        const text = word(l.next() orelse return error.NoTuning) orelse return error.NoTuning;
        if (T == f64) {
            const x = std.fmt.parseFloat(f64, text) catch return error.NoTuning;
            return if (std.math.isFinite(x)) x else error.NoTuning;
        }
        return std.fmt.parseInt(T, text, 10) catch error.NoTuning;
    }
};
fn pitch(text: []const u8) !f64 {
    if (std.mem.findScalar(u8, text, '.') != null) {
        const x = std.fmt.parseFloat(f64, text) catch return error.NoTuning;
        return if (std.math.isFinite(x) and @abs(x) < 1e6) x else error.NoTuning;
    }
    const slash = std.mem.findScalar(u8, text, '/');
    const a = std.fmt.parseInt(u64, text[0 .. slash orelse text.len], 10) catch return error.NoTuning;
    const b = if (slash) |i| std.fmt.parseInt(u64, text[i + 1 ..], 10) catch return error.NoTuning else 1;
    if (a == 0 or b == 0) return error.NoTuning;
    return ratio(@floatFromInt(a), @floatFromInt(b));
}
/// The scale of a .scl file. The keyboard stays as it is, unless its map does not fit any
/// more. If the file is not good, nothing changes.
pub fn scale(t: *Tuning, text: []const u8) !void {
    var l = Lines{ .rest = if (std.mem.startsWith(u8, text, "\xef\xbb\xbf")) text[3..] else text };
    const title = l.next() orelse return error.NoTuning;
    const n = try l.number(u32);
    if (n > most) return error.ScaleTooLong;
    // With the first note alone there is nothing to play.
    if (n == 0) return error.NoTuning;
    var steps: [most]f64 = undefined;
    for (steps[0..n]) |*x| x.* = try pitch(Lines.word(l.next() orelse return error.NoTuning) orelse return error.NoTuning);
    // One that never gets higher would have all of its keys on a few pitches.
    if (steps[n - 1] == 0) return error.NoTuning;
    t.take(steps[0..n]);
    t.call(std.mem.trim(u8, title, " \t"));
    if (t.letters == 0) t.call("Scala file");
    if (t.mapped > 0) for (t.map[0..t.mapped]) |x| if (x != none and x >= 8 * most) return t.straight();
}
/// Every key has the next note.
pub fn straight(t: *Tuning) void {
    t.mapped = 0;
    t.map = @splat(0);
    t.again = 0;
    t.first = 0;
    t.last = 127;
}
/// The keyboard of a .kbm file: which keys have which notes, and the pitch of one of them.
pub fn keyboard(t: *Tuning, text: []const u8) !void {
    var l = Lines{ .rest = if (std.mem.startsWith(u8, text, "\xef\xbb\xbf")) text[3..] else text };
    const size = try l.number(u32);
    const first = try l.number(u7);
    const last = try l.number(u7);
    const middle = try l.number(u7);
    const key = try l.number(u7);
    const hz = try l.number(f64);
    const again = try l.number(u16);
    if (size > keys) return error.ScaleTooLong;
    if (first > last or !(hz > 1 and hz < 24000) or again >= 8 * most) return error.NoTuning;
    var map: [keys]u16 = @splat(0);
    var sounds = size == 0;
    // What is missing at the end does not sound.
    for (map[0..size]) |*x| {
        x.* = none;
        const word = Lines.word(l.next() orelse continue) orelse continue;
        if (std.ascii.eqlIgnoreCase(word, "x")) continue;
        x.* = std.fmt.parseInt(u16, word, 10) catch return error.NoTuning;
        if (x.* >= 8 * most) return error.NoTuning;
        sounds = true;
    }
    if (!sounds) return error.NoTuning;
    t.first = first;
    t.last = last;
    t.middle = middle;
    t.key = key;
    t.hz = hz;
    t.map = map;
    t.mapped = @intCast(size);
    t.again = again;
}
/// Whether a file or a song could have it. Whatever comes from outside goes through here.
pub fn good(t: *const Tuning) bool {
    if (t.count > most or t.letters > t.title.len or t.mapped > keys or t.first > t.last or !(t.hz > 1 and t.hz < 24000)) return false;
    for (t.steps[0..t.count]) |x| if (!(@abs(x) < 1e6)) return false;
    if (t.count > 0 and t.steps[t.count - 1] == 0) return false;
    for (t.map[0..t.mapped]) |x| if (x != none and x >= 8 * most) return false;
    return t.again < 8 * most and std.unicode.utf8ValidateSlice(t.name());
}

const testing = std.testing;
fn sound(t: *const Tuning, k: u7) f64 {
    return @as(f64, t.table().off[k]) * 100 + 100 * @as(f64, @floatFromInt(k));
}
test "without a tuning every key stays, and another pitch for A moves all of them alike" {
    var t = Tuning{};
    try testing.expect(!t.on() and std.meta.eql(t.table(), Table.usual));
    t.equal(12, 1200);
    for (t.table().off) |x| try testing.expect(@abs(x) < 1e-5);
    t.hz = 432;
    const x = t.table();
    try testing.expectApproxEqAbs(432, x.hertz(69), 1e-4);
    try testing.expectApproxEqAbs(216, x.hertz(57), 1e-4);
    for (x.off) |v| try testing.expectApproxEqAbs(-0.317666, v, 1e-5);
}
test "equal steps and old temperaments have the intervals that books give for them" {
    var t = Tuning{};
    t.equal(19, 1200);
    try testing.expectApproxEqAbs(1200, sound(&t, 79) - sound(&t, 60), 0.001);
    try testing.expectApproxEqAbs(694.737, sound(&t, 71) - sound(&t, 60), 0.001);
    t.equal(12, 1200);
    const Case = struct { Known, [12]f64 };
    for ([_]Case{
        .{ .pythagoras, .{ 0, 113.685, 203.910, 294.135, 407.820, 498.045, 611.730, 701.955, 815.640, 905.865, 996.090, 1109.775 } },
        .{ .meantone, .{ 0, 76.049, 193.157, 310.265, 386.314, 503.422, 579.471, 696.578, 772.627, 889.735, 1006.843, 1082.892 } },
        .{ .werckmeister, .{ 0, 90.225, 192.180, 294.135, 390.225, 498.045, 588.270, 696.090, 792.180, 888.270, 996.090, 1092.180 } },
        .{ .kirnberger, .{ 0, 90.225, 193.157, 294.135, 386.314, 498.045, 590.224, 696.578, 792.180, 889.735, 996.090, 1088.269 } },
        .{ .vallotti, .{ 0, 94.135, 196.090, 298.045, 392.180, 501.955, 592.180, 698.045, 796.090, 894.135, 1000.000, 1090.225 } },
        .{ .just, .{ 0, 111.731, 203.910, 315.641, 386.314, 498.045, 590.224, 701.955, 813.686, 884.359, 1017.596, 1088.269 } },
    }) |c| {
        t.choose(c[0]);
        try testing.expectEqualStrings(c[0].title(), t.name());
        for (c[1], 0..) |want, i| try testing.expectApproxEqAbs(want, sound(&t, @intCast(60 + i)) - sound(&t, 60), 0.002);
        // The A keeps its pitch, and the octaves stay pure.
        try testing.expectApproxEqAbs(440, t.table().hertz(69), 0.0001);
        try testing.expectApproxEqAbs(1200, sound(&t, 48) - sound(&t, 36), 0.001);
    }
    t.choose(.pierce);
    try testing.expectApproxEqAbs(1901.955, sound(&t, 73) - sound(&t, 60), 0.001);
    // The scale can begin on another key.
    t.choose(.just);
    t.middle = 62;
    try testing.expectApproxEqAbs(701.955, sound(&t, 69) - sound(&t, 62), 0.001);
}
test "a file of Scala is read with its remarks, its ratios and its cents, and a bad one changes nothing" {
    var t = Tuning{};
    try t.scale("! meanquar.scl\r\n!\r\n1/4-comma, f\xfcr Orgel\r\n 5\r\n!\r\n 76.04900 cents\r\n 9/8 a whole step\r\n 5/4\r\n 3\r\n 2/1\r\n");
    try testing.expectEqualStrings("1/4-comma, für Orgel", t.name());
    try testing.expectEqual(5, t.count);
    for ([_]f64{ 76.049, 203.910, 386.314, 1901.955, 1200 }, t.steps[0..5]) |a, b| try testing.expectApproxEqAbs(a, b, 0.001);
    try t.scale("\n1\n2147483647/2147483646 x");
    try testing.expectEqualStrings("Scala file", t.name());
    const before = t;
    const long = "a\n1\n" ++ @as([10000]u8, @splat('9'));
    for ([_][]const u8{ "", "only a title", "a\nb", "a\n0\n", "a\n2\n3/2\n", "a\n1\n-3/2\n", "a\n1\n0\n", "a\n1\n1/0\n", "a\n1\nnan.\n", "a\n1\n1/1\n", "a\n1\n\n", "a\n513\n", "a\n99999999999\n", long }) |bad| {
        if (t.scale(bad)) |_| return error.TestUnexpectedResult else |_| {}
        try testing.expect(before.same(&t));
    }
}
test "a keyboard leaves keys out, begins again where it says, and tunes only its own keys" {
    var t = Tuning{};
    t.choose(.pythagoras);
    // White keys only.
    try t.keyboard("! white\n12\n36\n95\n60\n69\n432.5\n12\n! map\n0\nx\n2\nX\n4\n5\nx\n7\nx\n9\nx\n11\n");
    var x = t.table();
    try testing.expectApproxEqAbs(432.5, x.hertz(69), 1e-4);
    for (0..128) |i| {
        const k: u7 = @intCast(i);
        const inside = k >= 36 and k <= 95;
        const white = switch (k % 12) {
            1, 3, 6, 8, 10 => false,
            else => true,
        };
        try testing.expectEqual(!inside or white, x.plays(k));
        if (!inside) try testing.expectEqual(0, x.off[k]);
    }
    // Whoever plays one all the same hears the key below.
    try testing.expectApproxEqAbs(x.hertz(60), x.hertz(61), 1e-3);
    try testing.expectApproxEqAbs(2, x.hertz(72) / x.hertz(60), 1e-6);
    // Seven notes on seven keys, and the map begins again after an octave of the scale.
    try t.keyboard("7 keys\n0\n127\n60\n60\n261.6256\n12\n0\n2\n4\n5\n7\n9\n11");
    x = t.table();
    try testing.expectApproxEqAbs(2, x.hertz(67) / x.hertz(60), 1e-5);
    try testing.expectApproxEqAbs(1.5, x.hertz(64) / x.hertz(60), 1e-5);
    // A map that names no note to begin again with does so with the scale: twelve
    // notes if there is none, and as many as the next one has.
    var plain = Tuning{};
    try plain.keyboard("12\n0\n127\n60\n69\n440\n0\n0\n1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11");
    try testing.expectApproxEqAbs(2, plain.table().hertz(72) / plain.table().hertz(60), 1e-5);
    try testing.expectApproxEqAbs(4, plain.table().hertz(84) / plain.table().hertz(60), 1e-5);
    // What is missing at the end is silent, and a map of no size is a straight one.
    try t.keyboard("3\n0\n127\n60\n60\n261.6256\n12\n0\n2");
    try testing.expect(!t.table().plays(62) and t.table().plays(61));
    try t.keyboard("0\n0\n127\n60\n69\n440\n0\n");
    try testing.expect(t.mapped == 0 and t.table().plays(61));
    const before = t;
    for ([_][]const u8{ "", "12", "1\n0\n127\n60\n69\n440\n12\nx\n", "129\n0\n127\n60\n69\n440\n12\n", "0\n100\n20\n60\n69\n440\n0", "0\n0\n128\n60\n69\n440\n0", "0\n0\n127\n60\n69\n-1\n0", "0\n0\n127\n60\n69\nnan\n0", "1\n0\n127\n60\n69\n440\n12\n-3" }) |bad| {
        if (t.keyboard(bad)) |_| return error.TestUnexpectedResult else |_| {}
        try testing.expect(before.same(&t));
    }
    try testing.expect(t.good());
}
test "files with any bytes at all are refused or good" {
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    const scl = "! a\nname\n 3\n 100.5\n 3/2\n 2/1\n";
    const kbm = "3\n0\n127\n60\n69\n440.0\n3\n0\nx\n2\n";
    for (0..4000) |i| {
        var buf: [64]u8 = undefined;
        const from: []const u8 = if (i % 2 == 0) scl else kbm;
        const n = r.uintAtMost(usize, from.len);
        @memcpy(buf[0..n], from[0..n]);
        if (n > 0) for (0..r.uintAtMost(usize, 3)) |_| {
            buf[r.uintLessThan(usize, n)] = r.int(u8);
        };
        var t = Tuning{};
        if (if (i % 2 == 0) t.scale(buf[0..n]) else t.keyboard(buf[0..n])) |_| try testing.expect(t.good()) else |_| {}
        for (t.table().off) |x| try testing.expect(std.math.isFinite(x));
    }
}
