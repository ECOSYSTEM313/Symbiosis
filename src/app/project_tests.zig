const std = @import("std");
const Session = @import("session.zig");
const Timeline = Session.Timeline;
const Tempo = @import("../rack/tempo.zig");
const Project = @import("project.zig");
const Compare = @import("compare.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const text = std.testing.expectEqualStrings;

test "only songs with tempo ramps require version 19, including offline copies" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    Timeline.setTempo(s, 0, 120);
    _ = try Timeline.addTempo(s, 960, 80);
    _ = try Timeline.addTempo(s, 1920, 99.5);
    _ = try Timeline.addTempo(s, 3840, 180);
    const old = try Project.write(alloc, s);
    defer alloc.free(old);
    try expect(std.mem.startsWith(u8, old, "{\"symbiosis\":9,"));
    try expect(std.mem.find(u8, old, "\"ramp\"") == null);
    const step = try Project.read(alloc, 48000, old);
    defer step.destroy();
    try equal(120, Timeline.bpmAt(step, 480));
    const hash = try Project.essence(alloc, step);

    Timeline.setRamp(step, 1, true);
    Timeline.setRamp(step, 3, true);
    const saved = try Project.write(alloc, step);
    defer alloc.free(saved);
    try expect(std.mem.startsWith(u8, saved, "{\"symbiosis\":19,"));
    try expect(std.mem.find(u8, saved, "\"tempos\":[{\"at\":960,\"bpm\":80,\"ramp\":true},{\"at\":1920,\"bpm\":99.5},{\"at\":3840,\"bpm\":180,\"ramp\":true}]") != null);
    try expect(hash != try Project.essence(alloc, step));
    const reopened = try Project.read(alloc, 48000, saved);
    defer reopened.destroy();
    const offline = try Project.fork(alloc, reopened, 44100);
    defer offline.destroy();
    for ([_]*Session{ reopened, offline }) |copy| {
        try equal(100, Timeline.bpmAt(copy, 480));
        try equal(80, Timeline.bpmAt(copy, 1440));
        try equal(139.75, Timeline.bpmAt(copy, 2880));
        try std.testing.expectEqualSlices(Tempo.Step, step.time.tempos.items, copy.engine.course().steps);
    }
    Timeline.setRamp(reopened, 1, false);
    Timeline.setRamp(reopened, 3, false);
    const again = try Project.write(alloc, reopened);
    defer alloc.free(again);
    try text(old, again);
}

test "tempo ramp shapes survive edits, undo, redo and version comparisons" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    Timeline.setTempo(s, 0, 120);
    _ = try Timeline.addTempo(s, Timeline.bar, 60);
    try s.history.mark(s);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const before = try Compare.read(a, try Project.sketch(a, s));
    Timeline.setRamp(s, 1, true);
    const after = try Compare.read(a, try Project.sketch(a, s));
    const up = try Compare.compare(a, &before, &after);
    try text("Tempo changes", up.brief);
    try equal(1, up.lines.len);
    try text("Tempo ramps to 60 BPM at bar 2", up.lines[0].text);
    const down = try Compare.compare(a, &after, &before);
    try equal(1, down.lines.len);
    try text("Tempo steps to 60 BPM at bar 2", down.lines[0].text);
    try expect(try s.history.undo(s));
    try equal(120, Timeline.bpmAt(s, Timeline.bar / 2));
    try expect(try s.history.redo(s));
    try equal(90, Timeline.bpmAt(s, Timeline.bar / 2));
}

test "unordered tempo ramps load literally and duplicate ticks keep the last point" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    Timeline.setTempo(s, 0, 120);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var file = try Project.gather(a, s, 0, null);
    file.symbiosis = 19;
    file.timeline.?.tempos = &.{
        .{ .at = 2880, .bpm = 160, .ramp = true },
        .{ .at = 960, .bpm = 80 },
        .{ .at = 1920, .bpm = 120, .ramp = true },
        .{ .at = 1920, .bpm = 100 },
        .{ .at = 0, .bpm = 170, .ramp = true },
    };
    const copy = try Project.read(alloc, 48000, try std.json.Stringify.valueAlloc(a, file, .{}));
    defer copy.destroy();
    try equal(3, copy.time.tempos.items.len);
    try equal(120, Timeline.bpmAt(copy, 480));
    try equal(80, Timeline.bpmAt(copy, 1440));
    try equal(130, Timeline.bpmAt(copy, 2400));
}

const Module = @import("../rack/module.zig");
const Curves = @import("../rack/curves.zig");
const Luggage = @import("luggage.zig");

test "legacy Hush cut recalls the value, automation, controller and mix memory" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.load(0, .{ .kind = .denoiser }, null);
    const k = Curves.Knob{ .id = m.id, .index = @intCast(m.settingIndex("CUT DB").?) };
    m.set(k.index, 26);
    try Session.Mix.capture(s, 0);
    m.set(k.index, 9);
    const lane = s.time.lanes.place(k, false).?;
    try expect(s.time.lanes.put(lane, &.{.{ .at = 0, .value = 6144, .wheel = lane }}));
    const target = Session.Remote.Target{ .setting = .{ .id = k.id, .index = k.index } };
    _ = try s.remote.join(alloc, .{ .number = 21 }, target, .knob);
    const saved = try Project.write(a, s);
    const legacy = try std.mem.replaceOwned(u8, a, saved, "CUT DB", "REDUCE DB");
    const restored = try Project.read(alloc, 48000, legacy);
    defer restored.destroy();
    const next = try Project.write(a, restored);
    try expect(std.mem.find(u8, next, "REDUCE DB") == null);
    const reopened = try Project.read(alloc, 48000, next);
    defer reopened.destroy();
    for ([_]*Session{ restored, reopened }) |copy| {
        try equal(9, copy.patch.find(k.id).?.get(k.index));
        try equal(6144, copy.time.lanes.of(copy.time.lanes.lookup(k).?)[0].value);
        try equal(21, copy.remote.find(target).?.from.number);
        for (copy.mix.scenes[0].items) |v| {
            if (v.id == k.id and v.index == k.index) {
                try equal(26, v.value);
                break;
            }
        } else return error.MissingSetting;
    }
}

