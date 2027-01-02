//! Instruments that are ordinary patches. Around each oscillator stands what it
//! was sold with, or what suits it, and some whole synthesizers have names of
//! their own. In here they are only lists: parts with their settings, and cables
//! between jacks, all by name.
const std = @import("std");
const Module = @import("../rack/module.zig");

pub const Setting = struct { []const u8, i32 };
pub const Part = struct {
    kind: Module.Kind,
    set: []const Setting = &.{},
    /// Stands a row further down.
    under: bool = false,
    /// Offset from the channel row for cabinets with several dedicated rows.
    row_offset: ?u16 = null,
};
/// From a jack of one part to a jack of another.
pub const Cable = struct { u8, []const u8, u8, []const u8 };
/// The first part takes the notes, and the last one gives the sound.
pub const Patch = struct {
    parts: []const Part = &.{},
    cables: []const Cable = &.{},
    /// Whether all of its parts are among these modules.
    pub fn within(x: *const Patch, kinds: []const Module.Kind) bool {
        return for (x.parts) |p| {
            var missing: usize = 0;
            for (x.parts) |q| missing += @intFromBool(q.kind == p.kind);
            for (kinds) |k| missing -|= @intFromBool(k == p.kind);
            if (missing > 0) break false;
        } else true;
    }
};

/// What stands around an oscillator when it becomes an instrument.
const Recipe = struct {
    voices: []const Setting = &.{},
    osc: []const Setting = &.{},
    /// Moves the width of the pulse.
    lfo: ?Part = null,
    /// In the order of the sound. The envelope only moves the last one.
    filters: []const Part = &.{},
    envelope: Part,
    /// If the amplifier has one of its own.
    second: ?Part = null,
    /// Without one, the oscillator has a filter and an amplifier itself.
    amp: ?Part = null,
};
/// The parts of GLIESE_710: a filter that opens from `cutoff` by `sweep` percent
/// of four octaves, and one envelope with these times and this sustain.
fn plain(osc: []const Setting, comptime filter: [3]i32, comptime envelope: [4]i32, comptime level: i32) Recipe {
    return .{
        .osc = osc,
        .filters = &.{.{ .kind = .filter, .set = &.{ .{ "CUTOFF", filter[0] }, .{ "RESO", filter[1] }, .{ "CV AMT", filter[2] }, .{ "KEY", if (filter[2] == 0) 0 else 40 } } }},
        .envelope = .{ .kind = .adsr, .set = &.{ .{ "ATTACK", envelope[0] }, .{ "DECAY", envelope[1] }, .{ "SUSTAIN", envelope[2] }, .{ "RELEASE", envelope[3] } } },
        .amp = .{ .kind = .amp, .set = &.{.{ "LEVEL", level }} },
    };
}
fn recipe(osc: Module.Kind) Recipe {
    return switch (osc) {
        // A Minimoog with one of its three oscillators.
        .model_d => .{
            .osc = &.{.{ "LEVEL", 80 }},
            .filters = &.{.{ .kind = .ladder, .set = &.{ .{ "CUTOFF", 330 }, .{ "RESO", 34 }, .{ "CV AMT", 44 }, .{ "KEY", 33 }, .{ "DRIVE DB", 7 }, .{ "AGE", 25 } } }},
            .envelope = .{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 650 }, .{ "SUSTAIN", 30 }, .{ "RELEASE", 280 }, .{ "VELO", 35 } } },
            .second = .{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 1200 }, .{ "SUSTAIN", 75 }, .{ "RELEASE", 250 } } },
            .amp = .{ .kind = .cem3360, .set = &.{.{ "LEVEL", 38 }} },
        },
        // The modules of the modular system. Every note starts the wave at the
        // same place.
        .vesta1_vco => .{
            .osc = &.{ .{ "SINE", 45 }, .{ "SAW", 55 } },
            .filters = &.{.{ .kind = .vesta1_vcf, .set = &.{ .{ "MODE", 2 }, .{ "CUTOFF", 420 }, .{ "WIDTH", 45 }, .{ "RESO", 40 }, .{ "CV AMT", 38 }, .{ "KEY", 50 }, .{ "DRIVE DB", 4 } } }},
            .envelope = .{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 5 }, .{ "DECAY", 900 }, .{ "SUSTAIN", 35 }, .{ "RELEASE", 400 }, .{ "VELO", 30 } } },
            .second = .{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 1500 }, .{ "SUSTAIN", 75 }, .{ "RELEASE", 350 } } },
            .amp = .{ .kind = .cem3360, .set = &.{.{ "LEVEL", 60 }} },
        },
        // What the first Prophet-5 was made of.
        .ssm2030 => .{
            .osc = &.{ .{ "SAW", 70 }, .{ "PULSE", 45 }, .{ "WIDTH", 40 } },
            .filters = &.{.{ .kind = .ssm2040, .set = &.{ .{ "CUTOFF", 650 }, .{ "RESO", 34 }, .{ "CV AMT", 36 }, .{ "KEY", 45 }, .{ "DRIVE DB", 4 }, .{ "BASS", 20 } } }},
            .envelope = .{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 4 }, .{ "DECAY", 700 }, .{ "SUSTAIN", 35 }, .{ "RELEASE", 350 }, .{ "VELO", 40 } } },
            .second = .{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 1500 }, .{ "SUSTAIN", 70 }, .{ "RELEASE", 350 } } },
            .amp = .{ .kind = .cem3360, .set = &.{.{ "LEVEL", 53 }} },
        },
        // A wave between the saw and the pulse, which a slow triangle moves on.
        .discrete_vco => .{
            .osc = &.{ .{ "SHAPE", 130 }, .{ "WIDTH", 45 }, .{ "PWM AMT", 45 } },
            .lfo = .{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 35 } } },
            .filters = &.{.{ .kind = .sem_vcf, .set = &.{ .{ "CUTOFF", 750 }, .{ "RESO", 45 }, .{ "CV AMT", 34 }, .{ "KEY", 45 } } }},
            .envelope = .{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 5 }, .{ "DECAY", 900 }, .{ "SUSTAIN", 45 }, .{ "RELEASE", 450 } } },
            .amp = .{ .kind = .cem3360, .set = &.{.{ "LEVEL", 44 }} },
        },
        // The chip is a whole voice, but for its two envelopes.
        .cem3394 => .{
            .osc = &.{ .{ "PULSE", 40 }, .{ "WIDTH", 40 }, .{ "CUTOFF", 550 }, .{ "RESO", 38 }, .{ "CV AMT", 38 }, .{ "KEY", 45 }, .{ "LEVEL", 40 } },
            .envelope = .{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 600 }, .{ "SUSTAIN", 30 }, .{ "RELEASE", 300 } } },
            .second = .{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 1200 }, .{ "SUSTAIN", 65 }, .{ "RELEASE", 300 }, .{ "VELO", 60 } } },
        },
        // One envelope for everything, and a slow triangle for the pulse.
        .juno_dco => .{
            .osc = &.{ .{ "SAW", 60 }, .{ "PULSE", 60 }, .{ "SUB", 35 }, .{ "WIDTH", 50 }, .{ "PWM AMT", 60 } },
            .lfo = .{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 60 } } },
            .filters = &.{.{ .kind = .ir3109, .set = &.{ .{ "CUTOFF", 700 }, .{ "RESO", 18 }, .{ "CV AMT", 32 }, .{ "KEY", 45 } } }},
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 8 }, .{ "DECAY", 900 }, .{ "SUSTAIN", 55 }, .{ "RELEASE", 420 } } },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 28 }} },
        },
        // One voice, whose notes slide where they overlap. Hard keys open the
        // filter further, and the amplifier falls slowly by itself.
        .acid_vco => .{
            .voices = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 70 }, .{ "LEGATO", 1 } },
            .filters = &.{.{ .kind = .diode_ladder, .set = &.{ .{ "CUTOFF", 260 }, .{ "RESO", 78 }, .{ "CV AMT", 46 }, .{ "KEY", 0 }, .{ "DRIVE DB", 3 } } }},
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 420 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 420 }, .{ "VELO", 75 } } },
            .second = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 2800 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 12 } } },
            .amp = .{ .kind = .ba662, .set = &.{ .{ "LEVEL", 210 }, .{ "VELO", 45 } } },
        },
        // Highpass before lowpass, both of them able to scream.
        .ms_vco => .{
            .osc = &.{ .{ "SAW", 70 }, .{ "PULSE", 50 }, .{ "WIDTH", 35 } },
            .filters = &.{
                .{ .kind = .korg35, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 45 }, .{ "RESO", 35 }, .{ "CV AMT", 0 }, .{ "KEY", 0 } } },
                .{ .kind = .korg35, .set = &.{ .{ "CUTOFF", 500 }, .{ "RESO", 62 }, .{ "CV AMT", 40 }, .{ "KEY", 25 }, .{ "DRIVE DB", 3 } } },
            },
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 500 }, .{ "SUSTAIN", 35 }, .{ "RELEASE", 200 } } },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 46 }} },
        },
        // Three buzzing tubes, an octave from each to the next, and a filter that makes
        // vowels of them.
        .gas_tubes => .{
            .osc = &.{ .{ "OCTAVE", 1 }, .{ "MASTER", 35 }, .{ "LEVEL 1", 45 }, .{ "DIVIDE 2", 4 }, .{ "LEVEL 2", 25 } },
            .filters = &.{.{ .kind = .bridge_vcf, .set = &.{ .{ "CUTOFF", 700 }, .{ "RESO", 45 }, .{ "CV AMT", 32 }, .{ "KEY", 40 } } }},
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 12 }, .{ "DECAY", 900 }, .{ "SUSTAIN", 45 }, .{ "RELEASE", 300 } } },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 40 }} },
        },
        .rm_saw, .rm_string, .mn_core, .pr_core, .ap_core, .vu_core, .vu_phase, .vu_wave, .consus7_vco => .{
            .envelope = .{ .kind = .rc_envelope },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 45 }} },
        },
        // Turn the free-running pink source into pitched breath. The
        // resonant OTA bank follows the keyboard at an octave per volt.
        .consus7_random => .{
            .osc = &.{.{ "Pink", 12 }},
            .filters = &.{.{ .kind = .ir3109, .set = &.{ .{ "CUTOFF", 262 }, .{ "RESO", 99 }, .{ "CV AMT", 0 }, .{ "KEY", 100 } } }},
            .envelope = .{ .kind = .rc_envelope },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 45 }} },
        },
        .pales3_tide => .{
            .osc = &.{ .{ "B Fine", 8 }, .{ "B Shape", 68 } },
            .envelope = .{ .kind = .rc_envelope },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 45 }} },
        },
        .pluto1_vco => .{
            .filters = &.{.{ .kind = .pluto1_vcf }},
            .envelope = .{ .kind = .rc_envelope },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 55 }} },
        },
        .cem3340 => .{
            .osc = &.{ .{ "SAW", 70 }, .{ "PULSE", 40 }, .{ "SUB", 35 }, .{ "WIDTH", 42 } },
            .filters = &.{.{ .kind = .ladder, .set = &.{ .{ "CUTOFF", 420 }, .{ "RESO", 32 }, .{ "CV AMT", 42 }, .{ "KEY", 40 }, .{ "DRIVE DB", 4 } } }},
            .envelope = .{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 4 }, .{ "DECAY", 700 }, .{ "SUSTAIN", 40 }, .{ "RELEASE", 300 } } },
            .amp = .{ .kind = .ba662, .set = &.{.{ "LEVEL", 60 }} },
        },
        .analog => plain(&.{}, .{ 1000, 22, 55 }, .{ 5, 600, 45, 300 }, 55),
        .wavetable => plain(&.{}, .{ 1200, 20, 55 }, .{ 5, 500, 50, 300 }, 31),
        .space => plain(&.{}, .{ 1800, 12, 50 }, .{ 8, 900, 55, 400 }, 28),
        .terrain => plain(&.{}, .{ 1800, 12, 50 }, .{ 8, 900, 55, 400 }, 27),
        .protein_osc => plain(&.{}, .{ 6000, 5, 30 }, .{ 4, 900, 60, 350 }, 40),
        // These make their own harmonics come and go, so the filter stays open.
        .fm => plain(&.{ .{ "INDEX", 120 }, .{ "DECAY MS", 700 }, .{ "SUSTAIN", 20 } }, .{ 6000, 0, 25 }, .{ 2, 1200, 45, 350 }, 50),
        .arcade => plain(&.{.{ "INDEX", 60 }}, .{ 12000, 0, 0 }, .{ 1, 1500, 85, 300 }, 29),
        .granular => plain(&.{}, .{ 5000, 5, 25 }, .{ 120, 1000, 80, 900 }, 57),
        .string => plain(&.{ .{ "DECAY", 78 }, .{ "BRIGHT", 62 } }, .{ 9000, 0, 0 }, .{ 1, 6000, 70, 300 }, 60),
        .chip => plain(&.{}, .{ 12000, 0, 0 }, .{ 1, 300, 75, 30 }, 11),
        .katydid => plain(&.{}, .{ 12000, 0, 0 }, .{ 2, 700, 60, 220 }, 45),
        .aspen_grove => plain(&.{}, .{ 14000, 0, 10 }, .{ 6, 900, 60, 400 }, 45),
        .opal => plain(&.{}, .{ 9000, 5, 20 }, .{ 12, 1500, 80, 900 }, 62),
        .ruby => plain(&.{}, .{ 6000, 8, 25 }, .{ 5, 900, 70, 350 }, 40),
        .tumbleweed => plain(&.{}, .{ 5000, 10, 30 }, .{ 4, 800, 75, 300 }, 40),
        .ammonite => plain(&.{}, .{ 4000, 20, 30 }, .{ 3, 500, 70, 250 }, 45),
        .lark => plain(&.{}, .{ 14000, 0, 0 }, .{ 220, 600, 90, 900 }, 62),
        // It dies away by itself, and the key lets go of it.
        .driftwood => .{
            .envelope = .{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 1200 } } },
            .amp = .{ .kind = .amp, .set = &.{ .{ "LEVEL", 80 }, .{ "VELO", 0 } } },
        },
        .gossamer => .{
            .osc = &.{ .{ "BODY", 1 }, .{ "LEVEL", 70 } },
            .envelope = .{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 1200 } } },
            .amp = .{ .kind = .amp, .set = &.{ .{ "LEVEL", 80 }, .{ "VELO", 0 } } },
        },
        // The breath is all the envelope that it needs, and the wheel blows.
        .bulrush => .{
            .envelope = .{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 1200 } } },
            .amp = .{ .kind = .amp, .set = &.{ .{ "LEVEL", 70 }, .{ "VELO", 0 } } },
        },
        // A tone goes on until the key is let go, and what is struck has died away before.
        .chameleon => plain(&.{}, .{ 14000, 0, 10 }, .{ 2, 1200, 70, 350 }, 45),
        .taproot => plain(&.{}, .{ 6000, 10, 25 }, .{ 5, 800, 70, 300 }, 45),
        // The West Coast way: no filter, but a gate that is struck by every
        // note and held by the envelope. The amplifier behind it only opens
        // with the key and shuts long after the gate has, so that a voice that
        // is over can rest.
        .lyrebird => .{
            .filters = &.{.{ .kind = .moonflower, .set = &.{ .{ "OPEN", 0 }, .{ "CV AMT", 75 }, .{ "STRIKE", 80 }, .{ "DECAY MS", 500 } } }},
            .envelope = .{ .kind = .adsr, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 700 }, .{ "SUSTAIN", 45 }, .{ "RELEASE", 300 } } },
            .second = .{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 1800 } } },
            .amp = .{ .kind = .amp, .set = &.{ .{ "LEVEL", 100 }, .{ "VELO", 0 } } },
        },
        else => unreachable,
    };
}
fn port(comptime ports: []const Module.Port, comptime jack_name: []const u8) ?Module.Port {
    for (ports) |x| if (std.mem.eql(u8, x.name, jack_name)) return x;
    return null;
}
/// Lays the cables of a recipe. Parts without such a jack go without.
fn around(comptime osc: Module.Kind) Patch {
    comptime {
        const r = recipe(osc);
        const made = Part{ .kind = osc, .set = r.osc };
        var parts: []const Part = &.{.{ .kind = .voices, .set = r.voices }};
        var cables: []const Cable = &.{};
        const lay = struct {
            fn put(list: *[]const Part, x: Part, under: bool) u8 {
                list.* = list.* ++ [_]Part{.{ .kind = x.kind, .set = x.set, .under = under }};
                return list.len - 1;
            }
            fn audioOut(kind: Module.Kind) []const u8 {
                return switch (kind) {
                    .consus7_vco => "Saw",
                    .consus7_random => "Pink",
                    else => "Out",
                };
            }
            fn wire(list: *[]const Cable, all: []const Part, from: u8, out: []const u8, to: u8, in: []const u8) void {
                if (port(Module.describe(all[from].kind).out, out) != null and port(Module.describe(all[to].kind).in, in) != null) list.* = list.* ++ [_]Cable{.{ from, out, to, in }};
            }
        };
        const lfo: ?u8 = if (r.lfo) |x| lay.put(&parts, x, false) else null;
        const first = parts.len;
        if (r.amp != null) _ = lay.put(&parts, made, false);
        const envelope = lay.put(&parts, r.envelope, false);
        const second = if (r.second) |x| lay.put(&parts, x, false) else envelope;
        const source: u8 = if (r.amp == null) lay.put(&parts, made, true) else first;
        lay.wire(&cables, parts, 0, "Pitch", source, "Pitch");
        lay.wire(&cables, parts, 0, "Gate", source, "Gate");
        lay.wire(&cables, parts, 0, "Gate", source, "Start");
        lay.wire(&cables, parts, 0, "Mod", source, "Breath");
        lay.wire(&cables, parts, 0, "Press", source, "Breath");
        if (lfo) |x| lay.wire(&cables, parts, x, "Out", source, "PWM");
        for ([_]u8{ envelope, second }, 0..) |e, i| if (i == 0 or e != envelope) {
            lay.wire(&cables, parts, 0, "Gate", e, "Gate");
            lay.wire(&cables, parts, 0, "Velo", e, "Velo");
        };
        var last = source;
        var opens = source;
        for (r.filters) |x| {
            const f = lay.put(&parts, x, true);
            lay.wire(&cables, parts, last, lay.audioOut(parts[last].kind), f, "In");
            lay.wire(&cables, parts, 0, "Pitch", f, "Pitch");
            last = f;
            opens = f;
        }
        lay.wire(&cables, parts, envelope, "Env", opens, "Cutoff");
        // The wheel of a keyboard opens it, and so does a key that is held down harder.
        lay.wire(&cables, parts, 0, "Mod", opens, "Cutoff");
        lay.wire(&cables, parts, 0, "Press", opens, "Cutoff");
        // A low-pass gate is opened by the same, and struck as well.
        lay.wire(&cables, parts, envelope, "Env", opens, "CV");
        lay.wire(&cables, parts, 0, "Mod", opens, "CV");
        lay.wire(&cables, parts, 0, "Press", opens, "CV");
        lay.wire(&cables, parts, 0, "Gate", opens, "Strike");
        lay.wire(&cables, parts, 0, "Velo", opens, "Velo");
        if (r.amp) |x| {
            const amp = lay.put(&parts, x, true);
            lay.wire(&cables, parts, last, lay.audioOut(parts[last].kind), amp, "In");
            lay.wire(&cables, parts, second, "Env", amp, "CV");
            lay.wire(&cables, parts, 0, "Velo", amp, "Velo");
            lay.wire(&cables, parts, 0, "Spread", amp, "Pan");
        } else lay.wire(&cables, parts, second, "Env", source, "Volume");
        return .{ .parts = parts, .cables = cables };
    }
}
const each = blk: {
    @setEvalBranchQuota(6_000_000);
    var a: std.enums.EnumArray(Module.Kind, Patch) = .initFill(.{});
    for (std.enums.values(Module.Kind)) |k| if (Module.oscillates(k)) a.set(k, around(k));
    break :blk a;
};
/// The instrument around an oscillator.
pub fn of(osc: Module.Kind) *const Patch {
    return each.getPtrConst(osc);
}
/// The patch and the component share their model number.
pub fn name(osc: Module.Kind) []const u8 {
    return switch (osc) {
        // Dropping the suffix merges Pluto1 VCO with DCO and Consus7 VCO with the cabinet.
        .pluto1_vco, .juno_dco, .consus7_vco, .vesta1_vco => Module.describe(osc).name,
        else => shortName(Module.describe(osc).name),
    };
}
pub fn legacyName(osc: Module.Kind) []const u8 {
    return shortName(Module.legacyName(osc));
}
fn shortName(long: []const u8) []const u8 {
    for ([_][]const u8{ " osc", " VCO", " DCO" }) |end| if (std.mem.cutSuffix(u8, long, end)) |x| return x;
    return long;
}

