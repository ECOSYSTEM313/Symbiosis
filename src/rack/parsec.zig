//! MegaParsec: eight-slot polyphonic hybrid synthesizer combining six GLIESE
//! oscillator engines, Karplus-Strong and Modal Brigade resonators, a 62-route
//! modulation matrix with 30 LFOs and 4 step lanes, a built-in arpeggiator,
//! an external Excite input, voice feedback returns, and a dual-filter /
//! dual-delay / 6-node feedback bus.
const std = @import("std");
const midi = @import("midi");
const synth = @import("synth");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Voices = @import("voices.zig");
pub const P = @import("parsec_params.zig");
pub const Patches = @import("parsec_patches.zig");
const Osc = @import("parsec_osc.zig");
const Strings = @import("parsec_strings.zig");
const Bus = @import("parsec_bus.zig");
const Mod = @import("parsec_mod.zig");
const Parsec = @This();

const Stereo = [2]f32;
const zero: Stereo = .{ 0, 0 };
const live_size = synth.Granular.Live.size;

inline fn unit(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
inline fn clamp1(x: f32) f32 {
    return std.math.clamp(x, -1, 1);
}
inline fn clean(x: f32) f32 {
    return if (!std.math.isFinite(x) or @abs(x) < 1e-20) 0 else std.math.clamp(x, -8, 8);
}
inline fn soft(x: f32) f32 {
    const v = std.math.clamp(x, -3, 3);
    return v * (27 + v * v) / (27 + 9 * v * v);
}
fn hashFloat(seed: u32) f32 {
    var v = (seed ^ (seed >> 16)) *% 0x7feb352d;
    v = (v ^ (v >> 15)) *% 0x846ca68b;
    return @as(f32, @floatFromInt(@as(i32, @bitCast(v ^ (v >> 16))))) / 2147483648.0;
}

const SlotFilter = struct {
    one: Stereo = zero,
    two: Stereo = zero,
    mode: u8 = 0,

    fn reset(f: *SlotFilter) void {
        f.one = zero;
        f.two = zero;
    }
    fn tick(f: *SlotFilter, input: Stereo, mode: u8, cutoff: f32, reso: f32, rate: f32) Stereo {
        if (mode == 0) {
            f.mode = 0;
            return input;
        }
        if (mode != f.mode) {
            f.mode = mode;
            f.reset();
        }
        const hz = std.math.clamp(cutoff, 20, 0.45 * rate);
        const g = @tan(std.math.pi * hz / rate);
        const k = 1.4142 - 1.32 * unit(reso);
        const inv = 1 / (1 + g * (g + k));
        var out: Stereo = undefined;
        for (0..2) |ch| {
            const x = input[ch];
            const bp = (f.one[ch] + g * (x - f.two[ch])) * inv;
            const lp = f.two[ch] + g * bp;
            const hp = x - k * bp - lp;
            f.one[ch] = clean(2 * bp - f.one[ch]);
            f.two[ch] = clean(2 * lp - f.two[ch]);
            out[ch] = clean(switch (mode) {
                1 => lp,
                2 => hp,
                3 => bp,
                4 => hp + lp,
                else => x,
            });
        }
        return out;
    }
};

const Slot = struct {
    osc: Osc.Tone,
    str: Strings.Tone,
    env: Mod.Pair,
    filter: SlotFilter,
    engine: P.Engine,

    fn init(s: *Slot, seed: u32) void {
        s.osc.reset(seed);
        s.str.reset(seed);
        s.env = .{};
        s.filter = .{};
        s.engine = .off;
    }
    fn trigger(s: *Slot, eng: P.Engine, seed: u32) void {
        s.env = .{};
        s.filter.reset();
        s.engine = eng;
        if (eng == .string or eng == .modal) {
            s.str.reset(seed);
        } else if (eng != .off) {
            s.osc.reset(seed);
        }
    }
};

const Voice = struct {
    slots: [8]Slot,
    env: Mod.Pair,
    awake: bool,
    drone: bool,
    since: u64,
    pitch: f32,
    velocity: f32,
    random: f32,
    bend: f32,
    press: f32,
    fb: f32,

    fn init(v: *Voice, base_seed: u32) void {
        for (&v.slots, 0..) |*s, i| s.init(base_seed +% @as(u32, @intCast(i + 1)) *% 0x9e3779b9);
        v.env = .{};
        v.awake = false;
        v.drone = false;
        v.since = 0;
        v.pitch = 60;
        v.velocity = 0;
        v.random = 0;
        v.bend = 0;
        v.press = 0;
        v.fb = 0;
    }
    fn trigger(v: *Voice, pitch: f32, velocity: f32, since: u64, seed: u32, engines: [8]P.Engine, is_drone: bool) void {
        v.env = .{};
        v.awake = true;
        v.drone = is_drone;
        v.since = since;
        v.pitch = pitch;
        v.velocity = velocity;
        v.random = hashFloat(seed);
        v.fb = 0;
        for (&v.slots, engines, 0..) |*s, eng, i| {
            s.trigger(eng, seed +% @as(u32, @intCast(i + 1)) *% 0x9e3779b9);
        }
    }
};

fn oscKind(eng: P.Engine) ?Osc.Kind {
    return switch (eng) {
        .space => .space,
        .va => .va,
        .wavetable => .wavetable,
        .granular => .granular,
        .terrain => .terrain,
        .fm => .fm,
        else => null,
    };
}

// UI view state (main thread).
tab: usize,
slot: usize,
row: usize,
preset: usize,

// Audio state.
seed: u32,
note_serial: u32,
keys: Voices,
arp: midi.Device(.arpeggiator),
arp_buf: sig.Notes,
matrix: Mod.Matrix,
voices: [sig.voices]Voice,
bus: Bus,
live_buf: [live_size]f32,
live_head: usize,
bus_cut_a: f32,
bus_cut_b: f32,
/// So many voices played in the last block.
used: usize,

/// Allocate on the heap and initialize in-place so the large delay/resonator
/// buffers never touch the stack.
pub fn create(alloc: std.mem.Allocator, id: u32) !*Parsec {
    Osc.prepare();
    const self = try alloc.create(Parsec);
    self.tab = 0;
    self.slot = 0;
    self.row = 0;
    self.preset = Patches.names.len;
    self.seed = if (id == 0) 1 else id;
    self.note_serial = 0;
    self.keys = .{};
    self.arp = .{ .off = true };
    self.arp_buf = .{};
    self.matrix = .{};
    for (&self.voices, 0..) |*v, i| v.init(self.seed +% @as(u32, @intCast(i + 1)) *% 0x85ebca6b);
    self.bus.reset();
    @memset(&self.live_buf, 0);
    self.live_head = 0;
    self.bus_cut_a = 9200;
    self.bus_cut_b = 2200;
    self.used = 0;
    return self;
}

fn resetAudio(self: *Parsec) void {
    self.keys.clear();
    self.arp = .{ .off = true };
    self.arp_buf = .{};
    for (&self.voices, 0..) |*v, i| v.init(self.seed +% @as(u32, @intCast(i + 1)) *% 0x85ebca6b);
    self.bus.reset();
    @memset(&self.live_buf, 0);
    self.live_head = 0;
}

pub fn process(self: *Parsec, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const arp_on = Mod.pick(m, P.main(.arp)) != 0;
    if (from == 0) {
        if (self.keys.retune(ctx.tuning)) for (&self.voices, self.keys.list[0..self.voices.len]) |*voice, *key| if (key.note) |note| {
            voice.pitch = self.keys.pitchOf(note.pitch);
        };
        if (in.rewired) self.resetAudio();
        _ = m.follow(ctx.frames);
        self.matrix.prepare(m, ctx);
        const bus_cfg = Mod.setupBus(m);
        self.bus_cut_a = bus_cfg.filters[0].cutoff;
        self.bus_cut_b = bus_cfg.filters[1].cutoff;
        self.bus.prepare(m.rate, @floatCast(ctx.tempo), &bus_cfg);

        if (arp_on or !self.arp.off) {
            var arp_values: [P.arp_params.len]i32 = undefined;
            for (&arp_values, 0..) |*v, k| v.* = m.nearest(P.arp_start + k);
            var arp_out: [1 + midi.lanes]midi.Notes = @splat(.{});
            var to_jacks: midi.Out = undefined;
            for (&to_jacks, &arp_out) |*a, *o| a.* = o;
            const clock = midi.Clock{
                .rate = ctx.rate,
                .playing = ctx.playing,
                .jump = ctx.jump,
                .position = ctx.position,
                .step = ctx.increment,
                .frames = ctx.frames,
                .place = ctx.place(),
                .chords = ctx.harmony,
            };
            midi.run(.{ .arpeggiator = &self.arp }, &arp_values, in.notes[0..in.note_count], &clock, in.rewired, !arp_on, &to_jacks);
            self.arp_buf = arp_out[0];
        }
    }

    const used: usize = @intCast(std.math.clamp(m.nearest(P.main(.voices)), 1, sig.voices));
    if (used != self.used) {
        // A card that goes out of use would keep its key for good, and sound again
        // with it as soon as a sound with more voices is chosen. The keys held last
        // get the cards that are left.
        if (self.used != 0) {
            self.keys.recallLast(used);
            for (self.voices[@min(used, self.used)..], @min(used, self.used)..) |*v, i| v.init(self.seed +% @as(u32, @intCast(i + 1)) *% 0x85ebca6b);
        }
        self.used = used;
    }
    const volume = Mod.amount(m, P.main(.volume));
    const ab = Mod.amount(m, P.main(.blend));
    const gain_a = @min(1.0, 2.0 * (1.0 - ab));
    const gain_b = @min(1.0, 2.0 * ab);
    const vel_amt = Mod.amount(m, P.main(.velocity));
    const width = Mod.amount(m, P.main(.spread));
    const bend_range = m.smooth[P.main(.bend)];
    const press_amt = Mod.amount(m, P.main(.press));
    const wheel_amt = Mod.amount(m, P.main(.wheel));
    const live_gain = Mod.amount(m, P.main(.live));
    const drone_on = Mod.pick(m, P.main(.sustain)) != 0;
    const transpose = m.smooth[P.main(.pitch)];
    const feed_amt = Mod.amount(m, P.main(.feedback));
    const return_to = Mod.pick(m, P.main(.return_to));
    const main_env_cfg = Mod.Envelope.init(m, P.main(.env_a));
    const filter_a_env = Mod.amount(m, P.filter(0, .env));
    const filter_b_env = Mod.amount(m, P.filter(1, .env));

    var slot_engine: [8]P.Engine = undefined;
    var slot_level: [8]f32 = undefined;
    var slot_pan: [8]f32 = undefined;
    var slot_tune: [8]f32 = undefined;
    var slot_fine: [8]f32 = undefined;
    var slot_tone: [8]f32 = undefined;
    var slot_morph: [8]f32 = undefined;
    var slot_detail: [8]f32 = undefined;
    var slot_aux: [8]f32 = undefined;
    var slot_fb: [8]f32 = undefined;
    var slot_damp: [8]f32 = undefined;
    var slot_cut: [8]f32 = undefined;
    var slot_variant: [8]u8 = undefined;
    var slot_exciter: [8]u8 = undefined;
    var slot_invert: [8]bool = undefined;
    var slot_wet: [8]f32 = undefined;
    var slot_drone: [8]f32 = undefined;
    var slot_drift: [8]f32 = undefined;
    var slot_drive: [8]f32 = undefined;
    var slot_noise: [8]f32 = undefined;
    var slot_clock: [8]f32 = undefined;
    var slot_spread: [8]f32 = undefined;
    var slot_live: [8]f32 = undefined;
    var slot_fmode: [8]u8 = undefined;
    var slot_reso: [8]f32 = undefined;
    var slot_sweep: [8]f32 = undefined;
    var slot_env_cfg: [8]Mod.Envelope = undefined;

    for (0..8) |s| {
        slot_engine[s] = @fromBackingInt(Mod.pick(m, P.slot(s, .engine)));
        slot_level[s] = Mod.amount(m, P.slot(s, .level));
        slot_pan[s] = Mod.amount(m, P.slot(s, .pan));
        slot_tune[s] = m.smooth[P.slot(s, .tune)];
        slot_fine[s] = m.smooth[P.slot(s, .fine)];
        slot_tone[s] = Mod.amount(m, P.slot(s, .tone));
        slot_morph[s] = Mod.amount(m, P.slot(s, .morph));
        slot_detail[s] = Mod.amount(m, P.slot(s, .detail));
        slot_aux[s] = Mod.amount(m, P.slot(s, .aux));
        slot_fb[s] = Mod.amount(m, P.slot(s, .feedback));
        slot_damp[s] = Mod.amount(m, P.slot(s, .damping));
        slot_cut[s] = @exp2(m.smooth[P.slot(s, .cutoff)]);
        slot_variant[s] = Mod.pick(m, P.extra(s, .variant));
        slot_exciter[s] = Mod.pick(m, P.extra(s, .exciter));
        slot_invert[s] = Mod.pick(m, P.extra(s, .invert)) != 0;
        slot_wet[s] = Mod.amount(m, P.extra(s, .wet));
        slot_drone[s] = Mod.amount(m, P.extra(s, .drone));
        slot_drift[s] = Mod.amount(m, P.extra(s, .drift));
        slot_drive[s] = Mod.amount(m, P.extra(s, .drive));
        slot_noise[s] = Mod.amount(m, P.extra(s, .noise));
        slot_clock[s] = Mod.amount(m, P.extra(s, .clock));
        slot_spread[s] = Mod.amount(m, P.extra(s, .spread));
        slot_live[s] = Mod.amount(m, P.extra(s, .live));
        slot_fmode[s] = Mod.pick(m, P.extra(s, .mode));
        slot_reso[s] = Mod.amount(m, P.extra(s, .reso));
        slot_sweep[s] = Mod.amount(m, P.extra(s, .sweep));
        slot_env_cfg[s] = Mod.Envelope.init(m, P.extra(s, .a));
    }

    const arp_slice = [_]*const sig.Notes{&self.arp_buf};
    const lists: []const *const sig.Notes = if (arp_on or !self.arp.off) &arp_slice else in.notes[0..in.note_count];
    const has_events = for (lists) |list| {
        if (list.count != 0 or list.turns != 0) break true;
    } else false;
    const has_excite = in.count[5] > 0 and live_gain > 1e-5;
    const reach = 1 - @exp(-1 / (0.004 * m.rate));
    const voice_norm = 0.72 / @sqrt(@as(f32, @floatFromInt(used)));
    const lfo1_out = self.matrix.values[11];
    const step1_out = self.matrix.values[41];

    for (from..to) |i| {
        if (has_events) self.keys.receive(lists, i, used, false);

        var excite_mono: f32 = 0;
        if (has_excite) {
            const ex = in.sum(5, i);
            excite_mono = clean(0.5 * (ex[0] + ex[1]) * live_gain);
            self.live_buf[self.live_head] = excite_mono;
            self.live_head = (self.live_head + 1) & (live_size - 1);
        }

        // Drone mode wakes voice 0 when no key is held so resonators/drones sound.
        if (drone_on and self.keys.count == 0 and !self.voices[0].awake) {
            self.note_serial +%= 1;
            self.voices[0].trigger(60, 0.8, 0, self.seed ^ self.note_serial *% 0x9e3779b9, slot_engine, true);
        }

        const pitch_cv = in.cvAt(1, 0, i);
        const cut_cv = in.cvAt(2, 0, i);
        const cv_x = clamp1(in.cvAt(3, 0, i));
        const cv_y = clamp1(in.cvAt(4, 0, i));

        var sum: Stereo = zero;
        var max_env: f32 = 0;
        var max_press: f32 = 0;
        var max_wheel: f32 = 0;
        var any_awake = false;

        for (self.voices[0..used], self.keys.list[0..used], 0..) |*voice, *key, v_idx| {
            if (key.note) |note| {
                if (voice.since != key.since or !voice.awake or voice.drone) {
                    self.note_serial +%= 1;
                    const note_seed = self.seed ^ (self.note_serial *% 0x9e3779b9) ^ (@as(u32, @intCast(v_idx + 1)) *% 0x85ebca6b);
                    voice.trigger(self.keys.pitchOf(note.pitch), key.velocity, key.since, note_seed, slot_engine, false);
                    if (note.member.id != 0) voice.press = 0;
                }
            }
            if (!voice.awake) continue;
            any_awake = true;

            const gate = key.note != null or (drone_on and (voice.drone or v_idx == 0));
            const lane = key.lane;
            const wheel = self.keys.modulation.target(lane);
            voice.bend += (self.keys.bend.target(lane) - voice.bend) * reach;
            const pressure = @max(key.press, key.axes[1], self.keys.pressure.target(lane));
            voice.press += (pressure - voice.press) * reach;
            const timbre = key.axes[2];
            max_press = @max(max_press, voice.press);
            max_wheel = @max(max_wheel, wheel);

            const key_norm = clamp1((voice.pitch - 60.0) / 48.0);
            const main_env = voice.env.tick(&main_env_cfg, gate, main_env_cfg.mix(voice.velocity, key_norm));
            max_env = @max(max_env, main_env);

            var mods: [8]Mod.Mod = @splat(.{});
            if (self.matrix.count > 0) {
                self.matrix.apply(&mods, .{
                    voice.velocity,
                    key_norm,
                    wheel,
                    voice.press,
                    timbre,
                    main_env,
                    voice.random,
                    cv_x,
                    cv_y,
                    if (gate) 1 else 0,
                });
            }

            const fb_sig = voice.fb;
            const fb_filter = if (return_to == 0) fb_sig * 2.5 else 0;
            const fb_fm = if (return_to == 2) fb_sig * 0.85 else 0;
            const fb_excite = if (return_to == 3) fb_sig * 0.65 else 0;

            var voice_out: Stereo = zero;
            for (0..8) |s| {
                const eng = slot_engine[s];
                if (eng == .off) continue;
                const level = unit(slot_level[s] + mods[s].at(.level));
                if (level <= 1e-5 and !self.matrix.playing[s]) continue;

                const sl = &voice.slots[s];
                if (sl.engine != eng) {
                    sl.trigger(eng, self.seed ^ (@as(u32, @intCast(v_idx * 8 + s + 1)) *% 0x9e3779b9));
                }

                const slot_env = sl.env.tick(&slot_env_cfg[s], gate, slot_env_cfg[s].mix(voice.velocity, key_norm) + mods[s].at(.envelope));
                const semi = voice.pitch + transpose + slot_tune[s] + slot_fine[s] * 0.01 +
                    pitch_cv * 12.0 + voice.bend * bend_range + key.axes[0] * 12.0 +
                    mods[s].at(.pitch) * 12.0;
                const hz = 440.0 * @exp2((semi - 69.0) / 12.0);

                const tone = unit(slot_tone[s] + mods[s].at(.tone));
                const morph = unit(slot_morph[s] + mods[s].at(.morph));
                const detail = unit(slot_detail[s] + mods[s].at(.detail));
                const aux = unit(slot_aux[s] + mods[s].at(.aux));
                const drive = unit(slot_drive[s] + mods[s].at(.drive));
                const drift = unit(slot_drift[s] + mods[s].at(.drift));

                var pair: Stereo = zero;
                if (eng == .string or eng == .modal) {
                    const feedback = unit(slot_fb[s] + mods[s].at(.feedback));
                    const damping = unit(slot_damp[s] + mods[s].at(.damping));
                    const wet = unit(slot_wet[s] + mods[s].at(.wet));
                    const exc_mod = mods[s].at(.exciter);
                    const ext_in = excite_mono * slot_live[s] + fb_excite;
                    pair = sl.str.tick(.{
                        .rate = m.rate,
                        .hz = hz,
                        .ks = eng == .string,
                        .exciter = slot_exciter[s],
                        .invert = slot_invert[s],
                        .feedback = feedback,
                        .damping = damping,
                        .tone = tone,
                        .level = unit(0.32 + 0.68 * level + exc_mod),
                        .drone = unit(slot_drone[s] + exc_mod),
                        .drift = drift,
                        .drive = drive,
                        .noise = slot_noise[s],
                        .clock = slot_clock[s],
                        .spread = slot_spread[s],
                        .wet = wet,
                        .env = slot_env,
                        .velocity = voice.velocity,
                        .input = ext_in,
                        .position = detail,
                        .stiffness = aux * 0.85,
                        .morph = morph,
                    });
                } else if (oscKind(eng)) |kind| {
                    const live_ptr: ?*const [live_size]f32 = if (has_excite and slot_live[s] > 1e-5) &self.live_buf else null;
                    pair = sl.osc.tick(.{
                        .kind = kind,
                        .hz = hz,
                        .rate = m.rate,
                        .tone = tone,
                        .morph = morph,
                        .detail = detail,
                        .aux = aux,
                        .variant = slot_variant[s],
                        .mod = clamp1(mods[s].at(.fm) + fb_fm),
                        .live = live_ptr,
                        .head = self.live_head,
                    });
                    if (drive > 0.22) {
                        const d = 1.0 + (drive - 0.22) * 3.0;
                        pair = .{ soft(pair[0] * d), soft(pair[1] * d) };
                    }
                    pair = .{ pair[0] * slot_env, pair[1] * slot_env };
                }

                if (slot_fmode[s] != 0) {
                    const oct = slot_sweep[s] * slot_env * 4.0 + mods[s].at(.filter) * 4.0 +
                        timbre * 2.0 + voice.press * press_amt * 2.0 + wheel * wheel_amt * 2.0 + fb_filter;
                    const cut = slot_cut[s] * @exp2(std.math.clamp(oct, -8.0, 8.0));
                    const reso = unit(slot_reso[s] + mods[s].at(.resonance));
                    pair = sl.filter.tick(pair, slot_fmode[s], cut, reso, m.rate);
                }

                const pan = clamp1(slot_pan[s] + mods[s].at(.pan));
                const pan_l = @sqrt((1.0 - pan) * 0.5);
                const pan_r = @sqrt((1.0 + pan) * 0.5);
                const bank_gain = if (s < 4) gain_a else gain_b;
                const g = level * bank_gain;
                voice_out[0] += pair[0] * pan_l * g;
                voice_out[1] += pair[1] * pan_r * g;
            }

            const vel_scale = (1.0 - vel_amt) + vel_amt * voice.velocity;
            const amp = main_env * vel_scale;
            var vl = voice_out[0] * amp;
            var vr = voice_out[1] * amp;
            if (return_to == 1 and feed_amt > 1e-5) {
                vl = soft(vl + fb_sig * 0.9);
                vr = soft(vr + fb_sig * 0.9);
            }
            voice.fb = clean(0.5 * (vl + vr) * feed_amt);
            sum[0] += vl;
            sum[1] += vr;

            if (!gate and voice.env.done()) {
                voice.awake = false;
                voice.drone = false;
                voice.fb = 0;
            }
        }

        // Apply stereo width and master level before the stereo bus.
        const mid = 0.5 * (sum[0] + sum[1]);
        const side = 0.5 * (sum[0] - sum[1]) * width;
        const shaped: Stereo = .{ (mid + side) * voice_norm * volume, (mid - side) * voice_norm * volume };

        var out_pair: Stereo = zero;
        if (any_awake or self.bus.active() or has_excite) {
            const expr_oct = cut_cv * 4.0 + max_press * press_amt * 2.5 + max_wheel * wheel_amt * 2.5;
            const hz_a = self.bus_cut_a * @exp2(std.math.clamp(filter_a_env * max_env * 4.0 + expr_oct, -8.0, 8.0));
            const hz_b = self.bus_cut_b * @exp2(std.math.clamp(filter_b_env * max_env * 4.0 + expr_oct, -8.0, 8.0));
            self.bus.cutoffs(hz_a, hz_b);
            out_pair = self.bus.tick(shaped);
        }

        m.out[0].audio.data[0][i] = if (m.offline) .{ out_pair[0], out_pair[1] } else .{ clamp1(out_pair[0]), clamp1(out_pair[1]) };
        m.out[1].cv.data[0][i] = max_env;
        m.out[2].cv.data[0][i] = lfo1_out;
        m.out[3].cv.data[0][i] = step1_out;
    }
}

test {
    _ = Osc;
    _ = Strings;
    _ = Bus;
}

test "MegaParsec factory presets produce bounded finite sound and silence cleanly on rewire" {
    const t = std.testing;
    const m = try Module.create(t.allocator, .mega_parsec, 7, 48000);
    defer m.release();
    var in: Module.Inputs = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };

    for (0..Patches.names.len) |index| {
        Patches.load(m, index);
        in.rewired = true;
        notes.clear();
        _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 60, .velocity = 100 });
        var peak: f32 = 0;
        var env_peak: f32 = 0;
        for (0..64) |block| {
            if (block > 0) {
                in.rewired = false;
                notes.clear();
            }
            if (block == 40) _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = false, .pitch = 60, .velocity = 0 });
            m.process(&in, &ctx, 0, sig.block);
            for (0..sig.block) |i| {
                const p = m.out[0].audio.data[0][i];
                try t.expect(std.math.isFinite(p[0]) and std.math.isFinite(p[1]));
                try t.expect(@abs(p[0]) <= 1.0 and @abs(p[1]) <= 1.0);
                peak = @max(peak, @abs(p[0]), @abs(p[1]));
                env_peak = @max(env_peak, m.out[1].cv.data[0][i]);
            }
        }
        try t.expect(peak > 1e-4);
        try t.expect(env_peak > 0.05);
    }

    // Rewiring clears active voices and bus tails immediately.
    notes.clear();
    in.rewired = true;
    m.process(&in, &ctx, 0, sig.block);
    for (0..sig.block) |i| {
        const p = m.out[0].audio.data[0][i];
        try t.expectEqual(@as(f32, 0), p[0]);
        try t.expectEqual(@as(f32, 0), p[1]);
    }
}

