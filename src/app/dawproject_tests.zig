//! Cross the same archive, session and native-save boundaries as the File menu.
const std = @import("std");
const testing = std.testing;
const a = testing.allocator;
const io = testing.io;
const Daw = @import("dawproject.zig");
const Archive = @import("dawproject/archive.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");

fn fixture(path: []const u8, xml: []const u8) !Daw.Import {
    try Archive.write(io, a, path, &.{.{ .name = "project.xml", .data = xml }});
    return Daw.read(io, a, 48000, path, null);
}
fn file(tmp: *const testing.TmpDir) ![]u8 {
    return std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/fixture.dawproject", .{tmp.sub_path});
}

test "DAWproject round trips all 16 send levels and pre-fader taps and rejects duplicate destinations" {
    const Module = @import("../rack/module.zig");
    const Strip = Module.Strip;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const s = try Session.create(a, 48000);
    defer s.destroy();
    const m = s.strips.items[0].channel;
    for (0..Module.sends) |k| {
        _ = try s.addTrack(.back);
        m.set(Strip.sendIndex(k), if (k >= 14) 0 else @intCast(50 + k));
        m.set(Strip.tapIndex(k), @intCast(k % 2));
    }
    const level: u16 = @intCast(Strip.sendIndex(14));
    const wheel = s.time.lanes.place(.{ .id = m.id, .index = level }, false).?;
    try testing.expect(s.time.lanes.put(wheel, &.{ .{ .wheel = wheel, .at = 0, .value = 2048 }, .{ .wheel = wheel, .at = 960, .value = 6144 } }));
    var out = try Daw.prepare(s);
    defer out.deinit();
    try out.write(io, path);
    var job = try Daw.read(io, a, 48000, path, null);
    defer job.deinit();
    const copy = try job.take();
    defer copy.destroy();
    try testing.expectEqual(17, copy.strips.items.len);
    const channel = copy.strips.items[0].channel;
    for (0..Module.sends) |k| {
        try testing.expectEqual(m.get(Strip.sendIndex(k)), channel.get(Strip.sendIndex(k)));
        try testing.expectEqual(m.get(Strip.tapIndex(k)), channel.get(Strip.tapIndex(k)));
    }
    try testing.expectEqual(100, channel.get(Strip.width));
    const restored = copy.time.lanes.lookup(.{ .id = channel.id, .index = level }).?;
    const points = copy.time.lanes.of(restored);
    try testing.expectEqual(2048, points[0].value);
    try testing.expectEqual(6144, points[1].value);
    try testing.expectError(error.InvalidDAWproject, fixture(path,
        \\<Project version="1.0"><Structure><Track contentType="notes"><Channel><Sends>
        \\<Send destination="r"><Volume value="0.1"/></Send><Send destination="r"><Volume value="0.8"/></Send>
        \\</Sends></Channel></Track><Track><Channel role="effect" id="r"/></Track></Structure></Project>
    ));
}

test "DAWproject exchanges hand-drawn favorites as voiced notes on their output lane" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const s = try Session.create(a, 48000);
    defer s.destroy();
    try s.newClip(.{ .strip = 0, .scene = 3 });
    const c = &s.slot().?.clip;
    c.sequencer = false;
    c.favorites = .{ .sequence = true, .lane = 1 };
    try testing.expect(c.favorites.pads[0].add(60, 100));
    try testing.expect(c.favorites.pads[0].add(67, 80));
    try testing.expect(c.add(.{ .lane = 3, .pitch = 36, .velocity = 64, .start = 120, .length = 240, .touch = .staccato }));
    var out = try Daw.prepare(s);
    defer out.deinit();
    try out.write(io, path);
    var job = try Daw.read(io, a, 48000, path, null);
    defer job.deinit();
    const copy = try job.take();
    defer copy.destroy();
    const notes = copy.strips.items[0].clips[3].?.body.notes.clip.notes();
    try testing.expectEqual(2, notes.len);
    for (notes, [_]u7{ 60, 67 }, [_]u7{ 50, 40 }) |note, pitch, velocity| {
        try testing.expectEqual(1, note.lane);
        try testing.expectEqual(pitch, note.pitch);
        try testing.expectEqual(velocity, note.velocity);
        try testing.expectEqual(120, note.start);
        try testing.expectEqual(120, note.length);
    }
    try testing.expectEqual(1, c.count);
    try testing.expectEqual(36, c.played[0].pitch);
}

