//! Tests of the modules that are made of others.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const premade = @import("../premade.zig");
const sig = @import("../../rack/signal.zig");
const Module = @import("../../rack/module.zig");
const Test = @import("tests.zig").Test;
const Bundle = Session.Bundle;
const Action = Ui.Action;
const rack = Ui.rack;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

fn partOf(s: *const Session, n: u32, kind: Module.Kind) *Module {
    var room: [Bundle.most]u32 = undefined;
    for (Bundle.members(s, n, &room)) |id| {
        const m = s.patch.find(id).?;
        if (m.kind == kind) return m;
    }
    unreachable;
}
fn add(s: *Session, k: premade.Id) !u32 {
    const m = try s.loose(0, .{ .premade = k }, 2);
    return Bundle.of(s, m.id).?.number;
}

test "every premade module has a panel that shows what it promises, and does something" {
    var still: usize = 0;
    for (std.enums.values(premade.Id)) |k| {
        errdefer std.debug.print("It was {t}.\n", .{k});
        const x = premade.about(k);
        // The browser has no room for more.
        try expect(x.name.len + x.what.len <= 29);
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        const n = try add(s, k);
        var knobs: [Bundle.widest]Bundle.Knob = undefined;
        var a: [Bundle.widest]Bundle.Jack = undefined;
        try equal(x.face.knobs.len, Bundle.face(s, n, &knobs).len);
        try equal(x.face.ins.len, Bundle.jacks(s, n, false, &a).len);
        const outs = Bundle.jacks(s, n, true, &a);
        try equal(x.face.outs.len, outs.len);
        try expect(outs.len > 0);
        // Pitches, gates and a sound for whatever wants them.
        const play = try s.patch.add(.estuary);
        try expect(play.setNamed("PLUS 1", 25));
        const beat = try s.patch.add(.cicada);
        try expect(beat.setNamed("SYNC", 0) and beat.setNamed("RATE HZ", 100));
        const saw = try s.patch.add(.cem3340);
        var b: [Bundle.widest]Bundle.Jack = undefined;
        if (!premade.alone(k)) for (Bundle.jacks(s, n, false, &b)) |j| {
            const to = s.patch.find(j.id).?;
            const name = to.jackName(false, j.index);
            if (to.about.in[j.index].type == .audio) try s.patch.connect(saw, 0, to, j.index) else if (std.mem.eql(u8, name, "Pitch")) try s.patch.connect(play, 0, to, j.index) else if (std.mem.eql(u8, name, "Gate") or std.mem.eql(u8, name, "Trig") or std.mem.eql(u8, name, "Clock")) try s.patch.connect(beat, 0, to, j.index);
        };
        // Whatever nobody hears may sleep.
        const ear = try s.patch.add(.delay);
        try s.patch.connect(ear, 0, s.out, 0);
        for (outs) |j| try s.patch.connect(s.patch.find(j.id).?, j.index, ear, 0);
        try s.engine.publish(&s.patch);
        var buf: [64]sig.Pair = undefined;
        // Voltages stand still for a while, so look at how far each of them goes.
        var low: [Bundle.widest]f32 = @splat(std.math.inf(f32));
        var high: [Bundle.widest]f32 = @splat(-std.math.inf(f32));
        for (0..2250) |_| {
            s.engine.render(&buf);
            for (outs, 0..) |j, i| {
                const out = &s.patch.find(j.id).?.out[j.index];
                for (0..64) |f| {
                    const v = out.at(0, f)[0];
                    try expect(std.math.isFinite(v) and @abs(v) < 20);
                    low[i] = @min(low[i], v);
                    high[i] = @max(high[i], v);
                }
            }
        }
        for (outs, 0..) |j, i| if (high[i] - low[i] < 0.02) {
            std.debug.print("{s} of {t} went from {d} to {d}.\n", .{ s.patch.find(j.id).?.jackName(true, j.index), k, low[i], high[i] });
            still += 1;
        };
    }
    try equal(0, still);
}
test "a premade module is one panel with knobs of the modules behind it" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.low = false;
    t.ui.side = false;
    t.ui.screen.resize(1500, 900);
    t.ui.view = .rack;
    const before = s.places.items.len;
    try t.ui.put(s, .{ .item = .{ .premade = .grotto } });
    const n = Bundle.top(s);
    try equal(before + premade.about(.grotto).patch.parts.len, s.places.items.len);
    const walls = partOf(s, n, .sem_vcf);
    const meet = partOf(s, n, .mix);
    rack.reveal(t.ui, s, walls.id);
    t.ui.draw(s);
    // Only what is on its face.
    const cutoff = Ui.Setting{ .id = walls.id, .index = 0 };
    _ = try t.spot(.{ .knob = cutoff });
    try t.gone(.{ .knob = .{ .id = walls.id, .index = 5 } });
    try t.gone(.{ .title = walls.id });
    try t.gone(.{ .jack = .{ .id = meet.id, .output = true, .index = 0 } });
    // The knob is that of the module, so all else knows it.
    const from = try t.spot(.{ .knob = cutoff });
    const old = walls.get(0);
    t.drag(from, .{ from[0], from[1] - 60 });
    try expect(walls.get(0) > old);
    // A cable to a jack that nobody has put there shows it.
    const lfo = try s.addModule(.lfo, 3);
    try s.connect(.{ .from = lfo.id, .output = 0, .to = walls.id, .input = 3 });
    _ = try t.spot(.{ .jack = .{ .id = walls.id, .output = false, .index = 3 } });
    // One can drop a voltage on a knob, as everywhere.
    rack.reveal(t.ui, s, walls.id);
    try t.pull(.{ .jack = .{ .id = lfo.id, .output = true, .index = 0 } }, .{ .knob = cutoff });
    try equal(walls.cvInput(0).?, s.patch.cables.items[s.patch.cables.items.len - 1].input);
    // Opened, everything is there, with its cables.
    try t.click(.{ .bundle = .{ .open = n } });
    try expect(Bundle.hidden(s, walls.id) == null);
    rack.reveal(t.ui, s, walls.id);
    _ = try t.spot(.{ .title = walls.id });
    _ = try t.spot(.{ .jack = .{ .id = walls.id, .output = true, .index = 1 } });
    // Put on the panel, or taken off, by a click.
    try t.click(.{ .bundle = .{ .face = n } });
    try t.click(.{ .bundle = .{ .knob = .{ .id = walls.id, .index = 5 } } });
    try t.click(.{ .bundle = .{ .knob = cutoff } });
    try t.click(.{ .bundle = .{ .fold = n } });
    _ = try t.spot(.{ .knob = .{ .id = walls.id, .index = 5 } });
    try t.gone(.{ .knob = cutoff });
    // It goes as a whole, and comes back as a whole.
    try t.click(.{ .bundle = .{ .remove = n } });
    try equal(before + 1, s.places.items.len);
    try expect(s.patch.find(walls.id) == null);
    t.ui.command(s, .undo);
    try equal(before + 1 + premade.about(.grotto).patch.parts.len, s.places.items.len);
    try expect(Bundle.hidden(s, walls.id) != null);
}
test "somebody makes a module of others, names it, moves it, keeps it and loads it again" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    ui.bundles.folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Premade", .{tmp.sub_path});
    defer alloc.free(ui.bundles.folder);
    ui.low = false;
    ui.side = false;
    ui.screen.resize(1500, 900);
    ui.view = .rack;
    const lfo = try s.addModule(.lfo, 2);
    const slew = try s.addModule(.slew, 2);
    const amp = try s.addModule(.amp, 3);
    const cable = @import("../../rack/patch.zig").Cable{ .from = lfo.id, .output = 0, .to = slew.id, .input = slew.cvInput(0).?, .depth = -35 };
    try s.connect(cable);
    try s.connect(.{ .from = slew.id, .output = 0, .to = amp.id, .input = 1 });
    try expect(slew.setNamed("RISE MS", 777));
    rack.reveal(ui, s, lfo.id);
    const n = blk: {
        try t.click(.{ .bundle = .choose });
        // One is not enough, and a track cannot be in it.
        try t.click(.{ .bundle = .{ .pick = lfo.id } });
        try t.click(.{ .bundle = .join });
        try equal(0, Bundle.top(s));
        try t.gone(.{ .bundle = .{ .pick = s.strip().module.id } });
        try t.click(.{ .bundle = .{ .pick = slew.id } });
        try t.click(.{ .bundle = .{ .pick = slew.id } });
        try equal(1, ui.bundles.many);
        try t.click(.{ .bundle = .{ .pick = slew.id } });
        try t.click(.{ .bundle = .join });
        break :blk Bundle.top(s);
    };
    try equal(1, n);
    // Its name is asked for at once.
    try expect(ui.typing == .bundle);
    for (0..9) |_| _ = ui.key(s, 0x7f, .{});
    t.type_("Slow/Sea");
    _ = ui.key(s, '\r', .{ .text = "\r" });
    try same("Slow/Sea", Bundle.of(s, slew.id).?.name.text());
    try t.click(.{ .bundle = .{ .knob = .{ .id = slew.id, .index = 0 } } });
    try t.click(.{ .bundle = .{ .jack = .{ .id = lfo.id, .output = false, .index = 0 } } });
    // Kept under its name, once.
    try t.click(.{ .bundle = .{ .keep = n } });
    ui.draw(s);
    try equal(1, ui.bundles.all.len);
    try same("Slow-Sea", ui.bundles.all[0].name);
    try t.click(.{ .bundle = .{ .fold = n } });
    // The jack with a cable to the amplifier is there without being asked for.
    var room: [Bundle.widest]Bundle.Jack = undefined;
    try equal(1, Bundle.jacks(s, n, true, &room).len);
    try equal(1, Bundle.jacks(s, n, false, &room).len);
    // Dragged two rows down, and all of it is there.
    const main = ui.areas().main;
    const at = rack.box(ui, lfo.id).?.*;
    t.drag(.{ at.x + 10, at.y + 150 }, .{ main.x + 4, at.y + 2 * rack.step });
    for ([_]*Module{ lfo, slew }) |m| for (s.places.items) |p| if (p.id == m.id) try equal(4, p.row);
    // Again from the folder: a number, a knob and a cable of its own.
    try ui.put(s, .{ .kept = &ui.bundles.all[0] });
    const other = Bundle.top(s);
    try equal(2, other);
    try same("Slow-Sea", Bundle.first(s, other).?.bundle.name.text());
    const twin = partOf(s, other, .slew);
    try expect(twin != slew);
    try equal(777, twin.get(0));
    try expect(Bundle.of(s, twin.id).?.has(0) and !Bundle.of(s, twin.id).?.has(1));
    const wire = for (s.patch.cables.items) |c| {
        if (c.to == twin.id) break c;
    } else return error.NoCable;
    try equal(partOf(s, other, .lfo).id, wire.from);
    try equal(-35, wire.depth);
    // Nothing but a module of ours gets in, and nothing is left of what did not.
    const many = s.places.items.len;
    for ([_][]const u8{ "", "{}", "{\"symbiosis_premade\":1,\"devices\":[],\"cables\":[]}", "{\"symbiosis_premade\":1,\"devices\":[{\"id\":1,\"kind\":\"lfo\",\"row\":0,\"settings\":[]},{\"id\":2,\"kind\":\"out\",\"row\":0,\"settings\":[]}],\"cables\":[]}", "{\"symbiosis_premade\":1,\"devices\":[{\"id\":1,\"kind\":\"lfo\",\"row\":0,\"settings\":[]}],\"cables\":[[1,0,7,0]]}" }) |text| {
        try std.testing.expectError(error.NoPreset, Project.takePremade(alloc, s, text, "x", 0, 0));
        try equal(many, s.places.items.len);
    }
    try std.testing.expectError(error.NewerVersion, Project.takePremade(alloc, s, "{\"symbiosis_premade\":2,\"devices\":[],\"cables\":[]}", "x", 0, 0));
    // Apart again, each stands for itself.
    Bundle.dissolve(s, n);
    try expect(Bundle.of(s, slew.id) == null and s.patch.find(slew.id) != null);
}
test "a song and a copied track keep their premade modules" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const plain = try Project.write(alloc, s);
    defer alloc.free(plain);
    // A song without any does not say a word of it.
    try expect(std.mem.find(u8, plain, "bundle") == null);
    const n = try add(s, .will_o_wisp);
    Bundle.rename(s, n, .from("Käfer"));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(s.places.items.len, again.places.items.len);
    for (s.places.items, again.places.items) |*a, *b| try expect(std.meta.eql(a.bundle, b.bundle));
    try Project.copyTrack(alloc, s, 0);
    try equal(2 * n, Bundle.top(s));
    var a: [Bundle.most]u32 = undefined;
    var b: [Bundle.most]u32 = undefined;
    const first = Bundle.members(s, n, &a);
    const second = Bundle.members(s, 2 * n, &b);
    try equal(first.len, second.len);
    for (first, second) |x, y| {
        try expect(x != y);
        try equal(s.patch.find(x).?.kind, s.patch.find(y).?.kind);
        try equal(Bundle.of(s, x).?.knobs, Bundle.of(s, y).?.knobs);
    }
}

