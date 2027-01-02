//! A skin: the colors of the whole interface, and the knobs, faders and meters that go
//! with them. The built-in ones are made here from a few colors each. Own ones are files.
const std = @import("std");
const Ink = @import("../../ink.zig");
const Label = @import("../../../rack/label.zig");
const Kit = @import("kit.zig").Kit;
const Parts = @import("kit.zig").Parts;
const Knob = @import("knobs.zig").Knob;
const Fader = @import("faders.zig").Fader;
const Meter = @import("meters.zig").Meter;
const Skin = @This();

/// What each color is there for. The first eight are the greys, from what is sunk in up
/// to the text, then come those that say something, and then what a knob is made of.
pub const Tone = enum {
    well,
    back,
    panel,
    raised,
    edge,
    off,
    soft,
    text,
    teal,
    blue,
    yellow,
    red,
    orange,
    violet,
    pink,
    green,
    body,
    cap,
    mark,

    pub const names = [_][]const u8{ "WELL", "BACK", "PANEL", "RAISED", "EDGE", "OFF", "SOFT", "TEXT", "PLAY", "AUDIO", "CONTROL", "RECORD", "ORANGE", "VIOLET", "PINK", "GREEN", "KNOB", "CAP", "MARK" };
    pub const about = [_][]const u8{
        "What is sunk in: wells, tracks of faders, shadows",
        "Behind everything, and the text on lit buttons",
        "Panels, heads and buttons",
        "What lies on a panel",
        "Lines and frames",
        "What cannot be changed now",
        "Names of knobs and small notes",
        "Titles and values",
        "Play, on, done, drums and the first track",
        "Sound, cables of sound, effects",
        "Control signals, the clock, solo",
        "Recording, mute, errors and too loud",
        "Instruments and the second track",
        "MIDI devices and the third track",
        "The fifth track, and everything between red and violet",
        "The sixth track, and everything between yellow and teal",
        "The outside of a knob",
        "The top of a knob",
        "The line on a knob",
    };
};
pub const count = std.enums.values(Tone).len;
const inks = Ink.greys + Ink.hues;
/// The knob is made of what its kit has.
pub const from_kit = 0xffffffff;
pub const Group = enum {
    studio,
    dark,
    light,
    pastel,
    seasons,
    places,
    clear,
    neon,
    machines,
    own,

    pub const names = [_][]const u8{ "STUDIO", "DARK", "LIGHT", "PASTEL", "SEASONS", "PLACES", "HIGH CONTRAST", "NEON", "MACHINES", "MINE" };
};

name: Label = .{},
group: Group = .own,
colors: [count]u32,
kit: Kit = .modern,
parts: Parts = Kit.modern.parts(),

pub fn get(x: *const Skin, t: Tone) u32 {
    return x.colors[@backingInt(t)];
}
pub fn set(x: *Skin, t: Tone, color: u32) void {
    x.colors[@backingInt(t)] = color;
}
/// Its colors are those that everything is drawn with, so there is nothing to change.
pub fn standard(x: *const Skin) bool {
    return std.mem.eql(u32, x.colors[0..inks], plain.colors[0..inks]);
}
pub fn light(x: *const Skin) bool {
    return Ink.lab(x.get(.back)).l > Ink.lab(x.get(.text)).l;
}
/// The same hue, as bright as something that glows.
pub fn lamp(x: *const Skin, t: Tone) u32 {
    var c = Ink.lab(x.get(t));
    c.l = @max(c.l, 0.76);
    return Ink.rgb(c);
}
pub fn inkOf(x: *const Skin, ink: *Ink) void {
    ink.init(plain.colors[0..inks], x.colors[0..inks]);
}
/// How well it can be read: the worst of the text on what it lies on. 4.5 is enough for
/// small letters, and 7 is good.
pub fn worst(x: *const Skin) struct { ratio: f32, tone: Tone } {
    var ratio: f32 = 100;
    var tone: Tone = .text;
    for (std.enums.values(Tone)[@backingInt(Tone.soft)..inks]) |t| for ([_]Tone{ .back, .panel }) |on| {
        const r = Ink.contrast(x.get(t), x.get(on));
        if (r < ratio) {
            ratio = r;
            tone = t;
        }
    };
    return .{ .ratio = ratio, .tone = tone };
}

