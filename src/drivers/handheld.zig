//! Optional SDL2 front end. ALSA/JACK own audio. All SDL calls stay on the
//! player's control thread, and an ordinary headless player never loads SDL.
const std = @import("std");
const builtin = @import("builtin");
const Handheld = @This();
const Object = *anyopaque;
const Event = extern union {
    kind: u32,
    controller: extern struct { kind: u32, time: u32, which: i32, button: u8 },
    window: extern struct { kind: u32, time: u32, id: u32, event: u8 },
    key: extern struct { kind: u32, time: u32, id: u32, state: u8, repeat: u8, pad: u16, scancode: i32 },
    mouse: extern struct { kind: u32, time: u32, id: u32, which: u32, data: u32, x: i32, y: i32 },
    reserve: [7]u64,
};
comptime {
    std.debug.assert(@sizeOf(Event) == 56);
}

const Api = struct {
    Init: *const fn (u32) callconv(.c) c_int,
    Quit: *const fn () callconv(.c) void,
    GetError: *const fn () callconv(.c) [*:0]const u8,
    CreateWindow: *const fn ([*:0]const u8, c_int, c_int, c_int, c_int, u32) callconv(.c) ?Object,
    DestroyWindow: *const fn (Object) callconv(.c) void,
    CreateRenderer: *const fn (Object, c_int, u32) callconv(.c) ?Object,
    DestroyRenderer: *const fn (Object) callconv(.c) void,
    GetRendererOutputSize: *const fn (Object, *c_int, *c_int) callconv(.c) c_int,
    RenderSetLogicalSize: *const fn (Object, c_int, c_int) callconv(.c) c_int,
    CreateTexture: *const fn (Object, u32, c_int, c_int, c_int) callconv(.c) ?Object,
    DestroyTexture: *const fn (Object) callconv(.c) void,
    UpdateTexture: *const fn (Object, ?Object, *const anyopaque, c_int) callconv(.c) c_int,
    RenderClear: *const fn (Object) callconv(.c) c_int,
    RenderCopy: *const fn (Object, Object, ?Object, ?Object) callconv(.c) c_int,
    RenderPresent: *const fn (Object) callconv(.c) void,
    PollEvent: *const fn (*Event) callconv(.c) c_int,
    NumJoysticks: *const fn () callconv(.c) c_int,
    GameControllerOpen: *const fn (c_int) callconv(.c) ?Object,
    GameControllerGetJoystick: *const fn (Object) callconv(.c) ?Object,
    JoystickInstanceID: *const fn (Object) callconv(.c) i32,
    GameControllerClose: *const fn (Object) callconv(.c) void,

    fn failure(a: *const Api) error{HandheldDisplay} {
        std.debug.print("SDL2: {s}\n", .{a.GetError()});
        return error.HandheldDisplay;
    }
};
/// The standard library cannot open others on Windows. This window is meant for handhelds
/// with Linux, so there it is only said to be missing.
const Library = if (builtin.os.tag == .windows) struct {
    fn open(_: []const u8) !Library {
        return error.SDL2Unavailable;
    }
    fn lookup(_: *Library, comptime T: type, _: [:0]const u8) ?T {
        return null;
    }
    fn close(_: *Library) void {}
} else std.DynLib;
pub const Button = enum { left, right, up, down, a, b, x, y, start, select, l, r };
pub const Input = union(enum) {
    quit,
    cancel,
    redraw,
    key: struct { code: Button, pressed: bool },
    touch: struct { phase: enum { down, move, up }, x: u32, y: u32 },
};

lib: Library,
api: Api,
window: Object,
renderer: Object,
texture: Object,
pad: ?Object = null,
instance: i32 = -1,
width: u32,
height: u32,

pub fn open() !Handheld {
    const path = if (builtin.os.tag == .macos) "libSDL2-2.0.0.dylib" else "libSDL2-2.0.so.0";
    var lib = Library.open(path) catch return error.SDL2Unavailable;
    errdefer lib.close();
    var api: Api = undefined;
    inline for (@typeInfo(Api).@"struct".field_names) |name| {
        @field(api, name) = lib.lookup(@FieldType(Api, name), "SDL_" ++ name) orelse return error.SDL2Unavailable;
    }
    // Video and standardized game controllers. The player retains SIGINT.
    errdefer api.Quit();
    if (api.Init(0x20 | 0x2000 | 0x100000) != 0) return api.failure();
    const window = api.CreateWindow("Symbiosis", 0, 0, 640, 480, 0x1001) orelse return api.failure();
    errdefer api.DestroyWindow(window);
    const renderer = api.CreateRenderer(window, -1, 0) orelse return api.failure();
    errdefer api.DestroyRenderer(renderer);
    var w: i32 = 0;
    var h: i32 = 0;
    if (api.GetRendererOutputSize(renderer, &w, &h) != 0 or w <= 0 or h <= 0) return api.failure();
    // Cap the redraw and upload cost, even on a high-resolution handheld.
    const wide = @as(i64, w) * 2 > @as(i64, h) * 3;
    const width: u32 = if (wide) 800 else 640;
    const height: u32 = if (wide) 450 else 480;
    if (api.RenderSetLogicalSize(renderer, @intCast(width), @intCast(height)) != 0) return api.failure();
    // SDL_PIXELFORMAT_RGB888, SDL_TEXTUREACCESS_STREAMING
    const texture = api.CreateTexture(renderer, 0x16161804, 1, @intCast(width), @intCast(height)) orelse return api.failure();
    var d = Handheld{ .lib = lib, .api = api, .window = window, .renderer = renderer, .texture = texture, .width = width, .height = height };
    d.attach();
    return d;
}

