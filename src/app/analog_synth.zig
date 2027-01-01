//! Four desktop analog synths. The sheet is an offline record of physical
//! positions. Only the performance page and explicit Model D setup send MIDI.
const std = @import("std");
const Session = @import("session.zig");
const Midi = @import("midi.zig");
const Label = @import("../rack/label.zig");
const Module = @import("../rack/module.zig");
const Widget = @import("widget.zig");
const Batch = @import("console_tracks.zig").Batch;

pub const Control = struct {
    name: []const u8 = "",
    choices: []const []const u8 = &.{},
    initial: u8 = 0,

    pub fn max(c: Control) u8 {
        return if (c.name.len == 0) 0 else if (c.choices.len == 0) 100 else @intCast(c.choices.len - 1);
    }
};
pub const Row = struct { title: []const u8, slots: [8]Control };
const waves = &.{ "Triangle", "Tri / saw", "Saw", "Square", "Med pulse", "Narrow pulse" };
const ranges = &.{ "LO", "32'", "16'", "8'", "4'", "2'" };
const toggle = &.{ "Off", "On" };
const model_d = [_]Row{
    .{ .title = "OSC 1 + 2", .slots = .{
        .{ .name = "Osc 1 range", .choices = ranges, .initial = 3 }, .{ .name = "Osc 1 wave", .choices = waves, .initial = 2 },
        .{ .name = "Osc 1 mix", .choices = toggle, .initial = 1 },   .{ .name = "Osc 1 level", .initial = 65 },
        .{ .name = "Osc 2 range", .choices = ranges, .initial = 3 }, .{ .name = "Osc 2 freq", .initial = 50 },
        .{ .name = "Osc 2 wave", .choices = waves, .initial = 2 },   .{ .name = "Osc 2 mix", .choices = toggle },
    } },
    .{ .title = "OSC 3", .slots = .{
        .{ .name = "Osc 2 level" },                                                                                      .{ .name = "Osc 3 range", .choices = ranges },              .{ .name = "Osc 3 freq", .initial = 50 },
        .{ .name = "Osc 3 wave", .choices = &.{ "Triangle", "Rev saw", "Saw", "Square", "Med pulse", "Narrow pulse" } }, .{ .name = "Osc 3 ctrl", .choices = toggle, .initial = 1 }, .{ .name = "Osc 3 mix", .choices = toggle },
        .{ .name = "Osc 3 level" },                                                                                      .{ .name = "Osc mod", .choices = toggle },
    } },
    .{ .title = "MIX + CTRL", .slots = .{
        .{ .name = "Ext input", .choices = toggle }, .{ .name = "Ext level" },                               .{ .name = "Noise mix", .choices = toggle },
        .{ .name = "Noise level" },                  .{ .name = "Noise", .choices = &.{ "White", "Pink" } }, .{ .name = "Tune", .initial = 50 },
        .{ .name = "Mod depth" },                    .{ .name = "Glide" },
    } },
    .{ .title = "FILTER", .slots = .{ .{ .name = "Cutoff", .initial = 70 }, .{ .name = "Emphasis" }, .{ .name = "Contour" }, .{ .name = "Filter mode", .choices = &.{ "LO", "HI" } }, .{ .name = "Filter mod", .choices = toggle }, .{ .name = "Keyboard 1", .choices = toggle }, .{ .name = "Keyboard 2", .choices = toggle }, .{} } },
    .{ .title = "CONTOURS", .slots = .{
        .{ .name = "VCF attack" }, .{ .name = "VCF decay", .initial = 20 }, .{ .name = "VCF sustain", .initial = 70 }, .{ .name = "Filter decay", .choices = toggle },
        .{ .name = "Amp attack" }, .{ .name = "Amp decay", .initial = 20 }, .{ .name = "Amp sustain", .initial = 80 }, .{ .name = "Loud decay", .choices = toggle },
    } },
    .{ .title = "MOD", .slots = .{ .{ .name = "Mod mix" }, .{ .name = "Left source", .choices = &.{ "Osc 3", "Filter EG" } }, .{ .name = "Right source", .choices = &.{ "Noise", "LFO" } }, .{ .name = "LFO rate" }, .{ .name = "LFO shape", .choices = &.{ "Triangle", "Square" } }, .{ .name = "Main out", .choices = toggle }, .{ .name = "Volume" }, .{ .name = "Phones" } } },
};
pub const Model = enum {
    kobol,
    k2,
    model_d,
    cat,
    pub fn title(model: Model) []const u8 {
        return switch (model) {
            .kobol => "KOBOL Expander",
            .k2 => "K-2",
            .model_d => "Model D",
            .cat => "CAT",
        };
    }
    pub fn company(_: Model) []const u8 {
        return "Behringer";
    }
    pub fn words(model: Model) []const u8 {
        return switch (model) {
            .kobol => "kobol expander",
            .k2 => "k2 mk ii mk2",
            .model_d => "modeld boog",
            .cat => "cat duophonic",
        };
    }
    pub fn tint(model: Model) u32 {
        return switch (model) {
            .kobol => 0xff9161,
            .k2 => 0x74c5ff,
            .model_d => 0xfbc269,
            .cat => 0x72e2bf,
        };
    }
    pub fn rows(model: Model) []const Row {
        return switch (model) {
            .kobol => &@import("analog_cat_kobol.zig").kobol,
            .k2 => &@import("analog_k2.zig").k2,
            .model_d => &model_d,
            .cat => &@import("analog_cat_kobol.zig").cat,
        };
    }
    pub fn matches(model: Model, name: []const u8) bool {
        var n = name;
        if (std.ascii.startsWithIgnoreCase(n, "Behringer ")) n = n[10..];
        if (std.ascii.endsWithIgnoreCase(n, " MIDI")) n = n[0 .. n.len - 5];
        if (std.ascii.eqlIgnoreCase(n, model.title())) return true;
        return switch (model) {
            .kobol => std.ascii.eqlIgnoreCase(n, "KOBOL"),
            .model_d => std.ascii.eqlIgnoreCase(n, "MODEL-D"),
            .cat => false,
            .k2 => std.ascii.eqlIgnoreCase(n, "K-2 MK II") or std.ascii.eqlIgnoreCase(n, "K-2 MKII") or std.ascii.eqlIgnoreCase(n, "K-2 MK2"),
        };
    }
    /// CoreMIDI or the port registry can append a number to a second unit.
    /// An unsuffixed name alone cannot tell us which physical unit it was.
    pub fn candidate(model: Model, label: []const u8) bool {
        if (model.matches(label)) return true;
        if (std.mem.findScalarLast(u8, label, ' ')) |pos| {
            if (pos + 1 < label.len and std.ascii.isDigit(label[pos + 1]) and model.matches(label[0..pos])) return true;
        }
        if (std.mem.findScalarLast(u8, label, '(')) |pos| return model.matches(std.mem.trimEnd(u8, label[0..pos], " "));
        return false;
    }
    pub fn ambiguous(model: Model, s: *const Session, port: usize) bool {
        if (!model.matches(s.goals[port].text())) return false;
        for (&s.goals, 0..) |*name, i| {
            if (i != port and name.len != 0 and model.candidate(name.text())) return true;
        }
        return false;
    }
};
pub fn identify(widget: []const u8) ?Model {
    for (std.enums.values(Model)) |model| if (std.mem.eql(u8, widget, model.title())) return model;
    return null;
}
pub fn fromProfile(name: []const u8) ?Model {
    if (!std.mem.startsWith(u8, name, "Behringer ")) return null;
    return identify(name[10..]);
}
pub const Sheet = struct {
    model: Model,
    values: [8][8]u8 = @splat(@splat(0)),
    cables: [3]Label = @splat(.{}),
    pub fn init(model: Model) Sheet {
        var sheet = Sheet{ .model = model };
        for (model.rows(), 0..) |*r, i| for (r.slots, 0..) |c, j| {
            sheet.values[i][j] = c.initial;
        };
        return sheet;
    }
    pub fn valid(sheet: *const Sheet) bool {
        for (sheet.values, 0..) |r, i| for (r, 0..) |value, j| {
            const slots = sheet.model.rows();
            if (value > if (i < slots.len) slots[i].slots[j].max() else @as(u8, 0)) return false;
        };
        for (&sheet.cables) |*label| {
            if (label.len > Label.room or !std.mem.eql(u8, Label.from(label.text()).text(), label.text())) return false;
        }
        return true;
    }
};
pub const Library = @import("synth_library.zig").Store(Model, Sheet, ".patch.json");

