//! A plug-in in the CLAP format, https://github.com/free-audio/clap
const std = @import("std");
const sig = @import("../signal.zig");
const midi = @import("midi");
const abi = @import("clip").clap;
const common = @import("common.zig");
const Label = @import("../label.zig");
const Entry = @import("../plugin.zig").Entry;
const Parameter = common.Parameter;
const Desk = common.Desk;
const Atomic = @import("wide").Value;
const Clap = @This();
const Catalog = @import("discovery.zig");

pub const Port = extern struct { id: u32, name: [256]u8 = @splat(0), flags: u32, channels: u32, type: ?abi.String = null, pair: u32 = 0xffffffff };
pub const Ports = extern struct {
    count: *const fn (*const abi.Plugin, bool) callconv(.c) u32,
    get: *const fn (*const abi.Plugin, u32, bool, *Port) callconv(.c) bool,
};
pub const Audio = extern struct { data: [*]const [*]f32, doubles: ?*const anyopaque = null, channels: u32, latency: u32 = 0, constant: u64 = 0 };
pub const Threads = extern struct {
    is_main: *const fn (*const abi.Host) callconv(.c) bool,
    is_audio: *const fn (*const abi.Host) callconv(.c) bool,
};
pub const HostTimers = extern struct {
    register: *const fn (*const abi.Host, u32, *u32) callconv(.c) bool,
    unregister: *const fn (*const abi.Host, u32) callconv(.c) bool,
};
pub const Timers = extern struct { ring: *const fn (*const abi.Plugin, u32) callconv(.c) void };
/// 0 while somebody listens, and 1 for a file.
pub const Render = extern struct {
    hurries: *const fn (*const abi.Plugin) callconv(.c) bool,
    set: *const fn (*const abi.Plugin, i32) callconv(.c) bool,
};
pub const Latency = extern struct { get: *const fn (*const abi.Plugin) callconv(.c) u32 };
pub const HostLatency = extern struct { changed: *const fn (*const abi.Host) callconv(.c) void };
const Log = extern struct { log: *const fn (*const abi.Host, i32, abi.String) callconv(.c) void };
/// Something about notes that sound. Without a number it is about all of them.
pub const Expression = extern struct {
    pub const tuning = 2;
    pub const vibrato = 3;
    pub const pressure = 6;
    header: abi.Header,
    what: i32,
    id: i32 = -1,
    port: i16 = 0,
    channel: i16 = 0,
    key: i16 = -1,
    value: f64,
};
const Event = extern union { header: abi.Header, value: abi.ParamValue, note: abi.Note, midi: abi.Midi, expression: Expression };
const kind = struct {
    const on = 0;
    const off = 1;
    const expression = 4;
    const value = 5;
    const sway = 6;
    const midi = 10;
};

/// What a bundle holds. Loads its code. The entries belong to the caller.
pub fn look(alloc: std.mem.Allocator, path: []const u8, all: *std.ArrayList(Entry)) !void {
    const factory = try factoryOf(path);
    for (0..factory.count(factory)) |i| {
        const d = factory.descriptor(factory, @intCast(i)) orelse continue;
        var sort: Entry.Sort = .effect;
        var k: usize = 0;
        // Only its id and its name have to be there. Without a list it is an effect.
        if (d.features) |features| while (features[k]) |f| : (k += 1) {
            if (std.mem.eql(u8, std.mem.span(f), "instrument")) sort = .instrument;
            if (std.mem.eql(u8, std.mem.span(f), "note-effect") and sort == .effect) sort = .player;
        };
        try all.append(alloc, .{
            .id = .{ .clap = .from(std.mem.span(d.id)) },
            .sort = sort,
            .maker = .from(if (d.vendor) |v| std.mem.span(v) else ""),
            .name = .from(std.mem.span(d.name)),
            .path = path,
        });
    }
}
fn factoryOf(path: []const u8) !*const abi.Factory {
    const f = (try entryOf(path)).get_factory("clap.plugin-factory") orelse return error.Plugin;
    return @ptrCast(@alignCast(f));
}
fn entryOf(path: []const u8) !*const abi.Entry {
    if (common.Bundle.find(path)) |f| return @ptrCast(@alignCast(f));
    const b = try common.Bundle.open(path);
    const entry = common.Bundle.data(b, abi.Entry, "clap_entry") orelse return error.Plugin;
    var buf: [std.fs.max_path_bytes + 1]u8 = undefined;
    if (path.len > std.fs.max_path_bytes) return error.Plugin;
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    if (entry.version.major < 1 or !entry.init(buf[0..path.len :0])) return error.Plugin;
    try common.Bundle.keep(b, path, entry);
    return entry;
}