fn attach(d: *Handheld) void {
    if (d.pad != null) return;
    const count = d.api.NumJoysticks();
    var i: i32 = 0;
    while (i < count) : (i += 1) {
        const pad = d.api.GameControllerOpen(i) orelse continue;
        if (d.api.GameControllerGetJoystick(pad)) |stick| {
            d.instance = d.api.JoystickInstanceID(stick);
            if (d.instance >= 0) {
                d.pad = pad;
                return;
            }
        }
        d.api.GameControllerClose(pad);
    }
}
pub fn close(d: *Handheld) void {
    if (d.pad) |p| d.api.GameControllerClose(p);
    d.api.DestroyTexture(d.texture);
    d.api.DestroyRenderer(d.renderer);
    d.api.DestroyWindow(d.window);
    d.api.Quit();
    d.lib.close();
}
pub fn present(d: *Handheld, pixels: []const u32) !void {
    if (pixels.len != d.width * d.height) return error.WrongPixelCount;
    const a = &d.api;
    if (a.UpdateTexture(d.texture, null, pixels.ptr, @intCast(d.width * 4)) != 0 or a.RenderClear(d.renderer) != 0 or a.RenderCopy(d.renderer, d.texture, null, null) != 0) return a.failure();
    a.RenderPresent(d.renderer);
}
fn translate(e: Event, instance: i32, w: u32, h: u32) ?Input {
    switch (e.kind) {
        0x100 => return .quit,
        0x200 => return switch (e.window.event) {
            3, 6, 9, 12 => .redraw,
            13 => .cancel,
            14 => .quit,
            else => null,
        },
        0x300, 0x301 => {
            if (e.key.repeat != 0) return null;
            const key: Button = switch (e.key.scancode) {
                80 => .left,
                79 => .right,
                82 => .up,
                81 => .down,
                29 => .a,
                27 => .b,
                4 => .x,
                22 => .y,
                20 => .l,
                26 => .r,
                40 => .start,
                43 => .select,
                41 => return if (e.kind == 0x300) .quit else null,
                else => return null,
            };
            return .{ .key = .{ .code = key, .pressed = e.kind == 0x300 } };
        },
        0x400, 0x401, 0x402 => {
            if (e.kind == 0x400 and e.mouse.data & 1 == 0) return null;
            if (e.kind != 0x400 and e.mouse.data & 255 != 1) return null;
            const x: u32 = @intCast(@max(0, e.mouse.x));
            const y: u32 = @intCast(@max(0, e.mouse.y));
            if (e.kind == 0x401 and (e.mouse.x < 0 or e.mouse.y < 0 or x >= w or y >= h)) return null;
            return .{ .touch = .{ .x = @min(w - 1, x), .y = @min(h - 1, y), .phase = switch (e.kind) {
                0x400 => .move,
                0x401 => .down,
                else => .up,
            } } };
        },
        0x651, 0x652 => {
            if (instance < 0 or e.controller.which != instance) return null;
            const key: Button = switch (e.controller.button) {
                0 => .a,
                1 => .b,
                2 => .x,
                3 => .y,
                4 => .select,
                6 => .start,
                9 => .l,
                10 => .r,
                11 => .up,
                12 => .down,
                13 => .left,
                14 => .right,
                else => return null,
            };
            return .{ .key = .{ .code = key, .pressed = e.kind == 0x651 } };
        },
        else => return null,
    }
}
pub fn read(d: *Handheld) ?Input {
    var e: Event = undefined;
    for (0..32) |_| {
        if (d.api.PollEvent(&e) == 0) break;
        if (e.kind == 0x653) d.attach();
        if (e.kind == 0x654 and d.pad != null and e.controller.which == d.instance) {
            d.api.GameControllerClose(d.pad.?);
            d.pad = null;
            d.instance = -1;
            d.attach();
            return .cancel;
        }
        if (translate(e, d.instance, d.width, d.height)) |item| return item;
    }
    return null;
}
test "handheld accepts a single controller and distinguishes edges and cancelled gestures" {
    var e: Event = std.mem.zeroes(Event);
    e.controller.kind = 0x651;
    e.controller.which = 102;
    e.controller.button = 13;
    try std.testing.expect(translate(e, 9, 640, 480) == null);
    try std.testing.expectEqual(Button.left, translate(e, 102, 640, 480).?.key.code);
    e.controller.kind = 0x652;
    try std.testing.expect(!translate(e, 102, 640, 480).?.key.pressed);
    e.window.kind = 0x200;
    e.window.event = 13;
    try std.testing.expect(translate(e, 102, 640, 480).? == .cancel);
    e.key.kind = 0x300;
    e.key.scancode = 40;
    e.key.repeat = 1;
    try std.testing.expect(translate(e, 102, 640, 480) == null);
    e.key.repeat = 0;
    try std.testing.expectEqual(Button.start, translate(e, 102, 640, 480).?.key.code);
    e.mouse.kind = 0x401;
    e.mouse.data = 1;
    e.mouse.x = -20;
    e.mouse.y = 100;
    try std.testing.expect(translate(e, 102, 640, 480) == null);
    e.mouse.kind = 0x402;
    try std.testing.expectEqual(0, translate(e, 102, 640, 480).?.touch.x);
}
