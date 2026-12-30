//! Semantic color tokens for Symbiosis's modular vintage & modern GUI system.
//! Combines Era (60s, 70s, 80s, Modern), Colorway (8 studio schemes), and
//! Faceplate material into one coherent, high-contrast palette.
const Screen = @import("../../screen.zig");

pub const Era = enum {
    era_60s,
    era_70s,
    era_80s,
    modern,

    pub const names = [_][]const u8{ "60s", "70s", "80s", "Modern" };
    pub const titles = [_][]const u8{
        "1960s Tube Console",
        "1970s Neve / Moog",
        "1980s SSL / Lexicon",
        "Modern Symbiosis",
    };
};

pub const Colorway = enum {
    studio,
    walnut,
    neve_blue,
    emerald,
    crimson,
    amber,
    neon,
    monochrome,

    pub const names = [_][]const u8{
        "Studio",
        "Walnut",
        "Neve Blue",
        "Emerald",
        "Crimson",
        "Amber",
        "Neon",
        "Mono",
    };
};

pub const Faceplate = enum {
    chassis,
    brushed,
    cream,
    walnut,
    midnight,

    pub const names = [_][]const u8{ "Chassis", "Brushed", "Cream", "Walnut", "Midnight" };
};

pub const Palette = struct {
    frame: u32,
    chassis: u32,
    face: u32,
    well: u32,
    raised: u32,
    line: u32,
    trim: u32,
    text: u32,
    muted: u32,
    accent: u32,
    accent_alt: u32,
    lamp_ok: u32,
    lamp_warn: u32,
    lamp_clip: u32,
    vu_paper: u32,
    vu_ink: u32,
    vu_needle: u32,
    knob_body: u32,
    knob_cap: u32,
    knob_pointer: u32,
};

fn baseFor(era: Era) Palette {
    return switch (era) {
        // 1960s British tube desk: warm charcoal/olive bakelite, cream VU, brass accents.
        .era_60s => .{
            .frame = 0x12100d,
            .chassis = 0x201c17,
            .face = 0x2d2720,
            .well = 0x15120e,
            .raised = 0x3a3228,
            .line = 0x524739,
            .trim = 0x8b673c,
            .text = 0xf6ebd6,
            .muted = 0xb9aa90,
            .accent = 0xe8b566,
            .accent_alt = 0xc97b52,
            .lamp_ok = 0x87c67a,
            .lamp_warn = 0xf0ba54,
            .lamp_clip = 0xd9483b,
            .vu_paper = 0xf2dfb4,
            .vu_ink = 0x3a2e22,
            .vu_needle = 0xa8281c,
            .knob_body = 0x161412,
            .knob_cap = 0x26211c,
            .knob_pointer = 0xf6ebd6,
        },
        // 1970s Neve / API / Moog: slate-blue steel, walnut trim, silver Marconi caps, amber plasma.
        .era_70s => .{
            .frame = 0x111518,
            .chassis = 0x1e252b,
            .face = 0x2a333b,
            .well = 0x14191d,
            .raised = 0x35404a,
            .line = 0x485662,
            .trim = 0x7c4e2c,
            .text = 0xf3ead8,
            .muted = 0xa8b5be,
            .accent = 0xeeb875,
            .accent_alt = 0x6ca8d9,
            .lamp_ok = 0x73dfb0,
            .lamp_warn = 0xf7bc60,
            .lamp_clip = 0xff6356,
            .vu_paper = 0xeddcb4,
            .vu_ink = 0x453a2f,
            .vu_needle = 0x952c1c,
            .knob_body = 0x1b2024,
            .knob_cap = 0xc7ced4,
            .knob_pointer = 0x15191d,
        },
        // 1980s SSL / Lexicon / Roland: deep matte graphite, cyan/magenta accents, LED ladders.
        .era_80s => .{
            .frame = 0x0b0d12,
            .chassis = 0x151923,
            .face = 0x202634,
            .well = 0x0f121a,
            .raised = 0x2a3245,
            .line = 0x3c4761,
            .trim = 0x45d8e8,
            .text = 0xeef3ff,
            .muted = 0x98a6c4,
            .accent = 0x45e1ec,
            .accent_alt = 0xf065b8,
            .lamp_ok = 0x3be882,
            .lamp_warn = 0xffd23f,
            .lamp_clip = 0xff3b5c,
            .vu_paper = 0x131a24,
            .vu_ink = 0x66e6f2,
            .vu_needle = 0xff5a8a,
            .knob_body = 0x171b24,
            .knob_cap = 0x323b4e,
            .knob_pointer = 0x45e1ec,
        },
        // Modern Symbiosis: clean high-contrast dark studio with crisp teal/blue accents.
        .modern => .{
            .frame = 0x0f1117,
            .chassis = 0x161922,
            .face = 0x1d212d,
            .well = 0x12141c,
            .raised = 0x252a3a,
            .line = 0x2f3548,
            .trim = 0x45dcc0,
            .text = 0xe9ecf5,
            .muted = 0x8a91a6,
            .accent = 0x45dcc0,
            .accent_alt = 0x4ea6ff,
            .lamp_ok = 0x45dcc0,
            .lamp_warn = 0xffd23f,
            .lamp_clip = 0xff5d73,
            .vu_paper = 0x141822,
            .vu_ink = 0x8a91a6,
            .vu_needle = 0x45dcc0,
            .knob_body = 0x191d28,
            .knob_cap = 0x252b3b,
            .knob_pointer = 0x45dcc0,
        },
    };
}

