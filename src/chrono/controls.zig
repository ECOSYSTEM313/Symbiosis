const std = @import("std");
const music = @import("chrono");
const c = @import("clap.zig");
const Settings = music.Settings;
const Deck = @import("deck.zig");

// Index is the stable CLAP parameter ID. Append only.
const Spec = struct {
    field: []const u8,
    name: []const u8,
    max: u16,
    labels: ?[]const []const u8 = null,
    percent: bool = false,
};

const base = [_]Spec{
    .{ .field = "root", .name = "Root", .max = 11, .labels = &music.roots },
    .{ .field = "scale", .name = "Scale", .max = music.scales.len - 1, .labels = &music.scales },
    .{ .field = "seed", .name = "Seed", .max = 65535 },
    .{ .field = "length", .name = "Length", .max = 6, .labels = &.{ "8", "12", "16", "24", "32", "48", "64" } },
    .{ .field = "mode", .name = "Melody generator", .max = 3, .labels = &music.modes },
    .{ .field = "swing", .name = "Swing", .max = 50, .percent = true },
    .{ .field = "melody", .name = "Melody density", .max = 100, .percent = true },
    .{ .field = "bass", .name = "Bass density", .max = 100, .percent = true },
    .{ .field = "chords", .name = "Chord density", .max = 100, .percent = true },
    .{ .field = "drums", .name = "Percussion density", .max = 100, .percent = true },
    .{ .field = "bypass", .name = "Bypass", .max = 1, .labels = &.{ "Off", "On" } },
};

pub const bypass = 10;
pub const first_level = base.len;
pub const pattern = first_level + 12;
pub const drop = pattern + 1;
pub const roll = drop + 1;
pub const mirror = drop + 2;
pub const thin = drop + 3;
pub const gate = drop + 4;
pub const accent = drop + 5;
pub const bank = drop + perform.len;
pub const drum = bank + 1;
pub const pads = drum + 20;
pub const macro = pads + pad_names.len;
pub const scene = macro + 8;
pub const voices = scene + 1;
const pad_names = [_]struct { Deck.Pad, []const u8 }{ .{ .fill, "Fill" }, .{ .roll, "Stutter" }, .{ .hold, "Hold Loop" }, .{ .half, "Half Time" }, .{ .double, "Double Time" }, .{ .reverse, "Reverse" }, .{ .down, "Octave Down" }, .{ .up, "Octave Up" }, .{ .dense, "Dense" }, .{ .thin, "Sparse" }, .{ .gate, "Gate Swell" }, .{ .accent, "Accent Boost" }, .{ .push, "Push" }, .{ .drift, "Drift" } };
const switches = &[_][]const u8{ "Off", "On" };
const perform = [_]Spec{
    .{ .field = "drop", .name = "Perform Drop", .max = 1, .labels = switches },
    .{ .field = "roll", .name = "Perform Hat Roll", .max = 1, .labels = switches },
    .{ .field = "mirror", .name = "Perform Mirror", .max = 1, .labels = switches },
    .{ .field = "thin", .name = "Perform Thin", .max = 100, .percent = true },
    .{ .field = "gate", .name = "Perform Gate", .max = 85, .percent = true },
    .{ .field = "accent", .name = "Perform Accent", .max = 80 },
};

