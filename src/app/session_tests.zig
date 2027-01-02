const std = @import("std");
const sig = @import("../rack/signal.zig");
const Session = @import("session.zig");
const theory = @import("theory");
const Project = @import("project.zig");
const Module = @import("../rack/module.zig");
const voice = @import("voice.zig");
const Patch = @import("../rack/patch.zig");
const Track = @import("../rack/track.zig");
const Tape = Module.Tape;
const Pair = sig.Pair;
const bit = @import("chain.zig").bit;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

fn energy(s: *Session, seconds: f32) f32 {
    var buf: [512]Pair = undefined;
    var sum: f32 = 0;
    for (0..@intFromFloat(seconds * 48000 / 512)) |_| {
        s.engine.render(&buf);
        for (buf) |x| sum += @reduce(.Add, x * x);
    }
    return sum;
}
/// The same cables, in whatever order.
fn same(a: []const Patch.Cable, b: []const Patch.Cable) !void {
    errdefer std.debug.print("{any}\n{any}\n", .{ a, b });
    try equal(a.len, b.len);
    for (a) |x| for (b) |y| {
        if (std.meta.eql(x, y)) break;
    } else return error.NoCable;
}
fn kinds(s: *const Session, ids: []const u32, want: []const Module.Kind) !void {
    try equal(want.len, ids.len);
    for (want, ids) |k, id| try equal(k, s.patch.find(id).?.kind);
}
fn wave(hz: f32, seconds: f32) !*Tape.Sound {
    const x = try alloc.alloc(Pair, @intFromFloat(48000 * seconds));
    for (x, 0..) |*y, i| y.* = sig.both(0.5 * @sin(@as(f32, @floatFromInt(i % 48000)) * hz * 2 * std.math.pi / 48000));
    return .init(alloc, "/nowhere/wave.wav", 48000, x);
}