test "DAWproject exchange preserves a trimmed drum loop, scene and automation through a native save" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const xml =
        \\<Project version="1.0"><Transport><Tempo unit="bpm" value="105"/></Transport>
        \\<Structure><Track id="t" name="Kick &amp; rim" contentType="notes"><Channel id="c" role="regular">
        \\<Devices><Vst3Plugin deviceName="Foreign instrument"/></Devices>
        \\<Pan unit="normalized" value="0.25"/><Volume id="v" value="65" unit="percent"/></Channel></Track>
        \\<Track id="main"><Channel role="master" id="out"/></Track></Structure>
        \\<Arrangement><Lanes><Lanes track="t"><Clips>
        \\<Clip time="2" duration="0.5" playStart="1" loopStart="0" loopEnd="4" name="Check">
        \\<Lanes><Notes id="n"><Note time="1.25" duration="0.125" key="36" channel="9" vel="0.5"/><Note time="3.5" duration="1" key="42" channel="9" vel="1"/></Notes></Lanes></Clip></Clips>
        \\<Points unit="linear"><Target parameter="v"/><RealPoint time="0" value="0.5"/><RealPoint time="4" value="1"/></Points>
        \\</Lanes></Lanes></Arrangement>
        \\<Scenes><Scene/><Scene><Lanes><ClipSlot track="t"><Clip time="0" duration="4" reference="n"/></ClipSlot></Lanes></Scene></Scenes>
        \\</Project>
    ;
    var job = try fixture(path, xml);
    defer job.deinit();
    try testing.expect(std.mem.find(u8, job.report(), "Foreign instrument") != null);
    try testing.expect(std.mem.find(u8, job.report(), "Drum Station") != null);
    const s = try job.take();
    defer s.destroy();
    try testing.expectError(error.AlreadyImported, job.take());
    for (s.places.items) |p| try testing.expect(s.patch.find(p.id).?.kind != .plugin);
    const before = try Project.write(a, s);
    defer a.free(before);
    var out = try Daw.prepare(s);
    defer out.deinit();
    try out.write(io, path);
    const after = try Project.write(a, s);
    defer a.free(after);
    try testing.expectEqualStrings(before, after);
    const native = try Project.read(a, 48000, after);
    defer native.destroy();
    var again = try Daw.read(io, a, 48000, path, null);
    defer again.deinit();
    const copy = try again.take();
    defer copy.destroy();
    for ([_]*Session{ s, native, copy }) |song| {
        try testing.expectEqual(1, song.strips.items.len);
        const x = &song.strips.items[0];
        try testing.expectEqualStrings("Kick & rim", x.name.text());
        try testing.expectEqual(65, x.channel.get(0));
        try testing.expectEqual(-50, x.channel.get(1));
        try testing.expect(song.drummed(0));
        try testing.expect(x.clips[0] == null);
        try testing.expectEqual(2, x.clips[1].?.body.notes.clip.count);
        try testing.expectEqual(1, x.line.items.len);
        const block = &x.line.items[0];
        try testing.expectEqual(1920, block.at);
        try testing.expectEqual(480, block.long);
        try testing.expectEqual(960, block.from);
        const clip = &block.leaf.slot.body.notes.clip;
        try testing.expectEqual(3840, clip.length());
        try testing.expectEqual(2, clip.count);
        try testing.expectEqual(3360, clip.played[1].start);
        try testing.expectEqual(960, clip.played[1].length);
        try testing.expectEqual(1200, clip.played[0].start);
        try testing.expectEqual(120, clip.played[0].length);
        try testing.expectEqual(3, clip.played[0].lane);
        try testing.expectEqual(36, clip.played[0].pitch);
        try testing.expectEqual(64, clip.played[0].velocity);
        try testing.expect(song.time.lanes.count >= 2);
    }
    const active = try Session.create(a, 48000);
    defer active.destroy();
    try active.become(try Project.read(a, 48000, before));
    _ = active.engine.lanes.take();
    try testing.expect(active.engine.lanes.current().count >= 2);
    try active.become(try Session.create(a, 48000));
    _ = active.engine.lanes.take();
    try testing.expectEqual(0, active.engine.lanes.current().count);
}

