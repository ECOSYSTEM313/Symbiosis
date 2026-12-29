//! Pattern-local instrument choices. Catalog indexes are transient. Presets
//! store stable string ids so the source tables can be reordered.
const std = @import("std");
const music = @import("chrono");
const db = music.engines;
const h = db.harmony;
const r = db.rhythm;
const Pattern = @import("pattern.zig");
const torus = @import("torus.zig");
const Generator = @This();

pub const Kind = enum { melody, bass, rhythm, kits, groove, chords, formula, scale, compose };
pub const Entry = struct { id: []const u8, name: []const u8, category: []const u8, description: []const u8 };
pub const transforms = [_][]const u8{ "Prime", "Reverse", "Invert", "Rev invert" };
pub const styles = [_][]const u8{ "Classical", "Jazz", "Modal", "Pop", "Electronic", "Chromatic", "Modulation" };

pub fn count(kind: Kind) usize {
    return switch (kind) {
        .melody => db.melodies.len,
        .bass => db.basses.len,
        .rhythm => db.drums.patterns.len,
        .kits => db.drums.kits.len,
        .groove => r.grooves.len,
        .chords => db.chords.progressions.len,
        .formula => db.chords.formulas.len,
        .scale => db.chords.scales.len,
        .compose => styles.len,
    };
}

pub fn entry(kind: Kind, i: usize) Entry {
    switch (kind) {
        .melody => {
            const x = db.melodies[i];
            return .{ .id = x.id, .name = x.name, .category = @tagName(x.category), .description = x.description };
        },
        .bass => {
            const x = db.basses[i];
            return .{ .id = x.id, .name = x.name, .category = @tagName(x.era), .description = x.description };
        },
        .rhythm => {
            const x = db.drums.patterns[i];
            return .{ .id = x.id, .name = x.name, .category = @tagName(x.category), .description = x.description };
        },
        .kits => {
            const x = db.drums.kits[i];
            return .{ .id = x.id, .name = x.name, .category = @tagName(x.category), .description = "Add one lane per part" };
        },
        .groove => {
            const x = r.grooves[i];
            return .{ .id = x.id, .name = x.id, .category = "Feel", .description = x.description };
        },
        .chords => {
            const x = db.chords.progressions[i];
            return .{ .id = x.id, .name = x.name, .category = @tagName(x.category), .description = x.description };
        },
        .formula => {
            const x = db.chords.formulas[i];
            return .{ .id = x.id, .name = x.id, .category = @tagName(x.family), .description = x.symbol };
        },
        .scale => {
            const x = db.chords.scales[i];
            return .{ .id = x.id, .name = x.name, .category = "Scale", .description = "Use four Harmony roots" };
        },
        .compose => return .{ .id = styles[i], .name = styles[i], .category = "Ensemble", .description = "Arrange the first 4 lanes" },
    }
}

pub fn find(kind: Kind, id: []const u8) ?u8 {
    for (0..count(kind)) |i| if (std.ascii.eqlIgnoreCase(entry(kind, i).id, id)) return @intCast(i);
    return null;
}

pub const Lane = struct {
    melody: ?u8 = null,
    bass: ?u8 = null,
    rhythm: ?u8 = null,
    groove: ?u8 = null,
    transform: db.classical.Transform = .prime,
    ping: bool = false,
    human: u8 = 0,
    orbit: ?u8 = null,
    interval: u8 = 7,
    phrase: u8 = 0,

    pub fn active(l: Lane) bool {
        return l.melody != null or l.bass != null or l.rhythm != null or l.groove != null or l.orbit != null;
    }
};

lanes: [16]Lane = @splat(.{}),
progression: ?u8 = null,
formula: ?u8 = null,
scale: ?u8 = null,
// Relative to C, so live tonic changes only need transposition. Rebuilt on
// apply or recall. The bounded voicing search never runs in Pattern.attacks.
smooth: [12]db.voicing.Voicing = @splat(.{}),

fn prepare(g: *Generator) void {
    g.smooth = @splat(.{});
    const id = g.progression orelse return;
    const steps = db.chords.progressions[id].steps;
    var tick: i64 = 0;
    var previous = db.voicing.Voicing{};
    for (steps, 0..) |step, i| {
        const chord = g.context(.{ .root = 0 }, .{}, tick).chord;
        tick += step.duration_ticks;
        const mask = chord.mask | if (chord.bass_pc) |pc| h.bit(pc) else @as(u12, 0);
        const voices: u8 = @max(chord.len, @popCount(mask));
        if (voices > h.max_voices) continue;
        if (previous.len != voices) {
            previous.len = voices;
            for (previous.notes[0..voices], 0..) |*n, j| n.* = @intCast(45 + j * 4);
        }
        const solution = db.voicing.lead(chord, previous.slice(), .{ .voices = voices, .low = 36, .high = 77, .budget = 4000 }) catch continue;
        g.smooth[i] = solution.voicing;
        previous = solution.voicing;
    }
}

pub fn harmonic(self: *const Generator) bool {
    return self.progression != null or self.formula != null or self.scale != null;
}

pub const Choice = struct {
    kind: Kind = .melody,
    index: u8 = 0,
    lane: usize = 0,
    transform: db.classical.Transform = .prime,
    ping: bool = false,
    human: u8 = 0,
    variation: u8 = 0,
    complexity: u8 = 2,
    movement: u8 = 2,
    tension: u8 = 2,
    repetition: u8 = 2,

    pub fn available(c: Choice, p: *const Pattern) bool {
        if (c.lane >= p.count or c.index >= count(c.kind) or c.human > 24 or c.movement > 4 or c.complexity > 4 or c.tension > 4 or c.repetition > 4) return false;
        if (p.tracks[c.lane].link != .free) switch (c.kind) {
            .melody, .bass, .rhythm, .groove => return false,
            else => {},
        };
        const role = p.tracks[c.lane].role;
        return switch (c.kind) {
            .melody => role == .melody,
            .bass => role == .bass,
            .kits => p.count + db.drums.kits[c.index].lanes.len <= Pattern.capacity,
            else => true,
        };
    }
};

