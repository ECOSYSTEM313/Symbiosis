//! Shared file boundary for the Mac instrument panel and the offline CLI.
//! Workbench input is data only. Native engines only come from the build.
const std = @import("std");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
pub const work = @import("workbench.zig");
const Export = @import("export.zig");
const Alloc = std.mem.Allocator;
const Dir = std.Io.Dir;
const Str = []const u8;

pub fn explain(e: anyerror) Str {
    return work.explain(e) orelse switch (e) {
        error.PathAlreadyExists => "Choose a new destination. Existing files and source folders are protected.",
        error.Fm1NeedsDrums => "This slot has drum or sampler notes. Import the whole project for a Drum Station preview.",
        error.NoFm1Clip => "Select a MIDI clip on the instrument track.",
        error.NoFm1Device => "Choose a track with a single FM-1 instrument.",
        error.NoFm1Slot => "Make room for a new grid clip on this track.",
        error.Fm1EngineMismatch => "Load a Pulsar 8 for FM1 Open bass timbres. Other engines export source and note data.",
        error.Fm1TrackRange => "Use slot 1–8, a valid DAW track and a scene from 1–16.",
        error.Fm1WrongFile => "Choose .fm1 (project), .fm1t (bass timbre), or a Symbiosis song as indicated. Firmware images cannot be opened here.",
        error.Fm1Busy => "Stop recording and leave mix preview or frozen tracks first.",
        error.FileTooBig, error.StreamTooLong => "File exceeds the size of an FM1 Open project.",
        else => @errorName(e),
    };
}

pub fn patch(m: *const Module) work.Patch {
    std.debug.assert(m.state == .pocket);
    var p: work.Patch = .{ .voices = @intCast(m.get(8)), .values = undefined };
    for (&p.values, 0..) |*v, i| v.* = @intCast(m.get(i));
    return p;
}
fn put(m: *Module, p: work.Patch) void {
    for (p.values, 0..) |v, i| m.set(i, v);
    m.set(8, p.voices);
}
pub fn recognizes(file: Str) bool {
    return matches(file, ".fm1") or matches(file, ".fm1t");
}
fn matches(file: Str, suffix: Str) bool {
    return std.ascii.endsWithIgnoreCase(file, suffix);
}
pub fn read(io: std.Io, a: Alloc, file: Str) ![]u8 {
    if (!recognizes(file)) return error.Fm1WrongFile;
    return Dir.cwd().readFileAlloc(io, file, a, .limited(work.max_file + 1));
}

pub fn source(io: std.Io, a: Alloc, out: Str, m: *const Module) !void {
    if (m.state != .pocket) return error.NoFm1Device;
    const p = patch(m);
    const index = std.mem.findScalar(Module.Kind, &Module.Pocket.kinds, m.kind).?;
    return Export.stage(io, a, out, index, p.values, p.voices);
}

fn target(s: *const Session, i: usize) !*Module {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return error.Fm1TrackRange;
    var room: [Session.longest]u32 = undefined;
    var found: ?*Module = null;
    for (s.instrument(i, &room)) |id| {
        const m = s.patch.find(id) orelse continue;
        if (m.state != .pocket) continue;
        if (found != null) return error.NoFm1Device;
        found = m;
    }
    return found orelse error.NoFm1Device;
}

