//! Compressor in the manner of the Distressor: eight gain curves, two
//! harmonic stages, a switchable detector and an optional feedback detector,
//! all around one gain cell. The constants are starting points taken from
//! public descriptions, not measurements of the hardware.
//!
//! Order: input gain, gain cell, distortion, (detector tap), audio high-pass,
//! output gain, level match, mix. No allocation; `process` works in place.
const std = @import("std");

pub const Ratio = enum(u3) { r1_1, r2_1, r3_1, r4_1, r6_1, r10_1_opto, r20_1, nuke };

const ratio_values = [_]f32{ 1.0, 2.0, 3.0, 4.0, 6.0, 10.0, 20.0, 100.0 };
const knee_db = [_]f32{ 0.0, 30.0, 20.0, 12.0, 8.0, 4.0, 0.5, 0.5 };
const threshold_db = [_]f32{ -18.0, -18.0, -18.0, -18.0, -18.0, -18.0, -18.0, -18.0 };

pub const DistMode = enum(u2) { off, dist2, dist3 };

pub const Params = struct {
    input_db: f32 = 0.0,
    output_db: f32 = 0.0,
    attack_ms: f32 = 10.0,
    release_ms: f32 = 200.0,
    ratio: Ratio = .r4_1,
    dist: DistMode = .off,
    dist_amount: f32 = 0.5,
    det_hp: bool = false,
    det_band: bool = false,
    link: bool = true,
    feedback: bool = false,
    audio_hp: bool = false,
    mix: f32 = 1.0,
    level_match: bool = false,
};

inline fn dbToLin(db: f32) f32 {
    return std.math.pow(f32, 10.0, db * 0.05);
}

inline fn linToDb(x: f32) f32 {
    return 20.0 * @log10(@max(x, 1.0e-9));
}

const OnePoleHP = struct {
    b0: f32 = 1.0,
    b1: f32 = -1.0,
    a1: f32 = 0.0,
    x1: f32 = 0.0,
    y1: f32 = 0.0,

    fn reset(self: *OnePoleHP) void {
        self.x1 = 0.0;
        self.y1 = 0.0;
    }

    fn process(self: *OnePoleHP, x: f32) f32 {
        const y = self.b0 * x + self.b1 * self.x1 - self.a1 * self.y1;
        self.x1 = x;
        self.y1 = y;
        return y;
    }

    fn set(self: *OnePoleHP, fs: f32, fc: f32) void {
        const wc = 2.0 * std.math.pi * fc;
        const k = wc / @tan(wc / (2.0 * fs));
        const a0 = k + wc;
        self.b0 = k / a0;
        self.b1 = -self.b0;
        self.a1 = (wc - k) / a0;
    }
};

const PeakingEq = struct {
    b0: f32 = 1.0,
    b1: f32 = 0.0,
    b2: f32 = 0.0,
    a1: f32 = 0.0,
    a2: f32 = 0.0,
    z1: f32 = 0.0,
    z2: f32 = 0.0,

    fn reset(self: *PeakingEq) void {
        self.z1 = 0.0;
        self.z2 = 0.0;
    }

    fn process(self: *PeakingEq, x: f32) f32 {
        const y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        return y;
    }

    fn setPeak(self: *PeakingEq, fs: f32, f: f32, q: f32, gain_db: f32) void {
        const amp = std.math.pow(f32, 10.0, gain_db / 40.0);
        const w0 = 2.0 * std.math.pi * f / fs;
        const c = @cos(w0);
        const al = @sin(w0) / (2.0 * q);
        const a0 = 1.0 + al / amp;
        self.b0 = (1.0 + al * amp) / a0;
        self.b1 = (-2.0 * c) / a0;
        self.b2 = (1.0 - al * amp) / a0;
        self.a1 = self.b1;
        self.a2 = (1.0 - al / amp) / a0;
    }
};

const DcBlocker = struct {
    x1: f32 = 0.0,
    y1: f32 = 0.0,
    r: f32 = 0.995,

    /// `r` follows the rate so the corner stays at `fc`.
    fn set(self: *DcBlocker, fs: f32, fc: f32) void {
        self.r = @exp(-2.0 * std.math.pi * fc / fs);
    }

    fn process(self: *DcBlocker, x: f32) f32 {
        const y = x - self.x1 + self.r * self.y1;
        self.x1 = x;
        self.y1 = y;
        return y;
    }
};

