//! Inspect an exchange file in isolation. The archive and proposed song stay
//! private until the player accepts the report. No plug-in runs before that.
const std = @import("std");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Tape = Module.Tape;
const Label = @import("../../rack/label.zig");
const XML = @import("xml.zig");
const Report = @import("report.zig");
const Media = @import("media.zig");
const Archive = @import("archive.zig");
const Automation = @import("automation.zig");
const Transport = @import("transport.zig");
const Devices = @import("devices.zig");
const eq = XML.eq;
const Node = XML.Node;
const A = std.mem.Allocator;
const Text = []const u8;
const Import = @This();
const Asset = struct { data: Text, sound: ?*Tape.Sound = null };
const Space = struct {
    track: usize,
    scene: ?usize,
    at: i64,
    long: i64,
    offset: i64,
    period: i64,
    edges: Timeline.Edges,
    name: Label,
};
const Pending = struct { space: Space, asset: *Asset, seconds: f64, bpm: f64, warp: Tape.Warp, loop: bool };
/// The plug-ins of this computer, and whether it still looks for more of them.
pub const Installed = struct { all: []const *const Module.Plugin.Entry, looking: bool = false };
/// Where the devices of the master are, behind all tracks.
const master_row = Session.max_strips;
const Plug = struct { row: usize, wanted: Devices.Wanted, title: Text };
plugs: std.ArrayList(Plug) = .empty,
/// What went wrong after the report was accepted, for the foot of the window.
trouble: std.ArrayList(u8) = .empty,
io: std.Io,
arena: std.heap.ArenaAllocator,
session: ?*Session = null,
assets: std.StringHashMapUnmanaged(*Asset) = .empty,
pending: std.ArrayList(Pending) = .empty,
summary: Report,
taken: bool = false,