/// Templates retain all other tracks and preserve fields the native device does not expose.
pub fn timbre(m: *const Module, template: ?Str) ![work.timbre_size]u8 {
    if (m.kind != .fm1_pocket) return error.Fm1EngineMismatch;
    const p = patch(m);
    return work.encodePatch(p.values, p.voices, template);
}
pub fn sequence(s: *const Session, m: ?*const Module, spot: Session.Spot, index: u3, template: ?Str) !work.File {
    if (spot.strip >= s.strips.items.len or spot.scene >= Session.scenes) return error.Fm1TrackRange;
    const slot = s.at(spot) orelse return error.NoFm1Clip;
    if (slot.body != .notes) return error.NoFm1Clip;
    const v = if (m) |inst| if (inst.kind == .fm1_pocket) patch(inst) else null else null;
    const bpm: f64 = if (s.scene_settings[spot.scene].tempo) |tempo| tempo else s.engine.speed();
    var file = try work.writeTrack(template, index, &slot.body.notes.clip, @intFromFloat(@round(bpm)), if (v) |p| p.values else null);
    if (v) |p| {
        // A fresh chord automatically selects poly. A merge follows the
        // instrument's current mode, retaining all other preset fields.
        if (template != null or p.voices > 1) {
            const original = try work.extract(file.bytes(), index);
            const updated = try work.encodePatch(p.values, p.voices, &original);
            file = try work.replace(file.bytes(), index, &updated);
        }
    }
    return file;
}

/// A grid import always adds a clip in free space and retains the song tempo.
pub fn openInto(s: *Session, m: *Module, file: Str, bytes: Str, index: u3) !Str {
    const i = s.stripOf(m.id) orelse return error.NoFm1Device;
    if (m.state != .pocket or s.strips.items[i].sort() != .midi) return error.NoFm1Device;
    if (s.recording() or s.mix.preview or s.strips.items[i].under != 0) return error.Fm1Busy;
    if (matches(file, ".fm1t")) {
        if (m.kind != .fm1_pocket) return error.Fm1EngineMismatch;
        put(m, try work.decodePatch(bytes));
        return "Loaded eight bass knobs and mono/poly. Pulsar 8 is a separate synth.";
    }
    if (!matches(file, ".fm1")) return error.Fm1WrongFile;
    const scene = for (0..Session.scenes) |j| {
        const n = (s.open.scene + j) % Session.scenes;
        if (s.strips.items[i].clips[n] == null) break n;
    } else return error.NoFm1Slot;
    const slot = try s.blankSlot(i);
    errdefer s.discard(slot);
    const info = try fill(slot, bytes, index);
    if (info.source.pads().len != 0) return error.Fm1NeedsDrums;
    const got_bass = info.values != null and m.kind == .fm1_pocket;
    if (got_bass) put(m, .{ .values = info.values.?, .voices = info.voices });
    s.strips.items[i].clips[scene] = slot;
    s.show(.{ .strip = i, .scene = scene });
    s.commit();
    return if (got_bass) "Added a clip and mapped the bass timbre. Song tempo unchanged." else "Added a clip. The existing instrument and tempo stay in place.";
}

fn fill(slot: *Session.Slot, data: Str, index: u3) !work.TrackInfo {
    const c = &slot.body.notes.clip;
    const id = c.id;
    const info = try work.readTrack(data, index, c);
    c.id = id;
    c.silent = 0;
    var buf: [32]u8 = undefined;
    slot.name = .from(try std.fmt.bufPrint(&buf, "FM-1 {d} {t}", .{ @as(u8, index) + 1, info.source }));
    return info;
}

fn new(a: Alloc, rate: f64) !*Session {
    const s = try Session.blank(a, rate);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    return s;
}
fn add(s: *Session, kind: Module.Kind) !*Module {
    const i = try s.addTrack(.midi);
    const m = try s.load(i, .{ .kind = kind }, null);
    // Keep grid headers readable even with the hardware stack arrow open.
    // Device and bank titles still include the engine family.
    const family = "Felucca ";
    const title = m.title();
    s.strips.items[i].name = .from(if (std.mem.startsWith(u8, title, family)) title[family.len..] else title);
    try s.newClip(.{ .strip = i, .scene = 0 });
    if (m.state == .pocket and i < s.surface.banks.len) {
        const bank = &s.surface.banks[i];
        bank.name = .from(m.title());
        for (&bank.slots, 0..) |*slot, k| {
            if (slot.bind(s, m.id, k)) slot.name = .from(m.about.params[k].name);
        }
    }
    return m;
}
fn finish(s: *Session) void {
    s.show(.{ .strip = 0, .scene = 0 });
    s.arm();
    s.commit();
    s.balance();
}
pub fn starter(a: Alloc) !*Session {
    const s = try new(a, 44100);
    errdefer s.destroy();
    for (Module.Pocket.kinds) |kind| _ = try add(s, kind);
    finish(s);
    return s;
}

