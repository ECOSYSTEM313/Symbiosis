//! BUTTERFLY NEST, 28 drums in one: struck objects, a plucked string, a bongo,
//! and the circuits of several families of drum machines.
//! Ported from github.com/deastrobooking/BUTTERFLY_NEST without its output
//! filter. It calculates in 32 bits, as the original does.
const math = @import("nest/math.zig");
const analog = @import("nest/analog.zig");
const buchla = @import("nest/buchla.zig");
const detroit = @import("nest/detroit.zig");
const electro = @import("nest/electro.zig");
const la = @import("nest/la.zig");
const parts = @import("nest/parts.zig");
const physical = @import("nest/physical.zig");
const pluck = @import("nest/pluck.zig");
const quantum = @import("nest/quantum.zig");
const limit = math.limit;
const pow = math.pow;
const exp2 = math.exp2;
const clampUnit = parts.clampUnit;
const KarplusParams = pluck.KarplusParams;
const KarplusStrong = pluck.KarplusStrong;
const AnalogKickVoice = analog.AnalogKickVoice;
const AnalogSnareVoice = analog.AnalogSnareVoice;
const AnalogClapVoice = analog.AnalogClapVoice;
const AnalogHiHatVoice = analog.AnalogHiHatVoice;
const AnalogCymbalVoice = analog.AnalogCymbalVoice;
const ElectroBass606Voice = electro.ElectroBass606Voice;
const ElectroSnare606Voice = electro.ElectroSnare606Voice;
const ElectroHat606Voice = electro.ElectroHat606Voice;
const ElectroCymbal606Voice = electro.ElectroCymbal606Voice;
const LAPowerSupplyModel = la.LAPowerSupplyModel;
const LABassVoice = la.LABassVoice;
const LASnareVoice = la.LASnareVoice;
const LAHatVoice = la.LAHatVoice;
const LACymbalVoice = la.LACymbalVoice;
const QuantumMode = quantum.QuantumMode;
const QuantumDrumVoice = quantum.QuantumDrumVoice;
const DetroitPowerGridModel = detroit.DetroitPowerGridModel;
const DetroitMode = detroit.DetroitMode;
const DetroitKitVoice = detroit.DetroitKitVoice;
const BuchlaVactrolBongoVoice = buchla.BuchlaVactrolBongoVoice;
const ResonatorType = physical.ResonatorType;
const MaterialPreset = physical.MaterialPreset;
const ExciterType = physical.ExciterType;
const makeMaterial = physical.makeMaterial;
const DrumXVoiceRole = physical.DrumXVoiceRole;
const DrumVoiceConfig = physical.DrumVoiceConfig;
const DrumVoice = physical.DrumVoice;
const setDrumXRoleDefaults = physical.setDrumXRoleDefaults;
const Control = @import("control.zig");
const share = Control.share;
const Self = @This();

pub const DrumVoiceModel = enum(i32) { physical, analog_kick, karplus_strong, analog_snare, analog_clap, analog_hi_hat, analog_cymbal, electro_bass, electro_snare, electro_hi_hat, electro_cymbal, la_bass, la_snare, la_hi_hat, la_cymbal, qds_singularity_kick, qds_quantum_snare, qds_dark_matter_hat, qds_string_theory_tom, qds_entangled_clap, qds_event_horizon_cymbal, detroit_kick, detroit_snare, detroit_hat, detroit_clap, detroit_tom, detroit_ride, buchla_vactrol_bongo, count };

fn isQDSModel(model: DrumVoiceModel) bool {
    return model == .qds_singularity_kick or model == .qds_quantum_snare or model == .qds_dark_matter_hat or model == .qds_string_theory_tom or model == .qds_entangled_clap or model == .qds_event_horizon_cymbal;
}

fn isDetroitModel(model: DrumVoiceModel) bool {
    return model == .detroit_kick or model == .detroit_snare or model == .detroit_hat or model == .detroit_clap or model == .detroit_tom or model == .detroit_ride;
}

pub const Parameters = struct {
    model: DrumVoiceModel = .analog_kick,
    resonator: ResonatorType = .membrane,
    material: MaterialPreset = .skin,
    exciter: ExciterType = .stick,
    base_freq: f32 = 60,
    pitch_env: f32 = 12,
    pitch_decay: f32 = 0.08,
    decay: f32 = 1,
    body: f32 = 0.72,
    noise: f32 = 0.18,
    hardness: f32 = 0.68,
    tone: f32 = 0.58,
    drive: f32 = 0.32,
    chaos: f32 = 0,
    pan: f32 = 0,
    output: f32 = 0.82,
    filter_resonance: f32 = 0.1,
    filter_env: f32 = 0,
};
/// The knobs, in the order of the original.
pub const controls = [_]Control{
    .{ .field = "model", .name = "MODEL", .labels = &.{ "Physical", "Kick", "String", "Snare", "Clap", "Hat", "Cymbal", "606 Bass", "606 Snare", "606 Hat", "606 Cymb", "LA Bass", "LA Snare", "LA Hat", "LA Cymb", "Q Kick", "Q Snare", "Q Hat", "Q Tom", "Q Clap", "Q Cymb", "Det Kick", "Det Snare", "Det Hat", "Det Clap", "Det Tom", "Det Ride", "Bongo" }, .initial = 1 },
    .{ .field = "resonator", .name = "OBJECT", .labels = &.{ "Head", "Bar", "Plate", "Hybrid" }, .initial = 0 },
    .{ .field = "material", .name = "MATERIAL", .labels = &.{ "Wood", "Metal", "Skin", "Glass", "Plastic", "Stone", "Ceramic" }, .initial = 2 },
    .{ .field = "exciter", .name = "STRIKER", .labels = &.{ "Stick", "Mallet", "Finger", "Brush", "Noise" }, .initial = 0 },
    .{ .field = "base_freq", .name = "TUNE", .min = 20, .max = 2600, .initial = 60, .per = 1, .log = true },
    .{ .field = "pitch_env", .name = "DROP", .min = 0, .max = 48, .initial = 12, .per = 1 },
    .{ .field = "pitch_decay", .name = "DROP DEC", .min = 5, .max = 1200, .initial = 80, .per = 1000, .log = true },
    .{ .field = "decay", .name = "DECAY", .min = 5, .max = 800, .initial = 100, .digits = 2, .log = true },
    share("body", "BODY", 72),
    share("noise", "NOISE", 18),
    share("hardness", "HARD", 68),
    share("tone", "TONE", 58),
    share("drive", "DRIVE", 32),
    share("chaos", "CHAOS", 0),
    share("filter_resonance", "RESO", 10),
    .{ .field = "filter_env", .name = "FILT ENV", .min = -100, .max = 100, .initial = 0 },
};

