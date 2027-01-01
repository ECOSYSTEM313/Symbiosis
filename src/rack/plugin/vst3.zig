//! A plug-in in Steinberg's VST3 format. Its settings all run from 0 to 1, and
//! only the plug-in knows what they mean. It may come in two halves: one makes
//! the sound, and the other one knows the settings and draws the window.
const std = @import("std");
const sig = @import("../signal.zig");
const midi = @import("midi");
const abi = @import("vst3_abi.zig");
const common = @import("common.zig");
const Label = @import("../label.zig");
const Ring = @import("../ring.zig").Ring;
const Entry = @import("../plugin.zig").Entry;
const Parameter = common.Parameter;
const Desk = common.Desk;
const Atomic = std.atomic.Value;
const Object = abi.Object;
const Result = abi.Result;
const ok = abi.ok;
const Vst3 = @This();
pub const Id = abi.Id;
/// Objects that a plug-in may hold on to are made here, from any thread.
const heap = std.heap.smp_allocator;

const media = struct {
    const sound = 0;
    const notes = 1;
};
/// Left and right.
const stereo: u64 = 3;

/// What a bundle holds. Loads its code. The entries belong to the caller.
pub fn look(alloc: std.mem.Allocator, path: []const u8, all: *std.ArrayList(Entry)) !void {
    const factory = try factoryOf(path);
    const more = factory.query(abi.factory2);
    defer if (more) |f| f.release();
    var house = std.mem.zeroes(abi.FactoryInfo);
    _ = factory.call(3, fn (*Object, *abi.FactoryInfo) callconv(.c) Result)(factory, &house);
    const n = factory.call(4, fn (*Object) callconv(.c) i32)(factory);
    for (0..@intCast(@max(0, n))) |i| {
        var info = std.mem.zeroes(abi.ClassInfo2);
        const known = if (more) |f| f.call(7, fn (*Object, i32, *abi.ClassInfo2) callconv(.c) Result)(f, @intCast(i), &info) else factory.call(5, fn (*Object, i32, *abi.ClassInfo) callconv(.c) Result)(factory, @intCast(i), &info.basic);
        if (known != ok or !std.mem.eql(u8, std.mem.sliceTo(&info.basic.category, 0), "Audio Module Class")) continue;
        const maker = std.mem.sliceTo(&info.vendor, 0);
        try all.append(alloc, .{
            .id = .{ .vst3 = info.basic.cid },
            .sort = if (std.mem.find(u8, std.mem.sliceTo(&info.categories, 0), "Instrument") != null) .instrument else .effect,
            .maker = .from(if (maker.len > 0) maker else std.mem.sliceTo(&house.vendor, 0)),
            .name = .from(std.mem.sliceTo(&info.basic.name, 0)),
            .path = path,
        });
    }
}
fn factoryOf(path: []const u8) !*Object {
    if (common.Bundle.find(path)) |f| return @ptrCast(@alignCast(@constCast(f)));
    const b = try common.Bundle.open(path);
    if (common.Bundle.function(b, fn (*anyopaque) callconv(.c) bool, "bundleEntry")) |enter| if (!enter(b)) return error.Plugin;
    const f = (common.Bundle.function(b, fn () callconv(.c) ?*Object, "GetPluginFactory") orelse return error.Plugin)() orelse return error.Plugin;
    if (f.query(abi.factory3)) |x| {
        defer x.release();
        _ = x.call(9, fn (*Object, *Object) callconv(.c) Result)(x, &application);
    }
    try common.Bundle.keep(b, path, f);
    return f;
}

alloc: std.mem.Allocator,
desk: *Desk,
component: *Object,
processor: *Object,
/// The half that knows the settings. It may be the same one.
controller: ?*Object = null,
single: bool = false,
name: Label = .{},
hears: bool = false,
ins: u32 = 0,
values: common.Values = .{},
/// The setting that each wheel moves, or `nobody`. The format has no other way.
wheels: [midi.numbers]Atomic(u32) = @splat(.init(nobody)),
parameters: []const Parameter = &.{},
inputs: []abi.Audio = &.{},
outputs: []abi.Audio = &.{},
channels: []?[*]f32 = &.{},
silence: [sig.block]f32 = @splat(0),
waste: [sig.block]f32 = @splat(0),
mono: [sig.block]f32 = @splat(0),
mono_side: [sig.block]f32 = @splat(0),
/// The input that listens to the side.
side: ?usize = null,
/// What has a jack of its own besides the main ones and the side: which bus it belongs to,
/// and memory for those with one channel.
buses: common.Buses = .{},
in_bus: [common.more_ins]u8 = undefined,
out_bus: [common.more_outs]u8 = undefined,
singles: [common.more_ins][sig.block]f32 = @splat(@splat(0)),
/// Frames by which its sound comes out late. That is fixed while it is active.
late: u32 = 0,
main_in: ?usize = null,
main_out: ?usize = null,

// Audio thread.
awake: bool = false,
sample: i64 = 0,
moves: Changes = .{},
/// What the plug-in moved during the block.
moved: Changes = .{ .open = true },
keys: Keys = .{},
played: Object = .{ .vt = &Keys.out },
// From the plug-in's window to the audio thread, and back.
edits: Ring(Move, 512) = .{},
editing: Atomic(bool) = .init(false),
reports: Ring(Move, 1024) = .{},
wants_io: Atomic(bool) = .init(false),
up: bool = false,
wants_restart: Atomic(bool) = .init(false),
wants_values: Atomic(bool) = .init(false),
wants_wheels: Atomic(bool) = .init(false),
// Main thread.
main: std.Thread.Id,
/// It is being activated, so what it asks for on the way just happens.
starting: bool = false,
handler: Object = .{ .vt = &handler_table },
handler2: Object = .{ .vt = &handler2_table },
frame_object: Object = .{ .vt = &frame_table },
view: ?*Object = null,
frame: ?common.Frame = null,

const Move = struct { id: u32, value: f64 };
const nobody = 0xffffffff;

