//! Jet Stream: dual-engine modular vintage flanger monster.
//! Runs two independent component-modelled flanger engines (A and B) across
//! five classic architectures (Thru-Zero Studio Tape, A/DA 1024 BBD, EHX
//! Electric Mistress, MXR M-117, and Roland SBF-325 / Eventide Instant Flanger)
//! with Series, Parallel, Split Stereo, and Cross-Feedback modular routings,
//! 4-point cubic Hermite interpolation, bipolar odd/even regeneration,
//! dynamic envelope-follower sweep, four LFO shapes, and analog color stages.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const JetStream = @This();
const tau: f32 = std.math.tau;

pub const Model = enum {
    tape_tz,
    ada_1024,
    mistress,
    mxr_117,
    sbf_325,
    pub const names = [_][]const u8{ "Tape TZ", "A/DA 1024", "Mistress", "MXR 117", "SBF-325" };
};

pub const Routing = enum {
    series,
    parallel,
    split,
    cross_fb,
    pub const names = [_][]const u8{ "Series", "Parallel", "Split L/R", "Cross FB" };
};

pub const Shape = enum {
    triangle,
    sine,
    log_sweep,
    random,
    pub const names = [_][]const u8{ "Triangle", "Sine", "Log", "Random" };
};

pub const Color = enum {
    clean,
    jfet,
    class_a_1073,
    triode,
    germanium,
    pub const names = [_][]const u8{ "Clean", "JFET A/DA", "1073 Class-A", "Triode", "Germanium" };
};

/// 4096 samples per channel (> 85 ms @ 48 kHz, > 21 ms @ 192 kHz).
const line_cap = 4096;
const line_mask = line_cap - 1;
/// Reference delay offset for true Thru-Zero tape flanging (~2.66 ms @ 48 kHz).
const tz_ref_ms: f32 = 2.66;

pub const info = Info{
    .name = "Jet Stream",
    .what = "Dual vintage flanger",
    .words = "flanger dual vintage tape thru zero through zero bbd ada electric mistress mxr m117 roland sbf-325 eventide instant jet comb chorus",
    .cv = "Manual",
    .mix = 50,
    .params = &.{
        d.choice("MODEL A", &Model.names, 0),
        d.choice("MODEL B", &Model.names, 1),
        d.choice("ROUTING", &Routing.names, 0),
        d.choice("LFO SHAPE", &Shape.names, 0),
        .{ .name = "RATE A", .min = 5, .max = 1200, .initial = 32, .log = true, .digits = 2 },
        d.knob("DEPTH A", 65),
        d.knob("MANUAL A", 35),
        d.range("REGEN A", -98, 98, 55),
        .{ .name = "RATE B", .min = 5, .max = 1200, .initial = 48, .log = true, .digits = 2 },
        d.knob("DEPTH B", 55),
        d.knob("MANUAL B", 45),
        d.range("REGEN B", -98, 98, -45),
        d.range("PHASE B", 0, 360, 180),
        d.range("CROSS FB", -90, 90, 20),
        d.range("ENV MOD", -100, 100, 15),
        d.choice("COLOR", &Color.names, 1),
    },
};

