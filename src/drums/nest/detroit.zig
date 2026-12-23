//! Six drums that share a power grid.
const math = @import("math.zig");
const parts = @import("parts.zig");
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const limitInt = math.limitInt;
const fl = math.fl;
const int = math.int;
const tanh = math.tanh;
const sin = math.sin;
const exp = math.exp;
const AnalogEnvelope = parts.AnalogEnvelope;
const OnePoleLPF = parts.OnePoleLPF;
const OnePoleHPF = parts.OnePoleHPF;
const SimpleBandpass = parts.SimpleBandpass;

pub const DetroitPowerGridModel = struct {
    sample_rate: f64 = 44100,
    voltage_scale: f32 = 1,
    grid_heat: f32 = 0,
    current_draw: f32 = 0,
    load: f32 = 0.55,
    sag_coeff: f32 = 0.995,
    recover_coeff: f32 = 0.9995,
    heat_coeff: f32 = 0.999,

    pub fn prepare(self: *DetroitPowerGridModel, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.sag_coeff = self.coeffFromMs(5);
        self.recover_coeff = self.coeffFromMs(180);
        self.heat_coeff = self.coeffFromMs(180);
        self.reset();
    }

    pub fn reset(self: *DetroitPowerGridModel) void {
        self.voltage_scale = 1;
        self.grid_heat = 0;
        self.current_draw = 0;
    }

    pub fn setLoad(self: *DetroitPowerGridModel, amount: f32) void {
        self.load = limit(0, 1, amount);
    }

    pub fn addCurrentDraw(self: *DetroitPowerGridModel, current: f32) void {
        self.current_draw += limit(0, 2, current);
    }

    pub fn update(self: *DetroitPowerGridModel) void {
        const target = limit(0.68, 1.06, 1 - self.current_draw * (0.12 + self.load * 0.24));
        const coeff = if (target < self.voltage_scale) self.sag_coeff else self.recover_coeff;
        self.voltage_scale = target + coeff * (self.voltage_scale - target);
        const heat_target = limit(0, 1, self.current_draw * (0.2 + self.load * 0.5));
        self.grid_heat = heat_target + self.heat_coeff * (self.grid_heat - heat_target);
        self.current_draw = 0;
    }

    pub fn getVoltageScale(self: *const DetroitPowerGridModel) f32 {
        return self.voltage_scale;
    }

    pub fn getHeat(self: *const DetroitPowerGridModel) f32 {
        return self.grid_heat;
    }

    pub fn coeffFromMs(self: *const DetroitPowerGridModel, ms: f32) f32 {
        return exp(-1 / @as(f32, @floatCast(self.sample_rate * @as(f64, ms) * 0.001)));
    }
};

pub const DetroitMode = enum(i32) { kick, snare, hat, clap, tom, ride };