/// Main thread, like everything here that does not say otherwise.
pub fn open(alloc: std.mem.Allocator, id: Id, path: []const u8, desk: *Desk) !*Vst3 {
    return make(alloc, try factoryOf(path), id, desk);
}
fn instance(factory: *Object, id: *const Id, comptime iid: *const [32:0]u8) ?*Object {
    var out: ?*Object = null;
    if (factory.call(6, fn (*Object, *const Id, *const Id, *?*Object) callconv(.c) Result)(factory, id, &comptime abi.id(iid), &out) != ok) return null;
    return out;
}
fn begin(o: *Object) bool {
    return o.call(3, fn (*Object, ?*Object) callconv(.c) Result)(o, &application) == ok;
}
fn end(o: *Object) void {
    _ = o.call(4, fn (*Object) callconv(.c) Result)(o);
}
/// The same for a factory that is already there.
pub fn make(alloc: std.mem.Allocator, factory: *Object, id: Id, desk: *Desk) !*Vst3 {
    const component = instance(factory, &id, abi.component) orelse return error.PluginMissing;
    errdefer component.release();
    if (!begin(component)) return error.Plugin;
    errdefer end(component);
    const processor = component.query(abi.processor) orelse return error.Plugin;
    errdefer processor.release();
    const x = try alloc.create(Vst3);
    errdefer alloc.destroy(x);
    x.* = .{ .alloc = alloc, .desk = desk, .component = component, .processor = processor, .main = std.Thread.getCurrentId() };
    x.name = nameOf(factory, &id);
    x.link(factory);
    errdefer x.unlink();
    errdefer x.forget();
    try x.configure();
    x.start();
    if (!x.up) return error.Plugin;
    return x;
}
fn configure(x: *Vst3) !void {
    try x.wire();
    const desk = x.desk;
    const processor = x.processor;
    const setup = abi.Setup{ .mode = if (desk.offline) abi.offline else 0, .max_frames = sig.block, .rate = desk.rate };
    if (processor.call(7, fn (*Object, *const abi.Setup) callconv(.c) Result)(processor, &setup) != ok) return error.Plugin;
}
fn start(x: *Vst3) void {
    x.starting = true;
    x.active(true);
    x.starting = false;
    if (!x.up) return;
    x.late = common.latency(@floatFromInt(x.processor.call(6, fn (*Object) callconv(.c) u32)(x.processor)), x.desk.rate);
}
fn nameOf(factory: *Object, id: *const Id) Label {
    const n = factory.call(4, fn (*Object) callconv(.c) i32)(factory);
    for (0..@intCast(@max(0, n))) |i| {
        var info = std.mem.zeroes(abi.ClassInfo);
        if (factory.call(5, fn (*Object, i32, *abi.ClassInfo) callconv(.c) Result)(factory, @intCast(i), &info) == ok and std.mem.eql(u8, &info.cid, id)) return .from(std.mem.sliceTo(&info.name, 0));
    }
    return .{};
}
/// Finds the other half, and lets the two know each other.
fn link(x: *Vst3, factory: *Object) void {
    if (x.component.query(abi.controller)) |c| {
        x.controller = c;
        x.single = true;
    } else {
        var id: Id = @splat(0);
        if (x.component.call(5, fn (*Object, *Id) callconv(.c) Result)(x.component, &id) != ok) return;
        const c = instance(factory, &id, abi.controller) orelse return;
        if (!begin(c)) return c.release();
        x.controller = c;
    }
    const c = x.controller.?;
    _ = c.call(16, fn (*Object, ?*Object) callconv(.c) Result)(c, &x.handler);
    if (!x.single) x.introduce(3);
    var state = Stream{ .alloc = x.alloc };
    defer state.bytes.deinit(x.alloc);
    if (x.component.call(13, fn (*Object, *Object) callconv(.c) Result)(x.component, &state.object) != ok or state.failed or state.over) return;
    state.at = 0;
    _ = c.call(5, fn (*Object, *Object) callconv(.c) Result)(c, &state.object);
}
/// Slot 3 connects the halves, and slot 4 parts them.
fn introduce(x: *Vst3, comptime slot: usize) void {
    const a = x.component.query(abi.connection) orelse return;
    defer a.release();
    const b = x.controller.?.query(abi.connection) orelse return;
    defer b.release();
    _ = a.call(slot, fn (*Object, *Object) callconv(.c) Result)(a, b);
    _ = b.call(slot, fn (*Object, *Object) callconv(.c) Result)(b, a);
}
fn unlink(x: *Vst3) void {
    const c = x.controller orelse return;
    if (!x.single) x.introduce(4);
    _ = c.call(16, fn (*Object, ?*Object) callconv(.c) Result)(c, null);
    if (!x.single) end(c);
    c.release();
    x.controller = null;
}
fn busses(x: *Vst3, what: i32, direction: i32) usize {
    return @intCast(std.math.clamp(x.component.call(7, fn (*Object, i32, i32) callconv(.c) i32)(x.component, what, direction), 0, 64));
}
fn busAt(x: *Vst3, direction: i32, i: usize) ?abi.BusInfo {
    var info = std.mem.zeroes(abi.BusInfo);
    if (x.component.call(8, fn (*Object, i32, i32, i32, *abi.BusInfo) callconv(.c) Result)(x.component, media.sound, direction, @intCast(i), &info) != ok) return null;
    return if (info.channels < 0 or info.channels > 64) null else info;
}
fn activate(x: *Vst3, what: i32, direction: i32, i: usize, on: bool) void {
    _ = x.component.call(10, fn (*Object, i32, i32, i32, u8) callconv(.c) Result)(x.component, what, direction, @intCast(i), @intFromBool(on));
}
/// Asks for stereo, and gives every channel some memory: ours for the main
/// ones, and the same for all others.
fn wire(x: *Vst3) !void {
    const count = [2]usize{ x.busses(media.sound, 0), x.busses(media.sound, 1) };
    var wanted: [2][64]u64 = @splat(@splat(0));
    for (0..2) |d| for (wanted[d][0..count[d]], 0..) |*w, i| {
        const main_one = i == 0;
        if (main_one) w.* = stereo else _ = x.processor.call(4, fn (*Object, i32, i32, *u64) callconv(.c) Result)(x.processor, @intCast(d), @intCast(i), w);
    };
    // If it cannot, it stays as it is.
    _ = x.processor.call(3, fn (*Object, [*]u64, i32, [*]u64, i32) callconv(.c) Result)(x.processor, &wanted[0], @intCast(count[0]), &wanted[1], @intCast(count[1]));
    var total: usize = 0;
    for (0..2) |d| for (0..count[d]) |i| {
        total += @intCast((x.busAt(@intCast(d), i) orelse return error.Plugin).channels);
    };
    x.inputs = try x.alloc.alloc(abi.Audio, count[0]);
    x.outputs = try x.alloc.alloc(abi.Audio, count[1]);
    x.channels = try x.alloc.alloc(?[*]f32, total);
    var next: usize = 0;
    for ([_][]abi.Audio{ x.inputs, x.outputs }, 0..) |list, d| for (list, 0..) |*b, i| {
        const info = x.busAt(@intCast(d), i) orelse return error.Plugin;
        const n: usize = @intCast(info.channels);
        if (next + n > total) return error.Plugin;
        const all = x.channels[next..][0..n];
        next += n;
        b.* = .{ .buffers = all.ptr, .channels = info.channels };
        for (all) |*c| c.* = if (d == 0) &x.silence else &x.waste;
        const first = if (d == 0) &x.main_in else &x.main_out;
        const main_one = first.* == null and info.kind == 0;
        const taken = n > 0 and (main_one or d == 0 and x.side == null);
        for (@intFromBool(taken)..(n + 1) / 2) |k| {
            const pair = all[2 * k .. @min(n, 2 * k + 2)];
            const j = x.buses.add(d == 0, labelOf(&info.name), k, pair.len) orelse break;
            (if (d == 0) &x.in_bus[j] else &x.out_bus[j]).* = @intCast(i);
            const there = if (d == 0) &x.desk.more_in[j] else &x.desk.more_out[j];
            for (pair, there[0..pair.len]) |*c, *ours| c.* = ours;
            if (d == 0 and pair.len == 1) pair[0] = &x.singles[j];
        }
        if (!taken) continue;
        const pair = if (d == 1) &x.desk.output else if (main_one) &x.desk.input else &x.desk.side;
        for (all[0..@min(n, 2)], pair[0..@min(n, 2)]) |*c, *ours| c.* = ours;
        if (d == 0 and n == 1) all[0] = if (main_one) &x.mono else &x.mono_side;
        if (main_one) {
            first.* = i;
            x.activate(media.sound, @intCast(d), i, true);
            if (d == 0) x.ins = @intCast(@min(info.channels, 2));
        } else x.side = i;
    };
    x.hears = x.busses(media.notes, 0) > 0;
    if (x.hears) x.activate(media.notes, 0, 0, true);
    if (x.busses(media.notes, 1) > 0) x.activate(media.notes, 1, 0, true);
}
fn active(x: *Vst3, on: bool) void {
    const r = x.component.call(11, fn (*Object, u8) callconv(.c) Result)(x.component, @intFromBool(on));
    x.up = on and r == ok;
}
fn processing(x: *Vst3, on: bool) void {
    _ = x.processor.call(8, fn (*Object, u8) callconv(.c) Result)(x.processor, @intFromBool(on));
}
fn forget(x: *Vst3) void {
    x.values.deinit(x.alloc);
    x.unwire();
}
fn unwire(x: *Vst3) void {
    x.alloc.free(x.inputs);
    x.alloc.free(x.outputs);
    x.alloc.free(x.channels);
    x.inputs = &.{};
    x.outputs = &.{};
    x.channels = &.{};
    x.buses = .{};
    x.main_in = null;
    x.main_out = null;
    x.side = null;
    x.ins = 0;
    x.hears = false;
}
/// Nobody renders it any more.
pub fn close(x: *Vst3) void {
    x.rest();
    if (x.up) x.active(false);
    x.unlink();
    x.processor.release();
    end(x.component);
    x.component.release();
    x.forget();
    x.alloc.destroy(x);
}
pub fn survey(x: *Vst3) ![]Parameter {
    var out: std.ArrayList(Parameter) = .empty;
    errdefer out.deinit(x.alloc);
    // Whatever it says, nobody asks more often than a plug-in can have settings.
    if (x.controller) |c| for (0..@min(common.max_params, @as(usize, @intCast(@max(0, c.call(8, fn (*Object) callconv(.c) i32)(c)))))) |i| {
        var info = std.mem.zeroes(abi.Parameter);
        if (c.call(9, fn (*Object, i32, *abi.Parameter) callconv(.c) Result)(c, @intCast(i), &info) != ok) continue;
        // Those that a host may move, and those that show something. None that are hidden.
        const reads = info.flags & 1 << 1 != 0;
        if (info.flags & 1 == 0 and !reads or info.flags & 1 << 4 != 0) continue;
        try out.append(x.alloc, .{ .id = info.id, .steps = if (info.steps > 0 and info.steps <= 1000) @intCast(info.steps) else 0, .name = labelOf(&info.title), .reads = reads, .program = info.flags & 1 << 15 != 0 and info.steps > 0 and info.steps <= 1000 });
    };
    x.values = try .init(x.alloc, out.items);
    const all = try out.toOwnedSlice(x.alloc);
    x.parameters = all;
    x.refresh();
    x.assign();
    return all;
}
/// Asks which wheel moves what.
fn assign(x: *Vst3) void {
    const c = x.controller orelse return;
    const map = c.query(abi.mapping);
    defer if (map) |m| m.release();
    for (&x.wheels, 0..) |*w, i| {
        var id: u32 = nobody;
        const found = if (map) |m| m.call(3, fn (*Object, i32, i16, i16, *u32) callconv(.c) Result)(m, 0, 0, @intCast(i), &id) == ok else false;
        w.store(if (found) id else nobody, .monotonic);
    }
}
fn labelOf(w: *const abi.Wide) Label {
    var buf: [512]u8 = undefined;
    const n = std.unicode.utf16LeToUtf8(&buf, std.mem.sliceTo(w, 0)) catch return .{};
    return .from(buf[0..n]);
}
fn refresh(x: *Vst3) void {
    const c = x.controller orelse return;
    for (x.parameters, 0..) |*p, i| x.values.set(i, c.call(14, fn (*Object, u32) callconv(.c) f64)(c, p.id));
}
/// Any thread.
pub fn value(x: *const Vst3, i: usize) f32 {
    return x.values.get(i);
}
/// Audio thread. It arrives with the next block.
pub fn set(x: *Vst3, i: usize, v: f32) void {
    x.values.set(i, v);
    _ = x.moves.put(x.parameters[i].id, v);
}
/// The window shows what a knob did.
pub fn tell(x: *Vst3, i: usize) void {
    x.show(x.parameters[i].id, x.values.get(i));
}
fn show(x: *Vst3, id: u32, v: f64) void {
    const c = x.controller orelse return;
    _ = c.call(15, fn (*Object, u32, f64) callconv(.c) Result)(c, id, v);
}
pub fn says(x: *const Vst3, i: usize, v: f32) Label {
    const c = x.controller orelse return .{};
    var w: abi.Wide = @splat(0);
    if (c.call(10, fn (*Object, u32, f64, *abi.Wide) callconv(.c) Result)(c, x.parameters[i].id, v, &w) != ok) return .{};
    return labelOf(&w);
}
/// Audio thread, just before the block is rendered, and in the order of time.
pub fn note(x: *Vst3, on: bool, pitch: u7, velocity: u7, time: u32) void {
    x.memberNote(on, pitch, velocity, time, .{});
}
pub fn memberNote(x: *Vst3, on: bool, pitch: u7, velocity: u7, time: u32, member: @import("midi").Mpe.Member) void {
    x.desk.record(member, on, time);
    const k = &x.keys;
    if (k.count == k.all.len) return;
    k.all[k.count] = .{ .offset = @intCast(time), .kind = @intFromBool(!on), .data = if (on) .{ .on = .{ .channel = member.channel, .id = member.nativeId(), .pitch = pitch, .velocity = @as(f32, @floatFromInt(@max(1, velocity))) / 127 } } else .{ .off = .{ .pitch = pitch, .id = member.nativeId(), .channel = member.channel, .velocity = @as(f32, @floatFromInt(velocity)) / 127 } } };
    k.count += 1;
}
pub fn bend(x: *Vst3, t: *const sig.Turn, time: u32) void {
    if (t.member.id != 0 and t.number != midi.pressure) {
        const axis = midi.Mpe.Axis.of(t.number) orelse return;
        const k = &x.keys;
        if (k.count == k.all.len) return;
        // VST3 tuning spans +/- 120 semitones around 0.5.
        k.all[k.count] = .{ .offset = @intCast(time), .kind = 4, .data = .{ .expression = .{
            .what = switch (axis) {
                .pitch => 2,
                .timbre => 5,
                .slide => 4,
                .pressure => unreachable,
            },
            .id = t.member.id,
            .value = if (axis == .pitch) 0.5 + @as(f64, t.value) * @as(f64, @floatFromInt(t.member.range)) / 240 else t.value,
        } } };
        k.count += 1;
        return;
    }
    if (t.pitch) |pitch| {
        const k = &x.keys;
        if (k.count == k.all.len) return;
        k.all[k.count] = .{ .offset = @intCast(time), .kind = 3, .data = .{ .pressure = .{ .pitch = pitch, .value = t.value, .id = t.member.nativeId(), .channel = t.member.channel } } };
        k.count += 1;
        return;
    }
    const id = x.wheels[t.number].load(.monotonic);
    if (id == nobody) return;
    const v: f64 = if (t.number == midi.bend) (@as(f64, t.value) + 1) / 2 else t.value;
    if (!x.moves.putAt(id, v, time)) return;
    x.values.hear(id, v);
    // The other half hears about it too.
    _ = x.reports.push(.{ .id = id, .value = v });
}
/// Audio thread. False if nothing came out.
pub fn run(x: *Vst3, frames: usize) bool {
    defer x.desk.finishBlock();
    const d = x.desk;
    if (!x.up) {
        x.moves.clear();
        x.keys.count = 0;
        return false;
    }
    if (!x.awake) {
        x.processing(true);
        x.awake = true;
    }
    while (x.moves.room()) {
        const e = x.edits.pop() orelse break;
        _ = x.moves.put(e.id, e.value);
    }
    Desk.mono(&d.input, x.mono[0..frames]);
    Desk.mono(&d.side, x.mono_side[0..frames]);
    for (x.buses.ins[0..x.buses.in_count], 0..) |*b, j| if (b.channels == 1) Desk.mono(&d.more_in[j], x.singles[j][0..frames]);
    @memset(&x.silence, 0);
    const beat = d.beat.load(.monotonic);
    const tempo = d.tempo.load(.monotonic);
    const C = abi.Context;
    const music = d.musical.get();
    const song = C{
        .state = C.has_beats | C.has_tempo | C.has_bar | C.has_signature | C.has_continuous | (if (music.end > music.start) @as(u32, C.has_cycle | C.cycle_active) else 0) | (if (music.recording) @as(u32, C.recording) else 0) | (if (d.playing.load(.monotonic)) @as(u32, C.playing) else 0),
        .rate = d.rate,
        .samples = @intFromFloat(@round(d.second.load(.monotonic) * d.rate)),
        .continuous = x.sample,
        .beats = beat,
        .bar = music.bar,
        .signature_n = music.upper,
        .signature_d = music.lower,
        .start = music.start,
        .end = music.end,
        .tempo = tempo,
    };
    var data = abi.Process{
        .mode = if (d.offline) abi.offline else 0,
        .frames = @intCast(frames),
        .input_count = @intCast(x.inputs.len),
        .output_count = @intCast(x.outputs.len),
        .inputs = x.inputs.ptr,
        .outputs = x.outputs.ptr,
        .changes = &x.moves.object,
        .output_changes = &x.moved.object,
        .input_events = &x.keys.object,
        .events = &x.played,
        .context = &song,
    };
    const result = x.processor.call(9, fn (*Object, *abi.Process) callconv(.c) Result)(x.processor, &data);
    x.sample += @intCast(frames);
    x.moves.clear();
    x.keys.count = 0;
    for (x.moved.all[0..x.moved.count]) |*q| {
        x.values.hear(q.id, q.value);
        _ = x.reports.push(.{ .id = q.id, .value = q.value });
    }
    x.moved.clear();
    for (x.buses.outs[0..x.buses.out_count], 0..) |*b, j| if (b.channels == 1) @memcpy(d.more_out[j][1][0..frames], d.more_out[j][0][0..frames]);
    const m = x.main_out orelse return x.buses.out_count > 0 and result == ok;
    if (x.outputs[m].channels == 1) @memcpy(d.output[1][0..frames], d.output[0][0..frames]);
    return result == ok;
}
/// Audio thread, or anyone once it has gone: no more blocks for now.
pub fn rest(x: *Vst3) void {
    if (x.awake) x.processing(false);
    x.awake = false;
}
/// While it rests. Cables came or went, and only what has one is switched on.
pub fn restart(x: *Vst3, plugs: common.Plugs) void {
    x.wants_restart.store(false, .monotonic);
    const rewire = x.wants_io.swap(false, .acq_rel) or !x.up;
    if (x.up) x.active(false);
    if (rewire) {
        x.unwire();
        x.configure() catch {
            x.unwire();
            x.late = 0;
            return;
        };
    }
    if (x.side) |i| x.activate(media.sound, 0, i, plugs.side());
    for ([_][]const u8{ x.in_bus[0..x.buses.in_count], x.out_bus[0..x.buses.out_count] }, 0..) |list, k| for (list, 0..) |bus, j| {
        // More channels of one that is on already.
        if (k == 0 and (x.main_in == bus or x.side == bus) or k == 1 and x.main_out == bus) continue;
        // Several jacks may share one.
        if (j > 0 and list[j - 1] == bus) continue;
        const on = for (list, 0..) |other, i| {
            if (other == bus and (if (k == 0) plugs.in(i) else plugs.out(i))) break true;
        } else false;
        x.activate(media.sound, @intCast(k), bus, on);
    };
    x.start();
}
/// Whether it has to start again because of a cable that came or went.
pub fn minds(x: *const Vst3, a: common.Plugs, b: common.Plugs) bool {
    return x.side != null and a.side() != b.side() or a.ins >> 1 != b.ins >> 1 or a.outs != b.outs;
}
/// Several times a second. True if it has to rest and start again.
pub fn tick(x: *Vst3) bool {
    while (x.reports.pop()) |r| x.show(r.id, r.value);
    if (x.wants_values.swap(false, .acq_rel)) x.refresh();
    if (x.wants_wheels.swap(false, .acq_rel)) x.assign();
    return x.wants_restart.load(.acquire);
}
/// Both halves: how long the first one is, and then one after the other.
pub fn save(x: *const Vst3, alloc: std.mem.Allocator) ![]u8 {
    return x.saveWithin(alloc, common.max_state);
}
/// The same with another limit for all of it. A plug-in that writes more has no state.
pub fn saveWithin(x: *const Vst3, alloc: std.mem.Allocator, most: usize) ![]u8 {
    var s = Stream{ .alloc = alloc, .most = most };
    defer s.bytes.deinit(alloc);
    try s.bytes.appendNTimes(alloc, 0, 4);
    s.from = 4;
    const result = x.component.call(13, fn (*Object, *Object) callconv(.c) Result)(x.component, &s.object);
    if (s.failed) return error.OutOfMemory;
    if (s.over) return error.PluginState;
    if (result == abi.missing) s.bytes.shrinkRetainingCapacity(4) else if (result != ok) return error.PluginState;
    const n = s.bytes.items.len - 4;
    s.from += n;
    s.at = 0;
    if (x.controller) |c| if (c.call(7, fn (*Object, *Object) callconv(.c) Result)(c, &s.object) != ok) s.bytes.shrinkRetainingCapacity(4 + n);
    if (s.failed) return error.OutOfMemory;
    if (s.over) return error.PluginState;
    std.mem.writeInt(u32, s.bytes.items[0..4], @intCast(n), .little);
    return s.bytes.toOwnedSlice(alloc);
}
/// What a file with a preset holds, in the way that `restore` takes it. It belongs to the
/// caller. The file begins with whose it is and where its list of parts is.
pub fn unpack(alloc: std.mem.Allocator, id: *const Id, file: []const u8) ![]u8 {
    if (file.len < 48 or !std.mem.eql(u8, file[0..4], "VST3")) return error.NoPreset;
    var whose: Id = undefined;
    _ = std.fmt.hexToBytes(&whose, file[8..40]) catch return error.NoPreset;
    if (!std.mem.eql(u8, &whose, id)) return error.OtherPlugin;
    const at = std.math.cast(usize, std.mem.readInt(i64, file[40..48], .little)) orelse return error.NoPreset;
    if (at > file.len or file.len - at < 8 or !std.mem.eql(u8, file[at..][0..4], "List")) return error.NoPreset;
    var parts = [2][]const u8{ "", "" };
    var left = file[at + 8 ..];
    for (0..std.mem.readInt(u32, file[at + 4 ..][0..4], .little)) |_| {
        if (left.len < 20) return error.NoPreset;
        defer left = left[20..];
        const k: usize = if (std.mem.eql(u8, left[0..4], "Comp")) 0 else if (std.mem.eql(u8, left[0..4], "Cont")) 1 else continue;
        const from = std.math.cast(usize, std.mem.readInt(i64, left[4..12], .little)) orelse return error.NoPreset;
        const long = std.math.cast(usize, std.mem.readInt(i64, left[12..20], .little)) orelse return error.NoPreset;
        if (from > file.len or long > file.len - from) return error.NoPreset;
        parts[k] = file[from..][0..long];
    }
    if (parts[0].len == 0) return error.NoPreset;
    const out = try alloc.alloc(u8, 4 + parts[0].len + parts[1].len);
    std.mem.writeInt(u32, out[0..4], @intCast(parts[0].len), .little);
    @memcpy(out[4..][0..parts[0].len], parts[0]);
    @memcpy(out[4 + parts[0].len ..], parts[1]);
    return out;
}
pub fn restore(x: *Vst3, state: []const u8) !void {
    if (state.len < 4 or state.len > common.max_state) return error.PluginState;
    const n = std.mem.readInt(u32, state[0..4], .little);
    if (n > state.len - 4) return error.PluginState;
    const parts = [_][]const u8{ state[4..][0..n], state[4 + n ..] };
    var s = Stream{ .alloc = x.alloc };
    defer s.bytes.deinit(x.alloc);
    const give = struct {
        fn f(to: *Object, comptime slot: usize, from: *Stream, bytes: []const u8) !void {
            from.at = 0;
            from.bytes.clearRetainingCapacity();
            try from.bytes.appendSlice(from.alloc, bytes);
            const result = to.call(slot, fn (*Object, *Object) callconv(.c) Result)(to, &from.object);
            // A combined controller can omit the mirror of the component state.
            if (result != ok and !(slot == 5 and result == abi.missing)) return error.PluginState;
        }
    }.f;
    if (parts[0].len > 0) try give(x.component, 12, &s, parts[0]);
    if (x.controller) |c| {
        if (parts[0].len > 0) try give(c, 5, &s, parts[0]);
        if (parts[1].len > 0) try give(c, 6, &s, parts[1]);
    }
    x.refresh();
}

