//! MegaParsec's non-string slots. The oscillator cores are shared with
//! GLIESE. Each slot maps its four continuous controls into that engine
//! and its variant selects a field, character, warp, grain body or algorithm.
const std = @import("std");
const synth = @import("synth");
const m = synth.math;

pub const Kind = enum { space, va, wavetable, granular, terrain, fm };
pub const Params = struct {
    kind: Kind,
    hz: f32,
    rate: f32,
    tone: f32 = 0.5,
    morph: f32 = 0.5,
    detail: f32 = 0.5,
    aux: f32 = 0.5,
    variant: u8 = 0,
    mod: f32 = 0,
    /// Borrowed for one frame. The host advances head once per sample.
    live: ?*const [synth.Granular.Live.size]f32 = null,
    head: usize = 0,
};

/// Build the shared tables before audio starts.
pub fn prepare() void {
    synth.Wavetable.prepare();
    synth.Granular.prepare();
    synth.Terrain.prepare();
}

fn unit(x: f32) f32 {
    return @min(1, @max(0, x));
}

pub const Tone = struct {
    seed: u32 = 1,
    active: ?Kind = null,
    variant: u8 = undefined,
    live: bool = undefined,
    clock: u5 = undefined,
    dc: m.Pair = undefined,
    space: synth.Space = undefined,
    va: synth.Analog = undefined,
    va_setup: synth.Analog.Setup = undefined,
    table: synth.Wavetable = undefined,
    table_setup: synth.Wavetable.Setup = undefined,
    terrain: synth.Terrain = undefined,
    fm: synth.Fm = undefined,
    fm_setup: synth.Fm.Setup = undefined,
    cloud: synth.Granular = undefined,
    tuned: f32 = undefined,

    /// Lazy restart. Voice stealing never clears unused engines, the FM
    /// partial table or the grain pool.
    pub fn reset(self: *Tone, seed: u32) void {
        self.seed = seed;
        self.active = null;
    }

    pub fn tick(self: *Tone, p: Params) [2]f32 {
        const rate = @min(768000, @max(8000, p.rate));
        const hz = @min(0.45 * rate, @max(1, p.hz * (1 + 0.5 * @min(1, @max(-1, p.mod)))));
        const tone = unit(p.tone);
        const morph = unit(p.morph);
        const detail = unit(p.detail);
        const aux = unit(p.aux);
        const v = @min(39, p.variant);
        const live = p.kind == .granular and p.live != null;
        const first = self.active != p.kind or self.live != live;
        const changed = first or v != self.variant;
        if (first) {
            self.active = p.kind;
            self.live = live;
            self.dc = m.both(0);
            self.clock = @truncate(self.seed);
        }
        self.clock +%= 1;
        self.variant = v;
        // Recompute detune/pan and modal coefficients at control rate.
        // Phases, FM, wave shape and frame interpolation run at audio rate.
        const refresh = self.clock == 0;
        const raw: m.Pair = switch (p.kind) {
            .space => blk: {
                if (first) self.space = .{ .seed = self.seed };
                const s = synth.Space.Setup.init(.{
                    .field = @fromBackingInt(@intCast(v % 18)),
                    .path = @fromBackingInt(@intFromFloat(@round(4 * aux))),
                    .density = 0.35 + 3.55 * tone * tone,
                    .warp = detail * 0.85,
                    .z_ratio = if (v < 18) 2 else 4,
                    .chaos = if (v < 18) 0 else detail * 0.55,
                    .fold = if (v < 36) 0 else 0.42,
                });
                break :blk m.both(self.space.tick(&s, hz, morph, rate));
            },
            .va => blk: {
                if (first) self.va = .{};
                const s = &self.va_setup;
                const detune = aux * aux * 0.36;
                if (changed or (refresh and s.p.detune != detune)) {
                    s.* = synth.Analog.Setup.init(.{
                        .model = @fromBackingInt(@intCast(v % 5)),
                        .copies = v / 5 + 1,
                        .spread = 0.79,
                        .detune = detune,
                        .shape = 0,
                    });
                }
                s.p.width = 0.05 + 0.9 * morph;
                s.p.fold = 0.78 * detail * detail;
                const shape = 5 * tone;
                // Opposite saw polarities cancel at their midpoint. Carry
                // the fundamental through that point in quadrature.
                const bridge = @max(0, 1 - @abs(shape - 1.5) * 2);
                const add = if (bridge > 0) m.both(0.46 * bridge * @cos(self.va.phase[0] * m.tau)) else m.both(0);
                break :blk self.va.tick(s, hz, shape, rate) + add;
            },
            .wavetable => blk: {
                if (first) self.table = .{ .seed = self.seed };
                const s = &self.table_setup;
                const detune = 0.16 * detail * detail;
                if (changed or (refresh and (s.p.detune != detune or s.p.spread != aux))) {
                    s.* = synth.Wavetable.Setup.init(.{
                        .warp = @fromBackingInt(@intCast(v % 15)),
                        .copies = 2 + v / 15,
                        .detune = detune,
                        .spread = aux,
                        .scatter = aux * 0.32,
                    });
                }
                s.p.amount = morph;
                break :blk self.table.tick(s, hz, 14 * tone, rate);
            },
            .granular => blk: {
                const gp = synth.Granular.Params{
                    .trigger = switch (v / 9) {
                        1 => .burst,
                        2 => .audio,
                        else => .cloud,
                    },
                    .window = if (v >= 36) .swell else .hann,
                    .body = @fromBackingInt(@intCast(v % 9)),
                    .position = tone,
                    .size_ms = 20 + 310 * morph * morph,
                    .density = 12 + 110 * detail * detail,
                    .spray = aux,
                    .jitter = 0.02 + 0.05 * aux,
                    .reverse = if (v / 9 == 3) 1 else 0,
                    .width = 0.85,
                    .freeze = 1,
                    .body_mix = 0.4,
                    .body_modes = 8,
                    .live = if (p.live) |buffer| .{ .data = buffer, .head = p.head } else null,
                };
                if (changed) {
                    self.cloud.clear();
                    self.cloud.restart(&gp, @bitCast(self.seed), 1, hz, rate);
                    if (gp.trigger != .burst) self.cloud.due = 1;
                }
                if (changed or (refresh and gp.body != .off and @abs(self.tuned - hz) > hz * 0.001)) {
                    self.cloud.tune(&gp, hz, rate);
                    self.tuned = hz;
                }
                break :blk m.both(2) * self.cloud.tick(&gp, hz, rate);
            },
            .terrain => blk: {
                if (first) self.terrain = .{};
                const t = synth.Terrain.Params{
                    .path = @fromBackingInt(@intCast(v % 6)),
                    .x = tone,
                    .radius_x = 0.04 + 0.4 * detail,
                    .radius_y = 0.05 + 0.33 * detail,
                    .rotation = aux,
                    .zoom = 1 + 0.25 * m.fl(v / 6),
                    .spiral = 0.8,
                    .smooth = 0.12,
                };
                break :blk m.both(self.terrain.tick(&t, hz, morph, rate));
            },
            .fm => blk: {
                if (first) self.fm = .{ .seed = self.seed };
                const s = &self.fm_setup;
                if (changed) s.set(.{ .algorithm = v, .wave = .sine });
                s.p.morph = morph;
                // Keep the main carriers at the played pitch. At half
                // spread, all ten operators are integer harmonics.
                if (changed or s.p.ratio[1] != 1 + 2 * detail or s.p.feedback[0] != 0.45 * aux * aux) {
                    for ([_]f32{ 0, 2, 0, 4, 6, 2, 0, 2, 8, 10 }, 0..) |multiple, i| {
                        s.p.ratio[i] = 1 + multiple * detail;
                        s.p.level[i] = 1 - 0.05 * m.fl(i);
                        s.p.feedback[i] = 0.45 * aux * aux;
                    }
                }
                break :blk m.both(self.fm.tick(s, hz, tone * tone * 2.2, rate));
            },
        };
        self.dc += m.both(45 / rate) * (raw - self.dc);
        const out = m.both(1.3) * (raw - self.dc);
        return .{ m.tanh(out[0]), m.tanh(out[1]) };
    }
};

