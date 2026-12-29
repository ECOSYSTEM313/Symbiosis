//! ALSA, which every Linux with sound has. The library is looked for while the program runs,
//! so it also starts where there is none.
const std = @import("std");
const builtin = @import("builtin");
const drivers = @import("root.zig");
const pcm = drivers.pcm;
const Alsa = @This();

const Pcm = opaque {};
const Ctl = opaque {};
const Hw = opaque {};
const Sw = opaque {};
const Info = opaque {};
const Card = opaque {};
const playback = 0;
const capture = 1;
const interleaved = 3;
/// What Linux calls some errors, below zero as ALSA says them.
const again = -11;
const interrupted = -4;
const busy = -16;
const forbidden = [_]c_int{ -13, -1 };
const ran_dry = -32;
const suspended = -86;

/// The functions of the library, by its own names without the prefix.
pub const Api = struct {
    pcm_open: *const fn (*?*Pcm, [*:0]const u8, c_int, c_int) callconv(.c) c_int,
    pcm_close: *const fn (*Pcm) callconv(.c) c_int,
    pcm_drop: *const fn (*Pcm) callconv(.c) c_int,
    pcm_start: *const fn (*Pcm) callconv(.c) c_int,
    pcm_avail: *const fn (*Pcm) callconv(.c) c_long,
    pcm_wait: *const fn (*Pcm, c_int) callconv(.c) c_int,
    pcm_delay: *const fn (*Pcm, *c_long) callconv(.c) c_int,
    pcm_writei: *const fn (*Pcm, *const anyopaque, c_ulong) callconv(.c) c_long,
    pcm_readi: *const fn (*Pcm, *anyopaque, c_ulong) callconv(.c) c_long,
    pcm_prepare: *const fn (*Pcm) callconv(.c) c_int,
    pcm_resume: *const fn (*Pcm) callconv(.c) c_int,
    pcm_recover: *const fn (*Pcm, c_int, c_int) callconv(.c) c_int,
    pcm_hw_params_malloc: *const fn (*?*Hw) callconv(.c) c_int,
    pcm_hw_params_free: *const fn (*Hw) callconv(.c) void,
    pcm_hw_params_any: *const fn (*Pcm, *Hw) callconv(.c) c_int,
    pcm_hw_params_set_access: *const fn (*Pcm, *Hw, c_int) callconv(.c) c_int,
    pcm_hw_params_test_format: *const fn (*Pcm, *Hw, c_int) callconv(.c) c_int,
    pcm_hw_params_set_format: *const fn (*Pcm, *Hw, c_int) callconv(.c) c_int,
    pcm_hw_params_set_channels_near: *const fn (*Pcm, *Hw, *c_uint) callconv(.c) c_int,
    pcm_hw_params_set_rate_near: *const fn (*Pcm, *Hw, *c_uint, ?*c_int) callconv(.c) c_int,
    pcm_hw_params_set_period_size_near: *const fn (*Pcm, *Hw, *c_ulong, ?*c_int) callconv(.c) c_int,
    pcm_hw_params_set_buffer_size_near: *const fn (*Pcm, *Hw, *c_ulong) callconv(.c) c_int,
    pcm_hw_params_get_period_size: *const fn (*const Hw, *c_ulong, ?*c_int) callconv(.c) c_int,
    pcm_hw_params_get_buffer_size: *const fn (*const Hw, *c_ulong) callconv(.c) c_int,
    pcm_hw_params: *const fn (*Pcm, *Hw) callconv(.c) c_int,
    pcm_sw_params_malloc: *const fn (*?*Sw) callconv(.c) c_int,
    pcm_sw_params_free: *const fn (*Sw) callconv(.c) void,
    pcm_sw_params_current: *const fn (*Pcm, *Sw) callconv(.c) c_int,
    pcm_sw_params_set_start_threshold: *const fn (*Pcm, *Sw, c_ulong) callconv(.c) c_int,
    pcm_sw_params_set_avail_min: *const fn (*Pcm, *Sw, c_ulong) callconv(.c) c_int,
    pcm_sw_params: *const fn (*Pcm, *Sw) callconv(.c) c_int,
    pcm_info_malloc: *const fn (*?*Info) callconv(.c) c_int,
    pcm_info_free: *const fn (*Info) callconv(.c) void,
    pcm_info_set_device: *const fn (*Info, c_uint) callconv(.c) void,
    pcm_info_set_subdevice: *const fn (*Info, c_uint) callconv(.c) void,
    pcm_info_set_stream: *const fn (*Info, c_int) callconv(.c) void,
    pcm_info_get_name: *const fn (*const Info) callconv(.c) ?[*:0]const u8,
    card_next: *const fn (*c_int) callconv(.c) c_int,
    ctl_open: *const fn (*?*Ctl, [*:0]const u8, c_int) callconv(.c) c_int,
    ctl_close: *const fn (*Ctl) callconv(.c) c_int,
    ctl_pcm_next_device: *const fn (*Ctl, *c_int) callconv(.c) c_int,
    ctl_pcm_info: *const fn (*Ctl, *Info) callconv(.c) c_int,
    ctl_card_info_malloc: *const fn (*?*Card) callconv(.c) c_int,
    ctl_card_info_free: *const fn (*Card) callconv(.c) void,
    ctl_card_info: *const fn (*Ctl, *Card) callconv(.c) c_int,
    ctl_card_info_get_id: *const fn (*const Card) callconv(.c) ?[*:0]const u8,
    ctl_card_info_get_name: *const fn (*const Card) callconv(.c) ?[*:0]const u8,

    var loaded: ?Api = null;
    /// Main thread.
    pub fn load() error{NoDriver}!*const Api {
        if (loaded == null) loaded = try drivers.Library(Api, "snd_").find(&.{ "libasound.so.2", "libasound.so" });
        return &loaded.?;
    }
};

