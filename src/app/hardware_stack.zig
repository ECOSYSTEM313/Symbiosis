//! External instruments share the MIDI track's final note stream and feed
//! its first effect. Empty slots consume no rack nodes or audio-thread work.
const std = @import("std");
const Session = @import("session.zig");
const Chain = @import("chain.zig");
const Module = @import("../rack/module.zig");

pub const count = 3;
pub const Layers = [count]?*Module;

fn slots(s: *const Session, channel: *Module) Layers {
    var result: Layers = @splat(null);
    for (s.patch.modules.items) |m| {
        if (m.kind != .pigeon) continue;
        const p = m.state.pigeon;
        if (p.channel == channel) result[p.layer - 1] = m;
    }
    return result;
}

pub fn layers(s: *const Session, i: usize) Layers {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return @splat(null);
    return slots(s, s.strips.items[i].channel);
}

/// Called before a new graph is published. Track copies, device-chain
/// presets and imported tracks each acquire their own channel's controls.
pub fn bind(s: *const Session, m: *Module, track: *const Module, channel: *Module) !void {
    if (m.kind != .pigeon or m.state.pigeon.layer == 0) return;
    const p = m.state.pigeon;
    if (track.kind != .track or channel.kind != .channel or p.channel != null or slots(s, channel)[p.layer - 1] != null) return error.NotAProject;
    p.attach(channel);
}

pub fn restore(s: *Session) !void {
    for (s.patch.modules.items) |m| {
        if (m.kind != .pigeon or m.state.pigeon.layer == 0) continue;
        const i = s.stripOf(m.id) orelse return error.NotAProject;
        const x = &s.strips.items[i];
        try bind(s, m, x.module, x.channel);
    }
}

fn check(s: *const Session, i: usize, k: usize) !void {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi or s.strips.items[i].under != 0) return error.NeedsMidi;
    if (k >= count) return error.NoSuchPort;
}

/// Add both cables atomically. A later insert or MIDI effect will pick up
/// all branches because they are ordinary members of the channel's patch.
pub fn add(s: *Session, i: usize, k: usize) !*Module {
    try check(s, i, k);
    if (layers(s, i)[k] != null) return error.AlreadyConnected;
    if (s.headroom.full) return error.AudioBusy;
    const x = &s.strips.items[i];
    const from = Chain.source(s, i);
    const to = s.head(i);
    const row = for (s.places.items) |place| {
        if (place.id == x.module.id) break place.row;
    } else return error.Gone;
    const m = try s.put(.pigeon, row, x.module.id);
    errdefer s.drop(m.id);
    m.state.pigeon.layer = @intCast(k + 1);
    m.state.pigeon.attach(x.channel);
    try s.patch.connect(from, from.mouth(), m, 0);
    try s.patch.connect(m, 0, to, 0);
    try s.engine.publish(&s.patch);
    s.moveModule(m.id, row, to.id);
    s.attend();
    return m;
}

pub fn remove(s: *Session, i: usize, k: usize) !void {
    try check(s, i, k);
    const m = layers(s, i)[k] orelse return error.Gone;
    try s.removeModule(m.id);
}

const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const Project = @import("project.zig");
const sig = @import("../rack/signal.zig");

fn sent(s: *Session, on: bool, expected: u8, pitch: u7) !void {
    var out: [256]sig.Pair = undefined;
    s.engine.render(&out);
    var found: u8 = 0;
    while (s.engine.outbox.pop()) |m| {
        try expect(m.to >= 1 and m.to <= 3);
        const mask = @as(u8, 1) << @intCast(m.to - 1);
        try expect(found & mask == 0);
        found |= mask;
        try equal([3]u8{ (if (on) @as(u8, 0x90) else 0x80) | m.to, pitch, if (on) 100 else 64 }, m.message);
    }
    try equal(expected, found);
}