/// Held to the monotonic side of the parabola, so hard drive stays bounded
/// instead of squaring the signal.
fn dist2(x: f32, amount: f32) f32 {
    const lim = 0.45 / amount;
    const c = std.math.clamp(x, -lim, lim);
    return c + amount * c * c;
}

fn dist3(x: f32, amount: f32) f32 {
    if (amount < 1.0e-6) return x;
    const lim = 0.9 / @sqrt(3.0 * amount);
    const c = std.math.clamp(x, -lim, lim);
    return c - amount * c * c * c;
}

fn gainReductionDb(level_db: f32, ratio: f32, threshold: f32, knee: f32) f32 {
    const over = level_db - threshold;
    if (2.0 * over < -knee) return 0.0;

    var out: f32 = undefined;
    if (2.0 * @abs(over) <= knee) {
        const k = over + knee * 0.5;
        out = level_db + (1.0 / ratio - 1.0) * k * k / (2.0 * knee);
    } else {
        out = threshold + over / ratio;
    }
    return @max(0.0, level_db - out);
}

const Reduction = struct {
    gr: f32,
    /// d(gr) / d(detector level): what the loop multiplies by in feedback mode.
    slope: f32,
};

/// The same curve as `gainReductionDb`, read from the output side. A detector
/// behind the gain cell sees `o = level - gr`; feeding that to the feedforward
/// curve would give `2 - 1/ratio` whatever the label says.
fn feedbackReductionDb(out_db: f32, ratio: f32, threshold: f32, knee: f32) Reduction {
    const v = out_db - threshold + knee * 0.5;
    if (v <= 0.0) return .{ .gr = 0.0, .slope = 0.0 };
    // Output level, measured from the knee's foot, at the top of the knee.
    const top = knee * (1.0 + 1.0 / ratio) * 0.5;
    if (v >= top) {
        const o = out_db - threshold;
        return .{ .gr = @max(0.0, o * (ratio - 1.0)), .slope = ratio - 1.0 };
    }
    // Inside the knee: solve v = u - k u^2 for the input position u.
    const k = (1.0 - 1.0 / ratio) / (2.0 * knee);
    const u = (1.0 - @sqrt(@max(0.0, 1.0 - 4.0 * k * v))) / (2.0 * k);
    return .{ .gr = k * u * u, .slope = 2.0 * k * u / (1.0 - 2.0 * k * u) };
}

const ChannelState = struct {
    det_hp: OnePoleHP = .{},
    det_band: PeakingEq = .{},
    audio_hp: [3]OnePoleHP = .{ .{}, .{}, .{} },
    dc: DcBlocker = .{},
    y_prev: f32 = 0.0,

    fn reset(self: *ChannelState) void {
        self.det_hp.reset();
        self.det_band.reset();
        for (&self.audio_hp) |*h| h.reset();
        self.dc.x1 = 0.0;
        self.dc.y1 = 0.0;
        self.y_prev = 0.0;
    }
};

