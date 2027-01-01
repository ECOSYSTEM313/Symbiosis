//! The circuits of old synthesizers as single modules: oscillators, filters,
//! and the small things between them. Each works on all voices at once.
const std = @import("std");
const analog = @import("analog");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Param = Module.Param;
const Port = Module.Port;
const Glide = Module.Glide;
const w = analog.wide;
const vcf = analog.vcf;
const circuit = @import("../cl1/circuit.zig");
const small = analog.small;
const cells = analog.cells;
const strays = analog.strays;
const Prophet = @import("prophet.zig");
const Vesta = @import("devices/vesta1/circuits.zig");
const Vco = analog.Vco;
const V = w.V;
const all = w.all;
const Vintage = @This();
comptime {
    std.debug.assert(w.lanes == sig.voices);
}
const Lanes = [w.lanes]f32;

pub const Kind = enum { model_d, vesta1_vco, cem3340, ssm2030, discrete_vco, juno_dco, acid_vco, ms_vco, cem3394, ladder, vesta1_vcf, ssm2040, cem3320, sem_vcf, pole_vcf, ir3109, diode_ladder, korg35, rc_envelope, cem3310, vesta1_env, swoop, ba662, cem3360, poly_mod, vector_mixer, vector_path, noise, ring_mod, bare_vcf, logic_vcf, bridge_vcf, gas_tubes };
pub const count = std.enums.values(Kind).len;
/// Oscillators and filters, which are worth skipping when nobody listens. Those
/// that only hand something on do so for the sake of what is in front of them.
pub fn heavy(kind: Kind) bool {
    return oscillates(kind) or filters(kind) or kind == .poly_mod or kind == .vector_mixer or kind == .ring_mod;
}
pub fn oscillates(kind: Kind) bool {
    return switch (kind) {
        .model_d, .vesta1_vco, .cem3340, .ssm2030, .discrete_vco, .juno_dco, .acid_vco, .ms_vco, .cem3394, .gas_tubes => true,
        else => false,
    };
}
pub fn filters(kind: Kind) bool {
    return switch (kind) {
        .ladder, .vesta1_vcf, .ssm2040, .cem3320, .sem_vcf, .pole_vcf, .ir3109, .diode_ladder, .korg35, .bare_vcf, .logic_vcf, .bridge_vcf => true,
        else => false,
    };
}

pub fn audio(name: []const u8) Port {
    return .{ .name = name, .type = .audio };
}
pub fn cv(name: []const u8) Port {
    return .{ .name = name, .type = .cv };
}
pub fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
pub fn range(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
pub fn curved(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true };
}
/// First eight panel values after Module.follow, in physical units. Curved
/// controls glide in log2 space. Convert them back once per processing slice
/// before using them as Hz or milliseconds in a voice.
pub fn panelValues(m: *const Module) [8]f32 {
    var values: [8]f32 = @splat(0);
    for (m.about.params[0..@min(values.len, m.about.params.len)], 0..) |spec, j| {
        values[j] = if (spec.log) @exp2(m.smooth[j]) else m.smooth[j];
    }
    return values;
}
pub fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
pub const pitch = [_]Param{ range("OCTAVE", -4, 4, 0), range("TUNE", -12, 12, 0), range("FINE", -100, 100, 0), knob("FM AMT", 0) };
pub const width = [_]Param{ range("WIDTH", 5, 95, 50), range("PWM AMT", -100, 100, 50) };
const subs = choice("SUB TYPE", &.{ "1 oct", "2 oct", "2 oct 25%" }, 0);
const cutoff = [_]Param{ curved("CUTOFF", 20, 20000, 900), knob("RESO", 30), range("CV AMT", -100, 100, 40), knob("KEY", 30), range("DRIVE DB", -24, 24, 0) };
const filter_in = [_]Port{ audio("In"), cv("Cutoff"), cv("Pitch"), cv("Reso") };
const waves_in = [_]Port{ cv("Pitch"), audio("Sync"), cv("FM"), cv("PWM") };
/// These also take FM that keeps the pitch, and may be set back more gently.
const linear_in = waves_in ++ [_]Port{audio("Lin FM")};
const gentle = [_]Param{ knob("LIN AMT", 0), choice("SYNC", &.{ "Off", "Hard", "Soft", "Turn" }, 1) };
const cell_modes = choice("MODE", &.{ "LP 24", "LP 18", "LP 12", "LP 6", "BP 12", "HP 24" }, 0);
const cell_ends = [_]Param{ knob("BASS", 0), knob("AGE", 25) };
/// The ladder had none of these at first, so they come last, and do nothing until
/// they are turned.
const rungs = [_]Param{ choice("MODE", &.{ "LP 24", "LP 18", "LP 12", "LP 6" }, 0), knob("BASS", 0), knob("AGE", 0) };
/// Two poles, taken out at three places.
const places = choice("MODE", &.{ "Low pass", "Band pass", "High pass", "Low + high" }, 0);
const stray = [_]Param{places} ++ cutoff ++ [_]Param{knob("AGE", 25)};

