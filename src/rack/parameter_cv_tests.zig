//! Rack parameter modulation through the normal graph and live input path.
const std = @import("std");
const Module = @import("module.zig");
const Patch = @import("patch.zig");
const sig = @import("signal.zig");
const Rig = @import("tests.zig").Rig;
const Session = @import("../app/session.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

fn cable(m: *const Module, output: u8, to: *const Module, i: usize, depth: i16) Patch.Cable {
    return .{ .from = m.id, .output = output, .to = to.id, .input = to.cvInput(i).?, .depth = depth };
}

test "parameter CV combines opposite depths before clamping and follows macro changes without writing a knob" {
    var r = Rig.init(48000);
    defer r.deinit();
    const p = &r.patch;
    const gain = try p.add(.amp);
    const a = try p.add(.lfo);
    const b = try p.add(.lfo);
    const macros = try p.add(.macros);
    const out = try p.add(.out);
    const src = try p.add(.delay);
    src.set(0, 1000);
    for (src.state.delay.line) |*x| x.* = sig.both(1);
    gain.set(0, 35);
    out.set(0, 100);
    for ([_]*Module{ a, b }) |m| m.set(0, 4); // Square, begins high.
    macros.set(0, 750);
    try p.lead(.{ .from = macros.id, .macro = 0, .to = gain.id, .index = 0 });
    const up = cable(a, 0, gain, 0, 75);
    const down = cable(b, 0, gain, 0, -100);
    try p.connectCable(up);
    try p.connect(src, 0, gain, 0);
    try p.connectCable(cable(b, 0, gain, 2, -60));
    try p.connectCable(down);
    try p.connect(gain, 0, out, 0);
    try r.engine.publish(p);
    var buf: [64]sig.Pair = undefined;
    r.engine.render(&buf);
    try equal(35, gain.get(0));
    try near(75, gain.led(0).?, 0.001);
    try near(50, gain.heard(0), 0.001);
    try near(0.5, buf[63][0], 0.001);
    try equal(0, gain.nearest(2));
    macros.set(0, 100);
    r.engine.render(&buf);
    try equal(0, gain.nearest(0));
    // The old immutable plan keeps its controls until the next render boundary.
    p.cables.items[0].muted = true;
    p.cables.items[3].muted = true;
    try r.engine.publish(p);
    try equal(0, gain.nearest(0));
    r.engine.render(&buf);
    try equal(10, gain.nearest(0));
    try equal(35, gain.get(0));
    p.disconnect(down);
    try equal(4, p.cables.items.len);
}

test "parameter CV maps live CV In on a logarithmic and a stepped control and releases on loss of permission" {
    var r = Rig.init(48000);
    defer r.deinit();
    const p = &r.patch;
    const input = try p.add(.cv_in);
    const env = try p.add(.adsr);
    const rate = try p.add(.arpeggiator);
    const k = for (rate.about.params, 0..) |param, i| {
        if (std.mem.eql(u8, param.name, "RATE")) break i;
    } else return error.MissingRate;
    env.set(0, 1);
    rate.set(k, 0);
    try p.connectCable(cable(input, 2, env, 0, 100));
    try p.connectCable(cable(input, 1, rate, k, 100));
    const plan = try p.compile();
    defer plan.destroy();
    var data: [sig.inputs][sig.block]f32 = @splat(@splat(0));
    data[0] = @splat(0.25); // 2.5 V on the default +/-10 V range. Mod spans +/-5 V.
    var ctx = sig.Context{ .playing = true, .jump = false, .rate = 48000, .tempo = 120, .position = 0, .increment = 0.04, .frames = sig.block, .input = .{ .count = 1, .data = &data, .cv_enabled = true } };
    var out: [sig.block]sig.Pair = @splat(sig.both(0));
    plan.run(&ctx, &out);
    try near(100, env.heard(0), 0.001);
    try equal(1, env.get(0));
    try equal(rate.about.params[k].max, rate.nearest(k));
    ctx.input.?.cv_enabled = false;
    plan.run(&ctx, &out);
    try equal(1, env.nearest(0));
    try equal(0, rate.nearest(k));
}

test "parameter CV rejects unsafe addresses, duplicate endpoints and non-CV outputs" {
    var r = Rig.init(48000);
    defer r.deinit();
    const p = &r.patch;
    const lfo = try p.add(.lfo);
    const grain = try p.add(.grain);
    const track = try p.add(.track);
    const channel = try p.add(.channel);
    const c = cable(lfo, 0, channel, 1, -62);
    try p.connectCable(c);
    var duplicate = c;
    duplicate.muted = true;
    duplicate.depth = 24;
    try std.testing.expectError(error.AlreadyConnected, p.connectCable(duplicate));
    try std.testing.expectError(error.TypeMismatch, p.connect(track, 0, channel, c.input));
    try std.testing.expectError(error.TypeMismatch, p.connect(grain, 0, channel, c.input));
    try std.testing.expectError(error.NoSuchPort, p.connect(lfo, 0, channel, 255));
    try std.testing.expectError(error.NoSuchPort, p.connectCable(cable(lfo, 0, channel, 0, -101)));
    for ([_]Module.Kind{ .cv_out, .cv_in, .input, .outward, .out, .plugin, .tape, .macros }) |kind| {
        const m = try p.add(kind);
        for (0..m.params.len) |i| try expect(m.cvInput(i) == null);
    }
    try expect(channel.cvInput(3) == null);
    try expect(channel.cvInput(4) == null);
    try expect(channel.cvInput(Module.Strip.safe) == null);
    try equal(1, p.cables.items.len);
}

test "parameter CV and cable switching leave an invalid MIDI feedback path muted" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const m = try s.put(.arpeggiator, 0, s.strip().module.id);
    const self = Patch.Cable{ .from = m.id, .to = m.id, .output = 0, .input = 0, .muted = true };
    try s.connect(self);
    try std.testing.expectError(error.NoteLoop, s.setCable(self, false, 100));
    try expect(s.patch.cables.items[s.patch.cables.items.len - 1].muted);
    try s.disconnect(self);
}

test "parameter CV depth moves live without rebuilding or copying modulation into the base setting" {
    const Hands = @import("../app/hands.zig");
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const track = s.strip().module.id;
    const lfo = try s.put(.lfo, 1, track);
    const amp = try s.put(.amp, 1, track);
    lfo.set(0, 4);
    amp.set(0, 50);
    const c = cable(lfo, 0, amp, 0, 25);
    try s.connect(c);
    var buf: [64]sig.Pair = undefined;
    s.engine.render(&buf);
    try equal(75, amp.nearest(0));
    const knob = Hands.Knob{ .id = amp.id, .index = 0 };
    Hands.hold(s, knob, null);
    try equal(50, amp.get(0));
    Hands.turn(s, knob, 0.4);
    Hands.leave(s, knob);
    try equal(40, amp.get(0));
    try s.engine.publish(&s.patch);
    const serial = s.engine.serial;
    for ([_]i16{ 60, 0, -10, -100, 100 }, [_]i32{ 100, 40, 30, 0, 100 }) |depth, want| {
        try s.setCable(c, false, depth);
        s.engine.render(&buf);
        try equal(want, amp.nearest(0));
        try equal(40, amp.get(0));
        try equal(serial, s.engine.serial);
    }
    try s.setCable(c, true, -33);
    s.engine.render(&buf);
    try equal(40, amp.nearest(0));
    try s.setCable(c, false, -33);
    s.engine.render(&buf);
    try equal(7, amp.nearest(0));
    try s.disconnect(c);
    s.engine.render(&buf);
    try equal(40, amp.nearest(0));
}
