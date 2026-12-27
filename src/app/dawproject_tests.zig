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
    return Daw.read(io, a, 48000, path);
}
fn file(tmp: *const testing.TmpDir) ![]u8 {
    return std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/fixture.dawproject", .{tmp.sub_path});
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
    try testing.expect(std.mem.find(u8, job.report(), "DRUM CANYON") != null);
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
    var again = try Daw.read(io, a, 48000, path);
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
        var incoming = try Daw.read(io, a, 48000, path);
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
