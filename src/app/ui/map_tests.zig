//! Tests of the MIDI tab, of map mode and of what devices turn, with two
//! devices that are only names.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Project = @import("../project.zig");
const Midi = @import("../midi.zig");
const Recorder = @import("../recorder.zig");
const Module = @import("../../rack/module.zig");
const Test = @import("tests.zig").Test;
const Remote = Session.Remote;
const Target = Remote.Target;
const Map = Ui.Map;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;

/// Keys and Knobs lie in front of the window.
pub const Desk = struct {
    t: Test,
    m: *Midi,
    pub const keys = 1;
    pub const knobs = 2;
    pub fn init(t: Test) !Desk {
        const m = try alloc.create(Midi);
        m.init(&t.s.engine);
        const d = Desk{ .t = t, .m = m };
        d.plug(true);
        t.ui.midi = m;
        d.tick();
        return d;
    }
    pub fn deinit(d: Desk) void {
        d.t.ui.midi = null;
        alloc.destroy(d.m);
    }
    fn plug(d: Desk, all: bool) void {
        const in = [_]Midi.Found{ .{ .endpoint = 10, .unique = 1, .name = .from("Keys") }, .{ .endpoint = 11, .unique = 2, .name = .from("Knobs") } };
        const out = [_]Midi.Found{ .{ .endpoint = 20, .unique = 3, .name = .from("Keys") }, .{ .endpoint = 21, .unique = 4, .name = .from("Knobs") } };
        d.m.settle(.in, if (all) &in else in[0..1]);
        d.m.settle(.out, if (all) &out else out[0..1]);
        d.m.tell();
    }
    pub fn tick(d: Desk) void {
        _ = d.t.ui.tick(d.t.s);
    }
    pub fn say(d: Desk, port: u8, bytes: []const u8) void {
        d.m.parse(port, Midi.now(), bytes);
        d.tick();
    }
    pub fn link(d: Desk, to: Target, bytes: [2]u8, way: ?Remote.Way) !*Remote.Link {
        const c = Remote.Call.from(knobs, 0, .{ bytes[0], bytes[1], 1 }).?;
        const l = try d.t.s.remote.join(alloc, .{ .device = .from("Knobs"), .channel = c.channel, .kind = c.kind, .number = c.number }, to, Remote.sortOf(d.t.s, to).?);
        if (way) |w| l.way = w;
        d.tick();
        return l;
    }
    /// A key for this target is struck and let go.
    fn press(d: Desk, to: Target) !void {
        if (d.t.s.remote.find(to) == null) _ = try d.link(to, .{ 0x95, @intCast(d.t.s.remote.links.items.len) }, null);
        const l = d.t.s.remote.find(to).?;
        const key: u8 = @intCast(l.from.number);
        d.say(knobs, &.{ 0x95, key, 100, 0x85, key, 0 });
    }
};

