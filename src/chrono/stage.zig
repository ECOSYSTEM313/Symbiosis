//! What one lane plays in one step, once its nuance and the pads have had
//! their say. The written pattern goes in untouched and attacks come out.
//!
//! Three layers, each a function of the step alone:
//!   content  a step of the loop with its nuance, relative to the step
//!   read     which step of the loop is due, and how fast (Half, Reverse..)
//!   play     the notes whose final time lies inside the asked-for step
//! A note can leave its step early or late, so `play` also looks at the two
//! neighbours and keeps what lands in between. No note is heard twice.
const std = @import("std");
const music = @import("chrono");
const Pattern = @import("pattern.zig");
const Nuance = @import("nuance.zig");
const Motion = @import("motion.zig");
const Modulation = @import("modulation.zig");
const Deck = @import("deck.zig");
const Kit = @import("kit.zig");
const Generator = @import("generator.zig");
const performance = @import("performance.zig");
const Settings = music.Settings;
const Attack = Pattern.Attack;
const Attacks = Pattern.Attacks;
const Stage = @This();

p: *const Pattern,
s: Settings,
lane: usize,
base: i64,
run: ?*const Deck.Running = null,
/// The routes and macros that move settings on their own.
matrix: ?*const Modulation = null,
/// A scene says which lanes sound, whatever the pattern has muted.
audible: ?bool = null,
/// This stage counts the lane's own steps, which are not sixteenths.
own: bool = false,
/// Nothing of this part was heard before the step. An early note waits for it.
opening: bool = false,
/// The same part goes on in the next step.
more: bool = true,
lists: *[depths]Attacks = undefined,
/// Lists that live off the stack. They take half a megabyte, which is as much
/// as an audio thread may have in all.
workspace: ?*Workspace = null,
memo: ?*Memo = null,
const depths = 5;
pub const Workspace = [depths]Attacks;
var test_workspace: Workspace = undefined;
/// What bends a step, kept while one step is worked out. Pads and nuance
/// ask for the same steps many times, and each route costs a wave.
const Memo = struct {
    known: u32 = 0,
    index: [32]i64 = undefined,
    mix: [32]Motion.Mix = undefined,
};

fn push(out: *Attacks, a: Attack) void {
    if (out.count < out.items.len) out.push(a);
}
fn width(self: *const Stage, index: i64) i64 {
    return self.s.tick(index + 1) - self.s.tick(index);
}
fn steps(self: *const Stage) i64 {
    return self.p.lanes[self.lane].steps(self.s);
}
fn drums(self: *const Stage) bool {
    return performance.role(self.p, self.lane) == .drums;
}
fn kick(pitch: u7) bool {
    return pitch == 35 or pitch == 36;
}
/// One die per question, lane and step.
fn dice(self: *const Stage, salt: u32, index: i64) u32 {
    const key = music.random(self.s.seed ^ @as(u16, @truncate(salt *% 0x9e37)), @truncate(@as(u64, @bitCast(index))));
    return music.random(@truncate(key), (key & 0xffff0000) | @as(u32, @intCast(self.lane)) << 8 | (salt & 255));
}
fn chance(roll: u32, percent: i32) bool {
    return roll % 100 < percent;
}

/// An empty list for one stage of the work. Each stage has its own.
fn scratch(self: *const Stage, depth: usize) *Attacks {
    const list = &self.lists[depth];
    list.count = 0;
    return list;
}

pub fn play(self: *const Stage, index: i64, out: *Attacks) void {
    // Safe builds fill undefined memory with a pattern, which here would
    // take longer than the music. The work itself keeps its checks.
    @setRuntimeSafety(false);
    if (self.s.bypass or !(self.audible orelse self.p.audible(self.lane))) return;
    const run = if (self.run) |r| (if (r.idle()) null else r) else null;
    const matrix = if (self.matrix) |m| (if (m.touches(&self.s.performance.macros, self.lane)) m else null) else null;
    if (run == null and matrix == null and !self.p.nuance[self.lane].active() and !self.p.motion[self.lane].active()) return self.p.laneNotes(self.s, self.lane, index - self.base, self.base, out);
    var stage = self.*;
    if (self.lane >= 4 and self.p.drumming(self.lane)) {
        stage.s.drum = self.p.extra_kits[self.lane - 4].mix;
        stage.s.performance.local_mix = true;
    }
    stage.lists = self.workspace orelse @panic("this pattern needs a workspace");
    stage.matrix = matrix;
    var memo: Memo = undefined;
    memo.known = 0;
    if (matrix != null) stage.memo = &memo;
    stage.perform(run, index, out);
}
fn perform(self: *const Stage, run: ?*const Deck.Running, index: i64, out: *Attacks) void {
    const start = self.s.tick(index);
    const end = self.s.tick(index + 1);
    // A lane at its own speed already has every note in the right step.
    const moves = !self.p.motion[self.lane].clocked() and self.strays();
    const wide = moves or run != null;
    for ([_]i64{ -1, 0, 1 }) |k| {
        if (k != 0 and (!wide or (if (k < 0) self.opening else !self.more))) continue;
        const cues = if (run) |r| r.cues(self.lane, index + k) else Deck.Cues{};
        if (k != 0 and !moves and !(cues.get(.push) != null)) continue;
        const step = self.scratch(0);
        self.mapped(index + k, &cues, step);
        for (step.slice()) |raw| {
            var a = raw;
            a.tick += self.s.tick(index + k);
            a.end += self.s.tick(index + k);
            if (k == 0 and self.opening and a.tick < start) {
                if (a.grace) continue;
                a.end += start - a.tick;
                a.tick = start;
            }
            if (a.tick >= start and a.tick < end) self.meet(out, a);
        }
    }
}

/// Whether a note can leave the step it was written in.
fn strays(self: *const Stage) bool {
    return self.p.nuance[self.lane].moves() or
        if (self.matrix) |m| m.times(&self.s.performance.macros, self.lane) else false;
}

/// Two notes of a lane can arrive at one moment on one key. Keep the louder.
fn meet(_: *const Stage, out: *Attacks, a: Attack) void {
    var i = out.count;
    while (i > 0 and out.items[i - 1].tick >= a.tick) {
        i -= 1;
        const b = &out.items[i];
        if (b.tick != a.tick or b.lane != a.lane or b.note.pitch != a.note.pitch) continue;
        if (a.note.velocity > b.note.velocity) b.* = a;
        return;
    }
    push(out, a);
}

/// Whether Drop keeps this lane quiet. On every lane at once it takes the
/// kick and the bass, the way a DJ would. On a chosen one it takes that.
pub fn silent(p: *const Pattern, run: *const Deck.Running, lane: usize, index: i64) bool {
    const cues = run.cues(lane, index);
    return quiet(p, lane, &cues);
}
fn quiet(p: *const Pattern, lane: usize, cues: *const Deck.Cues) bool {
    const cue = cues.get(.drop) orelse return false;
    return !cue.all or performance.drops(p, lane);
}

/// Notes that belong to one step of the output, relative to its start.
fn mapped(self: *const Stage, index: i64, cues: *const Deck.Cues, out: *Attacks) void {
    if (cues.mask == 0) return self.due(index, self.s, false, out);
    if (quiet(self.p, self.lane, cues)) return;
    if (cues.get(.roll)) |cue| self.stutter(index, cue, cues, out) else self.read(index, cues, out);
    self.shape(index, cues, out);
}