pub const Command = union(enum) {
    apply: Choice,
    clear: struct { lane: usize, kind: Kind },
    orbit: struct { lane: usize, start: u8, interval: u8, axis: ?u8 },
    mirror: struct { lane: usize, axis: u8 },
    bake: usize,
};

fn select(kind: Kind, category: []const u8, seed: u16, salt: u32) u8 {
    var matches: [256]u8 = undefined;
    var n: usize = 0;
    for (0..count(kind)) |i| {
        if (!std.ascii.eqlIgnoreCase(category, entry(kind, i).category)) continue;
        matches[n] = @intCast(i);
        n += 1;
    }
    std.debug.assert(n != 0);
    return matches[music.random(seed, salt) % n];
}

fn compose(g: *Generator, c: Choice, seed: u16) void {
    const bass_family = [_][]const u8{ "classical", "jazz_blues", "latin", "rock_pop", "electronic", "baroque", "romantic" };
    const beat = [_][]const u8{ "dance", "jazz", "world", "rock", "electronic", "broken", "funk" };
    const movement = [_][]const u8{ "pedal", "scalar", "arpeggio", "intervals", "virtuoso" };
    const key = seed +% c.variation;
    g.progression = select(.chords, styles[c.index], key, 31 + @as(u32, c.tension));
    g.scale = null;
    g.formula = switch (c.tension) {
        0 => find(.formula, "power"),
        3 => find(.formula, "dominant7"),
        4 => find(.formula, "minor9"),
        else => null,
    };
    const phrases = [_]u8{ 0, 32, 16, 8, 4 };
    g.lanes[0] = .{ .phrase = phrases[c.repetition], .melody = select(.melody, movement[c.movement], key, 11), .ping = c.repetition >= 3, .transform = if (c.movement >= 3) .retrograde else .prime };
    if (c.repetition > 0) g.lanes[0].rhythm = select(.rhythm, "euclidean", key, 42);
    g.lanes[1] = .{ .bass = select(.bass, bass_family[c.index], key, 12) };
    g.lanes[2] = .{};
    g.lanes[3] = .{ .rhythm = select(.rhythm, beat[c.index], key, 13), .groove = @intCast(music.random(key, 14) % r.grooves.len), .human = c.complexity * 3 };
    if (c.complexity >= 3) g.lanes[2].rhythm = select(.rhythm, "euclidean", key, 15);
}

pub fn change(p: *Pattern, s: music.Settings, cmd: Command) bool {
    return applyChange(p, s, cmd, true);
}

pub fn preview(p: *Pattern, s: music.Settings, c: Choice) bool {
    return applyChange(p, s, .{ .apply = c }, p.harmony.voicing == .smooth);
}

fn applyChange(p: *Pattern, s: music.Settings, cmd: Command, prepare_smooth: bool) bool {
    const g = &p.generator;
    const old_prog = g.progression;
    const old_formula = g.formula;
    switch (cmd) {
        .apply => |c| {
            if (!c.available(p)) return false;
            const l = &g.lanes[c.lane];
            switch (c.kind) {
                .melody => {
                    l.melody = c.index;
                    l.orbit = null;
                    l.interval = 7;
                    l.phrase = 0;
                    l.transform = c.transform;
                    l.ping = c.ping;
                },
                .bass => l.bass = c.index,
                .rhythm => l.rhythm = c.index,
                .groove => {
                    l.groove = c.index;
                    l.human = c.human;
                },
                .chords => {
                    g.progression = c.index;
                    g.scale = null;
                    g.formula = null;
                },
                .formula => g.formula = c.index,
                .scale => {
                    g.scale = c.index;
                    g.progression = null;
                },
                .compose => compose(g, c, s.seed),
                .kits => for (db.drums.kits[c.index].lanes) |id| {
                    const i = p.count;
                    if (!p.add()) return false;
                    const item = db.drums.get(id);
                    p.tracks[i].role = if (item.voice == .pulse) .melody else .drums;
                    g.lanes[i] = .{ .rhythm = @intCast(@backingInt(id)) };
                },
            }
        },
        .clear => |e| {
            if (e.lane >= p.count) return false;
            const l = &g.lanes[e.lane];
            switch (e.kind) {
                .melody => {
                    l.melody = null;
                    l.orbit = null;
                    l.interval = 7;
                    l.phrase = 0;
                    l.transform = .prime;
                    l.ping = false;
                },
                .bass => l.bass = null,
                .rhythm => l.rhythm = null,
                .groove => {
                    l.groove = null;
                    l.human = 0;
                },
                .chords => g.progression = null,
                .formula => g.formula = null,
                .scale => g.scale = null,
                .compose => {
                    g.progression = null;
                    g.formula = null;
                    g.scale = null;
                    @memset(g.lanes[0..4], .{});
                },
                .kits => return false,
            }
        },
        .orbit => |e| {
            if (e.lane >= p.count or p.tracks[e.lane].role != .melody or e.start >= 12 or e.interval > 12 or (e.axis orelse 0) >= 12) return false;
            const l = &g.lanes[e.lane];
            l.melody = null;
            l.phrase = 0;
            l.transform = .prime;
            l.ping = false;
            l.orbit = if (e.axis) |a| torus.mirror(a, e.start) else e.start;
            l.interval = if (e.axis != null) 12 - e.interval else e.interval;
        },
        .mirror, .bake => {
            const lane = if (cmd == .mirror) cmd.mirror.lane else cmd.bake;
            if (lane >= p.count or (cmd == .mirror and p.tracks[lane].role == .drums)) return false;
            const len = p.lanes[lane].steps(s);
            var cells = p.cells[lane];
            var low: i32 = 128;
            var high: i32 = -1;
            for (0..len) |i| {
                if (cells[i].locked) continue;
                const cell = p.cell(s, p.at(s, lane, @intCast(i)));
                for (0..cell.count) |j| {
                    low = @min(low, cell.pitch(j));
                    high = @max(high, cell.pitch(j));
                }
                cells[i] = cell;
                cells[i].manual = true;
            }
            if (cmd == .mirror and high >= 0) {
                // Use a single octave of the axis for the whole phrase, so a
                // leap is reflected exactly even when it crosses an octave.
                if (cmd.mirror.axis >= 12) return false;
                var axis: i32 = cmd.mirror.axis;
                var best: ?i32 = null;
                var best_distance: u32 = std.math.maxInt(u32);
                while (axis <= 127) : (axis += 12) {
                    if (2 * axis - high < 0 or 2 * axis - low > 127) continue;
                    const distance = @abs(2 * axis - low - high);
                    if (distance < best_distance) {
                        best = axis;
                        best_distance = distance;
                    }
                }
                const center = best orelse return false;
                for (cells[0..len]) |*cell| {
                    if (cell.locked) continue;
                    for (0..cell.count) |j| cell.put(j, @intCast(2 * center - cell.pitch(j)), cell.velocity(j));
                }
            }
            p.cells[lane] = cells;
        },
    }
    if (prepare_smooth and (g.progression != old_prog or g.formula != old_formula)) g.prepare();
    return true;
}

