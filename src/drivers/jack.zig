//! JACK, with which programs on Linux play into each other. PipeWire, which most systems
//! have by now, answers to the same names.
const std = @import("std");
const drivers = @import("root.zig");
const Jack = @This();

const Client = opaque {};
const Port = opaque {};
const Range = extern struct { min: u32, max: u32 };
const audio_type = "32 bit float mono audio";
const no_start = 1;
const is_input = 1;
const is_output = 2;
const is_physical = 4;

pub const Api = struct {
    client_open: *const fn ([*:0]const u8, c_int, ?*c_int, ...) callconv(.c) ?*Client,
    client_close: *const fn (*Client) callconv(.c) c_int,
    activate: *const fn (*Client) callconv(.c) c_int,
    set_process_callback: *const fn (*Client, *const fn (u32, ?*anyopaque) callconv(.c) c_int, ?*anyopaque) callconv(.c) c_int,
    set_xrun_callback: *const fn (*Client, *const fn (?*anyopaque) callconv(.c) c_int, ?*anyopaque) callconv(.c) c_int,
    on_shutdown: *const fn (*Client, *const fn (?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) void,
    get_sample_rate: *const fn (*Client) callconv(.c) u32,
    get_buffer_size: *const fn (*Client) callconv(.c) u32,
    port_register: *const fn (*Client, [*:0]const u8, [*:0]const u8, c_ulong, c_ulong) callconv(.c) ?*Port,
    port_get_buffer: *const fn (*Port, u32) callconv(.c) ?*anyopaque,
    port_name: *const fn (*const Port) callconv(.c) ?[*:0]const u8,
    port_get_latency_range: ?*const fn (*Port, c_int, *Range) callconv(.c) void,
    get_ports: *const fn (*Client, ?[*:0]const u8, ?[*:0]const u8, c_ulong) callconv(.c) ?[*:null]const ?[*:0]const u8,
    connect: *const fn (*Client, [*:0]const u8, [*:0]const u8) callconv(.c) c_int,
    free: *const fn (?*const anyopaque) callconv(.c) void,
    /// What it cannot do it tells everybody, on the screen, unless somebody else listens.
    set_error_function: ?*const fn (?*const fn ([*:0]const u8) callconv(.c) void) callconv(.c) void,

    var loaded: ?Api = null;
    /// Main thread.
    pub fn load() error{NoDriver}!*const Api {
        if (loaded == null) {
            loaded = try drivers.Library(Api, "jack_").find(&.{"libjack.so.0"});
            if (loaded.?.set_error_function) |f| f(&quiet);
        }
        return &loaded.?;
    }
    fn quiet(_: [*:0]const u8) callconv(.c) void {}
};

api: *const Api,
alloc: std.mem.Allocator,
client: *Client,
got: drivers.Got,
state: drivers.State = .{},
source: ?drivers.Source = null,
ports: []*Port,
floats: []f32,
inputs: []*Port,
input: []f32,
manual: bool,
late: u32 = 0,

fn connected(api: *const Api) drivers.Error!*Client {
    var status: c_int = 0;
    return api.client_open("Symbiosis", no_start, &status) orelse error.NoDevice;
}
/// How many outputs of the computer there are.
fn physical(api: *const Api, c: *Client, flags: c_ulong) u32 {
    const names = api.get_ports(c, null, audio_type, is_physical | flags) orelse return 0;
    defer api.free(@ptrCast(names));
    return @intCast(@min(drivers.most_channels, std.mem.len(names)));
}
pub fn open(alloc: std.mem.Allocator, api: *const Api, wish: drivers.Wish) drivers.Error!*Jack {
    const width = if (wish.capture != null) wish.input_channels else 0;
    const manual = if (wish.capture) |id| blk: {
        if (width == 0 or width > drivers.most_channels) return error.FormatNotSupported;
        if (std.mem.eql(u8, id, "manual")) break :blk true;
        if (!std.mem.eql(u8, id, "default")) return error.NoDevice;
        break :blk false;
    } else false;
    const c = try connected(api);
    errdefer _ = api.client_close(c);
    // It can also run into another program and have no output of the computer at all.
    const channels = std.math.clamp(@min(wish.channels, @max(2, physical(api, c, is_input))), 1, drivers.most_channels);
    const frames = api.get_buffer_size(c);
    const rate = api.get_sample_rate(c);
    if (rate < 8000 or rate > 768000 or frames == 0) return error.FormatNotSupported;
    const x = try alloc.create(Jack);
    errdefer alloc.destroy(x);
    const ports = try alloc.alloc(*Port, channels);
    errdefer alloc.free(ports);
    const inputs = try alloc.alloc(*Port, width);
    errdefer alloc.free(inputs);
    const input = try alloc.alloc(f32, width * drivers.most_frames);
    errdefer alloc.free(input);
    @memset(input, 0);
    for (ports, 1..) |*p, i| {
        var buf: [16]u8 = undefined;
        p.* = api.port_register(c, std.fmt.bufPrintSentinel(&buf, "out_{d}", .{i}, 0) catch unreachable, audio_type, is_output, 0) orelse return error.DeviceFailed;
    }
    for (inputs, 1..) |*p, i| {
        var buf: [16]u8 = undefined;
        p.* = api.port_register(c, std.fmt.bufPrintSentinel(&buf, "in_{d}", .{i}, 0) catch unreachable, audio_type, is_input, 0) orelse return error.DeviceFailed;
    }
    x.* = .{
        .api = api,
        .alloc = alloc,
        .client = c,
        .ports = ports,
        .inputs = inputs,
        .input = input,
        .manual = manual,
        .floats = try alloc.alloc(f32, channels * drivers.most_frames),
        .got = .{ .rate = rate, .channels = channels, .input_channels = width, .frames = frames, .held = frames },
    };
    return x;
}
pub fn start(x: *Jack, source: drivers.Source) drivers.Error!void {
    if (x.inputs.len > 0 and source.duplex == null) return error.FormatNotSupported;
    x.source = source;
    x.api.on_shutdown(x.client, &gone, x);
    if (x.api.set_process_callback(x.client, &process, x) != 0) return error.DeviceFailed;
    _ = x.api.set_xrun_callback(x.client, &missed, x);
    if (x.api.activate(x.client) != 0) return error.DeviceFailed;
    x.state.first.store(true, .release);
    // Only now can they be connected.
    if (x.api.get_ports(x.client, null, audio_type, is_physical | is_input)) |names| {
        defer x.api.free(@ptrCast(names));
        for (x.ports, 0..) |p, i| {
            const target = names[i] orelse break;
            _ = x.api.connect(x.client, x.api.port_name(p) orelse continue, target);
        }
    }
    // Hardware capture sources are outputs in the JACK graph. Keep inputs
    // patchable even on a headless server with no physical playback ports.
    if (x.inputs.len > 0 and !x.manual) {
        if (x.api.get_ports(x.client, null, audio_type, is_physical | is_output)) |names| {
            defer x.api.free(@ptrCast(names));
            for (x.inputs, 0..) |p, i| {
                const source_name = names[i] orelse break;
                _ = x.api.connect(x.client, source_name, x.api.port_name(p) orelse continue);
            }
        }
    }
    if (x.api.port_get_latency_range) |f| {
        var r = Range{ .min = 0, .max = 0 };
        f(x.ports[0], 1, &r);
        @atomicStore(u32, &x.late, @min(r.max, 1 << 24), .monotonic);
    }
}
pub fn stop(x: *Jack) void {
    // Returns when nothing is asked for any more.
    _ = x.api.client_close(x.client);
    x.alloc.free(x.ports);
    x.alloc.free(x.floats);
    x.alloc.free(x.inputs);
    x.alloc.free(x.input);
    x.alloc.destroy(x);
}
fn process(frames: u32, context: ?*anyopaque) callconv(.c) c_int {
    const x: *Jack = @ptrCast(@alignCast(context.?));
    _ = x.state.calls.fetchAdd(1, .monotonic);
    const wide = x.ports.len;
    var at: u32 = 0;
    while (at < frames) {
        const n = @min(drivers.most_frames, frames - at);
        const part = x.floats[0 .. n * wide];
        const input = x.input[0 .. n * x.inputs.len];
        var missing = false;
        for (x.inputs, 0..) |p, k| {
            if (x.api.port_get_buffer(p, frames)) |ptr| {
                const from: [*]const f32 = @ptrCast(@alignCast(ptr));
                for (from[at..][0..n], 0..) |v, i| input[i * x.inputs.len + k] = if (std.math.isFinite(v)) v else 0;
            } else {
                for (0..n) |i| input[i * x.inputs.len + k] = 0;
                missing = true;
            }
        }
        if (missing) _ = x.state.input_gaps.fetchAdd(1, .monotonic);
        x.source.?.exchange(part, @intCast(wide), @atomicLoad(u32, &x.late, .monotonic) + at, input, x.got.input_channels);
        for (x.ports, 0..) |p, k| {
            const to: [*]f32 = @ptrCast(@alignCast(x.api.port_get_buffer(p, frames) orelse continue));
            for (to[at..][0..n], 0..) |*y, i| y.* = part[i * wide + k];
        }
        at += n;
    }
    return 0;
}
fn missed(context: ?*anyopaque) callconv(.c) c_int {
    const x: *Jack = @ptrCast(@alignCast(context.?));
    _ = x.state.drops.fetchAdd(1, .monotonic);
    return 0;
}
fn gone(context: ?*anyopaque) callconv(.c) void {
    const x: *Jack = @ptrCast(@alignCast(context.?));
    x.state.lost.store(true, .release);
}

/// JACK has one device at a time, which whoever started it has chosen.
pub fn list(api: *const Api, to: []drivers.Device) usize {
    if (to.len == 0) return 0;
    const c = connected(api) catch return 0;
    defer _ = api.client_close(c);
    to[0] = .{ .system = .jack, .id = .from("jack"), .name = .from("JACK or PipeWire"), .channels = physical(api, c, is_input), .rate = api.get_sample_rate(c), .usual = true };
    return 1;
}
pub fn listInputs(api: *const Api, to: []drivers.Device) usize {
    if (to.len == 0) return 0;
    const c = connected(api) catch return 0;
    defer _ = api.client_close(c);
    const rate = api.get_sample_rate(c);
    to[0] = .{ .system = .jack, .id = .from("default"), .name = .from("JACK or PipeWire capture"), .channels = physical(api, c, is_output), .rate = rate, .usual = true };
    if (to.len == 1) return 1;
    to[1] = .{ .system = .jack, .id = .from("manual"), .name = .from("JACK or PipeWire unconnected inputs"), .rate = rate };
    return 2;
}