/// Eighth, sixteenth, then half and a quarter of one.
pub fn slice(amount: u7) u2 {
    return @intCast(@min(3, amount / 25));
}
/// Half a beat, a beat, two beats or a bar.
pub fn loop(amount: u7) i64 {
    return ([4]i64{ 2, 4, 8, 16 })[slice(amount)];
}

/// Repeat the slice the press fell on. A lane that rests there repeats what
/// it played last, as long as that was within a beat.
fn stutter(self: *const Stage, index: i64, cue: Deck.Cue, cues: *const Deck.Cues, out: *Attacks) void {
    const size = slice(cue.amount);
    const n: i64 = if (size == 0) 2 else 1;
    const step = self.scratch(1);
    const from = for (0..5) |back| {
        const at = cue.start - @as(i64, @intCast(back));
        if (@mod(at - cue.start, n) != 0) continue;
        for (0..@intCast(n)) |i| {
            step.count = 0;
            self.read(at + @as(i64, @intCast(i)), cues, step);
            if (step.count > 0) break;
        } else continue;
        break at;
    } else return;
    step.count = 0;
    const source = from + @mod(index - cue.start, n);
    self.read(source, cues, step);
    const w = self.width(index);
    const cuts: i64 = if (size < 2) 1 else @as(i64, 1) << @intCast(size - 1);
    for (step.slice()) |raw| {
        if (cuts > 1 and raw.tick * cuts >= self.width(source)) continue;
        for (0..@intCast(cuts)) |i| {
            var a = raw;
            const offset = @divTrunc(w * @as(i64, @intCast(i)), cuts);
            const len = if (cuts > 1) @min(a.end - a.tick, @divTrunc(w * 4, cuts * 5)) else a.end - a.tick;
            a.tick = raw.tick + offset;
            a.end = a.tick + @max(1, len);
            if (i % 2 == 1) a.note.velocity = louder(a.note.velocity, -12);
            push(out, a);
        }
    }
}

fn louder(v: u7, by: i32) u7 {
    return @intCast(std.math.clamp(@as(i32, v) + by, 1, 127));
}

/// The step of the loop that is due now, fitted into this one.
fn read(self: *const Stage, index: i64, cues: *const Deck.Cues, out: *Attacks) void {
    var i = index;
    if (cues.get(.hold)) |cue| if (i >= cue.start) {
        i = cue.start + @mod(i - cue.start, loop(cue.amount));
    };
    if (cues.get(.reverse)) |cue| if (i >= cue.start) {
        i = 2 * cue.start - i;
    };
    var s = self.s;
    if (cues.get(.dense)) |cue| lift(&s, self.lane, cue.amount);
    const filling = if (cues.get(.fill)) |cue| fill: {
        // The kit throws in its own rolls and soft hits.
        s.drum[0] = 100;
        s.drum[2] = @max(s.drum[2], cue.amount / 2);
        s.drum[3] = @max(s.drum[3], cue.amount);
        break :fill true;
    } else false;
    const w = self.width(index);
    if (cues.get(.half)) |cue| {
        const d = i - cue.start;
        const source = cue.start + @divFloor(d, 2);
        const part = @mod(d, 2);
        const step = self.scratch(2);
        self.due(source, s, filling, step);
        const from = self.width(source);
        for (step.slice()) |raw| {
            if ((raw.tick * 2 >= from) != (part == 1)) continue;
            push(out, moved(raw, @divFloor((raw.tick * 2 - part * from) * w, from), (raw.end - raw.tick) * 2));
        }
    } else if (cues.get(.double)) |cue| {
        for (0..2) |part| {
            const at: i64 = @intCast(part);
            const source = cue.start + 2 * (i - cue.start) + at;
            const step = self.scratch(2);
            self.due(source, s, filling, step);
            const from = self.width(source);
            for (step.slice()) |raw| push(out, moved(raw, @divFloor((raw.tick + at * from) * w, 2 * from), @max(1, @divTrunc(raw.end - raw.tick, 2))));
        }
    } else {
        const from = self.width(i);
        if (from == w) return self.due(i, s, filling, out);
        const step = self.scratch(2);
        self.due(i, s, filling, step);
        for (step.slice()) |raw| push(out, moved(raw, @divFloor(raw.tick * w, from), raw.end - raw.tick));
    }
}
/// One step of the host's time, from a lane that may run at another speed.
fn due(self: *const Stage, index: i64, s: Settings, filling: bool, out: *Attacks) void {
    const m = &self.p.motion[self.lane];
    if (!m.clocked()) return self.content(index, s, filling, out);
    // The lane plays straight in its own steps. Then its time is stretched,
    // and the swing of the project bends what comes out.
    var lane = self.*;
    lane.own = true;
    lane.s.swing = 0;
    var straight = s;
    straight.swing = 0;
    const unit = music.ticks_per_step;
    const local = index - self.base;
    const w = self.width(index);
    const step = self.scratch(4);
    // Only a note that can stray is looked for in the steps around these.
    const margin = @intFromBool(self.strays());
    var j = m.inner(local) - margin;
    const last = m.inner(local + 1) + margin;
    while (j <= last) : (j += 1) {
        // An early note belongs to the step after. Without one it stays out.
        if (!self.more and m.outer(j * unit) >= (local + 1) * unit) break;
        step.count = 0;
        lane.content(self.base + j, straight, filling, step);
        for (step.slice()) |raw| {
            var at = m.outer(j * unit + raw.tick);
            // Nothing comes before the first note of the loop.
            if (at < 0 and j >= 0) {
                if (raw.grace) continue;
                at = 0;
            }
            const x = at - local * unit;
            if (x < 0 or x >= unit) continue;
            push(out, moved(raw, @divFloor(x * w, unit), @max(1, m.outer(raw.end - raw.tick))));
        }
    }
}
fn moved(raw: Attack, tick: i64, len: i64) Attack {
    var a = raw;
    a.tick = tick;
    a.end = tick + len;
    return a;
}
fn levelOf(s: *Settings, lane: usize) *u7 {
    return switch (lane) {
        0 => &s.melody,
        1 => &s.bass,
        2 => &s.chords,
        3 => &s.drums,
        else => &s.levels[lane - 4],
    };
}
fn lift(s: *Settings, lane: usize, amount: u7) void {
    const level = levelOf(s, lane);
    level.* = @min(100, level.* +| amount);
    if (lane != Pattern.kit_lane and !s.performance.local_mix) return;
    for ([_]usize{ 2, 3 }) |i| s.drum[i] = @min(100, s.drum[i] +| amount / 2);
}

