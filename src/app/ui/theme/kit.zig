//! What hardware of a time is made of. A kit says which knobs, faders and meters belong
//! together, and the colors of their plastic, metal and paper. All other colors come
//! from the skin, so that every kit goes with every skin.
const Skin = @import("skin.zig");
const Knob = @import("knobs.zig").Knob;
const Fader = @import("faders.zig").Fader;
const Meter = @import("meters.zig").Meter;
const Screen = @import("../../screen.zig");

pub const Kit = enum {
    sixties,
    seventies,
    eighties,
    nineties,
    modern,
    toy,
    fifties,
    hifi,
    console,
    synthwave,
    industrial,
    minimal,
    laboratory,
    arcade,
    cyber,
    signals,

    pub const names = [_][]const u8{ "60s", "70s", "80s", "90s", "MODERN", "TOY", "50s", "HI-FI", "CONSOLE", "SYNTHWAVE", "IRON", "MINIMAL", "LAB", "ARCADE", "CYBER", "SIGNALS" };
    pub const about = [_][]const u8{
        "Bakelite and brass, needles on warm paper",
        "Fluted aluminium, chrome faders, plasma bars",
        "Soft caps with light rings, LED ladders",
        "Rings of lamps, grey plastic, LCD bars",
        "Plain arcs and flat bars",
        "Round, soft and colorful",
        "Valve radios: chicken heads, scales and green eyes",
        "Knurled metal, blue-green glass, silver blades",
        "Tall pale caps and stepped meters of a mixing desk",
        "Glowing rings, neon caps and tubes of light",
        "Screws, hex nuts and heavy blocks",
        "Discs, hairlines and nothing to spare",
        "Test gear with scales and glass windows",
        "Loud sweets and big blocks",
        "Segments, brackets and light through wire",
        "Field sets: pointers over engraved scales and screws",
    };
    pub fn parts(k: Kit) Parts {
        return switch (k) {
            .sixties => .{ .knob = .bakelite, .fader = .wedge, .meter = .needle },
            .seventies => .{ .knob = .fluted, .fader = .chrome, .meter = .plasma },
            .eighties => .{ .knob = .soft, .fader = .saddle, .meter = .ladder },
            .nineties => .{ .knob = .ring, .fader = .wood, .meter = .lcd },
            .modern => .{ .knob = .neon, .fader = .ribbed, .meter = .bar },
            .toy => .{ .knob = .bubble, .fader = .pebble, .meter = .dots },
            .fifties => .{ .knob = .chicken, .fader = .wedge, .meter = .eye, .edge = .off },
            .hifi => .{ .knob = .knurl, .fader = .knife, .meter = .vfd, .face = .glass },
            .console => .{ .knob = .tophat, .fader = .british, .meter = .twin, .face = .stripe },
            .synthwave => .{ .knob = .halo, .fader = .neon, .meter = .tube, .face = .fade, .edge = .bloom },
            .industrial => .{ .knob = .hex, .fader = .block, .meter = .blocks, .face = .block, .edge = .hairline },
            .minimal => .{ .knob = .disc, .fader = .hairline, .meter = .hairline, .edge = .off },
            .laboratory => .{ .knob = .dial, .fader = .lens, .meter = .needle, .face = .stripe, .edge = .hairline },
            .arcade => .{ .knob = .jewel, .fader = .candy, .meter = .pearls, .face = .candy, .edge = .neon },
            .cyber => .{ .knob = .segment, .fader = .ribbon, .meter = .spectrum, .face = .wire, .edge = .brackets },
            .signals => .{ .knob = .signal, .fader = .field, .meter = .needle, .face = .stripe, .edge = .hairline },
        };
    }
};
pub const Face = @import("faces.zig").Face;
/// The light around the outline of what has one.
pub const Edge = enum {
    off,
    faint,
    neon,
    bloom,
    hairline,
    brackets,

    pub const names = [_][]const u8{ "Off", "Faint", "Neon", "Bloom", "Hairline", "Brackets" };
    pub fn rim(e: Edge) Screen.Rim {
        return switch (e) {
            .off => .{},
            .faint => .{ .light = 48 },
            .neon => .{ .light = 104 },
            .bloom => .{ .light = 120, .deep = 4 },
            .hairline => .{ .light = 190, .deep = 1 },
            .brackets => .{ .light = 230, .deep = 1, .corners = true },
        };
    }
};
pub const Parts = struct { knob: Knob, fader: Fader, meter: Meter, face: Face = .solid, edge: Edge = .faint };

pub const Palette = struct {
    /// Behind what lights up. It is dark on a light skin too.
    glass: u32,
    /// Under the arc of a flat knob.
    core: u32,
    raised: u32,
    line: u32,
    trim: u32,
    text: u32,
    muted: u32,
    accent: u32,
    fine: u32,
    warn: u32,
    clip: u32,
    paper: u32,
    print: u32,
    needle: u32,
    body: u32,
    cap: u32,
    mark: u32,
};