api: *const Api,
alloc: std.mem.Allocator,
handle: *Pcm,
got: drivers.Got,
state: drivers.State = .{},
source: ?drivers.Source = null,
floats: []f32,
bytes: []u8,
input: ?Input = null,
thread: ?std.Thread = null,

const Input = struct {
    handle: *Pcm,
    kind: pcm.Kind,
    prefill: u32,
    floats: []f32,
    bytes: []u8,
};

const formats = [_]struct { kind: pcm.Kind, code: c_int }{
    .{ .kind = .f32, .code = 14 },
    .{ .kind = .s32, .code = 10 },
    .{ .kind = .s24_low, .code = 6 },
    .{ .kind = .s24_packed, .code = 32 },
    .{ .kind = .s16, .code = 2 },
};

fn connect(api: *const Api, device: []const u8, direction: c_int) drivers.Error!*Pcm {
    var name: [201]u8 = undefined;
    if (std.mem.findScalar(u8, device, 0) != null) return error.NoDevice;
    const id = std.fmt.bufPrintSentinel(&name, "{s}", .{if (device.len == 0) "default" else device}, 0) catch return error.NoDevice;
    var handle: ?*Pcm = null;
    // Without waiting for somebody else to let go of it.
    const status = api.pcm_open(&handle, id, direction, 1);
    if (status < 0) return if (status == busy or status == again) error.DeviceBusy else for (forbidden) |e| {
        if (status == e) break error.NotAllowed;
    } else error.NoDevice;
    return handle orelse error.NoDevice;
}
pub fn open(alloc: std.mem.Allocator, api: *const Api, wish: drivers.Wish) drivers.Error!*Alsa {
    const h = try connect(api, wish.id, playback);
    errdefer _ = api.pcm_close(h);
    const got = try agree(api, h, wish, playback);
    const x = try alloc.create(Alsa);
    errdefer alloc.destroy(x);
    const n = got.frames * got.channels;
    const floats = try alloc.alloc(f32, n);
    errdefer alloc.free(floats);
    const bytes = try alloc.alloc(u8, n * got.kind.size());
    errdefer alloc.free(bytes);
    x.* = .{ .api = api, .alloc = alloc, .handle = h, .got = got, .floats = floats, .bytes = bytes };
    if (wish.capture) |id| {
        if (id.len == 0 or wish.input_channels == 0 or wish.input_channels > drivers.most_channels) return error.FormatNotSupported;
        const mic = try connect(api, id, capture);
        errdefer _ = api.pcm_close(mic);
        const input = try agree(api, mic, .{ .channels = wish.input_channels, .rate = got.rate, .frames = got.frames }, capture);
        // One read per output period. A different sample rate needs an
        // external resampler (ALSA plug or a sound server).
        if (input.rate != got.rate or input.held < got.frames) return error.FormatNotSupported;
        const count = got.frames * input.channels;
        const samples = try alloc.alloc(f32, count);
        errdefer alloc.free(samples);
        const raw = try alloc.alloc(u8, count * input.kind.size());
        @memset(samples, 0);
        @memset(raw, 0);
        x.input = .{
            .handle = mic,
            .kind = input.kind,
            .prefill = std.math.clamp(input.held / 2, got.frames, 2 * got.frames),
            .floats = samples,
            .bytes = raw,
        };
        x.got.input_channels = input.channels;
    }
    return x;
}
fn well(status: anytype) drivers.Error!void {
    if (status < 0) return error.FormatNotSupported;
}
/// Finds what is nearest to the wish.
fn agree(api: *const Api, h: *Pcm, wish: drivers.Wish, direction: c_int) drivers.Error!drivers.Got {
    var hw_: ?*Hw = null;
    if (api.pcm_hw_params_malloc(&hw_) < 0) return error.OutOfMemory;
    const hw = hw_.?;
    defer api.pcm_hw_params_free(hw);
    try well(api.pcm_hw_params_any(h, hw));
    try well(api.pcm_hw_params_set_access(h, hw, interleaved));
    const format = for (formats) |f| {
        if (api.pcm_hw_params_test_format(h, hw, f.code) >= 0) break f;
    } else return error.FormatNotSupported;
    try well(api.pcm_hw_params_set_format(h, hw, format.code));
    var channels: c_uint = std.math.clamp(wish.channels, 1, drivers.most_channels);
    try well(api.pcm_hw_params_set_channels_near(h, hw, &channels));
    var rate: c_uint = wish.rate;
    try well(api.pcm_hw_params_set_rate_near(h, hw, &rate, null));
    var frames: c_ulong = std.math.clamp(wish.frames, 16, drivers.most_frames);
    try well(api.pcm_hw_params_set_period_size_near(h, hw, &frames, null));
    if (frames == 0 or frames > 1 << 20) return error.FormatNotSupported;
    // Capture needs room for a period arriving while the playback callback
    // is running. More capture headroom doesn't change playback latency.
    var held: c_ulong = if (direction == capture)
        5 * @max(frames, wish.frames)
    else
        frames * @as(c_ulong, if (frames <= 256 or wish.capture != null) 3 else 2);
    try well(api.pcm_hw_params_set_buffer_size_near(h, hw, &held));
    try well(api.pcm_hw_params(h, hw));
    try well(api.pcm_hw_params_get_period_size(hw, &frames, null));
    try well(api.pcm_hw_params_get_buffer_size(hw, &held));
    if (channels == 0 or channels > drivers.most_channels or rate < 8000 or rate > 768000 or frames == 0 or held < frames or held > 1 << 20) return error.FormatNotSupported;
    // Some want more at once than there is room for, and get it in parts.
    frames = @min(frames, drivers.most_frames);

    var sw_: ?*Sw = null;
    if (api.pcm_sw_params_malloc(&sw_) < 0) return error.OutOfMemory;
    const sw = sw_.?;
    defer api.pcm_sw_params_free(sw);
    try well(api.pcm_sw_params_current(h, sw));
    // Capture may restart on a read. Playback waits for a full buffer.
    try well(api.pcm_sw_params_set_start_threshold(h, sw, if (direction == capture) 1 else held / frames * frames));
    try well(api.pcm_sw_params_set_avail_min(h, sw, frames));
    try well(api.pcm_sw_params(h, sw));
    return .{ .rate = rate, .channels = channels, .frames = @intCast(frames), .held = @intCast(held), .kind = format.kind };
}
pub fn start(x: *Alsa, source: drivers.Source) drivers.Error!void {
    std.debug.assert(x.thread == null);
    if (x.input != null and source.duplex == null) return error.FormatNotSupported;
    x.source = source;
    x.thread = std.Thread.spawn(.{}, run, .{x}) catch return error.DeviceFailed;
}
pub fn stop(x: *Alsa) void {
    x.state.over.store(true, .release);
    if (x.thread) |t| t.join();
    if (x.input) |mic| {
        _ = x.api.pcm_drop(mic.handle);
        _ = x.api.pcm_close(mic.handle);
        x.alloc.free(mic.floats);
        x.alloc.free(mic.bytes);
    }
    _ = x.api.pcm_drop(x.handle);
    _ = x.api.pcm_close(x.handle);
    x.alloc.free(x.floats);
    x.alloc.free(x.bytes);
    x.alloc.destroy(x);
}
fn run(x: *Alsa) void {
    x.state.first.store(drivers.hurry(), .release);
    // Prime the device with silence, without advancing the transport or
    // recording fictional input while playback fills its hardware buffer.
    // A capture device with a stopped clock must never stall playback.
    var prime: u32 = 0;
    if (x.input) |mic| {
        if (x.api.pcm_start(mic.handle) < 0) {
            x.state.lost.store(true, .release);
            return;
        }
        @memset(x.bytes, 0);
        prime = x.got.held / x.got.frames + 3;
    }
    while (!x.state.over.load(.acquire)) {
        const ready = x.api.pcm_wait(x.handle, 200);
        // Nothing yet. A device can stand still while the computer wakes up.
        if (ready == 0) continue;
        if (ready < 0) {
            if (!x.mend(ready)) return;
            continue;
        }
        if (prime > 0) {
            const mic = &x.input.?;
            const available = x.api.pcm_avail(mic.handle);
            if ((available >= 0 and available < mic.prefill) or available == again or available == interrupted) {
                prime -= 1;
                if (!x.send()) return;
                continue;
            }
            // Pass errors to the normal read and recovery path.
            prime = 0;
        }
        var late: c_long = 0;
        if (x.api.pcm_delay(x.handle, &late) < 0) late = 0;
        const input = if (x.input) |*mic| blk: {
            if (!x.receive(mic)) {
                x.state.lost.store(true, .release);
                return;
            }
            break :blk mic.floats;
        } else &.{};
        x.source.?.exchange(x.floats, x.got.channels, @intCast(std.math.clamp(late, 0, 1 << 24)), input, x.got.input_channels);
        _ = x.state.calls.fetchAdd(1, .monotonic);
        pcm.write(x.got.kind, x.floats, x.bytes);
        if (!x.send()) return;
    }
}
/// The playback device sets the pace. Never wait on the input device or
/// repeat samples from the previous period when a read comes up short.
fn receive(x: *Alsa, mic: *Input) bool {
    const channels = x.got.input_channels;
    const size = channels * mic.kind.size();
    var at: u32 = 0;
    while (at < x.got.frames) {
        const remaining = x.got.frames - at;
        const n = x.api.pcm_readi(mic.handle, mic.bytes[at * size ..].ptr, remaining);
        if (n > 0) {
            if (n > remaining) return false;
            at += @intCast(n);
            continue;
        }
        if (n == ran_dry) {
            _ = x.state.input_drops.fetchAdd(1, .monotonic);
            if (x.api.pcm_prepare(mic.handle) < 0 or x.api.pcm_start(mic.handle) < 0) return false;
        } else if (n == suspended) {
            // snd_pcm_recover can sleep during suspension. Try once per period.
            const resumed = x.api.pcm_resume(mic.handle);
            if (resumed < 0 and resumed != again and x.api.pcm_prepare(mic.handle) < 0) return false;
        } else if (n != again and n != interrupted and n != 0) return false;
        _ = x.state.input_gaps.fetchAdd(1, .monotonic);
        @memset(mic.floats[at * channels ..], 0);
        break;
    }
    pcm.read(mic.kind, mic.bytes[0 .. at * size], mic.floats[0 .. at * channels]);
    return true;
}
/// All of the bytes, and the same ones again if the device was not there for them.
fn send(x: *Alsa) bool {
    const size = x.got.channels * x.got.kind.size();
    var at: u32 = 0;
    while (at < x.got.frames and !x.state.over.load(.acquire)) {
        const n = x.api.pcm_writei(x.handle, x.bytes[at * size ..].ptr, x.got.frames - at);
        if (n == again or n == 0) {
            const ready = x.api.pcm_wait(x.handle, 200);
            if (ready < 0 and !x.mend(ready)) return false;
        } else if (n < 0) {
            if (!x.mend(@intCast(n))) return false;
        } else at += @intCast(n);
    }
    return true;
}
/// False if it is gone for good.
fn mend(x: *Alsa, status: c_int) bool {
    if (status == ran_dry) _ = x.state.drops.fetchAdd(1, .monotonic);
    if (status == ran_dry or status == suspended or status == interrupted) if (x.api.pcm_recover(x.handle, status, 1) >= 0) return true;
    x.state.lost.store(true, .release);
    return false;
}

