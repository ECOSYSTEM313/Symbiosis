const std = @import("std");
const tl = @import("timeline.zig");
const p = @import("presets.zig");
const h = @import("harmony/harmony.zig");
const hc = @import("harmony/catalog.zig");
const hv = @import("harmony/voicing.zig");
const hb = @import("harmony/integration.zig");
const b = @import("bass/bass_engine.zig");
const bc = @import("bass/bass_patterns.zig");
const m = @import("melody/engine.zig");
const r = @import("rhythm/rhythm.zig");
const rc = @import("rhythm/catalog.zig");
const kit = @import("rhythm/kit_engine.zig");
const im = @import("polyphony/imitation.zig");
const motif = @import("polyphony/motifs.zig");
const orch = @import("polyphony/orchestration.zig");
const oc = @import("polyphony/catalog.zig");
const midi = @import("polyphony/midi.zig");
const nav = @import("navigation.zig");
pub const Diagnostics = struct {
    bass_fallbacks: u32 = 0,
    skipped_bass: u32 = 0,
    skipped_melody: u32 = 0,
    approximate_voicings: u32 = 0,
};
pub const HarmonyView = struct { start: u32, end: u32, scale_mask: h.Mask, chord_mask: h.Mask };
pub const Workspace = struct {
    harmonic: [256]h.HarmonicEvent = undefined,
    view: [256]HarmonyView = undefined,
    triggers: [r.max_window_scratch]r.Trigger = undefined,
    bass_notes: [256]b.NoteSpan = undefined,
    motif_notes: [256]im.Span = undefined,
    source: [tl.max_notes]tl.Span = undefined,
    arranged: [tl.max_notes]tl.Span = undefined,
    parts: [tl.roles]orch.Part = undefined,
    // MIDI note messages are reused track by track.
    messages: [tl.max_notes * 2]midi.Message = undefined,
};
pub const Composition = struct {
    notes: []const tl.Span,
    harmony: []const HarmonyView, // one BASE phrase, reflected if applicable
    parts: []const orch.Part,
    duration: u32,
    phrase_duration: u32,
    bpm: u16,
    diagnostics: Diagnostics,
};
fn emit(buf: *tl.Buffer, voice: tl.Role, on: u64, off: u64, n: u7, v: u7, limit: u64) !void {
    const end = @min(off, limit);
    if (on >= end) return;
    if (end > std.math.maxInt(u32)) return error.TimelineOverflow;
    try buf.add(.{ .voice = tl.role(voice), .on = @intCast(on), .off = @intCast(end), .midi = n, .velocity = v });
}
fn tonalRoot(pc: h.Pc, base: u7) u7 {
    return @intCast(@as(u16, base) + @as(u16, pc));
}
fn rootBass(ev: h.HarmonicEvent, buf: *tl.Buffer) !void {
    var t = ev.start_tick;
    while (t < ev.end_tick) : (t += 480) try emit(buf, .bass, t, t + 350, tonalRoot(ev.chord.bass_pc orelse ev.chord.root, 24), 92, ev.end_tick);
}
fn bassLane(c: p.Settings, ev: h.HarmonicEvent, next: h.HarmonicEvent, w: *Workspace, buf: *tl.Buffer, d: *Diagnostics) !void {
    const pattern = bc.get(c.bass).*;
    const ctx = hb.parentContext(ev, next) catch {
        if (!c.root_bass_fallback) return error.UnsupportedBassHarmony;
        d.bass_fallbacks += 1;
        try rootBass(ev, buf);
        return;
    };
    if (ctx.chord_count < pattern.min_chord_tones) {
        if (!c.root_bass_fallback) return error.UnsupportedBassHarmony;
        d.bass_fallbacks += 1;
        try rootBass(ev, buf);
        return;
    }
    const context = b.Harmony{ .chord_degree = ctx.chord_degree, .next_chord_degree = ctx.next_chord_degree, .chord_degrees = ctx.chordSlice() };
    const res = try b.renderCycle(pattern, .{
        .tonic_midi = tonalRoot(ev.key.tonic, 24),
        .scale = ctx.scaleSlice(),
        .harmony = &.{context},
        .chromatic = if (c.strict_scale) .strict else .allow,
        .range = .octave_fold,
    }, &w.bass_notes);
    const cycle = res.cycle_ticks;
    if (cycle == 0) return error.InvalidBassCycle;
    var t = ev.start_tick;
    while (t < ev.end_tick) : (t += cycle) {
        d.skipped_bass += @intCast(res.skipped);
        for (res.spans) |n| try emit(buf, .bass, t + n.on_tick, t + n.off_tick, n.midi, n.velocity, ev.end_tick);
    }
}
fn melodyLane(c: p.Settings, ev: h.HarmonicEvent, next: h.HarmonicEvent, w: *Workspace, buf: *tl.Buffer, d: *Diagnostics) !void {
    var scale: [12]u7 = undefined;
    for (ev.key.scale.intervals, 0..) |x, i| scale[i] = @intCast(x);
    var chord: [12]i8 = undefined;
    var chord_len: usize = 0;
    var degree: i32 = 0;
    if (c.melody.space == .chord) {
        const ctx = try hb.parentContext(ev, next);
        chord_len = ctx.chord_count;
        @memcpy(chord[0..chord_len], ctx.chordSlice());
        degree = ctx.chord_degree;
    }
    var gen = try m.Generator.init(.{
        .scale = scale[0..ev.key.scale.intervals.len],
        .root_midi = tonalRoot(ev.key.tonic, 60),
        .pattern = c.melody,
        .base_degree = degree,
        .chord_degrees = chord[0..chord_len],
        .transform = c.melody_transform,
        .cycles = 4096,
        .range_policy = .octave_fold,
    });
    const rhythm = rc.get(c.melody_rhythm).*;
    var t = ev.start_tick;
    var last: ?u7 = null;
    while (t < ev.end_tick) {
        const end = @min(t + 960, ev.end_tick);
        const ts = try r.renderWindow(rhythm, .{ .seed = c.seed, .lane_id = 100 }, t, end, &w.triggers);
        for (ts) |tr| {
            if (!tr.grace) {
                const event = gen.next() orelse return error.MelodyBudget;
                last = event.midi;
            }
            if (last) |note| try emit(buf, .melody, tr.on_tick, tr.off_tick, note, tr.velocity, ev.end_tick) else {
                d.skipped_melody += 1;
            }
        }
        t = end;
    }
    if (!c.answer_enabled) return;
    const ms = motif.catalog[c.motif_index].steps;
    const entries = &[_]im.Entry{.{ .voice = tl.role(.answer), .delay = 480, .transform = .inversion, .time_num = 1, .time_den = 2, .velocity_percent = 70 }};
    const spans = try im.render(scale[0..ev.key.scale.intervals.len], tonalRoot(ev.key.tonic, 60), ms, entries, &w.motif_notes);
    for (spans) |n| try emit(buf, .answer, ev.start_tick + n.on, ev.start_tick + n.off, n.midi, n.velocity, ev.end_tick);
}
fn drumLane(c: p.Settings, end: u64, w: *Workspace, buf: *tl.Buffer) !void {
    if (!c.drums_enabled) return;
    for (rc.kits[c.drum_kit].lanes, 0..) |id, lane| {
        const pattern = rc.get(id).*;
        // Pulse lanes are pitch triggers, not percussion instruments.
        if (pattern.voice == .pulse) continue;
        var t: u64 = 0;
        while (t < end) {
            const to = @min(t + 960, end);
            const ts = try r.renderWindow(pattern, .{ .seed = c.seed, .lane_id = @intCast(lane), .human_ticks = 3, .human_velocity = 4 }, t, to, &w.triggers);
            for (ts) |tr| try emit(buf, .drums, tr.on_tick, tr.off_tick, kit.defaultMidi(tr.voice), tr.velocity, end);
            t = to;
        }
    }
}
/// Worker-only. Returned slices borrow Workspace and are invalidated on the
/// next generation. On error discard the partially written workspace.
pub fn generate(c: p.Settings, w: *Workspace) !Composition {
    if (c.navigation.axis >= 12 or c.bpm < 20 or c.bpm > 400 or c.drum_kit >= rc.kits.len or c.motif_index >= motif.catalog.len) return error.InvalidSettings;
    var prog = hc.get(c.progression).*;
    if (c.scale_override) |s| prog.scale = hc.scale(s);
    const harmonic = try h.renderProgression(prog, c.navigation.tonic(), if (c.strict_scale) .strict_scale else .allow_chromatic, &w.harmonic);
    const end = harmonic[harmonic.len - 1].end_tick;
    if (end > 960 * 4 * 64) return error.PhraseTooLong;
    var src: tl.Buffer = .{ .data = &w.source };
    var diagnostics: Diagnostics = .{};
    var previous = [_]u7{ 48, 55, 60, 64 };
    for (harmonic, 0..) |event, i| {
        const next = harmonic[(i + 1) % harmonic.len];
        const required = try hv.essentialMask(event.chord, if (event.chord.bass_pc != null) 3 else 4, true);
        const solution = try hv.lead(event.chord, &previous, .{ .voices = 4, .low = 48, .high = 84, .required = required });
        if (!solution.optimal) diagnostics.approximate_voicings += 1;
        @memcpy(&previous, solution.voicing.slice());
        for (solution.voicing.slice()) |note| try emit(&src, .harmony, event.start_tick, event.end_tick, note, 78, end);
        try bassLane(c, event, next, w, &src, &diagnostics);
        try melodyLane(c, event, next, w, &src, &diagnostics);
        w.view[i] = .{ .start = @intCast(event.start_tick), .end = @intCast(event.end_tick), .scale_mask = c.navigation.outputMask(h.scaleMask(event.key)), .chord_mask = c.navigation.outputMask(event.chord.mask) };
    }
    try drumLane(c, end, w, &src);
    if (c.navigation.mirrored) try nav.reflectPhrase(src.slice(), c.navigation.axis);
    const clean = tl.normalize(src.slice());
    var instruments: [tl.roles]orch.Instrument = undefined;
    for (c.instruments, 0..) |id, i| {
        instruments[i] = oc.get(id);
        if ((instruments[i].family == .drums) != (i == tl.role(.drums))) return error.InvalidInstrumentRole;
    }
    const parts = try orch.buildParts(&instruments, &w.parts);
    // Arbitrary section transposition would require also transposing HarmonyView.
    // Reject it here instead of reporting incorrect harmonic metadata.
    for (c.sections) |s| if (s.transpose != 0) return error.UnsupportedSectionTranspose;
    const arranged = try orch.arrange(clean, @intCast(end), parts, c.sections, &w.arranged);
    return .{ .notes = arranged.notes, .parts = parts, .harmony = w.view[0..harmonic.len], .duration = arranged.duration, .phrase_duration = @intCast(end), .bpm = c.bpm, .diagnostics = diagnostics };
}
pub fn encode(c: Composition, w: *Workspace, out: []u8) ![]const u8 {
    return midi.encode(c.parts, c.notes, .{ .bpm = c.bpm, .duration = c.duration }, &w.messages, out);
}
/// Actual worker-to-audio handoff. Slot owns note messages and scalar metadata.
/// No partially generated snapshot is published on failure.
pub const SnapshotExchange = @import("exchange.zig").Exchange(@import("playback.zig").Snapshot);
pub fn publish(c: p.Settings, w: *Workspace, exchange: *SnapshotExchange, revision: u64) !Diagnostics {
    const slot = exchange.begin() orelse return error.SnapshotBusy;
    errdefer exchange.cancel(slot);
    const result = try generate(c, w);
    try exchange.write(slot).load(result.notes, result.parts, result.duration, revision);
    exchange.publish(slot);
    return result.diagnostics;
}
