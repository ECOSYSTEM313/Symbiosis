//! The devices as VST3 plug-ins. Sound and settings share one object, so there is only one
//! state. The functions follow the tables of Steinberg's interfaces, see
//! `rack/plugin/vst3_abi.zig`.
const std = @import("std");
const v = @import("../rack/plugin/vst3_abi.zig");
const midi = @import("midi");
const sig = @import("../rack/signal.zig");
const Shelf = @import("shelf.zig");
const Core = @import("core.zig");
const Face = @import("face.zig");
const window = @import("window.zig");
const Obj = v.Object;
const Id = v.Id;
const R = v.Result;
const Atomic = std.atomic.Value;
/// Hosts make plug-ins on more than one thread.
const heap = std.heap.smp_allocator;

fn ascii(to: []u8, text: []const u8) void {
    @memset(to, 0);
    const n = @min(text.len, to.len - 1);
    @memcpy(to[0..n], text[0..n]);
}
fn wide(to: []u16, text: []const u8) void {
    @memset(to, 0);
    var part = text;
    // A letter that does not fit as a whole is left out.
    while ((std.unicode.calcUtf16LeLen(part) catch return) >= to.len) part = part[0 .. part.len - 1];
    _ = std.unicode.utf8ToUtf16Le(to, part) catch {};
}

// The factory is there for as long as the file is.
const factory_table = v.table(.{ factoryQuery, one, one, factoryInfo, classCount, classInfo, create, classInfo2, classInfoWide, hostContext });
var factory = Obj{ .vt = &factory_table };
pub fn getFactory() callconv(.c) *Obj {
    return &factory;
}
fn one(_: *Obj) callconv(.c) u32 {
    return 1;
}
fn factoryQuery(_: *Obj, iid: *const Id, out: *?*Obj) callconv(.c) R {
    out.* = null;
    inline for (.{ v.unknown, v.factory, v.factory2, v.factory3 }) |x| if (v.matches(iid, x)) {
        out.* = &factory;
        return v.ok;
    };
    return v.unsupported;
}
fn factoryInfo(_: *Obj, info: *v.FactoryInfo) callconv(.c) R {
    // Its texts are in Unicode.
    info.* = .{ .vendor = undefined, .url = undefined, .email = undefined, .flags = 1 << 4 };
    ascii(&info.vendor, Shelf.maker);
    ascii(&info.url, Shelf.page);
    ascii(&info.email, "");
    return v.ok;
}
fn classCount(_: *Obj) callconv(.c) i32 {
    return @intCast(Shelf.all.len);
}
fn deviceAt(i: i32) ?*const Shelf.Device {
    return if (i < 0 or i >= Shelf.all.len) null else &Shelf.all[@intCast(i)];
}
const category = "Audio Module Class";
const sdk = "VST 3.8.1";
fn classInfo(_: *Obj, i: i32, info: *v.ClassInfo) callconv(.c) R {
    const d = deviceAt(i) orelse return v.invalid;
    info.* = .{ .cid = v.native(d.class()) };
    ascii(&info.category, category);
    ascii(&info.name, d.name);
    return v.ok;
}
fn classInfo2(o: *Obj, i: i32, info: *v.ClassInfo2) callconv(.c) R {
    const d = deviceAt(i) orelse return v.invalid;
    _ = classInfo(o, i, &info.basic);
    info.flags = 0;
    ascii(&info.categories, d.sort.words());
    ascii(&info.vendor, Shelf.maker);
    ascii(&info.version, Shelf.version);
    ascii(&info.sdk, sdk);
    return v.ok;
}
fn classInfoWide(_: *Obj, i: i32, info: *v.ClassInfoW) callconv(.c) R {
    const d = deviceAt(i) orelse return v.invalid;
    info.* = .{ .cid = v.native(d.class()) };
    ascii(&info.category, category);
    wide(&info.name, d.name);
    ascii(&info.categories, d.sort.words());
    wide(&info.vendor, Shelf.maker);
    wide(&info.version, Shelf.version);
    wide(&info.sdk, sdk);
    return v.ok;
}
fn hostContext(_: *Obj, _: ?*Obj) callconv(.c) R {
    return v.ok;
}
fn create(_: *Obj, class: *const Id, iid: *const Id, out: *?*Obj) callconv(.c) R {
    out.* = null;
    const d = Shelf.byClass(&v.native(class.*)) orelse return v.unsupported;
    const x = heap.create(Instance) catch return v.no;
    x.* = .{
        .core = Core.create(heap, d, 48000) catch {
            heap.destroy(x);
            return v.no;
        },
        .component = .{ .obj = .{ .vt = &component_table }, .owner = x },
        .processor = .{ .obj = .{ .vt = &processor_table }, .owner = x },
        .controller = .{ .obj = .{ .vt = &controller_table }, .owner = x },
        .requirements = .{ .obj = .{ .vt = &requirements_table }, .owner = x },
        .mapping = .{ .obj = .{ .vt = &mapping_table }, .owner = x },
    };
    x.core.host = .{ .context = x, .hold = &hold, .turn = &turn, .leave = &leave, .renewed = &renewed, .changed = &changed, .late = &late };
    const result = query(&x.component.obj, iid, out);
    _ = release(&x.component.obj);
    return result;
}

