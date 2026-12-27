//! Devices that take keys apart in time: the arpeggiator and the Euclidean gate.
const std = @import("std");
const flow = @import("flow.zig");
const Flow = flow.Flow;
const Key = flow.Key;
const Clock = flow.Clock;
const choice = flow.choice;
const knob = flow.knob;

/// Keys that are down in one lane, or were before a hold.
const Chord = struct {
    const Held = struct { key: Key, velocity: u7, down: bool };
    list: [16]Held = undefined,
    count: usize = 0,
    /// How many steps the chord has played.
    index: usize = 0,

    fn busy(c: *const Chord) bool {
        for (c.list[0..c.count]) |h| if (h.down) return true;
        return false;
    }
    fn remove(c: *Chord, i: usize) void {
        c.count -= 1;
        std.mem.copyForwards(Held, c.list[i..c.count], c.list[i + 1 .. c.count + 1]);
    }
    /// True if a new chord begins.
    fn on(c: *Chord, key: Key, velocity: u7) bool {
        const fresh = !c.busy();
        if (fresh) c.count = 0;
        for (c.list[0..c.count], 0..) |h, i| if (h.key.pitch == key.pitch) {
            c.remove(i);
            break;
        };
        if (c.count == c.list.len) c.remove(0);
        c.list[c.count] = .{ .key = key, .velocity = velocity, .down = true };
        c.count += 1;
        return fresh;
    }
    fn off(c: *Chord, pitch: u7, stay: bool) void {
        for (c.list[0..c.count], 0..) |*h, i| if (h.key.pitch == pitch) {
            if (stay) h.down = false else c.remove(i);
            return;
        };
    }
    /// The hold was switched off.
    fn release(c: *Chord) void {
        var i = c.count;
        while (i > 0) {
            i -= 1;
            if (!c.list[i].down) c.remove(i);
        }
    }
    /// From the lowest key up.
    fn sorted(c: *const Chord, out: *[16]Held) []const Held {
        @memcpy(out[0..c.count], c.list[0..c.count]);
        std.mem.sort(Held, out[0..c.count], {}, struct {
            fn f(_: void, a: Held, b: Held) bool {
                return a.key.pitch < b.key.pitch;
            }
        }.f);
        return out[0..c.count];
    }
};
/// What both devices do with the notes that come in.
fn Keys(comptime T: type) type {
    return struct {
        fn note(d: *T, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
            if (key.drum) return if (on) f.press(key, velocity) else f.lift(key);
            const c = &d.chords[key.lane];
            if (!on) return c.off(key.pitch, v.get("HOLD") == 1);
            const alone = for (&d.chords) |*other| {
                if (other.busy()) break false;
            } else true;
            const fresh = c.on(key, velocity);
            if (fresh or T.restarts(v)) c.index = 0;
            // The song has a grid of its own.
            if (alone and !clock.playing) d.steps.restart();
        }
        fn clear(d: *T) void {
            d.chords = @splat(.{});
        }
    };
}
fn hold(chords: *[flow.lanes]Chord, on: bool) void {
    if (!on) for (chords) |*c| c.release();
}

