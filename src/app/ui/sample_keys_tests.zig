//! The sampling keyboard with the mouse: files that come in, the map, the loop, a
//! recording, and that a song brings all of it back.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Map = Module.SampleKeys.Map;
const Ui = @import("../ui.zig");
const Page = Ui.SampleKeys;
const Project = @import("../project.zig");
const Instruments = @import("../instruments.zig");
const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const a = std.testing.allocator;
const io = std.testing.io;

fn action(m: *const Module, what: @FieldType(Page.Action, "what"), value: i32) Ui.Action {
    return .{ .sample_keys = .{ .id = m.id, .what = what, .value = value } };
}
const Desk = struct {
    t: Test,
    tmp: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    fn init() !Desk {
        const t = try Test.init();
        t.ui.screen.resize(1440, 900);
        t.ui.low = false;
        t.ui.view = .rack;
        return .{ .t = t, .tmp = std.testing.tmpDir(.{}), .arena = .init(a) };
    }
    fn deinit(d: *Desk) void {
        d.t.deinit();
        d.arena.deinit();
        d.tmp.cleanup();
    }
    /// A reed that plays a key, as a file.
    fn sound(d: *Desk, name: []const u8, key: f32) ![]const u8 {
        const x = try a.alloc(f32, 48000);
        defer a.free(x);
        const hz = 440 * @exp2((key - 69) / 12);
        for (x, 0..) |*v, i| {
            const p = std.math.tau * hz * @as(f32, @floatFromInt(i)) / 48000;
            v.* = 0.4 * @min(1, @as(f32, @floatFromInt(i)) / 900) * (@sin(p) + 0.4 * @sin(2 * p));
        }
        const own = try Map.Own.light(a, name, 48000, x, x);
        defer own.destroy();
        try d.tmp.dir.writeFile(io, .{ .sub_path = name, .data = try Instruments.wav(d.arena.allocator(), own) });
        return d.path(name);
    }
    fn path(d: *Desk, name: []const u8) ![]const u8 {
        return std.fmt.allocPrint(d.arena.allocator(), ".zig-cache/tmp/{s}/{s}", .{ d.tmp.sub_path, name });
    }
    fn device(d: *Desk) !*Module {
        const m = try d.t.s.loose(0, .{ .kind = .sample_keys }, 2);
        Ui.rack.reveal(d.t.ui, d.t.s, m.id);
        return m;
    }
    fn now(d: *Desk) *Module {
        return Page.current(d.t.ui, d.t.s).?;
    }
};
fn zonesOf(m: *const Module) []const Map.Zone {
    return Page.mapOf(m).?.zones;
}

test "sounds that are dropped on the page are tuned, join each other on the keys, and undo takes them away" {
    var d = try Desk.init();
    defer d.deinit();
    const t = d.t;
    const ui = t.ui;
    const m = try d.device();
    try t.click(action(m, .open, 0));
    try equal(m.id, ui.sampler.open.?);
    ui.drop(t.s, 700, 200, &.{try d.sound("one.wav", 57.3)});
    try near(57.3, zonesOf(d.now())[0].root, 0.02);
    try expect(zonesOf(d.now())[0].loop != null and zonesOf(d.now()).len == 1);
    // A second one that is let go of over the keys joins it, in its own octave.
    ui.draw(t.s);
    const spot = try t.spot(action(d.now(), .note, 84));
    ui.drop(t.s, spot[0], spot[1], &.{try d.sound("two.wav", 72)});
    const two = zonesOf(d.now());
    try equal(2, two.len);
    try near(84, two[1].root, 0.02);
    try expect(two[0].low == 0 and two[0].high + 1 == two[1].low and two[1].high == 127);
    ui.command(t.s, .undo);
    try expect(ui.sampler.open != null);
    try equal(1, zonesOf(d.now()).len);
    ui.command(t.s, .redo);
    try equal(2, zonesOf(d.now()).len);
    _ = ui.key(t.s, 27, .{});
    try equal(null, ui.sampler.open);
}