const Recipe = struct {
    name: []const u8,
    group: Group,
    back: u32,
    panel: ?u32 = null,
    raised: ?u32 = null,
    text: u32,
    /// Teal, blue, yellow, red, orange, violet, pink and green, or what stands for them.
    hues: [Ink.hues]u32,
    /// The knob, its top and its line.
    knob: ?[3]u32 = null,
    kit: Kit = .modern,
    parts: ?Parts = null,
    least: f32 = 4.5,

    fn cook(r: *const Recipe) Skin {
        @setEvalBranchQuota(1_000_000);
        var x = Skin{ .name = .from(r.name), .group = r.group, .colors = undefined, .kit = r.kit, .parts = r.parts orelse r.kit.parts() };
        const bright = Ink.lab(r.back).l > Ink.lab(r.text).l;
        x.set(.back, r.back);
        x.set(.text, r.text);
        x.set(.well, if (bright) Ink.blend(r.back, r.text, 0.07) else Ink.blend(r.back, 0x000000, 0.45));
        x.set(.panel, r.panel orelse if (bright) Ink.blend(r.back, 0xffffff, 0.6) else Ink.blend(r.back, r.text, 0.07));
        x.set(.raised, r.raised orelse Ink.blend(r.back, r.text, if (bright) 0.08 else 0.13));
        x.set(.edge, Ink.blend(x.get(.raised), r.text, if (bright) 0.16 else 0.11));
        x.set(.off, Ink.blend(r.back, r.text, if (bright) 0.45 else 0.40));
        x.set(.soft, x.legible(Ink.blend(r.back, r.text, 0.66), r.least));
        for (r.hues, 0..) |c, i| x.colors[Ink.greys + i] = x.legible(c, r.least);
        x.colors[inks..].* = r.knob orelse @splat(from_kit);
        return x;
    }
};
/// The nearest shade that can be read on what it lies on.
pub fn legible(x: *const Skin, color: u32, least: f32) u32 {
    const step: f32 = if (x.light()) -0.01 else 0.01;
    var c = Ink.lab(color);
    var now = color;
    for (0..100) |_| {
        if (@min(Ink.contrast(now, x.get(.back)), Ink.contrast(now, x.get(.panel))) >= least) break;
        c.l = std.math.clamp(c.l + step, 0, 1);
        now = Ink.rgb(c);
    }
    return now;
}

