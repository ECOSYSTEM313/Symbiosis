//! Shared clock, voice state, interpolation, display and retrospective capture.
const std = @import("std");
const Module = @import("../rack/module.zig");
const sig = @import("../rack/signal.zig");
const catalog = @import("catalog.zig");
pub const Kind = catalog.Kind;
pub const describe = catalog.describe;
pub const curve_start = catalog.curve_start;
pub const flow_start = catalog.flow_start;
const Motion = @This();
pub fn create(alloc: std.mem.Allocator, kind: Kind) !*Motion {
    const self = try alloc.create(Motion);
    self.* = .{ .kind = kind, .capture = .{ .channels = @min(3, describe(kind).out.len) } };
    return self;
}
const c = @import("common.zig");
const Field = @import("physics.zig");
const Systems = @import("systems.zig");
const Osc = @import("oscillator.zig");
const Signal = @import("signal.zig");
const Events = @import("events.zig");
pub const Capture = @import("capture.zig");
const Point = [11]f32;
const Voice = struct {
    r: c.Random = .{},
    first: bool = true,
    phase: f64 = 0,
    cycles: u64 = 0,
    sim: f64 = 1,
    reset_high: bool = false,
    hit_high: bool = false,
    impulse: f32 = 0,
    osc: Osc = .{},
    field: Field = .{},
    system: Systems = .{},
    signal: Signal = .{},
    before: Point = @splat(0),
    after: Point = @splat(0),
    fn reset(v: *Voice, seed: usize, i: usize) void {
        v.* = .{ .r = .{ .state = @intCast(seed + 7919 * i) } };
        // Perturb the initial conditions without consuming the particle stream.
        var rng = v.r;
        v.system.q[0] += rng.signed() * 0.1;
        for (&v.system.state) |*x| x.* = c.unit(x.* + rng.signed() * 0.04);
    }
    fn sample(v: *Voice, k: Kind, p: *const c.Params, hz: f64, rate: f32, in: [6]f32, slew: f32) Point {
        var out: Point = @splat(0);
        if (k.family() == .signal) {
            out[0..4].* = v.signal.tick(k, p, in, rate);
            return out;
        }
        const edge = v.first or v.phase >= 1;
        if (v.phase >= 1) {
            v.phase -= @floor(v.phase);
            v.cycles +%= 1;
        }
        const phase: f32 = @floatCast(v.phase);
        const speed = hz * @exp2(@as(f64, std.math.clamp(in[1], -5, 5)));
        v.phase += @min(0.49, speed / rate);
        switch (k.family()) {
            .oscillator => out[0..4].* = v.osc.tick(k, p, &v.r, phase, edge, v.cycles, in[2], in[3], slew),
            .nature, .chaos, .life => {
                const field = k.family() == .nature;
                const continuous = field or Systems.continuous(k);
                if (if (continuous) v.sim >= 1 else edge) {
                    v.before = v.after;
                    if (field) {
                        v.after = v.field.step(k, p, &v.r, @floatCast(speed), in[2], in[3], v.impulse);
                        v.impulse = 0;
                    } else if (continuous) {
                        v.after[0..4].* = v.system.integrate(k, p, @floatCast(speed), in[2]);
                    } else v.after[0..4].* = v.system.advance(k, p, &v.r, in[2]);
                    if (v.first) v.before = v.after;
                    if (continuous) v.sim -= 1;
                }
                const t = if (continuous) @as(f32, @floatCast(v.sim)) else phase;
                for (&out, v.before, v.after) |*x, a, b| x.* = c.mix(a, b, t);
                out[9] = v.after[9];
                if (continuous) v.sim += 240.0 / rate;
            },
            else => unreachable,
        }
        v.first = false;
        return out;
    }
};
const Atomic = std.atomic.Value;
pub const Plot = struct {
    pub const size = 96;
    dots: [size]Atomic(u32) = @splat(.init(0)),
    head: Atomic(u32) = .init(0),
    clock: f32 = 0,
    particles: [256]Atomic(u32) = @splat(.init(0)),
    count: Atomic(usize) = .init(0),
    fn pack(x: f32, y: f32) u32 {
        const a: u32 = @intFromFloat(32767 * (1 + c.clip(x)));
        const b: u32 = @intFromFloat(32767 * (1 + c.clip(y)));
        return a | (b << 16);
    }
    fn snapshot(plot: *Plot, field: *const Field) void {
        for (field.pos[0..field.count], 0..) |q, i| plot.particles[i].store(pack(q[0], q[1]), .monotonic);
        plot.count.store(field.count, .release);
    }
    fn put(plot: *Plot, x: f32, y: f32, rate: f32) void {
        plot.clock -= 60;
        if (plot.clock > 0) return;
        plot.clock += rate;
        const i = plot.head.load(.monotonic);
        plot.dots[i % size].store(pack(x, y), .monotonic);
        plot.head.store(i +% 1, .release);
    }
};
kind: Kind,
plot: Plot = .{},
capture: Capture = .{},
params: c.Params = .{},
voices: [sig.voices]Voice = @splat(.{}),
seq: Events = .{},
seed: usize = 0,
playing: bool = false,
bypass: bool = false,
fn tickAt(ctx: *const sig.Context, i: usize) u32 {
    return @intFromFloat(std.math.clamp(ctx.at(@floatFromInt(i)), 0, 4294967294));
}
pub fn process(self: *Motion, m: *Module, input: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const k = self.kind;
    const event = k.family() == .event;
    const signal = k.family() == .signal;
    const p = &self.params;
    const off = m.off.load(.monotonic);
    if (from == 0) {
        for (m.about.params, 0..) |spec, i| p.values[i] = std.math.clamp(m.heard(i), c.num(spec.min), c.num(spec.max));
        const seed = if (signal) 1 else p.n(2);
        const new_take = ctx.playing and (ctx.jump or !self.playing);
        const restart = self.seed != seed or new_take or (event and off != self.bypass);
        if (event) {
            Events.clear(m.out);
            var o = Events.Output{ .out = m.out, .capture = &self.capture, .tick = tickAt(ctx, 0), .frame = 0 };
            if (!ctx.playing) o.tick = self.capture.end.load(.monotonic);
            if (restart or input.rewired or !ctx.playing) self.seq.due(&o, true);
            if (restart) self.seq = .{};
        }
        if (restart) {
            self.seed = seed;
            for (&self.voices, 0..) |*v, i| v.reset(seed, i);
            if (new_take) self.capture.reset(tickAt(ctx, 0));
        }
        self.playing = ctx.playing;
        self.bypass = off;
    }
    const sync = if (signal) 0 else p.n(0);
    const hz: f64 = if (signal) 0 else if (sync == 0) p.f(1) * 0.01 else ctx.tempo / (60 * Module.Works.beats[sync - 1]);
    const slew = if (k.family() == .oscillator) c.glide(p.f(6), m.rate) else 1;
    var strikes: [sig.block]f32 = @splat(0);
    if (!event and !signal) for (input.notes[0..input.note_count]) |list| for (list.slice()) |n| {
        if (n.on and n.frame < sig.block) strikes[n.frame] = c.num(n.velocity) / 127;
    };
    for (from..to) |i| {
        const tick = tickAt(ctx, i);
        if (event) {
            var o = Events.Output{ .out = m.out, .capture = &self.capture, .tick = tick, .frame = @intCast(i) };
            self.seq.due(&o, false);
            for (input.notes[0..input.note_count]) |list| Events.pass(m.out, list, i);
            if (ctx.playing and !off) self.seq.step(k, p, &self.voices[0].r, &o, hz, ctx.rate, if (input.count[1] > 0) c.finite(input.cvAt(1, 0, i)) else null, c.finite(input.cvAt(2, 0, i)), c.finite(input.cvAt(3, 0, i)));
            self.plot.put(self.seq.last[0], self.seq.last[1], m.rate);
            continue;
        }
        for (self.voices[0..input.voices], 0..) |*v, j| {
            var args: [6]f32 = @splat(0);
            for (m.about.in, 0..) |port, l| if (port.type != .notes) {
                const pair = input.get(l, j, i);
                args[l] = c.finite(if (port.type == .audio) 0.5 * (pair[0] + pair[1]) else pair[0]);
            };
            if (!signal) {
                const reset = args[0] >= 0.5;
                const nature = k.family() == .nature;
                if ((reset and !v.reset_high) or (!nature and strikes[i] > 0)) v.reset(self.seed, j);
                v.reset_high = reset;
                if (nature) {
                    const impulse = @abs(args[4]);
                    if (impulse >= 0.5 and !v.hit_high) v.impulse = c.unit(impulse);
                    v.hit_high = impulse >= 0.5;
                    v.impulse = @max(v.impulse, strikes[i]);
                }
            }
            const out = v.sample(k, p, hz, m.rate, args, slew);
            for (m.out, 0..) |*port, l| port.cv.data[j][i] = c.finite(out[l]);
            if (j == 0) {
                if (k.family() == .nature and self.plot.clock <= 60) self.plot.snapshot(&v.field);
                self.plot.put(out[0], out[1], m.rate);
                if (ctx.playing) self.capture.cv(tick, out[0], out[1], out[2]);
            }
        }
    }
    if (ctx.playing and !off) self.capture.end.store(tickAt(ctx, to - 1) + 1, .release);
}