test "opening a core device exposes its full panel inside a folded premade" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.low = false;
    ui.view = .rack;
    try ui.put(s, .{ .item = .{ .premade = .grotto } });
    const id = partOf(s, Bundle.top(s), .sem_vcf).id;
    try expect(Bundle.hidden(s, id) != null);
    try t.click(.{ .rack_mode = .core });
    rack.reveal(ui, s, id);
    try t.click(.{ .rack_open = id });
    try expect(ui.faceplates and Bundle.hidden(s, id) == null);
    _ = try t.spot(.{ .title = id });
}

test "box track folds both amp chains without touching external cables, owners or existing boxes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.low = false;
    ui.side = false;
    ui.view = .rack;
    ui.screen.resize(1500, 900);
    const original = try add(s, .grotto);
    const i = try s.addTrack(.audio);
    const independent = try s.loose(i, .{ .premade = .will_o_wisp }, 2);
    const untouched = Bundle.of(s, independent.id).?.number;
    const split = try s.load(i, .{ .kind = .board_split }, null);
    const macros = try s.load(i, .{ .kind = .macros }, null);
    s.strips.items[i].name = .from("Stage pair");
    ui.select(s, i);
    const before = try alloc.dupe(@import("../../rack/patch.zig").Cable, s.patch.cables.items);
    defer alloc.free(before);
    try t.click(.{ .bundle = .box_track });
    const n = Bundle.top(s);
    try expect(n > untouched and Bundle.first(s, original) != null);
    try equal(untouched, Bundle.of(s, independent.id).?.number);
    try same("Stage pair", Bundle.first(s, n).?.bundle.name.text());
    try expect(Bundle.of(s, macros.id).?.has(7));
    try expect(Bundle.of(s, split.id).?.has(3));
    var ids: [Bundle.most]u32 = undefined;
    const members = Bundle.members(s, n, &ids);
    try equal(7, members.len);
    for (members) |id| try equal(n, Bundle.hidden(s, id).?);
    try expect(Bundle.of(s, s.goal(i).id) == null);
    try expect(Bundle.of(s, s.strips.items[i].module.id) == null);
    try std.testing.expectEqualSlices(@import("../../rack/patch.zig").Cable, before, s.patch.cables.items);
    _ = try t.spot(.{ .knob = .{ .id = macros.id, .index = 0 } });
    try t.click(.{ .bundle = .{ .open = n } });
    try expect(Bundle.hidden(s, split.id) == null);
    try t.click(.{ .bundle = .{ .fold = n } });
    try equal(n, Bundle.hidden(s, split.id).?);
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const again = try Project.read(alloc, 48000, saved);
    defer again.destroy();
    try equal(n, Bundle.hidden(again, split.id).?);
    try expect(Bundle.of(again, macros.id).?.has(7));
    try equal(members.len, Bundle.members(again, n, &ids).len);
    Bundle.dissolve(s, n);
    try std.testing.expectEqualSlices(@import("../../rack/patch.zig").Cable, before, s.patch.cables.items);
}

