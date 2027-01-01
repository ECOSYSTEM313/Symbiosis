//! Replays from the SH-4d main port with a second, independent CTRL port.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Sh = @import("../sh4d.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const Recorder = @import("../recorder.zig");
const Interface = @import("../interface.zig");
const Test = @import("tests.zig").Test;
const Bench = @import("surfaces_tests.zig").Bench;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

fn push(t: Test, act: @import("sh4d.zig").Press) !void {
    try t.click(.{ .preferences = .{ .sh4d = act } });
}
fn setup(t: Test) !void {
    t.ui.screen.resize(1000, 640);
    try t.click(.{ .preferences = .open });
    try t.click(.{ .preferences = .{ .page = .sh4d } });
}
fn checkRack(s: *Session, start: usize) !void {
    try equal(112, s.remote.links.items.len);
    for (Sh.defaults, 0..) |ch, i| {
        const tr = &s.strips.items[start + i];
        try equal(.midi, tr.sort());
        try equal(.one, tr.source.from);
        try equal(i + 1, tr.source.channel);
        try same("SH-4d", tr.source.device.text());
        try same(Sh.tracks[i], tr.name.text());
        const p = Sh.instrument(s, ch).?;
        try equal(start + i, s.stripOf(p.id).?);
        try equal(1, p.get(7));
        try equal(0, p.get(1));
        var buf: [Session.longest]u32 = undefined;
        const devices = s.devices(start + i, &buf);
        if (i == 4) {
            try equal(.drums, tr.role);
            try equal(0, devices.len);
            continue;
        }
        try equal(4, devices.len);
        var used = std.StaticBitSet(128).empty;
        for (devices, Sh.banks) |id, bank| {
            const c = s.patch.find(id).?.state.courier;
            try expect(!c.armed());
            try equal(ch, c.config.channel);
            try same("SH-4d", c.config.name.text());
            for (bank, 0..) |num, k| {
                try expect(!used.isSet(num));
                used.set(num);
                const slot = &c.config.slots[k];
                try equal(num, slot.number);
                try equal(.cc, slot.mode);
                try expect(slot.name.len > 0);
                const f = s.remote.find(.{ .setting = .{ .id = id, .index = @intCast(k) } }).?.from;
                try equal(num, f.number);
                try equal(ch, f.channel);
                try equal(11, f.input.?);
                try expect(!f.manual);
            }
        }
        try equal(28, used.count());
    }
}

test "SH-4d maps four synth parts and rhythm once, isolates identical CCs, saves and reopens disarmed" {
    const b = try Bench.init(&.{ "SH-4d CTRL", "SH-4d", "Other" });
    defer b.deinit();
    const s = b.t.s;
    const ui = b.t.ui;
    try setup(b.t);
    const first = s.strips.items.len;
    const serial = s.engine.serial;
    try push(b.t, .map);
    try equal(first + 5, s.strips.items.len);
    try equal(serial + 1, s.engine.serial);
    try checkRack(s, first);
    try push(b.t, .map);
    try equal(first + 5, s.strips.items.len);
    try expect(b.m.takes(2) and !b.m.takes(1));
    b.settle();
    const a = s.patch.find(s.remote.links.items[0].to.setting.id).?;
    const c = s.patch.find(s.remote.links.items[28].to.setting.id).?;
    const old = a.get(0);
    b.say(1, &.{ 0xb0, 74, 127 });
    b.say(3, &.{ 0xb0, 74, 127 });
    try equal(old, a.get(0));
    b.say(2, &.{ 0xb0, 74, 0, 0xb0, 74, 127, 0xb0, 71, 5 });
    try expect(a.get(0) > old);
    try expect(a.get(1) < old);
    try equal(old, c.get(0));
    b.say(2, &.{ 0xb1, 74, 0 });
    try equal(0, c.get(0));
    try expect(a.get(0) > old);
    try expect(b.lamps[2][0xb0][74] == null);
    try push(b.t, .{ .open = 0 });
    try equal(null, ui.preferences.current);
    try equal(first, s.open.strip);
    try equal(.controls, ui.view);
    try equal(.widget, ui.controls_page.page);
    // The hardware route starts muted. Once unmuted, the same keys on
    // channels 1 and 5 reach their own parts regardless of track focus.
    b.t.render(2);
    try equal(null, s.engine.outbox.pop());
    for ([_]u4{ 0, 4 }) |ch| Sh.instrument(s, ch).?.set(7, 0);
    b.t.render(1);
    for ([_]u4{ 0, 4 }) |ch| {
        for ([_]bool{ true, false }) |on| {
            try expect(s.engine.inbox.push(.{ .time = 0, .port = 2, .channel = ch, .on = on, .pitch = 38, .velocity = 100 }));
            b.t.render(1);
            const m = s.engine.outbox.pop() orelse return error.MissingNote;
            try equal(2, m.to);
            try equal(@as(u8, if (on) 0x90 else 0x80) | ch, m.message[0]);
            try equal(38, m.message[1]);
            try equal(null, s.engine.outbox.pop());
        }
        Sh.instrument(s, ch).?.set(7, 1);
    }
    const data = try Project.write(alloc, s);
    defer alloc.free(data);
    const copy = try Project.read(alloc, 44100, data);
    defer copy.destroy();
    try checkRack(copy, first);
}