test "MegaParsec Excite input feeds resonators and arpeggiator steps held chords" {
    const t = std.testing;
    const m = try Module.create(t.allocator, .mega_parsec, 11, 48000);
    defer m.release();
    var in: Module.Inputs = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };

    // Lunar Receiver with zero internal exciter drone should still ring from Excite audio.
    Patches.load(m, 11);
    m.set(P.extra(5, .drone), 0);
    m.set(P.extra(6, .drone), 0);
    in.count[5] = 1;
    for (0..sig.block) |i| in.values[5][0][i] = sig.both(@sin(@as(f32, @floatFromInt(i)) * 0.2) * 0.8);
    _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 60, .velocity = 100 });
    var excited_peak: f32 = 0;
    for (0..24) |block| {
        if (block > 0) notes.clear();
        m.process(&in, &ctx, 0, sig.block);
        for (0..sig.block) |i| {
            const p = m.out[0].audio.data[0][i];
            excited_peak = @max(excited_peak, @abs(p[0]), @abs(p[1]));
        }
    }
    try t.expect(excited_peak > 1e-3);

    // Cygnus Arp enables the built-in arpeggiator and produces audio on held notes.
    in.count[5] = 0;
    in.rewired = true;
    Patches.load(m, 9);
    notes.clear();
    _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 60, .velocity = 100 });
    _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 64, .velocity = 100 });
    _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 67, .velocity = 100 });
    var arp_peak: f32 = 0;
    var pos: f64 = 0;
    const inc: f64 = 120.0 * 960.0 / (60.0 * 48000.0);
    for (0..120) |block| {
        if (block > 0) {
            in.rewired = false;
            notes.clear();
        }
        const c = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = pos, .increment = inc, .frames = sig.block };
        m.process(&in, &c, 0, sig.block);
        pos += inc * sig.block;
        for (0..sig.block) |i| {
            const p = m.out[0].audio.data[0][i];
            try t.expect(std.math.isFinite(p[0]) and std.math.isFinite(p[1]));
            arp_peak = @max(arp_peak, @abs(p[0]), @abs(p[1]));
        }
    }
    try t.expect(arp_peak > 1e-3);
}

