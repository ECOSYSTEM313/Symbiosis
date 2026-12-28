//! WASAPI, which every Windows has. Shared with other programs it plays at the rate that
//! Windows mixes at, in steps as small as the device's driver allows. Alone on the device
//! it takes other rates, and nothing stands between the song and the converter.
//!
//! Its objects are tables of functions, laid out as the headers of Windows have them. Open
//! and close a device on the same thread.
const std = @import("std");
const builtin = @import("builtin");
const drivers = @import("root.zig");
const pcm = drivers.pcm;
const Wasapi = @This();

/// Elsewhere only the tests call them, on objects of their own.
pub const cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const Guid = extern struct {
    a: u32,
    b: u16,
    c: u16,
    d: [8]u8,
    pub fn is(x: *const Guid, y: *const Guid) bool {
        return std.mem.eql(u8, std.mem.asBytes(x), std.mem.asBytes(y));
    }
};
pub const ids = struct {
    pub const MMDeviceEnumerator = Guid{ .a = 0xbcde0395, .b = 0xe52f, .c = 0x467c, .d = .{ 0x8e, 0x3d, 0xc4, 0x57, 0x92, 0x91, 0x69, 0x2e } };
    pub const IMMDeviceEnumerator = Guid{ .a = 0xa95664d2, .b = 0x9614, .c = 0x4f35, .d = .{ 0xa7, 0x46, 0xde, 0x8d, 0xb6, 0x36, 0x17, 0xe6 } };
    pub const IAudioClient = Guid{ .a = 0x1cb9ad4c, .b = 0xdbfa, .c = 0x4c32, .d = .{ 0xb1, 0x78, 0xc2, 0xf5, 0x68, 0xa7, 0x03, 0xb2 } };
    pub const IAudioClient3 = Guid{ .a = 0x7ed4ee07, .b = 0x8e67, .c = 0x4cd4, .d = .{ 0x8c, 0x1a, 0x2b, 0x7a, 0x59, 0x87, 0xad, 0x42 } };
    pub const IAudioRenderClient = Guid{ .a = 0xf294acfc, .b = 0x3146, .c = 0x4483, .d = .{ 0xa7, 0xbf, 0xad, 0xdc, 0xa7, 0xc2, 0x60, 0xe2 } };
    pub const float = Guid{ .a = 3, .b = 0, .c = 0x10, .d = .{ 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71 } };
    pub const whole = Guid{ .a = 1, .b = 0, .c = 0x10, .d = .{ 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71 } };
};
/// Which property of a device.
pub const Key = extern struct { set: Guid, id: u32 };
pub const friendly_name = Key{ .set = .{ .a = 0xa45c254e, .b = 0xdf1c, .c = 0x4efd, .d = .{ 0x80, 0x20, 0x67, 0xd1, 0x46, 0xa8, 0x50, 0xe0 } }, .id = 14 };
/// A value of any kind. Only texts are looked at.
pub const Value = extern struct { kind: u16 = 0, reserved: [3]u16 = @splat(0), text: ?[*:0]const u16 = null, more: usize = 0 };
const text_kind = 31;
/// How samples are laid out. The long form, which says what the short one leaves open.
pub const Format = extern struct {
    tag: u16 = 0xfffe,
    channels: u16,
    rate: u32,
    bytes_each_second: u32,
    frame: u16,
    bits: u16,
    /// Bytes that follow the short form.
    more: u16 = 22,
    valid: u16,
    mask: u32,
    sort: Guid,

    fn of(kind: pcm.Kind, rate: u32, channels: u32, mask: u32) Format {
        const frame = kind.size() * channels;
        return .{
            .channels = @intCast(channels),
            .rate = rate,
            .bytes_each_second = frame * rate,
            .frame = @intCast(frame),
            .bits = @intCast(kind.size() * 8),
            .valid = @intCast(kind.bits()),
            .mask = mask,
            .sort = if (kind == .f32) ids.float else ids.whole,
        };
    }
    /// Null if it is none that we can write. The short form ends before `valid`.
    fn kindOf(f: *const Format) ?pcm.Kind {
        const long = f.tag == 0xfffe and f.more >= 22;
        const float = if (long) f.sort.is(&ids.float) else f.tag == 3;
        if (!float and !(if (long) f.sort.is(&ids.whole) else f.tag == 1)) return null;
        const valid = if (long) f.valid else f.bits;
        const kind: pcm.Kind = if (float) .f32 else switch (f.bits) {
            16 => .s16,
            24 => .s24_packed,
            32 => if (valid == 24) .s24_high else .s32,
            else => return null,
        };
        return if (f.channels > 0 and f.frame == kind.size() * f.channels) kind else null;
    }
};