test "DAWproject preview skips external and missing audio and rejects ambiguous or invalid documents" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const xml =
        \\<Project version="1.0"><Structure><Track id="mic" contentType="audio"/></Structure>
        \\<Arrangement><Lanes track="mic"><Clips>
        \\<Clip time="0" duration="4"><Audio><File path="/external.wav" external="true"/></Audio></Clip>
        \\<Clip time="4" duration="4"><Audio><File path="missing.wav"/></Audio></Clip>
        \\</Clips></Lanes></Arrangement></Project>
    ;
    var job = try fixture(path, xml);
    defer job.deinit();
    try testing.expectEqual(0, job.summary.files);
    try testing.expectEqual(0, job.summary.clips);
    try testing.expect(std.mem.find(u8, job.report(), "/external.wav") != null);
    try testing.expect(std.mem.find(u8, job.report(), "missing.wav") != null);
    const s = try job.take();
    defer s.destroy();
    try testing.expectEqual(0, s.strips.items[0].line.items.len);
    try testing.expectError(error.InvalidDAWproject, fixture(path, "<Other/>"));
    try testing.expectError(error.UnsupportedDAWproject, fixture(path, "<Project version=\"2.0\"/>"));
    try testing.expectError(error.InvalidDAWproject, fixture(path,
        \\<Project version="1.0"><Structure><Track id="a"/><Track id="a"/></Structure></Project>
    ));
    try testing.expectError(error.InvalidDAWproject, fixture(path,
        \\<Project version="1.0"><Structure><Track><Channel><Volume value="NaN"/></Channel></Track></Structure></Project>
    ));
    try testing.expectError(error.ProjectTooLarge, fixture(path,
        \\<Project version="1.0"><Structure><Track id="t" contentType="notes"/></Structure>
        \\<Arrangement><Lanes track="t"><Clip id="a" duration="4"><Clips><Clip reference="a" duration="4"/></Clips></Clip></Lanes></Arrangement></Project>
    ));
}

test "DAWproject audio loop keeps its file offset and independent timeline trim through a tempo ramp" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const folder = std.fs.path.dirname(path).?;
    // Four beats at 120 -> 60 take 4 ln(2) seconds, the first beat 4 ln(8/7).
    const xml =
        \\<Project version="1.0"><Transport><Tempo unit="bpm" value="120"/></Transport>
        \\<Structure><Track id="mic" contentType="audio"/></Structure>
        \\<Arrangement><Lanes track="mic"><Clips>
        \\<Clip time="1" duration="8" contentTimeUnit="seconds" playStart="0.65912557049809" loopStart="0.125" loopEnd="2.897588722239781">
        \\<Audio><File path="audio/test.wav"/></Audio></Clip>
        \\<Clip time="9" duration="1" contentTimeUnit="seconds" playStart="0.5"><Audio><File path="audio/test.wav"/></Audio></Clip>
        \\</Clips></Lanes>
        \\<TempoAutomation unit="bpm"><RealPoint time="0" value="120" interpolation="linear"/><RealPoint time="4" value="60"/></TempoAutomation>
        \\</Arrangement></Project>
    ;
    const audio = try a.alloc(u8, 44 + 4 * 64000);
    defer a.free(audio);
    @import("sound.zig").wav(audio, 16000, 64000);
    try Archive.write(io, a, path, &.{ .{ .name = "project.xml", .data = xml }, .{ .name = "audio/test.wav", .data = audio } });
    for (0..2) |pass| {
        var incoming = try Daw.read(io, a, 48000, path, null);
        defer incoming.deinit();
        try testing.expectEqual(1, incoming.summary.files);
        const s = try incoming.takeIn(folder);
        defer s.destroy();
        const line = s.strips.items[0].line.items;
        try testing.expectEqual(2, line.len);
        try testing.expectEqual(960, line[0].from);
        const loop = &line[0].leaf.slot.body.sound;
        try testing.expect(loop.loop);
        try testing.expectEqual(3840, loop.length());
        try testing.expectEqual(2000, loop.comp.open().from);
        const once = &line[1].leaf.slot.body.sound;
        try testing.expect(!once.loop);
        try testing.expectEqual(8000, once.comp.open().from);
        try testing.expect(once.comp.open().sound == loop.comp.open().sound);
        if (pass == 0) {
            var out = try Daw.prepare(s);
            defer out.deinit();
            try out.write(io, path);
        }
    }
}

