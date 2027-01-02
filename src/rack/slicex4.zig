//! Slice X4. Two banks capture the previous 16 divisions without reading the
//! bank currently being filled. Files and selected takes use immutable stereo PCM.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Fx = @import("slicex4_fx.zig");
pub const Source = @import("slicex4_source.zig");
pub const P = @import("slicex4_params.zig");
const Pair = sig.Pair;
const both = sig.both;
const Atomic = std.atomic.Value;
const Self = @This();
const ix = P.ix;
pub const about = Module.Descriptor{
    .name = "Slice X4",
    .what = "Four-lane clip reslicer",
    .words = "slice x4 reslice glitch grain beat repeat stutter roll drums loop transient step lock spectral sequencer",
    .in = &.{ .{ .name = "In", .type = .audio }, .{ .name = "Hold", .type = .cv } },
    .out = &.{ .{ .name = "Out", .type = .audio }, .{ .name = "Hit", .type = .cv }, .{ .name = "Step", .type = .cv }, .{ .name = "Slice", .type = .cv } },
    .params = &P.params,
};

fn f(i: anytype) f32 {
    return @floatFromInt(i);
}
fn d(i: anytype) f64 {
    return @floatFromInt(i);
}
fn knob(m: *const Module, id: P.Id) usize {
    return @intCast(m.nearest(ix(id)));
}
fn unit(m: *const Module, id: P.Id) f32 {
    return m.heard(ix(id)) * 0.01;
}
pub const ticks = [_]f64{ 120, 160, 240, 320, 480, 960 };

const Frame = struct {
    step: usize,
    phase: f64,
    width: f64,
    bin: usize,
    fn at(position: f64, speed: usize, swing: f64) Frame {
        const pairs = @max(0, position + 1e-7) / (ticks[speed] * 2);
        const cycle = @floor(pairs);
        const phase = pairs - cycle;
        const second = phase >= swing;
        const span = if (second) 1 - swing else swing;
        return .{ .step = @as(usize, @intFromFloat(cycle)) * 2 + @intFromBool(second), .phase = (if (second) phase - swing else phase) / span, .width = ticks[speed] * 2 * span, .bin = (@as(usize, @intFromFloat(cycle)) % 8) * 32 + @as(usize, @intFromFloat(phase * 32)) };
    }
};

