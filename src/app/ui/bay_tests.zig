//! The patch bay, with the mouse and the keys, and a plug-in that is only here for tests.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const fake = @import("../../rack/plugin/fake.zig");
const Test = @import("tests.zig").Test;
const Plugin = Module.Plugin;
const Jack = Ui.Jack;
const Action = Ui.Action;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const Rig = struct {
    t: Test,
    m: *Module,
    p: *Plugin,
    fn init(f: Plugin.Format) !Rig {
        try fake.reset();
        const t = try Test.init();
        errdefer t.deinit();
        const m = try t.s.addPlugin(&fake.entry(f, .wide), 2);
        t.ui.view = .rack;
        t.ui.low = false;
        Ui.rack.reveal(t.ui, t.s, m.id);
        return .{ .t = t, .m = m, .p = m.state.plugin };
    }
    fn deinit(r: *const Rig) void {
        r.t.deinit();
    }
    fn click(r: *const Rig, what: Ui.Bay.Press) !void {
        try r.t.click(.{ .bay = what });
    }
    fn jack(r: *const Rig, output: bool, index: usize) Action {
        return .{ .jack = .{ .id = r.m.id, .output = output, .index = @intCast(index) } };
    }
    /// The place of a setting that can be turned, or of the meter.
    fn find(r: *const Rig, name: []const u8) u32 {
        for (r.p.parameters, 0..) |*x, i| if (std.mem.eql(u8, x.name.text(), name)) return @intCast(i);
        unreachable;
    }
};

