//! The devices as CLAP plug-ins, https://github.com/free-audio/clap
const std = @import("std");
const abi = @import("clip").clap;
const more = @import("../rack/plugin/clap.zig");
const midi = @import("midi");
const Ring = @import("../rack/ring.zig").Ring;
const Shelf = @import("shelf.zig");
const Core = @import("core.zig");
const Face = @import("face.zig");
const window = @import("window.zig");
const Plugin = abi.Plugin;
const heap = std.heap.smp_allocator;

pub const entry = abi.Entry{ .init = &enter, .deinit = &leaveAll, .get_factory = &getFactory };
fn enter(_: abi.String) callconv(.c) bool {
    return true;
}
fn leaveAll() callconv(.c) void {}
fn getFactory(id: abi.String) callconv(.c) ?*const anyopaque {
    return if (std.mem.eql(u8, std.mem.span(id), "clap.plugin-factory")) &factory else null;
}
const factory = abi.Factory{ .count = &count, .descriptor = &descriptor, .create = &create };
fn count(_: *const abi.Factory) callconv(.c) u32 {
    return @intCast(Shelf.all.len);
}
fn descriptor(_: *const abi.Factory, i: u32) callconv(.c) ?*const abi.Descriptor {
    return if (i < descriptors.len) &descriptors[i] else null;
}
const prefix = "com.deastrobooking.symbiosis.";
const descriptors = blk: {
    @setEvalBranchQuota(200_000);
    var all: [Shelf.all.len]abi.Descriptor = undefined;
    for (&all, Shelf.all) |*x, *d| x.* = .{ .id = prefix ++ d.word, .name = d.name, .vendor = Shelf.maker, .url = Shelf.page, .version = Shelf.version, .description = d.what, .features = featuresOf(d.sort) };
    const made = all;
    break :blk made;
};
fn featuresOf(sort: Shelf.Sort) [*]const ?abi.String {
    return switch (sort) {
        .synth => &[_]?abi.String{ "instrument", "synthesizer", "stereo", null },
        .drum => &[_]?abi.String{ "instrument", "drum-machine", "stereo", null },
        .sampler => &[_]?abi.String{ "instrument", "sampler", "stereo", null },
        .dynamics => &[_]?abi.String{ "audio-effect", "compressor", "stereo", null },
        .tone => &[_]?abi.String{ "audio-effect", "filter", "equalizer", "stereo", null },
        .drive => &[_]?abi.String{ "audio-effect", "distortion", "stereo", null },
        .motion => &[_]?abi.String{ "audio-effect", "phaser", "chorus", "stereo", null },
        .space => &[_]?abi.String{ "audio-effect", "reverb", "delay", "stereo", null },
        .pitch => &[_]?abi.String{ "audio-effect", "pitch-shifter", "stereo", null },
        .strip => &[_]?abi.String{ "audio-effect", "mastering", "stereo", null },
    };
}
/// What the host hears of the window with the next buffer.
const Told = struct { what: enum { hold, turn, leave }, k: usize, share: f32 = 0 };
const Instance = struct {
    plugin: Plugin,
    host: *const abi.Host,
    device: *const Shelf.Device,
    /// Made by `init`.
    core: *Core = undefined,
    ready: bool = false,
    active: bool = false,
    told: Ring(Told, 1024) = .{},
    panes: window.Panes = .{},
    pane: ?*window.Pane = null,

    fn of(p: *const Plugin) *Instance {
        return @ptrCast(@alignCast(p.data));
    }
    fn extension(x: *const Instance, comptime T: type, name: abi.String) ?*const T {
        return @ptrCast(@alignCast(x.host.get_extension(x.host, name)));
    }
    fn many(x: *const Instance) usize {
        return x.core.params.len + @intFromBool(!x.device.instrument());
    }
    fn find(x: *const Instance, id: u32) ?usize {
        if (id == Core.bypass_id) return if (x.device.instrument()) null else x.core.params.len;
        return x.core.indexOf(id);
    }
    fn idOf(x: *const Instance, k: usize) u32 {
        return if (k == x.core.params.len) Core.bypass_id else x.core.params[k].id;
    }
    /// Settings with steps count them, and the others go from 0 to 1.
    fn top(x: *const Instance, k: usize) f64 {
        if (k == x.core.params.len) return 1;
        return @floatFromInt(@max(1, x.core.params[k].steps()));
    }
    /// Audio thread, or the main one while nothing plays.
    fn hear(x: *Instance, e: *const abi.Header) void {
        if (e.space != 0) return;
        const c = x.core;
        const at: usize = e.time;
        switch (e.kind) {
            0, 1, 2 => {
                const n: *const abi.Note = @ptrCast(@alignCast(e));
                if (n.port > 0) return;
                const channel: ?u4 = if (n.channel < 0) null else @intCast(n.channel & 15);
                const pitch: ?u7 = if (n.key < 0 or n.key > 127) null else @intCast(n.key);
                if (e.kind == 0) {
                    if (pitch) |p| c.note(at, true, channel orelse 0, p, n.velocity);
                } else c.lift(at, channel, pitch);
            },
            4 => {
                const n: *const more.Expression = @ptrCast(@alignCast(e));
                const pitch: ?u7 = if (n.key < 0 or n.key > 127) null else @intCast(n.key);
                if (n.what == more.Expression.pressure) c.move(at, if (n.channel < 0) 0 else @intCast(n.channel & 15), midi.pressure, n.value, pitch);
            },
            5 => {
                const p: *const abi.ParamValue = @ptrCast(@alignCast(e));
                const k = x.find(p.id) orelse return;
                c.turn(at, k, p.value / x.top(k));
            },
            10 => {
                const m: *const abi.Midi = @ptrCast(@alignCast(e));
                if (m.port == 0) c.message(at, m.data);
            },
            else => {},
        }
    }
    fn tellAll(x: *Instance, out: *const abi.Output) void {
        while (x.told.pop()) |t| {
            const id = x.idOf(t.k);
            _ = switch (t.what) {
                .turn => out.push(out, &(abi.ParamValue{ .id = id, .value = t.share * x.top(t.k) }).header),
                .hold, .leave => out.push(out, &(abi.Gesture{ .header = .{ .size = @sizeOf(abi.Gesture), .kind = if (t.what == .hold) 7 else 8 }, .id = id }).header),
            };
        }
    }
};
fn create(_: *const abi.Factory, host: *const abi.Host, id: abi.String) callconv(.c) ?*const Plugin {
    const word = std.mem.cutPrefix(u8, std.mem.span(id), prefix) orelse return null;
    const d = Shelf.byWord(word) orelse return null;
    const x = heap.create(Instance) catch return null;
    x.* = .{ .host = host, .device = d, .plugin = .{
        .desc = &descriptors[d - Shelf.all.ptr],
        .data = x,
        .init = &begin,
        .destroy = &destroy,
        .activate = &activate,
        .deactivate = &deactivate,
        .start_processing = &yes,
        .stop_processing = &nothing,
        .reset = &reset,
        .process = &process,
        .get_extension = &getExtension,
        .on_main_thread = &nothing,
    } };
    return &x.plugin;
}
fn yes(_: *const Plugin) callconv(.c) bool {
    return true;
}
fn nothing(_: *const Plugin) callconv(.c) void {}
fn begin(p: *const Plugin) callconv(.c) bool {
    const x = Instance.of(p);
    x.core = Core.create(heap, x.device, 48000) catch return false;
    x.core.host = .{ .context = x, .hold = &hold, .turn = &turn, .leave = &leave, .renewed = &renewed, .changed = &changed, .late = &late };
    x.ready = true;
    return true;
}
fn destroy(p: *const Plugin) callconv(.c) void {
    const x = Instance.of(p);
    if (x.ready) {
        x.core.host = null;
        x.panes.close();
        x.core.destroy();
    }
    heap.destroy(x);
}
fn activate(p: *const Plugin, rate: f64, _: u32, _: u32) callconv(.c) bool {
    const x = Instance.of(p);
    if (rate != x.core.rate) x.core.prepare(rate) catch return false;
    x.active = true;
    return true;
}
fn deactivate(p: *const Plugin) callconv(.c) void {
    const x = Instance.of(p);
    x.active = false;
    x.core.heed();
    x.core.silence();
}
fn reset(p: *const Plugin) callconv(.c) void {
    Instance.of(p).core.silence();
}