const Engine = struct {
    buf_l: []f32,
    buf_r: []f32,
    ref_l: []f32,
    ref_r: []f32,
    head: usize = 0,
    fb_l: f32 = 0,
    fb_r: f32 = 0,
    lp_l: f32 = 0,
    lp_r: f32 = 0,
    lfo_phase: f32 = 0,
    rand_prev: f32 = 0,
    rand_next: f32 = 0,
    seed: u32 = 0x91a5c3d7,
    smooth_del: f32 = 128,

    fn init(alloc: std.mem.Allocator, seed: u32) !Engine {
        const buf_l = try alloc.alloc(f32, line_cap);
        errdefer alloc.free(buf_l);
        const buf_r = try alloc.alloc(f32, line_cap);
        errdefer alloc.free(buf_r);
        const ref_l = try alloc.alloc(f32, line_cap);
        errdefer alloc.free(ref_l);
        const ref_r = try alloc.alloc(f32, line_cap);
        errdefer alloc.free(ref_r);
        @memset(buf_l, 0);
        @memset(buf_r, 0);
        @memset(ref_l, 0);
        @memset(ref_r, 0);
        return .{ .buf_l = buf_l, .buf_r = buf_r, .ref_l = ref_l, .ref_r = ref_r, .seed = seed };
    }

    fn deinit(e: *Engine, alloc: std.mem.Allocator) void {
        alloc.free(e.buf_l);
        alloc.free(e.buf_r);
        alloc.free(e.ref_l);
        alloc.free(e.ref_r);
    }

    inline fn nextRand(e: *Engine) f32 {
        e.seed = e.seed *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(e.seed >> 8)) * (2.0 / 16777216.0) - 1.0;
    }

    inline fn readCubic(buf: []const f32, head: usize, delay: f32) f32 {
        const clamped = std.math.clamp(delay, 2.0, @as(f32, line_cap - 4));
        const floored = @floor(clamped);
        const d_int: usize = @intFromFloat(floored);
        const mu = clamped - floored;

        const idx0 = (head + line_cap - d_int) & line_mask;
        const xm1 = buf[(idx0 + 1) & line_mask];
        const x0 = buf[idx0];
        const x1 = buf[(idx0 + line_cap - 1) & line_mask];
        const x2 = buf[(idx0 + line_cap - 2) & line_mask];

        const c0 = x0;
        const c1 = 0.5 * (x1 - xm1);
        const c2 = xm1 - 2.5 * x0 + 2.0 * x1 - 0.5 * x2;
        const c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1);
        return c0 + mu * (c1 + mu * (c2 + mu * c3));
    }

    fn lfo(e: *Engine, inc: f32, phase_off: f32, shape: Shape) f32 {
        e.lfo_phase += inc;
        if (e.lfo_phase >= 1.0) {
            e.lfo_phase -= 1.0;
            e.rand_prev = e.rand_next;
            e.rand_next = e.nextRand();
        }
        const p = e.lfo_phase + phase_off - @floor(e.lfo_phase + phase_off);
        return switch (shape) {
            .triangle => 1.0 - 4.0 * @abs(p - 0.5),
            .sine => @sin(tau * p),
            .log_sweep => blk: {
                // Perceptually linear octave sweep (exponential delay modulation).
                const tri = 1.0 - 2.0 * @abs(p - 0.5); // [0..1]
                break :blk (@exp2(tri * 2.0) - 1.0) / 3.0 * 2.0 - 1.0;
            },
            .random => blk: {
                const s = p * p * (3.0 - 2.0 * p);
                break :blk e.rand_prev + (e.rand_next - e.rand_prev) * s;
            },
        };
    }

    fn tick(
        e: *Engine,
        in: Pair,
        cross_in: Pair,
        model: Model,
        shape: Shape,
        rate_hz: f32,
        depth: f32,
        manual: f32,
        regen: f32,
        phase_off: f32,
        env_mod: f32,
        cv: f32,
        fs: f32,
    ) Pair {
        const mod = e.lfo(rate_hz / fs, phase_off, shape);
        const mod_r = e.lfo(0, phase_off + 0.25, shape); // quadrature right offset for stereo rack models
        const tz_ref = tz_ref_ms * 0.001 * fs;

        // Model-specific delay ranges, BBD lowpass darkening, and stereo behavior.
        const min_ms: f32 = switch (model) {
            .tape_tz => 0.2,
            .ada_1024 => 0.4,
            .mistress => 0.6,
            .mxr_117 => 0.7,
            .sbf_325 => 0.5,
        };
        const max_ms: f32 = switch (model) {
            .tape_tz => tz_ref_ms * 2.0,
            .ada_1024 => 11.5,
            .mistress => 8.5,
            .mxr_117 => 10.5,
            .sbf_325 => 14.0,
        };

        const center = std.math.clamp(manual + env_mod * 0.45 + cv * 0.35, 0.0, 1.0);
        const sweep_l = std.math.clamp(center + mod * depth * 0.5, 0.0, 1.0);
        const sweep_r = if (model == .sbf_325)
            std.math.clamp(center + mod_r * depth * 0.5, 0.0, 1.0)
        else
            sweep_l;

        // Exponential delay curve mimics real BBD clock VCO & tape varispeed feel.
        const del_l_ms = min_ms * std.math.pow(f32, max_ms / min_ms, sweep_l);
        const del_r_ms = min_ms * std.math.pow(f32, max_ms / min_ms, sweep_r);
        const target_l = del_l_ms * 0.001 * fs;
        const target_r = del_r_ms * 0.001 * fs;
        // Tape TZ has slight mechanical reel inertia; BBD tracks immediately.
        const glide: f32 = if (model == .tape_tz) d.reach(12.0, fs) else d.reach(1.5, fs);
        e.smooth_del += (target_l - e.smooth_del) * glide;
        const d_l = e.smooth_del;
        const d_r = if (model == .sbf_325) target_r else e.smooth_del;

        // Reference delay line (used for Thru-Zero tape flanging).
        e.ref_l[e.head] = in[0];
        e.ref_r[e.head] = in[1];

        const tap_l = readCubic(e.buf_l, e.head, d_l);
        const tap_r = readCubic(e.buf_r, e.head, d_r);

        // Model-specific clock-coupled BBD / tape lowpass damping inside feedback loop.
        const cut_hz: f32 = switch (model) {
            .tape_tz => 11500.0,
            .ada_1024 => 7200.0 * std.math.clamp(3.0 / @max(0.8, del_l_ms), 0.45, 1.15),
            .mistress => 5400.0 * std.math.clamp(3.0 / @max(0.8, del_l_ms), 0.40, 1.05),
            .mxr_117 => 6400.0 * std.math.clamp(3.0 / @max(0.8, del_l_ms), 0.42, 1.10),
            .sbf_325 => 13500.0,
        };
        const lp_c = std.math.clamp(1.0 - @exp(-tau * @min(0.45 * fs, cut_hz) / fs), 0.05, 0.99);
        e.lp_l += lp_c * (tap_l - e.lp_l);
        e.lp_r += lp_c * (tap_r - e.lp_r);

        // Write input + bipolar regeneration + inter-engine cross-feedback into delay line.
        const wl = softSat(in[0] + e.lp_l * regen + cross_in[0]);
        const wr = softSat(in[1] + e.lp_r * regen + cross_in[1]);
        e.buf_l[e.head] = wl;
        e.buf_r[e.head] = wr;

        var out: Pair = undefined;
        if (model == .tape_tz) {
            // True Thru-Zero: sum reference tape reel against variable reel (inverted on negative regen).
            const ref_l = readCubic(e.ref_l, e.head, tz_ref);
            const ref_r = readCubic(e.ref_r, e.head, tz_ref);
            const sign: f32 = if (regen < 0) -1.0 else 1.0;
            out = .{ (ref_l + e.lp_l * sign) * 0.65, (ref_r + e.lp_r * sign) * 0.65 };
        } else if (model == .sbf_325) {
            // Roland SBF-325 wide stereo: opposite-polarity wet on right channel.
            out = .{ (in[0] + e.lp_l) * 0.68, (in[1] - e.lp_r) * 0.68 };
        } else {
            out = .{ (in[0] + e.lp_l) * 0.68, (in[1] + e.lp_r) * 0.68 };
        }

        e.fb_l = e.lp_l;
        e.fb_r = e.lp_r;
        e.head = (e.head + 1) & line_mask;
        return out;
    }
};

