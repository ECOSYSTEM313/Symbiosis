//! A Score is one prepared phrase plus the sections which repeat it. Compile
//! on the editor/state thread. The audio thread only reads fixed-size arrays.
const std = @import("std");
const music = @import("chrono");
const e = music.engines;
const orch = e.orchestration;
const cat = e.orchestration_catalog;
const im = e.imitation;
const Score = @This();
const Pattern = @import("pattern.zig");
const step = music.ticks_per_step;

pub const Mode = enum { preset, canon, study };
pub const Config = struct {
    mode: Mode = .preset,
    preset: e.presets.Preset = .dark_techno,
    motif: u8 = 0,
    ensemble: u8 = 0,
    species: e.counterpoint.Species = .first,
    axis: u8 = 2,
    fifths: i8 = 0,
    mirror: bool = false,
    answer: bool = true,
    // 0 = original form, 1 = one full phrase, remaining entries index the catalog.
    form: u8 = 0,
    delay: u8 = 2,
    transform: im.Transform = .inversion,
    speed: u8 = 1,
    seed: u16 = 313,

    pub fn nav(c: Config) e.navigation.Navigation {
        return .{ .axis = @intCast(c.axis), .fifth_index = c.fifths, .mirrored = c.mirror };
    }
    pub fn title(c: Config) []const u8 {
        return switch (c.mode) {
            .preset => @tagName(c.preset),
            .canon => e.motifs[c.motif].id,
            .study => switch (c.species) {
                .first => "First species",
                .second => "Second species",
                .third => "Third species",
            },
        };
    }
    pub fn formName(c: Config) []const u8 {
        return switch (c.form) {
            0 => "Preset form",
            1 => "One phrase",
            else => cat.forms[c.form - 2].name,
        };
    }
    pub fn bpm(c: Config) u16 {
        return if (c.mode == .preset) e.presets.get(c.preset).bpm else 100;
    }
};
const Note = packed struct(u64) { on: u24, off: u24, pitch: u7, velocity: u7, pad: u2 = 0 };
const Part = struct { instrument: u8 = 0, start: u16 = 0, end: u16 = 0, lane: u8 = 0 };
const Section = struct { end: u32 = 0, mask: u16 = 0, velocity: u8 = 100, pitch: [6]i8 = @splat(0), mirror_sum: [6]i16 = @splat(0) };
config: Config = .{},
can_mirror: bool = false,
phrase: u32 = 0,
duration: u32 = 0,
count: u8 = 0,
parts: [6]Part = @splat(.{}),
sections: [8]Section = @splat(.{}),
section_count: u8 = 0,
notes: [512]Note = @splat(.{ .on = 0, .off = 0, .pitch = 0, .velocity = 0 }),
total_notes: u32 = 0,
original_count: u8 = 0,
added: u8 = 0,

pub fn active(self: *const Score) bool {
    return self.duration != 0;
}
pub fn partFor(self: *const Score, lane: usize) ?usize {
    for (self.parts[0..self.count], 0..) |p, i| if (p.lane == lane) return i;
    return null;
}
pub fn owns(self: *const Score, lane: usize) bool {
    return self.active() and (lane < 4 or (lane >= self.original_count and lane < self.original_count + self.added));
}
pub fn instrument(self: *const Score, i: usize) orch.Instrument {
    return cat.instruments[self.parts[i].instrument];
}
pub fn steps(self: *const Score) i64 {
    return self.duration / step;
}

const all = [_]orch.Section{.{}};
/// Prepare the alternate register off-thread. Within a section the two
/// versions use opposite contours and one constant octave shift per part.
/// The lowest prime + highest reflected note therefore gives the pitch sum.
pub fn compile(c: Config) !Score {
    var result = try compilePhrase(c);
    if (c.mode == .study) return result;
    var alternate = c;
    alternate.mirror = !c.mirror;
    const other = compilePhrase(alternate) catch return result;
    for (result.parts[0..result.count], 0..) |part, i| {
        if (part.start == part.end or result.instrument(i).family == .drums) continue;
        const alt = other.parts[i];
        if (part.end - part.start != alt.end - alt.start) return result;
        var lo: i16 = 127;
        var hi: i16 = 0;
        for (result.notes[part.start..part.end]) |n| lo = @min(lo, n.pitch);
        for (other.notes[alt.start..alt.end]) |n| hi = @max(hi, n.pitch);
        for (result.sections[0..result.section_count], 0..) |*section, j|
            section.mirror_sum[i] = lo + hi + other.sections[j].pitch[i];
    }
    result.can_mirror = true;
    return result;
}