const StereoSample = struct {
    left: f32 = 0,
    right: f32 = 0,
};
sample_rate: f64 = 48000,
parameters: Parameters = .{},
active_model: DrumVoiceModel = .count,
physical_voice: DrumVoice = .{},
analog_kick: AnalogKickVoice = .{},
analog_snare: AnalogSnareVoice = .{},
analog_clap: AnalogClapVoice = .{},
analog_hat: AnalogHiHatVoice = .{},
analog_cymbal: AnalogCymbalVoice = .{},
electro_bass: ElectroBass606Voice = .{},
electro_snare: ElectroSnare606Voice = .{},
electro_hat: ElectroHat606Voice = .{},
electro_cymbal: ElectroCymbal606Voice = .{},
la_bass: LABassVoice = .{},
la_snare: LASnareVoice = .{},
la_hat: LAHatVoice = .{},
la_cymbal: LACymbalVoice = .{},
la_supply: LAPowerSupplyModel = .{},
qds_voice: QuantumDrumVoice = .{},
detroit_voice: DetroitKitVoice = .{},
detroit_grid: DetroitPowerGridModel = .{},
buchla_bongo: BuchlaVactrolBongoVoice = .{},
karplus: KarplusStrong = .{},
karplus_params: KarplusParams = .{},

pub fn prepare(self: *Self, new_sample_rate: f64) void {
    self.sample_rate = if (new_sample_rate > 0) new_sample_rate else 48000;
    self.physical_voice.prepare(self.sample_rate);
    self.analog_kick.prepare(self.sample_rate);
    self.analog_snare.prepare(self.sample_rate);
    self.analog_clap.prepare(self.sample_rate);
    self.analog_hat.prepare(self.sample_rate);
    self.analog_cymbal.prepare(self.sample_rate);
    self.electro_bass.prepare(self.sample_rate);
    self.electro_snare.prepare(self.sample_rate);
    self.electro_hat.prepare(self.sample_rate);
    self.electro_cymbal.prepare(self.sample_rate);
    self.la_bass.prepare(self.sample_rate);
    self.la_snare.prepare(self.sample_rate);
    self.la_hat.prepare(self.sample_rate);
    self.la_cymbal.prepare(self.sample_rate);
    self.la_supply.prepare(self.sample_rate);
    self.qds_voice.prepare(self.sample_rate);
    self.detroit_voice.prepare(self.sample_rate);
    self.detroit_grid.prepare(self.sample_rate);
    self.buchla_bongo.prepare(self.sample_rate);
    self.karplus.prepare(self.sample_rate);
    self.reset();
    self.setParameters(self.parameters);
}

pub fn reset(self: *Self) void {
    self.physical_voice.reset();
    self.analog_kick.reset();
    self.analog_snare.reset();
    self.analog_clap.reset();
    self.analog_hat.reset();
    self.analog_cymbal.reset();
    self.electro_bass.reset();
    self.electro_snare.reset();
    self.electro_hat.reset();
    self.electro_cymbal.reset();
    self.la_bass.reset();
    self.la_snare.reset();
    self.la_hat.reset();
    self.la_cymbal.reset();
    self.la_supply.reset();
    self.qds_voice.reset();
    self.detroit_voice.reset();
    self.detroit_grid.reset();
    self.buchla_bongo.reset();
    self.karplus.reset();
}

pub fn setParameters(self: *Self, new_parameters: Parameters) void {
    const new_model = new_parameters.model;
    const model_changed = self.active_model != new_model;
    self.parameters = new_parameters;
    if (model_changed) {
        self.reset();
        self.active_model = new_model;
    }
    self.configureActiveVoice();
}

