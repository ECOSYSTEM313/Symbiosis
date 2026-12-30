//! Colors for the whole interface at once. Everything that draws names its colors as the
//! standard skin has them, and an ink says what another skin makes of each. Greys go by
//! how light they are. All others are taken for a mix of a grey and a full color, which is
//! how tints are made, and become the same mix of what the skin made of these two.
//! Mixes are undone in the numbers of the display, because `Screen.mix` makes them there.
//! Oklab (Björn Ottosson, 2020), in which equal steps look equal, is for making skins.
const std = @import("std");
const Ink = @This();

pub const Lab = struct {
    l: f32,
    a: f32,
    b: f32,

    pub fn mix(x: Lab, y: Lab, t: f32) Lab {
        return .{ .l = x.l + (y.l - x.l) * t, .a = x.a + (y.a - x.a) * t, .b = x.b + (y.b - x.b) * t };
    }
    pub fn chroma(x: Lab) f32 {
        return @sqrt(x.a * x.a + x.b * x.b);
    }
    /// Around the circle, from 0 to 1.
    pub fn hue(x: Lab) f32 {
        const h = std.math.atan2(x.b, x.a) / std.math.tau;
        return if (h < 0) h + 1 else h;
    }
    pub fn from(l: f32, c: f32, h: f32) Lab {
        return .{ .l = l, .a = c * @cos(h * std.math.tau), .b = c * @sin(h * std.math.tau) };
    }
};
fn linear(v: u32) f32 {
    const x = @as(f32, @floatFromInt(v & 255)) / 255;
    return if (x <= 0.04045) x / 12.92 else std.math.pow(f32, (x + 0.055) / 1.055, 2.4);
}
fn byte(v: f32) u32 {
    const x = std.math.clamp(v, 0, 1);
    return @intFromFloat(@round(255 * (if (x <= 0.0031308) x * 12.92 else 1.055 * std.math.pow(f32, x, 1.0 / 2.4) - 0.055)));
}
pub fn lab(color: u32) Lab {
    const r = linear(color >> 16);
    const g = linear(color >> 8);
    const b = linear(color);
    const l = std.math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = std.math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = std.math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return .{
        .l = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        .a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        .b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    };
}
/// What no display can show loses what is too much of it.
pub fn rgb(x: Lab) u32 {
    const l = x.l + 0.3963377774 * x.a + 0.2158037573 * x.b;
    const m = x.l - 0.1055613458 * x.a - 0.0638541728 * x.b;
    const s = x.l - 0.0894841775 * x.a - 1.2914855480 * x.b;
    const l3 = l * l * l;
    const m3 = m * m * m;
    const s3 = s * s * s;
    return byte(4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3) << 16 |
        byte(-1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3) << 8 |
        byte(-0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3);
}
pub fn blend(a: u32, b: u32, t: f32) u32 {
    return rgb(lab(a).mix(lab(b), t));
}
/// How well one is read on the other, from 1 to 21, as WCAG 2 counts it.
pub fn contrast(a: u32, b: u32) f32 {
    const x = light(a) + 0.05;
    const y = light(b) + 0.05;
    return @max(x, y) / @min(x, y);
}
fn light(c: u32) f32 {
    return 0.2126 * linear(c >> 16) + 0.7152 * linear(c >> 8) + 0.0722 * linear(c);
}

pub const greys = 8;
pub const hues = 8;
/// How far from the greys a color must be to count as one, and to count fully.
const near_grey = 0.022;
const far_grey = 0.045;
const none = 0xffffffff;
const V = @Vector(3, f32);

/// How light each grey is, from black to white, and what becomes of it.
steps: [greys + 1]f32,
was: [greys + 1]V,
to: [greys + 1]V,
/// In the order of their hues: how much color each has, how light it is and its goal.
at: [hues]f32,
full: [hues]f32,
height: [hues]f32,
goal: [hues]V,
/// The full colors themselves.
own: [hues]V,
/// The same few hundred colors come again in every picture.
seen: [512]struct { from: u32 = none, to: u32 = 0 },

