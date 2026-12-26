//! Tests of the workshop for control surfaces.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Model = @import("../surface/model.zig");
const Shelf = @import("../surface/shelf.zig");
const Maker = @import("maker.zig");
const Bench = @import("surfaces_tests.zig").Bench;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;

fn make(p: Maker.Press) Ui.Action {
    return .{ .maker = p };
}
fn open(b: Bench, port: u8) !void {
    b.t.ui.low = true;
    b.t.ui.tab = .midi;
    try b.t.click(make(.{ .open = port }));
}

/// What is pressed goes to the window from the next look at the devices on.
fn ask(b: Bench, what: Maker.Add) !void {
    try b.t.click(make(.{ .add = what }));
    b.tick();
}

test "four pads, two faders and a click make a surface that works at once" {
    const b = try Bench.init(&.{"Odd Box"});
    defer b.deinit();
    const t = b.t;
    const x = &t.ui.maker;
    try open(b, 1);
    try expect(Maker.entry(t.ui) == null and t.ui.surfaces.live[1] == null);
    try t.click(make(.new));
    b.settle();
    const e = Maker.entry(t.ui).?;
    try same("Odd Box", e.model.name.text());
    try expect(e.own and b.live(1).entry == e);
    // The grid is upside down, with four columns and four rows.
    try ask(b, .pads);
    try same("Press the pad at the top left of the grid.", Maker.hint(t.ui));
    for ([_]u8{ 48, 49, 44, 39 }) |n| {
        b.say(1, &.{ 0x99, n, 90 });
        b.say(1, &.{ 0x89, n, 0 });
    }
    try equal(null, x.asks);
    try equal([2]u8{ 4, 4 }, e.model.grid());
    try equal(16, e.model.count);
    // Buttons beside it are rows, faders below it are levels.
    try ask(b, .buttons);
    b.say(1, &.{ 0xb0, 80, 127 });
    b.say(1, &.{ 0xb0, 80, 0 });
    b.say(1, &.{ 0xb0, 83, 127 });
    b.say(1, &.{ 0xb0, 83, 0 });
    try equal(20, e.model.count);
    try ask(b, .faders);
    for ([_]u8{ 60, 61, 63 }) |v| b.say(1, &.{ 0xb0, 1, v });
    for ([_]u8{ 20, 24, 27 }) |v| b.say(1, &.{ 0xb0, 9, v });
    try equal(29, e.model.count);
    try equal(.master, e.model.controls[28].job);
    try equal(.absolute, e.model.controls[28].way);
    // Endless knobs are told by what they say.
    try ask(b, .knobs);
    for (0..4) |_| b.say(1, &.{ 0xb0, 20, 1 });
    b.say(1, &.{ 0xb0, 27, 1 });
    try equal(37, e.model.count);
    try equal(.two, e.model.controls[30].way);
    try equal(Model.Job{ .dial = 1 }, e.model.controls[30].job);
    // It works while it is built.
    b.settle();
    t.s.stop(0);
    b.hit(1, 0x99, 48);
    try equal(0, t.s.strips.items[0].launched);
    b.say(1, &.{ 0xb0, 1, 0 });
    try equal(0, t.s.strips.items[0].channel.nearest(0));
    // The whole row does something else, or only one of them.
    try t.click(make(.{ .control = 16 }));
    try t.click(make(.{ .job = .mute }));
    try equal(Model.Job{ .mute = 3 }, e.model.controls[19].job);
    try t.click(make(.scope));
    try t.click(make(.{ .job = .play }));
    try equal(.play, e.model.controls[16].job);
    try equal(Model.Job{ .mute = 1 }, e.model.controls[17].job);
    // Delete takes the row away that is left of it.
    try t.click(make(.{ .control = 17 }));
    try t.click(make(.scope));
    _ = t.ui.key(t.s, 0x7f, .{});
    try equal(33, e.model.count);
    try expect(x.chosen == null);
}
test "what cannot be a grid or a row is asked for again" {
    const b = try Bench.init(&.{"Odd Box"});
    defer b.deinit();
    const t = b.t;
    try open(b, 1);
    try t.click(make(.new));
    try ask(b, .pads);
    for ([_]u8{ 0, 1, 16, 15 }) |n| {
        b.say(1, &.{ 0x90, n, 90 });
        b.say(1, &.{ 0x90, n, 0 });
    }
    try equal(Maker.Add.pads, t.ui.maker.asks.?);
    try equal(0, t.ui.maker.taken);
    try expect(t.ui.status.len > 0);
    try equal(0, Maker.entry(t.ui).?.model.count);
    // Esc ends asking, and what is pressed plays again.
    _ = t.ui.key(t.s, 0x1b, .{});
    try equal(null, t.ui.maker.asks);
    b.tick();
    while (t.s.engine.inbox.pop()) |_| {}
    b.say(1, &.{ 0x90, 0, 90 });
    try expect(t.s.engine.inbox.pop() != null);
}
test "a built-in surface is only changed as a copy" {
    const b = try Bench.init(&.{"Launchpad X LPX MIDI"});
    defer b.deinit();
    const t = b.t;
    try open(b, 1);
    const old = Maker.entry(t.ui).?;
    try same("Launchpad X", old.model.name.text());
    try t.click(make(.{ .control = 3 }));
    try t.click(make(.{ .job = .play }));
    try expect(t.ui.status.len > 0 and old.model.controls[3].job == .pad);
    _ = t.ui.key(t.s, 0x7f, .{});
    try equal(80, old.model.count);
    try t.click(make(.copy));
    b.settle();
    const e = Maker.entry(t.ui).?;
    try same("Launchpad X 2", e.model.name.text());
    try expect(e.own and b.live(1).entry == e);
    try same("Launchpad X 2", b.m.slots.getPtr(.in).items[1].surface.text());
    // It gets another name, and the port knows it by that.
    try t.click(make(.{ .page = .device }));
    try t.click(make(.{ .text = .name }));
    for (0..20) |_| _ = t.ui.key(t.s, 0x7f, .{});
    t.type_("Mine");
    _ = t.ui.key(t.s, '\r', .{});
    try same("Mine", e.model.name.text());
    try same("Mine", b.m.slots.getPtr(.in).items[1].surface.text());
    // Messages have to make sense.
    try t.click(make(.{ .text = .greeting }));
    for (0..200) |_| _ = t.ui.key(t.s, 0x7f, .{});
    t.type_("F0 12 F7 {no}");
    _ = t.ui.key(t.s, '\r', .{});
    try expect(t.ui.status.len > 0 and e.model.greeting.len > 10);
    // Without it, the port goes by its name again.
    try t.click(make(.delete));
    b.settle();
    try same("Launchpad X", b.live(1).entry.model.name.text());
    try same("", b.m.slots.getPtr(.in).items[1].surface.text());
    // And it can be told that it is no surface.
    try t.click(make(.none));
    b.settle();
    try expect(t.ui.surfaces.live[1] == null and Maker.entry(t.ui) == null);
    try t.click(make(.auto));
    b.settle();
    try same("Launchpad X", b.live(1).entry.model.name.text());
}
test "own surfaces are written on their own and are there the next time" {
    const b = try Bench.init(&.{"Odd Box"});
    defer b.deinit();
    const t = b.t;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Surfaces", .{tmp.sub_path});
    defer alloc.free(folder);
    t.ui.surfaces.shelf.folder = folder;
    try open(b, 1);
    try t.click(make(.new));
    try ask(b, .one);
    b.say(1, &.{ 0x90, 5, 90 });
    try t.click(make(.{ .job = .play }));
    b.settle();
    var other = Shelf{ .folder = folder };
    defer other.deinit(alloc);
    try other.read(alloc, std.testing.io);
    const e = other.find("Odd Box").?;
    try expect(e.own and e.model.count == 1);
    try equal(.play, e.model.controls[0].job);
    // Its place in the picture is kept as well.
    const mine = &Maker.entry(t.ui).?.model;
    const from = try t.spot(make(.{ .control = 0 }));
    t.drag(from, .{ from[0] + 40, from[1] + 20 });
    try expect(mine.controls[0].x > 0 and mine.controls[0].y > 0);
    b.settle();
    other.deinit(alloc);
    try other.read(alloc, std.testing.io);
    try equal(mine.controls[0].x, other.find("Odd Box").?.model.controls[0].x);
    try t.click(make(.delete));
    other.deinit(alloc);
    try other.read(alloc, std.testing.io);
    try expect(other.find("Odd Box") == null);
}
test "the monitor shows what comes in, and sends what is written" {
    const b = try Bench.init(&.{"Odd Box"});
    defer b.deinit();
    const t = b.t;
    const x = &t.ui.maker;
    try open(b, 1);
    try t.click(make(.{ .page = .monitor }));
    b.tick();
    b.say(1, &.{ 0xb2, 7, 100 });
    try same("B2 07 64   CH 3  CONTROL 7 = 100", x.log[0].bytes[0..x.log[0].len]);
    // Who made it stands in the answer.
    try t.click(make(.ask));
    b.collect();
    try expect(std.mem.endsWith(u8, b.long.items, &.{ 0xf0, 0x7e, 0x7f, 6, 1, 0xf7 }));
    b.say(1, &.{ 0xf0, 0x7e, 0, 6, 2, 0, 0x20, 0x29, 3, 1, 0, 0, 1, 0, 0, 0, 0xf7 });
    try expect(std.mem.startsWith(u8, x.log[1].bytes[0..x.log[1].len], "NOVATION: F0 7E 00 06 02"));
    var long: [300]u8 = @splat(1);
    long[0] = 0xf0;
    long[299] = 0xf7;
    b.say(1, &long);
    try expect(std.mem.endsWith(u8, x.log[2].bytes[0..x.log[2].len], ".. 300 BYTES"));
    try t.click(make(.{ .text = .say }));
    t.type_("F0 41 [ 40 00 {sum} F7 B0 07 7F");
    _ = t.ui.key(t.s, '\r', .{});
    b.collect();
    try expect(std.mem.endsWith(u8, b.long.items, &.{ 0xf0, 0x41, 0x40, 0, 0x40, 0xf7 }));
    try equal(127, b.lamps[1][0xb0][7].?);
    try t.click(make(.clear));
    try equal(0, x.logged);
    // It is unplugged while somebody looks at it.
    b.plug(&.{});
    b.tick();
    t.ui.draw(t.s);
    try equal(null, x.port);
    try t.click(make(.close));
    try expect(!x.open);
}
test "every button of the workshop can be pressed in any order" {
    for (0..2) |seed| try anything(seed, 150);
}
fn anything(seed: u64, count: usize) !void {
    const b = try Bench.init(&.{ "Odd Box", "Launchpad X LPX MIDI" });
    defer b.deinit();
    const t = b.t;
    var random = std.Random.DefaultPrng.init(seed);
    const r = random.random();
    try open(b, 1);
    try t.click(make(.new));
    for (0..count) |_| {
        t.ui.draw(t.s);
        var mine: [600]usize = undefined;
        var n: usize = 0;
        for (t.ui.hits[0..t.ui.count], 0..) |*h, i| if (h.action == .maker and n < mine.len) {
            mine[n] = i;
            n += 1;
        };
        switch (r.uintLessThan(u32, 8)) {
            0...4 => if (n > 0) {
                const h = t.ui.hits[mine[r.uintLessThan(usize, n)]].at;
                const at = [2]i32{ h.x + r.intRangeLessThan(i32, 0, h.w), h.y + r.intRangeLessThan(i32, 0, h.h) };
                t.ui.down(t.s, at[0], at[1], r.intRangeAtMost(usize, 1, 2));
                if (r.boolean()) t.ui.move(t.s, at[0] + r.intRangeAtMost(i32, -90, 90), at[1] + r.intRangeAtMost(i32, -90, 90));
                t.ui.up(t.s, at[0], at[1]);
            },
            5, 6 => for (0..5) |_| b.say(r.intRangeAtMost(u8, 1, 2), &.{ r.intRangeAtMost(u8, 0x90, 0xbf), r.int(u7), r.int(u7) }),
            else => {
                const keys = "a F07\r\x1b\x7f";
                const i = r.uintLessThan(usize, keys.len);
                _ = t.ui.key(t.s, keys[i], .{ .text = keys[i..][0..1] });
                t.ui.wheel(t.s, r.intRangeLessThan(i32, 0, t.ui.screen.w), t.ui.areas().detail.y + 100, 0, r.intRangeAtMost(i32, -80, 80));
            },
        }
        if (!t.ui.maker.open or t.ui.tab != .midi) {
            t.ui.finish(t.s, false);
            t.ui.low = true;
            t.ui.tab = .midi;
            if (!t.ui.maker.open) try open(b, 1);
        }
    }
    b.settle();
    for (t.ui.surfaces.shelf.all.items) |e| {
        // Whatever was made can be written and read.
        const said = try e.model.write(alloc);
        defer alloc.free(said);
        const back = try alloc.create(Model);
        defer alloc.destroy(back);
        try back.read(alloc, said);
        try equal(e.model.count, back.count);
    }
}