test "MIDI devices stand behind a track, move, and leave no gap" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const before = try alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer alloc.free(before);
    var room: [Session.longest]u32 = undefined;
    const arp = (try s.load(0, .{ .kind = .arpeggiator }, null)).id;
    const scale = (try s.load(0, .{ .kind = .scale }, null)).id;
    const chord = (try s.load(0, .{ .kind = .chord }, arp)).id;
    try kinds(s, s.devices(0, &room), &.{ .chord, .arpeggiator, .scale });
    // Every lane goes on to where it went.
    for (before) |c| if (c.from == s.strip().module.id) {
        for (s.patch.cables.items) |d| {
            if (d.from == scale and d.output == c.output and d.to == c.to) break;
        } else return error.NoCable;
    };
    try s.moveEffect(chord, 0, null);
    try kinds(s, s.devices(0, &room), &.{ .arpeggiator, .scale, .chord });
    try s.moveEffect(chord, 0, scale);
    try kinds(s, s.devices(0, &room), &.{ .arpeggiator, .chord, .scale });
    s.toggle();
    try expect(energy(s, 1) > 1);
    try s.addStrip(.synth);
    try s.moveEffect(arp, 1, null);
    try kinds(s, s.devices(0, &room), &.{ .chord, .scale });
    try kinds(s, s.devices(1, &room), &.{.arpeggiator});
    try equal(1, s.stripOf(arp));
    try s.removeStrip(1);
    try expect(s.patch.find(arp) == null);
    for ([_]u32{ scale, chord }) |id| try s.removeModule(id);
    try same(before, s.patch.cables.items);
    // They need notes.
    const audio = try s.addTrack(.audio);
    try std.testing.expectError(error.NeedsMidi, s.load(audio, .{ .kind = .chord }, null));
    try std.testing.expectError(error.NeedsMidi, s.load(audio, .{ .voice = .fm }, null));
    try std.testing.expectError(error.NeedsMidi, s.load(s.strips.items.len, .{ .kind = .sh101 }, null));
}
test "an instrument takes the place of the one before, and its clips follow" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    try equal(1, i);
    var room: [Session.longest]u32 = undefined;
    var buf: [104]u8 = undefined;
    try equal(0, s.instrument(i, &room).len);
    try std.testing.expectEqualStrings("2 MIDI", s.title(i, &buf));
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.toggleSequencer();
    s.launch(s.open);
    s.stop(0);
    // Nothing plays its notes yet.
    try expect(energy(s, 0.5) < 100);
    const modules = s.patch.modules.items.len;
    _ = try s.load(i, .{ .kind = .velocity }, null);
    _ = try s.load(i, .{ .kind = .chorus }, null);
    for ([_]Session.Item{ .{ .kind = .sh101 }, .{ .voice = .fm }, .{ .kind = .drums }, .{ .kind = .grain }, .{ .kind = .wolf16 }, .{ .kind = .vampyre }, .{ .voice = .chip }, .{ .voice = .cem3394 }, .{ .ready = .delphi }, .{ .ready = .four_winds }, .{ .voice = .lyrebird }, .{ .voice = .taproot }, .{ .voice = .driftwood }, .{ .voice = .gossamer }, .{ .voice = .bulrush }, .{ .ready = .kelp_forest }, .{ .ready = .bluebell }, .{ .ready = .ivory_gull }, .{ .ready = .nightjar }, .{ .ready = .loon }, .{ .ready = .trumpeter }, .{ .voice = .chameleon }, .{ .ready = .red_fox }, .{ .ready = .luna_moth }, .{ .ready = .ant_colony }, .{ .ready = .marsh_frogs }, .{ .kind = .bullfrog }, .{ .kind = .sh101 } }) |item| {
        const m = try s.load(i, item, null);
        const pads: usize = if (m.kind == .drums) 16 else 0;
        const parts: usize = if (item.patch()) |x| x.parts.len else 1;
        try equal(parts, s.instrument(i, &room).len);
        try equal(modules + 2 + parts + pads, s.patch.modules.items.len);
        try kinds(s, s.devices(i, &room), &.{.velocity});
        try kinds(s, s.chain(i, &room), &.{.chorus});
        try equal(@as(u4, if (m.kind == .drums or m.kind == .vampyre or m.kind == .bullfrog) 0b0111 else if (m.kind == .grain) 0 else 0b1000), s.slot().?.clip.silent);
        s.engine.playing.store(false, .release);
        _ = energy(s, 0.2);
        s.toggle();
        errdefer std.debug.print("{t}\n", .{m.kind});
        try expect(energy(s, 0.6) > 0.5);
    }
    try std.testing.expectEqualStrings("2 Vela 08", s.title(i, &buf));
    for (s.patch.modules.items) |m| if (s.stripOf(m.id) == i and !s.fixed(m.id)) {
        try s.removeModule(m.id);
        break;
    };
    s.strips.items[i].name = .from("Bass");
    try std.testing.expectEqualStrings("Bass", s.title(i, &buf));
}
test "the West Coast voices are struck by their notes, and a gate stands where a filter would" {
    for ([_]Session.Item{ .{ .voice = .lyrebird }, .{ .ready = .kelp_forest } }) |item| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        _ = try s.load(0, item, null);
        for (s.patch.modules.items) |m| try expect(m.kind != .filter);
        s.toggle();
        try expect(energy(s, 1) > 20);
        s.toggle();
        // Long enough for the slowest resistor.
        _ = energy(s, 6);
        try expect(energy(s, 0.5) < 0.01);
    }
}
test "struck voices ring out after their keys and then rest" {
    for ([_]Session.Item{ .{ .voice = .driftwood }, .{ .ready = .bluebell }, .{ .voice = .gossamer }, .{ .voice = .bulrush }, .{ .ready = .ivory_gull }, .{ .ready = .nightjar }, .{ .ready = .loon }, .{ .ready = .trumpeter }, .{ .voice = .chameleon }, .{ .ready = .red_fox }, .{ .ready = .luna_moth }, .{ .ready = .ant_colony }, .{ .ready = .marsh_frogs } }) |item| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        _ = try s.load(0, item, null);
        s.toggle();
        const loud = energy(s, 1);
        errdefer std.debug.print("{any}: {d}\n", .{ item, loud });
        try expect(loud > 20 and loud < 6000);
        s.toggle();
        _ = energy(s, 4);
        try expect(energy(s, 0.5) < 0.01);
    }
}
test "a track is called after its synthesizer for as long as all of it is there" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var buf: [104]u8 = undefined;
    var room: [Session.longest]u32 = undefined;
    const same_text = std.testing.expectEqualStrings;
    for (std.enums.values(voice.Ready)) |x| {
        const name = voice.about(x).name;
        const voices = try s.load(0, .{ .ready = x }, null);
        // Its settings do not matter, and neither does what is put beside it.
        voices.set(0, 3);
        _ = try s.load(0, .{ .kind = .arpeggiator }, null);
        _ = try s.load(0, .{ .kind = .chorus }, null);
        const more = try s.load(0, .{ .kind = .lfo }, null);
        const all = s.instrument(0, &room);
        // Some cabinets integrate their oscillators and envelopes. The
        // first Consus7 source is noise and has no modulation inputs.
        errdefer std.debug.print("factory patch {t}\n", .{x});
        const integrated = voice.programRole(x) != null or x == .cardea6 or x == .fons4;
        const osc = for (all) |id| {
            const part = s.patch.find(id).?;
            if (part.state == .fly or part.state == .poly_keys or Session.namesInstrument(part.kind) or part.kind == .cardea6 or part.kind == .fons4) break part;
        } else return error.NoOscillator;
        const target = if (osc.kind == .consus7_random) for (all) |id| {
            const part = s.patch.find(id).?;
            if (part.kind == .consus7_vco) break part;
        } else return error.NoPitchInput else osc;
        const input: u8 = if (Module.workshopOf(target.kind) != null) 1 else 2;
        try s.connect(.{ .from = more.id, .output = 0, .to = target.id, .input = input });
        try equal(all.len + 1, s.instrument(0, &room).len);
        try same_text(name, s.called(0, &buf));
        // Copies and projects know it as well.
        try Project.copyTrack(alloc, s, 0);
        try same_text(name, s.called(1, &buf));
        try s.removeStrip(1);
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const again = try Project.read(alloc, 48000, text);
        defer again.destroy();
        try same_text(name, again.called(0, &buf));
        if (integrated or osc.state == .fly) {
            try s.removeModule(osc.id);
            try expect(!std.mem.eql(u8, name, s.called(0, &buf)));
            try s.removeModule(more.id);
            continue;
        }
        for (s.instrument(0, &room)) |id| {
            const kind = s.patch.find(id).?.kind;
            if (Module.workshopOf(kind) != null) {
                // The workshop contour, slope or keyed percussion voice.
                const inputs = Module.describe(kind).in;
                if (inputs.len == 0 or !std.mem.eql(u8, inputs[0].name, "Gate")) continue;
            } else switch (kind) {
                .cem3310, .vesta1_env, .adsr, .rc_envelope, .geyser, .switchback, .pr_env, .ap_env, .rm_contour, .consus7_contour, .vu_motion => {},
                else => continue,
            }
            try s.removeModule(id);
            break;
        } else return error.NoEnvelope;
        try same_text(osc.title(), s.called(0, &buf));
        try s.removeModule(more.id);
    }
    // One module alone, and the parts around an oscillator, are called as before.
    _ = try s.load(0, .{ .voice = .juno_dco }, null);
    try same_text("Pluto1 DCO", s.called(0, &buf));
    try equal(.juno_dco, s.strips.items[0].made.?.voice);
    _ = try s.load(0, .{ .kind = .sh101 }, null);
    try same_text("Vela 08", s.called(0, &buf));
    try equal(null, s.strips.items[0].made);
}
test "what something else listens to stays when the instrument goes" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try s.addStrip(.synth);
    var room: [Session.longest]u32 = undefined;
    const osc = for (s.instrument(1, &room)) |id| {
        if (s.patch.find(id).?.kind == .wavetable) break s.patch.find(id).?;
    } else return error.NoOscillator;
    const mix = for (s.patch.modules.items) |m| {
        if (m.kind == .mix) break m;
    } else unreachable;
    try s.connect(.{ .from = osc.id, .output = 0, .to = mix.id, .input = 0 });
    _ = try s.load(1, .{ .kind = .sh101 }, null);
    try expect(s.patch.find(osc.id) == osc);
    try kinds(s, s.instrument(1, &room), &.{.sh101});
    // The patch of the first track goes as a whole, with its loop.
    _ = try s.load(0, .{ .kind = .grain }, null);
    try kinds(s, s.instrument(0, &room), &.{.grain});
}
test "returns hear what is sent to them, and the master has effects of its own" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const back = try s.addTrack(.back);
    try equal(1, back);
    var buf: [104]u8 = undefined;
    try std.testing.expectEqualStrings("A Return", s.title(back, &buf));
    // Tracks come before the returns, and are wired to all of them.
    const i = try s.addTrack(.midi);
    try equal(1, i);
    try equal(.back, s.strips.items[2].sort());
    _ = try s.load(i, .{ .kind = .sh101 }, null);
    var room: [Session.longest]u32 = undefined;
    _ = try s.load(2, .{ .kind = .echo }, null);
    try kinds(s, s.chain(2, &room), &.{.echo});
    const third = try s.addTrack(.audio);
    try equal(2, third);
    const last = s.strips.items.len;
    _ = try s.load(last, .{ .kind = .limiter }, null);
    _ = try s.load(last, .{ .kind = .eq3 }, s.chain(last, &room)[0]);
    try kinds(s, s.chain(last, &room), &.{ .eq3, .limiter });
    // A track that comes later joins before them.
    _ = try s.addTrack(.midi);
    for (s.strips.items) |x| {
        const to = for (s.patch.cables.items) |c| {
            if (c.from == x.channel.id and c.output == 0) break c.to;
        } else return error.NoCable;
        try equal(.eq3, s.patch.find(to).?.kind);
    }
    const loud = struct {
        fn f(x: *Session, k: usize) f32 {
            var sum: f32 = 0;
            for (0..100) |_| {
                _ = energy(x, 0.011);
                sum += @as(f32, @bitCast(x.strips.items[k].channel.level.load(.monotonic)));
            }
            return sum;
        }
    }.f;
    s.toggle();
    try equal(0, loud(s, 4));
    s.strips.items[0].channel.set(Module.first_send, 100);
    try expect(loud(s, 4) > 1);
    // Solo leaves the returns alone.
    s.strips.items[1].channel.set(3, 1);
    s.balance();
    try equal(0, s.strips.items[4].channel.get(4));
    try equal(1, s.strips.items[0].channel.get(4));
    for (1..Module.sends) |_| _ = try s.addTrack(.back);
    try std.testing.expectError(error.TooManyReturns, s.addTrack(.back));
    try s.removeStrip(4);
    try equal(0, s.strips.items[try s.addTrack(.back)].send);
    // Everything but the last track may go.
    while (s.strips.items.len > 1) try s.removeStrip(if (s.strips.items[0].sort() == .midi and s.strips.items[1].sort() != .back) 1 else s.strips.items.len - 1);
    _ = try s.addTrack(.back);
    try std.testing.expectError(error.LastTrack, s.removeStrip(0));
}
test "a sound becomes a clip, plays with the song and is saved by its place" {
    const io = std.testing.io;
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.stop(0);
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 2 }, try wave(300, 4));
    const c = s.sound().?;
    try expect(s.slot() == null and c.loop and c.warp == .beats and c.comp.open().tempo == 12000);
    try equal(32, c.steps);
    try std.testing.expectError(error.NeedsAudio, s.addSound(.{ .strip = 0, .scene = 0 }, try wave(300, 1)));
    try std.testing.expectError(error.NeedsSound, s.newClip(.{ .strip = i, .scene = 3 }));
    try std.testing.expectError(error.NeedsMidi, s.moveClip(s.open, .{ .strip = 0, .scene = 5 }));
    s.launch(s.open);
    try expect(energy(s, 0.5) > 100);
    try expect(!s.waits(i));
    try std.testing.expectApproxEqAbs(960, s.progress(s.open).?, 30);
    // A hit takes its place and plays once, at the next bar.
    try s.addSound(s.open, try wave(300, 0.25));
    try expect(s.waits(i) and !s.sound().?.loop and s.sound().?.warp == .off);
    try equal(4, s.sound().?.steps);
    try expect(energy(s, 1.4) > 100);
    _ = energy(s, 1.2);
    try expect(!s.waits(i) and s.progress(s.open) == null);
    try expect(energy(s, 0.5) < 0.001);
    try s.copyClip();
    try equal(3, s.open.scene);
    try s.moveClip(s.open, .{ .strip = i, .scene = 9 });
    s.setLength(77);
    try equal(77, s.sound().?.steps);
    s.removeClip();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var file: [44 + 4000 * 4]u8 = undefined;
    @import("sound.zig").wav(&file, 48000, 4000);
    try tmp.dir.writeFile(io, .{ .sub_path = "one.wav", .data = &file });
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(folder);
    const path = try std.fs.path.join(alloc, &.{ folder, "one.wav" });
    defer alloc.free(path);
    for ([_]usize{ 0, 1 }) |k| try s.addSound(.{ .strip = i, .scene = k }, try @import("sound.zig").open(alloc, path));
    s.sound().?.* = .{ .id = s.sound().?.id, .comp = .one(.{ .sound = s.sound().?.comp.first(), .from = 100, .tempo = 9950 }), .steps = 9, .loop = false, .warp = .tones, .gain = -7, .transpose = 5, .cents = -20, .reverse = true };
    s.at(s.open).?.name = .from("Mine");
    s.strips.items[i].name = .from("Loops");
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    const again = try Project.write(alloc, t);
    defer alloc.free(again);
    const u = try Project.read(alloc, 48000, again);
    defer u.destroy();
    const third = try Project.write(alloc, u);
    defer alloc.free(third);
    try std.testing.expectEqualStrings(again, third);
    const y = t.at(.{ .strip = i, .scene = 1 }).?;
    try std.testing.expectEqualStrings("Mine", y.name.text());
    try std.testing.expectEqualStrings("Loops", t.strips.items[i].name.text());
    var want = s.sound().?.*;
    want.comp.takes[0].sound = y.body.sound.comp.first();
    want.id = y.id();
    want.version = y.body.sound.version;
    try equal(want, y.body.sound);
    // Both clips share the file, and the one that never was a file is missing.
    try equal(y.body.sound.comp.first().?, t.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.first().?);
    const gone = t.at(.{ .strip = i, .scene = 2 }).?.body.sound.comp.first().?;
    try equal(0, gone.frames.len);
    try std.testing.expectEqualStrings("/nowhere/wave.wav", gone.path);
}
test "a copy of a track sounds the same" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    _ = try s.addTrack(.back);
    _ = try s.load(0, .{ .kind = .arpeggiator }, null);
    _ = try s.load(0, .{ .kind = .eq8 }, null);
    s.strips.items[0].channel.set(0, 33);
    const count = s.patch.modules.items.len;
    try Project.copyTrack(alloc, s, 0);
    try equal(3, s.strips.items.len);
    // All but the output and the return.
    try equal(2 * (count - 2) + 2, s.patch.modules.items.len);
    try equal(33, s.strips.items[1].channel.get(0));
    var room: [Session.longest]u32 = undefined;
    var more: [Session.longest]u32 = undefined;
    try equal(s.instrument(0, &room).len, s.instrument(1, &more).len);
    try kinds(s, s.devices(1, &room), &.{.arpeggiator});
    try kinds(s, s.chain(1, &room), &.{.eq8});
    const a = s.strips.items[0].clips[0].?.body.notes;
    const b = s.strips.items[1].clips[0].?.body.notes;
    try expect(a.seed == b.seed and a.clip.id != b.clip.id);
    // Playing one or the other makes no difference.
    var outs: [2][24000]Pair = undefined;
    for (&outs, 0..) |*out, i| {
        s.stop(1 - i);
        s.launch(.{ .strip = i, .scene = 0 });
        var k: usize = 0;
        while (k < out.len) : (k += 500) s.engine.render(out[k..][0..500]);
        s.engine.playing.store(false, .release);
        _ = energy(s, 1.2);
    }
    var sums = [2]f32{ 0, 0 };
    for (&sums, &outs) |*sum, *out| for (out) |x| {
        sum.* += @reduce(.Add, x * x);
    };
    try expect(sums[0] > 1);
    try std.testing.expectApproxEqRel(sums[0], sums[1], 0.35);
    const audio = try s.addTrack(.audio);
    try s.addSound(.{ .strip = audio, .scene = 0 }, try wave(200, 2));
    _ = try s.load(audio, .{ .kind = .chorus }, null);
    try Project.copyTrack(alloc, s, audio);
    try kinds(s, s.chain(audio + 1, &room), &.{.chorus});
    try equal(1, s.chain(audio, &room).len);
    try expect(s.strips.items[audio + 1].clips[0].?.body.sound.comp.first() == s.strips.items[audio].clips[0].?.body.sound.comp.first());
    try std.testing.expectError(error.NoCopy, Project.copyTrack(alloc, s, s.strips.items.len - 1));
}
test "tracks change places, and the open one stays open" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    for (0..3) |_| _ = try s.addTrack(.midi);
    _ = try s.addTrack(.back);
    var names: [5]u32 = undefined;
    for (&names, s.strips.items) |*n, x| n.* = x.module.id;
    // From, before, open, and where it is then.
    for ([_][4]usize{ .{ 0, 3, 0, 2 }, .{ 3, 1, 2, 1 }, .{ 2, 2, 1, 2 }, .{ 2, 3, 1, 2 }, .{ 0, 4, 3, 3 } }) |m| {
        s.open.strip = m[2];
        const open = s.strip().module;
        const x = s.strips.items[m[0]].module;
        try equal(m[3], try Session.Groups.move(s, m[0], .{ .before = m[1] }));
        try expect(open == s.strip().module and x == s.strips.items[m[3]].module);
    }
    // Returns stay behind the tracks.
    try std.testing.expectError(error.Nested, Session.Groups.move(s, 0, .{ .before = 5 }));
    try std.testing.expectError(error.Nested, Session.Groups.move(s, 4, .{ .before = 3 }));
    try equal(names[4], s.strips.items[4].module.id);
}
test "whatever is put on tracks, moved and taken away, the rack stays whole" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var random = std.Random.DefaultPrng.init(17);
    const r = random.random();
    var buf: [256]Pair = undefined;
    var room: [Session.longest]u32 = undefined;
    for (0..400) |n| {
        const many = s.strips.items.len;
        const i = r.uintLessThan(usize, many + 1);
        const midi = i < many and s.strips.items[i].sort() == .midi;
        const list = if (midi and r.boolean()) s.devices(i, &room) else s.chain(i, &room);
        const other = if (list.len > 0) list[r.uintLessThan(usize, list.len)] else null;
        const action = r.uintLessThan(u32, 12);
        switch (action) {
            0, 1, 2 => {
                const kind = r.enumValue(Module.Kind);
                const role = (Session.Item{ .kind = kind }).role();
                if (role == .part or kind == .plugin) continue;
                const m = s.load(i, .{ .kind = kind }, if (r.boolean()) other else null) catch |e| {
                    try expect(e == error.NeedsMidi and !midi);
                    continue;
                };
                errdefer std.debug.print("step {d}, track {d}, module {t}\n", .{ n, i, kind });
                // Zones splits notes inside the instrument. It cannot move on
                // its own like a device in the MIDI chain.
                if (kind == .zones) {
                    try equal(m, s.zonesOf(i));
                } else if (role != .instrument) try equal(i, s.chainOf(m.id));
            },
            3 => if (midi) {
                _ = try s.load(i, .{ .voice = .analog }, null);
            },
            4, 5, 6, 7, 8 => if (other) |id| {
                const to = if (action <= 6) r.uintLessThan(usize, many + 1) else null;
                const m = s.patch.find(id).?;
                const board = m.kind == .board_split or m.kind == .board_return;
                // Board endpoints cannot move as serial effects. A standalone
                // return can still be removed when its second jack is free.
                const wired_b = board and for (s.patch.cables.items) |c| {
                    if ((c.from == id and c.output == 1) or (c.to == id and c.input == 1)) break true;
                } else false;
                if (board and (to != null or wired_b)) {
                    const before = try alloc.dupe(Patch.Cable, s.patch.cables.items);
                    defer alloc.free(before);
                    if (to) |dest| {
                        try std.testing.expectError(error.CheckBoardWiring, s.moveEffect(id, dest, null));
                    } else try std.testing.expectError(error.DisconnectBoardB, s.removeModule(id));
                    try same(before, s.patch.cables.items);
                    try equal(i, s.chainOf(id));
                } else if (to) |dest| {
                    s.moveEffect(id, dest, null) catch |e| {
                        try expect(e == error.NeedsMidi);
                        continue;
                    };
                    try equal(dest, s.chainOf(id));
                } else try s.removeModule(id);
            },
            9 => if (many < 9) {
                _ = s.addTrack(r.enumValue(Session.Kind)) catch |e| try expect(e == error.TooManyReturns);
            },
            10 => if (many > 3 and i < many) s.removeStrip(i) catch |e| try expect(e == error.LastTrack),
            else => if (i < many and s.patch.modules.items.len < 300) Project.copyTrack(alloc, s, i) catch |e| try expect(e == error.NoCopy or e == error.TooManyTracks),
        }
        for (s.strips.items, 0..) |*x, k| {
            // Every track still leads to the output.
            var set = std.StaticBitSet(4096).empty;
            set.set(x.channel.id % 4096);
            var grows = true;
            while (grows) {
                grows = false;
                for (s.patch.cables.items) |c| if (set.isSet(c.from % 4096) and !set.isSet(c.to % 4096)) {
                    set.set(c.to % 4096);
                    grows = true;
                };
            }
            if (s.patch.last_id < 4096) try expect(set.isSet(s.out.id % 4096));
            if (x.sort() == .back) try expect(k + 1 == s.strips.items.len or s.strips.items[k + 1].sort() == .back);
        }
        if (n % 4 == 0) s.engine.render(&buf);
        if (n % 40 == 0) s.toggle();
        s.engine.collect();
    }
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    try equal(s.patch.cables.items.len, t.patch.cables.items.len);
}

