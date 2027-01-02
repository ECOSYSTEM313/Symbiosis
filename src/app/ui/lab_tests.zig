//! Tests of the lab, with the mouse and the keys.
const std = @import("std");
const protein = @import("protein");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const voice = @import("../voice.zig");
const Module = @import("../../rack/module.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Lab = Ui.Lab;
const Protein = Module.Protein;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

fn opened(t: Test) *Module {
    return t.s.patch.find(t.ui.lab.id).?;
}
fn text(t: Test) []const u8 {
    return opened(t).state.protein.text.bytes;
}
fn has(t: Test, part: []const u8) !void {
    errdefer std.debug.print("{s}\nstatus: {s}\n", .{ text(t), t.ui.status });
    try expect(std.mem.find(u8, text(t), part) != null);
}
fn lab(t: Test, what: Lab.Press) !void {
    try t.click(.{ .lab = what });
}
fn copyOf(t: Test, name: []const u8) !void {
    t.ui.visit(t.s, .lab);
    if (Lab.inSight(t.ui, t.s)) try lab(t, .start);
    for (t.ui.lab.shapes.all, 0..) |x, i| if (std.mem.eql(u8, x.name, name)) return lab(t, .{ .copy = @intCast(i) });
    return error.NoSuchShape;
}
fn node(t: Test, name: []const u8) !u8 {
    for (t.ui.lab.nodes[0..t.ui.lab.count], 0..) |*n, i| if (std.mem.eql(u8, n.name.text(), name)) return @intCast(i);
    std.debug.print("no box is called {s}\n{s}\n", .{ name, text(t) });
    return error.NoSuchBox;
}
fn plug(t: Test, from: []const u8, to: []const u8, row: u8) !void {
    try t.pull(.{ .lab = .{ .out = try node(t, from) } }, .{ .lab = .{ .into = .{ .node = try node(t, to), .row = row } } });
}
/// Writes into something on the sheet that takes two clicks.
fn fill(t: Test, what: Lab.Press, new: []const u8) !void {
    try t.press(.{ .lab = what }, 2);
    try equal(.field, std.meta.activeTag(t.ui.typing));
    t.ui.text = .{};
    t.type_(new);
    _ = t.ui.key(t.s, '\r', .{ .text = "\r" });
}
fn put(t: Test, op: protein.Op, x: i32, y: i32) !void {
    const from = try t.spot(.{ .lab = .{ .block = op } });
    const a = t.ui.areas().main;
    t.drag(from, .{ a.x + x, a.y + y });
}
fn loud(t: Test, blocks: usize) f32 {
    var buf: [512]Pair = undefined;
    var most: f32 = 0;
    for (0..blocks) |_| {
        t.s.engine.render(&buf);
        for (buf) |x| most = @max(most, @reduce(.Max, @abs(x)));
    }
    return most;
}
fn make() !Test {
    const t = try Test.init();
    t.ui.screen.resize(1440, 900);
    t.ui.low = false;
    return t;
}

test "a new effect stands on the open track, and is built with the mouse" {
    const t = try make();
    defer t.deinit();
    try t.click(.{ .view = .lab });
    try expect(t.ui.lab.starts);
    try lab(t, .{ .fresh = .effect });
    const m = opened(t);
    try equal(Module.Kind.protein_effect, m.kind);
    try equal(t.s.open.strip, t.s.chainOf(m.id).?);
    // Only what suits an effect is there.
    try t.gone(.{ .lab = .{ .block = .saw } });
    try put(t, .low, 420, 200);
    try has(t, "low2 = low(in, 1000, 0)\n");
    // From the box to what comes out, whose formula takes one more.
    try plug(t, "low2", "out", 0);
    try has(t, "out = in + low2\n");
    // The cable from the sound comes out, and goes nowhere.
    const a = t.ui.areas().main;
    t.drag(try t.spot(.{ .lab = .{ .into = .{ .node = try node(t, "out"), .row = 1 } } }), .{ a.x + 60, a.y + 480 });
    try has(t, "out = 0 + low2\n");
    // Each of these is one step.
    try expect(try t.s.history.undo(t.s));
    try has(t, "out = in + low2\n");
    try expect(try t.s.history.undo(t.s));
    try expect(try t.s.history.undo(t.s));
    try expect(std.mem.find(u8, text(t), "low2") == null);
    for (0..3) |_| try expect(try t.s.history.redo(t.s));
    try has(t, "out = 0 + low2\n");
    // Numbers and formulas are written into a box.
    try fill(t, .{ .value = .{ .node = try node(t, "low2"), .row = 1 } }, "hz(1) + 10");
    try has(t, "low2 = low(in, hz(1) + 10, 0)\n");
    try fill(t, .{ .value = .{ .node = try node(t, "low2"), .row = 0 } }, "nothing");
    try has(t, "low2 = low(in, hz(1) + 10, 0)\n");
    try expect(std.mem.find(u8, t.ui.status, "nothing") != null);
    // A knob, and its cable.
    t.drag(try t.spot(.{ .lab = .knob }), .{ a.x + 100, a.y + 500 });
    try plug(t, "knob1", "low2", 2);
    try has(t, "low2 = low(in, hz(1) + 10, knob1)\n");
    const k = try t.spot(.{ .knob = .{ .id = m.id, .index = 0 } });
    t.drag(k, .{ k[0] + 400, k[1] });
    try equal(1000, m.get(0));
    // Its name, on the sheet.
    const p = try t.spot(.{ .lab = .{ .node = try node(t, "low2") } });
    try expect(p[1] > 0);
    t.ui.lab.chosen = .from("low2");
    t.ui.focus = .lab;
    t.ui.command(t.s, .rename);
    t.ui.text = .{};
    t.type_("warm\r");
    try has(t, "out = 0 + warm\n");
    try same("warm", t.ui.lab.chosen.text());
    t.ui.command(t.s, .duplicate);
    try has(t, "warm1 = low(in, hz(1) + 10, knob1)\n");
    t.ui.command(t.s, .delete);
    try expect(std.mem.find(u8, text(t), "warm1") == null);
    // What comes out cannot go.
    t.ui.lab.chosen = .from("out");
    t.ui.command(t.s, .delete);
    try has(t, "out = 0 + warm\n");
}
test "a double click on the sheet takes the name of a block or a formula" {
    const t = try make();
    defer t.deinit();
    try copyOf(t, "Riverbed");
    try equal(Module.Kind.protein_filter, opened(t).kind);
    try fill(t, .canvas, "notch");
    try has(t, "notch1 = notch(in, 1000, 0.3)\n");
    try fill(t, .canvas, "notch1 * 0.5 + in");
    try has(t, "sum1 = notch1 * 0.5 + in\n");
    // A filter gets no oscillators, so this is a name that nobody has.
    try fill(t, .canvas, "saw");
    try expect(std.mem.find(u8, text(t), "saw") == null);
    try expect(t.ui.status.len > 0);
    // Esc leaves everything as it was.
    const before = opened(t).state.protein.text;
    try t.press(.{ .lab = .canvas }, 2);
    t.type_("hz");
    _ = t.ui.key(t.s, 0x1b, .{});
    try equal(before, opened(t).state.protein.text);
}
test "a cable that goes backwards is a frame late, and one that would break everything is refused" {
    const t = try make();
    defer t.deinit();
    t.ui.visit(t.s, .lab);
    try lab(t, .{ .fresh = .effect });
    try fill(t, .canvas, "in * 0.5");
    try fill(t, .canvas, "sum1 * 0.5");
    try plug(t, "sum2", "sum1", 0);
    try has(t, "sum1 = in * 0.5 + prev(sum2)\n");
    try expect(std.mem.find(u8, t.ui.status, "circle") != null);
    try plug(t, "sum2", "out", 0);
    // Twice as loud each time around.
    try fill(t, .{ .value = .{ .node = try node(t, "sum2"), .row = 0 } }, "sum1 * 4");
    try has(t, "sum2 = sum1 * 0.5\n");
    try expect(std.mem.find(u8, t.ui.status, "out of hand") != null);
}
test "the text is tried when the keys rest, and one with a mistake does not play" {
    const t = try make();
    defer t.deinit();
    t.ui.visit(t.s, .lab);
    try lab(t, .{ .fresh = .osc });
    // On a track of its own, because the open one has an instrument.
    try equal(2, t.s.strips.items.len);
    const m = opened(t);
    const p = m.state.protein;
    try t.click(.{ .lab = .code });
    try equal(.code, std.meta.activeTag(t.ui.typing));
    const l = &t.ui.lab;
    l.script.all();
    t.type_("protein osc Mine\nknob level 0 to 1 at 0.25\nout = saw(pitch) * level\n");
    try expect(l.dirty);
    try same("New oscillator", p.name.text());
    l.due = 0;
    _ = t.ui.tick(t.s);
    try expect(!l.dirty);
    try same("Mine", m.title());
    try equal(250, m.get(0));
    // Space is a letter now, and no key plays anything.
    try expect(t.s.where() == null);
    const good = p.text;
    t.type_("x = 3 +");
    l.due = 0;
    _ = t.ui.tick(t.s);
    try expect(l.dirty and l.wrong.len > 0);
    try equal(3, l.row.?);
    try equal(good, p.text);
    t.ui.draw(t.s);
    // The patch waits until the text is mended.
    _ = t.ui.key(t.s, 0x1b, .{});
    try equal(.none, std.meta.activeTag(t.ui.typing));
    try lab(t, .{ .node = try node(t, "out") });
    try t.press(.{ .lab = .{ .block = .noise } }, 2);
    try equal(good, p.text);
    try expect(std.mem.find(u8, t.ui.status, "mistake") != null);
    // Another Protein is opened, and the text is still there when this one comes back.
    const id = m.id;
    try copyOf(t, "Kelp");
    try expect(!l.dirty);
    Lab.open(t.ui, t.s, id);
    try expect(l.dirty);
    try expect(std.mem.endsWith(u8, l.script.text.items, "x = 3 +"));
    // Undo is about the text while it has the keys, and brings the good one back.
    try t.click(.{ .lab = .code });
    t.ui.command(t.s, .undo);
    try same(protein.Program.body(good.bytes), l.script.text.items);
    try expect(t.ui.typing == .code);
    l.due = 0;
    _ = t.ui.tick(t.s);
    try expect(!l.dirty and l.wrong.len == 0);
}
test "words are offered while somebody writes, and text goes in and out" {
    const t = try make();
    defer t.deinit();
    try copyOf(t, "Canyon Wren");
    const l = &t.ui.lab;
    try t.click(.{ .lab = .code });
    l.script.at = l.script.text.items.len;
    l.script.other = l.script.at;
    t.type_("\nx = lad");
    _ = try t.spot(.{ .lab = .{ .accept = 0 } });
    _ = t.ui.key(t.s, '\t', .{ .text = "\t" });
    try expect(std.mem.endsWith(u8, l.script.text.items, "x = ladder("));
    try t.gone(.{ .lab = .{ .accept = 0 } });
    t.ui.command(t.s, .all);
    t.ui.command(t.s, .copy);
    const n = l.script.text.items.len;
    t.ui.command(t.s, .cut);
    try equal(0, l.script.text.items.len);
    t.ui.command(t.s, .paste);
    t.ui.command(t.s, .paste);
    try equal(2 * n, l.script.text.items.len);
}
test "a Protein that breaks falls silent alone, and can be woken" {
    const t = try make();
    defer t.deinit();
    t.ui.visit(t.s, .lab);
    try lab(t, .{ .fresh = .effect });
    const p = opened(t).state.protein;
    // It grows so slowly that no trial finds it.
    t.ui.lab.script.all();
    t.ui.typing = .code;
    t.type_("protein effect Slow\nx = prev(x) * 1.0002 + 0.001\nout = in + (x - x) * 0.5\n");
    t.ui.finish(t.s, true);
    try same("Slow", p.name.text());
    try t.s.press(.{ .strip = 0, .scene = 0 });
    try expect(loud(t, 300) > 0.01);
    try expect(p.failed() == null);
    // Until it gets there, the main thread has nothing to say.
    for (0..40) |_| {
        _ = loud(t, 40);
        if (p.failed() != null) break;
    }
    try equal(0, p.failed().?);
    // An effect lets the sound through.
    try expect(loud(t, 400) > 0.01);
    try expect(t.ui.tick(t.s));
    try lab(t, .wake);
    try expect(loud(t, 40) > 0.01);
    try expect(p.failed() == null);
    try t.gone(.{ .lab = .wake });
}
test "a Protein is saved with the song, with its places and its knobs" {
    const t = try make();
    defer t.deinit();
    try copyOf(t, "Glass Reed");
    const m = opened(t);
    const from = try t.spot(.{ .lab = .{ .node = try node(t, "bright") } });
    t.drag(from, .{ from[0] + 80, from[1] + 120 });
    try has(t, "\n---\nbright ");
    m.set(1, 777);
    const bytes = try Project.write(alloc, t.s);
    defer alloc.free(bytes);
    const other = try Project.read(alloc, 48000, bytes);
    defer other.destroy();
    const o = other.patch.find(m.id).?;
    try same(text(t), o.state.protein.text.bytes);
    try equal(777, o.get(1));
    try same("Glass Reed", o.title());
    // Moving a box is no new program, but can be undone.
    const version = m.state.protein.version;
    for (0..2) |_| try expect(try t.s.history.undo(t.s));
    try expect(std.mem.find(u8, text(t), "\n---\n") == null);
    try equal(version, m.state.protein.version);
}
test "copies of a track and of a device have the same text, and lanes and controls the same names" {
    const t = try make();
    defer t.deinit();
    const s = t.s;
    t.ui.visit(s, .lab);
    try lab(t, .{ .fresh = .osc });
    try fill(t, .canvas, "knob");
    try has(t, "knob knob1");
    const m = opened(t);
    const strip = s.stripOf(m.id).?;
    m.set(0, 123);
    try expect(loud(t, 4) == 0);
    try s.newClip(.{ .strip = strip, .scene = 0 });
    try s.press(.{ .strip = strip, .scene = 0 });
    try expect(loud(t, 400) > 0.01);
    try Project.copyTrack(alloc, s, strip);
    const twin = s.patch.find(Lab.newest(s)).?;
    try expect(twin.id != m.id);
    try same(text(t), twin.state.protein.text.bytes);
    try equal(123, twin.get(0));
    // An effect with Duplicate.
    try copyOf(t, "Barnacle");
    const effect = opened(t);
    effect.set(1, 321);
    t.ui.visit(s, .grid);
    t.ui.show(s, effect.id);
    t.ui.command(s, .duplicate);
    const other = s.patch.find(Lab.newest(s)).?;
    try same("Barnacle", other.title());
    try equal(321, other.get(1));
    var buf: [64]u8 = undefined;
    try expect(std.mem.find(u8, Ui.Automation.nameOf(s, .{ .knob = .{ .id = other.id, .index = 1 } }, &buf), "bits") != null);
    try expect(std.mem.find(u8, Ui.Map.nameOf(s, .{ .setting = .{ .id = other.id, .index = 1 } }, &buf), "bits") != null);
}
test "a lane still moves the same knob after others have come and gone" {
    const t = try make();
    defer t.deinit();
    const s = t.s;
    try copyOf(t, "Canyon Wren");
    const m = opened(t);
    const p = m.state.protein;
    m.set(2, 640);
    var buf: [64]u8 = undefined;
    const lane = Session.Hands.Knob{ .id = m.id, .index = 2 };
    try expect(std.mem.find(u8, Ui.Automation.nameOf(s, .{ .knob = lane }, &buf), "dark") != null);
    // One goes with Delete, and another one is written before all of them.
    try t.click(.{ .lab = .{ .node = try node(t, "time") } });
    t.ui.command(s, .delete);
    try same("back", p.turns[p.order[0]].name.text());
    try expect(std.mem.find(u8, Ui.Automation.nameOf(s, .{ .knob = lane }, &buf), "dark") != null);
    try equal(640, m.get(2));
    try fill(t, .canvas, "knob");
    try has(t, "knob knob1");
    try expect(std.mem.find(u8, Ui.Automation.nameOf(s, .{ .knob = lane }, &buf), "dark") != null);
    // And under another name.
    try fill(t, .{ .node = try node(t, "dark") }, "shade");
    try expect(std.mem.find(u8, Ui.Automation.nameOf(s, .{ .knob = lane }, &buf), "shade") != null);
    try equal(640, m.get(2));
    // The file says so, too, and every step back.
    const bytes = try Project.write(alloc, s);
    defer alloc.free(bytes);
    const other = try Project.read(alloc, 48000, bytes);
    defer other.destroy();
    try same("shade", other.patch.find(m.id).?.state.protein.knobName(2).?);
    while (try s.history.undo(s)) if (s.patch.find(m.id)) |o| if (o.title().len > 0 and std.mem.eql(u8, o.title(), "Canyon Wren")) {
        const name = o.state.protein.knobName(2).?;
        try expect(std.mem.eql(u8, name, "shade") or std.mem.eql(u8, name, "dark"));
    };
}
test "the same one again, under another name, or from the folder" {
    const t = try make();
    defer t.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Own", .{tmp.sub_path});
    defer alloc.free(folder);
    t.ui.lab.shapes.folder = folder;
    try copyOf(t, "Kelp");
    try lab(t, .double);
    try same("Kelp 2", opened(t).title());
    try fill(t, .title, "Sea grass");
    try same("Sea grass", opened(t).title());
    try lab(t, .save);
    const n = protein.library.all.len;
    try equal(n + 1, t.ui.lab.shapes.all.len);
    try same("Sea grass", t.ui.lab.shapes.all[n].name);
    try fill(t, .{ .value = .{ .node = try node(t, "out"), .row = 2 } }, "0.25");
    try lab(t, .save);
    try expect(t.ui.lab.twice);
    try lab(t, .save);
    try expect(std.mem.find(u8, t.ui.lab.shapes.all[n].text, "0.25") != null);
    // Out of the browser onto a track.
    t.ui.visit(t.s, .grid);
    const b = &t.ui.browser;
    b.search_len = 9;
    @memcpy(b.search[0..9], "Sea grass");
    const count = t.s.patch.modules.items.len;
    try t.press(.{ .pick = .{ .protein = &t.ui.lab.shapes.all[n] } }, 2);
    try equal(count + 1, t.s.patch.modules.items.len);
    const m = t.s.patch.find(Lab.newest(t.s)).?;
    try same("Sea grass", m.title());
    // It opens from its head in the device view.
    t.ui.low = true;
    t.ui.tab = .devices;
    try lab(t, .{ .open = m.id });
    try equal(Ui.View.lab, t.ui.view);
    try equal(m.id, t.ui.lab.id);
    // Without it, the page begins anew.
    try t.s.removeModule(m.id);
    t.ui.mark(t.s);
    t.ui.draw(t.s);
    _ = t.ui.tick(t.s);
}
test "nothing to begin with has the name of a device that is there already" {
    for (&protein.library.all) |*e| {
        const name = protein.library.nameOf(e.text);
        errdefer std.debug.print("{s} is there twice\n", .{name});
        for (std.enums.values(Module.Kind)) |kind| try expect(!std.ascii.eqlIgnoreCase(name, Module.describe(kind).name));
        for (std.enums.values(voice.Ready)) |ready| try expect(!std.ascii.eqlIgnoreCase(name, voice.about(ready).name));
        for (&protein.library.all) |*other| try expect(e == other or !std.mem.eql(u8, name, protein.library.nameOf(other.text)));
    }
}
test "whatever is clicked and typed in the lab, nothing falls over" {
    for (0..6) |seed| try whatever(seed);
}
fn whatever(seed: u64) !void {
    const t = try make();
    defer t.deinit();
    var random = std.Random.DefaultPrng.init(seed);
    const r = random.random();
    t.ui.visit(t.s, .lab);
    const names = [_][]const u8{ "Tide Pool", "Riverbed", "Canyon Wren", "Moth", "Starlings", "Tide Cave", "Aurora", "Magpie", "Spider Silk", "Tortoise" };
    try copyOf(t, names[seed % names.len]);
    try t.s.press(.{ .strip = 0, .scene = 0 });
    const a = t.ui.areas().main;
    for (0..250) |_| {
        if (t.s.patch.find(t.ui.lab.id) == null or t.ui.lab.starts and r.boolean()) try copyOf(t, names[r.uintLessThan(usize, names.len)]);
        t.ui.draw(t.s);
        const x = a.x - 230 + r.intRangeLessThan(i32, 0, a.w + 230);
        const y = a.y + r.intRangeLessThan(i32, 0, a.h);
        switch (r.uintLessThan(u8, 12)) {
            0...4 => t.drag(.{ x, y }, .{ a.x + r.intRangeLessThan(i32, 0, a.w), a.y + r.intRangeLessThan(i32, 0, a.h) }),
            5 => for (1..3) |n| {
                t.ui.down(t.s, x, y, n);
                t.ui.up(t.s, x, y);
            },
            6, 7 => {
                const words = [_][]const u8{ "low", " ", "(", ")", "in", "prev(", "*", "0.5", "out", "\r", "\t", "=", "knob", ",", "# ä", "+", "1e", "pitch" };
                const w = words[r.uintLessThan(usize, words.len)];
                if (t.ui.typing != .none) _ = t.ui.key(t.s, w[0], .{ .text = w, .shift = r.boolean() });
            },
            8 => if (t.ui.typing != .none or t.ui.focus == .lab) {
                const keys = [_]u16{ 0xf700, 0xf701, 0xf702, 0xf703, 0x7f, 0x1b, 0xf728, 0xf729, 0xf72b, 0xf72c };
                _ = t.ui.key(t.s, keys[r.uintLessThan(usize, keys.len)], .{ .shift = r.boolean(), .option = r.boolean() });
            },
            9 => t.ui.command(t.s, ([_]Ui.Command{ .undo, .redo, .duplicate, .undo, .copy, .paste, .all, .rename })[r.uintLessThan(usize, 8)]),
            10 => t.ui.wheel(t.s, x, y, r.intRangeAtMost(i32, -50, 50), r.intRangeAtMost(i32, -50, 50)),
            else => {
                if (t.ui.lab.due != null) t.ui.lab.due = 0;
                _ = t.ui.tick(t.s);
            },
        }
        _ = loud(t, 2);
        t.s.engine.collect();
    }
    for (t.s.patch.modules.items) |m| if (m.state == .protein) {
        var f = protein.Program.Fault{};
        var p = try protein.Program.compile(alloc, m.state.protein.text.bytes, &f);
        p.deinit();
    };
    // What is saved is what plays, with every knob under its own number.
    const bytes = try Project.write(alloc, t.s);
    defer alloc.free(bytes);
    const other = try Project.read(alloc, 48000, bytes);
    defer other.destroy();
    for (t.s.patch.modules.items) |m| if (m.state == .protein) {
        const p = m.state.protein;
        const q = other.patch.find(m.id).?.state.protein;
        try same(p.text.bytes, q.text.bytes);
        try equal(p.many, q.many);
        for (0..Protein.knobs) |i| try same(p.knobName(i) orelse "", q.knobName(i) orelse "");
    };
}

test "every rack Lab starter compiles with the settings taken from the panel" {
    const t = try make();
    defer t.deinit();
    const kinds = [_]Module.Kind{ .shuffle_s6, .stutter_p4, .polar_j2, .shift_r8, .fan_q7, .gate_echo_d4, .compand_c8, .monster_clap, .hammerhead, .burst_gate, .flecks };
    for (kinds) |kind| {
        const m = try t.s.addModule(kind, 2);
        try expect(Lab.Starters.available(kind));
        if (kind == .shuffle_s6) {
            try expect(m.setNamed("SYNC", 1));
            try expect(m.setNamed("SWING", -72));
        }
        if (kind == .gate_echo_d4) {
            t.s.engine.tempo.store(120, .monotonic);
            try expect(m.setNamed("SYNC", 4));
        }
        const src = try Lab.Starters.snapshot(t.s, m);
        defer alloc.free(src);
        var fault = protein.Program.Fault{};
        errdefer std.debug.print("{s}\n{s}\n", .{ src, fault.text() });
        var program = try protein.Program.compile(alloc, src, &fault);
        defer program.deinit();
        if (kind == .shuffle_s6) {
            try expect(std.mem.find(u8, src, "knob beats 0 to 32 at 0.125") != null);
            try expect(std.mem.find(u8, src, "knob swing -1 to 1 at -0.72") != null);
        }
        if (kind == .gate_echo_d4) try expect(std.mem.find(u8, src, "knob time 1 to 2000 at 500 log") != null);
    }
    try expect(!Lab.Starters.available(.echo));
}

test "LAB+ opens an editable device without changing the connected effect, including through save and undo" {
    const t = try make();
    defer t.deinit();
    const s = t.s;
    const m = try s.load(0, .{ .kind = .compand_c8 }, null);
    const original = m.id;
    try expect(m.setNamed("BITS", 5));
    try expect(m.setNamed("MIX", 71));
    const count = s.patch.cables.items.len;
    try s.history.mark(s);
    t.ui.visit(s, .rack);
    Ui.rack.mode(t.ui, s, .panels, true);
    Ui.rack.reveal(t.ui, s, original);
    try lab(t, .{ .derive = original });
    try equal(.lab, t.ui.view);
    const copy = opened(t);
    const id = copy.id;
    try equal(Module.Kind.protein_effect, copy.kind);
    try has(t, "knob bits 2 to 16 at 5 whole");
    try has(t, "knob wet 0 to 1 at 0.71");
    try equal(count, s.patch.cables.items.len);
    try equal(0, s.chainOf(original).?);
    try expect(s.chainOf(id) == null);
    const bytes = try Project.write(alloc, s);
    defer alloc.free(bytes);
    const other = try Project.read(alloc, 44100, bytes);
    defer other.destroy();
    try same(text(t), other.patch.find(id).?.state.protein.text.bytes);
    try equal(count, other.patch.cables.items.len);
    try expect(try s.history.undo(s));
    try expect(s.patch.find(id) == null);
    try equal(0, s.chainOf(original).?);
    try equal(count, s.patch.cables.items.len);
}

test "a zoomed CORE strip has the same Lab shortcut for CV devices" {
    const t = try make();
    defer t.deinit();
    const m = try t.s.loose(0, .{ .kind = .stutter_p4 }, 2);
    try expect(m.setNamed("REPEATS", 7));
    try expect(m.setNamed("SYNC", 0));
    t.ui.visit(t.s, .rack);
    Ui.rack.mode(t.ui, t.s, .core, false);
    Ui.rack.zoomAt(t.ui, t.s, 400, 320, 75);
    Ui.rack.reveal(t.ui, t.s, m.id);
    try lab(t, .{ .derive = m.id });
    try equal(.lab, t.ui.view);
    try equal(Module.Kind.protein_control, opened(t).kind);
    try has(t, "knob repeats 1 to 16 at 7 whole");
    try has(t, "knob beats 0 to 32 at 0\n");
}

test "Circuit bench drag, net reassignment, save, recall and build an effect" {
    const t = try make();
    defer t.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Own", .{tmp.sub_path});
    defer alloc.free(folder);
    t.ui.lab.shapes.folder = folder;
    try t.click(.{ .view = .lab });
    try lab(t, .{ .bench = .open });
    const b = &t.ui.lab.bench;
    try lab(t, .{ .bench = .library });
    try equal(7, b.stock);
    const m = t.ui.areas().main;
    t.drag(try t.spot(.{ .lab = .{ .bench = .{ .part = 5 } } }), .{ m.x + @divTrunc(m.w, 2), m.y + 130 });
    try equal(3, b.board.count);
    try lab(t, .{ .bench = .{ .terminal = 4 } });
    try lab(t, .{ .bench = .{ .net_id = 0 } });
    try lab(t, .{ .bench = .{ .change = 1 } });
    try equal(10001, b.board.items[2].amount);
    try lab(t, .{ .bench = .library });
    try equal(0, b.stock);
    try equal(0, b.board.items[2].a);
    try lab(t, .{ .bench = .save });
    const tracks = t.s.strips.items.len;
    try expect(t.ui.focus == .lab);
    t.ui.command(t.s, .delete);
    try equal(2, b.board.count);
    try equal(tracks, t.s.strips.items.len);
    t.ui.command(t.s, .undo);
    try equal(3, b.board.count);
    t.ui.command(t.s, .redo);
    try equal(2, b.board.count);
    try lab(t, .{ .bench = .load });
    try equal(2, b.board.count);
    try lab(t, .{ .bench = .load });
    try equal(3, b.board.count);
    try expect(b.board.items[2].own != null);
    try lab(t, .{ .bench = .scope });
    try expect(b.fault == null and b.probe >= 47);
    try lab(t, .{ .bench = .build });
    try expect(!b.visible);
    try equal(Module.Kind.protein_effect, opened(t).kind);
    try has(t, "Circuit RC");
    try lab(t, .{ .bench = .open });
    try lab(t, .{ .bench = .back });
    try expect(!b.visible);
}

test "Circuit bench test settings, edit isolation and saved report" {
    const t = try make();
    defer t.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Own", .{tmp.sub_path});
    defer alloc.free(folder);
    t.ui.lab.shapes.folder = folder;
    try t.click(.{ .view = .lab });
    try lab(t, .{ .bench = .open });
    try lab(t, .{ .bench = .{ .change = 1 } });
    try lab(t, .{ .bench = .testing });
    const bench = &t.ui.lab.bench;
    const meter = &bench.meter;
    try expect(meter.visible);
    const before = bench.board;
    t.ui.command(t.s, .delete);
    t.ui.command(t.s, .undo);
    try std.testing.expectEqualDeep(before, bench.board);
    try lab(t, .{ .bench = .{ .measure = .diode_pair } });
    try lab(t, .{ .bench = .{ .measure = .oversample } });
    try equal(.diodes, meter.fixture);
    try equal(1, meter.factor);
    meter.result = try @import("analog").Lab.measure(.{ .fixture = .diodes, .factor = 2 });
    try lab(t, .{ .bench = .{ .measure = .save } });
    try expect(meter.confirm_save);
    try lab(t, .{ .bench = .{ .measure = .save } });
    try expect(!meter.confirm_save);
    const report = try tmp.dir.readFileAlloc(std.testing.io, "Own/Bench-1.test.json", alloc, .limited(65536));
    defer alloc.free(report);
    try expect(std.mem.indexOf(u8, report, "\"factor\": 2") != null);
    try lab(t, .{ .bench = .{ .measure = .hz } });
    try expect(meter.result == null);
    try lab(t, .{ .bench = .{ .measure = .bridge } });
    try lab(t, .{ .bench = .{ .measure = .bass } });
    try equal(6, meter.bass);
    try lab(t, .{ .bench = .testing });
    try expect(!meter.visible);
    t.ui.command(t.s, .undo);
    try expect(!std.meta.eql(before, bench.board));
}