pub fn own(kit: Kit) Palette {
    return switch (kit) {
        .sixties => .{ .glass = 0x15120e, .core = 0x15120e, .raised = 0x3a3228, .line = 0x524739, .trim = 0x8b673c, .text = 0xf6ebd6, .muted = 0xb9aa90, .accent = 0xe8b566, .fine = 0x87c67a, .warn = 0xf0ba54, .clip = 0xd9483b, .paper = 0xf2dfb4, .print = 0x3a2e22, .needle = 0xa8281c, .body = 0x161412, .cap = 0x26211c, .mark = 0xf6ebd6 },
        .seventies => .{ .glass = 0x14191d, .core = 0x14191d, .raised = 0x35404a, .line = 0x485662, .trim = 0x7c4e2c, .text = 0xf3ead8, .muted = 0xa8b5be, .accent = 0xeeb875, .fine = 0x73dfb0, .warn = 0xf7bc60, .clip = 0xff6356, .paper = 0xeddcb4, .print = 0x453a2f, .needle = 0x952c1c, .body = 0x1b2024, .cap = 0xc7ced4, .mark = 0x15191d },
        .eighties => .{ .glass = 0x0f121a, .core = 0x0f121a, .raised = 0x2a3245, .line = 0x3c4761, .trim = 0x45d8e8, .text = 0xeef3ff, .muted = 0x98a6c4, .accent = 0x45e1ec, .fine = 0x3be882, .warn = 0xffd23f, .clip = 0xff3b5c, .paper = 0x131a24, .print = 0x66e6f2, .needle = 0xff5a8a, .body = 0x171b24, .cap = 0x323b4e, .mark = 0xffffff },
        .nineties => .{ .glass = 0x10140f, .core = 0x1a1d1f, .raised = 0x3a3e42, .line = 0x50565c, .trim = 0x7f868d, .text = 0xe8ebee, .muted = 0xa4abb2, .accent = 0x7fe07a, .fine = 0x7fe07a, .warn = 0xffd23f, .clip = 0xff5148, .paper = 0xa9c08a, .print = 0x26301c, .needle = 0x1b2413, .body = 0x2b2e31, .cap = 0x44494e, .mark = 0xf2f4f5 },
        .modern => .{ .glass = 0x12141c, .core = 0x12141c, .raised = 0x252a3a, .line = 0x2f3548, .trim = 0x45dcc0, .text = 0xe9ecf5, .muted = 0x8a91a6, .accent = 0x45dcc0, .fine = 0x45dcc0, .warn = 0xffd23f, .clip = 0xff5d73, .paper = 0x141822, .print = 0x8a91a6, .needle = 0x45dcc0, .body = 0x191d28, .cap = 0x252b3b, .mark = 0xe9ecf5 },
        .toy => .{ .glass = 0x1c2030, .core = 0x1c2030, .raised = 0x39405a, .line = 0x4a5272, .trim = 0xffd166, .text = 0xfdfbff, .muted = 0xb6bdd6, .accent = 0x7ce0d3, .fine = 0x7be495, .warn = 0xffd166, .clip = 0xff6b81, .paper = 0xfff4dc, .print = 0x55506b, .needle = 0xff6b81, .body = 0x4b5478, .cap = 0xf4ecff, .mark = 0x3a3358 },
        .fifties => .{ .glass = 0x16130f, .core = 0x16130f, .raised = 0x40372a, .line = 0x5c503c, .trim = 0xa8864a, .text = 0xf4ecd8, .muted = 0xbcae90, .accent = 0x8fd9a0, .fine = 0x7fe08a, .warn = 0xf2c14e, .clip = 0xd8503a, .paper = 0xeadcae, .print = 0x35301f, .needle = 0x9a2a1a, .body = 0x1a1712, .cap = 0xd9ccaa, .mark = 0xf4ecd8 },
        .hifi => .{ .glass = 0x0b1013, .core = 0x0b1013, .raised = 0x2c343a, .line = 0x46525a, .trim = 0x9aa6ae, .text = 0xeef6f8, .muted = 0x9db0b8, .accent = 0x6ff7e0, .fine = 0x6ff7e0, .warn = 0xf7d060, .clip = 0xff6a5c, .paper = 0xdfe6e2, .print = 0x17262a, .needle = 0xb8321e, .body = 0x23292d, .cap = 0xc3ccd2, .mark = 0x12171a },
        .console => .{ .glass = 0x121416, .core = 0x121416, .raised = 0x3a3f44, .line = 0x525a61, .trim = 0x8c959c, .text = 0xf0f1ee, .muted = 0xaab0b2, .accent = 0x72c8ff, .fine = 0x62e08c, .warn = 0xffcc40, .clip = 0xff4a40, .paper = 0xe9e4d4, .print = 0x2a2c28, .needle = 0x1c1c1a, .body = 0x2a2e32, .cap = 0xd8d5cc, .mark = 0xf4f2ea },
        .synthwave => .{ .glass = 0x100820, .core = 0x100820, .raised = 0x2c1c50, .line = 0x48307a, .trim = 0xff4fd8, .text = 0xfbefff, .muted = 0xb9a2dd, .accent = 0x35f0ff, .fine = 0x3dffc8, .warn = 0xffe14d, .clip = 0xff3b7a, .paper = 0x180c30, .print = 0x7ef3ff, .needle = 0xff4fd8, .body = 0x1c1036, .cap = 0x33205e, .mark = 0xffffff },
        .industrial => .{ .glass = 0x141311, .core = 0x141311, .raised = 0x3b3933, .line = 0x57544a, .trim = 0xf0b429, .text = 0xf1efe6, .muted = 0xaeaa9c, .accent = 0xf0b429, .fine = 0x9fd66a, .warn = 0xf0b429, .clip = 0xe5533d, .paper = 0x23221d, .print = 0xf0b429, .needle = 0xf0b429, .body = 0x26251f, .cap = 0x8a877c, .mark = 0xf1efe6 },
        .minimal => .{ .glass = 0x101114, .core = 0x101114, .raised = 0x24262b, .line = 0x363940, .trim = 0xdfe2e8, .text = 0xf4f5f7, .muted = 0x989ca6, .accent = 0xdfe2e8, .fine = 0xbfe8c8, .warn = 0xf0d88a, .clip = 0xff6b6b, .paper = 0x17181c, .print = 0xc8ccd4, .needle = 0xf4f5f7, .body = 0x1b1d21, .cap = 0x2b2e34, .mark = 0xf4f5f7 },
        .laboratory => .{ .glass = 0x0e1512, .core = 0x0e1512, .raised = 0x314039, .line = 0x485c52, .trim = 0x8fb0a0, .text = 0xe9f4ee, .muted = 0x9fb6aa, .accent = 0x78f0a8, .fine = 0x78f0a8, .warn = 0xf2d266, .clip = 0xf4634e, .paper = 0xd6e2c8, .print = 0x1f3326, .needle = 0x1f3326, .body = 0x222c27, .cap = 0x5d7268, .mark = 0xf2f8f4 },
        .arcade => .{ .glass = 0x14102a, .core = 0x14102a, .raised = 0x342a66, .line = 0x50429a, .trim = 0xffd23f, .text = 0xfffbf0, .muted = 0xbdb4e6, .accent = 0x52e8ff, .fine = 0x5cf58a, .warn = 0xffd23f, .clip = 0xff4766, .paper = 0x1d1740, .print = 0xfff1b8, .needle = 0xffd23f, .body = 0x2b2258, .cap = 0xffe9a8, .mark = 0x241c4a },
        .cyber => .{ .glass = 0x050b10, .core = 0x050b10, .raised = 0x14303a, .line = 0x1f4a58, .trim = 0x00e5ff, .text = 0xe4fbff, .muted = 0x80b4c0, .accent = 0x00e5ff, .fine = 0x39ffb0, .warn = 0xfff04d, .clip = 0xff2e63, .paper = 0x071218, .print = 0x00e5ff, .needle = 0x00e5ff, .body = 0x0a161d, .cap = 0x14303a, .mark = 0xe4fbff },
        .signals => .{ .glass = 0x10140e, .core = 0x161a12, .raised = 0x3c4334, .line = 0x59624c, .trim = 0xb7974f, .text = 0xeee5c6, .muted = 0xb4ae92, .accent = 0xffbe55, .fine = 0x7dffa0, .warn = 0xffbe55, .clip = 0xe0402c, .paper = 0xd9cda8, .print = 0x22261c, .needle = 0x8c2416, .body = 0x1b1a18, .cap = 0x35332f, .mark = 0xeee5c6 },
    };
}
/// The colors that a part gets in a skin.
pub fn palette(skin: *const Skin) Palette {
    var p = own(skin.kit);
    if (!skin.standard()) {
        p.core = skin.get(.raised);
        p.raised = skin.get(.raised);
        p.line = skin.get(.edge);
        p.text = skin.get(.text);
        p.muted = skin.get(.soft);
        p.accent = skin.get(.teal);
        p.trim = switch (skin.kit) {
            .fifties, .sixties, .seventies, .signals => p.trim,
            else => skin.get(.teal),
        };
        // Lamps light up on dark glass, so they are never as dark as text on paper.
        p.fine = skin.lamp(.green);
        p.warn = skin.lamp(.yellow);
        p.clip = skin.lamp(.red);
    }
    inline for (.{ .{ .body, "body" }, .{ .cap, "cap" }, .{ .mark, "mark" } }) |x| {
        const c = skin.colors[@backingInt(@as(Skin.Tone, x[0]))];
        if (c != Skin.from_kit) @field(p, x[1]) = c;
    }
    return p;
}