const Failed = error{Failed};
/// What a function answers. Below zero it did not work.
pub const Answer = i32;
const code = struct {
    fn of(n: u16) Answer {
        return @bitCast(@as(u32, 0x88890000) | n);
    }
    const lost = of(0x4);
    const in_use = of(0xa);
    const not_alone = of(0xe);
    const not_aligned = of(0x19);
    const gone = of(0x26);
    const other_thread_kind: Answer = @bitCast(@as(u32, 0x80010106));
    const forbidden: Answer = @bitCast(@as(u32, 0x80070005));
};
const Any = *anyopaque;
/// The functions that every object begins with.
pub fn Base(comptime T: type) type {
    return extern struct {
        QueryInterface: *const fn (*T, *const Guid, *?Any) callconv(cc) Answer,
        AddRef: *const fn (*T) callconv(cc) u32,
        Release: *const fn (*T) callconv(cc) u32,
    };
}
pub const Enumerator = extern struct {
    table: *const extern struct {
        base: Base(Enumerator),
        EnumAudioEndpoints: *const fn (*Enumerator, c_int, u32, *?*Collection) callconv(cc) Answer,
        GetDefaultAudioEndpoint: *const fn (*Enumerator, c_int, c_int, *?*Endpoint) callconv(cc) Answer,
        GetDevice: *const fn (*Enumerator, [*:0]const u16, *?*Endpoint) callconv(cc) Answer,
        RegisterEndpointNotificationCallback: *const anyopaque,
        UnregisterEndpointNotificationCallback: *const anyopaque,
    },
};
pub const Collection = extern struct {
    table: *const extern struct {
        base: Base(Collection),
        GetCount: *const fn (*Collection, *u32) callconv(cc) Answer,
        Item: *const fn (*Collection, u32, *?*Endpoint) callconv(cc) Answer,
    },
};
pub const Endpoint = extern struct {
    table: *const extern struct {
        base: Base(Endpoint),
        Activate: *const fn (*Endpoint, *const Guid, u32, ?*const anyopaque, *?*Client) callconv(cc) Answer,
        OpenPropertyStore: *const fn (*Endpoint, u32, *?*Properties) callconv(cc) Answer,
        GetId: *const fn (*Endpoint, *?[*:0]u16) callconv(cc) Answer,
        GetState: *const fn (*Endpoint, *u32) callconv(cc) Answer,
    },
};
pub const Properties = extern struct {
    table: *const extern struct {
        base: Base(Properties),
        GetCount: *const anyopaque,
        GetAt: *const anyopaque,
        GetValue: *const fn (*Properties, *const Key, *Value) callconv(cc) Answer,
        SetValue: *const anyopaque,
        Commit: *const anyopaque,
    },
};
/// The third edition of it. An older one has the same functions up to `GetService`.
pub const Client = extern struct {
    table: *const extern struct {
        base: Base(Client),
        Initialize: *const fn (*Client, c_int, u32, i64, i64, *const Format, ?*const Guid) callconv(cc) Answer,
        GetBufferSize: *const fn (*Client, *u32) callconv(cc) Answer,
        GetStreamLatency: *const fn (*Client, *i64) callconv(cc) Answer,
        GetCurrentPadding: *const fn (*Client, *u32) callconv(cc) Answer,
        IsFormatSupported: *const fn (*Client, c_int, *const Format, ?*?*Format) callconv(cc) Answer,
        GetMixFormat: *const fn (*Client, *?*Format) callconv(cc) Answer,
        GetDevicePeriod: *const fn (*Client, ?*i64, ?*i64) callconv(cc) Answer,
        Start: *const fn (*Client) callconv(cc) Answer,
        Stop: *const fn (*Client) callconv(cc) Answer,
        Reset: *const fn (*Client) callconv(cc) Answer,
        SetEventHandle: *const fn (*Client, Any) callconv(cc) Answer,
        GetService: *const fn (*Client, *const Guid, *?*Render) callconv(cc) Answer,
        IsOffloadCapable: *const anyopaque,
        SetClientProperties: *const anyopaque,
        GetBufferSizeLimits: *const anyopaque,
        GetSharedModeEnginePeriod: *const fn (*Client, *const Format, *u32, *u32, *u32, *u32) callconv(cc) Answer,
        GetCurrentSharedModeEnginePeriod: *const anyopaque,
        InitializeSharedAudioStream: *const fn (*Client, u32, u32, *const Format, ?*const Guid) callconv(cc) Answer,
    },
};
pub const Render = extern struct {
    table: *const extern struct {
        base: Base(Render),
        GetBuffer: *const fn (*Render, u32, *?[*]u8) callconv(cc) Answer,
        ReleaseBuffer: *const fn (*Render, u32, u32) callconv(cc) Answer,
    },
};
fn release(x: anytype) void {
    _ = x.table.base.Release(x);
}

