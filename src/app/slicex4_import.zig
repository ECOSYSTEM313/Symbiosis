//! Capture files and selected clips on the main thread. A replacement gets a
//! new module so undo, redo and the audio thread can keep the old sound alive.
const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Sound = @import("sound.zig");
const Takes = @import("takes.zig");
const Source = @import("../rack/slicex4_source.zig");
const Module = @import("../rack/module.zig");
const Tape = Module.Tape;
const sig = @import("../rack/signal.zig");

fn check(s: *Session, id: u32) !void {
    if (s.looking) return error.EarlierVersion;
    const m = s.patch.find(id) orelse return error.Gone;
    if (m.state != .slice_x4) return error.OtherDevice;
}

/// Takes ownership on every path. Neither the document nor its history is
/// changed if decoding, rendering or analysis fails.
fn attach(s: *Session, id: u32, source: *Source) !u32 {
    errdefer source.destroy();
    try s.history.mark(s);
    const new = try s.renew(id);
    new.state.slice_x4.source.store(source, .release);
    std.debug.assert(new.setNamed("SOURCE", 1));
    return new.id;
}

pub fn file(s: *Session, id: u32, path: []const u8) !u32 {
    try check(s, id);
    const alloc = s.engine.alloc;
    // Ask for a little more to reject an oversized file without silently
    // cutting the last beat or reading an entire album into memory.
    const audio = try Sound.begin(alloc, path, Source.seconds + 0.01);
    defer audio.release();
    const original = try Source.init(alloc, std.fs.path.stem(path), @intFromFloat(@round(audio.rate)), audio.frames);
    return attach(s, id, original);
}

pub fn selected(s: *Session, id: u32) !u32 {
    try check(s, id);
    const slot = s.opened() orelse return error.NoSoundToSlice;
    if (slot.body != .sound) return error.NoSoundToSlice;
    const c = &slot.body.sound;
    if (slot.recording() or c.into != null or Recorder.runOf(s, c.id) != null) return error.Recording;
    const lead = Takes.leadOf(c) orelse return error.NothingHeard;
    const name = if (slot.name.len > 0) slot.name.text() else lead.sound.?.name.text();
    return attach(s, id, try render(s, c, name));
}

/// Run one cycle of a detached tape at the clip's opening tempo. This includes
/// take selections, warp pins, pitch, direction, fades and clip effects. It
/// excludes the track inserts, including Slice X4 itself.
fn render(s: *Session, clip: *const Tape.Clip, name: []const u8) !*Source {
    const alloc = s.engine.alloc;
    const rate = s.engine.rate;
    const tempo = Session.Timeline.speedOf(s, clip.id);
    const increment = tempo * 960 / 60 / rate;
    const frames = @round(@as(f64, @floatFromInt(clip.length())) / increment);
    if (frames > rate * Source.seconds) return error.TooMuch;
    if (frames < Source.limit) return error.NotASound;
    const work = try alloc.create(struct { tape: Tape, in: Module.Inputs, out: [2]sig.Signal });
    defer alloc.destroy(work);
    work.tape = .{};
    defer work.tape.deinit();
    if (clip.warp == .mix or clip.stop > 0) try work.tape.furnish(alloc);
    work.in.count = @splat(0);
    work.out = .{ .silent(.audio), .silent(.cv) };
    work.tape.give(clip);
    const audio = try alloc.alloc(sig.Pair, @intFromFloat(frames));
    var start: usize = 0;
    while (start < audio.len) {
        const n = @min(sig.block, audio.len - start);
        const ctx = sig.Context{
            .rate = rate,
            .tempo = tempo,
            .playing = true,
            .jump = false,
            .position = @as(f64, @floatFromInt(start)) * increment,
            .increment = increment,
            .frames = n,
            .takes = false,
        };
        work.tape.look(&ctx);
        work.tape.process(&work.in, .off, &work.out, &ctx, 0, n);
        @memcpy(audio[start..][0..n], work.out[0].audio.data[0][0..n]);
        start += n;
    }
    return Source.take(alloc, name, @intFromFloat(@round(rate)), audio);
}

test "Slice X4 captures the selected clip's length, stereo and edits without changing its track" {
    const alloc = std.testing.allocator;
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.tempo.store(120, .monotonic);
    const track = try s.addTrack(.audio);
    const spot = Session.Spot{ .strip = track, .scene = 0 };
    const audio = try alloc.alloc(sig.Pair, 12000);
    for (audio, 0..) |*v, k| v.* = if (k < 3000) .{ -0.5, 0.25 } else .{ 0.5, -0.25 };
    try s.addSound(spot, try Tape.Sound.init(alloc, "Loop.wav", 48000, audio));
    s.show(spot);
    s.opened().?.name = .from("Reverse clip");
    const c = s.sound().?;
    c.steps = 1;
    c.warp = .off;
    c.inverted = true;
    c.reverse = true;
    const before = (try s.load(track, .{ .kind = .slice_x4 }, null)).id;
    const now = try selected(s, before);
    try std.testing.expect(now != before);
    const m = s.patch.find(now).?;
    const x = m.state.slice_x4.source.load(.acquire).?;
    try std.testing.expectEqualStrings("Reverse clip", x.name());
    try std.testing.expectEqual(6000, x.data.len);
    try std.testing.expectApproxEqAbs(-0.5, x.data[1500][0], 0.005);
    try std.testing.expectApproxEqAbs(0.25, x.data[1500][1], 0.005);
    try std.testing.expectApproxEqAbs(0.5, x.data[4500][0], 0.005);
    try std.testing.expect(s.sound().? == c and c.reverse and c.inverted);
    try std.testing.expectEqual(1, m.get(m.settingIndex("SOURCE").?));
    c.steps = 512;
    try std.testing.expectError(error.TooMuch, selected(s, now));
    try std.testing.expect(m.state.slice_x4.source.load(.acquire) == x);
}

