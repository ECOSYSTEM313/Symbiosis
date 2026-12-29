//! Modulation shared by the eight slots on a voice. Only live routes are
//! evaluated. Tempo-locked clocks use the song position after seeks.
const std = @import("std");
const P = @import("parsec_params.zig");
const Bus = @import("parsec_bus.zig");
const Module = @import("module.zig");
const sig = @import("signal.zig");

pub fn amount(m: *const Module, i: usize) f32 {
    return m.smooth[i] * 0.01;
}
pub fn pick(m: *const Module, i: usize) u8 {
    return @intCast(m.nearest(i));
}
fn sync(m: *const Module, i: usize) f32 {
    return Bus.sync_beats[pick(m, i)];
}

pub fn setupBus(m: *const Module) Bus.Params {
    var p = Bus.Params{
        .routing = pick(m, P.master(.routing)),
        .blend = amount(m, P.master(.blend)),
        .delay_mode = pick(m, P.master(.delay_mode)),
        .send = amount(m, P.master(.send)),
        .energy = amount(m, P.master(.energy)),
        .tone = amount(m, P.master(.tone)),
        .drive = amount(m, P.master(.drive)),
    };
    for (&p.macros, 0..) |*macro, i| macro.* = amount(m, P.master(.orbit) + i);
    for (&p.matrix, 0..) |*row, i| for (row, 0..) |*v, j| {
        v.* = amount(m, P.matrix(i, j));
    };
    for (&p.filters, &p.delays, 0..) |*filter, *delay, i| {
        filter.* = .{
            .mode = pick(m, P.filter(i, .mode)),
            .cutoff = @exp2(m.smooth[P.filter(i, .cutoff)]),
            .resonance = amount(m, P.filter(i, .reso)),
            .drive = amount(m, P.filter(i, .drive)),
            .mix = amount(m, P.filter(i, .mix)),
            .morph = amount(m, P.filter(i, .morph)),
        };
        delay.* = .{
            .time_ms = @exp2(m.smooth[P.delay(i, .time)]),
            .beats = sync(m, P.delay(i, .sync)),
            .feedback = amount(m, P.delay(i, .feedback)),
            .tone = amount(m, P.delay(i, .tone)),
            .mix = amount(m, P.delay(i, .mix)),
            .pan = amount(m, P.delay(i, .pan)),
            .gate = amount(m, P.delay(i, .gate)),
        };
    }
    return p;
}

fn random(x: u32) f32 {
    var v = (x ^ (x >> 16)) *% 0x7feb352d;
    v = (v ^ (v >> 15)) *% 0x846ca68b;
    return @as(f32, @floatFromInt(@as(i32, @bitCast(v ^ (v >> 16))))) / 2147483648.0;
}
fn wave(shape: u8, phase: f64, seed: u32) f32 {
    const p: f32 = @floatCast(phase - @floor(phase));
    return switch (shape) {
        0 => @sin(std.math.tau * p),
        1 => 1 - 4 * @abs(p - 0.5),
        2 => 2 * p - 1,
        3 => 1 - 2 * p,
        4 => if (p < 0.5) 1 else -1,
        else => blk: {
            const k = seed +% @as(u32, @intFromFloat(@mod(@floor(phase), 4294967296.0)));
            const a = random(k);
            break :blk if (shape == 5) a else a + (random(k +% 1) - a) * p * p * (3 - 2 * p);
        },
    };
}