/// Simulate the same automation data saved before the division menus grew.
fn oldDivisions(a: std.mem.Allocator, saved: []const u8) ![]const u8 {
    var old = saved;
    inline for (.{ 7, 8, 9, 17, 18 }) |max| {
        const tag = std.fmt.comptimePrint(",\"choice_max\":{d}", .{max});
        if (std.mem.find(u8, old, tag) != null) old = try std.mem.replaceOwned(u8, a, old, tag, "");
    }
    try expect(std.mem.find(u8, old, "choice_max") == null);
    return old;
}

test "long divisions preserve legacy clip, block and song automation, macro ranges and version copies" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const arp = try s.load(0, .{ .kind = .arpeggiator }, null);
    const bank = try s.load(0, .{ .kind = .macros }, null);
    const key = Curves.Knob{ .id = arp.id, .index = 1 };
    arp.set(key.index, 10);
    try s.patch.lead(.{ .from = bank.id, .macro = 1, .to = arp.id, .index = key.index, .low = 1, .high = 0.25, .bend = -0.5 });
    const spot = Session.Spot{ .strip = 0, .scene = 3 };
    try s.newClip(spot);
    const slot = s.at(spot).?;
    for ([_]*Curves{ slot.curves(), &s.time.lanes }) |c| {
        const w = c.place(key, true).?;
        try expect(c.put(w, &.{ .{ .at = 0, .value = 2048, .wheel = w }, .{ .at = 960, .value = 8192, .wheel = w } }));
    }
    _ = try Timeline.add(s, 0, 0, slot, Timeline.bar);
    const saved = try Project.write(a, s);
    const recovered = try Project.read(alloc, 48000, try oldDivisions(a, saved));
    defer recovered.destroy();
    const next = try Project.write(a, recovered);
    const reopened = try Project.read(alloc, 48000, next);
    defer reopened.destroy();
    const offline = try Project.fork(alloc, recovered, 44100);
    defer offline.destroy();
    for ([_]*Session{ recovered, reopened, offline }) |copy| {
        const m = copy.patch.find(arp.id).?;
        try equal(10, m.get(key.index));
        const link = copy.patch.leader(arp.id, key.index).?;
        try equal(@as(f32, 14.0 / 17.0), link.low);
        try equal(@as(f32, 3.5 / 17.0), link.high);
        try equal(-0.5, link.bend);
        const block = &copy.strips.items[0].line.items[0].leaf.slot;
        for ([_]*const Curves{ copy.at(spot).?.lanes(), block.lanes(), &copy.time.lanes }) |c| {
            const lane = c.of(c.lookup(key).?);
            try equal(2, lane.len);
            try equal(4, m.valueAt(key.index, Curves.shareOf(@floatFromInt(lane[0].value))));
            try equal(14, m.valueAt(key.index, Curves.shareOf(@floatFromInt(lane[1].value))));
        }
    }
    try equal(try Project.essence(alloc, recovered), try Project.essence(alloc, reopened));

    // Track import remaps the module IDs. Chain presets use the same link data.
    const dest = try Session.create(alloc, 48000);
    defer dest.destroy();
    _ = try Luggage.take(alloc, dest, try oldDivisions(a, try Luggage.write(a, s, Session.bit(0))), &.{}, null);
    const imported = dest.patch.reins.items[0];
    try equal(@as(f32, 14.0 / 17.0), imported.low);
    const lane = dest.at(.{ .strip = 1, .scene = 3 }).?.lanes();
    try equal(Curves.valueOf(14.0 / 17.0), lane.of(lane.lookup(.{ .id = imported.to, .index = imported.index }).?)[1].value);
    const chain = try Project.writeChain(a, s, bank.id);
    _ = try Project.takeChain(alloc, dest, try oldDivisions(a, chain), "Old");
    _ = try Project.takeChain(alloc, dest, chain, "New");
    try equal(@as(f32, 14.0 / 17.0), dest.patch.reins.items[1].low);
    try equal(1, dest.patch.reins.items[2].low);
}

test "long divisions preserve MIDI map endpoints and raw menu settings on affected devices only" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const cases = [_]struct { Module.Kind, []const u8, i32, i32 }{
        .{ .arpeggiator, "RATE", 14, 17 },
        .{ .euclid, "RATE", 14, 17 },
        .{ .ratchet, "SPAN", 14, 17 },
        .{ .note_length, "SYNC", 15, 18 },
        .{ .note_echo, "SYNC", 15, 18 },
        .{ .cicada, "SYNC", 6, 9 },
        .{ .dandelion, "SYNC", 6, 9 },
        .{ .crossroads, "STEP BY", 6, 9 },
        .{ .universal_lfo, "SYNC", 6, 9 },
        .{ .gravity_seq, "CLOCK", 6, 9 },
        .{ .grain, "Grid", 3, 8 },
        .{ .grain, "Trigger", 4, 8 },
        .{ .grain, "RND clock", 3, 7 },
        .{ .grain, "CV clock", 3, 7 },
        .{ .quad_phase_lfo, "SYNC", 8, 8 },
        .{ .model_d, "SYNC", 2, 2 },
    };
    for (cases, 0..) |entry, n| {
        const m = try s.put(entry[0], 0, s.strip().module.id);
        const i = for (m.about.params, 0..) |p, k| {
            if (std.mem.eql(u8, p.name, entry[1])) break k;
        } else return error.MissingSetting;
        try equal(entry[3], m.about.params[i].max);
        m.set(i, entry[2]);
        const link = try s.remote.join(alloc, .{ .number = @intCast(n) }, .{ .setting = .{ .id = m.id, .index = @intCast(i) } }, .choice);
        link.low = 0.25;
    }
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const saved = try Project.write(a, s);
    const old = try Project.read(alloc, 48000, try oldDivisions(a, saved));
    defer old.destroy();
    const current = try Project.read(alloc, 48000, saved);
    defer current.destroy();
    for (cases, s.remote.links.items) |entry, expected| {
        const k = expected.to.setting;
        const m = old.patch.find(k.id).?;
        try equal(entry[2], m.get(k.index));
        const link = old.remote.find(expected.to).?;
        try equal(@as(f32, @floatFromInt(entry[2])), m.valueAt(k.index, link.high));
        try equal(0.25 * link.high, link.low);
        try equal(1, current.remote.find(expected.to).?.high);
    }
}