pub const State = struct {
    sample_rate: f32 = 48000.0,
    ch: [2]ChannelState = .{ .{}, .{} },
    gr_db: [2]f32 = .{ 0.0, 0.0 },
    cur_in: f32 = 1.0,
    cur_out: f32 = 1.0,
    cur_mix: f32 = 1.0,
    smooth_coef: f32 = 0.0,
    /// False until the first block after a reset, which takes its gains as
    /// given instead of ramping to them from unity.
    primed: bool = false,
    e_dry: f32 = 0.0,
    e_wet: f32 = 0.0,
    lm_gain: f32 = 1.0,
    lm_energy_k: f32 = 0.0,
    lm_gain_k: f32 = 0.0,

    pub fn prepare(self: *State, fs: f32) void {
        self.sample_rate = fs;
        self.smooth_coef = 1.0 - @exp(-1.0 / (0.010 * fs));
        self.lm_energy_k = 1.0 - @exp(-1.0 / (1.0 * fs));
        self.lm_gain_k = 1.0 - @exp(-1.0 / (2.0 * fs));

        for (&self.ch) |*c| {
            c.det_hp.set(fs, 100.0);
            c.det_band.setPeak(fs, 6000.0, 0.7, 9.0);
            // Three identical poles: place each so the cascade is -3 dB at 80 Hz.
            for (&c.audio_hp) |*h| h.set(fs, 80.0 * @sqrt(std.math.cbrt(@as(f32, 2.0)) - 1.0));
            c.dc.set(fs, 7.0);
            c.reset();
        }
        self.reset();
    }

    pub fn reset(self: *State) void {
        for (&self.ch) |*c| c.reset();
        self.gr_db = .{ 0.0, 0.0 };
        self.cur_in = 1.0;
        self.cur_out = 1.0;
        self.cur_mix = 1.0;
        self.e_dry = 0.0;
        self.e_wet = 0.0;
        self.lm_gain = 1.0;
        self.primed = false;
    }

    inline fn approach(self: *State, cur: f32, target: f32) f32 {
        const d = target - cur;
        if (@abs(d) < 1.0e-7) return target;
        return cur + d * self.smooth_coef;
    }

    /// Process in place. `r` may be null for mono.
    pub fn process(self: *State, params: Params, l: []f32, r: ?[]f32) void {
        const block = self.begin(params);
        self.render(block, l, r, null);
    }
    pub const Block = struct { params: Params, ratio: f32, knee: f32, thr: f32, a_atk: f32, a_rel: f32, target_in: f32, target_out: f32, target_mix: f32 };
    /// Calculate time constants once per control block, including split host buffers.
    pub fn begin(self: *State, params: Params) Block {
        const ri: usize = @backingInt(params.ratio);
        const ratio = ratio_values[ri];
        const knee = knee_db[ri];
        const thr = threshold_db[ri];

        var attack_ms = std.math.clamp(params.attack_ms, 0.05, 30.0);
        if (ri >= 1 and ri <= 3) attack_ms *= 0.5;
        var release_ms = std.math.clamp(params.release_ms, 50.0, 3500.0);
        if (params.ratio == .r10_1_opto) release_ms = @max(release_ms, 2000.0);

        const a_atk = @exp(-1.0 / (attack_ms * 0.001 * self.sample_rate));
        const a_rel = @exp(-1.0 / (release_ms * 0.001 * self.sample_rate));

        const target_in = dbToLin(params.input_db);
        const target_out = dbToLin(params.output_db);
        const target_mix = std.math.clamp(params.mix, 0.0, 1.0);

        if (!self.primed) {
            self.cur_in = target_in;
            self.cur_out = target_out;
            self.cur_mix = target_mix;
            self.primed = true;
        }

        return .{ .params = params, .ratio = ratio, .knee = knee, .thr = thr, .a_atk = a_atk, .a_rel = a_rel, .target_in = target_in, .target_out = target_out, .target_mix = target_mix };
    }
    /// An external stereo key uses feedforward gain law even in feedback mode.
    pub fn render(self: *State, block: Block, l: []f32, r: ?[]f32, key: ?[]const @Vector(2, f32)) void {
        const params = block.params;
        const feedback = params.feedback and key == null;
        const ratio = block.ratio;
        const knee = block.knee;
        const thr = block.thr;
        const a_atk = block.a_atk;
        const a_rel = block.a_rel;
        const target_in = block.target_in;
        const target_out = block.target_out;
        const target_mix = block.target_mix;
        const stereo = r != null;
        const right = r orelse l[0..0];
        const chans: usize = if (stereo) 2 else 1;

        for (l, 0..) |*ls, i| {
            self.cur_in = self.approach(self.cur_in, target_in);
            self.cur_out = self.approach(self.cur_out, target_out);
            self.cur_mix = self.approach(self.cur_mix, target_mix);

            const dry: [2]f32 = .{ ls.*, if (stereo) right[i] else 0.0 };
            var x: [2]f32 = .{ 0.0, 0.0 };
            for (0..chans) |c| x[c] = dry[c] * self.cur_in;

            var lv: [2]f32 = .{ -120.0, -120.0 };
            for (0..chans) |c| {
                var d = if (key) |side| @as([2]f32, side[i])[c] * self.cur_in else if (feedback) self.ch[c].y_prev else x[c];
                if (params.det_hp) d = self.ch[c].det_hp.process(d);
                if (params.det_band) d = self.ch[c].det_band.process(d);
                lv[c] = linToDb(@abs(d));
            }
            if (!stereo) lv[1] = lv[0];

            if (params.link and stereo) lv = @splat(@max(lv[0], lv[1]));
            var target: [2]Reduction = @splat(.{ .gr = 0.0, .slope = 0.0 });
            if (ratio > 1.0) {
                for (0..chans) |c| {
                    target[c] = if (feedback)
                        feedbackReductionDb(lv[c], ratio, thr, knee)
                    else
                        .{ .gr = gainReductionDb(lv[c], ratio, thr, knee), .slope = 0.0 };
                }
            }

            for (0..chans) |c| {
                const cur = self.gr_db[c];
                const tgt = target[c].gr;
                var step = if (tgt > cur) 1.0 - a_atk else 1.0 - a_rel;
                // Nuke: up to five times faster while deep, slowing on the way back.
                if (params.ratio == .nuke and tgt < cur) {
                    step *= 1.0 + 4.0 * @min(cur / 20.0, 1.0);
                }
                // In feedback the loop itself multiplies the step by 1 + slope.
                // Dividing it out keeps the loop stable at high ratios and keeps
                // the attack and release settings meaning what they say.
                step /= 1.0 + target[c].slope;
                self.gr_db[c] = cur + (tgt - cur) * @min(step, 1.0);
            }

            var y: [2]f32 = .{ 0.0, 0.0 };
            for (0..chans) |c| {
                var s = x[c] * dbToLin(-self.gr_db[c]);
                if (params.dist != .off) {
                    const amt = 0.05 + 0.15 * params.dist_amount;
                    if (params.dist == .dist2) {
                        s = dist2(s, amt);
                        s = self.ch[c].dc.process(s);
                    } else {
                        s = dist3(s, amt);
                    }
                }
                self.ch[c].y_prev = s;
                if (params.audio_hp) {
                    for (&self.ch[c].audio_hp) |*h| s = h.process(s);
                }
                y[c] = s * self.cur_out;
            }

            if (params.level_match) {
                var ed: f32 = 0.0;
                var ew: f32 = 0.0;
                for (0..chans) |c| {
                    ed += dry[c] * dry[c];
                    ew += y[c] * y[c];
                }
                ed /= @as(f32, @floatFromInt(chans));
                ew /= @as(f32, @floatFromInt(chans));
                self.e_dry += (ed - self.e_dry) * self.lm_energy_k;
                self.e_wet += (ew - self.e_wet) * self.lm_energy_k;
                if (self.e_dry > 1.0e-9 and self.e_wet > 1.0e-9) {
                    const t = std.math.clamp(@sqrt(self.e_dry / self.e_wet), 0.0625, 16.0);
                    self.lm_gain += (t - self.lm_gain) * self.lm_gain_k;
                }
                for (0..chans) |c| y[c] *= self.lm_gain;
            }

            const mix = self.cur_mix;
            ls.* = dry[0] * (1.0 - mix) + y[0] * mix;
            if (stereo) right[i] = dry[1] * (1.0 - mix) + y[1] * mix;
        }
    }
};