/// Pads that change the notes of a step rather than choosing it.
fn shape(self: *const Stage, index: i64, cues: *const Deck.Cues, out: *Attacks) void {
    const w = self.width(index);
    const kit = self.drums();
    if (kit) {
        if (cues.get(.hats) != null and self.p.allowsDrum(self.lane, 3)) self.hats(index, w, out);
        if (cues.get(.fill)) |cue| self.build(index, w, cue, out);
    }
    if (cues.get(.dense)) |cue| self.echo(index, w, cue, out);
    if (cues.get(.drift)) |cue| {
        const r = self.dice(60, index);
        if (chance(r, cue.amount)) self.bend(r >> 8, w, out);
    }
    var used: usize = 0;
    for (0..out.count) |i| {
        var a = out.items[i];
        if (cues.get(.thin)) |cue| {
            // The one keeps its kick. Voices of a chord leave together.
            const key: u32 = if (kit) a.note.pitch else 0;
            const anchor = kit and kick(a.note.pitch) and @mod(index, 4) == 0;
            if (!anchor and chance(self.dice(61 + key * 256, index * 8 + @divFloor(a.tick * 8, w)), cue.amount)) continue;
        }
        if (!kit) {
            if (cues.get(.mirror) != null) performance.mirror(self.p, &a);
            const octaves = reach(cues.get(.up)) - reach(cues.get(.down));
            if (octaves != 0) {
                const pitch = @as(i32, a.note.pitch) + 12 * octaves;
                a.note.pitch = @intCast(if (pitch < 0) @mod(pitch, 12) else if (pitch > 127) 116 + @mod(pitch - 116, 12) else pitch);
            }
            if (cues.get(.gate)) |cue| a.end = a.tick + @max(1, @divTrunc((a.end - a.tick) * swell(cue.amount), 100));
        }
        if (cues.get(.accent)) |cue| {
            const pos: u4 = @intCast(@mod(index, 16));
            a.note.velocity = louder(a.note.velocity, @divTrunc(Nuance.contour(.beat, pos) * cue.amount, 100));
        }
        if (cues.get(.push)) |cue| {
            const late: i64 = if (@mod(index, 2) == 1) 45 else if (@mod(index, 4) == 2) 15 else 0;
            const by = @divTrunc(late * cue.amount * w, 10_000);
            a.tick += by;
            a.end += by;
        }
        out.items[used] = a;
        used += 1;
    }
    out.count = used;
    // Voices of an octave can land on one key.
    if (cues.get(.up) != null) unique(out);
}
fn reach(cue: ?Deck.Cue) i32 {
    const c = cue orelse return 0;
    return if (c.amount < 50) 1 else 2;
}
/// Below the middle notes get short, above it they run into each other.
pub fn swell(amount: u7) i64 {
    const a: i64 = amount;
    return if (a < 50) 10 + @divTrunc(a * 9, 5) else 100 + (a - 50) * 8;
}
fn unique(out: *Attacks) void {
    var used: usize = 0;
    for (out.items[0..out.count]) |a| {
        for (out.items[0..used]) |b| {
            if (a.tick == b.tick and a.note.pitch == b.note.pitch) break;
        } else {
            out.items[used] = a;
            used += 1;
        }
    }
    out.count = used;
}

/// Whether the density control reaches this lane. Written parts ignore it.
fn graded(self: *const Stage) bool {
    const p = self.p;
    return !p.score.owns(self.lane) and !Generator.enabled(p, self.lane);
}
fn single(self: *const Stage, tick: i64, len: i64, pitch: u7, velocity: i32) Attack {
    return .{
        .lane = @intCast(self.lane),
        .drum = true,
        .independent = true,
        .tick = tick,
        .end = tick + @max(1, len),
        .note = .{ .channel = self.p.tracks[self.lane].channel, .pitch = pitch, .velocity = @intCast(std.math.clamp(velocity, 1, 127)) },
    };
}
/// Closed hats in thirty-seconds, in place of the written ones.
fn hats(self: *const Stage, index: i64, w: i64, out: *Attacks) void {
    var used: usize = 0;
    for (0..out.count) |i| {
        if (self.p.isHat(self.lane, out.items[i].note.pitch)) continue;
        out.items[used] = out.items[i];
        used += 1;
    }
    out.count = used;
    for (0..2) |i| push(out, self.single(@divTrunc(w * @as(i64, @intCast(i)), 2), 77, self.p.drumKey(self.lane, 3), if (i == 0 and @mod(index, 2) == 0) 96 else 60));
}
/// A snare that fills the gaps and swells until the pad is let go.
fn build(self: *const Stage, index: i64, w: i64, cue: Deck.Cue, out: *Attacks) void {
    const held = @min(16, index - cue.start);
    if (!chance(self.dice(62, index), @divTrunc(@as(i32, cue.amount) * (40 + @as(i32, @intCast(held)) * 4), 100))) return;
    if (self.p.drumming(self.lane) and !self.p.allowsDrum(self.lane, 1)) return;
    const snare = self.p.drumKey(self.lane, 1);
    for (out.slice()) |a| if (a.note.pitch == snare or a.note.pitch >= 37 and a.note.pitch <= 40) return;
    const velocity: i32 = 52 + 4 * @as(i32, @intCast(held));
    push(out, self.single(0, @divTrunc(w, 2), snare, velocity));
    if (held >= 8 and @mod(index, 2) == 1) push(out, self.single(@divTrunc(w, 2), @divTrunc(w, 3), snare, velocity - 10));
}
/// A softer second hit halfway, for notes that no density reaches.
fn echo(self: *const Stage, index: i64, w: i64, cue: Deck.Cue, out: *Attacks) void {
    if (!chance(self.dice(63, index), cue.amount)) return;
    const n = out.count;
    const all = !self.graded();
    for (0..n) |i| {
        var a = out.items[i];
        if (!all and !a.manual or a.tick * 4 >= w or a.tick < 0 or kick(a.note.pitch)) continue;
        const half = @divTrunc(w, 2);
        a.note.velocity = @intCast(@max(1, @as(u32, a.note.velocity) * 6 / 10));
        a.end = a.tick + half + @max(1, @min(a.end - a.tick, @divTrunc(half * 4, 5)));
        a.tick += half;
        push(out, a);
    }
}

// ---- cycles and modulation ----

/// Where a step begins, in straight ticks of the host.
fn when(self: *const Stage, index: i64) i64 {
    const unit = music.ticks_per_step;
    return if (self.own) self.base * unit + self.p.motion[self.lane].outer((index - self.base) * unit) else index * unit;
}
/// Everything that bends this step, from the lane's cycle and the matrix.
fn mixed(self: *const Stage, index: i64) Motion.Mix {
    var m = Motion.Mix{};
    const motion = &self.p.motion[self.lane];
    if (motion.count > 1) m.add(motion.turns[motion.turn(index - self.base, self.steps())]);
    const matrix = self.matrix orelse return m;
    const memo = self.memo orelse {
        matrix.mix(&self.s.performance.macros, self.lane, self.when(index), &m);
        return m;
    };
    // A lane only ever asks in its own steps or only in the host's.
    const place: u5 = @truncate(@as(u64, @bitCast(index)));
    const bit = @as(u32, 1) << place;
    if (memo.known & bit != 0 and memo.index[place] == index) return memo.mix[place];
    matrix.mix(&self.s.performance.macros, self.lane, self.when(index), &m);
    memo.known |= bit;
    memo.index[place] = index;
    memo.mix[place] = m;
    return m;
}
/// The part of it that changes notes which are already chosen.
fn bent(self: *const Stage, index: i64, w: i64, m: *const Motion.Mix, out: *Attacks) void {
    const kit = self.drums();
    const degrees: i8 = @intCast(std.math.clamp(m.degrees, -35, 35));
    const by = if (kit) 0 else std.math.clamp(m.octaves, -5, 5) * 12;
    var used: usize = 0;
    for (0..out.count) |i| {
        var a = out.items[i];
        // Voices of a chord leave together.
        const key: u32 = if (kit) a.note.pitch else 0;
        if (m.thin > 0 and chance(self.dice(64 + key * 256, index * 8 + @divFloor(a.tick * 8, w)), m.thin)) continue;
        if (!kit and (degrees != 0 or by != 0)) {
            const pitch = @as(i32, self.degree(a.note.pitch, degrees)) + by;
            a.note.pitch = @intCast(if (pitch < 0) @mod(pitch, 12) else if (pitch > 127) 116 + @mod(pitch - 116, 12) else pitch);
            a.mirror_pitch = null;
        }
        if (!kit and m.gate != 0) {
            const g = std.math.clamp(m.gate, -100, 100);
            a.end = a.tick + @max(1, @divTrunc((a.end - a.tick) * (100 + if (g < 0) @divTrunc(g * 9, 10) else g * 3), 100));
        }
        out.items[used] = a;
        used += 1;
    }
    out.count = used;
    if (!kit and (degrees != 0 or by != 0)) unique(out);
    if (m.hits <= 0 or out.count == 0) return;
    const whole = out.count;
    for (0..whole) |i| {
        if (out.items[i].tick < 0 or out.items[i].tick * 4 >= w) continue;
        self.split(i, @min(3, m.hits) + 1, w, 12, out);
    }
    std.mem.sort(Attack, out.items[0..out.count], {}, earlier);
}