test "SH-4d port ambiguity, busy transport and channel collision do not partially install a rack" {
    const b = try Bench.init(&.{ "SH-4d CTRL", "SH-4d", "SH-4d" });
    defer b.deinit();
    const s = b.t.s;
    const before = s.engine.serial;
    try setup(b.t);
    try push(b.t, .map);
    try equal(null, Sh.port(b.m, .out));
    b.plug(&.{ "SH-4d CTRL", "SH-4d" });
    b.tick();
    try push(b.t, .{ .channel = .{ .part = 0, .up = true } });
    try push(b.t, .map);
    try expect(std.mem.find(u8, b.t.ui.status, "different MIDI channel") != null);
    try push(b.t, .{ .channel = .{ .part = 0, .up = false } });
    s.engine.playing.store(true, .release);
    try push(b.t, .map);
    s.engine.playing.store(false, .release);
    try equal(before, s.engine.serial);
    try equal(0, s.remote.links.items.len);
    b.plug(&.{"SH-4d CTRL"});
    try push(b.t, .map);
    try equal(before, s.engine.serial);
}

test "SH-4d Tone bank picker builds an oscillator page for Part 2 and Rhythm opens note mode" {
    const b = try Bench.init(&.{ "SH-4d CTRL", "SH-4d" });
    defer b.deinit();
    const s = b.t.s;
    try setup(b.t);
    try push(b.t, .{ .learn = 1 });
    const x = &b.t.ui.discovery;
    try equal(.factory, x.opt.mode);
    try equal(1, x.opt.channel.?);
    try b.t.click(.{ .discover = .{ .page = -1 } });
    try equal(4, x.opt.page);
    try b.t.click(.{ .discover = .apply });
    const c = s.patch.find(x.created.?).?.state.courier;
    try equal(85, c.config.slots[0].number);
    try equal(88, c.config.slots[3].number);
    try equal(1, c.config.channel);
    try same("SH-4d", c.config.name.text());
    try expect(!c.armed());
    try b.t.click(.{ .preferences = .{ .page = .sh4d } });
    try push(b.t, .{ .learn = 4 });
    try equal(.notes, x.opt.mode);
    try equal(4, x.opt.channel.?);
    try equal(0, x.opt.profile.?.bankCount());
}

test "SH-4d input and output choose independently and only add tracks for a matched input" {
    const Audio = @import("../audio.zig");
    const Input = @import("../input.zig");
    const f = Interface.Fake;
    const t = try Test.init();
    defer t.deinit();
    const au = try Audio.create(alloc, 44100);
    defer au.destroy(alloc);
    const mic = try Input.create(alloc, 44100);
    defer mic.destroy(alloc);
    f.reset();
    defer f.reset();
    f.there[2] = f.device(3, "SH-4d", 12, 2);
    f.there[2].rate = 44100;
    var x = Interface{ .audio = au, .input = mic, .system = f.system };
    defer x.close();
    t.ui.interface = &x;
    t.ui.input = mic;
    defer {
        t.ui.interface = null;
        t.ui.input = null;
    }
    _ = x.look();
    const original = t.s.strips.items.len;
    try setup(t);
    try push(t, .{ .choose = .in });
    try equal(3, x.listener().?.id);
    try equal(1, x.now.?.id);
    try push(t, .{ .audio = 62 });
    try equal(original, t.s.strips.items.len);
    mic.found = .{ .device = 3, .rate = 44100, .count = 12, .same = false, .converters = 0 };
    t.s.inputs = mic.channels();
    try push(t, .{ .audio = 32 });
    try push(t, .{ .audio = 62 });
    try push(t, .{ .audio = 62 });
    try equal(original + 5, t.s.strips.items.len);
    try equal(null, Sh.audioTrack(t.s, 0));
    try push(t, .{ .audio = 1 });
    try equal(original + 6, t.s.strips.items.len);
    x.wish.main = 4;
    try push(t, .{ .choose = .out });
    try equal(3, x.now.?.id);
    try equal(0, x.wish.main);
    try equal(3, x.listener().?.id);
    try t.click(.{ .help_card = .sh4d });
    try expect(t.ui.wants.? == .menu);
    t.ui.wants = null;
    f.count = 2;
    _ = x.look();
    try expect(x.listener() == null);
    try push(t, .{ .audio = 1 });
    try expect(std.mem.find(u8, t.ui.status, "USE INPUT") != null);
}

