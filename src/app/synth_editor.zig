//! Track-backed hardware editors. The bundled widgets own the addresses and
//! the session owns the controls. A sound holds only values, never routing.
const std = @import("std");
const Midi = @import("midi.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Widget = @import("widget.zig");
const Profiles = @import("midi_profiles.zig");
const eq = std.ascii.eqlIgnoreCase;

pub const Model = enum {
    deepmind,
    deepmind_nrpn,
    opsix,

    pub fn title(model: Model) []const u8 {
        return switch (model) {
            .deepmind => "DeepMind 12",
            .deepmind_nrpn => "DeepMind 12 NRPN",
            .opsix => "opsix",
        };
    }

    pub fn company(model: Model) []const u8 {
        return if (model == .opsix) "Korg" else "Behringer";
    }

    pub fn profile(model: Model) *const Profiles.Profile {
        return Profiles.match(if (model == .opsix) "opsix" else "DeepMind 12").?;
    }

    pub fn matches(model: Model, name: []const u8, side: Midi.Side) bool {
        return base(model, name, side) != null;
    }
};

pub fn identify(name: []const u8) ?Model {
    for (std.enums.values(Model)) |model| if (std.mem.eql(u8, name, model.title())) return model;
    return null;
}

// CoreMIDI can append "(4)" to an otherwise exact model name. Retain that
// suffix when pairing ports. Never bind a DIN passthrough by substring.
fn split(name: []const u8) usize {
    if (!std.mem.endsWith(u8, name, ")")) return name.len;
    const at = std.mem.findScalarLast(u8, name, '(') orelse return name.len;
    if (at + 2 >= name.len) return name.len;
    for (name[at + 1 .. name.len - 1]) |b| if (!std.ascii.isDigit(b)) return name.len;
    return at;
}
fn base(model: Model, name: []const u8, side: Midi.Side) ?[]const u8 {
    var n = std.mem.trimEnd(u8, name[0..split(name)], " ");
    const maker = model.company();
    if (std.ascii.startsWithIgnoreCase(n, maker) and n.len > maker.len and n[maker.len] == ' ') n = n[maker.len + 1 ..];
    if (model == .opsix) {
        const suffix: []const u8 = if (side == .in) " KBD/KNOB" else " SOUND";
        if (std.ascii.endsWithIgnoreCase(n, suffix)) n = n[0 .. n.len - suffix.len];
        for ([_][]const u8{ "opsix", "opsix module", "opsix SE", "opsix mkII", "opsix mk II", "opsix mk2" }) |label| if (eq(n, label)) return label;
    } else {
        for ([_][]const u8{ "DeepMind12", "DeepMind 12", "DeepMind12D", "DeepMind 12D" }) |label| if (eq(n, label)) return label;
    }
    return null;
}
pub fn paired(model: Model, input: []const u8, output: []const u8) bool {
    const a = base(model, input, .in) orelse return false;
    const b = base(model, output, .out) orelse return false;
    return eq(a, b) and eq(input[split(input)..], output[split(output)..]);
}
fn numbered(model: Model, name: []const u8, side: Midi.Side) bool {
    const i = std.mem.findScalarLast(u8, name, ' ') orelse return false;
    if (i + 1 == name.len) return false;
    for (name[i + 1 ..]) |c| if (!std.ascii.isDigit(c)) return false;
    return model.matches(name[0..i], side);
}

pub fn port(model: Model, m: *const Midi, side: Midi.Side) ?u8 {
    const slots = m.slots.getPtrConst(side);
    var found: ?u8 = null;
    for (slots.items[0..slots.count], 0..) |*s, i| {
        if (i == Midi.own or s.endpoint == 0) continue;
        const label = s.name.text();
        if (model.matches(label, side)) {
            if (found != null) return null;
            found = @intCast(i);
        } else if (numbered(model, label, side)) {
            // Includes a numbered second instance. No automatic guessing.
            return null;
        }
    }
    return found;
}

pub const Ports = struct {
    model: Model,
    input: u8,
    output: u8,
    source: u32,
    destination: u32,
    uid: i32,
    output_uid: i32,

    pub fn find(model: Model, m: *const Midi) ?Ports {
        const i = port(model, m, .in) orelse return null;
        const o = port(model, m, .out) orelse return null;
        const src = &m.slots.getPtrConst(.in).items[i];
        const dst = &m.slots.getPtrConst(.out).items[o];
        if (!paired(model, src.name.text(), dst.name.text())) return null;
        return .{ .model = model, .input = i, .output = o, .source = src.endpoint, .destination = dst.endpoint, .uid = src.unique, .output_uid = dst.unique };
    }
    pub fn connected(p: Ports, m: *const Midi) bool {
        return !m.stale.load(.acquire) and std.meta.eql(p, find(p.model, m) orelse return false);
    }
};

pub fn existing(s: *const Session, ch: u4, model: Model) ?*Module {
    for (s.patch.modules.items) |m| {
        if (m.kind == .pigeon and m.get(0) == ch and identify(m.state.pigeon.widget_name.text()) == model) return m;
    }
    return null;
}

pub fn panel(allocator: std.mem.Allocator, m: *const Midi, ch: u4, model: Model) !Widget.Device {
    const ports = Ports.find(model, m) orelse return error.NoSuchPort;
    var d = try layout(allocator, ch, model, m.slots.getPtrConst(.out).items[ports.output].name);
    d.input = m.slots.getPtrConst(.in).items[ports.input].name;
    for (d.pages[0..d.count]) |*page| {
        for (&page.inputs) |*in| if (in.*) |*src| {
            src.device = d.input;
            src.input = ports.uid;
            src.channel = ch;
        };
    }
    return d;
}

/// Existing sessions can be edited offline. This template never binds an input.
pub fn layout(allocator: std.mem.Allocator, ch: u4, model: Model, out: @import("../rack/label.zig")) !Widget.Device {
    const bytes: []const u8 = switch (model) {
        .deepmind => @embedFile("deepmind_widget"),
        .deepmind_nrpn => @embedFile("deepmind_nrpn_widget"),
        .opsix => @embedFile("opsix_widget"),
    };
    var d = try Widget.parse(allocator, bytes, null);
    d.out = out;
    d.channel = ch;
    for (d.pages[0..d.count]) |*page| {
        page.config.name = d.out;
        page.config.channel = ch;
    }
    return d;
}

// Index by documented CC/NRPN address. A missing value preserves the
// corresponding control, including performance CCs absent from a Korg read.
pub const Sound = struct {
    model: Model,
    values: [128]?u14 = @splat(null),

    pub fn track(s: *Session, p: *Module, model: Model) !Sound {
        const d = try layout(s.engine.alloc, @intCast(p.get(0)), model, p.state.pigeon.name);
        var room: [Session.longest]u32 = undefined;
        const ids = try Widget.check(s, p, &d, &room);
        var sound = Sound{ .model = model };
        for (ids, d.pages[0..d.count]) |id, *page| {
            const m = s.patch.find(id).?;
            for (page.config.slots, 0..) |slot, j| if (slot.mode != .off) {
                sound.values[slot.number] = @intCast(m.get(j));
            };
        }
        return sound;
    }
    pub fn apply(sound: *const Sound, s: *Session, p: *Module) !void {
        var d = try layout(s.engine.alloc, @intCast(p.get(0)), sound.model, p.state.pigeon.name);
        var room: [Session.longest]u32 = undefined;
        const ids = try Widget.check(s, p, &d, &room);
        var changed = false;
        for (ids, d.pages[0..d.count]) |id, *page| {
            const m = s.patch.find(id).?;
            for (page.config.slots, 0..) |slot, j| if (slot.mode != .off) {
                const old: u14 = @intCast(m.get(j));
                page.values[j] = sound.values[slot.number] orelse old;
                changed = changed or page.values[j] != old;
            };
        }
        if (changed) try Widget.apply(s, p, &d);
    }
    pub fn blend(a: *const Sound, b: *const Sound, amount: u8) ?Sound {
        if (a.model != b.model or amount > 100) return null;
        if (amount == 0) return a.*;
        if (amount == 100) return b.*;
        var result = Sound{ .model = a.model };
        for (a.values, b.values, 0..) |left, right, i| {
            const x: u32 = left orelse continue;
            const y: u32 = right orelse continue;
            result.values[i] = if (a.model == .opsix and (i == 65 or i == 70)) (if (amount < 50) left else right) else @as(u14, @intCast((x * (100 - amount) + y * amount + 50) / 100));
        }
        return result;
    }
};
test {
    _ = @import("opsix_read.zig");
    _ = @import("deepmind_read.zig");
}