/// The first eight are greys, from the darkest on, and the others have a hue.
pub fn init(ink: *Ink, from: *const [greys + hues]u32, to: *const [greys + hues]u32) void {
    for (from[0..greys], to[0..greys], ink.steps[0..greys], ink.was[0..greys], ink.to[0..greys]) |a, b, *step, *was, *x| {
        was.* = split(a);
        step.* = high(was.*);
        x.* = split(b);
    }
    ink.steps[0] = 0;
    ink.steps[greys] = 1;
    ink.was[greys] = @splat(1);
    // What is even lighter than the text goes a little further than that.
    const text = ink.to[greys - 1];
    ink.to[greys] = between(text, @splat(if (high(text) > high(ink.to[1])) 1 else 0), 0.6);
    const Hue = struct {
        from: V,
        goal: V,
        fn before(_: void, a: @This(), b: @This()) bool {
            return turn(a.from) < turn(b.from);
        }
    };
    var all: [hues]Hue = undefined;
    for (&all, from[greys..], to[greys..]) |*x, a, b| x.* = .{ .from = split(a), .goal = split(b) };
    std.mem.sort(Hue, &all, {}, Hue.before);
    for (&all, &ink.at, &ink.full, &ink.height, &ink.goal, &ink.own) |*x, *at, *full, *height, *goal, *own| {
        own.* = x.from;
        at.* = turn(x.from);
        full.* = much(x.from);
        height.* = high(x.from);
        goal.* = x.goal;
    }
    @memset(&ink.seen, .{});
}
fn split(c: u32) V {
    return V{ @floatFromInt(c >> 16 & 255), @floatFromInt(c >> 8 & 255), @floatFromInt(c & 255) } / @as(V, @splat(255));
}
fn join(v: V) u32 {
    const x = @round(@min(@max(v, @as(V, @splat(0))), @as(V, @splat(1))) * @as(V, @splat(255)));
    return @as(u32, @intFromFloat(x[0])) << 16 | @as(u32, @intFromFloat(x[1])) << 8 | @as(u32, @intFromFloat(x[2]));
}
fn between(a: V, b: V, t: f32) V {
    return a + (b - a) * @as(V, @splat(t));
}
fn high(v: V) f32 {
    return @reduce(.Add, v) / 3;
}
/// The part of it that is color, and its place on the circle from 0 to 1.
fn much(v: V) f32 {
    const c = v - @as(V, @splat(high(v)));
    return @sqrt(@reduce(.Add, c * c));
}
fn turn(v: V) f32 {
    const h = std.math.atan2((v[0] + v[1] - 2 * v[2]) / @sqrt(6.0), (v[0] - v[1]) / @sqrt(2.0)) / std.math.tau;
    return if (h < 0) h + 1 else h;
}
fn grey(ink: *const Ink, all: *const [greys + 1]V, l: f32) V {
    for (ink.steps[1..], 1..) |top, i| if (l <= top or i == greys) {
        const low = ink.steps[i - 1];
        return between(all[i - 1], all[i], std.math.clamp((l - low) / @max(1e-6, top - low), 0, 1));
    };
    unreachable;
}
pub fn of(ink: *Ink, color: u32) u32 {
    const slot = &ink.seen[(color *% 0x9e3779b1) >> 23];
    if (slot.from != color) slot.* = .{ .from = color, .to = ink.make(color) };
    return slot.to;
}
/// Nearly every mix is one of two named colors: the two that come closest, how far they
/// miss it, and the same mix of what became of them.
fn pairOf(ink: *const Ink, x: V) struct { miss: f32, color: V } {
    var least: f32 = 9;
    var color: V = x;
    for (0..greys + 2) |i| {
        const under: V = if (i < greys + 1) ink.was[i] else @splat(0);
        const goes = ink.to[if (i < greys + 1) i else 0];
        for (ink.own, ink.goal) |on, goal| {
            const d = on - under;
            const t = std.math.clamp(@reduce(.Add, (x - under) * d) / @reduce(.Add, d * d), 0, 1);
            const off = x - between(under, on, t);
            const miss = @reduce(.Add, off * off);
            if (miss < least) {
                least = miss;
                color = between(goes, goal, t);
            }
        }
    }
    return .{ .miss = @sqrt(least), .color = color };
}
fn make(ink: *const Ink, color: u32) u32 {
    const x = split(color);
    // What it is a mix of: this grey, and so much of a full color. The greys have a bit of
    // blue themselves, so each round knows the color better.
    var rest = high(x);
    var part: f32 = 0;
    var goal: V = @splat(0);
    const away = much(x - ink.grey(&ink.was, rest));
    if (away <= near_grey) return join(ink.grey(&ink.to, rest));
    const pair = ink.pairOf(x);
    for (0..4) |_| {
        const c = x - ink.grey(&ink.was, rest) * @as(V, @splat(1 - part));
        const h = turn(c);
        // Its neighbours on the circle.
        const next = for (ink.at, 0..) |at, i| {
            if (h < at) break i;
        } else 0;
        const last = (next + hues - 1) % hues;
        const wide = @mod(ink.at[next] - ink.at[last] + 1, 1);
        const t = std.math.clamp(@mod(h - ink.at[last] + 1, 1) / @max(1e-6, wide), 0, 1);
        part = @min(1, much(c) / (ink.full[last] + (ink.full[next] - ink.full[last]) * t));
        const height = ink.height[last] + (ink.height[next] - ink.height[last]) * t;
        rest = std.math.clamp((high(x) - part * height) / @max(0.001, 1 - part), 0, 1);
        goal = between(ink.goal[last], ink.goal[next], t);
    }
    const guess = between(ink.grey(&ink.to, rest), goal, part);
    const mixed = between(guess, pair.color, std.math.clamp(2 - pair.miss * 160, 0, 1));
    const sure = std.math.clamp((away - near_grey) / (far_grey - near_grey), 0, 1);
    return join(between(ink.grey(&ink.to, high(x)), mixed, sure));
}