// Lanes 5 to 16 exist for the host even before they are added, so that
// automation written for a lane survives removing and adding it.
pub const specs = blk: {
    var all: [pattern + 1]Spec = undefined;
    for (base, 0..) |spec, i| all[i] = spec;
    for (0..12) |i| {
        const n = std.fmt.comptimePrint("{d}", .{i + 5});
        all[first_level + i] = .{ .field = "lane" ++ n, .name = "Lane " ++ n ++ " density", .max = 100, .percent = true };
    }
    all[pattern] = .{ .field = "pattern", .name = "Pattern", .max = 3, .labels = &.{ "A", "B", "C", "D" } };
    var kit: [20]Spec = undefined;
    for ([_][]const u8{ "Chance", "Evolve", "Rolls", "Ghosts" }, 0..) |name, i| kit[i] = .{ .field = "drum", .name = "Drum " ++ name, .max = 100, .percent = true };
    for ([_][]const u8{ "Kick", "Snare", "Clap", "Closed Hat", "Open Hat", "Perc 1", "Perc 2", "Ride" }, 0..) |name, i| {
        kit[4 + i] = .{ .field = "drum", .name = name ++ " amount", .max = 100, .percent = true };
        kit[12 + i] = .{ .field = "drum", .name = name ++ " chance", .max = 100, .percent = true };
    }
    var switchboard: [pad_names.len]Spec = undefined;
    for (&switchboard, pad_names) |*spec, pad| spec.* = .{ .field = "pad", .name = "Pad " ++ pad[1], .max = 1, .labels = switches };
    var knobs: [8]Spec = undefined;
    for (&knobs, 1..) |*spec, i| spec.* = .{ .field = "macro", .name = std.fmt.comptimePrint("Macro {d}", .{i}), .max = 100, .percent = true };
    break :blk all ++ perform ++ [_]Spec{.{ .field = "bank", .name = "Bank", .max = 7, .labels = &.{ "1", "2", "3", "4", "5", "6", "7", "8" } }} ++ kit ++ switchboard ++ knobs ++ [_]Spec{ .{ .field = "scene", .name = "Scene", .max = 8, .labels = &.{ "None", "1", "2", "3", "4", "5", "6", "7", "8" } }, .{ .field = "voices", .name = "Chord Voices", .max = 7, .labels = &.{ "Auto", "1", "2", "3", "4", "5", "6", "7" } } };
};

/// Perform controls are temporary and shared by every pattern. All others,
/// including the drum kit after them, belong to one.
pub fn live(id: u32) bool {
    return id >= drop and id < bank or id >= pads and id <= scene;
}
/// Controls a take can remember. A knob move is worth keeping if it shapes
/// the sound, and not if it changes the length or the place of the music.
pub fn recorded(id: u32) bool {
    return switch (id) {
        2, 3, 5, bypass, pattern, bank, drop, roll, mirror, scene => false,
        voices => true,
        else => id < pads or id >= macro and id < scene,
    };
}
/// Where a pad's host control sits in `Performance.pads`.
pub fn padBit(id: u32) u32 {
    return Deck.bit(pad_names[id - pads][0]);
}

/// Pattern and Bank are two host controls over one slot number. Change one
/// half and keep the other, so automation of both lands on the same slot.
pub fn choose(slot: u5, id: u32, v: u16) u5 {
    return if (id == bank) @intCast(v << 2 | (slot & 3)) else @intCast((slot & 28) | v);
}

pub fn value(s: Settings, id: u32) ?u16 {
    if (id == bank) return s.slot >> 2;
    if (id == voices) return s.voices;
    if (id >= macro) return if (id < scene) s.performance.macros[id - macro] else if (id == scene) s.performance.scene else null;
    if (id >= pads) return if (id < specs.len) @intFromBool(s.performance.pads & padBit(id) != 0) else null;
    if (id >= drum) return s.drum[id - drum];
    if (id >= drop) {
        inline for (perform, drop..) |spec, i| if (id == i) {
            const v = @field(s.performance, spec.field);
            return if (@TypeOf(v) == bool) @intFromBool(v) else v;
        };
        return null;
    }
    if (id == pattern) return s.slot & 3;
    if (id >= first_level) return if (id < pattern) s.levels[id - first_level] else null;
    inline for (base, 0..) |spec, i| {
        if (id == i) {
            const v = @field(s, spec.field);
            return if (@TypeOf(v) == bool) @intFromBool(v) else v;
        }
    }
    return null;
}

/// Decode a host event into a control and its rounded value.
pub const Change = struct { id: u32, value: u16 };
pub fn decode(header: *const c.Header) ?Change {
    if (header.space != 0 or header.kind != 5 or header.size < @sizeOf(c.ParamValue)) return null;
    const p: *align(1) const c.ParamValue = @ptrCast(header);
    if (!std.math.isFinite(p.value) or p.id >= specs.len) return null;
    return .{ .id = p.id, .value = step(specs[p.id], p.value) };
}

pub fn set(s: *Settings, header: *const c.Header) void {
    if (decode(header)) |change| assign(s, change.id, change.value);
}