inline fn softSat(x: f32) f32 {
    const u = std.math.clamp(x, -3.0, 3.0);
    return u * (27.0 + u * u) / (27.0 + 9.0 * u * u);
}

eng_a: Engine,
eng_b: Engine,
rate: f32,
model_a: Model = .tape_tz,
model_b: Model = .ada_1024,
routing: Routing = .series,
shape: Shape = .triangle,
rate_a: f32 = 0.32,
depth_a: f32 = 0.65,
manual_a: f32 = 0.35,
regen_a: f32 = 0.55,
rate_b: f32 = 0.48,
depth_b: f32 = 0.55,
manual_b: f32 = 0.45,
regen_b: f32 = -0.45,
phase_b: f32 = 0.5,
cross_fb: f32 = 0.2,
env_amt: f32 = 0.15,
env: f32 = 0,
env_att: f32 = 0.01,
env_rel: f32 = 0.001,
curves: *const [studio.Circuit.count]studio.Curve,
stage: studio.Stage,
active_color: Color = .clean,
dc: Pair = both(0),

pub fn init(alloc: std.mem.Allocator, rate: f32) !JetStream {
    const curves = studio.curves();
    var eng_a = try Engine.init(alloc, 0x91a5c3d7);
    errdefer eng_a.deinit(alloc);
    const eng_b = try Engine.init(alloc, 0x4e7b21f3);
    return .{
        .eng_a = eng_a,
        .eng_b = eng_b,
        .rate = rate,
        .curves = curves,
        .stage = .{ .curve = &curves[0] },
    };
}

pub fn deinit(s: *JetStream, alloc: std.mem.Allocator) void {
    s.eng_a.deinit(alloc);
    s.eng_b.deinit(alloc);
}

fn configureColor(s: *JetStream, color: Color) void {
    if (color == s.active_color) return;
    s.active_color = color;
    const circuit: ?studio.Circuit = switch (color) {
        .clean => null,
        .jfet => .jfet,
        .class_a_1073 => .class_a_1073,
        .triode => .triode,
        .germanium => .germanium,
    };
    if (circuit) |k| {
        s.stage = .{ .curve = &s.curves[@backingInt(k)] };
        s.stage.set(k, 0, s.rate);
    }
}