/// What Windows itself has to do for it.
pub const Api = struct {
    CoInitializeEx: *const fn (?Any, u32) callconv(cc) Answer,
    CoUninitialize: *const fn () callconv(cc) void,
    CoCreateInstance: *const fn (*const Guid, ?Any, u32, *const Guid, *?*Enumerator) callconv(cc) Answer,
    CoTaskMemFree: *const fn (?*anyopaque) callconv(cc) void,
    PropVariantClear: *const fn (*Value) callconv(cc) Answer,
    CreateEventW: *const fn (?Any, c_int, c_int, ?[*:0]const u16) callconv(cc) ?Any,
    SetEvent: *const fn (Any) callconv(cc) c_int,
    WaitForSingleObject: *const fn (Any, u32) callconv(cc) u32,
    CloseHandle: *const fn (Any) callconv(cc) c_int,
    AvSetMmThreadCharacteristicsW: *const fn ([*:0]const u16, *u32) callconv(cc) ?Any,
    AvSetMmThreadPriority: *const fn (Any, c_int) callconv(cc) c_int,
    AvRevertMmThreadCharacteristics: *const fn (Any) callconv(cc) c_int,

    pub const system: ?*const Api = if (builtin.os.tag == .windows) &real else null;
    const real = Api{
        .CoInitializeEx = &windows.CoInitializeEx,
        .CoUninitialize = &windows.CoUninitialize,
        .CoCreateInstance = &windows.CoCreateInstance,
        .CoTaskMemFree = &windows.CoTaskMemFree,
        .PropVariantClear = &windows.PropVariantClear,
        .CreateEventW = &windows.CreateEventW,
        .SetEvent = &windows.SetEvent,
        .WaitForSingleObject = &windows.WaitForSingleObject,
        .CloseHandle = &windows.CloseHandle,
        .AvSetMmThreadCharacteristicsW = &windows.AvSetMmThreadCharacteristicsW,
        .AvSetMmThreadPriority = &windows.AvSetMmThreadPriority,
        .AvRevertMmThreadCharacteristics = &windows.AvRevertMmThreadCharacteristics,
    };
};
const windows = struct {
    extern "ole32" fn CoInitializeEx(?Any, u32) callconv(cc) Answer;
    extern "ole32" fn CoUninitialize() callconv(cc) void;
    extern "ole32" fn CoCreateInstance(*const Guid, ?Any, u32, *const Guid, *?*Enumerator) callconv(cc) Answer;
    extern "ole32" fn CoTaskMemFree(?*anyopaque) callconv(cc) void;
    extern "ole32" fn PropVariantClear(*Value) callconv(cc) Answer;
    extern "kernel32" fn CreateEventW(?Any, c_int, c_int, ?[*:0]const u16) callconv(cc) ?Any;
    extern "kernel32" fn SetEvent(Any) callconv(cc) c_int;
    extern "kernel32" fn WaitForSingleObject(Any, u32) callconv(cc) u32;
    extern "kernel32" fn CloseHandle(Any) callconv(cc) c_int;
    extern "avrt" fn AvSetMmThreadCharacteristicsW([*:0]const u16, *u32) callconv(cc) ?Any;
    extern "avrt" fn AvSetMmThreadPriority(Any, c_int) callconv(cc) c_int;
    extern "avrt" fn AvRevertMmThreadCharacteristics(Any) callconv(cc) c_int;
};
/// Whether this thread has to say goodbye later. Another part of the program may have
/// chosen another way for it, which does as well.
fn enter(api: *const Api) bool {
    return api.CoInitializeEx(null, 0) >= 0;
}