// ---- nuance ----

/// The written step, before any nuance, relative to its own start.
fn written(self: *const Stage, index: i64, s: Settings, filling: bool, out: *Attacks) void {
    const m = self.mixed(index);
    self.chosen(index, s, filling, &m, out);
}
fn chosen(self: *const Stage, index: i64, s: Settings, filling: bool, m: *const Motion.Mix, out: *Attacks) void {
    std.debug.assert(out.count == 0);
    if (m.rest) return;
    var i = index;
    const n = &self.p.nuance[self.lane];
    if (!n.off and n.get(.slice) != 0) i += self.sliced(index);
    if (m.rotate != 0) {
        const pos = @mod(i - self.base, self.steps());
        i += @mod(pos - m.rotate, self.steps()) - pos;
    }
    var t = s;
    t.performance.fill = filling or m.fill;
    if (m.fill and (self.lane == Pattern.kit_lane or t.performance.local_mix)) {
        t.drum[0] = 100;
        t.drum[2] = @max(t.drum[2], 35);
        t.drum[3] = @max(t.drum[3], 70);
    }
    if (m.density != 0) {
        const level = levelOf(&t, self.lane);
        // A lane that was turned all the way down stays down.
        if (level.* != 0) level.* = @intCast(std.math.clamp(@as(i32, level.*) + m.density, 0, 100));
        t.performance.pulses = @intCast(std.math.clamp(@divTrunc(@as(i32, @intCast(self.steps())) * m.density, 100), -100, 100));
    }
    self.p.laneNotes(t, self.lane, i - self.base, self.base, out);
    const from = self.s.tick(i);
    // Swing makes some steps longer than others.
    const w = self.width(index);
    const was = self.width(i);
    for (out.items[0..out.count]) |*a| a.* = moved(a.*, @divFloor((a.tick - from) * w, was), a.end - a.tick);
    self.looped(index, i, t, out);
}
/// Pitches from a loop that is shorter or longer than the rhythm.
fn looped(self: *const Stage, index: i64, from: i64, s: Settings, out: *Attacks) void {
    const len = self.p.motion[self.lane].pitch;
    if (len == 0 or out.count == 0 or self.drums() or self.p.score.owns(self.lane)) return;
    const mine = self.p.cell(s, self.p.at(s, self.lane, from - self.base));
    const theirs = self.p.sung(s, self.lane, @mod(index - self.base, len));
    if (theirs.count == 0) return;
    for (out.items[0..out.count]) |*a| {
        const rank = for (0..mine.count) |i| {
            if (mine.pitch(i) == a.note.pitch) break i;
        } else 0;
        a.note.pitch = theirs.pitch(@min(rank, theirs.count - 1));
        a.mirror_pitch = null;
    }
    unique(out);
}
/// How far to look instead, when one quarter of the loop is rearranged.
fn sliced(self: *const Stage, index: i64) i64 {
    const n = &self.p.nuance[self.lane];
    const size = @divTrunc(self.steps(), 4);
    if (size == 0) return 0;
    const local = @mod(index - self.base, self.steps());
    const from = size * (n.get(.slice) - 1);
    const x = local - from;
    const next = @mod(from + size, size * 4);
    const y = local - next;
    const mine = x >= 0 and x < size;
    const after = y >= 0 and y < size;
    if (n.is(.slice, .swap)) return if (mine) next - from else if (after) from - next else 0;
    if (n.is(.slice, .repeat)) return if (after) from - next else 0;
    if (!mine) return 0;
    if (n.is(.slice, .reverse)) return size - 1 - 2 * x;
    return @mod(x + @divTrunc(size, 2), size) - x;
}

fn content(self: *const Stage, index: i64, s: Settings, filling: bool, out: *Attacks) void {
    const m = self.mixed(index);
    self.chosen(index, s, filling, &m, out);
    const live = &self.p.nuance[self.lane];
    const plain = Nuance{};
    const n = if (live.active()) live else &plain;
    const bends = !std.meta.eql(m, Motion.Mix{});
    if (m.rest or n == &plain and !bends and self.p.motion[self.lane].accent == 0) return;
    const w = self.width(index);
    const kit = self.drums();
    const local = @mod(index - self.base, self.steps());
    if (n.get(.drift) != 0) self.wander(index, local, w, out);
    if (out.count == 0) {
        if (n.get(.ghost) != 0) self.ghost(index, local, w, out);
        if (n.get(.connect) != 0 and !kit and out.count == 0) self.connect(index, local, w, out);
        if (out.count == 0) return;
    }
    if (bends) self.bent(index, w, &m, out);
    if (out.count == 0) return;
    if (n.get(.chop) != 0) self.chop(local, w, out);
    if (n.get(.strum) != 0) self.strum(index, kit, out);

    const pos: u4 = @intCast(@mod(index, 16));
    const human = n.get(.human);
    var by: i64 = m.timing + @divTrunc(@as(i64, n.get(.nudge)) * music.ticks_per_step, 100);
    if (n.get(.groove) != 0) by += @divTrunc(Nuance.pocket(@fromBackingInt(n.mode[@backingInt(Nuance.Tool.groove)]), pos) * n.get(.groove), 100);
    if (human != 0 and !n.is(.human, .level)) {
        const r = self.dice(70, index);
        // Two dice, so most hits stay close to the grid.
        const spread = @as(i64, r % 33) + (r >> 8) % 33 - 32;
        by += @divTrunc(spread * human * 26, 3200);
    }
    // Swing leaves little room on one side. A note may reach into the step
    // beside it, grace note and all, but never past it.
    by = std.math.clamp(by, -@min(108, self.width(index - 1) - 60), @min(108, @divTrunc(self.width(index + 1), 2)));
    const contour = m.velocity + self.p.motion[self.lane].stress(index - self.base) + if (n.get(.accent) != 0) @divTrunc(Nuance.contour(@fromBackingInt(n.mode[@backingInt(Nuance.Tool.accent)]), pos) * n.get(.accent), 100) else 0;
    for (out.items[0..out.count], 0..) |*a, i| {
        a.tick += by;
        a.end += by;
        var level = contour;
        if (human != 0 and !n.is(.human, .time)) {
            const r = self.dice(71 + @as(u32, @intCast(i % 8)) * 256, index);
            level += @divTrunc((@as(i32, @intCast(r % 21)) + @as(i32, @intCast((r >> 8) % 21)) - 20) * human, 100);
        }
        if (level != 0) a.note.velocity = louder(a.note.velocity, level);
    }
}