pub const Arpeggiator = struct {
    pub const name = "Mountain Goat";
    pub const what = "Arpeggiator";
    pub const words = "arpeggio up down";
    pub const params = [_]flow.Param{
        choice("STYLE", &.{ "Up", "Down", "Up+Down", "Down+Up", "Converge", "Diverge", "As played", "Random", "Chord" }, 0),
        choice("RATE", &flow.values, 10),
        knob("GATE", 1, 200, 70),
        knob("OCTAVES", 1, 4, 2),
        knob("SWING", 0, 75, 0),
        choice("HOLD", &.{ "Off", "On" }, 0),
        choice("RESTART", &.{ "Chord", "Key", "Bar" }, 0),
        knob("CHANCE", 0, 100, 100),
    };
    chords: [flow.lanes]Chord = @splat(.{}),
    steps: flow.Steps = .{},
    random: flow.Random = .{},

    fn restarts(v: anytype) bool {
        return v.get("RESTART") == 1;
    }
    pub const note = Keys(Arpeggiator).note;
    pub const clear = Keys(Arpeggiator).clear;
    /// Which of `n` notes, from the lowest, comes at this step.
    pub fn pick(style: i32, n: usize, step: usize, random: *flow.Random) usize {
        const back = 2 * n - 2;
        return switch (style) {
            1 => n - 1 - step % n,
            2 => if (n == 1) 0 else if (step % back < n) step % back else back - step % back,
            3 => if (n == 1) 0 else if (step % back < n) n - 1 - step % back else step % back + 1 - n,
            4 => inward(n, step % n),
            5 => inward(n, n - 1 - step % n),
            7 => random.below(@intCast(n)),
            else => step % n,
        };
    }
    fn inward(n: usize, i: usize) usize {
        return if (i % 2 == 0) i / 2 else n - 1 - i / 2;
    }
    pub fn tick(d: *Arpeggiator, f: *Flow, v: anytype, clock: *const Clock) void {
        hold(&d.chords, v.get("HOLD") == 1);
        const length = flow.ticks[@intCast(v.get("RATE"))];
        const k = d.steps.next(clock, f.frame, length, v.part("SWING")) orelse return;
        const style = v.get("STYLE");
        const octaves: usize = @intCast(v.get("OCTAVES"));
        const frames = length / clock.step * v.part("GATE");
        for (&d.chords) |*c| {
            if (c.count == 0) continue;
            if (v.get("RESTART") == 2) c.index = @intCast(@mod(k, @max(1, @as(i64, @intFromFloat(@round(3840 / length))))));
            defer c.index +%= 1;
            if (!d.random.yes(v.get("CHANCE"))) continue;
            var room: [16]Chord.Held = undefined;
            const all = if (style == 6) c.list[0..c.count] else c.sorted(&room);
            if (style == 8) {
                for (all) |h| up(f, h, c.index % octaves, frames);
                continue;
            }
            const i = pick(style, all.len * octaves, c.index, &d.random);
            up(f, all[i % all.len], i / all.len, frames);
        }
    }
    fn up(f: *Flow, h: Chord.Held, octave: usize, frames: f64) void {
        const pitch = flow.shift(h.key.pitch, @intCast(12 * octave)) orelse return;
        f.source = h.key.pitch;
        f.play(0, frames, .{ .lane = h.key.lane, .pitch = pitch }, h.velocity);
    }
};

/// Repeats the keys that are down on beats that lie as evenly as they can.
pub const Euclid = struct {
    pub const name = "Fairy Ring";
    pub const what = "Euclidean beat";
    pub const words = "euclid rhythm steps";
    pub const params = [_]flow.Param{
        knob("PULSES", 0, 32, 5),
        knob("STEPS", 1, 32, 16),
        knob("ROTATE", 0, 31, 0),
        choice("RATE", &flow.values, 10),
        knob("GATE", 1, 200, 60),
        knob("ACCENT", 0, 100, 40),
        knob("SWING", 0, 75, 0),
        choice("HOLD", &.{ "Off", "On" }, 0),
    };
    chords: [flow.lanes]Chord = @splat(.{}),
    steps: flow.Steps = .{},

    fn restarts(_: anytype) bool {
        return false;
    }
    pub const note = Keys(Euclid).note;
    pub const clear = Keys(Euclid).clear;
    pub fn hit(step: i64, pulses: i32, steps: i32, rotate: i32) bool {
        const n = @min(pulses, steps);
        return @mod(@mod(step + rotate, steps) * n, steps) < n;
    }
    pub fn tick(d: *Euclid, f: *Flow, v: anytype, clock: *const Clock) void {
        hold(&d.chords, v.get("HOLD") == 1);
        const length = flow.ticks[@intCast(v.get("RATE"))];
        const k = d.steps.next(clock, f.frame, length, v.part("SWING")) orelse return;
        if (!hit(k, v.get("PULSES"), v.get("STEPS"), v.get("ROTATE"))) return;
        // The first step of each round is the loud one.
        const loud = @mod(k, v.get("STEPS")) == 0;
        for (&d.chords) |*c| for (c.list[0..c.count]) |h| {
            const strength = @as(f64, @floatFromInt(h.velocity)) * if (loud) 1 else 1 - 0.7 * v.part("ACCENT");
            f.source = h.key.pitch;
            f.play(0, length / clock.step * v.part("GATE"), h.key, @intFromFloat(@max(1, strength)));
        };
    }
};
