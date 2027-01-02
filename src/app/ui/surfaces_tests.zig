//! Tests of what grids and mixers do, with devices that are only names.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Remote = Session.Remote;
const Label = @import("../../rack/label.zig");
const Drum = @import("../../rack/drum.zig");
const Shelf = @import("../surface/shelf.zig");
const makers = @import("../surface/makers.zig");
const Test = @import("tests.zig").Test;
const Surfaces = @import("surfaces.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const near = std.testing.expectApproxEqAbs;
const alloc = std.testing.allocator;

/// Some devices, and everything that they were told.
pub const Bench = struct {
    t: Test,
    m: *Midi,
    /// The last value of each lamp, by port, first byte and number.
    lamps: *[8][256][128]?u7,
    /// The last long messages of all, one after the other.
    long: *std.ArrayList(u8),
    count: *usize,

    pub fn init(names: []const []const u8) !Bench {
        const t = try Test.init();
        const m = try alloc.create(Midi);
        m.init(&t.s.engine);
        const b = Bench{ .t = t, .m = m, .lamps = try alloc.create([8][256][128]?u7), .long = try alloc.create(std.ArrayList(u8)), .count = try alloc.create(usize) };
        b.lamps.* = @splat(@splat(@splat(null)));
        b.long.* = .empty;
        t.ui.midi = m;
        b.plug(names);
        b.settle();
        return b;
    }
    pub fn deinit(b: Bench) void {
        Surfaces.leave(b.t.ui, alloc);
        b.t.ui.midi = null;
        b.t.deinit();
        b.long.deinit(alloc);
        alloc.destroy(b.long);
        alloc.destroy(b.count);
        alloc.destroy(b.lamps);
        alloc.destroy(b.m);
    }
    pub fn plug(b: Bench, names: []const []const u8) void {
        var in: [8]Midi.Found = undefined;
        var out: [8]Midi.Found = undefined;
        for (names, in[0..names.len], out[0..names.len], 0..) |n, *i, *o, k| {
            i.* = .{ .endpoint = 10 + @as(u32, @intCast(k)), .unique = 10 + @as(i32, @intCast(k)), .name = .from(n) };
            o.* = .{ .endpoint = 50 + @as(u32, @intCast(k)), .unique = 50 + @as(i32, @intCast(k)), .name = .from(n) };
        }
        b.m.settle(.in, in[0..names.len]);
        b.m.settle(.out, out[0..names.len]);
        b.m.tell();
    }
    /// Once, and everything that goes out is noted.
    pub fn tick(b: Bench) void {
        for (b.t.ui.surfaces.live) |x| if (x) |l| {
            l.ready = 0;
        };
        _ = b.t.ui.tick(b.t.s);
        b.collect();
    }
    pub fn collect(b: Bench) void {
        b.count.* = 0;
        while (b.m.lights.pop()) |l| {
            b.count.* += 1;
            if (l.long > 0) {
                var room: [4096]u8 = undefined;
                b.m.letters.pop(room[0..l.long]);
                b.long.appendSlice(alloc, room[0..l.long]) catch unreachable;
            } else b.lamps[l.port][l.message[0]][l.message[1]] = @intCast(l.message[2]);
        }
    }
    /// Until nothing more goes out.
    pub fn settle(b: Bench) void {
        b.t.ui.beats = 0.1;
        for (0..40) |_| b.tick();
    }
    pub fn say(b: Bench, port: u8, bytes: []const u8) void {
        b.m.parse(port, Midi.now(), bytes);
        b.tick();
    }
    pub fn hit(b: Bench, port: u8, status: u8, number: u8) void {
        b.say(port, &.{ status, number, 100 });
        b.say(port, &.{ status, number, 0 });
        b.settle();
    }
    pub fn live(b: Bench, port: u8) *Surfaces.Live {
        return b.t.ui.surfaces.live[port].?;
    }
    fn told(b: Bench, bytes: []const u8) bool {
        return std.mem.find(u8, b.long.items, bytes) != null;
    }
};
const lpx = "Launchpad X LPX MIDI";
/// The pad of a Launchpad by its column and row from the top left.
fn pad(column: u8, row: u8) u8 {
    return 81 - row * 10 + column;
}

test "a grid is known by its name, greeted, lit, and left dark" {
    const b = try Bench.init(&.{ lpx, "Piano", "Launchpad X LPX DAW" });
    defer b.deinit();
    const s = b.t.s;
    try same("Launchpad X", b.live(1).entry.model.name.text());
    try expect(b.t.ui.surfaces.live[2] == null and b.t.ui.surfaces.live[3] == null);
    // Its lamps are on without anybody asking, and those of the piano are not.
    const out = b.m.slots.getPtr(.out);
    try expect(out.items[1].use.remote and out.items[1].met and !out.items[2].use.remote);
    try expect(b.told(&.{ 0xf0, 0, 0x20, 0x29, 2, 0x0c, 0x0e, 1, 0xf7 }));
    // The clip that is there, the track beside it, and the page. What waits blinks.
    const lamps = &b.lamps[1];
    s.stop(0);
    b.settle();
    try expect(lamps[0x90][pad(0, 0)].? != 0);
    try equal(0, lamps[0x90][pad(7, 7)].?);
    try expect(lamps[0xb0][95].? != 0);
    // Nothing changes, so nothing is said.
    b.tick();
    try equal(0, b.count.*);
    // Whoever switches the lamps off is left alone, also after it was unplugged.
    b.long.clearRetainingCapacity();
    b.m.flip(.out, 1, .remote);
    b.tick();
    try expect(b.told(&.{ 0xf0, 0, 0x20, 0x29, 2, 0x0c, 0x0e, 0, 0xf7 }));
    try equal(0, lamps[0x90][pad(0, 0)].?);
    b.plug(&.{});
    b.tick();
    try expect(b.t.ui.surfaces.live[1] == null);
    b.plug(&.{lpx});
    b.settle();
    try expect(b.live(1).out == null and !out.items[1].use.remote);
    // The pads work all the same.
    try equal(null, s.strips.items[0].launched);
    b.hit(1, 0x90, pad(0, 0));
    try equal(0, s.strips.items[0].launched);
}
test "pads launch clips, stop them, copy them and take them away" {
    const b = try Bench.init(&.{lpx});
    defer b.deinit();
    const s = b.t.s;
    const from = Session.Spot{ .strip = 0, .scene = 0 };
    b.hit(1, 0x90, pad(0, 0));
    try equal(0, s.strips.items[0].launched);
    const own = &b.live(1).entry.model;
    // Something is held together with a pad.
    own.controls[own.seek(.{ .kind = .control, .number = 95 }).?].job = .double;
    own.controls[own.seek(.{ .kind = .control, .number = 96 }).?].job = .delete;
    own.controls[own.seek(.{ .kind = .control, .number = 97 }).?].job = .shift;
    b.say(1, &.{ 0xb0, 95, 127 });
    b.hit(1, 0x90, pad(0, 0));
    b.say(1, &.{ 0xb0, 95, 0 });
    const copy = for (1..Session.scenes) |i| {
        if (s.at(.{ .strip = 0, .scene = i }) != null) break i;
    } else return error.NoCopy;
    try equal(0, s.strips.items[0].launched);
    b.say(1, &.{ 0xb0, 97, 127 });
    b.hit(1, 0x90, pad(0, @intCast(copy)));
    b.say(1, &.{ 0xb0, 97, 0 });
    try equal(copy, s.open.scene);
    try equal(0, s.strips.items[0].launched);
    b.say(1, &.{ 0xb0, 96, 127 });
    b.hit(1, 0x90, pad(0, @intCast(copy)));
    b.say(1, &.{ 0xb0, 96, 0 });
    try expect(s.at(.{ .strip = 0, .scene = copy }) == null and s.at(from) != null);
    // An empty place stops the track, a whole scene launches.
    b.hit(1, 0xb0, 89);
    try equal(0, s.strips.items[0].launched);
    // What is far away comes into sight.
    b.hit(1, 0xb0, 92);
    try equal(1, b.live(1).y);
    try equal(0, b.lamps[1][0x90][pad(0, 0)].?);
    b.hit(1, 0xb0, 91);
    b.hit(1, 0xb0, 91);
    try equal(0, b.live(1).y);
    // Past the last track there is nothing to press.
    b.hit(1, 0x90, pad(7, 0));
    b.hit(1, 0xb0, 94);
    try equal(0, b.live(1).x);
}
test "on the page of the keys the pads play the scale, and the lamps show the root" {
    const b = try Bench.init(&.{lpx});
    defer b.deinit();
    const s = b.t.s;
    const m = b.m;
    // On the page of the clips nothing plays.
    try equal(@as(u32, 0), m.pads[1][0][pad(0, 7)].load(.monotonic));
    b.hit(1, 0xb0, 96);
    try equal(.keys, b.live(1).page);
    const st = &s.slot().?.clip.settings;
    const first: Midi.Pad = @bitCast(m.pads[1][0][pad(0, 7)].load(.monotonic));
    try equal(48 + @as(i32, st.root), first.pitch);
    // The first pad of the next row is the fourth one of this row.
    const fourth: Midi.Pad = @bitCast(m.pads[1][0][pad(3, 7)].load(.monotonic));
    const above: Midi.Pad = @bitCast(m.pads[1][0][pad(0, 6)].load(.monotonic));
    try equal(fourth, above);
    try expect(b.lamps[1][0x90][pad(0, 7)].? != b.lamps[1][0x90][pad(1, 7)].?);
    // It sounds, as hard as it was hit, and lights up while it is held.
    b.say(1, &.{ 0x90, pad(0, 7), 77 });
    const n = s.engine.inbox.pop().?;
    try expect(n.on and n.pitch == first.pitch and n.velocity == 77);
    try expect(b.lamps[1][0x90][pad(0, 7)].? != b.lamps[1][0x90][pad(7, 7)].?);
    b.say(1, &.{ 0x80, pad(0, 7), 0 });
    // An octave higher.
    b.hit(1, 0xb0, 91);
    const higher: Midi.Pad = @bitCast(m.pads[1][0][pad(0, 7)].load(.monotonic));
    try equal(@as(u32, first.pitch) + 12, higher.pitch);
    b.hit(1, 0xb0, 95);
    try equal(@as(u32, 0), m.pads[1][0][pad(0, 7)].load(.monotonic));
}
test "on the page of the steps notes come, grow and go" {
    const b = try Bench.init(&.{lpx});
    defer b.deinit();
    const s = b.t.s;
    b.hit(1, 0xb0, 97);
    try equal(.steps, b.live(1).page);
    const c = &s.slot().?.clip;
    const had = c.notes().len;
    b.hit(1, 0x90, pad(2, 7));
    try equal(had + 1, c.notes().len);
    const step = Ui.notes.stepOf(b.t.ui);
    const mine = for (c.notes()) |n| {
        if (n.start == 2 * step and n.lane == s.lane()) break n;
    } else return error.NoNote;
    try equal(48 + @as(i32, c.settings.root), mine.pitch);
    // One is held, and another one says how far it goes.
    b.say(1, &.{ 0x90, pad(2, 7), 100 });
    b.say(1, &.{ 0x90, pad(5, 7), 100 });
    b.say(1, &.{ 0x90, pad(5, 7), 0 });
    b.say(1, &.{ 0x90, pad(2, 7), 0 });
    try equal(had + 1, c.notes().len);
    const longer = for (c.notes()) |n| {
        if (n.start == 2 * step and n.pitch == mine.pitch) break n;
    } else return error.NoNote;
    try equal(4 * step, longer.length);
    // A new one can be drawn like that at once.
    b.say(1, &.{ 0x90, pad(0, 5), 100 });
    b.say(1, &.{ 0x90, pad(1, 5), 100 });
    b.say(1, &.{ 0x90, pad(1, 5), 0 });
    b.say(1, &.{ 0x90, pad(0, 5), 0 });
    try equal(had + 2, c.notes().len);
    // Pressed again, it goes.
    b.hit(1, 0x90, pad(2, 7));
    try equal(had + 1, c.notes().len);
    // The buttons at the side are pages of steps, and there is nothing behind the last.
    b.hit(1, 0xb0, 79);
    try equal(8 * step, b.live(1).at);
    b.hit(1, 0xb0, 19);
    try expect(b.live(1).at < c.length());
    b.hit(1, 0xb0, 94);
    try expect(b.live(1).at < c.length());
}
test "a drum rack has its pads, how hard, and the steps of one pad" {
    const b = try Bench.init(&.{lpx});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    b.t.ui.select(s, s.strips.items.len - 1);
    b.hit(1, 0xb0, 96);
    try expect(Ui.Tracker.drums(s));
    const key: Midi.Pad = @bitCast(b.m.pads[1][0][pad(1, 7)].load(.monotonic));
    try equal(Drum.first_key + 1, key.pitch);
    b.hit(1, 0x90, pad(1, 7));
    try equal(1, b.live(1).pad);
    const loud: Midi.Pad = @bitCast(b.m.pads[1][0][pad(7, 4)].load(.monotonic));
    try expect(loud.pitch == key.pitch and loud.velocity == 127);
    // The upper half has no keys. It makes a clip if there is none.
    try equal(@as(u32, 0), b.m.pads[1][0][pad(0, 0)].load(.monotonic));
    b.hit(1, 0x90, pad(4, 0));
    const c = &s.slot().?.clip;
    try equal(1, c.notes().len);
    try equal(Drum.first_key + 1, c.notes()[0].pitch);
    try equal(4 * Ui.notes.stepOf(b.t.ui), c.notes()[0].start);
    try expect(b.lamps[1][0x90][pad(4, 0)].? != 0);
}
test "the mixer page is a row of bars" {
    const b = try Bench.init(&.{lpx});
    defer b.deinit();
    const s = b.t.s;
    const m = s.strips.items[0].channel;
    // The page of the clips has the mixer behind it, if there is no button for that.
    b.hit(1, 0xb0, 95);
    try equal(.mixer, b.live(1).page);
    b.hit(1, 0x90, pad(0, 0));
    try equal(100, m.nearest(0));
    b.hit(1, 0x90, pad(0, 7));
    try equal(0, m.nearest(0));
    try equal(0, b.lamps[1][0x90][pad(0, 3)].?);
    b.hit(1, 0xb0, 79);
    try equal(.pan, b.live(1).board);
    b.hit(1, 0x90, pad(0, 0));
    try equal(100, m.nearest(1));
    b.hit(1, 0x90, pad(0, 7));
    try equal(-100, m.nearest(1));
    for ([_]u8{ 3, 4 }) |r| {
        b.hit(1, 0x90, pad(0, r));
        try equal(0, m.nearest(1));
    }
    b.hit(1, 0xb0, 39);
    try equal(.mute, b.live(1).board);
    b.hit(1, 0x90, pad(0, 4));
    try equal(1, m.nearest(2));
    b.hit(1, 0x90, pad(0, 4));
    try equal(0, m.nearest(2));
}
test "motors go where the value is, and hold still in a hand" {
    const b = try Bench.init(&.{"X-Touch"});
    defer b.deinit();
    const s = b.t.s;
    const m = s.strips.items[0].channel;
    const live = b.live(1);
    try same("Mackie Control", live.entry.model.name.text());
    // Names and values stand on it.
    try expect(b.told(&.{ 0xf0, 0, 0, 0x66, 0x14, 0x12, 0 }));
    m.set(0, 0);
    b.settle();
    try equal(0, b.lamps[1][0xe0][0].?);
    m.set(0, 100);
    b.settle();
    // In one bend the lower half comes first.
    const full: u32 = @intFromFloat(@round(m.shareAt(0, 100) * 16383));
    var found = false;
    for (0..128) |low| if (b.lamps[1][0xe0][low]) |high| {
        found = found or @as(u32, high) * 128 + low == full;
    };
    try expect(found);
    // It is moved: only the letters say so at once, and nothing pulls at it.
    b.lamps[1][0xe0] = @splat(null);
    b.say(1, &.{ 0xe0, 0, 32 });
    try near(@as(f32, 32 * 128) / 16383, m.shareAt(0, m.heard(0)), 0.02);
    for (b.lamps[1][0xe0]) |x| try equal(null, x);
    // The endless knobs above turn the sides, a step back with 65.
    m.set(1, 0);
    b.say(1, &.{ 0xb0, 16, 5 });
    const there = m.nearest(1);
    try expect(there > 0);
    b.say(1, &.{ 0xb0, 16, 65 });
    try expect(m.nearest(1) < there);
    // Mute has its button and its lamp, one lamp for each state.
    b.hit(1, 0x90, 16);
    try equal(1, m.nearest(2));
    try equal(127, b.lamps[1][0x90][16].?);
}
test "an extension stands to the right of its mixer" {
    const b = try Bench.init(&.{ "X-Touch", "X-Touch Ext" });
    defer b.deinit();
    const s = b.t.s;
    for (0..12) |_| _ = try s.addTrack(.midi);
    b.settle();
    try equal(0, b.live(1).x);
    try equal(8, b.live(2).x);
    s.strips.items[9].channel.set(0, 0);
    b.say(2, &.{ 0xe1, 0, 64 });
    try expect(s.strips.items[9].channel.nearest(0) > 0);
    // The banks move both.
    const model = &b.live(1).entry.model;
    const i = for (model.all(), 0..) |*c, i| {
        if (c.job == .right) break i;
    } else return error.NoButton;
    b.hit(1, 0x90, model.controls[i].at.number);
    try equal(1, b.live(1).x);
    try equal(9, b.live(2).x);
}
test "MIDImix factory messages control eight strips, their lamps and master with pickup per bank" {
    const b = try Bench.init(&.{"MIDI Mix"});
    defer b.deinit();
    const s = b.t.s;
    try same("Akai MIDImix", b.live(1).entry.model.name.text());
    try equal(60, b.live(1).entry.model.count);
    _ = try s.addTrack(.audio);
    while (s.strips.items.len < 16) _ = try s.addTrack(.midi);
    _ = try s.addTrack(.back);
    _ = try s.addTrack(.back);
    b.settle();

    // SEND ALL transmits the values together. Every CC in the two blocks is
    // independent, including 46–62 which can also be fine controllers.
    const send = @import("../../rack/module.zig").first_send;
    var packet: [33 * 3]u8 = undefined;
    for ([_]u8{ 16, 20, 24, 28, 46, 50, 54, 58 }, 0..) |base, strip| {
        for ([_]u8{ 30, 90, 110, 60 }, 0..) |start, n| {
            const at = strip * 12 + n * 3;
            packet[at..][0..3].* = .{ 0xb0, base + @as(u8, @intCast(n)), start + @as(u8, @intCast(strip)) };
        }
    }
    packet[96..].* = .{ 0xb0, 62, 80 };
    b.say(1, &packet);
    for (s.strips.items[0..8], 0..) |strip, i| {
        const m = strip.channel;
        for ([_]usize{ send, send + 1, 1, 0 }, [_]f32{ 30, 90, 110, 60 }) |index, value| {
            const share = (value + @as(f32, @floatFromInt(i))) / 127;
            try equal(@as(i32, @intFromFloat(@round(m.valueAt(index, share)))), m.nearest(index));
        }
    }
    try near(@as(f32, 80) / 127, s.out.shareAt(0, s.out.heard(0)), 0.01);
    b.hit(1, 0x90, 1);
    try equal(1, s.strips.items[0].channel.nearest(2));
    try equal(127, b.lamps[1][0x90][1].?);
    b.say(1, &.{ 0x90, 27, 127 });
    b.hit(1, 0x90, 23);
    b.say(1, &.{ 0x80, 27, 0 });
    try equal(1, s.strips.items[7].channel.nearest(3));
    try equal(0, s.strips.items[7].channel.nearest(2));
    try equal(127, b.lamps[1][0x90][23].?);
    b.hit(1, 0x90, 6);
    try expect(s.strips.items[1].armed);
    try equal(127, b.lamps[1][0x90][6].?);

    // A fader that had already moved on the first bank must pick up again.
    b.m.takeover = .pickup;
    const ninth = s.strips.items[8].channel;
    ninth.set(0, 50);
    b.hit(1, 0x90, 26);
    try equal(8, b.live(1).x);
    try equal(0, b.lamps[1][0x90][1].?);
    try equal(127, b.lamps[1][0x90][25].?);
    b.say(1, &.{ 0xb0, 19, 127 });
    try equal(50, ninth.nearest(0));
    b.say(1, &.{ 0xb0, 19, 0 });
    try equal(0, ninth.nearest(0));
    b.hit(1, 0x90, 25);
    try equal(0, b.live(1).x);
    try equal(127, b.lamps[1][0x90][1].?);
    try equal(0, b.long.items.len);
}
test "Launch Control XL 3 mode and touch reports leave mixer values and the MIDI port alone" {
    const b = try Bench.init(&.{ "Launch Control XL 3 MIDI", "Launch Control XL 3 DAW", "Launch Control XL" });
    defer b.deinit();
    try equal(null, b.t.ui.surfaces.live[1]);
    try same("Launch Control XL 3", b.live(2).entry.model.name.text());
    try same("Launch Control XL", b.live(3).entry.model.name.text());
    try equal(2, b.live(2).out.?);
    const s = b.t.s;
    const index = try s.addTrack(.midi);
    const second = s.strips.items[index].channel;
    second.set(1, 0);
    b.say(2, &.{ 0xb6, 30, 2, 0xbe, 30, 127 });
    try equal(0, second.nearest(1));
    b.say(2, &.{ 0xbf, 30, 127 });
    try equal(100, second.nearest(1));
    b.say(3, &.{ 0xb8, 50, 0 });
    try equal(-100, second.nearest(1));
}
test "original Push and APC40 sequence one clip with independent page controls" {
    const b = try Bench.init(&.{ "Ableton Push User Port", "Akai APC40" });
    defer b.deinit();
    try b.t.s.newClip(.{ .strip = 0, .scene = 1 });
    const clip = &b.t.s.slot().?.clip;
    const step = Ui.notes.stepOf(b.t.ui);
    b.hit(1, 0xb0, 90);
    try equal(.steps, b.live(1).page);
    try equal(.session, b.live(2).page);
    b.hit(1, 0x90, 38); // Bottom row, third column.
    try equal(1, clip.notes().len);
    try equal(step * 2, clip.notes()[0].start);
    b.hit(1, 0xb0, 51);
    b.hit(2, 0x90, 0x3e);
    b.hit(2, 0x90, 0x3e);
    try equal(.session, b.live(1).page);
    try equal(.steps, b.live(2).page);
    b.hit(2, 0x96, 0x39); // Bottom row. On APC40, channel selects the column.
    try equal(2, clip.notes().len);
    try equal(step * 6, clip.notes()[1].start);
}
test "survey releases a step preview and a mixer button without deleting notes or leaving pickup latched" {
    const b = try Bench.init(&.{ "Ableton Push User Port", "MIDI Mix" });
    defer b.deinit();
    const s = b.t.s;
    try s.newClip(.{ .strip = 0, .scene = 1 });
    b.hit(1, 0xb0, 90);
    b.hit(1, 0x90, 36);
    b.say(1, &.{ 0x90, 36, 127 });
    b.say(2, &.{ 0x90, 27, 127 });
    try expect(b.t.ui.tracker.held != null and b.live(2).holds(.shift));
    Surfaces.pauseInput(b.t.ui, s, 1);
    b.m.listen(1);
    b.say(1, &.{ 0x80, 36, 0 });
    b.m.listen(Midi.nobody);
    try expect(b.t.ui.tracker.held == null and b.live(1).hold == null);
    try equal(1, s.slot().?.clip.notes().len);
    try expect(b.live(2).holds(.shift));
    b.hit(1, 0x90, 36);
    try equal(0, s.slot().?.clip.notes().len);

    b.m.takeover = .pickup;
    const first = s.strips.items[0].channel;
    first.set(1, 0);
    b.say(2, &.{ 0xb0, 18, 64 });
    b.say(2, &.{ 0xb0, 18, 90 });
    const pan = first.nearest(1);
    try expect(pan > 0);
    Surfaces.pauseInput(b.t.ui, s, 2);
    try expect(!b.live(2).holds(.shift));
    b.say(2, &.{ 0xb0, 18, 0 });
    try equal(pan, first.nearest(1));
}
test "a learned pad belongs to one physical grid even if twin port labels switch" {
    const b = try Bench.init(&.{ lpx, lpx });
    defer b.deinit();
    const s = b.t.s;
    b.hit(1, 0xb0, 96);
    b.hit(2, 0xb0, 96);
    const n = pad(0, 7);
    const inputs = b.m.slots.getPtr(.in);
    // In the saved project the second grid originally had the unsuffixed name.
    _ = try s.remote.join(alloc, .{ .device = inputs.items[1].name, .input = inputs.items[2].unique, .kind = .note, .number = n }, .play, .onoff);
    b.settle();
    try expect(b.m.pads[1][0][n].load(.monotonic) != 0);
    try equal(0, b.m.pads[2][0][n].load(.monotonic));
    const playing = s.engine.playing.load(.monotonic);
    b.hit(2, 0x90, n);
    try expect(s.engine.playing.load(.monotonic) != playing);
    s.remote.remove(.play);
    b.settle();
    try expect(b.m.pads[2][0][n].load(.monotonic) != 0);
}
test "what the song has given to a control comes first" {
    const b = try Bench.init(&.{lpx});
    defer b.deinit();
    const s = b.t.s;
    const l = try s.remote.join(alloc, .{ .device = .from(lpx), .channel = 0, .kind = .note, .number = pad(0, 0) }, .play, .onoff);
    _ = l;
    b.settle();
    const played = s.engine.playing.load(.monotonic);
    s.stop(0);
    const was = s.strips.items[0].launched;
    b.say(1, &.{ 0x90, pad(0, 0), 100 });
    try expect(s.engine.playing.load(.monotonic) != played);
    try equal(was, s.strips.items[0].launched);
    b.say(1, &.{ 0x90, pad(0, 0), 0 });
    // It lets go of it again.
    s.remote.remove(.play);
    b.settle();
    b.hit(1, 0x90, pad(0, 0));
    try equal(0, s.strips.items[0].launched);
}
test "knobs turn the open device, eight at a time" {
    const b = try Bench.init(&.{"X-Touch Mini"});
    defer b.deinit();
    const s = b.t.s;
    const live = b.live(1);
    live.dials = .device;
    b.settle();
    var room: [Session.longest]u32 = undefined;
    const m = s.patch.find(s.instrument(0, &room)[0]).?;
    const before = m.heard(0);
    for (0..6) |_| b.say(1, &.{ 0xb0, 16, 3 });
    for (0..3) |_| b.say(1, &.{ 0xb0, 16, 67 });
    try expect(m.heard(0) != before);
    // The next eight, and not further than there are.
    const model = &live.entry.model;
    for (model.all()) |*c| if (c.job == .next_knobs) {
        for (0..60) |_| b.hit(1, 0x90, c.at.number);
    };
    try expect(live.bank > 0 and live.bank * 8 < m.params.len);
    for (0..4) |_| b.say(1, &.{ 0xb0, 23, 1 });
}
test "every built-in device stands whatever comes in, and says only what MIDI allows" {
    for (&makers.all, 0..) |*made, k| {
        // Two devices at once, so that there is time for all of them.
        if (k % 2 == 1) continue;
        // Replay the same DAW-port opt-in and identity reply as a real
        // APC64. A manually assigned unrelated port must stay unclaimed.
        var names = [_][]const u8{ "One", "Two" };
        var apc: ?u8 = null;
        for (makers.all[k..@min(k + 2, makers.all.len)], 0..) |profile, i| {
            if (std.mem.eql(u8, profile.name, "APC64")) {
                names[i] = "APC64 DAW";
                apc = @intCast(i + 1);
            }
        }
        const b = try Bench.init(&names);
        defer b.deinit();
        const s = b.t.s;
        _ = try s.addTrack(.audio);
        _ = try s.addTrack(.back);
        const in = b.m.slots.getPtr(.in);
        in.items[1].surface = .from(made.name);
        if (k + 1 < makers.all.len) in.items[2].surface = .from(makers.all[k + 1].name);
        for (in.slice()) |*x| x.use.remote = true;
        for (b.m.slots.getPtr(.out).slice()) |*x| x.met = false;
        b.m.tell();
        b.settle();
        if (apc) |port| {
            b.m.flip(.out, port, .remote);
            b.tick();
            b.say(port, &@import("apc64_tests.zig").identity);
            b.settle();
            try equal(.active, b.live(port).apc.phase);
        }
        try same(made.name, b.live(1).entry.model.name.text());
        if (k + 1 < makers.all.len) try same(makers.all[k + 1].name, b.live(2).entry.model.name.text());
        var random = std.Random.DefaultPrng.init(k);
        const r = random.random();
        for (0..600) |_| {
            const port = r.intRangeAtMost(u8, 1, 2);
            const live = b.t.ui.surfaces.live[port] orelse continue;
            const all = live.entry.model.all();
            const c = all[r.uintLessThan(usize, all.len)];
            // Whatever ends the test is not what it is about.
            if (c.job == .record or c.job == .write) continue;
            const v = r.int(u7);
            b.say(port, &.{ @as(u8, switch (c.at.kind) {
                .note => 0x90,
                .control => 0xb0,
                .bend => 0xe0,
                .pressure => 0xa0,
            }) | c.at.channel, if (c.at.kind == .bend) r.int(u7) else c.at.number, if (r.boolean()) 0 else v });
            try expect(live.x >= 0 and live.y >= 0 and live.y < Session.scenes);
            if (r.uintLessThan(u32, 20) == 0) b.t.ui.draw(s);
        }
        // Between the ends of long data there are only small bytes.
        var inside = false;
        for (b.long.items) |x| {
            if (x == 0xf0) {
                try expect(!inside);
                inside = true;
            } else if (x == 0xf7) {
                try expect(inside);
                inside = false;
            } else if (inside) try expect(x < 0x80);
        }
        try expect(!inside);
    }
}
test "the file says which surface a port is, and that it was met" {
    const b = try Bench.init(&.{ "Piano", lpx });
    defer b.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/midi.json", .{tmp.sub_path});
    defer alloc.free(file);
    b.m.remember(std.testing.io, alloc, file);
    b.m.slots.getPtr(.in).items[1].surface = .from("Push 2");
    b.m.slots.getPtr(.in).items[2].surface = .from("-");
    b.m.tell();
    b.settle();
    try same("Push 2", b.live(1).entry.model.name.text());
    try expect(b.t.ui.surfaces.live[2] == null);
    b.m.save();
    const back = try alloc.create(Midi);
    defer alloc.destroy(back);
    back.init(&b.t.s.engine);
    back.remember(std.testing.io, alloc, file);
    const n = for (back.slots.getPtr(.in).slice()) |*x| {
        if (std.mem.eql(u8, x.name.text(), "Piano")) break x;
    } else return error.Forgotten;
    try same("Push 2", n.surface.text());
    const o = for (back.slots.getPtr(.out).slice()) |*x| {
        if (std.mem.eql(u8, x.name.text(), "Piano")) break x;
    } else return error.Forgotten;
    try expect(o.met);
}

test "Launchpad grids reserve empty GM aliases until a drum is loaded" {
    const b = try Bench.init(&.{lpx});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    b.t.ui.select(s, s.strips.items.len - 1);
    const id = Ui.Tracker.drumKit(s).?.id;
    s.patch.find(id).?.set(Drum.legacy, 1);
    b.hit(1, 0xb0, 96);
    b.hit(1, 0xb0, 91);
    try equal(Drum.bank, b.live(1).pad);
    const pads = &b.m.pads[1][0];
    try equal(0, pads[pad(0, 7)].load(.monotonic));
    try equal(0, pads[pad(7, 4)].load(.monotonic));
    b.hit(1, 0x90, pad(1, 7));
    try equal(Drum.bank, b.live(1).pad);
    b.hit(1, 0x90, pad(4, 0));
    try expect(s.slot() == null);
    try same(Ui.Tracker.alias_warning, b.t.ui.status);
    b.hit(1, 0xb0, 97);
    b.hit(1, 0x90, pad(0, 7));
    try expect(s.slot() == null);
    try same(Ui.Tracker.alias_warning, b.t.ui.status);
    try s.setPad(id, Drum.bank, .pulsar_kick);
    b.hit(1, 0x90, pad(0, 7));
    const c = &s.slot().?.clip;
    try equal(1, c.count);
    try equal(52, c.played[0].pitch);
    b.hit(1, 0xb0, 96);
    const key: Midi.Pad = @bitCast(pads[pad(0, 7)].load(.monotonic));
    const loud: Midi.Pad = @bitCast(pads[pad(7, 4)].load(.monotonic));
    try expect(key.on and key.pitch == 52);
    try expect(loud.on and loud.pitch == 52 and loud.velocity == 127);
    try equal(0, pads[pad(1, 7)].load(.monotonic));
    // Removing this sound routes that hit to the old cymbal again.
    try s.setPad(id, Drum.bank, null);
    b.hit(1, 0xb0, 92);
    b.hit(1, 0x90, pad(1, 4));
    try equal(13, b.live(1).pad);
    try expect(b.lamps[1][0x90][pad(0, 0)].? != 0);
    b.hit(1, 0x90, pad(0, 0));
    try equal(0, c.count);
}

const Wing = @import("../wing_daw.zig");
test "WING MCU is opt-in, follows port roles instead of enumeration order, and banks all three units" {
    const b = try Bench.init(&.{ "WING 3", "WING 4", "WING 2", "WING 1" });
    defer b.deinit();
    const ui = b.t.ui;
    const s = b.t.s;
    for (0..32) |_| _ = try s.addTrack(.midi);
    try equal(0, Wing.status(ui).count);
    try expect(b.long.items.len == 0 and b.m.lights.empty());
    for (1..5) |i| try expect(ui.surfaces.live[i] == null);
    try Wing.enable(ui, s, 3, false);
    try equal(3, Wing.status(ui).count);
    try expect(!Wing.status(ui).feedback);
    const main = 4;
    const ext1 = 3;
    const ext2 = 1;
    const general = 2;
    try equal(0, b.live(main).x);
    try equal(8, b.live(ext1).x);
    try equal(16, b.live(ext2).x);
    try expect(ui.surfaces.live[general] == null);
    for ([_]u8{ main, ext1, ext2 }) |port| {
        try equal(~@as(u64, 0), b.m.taken[port][0][0].load(.monotonic));
        try equal(null, b.live(port).out);
        try equal(0, b.m.slots.getPtr(.in).items[port].surface.len);
    }
    try equal(0, b.m.taken[general][0][0].load(.monotonic));
    b.hit(general, 0x90, 16);
    try equal(0, s.strips.items[0].channel.get(2));
    b.hit(ext1, 0x90, 16);
    try equal(1, s.strips.items[8].channel.get(2));
    b.hit(ext2, 0x90, 24);
    try equal(16, s.open.strip);
    b.say(main, &.{ 0xe0, 0, 32 });
    const channel = s.strips.items[0].channel;
    try near(@as(f32, 32 * 128) / 16383, channel.shareAt(0, channel.heard(0)), 0.02);
    // The bank button and extender fader can be in one UI frame.
    b.m.parse(main, Midi.now(), &.{ 0x90, 47, 127, 0x90, 47, 0 });
    b.m.parse(ext2, Midi.now(), &.{ 0x90, 16, 127, 0x90, 16, 0 });
    b.tick();
    try equal(9, Wing.status(ui).first);
    try equal(16, b.live(ext1).x);
    try equal(24, b.live(ext2).x);
    try equal(1, s.strips.items[24].channel.get(2));
    try equal(0, s.strips.items[16].channel.get(2));
    b.hit(main, 0x90, 48);
    try equal(8, Wing.status(ui).first);
    b.hit(main, 0x90, 41);
    try equal(.send_a, b.live(ext1).dials);
    try equal(.send_a, b.live(ext2).dials);
    try expect(b.long.items.len == 0 and b.m.lights.empty());
    Wing.disable(ui, s);
    try equal(0, Wing.status(ui).count);
    for (1..5) |i| try expect(ui.surfaces.live[i] == null);
    try expect(b.m.lights.empty());
}

test "WING Rack and Compact separate MCU from General, restore MAP and require complete pairs" {
    for ([_][2][]const u8{ .{ "WING-Rack Port 1", "WING-Rack Port 2" }, .{ "WING-Compact Port 1", "WING-Compact Port 2" } }) |names| {
        const b = try Bench.init(&names);
        defer b.deinit();
        const s = b.t.s;
        const ui = b.t.ui;
        b.m.flip(.in, 1, .remote);
        const input = &b.m.slots.getPtr(.in).items[1];
        try expect(!input.use.remote);
        try std.testing.expectError(error.NoSuchPort, Wing.enable(ui, s, 2, true));
        try expect(b.m.lights.empty() and !input.use.remote);
        try Wing.enable(ui, s, 1, false);
        try expect(input.use.remote and input.wing_map);
        try expect(ui.surfaces.live[2] == null);
        try std.testing.expectError(error.NoSuchPort, Wing.enable(ui, s, 3, true));
        try expect(!Wing.status(ui).feedback);
        try equal(1, Wing.status(ui).count);
        b.hit(1, 0x90, 16);
        try equal(1, s.strips.items[0].channel.get(2));
        b.plug(&.{});
        b.tick();
        try expect(!input.use.remote and !input.wing_map);
        try equal(0, Wing.status(ui).count);
        b.plug(&names);
        b.tick();
        try expect(ui.surfaces.live[1] == null and b.m.lights.empty());
        b.m.flip(.out, 1, .notes);
        try std.testing.expectError(error.PortBusy, Wing.enable(ui, s, 1, true));
        try equal(0, Wing.status(ui).count);
    }
}

test "WING feedback stays on the expected DAW endpoints, respects touch and never resets motors on exit" {
    const b = try Bench.init(&.{ "WING 1", "WING 2", "WING 3", "WING 4" });
    defer b.deinit();
    const ui = b.t.ui;
    const s = b.t.s;
    try Wing.enable(ui, s, 2, true);
    try expect(Wing.status(ui).feedback);
    var saw: [2]bool = @splat(false);
    while (b.m.lights.pop()) |l| {
        try expect(l.port == 1 or l.port == 2);
        try equal(@as(u32, 49) + l.port, l.expected);
        if (l.long != 0) {
            var packet: [128]u8 = undefined;
            b.m.letters.pop(packet[0..l.long]);
            try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0, 0, 0x66, if (l.port == 1) @as(u8, 0x14) else 0x15, 0x12 }, packet[0..6]);
            saw[l.port - 1] = true;
        }
    }
    try expect(saw[0] and saw[1]);
    b.settle();
    b.lamps[1][0xe0] = @splat(null);
    b.say(1, &.{ 0x90, 104, 127 });
    s.strips.items[0].channel.set(0, 0);
    b.settle();
    for (b.lamps[1][0xe0]) |value| try equal(null, value);
    b.say(1, &.{ 0x90, 104, 0 });
    b.settle();
    try equal(0, b.lamps[1][0xe0][0].?);
    try expect(!b.m.slots.getPtr(.out).items[1].use.remote);
    try expect(!b.m.slots.getPtr(.out).items[1].met);
    Wing.disable(ui, s);
    try expect(b.m.lights.empty());
    try Wing.enable(ui, s, 2, true);
    b.collect();
    b.plug(&.{ "WING 1", "Keys", "WING 3", "WING 4" });
    b.tick();
    try equal(0, Wing.status(ui).count);
    try expect(ui.surfaces.live[1] == null);
    try equal(0, b.count.*);
}