test "DAWproject import loads installed plug-ins with their state and leaves the others in the file" {
    const Module = @import("../rack/module.zig");
    const fake = @import("../rack/plugin/fake.zig");
    try fake.reset();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const synth = fake.entry(.clap, .instrument);
    const effect = fake.entry(.vst3, .effect);
    // A song with an instrument, an effect that is switched off, and one on the master.
    const s = try Session.create(a, 48000);
    defer s.destroy();
    const one = try s.load(0, .{ .plugin = &synth }, null);
    const two = try s.load(0, .{ .plugin = &effect }, null);
    const three = try s.load(s.strips.items.len, .{ .plugin = &effect }, null);
    two.off.store(true, .monotonic);
    var states: [3][]u8 = undefined;
    for ([_]*Module{ one, two, three }, &states, 0..) |m, *state, i| {
        m.state.plugin.ask(0, @as(f32, @floatFromInt(i + 1)) * 0.2);
        var buf: [512]@import("../rack/signal.zig").Pair = undefined;
        for (0..8) |_| s.engine.render(&buf);
        state.* = try m.state.plugin.save(a);
    }
    defer for (states) |x| a.free(x);
    try testing.expect(!std.mem.eql(u8, states[1], states[2]));
    var out = try Daw.prepare(s);
    defer out.deinit();
    try out.write(io, path);

    var full = try Daw.read(io, a, 48000, path, .{ .all = &.{ &synth, &effect } });
    defer full.deinit();
    try testing.expectEqual(3, full.plugs.items.len);
    try testing.expect(std.mem.find(u8, full.report(), "Coral Reef") == null);
    try testing.expect(std.mem.find(u8, full.report(), "loads with its saved state") != null);
    const copy = try full.take();
    defer copy.destroy();
    try testing.expectEqualStrings("", full.trouble.items);
    var room: [Session.longest]u32 = undefined;
    const chain = copy.chain(0, &room);
    try testing.expectEqual(1, chain.len);
    const effect_copy = copy.patch.find(chain[0]).?;
    try testing.expect(effect_copy.off.load(.monotonic));
    const master = copy.patch.find(copy.chain(copy.strips.items.len, &room)[0]).?;
    const instrument = for (copy.patch.modules.items) |m| {
        if (m.kind == .reef) return error.TestUnexpectedResult;
        if (m.kind == .plugin and m != effect_copy and m != master) break m;
    } else return error.TestUnexpectedResult;
    for ([_]*Module{ instrument, effect_copy, master }, states) |m, state| {
        const now = try m.state.plugin.save(a);
        defer a.free(now);
        try testing.expectEqualSlices(u8, state, now);
    }

    // On another computer only the effect is there, and the list is not complete yet.
    var half = try Daw.read(io, a, 48000, path, .{ .all = &.{&effect}, .looking = true });
    defer half.deinit();
    try testing.expectEqual(2, half.plugs.items.len);
    try testing.expect(std.mem.find(u8, half.report(), "Coral Reef") != null);
    try testing.expect(std.mem.find(u8, half.report(), "still looking") != null);

    // It is listed, but it does not start: the notes keep the built-in synth.
    var broken = synth;
    broken.path = "/not/there.clap";
    var third = try Daw.read(io, a, 48000, path, .{ .all = &.{&broken} });
    defer third.deinit();
    const plain = try third.take();
    defer plain.destroy();
    try testing.expect(std.mem.find(u8, third.trouble.items, "did not start") != null);
    try testing.expect(for (plain.patch.modules.items) |m| {
        if (m.kind == .reef) break true;
    } else false);
}

