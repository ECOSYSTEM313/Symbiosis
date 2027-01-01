//! Native devices with an editable, single-output counterpart in the Lab.
//! Each starter isolates part of its source. Only the controls they have in
//! common are carried over. A starter's extra sources remain editable.
const std = @import("std");
const protein = @import("protein");
const Module = @import("../../rack/module.zig");
const Session = @import("../session.zig");

const Unit = enum { raw, tenths, hundredths, beats, milliseconds, db };
const Link = struct { []const u8, []const u8, Unit };

fn links(kind: Module.Kind) []const Link {
    return switch (kind) {
        .burst_gate => &.{
            .{ "hits", "HITS", .raw }, .{ "gap", "GAP MS", .milliseconds }, .{ "width", "WIDTH", .hundredths },
        },
        .hammerhead => &.{
            .{ "root", "PITCH HZ", .raw }, .{ "bend", "SWEEP", .hundredths }, .{ "hold", "HOLD MS", .tenths },
            .{ "fall", "FALL MS", .raw },  .{ "tail", "DECAY MS", .raw },
        },
        .monster_clap => &.{ .{ "hands", "LAYERS", .raw }, .{ "tail", "DECAY", .raw } },
        .flecks => &.{
            .{ "threshold", "THRESH DB", .db },     .{ "size", "SIZE MS", .raw },
            .{ "reverse", "REVERSE", .hundredths }, .{ "level", "MIX", .hundredths },
        },
        .shuffle_s6 => &.{
            .{ "beats", "SYNC", .beats },       .{ "speed", "RATE HZ", .hundredths },
            .{ "pairs", "PAIRS", .raw },        .{ "swing", "SWING", .hundredths },
            .{ "width", "WIDTH", .hundredths }, .{ "offset", "OFFSET", .hundredths },
        },
        .stutter_p4 => &.{
            .{ "beats", "SYNC", .beats },         .{ "speed", "RATE HZ", .hundredths },
            .{ "slices", "STEPS", .raw },         .{ "repeats", "REPEATS", .raw },
            .{ "reverse", "REVERSE", .raw },      .{ "width", "WIDTH", .hundredths },
            .{ "offset", "OFFSET", .hundredths },
        },
        .polar_j2 => &.{
            .{ "turn", "TURN", .hundredths },    .{ "cv", "CV AMT", .hundredths },
            .{ "xgain", "X GAIN", .hundredths }, .{ "ygain", "Y GAIN", .hundredths },
        },
        .compand_c8 => &.{
            .{ "curve", "CURVE", .hundredths }, .{ "law", "LAW", .raw },        .{ "bits", "BITS", .raw },
            .{ "decode", "DECODE", .raw },      .{ "wet", "MIX", .hundredths },
        },
        .shift_r8 => &.{
            .{ "beats", "SYNC", .beats },    .{ "speed", "RATE HZ", .hundredths },
            .{ "tap", "STEPS", .raw },       .{ "mode", "MODE", .raw },
            .{ "reverse", "REVERSE", .raw }, .{ "feedback", "FEEDBACK", .hundredths },
            .{ "glide", "GLIDE MS", .raw },
        },
        .fan_q7 => &.{
            .{ "bias", "SHIFT", .hundredths }, .{ "spread", "SPREAD", .hundredths },
            .{ "rotate", "ROTATE", .raw },     .{ "limit", "LIMIT", .raw },
            .{ "a", "OFFSET A", .hundredths }, .{ "b", "OFFSET B", .hundredths },
            .{ "c", "OFFSET C", .hundredths }, .{ "d", "OFFSET D", .hundredths },
        },
        .gate_echo_d4 => &.{ .{ "time", "TIME MS", .milliseconds }, .{ "dry", "DRY", .raw } },
        else => &.{},
    };
}
pub fn available(kind: Module.Kind) bool {
    return links(kind).len != 0;
}

/// For a kit, derive from the selected sound without replacing its pad.
pub fn onPanel(s: *const Session, m: *const Module) ?u32 {
    const source = if (m.kind == .drums) s.patch.onPad(m.id, m.chosen) orelse return null else m;
    return if (available(source.kind)) source.id else null;
}

fn cycle(source: *const Module) f64 {
    const sync = source.get(source.settingIndex("SYNC").?);
    return if (sync == 0) 0 else Module.Works.beats[@intCast(sync - 1)];
}

fn value(source: *const Module, link: Link, tempo: f64) f64 {
    const raw: f64 = @floatFromInt(source.get(source.settingIndex(link[1]).?));
    return switch (link[2]) {
        .raw => raw,
        .tenths => raw / 10,
        .db => std.math.clamp(std.math.pow(f64, 10, raw / 20), 0.001, 1),
        .hundredths => raw / 100,
        .beats => cycle(source),
        .milliseconds => if (cycle(source) == 0) raw else std.math.clamp(60000 * cycle(source) / @max(20, tempo), 1, 2000),
    };
}

/// Put the captured values into the declarations, so that resetting a
/// knob or saving the text in the user's library retains the snapshot.
pub fn snapshot(s: *const Session, source: *const Module) ![]u8 {
    const name = switch (source.kind) {
        .monster_clap => "Rain Clap",
        .hammerhead => "Clay Pot",
        .flecks => "Backscatter",
        .burst_gate => "Burst C01 Lab",
        else => Module.describe(source.kind).name,
    };
    const text = for (&protein.library.all) |*entry| {
        const title = protein.library.nameOf(entry.text);
        if (std.mem.eql(u8, title, name) or
            (std.mem.startsWith(u8, title, name) and std.mem.eql(u8, title[name.len..], " Lab"))) break entry.text;
    } else return error.NoSuchShape;
    const alloc = s.engine.alloc;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    const tempo = s.engine.speed();
    var lines = std.mem.splitScalar(u8, text, '\n');
    var copied: usize = 0;
    while (lines.next()) |line| {
        if (out.items.len > 0) try out.append(alloc, '\n');
        var tokens = std.mem.tokenizeAny(u8, line, " \t");
        const key = if (std.mem.eql(u8, tokens.next() orelse "", "knob")) tokens.next() else null;
        const link = for (links(source.kind)) |item| {
            if (std.mem.eql(u8, key orelse "", item[0])) break item;
        } else {
            try out.appendSlice(alloc, line);
            continue;
        };
        while (tokens.next()) |word| if (std.mem.eql(u8, word, "at")) break;
        const old = tokens.next() orelse return error.NoSuchShape;
        const offset = @intFromPtr(old.ptr) - @intFromPtr(line.ptr);
        try out.appendSlice(alloc, line[0..offset]);
        try out.print(alloc, "{d}", .{value(source, link, tempo)});
        try out.appendSlice(alloc, line[offset + old.len ..]);
        copied += 1;
    }
    if (copied != links(source.kind).len) return error.NoSuchShape;
    return out.toOwnedSlice(alloc);
}