const testing = std.testing;
const test_rate = 48000.0;

/// A square wave has a constant level, so the static curve can be read exactly.
fn settledDb(params: Params, in_db: f32) f32 {
    var s: State = .{};
    s.prepare(test_rate);
    const a = dbToLin(in_db);
    var out: f32 = 0;
    for (0..96000) |i| {
        var b = [1]f32{if ((i / 24) % 2 == 0) a else -a};
        s.process(params, &b, null);
        out = @abs(b[0]);
    }
    return linToDb(out);
}

test "both detector positions give the labelled ratio" {
    for (std.enums.values(Ratio)) |ratio| {
        for ([_]bool{ false, true }) |feedback| {
            const p: Params = .{ .ratio = ratio, .feedback = feedback, .attack_ms = 1 };
            const got = 6.0 / (settledDb(p, 18) - settledDb(p, 12));
            const want = ratio_values[@backingInt(ratio)];
            try testing.expectApproxEqRel(want, got, 0.02);
        }
    }
}

test "feedback curve is the feedforward curve read from the output" {
    for (ratio_values[1..], knee_db[1..]) |ratio, knee| {
        var in_db: f32 = -40;
        while (in_db < 6) : (in_db += 0.25) {
            const gr = gainReductionDb(in_db, ratio, -18, knee);
            const back = feedbackReductionDb(in_db - gr, ratio, -18, knee);
            try testing.expectApproxEqAbs(gr, back.gr, 2e-2);
        }
    }
}

