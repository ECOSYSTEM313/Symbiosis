//! Chords by name: C, F#m7b5, Bbmaj9/D. They are read, written, spelled, found in a
//! set of notes, and called what they are in a key, such as V7/ii.
const std = @import("std");
const keys = @import("key.zig");
const Key = keys.Key;
const Name = keys.Name;
const Chord = @This();

root: u4 = 0,
kind: Kind = .major,
/// Another note than the root is the lowest.
bass: ?u4 = null,

/// Projects keep these names.
pub const Kind = enum {
    major,
    minor,
    dim,
    aug,
    sus2,
    sus4,
    fifth,
    six,
    minor_six,
    six_nine,
    minor_six_nine,
    seventh,
    maj7,
    min7,
    half_dim,
    dim7,
    minor_maj7,
    aug7,
    aug_maj7,
    seven_sus4,
    add9,
    minor_add9,
    ninth,
    maj9,
    min9,
    minor_maj9,
    nine_sus4,
    seven_flat9,
    seven_sharp9,
    seven_flat5,
    seven_sharp11,
    seven_flat13,
    altered,
    eleventh,
    min11,
    maj7_sharp11,
    thirteenth,
    maj13,
    min13,
    third,
    minor_third,
    maj11,
};
pub const kinds = std.enums.values(Kind);
/// So many semitones above the root, and which letter counted from that of the root.
pub const Tone = struct { u5, u4 };
const About = struct {
    /// What stands behind the letter, and what else people write there.
    sign: []const u8,
    also: []const []const u8 = &.{},
    says: []const u8,
    tones: []const Tone,
};
pub const about = std.enums.EnumArray(Kind, About).init(.{
    .major = .{ .sign = "", .also = &.{ "maj", "M" }, .says = "Major", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 } } },
    .minor = .{ .sign = "m", .also = &.{ "min", "-", "mi" }, .says = "Minor", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 } } },
    .dim = .{ .sign = "dim", .also = &.{ "o", "mb5" }, .says = "Diminished", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 6, 4 } } },
    .aug = .{ .sign = "aug", .also = &.{ "+", "#5" }, .says = "Augmented", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 8, 4 } } },
    .sus2 = .{ .sign = "sus2", .also = &.{"2"}, .says = "Second for the third", .tones = &.{ .{ 0, 0 }, .{ 2, 1 }, .{ 7, 4 } } },
    .sus4 = .{ .sign = "sus4", .also = &.{ "sus", "4" }, .says = "Fourth for the third", .tones = &.{ .{ 0, 0 }, .{ 5, 3 }, .{ 7, 4 } } },
    .fifth = .{ .sign = "5", .also = &.{"no3"}, .says = "Root and fifth", .tones = &.{ .{ 0, 0 }, .{ 7, 4 } } },
    .third = .{ .sign = "3", .also = &.{ "maj3", "M3", "no5", "(no5)" }, .says = "Root and major third", .tones = &.{ .{ 0, 0 }, .{ 4, 2 } } },
    .minor_third = .{ .sign = "m3", .also = &.{ "min3", "mno5", "m(no5)" }, .says = "Root and minor third", .tones = &.{ .{ 0, 0 }, .{ 3, 2 } } },
    .six = .{ .sign = "6", .also = &.{ "maj6", "M6" }, .says = "Sixth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 9, 5 } } },
    .minor_six = .{ .sign = "m6", .also = &.{ "min6", "-6" }, .says = "Minor sixth", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 9, 5 } } },
    .six_nine = .{ .sign = "6/9", .also = &.{"69"}, .says = "Sixth and ninth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 9, 5 }, .{ 14, 8 } } },
    .minor_six_nine = .{ .sign = "m6/9", .also = &.{"m69"}, .says = "Minor sixth and ninth", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 9, 5 }, .{ 14, 8 } } },
    .seventh = .{ .sign = "7", .also = &.{"dom7"}, .says = "Seventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 } } },
    .maj7 = .{ .sign = "maj7", .also = &.{ "M7", "ma7", "j7" }, .says = "Major seventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 11, 6 } } },
    .min7 = .{ .sign = "m7", .also = &.{ "min7", "-7", "mi7" }, .says = "Minor seventh", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 10, 6 } } },
    .half_dim = .{ .sign = "m7b5", .also = &.{ "min7b5", "-7b5", "h7", "h" }, .says = "Half diminished", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 6, 4 }, .{ 10, 6 } } },
    .dim7 = .{ .sign = "dim7", .also = &.{"o7"}, .says = "Diminished seventh", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 6, 4 }, .{ 9, 6 } } },
    .minor_maj7 = .{ .sign = "mMaj7", .also = &.{ "mM7", "minmaj7", "m(maj7)", "-maj7" }, .says = "Minor with major seventh", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 11, 6 } } },
    .aug7 = .{ .sign = "7#5", .also = &.{ "aug7", "+7", "7+" }, .says = "Augmented seventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 8, 4 }, .{ 10, 6 } } },
    .aug_maj7 = .{ .sign = "maj7#5", .also = &.{ "M7#5", "+maj7", "+M7" }, .says = "Augmented major seventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 8, 4 }, .{ 11, 6 } } },
    .seven_sus4 = .{ .sign = "7sus4", .also = &.{"7sus"}, .says = "Seventh with a fourth", .tones = &.{ .{ 0, 0 }, .{ 5, 3 }, .{ 7, 4 }, .{ 10, 6 } } },
    .add9 = .{ .sign = "add9", .also = &.{"add2"}, .says = "Added ninth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 14, 8 } } },
    .minor_add9 = .{ .sign = "madd9", .also = &.{ "m(add9)", "madd2" }, .says = "Minor with added ninth", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 14, 8 } } },
    .ninth = .{ .sign = "9", .says = "Ninth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 } } },
    .maj9 = .{ .sign = "maj9", .also = &.{"M9"}, .says = "Major ninth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 11, 6 }, .{ 14, 8 } } },
    .min9 = .{ .sign = "m9", .also = &.{ "min9", "-9" }, .says = "Minor ninth", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 } } },
    .minor_maj9 = .{ .sign = "mMaj9", .also = &.{ "mM9", "m(maj9)" }, .says = "Minor ninth with major seventh", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 11, 6 }, .{ 14, 8 } } },
    .nine_sus4 = .{ .sign = "9sus4", .also = &.{"9sus"}, .says = "Ninth with a fourth", .tones = &.{ .{ 0, 0 }, .{ 5, 3 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 } } },
    .seven_flat9 = .{ .sign = "7b9", .also = &.{"7(b9)"}, .says = "Seventh with a flat ninth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 13, 8 } } },
    .seven_sharp9 = .{ .sign = "7#9", .also = &.{"7(#9)"}, .says = "Seventh with a sharp ninth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 15, 8 } } },
    .seven_flat5 = .{ .sign = "7b5", .also = &.{"7(b5)"}, .says = "Seventh with a flat fifth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 6, 4 }, .{ 10, 6 } } },
    .seven_sharp11 = .{ .sign = "7#11", .also = &.{ "7(#11)", "9#11" }, .says = "Seventh with a sharp eleventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 }, .{ 18, 10 } } },
    .seven_flat13 = .{ .sign = "7b13", .also = &.{"7(b13)"}, .says = "Seventh with a flat thirteenth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 20, 12 } } },
    .altered = .{ .sign = "7alt", .also = &.{ "alt", "7#5#9" }, .says = "Altered seventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 8, 4 }, .{ 10, 6 }, .{ 15, 8 } } },
    .eleventh = .{ .sign = "11", .says = "Eleventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 }, .{ 17, 10 } } },
    .maj11 = .{ .sign = "maj11", .also = &.{"M11"}, .says = "Major eleventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 11, 6 }, .{ 14, 8 }, .{ 17, 10 } } },
    .min11 = .{ .sign = "m11", .also = &.{ "min11", "-11" }, .says = "Minor eleventh", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 }, .{ 17, 10 } } },
    .maj7_sharp11 = .{ .sign = "maj7#11", .also = &.{ "M7#11", "maj9#11" }, .says = "Major seventh with a sharp eleventh", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 11, 6 }, .{ 14, 8 }, .{ 18, 10 } } },
    .thirteenth = .{ .sign = "13", .says = "Thirteenth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 }, .{ 17, 10 }, .{ 21, 12 } } },
    .maj13 = .{ .sign = "maj13", .also = &.{"M13"}, .says = "Major thirteenth", .tones = &.{ .{ 0, 0 }, .{ 4, 2 }, .{ 7, 4 }, .{ 11, 6 }, .{ 14, 8 }, .{ 17, 10 }, .{ 21, 12 } } },
    .min13 = .{ .sign = "m13", .also = &.{ "min13", "-13" }, .says = "Minor thirteenth", .tones = &.{ .{ 0, 0 }, .{ 3, 2 }, .{ 7, 4 }, .{ 10, 6 }, .{ 14, 8 }, .{ 17, 10 }, .{ 21, 12 } } },
});
pub const longest = 16;

pub fn tones(c: Chord) []const Tone {
    return about.getPtrConst(c.kind).tones;
}
pub fn same(a: Chord, b: Chord) bool {
    return a.root == b.root and a.kind == b.kind and a.lowest() == b.lowest();
}
pub fn lowest(c: Chord) u4 {
    return c.bass orelse c.root;
}
/// Null means a slash bass outside the chord, zero means root position.
pub fn inversion(c: Chord) ?usize {
    for (c.tones(), 0..) |tone, i| if (up(c.root, tone[0]) == c.lowest()) return i;
    return null;
}
pub fn inverted(c: Chord, offset: i32) Chord {
    if (offset == 0) return c;
    const list = c.tones();
    const n: i32 = @intCast(list.len);
    const start: i32 = @intCast(c.inversion() orelse 0);
    const next: usize = @intCast(@mod(start + @mod(offset, n), n));
    return .{ .root = c.root, .kind = c.kind, .bass = if (next == 0) null else up(c.root, list[next][0]) };
}
/// Step between a third, a triad and progressively higher stacks of thirds.
/// A pedal outside the chord can continue under any of the extensions.
pub fn extended(c: Chord, offset: i32) Chord {
    if (offset == 0) return c;
    const family: [6]Kind = if (c.dark())
        .{ .minor_third, .minor, .min7, .min9, .min11, .min13 }
    else if (c.leads() or c.kind == .seven_sus4 or c.kind == .nine_sus4)
        .{ .third, .major, .seventh, .ninth, .eleventh, .thirteenth }
    else
        .{ .third, .major, .maj7, .maj9, .maj11, .maj13 };
    const step_: i32 = switch (c.kind) {
        .fifth, .third, .minor_third => 0,
        .major, .minor, .dim, .aug, .sus2, .sus4 => 1,
        .six_nine, .minor_six_nine, .add9, .minor_add9, .ninth, .maj9, .min9, .minor_maj9, .nine_sus4, .seven_flat9, .seven_sharp9 => 3,
        .eleventh, .maj11, .min11, .maj7_sharp11, .seven_sharp11 => 4,
        .thirteenth, .maj13, .min13, .seven_flat13 => 5,
        else => 2,
    };
    var next = c;
    const n: i32 = family.len;
    next.kind = family[@intCast(@mod(step_ + @mod(offset, n), n))];
    if (c.inversion() != null and next.inversion() == null) next.bass = null;
    return next;
}
/// Its pitch classes, one bit each, with the bass.
pub fn mask(c: Chord) u12 {
    var bits = bit(c.lowest());
    for (c.tones()) |t| bits |= bit(up(c.root, t[0]));
    return bits;
}
fn bit(class: u4) u12 {
    return @as(u12, 1) << class;
}
pub fn up(class: u4, by: i32) u4 {
    return @intCast(@mod(@as(i32, class) + by, 12));
}
pub fn moved(c: Chord, by: i32) Chord {
    return .{ .root = up(c.root, by), .kind = c.kind, .bass = if (c.bass) |b| up(b, by) else null };
}
/// Whether the third is a small one, or the fifth, where there is no third.
pub fn dark(c: Chord) bool {
    return switch (c.kind) {
        .minor_third, .minor, .dim, .minor_six, .minor_six_nine, .min7, .half_dim, .dim7, .minor_maj7, .minor_add9, .min9, .minor_maj9, .min11, .min13 => true,
        else => false,
    };
}
/// Whether it has the tritone that wants to go on, on a major third.
pub fn leads(c: Chord) bool {
    return switch (c.kind) {
        .seventh, .ninth, .aug7, .seven_flat9, .seven_sharp9, .seven_flat5, .seven_sharp11, .seven_flat13, .altered, .eleventh, .thirteenth => true,
        else => false,
    };
}

/// The name of its root in a key.
pub fn rootName(c: Chord, key: Key) Name {
    // A chord on a note outside of the scale is on a lowered one, unless it leads to
    // the note above it.
    if (key.has(c.root)) return key.spell(c.root, .nowhere);
    const leading = c.kind == .dim or c.kind == .dim7 or c.kind == .half_dim;
    // What comes from the brighter sister of a dark key is called as it is there: a
    // G sharp minor in E minor. Where there are no sharps, a flat is as good.
    if (key.dark() and (leading or c.dark() or key.signature() > 0)) {
        const first = key.name();
        for ((Key{ .tonic = key.tonic }).degrees(), 0..) |by, i| if (up(key.tonic, by) == c.root) {
            const n = Name.near(@intCast((first.step + i) % 7), c.root);
            if (@abs(n.alter) < 2 and (n.alter == 0 or n.step != 2 and n.step != 6 or n.alter < 0)) return n;
        };
    }
    const n = key.spell(c.root, if (leading) .up else .down);
    // A major chord on E flat has fewer signs than one on D sharp.
    if (!leading and n.alter > 0 and !c.dark()) {
        const other = Name.at(n.fifths() - 12);
        if (@abs(other.alter) < 2) return other;
    }
    return n;
}
/// What a pitch class is called while this chord sounds. Its own notes are named
/// after its root, a third for a third, and all others by the key.
pub fn spell(c: Chord, class: u4, key: Key) Name {
    if (key.has(class)) return key.spell(class, .nowhere);
    const root = c.rootName(key);
    for (c.tones()) |t| if (up(c.root, t[0]) == class) {
        const n = Name.near(@intCast((@as(u8, root.step) + t[1]) % 7), class);
        if (@abs(n.alter) < 2) return n;
    };
    return key.spell(class, .nowhere);
}
pub fn text(c: Chord, key: Key, buf: *[longest]u8) []const u8 {
    var w = std.Io.Writer.fixed(buf);
    var small: [4]u8 = undefined;
    w.writeAll(c.rootName(key).text(&small)) catch return "?";
    w.writeAll(about.getPtrConst(c.kind).sign) catch return "?";
    if (c.bass) |b| if (b != c.root) {
        w.writeByte('/') catch return "?";
        w.writeAll(c.spell(b, key).text(&small)) catch return "?";
    };
    return w.buffered();
}
/// Reads a chord as people write it. Null if it is none.
pub fn read(str: []const u8) ?Chord {
    const s = std.mem.trim(u8, str, " \t");
    const root, const n = Name.read(s) orelse return null;
    var c = Chord{ .root = root.class() };
    const rest = s[n..];
    if (kindOf(rest)) |k| {
        c.kind = k;
        return c;
    }
    const slash = std.mem.findScalarLast(u8, rest, '/') orelse return null;
    const low, const m = Name.read(rest[slash + 1 ..]) orelse return null;
    if (m != rest.len - slash - 1) return null;
    c.kind = kindOf(rest[0..slash]) orelse return null;
    c.bass = if (low.class() == c.root) null else low.class();
    return c;
}
fn kindOf(sign: []const u8) ?Kind {
    for (kinds) |k| {
        const a = about.getPtrConst(k);
        if (std.mem.eql(u8, a.sign, sign)) return k;
        for (a.also) |x| if (std.mem.eql(u8, x, sign)) return k;
    }
    return null;
}

/// What a chord is in a key: the step it is on, with a small letter for a small third,
/// or the way to another step, such as V7/ii.
pub fn numeral(c: Chord, key: Key, buf: *[longest]u8) []const u8 {
    var w = std.Io.Writer.fixed(buf);
    write(c, key, &w) catch return "?";
    return w.buffered();
}
fn write(c: Chord, key: Key, w: *std.Io.Writer) !void {
    if (c.target(key)) |to| {
        try w.writeAll(if (c.leads() or c.kind == .major) "V" else "vii");
        try w.writeAll(signOf(c.kind));
        try w.writeByte('/');
        return step(to, key.has(up(to, 3)) and !key.has(up(to, 4)), key, w);
    }
    try step(c.root, c.dark(), key, w);
    try w.writeAll(signOf(c.kind));
}
fn signOf(kind: Kind) []const u8 {
    return switch (kind) {
        .minor => "",
        .dim => "o",
        .dim7 => "o7",
        .half_dim => "h7",
        .aug => "+",
        else => blk: {
            const sign = about.getPtrConst(kind).sign;
            // The small letters say already that it is minor.
            break :blk if (sign.len > 1 and sign[0] == 'm' and sign[1] != 'a') sign[1..] else sign;
        },
    };
}
fn step(root: u4, small: bool, key: Key, w: *std.Io.Writer) !void {
    const roman = [7][]const u8{ "I", "II", "III", "IV", "V", "VI", "VII" };
    // The steps are counted from the major scale, or from the minor one if that is
    // what the key sounds like.
    const list = [2][7]u4{ .{ 0, 2, 4, 5, 7, 9, 11 }, .{ 0, 2, 3, 5, 7, 8, 10 } };
    const usual = &list[@intFromBool(key.dark())];
    const by = up(root, -@as(i32, key.tonic));
    const own = for (usual, 0..) |x, i| {
        if (x == by) break i;
    } else null;
    var n: usize = undefined;
    if (own) |i| n = i else {
        // The raised fourth, and in minor the raised seventh and sixth, or else a lowered one.
        const raised = by == 6 or key.dark() and (by == 11 or by == 9);
        try w.writeByte(if (raised) '#' else 'b');
        n = for (usual, 0..) |x, i| {
            if (@as(i32, x) == @as(i32, by) - @as(i32, if (raised) 1 else -1)) break i;
        } else 0;
    }
    for (roman[n]) |x| try w.writeByte(if (small) std.ascii.toLower(x) else x);
}
/// The step that a chord from outside of the key leads to: a seventh a fifth above it,
/// or a diminished one right below it.
pub fn target(c: Chord, key: Key) ?u4 {
    if (diatonic(c, key)) return null;
    const to = if (c.leads()) up(c.root, 5) else if (c.kind == .major and !key.has(c.up3())) up(c.root, 5) else if (c.kind == .dim7 or c.kind == .dim) up(c.root, 1) else return null;
    // Its root has to be at home, or it is a chord from elsewhere.
    if (to == key.tonic or !key.has(to)) return null;
    if (c.kind == .major and !key.has(c.root)) return null;
    // On this step stands a chord that one can go to.
    return if (key.has(up(to, 7))) to else null;
}
fn up3(c: Chord) u4 {
    return up(c.root, 4);
}
pub fn diatonic(c: Chord, key: Key) bool {
    return c.mask() & ~key.mask() == 0;
}
/// What a chord does in the song.
pub const Role = enum { home, away, back, leads, borrowed, foreign };
pub fn role(c: Chord, key: Key) Role {
    if (!diatonic(c, key)) {
        // The fifth step pulls home in minor too, where its third is not in the scale.
        if (up(c.root, 5) == key.tonic and !c.dark()) return .back;
        if (c.target(key) != null) return .leads;
        const other = Key{ .tonic = key.tonic, .scale = if (key.dark()) Key.major else Key.minor };
        return if (diatonic(c, other)) .borrowed else .foreign;
    }
    return switch (up(c.root, -@as(i32, key.tonic))) {
        0, 3, 4, 9 => .home,
        8 => if (key.dark()) .away else .home,
        7, 11 => .back,
        10 => if (key.dark()) .back else .away,
        else => .away,
    };
}

pub const Match = struct { chord: Chord, score: f32 };
/// The chord that notes make which sound for so long each, by their pitch class. The
/// list is filled with the best ones, one for each root and kind at most.
pub fn find(weights: *const [12]f32, bass: ?u4, key: ?Key, list: []Match) []Match {
    var sum: f32 = 0;
    for (weights) |w| sum += w;
    if (sum <= 0) return list[0..0];
    var n: usize = 0;
    for (0..12) |root| for (kinds) |kind| {
        const c = Chord{ .root = @intCast(root), .kind = kind };
        const x = c.fits(weights, sum, bass, key) orelse continue;
        var i = n;
        while (i > 0 and list[i - 1].score < x) i -= 1;
        if (i == list.len) continue;
        n = @min(n + 1, list.len);
        std.mem.copyBackwards(Match, list[i + 1 .. n], list[i .. n - 1]);
        list[i] = .{ .chord = c, .score = x };
    };
    for (list[0..n]) |*m| if (bass) |b| if (b != m.chord.root and weights[b] > 0) {
        m.chord.bass = b;
    };
    return list[0..n];
}
/// How well it explains the notes, 1 at best. Null if its most important ones are missing.
fn fits(c: Chord, weights: *const [12]f32, sum: f32, bass: ?u4, key: ?Key) ?f32 {
    var in: f32 = 0;
    var missing: f32 = 0;
    const list = c.tones();
    for (list) |t| {
        const w = weights[up(c.root, t[0])] / sum;
        in += w;
        if (w >= 0.02) continue;
        // The fifth is often left out, and the ninth of a big chord too.
        missing += switch (t[1]) {
            0 => 0.35,
            4 => if (t[0] == 7) 0.08 else 0.4,
            8, 10 => if (list.len > 5) 0.12 else 0.3,
            else => 0.4,
        };
    }
    if (missing > 0.5) return null;
    var x = in - missing - 0.02 * @as(f32, @floatFromInt(list.len));
    if (bass) |b| x += if (b == c.root) 0.12 else if (weights[b] > 0 and c.mask() >> b & 1 != 0) 0 else -0.05;
    if (key) |k| {
        if (diatonic(c, k)) x += 0.03;
        if (k.has(c.root)) x += 0.02;
    }
    // Rarer chords have to explain something.
    x -= switch (c.kind) {
        .major, .minor => 0,
        .fifth => 0.06,
        .seventh, .maj7, .min7 => 0.01,
        .sus2, .aug, .dim, .sus4, .add9, .minor_add9 => 0.03,
        .six, .minor_six, .half_dim, .dim7, .ninth, .min9, .maj9 => 0.03,
        else => 0.05,
    };
    return x;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const says = std.testing.expectEqualStrings;
test "extension control grows thirds to thirteenths and keeps a valid inversion" {
    for ([_][6][]const u8{
        .{ "C3", "C", "Cmaj7", "Cmaj9", "Cmaj11", "Cmaj13" },
        .{ "Cm3", "Cm", "Cm7", "Cm9", "Cm11", "Cm13" },
    }) |names| {
        for (names, 0..) |name, step_| {
            const c = read(name).?;
            try equal(step_ + 2, c.tones().len);
            try expect(c.extended(1).same(read(names[(step_ + 1) % names.len]).?));
            try expect(c.extended(-1).same(read(names[(step_ + names.len - 1) % names.len]).?));
        }
    }
    try expect(read("C(no5)").?.same(read("C3").?));
    try expect(read("Cm(no5)").?.same(read("Cm3").?));
    try expect(read("C7/E").?.extended(3).same(read("C13/E").?));
    try expect(read("Cmaj9/D").?.extended(-1).same(read("Cmaj7").?));
    try expect(read("C/F#").?.extended(1).same(read("Cmaj7/F#").?));
}
test "inversions cycle through chord tones in both directions" {
    for (kinds) |kind| {
        const c = Chord{ .root = 11, .kind = kind };
        for (c.tones(), 0..) |tone, i| {
            const x = c.inverted(@intCast(i));
            try equal(i, x.inversion().?);
            try equal(up(c.root, tone[0]), x.lowest());
            try expect(x.inverted(-@as(i32, @intCast(i))).same(c));
            try equal(c.mask(), x.mask());
        }
        try equal(null, c.inverted(@intCast(c.tones().len)).bass);
        try equal(c.tones().len - 1, c.inverted(-1).inversion().?);
    }
    try equal(null, read("C/D").?.inversion());
}
test "every chord is read as it is written" {
    for (0..12) |tonic| for ([_]u6{ Key.major, Key.minor }) |scale| for (0..12) |root| for (kinds) |kind| for (0..12) |bass| {
        const key = Key{ .tonic = @intCast(tonic), .scale = scale };
        const c = Chord{ .root = @intCast(root), .kind = kind, .bass = if (bass == root) null else @intCast(bass) };
        var buf: [longest]u8 = undefined;
        const back = read(c.text(key, &buf)) orelse return error.Unread;
        try expect(back.same(c));
    };
    for ([_][2][]const u8{ .{ "CM7", "Cmaj7" }, .{ "f#-7b5", "F#m7b5" }, .{ " Bb+ ", "Bbaug" }, .{ "G7sus/D", "G7sus4/D" }, .{ "C6/9", "C6/9" }, .{ "C6/9/E", "C6/9/E" }, .{ "Ao7", "Adim7" } }) |x| {
        var buf: [longest]u8 = undefined;
        try says(x[1], read(x[0]).?.text(.{ .tonic = 5 }, &buf));
    }
    for ([_][]const u8{ "", "H", "Cfoo", "C/", "C/X", "Cm7/", "/G", "##" }) |x| try equal(null, read(x));
    // No two kinds have the same sign, or one would be read as the other.
    for (kinds, 0..) |a, i| for (kinds[i + 1 ..]) |b| {
        try expect(!std.mem.eql(u8, about.getPtrConst(a).sign, about.getPtrConst(b).sign));
        for (about.getPtrConst(b).also) |x| try equal(b, kindOf(x).?);
    };
}
test "a chord is spelled by its thirds, whatever the key is" {
    var buf: [longest]u8 = undefined;
    var small: [4]u8 = undefined;
    const c = Key{};
    // E7 in C has a G sharp, and F minor an A flat.
    try says("G#", read("E7").?.spell(8, c).text(&small));
    try says("Ab", read("Fm").?.spell(8, c).text(&small));
    try says("Ab", read("Ab").?.text(c, &buf));
    try says("C#dim7", read("Dbdim7").?.text(c, &buf));
    try says("Eb", read("D#").?.text(.{ .scale = Key.minor }, &buf));
    try says("F#m", read("Gbm").?.text(.{ .tonic = 2 }, &buf));
    // From E major into E minor, and nothing of the kind where flats are at home.
    const e_minor = Key{ .tonic = 4, .scale = Key.minor };
    for ([_][2][]const u8{ .{ "Abm", "G#m" }, .{ "Dbm", "C#m" }, .{ "Ebdim", "D#dim" }, .{ "Ab7", "G#7" }, .{ "F7", "F7" }, .{ "Bbmaj7", "Bbmaj7" } }) |x| try says(x[1], read(x[0]).?.text(e_minor, &buf));
    try says("Bbm", read("A#m").?.text(.{ .tonic = 7, .scale = Key.minor }, &buf));
}
test "a chord says what it is in its key" {
    const c = Key{};
    const a = Key{ .tonic = 9, .scale = Key.minor };
    for ([_]struct { []const u8, Key, []const u8, Role }{
        .{ "C", c, "I", .home },
        .{ "Dm7", c, "ii7", .away },
        .{ "G7", c, "V7", .back },
        .{ "Fmaj7", c, "IVmaj7", .away },
        .{ "Bm7b5", c, "viih7", .back },
        .{ "Bdim", c, "viio", .back },
        .{ "D7", c, "V7/V", .leads },
        .{ "A7", c, "V7/ii", .leads },
        .{ "E", c, "V/vi", .leads },
        .{ "C#dim7", c, "viio7/ii", .leads },
        .{ "Fm", c, "iv", .borrowed },
        .{ "Bb", c, "bVII", .borrowed },
        .{ "Ab", c, "bVI", .borrowed },
        .{ "Db7", c, "bII7", .foreign },
        .{ "Am", a, "i", .home },
        .{ "E7", a, "V7", .back },
        .{ "F", a, "VI", .away },
        .{ "G", a, "VII", .back },
        .{ "C", a, "III", .home },
        .{ "G#dim7", a, "#viio7", .foreign },
    }) |x| {
        var buf: [longest]u8 = undefined;
        const chord = read(x[0]).?;
        try says(x[2], chord.numeral(x[1], &buf));
        try equal(x[3], chord.role(x[1]));
    }
}
test "a chord is found in its notes, in any inversion and without its fifth" {
    var list: [4]Match = undefined;
    for (0..12) |root| for (kinds) |kind| {
        const c = Chord{ .root = @intCast(root), .kind = kind };
        var w: [12]f32 = @splat(0);
        for (c.tones()) |t| w[up(c.root, t[0])] = 1;
        const best = find(&w, c.root, null, &list);
        // Some have a twin with the same notes. The root in the bass decides.
        try equal(c.root, best[0].chord.root);
        try equal(c.mask(), best[0].chord.mask());
    };
    var buf: [longest]u8 = undefined;
    for ([_]struct { []const u8, []const u4 }{ .{ "C/E", &.{ 4, 7, 0 } }, .{ "Dm7", &.{ 2, 5, 0 } }, .{ "G7/B", &.{ 11, 2, 5, 7 } }, .{ "Am", &.{ 9, 0, 4 } }, .{ "C6", &.{ 0, 4, 7, 9 } }, .{ "Am7", &.{ 9, 0, 4, 7 } }, .{ "Fsus4", &.{ 5, 10, 0 } } }) |x| {
        var w: [12]f32 = @splat(0);
        for (x[1]) |p| w[p] += 1;
        try says(x[0], find(&w, x[1][0], .{}, &list)[0].chord.text(.{}, &buf));
    }
    try equal(0, find(&@as([12]f32, @splat(0)), null, null, &list).len);
}
