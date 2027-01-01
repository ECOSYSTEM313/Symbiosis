//! A program with its memory, ready to run. The main thread makes it, and after that only
//! the audio thread touches it. Whatever the text says, a run ends after a number of
//! steps that is known, and stays inside its own memory.
const std = @import("std");
const blocks = @import("blocks.zig");
const Program = @import("code.zig");
const modular = @import("modular.zig");
const analog = @import("analog");
const Run = @This();

pub const Pair = @Vector(2, f32);
pub const Ints = @Vector(2, i32);
pub const block = 64;
/// What a step remembers from frame to frame.
const Cell = [14]Pair;
const Line = struct { data: []Pair, at: usize = 0 };
/// Louder than this is never let out. It is 12 dB more than full.
pub const ceiling = 4;

alloc: std.mem.Allocator,
program: Program,
rate: f32,
/// For noise and chance, so that no two Proteins have the same.
seed: u32,
voices: usize,
registers: [][block]Pair,
cells: []Cell,
lines: []Line,
/// Where the knobs were at the end of the last block.
turned: [Program.most_knobs]f32 = @splat(std.math.nan(f32)),
/// How loud each box is, for the picture, as float bits.
levels: []std.atomic.Value(u32),
/// The way back to the main thread.
next: ?*Run = null,

/// Where the song is.
pub const Song = struct { playing: bool = false, beats: f64 = 0, each: f64 = 0 };

/// Takes the program over, also if this fails.
pub fn create(alloc: std.mem.Allocator, program: Program, rate: f32, seed: u32) !*Run {
    var p = program;
    errdefer p.deinit();
    const r = try alloc.create(Run);
    errdefer alloc.destroy(r);
    const voices = p.sort.voices();
    const registers = try alloc.alloc([block]Pair, p.registers);
    errdefer alloc.free(registers);
    @memset(registers, @splat(@splat(0)));
    for (p.numbers) |n| registers[n.reg] = @splat(@splat(n.value));
    const cells = try alloc.alloc(Cell, p.cells * voices);
    errdefer alloc.free(cells);
    @memset(cells, @splat(@splat(0)));
    const levels = try alloc.alloc(std.atomic.Value(u32), p.boxes.len);
    errdefer alloc.free(levels);
    @memset(levels, .init(0));
    const lines = try alloc.alloc(Line, p.lines.len * voices);
    errdefer alloc.free(lines);
    var n: usize = 0;
    errdefer for (lines[0..n]) |l| alloc.free(l.data);
    for (p.lines) |ms| for (0..voices) |_| {
        const long: usize = @intFromFloat(@ceil(ms / 1000 * rate));
        lines[n] = .{ .data = try alloc.alloc(Pair, long + 4) };
        @memset(lines[n].data, @splat(0));
        n += 1;
    };
    r.* = .{ .alloc = alloc, .program = p, .rate = rate, .seed = seed, .voices = voices, .registers = registers, .cells = cells, .lines = lines, .levels = levels };
    return r;
}
pub fn destroy(r: *Run) void {
    for (r.lines) |l| r.alloc.free(l.data);
    r.alloc.free(r.lines);
    r.alloc.free(r.cells);
    r.alloc.free(r.registers);
    r.alloc.free(r.levels);
    r.program.deinit();
    r.alloc.destroy(r);
}
/// Audio thread, before the first block: goes on where another version was. What has the
/// same name and does the same keeps what it remembers. Both lists are in order.
pub fn inherit(r: *Run, old: *Run) void {
    r.turned = old.turned;
    if (r.program.sort != old.program.sort) return;
    const a = &r.program;
    const b = &old.program;
    const n = r.voices;
    var k: usize = 0;
    for (a.cell_keys) |x| {
        while (k < b.cell_keys.len and b.cell_keys[k].hash < x.hash) k += 1;
        if (k == b.cell_keys.len) break;
        const y = b.cell_keys[k];
        if (y.hash == x.hash) @memcpy(r.cells[x.index * n ..][0..n], old.cells[y.index * n ..][0..n]);
    }
    k = 0;
    for (a.line_keys) |x| {
        while (k < b.line_keys.len and b.line_keys[k].hash < x.hash) k += 1;
        if (k == b.line_keys.len) break;
        const y = b.line_keys[k];
        if (y.hash != x.hash) continue;
        // Their memory changes hands, so nothing long is copied.
        for (r.lines[x.index * n ..][0..n], old.lines[y.index * n ..][0..n]) |*to, *from| {
            if (to.data.len == from.data.len) std.mem.swap(Line, to, from);
        }
    }
}

