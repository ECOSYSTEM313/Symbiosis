//! Struck objects: up to 16 modes of a drum head, bar or plate, and an analog drum beside them.
const math = @import("math.zig");
const parts = @import("parts.zig");
const Random = math.Random;
const pi = math.pi;
const tau = math.tau;
const limit = math.limit;
const fl = math.fl;
const pow = math.pow;
const tanh = math.tanh;
const sin = math.sin;
const exp = math.exp;
const exp2 = math.exp2;
const asin = math.asin;
const clampUnit = parts.clampUnit;

pub const Material = struct {
    density: f32 = 0.55,
    stiffness: f32 = 0.45,
    damping: f32 = 0.5,
    surface_hardness: f32 = 0.65,
    roughness: f32 = 0.35,
    anisotropy: f32 = 0.5,
    metallic: f32 = 0,
};

pub const Geometry = struct {
    size: f32 = 1,
    thickness: f32 = 1,
    hollow: f32 = 0.5,
    tension: f32 = 1,
    edge_clamp: f32 = 0.2,
};

pub const Partial = struct {
    frequency: f32 = 100,
    nominal_frequency: f32 = 100,
    amplitude: f32 = 0,
    decay_coeff: f32 = 0.9999,
    phase: f32 = 0,
    spatial_x: f32 = 1,
    spatial_y: f32 = 1,
    left_gain: f32 = 0.5,
    right_gain: f32 = 0.5,
    nl_sensitivity: f32 = 0,
};

pub const Excitation = struct {
    velocity: f32 = 1,
    hardness: f32 = 0.7,
    x: f32 = 0.5,
    y: f32 = 0.5,
};

pub const ResonatorType = enum(i32) { membrane, wood_bar, metal_plate, hybrid };

pub const MaterialPreset = enum(i32) { wood, metal, skin, glass, plastic, stone, ceramic };

pub const ExciterType = enum(i32) { stick, mallet, finger, brush, noise_burst };

pub const ExciterProfile = struct {
    hardness_scale: f32 = 1,
    hardness_bias: f32 = 0,
    modal_gain: f32 = 1,
    noise_gain: f32 = 1,
    noise_floor: f32 = 0,
    noise_decay_sec: f32 = 0.012,
    click_gain: f32 = 0.3,
    click_decay_sec: f32 = 0.003,
    click_freq_scale: f32 = 1,
};

pub fn makeMaterial(p: MaterialPreset) Material {
    switch (p) {
        .wood => return .{ .density = 0.55, .stiffness = 0.45, .damping = 0.75, .surface_hardness = 0.65, .roughness = 0.35, .anisotropy = 0.85, .metallic = 0 },
        .metal => return .{ .density = 0.9, .stiffness = 0.95, .damping = 0.12, .surface_hardness = 0.95, .roughness = 0.15, .anisotropy = 0.1, .metallic = 1 },
        .skin => return .{ .density = 0.45, .stiffness = 0.2, .damping = 0.45, .surface_hardness = 0.35, .roughness = 0.45, .anisotropy = 0.05, .metallic = 0 },
        .glass => return .{ .density = 0.65, .stiffness = 0.85, .damping = 0.08, .surface_hardness = 0.9, .roughness = 0.05, .anisotropy = 0, .metallic = 0.3 },
        .plastic => return .{ .density = 0.4, .stiffness = 0.55, .damping = 0.65, .surface_hardness = 0.5, .roughness = 0.4, .anisotropy = 0.2, .metallic = 0 },
        .stone => return .{ .density = 1.8, .stiffness = 0.9, .damping = 0.85, .surface_hardness = 0.95, .roughness = 0.7, .anisotropy = 0.6, .metallic = 0 },
        .ceramic => return .{ .density = 0.75, .stiffness = 0.8, .damping = 0.3, .surface_hardness = 0.8, .roughness = 0.2, .anisotropy = 0.05, .metallic = 0.1 },
    }
}

pub fn makeExciterProfile(type_: ExciterType) ExciterProfile {
    switch (type_) {
        .stick => return .{ .hardness_scale = 1.08, .hardness_bias = 0.04, .modal_gain = 1, .noise_gain = 0.9, .noise_floor = 0, .noise_decay_sec = 0.012, .click_gain = 0.34, .click_decay_sec = 0.0025, .click_freq_scale = 1.1 },
        .mallet => return .{ .hardness_scale = 0.34, .hardness_bias = 0.08, .modal_gain = 1.16, .noise_gain = 0.32, .noise_floor = 0, .noise_decay_sec = 0.018, .click_gain = 0.06, .click_decay_sec = 0.006, .click_freq_scale = 0.58 },
        .finger => return .{ .hardness_scale = 0.22, .hardness_bias = 0.03, .modal_gain = 0.78, .noise_gain = 0.22, .noise_floor = 0, .noise_decay_sec = 0.026, .click_gain = 0.02, .click_decay_sec = 0.005, .click_freq_scale = 0.45 },
        .brush => return .{ .hardness_scale = 0.44, .hardness_bias = 0.14, .modal_gain = 0.56, .noise_gain = 2.2, .noise_floor = 0.06, .noise_decay_sec = 0.095, .click_gain = 0.08, .click_decay_sec = 0.0035, .click_freq_scale = 0.82 },
        .noise_burst => return .{ .hardness_scale = 0.66, .hardness_bias = 0.2, .modal_gain = 0.28, .noise_gain = 3, .noise_floor = 0.18, .noise_decay_sec = 0.15, .click_gain = 0, .click_decay_sec = 0.003, .click_freq_scale = 1 },
    }
}