/// How Symbiosis looks by itself. All of the interface is written in these colors.
pub const plain = Skin{
    .group = .studio,
    .name = .from("Symbiosis"),
    .parts = blk: {
        // Keep the kit defaults for existing skins that omit the face field.
        var parts = Kit.modern.parts();
        parts.face = .outline;
        break :blk parts;
    },
    .colors = .{
        0x05060a, 0x0f1117, 0x191c26, 0x222634, 0x2d3242, 0x4f566a, 0x8a91a6, 0xe9ecf5,
        0x45dcc0, 0x4ea6ff, 0xffd23f, 0xff5d73, 0xff9a3c, 0xa77cff, 0xff8fd8, 0x8fdc5a,
        from_kit, from_kit, from_kit,
    },
};
const recipes = [_]Recipe{
    // The four times of the studio.
    .{ .name = "Walnut", .group = .studio, .kit = .sixties, .back = 0x1b130d, .panel = 0x2b1e14, .raised = 0x3a2a1c, .text = 0xf6e9d3, .hues = .{ 0x7fcfae, 0x7fb0dc, 0xf0c05a, 0xe8604c, 0xe9964a, 0xb89ae0, 0xe49ab4, 0xa9c468 } },
    .{ .name = "Blue Steel", .group = .studio, .kit = .seventies, .back = 0x101a24, .panel = 0x1a2936, .raised = 0x243646, .text = 0xeaf1f6, .hues = .{ 0x6fd6c4, 0x7cb5e8, 0xeeb875, 0xf06a5e, 0xf09a5c, 0xa9a0ee, 0xe39ac6, 0x9dcb78 } },
    .{ .name = "Neon", .group = .studio, .kit = .eighties, .back = 0x0a0716, .panel = 0x140f26, .raised = 0x1e1738, .text = 0xf3eeff, .hues = .{ 0x2ff3e0, 0x4f9dff, 0xffe83d, 0xff3d6e, 0xff8a2b, 0xa866ff, 0xff4fd0, 0x6dff5a } },
    .{ .name = "Rack Grey", .group = .studio, .kit = .nineties, .back = 0x1d1f21, .panel = 0x282b2e, .raised = 0x33373b, .text = 0xeceeef, .hues = .{ 0x7ad7b0, 0x7fb4e6, 0xe9cd62, 0xf26d6d, 0xeaa062, 0xb3a1e6, 0xe59fcb, 0x9fd06f } },
    // Dark.
    .{ .name = "Midnight", .group = .dark, .back = 0x060810, .panel = 0x0d111d, .raised = 0x151b2b, .text = 0xdfe6f6, .hues = .{ 0x59d6d0, 0x6aa8ff, 0xf2d060, 0xff6a85, 0xf7a25a, 0x9c8bff, 0xee93dd, 0x92d77a } },
    .{ .name = "Graphite", .group = .dark, .back = 0x141414, .panel = 0x1e1e1e, .raised = 0x292929, .text = 0xededed, .hues = .{ 0xb4d2cb, 0xadc2d8, 0xe0d5ac, 0xec7f7f, 0xdcb898, 0xc3b8da, 0xdcb8cc, 0xbfd2ac }, .parts = .{ .knob = .notch, .fader = .flat, .meter = .bar } },
    .{ .name = "Evergreen", .group = .dark, .back = 0x0a1611, .panel = 0x12231b, .raised = 0x1b3227, .text = 0xe6f3ea, .hues = .{ 0x4fe3a9, 0x6bbbe0, 0xe3cb62, 0xf27468, 0xe8a35c, 0xb0a2ea, 0xe59dc4, 0xa7dc62 } },
    .{ .name = "Ember", .group = .dark, .back = 0x180b0d, .panel = 0x261316, .raised = 0x361c20, .text = 0xfbe9e4, .hues = .{ 0x72d3bd, 0x83b4ec, 0xf6c65a, 0xff5a62, 0xff8f4a, 0xc094f0, 0xff8fb0, 0xb4d06a }, .kit = .eighties },
    .{ .name = "Amber Glow", .group = .dark, .back = 0x140e06, .panel = 0x20170b, .raised = 0x2f2211, .text = 0xffe9c4, .hues = .{ 0xffb84d, 0x9cc3d8, 0xffe07a, 0xff6a4a, 0xf79333, 0xd3a5d8, 0xf3a5a0, 0xc9cc62 }, .kit = .seventies },
    .{ .name = "Ink", .group = .dark, .back = 0x0d0e11, .text = 0xf4f5f7, .hues = .{ 0x6fe0cc, 0x7db8ff, 0xf2d46a, 0xff7482, 0xf5a066, 0xb7a0ff, 0xf29ad2, 0x9fda74 }, .kit = .minimal },
    .{ .name = "Oxblood", .group = .dark, .back = 0x1a080a, .text = 0xfbe8e2, .hues = .{ 0x74d6bd, 0x86b6ea, 0xf4c85c, 0xff5c5c, 0xff9450, 0xbf98ee, 0xf794b8, 0xafd068 }, .kit = .console, .parts = .{ .knob = .pointer, .fader = .stripe, .meter = .twin, .face = .stripe, .edge = .faint } },
    .{ .name = "Indigo", .group = .dark, .back = 0x0e0f2a, .text = 0xebedff, .hues = .{ 0x6fe0cc, 0x7db8ff, 0xf2d46a, 0xff7482, 0xf5a066, 0xb7a0ff, 0xf29ad2, 0x9fda74 }, .parts = .{ .knob = .cup, .fader = .dome, .meter = .twin, .face = .solid, .edge = .neon } },
    .{ .name = "Slate", .group = .dark, .back = 0x151b22, .text = 0xe8eef5, .hues = .{ 0x6fe0cc, 0x7db8ff, 0xf2d46a, 0xff7482, 0xf5a066, 0xb7a0ff, 0xf29ad2, 0x9fda74 }, .parts = .{ .knob = .notch, .fader = .knife, .meter = .hairline, .face = .stripe, .edge = .hairline } },
    .{ .name = "Espresso", .group = .dark, .back = 0x17100b, .text = 0xf6e8da, .hues = .{ 0x7ecfb4, 0x90b6da, 0xeec261, 0xf0654e, 0xea9450, 0xbda0da, 0xe899ae, 0xa9c466 }, .kit = .seventies, .parts = .{ .knob = .dome, .fader = .dome, .meter = .plasma, .face = .block, .edge = .off } },
    // Light.
    .{ .name = "Daylight", .group = .light, .back = 0xe8ebf0, .panel = 0xf8f9fb, .text = 0x1b2130, .hues = .{ 0x0c8b76, 0x1f6fd0, 0x9a7400, 0xd02a45, 0xc05e08, 0x7446d8, 0xc03a94, 0x4a8a1c }, .knob = .{ 0xc5ccd8, 0xffffff, 0x1b2130 } },
    .{ .name = "Paper", .group = .light, .back = 0xf0e8d6, .panel = 0xfaf5e9, .text = 0x33281b, .hues = .{ 0x2b7d6c, 0x35689e, 0x8f6d0c, 0xb7372b, 0xad5a17, 0x75539c, 0xa84470, 0x5f7a22 }, .kit = .sixties, .parts = .{ .knob = .ivory, .fader = .wood, .meter = .needle }, .knob = .{ 0xcdbd9d, 0xfdf8ec, 0x33281b } },
    .{ .name = "Silver", .group = .light, .back = 0xc6ccd2, .panel = 0xdce0e4, .text = 0x12171c, .hues = .{ 0x0a6b5c, 0x17549e, 0x725400, 0xa81c32, 0x8f4204, 0x5a33ad, 0x94246e, 0x376810 }, .kit = .seventies },
    .{ .name = "Chalk", .group = .light, .back = 0xf4f4f1, .text = 0x17191c, .hues = .{ 0x0b7d69, 0x1b62c0, 0x826000, 0xc4213c, 0xab5205, 0x6a3ccc, 0xb03286, 0x3e7a14 }, .kit = .minimal },
    .{ .name = "Blueprint", .group = .light, .back = 0xe4ecf7, .text = 0x10233f, .hues = .{ 0x0b7d69, 0x1b62c0, 0x826000, 0xc4213c, 0xab5205, 0x6a3ccc, 0xb03286, 0x3e7a14 }, .kit = .laboratory },
    .{ .name = "Newsprint", .group = .light, .back = 0xe9e6dc, .text = 0x1c1b17, .hues = .{ 0x0b7d69, 0x1b62c0, 0x826000, 0xc4213c, 0xab5205, 0x6a3ccc, 0xb03286, 0x3e7a14 }, .kit = .minimal, .parts = .{ .knob = .disc, .fader = .stripe, .meter = .blocks, .face = .wire, .edge = .hairline } },
    // Pastel.
    .{ .name = "Sorbet", .group = .pastel, .back = 0xffe6de, .panel = 0xfff7ee, .raised = 0xffd6dc, .text = 0x553047, .hues = .{ 0x1f8f86, 0x3d78c8, 0xa07412, 0xd8365c, 0xcc6326, 0x8a5bc8, 0xcc4b93, 0x5b8f35 }, .kit = .toy, .knob = .{ 0xffb3c1, 0xfff0e6, 0x553047 } },
    .{ .name = "Lavender", .group = .pastel, .back = 0xe9e3f8, .panel = 0xf8f5ff, .raised = 0xdcd4f4, .text = 0x382c58, .hues = .{ 0x21887f, 0x3b6cc8, 0x93700f, 0xc93463, 0xb95d28, 0x7650cf, 0xb8449f, 0x558632 }, .kit = .toy, .knob = .{ 0xb9a8ea, 0xf6f0ff, 0x382c58 } },
    .{ .name = "Mint", .group = .pastel, .back = 0xd9f3e6, .panel = 0xf3fdf6, .raised = 0xc8e9e4, .text = 0x17453d, .hues = .{ 0x0b8168, 0x2a70b8, 0x867008, 0xc53a50, 0xb35f1b, 0x7259bb, 0xb24686, 0x3f8628 }, .kit = .toy, .knob = .{ 0x8fd6bd, 0xf2fff6, 0x17453d } },
    .{ .name = "Cotton Candy", .group = .pastel, .back = 0xdcecff, .panel = 0xffeff8, .raised = 0xc9dcfb, .text = 0x3a3566, .hues = .{ 0x178492, 0x336fcc, 0x92700f, 0xcf3166, 0xbf5c2c, 0x7a54cf, 0xc63f9c, 0x518734 }, .kit = .toy, .knob = .{ 0xffb0dc, 0xe6f3ff, 0x3a3566 } },
    .{ .name = "Dusk", .group = .pastel, .back = 0x2a2540, .panel = 0x363052, .raised = 0x443d64, .text = 0xf7effc, .hues = .{ 0x9be8dc, 0xa3c8ff, 0xffe3a0, 0xff9caa, 0xffc3a0, 0xcdb5ff, 0xffb8e2, 0xc4ecae }, .kit = .toy, .knob = .{ 0x6d62a0, 0xf4dcff, 0x2a2540 } },
    .{ .name = "Peach", .group = .pastel, .back = 0xffe9da, .text = 0x4a2a22, .hues = .{ 0x0b7d69, 0x1b62c0, 0x826000, 0xc4213c, 0xab5205, 0x6a3ccc, 0xb03286, 0x3e7a14 }, .kit = .arcade, .parts = .{ .knob = .bubble, .fader = .candy, .meter = .pearls, .face = .candy, .edge = .faint } },
    .{ .name = "Seafoam", .group = .pastel, .back = 0xe2f6f0, .text = 0x123c38, .hues = .{ 0x0b7d69, 0x1b62c0, 0x826000, 0xc4213c, 0xab5205, 0x6a3ccc, 0xb03286, 0x3e7a14 }, .kit = .toy, .parts = .{ .knob = .disc, .fader = .candy, .meter = .dots, .face = .candy, .edge = .off } },
    // Through the year.
    .{ .name = "Winter", .group = .seasons, .back = 0xe1edf6, .panel = 0xf8fcff, .raised = 0xcfe1ef, .text = 0x14304a, .hues = .{ 0x0c7f94, 0x1d66b8, 0x866c1c, 0xb8213f, 0xa85a34, 0x5d5bc0, 0xa14a90, 0x2c7a4b }, .knob = .{ 0xa9c9e0, 0xffffff, 0x14304a }, .parts = .{ .knob = .ring, .fader = .pebble, .meter = .dots } },
    .{ .name = "Polar Night", .group = .seasons, .back = 0x081424, .panel = 0x102138, .raised = 0x1a304d, .text = 0xe7f4ff, .hues = .{ 0x7fe9ee, 0x7ab8ff, 0xf5e3a0, 0xff7088, 0xf4b38a, 0xa9b0ff, 0xe8aef0, 0x8fe6b4 }, .knob = .{ 0x2a486c, 0xdff1ff, 0x081424 }, .parts = .{ .knob = .ring, .fader = .saddle, .meter = .ladder } },
    .{ .name = "Cherry Blossom", .group = .seasons, .back = 0xf7e6ec, .panel = 0xfffafb, .raised = 0xefd5de, .text = 0x442631, .hues = .{ 0x2f8470, 0x4773b8, 0x937016, 0xc92c4e, 0xb85d35, 0x8558ae, 0xc83f80, 0x5a8530 }, .knob = .{ 0xf0a7bf, 0xfff6f8, 0x442631 }, .parts = .{ .knob = .bubble, .fader = .pebble, .meter = .bar } },
    .{ .name = "Midsummer", .group = .seasons, .back = 0xfdf3c8, .panel = 0xfffbe8, .raised = 0xe2efb8, .text = 0x29401c, .hues = .{ 0x15806a, 0x2670b4, 0x8a6a00, 0xcb3436, 0xb95c0a, 0x7a55ae, 0xba4280, 0x3f7f16 }, .knob = .{ 0xffd257, 0xfffbe8, 0x29401c }, .parts = .{ .knob = .bubble, .fader = .wood, .meter = .bar } },
    .{ .name = "Maple", .group = .seasons, .back = 0x21120b, .panel = 0x321c11, .raised = 0x452818, .text = 0xffecd4, .hues = .{ 0x8ecfa6, 0x93b9d8, 0xffc845, 0xff5e3a, 0xff9233, 0xc99ad6, 0xf59a92, 0xbcc552 }, .knob = .{ 0x7a3216, 0xf2a245, 0x2a1208 }, .kit = .sixties, .parts = .{ .knob = .bakelite, .fader = .wood, .meter = .plasma } },
    .{ .name = "Pumpkin", .group = .seasons, .back = 0x140d1e, .panel = 0x20152f, .raised = 0x2e1f42, .text = 0xfbeedd, .hues = .{ 0x7fe0a8, 0x86a6ff, 0xffd43b, 0xff4d4d, 0xff8a1f, 0xb478ff, 0xff86c2, 0xa6e84a }, .knob = .{ 0xe86d10, 0xffa63d, 0x1a0f26 }, .parts = .{ .knob = .notch, .fader = .pebble, .meter = .eye } },
    .{ .name = "Autumn Fog", .group = .seasons, .back = 0x252220, .text = 0xf2ebe2, .hues = .{ 0x6fe0cc, 0x7db8ff, 0xf2d46a, 0xff7482, 0xf5a066, 0xb7a0ff, 0xf29ad2, 0x9fda74 }, .kit = .fifties, .parts = .{ .knob = .pointer, .fader = .wood, .meter = .eye, .face = .fade, .edge = .faint } },
    // And far away.
    .{ .name = "Tropical", .group = .places, .back = 0x062e36, .panel = 0x0c3e47, .raised = 0x135260, .text = 0xfff5dd, .hues = .{ 0x35f0cf, 0x62ccff, 0xffd23f, 0xff7488, 0xff9d57, 0xcfa2ff, 0xff9bd0, 0xa8ea52 }, .knob = .{ 0xff7b6b, 0xffe2b8, 0x062e36 }, .kit = .toy },
    .{ .name = "Lagoon Beach", .group = .places, .back = 0xfdeed1, .panel = 0xfffaf0, .raised = 0xcfeeea, .text = 0x144a55, .hues = .{ 0x07847f, 0x1a72b8, 0x927000, 0xd6384e, 0xc55d12, 0x7a58bf, 0xc84486, 0x4b861f }, .knob = .{ 0x57c9c1, 0xfff3d9, 0x144a55 }, .kit = .toy },
    .{ .name = "Deep Sea", .group = .places, .back = 0x031019, .panel = 0x081e2d, .raised = 0x0f2d42, .text = 0xd3f1ff, .hues = .{ 0x38e8d0, 0x43b0ff, 0xf5e06a, 0xff6f7d, 0xffa468, 0x9d9bff, 0xf09be4, 0x86ecA0 }, .knob = .{ 0x0f3a55, 0x1b5c80, 0xb9f5ff }, .parts = .{ .knob = .ring, .fader = .flat, .meter = .eye } },
    .{ .name = "Desert", .group = .places, .back = 0xecd8ba, .panel = 0xf7ebd6, .raised = 0xe0c49e, .text = 0x47280f, .hues = .{ 0x1f7168, 0x2f6192, 0x7f5f00, 0xb32f1c, 0xa34c0c, 0x6f4a92, 0x9f3b66, 0x55701a }, .knob = .{ 0xc9673a, 0xf7dcb4, 0x47280f }, .kit = .seventies, .parts = .{ .knob = .pointer, .fader = .wood, .meter = .needle } },
    .{ .name = "Aurora", .group = .places, .back = 0x080d1e, .panel = 0x10182f, .raised = 0x1a2543, .text = 0xeafff6, .hues = .{ 0x4dffc3, 0x5cb4ff, 0xe8f27a, 0xff6f96, 0xffab7a, 0xb47dff, 0xf583ee, 0x86ff7d }, .knob = .{ 0x223a5e, 0x2f6a74, 0xaaffe0 }, .kit = .eighties, .parts = .{ .knob = .soft, .fader = .saddle, .meter = .eye } },
    .{ .name = "Volcano", .group = .places, .back = 0x120a09, .panel = 0x1f1210, .raised = 0x2f1b17, .text = 0xffe7d6, .hues = .{ 0xffb03a, 0x93aed0, 0xffe45c, 0xff4a2e, 0xff7f24, 0xcf93d6, 0xff8f93, 0xd2d254 }, .knob = .{ 0x2a1613, 0xd63a17, 0xffe45c }, .parts = .{ .knob = .skirt, .fader = .saddle, .meter = .plasma } },
    // Service electronics.
    .{ .name = "Field Radio", .group = .machines, .back = 0x22281a, .panel = 0x2f3724, .raised = 0x3d4630, .text = 0xf1e8c6, .hues = .{ 0x8fd6ac, 0x93c0e4, 0xffc55a, 0xff7a62, 0xf59a44, 0xc6adea, 0xefa6bc, 0xbcd66a }, .kit = .signals },
    .{ .name = "Hammer Grey", .group = .machines, .back = 0x2a322a, .panel = 0x353f34, .raised = 0x414c40, .text = 0xf8f2dc, .hues = .{ 0x8fe0b4, 0x9ccaf0, 0xffd060, 0xff8a70, 0xffa24c, 0xcdb4f4, 0xf6aac4, 0xc4dc70 }, .kit = .signals },
    .{ .name = "Night Watch", .group = .machines, .back = 0x0b0c08, .panel = 0x15170f, .raised = 0x222517, .text = 0xe9dcb2, .hues = .{ 0x72e09a, 0x86b4d8, 0xf6b84a, 0xf2553c, 0xe8862c, 0xb59ad8, 0xdc90a4, 0xa8c455 }, .kit = .signals },
    .{ .name = "Glacier", .group = .places, .back = 0x0a1c26, .text = 0xe8f8ff, .hues = .{ 0x6ff0e8, 0x77bcff, 0xf4e49c, 0xff7488, 0xf7ae80, 0xaab2ff, 0xefaaee, 0x94e8b0 }, .kit = .hifi, .parts = .{ .knob = .knurl, .fader = .lens, .meter = .vfd, .face = .glass, .edge = .neon } },
    .{ .name = "Jungle", .group = .places, .back = 0x0b1a10, .text = 0xeefbe6, .hues = .{ 0x4ff0b4, 0x66c2ee, 0xf7da4a, 0xff6a58, 0xffa13f, 0xbba0f4, 0xf596c6, 0xa2e644 }, .kit = .arcade, .parts = .{ .knob = .jewel, .fader = .candy, .meter = .pearls, .face = .fade, .edge = .faint } },
    // For eyes that need more.
    .{ .name = "Clear Dark", .group = .clear, .least = 9, .back = 0x000000, .panel = 0x0c0c0c, .raised = 0x202020, .text = 0xffffff, .hues = .{ 0x3dffe0, 0x7cc4ff, 0xffe600, 0xff8080, 0xffa94a, 0xc9a8ff, 0xff9ce8, 0x9cff5a }, .knob = .{ 0x000000, 0xffffff, 0x000000 }, .parts = .{ .knob = .arc, .fader = .flat, .meter = .bar } },
    .{ .name = "Clear Light", .group = .clear, .least = 7, .back = 0xffffff, .panel = 0xffffff, .raised = 0xe6e6e6, .text = 0x000000, .hues = .{ 0x005e50, 0x00489c, 0x5c4500, 0x9e0020, 0x7a3600, 0x4d1fa8, 0x86065e, 0x2a5a00 }, .knob = .{ 0x000000, 0xffffff, 0x000000 }, .parts = .{ .knob = .notch, .fader = .flat, .meter = .bar } },
    // Light through glass tubes.
    .{ .name = "Ultraviolet", .group = .neon, .back = 0x0b0618, .text = 0xf4ecff, .hues = .{ 0x3dffe0, 0x5aa8ff, 0xfff15a, 0xff3f7a, 0xff9436, 0xc08cff, 0xff5ce6, 0x8cff4a }, .kit = .synthwave },
    .{ .name = "Cyan Grid", .group = .neon, .back = 0x03090d, .text = 0xe6fcff, .hues = .{ 0x2dffd0, 0x3db4ff, 0xfff23d, 0xff3d6e, 0xff9a1f, 0xb06bff, 0xff4fe0, 0x7dff3d }, .kit = .cyber },
    .{ .name = "Hot Pink", .group = .neon, .back = 0x17040f, .text = 0xfff0f8, .hues = .{ 0x46f5d8, 0x66b8ff, 0xffe34d, 0xff4a4a, 0xff9d42, 0xbd8cff, 0xff66c4, 0xa4ee52 }, .kit = .arcade },
    .{ .name = "Toxic", .group = .neon, .back = 0x060a04, .text = 0xf0ffe6, .hues = .{ 0x3dffc0, 0x52c2ff, 0xeaff2e, 0xff4a5e, 0xffa31f, 0xb58cff, 0xff70d6, 0x86ff1f }, .kit = .cyber, .parts = .{ .knob = .halo, .fader = .neon, .meter = .tube, .face = .wire, .edge = .neon } },
    .{ .name = "Laser", .group = .neon, .back = 0x050505, .text = 0xffffff, .hues = .{ 0x2dffd0, 0x3db4ff, 0xfff23d, 0xff3d6e, 0xff9a1f, 0xb06bff, 0xff4fe0, 0x7dff3d }, .kit = .synthwave, .parts = .{ .knob = .segment, .fader = .ribbon, .meter = .spectrum, .face = .block, .edge = .bloom } },
    .{ .name = "Night Drive", .group = .neon, .back = 0x0a0a1e, .text = 0xeeeaff, .hues = .{ 0x45e8e0, 0x6ea2ff, 0xffd257, 0xff5470, 0xff8d4a, 0xa985ff, 0xff77cc, 0x8fe36a }, .kit = .synthwave, .parts = .{ .knob = .halo, .fader = .neon, .meter = .tube, .face = .glass, .edge = .faint } },
    .{ .name = "Holo", .group = .neon, .back = 0x0c1020, .text = 0xf0f6ff, .hues = .{ 0x8ff5e6, 0x9cc8ff, 0xfff0a0, 0xff8ca0, 0xffc090, 0xc8b0ff, 0xffaae6, 0xbdf59a }, .kit = .cyber, .parts = .{ .knob = .halo, .fader = .lens, .meter = .vfd, .face = .glass, .edge = .bloom } },
    // After the things that stood in studios and halls.
    .{ .name = "Valve Radio", .group = .machines, .back = 0x1d140c, .text = 0xf5e8cf, .hues = .{ 0x86d3a8, 0x8cb4d6, 0xf2bd52, 0xe85a44, 0xe98f3c, 0xbf9ad8, 0xe697a8, 0xadc25e }, .kit = .fifties },
    .{ .name = "Silver Face", .group = .machines, .back = 0x131719, .text = 0xeef6f7, .hues = .{ 0x6fe0cc, 0x7db8ff, 0xf2d46a, 0xff7482, 0xf5a066, 0xb7a0ff, 0xf29ad2, 0x9fda74 }, .kit = .hifi },
    .{ .name = "Broadcast", .group = .machines, .back = 0x202326, .text = 0xf0f1ee, .hues = .{ 0x6fe0cc, 0x7db8ff, 0xf2d46a, 0xff7482, 0xf5a066, 0xb7a0ff, 0xf29ad2, 0x9fda74 }, .kit = .console },
    .{ .name = "Foundry", .group = .machines, .back = 0x171613, .text = 0xf2efe4, .hues = .{ 0x7fd2b0, 0x84b4dc, 0xf5bd35, 0xee5b40, 0xf08a2a, 0xb59ad6, 0xe595ac, 0xa6cc5a }, .kit = .industrial },
    .{ .name = "Bench", .group = .machines, .back = 0x101a15, .text = 0xeaf5ee, .hues = .{ 0x6ef0b8, 0x7ab8ec, 0xf0d264, 0xf66a56, 0xf2a05a, 0xb4a2ee, 0xee9cc8, 0xa8e060 }, .kit = .laboratory },
    .{ .name = "Arcade", .group = .machines, .back = 0x161033, .text = 0xfffbf0, .hues = .{ 0x4ff5d4, 0x6cb6ff, 0xffd93d, 0xff5274, 0xff9b3d, 0xc293ff, 0xff79d9, 0x93f04f }, .kit = .arcade },
};
pub const built = recipes.len + 1;
/// All that come with the program, the plain one first. They are made once.
pub fn makeAll(to: *[built]Skin) void {
    to[0] = plain;
    for (&recipes, to[1..]) |*r, *x| x.* = r.cook();
}

