//! A hardware widget is a normal track with a MIDI instrument, optional
//! MIDI Control pages, and a return. Nothing interprets JSON on the audio
//! thread. The track owns the installed controls, graphics and connections.
const std = @import("std");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Session = @import("session.zig");
const Midi = @import("midi.zig");
const Remote = @import("remote.zig");
const Batch = @import("console_tracks.zig").Batch;
const Courier = Module.Courier;
pub const extension = ".symbiosis-widget";
pub const max_pages = 8;
pub const Page = struct {
    config: Courier.Config = .{},
    values: [8]u14 = @splat(0),
    inputs: [8]?Remote.Source = @splat(null),
};

pub const Device = struct {
    name: Label,
    out: Label,
    input: Label = .{},
    channel: u4,
    accent: u32 = 0,
    pair: u8 = 0,
    part: u8 = 0,
    kit: bool = false,
    pads: [16]Label = @splat(.{}),
    pages: [max_pages]Page = @splat(.{}),
    count: usize = 0,

    pub fn links(d: *const Device) usize {
        var n: usize = 0;
        for (d.pages[0..d.count]) |*page| {
            for (page.inputs) |f| n += @intFromBool(f != null);
        }
        return n;
    }

    /// Called inside a batch. The caller owns rollback of all new modules
    /// and remote links. Don't touch the old track before graph publication.
    pub fn connect(d: *const Device, s: *Session, strip: *const Session.Strip) !*Module {
        const owner = strip.module.id;
        const row = for (s.places.items) |place| {
            if (place.id == owner) break place.row;
        } else return error.Gone;
        var head = strip.module;
        for (d.pages[0..d.count]) |*page| {
            const m = try s.put(.courier, row, owner);
            try m.state.courier.configure(page.config);
            for (page.inputs, 0..) |source, i| {
                m.set(i, page.values[i]);
                if (source) |f| _ = try s.remote.join(s.engine.alloc, f, .{ .setting = .{ .id = m.id, .index = @intCast(i) } }, .knob);
            }
            try s.patch.connect(head, head.mouth(), m, 0);
            head = m;
        }
        const m = try s.put(.pigeon, row, owner);
        m.set(7, 1);
        m.set(0, d.channel);
        const p = m.state.pigeon;
        p.name = d.out;
        p.widget_kit = d.kit;
        p.widget_color = d.accent;
        p.widget_name = d.name;
        p.widget_part = d.part;
        p.widget_pair = d.pair;
        p.widget_pads = d.pads;
        try s.patch.connect(head, if (d.kit) Track.first_lane + Track.drum_lane else head.mouth(), m, 0);
        try s.patch.connect(m, 0, strip.channel, 0);
        return m;
    }

    pub fn setup(d: *const Device, strip: *Session.Strip) void {
        if (strip.name.len == 0) strip.name = d.name;
        if (d.input.len != 0) strip.source = .{ .from = .one, .device = d.input, .channel = @as(u5, d.channel) + 1 };
        if (d.kit) {
            strip.keys = Track.drum_lane;
            strip.role = .drums;
        }
    }
};

const Spec = struct {
    version: u8,
    name: []const u8,
    output: []const u8,
    input: []const u8 = "",
    channel: u8 = 1,
    accent: []const u8 = "",
    audio_pair: u8 = 0,
    drums: bool = false,
    pads: []const []const u8 = &.{},
    pages: []const struct {
        title: []const u8,
        accent: []const u8 = "",
        controls: []const struct {
            name: []const u8,
            style: Courier.Style = .knob,
            column: ?u8 = null,
            mode: Courier.Mode = .cc,
            number: u14 = 0,
            pattern: []const u8 = "",
            value: ?u14 = null,
            listen: bool = false,
        },
    } = &.{},
};

fn label(bytes: []const u8) !Label {
    const result = Label.from(bytes);
    if (result.len == 0 or !std.mem.eql(u8, bytes, result.text())) return error.InvalidWidget;
    return result;
}
fn color(hex: []const u8) !u32 {
    if (hex.len == 0) return 0;
    if (hex.len != 7 or hex[0] != '#') return error.InvalidWidget;
    for (hex[1..]) |c| if (!std.ascii.isHex(c)) return error.InvalidWidget;
    return std.fmt.parseInt(u32, hex[1..], 16);
}

