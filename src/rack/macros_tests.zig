//! Macros and what they lead.
const std = @import("std");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Module = @import("module.zig");
const Track = @import("track.zig");
const fake = @import("plugin/fake.zig");
const Plugin = Module.Plugin;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

const Rig = struct {
    engine: Engine,
    patch: Patch,
    track: *Module = undefined,
    macros: *Module = undefined,
    out: *Module = undefined,
    fn init(r: *Rig) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        r.engine.tempo.store(120, .monotonic);
        r.track = try r.patch.add(.track);
        r.macros = try r.patch.add(.macros);
        r.out = try r.patch.add(.out);
        try r.patch.connect(r.macros, 0, r.out, 0);
    }
    fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    fn lead(r: *Rig, k: u8, m: *const Module, index: u16, way: [3]f32) !void {
        try r.patch.lead(.{ .from = r.macros.id, .macro = k, .to = m.id, .index = index, .low = way[0], .high = way[1], .bend = way[2] });
    }
    fn go(r: *Rig, blocks: usize) void {
        r.engine.playing.store(true, .release);
        var buf: [sig.block]sig.Pair = undefined;
        for (0..blocks) |_| r.engine.render(&buf);
    }
};

test "one macro leads several settings, each on a way of its own, and the knobs stay where they were" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const amp = try r.patch.add(.amp);
    const filter = try r.patch.add(.filter);
    amp.set(0, 30);
    const cutoff = filter.get(2);
    try r.lead(0, amp, 0, .{ 0.8, 0.2, 0 });
    try r.lead(0, filter, 2, .{ 0, 1, 0 });
    try r.lead(1, amp, 1, .{ 0, 1, 1 });
    try r.lead(2, filter, 0, .{ 0, 1, 0 });
    try r.engine.publish(&r.patch);
    r.go(1);
    // Backwards, and at the low end of the others.
    try near(80, amp.heard(0), 0.001);
    try near(@as(f32, @floatFromInt(filter.about.params[2].min)), filter.heard(2), 0.01);
    r.macros.set(0, 500);
    r.macros.set(1, 125);
    r.macros.set(2, 1000);
    r.go(1);
    try near(50, amp.heard(0), 0.001);
    // The middle of a curved knob is the middle of its octaves.
    try near(@sqrt(20.0 * 20000), filter.heard(2), 0.1);
    // Bent, the most happens at the beginning.
    try near(100 * std.math.pow(f32, 0.125, 0.125), amp.heard(1), 0.01);
    try equal(filter.about.params[0].max, filter.nearest(0));
    try expect(amp.get(0) == 30 and filter.get(2) == cutoff);
    // Without its macro, a knob counts again.
    r.patch.unlead(amp.id, 0);
    try r.engine.publish(&r.patch);
    r.go(1);
    try equal(30, amp.heard(0));
    // And while the module is off, all of them do.
    r.macros.off.store(true, .monotonic);
    r.go(1);
    try expect(amp.led(1) == null and filter.led(2) == null);
    r.macros.off.store(false, .monotonic);
    r.go(1);
    try expect(filter.led(2) != null);
    // They go together with the module.
    r.patch.remove(r.macros.id);
    try equal(0, r.patch.reins.items.len);
    try r.engine.publish(&r.patch);
    r.go(1);
    try equal(null, filter.led(2));
}
test "a hand is stronger than a macro until the macro moves again" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const amp = try r.patch.add(.amp);
    try r.lead(0, amp, 0, .{ 0, 1, 0 });
    try r.engine.publish(&r.patch);
    r.macros.set(0, 300);
    r.go(2);
    try near(30, amp.heard(0), 0.001);
    amp.set(0, 77);
    amp.rides[0].hand.store(.holds, .release);
    r.macros.set(0, 310);
    r.go(1);
    try equal(77, amp.heard(0));
    amp.rides[0].hand.store(.was, .release);
    r.go(5);
    try equal(77, amp.heard(0));
    // Another plan is no reason to take it away either.
    try r.engine.publish(&r.patch);
    r.go(2);
    try equal(77, amp.heard(0));
    r.macros.set(0, 400);
    r.go(1);
    try near(40, amp.heard(0), 0.001);
}
test "a jack pushes a macro, and a clip moves it with everything that it leads" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const amp = try r.patch.add(.amp);
    const second = try r.patch.add(.macros);
    try r.patch.connect(second, 0, r.out, 0);
    // Through a second one.
    try r.lead(3, second, 5, .{ 0, 1, 0 });
    try r.patch.lead(.{ .from = second.id, .macro = 5, .to = amp.id, .index = 0 });
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .id = 1, .sequencer = false, .steps = 16 };
    const w = c.curves.place(.{ .id = r.macros.id, .index = 3 }, false).?;
    try expect(c.curves.put(w, &.{.{ .at = 0, .value = Track.Curves.full / 4, .wheel = w }}));
    r.track.state.track.queued.store(1, .release);
    r.track.state.track.exchange.publish(c);
    try r.engine.publish(&r.patch);
    r.go(3);
    try near(25, amp.heard(0), 0.05);
    try equal(0, r.macros.get(3));
    // The gate of a silent track, then something that is always there.
    const lfo = try r.patch.add(.lfo);
    try r.patch.connect(lfo, 0, r.macros, 4);
    r.macros.set(Module.Macros.count + 3, 50);
    try r.engine.publish(&r.patch);
    var low: f32 = 100;
    var high: f32 = 0;
    for (0..1500) |_| {
        r.go(1);
        low = @min(low, amp.heard(0));
        high = @max(high, amp.heard(0));
        try expect(amp.heard(0) >= 0 and amp.heard(0) <= 100);
    }
    try expect(high - low > 20);
}
test "a macro leads only what a clip could, and never a knob of its own module" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const channel = try r.patch.add(.channel);
    const amp = try r.patch.add(.amp);
    const rein = Patch.Rein{ .from = r.macros.id, .macro = 0, .to = channel.id, .index = 3 };
    try std.testing.expectError(error.CannotLead, r.patch.lead(rein));
    try std.testing.expectError(error.CannotLead, r.lead(1, r.macros, 0, .{ 0, 1, 0 }));
    try std.testing.expectError(error.CannotLead, r.lead(8, amp, 0, .{ 0, 1, 0 }));
    try std.testing.expectError(error.CannotLead, r.lead(0, amp, 99, .{ 0, 1, 0 }));
    try std.testing.expectError(error.CannotLead, r.patch.lead(.{ .from = amp.id, .macro = 0, .to = channel.id, .index = 0 }));
    // One setting has one macro, the one that came last.
    try r.lead(0, amp, 0, .{ 0, 1, 0 });
    try r.lead(4, amp, 0, .{ 0, 0.5, 0 });
    try equal(1, r.patch.reins.items.len);
    try equal(4, r.patch.leader(amp.id, 0).?.macro);
    r.patch.remove(amp.id);
    try equal(0, r.patch.reins.items.len);
}
test "a macro leads the settings of a plug-in in every format" {
    for (std.enums.values(Plugin.Format)) |f| {
        try fake.reset();
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const m = try r.patch.add(.plugin);
        try m.state.plugin.load(m, &fake.entry(f, .effect));
        try r.patch.connect(m, 0, r.macros, 0);
        const gain = Plugin.first_knob + for (m.state.plugin.parameters, 0..) |*x, i| {
            if (std.mem.eql(u8, x.name.text(), "Gain")) break m.state.plugin.knobFor(i).?;
        } else unreachable;
        try r.lead(0, m, @intCast(gain), .{ 1, 0, 0 });
        try r.engine.publish(&r.patch);
        r.go(2);
        try near(2, fake.body(0).gain, 0.001);
        r.macros.set(0, 750);
        r.go(2);
        try near(0.5, fake.body(0).gain, 0.001);
        // While nothing moves, nothing is sent.
        const moves = fake.body(0).moves;
        r.go(20);
        try equal(moves, fake.body(0).moves);
        _ = m.state.plugin.watch(m);
        // Its knob takes over from there.
        r.patch.unlead(m.id, gain);
        try r.engine.publish(&r.patch);
        r.go(2);
        try near(1, fake.body(0).gain, 0.01);
        for (fake.all()) |*b| try equal(null, b.fault);
    }
}
test "a clip, a macro or a cable goes from one snapshot to another, and what one of them has stays with it" {
    for (std.enums.values(Plugin.Format)) |f| {
        try fake.reset();
        var r: Rig = undefined;
        try r.init();
        defer r.deinit();
        const m = try r.patch.add(.plugin);
        const p = m.state.plugin;
        try p.load(m, &fake.entry(f, .effect));
        try r.patch.connect(m, 0, r.macros, 0);
        try r.engine.publish(&r.patch);
        r.go(2);
        const b = fake.body(0);
        const gain, const mode = blk: {
            var at: [2]usize = undefined;
            for ([_][]const u8{ "Gain", "Mode" }, &at) |name, *i| i.* = for (p.parameters, 0..) |*x, k| {
                if (std.mem.eql(u8, x.name.text(), name)) break k;
            } else unreachable;
            break :blk at;
        };
        p.ask(gain, 0);
        r.go(1);
        try p.snap(0);
        p.ask(gain, 1);
        p.ask(mode, 1);
        r.go(1);
        try p.snap(1);
        // Nothing goes back by itself.
        r.go(3);
        try equal(@as(f32, 2), b.gain);
        try r.lead(0, m, Plugin.first_morph, .{ 0, 1, 0 });
        r.macros.set(0, 250);
        try r.engine.publish(&r.patch);
        r.go(2);
        try near(0.5, b.gain, 0.001);
        try equal(@as(f32, 0), b.mode);
        r.macros.set(0, 510);
        r.go(2);
        try near(1.02, b.gain, 0.001);
        try equal(@as(f32, 3), b.mode);
        // A second macro has the gain for itself.
        try r.lead(1, m, @intCast(Plugin.first_knob + p.knobFor(gain).?), .{ 0, 1, 0 });
        r.macros.set(1, 900);
        try r.engine.publish(&r.patch);
        r.go(2);
        r.macros.set(0, 0);
        r.go(4);
        try near(1.8, b.gain, 0.001);
        try equal(@as(f32, 0), b.mode);
        try equal(null, b.fault);
    }
}
