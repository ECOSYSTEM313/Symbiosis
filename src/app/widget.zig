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
            value: u14 = 0,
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
            if (item.mode == .cc and item.value > 127) return error.InvalidWidget;
            bank.values[i] = if (item.mode == .cc) item.value << 7 else item.value;
            if (item.listen) {
                if (device.input.len == 0) return error.InvalidWidget;
                const kind: Remote.Kind = switch (item.mode) {
                    .cc => .control,
                    .pair => .fine,
                    .nrpn => .nrpn,
                    else => return error.InvalidWidget,
                };
                bank.inputs[i] = .{ .device = device.input, .input = uid, .channel = device.channel, .kind = kind, .number = item.number, .top = if (kind == .control) 127 else 16383 };
            }
        }
        try Courier.validate(bank.config);
    }
    return device;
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
