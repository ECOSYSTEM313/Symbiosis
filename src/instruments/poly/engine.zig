//! Integrated fixed-card instruments. The rack receives stereo output only.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Voices = @import("../../rack/voices.zig");
const sig = @import("../../rack/signal.zig");
const c = @import("circuits.zig");
pub const P = @import("params.zig");
const Self = @This();
const clamp = std.math.clamp;
const both = sig.both;
const Axis = @import("midi").Mpe.Axis;
fn fl(x: anytype) f32 {
    return @floatFromInt(x);
}
const Traveler = @import("traveler.zig");
const Helix = @import("helix.zig");
const Body = union(enum) {
    helix_f8: Helix.Voice,
    none,
    keys: @import("keys.zig").Voice,
    mallet: @import("mallet.zig").Voice,
};
const Card = struct {
    body: Body = .none,
    voicing: @import("voicing.zig") = .{},
    artemis: @import("artemis.zig").Voice = .{},
    octavia: @import("octavia.zig").Voice = .{},
    traveler: Traveler.Voice = .{},
    note: u7 = 60,
    osc: [3]c.Osc = @splat(.{}),
    filter: [2]c.Filter = @splat(.{}),
    amp: c.Env = .{},
    env: c.Env = .{},
    pitch: f32 = 0,
    pressure: f32 = 0,
    seed: u32 = 1,
    held: bool = false,
    since: u64 = 0,
    velocity: f32 = 0,
    drift: f32 = 0,
    sample: f32 = 0,
    cut: f32 = 0,
    dac: f32 = 0,
    fn tick(v: *Card, ceres: bool, p: []const f32, sr: f32, engine: i32, lf: f32, hz: f32, fc: f32) f32 {
        const pw = lf * p[35] * 0.004;
        const a = v.osc[0].tick(hz / sr, p[14] * 0.01 + pw, ceres);
        const b = v.osc[1].tick(hz / sr * @exp2((p[19] + p[20] * 0.01) / 12), p[18] * 0.01 - pw, ceres);
        const x = a.saw * p[12] + a.pulse * p[13] + a.sub * p[15];
        const y = b.saw * p[16] + b.pulse * p[17];
        const drive = 0.65 + p[26] * 0.029;
        const res = p[25] * 0.01;
        if (!ceres) {
            v.seed = v.seed *% 1664525 +% 1013904223;
            const noise = fl(v.seed >> 8) / 8388608 - 1;
            const mix = (x + y + b.tri * p[21] + a.saw * b.pulse * p[22] + noise * p[23]) * 0.005;
            const shape: c.Shape = switch (engine) {
                0 => .ladder,
                1 => .ota,
                else => .chip,
            };
            return v.filter[0].tick(shape, sr, mix, fc, res, drive);
        }
        // Both paths keep running so the hybrid crossfade never wakes a cold filter.
        const tri = v.osc[2].tick(hz / sr, p[14] * 0.01 - pw, false);
        const dco = v.filter[0].tick(.diode, sr, (x + y) * 0.005, fc, res, drive);
        const vco = v.filter[1].tick(.ota, sr, (tri.tri * p[21] + tri.saw * p[12] + tri.pulse * p[13]) * 0.009, fc * @exp2(tri.tri * p[23] * 0.04), res, drive);
        return switch (engine) {
            0 => dco,
            1 => vco,
            else => dco + (vco - dco) * p[22] * 0.01,
        };
    }
};

