//! MegaParsec factory programs. Each starts from the complete knob defaults,
//! so a program never borrows an earlier patch's feedback, arp or modulation.
//! Construct the settings at compile time and publish each knob just once.
const std = @import("std");
const Module = @import("module.zig");
const P = @import("parsec_params.zig");

pub const names = [_][]const u8{
    "Europa Ice",   "Vela Strings", "Io Basalt",   "Altair Glass",
    "Mira Helix",   "Titan Dunes",  "Oort Veil",   "Triton Reeds",
    "Pulsar Steps", "Cygnus Arp",   "Orion Choir", "Lunar Receiver",
};

pub fn load(m: *Module, index: usize) void {
    if (m.kind != .mega_parsec or index >= bank.len) return;
    for (&bank[index].values, 0..) |v, i| m.set(i, v);
}

const Program = struct {
    values: [P.count]i32 = undefined,
    routes: usize = 0,

    fn blank() Program {
        var p = Program{};
        for (P.params, 0..) |param, i| p.values[i] = param.initial;
        for (0..8) |i| {
            p.slot(i, .off, .{ .level = 0, .pan = 0, .tune = 0, .fine = 0 }, .{ .mode = "Bypass" });
        }
        p.put(P.route(0, .source), "None");
        p.put(P.route(0, .depth), 0);
        return p;
    }
    fn put(p: *Program, comptime i: usize, comptime value: anytype) void {
        const param = P.params[i];
        const v: i32 = if (@typeInfo(@TypeOf(value)) == .pointer) for (param.labels.?, 0..) |label, k| {
            if (std.mem.eql(u8, value, label)) break @intCast(k);
        } else @compileError("Unknown MegaParsec choice for " ++ param.name) else value;
        if (v < param.min or v > param.max) @compileError("MegaParsec control outside its range: " ++ param.name);
        p.values[i] = v;
    }
    fn group(p: *Program, comptime T: type, comptime base: usize, comptime set: anytype) void {
        for (@typeInfo(@TypeOf(set)).@"struct".field_names) |name| {
            p.put(base + @as(usize, @backingInt(@field(T, name))), @field(set, name));
        }
    }
    fn main(p: *Program, comptime values: anytype) void {
        p.group(P.Main, P.main(.voices), values);
    }
    fn slot(p: *Program, comptime i: usize, comptime engine: P.Engine, comptime primary: anytype, comptime extra: anytype) void {
        p.put(P.slot(i, .engine), @backingInt(engine));
        p.group(P.Primary, P.slot(i, .engine), primary);
        p.group(P.Extra, P.extra(i, .variant), extra);
    }
    fn bus(p: *Program, comptime values: anytype) void {
        p.group(P.Master, P.master(.routing), values);
    }
    fn filter(p: *Program, comptime i: usize, comptime values: anytype) void {
        p.group(P.Filter, P.filter(i, .mode), values);
    }
    fn echo(p: *Program, comptime mode: []const u8, comptime left: anytype, comptime right: anytype) void {
        p.put(P.master(.delay_mode), mode);
        p.group(P.Delay, P.delay(0, .time), left);
        p.group(P.Delay, P.delay(1, .time), right);
    }
    fn lfo(p: *Program, comptime i: usize, comptime values: anytype) void {
        p.group(P.Lfo, P.lfo(i, .wave), values);
    }
    fn route(p: *Program, comptime source: []const u8, comptime target: []const u8, comptime dest: P.Dest, comptime depth: i32) void {
        p.put(P.route(p.routes, .source), source);
        p.put(P.route(p.routes, .target), target);
        p.put(P.route(p.routes, .dest), @backingInt(dest));
        p.put(P.route(p.routes, .depth), depth);
        p.routes += 1;
    }
    fn node(p: *Program, comptime from: usize, comptime to: usize, comptime gain: i32) void {
        p.put(P.matrix(from, to), gain);
    }
    fn steps(p: *Program, comptime lane: usize, comptime sync: []const u8, comptime values: []const i32) void {
        const base = P.lane(lane);
        p.put(base, sync);
        p.put(base + 1, values.len);
        for (values, 0..) |v, k| p.put(base + 2 + k, v);
    }
    fn arp(p: *Program, comptime name: []const u8, comptime value: anytype) void {
        for (P.arp_params, 0..) |param, i| {
            if (std.mem.eql(u8, name, param.name)) return p.put(P.arp_start + i, value);
        }
        @compileError("MegaParsec arp parameter missing: " ++ name);
    }
};

