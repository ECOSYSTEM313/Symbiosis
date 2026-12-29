//! Run the performance adapter against the same Session, track and audio
//! graph as the player, without requiring physical devices on the test host.
const std = @import("std");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const Control = @import("control.zig");
const Live = @import("live.zig");
const Session = @import("../app/session.zig");
const Recorder = @import("../app/recorder.zig");
const Tape = @import("../rack/tape.zig");
const sig = @import("../rack/signal.zig");

fn blank() !*Session {
    const s = try Session.blank(std.testing.allocator, 48000);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    return s;
}

fn keyboard() !*Session {
    const s = try blank();
    errdefer s.destroy();
    s.ports[0] = .from("Keys");
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .rigel }, null);
    return s;
}

fn touch(l: *Live, ns: u64, note: u7, velocity: u7) void {
    l.queue.push(l.queue.link(.touch), ns, .{ .key = .{ .pitch = note, .velocity = velocity } });
}

test "performance hardware maps transport, scenes and faders only on the chosen channel" {
    const s = try blank();
    defer s.destroy();
    const a = try s.addTrack(.midi);
    const b = try s.addTrack(.audio);
    try s.blankClip(.{ .strip = a, .scene = 3 });
    s.pick(a);
    var l = Live{ .session = s, .control_channel = 15 };
    try equal(1 << 3, l.view().scenes);
    l.receive(1, &.{ 0xbe, 26, 48 });
    l.receive(2, &.{ 0xbf, 1, 127 });
    l.receive(3, &.{ 0xbf, 26, 64 });
    l.receive(4, &.{ 0xbf, 27, 127 });
    l.receive(5, &.{ 0xbf, 24, 127 });
    l.receive(6, &.{ 0xbf, 24, 100 }); // still held
    l.dispatch(7);
    try equal(26, s.engine.inbox.pop().?.move.?.number);
    try equal(1, s.engine.inbox.pop().?.move.?.number);
    try expect(s.engine.inbox.empty());
    try equal(63, l.view().level);
    try equal(100, l.view().main);
    try expect(l.view().muted);

    l.receive(8, &.{ 0xbf, 35, 127 });
    l.dispatch(9);
    try equal(3, l.view().selected.?);
    l.receive(10, &.{0xfc});
    l.dispatch(11);
    try expect(!l.view().playing);
    l.button(12, 57, 1);
    l.button(13, 57, 2); // auto-repeat
    l.button(14, 57, 0);
    l.dispatch(15);
    try expect(l.view().playing);

    // These commands still address the displayed strip even though selection
    // changes before dispatch. Disconnect discards only pending MIDI commands.
    l.encoder(16, 8, -3);
    l.encoder(17, 6, -7);
    l.receive(18, &.{ 0xbf, 26, 0 });
    l.disconnect(.midi, 19);
    s.pick(b);
    l.dispatch(20);
    try equal(60, s.strips.items[a].channel.get(0));
    try equal(100, l.view().level);
    try equal(93, l.view().main);
    l.button(21, 105, 1);
    l.dispatch(22);
    try equal(a, s.open.strip);
    l.receive(23, &.{ 0xbf, 24, 127 }); // new device, fresh button edge
    l.dispatch(24);
    try expect(!l.view().muted);
}

test "performance hardware MIDI and touch play a real instrument and release independently" {
    const s = try keyboard();
    defer s.destroy();
    var l = Live{ .session = s };
    const t = s.strip().module.state.track;
    var out: [1024]sig.Pair = undefined;
    l.receive(1, &.{ 0x92, 57 });
    l.receive(2, &.{ 0x92, 57, 128 });
    try expect(s.engine.inbox.empty());
    l.receive(3, &.{ 0x92, 57, 116 });
    s.engine.render(&out);
    try equal(1, t.down);
    var peak: f32 = 0;
    for (out) |x| peak = @max(peak, @reduce(.Max, @abs(x)));
    try expect(peak > 0.001);
    touch(&l, 4, 64, 98);
    l.dispatch(5);
    s.engine.render(&out);
    try equal(2, t.down);
    l.disconnect(.midi, 6);
    s.engine.render(&out);
    try equal(1, t.down);
    try equal(sig.computer, t.keys[0][64].?.port);

    // The track suppresses an echo on the same pitch. Its note-off must
    // never lift the other port's key.
    l.receive(7, &.{ 0x92, 64, 127 });
    l.receive(8, &.{ 0x92, 64, 0 });
    l.receive(9, &.{ 0x92, 67, 100 });
    s.engine.render(&out);
    try equal(2, t.down);
    touch(&l, 10, 72, 95);
    l.disconnect(.touch, 11);
    l.dispatch(12);
    s.engine.render(&out);
    try equal(1, t.down);
    try equal(0, t.keys[0][67].?.port);
    l.receive(13, &.{ 0x82, 67, 46 });
    s.engine.render(&out);
    try equal(0, t.down);
}

