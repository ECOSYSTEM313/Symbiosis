//! Writes drum tracks as a project for a standalone groovebox, the Behringer KICK: a
//! folder with one XML file and the sound of every pad as a WAV file.
//!
//! Everything here comes from what such a project file looks like, and none of it from
//! the program of its maker. Every pad is played once through our own rack, so it does
//! not matter whether a sampler or a synth is on it. Rows of the grid become sequences.
//! It was never opened on the box itself, which nobody here has.
const std = @import("std");
const drums = @import("drums");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Drum = @import("../rack/drum.zig");
const Track = @import("../rack/track.zig");
const sig = @import("../rack/signal.zig");
const Xml = @import("dawproject/xml.zig");
const Groovebox = @This();
const Clip = Track.Clip;

pub const extension = ".kickPrj";
/// Where the box keeps its projects. Its files name every sound by its whole path.
pub const home = "/home/Kick/projects";
/// Ticks of a sixteenth there. A quarter has 96.
const step = 24;
/// It loads this much of a sound for a pad and no more.
const longest = 5;
pub const rate = 48000;
const most_steps = 64 * 16;

pub const Report = struct {
    tracks: usize = 0,
    pads: usize = 0,
    sequences: usize = 0,
    notes: usize = 0,
    /// Sounds that go on for longer than the box plays.
    cut: usize = 0,
    /// Hits that begin inside their sound or run backwards, which it cannot tell.
    plain: usize = 0,
    /// Clips whose conditions do not come around within its longest sequence, or that
    /// have some for their first time only.
    rounds: usize = 0,
    /// The folder that was written.
    folder: [512]u8 = undefined,
    folder_len: usize = 0,

    pub fn path(r: *const Report) []const u8 {
        return r.folder[0..r.folder_len];
    }
    pub fn tell(r: *const Report, buf: []u8) []const u8 {
        var w = std.Io.Writer.fixed(buf);
        w.print("Wrote {d} pads and {d} sequences for the box.", .{ r.pads, r.sequences }) catch {};
        if (r.cut > 0) w.print(" {d} sounds end after {d} seconds.", .{ r.cut, longest }) catch {};
        if (r.plain > 0) w.print(" {d} hits lost their offset or direction.", .{r.plain}) catch {};
        if (r.rounds > 0) w.print(" {d} clips repeat sooner than here.", .{r.rounds}) catch {};
        return w.buffered();
    }
};

/// The drum rack that a track plays, if it has one.
pub fn rackOf(s: *const Session, i: usize) ?*const Module {
    if (s.strips.items[i].sort() != .midi) return null;
    var room: [Session.longest]u32 = undefined;
    for (s.instrument(i, &room)) |id| if (s.patch.find(id)) |m| {
        if (m.kind == .drums) return m;
    };
    return null;
}