fn fit(note: i32) u7 {
    if (note < 0) return @intCast(@mod(note, 12));
    if (note > 127) return @intCast(127 - @mod(127 - note, 12));
    return @intCast(note);
}

pub const Context = struct {
    part: usize = 0,
    chord: h.Chord,
    scale: music.PitchSet,
    tonic: u8,
    degree: i32,
    next: u8,
    remaining: i64,
    onset: bool,

    fn degreePitch(c: Context, d: i32) i32 {
        const n: i32 = @popCount(c.scale.bits);
        return c.tonic + @as(i32, c.scale.interval(@intCast(@mod(d, n)))) + 12 * @divFloor(d, n);
    }
    fn relative(c: Context, d: i32) i32 {
        return @as(i32, c.chord.root) + c.degreePitch(c.degree + d) - c.degreePitch(c.degree);
    }
    fn chordPitch(c: Context, d: i32) i32 {
        const n: i32 = c.chord.len;
        return @as(i32, c.chord.root) + c.chord.intervals[@intCast(@mod(d, n))] + 12 * @divFloor(d, n);
    }
};

pub fn rootScale(g: *const Generator, s: music.Settings) music.PitchSet {
    return if (g.scale) |id| music.PitchSet.from(db.chords.scales[id].intervals) else music.sets[s.scale];
}

/// Reconstruct the harmonic context directly from pattern time, including
/// key changes relative to the initial tonic and the next approach target.
pub fn context(g: *const Generator, s: music.Settings, harmony: music.Harmony, tick: i64) Context {
    var ctx: Context = undefined;
    if (g.progression) |id| {
        const prog = db.chords.progressions[id];
        var duration: i64 = 0;
        for (prog.steps) |step| duration += step.duration_ticks;
        var pos = @mod(tick, duration);
        const key = h.Key{ .tonic = s.tonic(), .scale = prog.scale };
        for (prog.steps, 0..) |step, i| {
            if (pos >= step.duration_ticks) {
                pos -= step.duration_ticks;
                continue;
            }
            const event = h.resolve(key, step, .allow_chromatic) catch unreachable;
            const next = h.resolve(key, prog.steps[(i + 1) % prog.steps.len], .allow_chromatic) catch unreachable;
            ctx = .{ .part = i, .chord = event.chord, .scale = music.PitchSet.from(event.key.scale.intervals), .tonic = event.key.tonic, .degree = step.degree, .next = next.chord.bass_pc orelse next.chord.root, .remaining = step.duration_ticks - pos, .onset = pos == 0 };
            break;
        } else unreachable;
    } else {
        const scale = g.rootScale(s);
        const span: i64 = @as(i64, music.Harmony.spans[harmony.rate]) * music.ticks_per_step;
        const part: u2 = @intCast(@mod(@divFloor(tick, span), 4));
        const degree = harmony.degrees[part] % @popCount(scale.bits);
        const root = h.pc(@as(i32, s.tonic()) + scale.interval(degree));
        var chord = h.Chord{ .root = root, .len = 3 };
        for (0..3) |i| {
            const delta = scale.interval(degree + @as(u8, @intCast(i * 2))) - scale.interval(degree);
            chord.intervals[i] = @intCast(delta);
            chord.mask |= h.bit(h.pc(@as(i32, root) + delta));
        }
        ctx = .{ .chord = chord, .scale = scale, .tonic = s.tonic(), .degree = degree, .next = h.pc(@as(i32, s.tonic()) + scale.interval(harmony.degrees[part +% 1])), .remaining = span - @mod(tick, span), .onset = @mod(tick, span) == 0 };
    }
    if (g.formula) |id| {
        const bass = ctx.chord.bass_pc;
        ctx.chord = h.fromFormula(ctx.chord.root, db.chords.formulas[id], null) catch unreachable;
        ctx.chord.bass_pc = bass;
    }
    return ctx;
}

fn classicalPitch(l: Lane, ctx: Context, position: usize) i32 {
    const phase = if (l.phrase == 0) position else position % l.phrase;
    const pat = db.melodies[l.melody.?];
    const len = pat.offsets.len;
    const period = if (l.ping and len > 1) 2 * (len - 1) else len;
    var i = phase % period;
    if (i >= len) i = period - i;
    if (l.transform == .retrograde or l.transform == .retrograde_inversion) i = len - 1 - i;
    const sign: i32 = if (l.transform == .inversion or l.transform == .retrograde_inversion) -1 else 1;
    const octave: i32 = if (pat.octaves.len == 0) 0 else pat.octaves[i];
    const d = sign * @as(i32, pat.offsets[i]);
    const shift = sign * @as(i32, @intCast(phase / period)) * pat.sequence_step;
    // Sequence movement is diatonic, even if the cell indexes an altered chord.
    const delta = ctx.degreePitch(ctx.degree + shift) - ctx.degreePitch(ctx.degree);
    const pitch = if (pat.space == .chord) ctx.chordPitch(d) + delta else ctx.degreePitch(ctx.degree + d + shift);
    return 60 + pitch + 12 * sign * octave;
}