test "the MIDI tab says what each device is there for" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    try t.click(.midi);
    try expect(t.ui.tab == .midi and t.ui.low);
    const in = &d.m.slots.getPtr(.in).items[1];
    const p = Ui.Ports.Port{ .side = .in, .index = 1 };
    inline for (.{ .notes, .sync, .remote }) |what| {
        try t.click(.{ .use = .{ .port = p, .what = what } });
        try expect(!@field(in.use, @tagName(what)));
        try t.click(.{ .use = .{ .port = p, .what = what } });
        try expect(@field(in.use, @tagName(what)));
    }
    // One point is a millisecond, and a double click brings back none.
    const at = try t.spot(.{ .offset = p });
    t.drag(at, .{ at[0], at[1] - 25 });
    try equal(25, in.offset);
    t.drag(at, .{ at[0], at[1] + 900 });
    try equal(Midi.offsets[0], in.offset);
    try t.press(.{ .offset = p }, 2);
    try equal(0, in.offset);
    try t.click(.{ .takeover = .scale });
    try equal(.scale, d.m.takeover);
    // The clocks of the outputs count together.
    try expect(!t.s.engine.ticking.load(.monotonic));
    try t.click(.{ .use = .{ .port = .{ .side = .out, .index = 2 }, .what = .sync } });
    try expect(t.s.engine.ticking.load(.monotonic));
    // Lamps are lit for a moment.
    d.say(1, &.{ 0xb0, 1, 5 });
    try expect(Ui.Ports.lit(t.ui, .in) and !Ui.Ports.lit(t.ui, .out));
    for (0..5) |_| d.tick();
    try expect(!Ui.Ports.lit(t.ui, .in));
    // One that is gone is not in the list, and it can be scrolled too far.
    d.plug(false);
    try t.gone(.{ .offset = .{ .side = .in, .index = 2 } });
    t.ui.wheel(t.s, at[0], at[1], 0, 5000);
    _ = try t.spot(.{ .offset = p });
    try t.click(.midi);
    try equal(.clip, t.ui.tab);
}
test "a track chooses its device, its channel and its lane" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    t.ui.tab = .devices;
    const x = s.strip();
    const next = Ui.Action{ .ear = .{ .strip = 0, .by = 1 } };
    try t.click(next);
    try equal(.all, x.source.from);
    try t.click(next);
    try same("Keys", x.source.device.text());
    try t.click(.{ .channel = .{ .strip = 0, .by = 1 } });
    try equal(1, x.source.channel);
    const track = x.module.state.track;
    try equal(1, track.hears[1].load(.monotonic));
    // What no track has chosen still plays the open one.
    try equal(0xffff, track.hears[2].load(.monotonic));
    for (0..4) |k| {
        try equal(k, s.lane());
        try t.click(.{ .keys = 1 });
    }
    try equal(0, s.lane());
    // Its device is away. The track remembers it.
    d.plug(false);
    d.m.settle(.in, &.{});
    d.m.tell();
    d.tick();
    try expect(!Session.Ears.there(s, &x.source) and track.hears[1].load(.monotonic) == 0);
    t.ui.draw(s);
    d.plug(true);
    d.tick();
    try equal(1, track.hears[1].load(.monotonic));
    // It can be taken back. The lane is no step of its own.
    t.ui.command(s, .undo);
    try same("Keys", s.strip().source.device.text());
    try equal(0, s.strip().source.channel);
    try equal(0xffff, track.hears[1].load(.monotonic));
    t.ui.command(s, .undo);
    try equal(.all, s.strip().source.from);
    t.ui.command(s, .undo);
    try equal(.open, s.strip().source.from);
}
test "a click and a control belong together from then on" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const m = s.strips.items[0].channel;
    const level = Target{ .setting = .{ .id = m.id, .index = 0 } };
    // Without a choice, controls play as before.
    try t.click(.map);
    d.say(Desk.knobs, &.{ 0xb2, 21, 90 });
    try equal(0, s.remote.links.items.len);
    try expect(s.engine.inbox.pop() != null);
    const before = m.get(0);
    try t.click(.{ .fader = m.id });
    try equal(level, t.ui.map.chosen.?);
    d.tick();
    d.say(Desk.knobs, &.{ 0xb2, 21, 90 });
    const l = s.remote.find(level).?;
    try expect(l.from.same(&.{ .device = .from("Knobs"), .input = 2, .manual = true, .channel = 2, .number = 21 }));
    try expect(before == m.get(0) and s.engine.inbox.pop() == null);
    // Another one takes its place.
    d.say(Desk.keys, &.{ 0xb0, 7, 90 });
    try equal(1, s.remote.links.items.len);
    try same("Keys", s.remote.find(level).?.from.device.text());
    d.say(Desk.knobs, &.{ 0xb2, 21, 91 });
    try expect(t.ui.key(s, 0x1b, .{}) and !t.ui.map.on);
    d.tick();
    // It goes the way of the fader.
    for ([_]u7{ 0, 40, 127 }) |v| {
        d.say(Desk.knobs, &.{ 0xb2, 21, v });
        try equal(@as(i32, @intFromFloat(@round(m.valueAt(0, @as(f32, @floatFromInt(v)) / 127)))), m.get(0));
    }
    try equal(125, m.get(0));
    try expect(s.engine.inbox.pop() == null);
    // The same control of another device does nothing, but plays.
    d.say(Desk.keys, &.{ 0xb2, 21, 3 });
    try expect(m.get(0) == 125 and s.engine.inbox.pop() != null);
    // Unplugging the assigned device must not give another one its mapping.
    d.m.settle(.in, &.{.{ .endpoint = 10, .unique = 1, .name = .from("Keys") }});
    d.tick();
    d.say(Desk.keys, &.{ 0xb2, 21, 0 });
    try equal(125, m.get(0));
    try expect(s.engine.inbox.pop() != null);
}
test "half a message, a release and a held key are not learned" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const second: u64 = @intFromFloat(Midi.second());
    try t.click(.map);
    try t.click(.tempo);
    d.tick();
    var time: u64 = 1000 * second;
    const at = struct {
        fn f(x: Desk, now: *u64, after: u64, bytes: []const u8) ?Remote.Source {
            now.* += after;
            x.m.parse(Desk.knobs, now.*, bytes);
            x.tick();
            return if (x.t.s.remote.find(.tempo)) |l| l.from else null;
        }
    }.f;
    // The number of a knob, and then where it is.
    const by_number = at(d, &time, second, &.{ 0xb0, 99, 1, 0xb0, 98, 5, 0xb0, 6, 64, 0xb0, 38, 3 }).?;
    try equal(Remote.Kind.nrpn, by_number.kind);
    try equal(133, by_number.number);
    try equal(16383, by_number.top);
    // Something that was pressed before is let go.
    s.remote.remove(.tempo);
    try equal(null, at(d, &time, second, &.{ 0x80, 60, 0, 0xb0, 20, 0 }));
    // Both halves of a fine knob, and later the second one alone.
    const halves = at(d, &time, second, &.{ 0xb0, 1, 64, 0xb0, 33, 12 }).?;
    try equal(Remote.Kind.fine, halves.kind);
    try equal(1, halves.number);
    try equal(33, at(d, &time, second, &.{ 0xb0, 33, 12 }).?.number);
    try equal(6, at(d, &time, second, &.{ 0xb0, 6, 12 }).?.number);
    // A key is pressed down while it is held.
    try equal(.note, at(d, &time, second, &.{ 0x90, 60, 100, 0xd0, 50 }).?.kind);
    try equal(.note, at(d, &time, 3 * second, &.{ 0xd0, 90, 0x80, 60, 0, 0xd0, 20 }).?.kind);
    try equal(.pressure, at(d, &time, second, &.{ 0xd0, 90 }).?.kind);
    try equal(.bend, at(d, &time, second, &.{ 0xe0, 0, 90 }).?.kind);
    // An endless knob is recognized while it is learned.
    _ = at(d, &time, second, &.{ 0xb0, 50, 1 });
    try equal(.absolute, s.remote.find(.tempo).?.way);
    _ = at(d, &time, second / 50, &.{ 0xb0, 50, 1, 0xb0, 50, 1 });
    try equal(.relative, s.remote.find(.tempo).?.way);
    try t.click(.map);
    d.tick();
    const tempo = s.engine.tempo.load(.monotonic);
    d.say(Desk.knobs, &.{ 0xb0, 50, 1, 0xb0, 50, 1, 0xb0, 50, 127 });
    try equal(tempo + 1, s.engine.tempo.load(.monotonic));
    try equal(1, s.remote.links.items.len);
}
test "every command can be given from a device" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const e = &s.engine;
    const fx = try s.load(0, .{ .kind = .echo }, null);
    const sound = try s.addTrack(.audio);
    try Recorder.nextSource(s, sound, 1);
    s.show(.{ .strip = 0, .scene = 0 });
    try s.putClip(.{ .strip = 0, .scene = 1 }, s.at(s.open).?);
    s.show(.{ .strip = 0, .scene = 0 });
    const x = &s.strips.items[0];
    const id = x.module.id;
    for ([_]bool{ true, false }) |on| {
        try d.press(.play);
        try equal(on, e.playing.load(.monotonic));
        try d.press(.follow);
        try equal(on, e.follow.load(.monotonic));
        try d.press(.{ .power = fx.id });
        try equal(on, fx.off.load(.monotonic));
        try d.press(.{ .arm = s.strips.items[sound].module.id });
        try equal(on, s.strips.items[sound].armed);
        try d.press(.{ .lane = 2 });
        try equal(on, s.slot().?.clip.silent >> 2 & 1 != 0);
        try d.press(.{ .setting = .{ .id = x.channel.id, .index = 3 } });
        try equal(@intFromBool(on), s.strips.items[sound].channel.get(4));
    }
    for ([_]bool{ true, false }) |on| {
        try d.press(.record);
        try equal(on, s.recording());
    }
    try d.press(.{ .clip = .{ .id = id, .scene = 1 } });
    try expect(x.launched == 1 and s.open.scene == 0);
    try d.press(.{ .clip = .{ .id = id, .scene = 9 } });
    try equal(null, x.launched);
    try d.press(.{ .scene = 1 });
    try expect(x.launched == 1 and s.open.scene == 1);
    try d.press(.{ .stop = id });
    try equal(null, x.launched);
    try d.press(.up);
    try d.press(.launch);
    try expect(x.launched == 0 and s.open.scene == 0);
    try d.press(.stop_all);
    try equal(null, x.launched);
    for ([_]Target{ .right, .down, .left, .up }, [_]Session.Spot{ .{ .strip = 1, .scene = 0 }, .{ .strip = 1, .scene = 1 }, .{ .strip = 0, .scene = 1 }, .{ .strip = 0, .scene = 0 } }) |to, spot| {
        try d.press(to);
        try equal(spot, s.open);
    }
    const n = s.slot().?;
    const seed = n.seed;
    const look = n.style;
    try d.press(.seed);
    try d.press(.part);
    try expect(n.seed != seed and n.part != .main);
    try d.press(.later);
    try expect(n.style != look);
    try d.press(.earlier);
    try equal(look, n.style);
    // Two taps half a second apart, as the device heard them.
    e.playing.store(false, .monotonic);
    const l = try d.link(.tap, .{ 0x95, 90 }, null);
    const time = Midi.now();
    for (0..2) |k| d.m.parse(Desk.knobs, time + k * @as(u64, @intFromFloat(Midi.second() / 2)), &.{ 0x95, @as(u8, @intCast(l.from.number)), 9, 0x85, @as(u8, @intCast(l.from.number)), 0 });
    d.tick();
    try equal(120, e.tempo.load(.monotonic));
    // Each step of a knob is a beat in a minute.
    _ = try d.link(.tempo, .{ 0xb0, 1 }, null);
    for ([_]u7{ 0, 64, 127 }, [_]u32{ 60, 124, 187 }) |v, bpm| {
        d.say(Desk.knobs, &.{ 0xb0, 1, v });
        try equal(@as(f32, @floatFromInt(bpm)), e.tempo.load(.monotonic));
    }
    // A key goes to the next choice, and round.
    const modes = Module.describe(.echo).params;
    const which = for (modes, 0..) |*p, i| {
        if (p.labels != null and p.labels.?.len > 2) break i;
    } else unreachable;
    const was = fx.get(which);
    for (0..modes[which].labels.?.len) |k| {
        if (k > 0) try expect(fx.get(which) != was);
        try d.press(.{ .setting = .{ .id = fx.id, .index = @intCast(which) } });
    }
    try equal(was, fx.get(which));
    // One control can turn several things.
    for ([_]usize{ 0, sound }) |i| _ = try d.link(.{ .setting = .{ .id = s.strips.items[i].channel.id, .index = 1 } }, .{ 0xb0, 70 }, null);
    d.say(Desk.knobs, &.{ 0xb0, 70, 127 });
    for ([_]usize{ 0, sound }) |i| try equal(100, s.strips.items[i].channel.get(1));
}
test "links go with what they turn, are taken back and come back from a file" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const fx = try s.load(0, .{ .kind = .echo }, null);
    try s.addStrip(.drums);
    const pads = for (s.patch.modules.items) |m| {
        if (m.kind == .drums and s.stripOf(m.id) == 1) break m;
    } else unreachable;
    const hat = s.patch.onPad(pads.id, 6).?;
    t.ui.mark(s);
    const id = s.strips.items[1].module.id;
    const all = [_]Target{ .{ .setting = .{ .id = fx.id, .index = 1 } }, .{ .setting = .{ .id = hat.id, .index = 2 } }, .{ .setting = .{ .id = pads.id, .index = 5 } }, .{ .power = fx.id }, .{ .clip = .{ .id = id, .scene = 7 } }, .{ .stop = id }, .{ .scene = 15 }, .stop_all, .play, .record, .tempo, .tap, .follow, .seed, .part, .earlier, .later, .{ .lane = 3 }, .left, .right, .up, .down, .launch };
    for (all, 0..) |to, i| {
        const l = try d.link(to, .{ if (i % 2 == 0) 0xb9 else 0x90, @intCast(i) }, if (i % 3 == 0) .toggle else null);
        l.low = 0.25;
        l.high = @as(f32, @floatFromInt(i)) / 100;
    }
    t.ui.mark(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(all.len, again.remote.links.items.len);
    for (s.remote.links.items, again.remote.links.items) |*a, *b| {
        try expect(a.from.same(&b.from) and a.low == b.low and a.high == b.high and a.way == b.way);
        // Modules have other numbers there, but the same names.
        var bufs: [2][64]u8 = undefined;
        var more: [2][96]u8 = undefined;
        try same(Map.nameOf(s, a.to, &bufs[0]), Map.nameOf(again, b.to, &bufs[1]));
        try same(Map.placeOf(s, a.to, &more[0]), Map.placeOf(again, b.to, &more[1]));
    }
    // What a newer version knows, or what is no control at all, is left out.
    const changes = [_][2][]const u8{ .{ "\"to\":\"stop_all\"", "\"to\":\"stop_a11\"" }, .{ "\"to\":\"launch\"", "\"to\":\"clip\"  " }, .{ "\"channel\":10,\"number\":0,", "\"channel\":99,\"number\":0," }, .{ "\"index\":15", "\"index\":95" } };
    var other = try alloc.dupe(u8, text);
    defer alloc.free(other);
    for (changes) |c| {
        const place = std.mem.find(u8, other, c[0]).?;
        @memcpy(other[place..][0..c[1].len], c[1]);
    }
    const damaged = try Project.read(alloc, 48000, other);
    defer damaged.destroy();
    try equal(all.len - changes.len, damaged.remote.links.items.len);

    // A new sound makes a new module of a sampler. Its link follows.
    const renewed = try s.renew(hat.id);
    try expect(s.remote.find(.{ .setting = .{ .id = renewed.id, .index = 2 } }) != null);
    t.ui.mark(s);
    // An effect goes and takes two links with it, a track takes four.
    try s.removeModule(fx.id);
    t.ui.mark(s);
    try equal(all.len - 2, s.remote.links.items.len);
    try s.removeStrip(1);
    t.ui.mark(s);
    try equal(all.len - 6, s.remote.links.items.len);
    t.ui.command(s, .undo);
    try equal(all.len - 2, s.remote.links.items.len);
    t.ui.command(s, .undo);
    try equal(all.len, s.remote.links.items.len);
    d.tick();
    const off = fx.off.load(.monotonic);
    s.remote.find(.{ .power = fx.id }).?.way = .toggle;
    d.say(Desk.knobs, &.{ 0x90, 3, 100 });
    try expect(fx.off.load(.monotonic) != off);
    // A track that has moved keeps its clips on the same keys.
    try s.newClip(.{ .strip = 1, .scene = 7 });
    try equal(0, try Session.Groups.move(s, 1, .{ .before = 0 }));
    d.say(Desk.knobs, &.{ 0xb9, 4, 127 });
    try equal(7, s.strips.items[0].launched.?);
}
test "the list of links has their ends, their ways and their places" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const grain = for (s.patch.modules.items) |m| {
        if (m.kind == .grain) break m;
    } else unreachable;
    const knob = Target{ .setting = .{ .id = grain.id, .index = 1 } };
    try expect(Remote.sortOf(s, knob) == .knob);
    _ = try d.link(knob, .{ 0xb0, 30 }, null);
    _ = try d.link(.play, .{ 0x90, 30 }, null);
    t.ui.mark(s);
    // The list is there even if the browser is not.
    t.ui.side = false;
    t.ui.command(s, .map);
    try t.gone(.search);
    try t.gone(.{ .way = knob });
    try t.click(.{ .link = knob });
    try equal(knob, t.ui.map.chosen.?);
    const low = Ui.Action{ .bound = .{ .to = knob, .high = false } };
    const high = Ui.Action{ .bound = .{ .to = knob, .high = true } };
    const a = try t.spot(low);
    t.drag(a, .{ a[0], a[1] - 90 });
    const b = try t.spot(high);
    t.drag(b, .{ b[0], b[1] + 180 });
    const l = s.remote.find(knob).?;
    try std.testing.expectApproxEqAbs(0.5, l.low, 0.001);
    try equal(0, l.high);
    // From one end to the other, which is lower.
    t.ui.command(s, .map);
    d.tick();
    d.say(Desk.knobs, &.{ 0xb0, 30, 127 });
    try equal(Module.describe(.grain).params[1].min, grain.get(1));
    t.ui.command(s, .map);
    try t.click(.{ .link = knob });
    try t.press(low, 2);
    try t.press(high, 2);
    try expect(l.low == 0 and l.high == 1);
    for ([_]Remote.Way{ .toggle, .relative, .absolute }) |way| {
        try t.click(.{ .way = knob });
        try equal(way, s.remote.find(knob).?.way);
    }
    // Twice goes to where it is.
    s.show(.{ .strip = try s.addTrack(.audio), .scene = 0 });
    try t.press(.{ .link = knob }, 2);
    try expect(s.open.strip == 0 and t.ui.tab == .devices and t.ui.focus.device == grain.id);
    // Delete is about the link here, and never about the device.
    try expect(t.ui.key(s, 0x7f, .{}));
    try expect(s.remote.find(knob) == null and s.patch.find(grain.id) != null);
    try expect(t.ui.key(s, 0x7f, .{}));
    try expect(t.ui.status.len > 0 and s.patch.find(grain.id) != null);
    t.ui.command(s, .undo);
    try expect(s.remote.find(knob) != null);
    try t.click(.{ .unlink = .play });
    try equal(null, s.remote.find(.play));
    // Commands without a place on the screen are in the list.
    try t.click(.{ .link = .right });
    d.tick();
    d.say(Desk.keys, &.{ 0x90, 50, 100, 0x80, 50, 0 });
    try equal(50, s.remote.find(.right).?.from.number);
    // Many of them can be scrolled, and the chosen one is in sight.
    for (0..Session.scenes) |i| _ = try d.link(.{ .scene = @intCast(i) }, .{ 0x91, @intCast(i) }, null);
    t.ui.draw(s);
    t.ui.wheel(s, 20, 300, 0, 9000);
    t.ui.draw(s);
    try expect(t.ui.map.under > 0);
    try t.gone(.{ .link = knob });
    Map.choose(t.ui, knob);
    t.ui.draw(s);
    _ = try t.spot(.{ .link = knob });
    // Searching leaves the map.
    t.ui.command(s, .search);
    try expect(!t.ui.map.on and t.ui.typing == .search);
}
test "whatever is blue can be chosen, and nothing else happens to it" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    _ = try s.load(0, .{ .kind = .compressor }, null);
    _ = try s.addTrack(.audio);
    _ = try s.addTrack(.back);
    // A sound with two takes, for what is there to do with them.
    const sung = Session.Spot{ .strip = 1, .scene = 1 };
    const Sound = @import("../../rack/tape.zig").Sound;
    for (0..2) |k| {
        const frames = try alloc.alloc(@Vector(2, f32), 96000);
        @memset(frames, @splat(0.1));
        const sound = try Sound.init(alloc, "Sung", 48000, frames);
        if (k == 0) try s.addSound(sung, sound) else _ = try s.at(sung).?.body.sound.comp.add(.{ .sound = sound });
    }
    // The same clips lie on the timeline, and the grid has taken a track from it.
    const notes = try Timeline.add(s, 0, 0, s.at(.{ .strip = 0, .scene = 0 }).?, null);
    const takes = try Timeline.add(s, 1, 0, s.at(sung).?, null);
    const row = try s.time.set.add(0, .from("Intro"));
    const section = s.time.set.all()[row].id;
    s.launch(.{ .strip = 0, .scene = 0 });
    try expect(s.astray(0));
    s.show(.{ .strip = 0, .scene = 0 });
    t.ui.mark(s);
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    t.ui.command(s, .map);
    var kinds = std.EnumSet(std.meta.Tag(Target)).empty;
    var deeds = std.EnumSet(Timeline.Deed).empty;
    for (std.enums.values(Ui.View)) |view| for (std.enums.values(Ui.Tab)) |tab| for (0..@as(usize, if (tab == .clip) 4 else 3)) |k| {
        t.ui.visit(s, view);
        if (view == .controls) t.ui.controls_page.page = if (tab == .midi) .steps else .custom;
        t.ui.tab = tab;
        if (k == 3) {
            t.ui.songLanes(s);
            Ui.Automation.change(t.ui, s, .range);
        } else if (view != .timeline) s.show(if (k == 0) .{ .strip = 0, .scene = 0 } else .{ .strip = 1, .scene = k - 1 }) else if (k == 1) Timeline.choose(s, 1) else try Timeline.show(s, if (k == 0) notes else takes);
        t.ui.draw(s);
        const n = t.ui.count;
        const hits = try alloc.dupe(@TypeOf(t.ui.hits[0]), t.ui.hits[0..n]);
        defer alloc.free(hits);
        for (hits) |*h| {
            const to = Map.targetOf(s, h.action) orelse continue;
            const x = h.at.x + @divTrunc(h.at.w, 2);
            const y = h.at.y + @divTrunc(h.at.h, 2);
            // Something else may lie on top of it, and be blue as well.
            const top = Map.targetOf(s, t.ui.over(x, y).?.action) orelse continue;
            t.ui.down(s, x, y, 1);
            t.ui.up(s, x, y);
            try equal(top, t.ui.map.chosen.?);
            kinds.insert(to);
            if (to == .time) deeds.insert(to.time);
        }
        if (k == 3) t.ui.songLanes(s);
    };
    try equal(deeds.count(), std.enums.values(Timeline.Deed).len);
    // Stage covers the whole window, independently of the view and tab.
    t.ui.command(s, .set_list);
    for (std.enums.values(Remote.Show)) |op| {
        try t.click(.{ .set_list = .{ .control = op } });
        try equal(Target{ .show = op }, t.ui.map.chosen.?);
        kinds.insert(t.ui.map.chosen.?);
    }
    for ([_]Ui.Show.Action{ .{ .select = section }, .{ .launch = section } }) |action| {
        try t.click(.{ .set_list = action });
        try equal(Target{ .section = section }, t.ui.map.chosen.?);
        kinds.insert(t.ui.map.chosen.?);
    }
    try t.click(.{ .set_list = .close });
    // All but those that are only in the list.
    for (std.enums.values(std.meta.Tag(Target))) |to| switch (to) {
        .left, .right, .up, .down, .launch => {},
        else => if (!kinds.contains(to)) {
            std.debug.print("Missing mapped control {s}\n", .{@tagName(to)});
            return error.MissingMappedControl;
        },
    };
    t.ui.visit(s, .grid);
    s.show(.{ .strip = 0, .scene = 0 });
    t.ui.tab = .clip;
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try same(before, after);
}
test "lamps show what their targets do" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const lights = &d.m.lights;
    const m = s.strips.items[0].channel;
    _ = try d.link(.{ .setting = .{ .id = m.id, .index = 1 } }, .{ 0xb3, 40 }, null);
    _ = try d.link(.play, .{ 0x93, 41 }, null);
    // Not before somebody wants them.
    d.tick();
    try equal(null, lights.pop());
    d.m.flip(.out, 2, .remote);
    d.tick();
    for ([_][3]u8{ .{ 0xb3, 40, 64 }, .{ 0x93, 41, 0 } }) |want| {
        const l = lights.pop().?;
        try equal(2, l.port);
        try equal(want, l.message);
    }
    d.tick();
    try equal(null, lights.pop());
    m.set(1, -100);
    s.toggle();
    d.tick();
    try equal([3]u8{ 0xb3, 40, 0 }, lights.pop().?.message);
    try equal([3]u8{ 0x93, 41, 127 }, lights.pop().?.message);
    // Nothing pulls at a knob that is being turned, and once it rests it is
    // where it should be.
    d.say(Desk.knobs, &.{ 0xb3, 40, 100 });
    try equal(null, lights.pop());
    m.set(1, 0);
    d.tick();
    try equal(null, lights.pop());
    s.remote.links.items[0].turned -= @intFromFloat(Midi.second());
    d.tick();
    try equal([3]u8{ 0xb3, 40, 64 }, lights.pop().?.message);
    // It was away, so all is said again.
    d.plug(false);
    d.tick();
    d.plug(true);
    d.tick();
    try expect(lights.pop() != null and lights.pop() != null and lights.pop() == null);
    // A clip that waits blinks, and one that is there but does not play is dim.
    s.engine.playing.store(false, .monotonic);
    _ = try d.link(.{ .clip = .{ .id = s.strips.items[0].module.id, .scene = 0 } }, .{ 0x93, 42 }, null);
    while (lights.pop()) |_| {}
    try equal(127, s.remote.links.items[2].lit.?);
    s.stop(0);
    t.ui.beats = 0.25;
    d.tick();
    try equal(1, s.remote.links.items[2].lit.?);
}
test "what a device has turned can be taken back once it rests" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    _ = try d.link(.tempo, .{ 0xb0, 9 }, null);
    t.ui.mark(s);
    const before = s.engine.tempo.load(.monotonic);
    const states = s.history.states.items.len;
    for (0..40) |v| d.say(Desk.knobs, &.{ 0xb0, 9, @intCast(v) });
    try equal(states, s.history.states.items.len);
    t.ui.map.moved.? -= @intFromFloat(Midi.second());
    d.tick();
    try equal(states + 1, s.history.states.items.len);
    try equal(null, t.ui.map.moved);
    t.ui.command(s, .undo);
    try equal(before, s.engine.tempo.load(.monotonic));
}
test "while another clock leads, the tempo is not turned here" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const e = &s.engine;
    try t.click(.follow);
    try expect(e.follow.load(.monotonic) and t.ui.status.len > 0);
    const before = e.tempo.load(.monotonic);
    const at = try t.spot(.tempo);
    t.drag(at, .{ at[0], at[1] - 80 });
    try expect(e.tempo.load(.monotonic) == before and t.ui.status.len > 0);
    try t.click(.tap);
    try t.click(.tap);
    try equal(0, s.taps.count);
    // Its own tempo counts for new clips.
    e.measured.store(@bitCast(@as(f32, 99.5)), .monotonic);
    try equal(99.5, e.speed());
    t.ui.draw(s);
    // When the one that leads stops, nothing is recorded any more.
    try s.record();
    try expect(s.recording());
    e.playing.store(false, .monotonic);
    d.tick();
    try expect(!s.recording());
    t.ui.command(s, .follow);
    try expect(!e.follow.load(.monotonic));
}