pub fn trigger(self: *Self, velocity: f32) void {
    const v = clampUnit(velocity);
    self.configureActiveVoice();
    const cfg = self.makeDrumConfig();
    const accent = clampUnit(cfg.hardness * 0.6 + cfg.drum_x.attack_level * 0.4);
    if (self.parameters.model == .analog_kick) {
        self.analog_kick.trigger(v);
    } else if (self.parameters.model == .analog_snare) {
        self.analog_snare.trigger(v);
    } else if (self.parameters.model == .analog_clap) {
        self.analog_clap.trigger(v);
    } else if (self.parameters.model == .analog_hi_hat) {
        self.analog_hat.trigger(v);
    } else if (self.parameters.model == .analog_cymbal) {
        self.analog_cymbal.trigger(v);
    } else if (self.parameters.model == .electro_bass) {
        self.electro_bass.trigger(v, accent);
    } else if (self.parameters.model == .electro_snare) {
        self.electro_snare.trigger(v, accent);
    } else if (self.parameters.model == .electro_hi_hat) {
        self.electro_hat.trigger(v, accent);
    } else if (self.parameters.model == .electro_cymbal) {
        self.electro_cymbal.trigger(v, accent);
    } else if (self.parameters.model == .la_bass) {
        self.la_bass.trigger(v, accent);
    } else if (self.parameters.model == .la_snare) {
        self.la_snare.trigger(v, accent);
    } else if (self.parameters.model == .la_hi_hat) {
        self.la_hat.trigger(v, accent);
    } else if (self.parameters.model == .la_cymbal) {
        self.la_cymbal.trigger(v, accent);
    } else if (isQDSModel(self.parameters.model)) {
        self.qds_voice.trigger(v, accent);
    } else if (isDetroitModel(self.parameters.model)) {
        self.detroit_grid.addCurrentDraw(v * (0.2 + self.parameters.drive * 0.45 + self.parameters.chaos * 0.25));
        self.detroit_voice.setGridState(self.detroit_grid.getVoltageScale(), self.detroit_grid.getHeat());
        self.detroit_voice.trigger(v, accent);
    } else if (self.parameters.model == .buchla_vactrol_bongo) {
        self.buchla_bongo.trigger(v, accent);
    } else if (self.parameters.model == .karplus_strong) {
        self.karplus.pluck(v, self.karplus_params);
    } else {
        self.physical_voice.strike(60, v);
    }
}
/// The original never asks. The voices know.
pub fn isActive(self: *const Self) bool {
    return switch (self.parameters.model) {
        .physical => self.physical_voice.isActive(),
        .analog_kick => self.analog_kick.isActive(),
        .karplus_strong => self.karplus.isActive(),
        .analog_snare => self.analog_snare.isActive(),
        .analog_clap => self.analog_clap.isActive(),
        .analog_hi_hat => self.analog_hat.isActive(),
        .analog_cymbal => self.analog_cymbal.isActive(),
        .electro_bass => self.electro_bass.isActive(),
        .electro_snare => self.electro_snare.isActive(),
        .electro_hi_hat => self.electro_hat.isActive(),
        .electro_cymbal => self.electro_cymbal.isActive(),
        .la_bass => self.la_bass.isActive(),
        .la_snare => self.la_snare.isActive(),
        .la_hi_hat => self.la_hat.isActive(),
        .la_cymbal => self.la_cymbal.isActive(),
        .buchla_vactrol_bongo => self.buchla_bongo.isActive(),
        .count => false,
        else => if (isQDSModel(self.parameters.model)) self.qds_voice.isActive() else self.detroit_voice.isActive(),
    };
}

pub fn next(self: *Self) StereoSample {
    if (self.parameters.model == .physical) {
        var sample: StereoSample = .{};
        self.physical_voice.process(&sample.left, &sample.right);
        return sample;
    }
    const sample = self.panMono(self.renderActiveVoice());
    return sample;
}

fn makeDrumConfig(self: *const Self) DrumVoiceConfig {
    var cfg: DrumVoiceConfig = .{};
    cfg.resonator_type = self.parameters.resonator;
    cfg.material_preset = self.parameters.material;
    cfg.exciter_type = self.parameters.exciter;
    const mat = makeMaterial(self.parameters.material);
    const body = clampUnit(self.parameters.body);
    const tone = clampUnit(self.parameters.tone);
    const decay = limit(0.05, 8, self.parameters.decay);
    const drive = clampUnit(self.parameters.drive);
    const noise = clampUnit(self.parameters.noise);
    const hardness = clampUnit(self.parameters.hardness);
    const chaos = clampUnit(self.parameters.chaos);
    const metal = resonatorMetalBias(self.parameters.resonator);
    cfg.density = limit(0.05, 2.5, mat.density * (0.72 + body * 0.56));
    cfg.stiffness = limit(0.02, 1.4, mat.stiffness * 0.7 + tone * 0.44 + metal * 0.18);
    cfg.damping = limit(0.02, 0.98, mat.damping * (1.18 - @min(decay, 2.5) * 0.12));
    cfg.tension = limit(0.1, 2, 0.58 + tone * 0.74 + hardness * 0.26);
    cfg.thickness = limit(0.1, 3, 0.55 + body * 0.92 + mat.density * 0.16);
    cfg.size = limit(0.18, 2.8, @sqrt(60 / limit(20, 2600, self.parameters.base_freq)) * (0.76 + body * 0.4));
    cfg.hollow = limit(0, 1, body * 0.78 + chaos * 0.14);
    cfg.edge_clamp = limit(0, 1, 0.16 + (1 - @min(decay, 2) * 0.4) * 0.34);
    cfg.hardness = hardness;
    cfg.strike_x = limit(0.05, 0.95, 0.5 + (chaos - 0.5) * 0.18);
    cfg.strike_y = limit(0.05, 0.95, 0.5 - (chaos - 0.5) * 0.12);
    cfg.chaos = chaos;
    cfg.base_freq = limit(20, 2600, self.parameters.base_freq);
    cfg.pitch_env = limit(0, 48, self.parameters.pitch_env);
    cfg.pitch_decay = limit(0.005, 1.2, self.parameters.pitch_decay);
    cfg.body_amt = body;
    cfg.noise_amt = noise;
    cfg.decay_scale = decay;
    cfg.volume = limit(0, 1.5, self.parameters.output);
    cfg.pan = limit(-1, 1, self.parameters.pan);
    cfg.drum_x.role = roleForModel(self.parameters.model);
    setDrumXRoleDefaults(&cfg.drum_x);
    cfg.drum_x.material = cfg.material_preset;
    cfg.drum_x.resonator = cfg.resonator_type;
    cfg.drum_x.pitch_hz = cfg.base_freq;
    cfg.drum_x.decay_sec = decay * 0.36;
    cfg.drum_x.pitch_bend_semitones = cfg.pitch_env;
    cfg.drum_x.pitch_decay_sec = cfg.pitch_decay;
    cfg.drum_x.noise_balance = noise;
    cfg.drum_x.overtone_level = tone;
    cfg.drum_x.attack_level = hardness;
    cfg.drum_x.filter_cutoff_hz = toneHz(tone, 550, 18000);
    cfg.drum_x.level = cfg.volume;
    cfg.drum_x.amount = limit(0, 1, 0.2 + body * 0.34 + drive * 0.26);
    cfg.drum_x.modal_skin_amount = limit(0, 1.5, 0.38 + body * 0.82);
    cfg.drum_x.analog_skin_amount = limit(0, 1.5, 0.2 + drive * 0.48 + noise * 0.16);
    cfg.drum_x.drive = drive;
    cfg.drum_x.feedback = limit(0, 1, chaos * 0.45 + body * 0.08);
    cfg.drum_x.filter_resonance = clampUnit(self.parameters.filter_resonance);
    cfg.drum_x.filter_env_amount = limit(-1, 1, self.parameters.filter_env);
    cfg.drum_x.size = cfg.size;
    cfg.drum_x.density = cfg.density;
    cfg.drum_x.damping = cfg.damping;
    cfg.drum_x.tension = cfg.tension;
    cfg.drum_x.hardness = hardness;
    cfg.drum_x.chaos = chaos;
    cfg.drum_x.attack_decay_sec = limit(0.001, 0.08, 0.002 + (1 - hardness) * 0.018);
    cfg.drum_x.noise_decay_sec = limit(0.006, 1.2, 0.02 + decay * @as(f32, if (isCymbalish(self.parameters.model)) 0.18 else 0.055));
    cfg.drum_x.noise_color = tone;
    return cfg;
}

