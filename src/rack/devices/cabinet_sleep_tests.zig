//! Check the oscillator buffers themselves. A silent master would not tell
//! us whether the oscillators upstream of a closed VCA actually rested.
const std = @import("std");
const Module = @import("../module.zig");
const Patch = @import("../patch.zig");
const sig = @import("../signal.zig");
const equal = std.testing.expectEqual;

fn play(p: *Patch) !void {
    const plan = try p.compile();
    defer plan.destroy();
    var audio: [sig.block]sig.Pair = @splat(sig.both(0));
    plan.run(&.{ .rate = 48000, .tempo = 120, .position = 0, .increment = 0, .jump = false, .playing = false, .frames = audio.len }, &audio);
}

fn sounding(m: *const Module) u8 {
    const audio = &m.out[0].audio;
    var voices: u8 = 0;
    for (audio.data[0..audio.voices], 0..) |*frames, i| {
        for (frames.*) |x| if (x[0] != 0) {
            voices |= @as(u8, 1) << @intCast(i);
            break;
        };
    }
    return voices;
}

test "cabinet Headwaters propagates each contour through Spillway and follows the B normal" {
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    const voices = try p.add(.voices);
    const a = try p.add(.vesta1_vco);
    const b = try p.add(.vesta1_vco);
    const mix = try p.add(.spillway);
    const amp = try p.add(.headwaters);
    const out = try p.add(.out);
    amp.set(1, 50);
    try p.connect(voices, 0, a, 0);
    try p.connect(voices, 0, b, 0);
    try p.connect(a, 0, mix, 0);
    try p.connect(mix, 0, amp, 0);
    try p.connect(amp, 0, out, 0);
    try p.connect(voices, 1, amp, 2); // Gate is low on every card.
    // With no Exp cable the second VCA passes A at unity control.
    try play(&p);
    try equal(0xff, sounding(a));
    try equal(0xff, sounding(amp));
    // Spread is positive on every second card.
    try p.connect(voices, 5, amp, 3);
    try play(&p);
    try equal(0xaa, sounding(a));
    try equal(0xaa, sounding(amp));
    try p.connect(b, 0, amp, 1);
    try play(&p);
    try equal(0, sounding(a));
    try equal(0xaa, sounding(b));
    try equal(0xaa, sounding(amp));
    // Muting the B cable must restore the internal connection.
    p.cables.items[p.cables.items.len - 1].muted = true;
    try play(&p);
    try equal(0xaa, sounding(a));
    try equal(0xaa, sounding(amp));
}

test "cabinet Headwaters keeps independent Linear and Curve taps alive past a closed master" {
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    const voices = try p.add(.voices);
    const a = try p.add(.vesta1_vco);
    const b = try p.add(.vesta1_vco);
    const amp = try p.add(.headwaters);
    const master = try p.add(.headwaters);
    const out = try p.add(.out);
    amp.set(1, 50);
    try p.connect(voices, 0, a, 0);
    try p.connect(voices, 0, b, 0);
    try p.connect(a, 0, amp, 0);
    try p.connect(b, 0, amp, 1);
    try p.connect(amp, 0, master, 0);
    try p.connect(voices, 1, master, 2);
    try p.connect(voices, 1, master, 3);
    try p.connect(master, 0, out, 0);
    try play(&p);
    try equal(0, sounding(a));
    try equal(0, sounding(b));
    try p.connect(amp, 1, out, 0);
    try play(&p);
    try equal(0xff, sounding(a));
    try equal(0, sounding(b));
    try p.connect(amp, 2, out, 0);
    try play(&p);
    try equal(0xff, sounding(a));
    try equal(0xff, sounding(b));
}

test "cabinet Headwaters keeps sources awake for feedback, delayed signals and pending CV" {
    for (std.enums.values(enum { feedback, audio, control, pending })) |path| {
        var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
        defer p.deinit();
        const voices = try p.add(.voices);
        const a = try p.add(.vesta1_vco);
        const amp = try p.add(.headwaters);
        try p.connect(voices, 0, a, 0);
        try p.connect(a, 0, amp, 0);
        try p.connect(voices, 1, amp, 2);
        try p.connect(amp, 1, try p.add(.out), 0);
        switch (path) {
            .feedback => try p.connect(amp, 1, amp, 1),
            .audio => try p.connect(try p.add(.limiter), 0, amp, 5),
            .control => try p.connect(try p.add(.limiter), 0, a, 2),
            .pending => {
                // The CV depends on the oscillator whose demand is being checked.
                const cv = try p.add(.trident);
                try p.connect(a, 0, cv, 0);
                try p.connect(cv, 0, amp, 2);
            },
        }
        try play(&p);
        errdefer std.debug.print("{t}\n", .{path});
        try equal(0xff, sounding(a));
    }
}

test "cabinet sleeper respects independent amp inputs and parallel audio taps" {
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    const voices = try p.add(.voices);
    const a = try p.add(.consus7_vco);
    const b = try p.add(.consus7_vco);
    const mixer = try p.add(.consus7_mixer);
    const amp = try p.add(.consus7_vca);
    const out = try p.add(.out);
    try p.connect(voices, 0, a, 0);
    try p.connect(voices, 0, b, 0);
    try p.connect(a, 0, mixer, 0);
    try p.connect(mixer, 0, amp, 0);
    try p.connect(b, 0, amp, 2);
    try p.connect(voices, 1, amp, 1); // Closed gate on every card.
    try p.connect(voices, 5, amp, 3); // Positive spread on alternate cards.
    try p.connect(amp, 0, out, 0);
    try play(&p);
    try equal(0, sounding(a));
    try equal(0xaa, sounding(b));
    try p.connect(a, 2, out, 0);
    try play(&p);
    try equal(0xff, sounding(a));
    try equal(0xaa, sounding(b));
}

test "cabinet sleeper keeps VCA bias, external trim and release tails audible" {
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    const voices = try p.add(.voices);
    const osc = try p.add(.pr_core);
    const amp = try p.add(.pr_amp);
    try p.connect(voices, 0, osc, 0);
    try p.connect(osc, 0, amp, 0);
    try p.connect(voices, 1, amp, 1);
    try p.connect(amp, 0, try p.add(.out), 0);
    try play(&p);
    try equal(0, sounding(osc));
    amp.set(2, 50);
    try play(&p);
    try equal(0xff, sounding(osc));
    amp.set(2, 0);
    try play(&p);
    try equal(0xff, sounding(osc));
    try p.connect(voices, 5, amp, 2);
    try play(&p);
    try equal(0xff, sounding(osc));
}

test "cabinet sleeper preserves Infra modulation across a closed noise amp" {
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    const voices = try p.add(.voices);
    const noise = try p.add(.consus7_random);
    const amp = try p.add(.consus7_vca);
    const out = try p.add(.out);
    try p.connect(noise, 0, amp, 0);
    try p.connect(voices, 1, amp, 1);
    try p.connect(amp, 0, out, 0);
    try p.connect(noise, 2, out, 0);
    try play(&p);
    try equal(0, sounding(noise));
    const before = noise.out[2].cv.data[0][0];
    try std.testing.expect(before != 0);
    try play(&p);
    try std.testing.expect(before != noise.out[2].cv.data[0][0]);
}