const Cable = @import("../rack/patch.zig").Cable;

fn cableTo(s: *const Session, source: u32, output: u8) !Cable {
    for (s.patch.cables.items) |c| if (c.from == source and c.output == output) return c;
    return error.MissingCable;
}

fn checkVoltageGarden(s: *Session) !void {
    const voice = @import("voice.zig");
    const sig = @import("../rack/signal.zig");
    const Route = struct { u8, Module.Kind, []const u8 };
    const bass = [_]Route{ .{ 0, .diode_ladder, "Cutoff" }, .{ 2, .discrete_vco, "Shape" } };
    const poly = [_]Route{ .{ 0, .ir3109, "Cutoff" }, .{ 1, .cem3360, "Pan" }, .{ 2, .cem3360, "Pan" }, .{ 3, .ir3109, "Cutoff" } };
    try equal(2, s.strips.items.len);
    for ([_]voice.Ready{ .slide_m3, .drift_v8 }, [_]Module.Kind{ .shift_r8, .fan_q7 }, [_]Module.Kind{ .echo, .twin_delay }, 0..) |preset, helper, effect, i| {
        s.show(.{ .strip = i, .scene = 0 });
        try equal(preset, s.strip().made.?.ready);
        try equal(0, s.slot().?.clip.count);
        try expect(!s.slot().?.clip.sequencer);
        var room: [Session.longest]u32 = undefined;
        const parts = s.instrument(i, &room);
        var kinds: [Session.longest]Module.Kind = undefined;
        for (parts, 0..) |id, k| kinds[k] = s.patch.find(id).?.kind;
        try expect(voice.about(preset).patch.within(kinds[0..parts.len]));
        const cv = parts[std.mem.findScalar(Module.Kind, kinds[0..parts.len], helper) orelse return error.MissingModulator];
        const inlet: u8 = if (helper == .shift_r8) 0 else 1; // In on Shift, Spread on Fan.
        for (s.patch.cables.items) |c| {
            if (c.to == cv and !c.muted and c.input == inlet and s.patch.find(c.from).?.kind == .lfo) break;
        } else return error.MissingLfo;
        const routes: []const Route = if (helper == .shift_r8) &bass else &poly;
        for (routes) |route| {
            const wire = try cableTo(s, cv, route[0]);
            const dest = s.patch.find(wire.to).?;
            try expect(!wire.muted and std.mem.findScalar(u32, parts, dest.id) != null);
            try equal(route[1], dest.kind);
            try text(route[2], dest.jackName(false, wire.input));
        }
        const chain = s.chain(i, &room);
        try equal(1, chain.len);
        try equal(effect, s.patch.find(chain[0]).?.kind);
        try equal(s.out.id, (try cableTo(s, s.strip().channel.id, 0)).to);

        // Listen on the selected channel so the other delay's tail cannot pass the test.
        try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 48, .velocity = 100 }));
        var out: [sig.block]sig.Pair = undefined;
        var peak: f32 = 0;
        for (0..128) |_| {
            s.engine.render(&out);
            for (s.strip().channel.out[0].audio.data[0]) |x| peak = @max(peak, @reduce(.Max, @abs(x)));
        }
        try expect(peak > 0.001 and peak < 1);
        try expect(s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 48 }));
        s.engine.render(&out);
    }
}

test "Voltage Garden keeps both playable synths, CV routes and delays at a new sample rate" {
    const s = try Project.load(std.testing.io, alloc, 48000, "Docs/Voltage Garden.symbiosis");
    defer s.destroy();
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const copy = try Project.read(alloc, 44100, saved);
    defer copy.destroy();
    try checkVoltageGarden(s);
    try checkVoltageGarden(copy);
}

test "Witch King Tide keeps the pedal order and produces a delay tail after recall" {
    const original = try Project.load(std.testing.io, alloc, 48000, "src/fx/Pedals/70s/Witch King Tide.symbiosis");
    defer original.destroy();
    const saved = try Project.write(alloc, original);
    defer alloc.free(saved);
    const s = try Project.read(alloc, 44100, saved);
    defer s.destroy();
    try equal(1, s.strips.items.len);
    try equal(0, s.slot().?.clip.count);
    var node = for (s.patch.modules.items) |m| {
        if (m.kind == .dl_filter) break m;
    } else return error.MissingFilter;
    for ([_]Module.Kind{ .wah701, .fuzz701, .tide_relay80, .channel }) |kind| {
        const cable = try cableTo(s, node.id, 0);
        try expect(!cable.muted and cable.input == 0);
        node = s.patch.find(cable.to) orelse return error.MissingInsert;
        try equal(kind, node.kind);
        try expect(!node.off.load(.monotonic));
    }

    s.arm();
    try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 39, .velocity = 95 }));
    var block: [257]@import("../rack/signal.zig").Pair = undefined;
    var attack: f32 = 0;
    var tail: f32 = 0;
    for (0..224) |i| {
        if (i == 42) try expect(s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 39 }));
        s.engine.render(&block);
        for (block) |sample| {
            try expect(std.math.isFinite(@reduce(.Add, sample)));
            const peak = @reduce(.Max, @abs(sample));
            try expect(peak < 1);
            if (i < 42) attack = @max(attack, peak);
            if (i >= 172) tail = @max(tail, peak);
        }
    }
    try expect(attack > 0.01 and tail > 0.001);
}