/// The numbers of the settings that stand for wheels, since the format has no others. Hosts
/// do not show them.
const first_wheel = 0x7ff00000;
const wheels = [_]struct { u8, []const u8 }{ .{ midi.modulation, "Modulation" }, .{ 2, "Breath" }, .{ 4, "Foot" }, .{ 11, "Expression" }, .{ midi.pedal, "Sustain" }, .{ 74, "Brightness" }, .{ midi.pressure, "Pressure" }, .{ midi.bend, "Pitch Bend" } };
/// One of many ways into the same instance.
const Way = struct { obj: Obj, owner: *Instance };
const Found = union(enum) { setting: usize, wheel: usize };
fn inside(pitch: i16) ?u7 {
    return if (pitch < 0 or pitch > 127) null else @intCast(pitch);
}
const Instance = struct {
    component: Way,
    processor: Way,
    controller: Way,
    requirements: Way,
    mapping: Way,
    refs: Atomic(u32) = .init(1),
    core: *Core,
    handler: ?*Obj = null,
    panes: window.Panes = .{},
    /// The channels that the host has agreed on: what goes in, the side, and what comes out.
    channels: [3]u8 = @splat(2),
    /// The host has something at the side.
    side: bool = false,
    active: bool = false,
    /// Project sample at which the next playing buffer should begin.
    next_sample: ?i64 = null,
    /// The host brings what it already knows.
    loading: bool = false,
    wheels: [wheels.len]Atomic(f32) = blk: {
        var all: [wheels.len]Atomic(f32) = @splat(.init(0));
        all[wheels.len - 1] = .init(0.5);
        break :blk all;
    },

    fn of(o: *Obj) *Instance {
        const way: *Way = @fieldParentPtr("obj", o);
        return way.owner;
    }
    fn instrument(x: *const Instance) bool {
        return x.core.device.instrument();
    }
    /// What a number stands for.
    fn find(x: *const Instance, id: u32) ?Found {
        if (id == Core.bypass_id) return if (x.instrument()) null else .{ .setting = x.core.params.len };
        if (id >= first_wheel) return if (x.instrument() and id - first_wheel < wheels.len) .{ .wheel = id - first_wheel } else null;
        return .{ .setting = x.core.indexOf(id) orelse return null };
    }
    /// Audio thread: one setting on its way through the buffer. Between two points it goes
    /// straight from one to the other, in steps as long as a block of the rack.
    fn sweep(x: *Instance, q: *Obj, frames: usize) void {
        const what = x.find(q.call(3, fn (*Obj) callconv(.c) u32)(q)) orelse return;
        const n = q.call(4, fn (*Obj) callconv(.c) i32)(q);
        var from: f64 = switch (what) {
            .setting => |k| x.core.shareOf(k),
            .wheel => |w| x.wheels[w].load(.monotonic),
        };
        const smooth = switch (what) {
            .setting => |k| k < x.core.params.len and x.core.params[k].steps() == 0,
            .wheel => |w| wheels[w][0] != midi.pedal,
        };
        var last: usize = 0;
        for (0..@intCast(@max(0, n))) |i| {
            var offset: i32 = 0;
            var to: f64 = 0;
            if (q.call(5, fn (*Obj, i32, *i32, *f64) callconv(.c) R)(q, @intCast(i), &offset, &to) != v.ok or !std.math.isFinite(to)) continue;
            const at = @min(@as(usize, @intCast(@max(0, offset))), frames);
            if (smooth and to != from) {
                const long: f64 = @floatFromInt(@max(1, at -| last));
                var step = last + sig.block;
                while (step < at) : (step += sig.block) x.put(what, step, from + (to - from) * @as(f64, @floatFromInt(step - last)) / long);
            }
            x.put(what, at, to);
            from = to;
            last = at;
        }
    }
    fn put(x: *Instance, what: Found, frame: usize, share: f64) void {
        switch (what) {
            .setting => |k| x.core.turn(frame, k, share),
            .wheel => |w| {
                const to = std.math.clamp(share, 0, 1);
                x.wheels[w].store(@floatCast(to), .monotonic);
                x.core.move(frame, 0, wheels[w][0], if (wheels[w][0] == midi.bend) to * 2 - 1 else to, null);
            },
        }
    }
    fn hear(x: *Instance, e: *const v.Event) void {
        const frame: usize = @intCast(@max(0, e.offset));
        switch (e.kind) {
            0 => x.press(frame, true, e.data.on.channel, e.data.on.pitch, e.data.on.velocity),
            1 => x.press(frame, false, e.data.off.channel, e.data.off.pitch, 0),
            3 => if (inside(e.data.pressure.pitch)) |p| x.core.move(frame, @intCast(e.data.pressure.channel & 15), midi.pressure, e.data.pressure.value, p),
            else => {},
        }
    }
    fn press(x: *Instance, frame: usize, on: bool, channel: i16, pitch: i16, velocity: f32) void {
        // Some send a key without any force instead of its end.
        x.core.note(frame, on and velocity > 0, @intCast(channel & 15), inside(pitch) orelse return, velocity);
    }
    fn idOf(x: *const Instance, k: usize) u32 {
        return if (k == x.core.params.len) Core.bypass_id else x.core.params[k].id;
    }
};
fn query(o: *Obj, iid: *const Id, out: *?*Obj) callconv(.c) R {
    const x = Instance.of(o);
    out.* = null;
    if (v.matches(iid, v.unknown) or v.matches(iid, v.base) or v.matches(iid, v.component)) {
        out.* = &x.component.obj;
    } else if (v.matches(iid, v.processor)) {
        out.* = &x.processor.obj;
    } else if (v.matches(iid, v.controller)) {
        out.* = &x.controller.obj;
    } else if (v.matches(iid, v.requirements)) {
        out.* = &x.requirements.obj;
    } else if (v.matches(iid, v.mapping) and x.instrument()) {
        out.* = &x.mapping.obj;
    } else return v.unsupported;
    _ = retain(o);
    return v.ok;
}
fn retain(o: *Obj) callconv(.c) u32 {
    return Instance.of(o).refs.fetchAdd(1, .monotonic) + 1;
}
fn release(o: *Obj) callconv(.c) u32 {
    const x = Instance.of(o);
    const left = x.refs.fetchSub(1, .acq_rel) - 1;
    if (left == 0) {
        x.core.host = null;
        x.panes.close();
        if (x.handler) |h| h.release();
        x.core.destroy();
        heap.destroy(x);
    }
    return left;
}
fn initialize(_: *Obj, _: ?*Obj) callconv(.c) R {
    return v.ok;
}
fn terminate(o: *Obj) callconv(.c) R {
    _ = setHandler(o, null);
    return v.ok;
}