/// What the user has chosen comes first, then every output by its card.
pub fn list(api: *const Api, to: []drivers.Device) usize {
    return devices(api, to, playback);
}
pub fn listInputs(api: *const Api, to: []drivers.Device) usize {
    return devices(api, to, capture);
}
fn devices(api: *const Api, to: []drivers.Device, direction: c_int) usize {
    if (to.len == 0) return 0;
    var n: usize = 0;
    var card: c_int = -1;
    var info_: ?*Info = null;
    var about_: ?*Card = null;
    if (api.pcm_info_malloc(&info_) < 0) return 0;
    defer api.pcm_info_free(info_.?);
    if (api.ctl_card_info_malloc(&about_) < 0) return 0;
    defer api.ctl_card_info_free(about_.?);
    while (api.card_next(&card) >= 0 and card >= 0) {
        var buf: [64]u8 = undefined;
        var ctl_: ?*Ctl = null;
        if (api.ctl_open(&ctl_, std.fmt.bufPrintSentinel(&buf, "hw:{d}", .{card}, 0) catch unreachable, 0) < 0) continue;
        const ctl = ctl_.?;
        defer _ = api.ctl_close(ctl);
        if (api.ctl_card_info(ctl, about_.?) < 0) continue;
        const id = std.mem.span(api.ctl_card_info_get_id(about_.?) orelse continue);
        const name = std.mem.span(api.ctl_card_info_get_name(about_.?) orelse "");
        var device: c_int = -1;
        while (api.ctl_pcm_next_device(ctl, &device) >= 0 and device >= 0) {
            api.pcm_info_set_device(info_.?, @intCast(device));
            api.pcm_info_set_subdevice(info_.?, 0);
            api.pcm_info_set_stream(info_.?, direction);
            if (api.ctl_pcm_info(ctl, info_.?) < 0) continue;
            // The place of the first one is kept for what the user has chosen.
            if (n + 1 == to.len) break;
            n += 1;
            var room: [400]u8 = undefined;
            to[n] = .{
                .system = .alsa,
                // The number of a card can be another one tomorrow. Its name is not.
                .id = .from(std.fmt.bufPrint(&room, "hw:CARD={s},DEV={d}", .{ id[0..@min(id.len, 64)], device }) catch unreachable),
                .name = undefined,
            };
            to[n].name = .from(std.fmt.bufPrint(&room, "{s}, {s}", .{ name[0..@min(name.len, 128)], std.mem.span(api.pcm_info_get_name(info_.?) orelse "") }) catch name[0..@min(name.len, 120)]);
        }
    }
    // Without a card there can still be a sound server that plays over the network.
    to[0] = .{ .system = .alsa, .id = .from("default"), .name = .from("What the system has chosen"), .usual = true };
    return n + 1;
}
