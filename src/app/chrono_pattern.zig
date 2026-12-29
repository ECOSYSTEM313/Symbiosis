//! The part of a Chrono clip which a style and seed cannot reproduce.
//! Store catalog IDs, never catalog positions or cached chord voicings.
const std = @import("std");
const Pattern = @import("clip").Pattern;
const Track = @import("../rack/track.zig");
const Generator = @FieldType(Pattern, "generator");
const Overlay = @This();

melody: ?[]const u8 = null,
bass: ?[]const u8 = null,
chords: ?[]const u8 = null,
formula: ?[]const u8 = null,
rhythm: [Track.lanes]?[]const u8 = @splat(null),
groove: [Track.lanes]?[]const u8 = @splat(null),
steps: []const Step = &.{},

pub const Step = struct {
    lane: u8,
    step: u8,
    cell: u64,
    extra: u64 = 0,
};

fn id(kind: Generator.Kind, index: ?u8) ?[]const u8 {
    return Generator.entry(kind, index orelse return null).id;
}

pub fn capture(a: std.mem.Allocator, c: *const Track.Clip) !?Overlay {
    const g = &c.pattern.generator;
    var saved = Overlay{
        .melody = id(.melody, g.lanes[0].melody),
        .bass = id(.bass, g.lanes[1].bass),
        .chords = id(.chords, g.progression),
        .formula = id(.formula, g.formula),
    };
    var edits: std.ArrayList(Step) = .empty;
    defer edits.deinit(a);
    var active = g.harmonic();
    for (0..Track.lanes) |lane| {
        const l = g.lanes[lane];
        active = active or l.active();
        saved.rhythm[lane] = id(.rhythm, l.rhythm);
        saved.groove[lane] = id(.groove, l.groove);
        // Include out-of-loop edits so the user can shorten and extend a clip.
        for (c.pattern.cells[lane], 0..) |cell, step| {
            if (!cell.manual) continue;
            try edits.append(a, .{
                .lane = @intCast(lane),
                .step = @intCast(step),
                .cell = cell.legacy(),
                .extra = if (cell.velocity(3) > 0) cell.upper() else 0,
            });
        }
    }
    if (!active and edits.items.len == 0) return null;
    saved.steps = try edits.toOwnedSlice(a);
    return saved;
}

fn apply(c: *Track.Clip, lane: usize, kind: Generator.Kind, name: ?[]const u8) !void {
    const index = Generator.find(kind, name orelse return) orelse return error.NewerVersion;
    if (!Generator.change(&c.pattern, c.settings, .{ .apply = .{
        .kind = kind,
        .lane = lane,
        .index = index,
    } })) return error.NotAProject;
}

/// Called on a fresh style, before the slot is published.
pub fn restore(saved: Overlay, c: *Track.Clip) !void {
    const size = c.pattern.cells[0].len;
    if (saved.steps.len > Track.lanes * size) return error.NotAProject;
    for (saved.steps) |edit| {
        if (edit.lane >= Track.lanes or edit.step >= size) return error.NotAProject;
        const dest = &c.pattern.cells[edit.lane][edit.step];
        if (dest.manual) return error.NotAProject;
        var cell = Pattern.Cell.fromLegacy(edit.cell);
        if (edit.extra != 0 and !cell.extend(edit.extra, edit.lane)) return error.NotAProject;
        if (!cell.manual or !cell.valid(edit.lane)) return error.NotAProject;
        dest.* = cell;
    }
    try apply(c, 0, .melody, saved.melody);
    try apply(c, 1, .bass, saved.bass);
    try apply(c, 2, .chords, saved.chords);
    try apply(c, 2, .formula, saved.formula);
    for (0..Track.lanes) |lane| {
        try apply(c, lane, .rhythm, saved.rhythm[lane]);
        try apply(c, lane, .groove, saved.groove[lane]);
    }
}