test "Slice X4 loads a stereo file and retains embedded audio through undo, draft and preset" {
    const alloc = std.testing.allocator;
    const Project = @import("project.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.put(.slice_x4, 2, s.strip().module.id);
    const before = m.id;
    try std.testing.expectError(error.NoSoundToSlice, selected(s, before));
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var wav: [44 + 1024 * 4]u8 = undefined;
    Sound.wav(&wav, 22050, 1024);
    std.mem.writeInt(i16, wav[46..48], -8192, .little);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "Stereo.wav", .data = &wav });
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Stereo.wav", .{tmp.sub_path});
    defer alloc.free(path);
    const id = try file(s, before, path);
    const src = s.patch.find(id).?.state.slice_x4.source.load(.acquire).?;
    try std.testing.expectEqual(22050, src.rate);
    try std.testing.expectEqualStrings("Stereo", src.name());
    try std.testing.expectApproxEqAbs(-0.25, src.data[0][1], 0.00001);
    try tmp.dir.deleteFile(std.testing.io, "Stereo.wav");
    const preset = try Project.writePreset(alloc, s, id);
    defer alloc.free(preset);
    var draft = try Project.Draft.init(alloc, s);
    defer draft.deinit();
    try std.testing.expect(try s.history.undo(s));
    try std.testing.expect(s.patch.find(before).?.state.slice_x4.source.load(.acquire) == null);
    try std.testing.expect(try s.history.redo(s));
    try std.testing.expect(s.patch.find(id).?.state.slice_x4.source.load(.acquire) == src);
    const text = try draft.text(alloc);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 44100, text);
    defer copy.destroy();
    const copied = copy.patch.find(id).?.state.slice_x4.source.load(.acquire).?;
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(src.data), std.mem.sliceAsBytes(copied.data));
    const next = try Project.takePreset(alloc, s, id, preset);
    const restored = s.patch.find(next).?.state.slice_x4.source.load(.acquire).?;
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(src.data), std.mem.sliceAsBytes(restored.data));
    const payload = "\"data\":\"";
    const start = std.mem.find(u8, preset, payload) orelse return error.NoAttachment;
    preset[start + payload.len] = '!';
    try std.testing.expectError(error.NoPreset, Project.takePreset(alloc, s, next, preset));
    try std.testing.expect(s.patch.find(next).?.state.slice_x4.source.load(.acquire) == restored);
}

test "Slice X4 example detects 19 hits and its live starter presets load through the browser" {
    const Project = @import("project.zig");
    const Presets = @import("presets.zig");
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    const s = try Project.load(io, alloc, 48000, "Docs/SliceX4/Slice X4.symbiosis");
    defer s.destroy();
    var chain: [Session.longest]u32 = undefined;
    const effects = s.chain(0, &chain);
    try std.testing.expectEqual(1, effects.len);
    var m = s.patch.find(effects[0]).?;
    try std.testing.expect(m.state == .slice_x4);
    const src = m.state.slice_x4.source.load(.acquire).?;
    try std.testing.expectEqual(19, src.map(true, 92, 16).count);
    var browser = Presets{ .folder = "Docs/SliceX4/Presets" };
    defer browser.deinit();
    try browser.read(alloc, io, m);
    try std.testing.expectEqual(4, browser.all.len);
    for (browser.all, 0..) |preset, k| {
        const raw = try std.Io.Dir.cwd().readFileAlloc(io, preset.path, alloc, .limited(65536));
        defer alloc.free(raw);
        const parsed = try std.json.parseFromSlice(struct { device: Project.File.Entry }, alloc, raw, .{ .ignore_unknown_fields = true });
        defer parsed.deinit();
        const id = try browser.load(alloc, io, s, m.id, k);
        m = s.patch.find(id).?;
        try std.testing.expect(m.state.slice_x4.source.load(.acquire) == null);
        try std.testing.expectEqual(0, m.get(Module.SliceX4.P.ix(.source)));
        for (parsed.value.device.settings) |entry| {
            const index = m.settingIndex(entry.name) orelse return error.UnknownControl;
            try std.testing.expectEqual(entry.value, m.get(index));
        }
    }
}