test "every gesture can be taken back and done again" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try s.history.mark(s);
    try expect(!try s.history.undo(s) and !try s.history.redo(s));
    var random = std.Random.DefaultPrng.init(23);
    const r = random.random();
    var texts: std.ArrayList([]u8) = .empty;
    defer {
        for (texts.items) |t| alloc.free(t);
        texts.deinit(alloc);
    }
    try texts.append(alloc, try Project.write(alloc, s));
    var room: [Session.longest]u32 = undefined;
    var buf: [256]Pair = undefined;
    const Do = struct {
        /// What is open and what plays is not part of the history.
        fn matches(x: *Session, want: []const u8) !void {
            const text = try Project.write(alloc, x);
            defer alloc.free(text);
            const a = std.mem.find(u8, want, "\"output\"").?;
            const b = std.mem.find(u8, text, "\"output\"").?;
            var i = a;
            var k = b;
            while (i < want.len and k < text.len) {
                const word = "\"launched\":";
                if (std.mem.startsWith(u8, want[i..], word) and std.mem.startsWith(u8, text[k..], word)) {
                    i = std.mem.findScalarPos(u8, want, i, ',').?;
                    k = std.mem.findScalarPos(u8, text, k, ',').?;
                }
                try equal(want[i], text[k]);
                i += 1;
                k += 1;
            }
            try expect(i == want.len and k == text.len);
        }
    };
    for (0..260) |n| {
        const many = s.strips.items.len;
        const i = r.uintLessThan(usize, many);
        const spot = Session.Spot{ .strip = i, .scene = r.uintLessThan(usize, 4) };
        const all = s.chain(i, &room);
        switch (r.uintLessThan(u32, 15)) {
            0 => _ = s.load(i, .{ .kind = ([_]Module.Kind{ .echo, .eq8, .arpeggiator, .chord, .sh101, .drums, .wolf16, .lfo })[r.uintLessThan(usize, 8)] }, null) catch {},
            1 => _ = s.load(i, .{ .voice = .analog }, null) catch {},
            2 => if (all.len > 0) try s.removeModule(all[0]),
            3 => if (all.len > 0) try s.moveEffect(all[0], r.uintLessThan(usize, many + 1), null),
            4 => if (many < 7) {
                _ = s.addTrack(r.enumValue(Session.Kind)) catch {};
            },
            5 => s.removeStrip(i) catch {},
            6 => s.newClip(spot) catch {},
            7 => if (s.strips.items[i].sort() == .audio) try s.addSound(spot, try wave(100, 0.1)),
            8 => {
                s.open = spot;
                if (s.slot()) |c| {
                    _ = c.clip.add(.{ .start = r.uintLessThan(u32, 3000), .length = 100, .lane = 0, .pitch = 60, .velocity = 90 });
                    s.commit();
                }
            },
            9 => {
                s.open = spot;
                s.nextStyle(1);
                s.setLength(r.intRangeAtMost(i32, 1, 40));
            },
            10 => {
                s.open = spot;
                s.removeClip();
            },
            11 => s.moveClip(spot, .{ .strip = r.uintLessThan(usize, many), .scene = r.uintLessThan(usize, 4) }) catch {},
            12 => s.launch(spot),
            13 => {
                const m = s.patch.modules.items[r.uintLessThan(usize, s.patch.modules.items.len)];
                if (m.params.len > 0) m.set(0, r.intRangeAtMost(i32, 0, 5));
                if (m.switches()) m.off.store(r.boolean(), .monotonic);
            },
            else => {
                if (Session.Groups.move(s, i, .{ .before = r.uintAtMost(usize, many) })) |_| {} else |e| try expect(e == error.Nested);
                s.engine.tempo.store(@floatFromInt(r.intRangeAtMost(u32, 60, 180)), .monotonic);
            },
        }
        s.engine.render(&buf);
        const before = s.history.states.items[s.history.now];
        try s.history.mark(s);
        const now = s.history.now;
        if (s.history.states.items[now] != before) {
            // Something new takes the place of all that was taken back.
            while (texts.items.len > now) alloc.free(texts.pop().?);
            try texts.append(alloc, try Project.write(alloc, s));
        }
        try equal(texts.items.len, s.history.states.items.len);
        try Do.matches(s, texts.items[now]);
        // A few steps back and forth on the way.
        if (n % 10 == 9) {
            const back = r.intRangeAtMost(usize, 1, 8);
            var gone: usize = 0;
            for (0..back) |_| gone += @intFromBool(try s.history.undo(s));
            s.engine.render(&buf);
            try equal(@min(back, now), gone);
            try Do.matches(s, texts.items[now - gone]);
            const forth = r.uintAtMost(usize, gone);
            for (0..forth) |_| try expect(try s.history.redo(s));
            s.engine.render(&buf);
            try Do.matches(s, texts.items[now - gone + forth]);
        }
        s.engine.collect();
    }
    // All the way.
    var i = s.history.now;
    while (try s.history.undo(s)) {
        i -= 1;
        try Do.matches(s, texts.items[i]);
        s.engine.render(&buf);
    }
    while (try s.history.redo(s)) {
        i += 1;
        try Do.matches(s, texts.items[i]);
    }
    try equal(texts.items.len - 1, i);
}
test "a clip that plays goes on after it has moved on its track, whatever is open" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    try s.newClip(.{ .strip = 0, .scene = 0 });
    try s.newClip(.{ .strip = i, .scene = 1 });
    s.launch(.{ .strip = i, .scene = 1 });
    s.show(.{ .strip = 0, .scene = 0 });
    const own = s.strips.items[0].launched;
    try s.moveClip(.{ .strip = i, .scene = 1 }, .{ .strip = i, .scene = 3 });
    try equal(3, s.strips.items[i].launched);
    try equal(own, s.strips.items[0].launched);
    try expect(s.waits(i));
}
test "a synth that comes back while its track plays holds no old notes" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.stop(0);
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .kind = .sh101 }, null);
    try s.history.mark(s);
    // A key goes down. Then the synth goes, the key goes up, and the synth comes back.
    var buf: [512]Pair = undefined;
    s.engine.render(&buf);
    _ = s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 100 });
    try expect(energy(s, 0.3) > 1);
    var room: [Session.longest]u32 = undefined;
    try s.removeModule(s.instrument(i, &room)[0]);
    s.engine.render(&buf);
    _ = s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 60, .velocity = 0 });
    s.engine.render(&buf);
    try expect(try s.history.undo(s));
    _ = energy(s, 4);
    try expect(energy(s, 0.5) < 0.001);
    // The same for a whole track, whose song went on without it.
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.toggleSequencer();
    s.launch(s.open);
    _ = energy(s, 2);
    try s.history.mark(s);
    const module = s.strip().module;
    try s.removeStrip(i);
    _ = energy(s, 4);
    try expect(try s.history.undo(s));
    s.engine.render(&buf);
    const t = module.state.track;
    try equal(module, s.strips.items[i].module);
    try expect(t.current.load(.monotonic) == 0 and t.total == 0);
}
test "taps make a tempo, whatever happened before them" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const tempo = &s.engine.tempo;
    const before = tempo.load(.monotonic);
    var at: f64 = 5000;
    s.tap(at);
    try equal(before, tempo.load(.monotonic));
    // Fingers are not exact, but on the whole they are.
    for ([_]f64{ 0.51, 0.49, 0.505, 0.495, 0.51, 0.49, 0.5, 0.5, 0.5, 0.5 }) |x| {
        at += x;
        s.tap(at);
    }
    try equal(120, tempo.load(.monotonic));
    // Struck twice by accident.
    s.tap(at + 0.05);
    try equal(120, tempo.load(.monotonic));
    // Another beat, without a break.
    for (0..3) |_| {
        at += 0.8;
        s.tap(at);
    }
    try equal(75, tempo.load(.monotonic));
    // After a break, one tap says nothing.
    at += 7;
    s.tap(at);
    try equal(75, tempo.load(.monotonic));
    at += 1.9;
    s.tap(at);
    try equal(Session.slowest, tempo.load(.monotonic));
    for (0..4) |_| {
        at += 0.13;
        s.tap(at);
    }
    try equal(Session.fastest, tempo.load(.monotonic));
    // The clock went backwards.
    s.tap(3);
    s.tap(3.5);
    try equal(120, tempo.load(.monotonic));
}
/// A track with sounds whose sound goes through another one.
fn through(s: *Session, into: usize, hz: f32) !usize {
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 0 }, try wave(hz, 4));
    try s.pour(i, into);
    return i;
}
test "tracks can go through another one, which has their effects, and stay when it goes" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.stop(0);
    s.engine.tempo.store(120, .monotonic);
    var room: [Session.longest]u32 = undefined;
    const bus = try s.addTrack(.audio);
    try s.addSound(.{ .strip = bus, .scene = 0 }, try wave(300, 4));
    const crusher = (try s.load(bus, .{ .kind = .crusher }, null)).id;
    const a = try through(s, bus, 500);
    const b = try through(s, bus, 700);
    const master = bit(4);
    try equal(bit(bus), s.leads(a));
    try equal(bit(bus) | bit(a) | master, s.path(a));
    try expect(s.within(a) and s.within(b) and !s.within(bus) and !s.within(0));
    // Effects that come later stand where all of them meet.
    const filter = (try s.load(bus, .{ .kind = .auto_filter }, crusher)).id;
    try kinds(s, s.chain(bus, &room), &.{ .auto_filter, .crusher });
    try equal(filter, s.head(bus).id);
    try equal(master | bit(bus), s.path(bus));
    try s.removeModule(filter);
    try equal(0, s.chain(a, &room).len);
    for (s.patch.cables.items) |c| if (c.from == s.strips.items[a].channel.id and c.output == 0) try equal(crusher, c.to);

    // Solo keeps whatever a track goes through, and what goes through it.
    const cut = struct {
        fn f(x: *const Session) Session.Bits {
            var all: Session.Bits = 0;
            for (x.strips.items, 0..) |*y, i| all |= @as(Session.Bits, @intCast(y.channel.get(4))) << @intCast(i);
            return all;
        }
    }.f;
    for ([_][2]Session.Bits{ .{ bit(a), bit(0) | bit(b) }, .{ bit(bus), bit(0) }, .{ bit(0), bit(bus) | bit(a) | bit(b) }, .{ bit(a) | bit(b), bit(0) }, .{ 0, 0 } }) |x| {
        for (s.strips.items, 0..) |*y, i| y.channel.set(3, @intCast(x[0] >> @intCast(i) & 1));
        s.balance();
        try equal(x[1], cut(s));
    }
    s.strips.items[a].channel.set(3, 1);
    s.balance();
    s.stopAll();
    s.launch(.{ .strip = a, .scene = 0 });
    try expect(energy(s, 0.5) > 100);
    // A cable that somebody pulls or puts in by hand counts at once.
    const own = Patch.Cable{ .from = s.strips.items[b].channel.id, .output = 0, .to = crusher, .input = 0 };
    try s.disconnect(own);
    try expect(s.leads(b) == 0 and !s.within(b));
    try s.connect(.{ .from = own.from, .output = 0, .to = s.strips.items[a].channel.id, .input = 0 });
    try equal(bit(0), cut(s));
    try s.disconnect(.{ .from = own.from, .output = 0, .to = s.strips.items[a].channel.id, .input = 0 });
    try s.connect(own);
    s.strips.items[a].channel.set(3, 0);
    s.balance();

    // A copy goes the same way. A copy of the common track gets nothing of them.
    s.strips.items[a].name = .from("Part");
    try Project.copyTrack(alloc, s, a);
    const twin = s.strips.items.len - 1;
    try std.testing.expectEqualStrings("Part", s.strips.items[twin].name.text());
    try equal(bit(bus), s.leads(twin));
    try Project.copyTrack(alloc, s, bus);
    for (0..s.strips.items.len - 1) |i| try expect(s.leads(i) & bit(s.strips.items.len - 1) == 0);
    try equal(bit(s.strips.items.len), s.leads(s.strips.items.len - 1));
    try s.removeStrip(s.strips.items.len - 1);
    try s.removeStrip(twin);

    // Without it they go where it went, and they are not there twice.
    try s.connect(.{ .from = own.from, .output = 0, .to = s.out.id, .input = 0 });
    try s.removeStrip(bus);
    try equal(3, s.strips.items.len);
    for (1..3) |i| {
        try equal(bit(3), s.leads(i));
        var many: usize = 0;
        for (s.patch.cables.items) |c| many += @intFromBool(c.from == s.strips.items[i].channel.id and c.output == 0);
        try equal(1, many);
    }
    s.launch(.{ .strip = 1, .scene = 0 });
    try expect(energy(s, 0.5) > 100);
}
test "what records a track or is ducked by it is no way for its sound" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const a = try s.addTrack(.audio);
    const b = try s.addTrack(.audio);
    const squeeze = try s.load(b, .{ .kind = .compressor }, null);
    try s.connect(.{ .from = s.strips.items[a].channel.id, .output = 0, .to = squeeze.id, .input = 1 });
    try @import("recorder.zig").setSource(s, b, .{ .track = 0 });
    const master = bit(3);
    for (0..3) |i| try equal(master, s.leads(i));
    s.strips.items[a].channel.set(3, 1);
    s.balance();
    try expect(s.strips.items[0].channel.get(4) == 1 and s.strips.items[b].channel.get(4) == 1);
    // The track that goes gives up what ducks it, and nothing else changes.
    try s.removeStrip(b);
    try equal(bit(2), s.leads(a));
    // Two tracks in a circle are no trouble either.
    const c = try s.addTrack(.audio);
    try s.pour(a, c);
    try s.pour(c, a);
    try expect(s.within(a) and s.within(c) and s.path(a) == s.path(c));
    s.balance();
    try s.removeStrip(c);
    try equal(0, s.leads(a));
}