fn parameterCable(s: *Session) !Cable {
    const owner = s.strips.items[0].module.id;
    const lfo = try s.put(.lfo, 2, owner);
    const filter = try s.put(.filter, 3, owner);
    const c = Cable{ .from = lfo.id, .output = 0, .to = filter.id, .input = filter.cvInput(2).? };
    try s.connect(c);
    return c;
}

test "cable settings require a new reader only for edited or virtual cables" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const plain = try Project.write(a, s);
    try expect(std.mem.find(u8, plain, "cable_settings") == null);
    const master = try cableTo(s, s.strips.items[0].channel.id, 0);
    try s.setCable(master, true, 100);
    const muted = try Project.write(a, s);
    try expect(std.mem.startsWith(u8, muted, "{\"symbiosis\":22,"));
    const reopened = try Project.read(alloc, 48000, muted);
    defer reopened.destroy();
    try expect((try cableTo(reopened, master.from, 0)).muted);
    try s.setCable(master, false, 100);
    try text(plain, try Project.write(a, s));
    const c = try parameterCable(s);
    const virtual = try Project.write(a, s);
    try expect(std.mem.startsWith(u8, virtual, "{\"symbiosis\":22,"));
    try expect(std.mem.find(u8, virtual, "cable_settings") == null);
    const old = try std.mem.replaceOwned(u8, a, virtual, "\"symbiosis\":22", "\"symbiosis\":21");
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, old));
    const active = try Project.read(alloc, 48000, virtual);
    defer active.destroy();
    try equal(c, try cableTo(active, c.from, 0));
}

test "cable settings survive undo, redo, project versions and an offline copy" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const c = try parameterCable(s);
    try s.history.mark(s);
    const before = try Compare.read(a, try Project.sketch(a, s));
    try s.setCable(c, false, -46);
    try s.history.mark(s);
    try expect(std.mem.find(u8, s.history.states.items[s.history.now].word, "-46%") != null);
    try s.setCable(c, true, -46);
    try s.history.mark(s);
    try expect(std.mem.find(u8, s.history.states.items[s.history.now].word, "Muted") != null);
    const after = try Compare.read(a, try Project.sketch(a, s));
    const diff = try Compare.compare(a, &before, &after);
    try equal(2, diff.lines.len);
    try expect(std.mem.find(u8, diff.lines[0].text, "muted") != null);
    try expect(std.mem.find(u8, diff.lines[1].text, "depth") != null);
    try expect(try s.history.undo(s));
    try expect(!(try cableTo(s, c.from, 0)).muted);
    try equal(-46, (try cableTo(s, c.from, 0)).depth);
    try expect(try s.history.undo(s));
    try equal(c, try cableTo(s, c.from, 0));
    try expect(try s.history.redo(s));
    try expect(try s.history.redo(s));
    const copy = try Project.fork(alloc, s, 44100);
    defer copy.destroy();
    const recovered = try Project.read(alloc, 48000, try Project.write(a, s));
    defer recovered.destroy();
    for ([_]*Session{ s, recovered, copy }) |song| {
        const wire = try cableTo(song, c.from, 0);
        try expect(c.same(wire) and wire.muted);
        try equal(-46, wire.depth);
    }
}

fn checkCopiedWiring(s: *const Session, i: usize, expected: i16) !void {
    const source = for (s.places.items) |p| {
        if (p.owner == s.strips.items[i].module.id and s.patch.find(p.id).?.kind == .lfo) break p.id;
    } else return error.MissingLfo;
    const c = try cableTo(s, source, 0);
    try expect(c.muted);
    try equal(expected, c.depth);
    const to = s.patch.find(c.to).?;
    try equal(.filter, to.kind);
    try equal(i, s.homeOf(to).?);
    try equal(2, to.cvParam(c.input).?);
}

test "cable settings follow copied tracks, reassigned sends and chain preset module numbers" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const back = try s.addTrack(.back);
    s.strips.items[back].name = .from("Echo");
    const channel = s.strips.items[0].channel.id;
    try s.setCable(try cableTo(s, channel, 0), true, 100);
    try s.setCable(try cableTo(s, channel, 1), true, 100);
    const c = try parameterCable(s);
    try s.setCable(c, true, 0);
    const entry = try Luggage.write(a, s, Session.bit(0));
    const chain = try Project.writeChain(a, s, c.from);
    try expect(std.mem.startsWith(u8, chain, "{\"symbiosis_chain\":2,"));
    try Project.copyTrack(alloc, s, 0);
    try checkCopiedWiring(s, 1, 0);
    for ([_]u8{ 0, 1 }) |output| try expect((try cableTo(s, s.strips.items[1].channel.id, output)).muted);

    const dest = try Session.create(alloc, 48000);
    defer dest.destroy();
    _ = try dest.addTrack(.back);
    const echo = try dest.addTrack(.back);
    dest.strips.items[echo].name = .from("Echo");
    const imported = try Luggage.take(alloc, dest, entry, &.{}, null);
    try checkCopiedWiring(dest, imported.first, 0);
    const dest_channel = dest.strips.items[imported.first].channel.id;
    try expect((try cableTo(dest, dest_channel, 0)).muted);
    try expect(!(try cableTo(dest, dest_channel, 1)).muted);
    try expect((try cableTo(dest, dest_channel, 2)).muted);
    _ = try Project.takeChain(alloc, dest, chain, "Rack");
    try checkCopiedWiring(dest, 2, 0);
    const downgraded = try std.mem.replaceOwned(u8, a, chain, "\"symbiosis_chain\":2", "\"symbiosis_chain\":1");
    const count = dest.strips.items.len;
    try std.testing.expectError(error.NoPreset, Project.takeChain(alloc, dest, downgraded, "Bad"));
    try equal(count, dest.strips.items.len);
}