fn configureActiveVoice(self: *Self) void {
    const cfg = self.makeDrumConfig();
    if (self.parameters.model == .analog_kick) {
        self.configureAnalogKick(cfg);
    } else if (self.parameters.model == .analog_snare) {
        self.configureAnalogSnare(cfg);
    } else if (self.parameters.model == .analog_clap) {
        self.configureAnalogClap(cfg);
    } else if (self.parameters.model == .analog_hi_hat) {
        self.configureAnalogHat(cfg);
    } else if (self.parameters.model == .analog_cymbal) {
        self.configureAnalogCymbal(cfg);
    } else if (self.parameters.model == .electro_bass) {
        self.configureElectroBass(cfg);
    } else if (self.parameters.model == .electro_snare) {
        self.configureElectroSnare(cfg);
    } else if (self.parameters.model == .electro_hi_hat) {
        self.configureElectroHat(cfg);
    } else if (self.parameters.model == .electro_cymbal) {
        self.configureElectroCymbal(cfg);
    } else if (self.parameters.model == .la_bass) {
        self.configureLABass(cfg);
    } else if (self.parameters.model == .la_snare) {
        self.configureLASnare(cfg);
    } else if (self.parameters.model == .la_hi_hat) {
        self.configureLAHat(cfg);
    } else if (self.parameters.model == .la_cymbal) {
        self.configureLACymbal(cfg);
    } else if (isQDSModel(self.parameters.model)) {
        self.configureQDS(self.parameters.model, cfg);
    } else if (isDetroitModel(self.parameters.model)) {
        self.configureDetroit(self.parameters.model, cfg);
    } else if (self.parameters.model == .buchla_vactrol_bongo) {
        self.configureBuchla(cfg);
    } else if (self.parameters.model == .karplus_strong) {
        self.configureKarplus(cfg);
    } else {
        self.physical_voice.configure(cfg);
    }
}

fn renderActiveVoice(self: *Self) f32 {
    if (self.parameters.model == .analog_kick) return self.analog_kick.processSample();
    if (self.parameters.model == .analog_snare) return self.analog_snare.processSample();
    if (self.parameters.model == .analog_clap) return self.analog_clap.processSample();
    if (self.parameters.model == .analog_hi_hat) return self.analog_hat.processSample();
    if (self.parameters.model == .analog_cymbal) return self.analog_cymbal.processSample();
    if (self.parameters.model == .electro_bass) return self.electro_bass.processSample();
    if (self.parameters.model == .electro_snare) return self.electro_snare.processSample();
    if (self.parameters.model == .electro_hi_hat) return self.electro_hat.processSample();
    if (self.parameters.model == .electro_cymbal) return self.electro_cymbal.processSample();
    if (self.parameters.model == .la_bass) {
        self.la_bass.setSupplyScale(self.la_supply.getScale());
        const out = self.la_bass.processSample();
        self.la_supply.addCurrentDraw(@abs(out) * 0.3);
        self.la_supply.update();
        return out;
    }
    if (self.parameters.model == .la_snare) {
        self.la_snare.setSupplyScale(self.la_supply.getScale());
        const out = self.la_snare.processSample();
        self.la_supply.addCurrentDraw(@abs(out) * 0.22);
        self.la_supply.update();
        return out;
    }
    if (self.parameters.model == .la_hi_hat) {
        self.la_hat.setSupplyScale(self.la_supply.getScale());
        const out = self.la_hat.processSample();
        self.la_supply.addCurrentDraw(@abs(out) * 0.12);
        self.la_supply.update();
        return out;
    }
    if (self.parameters.model == .la_cymbal) {
        self.la_cymbal.setSupplyScale(self.la_supply.getScale());
        const out = self.la_cymbal.processSample();
        self.la_supply.addCurrentDraw(@abs(out) * 0.16);
        self.la_supply.update();
        return out;
    }
    if (isQDSModel(self.parameters.model)) return self.qds_voice.processSample();
    if (isDetroitModel(self.parameters.model)) {
        self.detroit_voice.setGridState(self.detroit_grid.getVoltageScale(), self.detroit_grid.getHeat());
        const out = self.detroit_voice.processSample();
        self.detroit_grid.addCurrentDraw(@abs(out) * 0.26);
        self.detroit_grid.update();
        return out;
    }
    if (self.parameters.model == .buchla_vactrol_bongo) return self.buchla_bongo.processSample();
    if (self.parameters.model == .karplus_strong) return self.karplus.processSample(self.karplus_params) * limit(0, 1.5, self.parameters.output);
    return 0;
}

fn panMono(self: *const Self, sample: f32) StereoSample {
    const pan = limit(-1, 1, self.parameters.pan);
    return .{ .left = sample * @sqrt(@max(0.5 - pan * 0.5, 0)), .right = sample * @sqrt(@max(0.5 + pan * 0.5, 0)) };
}

