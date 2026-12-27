//! The macros in the window.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const fake = @import("../../rack/plugin/fake.zig");
const Test = @import("tests.zig").Test;
const Plugin = Module.Plugin;
const Which = Ui.Reins.Which;
const Setting = Ui.Setting;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const same = std.testing.expectEqualStrings;

const Rig = struct {
    t: Test,
    m: *Module,
    amp: *Module,
    fn init() !Rig {
        const t = try Test.init();
        errdefer t.deinit();
        const amp = try t.s.load(0, .{ .kind = .utility }, null);
        const m = try t.s.load(0, .{ .kind = .macros }, null);
        t.ui.tab = .devices;
        t.ui.low = true;
        Ui.devices.reveal(t.ui, t.s, m.id);
        try t.s.history.mark(t.s);
        return .{ .t = t, .m = m, .amp = amp };
    }
    fn deinit(r: *const Rig) void {
        r.t.deinit();
    }
    fn which(r: *const Rig, k: u8) Which {
        return .{ .id = r.m.id, .macro = k };
    }
    fn knob(r: *const Rig) Setting {
        // The first one that is a knob and that a clip can move.
        for (r.amp.about.params, 0..) |*p, i| if (p.labels == null and r.amp.moves(i)) return .{ .id = r.amp.id, .index = i };
        unreachable;
    }
};