test "cable settings reject malformed, duplicate or mismatched metadata" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var f = try Project.gather(a, s, 0, null);
    f.symbiosis = 22;
    for ([_][]const Project.CableSetting{
        &.{.{ .index = f.cables.len, .muted = true }},
        &.{ .{ .index = 0, .muted = true }, .{ .index = 0 } },
        &.{.{ .index = 0, .depth = 60 }},
        &.{.{ .index = 0, .depth = -101 }},
    }) |settings| {
        f.cable_settings = settings;
        const bytes = try std.json.Stringify.valueAlloc(a, f, .{});
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, bytes));
        try std.testing.expectError(error.NotAProject, Luggage.take(alloc, s, bytes, &.{}, null));
    }
}

const Strip = Module.Strip;

test "legacy returns retain their addresses and version when reopened, while E through P round trip" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const channel = s.strip().channel;
    for (0..4) |_| _ = try s.addTrack(.back);
    channel.set(Module.first_send + 3, 51);
    channel.set(Strip.pre + 3, 1);
    channel.set(Strip.trim, -63);
    channel.set(Strip.eq_model, 1);
    const legacy = try Project.gather(a, s, 0, null);
    try equal(27, legacy.symbiosis);
    for (legacy.modules) |e| if (e.id == channel.id) try equal(49, e.settings.len);
    const bytes = try Project.write(a, s);
    const old = try Project.read(alloc, 48000, bytes);
    defer old.destroy();
    try text(bytes, try Project.write(a, old));
    try equal(51, old.strips.items[0].channel.get(Strip.sendIndex(3)));
    try equal(1, old.strips.items[0].channel.get(Strip.tapIndex(3)));

    channel.set(Strip.tapIndex(15), 1);
    try equal(32, (try Project.gather(a, s, 0, null)).symbiosis);
    channel.set(Strip.tapIndex(15), 0);
    for (4..Module.sends) |_| _ = try s.addTrack(.back);
    try equal(32, (try Project.gather(a, s, 0, null)).symbiosis);
    try std.testing.expectError(error.TooManyReturns, s.addTrack(.back));
    for (4..Module.sends) |k| {
        channel.set(Strip.sendIndex(k), @intCast(k + 40));
        channel.set(Strip.tapIndex(k), @intCast(k % 2));
    }
    const saved = try Project.write(a, s);
    const copy = try Project.read(alloc, 48000, saved);
    defer copy.destroy();
    const reopened = copy.strips.items[0].channel;
    for (0..Strip.params.len) |index| try equal(channel.get(index), reopened.get(index));
    try text(saved, try Project.write(a, copy));
    var bad = try Project.gather(a, s, 0, null);
    const tracks = try a.dupe(Project.File.Column, bad.tracks);
    bad.tracks = tracks;
    for ([_]u32{ 4, Module.sends }) |slot| {
        tracks[tracks.len - 1].send = slot;
        const broken = try std.json.Stringify.valueAlloc(a, bad, .{});
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, broken));
        try std.testing.expectError(error.NotAProject, Luggage.take(alloc, s, broken, &.{}, null));
    }
}

test "channel desk keeps flat projects compatible and documents both directions of a tone change" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = s.strip().channel;
    m.set(Strip.cue + 1, 32);
    try s.history.mark(s);
    const neutral = try Project.write(a, s);
    const before = try Compare.read(a, neutral);
    try equal(12, before.symbiosis);
    for (before.modules) |e| if (e.id == m.id) {
        try equal(Strip.desk_start, e.settings.len);
    };
    const old = try Project.read(alloc, 48000, neutral);
    defer old.destroy();
    try equal(32, old.strip().channel.get(Strip.cue + 1));
    for (Strip.params[Strip.desk_start..], Strip.desk_start..) |p, i| try equal(p.initial, old.strip().channel.get(i));
    try text(neutral, try Project.write(a, old));

    m.set(Strip.eq_gain[0], 32);
    try s.history.mark(s);
    const after = try Compare.read(a, try Project.write(a, s));
    try equal(24, after.symbiosis);
    const boost = try Compare.compare(a, &before, &after);
    const flat = try Compare.compare(a, &after, &before);
    for ([_]Compare.Report{ boost, flat }) |result| {
        try equal(1, result.lines.len);
        try expect(std.mem.find(u8, result.lines[0].text, "LOW DB") != null);
    }
    try expect(try s.history.undo(s));
    try text(neutral, try Project.write(a, s));
    try expect(try s.history.redo(s));
    try equal(32, s.strip().channel.get(Strip.eq_gain[0]));
}