const bank = blk: {
    @setEvalBranchQuota(1000000);
    var patches: [names.len]Program = @splat(Program.blank());
    // Europa Ice. Slow bow with a brighter octave blooming on pressure.
    {
        const p = &patches[0];
        p.main(.{ .env_a = 245, .env_r = 3550, .env_mix = 22, .env_vel = -28, .env_key = 13, .volume = 61 });
        p.slot(5, .modal, .{ .level = 63, .tone = 52, .feedback = 94, .damping = 32, .pan = -14 }, .{ .exciter = "Bowed", .drone = 53, .drift = 68, .spread = 85, .drive = 15, .wet = 89, .a = 90, .a2 = 1450, .mix = 22 });
        p.slot(3, .wavetable, .{ .level = 21, .tune = 12, .fine = 5, .tone = 36, .pan = 19, .cutoff = 4150 }, .{ .variant = 1, .a = 730, .s = 62, .mode = "LP", .sweep = 31 });
        p.lfo(0, .{ .rate = 8 });
        p.route("LFO 1", "A4", .morph, 29);
        p.route("Pressure", "A4", .level, 24);
        p.route("Mod wheel", "B2", .damping, -27);
        p.bus(.{ .energy = 28, .orbit = 46, .bloom = 44, .trail = 40, .send = 22 });
        p.node(2, 0, 33);
        p.node(2, 1, 29);
        p.echo("Parallel", .{ .time = 317, .mix = 17 }, .{ .time = 519, .mix = 23 });
    }
    // Vela Strings. A sympathetic string above the main pluck.
    {
        const p = &patches[1];
        p.main(.{ .env_a = 1, .env_d = 1180, .env_s = 26, .env_r = 1380, .velocity = 62, .volume = 76 });
        p.slot(4, .string, .{ .level = 75, .pan = -11, .tone = 65, .morph = 5, .detail = 9, .aux = 27, .feedback = 89, .damping = 35 }, .{ .a = 1, .d = 1700, .s = 40, .r = 1470, .spread = 39 });
        p.slot(5, .string, .{ .level = 21, .pan = 28, .tune = 12, .fine = -6, .tone = 48, .morph = 18, .detail = 32, .aux = 69, .feedback = 78, .damping = 47 }, .{ .a = 2, .d = 700, .s = 12, .r = 1100, .spread = 15 });
        p.route("Velocity", "All", .damping, -18);
        p.route("Mod wheel", "B1", .detail, 32);
        p.echo("A only", .{ .time = 145, .feedback = 19, .mix = 14 }, .{});
    }
    // Io Basalt. Centered bass with a downward filter sweep.
    {
        const p = &patches[2];
        p.main(.{ .voices = 1, .pitch = -12, .env_a = 2, .env_d = 270, .env_s = 68, .env_r = 111, .volume = 62, .velocity = 35 });
        p.slot(2, .va, .{ .level = 61, .tone = 38, .morph = 35, .detail = 12, .aux = 46, .cutoff = 475 }, .{ .variant = 1, .a = 1, .d = 235, .s = 34, .r = 130, .mode = "LP", .reso = 35, .sweep = 62 });
        p.slot(0, .fm, .{ .level = 22, .tone = 12, .morph = 12, .detail = 50, .aux = 9 }, .{ .a = 1, .d = 440, .s = 70, .r = 130 });
        p.route("Mod wheel", "A3", .filter, 52);
        p.route("Velocity", "A3", .detail, 24);
        p.filter(0, .{ .mode = "LP 24", .cutoff = 2400, .drive = 27, .reso = 21 });
    }
    // Altair Glass. One FM pair decays into a softer, darker sustain.
    {
        const p = &patches[3];
        p.main(.{ .env_a = 2, .env_d = 1850, .env_s = 29, .env_r = 1800, .velocity = 76, .volume = 68 });
        p.slot(0, .fm, .{ .level = 49, .tone = 34, .morph = 28, .detail = 50, .aux = 28, .pan = -15 }, .{ .variant = 3, .a = 1, .d = 2850, .s = 14, .r = 1900 });
        p.slot(1, .fm, .{ .level = 22, .tune = 12, .fine = 7, .tone = 57, .morph = 35, .detail = 63, .pan = 34, .cutoff = 6700 }, .{ .variant = 6, .mode = "LP", .a = 1, .d = 320, .s = 0, .r = 310 });
        p.route("Velocity", "A2", .level, 23);
        p.route("Pressure", "A1", .tone, 17);
        p.echo("Ping pong", .{ .sync = "1/8D", .mix = 20, .feedback = 31 }, .{ .sync = "1/4", .mix = 16, .feedback = 28 });
    }
    // Mira Helix. Two paths morph in opposite directions under the two CV inputs.
    {
        const p = &patches[4];
        p.main(.{ .env_a = 75, .env_s = 80, .env_r = 2300, .spread = 92, .volume = 65 });
        p.slot(1, .space, .{ .level = 40, .pan = -48, .fine = -5, .tone = 49, .morph = 33, .detail = 40, .aux = 34 }, .{ .variant = 1, .drift = 43 });
        p.slot(6, .space, .{ .level = 37, .pan = 48, .fine = 5, .tone = 44, .morph = 65, .detail = 29, .aux = 52 }, .{ .variant = 3, .drift = 34 });
        p.lfo(0, .{ .wave = "Triangle", .rate = 13 });
        p.lfo(1, .{ .wave = "Sine", .rate = 21 });
        p.route("LFO 1", "A2", .morph, 27);
        p.route("LFO 1", "B3", .morph, -27);
        p.route("LFO 2", "All", .detail, 16);
        p.route("CV X", "A2", .tone, 34);
        p.route("CV Y", "B3", .aux, 35);
        p.filter(0, .{ .mode = "Morph", .cutoff = 3100, .morph = 26, .mix = 70 });
        p.filter(1, .{ .mode = "Notch", .cutoff = 740, .reso = 40 });
        p.bus(.{ .routing = "Parallel", .blend = 39, .energy = 23, .orbit = 70, .drift = 31 });
    }
    // Titan Dunes. The two scanners travel at different rates.
    {
        const p = &patches[5];
        p.main(.{ .env_a = 180, .env_r = 3400, .env_mix = 21, .env_vel = -31, .volume = 68 });
        p.slot(7, .terrain, .{ .level = 52, .tone = 35, .morph = 51, .detail = 54, .aux = 30, .pan = 18, .cutoff = 3200 }, .{ .variant = 2, .mode = "LP", .sweep = 22, .reso = 33, .mix = 20, .vel = 22 });
        p.slot(2, .terrain, .{ .level = 26, .tune = -12, .tone = 25, .morph = 33, .detail = 59, .aux = 49, .pan = -26 }, .{ .variant = 4, .a = 120, .mix = 42 });
        p.lfo(0, .{ .wave = "Glide", .rate = 12 });
        p.lfo(1, .{ .wave = "Sine", .rate = 7 });
        p.route("LFO 1", "B4", .aux, 31);
        p.route("LFO 2", "A3", .detail, 27);
        p.route("Mod wheel", "All", .morph, 28);
        p.bus(.{ .energy = 31, .bloom = 45, .smear = 25 });
        p.node(0, 4, 22);
        p.node(4, 1, -39);
    }
    // Oort Veil. Slowly opened grain cloud with a wavetable foundation.
    {
        const p = &patches[6];
        p.main(.{ .env_a = 380, .env_r = 5200, .env2_a = 1300, .env_mix = 25, .env_key = 27, .volume = 68 });
        p.slot(6, .granular, .{ .level = 57, .tone = 59, .morph = 48, .detail = 49, .aux = 39, .pan = 13 }, .{ .variant = 1, .mix = 42, .vel = -36, .spread = 84, .drift = 35 });
        p.slot(3, .wavetable, .{ .level = 27, .tone = 29, .tune = -12, .morph = 35, .cutoff = 1100, .pan = -19 }, .{ .a = 80, .mode = "LP", .sweep = 22 });
        p.lfo(0, .{ .wave = "Glide", .rate = 28 });
        p.lfo(1, .{ .wave = "Triangle", .rate = 5 });
        p.route("LFO 1", "B3", .tone, 22);
        p.route("LFO 2", "B3", .pan, 42);
        p.route("Timbre", "B3", .aux, 33);
        p.echo("Series", .{ .time = 217, .feedback = 25, .mix = 18 }, .{ .time = 891, .feedback = 52, .mix = 25 });
        p.bus(.{ .energy = 24, .smear = 51, .spray = 39, .trail = 65, .send = 38 });
        p.node(5, 1, 36);
    }
    // Triton Reeds. Breath pressure opens a pair of coupled tubes.
    {
        const p = &patches[7];
        p.main(.{ .voices = 3, .env_a = 34, .env_r = 675, .press = 38, .volume = 63, .feedback = 14, .return_to = "Exciter" });
        p.slot(5, .modal, .{ .level = 58, .tone = 63, .feedback = 94, .damping = 45, .pan = -9 }, .{ .exciter = "Triangle", .drive = 14, .spread = 23, .wet = 81, .drift = 24 });
        p.slot(4, .modal, .{ .level = 27, .tone = 35, .feedback = 92, .damping = 46, .pan = 21, .cutoff = 3200 }, .{ .exciter = "Noise", .invert = "Negative", .drone = 36, .wet = 99, .a = 33, .mode = "Band", .reso = 18 });
        p.route("Pressure", "B1", .exciter, 29);
        p.route("Mod wheel", "B2", .damping, -31);
        p.route("Timbre", "B1", .filter, 27);
        p.filter(0, .{ .mode = "LP 12", .cutoff = 3250, .drive = 11 });
    }
    // Pulsar Steps. A five-step accent and seven-step sweep share a pulse.
    {
        const p = &patches[8];
        p.main(.{ .env_a = 6, .env_r = 520, .env_s = 93, .volume = 67 });
        p.slot(3, .wavetable, .{ .level = 43, .tone = 38, .morph = 28, .detail = 45, .cutoff = 1380 }, .{ .mode = "LP", .reso = 44, .variant = 2 });
        p.slot(2, .va, .{ .level = 26, .tone = 44, .morph = 28, .tune = -12, .cutoff = 880 }, .{ .mode = "LP", .reso = 33, .variant = 2 });
        p.steps(0, "1/16", &.{ 92, -65, 22, -57, 36 });
        p.steps(1, "1/16", &.{ -50, 33, -22, 64, -33, 12, -41 });
        p.route("Step 1", "All", .level, 31);
        p.route("Step 2", "A4", .filter, 59);
        p.route("Step 2", "A3", .morph, -38);
        p.echo("Ping pong", .{ .sync = "1/8D", .feedback = 35, .mix = 16, .gate = 24 }, .{ .sync = "1/8", .feedback = 26, .mix = 12 });
    }
    // Cygnus Arp. Converging string and FM attacks, followed by gated echoes.
    {
        const p = &patches[9];
        p.main(.{ .arp = "On", .env_a = 1, .env_d = 460, .env_s = 18, .env_r = 344, .volume = 71 });
        p.arp("STYLE", "Converge");
        p.arp("RATE", "1/16");
        p.arp("GATE", 59);
        p.arp("SWING", 14);
        p.slot(4, .string, .{ .level = 61, .morph = 16, .tone = 57, .damping = 35, .feedback = 60, .pan = -16 }, .{ .a = 1, .d = 320, .s = 18, .r = 425 });
        p.slot(0, .fm, .{ .level = 34, .tone = 27, .morph = 25, .detail = 50, .pan = 16 }, .{ .variant = 4, .a = 1, .d = 185, .s = 8, .r = 207 });
        p.lfo(0, .{ .wave = "Triangle", .sync = "2 bars" });
        p.route("LFO 1", "A1", .tone, 16);
        p.route("Mod wheel", "B1", .damping, -24);
        p.echo("Ping pong", .{ .sync = "1/8D", .feedback = 34, .mix = 22, .gate = 13 }, .{ .sync = "1/4T", .mix = 19, .feedback = 32, .gate = 22 });
    }
    // Orion Choir. Four parts crossfade with velocity and register.
    {
        const p = &patches[10];
        p.main(.{ .voices = 8, .env_a = 150, .env_r = 3350, .env_mix = 29, .env_vel = -22, .env_key = 11, .volume = 61 });
        p.slot(0, .fm, .{ .level = 16, .tone = 24, .morph = 12, .detail = 50, .pan = 9 }, .{ .variant = 2, .a = 14, .d = 550, .s = 21, .r = 1100 });
        p.slot(3, .wavetable, .{ .level = 25, .tone = 40, .morph = 57, .fine = 6, .pan = -38, .cutoff = 3120 }, .{ .variant = 16, .mode = "LP", .mix = 30, .key = 22 });
        p.slot(5, .modal, .{ .level = 35, .tone = 51, .feedback = 89, .damping = 36, .fine = -5, .pan = 37 }, .{ .exciter = "Sine", .mix = 32, .spread = 65, .vel = -15 });
        p.slot(7, .terrain, .{ .level = 19, .tune = -12, .tone = 39, .morph = 27, .cutoff = 1590 }, .{ .variant = 1, .mode = "LP", .mix = 14 });
        p.lfo(0, .{ .rate = 9 });
        p.lfo(1, .{ .rate = 13, .wave = "Triangle" });
        p.route("LFO 1", "A4", .tone, 17);
        p.route("LFO 2", "B4", .morph, 14);
        p.route("Mod wheel", "B2", .drift, 55);
        p.route("Pressure", "A4", .filter, 21);
        p.route("Key", "B4", .level, -12);
        p.echo("Parallel", .{ .time = 440, .feedback = 36, .mix = 17 }, .{ .time = 603, .feedback = 41, .mix = 21 });
        p.bus(.{ .energy = 30, .orbit = 28, .bloom = 56, .glimmer = 27, .send = 41, .trail = 40 });
        p.node(2, 3, -18);
        p.node(3, 4, 39);
        p.node(4, 0, 31);
        p.node(4, 1, 21);
    }
    // Lunar Receiver. Incoming sound drives resonators a fifth apart.
    // Quiet internal excitation gives players a pitch reference before patching.
    {
        const p = &patches[11];
        p.main(.{ .live = 62, .env_a = 9, .env_r = 1900, .volume = 57 });
        p.slot(5, .modal, .{ .level = 55, .tone = 60, .feedback = 96, .damping = 27, .pan = -28 }, .{ .exciter = "Noise", .drone = 10, .live = 76, .wet = 97, .drive = 11, .spread = 35, .noise = 0, .clock = 0 });
        p.slot(6, .modal, .{ .level = 40, .tone = 53, .tune = 7, .feedback = 92, .damping = 38, .pan = 31 }, .{ .exciter = "Impulse", .live = 73, .wet = 98, .drive = 9, .spread = 47, .noise = 0, .clock = 0 });
        p.route("Mod wheel", "All", .feedback, 13);
        p.route("Pressure", "All", .damping, -22);
        p.route("CV X", "B2", .wet, -55);
        p.route("CV Y", "B3", .drive, 30);
        p.filter(0, .{ .mode = "HP 12", .cutoff = 59 });
        p.filter(1, .{ .mode = "LP 12", .cutoff = 7800 });
    }
    break :blk patches;
};