alloc: std.mem.Allocator,
desk: *Desk,
host: abi.Host,
plugin: *const abi.Plugin,
bundle: ?*const abi.Entry = null,
catalog: Catalog = .{},
name: Label = .{},
hears: bool = false,
ins: u32 = 0,
/// Notes go in as MIDI, because the plug-in does not know the format's own.
plain: bool = false,
/// It understands MIDI as well.
bilingual: bool = false,
params: ?*const abi.Params = null,
values: common.Values = .{},
/// What the plug-in wants to have back with each value.
cookies: []?*anyopaque = &.{},
parameters: []const Parameter = &.{},
inputs: []Audio = &.{},
outputs: []Audio = &.{},
channels: [][*]f32 = &.{},
/// For what nobody listens to, and for inputs without a cable.
silence: [sig.block]f32 = @splat(0),
waste: [sig.block]f32 = @splat(0),
single: [sig.block]f32 = @splat(0),
single_side: [sig.block]f32 = @splat(0),
/// The same for the jacks after the side.
singles: [common.more_ins][sig.block]f32 = @splat(@splat(0)),
main_in: ?usize = null,
main_out: ?usize = null,
side: ?usize = null,
/// What has a jack of its own besides those.
buses: common.Buses = .{},

main: std.Thread.Id,
/// The thread that renders a block right now.
audio: Atomic(u64) = .init(0),
/// It was activated. After a failed restart it stays silent.
up: bool = false,
/// Frames by which its sound comes out late. That is fixed while it is active.
late: u32 = 0,
// Audio thread.
/// It has been told that blocks will come.
awake: bool = false,
/// The last frame of the plug-in's own time.
sample: i64 = 0,
moves: [128]abi.ParamValue = undefined,
move_count: usize = 0,
/// How far cables push settings away from where they stand.
sways: [64]abi.ParamValue = undefined,
sway_count: usize = 0,
keys: [256]Event = undefined,
key_count: usize = 0,
// Main thread.
timers: [8]?Timer = @splat(null),
preset_changed: Atomic(bool) = .init(false),
wants_call: Atomic(bool) = .init(false),
needs_scan: Atomic(bool) = .init(false),
wants_restart: Atomic(bool) = .init(false),
/// It is being activated, so what it asks for on the way just happens.
starting: bool = false,
frame: ?common.Frame = null,