test "legacy mix memories stay on version 27 until a send E through P is referenced" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const channel = s.strip().channel;
    try Session.Mix.capture(s, 0);
    const scene = &s.mix.scenes[0];
    var kept: usize = 0;
    for (scene.items) |v| {
        if (v.id == channel.id and v.index >= Strip.extra_start) continue;
        scene.items[kept] = v;
        kept += 1;
    }
    scene.shrinkRetainingCapacity(kept);
    const bytes = try Project.write(a, s);
    try expect(std.mem.startsWith(u8, bytes, "{\"symbiosis\":27,"));
    const old = try Project.read(alloc, 48000, bytes);
    defer old.destroy();
    try text(bytes, try Project.write(a, old));
    const index: u16 = @intCast(Strip.sendIndex(15));
    const target = Curves.Knob{ .id = channel.id, .index = index };
    const lanes = &s.slot().?.clip.curves;
    const w = lanes.place(target, false).?;
    try expect(lanes.put(w, &.{.{ .at = 0, .value = 4096, .wheel = w }}));
    try equal(32, (try Project.gather(a, s, 0, null)).symbiosis);
    const saved = try Project.read(alloc, 48000, try Project.write(a, s));
    defer saved.destroy();
    try expect(saved.slot().?.clip.curves.lookup(target) != null);
}

test "channel desk snapshots restore neutral, blend frequencies by ratio and survive offline copies" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = s.strip().channel;
    try Session.Mix.capture(s, 0);
    // A new memory restores even a send that is not connected yet.
    try equal(32, (try Project.gather(a, s, 0, null)).symbiosis);
    m.set(Strip.sendIndex(15), 70);
    m.set(Strip.tapIndex(15), 1);
    m.set(Strip.preamp, 2);
    m.set(Strip.drive, 92);
    m.set(Strip.iron, 1);
    m.set(Strip.eq_style, 1);
    m.set(Strip.eq_hz[0], 400);
    m.set(Strip.eq_gain[0], 60);
    m.set(Strip.eq_shape[2], 35);
    m.set(Strip.dip, 24);
    m.set(Strip.eq_model, 4);
    m.set(Strip.eq_drive, 60);
    m.set(Strip.dip_hz, 700);
    try Session.Mix.capture(s, 1);
    const copy = try Project.read(alloc, 48000, try Project.write(a, s));
    defer copy.destroy();
    const bounce = try Project.fork(alloc, copy, 44100);
    defer bounce.destroy();
    for ([_]*Session{ copy, bounce }) |song| {
        const channel = song.strip().channel;
        for (Strip.desk_start..Strip.params.len) |i| try equal(m.get(i), channel.get(i));
        try Session.Mix.audition(song, 0, 1, 0.5);
        try equal(200, channel.nearest(Strip.eq_hz[0]));
        try equal(30, channel.nearest(Strip.eq_gain[0]));
        try equal(35, channel.nearest(Strip.sendIndex(15)));
        try equal(2, channel.nearest(Strip.preamp));
        Session.Mix.finish(song, false);
        try equal(400, channel.nearest(Strip.eq_hz[0]));
        try Session.Mix.audition(song, 0, 0, 0);
        Session.Mix.finish(song, true);
        for (Strip.params[Strip.desk_start..], Strip.desk_start..) |p, i| try equal(p.initial, channel.get(i));
    }
    try Project.copyTrack(alloc, s, 0);
    const duplicate = s.strip().channel;
    try expect(duplicate.id != m.id);
    for (Strip.desk_start..Strip.params.len) |i| try equal(m.get(i), duplicate.get(i));
    duplicate.set(Strip.drive, 0);
    try equal(92, m.get(Strip.drive));
}

test "channel desk references need the current reader even on a flat strip" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const channel = s.strip().channel;
    const k = Curves.Knob{ .id = channel.id, .index = Strip.eq_gain[1] };
    const spot = Session.Spot{ .strip = 0, .scene = 2 };
    try s.newClip(spot);
    const at = &s.surface.banks[1].slots[2];
    try expect(at.bind(s, channel.id, Strip.drive));
    try equal(24, (try Project.gather(a, s, 0, null)).symbiosis);
    const tile = at.*;
    at.* = .{};
    try Session.Mix.capture(s, 0);
    // A legacy memory only knows the settings present at capture.
    const scene = &s.mix.scenes[0];
    var kept: usize = 0;
    for (scene.items) |v| {
        if (v.id == channel.id and v.index >= Strip.desk_start) continue;
        scene.items[kept] = v;
        kept += 1;
    }
    scene.shrinkRetainingCapacity(kept);
    try equal(12, (try Project.gather(a, s, 0, null)).symbiosis);
    const slot = s.at(spot).?;
    for ([_]*Curves{ slot.curves(), &s.time.lanes }) |c| {
        const w = c.place(k, false).?;
        try expect(c.put(w, &.{.{ .at = 0, .value = 6144, .wheel = w }}));
        try equal(24, (try Project.gather(a, s, 0, null)).symbiosis);
    }
    at.* = tile;
    const lfo = try s.put(.lfo, 2, s.strip().module.id);
    const cable = Cable{ .from = lfo.id, .output = 0, .to = channel.id, .input = channel.cvInput(Strip.hp).? };
    try s.connect(cable);
    const saved = try Project.write(a, s);
    const copy = try Project.read(alloc, 48000, saved);
    defer copy.destroy();
    try equal(cable, try cableTo(copy, lfo.id, 0));
    try expect(copy.at(spot).?.lanes().lookup(k) != null and copy.time.lanes.lookup(k) != null);
    const restored = &copy.surface.banks[1].slots[2];
    try equal(Strip.drive, restored.index);
    try equal(channel.id, restored.resolve(copy).?.id);
    copy.strip().channel.set(Strip.preamp, 1);
    try Session.Mix.audition(copy, 0, 0, 0);
    try equal(1, copy.strip().channel.nearest(Strip.preamp));
    Session.Mix.finish(copy, false);
}