test "the buttons and the handles change one zone, and a song keeps every bit of it" {
    var d = try Desk.init();
    defer d.deinit();
    const t = d.t;
    const ui = t.ui;
    try t.click(action(try d.device(), .open, 0));
    ui.drop(t.s, 700, 200, &.{ try d.sound("c3 a.wav", 48), try d.sound("c4 b.wav", 60), try d.sound("c5 c.wav", 72) });
    try equal(3, zonesOf(d.now()).len);
    ui.draw(t.s);
    try t.click(action(d.now(), .zone, 1));
    try equal(1, ui.sampler.zone);
    const before = zonesOf(d.now())[1];
    try t.click(action(d.now(), .root, 1));
    try t.click(action(d.now(), .cent, 1));
    try t.click(action(d.now(), .gain, -1));
    try t.click(action(d.now(), .pan, 1));
    try t.click(action(d.now(), .fixed, 0));
    const z = zonesOf(d.now())[1];
    try near(before.root + 0.99, z.root, 0.001);
    try equal(-1, z.gain);
    try equal(true, z.fixed);
    try near(0.1, z.pan, 0.001);
    try t.click(action(d.now(), .tune, 0));
    try near(60, zonesOf(d.now())[1].root, 0.02);
    // Another press finds another place to go round in.
    try t.click(action(d.now(), .find, 0));
    const first = zonesOf(d.now())[1].loop.?;
    try t.click(action(d.now(), .find, 0));
    if (std.meta.eql(first, zonesOf(d.now())[1].loop.?)) return error.SameLoop;
    // The upper edge of the zone, down to half of the strengths.
    ui.draw(t.s);
    const box = for (ui.hits[0..ui.count]) |h| {
        if (std.meta.eql(h.action, action(d.now(), .zone, 1))) break h.at;
    } else unreachable;
    const x = box.x + @divTrunc(box.w, 2);
    t.drag(.{ x, box.y + 1 }, .{ x, box.y + @divTrunc(box.h, 2) });
    try near(64, @as(f32, @floatFromInt(zonesOf(d.now())[1].loud)), 8);
    // The right edge.
    ui.draw(t.s);
    t.drag(.{ box.x + box.w - 2, box.y + box.h - 20 }, .{ box.x + box.w + 60, box.y + box.h - 20 });
    try near(@as(f32, @floatFromInt(before.high + 4)), @as(f32, @floatFromInt(zonesOf(d.now())[1].high)), 1.5);
    const text = try Project.write(a, t.s);
    defer a.free(text);
    const again = try Project.read(a, 48000, text);
    defer again.destroy();
    const m = d.now();
    const back = for (again.patch.modules.items) |k| {
        if (k.kind == .sample_keys) break k;
    } else return error.Gone;
    for (zonesOf(m), zonesOf(back)) |p, q| {
        inline for (@typeInfo(Map.Zone).@"struct".field_names) |name| if (comptime !std.mem.eql(u8, name, "own")) try equal(@field(p, name), @field(q, name));
        try std.testing.expectEqualSlices(i16, p.own.sample.clean, q.own.sample.clean);
    }
    const twice = try Project.write(a, again);
    defer a.free(twice);
    try std.testing.expectEqualStrings(text, twice);
    while (zonesOf(d.now()).len > 1) try t.click(action(d.now(), .delete, 0));
    try t.click(action(d.now(), .delete, 0));
    try equal(1, zonesOf(d.now()).len);
}

test "an instrument makes a track of its own, goes onto one that is there, and is written again" {
    var d = try Desk.init();
    defer d.deinit();
    const t = d.t;
    const ui = t.ui;
    _ = try d.sound("low.wav", 48);
    _ = try d.sound("high.wav", 72);
    try d.tmp.dir.writeFile(io, .{ .sub_path = "Reeds.sfz", .data = "<global> ampeg_release=0.9\n<region> sample=low.wav hikey=59 pitch_keycenter=48\n<region> sample=high.wav lokey=60 pitch_keycenter=72" });
    const path = try d.path("Reeds.sfz");
    const tracks = t.s.strips.items.len;
    try ui.receive(t.s, &.{path}, .fresh);
    try equal(tracks + 1, t.s.strips.items.len);
    const m = for (t.s.patch.modules.items) |k| {
        if (k.kind == .sample_keys) break k;
    } else return error.Gone;
    try equal(2, zonesOf(m).len);
    try equal(900, m.get(@backingInt(Module.SampleKeys.Id.release)));
    const to = try d.path("Out.multisample");
    try Page.save(ui, t.s, m.id, to);
    var f = try Instruments.read(io, a, to);
    defer f.map.destroy();
    try equal(2, f.map.zones.len);
    // A drum sampler has no place for it, and says what has.
    const other = try t.s.loose(0, .{ .kind = .wolf16 }, 2);
    try std.testing.expectError(error.NeedsKeys, ui.receive(t.s, &.{path}, .{ .sampler = other.id }));
}

test "REC plugs in the input, waits for a note and puts it on the key that it heard" {
    var d = try Desk.init();
    defer d.deinit();
    const t = d.t;
    const ui = t.ui;
    try t.click(action(try d.device(), .open, 0));
    const m = d.now();
    const cables = t.s.patch.cables.items.len;
    try t.click(action(m, .record, 0));
    try equal(cables + 1, t.s.patch.cables.items.len);
    const deck = &m.state.sample_keys.deck;
    try equal(.armed, deck.state.load(.acquire));
    // What the audio thread would do with a flute that plays an A.
    for (0..40000) |i| {
        const v: f32 = @floatCast(0.4 * @sin(std.math.tau * 440.0 / 48000.0 * @as(f64, @floatFromInt(i))));
        if (deck.state.load(.acquire) == .armed and @abs(v) < 0.012) continue;
        if (deck.state.load(.acquire) == .armed) {
            deck.length.store(Module.SampleKeys.Deck.before, .monotonic);
            deck.state.store(.rolling, .release);
        }
        const n = deck.length.load(.monotonic);
        deck.room[n] = .{ v, v };
        deck.length.store(n + 1, .release);
    }
    try t.click(action(m, .record, 0));
    deck.state.store(.done, .release);
    try expect(ui.tick(t.s));
    try equal(1, zonesOf(d.now()).len);
    try near(69, zonesOf(d.now())[0].root, 0.05);
}