// What somebody does in the window. The host wants to hear of it on the main thread.
fn restart(o: *anyopaque, flags: i32) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    if (x.loading) return;
    const h = x.handler orelse return;
    _ = h.call(6, fn (*Obj, i32) callconv(.c) R)(h, flags);
}
fn hold(o: *anyopaque, k: usize) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    const h = x.handler orelse return;
    _ = h.call(3, fn (*Obj, u32) callconv(.c) R)(h, x.idOf(k));
}
fn turn(o: *anyopaque, k: usize, share: f32) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    const h = x.handler orelse return;
    _ = h.call(4, fn (*Obj, u32, f64) callconv(.c) R)(h, x.idOf(k), share);
}
fn leave(o: *anyopaque, k: usize) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    const h = x.handler orelse return;
    _ = h.call(5, fn (*Obj, u32) callconv(.c) R)(h, x.idOf(k));
}
fn renewed(o: *anyopaque) void {
    restart(o, 1 << 2);
}
fn late(o: *anyopaque) void {
    restart(o, 1 << 3);
}
fn changed(o: *anyopaque) void {
    const x: *Instance = @ptrCast(@alignCast(o));
    const h = (x.handler orelse return).query(v.handler2) orelse return;
    defer h.release();
    _ = h.call(3, fn (*Obj, u8) callconv(.c) R)(h, 1);
}