const Plan = struct {
    // Only an assigned, unmuted slice lane can put rests in the signal.
    on: bool = true,
    slice: usize = 0,
    roll: usize = 1,
    pitch: f32 = 0,
    reverse: bool = false,
    level: f32 = 1,
    gate: f32 = 1,
    fx: Fx.Settings = .{},
    rows: [4]u8 = @splat(0),
    fn read(m: *const Module, step: usize, bpm: f32, previous: Fx.Settings) Plan {
        var out = Plan{
            .slice = step % 16,
            .pitch = m.heard(ix(.pitch)),
            .reverse = knob(m, .reverse) != 0,
            .roll = P.repeats[knob(m, .roll)],
            .gate = unit(m, .gate),
            .level = unit(m, .level),
        };
        const p = &out.fx;
        // Delay and room settings survive a closed send.
        p.beats = previous.beats;
        p.echo = previous.echo;
        p.feedback = previous.feedback;
        p.size = previous.size;
        p.compress = m.heard(ix(.compress));
        p.wave = @intCast(knob(m, .wave));
        const clock = knob(m, .sync);
        p.lfo_hz = if (clock == 0) unit(m, .lfo_rate) else bpm / 60 / ([_]f32{ 0, 0.25, 0.5, 1, 2, 4, 8 })[clock];
        p.lfo = m.heard(ix(.lfo)) * 0.1;
        var sliced = false;
        var hit = false;
        for (0..4) |row| {
            const i = step % @as(usize, @intCast(m.nearest(P.dest(row) + 1)));
            out.rows[row] = @intCast(i);
            if (m.nearest(P.dest(row) + 2) != 0) continue;
            const target = P.target(m, row);
            if (target == .slice) sliced = true;
            if (m.get(P.cell(row, i)) == 0) continue;
            if (target == .slice) hit = true;
            for (P.controls(target), 0..) |id, j| {
                // Glitch can override the head, but only via an explicit lock.
                if (target == .glitch and j >= 2 and m.get(P.lock(row, i, j)) == P.none) continue;
                const v = P.value(m, row, i, j, id);
                switch (id) {
                    .slice => out.slice = @intCast(v - 1),
                    .pitch => out.pitch = f(v),
                    .level => out.level = f(v) * 0.01,
                    .gate => out.gate = f(v) * 0.01,
                    .roll => out.roll = P.repeats[@intCast(v)],
                    .reverse => out.reverse = v != 0,
                    .filter => p.filter = @intCast(1 + v),
                    .cutoff => p.cutoff = f(v),
                    .resonance => p.resonance = f(v),
                    .drive => p.drive = f(v),
                    .env => p.env = f(v) * 0.1,
                    .fall => p.decay = f(v),
                    .spectrum => p.spectrum = @intCast(v),
                    .spectral => p.spectral = f(v),
                    .reverb => p.reverb = f(v),
                    .size => p.size = f(v),
                    .delay => p.delay = f(v),
                    .time => p.beats = P.durations[@intCast(v)],
                    .feedback => p.feedback = f(v),
                    .echo => p.echo = @intCast(v),
                    .glitch => p.glitch = @intCast(v),
                    .crunch => p.crunch = f(v),
                    else => unreachable,
                }
            }
        }
        out.on = !sliced or hit;
        // Keyed by absolute step so transport jumps and bounces agree.
        var seed: u32 = @truncate(step);
        seed +%= @as(u32, @intCast(knob(m, .seed))) *% 0x9e3779b9;
        seed = (seed ^ (seed >> 16)) *% 0x7feb352d;
        seed = (seed ^ (seed >> 15)) *% 0x846ca68b;
        seed ^= seed >> 16;
        if (seed % 100 < knob(m, .chance)) {
            const span: i32 = m.nearest(ix(.range));
            const lo: i32 = if (knob(m, .random) != 0) -span else 0;
            out.pitch += f(lo + @mod(@as(i32, @intCast(seed >> 8)), span - lo + 1));
        }
        out.pitch += unit(m, .fine);
        return out;
    }
    /// The glitch knobs and performance pads, laid over what the rows asked for.
    /// Dice are keyed by absolute step and seed, so a bounce repeats them.
    fn mangle(out: *Plan, m: *const Module, step: usize) void {
        const seed: u32 = @intCast(knob(m, .seed));
        const chaos = knob(m, .chaos) * 7 / 10;
        const roll_of = struct {
            fn at(s: u32, n: usize, salt: u32) u32 {
                var x: u32 = @truncate(n);
                x = (x *% 0x9e3779b9) ^ (s *% 0x85ebca6b) ^ (salt *% 0xc2b2ae35);
                x = (x ^ (x >> 16)) *% 0x7feb352d;
                x = (x ^ (x >> 15)) *% 0x846ca68b;
                return x ^ (x >> 16);
            }
        }.at;
        const scatter = on(m, .fx_scatter);
        if (scatter or roll_of(seed, step, 1) % 100 < @max(knob(m, .jump), chaos)) {
            out.slice = roll_of(seed, step, 2) % 64;
            out.on = true;
        }
        if (roll_of(seed, step, 3) % 100 < @max(knob(m, .stutter), chaos))
            out.roll = P.repeats[1 + roll_of(seed, step, 4) % (P.repeats.len - 1)];
        if (roll_of(seed, step, 5) % 100 < @max(knob(m, .flip), chaos) or (scatter and roll_of(seed, step, 6) % 2 == 0))
            out.reverse = !out.reverse;
        if (roll_of(seed, step, 7) % 100 < @max(knob(m, .warp), chaos))
            out.pitch += ([_]f32{ -12, -7, 7, 12 })[roll_of(seed, step, 8) % 4];
        // A held pad wins over the dice. The fastest roll wins over the others.
        for ([_]P.Id{ .fx_x4, .fx_x8, .fx_x16 }, [_]usize{ 4, 8, 16 }) |id, hits| if (on(m, id)) {
            out.roll = hits;
            out.on = true;
        };
        if (on(m, .fx_rev)) out.reverse = true;
        if (on(m, .fx_half)) out.pitch -= 12;
        if (on(m, .fx_oct)) out.pitch += 12;
        const bits: f32 = if (on(m, .fx_crush)) 100 else m.heard(ix(.bits));
        if (bits > 0 and bits >= out.fx.crunch) {
            out.fx.glitch = 1;
            out.fx.crunch = bits;
        }
        if (on(m, .fx_freeze)) {
            out.fx.spectrum = 0;
            out.fx.spectral = 100;
        }
        if (on(m, .fx_throw)) {
            out.fx.delay = 100;
            out.fx.feedback = 82;
        }
    }
};
fn on(m: *const Module, id: P.Id) bool {
    return knob(m, id) != 0;
}