test "a console on the master hears every track by itself, and a track only its own sound" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    while (s.strips.items.len < 4) _ = try s.addTrack(.midi);
    for (1..4) |i| _ = try s.load(i, .{ .kind = .sh101 }, null);
    var room: [Session.longest]u32 = undefined;
    const last = s.strips.items.len;
    _ = try s.load(last, .{ .kind = .limiter }, null);
    _ = try s.load(last, .{ .kind = .console }, s.chain(last, &room)[0]);
    _ = try s.load(0, .{ .kind = .console }, null);
    const master = s.patch.find(s.chain(last, &room)[0]).?;
    const own = s.patch.find(s.chain(0, &room)[0]).?;
    try equal(.console, master.kind);
    s.toggle();
    _ = energy(s, 0.2);
    const all = &master.state.fx.fx.console.state;
    try equal(last, all.count);
    try equal(1, own.state.fx.fx.console.state.count);
    // Every channel belongs to another track.
    for (s.strips.items) |x| {
        const mine = for (all.channels[0..all.count]) |*c| {
            if (c.id >> 8 == x.channel.id) break true;
        } else false;
        try expect(mine);
    }
    const before = all.channels[0].bias;
    // One goes, and the others keep what they were built from.
    const id = all.channels[0].id;
    const gone: usize = if (s.strips.items[1].channel.id == id >> 8) 2 else 1;
    try s.removeStrip(gone);
    _ = energy(s, 0.2);
    try equal(s.strips.items.len, all.count);
    for (all.channels[0..all.count]) |*c| if (c.id == id) try equal(before, c.bias);
    // Behind another effect there is only one sound left.
    const n = s.strips.items.len;
    _ = try s.load(n, .{ .kind = .eq3 }, master.id);
    _ = energy(s, 0.2);
    try equal(1, all.count);
}

