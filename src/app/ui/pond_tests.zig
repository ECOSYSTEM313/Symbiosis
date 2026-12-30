//! Tests of the page where patches for Pure Data are built, with the mouse and the keys.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Pond = Ui.Lab.Pond;
const Pd = Module.Plugin.Pd;
const Drawing = Pd.Drawing;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

fn make() !Test {
    if (!Pd.possible) return error.SkipZigTest;
    const t = try Test.init();
    t.ui.screen.resize(1440, 900);
    t.ui.low = false;
    return t;
}
fn begun(sort: Module.Plugin.Entry.Sort) !Test {
    const t = try make();
    errdefer t.deinit();
    t.ui.visit(t.s, .lab);
    try t.click(.{ .lab = .{ .pure = sort } });
    _ = run(t, 4);
    return t;
}
fn opened(t: Test) *Module {
    return t.s.patch.find(t.ui.lab.id).?;
}
fn pdOf(t: Test) *Pd {
    return opened(t).state.plugin.core.?.pd;
}
fn text(t: Test) []const u8 {
    return pdOf(t).package.files.items[0].data;
}
fn has(t: Test, part: []const u8, there: bool) !void {
    errdefer std.debug.print("{s}\n{s}\nstatus: {s}\n", .{ part, text(t), t.ui.status });
    try equal(there, std.mem.find(u8, text(t), part) != null);
}
/// Plays, and gives the page the time that it takes. The loudest that was heard.
fn run(t: Test, blocks: usize) f32 {
    var buf: [512]Pair = undefined;
    var most: f32 = 0;
    for (0..blocks) |_| {
        t.s.engine.render(&buf);
        for (buf) |x| most = @max(most, @reduce(.Max, @abs(x)));
        _ = t.ui.tick(t.s);
        t.s.engine.collect();
    }
    return most;
}
fn pond(t: Test, what: Pond.Press) !void {
    try t.click(.{ .lab = .{ .pond = what } });
}
/// The box that says this.
fn box(t: Test, says: []const u8) !u32 {
    t.ui.draw(t.s);
    const c = t.ui.lab.pond.canvas orelse return error.NothingOpen;
    for (c.boxes.items, 0..) |*b, i| {
        const x = try Drawing.shown(alloc, b);
        defer alloc.free(x);
        if (std.mem.eql(u8, x, says)) return @intCast(i);
    }
    std.debug.print("no box says {s}\n{s}\nstatus: {s}\n", .{ says, text(t), t.ui.status });
    return error.NoSuchBox;
}
/// Where to take a box: somewhere between its dots.
fn middle(t: Test, i: u32) [2]i32 {
    const l = &t.ui.lab.pond;
    const b = &l.canvas.?.boxes.items[i];
    return Pond.inWindow(t.ui, b.x + @divTrunc(l.nodes[i].w, 2), b.y + @divTrunc(l.nodes[i].h, 2));
}
fn clicks(t: Test, at: [2]i32, many: usize) void {
    t.ui.draw(t.s);
    for (1..many + 1) |n| {
        t.ui.down(t.s, at[0], at[1], n);
        t.ui.up(t.s, at[0], at[1]);
    }
}
fn take(t: Test, says: []const u8) !void {
    clicks(t, middle(t, try box(t, says)), 1);
}
fn cord(t: Test, from: []const u8, out: u16, to: []const u8, in: u16) !void {
    const a = try box(t, from);
    const b = try box(t, to);
    t.drag(Pond.dot(t.ui, .{ .box = a, .index = out }, true), Pond.dot(t.ui, .{ .box = b, .index = in }, false));
}
/// A double click on a bare place, and what is typed there.
fn write(t: Test, x: i32, y: i32, says: []const u8) !void {
    clicks(t, Pond.inWindow(t.ui, x + 6, y + 9), 2);
    try equal(.code, std.meta.activeTag(t.ui.typing));
    t.type_(says);
    enter(t);
    try equal(.none, std.meta.activeTag(t.ui.typing));
}
fn enter(t: Test) void {
    _ = t.ui.key(t.s, '\r', .{ .text = "\r" });
}
/// As the menu does it.
fn order(t: Test, what: Ui.Command) void {
    t.ui.command(t.s, what);
    t.ui.mark(t.s);
}
fn undo(t: Test) !void {
    try expect(try t.s.history.undo(t.s));
    _ = run(t, 2);
}