pub fn build(era: Era, color: Colorway, faceplate: Faceplate) Palette {
    var p = baseFor(era);
    switch (color) {
        .studio => {},
        .walnut => {
            p.trim = 0x8b5632;
            p.accent = 0xe5a85e;
            p.accent_alt = 0xc87d4b;
            p.face = Screen.mix(p.face, 0x3e2a1c, 1, 4);
        },
        .neve_blue => {
            p.trim = 0x5681a8;
            p.accent = 0x7cb5e8;
            p.accent_alt = 0xe8b970;
            p.face = Screen.mix(p.face, 0x1d344a, 1, 3);
            p.chassis = Screen.mix(p.chassis, 0x152636, 1, 3);
        },
        .emerald => {
            p.trim = 0x2e8568;
            p.accent = 0x4fe3a9;
            p.accent_alt = 0xd9c266;
            p.face = Screen.mix(p.face, 0x153228, 1, 4);
        },
        .crimson => {
            p.trim = 0xa83a44;
            p.accent = 0xf26b78;
            p.accent_alt = 0xf0ba68;
            p.face = Screen.mix(p.face, 0x38191e, 1, 4);
        },
        .amber => {
            p.trim = 0xb8762a;
            p.accent = 0xffb84d;
            p.accent_alt = 0xff854d;
            p.face = Screen.mix(p.face, 0x342414, 1, 4);
        },
        .neon => {
            p.trim = 0xd44ee8;
            p.accent = 0x4ff2ff;
            p.accent_alt = 0xff55c9;
            p.knob_pointer = 0x4ff2ff;
        },
        .monochrome => {
            p.trim = 0x9aa0a8;
            p.accent = 0xe0e4ea;
            p.accent_alt = 0xa4acb8;
            p.knob_pointer = 0xffffff;
        },
    }
    switch (faceplate) {
        .chassis => {},
        .brushed => {
            p.face = Screen.mix(p.face, 0x5c646d, 1, 3);
            p.line = Screen.mix(p.line, 0x8d97a3, 1, 3);
        },
        .cream => {
            p.face = Screen.mix(p.face, 0x4a4236, 1, 2);
            p.raised = Screen.mix(p.raised, 0x5d5344, 1, 2);
            p.text = 0xfbf4e4;
        },
        .walnut => {
            p.chassis = Screen.mix(p.chassis, 0x3b2314, 1, 2);
            p.face = Screen.mix(p.face, 0x482c1a, 1, 3);
            p.trim = 0x9d6439;
        },
        .midnight => {
            p.frame = 0x07090e;
            p.chassis = 0x0d1018;
            p.face = 0x131824;
            p.well = 0x080a10;
        },
    }
    return p;
}