test "256 channel admission blocks growth under sustained load while keeping playback and edits" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const before = try Project.essence(alloc, s);
    const modules = s.patch.modules.items.len;
    const id = s.slot().?.clip.id;
    s.engine.playing.store(true, .release);
    s.headroom.full = true;
    for (std.enums.values(Session.Kind)) |kind| try std.testing.expectError(error.AudioBusy, s.addTrack(kind));
    try std.testing.expectError(error.AudioBusy, Project.copyTrack(alloc, s, 0));
    try equal(modules, s.patch.modules.items.len);
    try equal(id, s.slot().?.clip.id);
    try equal(before, try Project.essence(alloc, s));
    try expect(s.engine.playing.load(.acquire));
    s.headroom.full = false;
    const i = try s.addTrack(.audio);
    try equal(1, i);
    s.headroom.full = true;
    try s.removeStrip(i);
    try equal(1, s.strips.items.len);
    try expect(s.engine.playing.load(.acquire));
}

test "256 channel source routing and last output survive saving, loading and offline copies" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const Recorder = @import("recorder.zig");
    const i = try s.addTrack(.audio);
    s.inputs = 256;
    for (0..256) |n| {
        const c: u8 = @intCast(n);
        const mono = Module.wayOf(Module.wayFor(c, c));
        const stereo = Module.wayOf(Module.wayFor(c & 0xfe, c | 1));
        try equal([2]u8{ c, c }, mono);
        try equal([2]u8{ c & 0xfe, c | 1 }, stereo);
    }
    const last = Module.wayFor(255, 255);
    try text("256", Module.wayName(last));
    try text("255/256", Module.pair_names[127]);
    try Recorder.setSource(s, i, .{ .input = last });
    const out = try s.addModule(.outward, 410);
    out.set(0, 127);
    try s.patch.connect(s.strips.items[i].channel, 0, out, 0);
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    try expect(std.mem.startsWith(u8, saved, "{\"symbiosis\":25,"));
    const reopened = try Project.read(alloc, 48000, saved);
    defer reopened.destroy();
    const offline = try Project.fork(alloc, reopened, 44100);
    defer offline.destroy();
    for ([_]*Session{ reopened, offline }) |song| {
        try equal(last, Recorder.source(song, i).input);
        try equal(127, song.patch.find(out.id).?.get(0));
        try equal(410, song.places.items[song.places.items.len - 1].row);
    }
}

test "old equalizers need the current reader only while one is chosen" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const channel = s.strip().channel;
    channel.set(Strip.eq_gain[0], 40);
    const plain = try Project.gather(a, s, 0, null);
    try equal(24, plain.symbiosis);
    for (plain.modules) |e| if (e.id == channel.id) try equal(Strip.vintage_start, e.settings.len);
    channel.set(Strip.eq_model, 1);
    const old = try Project.gather(a, s, 0, null);
    try equal(27, old.symbiosis);
    const result = try Compare.compare(a, &plain, &old);
    try equal(1, result.lines.len);
    try expect(std.mem.find(u8, result.lines[0].text, "EQ MODEL") != null);
    const copy = try Project.read(alloc, 48000, try Project.write(a, s));
    defer copy.destroy();
    try equal(1, copy.strip().channel.get(Strip.eq_model));
    channel.set(Strip.eq_model, 0);
    try equal(24, (try Project.gather(a, s, 0, null)).symbiosis);
    for ([_]Module.Kind{ .eq3, .eq8 }) |kind| {
        const m = try s.load(0, .{ .kind = kind }, null);
        const model = for (m.about.params, 0..) |p, i| {
            if (std.mem.eql(u8, p.name, "MODEL")) break i;
        } else unreachable;
        try equal(1, Project.presetVersion(m, null));
        m.set(model, 7);
        try equal(27, (try Project.gather(a, s, 0, null)).symbiosis);
        try equal(4, Project.presetVersion(m, null));
        const chain = try Project.writeChain(a, s, m.id);
        try expect(std.mem.startsWith(u8, chain, "{\"symbiosis_chain\":5,"));
        const saved = try Project.writePreset(alloc, s, m.id);
        defer alloc.free(saved);
        try expect(std.mem.startsWith(u8, saved, "{\"symbiosis_preset\":4,"));
        m.set(model, 0);
        try equal(24, (try Project.gather(a, s, 0, null)).symbiosis);
    }
    // A link to what an older reader does not know, and one to what it does.
    const at = &s.surface.banks[0].slots[0];
    try expect(at.bind(s, channel.id, Strip.eq_drive));
    try equal(27, (try Project.gather(a, s, 0, null)).symbiosis);
    try expect(at.bind(s, channel.id, Strip.drive));
    try equal(24, (try Project.gather(a, s, 0, null)).symbiosis);
}

test "voice limits require a newer reader only while an integrated synth uses its new setting" {
    for ([_]Module.Kind{ .sh101, .reef, .grain }) |kind| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        const m = try s.load(0, .{ .kind = kind }, null);
        const i = Module.voiceIndex(kind).?;
        const initial = m.get(i);
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        const a = arena.allocator();
        const before = (try Project.gather(a, s, 0, null)).symbiosis;
        try expect(before < 26);
        try equal(1, Project.presetVersion(m, null));
        m.set(i, 8);
        try equal(26, (try Project.gather(a, s, 0, null)).symbiosis);
        try equal(3, Project.presetVersion(m, null));
        const chain = try Project.writeChain(a, s, m.id);
        try expect(std.mem.startsWith(u8, chain, "{\"symbiosis_chain\":4,"));
        m.set(i, initial);
        try equal(before, (try Project.gather(a, s, 0, null)).symbiosis);
        _ = try Project.takeChain(alloc, s, chain, "Layer");
        var room: [Session.longest]u32 = undefined;
        const part = s.patch.find(s.instrument(1, &room)[0]).?;
        try equal(kind, part.kind);
        try equal(8, part.get(i));
    }
}