test "chords and what a score says come back with a project and with Undo" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try s.newClip(s.open);
    try std.testing.expect(s.slot().?.clip.add(.{ .start = 0, .length = 300, .lane = 0, .pitch = 61, .velocity = 99 }));
    s.commit();
    try s.history.mark(s);
    const plain = try Project.write(alloc, s);
    defer alloc.free(plain);
    const c = &s.slot().?.clip;
    c.played[0].touch = .marcato;
    c.played[0].sign = .flat;
    c.meter = 4;
    c.swing = true;
    s.commit();
    try s.history.mark(s);
    for ([_][]const u8{ "Dm7", "G13", "Cmaj9/E" }, 0..) |x, i| try std.testing.expect(s.chords.put(@intCast(i * 1920), theory.Chord.read(x).?));
    s.chords.key = .{ .tonic = 7, .scale = 5 };
    s.chords.touched();
    Session.Timeline.tell(s);
    try s.history.mark(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try std.testing.expect(std.mem.startsWith(u8, text, "{\"symbiosis\":10,"));
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    try std.testing.expect(t.chords.same(&s.chords));
    try std.testing.expect(t.engine.chords.same(&s.chords));
    const d = &t.slot().?.clip;
    try std.testing.expectEqual(c.played[0], d.played[0]);
    try std.testing.expectEqual(4, d.meter);
    try std.testing.expect(d.swing);
    try std.testing.expect(try s.history.undo(s));
    try std.testing.expectEqual(0, s.chords.count);
    try std.testing.expect(!s.engine.chords.on());
    try std.testing.expect(try s.history.undo(s));
    try std.testing.expectEqual(.plain, s.slot().?.clip.played[0].touch);
    // Without any of that the file is as it was before there were scores.
    const again = try Project.write(alloc, s);
    defer alloc.free(again);
    try std.testing.expectEqualStrings(plain, again);
    try std.testing.expect(try s.history.redo(s) and try s.history.redo(s));
    try std.testing.expect(t.chords.same(&s.chords));
}
test "the keys leave the drums when nothing plays those any more" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const drums = try s.load(i, .{ .kind = .drums }, null);
    s.pick(i);
    try equal(Track.drum_lane, s.strip().keys);
    const c = for (s.patch.cables.items) |c| {
        if (c.to == drums.id) break c;
    } else unreachable;
    try s.disconnect(c);
    try expect(s.strip().keys != Track.drum_lane);
    try s.connect(c);
    try equal(Track.drum_lane, s.strip().keys);
    try s.removeModule(drums.id);
    try expect(s.strip().keys != Track.drum_lane);
}
/// A track that holds one note, whose key is pressed or not.
fn leaned(item: Session.Item, key: ?u7, value: i16, out: []Pair) !void {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    _ = try s.load(0, item, null);
    const c = &s.slot().?.clip;
    c.sequencer = false;
    c.count = 0;
    c.curves = .{};
    try expect(c.add(.{ .start = 0, .length = 1900, .pitch = 60, .velocity = 90, .lane = 0 }));
    try expect(c.curves.put(.of(0, @import("midi").pressure, key), &.{ .{ .at = 0, .value = 0, .wheel = undefined }, .{ .at = 240, .value = value, .wheel = undefined } }));
    s.commit();
    s.toggle();
    var i: usize = 0;
    while (i < out.len) : (i += 480) s.engine.render(out[i..][0..480]);
}
test "a voice around an oscillator opens its filter when a key is held down harder" {
    const a = try alloc.alloc(Pair, 14400);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, 14400);
    defer alloc.free(b);
    for ([_]Module.Kind{ .analog, .juno_dco, .cem3394 }) |x| {
        try leaned(.{ .voice = x }, 60, 0, a);
        try leaned(.{ .voice = x }, 60, Track.Curves.full, b);
        var sum: f32 = 0;
        var other: f32 = 0;
        for (a, b) |p, q| {
            sum += @reduce(.Add, p * p);
            other += @reduce(.Add, (p - q) * (p - q));
        }
        try expect(other > 0.02 * sum);
    }
}
test "aftertouch is heard in every ready sound but the pianos, from one key as from all" {
    const a = try alloc.alloc(Pair, 14400);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, 14400);
    defer alloc.free(b);
    for (std.enums.values(voice.Ready)) |x| {
        errdefer std.debug.print("{t}\n", .{x});
        try leaned(.{ .ready = x }, 60, 0, a);
        // They all take it from the same voices, so all keys at once are tried with two.
        for ([_]?u7{ 60, null }) |key| {
            if (key == null and x != .delphi and x != .loon) continue;
            try leaned(.{ .ready = x }, key, Track.Curves.full, b);
            var sum: f32 = 0;
            var other: f32 = 0;
            for (a, b) |p, q| {
                sum += @reduce(.Add, p * p);
                other += @reduce(.Add, (p - q) * (p - q));
            }
            try expect(sum > 0.0001);
            if (x == .bluebell or x == .ivory_gull) try equal(0, other) else try expect(other > 0.02 * sum);
        }
    }
}
/// How loud a ready sound is with these keys held.
fn loudness(x: voice.Ready, keys: []const u7) !f32 {
    const out = try alloc.alloc(Pair, 24000);
    defer alloc.free(out);
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    _ = try s.load(0, .{ .ready = x }, null);
    const c = &s.slot().?.clip;
    c.sequencer = false;
    c.count = 0;
    c.curves = .{};
    for (keys) |k| try expect(c.add(.{ .start = 0, .length = 1900, .pitch = k, .velocity = 90, .lane = 0 }));
    s.commit();
    s.toggle();
    var i: usize = 0;
    while (i < out.len) : (i += 480) s.engine.render(out[i..][0..480]);
    var sum: f64 = 0;
    for (out) |p| sum += @reduce(.Add, p * p);
    return @floatCast(@sqrt(sum / @as(f64, @floatFromInt(out.len))));
}
test "a chord is as loud as its notes together, and not as many times more as it has keys" {
    for ([_]voice.Ready{ .bluebell, .ivory_gull, .nightjar, .loon, .trumpeter }) |x| {
        const one = try loudness(x, &.{60});
        const four = try loudness(x, &.{ 58, 59, 60, 61 });
        errdefer std.debug.print("{t}: {d} and {d}\n", .{ x, one, four });
        try expect(one > 0.001);
        // Four voices that have nothing to do with each other are twice as loud. Added
        // up in front of an amplifier that each of them opens, they were eight times.
        try expect(four < 3.5 * one);
    }
}
/// No two cables are the same.
fn single(s: *const Session) !void {
    const all = s.patch.cables.items;
    for (all, 0..) |c, i| for (all[0..i]) |d| try expect(!std.meta.eql(c, d));
}
test "an instrument that hears two outputs of its track gets one cable from its zones, and the song opens" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const synth = try s.load(0, .{ .kind = .grain }, null);
    try s.connect(.{ .from = s.strips.items[0].module.id, .output = 2, .to = synth.id, .input = 0 });
    _ = try @import("chain.zig").divide(s, 0);
    try single(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try same(s.patch.cables.items, again.patch.cables.items);
    // A file from before, which says one of them twice, opens as well.
    const mark = "\"cables\":[";
    const at = std.mem.find(u8, text, mark).? + mark.len;
    const end = std.mem.findScalarPos(u8, text, at, ']').? + 1;
    const double = try std.mem.concat(alloc, u8, &.{ text[0..end], ",", text[at..end], text[end..] });
    defer alloc.free(double);
    const old = try Project.read(alloc, 48000, double);
    defer old.destroy();
    try same(s.patch.cables.items, old.patch.cables.items);
}