// What somebody does in the window. Main thread.
fn tell(o: *anyopaque, t: Told) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    _ = x.told.push(t);
    if (x.extension(abi.HostParams, "clap.params")) |h| h.request_flush(x.host);
}
fn hold(o: *anyopaque, k: usize) void {
    tell(o, .{ .what = .hold, .k = k });
}
fn turn(o: *anyopaque, k: usize, share: f32) void {
    tell(o, .{ .what = .turn, .k = k, .share = share });
}
fn leave(o: *anyopaque, k: usize) void {
    tell(o, .{ .what = .leave, .k = k });
}
fn renewed(o: *anyopaque) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    if (x.extension(abi.HostParams, "clap.params")) |h| h.rescan(x.host, 1);
}
fn changed(o: *anyopaque) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    if (x.extension(abi.HostState, "clap.state")) |h| h.mark_dirty(x.host);
}
/// It may only be different after a new start.
fn late(o: *anyopaque) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    if (x.active) return x.host.request_restart(x.host);
    if (x.extension(more.HostLatency, "clap.latency")) |h| h.changed(x.host);
}

fn process(p: *const Plugin, data: *const abi.Process) callconv(.c) i32 {
    const x = Instance.of(p);
    const list = data.in_events;
    for (0..list.size(list)) |i| if (list.get(list, @intCast(i))) |e| x.hear(e);
    var song = Core.Song{};
    if (data.transport) |t| {
        song.playing = t.flags & abi.Transport.playing != 0;
        if (t.flags & abi.Transport.has_tempo != 0) song.tempo = t.tempo;
        if (t.flags & abi.Transport.has_beats != 0) song.beat = @as(f64, @floatFromInt(t.beats)) / abi.Transport.factor;
    }
    const frames: usize = data.frames_count;
    var in: [4]?[*]const f32 = @splat(null);
    var ins: usize = 0;
    if (!x.device.instrument()) if (data.audio_inputs) |some| {
        const all: [*]const more.Audio = @ptrCast(@alignCast(some));
        for (all[0..@min(2, data.audio_inputs_count)], 0..) |*bus, i| {
            const channels = channelsOf(bus) orelse break;
            in[2 * i] = channels[0];
            in[2 * i + 1] = channels[if (bus.channels > 1) 1 else 0];
            ins = 2 * (i + 1);
        }
    };
    var out: [2]?[*]f32 = @splat(null);
    var outs: usize = 2;
    if (data.audio_outputs) |some| if (data.audio_outputs_count > 0) {
        const bus: *more.Audio = @ptrCast(@alignCast(some));
        if (channelsOf(bus)) |channels| {
            outs = @min(2, bus.channels);
            for (out[0..outs], channels[0..outs]) |*to, y| to.* = y;
            bus.constant = 0;
        }
    };
    x.core.run(frames, song, in[0..ins], out[0..outs]);
    x.tellAll(data.out_events);
    return 1;
}
fn channelsOf(bus: *const more.Audio) ?[*]const [*]f32 {
    return if (bus.channels == 0 or @intFromPtr(@as(?*const anyopaque, @ptrCast(bus.data))) == 0) null else bus.data;
}