const Route = struct { src: u8, target: u8, dest: u8, depth: f32 };
pub const Mod = struct {
    values: [P.destinations.len]f32 = @splat(0),
    pub inline fn at(self: *const Mod, dest: P.Dest) f32 {
        return self.values[@backingInt(dest)];
    }
};
pub const Matrix = struct {
    phases: [P.count_lfo]f64 = @splat(0),
    grid: [4]f64 = @splat(0),
    values: [P.sources.len]f32 = @splat(0),
    links: [P.count_mod]Route = undefined,
    count: usize = 0,
    /// Slots with a level route must keep running at zero base level.
    playing: [8]bool = @splat(false),

    pub fn prepare(self: *Matrix, m: *const Module, ctx: *const sig.Context) void {
        const seconds = @as(f64, @floatFromInt(ctx.frames)) / ctx.rate;
        const beats = seconds * ctx.tempo / 60;
        for (&self.phases, 0..) |*phase, i| {
            const period = sync(m, P.lfo(i, .sync));
            if (period > 0 and ctx.playing) phase.* = ctx.position / (960 * @as(f64, period));
            self.values[11 + i] = wave(pick(m, P.lfo(i, .wave)), phase.*, 0x45a63 * @as(u32, @intCast(i + 1))) * amount(m, P.lfo(i, .amount));
            phase.* += if (period > 0) beats / period else seconds * (@exp2(m.smooth[P.lfo(i, .rate)]) * 0.01);
        }
        for (&self.grid, 0..) |*phase, i| {
            const first = P.lane(i);
            const period = sync(m, first);
            if (period > 0 and ctx.playing) phase.* = ctx.position / (960 * @as(f64, period));
            const step: usize = @intFromFloat(@mod(@floor(phase.*), @as(f64, @floatFromInt(pick(m, first + 1)))));
            self.values[41 + i] = amount(m, first + 2 + step);
            phase.* += if (period > 0) beats / period else beats * 4;
        }
        self.count = 0;
        self.playing = @splat(false);
        for (0..P.count_mod) |i| {
            const src = pick(m, P.route(i, .source));
            const depth = amount(m, P.route(i, .depth));
            if (src == 0 or depth == 0) continue;
            const target = pick(m, P.route(i, .target));
            const dest = pick(m, P.route(i, .dest));
            if (dest == @backingInt(P.Dest.level)) {
                if (target == 0) self.playing = @splat(true) else self.playing[target - 1] = true;
            }
            self.links[self.count] = .{ .src = src, .dest = dest, .target = target, .depth = depth };
            self.count += 1;
        }
    }

    pub fn apply(self: *Matrix, result: *[8]Mod, voice: [10]f32) void {
        self.values[1..11].* = voice;
        result.* = @splat(.{});
        for (self.links[0..self.count]) |route| {
            const value = self.values[route.src] * route.depth;
            if (route.target == 0) {
                for (result) |*slot| slot.values[route.dest] += value;
            } else result[route.target - 1].values[route.dest] += value;
        }
    }
};

/// Two full ADSRs always advance together, even at the ends of the crossfade.
pub const Shape = struct {
    attack: f32,
    decay: f32,
    sustain: f32,
    release: f32,
    fn init(m: *const Module, start: usize) Shape {
        const dt = 1000 / m.rate;
        return .{
            .attack = dt / @exp2(m.smooth[start]),
            .decay = 1 - @exp(-5 * dt / @exp2(m.smooth[start + 1])),
            .sustain = amount(m, start + 2),
            .release = @exp(-9 * dt / @exp2(m.smooth[start + 3])),
        };
    }
};
pub const Envelope = struct {
    a: Shape,
    b: Shape,
    blend: f32,
    vel: f32,
    key: f32,
    pub fn init(m: *const Module, start: usize) Envelope {
        return .{ .a = .init(m, start), .b = .init(m, start + 4), .blend = amount(m, start + 8), .vel = amount(m, start + 9), .key = amount(m, start + 10) };
    }
    pub fn mix(self: *const Envelope, velocity: f32, key: f32) f32 {
        return self.blend + self.vel * velocity + self.key * key;
    }
};
const Stage = struct {
    v: f32 = 0,
    rising: bool = true,
    fn tick(self: *Stage, p: *const Shape, gate: bool) f32 {
        if (!gate) {
            self.v *= p.release;
            if (self.v < 0.0001) self.v = 0;
        } else if (self.rising) {
            self.v = @min(1, self.v + p.attack);
            self.rising = self.v < 1;
        } else self.v += (p.sustain - self.v) * p.decay;
        return self.v;
    }
};
pub const Pair = struct {
    a: Stage = .{},
    b: Stage = .{},
    pub fn tick(self: *Pair, p: *const Envelope, gate: bool, blend: f32) f32 {
        const a = self.a.tick(&p.a, gate);
        const b = self.b.tick(&p.b, gate);
        return a + (b - a) * std.math.clamp(blend, 0, 1);
    }
    pub fn done(self: *const Pair) bool {
        return self.a.v == 0 and self.b.v == 0;
    }
};
