//! The rack stores the device kind and all musical settings, including drawn points.
const std = @import("std");
const Module = @import("../rack/module.zig");
const Works = Module.Works;
const P = Module.Param;
pub const Family = enum { oscillator, nature, chaos, life, event, signal };
pub const Kind = enum {
    universal_lfo,
    curve_lab,
    wave_morph,
    phase_bank,
    random_walk,
    function_generator,
    rhythm_shaper,
    harmonic_lfo,
    motion_field,
    gravity,
    orbit,
    pendulum,
    swarm,
    springs,
    wind,
    ripple,
    attractor,
    logistic,
    fractal,
    cellular,
    reaction,
    henon,
    topology,
    chaos_network,
    evolution,
    forest,
    colony,
    mycelium,
    predator,
    migration,
    growth,
    emergence,
    gravity_seq,
    markov_seq,
    memory_seq,
    euclid_seq,
    orbit_seq,
    phase_seq,
    cell_seq,
    phrase_seq,
    motion_mixer,
    quantizer,
    slew,
    comparator,
    math_lab,
    audio_analysis,
    state_grid,
    mod_matrix,
    pub fn family(k: Kind) Family {
        return @fromBackingInt(@intCast(@backingInt(k) / 8));
    }
};
const names = [_][]const u8{ "Universal LFO", "Curve Lab", "Wave Morph", "Phase Bank", "Random Walk", "Function Generator", "Rhythm Shaper", "Harmonic LFO", "Motion Field", "Gravity", "Orbit", "Pendulum", "Swarm", "Springs", "Wind", "Ripple", "Attractor", "Logistic", "Fractal", "Cellular", "Reaction", "Hénon", "Topology", "Chaos Network", "Evolution", "Forest", "Colony", "Mycelium", "Predator", "Migration", "Growth", "Emergence", "Gravity Seq", "Markov Seq", "Memory Seq", "Euclid Seq", "Orbit Seq", "Phase Seq", "Cell Seq", "Phrase Seq", "Motion Vector Mixer", "Quantizer", "Slew", "Comparator", "Math Lab", "Audio Analysis", "State Grid", "Mod Matrix" };
const subtitles = [_][]const u8{
    "Clocked and free waves", "Drawable envelope",        "Wavetable crossfade", "Four phase offsets", "Bounded drift",        "Attack and decay",      "Polymeter",             "Additive modulation",
    "Particle flow field",    "Attraction and repulsion", "Orbital motion",      "Coupled pendulums",  "Flocking",             "Mass and spring chain", "Wind currents",         "Interacting waves",
    "Lorenz, Rössler, Aizawa, Thomas",
    "Logistic map",           "Julia and Mandelbrot",     "Cellular automaton",  "Reaction diffusion", "Quadratic map",        "Torus coordinates",     "Coupled logistic maps", "Selection and mutation",
    "Recursive branches",     "Resource competition",     "Branching network",   "Predator and prey",  "Seasonal flock",       "L-system",              "Phase synchronization", "Bouncing notes",
    "Weighted transitions",   "Lockable mutations",       "Polymetric rhythms",  "Orbit crossings",    "Phase coincidences",   "Cellular notes",        "Harmonic phrases",      "Four-way crossfade",
    "Scale and value steps",  "Rise and fall",            "Threshold gates",     "Voltage operations", "Bands and transients", "Four corner morph",     "Four CV routes",
};
fn range(name: []const u8, min: i32, max: i32, initial: i32) P {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
fn pct(name: []const u8, initial: i32) P {
    return range(name, 0, 100, initial);
}
fn signed(name: []const u8, initial: i32) P {
    return range(name, -100, 100, initial);
}
fn choice(name: []const u8, labels: []const []const u8, initial: i32) P {
    return .{ .name = name, .labels = labels, .max = labels.len - 1, .initial = initial };
}
fn toggle(name: []const u8, initial: i32) P {
    return choice(name, &.{ "Off", "On" }, initial);
}
const seed = range("SEED", 1, 65535, 17);
const scale = choice("SCALE", &Works.scale_names, 9);
const root = choice("ROOT", &Works.root_names, 0);
const waves = &.{ "Sine", "Triangle", "Saw", "Ramp", "Pulse", "Sample hold", "Smooth noise", "Sine fold", "Stairs", "Exponential", "Bounce", "Trapezoid" };
const common = [_]P{ choice("SYNC", &Works.division_names, 0), P{ .name = "RATE HZ", .min = 1, .max = 50000, .initial = 100, .digits = 2, .log = true }, seed };
const osc = common ++ [_]P{ signed("DEPTH", 100), signed("OFFSET", 0), pct("PHASE", 0), range("SLEW MS", 0, 2000, 0), range("STEPS", 0, 64, 0), toggle("UNIPOLAR", 0) };
const field = common ++ [_]P{ range("PARTICLES", 1, 256, 5), pct("FORCE", 75), pct("STIR", 25), pct("SPREAD", 65), pct("DRAG", 12), pct("BOUNCE", 88), choice("EDGE", &.{ "Reflect", "Wrap", "Absorb" }, 0), choice("SPACE", &.{ "2D", "3D" }, 0), range("FOLLOW", 1, 256, 1), signed("FOCUS X", 0), signed("FOCUS Y", 0) };
pub const flow_start = field.len + 1;
pub const curve_start = osc.len + 2;
fn bars(label: []const u8) [16]P {
    var a: [16]P = undefined;
    for (&a, 0..) |*p, i| {
        p.* = signed(std.fmt.comptimePrint("{s} {d}", .{ label, i + 1 }), @intFromFloat(@round(90 * @sin(2 * std.math.pi * @as(f32, @floatFromInt(i)) / 16))));
        p.hidden = true;
    }
    return a;
}
const event = [_]P{ choice("CLOCK", &Works.division_names, 2), Works.rate_hz, seed, scale, root, range("LOW KEY", 0, 115, 48), range("SPAN", 1, 72, 24), pct("CHANCE", 100), range("GATE", 1, 200, 70), range("VELOCITY", 1, 127, 100), choice("LANE", &.{ "Melody", "Bass", "Chords", "Drums" }, 0) };
const matrix = blk: {
    var a: [4 * 11]P = undefined;
    for (0..4) |i| {
        const l = [2]u8{ 'A' + i, ' ' };
        a[i * 11 ..][0..11].* = .{ choice(l ++ "FROM", &.{ "X", "Y", "Z", "W" }, i), signed(l ++ "DEPTH", 100), signed(l ++ "OFFSET", 0), signed(l ++ "MIN", -100), signed(l ++ "MAX", 100), signed(l ++ "CURVE", 0), pct(l ++ "DEAD", 0), pct(l ++ "HYST", 0), range(l ++ "STEPS", 0, 64, 0), range(l ++ "MS", 0, 2000, 0), choice(l ++ "MODE", &.{ "Bipolar", "Unipolar", "Multiply", "Hold" }, 0) };
    }
    break :blk a;
};
fn params(comptime k: Kind) []const P {
    const amount = pct("AMOUNT", 50);
    const length = range("LENGTH", 1, 32, 16);
    const rule = range("RULE", 0, 255, 90);
    const shape = choice("WAVE", waves, 0);
    const skew = range("SKEW", 1, 99, 50);
    return switch (k) {
        .universal_lfo => &(osc ++ [_]P{ shape, skew, pct("PROB", 100) }),
        .curve_lab => &(osc ++ [_]P{ toggle("LOOP", 1), signed("BEND", 0) } ++ bars("POINT")),
        .wave_morph => &(osc ++ [_]P{ shape, choice("INTO", waves, 2), pct("MORPH", 50) }),
        .phase_bank => &(osc ++ [_]P{ shape, pct("SHIFT", 25) }),
        .random_walk => &(osc ++ [_]P{ pct("STRIDE", 25), signed("BIAS", 0), pct("PROB", 85) }),
        .function_generator => &(osc ++ [_]P{ toggle("LOOP", 1), range("ATTACK", 1, 99, 25), signed("BEND", -30) }),
        .rhythm_shaper => &(osc ++ [_]P{ range("BEATS", 1, 32, 5), range("OVER", 1, 32, 4) }),
        .harmonic_lfo => &(osc ++ [_]P{ pct("SECOND", 50), pct("THIRD", 30), pct("FOURTH", 10) }),
        .motion_field => &(field ++ [_]P{choice("FIELD", &.{ "Vortex", "Crosswind", "Figure 8", "Drawn" }, 0)} ++ bars("FLOW")),
        .gravity => &(field ++ [_]P{toggle("REPEL", 0)}),
        .pendulum => &(field ++ [_]P{toggle("DOUBLE", 1)}),
        .swarm => &(field ++ [_]P{ pct("SEPARATE", 65), pct("ALIGN", 40), pct("COHERE", 60) }),
        .orbit, .springs, .wind, .ripple => &field,
        .attractor => &(common ++ [_]P{ choice("SYSTEM", &.{ "Lorenz", "Rossler", "Aizawa", "Thomas" }, 0), pct("DRIVE", 50) }),
        .cellular => &(common ++ [_]P{rule}),
        .fractal => &(common ++ [_]P{ choice("SET", &.{ "Julia", "Mandelbrot" }, 0), pct("ZOOM", 20) }),
        .logistic, .henon, .chaos_network, .topology, .reaction, .forest, .predator, .migration, .emergence, .colony, .mycelium, .growth => &(common ++ [_]P{amount}),
        .evolution => &(common ++ [_]P{ pct("MUTATE", 12), pct("TARGET", 60) }),
        .gravity_seq => &(event ++ [_]P{ range("BALLS", 1, 16, 5), pct("GRAVITY", 60), pct("BOUNCE", 80), pct("DRAG", 15), toggle("GRID", 0) }),
        .markov_seq => &(event ++ [_]P{ pct("STAY", 15), pct("UP", 55), pct("LEAP", 20) }),
        .memory_seq => &(event ++ [_]P{ length, pct("MUTATE", 20), toggle("LOCK", 0) }),
        .euclid_seq => &(event ++ [_]P{ length, range("HITS", 0, 32, 5), range("SECOND", 1, 32, 7), range("HITS B", 0, 32, 3) }),
        .orbit_seq, .phase_seq => &(event ++ [_]P{ range("RATIO A", 1, 32, 3), range("RATIO B", 1, 32, 5), pct("PHASE", 20) }),
        .cell_seq => &(event ++ [_]P{ rule, length }),
        .phrase_seq => &(event ++ [_]P{ length, pct("REST", 20), pct("CHORD", 35) }),
        .motion_mixer => &.{ signed("X", 0), signed("Y", 0) },
        .quantizer => &.{ scale, root, range("STEPS", 0, 64, 0), choice("CHORD", &.{ "None", "Major", "Minor" }, 0) },
        .slew => &.{ range("RISE MS", 0, 5000, 100), range("FALL MS", 0, 5000, 300) },
        .comparator => &.{ signed("LEVEL", 0), pct("HYST", 5) },
        .math_lab => &.{ choice("OP", &.{ "Add", "Subtract", "Multiply", "Divide", "Min", "Max", "Fold", "Absolute", "Sine" }, 0), signed("BIAS", 0) },
        .audio_analysis => &.{ range("ATTACK MS", 1, 500, 5), range("FALL MS", 1, 2000, 120), pct("THRESH", 20) },
        .state_grid => &.{ signed("X", 0), signed("Y", 0), signed("A X", -100), signed("A Y", -100), signed("B X", 100), signed("B Y", -100), signed("C X", -100), signed("C Y", 100), signed("D X", 100), signed("D Y", 100) },
        .mod_matrix => &matrix,
    };
}
fn cv(name: []const u8) Module.Port {
    return .{ .name = name, .type = .cv };
}
const note = Module.Port{ .name = "Notes", .type = .notes };
const xy = [_]Module.Port{ cv("X"), cv("Y"), cv("Z"), cv("W") };
const table = blk: {
    @setEvalBranchQuota(200000);
    var entries: [names.len]Module.Descriptor = undefined;
    for (std.enums.values(Kind), 0..) |k, i| {
        if (!std.mem.eql(u8, @tagName(k), @tagName(@as(Module.Kind, @fromBackingInt(@backingInt(Module.Kind.universal_lfo) + i))))) @compileError("Motion device order");
        entries[i] = .{ .name = names[i], .what = subtitles[i], .words = switch (k.family()) {
            .event => "motion midi generator sequencer",
            .nature => "motion physics particle simulation",
            .chaos => "motion chaos nonlinear",
            .life => "motion life generative",
            .oscillator => "motion oscillator lfo modulation",
            .signal => "motion cv modulation",
        }, .in = switch (k.family()) {
            .event => &.{ note, cv("Trigger"), cv("Pitch"), cv("Chance") },
            .signal => switch (k) {
                .audio_analysis => &.{.{ .name = "Audio", .type = .audio }},
                .motion_mixer => &.{ cv("A"), cv("B"), cv("C"), cv("D"), cv("X"), cv("Y") },
                .mod_matrix => &.{ cv("X"), cv("Y"), cv("Z"), cv("W"), cv("Control") },
                .state_grid, .comparator, .math_lab => &.{ cv("X"), cv("Y") },
                .quantizer, .slew => &.{cv("In")},
                else => unreachable,
            },
            .chaos, .life => if (k == .cellular) &.{ cv("Reset"), cv("Rate"), note } else &.{ cv("Reset"), cv("Rate"), cv("Shape"), note },
            .nature => &.{ cv("Reset"), cv("Rate"), cv("Focus X"), cv("Focus Y"), cv("Impulse"), note },
            .oscillator => &.{ cv("Reset"), cv("Rate"), cv("Shape"), cv("Phase"), note },
        }, .out = switch (k.family()) {
            .event => &.{ .{ .name = "All", .type = .notes }, .{ .name = "Melody", .type = .notes }, .{ .name = "Bass", .type = .notes }, .{ .name = "Chords", .type = .notes }, .{ .name = "Drums", .type = .notes } },
            .nature => &.{ cv("X"), cv("Y"), cv("Z"), cv("Speed"), cv("Accel"), cv("Direction"), cv("Distance"), cv("Phase"), cv("Age"), cv("Collision"), cv("Density") },
            .signal => switch (k) {
                .audio_analysis => &.{ cv("Level"), cv("Transient"), cv("Low"), cv("High") },
                .mod_matrix => &.{ cv("A"), cv("B"), cv("C"), cv("D") },
                .state_grid => &.{ cv("X"), cv("Y") },
                .comparator => &.{ cv("Above"), cv("Below"), cv("Rise"), cv("Fall") },
                else => &.{cv("Out")},
            },
            else => &xy,
        }, .params = params(k) };
    }
    break :blk entries;
};
pub fn describe(k: Kind) *const Module.Descriptor {
    return &table[@backingInt(k)];
}
