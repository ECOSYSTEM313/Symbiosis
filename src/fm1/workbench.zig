//! FM1 Open V14 Workbench files. A timbre maps just the eight shared knobs
//! of the bass engine. Pulsar 8 is a separate synth and will sound different.
//! Project exchange maps a selected row of played MIDI notes. Use the original
//! file as a template to keep the other instruments, locks, tuning and effects.
const std = @import("std");
const fmt = @import("workbench_format.zig");
const Track = @import("../rack/track.zig");
const Clip = Track.Clip;
const ticks = Track.ticks_per_step;
pub const Source = fmt.Source;
pub const max_file = fmt.header + fmt.tuned_size;
pub const timbre_size = fmt.header + fmt.preset_size;
pub const defaults = [8]u8{ 64, 64, 64, 64, 64, 0, 0, 21 };
pub const File = struct {
    data: [max_file]u8 = @splat(0),
    len: usize,
    pub fn bytes(self: *const File) []const u8 {
        return self.data[0..self.len];
    }
};
pub const TrackInfo = struct {
    tempo: u16,
    source: Source,
    name: [12]u8,
    values: ?[8]u8,
    /// Rack preview hint. Only bass has a switch between mono and poly.
    voices: u8,
    swing: u8,
    muted: bool,
    solo: bool,
};
pub const Patch = struct { values: [8]u8, voices: u8 };

pub fn explain(err: anyerror) ?[]const u8 {
    return switch (err) {
        error.BadFm1Header => "Expected an FM1 Open .fm1t timbre or .fm1 project of the right type, length and version.",
        error.BadFm1Checksum => "FM-1 checksum mismatch. Try a fresh backup.",
        error.BadFm1Data => "Invalid FM-1 parameter, step, chord or project setting.",
        error.Fm1IncompatiblePattern => "This timbre would change or erase pattern data. Use an empty row or a compatible engine.",
        error.Fm1IncompatibleLocks => "The original engine has parameter locks on this row. Clear those locks before changing engines.",
        error.NotFm1Bass => "Choose an FM1 Open 303 bass timbre or bass track for Pulsar 8.",
        error.InvalidFm1Control => "Pulsar 8 values must be in 0–127.",
        error.Fm1TempoRange => "Use a tempo of 30–300 BPM.",
        error.Fm1ClipLength => "Use 16, 32, 48 or 64 steps and keep notes inside the clip.",
        error.Fm1OffGrid => "Quantize note starts to sixteenths for FM-1.",
        error.Fm1StepConflict => "FM-1 needs one chord or drum hit group per step, with one velocity, chance and length.",
        error.Fm1UnsupportedNote => "Check the pad pitches and remove repeats, conditions, sample offsets and note expression.",
        error.Fm1ChordLimit => "FM-1 holds eight pitches per step and 16 shared chord shapes per project.",
        error.Fm1UnsupportedSequencer => "Convert the sequencer to played notes before exporting to FM-1.",
        else => null,
    };
}