const shared = 0;
const exclusive = 1;
const by_event = 0x00040000;
const everywhere = 23;
const seconds = 10_000_000;

api: *const Api,
alloc: std.mem.Allocator,
entered: bool,
client: *Client,
render: *Render,
event: Any,
alone: bool,
got: drivers.Got,
/// Frames that the device keeps for itself behind its buffer.
behind: u32 = 0,
state: drivers.State = .{},
source: ?drivers.Source = null,
floats: []f32,
thread: ?std.Thread = null,

fn fail(status: Answer) drivers.Error {
    return switch (status) {
        code.in_use => error.DeviceBusy,
        code.not_alone, code.forbidden => error.NotAllowed,
        code.lost, code.gone => error.NoDevice,
        else => error.DeviceFailed,
    };
}
fn sure(status: Answer) drivers.Error!void {
    if (status < 0) return fail(status);
}
fn find(e: *Enumerator, id: []const u8) drivers.Error!*Endpoint {
    var d: ?*Endpoint = null;
    if (id.len == 0) {
        // The one for music, not the one for calls.
        if (e.table.GetDefaultAudioEndpoint(e, 0, 1, &d) < 0) return error.NoDevice;
        return d orelse error.NoDevice;
    }
    var wide: [201:0]u16 = @splat(0);
    if (id.len > 200) return error.NoDevice;
    _ = std.unicode.utf8ToUtf16Le(&wide, id) catch return error.NoDevice;
    if (e.table.GetDevice(e, &wide, &d) < 0) return error.NoDevice;
    return d orelse error.NoDevice;
}
/// One that nobody has set up yet. After a try that went wrong a new one is needed.
fn activate(d: *Endpoint, id: *const Guid) drivers.Error!*Client {
    var c: ?*Client = null;
    try sure(d.table.Activate(d, id, everywhere, null, &c));
    return c orelse error.DeviceFailed;
}
/// What Windows mixes at.
fn mixOf(api: *const Api, c: *Client) drivers.Error!struct { Format, pcm.Kind } {
    var p: ?*Format = null;
    try sure(c.table.GetMixFormat(c, &p));
    const from = p orelse return error.DeviceFailed;
    defer api.CoTaskMemFree(from);
    var f = Format.of(.f32, 48000, 2, 3);
    const bytes = @min(@sizeOf(Format), 18 + @as(usize, from.more));
    @memcpy(std.mem.asBytes(&f)[0..bytes], std.mem.asBytes(from)[0..bytes]);
    const kind = f.kindOf() orelse return error.FormatNotSupported;
    if (f.channels > drivers.most_channels or f.rate < 8000 or f.rate > 768000) return error.FormatNotSupported;
    if (f.tag != 0xfffe) f.mask = if (f.channels == 2) 3 else 0;
    return .{ f, kind };
}
const Ready = struct { client: *Client, got: drivers.Got };
/// Together with other programs. New drivers take steps of less than ten milliseconds.
fn share(api: *const Api, d: *Endpoint, wish: drivers.Wish) drivers.Error!Ready {
    if (activate(d, &ids.IAudioClient3)) |c| {
        if (quick(api, c, wish)) |got| return .{ .client = c, .got = got } else |_| release(c);
    } else |_| {}
    const c = try activate(d, &ids.IAudioClient);
    errdefer release(c);
    const f, const kind = try mixOf(api, c);
    var usual: i64 = seconds / 100;
    _ = c.table.GetDevicePeriod(c, &usual, null);
    usual = std.math.clamp(usual, seconds / 1000, seconds / 10);
    try sure(c.table.Initialize(c, shared, by_event, 2 * usual, 0, &f, null));
    return .{ .client = c, .got = .{ .rate = f.rate, .channels = f.channels, .frames = @intCast(@divFloor(usual * f.rate + seconds / 2, seconds)), .held = 0, .kind = kind } };
}
fn quick(api: *const Api, c: *Client, wish: drivers.Wish) drivers.Error!drivers.Got {
    const f, const kind = try mixOf(api, c);
    var usual: u32 = 0;
    var step: u32 = 0;
    var least: u32 = 0;
    var most: u32 = 0;
    try sure(c.table.GetSharedModeEnginePeriod(c, &f, &usual, &step, &least, &most));
    if (step == 0 or least == 0 or most < least) return error.DeviceFailed;
    // The wish is meant for the rate that was wished for.
    const wanted: u32 = @intCast(@as(u64, wish.frames) * f.rate / @max(1, wish.rate));
    const frames = std.math.clamp((wanted + step - 1) / step * step, least, most);
    try sure(c.table.InitializeSharedAudioStream(c, by_event, frames, &f, null));
    return .{ .rate = f.rate, .channels = f.channels, .frames = frames, .held = 0, .kind = kind };
}
/// With nobody else on the device. The nearest format that it takes is asked for bit by bit.
fn own(api: *const Api, d: *Endpoint, wish: drivers.Wish) drivers.Error!Ready {
    var c = try activate(d, &ids.IAudioClient);
    errdefer release(c);
    const mix, _ = try mixOf(api, c);
    const f, const kind = found: for ([_]u32{ wish.rate, mix.rate, 48000, 44100 }) |rate| {
        for ([_]pcm.Kind{ .f32, .s32, .s24_high, .s24_packed, .s16 }) |kind| {
            const f = Format.of(kind, rate, mix.channels, mix.mask);
            const status = c.table.IsFormatSupported(c, exclusive, &f, null);
            if (status == 0) break :found .{ f, kind };
            if (status == code.not_alone or status == code.in_use) return fail(status);
        }
    } else return error.FormatNotSupported;
    var least: i64 = 0;
    _ = c.table.GetDevicePeriod(c, null, &least);
    var period = @max(least, @divFloor(@as(i64, @min(wish.frames, drivers.most_frames)) * seconds, wish.rate));
    var status = c.table.Initialize(c, exclusive, by_event, period, period, &f, null);
    if (status == code.not_aligned) {
        // It says which size would have been right.
        var frames: u32 = 0;
        try sure(c.table.GetBufferSize(c, &frames));
        const next = try activate(d, &ids.IAudioClient);
        release(c);
        c = next;
        period = @divFloor(@as(i64, frames) * seconds + f.rate / 2, f.rate);
        status = c.table.Initialize(c, exclusive, by_event, period, period, &f, null);
    }
    try sure(status);
    return .{ .client = c, .got = .{ .rate = f.rate, .channels = f.channels, .frames = 0, .held = 0, .kind = kind } };
}
pub fn open(alloc: std.mem.Allocator, api: *const Api, wish: drivers.Wish) drivers.Error!*Wasapi {
    const entered = enter(api);
    errdefer if (entered) api.CoUninitialize();
    var e: ?*Enumerator = null;
    try sure(api.CoCreateInstance(&ids.MMDeviceEnumerator, null, everywhere, &ids.IMMDeviceEnumerator, &e));
    defer release(e.?);
    const d = try find(e.?, wish.id);
    defer release(d);
    var ready = if (wish.alone) try own(api, d, wish) else try share(api, d, wish);
    const c = ready.client;
    errdefer release(c);
    try sure(c.table.GetBufferSize(c, &ready.got.held));
    if (ready.got.held == 0 or ready.got.held > 1 << 20) return error.DeviceFailed;
    // Alone, the whole buffer is played while the other one is filled.
    if (wish.alone) ready.got.frames = ready.got.held;
    ready.got.frames = @min(ready.got.frames, ready.got.held);
    const event = api.CreateEventW(null, 0, 0, null) orelse return error.DeviceFailed;
    errdefer _ = api.CloseHandle(event);
    try sure(c.table.SetEventHandle(c, event));
    var r: ?*Render = null;
    try sure(c.table.GetService(c, &ids.IAudioRenderClient, &r));
    errdefer release(r.?);
    var late: i64 = 0;
    _ = c.table.GetStreamLatency(c, &late);
    const x = try alloc.create(Wasapi);
    errdefer alloc.destroy(x);
    x.* = .{
        .api = api,
        .alloc = alloc,
        .entered = entered,
        .client = c,
        .render = r.?,
        .event = event,
        .alone = wish.alone,
        .got = ready.got,
        .behind = @intCast(std.math.clamp(@divFloor(late * ready.got.rate, seconds), 0, 1 << 20)),
        .floats = try alloc.alloc(f32, drivers.most_frames * ready.got.channels),
    };
    return x;
}
pub fn start(x: *Wasapi, source: drivers.Source) drivers.Error!void {
    std.debug.assert(x.thread == null);
    x.source = source;
    // The first buffer is silence, so that there is time to make the second one.
    var to: ?[*]u8 = null;
    try sure(x.render.table.GetBuffer(x.render, x.got.held, &to));
    try sure(x.render.table.ReleaseBuffer(x.render, x.got.held, 2));
    x.thread = std.Thread.spawn(.{}, run, .{x}) catch return error.DeviceFailed;
}
pub fn stop(x: *Wasapi) void {
    x.state.over.store(true, .release);
    _ = x.api.SetEvent(x.event);
    if (x.thread) |t| t.join();
    release(x.render);
    release(x.client);
    _ = x.api.CloseHandle(x.event);
    x.alloc.free(x.floats);
    if (x.entered) x.api.CoUninitialize();
    x.alloc.destroy(x);
}
fn run(x: *Wasapi) void {
    const api = x.api;
    const entered = enter(api);
    defer if (entered) api.CoUninitialize();
    var task: u32 = 0;
    const first = api.AvSetMmThreadCharacteristicsW(std.unicode.utf8ToUtf16LeStringLiteral("Pro Audio"), &task);
    defer if (first) |t| {
        _ = api.AvRevertMmThreadCharacteristics(t);
    };
    if (first) |t| _ = api.AvSetMmThreadPriority(t, 2);
    x.state.first.store(first != null, .release);
    x.work() catch x.state.lost.store(true, .release);
}
fn work(x: *Wasapi) drivers.Error!void {
    const c = x.client;
    try sure(c.table.Start(c));
    defer _ = c.table.Stop(c);
    var quiet: u32 = 0;
    while (true) {
        const signaled = x.api.WaitForSingleObject(x.event, 200) == 0;
        if (x.state.over.load(.acquire)) return;
        if (!signaled) {
            // Two seconds without a word: it will not come back.
            quiet += 1;
            if (quiet == 10) return error.DeviceFailed;
            continue;
        }
        quiet = 0;
        var waiting: u32 = 0;
        if (!x.alone) {
            try sure(c.table.GetCurrentPadding(c, &waiting));
            // It has played the last frame before the next one was there.
            if (waiting == 0 and x.state.calls.load(.monotonic) > 0) _ = x.state.drops.fetchAdd(1, .monotonic);
        }
        // All that there is room for. With less, a busy computer lets the sound drop out.
        const full = x.got.held;
        while (waiting < full) {
            const n = if (x.alone) x.got.held else @min(full - waiting, drivers.most_frames);
            var to: ?[*]u8 = null;
            try sure(x.render.table.GetBuffer(x.render, n, &to));
            x.fill((to orelse return error.DeviceFailed)[0 .. n * x.got.channels * x.got.kind.size()], n, waiting);
            try sure(x.render.table.ReleaseBuffer(x.render, n, 0));
            waiting += n;
        }
        _ = x.state.calls.fetchAdd(1, .monotonic);
    }
}
fn fill(x: *Wasapi, to: []u8, frames: u32, waiting: u32) void {
    var done: u32 = 0;
    while (done < frames) {
        const n = @min(drivers.most_frames, frames - done);
        const part = x.floats[0 .. n * x.got.channels];
        x.source.?.ask(part, x.got.channels, waiting + done + x.behind);
        pcm.write(x.got.kind, part, to[done * x.got.channels * x.got.kind.size() ..]);
        done += n;
    }
}

