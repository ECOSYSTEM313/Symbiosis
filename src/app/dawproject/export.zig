//! Emit the open DAWproject timeline and scene model. All conversion and
//! loss reporting happens before the save panel can replace a file.
const std = @import("std");
const XML = @import("xml.zig");
const Archive = @import("archive.zig");
const Media = @import("media.zig");
const Devices = @import("devices.zig");
const Automation = @import("automation.zig");
const Report = @import("report.zig");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Tempo = @import("../../rack/tempo.zig");
const Label = @import("../../rack/label.zig");
const Sound = Module.Tape.Sound;
const A = std.mem.Allocator;
const Text = []const u8;
const Export = @This();
const header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n";
arena: std.heap.ArenaAllocator,
entries: std.ArrayList(Archive.Entry) = .empty,
summary: Report,

pub fn prepare(s: *Session) !Export {
    var result = Export{ .arena = .init(s.engine.alloc), .summary = undefined };
    errdefer result.deinit();
    const a = result.arena.allocator();
    result.summary = .{ .a = a };
    const list = try a.create(Track.Lister);
    list.* = .{};
    var job = Job{ .s = s, .a = a, .w = .{ .a = a }, .out = &result, .r = &result.summary, .lister = list };
    try job.document();
    try result.summary.finish(false);
    return result;
}
pub fn report(e: *const Export) Text {
    return e.summary.text;
}
pub fn deinit(e: *Export) void {
    e.arena.deinit();
}
pub fn write(e: *Export, io: std.Io, path: Text) !void {
    try Archive.write(io, e.arena.child_allocator, path, e.entries.items);
}
fn beats(t: anytype) f64 {
    return @as(f64, @floatFromInt(t)) / 960;
}
fn ratio(v: anytype) f64 {
    return @floatFromInt(v);
}
fn yes(v: bool) Text {
    return if (v) "true" else "false";
}