test "a new effect is a patch in the song, and boxes and cords are heard as they come" {
    const t = try begun(.effect);
    defer t.deinit();
    const m = opened(t);
    try equal(t.s.open.strip, t.s.chainOf(m.id).?);
    try expect(!pdOf(t).linked);
    try expect(run(t, 30) < 1e-4);
    // Written on a bare place. It says what it is, and has the dots of its kind.
    try write(t, 400, 200, "osc~ 440");
    try has(t, "obj 400 200 osc~ 440;", true);
    const osc = try box(t, "osc~ 440");
    try equal(2, t.ui.lab.pond.seen[osc].ins);
    try equal(1, t.ui.lab.pond.seen[osc].outs);
    try write(t, 400, 250, "*~ 0.1");
    try expect(run(t, 30) < 1e-4);
    const machine = pdOf(t).latest();
    try cord(t, "osc~ 440", 0, "*~ 0.1", 0);
    try cord(t, "*~ 0.1", 0, "dac~ 1 2", 0);
    _ = run(t, 30);
    const now = run(t, 30);
    try expect(now > 0.03 and now < 0.2);
    // Nothing had to begin anew for a cord.
    try equal(machine, pdOf(t).latest());
    // A sound has no business in an inlet for messages.
    try cord(t, "osc~ 440", 0, "*~ 0.1", 1);
    try expect(std.mem.find(u8, t.ui.status, "messages") != null);
    // Pulled out of the inlet, the cord goes.
    const to = Pond.dot(t.ui, .{ .box = try box(t, "*~ 0.1"), .index = 0 }, false);
    t.drag(to, .{ to[0] + 120, to[1] + 30 });
    _ = run(t, 60);
    try expect(run(t, 30) < 1e-3);
    // Undo and Redo know every step.
    try undo(t);
    _ = run(t, 60);
    try expect(run(t, 30) > 0.03);
    try undo(t);
    try undo(t);
    try undo(t);
    try has(t, "osc~ 440", true);
    try has(t, "*~ 0.1", false);
    try undo(t);
    try has(t, "osc~ 440", false);
    for (0..4) |_| try expect(try t.s.history.redo(t.s));
    _ = run(t, 60);
    try expect(run(t, 30) > 0.03);
    // A song keeps all of it.
    const saved = try Project.write(alloc, t.s);
    defer alloc.free(saved);
    const again = try Project.read(alloc, 48000, saved);
    defer again.destroy();
    try same(text(t), again.patch.find(m.id).?.state.plugin.core.?.pd.package.files.items[0].data);
}

test "boxes are moved, copied, doubled, cut and written anew" {
    const t = try begun(.effect);
    defer t.deinit();
    try write(t, 400, 60, "metro 500");
    const at = middle(t, try box(t, "metro 500"));
    t.drag(at, .{ at[0] + 40, at[1] + 100 });
    try has(t, "obj 440 160 metro 500;", true);
    // The arrows move what is chosen.
    _ = t.ui.key(t.s, 0xf702, .{});
    _ = t.ui.key(t.s, 0xf701, .{ .shift = true });
    try has(t, "obj 439 170 metro 500;", true);
    order(t, .duplicate);
    try has(t, "obj 459 190 metro 500;", true);
    order(t, .copy);
    order(t, .paste);
    try has(t, "obj 479 210 metro 500;", true);
    order(t, .cut);
    try has(t, "obj 479 210 metro 500;", false);
    try take(t, "metro 500");
    enter(t);
    try equal(.code, std.meta.activeTag(t.ui.typing));
    t.type_("metro 250");
    enter(t);
    try has(t, "metro 250;", true);
    // Escape leaves it as it was.
    clicks(t, middle(t, try box(t, "metro 250")), 2);
    t.type_("nonsense");
    _ = t.ui.key(t.s, 0x1b, .{});
    try has(t, "metro 250;", true);
    try has(t, "nonsense", false);
    // One that nobody knows stays there, and says so.
    try write(t, 400, 260, "crocodile~ 4");
    _ = run(t, 2);
    try expect(t.ui.lab.pond.seen[try box(t, "crocodile~ 4")].missing);
    try take(t, "crocodile~ 4");
    try expect(std.mem.find(u8, t.ui.status, "does not know") != null);
    order(t, .delete);
    try has(t, "crocodile", false);
    // The cords of the others lead to where they led before.
    try has(t, "#X connect 9 0 4 1;", true);
    order(t, .all);
    order(t, .delete);
    try equal(0, t.ui.lab.pond.canvas.?.boxes.items.len);
    try undo(t);
    try has(t, "adc~ 1 2", true);
}