pub fn fromFile(a: Alloc, rate: f64, file: Str, bytes: Str, only: ?u3) !*Session {
    const s = try new(a, rate);
    errdefer s.destroy();
    if (matches(file, ".fm1t")) {
        const p = try work.decodePatch(bytes);
        put(try add(s, .fm1_pocket), p);
    } else if (matches(file, ".fm1")) {
        for (0..8) |k| {
            const index: u3 = @intCast(k);
            if (only != null and index != only.?) continue;
            const preset = try work.extract(bytes, index);
            const source_type: work.Source = @fromBackingInt(@intCast(preset[16]));
            const m = try add(s, switch (source_type) {
                .bass => .fm1_pocket,
                .drums, .sampler => .drums,
                .fm => .fm1_phase,
                .pluck => .fm1_trio,
                .psg => .fm1_lofi,
            });
            // Cowbell is the only factory drum key beyond the first bank.
            if (source_type == .drums) try s.setPad(m.id, 56 - 36, .stone_temple);
            const i = s.strips.items.len - 1;
            const x = s.strips.items[i].clips[0].?;
            const info = try fill(x, bytes, index);
            if (info.values) |v| put(m, .{ .values = v, .voices = info.voices });
            s.engine.tempo.store(@floatFromInt(info.tempo), .monotonic);
            s.strips.items[i].name = x.name;
            s.strips.items[i].launched = 0;
            s.hand(i, x);
            if (info.muted) s.strips.items[i].channel.set(2, 1);
            if (info.solo) s.strips.items[i].channel.set(3, 1);
        }
    } else return error.Fm1WrongFile;
    finish(s);
    return s;
}

fn oneBased(comptime T: type, arg: Str, maximum: usize) !T {
    const n = std.fmt.parseInt(usize, arg, 10) catch return error.Fm1TrackRange;
    if (n == 0 or n > maximum) return error.Fm1TrackRange;
    return @intCast(n - 1);
}
pub fn create(io: std.Io, path: Str, bytes: Str) !void {
    const cwd = Dir.cwd();
    const f = try cwd.createFile(io, path, .{ .exclusive = true });
    errdefer cwd.deleteFile(io, path) catch {};
    defer f.close(io);
    try f.writeStreamingAll(io, bytes);
    try f.sync(io);
}
pub const help =
    \\Symbiosis fm1 starter NEW.symbiosis
    \\Symbiosis fm1 import INPUT.fm1[t] NEW.symbiosis [SLOT]
    \\Symbiosis fm1 source SONG.symbiosis NEW_FOLDER [TRACK]
    \\Symbiosis fm1 export SONG.symbiosis NEW.fm1[t] [TRACK [SCENE [SLOT [TEMPLATE]]]]
    \\Symbiosis fm1 extract INPUT.fm1 NEW.fm1t SLOT
    \\Symbiosis fm1 replace INPUT.fm1 NEW.fm1 SLOT INPUT.fm1t
    \\Numbers start at 1. Existing files are never overwritten by the CLI.
    \\