pub fn list(api: *const Api, to: []drivers.Device) usize {
    const entered = enter(api);
    defer if (entered) api.CoUninitialize();
    var e_: ?*Enumerator = null;
    if (api.CoCreateInstance(&ids.MMDeviceEnumerator, null, everywhere, &ids.IMMDeviceEnumerator, &e_) < 0) return 0;
    const e = e_.?;
    defer release(e);
    var usual: drivers.Name(200) = .{};
    if (find(e, "")) |d| {
        defer release(d);
        usual = idOf(api, d) orelse .{};
    } else |_| {}
    var all_: ?*Collection = null;
    if (e.table.EnumAudioEndpoints(e, 0, 1, &all_) < 0) return 0;
    const all = all_ orelse return 0;
    defer release(all);
    var count: u32 = 0;
    if (all.table.GetCount(all, &count) < 0) return 0;
    var n: usize = 0;
    for (0..count) |i| {
        if (n == to.len) break;
        var d_: ?*Endpoint = null;
        if (all.table.Item(all, @intCast(i), &d_) < 0) continue;
        const d = d_ orelse continue;
        defer release(d);
        const id = idOf(api, d) orelse continue;
        to[n] = .{ .system = .wasapi, .id = id, .name = nameOf(api, d), .usual = std.mem.eql(u8, id.text(), usual.text()) };
        if (activate(d, &ids.IAudioClient)) |c| {
            defer release(c);
            if (mixOf(api, c)) |mix| {
                to[n].channels = mix[0].channels;
                to[n].rate = mix[0].rate;
            } else |_| {}
        } else |_| {}
        n += 1;
    }
    return n;
}
fn narrow(comptime room: usize, from: [*:0]const u16) ?drivers.Name(room) {
    const s = std.mem.span(from);
    var buf: [1536]u8 = undefined;
    const n = std.unicode.utf16LeToUtf8(&buf, s[0..@min(s.len, 500)]) catch return null;
    return .from(buf[0..n]);
}
fn idOf(api: *const Api, d: *Endpoint) ?drivers.Name(200) {
    var p: ?[*:0]u16 = null;
    if (d.table.GetId(d, &p) < 0) return null;
    defer api.CoTaskMemFree(@ptrCast(p));
    const s = std.mem.span(p orelse return null);
    // Cut short it would never be found again.
    return if (s.len > 200) null else narrow(200, p.?);
}
fn nameOf(api: *const Api, d: *Endpoint) drivers.Name(120) {
    var p: ?*Properties = null;
    if (d.table.OpenPropertyStore(d, 0, &p) < 0) return .{};
    defer release(p.?);
    var v = Value{};
    if (p.?.table.GetValue(p.?, &friendly_name, &v) < 0) return .{};
    defer _ = api.PropVariantClear(&v);
    return if (v.kind == text_kind) narrow(120, v.text orelse return .{}) orelse .{} else .{};
}
