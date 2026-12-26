//! The sounds of English, as the dictionary writes them, and how alike two of them are.
const std = @import("std");

/// In the order of tools/words.py. The vowels come first.
pub const Phone = enum(u6) {
    aa,
    ae,
    ah,
    ao,
    aw,
    ay,
    eh,
    er,
    ey,
    ih,
    iy,
    ow,
    oy,
    uh,
    uw,
    b,
    ch,
    d,
    dh,
    f,
    g,
    hh,
    jh,
    k,
    l,
    m,
    n,
    ng,
    p,
    r,
    s,
    sh,
    t,
    th,
    v,
    w,
    y,
    z,
    zh,

    pub fn vowel(p: Phone) bool {
        return @backingInt(p) <= @backingInt(Phone.uw);
    }
    /// Vowels that English does not leave at the end of a stressed syllable.
    pub fn short(p: Phone) bool {
        return switch (p) {
            .ae, .ah, .eh, .ih, .uh => true,
            else => false,
        };
    }
    /// As a phonetic alphabet writes it. Without what only a special font has.
    pub fn label(p: Phone) []const u8 {
        return @tagName(p);
    }
    fn trait(p: Phone) Trait {
        return traits.getPtrConst(p).*;
    }
};
pub const Stress = enum(u2) { none, first, second, unknown };
pub const Sound = packed struct(u8) {
    phone: Phone,
    stress: Stress = .none,
    pub fn vowel(s: Sound) bool {
        return s.phone.vowel();
    }
};
/// Most sounds of a word, and of one syllable.
pub const longest = 32;

const Manner = enum { stop, affricate, fricative, nasal, liquid, glide, vowel };
/// For a consonant the place from the lips at 0 to the throat at 1, and whether the
/// voice takes part. For a vowel how far the tongue is back, how open the mouth is, and
/// where both go.
const Trait = struct { manner: Manner, place: f32 = 0, voiced: bool = true, open: f32 = 0, round: f32 = 0, to: [2]f32 = .{ 0, 0 } };
const traits = std.enums.EnumArray(Phone, Trait).init(.{
    .aa = v(0.9, 1, 0, 0, 0),
    .ae = v(0.1, 0.85, 0, 0, 0),
    .ah = v(0.6, 0.6, 0, 0, 0),
    .ao = v(1, 0.75, 0.6, 0, 0),
    .aw = v(0.6, 1, 0, 0.4, -0.7),
    .ay = v(0.6, 1, 0, -0.5, -0.7),
    .eh = v(0.15, 0.6, 0, 0, 0),
    .er = v(0.5, 0.5, 0.3, 0, 0),
    .ey = v(0.1, 0.45, 0, -0.1, -0.35),
    .ih = v(0.2, 0.25, 0, 0, 0),
    .iy = v(0, 0, 0, 0, 0),
    .ow = v(0.9, 0.5, 0.8, 0.1, -0.35),
    .oy = v(1, 0.7, 0.7, -0.8, -0.5),
    .uh = v(0.8, 0.25, 0.6, 0, 0),
    .uw = v(0.9, 0, 0.9, 0, 0),
    .b = c(.stop, 0, true),
    .ch = c(.affricate, 0.5, false),
    .d = c(.stop, 0.35, true),
    .dh = c(.fricative, 0.25, true),
    .f = c(.fricative, 0.1, false),
    .g = c(.stop, 0.8, true),
    .hh = c(.fricative, 1, false),
    .jh = c(.affricate, 0.5, true),
    .k = c(.stop, 0.8, false),
    .l = c(.liquid, 0.35, true),
    .m = c(.nasal, 0, true),
    .n = c(.nasal, 0.35, true),
    .ng = c(.nasal, 0.8, true),
    .p = c(.stop, 0, false),
    .r = c(.liquid, 0.5, true),
    .s = c(.fricative, 0.35, false),
    .sh = c(.fricative, 0.5, false),
    .t = c(.stop, 0.35, false),
    .th = c(.fricative, 0.25, false),
    .v = c(.fricative, 0.1, true),
    .w = c(.glide, 0, true),
    .y = c(.glide, 0.6, true),
    .z = c(.fricative, 0.35, true),
    .zh = c(.fricative, 0.5, true),
});
fn v(back: f32, open: f32, round: f32, dx: f32, dy: f32) Trait {
    return .{ .manner = .vowel, .place = back, .open = open, .round = round, .to = .{ dx, dy } };
}
fn c(manner: Manner, place: f32, voiced: bool) Trait {
    return .{ .manner = manner, .place = place, .voiced = voiced };
}
/// From 0 for the same sound to 1 for two that have nothing in common.
pub fn apart(a: Phone, b: Phone) f32 {
    if (a == b) return 0;
    const x = a.trait();
    const y = b.trait();
    if ((x.manner == .vowel) != (y.manner == .vowel)) return 1;
    if (x.manner == .vowel) {
        const sum = 0.7 * @abs(x.place - y.place) + @abs(x.open - y.open) + 0.4 * @abs(x.round - y.round) + 0.5 * (@abs(x.to[0] - y.to[0]) + @abs(x.to[1] - y.to[1]));
        return @min(1, 0.15 + 0.7 * sum);
    }
    const kind: f32 = if (x.manner == y.manner) 0 else if (sonorous(x.manner) == sonorous(y.manner)) 0.3 else 0.65;
    return @min(1, 0.1 + kind + 0.5 * @abs(x.place - y.place) + @as(f32, if (x.voiced != y.voiced) 0.12 else 0));
}
fn sonorous(m: Manner) bool {
    return m == .nasal or m == .liquid or m == .glide;
}
/// How much two rows of sounds differ: the cheapest way to turn one into the other.
pub fn distance(a: []const Sound, b: []const Sound) f32 {
    var row: [longest + 1]f32 = undefined;
    for (0..b.len + 1) |j| row[j] = @as(f32, @floatFromInt(j)) * 0.8;
    for (a, 0..) |p, i| {
        var corner = row[0];
        row[0] = @as(f32, @floatFromInt(i + 1)) * 0.8;
        for (b, 0..) |q, j| {
            const old = row[j + 1];
            row[j + 1] = @min(@min(old, row[j]) + 0.8, corner + apart(p.phone, q.phone));
            corner = old;
        }
    }
    return row[b.len];
}
test "a sound is nearest to itself, and then to its relatives" {
    const expect = std.testing.expect;
    for (std.enums.values(Phone)) |a| for (std.enums.values(Phone)) |b| {
        try expect((apart(a, b) == 0) == (a == b));
        try expect(apart(a, b) == apart(b, a) and apart(a, b) <= 1);
    };
    try expect(apart(.t, .d) < apart(.t, .s) and apart(.t, .s) < apart(.t, .m));
    try expect(apart(.ih, .iy) < apart(.iy, .aa) and apart(.m, .n) < 0.4);
}