;
pub fn run(io: std.Io, a: Alloc, args: []const Str) !void {
    if (args.len < 2) return error.InvalidArgument;
    const cmd = std.meta.stringToEnum(enum { starter, import, source, @"export", extract, replace }, args[0]) orelse return error.InvalidArgument;
    const out = args[@min(args.len - 1, 2)];
    switch (cmd) {
        .starter, .import => {
            if ((cmd == .starter and args.len != 2) or (cmd == .import and (args.len < 3 or args.len > 4))) return error.InvalidArgument;
            if (!matches(out, ".symbiosis")) return error.Fm1WrongFile;
            const s = if (cmd == .starter) try starter(a) else blk: {
                const input = try read(io, a, args[1]);
                defer a.free(input);
                break :blk try fromFile(a, 44100, args[1], input, if (args.len == 4) try oneBased(u3, args[3], 8) else null);
            };
            defer s.destroy();
            const song = try Project.write(a, s);
            defer a.free(song);
            try create(io, out, song);
        },
        .extract, .replace => {
            if (args.len != @as(usize, if (cmd == .extract) 4 else 5)) return error.InvalidArgument;
            const input = try read(io, a, args[1]);
            defer a.free(input);
            const slot = try oneBased(u3, args[3], 8);
            if (cmd == .extract) {
                if (!matches(out, ".fm1t")) return error.Fm1WrongFile;
                const raw = try work.extract(input, slot);
                try create(io, out, &raw);
            } else {
                if (!matches(out, ".fm1")) return error.Fm1WrongFile;
                const tone = try read(io, a, args[4]);
                defer a.free(tone);
                const updated = try work.replace(input, slot, tone);
                try create(io, out, updated.bytes());
            }
        },
        .source, .@"export" => {
            if (args.len < 3 or args.len > (if (cmd == .source) @as(usize, 4) else 7)) return error.InvalidArgument;
            if (!matches(args[1], ".symbiosis")) return error.Fm1WrongFile;
            const s = try Project.loadAsleep(io, a, 44100, args[1]);
            defer s.destroy();
            const i = if (args.len >= 4) try oneBased(usize, args[3], s.strips.items.len) else 0;
            if (cmd == .source) return source(io, a, out, try target(s, i));
            const scene = if (args.len >= 5) try oneBased(usize, args[4], Session.scenes) else 0;
            const slot = if (args.len >= 6) try oneBased(u3, args[5], 8) else 0;
            const base = if (args.len == 7) try read(io, a, args[6]) else null;
            defer if (base) |b| a.free(b);
            if (matches(out, ".fm1t")) {
                const raw = try timbre(try target(s, i), base);
                try create(io, out, &raw);
            } else if (matches(out, ".fm1")) {
                const device = target(s, i) catch null;
                const data = try sequence(s, device, .{ .strip = i, .scene = scene }, slot, base);
                try create(io, out, data.bytes());
            } else return error.Fm1WrongFile;
        },
    }
}

test "FM-1 project round trip preserves instrument knobs, MIDI notes and occupied slots" {
    const t = std.testing;
    const a = t.allocator;
    const s = try starter(a);
    defer s.destroy();
    const first = try target(s, 0);
    try t.expectEqualStrings("Analog", s.strips.items[1].name.text());
    first.set(0, 39);
    first.set(8, 4);
    s.scene_settings[0].tempo = 141;
    const old = s.slot().?.clip.id;
    try t.expect(s.slot().?.clip.add(.{ .pitch = 61, .start = 0, .velocity = 79, .length = Track.ticks_per_step / 2, .lane = 0 }));
    s.commit();
    const f = try sequence(s, first, s.open, 7, null);
    const loaded = try fromFile(a, 48000, "test.fm1", f.bytes(), null);
    defer loaded.destroy();
    try t.expectEqual(8, loaded.strips.items.len);
    try t.expectEqual(48000, loaded.engine.rate);
    try t.expectEqual(141, loaded.engine.tempo.load(.monotonic));
    try t.expectEqual(39, (try target(loaded, 7)).get(0));
    try t.expectEqual(4, (try target(loaded, 7)).get(8));
    first.set(8, 1);
    const merged = try sequence(s, first, s.open, 7, f.bytes());
    try t.expectEqual(1, (try work.decodePatch(&try work.extract(merged.bytes(), 7))).voices);
    first.set(8, 4);
    try t.expectEqual(61, loaded.strips.items[7].clips[0].?.body.notes.clip.notes()[0].pitch);
    const text = try Project.write(a, s);
    defer a.free(text);
    const copy = try Project.readAsleep(a, 48000, text);
    defer copy.destroy();
    for (Module.Pocket.kinds, 0..) |kind, i| {
        const m = try target(copy, i);
        try t.expectEqual(kind, m.kind);
        if (i < 4) for (&copy.surface.banks[i].slots) |*slot| try t.expect(slot.resolve(copy) == m);
    }
    try t.expectEqual(39, (try target(copy, 0)).get(0));
    first.set(0, 15);
    try t.expectError(error.BadFm1Header, openInto(s, first, "test.fm1", f.bytes()[0..13], 7));
    try t.expect(s.strips.items[0].clips[1] == null);
    try t.expectEqual(15, first.get(0));
    _ = try openInto(s, first, "test.fm1", f.bytes(), 7);
    try t.expectEqual(39, first.get(0));
    try t.expectEqual(1, s.open.scene);
    try t.expectEqual(old, s.strips.items[0].clips[0].?.id());
    try t.expect(s.slot().?.clip.id != old);
    try t.expectEqual(1, s.slot().?.clip.count);
    try t.expectError(error.Fm1EngineMismatch, timbre(try target(s, 3), null));
}

