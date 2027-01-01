//! Standalone audition bridge. The packer validates CL1M before embedding
//! the payload. The worklet and waveform display use separate instances.
const m = @import("music/morph.zig");
const std = @import("std");
var model: m.Model = undefined;
var cache: m.Cache = undefined;
var ready = false;
const Rack = @import("music/poly.zig").Rack;
var rack: Rack = undefined;
var output: [1024]f32 = undefined;
var rate: u32 = 48000;
var space = @import("music/space.zig").Space{};
var right: [1024]f32 = undefined;
var bpm_fx: f64 = 120;
export fn stereo() [*]f32 {
    return &right;
}
export fn layer(a: f32, t: f32, f: f32, c: f32, bal: f32, tune: f32, sync: bool, orbit: f32, speed: f32, pulse: f32, width: f32, pwm: f32, fold: f32, ratio: f32, index: f32, metal: f32, att: f32, dec: f32, sus: f32, rel: f32, chorus: f32, echo: f32, bpm: f64) void {
    rack.layer(.{ .b = .{ .analog = a, .table = t, .fm = f, .color = c }, .balance = bal, .tune = tune, .sync = sync, .orbit = orbit, .speed = speed, .pulse = pulse, .width = width, .pwm = pwm, .fold = fold, .ratio = ratio, .index = index, .metal = metal, .attack = att, .decay = dec, .sustain = sus, .release = rel });
    space.set(chorus, echo);
    bpm_fx = bpm;
}
export fn clearPath() void {
    rack.path = .{};
    rack.moving = false;
}
export fn point(a: f32, t: f32, f: f32) void {
    rack.path.append(.{ a, t, f }) catch return;
}
export fn playPath(mode: u32, reverse: bool, bpm: f64, beats: f64, restart: bool) void {
    if (mode == 0) {
        rack.stopMotion();
        return;
    }
    rack.play(switch (mode) {
        2 => .bounce,
        3 => .once,
        else => .loop,
    }, reverse, bpm, beats, restart) catch return;
}
export fn position(i: u32) f32 {
    return rack.position()[i];
}
export fn finished() bool {
    return rack.moving and rack.done and !rack.independent;
}
export fn expression(enabled: bool, spread: f32) void {
    rack.expression(enabled, spread);
}
export fn midi(status: u8, a: u8, b: u8) void {
    rack.midi(status, a, b);
}
export fn touch(note: u8, bend: f32, pressure: f32, slide: f32) void {
    rack.touch(note, bend, pressure, slide);
}
export fn markers() [*]f32 {
    for (&rack.slots, 0..) |*s, i| {
        const v = &s.voice;
        output[i * 5 ..][0..5].* = .{ v.patch.analog, v.patch.table, v.patch.fm, v.env, v.pitch };
    }
    var best: usize = 0;
    for (&rack.slots, 0..) |*s, i| if (s.voice.env > rack.slots[best].voice.env) {
        best = i;
    };
    const v = &rack.slots[best].voice;
    output[30..33].* = v.layer.b_position;
    output[33] = v.env * v.layer.patch.balance;
    return &output;
}

export fn weights() [*]f32 {
    return &model.data;
}
export fn buffer() [*]f32 {
    return &output;
}
export fn start(sr: u32) void {
    rate = sr;
    bank5.states = @splat(.{});
    space.reset();
    space.set(0, 0);

    if (!ready) {
        cache.build(&model);
        ready = true;
    }
    rack = Rack.init(&model, &cache, sr) catch unreachable;
    rack.independent = false;
}
export fn patch(a: f32, t: f32, f: f32, c: f32, k: f32, b: f32, res: f32, ratio: u8, index: f32, amount: f32) void {
    rack.patch(.{ .analog = a, .table = t, .fm = f, .color = c, .interaction = k, .brightness = b, .resonance = res, .fm_ratio = ratio, .fm_index = index, .fm_mix = amount });
}
export fn key(p: u8, velocity: f32) void {
    rack.key(p, velocity);
}
export fn render(n: usize) void {
    @import("music/flagship.zig").process(&rack, &space, output[0..n], right[0..n], bpm_fx);
}
export fn plot() void {
    const shape = rack.master;
    const bank = cache.eval(shape.color);
    const spectrum = m.prepare(&bank, shape, 220, @floatFromInt(rate));
    for (output[0..512], 0..) |*v, i| {
        var sum: f32 = 0;
        for (spectrum, 1..) |x, j| sum += x * @sin(@as(f32, @floatFromInt(i * j)) * 2 * std.math.pi / 512);
        v.* = sum;
    }
    @memcpy(output[512..][0..m.H], &spectrum);
}

const ch = @import("music/character.zig");
var bank5 = ch.Bank{};
export fn character(enabled: bool) void {
    rack.character = if (enabled) &bank5 else null;
    if (!enabled) for (&rack.slots) |*slot| {
        slot.voice.drift = 1;
    };
}
export fn knob(i: u32, x: f32) void {
    if (i < 10) bank5.patch.values[i] = x else if (i < 18) bank5.patch.controls[i - 10] = x;
}
export fn assign(i: u32, src: u32, dest: u32, depth: f32) void {
    if (i < 8 and src < 10 and dest < 10) bank5.patch.routes[i] = .{ .source = @fromBackingInt(@intCast(src)), .target = @fromBackingInt(@intCast(dest)), .depth = depth };
}

// Reuse native scene data in the editor without shipping a second preset bank.
export fn factory(i: u32) [*]f32 {
    const scenes = @import("music/flagship.zig").scenes;
    const scene = scenes[@min(i, scenes.len - 1)];
    output[0..10].* = scene.tone;
    output[10..20].* = scene.shape;
    output[20..30].* = scene.time;
    output[30..38].* = scene.depths;
    return &output;
}