pub const ModalResonator = struct {
    const k_listener_lx = 0.15;
    const k_listener_ly = 0.5;
    const k_listener_rx = 0.85;
    const k_listener_ry = 0.5;
    sample_rate: f64 = 48000,
    inv_sr: f32 = 1.0 / 48000.0,
    modes: [16]Partial = @splat(.{}),
    mode_count: i32 = 0,
    r_type: ResonatorType = .membrane,
    mat: Material = .{},
    geo: Geometry = .{},
    base_freq: f32 = 60,
    decay_scale: f32 = 1,
    chaos_amount: f32 = 0,

    pub fn prepare(self: *ModalResonator, sr: f64) void {
        self.sample_rate = sr;
        self.inv_sr = 1 / @as(f32, @floatCast(sr));
    }

    pub fn configure(self: *ModalResonator, type_: ResonatorType, m: Material, g: Geometry, b_freq: f32, d_scale: f32, chaos: f32) void {
        self.r_type = type_;
        self.mat = m;
        self.geo = g;
        self.base_freq = b_freq;
        self.decay_scale = d_scale;
        self.chaos_amount = chaos;
        self.buildModes();
    }

    pub fn strike(self: *ModalResonator, e: Excitation) void {
        for (0..@intCast(self.mode_count)) |i| {
            const mode = &self.modes[i];
            mode.frequency = mode.nominal_frequency;
            if (self.mat.metallic > 0.5 and self.chaos_amount > 0) {
                const hit_energy = e.velocity * e.velocity;
                const scatter = self.chaos_amount * self.mat.metallic * mode.nl_sensitivity * hit_energy * 0.04;
                mode.frequency *= 1 + scatter * sin(mode.spatial_x * 7.3);
            }
            mode.frequency = limit(1, @as(f32, @floatCast(self.sample_rate)) * 0.47, mode.frequency);
            mode.decay_coeff = self.computeDecayCoeff(mode.frequency, @as(i32, @intCast(i)));
            const pos = self.modeGainAtHit(mode.*, e.x, e.y);
            const brt = self.excitationBrightness(mode.frequency, e.hardness);
            const texture = 1 + self.mat.roughness * 0.3 * sin(fl(i) * 12.9898 + self.mat.anisotropy * 4.17);
            mode.amplitude += e.velocity * brt * pos * texture;
        }
    }

    pub fn process(self: *ModalResonator, out_l: *f32, out_r: *f32, pitch_scale: f32) void {
        const two_pi: f32 = tau;
        for (&self.modes) |*m| {
            if (m.amplitude < 1e-8) continue;
            m.phase += two_pi * m.frequency * pitch_scale * self.inv_sr;
            if (m.phase >= two_pi) m.phase -= two_pi;
            m.amplitude *= m.decay_coeff;
            const sig = m.amplitude * sin(m.phase);
            out_l.* += sig * m.left_gain;
            out_r.* += sig * m.right_gain;
        }
    }

    pub fn isActive(self: *const ModalResonator) bool {
        for (&self.modes) |*m| {
            if (m.amplitude > 1e-7) return true;
        }
        return false;
    }

    pub fn silence(self: *ModalResonator) void {
        for (&self.modes) |*m| {
            m.amplitude = 0;
        }
    }

    pub fn buildModes(self: *ModalResonator) void {
        const ratios = self.chooseRatios();
        const freq0 = self.base_freq * self.materialPitchScale() * self.geometryPitchScale();
        const k_scatter_table: [16]f32 = .{ 0, 0.031, -0.028, 0.049, -0.015, 0.062, -0.038, 0.071, -0.054, 0.019, 0.083, -0.067, 0.042, -0.011, 0.077, -0.043 };
        var n: i32 = 0;
        for (0..16) |i| {
            if (ratios[i] > 0) n = @as(i32, @intCast(i)) + 1;
        }
        self.modes = @splat(.{});
        self.mode_count = n;
        for (0..@intCast(n)) |i| {
            var m: Partial = .{};
            m.frequency = freq0 * ratios[i];
            if (self.chaos_amount > 0) {
                const scatter = self.chaos_amount * k_scatter_table[@intCast(@as(i32, @intCast(i)) & 15)];
                m.frequency *= 1 + scatter;
            }
            m.frequency = limit(1, @as(f32, @floatCast(self.sample_rate)) * 0.47, m.frequency);
            m.nominal_frequency = m.frequency;
            m.decay_coeff = self.computeDecayCoeff(m.frequency, @as(i32, @intCast(i)));
            m.amplitude = 0;
            m.phase = 0;
            m.spatial_x = fl(1 + @rem(@as(i32, @intCast(i)), 5));
            m.spatial_y = fl(1 + @rem(@divTrunc(@as(i32, @intCast(i)), 5), 4));
            m.left_gain = self.listenerGain(m.spatial_x, k_listener_lx) * self.listenerGain(m.spatial_y, k_listener_ly);
            m.right_gain = self.listenerGain(m.spatial_x, k_listener_rx) * self.listenerGain(m.spatial_y, k_listener_ry);
            m.left_gain = @max(m.left_gain, 0.05);
            m.right_gain = @max(m.right_gain, 0.05);
            m.nl_sensitivity = fl(i) / fl(@max(n - 1, 1));
            self.modes[i] = m;
        }
    }

    pub fn chooseRatios(self: *const ModalResonator) [16]f32 {
        switch (self.r_type) {
            .membrane => return .{ 1, 1.593, 2.136, 2.296, 2.653, 2.917, 3.156, 3.501, 3.6, 3.652, 4.06, 0, 0, 0, 0, 0 },
            .wood_bar => return .{ 1, 2.756, 5.404, 8.933, 13.34, 18.64, 25, 32.2, 0, 0, 0, 0, 0, 0, 0, 0 },
            .metal_plate => return .{ 1, 1.37, 1.91, 2.56, 3.21, 4.03, 5.11, 6.32, 7.89, 9.44, 11.2, 13.7, 16.3, 19.5, 23.1, 27.4 },
            .hybrid => return .{ 1, 1.37, 1.593, 1.91, 2.136, 2.56, 2.653, 3.21, 3.156, 4.03, 3.6, 5.11, 6.32, 7.89, 0, 0 },
        }
    }

    pub fn materialPitchScale(self: *const ModalResonator) f32 {
        const density_scale = 1 / @sqrt(@max(self.mat.density, 0.01));
        const stiffness_scale = @sqrt(@max(self.mat.stiffness, 0.01));
        return density_scale * stiffness_scale;
    }

    pub fn geometryPitchScale(self: *const ModalResonator) f32 {
        const size_scale = 1 / @max(self.geo.size, 0.01);
        const tension_scale = @sqrt(@max(self.geo.tension, 0.01));
        const thick_scale = @sqrt(@max(self.geo.thickness, 0.01));
        return size_scale * tension_scale * @sqrt(thick_scale);
    }

    pub fn computeDecayCoeff(self: *const ModalResonator, freq: f32, mode_idx: i32) f32 {
        const base = self.mat.damping * 20;
        const high_freq_loss = 0.0004 * freq * (self.mat.damping + self.mat.anisotropy) * (1 - self.mat.metallic * 0.35);
        const clamp_loss = self.geo.edge_clamp * 10;
        const mode_idx_loss = self.mat.anisotropy * 0.6 * fl(mode_idx);
        var resonator_loss: f32 = 1;
        switch (self.r_type) {
            .membrane => {
                resonator_loss = 0.95;
            },
            .wood_bar => {
                resonator_loss = 1.25;
            },
            .metal_plate => {
                resonator_loss = 0.62;
            },
            .hybrid => {
                resonator_loss = 0.82;
            },
        }
        const total_decay = (base + high_freq_loss + clamp_loss + mode_idx_loss) * resonator_loss / @max(0.05, self.decay_scale);
        return exp(-total_decay * self.inv_sr);
    }

    pub fn modeGainAtHit(_: *const ModalResonator, m: Partial, hx: f32, hy: f32) f32 {
        const pi_value: f32 = pi;
        return @abs(sin(m.spatial_x * hx * pi_value) * sin(m.spatial_y * hy * pi_value));
    }

    pub fn excitationBrightness(self: *const ModalResonator, freq: f32, hardness: f32) f32 {
        const effective_hardness = limit(0, 1, hardness * 0.72 + self.mat.surface_hardness * 0.28);
        const softness = 1 - effective_hardness;
        const high_mode = limit(0, 1, freq / 8000);
        const grit = 1 + self.mat.roughness * effective_hardness * high_mode * 0.35;
        return exp(-freq * softness * 0.00085) * grit;
    }

    pub fn listenerGain(_: *const ModalResonator, spatial_idx: f32, listener_pos: f32) f32 {
        return @abs(sin(spatial_idx * listener_pos * pi));
    }
};