test "recall MIDI from a mapped pedal keeps the take in a new slot and preserves the mapping" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const initial = s.open;
    var audio: [256]@import("../../rack/signal.zig").Pair = undefined;
    d.say(Desk.keys, &.{ 0x90, 64, 90 });
    s.engine.render(&audio);
    d.say(Desk.keys, &.{ 0x80, 64, 0 });
    s.engine.render(&audio);
    try d.press(.recall);
    try expect(t.ui.recall != null);
    try d.press(.recall);
    try expect(t.ui.recall == null);
    try expect(s.open.scene != initial.scene);
    try equal(64, s.slot().?.clip.played[0].pitch);
    const data = try Project.write(alloc, s);
    defer alloc.free(data);
    const other = try Project.read(alloc, 48000, data);
    defer other.destroy();
    try expect(other.remote.find(.recall) != null);
}
test "a knob follows how hard one key is held, and goes back when it is let go" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    // The volume of a track.
    const osc = s.strips.items[0].channel;
    const to = Target{ .setting = .{ .id = osc.id, .index = 0 } };
    const p = osc.about.params[0];
    const l = try d.link(to, .{ 0x90, 60 }, .press);
    d.say(Desk.knobs, &.{ 0x90, 60, 100 });
    try equal(p.min, osc.get(0));
    d.say(Desk.knobs, &.{ 0xa0, 61, 127 });
    try equal(p.min, osc.get(0));
    d.say(Desk.knobs, &.{ 0xa0, 60, 127 });
    try equal(p.max, osc.get(0));
    d.say(Desk.knobs, &.{ 0x80, 60, 0 });
    try equal(p.min, osc.get(0));
    // Within its own limits, and it comes back from a file.
    l.low = 0.5;
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(.press, again.remote.find(to).?.way);
    d.say(Desk.knobs, &.{ 0x90, 60, 100 });
    try expect(osc.get(0) > p.min);
    // Any other way does not care.
    l.way = .toggle;
    const was = osc.get(0);
    d.say(Desk.knobs, &.{ 0xa0, 60, 90 });
    try equal(was, osc.get(0));
}