const Preset = [fmt.preset_size]u8;
// Exclude tune, level, distortion mode and accent decay from edits.
const pots = [_]usize{ 0, 1, 2, 3, 4, 5, 8, 10 };
const wave = 5;
fn valuesOf(preset: *const Preset) [8]u8 {
    var values: [8]u8 = undefined;
    for (pots, &values) |offset, *v| v.* = preset[11 + offset];
    values[wave] *= 127;
    return values;
}
fn writeValues(preset: *Preset, values: [8]u8) !void {
    if (preset[0] != @backingInt(Source.bass)) return error.NotFm1Bass;
    for (values, pots) |v, offset| {
        if (v > 127) return error.InvalidFm1Control;
        const new: u8 = if (offset == wave) @intFromBool(v >= 64) else v;
        if (preset[11 + offset] != new) preset[3] = 1;
        preset[11 + offset] = new;
    }
    preset[2] = preset[11 + wave];
}
fn initBass(p: *Preset) void {
    p.* = @splat(0);
    p[0] = @backingInt(Source.bass);
    p[1] = 100;
    p[10] = 1; // mono
    p[17] = 64; // concert tuning
    p[18] = 96;
    p[20] = 1; // soft drive
    p[22] = 7;
    writeValues(p, defaults) catch unreachable;
}
pub fn decodePatch(bytes: []const u8) !Patch {
    const p = try fmt.read(bytes, "FM1T");
    if (p[0] != @backingInt(Source.bass)) return error.NotFm1Bass;
    return .{ .values = valuesOf(p[0..fmt.preset_size]), .voices = if (p[10] == 1) 1 else 4 };
}
pub fn decode(bytes: []const u8) ![8]u8 {
    return (try decodePatch(bytes)).values;
}
/// Preserve the original mono/poly switch when editing just the knobs.
pub fn encode(values: [8]u8, original: ?[]const u8) ![timbre_size]u8 {
    return encodeBass(values, null, original);
}
/// The FM1 Open bass engine has a mono switch and a fixed four-voice poly mode.
pub fn encodePatch(values: [8]u8, voices: u8, original: ?[]const u8) ![timbre_size]u8 {
    if (voices == 0 or voices > 8) return error.InvalidFm1Control;
    return encodeBass(values, voices, original);
}
fn encodeBass(values: [8]u8, voices: ?u8, original: ?[]const u8) ![timbre_size]u8 {
    var bytes: [timbre_size]u8 = undefined;
    const preset = bytes[fmt.header..];
    if (original) |src| @memcpy(preset, try fmt.read(src, "FM1T")) else initBass(preset);
    try writeValues(preset, values);
    if (voices) |count| {
        const mono = @intFromBool(count == 1);
        if (preset[10] != mono) preset[3] = 1;
        preset[10] = mono;
    }
    fmt.finish(&bytes, "FM1T");
    return bytes;
}

/// Workbench-compatible backup of any of the six engine types, including
/// controls not represented in the rack. Sample audio lives in a separate bank.
pub fn extract(bytes: []const u8, track: u3) ![timbre_size]u8 {
    const p = try fmt.read(bytes, "FM1P");
    var file: [timbre_size]u8 = undefined;
    @memcpy(file[fmt.header..], p[fmt.presetAt(track)..][0..fmt.preset_size]);
    fmt.finish(&file, "FM1T");
    return file;
}

fn copyProject(bytes: []const u8) !File {
    _ = try fmt.read(bytes, "FM1P");
    var result: File = .{ .len = bytes.len };
    @memcpy(result.data[0..bytes.len], bytes);
    return result;
}

/// The Workbench retains the destination's page count. Avoid its destructive
/// side effects on engine changes by refusing incompatible cells or locks.
pub fn replace(bytes: []const u8, track: u3, timbre: []const u8) !File {
    var file = try copyProject(bytes);
    const patch = try fmt.read(timbre, "FM1T");
    const p = file.data[fmt.header..file.len];
    const preset = p[fmt.presetAt(track)..][0..fmt.preset_size];
    const pages = preset[fmt.pages_at];
    if (preset[0] != patch[0]) {
        for (0..16) |i| {
            if (p[fmt.locks_at + 4 * i] == track) return error.Fm1IncompatibleLocks;
        }
        const old: Source = @fromBackingInt(@intCast(preset[0]));
        const new: Source = @fromBackingInt(@intCast(patch[0]));
        const from_pads = old.pads().len != 0;
        const to_pads = new.pads().len != 0;
        // Different pad maps can also change a pattern without erasing it.
        if (from_pads or to_pads) for (0..64) |s| {
            const cell = p[fmt.cellAt(track, s)..][0..4];
            if (cell[1] != 0 or cell[2] != 0 or cell[3] != 0) return error.Fm1IncompatiblePattern;
            if (from_pads != to_pads) cell[0] = if (to_pads) 0 else 60;
        };
    }
    @memcpy(preset, patch);
    preset[fmt.pages_at] = pages;
    fmt.finish(file.data[0..file.len], "FM1P");
    return file;
}