pub const DrumXVoiceRole = enum(i32) { kick, snare, tom, metal, cymbal };

pub const DrumXOscType = enum(i32) { triangle, sine, folded_triangle, membrane_mode, wood_mode, metal_mode };

pub const DrumXParams = struct {
    role: DrumXVoiceRole = .kick,
    material: MaterialPreset = .skin,
    resonator: ResonatorType = .membrane,
    enabled: bool = true,
    pitch_hz: f32 = 80,
    decay_sec: f32 = 0.45,
    pitch_bend_semitones: f32 = 12,
    pitch_decay_sec: f32 = 0.06,
    noise_balance: f32 = 0.15,
    overtone_level: f32 = 0.45,
    attack_level: f32 = 0.35,
    filter_cutoff_hz: f32 = 9000,
    level: f32 = 1,
    amount: f32 = 0.65,
    modal_skin_amount: f32 = 0.45,
    analog_skin_amount: f32 = 0.55,
    drive: f32 = 0.25,
    feedback: f32 = 0.1,
    filter_resonance: f32 = 0.2,
    filter_env_amount: f32 = 0.35,
    size: f32 = 1,
    density: f32 = 0.45,
    damping: f32 = 0.45,
    tension: f32 = 1,
    hardness: f32 = 0.7,
    chaos: f32 = 0,
    overtone_ratio_a: f32 = 0,
    overtone_ratio_b: f32 = 0,
    overtone_spread: f32 = 0,
    overtone_decay_sec: f32 = 0.18,
    attack_decay_sec: f32 = 0.01,
    noise_decay_sec: f32 = 0.06,
    noise_color: f32 = 0.7,
};