pub const DetroitKitVoice = struct {
    sample_rate: f64 = 44100,
    mode: DetroitMode = .kick,
    amp_env: AnalogEnvelope = .{},
    pitch_env: AnalogEnvelope = .{},
    noise_env: AnalogEnvelope = .{},
    click_env: AnalogEnvelope = .{},
    arc_env: AnalogEnvelope = .{},
    tone: OnePoleLPF = .{},
    highpass: OnePoleHPF = .{},
    bandpass: SimpleBandpass = .{},
    random: Random = .{ .seed = 1 },
    metal_phase: [6]f32 = @splat(0),
    clap_reflection_buffer: [4096]f32 = @splat(0),
    phase: f32 = 0,
    sub_phase: f32 = 0,
    transformer_flux: f32 = 0,
    arc_state: f32 = 0,
    relay_state: f32 = 0,
    clap_counter: i32 = 0,
    clap_reflection_index: usize = 0,
    current_velocity: f32 = 1,
    grid_voltage: f32 = 1,
    grid_heat: f32 = 0,
    base_freq: f32 = 55,
    pitch_sweep_hz: f32 = 160,
    decay_ms: f32 = 420,
    pitch_decay_ms: f32 = 48,
    noise_decay_ms: f32 = 180,
    arc_decay_ms: f32 = 22,
    body: f32 = 0.9,
    noise: f32 = 0.35,
    arc_amount: f32 = 0.25,
    cymbal_motion: f32 = 0,
    transformer_drive: f32 = 0.45,
    grid_coupling: f32 = 0.45,
    hard_limit: f32 = 0.85,
    tone_amount: f32 = 0.7,
    output_gain: f32 = 0.85,

    pub fn prepare(self: *DetroitKitVoice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.amp_env.prepare(self.sample_rate);
        self.pitch_env.prepare(self.sample_rate);
        self.noise_env.prepare(self.sample_rate);
        self.click_env.prepare(self.sample_rate);
        self.arc_env.prepare(self.sample_rate);
        self.tone.prepare(self.sample_rate);
        self.highpass.prepare(self.sample_rate);
        self.bandpass.prepare(self.sample_rate);
        self.setDecayMs(self.decay_ms);
        self.setPitchDecayMs(self.pitch_decay_ms);
        self.setNoiseDecayMs(self.noise_decay_ms);
        self.click_env.setDecayMs(1.8);
        self.arc_env.setDecayMs(self.arc_decay_ms);
        self.setTone(self.tone_amount);
        self.reset();
    }

    pub fn reset(self: *DetroitKitVoice) void {
        self.amp_env.reset();
        self.pitch_env.reset();
        self.noise_env.reset();
        self.click_env.reset();
        self.arc_env.reset();
        self.tone.reset();
        self.highpass.reset();
        self.bandpass.reset();
        self.transformer_flux = 0;
        self.arc_state = 0;
        self.relay_state = 0;
        self.phase = 0;
        self.sub_phase = 0;
        self.clap_counter = 0;
        @memset(&self.clap_reflection_buffer, 0);
        self.clap_reflection_index = 0;
        for (&self.metal_phase) |*p| {
            p.* = self.random.float() * tau;
        }
    }

    pub fn setMode(self: *DetroitKitVoice, new_mode: DetroitMode) void {
        self.mode = new_mode;
    }

    pub fn setBaseFrequency(self: *DetroitKitVoice, hz: f32) void {
        self.base_freq = limit(18, 2600, hz);
    }

    pub fn setPitchSweep(self: *DetroitKitVoice, hz: f32) void {
        self.pitch_sweep_hz = limit(0, 1600, hz);
    }

    pub fn setPitchDecayMs(self: *DetroitKitVoice, ms: f32) void {
        self.pitch_decay_ms = limit(1, 700, ms);
        self.pitch_env.setDecayMs(self.pitch_decay_ms);
    }

    pub fn setDecayMs(self: *DetroitKitVoice, ms: f32) void {
        self.decay_ms = limit(5, 10000, ms);
        self.amp_env.setDecayMs(self.decay_ms);
    }

    pub fn setNoiseDecayMs(self: *DetroitKitVoice, ms: f32) void {
        self.noise_decay_ms = limit(2, 7000, ms);
        self.noise_env.setDecayMs(self.noise_decay_ms);
    }

    pub fn setArcDecayMs(self: *DetroitKitVoice, ms: f32) void {
        self.arc_decay_ms = limit(1, 1200, ms);
        self.arc_env.setDecayMs(self.arc_decay_ms);
    }

    pub fn setBody(self: *DetroitKitVoice, amount: f32) void {
        self.body = limit(0, 1.8, amount);
    }

    pub fn setNoise(self: *DetroitKitVoice, amount: f32) void {
        self.noise = limit(0, 1.8, amount);
    }

    pub fn setArc(self: *DetroitKitVoice, amount: f32) void {
        self.arc_amount = limit(0, 1.5, amount);
    }

    pub fn setCymbalMotion(self: *DetroitKitVoice, amount: f32) void {
        self.cymbal_motion = limit(0, 1, amount);
    }

    pub fn setTransformerDrive(self: *DetroitKitVoice, amount: f32) void {
        self.transformer_drive = limit(0, 1, amount);
    }

    pub fn setGridCoupling(self: *DetroitKitVoice, amount: f32) void {
        self.grid_coupling = limit(0, 1, amount);
    }

    pub fn setHardLimit(self: *DetroitKitVoice, amount: f32) void {
        self.hard_limit = limit(0.08, 1.5, amount);
    }

    pub fn setOutputGain(self: *DetroitKitVoice, gain: f32) void {
        self.output_gain = limit(0, 2.2, gain);
    }

    pub fn setTone(self: *DetroitKitVoice, amount: f32) void {
        self.tone_amount = limit(0, 1, amount);
        self.tone.setCutoff(420 + self.tone_amount * 17500);
        self.highpass.setCutoff(35 + self.tone_amount * 7200);
        self.bandpass.setParams(700 + self.tone_amount * 10500, 0.4 + self.tone_amount * 3.5);
    }

    pub fn setGridState(self: *DetroitKitVoice, voltage: f32, heat: f32) void {
        self.grid_voltage = limit(0.65, 1.08, voltage);
        self.grid_heat = limit(0, 1, heat);
    }

    pub fn trigger(self: *DetroitKitVoice, velocity: f32, accent: f32) void {
        self.current_velocity = limit(0, 1, velocity);
        const charge = limit(0, 1.7, self.current_velocity * (0.9 + accent * 0.7));
        self.amp_env.trigger(charge);
        self.pitch_env.trigger(1);
        self.noise_env.trigger(charge);
        self.click_env.trigger(charge);
        self.arc_env.trigger(charge * (0.35 + self.arc_amount * 0.75));
        self.phase = 0;
        self.sub_phase = pi / 2.0;
        self.relay_state = charge;
        self.clap_counter = 0;
    }

    pub fn processSample(self: *DetroitKitVoice) f32 {
        const amp = self.amp_env.process();
        const pitch = self.pitch_env.process();
        const n_amp = self.noise_env.process();
        const click = self.click_env.process();
        const arc = self.arc_env.process();
        if (!self.amp_env.isActive() and !self.noise_env.isActive() and !self.arc_env.isActive() and self.relay_state < 0.00001) return 0;
        self.relay_state *= 0.965;
        const voltage_bend = 1 + (self.grid_voltage - 1) * self.grid_coupling * 0.45;
        const heat_jitter = self.arcNoise() * 0.004 * self.grid_heat * self.grid_coupling;
        const freq = limit(14, @as(f32, @floatCast(self.sample_rate)) * 0.38, (self.base_freq + self.pitch_sweep_hz * pitch) * voltage_bend * (1 + heat_jitter));
        var out: f32 = 0;
        switch (self.mode) {
            .kick => {
                out = self.processKick(freq, amp, click, arc);
            },
            .snare => {
                out = self.processSnare(freq, amp, n_amp, click, arc);
            },
            .hat => {
                out = self.processHat(freq, amp, n_amp, arc);
            },
            .clap => {
                out = self.processClap(amp, n_amp, click, arc);
            },
            .tom => {
                out = self.processTom(freq, amp, click, arc);
            },
            .ride => {
                out = self.processRide(freq, amp, n_amp, click, arc);
            },
        }
        out += self.relay_state * (0.1 + self.arc_amount * 0.18) * (0.5 + self.arcNoise() * 0.5);
        out = self.transformer(out);
        out = self.busLimiter(out);
        return out * self.output_gain;
    }

    pub fn isActive(self: *const DetroitKitVoice) bool {
        return self.amp_env.isActive() or self.noise_env.isActive() or self.arc_env.isActive() or self.relay_state > 0.00001;
    }

    pub fn rawNoise(self: *DetroitKitVoice) f32 {
        return self.random.float() * 2 - 1;
    }

    pub fn arcNoise(self: *DetroitKitVoice) f32 {
        const white = self.rawNoise();
        self.arc_state = self.arc_state * 0.955 + white * 0.045;
        const crackle: f32 = if (self.random.float() < 0.003 + self.arc_amount * 0.018 + self.grid_heat * 0.01) self.rawNoise() * (0.45 + self.arc_amount) else 0;
        return white * 0.58 + self.arc_state * 0.28 + crackle;
    }

    pub fn advance(self: *DetroitKitVoice, p: *f32, hz: f32) void {
        p.* += tau * hz / @as(f32, @floatCast(self.sample_rate));
        while (p.* >= tau) {
            p.* -= tau;
        }
    }

    pub fn metalCluster(self: *DetroitKitVoice, root_hz: f32, spread: f32, strike_motion: f32) f32 {
        const ratios: [6]f32 = .{ 1, 1.189, 1.414, 1.681, 2.378, 2.828 };
        var sum: f32 = 0;
        for (0..ratios.len) |i| {
            const partial = fl(i);
            const bend = 1 + strike_motion * (0.07 + partial * 0.03);
            self.advance(&self.metal_phase[i], root_hz * ratios[i] * (1 + spread * (partial - 2.4) * 0.012) * bend);
            const threshold = pi * limit(0.72, 1.28, 1 + @as(f32, if (@as(i32, @intCast(i)) & 1 == 0) 1 else -1) * strike_motion * 0.16);
            sum += @as(f32, if (self.metal_phase[i] < threshold) 1 else -1) * (1 / (1.2 + partial));
        }
        return sum * 0.45;
    }

    pub fn transformer(self: *DetroitKitVoice, x: f32) f32 {
        const drive = 1 + self.transformer_drive * 14 + self.grid_heat * self.grid_coupling * 4;
        self.transformer_flux = self.transformer_flux * (0.99 - self.transformer_drive * 0.015) + x * (0.01 + self.transformer_drive * 0.02);
        self.transformer_flux = limit(-1.2, 1.2, self.transformer_flux);
        const hysteresis = self.transformer_flux * (0.16 + self.transformer_drive * 0.32);
        const core = tanh((x + hysteresis) * drive);
        const rectified = tanh((x - self.transformer_flux) * (drive * 0.47)) * 0.22;
        return core * 0.86 + rectified;
    }

    pub fn busLimiter(self: *const DetroitKitVoice, x: f32) f32 {
        const threshold = limit(0.08, 1.5, self.hard_limit * (0.92 + self.grid_voltage * 0.1));
        const folded = tanh(x / threshold) * threshold;
        return folded / (1 + @abs(folded) * (0.1 + self.transformer_drive * 0.35));
    }

    pub fn processKick(self: *DetroitKitVoice, freq: f32, amp: f32, click: f32, arc: f32) f32 {
        self.advance(&self.phase, freq);
        self.advance(&self.sub_phase, freq * 0.5);
        const sine = sin(self.phase);
        const sub = sin(self.sub_phase) * 0.42;
        const knock = sin(self.phase * 2) * click * 0.18;
        const arc_snap = self.arcNoise() * arc * self.arc_amount * 0.13;
        return self.tone.process((sine + sub) * amp * self.body + knock + arc_snap);
    }

    pub fn processSnare(self: *DetroitKitVoice, freq: f32, amp: f32, n_amp: f32, click: f32, arc: f32) f32 {
        self.advance(&self.phase, freq);
        self.advance(&self.sub_phase, freq * 1.57);
        const body_tone = (sin(self.phase) * 0.56 + sin(self.sub_phase) * 0.34) * amp * self.body;
        const wire = self.bandpass.process(self.arcNoise()) * n_amp * (0.4 + self.noise);
        const snap = click * (0.12 + self.arc_amount * 0.12);
        return body_tone + wire + snap + arc * self.arcNoise() * 0.08;
    }

    pub fn processHat(self: *DetroitKitVoice, freq: f32, amp: f32, n_amp: f32, arc: f32) f32 {
        const metal = self.metalCluster(freq * 9, 0.55 + self.arc_amount * 0.55, 0);
        const hv = self.highpass.process(metal + self.arcNoise() * (0.28 + self.noise));
        return self.bandpass.process(hv) * (amp * 0.72 + n_amp * 0.52) + arc * self.arcNoise() * self.arc_amount * 0.1;
    }

    pub fn processClap(self: *DetroitKitVoice, amp: f32, n_amp: f32, click: f32, arc: f32) f32 {
        const c = self.clap_counter;
        self.clap_counter += 1;
        const spread = limit(0, 1, 0.28 + self.arc_amount * 0.38 + self.grid_heat * 0.25);
        const burst = self.clapBurstEnvelope(c, spread);
        const raw_a = self.arcNoise();
        const raw_b = self.arcNoise();
        const charged_noise = self.highpass.process(raw_a * 0.72 + raw_b * 0.28);
        const slap_band = self.bandpass.process(charged_noise + arc * self.arcNoise() * (0.35 + self.grid_heat * 0.3));
        const body_smack = self.tone.process(raw_b * burst) * (0.16 + self.body * 0.18);
        const contact = (0.45 + 0.55 * @abs(raw_a)) * burst * click * (0.3 + self.arc_amount * 0.18);
        const arc_spray = arc * self.arcNoise() * (0.08 + self.arc_amount * 0.16 + self.grid_heat * 0.08);
        var out: f32 = slap_band * (n_amp * (0.34 + self.noise * 0.78) + burst * (0.86 + self.noise * 0.52));
        out += body_smack + contact + arc_spray;
        out *= 0.8 + amp * 0.58 + self.grid_coupling * (1 - self.grid_voltage) * 0.55;
        out += self.warehouseReflection(out) * (0.24 + spread * 0.24 + self.transformer_drive * 0.08);
        return out;
    }

    pub fn clapBurstEnvelope(self: *const DetroitKitVoice, counter: i32, spread: f32) f32 {
        const starts_ms: [5]f32 = .{ 0, 7.5, 16, 28, 45 };
        var env: f32 = 0;
        const burst_samples = int(@round((6.5 + spread * 8) * 0.001 * @as(f32, @floatCast(self.sample_rate))));
        const decay_samples = @max(1, (1.8 + spread * 3.6) * 0.001 * @as(f32, @floatCast(self.sample_rate)));
        for (0..starts_ms.len) |i| {
            const start_ms = starts_ms[i] * (0.78 + spread * 0.58);
            const start = int(@round(start_ms * 0.001 * @as(f32, @floatCast(self.sample_rate))));
            const age = counter - start;
            if (age >= 0 and age < burst_samples) env += exp(-fl(age) / decay_samples) * (1 - fl(i) * 0.07);
        }
        return limit(0, 1.8, env);
    }

    pub fn warehouseReflection(self: *DetroitKitVoice, input: f32) f32 {
        const delay_samples = limitInt(48, @as(i32, @intCast(self.clap_reflection_buffer.len)) - 1, int(@round((8 + self.grid_heat * 18 + self.arc_amount * 12) * 0.001 * @as(f32, @floatCast(self.sample_rate)))));
        const read = (self.clap_reflection_index +% self.clap_reflection_buffer.len -% @as(usize, @intCast(delay_samples))) % self.clap_reflection_buffer.len;
        const delayed = self.clap_reflection_buffer[read];
        self.clap_reflection_buffer[self.clap_reflection_index] = input + delayed * (0.18 + self.transformer_drive * 0.2);
        self.clap_reflection_index = (self.clap_reflection_index +% 1) % self.clap_reflection_buffer.len;
        return delayed;
    }

    pub fn processTom(self: *DetroitKitVoice, freq: f32, amp: f32, click: f32, arc: f32) f32 {
        self.advance(&self.phase, freq);
        self.advance(&self.sub_phase, freq * 0.75);
        const body_tone = sin(self.phase) + sin(self.sub_phase) * 0.28 + sin(self.phase * 1.92) * 0.16;
        return self.tone.process(body_tone * amp * self.body + click * 0.1 + arc * self.arcNoise() * 0.05);
    }

    pub fn processRide(self: *DetroitKitVoice, freq: f32, amp: f32, n_amp: f32, click: f32, arc: f32) f32 {
        const snap = click * (0.56 + self.cymbal_motion * 0.42) + arc * (0.18 + self.arc_amount * 0.08);
        const motion = limit(0, 1, self.cymbal_motion * (snap + self.grid_heat * 0.22));
        const metal = self.metalCluster(freq * (4.9 + self.tone_amount * 1 + snap * 0.7), 0.68 + self.grid_heat * 0.35 + self.arc_amount * 0.42 + motion * 0.28, motion);
        const wash = self.highpass.process(metal + self.arcNoise() * (0.38 + self.noise * 0.72 + motion * 0.24));
        const shimmer = self.bandpass.process(wash + self.arcNoise() * motion * (0.2 + self.noise * 0.18));
        return self.tone.process(wash * (amp * 0.82 + n_amp * 0.56) + shimmer * (0.18 + motion * 0.42) + arc * self.arcNoise() * (0.06 + self.cymbal_motion * 0.07));
    }
};