/// One hit on one pad, through a rack of its own, with what the knobs of both say. The
/// song may go on meanwhile. Level and pan stay out of it, the box has them itself.
pub fn sound(alloc: std.mem.Allocator, rack: *const Module, from: *const Module) ![]sig.Pair {
    const m = try Module.create(alloc, .drums, 1, rate);
    defer m.release();
    m.offline = true;
    const voice = try Module.create(alloc, from.kind, 2, rate);
    defer voice.release();
    voice.offline = true;
    voice.parent = 1;
    voice.pad = from.pad;
    for (0..from.params.len) |i| voice.set(i, from.get(i));
    if (Session.sampler(from)) |w| if (w.latest) |own| {
        const x = try own.copy(alloc);
        errdefer x.destroy();
        if (w.pack.raw) |p| {
            const pack = try drums.Wolf16.Pack.create(alloc, p.zones);
            Session.sampler(voice).?.pack.store(pack, .release);
        }
        Session.sampler(voice).?.load(x);
    };
    const pad: usize = from.pad;
    m.set(Drum.control(Drum.level, pad), 100);
    for ([_]usize{ Drum.attack, Drum.sustain }) |base| m.set(Drum.control(base, pad), rack.get(Drum.control(base, pad)));
    // The exported one-shot carries the pad's sound. Leave its mixer settings to the box.
    for (0..Drum.slots * 2) |j| {
        const i = Drum.insert(pad, 0) + j;
        m.set(i, rack.get(i));
    }

    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    in.rewired = false;
    var pads: [Drum.pads]?*Module = @splat(null);
    pads[pad] = voice;
    in.pads = &pads;
    var notes = sig.Notes{};
    in.note_count = 1;
    in.notes[0] = &notes;
    const key: u7 = Drum.keyOf(@intCast(pad));
    _ = notes.push(.{ .frame = 0, .pitch = key, .lane = Track.drum_lane, .on = true, .velocity = 127, .drum = true });

    var out: std.ArrayList(sig.Pair) = .empty;
    errdefer out.deinit(alloc);
    // A key held for as long as anybody would hit a pad. Only gated sounds end with it.
    const lifted = rate / sig.block;
    for (0..longest * rate / sig.block) |i| {
        if (i == lifted) _ = notes.push(.{ .frame = 0, .pitch = key, .lane = Track.drum_lane, .on = false, .velocity = 0, .drum = true });
        m.state.drums.process(m, in, 0, sig.block);
        notes.clear();
        try out.appendSlice(alloc, &m.out[0].audio.data[0]);
        if (!voice.state.drum.awake) break;
    }
    // What is only the silence after a sound does not take room on the box.
    while (out.items.len > sig.block and @reduce(.Max, @abs(out.items[out.items.len - 1])) < 1e-5) out.items.len -= 1;
    const all = try out.toOwnedSlice(alloc);
    if (all.len >= longest * rate - sig.block) {
        const fade = rate / 50;
        for (all[all.len - fade ..], 0..) |*x, i| x.* *= sig.both(1 - @as(f32, @floatFromInt(i + 1)) / fade);
    }
    return all;
}

fn wav(alloc: std.mem.Allocator, x: []const sig.Pair, gain: f32) ![]u8 {
    const size = x.len * 6;
    const out = try alloc.alloc(u8, 44 + size);
    @memcpy(out[0..4], "RIFF");
    @memcpy(out[8..16], "WAVEfmt ");
    @memcpy(out[36..40], "data");
    for ([_][2]u32{ .{ 4, @intCast(36 + size) }, .{ 16, 16 }, .{ 20, 2 << 16 | 1 }, .{ 24, rate }, .{ 28, rate * 6 }, .{ 32, 24 << 16 | 6 }, .{ 40, @intCast(size) } }) |w| std.mem.writeInt(u32, out[w[0]..][0..4], w[1], .little);
    for (x, 0..) |p, i| for (@as([2]f32, p), 0..) |y, side| {
        const v: i24 = @intFromFloat(std.math.clamp(y * gain, -1, 1) * 8388607);
        std.mem.writeInt(i24, out[44 + 6 * i + 3 * side ..][0..3], v, .little);
    };
    return out;
}

/// Letters that every file system has, and that no program takes for something else.
fn plain(a: std.mem.Allocator, name: []const u8, otherwise: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (name) |c| {
        if (out.items.len == 40) break;
        const fine = std.ascii.isAlphanumeric(c) or c == '-' or c == '_';
        if (fine) try out.append(a, c) else if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') try out.append(a, ' ');
    }
    const said = std.mem.trim(u8, out.items, " ");
    return if (said.len > 0) said else otherwise;
}

/// How many times a clip has to go around before it is the same again.
fn rounds(c: *const Clip) struct { n: u32, whole: bool } {
    var n: u32 = 1;
    var whole = true;
    for (c.notes()) |x| {
        if (x.lane != Track.drum_lane) continue;
        const by: u32 = switch (x.condition) {
            0 => 1,
            1, 2 => 2,
            3, 4 => 2,
            5, 6, 7 => 3,
            8...11 => 4,
            else => 8,
        };
        if (x.condition == 1 or x.condition == 2) whole = false;
        n = std.math.lcm(n, by);
    }
    return .{ .n = n, .whole = whole };
}
fn sequenced(c: *const Clip) bool {
    return c.sequencer and c.silent & @as(u4, 1) << Track.drum_lane == 0 and c.pattern.count > Track.drum_lane;
}
fn scaled(ticks: i64) i64 {
    return @divFloor(ticks * step + Track.ticks_per_step / 2, Track.ticks_per_step);
}