/// Which loop Drift is on. Held, it stays on the one that was chosen.
pub fn cycle(self: *const Stage, index: i64) i64 {
    const n = &self.p.nuance[self.lane];
    return if (n.is(.drift, .held)) n.cycle else @mod(@divFloor(index - self.base, self.steps()), 128);
}
/// One or two notes change per loop. Each change stays for four loops and
/// then goes back, so the lane keeps moving but never runs away.
fn wander(self: *const Stage, index: i64, local: i64, w: i64, out: *Attacks) void {
    if (out.count == 0) return;
    const amount = self.p.nuance[self.lane].get(.drift);
    const now = self.cycle(index);
    const len: u32 = @intCast(self.steps());
    for (0..4) |age| for (0..2) |nth| {
        const event = @mod(now - @as(i64, @intCast(age)), 128) * 2 + @as(i64, @intCast(nth));
        const r = self.dice(80, event);
        if (!chance(r, if (nth == 0) amount * 2 else amount * 2 - 100)) continue;
        // The first of some random places that has a note in it. Most of
        // the time none of them is this step, and nothing else matters.
        var places: [8]u32 = undefined;
        for (&places, 0..) |*place, i| place.* = self.dice(81 + @as(u32, @intCast(i)) * 256, event) % len;
        const turn = std.mem.indexOfScalar(u32, &places, @intCast(local)) orelse continue;
        const mine = for (places[0..turn]) |place| {
            const other = self.scratch(3);
            self.written(index - local + place, self.s, false, other);
            if (other.count > 0) break false;
        } else true;
        if (mine) self.bend(r >> 8, w, out);
        if (out.count == 0) return;
    };
}
/// One small change to what a step plays.
fn bend(self: *const Stage, r: u32, w: i64, out: *Attacks) void {
    if (out.count == 0) return;
    const last = &out.items[out.count - 1];
    if (self.drums()) {
        if (kick(last.note.pitch) and out.count == 1) {
            if (r % 3 == 0) last.note.velocity = louder(last.note.velocity, -20);
            return;
        }
        switch (r % 4) {
            0 => out.count -= 1,
            1 => self.twice(w, out),
            2 => last.note.velocity = @intCast(@max(1, @as(u32, last.note.velocity) * 6 / 10)),
            else => if (last.tick * 2 < w) {
                last.tick += @divTrunc(w, 2);
                last.end += @divTrunc(w, 2);
            },
        }
        return;
    }
    switch (r % 8) {
        0, 1 => last.note.pitch = self.degree(last.note.pitch, 1),
        2, 3 => last.note.pitch = self.degree(last.note.pitch, -1),
        4 => last.note.pitch = self.degree(last.note.pitch, if (r & 256 == 0) 2 else -2),
        5 => if (last.note.pitch < 96) {
            last.note.pitch += 12;
        },
        6 => self.twice(w, out),
        else => if (out.count == 1) {
            out.count = 0;
        } else {
            out.count -= 1;
        },
    }
    unique(out);
}
/// The last note again, softer, halfway through the step.
fn twice(_: *const Stage, w: i64, out: *Attacks) void {
    var a = out.items[out.count - 1];
    const half = @divTrunc(w, 2);
    if (a.tick >= half) return;
    const len = a.end - a.tick;
    out.items[out.count - 1].end = a.tick + @max(1, @min(len, @divTrunc(half * 4, 5)));
    a.tick += half;
    a.end = a.tick + @max(1, if (len > w) len - half else @min(len, @divTrunc(half * 4, 5)));
    a.note.velocity = @intCast(@max(1, @as(u32, a.note.velocity) * 3 / 4));
    push(out, a);
}
fn pitchSet(self: *const Stage) music.PitchSet {
    if (self.p.keyFor(self.lane)) |key| return music.sets[key.scale].transpose(key.tonic);
    return self.p.generator.rootScale(self.s).transpose(self.s.tonic());
}

/// Some steps of the scale away.
fn degree(self: *const Stage, pitch: u7, by: i8) u7 {
    const key = self.pitchSet();
    const direction: i16 = std.math.sign(by);
    var left = @abs(by);
    var p: i16 = pitch;
    while (left > 0) {
        p += direction;
        if (p < 0 or p > 127) return pitch;
        if (key.contains(@intCast(p))) left -= 1;
    }
    return @intCast(p);
}

