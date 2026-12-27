//! Splitting and layering in the window.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const Test = @import("tests.zig").Test;
const Split = Module.Zones;
const Which = Ui.Zones.Which;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

fn has(s: *const Session, from: u32, output: u8, to: u32, input: u8) bool {
    return for (s.patch.cables.items) |c| {
        if (std.meta.eql(c, .{ .from = from, .output = output, .to = to, .input = input })) break true;
    } else false;
}
fn blend(s: *const Session) *Module {
    for (s.patch.modules.items) |m| if (m.kind == .blend) return m;
    unreachable;
}

test "zones make a layer of the instrument that is there, and others join it" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.midi);
    t.ui.select(s, i);
    const synth = try s.load(i, .{ .kind = .sh101 }, null);
    const chorus = try s.load(i, .{ .kind = .chorus }, null);
    const chord = try s.load(i, .{ .kind = .chord }, null);
    var room: [Session.longest]u32 = undefined;
    const zones = try s.load(i, .{ .kind = .zones }, null);
    const mix = blend(s);
    try expect(has(s, chord.id, 0, zones.id, 0) and has(s, zones.id, 0, synth.id, 0) and has(s, synth.id, 0, mix.id, 0) and has(s, mix.id, 0, chorus.id, 0));
    // The devices and the effects have stayed.
    try std.testing.expectEqualSlices(u32, &.{chord.id}, s.devices(i, &room));
    try std.testing.expectEqualSlices(u32, &.{chorus.id}, s.chain(i, &room));
    try std.testing.expectEqualSlices(u32, &.{ zones.id, synth.id, mix.id }, s.instrument(i, &room));
    try equal(zones, try s.load(i, .{ .kind = .zones }, null));
    t.ui.tab = .devices;
    t.ui.low = true;
    t.ui.master = false;
    Ui.devices.reveal(t.ui, s, zones.id);
    // A line waits, and the next instrument goes there.
    const b = Which{ .id = zones.id, .zone = 1 };
    try t.click(.{ .zone = .{ .add = b } });
    try expect(std.meta.eql(t.ui.zones.waits, b));
    try t.ui.put(s, .{ .item = .{ .voice = .fm } });
    try equal(null, t.ui.zones.waits);
    try expect(s.heardBy(zones.id, 1).?.kind == .fm and s.patch.find(synth.id) != null);
    const count = s.patch.modules.items.len;
    // Another one takes its place, with all of its parts.
    _ = try s.layer(i, 1, .{ .kind = .wolf16 });
    try expect(s.heardBy(zones.id, 1).?.kind == .wolf16 and s.patch.modules.items.len < count);
    const drums = try s.layer(i, 2, .{ .kind = .drums });
    try expect(has(s, zones.id, 2, drums.id, 0) and has(s, drums.id, 0, mix.id, 2));
    const all = s.instrument(i, &room);
    try expect(all.len == 5 and all[0] == zones.id and all[4] == mix.id);
    // Something hears the drums now as well as the rest.
    try equal(0, s.unheard(i));
    t.render(2);
    // Its line takes the first one away, and gives its sound back with it.
    try t.click(.{ .zone = .{ .cut = .{ .id = zones.id, .zone = 0 } } });
    try expect(s.patch.find(synth.id) == null and s.heardBy(zones.id, 0) == null);
    _ = try t.spot(.{ .zone = .{ .add = .{ .id = zones.id, .zone = 0 } } });
    t.render(2);
    // Without the zones, everything hears everything.
    try s.removeModule(zones.id);
    try expect(has(s, chord.id, 0, drums.id, 0));
    try s.removeModule(mix.id);
    try expect(has(s, drums.id, 0, chorus.id, 0));
    t.render(2);
}
test "layers can be undone, saved and opened again" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .delphi }, null);
    try s.history.mark(s);
    const before = s.patch.modules.items.len;
    const zones = try s.divide(i);
    _ = try s.layer(i, 1, .{ .kind = .sh101 });
    zones.set(Split.at(0, .high), 59);
    zones.set(Split.at(1, .low), 60);
    try s.history.mark(s);
    const a = std.testing.allocator;
    const text = try Project.write(a, s);
    defer a.free(text);
    const again = try Project.read(a, 48000, text);
    defer again.destroy();
    const z = again.zonesOf(i).?;
    try expect(z.get(Split.at(0, .high)) == 59 and again.heardBy(z.id, 1).?.kind == .sh101);
    t.ui.command(s, .undo);
    try equal(before, s.patch.modules.items.len);
    try equal(null, s.zonesOf(i));
}
test "a drum rack goes on hearing only drums when something is layered on it" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .kind = .drums }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    const silent = s.unheard(i);
    _ = try s.divide(i);
    try equal(silent, s.unheard(i));
    _ = try s.layer(i, 1, .{ .kind = .sh101 });
    try equal(silent, s.unheard(i));
    try std.testing.expectError(error.NeedsInstrument, s.layer(i, 2, .{ .kind = .reverb }));
}
test "the panel of the zones drags its limits, switches layers off and takes what is dropped on it" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.midi);
    t.ui.select(s, i);
    _ = try s.load(i, .{ .kind = .sh101 }, null);
    const zones = try s.divide(i);
    for ([_]Ui.View{ .grid, .rack }) |v| {
        t.ui.view = v;
        t.ui.low = v == .grid;
        t.ui.tab = .devices;
        if (v == .rack) Ui.rack.reveal(t.ui, s, zones.id) else Ui.devices.reveal(t.ui, s, zones.id);
        const k = Split.at(1, .high);
        zones.set(k, 60);
        const at = try t.spot(.{ .knob = .{ .id = zones.id, .index = k } });
        t.drag(at, .{ at[0], at[1] - 40 });
        try expect(zones.get(k) > 60);
        var buf: [16]u8 = undefined;
        zones.set(k, 60);
        try std.testing.expectEqualStrings("C4", Ui.panel.valueOf(zones, k, &buf));
        const on = Split.at(0, .on);
        try t.click(.{ .choice = .{ .setting = .{ .id = zones.id, .index = on }, .by = 1 } });
        try equal(0, zones.get(on));
        try t.click(.{ .choice = .{ .setting = .{ .id = zones.id, .index = on }, .by = 1 } });
        try equal(1, zones.get(on));
        const row = try t.spot(.{ .zone = .{ .add = .{ .id = zones.id, .zone = 3 } } });
        const goal = t.ui.aim(s, .{ .pick = .{ .item = .{ .kind = .wolf16 } } }, row[0], row[1]).?;
        try expect(goal.fits and goal.to == .layer and goal.to.layer.zone == 3);
        // An effect belongs elsewhere.
        const other = t.ui.aim(s, .{ .pick = .{ .item = .{ .kind = .reverb } } }, row[0], row[1]).?;
        try expect(other.to != .layer);
    }
}