test "SH-4d USB stereo routing at 44.1 kHz preserves all twelve channel positions with no automatic monitoring" {
    const s = try Session.create(alloc, 44100);
    defer s.destroy();
    const Pair = @import("../../rack/signal.zig").Pair;
    const initial = s.strips.items.len;
    s.inputs = 2;
    try std.testing.expectError(error.NotEnoughInputs, Sh.audio(s, 62));
    try equal(initial, s.strips.items.len);
    s.inputs = 12;
    try s.history.mark(s);
    const serial = s.engine.serial;
    const first = try Sh.audio(s, 63);
    try equal(serial + 1, s.engine.serial);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(initial, s.strips.items.len);
    try expect(try s.history.redo(s));
    var audio: [256 * 12]f32 = undefined;
    for (&audio, 0..) |*sample, i| sample.* = @as(f32, @floatFromInt(i % 12 + 1)) * 0.025;
    var out: [256]Pair = undefined;
    s.out.set(0, 100);
    for (0..4) |_| s.engine.renderDuplex(&out, &audio, 12);
    try equal(@as(Pair, @splat(0)), out[255]);
    for (0..6) |k| {
        const track = &s.strips.items[first + k];
        try expect(!track.armed);
        try equal(@backingInt(Module.Tape.Monitor.off), track.module.get(0));
        try equal([2]u8{ @intCast(2 * k), @intCast(2 * k + 1) }, Module.wayOf(Recorder.source(s, first + k).input));
        track.module.set(0, @backingInt(Module.Tape.Monitor.on));
        for (0..16) |_| s.engine.renderDuplex(&out, &audio, 12);
        inline for (0..2) |j| try std.testing.expectApproxEqAbs(audio[k * 2 + j], out[255][j], 0.001);
        track.module.set(0, @backingInt(Module.Tape.Monitor.off));
    }
}

fn tap(t: Test, action: @import("widget.zig").Press) !void {
    try t.click(.{ .board = .{ .widget = action } });
}

test "SH-4d widget sequences independent melodic parts, exact drum notes and return FX" {
    const b = try Bench.init(&.{ "SH-4d CTRL", "SH-4d" });
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    const ui = t.ui;
    const first = s.strips.items.len;
    try setup(t);
    try push(t, .map);
    try push(t, .{ .open = 0 });
    try equal(.controls, ui.view);
    try equal(.widget, ui.controls_page.page);
    for (0..4) |i| {
        try tap(t, .{ .part = @intCast(i + 1) });
        try equal(first + i, s.open.strip);
        try tap(t, .{ .pad = @intCast(60 + i) });
        try tap(t, .{ .step = @intCast(i) });
        try equal(1, s.slot().?.clip.count);
        try equal(60 + i, s.slot().?.clip.notes()[0].pitch);
    }
    try tap(t, .{ .part = 5 });
    try equal(first + 4, s.open.strip);
    try expect(s.drummed(s.open.strip));
    try equal(3, s.lane());
    try tap(t, .{ .pad = 38 });
    try tap(t, .{ .step = 0 });
    try equal(0b0111, s.slot().?.clip.silent);
    try tap(t, .{ .pad = 46 });
    try tap(t, .{ .velocity = 5 });
    try tap(t, .{ .step = 3 });
    try equal(105, s.slot().?.clip.notes()[1].velocity);
    try equal(46, s.slot().?.clip.notes()[1].pitch);
    try tap(t, .{ .page = 1 });
    try tap(t, .{ .octave = 1 });
    try tap(t, .{ .pad = 61 });
    try tap(t, .{ .step = 15 });
    try equal(61, s.slot().?.clip.notes()[2].pitch);
    try equal(3, s.slot().?.clip.notes()[2].lane);
    try tap(t, .{ .page = -1 });
    try tap(t, .{ .octave = -1 });
    try tap(t, .{ .pad = 38 });
    try tap(t, .notes);
    try equal(0, Sh.instrument(s, 4).?.get(7));
    try tap(t, .{ .effect = .echo });
    var room: [Session.longest]u32 = undefined;
    try equal(.echo, s.patch.find(s.chain(s.open.strip, &room)[0]).?.kind);
    ui.draw(s);
    try tap(t, .audio);
    try equal(0, Sh.instrument(s, 4).?.get(1));
    try tap(t, .launch);
    t.render(12);
    var notes: usize = 0;
    while (s.engine.outbox.pop()) |m| if (m.message[0] == 0x94) {
        try equal(2, m.to);
        try equal(38, m.message[1]);
        notes += 1;
    };
    try equal(1, notes);
    try tap(t, .launch);
    try equal(null, s.strip().launched);
}