const Found = struct { steps: i64, a: Attack };
/// The nearest note before or after a rest, relative to the resting step.
fn nearby(self: *const Stage, index: i64, direction: i64, limit: usize) ?Found {
    for (1..limit + 1) |d| {
        const at = index + direction * @as(i64, @intCast(d));
        const step = self.scratch(3);
        self.written(at, self.s, false, step);
        if (step.count == 0) continue;
        const by = self.s.tick(at) - self.s.tick(index);
        const a = step.items[if (direction < 0) step.count - 1 else 0];
        return .{ .steps = @intCast(d), .a = moved(a, a.tick + by, a.end - a.tick) };
    }
    return null;
}
/// Soft hits in the gaps, at 15 to 35 percent of the note they echo.
fn ghost(self: *const Stage, index: i64, local: i64, w: i64, out: *Attacks) void {
    const r = self.dice(72, local);
    if (!chance(r, @divTrunc(self.p.nuance[self.lane].get(.ghost) * 7, 10))) return;
    const soft = 15 + (r >> 8) % 21;
    if (self.drums()) {
        // Snares and hats have ghosts. A kick would change the beat.
        for (1..9) |d| {
            const step = self.scratch(3);
            self.written(index - @as(i64, @intCast(d)), self.s, false, step);
            for (step.slice()) |a| {
                if (kick(a.note.pitch) or a.note.pitch == 46 or a.note.pitch >= 49) continue;
                push(out, self.single(0, @divTrunc(w, 3), a.note.pitch, @intCast(@max(12, @as(u32, a.note.velocity) * soft / 100))));
                return;
            }
        }
        return;
    }
    const found = self.nearby(index, -1, 8) orelse return;
    if (found.a.end > 0) return; // still sounding
    var a = moved(found.a, 0, @divTrunc(w, 2));
    a.note.velocity = @intCast(@max(12, @as(u32, a.note.velocity) * soft / 100));
    a.mirror_pitch = null;
    push(out, a);
}
/// Passing notes of the scale between two notes with room in between.
fn connect(self: *const Stage, index: i64, local: i64, w: i64, out: *Attacks) void {
    if (performance.role(self.p, self.lane) == .chords) return;
    const r = self.dice(73, local);
    if (!chance(r, self.p.nuance[self.lane].get(.connect))) return;
    const before = self.nearby(index, -1, 4) orelse return;
    const after = self.nearby(index, 1, 4) orelse return;
    if (before.a.end > 0) return;
    const from: i64 = before.a.note.pitch;
    const to: i64 = after.a.note.pitch;
    const ideal: u7 = @intCast(from + @divTrunc((to - from) * before.steps, before.steps + after.steps));
    const key = self.pitchSet();
    var pitch = if (key.contains(ideal)) ideal else self.degree(ideal, if (to >= from) 1 else -1);
    // A line that stays put gets a neighbour.
    if (pitch == before.a.note.pitch or pitch == after.a.note.pitch) pitch = self.degree(before.a.note.pitch, if (to > from) 1 else if (to < from) -1 else if (r >> 9 & 1 == 0) 1 else -1);
    var a = moved(before.a, 0, @divTrunc(w * 4, 5));
    a.note.pitch = pitch;
    a.note.velocity = @intCast(@max(1, @as(u32, a.note.velocity) * 3 / 4));
    a.mirror_pitch = null;
    push(out, a);
}
/// Cut some hits into shorter ones that fade, with a gap after each.
fn chop(self: *const Stage, local: i64, w: i64, out: *Attacks) void {
    const n = &self.p.nuance[self.lane];
    const cuts: i64 = Nuance.chops[n.mode[@backingInt(Nuance.Tool.chop)]];
    const whole = out.count;
    for (0..whole) |i| {
        const raw = out.items[i];
        const key: u32 = if (self.drums()) raw.note.pitch else 0;
        if (raw.tick * 4 >= w or raw.drum and kick(raw.note.pitch) or !chance(self.dice(74 + key * 256, local), n.get(.chop))) continue;
        self.split(i, cuts, w, 10, out);
    }
    std.mem.sort(Attack, out.items[0..out.count], {}, earlier);
}
/// One hit as several, each a little softer than the last.
fn split(_: *const Stage, i: usize, cuts: i64, w: i64, soft: i64, out: *Attacks) void {
    const raw = out.items[i];
    const room = w - raw.tick;
    const part = @divTrunc(room, cuts);
    const len = @max(1, @divTrunc(part * 11, 20));
    out.items[i].end = raw.tick + len;
    for (1..@intCast(cuts)) |k| {
        const c: i64 = @intCast(k);
        var a = raw;
        a.tick = raw.tick + @divTrunc(room * c, cuts);
        a.end = if (c == cuts - 1 and raw.end > raw.tick + w) raw.end else a.tick + len;
        a.note.velocity = @intCast(@max(1, @divTrunc(@as(i64, raw.note.velocity) * (soft - c), soft)));
        push(out, a);
    }
}
fn earlier(_: void, a: Attack, b: Attack) bool {
    return a.tick < b.tick;
}
/// Chords roll open one voice at a time. A single note gets a grace note
/// from the scale step below, and a drum gets a flam.
fn strum(self: *const Stage, index: i64, kit: bool, out: *Attacks) void {
    const n = &self.p.nuance[self.lane];
    const amount = n.get(.strum);
    const lead: i64 = -@as(i64, @max(8, @divTrunc(amount * 58, 100)));
    if (kit) {
        for (0..out.count) |i| {
            var a = out.items[i];
            if (a.note.pitch < 37 or a.note.pitch > 41 or a.tick != 0) continue;
            a.tick = lead;
            a.end = -1;
            a.grace = true;
            a.note.velocity = @intCast(@max(1, @as(u32, a.note.velocity) * 9 / 20));
            push(out, a);
            return;
        }
        return;
    }
    var chord: usize = 0;
    while (chord < out.count and out.items[chord].tick == out.items[0].tick) chord += 1;
    if (chord == 1) {
        var a = out.items[0];
        if (a.tick != 0) return;
        a.note.pitch = self.degree(a.note.pitch, if (n.is(.strum, .down)) 1 else if (n.is(.strum, .alt) and @mod(index, 4) >= 2) 1 else -1);
        a.tick = lead;
        a.end = 0;
        a.grace = true;
        a.mirror_pitch = null;
        a.note.velocity = @intCast(@max(1, @as(u32, a.note.velocity) * 3 / 5));
        push(out, a);
        return;
    }
    if (out.items[0].tick != 0) return;
    const group = out.items[0..chord];
    const down = n.is(.strum, .down) or n.is(.strum, .alt) and @mod(index, 4) >= 2;
    std.mem.sort(Attack, group, down, higher);
    const gap = @max(2, @min(@divTrunc(@as(i64, amount) * 50, 100), @divTrunc(120, @as(i64, @intCast(chord - 1)))));
    for (group, 0..) |*a, i| {
        const by = gap * @as(i64, @intCast(i));
        a.tick += by;
        a.end = @max(a.end, a.tick + 1);
        // Only the first voice ends the chord before it.
        if (i > 0) a.independent = true;
    }
    std.mem.sort(Attack, out.items[0..out.count], {}, earlier);
}
fn higher(down: bool, a: Attack, b: Attack) bool {
    return if (down) a.note.pitch > b.note.pitch else a.note.pitch < b.note.pitch;
}

// ---- writing it out ----

/// Replace a pattern's lanes with what they play now, as notes that can be
/// edited. Timing stays with the nuance, which no grid could hold.
pub fn bake(p: *Pattern, s: *Settings, run: ?*const Deck.Running, recorded: ?*const Modulation, only: ?usize, from: i64, total: u8) void {
    const before = p.*;
    var old = p.*;
    for (&old.nuance) |*n| {
        const kept = n.timing();
        for (&n.amount, kept.amount) |*a, b| if (b != 0) {
            a.* = 0;
        };
    }
    const was = s.*;
    for (0..p.count) |l| {
        if (only != null and only.? != l) continue;
        const stage = Stage{ .p = &old, .s = was, .lane = l, .base = 0, .run = run, .matrix = recorded };
        const kit = before.drumming(l) and manual: {
            for (before.cells[l]) |c| if (c.manual) break :manual false;
            break :manual true;
        };
        const mute = before.lanes[l];
        old.lanes[l].mute = false;
        old.lanes[l].solo = true;
        if (kit) {
            if (l == Pattern.kit_lane) {
                p.kit.settle(s);
            } else {
                var local = p.kitPlace(s.*, l).s;
                local.drums = Pattern.density(s.*, l);
                p.editKit(l).settle(&local);
                p.extra_kits[l - 4].mix = local.drum;
                s.levels[l - 4] = local.drums;
            }
        }
        for (0..total) |i| {
            var out: Attacks = undefined;
            out.count = 0;
            var lists: Workspace = undefined;
            var one = stage;
            one.workspace = &lists;
            one.opening = i == 0;
            one.more = i + 1 < total;
            const index = from + @as(i64, @intCast(i));
            if (recorded != null) run.?.take.?.turn(&one.s, index, 0);
            one.play(index, &out);
            if (recorded != null) out.count = performance.apply(&old, one.s, 0, out.items[0..out.count]).len;
            const start = was.tick(index);
            const w = stage.width(index);
            for (out.items[0..out.count]) |*a| {
                a.tick -= start;
                a.end -= start;
            }
            if (kit) {
                drumStep(p.editKit(l), out.slice(), @intCast(i));
            } else {
                const written_cell = cell(out.slice(), w, before.polyphony(l), before.cells[l][i].locked);
                p.cells[l][i] = written_cell;
                // The stored notes already reflect the take's voice limit.
                // Leave them on Auto if the old limit would clip a wider chord.
                if (recorded != null and p.tracks[l].role == .chords and s.voices != 0 and written_cell.count > s.voices) s.voices = 0;
            }
        }
        old.lanes[l] = mute;
        if (only == null) p.lanes[l].length = 0;
        p.lanes[l].rotate = 0;
        p.nuance[l] = before.nuance[l].timing();
        p.motion[l] = .{};
    }
}
fn cell(notes: []const Attack, w: i64, voices: u8, locked: bool) Pattern.Cell {
    var c = Pattern.Cell{ .manual = true, .locked = locked };
    if (notes.len == 0) return c;
    // The voices of the first hit, the low ones first, then any others.
    for (notes) |a| {
        const known = for (0..c.count) |i| {
            if (c.pitch(i) == a.note.pitch) break true;
        } else false;
        if (!known and c.count < voices) c.add(a.note.pitch, @max(1, a.note.velocity));
    }
    const first = notes[0];
    var hits: u8 = 0;
    var last = first;
    for (notes) |a| if (a.note.pitch == first.note.pitch) {
        hits += 1;
        last = a;
    };
    hits = std.math.clamp(hits, 1, 4);
    c.repeats = @intCast(hits - 1);
    const len = last.end - last.tick;
    const held = @divTrunc(last.tick + len + @divTrunc(w, 2), w);
    c.gate = if (held > Pattern.max_hold) Pattern.tie else if (held > 1) @intCast(99 + held) else @intCast(std.math.clamp(@divTrunc(len * 100 * hits, w), 1, 100));
    return c;
}
fn drumStep(k: *Kit, notes: []const Attack, pos: u8) void {
    for (0..Kit.count) |voice| {
        // A muted instrument keeps its own line for when it comes back.
        if (!k.audible(voice)) continue;
        var step = Kit.Step{ .set = true };
        var hits: u8 = 0;
        for (notes) |a| {
            if (k.nearest(a.note.pitch) != voice) continue;
            hits += 1;
            step.on = true;
            step.velocity = if (hits == 1) a.note.velocity else @max(step.velocity, a.note.velocity);
        }
        step.repeats = @intCast(std.math.clamp(hits, 1, 4) - 1);
        k.steps[voice][pos] = step;
    }
}