fn bassPitch(pat: db.bass.BassPattern, step: db.bass.BassStep, ctx: Context) i32 {
    const tonic = pat.anchor == .tonic;
    const anchor: i32 = if (tonic) ctx.tonic else ctx.chord.bass_pc orelse ctx.chord.root;
    const d: i32 = step.degree;
    const pitch: i32 = switch (step.mode) {
        .degree => if (tonic) ctx.degreePitch(d) else anchor + ctx.degreePitch(ctx.degree + d) - ctx.degreePitch(ctx.degree),
        .interval => anchor,
        .approach => ctx.next,
        .chord_tone => if (d == 0) anchor else ctx.chordPitch(d),
    };
    return 36 + pitch + @as(i32, step.octave) * 12 + step.accidental;
}

const Group = struct {
    tick: i64,
    end: i64,
    velocity: u7,
    notes: [8]u7 = undefined,
    len: u8 = 0,
    fn add(self: *Group, pitch: u7) void {
        for (self.notes[0..self.len]) |old| if (old == pitch) return;
        if (self.len == self.notes.len) return;
        self.notes[self.len] = pitch;
        self.len += 1;
    }
};

pub const Window = struct {
    groups: [24]Group = undefined,
    len: usize = 0,
    pub fn cell(w: *const Window) Pattern.Cell {
        if (w.len == 0) return .{};
        const first = w.groups[0];
        var c = Pattern.Cell{ .gate = @intCast(std.math.clamp(@divTrunc((first.end - first.tick) * 100, music.ticks_per_step), 1, 100)) };
        if (first.end - first.tick > music.ticks_per_step) c.gate = @intCast(99 + std.math.clamp(@divTrunc(first.end - first.tick + 120, 240), 2, 16));
        for (first.notes[0..@min(7, first.len)]) |pitch| c.add(pitch, first.velocity);
        c.repeats = @intCast(@min(3, w.len - 1));
        return c;
    }
};

/// A pinned lane keeps its rhythm and pitch pattern, but takes its degrees
/// from its own scale instead of a progression's prescribed key and chords.
fn harmonyFor(p: *const Pattern, lane: usize) *const Generator {
    return if (p.keyFor(lane) == null) &p.generator else &.{};
}

pub fn enabled(p: *const Pattern, l: usize) bool {
    return p.tracks[l].link == .free and (p.generator.lanes[l].active() or (harmonyFor(p, l).harmonic() and p.tracks[l].role != .drums));
}

const Renderer = struct {
    p: *const Pattern,
    s: music.Settings,
    lane: usize,
    lo: i64,
    hi: i64,
    out: *Window,

    fn emit(self: Renderer, tick: i64, end: i64, velocity: u7, phase: usize, bass_step: ?db.bass.BassStep, drum: ?u7) void {
        if (tick < self.lo or tick >= self.hi) return;
        const p = self.p;
        const track = p.tracks[self.lane];
        const g = harmonyFor(p, self.lane);
        const l = p.generator.lanes[self.lane];
        const s = self.s;
        const ctx = g.context(s, p.harmony, if (track.role == .chords and l.rhythm == null) @divFloor(tick + 120, 240) * 240 else tick);
        var group = Group{ .tick = tick, .end = end, .velocity = velocity };
        const offset = @as(i32, track.octave) * 12;
        switch (track.role) {
            .drums => group.add(fit(@as(i32, drum orelse 36) + offset)),
            .chords => chord_notes: {
                const chord = ctx.chord;
                if (p.harmony.voicing == .smooth and g.smooth[ctx.part].len > 0) {
                    for (g.smooth[ctx.part].slice()) |note| group.add(fit(@as(i32, note) + s.tonic() + offset));
                    break :chord_notes;
                }
                if (chord.bass_pc) |bass| group.add(fit(36 + @as(i32, bass) + offset));
                const inversion: u8 = switch (p.harmony.voicing) {
                    .first => 1,
                    .second => 2,
                    else => 0,
                };
                const notes = db.voicing.fromChord(chord, @intCast(48 + @as(u8, chord.root)), inversion % chord.len) catch unreachable;
                for (notes.slice()) |note| {
                    if (chord.bass_pc != null and note % 12 == chord.bass_pc.?) continue;
                    var pitch: i32 = note;
                    if (p.harmony.voicing == .smooth and pitch > 64) pitch -= 12;
                    group.add(fit(pitch + offset));
                }
            },
            .bass => {
                var pitch = if (bass_step) |step| bassPitch(db.basses[l.bass.?], step, ctx) else 36 + @as(i32, ctx.chord.bass_pc orelse ctx.chord.root);
                if (bass_step == null and l.rhythm == null and p.flavor.part != .strip) {
                    if (p.flavor.alternate(.bass)) |line| {
                        const tone = line.tones[phase % line.tones.len];
                        pitch = switch (tone) {
                            't' => 36 + ctx.chordPitch(1),
                            'f' => 36 + ctx.chordPitch(2),
                            'o' => pitch + 12,
                            's' => 35 + @as(i32, ctx.next),
                            else => pitch,
                        };
                    }
                }
                group.add(fit(pitch + offset));
            },
            .melody => {
                const pitch = if (l.orbit) |start| 60 + @as(i32, torus.wrap(start + @as(i32, @intCast(phase)) * l.interval)) else if (l.melody != null) classicalPitch(l, ctx, phase) else if (l.rhythm == null and s.mode == 0) alt: {
                    const d = p.flavor.leadShape(phase, @popCount(ctx.scale.bits)) orelse break :alt 60 + ctx.chordPitch(@intCast(phase % ctx.chord.len));
                    break :alt 60 + ctx.relative(d);
                } else 60 + ctx.chordPitch(@intCast(phase % ctx.chord.len));
                group.add(fit(pitch + offset));
            },
        }
        if (s.chord != 0 and track.role != .drums) {
            const held = music.PitchSet{ .bits = s.chord };
            if (track.role == .chords) {
                group.len = 0;
                const set = held.transpose(-@as(i32, s.tonic()));
                for (0..@min(8, @popCount(set.bits))) |i| group.add(fit(48 + offset + s.tonic() + set.interval(@intCast(i))));
            } else {
                const old: i32 = group.notes[0];
                for (0..12) |i| {
                    const d: i32 = @intCast(i);
                    if (old >= d and held.contains(@intCast(old - d))) {
                        group.notes[0] = @intCast(old - d);
                        break;
                    }
                    if (old + d <= 127 and held.contains(@intCast(old + d))) {
                        group.notes[0] = @intCast(old + d);
                        break;
                    }
                }
            }
        }
        if (track.role == .chords and s.voices != 0 and group.len > 0) {
            group.len = @min(s.voices, group.len);
            // Preserve catalog tones (including slash bass), adding scale
            // extensions above the highest note. Repeat held tones by octave.
            var top: i32 = group.notes[0];
            for (group.notes[0..group.len]) |note| top = @max(top, note);
            const held = music.PitchSet{ .bits = s.chord };
            while (group.len < s.voices) {
                var next: i32 = if (s.chord != 0) held.transpose(-@as(i32, s.tonic())).interval(group.len) + @as(i32, s.tonic()) else ctx.relative(2 * @as(i32, group.len));
                next = top + 1 + @mod(next - top - 1, 12);
                if (next > 127) {
                    for (group.notes[0..group.len]) |*note| note.* -= 12;
                    next -= 12;
                }
                group.add(@intCast(next));
                top = next;
            }
        }
        const hold = p.lanes[self.lane].hold;
        if (hold != 0) group.end = tick + @as(i64, p.span(s, self.lane, 100 + @as(u7, hold))) * music.ticks_per_step;
        if (group.len == 0) return;
        // A grace note can clamp to the same tick as its parent at the
        // start of a project. A lane has only one attack group per tick.
        if (self.out.len > 0 and self.out.groups[self.out.len - 1].tick == tick) {
            self.out.groups[self.out.len - 1] = group;
            return;
        }
        std.debug.assert(self.out.len < self.out.groups.len);
        self.out.groups[self.out.len] = group;
        self.out.len += 1;
    }
};