fn getExtension(_: *const Plugin, id: abi.String) callconv(.c) ?*const anyopaque {
    const name = std.mem.span(id);
    inline for (.{ .{ "clap.audio-ports", &sounds }, .{ "clap.note-ports", &notes }, .{ "clap.params", &params }, .{ "clap.state", &state }, .{ "clap.latency", &latency }, .{ "clap.tail", &tail } }) |x| if (std.mem.eql(u8, name, x[0])) return x[1];
    if (window.available and std.mem.eql(u8, name, "clap.gui")) return &gui;
    return null;
}
const sounds = more.Ports{ .count = &soundCount, .get = &soundAt };
fn soundCount(p: *const Plugin, in: bool) callconv(.c) u32 {
    const d = Instance.of(p).device;
    return if (!in) 1 else if (d.instrument()) 0 else if (d.side() != null) 2 else 1;
}
fn soundAt(p: *const Plugin, i: u32, in: bool, out: *more.Port) callconv(.c) bool {
    if (i >= soundCount(p, in)) return false;
    // The first one is the main one, and it may use the same place for both ways.
    out.* = .{ .id = i * 2 + @intFromBool(!in), .flags = @intFromBool(i == 0), .channels = 2, .type = "stereo" };
    if (i == 0 and !Instance.of(p).device.instrument()) out.pair = @intFromBool(in);
    put(&out.name, if (!in) "Out" else if (i == 1) "Side" else "In");
    return true;
}
const notes = abi.NotePorts{ .count = &noteCount, .get = &noteAt };
fn noteCount(p: *const Plugin, in: bool) callconv(.c) u32 {
    return @intFromBool(in and Instance.of(p).device.instrument());
}
fn noteAt(p: *const Plugin, i: u32, in: bool, out: *abi.PortInfo) callconv(.c) bool {
    if (i >= noteCount(p, in)) return false;
    // Its own notes and those of MIDI. Only the latter have wheels.
    out.* = .{ .id = 0, .supported = 1 | 2, .preferred = 2 };
    put(&out.name, "MIDI");
    return true;
}
fn put(to: []u8, text: []const u8) void {
    const n = @min(text.len, to.len - 1);
    @memcpy(to[0..n], text[0..n]);
    to[n] = 0;
}
const params = abi.Params{ .count = &paramCount, .get_info = &paramInfo, .get_value = &getValue, .value_to_text = &toText, .text_to_value = &fromText, .flush = &flush };
fn paramCount(p: *const Plugin) callconv(.c) u32 {
    return @intCast(Instance.of(p).many());
}
fn paramInfo(p: *const Plugin, i: u32, out: *abi.ParamInfo) callconv(.c) bool {
    const x = Instance.of(p);
    if (i >= x.many()) return false;
    const can_automate = 1 << 5;
    if (i == x.core.params.len) {
        out.* = .{ .id = Core.bypass_id, .flags = 1 | 1 << 4 | can_automate, .max = 1, .default = 0 };
        put(&out.name, "Bypass");
        return true;
    }
    const s = &x.core.params[i];
    out.* = .{ .id = s.id, .flags = can_automate, .max = x.top(i), .default = s.begins * x.top(i) };
    if (s.steps() > 0) out.flags |= 1;
    if (s.about.labels != null) out.flags |= 1 << 16;
    put(&out.name, s.name.text());
    return true;
}
fn getValue(p: *const Plugin, id: u32, out: *f64) callconv(.c) bool {
    const x = Instance.of(p);
    const k = x.find(id) orelse return false;
    out.* = x.core.shareOf(k) * x.top(k);
    return true;
}
fn toText(p: *const Plugin, id: u32, value: f64, out: [*]u8, room: u32) callconv(.c) bool {
    const x = Instance.of(p);
    const k = x.find(id) orelse return false;
    if (room == 0 or !std.math.isFinite(value)) return false;
    var buf: [16]u8 = undefined;
    put(out[0..room], x.core.say(k, @floatCast(value / x.top(k)), &buf));
    return true;
}
fn fromText(p: *const Plugin, id: u32, text: abi.String, out: *f64) callconv(.c) bool {
    const x = Instance.of(p);
    const k = x.find(id) orelse return false;
    out.* = (x.core.understand(k, std.mem.span(text)) orelse return false) * x.top(k);
    return true;
}
fn flush(p: *const Plugin, in: *const abi.Input, out: *const abi.Output) callconv(.c) void {
    const x = Instance.of(p);
    for (0..in.size(in)) |i| if (in.get(in, @intCast(i))) |e| {
        if (e.kind == 5) x.hear(e);
    };
    x.core.run(0, .{}, &.{}, &.{});
    x.tellAll(out);
}
const state = abi.State{ .save = &save, .load = &load };
fn save(p: *const Plugin, to: *const abi.OutStream) callconv(.c) bool {
    const x = Instance.of(p);
    const text = x.core.save(heap) catch return false;
    defer heap.free(text);
    var rest: []const u8 = text;
    while (rest.len > 0) {
        const n = to.write(to, rest.ptr, rest.len);
        if (n <= 0 or n > rest.len) return false;
        rest = rest[@intCast(n)..];
    }
    return true;
}
fn load(p: *const Plugin, from: *const abi.InStream) callconv(.c) bool {
    const x = Instance.of(p);
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(heap);
    while (text.items.len < 1 << 30) {
        text.ensureUnusedCapacity(heap, 1 << 16) catch return false;
        const room = text.unusedCapacitySlice();
        const n = from.read(from, room.ptr, room.len);
        if (n < 0 or n > room.len) return false;
        if (n == 0) break;
        text.items.len += @intCast(n);
    }
    x.core.load(text.items) catch return false;
    return true;
}
const latency = more.Latency{ .get = &getLatency };
fn getLatency(p: *const Plugin) callconv(.c) u32 {
    return Instance.of(p).core.behind();
}
const tail = more.Latency{ .get = &getTail };
fn getTail(p: *const Plugin) callconv(.c) u32 {
    return @intFromFloat(@min(Shelf.tail * Instance.of(p).core.rate, 0x7ffffff0));
}