pub const DrumXVoice = struct {
    const DecayEnvelope = struct {
        value: f32 = 0,
        decay_sec: f32 = 0.1,
        coeff: f32 = 0.999,
        curve: f32 = 1,

        pub fn isActive(self: *const DecayEnvelope) bool {
            return self.value > 1e-5;
        }

        pub fn reset(self: *DecayEnvelope) void {
            self.value = 0;
        }

        pub fn set(self: *DecayEnvelope, seconds: f32, sr: f32, new_curve: f32) void {
            self.decay_sec = limit(0.001, 20, seconds);
            self.curve = limit(0.2, 4, new_curve);
            self.coeff = exp(-1 / (self.decay_sec * sr));
        }

        pub fn trigger(self: *DecayEnvelope, velocity: f32) void {
            self.value = limit(0, 1.5, velocity);
        }

        pub fn process(self: *DecayEnvelope) f32 {
            self.value *= self.coeff;
            if (self.value < 1e-7) self.value = 0;
            return if (self.curve == 1) self.value else pow(@max(self.value, 0), self.curve);
        }
    };

    const TriggerPulse = struct {
        samples_remaining: f32 = 0,
        width_ms: f32 = 1,
        amplitude: f32 = 0,

        pub fn reset(self: *TriggerPulse) void {
            self.samples_remaining = 0;
            self.amplitude = 0;
        }

        pub fn isActive(self: *const TriggerPulse) bool {
            return self.samples_remaining > 0;
        }

        pub fn trigger(self: *TriggerPulse, velocity: f32, sr: f32, width_ms_in: f32) void {
            self.width_ms = limit(0.05, 12, width_ms_in);
            self.samples_remaining = @max(1, self.width_ms * 0.001 * sr);
            self.amplitude = limit(0, 1.5, velocity);
        }

        pub fn process(self: *TriggerPulse) f32 {
            if (self.samples_remaining <= 0) return 0;
            self.samples_remaining -= 1;
            return self.amplitude;
        }
    };

    const OnePoleLowpass = struct {
        z: f32 = 0,
        a: f32 = 0.1,

        pub fn reset(self: *OnePoleLowpass) void {
            self.z = 0;
        }

        pub fn setCutoff(self: *OnePoleLowpass, cutoff_hz: f32, sr: f32) void {
            const c = limit(20, sr * 0.48, cutoff_hz);
            self.a = 1 - exp(-tau * c / sr);
        }

        pub fn process(self: *OnePoleLowpass, x: f32) f32 {
            self.z += self.a * (x - self.z);
            return self.z;
        }
    };

    const StateVariableLowpass = struct {
        low: f32 = 0,
        band: f32 = 0,
        f: f32 = 0.05,
        q: f32 = 0.7,

        pub fn reset(self: *StateVariableLowpass) void {
            self.low = 0;
            self.band = 0;
        }

        pub fn set(self: *StateVariableLowpass, cutoff_hz: f32, resonance: f32, sr: f32) void {
            const cutoff = limit(20, sr * 0.24, cutoff_hz);
            self.f = limit(0.001, 1.85, 2 * sin(pi * cutoff / sr));
            self.q = limit(0.05, 1.8, 1.3 - resonance * 1.15);
        }

        pub fn process(self: *StateVariableLowpass, x: f32) f32 {
            self.low += self.f * self.band;
            const high = x - self.low - self.q * self.band;
            self.band += self.f * high;
            self.low = limit(-8, 8, self.low);
            self.band = limit(-8, 8, self.band);
            return self.low;
        }
    };

    const AnalogSkinResonator = struct {
        low: f32 = 0,
        band: f32 = 0,
        frequency_hz: f32 = 80,
        resonance: f32 = 0.92,

        pub fn reset(self: *AnalogSkinResonator) void {
            self.low = 0;
            self.band = 0;
        }

        pub fn process(self: *AnalogSkinResonator, input: f32, sr: f32) f32 {
            const cutoff = limit(20, sr * 0.24, self.frequency_hz);
            const f = limit(0.001, 1.85, 2 * sin(pi * cutoff / sr));
            const q = limit(0.025, 1.4, 1 - self.resonance * 0.92);
            self.low += f * self.band;
            const high = input - self.low - q * self.band;
            self.band += f * high;
            self.low = limit(-8, 8, self.low);
            self.band = limit(-8, 8, self.band);
            return self.band;
        }
    };

    const DrumOscillator = struct {
        type_: DrumXOscType = .triangle,
        frequency_hz: f32 = 80,
        phase: f32 = 0,
        amplitude: f32 = 1,
        material_spread: f32 = 0,

        pub fn process(self: *DrumOscillator, sr: f32) f32 {
            self.phase += limit(1, sr * 0.45, self.frequency_hz) / sr;
            if (self.phase >= 1) self.phase -= @floor(self.phase);
            const two_pi: f32 = tau;
            const spread = clampUnit(self.material_spread);
            var out: f32 = 0;
            switch (self.type_) {
                .triangle => {
                    out = triangle(self.phase);
                },
                .sine => {
                    out = sin(two_pi * self.phase);
                },
                .folded_triangle => {
                    const tri = triangle(self.phase) * (1.2 + spread * 3.2);
                    out = asin(sin(tri * (pi / 2.0))) * (2.0 / pi);
                },
                .membrane_mode => {
                    out = sin(two_pi * self.phase) + 0.22 * sin(two_pi * (self.phase * 1.593 + spread * 0.07)) + 0.12 * sin(two_pi * (self.phase * 2.136 + spread * 0.13));
                    out *= 0.72;
                },
                .wood_mode => {
                    out = 0.72 * triangle(self.phase) + 0.22 * sin(two_pi * (self.phase * 2.756 + spread * 0.03)) + 0.1 * sin(two_pi * (self.phase * 5.404 + spread * 0.11));
                },
                .metal_mode => {
                    out = sin(two_pi * self.phase) + 0.38 * sin(two_pi * (self.phase * (2.71 + spread * 0.9))) + 0.24 * sin(two_pi * (self.phase * (5.39 + spread * 1.7)));
                    out *= 0.62;
                },
            }
            return out * self.amplitude;
        }

        pub fn resetPhase(self: *DrumOscillator, offset: f32) void {
            self.phase = offset - @floor(offset);
        }
    };
    sample_rate: f64 = 48000,
    inv_sample_rate: f32 = 1.0 / 48000.0,
    last_velocity: f32 = 0,
    last_analog_out: f32 = 0,
    params: DrumXParams = .{},
    main_envelope: DecayEnvelope = .{},
    attack_envelope: DecayEnvelope = .{},
    pitch_envelope: DecayEnvelope = .{},
    noise_envelope: DecayEnvelope = .{},
    overtone_envelope: DecayEnvelope = .{},
    trigger_pulse: TriggerPulse = .{},
    fundamental_osc: DrumOscillator = .{},
    overtone_osc_a: DrumOscillator = .{},
    overtone_osc_b: DrumOscillator = .{},
    noise_tone: OnePoleLowpass = .{},
    feedback_tone: OnePoleLowpass = .{},
    vcf: StateVariableLowpass = .{},
    analog_skin: AnalogSkinResonator = .{},
    rng: Random = .{ .seed = 1 },

    pub fn prepare(self: *DrumXVoice, sr: f64) void {
        self.sample_rate = sr;
        self.inv_sample_rate = 1 / @as(f32, @floatCast(sr));
        self.updateEnvelopeTimes();
        self.reset();
    }

    pub fn configure(self: *DrumXVoice, new_params: DrumXParams) void {
        self.params = new_params;
        setDrumXRoleDefaults(&self.params);
        self.updateOscillatorModel();
        self.updateEnvelopeTimes();
    }

    pub fn reset(self: *DrumXVoice) void {
        self.main_envelope.reset();
        self.attack_envelope.reset();
        self.pitch_envelope.reset();
        self.noise_envelope.reset();
        self.overtone_envelope.reset();
        self.trigger_pulse.reset();
        self.noise_tone.reset();
        self.feedback_tone.reset();
        self.vcf.reset();
        self.analog_skin.reset();
        self.fundamental_osc.resetPhase(0);
        self.overtone_osc_a.resetPhase(0.17);
        self.overtone_osc_b.resetPhase(0.41);
        self.last_velocity = 0;
        self.last_analog_out = 0;
    }

    pub fn trigger(self: *DrumXVoice, velocity: f32) void {
        if (!self.params.enabled or self.params.amount <= 0.0001) return;
        self.last_velocity = limit(0, 1, velocity);
        self.updateEnvelopeTimes();
        const hardness = clampUnit(self.params.hardness);
        const pulse_width_ms = lerp(4, 0.3, hardness);
        self.trigger_pulse.trigger(self.last_velocity, @as(f32, @floatCast(self.sample_rate)), pulse_width_ms);
        self.main_envelope.trigger(self.last_velocity);
        self.attack_envelope.trigger(self.last_velocity);
        self.pitch_envelope.trigger(self.last_velocity);
        self.noise_envelope.trigger(self.last_velocity);
        self.overtone_envelope.trigger(self.last_velocity);
        self.fundamental_osc.resetPhase(0);
        self.overtone_osc_a.resetPhase(0.17 + self.params.chaos * 0.03);
        self.overtone_osc_b.resetPhase(0.41 + self.params.chaos * 0.05);
    }

    pub fn process(self: *DrumXVoice) f32 {
        if (!self.params.enabled or self.params.amount <= 0.0001 or !self.isActive()) return 0;
        const main_env = self.main_envelope.process();
        const attack_env = self.attack_envelope.process();
        const pitch_env = self.pitch_envelope.process();
        const noise_env = self.noise_envelope.process();
        const overtone_env = self.overtone_envelope.process();
        const pulse = self.trigger_pulse.process();
        const density_scale = 1 / @sqrt(@max(0.1, self.params.density));
        const tension_scale = @sqrt(@max(0.1, self.params.tension));
        const size_scale = 1 / @max(0.1, self.params.size);
        const bend_ratio = exp2(pitch_env * self.params.pitch_bend_semitones / 12);
        const base = limit(20, @as(f32, @floatCast(self.sample_rate)) * 0.35, self.params.pitch_hz * density_scale * tension_scale * size_scale * bend_ratio);
        const spread = clampUnit(self.params.overtone_spread + self.params.chaos * 0.45);
        self.fundamental_osc.frequency_hz = base;
        self.overtone_osc_a.frequency_hz = base * @max(0.1, self.params.overtone_ratio_a + spread * 0.18);
        self.overtone_osc_b.frequency_hz = base * @max(0.1, self.params.overtone_ratio_b + spread * 0.31);
        self.fundamental_osc.material_spread = spread;
        self.overtone_osc_a.material_spread = spread;
        self.overtone_osc_b.material_spread = spread;
        const body = self.fundamental_osc.process(@as(f32, @floatCast(self.sample_rate))) * 0.75;
        const overtone = (self.overtone_osc_a.process(@as(f32, @floatCast(self.sample_rate))) + self.overtone_osc_b.process(@as(f32, @floatCast(self.sample_rate)))) * 0.5;
        const overtone_out = overtone * self.params.overtone_level * overtone_env;
        const white = self.rng.float() * 2 - 1;
        const noise_cutoff = lerp(500, 16000, clampUnit(self.params.noise_color));
        self.noise_tone.setCutoff(noise_cutoff, @as(f32, @floatCast(self.sample_rate)));
        const coloured_noise = self.noise_tone.process(white);
        const noise_out = coloured_noise * noise_env;
        const attack_out = coloured_noise * attack_env * self.params.attack_level;
        self.analog_skin.frequency_hz = base;
        self.analog_skin.resonance = limit(0.05, 0.985, 0.72 + self.params.analog_skin_amount * 0.22 - self.params.damping * 0.18 + self.params.tension * 0.025);
        self.feedback_tone.setCutoff(lerp(180, 4200, 1 - self.params.damping), @as(f32, @floatCast(self.sample_rate)));
        const feedback = tanh(self.feedback_tone.process(self.last_analog_out) * 2.4) * limit(0, 0.92, self.params.feedback);
        const skin_input = pulse + attack_out * 0.35 + noise_out * self.params.noise_balance * 0.22 + feedback;
        const analog_out = self.analog_skin.process(skin_input, @as(f32, @floatCast(self.sample_rate))) * limit(0, 1.5, self.params.analog_skin_amount);
        self.last_analog_out = analog_out;
        if (main_env < 1e-5 and !self.trigger_pulse.isActive()) self.last_analog_out *= 0.985;
        const noise_balance = clampUnit(self.params.noise_balance);
        const tonal = body + overtone_out + analog_out;
        const noisy = noise_out + attack_out;
        var mixed: f32 = tonal * (1 - noise_balance * 0.75) + noisy * noise_balance + attack_out * (0.22 + self.params.attack_level * 0.18);
        const drive = clampUnit(self.params.drive);
        mixed = softClip(mixed, drive * 0.75);
        const env_cutoff = self.params.filter_cutoff_hz * exp2(main_env * self.params.filter_env_amount * 1.7);
        const material_damped_cutoff = env_cutoff * lerp(1.15, 0.45, clampUnit(self.params.damping));
        self.vcf.set(material_damped_cutoff, self.params.filter_resonance, @as(f32, @floatCast(self.sample_rate)));
        var filtered: f32 = self.vcf.process(mixed);
        filtered = softClip(filtered, drive);
        return filtered * main_env * self.params.level * self.params.amount * 0.42;
    }

    pub fn isActive(self: *const DrumXVoice) bool {
        return self.params.enabled and self.params.amount > 0.0001 and (self.main_envelope.isActive() or self.attack_envelope.isActive() or self.noise_envelope.isActive() or self.overtone_envelope.isActive() or self.trigger_pulse.isActive() or @abs(self.last_analog_out) > 1e-5);
    }

    pub fn updateOscillatorModel(self: *DrumXVoice) void {
        self.fundamental_osc.amplitude = 1;
        self.overtone_osc_a.amplitude = 1;
        self.overtone_osc_b.amplitude = 1;
        switch (self.params.material) {
            .wood => {
                self.fundamental_osc.type_ = .wood_mode;
                self.overtone_osc_a.type_ = .wood_mode;
                self.overtone_osc_b.type_ = .folded_triangle;
            },
            .metal, .glass, .ceramic => {
                self.fundamental_osc.type_ = .metal_mode;
                self.overtone_osc_a.type_ = .metal_mode;
                self.overtone_osc_b.type_ = .folded_triangle;
            },
            .skin => {
                self.fundamental_osc.type_ = .membrane_mode;
                self.overtone_osc_a.type_ = .triangle;
                self.overtone_osc_b.type_ = .sine;
            },
            .plastic, .stone => {
                self.fundamental_osc.type_ = .folded_triangle;
                self.overtone_osc_a.type_ = .triangle;
                self.overtone_osc_b.type_ = .sine;
            },
        }
        if (self.params.resonator == .wood_bar) {
            self.fundamental_osc.type_ = .wood_mode;
        } else if (self.params.resonator == .metal_plate) {
            self.fundamental_osc.type_ = .metal_mode;
        } else if (self.params.resonator == .membrane) self.fundamental_osc.type_ = .membrane_mode;
    }

    pub fn updateEnvelopeTimes(self: *DrumXVoice) void {
        const sr = @as(f32, @floatCast(self.sample_rate));
        const damping = clampUnit(self.params.damping);
        const hardness = clampUnit(self.params.hardness);
        self.main_envelope.set(self.params.decay_sec * lerp(1.2, 0.45, damping), sr, 1 + damping * 0.65);
        self.attack_envelope.set(self.params.attack_decay_sec * lerp(1.4, 0.6, hardness), sr, 0.65);
        self.pitch_envelope.set(self.params.pitch_decay_sec, sr, 0.75);
        self.noise_envelope.set(self.params.noise_decay_sec * lerp(1.25, 0.5, hardness), sr, 0.9);
        self.overtone_envelope.set(self.params.overtone_decay_sec * lerp(1.25, 0.5, damping), sr, 1.15);
    }
};