/// Without a list of plug-ins, all of them stay in the file.
pub fn read(io: std.Io, alloc: A, rate: f64, path: Text, installed: ?Installed) !Import {
    var result = Import{ .io = io, .arena = .init(alloc), .summary = undefined };
    errdefer result.deinit();
    const arena = result.arena.allocator();
    const entries = try Archive.read(io, arena, path);
    const doc = for (entries) |e| {
        if (eq(e.name, "project.xml")) break e.data;
    } else return error.MissingProjectXML;
    const root = try XML.parse(arena, doc);
    if (!root.is("Project")) return error.InvalidDAWproject;
    if (!eq(root.get("version"), "1.0")) return error.UnsupportedDAWproject;
    const structure = root.child("Structure") orelse return error.InvalidDAWproject;
    const s = try Session.blank(alloc, rate);
    result.session = s;
    s.out = try s.put(.out, Session.rows - 1, 0);
    result.summary = .{ .a = arena };
    var job = Job{ .a = arena, .s = s, .result = &result, .r = &result.summary, .installed = installed };
    for (entries) |e| try job.files.put(arena, e.name, e.data);
    try job.index(root);
    try Transport.input(s, root, job.r);
    try job.structure(structure, null);
    try job.channels();
    if (root.child("Arrangement")) |arr| {
        if (arr.child("Lanes")) |lanes| try job.lanes(lanes, null, null, false);
    }
    if (root.child("Scenes")) |scenes| {
        var index_scene: usize = 0;
        for (scenes.children.items) |scene| {
            if (!scene.is("Scene")) continue;
            if (index_scene >= Session.scenes) {
                try job.r.warn("Scene {d} exceeds the 16-scene grid and is skipped.", .{index_scene + 1});
            } else {
                if (scene.attr("name")) |name| {
                    var buf: [16]u8 = undefined;
                    const numbered = try std.fmt.bufPrint(&buf, "Scene {d}", .{index_scene + 1});
                    if (name.len > 0 and !eq(name, numbered)) try job.r.warn("Scene “{s}” opens as {s}.", .{ name, numbered });
                }
                try job.lanes(scene, null, index_scene, false);
            }
            index_scene += 1;
        }
    }
    for (job.rows.items) |row| {
        if (row.kind != .midi) continue;
        const kit = job.drums[row.idx] and !job.pitched[row.idx];
        _ = try s.load(row.idx, .{ .kind = if (kit) .drums else .reef }, null);
        if (!job.voiced[row.idx]) try job.r.warn("{s} · notes will play through {s}.", .{
            s.strips.items[row.idx].name.text(), if (kit) "Drum Station" else "the built-in Coral Reef synth",
        });
    }
    try result.summary.finish(true);
    return result;
}
pub fn deinit(in: *Import) void {
    if (in.session) |s| s.destroy();
    var iter = in.assets.valueIterator();
    while (iter.next()) |v| if (v.*.sound) |x| x.release();
    in.arena.deinit();
}
pub fn report(in: *const Import) Text {
    return in.summary.text;
}
pub fn take(in: *Import) !*Session {
    const folder = if (in.assets.count() > 0) try Media.library(in.io, in.arena.allocator()) else "";
    return in.takeIn(folder);
}
pub fn takeIn(in: *Import, folder: Text) !*Session {
    if (in.taken) return error.AlreadyImported;
    in.taken = true;
    const s = in.session.?;
    for (in.pending.items) |item| {
        if (item.asset.sound == null) item.asset.sound = try Media.load(in.io, s.engine.alloc, folder, item.asset.data);
        const sound = item.asset.sound.?;
        const sample = @round(item.seconds * sound.rate);
        if (sample < 0 or sample >= fl(sound.frames.len)) return error.InvalidAudioOffset;
        sound.refs += 1;
        const slot = try s.soundSlot(.one(.{ .sound = sound, .from = @intFromFloat(sample), .tempo = @intFromFloat(@round(std.math.clamp(item.bpm, 10, 999) * 100)) }));
        slot.body.sound.loop = item.loop;
        slot.body.sound.warp = item.warp;
        slot.body.sound.steps = steps(item.space.period);
        try place(s, slot, item.space);
    }
    for (in.plugs.items) |*p| try in.start(s, p);
    Timeline.tell(s);
    Timeline.publishLanes(s);
    Timeline.settleAll(s);
    s.show(.{ .strip = 0, .scene = 0 });
    for (s.strips.items, 0..) |*x, i| if (x.line.items.len > 0) {
        Timeline.choose(s, i);
        break;
    };
    s.balance();
    s.arm();
    try s.engine.publish(&s.patch);
    in.session = null;
    return s;
}
/// A plug-in that does not start leaves the built-in instrument where it is.
fn start(in: *Import, s: *Session, p: *const Plug) !void {
    const a = in.arena.allocator();
    const name = p.wanted.entry.name.text();
    const m = s.load(if (p.row == master_row) s.strips.items.len else p.row, .{ .plugin = p.wanted.entry }, null) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return in.trouble.print(a, " {s} · {s} did not start.", .{ p.title, name });
    };
    m.off.store(p.wanted.off and m.switches(), .monotonic);
    const x = m.state.plugin;
    if (p.wanted.state) |state| x.take(m, &x.face(), state) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        try in.trouble.print(a, " {s} · {s} did not take its settings.", .{ p.title, name });
    };
}
fn fl(n: anytype) f64 {
    return @floatFromInt(n);
}
fn steps(ticks: i64) u16 {
    return @intCast(@divFloor(ticks + Track.ticks_per_step - 1, Track.ticks_per_step));
}
fn rounded(v: f64) i64 {
    return @intFromFloat(@round(v));
}
fn place(s: *Session, slot: *Session.Slot, p: Space) !void {
    slot.name = p.name;
    if (p.scene) |scene| {
        const ptr = &s.strips.items[p.track].clips[scene];
        if (ptr.* != null) {
            s.discard(slot);
            return error.InvalidDAWproject;
        }
        ptr.* = slot;
        return;
    }
    defer s.discard(slot);
    const leaf = try Timeline.Leaf.create(s.engine.alloc, slot);
    errdefer leaf.release();
    try Timeline.lay(s.engine.alloc, &s.strips.items[p.track].line, .{ .id = Timeline.number(s), .at = p.at, .long = p.long, .from = p.offset, .leaf = leaf, .edges = p.edges }, s);
}
const Row = struct {
    node: *const Node,
    ch: ?*const Node,
    kind: Session.Kind,
    parent: ?Text,
    idx: usize = 0,
    send_levels: Automation.SendLevels = @splat(null),
};
const Job = struct {
    a: A,
    s: *Session,
    result: *Import,
    r: *Report,
    ids: std.StringHashMapUnmanaged(*const Node) = .empty,
    files: std.StringHashMapUnmanaged(Text) = .empty,
    rows: std.ArrayList(Row) = .empty,
    tracks: std.StringHashMapUnmanaged(usize) = .empty,
    channels_by_id: std.StringHashMapUnmanaged(usize) = .empty,
    master: Text = "",
    has_playable: bool = false,
    visited: usize = 0,
    drums: [Session.max_strips]bool = @splat(false),
    pitched: [Session.max_strips]bool = @splat(false),
    installed: ?Installed = null,
    state_room: usize = Archive.max_total,
    /// Tracks with an instrument of their own.
    voiced: [Session.max_strips]bool = @splat(false),
    last: [Session.max_strips]i64 = @splat(0),
    grid: [Session.max_strips][Session.scenes]bool = @splat(@splat(false)),

    fn index(j: *Job, x: *const Node) !void {
        if (x.attr("id")) |id| {
            if (id.len == 0 or id.len > 1024 or (try j.ids.getOrPut(j.a, id)).found_existing) return error.InvalidDAWproject;
            j.ids.getPtr(id).?.* = x;
        }
        for (x.children.items) |child| try j.index(child);
    }
    fn structure(j: *Job, root: *const Node, parent: ?Text) !void {
        for (root.children.items) |n| {
            if (!n.is("Track") and !(root.is("Structure") and n.is("Channel"))) continue;
            const ch = if (n.is("Channel")) n else n.child("Channel");
            const role = if (ch) |x| x.get("role") else "";
            if (eq(role, "master")) {
                if (ch) |x| {
                    j.master = x.get("id");
                    if (x.child("Volume")) |f| j.s.out.set(0, try j.gain(f, 100, "Master"));
                    if (x.child("Mute") != null and x.child("Mute").?.flag("value", false)) try j.r.warn("Master mute is not transferred.", .{});
                    try j.devices(x, "Master", master_row, .back, n.flag("loaded", true));
                }
                try j.structure(n, null);
                continue;
            }
            const content = n.get("contentType");
            const kind: Session.Kind = if (eq(role, "effect")) .back else if (eq(role, "submix") or n.child("Track") != null or eq(content, "tracks")) .group else if (std.mem.find(u8, content, "notes") != null) .midi else .audio;
            if (j.rows.items.len == Session.max_strips) return error.TooManyTracks;
            if (eq(role, "vca") or eq(content, "video")) try j.r.warn("{s} · unsupported {s} {s} becomes an empty audio track.", .{ n.get("name"), role, content });
            try j.rows.append(j.a, .{ .node = n, .kind = kind, .ch = ch, .parent = parent });
            try j.structure(n, if (ch) |x| x.attr("id") else parent);
        }
    }
    fn devices(j: *Job, ch: *const Node, title: Text, row: usize, kind: Session.Kind, loaded: bool) !void {
        const list = ch.child("Devices") orelse return;
        var inactive_instrument = false;
        for (list.children.items) |dev| {
            const name = dev.attr("deviceName") orelse dev.get("name");
            const foreign = dev.is("ClapPlugin") or dev.is("Vst3Plugin") or dev.is("AuPlugin");
            const known = if (j.installed) |x| x.all else &.{};
            const active = loaded and dev.flag("loaded", true);
            const found = if (foreign and active and known.len != 0) try Devices.find(j.a, dev, &j.files, known, &j.state_room) else null;
            const instrument = if (found) |p| p.entry.sort == .instrument else eq(dev.get("deviceRole"), "instrument");
            const off = if (dev.child("Enabled")) |x| !x.flag("value", true) else false;
            // Instruments cannot be bypassed in the native rack. Keep the
            // slot free for a later active instrument on the same track.
            if (!active or (instrument and off)) {
                inactive_instrument = inactive_instrument or instrument;
                try j.r.warn("{s} · “{s}” {s}.", .{ title, name, if (active) "is bypassed and stays in the source file" else "stays unloaded" });
                continue;
            }
            const wanted = found orelse {
                const why: Text = if (!foreign) "" else if (j.installed == null) " Import it with the File menu to load installed plug-ins." else if (j.installed.?.looking) " Symbiosis is still looking through your plug-ins. Try again in a minute." else " The plug-in is not installed here.";
                try j.r.warn("{s} · {s} “{s}” and its state stay in the source file.{s}", .{ title, dev.name, name, why });
                continue;
            };
            const fits = switch (wanted.entry.sort) {
                .effect => true,
                .player => kind == .midi,
                .instrument => kind == .midi and !j.voiced[row],
            };
            if (!fits) {
                try j.r.warn("{s} · {s} “{s}” has no place on this track and stays in the source file.", .{ title, dev.name, name });
                continue;
            }
            if (wanted.entry.sort == .instrument) j.voiced[row] = true;
            try j.result.plugs.append(j.a, .{ .row = row, .wanted = wanted, .title = try j.a.dupe(u8, title) });
            const shown = wanted.entry.name.text();
            if (wanted.state == null) try j.r.warn("{s} · {s} opens with its own defaults. The file has no state that it can read.", .{ title, shown }) else try j.r.note("{s} · {s} loads with its saved state.", .{ title, shown });
        }
        if (loaded and inactive_instrument and kind == .midi and !j.voiced[row]) {
            j.s.strips.items[row].channel.set(2, 1);
            try j.r.warn("{s} · no active instrument remains. The track opens muted.", .{title});
        }
    }
    fn gain(j: *Job, f: *const Node, max: i32, title: Text) !i32 {
        const v = try f.num("value", 1);
        const linear = if (eq(f.get("unit"), "decibel")) @exp2(std.math.clamp(v, -160, 60) / 6.020599913) else if (eq(f.get("unit"), "percent")) v / 100 else v;
        if (linear < 0 or linear * 100 > fl(max) + 0.000001) try j.r.warn("{s} · gain is outside the channel range and will be clamped.", .{title});
        return @intFromFloat(@round(std.math.clamp(100 * linear, 0, fl(max))));
    }
    fn channels(j: *Job) !void {
        const s = j.s;
        // Audio returns always follow playable tracks in Symbiosis.
        for ([_]bool{ false, true }) |returns| for (j.rows.items, 0..) |*row, k| {
            if ((row.kind == .back) != returns) continue;
            const i = try s.addTrack(row.kind);
            row.idx = i;
            if (row.node.attr("id")) |id| try j.tracks.put(j.a, id, k);
            if (row.ch) |ch| if (ch.attr("id")) |id| try j.channels_by_id.put(j.a, id, i);
            const title = row.node.attr("name") orelse "Track";
            s.strips.items[i].name = .from(title);
            if (title.len > Label.room) try j.r.warn("Track {d} · name shortened to 96 bytes.", .{i + 1});
            if (row.kind.plays()) j.has_playable = true;
            j.r.tracks += 1;
            if (row.ch) |ch| {
                const m = s.strips.items[i].channel;
                if (ch.child("Volume")) |f| m.set(0, try j.gain(f, 125, title));
                if (ch.child("Pan")) |f| {
                    const unit = f.get("unit");
                    const pan = if (eq(unit, "linear")) try f.num("value", 0) else if (eq(unit, "percent")) try f.num("value", 50) / 50 - 1 else try f.num("value", 0.5) * 2 - 1;
                    if (@abs(pan) > 1) try j.r.warn("{s} · pan is outside the channel range and will be clamped.", .{title});
                    m.set(1, @intFromFloat(@round(std.math.clamp(pan, -1, 1) * 100)));
                }
                if (ch.child("Mute")) |f| m.set(2, @intFromBool(f.flag("value", false)));
                m.set(3, @intFromBool(ch.flag("solo", false)));
                try j.devices(ch, title, i, row.kind, row.node.flag("loaded", true));
            }
            if (!row.node.flag("loaded", true)) {
                s.strips.items[i].channel.set(2, 1);
                try j.r.warn("{s} · unloaded track opens muted.", .{title});
            }
        };
        if (!j.has_playable) return error.NoPlayableTracks;
        for (j.rows.items) |*row| {
            const ch = row.ch orelse continue;
            const name = row.node.get("name");
            const x = &s.strips.items[row.idx];
            var used: [Module.sends]bool = @splat(false);
            if (ch.child("Sends")) |sends| for (sends.children.items) |send| {
                if (send.child("Enable")) |on| if (!on.flag("value", true)) {
                    try j.r.warn("{s} · disabled send to {s} is omitted.", .{ name, send.get("destination") });
                    continue;
                };
                if (send.child("Pan") != null) try j.r.warn("{s} · send to {s} follows track pan.", .{ name, send.get("destination") });
                const dest = j.channels_by_id.get(send.get("destination"));
                if (dest == null or s.strips.items[dest.?].sort() != .back or row.kind == .back) {
                    try j.r.warn("{s} · unsupported send to {s} is omitted.", .{ name, send.get("destination") });
                    continue;
                }
                const slot = s.strips.items[dest.?].send;
                if (used[slot]) return error.InvalidDAWproject;
                used[slot] = true;
                if (send.child("Volume")) |f| {
                    row.send_levels[slot] = f;
                    x.channel.set(Module.Strip.sendIndex(slot), try j.gain(f, 100, name));
                }
                x.channel.set(Module.Strip.tapIndex(slot), @intFromBool(eq(send.get("type"), "pre")));
            };
            const dest = ch.attr("destination") orelse row.parent orelse continue;
            if (eq(dest, j.master)) continue;
            if (j.channels_by_id.get(dest)) |k| {
                const group = &s.strips.items[k];
                if (group.group and row.kind.plays() and k < row.idx and (k + 1 == row.idx or s.strips.items[row.idx - 1].leader == group.module.id)) {
                    for (s.patch.cables.items) |wire| if (wire.from == x.channel.id and wire.output == 0 and wire.to == s.out.id) {
                        s.patch.disconnect(wire);
                        break;
                    };
                    try s.patch.connect(x.channel, 0, group.channel, 0);
                    x.leader = group.module.id;
                    continue;
                }
            }
            try j.r.warn("{s} · routing to {s} becomes a direct master output.", .{ name, dest });
        }
    }

    fn lanes(j: *Job, container: *const Node, owner: ?usize, scene: ?usize, in_seconds: bool) anyerror!void {
        const who = if (container.attr("track")) |id| j.tracks.get(id) else owner;
        const seconds = if (container.attr("timeUnit")) |u| eq(u, "seconds") else in_seconds;
        for (container.children.items) |child| {
            if (child.is("Lanes") or child.is("ClipSlot") or child.is("Clips")) {
                try j.lanes(child, who, scene, seconds);
            } else if (child.is("Clip") or child.is("Points")) {
                const k = who orelse {
                    try j.r.warn("{s} without a matching track is omitted.", .{child.name});
                    continue;
                };
                const row = j.rows.items[k];
                if (child.is("Points")) {
                    if (row.ch) |ch| try Automation.inputRouted(j.s, row.idx, ch, &row.send_levels, child, seconds, j.r) else try j.r.warn("Track {d} · automation lacks a channel.", .{row.idx + 1});
                } else try j.clip(child, row, scene, seconds, 0, null, 0);
            } else try j.r.warn("{s} in {s} is omitted.", .{ child.name, container.name });
        }
    }
    fn ticks(j: *Job, value: f64, seconds: bool, begin: i64) !i64 {
        const d = if (seconds) j.s.engine.course().later(fl(begin), value) - fl(begin) else value * 960;
        if (!std.math.isFinite(d) or @abs(d) > Timeline.longest) return error.ProjectTooLarge;
        return rounded(d);
    }
    fn clip(j: *Job, c: *const Node, row: Row, scene: ?usize, sec: bool, origin: i64, parent: ?Space, depth: usize) anyerror!void {
        // Referenced containers may expand the same subtree many times.
        j.visited += 1;
        if (depth > 8 or j.visited > 4 * Timeline.most or j.r.clips >= @min(Timeline.most, (512 << 20) / @sizeOf(Session.Slot))) return error.ProjectTooLarge;
        const i = row.idx;
        const id = c.attr("name") orelse row.node.get("name");
        if (!c.flag("enable", true) or !row.kind.plays()) {
            try j.r.warn("Track {d} · disabled or unplayable clip “{s}” is skipped.", .{ i + 1, id });
            return;
        }
        const source = if (c.attr("reference")) |ref| j.ids.get(ref) orelse {
            try j.r.warn("Track {d} · missing clip reference {s}.", .{ i + 1, ref });
            return;
        } else c;
        const at = origin + try j.ticks(try c.num("time", 0), sec, origin);
        // A Clip can reference any timeline by id, or enclose parallel
        // lanes (typically notes plus expression or parameter curves).
        const parallel = if (source.is("Lanes")) source else source.child("Lanes");
        const body = parallel orelse source;
        const content_unit = if (parallel) |l| l.attr("timeUnit") orelse c.attr("contentTimeUnit") else c.attr("contentTimeUnit");
        const content_seconds = if (content_unit) |u| eq(u, "seconds") else sec;
        if (parallel) |l| if (l.children.items.len > 1)
            try j.r.warn("Track {d} · “{s}” has parallel lanes. Only one clip source transfers.", .{ i + 1, id });
        const play = try c.num("playStart", 0);
        const loop = try c.num("loopEnd", 0);
        const loop_start = try c.num("loopStart", 0);
        const stop = try c.num("playStop", loop);
        if (loop_start != 0 and !content_seconds) try j.r.warn("Track {d} · “{s}” uses a partial loop. The whole clip will loop.", .{ i + 1, id });
        const raw = (if (body.is("Audio")) body else body.child("Audio"));
        const warped = if (body.is("Warps")) body else body.child("Warps");
        const media = if (warped) |x| x.child("Audio") else raw;
        const notes = if (body.is("Notes")) body else body.child("Notes");
        const len: i64 = if (c.attr("duration") != null) try j.ticks(try c.num("duration", 0), sec, at) else if (stop > play) try j.ticks(stop - play, content_seconds, at) else if (media) |m| try j.ticks(try m.num("duration", 0), true, at) else if (parent) |p| p.long else if (scene != null) Timeline.bar else 0;
        if (at < 0 or at >= Timeline.longest or len < Timeline.shortest or len > Timeline.longest - at or play < 0) {
            try j.r.warn("Track {d} · “{s}” at tick {d} is outside the timeline or shorter than 120 ticks and is skipped.", .{ i + 1, id, at });
            return;
        }
        // For unwarped sound, the file offset and timeline trim are distinct.
        // Walk backwards from the block start so a tempo ramp is inverted
        // over the same interval used to write playStart.
        const raw_loop = raw != null and content_seconds and loop_start >= 0 and play >= loop_start and play < loop;
        if (raw != null and content_seconds and loop > loop_start and !raw_loop)
            try j.r.warn("Track {d} · “{s}” begins outside the loop. Playback repeats from its start.", .{ i + 1, id });
        const offset = if (raw_loop) -try j.ticks(loop_start - play, true, at) else if (media != null and content_seconds) 0 else try j.ticks(play, content_seconds, at);
        const period = if (loop > loop_start) try j.ticks(loop - loop_start, content_seconds, at - offset) else len + offset;
        if (period <= 0) return error.InvalidDAWproject;
        const fade_seconds = if (c.attr("fadeTimeUnit")) |u| eq(u, "seconds") else sec;
        const up = try j.ticks(try c.num("fadeInTime", 0), fade_seconds, at);
        const down = try j.ticks(try c.num("fadeOutTime", 0), fade_seconds, at);
        const edges = Timeline.Edges{ .up = std.math.clamp(up, 0, len), .down = std.math.clamp(down, 0, len - std.math.clamp(up, 0, len)) };
        var p = Space{ .track = i, .scene = scene, .at = at, .long = len, .offset = offset, .period = period, .edges = edges, .name = .from(c.get("name")) };
        if (parent) |outer| {
            if (p.name.len == 0) p.name = outer.name;
            if (p.at == outer.at and !p.edges.any()) p.edges = outer.edges;
            if (p.at >= outer.at + outer.long) return;
            p.long = @min(p.long, outer.at + outer.long - p.at);
            if (p.long < Timeline.shortest) return;
            p.edges = p.edges.slice(true, true, p.long);
        }
        if (if (body.is("Clips")) body else body.child("Clips")) |nested| {
            if (loop > 0 and len > period) try j.r.warn("Track {d} · “{s}” contains nested loops. Only the first pass transfers.", .{ i + 1, id });
            for (nested.children.items) |inner| if (inner.is("Clip")) try j.clip(inner, row, scene, if (nested.attr("timeUnit")) |u| eq(u, "seconds") else content_seconds, at - offset, p, depth + 1);
            return;
        }
        if (notes == null and media == null) {
            try j.r.warn("Track {d} · “{s}” has unsupported or empty clip content.", .{ i + 1, id });
            return;
        }
        if (scene) |k| if (j.grid[i][k]) {
            try j.r.warn("Track {d} · only the first clip in scene {d} is kept.", .{ i + 1, k + 1 });
            return;
        };
        if ((notes != null and row.kind != .midi) or (media != null and row.kind != .audio)) {
            try j.r.warn("Track {d} · “{s}” cannot combine audio and notes on this track. Skipping it.", .{ i + 1, id });
            return;
        }
        const max = if (notes != null) @as(i64, Track.Clip.max_steps) * Track.ticks_per_step else @as(i64, Tape.Clip.max_steps) * Track.ticks_per_step;
        if (p.period > max or p.offset >= max) return error.ClipTooLong;
        if (loop > loop_start and @mod(p.period, Track.ticks_per_step) != 0)
            try j.r.warn("Track {d} · “{s}” loop length rounds up to the next sixteenth note.", .{ i + 1, id });
        if (scene != null and p.offset != 0)
            try j.r.warn("Track {d} · “{s}” launches from the beginning in the scene grid.", .{ i + 1, id });
        if (scene == null and at < j.last[i]) try j.r.warn("Track {d} · overlapping or out-of-order clip at tick {d}. Later clips replace earlier material.", .{ i + 1, at });
        if (notes) |n| {
            if (edges.any()) try j.r.warn("Track {d} · MIDI fades at tick {d} are omitted.", .{ i + 1, at });
            p.edges = .{};
            try j.midi(n, p, content_seconds);
        } else {
            const m = media.?;
            const ref = m.child("File") orelse return error.InvalidDAWproject;
            const path = ref.get("path");
            if (ref.flag("external", false) or !j.files.contains(path)) {
                try j.r.warn("Track {d} · external or missing audio “{s}” is skipped. Embed it in the source DAW to include it.", .{ i + 1, path });
                return;
            }
            const data = j.files.get(path).?;
            if (!Media.supports(data)) {
                try j.r.warn("Track {d} · unsupported audio “{s}” is skipped.", .{ i + 1, path });
                return;
            }
            const asset = j.result.assets.get(path) orelse blk: {
                const new = try j.a.create(Asset);
                new.* = .{ .data = data };
                try j.result.assets.put(j.a, path, new);
                j.r.files += 1;
                break :blk new;
            };
            var audio = Pending{ .space = p, .asset = asset, .seconds = if (raw_loop) loop_start else if (content_seconds) play else 0, .bpm = j.s.engine.course().at(fl(at)), .warp = .off, .loop = loop > loop_start };
            if (warped) |map| {
                var count: usize = 0;
                var first_time: f64 = 0;
                var first_offset: f64 = 0;
                var last_time: f64 = 0;
                var last_offset: f64 = 0;
                for (map.children.items) |point| if (point.is("Warp")) {
                    last_time = try point.num("time", 0);
                    last_offset = try point.num("contentTime", 0);
                    if (count == 0) {
                        first_time = last_time;
                        first_offset = last_offset;
                    }
                    count += 1;
                };
                if (count >= 2 and last_time > first_time and last_offset > first_offset and eq(map.get("contentTimeUnit"), "seconds") and !eq(map.get("timeUnit"), "seconds")) {
                    const speed = (last_time - first_time) * 60 / (last_offset - first_offset);
                    if (!std.math.isFinite(speed) or speed < 10 or speed > 999) return error.InvalidDAWproject;
                    audio.bpm = speed;
                    audio.seconds = @max(0, first_offset - first_time * 60 / speed);
                    audio.warp = if (eq(m.get("algorithm"), "repitch")) .repitch else .beats;
                    if (count > 2) try j.r.warn("Track {d} · {s} uses the first and last warp markers. Intermediate pins are omitted.", .{ i + 1, path });
                } else try j.r.warn("Track {d} · {s} has an unsupported warp map and will play at source speed.", .{ i + 1, path });
            } else if (!content_seconds and offset > 0) {
                audio.seconds = j.s.engine.course().seconds(fl(at), fl(at + offset));
                audio.space.offset = 0;
            }
            try j.result.pending.append(j.a, audio);
        }
        if (scene) |k| j.grid[i][k] = true else j.last[i] = @max(j.last[i], at + p.long);
        j.r.clips += 1;
    }
    fn midi(j: *Job, n: *const Node, p: Space, sec: bool) !void {
        const slot = try j.s.blankSlot(p.track);
        var owned = true;
        defer if (owned) j.s.discard(slot);
        const c = &slot.body.notes.clip;
        c.silent = 0;
        c.steps = steps(p.period);
        c.meter = j.s.time.meters.at(p.at).meter;
        const seconds = if (n.attr("timeUnit")) |u| eq(u, "seconds") else sec;
        var details: usize = 0;
        var dropped: usize = 0;
        for (n.children.items) |note| {
            if (!note.is("Note")) continue;
            const tick = try j.ticks(try note.num("time", 0), seconds, p.at);
            const duration = try j.ticks(try note.num("duration", 0), seconds, p.at + tick);
            const key = try note.num("key", -1);
            const vel = try note.num("vel", 1);
            const channel = try note.num("channel", 0);
            if (tick < 0 or tick >= c.length() or duration <= 0 or key < 0 or key > 127 or @floor(key) != key or vel <= 0) {
                dropped += 1;
                continue;
            }
            if (channel == 9) j.drums[p.track] = true else j.pitched[p.track] = true;
            if ((channel > 3 and channel != 9) or channel < 0 or note.children.items.len > 0 or note.attr("rel") != null) details += 1;
            const lane: u2 = if (channel == 9) 3 else @intFromFloat(@mod(@floor(channel), 4));
            if (duration > Track.Clip.max_steps * Track.ticks_per_step) try j.r.warn("Track {d} · note at tick {d} shortened to the maximum length.", .{ p.track + 1, p.at + tick });
            if (!c.add(.{ .start = @intCast(tick), .length = @intCast(@min(duration, Track.Clip.max_steps * Track.ticks_per_step)), .lane = lane, .pitch = @intFromFloat(key), .velocity = @intFromFloat(std.math.clamp(@round(vel * 127), 1, 127)) })) return error.TooManyNotes;
            j.r.notes += 1;
        }
        if (dropped > 0) try j.r.warn("Track {d} at tick {d} · {d} invalid or out-of-range notes omitted.", .{ p.track + 1, p.at, dropped });
        if (details > 0) try j.r.warn("Track {d} at tick {d} · {d} notes map to four lanes without release velocity or note expressions.", .{ p.track + 1, p.at, details });
        owned = false;
        try place(j.s, slot, p);
    }
};
