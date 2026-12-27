//! Generated notes have one owner per lane/key and sample-timed releases.
//! Notes and controller moves coming down the chain travel through unchanged.
const std = @import("std");
const c = @import("common.zig");
const sig = @import("../rack/signal.zig");
const Works = @import("../rack/works.zig");
const Capture = @import("capture.zig");
const Events = @This();
const Held = struct { note: sig.Note, left: u32, started: u64 };
const Ball = struct { x: f32, y: f32, vx: f32, vy: f32 = 0, energy: f32 = 0 };
held: [32]Held = undefined,
count: usize = 0,
balls: [16]Ball = undefined,
memory: [32]f32 = undefined,
bits: u32 = 1,
state: i32 = 3,
start: bool = true,
phase: f64 = 0,
sim: f64 = 0,
index: u32 = 0,
sample: u64 = 0,
high: bool = false,
last: [2]f32 = .{ 0, 0 },
pub fn clear(out: []sig.Signal) void {
    for (out) |*o| o.notes.clear();
}
fn send(out: []sig.Signal, n: sig.Note) bool {
    const lane = &out[1 + n.lane].notes;
    if (lane.count == lane.items.len or !out[0].notes.push(n)) return false;
    return lane.push(n);
}
pub fn pass(out: []sig.Signal, source: *const sig.Notes, frame: usize) void {
    for (source.slice()) |n| if (n.frame == frame and n.lane < 4) {
        _ = send(out, n);
    };
    for (source.moves()) |t| if (t.frame == frame and t.lane < 4) {
        _ = out[0].notes.turn(t);
        _ = out[1 + t.lane].notes.turn(t);
    };
}
fn release(e: *Events, o: *Output, i: usize) bool {
    var n = e.held[i].note;
    n.frame = o.frame;
    n.on = false;
    n.velocity = 0;
    if (!send(o.out, n)) return false;
    o.capture.note(o.tick, n);
    e.count -= 1;
    e.held[i] = e.held[e.count];
    return true;
}
pub const Output = struct { out: []sig.Signal, capture: *Capture, tick: u32, frame: u16 };
pub fn due(e: *Events, o: *Output, stop: bool) void {
    var i = e.count;
    while (i > 0) {
        i -= 1;
        e.held[i].left -|= 1;
        if (stop or e.held[i].left == 0) _ = e.release(o, i);
    }
}
const Trigger = struct {
    p: *const c.Params,
    o: *Output,
    r: *c.Random,
    frames: f32,
    pitch: f32,
    chance: f32,
    fn play(a: Trigger, e: *Events, x: f32, energy: f32, length: f32) void {
        const p = a.p;
        if (a.r.next() >= c.unit(p.unit(7) + a.chance)) return;
        const key: i32 = @intFromFloat(@round(p.f(5) + c.unit(x) * p.f(6) + 12 * a.pitch));
        const pitch: u7 = @intCast(c.quantize(key, @intCast(p.n(4)), Works.scales[p.n(3)][1]));
        const lane: u4 = @intCast(p.n(10));
        for (e.held[0..e.count], 0..) |h, i| if (h.note.lane == lane and h.note.pitch == pitch) {
            if (h.started == e.sample) return;
            if (!e.release(a.o, i)) return;
            break;
        };
        if (e.count == e.held.len) return;
        const n = sig.Note{ .pitch = pitch, .lane = lane, .on = true, .drum = lane == 3, .frame = a.o.frame, .velocity = @intFromFloat(std.math.clamp(@round(energy * p.f(9)), 1, 127)) };
        if (!send(a.o.out, n)) return;
        a.o.capture.note(a.o.tick, n);
        e.held[e.count] = .{ .note = n, .started = e.sample, .left = @intFromFloat(@max(1, a.frames * p.unit(8) * length)) };
        e.count += 1;
        e.last = .{ c.clip(2 * (c.num(pitch) - p.f(5)) / p.f(6) - 1), c.num(n.velocity) / 64 - 1 };
    }
};
pub fn step(e: *Events, k: c.Kind, p: *const c.Params, r: *c.Random, o: *Output, hz: f64, rate: f64, external: ?f32, pitch: f32, chance: f32) void {
    e.sample +%= 1;
    if (e.start) {
        for (&e.memory) |*z| z.* = r.next();
        for (&e.balls) |*b| b.* = .{ .x = r.next(), .y = r.next(), .vx = r.signed() * 0.5 };
        e.bits = r.state | 1;
    }
    const edge = if (external) |v| v >= 0.5 and !e.high else e.start or e.phase >= 1;
    e.high = (external orelse 0) >= 0.5;
    e.start = false;
    e.phase = e.phase - @floor(e.phase) + hz / rate;
    const a = Trigger{ .p = p, .o = o, .r = r, .frames = @floatCast(rate / hz), .pitch = c.clip(pitch), .chance = chance };
    if (k == .gravity_seq) {
        e.sim += 240 / rate;
        const advance = e.sim >= 1;
        if (advance) e.sim -= 1;
        for (e.balls[0..p.n(11)], 0..) |*b, i| {
            if (advance) {
                const dt: f32 = @floatCast(@min(hz, 16) / 960);
                b.vy = (b.vy - dt * (1 + 9 * p.unit(12))) * (1 - dt * p.unit(14));
                b.y += dt * b.vy;
                b.x += dt * b.vx;
                if (b.x < 0 or b.x > 1) {
                    b.vx *= -1;
                    b.x = c.unit(b.x);
                }
                if (b.y <= 0) {
                    b.energy = c.unit(-b.vy * 0.45);
                    b.y = 0;
                    b.vy = @max(0.55 + 0.35 * r.next(), -b.vy * p.unit(13));
                }
            }
            if (b.energy > 0 and ((p.n(15) == 0 and external == null) or edge)) {
                a.play(e, b.x, 0.3 + b.energy, 0.5 + c.num(i + 1) / c.num(p.n(11)));
                b.energy = 0;
            }
        }
        return;
    }
    if (!edge) return;
    const t = e.index;
    e.index +%= 1;
    const step_n: usize = t % @max(1, p.n(11));
    switch (k) {
        .markov_seq => {
            if (r.next() >= p.unit(11)) e.state = @mod(e.state + @as(i32, if (r.next() < p.unit(12)) 1 else -1) * @as(i32, if (r.next() < p.unit(13)) 3 else 1), 8);
            a.play(e, c.num(e.state) / 7, 1, 1);
        },
        .memory_seq => {
            if (p.n(13) == 0 and r.next() < p.unit(12)) e.memory[step_n] = r.next();
            a.play(e, e.memory[step_n], 1, 1);
        },
        .euclid_seq => {
            if (step_n * p.n(12) % p.n(11) < p.n(12)) a.play(e, 0.2, 1, 1);
            if ((t % p.n(13)) * p.n(14) % p.n(13) < p.n(14)) a.play(e, 0.75, 0.8, 0.7);
        },
        .orbit_seq, .phase_seq => {
            const u = c.num(step_n) / p.f(11);
            const v = c.wrap(c.num(t % p.n(12)) / p.f(12) + p.unit(13));
            if (k == .orbit_seq) {
                if (step_n == 0) a.play(e, v, 1, 1);
                if (v < 1 / p.f(12)) a.play(e, u, 0.8, 1);
            } else if (@abs(c.sin((u - v) * 0.5)) < 0.45) a.play(e, 0.5 + 0.5 * c.sin(u), 1, 1);
        },
        .cell_seq => {
            const i = t % p.n(12);
            if (i == 0) e.bits = c.cells(e.bits, p.n(11));
            if ((e.bits >> @intCast(i)) & 1 != 0) a.play(e, c.num(@popCount(e.bits)) / 32, 1, 1);
        },
        .phrase_seq => {
            const chord = ([_]f32{ 0, 0.21, 0.29, 0.125 })[(t / p.n(11)) % 4];
            if (step_n == 0 or r.next() >= p.unit(12)) {
                const key = chord + ([_]f32{ 0, 0.16, 0.29, 0.5, 0.29, 0.16, 0.08, 0 })[step_n % 8];
                a.play(e, key, if (step_n % 4 == 0) 1 else 0.75, if (step_n % 4 == 0) 1.5 else 0.65);
                if (r.next() < p.unit(13)) {
                    a.play(e, chord + 0.16, 0.75, 1);
                    a.play(e, chord + 0.29, 0.7, 1);
                }
            }
        },
        else => unreachable,
    }
}
