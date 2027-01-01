//! Plan the whole bank before adding a device or taking controls from a port.
//! Only destinations in this preview change, and existing links are protected.
const std = @import("std");
const Remote = @import("remote.zig");
const Midi = @import("midi.zig");
const Observe = @import("midi_observe.zig");
const Profiles = @import("midi_profiles.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Label = @import("../rack/label.zig");
const Courier = Module.Courier;
const Stack = @import("hardware_stack.zig");
const Target = Remote.Target;
const Plan = @This();

pub const Mode = enum {
    macros,
    bank,
    levels,
    steps,
    navigation,
    clips,
    output,
    factory,
    notes,

    pub fn width(mode: Mode) usize {
        return switch (mode) {
            .steps, .clips => 16,
            .navigation => 5,
            else => 8,
        };
    }
    pub fn pads(mode: Mode) bool {
        return mode == .steps or mode == .navigation or mode == .clips;
    }
    pub fn sends(mode: Mode) bool {
        return mode == .output or mode == .factory or mode == .notes;
    }
    fn wants(mode: Mode, item: Observe.Item, channel: ?u4, profile: ?*const Profiles.Profile, pad_kind: ?Remote.Kind) bool {
        if (item.kind == .control and item.number == 63 and profile == @import("minilogue.zig").profile()) return false;
        if (mode.pads() and pad_kind != null and item.kind != pad_kind.?) return false;
        if (channel) |ch| if (ch != item.channel) return false;
        return switch (mode) {
            .steps, .navigation, .clips => switch (item.kind) {
                .note, .program => true,
                .control => !item.relative(),
                else => false,
            },
            .factory, .notes => false,
            .output => switch (item.kind) {
                // Never turn selector, channel mode, bank change or data
                // entry fragments into free-standing hardware automation.
                .control => !item.relative() and switch (item.number) {
                    0, 6, 32, 38, 96...101, 120...16383 => false,
                    else => true,
                },
                .fine => item.number != 0 and item.number != 6,
                .nrpn => item.number != 16383 and item.top() == 16383 and (profile == null or !profile.?.limited_nrpn),
                else => false,
            },
            else => item.kind != .note and item.kind != .program,
        };
    }
};
pub const Skip = std.StaticBitSet(Observe.capacity);
pub const Line = struct {
    at: ?usize = null,
    from: Remote.Source,
    name: Label,
    relative: bool = false,
    value: u14 = 0,
    target: ?Target = null,

    pub fn label(profile: ?*const Profiles.Profile, kind: Remote.Kind, number: u14) Label {
        if (profile) |p| if (p.label(kind, number)) |name| return .from(name);
        var text: [16]u8 = undefined;
        const src = Remote.Source{ .kind = kind, .number = number };
        return .from(src.text(&text));
    }
};
pub const Options = struct {
    /// The active XL input layer. Never inferred from a CC number.
    xl_template: ?u4 = null,
    mode: Mode = .macros,
    page: usize = 0,
    bank: u2 = 0,
    pads: enum { auto, notes, cc, program } = .auto,
    channel: ?u4 = null,
    skip: Skip = .empty,
    profile: ?*const Profiles.Profile = null,
};

mode: Mode,
lines: [16]Line = undefined,
len: usize = 0,
total: usize = 0,
pages: usize = 1,
page: usize = 0,
problem: ?[]const u8 = null,
layer: ?usize = null,

pub fn preview(s: *const Session, opt: *const Options, input: ?*const Midi.Slot, output: ?*const Midi.Slot, items: []const Observe.Item) Plan {
    const mode = opt.mode;
    var plan = Plan{ .mode = mode };
    if (mode == .notes) {
        const ch = opt.channel orelse if (opt.profile) |p| p.channel else 0;
        plan.lines[0] = .{ .name = .from("Track notes"), .from = .{ .channel = ch } };
        plan.len = 1;
        for (Stack.layers(s, s.open.strip), 0..) |layer, i| {
            if (layer == null and plan.layer == null) plan.layer = i;
        }
        if (plan.layer == null) plan.problem = "This track already has three hardware layers.";
        if (s.mix.preview) plan.problem = "Finish mix preview before adding a layer.";
        if (output) |out| for (s.patch.modules.items) |m| {
            if (m.kind == .pigeon and s.stripOf(m.id) == s.open.strip and m.get(0) == ch and std.mem.eql(u8, m.state.pigeon.name.text(), out.name.text()))
                plan.problem = "This track already plays that port and channel.";
        };
    } else if (mode == .factory) {
        if (opt.profile) |p| plan.pages = @max(1, p.bankCount());
        plan.page = @min(opt.page, plan.pages - 1);
        if (opt.profile) |p| for (p.bankAt(plan.page)) |param| {
            const ch = opt.channel orelse p.channel;
            const value: u14 = for (items) |item| {
                if (item.channel == ch and item.number == param.number and item.kind == param.kind and !item.relative()) break item.value;
            } else if (param.kind == .control) 64 else 8192;
            plan.lines[plan.len] = .{ .from = .{ .channel = ch, .kind = param.kind, .number = param.number }, .name = .from(param.name), .value = value };
            plan.len += 1;
        };
        plan.total = plan.len;
        if (plan.len == 0) plan.problem = "No factory bank for this profile. Try LISTEN.";
    } else {
        if (input == null) {
            plan.problem = "Select a connected MIDI input.";
            return plan;
        }
        // A mixer dump and pad hits may arrive in the same capture. A fader
        // should not toggle a sequencer step when pads are available.
        const pads: ?Remote.Kind = switch (opt.pads) {
            .auto => for (items) |item| {
                if (item.kind == .note and (opt.channel == null or item.channel == opt.channel.?)) break .note;
            } else null,
            .notes => .note,
            .cc => .control,
            .program => .program,
        };
        for (items, 0..) |item, i| if (mode.wants(item, opt.channel, opt.profile, pads) and !opt.skip.isSet(i)) {
            plan.total += 1;
        };
        const width = mode.width();
        plan.pages = (plan.total -| 1) / width + 1;
        plan.page = @min(opt.page, plan.pages - 1);
        var skip = plan.page * width;
        for (items, 0..) |item, i| {
            if (!mode.wants(item, opt.channel, opt.profile, pads) or opt.skip.isSet(i)) continue;
            if (skip > 0) {
                skip -= 1;
                continue;
            }
            if (plan.len == width) break;
            const limit = if (opt.profile) |p| p.top(item.kind, item.number) else null;
            const line = &plan.lines[plan.len];
            const n = plan.len;
            line.* = .{
                .at = i,
                .name = Line.label(opt.profile, item.kind, item.number),
                .from = .{ .device = input.?.name, .input = input.?.unique, .xl_template = opt.xl_template, .channel = item.channel, .kind = item.kind, .number = item.number, .top = if (limit != null and limit.? >= item.high and limit.? != 0) limit.? else item.top() },
                .value = item.value,
                .relative = item.relative(),
            };
            line.target = switch (mode) {
                .steps => .{ .step = @intCast(n) },
                .navigation => .{ .sequence = std.enums.values(@FieldType(Target, "sequence"))[n] },
                .clips => .{ .clip = .{ .id = s.strip().module.id, .scene = @intCast(n) } },
                .levels => if (s.open.strip + n < s.strips.items.len) .{ .setting = .{ .id = s.strips.items[s.open.strip + n].channel.id, .index = 0 } } else break,
                .bank => blk: {
                    const slots = &s.surface.banks[opt.bank].slots;
                    var left = n;
                    for (slots) |*slot| {
                        const m = slot.resolve(s) orelse continue;
                        if (left == 0) break :blk .{ .setting = .{ .id = m.id, .index = slot.index } };
                        left -= 1;
                    }
                    break;
                },
                else => null,
            };
            if (line.target) |to| {
                if (Remote.sortOf(s, to) == null) plan.problem = "Choose a valid destination.";
                if (s.remote.find(to) != null) plan.problem = "Target in use. Unlink it in MAP first.";
                for (plan.lines[0..n]) |prior| if (std.meta.eql(prior.target, line.target)) {
                    plan.problem = "Two slots target the same setting.";
                };
            }
            plan.len += 1;
        }
        if (plan.len == 0) plan.problem = if (mode == .bank and plan.total > 0) "Assign slots in Controls first." else "Move a control or choose another mode.";
    }
    if (mode.sends()) {
        if (plan.len != 0 and output == null) plan.problem = "Select the intended MIDI output.";
        if (s.strip().sort() != .midi or s.strip().under != 0) plan.problem = "Select an unfrozen MIDI track.";
        for (plan.lines[0..plan.len]) |line| if (line.from.channel != plan.lines[0].from.channel) {
            plan.problem = "Choose one channel for MIDI Control.";
        };
    } else {
        if (mode == .macros and s.strip().under != 0) plan.problem = "Choose an unfrozen track.";
        if (s.remote.links.items.len + plan.len > Remote.most) plan.problem = "No room for the entire bank in MAP.";
    }
    return plan;
}

pub const Result = struct { module: ?u32 = null, bank: ?u2 = null };
fn expose(s: *Session, m: *Module, lines: []const Line, name: Label) ?u2 {
    // Only a completely unused bank is eligible, including custom labels.
    for (&s.surface.banks, 0..) |*b, index| {
        if (b.name.len != 0) continue;
        for (b.slots) |slot| {
            if (slot.id != 0 or slot.name.len != 0 or slot.kind != .knob) break;
        } else {
            b.name = name;
            for (lines, 0..) |line, i| {
                const slot = &b.slots[i];
                if (slot.bind(s, m.id, i)) slot.name = line.name;
            }
            return @intCast(index);
        }
    }
    return null;
}
pub fn apply(plan: *const Plan, s: *Session, output: ?*const Midi.Slot) !Result {
    if (plan.problem != null or plan.len == 0) return error.BadBank;
    const lines = plan.lines[0..plan.len];
    if (plan.mode == .notes) {
        const m = try Stack.add(s, s.open.strip, plan.layer.?);
        // No port is assigned until mute and channel are in place. Preserve
        // the existing instrument, MIDI effects and other hardware layers.
        m.set(7, 1);
        m.set(0, lines[0].from.channel);
        m.state.pigeon.name = output.?.name;
        return .{ .module = m.id };
    }
    if (plan.mode.sends()) {
        var cfg = Courier.Config{ .channel = lines[0].from.channel, .name = output.?.name };
        for (lines, 0..) |line, i| {
            cfg.slots[i] = .{ .name = line.name, .number = line.from.number, .mode = switch (line.from.kind) {
                .control => .cc,
                .fine => .pair,
                .nrpn => .nrpn,
                else => return error.BadControlNumber,
            } };
        }
        try Courier.validate(cfg);
        const m = try s.load(s.open.strip, .{ .kind = .courier }, null);
        // Already validated. configure publishes the setup disarmed.
        m.state.courier.configure(cfg) catch unreachable;
        for (lines, 0..) |line, i| m.set(i, if (line.from.kind == .control) @as(i32, line.value) << 7 else line.value);
        return .{ .module = m.id, .bank = expose(s, m, lines, cfg.name) };
    }
    const alloc = s.engine.alloc;
    try s.remote.links.ensureUnusedCapacity(alloc, plan.len);
    const macro = if (plan.mode == .macros) try s.load(s.open.strip, .{ .kind = .macros }, null) else null;
    for (lines, 0..) |line, i| {
        const to = line.target orelse Target{ .setting = .{ .id = macro.?.id, .index = @intCast(i) } };
        const link = s.remote.join(alloc, line.from, to, Remote.sortOf(s, to).?) catch unreachable;
        if (line.relative) link.way = .relative;
        if (macro) |m| if (!line.relative) {
            m.set(i, @intCast((@as(u32, line.value) * Module.Macros.full + line.from.top / 2) / line.from.top));
        };
    }
    if (macro) |m| return .{ .module = m.id, .bank = expose(s, m, lines, lines[0].from.device) };
    return .{};
}