test "hardware stack splits live MIDI, releases held notes on mute, solo, unplug and removal" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    _ = try s.load(0, .{ .kind = .sh101 }, null);
    const other = try s.addTrack(.audio);
    try std.testing.expectError(error.NeedsMidi, add(s, other, 0));
    s.pick(0);
    for ([_][]const u8{ "Keys", "Pad", "Bass" }, 0..) |name, k| {
        const m = try add(s, 0, k);
        m.set(0, @intCast(k + 1));
        s.goals[k + 1] = .from(name);
        m.state.pigeon.name = s.goals[k + 1];
    }
    try std.testing.expectError(error.AlreadyConnected, add(s, 0, 1));
    try std.testing.expectError(error.NoSuchPort, add(s, 0, count));
    try equal(0b1110, Session.Pigeons.tend(s));
    try sent(s, false, 0, 60);
    try expect(s.engine.typed.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 100 }));
    try sent(s, true, 7, 60);
    layers(s, 0)[1].?.set(7, 1);
    try sent(s, false, 2, 60);
    s.goals[1] = .{};
    _ = Session.Pigeons.tend(s);
    try sent(s, false, 1, 60);
    try remove(s, 0, 2);
    try sent(s, false, 4, 60);
    layers(s, 0)[1].?.set(7, 0);
    try expect(s.engine.typed.push(.{ .time = 0, .on = false, .pitch = 60, .velocity = 0 }));
    try sent(s, false, 0, 60);
    try expect(s.engine.typed.push(.{ .time = 0, .on = true, .pitch = 62, .velocity = 100 }));
    try sent(s, true, 2, 62);
    s.strips.items[other].channel.set(3, 1);
    s.balance();
    try sent(s, false, 2, 62);
    s.strips.items[other].channel.set(3, 0);
    s.balance();
    try expect(s.engine.typed.push(.{ .time = 0, .on = true, .pitch = 65, .velocity = 100 }));
    try sent(s, true, 2, 65);
    s.strips.items[0].channel.set(2, 1);
    try sent(s, false, 2, 65);
}

test "hardware stack mixes three independent mono and stereo returns through the same fader" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.out.set(0, 100);
    const i = try s.addTrack(.midi);
    const a = try add(s, i, 0);
    const b = try add(s, i, 1);
    const c = try add(s, i, 2);
    try expect(!s.listens());
    a.set(1, 1 + Module.wayFor(0, 0));
    b.set(1, 1 + Module.wayFor(254, 255));
    c.set(1, 1 + Module.wayFor(255, 255));
    try expect(s.listens());
    a.set(6, -100);
    c.set(6, 100);
    try equal(384, c.get(1));
    var out: [256]sig.Pair = undefined;
    const input = try alloc.alloc(f32, sig.inputs * out.len);
    defer alloc.free(input);
    @memset(input, 0);
    for (0..out.len) |frame| {
        const block = input[frame * sig.inputs ..];
        block[0] = 0.1;
        block[254] = 0.2;
        block[255] = 0.25;
    }
    for (0..4) |_| s.engine.renderDuplex(&out, input, sig.inputs);
    try std.testing.expectApproxEqAbs(@as(f32, 0.3), out[255][0], 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), out[255][1], 0.001);
    b.set(7, 1);
    for (0..24) |_| s.engine.renderDuplex(&out, input, sig.inputs);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), out[255][0], 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), out[255][1], 0.001);
    s.strips.items[i].channel.set(0, 50);
    for (0..24) |_| s.engine.renderDuplex(&out, input, sig.inputs);
    try std.testing.expectApproxEqAbs(@as(f32, 0.05), out[255][0], 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.125), out[255][1], 0.001);
}