fn configureAnalogKick(self: *Self, cfg: DrumVoiceConfig) void {
    const base = limit(20, 120, cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 0.82);
    const pitch_ratio = exp2(cfg.pitch_env / 12);
    self.analog_kick.setBaseFrequency(base);
    self.analog_kick.setPitchSweep(limit(0, 300, base * (pitch_ratio - 1)));
    self.analog_kick.setDecayMs(limit(20, 2000, 500 * cfg.decay_scale * materialDecayScale(cfg.material_preset)));
    self.analog_kick.setPitchDecayMs(cfg.pitch_decay * 1000);
    self.analog_kick.setClickLevel(limit(0, 1, 0.05 + cfg.hardness * 0.42 + cfg.noise_amt * 0.16));
    self.analog_kick.setClickDecayMs(1 + cfg.hardness * 5);
    self.analog_kick.setPunch(limit(0, 1.5, 0.24 + cfg.hardness * 0.46 + cfg.body_amt * 0.28), limit(1, 80, 5 + cfg.pitch_decay * 120));
    self.analog_kick.setDrive(1 + cfg.drum_x.drive * 11);
    self.analog_kick.setToneCutoff(cfg.drum_x.filter_cutoff_hz);
    self.analog_kick.setOutputGain(cfg.volume);
}

fn configureAnalogSnare(self: *Self, cfg: DrumVoiceConfig) void {
    self.analog_snare.setTune(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 1.85);
    self.analog_snare.setPitchSweep(cfg.base_freq * (exp2(cfg.pitch_env / 24) - 1));
    self.analog_snare.setPitchDecayMs(cfg.pitch_decay * 1000);
    self.analog_snare.setBodyDecayMs((80 + cfg.decay_scale * 260) * materialDecayScale(cfg.material_preset));
    self.analog_snare.setNoiseDecayMs(40 + cfg.decay_scale * 260 + cfg.noise_amt * 220);
    self.analog_snare.setBodyLevel(0.16 + cfg.body_amt * 0.92);
    self.analog_snare.setNoiseLevel(0.08 + cfg.noise_amt * 0.95);
    self.analog_snare.setClickLevel(0.04 + cfg.hardness * 0.42);
    self.analog_snare.setTone(cfg.drum_x.overtone_level);
    self.analog_snare.setDrive(cfg.drum_x.drive);
    self.analog_snare.setOutputGain(cfg.volume);
}

fn configureAnalogClap(self: *Self, cfg: DrumVoiceConfig) void {
    self.analog_clap.setDecayMs(70 + cfg.decay_scale * 330 + cfg.noise_amt * 160);
    self.analog_clap.setBodyDecayMs(28 + cfg.body_amt * 140);
    self.analog_clap.setSnapDecayMs(3 + cfg.hardness * 28);
    self.analog_clap.setBurstSpacing(0.18 + cfg.chaos * 0.56);
    self.analog_clap.setTone(cfg.drum_x.overtone_level);
    self.analog_clap.setBodyLevel(0.12 + cfg.body_amt * 0.92);
    self.analog_clap.setNoiseLevel(0.16 + cfg.noise_amt * 1.08);
    self.analog_clap.setSnapLevel(0.15 + cfg.hardness * 0.7);
    self.analog_clap.setDrive(cfg.drum_x.drive);
    self.analog_clap.setOutputGain(cfg.volume);
}

fn configureAnalogHat(self: *Self, cfg: DrumVoiceConfig) void {
    self.analog_hat.setBaseFrequency(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 4);
    self.analog_hat.setDecayMs((18 + cfg.decay_scale * 210) * materialDecayScale(cfg.material_preset));
    self.analog_hat.setMetalLevel(0.18 + cfg.body_amt * 0.7 + resonatorMetalBias(cfg.resonator_type) * 0.42);
    self.analog_hat.setNoiseLevel(0.08 + cfg.noise_amt * 0.7);
    self.analog_hat.setInharmonicity(0.15 + cfg.chaos * 0.42 + resonatorMetalBias(cfg.resonator_type) * 0.35);
    self.analog_hat.setTone(cfg.drum_x.overtone_level);
    self.analog_hat.setDrive(cfg.drum_x.drive);
    self.analog_hat.setOutputGain(cfg.volume);
}

fn configureAnalogCymbal(self: *Self, cfg: DrumVoiceConfig) void {
    self.analog_cymbal.setBaseFrequency(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 2.5);
    self.analog_cymbal.setDecayMs((35 + pow(cfg.decay_scale, 1.12) * 820) * materialDecayScale(cfg.material_preset));
    self.analog_cymbal.setMetalLevel(0.18 + cfg.body_amt * 0.78 + resonatorMetalBias(cfg.resonator_type) * 0.52);
    self.analog_cymbal.setNoiseLevel(0.08 + cfg.noise_amt * 0.72);
    self.analog_cymbal.setInharmonicity(0.18 + cfg.chaos * 0.35 + resonatorMetalBias(cfg.resonator_type) * 0.44);
    self.analog_cymbal.setBrightness(cfg.drum_x.overtone_level);
    self.analog_cymbal.setTone(cfg.drum_x.overtone_level);
    self.analog_cymbal.setSnap(0.08 + cfg.hardness * 0.56);
    self.analog_cymbal.setTimbreMotion(cfg.chaos);
    self.analog_cymbal.setDrive(cfg.drum_x.drive);
    self.analog_cymbal.setOutputGain(cfg.volume);
}

fn configureElectroBass(self: *Self, cfg: DrumVoiceConfig) void {
    const base = limit(35, 100, cfg.base_freq * 0.92);
    self.electro_bass.setTune(base);
    self.electro_bass.setDecay((75 + cfg.decay_scale * 190) * materialDecayScale(cfg.material_preset));
    self.electro_bass.setPitchSweep(base * (exp2(cfg.pitch_env / 18) - 1));
    self.electro_bass.setPitchDecay(cfg.pitch_decay * 760);
    self.electro_bass.setClick(0.03 + cfg.hardness * 0.24);
    self.electro_bass.setClickDecay(1 + cfg.hardness * 4);
    self.electro_bass.setTone(cfg.drum_x.filter_cutoff_hz);
    self.electro_bass.setTransistorGain(1.2 + cfg.drum_x.drive * 9);
    self.electro_bass.setTransistorBias(0.035 + cfg.chaos * 0.05);
    self.electro_bass.setTransistorAsymmetry(0.1 + cfg.body_amt * 0.08);
    self.electro_bass.setLeakage(cfg.chaos * 0.001);
    self.electro_bass.setLevel(cfg.volume);
}