/// Every control is stepped. Hosts and bridges can deliver values a hair
/// below an integer, so round to the nearest step instead of truncating.
fn step(spec: Spec, v: f64) u16 {
    return @intFromFloat(std.math.clamp(@round(v), 0, @as(f64, @floatFromInt(spec.max))));
}

pub fn assign(s: *Settings, id: u32, v: u16) void {
    if (id == pattern or id == bank) {
        s.slot = choose(s.slot, id, v);
        return;
    }
    if (id == voices) {
        s.voices = @intCast(v);
        return;
    }
    if (id >= macro) {
        if (id < scene) s.performance.macros[id - macro] = @intCast(v) else if (id == scene) s.performance.scene = @intCast(v);
        return;
    }
    if (id >= pads) {
        if (v != 0) s.performance.pads |= padBit(id) else s.performance.pads &= ~padBit(id);
        return;
    }
    if (id >= drum) {
        s.drum[id - drum] = @intCast(v);
        return;
    }
    if (id >= drop) {
        inline for (perform, drop..) |spec, i| if (id == i) {
            const field = &@field(s.performance, spec.field);
            field.* = if (@TypeOf(field.*) == bool) v != 0 else @intCast(v);
        };
        return;
    }
    if (id >= first_level) {
        if (id < pattern) s.levels[id - first_level] = @intCast(v);
        return;
    }
    inline for (base, 0..) |spec, i| {
        if (id == i) {
            const field = &@field(s, spec.field);
            field.* = if (@TypeOf(field.*) == bool) v != 0 else @intCast(v);
            return;
        }
    }
}

pub fn count(_: *const c.Plugin) callconv(.c) u32 {
    return specs.len;
}

pub fn info(_: *const c.Plugin, id: u32, dest: *c.ParamInfo) callconv(.c) bool {
    if (id >= specs.len) return false;
    const spec = specs[id];
    const stepped = 1;
    const automatable = 1 << 5;
    const requires_process = 1 << 15;
    dest.* = .{
        .id = id,
        .flags = stepped | automatable | requires_process,
        .max = @floatFromInt(spec.max),
        .default = @floatFromInt(value(.{}, id).?),
    };
    if (spec.labels != null) dest.flags |= 1 << 16;
    if (std.mem.eql(u8, spec.field, "bypass")) dest.flags |= 1 << 4;
    @memcpy(dest.name[0..spec.name.len], spec.name);
    return true;
}

pub fn format(_: *const c.Plugin, id: u32, v: f64, buf: [*]u8, size: u32) callconv(.c) bool {
    if (id >= specs.len or !std.math.isFinite(v) or size == 0) return false;
    const spec = specs[id];
    const n = step(spec, v);
    const out = buf[0..size];
    if (id == accent) {
        _ = std.fmt.bufPrintSentinel(out, "{s}{d}", .{ if (n > 40) "+" else "", @as(i32, n) - 40 }, 0) catch return false;
    } else if (id == gate) {
        _ = std.fmt.bufPrintSentinel(out, "{d}%", .{n + 15}, 0) catch return false;
    } else if (spec.labels) |labels| {
        _ = std.fmt.bufPrintSentinel(out, "{s}", .{labels[n]}, 0) catch return false;
    } else {
        _ = std.fmt.bufPrintSentinel(out, "{d}{s}", .{ n, if (spec.percent) "%" else "" }, 0) catch return false;
    }
    return true;
}

pub fn parse(_: *const c.Plugin, id: u32, raw: c.String, out: *f64) callconv(.c) bool {
    if (id >= specs.len) return false;
    const text = std.mem.span(raw);
    if (id == gate or id == accent) {
        const number = if (id == gate and std.mem.endsWith(u8, text, "%")) text[0 .. text.len - 1] else text;
        const displayed = std.fmt.parseInt(i16, number, 10) catch return false;
        const index = @as(i32, displayed) + @as(i32, if (id == gate) -15 else 40);
        if (index < 0 or index > specs[id].max) return false;
        out.* = @floatFromInt(index);
        return true;
    }
    out.* = @floatFromInt(parseText(specs[id], text) orelse return false);
    return true;
}