test "performance hardware retries pedal and key releases after a full engine inbox" {
    const s = try keyboard();
    defer s.destroy();
    const t = s.strip().module.state.track;
    var l = Live{ .session = s };
    var out: [sig.block]sig.Pair = undefined;
    l.receive(1, &.{ 0x9f, 127, 85 });
    l.receive(2, &.{ 0xbf, 64, 127 });
    s.engine.render(&out);
    try equal(1, t.down);
    const q = &s.engine.inbox;
    while (q.free() != 0) try expect(q.push(.{ .time = 3 }));
    l.disconnect(.midi, 4);
    try expect(l.flush != 0 and l.held[15] != 0 and l.pedal != 0);
    try equal(1, s.engine.midiDrops());
    // Make room only for pedal up. Its success must survive a second failure.
    _ = q.pop();
    l.dispatch(5);
    try expect(l.flush != 0 and l.held[15] != 0 and l.pedal == 0);
    try equal(2, s.engine.midiDrops());
    s.engine.render(&out);
    l.dispatch(6);
    try expect(l.flush == 0 and l.held[15] == 0);
    s.engine.render(&out);
    try equal(0, t.down);
    try expect(q.empty());

    touch(&l, 7, 55, 100);
    l.dispatch(8);
    s.engine.render(&out);
    try equal(1, t.down);
    for (0..Control.Queue.capacity) |_| touch(&l, 9, 71, 111);
    touch(&l, 10, 71, 0);
    l.dispatch(11);
    s.engine.render(&out);
    try equal(Control.Queue.capacity + 1, l.queue.dropped);
    try expect(l.touch == null and t.down == 0);
}

fn silent(out: []const sig.Pair) !void {
    for (out) |x| try equal(sig.both(0), x);
}

test "performance hardware duplex input reaches the monitor in order across uneven callbacks" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.audio);
    s.inputs = 4;
    s.out.set(0, 100);
    // Input 3/4, a stereo pair in the middle of interleaved device data.
    try Recorder.setSource(s, i, .{ .input = 3 });
    const tape = s.strip().module;
    try equal(@backingInt(Tape.Monitor.off), tape.get(0));
    var out: [2 * sig.block + 11]sig.Pair = undefined;
    var samples: [4 * out.len]f32 = @splat(0.5);
    s.engine.renderDuplex(&out, &samples, 4);
    try silent(&out);
    tape.set(0, @backingInt(Tape.Monitor.on));
    // Let the track's monitor fade reach unity.
    for (0..64) |_| s.engine.renderDuplex(&out, &samples, 4);
    var at: usize = 0;
    for ([_]usize{ 1, sig.block - 1, sig.block + 7, out.len, 19 }) |n| {
        for (0..n) |frame| {
            const x = @as(f32, @floatFromInt(at + frame)) / 1024;
            samples[4 * frame + 2] = x;
            samples[4 * frame + 3] = -x - 0.125;
        }
        s.engine.renderDuplex(out[0..n], samples[0 .. 4 * n], 4);
        for (out[0..n], 0..) |x, frame| {
            try std.testing.expectApproxEqAbs(samples[4 * frame + 2], x[0], 0.00002);
            try std.testing.expectApproxEqAbs(samples[4 * frame + 3], x[1], 0.00002);
        }
        at += n;
    }
    // A missing or malformed return must not replay the preceding callback.
    s.engine.renderDuplex(&out, samples[1..], 4);
    try silent(&out);
    s.engine.renderDuplex(&out, samples[0 .. out.len * 2], 2);
    try silent(&out);
    s.engine.render(&out);
    try silent(&out);
}

test "performance hardware duplex monitor duplicates mono and isolates nonfinite samples" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.audio);
    s.inputs = 2;
    s.out.set(0, 100);
    try Recorder.setSource(s, i, .{ .input = 0 });
    s.strip().module.set(0, @backingInt(Tape.Monitor.on));
    var out: [3]sig.Pair = undefined;
    s.engine.renderDuplex(&out, &.{ 0.25, std.math.nan(f32), -0.5 }, 1);
    try equal(sig.both(0.25), out[0]);
    try equal(sig.both(0), out[1]);
    try equal(sig.both(-0.5), out[2]);
    s.engine.renderDuplex(&out, &.{ std.math.inf(f32), 0.5, 0.25, -std.math.inf(f32), 0, -0.5 }, 2);
    try equal(sig.Pair{ 0, 0.5 }, out[0]);
    try equal(sig.Pair{ 0.25, 0 }, out[1]);
    try equal(sig.Pair{ 0, -0.5 }, out[2]);
}