pub fn inputPort(m: *const Midi, name: []const u8) ?u8 {
    const list = m.slots.getPtrConst(.in);
    for (list.items[0..list.count], 0..) |*slot, i| {
        if (i != Midi.own and slot.endpoint != 0 and std.mem.eql(u8, name, slot.name.text())) return @intCast(i);
    }
    return null;
}

/// No scripting or arbitrary file access. Reject a bad page before changing
/// the session. An offline input is stored by exact name, never as "any".
pub fn parse(alloc: std.mem.Allocator, bytes: []const u8, midi: ?*const Midi) !Device {
    if (bytes.len > 128 * 1024) return error.InvalidWidget;
    const parsed = try std.json.parseFromSlice(Spec, alloc, bytes, .{});
    defer parsed.deinit();
    const spec = parsed.value;
    if (spec.version != 1 or spec.channel < 1 or spec.channel > 16 or spec.audio_pair > 128 or spec.pages.len > max_pages or
        spec.pads.len > 16 or (!spec.drums and spec.pads.len != 0)) return error.InvalidWidget;
    var device = Device{
        .name = try label(spec.name),
        .out = try label(spec.output),
        .input = if (spec.input.len != 0) try label(spec.input) else .{},
        .channel = @intCast(spec.channel - 1),
        .kit = spec.drums,
        .pair = spec.audio_pair,
        .accent = try color(spec.accent),
        .count = spec.pages.len,
    };
    for (spec.pads, 0..) |name, i| device.pads[i] = try label(name);
    const uid: i32 = if (midi) |m| if (inputPort(m, spec.input)) |i| m.slots.getPtrConst(.in).items[i].unique else 0 else 0;
    for (spec.pages, 0..) |page, k| {
        if (page.controls.len == 0 or page.controls.len > 8) return error.InvalidWidget;
        const bank = &device.pages[k];
        bank.config = .{ .name = device.out, .channel = device.channel, .title = try label(page.title), .accent = try color(page.accent) };
        var taken = std.StaticBitSet(8).empty;
        for (page.controls, 0..) |item, i| {
            var slot = &bank.config.slots[i];
            slot.name = try label(item.name);
            slot.style = item.style;
            slot.mode = item.mode;
            slot.number = item.number;
            if (item.column) |col| {
                if (col < 1 or col > 8 or taken.isSet(col - 1)) return error.InvalidWidget;
                taken.set(col - 1);
                slot.column = @intCast(col - 1);
            }
            if (item.mode == .sysex) slot.pattern = try label(item.pattern) else if (item.pattern.len != 0 or item.mode == .off) return error.InvalidWidget;
            const initial = item.value orelse @as(u14, if (item.mode == .bend) 8192 else 0);
            bank.values[i] = switch (item.mode) {
                .cc => if (initial <= 127) initial << 7 else return error.InvalidWidget,
                .pro800_switch => switch (initial) {
                    0 => 0,
                    64 => Courier.full,
                    else => return error.InvalidWidget,
                },
                .dm_nrpn => if (initial <= 255) Courier.dmValue(@intCast(initial)) else return error.InvalidWidget,
                .xd_cc => if (initial <= 1023) Courier.xdCCValue(@intCast(initial)) else return error.InvalidWidget,
                .xd_user => if (initial <= 100) Courier.xdValue(@intCast(initial)) else return error.InvalidWidget,
                else => initial,
            };
            if (item.listen) {
                if (device.input.len == 0) return error.InvalidWidget;
                const kind: Remote.Kind = switch (item.mode) {
                    .cc, .xd_cc, .pro800_cc, .pro800_switch => .control,
                    .pair => .fine,
                    .nrpn, .dm_nrpn => .nrpn,
                    else => return error.InvalidWidget,
                };
                const top: u14 = switch (item.mode) {
                    // PRO-800 sends a separate fine CC. Follow only the
                    // panel's coarse value on input, never CC + 32.
                    .cc, .pro800_cc, .pro800_switch => 127,
                    .xd_cc => 1023,
                    .dm_nrpn => 255,
                    else => 16383,
                };
                bank.inputs[i] = .{ .device = device.input, .input = uid, .channel = device.channel, .kind = kind, .number = item.number, .top = top };
            }
        }
        try Courier.validate(bank.config);
    }
    return device;
}