test "MAP isolates identical CCs by physical input across label swaps, disabled MAP and project reload" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const m = t.s.strip().channel;
    const level = Target{ .setting = .{ .id = m.id, .index = 0 } };
    const pan = Target{ .setting = .{ .id = m.id, .index = 1 } };
    Map.flip(t.ui);
    Map.choose(t.ui, level);
    d.tick();
    d.say(Desk.keys, &.{ 0xb0, 13, 60 });
    Map.choose(t.ui, pan);
    d.say(Desk.knobs, &.{ 0xb0, 13, 60 });
    Map.flip(t.ui);
    d.tick();
    const keys = &t.s.remote.find(level).?.from;
    const knobs = &t.s.remote.find(pan).?.from;
    try equal(1, keys.input.?);
    try equal(2, knobs.input.?);
    try expect(keys.manual and knobs.manual);
    try expect(!keys.same(knobs));
    const encoded = try Project.write(alloc, t.s);
    defer alloc.free(encoded);
    const copy = try Project.read(alloc, 48000, encoded);
    defer copy.destroy();
    try expect(copy.remote.links.items[0].from.same(keys));
    try expect(copy.remote.links.items[1].from.same(knobs));
    d.say(Desk.keys, &.{ 0xb0, 13, 0 });
    d.say(Desk.knobs, &.{ 0xb0, 13, 127 });
    try equal(0, m.get(0));
    try equal(100, m.get(1));
    // An identical pair can return in the opposite order after restarting.
    const in = d.m.slots.getPtr(.in);
    std.mem.swap(@TypeOf(in.items[1].name), &in.items[1].name, &in.items[2].name);
    d.m.tell();
    d.tick();
    d.say(Desk.keys, &.{ 0xb0, 13, 127 });
    d.say(Desk.knobs, &.{ 0xb0, 13, 0 });
    try equal(125, m.get(0));
    try equal(-100, m.get(1));
    d.m.flip(.in, Desk.keys, .remote);
    d.tick();
    d.say(Desk.knobs, &.{ 0xb0, 13, 32 });
    try equal(125, m.get(0));
    try expect(m.get(1) > -100);
    // Feedback follows the matched live input's output, not its old label.
    d.m.flip(.out, Desk.keys, .remote);
    d.m.flip(.out, Desk.knobs, .remote);
    d.tick();
    const led = d.m.lights.pop().?;
    try equal(Desk.keys, led.port);
    try equal(20, led.expected);
    try equal(13, led.message[1]);
    try equal(null, d.m.lights.pop());
}