const component_table = v.table(.{ query, retain, release, initialize, terminate, controllerClass, ioMode, busCount, busInfo, routing, activateBus, setActive, setState, getState });
fn controllerClass(_: *Obj, _: *Id) callconv(.c) R {
    // This is the controller, too.
    return v.missing;
}
fn ioMode(_: *Obj, _: i32) callconv(.c) R {
    return v.ok;
}
fn busCount(o: *Obj, media: i32, direction: i32) callconv(.c) i32 {
    const d = Instance.of(o).core.device;
    if (direction != 0 and direction != 1) return 0;
    if (media == 1) return @intFromBool(direction == 0 and d.instrument());
    if (media != 0) return 0;
    if (direction == 1) return 1;
    return if (d.instrument()) 0 else if (d.side() != null) 2 else 1;
}
fn busInfo(o: *Obj, media: i32, direction: i32, i: i32, info: *v.BusInfo) callconv(.c) R {
    if (i < 0 or i >= busCount(o, media, direction)) return v.invalid;
    const aside = i == 1;
    const x = Instance.of(o);
    info.* = .{ .media = media, .direction = direction, .channels = if (media == 1) 16 else x.channels[if (direction == 1) 2 else @intCast(i)], .kind = @intFromBool(aside), .flags = @intFromBool(!aside) };
    wide(&info.name, if (media == 1) "MIDI" else if (direction == 1) "Out" else if (aside) "Side" else "In");
    return v.ok;
}
fn routing(_: *Obj, _: ?*anyopaque, _: ?*anyopaque) callconv(.c) R {
    return v.missing;
}
fn activateBus(o: *Obj, media: i32, direction: i32, i: i32, on: u8) callconv(.c) R {
    if (i < 0 or i >= busCount(o, media, direction)) return v.invalid;
    if (i == 1) {
        const x = Instance.of(o);
        x.side = on != 0;
        if (!x.side) x.core.unplug();
    }
    return v.ok;
}
fn setActive(o: *Obj, on: u8) callconv(.c) R {
    const x = Instance.of(o);
    x.active = on != 0;
    if (x.active) return v.ok;
    x.next_sample = null;
    x.core.heed();
    x.core.silence();
    return v.ok;
}
fn setState(o: *Obj, stream: ?*Obj) callconv(.c) R {
    const x = Instance.of(o);
    const from = stream orelse return v.invalid;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(heap);
    while (text.items.len < 1 << 30) {
        const room = text.addManyAsSlice(heap, 1 << 16) catch return v.no;
        var got: i32 = 0;
        // Some streams say that it was too short, and still give what there was.
        const said = from.call(3, fn (*Obj, [*]u8, i32, ?*i32) callconv(.c) R)(from, room.ptr, @intCast(room.len), &got);
        const n: usize = @intCast(std.math.clamp(got, 0, @as(i32, @intCast(room.len))));
        text.items.len -= room.len - n;
        if (n == 0 or said != v.ok) break;
    }
    x.loading = true;
    defer x.loading = false;
    x.core.load(text.items) catch return v.no;
    return v.ok;
}
fn getState(o: *Obj, stream: ?*Obj) callconv(.c) R {
    const x = Instance.of(o);
    const to = stream orelse return v.invalid;
    if (!x.active) x.core.heed();
    const text = x.core.save(heap) catch return v.no;
    defer heap.free(text);
    var rest: []u8 = text;
    while (rest.len > 0) {
        const n = @min(rest.len, 1 << 20);
        var done: i32 = 0;
        if (to.call(4, fn (*Obj, [*]u8, i32, ?*i32) callconv(.c) R)(to, rest.ptr, @intCast(n), &done) != v.ok) return v.no;
        // A few do not say how much they have taken.
        rest = rest[if (done > 0) @min(n, @as(usize, @intCast(done))) else n..];
    }
    return v.ok;
}