/// Audio thread: one voice forgets everything. Its delays are emptied as well, which is
/// a lot of work, so this is only for a voice that has failed.
pub fn clear(r: *Run, voice: usize) void {
    var i = voice;
    while (i < r.cells.len) : (i += r.voices) r.cells[i] = @splat(both(0));
    i = voice;
    while (i < r.lines.len) : (i += r.voices) @memset(r.lines[i].data, both(0));
}
/// Where the knobs go in this block, in the words of the text.
pub fn turn(r: *Run, to: *const [Program.most_knobs]f32, frames: usize) void {
    const first = Program.firstKnob(r.program.sort);
    for (0..r.program.knob_count) |i| {
        const goal = to[i];
        const from = if (std.math.isNan(r.turned[i]) or r.program.knobs[i].way == .whole) goal else r.turned[i];
        const way = (goal - from) / @as(f32, @floatFromInt(frames));
        for (r.registers[first + i][0..frames], 1..) |*x, k| x.* = @splat(if (k == frames) goal else from + way * @as(f32, @floatFromInt(k)));
        r.turned[i] = goal;
    }
}
/// What comes in at a jack.
pub fn input(r: *Run, jack: usize) *[block]Pair {
    return &r.registers[jack];
}
pub fn output(r: *const Run) *const [block]Pair {
    return &r.registers[r.program.out];
}
/// Runs one voice. What comes in has to be there already. False if the result is no
/// number any more. Then this voice has to be cleared.
pub fn go(r: *Run, voice: usize, song: *const Song, from: usize, to: usize) bool {
    for (r.program.spans) |x| {
        const steps = r.program.steps[x.from..x.to];
        if (x.circle) {
            for (from..to) |i| for (steps) |*s| r.step(s, voice, song, i, i + 1);
        } else for (steps) |*s| r.step(s, voice, song, from, to);
    }
    var sum = both(0);
    for (r.registers[r.program.out][from..to]) |*x| {
        sum += x.* * both(0);
        x.* = @max(both(-ceiling), @min(both(ceiling), x.*));
    }
    // Nothing times zero is zero, unless it is no number.
    return sum[0] == 0 and sum[1] == 0;
}
/// The first box whose value is no number, or one that is on its way there.
pub fn culprit(r: *const Run, frames: usize) ?u16 {
    var most: f32 = 1e6;
    var loud: ?u16 = null;
    for (r.program.boxes, 0..) |*b, i| for (r.registers[b.reg][0..frames]) |x| {
        const v = @reduce(.Max, @abs(x));
        if (!std.math.isFinite(x[0]) or !std.math.isFinite(x[1])) return @intCast(i);
        if (v > most) {
            most = v;
            loud = @intCast(i);
        }
    };
    return loud;
}
/// How loud each box is just now, and how loud it was.
pub fn listen(r: *Run, frames: usize) void {
    for (r.program.boxes, r.levels) |*b, *level| {
        var peak = @as(f32, @bitCast(level.load(.monotonic))) * 0.97;
        var i: usize = 0;
        while (i < frames) : (i += 7) peak = @max(peak, @reduce(.Max, @abs(r.registers[b.reg][i])));
        level.store(@bitCast(if (std.math.isFinite(peak)) peak else 0), .monotonic);
    }
}