// Count programmed hits, so rests don't skip contour notes. Ratchets and
// grace notes share the pitch of their parent. Chance never changes phase.
fn hitIndex(pat: r.Pattern, rotation: i16, k: u64) usize {
    var hits: usize = 0;
    var before: usize = 0;
    for (0..pat.steps.len) |i| {
        const j: usize = @intCast(@mod(@as(i64, @intCast(i)) - rotation, @as(i64, @intCast(pat.steps.len))));
        if (!pat.steps[j].hit) continue;
        hits += 1;
        if (i < k % pat.steps.len) before += 1;
    }
    return @intCast(k / pat.steps.len * hits + before);
}

fn bassAtHit(steps: []const db.bass.BassStep, k: usize) ?db.bass.BassStep {
    var count_notes: usize = 0;
    for (steps) |step| {
        if (step.kind == .note) count_notes += 1;
    }
    if (count_notes == 0) return null;
    var pos = k % count_notes;
    for (steps) |step| {
        if (step.kind != .note) continue;
        if (pos == 0) return step;
        pos -= 1;
    }
    unreachable;
}

/// Only prepare events whose actual onsets belong to this transport step.
/// Adjacent windows include the same guard range, so early notes are
/// dispatched once and releases can extend beyond the window.
pub fn window(p: *const Pattern, settings: music.Settings, lane: usize, index: i64, out: *Window) void {
    out.len = 0;
    const s = p.settingsFor(settings, lane);
    if (Pattern.density(s, lane) == 0) return;
    const l = p.generator.lanes[lane];
    const ln = p.lanes[lane];
    const len = ln.steps(s);
    const lo = s.tick(index);
    const hi = s.tick(index + 1);
    const renderer = Renderer{ .p = p, .s = s, .lane = lane, .lo = lo, .hi = hi, .out = out };
    const groove = if (l.groove) |id| r.grooves[id].points else &.{};
    if (l.rhythm) |id| {
        const pat = db.drums.patterns[id];
        // Rebase negative host pre-roll and very long transports at a full cycle.
        const period: i64 = @intCast(r.tickAt(pat.grid, pat.steps.len * 2));
        const shift = if (lo >= 0 and lo < 100_000_000_000) 0 else @divFloor(lo, period) * period - period;
        var scratch: [128]r.Trigger = undefined;
        const events = r.renderWindow(pat, .{ .seed = s.seed, .lane_id = @intCast(lane), .rotation = ln.rotate, .groove = groove, .human_ticks = l.human, .human_velocity = l.human }, @intCast(lo - shift), @intCast(hi - shift), &scratch) catch return;
        for (events) |ev| {
            const k = if (p.tracks[lane].role == .melody or l.bass != null) hitIndex(pat, ln.rotate, ev.absolute_step) else 0;
            const bass_step = if (l.bass) |b| bassAtHit(db.basses[b].steps, k) else null;
            renderer.emit(@as(i64, @intCast(ev.on_tick)) + shift, @as(i64, @intCast(ev.off_tick)) + shift, ev.velocity, k % len, bass_step, db.kit.defaultMidi(ev.voice));
        }
        return;
    }
    if (l.bass) |id| {
        const pat = db.basses[id];
        const unit = db.bass.unitTicks(pat) catch unreachable;
        const cycle: i64 = db.bass.tickAt(pat, unit, @intCast(pat.steps.len));
        const rot = @as(i64, ln.rotate) * unit;
        var turn = @divFloor(lo - rot - 128, cycle);
        while (turn * cycle + rot < hi + 128) : (turn += 1) {
            const origin = turn * cycle + rot;
            for (pat.steps, 0..) |step, i| {
                if (step.kind != .note) continue;
                const k = turn * @as(i64, @intCast(pat.steps.len)) + @as(i64, @intCast(i));
                const feel = feelAt(l, s.seed, lane, k);
                const tick = origin + db.bass.tickAt(pat, unit, @intCast(i)) + feel.ticks;
                if (tick < lo or tick >= hi) continue;
                var last = i;
                while (last + 1 < pat.steps.len and pat.steps[last + 1].kind == .tie) last += 1;
                const a = db.bass.tickAt(pat, unit, @intCast(last));
                const b = db.bass.tickAt(pat, unit, @intCast(last + 1));
                const end = origin + a + (b - a) * pat.steps[last].gate / 100 + feel.ticks;
                renderer.emit(tick, end, adjust(step.velocity, feel.velocity), i, step, null);
            }
        }
        return;
    }
    // Chrono's existing grid is the default rhythm for melodic cells.
    for ([_]i64{ index - 1, index, index + 1 }) |k| {
        const feel = feelAt(l, s.seed, lane, k);
        const tick = s.tick(k) + feel.ticks;
        if (tick < lo or tick >= hi) continue;
        const phase: usize = @intCast(@mod(k - ln.rotate, len));
        const role = p.tracks[lane].role;
        const alt = p.flavor.alts[@backingInt(role)] != 0;
        // A sustained pad holds each written chord until the next change.
        const harmony = harmonyFor(p, lane);
        if (role == .chords and harmony.harmonic() and (!alt or p.flavor.alts[2] == 2)) {
            const ctx = harmony.context(s, p.harmony, k * music.ticks_per_step);
            if (!ctx.onset) continue;
            renderer.emit(tick, tick + ctx.remaining, adjust(99, feel.velocity), phase, null, null);
            continue;
        }
        var old = p.generated(s, p.at(s, lane, k), false);
        if (old.count == 0) continue;
        const width = s.tick(k + 1) - s.tick(k);
        const duration = if (!alt) @divTrunc(width * 3, 4) else if (old.gate > 100) @as(i64, p.span(s, lane, old.gate)) * music.ticks_per_step else @divTrunc(width * old.gate, 100);
        if (role == .drums or (!harmony.harmonic() and l.melody == null and l.orbit == null)) {
            var group = Group{ .tick = tick, .end = tick + duration, .velocity = adjust(old.velocity(0), feel.velocity) };
            if (ln.hold != 0) group.end = tick + @as(i64, p.span(s, lane, old.gate)) * music.ticks_per_step;
            p.finish(&old, s, lane);
            for (0..old.count) |j| group.add(old.pitch(j));
            out.groups[out.len] = group;
            out.len += 1;
        } else renderer.emit(tick, tick + duration, adjust(old.velocity(0), feel.velocity), phase, null, null);
    }
}