test "Phase Workshop keeps the swung codec and editable stereo modulation at a new sample rate" {
    const sig = @import("../rack/signal.zig");
    const original = try Project.load(std.testing.io, alloc, 48000, "Docs/Phase Workshop.symbiosis");
    defer original.destroy();
    const saved = try Project.write(alloc, original);
    defer alloc.free(saved);
    const copy = try Project.read(alloc, 44100, saved);
    defer copy.destroy();

    const Route = struct { Module.Kind, u8, Module.Kind, u8 };
    const routes = [_]Route{
        .{ .shuffle_s6, 0, .stutter_p4, 0 },    .{ .shuffle_s6, 3, .compand_c8, 1 },
        .{ .stutter_p4, 0, .diode_ladder, 1 },  .{ .stutter_p4, 3, .discrete_vco, 5 },
        .{ .protein_control, 0, .polar_j2, 0 }, .{ .lfo, 0, .polar_j2, 1 },
        .{ .polar_j2, 0, .ir3109, 1 },          .{ .polar_j2, 1, .ir3109, 1 },
        .{ .polar_j2, 0, .cem3360, 3 },         .{ .polar_j2, 1, .cem3360, 3 },
    };
    var source: ?[]const u8 = null;
    for ([_]*Session{ original, copy }) |s| {
        try equal(2, s.strips.items.len);
        for (0..2) |i| {
            s.show(.{ .strip = i, .scene = 0 });
            try equal(0, s.slot().?.clip.count);
        }
        var room: [Session.longest]u32 = undefined;
        const effects = s.chain(0, &room);
        try equal(2, effects.len);
        try equal(.compand_c8, s.patch.find(effects[0]).?.kind);
        try equal(.echo, s.patch.find(effects[1]).?.kind);
        for (routes) |route| {
            for (s.patch.cables.items) |c| {
                if (c.muted or c.output != route[1] or c.input != route[3]) continue;
                if (s.patch.find(c.from).?.kind == route[0] and s.patch.find(c.to).?.kind == route[2]) break;
            } else return error.MissingCable;
        }
        const lab = for (s.patch.modules.items) |m| {
            if (m.kind == .protein_control) break m;
        } else return error.MissingModulator;
        try text("Polar J2 Lab", lab.title());
        const bytes = lab.state.protein.text.bytes;
        if (source) |first| try text(first, bytes);
        source = bytes;

        // The orbit should move even before the player presses a key.
        var out: [sig.block]sig.Pair = undefined;
        s.engine.render(&out);
        const start = lab.out[0].cv.data[0][0];
        for (0..96) |_| s.engine.render(&out);
        try expect(@abs(lab.out[0].cv.data[0][0] - start) > 0.001);
    }
}

test "Wave 16 embeds both tables in projects, drafts, presets and undo history" {
    const Wav = @import("../rack/wave16_wav.zig");
    const Norm = @import("../rack/wave16_table.zig").Norm;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.put(.wave16, 2, s.strip().module.id);
    const id = m.id;
    const u = &m.state.wave16.user;
    var frames: [2 * Wav.cycle]f32 = @splat(0);
    frames[0] = 0.12345678;
    frames[Wav.cycle + 27] = -0.350001;
    const short = try Wav.encode(a, frames[0..Wav.cycle]);
    const long = try Wav.encode(a, &frames);
    try u.load(alloc, 1, "Ribbon", short, .none);
    const before = try Compare.read(a, try Project.sketch(a, s));
    try s.history.mark(s);
    try u.load(alloc, 0, "Glass", long, .rms);
    const after = try Compare.read(a, try Project.sketch(a, s));
    const changes = try Compare.compare(a, &before, &after);
    try expect(changes.lines.len > 0);
    const whole = try Project.write(a, s);
    const preset = try Project.writePreset(a, s, id);
    const compressed = try Project.sketch(a, s);
    try expect(compressed.len + long.len < whole.len);
    const full = try Compare.read(a, whole);
    try equal(0, (try Compare.compare(a, &full, &after)).lines.len);
    var draft = try Project.Draft.init(alloc, s);
    defer draft.deinit();
    try expect(try s.history.undo(s));
    try expect(u.table(0) == null);
    try text("Ribbon", u.name(1));
    try expect(try s.history.redo(s));
    try text("Glass", u.name(0));
    u.clear(1);
    u.clear(0);
    const copy = try Project.read(alloc, 44100, try draft.text(a));
    defer copy.destroy();
    const copied = &copy.patch.find(id).?.state.wave16.user;
    try equal(2, copied.table(0).?.count());
    try equal(1, copied.table(1).?.count());
    try equal(Norm.rms, copied.norm(0));
    try equal(Norm.none, copied.norm(1));
    try std.testing.expectEqualSlices(u8, long, copied.bytes(0));
    try std.testing.expectEqualSlices(u8, short, copied.bytes(1));
    const next = try Project.takePreset(alloc, s, id, preset);
    const restored = &s.patch.find(next).?.state.wave16.user;
    try std.testing.expectEqualSlices(u8, short, restored.bytes(1));
    try std.testing.expectEqualSlices(u8, long, restored.bytes(0));
    const corrupt = try a.dupe(u8, preset);
    // Damage the second attachment after the first has been validated.
    const k = std.mem.findLast(u8, corrupt, "UklGR") orelse return error.NoAttachment;
    corrupt[k] = '!';
    try std.testing.expectError(error.NoPreset, Project.takePreset(alloc, s, next, corrupt));
    try std.testing.expectEqualSlices(u8, short, restored.bytes(1));
}