test "feedback at the fastest attack approaches the target without overshoot" {
    var s: State = .{};
    s.prepare(test_rate);
    const p: Params = .{ .ratio = .nuke, .feedback = true, .attack_ms = 0.05 };
    var highest: f32 = 0;
    for (0..4800) |_| {
        var b = [1]f32{1};
        s.process(p, &b, null);
        highest = @max(highest, s.gr_db[0]);
    }
    // 18 dB over at 100:1.
    try testing.expectApproxEqAbs(@as(f32, 17.82), s.gr_db[0], 0.05);
    try testing.expect(highest < 17.9);
}

test "nuke release starts faster than the others and still takes its time" {
    var left: [2]f32 = undefined;
    for ([_]Ratio{ .r20_1, .nuke }, &left) |ratio, *remaining| {
        var s: State = .{};
        s.prepare(test_rate);
        const p: Params = .{ .ratio = ratio, .attack_ms = 0.1, .release_ms = 500 };
        for (0..4800) |_| {
            var b = [1]f32{1};
            s.process(p, &b, null);
        }
        const start = s.gr_db[0];
        for (0..4800) |_| {
            var b = [1]f32{0};
            s.process(p, &b, null);
        }
        remaining.* = s.gr_db[0] / start;
    }
    // After 100 ms of a 500 ms release: e^-0.2 for the others. Nuke integrates
    // x' = -x (1 + x / 5) / tau from its starting depth of 17.82 dB.
    try testing.expectApproxEqAbs(@as(f32, 0.819), left[0], 0.01);
    try testing.expectApproxEqAbs(@as(f32, 0.498), left[1], 0.01);
}

fn sinePeak(params: Params, hz: f64, amplitude: f32) f32 {
    var s: State = .{};
    s.prepare(test_rate);
    var peak: f32 = 0;
    for (0..48000) |i| {
        const phase = 2.0 * std.math.pi * hz * @as(f64, @floatFromInt(i)) / test_rate;
        var b = [1]f32{amplitude * @as(f32, @floatCast(@sin(phase)))};
        s.process(params, &b, null);
        if (i > 24000) peak = @max(peak, @abs(b[0]));
    }
    return peak;
}

test "audio high-pass is 3 dB down at 80 Hz" {
    const peak = sinePeak(.{ .ratio = .r1_1, .audio_hp = true }, 80, 0.1);
    try testing.expectApproxEqAbs(@as(f32, -3.0), linToDb(peak / 0.1), 0.15);
}

test "hard drive stays bounded in both distortion modes" {
    for ([_]DistMode{ .dist2, .dist3 }) |mode| {
        const peak = sinePeak(.{ .ratio = .r1_1, .dist = mode, .dist_amount = 1, .input_db = 24 }, 100, 1);
        try testing.expect(peak < 4);
    }
}

test "the first sample after a reset already has the requested gains" {
    var s: State = .{};
    s.prepare(test_rate);
    var b = [1]f32{0.5};
    s.process(.{ .ratio = .r1_1, .output_db = -6 }, &b, null);
    try testing.expectApproxEqAbs(0.5 * dbToLin(-6), b[0], 1e-6);
}

test "in place output does not depend on the block size, and zero mix is dry" {
    var input: [2][512]f32 = undefined;
    for (&input, 0..) |*channel, c| {
        for (channel, 0..) |*v, i| v.* = @sin(@as(f32, @floatFromInt(i * (c + 1))) * 0.07) * 0.8;
    }
    const p: Params = .{ .ratio = .r6_1, .dist = .dist2, .det_hp = true, .det_band = true, .feedback = true, .audio_hp = true, .level_match = true };
    var whole = input;
    var split = input;
    var a: State = .{};
    var b: State = .{};
    a.prepare(test_rate);
    b.prepare(test_rate);
    a.process(p, &whole[0], &whole[1]);
    var at: usize = 0;
    while (at < 512) : (at += 37) {
        const end = @min(at + 37, 512);
        b.process(p, split[0][at..end], split[1][at..end]);
    }
    try testing.expectEqualSlices(f32, &whole[0], &split[0]);
    try testing.expectEqualSlices(f32, &whole[1], &split[1]);

    var dry = input[0];
    var quiet: State = .{};
    quiet.prepare(test_rate);
    quiet.process(.{ .mix = 0 }, &dry, null);
    try testing.expectEqualSlices(f32, &input[0], &dry);
}