pub fn compilePhrase(c: Config) !Score {
    if (c.axis >= 12 or c.fifths < -6 or c.fifths > 6 or c.form >= cat.forms.len + 2 or c.ensemble >= cat.ensembles.len or c.motif >= e.motifs.len or c.delay == 0 or c.delay > 8 or c.speed > 2) return error.InvalidScore;
    var result = Score{ .config = c };
    const alloc = std.heap.page_allocator;
    switch (c.mode) {
        .preset => {
            var settings = e.presets.get(c.preset);
            settings.navigation = c.nav();
            settings.seed = c.seed;
            settings.answer_enabled = c.answer;
            const form = settings.sections;
            settings.sections = &all;
            const w = try alloc.create(e.composition.Workspace);
            defer alloc.destroy(w);
            const source = try e.composition.generate(settings, w);
            try result.prepare(source.notes, source.parts, source.phrase_duration, form);
        },
        .canon => {
            var parts: [6]orch.Part = undefined;
            var entries: [6]im.Entry = undefined;
            var count: usize = 0;
            for (cat.ensembles[c.ensemble].instruments) |ins| {
                if (ins.family == .drums) continue;
                parts[count] = .{ .source_voice = @intCast(count), .channel = @intCast(count), .instrument = ins };
                const answer = count % 2 == 1;
                entries[count] = .{
                    .voice = @intCast(count),
                    .delay = @intCast(count * c.delay * step),
                    .transform = if (answer) c.transform else .prime,
                    .degree_shift = if (answer) 4 else 0,
                    .time_num = if (answer and c.speed == 2) 2 else 1,
                    .time_den = if (answer and c.speed == 0) 2 else 1,
                    .velocity_percent = if (answer) 83 else 100,
                };
                count += 1;
            }
            var notes: [128]im.Span = undefined;
            const scale = [_]u7{ 0, 2, 4, 5, 7, 9, 11 };
            const source = try im.render(&scale, 60 + @as(u7, c.nav().tonic()), e.motifs[c.motif].steps, entries[0..count], &notes);
            if (c.mirror) try e.navigation.reflectVoices(source, @intCast(c.axis), count);
            var end: u32 = 0;
            for (source) |n| end = @max(end, n.off);
            try result.prepare(source, parts[0..count], (end + 479) / 480 * 480, &all);
        },
        .study => {
            var notes: [128]im.Span = undefined;
            var parts: [2]orch.Part = undefined;
            const source = try e.study.generate(&.{ 60, 64, 65, 67, 65, 62, 60 }, .{ .species = c.species }, &notes, &parts);
            for (notes[0..source.notes.len]) |*n| n.midi += c.nav().tonic();
            try result.prepare(source.notes, source.parts, source.duration, &all);
        },
    }
    return result;
}

