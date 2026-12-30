//! Modular vintage & modern GUI theme system for Symbiosis.
//! Controls the session-wide Look & Feel (60s, 70s, 80s, Modern eras, 8 colorways,
//! 6 hardware knob styles, 4 fader styles, 4 meter styles, 5 faceplates) plus
//! per-device and per-chain custom GUI overrides via StudioBuilder.
const std = @import("std");
const Screen = @import("../../screen.zig");
pub const palette = @import("palette.zig");
pub const knobs = @import("knobs.zig");
pub const faders = @import("faders.zig");
pub const meters = @import("meters.zig");
pub const builder = @import("studio_builder.zig");

pub const Era = palette.Era;
pub const Colorway = palette.Colorway;
pub const Faceplate = palette.Faceplate;
pub const Palette = palette.Palette;
pub const KnobStyle = knobs.KnobStyle;
pub const FaderStyle = faders.FaderStyle;
pub const MeterStyle = meters.MeterStyle;
pub const StudioBuilder = builder.StudioBuilder;

pub const Look = struct {
    era: Era = .modern,
    colorway: Colorway = .studio,
    faceplate: Faceplate = .chassis,
    knob: KnobStyle = .modern_arc,
    fader: FaderStyle = .chrome_70s,
    meter: MeterStyle = .led_80s,
    studio: StudioBuilder = .{},

    /// One-click era layout switch: configures authentic era-matched knobs,
    /// faders, meters, and faceplate while preserving any custom studio overrides.
    pub fn applyEra(l: *Look, era: Era) void {
        l.era = era;
        switch (era) {
            .era_60s => {
                l.faceplate = .cream;
                l.knob = .bakelite_60s;
                l.fader = .bakelite_60s;
                l.meter = .vu_60s;
            },
            .era_70s => {
                l.faceplate = .walnut;
                l.knob = .marconi_70s;
                l.fader = .chrome_70s;
                l.meter = .plasma_70s;
            },
            .era_80s => {
                l.faceplate = .midnight;
                l.knob = .ssl_80s;
                l.fader = .ssl_80s;
                l.meter = .led_80s;
            },
            .modern => {
                l.faceplate = .chassis;
                l.knob = .modern_arc;
                l.fader = .modern_flat;
                l.meter = .modern_bar;
            },
        }
    }

    pub fn cycleColorway(l: *Look, by: i32) void {
        const n: i32 = @intCast(Colorway.names.len);
        const cur: i32 = @intCast(@backingInt(l.colorway));
        l.colorway = @fromBackingInt(@intCast(@mod(cur + by, n)));
    }

    pub fn cycleKnob(l: *Look, by: i32) void {
        const n: i32 = @intCast(KnobStyle.names.len);
        const cur: i32 = @intCast(@backingInt(l.knob));
        l.knob = @fromBackingInt(@intCast(@mod(cur + by, n)));
    }

    pub fn cycleFader(l: *Look, by: i32) void {
        const n: i32 = @intCast(FaderStyle.names.len);
        const cur: i32 = @intCast(@backingInt(l.fader));
        l.fader = @fromBackingInt(@intCast(@mod(cur + by, n)));
    }

    pub fn cycleMeter(l: *Look, by: i32) void {
        const n: i32 = @intCast(MeterStyle.names.len);
        const cur: i32 = @intCast(@backingInt(l.meter));
        l.meter = @fromBackingInt(@intCast(@mod(cur + by, n)));
    }

    pub fn colors(l: *const Look) Palette {
        return palette.build(l.era, l.colorway, l.faceplate);
    }

    /// Resolve effective palette & knob style for a specific module (checking StudioBuilder overrides).
    pub fn colorsForDevice(l: *const Look, module_id: u32) struct { p: Palette, knob: KnobStyle } {
        if (l.studio.deviceOf(module_id)) |ov| {
            return .{
                .p = palette.build(ov.era orelse l.era, ov.colorway orelse l.colorway, ov.faceplate orelse l.faceplate),
                .knob = ov.knob orelse l.knob,
            };
        }
        return .{ .p = l.colors(), .knob = l.knob };
    }

    pub fn drawKnob(l: *const Look, g: *Screen, module_id: u32, x: i32, y: i32, small: bool, from: f32, value: f32, accent: u32) void {
        const resolved = l.colorsForDevice(module_id);
        knobs.draw(g, resolved.knob, &resolved.p, x, y, small, from, value, accent);
    }

    pub fn drawFader(l: *const Look, g: *Screen, x: i32, y: i32, ink: u32, main: bool) void {
        const p = l.colors();
        faders.drawCap(g, l.fader, &p, x, y, ink, main);
    }

    pub fn drawMeter(l: *const Look, g: *Screen, x: i32, y: i32, w: i32, travel: i32, lit: i32, unity: i32, clip: bool) void {
        const p = l.colors();
        meters.drawVertical(g, l.meter, &p, x, y, w, travel, lit, unity, clip);
    }

    pub fn drawBridge(l: *const Look, g: *Screen, x: i32, y: i32, w: i32, h: i32, db_val: f32) void {
        const p = l.colors();
        meters.drawBridge(g, l.meter, &p, x, y, w, h, db_val);
    }
};

const testing = std.testing;
test "Vintage & Modern theme eras, colorways, knobs, faders, meters and StudioBuilder render cleanly" {
    var screen = Screen{};
    defer screen.deinit();
    screen.resize(1000, 640);
    try testing.expect(screen.ensure());

    var look = Look{};
    for (std.enums.values(Era)) |era| {
        look.applyEra(era);
        for (std.enums.values(Colorway)) |cw| {
            look.colorway = cw;
            const p = look.colors();
            try testing.expect(p.text != p.face);
            look.drawFader(&screen, 100, 200, p.accent, false);
            look.drawMeter(&screen, 140, 100, 15, 160, 90, 110, false);
            look.drawBridge(&screen, 200, 60, 120, 65, -6.0);
        }
    }
    for (std.enums.values(KnobStyle)) |ks| {
        look.knob = ks;
        look.drawKnob(&screen, 0, 80, 80, false, 0, 0.65, 0x45dcc0);
        look.drawKnob(&screen, 0, 140, 80, true, 0.5, 0.75, 0xeeb875);
    }

    // StudioBuilder per-device override takes precedence over session defaults.
    look.applyEra(.modern);
    look.studio.setDevice(.{ .module_id = 42, .era = .era_60s, .knob = .chicken_head, .colorway = .amber });
    const dev = look.colorsForDevice(42);
    try testing.expectEqual(KnobStyle.chicken_head, dev.knob);
    try testing.expectEqual(look.colors().face, look.colorsForDevice(99).p.face);
    look.drawKnob(&screen, 42, 200, 80, false, 0, 0.5, dev.p.accent);
}