test "MAP ignores stale calls, wrong identities and disconnected names" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const m = t.s.strip().channel;
    const target = Target{ .setting = .{ .id = m.id, .index = 0 } };
    const old = try d.link(target, .{ 0xb0, 13 }, null);
    const start = m.get(0);
    d.m.parse(Desk.knobs, Midi.now(), &.{ 0xb0, 13, 0 });
    d.m.settle(.in, &.{ .{ .name = .from("Keys"), .unique = 1, .endpoint = 10 }, .{ .name = .from("Knobs"), .unique = 7, .endpoint = 17 } });
    d.m.tell();
    d.tick();
    try equal(start, m.get(0));
    // Legacy names and controllers without persistent IDs match exactly.
    d.say(Desk.knobs, &.{ 0xb0, 13, 0 });
    try equal(0, m.get(0));
    old.from.input = 0;
    d.say(Desk.knobs, &.{ 0xb0, 13, 127 });
    try equal(125, m.get(0));
    old.from.input = 2;
    d.tick();
    d.say(Desk.knobs, &.{ 0xb0, 13, 0 });
    try equal(125, m.get(0));
    old.from.input = null;
    d.plug(false);
    d.tick();
    d.say(Desk.keys, &.{ 0xb0, 13, 0 });
    try equal(125, m.get(0));
    try equal(null, d.m.inputFor(&old.from));
    try expect(d.m.accepts(&.{}, Desk.keys));
    try expect(!d.m.accepts(&.{ .input = 0 }, Desk.keys));
}