/// Whole synthesizers.
pub const Ready = enum {
    delphi,
    kestrel,
    bison,
    mammoth,
    thunderhead,
    redwood,
    four_winds,
    banyan,
    condor,
    hornbill,
    stork,
    fjord,
    monsoon,
    tidepool,
    baobab,
    firefly,
    lantern,
    kelp_forest,
    bluebell,
    ivory_gull,
    nightjar,
    loon,
    trumpeter,
    red_fox,
    luna_moth,
    ant_colony,
    marsh_frogs,
    // Celestial, in browser order.
    io,
    titan,
    triton,
    mercury,
    saturn,
    neptune,
    europa,
    vega,
    kepler_16b,
    oberon,
    helix,
    andromeda,
    enceladus,
    miranda,
    nereid,
    pleiades,
    rigel,
    hyperion,
    vostok,
    mimas,
    umbriel,
    slide_m3,
    drift_v8,
    vesta1_brass,
    vesta1_orbit,
    pluto1_glass,
    pluto1_wire,
    pluto1_reed,
    pluto1_weight,
    pluto1_ember,
    pluto1_flick,
    pales3,
    cardea6,
    fons4,
    consus7,
    minerva1,
    romulus1,
    romulus1_strings,
    faraday1x,
    vidar_e1,
    digitalis_x,
    substation01,
    scorpio900,
    daphne_ex,
    bode21,
    bode_choir,
    bode_drift,
    // Keep the five serialized Witch King starter IDs stable for projects and track chains.
    dark_lord,
    dark_velvet,
    dark_relay,
    dark_claw,
    dark_hive,

    king_fly,
    kf_hornet,
    kf_house,
    kf_bee,
    kf_ant,
    primo1,
    apollo1,
    vulcan1,
    leto_silk,
    leto_swell,
    leto_orbit,
    leto_scream,
    leto_brass,
    leto_stab,
    leto_cascade,
    leto_velvet,
    ceres_glass,
    ceres_film,
    ceres_wire,
    ceres_volt,
    ceres_relay,
    ceres_lattice,
    ceres_carbon,
    ceres_ember,
    artemis_opal,
    artemis_haze,
    artemis_pearl,
    artemis_lance,
    artemis_arc,
    artemis_loom,
    artemis_bit,
    artemis_rubber,
    octavia_halo,
    octavia_aurora,
    octavia_silica,
    octavia_flare,
    octavia_orbit,
    octavia_rush,
    octavia_mirror,
    octavia_floor,
    traveler_transit,
    traveler_lagoon,
    traveler_ivory,
    traveler_spire,
    traveler_torch,
    traveler_steps,
    traveler_flight,
    traveler_vapor,
    keys_grand,
    keys_upright,
    keys_tine,
    keys_reed,
    keys_stage,
    keys_fm,
    keys_combo,
    keys_felt,
    mallet_wood,
    mallet_bar,
    mallet_wire,
    mallet_skin,
    mallet_plate,
    mallet_pipe,
    mallet_bell,
    mallet_tine,
    helix_ivory,
    helix_crystal,
    helix_aurora,
    helix_halo,
    helix_copper,
    helix_reed,
    helix_grid,
    helix_carbon,
};
pub const pluto1_patches = &[_]Ready{ .pluto1_glass, .pluto1_wire, .pluto1_reed, .pluto1_weight, .pluto1_ember, .pluto1_flick };
pub const cabinets = &[_]Ready{ .enceladus, .miranda, .nereid, .pleiades, .rigel, .hyperion, .vesta1_brass, .vesta1_orbit };
pub const celestial = std.enums.values(Ready)[@backingInt(Ready.io) .. @backingInt(Ready.andromeda) + 1];
const programs = @import("../instruments/poly/bank.zig");
pub fn programRole(k: Ready) ?programs.Role {
    return switch (k) {
        .leto_silk => .pad,
        .leto_swell => .pad,
        .leto_orbit => .pad,
        .leto_scream => .lead,
        .leto_brass => .lead,
        .leto_stab => .arp,
        .leto_cascade => .arp,
        .leto_velvet => .bass,
        .ceres_glass => .pad,
        .ceres_film => .pad,
        .ceres_wire => .lead,
        .ceres_volt => .lead,
        .ceres_relay => .arp,
        .ceres_lattice => .arp,
        .ceres_carbon => .bass,
        .ceres_ember => .bass,
        .artemis_opal => .pad,
        .artemis_haze => .pad,
        .artemis_pearl => .pad,
        .artemis_lance => .lead,
        .artemis_arc => .lead,
        .artemis_loom => .arp,
        .artemis_bit => .arp,
        .artemis_rubber => .bass,
        .octavia_halo => .pad,
        .octavia_aurora => .pad,
        .octavia_silica => .pad,
        .octavia_flare => .lead,
        .octavia_orbit => .lead,
        .octavia_rush => .arp,
        .octavia_mirror => .arp,
        .octavia_floor => .bass,
        .traveler_transit => .pad,
        .traveler_lagoon => .pad,
        .traveler_ivory => .pad,
        .traveler_spire => .lead,
        .traveler_torch => .lead,
        .traveler_steps => .arp,
        .traveler_flight => .arp,
        .traveler_vapor => .bass,
        .keys_grand => .piano,
        .keys_upright => .piano,
        .keys_tine => .piano,
        .keys_reed => .piano,
        .keys_stage => .piano,
        .keys_fm => .piano,
        .keys_combo => .piano,
        .keys_felt => .piano,
        .mallet_wood => .percussion,
        .mallet_bar => .percussion,
        .mallet_wire => .percussion,
        .mallet_skin => .percussion,
        .mallet_plate => .percussion,
        .mallet_pipe => .percussion,
        .mallet_bell => .percussion,
        .mallet_tine => .percussion,
        .helix_ivory => .piano,
        .helix_crystal => .piano,
        .helix_aurora => .pad,
        .helix_halo => .pad,
        .helix_copper => .lead,
        .helix_reed => .lead,
        .helix_grid => .arp,
        .helix_carbon => .bass,

        else => null,
    };
}
pub const About = struct { name: []const u8, what: []const u8, words: []const u8, patch: Patch };
pub fn legacyReadyName(x: Ready) []const u8 {
    return ready.getPtrConst(x).name;
}
const catalog = blk: {
    @setEvalBranchQuota(100_000);
    var labeled = ready;
    for (std.enums.values(Ready)) |k| {
        const id = switch (k) {
            .delphi => "31",
            .kestrel => "32",
            .bison => "33",
            .mammoth => "34",
            .thunderhead => "35",
            .redwood => "36",
            .four_winds => "37",
            .banyan => "38",
            .condor => "39",
            .hornbill => "90",
            .stork => "91",
            .fjord => "92",
            .monsoon => "93",
            .tidepool => "94",
            .baobab => "95",
            .firefly => "96",
            .lantern => "97",
            .kelp_forest => "51",
            .bluebell => "52",
            .ivory_gull => "53",
            .nightjar => "54",
            .loon => "55",
            .trumpeter => "56",
            .red_fox => "57",
            .luna_moth => "58",
            .ant_colony => "59",
            .marsh_frogs => "60",
            .io => "61",
            .titan => "62",
            .triton => "63",
            .mercury => "64",
            .saturn => "65",
            .neptune => "66",
            .europa => "67",
            .vega => "68",
            .kepler_16b, .slide_m3, .drift_v8, .vesta1_brass, .vesta1_orbit, .pluto1_glass, .pluto1_wire, .pluto1_reed, .pluto1_weight, .pluto1_ember, .pluto1_flick, .pales3, .cardea6, .fons4, .consus7, .minerva1, .romulus1, .romulus1_strings, .faraday1x, .vidar_e1, .digitalis_x, .substation01, .scorpio900, .daphne_ex, .bode21, .bode_choir, .bode_drift, .dark_lord, .dark_velvet, .dark_relay, .dark_claw, .dark_hive, .king_fly, .kf_hornet, .kf_house, .kf_bee, .kf_ant, .primo1, .apollo1, .vulcan1, .leto_silk, .leto_swell, .leto_orbit, .leto_scream, .leto_brass, .leto_stab, .leto_cascade, .leto_velvet, .ceres_glass, .ceres_film, .ceres_wire, .ceres_volt, .ceres_relay, .ceres_lattice, .ceres_carbon, .ceres_ember, .helix_ivory, .helix_crystal, .helix_aurora, .helix_halo, .helix_copper, .helix_reed, .helix_grid, .helix_carbon, .artemis_opal, .artemis_haze, .artemis_pearl, .artemis_lance, .artemis_arc, .artemis_loom, .artemis_bit, .artemis_rubber, .octavia_halo, .octavia_aurora, .octavia_silica, .octavia_flare, .octavia_orbit, .octavia_rush, .octavia_mirror, .octavia_floor, .traveler_transit, .traveler_lagoon, .traveler_ivory, .traveler_spire, .traveler_torch, .traveler_steps, .traveler_flight, .traveler_vapor, .keys_grand, .keys_upright, .keys_tine, .keys_reed, .keys_stage, .keys_fm, .keys_combo, .keys_felt, .mallet_wood, .mallet_bar, .mallet_wire, .mallet_skin, .mallet_plate, .mallet_pipe, .mallet_bell, .mallet_tine => continue,
            .oberon => "70",
            .helix => "71",
            .andromeda => "72",
            .enceladus, .miranda, .nereid, .pleiades, .rigel, .hyperion => continue,
            .vostok => "87",
            .mimas => "88",
            .umbriel => "89",
        };
        labeled.getPtr(k).name = legacyReadyName(k) ++ " " ++ id;
    }
    break :blk labeled;
};
pub fn about(x: Ready) *const About {
    return catalog.getPtrConst(x);
}
/// Reject mistakes in factory patches at compile time, before the rack can
/// clamp a setting, overwrite it or fail partway through connecting a cable.
fn validatePart(comptime part: Part, comptime label: []const u8) void {
    const params = Module.describe(part.kind).params;
    for (part.set, 0..) |setting, i| {
        const key, const value = setting;
        const where = label ++ " (" ++ @tagName(part.kind) ++ ")." ++ key;
        for (part.set[0..i]) |prior| {
            if (std.mem.eql(u8, prior[0], key)) @compileError("repeated setting " ++ where);
        }
        for (params) |p| {
            if (!std.mem.eql(u8, p.name, key)) continue;
            if (value < p.min or value > p.max) @compileError("out of range setting " ++ where);
            break;
        } else @compileError("unknown setting " ++ where);
    }
}