fn adjust(v: u7, delta: i8) u7 {
    return @intCast(std.math.clamp(@as(i16, v) + delta, 1, 127));
}
fn feelAt(l: Lane, seed: u16, lane: usize, k: i64) r.GroovePoint {
    const groove = r.grooves[l.groove orelse 0].points;
    const n: i64 = @intCast(groove.len);
    var result = groove[@intCast(@mod(k, n))];
    if (l.human > 0) {
        const key = r.randomKey(seed, @intCast(lane), @bitCast(k), 3);
        const width: u64 = 2 * @as(u64, l.human) + 1;
        result.ticks += @as(i16, @intCast(key % width)) - l.human;
        result.velocity += @as(i8, @intCast((key >> 16) % width)) - @as(i8, @intCast(l.human));
    }
    if (k == 0) result.ticks = @max(0, result.ticks);
    return result;
}

const id_size = 24;
const lane_size = 4 * id_size + 6;
pub const size = 3 * id_size + 16 * lane_size;

fn storeId(bytes: []u8, kind: Kind, index: ?u8) void {
    if (index) |i| {
        const id = entry(kind, i).id;
        @memcpy(bytes[0..id.len], id);
    }
}

fn readId(bytes: []const u8, kind: Kind, out: *?u8) bool {
    const id = std.mem.sliceTo(bytes[0..id_size], 0);
    if (id.len == 0) return true;
    out.* = find(kind, id) orelse return false;
    return true;
}

pub fn encode(self: *const Generator, bytes: *[size]u8) void {
    @memset(bytes, 0);
    storeId(bytes, .chords, self.progression);
    storeId(bytes[id_size..], .formula, self.formula);
    storeId(bytes[id_size * 2 ..], .scale, self.scale);
    for (self.lanes, 0..) |l, i| {
        const row = bytes[3 * id_size + i * lane_size ..][0..lane_size];
        inline for (.{ Kind.melody, Kind.bass, Kind.rhythm, Kind.groove }, 0..) |kind, j| storeId(row[j * id_size ..], kind, @field(l, @tagName(kind)));
        @memcpy(row[4 * id_size ..], &[_]u8{ @backingInt(l.transform), @intFromBool(l.ping), l.human, l.orbit orelse 255, l.interval, l.phrase });
    }
}

pub fn decode(bytes: *const [size]u8, p: *const Pattern) ?Generator {
    var g = Generator{};
    if (!readId(bytes, .chords, &g.progression) or !readId(bytes[id_size..], .formula, &g.formula) or !readId(bytes[2 * id_size ..], .scale, &g.scale)) return null;
    if (g.progression != null and g.scale != null) return null;
    for (&g.lanes, 0..) |*l, i| {
        const row = bytes[3 * id_size + i * lane_size ..][0..lane_size];
        inline for (.{ Kind.melody, Kind.bass, Kind.rhythm, Kind.groove }, 0..) |kind, j| if (!readId(row[j * id_size ..], kind, &@field(l, @tagName(kind)))) return null;
        const flags = row[4 * id_size ..];
        if (flags[0] > 3 or flags[1] > 1 or flags[2] > 24 or (flags[3] != 255 and flags[3] > 11) or flags[4] > 12) return null;
        l.transform = @fromBackingInt(@intCast(flags[0]));
        l.ping = flags[1] != 0;
        l.human = flags[2];
        if (flags[3] != 255) l.orbit = flags[3];
        l.interval = flags[4];
        l.phrase = flags[5];
        if (l.phrase > 64 or (l.orbit != null and l.melody != null)) return null;
        if (i >= p.count and l.active()) return null;
        if ((l.melody != null or l.orbit != null) and p.tracks[i].role != .melody) return null;
        if (l.bass != null and p.tracks[i].role != .bass) return null;
    }
    g.prepare();
    return g;
}