test "MegaParsec expression, feedback returns, CV jacks and drone mode stay bounded" {
    const t = std.testing;
    const m = try Module.create(t.allocator, .mega_parsec, 19, 48000);
    defer m.release();
    var in: Module.Inputs = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };

    // Drone mode sounds without any held note, and all four feedback return modes stay bounded.
    for (0..4) |ret_mode| {
        Patches.load(m, 7); // Triton Reeds
        m.set(P.main(.sustain), 1); // DRONE On
        m.set(P.main(.feedback), 65);
        m.set(P.main(.return_to), @intCast(ret_mode));
        in.rewired = true;
        notes.clear();
        var peak: f32 = 0;
        for (0..16) |block| {
            if (block > 0) in.rewired = false;
            m.process(&in, &ctx, 0, sig.block);
            for (0..sig.block) |i| {
                const p = m.out[0].audio.data[0][i];
                try t.expect(std.math.isFinite(p[0]) and std.math.isFinite(p[1]));
                try t.expect(@abs(p[0]) <= 1.0 and @abs(p[1]) <= 1.0);
                peak = @max(peak, @abs(p[0]), @abs(p[1]));
            }
        }
        try t.expect(peak > 1e-4);
    }

    // Expression turns (bend, mod wheel, pressure) and CV X/Y/Pitch/Cutoff jacks drive outputs cleanly.
    Patches.load(m, 4); // Mira Helix (uses CV X, CV Y, LFO 1, LFO 2)
    m.set(P.main(.sustain), 0);
    in.rewired = true;
    for ([_]usize{ 1, 2, 3, 4 }) |jack| {
        in.count[jack] = 1;
        for (0..sig.block) |i| in.values[jack][0][i] = sig.both(0.5);
    }
    notes.clear();
    _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 60, .velocity = 110 });
    _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.bend, .value = 0.5 });
    _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.modulation, .value = 0.8 });
    _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.pressure, .value = 0.7 });
    var lfo_seen = false;
    var expr_peak: f32 = 0;
    for (0..24) |block| {
        if (block > 0) {
            in.rewired = false;
            notes.clear();
        }
        m.process(&in, &ctx, 0, sig.block);
        for (0..sig.block) |i| {
            const p = m.out[0].audio.data[0][i];
            try t.expect(std.math.isFinite(p[0]) and std.math.isFinite(p[1]));
            expr_peak = @max(expr_peak, @abs(p[0]), @abs(p[1]));
            if (@abs(m.out[2].cv.data[0][i]) > 1e-4) lfo_seen = true;
        }
    }
    try t.expect(expr_peak > 1e-4);
    try t.expect(lfo_seen);
}