test "the shelf is searched, a word is offered, and a double click goes on below" {
    const t = try begun(.effect);
    defer t.deinit();
    const l = &t.ui.lab.pond;
    try pond(t, .look_for);
    t.type_("can tune");
    const vcf = for (&Pond.objects.all, 0..) |*o, i| {
        if (std.mem.eql(u8, o.name, "vcf~")) break @as(u16, @intCast(i));
    } else unreachable;
    const saw = for (&Pond.objects.all, 0..) |*o, i| {
        if (std.mem.eql(u8, o.name, "phasor~")) break @as(u16, @intCast(i));
    } else unreachable;
    try t.gone(.{ .lab = .{ .pond = .{ .object = saw } } });
    const from = try t.spot(.{ .lab = .{ .pond = .{ .object = vcf } } });
    enter(t);
    t.drag(from, Pond.inWindow(t.ui, 420, 90));
    try has(t, "vcf~", true);
    try pond(t, .forget);
    try equal(0, l.words.len);
    // Tab takes the first word that is offered.
    clicks(t, Pond.inWindow(t.ui, 420, 200), 2);
    t.type_("phas");
    _ = t.ui.key(t.s, '\t', .{ .text = "\t" });
    enter(t);
    _ = try box(t, "phasor~");
    // What is taken from the shelf goes below what is chosen, with a cord.
    const osc = for (&Pond.objects.all, 0..) |*o, i| {
        if (std.mem.eql(u8, o.name, "dac~")) break @as(u16, @intCast(i));
    } else unreachable;
    try pond(t, .look_for);
    t.type_("dac~");
    enter(t);
    const many = l.canvas.?.cords.items.len;
    try t.press(.{ .lab = .{ .pond = .{ .object = osc } } }, 2);
    try equal(many + 1, l.canvas.?.cords.items.len);
    // Messages and comments are written the same way.
    try pond(t, .forget);
    try write(t, 420, 320, "msg 440 100");
    try has(t, "#X msg 420 320 440 100;", true);
    try write(t, 420, 360, "comment louder, please");
    try has(t, "#X text 420 360 louder \\, please", true);
}

test "a slider in the patch is a knob on the device, and both move together" {
    const t = try begun(.effect);
    defer t.deinit();
    const m = opened(t);
    const l = &t.ui.lab.pond;
    const p = m.state.plugin;
    try equal(1, p.parameters.len);
    try same("VOLUME", p.parameters[0].name.text());
    // Its name and its range are written below the patch.
    const slider = for (l.nodes, 0..) |*n, i| {
        if (n.control == .hsl) break @as(u32, @intCast(i));
    } else unreachable;
    clicks(t, middle(t, slider), 1);
    try pond(t, .{ .field = .name });
    t.ui.text = .{};
    t.type_("TIDE");
    enter(t);
    try pond(t, .{ .field = .high });
    t.ui.text = .{};
    t.type_("4");
    enter(t);
    _ = run(t, 4);
    try same("TIDE", p.parameters[0].name.text());
    try has(t, "hsl 128 15 0 4 ", true);
    try pond(t, .{ .field = .high });
    t.ui.text = .{};
    t.type_("much");
    enter(t);
    try expect(std.mem.find(u8, t.ui.status, "number") != null);
    try has(t, "hsl 128 15 0 4 ", true);
    // Undo gives it back the name, and the place on the panel.
    try undo(t);
    try undo(t);
    try same("VOLUME", p.parameters[0].name.text());
    try equal(Module.Plugin.full, m.get(Module.Plugin.first_knob + p.knobFor(0).?));
    for (0..2) |_| {
        try expect(try t.s.history.redo(t.s));
        _ = run(t, 4);
    }
    try same("TIDE", p.parameters[0].name.text());
    // In PLAY the mouse is a finger on it.
    try pond(t, .{ .play = true });
    const b = &l.canvas.?.boxes.items[slider];
    t.ui.draw(t.s);
    t.drag(Pond.inWindow(t.ui, b.x + 20, b.y + 8), Pond.inWindow(t.ui, b.x + 67, b.y + 8));
    _ = run(t, 40);
    const k = p.knobFor(0).?;
    const at: f32 = @as(f32, @floatFromInt(m.get(Module.Plugin.first_knob + k))) / 1000;
    try expect(at > 0.4 and at < 0.6);
    try expect(l.values[slider].known and @abs(l.values[slider].value - 4 * at) < 0.1);
    // Nothing was moved or written by that.
    try has(t, "obj 260 90 hsl", true);
    // The knob of the device moves the slider as well.
    m.set(Module.Plugin.first_knob + k, 250);
    _ = run(t, 40);
    try expect(@abs(l.values[slider].value - 1) < 0.05);
    try expect(t.ui.key(t.s, 0x1b, .{}));
    try expect(!l.play);
}