/// How it is written: names of parts as words, and colors as on the web.
pub const Text = struct {
    symbiosis_skin: u32 = 1,
    name: []const u8 = "",
    kit: []const u8 = "modern",
    knob: []const u8 = "",
    fader: []const u8 = "",
    meter: []const u8 = "",
    face: []const u8 = "",
    edge: []const u8 = "",
    colors: Colors = .{},
};
const Colors = struct {
    well: ?[]const u8 = null,
    back: ?[]const u8 = null,
    panel: ?[]const u8 = null,
    raised: ?[]const u8 = null,
    edge: ?[]const u8 = null,
    off: ?[]const u8 = null,
    soft: ?[]const u8 = null,
    text: ?[]const u8 = null,
    teal: ?[]const u8 = null,
    blue: ?[]const u8 = null,
    yellow: ?[]const u8 = null,
    red: ?[]const u8 = null,
    orange: ?[]const u8 = null,
    violet: ?[]const u8 = null,
    pink: ?[]const u8 = null,
    green: ?[]const u8 = null,
    body: ?[]const u8 = null,
    cap: ?[]const u8 = null,
    mark: ?[]const u8 = null,
};
/// The texts lie in the arena.
pub fn told(x: *const Skin, a: std.mem.Allocator) !Text {
    var t = Text{ .name = try a.dupe(u8, x.name.text()), .kit = @tagName(x.kit), .knob = @tagName(x.parts.knob), .fader = @tagName(x.parts.fader), .meter = @tagName(x.parts.meter), .face = @tagName(x.parts.face), .edge = @tagName(x.parts.edge) };
    inline for (comptime std.meta.fieldNames(Colors), 0..) |name, i| if (x.colors[i] != from_kit) {
        @field(t.colors, name) = try std.fmt.allocPrint(a, "#{x:0>6}", .{x.colors[i]});
    };
    return t;
}
/// What is not there stays as in the plain one, so a file may have only a few colors.
pub fn heard(t: *const Text) error{NoSkin}!Skin {
    if (t.symbiosis_skin != 1) return error.NoSkin;
    var x = Skin{ .name = .from(std.mem.trim(u8, t.name, " ")), .colors = plain.colors };
    if (x.name.len == 0) return error.NoSkin;
    x.kit = std.meta.stringToEnum(Kit, t.kit) orelse .modern;
    const usual = x.kit.parts();
    x.parts = .{
        .knob = std.meta.stringToEnum(Knob, t.knob) orelse usual.knob,
        .fader = std.meta.stringToEnum(Fader, t.fader) orelse usual.fader,
        .meter = std.meta.stringToEnum(Meter, t.meter) orelse usual.meter,
        .face = std.meta.stringToEnum(@TypeOf(usual.face), t.face) orelse usual.face,
        .edge = std.meta.stringToEnum(@TypeOf(usual.edge), t.edge) orelse usual.edge,
    };
    inline for (comptime std.meta.fieldNames(Colors), 0..) |name, i| if (@field(t.colors, name)) |c| {
        x.colors[i] = hex(c) orelse return error.NoSkin;
    };
    return x;
}
/// Six digits, with or without a sign in front.
pub fn hex(text: []const u8) ?u32 {
    const t = std.mem.trimStart(u8, std.mem.trim(u8, text, " "), "#");
    if (t.len != 6) return null;
    for (t) |c| if (!std.ascii.isHex(c)) return null;
    return std.fmt.parseInt(u32, t, 16) catch null;
}
pub fn same(a: *const Skin, b: *const Skin) bool {
    return std.mem.eql(u32, &a.colors, &b.colors) and a.kit == b.kit and std.meta.eql(a.parts, b.parts) and std.mem.eql(u8, a.name.text(), b.name.text());
}