test "box track includes MIDI devices and both zone layers, and rejects a partial group" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const arp = try s.load(i, .{ .kind = .arpeggiator }, null);
    try std.testing.expectError(error.NeedsMore, Bundle.boxTrack(s, i));
    try expect(Bundle.of(s, arp.id) == null);
    const a = try s.load(i, .{ .kind = .helix_f8 }, null);
    const zones = try s.divide(i);
    const b = try s.layer(i, 1, .{ .kind = .keys });
    const n = try Bundle.boxTrack(s, i);
    try equal(n, Bundle.hidden(s, arp.id).?);
    try equal(n, Bundle.hidden(s, a.id).?);
    try equal(n, Bundle.hidden(s, b.id).?);
    try equal(n, Bundle.hidden(s, zones.id).?);
    try expect(Bundle.of(s, zones.id).?.has(@import("../../rack/zones.zig").mode));
    try expect(Bundle.of(s, partOf(s, n, .blend).id).?.has(1));
    try equal(a.id, s.heardBy(zones.id, 0).?.id);
    try equal(b.id, s.heardBy(zones.id, 1).?.id);
    try std.testing.expectError(error.NeedsMore, Bundle.boxTrack(s, i));
}

test "box track exports a patchable panel and a connected chain with remapped macro destinations" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const splitter = try s.load(i, .{ .kind = .board_split }, null);
    const macros = try s.load(i, .{ .kind = .macros }, null);
    try s.patch.lead(.{ .from = macros.id, .macro = 0, .to = splitter.id, .index = 3 });
    const n = try Bundle.boxTrack(s, i);
    const premade_text = try Project.writePremade(alloc, s, n);
    defer alloc.free(premade_text);
    const chain = try Project.writeChain(alloc, s, splitter.id);
    defer alloc.free(chain);
    const copy = try Session.create(alloc, 48000);
    defer copy.destroy();
    const kept = try Project.takePremade(alloc, copy, premade_text, "Standalone", 2, 0);
    const first = Bundle.hidden(copy, kept.id).?;
    var boundary: [Bundle.widest]Bundle.Jack = undefined;
    const in = Bundle.jacks(copy, first, false, &boundary);
    try equal(1, in.len);
    try equal(partOf(copy, first, .board_split).id, in[0].id);
    const out = Bundle.jacks(copy, first, true, &boundary);
    try equal(1, out.len);
    try equal(partOf(copy, first, .macros).id, out[0].id);
    const restored = try Project.takeChain(alloc, copy, chain, "Connected");
    const second = Bundle.hidden(copy, restored).?;
    try expect(first != second);
    for ([_]u32{ first, second }) |number| {
        const send = partOf(copy, number, .board_split).id;
        const macro = partOf(copy, number, .macros).id;
        const link = copy.patch.leader(send, 3) orelse return error.NoMacro;
        try equal(macro, link.from);
        const ret = partOf(copy, number, .board_return).id;
        var branches: [2]bool = .{ false, false };
        for (copy.patch.cables.items) |c| if (c.to == ret and c.input < 2) {
            try expect(Bundle.within(copy, number, c.from));
            branches[c.input] = true;
        };
        try expect(branches[0] and branches[1]);
    }
}