const Voice = struct {
    active: bool = false,
    start: usize = 0,
    end: usize = 0,
    age: usize = 0,
    length: usize = 0,
    reverse: bool = false,
    pos: f64 = 0,
    speed: f64 = 1,
    gain: Pair = @splat(0),
    env: usize = 0,
    attack: f32 = 1,
    decay: f32 = 1,
    sustain: f32 = 1,
    release: f32 = 1,
    amplitude: f32 = 0,
    fn next(v: *Voice, data: []const Pair, brake: f32) Pair {
        if (!v.active) return both(0);
        const size = v.end - v.start;
        if (v.pos >= d(size) or v.end > data.len) {
            v.active = false;
            return both(0);
        }
        const n: usize = @intFromFloat(v.pos);
        const a = if (v.reverse) v.end - 1 - n else v.start + n;
        const b = if (n + 1 == size) a else if (v.reverse) a - 1 else a + 1;
        const sample = data[a] + (data[b] - data[a]) * both(@floatCast(v.pos - d(n)));
        if (v.age >= v.length) {
            v.amplitude -= 1 / v.release;
        } else if (f(v.age) < v.attack) {
            v.amplitude = @min(1, v.amplitude + 1 / v.attack);
        } else if (v.env == 0) v.amplitude = 1 else {
            v.amplitude = @max(v.sustain, 1 - (f(v.age) - v.attack) / v.decay * (1 - v.sustain));
        }
        // Short de-click at the source boundary, in output samples even in reverse.
        const edge: f32 = @floatCast(@min(1, (d(size) - v.pos) / (v.speed * 32)));
        if (v.amplitude <= 0) v.active = false;
        v.pos += v.speed * brake;
        v.age += 1;
        // A stopping tape fades out, so it never rests on a held sample.
        return sample * v.gain * both(edge * @max(0, v.amplitude) * @min(1, brake * 4));
    }
};

const Live = struct {
    banks: [2][]Pair,
    write: usize = 0,
    filled: usize = 0,
    length: usize = 0,
    armed: bool = false,
    overrun: bool = false,
    peaks: [256]f32 = @splat(0), // running peak per subdivision of the capture
    fn feed(l: *Live, x: Pair, now: Frame, edge: bool, held: bool, vis: *Display) bool {
        var swapped = false;
        if (edge and now.step % 16 == 0) {
            if (l.armed and l.filled >= 64 and !l.overrun and (l.length == 0 or !held)) {
                l.length = l.filled;
                l.write = 1 - l.write;
                swapped = true;
                for (&vis.peaks, l.peaks) |*peak, v| peak.store(@intFromFloat(@min(v, 1) * 65535), .monotonic);
            }
            l.armed = true;
            l.overrun = false;
            l.filled = 0;
            l.peaks = @splat(0);
        }
        if (l.armed and (!held or l.length == 0)) {
            if (l.filled == l.banks[l.write].len) {
                l.overrun = true;
                vis.overrun.store(true, .monotonic);
                return swapped;
            }
            l.banks[l.write][l.filled] = x;
            l.filled += 1;
            // Measure the capture in straight time. Swing only displaces playback triggers.
            const bin = now.bin;
            l.peaks[bin] = @max(l.peaks[bin], @reduce(.Max, @abs(x)));
        } else if (held) l.armed = false;
        return swapped;
    }
};