test "MAP isolates learning gestures and partial messages across ports and channels" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    Map.flip(t.ui);
    Map.choose(t.ui, .tempo);
    d.tick();
    const when = Midi.now();
    d.m.parse(Desk.knobs, when, &.{ 0xb0, 13, 64 });
    d.m.parse(Desk.keys, when, &.{ 0xb0, 13, 0 });
    d.m.parse(Desk.knobs, when, &.{ 0xb1, 13, 0, 0xb0, 45, 50 });
    d.tick();
    const link = t.s.remote.find(.tempo).?;
    try equal(.fine, link.from.kind);
    try equal(2, link.from.input.?);
    d.say(Desk.keys, &.{ 0x90, 60, 96 });
    d.say(Desk.knobs, &.{ 0xd0, 55 });
    try equal(.pressure, link.from.kind);
    try equal(2, link.from.input.?);
    d.say(Desk.keys, &.{ 0xb0, 99, 2, 0xb0, 98, 2, 0xb0, 6, 64 });
    try equal(.nrpn, link.from.kind);
    try equal(1, link.from.input.?);
    d.say(Desk.knobs, &.{ 0xb0, 6, 77 });
    try equal(.control, link.from.kind);
    try equal(2, link.from.input.?);
    // A switch between templates must also discard partial controller input.
    d.say(Desk.knobs, &.{ 0xb0, 99, 1, 0xb0, 98, 2 });
    Map.resetInput(t.ui, t.s, d.m, Desk.knobs);
    d.say(Desk.knobs, &.{ 0xb0, 6, 50 });
    try equal(.control, link.from.kind);
    try equal(6, link.from.number);
}