test "hardware stack mirrors drum and dedicated lanes without changing clip defaults" {
    const Track = @import("../rack/track.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .kind = .drums }, null);
    _ = try add(s, i, 0);
    try s.newClip(.{ .strip = i, .scene = 0 });
    try equal(0b0111, s.slot().?.clip.silent);
    try equal(Track.drum_lane, s.strip().keys);
    try expect(s.roleFor(i, 0) == .drums);

    const local = try s.load(i, .{ .kind = .sh101 }, null);
    const from = s.strip().module.id;
    s.patch.disconnect(.{ .from = from, .output = Track.all, .to = local.id, .input = 0 });
    try s.connect(.{ .from = from, .output = Track.first_lane + 1, .to = local.id, .input = 0 });
    try equal(1, s.outputLane(i, 2));
}

test "hardware stack plays the keyboard alone and honors a manual lane patch" {
    const Track = @import("../rack/track.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const part = try add(s, i, 0);
    try equal(0b1000, s.unheard(i));
    try equal(2, s.outputLane(i, 2));
    part.set(0, 1);
    s.goals[1] = .from("External");
    part.state.pigeon.name = s.goals[1];
    _ = Session.Pigeons.tend(s);
    try sent(s, false, 0, 60);
    try expect(s.engine.typed.push(.{ .time = 0, .on = true, .pitch = 60, .velocity = 100 }));
    try sent(s, true, 1, 60);
    try expect(s.engine.typed.push(.{ .time = 0, .on = false, .pitch = 60, .velocity = 0 }));
    try sent(s, false, 1, 60);

    const from = s.strip().module.id;
    s.patch.disconnect(.{ .from = from, .output = Track.all, .to = part.id, .input = 0 });
    try s.connect(.{ .from = from, .output = Track.first_lane + Track.drum_lane, .to = part.id, .input = 0 });
    try equal(0b0111, s.unheard(i));
    try equal(Track.drum_lane, s.strip().keys);
}

test "hardware stack survives instrument changes, inserts, undo, copying and project reload" {
    const fake = @import("../rack/plugin/fake.zig");
    try fake.reset();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const local = try s.load(i, .{ .plugin = &fake.entry(.clap, .instrument) }, null);
    const a = try add(s, i, 2);
    var room: [Session.longest]u32 = undefined;
    try std.testing.expectEqualSlices(u32, &.{local.id}, s.instrument(i, &room));
    const replace = try s.load(i, .{ .kind = .sh101 }, null);
    try std.testing.expectEqualSlices(u32, &.{replace.id}, s.instrument(i, &room));
    const before = try s.load(i, .{ .kind = .pitch }, null);
    const after = try s.load(i, .{ .kind = .eq3 }, null);
    const b = try add(s, i, 0);
    for ([_]*Module{ a, b, replace }) |m| {
        var hits: u32 = 0;
        for (s.patch.cables.items) |c| {
            if (c.from == before.id and c.to == m.id) hits += 1;
            if (c.from == m.id and c.to == after.id) hits += 1;
        }
        try equal(2, hits);
    }
    a.state.pigeon.name = .from("Blue");
    a.set(1, 384);
    a.set(6, 32);
    b.set(7, 1);
    try s.history.mark(s);
    s.headroom.full = true;
    try std.testing.expectError(error.AudioBusy, add(s, i, 1));
    try remove(s, i, 0);
    s.headroom.full = false;
    try s.history.mark(s);
    try expect(layers(s, i)[0] == null and layers(s, i)[2] == a);
    try expect(try s.history.undo(s));
    try expect(layers(s, i)[0] == b and layers(s, i)[2] == a);
    const preset = try Project.writePreset(alloc, s, a.id);
    defer alloc.free(preset);
    try expect(std.mem.startsWith(u8, preset, "{\"symbiosis_preset\":2,"));
    _ = try Project.takePreset(alloc, s, b.id, preset);
    try expect(layers(s, i)[0] != null and layers(s, i)[2] == a);
    const chain = try Project.writeChain(alloc, s, a.id);
    defer alloc.free(chain);
    try expect(std.mem.startsWith(u8, chain, "{\"symbiosis_chain\":3,"));
    _ = try Project.takeChain(alloc, s, chain, "Blue chain");
    try Project.copyTrack(alloc, s, i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const song = try Project.read(alloc, 48000, text);
    defer song.destroy();
    try equal(4, song.strips.items.len);
    for (i..4) |k| {
        const set = layers(song, k);
        try expect(set[0] != null and set[1] == null and set[2] != null);
        try expect(set[2].?.state.pigeon.channel == song.strips.items[k].channel);
        try std.testing.expectEqualStrings("Blue", set[2].?.state.pigeon.name.text());
        try equal(384, set[2].?.get(1));
        try equal(32, set[2].?.get(6));
    }
    const bad = try alloc.dupe(u8, text);
    defer alloc.free(bad);
    const needle = "\"layer\":3";
    const n = std.mem.find(u8, bad, needle) orelse return error.NoLayer;
    bad[n + needle.len - 1] = '1';
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, bad));
    try song.removeStrip(i);
    try expect(layers(song, i)[0] != null);
}

test "hardware stack and ordinary external instrument remain independent, including import and freeze" {
    const Luggage = @import("luggage.zig");
    const Freeze = @import("freeze.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const local = try s.load(i, .{ .kind = .pigeon }, null);
    local.state.pigeon.name = .from("Primary");
    local.set(0, 7);
    const part = try add(s, i, 1);
    part.state.pigeon.name = .from("Secondary");
    part.set(0, 3);
    var ids: [Session.longest]u32 = undefined;
    try std.testing.expectEqualSlices(u32, &.{local.id}, s.instrument(i, &ids));
    try expect(layers(s, i)[1] == part and layers(s, i)[0] == null);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const taken = try Luggage.take(alloc, s, text, &.{}, i);
    const k = taken.first;
    const imported = layers(s, k)[1].?;
    const copied = s.patch.find(s.instrument(k, &ids)[0]).?;
    try expect(imported != part and copied != local);
    try equal(3, imported.get(0));
    try equal(7, copied.get(0));
    try expect(imported.state.pigeon.channel == s.strips.items[k].channel);
    try expect(copied.state.pigeon.channel == null);
    try s.unload(k);
    try expect(s.instrument(k, &ids).len == 0 and layers(s, k)[1] == imported);
    try std.testing.expectError(error.FreezeOutside, Freeze.check(s, k));
    try remove(s, k, 1);
    try Freeze.check(s, k);
    try expect(layers(s, i)[1] == part);
}
