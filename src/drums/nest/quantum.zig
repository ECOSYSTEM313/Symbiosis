//! Six drums that a strange attractor and a burst of echoes bend.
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

pub const QuantumMode = enum(i32) { singularity_kick, quantum_snare, dark_matter_hat, string_theory_tom, entangled_clap, event_horizon_cymbal };

pub const QuantumDrumVoice = struct {
    sample_rate: f64 = 44100,
    mode: QuantumMode = .singularity_kick,
    amp_env: AnalogEnvelope = .{},
    pitch_env: AnalogEnvelope = .{},
    noise_env: AnalogEnvelope = .{},
    click_env: AnalogEnvelope = .{},
    dark_env: AnalogEnvelope = .{},
    tone: OnePoleLPF = .{},
    highpass: OnePoleHPF = .{},
    bandpass: SimpleBandpass = .{},
    random: Random = .{ .seed = 1 },
    cluster_phase: [6]f32 = @splat(0),
    temporal_buffer: [256]f32 = @splat(0),
    clap_diffusion_buffer: [4096]f32 = @splat(0),
    temporal_index: usize = 0,
    clap_diffusion_index: usize = 0,
    clap_counter: i32 = 0,
    phase: f32 = 0,
    sub_phase: f32 = 0,
    pink: f32 = 0,
    entangled_energy: f32 = 0,
    lorenz_x: f32 = 0.12,
    lorenz_y: f32 = 0,
    lorenz_z: f32 = 0,
    current_velocity: f32 = 1,
    base_freq: f32 = 60,
    pitch_sweep_hz: f32 = 120,
    decay_ms: f32 = 500,
    pitch_decay_ms: f32 = 80,
    noise_decay_ms: f32 = 200,
    body: f32 = 0.7,
    noise: f32 = 0.25,
    chaos: f32 = 0.1,
    curvature: f32 = 0.15,
    dark_energy: f32 = 0.2,
    entanglement: f32 = 0.25,
    string_tension: f32 = 0.35,
    event_horizon: f32 = 0.9,
    drive: f32 = 0.35,
    tone_amount: f32 = 0.65,
    output_gain: f32 = 0.8,

    pub fn prepare(self: *QuantumDrumVoice, sr: f64) void {
        self.sample_rate = if (sr > 0) sr else 44100;
        self.amp_env.prepare(self.sample_rate);
        self.pitch_env.prepare(self.sample_rate);
        self.noise_env.prepare(self.sample_rate);
        self.click_env.prepare(self.sample_rate);
        self.dark_env.prepare(self.sample_rate);
        self.tone.prepare(self.sample_rate);
        self.highpass.prepare(self.sample_rate);
        self.bandpass.prepare(self.sample_rate);
        self.setDecayMs(self.decay_ms);
        self.setPitchDecayMs(self.pitch_decay_ms);
        self.setNoiseDecayMs(self.noise_decay_ms);
        self.click_env.setDecayMs(2.5);
        self.dark_env.setDecayMs(2600);
        self.setTone(self.tone_amount);
        self.reset();
    }

    pub fn reset(self: *QuantumDrumVoice) void {
        self.amp_env.reset();
        self.pitch_env.reset();
        self.noise_env.reset();
        self.click_env.reset();
        self.dark_env.reset();
        self.tone.reset();
        self.highpass.reset();
        self.bandpass.reset();
        @memset(&self.temporal_buffer, 0);
        @memset(&self.clap_diffusion_buffer, 0);
        self.temporal_index = 0;
        self.clap_diffusion_index = 0;
        self.clap_counter = 0;
        self.phase = 0;
        self.sub_phase = 0;
        for (&self.cluster_phase) |*p| {
            p.* = self.random.float() * tau;
        }
        self.entangled_energy = 0;
        self.lorenz_x = 0.12;
        self.lorenz_y = 0;
        self.lorenz_z = 0;
    }

    pub fn setMode(self: *QuantumDrumVoice, new_mode: QuantumMode) void {
        self.mode = new_mode;
    }

    pub fn setBaseFrequency(self: *QuantumDrumVoice, hz: f32) void {
        self.base_freq = limit(20, 2400, hz);
    }

    pub fn setPitchSweep(self: *QuantumDrumVoice, hz: f32) void {
        self.pitch_sweep_hz = limit(0, 1200, hz);
    }

    pub fn setPitchDecayMs(self: *QuantumDrumVoice, ms: f32) void {
        self.pitch_decay_ms = limit(2, 1200, ms);
        self.pitch_env.setDecayMs(self.pitch_decay_ms);
    }

    pub fn setDecayMs(self: *QuantumDrumVoice, ms: f32) void {
        self.decay_ms = limit(4, 12000, ms);
        self.amp_env.setDecayMs(self.decay_ms);
    }

    pub fn setNoiseDecayMs(self: *QuantumDrumVoice, ms: f32) void {
        self.noise_decay_ms = limit(2, 12000, ms);
        self.noise_env.setDecayMs(self.noise_decay_ms);
    }

    pub fn setBody(self: *QuantumDrumVoice, amount: f32) void {
        self.body = limit(0, 1.5, amount);
    }

    pub fn setNoise(self: *QuantumDrumVoice, amount: f32) void {
        self.noise = limit(0, 1.5, amount);
    }

    pub fn setChaos(self: *QuantumDrumVoice, amount: f32) void {
        self.chaos = limit(0, 1, amount);
    }

    pub fn setCurvature(self: *QuantumDrumVoice, amount: f32) void {
        self.curvature = limit(0, 1, amount);
    }

    pub fn setDarkEnergy(self: *QuantumDrumVoice, amount: f32) void {
        self.dark_energy = limit(0, 1, amount);
    }

    pub fn setEntanglement(self: *QuantumDrumVoice, amount: f32) void {
        self.entanglement = limit(0, 1, amount);
    }

    pub fn setStringTension(self: *QuantumDrumVoice, amount: f32) void {
        self.string_tension = limit(0, 1, amount);
    }

    pub fn setEventHorizon(self: *QuantumDrumVoice, amount: f32) void {
        self.event_horizon = limit(0.05, 1.5, amount);
    }

    pub fn setDrive(self: *QuantumDrumVoice, amount: f32) void {
        self.drive = limit(0, 1, amount);
    }

    pub fn setOutputGain(self: *QuantumDrumVoice, gain: f32) void {
        self.output_gain = limit(0, 2, gain);
    }

    pub fn setTone(self: *QuantumDrumVoice, amount: f32) void {
        self.tone_amount = limit(0, 1, amount);
        self.tone.setCutoff(900 + self.tone_amount * 15000);
        self.highpass.setCutoff(60 + self.tone_amount * 5200);
        self.bandpass.setParams(800 + self.tone_amount * 9800, 0.45 + self.tone_amount * 2.8);
    }

    pub fn trigger(self: *QuantumDrumVoice, velocity: f32, accent: f32) void {
        self.current_velocity = limit(0, 1, velocity);
        const amount = limit(0, 1.4, self.current_velocity * (0.85 + accent * 0.55));
        self.amp_env.trigger(amount);
        self.pitch_env.trigger(1);
        self.click_env.trigger(amount);
        self.noise_env.trigger(amount);
        self.dark_env.trigger(self.dark_energy * amount);
        self.phase = 0;
        self.sub_phase = pi / 2.0;
        self.clap_counter = 0;
        self.seedTemporalBurst(amount);
    }

    pub fn nudgeEntanglement(self: *QuantumDrumVoice, amount: f32) void {
        self.entangled_energy = @max(self.entangled_energy, limit(0, 1, amount) * self.entanglement);
    }

    pub fn processSample(self: *QuantumDrumVoice) f32 {
        const amp = self.amp_env.process();
        const n_amp = self.noise_env.process();
        const click = self.click_env.process();
        const pitch = self.pitch_env.process();
        const dark = self.dark_env.process();
        const temporal = self.readTemporalBuffer();
        self.entangled_energy *= 0.9992 - self.entanglement * 0.00045;
        if (!self.amp_env.isActive() and !self.noise_env.isActive() and @abs(temporal) < 0.00001 and self.entangled_energy < 0.00001) return 0;
        const chaos_value = self.updateChaos();
        const warped_freq = limit(12, @as(f32, @floatCast(self.sample_rate)) * 0.37, self.base_freq * (1 + self.string_tension * chaos_value * 0.11) + self.pitch_sweep_hz * pitch * (0.55 + self.curvature * 0.65) + self.entangled_energy * self.base_freq * 0.25);
        var out: f32 = 0;
        switch (self.mode) {
            .singularity_kick => {
                out = self.processKick(warped_freq, amp, click, temporal, chaos_value);
            },
            .quantum_snare => {
                out = self.processSnare(warped_freq, amp, n_amp, click, temporal, chaos_value);
            },
            .dark_matter_hat => {
                out = self.processHat(warped_freq, amp, n_amp, temporal, chaos_value);
            },
            .string_theory_tom => {
                out = self.processTom(warped_freq, amp, click, temporal, chaos_value);
            },
            .entangled_clap => {
                out = self.processClap(amp, n_amp, click, temporal, chaos_value);
            },
            .event_horizon_cymbal => {
                out = self.processCymbal(warped_freq, amp, n_amp, click, temporal, chaos_value);
            },
        }
        const vacuum = self.shapedNoise() * (0.006 + self.dark_energy * 0.025) * (dark + self.entangled_energy * 0.4);
        out += vacuum;
        const driven = tanh(out * (1 + self.drive * 8));
        return self.eventLimit(driven) * self.output_gain;
    }

    pub fn isActive(self: *const QuantumDrumVoice) bool {
        return self.amp_env.isActive() or self.noise_env.isActive() or self.dark_env.isActive() or self.entangled_energy > 0.00001;
    }

    pub fn shapedNoise(self: *QuantumDrumVoice) f32 {
        const white = self.random.float() * 2 - 1;
        self.pink = self.pink * 0.982 + white * 0.018;
        return white * 0.72 + self.pink * 0.28;
    }

    pub fn advance(self: *QuantumDrumVoice, p: *f32, hz: f32) void {
        p.* += tau * hz / @as(f32, @floatCast(self.sample_rate));
        while (p.* >= tau) {
            p.* -= tau;
        }
    }

    pub fn updateChaos(self: *QuantumDrumVoice) f32 {
        const dt = 0.00055 + self.chaos * 0.0018;
        const sigma: f32 = 10;
        const rho = 21 + self.chaos * 12 + self.curvature * 5;
        const beta: f32 = 2.6666667;
        self.lorenz_x += sigma * (self.lorenz_y - self.lorenz_x) * dt;
        self.lorenz_y += (self.lorenz_x * (rho - self.lorenz_z) - self.lorenz_y) * dt;
        self.lorenz_z += (self.lorenz_x * self.lorenz_y - beta * self.lorenz_z) * dt;
        self.lorenz_x = limit(-80, 80, self.lorenz_x);
        self.lorenz_y = limit(-80, 80, self.lorenz_y);
        self.lorenz_z = limit(-10, 120, self.lorenz_z);
        return limit(-1, 1, self.lorenz_x * 0.025);
    }

    pub fn seedTemporalBurst(self: *QuantumDrumVoice, amount: f32) void {
        for (0..64) |i| {
            const offset = 1 + @as(i32, @intCast(i)) * (1 + int(self.curvature * 3));
            const idx = (self.temporal_index +% @as(usize, @intCast(offset))) % self.temporal_buffer.len;
            const env = exp(-fl(i) / (8 + self.dark_energy * 36));
            self.temporal_buffer[idx] += self.shapedNoise() * amount * env * (0.008 + self.curvature * 0.04);
        }
    }

    pub fn readTemporalBuffer(self: *QuantumDrumVoice) f32 {
        const value = self.temporal_buffer[self.temporal_index];
        self.temporal_buffer[self.temporal_index] = 0;
        self.temporal_index = (self.temporal_index +% 1) % self.temporal_buffer.len;
        return value;
    }

    pub fn squareCluster(self: *QuantumDrumVoice, root_hz: f32, spread: f32) f32 {
        const ratios: [6]f32 = .{ 1, 1.342, 1.618, 2.117, 2.731, 3.414 };
        var sum: f32 = 0;
        for (0..ratios.len) |i| {
            const detune = 1 + spread * (fl(i) - 2.5) * 0.018;
            self.advance(&self.cluster_phase[i], root_hz * ratios[i] * detune);
            sum += @as(f32, if (self.cluster_phase[i] < pi) 1 else -1) * (1 / (1 + fl(i)));
        }
        return sum * 0.38;
    }

    pub fn processKick(self: *QuantumDrumVoice, freq: f32, amp: f32, click: f32, temporal: f32, chaos_value: f32) f32 {
        self.advance(&self.phase, freq);
        self.advance(&self.sub_phase, freq * 0.5);
        const body_tone = sin(self.phase) + 0.28 * sin(self.sub_phase);
        const horizon = sin(self.phase * 2 + chaos_value * 0.7) * self.entangled_energy * 0.16;
        return self.tone.process((body_tone + horizon) * amp * self.body + click * (0.18 + self.curvature * 0.24) + temporal);
    }

    pub fn processSnare(self: *QuantumDrumVoice, freq: f32, amp: f32, n_amp: f32, click: f32, temporal: f32, chaos_value: f32) f32 {
        self.advance(&self.phase, freq);
        self.advance(&self.sub_phase, freq * (1.47 + self.string_tension * 0.31));
        const shell = (sin(self.phase) * 0.62 + sin(self.sub_phase) * 0.3) * amp * self.body;
        const wire = self.bandpass.process(self.shapedNoise() + chaos_value * 0.12) * n_amp * (0.35 + self.noise);
        return tanh(shell + wire + click * 0.18 + temporal * 1.7);
    }

    pub fn processHat(self: *QuantumDrumVoice, freq: f32, amp: f32, n_amp: f32, temporal: f32, chaos_value: f32) f32 {
        const metal = self.squareCluster(freq * 7, 0.35 + self.string_tension + self.chaos * 0.5);
        const invisible = self.highpass.process(metal + self.shapedNoise() * (0.4 + self.noise));
        return self.bandpass.process(invisible) * (amp + n_amp * 0.45) * (0.65 + self.curvature * 0.35) + temporal * (0.8 + chaos_value * 0.2);
    }

    pub fn processTom(self: *QuantumDrumVoice, freq: f32, amp: f32, click: f32, temporal: f32, chaos_value: f32) f32 {
        self.advance(&self.phase, freq);
        var modes: f32 = 0;
        for (0..4) |i| {
            const ratio = 1 + fl(i) * (0.42 + self.string_tension * 0.22);
            const p = self.phase * ratio + chaos_value * fl(i);
            modes += sin(p) * (1 / (1 + fl(i)));
        }
        return self.tone.process(modes * amp * self.body + click * 0.1 + temporal);
    }

    pub fn processClap(self: *QuantumDrumVoice, amp: f32, n_amp: f32, click: f32, temporal: f32, chaos_value: f32) f32 {
        const c = self.clap_counter;
        self.clap_counter += 1;
        const spread = limit(0, 1, 0.24 + self.entanglement * 0.36 + self.curvature * 0.28 + self.chaos * 0.18);
        const burst = self.quantumClapBurst(c, spread);
        const raw_a = self.shapedNoise();
        const raw_b = self.shapedNoise();
        const folded_noise = tanh((raw_a * 0.76 + raw_b * 0.34 + chaos_value * 0.12) * (1.25 + self.string_tension * 1.4));
        const snap = self.bandpass.process(folded_noise + temporal * (2 + self.curvature * 2.2) + self.entangled_energy * self.shapedNoise() * (0.28 + self.entanglement * 0.4));
        const body_slap = self.highpass.process(raw_b + temporal * 0.8) * burst * (0.12 + self.body * 0.2);
        const paradox = temporal * (0.75 + self.dark_energy * 1.8) + self.entangled_energy * raw_a * (0.1 + self.entanglement * 0.24);
        var out: f32 = snap * (n_amp * (0.42 + self.noise * 0.88) + burst * (0.8 + self.noise * 0.6));
        out += body_slap + click * burst * (0.16 + self.curvature * 0.18) + paradox;
        out *= 0.74 + amp * 0.72 + @abs(chaos_value) * 0.12;
        out += self.quantumClapDiffuse(out) * (0.22 + spread * 0.22 + self.dark_energy * 0.16);
        return tanh(out * (1.1 + self.entanglement * 0.55));
    }

    pub fn quantumClapBurst(self: *const QuantumDrumVoice, counter: i32, spread: f32) f32 {
        const starts_ms: [6]f32 = .{ 0, 5.4, 12.6, 21, 34, 55 };
        var env: f32 = 0;
        const burst_samples = int(@round((5 + spread * 10) * 0.001 * @as(f32, @floatCast(self.sample_rate))));
        const decay_samples = @max(1, (1.5 + spread * 5.5) * 0.001 * @as(f32, @floatCast(self.sample_rate)));
        for (0..starts_ms.len) |i| {
            const warped_start = starts_ms[i] * (0.7 + spread * 0.72);
            const start = int(@round(warped_start * 0.001 * @as(f32, @floatCast(self.sample_rate))));
            const age = counter - start;
            if (age >= 0 and age < burst_samples) env += exp(-fl(age) / decay_samples) * (1 - fl(i) * 0.065);
        }
        return limit(0, 2, env);
    }

    pub fn quantumClapDiffuse(self: *QuantumDrumVoice, input: f32) f32 {
        const delay_samples = limitInt(32, @as(i32, @intCast(self.clap_diffusion_buffer.len)) - 1, int(@round((6 + self.entanglement * 19 + self.curvature * 13) * 0.001 * @as(f32, @floatCast(self.sample_rate)))));
        const read = (self.clap_diffusion_index +% self.clap_diffusion_buffer.len -% @as(usize, @intCast(delay_samples))) % self.clap_diffusion_buffer.len;
        const delayed = self.clap_diffusion_buffer[read];
        self.clap_diffusion_buffer[self.clap_diffusion_index] = input + delayed * (0.16 + self.dark_energy * 0.18 + self.drive * 0.12);
        self.clap_diffusion_index = (self.clap_diffusion_index +% 1) % self.clap_diffusion_buffer.len;
        return delayed;
    }

    pub fn processCymbal(self: *QuantumDrumVoice, freq: f32, amp: f32, n_amp: f32, click: f32, temporal: f32, chaos_value: f32) f32 {
        const snap = click * (0.7 + self.curvature * 0.55 + self.string_tension * 0.2);
        const root = freq * (4.6 + self.tone_amount * 2.3 + snap * 1.25);
        const metal = self.squareCluster(root, 0.5 + self.string_tension * 1.05 + self.chaos * 0.58 + snap * 0.24);
        const excited_noise = self.shapedNoise() * (0.46 + self.noise * 0.92 + snap * 0.36);
        const wash = self.highpass.process(metal + excited_noise);
        const shimmer = self.bandpass.process(wash + self.shapedNoise() * snap * (0.22 + self.chaos * 0.18));
        const horizon_tail = self.dark_energy * self.dark_env.process() * self.squareCluster(freq * (1.45 + self.tone_amount * 0.8), 0.82 + snap * 0.22) * (0.16 + self.dark_energy * 0.16);
        return self.tone.process(wash * (amp * 0.85 + n_amp * 0.54) + shimmer * (0.2 + self.tone_amount * 0.22 + snap * 0.48) + horizon_tail + temporal * (0.78 + self.chaos * 0.8) + chaos_value * (0.04 + snap * 0.04));
    }

    pub fn eventLimit(self: *const QuantumDrumVoice, x: f32) f32 {
        const threshold = limit(0.05, 1.5, self.event_horizon);
        return x / (1 + @abs(x) / threshold);
    }
};
