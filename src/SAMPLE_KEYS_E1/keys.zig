const std = @import("std");
const clamp = std.math.clamp;
const capacity = 1500000;
const Voice = struct {
    active: bool = false,
    key: i32 = 0,
    held: bool = true,
    releasing: bool = false,
    pos: f64 = 0,
    speed: f64 = 1,
    vel: f32 = 0,
    env: f32 = 0,
    peak: bool = false,
    step: f32 = 0,
    age: u64 = 0,
    filter: [2]f32 = .{ 0, 0 },
};
var voices: [24]Voice = @splat(.{});
var pcm: [2][capacity]f32 = undefined;
var output: [2][128]f32 = undefined;
var fs: f32 = 48000;
var frames: usize = 0;
var begin: usize = 0;
var end: usize = 0;
var looping = false;
var pedal = false;
var serial: u64 = 0;
var root: i32 = 60;
var attack: f32 = 0.005;
var decay: f32 = 0.25;
var sustain: f32 = 0.75;
var release: f32 = 0.4;
var coeff: f32 = 1;
var level: f32 = 0.3;
var bend: f64 = 1;
export fn source(ch: u32) usize {
    return @intFromPtr(&pcm[ch & 1]);
}
export fn buffer(ch: u32) usize {
    return @intFromPtr(&output[ch & 1]);
}
export fn panicNotes() void {
    voices = @splat(.{});
    pedal = false;
    bend = 1;
}
export fn load(n: u32, rate: f32) void {
    panicNotes();
    fs = clamp(rate, 8000, 192000);
    frames = @min(n, capacity);
    begin = 0;
    end = frames;
}
export fn region(a: u32, b: u32, lp: i32, k: i32) void {
    if (frames < 4) return;
    begin = @min(a, frames - 4);
    end = clamp(b, begin + 4, frames);
    looping = lp != 0;
    root = clamp(k, 0, 127);
    for (&voices) |*v| if (v.active) {
        v.speed = pitch(v.key);
    };
}
export fn params(a: f32, d: f32, s: f32, r: f32, hz: f32, g: f32) void {
    attack = clamp(a, 0.001, 5);
    decay = clamp(d, 0.001, 5);
    sustain = clamp(s, 0, 1);
    release = clamp(r, 0.005, 10);
    coeff = 1 - @exp(-6.2831853 * clamp(hz, 30, 20000) / fs);
    level = clamp(g, 0, 1);
}
fn pitch(k: i32) f64 {
    return @exp2(@as(f64, @floatFromInt(k - root)) / 12);
}
export fn wheel(semitones: f64) void {
    bend = @exp2(clamp(semitones, -12, 12) / 12);
}
fn lift(v: *Voice) void {
    v.held = false;
    if (!pedal and !v.releasing) {
        v.releasing = true;
        v.step = v.env / (release * fs);
    }
}
export fn hold(on: i32) void {
    pedal = on != 0;
    if (!pedal) for (&voices) |*v| {
        if (v.active and !v.held) lift(v);
    };
}
export fn off(k: i32) void {
    for (&voices) |*v| {
        if (v.active and v.key == k) lift(v);
    }
}
export fn note(k: i32, velocity: f32) void {
    if (k < 0 or k > 127 or frames < 4) return;
    off(k);
    if (velocity <= 0) return;
    var choice = &voices[0];
    for (&voices) |*v| {
        if (!v.active) {
            choice = v;
            break;
        }
        if ((v.releasing and !choice.releasing) or (v.releasing == choice.releasing and v.age < choice.age)) choice = v;
    }
    serial +%= 1;
    choice.* = .{ .active = true, .age = serial, .key = k, .vel = clamp(velocity, 0, 1), .pos = @floatFromInt(begin), .speed = pitch(k) };
}
fn read(ch: usize, p: f64) f32 {
    const i: usize = @intFromFloat(p);
    const t: f32 = @floatCast(p - @floor(p));
    const a = pcm[ch][i];
    return a + (pcm[ch][@min(i + 1, end - 1)] - a) * t;
}
export fn render(n: u32) u32 {
    const size = @min(n, 128);
    var count: u32 = 0;
    const start: f64 = @floatFromInt(begin);
    const stop: f64 = @floatFromInt(end);
    const fade: f64 = @floatFromInt(@min((end - begin) / 4, @as(usize, @intFromFloat(fs * 0.012))));
    for (&output) |*o| @memset(o[0..size], 0);
    for (&voices) |*v| {
        if (!v.active) continue;
        count += 1;
        for (0..size) |i| {
            if (v.pos < start) v.pos = start;
            if (v.pos >= stop) {
                if (!looping) {
                    v.active = false;
                    break;
                }
                v.pos = start + fade + @mod(v.pos - stop, stop - start - fade);
            }
            if (v.releasing) {
                v.env -= v.step;
                if (v.env <= 0) {
                    v.active = false;
                    break;
                }
            } else if (!v.peak) {
                v.env = @min(1, v.env + 1 / (attack * fs));
                v.peak = v.env >= 1;
            } else v.env = @max(sustain, v.env - (1 - sustain) / (decay * fs));
            const left = stop - v.pos;
            const f: f32 = if (looping and left < fade) @floatCast(1 - left / fade) else 0;
            const tail: f32 = if (looping) 1 else @floatCast(@min(1, left / (0.003 * fs * v.speed * bend)));
            for (0..2) |ch| {
                var x = read(ch, v.pos);
                if (f > 0) x += f * (read(ch, start + fade - left) - x);
                v.filter[ch] += coeff * (x - v.filter[ch]);
                output[ch][i] += v.filter[ch] * v.env * v.vel * tail * level;
            }
            v.pos += v.speed * bend;
        }
    }
    for (&output) |*o| for (o[0..size]) |*x| {
        x.* = x.* / @sqrt(1 + x.* * x.*);
    };
    return count;
}
test "octave and sustain" {
    load(48000, 48000);
    region(0, 48000, 0, 60);
    note(72, 1);
    _ = render(128);
    try std.testing.expect(voices[0].pos == 256);
    hold(1);
    off(72);
    try std.testing.expect(!voices[0].releasing);
    hold(0);
    for (0..200) |_| _ = render(128);
    try std.testing.expect(render(128) == 0);
}
test "tiny loops, stealing, and panic" {
    load(8, 48000);
    region(1, 5, 1, 36);
    for (0..40) |k| note(@intCast(k + 80), 1);
    try std.testing.expect(render(128) == 24 and voices[0].key == 104);
    panicNotes();
    try std.testing.expect(render(128) == 0);
}
test "stereo interpolation and end" {
    load(100, 48000);
    region(0, 100, 0, 60);
    @memset(pcm[0][0..100], 0.5);
    @memset(pcm[1][0..100], -0.5);
    note(48, 1);
    _ = render(128);
    try std.testing.expect(output[0][80] > 0 and output[0][80] == -output[1][80]);
    _ = render(128);
    try std.testing.expect(render(128) == 0);
}