test "performance controls recall four controller banks and a mapped rack macro drives its links" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const macro = try s.load(i, .{ .kind = .macros }, null);
    const amp = try s.put(.amp, 0, s.strip().module.id);
    try s.patch.lead(.{ .from = macro.id, .macro = 7, .to = amp.id, .index = 0, .low = 0.8, .high = 0.2, .bend = 0 });
    try s.patch.lead(.{ .from = macro.id, .macro = 7, .to = amp.id, .index = 1, .low = 0, .high = 1, .bend = 0 });
    try s.engine.publish(&s.patch);

    var l = Live{ .session = s, .control_channel = 15 };
    for (&s.surface.banks, 0..) |*bank, bank_id| {
        try expect(bank.slots[0].bind(s, macro.id, bank_id));
        l.receive(1, &.{ 0xbf, @intCast(56 + bank_id), 127 });
        l.dispatch(2);
        try equal(bank_id, l.view().surface_bank);
        l.receive(3, &.{ 0xbf, 48, 127 });
        l.dispatch(4);
        try equal(1000, macro.get(bank_id));
    }
    const last = &s.surface.banks[3];
    last.name = .from("Live");
    last.slots[7].name = .from("Crossfade");
    last.slots[7].kind = .fader;
    try expect(last.slots[7].bind(s, macro.id, 7));
    try std.testing.expectEqualStrings("Live", l.view().bank_name.text());
    try std.testing.expectEqualStrings("Crossfade", l.view().slots[7].name.text());
    try equal(.fader, l.view().slots[7].kind);
    // Ordinary MIDI on another channel must never turn a surface control.
    l.receive(5, &.{ 0xbe, 55, 127 });
    try equal(55, s.engine.inbox.pop().?.move.?.number);
    try equal(0, macro.get(7));
    l.receive(6, &.{ 0xbf, 55, 127 });
    l.dispatch(7);
    var out: [sig.block]sig.Pair = undefined;
    s.engine.perform(true);
    s.engine.render(&out);
    try equal(127, l.view().slots[7].value);
    try equal(20, amp.nearest(0));
    try equal(100, amp.nearest(1));

    last.slots[1].kind = .button;
    try expect(last.slots[1].bind(s, s.strip().channel.id, 2));
    l.receive(8, &.{ 0xbf, 49, 127 });
    l.dispatch(9);
    l.receive(10, &.{ 0xbf, 49, 127 });
    l.dispatch(11);
    try expect(l.view().muted);
    l.receive(12, &.{ 0xbf, 49, 0 });
    l.receive(13, &.{ 0xbf, 49, 127 });
    l.dispatch(14);
    try expect(!l.view().muted);
}

test "performance controls bank mixer faders independently and edit the newly launched scene by touch" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    for (0..8) |_| _ = try s.addTrack(.audio);
    try s.newClip(.{ .strip = i, .scene = 2 });
    s.setLength(19);
    try s.newClip(.{ .strip = i, .scene = 0 });
    var l = Live{ .session = s, .control_channel = 15 };
    try equal(2, l.view().mix_banks);
    l.receive(1, &.{ 0xbf, 77, 127 });
    l.receive(2, &.{ 0xbf, 61, 127 });
    l.dispatch(3);
    try equal(125, s.strips.items[7].channel.get(0));
    try equal(1, l.view().mix_bank);
    try equal(0, l.view().strips[1].id);
    l.receive(4, &.{ 0xbf, 70, 0 });
    l.receive(5, &.{ 0xbf, 77, 0 }); // missing fader on the last page
    l.receive(6, &.{ 0xbf, 60, 127 });
    l.dispatch(7);
    try equal(0, s.strips.items[8].channel.get(0));
    try equal(125, s.strips.items[7].channel.get(0));
    try equal(100, s.strips.items[0].channel.get(0));
    try equal(0, l.view().mix_bank);
    try expect(s.engine.inbox.empty());

    l.receive(8, &.{ 0xbf, 34, 127 });
    l.dispatch(9);
    try equal(2, s.open.scene);
    try equal(2, l.view().steps.pages);
    const link = l.queue.link(.touch);
    l.queue.push(link, 10, .{ .step_page = 1 });
    l.queue.push(link, 11, .{ .lane = 3 });
    l.queue.push(link, 12, .{ .step = 2 });
    l.queue.push(link, 13, .{ .step = 3 }); // outside the 19-step clip
    l.dispatch(14);
    try equal(4, l.view().steps.on);
    try equal(7, l.view().steps.valid);
    try equal(1, s.slot().?.clip.count);
    const n = s.slot().?.clip.notes()[0];
    try equal(63, n.pitch);
    try equal(18 * @import("../rack/track.zig").ticks_per_step, n.start);
    try equal(0, s.at(.{ .strip = i, .scene = 0 }).?.body.notes.clip.count);
}