test "messages, switches and numbers answer to the mouse, and show what comes" {
    const t = try begun(.effect);
    defer t.deinit();
    const l = &t.ui.lab.pond;
    try write(t, 420, 60, "msg 7");
    try write(t, 420, 110, "number");
    try write(t, 420, 160, "tgl");
    const c = l.canvas.?;
    const number: u32 = @intCast(c.boxes.items.len - 2);
    const toggle = number + 1;
    try equal(.number, c.boxes.items[number].kind);
    const message = number - 1;
    t.ui.draw(t.s);
    t.drag(Pond.dot(t.ui, .{ .box = message, .index = 0 }, true), Pond.dot(t.ui, .{ .box = number, .index = 0 }, false));
    t.ui.draw(t.s);
    t.drag(Pond.dot(t.ui, .{ .box = number, .index = 0 }, true), Pond.dot(t.ui, .{ .box = toggle, .index = 0 }, false));
    try pond(t, .{ .play = true });
    clicks(t, middle(t, message), 1);
    _ = run(t, 20);
    try equal(7, l.values[number].value);
    try expect(l.values[toggle].value != 0);
    clicks(t, middle(t, toggle), 1);
    _ = run(t, 20);
    try equal(0, l.values[toggle].value);
    // A number is dragged up and down.
    t.ui.draw(t.s);
    const at = middle(t, number);
    t.drag(at, .{ at[0], at[1] - 12 });
    _ = run(t, 20);
    try equal(19, l.values[number].value);
}

test "boxes go into a patch of their own, and it sounds the same" {
    const t = try begun(.effect);
    defer t.deinit();
    const l = &t.ui.lab.pond;
    try write(t, 420, 60, "osc~ 440");
    try write(t, 420, 110, "*~ 0.1");
    try cord(t, "osc~ 440", 0, "*~ 0.1", 0);
    try cord(t, "*~ 0.1", 0, "dac~ 1 2", 0);
    _ = run(t, 60);
    const before = run(t, 30);
    // A frame around both of them.
    t.ui.draw(t.s);
    t.drag(Pond.inWindow(t.ui, 410, 50), Pond.inWindow(t.ui, 520, 140));
    try equal(2, l.chosen.count());
    try pond(t, .wrap);
    try has(t, "restore", true);
    _ = run(t, 60);
    try expect(@abs(run(t, 30) - before) < 0.01);
    // Inside of it.
    const i = l.chosen.first().?;
    clicks(t, middle(t, @intCast(i)), 2);
    try equal(1, l.deep);
    _ = try box(t, "outlet~");
    try take(t, "osc~ 440");
    order(t, .delete);
    _ = run(t, 60);
    try expect(run(t, 30) < 1e-3);
    try undo(t);
    try equal(1, l.deep);
    _ = run(t, 60);
    try expect(run(t, 30) > 0.03);
    try pond(t, .{ .up = 0 });
    try equal(0, l.deep);
    _ = try box(t, "dac~ 1 2");
}