test "what comes after a clip of the grid: another one, silence, or by dice" {
    const Follow = Session.Follow;
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const clips = &s.strips.items[0].clips;
    // Three clips in one piece, from the first place down.
    try s.putClip(.{ .strip = 0, .scene = 1 }, clips[0].?);
    try s.putClip(.{ .strip = 0, .scene = 2 }, clips[0].?);
    for (0..3) |n| clips[n].?.then = .{ .after = 1, .first = .next };
    // Where the acts point to.
    try equal(1, Follow.aim(clips, 0, .next, 0).?);
    try equal(0, Follow.aim(clips, 2, .next, 0).?);
    try equal(2, Follow.aim(clips, 0, .previous, 0).?);
    try equal(2, Follow.aim(clips, 0, .last, 0).?);
    try equal(null, Follow.aim(clips, 0, .stop, 0));
    for (0..40) |dice| try expect(Follow.aim(clips, 1, .other, dice).? != 1);
    // Two bars each at 120 beats, which is four seconds.
    s.engine.tempo.store(120, .monotonic);
    s.launch(.{ .strip = 0, .scene = 0 });
    var buf: [512]Pair = undefined;
    var heard: [3]u32 = @splat(0);
    // Looked at sixty times a second, as the window does.
    for (0..13 * 60) |_| {
        for (0..800 / 512 + 1) |i| s.engine.render(buf[0..if (i == 0) 512 else 288]);
        _ = s.follow();
        const id = s.strips.items[0].current()[0];
        for (heard[0..], 0..) |*h, n| if (id == clips[n].?.id()) {
            h.* += 1;
        };
    }
    for (heard) |h| try expect(h > 200);
    // Silence after the first time round.
    clips[0].?.then = .{ .after = 1, .first = .stop };
    s.launch(.{ .strip = 0, .scene = 0 });
    for (0..6 * 60) |_| {
        for (0..2) |i| s.engine.render(buf[0..if (i == 0) 512 else 288]);
        _ = s.follow();
    }
    try equal(null, s.strips.items[0].launched);
    // It is saved with the song and comes back.
    clips[1].?.then = .{ .after = 4, .first = .any, .second = .stop, .odds = 25 };
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(clips[1].?.then, again.strips.items[0].clips[1].?.then);
}
test "what a voltage recorder has on its tape is saved with the song" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const id = (try s.load(0, .{ .kind = .volt_recorder }, null)).id;
    const tape = s.patch.find(id).?.state.bench.tape().?;
    for (tape, 0..) |*x, i| x.* = @floatFromInt(i % 7);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try std.testing.expectEqualSlices(f32, tape, again.patch.find(id).?.state.bench.tape().?);
}