fn chance(bits: u3) u7 {
    return if (bits == 0) 100 else @intCast((@as(u16, bits) * 100 + 4) / 8);
}
fn duration(flags: u16) u32 {
    const g = (flags >> 5) & 15;
    return @as(u32, ticks / 16) * switch (g) {
        0 => @as(u16, 8),
        15 => 16,
        else => g,
    };
}
fn add(clip: *Clip, start: u32, pitch: u7, velocity: u7, length: u32, probability: u7, group: u3, lane: u2) usize {
    // 64 cells with at most eleven pads. Append in cell order.
    const i = clip.count;
    clip.played[i] = .{ .start = start, .pitch = pitch, .velocity = velocity, .length = length, .chance = probability, .chance_group = group, .lane = lane };
    clip.count += 1;
    return i;
}

/// Writes a fresh piano-roll clip only after checking the complete project.
/// Ties hold common pitches until a change, with a hard stop at the loop edge.
/// Microtuning, swing, locks and mix state stay in the original project.
pub fn readTrack(bytes: []const u8, track: u3, clip: *Clip) !TrackInfo {
    const p = try fmt.read(bytes, "FM1P");
    const preset = p[fmt.presetAt(track)..][0..fmt.preset_size];
    const source: Source = @fromBackingInt(@intCast(preset[0]));
    const pads = source.pads();
    const pages = preset[fmt.pages_at];
    clip.* = .{ .steps = if (pages == 0) 64 else 16 * pages, .sequencer = false };
    var held: [128]?usize = @splat(null);
    var groups: u3 = 0;
    for (0..clip.steps) |s| {
        const start: u32 = @intCast(s * ticks);
        const cell = p[fmt.cellAt(track, s)..][0..4];
        const flags = std.mem.readInt(u16, cell[2..4], .little);
        const velocity: u7 = @intCast(cell[1]);
        const id = flags & 31;
        const prob = chance(if (pads.len != 0) @intCast(cell[0] >> 4) else @truncate(flags >> 9));
        var group: u3 = 0;
        if (prob < 100 and (if (pads.len != 0) @popCount(flags) > 1 else id > 0) and groups < 7) {
            groups += 1;
            group = groups;
        }
        if (pads.len != 0) {
            for (pads, 0..) |pitch, i| if (flags & (@as(u16, 1) << @intCast(i)) != 0) {
                _ = add(clip, start, pitch, if (velocity == 0) 100 else velocity, ticks / 2, prob, group, Track.drum_lane);
            };
        } else if (velocity == 0) {
            for (held) |maybe| if (maybe) |i| {
                clip.played[i].length += ticks;
            };
        } else {
            var next: [128]?usize = @splat(null);
            const count = if (id == 0) 1 else p[fmt.chordAt(id)];
            const tie = flags & 0x1000 != 0;
            const len = if (tie) ticks else duration(flags);
            for (0..count) |n| {
                const pitch: u7 = @intCast(cell[0] + if (n == 0) @as(u8, 0) else p[fmt.chordAt(id) + n]);
                const index = held[pitch] orelse add(clip, start, pitch, velocity, len, prob, group, 0);
                clip.played[index].length = start + len - clip.played[index].start;
                if (tie) next[pitch] = index;
            }
            held = next;
        }
    }
    const mask = @as(u8, 1) << track;
    return .{
        .source = source,
        .values = if (source == .bass) valuesOf(preset) else null,
        .voices = if (source == .bass) (if (preset[10] == 1) @as(u8, 1) else 4) else 8,
        .name = p[fmt.name_at..][0..12].*,
        .tempo = std.mem.readInt(u16, p[fmt.tempo_at..][0..2], .little),
        .swing = p[fmt.seq_at + 1],
        .muted = p[3834] & mask != 0,
        .solo = p[3835] & mask != 0,
    };
}