test "the voices of a clone are open to everybody who builds" {
    const t = try make();
    defer t.deinit();
    const e = Module.Plugin.Entry{ .id = .{ .pd = .from("Sea Anemone") }, .name = .from("Sea Anemone"), .sort = .instrument, .path = Pd.own ++ "Sea Anemone" };
    try t.ui.put(t.s, .{ .item = .{ .plugin = &e } });
    const m = for (t.s.patch.modules.items) |m| {
        if (Pond.isPatch(m)) break m;
    } else return error.NoPatch;
    // The button on the device leads here.
    Ui.rack.reveal(t.ui, t.s, m.id);
    t.ui.visit(t.s, .rack);
    Ui.rack.reveal(t.ui, t.s, m.id);
    try t.click(.{ .lab = .{ .open = m.id } });
    try equal(Ui.View.lab, t.ui.view);
    _ = run(t, 4);
    const voice = try box(t, "clone -s 1 anemone-voice 8");
    clicks(t, middle(t, voice), 2);
    const l = &t.ui.lab.pond;
    try equal(1, l.deep);
    try expect(l.shared);
    try expect(l.seen.len > 0 and l.seen.len == l.nodes.len);
    try write(t, 500, 40, "comment a voice");
    try same("anemone-voice.pd", pdOf(t).package.files.items[1].name);
    try expect(std.mem.find(u8, pdOf(t).package.files.items[1].data, "a voice") != null);
    try has(t, "a voice", false);
}

test "a patch that follows a file is not written there, and one that goes away is let go" {
    const t = try make();
    defer t.deinit();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const first = "#N canvas 0 0 450 300 12;\n#X obj 20 20 adc~;\n#X obj 20 60 dac~;\n#X connect 0 0 1 0;\n";
    try tmp.dir.writeFile(io, .{ .sub_path = "Mine.pd", .data = first });
    const base = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(base);
    const path = try std.fs.path.join(alloc, &.{ base, "Mine.pd" });
    defer alloc.free(path);
    t.ui.view = .rack;
    const main = t.ui.areas().main;
    t.ui.drop(t.s, main.x + @divTrunc(main.w, 2), main.y + @divTrunc(main.h, 2), &.{path});
    const m = t.s.patch.modules.items[t.s.patch.modules.items.len - 1];
    try expect(Pond.isPatch(m) and m.state.plugin.core.?.pd.linked);
    Ui.Lab.open(t.ui, t.s, m.id);
    try write(t, 200, 100, "noise~");
    try expect(!pdOf(t).linked);
    try has(t, "noise~", true);
    const there = try tmp.dir.readFileAlloc(io, "Mine.pd", alloc, .unlimited);
    defer alloc.free(there);
    try same(first, there);
    // Undo goes back to the file, and Redo to what the song has.
    try undo(t);
    try expect(pdOf(t).linked);
    try has(t, "noise~", false);
    try expect(try t.s.history.redo(t.s));
    _ = run(t, 2);
    try expect(!pdOf(t).linked);
    try has(t, "noise~", true);
    // The module goes while its page is open.
    try t.s.removeModule(m.id);
    _ = run(t, 4);
    t.ui.draw(t.s);
    // Without it, there is the page where one begins.
    _ = try t.spot(.{ .lab = .{ .pure = .effect } });
}