fn tryRandom(p: *Pattern, salt: u16) void {
    for (&p.nuance, 0..) |*n, l| for (0..Nuance.count) |i| {
        const tool: Nuance.Tool = @fromBackingInt(@intCast(i));
        const r = music.random(salt, @intCast(l * 16 + i));
        const lo: i32 = Nuance.min(tool);
        n.amount[i] = if (r & 1 == 0) 0 else @intCast(lo + @as(i32, @intCast((r >> 4) % @as(u32, @intCast(Nuance.max(tool) - lo + 1)))));
        n.mode[i] = @intCast((r >> 16) % Nuance.modes(tool));
    };
}

test "a note that leaves its step is heard once, in order and inside the step it lands in" {
    const expect = std.testing.expect;
    const Flavor = @import("flavor.zig");
    for (0..60) |salt| {
        var p = Pattern{};
        var s = Flavor.apply(&p, .{}, @fromBackingInt(@intCast(1 + salt % 5)), @intCast(salt * 77));
        s.swing = @intCast(salt % 51);
        tryRandom(&p, @intCast(salt));
        for (0..4) |l| {
            var lists: [depths]Attacks = undefined;
            const stage = Stage{ .p = &p, .s = s, .lane = l, .base = 0, .lists = &lists, .workspace = &test_workspace };
            var heard: std.AutoArrayHashMapUnmanaged([2]i64, void) = .empty;
            defer heard.deinit(std.testing.allocator);
            for (0..130) |i| {
                var out: Attacks = .{};
                const index: i64 = @intCast(i);
                stage.play(index, &out);
                var last: i64 = s.tick(index);
                for (out.slice()) |a| {
                    try expect(a.tick >= last and a.tick < s.tick(index + 1) and a.end > a.tick and a.note.velocity > 0);
                    last = a.tick;
                    if (a.tick < s.tick(64) or a.tick >= s.tick(128)) continue;
                    const twice_heard = try heard.getOrPut(std.testing.allocator, .{ a.tick, a.note.pitch });
                    try expect(!twice_heard.found_existing);
                }
            }
            // Ask each step for its own notes, wherever they go.
            var met: usize = 0;
            for (0..130) |i| {
                var out: Attacks = .{};
                const index: i64 = @intCast(i);
                stage.content(index, s, false, &out);
                for (out.slice()) |a| {
                    const tick = a.tick + s.tick(index);
                    if (tick < s.tick(64) or tick >= s.tick(128)) continue;
                    if (!heard.swapRemove(.{ tick, a.note.pitch })) met += 1;
                }
            }
            try std.testing.expectEqual(0, heard.count());
            // Very few of them meet on one key.
            try expect(met < 16);
        }
    }
}

test "each pad does what its name says" {
    const expect = std.testing.expect;
    const equal = std.testing.expectEqual;
    // A scale in whole steps, so every position has its own pitch.
    var p = Pattern{};
    const s = Settings{ .swing = 0, .length = 2, .root = 0, .scale = 0 };
    for (0..16) |i| {
        p.cells[0][i] = .{ .manual = true, .gate = 50 };
        p.cells[0][i].add(@intCast(40 + i), 80);
    }
    var deck = Deck{};
    const at = struct {
        fn at(pattern: *const Pattern, settings: Settings, d: *const Deck, pads: []const Deck.Pad, lane: usize, index: i64, out: *Attacks) void {
            var run = Deck.Running{ .amounts = &d.amounts };
            for (pads) |pad| run.held[@backingInt(pad)] = .{ .on = true, .lanes = Deck.everyone, .start = 4 };
            out.count = 0;
            (Stage{ .p = pattern, .s = settings, .lane = lane, .base = 0, .run = &run, .workspace = &test_workspace }).play(index, out);
        }
    }.at;
    var out: Attacks = .{};
    // Eight steps from step 4 on, for pads that only choose a step.
    const Case = struct { Deck.Pad, u7, [6]u7 };
    for ([_]Case{
        .{ .hold, 40, .{ 44, 45, 46, 47, 44, 45 } },
        .{ .hold, 0, .{ 44, 45, 44, 45, 44, 45 } },
        .{ .roll, 40, .{ 44, 44, 44, 44, 44, 44 } },
        .{ .roll, 0, .{ 44, 45, 44, 45, 44, 45 } },
        .{ .reverse, 0, .{ 44, 43, 42, 41, 40, 55 } },
        .{ .double, 0, .{ 44, 46, 48, 50, 52, 54 } },
        .{ .up, 0, .{ 56, 57, 58, 59, 60, 61 } },
        .{ .down, 99, .{ 20, 21, 22, 23, 24, 25 } },
    }) |case| {
        deck.amounts[@backingInt(case[0])] = case[1];
        for (case[2], 4..) |want, i| {
            at(&p, s, &deck, &.{case[0]}, 0, @intCast(i), &out);
            try equal(want, out.items[0].note.pitch);
            try equal(s.tick(@intCast(i)), out.items[0].tick);
            try equal(@as(usize, if (case[0] == .double) 2 else 1), out.count);
        }
    }
    // Half time holds each step for two and starts every other one.
    for ([_]usize{ 1, 0, 1, 0 }, 4..) |n, i| {
        at(&p, s, &deck, &.{.half}, 0, @intCast(i), &out);
        try equal(n, out.count);
        if (n == 1) try equal(44 + (i - 4) / 2, out.items[0].note.pitch);
        if (n == 1) try equal(240, out.items[0].end - out.items[0].tick);
    }
    deck.amounts[@backingInt(Deck.Pad.roll)] = 99;
    at(&p, s, &deck, &.{.roll}, 0, 6, &out);
    try equal(4, out.count);
    try equal(6 * 240 + 180, out.items[3].tick);
    // A lane that rests at the press repeats what it played just before.
    p.cells[0][4] = .{ .manual = true };
    at(&p, s, &deck, &.{.roll}, 0, 4, &out);
    try equal(43, out.items[0].note.pitch);
    deck.amounts[@backingInt(Deck.Pad.gate)] = 100;
    at(&p, s, &deck, &.{.gate}, 0, 5, &out);
    try equal(120 * 5, out.items[0].end - out.items[0].tick);
    deck.amounts[@backingInt(Deck.Pad.push)] = 100;
    at(&p, s, &deck, &.{.push}, 0, 5, &out);
    try equal(5 * 240 + 108, out.items[0].tick);
    deck.amounts[@backingInt(Deck.Pad.thin)] = 100;
    at(&p, s, &deck, &.{.thin}, 0, 5, &out);
    try equal(0, out.count);
    // Drop leaves the melody alone, unless it was pressed for that lane.
    at(&p, s, &deck, &.{.drop}, 0, 5, &out);
    try equal(1, out.count);
    var run = Deck.Running{};
    run.held[@backingInt(Deck.Pad.drop)] = .{ .on = true, .lanes = 1, .start = 4 };
    try expect(silent(&p, &run, 0, 5) and !silent(&p, &run, 1, 5) and !silent(&p, &run, 0, 3));
    run.held[@backingInt(Deck.Pad.drop)].lanes = Deck.everyone;
    try expect(!silent(&p, &run, 0, 5) and silent(&p, &run, 1, 5) and silent(&p, &run, 3, 5));
    // A step that waits for a fill, and one that only might play.
    p.cells[0][5].fill = true;
    p.cells[0][6].chance = 0;
    for (5..7) |i| {
        at(&p, s, &deck, &.{.up}, 0, @intCast(i), &out);
        try equal(0, out.count);
        at(&p, s, &deck, &.{.fill}, 0, @intCast(i), &out);
        try equal(1, out.count);
    }
    at(&p, s, &deck, &.{.hats}, Pattern.kit_lane, 5, &out);
    var hits: usize = 0;
    for (out.slice()) |a| hits += @intFromBool(a.note.pitch == 42);
    try equal(2, hits);
}