/// Cables between parts by their names. Each of them has to fit.
pub fn build(comptime parts: anytype, comptime cables: anytype) Patch {
    comptime {
        // A preset can be compiled independently of the catalogue below.
        @setEvalBranchQuota(500_000);
        const names = std.meta.fieldNames(@TypeOf(parts));
        const number = struct {
            fn f(word: []const u8) u8 {
                for (names, 0..) |n, i| if (std.mem.eql(u8, n, word)) return i;
                @compileError("no part is called " ++ word);
            }
        }.f;
        var list: [names.len]Part = undefined;
        for (&list, names) |*p, n| {
            p.* = @field(parts, n);
            validatePart(p.*, n);
        }
        const keyed = for (list) |p| {
            if (p.kind == .voices) break true;
        } else false;
        var ways: [cables.len]Cable = undefined;
        for (&ways, 0..) |*to, i| {
            const c = cables[i];
            const from = number(@tagName(c[0]));
            const into = number(@tagName(c[2]));
            const route = @tagName(c[0]) ++ "." ++ c[1] ++ " -> " ++ @tagName(c[2]) ++ "." ++ c[3];
            const out = port(Module.describe(list[from].kind).out, c[1]) orelse @compileError("no such output in " ++ route);
            const in = port(Module.describe(list[into].kind).in, c[3]) orelse @compileError("no such input in " ++ route);
            if (!out.type.feeds(in.type)) @compileError("incompatible jacks in " ++ route);
            // A mixer adds all voices up. A part behind it that every voice opens for
            // itself would play that sum once for each key: a chord as many times too loud.
            if (keyed and list[from].kind == .mix and Module.poly(list[into].kind)) @compileError("the voices are added up before " ++ route);
            for (ways[0..i]) |w| {
                if (from == w[0] and into == w[2] and std.mem.eql(u8, w[1], c[1]) and std.mem.eql(u8, w[3], c[3]))
                    @compileError("duplicate cable " ++ route);
            }
            to.* = .{ from, c[1], into, c[3] };
        }
        const a = list;
        const b = ways;
        return .{ .parts = &a, .cables = &b };
    }
}
const ready = blk: {
    @setEvalBranchQuota(4_000_000);
    const arp = @import("../rack/devices/cardea6/patches.zig");
    const vesta = @import("../rack/devices/vesta1/patches.zig");
    const bass = @import("celestial_bass.zig");
    const poly = @import("celestial_poly.zig");
    const stars = @import("celestial.zig");
    const odd = @import("strays.zig");
    const polys = @import("polys.zig");
    const keys = @import("voice_keys.zig");
    break :blk std.enums.EnumArray(Ready, About).init(.{
        .slide_m3 = keys.slide_m3,
        .drift_v8 = keys.drift_v8,
        .io = bass.io,
        .titan = bass.titan,
        .triton = bass.triton,
        .mercury = stars.mercury,
        .saturn = poly.saturn,
        .neptune = poly.neptune,
        .europa = poly.europa,
        .vega = stars.vega,
        .kepler_16b = stars.kepler_16b,
        .oberon = stars.oberon,
        .helix = stars.helix,
        .andromeda = stars.andromeda,
        .enceladus = arp.enceladus,
        .miranda = arp.miranda,
        .nereid = arp.nereid,
        .pleiades = vesta.pleiades,
        .rigel = vesta.rigel,
        .hyperion = vesta.hyperion,
        .vesta1_brass = vesta.vesta1_brass,
        .vesta1_orbit = vesta.vesta1_orbit,
        .pluto1_glass = @import("../rack/devices/pluto1/patches.zig").make(.system1),
        .pluto1_wire = @import("../rack/devices/pluto1/patches.zig").make(.system100),
        .pluto1_reed = @import("../rack/devices/pluto1/patches.zig").make(.sh1),
        .pluto1_weight = @import("../rack/devices/pluto1/patches.zig").make(.sh2),
        .pluto1_ember = @import("../rack/devices/pluto1/patches.zig").make(.sh5),
        .pluto1_flick = @import("../rack/devices/pluto1/patches.zig").make(.sh101),
        .pales3 = @import("../rack/devices/pales3/patches.zig").patch,
        .minerva1 = @import("../rack/devices/minerva1/patches.zig").patch,
        .romulus1_strings = @import("../rack/devices/romulus1/strings.zig").patch,
        .romulus1 = @import("../rack/devices/romulus1/patches.zig").patch,
        .faraday1x = @import("../rack/devices/faraday1x/patch.zig").patch,
        .vidar_e1 = @import("../rack/devices/vidar_e1/patch.zig").patch,
        .digitalis_x = @import("../rack/devices/digitalis_x/patch.zig").patch,
        .substation01 = @import("../rack/devices/substation01/patch.zig").patch,
        .scorpio900 = @import("../rack/devices/scorpio900/patch.zig").patch,
        .daphne_ex = @import("../rack/devices/daphne_ex/patch.zig").patch,
        .bode21 = @import("../rack/devices/bode21/patch.zig").bode21,
        .bode_choir = @import("../rack/devices/bode21/patch.zig").bode_choir,
        .dark_lord = @import("../rack/devices/witch_king/patch.zig").make(0),
        .dark_velvet = @import("../rack/devices/witch_king/patch.zig").make(1),
        .dark_relay = @import("../rack/devices/witch_king/patch.zig").make(2),
        .dark_claw = @import("../rack/devices/witch_king/patch.zig").make(3),
        .dark_hive = @import("../rack/devices/witch_king/patch.zig").hive,
        .bode_drift = @import("../rack/devices/bode21/patch.zig").bode_drift,
        .king_fly = @import("../rack/devices/king_fly/patches.zig").king_fly,
        .kf_hornet = @import("../rack/devices/king_fly/patches.zig").kf_hornet,
        .kf_house = @import("../rack/devices/king_fly/patches.zig").kf_house,
        .kf_bee = @import("../rack/devices/king_fly/patches.zig").kf_bee,
        .kf_ant = @import("../rack/devices/king_fly/patches.zig").kf_ant,
        .primo1 = @import("../rack/devices/primo1/patches.zig").patch,
        .apollo1 = @import("../rack/devices/apollo1/patches.zig").patch,
        .leto_silk = programs.leto_silk,
        .leto_swell = programs.leto_swell,
        .leto_orbit = programs.leto_orbit,
        .leto_scream = programs.leto_scream,
        .leto_brass = programs.leto_brass,
        .leto_stab = programs.leto_stab,
        .leto_cascade = programs.leto_cascade,
        .leto_velvet = programs.leto_velvet,
        .ceres_glass = programs.ceres_glass,
        .ceres_film = programs.ceres_film,
        .ceres_wire = programs.ceres_wire,
        .ceres_volt = programs.ceres_volt,
        .ceres_relay = programs.ceres_relay,
        .ceres_lattice = programs.ceres_lattice,
        .ceres_carbon = programs.ceres_carbon,
        .ceres_ember = programs.ceres_ember,
        .artemis_opal = programs.artemis_opal,
        .artemis_haze = programs.artemis_haze,
        .artemis_pearl = programs.artemis_pearl,
        .artemis_lance = programs.artemis_lance,
        .artemis_arc = programs.artemis_arc,
        .artemis_loom = programs.artemis_loom,
        .artemis_bit = programs.artemis_bit,
        .artemis_rubber = programs.artemis_rubber,
        .octavia_halo = programs.octavia_halo,
        .octavia_aurora = programs.octavia_aurora,
        .octavia_silica = programs.octavia_silica,
        .octavia_flare = programs.octavia_flare,
        .octavia_orbit = programs.octavia_orbit,
        .octavia_rush = programs.octavia_rush,
        .octavia_mirror = programs.octavia_mirror,
        .octavia_floor = programs.octavia_floor,
        .traveler_transit = programs.traveler_transit,
        .traveler_lagoon = programs.traveler_lagoon,
        .traveler_ivory = programs.traveler_ivory,
        .traveler_spire = programs.traveler_spire,
        .traveler_torch = programs.traveler_torch,
        .traveler_steps = programs.traveler_steps,
        .traveler_flight = programs.traveler_flight,
        .traveler_vapor = programs.traveler_vapor,
        .keys_grand = programs.keys_grand,
        .keys_upright = programs.keys_upright,
        .keys_tine = programs.keys_tine,
        .keys_reed = programs.keys_reed,
        .keys_stage = programs.keys_stage,
        .keys_fm = programs.keys_fm,
        .keys_combo = programs.keys_combo,
        .keys_felt = programs.keys_felt,
        .mallet_wood = programs.mallet_wood,
        .mallet_bar = programs.mallet_bar,
        .mallet_wire = programs.mallet_wire,
        .mallet_skin = programs.mallet_skin,
        .mallet_plate = programs.mallet_plate,
        .mallet_pipe = programs.mallet_pipe,
        .mallet_bell = programs.mallet_bell,
        .mallet_tine = programs.mallet_tine,
        .helix_ivory = programs.helix_ivory,
        .helix_crystal = programs.helix_crystal,
        .helix_aurora = programs.helix_aurora,
        .helix_halo = programs.helix_halo,
        .helix_copper = programs.helix_copper,
        .helix_reed = programs.helix_reed,
        .helix_grid = programs.helix_grid,
        .helix_carbon = programs.helix_carbon,

        .vulcan1 = @import("../rack/devices/vulcan1/patches.zig").patch,
        .consus7 = @import("../rack/devices/consus7/patches.zig").patch,
        .fons4 = @import("../rack/devices/fons4/patches.zig").patch,
        .cardea6 = @import("../rack/devices/cardea6/patches.zig").patch,

        .vostok = odd.vostok,
        .mimas = odd.mimas,
        .umbriel = odd.umbriel,
        .hornbill = polys.hornbill,
        .stork = polys.stork,
        .fjord = polys.fjord,
        .monsoon = polys.monsoon,
        .tidepool = polys.tidepool,
        .baobab = polys.baobab,
        .firefly = polys.firefly,
        .lantern = polys.lantern,
        // Two oscillators, and all that they can do to each other. The second one
        // may set back the first, or bend it together with the filter's envelope.
        .delphi = .{ .name = "Delphi", .what = "Two-oscillator synth", .words = "poly-mod sync analog brass strings sync", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "GLIDE BY", 1 }, .{ "DETUNE", 16 } } },
            .lfo = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 560 } } },
            .b = Part{ .kind = .cem3340, .set = &.{ .{ "FINE", 6 }, .{ "SAW", 62 }, .{ "SYNC", 0 } } },
            .a = Part{ .kind = .cem3340, .set = &.{ .{ "SAW", 45 }, .{ "PULSE", 45 }, .{ "WIDTH", 42 }, .{ "SYNC", 0 } } },
            .sweep = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 14 }, .{ "DECAY", 1100 }, .{ "SUSTAIN", 42 }, .{ "RELEASE", 550 }, .{ "VELO", 45 } } },
            .swell = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 5 }, .{ "DECAY", 1600 }, .{ "SUSTAIN", 75 }, .{ "RELEASE", 480 } } },
            .poly = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "ENV", 18 }, .{ "OSC B", 0 }, .{ "FREQ", 0 }, .{ "WIDTH", 100 } } },
            .wheel = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "AUX", 50 }, .{ "FREQ", 1 }, .{ "WIDTH", 30 }, .{ "FILTER", 20 } } },
            .filter = Part{ .kind = .cem3320, .under = true, .set = &.{ .{ "CUTOFF", 620 }, .{ "RESO", 26 }, .{ "CV AMT", 40 }, .{ "KEY", 50 }, .{ "DRIVE DB", 3 }, .{ "BASS", 15 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 27 }, .{ "VELO", 45 }, .{ "PAN AMT", 40 } } },
        }, .{
            .{ .voices, "Pitch", .a, "Pitch" },
            .{ .voices, "Pitch", .b, "Pitch" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .wheel, "Depth" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .voices, "Spread", .amp, "Pan" },
            .{ .lfo, "Out", .wheel, "Aux" },
            .{ .b, "Saw", .a, "Sync" },
            .{ .b, "Triangle", .poly, "Osc B" },
            .{ .sweep, "Env", .poly, "Env" },
            .{ .poly, "Freq", .a, "Pitch" },
            .{ .poly, "Width", .a, "PWM" },
            .{ .poly, "Filter", .filter, "Cutoff" },
            .{ .wheel, "Freq", .a, "Pitch" },
            .{ .wheel, "Freq", .b, "Pitch" },
            .{ .wheel, "Width", .a, "PWM" },
            .{ .wheel, "Filter", .filter, "Cutoff" },
            .{ .a, "Out", .filter, "In" },
            .{ .b, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // One voice for basses and leads. The second oscillator is an octave
        // lower, and also growls in the filter.
        .kestrel = .{ .name = "Kestrel", .what = "Sync lead", .words = "two oscillator mono bass lead analog", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 45 }, .{ "LEGATO", 1 }, .{ "GLIDE BY", 1 } } },
            .lfo = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 540 } } },
            .b = Part{ .kind = .cem3340, .set = &.{ .{ "OCTAVE", -1 }, .{ "SAW", 0 }, .{ "PULSE", 60 }, .{ "SYNC", 0 } } },
            .a = Part{ .kind = .cem3340, .set = &.{ .{ "SAW", 70 }, .{ "PULSE", 30 }, .{ "WIDTH", 30 }, .{ "SYNC", 0 } } },
            .sweep = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 320 }, .{ "SUSTAIN", 12 }, .{ "RELEASE", 200 }, .{ "VELO", 50 } } },
            .swell = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 1200 }, .{ "SUSTAIN", 70 }, .{ "RELEASE", 140 } } },
            .poly = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "ENV", 0 }, .{ "OSC B", 12 }, .{ "FREQ", 0 }, .{ "FILTER", 100 } } },
            .wheel = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "AUX", 50 }, .{ "FREQ", 1 }, .{ "FILTER", 15 } } },
            .filter = Part{ .kind = .cem3320, .under = true, .set = &.{ .{ "CUTOFF", 210 }, .{ "RESO", 48 }, .{ "CV AMT", 52 }, .{ "KEY", 40 }, .{ "DRIVE DB", 8 }, .{ "BASS", 35 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 26 }, .{ "VELO", 40 }, .{ "PAN AMT", 0 } } },
        }, .{
            .{ .voices, "Pitch", .a, "Pitch" },
            .{ .voices, "Pitch", .b, "Pitch" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .wheel, "Depth" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .lfo, "Out", .wheel, "Aux" },
            .{ .b, "Saw", .a, "Sync" },
            .{ .b, "Triangle", .poly, "Osc B" },
            .{ .sweep, "Env", .poly, "Env" },
            .{ .poly, "Freq", .a, "Pitch" },
            .{ .poly, "Width", .a, "PWM" },
            .{ .poly, "Filter", .filter, "Cutoff" },
            .{ .wheel, "Freq", .a, "Pitch" },
            .{ .wheel, "Freq", .b, "Pitch" },
            .{ .wheel, "Filter", .filter, "Cutoff" },
            .{ .a, "Out", .filter, "In" },
            .{ .b, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // One voice with three oscillators side by side, which are never quite in
        // tune. The third one can also shake the others and the filter, by the
        // wheel, and goes down to a slow vibrato for that.
        .bison = .{ .name = "Bison", .what = "Basses and leads", .words = "triple vco mono one-voice bass lead fat analog", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 45 }, .{ "LEGATO", 1 } } },
            .lfo = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 570 } } },
            .three = Part{ .kind = .model_d, .set = &.{ .{ "OCTAVE", -1 }, .{ "FINE", -5 }, .{ "WAVE", 4 }, .{ "LEVEL", 55 }, .{ "SYNC", 0 } } },
            .two = Part{ .kind = .model_d, .set = &.{ .{ "FINE", 6 }, .{ "LEVEL", 58 }, .{ "SYNC", 0 } } },
            .one = Part{ .kind = .model_d, .set = &.{ .{ "LEVEL", 62 }, .{ "SYNC", 0 } } },
            .sweep = Part{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 620 }, .{ "SUSTAIN", 28 }, .{ "RELEASE", 200 }, .{ "VELO", 45 } } },
            .swell = Part{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 2 }, .{ "DECAY", 1000 }, .{ "SUSTAIN", 80 }, .{ "RELEASE", 130 } } },
            .wheel = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "OSC B", 0 }, .{ "AUX", 50 }, .{ "FREQ", 1 }, .{ "FILTER", 15 } } },
            .filter = Part{ .kind = .ladder, .under = true, .set = &.{ .{ "CUTOFF", 280 }, .{ "RESO", 34 }, .{ "CV AMT", 54 }, .{ "KEY", 33 }, .{ "DRIVE DB", 9 }, .{ "BASS", 15 }, .{ "AGE", 20 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 26 }, .{ "VELO", 40 }, .{ "PAN AMT", 0 } } },
        }, .{
            .{ .voices, "Pitch", .one, "Pitch" },
            .{ .voices, "Pitch", .two, "Pitch" },
            .{ .voices, "Pitch", .three, "Pitch" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .wheel, "Depth" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .lfo, "Out", .wheel, "Aux" },
            .{ .three, "Out", .wheel, "Osc B" },
            .{ .one, "Saw", .two, "Sync" },
            .{ .wheel, "Freq", .one, "Pitch" },
            .{ .wheel, "Freq", .two, "Pitch" },
            .{ .wheel, "Filter", .filter, "Cutoff" },
            .{ .one, "Out", .filter, "In" },
            .{ .two, "Out", .filter, "In" },
            .{ .three, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // Two saws that beat, for the feet. Neither of its envelopes falls while a
        // key is down, as the resistors behind the first button of the Taurus have
        // it, and the loud one takes its time.
        .mammoth = .{ .name = "Mammoth", .what = "Bass pedals", .words = "pedal mono one-voice deep sub drone analog", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 80 }, .{ "LEGATO", 1 } } },
            .b = Part{ .kind = .model_d, .set = &.{ .{ "OCTAVE", -1 }, .{ "FINE", 8 }, .{ "LEVEL", 70 }, .{ "SYNC", 0 } } },
            .a = Part{ .kind = .model_d, .set = &.{ .{ "OCTAVE", -1 }, .{ "LEVEL", 75 }, .{ "SYNC", 0 } } },
            .sweep = Part{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 14 }, .{ "DECAY", 4300 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 1500 }, .{ "VELO", 30 } } },
            .swell = Part{ .kind = .vesta1_env, .set = &.{ .{ "ATTACK", 90 }, .{ "DECAY", 1000 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 450 } } },
            .filter = Part{ .kind = .ladder, .under = true, .set = &.{ .{ "CUTOFF", 150 }, .{ "RESO", 32 }, .{ "CV AMT", 30 }, .{ "KEY", 20 }, .{ "DRIVE DB", 10 }, .{ "BASS", 40 }, .{ "AGE", 20 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 22 }, .{ "VELO", 30 }, .{ "PAN AMT", 0 } } },
        }, .{
            .{ .voices, "Pitch", .a, "Pitch" },
            .{ .voices, "Pitch", .b, "Pitch" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .filter, "Cutoff" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .a, "Saw", .b, "Sync" },
            .{ .a, "Out", .filter, "In" },
            .{ .b, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // Three oscillators and a ladder for each of its voices. The third one,
        // an octave lower, can also bend the other two and the filter.
        .thunderhead = .{ .name = "Thunderhead", .what = "Brass and strings", .words = "ladder polyphonic brass strings pad analog", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "GLIDE BY", 1 }, .{ "DETUNE", 14 } } },
            .slow = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 38 } } },
            .lfo = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 550 } } },
            .three = Part{ .kind = .cem3340, .set = &.{ .{ "OCTAVE", -1 }, .{ "FINE", -6 }, .{ "SAW", 0 }, .{ "PULSE", 45 }, .{ "WIDTH", 42 }, .{ "PWM AMT", 45 }, .{ "AGE", 35 }, .{ "SYNC", 0 } } },
            .two = Part{ .kind = .cem3340, .set = &.{ .{ "FINE", 7 }, .{ "SAW", 48 }, .{ "AGE", 35 }, .{ "SYNC", 0 } } },
            .one = Part{ .kind = .cem3340, .set = &.{ .{ "SAW", 52 }, .{ "AGE", 35 }, .{ "SYNC", 0 } } },
            .sweep = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 45 }, .{ "DECAY", 1500 }, .{ "SUSTAIN", 42 }, .{ "RELEASE", 800 }, .{ "VELO", 40 } } },
            .swell = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 22 }, .{ "DECAY", 2200 }, .{ "SUSTAIN", 80 }, .{ "RELEASE", 700 } } },
            .poly = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "ENV", 0 }, .{ "OSC B", 0 }, .{ "FREQ", 12 }, .{ "FILTER", 50 } } },
            .wheel = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "AUX", 50 }, .{ "FREQ", 1 }, .{ "FILTER", 15 } } },
            .filter = Part{ .kind = .ladder, .under = true, .set = &.{ .{ "CUTOFF", 430 }, .{ "RESO", 24 }, .{ "CV AMT", 38 }, .{ "KEY", 50 }, .{ "DRIVE DB", 5 }, .{ "BASS", 25 }, .{ "AGE", 30 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 19 }, .{ "VELO", 45 }, .{ "PAN AMT", 55 } } },
        }, .{
            .{ .voices, "Pitch", .one, "Pitch" },
            .{ .voices, "Pitch", .two, "Pitch" },
            .{ .voices, "Pitch", .three, "Pitch" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .wheel, "Depth" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .voices, "Spread", .amp, "Pan" },
            .{ .slow, "Out", .three, "PWM" },
            .{ .lfo, "Out", .wheel, "Aux" },
            .{ .one, "Saw", .two, "Sync" },
            .{ .three, "Triangle", .poly, "Osc B" },
            .{ .sweep, "Env", .poly, "Env" },
            .{ .poly, "Freq", .one, "Pitch" },
            .{ .poly, "Freq", .two, "Pitch" },
            .{ .poly, "Filter", .filter, "Cutoff" },
            .{ .wheel, "Freq", .one, "Pitch" },
            .{ .wheel, "Freq", .two, "Pitch" },
            .{ .wheel, "Freq", .three, "Pitch" },
            .{ .wheel, "Filter", .filter, "Cutoff" },
            .{ .one, "Out", .filter, "In" },
            .{ .two, "Out", .filter, "In" },
            .{ .three, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // Two voices for each key, far apart, with waves and a filter that never
        // stand still.
        .redwood = .{ .name = "Redwood", .what = "Wide pads", .words = "multimode unison strings analog", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "UNISON", 2 }, .{ "DETUNE", 18 }, .{ "GLIDE BY", 1 } } },
            .lfo = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 22 } } },
            .a = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 125 }, .{ "SHAPE AMT", 25 }, .{ "WIDTH", 45 }, .{ "PWM AMT", 40 }, .{ "LEVEL", 50 }, .{ "SYNC", 0 } } },
            .b = Part{ .kind = .discrete_vco, .set = &.{ .{ "OCTAVE", -1 }, .{ "FINE", -4 }, .{ "SHAPE", 70 }, .{ "SHAPE AMT", -25 }, .{ "LEVEL", 45 } } },
            .sweep = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 480 }, .{ "DECAY", 2400 }, .{ "SUSTAIN", 55 }, .{ "RELEASE", 1400 }, .{ "VELO", 30 } } },
            .swell = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 180 }, .{ "DECAY", 2000 }, .{ "SUSTAIN", 85 }, .{ "RELEASE", 1200 } } },
            .filter = Part{ .kind = .sem_vcf, .under = true, .set = &.{ .{ "CUTOFF", 600 }, .{ "RESO", 40 }, .{ "CV AMT", 30 }, .{ "KEY", 50 }, .{ "MORPH", 8 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 20 }, .{ "VELO", 35 }, .{ "PAN AMT", 85 } } },
        }, .{
            .{ .voices, "Pitch", .a, "Pitch" },
            .{ .voices, "Pitch", .b, "Pitch" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .filter, "Cutoff" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .voices, "Spread", .amp, "Pan" },
            .{ .lfo, "Out", .a, "Shape" },
            .{ .lfo, "Out", .a, "PWM" },
            .{ .lfo, "Out", .b, "Shape" },
            .{ .b, "Saw", .a, "Sync" },
            .{ .a, "Out", .filter, "In" },
            .{ .b, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // Four waves at the corners of a square, and a path between them. The
        // wheel leans the stick to the right.
        .four_winds = .{ .name = "Four Winds", .what = "Vector synth", .words = "four source vector pad digital wavetable", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{.{ "GLIDE BY", 1 }} },
            .a = Part{ .kind = .wavetable, .set = &.{ .{ "TABLE", 1 }, .{ "OCTAVE", -1 } } },
            .b = Part{ .kind = .wavetable, .set = &.{ .{ "TABLE", 10 }, .{ "FINE", 5 } } },
            .c = Part{ .kind = .wavetable, .set = &.{ .{ "TABLE", 9 }, .{ "OCTAVE", 1 }, .{ "FINE", -4 } } },
            .d = Part{ .kind = .wavetable, .set = &.{ .{ "TABLE", 2 }, .{ "FINE", -7 } } },
            .path = Part{ .kind = .vector_path, .set = &.{ .{ "X 0", 100 }, .{ "Y 0", 0 }, .{ "X 1", 0 }, .{ "Y 1", 80 }, .{ "TIME 1", 700 }, .{ "X 2", -70 }, .{ "Y 2", 0 }, .{ "TIME 2", 1800 }, .{ "X 3", 0 }, .{ "Y 3", -60 }, .{ "TIME 3", 2600 }, .{ "TIME 4", 1500 }, .{ "LOOP", 5 } } },
            .mixer = Part{ .kind = .vector_mixer, .under = true, .set = &.{ .{ "A", 60 }, .{ "B", 60 }, .{ "C", 60 }, .{ "D", 60 } } },
            .sweep = Part{ .kind = .cem3310, .under = true, .set = &.{ .{ "ATTACK", 30 }, .{ "DECAY", 2500 }, .{ "SUSTAIN", 50 }, .{ "RELEASE", 900 }, .{ "VELO", 40 } } },
            .swell = Part{ .kind = .cem3310, .under = true, .set = &.{ .{ "ATTACK", 25 }, .{ "DECAY", 3000 }, .{ "SUSTAIN", 80 }, .{ "RELEASE", 800 } } },
            .filter = Part{ .kind = .cem3320, .under = true, .set = &.{ .{ "CUTOFF", 1300 }, .{ "RESO", 18 }, .{ "CV AMT", 30 }, .{ "KEY", 50 }, .{ "BASS", 60 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 20 }, .{ "VELO", 45 }, .{ "PAN AMT", 60 } } },
        }, .{
            .{ .voices, "Pitch", .a, "Pitch" },
            .{ .voices, "Pitch", .b, "Pitch" },
            .{ .voices, "Pitch", .c, "Pitch" },
            .{ .voices, "Pitch", .d, "Pitch" },
            .{ .voices, "Gate", .a, "Gate" },
            .{ .voices, "Gate", .b, "Gate" },
            .{ .voices, "Gate", .c, "Gate" },
            .{ .voices, "Gate", .d, "Gate" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .path, "Gate" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .mixer, "X" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .voices, "Spread", .amp, "Pan" },
            .{ .path, "X", .mixer, "X" },
            .{ .path, "Y", .mixer, "Y" },
            .{ .a, "Out", .mixer, "A" },
            .{ .b, "Out", .mixer, "B" },
            .{ .c, "Out", .mixer, "C" },
            .{ .d, "Out", .mixer, "D" },
            .{ .mixer, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // One filter that can be fifteen, and a second Poly-Mod through which a
        // slow envelope moves the width of a pulse.
        .banyan = .{ .name = "Banyan", .what = "Matrix synth", .words = "pole mixing modulation poly analog phase notch", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "GLIDE BY", 1 }, .{ "DETUNE", 10 }, .{ "CARDS", 1 } } },
            .slow = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 30 } } },
            .lfo = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 560 } } },
            .a = Part{ .kind = .cem3340, .set = &.{ .{ "SAW", 55 }, .{ "PULSE", 35 }, .{ "WIDTH", 45 }, .{ "PWM AMT", 40 }, .{ "AGE", 30 }, .{ "SYNC", 0 } } },
            .b = Part{ .kind = .cem3340, .set = &.{ .{ "FINE", 8 }, .{ "SAW", 0 }, .{ "PULSE", 55 }, .{ "WIDTH", 30 }, .{ "PWM AMT", 0 }, .{ "SUB", 25 }, .{ "AGE", 30 }, .{ "SYNC", 0 } } },
            .sweep = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 6 }, .{ "DECAY", 1400 }, .{ "SUSTAIN", 30 }, .{ "RELEASE", 600 }, .{ "VELO", 50 } } },
            .swell = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 4 }, .{ "DECAY", 1600 }, .{ "SUSTAIN", 80 }, .{ "RELEASE", 450 } } },
            .drift = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 900 }, .{ "DECAY", 3000 }, .{ "SUSTAIN", 40 }, .{ "RELEASE", 800 } } },
            .turn = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "ENV", 60 }, .{ "OSC B", 0 }, .{ "AUX", 0 }, .{ "FREQ", 0 }, .{ "WIDTH", 45 }, .{ "FILTER", 0 } } },
            .wheel = Part{ .kind = .poly_mod, .under = true, .set = &.{ .{ "ENV", 0 }, .{ "OSC B", 0 }, .{ "AUX", 50 }, .{ "FREQ", 1 }, .{ "FILTER", 0 } } },
            .filter = Part{ .kind = .pole_vcf, .under = true, .set = &.{ .{ "MODE", 13 }, .{ "CUTOFF", 750 }, .{ "RESO", 34 }, .{ "CV AMT", 38 }, .{ "KEY", 50 }, .{ "DRIVE DB", 4 }, .{ "BASS", 20 }, .{ "AGE", 30 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 26 }, .{ "VELO", 45 }, .{ "PAN AMT", 55 } } },
        }, .{
            .{ .voices, "Pitch", .a, "Pitch" },
            .{ .voices, "Pitch", .b, "Pitch" },
            .{ .voices, "Pitch", .filter, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Gate", .drift, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Mod", .wheel, "Depth" },
            .{ .voices, "Press", .filter, "Cutoff" },
            .{ .voices, "Spread", .amp, "Pan" },
            .{ .slow, "Out", .a, "PWM" },
            .{ .lfo, "Out", .wheel, "Aux" },
            .{ .drift, "Env", .turn, "Env" },
            .{ .turn, "Width", .b, "PWM" },
            .{ .wheel, "Freq", .a, "Pitch" },
            .{ .wheel, "Freq", .b, "Pitch" },
            .{ .a, "Out", .filter, "In" },
            .{ .b, "Out", .filter, "In" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // Two layers under each key, each with a highpass before its lowpass and
        // an envelope that swoops. Pressing a key that is held opens it, and the
        // wheel brings in the two oscillators multiplied.
        .condor = .{ .name = "Condor", .what = "Two-layer synth", .words = "bipolar contour brass pad ring modulator aftertouch expressive layer", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "GLIDE BY", 1 }, .{ "DETUNE", 12 } } },
            .slow = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 65 } } },
            .a = Part{ .kind = .discrete_vco, .set = &.{ .{ "SHAPE", 100 }, .{ "SHAPE AMT", 0 }, .{ "PWM AMT", 0 }, .{ "LEVEL", 55 }, .{ "AGE", 30 }, .{ "SYNC", 0 } } },
            .b = Part{ .kind = .cem3340, .set = &.{ .{ "FINE", 7 }, .{ "SAW", 0 }, .{ "PULSE", 60 }, .{ "WIDTH", 38 }, .{ "PWM AMT", 45 }, .{ "AGE", 30 }, .{ "SYNC", 0 } } },
            .ring = Part{ .kind = .ring_mod },
            .ringing = Part{ .kind = .cem3360, .set = &.{ .{ "LEVEL", 60 }, .{ "VELO", 0 } } },
            .swoop = Part{ .kind = .swoop, .set = &.{ .{ "ATTACK", 45 }, .{ "DECAY", 900 }, .{ "RELEASE", 700 }, .{ "DIP", 25 }, .{ "PEAK", 65 }, .{ "VELO", 45 } } },
            .swell = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 30 }, .{ "DECAY", 2000 }, .{ "SUSTAIN", 80 }, .{ "RELEASE", 700 } } },
            .slower = Part{ .kind = .swoop, .set = &.{ .{ "ATTACK", 350 }, .{ "DECAY", 2500 }, .{ "RELEASE", 1200 }, .{ "DIP", 40 }, .{ "PEAK", 40 } } },
            .later = Part{ .kind = .cem3310, .set = &.{ .{ "ATTACK", 200 }, .{ "DECAY", 2500 }, .{ "SUSTAIN", 75 }, .{ "RELEASE", 1100 } } },
            .high = Part{ .kind = .sem_vcf, .under = true, .set = &.{ .{ "MORPH", 100 }, .{ "CUTOFF", 90 }, .{ "RESO", 20 }, .{ "CV AMT", 0 }, .{ "KEY", 40 } } },
            .low = Part{ .kind = .ir3109, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 750 }, .{ "RESO", 35 }, .{ "CV AMT", 38 }, .{ "KEY", 45 } } },
            .amp = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 26 }, .{ "VELO", 45 }, .{ "PAN", -40 }, .{ "PAN AMT", 35 } } },
            .over = Part{ .kind = .sem_vcf, .under = true, .set = &.{ .{ "MORPH", 100 }, .{ "CUTOFF", 260 }, .{ "RESO", 20 }, .{ "CV AMT", 0 }, .{ "KEY", 40 } } },
            .under = Part{ .kind = .ir3109, .under = true, .set = &.{ .{ "MODE", 1 }, .{ "CUTOFF", 1500 }, .{ "RESO", 25 }, .{ "CV AMT", 34 }, .{ "KEY", 45 } } },
            .second = Part{ .kind = .cem3360, .under = true, .set = &.{ .{ "LEVEL", 21 }, .{ "VELO", 45 }, .{ "PAN", 40 }, .{ "PAN AMT", 35 } } },
            .both = Part{ .kind = .mix, .under = true, .set = &.{} },
        }, .{
            .{ .voices, "Pitch", .a, "Pitch" },
            .{ .voices, "Pitch", .b, "Pitch" },
            .{ .voices, "Pitch", .high, "Pitch" },
            .{ .voices, "Pitch", .low, "Pitch" },
            .{ .voices, "Pitch", .over, "Pitch" },
            .{ .voices, "Pitch", .under, "Pitch" },
            .{ .voices, "Gate", .swoop, "Gate" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Gate", .slower, "Gate" },
            .{ .voices, "Gate", .later, "Gate" },
            .{ .voices, "Velo", .swoop, "Velo" },
            .{ .voices, "Velo", .slower, "Velo" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .voices, "Velo", .second, "Velo" },
            .{ .voices, "Mod", .ringing, "CV" },
            .{ .voices, "Press", .low, "Cutoff" },
            .{ .voices, "Press", .under, "Cutoff" },
            .{ .voices, "Spread", .amp, "Pan" },
            .{ .voices, "Spread", .second, "Pan" },
            .{ .slow, "Out", .b, "PWM" },
            .{ .a, "Out", .ring, "X" },
            .{ .b, "Out", .ring, "Y" },
            .{ .ring, "Out", .ringing, "In" },
            .{ .a, "Out", .high, "In" },
            .{ .ringing, "Out", .high, "In" },
            .{ .high, "Out", .low, "In" },
            .{ .swoop, "Env", .low, "Cutoff" },
            .{ .low, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
            .{ .b, "Out", .over, "In" },
            .{ .over, "Out", .under, "In" },
            .{ .slower, "Env", .under, "Cutoff" },
            .{ .under, "Out", .second, "In" },
            .{ .later, "Env", .second, "CV" },
            .{ .amp, "Out", .both, "A" },
            .{ .second, "Out", .both, "B" },
        }) },
        // A West Coast voice: a folded wave through a low-pass gate. Each key
        // draws a number that says how far it is folded, and its own slope lets
        // the gate fall shut.
        .kelp_forest = .{ .name = "Kelp Forest", .what = "West Coast synth", .words = "west coast wavefolder low-pass gate bongo pluck complex random", .patch = build(.{
            .voices = Part{ .kind = .voices },
            .chance = Part{ .kind = .dandelion, .set = &.{ .{ "OCTAVES", 1 }, .{ "SPREAD", 70 }, .{ "SEED", 26 } } },
            .fall = Part{ .kind = .foothills, .set = &.{ .{ "RISE MS", 3 }, .{ "FALL MS", 900 }, .{ "CURVE", 55 } } },
            .wander = Part{ .kind = .lfo, .set = &.{ .{ "SHAPE", 26 }, .{ "RATE HZ", 12 } } },
            .bird = Part{ .kind = .lyrebird, .under = true, .set = &.{ .{ "RATIO", 19 }, .{ "STIR", 20 }, .{ "FOLD", 18 }, .{ "SYMMETRY", 12 }, .{ "MOD AMT", 40 } } },
            .gate = Part{ .kind = .moonflower, .under = true, .set = &.{ .{ "OPEN", 0 }, .{ "CV AMT", 70 }, .{ "STRIKE", 85 }, .{ "DECAY MS", 450 }, .{ "RESO", 18 } } },
            .rest = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 1800 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 90 }, .{ "VELO", 0 } } },
        }, .{
            .{ .voices, "Pitch", .bird, "Pitch" },
            .{ .voices, "Gate", .bird, "Gate" },
            .{ .voices, "Gate", .chance, "Clock" },
            .{ .chance, "Stepped", .bird, "Fold" },
            .{ .voices, "Mod", .bird, "Fold" },
            .{ .voices, "Press", .bird, "Fold" },
            .{ .voices, "Gate", .fall, "Trig" },
            .{ .wander, "Out", .fall, "Time" },
            .{ .bird, "Out", .gate, "In" },
            .{ .fall, "Out", .gate, "CV" },
            .{ .voices, "Gate", .gate, "Strike" },
            .{ .voices, "Velo", .gate, "Velo" },
            .{ .voices, "Gate", .rest, "Gate" },
            .{ .gate, "Out", .amp, "In" },
            .{ .rest, "Env", .amp, "CV" },
        }) },
        // An electric piano: a tine before a magnet, with the short knock of a
        // wooden bar for the hammer, and a wave that sways the loudness a little.
        // The two are mixed voice by voice: a mixer that adds all voices up, in front
        // of an amplifier that every voice opens, makes a chord as many times too loud
        // as it has keys.
        .bluebell = .{ .name = "Bluebell", .what = "Electric piano", .words = "tine reed e-piano keys stage tremolo physical modeling", .patch = build(.{
            .voices = Part{ .kind = .voices },
            .sway = Part{ .kind = .lfo, .set = &.{ .{ "RATE HZ", 450 }, .{ "RANGE", 1 } } },
            .turned = Part{ .kind = .estuary, .set = &.{ .{ "AMT 1", -30 }, .{ "PLUS 1", 100 } } },
            .rest = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 900 } } },
            .tine = Part{ .kind = .driftwood, .under = true, .set = &.{ .{ "BODY", 2 }, .{ "HARD", 32 }, .{ "WEIGHT", 45 }, .{ "PLACE", 20 }, .{ "RING MS", 2600 }, .{ "DAMP", 35 }, .{ "RELEASE", 160 }, .{ "PICKUP", 1 }, .{ "NEAR", 62 }, .{ "ASIDE", 42 }, .{ "VELO", 85 } } },
            .knock = Part{ .kind = .driftwood, .under = true, .set = &.{ .{ "BODY", 0 }, .{ "HARD", 40 }, .{ "RING MS", 90 }, .{ "VELO", 90 }, .{ "SPREAD", 0 } } },
            .both = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 90 }, .{ "LEVEL 2", 9 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 100 }, .{ "VELO", 0 } } },
            .tremolo = Part{ .kind = .amp, .set = &.{ .{ "LEVEL", 55 }, .{ "VELO", 0 } } },
        }, .{
            .{ .voices, "Gate", .rest, "Gate" },
            .{ .voices, "Pitch", .tine, "Pitch" },
            .{ .voices, "Gate", .tine, "Gate" },
            .{ .voices, "Velo", .tine, "Velo" },
            .{ .voices, "Pitch", .knock, "Pitch" },
            .{ .voices, "Gate", .knock, "Gate" },
            .{ .voices, "Velo", .knock, "Velo" },
            .{ .tine, "Out", .both, "1" },
            .{ .knock, "Out", .both, "2" },
            .{ .sway, "Out", .turned, "1" },
            .{ .both, "Out", .amp, "In" },
            .{ .rest, "Env", .amp, "CV" },
            .{ .amp, "Out", .tremolo, "In" },
            .{ .turned, "1", .tremolo, "CV" },
        }) },
        // A piano: a hammer of felt on three strings that share a bridge and a
        // soundboard, with the short knock of the key itself.
        .ivory_gull = .{ .name = "Ivory Gull", .what = "Piano", .words = "grand piano upright keys hammer strings felt physical modeling", .patch = build(.{
            .voices = Part{ .kind = .voices },
            .rest = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 900 } } },
            .strings = Part{ .kind = .gossamer, .under = true, .set = &.{ .{ "WITH", 1 }, .{ "HARD", 42 }, .{ "WEIGHT", 45 }, .{ "PLACE", 18 }, .{ "STRINGS", 3 }, .{ "SPLIT", 12 }, .{ "BRIDGE", 45 }, .{ "RING MS", 9000 }, .{ "DAMP", 35 }, .{ "STIFF", 42 }, .{ "RELEASE", 160 }, .{ "BODY", 4 }, .{ "WOOD", 45 }, .{ "VELO", 85 }, .{ "SPREAD", 40 } } },
            .knock = Part{ .kind = .driftwood, .under = true, .set = &.{ .{ "BODY", 0 }, .{ "HARD", 25 }, .{ "RING MS", 60 }, .{ "OCTAVE", -1 }, .{ "VELO", 90 }, .{ "SPREAD", 0 } } },
            .both = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 90 }, .{ "LEVEL 2", 6 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 40 }, .{ "VELO", 0 } } },
        }, .{
            .{ .voices, "Pitch", .strings, "Pitch" },
            .{ .voices, "Gate", .strings, "Gate" },
            .{ .voices, "Velo", .strings, "Velo" },
            .{ .voices, "Pitch", .knock, "Pitch" },
            .{ .voices, "Gate", .knock, "Gate" },
            .{ .voices, "Velo", .knock, "Velo" },
            .{ .strings, "Out", .both, "1" },
            .{ .knock, "Out", .both, "2" },
            .{ .both, "Out", .amp, "In" },
            .{ .rest, "Env", .amp, "CV" },
            .{ .voices, "Gate", .rest, "Gate" },
        }) },
        // Two players on one part, a violin and a cello of the same pitch, a few
        // cents apart. A slow wave moves both hands.
        .nightjar = .{ .name = "Nightjar", .what = "Bowed strings", .words = "violin viola cello orchestra ensemble section arco physical modeling", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{.{ "VIBRATO", 14 }} },
            .hand = Part{ .kind = .lfo, .set = &.{.{ "RATE HZ", 540 }} },
            .little = Part{ .kind = .estuary, .set = &.{ .{ "AMT 1", 35 }, .{ "AMT 2", -28 } } },
            .rest = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 70 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 900 } } },
            .first = Part{ .kind = .gossamer, .under = true, .set = &.{ .{ "FM AMT", 1 }, .{ "WITH", 2 }, .{ "HARD", 38 }, .{ "WEIGHT", 50 }, .{ "PLACE", 14 }, .{ "STIFF", 10 }, .{ "DAMP", 35 }, .{ "RELEASE", 280 }, .{ "BODY", 2 }, .{ "WOOD", 60 }, .{ "VELO", 70 } } },
            .second = Part{ .kind = .gossamer, .under = true, .set = &.{ .{ "FM AMT", 1 }, .{ "FINE", 6 }, .{ "WITH", 2 }, .{ "HARD", 45 }, .{ "WEIGHT", 40 }, .{ "PLACE", 20 }, .{ "STIFF", 10 }, .{ "DAMP", 45 }, .{ "RELEASE", 320 }, .{ "BODY", 3 }, .{ "WOOD", 60 }, .{ "VELO", 70 } } },
            .both = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 60 }, .{ "LEVEL 2", 55 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 46 }, .{ "VELO", 0 } } },
        }, .{
            .{ .voices, "Pitch", .first, "Pitch" },
            .{ .voices, "Gate", .first, "Gate" },
            .{ .voices, "Velo", .first, "Velo" },
            .{ .voices, "Pitch", .second, "Pitch" },
            .{ .voices, "Gate", .second, "Gate" },
            .{ .voices, "Velo", .second, "Velo" },
            .{ .hand, "Out", .little, "1" },
            .{ .hand, "Out", .little, "2" },
            .{ .little, "1", .first, "FM" },
            .{ .little, "2", .second, "FM" },
            .{ .voices, "Mod", .first, "Hard" },
            .{ .voices, "Press", .first, "Hard" },
            .{ .voices, "Mod", .second, "Hard" },
            .{ .voices, "Press", .second, "Hard" },
            .{ .first, "Out", .both, "1" },
            .{ .second, "Out", .both, "2" },
            .{ .both, "Out", .amp, "In" },
            .{ .rest, "Env", .amp, "CV" },
            .{ .voices, "Gate", .rest, "Gate" },
        }) },
        // A clarinet with a little of a flute beside it. The wheel blows harder.
        .loon = .{ .name = "Loon", .what = "Woodwind", .words = "clarinet flute oboe reed pipe breath physical modeling", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{.{ "VIBRATO", 18 }} },
            .rest = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 700 } } },
            .reed = Part{ .kind = .bulrush, .under = true, .set = &.{ .{ "BREATH", 45 }, .{ "MOUTH", 45 }, .{ "AIR", 25 }, .{ "BELL", 52 }, .{ "ATTACK", 40 }, .{ "RELEASE", 90 }, .{ "SWAY", 20 }, .{ "VELO", 75 } } },
            .air = Part{ .kind = .bulrush, .under = true, .set = &.{ .{ "BLOWN", 2 }, .{ "BREATH", 40 }, .{ "MOUTH", 60 }, .{ "AIR", 60 }, .{ "BELL", 45 }, .{ "ATTACK", 55 }, .{ "RELEASE", 110 }, .{ "SWAY", 30 }, .{ "VELO", 60 } } },
            .both = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 85 }, .{ "LEVEL 2", 22 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 46 }, .{ "VELO", 0 } } },
        }, .{
            .{ .voices, "Pitch", .reed, "Pitch" },
            .{ .voices, "Gate", .reed, "Gate" },
            .{ .voices, "Velo", .reed, "Velo" },
            .{ .voices, "Pitch", .air, "Pitch" },
            .{ .voices, "Gate", .air, "Gate" },
            .{ .voices, "Velo", .air, "Velo" },
            .{ .voices, "Mod", .reed, "Breath" },
            .{ .voices, "Press", .reed, "Breath" },
            .{ .voices, "Mod", .air, "Breath" },
            .{ .voices, "Press", .air, "Breath" },
            .{ .reed, "Out", .both, "1" },
            .{ .air, "Out", .both, "2" },
            .{ .both, "Out", .amp, "In" },
            .{ .rest, "Env", .amp, "CV" },
            .{ .voices, "Gate", .rest, "Gate" },
        }) },
        // Two horns a few cents apart. Hard keys and the wheel make them blare.
        .trumpeter = .{ .name = "Trumpeter", .what = "Brass", .words = "trumpet trombone horn tuba section fanfare physical modeling", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{.{ "VIBRATO", 12 }} },
            .rest = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 700 } } },
            .first = Part{ .kind = .bulrush, .under = true, .set = &.{ .{ "BLOWN", 1 }, .{ "BREATH", 50 }, .{ "MOUTH", 45 }, .{ "AIR", 12 }, .{ "BELL", 72 }, .{ "BLARE", 60 }, .{ "ATTACK", 35 }, .{ "RELEASE", 90 }, .{ "SWAY", 12 }, .{ "VELO", 90 } } },
            .second = Part{ .kind = .bulrush, .under = true, .set = &.{ .{ "FINE", 7 }, .{ "BLOWN", 1 }, .{ "BREATH", 45 }, .{ "MOUTH", 60 }, .{ "AIR", 12 }, .{ "BELL", 60 }, .{ "BLARE", 50 }, .{ "ATTACK", 55 }, .{ "RELEASE", 110 }, .{ "SWAY", 18 }, .{ "VELO", 85 } } },
            .both = Part{ .kind = .tributary, .under = true, .set = &.{ .{ "LEVEL 1", 55 }, .{ "LEVEL 2", 45 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 36 }, .{ "VELO", 0 } } },
        }, .{
            .{ .voices, "Pitch", .first, "Pitch" },
            .{ .voices, "Gate", .first, "Gate" },
            .{ .voices, "Velo", .first, "Velo" },
            .{ .voices, "Pitch", .second, "Pitch" },
            .{ .voices, "Gate", .second, "Gate" },
            .{ .voices, "Velo", .second, "Velo" },
            .{ .voices, "Mod", .first, "Breath" },
            .{ .voices, "Press", .first, "Breath" },
            .{ .voices, "Mod", .second, "Breath" },
            .{ .voices, "Press", .second, "Breath" },
            .{ .first, "Out", .both, "1" },
            .{ .second, "Out", .both, "2" },
            .{ .both, "Out", .amp, "In" },
            .{ .rest, "Env", .amp, "CV" },
            .{ .voices, "Gate", .rest, "Gate" },
        }) },
        // One voice that slides: a folded wave into a ladder of diodes, and hard keys
        // bite. Each note folds the wave open and shut again.
        .red_fox = .{ .name = "Red Fox", .what = "Acid bass", .words = "acid mono bass slide squelch wavefolder diode ladder west coast", .patch = build(.{
            .voices = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "GLIDE MS", 60 }, .{ "LEGATO", 1 } } },
            .slope = Part{ .kind = .foothills, .set = &.{ .{ "RISE MS", 2 }, .{ "FALL MS", 260 }, .{ "CURVE", 60 } } },
            .sweep = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 380 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 300 }, .{ "VELO", 80 } } },
            .swell = Part{ .kind = .rc_envelope, .set = &.{ .{ "ATTACK", 3 }, .{ "DECAY", 2400 }, .{ "SUSTAIN", 20 }, .{ "RELEASE", 20 } } },
            .bird = Part{ .kind = .lyrebird, .under = true, .set = &.{ .{ "WAVE", 1 }, .{ "FOLD", 26 }, .{ "SYMMETRY", 35 }, .{ "MOD AMT", 38 } } },
            .ladder = Part{ .kind = .diode_ladder, .under = true, .set = &.{ .{ "CUTOFF", 300 }, .{ "RESO", 76 }, .{ "CV AMT", 48 }, .{ "KEY", 10 }, .{ "DRIVE DB", 4 } } },
            .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 150 }, .{ "VELO", 45 } } },
        }, .{
            .{ .voices, "Pitch", .bird, "Pitch" },
            .{ .voices, "Gate", .bird, "Gate" },
            .{ .voices, "Gate", .slope, "Trig" },
            .{ .slope, "Out", .bird, "Fold" },
            .{ .voices, "Mod", .bird, "Fold" },
            .{ .voices, "Press", .bird, "Fold" },
            .{ .voices, "Pitch", .ladder, "Pitch" },
            .{ .voices, "Gate", .sweep, "Gate" },
            .{ .voices, "Velo", .sweep, "Velo" },
            .{ .sweep, "Env", .ladder, "Cutoff" },
            .{ .bird, "Out", .ladder, "In" },
            .{ .voices, "Gate", .swell, "Gate" },
            .{ .voices, "Velo", .amp, "Velo" },
            .{ .ladder, "Out", .amp, "In" },
            .{ .swell, "Env", .amp, "CV" },
        }) },
        // A pad whose sound and filter are led by two sides of the same slow chaos,
        // so that they always move together and never twice alike.
        .luna_moth = .{
            .name = "Luna Moth",
            .what = "Drifting pad",
            .words = "pad ambient chaos lorenz evolving macro oscillator multiphase filter drone soft",
            .patch = build(.{
                .voices = Part{ .kind = .voices },
                .chaos = Part{ .kind = .whirlpool, .set = &.{ .{ "SHAPE", 1 }, .{ "RATE HZ", 14 }, .{ "CHAOS", 40 }, .{ "AMOUNT", 100 } } },
                .swell = Part{ .kind = .switchback, .set = &.{ .{ "STAGES", 4 }, .{ "HOLD AT", 3 }, .{ "LEVEL 1", 75 }, .{ "MS 1", 240 }, .{ "CURVE 1", 30 }, .{ "LEVEL 2", 100 }, .{ "MS 2", 1600 }, .{ "CURVE 2", 0 }, .{ "LEVEL 3", 80 }, .{ "MS 3", 3000 }, .{ "LEVEL 4", 0 }, .{ "MS 4", 1900 } } },
                .chords = Part{ .kind = .chameleon, .under = true, .set = &.{ .{ "ENGINE", 1 }, .{ "HARMON", 35 }, .{ "TIMBRE", 28 }, .{ "MORPH", 40 }, .{ "SPREAD", 80 }, .{ "MOD AMT", 25 }, .{ "LEVEL", 80 } } },
                .flock = Part{ .kind = .chameleon, .under = true, .set = &.{ .{ "ENGINE", 8 }, .{ "HARMON", 12 }, .{ "TIMBRE", 40 }, .{ "SPREAD", 100 }, .{ "MOD AMT", 20 }, .{ "LEVEL", 60 } } },
                .wings = Part{ .kind = .dragonfly, .under = true, .set = &.{ .{ "CUTOFF", 900 }, .{ "RESO", 38 }, .{ "CV AMT", 30 }, .{ "KEY", 40 }, .{ "BLEND", 6 }, .{ "SPREAD", 25 } } },
                .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 60 }, .{ "VELO", 35 } } },
            }, .{
                .{ .voices, "Pitch", .chords, "Pitch" },
                .{ .voices, "Gate", .chords, "Gate" },
                .{ .voices, "Pitch", .flock, "Pitch" },
                .{ .voices, "Gate", .flock, "Gate" },
                .{ .voices, "Pitch", .chaos, "Rate" },
                .{ .chaos, "X", .chords, "Timbre" },
                .{ .chaos, "Z", .flock, "Timbre" },
                .{ .chaos, "Y", .wings, "Cutoff" },
                .{ .voices, "Mod", .wings, "Cutoff" },
                .{ .voices, "Press", .wings, "Cutoff" },
                .{ .voices, "Pitch", .wings, "Pitch" },
                .{ .voices, "Gate", .swell, "Gate" },
                // Straight into the filter: a mixer would add up all voices, and those that
                // rest do not stop by themselves.
                .{ .chords, "Out", .wings, "In" },
                .{ .flock, "Out", .wings, "In" },
                .{ .wings, "Out", .amp, "In" },
                .{ .swell, "Out", .amp, "CV" },
                .{ .voices, "Velo", .amp, "Velo" },
            }),
        },
        // Each key sends a sequence through a cube of 64 cells on its way, and moves all
        // of it to where the key is.
        .ant_colony = .{ .name = "Ant Colony", .what = "Keys play a cube", .words = "sequence generative arpeggio cartesian 3d berlin school pluck modular", .patch = build(.{
            .voices = Part{ .kind = .voices },
            .hive = Part{ .kind = .beehive, .set = &.{ .{ "SYNC", 2 }, .{ "LENGTH", 45 }, .{ "WAY Y", 2 } } },
            .strike = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 170 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 170 } } },
            .hold = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 180 } } },
            .legs = Part{ .kind = .chameleon, .under = true, .set = &.{ .{ "ENGINE", 0 }, .{ "HARMON", 22 }, .{ "TIMBRE", 55 }, .{ "MORPH", 45 } } },
            .wings = Part{ .kind = .dragonfly, .under = true, .set = &.{ .{ "CUTOFF", 420 }, .{ "RESO", 45 }, .{ "CV AMT", 70 }, .{ "KEY", 40 } } },
            .step = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 100 }, .{ "VELO", 0 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 80 }, .{ "VELO", 55 } } },
        }, .{
            .{ .voices, "Pitch", .hive, "Add" },
            .{ .voices, "Gate", .hive, "Reset" },
            .{ .hive, "Pitch", .legs, "Pitch" },
            .{ .hive, "Gate", .legs, "Gate" },
            .{ .hive, "Pitch", .wings, "Pitch" },
            .{ .hive, "Gate", .strike, "Gate" },
            .{ .strike, "Env", .wings, "Cutoff" },
            .{ .voices, "Mod", .wings, "Cutoff" },
            .{ .voices, "Press", .wings, "Cutoff" },
            .{ .legs, "Out", .wings, "In" },
            .{ .wings, "Out", .step, "In" },
            .{ .strike, "Env", .step, "CV" },
            .{ .step, "Out", .amp, "In" },
            .{ .voices, "Gate", .hold, "Gate" },
            .{ .hold, "Env", .amp, "CV" },
            .{ .voices, "Velo", .amp, "Velo" },
        }) },
        // Each key wakes a frog that sings its own way around that note, croaks some notes
        // in bursts, and has a mouth of two filters that open against each other.
        .marsh_frogs = .{ .name = "Marsh Frogs", .what = "Keys wake a chorus", .words = "generative markov sequence burst ratchet formant arpeggio modular pluck", .patch = build(.{
            .voices = Part{ .kind = .voices },
            .bird = Part{ .kind = .melody_walker, .set = &.{ .{ "SYNC", 3 }, .{ "CHOICES", 6 }, .{ "HOME", 30 }, .{ "REST", 25 }, .{ "PHRASE", 16 }, .{ "REPEAT", 65 } } },
            .legs = Part{ .kind = .quad_phase_lfo, .set = &.{ .{ "SYNC", 7 }, .{ "APART", 25 } } },
            .croak = Part{ .kind = .burst_gate, .set = &.{ .{ "HITS", 3 }, .{ "SYNC", 1 }, .{ "FADE", 60 }, .{ "CHANCE", 45 }, .{ "WIDTH", 50 } } },
            .strike = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 130 }, .{ "SUSTAIN", 0 }, .{ "RELEASE", 130 } } },
            .hold = Part{ .kind = .adsr, .set = &.{ .{ "ATTACK", 1 }, .{ "DECAY", 10 }, .{ "SUSTAIN", 100 }, .{ "RELEASE", 160 } } },
            .throat = Part{ .kind = .lyrebird, .under = true, .set = &.{ .{ "FOLD", 30 }, .{ "SYMMETRY", 25 }, .{ "MOD AMT", 30 } } },
            .mouth = Part{ .kind = .twin_tied_filter, .under = true, .set = &.{ .{ "CUTOFF", 620 }, .{ "APART", 22 }, .{ "SHAPE A", 33 }, .{ "SHAPE B", 33 }, .{ "RESO A", 55 }, .{ "RESO B", 50 }, .{ "TIED", 1 }, .{ "CV AMT", 30 }, .{ "KEY", 30 } } },
            .step = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 100 }, .{ "VELO", 60 } } },
            .amp = Part{ .kind = .amp, .under = true, .set = &.{ .{ "LEVEL", 100 }, .{ "VELO", 55 } } },
        }, .{
            .{ .voices, "Pitch", .bird, "Add" },
            .{ .voices, "Gate", .bird, "Reset" },
            .{ .bird, "Pitch", .throat, "Pitch" },
            .{ .bird, "Gate", .throat, "Gate" },
            .{ .bird, "Pitch", .mouth, "Pitch" },
            .{ .bird, "Gate", .croak, "Trig" },
            .{ .croak, "Pulse", .strike, "Gate" },
            .{ .croak, "Level", .step, "Velo" },
            .{ .legs, "A", .mouth, "Cutoff" },
            .{ .voices, "Mod", .mouth, "Cutoff" },
            .{ .voices, "Press", .mouth, "Cutoff" },
            .{ .legs, "B", .throat, "Fold" },
            .{ .throat, "Out", .mouth, "In" },
            .{ .mouth, "Out", .step, "In" },
            .{ .strike, "Env", .step, "CV" },
            .{ .step, "Out", .amp, "In" },
            .{ .voices, "Gate", .hold, "Gate" },
            .{ .hold, "Env", .amp, "CV" },
            .{ .voices, "Velo", .amp, "Velo" },
        }) },
    });
};