test "whatever the mouse and the keys do, the patch can be read and runs" {
    try stir(1);
}
test "and so it is with other hands" {
    try stir(2);
}
fn stir(seed: u64) !void {
    const t = try begun(if (seed % 2 == 0) .effect else .instrument);
    defer t.deinit();
    var random = std.Random.DefaultPrng.init(seed);
    const r = random.random();
    const a = t.ui.areas().main;
    for (0..220) |_| {
        if (t.s.patch.find(t.ui.lab.id) == null or t.ui.lab.starts) {
            t.ui.visit(t.s, .lab);
            if (Ui.Lab.inSight(t.ui, t.s)) try t.click(.{ .lab = .start });
            try t.click(.{ .lab = .{ .pure = .effect } });
        }
        t.ui.draw(t.s);
        const x = a.x - 230 + r.intRangeLessThan(i32, 0, a.w + 230);
        const y = a.y + r.intRangeLessThan(i32, 0, a.h);
        // Most of it goes where the boxes are.
        const l = &t.ui.lab.pond;
        const near: [2]i32 = if (l.nodes.len > 0) middle(t, r.uintLessThan(u32, @intCast(l.nodes.len))) else .{ x, y };
        const from = [2]i32{ near[0] + r.intRangeAtMost(i32, -14, 14), near[1] + r.intRangeAtMost(i32, -10, 10) };
        switch (r.uintLessThan(u8, 13)) {
            0...3 => t.drag(from, .{ a.x + r.intRangeLessThan(i32, 0, 700), a.y + r.intRangeLessThan(i32, 30, 500) }),
            4 => t.drag(.{ x, y }, from),
            5 => clicks(t, from, 2),
            6 => clicks(t, .{ x, y }, 2),
            7, 8 => {
                const words = [_][]const u8{ "osc~", " ", "msg", "4", "pd", "\r", "\t", "inlet~", "outlet", "hsl", ";", ",", "$1", "\\", "clone", "ä", "#", "delwrite~ a 100", "noteout" };
                const w = words[r.uintLessThan(usize, words.len)];
                if (t.ui.typing != .none) _ = t.ui.key(t.s, w[0], .{ .text = w, .shift = r.boolean() });
            },
            9 => if (t.ui.typing != .none or t.ui.focus == .lab) {
                const keys = [_]u16{ 0xf700, 0xf701, 0xf702, 0xf703, 0x7f, 0x1b, '\r', 0xf728 };
                _ = t.ui.key(t.s, keys[r.uintLessThan(usize, keys.len)], .{ .shift = r.boolean() });
            },
            10 => order(t, ([_]Ui.Command{ .undo, .redo, .duplicate, .undo, .copy, .paste, .all, .rename, .group, .delete, .cut })[r.uintLessThan(usize, 11)]),
            11 => t.ui.wheel(t.s, x, y, r.intRangeAtMost(i32, -50, 50), r.intRangeAtMost(i32, -50, 50)),
            else => if (Ui.Lab.inSight(t.ui, t.s)) try pond(t, .{ .play = r.boolean() }),
        }
        _ = run(t, 1);
    }
    for (t.s.patch.modules.items) |m| if (Pond.isPatch(m)) for (m.state.plugin.core.?.pd.package.files.items) |f| {
        var d = try Drawing.read(alloc, f.data);
        defer d.deinit();
        const again = try d.write(alloc);
        defer alloc.free(again);
        try same(f.data, again);
    };
}

/// A new patch with everything taken out of it.
fn bare() !Test {
    const t = try begun(.effect);
    errdefer t.deinit();
    t.ui.draw(t.s);
    clicks(t, Pond.inWindow(t.ui, 900, 20), 1);
    order(t, .all);
    order(t, .delete);
    try equal(0, cords(t));
    return t;
}
/// The middle of the cord between two boxes, in the window.
fn onCord(t: Test, from: []const u8, to: []const u8, in: u16) ![2]i32 {
    const a = Pond.dot(t.ui, .{ .box = try box(t, from), .index = 0 }, true);
    const b = Pond.dot(t.ui, .{ .box = try box(t, to), .index = in }, false);
    return .{ @divTrunc(a[0] + b[0], 2), @divTrunc(a[1] + b[1], 2) };
}
fn cords(t: Test) usize {
    t.ui.draw(t.s);
    return t.ui.lab.pond.canvas.?.cords.items.len;
}
fn types(t: Test, says: []const u8) !void {
    try equal(.code, std.meta.activeTag(t.ui.typing));
    t.type_(says);
    enter(t);
}

test "a box goes into the middle of a cord, by writing on it or by dropping it there" {
    const t = try bare();
    defer t.deinit();
    try write(t, 400, 60, "osc~ 440");
    try write(t, 400, 360, "dac~ 1 2");
    try cord(t, "osc~ 440", 0, "dac~ 1 2", 0);
    _ = run(t, 30);
    const loud_ = run(t, 30);
    try expect(loud_ > 0.5);
    // A double click on the cord, and what is written stands in it.
    clicks(t, try onCord(t, "osc~ 440", "dac~ 1 2", 0), 2);
    try types(t, "*~ 0.1");
    try equal(2, cords(t));
    _ = run(t, 30);
    const now = run(t, 30);
    try expect(now > 0.03 and now < 0.2);
    // One that has no cords, dropped on one, goes in as well.
    try write(t, 600, 60, "lop~ 8000");
    const at = middle(t, try box(t, "lop~ 8000"));
    t.drag(at, try onCord(t, "*~ 0.1", "dac~ 1 2", 0));
    try equal(3, cords(t));
    // What cannot take a sound stays beside it, and the cord is whole.
    try write(t, 600, 60, "metro 100");
    t.drag(middle(t, try box(t, "metro 100")), try onCord(t, "osc~ 440", "*~ 0.1", 0));
    try equal(3, cords(t));
    try expect(std.mem.find(u8, t.ui.status, "fit") != null);
}