fn prepare(self: *Score, notes: []const im.Span, parts: []const orch.Part, phrase: u32, original: []const orch.Section) !void {
    const c = self.config;
    const form = if (c.mode == .study or c.form == 1) &all else if (c.form == 0) original else cat.forms[c.form - 2].sections;
    if (notes.len > self.notes.len or parts.len > self.parts.len or form.len > self.sections.len or phrase == 0 or phrase % (2 * step) != 0) return error.InvalidScore;
    self.phrase = phrase;
    self.count = @intCast(parts.len);
    self.section_count = @intCast(form.len);
    var used: usize = 0;
    for (parts, 0..) |part, i| {
        const dst = &self.parts[i];
        dst.lane = if (c.mode == .preset) ([_]u8{ 1, 2, 0, 4, 3 })[i] else ([_]u8{ 1, 0, 2, 4, 5, 6 })[i];
        for (cat.instruments, 0..) |ins, j| {
            if (std.mem.eql(u8, ins.id, part.instrument.id)) {
                dst.instrument = @intCast(j);
                break;
            }
        } else return error.UnknownInstrument;
        dst.start = @intCast(used);
        for (notes) |n| {
            if (n.voice != i) continue;
            self.notes[used] = .{ .on = @intCast(n.on), .off = @intCast(n.off), .pitch = n.midi, .velocity = n.velocity };
            used += 1;
        }
        dst.end = @intCast(used);
    }
    for (form, 0..) |spec, i| {
        const section = &self.sections[i];
        self.duration += phrase * spec.repeats;
        section.end = self.duration;
        section.mask = spec.active_mask;
        section.velocity = spec.velocity_percent;
        for (parts, 0..) |part, j| {
            if (section.mask & (@as(u16, 1) << @intCast(j)) == 0) continue;
            self.total_notes += @as(u32, self.parts[j].end - self.parts[j].start) * spec.repeats;
            // Keep strict counterpoint in its solved register.
            if (c.mode == .study or part.instrument.family == .drums) continue;
            const shift = try orch.fitOctave(notes, part, spec.transpose);
            section.pitch[j] = @intCast(shift + spec.transpose);
        }
    }
    if (self.total_notes == 0) return error.EmptyScore;
}
pub fn extra(self: *const Score) u8 {
    return switch (self.config.mode) {
        .preset => @intFromBool(self.config.answer),
        .canon => self.count -| 3,
        .study => 0,
    };
}
pub fn bind(self: *Score, first: u8) bool {
    if (first < 4 or first > 16 or first + self.extra() > 16) return false;
    self.original_count = first;
    self.added = self.extra();
    for (self.parts[0..self.count]) |*part| {
        if (part.lane >= 4) part.lane = if (self.added == 0) 255 else first + (part.lane - 4);
    }
    return true;
}

// Discard only pristine score extensions. Edited pads and routing are retained.
pub fn clear(p: *Pattern) void {
    if (!p.score.active()) return;
    const first = p.score.original_count;
    const end = first + p.score.added;
    p.score = .{};
    while (p.count > first and p.count <= end) {
        const i = p.count - 1;
        if (!std.meta.eql(p.lanes[i], Pattern.Lane{}) or p.generator.lanes[i].active()) break;
        for (p.cells[i]) |cell| {
            if (cell.manual) return;
        }
        for (p.tracks[0..i]) |t| {
            if (t.link != .free and t.source == i) return;
        }
        const track = p.tracks[i];
        if (track.role != .melody or track.link != .free or track.octave != 0) break;
        p.remove(i);
    }
}

pub fn apply(p: *Pattern, c: Config) bool {
    var score = compile(c) catch return false;
    var next = p.*;
    // Reapplying a score with edited extension lanes preserves those lanes.
    if (next.score.active() and next.score.added == score.extra()) {
        if (!score.bind(next.score.original_count)) return false;
        p.score = score;
        return true;
    }
    clear(&next);
    if (!score.bind(next.count)) return false;
    for (0..score.added) |_| {
        if (!next.add()) return false;
        next.tracks[next.count - 1].role = .melody;
    }
    next.score = score;
    p.* = next;
    return true;
}

pub fn drumsAt(self: *const Score, tick: i64) bool {
    if (!self.active()) return true;
    const i = self.partFor(3) orelse return false;
    if (self.parts[i].end == self.parts[i].start) return false;
    const pos = @mod(tick, self.duration);
    for (self.sections[0..self.section_count]) |section| {
        if (pos < section.end) return section.mask & (@as(u16, 1) << @intCast(i)) != 0;
    }
    return false;
}

fn fitMidi(pitch: i32) u7 {
    return @intCast(if (pitch > 127) 127 - @mod(127 - pitch, 12) else if (pitch < 0) @mod(pitch, 12) else pitch);
}