const expect = std.testing.expect;
test "an ink turns every color it was made for into its goal, and stays smooth between them" {
    // Colors survive the way there and back.
    for ([_]u32{ 0, 0xffffff, 0x45dcc0, 0xff5d73, 0x0f1117, 0x123456, 0x0000ff, 0x00ff00 }) |c| try std.testing.expectEqual(c, rgb(lab(c)));
    try expect(@abs(contrast(0, 0xffffff) - 21) < 0.01 and contrast(0x777777, 0x777777) == 1);
    const from = [_]u32{ 0x08090d, 0x0f1117, 0x191c26, 0x222634, 0x2d3242, 0x4f566a, 0x8a91a6, 0xe9ecf5, 0x45dcc0, 0x4ea6ff, 0xffd23f, 0xff5d73, 0xff9a3c, 0xa77cff, 0xff8fd8, 0x8fdc5a };
    var to = from;
    // Itself: nothing moves by more than rounding.
    var ink: Ink = undefined;
    ink.init(&from, &to);
    for (from[1..]) |c| try near(c, ink.of(c), 2);
    // Upside down: dark becomes light, and what was made for a color gets it.
    std.mem.reverse(u32, to[0..8]);
    to[8] = 0x107a66;
    to[11] = 0xb01030;
    ink.init(&from, &to);
    for (from[1..], to[1..]) |c, goal| try near(goal, ink.of(c), 2);
    // From one shade to the next there is no jump.
    for ([_][2]u32{ .{ 0x0f1117, 0x45dcc0 }, .{ 0x45dcc0, 0xff5d73 }, .{ 0xffffff, 0xffd23f }, .{ 0x191c26, 0xe9ecf5 } }) |pair| {
        var last = lab(ink.of(pair[0]));
        for (1..201) |i| {
            const x = lab(ink.make(blend(pair[0], pair[1], @as(f32, @floatFromInt(i)) / 200)));
            try expect(@abs(x.l - last.l) < 0.05 and @abs(x.a - last.a) < 0.05 and @abs(x.b - last.b) < 0.05);
            last = x;
        }
    }
}
fn near(want: u32, is: u32, by: i32) !void {
    inline for (.{ 0, 8, 16 }) |n| {
        const a: i32 = @intCast(want >> n & 255);
        const b: i32 = @intCast(is >> n & 255);
        if (@abs(a - b) > by) return std.testing.expectEqual(want, is);
    }
}