fn step(r: *Run, s: *const Program.Step, voice: usize, song: *const Song, from: usize, to: usize) void {
    const regs = r.registers;
    const cell: *Cell = if (s.cell == Program.nothing) undefined else &r.cells[@as(usize, s.cell) * r.voices + voice];
    if (s.op == .keep) {
        cell[0] = regs[s.in[0]][to - 1];
        return;
    }
    const out = regs[s.to][from..to];
    if (s.op == .load) {
        for (out) |*y| y.* = cell[0];
        return;
    }
    const none: *const [block]Pair = &zeros;
    const a = if (s.in[0] == Program.nothing) none[from..to] else regs[s.in[0]][from..to];
    const b = if (s.in[1] == Program.nothing) none[from..to] else regs[s.in[1]][from..to];
    const c = if (s.in[2] == Program.nothing) none[from..to] else regs[s.in[2]][from..to];
    const each = both(1 / r.rate);
    switch (s.op) {
        .add => for (out, a, b) |*y, u, v| {
            y.* = u + v;
        },
        .sub => for (out, a, b) |*y, u, v| {
            y.* = u - v;
        },
        .mul => for (out, a, b) |*y, u, v| {
            y.* = u * v;
        },
        .div => for (out, a, b) |*y, u, v| {
            // Nothing divided by nothing is nothing.
            const none_there = @abs(v) < both(1e-9);
            y.* = @select(f32, none_there, both(0), u / @select(f32, none_there, both(1), v));
        },
        .neg => for (out, a) |*y, u| {
            y.* = -u;
        },
        .more => for (out, a, b) |*y, u, v| {
            y.* = @select(f32, u > v, both(1), both(0));
        },
        .less => for (out, a, b) |*y, u, v| {
            y.* = @select(f32, u < v, both(1), both(0));
        },
        .min => for (out, a, b) |*y, u, v| {
            y.* = @min(u, v);
        },
        .max => for (out, a, b) |*y, u, v| {
            y.* = @max(u, v);
        },
        .abs => for (out, a) |*y, u| {
            y.* = @abs(u);
        },
        .floor => for (out, a) |*y, u| {
            y.* = @floor(u);
        },
        .wrap => for (out, a) |*y, u| {
            y.* = u - @floor(u);
        },
        .sqrt => for (out, a) |*y, u| {
            y.* = @sqrt(@max(both(0), u));
        },
        .decibels => for (out, a) |*y, u| {
            y.* = both(6.0206) * @log2(@max(both(1e-6), @abs(u)));
        },
        .clip => for (out, a, b, c) |*y, u, v, w| {
            y.* = @max(v, @min(w, u));
        },
        .mix => for (out, a, b, c) |*y, u, v, w| {
            y.* = u + (v - u) * w;
        },
        .polar => {
            const outputs = regs[s.in[3]][from..to];
            for (out, a, b, c, outputs) |*y, x, v, turns, which| {
                inline for (0..2) |side| {
                    const point = modular.polar(finite(x[side]), finite(v[side]), finite(turns[side]));
                    const index: u2 = @intFromFloat(@round(std.math.clamp(finite(which[side]), 0, 3)));
                    y.*[side] = finite(switch (index) {
                        0 => point.x,
                        1 => point.y,
                        2 => point.radius,
                        3 => point.angle,
                    });
                }
            }
        },
        .hz => for (out, a) |*y, u| {
            y.* = hertz(u);
        },
        .octaves => for (out, a) |*y, u| {
            y.* = @log2(@max(both(1e-6), u));
        },
        .db => for (out, a) |*y, u| {
            y.* = exp2(u * both(1.0 / 6.0206));
        },
        .tanh => for (out, a) |*y, u| {
            y.* = tanh(u);
        },
        .compand => for (out, a, b, c) |*y, x, curve, law| {
            inline for (0..2) |side| y.*[side] = modular.compand(finite(x[side]), finite(curve[side]), finite(law[side]));
        },
        .fold => for (out, a) |*y, u| {
            // A triangle that is itself between -1 and 1.
            const t = (u + both(1)) * both(0.25);
            const w = t - @floor(t);
            y.* = both(1) - @abs(both(4) * w - both(2));
        },
        .crush => for (out, a, b) |*y, u, v| {
            const n = exp2(@max(both(1), @min(both(16), v)) - both(1));
            y.* = @round(u * n) / n;
        },
        .left => for (out, a) |*y, u| {
            y.* = both(u[0]);
        },
        .right => for (out, a) |*y, u| {
            y.* = both(u[1]);
        },
        .mono => for (out, a) |*y, u| {
            y.* = both((u[0] + u[1]) * 0.5);
        },
        .stereo => for (out, a, b) |*y, u, v| {
            y.* = .{ (u[0] + u[1]) * 0.5, (v[0] + v[1]) * 0.5 };
        },
        .pan => for (out, a, b) |*y, u, v| {
            const t = std.math.clamp(v[0], -1, 1);
            y.* = u * Pair{ @min(1, 1 - t), @min(1, 1 + t) };
        },
        .pick => {
            const d = regs[s.in[3]][from..to];
            const e = regs[s.in[4]][from..to];
            for (out, a, b, c, d, e) |*y, which, v0, v1, v2, v3| {
                const n = @floor(which + both(0.0001));
                y.* = @select(f32, n < both(1), v0, @select(f32, n < both(2), v1, @select(f32, n < both(3), v2, v3)));
            }
        },
        .last => for (out, a) |*y, u| {
            y.* = cell[0];
            cell[0] = u;
        },

        .sine => for (out, a, b) |*y, pitch, shift| {
            y.* = sine(cell[0] + shift);
            cell[0] = turnOn(cell[0], hertz(pitch) * each);
        },
        .saw => for (out, a) |*y, pitch| {
            const way = pace(hertz(pitch) * each);
            y.* = sawAt(cell[0], way);
            cell[0] = turnOn(cell[0], way);
        },
        .pulse => for (out, a, b) |*y, pitch, width| {
            const way = pace(hertz(pitch) * each);
            const w = @max(both(0.02), @min(both(0.98), width));
            const other = cell[0] + both(1) - w;
            // Two saws, one of them later. What stays is the middle between them.
            y.* = sawAt(cell[0], way) - sawAt(other - @floor(other), way) + both(1) - both(2) * w;
            cell[0] = turnOn(cell[0], way);
        },
        .tri => for (out, a) |*y, pitch| {
            y.* = both(1) - @abs(both(4) * cell[0] - both(2));
            cell[0] = turnOn(cell[0], pace(hertz(pitch) * each));
        },
        .swarm => for (out, a, b) |*y, pitch, spread| {
            const way = hertz(pitch) * each;
            var sum = both(0);
            for (cell[0..7], 0..) |*phase, i| {
                if (cell[7][0] == 0) phase.* = both(@mod(@as(f32, @floatFromInt(i)) * 0.6180339 + @as(f32, @floatFromInt(voice)) * 0.137, 1));
                const off = (@as(f32, @floatFromInt(i)) - 3) / 3;
                const w = pace(way * (both(1) + spread * both(off * 0.00057762)));
                sum += sawAt(phase.*, w) * Pair{ 1 - 0.7 * off, 1 + 0.7 * off };
                phase.* = turnOn(phase.*, w);
            }
            cell[7] = both(1);
            y.* = sum * both(0.3);
        },
        .sync => for (out, a, b) |*y, pitch, base| {
            const way = pace(hertz(pitch) * each);
            const round = pace(hertz(base) * each);
            // One frame late, so that both sides of each jump can be rounded off.
            var held = cell[2];
            var now: Pair = undefined;
            inline for (0..2) |side| {
                var phase = cell[0][side] + way[side];
                var clock = cell[1][side] + round[side];
                var bend: f32 = 0;
                if (clock >= 1) {
                    clock -= 1;
                    // How long ago that was, as a share of a frame.
                    const ago = @min(1, clock / round[side]);
                    var there = phase - way[side] * ago;
                    if (there >= 1) {
                        there -= 1;
                        const since = @min(1, ago + there / way[side]);
                        held[side] -= since * since;
                        bend += (1 - since) * (1 - since);
                    }
                    held[side] -= there * ago * ago;
                    bend += there * (1 - ago) * (1 - ago);
                    phase = way[side] * ago;
                } else if (phase >= 1) {
                    phase -= 1;
                    const ago = @min(1, phase / way[side]);
                    held[side] -= ago * ago;
                    bend += (1 - ago) * (1 - ago);
                }
                cell[0][side] = phase;
                cell[1][side] = clock;
                now[side] = 2 * phase - 1 + bend;
            }
            y.* = held;
            cell[2] = now;
        },
        .tubes => for (out, a, b, c) |*y, pitch, by, lock| {
            // One frame late, as above.
            const way = pace(hertz(pitch) * each);
            const n = @max(both(1), by);
            const own = way / (n * both(analog.Tubes.slack));
            // The tube is ready for a push from half a push before the right one.
            const gap = @max(both(0), @min(both(2), lock * both(2))) * (both(1) - (n - both(0.5)) / (n * both(analog.Tubes.slack)));
            var held = cell[2];
            var now: Pair = undefined;
            inline for (0..2) |side| {
                var phase = cell[0][side] + way[side];
                var v = cell[1][side] + own[side];
                var lit: ?[2]f32 = null;
                if (phase >= 1) {
                    phase -= 1;
                    const ago = @min(1, phase / way[side]);
                    const there = v - own[side] * ago;
                    if (there >= 1 - gap[side]) lit = .{ ago, there };
                }
                if (lit == null and v >= 1) lit = .{ @min(1, (v - 1) / own[side]), 1 };
                var bend: f32 = 0;
                if (lit) |x| {
                    held[side] -= x[1] * x[0] * x[0];
                    bend = x[1] * (1 - x[0]) * (1 - x[0]);
                    v = own[side] * x[0];
                }
                cell[0][side] = phase;
                cell[1][side] = v;
                now[side] = 2 * v - 1 + bend;
            }
            y.* = held;
            cell[2] = now;
        },
        .noise => for (out) |*y| {
            y.* = .{ r.chance(cell, s.cell, voice), r.chance(cell, s.cell, voice) };
        },
        .random => for (out, a) |*y, gate| {
            if (rises(cell, gate)) cell[1] = both(r.chance(cell, s.cell, voice));
            y.* = cell[1];
        },

        .low, .high, .band, .notch => for (out, a, b, c) |*y, x, hz, res| {
            const g = slope(hz, each);
            const k = both(2) - both(1.96) * @max(both(0), @min(both(1), res));
            const d = both(1) / (both(1) + g * (g + k));
            const v1 = (cell[0] + g * (x - cell[1])) * d;
            const v2 = cell[1] + g * v1;
            cell[0] = both(2) * v1 - cell[0];
            cell[1] = both(2) * v2 - cell[1];
            y.* = switch (s.op) {
                .low => v2,
                .band => v1 * k,
                .high => x - k * v1 - v2,
                else => x - k * v1,
            };
        },
        .ladder => for (out, a, b, c) |*y, x, hz, res| {
            const g = slope(hz, each);
            const d = both(1) / (both(1) + g);
            const f = g * d;
            const k = both(4.1) * @max(both(0), @min(both(1.05), res));
            // What the four stages give before anything new comes in.
            const rest = (((cell[0] * f + cell[1]) * f + cell[2]) * f + cell[3]) * d;
            var v = tanh((x * (both(1) + k * both(0.5)) - k * rest) / (both(1) + k * f * f * f * f));
            for (cell[0..4]) |*z| {
                const w = (v - z.*) * f;
                v = w + z.*;
                z.* = v + w;
            }
            y.* = v;
        },
        .howl => circuit(analog.strays.Bare, cell, out, a, b, c, r.rate),
        .logic => circuit(analog.strays.Logic, cell, out, a, b, c, r.rate),
        .bridge => circuit(analog.strays.Bridge, cell, out, a, b, c, r.rate),
        .ring => for (out, a, b, c) |*y, x, hz, ms| {
            const g = slope(hz, each);
            // After so many milliseconds a thousandth is left.
            const k = @min(both(2), both(2198.8) / (@max(both(10), hz) * @max(both(1), ms)));
            const d = both(1) / (both(1) + g * (g + k));
            const v1 = (cell[0] + g * (x - cell[1])) * d;
            const v2 = cell[1] + g * v1;
            cell[0] = both(2) * v1 - cell[0];
            cell[1] = both(2) * v2 - cell[1];
            // A strike is as loud whether it rings for long or not.
            y.* = v1 * @sqrt(k);
        },
        .lowgate => {
            const down = fall(a_first(c) * 2, r.rate);
            const up = fall(12, r.rate);
            for (out, a, b) |*y, x, level| {
                const goal = @max(both(0), @min(both(1), level));
                // The darker it is, the longer the lamp glows.
                const near = @select(f32, goal > cell[0], both(up), both(down) * (both(0.3) + both(2) * cell[0]));
                cell[0] += (goal - cell[0]) * @min(both(1), near);
                const g = slope(both(30) * exp2(cell[0] * both(9.3)), each);
                const f = g / (both(1) + g);
                const w = (x - cell[1]) * f;
                const v = w + cell[1];
                cell[1] = v + w;
                const w2 = (v - cell[2]) * f;
                const v2 = w2 + cell[2];
                cell[2] = v2 + w2;
                y.* = v2 * cell[0];
            }
        },
        .low1, .high1 => for (out, a, b) |*y, x, hz| {
            const g = slope(hz, each);
            const w = (x - cell[0]) * g / (both(1) + g);
            const low = w + cell[0];
            cell[0] = low + w;
            y.* = if (s.op == .low1) low else x - low;
        },
        .thin => for (out, a, b) |*y, x, hz| {
            cell[0] += @max(both(0), hz * each);
            const due = cell[0] >= both(1);
            cell[1] = @select(f32, due, x, cell[1]);
            cell[0] = cell[0] - @floor(cell[0]);
            y.* = cell[1];
        },

        .grain => {
            const reverse = regs[s.in[3]][from..to];
            const line = &r.lines[@as(usize, s.line) * r.voices + voice];
            const long = line.data.len;
            const allocated: f32 = @floatFromInt(long);
            // Of the four guard frames, one covers rounding to the nearest sample.
            const capacity: f32 = @floatFromInt((long - 3) / 2);
            // A live edit can replace a line while retaining its cell.
            if (cell[2][1] != allocated) cell[1] = both(0);
            for (out, a, b, c, reverse) |*y, x, gate, ms, back| {
                // Finish the current fade before accepting a new rising edge.
                if (rises(cell, gate) and cell[1][1] == 0) {
                    cell[1] = .{ 0, @min(capacity, @max(3, framesFor(ms[0], r.rate))) };
                    cell[2] = .{ finite(back[0]), allocated };
                }
                y.* = both(0);
                const age = cell[1][0];
                const size = cell[1][1];
                if (size > 0) {
                    // Start one frame before the trigger when reading backwards.
                    // The two endpoints of the Hann window are exactly silent.
                    if (age > 0 and age < size - 1) {
                        const distance: usize = @intFromFloat(if (cell[2][0] >= 0.5) 1 + 2 * age else size);
                        const weight = @sin(std.math.pi * age / (size - 1));
                        y.* = line.data[(line.at + long - distance) % long] * both(weight * weight);
                    }
                    cell[1] = if (age + 1 == size) both(0) else .{ age + 1, size };
                }
                line.data[line.at] = .{ finite(x[0]), finite(x[1]) };
                line.at = if (line.at + 1 == long) 0 else line.at + 1;
            }
        },
        .gatedelay => {
            const line = &r.lines[@as(usize, s.line) * r.voices + voice];
            const long = line.data.len;
            const longest: f32 = @floatFromInt(long - 4);
            const per = r.rate / 1000;
            for (out, a, b) |*y, gate, ms| {
                // Write before reading so zero delay passes this frame's gate.
                inline for (0..2) |side| {
                    line.data[line.at][side] = if (finite(gate[side]) >= 0.5) 1 else 0;
                    const frames: usize = @intFromFloat(@round(std.math.clamp(finite(ms[side]) * per, 0, longest)));
                    y.*[side] = line.data[(line.at + long - frames) % long][side];
                }
                line.at = if (line.at + 1 == long) 0 else line.at + 1;
            }
        },
        .delay, .comb, .diffuse => {
            const line = &r.lines[@as(usize, s.line) * r.voices + voice];
            const long = line.data.len;
            const longest: f32 = @floatFromInt(long - 3);
            const per = r.rate / 1000;
            // What goes back in can be no sooner than the frame before.
            const least: f32 = if (s.op == .delay) 0 else 1;
            for (out, a, b, c) |*y, x, ms, back| {
                if (s.op == .delay) line.data[line.at] = x;
                var was: Pair = undefined;
                inline for (0..2) |side| {
                    was[side] = tap(line, side, std.math.clamp(finite(ms[side]) * per, least, longest));
                }
                const g = @max(both(-0.995), @min(both(0.995), back));
                switch (s.op) {
                    .delay => y.* = was,
                    .comb => {
                        y.* = x + was * g;
                        line.data[line.at] = y.*;
                    },
                    else => {
                        const v = x + was * g;
                        y.* = was - v * g;
                        line.data[line.at] = v;
                    },
                }
                line.at = if (line.at + 1 == long) 0 else line.at + 1;
            }
        },

        .tune => {
            const line = &r.lines[@as(usize, s.line) * r.voices + voice];
            const long = line.data.len;
            // Two places in the last MS that move, each unheard when it jumps back.
            const size = std.math.clamp(a_first(c) * r.rate / 1000, 32, @max(32, @as(f32, @floatFromInt(long)) - 4));
            for (out, a, b) |*y, x, semitones| {
                line.data[line.at] = x;
                const way = (both(1) - exp2(@max(both(-48), @min(both(48), semitones)) / both(12))) / both(size);
                const other = cell[0] + both(0.5);
                const second = other - @floor(other);
                const share = both(0.5) - both(0.5) * sine(cell[0] + both(0.25));
                var one: Pair = undefined;
                var two: Pair = undefined;
                const most: f32 = @floatFromInt(long - 3);
                inline for (0..2) |side| {
                    one[side] = tap(line, side, std.math.clamp(finite(cell[0][side]) * size, 0, most));
                    two[side] = tap(line, side, std.math.clamp(finite(second[side]) * size, 0, most));
                }
                y.* = two + (one - two) * share;
                cell[0] = turnOn(cell[0], way);
                line.at = if (line.at + 1 == long) 0 else line.at + 1;
            }
        },
        .shift => {
            // Two rows of six allpasses that are a quarter of a turn apart.
            var bends: [12]Pair = undefined;
            for (&bends, quarter) |*to_, p| {
                const w = p * 15 * std.math.pi / r.rate / 2;
                to_.* = both((w - 1) / (w + 1));
            }
            for (out, a, b) |*y, x, hz| {
                var rows = [2]Pair{ x, x };
                for (cell[0..12], bends, 0..) |*z, bend, i| {
                    const v = &rows[i / 6];
                    const w = bend * v.* + z.*;
                    z.* = v.* - bend * w;
                    v.* = w;
                }
                y.* = rows[0] * sine(cell[12] + both(0.25)) + rows[1] * sine(cell[12]);
                cell[12] = turnOn(cell[12], @max(both(-0.49), @min(both(0.49), hz * each)));
            }
        },

        .env => {
            const sustain = regs[s.in[3]][from..to];
            const release = regs[s.in[4]][from..to];
            // Times are asked for once.
            const up = 1000 / (@max(0.1, a_first(b)) * r.rate);
            const down = fall(a_first(c), r.rate);
            const end = fall(a_first(release), r.rate);
            for (out, a, sustain) |*y, gate, level| {
                if (rises(cell, gate)) cell[2] = both(1);
                if (gate[0] <= 0.5) cell[2] = both(0);
                var v = cell[1][0];
                const goal = std.math.clamp(level[0], 0, 1);
                if (cell[2][0] == 1) {
                    v += up;
                    if (v >= 1) {
                        v = 1;
                        cell[2] = both(2);
                    }
                } else if (cell[2][0] == 2) v += (goal - v) * down else v -= v * end;
                cell[1] = both(if (v < 1e-6) 0 else v);
                y.* = cell[1];
            }
        },
        .burst => {
            const widths = regs[s.in[3]][from..to];
            for (out, a, b, c, widths) |*y, gate, count, gap, width| {
                if (rises(cell, gate)) {
                    // Latch the timing per burst. Leave a low frame between pulses.
                    const period = @max(2, framesFor(gap[0], r.rate));
                    cell[1] = .{ @round(std.math.clamp(finite(count[0]), 1, 32)), 0 };
                    cell[2] = .{ period, std.math.clamp(framesFor(width[0], r.rate), 1, period - 1) };
                }
                y.* = both(if (cell[1][0] > 0 and cell[1][1] < cell[2][1]) 1 else 0);
                if (cell[1][0] > 0) {
                    cell[1][1] += 1;
                    if (cell[1][1] >= cell[2][0]) cell[1] = .{ cell[1][0] - 1, 0 };
                }
            }
        },
        .drop => {
            const curves = regs[s.in[3]][from..to];
            for (out, a, b, c, curves) |*y, gate, ms, hold, curve| {
                if (rises(cell, gate)) {
                    const duration = @max(1, framesFor(ms[0], r.rate));
                    cell[1] = .{ framesFor(hold[0], r.rate), duration };
                    cell[2] = .{ duration, std.math.clamp(finite(curve[0]), 0.125, 8) };
                }
                if (cell[1][0] > 0) {
                    y.* = both(1);
                    cell[1][0] -= 1;
                } else if (cell[1][1] > 0) {
                    const left = cell[1][1] / cell[2][0];
                    const power = cell[2][1];
                    y.* = both(if (power == 2) left * left else if (power == 1) left else std.math.pow(f32, left, power));
                    cell[1][1] -= 1;
                } else y.* = both(0);
            }
        },
        .onset => for (out, a, b, c) |*y, x, threshold, rearm| {
            // Either channel can fire. A sustained tone crossing zero should
            // not keep triggering, so count consecutive frames below half.
            const peak = @max(@abs(finite(x[0])), @abs(finite(x[1])));
            const level = @max(1e-6, finite(threshold[0]));
            const hit = cell[0][0] == 0 and peak >= level;
            if (hit) {
                cell[0] = .{ @max(1, framesFor(rearm[0], r.rate)), 0 };
            } else if (cell[0][0] > 0) {
                cell[0][1] = if (peak < level * 0.5) cell[0][1] + 1 else 0;
                if (cell[0][1] >= cell[0][0]) cell[0] = both(0);
            }
            y.* = both(if (hit) 1 else 0);
        },
        .decay => {
            const down = fall(a_first(b), r.rate);
            for (out, a) |*y, gate| {
                if (rises(cell, gate)) cell[1] = both(1);
                y.* = cell[1];
                cell[1] = @select(f32, cell[1] < both(1e-6), both(0), cell[1] - cell[1] * both(down));
            }
        },
        .slope => {
            const again = regs[s.in[3]][from..to];
            const most = both(1000 / r.rate);
            for (out, a, b, c, again) |*y, gate, rise, down, over| {
                if (rises(cell, gate)) cell[2] = both(1);
                const up = cell[2] == both(1);
                const v = cell[1] + @select(f32, up, most / @max(both(0.05), rise), -most / @max(both(0.05), down));
                const starts = @select(f32, over > both(0.5), both(1), both(0));
                cell[2] = @select(f32, v >= both(1), both(0), @select(f32, v <= both(0), starts, cell[2]));
                cell[1] = @max(both(0), @min(both(1), v));
                y.* = cell[1];
            }
        },
        .drift => for (out, a) |*y, hz| {
            if (cell[4][0] == 0) {
                cell[4] = both(1);
                cell[2] = both(r.chance(cell, s.cell, voice));
                cell[3] = both(r.chance(cell, s.cell, voice));
            }
            const t = cell[1];
            y.* = cell[2] + (cell[3] - cell[2]) * t * t * (both(3) - both(2) * t);
            const v = t[0] + std.math.clamp(finite(hz[0]) / r.rate, 0, 1);
            cell[1] = both(v - @floor(v));
            if (v >= 1) {
                cell[2] = cell[3];
                cell[3] = both(r.chance(cell, s.cell, voice));
            }
        },
        .chaos => for (out, a) |*y, hz| {
            // Three values that pull at each other, after Edward Lorenz.
            if (cell[1][1] == 0) {
                cell[0] = .{ 3 + r.chance(cell, s.cell, voice), 5 };
                cell[1] = .{ 20, 1 };
            }
            // Once around takes about three quarters of a unit of time.
            const dt = std.math.clamp(finite(hz[0]) * 0.75 / r.rate, 0, 0.01);
            const u = cell[0][0] + 10 * (cell[0][1] - cell[0][0]) * dt;
            const v = cell[0][1] + (u * (28 - cell[1][0]) - cell[0][1]) * dt;
            const w = cell[1][0] + (u * v - 8.0 / 3.0 * cell[1][0]) * dt;
            cell[0] = .{ std.math.clamp(u, -50, 50), std.math.clamp(v, -50, 50) };
            cell[1][0] = std.math.clamp(w, 0, 80);
            y.* = @max(both(-1), @min(both(1), cell[0] * Pair{ 1.0 / 20.0, 1.0 / 27.0 }));
        },
        .lfo => for (out, a, b) |*y, hz, shift| {
            y.* = sine(cell[0] + shift);
            cell[0] = turnOn(cell[0], hz * each);
        },
        .ramp => for (out, a, b) |*y, hz, gate| {
            if (rises(cell, gate)) cell[1] = both(0);
            y.* = cell[1];
            cell[1] = turnOn(cell[1], hz * each);
        },
        .beat => for (out, a, from..) |*y, long, i| {
            const n: f64 = @max(0.01, finite(long[0]));
            const at = (song.beats + song.each * @as(f64, @floatFromInt(i))) / n;
            y.* = both(@floatCast(if (song.playing) at - @floor(at) else 0));
        },
        .swingphase => for (out, a, b, c) |*y, phase, pairs, amount| {
            inline for (0..2) |side| y.*[side] = modular.swingphase(finite(phase[side]), finite(pairs[side]), finite(amount[side]));
        },
        .stutter => {
            const reverse = regs[s.in[3]][from..to];
            for (out, a, b, c, reverse) |*y, phase, steps, repeats, back| {
                inline for (0..2) |side| y.*[side] = modular.stutter(finite(phase[side]), finite(steps[side]), finite(repeats[side]), finite(back[side]));
            }
        },
        .spreadcv => {
            const shift = regs[s.in[3]][from..to];
            for (out, a, b, c, shift) |*y, x, spread, offset, bias| {
                inline for (0..2) |side| y.*[side] = finite(modular.spreadcv(finite(x[side]), finite(spread[side]), finite(offset[side]), finite(bias[side])));
            }
        },
        .follow => {
            const down = fall(a_first(b) * 3, r.rate);
            for (out, a) |*y, x| {
                const v = @reduce(.Max, @abs(x));
                const was = cell[0][0];
                cell[0] = both(if (v > was) was + (v - was) * 0.05 else was - (was - v) * down);
                y.* = cell[0];
            }
        },
        .slew => {
            const near = both(fall(a_first(b), r.rate));
            for (out, a) |*y, x| {
                cell[0] += (x - cell[0]) * near;
                y.* = cell[0];
            }
        },
        .hold => for (out, a, b) |*y, x, gate| {
            if (rises(cell, gate)) cell[1] = x;
            y.* = cell[1];
        },
        .shiftreg => {
            const feedback = regs[s.in[3]][from..to];
            const reverse = regs[s.in[4]][from..to];
            for (out, a, b, c, feedback, reverse) |*y, x, clock, which, amount, back| {
                if (rises(cell, clock)) {
                    modular.shift(cell[1..9], .{ finite(x[0]), finite(x[1]) }, finite(amount[0]), finite(back[0]) >= 0.5);
                }
                const index: usize = @intFromFloat(@round(std.math.clamp(finite(which[0]), 1, 8)));
                y.* = cell[index];
            }
        },
        .count => for (out, a, b) |*y, gate, of| {
            // The first gate counts as 0.
            if (rises(cell, gate)) {
                const n = if (cell[2][0] == 0) 0 else cell[1][0] + 1;
                cell[2] = both(1);
                cell[1] = both(if (n >= @floor(@max(1, finite(of[0])))) 0 else n);
            }
            y.* = cell[1];
        },
        .euclid => {
            const turned = regs[s.in[3]][from..to];
            for (out, a, b, c, turned) |*y, gate, hits, of, off| {
                if (rises(cell, gate)) {
                    const n = @floor(std.math.clamp(finite(of[0]), 1, 64));
                    const at = if (cell[2][0] == 0) 0 else @mod(cell[1][0] + 1, n);
                    cell[2] = both(1);
                    cell[1] = both(at);
                    const place = @mod(at + @floor(std.math.clamp(finite(off[0]), -64, 64)), n);
                    // Always as many, and the first of them on the first step.
                    const many = @floor(std.math.clamp(finite(hits[0]), 0, n));
                    cell[3] = both(if (@mod(place * many, n) < many) 1 else 0);
                }
                y.* = if (gate[0] > 0.5) cell[3] else both(0);
            }
        },
        // Sixteen steps, written as one reads them. The height of the gate says how loud.
        .steps => {
            const last = regs[s.in[4]][from..to];
            const third = regs[s.in[3]][from..to];
            for (out, a, b, c, third, last) |*y, gate, one, two, three, four| {
                if (rises(cell, gate)) {
                    const at = if (cell[2][0] == 0) 0 else @mod(cell[1][0] + 1, 16);
                    cell[2] = both(1);
                    cell[1] = both(at);
                    const i: u32 = @intFromFloat(at);
                    const beats = [4]f32{ one[0], two[0], three[0], four[0] };
                    const digits: u32 = @intFromFloat(@round(std.math.clamp(finite(beats[i / 4]), 0, 9999)));
                    const digit = digits / ([4]u32{ 1000, 100, 10, 1 })[i % 4] % 10;
                    cell[3] = both(if (digit == 0) 0 else if (digit == 1) 0.7 else 1);
                }
                y.* = if (gate[0] > 0.5) cell[3] else both(0);
            }
        },
        .riff => for (out, a, b, c) |*y, gate, of, change| {
            if (rises(cell, gate)) {
                const n = @floor(std.math.clamp(finite(of[0]), 1, 16));
                const at = if (cell[2][0] == 0) 0 else @mod(cell[1][0] + 1, n);
                const known = cell[2][0];
                const i: usize = @intFromFloat(at);
                const kept: *[2]f32 = @ptrCast(&cell[if (i < 4) 3 + i / 2 else 6 + i / 2]);
                const value = &kept[i % 2];
                const other = (r.chance(cell, s.cell, voice) + 1) / 2 < finite(change[0]);
                // Those that nobody has heard yet are made on the way.
                if (at >= known or other) value.* = r.chance(cell, s.cell, voice);
                cell[2] = both(@max(known, at + 1));
                cell[1] = both(at);
                cell[5] = both(value.*);
            }
            y.* = cell[5];
        },
        .load, .keep => unreachable,
    }
}
const zeros: [block]Pair = @splat(@splat(0));
pub fn both(v: f32) Pair {
    return @splat(v);
}
fn a_first(x: []const Pair) f32 {
    return finite(x[0][0]);
}
/// What went in so many frames ago.
fn tap(line: *const Line, comptime side: usize, far: f32) f32 {
    const long = line.data.len;
    const whole: usize = @intFromFloat(far);
    const part = far - @as(f32, @floatFromInt(whole));
    const at = line.at + 2 * long - whole;
    const near = line.data[at % long][side];
    return near + (line.data[(at - 1) % long][side] - near) * part;
}
/// Where the allpasses of a shifter turn, from 17 Hz to 41 kHz.
const quarter = [12]f32{ 0.3609, 2.7412, 11.1573, 44.7581, 179.6242, 798.4578, 1.2524, 5.5671, 22.3423, 89.6271, 364.7914, 2770.1114 };
fn finite(v: f32) f32 {
    return if (std.math.isFinite(v)) v else 0;
}
/// Whole-frame counters held in a cell. Bound event times like delay times.
fn framesFor(ms: f32, rate: f32) f32 {
    return @round(std.math.clamp(finite(ms), 0, Program.longest_ms) * (rate / 1000));
}
/// Whether a gate has just opened. The first pair of a cell keeps how it was.
fn rises(cell: *Cell, gate: Pair) bool {
    const open = gate[0] > 0.5;
    defer cell[0] = both(if (open) 1 else 0);
    return open and cell[0][0] == 0;
}
/// From -1 to 1. The eighth pair of a cell keeps where the chain of numbers is.
fn chance(r: *const Run, cell: *Cell, number: u16, voice: usize) f32 {
    var x: u32 = @bitCast(cell[7][0]);
    if (x == 0) x = (r.seed *% 0x9e3779b9 ^ @as(u32, number) *% 0x85ebca6b ^ @as(u32, @intCast(voice)) *% 0xc2b2ae35) | 1;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    cell[7][0] = @bitCast(x);
    return @as(f32, @floatFromInt(@as(i32, @bitCast(x)))) / 2147483648.0;
}
/// The share of the way per frame that leaves a thousandth after so many milliseconds.
fn fall(ms: f32, rate: f32) f32 {
    return 1 - exp2(both(-9965.8 / (@max(0.05, ms) * rate)))[0];
}
fn turnOn(phase: Pair, way: Pair) Pair {
    const x = phase + way;
    return x - @floor(x);
}
fn pace(way: Pair) Pair {
    return @max(both(1e-7), @min(both(0.49), way));
}
/// A saw from -1 to 1 whose jump is rounded off over two frames.
fn sawAt(phase: Pair, way: Pair) Pair {
    const t = phase / way;
    const u = (phase - both(1)) / way;
    const after = t + t - t * t - both(1);
    const before = u * u + u + u + both(1);
    const bend = @select(f32, phase < way, after, @select(f32, phase > both(1) - way, before, both(0)));
    return both(2) * phase - both(1) - bend;
}
pub fn hertz(pitch: Pair) Pair {
    return both(261.625565) * exp2(@max(both(-12), @min(both(7), pitch)));
}
/// The tangent of half of the angle per frame, which is what filters go by.
/// The filter of a vintage module as a block. It runs at the rate of the
/// Protein, and two of its eight voices are the left and the right side.
fn circuit(comptime Core: type, cell: *Cell, out: []Pair, in: []const Pair, hz: []const Pair, res: []const Pair, rate: f32) void {
    const w = analog.wide;
    var core = Core{};
    var n: usize = 0;
    inline for (.{ true, false }) |load| {
        n = 0;
        if (!load) for (out, in, hz, res) |*y, x, f, k| {
            const control = analog.vcf.Control{ .k = lanes(@max(both(0), @min(both(1), k))) * w.all(Core.top), .rate = rate };
            const g = w.tune(lanes(@max(both(4), f)), rate) * w.all(Core.bend);
            const v = core.tick(lanes(@max(both(-ceiling), @min(both(ceiling), x))) * w.all(Core.full), g, &control);
            y.* = Pair{ v[0], v[1] } * both(1.0 / Core.full);
        };
        inline for (comptime std.meta.fieldNames(Core)) |name| {
            const field = &@field(core, name);
            switch (@TypeOf(field.*)) {
                w.V => {
                    if (load) field.* = lanes(cell[n]) else cell[n] = .{ field[0], field[1] };
                    n += 1;
                },
                usize => {},
                else => for (field) |*x| {
                    if (load) x.* = lanes(cell[n]) else cell[n] = .{ x[0], x[1] };
                    n += 1;
                },
            }
        }
    }
}
fn lanes(x: Pair) analog.wide.V {
    return .{ x[0], x[1], 0, 0, 0, 0, 0, 0 };
}
fn slope(hz: Pair, each: Pair) Pair {
    const x = @max(both(0.00002), @min(both(0.49), hz * each)) * both(0.5);
    return sine(x) / sine(x + both(0.25));
}
/// Two to the power of x.
pub fn exp2(x: Pair) Pair {
    const v = @max(both(-60), @min(both(60), x));
    const n = @floor(v);
    const f = v - n;
    const p = both(1) + f * (both(0.69314718) + f * (both(0.24022651) + f * (both(0.05550411) + f * (both(0.00961813) + f * (both(0.00133336) + f * both(0.00016907))))));
    const e: Ints = @intFromFloat(n);
    return p * @as(Pair, @bitCast((e + @as(Ints, @splat(127))) << @splat(23)));
}
/// Of a phase in turns.
pub fn sine(turns: Pair) Pair {
    const t = turns - @round(turns);
    // The second and the third quarter are mirrored.
    const half = @select(f32, t < both(0), both(-0.5), both(0.5));
    const u = @select(f32, @abs(t) > both(0.25), half - t, t) * both(std.math.tau);
    const q = u * u;
    return u * (both(1) + q * (both(-0.16666667) + q * (both(0.0083333310) + q * (both(-0.00019840874) + q * both(0.0000027525562)))));
}
pub fn tanh(x: Pair) Pair {
    const v = @max(both(-9), @min(both(9), x));
    const e = exp2(v * both(2.8853900817779268));
    // Close to zero the line itself is closer than a difference of large numbers.
    return @select(f32, @abs(v) < both(0.01), v, (e - both(1)) / (e + both(1)));
}

test {
    _ = @import("modular_tests.zig");
}