test "the patch bay gives a plug-in's settings knobs and jacks, and takes them away" {
    for (fake.formats) |f| {
        const r = try Rig.init(f);
        defer r.deinit();
        const t = r.t;
        const s = t.s;
        const gain = r.find("Gain");
        const mode = r.find("Mode");
        try t.gone(.{ .bay = .close });
        try r.click(.{ .open = r.m.id });
        // Both have one of the first eight knobs.
        try r.click(.{ .knob = mode });
        try equal(null, r.p.knobFor(mode));
        const old = Ui.rack.box(t.ui, r.m.id).?.w;
        try r.click(.{ .in = mode });
        try equal(8, r.p.knobFor(mode).?);
        const jack = Plugin.cvJack(8);
        _ = try t.spot(r.jack(false, jack));
        _ = try t.spot(.{ .knob = .{ .id = r.m.id, .index = Plugin.first_knob + 8 } });
        _ = try t.spot(.{ .knob = .{ .id = r.m.id, .index = Plugin.amountAt(8) } });
        try expect(Ui.rack.box(t.ui, r.m.id).?.w > old);
        // The setting leaves one jack and comes in at another one.
        try r.click(.{ .out = gain });
        const tap = r.jack(true, Plugin.first_tap);
        const count = s.patch.cables.items.len;
        try t.pull(tap, r.jack(false, jack));
        try equal(count + 1, s.patch.cables.items.len);
        const c = s.patch.cables.items[count];
        try expect(c.output == Plugin.first_tap and c.input == jack);
        // Both jacks take their cables along.
        try r.click(.{ .out = gain });
        try equal(count, s.patch.cables.items.len);
        try t.gone(tap);
        try r.click(.{ .out = gain });
        try t.pull(tap, r.jack(false, jack));
        try r.click(.{ .knob = mode });
        try equal(count, s.patch.cables.items.len);
        try t.gone(r.jack(false, jack));
        // The first two jacks stay.
        try r.click(.{ .in = gain });
        try expect(t.ui.status.len > 0 and r.m.shows(false, 2));
        try r.click(.close);
        try t.gone(.{ .bay = .close });
        for (fake.all()) |*b| try equal(null, b.fault);
    }
}
test "every sound of a plug-in gets its jack in the patch bay" {
    const r = try Rig.init(.vst3);
    defer r.deinit();
    const t = r.t;
    try r.click(.{ .open = r.m.id });
    const first = Plugin.first_out;
    try t.gone(r.jack(true, first + 1));
    try r.click(.{ .jack = .{ .output = true, .index = first + 1 } });
    try r.click(.{ .jack = .{ .output = false, .index = Plugin.first_more } });
    const out = r.jack(true, first + 1);
    const count = t.s.patch.cables.items.len;
    // In a circle, which comes one block later.
    try t.pull(out, r.jack(false, Plugin.first_more));
    try equal(count + 1, t.s.patch.cables.items.len);
    t.render(2);
    _ = r.p.watch(r.m);
    t.render(2);
    _ = r.p.watch(r.m);
    t.render(2);
    try equal(0b0101, fake.body(0).on_out);
    try r.click(.{ .jack = .{ .output = true, .index = first + 1 } });
    try equal(count, t.s.patch.cables.items.len);
    try t.gone(out);
    try equal(null, fake.body(0).fault);
}
test "the patch bay finds a setting by its name, and moves it with and without a knob" {
    const r = try Rig.init(.clap);
    defer r.deinit();
    const t = r.t;
    const gain = r.find("Gain");
    const mode = r.find("Mode");
    const meter = r.find("Meter");
    try r.click(.{ .open = r.m.id });
    try r.click(.search);
    t.type_("ai");
    _ = try t.spot(.{ .bay = .{ .knob = gain } });
    try t.gone(.{ .bay = .{ .knob = mode } });
    // The space belongs to the search.
    t.type_(" g");
    _ = try t.spot(.{ .bay = .{ .knob = gain } });
    try expect(!t.s.engine.playing.load(.monotonic));
    try expect(t.ui.key(t.s, 0x1b, .{}));
    _ = try t.spot(.{ .bay = .{ .out = meter } });
    // A meter can only be looked at.
    try t.gone(.{ .bay = .{ .knob = meter } });
    try t.gone(.{ .bay = .{ .value = meter } });
    // Only what is on the module.
    try r.click(.{ .knob = mode });
    try r.click(.used);
    _ = try t.spot(.{ .bay = .{ .out = gain } });
    try t.gone(.{ .bay = .{ .out = mode } });
    try r.click(.used);
    // One without a knob goes to the plug-in at once, the other one through its knob.
    for ([_]u32{ mode, gain }) |i| {
        const at = try t.spot(.{ .bay = .{ .value = i } });
        t.drag(at, .{ at[0] + 200, at[1] });
        t.render(1);
        try equal(@as(f32, 1), r.p.shareOf(i));
    }
    try equal(1000, r.m.get(Plugin.first_knob + r.p.knobFor(gain).?));
    try expect(fake.body(0).mode == 3 and fake.body(0).gain == 2);
    _ = r.p.watch(r.m);
    try equal(null, r.p.asked);
    // Escape closes it, and it goes with its module.
    try expect(t.ui.key(t.s, 0x1b, .{}));
    try t.gone(.{ .bay = .close });
    try r.click(.{ .open = r.m.id });
    try t.s.removeModule(r.m.id);
    t.ui.draw(t.s);
    try equal(null, t.ui.bay.of);
}
test "a knob that a clip moves stays where it is" {
    const r = try Rig.init(.vst3);
    defer r.deinit();
    const t = r.t;
    const gain = r.find("Gain");
    const c = t.s.at(t.s.open).?.curves();
    const k = Session.Hands.Knob{ .id = r.m.id, .index = Plugin.first_knob };
    try expect(c.set(c.place(k, false).?, 0, 480, 4000) != null);
    try r.click(.{ .open = r.m.id });
    try r.click(.{ .knob = gain });
    try expect(r.p.knobFor(gain) == 0 and t.ui.status.len > 0);
}
test "a song keeps the jacks of a plug-in and the cables at them" {
    const r = try Rig.init(.vst3);
    defer r.deinit();
    const s = r.t.s;
    const mode = r.find("Mode");
    r.p.point(r.m, 1, null);
    const k = r.p.expose(r.m, mode).?;
    try equal(0, r.p.tell(r.find("Meter")).?);
    try s.connect(.{ .from = r.m.id, .output = Plugin.first_tap, .to = r.m.id, .input = @intCast(Plugin.cvJack(k)) });
    try s.connect(.{ .from = r.m.id, .output = Plugin.first_out + 1, .to = s.out.id, .input = 0 });
    r.p.shown_jacks.in.set(Plugin.first_more + 1);
    const a = std.testing.allocator;
    const text = try Project.write(a, s);
    defer a.free(text);
    const again = try Project.read(a, 48000, text);
    defer again.destroy();
    const n = for (again.patch.modules.items) |x| {
        if (x.kind == .plugin) break x;
    } else unreachable;
    try equal(r.p.face(), n.state.plugin.face());
    try equal(s.patch.cables.items.len, again.patch.cables.items.len);
    try same("Meter", n.jackName(true, Plugin.first_tap));
    try same("Mode", n.jackName(false, Plugin.cvJack(k)));
    try expect(n.shows(false, Plugin.first_more + 1) and !n.shows(false, Plugin.first_more));
    // It starts with those outputs that have a cable.
    var buf: [256]@import("../../rack/signal.zig").Pair = undefined;
    again.engine.render(&buf);
    try equal(0b0101, fake.body(0).on_out);
    const second = try Project.write(a, again);
    defer a.free(second);
    try same(text, second);
}
test "the patch bay keeps four snapshots of a plug-in, and a point goes from one to the other" {
    for (fake.formats) |f| {
        const r = try Rig.init(f);
        defer r.deinit();
        const t = r.t;
        const s = t.s;
        const near = std.testing.expectApproxEqAbs;
        const gain = r.find("Gain");
        const mode = r.find("Mode");
        const x = Plugin.first_morph;
        const pad = Action{ .stick = .{ .id = r.m.id, .first = x, .size = 64 } };
        try s.connect(.{ .from = r.m.id, .output = 0, .to = s.out.id, .input = 0 });
        try r.click(.{ .open = r.m.id });
        t.render(2);
        r.p.ask(gain, 0.25);
        r.p.ask(mode, 0);
        t.render(2);
        _ = r.p.watch(r.m);
        try t.gone(.{ .bay = .{ .recall = 0 } });
        try r.click(.{ .snap = 0 });
        // There is no way yet, and no knob for it.
        try t.gone(pad);
        try expect(r.m.hides(x) and !r.m.moves(x));
        r.p.ask(gain, 0.75);
        r.p.ask(mode, 1);
        t.render(2);
        _ = r.p.watch(r.m);
        try r.click(.{ .snap = 3 });
        t.render(2);
        try expect(r.m.get(x) == 1000 and r.m.get(x + 1) == 1000 and !r.m.hides(x) and r.m.shows(false, Plugin.morph_jack));
        try equal(@as(f32, 1.5), fake.body(0).gain);
        // Half way on both knobs is half way between the two.
        t.drag(try t.spot(pad), try t.spot(pad));
        t.render(2);
        try near(1, fake.body(0).gain, 0.02);
        try r.click(.{ .recall = 0 });
        t.render(2);
        try expect(fake.body(0).mode == 0 and @abs(fake.body(0).gain - 0.5) < 0.0001);
        // A knob on the panel has followed, and can be turned as ever.
        _ = r.p.watch(r.m);
        const k = r.p.knobFor(gain).?;
        try equal(250, r.m.get(Plugin.first_knob + k));
        r.m.set(Plugin.first_knob + k, 900);
        t.render(4);
        try near(1.8, fake.body(0).gain, 0.0001);
        // The same snapshot once more.
        try r.click(.{ .recall = 0 });
        t.render(2);
        try near(0.5, fake.body(0).gain, 0.0001);
        try r.click(.{ .drop = 3 });
        try t.gone(pad);
        try equal(null, fake.body(0).fault);
    }
}
test "a song keeps the snapshots of a plug-in, also while that is missing" {
    const r = try Rig.init(.clap);
    defer r.deinit();
    const s = r.t.s;
    const a = std.testing.allocator;
    r.t.render(2);
    try r.p.snap(1);
    r.p.ask(r.find("Gain"), 1);
    r.t.render(2);
    try r.p.snap(2);
    r.m.set(Plugin.first_morph, 300);
    const text = try Project.write(a, s);
    defer a.free(text);
    const again = try Project.read(a, 48000, text);
    defer again.destroy();
    const n = for (again.patch.modules.items) |x| {
        if (x.kind == .plugin) break x.state.plugin;
    } else unreachable;
    try expect(!n.has(0) and n.has(1) and n.has(2) and !n.has(3));
    const gain = r.find("Gain");
    try equal(@as(f32, 0.5), n.shots[1][gain].load(.monotonic));
    try equal(@as(f32, 1), n.shots[2][gain].load(.monotonic));
    const second = try Project.write(a, again);
    defer a.free(second);
    try same(text, second);
    // Somebody who does not have it hands everything on.
    const strange = try std.mem.replaceOwned(u8, a, text, "fake.wide", "fake.gone");
    defer a.free(strange);
    const without = try Project.read(a, 48000, strange);
    defer without.destroy();
    const third = try Project.write(a, without);
    defer a.free(third);
    try same(strange, third);
}