test "every catalog choice renders bounded windows, including pre-roll, and round-trips by id" {
    const expect = std.testing.expect;
    var w = Window{};
    const s = music.Settings{ .swing = 50, .root = 11, .scale = 9, .length = 6, .melody = 100 };
    for (std.enums.values(Kind)) |kind| {
        for (0..count(kind)) |i| {
            var p = Pattern{};
            const lane: usize = switch (kind) {
                .bass => 1,
                .rhythm, .groove => 3,
                .chords, .formula, .scale => 2,
                else => 0,
            };
            const c = Choice{ .kind = kind, .index = @intCast(i), .lane = lane, .human = 24, .transform = .retrograde_inversion, .ping = true };
            try expect(change(&p, s, .{ .apply = c }));
            var data: [size]u8 = undefined;
            p.generator.encode(&data);
            try std.testing.expectEqualDeep(p.generator, decode(&data, &p).?);
            const first = if (kind == .kits) @as(usize, 4) else if (kind == .compose) 0 else lane;
            const last = if (kind == .kits or kind == .compose) p.count else lane + 1;
            for (first..last) |l| {
                if (kind == .rhythm or kind == .bass) {
                    p.generator.lanes[l].groove = 5;
                    p.generator.lanes[l].human = 24;
                }
                var n: usize = 0;
                var k: i64 = -2;
                while (k < 100) : (k += 1) {
                    window(&p, s, l, k, &w);
                    var frozen = w.cell();
                    frozen.manual = true;
                    try expect(frozen.valid(l));
                    for (w.groups[0..w.len]) |group| {
                        try expect(group.tick >= s.tick(k) and group.tick < s.tick(k + 1));
                        try expect(group.end > group.tick and group.len > 0 and group.len <= 8);
                        n += 1;
                    }
                }
                try expect(n > 0);
            }
        }
    }
}

test "generator keys pin one lane at a time while manual notes, drums and chord follow stay intact" {
    var p = Pattern{};
    const s = music.Settings{ .root = 0, .scale = 0, .mode = 1, .melody = 100, .bass = 100, .chords = 100, .key = 7, .chord = 1 << 7 };
    const lead = p.at(s, 0, 0);
    const bass = p.at(s, 1, 0);
    const chords = p.at(s, 2, 0);
    const drums = p.at(s, 3, 0);
    const held = p.cell(s, chords);
    const kit = p.cell(s, drums);
    try std.testing.expectEqual(7, p.cell(s, lead).pitch(0) % 12);
    try std.testing.expectEqual(43, p.cell(s, bass).pitch(0));
    p.keys[1] = .{ .tonic = 3, .scale = 1 };
    try std.testing.expectEqual(39, p.cell(s, bass).pitch(0));
    try std.testing.expectEqual(7, p.cell(s, lead).pitch(0) % 12);
    p.keys[0] = .{ .tonic = 10, .scale = 2 };
    try std.testing.expectEqual(70, p.cell(s, lead).pitch(0));
    try std.testing.expectEqual(held, p.cell(s, chords));
    try std.testing.expectEqual(kit, p.cell(s, drums));
    p.cells[0][0] = .{ .manual = true };
    p.cells[0][0].add(65, 80);
    p.keys[1] = null;
    try std.testing.expectEqual(43, p.cell(s, bass).pitch(0));
    try std.testing.expectEqual(65, p.cell(s, lead).pitch(0));
    // Turning on a rest in the lowest register still offers a held note.
    p.tracks[1].octave = -4;
    p.cells[1][8] = .{ .manual = true };
    const rest = p.at(s, 1, 8);
    p.edit(s, rest, .toggle, 0, 0);
    try std.testing.expectEqual(7, p.cell(s, rest).pitch(0));
    try std.testing.expect(!(Pattern.Key{ .tonic = 12, .scale = 0 }).valid());
    try std.testing.expect(!(Pattern.Key{ .tonic = 0, .scale = music.scales.len }).valid());
}

test "generator keys on styled lanes keep the groove while leaving and rejoining held chords" {
    var p = Pattern{};
    var s = @import("flavor.zig").apply(&p, .{}, .techno, 8222);
    s.key = 7;
    s.chord = 1 << 7;
    for (0..2) |lane| {
        p.generator.lanes[lane].groove = 1;
        const key = Pattern.Key{ .tonic = 1, .scale = 9 };
        const local = music.sets[key.scale].transpose(key.tonic);
        var heard: usize = 0;
        for (0..s.steps()) |i| {
            var a = Window{};
            var b = Window{};
            window(&p, s, lane, @intCast(i), &a);
            p.keys[lane] = key;
            window(&p, s, lane, @intCast(i), &b);
            p.keys[lane] = null;
            try std.testing.expectEqual(a.len, b.len);
            for (a.groups[0..a.len], b.groups[0..b.len]) |held, own| {
                try std.testing.expectEqual(held.tick, own.tick);
                try std.testing.expectEqual(held.end, own.end);
                try std.testing.expectEqual(7, held.notes[0] % 12);
                try std.testing.expect(local.contains(own.notes[0]));
                heard += 1;
            }
        }
        try std.testing.expect(heard > 0);
    }
}