// Each byte is a sounding MIDI key plus one, or zero for a closed gate.
upper: std.atomic.Value(u64) = .init(0),
display: std.atomic.Value(u64) = .init(0),
keys: Voices = .{ .cards = .turn },
cards: [16]Card = @splat(.{}),
fx: c.Ensemble = .{},
page: usize = 0, // UI thread only
used: usize = 0,
poly: usize = 0,
mode: i32 = -1,
p: [60]f32 = undefined,
helix: Helix.Plan = undefined,
choir: Traveler.Choir = .{},
lfo: f32 = 0,
clock: f64 = 0,
step: usize = 0,
pub fn create(a: std.mem.Allocator) !*Self {
    const x = try a.create(Self);
    x.* = .{};
    return x;
}
pub fn destroy(x: *Self, a: std.mem.Allocator) void {
    a.destroy(x);
}
fn prepare(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context) void {
    if (in.rewired) {
        x.keys.clear();
        x.used = 0;
        x.fx = .{};
        x.choir = .{};
        x.lfo = 0;
        x.clock = 0;
        x.step = 0;
    }
    _ = x.keys.retune(ctx.tuning);
    _ = m.follow(ctx.frames);
    for (x.p[0..m.about.params.len], m.about.params, 0..) |*p, desc, j| p.* = if (desc.log) @exp2(m.smooth[j]) else m.smooth[j];
    if (m.kind == .helix_f8) x.helix.set(&x.p, m.rate);
    const limit: usize = @intCast(m.nearest(0));
    const mode = m.nearest(1);
    const used = switch (mode) {
        1, 3 => @min(limit, 4),
        2 => if (limit == 1) 1 else limit - limit % 2,
        4 => 1,
        else => limit,
    };
    const poly: usize = switch (mode) {
        2 => @max(1, used / 2),
        3, 4, 5 => 1,
        else => used,
    };
    if (x.used != used or mode != x.mode) {
        x.used = used;
        x.mode = mode;
        x.poly = poly;
        x.keys.recallLast(poly);
        x.keys.next = x.keys.count % poly;
        for (&x.cards, 0..) |*v, k| {
            v.* = .{ .drift = fl(k) / 8, .seed = @as(u32, @intCast(k + 1)) *% 2654435761 };
            v.body = switch (m.kind) {
                .helix_f8 => .{ .helix_f8 = .{} },
                .keys => .{ .keys = .{ .seed = v.seed } },
                .mallet => .{ .mallet = .{ .seed = v.seed } },
                else => .none,
            };
            v.artemis.seed = v.seed;
            v.octavia.seed = v.seed;
            v.octavia.b.phase = @mod(0.21 + 0.05 * fl(k), 1);
            v.osc[1].phase = 0.21 + 0.05 * fl(k);
        }
    }
}
fn selected(x: *const Self, dir: i32) ?usize {
    var order: [16]usize = undefined;
    var n: usize = 0;
    for (x.keys.list[0..x.poly], 0..) |key, j| if (key.note) |note| {
        var q = n;
        while (q > 0 and x.keys.list[order[q - 1]].note.?.pitch > note.pitch) : (q -= 1) order[q] = order[q - 1];
        order[q] = j;
        n += 1;
    };
    if (n == 0) return null;
    const step = if (dir == 3 and n > 1) x.step % (2 * n - 2) else x.step % n;
    return order[if (dir == 2) n - 1 - step else if (step >= n) 2 * n - 2 - step else step];
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) x.prepare(m, in, ctx);
    const p = &x.p;
    const sr = m.rate;
    const ceres = m.kind == .ceres;
    const struck = m.kind == .mallet or m.kind == .keys;
    const style = if (struck) m.nearest(48) else 0;
    // Pressure also moves the pickup through its nonlinear response. Allow
    // enough VCA range to keep the gesture audible as the pickup compresses.
    const touch_gain: f32 = if (struck) 0.38 else if (m.kind == .traveler) 0.32 else 0.2;
    const engine = m.nearest(2);
    const arp = m.nearest(46);
    const fx = m.nearest(43);
    const dac: f32 = if (ceres) switch (m.nearest(42)) {
        1 => 600,
        2 => 1200,
        3 => 2400,
        else => sr,
    } else sr;
    const notes = in.notes[0..in.note_count];
    const rate = ctx.tempo / 60 * @exp2(@as(f64, @floatFromInt(m.nearest(47)))) / sr;
    const glide = if (p[3] < 0.1) 1 else 1 - @exp(-5000 / (sr * p[3]));
    for (from..to) |i| {
        const was = x.keys.count;
        x.keys.receive(notes, i, x.poly, false);
        if (was == 0 or (ctx.jump and i == 0)) {
            x.step = 0;
            x.clock = 0;
        }
        const chosen = if (arp == 0) null else x.selected(arp);
        x.lfo += p[40] * 0.1 / sr;
        x.lfo -= @floor(x.lfo);
        const lf = @sin(std.math.tau * x.lfo);
        if (m.kind == .traveler) x.choir.advance(sr, @exp2(lf * p[41] / 4000));
        var sum = both(0);
        for (x.cards[0..x.used], 0..) |*v, k| {
            const key = &x.keys.list[k % x.poly];
            const gate = key.note != null and (arp == 0 or (chosen == k % x.poly and x.clock < 0.68));
            const start = gate and (!v.held or v.since != key.since);
            v.held = gate;
            if (!gate and v.amp.value == 0) continue;
            const spread = if (x.used == 1) 0 else 2 * fl(k) / fl(x.used - 1) - 1;
            const stack = if (x.mode == 2 and x.used > 1) @as(f32, if (k < x.poly) -1 else 1) else if (x.mode == 5 or x.mode == 3) spread else 0;
            if (key.note) |note| {
                const target = x.keys.pitchOf(note.pitch) + if (x.mode == 3 and k != 0) p[7 + k] else 0;
                if (v.pitch == 0 and v.since == 0) v.pitch = target;
                v.pitch += (target - v.pitch) * glide;
            }
            if (start) {
                v.note = @intFromFloat(clamp(@round(x.keys.pitchOf(key.note.?.pitch) + if (x.mode == 3 and k != 0) p[7 + k] else 0), 0, 127));
                v.since = key.since;
                v.velocity = key.velocity;
                v.dac = 1;
            }
            const force = clamp(@max(key.press, key.axes[@backingInt(Axis.pressure)], x.keys.pressure.target(key.lane)), 0, 1);
            const pressure = force / (1.6 - 0.6 * force);
            v.pressure += (pressure - v.pressure) * (1 - @exp(-85 / sr));
            const wheel = x.keys.modulation.target(key.lane);
            v.drift += (0.11 + 0.011 * fl(k)) / sr;
            v.drift -= @floor(v.drift);
            const pitch = if (p[4] > 0.5) @round(v.pitch) else v.pitch;
            const cents = stack * p[5] * 0.35 + @sin(std.math.tau * v.drift) * p[7] * 0.08 + lf * (p[41] * 0.3 + wheel * 55);
            const bend = x.keys.bend.target(key.lane) * 2 + 12 * (key.axes[@backingInt(Axis.pitch)] + in.cvAt(1, 0, i));
            const hz = 440 * @exp2(clamp((pitch - 69 + bend + cents * 0.01) / 12, -9, 6));
            const amp = v.amp.tick(sr, gate, start, p[36], p[37], p[38] * 0.01, p[39]);
            const contour = v.env.tick(sr, gate, start, p[29], p[30], p[31] * 0.01, p[32]);
            v.dac += dac / sr;
            if (v.dac >= 1) {
                v.dac -= @floor(v.dac);
                v.sample = if (dac < sr) @round(contour * 255) / 255 else contour;
            }
            v.cut += (v.sample - v.cut) * (if (dac < sr) 1 - @exp(-4200 / sr) else 1);
            const sweep = (pitch - 60) * p[27] / 1200 + p[28] * 0.06 * v.cut + v.pressure * p[33] * 0.04 + in.cvAt(2, 0, i) + if (ceres or struck) 0 else lf * p[42] * 0.015;
            const fc = p[24] * @exp2(clamp(sweep, -12, 12));
            const y = switch (m.kind) {
                .keys, .mallet => blk: {
                    const raw = switch (v.body) {
                        inline .keys, .mallet => |*model| model.tick(p, sr, hz, lf, start, gate, v.velocity, v.pressure, engine),
                        .none, .helix_f8 => unreachable,
                    };
                    break :blk v.voicing.tick(style, sr, raw, fc, p[25], p[26]);
                },
                .helix_f8 => v.body.helix_f8.tick(&x.helix, p, sr, hz, fc, lf, contour, start, gate, v.velocity, v.pressure),
                .artemis => v.artemis.tick(p, sr, hz, fc, lf, contour, v.pressure, start, engine),
                .octavia => v.octavia.tick(p, sr, hz, fc, lf, start, engine),
                .traveler => v.traveler.tick(p, sr, hz, fc, lf, x.choir.phase(v.note), start, v.velocity, v.pressure),
                else => v.tick(ceres, p, sr, engine, lf, hz, fc),
            };
            const gain = amp * (1 + (v.velocity - 1) * p[34] * 0.01) * (1 + v.pressure * touch_gain);
            const pan = spread * p[6] * 0.009;
            sum += sig.Pair{ @sqrt(1 - pan), @sqrt(1 + pan) } * both(y * gain);
        }
        if (arp != 0) {
            x.clock += rate;
            if (x.clock >= 1) {
                x.step +%= 1;
                x.clock -= 1;
            }
        }
        if (struck) {
            // Suitcase-style stereo motion for the tine. The reed and other
            // models vary both channels together and remain centered.
            const depth = p[42] * 0.005;
            const r = if (m.kind == .keys and engine == 2) -lf else lf;
            sum *= sig.Pair{ 1 - depth * (1 - lf), 1 - depth * (1 - r) };
        }
        const wet = x.fx.tick(sr, sum, fx, p[44] * 0.01, p[45] * 0.01);
        const out = wet * both(p[11] * 0.006 / @sqrt(fl(x.used / x.poly)));
        m.out[0].audio.data[0][i] = Module.finite(out / @sqrt(both(1) + out * out));
    }

    if (to == ctx.frames) {
        var notes_on: [2]u64 = .{ 0, 0 };
        for (x.cards[0..x.used], 0..) |v, k| if (v.held) {
            notes_on[k / 8] |= (@as(u64, v.note) + 1) << @intCast(8 * (k % 8));
        };
        x.display.store(notes_on[0], .monotonic);
        x.upper.store(notes_on[1], .monotonic);
    }
}
