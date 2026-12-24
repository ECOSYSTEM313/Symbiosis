//! Devices that change how long a key sounds, and repeat it.
const std = @import("std");
const flow = @import("flow.zig");
const Flow = flow.Flow;
const Key = flow.Key;
const Clock = flow.Clock;
const choice = flow.choice;
const knob = flow.knob;
const curved = flow.curved;

pub const NoteLength = struct {
    pub const name = "Hourglass";
    pub const what = "Note length";
    pub const words = "gate duration";
    pub const params = [_]flow.Param{ choice("SYNC", &flow.or_values, 11), curved("LENGTH MS", 5, 10000, 120), knob("GATE", 1, 200, 100) };
    pub fn note(_: *NoteLength, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
        if (on) f.play(0, v.frames(clock, "SYNC", "LENGTH MS") * v.part("GATE"), key, velocity);
    }
};

pub const NoteEcho = struct {
    pub const name = "Cuckoo Clock";
    pub const what = "Note echo";
    pub const words = "delay repeat";
    pub const params = [_]flow.Param{
        choice("SYNC", &flow.or_values, 6),
        curved("TIME MS", 5, 4000, 250),
        knob("REPEATS", 1, 16, 4),
        knob("FEEDBACK", 0, 100, 65),
        knob("PITCH", -24, 24, 0),
        choice("ORIGINAL", &.{ "Plays", "Silent" }, 0),
    };
    /// What the knobs said when a key went down. Its end repeats the same way.
    const Set = struct { on: bool = false, wait: f64 = 0, repeats: i32 = 0, pitch: i32 = 0, first: i32 = 0 };
    sets: [flow.lanes][128]Set = @splat(@splat(.{})),
    pub fn clear(d: *NoteEcho) void {
        d.sets = @splat(@splat(.{}));
    }
    pub fn note(d: *NoteEcho, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
        const s = &d.sets[key.lane][key.pitch];
        if (s.on) {
            var i = s.first;
            while (i <= s.repeats) : (i += 1) f.end(s.wait * fl(i), moved(key, i * s.pitch) orelse break);
            s.on = false;
        }
        if (!on) return;
        s.* = .{ .on = true, .wait = @max(1, v.frames(clock, "SYNC", "TIME MS")), .repeats = v.get("REPEATS"), .pitch = v.get("PITCH"), .first = v.get("ORIGINAL") };
        var strength = fl(velocity);
        for (0..@intCast(s.repeats + 1)) |k| {
            const i: i32 = @intCast(k);
            defer strength *= v.part("FEEDBACK");
            if (i < s.first) continue;
            // An echo too soft to hear still has to begin, for its end is on the way.
            f.start(s.wait * fl(i), moved(key, i * s.pitch) orelse break, @intFromFloat(@max(1, strength)));
        }
    }
    fn moved(key: Key, by: i32) ?Key {
        if (key.drum) return key;
        return .{ .lane = key.lane, .pitch = flow.shift(key.pitch, by) orelse return null };
    }
};

/// Turns one note into a quick roll.
pub const Ratchet = struct {
    pub const name = "Hailstorm";
    pub const what = "Ratchet";
    pub const words = "roll repeat";
    pub const params = [_]flow.Param{
        knob("HITS", 1, 12, 3),
        choice("SPAN", &flow.values, 7),
        knob("CHANCE", 0, 100, 40),
        knob("RAMP", -100, 100, -40),
        knob("GATE", 5, 100, 60),
    };
    /// The frame on which the last hit begins, and how long it lasts at least.
    const Roll = struct { last: u64 = 0, length: f64 = 0 };
    rolls: [flow.lanes][128]Roll = @splat(@splat(.{})),
    random: flow.Random = .{},
    pub fn note(d: *Ratchet, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
        const r = &d.rolls[key.lane][key.pitch];
        if (!on) return f.end(if (r.last + 1 > f.time()) fl(r.last - f.time()) + r.length else 0, key);
        r.* = .{};
        const hits = v.get("HITS");
        if (hits == 1 or !d.random.yes(v.get("CHANCE"))) return f.press(key, velocity);
        const gap = flow.ticks[@intCast(v.get("SPAN"))] / clock.step / fl(hits);
        const ramp = v.part("RAMP");
        for (0..@intCast(hits)) |i| {
            // The ramp takes away from the end that is meant to be soft.
            const way = fl(i) / fl(hits - 1);
            const strength = fl(velocity) * (1 - @abs(ramp) * if (ramp < 0) way else 1 - way);
            const level: u7 = @intFromFloat(@max(1, strength));
            const wait = gap * fl(i);
            if (i + 1 == hits) {
                // The last one lasts as long as the key does.
                r.* = .{ .last = f.time() + @as(u64, @intFromFloat(@round(wait))), .length = @max(1, gap * v.part("GATE")) };
                f.start(wait, key, level);
            } else f.play(wait, gap * v.part("GATE"), key, level);
        }
    }
};
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