test "each nuance tool changes only what it should" {
    const expect = std.testing.expect;
    const equal = std.testing.expectEqual;
    var p = Pattern{};
    const s = Settings{ .swing = 0, .length = 2, .root = 0, .scale = 0 };
    for (0..16) |i| {
        for (0..4) |l| p.cells[l][i] = .{ .manual = true };
        if (i % 4 != 0) continue;
        p.cells[0][i].add(@intCast(60 + i), 100);
        for ([_]u7{ 48, 52, 55 }) |pitch| p.cells[2][i].add(pitch, 90);
        p.cells[3][i].add(38, 100);
    }
    const run = struct {
        fn run(pattern: *const Pattern, settings: Settings, lane: usize, index: i64, out: *Attacks) void {
            out.count = 0;
            (Stage{ .p = pattern, .s = settings, .lane = lane, .base = 0, .workspace = &test_workspace }).play(index, out);
        }
    }.run;
    const set = struct {
        fn set(pattern: *Pattern, tool: Nuance.Tool, value: i8, mode: u3) void {
            for (&pattern.nuance) |*n| {
                n.* = .{};
                n.amount[@backingInt(tool)] = value;
                n.mode[@backingInt(tool)] = mode;
            }
        }
    }.set;
    var out: Attacks = .{};
    // Early notes belong to the step before.
    set(&p, .nudge, -20, 0);
    run(&p, s, 0, 4, &out);
    try equal(0, out.count);
    run(&p, s, 0, 3, &out);
    try equal(4 * 240 - 48, out.items[0].tick);
    set(&p, .strum, 100, 1);
    run(&p, s, 2, 4, &out);
    try equal(3, out.count);
    for (out.slice(), [_]u7{ 55, 52, 48 }, 0..) |a, pitch, i| {
        try equal(pitch, a.note.pitch);
        try equal(4 * 240 + 50 * @as(i64, @intCast(i)), a.tick);
        try equal(i > 0, a.independent);
    }
    // A flam and a grace note lead into their hit.
    for ([_]usize{ 0, 3 }) |lane| {
        run(&p, s, lane, 3, &out);
        try equal(1, out.count);
        try expect(out.items[0].grace and out.items[0].note.velocity <= 60 and out.items[0].tick == 4 * 240 - 58);
    }
    set(&p, .chop, 100, 2);
    run(&p, s, 0, 4, &out);
    try equal(4, out.count);
    for (out.slice()[1..], out.slice()[0..3]) |b, a| try expect(a.end < b.tick and b.note.velocity < a.note.velocity);
    // Connect walks the scale from C to E.
    set(&p, .connect, 100, 0);
    p.cells[0][4].put(0, 67, 100);
    var line: [3]u7 = undefined;
    for (&line, 1..) |*pitch, i| {
        run(&p, s, 0, @intCast(i), &out);
        pitch.* = out.items[0].note.pitch;
        try expect(music.sets[0].contains(pitch.* % 12));
    }
    try expect(line[0] > 60 and line[0] <= line[1] and line[1] <= line[2] and line[2] < 67);
    set(&p, .ghost, 100, 0);
    var ghosts: usize = 0;
    for (0..16) |i| {
        run(&p, s, 3, @intCast(i), &out);
        if (i % 4 == 0) continue;
        ghosts += out.count;
        for (out.slice()) |a| try expect(a.note.velocity >= 12 and a.note.velocity <= 35);
    }
    try expect(ghosts > 3);
    for ([_][4]u7{ .{ 67, 60, 68, 72 }, .{ 60, 60, 68, 72 } }, 0..) |want, mode| {
        set(&p, .slice, 1, @intCast(mode));
        for (want, 0..) |pitch, beat| {
            run(&p, s, 0, @intCast(beat * 4), &out);
            try equal(pitch, out.items[0].note.pitch);
        }
    }
    // Drift changes a few notes a loop, and holding it repeats one loop.
    set(&p, .drift, 100, 0);
    for (0..16) |i| p.cells[0][i] = .{ .manual = true, .pitches = 64, .velocities = 100, .count = 1 };
    var changed: usize = 0;
    var loops: [2][16]u64 = @splat(@splat(0));
    for (0..64 * 16) |i| {
        run(&p, s, 0, @intCast(i), &out);
        if (out.count != 1 or out.items[0].note.pitch != 64) changed += 1;
    }
    try expect(changed > 64 * 2 and changed < 64 * 8);
    p.nuance[0].edit(.{ .hold = 7 });
    for (0..16) |i| for (0..2) |n| {
        run(&p, s, 0, @intCast((n * 5 + 1) * 16 + i), &out);
        for (out.slice()) |a| loops[n][i] = loops[n][i] * 131 + @as(u64, a.note.pitch) * 256 + a.note.velocity;
    };
    try equal(loops[0], loops[1]);
    // Off plays the lane as it was written.
    p.nuance[0].edit(.compare);
    run(&p, s, 0, 4, &out);
    try equal(1, out.count);
}