pub const Output = struct {
    index: u8,
    endpoint: u32,
    uid: i32,
    name: Label,

    pub fn find(m: *const Midi, model: Model) ?Output {
        if (m.stale.load(.acquire)) return null;
        const slots = m.slots.getPtrConst(.out);
        var result: ?Output = null;
        for (slots.items[0..slots.count], 0..) |*slot, i| {
            if (i == Midi.own or slot.endpoint == 0) continue;
            const label = slot.name.text();
            if (!model.matches(label)) {
                if (model.candidate(label)) return null;
                continue;
            }
            if (result != null) return null;
            result = .{ .index = @intCast(i), .endpoint = slot.endpoint, .uid = slot.unique, .name = slot.name };
        }
        return result;
    }
    pub fn current(out: Output, m: *const Midi, model: Model) bool {
        return std.meta.eql(out, find(m, model) orelse return false) and m.endpoint(out.index) == out.endpoint;
    }
};

pub fn existing(s: *const Session, model: Model, ch: u4) ?*Module {
    for (s.patch.modules.items) |m| if (m.kind == .pigeon and m.get(0) == ch and identify(m.state.pigeon.widget_name.text()) == model and model.matches(m.state.pigeon.name.text())) return m;
    return null;
}
pub fn panel(m: *const Midi, model: Model, ch: u4) !Widget.Device {
    const out = Output.find(m, model) orelse return error.NoSuchPort;
    var d = Widget.Device{ .name = .from(model.title()), .out = out.name, .channel = ch, .accent = model.tint(), .count = 1 };
    const page = &d.pages[0];
    page.config = .{ .name = d.out, .channel = ch, .title = .from("PLAY"), .accent = d.accent };
    page.config.slots[0] = .{ .name = .from("Pitch bend"), .mode = .bend };
    page.values[0] = 8192;
    if (model == .model_d) page.config.slots[1] = .{ .name = .from("Mod wheel"), .mode = .cc, .number = 1, .style = .fader };
    return d;
}
/// Preflight all destinations, then publish the whole group once. Existing
/// tracks on those channels and all their clips are left untouched.
pub fn installAll(s: *Session, m: *const Midi, channels: [4]u4) !usize {
    if (s.engine.playing.load(.acquire) or s.recording()) return error.Busy;
    var list: [4]Widget.Device = undefined;
    var count: usize = 0;
    for (std.enums.values(Model), channels) |model, ch| {
        if (existing(s, model, ch) != null) continue;
        list[count] = try panel(m, model, ch);
        count += 1;
    }
    if (count == 0) return error.AlreadyAdded;
    try s.history.mark(s);
    const batch = try Batch.begin(s, count, 4 * count);
    errdefer batch.cancel(s);
    for (list[0..count], 0..) |*d, i| {
        const a = try s.prepareTrack(.midi);
        std.debug.assert(a.index == batch.first + i);
        s.strips.insertAssumeCapacity(a.index, a.strip);
        _ = try d.connect(s, &s.strips.items[a.index]);
    }
    const first = try batch.finish(s);
    for (list[0..count], 0..) |*d, i| d.setup(&s.strips.items[first + i]);
    return first;
}
// MODEL D Quick Start Guide, System Exclusive Commands. Device ID is
// independent of note channel. No broadcast, reset or calibration commands.
pub const Parameter = enum(u7) {
    priority = 1,
    trigger = 2,
    bend_range = 3,
    transpose = 6,
    curve = 11,
    bend_mode = 12,
    pub fn limit(param: Parameter) u7 {
        return switch (param) {
            .priority, .trigger, .curve => 2,
            .bend_mode => 1,
            .bend_range => 12,
            .transpose => 24,
        };
    }
    pub fn message(param: Parameter, id: u4, value: u7) ?[11]u8 {
        if (value > param.limit()) return null;
        return .{ 0xf0, 0, 0x20, 0x32, 0, id, 0x0a, @backingInt(param), 0, value, 0xf7 };
    }
};