pub const Voice = struct { mirror_pitch: ?u7 = null, rank: ?u7 = null, tick: i64, end: i64, pitch: u7, velocity: u7 };
pub const Window = struct {
    notes: [24]Voice = undefined,
    len: usize = 0,
    pub fn cell(self: *const Window) Pattern.Cell {
        if (self.len == 0) return .{};
        const first = self.notes[0];
        const gate = first.end - first.tick;
        var result = Pattern.Cell{ .gate = if (gate > step) @intCast(99 + std.math.clamp(@divTrunc(gate + 120, step), 2, 16)) else @intCast(std.math.clamp(@divTrunc(gate * 100, step), 1, 100)) };
        for (self.notes[0..self.len]) |n| {
            if (n.tick != first.tick or result.count == 3) break;
            result.add(n.pitch, n.velocity);
        }
        return result;
    }
};
pub fn window(self: *const Score, s: music.Settings, lane: usize, index: i64, octave: i3) Window {
    var result = Window{};
    const id = self.partFor(lane) orelse return result;
    const part = self.parts[id];
    if (Pattern.density(s, lane) == 0) return result;
    const lo = s.tick(index);
    const hi = s.tick(index + 1);
    var origin = lo - @mod(lo, self.phrase);
    while (origin < hi) : (origin += self.phrase) {
        const pos = @mod(origin, self.duration);
        var section: usize = 0;
        while (pos >= self.sections[section].end) section += 1;
        const spec = self.sections[section];
        if (spec.mask & (@as(u16, 1) << @intCast(id)) == 0) continue;
        var a: usize = part.start;
        var b: usize = part.end;
        while (a < b) {
            const mid = (a + b) / 2;
            if (origin + self.notes[mid].on < lo) a = mid + 1 else b = mid;
        }
        for (self.notes[a..part.end], a..) |n, j| {
            if (origin + n.on >= hi) break;
            const pitch = @as(i32, n.pitch) + spec.pitch[id] + 12 * @as(i32, octave);
            const midi = fitMidi(pitch);
            const mirror_pitch = if (self.can_mirror and self.instrument(id).family != .drums)
                fitMidi(@as(i32, spec.mirror_sum[id]) - n.pitch + 12 * @as(i32, octave))
            else
                null;
            // The two melodic preset parts are monophonic. Rank the two
            // sequences together, using the same permutation as Perform.
            var rank: ?u7 = null;
            if (self.config.mode == .preset and (id == 2 or id == 3)) {
                const lead = self.parts[2];
                const answer = self.parts[3];
                const total: usize = (lead.end - lead.start) + (answer.end - answer.start);
                const index_in_pair = j - lead.start;
                const stride: usize = if (total % 37 == 0) 1 else 37;
                rank = @intCast(((index_in_pair * stride + 13) % total * 100 + 49) / total);
            }
            result.notes[result.len] = .{ .mirror_pitch = mirror_pitch, .rank = rank, .tick = origin + n.on, .end = origin + n.off, .pitch = midi, .velocity = @intCast(std.math.clamp(@as(u32, n.velocity) * spec.velocity / 100, 1, 127)) };
            result.len += 1;
        }
    }
    return result;
}