const Timer = struct { every: u64, next: u64 };
extern fn clock_gettime_nsec_np(clock: c_int) u64;
fn now() u64 {
    return clock_gettime_nsec_np(8) / 1_000_000;
}
fn of(h: *const abi.Host) *Clap {
    return @ptrCast(@alignCast(h.data.?));
}
/// Main thread, like everything here that does not say otherwise.
pub fn open(alloc: std.mem.Allocator, id: Label, path: []const u8, desk: *Desk) !*Clap {
    const entry = try entryOf(path);
    const x = try make(alloc, try factoryOf(path), id, desk);
    x.bundle = entry;
    return x;
}
/// The same for a factory that is already there.
pub fn make(alloc: std.mem.Allocator, factory: *const abi.Factory, id: Label, desk: *Desk) !*Clap {
    const x = try alloc.create(Clap);
    errdefer alloc.destroy(x);
    x.* = .{
        .alloc = alloc,
        .desk = desk,
        .main = std.Thread.getCurrentId(),
        .plugin = undefined,
        .host = .{ .data = x, .name = "Symbiosis", .vendor = "ECOSYSTEM", .url = "", .host_version = "1", .get_extension = &extension, .request_restart = &askRestart, .request_process = &nothing, .request_callback = &askCall },
    };
    var buf: [Label.room + 1]u8 = @splat(0);
    @memcpy(buf[0..id.len], id.text());
    x.plugin = factory.create(factory, &x.host, buf[0..id.len :0]) orelse return error.PluginMissing;
    const p = x.plugin;
    errdefer p.destroy(p);
    if (!p.init(p)) return error.Plugin;
    x.name = .from(std.mem.span(p.desc.name));
    errdefer x.forget();
    try x.wire();
    x.params = x.get(abi.Params, "clap.params");
    if (desk.offline) if (x.get(Render, "clap.render")) |r| {
        if (!r.hurries(p)) _ = r.set(p, 1);
    };
    x.start();
    if (!x.up) return error.Plugin;
    return x;
}
fn start(x: *Clap) void {
    const p = x.plugin;
    x.starting = true;
    x.up = p.activate(p, x.desk.rate, 1, sig.block);
    x.starting = false;
    const frames: f64 = if (x.get(Latency, "clap.latency")) |l| (if (x.up) @floatFromInt(l.get(p)) else 0) else 0;
    x.late = common.latency(frames, x.desk.rate);
}
fn get(x: *const Clap, comptime T: type, name: abi.String) ?*const T {
    return @ptrCast(@alignCast(x.plugin.get_extension(x.plugin, name) orelse return null));
}
/// Gives every channel some memory: ours for the main ones, and the same for all others.
fn wire(x: *Clap) !void {
    const p = x.plugin;
    if (x.get(abi.NotePorts, "clap.note-ports")) |ports| {
        x.hears = ports.count(p, true) > 0;
        var info: abi.PortInfo = undefined;
        if (x.hears and ports.get(p, 0, true, &info)) {
            x.plain = info.supported & 1 == 0;
            x.bilingual = info.supported & 2 != 0;
        }
    }
    const ports = x.get(Ports, "clap.audio-ports") orelse return;
    var info: Port = undefined;
    var total: usize = 0;
    for ([_]bool{ true, false }) |input| for (0..ports.count(p, input)) |i| {
        if (!ports.get(p, @intCast(i), input, &info) or info.channels > 64) return error.Plugin;
        total += info.channels;
    };
    x.inputs = try x.alloc.alloc(Audio, ports.count(p, true));
    x.outputs = try x.alloc.alloc(Audio, ports.count(p, false));
    x.channels = try x.alloc.alloc([*]f32, total);
    var next: usize = 0;
    for ([_]bool{ true, false }, [_][]Audio{ x.inputs, x.outputs }) |input, list| {
        const main_port = if (input) &x.main_in else &x.main_out;
        for (list, 0..) |*b, i| {
            _ = ports.get(p, @intCast(i), input, &info);
            const own = x.channels[next..][0..info.channels];
            next += info.channels;
            b.* = .{ .data = own.ptr, .channels = info.channels };
            for (own) |*c| c.* = if (input) &x.silence else &x.waste;
            // The first one, unless another says that it is the main one.
            if (info.channels > 0 and (main_port.* == null or info.flags & 1 != 0)) main_port.* = i;
        }
    }
    if (x.main_in) |i| {
        x.ins = @min(x.inputs[i].channels, 2);
        feed(x.ours(x.inputs[i]), &x.desk.input, &x.single);
        // The next one listens to the side.
        for (x.inputs, 0..) |b, k| if (k != i and b.channels > 0) {
            feed(x.ours(b), &x.desk.side, &x.single_side);
            x.side = k;
            break;
        };
    }
    if (x.main_out) |i| {
        const all = x.ours(x.outputs[i]);
        for (all[0..@min(all.len, 2)], x.desk.output[0..@min(all.len, 2)]) |*c, *to| c.* = to;
    }
    // Everything else gets jacks too, two channels for each.
    for ([_]bool{ true, false }, [_][]Audio{ x.inputs, x.outputs }) |input, list| for (list, 0..) |b, i| {
        _ = ports.get(p, @intCast(i), input, &info);
        const all = x.ours(b);
        const taken = if (input) x.main_in == i or x.side == i else x.main_out == i;
        for (@intFromBool(taken)..(all.len + 1) / 2) |k| {
            const pair = all[2 * k .. @min(all.len, 2 * k + 2)];
            const j = x.buses.add(input, .from(std.mem.sliceTo(&info.name, 0)), k, pair.len) orelse break;
            if (input) feed(pair, &x.desk.more_in[j], &x.singles[j]) else for (pair, x.desk.more_out[j][0..pair.len]) |*c, *to| c.* = to;
        }
    };
}
fn feed(all: [][*]f32, pair: *[2][sig.block]f32, one: *[sig.block]f32) void {
    if (all.len == 1) all[0] = one else for (all[0..2], pair) |*c, *from| c.* = from;
}
fn ours(x: *const Clap, b: Audio) [][*]f32 {
    const from = (@intFromPtr(b.data) - @intFromPtr(x.channels.ptr)) / @sizeOf([*]f32);
    return x.channels[from..][0..b.channels];
}
fn forget(x: *Clap) void {
    x.catalog.deinit();
    x.values.deinit(x.alloc);
    x.alloc.free(x.cookies);
    x.alloc.free(x.inputs);
    x.alloc.free(x.outputs);
    x.alloc.free(x.channels);
}
/// Nobody renders it any more.
pub fn close(x: *Clap) void {
    const p = x.plugin;
    x.rest();
    if (x.up) p.deactivate(p);
    p.destroy(p);
    x.forget();
    x.alloc.destroy(x);
}
/// Collect into independent storage. The module remaps all controls by ID
/// before freeing its old parameter list.
pub const Survey = struct {
    parameters: []Parameter,
    cookies: []?*anyopaque,
    values: common.Values,

    pub fn deinit(s: *Survey, alloc: std.mem.Allocator) void {
        alloc.free(s.parameters);
        alloc.free(s.cookies);
        s.values.deinit(alloc);
    }
};
pub fn survey(x: *Clap) ![]Parameter {
    const s = try x.collect();
    x.install(s);
    return s.parameters;
}
pub fn collect(x: *Clap) !Survey {
    var out: std.ArrayList(Parameter) = .empty;
    errdefer out.deinit(x.alloc);
    var cookies: std.ArrayList(?*anyopaque) = .empty;
    errdefer cookies.deinit(x.alloc);
    // Whatever it says, nobody asks more often than a plug-in can have settings.
    if (x.params) |q| for (0..@min(common.max_params, q.count(x.plugin))) |i| {
        var info: abi.ParamInfo = undefined;
        if (!q.get_info(x.plugin, @intCast(i), &info)) continue;
        // Hidden ones, and those that only its own window may turn.
        const reads = info.flags & 1 << 3 != 0;
        if (info.flags & 1 << 2 != 0 or !reads and info.flags & 1 << 5 == 0 or !(info.max > info.min) or !std.math.isFinite(info.max - info.min)) continue;
        const steps = info.max - info.min;
        try cookies.append(x.alloc, info.cookie);
        try out.append(x.alloc, .{
            .id = info.id,
            .min = @floatCast(info.min),
            .max = @floatCast(info.max),
            .steps = if (info.flags & 1 != 0 and steps <= 1000) @intFromFloat(@round(steps)) else 0,
            .name = .from(std.mem.sliceTo(&info.name, 0)),
            .reads = reads,
            .sways = !reads and info.flags & 1 << 10 != 0,
        });
    };
    const all = try out.toOwnedSlice(x.alloc);
    errdefer x.alloc.free(all);
    const cache = try cookies.toOwnedSlice(x.alloc);
    errdefer x.alloc.free(cache);
    return .{ .parameters = all, .cookies = cache, .values = try .init(x.alloc, all) };
}
pub fn install(x: *Clap, s: Survey) void {
    x.values.deinit(x.alloc);
    x.alloc.free(x.cookies);
    x.parameters = s.parameters;
    x.values = s.values;
    x.cookies = s.cookies;
    x.needs_scan.store(false, .release);
    x.refresh();
}
fn cookie(x: *const Clap, i: usize) ?*anyopaque {
    return if (x.needs_scan.load(.acquire)) null else x.cookies[i];
}
/// Asks for all values once more.
fn refresh(x: *Clap) void {
    const q = x.params orelse return;
    for (x.parameters, 0..) |*p, i| {
        var v: f64 = 0;
        if (q.get_value(x.plugin, p.id, &v)) x.values.set(i, v);
    }
}
/// Any thread.
pub fn value(x: *const Clap, i: usize) f32 {
    return x.values.get(i);
}
/// Audio thread. It arrives with the next block.
pub fn set(x: *Clap, i: usize, v: f32) void {
    x.values.set(i, v);
    const event = abi.ParamValue{ .id = x.parameters[i].id, .cookie = x.cookie(i), .value = v };
    // Turned again before the block began.
    for (x.moves[0..x.move_count]) |*m| if (m.id == event.id) {
        m.* = event;
        return;
    };
    if (x.move_count == x.moves.len) return;
    x.moves[x.move_count] = event;
    x.move_count += 1;
}
/// Audio thread: a cable pushes a setting this far away from where it stands.
pub fn sway(x: *Clap, i: usize, by: f32) void {
    if (x.sway_count == x.sways.len) return;
    x.sways[x.sway_count] = .{ .header = .{ .size = @sizeOf(abi.ParamValue), .kind = kind.sway }, .id = x.parameters[i].id, .cookie = x.cookie(i), .value = by };
    x.sway_count += 1;
}
/// The plug-in's window hears about it from the plug-in.
pub fn tell(_: *Clap, _: usize) void {}
pub fn says(x: *const Clap, i: usize, v: f32) Label {
    const q = x.params orelse return .{};
    var buf: [128]u8 = @splat(0);
    if (!q.value_to_text(x.plugin, x.parameters[i].id, v, &buf, buf.len)) return .{};
    return .from(std.mem.sliceTo(&buf, 0));
}
/// Audio thread, just before the block is rendered, and in the order of time.
pub fn note(x: *Clap, on: bool, pitch: u7, velocity: u7, time: u32) void {
    x.memberNote(on, pitch, velocity, time, .{});
}
pub fn memberNote(x: *Clap, on: bool, pitch: u7, velocity: u7, time: u32, member: @import("midi").Mpe.Member) void {
    x.desk.record(member, on, time);
    if (x.key_count == x.keys.len) return;
    x.keys[x.key_count] = if (x.plain) .{ .midi = .{
        .header = .{ .size = @sizeOf(abi.Midi), .kind = kind.midi, .time = time },
        .data = .{ @as(u8, if (on) 0x90 else 0x80) | member.channel, pitch, if (on) @max(1, velocity) else velocity },
    } } else .{ .note = .{
        .header = .{ .size = @sizeOf(abi.Note), .kind = if (on) kind.on else kind.off, .time = time },
        .key = pitch,
        .channel = member.channel,
        .id = member.nativeId(),
        .velocity = @as(f64, @floatFromInt(if (on) @max(1, velocity) else velocity)) / 127,
    } };
    x.key_count += 1;
}
/// Wheels only exist in MIDI. A plug-in without it gets what they are for.
pub fn bend(x: *Clap, t: *const sig.Turn, time: u32) void {
    if (x.key_count == x.keys.len) return;
    x.keys[x.key_count] = if (x.plain or (x.bilingual and t.member.id == 0)) .{ .midi = .{
        .header = .{ .size = @sizeOf(abi.Midi), .kind = kind.midi, .time = time },
        .data = t.message(0),
    } } else .{ .expression = .{
        .header = .{ .size = @sizeOf(Expression), .kind = kind.expression, .time = time },
        .id = t.member.nativeId(),
        .channel = t.member.channel,
        .what = switch (t.number) {
            73 => if (t.member.id != 0) 4 else return,
            74 => if (t.member.id != 0) 5 else return,
            midi.bend => Expression.tuning,
            midi.modulation => Expression.vibrato,
            midi.pressure => Expression.pressure,
            else => return,
        },
        .key = if (t.pitch) |k| k else -1,
        .value = if (t.number == midi.bend) t.value * @as(f32, @floatFromInt(if (t.member.id == 0) @as(u7, 2) else t.member.range)) else t.value,
    } };
    x.key_count += 1;
}
/// Audio thread. False if nothing came out.
pub fn run(x: *Clap, frames: usize) bool {
    defer x.desk.finishBlock();
    const p = x.plugin;
    const d = x.desk;
    x.audio.store(std.Thread.getCurrentId(), .monotonic);
    defer x.audio.store(0, .monotonic);
    if (!x.awake) {
        x.awake = x.up and p.start_processing(p);
        if (!x.awake) {
            x.move_count = 0;
            x.sway_count = 0;
            x.key_count = 0;
            return false;
        }
    }
    Desk.mono(&d.input, x.single[0..frames]);
    Desk.mono(&d.side, x.single_side[0..frames]);
    for (x.buses.ins[0..x.buses.in_count], 0..) |*b, j| if (b.channels == 1) Desk.mono(&d.more_in[j], x.singles[j][0..frames]);
    @memset(&x.silence, 0);
    const beat = fixed(d.beat.load(.monotonic));
    // Of what it gets to see. Just before a bar line that may be the line itself.
    const music = d.musical.get();
    const song = abi.Transport{
        .flags = abi.Transport.has_tempo | abi.Transport.has_beats | 1 << 2 | 1 << 3 | (if (music.end > music.start) @as(u32, 1 << 6) else 0) | (if (music.recording) @as(u32, 1 << 5) else 0) | (if (d.playing.load(.monotonic)) @as(u32, abi.Transport.playing) else 0),
        .beats = beat,
        .tempo = d.tempo.load(.monotonic),
        .bar_start = fixed(music.bar),
        .bar_number = music.number,
        .seconds = fixed(d.second.load(.monotonic)),
        .tempo_inc = music.delta,
        .loop_start = fixed(music.start),
        .loop_end = fixed(music.end),
        .loop_start_seconds = fixed(music.start_seconds),
        .loop_end_seconds = fixed(music.end_seconds),
        .numerator = music.upper,
        .denominator = music.lower,
    };
    const from = abi.Input{ .ctx = x, .size = &countEvents, .get = &getEvent };
    const to = abi.Output{ .ctx = x, .push = &hear };
    const status = p.process(p, &.{
        .steady_time = x.sample,
        .frames_count = @intCast(frames),
        .transport = &song,
        .audio_inputs = x.inputs.ptr,
        .audio_outputs = x.outputs.ptr,
        .audio_inputs_count = @intCast(x.inputs.len),
        .audio_outputs_count = @intCast(x.outputs.len),
        .in_events = &from,
        .out_events = &to,
    });
    x.sample += @intCast(frames);
    x.move_count = 0;
    x.sway_count = 0;
    x.key_count = 0;
    for (x.buses.outs[0..x.buses.out_count], 0..) |*b, j| if (b.channels == 1) @memcpy(d.more_out[j][1][0..frames], d.more_out[j][0][0..frames]);
    const m = x.main_out orelse return x.buses.out_count > 0 and status != 0;
    if (x.outputs[m].channels == 1) @memcpy(d.output[1][0..frames], d.output[0][0..frames]);
    return status != 0;
}
fn fixed(beat: f64) i64 {
    return @intFromFloat(@round(std.math.clamp(beat, -1e6, 1e8) * abi.Transport.factor));
}
fn countEvents(from: *const abi.Input) callconv(.c) u32 {
    const x: *const Clap = @ptrCast(@alignCast(from.ctx.?));
    return @intCast(x.move_count + x.sway_count + x.key_count);
}
/// Settings first, then the notes in their order.
fn getEvent(from: *const abi.Input, i: u32) callconv(.c) ?*const abi.Header {
    const x: *const Clap = @ptrCast(@alignCast(from.ctx.?));
    if (i < x.move_count) return &x.moves[i].header;
    var k = i - x.move_count;
    if (k < x.sway_count) return &x.sways[k].header;
    k -= x.sway_count;
    return if (k < x.key_count) &x.keys[k].header else null;
}
/// Something that the plug-in did itself, or that was done in its window.
fn hear(to: *const abi.Output, event: *const abi.Header) callconv(.c) bool {
    const x: *Clap = @ptrCast(@alignCast(to.ctx.?));
    if (event.space != 0) return true;
    switch (event.kind) {
        kind.value => {
            const v: *const abi.ParamValue = @alignCast(@fieldParentPtr("header", event));
            if (v.key < 0 and v.note_id < 0) x.values.hear(v.id, v.value);
        },
        kind.on, kind.off => {
            const n: *const abi.Note = @alignCast(@fieldParentPtr("header", event));
            x.desk.play(event.kind == kind.on, n.key, n.velocity, event.time, x.desk.lookup(n.channel, n.id, event.time));
        },
        kind.midi => {
            const m: *const abi.Midi = @alignCast(@fieldParentPtr("header", event));
            x.desk.message(m.data, event.time);
        },
        kind.expression => {
            const e: *const Expression = @alignCast(@fieldParentPtr("header", event));
            const pitch: ?u7 = if (e.key >= 0 and e.key < 128) @intCast(e.key) else null;
            const v: f32 = @floatCast(e.value);
            const member = x.desk.lookup(e.channel, e.id, event.time);
            const range: f32 = if (member.id == 0) 2 else @floatFromInt(member.range);
            switch (e.what) {
                Expression.tuning => x.desk.wheel(midi.bend, std.math.clamp(v / range, -1, 1), pitch, event.time, member),
                Expression.vibrato => x.desk.wheel(midi.modulation, std.math.clamp(v, 0, 1), pitch, event.time, member),
                Expression.pressure => x.desk.wheel(midi.pressure, std.math.clamp(v, 0, 1), pitch, event.time, member),
                4, 5 => if (member.id != 0) x.desk.wheel(if (e.what == 4) 73 else 74, std.math.clamp(v, 0, 1), pitch, event.time, member),
                else => {},
            }
        },
        else => {},
    }
    return true;
}
/// Audio thread, or whoever stands in for it: no more blocks for now.
pub fn rest(x: *Clap) void {
    x.audio.store(std.Thread.getCurrentId(), .monotonic);
    defer x.audio.store(0, .monotonic);
    if (x.awake) x.plugin.stop_processing(x.plugin);
    x.awake = false;
}
/// While it rests. It hears the side in any case.
pub fn restart(x: *Clap, _: common.Plugs) void {
    x.wants_restart.store(false, .monotonic);
    if (x.up) x.plugin.deactivate(x.plugin);
    x.start();
}
/// Whether it would have to start again because of a cable that came or went.
pub fn minds(_: *const Clap, _: common.Plugs, _: common.Plugs) bool {
    return false;
}
/// Several times a second. True if it has to rest and start again.
pub fn tick(x: *Clap) bool {
    if (x.preset_changed.swap(false, .acq_rel) and !x.needs_scan.load(.acquire)) x.refresh();
    if (x.wants_call.swap(false, .acq_rel)) x.plugin.on_main_thread(x.plugin);
    for (&x.timers, 0..) |*t, i| if (t.*) |*y| if (now() >= y.next) {
        y.next = now() + y.every;
        if (x.get(Timers, "clap.timer-support")) |mine| mine.ring(x.plugin, @intCast(i));
    };
    return x.wants_restart.load(.acquire) or x.needs_scan.load(.acquire);
}
fn loader(x: *const Clap) ?*const Catalog.Loader {
    return x.get(Catalog.Loader, "clap.preset-load/2") orelse x.get(Catalog.Loader, "clap.preset-load.draft/2");
}
pub fn programs(x: *Clap, alloc: std.mem.Allocator, io: ?std.Io, out: *std.ArrayList(Label)) !void {
    const entry = x.bundle orelse return;
    if (x.loader() == null) return;
    const ptr = entry.get_factory("clap.preset-discovery-factory/2") orelse entry.get_factory("clap.preset-discovery-factory/draft-2") orelse return;
    try x.catalog.read(x.alloc, io, @ptrCast(@alignCast(ptr)), x.plugin.desc.id);
    for (x.catalog.items.items) |item| try out.append(alloc, item.name);
}
pub fn program(x: *Clap, k: usize) !void {
    const load = x.loader() orelse return error.NoPreset;
    const previous = try x.save(x.alloc);
    defer x.alloc.free(previous);
    x.catalog.load(x.plugin, load, k) catch |err| {
        if (err == error.PluginState and previous.len != 0) x.restore(previous) catch return error.RollbackFailed;
        return err;
    };
    if (!x.needs_scan.load(.acquire)) x.refresh();
}
pub fn save(x: *const Clap, alloc: std.mem.Allocator) ![]u8 {
    return x.saveWithin(alloc, common.max_state);
}
/// The same with another limit. A plug-in that writes more has no state.
pub fn saveWithin(x: *const Clap, alloc: std.mem.Allocator, most: usize) ![]u8 {
    const s = x.get(abi.State, "clap.state") orelse return alloc.alloc(u8, 0);
    var file = File{ .alloc = alloc, .most = most };
    defer file.bytes.deinit(alloc);
    const saved = s.save(x.plugin, &.{ .ctx = &file, .write = &File.write });
    if (file.failed) return error.OutOfMemory;
    if (file.over or !saved) return error.PluginState;
    return file.bytes.toOwnedSlice(alloc);
}
pub fn restore(x: *Clap, state: []const u8) !void {
    if (state.len > common.max_state) return error.PluginState;
    const s = x.get(abi.State, "clap.state") orelse return error.PluginState;
    var file = Reader{ .left = state };
    if (!s.load(x.plugin, &.{ .ctx = &file, .read = &Reader.read })) return error.PluginState;
    x.refresh();
}
const File = struct {
    alloc: std.mem.Allocator,
    bytes: std.ArrayList(u8) = .empty,
    failed: bool = false,
    /// So long may it get, and whether the plug-in wanted more.
    most: usize = common.max_state,
    over: bool = false,
    fn write(s: *const abi.OutStream, from: [*]const u8, n: u64) callconv(.c) i64 {
        const f: *File = @ptrCast(@alignCast(s.ctx.?));
        // No state is that long, and such a number may not even fit into the memory.
        if (n > f.most - f.bytes.items.len) {
            f.over = true;
            return -1;
        }
        f.bytes.appendSlice(f.alloc, from[0..@intCast(n)]) catch {
            f.failed = true;
            return -1;
        };
        return @intCast(n);
    }
};
const Reader = struct {
    left: []const u8,
    fn read(s: *const abi.InStream, to: [*]u8, n: u64) callconv(.c) i64 {
        const f: *Reader = @ptrCast(@alignCast(s.ctx.?));
        const k = @min(n, f.left.len);
        @memcpy(to[0..k], f.left[0..k]);
        f.left = f.left[k..];
        return @intCast(k);
    }
};