pub const DrumVoiceConfig = struct {
    resonator_type: ResonatorType = .membrane,
    material_preset: MaterialPreset = .skin,
    exciter_type: ExciterType = .stick,
    density: f32 = 0.45,
    stiffness: f32 = 0.2,
    damping: f32 = 0.45,
    tension: f32 = 1,
    thickness: f32 = 1,
    size: f32 = 1,
    hollow: f32 = 0.5,
    edge_clamp: f32 = 0.2,
    hardness: f32 = 0.7,
    strike_x: f32 = 0.5,
    strike_y: f32 = 0.5,
    chaos: f32 = 0,
    base_freq: f32 = 60,
    pitch_env: f32 = 12,
    pitch_decay: f32 = 0.08,
    body_amt: f32 = 0.3,
    noise_amt: f32 = 0.1,
    decay_scale: f32 = 1,
    volume: f32 = 0.8,
    pan: f32 = 0,
    drum_x: DrumXParams = .{},
};

pub const DrumVoice = struct {
    sample_rate: f64 = 48000,
    active_note: i32 = -1,
    config: DrumVoiceConfig = .{},
    body_res: ModalResonator = .{},
    drum_x_voice: DrumXVoice = .{},
    pitch_scale: f32 = 1,
    pitch_env_amount: f32 = 0,
    pitch_env_coeff: f32 = 1,
    noise_level: f32 = 0,
    noise_coeff: f32 = 1,
    click_level: f32 = 0,
    click_coeff: f32 = 1,
    click_phase: f32 = 0,
    click_freq: f32 = 3500,
    rng: Random = .{ .seed = 1 },

    pub fn getMidiNote(self: *const DrumVoice) i32 {
        return self.active_note;
    }

    pub fn prepare(self: *DrumVoice, sr: f64) void {
        self.sample_rate = sr;
        self.body_res.prepare(sr);
        self.drum_x_voice.prepare(sr);
    }

    pub fn configure(self: *DrumVoice, new_cfg: DrumVoiceConfig) void {
        if (!self.needsRebuild(new_cfg)) {
            self.updateLiveConfig(new_cfg);
            return;
        }
        self.config = new_cfg;
        self.rebuildResonator();
        self.drum_x_voice.configure(self.config.drum_x);
    }

    pub fn reset(self: *DrumVoice) void {
        self.active_note = -1;
        self.pitch_scale = 1;
        self.pitch_env_amount = 0;
        self.pitch_env_coeff = 1;
        self.noise_level = 0;
        self.click_level = 0;
        self.click_phase = 0;
        self.body_res.silence();
        self.drum_x_voice.reset();
    }

    pub fn strike(self: *DrumVoice, midi_note: i32, velocity: f32) void {
        self.active_note = midi_note;
        const exciter = makeExciterProfile(self.config.exciter_type);
        const effective_hardness = clampUnit(self.config.hardness * exciter.hardness_scale + exciter.hardness_bias);
        const semi_drop = self.config.pitch_env;
        const pitch_ratio = exp2(semi_drop / 12);
        self.pitch_env_amount = pitch_ratio - 1;
        self.pitch_scale = 1 + self.pitch_env_amount;
        self.pitch_env_coeff = exp(-1 / (self.config.pitch_decay * @as(f32, @floatCast(self.sample_rate))));
        self.noise_level = (self.config.noise_amt * exciter.noise_gain + exciter.noise_floor) * velocity;
        self.noise_coeff = exp(-1 / (exciter.noise_decay_sec * @as(f32, @floatCast(self.sample_rate))));
        self.click_freq = (1600 + effective_hardness * 5200) * exciter.click_freq_scale;
        self.click_level = effective_hardness * velocity * exciter.click_gain;
        self.click_coeff = exp(-1 / (exciter.click_decay_sec * @as(f32, @floatCast(self.sample_rate))));
        self.click_phase = 0;
        var e: Excitation = .{};
        e.velocity = limit(0, 1.5, velocity * exciter.modal_gain);
        e.hardness = effective_hardness;
        e.x = self.config.strike_x;
        e.y = self.config.strike_y;
        self.body_res.strike(e);
        self.drum_x_voice.trigger(velocity);
    }

    pub fn process(self: *DrumVoice, out_l: *f32, out_r: *f32) void {
        if (!self.isActive()) return;
        self.pitch_env_amount *= self.pitch_env_coeff;
        self.pitch_scale = 1 + self.pitch_env_amount;
        var res_l: f32 = 0;
        var res_r: f32 = 0;
        self.body_res.process(&res_l, &res_r, self.pitch_scale);
        const noise_sample = (self.rng.float() * 2 - 1) * self.noise_level;
        self.noise_level *= self.noise_coeff;
        self.click_phase += tau * self.click_freq / @as(f32, @floatCast(self.sample_rate));
        const click_sample = sin(self.click_phase) * self.click_level;
        self.click_level *= self.click_coeff;
        const mono_noise = noise_sample * 0.65 + click_sample * 0.45;
        const body_gain = 0.25 + limit(0, 1, self.config.body_amt) * 1.25;
        const drum_x_amount = limit(0, 1, self.config.drum_x.amount);
        const modal_amount = limit(0, 1.5, self.config.drum_x.modal_skin_amount);
        const drum_x = self.drum_x_voice.process();
        const transient_trim = 1 - drum_x_amount * 0.45;
        const mix_l = res_l * body_gain * modal_amount + mono_noise * transient_trim + drum_x;
        const mix_r = res_r * body_gain * modal_amount + mono_noise * transient_trim + drum_x;
        const pan_l = @sqrt(@max(0.5 - self.config.pan * 0.5, 0));
        const pan_r = @sqrt(@max(0.5 + self.config.pan * 0.5, 0));
        out_l.* += mix_l * pan_l * self.config.volume;
        out_r.* += mix_r * pan_r * self.config.volume;
    }

    pub fn isActive(self: *const DrumVoice) bool {
        return self.active_note >= 0 and (self.body_res.isActive() or self.drum_x_voice.isActive() or self.noise_level > 1e-6 or self.click_level > 1e-6);
    }

    pub fn updateLiveConfig(self: *DrumVoice, new_cfg: DrumVoiceConfig) void {
        self.config.volume = new_cfg.volume;
        self.config.pan = new_cfg.pan;
        self.config.hardness = new_cfg.hardness;
        self.config.strike_x = new_cfg.strike_x;
        self.config.strike_y = new_cfg.strike_y;
        self.config.noise_amt = new_cfg.noise_amt;
        self.config.pitch_env = new_cfg.pitch_env;
        self.config.pitch_decay = new_cfg.pitch_decay;
        self.config.body_amt = new_cfg.body_amt;
        self.config.decay_scale = new_cfg.decay_scale;
        self.config.exciter_type = new_cfg.exciter_type;
        self.config.drum_x = new_cfg.drum_x;
        self.drum_x_voice.configure(self.config.drum_x);
    }

    pub fn needsRebuild(self: *const DrumVoice, n: DrumVoiceConfig) bool {
        return n.resonator_type != self.config.resonator_type or n.material_preset != self.config.material_preset or @abs(n.density - self.config.density) > 0.002 or @abs(n.stiffness - self.config.stiffness) > 0.002 or @abs(n.damping - self.config.damping) > 0.002 or @abs(n.tension - self.config.tension) > 0.002 or @abs(n.thickness - self.config.thickness) > 0.002 or @abs(n.size - self.config.size) > 0.002 or @abs(n.edge_clamp - self.config.edge_clamp) > 0.002 or @abs(n.base_freq - self.config.base_freq) > 0.5 or @abs(n.decay_scale - self.config.decay_scale) > 0.005 or @abs(n.chaos - self.config.chaos) > 0.005;
    }

    pub fn rebuildResonator(self: *DrumVoice) void {
        const mat = makeEffectiveMaterial(self.config);
        var geo: Geometry = .{};
        geo.size = self.config.size;
        geo.thickness = self.config.thickness;
        geo.hollow = self.config.hollow;
        geo.tension = self.config.tension;
        geo.edge_clamp = self.config.edge_clamp;
        self.body_res.configure(self.config.resonator_type, mat, geo, self.config.base_freq, self.config.decay_scale, self.config.chaos);
    }
};