const Hit = struct { at: i64, long: i64, pad: usize, velocity: u7, chance: u7 = 100, repeats: u32 = 1 };
fn sooner(_: void, a: Hit, b: Hit) bool {
    return a.at < b.at;
}
/// Everything that the drum lane of a clip plays while a sequence of so many steps goes on.
fn hits(a: std.mem.Allocator, rack: *const Module, c: *const Clip, steps: u32, lister: *Track.Lister, report: *Report) ![]Hit {
    var out: std.ArrayList(Hit) = .empty;
    const long = c.length();
    const end = @as(i64, steps) * Track.ticks_per_step;
    var pass: i64 = 0;
    while (pass * long < end) : (pass += 1) {
        const from = pass * long;
        for (c.notes()) |n| {
            if (n.lane != Track.drum_lane or n.start >= long or !n.eligible(pass) or n.chance == 0) continue;
            const at = from + n.start;
            if (at >= end) continue;
            if (pass == 0 and (n.offset != 0 or n.backwards)) report.plain += 1;
            const how = n.sounds();
            const hit = Hit{ .at = scaled(at), .long = @max(1, scaled(how.long)), .pad = Drum.padFor(rack, n.pitch), .velocity = how.loud, .chance = n.chance, .repeats = n.repeats };
            // The box divides a note by eight at most.
            if (n.repeats <= 8) try out.append(a, hit) else for (0..n.repeats) |i| {
                var part = hit;
                part.at = scaled(at + @divFloor(@as(i64, how.long) * @as(i64, @intCast(i)), n.repeats));
                part.long = @max(1, @divFloor(hit.long, n.repeats));
                part.repeats = 1;
                try out.append(a, part);
            }
        }
        if (sequenced(c)) for (lister.sequence(c, pass)) |x| {
            if (x.lane != Track.drum_lane or x.tick < from or x.tick >= from + long or x.tick >= end) continue;
            try out.append(a, .{ .at = scaled(x.tick), .long = @max(1, scaled(x.end - x.tick)), .pad = Drum.padFor(rack, x.pitch), .velocity = x.velocity });
        };
    }
    std.sort.block(Hit, out.items, {}, sooner);
    return out.items;
}

const Pad = struct { file: []const u8, sound: []sig.Pair };
const Kit = struct { strip: usize, rack: *const Module, name: []const u8, pads: [Drum.pads]?Pad = @splat(null) };

/// Makes a new folder `name` in `parent`, or `name 2` if there is one already.
pub fn write(io: std.Io, alloc: std.mem.Allocator, s: *const Session, parent: []const u8, name: []const u8) !Report {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var report = Report{};

    var kits: std.ArrayList(Kit) = .empty;
    var peak: f32 = 0;
    for (0..s.strips.items.len) |i| {
        const rack = rackOf(s, i) orelse continue;
        var room: [128]u8 = undefined;
        var kit = Kit{ .strip = i, .rack = rack, .name = try plain(a, s.called(i, room[0 .. @import("../rack/label.zig").room + 8]), "Drums") };
        var any = false;
        for (0..Drum.pads) |p| {
            const voice = s.patch.onPad(rack.id, @intCast(p)) orelse continue;
            if (voice.off.load(.monotonic)) continue;
            const x = try sound(alloc, rack, voice);
            defer alloc.free(x);
            var loud: f32 = 0;
            for (x) |y| loud = @max(loud, @reduce(.Max, @abs(y)));
            peak = @max(peak, loud);
            if (x.len >= longest * rate - sig.block) report.cut += 1;
            var title: [48]u8 = undefined;
            kit.pads[p] = .{
                .file = try std.fmt.allocPrint(a, "{d}-{d:0>2} {s}.wav", .{ kits.items.len + 1, p + 1, try plain(a, Drum.padTitle(voice, &title), "Sound") }),
                .sound = try a.dupe(sig.Pair, x),
            };
            report.pads += 1;
            any = true;
        }
        if (any) try kits.append(a, kit);
    }
    if (kits.items.len == 0) return error.NoDrumTrack;
    report.tracks = kits.items.len;

    // The text comes first. If it cannot be written, there is no half folder.
    const called = try plain(a, name, "Symbiosis");
    var folder: std.Io.Dir = undefined;
    var title: []const u8 = called;
    var base = try std.Io.Dir.cwd().openDir(io, parent, .{});
    defer base.close(io);
    for (2..100) |n| {
        base.createDir(io, title, .default_dir) catch |e| switch (e) {
            error.PathAlreadyExists => {
                title = try std.fmt.allocPrint(a, "{s} {d}", .{ called, n });
                continue;
            },
            else => return e,
        };
        break;
    } else return error.PathAlreadyExists;
    // Nobody else has written into it yet, so all of it is ours if something goes wrong.
    errdefer base.deleteTree(io, title) catch {};
    folder = try base.openDir(io, title, .{});
    defer folder.close(io);

    const text = try project(a, s, kits.items, title, &report);
    try folder.createDir(io, "Samples", .default_dir);
    // The same for all, so that the pads stay as loud to each other as they were.
    const gain = if (peak > 0.98) 0.98 / peak else 1;
    for (kits.items) |*kit| for (&kit.pads) |*pad| if (pad.*) |p| {
        const data = try wav(alloc, p.sound, gain);
        defer alloc.free(data);
        try folder.writeFile(io, .{ .sub_path = try std.fmt.allocPrint(a, "Samples/{s}", .{p.file}), .data = data });
    };
    try folder.writeFile(io, .{ .sub_path = try std.fmt.allocPrint(a, "{s}" ++ extension, .{title}), .data = text });
    const path = std.fmt.bufPrint(&report.folder, "{s}/{s}", .{ parent, title }) catch title;
    report.folder_len = if (path.ptr == &report.folder) path.len else 0;
    return report;
}