// Its window.
fn gui(x: *const Clap) ?*const abi.Gui {
    const g = x.get(abi.Gui, "clap.gui") orelse return null;
    return if (g.is_api_supported(x.plugin, "cocoa", false)) g else null;
}
/// Puts the plug-in's view into one of ours, and tells how large it is.
pub fn attach(x: *Clap, parent: *anyopaque, frame: common.Frame) !common.Size {
    const g = x.gui() orelse return error.NoWindow;
    if (!g.create(x.plugin, "cocoa", false)) return error.NoWindow;
    errdefer g.destroy(x.plugin);
    x.frame = frame;
    errdefer x.frame = null;
    var w: u32 = 0;
    var h: u32 = 0;
    if (!g.get_size(x.plugin, &w, &h)) return error.NoWindow;
    if (!g.set_parent(x.plugin, &.{ .api = "cocoa", .handle = parent })) return error.NoWindow;
    _ = g.show(x.plugin);
    return .{ .w = @floatFromInt(w), .h = @floatFromInt(h) };
}
pub fn detach(x: *Clap) void {
    x.frame = null;
    const g = x.gui() orelse return;
    _ = g.hide(x.plugin);
    g.destroy(x.plugin);
}
pub fn stretches(x: *const Clap) bool {
    const g = x.gui() orelse return false;
    return g.can_resize(x.plugin);
}
/// The window was made this large. Tells how large the view is then.
pub fn stretch(x: *Clap, to: common.Size) common.Size {
    const g = x.gui() orelse return to;
    var w: u32 = @intFromFloat(@max(1, to.w));
    var h: u32 = @intFromFloat(@max(1, to.h));
    _ = g.adjust_size(x.plugin, &w, &h);
    // An editor can refuse to shrink below its minimum. Keep the real size
    // so the host can scroll it without cropping the controls.
    if (w == 0 or h == 0 or !g.set_size(x.plugin, w, h)) {
        if (!g.get_size(x.plugin, &w, &h)) return to;
    }
    return .{ .w = @floatFromInt(w), .h = @floatFromInt(h) };
}