// Its window.
fn sizeOf(v: *Object) ?common.Size {
    var r = abi.Rect{ .right = 0, .bottom = 0 };
    if (v.call(9, fn (*Object, *abi.Rect) callconv(.c) Result)(v, &r) != ok or r.right <= r.left or r.bottom <= r.top) return null;
    return .{ .w = @floatFromInt(r.right - r.left), .h = @floatFromInt(r.bottom - r.top) };
}
fn rectOf(s: common.Size) abi.Rect {
    return .{ .right = @intFromFloat(@max(1, @round(s.w))), .bottom = @intFromFloat(@max(1, @round(s.h))) };
}
/// Puts the plug-in's view into one of ours, and tells how large it is.
pub fn attach(x: *Vst3, parent: *anyopaque, frame: common.Frame) !common.Size {
    const c = x.controller orelse return error.NoWindow;
    const v = c.call(17, fn (*Object, abi.String) callconv(.c) ?*Object)(c, "editor") orelse return error.NoWindow;
    errdefer v.release();
    if (v.call(3, fn (*Object, abi.String) callconv(.c) Result)(v, "NSView") != ok) return error.NoWindow;
    x.view = v;
    x.frame = frame;
    errdefer {
        x.view = null;
        x.frame = null;
    }
    const setFrame = v.call(12, fn (*Object, ?*Object) callconv(.c) Result);
    _ = setFrame(v, &x.frame_object);
    const before = sizeOf(v);
    if (v.call(4, fn (*Object, *anyopaque, abi.String) callconv(.c) Result)(v, parent, "NSView") != ok) {
        _ = setFrame(v, null);
        return error.NoWindow;
    }
    return sizeOf(v) orelse before orelse .{ .w = 640, .h = 480 };
}
pub fn detach(x: *Vst3) void {
    const v = x.view orelse return;
    x.view = null;
    x.frame = null;
    _ = v.call(12, fn (*Object, ?*Object) callconv(.c) Result)(v, null);
    _ = v.call(5, fn (*Object) callconv(.c) Result)(v);
    v.release();
}
pub fn stretches(x: *const Vst3) bool {
    const v = x.view orelse return false;
    return v.call(13, fn (*Object) callconv(.c) Result)(v) == ok;
}
/// The window was made this large. Tells how large the view is then.
pub fn stretch(x: *Vst3, to: common.Size) common.Size {
    const v = x.view orelse return to;
    var r = rectOf(to);
    _ = v.call(14, fn (*Object, *abi.Rect) callconv(.c) Result)(v, &r);
    if (r.right <= r.left or r.bottom <= r.top or v.call(10, fn (*Object, *abi.Rect) callconv(.c) Result)(v, &r) != ok)
        return sizeOf(v) orelse to;
    return .{ .w = @floatFromInt(r.right - r.left), .h = @floatFromInt(r.bottom - r.top) };
}