const Writer = struct {
    a: std.mem.Allocator,
    out: std.ArrayList(u8) = .empty,
    /// Numbers for whatever needs one. They begin with a letter and have eight signs.
    ids: u32 = 0,

    fn print(w: *Writer, comptime fmt: []const u8, args: anytype) !void {
        try w.out.print(w.a, fmt, args);
    }
    fn id(w: *Writer) ![]const u8 {
        w.ids += 1;
        return std.fmt.allocPrint(w.a, "S{d:0>7}", .{w.ids});
    }
};
fn project(a: std.mem.Allocator, s: *const Session, kits: []const Kit, title: []const u8, report: *Report) ![]const u8 {
    var w = Writer{ .a = a };
    const bpm = s.engine.speed();
    try w.print("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n\n<ROOT name=\"{s}\" manufacturer=\"Musictribe\" version=\"0.1\" bpm=\"{d:.2}\" length=\"4\" num=\"4\" den=\"4\" isMasterBPM=\"1\">\n  <BUSES/>\n", .{ title, bpm });
    try w.print("  <TEMPOS>\n    <TEMPO bpm=\"{d:.2}\" num=\"4\" den=\"4\"/>\n  </TEMPOS>\n", .{bpm});
    try w.print("  <FILEMANAGER id=\"{s}\">\n    <ASSETS>\n", .{try w.id()});
    for (kits) |*kit| for (kit.pads) |pad| if (pad) |p| {
        try w.print("      <FILE id=\"{s}\" path=\"" ++ home ++ "/{s}/Samples/{s}\"/>\n", .{ try w.id(), title, p.file });
    };
    try w.print("    </ASSETS>\n    <AUDIO/>\n    <EXPORTS/>\n  </FILEMANAGER>\n  <PROGRAMS>\n", .{});
    const programs = try a.alloc([]const u8, kits.len);
    for (kits, programs) |*kit, *program| {
        program.* = try w.id();
        // Zero is a program for drums. The first bank begins with note zero.
        try w.print("    <PROGRAM name=\"{s}\" type=\"0\" id=\"{s}\">\n      <CLIPS>\n", .{ kit.name, program.* });
        for (kit.pads, 0..) |pad, i| if (pad) |p| {
            const top: f32 = @floatFromInt(kit.rack.about.params[Drum.level].max);
            const get = struct {
                fn f(m: *const Module, base: usize, n: usize) f32 {
                    return @floatFromInt(m.nearest(Drum.control(base, n)));
                }
            }.f;
            const group = kit.rack.nearest(Drum.control(Drum.choke, i));
            try w.print("        <CLIP keyNote=\"{d}\" minNote=\"{d}\" maxNote=\"{d}\" gain=\"{d:.3}\" pan=\"{d:.2}\" muteGroup=\"{d}\" mute=\"{d}\" solo=\"{d}\">\n", .{
                i,                                              i,                                              i,
                get(kit.rack, Drum.level, i) / top,             get(kit.rack, Drum.side, i) / 100,              if (group == 0) @as(i32, -1) else group,
                @intFromBool(get(kit.rack, Drum.mute, i) != 0), @intFromBool(get(kit.rack, Drum.solo, i) != 0),
            });
            try w.print("          <LAYERS>\n            <LAYER source=\"" ++ home ++ "/{s}/Samples/{s}\" slice=\"0\"/>\n", .{ title, p.file });
            // It always has four, one above the other.
            try w.print("            <LAYER/>\n            <LAYER/>\n            <LAYER/>\n          </LAYERS>\n        </CLIP>\n", .{});
        };
        try w.print("      </CLIPS>\n    </PROGRAM>\n", .{});
    }
    try w.print("  </PROGRAMS>\n  <SEQUENCES>\n", .{});

    const lister = try a.create(Track.Lister);
    for (0..Session.scenes) |row| {
        var steps: u32 = 16;
        var any = false;
        for (kits) |*kit| if (s.at(.{ .strip = kit.strip, .scene = row })) |slot| if (slot.body == .notes) {
            any = true;
            const c = &slot.body.notes.clip;
            const around = rounds(c);
            const wants = std.math.lcm(steps, @as(u32, c.steps) * around.n);
            if (!around.whole or wants > most_steps) report.rounds += 1;
            steps = if (wants <= most_steps) wants else @min(most_steps, @max(steps, std.mem.alignForward(u32, c.steps, 16)));
        };
        if (!any) continue;
        const bars = steps / 16;
        report.sequences += 1;
        try w.print("    <SEQUENCE name=\"Row {d}\" id=\"{s}\" length=\"{d}\" isMasterBPM=\"1\" loop=\"1\" loopStart=\"0\" loopEnd=\"{d}\">\n      <TEMPOS>\n        <TEMPO bpm=\"{d:.2}\" num=\"4\" den=\"4\"/>\n      </TEMPOS>\n", .{ row + 1, try w.id(), bars, bars, bpm });
        for (kits, programs) |*kit, program| {
            const slot = s.at(.{ .strip = kit.strip, .scene = row }) orelse continue;
            if (slot.body != .notes) continue;
            try w.print("      <TRACK name=\"{s}\" id=\"{s}\" program=\"{s}\" length=\"{d}\" usingSequenceLength=\"1\">\n        <NOTELIST>\n", .{ kit.name, try w.id(), program, bars });
            lister.known = null;
            for (try hits(a, kit.rack, &slot.body.notes.clip, steps, lister, report), 1..) |h, n| {
                if (h.at >= @as(i64, steps) * step) continue;
                try w.print("          <NOTE id=\"{d}\" no=\"{d}\" velocity=\"{d}\" start=\"{d}\" length=\"{d}\" probability=\"{d}\" ratchet=\"{d}\"/>\n", .{ n, h.pad, h.velocity, h.at, h.long, h.chance, if (h.repeats > 1) h.repeats else 0 });
                report.notes += 1;
            }
            try w.print("        </NOTELIST>\n      </TRACK>\n", .{});
        }
        try w.print("    </SEQUENCE>\n", .{});
    }
    try w.print("  </SEQUENCES>\n</ROOT>\n", .{});
    return w.out.items;
}

pub fn explain(e: anyerror) [:0]const u8 {
    return switch (e) {
        error.NoDrumTrack => "No track has a drum rack with sounds on its pads.",
        error.PathAlreadyExists => "There are too many folders with this name. Choose another place.",
        error.AccessDenied, error.PermissionDenied => "Nothing may be written there.",
        error.NoSpaceLeft => "There is no room left there.",
        else => "The project for the box could not be written.",
    };
}

test {
    _ = @import("groovebox_tests.zig");
}