test "MAP saves both XL template identities and never borrows a non-XL port" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    var source = Remote.Source{ .device = .from("Knobs"), .input = 2, .manual = true, .number = 13, .xl_template = 0 };
    _ = try t.s.remote.join(alloc, source, .play, .onoff);
    source.xl_template = 8;
    _ = try t.s.remote.join(alloc, source, .record, .onoff);
    try expect(!source.same(&t.s.remote.find(.play).?.from));
    const encoded = try Project.write(alloc, t.s);
    defer alloc.free(encoded);
    const copy = try Project.read(alloc, 48000, encoded);
    defer copy.destroy();
    try equal(0, copy.remote.find(.play).?.from.xl_template.?);
    try equal(8, copy.remote.find(.record).?.from.xl_template.?);
    d.m.flip(.out, Desk.knobs, .remote);
    d.tick();
    try expect(d.m.lights.empty());
    const before = t.s.engine.playing.load(.monotonic);
    d.say(Desk.knobs, &.{ 0xb0, 13, 127 });
    try equal(before, t.s.engine.playing.load(.monotonic));
    try expect(!t.s.recording());
    try expect(t.s.engine.inbox.pop() != null);
}

test "minilogue xd MAP learns actual 10-bit knobs, retains 7-bit links and saves the resolution" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const slot = &d.m.slots.getPtr(.in).items[Desk.knobs];
    slot.name = .from(@import("../minilogue.zig").input);
    d.m.tell();
    const panel = try t.s.load(0, .{ .kind = .courier }, null);
    const cutoff = Target{ .setting = .{ .id = panel.id, .index = 0 } };
    const coarse = Target{ .setting = .{ .id = panel.id, .index = 1 } };
    const original = Remote.Source{ .device = slot.name, .input = slot.unique, .manual = true, .channel = 1, .number = 43 };
    _ = try t.s.remote.join(alloc, original, coarse, .knob);
    Map.flip(t.ui);
    Map.choose(t.ui, cutoff);
    d.tick();
    d.say(Desk.knobs, &.{ 0xb1, 63, 6 });
    try expect(t.s.remote.find(cutoff) == null);
    // Several low-bit changes with an identical high byte are absolute.
    d.say(Desk.knobs, &.{ 0xb1, 43, 61, 0xb1, 63, 1, 0xb1, 43, 61, 0xb1, 63, 2, 0xb1, 43, 61 });
    const link = t.s.remote.find(cutoff).?;
    try equal(.control, link.from.kind);
    try equal(43, link.from.number);
    try equal(1, link.from.channel);
    try equal(1023, link.from.top);
    try equal(.absolute, link.way);
    try expect(!link.from.same(&original));
    d.say(Desk.knobs, &.{ 0xb1, 63, 7 });
    try equal(43, link.from.number);
    Map.flip(t.ui);
    d.tick();
    // Captured on the xd. A small move changes only the low bits.
    d.say(Desk.knobs, &.{ 0xb1, 63, 6, 0xb1, 43, 59 });
    try equal(Module.Courier.xdCCValue(59 * 8 + 6), panel.get(0));
    try equal(59 * 129, panel.get(1));
    d.say(Desk.knobs, &.{ 0xb1, 63, 4, 0xb1, 43, 59 });
    try equal(Module.Courier.xdCCValue(59 * 8 + 4), panel.get(0));
    try equal(59 * 129, panel.get(1));
    const encoded = try Project.write(alloc, t.s);
    defer alloc.free(encoded);
    const copy = try Project.read(alloc, 48000, encoded);
    defer copy.destroy();
    try expect(!copy.remote.links.items[0].from.xd());
    try expect(copy.remote.links.items[1].from.same(&link.from));
    try equal(1023, copy.remote.links.items[1].from.top);
}