fn configureElectroSnare(self: *Self, cfg: DrumVoiceConfig) void {
    self.electro_snare.setTune(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 2.1);
    self.electro_snare.setBodyDecay((28 + cfg.decay_scale * 92) * materialDecayScale(cfg.material_preset));
    self.electro_snare.setNoiseDecay(45 + cfg.decay_scale * 145 + cfg.noise_amt * 90);
    self.electro_snare.setNoiseTone(toneHz(cfg.drum_x.overtone_level, 1100, 8200));
    self.electro_snare.setNoiseQ(0.45 + cfg.drum_x.filter_resonance * 5);
    self.electro_snare.setNoiseDrive(1 + cfg.drum_x.drive * 5.8);
    self.electro_snare.setNoiseDrift(cfg.chaos * 0.08);
    self.electro_snare.setBodyLevel(0.12 + cfg.body_amt * 0.72);
    self.electro_snare.setNoiseLevel(0.18 + cfg.noise_amt * 0.94);
    self.electro_snare.setTransistorGain(1.1 + cfg.drum_x.drive * 5);
    self.electro_snare.setTransistorBias(0.02 + cfg.chaos * 0.05);
    self.electro_snare.setLevel(cfg.volume);
}

fn configureElectroHat(self: *Self, cfg: DrumVoiceConfig) void {
    self.electro_hat.setMetalBase(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 4.6);
    self.electro_hat.setDecay((18 + cfg.decay_scale * 190) * materialDecayScale(cfg.material_preset));
    self.electro_hat.setSpread(0.25 + cfg.chaos * 0.5);
    self.electro_hat.setHighpass(toneHz(cfg.drum_x.overtone_level, 1800, 12000));
    self.electro_hat.setBandpass(toneHz(cfg.drum_x.overtone_level, 3000, 14000), 0.45 + cfg.drum_x.filter_resonance * 5);
    self.electro_hat.setMixerDrive(1.2 + cfg.drum_x.drive * 6);
    self.electro_hat.setOutputBias(0.01 + cfg.chaos * 0.04);
    self.electro_hat.setLevel(cfg.volume);
}

fn configureElectroCymbal(self: *Self, cfg: DrumVoiceConfig) void {
    self.electro_cymbal.setMetalBase(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 2.6);
    self.electro_cymbal.setDecay((38 + pow(cfg.decay_scale, 1.12) * 900) * materialDecayScale(cfg.material_preset));
    self.electro_cymbal.setSpread(0.32 + cfg.chaos * 0.48);
    self.electro_cymbal.setBrightness(cfg.drum_x.overtone_level);
    self.electro_cymbal.setSnap(0.08 + cfg.hardness * 0.58);
    self.electro_cymbal.setTimbreMotion(cfg.chaos);
    self.electro_cymbal.setHighpass(toneHz(cfg.drum_x.overtone_level, 800, 10000));
    self.electro_cymbal.setBandpass(toneHz(cfg.drum_x.overtone_level, 1900, 13000), 0.45 + cfg.drum_x.filter_resonance * 5);
    self.electro_cymbal.setMixerDrive(1.1 + cfg.drum_x.drive * 5);
    self.electro_cymbal.setOutputBias(0.015 + cfg.chaos * 0.05);
    self.electro_cymbal.setLevel(cfg.volume);
}

fn configureLABass(self: *Self, cfg: DrumVoiceConfig) void {
    const base = limit(32, 90, cfg.base_freq * 0.92);
    self.la_bass.setTune(base);
    self.la_bass.setDecay((260 + cfg.decay_scale * 620) * materialDecayScale(cfg.material_preset));
    self.la_bass.setPitchSweep(base * (exp2(cfg.pitch_env / 20) - 1));
    self.la_bass.setPitchDecay(cfg.pitch_decay * 1150);
    self.la_bass.setClick(0.025 + cfg.hardness * 0.14);
    self.la_bass.setClickDecay(1.3 + cfg.hardness * 4);
    self.la_bass.setTone(cfg.drum_x.filter_cutoff_hz);
    self.la_bass.setDrive(1.2 + cfg.drum_x.drive * 7.5);
    self.la_bass.setBias(0.015 + cfg.chaos * 0.045);
    self.la_bass.setFeedback(0.04 + cfg.drum_x.feedback * 0.18);
    self.la_bass.setBodyLevel(0.7 + cfg.body_amt * 0.4);
    self.la_bass.setLeakage(cfg.chaos * 0.0005);
    self.la_bass.setLevel(cfg.volume);
}

fn configureLASnare(self: *Self, cfg: DrumVoiceConfig) void {
    self.la_snare.setTune(cfg.base_freq * 1.95);
    self.la_snare.setBodyDecay((70 + cfg.decay_scale * 155) * materialDecayScale(cfg.material_preset));
    self.la_snare.setNoiseDecay(65 + cfg.decay_scale * 260 + cfg.noise_amt * 160);
    self.la_snare.setNoiseTone(toneHz(cfg.drum_x.overtone_level, 1300, 8200));
    self.la_snare.setNoiseQ(0.45 + cfg.drum_x.filter_resonance * 5);
    self.la_snare.setNoiseDrive(1 + cfg.drum_x.drive * 5.5);
    self.la_snare.setNoiseDrift(cfg.chaos * 0.07);
    self.la_snare.setBodyLevel(0.2 + cfg.body_amt * 0.86);
    self.la_snare.setNoiseLevel(0.16 + cfg.noise_amt * 0.98);
    self.la_snare.setDrive(1 + cfg.drum_x.drive * 6.4);
    self.la_snare.setBias(0.01 + cfg.chaos * 0.045);
    self.la_snare.setLevel(cfg.volume);
}

