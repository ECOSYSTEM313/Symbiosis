//! What hardware of a time is made of. A kit says which knobs, faders and meters belong
//! together, and the colors of their plastic, metal and paper. All other colors come
//! from the skin, so that every kit goes with every skin.
const Skin = @import("skin.zig");
const Knob = @import("knobs.zig").Knob;
const Fader = @import("faders.zig").Fader;
const Meter = @import("meters.zig").Meter;

pub const Kit = enum {
    sixties,
    seventies,
    eighties,
    nineties,
    modern,
    toy,

    pub const names = [_][]const u8{ "60s", "70s", "80s", "90s", "MODERN", "TOY" };
    pub const about = [_][]const u8{
        "Bakelite and brass, needles on warm paper",
        "Fluted aluminium, chrome faders, plasma bars",
        "Soft caps with light rings, LED ladders",
        "Rings of lamps, grey plastic, LCD bars",
        "Plain arcs and flat bars",
        "Round, soft and colorful",
    };
    pub fn parts(k: Kit) Parts {
        return switch (k) {
            .sixties => .{ .knob = .bakelite, .fader = .wedge, .meter = .needle },
            .seventies => .{ .knob = .fluted, .fader = .chrome, .meter = .plasma },
            .eighties => .{ .knob = .soft, .fader = .saddle, .meter = .ladder },
            .nineties => .{ .knob = .ring, .fader = .wood, .meter = .lcd },
            .modern => .{ .knob = .arc, .fader = .flat, .meter = .bar },
            .toy => .{ .knob = .bubble, .fader = .pebble, .meter = .dots },
        };
    }
};
pub const Parts = struct { knob: Knob, fader: Fader, meter: Meter };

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

fn own(kit: Kit) Palette {
    return switch (kit) {
        .sixties => .{ .glass = 0x15120e, .core = 0x15120e, .raised = 0x3a3228, .line = 0x524739, .trim = 0x8b673c, .text = 0xf6ebd6, .muted = 0xb9aa90, .accent = 0xe8b566, .fine = 0x87c67a, .warn = 0xf0ba54, .clip = 0xd9483b, .paper = 0xf2dfb4, .print = 0x3a2e22, .needle = 0xa8281c, .body = 0x161412, .cap = 0x26211c, .mark = 0xf6ebd6 },
        .seventies => .{ .glass = 0x14191d, .core = 0x14191d, .raised = 0x35404a, .line = 0x485662, .trim = 0x7c4e2c, .text = 0xf3ead8, .muted = 0xa8b5be, .accent = 0xeeb875, .fine = 0x73dfb0, .warn = 0xf7bc60, .clip = 0xff6356, .paper = 0xeddcb4, .print = 0x453a2f, .needle = 0x952c1c, .body = 0x1b2024, .cap = 0xc7ced4, .mark = 0x15191d },
        .eighties => .{ .glass = 0x0f121a, .core = 0x0f121a, .raised = 0x2a3245, .line = 0x3c4761, .trim = 0x45d8e8, .text = 0xeef3ff, .muted = 0x98a6c4, .accent = 0x45e1ec, .fine = 0x3be882, .warn = 0xffd23f, .clip = 0xff3b5c, .paper = 0x131a24, .print = 0x66e6f2, .needle = 0xff5a8a, .body = 0x171b24, .cap = 0x323b4e, .mark = 0xffffff },
        .nineties => .{ .glass = 0x10140f, .core = 0x1a1d1f, .raised = 0x3a3e42, .line = 0x50565c, .trim = 0x7f868d, .text = 0xe8ebee, .muted = 0xa4abb2, .accent = 0x7fe07a, .fine = 0x7fe07a, .warn = 0xffd23f, .clip = 0xff5148, .paper = 0xa9c08a, .print = 0x26301c, .needle = 0x1b2413, .body = 0x2b2e31, .cap = 0x44494e, .mark = 0xf2f4f5 },
        .modern => .{ .glass = 0x12141c, .core = 0x12141c, .raised = 0x252a3a, .line = 0x2f3548, .trim = 0x45dcc0, .text = 0xe9ecf5, .muted = 0x8a91a6, .accent = 0x45dcc0, .fine = 0x45dcc0, .warn = 0xffd23f, .clip = 0xff5d73, .paper = 0x141822, .print = 0x8a91a6, .needle = 0x45dcc0, .body = 0x191d28, .cap = 0x252b3b, .mark = 0xe9ecf5 },
        .toy => .{ .glass = 0x1c2030, .core = 0x1c2030, .raised = 0x39405a, .line = 0x4a5272, .trim = 0xffd166, .text = 0xfdfbff, .muted = 0xb6bdd6, .accent = 0x7ce0d3, .fine = 0x7be495, .warn = 0xffd166, .clip = 0xff6b81, .paper = 0xfff4dc, .print = 0x55506b, .needle = 0xff6b81, .body = 0x4b5478, .cap = 0xf4ecff, .mark = 0x3a3358 },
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
        p.trim = if (skin.kit == .sixties or skin.kit == .seventies) p.trim else skin.get(.teal);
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
