//! Ion P8. Each physical slot owns its oscillator phases, filters, capacitor
//! voltages and component offsets for the life of the instrument.
const std = @import("std");
const Module = @import("module.zig");
const Voices = @import("voices.zig");
const sig = @import("signal.zig");
const Axis = @import("midi").Mpe.Axis;
const Atomic = std.atomic.Value;
pub const P = @import("ion_params.zig");
pub const Card = @import("ion_circuit.zig");
pub const Mod = @import("ion_mod.zig");
pub const Patches = @import("ion_patches.zig");
const Fx = @import("ion_fx.zig");
const Self = @This();
const Pair = sig.Pair;
const both = sig.both;
const quantum = 16;
const capacity = 8;
const ix = P.ix;

fn fl(i: anytype) f32 {
    return @floatFromInt(i);
}
fn clip(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
fn bipolar(x: f32) f32 {
    return std.math.clamp(x, -1, 1);
}
fn index(m: *const Module, i: usize) usize {
    return @intCast(m.nearest(i));
}

const Route = struct { from: usize, to: usize, depth: f32 };
const Deltas = std.enums.EnumArray(P.Dest, f32);
const Config = struct {
    rate: f32 = 48000,
    bpm: f32 = 120,
    mode: P.Assign = .poly,
    gen: Mod.Config = .{},
    mod_count: usize = 0,
    routes: [P.slots]Route = undefined,
    front: [P.pair(4)]f32 = undefined,
    glide: f32 = 1,
    fn val(c: *const Config, id: P.Id) f32 {
        return c.front[ix(id)];
    }
    fn unit(c: *const Config, id: P.Id) f32 {
        return c.val(id) * 0.01;
    }
    fn update(c: *Config, m: *Module, fx: *Fx, bpm: f32) void {
        c.rate = m.rate;
        c.bpm = bpm;
        c.mode = @fromBackingInt(@intCast(m.nearest(ix(.assign))));
        for (&c.front, 0..) |*v, i| v.* = m.heard(i);
        c.glide = if (c.val(.glide) <= 0) 1 else 1 - @exp(-3000 * quantum / (m.rate * c.val(.glide)));
        for (&c.gen.env, 0..) |*e, i| {
            const a = c.front[P.env(i)..];
            e.* = .{ .delay = a[0], .attack = a[1], .hold = a[2], .decay = a[3], .sustain = a[4] * 0.01, .release = a[5], .curve = a[6] * 0.01, .loop = a[7] >= 0.5 };
        }
        for (&c.gen.pairs, 0..) |*e, i| {
            const a = c.front[P.pair(i)..];
            e.* = .{ .attack = a[11], .decay = a[12], .sustain = a[13] * 0.01, .release = a[14], .curve = 0.56 };
        }
        for (&c.gen.lfo, 0..) |*o, i| {
            const j = P.lfo(i);
            o.* = .{ .shape = index(m, j), .hz = c.front[j + 1] * 0.01, .sync = index(m, j + 2) };
        }
        for (&c.gen.motion, 0..) |*lane, i| {
            const j = P.motion(i);
            lane.length = index(m, j);
            lane.sync = index(m, j + 1);
            lane.chance = m.heard(j + 2) * 0.01;
            for (0..16) |k| {
                lane.values[k] = m.heard(P.step(i, k)) * 0.01;
                lane.probability[k] = m.heard(P.step(i, k) + 1) * 0.01;
            }
        }
        c.mod_count = 0;
        for (0..P.slots) |k| {
            const r = P.route(k);
            const source = index(m, r);
            if (source == 0) continue;
            const depth = m.heard(r + 2);
            if (depth == 0) continue;
            c.routes[c.mod_count] = .{ .from = source, .to = index(m, r + 1), .depth = depth * 0.01 };
            c.mod_count += 1;
        }
        fx.prepare(.{
            .chorus = c.unit(.chorus),
            .delay = c.unit(.delay),
            .time = index(m, ix(.time)),
            .feedback = c.unit(.feedback),
            .reverb = c.unit(.reverb),
            .size = c.unit(.size),
            .bass = c.val(.bass),
            .treble = c.val(.treble),
        }, bpm);
    }
};
const Display = struct {
    count: Atomic(u32) = .init(0),
    notes: [capacity]Atomic(u8) = @splat(.init(255)),
    steps: [4]Atomic(u8) = @splat(.init(255)),
};
const Voice = struct {
    card: Card = .{},
    gen: Mod = .{},
    values: Mod.Values = .{},
    active: bool = false,
    held: bool = false,
    since: u64 = 0,
    pitch: f32 = 0,
    key_pitch: f32 = 0,
    velocity: f32 = 0,
    random: f32 = 0,
    next: usize = 0,
    selected: usize = 0,
    gain: Pair = @splat(0),
    increment: Pair = @splat(0),
    envelope: f32 = 0,
    env_inc: f32 = 0,
    // Stable deviations belong to slots. Changing the key never rolls a new card.
    const tolerance = [capacity]f32{ 0.54, -0.77, 0.26, -0.38, -0.92, 0.88, 0.08, -0.14 };
    fn boot(v: *Voice, k: usize) void {
        v.* = .{};
        v.card.init(0x90af7b63 +% @as(u32, @intCast(k)) *% 0x21bc537d);
    }
    fn begin(v: *Voice, self: *Self, k: usize, key: anytype, pitch: u7) void {
        const c = &self.config;
        const legato = c.mode == .legato and v.held and v.active and !key.low;
        v.key_pitch = self.keys.pitchOf(pitch);
        if (!v.active or c.glide >= 1) v.pitch = v.key_pitch;
        v.velocity = key.velocity;
        v.since = key.since;
        if (legato) return;
        v.next = 0;
        v.active = true;
        self.seed = self.seed *% 1664525 +% 1013904223;
        v.random = fl(self.seed >> 8) / 8388608 - 1;
        v.gen.trigger(self.seed, 0.17 * tolerance[k] * c.unit(.variation));
        if (c.mode == .rotate) {
            v.selected = self.rotate;
            self.rotate = (self.rotate + 1) % 4;
        }
    }

    fn control(v: *Voice, self: *const Self, k: usize, key: anytype, cv: [4]f32) void {
        const c = &self.config;
        v.values = v.gen.tick(&c.gen, v.held, c.rate, c.bpm, quantum);
        const o = &v.values;
        v.pitch += (v.key_pitch - v.pitch) * c.glide;
        const track = bipolar((v.pitch - 60) / 60);
        const wheel = self.keys.modulation.target(key.lane);
        const src = std.enums.EnumArray(P.Source, f32).init(.{
            .card1 = o.pairs[0],
            .card2 = o.pairs[1],
            .card3 = o.pairs[2],
            .card4 = o.pairs[3],
            .off = 0,
            .amp = o.env[0],
            .env = o.env[1],
            .aux1 = o.env[2],
            .aux2 = o.env[3],
            .lfo1 = o.lfo[0],
            .lfo2 = o.lfo[1],
            .lfo3 = o.lfo[2],
            .lfo4 = o.lfo[3],
            .lfo5 = o.lfo[4],
            .motion_a = o.motion[0],
            .motion_b = o.motion[1],
            .motion_c = o.motion[2],
            .motion_d = o.motion[3],
            .velocity = v.velocity,
            .key = track,
            .wheel = wheel,
            .random = v.random,
            .pressure = @max(key.press, key.axes[@backingInt(Axis.pressure)], self.keys.pressure.target(key.lane)),
            .slide = key.axes[@backingInt(Axis.slide)],
            .timbre = key.axes[@backingInt(Axis.timbre)],
            .cv1 = cv[2],
            .cv2 = cv[3],
            .macro1 = c.unit(.macro1),
            .macro2 = c.unit(.macro2),
            .vibrato = o.lfo[0] * wheel,
            .tremolo = o.env[2] * o.lfo[1],
            .key_low = @max(0, -track),
            .key_high = @max(0, track),
        });
        var delta = Deltas.initFill(0);
        for (c.routes[0..c.mod_count]) |r| delta.values[r.to] += r.depth * src.values[r.from];
        const stack = c.mode == .unison and self.used > 1;
        const side = if (self.used == 1) 0 else 2 * fl(k) / fl(self.used - 1) - 1;
        const cents = if (stack) side * c.unit(.spread) * 18 else 0;
        const pitch = v.pitch + cents * 0.01 + self.keys.bend.target(key.lane) * c.val(.bend) + 12 * (key.axes[@backingInt(Axis.pitch)] + cv[0] + delta.get(.pitch));
        var cfg = Card.Config{
            .sync = @intFromFloat(c.val(.sync)),
            .xmod = clip(c.unit(.xmod) + delta.get(.xmod)),
            .ring = clip(c.unit(.ring) + delta.get(.ring)),
            .noise = clip(c.unit(.noise) + delta.get(.noise)),
            .color = c.unit(.color),
            .noise_balance = c.unit(.noise_balance),
            .ring_balance = c.unit(.ring_balance),
            .drive = clip(c.unit(.drive) + delta.get(.drive)),
            .variation = c.unit(.variation),
            .drift = clip(c.unit(.drift) + delta.get(.drift)),
            .series = c.val(.routing) >= 0.5,
            .balance = clip(c.unit(.balance) + delta.get(.balance)),
        };
        for (&cfg.osc, 0..) |*osc, j| {
            const a = c.front[P.osc(j)..];
            const semis = pitch + a[1] + a[2] * 0.01 + 12 * delta.values[@backingInt(P.Dest.pitch1) + j];
            const level = clip(a[4] * 0.01 + delta.values[@backingInt(P.Dest.level1) + j]);
            osc.* = .{ .wave = @intFromFloat(a[0]), .hz = 440 * @exp2(std.math.clamp((semis - 69) / 12, -10, 6)), .shape = clip(a[3] * 0.01 + delta.get(.shape) + delta.values[@backingInt(P.Dest.shape1) + j]), .level = if (c.mode == .rotate) (if (v.selected == j) level else 0) else level, .balance = clip(a[5] * 0.01 + delta.values[@backingInt(P.Dest.send1) + j]) };

            // The expander follows the pitch of its own VCO (including glide,
            // vibrato and patch intervals) plus a separately tunable interval.
            const b = c.front[P.pair(j)..];
            const companion = semis + b[1] + b[2] * 0.01 + 12 * delta.values[@backingInt(P.Dest.second_pitch1) + j];
            const sweep = 5 * (b[10] * 0.01 * o.pairs[j] + delta.values[@backingInt(P.Dest.local_cut1) + j]);
            cfg.pairs[j] = .{
                .wave = @intFromFloat(b[0]),
                .hz = 440 * @exp2(std.math.clamp((companion - 69) / 12, -10, 6)),
                .shape = clip(b[3] * 0.01 + delta.values[@backingInt(P.Dest.second_shape1) + j]),
                .level = if (c.mode == .rotate and v.selected != j) 0 else clip(b[4] * 0.01 + delta.values[@backingInt(P.Dest.second_level1) + j]),
                .follow = b[5] >= 0.5,
                .mode = @intFromFloat(b[6]),
                .cutoff = std.math.clamp(b[7] * @exp2(std.math.clamp(sweep, -12, 12)), 16, 20000),
                .resonance = clip(b[8] * 0.01 + delta.values[@backingInt(P.Dest.local_res1) + j]),
                .morph = clip(b[9] * 0.01 + delta.values[@backingInt(P.Dest.local_sweep1) + j]),
                .gain = 1 - b[15] * 0.01 * (1 - o.pairs[j]),
                .drive = cfg.drive,
            };
        }
        for (&cfg.filter, 0..) |*f, j| {
            const a = c.front[P.filter(j)..];
            const depth = cv[1] + (v.pitch - 60) / 12 * a[6] * 0.01 + 5 * (o.env[1] * a[5] * 0.01 + delta.values[@backingInt(P.Dest.a_cut) + j]);
            f.* = .{ .model = @intFromFloat(a[0]), .cutoff = std.math.clamp(a[1] * @exp2(std.math.clamp(depth, -12, 12)), 16, 20000), .resonance = clip(a[2] * 0.01 + delta.values[@backingInt(P.Dest.a_res) + j]), .drive = a[3] * 0.01, .morph = clip(a[4] * 0.01 + delta.values[@backingInt(P.Dest.a_morph) + j]) };
        }
        v.card.update(&cfg, c.rate);
        const pan = bipolar(side * c.unit(.spread) + delta.get(.pan));
        var volume = std.math.clamp(1 + delta.get(.level), 0, 2) * (1 - (1 - v.velocity) * c.unit(.velocity));
        if (stack) volume /= @sqrt(fl(self.used));
        if (c.mode == .rotate) volume *= 1.75;
        const gain = Pair{ @sqrt(1 - pan), @sqrt(1 + pan) } * both(volume * o.env[0]);
        v.increment = (gain - v.gain) * both(1.0 / @as(f32, quantum));
        v.env_inc = (o.env[0] - v.envelope) / quantum;
    }
};

keys: Voices = .{ .cards = .turn },
config: Config = .{},
fx: *Fx,
used: usize = 0,
poly: usize = 0,
voices: [capacity]Voice = undefined,
seed: u32 = 1,
rotate: usize = 0,
dc: Pair = @splat(0),
volume: f32 = 0,
display: Display = .{},
// Main thread only.
page: usize = 0,
rack_page: usize = 0,
program: usize = 0,
matrix_page: usize = 0,
motion_lane: usize = 0,
motion_prob: bool = false,
envelope_page: usize = 0,

pub fn create(a: std.mem.Allocator, rate: f32) !*Self {
    const s = try a.create(Self);
    errdefer a.destroy(s);
    s.* = .{ .fx = try Fx.create(a, rate) };
    for (&s.voices, 0..) |*v, k| v.boot(k);
    return s;
}
pub fn destroy(s: *Self, a: std.mem.Allocator) void {
    s.fx.destroy(a);
    a.destroy(s);
}

fn prepare(s: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context) void {
    if (in.rewired) {
        s.keys.clear();
        s.fx.reset();
        s.used = 0;
        s.dc = both(0);
        s.seed = 1;
    }
    const before = s.config.mode;
    s.config.update(m, s.fx, @floatCast(ctx.tempo));
    const n = std.math.clamp(index(m, ix(.voices)), 1, capacity);
    const used = switch (s.config.mode) {
        .mono, .legato => 1,
        else => n,
    };
    const poly = if (s.config.mode == .unison) 1 else used;
    _ = s.keys.retune(ctx.tuning);
    if (s.used != used or before != s.config.mode) {
        s.used = used;
        s.poly = poly;
        s.rotate = 0;
        s.keys.recallLast(poly);
        s.keys.next = s.keys.count % poly;
        for (&s.voices, 0..) |*v, k| v.boot(k);
    }
    for (s.voices[0..used], 0..) |*v, k| {
        const key = &s.keys.list[k % poly];
        if (key.note) |nkey| v.key_pitch = s.keys.pitchOf(nkey.pitch);
    }
}
pub fn process(s: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) s.prepare(m, in, ctx);
    const c = &s.config;
    const notes = in.notes[0..in.note_count];
    const events = for (notes) |l| {
        if (l.count != 0 or l.turns != 0) break true;
    } else false;
    const reach = 1 - @exp(-1000 / m.rate);
    var count: u32 = 0;
    var last: ?*Voice = null;
    for (from..to) |i| {
        if (events) s.keys.receive(notes, i, s.poly, c.mode == .legato);
        count = 0;
        last = null;
        var sum = both(0);
        var env: f32 = 0;
        for (s.voices[0..s.used], 0..) |*v, k| {
            const key = &s.keys.list[k % s.poly];
            if (key.note) |note| {
                if (!v.held or key.since != v.since) v.begin(s, k, key, note.pitch);
            } else if (v.held) v.next = 0;
            v.held = key.note != null;
            if (!v.active) continue;
            if (v.next == 0) {
                const cv = [4]f32{ std.math.clamp(in.cvAt(1, 0, i), -10, 10), std.math.clamp(in.cvAt(2, 0, i), -10, 10), bipolar(in.cvAt(3, 0, i)), bipolar(in.cvAt(4, 0, i)) };
                v.control(s, k, key, cv);
                v.next = quantum;
            }
            v.gain += v.increment;
            v.envelope += v.env_inc;
            sum += both(v.card.tick()) * v.gain;
            v.next -= 1;
            if (v.next == 0 and !v.values.active) {
                v.active = false;
                v.gain = both(0);
                v.envelope = 0;
                continue;
            }
            env = @max(env, v.envelope);
            if (last == null or v.since > last.?.since) last = v;
            count += 1;
        }
        s.dc += (sum - s.dc) * both(36 / m.rate);
        if (count == 0) s.dc = both(0);
        const wet = s.fx.tick(sum - s.dc);
        s.volume += (c.unit(.volume) - s.volume) * reach;
        const out = wet * both(0.74 * s.volume);
        m.out[0].audio.data[0][i] = Module.finite(out / @sqrt(both(1) + out * out));
        m.out[1].cv.data[0][i] = env;
        m.out[2].cv.data[0][i] = if (last) |v| v.values.lfo[0] else 0;
        m.out[3].cv.data[0][i] = if (last) |v| v.values.motion[0] else 0;
    }
    for (&s.display.notes, 0..) |*p, k| {
        const key = s.keys.list[k % s.poly];
        p.store(if (k < s.used and key.note != null) key.note.?.pitch else 255, .monotonic);
    }
    for (&s.display.steps, 0..) |*p, k| p.store(if (last) |v| v.values.steps[k] else 255, .monotonic);
    s.display.count.store(count, .release);
}
test {
    _ = @import("ion_tests.zig");
}