pub fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

pub fn softClip(x: f32, drive: f32) f32 {
    const gain = 1 + clampUnit(drive) * 5;
    const norm = tanh(gain);
    return if (norm > 0) tanh(x * gain) / norm else x;
}

pub fn triangle(phase: f32) f32 {
    return 4 * @abs(phase - 0.5) - 1;
}

pub fn defaultRatios(role: DrumXVoiceRole) [2]f32 {
    switch (role) {
        .kick => return .{ 1.52, 2.18 },
        .snare => return .{ 1.89, 3.31 },
        .tom => return .{ 1.62, 2.47 },
        .metal => return .{ 2.71, 5.39 },
        .cymbal => return .{ 2.76, 5.4 },
    }
}

pub fn setDrumXRoleDefaults(p: *DrumXParams) void {
    const ratios = defaultRatios(p.role);
    const ratio_a = ratios[0];
    const ratio_b = ratios[1];
    p.overtone_ratio_a = if (p.overtone_ratio_a > 0) p.overtone_ratio_a else ratio_a;
    p.overtone_ratio_b = if (p.overtone_ratio_b > 0) p.overtone_ratio_b else ratio_b;
    switch (p.role) {
        .kick => {
            p.pitch_hz = limit(30, 120, p.pitch_hz);
            p.decay_sec = limit(0.08, 2.5, p.decay_sec);
            p.noise_color = limit(0.15, 0.65, p.noise_color);
        },
        .snare => {
            p.decay_sec = limit(0.05, 1.4, p.decay_sec);
            p.noise_balance = @max(p.noise_balance, 0.22);
            p.noise_color = @max(p.noise_color, 0.55);
        },
        .tom => {
            p.decay_sec = limit(0.08, 2.5, p.decay_sec);
            p.noise_balance = @min(p.noise_balance, 0.45);
        },
        .metal => {
            p.overtone_spread = @max(p.overtone_spread, 0.25);
            p.filter_cutoff_hz = @max(p.filter_cutoff_hz, 5000);
        },
        .cymbal => {
            p.noise_balance = @max(p.noise_balance, 0.35);
            p.overtone_spread = @max(p.overtone_spread, 0.45);
            p.filter_cutoff_hz = @max(p.filter_cutoff_hz, 7000);
        },
    }
}