fn blank(tempo: u16) !File {
    if (tempo < 30 or tempo > 300) return error.Fm1TempoRange;
    var file: File = .{ .len = fmt.header + fmt.v4_size };
    const p = file.data[fmt.header..][0..fmt.v4_size];
    std.mem.writeInt(u16, p[fmt.tempo_at..][0..2], tempo, .little);
    @memcpy(p[fmt.name_at..][0..12], "Symbiosis   ");
    p[3848..3852].* = .{ 64, 134, 32, 64 };
    p[fmt.seq_at] = 4;
    for (0..16) |i| p[fmt.locks_at + 4 * i] = 255;
    for (0..8) |t| {
        initBass(p[fmt.presetAt(t)..][0..fmt.preset_size]);
        p[fmt.v3_size + t * 2] = 66; // neutral arp, disabled
        for (0..64) |s| p[fmt.cellAt(t, s)] = 60;
    }
    return file;
}

// The sixteen chord slots are shared across all tracks, including inactive
// pages. Prefer a matching shape, then an empty slot, then an unused slot.
const Chords = struct {
    used: [16]bool = @splat(false),
    fn reserve(p: []const u8, track: u3, steps: usize) Chords {
        var self: Chords = .{};
        for (0..8) |t| {
            const source: Source = @fromBackingInt(@intCast(p[fmt.presetAt(t)]));
            if (source.pads().len != 0) continue;
            for (0..64) |s| {
                if (t == track and s < steps) continue;
                const id = p[fmt.cellAt(t, s) + 2] & 31;
                if (id != 0) self.used[id - 1] = true;
            }
        }
        return self;
    }
    fn find(self: *Chords, p: []u8, pitches: []const u7) !u16 {
        if (pitches.len == 1) return 0;
        var shape: [8]u8 = @splat(0);
        shape[0] = @intCast(pitches.len);
        for (pitches[1..], 1..) |pitch, i| shape[i] = pitch - pitches[0];
        var empty: ?usize = null;
        var spare: ?usize = null;
        for (1..17) |id| {
            const slot = p[fmt.chordAt(id)..][0..8];
            if (std.mem.eql(u8, slot, &shape)) {
                self.used[id - 1] = true;
                return @intCast(id);
            }
            if (slot[0] == 0 and empty == null) empty = id;
            if (!self.used[id - 1] and spare == null) spare = id;
        }
        const id = empty orelse spare orelse return error.Fm1ChordLimit;
        self.used[id - 1] = true;
        p[fmt.chordAt(id)..][0..8].* = shape;
        return @intCast(id);
    }
};

const Step = struct {
    velocity: u7 = 0,
    chance: u7 = 0,
    length: u32 = 0,
    pitches: [8]u7 = undefined,
    count: usize = 0,
    mask: u16 = 0,
    continuation: bool = false,

    fn put(self: *Step, pads: []const u7, pitch: u7, velocity: u7, prob: u7, length: u32, continuation: bool) !void {
        if (velocity == 0) return error.Fm1UnsupportedNote;
        if (self.velocity != 0 and (self.velocity != velocity or self.chance != prob or self.length != length or self.continuation != continuation))
            return error.Fm1StepConflict;
        self.velocity = velocity;
        self.chance = prob;
        self.length = length;
        self.continuation = continuation;
        if (pads.len != 0) {
            const index = std.mem.findScalar(u7, pads, pitch) orelse return error.Fm1UnsupportedNote;
            const mask = @as(u16, 1) << @intCast(index);
            if (self.mask & mask != 0) return error.Fm1StepConflict;
            self.mask |= mask;
        } else {
            if (self.count >= self.pitches.len) return error.Fm1ChordLimit;
            if (std.mem.findScalar(u7, self.pitches[0..self.count], pitch) != null) return error.Fm1StepConflict;
            self.pitches[self.count] = pitch;
            self.count += 1;
        }
    }

    fn write(self: *Step, p: []u8, at: usize, chords: *Chords, percussion: bool) !void {
        const cell = p[at..][0..4];
        const alt = cell[3] & 0x20;
        cell.* = .{ if (percussion) 0 else 60, self.velocity, 0, 0 };
        if (self.velocity == 0) return;
        // The hardware has one probability roll per step, in eighths.
        const prob: u8 = @intCast(std.math.clamp((@as(u16, self.chance) * 8 + 50) / 100, 1, 8) % 8);
        if (percussion) {
            cell[0] = prob << 4;
            std.mem.writeInt(u16, cell[2..4], self.mask, .little);
            return;
        }
        const pitches = self.pitches[0..self.count];
        std.mem.sort(u7, pitches, {}, std.sort.asc(u7));
        const shape = try chords.find(p, pitches);
        const tie = self.length > ticks;
        // Zero = half, 15 = full. Round the other gate fractions to 1/16 of one cell.
        const fraction = std.math.clamp((@as(u32, @min(self.length, ticks)) * 16 + ticks / 2) / ticks, 1, 16);
        const gate: u16 = if (fraction == 8) 0 else @intCast(@min(15, fraction));
        const flags = shape | (gate << 5) | (@as(u16, prob) << 9) | (@as(u16, @intFromBool(tie)) << 12);
        cell[0] = pitches[0];
        std.mem.writeInt(u16, cell[2..4], flags, .little);
        cell[3] |= alt;
    }
};