const Job = struct {
    a: A,
    s: *Session,
    w: XML.Writer,
    out: *Export,
    r: *Report,
    lister: *Track.Lister,
    sounds: std.AutoHashMapUnmanaged(*const Sound, Text) = .empty,
    size: usize = 0,

    fn document(j: *Job) !void {
        const w = &j.w;
        const s = j.s;
        const meter = Timeline.Meter.choices[s.time.meters.at(0).meter];
        try w.raw(header ++ "<Project version=\"1.0\">\n<Application name=\"Symbiosis\" version=\"0.1.0\"/>\n");
        try w.print("<Transport><Tempo id=\"bpm\" unit=\"bpm\" value=\"{d}\"/><TimeSignature id=\"meter\" numerator=\"{d}\" denominator=\"{d}\"/></Transport>\n<Structure>\n", .{ Timeline.tempoOf(s, 0), meter.beats, meter.unit });
        for (s.strips.items, 0..) |*x, i| if (x.under == 0) {
            try j.track(x, i);
            j.r.tracks += 1;
        } else try j.r.warn("Track {d} is frozen. Only its playback track travels.", .{i + 1});
        try w.print("<Track id=\"masterTrack\" name=\"Master\" contentType=\"audio notes\"><Channel id=\"master\" role=\"master\" audioChannels=\"2\">", .{});
        try j.devices(0, "Master");
        try w.print("<Volume id=\"masterLevel\" unit=\"linear\" value=\"{d}\"/></Channel></Track>\n</Structure>\n", .{ratio(s.out.get(0)) / 100});
        try w.raw("<Arrangement id=\"arr\"><Lanes timeUnit=\"beats\">\n");
        for (s.strips.items, 0..) |*x, i| {
            if (x.under != 0) continue;
            try w.print("<Lanes track=\"t{d}\">", .{i});
            if (x.line.items.len > 0) {
                try w.raw("<Clips>");
                for (x.line.items) |*b| try j.clip(&b.leaf.slot, i, b.at, b.long, b.from, b.edges);
                try w.raw("</Clips>");
            }
            try Automation.output(w, s, i, j.r);
            try w.raw("</Lanes>\n");
        }
        try w.raw("</Lanes>\n");
        try j.transport();
        try w.raw("</Arrangement>\n<Scenes>");
        var scenes: usize = 0;
        for (s.strips.items) |*x| if (x.under == 0) {
            for (x.clips, 1..) |c, k| if (c != null) {
                scenes = @max(k, scenes);
            };
        };
        for (0..scenes) |k| {
            try w.print("<Scene name=\"Scene {d}\"><Lanes timeUnit=\"beats\">", .{k + 1});
            for (s.strips.items, 0..) |*x, i| {
                if (x.under != 0) continue;
                const c = x.clips[k] orelse continue;
                try w.print("<ClipSlot track=\"t{d}\">", .{i});
                try j.clip(c, i, 0, c.length(), 0, .{});
                try w.raw("</ClipSlot>");
            }
            try w.raw("</Lanes></Scene>\n");
        }
        try w.raw("</Scenes></Project>\n");
        if (w.bytes.items.len > 32 * 1024 * 1024) return error.ProjectTooLarge;
        try j.out.entries.append(j.a, .{ .name = "project.xml", .data = w.bytes.items });
        try j.out.entries.append(j.a, .{ .name = "metadata.xml", .data = header ++ "<MetaData/>\n" });
        const lanes = &s.time.lanes;
        var k: usize = 0;
        while (lanes.from(k)) |curve| : (k += curve.len) {
            if (!curve[0].wheel.knob) continue;
            const knob = lanes.knobOf(curve[0].wheel);
            for (s.strips.items) |*x| {
                if (x.under == 0 and x.channel.id == knob.id and Automation.supported(s, x, knob.index)) break;
            } else try j.r.warn("Automation for device {d}, parameter {d} stays in Symbiosis.", .{ knob.id, knob.index + 1 });
        }
        if (s.time.loop.on or s.time.punch) try j.r.warn("The timeline loop and punch settings are local to this song.", .{});
        if (s.time.set.all().len != 0) try j.r.warn("Set order, stage cues and backup assignments stay in Symbiosis. Timeline markers transfer.", .{});
        if (s.chords.count > 0 or s.lyrics.on()) try j.r.warn("The chord and lyric lanes are omitted.", .{});
        if (s.remote.links.items.len > 0) try j.r.warn("{d} controller mappings are omitted.", .{s.remote.links.items.len});
    }
    fn devices(j: *Job, owner: u32, title: Text) !void {
        var opened = false;
        for (j.s.places.items) |p| {
            if (p.owner != owner) continue;
            const m = j.s.patch.find(p.id) orelse continue;
            switch (m.kind) {
                .track, .tape, .channel, .out => continue,
                .plugin => {
                    if (!opened) {
                        try j.w.raw("<Devices>");
                        opened = true;
                    }
                    if (try Devices.append(j.a, &j.w, &j.out.entries, m)) {
                        if (m.state.plugin.entry) |e| {
                            try j.r.warn("{s} · {s} carries its current state. Snapshots and modular cables stay local.", .{ title, e.name.text() });
                            if (e.id == .unit) try j.r.warn("{s} · Audio Unit identifiers depend on the receiving DAW.", .{e.name.text()});
                        }
                        continue;
                    }
                    if (m.state.plugin.entry) |e| {
                        try j.r.warn("{s} · {s} plug-in state cannot transfer.", .{ title, e.name.text() });
                        continue;
                    }
                },
                else => {},
            }
            try j.r.warn("{s} · {s} (device {d}) and its patch cables stay in Symbiosis.", .{ title, Module.describe(m.kind).name, m.id });
        }
        if (opened) try j.w.raw("</Devices>");
    }
    fn track(j: *Job, x: *const Session.Strip, i: usize) !void {
        const w = &j.w;
        const m = x.channel;
        var buf: [Label.room + 8]u8 = undefined;
        const name = j.s.title(i, &buf);
        const role: Text = switch (x.sort()) {
            .group => "submix",
            .back => "effect",
            else => "regular",
        };
        const kind: Text = switch (x.sort()) {
            .midi => "notes",
            .group => "tracks",
            else => "audio",
        };
        try w.print("<Track id=\"t{d}\" contentType=\"{s}\" name=\"", .{ i, kind });
        try w.escape(name);
        try w.print("\"><Channel id=\"ch{d}\" role=\"{s}\" audioChannels=\"2\" solo=\"{s}\" destination=\"", .{ i, role, yes(m.get(3) != 0) });
        if (x.leader != 0) {
            for (j.s.strips.items, 0..) |*other, k| {
                if (other.under == 0 and other.module.id == x.leader) {
                    try w.print("ch{d}", .{k});
                    break;
                }
            } else try w.raw("master");
        } else try w.raw("master");
        try w.raw("\">");
        try j.devices(x.module.id, name);
        try w.print("<Mute id=\"mute{d}\" value=\"{s}\"/><Pan id=\"pan{d}\" unit=\"normalized\" min=\"0\" max=\"1\" value=\"{d}\"/>", .{ i, yes(m.get(2) != 0), i, (ratio(m.get(1)) + 100) / 200 });
        var sends = false;
        if (x.sort() != .back) for (j.s.strips.items, 0..) |*other, k| {
            if (other.sort() != .back or other.under != 0) continue;
            const level = m.get(Module.Strip.sendIndex(other.send));
            const pre = m.get(Module.Strip.tapIndex(other.send)) != 0;
            if (level == 0 and !pre and j.s.time.lanes.lookup(.{ .id = m.id, .index = @intCast(Module.Strip.sendIndex(other.send)) }) == null) continue;
            if (!sends) {
                try w.raw("<Sends>");
                sends = true;
            }
            try w.print("<Send destination=\"ch{d}\" type=\"{s}\"><Volume id=\"send{d}_{d}\" unit=\"linear\" value=\"{d}\"/></Send>", .{ k, if (pre) "pre" else "post", i, other.send, ratio(level) / 100 });
        };
        if (sends) try w.raw("</Sends>");
        try w.print("<Volume id=\"vol{d}\" unit=\"linear\" min=\"0\" max=\"1.25\" value=\"{d}\"/></Channel></Track>\n", .{ i, ratio(m.get(0)) / 100 });
        for (Module.Strip.params[9..], 9..) |param, n| {
            if (Module.Strip.sendSlot(n) != null or Module.Strip.tapSlot(n) != null) continue;
            if (m.get(n) != param.initial) try j.r.warn("{s} · {s} is omitted.", .{ name, param.name });
        }
    }
    fn transport(j: *Job) !void {
        const t = &j.s.time;
        const w = &j.w;
        if (t.marks.items.len > 0) {
            try w.raw("<Markers timeUnit=\"beats\">");
            for (t.marks.items) |*m| {
                try w.print("<Marker time=\"{d}\" name=\"", .{beats(m.at)});
                try w.escape(m.name.text());
                try w.raw("\"/>");
            }
            try w.raw("</Markers>\n");
        }
        const points = t.tempos.items;
        if (points.len > 0) {
            try w.raw("<TempoAutomation timeUnit=\"beats\" unit=\"bpm\"><Target parameter=\"bpm\"/>");
            for (0..points.len + 1) |i| {
                const at = if (i == 0) 0 else points[i - 1].at;
                try w.print("<RealPoint time=\"{d}\" value=\"{d}\" interpolation=\"{s}\"/>", .{ beats(at), Timeline.tempoOf(j.s, i), if (i < points.len and points[i].ramp) "linear" else "hold" });
            }
            try w.raw("</TempoAutomation>\n");
        }
        if (t.meters.len > 0) {
            try w.raw("<TimeSignatureAutomation timeUnit=\"beats\"><Target parameter=\"meter\"/>");
            for (t.meters.items()) |p| {
                const m = Timeline.Meter.choices[p.meter];
                try w.print("<TimeSignaturePoint time=\"{d}\" numerator=\"{d}\" denominator=\"{d}\"/>", .{ beats(p.at), m.beats, m.unit });
            }
            try w.raw("</TimeSignatureAutomation>\n");
        }
    }

    fn clip(j: *Job, c: *const Session.Slot, index: usize, at: i64, long: i64, from: i64, edges: Timeline.Edges) !void {
        const w = &j.w;
        if (c.recording()) return error.Recording;
        if (c.lanes().count != 0) try j.r.warn("Track {d}, clip {d} · clip controller and device curves are omitted.", .{ index + 1, c.id() });
        const length = c.length();
        const audio = c.body == .sound;
        const x = if (audio) c.body.sound.comp.open() else null;
        const sound = if (x) |t| t.sound else null;
        if (audio and sound == null) {
            try j.r.warn("Track {d}, clip {d} · missing audio. This clip will be skipped.", .{ index + 1, c.id() });
            return;
        }
        const seconds = audio and c.body.sound.warp == .off;
        const loop = !audio or c.body.sound.loop;
        const start = if (loop) @mod(from, length) else from;
        const origin = ratio(at - start);
        const course = j.s.engine.course();
        const source = if (seconds) ratio(x.?.from) / sound.?.rate else 0;
        const offset = if (seconds) source + course.seconds(origin, origin + ratio(start)) else beats(start);
        try w.print("<Clip time=\"{d}\" duration=\"{d}\" contentTimeUnit=\"{s}\" playStart=\"{d}\"", .{ beats(at), beats(long), if (seconds) "seconds" else "beats", offset });
        if (c.name.len > 0) {
            try w.raw(" name=\"");
            try w.escape(c.name.text());
            try w.raw("\"");
        }
        // Retain the source length even on a block trimmed before the first
        // repeat, so restoring its right edge also restores the hidden notes.
        if (loop) {
            const end = if (seconds) source + course.seconds(origin, origin + ratio(length)) else beats(length);
            try w.print(" loopStart=\"{d}\" loopEnd=\"{d}\"", .{ source, end });
        }
        if (edges.any()) {
            try w.print(" fadeTimeUnit=\"beats\" fadeInTime=\"{d}\" fadeOutTime=\"{d}\"", .{ beats(@max(edges.up, edges.blend)), beats(edges.down) });
            if (edges.blend != 0) try j.r.warn("Track {d}, clip {d} · crossfade becomes an incoming fade.", .{ index + 1, c.id() });
        }
        try w.raw(">");
        if (!audio) {
            const n = &c.body.notes.clip;
            try w.raw("<Notes>");
            var details = false;
            for (n.notes()) |note| {
                if (note.start >= length) continue;
                const voicing = n.voicing(note);
                for (0..voicing.count()) |i| {
                    const tone = voicing.tone(i);
                    try j.emitNote(note.start, voicing.long, voicing.lane, tone.pitch, tone.velocity);
                }
                if (note.condition != 0 or note.chance_group != 0 or note.chance != 100 or note.repeats != 1 or note.offset != 0 or note.backwards or note.touch != .plain or note.sung.text().len > 0 or !std.meta.eql(note.expression, @as(@TypeOf(note.expression), .{}))) details = true;
            }
            if (details) try j.r.warn("Track {d}, clip {d} · only note position, duration, lane, pitch and velocity transfer.", .{ index + 1, c.id() });
            if (n.sequencer) {
                for (j.lister.sequenceAt(n, 0, at - from)) |note| try j.emitNote(note.tick, note.end - note.tick, note.lane, note.pitch, note.velocity);
                try j.r.warn("Track {d}, clip {d} · step sequencer becomes the notes of its first pass.", .{ index + 1, c.id() });
            }
            try w.raw("</Notes>");
        } else {
            const a = &c.body.sound;
            const sample = sound.?;
            const take = x.?;
            const path = try j.embed(sample);
            const duration = ratio(sample.frames.len) / sample.rate;
            if (a.comp.count > 1 or a.comp.cuts > 1) try j.r.warn("Track {d}, clip {d} · only take {d} is included.", .{ index + 1, c.id(), take.number });
            if (take.list().len > 0 or a.reverse or a.gain != 0 or a.transpose != 0 or a.cents != 0 or a.inverted or a.fade_in != 0 or a.fade_out != 0 or take.muted)
                try j.r.warn("Track {d}, clip {d} · source audio is included without clip processing or custom warp pins.", .{ index + 1, c.id() });
            if (!seconds) try w.raw("<Warps timeUnit=\"beats\" contentTimeUnit=\"seconds\">");
            try w.print("<Audio channels=\"2\" sampleRate=\"{d}\" duration=\"{d}\" algorithm=\"{s}\"><File path=\"{s}\" external=\"false\"/></Audio>", .{ @as(u32, @intFromFloat(@round(sample.rate))), duration, if (seconds) "raw" else if (a.warp == .repitch) "repitch" else "stretch", path });
            if (!seconds) {
                const first = ratio(take.from) / sample.rate;
                const span = beats(length) * 6000 / ratio(take.tempo);
                try w.print("<Warp time=\"0\" contentTime=\"{d}\"/><Warp time=\"{d}\" contentTime=\"{d}\"/></Warps>", .{ first, beats(length), first + span });
                if (a.warp != .beats and a.warp != .repitch) try j.r.warn("Track {d}, clip {d} · {t} becomes generic time stretching.", .{ index + 1, c.id(), a.warp });
            }
        }
        try w.raw("</Clip>\n");
        j.r.clips += 1;
    }
    fn emitNote(j: *Job, tick: anytype, long: anytype, lane: anytype, key: anytype, vel: anytype) !void {
        if (long <= 0 or tick < 0 or vel == 0) return;
        try j.w.print("<Note time=\"{d}\" duration=\"{d}\" channel=\"{d}\" key=\"{d}\" vel=\"{d}\"/>", .{ beats(tick), beats(long), if (lane == Track.drum_lane) @as(usize, 9) else lane, key, ratio(vel) / 127 });
        j.r.notes += 1;
    }
    fn embed(j: *Job, sound: *const Sound) !Text {
        if (j.sounds.get(sound)) |name| return name;
        j.size += sound.frames.len * @sizeOf(@Vector(2, f32));
        if (j.size > 1024 * 1024 * 1024 or sound.frames.len * 8 >= 512 * 1024 * 1024) return error.ProjectTooLarge;
        const name = try std.fmt.allocPrint(j.a, "audio/sample-{d}.wav", .{j.sounds.count() + 1});
        try j.sounds.put(j.a, sound, name);
        try j.out.entries.append(j.a, .{ .name = name, .data = try Media.wav(j.a, sound) });
        j.r.files += 1;
        return name;
    }
};