test "DAWproject import names plug-ins without a usable state and those in the wrong place" {
    const fake = @import("../rack/plugin/fake.zig");
    try fake.reset();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const synth = fake.entry(.clap, .instrument);
    const effect = fake.entry(.vst3, .effect);
    const id = try effect.id.text(a);
    defer a.free(id);
    const xml = try std.fmt.allocPrint(a,
        \\<Project version="1.0"><Structure>
        \\<Track id="n" name="Notes" contentType="notes"><Channel id="c1"><Devices>
        \\<Vst3Plugin deviceID="{s}-{s}" deviceName="Loose"/>
        \\<ClapPlugin deviceID="{s}" deviceName="First"><State path="plugins/bad"/></ClapPlugin>
        \\<ClapPlugin deviceID="{s}" deviceName="Second"/></Devices></Channel></Track>
        \\<Track id="m" name="Mic" contentType="audio"><Channel id="c2"><Devices><ClapPlugin deviceID="{s}" deviceName="Third"/><Equalizer deviceName="Curve"/></Devices></Channel></Track>
        \\</Structure></Project>
    , .{ id[0..8], id[8..], synth.id.clap.text(), synth.id.clap.text(), synth.id.clap.text() });
    defer a.free(xml);
    try Archive.write(io, a, path, &.{ .{ .name = "project.xml", .data = xml }, .{ .name = "plugins/bad", .data = "x" } });
    var job = try Daw.read(io, a, 48000, path, .{ .all = &.{ &synth, &effect } });
    defer job.deinit();
    try testing.expectEqual(2, job.plugs.items.len);
    for ([_][]const u8{ "opens with its own defaults", "“Second” has no place", "“Third” has no place", "“Curve” and its state" }) |x| {
        try testing.expect(std.mem.find(u8, job.report(), x) != null);
    }
    const s = try job.take();
    defer s.destroy();
    try testing.expect(std.mem.find(u8, job.trouble.items, "did not take its settings") != null);
}

test "DAWproject import leaves inactive plug-ins unloaded and keeps bypassed instruments quiet" {
    const fake = @import("../rack/plugin/fake.zig");
    try fake.reset();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try file(&tmp);
    defer a.free(path);
    const synth = fake.entry(.clap, .instrument);
    const effect = fake.entry(.clap, .effect);
    const xml = try std.fmt.allocPrint(a,
        \\<Project version="1.0"><Structure>
        \\<Track contentType="notes"><Channel><Devices>
        \\<ClapPlugin deviceID="{0s}" deviceRole="instrument" deviceName="Bypassed"><Enabled value="false"/></ClapPlugin>
        \\<ClapPlugin deviceID="{1s}" deviceRole="audioFX" loaded="false" deviceName="Unload"/>
        \\</Devices></Channel></Track>
        \\<Track contentType="notes"><Channel><Devices>
        \\<ClapPlugin deviceID="{0s}" deviceRole="instrument" loaded="false" deviceName="Inactive"/>
        \\<ClapPlugin deviceID="{0s}" deviceRole="instrument" deviceName="Active"/>
        \\<ClapPlugin deviceID="{1s}" deviceRole="audioFX"><Enabled value="false"/></ClapPlugin>
        \\</Devices></Channel></Track>
        \\<Track contentType="audio" loaded="false"><Channel><Devices>
        \\<ClapPlugin deviceID="{1s}" deviceRole="audioFX" deviceName="Unloaded track"/>
        \\</Devices></Channel></Track>
        \\</Structure></Project>
    , .{ synth.id.clap.text(), effect.id.clap.text() });
    defer a.free(xml);
    try Archive.write(io, a, path, &.{.{ .name = "project.xml", .data = xml }});
    var job = try Daw.read(io, a, 48000, path, .{ .all = &.{ &synth, &effect } });
    defer job.deinit();
    try testing.expectEqual(0, fake.all().len);
    try testing.expectEqual(2, job.plugs.items.len);
    try testing.expect(std.mem.find(u8, job.report(), "Inactive") != null);
    try testing.expect(std.mem.find(u8, job.report(), "Bypassed") != null);
    const s = try job.take();
    defer s.destroy();
    try testing.expectEqual(2, fake.all().len);
    try testing.expectEqual(1, s.strips.items[0].channel.get(2));
    try testing.expectEqual(0, s.strips.items[1].channel.get(2));
    try testing.expectEqual(1, s.strips.items[2].channel.get(2));
    var room: [Session.longest]u32 = undefined;
    const effects = s.chain(1, &room);
    try testing.expectEqual(1, effects.len);
    try testing.expect(s.patch.find(effects[0]).?.off.load(.monotonic));
}