fn configureLAHat(self: *Self, cfg: DrumVoiceConfig) void {
    self.la_hat.setMetalBase(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 4.8);
    self.la_hat.setDecay((20 + cfg.decay_scale * 150) * materialDecayScale(cfg.material_preset));
    self.la_hat.setSpread(0.22 + cfg.chaos * 0.48);
    self.la_hat.setHighpass(toneHz(cfg.drum_x.overtone_level, 2600, 13000));
    self.la_hat.setBandpass(toneHz(cfg.drum_x.overtone_level, 3900, 14000), 0.45 + cfg.drum_x.filter_resonance * 5);
    self.la_hat.setDrive(1.1 + cfg.drum_x.drive * 5.2);
    self.la_hat.setBias(0.006 + cfg.chaos * 0.035);
    self.la_hat.setLevel(cfg.volume);
}

fn configureLACymbal(self: *Self, cfg: DrumVoiceConfig) void {
    self.la_cymbal.setMetalBase(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 2.3);
    self.la_cymbal.setDecay((58 + pow(cfg.decay_scale, 1.12) * 1040) * materialDecayScale(cfg.material_preset));
    self.la_cymbal.setSpread(0.3 + cfg.chaos * 0.46);
    self.la_cymbal.setBrightness(cfg.drum_x.overtone_level);
    self.la_cymbal.setSnap(0.08 + cfg.hardness * 0.58);
    self.la_cymbal.setTimbreMotion(cfg.chaos);
    self.la_cymbal.setHighpass(toneHz(cfg.drum_x.overtone_level, 800, 11000));
    self.la_cymbal.setBandpass(toneHz(cfg.drum_x.overtone_level, 1900, 13000), 0.45 + cfg.drum_x.filter_resonance * 5);
    self.la_cymbal.setDrive(1 + cfg.drum_x.drive * 5);
    self.la_cymbal.setBias(0.01 + cfg.chaos * 0.04);
    self.la_cymbal.setLevel(cfg.volume);
}

fn configureQDS(self: *Self, model: DrumVoiceModel, cfg: DrumVoiceConfig) void {
    const mode = qdsModeForModel(model);
    const cymbal = mode == .event_horizon_cymbal;
    const hat = mode == .dark_matter_hat;
    const freq_scale: f32 = if (mode == .quantum_snare) 1.12 else @as(f32, if (mode == .dark_matter_hat) 4.6 else if (mode == .entangled_clap) 2.2 else @as(f32, if (mode == .event_horizon_cymbal) 2.4 else 0.92));
    self.qds_voice.setMode(mode);
    self.qds_voice.setBaseFrequency(cfg.base_freq * freq_scale * resonatorPitchBias(cfg.resonator_type));
    self.qds_voice.setPitchSweep(cfg.base_freq * (exp2(cfg.pitch_env / 18) - 1));
    self.qds_voice.setPitchDecayMs(cfg.pitch_decay * 1000);
    self.qds_voice.setDecayMs((if (cymbal) 70 + pow(cfg.decay_scale, 1.12) * 860 else 170 + cfg.decay_scale * @as(f32, if (hat) 75 else 410)) * materialDecayScale(cfg.material_preset));
    self.qds_voice.setNoiseDecayMs(if (cymbal) 50 + pow(cfg.decay_scale, 1.12) * 980 else 35 + cfg.decay_scale * 240 + cfg.noise_amt * 160);
    self.qds_voice.setBody(0.18 + cfg.body_amt * 0.82);
    self.qds_voice.setNoise(cfg.noise_amt + resonatorMetalBias(cfg.resonator_type) * 0.16);
    self.qds_voice.setChaos(cfg.chaos);
    self.qds_voice.setCurvature(cfg.hollow * 0.22 + cfg.chaos * 0.34);
    self.qds_voice.setDarkEnergy(cfg.decay_scale / 8 + (1 - cfg.damping) * 0.22);
    self.qds_voice.setEntanglement(0.1 + cfg.drum_x.feedback * 0.72);
    self.qds_voice.setStringTension(cfg.stiffness * 0.46 + cfg.tension * 0.14);
    self.qds_voice.setEventHorizon(1.15 - cfg.drum_x.drive * 0.52);
    self.qds_voice.setDrive(cfg.drum_x.drive);
    self.qds_voice.setTone(cfg.drum_x.overtone_level);
    self.qds_voice.setOutputGain(cfg.volume);
}

fn configureDetroit(self: *Self, model: DrumVoiceModel, cfg: DrumVoiceConfig) void {
    const mode = detroitModeForModel(model);
    const ride = mode == .ride;
    const freq_scale: f32 = if (mode == .kick) 0.82 else @as(f32, if (mode == .hat) 5.2 else if (mode == .clap) 2 else @as(f32, if (mode == .ride) 2.8 else 1));
    self.detroit_voice.setMode(mode);
    self.detroit_voice.setBaseFrequency(cfg.base_freq * freq_scale * resonatorPitchBias(cfg.resonator_type));
    self.detroit_voice.setPitchSweep(cfg.base_freq * (exp2(cfg.pitch_env / 16) - 1));
    self.detroit_voice.setPitchDecayMs(cfg.pitch_decay * 850);
    self.detroit_voice.setDecayMs((if (ride) 60 + pow(cfg.decay_scale, 1.12) * 1120 else 170 + cfg.decay_scale * 390) * materialDecayScale(cfg.material_preset));
    self.detroit_voice.setNoiseDecayMs(35 + cfg.decay_scale * @as(f32, if (ride) 900 else 260) + cfg.noise_amt * 180);
    self.detroit_voice.setArcDecayMs(6 + cfg.hardness * 25 + cfg.chaos * 120);
    self.detroit_voice.setBody(0.28 + cfg.body_amt * 0.96);
    self.detroit_voice.setNoise(cfg.noise_amt + resonatorMetalBias(cfg.resonator_type) * 0.2);
    self.detroit_voice.setArc(0.18 + cfg.chaos * 0.6);
    self.detroit_voice.setCymbalMotion(if (ride) cfg.chaos else 0);
    self.detroit_voice.setTransformerDrive(0.18 + cfg.drum_x.drive * 0.72);
    self.detroit_voice.setGridCoupling(0.2 + cfg.drum_x.feedback * 0.58);
    self.detroit_voice.setHardLimit(1.08 - cfg.drum_x.drive * 0.5);
    self.detroit_voice.setTone(cfg.drum_x.overtone_level);
    self.detroit_voice.setOutputGain(cfg.volume);
    self.detroit_grid.setLoad(0.42 + cfg.drum_x.drive * 0.3);
}