pub fn begin(s: *JetStream, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.model_a = @fromBackingInt(@intCast(p.pick("MODEL A")));
    s.model_b = @fromBackingInt(@intCast(p.pick("MODEL B")));
    s.routing = @fromBackingInt(@intCast(p.pick("ROUTING")));
    s.shape = @fromBackingInt(@intCast(p.pick("LFO SHAPE")));
    s.rate_a = p.get("RATE A") * 0.01;
    s.depth_a = p.part("DEPTH A");
    s.manual_a = p.part("MANUAL A");
    s.regen_a = p.part("REGEN A");
    s.rate_b = p.get("RATE B") * 0.01;
    s.depth_b = p.part("DEPTH B");
    s.manual_b = p.part("MANUAL B");
    s.regen_b = p.part("REGEN B");
    s.phase_b = p.get("PHASE B") / 360.0;
    s.cross_fb = p.part("CROSS FB");
    s.env_amt = p.part("ENV MOD");
    s.env_att = d.reach(8.0, c.rate);
    s.env_rel = d.reach(140.0, c.rate);
    s.configureColor(@fromBackingInt(@intCast(p.pick("COLOR"))));
}

pub fn tick(s: *JetStream, in: Pair, _: Pair, cv: f32) Pair {
    // Dynamic envelope follower (Eventide Instant Flanger style).
    const level = 0.5 * (@abs(in[0]) + @abs(in[1]));
    s.env += (if (level > s.env) s.env_att else s.env_rel) * (level - s.env);
    const env_mod = s.env * s.env_amt;

    // Input analog color stage.
    const colored = if (s.active_color == .clean) in else s.stage.tick(in * both(1.5)) * both(1.0 / 1.5);

    const x_a = if (s.routing == .cross_fb) Pair{ s.eng_b.fb_l, s.eng_b.fb_r } * both(s.cross_fb * 0.5) else both(0);
    const x_b = if (s.routing == .cross_fb) Pair{ s.eng_a.fb_l, s.eng_a.fb_r } * both(s.cross_fb * 0.5) else both(0);

    var out: Pair = undefined;
    switch (s.routing) {
        .series => {
            const a = s.eng_a.tick(colored, both(0), s.model_a, s.shape, s.rate_a, s.depth_a, s.manual_a, s.regen_a, 0, env_mod, cv, s.rate);
            out = s.eng_b.tick(a, both(0), s.model_b, s.shape, s.rate_b, s.depth_b, s.manual_b, s.regen_b, s.phase_b, env_mod, cv, s.rate);
        },
        .parallel, .cross_fb => {
            const a = s.eng_a.tick(colored, x_a, s.model_a, s.shape, s.rate_a, s.depth_a, s.manual_a, s.regen_a, 0, env_mod, cv, s.rate);
            const b = s.eng_b.tick(colored, x_b, s.model_b, s.shape, s.rate_b, s.depth_b, s.manual_b, s.regen_b, s.phase_b, env_mod, cv, s.rate);
            out = (a + b) * both(0.55);
        },
        .split => {
            const a = s.eng_a.tick(.{ colored[0], colored[0] }, both(0), s.model_a, s.shape, s.rate_a, s.depth_a, s.manual_a, s.regen_a, 0, env_mod, cv, s.rate);
            const b = s.eng_b.tick(.{ colored[1], colored[1] }, both(0), s.model_b, s.shape, s.rate_b, s.depth_b, s.manual_b, s.regen_b, s.phase_b, env_mod, cv, s.rate);
            out = .{ a[0], b[1] };
        },
    }

    s.dc += (out - s.dc) * both(d.corner(8, s.rate));
    return out - s.dc;
}

const testing = std.testing;
test "Jet Stream runs all five vintage flanger models, routings, LFO shapes and colors cleanly" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };

    // Test every routing mode across model pairs with high bipolar regeneration & cross-feedback.
    for (0..Routing.names.len) |r_idx| {
        for (0..Model.names.len) |m_idx| {
            var s = try JetStream.init(alloc, rate);
            defer s.deinit(alloc);
            var vals: [info.params.len]f32 = undefined;
            for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
            vals[0] = @floatFromInt(m_idx);
            vals[1] = @floatFromInt((m_idx + 1) % Model.names.len);
            vals[2] = @floatFromInt(r_idx);
            vals[3] = @floatFromInt(m_idx % Shape.names.len);
            vals[7] = 92; // +92% regen A
            vals[11] = -92; // -92% regen B
            vals[13] = 75; // +75% cross-FB
            vals[15] = @floatFromInt(m_idx % Color.names.len);
            s.begin(.{ .v = &vals }, &clock);

            var peak: f32 = 0;
            for (0..4000) |i| {
                const x = @sin(tau * 220.0 * @as(f32, @floatFromInt(i)) / rate) * 0.5;
                const y = s.tick(both(x), both(0), 0);
                try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
                try testing.expect(@abs(y[0]) < 4.0 and @abs(y[1]) < 4.0);
                peak = @max(peak, @abs(y[0]), @abs(y[1]));
            }
            try testing.expect(peak > 0.05);
        }
    }
}