test "PRO-800 factory widget preserves 14-bit output and listens to the coarse CC only" {
    const head =
        \\{"version":1,"name":"PRO-800","input":"PRO 800","output":"PRO 800","channel":4,"pages":[{"title":"Tone","controls":[{"name":"Filter","mode":"pro800_cc","listen":true,
    ;
    const tail = "}]}]}";
    const good = try parse(std.testing.allocator, head ++ "\"number\":15,\"value\":9017" ++ tail, null);
    try std.testing.expectEqual(.pro800_cc, good.pages[0].config.slots[0].mode);
    try std.testing.expectEqual(9017, good.pages[0].values[0]);
    try std.testing.expectEqual(1, good.links());
    const link = good.pages[0].inputs[0].?;
    try std.testing.expectEqual(.control, link.kind);
    try std.testing.expectEqualStrings("PRO 800", link.device.text());
    try std.testing.expectEqual(3, link.channel);
    try std.testing.expectEqual(15, link.number);
    try std.testing.expectEqual(127, link.top);
    try std.testing.expectError(error.BadControlNumber, parse(std.testing.allocator, head ++ "\"number\":38" ++ tail, null));
    try std.testing.expectError(error.BadControlNumber, parse(std.testing.allocator, head ++ "\"number\":87" ++ tail, null));
}

test "PRO-800 widget imports switch 0 and 64 as absolute button positions" {
    const head =
        \\{"version":1,"name":"PRO-800","input":"PRO 800","output":"PRO 800","pages":[{"title":"OSC","controls":[{"name":"Saw","mode":"pro800_switch","style":"button","listen":true,
    ;
    const tail = "}]}]}";
    const on = try parse(std.testing.allocator, head ++ "\"number\":48,\"value\":64" ++ tail, null);
    const off = try parse(std.testing.allocator, head ++ "\"number\":48,\"value\":0" ++ tail, null);
    try std.testing.expectEqual(Courier.full, on.pages[0].values[0]);
    try std.testing.expectEqual(0, off.pages[0].values[0]);
    const link = on.pages[0].inputs[0].?;
    try std.testing.expectEqual(.control, link.kind);
    try std.testing.expectEqual(48, link.number);
    try std.testing.expectEqual(127, link.top);
    try std.testing.expectError(error.BadControlNumber, parse(std.testing.allocator, head ++ "\"number\":57" ++ tail, null));
    try std.testing.expectError(error.InvalidWidget, parse(std.testing.allocator, head ++ "\"number\":48,\"value\":127" ++ tail, null));
}

test "minilogue xd high-resolution widget uses one 10-bit source on the actual control number" {
    const head =
        \\{"version":1,"name":"Korg","input":"minilogue xd KBD/KNOB","output":"minilogue xd SOUND","channel":2,"pages":[{"title":"Tone","controls":[{"name":"Cutoff","mode":"xd_cc","listen":true,
    ;
    const tail = "}]}]}";
    const good = try parse(std.testing.allocator, head ++ "\"number\":43,\"value\":1000" ++ tail, null);
    try std.testing.expectEqual(Courier.xdCCValue(1000), good.pages[0].values[0]);
    try std.testing.expectEqual(1, good.links());
    const link = good.pages[0].inputs[0].?;
    try std.testing.expectEqual(.control, link.kind);
    try std.testing.expectEqual(1, link.channel);
    try std.testing.expectEqual(43, link.number);
    try std.testing.expectEqual(1023, link.top);
    try std.testing.expectError(error.BadControlNumber, parse(std.testing.allocator, head ++ "\"number\":63" ++ tail, null));
    try std.testing.expectError(error.InvalidWidget, parse(std.testing.allocator, head ++ "\"number\":44,\"value\":1024" ++ tail, null));
}

test "minilogue xd USER widget imports percentages and rejects out-of-range or incoming assignments" {
    const head =
        \\{"version":1,"name":"Tide Pool","input":"KBD/KNOB","output":"SOUND","pages":[{"title":"USER","controls":[{"name":"Detune","mode":"xd_user",
    ;
    const tail = "}]}]}";
    const good = try parse(std.testing.allocator, head ++ "\"number\":1,\"value\":23" ++ tail, null);
    try std.testing.expectEqual(.xd_user, good.pages[0].config.slots[0].mode);
    try std.testing.expectEqual(23, Courier.xdPercent(good.pages[0].values[0]));
    try std.testing.expectEqual(0, good.links());
    try std.testing.expectError(error.BadControlNumber, parse(std.testing.allocator, head ++ "\"number\":7" ++ tail, null));
    try std.testing.expectError(error.InvalidWidget, parse(std.testing.allocator, head ++ "\"number\":1,\"value\":101" ++ tail, null));
    try std.testing.expectError(error.InvalidWidget, parse(std.testing.allocator, head ++ "\"number\":1,\"listen\":true" ++ tail, null));
}

/// A file can be dropped on an unused MIDI track. Leave nonempty tracks,
/// their source assignments and their clips intact, adding a neighbor.
fn empty(s: *const Session, i: usize) bool {
    if (i >= s.strips.items.len) return false;
    const tr = &s.strips.items[i];
    if (tr.sort() != .midi or tr.under != 0 or tr.source.from != .open or tr.source.channel != 0 or tr.source.zone.mode != .off or tr.line.items.len != 0) return false;
    for (tr.clips) |c| if (c != null) return false;
    for (s.places.items) |place| if (place.owner == tr.module.id and place.id != tr.module.id and place.id != tr.channel.id) return false;
    for (s.patch.cables.items) |c| if (c.from == tr.module.id or c.to == tr.module.id or c.to == tr.channel.id) return false;
    return true;
}

pub fn install(s: *Session, d: *const Device, requested: ?usize) !usize {
    if (s.engine.playing.load(.acquire) or s.recording()) return error.Busy;
    const reuse = if (requested) |i| empty(s, i) else false;
    const n = d.links();
    if (n + s.remote.links.items.len > Remote.most) return error.MapFull;
    try s.remote.links.ensureUnusedCapacity(s.engine.alloc, n);
    const batch = try Batch.begin(s, @intFromBool(!reuse), d.count + @as(usize, if (reuse) 1 else 3));
    errdefer batch.cancel(s);
    const i = if (reuse) requested.? else batch.first;
    if (!reuse) {
        const a = try s.prepareTrack(.midi);
        s.strips.insertAssumeCapacity(a.index, a.strip);
    }
    const tr = &s.strips.items[i];
    _ = try d.connect(s, tr);
    _ = try batch.finish(s);
    d.setup(tr);
    return i;
}

/// Updating a saved track is opt-in and atomic. Refuse a changed assignment
/// or an armed page before changing any values. Labels can be customized.
pub fn check(s: *Session, p: *Module, d: *const Device, room: *[Session.longest]u32) ![]const u32 {
    const strip = s.stripOf(p.id) orelse return error.Gone;
    const ids = s.devices(strip, room);
    if (ids.len != d.count or !std.mem.eql(u8, p.state.pigeon.widget_name.text(), d.name.text())) return error.InvalidWidget;
    for (ids, d.pages[0..d.count]) |id, *page| {
        const m = s.patch.find(id) orelse return error.Gone;
        if (m.kind != .courier) return error.InvalidWidget;
        const c = m.state.courier;
        if (c.armed()) return error.Busy;
        if (c.config.channel != d.channel or !std.mem.eql(u8, c.config.name.text(), d.out.text())) return error.InvalidWidget;
        for (&c.config.slots, &page.config.slots) |*a, *b| {
            if (a.mode != b.mode or a.number != b.number) return error.InvalidWidget;
        }
    }
    return ids;
}

pub fn apply(s: *Session, p: *Module, d: *const Device) !void {
    var room: [Session.longest]u32 = undefined;
    const ids = try check(s, p, d, &room);
    try s.history.mark(s);
    for (ids, d.pages[0..d.count]) |id, *page| {
        const m = s.patch.find(id).?;
        for (&page.config.slots, 0..) |*slot, i| if (slot.mode != .off) {
            m.set(i, page.values[i]);
        };
    }
}