test "FM-1 drum preview supplies every pad and restores solo and mute" {
    const t = std.testing;
    const fmt = @import("workbench_format.zig");
    const s = try starter(t.allocator);
    defer s.destroy();
    var base = try sequence(s, null, s.open, 0, null);
    var p = base.data[fmt.header..base.len];
    @memset(p[fmt.presetAt(0)..fmt.presetAt(1)], 0);
    p[fmt.presetAt(0)] = @backingInt(work.Source.drums);
    @memset(p[fmt.cellAt(0, 0)..fmt.cellAt(1, 0)], 0);
    p[3834] = 2;
    p[3835] = 1;
    fmt.finish(base.data[0..base.len], "FM1P");
    const loaded = try fromFile(t.allocator, 44100, "kit.fm1", base.bytes(), null);
    defer loaded.destroy();
    try t.expectEqual(1, loaded.strips.items[0].channel.get(3));
    try t.expectEqual(1, loaded.strips.items[1].channel.get(2));
    for (loaded.patch.modules.items) |m| if (m.kind == .drums) {
        for (work.Source.drums.pads()) |key| try t.expect(loaded.patch.onPad(m.id, key - 36) != null);
        return;
    };
    return error.MissingDrumPreview;
}

test "FM-1 file bounds accept an exact tuned image and never overwrite a previous export" {
    const t = std.testing;
    const a = t.allocator;
    const io = t.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const input = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/test.fm1", .{tmp.sub_path});
    defer a.free(input);
    const raw: [work.max_file + 1]u8 = @splat(0);
    try create(io, input, raw[0..work.max_file]);
    try t.expectError(error.PathAlreadyExists, create(io, input, "bad"));
    const data = try read(io, a, input);
    defer a.free(data);
    try t.expectEqual(work.max_file, data.len);
    try tmp.dir.writeFile(io, .{ .sub_path = "test.fm1", .data = &raw });
    try t.expectError(error.StreamTooLong, read(io, a, input));
    try t.expectError(error.Fm1WrongFile, read(io, a, "firmware.fwsc"));
    const s = try starter(a);
    defer s.destroy();
    const folder = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/out", .{tmp.sub_path});
    defer a.free(folder);
    const m = try target(s, 5);
    m.set(0, 99);
    m.set(8, 3);
    try source(io, a, folder, m);
    try t.expectError(error.PathAlreadyExists, source(io, a, folder, m));
    const header = try tmp.dir.readFileAlloc(io, "out/sym_patch.h", a, .limited(1024));
    defer a.free(header);
    try t.expect(std.mem.find(u8, header, "SYM_FM1_PATCH {99,") != null);
    try t.expect(std.mem.find(u8, header, "SYM_FM1_VOICES 3") != null);
    try t.expect(std.mem.find(u8, header, "SYM_FM1_ENGINE 4") != null);
}