pub fn describe(kind: Kind) *const Module.Descriptor {
    const table = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .model_d = .{ .name = "Model D VCO", .what = "Discrete analog", .words = "moog voyager prodigy taurus shark tooth oscillator", .in = &linear_in, .out = &.{ audio("Out"), audio("Saw") }, .params = &(Vesta.pitch ++ [_]Param{ choice("WAVE", &Vesta.wave_names, 2), knob("LEVEL", 100), knob("ROUND", 0), range("PWM AMT", -100, 100, 50), knob("AGE", 40) } ++ gentle[0..1].* ++ [_]Param{choice("SYNC", &.{ "Off", "Hard", "Soft" }, 1)}) },
        .vesta1_vco = .{ .name = "Vesta1 VCO", .what = "Vesta1 modular", .words = "901 921b sine clamp oscillator", .in = &(linear_in ++ [_]Port{cv("Start")}), .out = &.{ audio("Out"), audio("Sine"), audio("Triangle"), audio("Saw"), audio("Pulse") }, .params = &(Vesta.pitch ++ width ++ [_]Param{ knob("SINE", 100), knob("TRIANGLE", 0), knob("SAW", 0), knob("PULSE", 0), .{ .name = "START AT", .max = 99, .initial = 0 }, knob("AGE", 25) } ++ gentle[0..1].* ++ [_]Param{choice("SYNC", &.{ "Off", "Hard", "Soft" }, 1)}) },
        .cem3340 = .{ .name = "CEM3340 VCO", .what = "Later Prophet-5", .words = "sequential curtis pro-one oberheim roland sh-101 jupiter-6 oscillator", .in = &linear_in, .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Triangle"), audio("Sub") }, .params = &(pitch ++ width ++ [_]Param{ knob("SAW", 100), knob("PULSE", 0), knob("TRIANGLE", 0), knob("SUB", 0), subs, knob("AGE", 25) } ++ gentle) },
        .ssm2030 = .{ .name = "SSM2030 VCO", .what = "First Prophet-5", .words = "sequential solid state music rossum e-mu oscillator", .in = &linear_in, .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Triangle") }, .params = &(pitch ++ width ++ [_]Param{ knob("SAW", 100), knob("PULSE", 0), knob("TRIANGLE", 0), knob("AGE", 40) } ++ gentle[0..1].* ++ [_]Param{choice("SYNC", &.{ "Off", "Hard", "Soft" }, 1)}) },
        .discrete_vco = .{ .name = "Discrete VCO", .what = "Glides between waves", .words = "sequential prophet-6 ob-6 trigon morph shape oscillator", .in = &(linear_in ++ [_]Port{cv("Shape")}), .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Triangle") }, .params = &(pitch ++ width ++ [_]Param{ range("SHAPE", 0, 200, 100), range("SHAPE AMT", -100, 100, 50), knob("LEVEL", 100), knob("SUB", 0), knob("AGE", 25) } ++ gentle) },
        .cem3394 = Prophet.Chip.about,
        .ssm2040 = .{ .name = "SSM2040 VCF", .what = "First Prophet-5", .words = "sequential solid state music rossum e-mu filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &([_]Param{cell_modes} ++ cutoff ++ cell_ends) },
        .cem3320 = .{ .name = "CEM3320 VCF", .what = "Later Prophet-5", .words = "sequential curtis pro-one oberheim ob-xa filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &([_]Param{cell_modes} ++ cutoff ++ cell_ends) },
        .sem_vcf = .{ .name = "SEM VCF", .what = "Low, notch, high", .words = "oberheim ob-6 state variable expander filter", .in = &(filter_in ++ [_]Port{cv("Morph")}), .out = &.{ audio("Out"), audio("Low"), audio("Band"), audio("High") }, .params = &(cutoff ++ [_]Param{ knob("MORPH", 0), knob("BAND", 0), knob("AGE", 25) }) },
        .pole_vcf = .{ .name = "Pole-mix VCF", .what = "Fifteen shapes", .words = "oberheim xpander matrix-12 multimode highpass bandpass notch phase allpass filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &([_]Param{choice("MODE", &cells.shape_names, 3)} ++ cutoff ++ cell_ends) },
        .cem3310 = Prophet.Adsr.about,
        .vesta1_vcf = Vesta.Coupler.about,
        .vesta1_env = Vesta.Contour.about,
        .cem3360 = Prophet.Vca.about,
        .poly_mod = Prophet.PolyMod.about,
        .vector_mixer = Prophet.Mixer.about,
        .vector_path = Prophet.Path.about,
        .juno_dco = .{ .name = "Juno DCO", .words = "roland oscillator", .in = &waves_in, .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Sub") }, .params = &([_]Param{choice("RANGE", &.{ "16'", "8'", "4'" }, 1)} ++ pitch[1..].* ++ width ++ [_]Param{ knob("SAW", 80), knob("PULSE", 0), knob("SUB", 40), knob("NOISE", 0) }) },
        .acid_vco = .{ .name = "303 VCO", .words = "roland acid bass oscillator", .in = &.{ cv("Pitch"), cv("FM") }, .out = &.{ audio("Out"), audio("Saw"), audio("Square") }, .params = &([_]Param{choice("WAVE", &.{ "Saw", "Square" }, 0)} ++ pitch ++ [_]Param{knob("AGE", 25)}) },
        .ms_vco = .{ .name = "MS VCO", .words = "korg ms-20 oscillator", .in = &waves_in, .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Triangle") }, .params = &(pitch ++ width ++ [_]Param{ knob("SAW", 100), knob("PULSE", 0), knob("TRIANGLE", 0), knob("CURVE", 15), knob("AGE", 40) }) },
        .ir3109 = .{ .name = "IR3109 VCF", .words = "roland juno jupiter filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &([_]Param{choice("MODE", &.{ "LP 24", "LP 12", "BP 12", "HP 24" }, 0)} ++ cutoff ++ [_]Param{ knob("CHARACTER", 0), knob("SPREAD", 0), range("CAP BP", -2000, 2000, 1250), range("DIV BP", -2500, 2500, -937), range("SEED", 0, 65535, 7) }) },
        .diode_ladder = .{ .name = "303 VCF", .words = "roland acid diode ladder filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &cutoff },
        .ladder = .{ .name = "Ladder VCF", .what = "Discrete analog", .words = "moog voyager transistor filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &(cutoff ++ rungs) },
        .korg35 = .{ .name = "MS VCF", .words = "korg ms-20 sallen filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &([_]Param{ choice("MODE", &.{ "Low pass", "High pass" }, 0), choice("CIRCUIT", &.{ "Diode", "OTA" }, 0) } ++ cutoff) },
        .bare_vcf = .{ .name = "Bare amp VCF", .what = "No capacitors", .words = "polivoks formanta soviet russian ussr kr140ud12 programmable op-amp slew howl filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &stray },
        .logic_vcf = .{ .name = "Logic VCF", .what = "CMOS inverters", .words = "edp wasp doepfer cd4069 cmos inverter ca3080 dirty filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &stray },
        .bridge_vcf = .{ .name = "Diode bridge VCF", .what = "Three inputs", .words = "steiner parker synthacon yusynth 1n4148 multimode scream filter", .in = &filter_in, .out = &.{audio("Out")}, .params = &stray },
        .gas_tubes = .{ .name = "Gas tubes", .what = "Subharmonics", .words = "trautonium trautwein sala thyratron neon relaxation subharmonic undertone divider early oscillator", .in = &.{ cv("Pitch"), audio("Sync"), cv("FM"), cv("Lock") }, .out = &.{ audio("Out"), audio("Master"), audio("Tube 1"), audio("Tube 2") }, .params = &(pitch ++ [_]Param{ knob("MASTER", 50), .{ .name = "DIVIDE 1", .min = 1, .max = 24, .initial = 2 }, knob("LEVEL 1", 60), .{ .name = "DIVIDE 2", .min = 1, .max = 24, .initial = 3 }, knob("LEVEL 2", 40), knob("LOCK", 50), knob("CURVE", 30), knob("HAZE", 10) }) },
        .rc_envelope = .{ .name = "RC envelope", .words = "adsr roland", .in = &.{ cv("Gate"), cv("Velo") }, .out = &.{ cv("Env"), cv("Inverse") }, .params = &.{ curved("ATTACK", 1, 10000, 3), curved("DECAY", 1, 10000, 400), knob("SUSTAIN", 50), curved("RELEASE", 1, 10000, 250), knob("VELO", 0) } },
        .swoop = .{ .name = "Swoop envelope", .what = "Yamaha CS filter", .words = "yamaha cs-80 gx-1 initial attack level dip peak", .in = &.{ cv("Gate"), cv("Velo") }, .out = &.{cv("Env")}, .params = &.{ curved("ATTACK", 1, 20000, 40), curved("DECAY", 1, 20000, 900), curved("RELEASE", 1, 20000, 700), knob("DIP", 30), knob("PEAK", 60), knob("VELO", 30) } },
        .ba662 = .{ .name = "BA662 VCA", .words = "roland amplifier", .in = &.{ audio("In"), cv("CV"), cv("Velo") }, .out = &.{audio("Out")}, .params = &.{ range("LEVEL", 0, 400, 100), knob("CV AMT", 100), knob("VELO", 60), range("DRIVE DB", -24, 24, 0) } },
        .noise = .{ .name = "Noise + S&H", .words = "random sample and hold", .in = &.{ audio("In"), cv("Clock") }, .out = &.{ audio("White"), audio("Pink"), cv("Held") }, .params = &.{ .{ .name = "RATE HZ", .min = 5, .max = 5000, .initial = 500, .log = true, .digits = 2 }, knob("SLEW", 0) } },
        .ring_mod = .{ .name = "Ring mod", .words = "multiply", .in = &.{ audio("X"), audio("Y") }, .out = &.{audio("Out")}, .params = &.{ range("DRIVE DB", -24, 24, 0), knob("LEAK", 5) } },
    });
    return table.getPtrConst(kind);
}

fn Filter(comptime Core: type) type {
    return struct {
        /// Two channels. The right one only runs once it differs.
        banks: [2]vcf.Bank(Core) = @splat(.{}),
        /// The capacitors that lead out of those that bend a sound to one side.
        out: [2]w.Pole = @splat(.{}),
        stereo: bool = false,
        /// How far the parts of each voice are from what is printed on them, from
        /// -1 to 1: four capacitors, the cutoff and the resonance.
        own: [6]V = @splat(@splat(0)),
    };
}
fn chances(comptime n: usize, seed: u32) [n]V {
    var random = w.Random.init(seed);
    var x: [n]V = undefined;
    for (&x) |*y| y.* = random.bipolar();
    return x;
}
const Tubes = struct { voices: [w.lanes]analog.Tubes, sync: Lanes = @splat(0) };
const Waves = struct {
    voices: [w.lanes]Vco,
    /// The last sample at the jacks that set them back, or to where they start.
    sync: Lanes = @splat(0),
    start: Lanes = @splat(0),
};
const State = union(enum) {
    waves: Waves,
    stages: Filter(vcf.Stages),
    diodes: Filter(vcf.Diodes),
    ladder: Filter(vcf.Ladder),
    sallen: Filter(vcf.Sallen),
    ssm: Filter(cells.Ssm2040),
    cem: Filter(cells.Cem3320),
    sem: Filter(cells.Sem),
    poles: Filter(cells.Poles),
    bare: Filter(strays.Bare),
    logic: Filter(strays.Logic),
    bridge: Filter(strays.Bridge),
    tubes: Tubes,
    coupler: Vesta.Coupler,
    adsr: Prophet.Adsr,
    contour: Vesta.Contour,
    vca: Prophet.Vca,
    poly_mod: Prophet.PolyMod,
    mixer: Prophet.Mixer,
    path: Prophet.Path,
    chip: Prophet.Chip,
    envelope: struct { circuit: small.Envelope = .{}, setup: small.Envelope.Setup = undefined },
    swoop: struct { circuit: small.Swoop = .{}, setup: small.Swoop.Setup = undefined },
    amp: [4]Glide,
    noise: small.Noise,
    ring: [2]Glide,
};
kind: Kind,
state: State,

/// Main thread.
pub fn create(alloc: std.mem.Allocator, kind: Kind, seed: u32) !*Vintage {
    const x = try alloc.create(Vintage);
    x.kind = kind;
    x.state = switch (kind) {
        .model_d, .vesta1_vco, .cem3340, .ssm2030, .discrete_vco, .juno_dco, .acid_vco, .ms_vco => blk: {
            Vco.prepare();
            var voices: [w.lanes]Vco = undefined;
            for (&voices, 0..) |*v, i| v.* = .init(seed *% 8 +% @as(u32, @intCast(i)));
            break :blk .{ .waves = .{ .voices = voices } };
        },
        .ir3109 => .{ .stages = .{} },
        .diode_ladder => .{ .diodes = .{} },
        .ladder => .{ .ladder = .{ .own = chances(6, seed) } },
        .vesta1_vcf => .{ .coupler = .{ .own = chances(7, seed) } },
        .korg35 => blk: {
            vcf.Sallen.prepare();
            break :blk .{ .sallen = .{} };
        },
        .ssm2040 => .{ .ssm = .{ .own = chances(6, seed) } },
        .cem3320 => .{ .cem = .{ .own = chances(6, seed) } },
        .sem_vcf => .{ .sem = .{ .own = chances(6, seed) } },
        .pole_vcf => .{ .poles = .{ .own = chances(6, seed) } },
        .bare_vcf => .{ .bare = .{ .own = chances(6, seed) } },
        .logic_vcf => .{ .logic = .{ .own = chances(6, seed) } },
        .bridge_vcf => .{ .bridge = .{ .own = chances(6, seed) } },
        .gas_tubes => blk: {
            Vco.prepare();
            var voices: [w.lanes]analog.Tubes = undefined;
            for (&voices, 0..) |*v, i| v.* = .init(seed *% 8 +% @as(u32, @intCast(i)));
            break :blk .{ .tubes = .{ .voices = voices } };
        },
        .cem3310 => .{ .adsr = .{ .own = chances(3, seed) } },
        .vesta1_env => .{ .contour = .{ .own = chances(3, seed) } },
        .cem3360 => .{ .vca = .{} },
        .poly_mod => .{ .poly_mod = .{} },
        .vector_mixer => .{ .mixer = .{} },
        .vector_path => .{ .path = .{} },
        .cem3394 => blk: {
            Vco.prepare();
            break :blk .{ .chip = .{ .circuit = .init(seed *% 8), .own = chances(2, seed) } };
        },
        .rc_envelope => .{ .envelope = .{} },
        .swoop => .{ .swoop = .{} },
        .ba662 => .{ .amp = @splat(.{}) },
        .noise => .{ .noise = .{ .random = .init(seed) } },
        .ring_mod => .{ .ring = @splat(.{}) },
    };
    return x;
}

/// All voices at one jack in one frame.
pub fn lanes(in: *const Module.Inputs, jack: usize, i: usize) [2]V {
    var left: Lanes = @splat(0);
    var right: Lanes = @splat(0);
    switch (in.count[jack]) {
        0 => {},
        1 => {
            const x = in.values[jack][0][i];
            return .{ all(x[0]), all(x[1]) };
        },
        else => |n| for (left[0..n], right[0..n], in.values[jack][0..n]) |*a, *b, *x| {
            a.* = x[i][0];
            b.* = x[i][1];
        },
    }
    return .{ left, right };
}
pub fn first(in: *const Module.Inputs, jack: usize, i: usize) V {
    return lanes(in, jack, i)[0];
}
pub fn give(m: *Module, jack: usize, voices: usize, i: usize, left: V, right: V) void {
    const a: Lanes = left;
    const b: Lanes = right;
    switch (m.out[jack]) {
        .audio => |*o| for (o.data[0..voices], a[0..voices], b[0..voices]) |*y, l, r| {
            y[i] = .{ l, r };
        },
        .cv => |*o| for (o.data[0..voices], a[0..voices]) |*y, l| {
            y[i] = l;
        },
        .notes => {},
    }
}
pub fn gains(db: f32) f32 {
    return @exp2(db / 6.0206);
}
/// One bit for each voice that a cable carries.
pub fn used(voices: usize) u8 {
    return @intCast((@as(u16, 1) << @intCast(voices)) - 1);
}
/// Middle C, where the pitch is 0.
pub const middle = 261.625565;
/// A cutoff in octaves, as far as the filters go.
pub fn hertz(octaves: V) V {
    return w.exp2(@min(all(14.5), @max(all(3), octaves)));
}

pub fn process(x: *Vintage, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    for (m.out[1..describe(x.kind).out.len]) |*o| switch (o.*) {
        .notes => {},
        inline else => |*p| p.voices = in.voices,
    };
    const s = m.smooth;
    const before = s[knobs(x.kind)];
    const moved = from == 0 and m.follow(ctx.frames);
    // Nobody hears any of the voices.
    if (heavy(x.kind) and ~in.asleep & used(in.voices) == 0) {
        if (x.state == .mixer) x.state.mixer.seen.clear(0);
        for (from..to) |i| for (0..describe(x.kind).out.len) |k| give(m, k, in.voices, i, all(0), all(0));
        return;
    }
    switch (x.state) {
        .waves => |*o| x.oscillate(o, m, in, from, to),
        .tubes => |*t| light(t, m, in, from, to),
        inline .stages, .diodes, .ladder, .sallen, .ssm, .cem, .sem, .poles, .bare, .logic, .bridge => |*f| {
            if (from == 0) {
                m.start = if (std.math.isNan(before)) s[knobs(x.kind)] else before;
                m.slope = (s[knobs(x.kind)] - m.start) / @as(f32, @floatFromInt(ctx.frames));
            }
            x.filter(f, m, in, from, to);
        },
        inline .adsr, .contour => |*e| e.process(m, in, moved, from, to),
        inline .vca, .poly_mod, .mixer, .path, .chip, .coupler => |*p| p.process(m, in, ctx, from, to),
        .envelope => |*e| {
            if (moved) e.setup = small.Envelope.setup(@exp2(s[0]) / 1000, @exp2(s[1]) / 1000, s[2] / 100, @exp2(s[3]) / 1000, m.rate);
            for (from..to) |i| {
                const y = e.circuit.tick(&e.setup, first(in, 0, i) >= all(0.5));
                const touch = if (in.count[1] == 0) all(1) else all(1 - s[4] / 100) + first(in, 1, i) * all(s[4] / 100);
                give(m, 0, in.voices, i, y * touch, y);
                give(m, 1, in.voices, i, all(1) - y * touch, y);
            }
        },
        .swoop => |*e| {
            if (moved) e.setup = small.Swoop.setup(@exp2(s[0]) / 1000, @exp2(s[1]) / 1000, @exp2(s[2]) / 1000, s[3] / 100, s[4] / 100, m.rate);
            for (from..to) |i| {
                const y = e.circuit.tick(&e.setup, first(in, 0, i) >= all(0.5));
                const touch = if (in.count[1] == 0) all(1) else all(1 - s[5] / 100) + first(in, 1, i) * all(s[5] / 100);
                give(m, 0, in.voices, i, y * touch, y * touch);
            }
        },
        .amp => |*g| for (from..to) |i| {
            const level = g[0].next(percent(m, 0), m.rate);
            // Without a cable there is nothing to close it.
            const follows = if (in.count[1] == 0) 0 else g[1].next(percent(m, 1), m.rate);
            const touch = if (in.count[2] == 0) 0 else g[2].next(percent(m, 2), m.rate);
            const drive = g[3].next(0.3 * gains(m.heard(3)), m.rate);
            const bias = all(level) * (all(1 - follows) + all(follows) * unit(first(in, 1, i))) * (all(1 - touch) + all(touch) * unit(first(in, 2, i)));
            const y = lanes(in, 0, i);
            give(m, 0, in.voices, i, small.amplify(y[0], bias, drive), small.amplify(y[1], bias, drive));
        },
        .noise => |*n| {
            const slew = s[1] / 100;
            const way = if (slew == 0) 1 else 1 - @exp(-1 / (m.rate * 0.5 * slew * slew));
            for (from..to) |i| {
                const y = n.tick(if (in.count[0] == 0) null else first(in, 0, i), if (in.count[1] == 0) null else first(in, 1, i), @exp2(s[0]) / 100 / m.rate, way);
                give(m, 0, in.voices, i, y.white, y.white);
                give(m, 1, in.voices, i, y.pink, y.pink);
                give(m, 2, in.voices, i, y.held, y.held);
            }
        },
        .ring => |*g| for (from..to) |i| {
            const drive = g[0].next(0.5 * gains(m.heard(0)), m.rate);
            const leak = g[1].next(percent(m, 1), m.rate);
            const a = lanes(in, 0, i);
            const b = lanes(in, 1, i);
            give(m, 0, in.voices, i, small.ring(a[0], b[0], drive, leak), small.ring(a[1], b[1], drive, leak));
        },
    }
}
fn percent(m: *const Module, i: usize) f32 {
    return m.heard(i) * 0.01;
}
pub fn unit(x: V) V {
    return @min(all(1), @max(all(0), x));
}
/// Where the voices are in the picture of a stick, if it has one.
pub fn seen(x: *const Vintage) ?*const Prophet.Seen {
    return switch (x.state) {
        .mixer => |*v| &v.seen,
        .path => |*v| &v.seen,
        else => null,
    };
}
/// Whether the amplifier closes all the way with its CV, for the plan that asks
/// which voices sound.
pub fn closes(x: *const Vintage, m: *const Module) bool {
    const depth = switch (x.state) {
        .amp => |*g| g[1].value,
        .vca => |*v| v.ramps.end[1],
        // The one on the chip has no knob for it.
        .chip => return true,
        else => unreachable,
    };
    return depth == 1 and m.nearest(1) == 100;
}
/// Where the setting of a filter's cutoff is. The others follow it.
fn knobs(kind: Kind) usize {
    return switch (kind) {
        .ir3109, .ssm2040, .cem3320, .pole_vcf, .bare_vcf, .logic_vcf, .bridge_vcf => 1,
        .korg35 => 2,
        else => 0,
    };
}

/// The tubes with gas in them, a voice at a time.
fn light(t: *Tubes, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const s = m.smooth;
    var setup = analog.Tubes.Setup{
        .by = .{ @floatFromInt(m.nearest(5)), @floatFromInt(m.nearest(7)) },
        .curve = s[10] / 100,
        .haze = s[11] / 100,
    };
    const level = [3]f32{ s[4] / 100, s[6] / 100, s[8] / 100 };
    const tune = s[0] + s[1] / 12 + s[2] / 1200;
    for (0..in.voices) |v| {
        if (in.asleep >> @intCast(v) & 1 != 0) {
            for (m.out[0..4]) |*y| @memset(y.audio.data[v][from..to], sig.both(0));
            continue;
        }
        var known: f64 = std.math.nan(f64);
        var cycles: f64 = 0;
        for (from..to) |i| {
            const high = std.math.clamp(tune + in.cvAt(0, v, i) + in.cvAt(2, v, i) * s[3] * 0.02, -12, 7);
            if (high != known) {
                known = high;
                cycles = middle * @exp2(high) / m.rate;
            }
            const now = in.cvAt(1, v, i);
            const since: ?f64 = if (t.sync[v] <= 0 and now > 0) now / (now - t.sync[v]) else null;
            t.sync[v] = now;
            setup.lock = std.math.clamp(s[9] / 50 + in.cvAt(3, v, i) * 2, 0, 2);
            const y = t.voices[v].tick(&setup, cycles, since);
            var sum: f32 = 0;
            for (y, level) |a, b| sum += a * b;
            m.out[0].audio.data[v][i] = sig.both(sum);
            for (m.out[1..4], y) |*out, a| out.audio.data[v][i] = sig.both(a);
        }
    }
}
fn oscillate(x: *const Vintage, o: *Waves, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const s = m.smooth;
    const Wave = Vco.Wave;
    const saw = @backingInt(Wave.saw);
    const pulse = @backingInt(Wave.pulse);
    const triangle = @backingInt(Wave.triangle);
    const sub = @backingInt(Wave.sub);
    const sine = sub;
    var setup = Vco.Setup{};
    var octaves: f32 = undefined;
    var fm: f32 = undefined;
    var wide: [2]f32 = .{ 50, 0 };
    // How much of each wave is in the mix, and of noise.
    var mix: [5]f32 = @splat(0);
    // Where it stands between the waves, and how far the jack moves that.
    var shape: ?[2]f32 = null;
    var linear: f32 = 0;
    var sync: i32 = 1;
    // Where in the cycle a push at the last jack puts it.
    var start: ?f64 = null;
    switch (x.kind) {
        .model_d => {
            setup = .{ .model = .moog, .round = s[6] / 100, .age = s[8] / 100 };
            octaves = s[0];
            fm = s[3];
            const wave = &Vesta.waves[@intCast(m.nearest(4))];
            wide = .{ wave.width * 100, s[7] };
            for ([_]usize{ saw, pulse, triangle }, wave.mix) |k, part| mix[k] = part * s[5];
            linear = s[9];
            sync = m.nearest(10);
        },
        .vesta1_vco => {
            setup = .{ .model = .moog, .age = s[11] / 100 };
            octaves = s[0];
            fm = s[3];
            wide = s[4..6].*;
            mix[sine] = s[6];
            mix[triangle] = s[7];
            mix[saw] = s[8];
            mix[pulse] = s[9];
            start = s[10] / 100;
            linear = s[12];
            sync = m.nearest(13);
        },
        .cem3340 => {
            setup = .{ .model = .curtis, .sub = @fromBackingInt(@intCast(m.nearest(10))), .age = s[11] / 100 };
            octaves = s[0];
            fm = s[3];
            wide = s[4..6].*;
            mix[saw] = s[6];
            mix[pulse] = s[7];
            mix[triangle] = s[8];
            mix[sub] = s[9];
            linear = s[12];
            sync = m.nearest(13);
        },
        .ssm2030 => {
            // It takes a microsecond to fall back, which only its highest notes
            // can tell.
            setup = .{ .model = .ramp, .age = s[9] / 100, .fall = 1e-6 };
            octaves = s[0];
            fm = s[3];
            wide = s[4..6].*;
            mix[saw] = s[6];
            mix[pulse] = s[7];
            mix[triangle] = s[8];
            linear = s[10];
            sync = m.nearest(11);
        },
        .discrete_vco => {
            setup = .{ .model = .ramp, .bend = s[10] * 0.0005, .age = s[10] / 100 };
            octaves = s[0];
            fm = s[3];
            wide = s[4..6].*;
            shape = .{ s[6] / 100, s[7] / 100 };
            mix[sub] = s[9];
            linear = s[11];
            sync = m.nearest(12);
        },
        .juno_dco => {
            const feet = m.nearest(0);
            setup = .{ .model = .juno, .clock = @floatFromInt(@as(u32, 1_000_000) << @intCast(feet)) };
            octaves = @floatFromInt(feet - 1);
            fm = s[3];
            wide = s[4..6].*;
            mix[saw] = s[6];
            mix[pulse] = s[7];
            mix[sub] = s[8];
            mix[4] = s[9];
        },
        .acid_vco => {
            setup = .{ .model = .acid, .age = s[5] / 100 };
            octaves = s[1];
            fm = s[4];
            mix[if (m.nearest(0) == 0) saw else pulse] = 100;
        },
        .ms_vco => {
            setup = .{ .model = .ramp, .bend = s[9] * 0.009, .age = s[10] / 100 };
            octaves = s[0];
            fm = s[3];
            wide = s[4..6].*;
            mix[saw] = s[6];
            mix[pulse] = s[7];
            mix[triangle] = s[8];
        },
        else => unreachable,
    }
    if (sync > 0) setup.sync = @fromBackingInt(@intCast(sync - 1));
    const tune = octaves + (if (x.kind == .acid_vco) s[2] / 12 + s[3] / 1200 else s[1] / 12 + s[2] / 1200);
    const acid = x.kind == .acid_vco;
    const bend = fm * 0.02;
    const fm_jack: usize = if (acid) 1 else 2;
    for (0..in.voices) |v| {
        const voice = &o.voices[v];
        if (in.asleep >> @intCast(v) & 1 != 0) {
            for (m.out[0..describe(x.kind).out.len]) |*y| @memset(y.audio.data[v][from..to], sig.both(0));
            continue;
        }
        // Most frames repeat the last pitch, and powers are slow.
        var known: f64 = std.math.nan(f64);
        var cycles: f64 = 0;
        for (from..to) |i| {
            const high = std.math.clamp(tune + in.cvAt(0, v, i) + in.cvAt(fm_jack, v, i) * bend, -12, 7) + voice.wander(&setup, m.rate);
            if (high != known) {
                known = high;
                cycles = middle * @exp2(high) / m.rate;
            }
            // It starts over where the sound at the jack goes up through nothing.
            var since: ?f64 = null;
            var part = wide[0] / 100;
            if (!acid) {
                const now = in.cvAt(1, v, i);
                if (sync > 0 and o.sync[v] <= 0 and now > 0) since = now / (now - o.sync[v]);
                o.sync[v] = now;
                part = std.math.clamp(part + in.cvAt(3, v, i) * wide[1] / 200, 0.01, 0.99);
            }
            if (start) |there| {
                const now = in.cvAt(5, v, i);
                const pushed = o.start[v] < 0.5 and now >= 0.5;
                if (pushed) since = (now - 0.5) / (now - o.start[v]);
                setup.start = if (pushed) there else 0;
                setup.sync = if (pushed or sync < 2) .hard else .soft;
                o.start[v] = now;
            }
            if (shape) |by| {
                // From the triangle over the saw to the pulse.
                const at = std.math.clamp(by[0] + in.cvAt(5, v, i) * by[1], 0, 2);
                mix[triangle] = s[8] * @max(0, 1 - at);
                mix[saw] = s[8] * (1 - @abs(at - 1));
                mix[pulse] = s[8] * @max(0, at - 1);
            }
            // At 100, one at the jack adds four times the pitch. Below nothing, it
            // runs backwards.
            const through = if (linear == 0) cycles else cycles * (1 + 0.04 * linear * in.cvAt(4, v, i));
            const y = voice.tick(&setup, through, part, since, m.rate);
            var sum: f32 = 0;
            for (y, mix[0..4]) |a, b| sum += a * b;
            if (mix[4] > 0) sum += @as(f32, @floatCast(voice.random.bipolar())) * mix[4];
            const jacks: [4]f32 = switch (x.kind) {
                .vesta1_vco => .{ y[sine], y[triangle], y[saw], y[pulse] },
                .cem3340 => .{ y[saw], y[pulse], y[triangle], y[sub] },
                .juno_dco => .{ y[saw], y[pulse], y[sub], 0 },
                .acid_vco => .{ y[saw], y[pulse], 0, 0 },
                else => .{ y[saw], y[pulse], y[triangle], 0 },
            };
            m.out[0].audio.data[v][i] = sig.both(sum / 100);
            for (m.out[1..describe(x.kind).out.len], 0..) |*out, k| out.audio.data[v][i] = sig.both(jacks[k]);
        }
    }
}

fn filter(x: *const Vintage, f: anytype, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const Core = @TypeOf(f.banks[0].core);
    const chip = Core == cells.Ssm2040 or Core == cells.Cem3320 or Core == cells.Poles;
    const sem = Core == cells.Sem;
    const ladder = Core == vcf.Ladder;
    const odd = Core == strays.Bare or Core == strays.Logic or Core == strays.Bridge;
    const s = m.smooth;
    const k = knobs(x.kind);
    // The settings that only some of them have, after those of all.
    const ends = k + @as(usize, if (ladder) 6 else 5);
    const drive = gains(s[k + 4]);
    const late = Core == vcf.Sallen and m.nearest(1) == 1;
    const mode: u8 = if (ladder) @intCast(m.nearest(5)) else if (Core == vcf.Stages or chip or odd) @intCast(m.nearest(0)) else if (Core == vcf.Sallen) @intCast(m.nearest(0) + 2 * m.nearest(1)) else 0;
    const top: f32 = if (Core == vcf.Sallen) (if (late) Core.late_top else Core.top) else Core.top;
    // A full sound at the jack, in what the circuit counts in.
    const full: f32 = switch (Core) {
        vcf.Stages => 0.2,
        vcf.Ladder => 0.3,
        vcf.Diodes => 0.35,
        vcf.Sallen => if (late) Core.late_reference else Core.early_reference,
        cells.Ssm2040, cells.Cem3320, cells.Sem, cells.Poles, strays.Bare, strays.Logic, strays.Bridge => Core.full,
        else => @compileError("no such filter"),
    };
    // Where diodes hold the sound, it does not get louder with the drive.
    var make = 1 / full / if (Core == vcf.Sallen and !late) @min(1, drive) else drive;
    // Roland gives back some of the bass that the resonance takes.
    if (Core == vcf.Stages) {
        make *= 1 + s[k + 1] / 100;
        if (from == 0) {
            const profile = circuit.Profile{ .cap_bp = m.nearest(ends + 2), .divider_bp = m.nearest(ends + 3), .seed = @intCast(m.nearest(ends + 4)) };
            var cap: V = undefined;
            var divider: V = undefined;
            inline for (0..w.lanes) |slot| {
                const ratios = circuit.voice(profile, s[ends] / 100, s[ends + 1] / 100, @intCast(slot));
                cap[slot] = ratios.capacitance;
                divider[slot] = ratios.divider;
            }
            for (&f.banks) |*bank| {
                bank.core.inverse_cap = all(1) / cap;
                bank.core.divider = divider;
                bank.core.inverse_product = bank.core.inverse_cap / divider;
            }
        }
    }
    const leads = Core == vcf.Diodes or Core == vcf.Sallen or chip or odd;
    const slow = @tan(20.0 / 2.0 / m.rate);
    const over = vcf.Bank(Core).over(m.rate);
    const rate = m.rate * @as(f32, @floatFromInt(over));
    // No two voices are quite alike.
    const age = if (chip or ladder) s[ends + 1] / 100 else if (sem) s[k + 7] / 100 else if (odd) s[ends] / 100 else 0;
    const apart = f.own[4] * all(0.12 * age);
    const eager = all(1) + f.own[5] * all(0.06 * age);
    if ((chip or ladder) and from == 0) for (&f.banks) |*bank| {
        bank.core.bass = s[ends] / 100;
        for (&bank.core.skew, f.own[0..4]) |*to_this, own| to_this.* = all(1) + own * all(0.05 * age);
    };
    for (from..to) |i| {
        const octaves = all(m.start + m.slope * @as(f32, @floatFromInt(i + 1))) + first(in, 1, i) * all(s[k + 2] * 0.08) + first(in, 2, i) * all(s[k + 3] * 0.01) + apart;
        const hz = hertz(octaves);
        const control = vcf.Control{ .k = unit(all(s[k + 1] / 100) + first(in, 3, i)) * all(top) * eager, .mode = mode, .rate = rate };
        const sound = lanes(in, 0, i);
        const left = finite(sound[0]);
        const right = finite(sound[1]);
        if (!f.stereo and w.largest(left - right) > 0) {
            f.stereo = true;
            f.banks[1] = f.banks[0];
            f.out[1] = f.out[0];
        }
        var y = [2]V{ left, right };
        // What a filter with several outputs gives at each of them.
        var taps: [2]cells.Sem.Out = undefined;
        const sides: usize = if (f.stereo) 2 else 1;
        for (y[0..sides], taps[0..sides], f.banks[0..sides], f.out[0..sides]) |*v, *tap, *bank, *out| {
            const z = bank.tick(v.* * all(full * drive), hz, &control, over);
            if (sem) {
                for (tap, z) |*a, b| a.* = b * all(make);
                // The knob leads from the low tones over both, which is a notch,
                // to the high ones.
                const at = unit(all(s[k + 5] / 100) + first(in, 4, i));
                const both = @min(all(1), all(2) - at - at) * tap[0] + @min(all(1), at + at) * tap[2];
                v.* = both + (tap[1] - both) * all(s[k + 6] / 100);
            } else v.* = z * all(make);
            if (leads) v.* = out.high(v.*, slow);
        }
        give(m, 0, in.voices, i, y[0], y[sides - 1]);
        if (sem) for (0..3) |n| give(m, 1 + n, in.voices, i, taps[0][n], taps[sides - 1][n]);
    }
}
/// One bad sample would otherwise stay in the capacitors.
pub fn finite(x: V) V {
    return @select(f32, @abs(x) < all(1000), x, all(0));
}