test "generator keys drive library melody and bass in playback and preview across progression changes" {
    var p = Pattern{};
    p.generator.lanes[0].melody = find(.melody, "alberti").?;
    p.generator.lanes[1].bass = find(.bass, "lament_bass").?;
    const reference = p;
    p.generator.progression = find(.chords, "ii_v_i").?;
    p.keys = .{ .{ .tonic = 9, .scale = 1 }, .{ .tonic = 5, .scale = 2 } };
    const s = music.Settings{ .root = 2, .scale = 0, .swing = 0, .melody = 100, .bass = 100, .key = 7, .chord = 1 << 7 };
    for (p.keys, 0..) |key, lane| {
        var local = s.stored();
        local.root = key.?.tonic;
        local.scale = key.?.scale;
        var heard: usize = 0;
        for (0..16) |step| {
            const i: i64 = @intCast(step);
            const expected = reference.cell(local, reference.at(local, lane, i));
            try std.testing.expectEqual(expected, p.cell(s, p.at(s, lane, i)));
            var attacks = Pattern.Attacks{};
            p.laneNotes(s, lane, i, 0, &attacks);
            if (expected.count > 0) {
                try std.testing.expect(attacks.count > 0);
                try std.testing.expectEqual(expected.pitch(0), attacks.items[0].note.pitch);
                heard += 1;
            }
        }
        try std.testing.expect(heard > 1);
        p.keys[lane] = null;
        try std.testing.expectEqual(7, p.cell(s, p.at(s, lane, 0)).pitch(0) % 12);
    }
}

test "progression follows tonic and exact seventh chords, without truncating playback to a pad" {
    var p = Pattern{};
    p.generator.progression = find(.chords, "ii_v_i").?;
    const s = music.Settings{ .root = 0, .melody = 0, .bass = 0, .drums = 0 };
    var batch = Pattern.Attacks{};
    for ([_]u8{ 0, 8, 16 }, [_]u8{ 2, 7, 0 }) |i, root| {
        p.attacks(s, i, 0, &batch);
        try std.testing.expectEqual(4, batch.count);
        try std.testing.expectEqual(root, batch.items[0].note.pitch % 12);
        try std.testing.expectEqual(if (i == 16) @as(i64, 7680) else (i + @as(i64, 8)) * 240, batch.items[0].end);
    }
    p.generator.progression = find(.chords, "cadential_64").?;
    try std.testing.expectEqual(7, p.generator.context(s, p.harmony, 0).chord.bass_pc.?);
    try std.testing.expectEqual(9, p.generator.context(.{ .root = 2 }, p.harmony, 0).chord.bass_pc.?);
}

test "native bass ties and rhythm subdivisions retain their exact PPQ timing" {
    var p = Pattern{};
    const s = music.Settings{ .root = 0, .scale = 0, .swing = 0 };
    p.generator.lanes[1].bass = find(.bass, "lament_bass").?;
    var w = Window{};
    window(&p, s, 1, 0, &w);
    try std.testing.expectEqual(1920, w.groups[0].end);
    window(&p, s, 1, 1, &w);
    try std.testing.expectEqual(0, w.len);
    window(&p, s, 1, 8, &w);
    try std.testing.expectEqual(35, w.groups[0].notes[0]);
    const id = find(.rhythm, "septuplet").?;
    p.generator.lanes[3].rhythm = id;
    var buf: [r.max_window_scratch]r.Trigger = undefined;
    const events = try r.renderWindow(db.drums.patterns[id], .{ .lane_id = 3, .seed = s.seed }, 0, 3840, &buf);
    var n: usize = 0;
    for (0..16) |k| {
        window(&p, s, 3, @intCast(k), &w);
        for (w.groups[0..w.len]) |group| {
            try std.testing.expectEqual(@as(i64, @intCast(events[n].on_tick)), group.tick);
            try std.testing.expectEqual(@as(i64, @intCast(events[n].off_tick)), group.end);
            n += 1;
        }
    }
    try std.testing.expectEqual(events.len, n);
}

test "sparse rhythm advances through Alberti pitches on hits and survives seeks" {
    var p = Pattern{};
    const s = music.Settings{ .root = 0, .scale = 0, .swing = 0 };
    p.generator.lanes[0] = .{ .melody = find(.melody, "alberti").?, .rhythm = find(.rhythm, "march_24").? };
    var w = Window{};
    for ([_]usize{ 1, 0, 1, 3, 2 }) |j| {
        const k: i64 = @intCast(j * 4);
        window(&p, s, 0, k, &w);
        const ctx = p.generator.context(s, p.harmony, k * music.ticks_per_step);
        try std.testing.expectEqual(1, w.len);
        try std.testing.expectEqual(fit(classicalPitch(p.generator.lanes[0], ctx, j)), w.groups[0].notes[0]);
    }
}

test "mirroring a lane inverts compound intervals around a single axis" {
    var p = Pattern{};
    for ([_]u7{ 48, 67, 76 }, 0..) |pitch, i| {
        p.cells[0][i].manual = true;
        p.cells[0][i].add(pitch, 100);
    }
    try std.testing.expect(change(&p, .{ .melody = 0 }, .{ .mirror = .{ .lane = 0, .axis = 2 } }));
    for ([_]u7{ 76, 57, 48 }, 0..) |pitch, i| try std.testing.expectEqual(pitch, p.cells[0][i].pitch(0));
}

test "catalog progressions follow alternate chord attacks, bass motion and voice count" {
    var p = Pattern{};
    var s = @import("flavor.zig").apply(&p, .{ .root = 0 }, .garage, 12);
    p.generator.progression = find(.chords, "ii_v_i").?;
    p.flavor.alts = .{ 1, 1, 1, 0 };
    var w = Window{};
    for (1..8) |n| {
        s.voices = @intCast(n);
        window(&p, s, 2, 0, &w);
        try std.testing.expectEqual(0, w.len);
        window(&p, s, 2, 2, &w);
        try std.testing.expectEqual(1, w.len);
        try std.testing.expectEqual(n, w.groups[0].len);
        try std.testing.expectEqual(n, w.cell().count);
    }
    window(&p, s, 1, 0, &w);
    const root = w.cell().pitch(0);
    window(&p, s, 1, 2, &w);
    try std.testing.expectEqual(root + 12, w.cell().pitch(0));
    try std.testing.expect(change(&p, s, .{ .bake = 2 }));
    try std.testing.expectEqual(7, p.cells[2][2].count);
}