const processor_table = v.table(.{ query, retain, release, setBuses, getBus, canProcess, latency, setup, setProcessing, process, tail });
const mono = 1 << 19;
const stereo = 3;
fn countOf(speakers: u64) ?u8 {
    return switch (speakers) {
        mono => 1,
        stereo => 2,
        else => null,
    };
}
fn setBuses(o: *Obj, ins: ?[*]const u64, n: i32, outs: ?[*]const u64, m: i32) callconv(.c) R {
    const x = Instance.of(o);
    if (x.active) return v.no;
    if (n < 0 or m < 0 or n > busCount(o, 0, 0) or m != 1) return v.no;
    var to = x.channels;
    for (0..@intCast(n)) |i| to[i] = countOf((ins orelse return v.invalid)[i]) orelse return v.no;
    to[2] = countOf((outs orelse return v.invalid)[0]) orelse return v.no;
    // The host has to name all of them.
    if (n < busCount(o, 0, 0)) return v.no;
    x.channels = to;
    return v.ok;
}
fn getBus(o: *Obj, direction: i32, i: i32, out: *u64) callconv(.c) R {
    if (i < 0 or i >= busCount(o, 0, direction)) return v.invalid;
    out.* = if (Instance.of(o).channels[if (direction == 1) 2 else @intCast(i)] == 1) mono else stereo;
    return v.ok;
}
fn canProcess(_: *Obj, precision: i32) callconv(.c) R {
    return if (precision == 0) v.ok else v.no;
}
fn latency(o: *Obj) callconv(.c) u32 {
    return Instance.of(o).core.behind();
}
fn setup(o: *Obj, s: *const v.Setup) callconv(.c) R {
    const x = Instance.of(o);
    if (x.active or s.precision != 0) return v.no;
    if (s.rate != x.core.rate) x.core.prepare(s.rate) catch return v.no;
    return v.ok;
}
fn setProcessing(_: *Obj, _: u8) callconv(.c) R {
    return v.ok;
}
/// Echoes and reverbs go on for some time, and hosts may stop once there is silence.
fn tail(o: *Obj) callconv(.c) u32 {
    const x = Instance.of(o);
    return @intFromFloat(@min(@as(f64, Shelf.tail) * x.core.rate, 0x7ffffff0));
}
fn process(o: *Obj, data: *v.Process) callconv(.c) R {
    const x = Instance.of(o);
    const c = x.core;
    if (data.frames < 0 or data.precision != 0) return v.invalid;
    const frames: usize = @intCast(data.frames);
    if (data.changes) |all| {
        const n = all.call(3, fn (*Obj) callconv(.c) i32)(all);
        for (0..@intCast(@max(0, n))) |i| x.sweep(all.call(4, fn (*Obj, i32) callconv(.c) ?*Obj)(all, @intCast(i)) orelse continue, frames);
    }
    if (data.input_events) |all| if (x.instrument()) {
        const n = all.call(3, fn (*Obj) callconv(.c) i32)(all);
        for (0..@intCast(@max(0, n))) |i| {
            var e: v.Event = undefined;
            if (all.call(4, fn (*Obj, i32, *v.Event) callconv(.c) R)(all, @intCast(i), &e) == v.ok) x.hear(&e);
        }
    };
    var song = Core.Song{};
    if (data.context) |t| {
        song.playing = t.state & v.Context.playing != 0;
        if (t.state & v.Context.has_tempo != 0) song.tempo = t.tempo;
        if (t.state & v.Context.has_beats != 0) {
            song.beat = t.beats;
        } else if (t.rate > 0) {
            // Applying the current tempo to the whole elapsed project makes
            // tempo changes look like seeks. On contiguous audio, let Core
            // advance the repeat grid from its previous position instead.
            const tracking = song.playing and c.hasRepeatMemory();
            if (!tracking or x.next_sample != t.samples) {
                if (tracking and frames != 0 and x.next_sample != null) c.clearRepeatMemory();
                song.beat = @as(f64, @floatFromInt(t.samples)) / t.rate * song.tempo / 60;
            }
        }
        if (frames != 0) x.next_sample = if (song.playing) t.samples +| data.frames else null;
    } else if (frames != 0) x.next_sample = null;
    var in: [4]?[*]const f32 = @splat(null);
    var out: [2]?[*]f32 = @splat(null);
    var outs: usize = 2;
    if (data.output_count > 0) if (data.outputs) |all| if (all[0].channels > 0) {
        const bus = &all[0];
        outs = @min(2, @as(usize, @intCast(bus.channels)));
        for (out[0..outs], bus.buffers[0..outs]) |*to, p| to.* = p;
        // More than it was asked for stays silent.
        if (bus.channels > 2) for (bus.buffers[2..@intCast(bus.channels)]) |p| if (p) |y| @memset(y[0..frames], 0);
        bus.silence = 0;
    };
    var ins: usize = 0;
    if (!x.instrument()) if (data.inputs) |all| for (0..@intCast(std.math.clamp(data.input_count, 0, 2))) |i| {
        const bus = &all[i];
        if (i == 1 and !x.side) break;
        if (bus.channels > 0) {
            in[2 * i] = bus.buffers[0];
            in[2 * i + 1] = if (bus.channels > 1) bus.buffers[1] else bus.buffers[0];
        }
        ins = 2 * (i + 1);
    };
    c.run(frames, song, in[0..ins], out[0..outs]);
    return v.ok;
}
test "CL1 VST3 holds across tempo changes with only sample position and clears on a seek" {
    const T = std.testing;
    for ([_][]const u8{ "cl1_repeat", "cl1_memory" }) |word| {
        const device = Shelf.byWord(word).?;
        var processor: ?*Obj = null;
        try T.expectEqual(v.ok, create(&factory, &v.native(device.class()), &v.id(v.processor), &processor));
        const o = processor.?;
        defer _ = release(o);
        const c = Instance.of(o).core;
        var mode: ?usize = null;
        for (c.params, 0..) |p, i| {
            if (std.mem.eql(u8, p.about.name, "MODE")) mode = i;
            if (std.mem.eql(u8, p.about.name, "BAND")) c.turn(0, i, 0.2);
        }
        var audio_in: [2][120]f32 = @splat(@splat(0.25));
        var audio_out: [2][120]f32 = undefined;
        var inputs = [_]?[*]f32{ &audio_in[0], &audio_in[1] };
        var outputs = [_]?[*]f32{ &audio_out[0], &audio_out[1] };
        var in = [_]v.Audio{.{ .channels = 2, .buffers = &inputs }};
        var out = [_]v.Audio{.{ .channels = 2, .buffers = &outputs }};
        var ctx = v.Context{ .state = v.Context.playing | v.Context.has_tempo, .rate = 48000, .samples = 60 * 48000 };
        var data = v.Process{ .frames = 120, .context = &ctx, .input_count = 1, .inputs = &in, .output_count = 1, .outputs = &out };
        for (0..201) |_| {
            try T.expectEqual(v.ok, process(o, &data));
            ctx.samples += data.frames;
        }
        c.turn(0, mode.?, 2.0 / @as(f32, @floatFromInt(c.params[mode.?].steps())));
        audio_in = @splat(@splat(0));
        for ([_]f64{ 120, 90, 130 }) |tempo| {
            ctx.tempo = tempo;
            for (0..5) |_| {
                try T.expectEqual(v.ok, process(o, &data));
                ctx.samples += data.frames;
            }
            try T.expect(audio_out[0][60] > 0.06);
        }
        ctx.samples = 0;
        try T.expectEqual(v.ok, process(o, &data));
        for (audio_out[0]) |sample| try T.expectEqual(@as(f32, 0), sample);
    }
}