// Store the recipe, never borrowed pointers or generated note buffers.
pub const size = 144;
fn put(buf: []u8, id: []const u8) void {
    std.debug.assert(id.len < 32);
    @memcpy(buf[0..id.len], id);
}
pub fn find(catalog: anytype, id: []const u8) ?u8 {
    for (catalog, 0..) |v, i| if (std.ascii.eqlIgnoreCase(v.id, id)) return @intCast(i);
    return null;
}
pub fn encode(self: *const Score, bytes: *[size]u8) void {
    @memset(bytes, 0);
    if (!self.active()) return;
    const c = self.config;
    @memcpy(bytes[0..12], &[_]u8{ 1 + @as(u8, @backingInt(c.mode)), self.original_count, c.axis, @bitCast(c.fifths), @intFromBool(c.mirror), @intFromBool(c.answer), @backingInt(c.species), c.delay, @backingInt(c.transform), c.speed, @min(2, c.form), 0 });
    std.mem.writeInt(u16, bytes[12..14], c.seed, .little);
    put(bytes[16..48], @tagName(c.preset));
    put(bytes[48..80], e.motifs[c.motif].id);
    put(bytes[80..112], cat.ensembles[c.ensemble].id);
    if (c.form >= 2) put(bytes[112..144], cat.forms[c.form - 2].id);
}
pub fn decode(bytes: *const [size]u8, lane_count: u8) ?Score {
    if (bytes[0] == 0) return .{};
    const fifths: i8 = @bitCast(bytes[3]);
    if (bytes[0] > 3 or bytes[2] >= 12 or fifths < -6 or fifths > 6 or bytes[4] > 1 or bytes[5] > 1 or bytes[6] > 2 or bytes[7] < 1 or bytes[7] > 8 or bytes[8] > 3 or bytes[9] > 2 or bytes[10] > 2) return null;
    const c = Config{
        .mode = @fromBackingInt(@intCast(bytes[0] - 1)),
        .axis = bytes[2],
        .fifths = fifths,
        .mirror = bytes[4] != 0,
        .answer = bytes[5] != 0,
        .species = @fromBackingInt(@intCast(bytes[6])),
        .delay = bytes[7],
        .transform = @fromBackingInt(@intCast(bytes[8])),
        .speed = bytes[9],
        .form = if (bytes[10] < 2) bytes[10] else 2 + (find(&cat.forms, std.mem.sliceTo(bytes[112..144], 0)) orelse return null),
        .seed = std.mem.readInt(u16, bytes[12..14], .little),
        .preset = std.meta.stringToEnum(e.presets.Preset, std.mem.sliceTo(bytes[16..48], 0)) orelse return null,
        .motif = find(&e.motifs, std.mem.sliceTo(bytes[48..80], 0)) orelse return null,
        .ensemble = find(&cat.ensembles, std.mem.sliceTo(bytes[80..112], 0)) orelse return null,
    };
    var result = compile(c) catch return null;
    if (!result.bind(bytes[1]) or result.original_count + result.added > lane_count) return null;
    return result;
}

test "prepared score matches every arranged attack, gate and pitch in the kernel" {
    const w = try std.testing.allocator.create(e.composition.Workspace);
    defer std.testing.allocator.destroy(w);
    const s = music.Settings{ .swing = 47 };
    for (std.enums.values(e.presets.Preset)) |id| {
        const config = Config{ .preset = id, .mirror = id == .detroit };
        var score = try compile(config);
        try std.testing.expect(score.bind(4));
        var raw = e.presets.get(id);
        raw.navigation = config.nav();
        const reference = try e.composition.generate(raw, w);
        try std.testing.expectEqual(reference.notes.len, score.total_notes);
        try std.testing.expectEqual(reference.duration, score.duration);
        for (score.parts[0..score.count], 0..) |part, voice| {
            var next: usize = 0;
            for (0..@intCast(score.steps())) |j| {
                const windowed = score.window(s, part.lane, @intCast(j), 0);
                for (windowed.notes[0..windowed.len]) |n| {
                    while (next < reference.notes.len and reference.notes[next].voice != voice) next += 1;
                    try std.testing.expect(next < reference.notes.len);
                    const note = reference.notes[next];
                    try std.testing.expectEqual(note.on, n.tick);
                    try std.testing.expectEqual(note.off, n.end);
                    try std.testing.expectEqual(note.midi, n.pitch);
                    try std.testing.expectEqual(note.velocity, n.velocity);
                    next += 1;
                }
            }
            for (reference.notes[next..]) |n| try std.testing.expect(n.voice != voice);
        }
    }
}

test "all motifs, ensembles and forms prepare without external files" {
    for (0..cat.ensembles.len) |j| {
        const score = try compile(.{ .mode = .canon, .ensemble = @intCast(j), .motif = @intCast(j % e.motifs.len), .form = @intCast(2 + j % cat.forms.len), .mirror = j % 2 == 0 });
        try std.testing.expect(score.count >= 2 and score.count <= 6);
        try std.testing.expect(score.total_notes > 0);
    }
}