test "a launched clip takes over at its timing, and the song and the clip keep theirs" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.stop(0);
    s.engine.tempo.store(120, .monotonic);
    const one = Session.Spot{ .strip = 0, .scene = 1 };
    const other = Session.Spot{ .strip = 0, .scene = 2 };
    try s.newClip(one);
    try s.newClip(other);
    s.stopAll();
    var out: [480]@import("../rack/signal.zig").Pair = undefined;
    const run = struct {
        fn go(x: *Session, buffer: []@import("../rack/signal.zig").Pair, blocks: usize) void {
            for (0..blocks) |_| x.engine.render(buffer);
        }
    }.go;
    s.launch(one);
    run(s, &out, 10);
    try std.testing.expect(!s.waits(0));
    // At 120 beats a minute a quarter is 24000 frames, and 4800 of them have gone.
    s.quantize = .quarter;
    s.launch(other);
    run(s, &out, 39);
    try std.testing.expect(s.waits(0));
    run(s, &out, 2);
    try std.testing.expect(!s.waits(0));
    // What a clip says itself goes before what the song says.
    s.at(one).?.at = .off;
    s.launch(one);
    run(s, &out, 1);
    try std.testing.expect(!s.waits(0));
    // A stop goes by the song.
    s.stop(0);
    run(s, &out, 1);
    try std.testing.expect(s.waits(0));
    run(s, &out, 60);
    try std.testing.expect(!s.waits(0));

    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    try std.testing.expectEqual(.quarter, back.quantize);
    try std.testing.expectEqual(.off, back.at(one).?.at);
    try std.testing.expectEqual(.song, back.at(other).?.at);
}

test "the piano roll can be held to the key of the song" {
    const Ui = @import("ui.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const ui = try alloc.create(Ui);
    defer alloc.destroy(ui);
    ui.* = .{ .io = std.testing.io };
    defer ui.deinit(s);
    ui.draw(s);
    s.chords.key = .{ .tonic = 0, .scale = 0 };
    s.chords.home = .{ .tonic = 0, .scale = 0 };
    const spot = Session.Spot{ .strip = 0, .scene = 1 };
    try s.newClip(spot);
    s.open = spot;
    const c = &s.slot().?.clip;
    c.sequencer = false;
    ui.roll.on = true;
    ui.roll.keyed = true;
    try std.testing.expect(c.add(.{ .start = 0, .length = 240, .lane = @intCast(s.lane()), .pitch = 60, .velocity = 100, .marked = true }));
    // In C major one step up from C is D, and from E it is F.
    for ([_]u7{ 62, 64, 65 }) |want| {
        Ui.notes.nudge(ui, s, 0, 1);
        try std.testing.expectEqual(want, c.notes()[0].pitch);
    }
    // An octave stays an octave.
    Ui.notes.nudge(ui, s, 0, 12);
    try std.testing.expectEqual(77, c.notes()[0].pitch);
}

test "marked notes of the other clips in a row move and go along" {
    const Ui = @import("ui.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const ui = try alloc.create(Ui);
    defer alloc.destroy(ui);
    ui.* = .{ .io = std.testing.io };
    defer ui.deinit(s);
    ui.draw(s);
    const strips = [2]usize{ 0, try s.addTrack(.midi) };
    for (strips, [_]u7{ 48, 60 }) |strip, pitch| {
        const spot = Session.Spot{ .strip = strip, .scene = 5 };
        try s.newClip(spot);
        s.open = spot;
        const c = &s.slot().?.clip;
        c.sequencer = false;
        c.count = 0;
        try std.testing.expect(c.add(.{ .start = 240, .length = 240, .lane = @intCast(s.lane()), .pitch = pitch, .velocity = 100, .marked = true }));
    }
    const other = &s.at(.{ .strip = strips[0], .scene = 5 }).?.body.notes.clip;
    ui.roll.on = true;
    // Out of sight they stay where they are.
    Ui.notes.nudge(ui, s, 0, 1);
    try std.testing.expectEqual(48, other.notes()[0].pitch);
    ui.roll.others = true;
    Ui.notes.nudge(ui, s, 0, 2);
    try std.testing.expectEqual(50, other.notes()[0].pitch);
    try std.testing.expectEqual(63, s.slot().?.clip.notes()[0].pitch);
    ui.draw(s);
    // A click on the outline of a note opens its clip, with both notes still marked.
    ui.fine = true;
    s.open.strip = strips[1];
    other.played[0].marked = false;
    Ui.notes.visit(ui, s, strips[0], 0, 100, 100);
    try std.testing.expectEqual(strips[0], s.open.strip);
    try std.testing.expect(other.notes()[0].marked);
    try std.testing.expect(s.at(.{ .strip = strips[1], .scene = 5 }).?.body.notes.clip.notes()[0].marked);
    ui.drag = .none;
    ui.fine = false;
    Ui.notes.eraseAll(ui, s);
    try std.testing.expectEqual(0, other.count);
    try std.testing.expectEqual(0, s.slot().?.clip.count);
    try std.testing.expectEqual(0, s.at(.{ .strip = strips[1], .scene = 5 }).?.body.notes.clip.count);
}

test "linked clips change together, keep their own launch, and stay linked in the file" {
    const Linked = @import("linked.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const spot = Session.Spot{ .strip = 0, .scene = 1 };
    try s.newClip(spot);
    s.open = spot;
    try Linked.duplicate(s, std.testing.io);
    const one = s.at(spot).?;
    const two = s.at(.{ .strip = 0, .scene = 2 }).?;
    try std.testing.expect(one.link != 0 and two.link == one.link);
    try std.testing.expectEqual(2, Linked.count(s, one.link));
    try std.testing.expect(one.body.notes.clip.id != two.body.notes.clip.id);
    two.at = .quarter;
    try std.testing.expect(one.body.notes.clip.add(.{ .start = 0, .length = 240, .lane = 0, .pitch = 67, .velocity = 90 }));
    Linked.sync(s);
    try std.testing.expectEqual(one.body.notes.clip.count, two.body.notes.clip.count);
    try std.testing.expectEqual(67, two.body.notes.clip.notes()[two.body.notes.clip.count - 1].pitch);
    try std.testing.expectEqual(.quarter, two.at);
    // A change of the other one comes back, although the first one is open.
    two.name = .from("Hook");
    Linked.sync(s);
    try std.testing.expectEqualStrings("Hook", one.name.text());

    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    const a = back.at(spot).?;
    const b = back.at(.{ .strip = 0, .scene = 2 }).?;
    try std.testing.expectEqual(one.link, a.link);
    b.name = .from("Verse");
    Linked.sync(back);
    try std.testing.expectEqualStrings("Verse", a.name.text());
    back.open = spot;
    Linked.unlink(back);
    a.name = .from("Alone");
    Linked.sync(back);
    try std.testing.expectEqualStrings("Verse", b.name.text());
}

test "native poly sound bank restores one editable device and plays held notes" {
    const write = std.testing.environ.getAlloc(alloc, "WRITE_POLY") catch |e| switch (e) {
        error.EnvironmentVariableMissing => null,
        else => return e,
    };
    defer if (write) |v| alloc.free(v);
    const samples = try alloc.alloc(Pair, 16000);
    defer alloc.free(samples);
    var count: usize = 0;
    for (std.enums.values(voice.Ready)) |id| {
        const role = voice.programRole(id) orelse continue;
        const patch = voice.about(id);
        errdefer std.debug.print("program {s}\n", .{patch.name});
        const s = try Session.blank(alloc, 48000);
        defer s.destroy();
        s.out = try s.put(.out, 0, 0);
        const i = try s.addTrack(.midi);
        const m = try s.load(i, .{ .ready = id }, null);
        try s.newClip(.{ .strip = i, .scene = 0 });
        s.opened().?.name = .from(patch.name);
        s.pick(i);
        try expect(m.state == .poly_keys);
        try equal(role == .arp, m.get(46) != 0);
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const copy = try Project.read(alloc, ([_]f64{ 44100, 48000, 96000 })[count % 3], text);
        defer copy.destroy();
        var room: [Session.longest]u32 = undefined;
        const ids = copy.instrument(i, &room);
        try equal(1, ids.len);
        const loaded = copy.patch.find(ids[0]).?;
        try equal(m.kind, loaded.kind);
        for (0..m.about.params.len) |j| try equal(m.get(j), loaded.get(j));
        for ([_]u7{ 48, 55, 59, 64 }) |pitch| try expect(copy.engine.inbox.push(.{ .time = 0, .pitch = pitch, .velocity = 105, .on = true }));
        copy.engine.render(samples);
        var peak: f32 = 0;
        for (samples) |frame| {
            try expect(std.math.isFinite(frame[0]) and std.math.isFinite(frame[1]));
            peak = @max(peak, @reduce(.Max, @abs(frame)));
        }
        try expect(peak > 0.0001 and peak < 1);
        if (write) |v| if (std.mem.eql(u8, v, "1") or (std.mem.eql(u8, v, "helix") and m.kind == .helix_f8) or (std.mem.eql(u8, v, "struck") and (m.kind == .keys or m.kind == .mallet))) {
            const path = try std.fmt.allocPrint(alloc, "Instruments/Poly/{s}/Sounds/{s}.symbiosis", .{ if (m.kind == .keys) "Keys" else if (m.kind == .mallet) "Mallet" else if (m.kind == .helix_f8) "Helix" else if (m.kind == .artemis) "Artemis" else if (m.kind == .octavia) "Octavia" else if (m.kind == .traveler) "Traveler" else if (m.kind == .leto) "LETO" else "CERES", patch.name });
            defer alloc.free(path);
            try Project.save(std.testing.io, alloc, path, text);
        };
        count += 1;
    }
    try equal(64, count);
}

test "native poly assignment preserves keys and arpeggiates by pitch across blocks" {
    for ([_]Module.Kind{ .traveler, .leto, .ceres }) |kind| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        const m = try s.load(0, .{ .kind = kind }, null);
        const x = m.state.poly_keys;
        var frames: [257]Pair = undefined;
        for ([_]u7{ 67, 48, 62, 55, 71, 76, 80, 84 }) |pitch| try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = pitch, .velocity = 110 }));
        s.engine.render(&frames);
        for ([_]usize{ 8, 4, 4, 1, 1, 1, 8 }, [_]usize{ 8, 4, 8, 4, 1, 8, 8 }, 0..) |poly, used, j| {
            m.set(1, @intCast(j % 6));
            s.engine.render(&frames);
            try equal(poly, x.poly);
            try equal(used, x.used);
            const display = x.display.load(.monotonic);
            for (0..8) |card| try equal(card < used, (display >> @intCast(card * 8)) & 255 != 0);
            for (x.cards[0..used]) |card| try expect(card.held);
        }
        m.set(46, 1);
        m.set(47, 2);
        s.engine.render(&frames);
        try equal(48, x.keys.list[1].note.?.pitch);
        try expect(x.cards[1].held and !x.cards[0].held);
        for (0..50) |_| {
            s.engine.render(&frames);
            if (x.step == 1) break;
        }
        try equal(1, x.step);
        try expect(x.cards[3].held and !x.cards[1].held);
        for ([_]u7{ 67, 48, 62, 55, 71, 76, 80, 84 }) |pitch| try expect(s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = pitch }));
        for (0..200) |_| s.engine.render(&frames);
        try equal(0, x.keys.count);
        try equal(0, x.display.load(.monotonic));
        for (frames) |frame| try expect(@reduce(.Max, @abs(frame)) < 0.0001);
    }
}