/// A base file preserves its original length, version, tempo, global settings,
/// locks, tuning block, other tracks and any steps after this clip. For an
/// existing non-bass row pass null for values. Do not silently change engines.
/// A new project defaults to eight empty bass rows with a single edited clip.
pub fn writeTrack(bytes: ?[]const u8, track: u3, clip: *const Clip, tempo: u16, values: ?[8]u8) !File {
    if (clip.steps == 0 or clip.steps > 64 or clip.steps % 16 != 0) return error.Fm1ClipLength;
    if (clip.sequencer) return error.Fm1UnsupportedSequencer;
    var file = if (bytes) |src| try copyProject(src) else try blank(tempo);
    const p = file.data[fmt.header..file.len];
    const preset = p[fmt.presetAt(track)..][0..fmt.preset_size];
    if (values) |v| try writeValues(preset, v);
    preset[fmt.pages_at] = @intCast((clip.steps / 16) % 4);
    const source: Source = @fromBackingInt(@intCast(preset[0]));
    const pads = source.pads();
    var steps: [64]Step = @splat(.{});
    for (clip.notes()) |note| {
        if (note.chance == 0) continue;
        if (note.condition != 0 or note.repeats != 1 or note.offset != 0 or note.backwards or note.expression.count > 0) return error.Fm1UnsupportedNote;
        if (note.start % ticks != 0) return error.Fm1OffGrid;
        const voicing = clip.voicing(note);
        if (@as(u64, note.start) + voicing.long > @as(u64, clip.steps) * ticks) return error.Fm1ClipLength;
        var at = note.start / ticks;
        var left = voicing.long;
        while (true) : (at += 1) {
            for (0..voicing.count()) |k| {
                const tone = voicing.tone(k);
                try steps[at].put(pads, tone.pitch, tone.velocity, note.chance, if (pads.len == 0) left else ticks / 2, left != voicing.long);
            }
            if (pads.len != 0 or left <= ticks) break;
            // Repeating the same pitch with a tie extends it. Probability
            // would be rolled afresh at the second step, changing the phrase.
            if (note.chance != 100) return error.Fm1StepConflict;
            left -= ticks;
        }
    }
    var chords = Chords.reserve(p, track, clip.steps);
    for (steps[0..clip.steps], 0..) |*step, s| {
        // The bass engine can play four voices in poly mode. File-level
        // chord shapes retain up to eight pitches if a user switches engines.
        if (bytes == null and step.count > 1) preset[10] = 0;
        try step.write(p, fmt.cellAt(track, s), &chords, pads.len > 0);
    }
    fmt.finish(file.data[0..file.len], "FM1P");
    return file;
}

test {
    _ = @import("workbench_tests.zig");
}