pub fn makeEffectiveMaterial(config: DrumVoiceConfig) Material {
    var mat: Material = makeMaterial(config.material_preset);
    mat.density = limit(0.05, 2.5, mat.density * (0.55 + limit(0, 2, config.density)));
    mat.stiffness = limit(0.02, 1.4, mat.stiffness * (0.65 + clampUnit(config.stiffness) * 1.1));
    mat.damping = limit(0.02, 0.98, mat.damping * (0.45 + clampUnit(config.damping) * 1.25));
    mat.surface_hardness = clampUnit(mat.surface_hardness * 0.42 + config.hardness * 0.58);
    mat.roughness = clampUnit(mat.roughness * (0.75 + config.noise_amt * 0.65 + config.chaos * 0.35));
    switch (config.resonator_type) {
        .membrane => {
            mat.metallic = @min(mat.metallic, 0.2);
            mat.anisotropy *= 0.65;
        },
        .wood_bar => {
            mat.anisotropy = @max(mat.anisotropy, 0.7);
            mat.metallic = @min(mat.metallic, 0.2);
            mat.damping = limit(0.06, 0.98, mat.damping * 1.08);
        },
        .metal_plate => {
            mat.metallic = @max(mat.metallic, 0.78);
            mat.anisotropy = @min(mat.anisotropy, 0.22);
            mat.damping = limit(0.02, 0.98, mat.damping * 0.72);
        },
        .hybrid => {
            mat.metallic = @max(mat.metallic, 0.45);
            mat.anisotropy = @max(mat.anisotropy, 0.35);
        },
    }
    return mat;
}