pub fn setByName(s: *Settings, name: []const u8, text: []const u8) !void {
    for (specs, 0..) |spec, i| {
        if (i >= pattern and i != voices) continue;
        if (!std.mem.eql(u8, name, spec.field)) continue;
        assign(s, @intCast(i), parseText(spec, text) orelse return error.InvalidValue);
        return;
    }
    return error.UnknownControl;
}

fn parseText(spec: Spec, text: []const u8) ?u16 {
    var str = text;
    if (spec.labels) |labels| {
        if (std.mem.eql(u8, spec.field, "scale")) {
            const aliases = .{
                .{ "Diminished", 11 },        .{ "Whole Half", 11 },            .{ "Whole-Half Diminished", 11 },
                .{ "Half Whole", 12 },        .{ "Half-Whole Diminished", 12 }, .{ "Whole-Tone", 13 },
                .{ "Phrygian Dominant", 15 }, .{ "Double Harmonic Major", 16 }, .{ "Bhairav", 16 },
                .{ "In-Sen", 23 },            .{ "Chinese Pentatonic", 26 },    .{ "Todi", 28 },
                .{ "Marwa", 29 },             .{ "Poorvi", 30 },                .{ "Purvi", 30 },
                .{ "Hansadhwani", 33 },
            };
            inline for (aliases) |a| if (std.ascii.eqlIgnoreCase(str, a[0])) return a[1];
        }
        for (labels, 0..) |label, i| {
            if (std.ascii.eqlIgnoreCase(str, label)) return @intCast(i);
        }
        return null;
    }
    if (spec.percent and std.mem.endsWith(u8, str, "%")) str = str[0 .. str.len - 1];
    const n = std.fmt.parseInt(u16, str, 10) catch return null;
    return if (n <= spec.max) n else null;
}

test "stepped host values round to the nearest step and stay in range" {
    const Case = struct { id: u32, value: f64, expected: u16 };
    const cases = [_]Case{
        .{ .id = 10, .value = 0.9999999, .expected = 1 }, // Bypass just under On
        .{ .id = 10, .value = 0.4, .expected = 0 },
        .{ .id = 6, .value = 64.9999, .expected = 65 },
        .{ .id = 6, .value = 64.5, .expected = 65 },
        .{ .id = 0, .value = 10.6, .expected = 11 },
        .{ .id = 0, .value = 11.6, .expected = 11 }, // clamped to max
        .{ .id = 5, .value = -0.4, .expected = 0 },
    };
    for (cases) |case| {
        var s = Settings{};
        var event = c.ParamValue{ .id = case.id, .value = case.value };
        set(&s, &event.header);
        try std.testing.expectEqual(case.expected, value(s, case.id).?);
    }
    var s = Settings{};
    var nan = c.ParamValue{ .id = 6, .value = std.math.nan(f64) };
    set(&s, &nan.header);
    try std.testing.expectEqual(65, s.melody);

    var buf: [16]u8 = undefined;
    try std.testing.expect(format(undefined, 10, 0.9999999, &buf, buf.len));
    try std.testing.expectEqualStrings("On", std.mem.sliceTo(&buf, 0));
    try std.testing.expect(format(undefined, 6, 64.9999, &buf, buf.len));
    try std.testing.expectEqualStrings("65%", std.mem.sliceTo(&buf, 0));
}

test "scale names round-trip across the host and CLI including the legacy diminished alias" {
    var s = Settings{};
    var buf: [64]u8 = undefined;
    for (music.scales, 0..) |name, i| {
        try setByName(&s, "scale", name);
        try std.testing.expectEqual(i, s.scale);
        try std.testing.expect(format(undefined, 1, @floatFromInt(i), &buf, buf.len));
        try std.testing.expectEqualStrings(name, std.mem.sliceTo(&buf, 0));
    }
    try setByName(&s, "scale", "Diminished");
    try std.testing.expectEqual(11, s.scale);
    try setByName(&s, "scale", "half whole");
    try std.testing.expectEqual(12, s.scale);
    try setByName(&s, "scale", "WHOLE TONE");
    try std.testing.expectEqual(13, s.scale);
}