const requirements_table = v.table(.{ query, retain, release, requirements });
fn requirements(_: *Obj) callconv(.c) u32 {
    // The beat, the tempo, and whether it plays.
    return 1 << 2 | 1 << 6 | 1 << 10;
}
const mapping_table = v.table(.{ query, retain, release, assignment });
fn assignment(_: *Obj, bus: i32, _: i16, number: i16, id: *u32) callconv(.c) R {
    if (bus != 0) return v.no;
    for (wheels, 0..) |w, i| if (w[0] == number) {
        id.* = first_wheel + @as(u32, @intCast(i));
        return v.ok;
    };
    return v.no;
}

const controller_table = v.table(.{ query, retain, release, initialize, terminate, componentState, noState, noState, parameterCount, parameterInfo, textOf, valueOf, same, same, getShare, setShare, setHandler, createView });
fn componentState(_: *Obj, _: ?*Obj) callconv(.c) R {
    // It is the same object, so it has that already.
    return v.ok;
}
fn noState(_: *Obj, _: ?*Obj) callconv(.c) R {
    return v.missing;
}
fn parameterCount(o: *Obj) callconv(.c) i32 {
    const x = Instance.of(o);
    return @intCast(x.core.params.len + (if (x.instrument()) wheels.len else 1));
}
fn parameterInfo(o: *Obj, i: i32, info: *v.Parameter) callconv(.c) R {
    const x = Instance.of(o);
    if (i < 0 or i >= parameterCount(o)) return v.invalid;
    const k: usize = @intCast(i);
    if (k < x.core.params.len) {
        const p = &x.core.params[k];
        info.* = .{ .id = p.id, .steps = @intCast(p.steps()), .initial = p.begins };
        if (p.about.labels != null) info.flags |= 1 << 3;
        wide(&info.title, p.name.text());
        wide(&info.short, p.about.name);
    } else if (x.instrument()) {
        const w = k - x.core.params.len;
        // Hidden.
        info.* = .{ .id = first_wheel + @as(u32, @intCast(w)), .steps = 0, .initial = if (wheels[w][0] == midi.bend) 0.5 else 0, .flags = 1 | 1 << 4 };
        wide(&info.title, wheels[w][1]);
    } else {
        info.* = .{ .id = Core.bypass_id, .steps = 1, .initial = 0, .flags = 1 | 1 << 16 };
        wide(&info.title, "Bypass");
    }
    return v.ok;
}
fn textOf(o: *Obj, id: u32, share: f64, out: *v.Wide) callconv(.c) R {
    const x = Instance.of(o);
    if (!std.math.isFinite(share)) return v.invalid;
    var buf: [16]u8 = undefined;
    switch (x.find(id) orelse return v.invalid) {
        .setting => |k| wide(out, x.core.say(k, @floatCast(share), &buf)),
        .wheel => wide(out, std.fmt.bufPrint(&buf, "{d:.2}", .{std.math.clamp(share, 0, 1)}) catch ""),
    }
    return v.ok;
}
fn valueOf(o: *Obj, id: u32, text: ?[*:0]const u16, out: *f64) callconv(.c) R {
    const x = Instance.of(o);
    var buf: [128]u8 = undefined;
    var n: usize = 0;
    const from = text orelse return v.invalid;
    while (from[n] != 0) : (n += 1) {
        if (n == buf.len or from[n] > 0x7f) return v.no;
        buf[n] = @intCast(from[n]);
    }
    out.* = switch (x.find(id) orelse return v.invalid) {
        .setting => |k| x.core.understand(k, buf[0..n]) orelse return v.no,
        .wheel => std.math.clamp(std.fmt.parseFloat(f64, buf[0..n]) catch return v.no, 0, 1),
    };
    return v.ok;
}
/// All settings are shares here and there.
fn same(_: *Obj, _: u32, x: f64) callconv(.c) f64 {
    return x;
}
fn getShare(o: *Obj, id: u32) callconv(.c) f64 {
    const x = Instance.of(o);
    return switch (x.find(id) orelse return 0) {
        .setting => |k| x.core.shareOf(k),
        .wheel => |w| x.wheels[w].load(.monotonic),
    };
}
fn setShare(o: *Obj, id: u32, share: f64) callconv(.c) R {
    const x = Instance.of(o);
    if (!std.math.isFinite(share)) return v.invalid;
    const to: f32 = @floatCast(std.math.clamp(share, 0, 1));
    switch (x.find(id) orelse return v.invalid) {
        .setting => |k| if (x.active) x.core.ask(k, to) else x.core.set(k, to),
        // Only the audio thread plays them.
        .wheel => |w| x.wheels[w].store(to, .monotonic),
    }
    return v.ok;
}
fn setHandler(o: *Obj, handler: ?*Obj) callconv(.c) R {
    const x = Instance.of(o);
    if (handler) |h| h.retain();
    if (x.handler) |old| old.release();
    x.handler = handler;
    return v.ok;
}