test "minilogue xd CC 63 belongs to one adjacent knob on its own port and channel" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const slots = d.m.slots.getPtr(.in);
    const slot = &slots.items[Desk.knobs];
    slot.name = .from("KORG minilogue xd KBD/KNOB");
    slots.items[Desk.keys].name = .from("minilogue xd MIDI IN");
    d.m.tell();
    const m = try t.s.load(0, .{ .kind = .courier }, null);
    const numbers = [_]u8{ 43, 44, 54, 104, 43 };
    for (numbers, 0..) |n, k| {
        const source = Remote.Source{ .device = slot.name, .input = slot.unique, .channel = if (k == 4) 0 else 1, .number = n, .top = 1023 };
        _ = try t.s.remote.join(alloc, source, .{ .setting = .{ .id = m.id, .index = @intCast(k) } }, .knob);
    }
    const target = Target{ .setting = .{ .id = m.id, .index = 5 } };
    Map.flip(t.ui);
    Map.choose(t.ui, target);
    d.tick();
    d.say(Desk.keys, &.{ 0xb1, 63, 3 });
    const ordinary = t.s.remote.find(target).?;
    try equal(63, ordinary.from.number);
    try expect(!ordinary.from.xd());
    Map.flip(t.ui);
    d.tick();
    const val = Module.Courier.xdCCValue;
    const when = Midi.now();
    d.m.parse(Desk.knobs, when, &.{ 0xb1, 63, 6 });
    d.m.parse(Desk.keys, when, &.{ 0xb1, 63, 1 });
    d.m.parse(Desk.knobs, when, &.{ 0xb0, 43, 38, 0xb1, 43, 38, 0xb1, 44, 38 });
    d.tick();
    try equal(val(38 * 8), m.get(4));
    try equal(val(38 * 8 + 6), m.get(0));
    try equal(val(38 * 8), m.get(1));
    try equal(129, m.get(5));
    d.say(Desk.knobs, &.{ 0xb1, 63, 7, 0xb1, 54, 127, 0xb1, 63, 5, 0xb1, 104, 0 });
    try equal(16383, m.get(2));
    try equal(val(5), m.get(3));
    d.say(Desk.knobs, &.{ 0xb1, 63, 123, 0xb1, 54, 5 });
    try equal(val(40), m.get(2));
    // CC 19 is unmapped. It must break the pair even at the same timestamp.
    d.say(Desk.knobs, &.{ 0xb1, 63, 7, 0xb1, 19, 41, 0xb1, 54, 9 });
    try equal(val(72), m.get(2));
    d.m.parse(Desk.knobs, when, &.{ 0xb1, 63, 4 });
    d.m.parse(Desk.knobs, when + @as(u64, @intFromFloat(Midi.second() * 0.02)), &.{ 0xb1, 54, 6 });
    d.tick();
    try equal(val(48), m.get(2));
    d.m.parse(Desk.knobs, when, &.{ 0xb1, 63, 7 });
    d.tick();
    Map.resetInput(t.ui, t.s, d.m, Desk.knobs);
    d.m.parse(Desk.knobs, when, &.{ 0xb1, 104, 2 });
    d.tick();
    try equal(val(16), m.get(3));
}