const gui = abi.Gui{ .is_api_supported = &supports, .get_preferred_api = &prefers, .create = &open, .destroy = &close, .set_scale = &scale, .get_size = &getSize, .can_resize = &yes, .get_resize_hints = &hints, .adjust_size = &adjust, .set_size = &setSize, .set_parent = &setParent, .set_transient = &alone, .suggest_title = &title, .show = &show, .hide = &hide };
fn supports(_: *const Plugin, api: ?abi.String, floats: bool) callconv(.c) bool {
    return !floats and std.mem.eql(u8, std.mem.span(api orelse return false), window.clap);
}
fn prefers(_: *const Plugin, api: *abi.String, floats: *bool) callconv(.c) bool {
    api.* = window.clap;
    floats.* = false;
    return true;
}
fn open(p: *const Plugin, api: ?abi.String, floats: bool) callconv(.c) bool {
    const x = Instance.of(p);
    if (!supports(p, api, floats) or x.pane != null) return false;
    x.pane = x.panes.open(x.core) catch return false;
    return true;
}
fn close(p: *const Plugin) callconv(.c) void {
    const x = Instance.of(p);
    if (x.pane) |w| w.close();
    x.pane = null;
}
fn scale(_: *const Plugin, _: f64) callconv(.c) bool {
    return false;
}
fn getSize(p: *const Plugin, w: *u32, h: *u32) callconv(.c) bool {
    const x = Instance.of(p);
    const s = if (x.pane) |y| y.size() else window.sizeOf(x.device);
    w.* = @intFromFloat(@round(s.w));
    h.* = @intFromFloat(@round(s.h));
    return true;
}
fn hints(p: *const Plugin, out: *abi.ResizeHints) callconv(.c) bool {
    const s = Face.sizeOf(Instance.of(p).device);
    out.* = .{ .horizontal = true, .vertical = true, .keep_ratio = true, .ratio_w = @intCast(s.w), .ratio_h = @intCast(s.h) };
    return true;
}
fn adjust(p: *const Plugin, w: *u32, h: *u32) callconv(.c) bool {
    const to = Face.shaped(Face.sizeOf(Instance.of(p).device), @floatFromInt(w.*));
    w.* = @intFromFloat(to.w);
    h.* = @intFromFloat(to.h);
    return true;
}
fn setSize(p: *const Plugin, w: u32, h: u32) callconv(.c) bool {
    if (w == 0 or h == 0) return false;
    (Instance.of(p).pane orelse return false).resize(@floatFromInt(w), @floatFromInt(h));
    return true;
}
fn setParent(p: *const Plugin, parent: *const abi.Window) callconv(.c) bool {
    (Instance.of(p).pane orelse return false).enter(parent.handle orelse return false);
    return true;
}
fn alone(_: *const Plugin, _: *const abi.Window) callconv(.c) bool {
    return false;
}
fn title(_: *const Plugin, _: abi.String) callconv(.c) void {}
fn show(p: *const Plugin) callconv(.c) bool {
    (Instance.of(p).pane orelse return false).show(true);
    return true;
}
fn hide(p: *const Plugin) callconv(.c) bool {
    (Instance.of(p).pane orelse return false).show(false);
    return true;
}