// What the plug-in may ask of us.
const HostPresets = extern struct {
    problem: *const fn (*const abi.Host, u32, ?abi.String, ?abi.String, i32, ?abi.String) callconv(.c) void,
    loaded: *const fn (*const abi.Host, u32, ?abi.String, ?abi.String) callconv(.c) void,
};
fn presetProblem(_: *const abi.Host, _: u32, _: ?abi.String, _: ?abi.String, _: i32, _: ?abi.String) callconv(.c) void {}
fn presetLoaded(h: *const abi.Host, _: u32, _: ?abi.String, _: ?abi.String) callconv(.c) void {
    of(h).preset_changed.store(true, .release);
}
const for_presets = HostPresets{ .problem = &presetProblem, .loaded = &presetLoaded };
const for_params = abi.HostParams{ .rescan = &rescan, .clear = &clear, .request_flush = &nothing };
const for_state = abi.HostState{ .mark_dirty = &nothing };
const for_threads = Threads{ .is_main = &isMain, .is_audio = &isAudio };
const for_timers = HostTimers{ .register = &addTimer, .unregister = &endTimer };
const for_log = Log{ .log = &write };
const for_latency = HostLatency{ .changed = &askRestart };
const for_gui = abi.HostGui{ .resize_hints_changed = &nothing, .request_resize = &resize, .request_show = &no, .request_hide = &no, .closed = &closed };
fn extension(_: *const abi.Host, name: abi.String) callconv(.c) ?*const anyopaque {
    const all = .{ .{ "clap.preset-load/2", &for_presets }, .{ "clap.preset-load.draft/2", &for_presets }, .{ "clap.params", &for_params }, .{ "clap.state", &for_state }, .{ "clap.thread-check", &for_threads }, .{ "clap.timer-support", &for_timers }, .{ "clap.log", &for_log }, .{ "clap.latency", &for_latency }, .{ "clap.gui", &for_gui } };
    inline for (all) |e| if (std.mem.eql(u8, std.mem.span(name), e[0])) return e[1];
    return null;
}
fn nothing(_: *const abi.Host) callconv(.c) void {}
fn no(_: *const abi.Host) callconv(.c) bool {
    return false;
}
fn closed(_: *const abi.Host, _: bool) callconv(.c) void {}
fn write(_: *const abi.Host, _: i32, _: abi.String) callconv(.c) void {}
fn askRestart(h: *const abi.Host) callconv(.c) void {
    const x = of(h);
    if (std.Thread.getCurrentId() == x.main and x.starting) return;
    x.wants_restart.store(true, .release);
}
fn askCall(h: *const abi.Host) callconv(.c) void {
    of(h).wants_call.store(true, .release);
}
fn isAudio(h: *const abi.Host) callconv(.c) bool {
    return of(h).audio.load(.monotonic) == std.Thread.getCurrentId();
}
/// Without a device, one thread takes both parts in turn.
fn isMain(h: *const abi.Host) callconv(.c) bool {
    return std.Thread.getCurrentId() == of(h).main and !isAudio(h);
}
fn addTimer(h: *const abi.Host, every: u32, id: *u32) callconv(.c) bool {
    for (&of(h).timers, 0..) |*t, i| if (t.* == null) {
        t.* = .{ .every = @max(10, every), .next = now() + every };
        id.* = @intCast(i);
        return true;
    };
    return false;
}
fn endTimer(h: *const abi.Host, id: u32) callconv(.c) bool {
    const x = of(h);
    if (id >= x.timers.len or x.timers[id] == null) return false;
    x.timers[id] = null;
    return true;
}
fn rescan(h: *const abi.Host, flags: u32) callconv(.c) void {
    const x = of(h);
    // RESCAN_ALL invalidates every cookie, including those for surviving IDs.
    // INFO changes can also alter names, flags and ranges.
    if (flags & (4 | 8) != 0) {
        x.needs_scan.store(true, .release);
    } else if (flags & 1 != 0 and !x.needs_scan.load(.acquire)) x.refresh();
}
fn clear(_: *const abi.Host, _: u32, _: u32) callconv(.c) void {}
fn resize(h: *const abi.Host, w: u32, height: u32) callconv(.c) bool {
    const x = of(h);
    const f = x.frame orelse return false;
    if (std.Thread.getCurrentId() != x.main) return false;
    f.resize(f.context, .{ .w = @floatFromInt(w), .h = @floatFromInt(height) });
    return true;
}