pub const Display = struct {
    rows: [4]Atomic(u8) = @splat(.init(255)),
    peaks: [256]Atomic(u16) = @splat(.init(0)),
    playing: Atomic(u8) = .init(255),
    position: Atomic(u16) = .init(0),
    captured: Atomic(bool) = .init(false),
    overrun: Atomic(bool) = .init(false),
    cuts: [65]Atomic(u16) = @splat(.init(0)),
    count: Atomic(u8) = .init(0),
};

source: Atomic(?*Source) = .init(null),
display: Display = .{},
preview: Atomic(u8) = .init(255),
// Only the editor touches the selection.
row: usize = 0,
step: usize = 13,
page: usize = 0,
lock_mode: bool = false,
rack_page: usize = 0,
// Pads hold while the button is down, unless latched.
latch: bool = false,
live: Live,
fx: *Fx,
voices: [4]Voice = @splat(.{}),
latest: usize = 0,
last: ?usize = null,
roll: usize = 0,
plan: Plan = .{},
// What the rows alone asked for. Pads and dice never leak into it.
clean: Fx.Settings = .{},
loop_slice: ?usize = null,
brake: f32 = 1,
map: Source.Map = .{},
map_key: usize = 0,
using_file: bool = false,
was_playing: bool = false,
hit_left: usize = 0,
active: usize = 255,
slice_cv: f32 = 0,
last_sample: Pair = @splat(0),
ramp: Pair = @splat(0),

pub fn create(alloc: std.mem.Allocator, rate: f32) !*Self {
    const s = try alloc.create(Self);
    errdefer alloc.destroy(s);
    const cap: usize = @intFromFloat(@ceil(rate * 8));
    const a = try alloc.alloc(Pair, cap);
    errdefer alloc.free(a);
    const b = try alloc.alloc(Pair, cap);
    errdefer alloc.free(b);
    const chain = try alloc.create(Fx);
    chain.* = .{};
    s.* = .{ .live = .{ .banks = .{ a, b } }, .fx = chain };
    return s;
}
pub fn destroy(s: *Self, alloc: std.mem.Allocator) void {
    if (s.source.load(.acquire)) |x| x.destroy();
    alloc.destroy(s.fx);
    for (s.live.banks) |bank| alloc.free(bank);
    alloc.destroy(s);
}

fn start(s: *Self, m: *const Module, source_rate: f32, index: usize, duration: f64, sub: usize) void {
    if (s.map.count == 0) return;
    const mode = knob(m, .play);
    const v = s.plan;
    const legato = mode == 2 and s.voices[s.latest].active;
    if (mode == 1) s.latest = (s.latest + 1) % 4 else s.latest = 0;
    const previous = s.voices[s.latest].amplitude;
    if (mode != 1) s.voices = @splat(.{});
    const i = index % s.map.count;
    const stroke = knob(m, .sticking);
    const right = if (stroke == 1) ([_]bool{ true, false, true, true, false, true, false, false })[sub % 8] else ([_]bool{ true, false, true, true, false, false, false, true, false, false, true, true })[sub % 12];
    const pan = if (stroke == 0 or v.roll == 1) both(1) else if (right) Pair{ 0.6, 1 } else Pair{ 1, 0.6 };
    const ms = m.rate * 0.001;
    const env = knob(m, .envelope);
    const length = if (mode == 1 and v.gate >= 0.999) std.math.maxInt(usize) else @as(usize, @intFromFloat(@max(1, duration * v.gate)));
    s.voices[s.latest] = .{
        .active = true,
        .start = s.map.cuts[i],
        .end = s.map.cuts[i + 1],
        .length = length,
        .speed = (source_rate / m.rate) * @exp2(v.pitch / 12),
        .reverse = v.reverse,
        .gain = pan * both(v.level),
        .env = env,
        .attack = if (legato) 1 else ms * m.heard(ix(.attack)),
        .amplitude = if (legato) previous else 0,
        .decay = ms * m.heard(ix(.decay)),
        .sustain = if (env == 1) 0 else unit(m, .sustain),
        .release = if (env == 2) ms * m.heard(ix(.release)) else @max(1, ms),
    };
    s.active = i;
    s.slice_cv = f(i) / f(s.map.count);
    s.hit_left = @intFromFloat(ms * 2);
}