test "a cord pulled into the open asks for its box, and a stroke with Option cuts cords" {
    const t = try bare();
    defer t.deinit();
    try write(t, 400, 60, "osc~ 440");
    const from = Pond.dot(t.ui, .{ .box = try box(t, "osc~ 440"), .index = 0 }, true);
    t.drag(from, .{ from[0] + 10, from[1] + 90 });
    try types(t, "*~ 0.1");
    try equal(1, cords(t));
    // From an inlet it asks for where to come from.
    try write(t, 700, 300, "dac~ 1 2");
    const in = Pond.dot(t.ui, .{ .box = try box(t, "dac~ 1 2"), .index = 1 }, false);
    t.drag(in, .{ in[0] + 80, in[1] - 80 });
    try types(t, "noise~");
    try equal(2, cords(t));
    // The stroke crosses one of the two.
    const mid = try onCord(t, "osc~ 440", "*~ 0.1", 0);
    t.ui.twin = true;
    t.drag(.{ mid[0] - 40, mid[1] }, .{ mid[0] + 40, mid[1] });
    t.ui.twin = false;
    try equal(1, cords(t));
    try expect(std.mem.find(u8, t.ui.status, "cut") != null);
    try undo(t);
    try equal(2, cords(t));
}

test "chosen boxes get cords in a row and are put into line" {
    const t = try bare();
    defer t.deinit();
    try write(t, 400, 60, "osc~ 440");
    try write(t, 430, 120, "*~ 0.1");
    try write(t, 380, 190, "dac~ 1 2");
    order(t, .all);
    _ = t.ui.key(t.s, 't', .{ .text = "t" });
    _ = run(t, 2);
    t.ui.draw(t.s);
    const c = t.ui.lab.pond.canvas.?;
    for ([_][]const u8{ "osc~ 440", "*~ 0.1", "dac~ 1 2" }) |name| try equal(380, c.boxes.items[try box(t, name)].x);
    order(t, .all);
    _ = t.ui.key(t.s, 'j', .{ .text = "j" });
    // The sound goes to both sides.
    try equal(3, cords(t));
    _ = run(t, 30);
    try expect(run(t, 30) > 0.03);
    // Side by side they stay a row.
    try write(t, 100, 500, "bng");
    try write(t, 300, 505, "print");
    t.drag(Pond.inWindow(t.ui, 60, 470), Pond.inWindow(t.ui, 420, 540));
    try equal(2, t.ui.lab.pond.chosen.count());
    _ = t.ui.key(t.s, 't', .{ .text = "t" });
    _ = run(t, 2);
    t.ui.draw(t.s);
    const d = t.ui.lab.pond.canvas.?;
    var rows: [2]i32 = undefined;
    var n: usize = 0;
    for (d.boxes.items, 0..) |*b, i| if (t.ui.lab.pond.chosen.has(i)) {
        rows[n] = b.y;
        n += 1;
    };
    try equal(rows[0], rows[1]);
}

test "what is offered finds objects by what they do, and names that the patch has" {
    const t = try bare();
    defer t.deinit();
    try write(t, 400, 60, "s~ bus");
    try write(t, 400, 120, "delwrite~ echo 500");
    clicks(t, Pond.inWindow(t.ui, 406, 249), 2);
    t.type_("r~ ");
    _ = t.ui.key(t.s, '\t', .{});
    enter(t);
    try has(t, "r~ bus;", true);
    clicks(t, Pond.inWindow(t.ui, 406, 309), 2);
    t.type_("delread4~ e");
    _ = t.ui.key(t.s, '\t', .{});
    enter(t);
    try has(t, "delread4~ echo;", true);
    // At the right edge the words can be read and clicked, and writing goes on.
    clicks(t, Pond.inWindow(t.ui, 560, 429), 2);
    t.type_("phas");
    try t.press(.{ .lab = .{ .pond = .{ .offer = 0 } } }, 1);
    try expect(t.ui.typing == .code);
    t.type_(" 220");
    enter(t);
    try has(t, "phasor~ 220;", true);
    // No object begins with this, but one says that it is one.
    clicks(t, Pond.inWindow(t.ui, 406, 369), 2);
    t.type_("reverb");
    _ = t.ui.key(t.s, '\t', .{});
    enter(t);
    try has(t, "rev3~;", true);
}