test "SH-4d widget import handles real example files, blank track reuse, channel isolation and invalid input" {
    const b = try Bench.init(&.{ "SH-4d", "My Synth", "Other" });
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    const ui = t.ui;
    const old = s.strips.items.len;
    const target = try s.addTrack(.midi);
    ui.select(s, target);
    ui.visit(s, .controls);
    ui.drop(s, 0, 0, &.{"Docs/Widgets/Studio Voice.symbiosis-widget"});
    try equal(old + 1, s.strips.items.len);
    const widget = @import("widget.zig");
    const p = widget.host(s, target).?;
    try same("Studio Voice", p.state.pigeon.widget_name.text());
    try equal(1, p.get(7));
    try equal(0, p.get(1));
    try equal(4, s.remote.links.items.len);
    var room: [Session.longest]u32 = undefined;
    const devices = s.devices(target, &room);
    try equal(2, devices.len);
    const m = s.patch.find(devices[0]).?;
    const m2 = s.patch.find(devices[1]).?;
    try equal(.sysex, m2.state.courier.config.slots[2].mode);
    try expect(!m2.state.courier.armed());
    const before = m.get(0);
    b.say(3, &.{ 0xb0, 74, 127 });
    try equal(before, m.get(0));
    b.say(2, &.{ 0xb0, 74, 0 });
    try equal(0, m.get(0));
    try tap(t, .{ .knob = .{ .id = m.id, .index = 4 } });
    try equal(Module.Courier.full, m.get(4));
    ui.draw(s);
    try tap(t, .{ .bank = 1 });
    try equal(1, ui.controls_page.widget.choices[0].bank);
    ui.drop(s, 0, 0, &.{"Docs/Widgets/SH-4d Rhythm.symbiosis-widget"});
    try equal(old + 2, s.strips.items.len);
    const kit = widget.host(s, s.open.strip).?.state.pigeon;
    try expect(kit.widget_kit and s.drummed(s.open.strip));
    try same("R01 C2", kit.widget_pads[0].text());
    const count = s.strips.items.len;
    ui.drop(s, 0, 0, &.{"Docs/Widgets/Studio Voice.symbiosis-widget"});
    try equal(count + 1, s.strips.items.len);
    ui.drop(s, 0, 0, &.{"Docs/Widgets/SH-4d Tone.symbiosis-widget"});
    try equal(count + 2, s.strips.items.len);
    try equal(4, s.devices(s.open.strip, &room).len);
    const serial = s.engine.serial;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/bad.symbiosis-widget", .{tmp.sub_path});
    defer alloc.free(path);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "bad.symbiosis-widget", .data =
        \\{"version":1,"name":"Invalid","output":"Synth","pages":[{"title":"T","controls":[{"name":"Unsafe","number":123}]}]}
    });
    ui.drop(s, 0, 0, &.{path});
    try equal(serial, s.engine.serial);
    try expect(std.mem.find(u8, ui.status, "Invalid widget") != null);
    const file = try Project.write(alloc, s);
    defer alloc.free(file);
    const copy = try Project.read(alloc, 48000, file);
    defer copy.destroy();
    try same("Studio Voice", widget.host(copy, target).?.state.pigeon.widget_name.text());
    try equal(0, widget.host(copy, target).?.get(1));
    try same("R01 C2", widget.host(copy, target + 1).?.state.pigeon.widget_pads[0].text());
}
