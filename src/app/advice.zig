//! What differs between a mix and a reference, as sentences with numbers. Fixed rules
//! work this out, so that every number in it can be trusted. It changes nothing.
const std = @import("std");
const Profile = @import("profile.zig");

/// The parts that an export by roles gives, in its order.
pub const Part = enum { voice, drums, bass, rest };
pub const parts = std.enums.values(Part).len;
const part_words = [parts][]const u8{ "voice", "drums", "bass", "other instruments" };
/// A recording and its parts.
pub const Side = struct {
    whole: Profile = .{},
    part: [parts]?Profile = @splat(null),
    /// What the loudness of a part is held against, if it is not that of the whole.
    /// The parts of a mix are rendered before its master.
    base: ?f32 = null,
};
pub const most = 12;
/// What a finding is about. These words go into the mix report.
pub const Kind = enum { loudness, peaks, punch, movement, tone, width, phase, missing_part, part_level, part_tone };
/// The same as numbers, for whoever words it anew.
pub const About = struct {
    kind: Kind,
    part: ?Part = null,
    /// Which region or which range of width.
    band: u8 = 0,
    mine: f32 = 0,
    theirs: f32 = 0,
};
pub const Finding = struct {
    pub const room = 160;
    text: [room]u8 = undefined,
    len: u8 = 0,
    /// 1 where it begins to be worth a look, and higher the further apart they are.
    weight: f32 = 0,
    /// The part that it is about, or null for the whole.
    part: ?Part = null,
    about: About = .{ .kind = .loudness },

    pub fn words(f: *const Finding) []const u8 {
        return f.text[0..f.len];
    }
};
pub const Findings = struct {
    all: [most]Finding = undefined,
    count: usize = 0,

    pub fn slice(f: *const Findings) []const Finding {
        return f.all[0..f.count];
    }
    /// Keeps the ones that weigh most, the heaviest first.
    fn add(f: *Findings, about: About, weight: f32, comptime shape: []const u8, args: anytype) void {
        var x = Finding{ .weight = weight, .part = about.part, .about = about };
        x.len = @intCast((std.fmt.bufPrint(&x.text, shape, args) catch return).len);
        var at: usize = f.count;
        while (at > 0 and f.all[at - 1].weight < weight) at -= 1;
        if (at == most) return;
        f.count = @min(f.count + 1, most);
        std.mem.copyBackwards(Finding, f.all[at + 1 .. f.count], f.all[at .. f.count - 1]);
        f.all[at] = x;
    }
};
const region_words = [Profile.regions][]const u8{ "below 60 Hz", "between 60 and 200 Hz", "between 200 and 500 Hz", "between 500 Hz and 2 kHz", "between 2 and 6 kHz", "above 6 kHz" };
const width_words = [Profile.widths][]const u8{ "low end", "middle", "top" };

/// A difference has to be this much before anybody is told.
const loud = 1.5;
const tone = 2.5;
const punch = 2.0;
const level = 2.0;
const part_tone = 4.0;
const wide = 0.12;

