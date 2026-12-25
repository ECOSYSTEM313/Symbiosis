//! Proteins to begin with. Each of them is only a text, so all of them can be opened,
//! changed and kept under another name.
const std = @import("std");
const blocks = @import("blocks.zig");
const Program = @import("code.zig");
const Trial = @import("trial.zig");

pub const Entry = struct { what: []const u8, text: []const u8 };
/// The first of each sort is the plain one, for whoever begins anew.
pub const all = [_]Entry{
    .{ .what = "Two waves that beat", .text =
    \\protein osc Tide Pool
    \\knob shape 0 to 1 at 0.4
    \\knob width 0.05 to 0.95 at 0.5
    \\knob detune 0 to 30 at 7
    \\
    \\# Two waves, a few cents apart
    \\note = pitch + fm
    \\one = mix(saw(note), pulse(note, width), shape)
    \\two = mix(saw(note + detune / 1200), pulse(note + detune / 1200, width), shape)
    \\out = (one + two) * 0.4
    },
    .{ .what = "A sine that bends another", .text =
    \\protein osc Glass Reed
    \\knob ratio 1 to 8 at 2 whole
    \\knob bite 0 to 2 at 0.6
    \\knob fall 20 to 4000 at 700 log
    \\knob edge 0 to 0.3 at 0.08
    \\
    \\note = pitch + fm
    \\# How bright it is falls with every note
    \\bright = decay(gate, fall) * bite + mod * 0.5
    \\# A little of itself comes back, one frame late
    \\reed = sine(note + octaves(ratio), prev(reed) * edge)
    \\out = sine(note, reed * bright * 0.5) * 0.6
    },
    .{ .what = "Seven saws, wide", .text =
    \\protein osc Starlings
    \\knob spread 0 to 80 at 24
    \\knob air 0 to 1 at 0.15
    \\knob floor_hz 20 to 600 at 90 log
    \\
    \\flock = swarm(pitch + fm, spread)
    \\wind = band(noise(), hz(pitch) * 4, 0.6) * air
    \\out = high1(flock + wind, floor_hz) * 0.8
    },
    .{ .what = "A lowpass to begin with", .text =
    \\protein filter Riverbed
    \\knob cut 30 to 16000 at 900 log
    \\knob res 0 to 1 at 0.3
    \\knob drive 0 to 24 at 3
    \\knob key 0 to 1 at 0.4
    \\
    \\# The jack and the note both move the cutoff, in octaves
    \\place = cut * db((cutoff * 4 + pitch * key + mod) * 6.0206)
    \\hot = tanh(in * db(drive)) / max(1, db(drive * 0.6))
    \\out = ladder(hot, place, res)
    },
    .{ .what = "Speaks from a to i", .text =
    \\protein filter Howler
    \\knob vowel 0 to 3 at 0
    \\knob sharp 0.5 to 0.99 at 0.92
    \\
    \\say = clip(vowel + cutoff * 3 + mod, 0, 3)
    \\from = floor(say)
    \\t = say - from
    \\# The first two formants of a, e, i and o
    \\first = mix(pick(from, 730, 530, 270, 570), pick(from, 530, 270, 570, 570), t)
    \\second = mix(pick(from, 1090, 1840, 2290, 840), pick(from, 1840, 2290, 840, 840), t)
    \\out = band(in, first, sharp) * 1.6 + band(in, second, sharp) + in * 0.03
    },
    .{ .what = "An echo that gets darker", .text =
    \\protein effect Canyon Wren
    \\knob time 20 to 1500 at 380 log
    \\knob back 0 to 0.95 at 0.5
    \\knob dark 300 to 12000 at 2800 log
    \\knob wet 0 to 1 at 0.35
    \\
    \\# What comes back goes around through a filter
    \\sum = in + prev(tail) * back
    \\late = delay(sum, slew(time, 80))
    \\tail = tanh(low1(high1(late, 80), dark))
    \\out = mix(in, tail, wet)
    },
    .{ .what = "Slow, wide waves", .text =
    \\protein effect Kelp
    \\knob speed 0.05 to 6 at 0.5 log
    \\knob depth 0 to 8 at 3
    \\knob wet 0 to 1 at 0.5
    \\
    \\# The two sides move against each other
    \\sway = stereo(lfo(speed), lfo(speed, 0.25))
    \\late = delay(in, 12 + sway * depth)
    \\more = delay(in, 19 - sway * depth)
    \\out = mix(in, (late + more) * 0.6, wet)
    },
    .{ .what = "A small room", .text =
    \\protein effect Tide Cave
    \\knob size 0 to 0.97 at 0.8
    \\knob dark 500 to 12000 at 4500 log
    \\knob wet 0 to 1 at 0.3
    \\
    \\soft = low1(in, 9000)
    \\smear = diffuse(diffuse(diffuse(soft, 4.7), 7.3), 11.9)
    \\# Each side has walls of its own
    \\a = comb(smear, stereo(29.7, 31.1), size)
    \\b = comb(smear, stereo(37.1, 35.3), size)
    \\c = comb(smear, stereo(41.1, 43.7), size)
    \\room = low1((a + b + c) * 0.12, dark)
    \\out = mix(in, diffuse(high1(room, 60), 5.3), wet)
    },
    .{ .what = "Breaks a sound", .text =
    \\protein effect Barnacle
    \\knob drive 0 to 36 at 12
    \\knob bits 2 to 16 at 9
    \\knob rate 500 to 40000 at 14000 log
    \\knob wet 0 to 1 at 1
    \\
    \\hot = fold(in * db(drive))
    \\rough = thin(crush(hot, bits), rate)
    \\out = mix(in, high1(rough, 20) * 0.6, wet)
    },
    .{ .what = "A wave, a chance or both", .text =
    \\protein control Moth
    \\knob speed 0.05 to 20 at 1 log
    \\knob chance 0 to 1 at 0
    \\knob smooth 1 to 800 at 60 log
    \\knob depth 0 to 1 at 0.5
    \\
    \\# Each time around, another number
    \\turn = ramp(speed, gate)
    \\jump = random(turn < 0.5)
    \\out = slew(mix(lfo(speed), jump, chance), smooth) * depth
    },
    .{ .what = "Four steps in time", .text =
    \\protein control Four Stones
    \\knob one -1 to 1 at 0
    \\knob two -1 to 1 at 0.5
    \\knob three -1 to 1 at -0.25
    \\knob four -1 to 1 at 1
    \\knob beats 0.25 to 4 at 1
    \\knob glide 1 to 400 at 5 log
    \\
    \\place = floor(beat(beats) * 4)
    \\out = slew(pick(place, one, two, three, four), glide)
    },
    .{ .what = "Follows how loud it is", .text =
    \\protein control Bloodhound
    \\knob gain 0 to 24 at 6
    \\knob fall 10 to 2000 at 180 log
    \\
    \\out = min(1, follow(in * db(gain), fall))
    },
};
/// The plain one of each sort.
pub fn first(sort: blocks.Sort) *const Entry {
    return for (&all) |*x| {
        if (Program.head(x.text).?[0] == sort) break x;
    } else unreachable;
}
/// Only what has to be there, for whoever wants an empty sheet.
pub fn empty(sort: blocks.Sort) []const u8 {
    return switch (sort) {
        .osc => "protein osc New oscillator\n\nout = sine(pitch + fm) * 0.5\n",
        .filter => "protein filter New filter\nknob cut 30 to 16000 at 1000 log\n\nout = low(in, cut)\n",
        .effect => "protein effect New effect\n\nout = in\n",
        .control => "protein control New modulator\n\nout = lfo(1)\n",
    };
}
pub fn nameOf(text: []const u8) []const u8 {
    const h = Program.head(text) orelse return "Protein";
    return if (h[1].len > 0) h[1] else "Protein";
}
test "everything to begin with works, whatever its knobs say" {
    for (std.enums.values(blocks.Sort)) |sort| {
        _ = first(sort);
        try healthy(empty(sort));
    }
    for (&all) |*x| {
        try std.testing.expect(x.what.len > 0 and x.what.len <= 26);
        try healthy(x.text);
    }
}
fn healthy(text: []const u8) !void {
    var f = Program.Fault{};
    errdefer std.debug.print("{s}: {d}: {s}\n", .{ nameOf(text), f.line, f.text() });
    var p = try Program.compile(std.testing.allocator, text, &f);
    p.deinit();
    for ([_]f32{ 44100, 96000 }) |rate| {
        const t = try Trial.hold(std.testing.allocator, text, rate, null);
        errdefer std.debug.print("{t} peak {d} middle {d} most {d} at {?d} {s}\n", .{ t.finding, t.peak, t.middle, t.most, t.box, t.knobs.text() });
        try std.testing.expectEqual(Trial.Finding.fine, t.finding);
        try std.testing.expect(t.peak > 0.05);
    }
}