test "MegaParsec oscillator variants make bounded sound and restart deterministically" {
    prepare();
    var voice: Tone = undefined;
    for (std.enums.values(Kind)) |kind| {
        for (0..40) |i| {
            const p = Params{ .kind = kind, .variant = @intCast(i), .hz = 220, .rate = 48000 };
            var samples: [1024][2]f32 = undefined;
            voice.reset(13);
            var peak: f32 = 0;
            for (&samples) |*frame| {
                frame.* = voice.tick(p);
                for (frame.*) |x| {
                    try std.testing.expect(@abs(x) <= 1);
                    peak = @max(peak, @abs(x));
                }
            }
            try std.testing.expect(peak > 1e-5);
            voice.reset(13);
            for (samples) |frame| try std.testing.expectEqual(frame, voice.tick(p));
        }
    }
}

test "MegaParsec live grains replace the internal source and leave no stale tail" {
    prepare();
    var voice = Tone{};
    var ring: [16384]f32 = @splat(0);
    var p = Params{ .kind = .granular, .variant = 2, .hz = 261.6, .rate = 44100, .live = &ring };
    for (0..100) |_| try std.testing.expectEqual([2]f32{ 0, 0 }, voice.tick(p));
    for (&ring, 0..) |*x, i| x.* = @sin(m.tau * m.fl(i) / 128);
    var peak: f32 = 0;
    for (0..2000) |i| {
        p.head = i;
        peak = @max(peak, @abs(voice.tick(p)[0]));
    }
    try std.testing.expect(peak > 0.04);
    @memset(&ring, 0);
    voice.reset(11);
    for (0..1000) |_| try std.testing.expectEqual([2]f32{ 0, 0 }, voice.tick(p));
}