const View = struct {
    obj: Obj = .{ .vt = &view_table },
    refs: Atomic(u32) = .init(1),
    owner: *Instance,
    pane: ?*window.Pane = null,
    frame: ?*Obj = null,
    /// What the host has wanted before there was a window.
    size: Face.Extent,

    fn of(o: *Obj) *View {
        return @fieldParentPtr("obj", o);
    }
};
const view_table = v.table(.{ viewQuery, viewRetain, viewRelease, supports, attached, removed, wheel, key, key, getSize, onSize, focus, setFrame, canResize, constrain });
fn createView(o: *Obj, name: ?v.String) callconv(.c) ?*Obj {
    if (!window.available or !std.mem.eql(u8, std.mem.span(name orelse return null), "editor")) return null;
    const x = heap.create(View) catch return null;
    x.* = .{ .owner = Instance.of(o), .size = window.sizeOf(Instance.of(o).core.device) };
    _ = retain(o);
    return &x.obj;
}
fn viewQuery(o: *Obj, iid: *const Id, out: *?*Obj) callconv(.c) R {
    out.* = null;
    if (!v.matches(iid, v.unknown) and !v.matches(iid, v.view)) return v.unsupported;
    out.* = o;
    _ = viewRetain(o);
    return v.ok;
}
fn viewRetain(o: *Obj) callconv(.c) u32 {
    return View.of(o).refs.fetchAdd(1, .monotonic) + 1;
}
fn viewRelease(o: *Obj) callconv(.c) u32 {
    const x = View.of(o);
    const left = x.refs.fetchSub(1, .acq_rel) - 1;
    if (left == 0) {
        _ = removed(o);
        if (x.frame) |f| f.release();
        _ = release(&x.owner.component.obj);
        heap.destroy(x);
    }
    return left;
}
fn supports(_: *Obj, kind: ?v.String) callconv(.c) R {
    return if (window.available and std.mem.eql(u8, std.mem.span(kind orelse return v.invalid), window.vst3)) v.ok else v.no;
}
fn attached(o: *Obj, parent: ?*anyopaque, kind: ?v.String) callconv(.c) R {
    const x = View.of(o);
    const to = parent orelse return v.invalid;
    if (supports(o, kind) != v.ok or x.pane != null) return v.no;
    const pane = x.owner.panes.open(x.owner.core) catch return v.no;
    x.pane = pane;
    pane.resize(x.size.w, x.size.h);
    pane.enter(to);
    return v.ok;
}
fn removed(o: *Obj) callconv(.c) R {
    const x = View.of(o);
    if (x.pane) |p| p.close();
    x.pane = null;
    return v.ok;
}
fn wheel(_: *Obj, _: f32) callconv(.c) R {
    return v.no;
}
/// Keys belong to the host.
fn key(_: *Obj, _: u16, _: i16, _: i16) callconv(.c) R {
    return v.no;
}
fn getSize(o: *Obj, out: *v.Rect) callconv(.c) R {
    const x = View.of(o);
    out.* = .{ .right = @intFromFloat(x.size.w), .bottom = @intFromFloat(x.size.h) };
    return v.ok;
}
fn onSize(o: *Obj, to: *const v.Rect) callconv(.c) R {
    const x = View.of(o);
    const w = to.right -| to.left;
    const h = to.bottom -| to.top;
    if (w <= 0 or h <= 0) return v.invalid;
    x.size = .{ .w = @floatFromInt(w), .h = @floatFromInt(h) };
    if (x.pane) |p| p.resize(x.size.w, x.size.h);
    return v.ok;
}
fn focus(_: *Obj, _: u8) callconv(.c) R {
    return v.ok;
}
fn setFrame(o: *Obj, to: ?*Obj) callconv(.c) R {
    const x = View.of(o);
    if (to) |f| f.retain();
    if (x.frame) |old| old.release();
    x.frame = to;
    return v.ok;
}
fn canResize(_: *Obj) callconv(.c) R {
    return v.ok;
}
fn constrain(o: *Obj, r: *v.Rect) callconv(.c) R {
    const w = r.right -| r.left;
    if (w <= 0) return v.invalid;
    const to = Face.shaped(Face.sizeOf(View.of(o).owner.core.device), @floatFromInt(w));
    r.right = r.left +| @as(i32, @intFromFloat(to.w));
    r.bottom = r.top +| @as(i32, @intFromFloat(to.h));
    return v.ok;
}