const expect = std.testing.expect;
test "every built-in skin can be read, tells its colors apart and has a name of its own" {
    var all: [built]Skin = undefined;
    makeAll(&all);
    try expect(all[0].standard() and !all[1].standard());
    for (&all, 0..) |*x, i| {
        errdefer std.debug.print("{s}\n", .{x.name.text()});
        for (all[0..i]) |*y| try expect(!std.mem.eql(u8, x.name.text(), y.name.text()));
        try expect(x.name.len > 0 and x.name.len <= 14 and x.group != .own);
        for ([_]Tone{ .back, .panel, .raised }) |on| {
            try expect(Ink.contrast(x.get(.text), x.get(on)) >= 7);
            // Small letters, everywhere they stand.
            try expect(Ink.contrast(x.get(.soft), x.get(on)) >= @as(f32, if (on == .raised) 3.5 else 4.45));
        }
        for (x.colors[Ink.greys..inks], Ink.greys..) |c, k| {
            try expect(@min(Ink.contrast(c, x.get(.back)), Ink.contrast(c, x.get(.panel))) >= 4.45);
            // Tracks differ by their color.
            for (x.colors[Ink.greys..k]) |d| {
                const a = Ink.lab(c);
                const b = Ink.lab(d);
                const far = @sqrt((a.l - b.l) * (a.l - b.l) + (a.a - b.a) * (a.a - b.a) + (a.b - b.b) * (a.b - b.b));
                try expect(far > @as(f32, if (x.group == .dark) 0.03 else 0.045));
            }
        }
        // Recording is red wherever one looks.
        const red = Ink.lab(x.get(.red));
        try expect(red.a > 0.08 and red.a > @abs(red.b) * 0.7);
        if (x.group == .clear) try expect(x.worst().ratio >= 6.9);
    }
}
test "a tint of a panel becomes the same tint in every skin" {
    const mix = @import("../../screen.zig").mix;
    var all: [built]Skin = undefined;
    makeAll(&all);
    var ink: Ink = undefined;
    for (all[1..]) |*x| {
        x.inkOf(&ink);
        for ([_]u32{ 1, 2, 3, 5, 7 }) |part| for ([_]Tone{ .back, .panel, .raised }) |under| for (Ink.greys..inks) |on| {
            const got = Ink.lab(ink.of(mix(plain.get(under), plain.colors[on], part, 8)));
            const want = Ink.lab(mix(x.get(under), x.colors[on], part, 8));
            const far = @sqrt((got.l - want.l) * (got.l - want.l) + (got.a - want.a) * (got.a - want.a) + (got.b - want.b) * (got.b - want.b));
            // A bit of violet on dark blue is nearly a grey, and strays the furthest.
            try expect(far < @as(f32, if (part == 1) 0.09 else 0.05));
        };
    }
}
test "a skin is written as text and comes back, and nonsense does not" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var all: [built]Skin = undefined;
    makeAll(&all);
    for (&all) |*x| {
        const text = try std.json.Stringify.valueAlloc(a, try x.told(a), .{ .emit_null_optional_fields = false });
        const back = try std.json.parseFromSliceLeaky(Text, a, text, .{ .ignore_unknown_fields = true });
        try expect((try heard(&back)).same(x));
    }
    // A few colors are enough.
    const few = try heard(&.{ .name = "Few", .colors = .{ .back = "102030" }, .knob = "nothing" });
    try expect(few.get(.back) == 0x102030 and few.get(.text) == plain.get(.text) and few.parts.knob == .neon);
    try std.testing.expectError(error.NoSkin, heard(&.{ .name = " " }));
    try std.testing.expectError(error.NoSkin, heard(&.{ .name = "x", .colors = .{ .back = "red" } }));
    try std.testing.expectError(error.NoSkin, heard(&.{ .name = "x", .symbiosis_skin = 2 }));
    try expect(hex("#12aBcF").? == 0x12abcf and hex("12345") == null and hex("+12345") == null and hex("1_2345") == null);
}