test "WING and a paired tablet share the transport and strip without motor feedback" {
    const control = @import("control");
    const Network = control.Network;
    const Tablet = @import("../../tablet/tablet.zig");
    const Nearby = @import("../nearby.zig");
    const b = try Bench.init(&.{ "WING-Rack Port 1", "WING-Rack Port 2" });
    defer b.deinit();
    const s = b.t.s;
    try Wing.enable(b.t.ui, s, 1, false);
    s.engine.perform(false);

    // Use real Nearby packets over loopback. No discovery or physical MIDI.
    const id = 0x77105;
    const code: control.Seal.Code = "TAB1ETC0DE12".*;
    const tablet = try Tablet.create(alloc, 48000, .{ .name = "Pad", .id = id, .code = code, .port = 0, .broadcast = false, .bonjour = false });
    defer tablet.destroy();
    var link = Nearby{ .alloc = alloc, .options = .{ .port = 0, .broadcast = false } };
    defer link.close(s);
    try link.setNetwork(true);
    const port = (tablet.station orelse return error.NoStation).port;
    link.network.?.sight(.{ .id = id, .data = .{ .ip = .{ 127, 0, 0, 1 }, .port = 0 }, .control = port });
    try link.connect(&.{ .network = id }, &.from("Pad"));
    try link.pair(id, &control.Seal.show(code));
    const pixels = try alloc.alloc(u32, 1024 * 768);
    defer alloc.free(pixels);
    const Stage = enum { pairing, from_desk, from_pad, without_usb };
    var stage: Stage = .pairing;
    for (0..3000) |_| {
        const now = Network.now();
        _ = tablet.tick(now);
        _ = link.hear(s, false);
        const v = tablet.view(.{ .there = 0 });
        switch (stage) {
            .pairing => if (tablet.device(0) != null and v.channel == s.strip().channel.id) {
                tablet.show(.{ .there = 0 });
                // Fader, mute and play.
                b.say(1, &.{ 0xe0, 0, 32, 0x90, 16, 127, 0x80, 16, 0, 0x90, 94, 127, 0x80, 94, 0 });
                stage = .from_desk;
            },
            .from_desk => if (v.playing and v.muted and v.level == s.strip().channel.nearest(0)) {
                tablet.paint(1024, 768, pixels);
                tablet.pointer(1, 660, 100, .down, now);
                tablet.pointer(1, 660, 100, .up, now);
                stage = .from_pad;
            },
            .from_pad => if (!s.engine.playing.load(.acquire) and !v.playing) {
                b.plug(&.{});
                b.tick();
                try equal(0, Wing.status(b.t.ui).count);
                tablet.paint(1024, 768, pixels);
                tablet.pointer(2, 440, 100, .down, now);
                tablet.pointer(2, 440, 100, .up, now);
                stage = .without_usb;
            },
            .without_usb => if (v.playing and s.engine.playing.load(.acquire)) break,
        }
        try expect(b.count.* == 0 and b.long.items.len == 0);
        _ = std.c.nanosleep(&.{ .sec = 0, .nsec = std.time.ns_per_ms }, null);
    } else return error.SurfaceDidNotFollow;
    try expect(!tablet.session.engine.playing.load(.acquire));
}