test "a patch for Pd is dropped on the window, tells what it wants and is allowed to" {
    const Pd = Plugin.Pd;
    if (!Pd.possible) return error.SkipZigTest;
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "part.pd", .data = "#N canvas 0 0 450 300 12;\n#X obj 20 20 inlet~;\n#X obj 20 50 outlet~;\n#X connect 0 0 1 0;\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Wants.pd", .data = "#N canvas 0 0 450 300 12;\n#X obj 20 20 adc~;\n#X obj 20 50 dac~;\n#X connect 0 0 1 0;\n#X obj 120 20 loadbang;\n#X msg 120 50 write made.txt;\n#X obj 120 80 text define words;\n#A set 1 2 3;\n#X connect 2 0 3 0;\n#X connect 3 0 4 0;\n#X obj 220 20 hsl 128 15 0 1 0 1 empty empty DEPTH 4 -9 0 11 #fcfcfc #000000 #000000 0 1;\n" });
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.view = .rack;
    t.ui.low = false;
    t.render(2);
    const base = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(base);
    const part = try std.fs.path.join(alloc, &.{ base, "part.pd" });
    defer alloc.free(part);
    const path = try std.fs.path.join(alloc, &.{ base, "Wants.pd" });
    defer alloc.free(path);
    const many = s.patch.modules.items.len;
    const main = t.ui.areas().main;
    const at = [2]i32{ main.x + @divTrunc(main.w, 2), main.y + @divTrunc(main.h, 2) };
    // What is made to be used in another patch is no device.
    t.ui.drop(s, at[0], at[1], &.{part});
    try equal(many, s.patch.modules.items.len);
    try expect(std.mem.find(u8, t.ui.status, "part of another patch") != null);
    t.ui.drop(s, at[0], at[1], &.{path});
    try equal(many + 1, s.patch.modules.items.len);
    const m = s.patch.modules.items[many];
    const pd = m.state.plugin.core.?.pd;
    try std.testing.expectEqualStrings("Wants", m.title());
    Ui.rack.reveal(t.ui, s, m.id);
    _ = pd.tick();
    t.render(2);
    try expect(pd.asks());
    try t.click(.{ .bay = .{ .open = m.id } });
    t.render(2);
    try t.click(.{ .bay = .allow });
    try expect(pd.free and !pd.asks());
    const text = try tmp.dir.readFileAlloc(io, "made.txt", alloc, .unlimited);
    defer alloc.free(text);
    try expect(std.mem.startsWith(u8, text, "1 2 3"));
    try t.click(.{ .bay = .allow });
    try expect(!pd.free);
    try t.click(.{ .bay = .reload });
    // EDIT is for whoever has the window.
    try t.click(.{ .edit = m.id });
    try equal(m.id, t.ui.asked);
}
