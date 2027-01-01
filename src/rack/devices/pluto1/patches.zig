//! The six monos share a patch layout. Single-oscillator models use a noise
//! source in the second mixer channel, the others add a second pitch path.
const Voice = @import("../../../app/voice.zig");
const Part = Voice.Part;
const Model = @import("dsp.zig").Model;

pub fn make(comptime model: Model) Voice.About {
    const Spec = struct { name: []const u8, tag: []const u8, saw: i32, pulse: i32, sub: i32, color: i32, tune: i32, fine: i32, second: i32, cutoff: i32, res: i32, env: i32, attack: i32, decay: i32 };
    const p: Spec = switch (model) {
        .system1 => .{ .name = "Pluto1 Glass", .tag = "system-1 system1 supersaw", .saw = 80, .pulse = 20, .sub = 16, .color = 69, .tune = 12, .fine = -7, .second = 28, .cutoff = 1200, .res = 28, .env = 26, .attack = 95, .decay = 960 },
        .system100 => .{ .name = "Pluto1 Wire", .tag = "system 100 system100 101 102", .saw = 74, .pulse = 26, .sub = 0, .color = 64, .tune = 0, .fine = -7, .second = 58, .cutoff = 495, .res = 41, .env = 36, .attack = 12, .decay = 680 },
        .sh1 => .{ .name = "Pluto1 Reed", .tag = "sh-1 sh1", .saw = 35, .pulse = 65, .sub = 35, .color = 57, .tune = 0, .fine = 0, .second = 5, .cutoff = 730, .res = 45, .env = 32, .attack = 24, .decay = 490 },
        .sh2 => .{ .name = "Pluto1 Weight", .tag = "sh-2 sh2 bass", .saw = 85, .pulse = 15, .sub = 52, .color = 66, .tune = -12, .fine = 5, .second = 46, .cutoff = 225, .res = 26, .env = 42, .attack = 4, .decay = 370 },
        .sh5 => .{ .name = "Pluto1 Ember", .tag = "sh-5 sh5 bandpass", .saw = 48, .pulse = 52, .sub = 0, .color = 70, .tune = 7, .fine = -3, .second = 44, .cutoff = 720, .res = 35, .env = 31, .attack = 50, .decay = 820 },
        .sh101 => .{ .name = "Pluto1 Flick", .tag = "sh-101 sh101", .saw = 68, .pulse = 40, .sub = 43, .color = 39, .tune = 0, .fine = 0, .second = 3, .cutoff = 340, .res = 54, .env = 51, .attack = 2, .decay = 240 },
    };
    const dual = model != .sh1 and model != .sh101;
    const index = @backingInt(model);
    const main = Part{ .kind = .pluto1_vco, .set = &.{ .{ "MODEL", index }, .{ "SAW", p.saw }, .{ "PULSE", p.pulse }, .{ "SUB", p.sub }, .{ "COLOR", p.color }, .{ "WIDTH", 38 }, .{ "PWM AMT", 38 } } };
    const aux = if (dual) Part{ .kind = .pluto1_vco, .set = &.{ .{ "MODEL", index }, .{ "TUNE", p.tune }, .{ "FINE", p.fine }, .{ "SAW", 30 }, .{ "PULSE", 38 }, .{ "TRIANGLE", 32 }, .{ "SUB", 0 }, .{ "COLOR", 24 } } } else Part{ .kind = .noise };
    const filter = Part{ .kind = .pluto1_vcf, .under = true, .set = &.{ .{ "MODEL", index }, .{ "CUTOFF", p.cutoff }, .{ "RESO", p.res }, .{ "CV AMT", p.env }, .{ "KEY", 55 }, .{ "BAND MIX", if (model == .sh5) 37 else 0 }, .{ "BAND HZ", 1080 }, .{ "HP HZ", if (model == .system1) 120 else 24 }, .{ "SLOPE", if (model == .system1) 1 else 0 } } };
    return .{
        .name = p.name,
        .what = "Pluto1 mono",
        .words = "roland analog modular r series mono " ++ p.tag,
        .patch = Voice.build(.{
            .keys = Part{ .kind = .voices, .set = &.{ .{ "VOICES", 1 }, .{ "LEGATO", 1 }, .{ "GLIDE MS", if (model == .sh2) 62 else 21 } } },
            .motion = Part{ .kind = .lfo, .set = &.{ .{ "RATE HZ", 39 }, .{ "AMOUNT", 35 } } },
            .main = main,
            .aux = aux,
            .mix = Part{ .kind = .spillway, .set = &.{ .{ "A", 76 }, .{ "B", p.second }, .{ "DRIVE DB", 3 }, .{ "LEVEL", 80 } } },
            .sweep = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", p.attack }, .{ "DECAY", p.decay }, .{ "SUSTAIN", if (model == .sh101) 14 else 38 }, .{ "RELEASE", 285 }, .{ "VELO", 48 } } },
            .body = Part{ .kind = .rc_envelope, .under = true, .set = &.{ .{ "ATTACK", if (model == .system1) 46 else 4 }, .{ "DECAY", 810 }, .{ "SUSTAIN", 78 }, .{ "RELEASE", if (model == .system1) 720 else 215 } } },
            .filter = filter,
            .amp = Part{ .kind = .ba662, .under = true, .set = &.{ .{ "LEVEL", 65 }, .{ "VELO", 55 } } },
        }, .{
            .{ .keys, "Pitch", .main, "Pitch" },
            .{ .keys, if (dual) "Pitch" else "Gate", .aux, if (dual) "Pitch" else "Clock" },
            .{ .motion, "Out", .main, "PWM" },
            .{ .keys, "Mod", .main, "PWM" },
            .{ .main, "Out", .mix, "A" },
            .{ .aux, if (dual) "Out" else "White", .mix, "B" },
            .{ .mix, "Out", .filter, "In" },
            .{ .keys, "Pitch", .filter, "Pitch" },
            .{ .keys, "Gate", .sweep, "Gate" },
            .{ .keys, "Velo", .sweep, "Velo" },
            .{ .keys, "Gate", .body, "Gate" },
            .{ .sweep, "Env", .filter, "Cutoff" },
            .{ .keys, "Press", .filter, "Cutoff" },
            .{ .filter, "Out", .amp, "In" },
            .{ .body, "Env", .amp, "CV" },
            .{ .keys, "Velo", .amp, "Velo" },
        }),
    };
}