fn remap(s: *Self, m: *const Module, file: ?*Source, force: bool) void {
    const sensitivity = knob(m, .sensitivity);
    const transient = knob(m, .mode) == 1;
    const div = knob(m, .divisions);
    const key = div + 128 * sensitivity + 16384 * @as(usize, @intFromBool(transient));
    if (!force and key == s.map_key) return;
    s.map_key = key;
    if (file) |src| s.map = src.map(transient, sensitivity, div) else {
        const frames = s.live.length;
        s.map = Source.grid(frames, div);
        if (transient and frames >= 256) {
            var cuts = Source.Map{ .count = 1 };
            var prev: f32 = 0;
            var last: usize = 0;
            for (&s.display.peaks, 0..) |*p, k| {
                const x = f(p.load(.monotonic)) / 65535;
                if (k > last + 1 and cuts.count < 64 and x > 0.05 + 0.0035 * f(100 - sensitivity) and x > prev * 1.6) {
                    cuts.cuts[cuts.count] = k * frames / 256;
                    cuts.count += 1;
                    last = k;
                }
                prev = x;
            }
            cuts.cuts[cuts.count] = frames;
            s.map = cuts;
        }
    }
    if (s.map.count > 0) {
        for (0..s.map.count + 1) |j| s.display.cuts[j].store(@intCast(s.map.cuts[j] * 65535 / s.map.cuts[s.map.count]), .monotonic);
    }
    s.display.count.store(@intCast(s.map.count), .release);
}