test "Octavia allocates sixteen cards and recalls held notes across budgets" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.load(0, .{ .kind = .octavia }, null);
    const x = m.state.poly_keys;
    var frames: [256]Pair = undefined;
    for (0..16) |n| try expect(s.engine.inbox.push(.{ .time = 0, .pitch = @intCast(48 + n), .velocity = 104, .on = true }));
    for ([_]i32{ 16, 6, 16, 16 }, [_]i32{ 0, 0, 2, 0 }, [_]usize{ 16, 6, 8, 16 }) |budget, mode, notes| {
        m.set(0, budget);
        m.set(1, mode);
        s.engine.render(&frames);
        try equal(notes, x.poly);
        try equal(@as(usize, @intCast(budget)), x.used);
        for (x.cards[0..x.used]) |card| try expect(card.held);
        try equal(budget > 8, x.upper.load(.monotonic) != 0);
    }
    for (0..16) |n| try expect(s.engine.inbox.push(.{ .time = 0, .pitch = @intCast(48 + n), .velocity = 0, .on = false }));
    s.engine.render(&frames);
    try equal(0, x.display.load(.monotonic) | x.upper.load(.monotonic));
}
test "native poly catalog projects open as editable instruments" {
    const catalog = @import("../instruments/poly/catalog.zig");
    const write = std.testing.environ.getAlloc(alloc, "WRITE_POLY") catch |e| switch (e) {
        error.EnvironmentVariableMissing => null,
        else => return e,
    };
    defer if (write) |v| alloc.free(v);
    for (std.enums.values(Module.Kind)) |kind| {
        const info = catalog.get(kind) orelse continue;
        try expect(info.osc.len > 0 and info.voices.len > 0 and info.notes.len > 0);
        const s = try Session.blank(alloc, 48000);
        defer s.destroy();
        s.out = try s.put(.out, 0, 0);
        const i = try s.addTrack(.midi);
        const m = try s.load(i, .{ .kind = kind }, null);
        if (m.state == .poly_keys) continue;
        try s.newClip(.{ .strip = i, .scene = 0 });
        s.opened().?.name = .from(m.about.name);
        s.pick(i);
        const data = try Project.write(alloc, s);
        defer alloc.free(data);
        const copy = try Project.read(alloc, 44100, data);
        defer copy.destroy();
        var room: [Session.longest]u32 = undefined;
        const ids = copy.instrument(i, &room);
        try equal(1, ids.len);
        try equal(kind, copy.patch.find(ids[0]).?.kind);
        if (write) |v| if (std.mem.eql(u8, v, "1")) {
            const path = try std.fmt.allocPrint(alloc, "Instruments/Poly/Keyboards/{s}.symbiosis", .{m.about.name});
            defer alloc.free(path);
            try Project.save(std.testing.io, alloc, path, data);
        };
    }
}

test "native poly collections retain their complete instrument when opened from disk" {
    const write = std.testing.environ.getAlloc(alloc, "WRITE_POLY") catch |e| switch (e) {
        error.EnvironmentVariableMissing => null,
        else => return e,
    };
    defer if (write) |v| alloc.free(v);
    for (std.enums.values(voice.Ready)) |k| {
        if (@import("ui/browser.zig").instrumentGroup(k) != .poly) continue;
        const patch = voice.about(k);
        try expect(@import("../instruments/poly/catalog.zig").design(k) != null);
        errdefer std.debug.print("collection {s}\n", .{patch.name});
        const s = try Session.blank(alloc, 48000);
        defer s.destroy();
        s.out = try s.put(.out, 0, 0);
        const i = try s.addTrack(.midi);
        _ = try s.load(i, .{ .ready = k }, null);
        try s.newClip(.{ .strip = i, .scene = 0 });
        s.opened().?.name = .from(patch.name);
        s.pick(i);
        const data = try Project.write(alloc, s);
        defer alloc.free(data);
        const copy = try Project.read(alloc, 44100, data);
        defer copy.destroy();
        try equal(k, copy.strips.items[i].made.?.ready);
        var room: [Session.longest]u32 = undefined;
        const ids = copy.instrument(i, &room);
        try equal(patch.patch.parts.len, ids.len);
        for (ids) |id| {
            if (@import("ui/poly_vintage.zig").supports(copy.patch.find(id).?.kind)) break;
        } else return error.NoExpansion;
        if (write) |v| if (std.mem.eql(u8, v, "1")) {
            const path = try std.fmt.allocPrint(alloc, "Instruments/Poly/Ensembles/{s}.symbiosis", .{patch.name});
            defer alloc.free(path);
            try Project.save(std.testing.io, alloc, path, data);
        };
    }
}

test "native poly Keys, Mallet and Helix F8 sustain all sixteen cards through live control changes" {
    for ([_]Module.Kind{ .keys, .mallet, .helix_f8 }) |kind| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        const m = try s.load(0, .{ .kind = kind }, null);
        const x = m.state.poly_keys;
        var frames: [513]Pair = undefined;
        try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = 64, .value = 1 } }));
        for (0..16) |i| try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = @intCast(40 + 2 * i), .velocity = @intCast(67 + 4 * i) }));
        s.engine.render(&frames);
        try equal(16, x.poly);
        for (0..16) |i| try expect(s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = @intCast(40 + 2 * i), .velocity = 0 }));
        for (0..8) |style| {
            if (kind == .helix_f8) {
                try expect(m.setNamed("ENGINE", @intCast(style)));
                try expect(m.setNamed("MORPH", @intCast(style * 14)));
            } else try expect(m.setNamed("FILTER", @intCast(style)));
            s.engine.render(&frames);
            for (&x.cards) |*card| try expect(card.held);
            var peak: f32 = 0;
            for (frames) |sample| {
                try expect(std.math.isFinite(sample[0]) and std.math.isFinite(sample[1]));
                peak = @max(peak, @reduce(.Max, @abs(sample)));
            }
            try expect(peak > 0.00001 and peak < 1);
        }
        try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = 64, .value = 0 } }));
        s.engine.render(&frames);
        try equal(0, x.display.load(.monotonic) | x.upper.load(.monotonic));
    }
}