fn configureBuchla(self: *Self, cfg: DrumVoiceConfig) void {
    self.buchla_bongo.setBaseFrequency(cfg.base_freq * resonatorPitchBias(cfg.resonator_type) * 1.08);
    self.buchla_bongo.setPitchSweep(cfg.base_freq * (exp2(cfg.pitch_env / 20) - 1));
    self.buchla_bongo.setPitchDecayMs(cfg.pitch_decay * 1000);
    self.buchla_bongo.setVactrolAttackMs(1.1 + (1 - cfg.hardness) * 7.5);
    self.buchla_bongo.setVactrolDecayMs((70 + cfg.decay_scale * 360) * materialDecayScale(cfg.material_preset));
    self.buchla_bongo.setTone(cfg.drum_x.overtone_level);
    self.buchla_bongo.setSnap(cfg.hardness);
    self.buchla_bongo.setResonance(0.08 + cfg.drum_x.filter_resonance * 0.7);
    self.buchla_bongo.setBody(0.16 + cfg.body_amt * 0.92);
    self.buchla_bongo.setNoise(0.04 + cfg.noise_amt * 0.52);
    self.buchla_bongo.setDrive(cfg.drum_x.drive);
    self.buchla_bongo.setGamma(0.74 - cfg.damping * 0.18 + cfg.stiffness * 0.1);
    self.buchla_bongo.setMemory(0.08 + cfg.hollow * 0.14 + cfg.chaos * 0.12);
    self.buchla_bongo.setOutputGain(cfg.volume);
}

fn configureKarplus(self: *Self, cfg: DrumVoiceConfig) void {
    self.karplus.setFrequency(cfg.base_freq * resonatorPitchBias(cfg.resonator_type));
    self.karplus_params.decay = limit(0.9, 0.9998, 0.93 + cfg.decay_scale * 0.0105 + (1 - cfg.damping) * 0.01);
    self.karplus_params.brightness = limit(0.02, 0.98, 0.12 + cfg.hardness * 0.34 + cfg.drum_x.overtone_level * 0.3);
    self.karplus_params.stiffness = limit(-0.95, 0.95, cfg.stiffness * 0.95 - 0.45 + resonatorMetalBias(cfg.resonator_type) * 0.35);
    self.karplus_params.morph = limit(0, 1, cfg.noise_amt * 0.55 + cfg.chaos * 0.2);
    self.karplus_params.position = limit(0.05, 0.95, (cfg.strike_x + cfg.strike_y) * 0.5);
}

fn toneHz(amount: f32, low: f32, high: f32) f32 {
    const t = clampUnit(amount);
    return low * pow(high / low, t);
}

fn materialDecayScale(preset: MaterialPreset) f32 {
    const mat = makeMaterial(preset);
    return limit(0.45, 1.85, 0.55 + (1 - mat.damping) * 0.95 + mat.metallic * 0.3);
}

fn resonatorPitchBias(type_: ResonatorType) f32 {
    switch (type_) {
        .membrane => return 1,
        .wood_bar => return 1.32,
        .metal_plate => return 1.58,
        .hybrid => return 1.22,
    }
}

fn resonatorMetalBias(type_: ResonatorType) f32 {
    switch (type_) {
        .membrane => return 0,
        .wood_bar => return 0.08,
        .metal_plate => return 0.45,
        .hybrid => return 0.25,
    }
}

fn roleForModel(model: DrumVoiceModel) DrumXVoiceRole {
    switch (model) {
        .analog_kick, .electro_bass, .la_bass, .qds_singularity_kick, .detroit_kick => return .kick,
        .analog_snare, .electro_snare, .la_snare, .qds_quantum_snare, .detroit_snare, .analog_clap, .qds_entangled_clap, .detroit_clap => return .snare,
        .analog_hi_hat, .electro_hi_hat, .la_hi_hat, .qds_dark_matter_hat, .detroit_hat => return .metal,
        .analog_cymbal, .electro_cymbal, .la_cymbal, .qds_event_horizon_cymbal, .detroit_ride => return .cymbal,
        .qds_string_theory_tom, .detroit_tom, .buchla_vactrol_bongo, .physical, .karplus_strong, .count => return .tom,
    }
}

fn qdsModeForModel(model: DrumVoiceModel) QuantumMode {
    if (model == .qds_quantum_snare) return .quantum_snare;
    if (model == .qds_dark_matter_hat) return .dark_matter_hat;
    if (model == .qds_string_theory_tom) return .string_theory_tom;
    if (model == .qds_entangled_clap) return .entangled_clap;
    if (model == .qds_event_horizon_cymbal) return .event_horizon_cymbal;
    return .singularity_kick;
}

fn detroitModeForModel(model: DrumVoiceModel) DetroitMode {
    if (model == .detroit_snare) return .snare;
    if (model == .detroit_hat) return .hat;
    if (model == .detroit_clap) return .clap;
    if (model == .detroit_tom) return .tom;
    if (model == .detroit_ride) return .ride;
    return .kick;
}

fn isCymbalish(model: DrumVoiceModel) bool {
    return model == .analog_cymbal or model == .electro_cymbal or model == .la_cymbal or model == .qds_event_horizon_cymbal or model == .detroit_ride;
}