fn resetVoices(s: *Self) void {
    s.voices = @splat(.{});
    s.active = 255;
    s.hit_left = 0;
}
pub fn process(s: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const file = if (knob(m, .source) == 1) s.source.load(.acquire) else null;
    const switched = (file != null) != s.using_file;
    const bpm: f32 = @floatCast(@max(1, ctx.tempo));
    const source_rate = if (file) |src| f(src.rate) else m.rate;
    const rate = knob(m, .speed);
    const swing = @as(f64, m.heard(ix(.swing))) / 100;
    const mix = unit(m, .mix);
    const level = unit(m, .volume);
    const hold = knob(m, .hold) != 0;
    if (switched or (from == 0 and ctx.jump) or ctx.playing != s.was_playing) {
        s.resetVoices();
        s.fx.reset();
        s.plan = .{};
        s.clean = .{};
        s.loop_slice = null;
        s.brake = 1;
        s.last = null;
        s.live.armed = false;
        s.live.filled = 0;
        s.last_sample = both(0);
        s.ramp = both(0);
        s.using_file = file != null;
        s.was_playing = ctx.playing;
        if (!hold and in.cvAt(1, 0, from) < 0.5 and ctx.playing) {
            s.live.length = 0;
            s.display.captured.store(false, .release);
            s.display.overrun.store(false, .monotonic);
            s.map_key = 0;
        }
    }
    s.remap(m, file, switched);
    const dezip = @exp(-1 / (0.0004 * m.rate));
    const preview = s.preview.swap(255, .acquire);
    var rows: [4]u8 = @splat(255);
    for (from..to) |i| {
        const dry = Module.finite(in.sum(0, i));
        const now = Frame.at(ctx.at(d(i)), rate, swing);
        const next = ctx.playing and (s.last == null or s.last.? != now.step);
        var hit = false;
        var join = next;
        if (ctx.playing) {
            if (next or i == from) {
                s.plan = Plan.read(m, now.step, bpm, s.clean);
                s.clean = s.plan.fx;
                s.plan.mangle(m, now.step);
                if (on(m, .fx_loop)) {
                    if (s.loop_slice == null) s.loop_slice = s.plan.slice;
                    s.plan.slice = s.loop_slice.?;
                    s.plan.on = true;
                } else s.loop_slice = null;
            }
            rows = s.plan.rows;
            if (file == null and s.live.feed(dry, now, next, hold or in.cvAt(1, 0, i) >= 0.5, &s.display)) {
                s.remap(m, null, true);
                s.display.captured.store(true, .release);
                s.display.overrun.store(false, .monotonic);
                s.resetVoices();
            }
            const sub: usize = @intFromFloat(now.phase * d(s.plan.roll));
            if (next or sub != s.roll) {
                if (s.plan.on) {
                    s.start(m, source_rate, s.plan.slice, now.width / 960 * 60 / bpm * m.rate / d(s.plan.roll), sub);
                    hit = true;
                } else if (knob(m, .play) != 1) s.resetVoices();
                s.roll = sub;
                join = true;
            }
            s.last = now.step;
        }
        if (i == from and preview < 64 and s.map.count != 0) {
            if (!ctx.playing) s.plan = Plan.read(m, preview, bpm, s.plan.fx);
            s.start(m, source_rate, preview, 1e8, 0);
            join = true;
            hit = true;
        }
        const data = if (file) |src| src.data else s.live.banks[1 - s.live.write][0..s.live.length];
        var raw = both(0);
        var sounding = false;
        // The tape takes a beat to stop and an eighth to run up again.
        const beat = m.rate * 60 / bpm;
        s.brake = if (ctx.playing and on(m, .fx_stop)) @max(0, s.brake - 1 / beat) else @min(1, s.brake + 8 / beat);
        for (&s.voices) |*v| {
            raw += v.next(data, s.brake);
            sounding = sounding or v.active;
        }
        const voice = &s.voices[s.latest];
        if (!voice.active) s.active = 255;
        if (ctx.playing and data.len == 0) raw = if (s.plan.on) dry else both(0);
        if (!ctx.playing and !sounding) {
            // Preview never freezes the monitor input. Allow stereo returns
            // to decay after the last one-shot, including a frozen FFT frame.
            if (s.plan.fx.spectral > 0) join = true;
            s.plan.fx.spectral = 0;
            s.plan.fx.delay = 0;
            s.plan.fx.reverb = 0;
            s.plan.fx.filter = 0;
            s.plan.fx.crunch = 0;
        }
        const wet = s.fx.process(raw, &s.plan.fx, m.rate, bpm, hit);
        // Decay the difference across discontinuities, not the new signal.
        if (join) s.ramp = s.last_sample - wet;
        s.last_sample = Module.finite(wet + s.ramp);
        s.ramp *= both(dezip);
        const processed = if (ctx.playing) s.last_sample - dry else s.last_sample;
        m.out[0].audio.data[0][i] = Module.finite((dry + both(mix) * processed) * both(level));
        m.out[1].cv.data[0][i] = if (s.hit_left > 0) 1 else 0;
        m.out[2].cv.data[0][i] = if (ctx.playing) f(now.step % 16) / 16 else 0;
        m.out[3].cv.data[0][i] = if (s.active < 64) s.slice_cv else 0;
        s.hit_left -|= 1;
    }
    for (&s.display.rows, rows) |*dest, v| dest.store(v, .monotonic);
    const voice = &s.voices[s.latest];
    if (voice.active) {
        const offset = @min(d(voice.end - voice.start), voice.pos);
        const pos = if (voice.reverse) d(voice.end) - offset else d(voice.start) + offset;
        const len = if (file) |src| src.data.len else s.live.length;
        if (len > 0) s.display.position.store(@intFromFloat(@min(65535, pos / d(len) * 65535)), .monotonic);
    }
    s.display.playing.store(@intCast(s.active), .release);
}

test {
    _ = @import("slicex4_tests.zig");
}