// What the plug-in may ask of us. Objects that are part of a longer life need
// no counting.
fn one(_: *Object) callconv(.c) u32 {
    return 1;
}
fn asks(comptime names: []const *const [32:0]u8) fn (*Object, *const Id, *?*Object) callconv(.c) Result {
    return struct {
        fn f(o: *Object, id: *const Id, out: *?*Object) callconv(.c) Result {
            inline for (names ++ .{abi.unknown}) |name| if (abi.matches(id, name)) {
                o.retain();
                out.* = o;
                return ok;
            };
            out.* = null;
            return abi.unsupported;
        }
    }.f;
}
/// Symbiosis itself.
var application = Object{ .vt = &application_table };
const application_table = abi.table(.{ asks(&.{abi.application}), one, one, ourName, ourMake });
fn ourName(_: *Object, out: *abi.Wide) callconv(.c) Result {
    out.* = @splat(0);
    for ("Symbiosis", 0..) |ch, i| out[i] = ch;
    return ok;
}
fn ourMake(_: *Object, id: *const Id, _: *const Id, out: *?*Object) callconv(.c) Result {
    out.* = null;
    if (abi.matches(id, abi.message)) {
        const m = heap.create(Message) catch return abi.no;
        m.* = .{ .list = heap.create(List) catch {
            heap.destroy(m);
            return abi.no;
        } };
        m.list.* = .{};
        out.* = &m.object;
        return ok;
    }
    if (abi.matches(id, abi.attributes)) {
        const l = heap.create(List) catch return abi.no;
        l.* = .{};
        out.* = &l.object;
        return ok;
    }
    return abi.unsupported;
}
/// What one half of a plug-in sends to the other.
const Message = struct {
    object: Object = .{ .vt = &abi.table(.{ asks(&.{abi.message}), keep, drop, getName, setName, getList }) },
    refs: Atomic(u32) = .init(1),
    name: [128:0]u8 = @splat(0),
    list: *List,
    fn of(o: *Object) *Message {
        return @alignCast(@fieldParentPtr("object", o));
    }
    fn keep(o: *Object) callconv(.c) u32 {
        return of(o).refs.fetchAdd(1, .monotonic) + 1;
    }
    fn drop(o: *Object) callconv(.c) u32 {
        const m = of(o);
        const left = m.refs.fetchSub(1, .acq_rel) - 1;
        if (left == 0) {
            m.list.object.release();
            heap.destroy(m);
        }
        return left;
    }
    fn getName(o: *Object) callconv(.c) abi.String {
        return &of(o).name;
    }
    fn setName(o: *Object, name_: ?abi.String) callconv(.c) void {
        const m = of(o);
        m.name = @splat(0);
        const from = std.mem.span(name_ orelse return);
        const n = @min(from.len, m.name.len);
        @memcpy(m.name[0..n], from[0..n]);
    }
    fn getList(o: *Object) callconv(.c) *Object {
        return &of(o).list.object;
    }
};
const List = struct {
    object: Object = .{ .vt = &abi.table(.{ asks(&.{abi.attributes}), keep, drop, setInt, getInt, setFloat, getFloat, setString, getString, setBinary, getBinary }) },
    refs: Atomic(u32) = .init(1),
    all: std.StringArrayHashMapUnmanaged(Attribute) = .empty,
    const Attribute = union(enum) { int: i64, float: f64, bytes: []u8 };
    fn of(o: *Object) *List {
        return @alignCast(@fieldParentPtr("object", o));
    }
    fn keep(o: *Object) callconv(.c) u32 {
        return of(o).refs.fetchAdd(1, .monotonic) + 1;
    }
    fn drop(o: *Object) callconv(.c) u32 {
        const l = of(o);
        const left = l.refs.fetchSub(1, .acq_rel) - 1;
        if (left == 0) {
            for (l.all.keys(), l.all.values()) |k, v| {
                heap.free(k);
                if (v == .bytes) heap.free(v.bytes);
            }
            l.all.deinit(heap);
            heap.destroy(l);
        }
        return left;
    }
    fn put(l: *List, name_: abi.String, v: Attribute) Result {
        const key = std.mem.span(name_);
        const place = l.all.getOrPut(heap, key) catch return abi.no;
        if (place.found_existing) {
            if (place.value_ptr.* == .bytes) heap.free(place.value_ptr.bytes);
        } else place.key_ptr.* = heap.dupe(u8, key) catch {
            _ = l.all.pop();
            return abi.no;
        };
        place.value_ptr.* = v;
        return ok;
    }
    fn setInt(o: *Object, name_: abi.String, v: i64) callconv(.c) Result {
        return of(o).put(name_, .{ .int = v });
    }
    fn getInt(o: *Object, name_: abi.String, out: *i64) callconv(.c) Result {
        const v = of(o).all.get(std.mem.span(name_)) orelse return abi.no;
        if (v != .int) return abi.no;
        out.* = v.int;
        return ok;
    }
    fn setFloat(o: *Object, name_: abi.String, v: f64) callconv(.c) Result {
        return of(o).put(name_, .{ .float = v });
    }
    fn getFloat(o: *Object, name_: abi.String, out: *f64) callconv(.c) Result {
        const v = of(o).all.get(std.mem.span(name_)) orelse return abi.no;
        if (v != .float) return abi.no;
        out.* = v.float;
        return ok;
    }
    /// With the zero at its end.
    fn setString(o: *Object, name_: abi.String, v: [*:0]const u16) callconv(.c) Result {
        const n = (std.mem.span(v).len + 1) * 2;
        return setBinary(o, name_, @ptrCast(v), @intCast(n));
    }
    fn getString(o: *Object, name_: abi.String, out: [*]u16, room: u32) callconv(.c) Result {
        const v = of(o).all.get(std.mem.span(name_)) orelse return abi.no;
        if (v != .bytes or room < 2) return abi.no;
        const n = @min(v.bytes.len, room) / 2;
        @memcpy(@as([*]u8, @ptrCast(out))[0 .. n * 2], v.bytes[0 .. n * 2]);
        if (n > 0) out[n - 1] = 0 else out[0] = 0;
        return ok;
    }
    fn setBinary(o: *Object, name_: abi.String, v: [*]const u8, n: u32) callconv(.c) Result {
        const own = heap.dupe(u8, v[0..n]) catch return abi.no;
        const done = of(o).put(name_, .{ .bytes = own });
        if (done != ok) heap.free(own);
        return done;
    }
    fn getBinary(o: *Object, name_: abi.String, out: *?[*]const u8, n: *u32) callconv(.c) Result {
        const v = of(o).all.get(std.mem.span(name_)) orelse return abi.no;
        if (v != .bytes) return abi.no;
        out.* = v.bytes.ptr;
        n.* = @intCast(v.bytes.len);
        return ok;
    }
};
/// Bytes that a plug-in writes or reads.
const Stream = struct {
    object: Object = .{ .vt = &abi.table(.{ asks(&.{abi.stream}), one, one, read, write, seek, tellAt }) },
    alloc: std.mem.Allocator,
    bytes: std.ArrayList(u8) = .empty,
    /// Where the plug-in's part begins, and where it is in there.
    from: usize = 0,
    at: usize = 0,
    failed: bool = false,
    /// So long may all of it get, and whether the plug-in wanted more.
    most: usize = common.max_state,
    over: bool = false,
    fn of(o: *Object) *Stream {
        return @alignCast(@fieldParentPtr("object", o));
    }
    fn read(o: *Object, to: [*]u8, n: i32, done: ?*i32) callconv(.c) Result {
        const s = of(o);
        const all = s.bytes.items[s.from..];
        const k = @min(@as(usize, @intCast(@max(0, n))), all.len -| s.at);
        @memcpy(to[0..k], all[@min(s.at, all.len)..][0..k]);
        s.at += k;
        if (done) |d| d.* = @intCast(k);
        return ok;
    }
    fn write(o: *Object, from: [*]const u8, n: i32, done: ?*i32) callconv(.c) Result {
        const s = of(o);
        const k: usize = @intCast(@max(0, n));
        const need = s.from + s.at + k;
        // No state is that long. Nothing of it is kept, so that half of one is not
        // taken for a whole one.
        if (need > s.most) {
            s.over = true;
            if (done) |d| d.* = 0;
            return abi.no;
        }
        if (need > s.bytes.items.len) s.bytes.resize(s.alloc, need) catch {
            s.failed = true;
            if (done) |d| d.* = 0;
            return abi.no;
        };
        @memcpy(s.bytes.items[s.from + s.at ..][0..k], from[0..k]);
        s.at += k;
        if (done) |d| d.* = @intCast(k);
        return ok;
    }
    fn seek(o: *Object, to: i64, how: i32, out: ?*i64) callconv(.c) Result {
        const s = of(o);
        const long: i64 = @intCast(s.bytes.items.len - s.from);
        const base: i64 = switch (how) {
            0 => 0,
            1 => @intCast(s.at),
            2 => long,
            else => return abi.invalid,
        };
        s.at = @intCast(std.math.clamp(base +| to, 0, long));
        if (out) |x| x.* = @intCast(s.at);
        return ok;
    }
    fn tellAt(o: *Object, out: *i64) callconv(.c) Result {
        out.* = @intCast(of(o).at);
        return ok;
    }
};
/// One queue per parameter, with one point per sample. Knob edits arrive at
/// zero and MIDI mappings keep their offsets even when the wheel moves twice.
const Changes = struct {
    object: Object = .{ .vt = &abi.table(.{ asks(&.{abi.changes}), one, one, countAll, at, add }) },
    all: [128]Queue = @splat(.{}),
    count: usize = 0,
    /// The plug-in may add some.
    open: bool = false,
    const Queue = struct {
        object: Object = .{ .vt = &abi.table(.{ asks(&.{abi.queue}), one, one, which, points, point, addPoint }) },
        id: u32 = 0,
        value: f64 = 0,
        frames: u64 = 0,
        values: [sig.block]f64 = undefined,
        fn me(o: *Object) *Queue {
            return @alignCast(@fieldParentPtr("object", o));
        }
        fn which(o: *Object) callconv(.c) u32 {
            return me(o).id;
        }
        fn points(o: *Object) callconv(.c) i32 {
            return @popCount(me(o).frames);
        }
        fn point(o: *Object, i: i32, frame: *i32, v: *f64) callconv(.c) Result {
            const q = me(o);
            var mask = q.frames;
            if (i < 0 or i >= @popCount(mask)) return abi.invalid;
            for (0..@intCast(i)) |_| mask &= mask - 1;
            const offset = @ctz(mask);
            frame.* = offset;
            v.* = q.values[offset];
            return ok;
        }
        /// Only the last one counts.
        fn addPoint(o: *Object, _: i32, v: f64, i: ?*i32) callconv(.c) Result {
            me(o).value = v;
            me(o).values[0] = v;
            me(o).frames = 1;
            if (i) |x| x.* = 0;
            return ok;
        }
    };
    fn of(o: *Object) *Changes {
        return @alignCast(@fieldParentPtr("object", o));
    }
    fn room(c: *const Changes) bool {
        return c.count < c.all.len;
    }
    fn clear(c: *Changes) void {
        c.count = 0;
    }
    fn place(c: *Changes, id: u32) ?usize {
        for (c.all[0..c.count], 0..) |*q, i| if (q.id == id) return i;
        if (!c.room()) return null;
        c.all[c.count].id = id;
        c.all[c.count].frames = 0;
        c.count += 1;
        return c.count - 1;
    }
    fn put(c: *Changes, id: u32, v: f64) bool {
        return c.putAt(id, v, 0);
    }
    fn putAt(c: *Changes, id: u32, v: f64, time: u32) bool {
        if (time >= sig.block) return false;
        const q = &c.all[c.place(id) orelse return false];
        q.values[time] = v;
        q.frames |= @as(u64, 1) << @intCast(time);
        return true;
    }
    fn countAll(o: *Object) callconv(.c) i32 {
        return @intCast(of(o).count);
    }
    fn at(o: *Object, i: i32) callconv(.c) ?*Object {
        const c = of(o);
        return if (i >= 0 and i < c.count) &c.all[@intCast(i)].object else null;
    }
    fn add(o: *Object, id: *const u32, i: ?*i32) callconv(.c) ?*Object {
        const c = of(o);
        const k = (if (c.open) c.place(id.*) else null) orelse return null;
        if (i) |x| x.* = @intCast(k);
        return &c.all[k].object;
    }
};
/// Notes that go in with a block. Those that come out go to the desk at once.
const Keys = struct {
    object: Object = .{ .vt = &abi.table(.{ asks(&.{abi.events}), one, one, countAll, get, refuse }) },
    all: [256]abi.Event = undefined,
    count: usize = 0,
    const out = abi.table(.{ asks(&.{abi.events}), one, one, none, nothingAt, hear });
    fn of(o: *Object) *Keys {
        return @alignCast(@fieldParentPtr("object", o));
    }
    fn countAll(o: *Object) callconv(.c) i32 {
        return @intCast(of(o).count);
    }
    fn get(o: *Object, i: i32, e: *abi.Event) callconv(.c) Result {
        const k = of(o);
        if (i < 0 or i >= k.count) return abi.invalid;
        e.* = k.all[@intCast(i)];
        return ok;
    }
    fn refuse(_: *Object, _: *const abi.Event) callconv(.c) Result {
        return abi.no;
    }
    fn none(_: *Object) callconv(.c) i32 {
        return 0;
    }
    fn nothingAt(_: *Object, _: i32, _: *abi.Event) callconv(.c) Result {
        return abi.invalid;
    }
    fn hear(o: *Object, e: *const abi.Event) callconv(.c) Result {
        const x: *Vst3 = @alignCast(@fieldParentPtr("played", o));
        const frame: u32 = @intCast(@max(0, e.offset));
        switch (e.kind) {
            0 => x.desk.play(e.data.on.velocity > 0, e.data.on.pitch, e.data.on.velocity, frame, x.desk.lookup(e.data.on.channel, e.data.on.id, frame)),
            1 => x.desk.play(false, e.data.off.pitch, e.data.off.velocity, frame, x.desk.lookup(e.data.off.channel, e.data.off.id, frame)),
            3 => if (e.data.pressure.pitch >= 0 and e.data.pressure.pitch < 128) x.desk.wheel(midi.pressure, std.math.clamp(e.data.pressure.value, 0, 1), @intCast(e.data.pressure.pitch), frame, x.desk.lookup(e.data.pressure.channel, e.data.pressure.id, frame)),
            4 => {
                const a = e.data.expression;
                const member = x.desk.lookup(-1, a.id, frame);
                if (member.id == 0) return ok;
                const v: f32 = @floatCast(a.value);
                switch (a.what) {
                    2 => x.desk.wheel(midi.bend, std.math.clamp((v - 0.5) * 240 / @as(f32, @floatFromInt(member.range)), -1, 1), null, frame, member),
                    4, 5 => x.desk.wheel(if (a.what == 4) 73 else 74, std.math.clamp(v, 0, 1), null, frame, member),
                    else => {},
                }
            },
            abi.Event.control => {
                const c = &e.data.control;
                const ch: u8 = @intCast(std.math.clamp(c.channel, 0, 15));
                const low: u8 = @intCast(@max(0, c.value));
                const high: u8 = @intCast(@max(0, c.value2));
                switch (c.number) {
                    0...127 => x.desk.message(.{ 0xb0 | ch, c.number, low }, frame),
                    midi.pressure => x.desk.message(.{ 0xd0 | ch, low, 0 }, frame),
                    midi.bend => x.desk.message(.{ 0xe0 | ch, low, high }, frame),
                    131 => x.desk.message(.{ 0xa0 | ch, low, high }, frame),
                    else => {},
                }
            },
            else => {},
        }
        return ok;
    }
};
/// What is done in the window.
const handler_table = abi.table(.{ askHandler, one, one, nothing, edit, nothing, restartAs });
const handler2_table = abi.table(.{ askHandler2, one, one, dirty, wantsWindow, plain, plain });
fn askHandler(o: *Object, id: *const Id, out: *?*Object) callconv(.c) Result {
    const x: *Vst3 = @alignCast(@fieldParentPtr("handler", o));
    out.* = if (abi.matches(id, abi.handler) or abi.matches(id, abi.unknown)) &x.handler else if (abi.matches(id, abi.handler2)) &x.handler2 else null;
    return if (out.* == null) abi.unsupported else ok;
}
fn askHandler2(o: *Object, id: *const Id, out: *?*Object) callconv(.c) Result {
    const x: *Vst3 = @alignCast(@fieldParentPtr("handler2", o));
    return askHandler(&x.handler, id, out);
}
fn nothing(_: *Object, _: u32) callconv(.c) Result {
    return ok;
}
fn plain(_: *Object) callconv(.c) Result {
    return ok;
}
fn dirty(_: *Object, _: u8) callconv(.c) Result {
    return ok;
}
fn wantsWindow(_: *Object, _: ?abi.String) callconv(.c) Result {
    return abi.no;
}
/// Should come from the main thread, but not every plug-in keeps to that.
fn edit(o: *Object, id: u32, v: f64) callconv(.c) Result {
    const x: *Vst3 = @alignCast(@fieldParentPtr("handler", o));
    x.values.hear(id, v);
    while (x.editing.swap(true, .acquire)) std.atomic.spinLoopHint();
    defer x.editing.store(false, .release);
    return if (x.edits.push(.{ .id = id, .value = v })) ok else abi.no;
}
fn restartAs(o: *Object, flags: i32) callconv(.c) Result {
    const x: *Vst3 = @alignCast(@fieldParentPtr("handler", o));
    const now = std.Thread.getCurrentId() == x.main and x.starting;
    // Other busses, another latency, or everything.
    if (!now and flags & (1 << 0 | 1 << 1) != 0) x.wants_io.store(true, .release);
    if (!now and flags & (1 << 0 | 1 << 1 | 1 << 3) != 0) x.wants_restart.store(true, .release);
    if (flags & (1 << 0 | 1 << 2) != 0) x.wants_values.store(true, .release);
    if (flags & (1 << 0 | 1 << 5) != 0) x.wants_wheels.store(true, .release);
    return ok;
}
const frame_table = abi.table(.{ asks(&.{abi.frame}), one, one, resize });
fn resize(o: *Object, v: *Object, r: *abi.Rect) callconv(.c) Result {
    const x: *Vst3 = @alignCast(@fieldParentPtr("frame_object", o));
    const f = x.frame orelse return abi.no;
    f.resize(f.context, .{ .w = @floatFromInt(r.right - r.left), .h = @floatFromInt(r.bottom - r.top) });
    _ = v.call(10, fn (*Object, *abi.Rect) callconv(.c) Result)(v, r);
    return ok;
}