test "a macro takes the knobs that somebody clicks, and lets go of them with another click" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const k = r.knob();
    const before = r.amp.get(k.index);
    try t.click(.{ .rein = .{ .link = r.which(1) } });
    try equal(r.m.id, t.ui.bay.of.?);
    Ui.devices.reveal(t.ui, s, r.amp.id);
    try t.click(.{ .knob = k });
    const rein = s.patch.leader(k.id, k.index).?;
    try expect(rein.from == r.m.id and rein.macro == 1);
    // The click itself has not turned it.
    try expect(t.ui.drag == .none and r.amp.get(k.index) == before);
    var buf: [48]u8 = undefined;
    try expect(Ui.Reins.nameOf(s, r.m.id, 1, &buf) != null);
    try equal(null, Ui.Reins.nameOf(s, r.m.id, 0, &buf));
    try t.click(.{ .knob = k });
    try equal(null, s.patch.leader(k.id, k.index));
    try t.click(.{ .knob = k });
    // Escape ends the waiting first, and then closes the list.
    try expect(t.ui.key(s, 0x1b, .{}));
    try expect(t.ui.reins.waits == null and t.ui.bay.of != null);
    // A drag on the macro in the list moves what it leads.
    const at = try t.spot(.{ .rein = .{ .macro = r.which(1) } });
    t.drag(at, .{ at[0] + 300, at[1] });
    try equal(1000, r.m.get(1));
    t.render(1);
    try near(@as(f32, @floatFromInt(r.amp.about.params[k.index].max)), r.amp.heard(k.index), 0.001);
    try equal(before, r.amp.get(k.index));
    // Now the way back, by its upper end.
    const high = try t.spot(.{ .rein = .{ .part = .{ .of = k, .what = .high } } });
    t.drag(high, .{ high[0] - 300, high[1] });
    try equal(0, s.patch.leader(k.id, k.index).?.high);
    t.render(1);
    try near(@as(f32, @floatFromInt(r.amp.about.params[k.index].min)), r.amp.heard(k.index), 0.001);
    try t.press(.{ .rein = .{ .part = .{ .of = k, .what = .high } } }, 2);
    try equal(1, s.patch.leader(k.id, k.index).?.high);
    const bend = try t.spot(.{ .rein = .{ .part = .{ .of = k, .what = .bend } } });
    t.drag(bend, .{ bend[0], bend[1] - 30 });
    try near(0.5, s.patch.leader(k.id, k.index).?.bend, 0.02);
    try t.click(.{ .rein = .{ .cut = k } });
    try equal(0, s.patch.reins.items.len);
    try expect(t.ui.key(s, 0x1b, .{}));
    try equal(null, t.ui.bay.of);
}
test "the list goes with its macros, and nothing waits any more" {
    const r = try Rig.init();
    defer r.deinit();
    try r.t.click(.{ .rein = .{ .link = r.which(0) } });
    try r.t.s.removeModule(r.m.id);
    r.t.ui.draw(r.t.s);
    _ = r.t.ui.tick(r.t.s);
    try expect(r.t.ui.reins.waits == null and r.t.ui.bay.of == null);
}
test "the links of the macros can be undone, are saved, and come along with a copy of the track" {
    const r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    const k = r.knob();
    const a = std.testing.allocator;
    const kit = for (s.patch.modules.items) |m| {
        if (m.kind == .drums) break m;
    } else unreachable;
    const drum = for (0..16) |i| {
        if (s.patch.onPad(kit.id, @intCast(i))) |m| break m;
    } else unreachable;
    try s.patch.lead(.{ .from = r.m.id, .macro = 2, .to = k.id, .index = @intCast(k.index), .low = 0.25, .high = 0.5, .bend = -0.5 });
    try s.patch.lead(.{ .from = r.m.id, .macro = 7, .to = drum.id, .index = 1 });
    try s.engine.publish(&s.patch);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(0, s.patch.reins.items.len);
    try expect(try s.history.redo(s));
    try equal(2, s.patch.reins.items.len);

    const text = try Project.write(a, s);
    defer a.free(text);
    const again = try Project.read(a, 48000, text);
    defer again.destroy();
    try equal(2, again.patch.reins.items.len);
    const second = try Project.write(a, again);
    defer a.free(second);
    try same(text, second);

    try Project.copyTrack(a, s, 0);
    try equal(4, s.patch.reins.items.len);
    const old = s.patch.leader(k.id, k.index).?.*;
    const new = &s.patch.reins.items[2];
    try expect(new.from != old.from and new.to != old.to and new.bend == old.bend and new.index == old.index);
    // Both ends are on the copy.
    try equal(s.stripOf(new.from).?, s.stripOf(new.to).?);
    const pad = s.patch.find(s.patch.reins.items[3].to).?;
    try expect(pad.parent != 0 and pad.parent != kit.id and pad.pad == drum.pad);
}
test "what moves in the window of a plug-in goes to the macro that waits" {
    for (std.enums.values(Plugin.Format)) |f| {
        try fake.reset();
        const r = try Rig.init();
        defer r.deinit();
        const s = r.t.s;
        const m = try s.addPlugin(&fake.entry(f, .effect), 2);
        const p = m.state.plugin;
        try s.connect(.{ .from = m.id, .output = 0, .to = s.out.id, .input = 0 });
        r.t.render(2);
        _ = s.tend();
        const gain = for (p.parameters, 0..) |*x, i| {
            if (std.mem.eql(u8, x.name.text(), "Gain")) break i;
        } else unreachable;
        // It has no knob yet.
        p.point(m, p.knobFor(gain).?, null);
        try r.t.click(.{ .rein = .{ .link = r.which(3) } });
        fake.body(0).ask(.{ .turn = 0.5 });
        r.t.render(2);
        _ = s.tend();
        _ = r.t.ui.tick(s);
        const k = p.knobFor(gain).?;
        try equal(3, s.patch.leader(m.id, Plugin.first_knob + k).?.macro);
        // Whoever goes on with it does not lose it again.
        fake.body(0).ask(.{ .turn = 0.75 });
        r.t.render(2);
        _ = s.tend();
        _ = r.t.ui.tick(s);
        try equal(1, s.patch.reins.items.len);
        // Its knob stays as long as the macro has it.
        r.t.ui.view = .rack;
        try r.t.click(.{ .rein = .{ .wait = r.which(3) } });
        r.t.ui.bay.of = m.id;
        try r.t.click(.{ .bay = .{ .knob = @intCast(gain) } });
        try equal(k, p.knobFor(gain).?);
        for (fake.all()) |*b| try equal(null, b.fault);
    }
}