pub fn compare(mix: *const Side, ref: *const Side) Findings {
    var out = Findings{};
    const a = &mix.whole;
    const b = &ref.whole;
    if (!a.sounds() or !b.sounds()) return out;
    const gap = a.integrated - b.integrated;
    if (@abs(gap) >= loud) out.add(.{ .kind = .loudness, .mine = a.integrated, .theirs = b.integrated }, @abs(gap) / loud * 0.8, "Your mix is {d:.1} LU {s} than the reference ({d:.1} against {d:.1} LUFS).", .{ @abs(gap), if (gap > 0) "louder" else "quieter", a.integrated, b.integrated });
    if (a.peak > -0.3) out.add(.{ .kind = .peaks, .mine = a.peak, .theirs = b.peak }, 1.5, "Your peaks reach {d:.1} dBTP. Leave room, or they may clip when the file is compressed.", .{a.peak});
    const bite = a.crest - b.crest;
    if (@abs(bite) >= punch) out.add(.{ .kind = .punch, .mine = a.crest, .theirs = b.crest }, @abs(bite) / punch, "Your mix has {d:.1} dB {s} between peaks and level: {s}.", .{ @abs(bite), if (bite > 0) "more" else "less", if (bite > 0) "punchier, or less controlled" else "it may sound flatter and more squashed" });
    const moves = a.range - b.range;
    if (@abs(moves) >= 3) out.add(.{ .kind = .movement, .mine = a.range, .theirs = b.range }, @abs(moves) / 4, "Your loudness moves {d:.1} LU {s} over the song.", .{ @abs(moves), if (moves > 0) "more" else "less" });
    for (a.region, b.region, 0..) |x, y, i| {
        // What neither of them has to speak of.
        if (x < -30 and y < -30) continue;
        const v = x - y;
        if (@abs(v) >= tone) out.add(.{ .kind = .tone, .band = @intCast(i), .mine = x, .theirs = y }, @abs(v) / tone, "Your mix has {d:.1} dB {s} {s}.", .{ @min(@abs(v), 40), if (v > 0) "more" else "less", region_words[i] });
    }
    for (a.width, b.width, 0..) |x, y, i| {
        const v = x - y;
        if (@abs(v) >= wide) out.add(.{ .kind = .width, .band = @intCast(i), .mine = x, .theirs = y }, @abs(v) / wide * 0.7, "Your {s} is {s} than theirs ({d:.0}% sides against {d:.0}%).", .{ width_words[i], if (v > 0) "wider" else "narrower", x * 100, y * 100 });
    }
    if (a.correlation < 0) out.add(.{ .kind = .phase, .mine = a.correlation, .theirs = b.correlation }, 2, "Your two sides work against each other. Check the mix in mono.", .{});
    for (&mix.part, &ref.part, 0..) |*x, *y, i| {
        const name = part_words[i];
        const part: Part = @fromBackingInt(@intCast(i));
        const theirs = if (y.*) |*p| p else continue;
        // A part that the reference hardly has is nothing to go by.
        if (!theirs.sounds() or theirs.integrated < b.integrated - 24) continue;
        const mine = if (x.*) |*p| p else null;
        if (mine == null or !mine.?.sounds()) {
            out.add(.{ .kind = .missing_part, .part = part }, 1.2, "The reference has {s}, and no track of yours counts as that. If one is, set its part.", .{name});
            continue;
        }
        // How loud the part is within its own song, so that the two volumes do not count.
        const v = (mine.?.integrated - (mix.base orelse a.integrated)) - (theirs.integrated - (ref.base orelse b.integrated));
        if (@abs(v) >= level) out.add(.{ .kind = .part_level, .part = part, .mine = mine.?.integrated - (mix.base orelse a.integrated), .theirs = theirs.integrated - (ref.base orelse b.integrated) }, @abs(v) / level * 1.1, "Your {s} sit{s} {d:.1} dB {s} in the mix than theirs.", .{ name, if (part == .drums or part == .rest) "" else "s", @abs(v), if (v > 0) "higher" else "lower" });
        for (mine.?.region, theirs.region, 0..) |m, t, k| {
            if (m < -20 and t < -20) continue;
            const u = m - t;
            if (@abs(u) >= part_tone) out.add(.{ .kind = .part_tone, .part = part, .band = @intCast(k), .mine = m, .theirs = t }, @abs(u) / part_tone * 0.8, "Your {s} ha{s} {d:.1} dB {s} {s} than theirs.", .{ name, if (part == .drums or part == .rest) "ve" else "s", @min(@abs(u), 40), if (u > 0) "more" else "less", region_words[k] });
        }
    }
    return out;
}

const testing = std.testing;
fn flat() Profile {
    return .{ .integrated = -12, .peak = -1, .range = 6, .crest = 10, .region = @splat(-8), .width = .{ 0, 0.2, 0.3 }, .correlation = 0.8 };
}
test "alike mixes have nothing said about them" {
    var x = Side{ .whole = flat() };
    x.part = @splat(flat());
    try testing.expectEqual(0, compare(&x, &x).count);
    try testing.expectEqual(0, compare(&.{}, &x).count);
}
test "differences are told with their numbers, the largest first" {
    var ref = Side{ .whole = flat() };
    var mix = ref;
    mix.whole.integrated = -16;
    mix.whole.region[0] = -2;
    mix.whole.crest = 7;
    const got = compare(&mix, &ref);
    try testing.expectEqual(3, got.count);
    for (got.slice()[1..], got.slice()[0 .. got.count - 1]) |next, before| try testing.expect(before.weight >= next.weight);
    try testing.expectEqualStrings("Your mix is 4.0 LU quieter than the reference (-16.0 against -12.0 LUFS).", got.all[1].words());
    try testing.expectEqualStrings("Your mix has 6.0 dB more below 60 Hz.", got.all[0].words());
    ref.part[@backingInt(Part.bass)] = flat();
    ref.part[@backingInt(Part.drums)] = flat();
    mix.part[@backingInt(Part.bass)] = flat();
    // As loud as the reference's bass, in a mix that is 4 LU quieter.
    const by_part = compare(&mix, &ref);
    var bass = false;
    var drums = false;
    for (by_part.slice()) |*f| {
        if (std.mem.eql(u8, f.words(), "Your bass sits 4.0 dB higher in the mix than theirs.")) bass = f.part == .bass;
        if (std.mem.startsWith(u8, f.words(), "The reference has drums")) drums = true;
    }
    try testing.expect(bass and drums);
}
test "no more than there is room for, and the heaviest stay" {
    var f = Findings{};
    for (0..20) |i| f.add(.{ .kind = .loudness }, @floatFromInt(i), "{d}", .{i});
    try testing.expectEqual(most, f.count);
    try testing.expectEqualStrings("19", f.all[0].words());
    try testing.expectEqualStrings("8", f.all[most - 1].words());
}
