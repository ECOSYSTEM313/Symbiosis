//! Per-window IOSurfaces. The compositor can read a previous frame while
//! the main thread publishes a fresh one.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Screen = @import("screen.zig");
pub const Glass = @import("glass.zig");
const call = cocoa.call;
const string = cocoa.string;
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const Layers = @This();
extern const kCGColorSpaceSRGB: Obj;
extern const kIOSurfaceColorSpace: Obj;
const Sheet = struct {
    surface: Obj,
    w: usize,
    h: usize,
    /// What the graphics processor paints into it with.
    texture: ?Obj = null,
    fn release(s: *const Sheet) void {
        if (s.texture) |t| call(void, t, "release", .{});
        call(void, s.surface, "release", .{});
    }
};
/// The graphics processor paints all windows, if there is one that can and nothing has
/// gone wrong with it.
pub var glass: ?Glass = null;
sheets: [3]?Sheet = @splat(null),
store: Glass.Store = .{},

pub fn deinit(l: *Layers) void {
    for (l.sheets) |sheet| if (sheet) |*s| s.release();
    l.store.deinit();
    l.* = .{};
}
/// The window shows this picture. False if it does not, and should be drawn once more.
pub fn publish(l: *Layers, obj: Obj, g: *Screen) bool {
    if (g.list != null) {
        const sheet = l.blank(g.columns, g.rows) orelse return false;
        if (!l.shine(sheet, g)) {
            // From now on the windows do without it.
            if (glass) |*x| x.deinit();
            glass = null;
            g.write(false);
            return false;
        }
        call(void, call(Obj, obj, "layer", .{}), "setContents:", .{sheet.surface});
        return true;
    }
    if (g.pixels.len == 0) return false;
    const surface = (l.blank(g.columns, g.rows) orelse return false).surface;
    if (call(i32, surface, "lockWithOptions:seed:", .{ @as(u32, 0), @as(?*u32, null) }) != 0) return false;
    const base: [*]u8 = @ptrCast(call(Obj, surface, "baseAddress", .{}));
    const stride: usize = @intCast(call(isize, surface, "bytesPerRow", .{}));
    for (0..g.rows) |y| {
        const row: [*]u32 = @ptrCast(@alignCast(base + y * stride));
        for (row[0..g.columns], g.pixels[y * g.columns ..][0..g.columns]) |*to, from| to.* = from | 0xff000000;
    }
    _ = call(i32, surface, "unlockWithOptions:seed:", .{ @as(u32, 0), @as(?*u32, null) });
    call(void, call(Obj, obj, "layer", .{}), "setContents:", .{surface});
    return true;
}
fn shine(l: *Layers, sheet: *Sheet, g: *const Screen) bool {
    const x = if (glass) |*x| x else return false;
    if (sheet.texture == null) sheet.texture = x.onto(sheet.surface, sheet.w, sheet.h);
    return x.paint(&l.store, g.list.?, sheet.texture orelse return false, sheet.w, sheet.h);
}
/// A surface of this size that nobody looks at.
fn blank(l: *Layers, w: usize, h: usize) ?*Sheet {
    for (&l.sheets) |*sheet| {
        if (sheet.*) |*old| {
            if (call(bool, old.surface, "isInUse", .{})) continue;
            if (old.w == w and old.h == h) return old;
            old.release();
            sheet.* = null;
        }
        const about = call(Obj, cocoa.objc_getClass("NSMutableDictionary"), "dictionary", .{});
        for ([_]Text{ "IOSurfaceWidth", "IOSurfaceHeight", "IOSurfaceBytesPerElement", "IOSurfacePixelFormat" }, [_]usize{ w, h, 4, std.mem.readInt(u32, "BGRA", .big) }) |name, v| {
            call(void, about, "setObject:forKey:", .{ call(Obj, cocoa.objc_getClass("NSNumber"), "numberWithUnsignedInteger:", .{v}), string(name) });
        }
        const surface = call(?Obj, call(Obj, cocoa.objc_getClass("IOSurface"), "alloc", .{}), "initWithProperties:", .{about}) orelse return null;
        call(void, surface, "setAttachment:forKey:", .{ kCGColorSpaceSRGB, kIOSurfaceColorSpace });
        sheet.* = .{ .surface = surface, .w = w, .h = h };
        return &sheet.*.?;
    }
    return null;
}

const testing = std.testing;
/// The same picture painted by both. How far any color is from what it should be.
const Pair = struct {
    layers: Layers = .{},
    soft: Screen = .{},
    hard: Screen = .{},
    fn init() !Pair {
        if (glass == null) glass = try Glass.init();
        if (glass == null) return error.SkipZigTest;
        var p = Pair{};
        p.hard.write(true);
        return p;
    }
    fn deinit(p: *Pair) void {
        p.layers.deinit();
        p.soft.deinit();
        p.hard.deinit();
        if (glass) |*x| x.deinit();
        glass = null;
    }
    fn far(p: *Pair) !u32 {
        try testing.expect(p.soft.columns == p.hard.columns and p.soft.rows == p.hard.rows);
        const sheet = p.layers.blank(p.hard.columns, p.hard.rows).?;
        try testing.expect(p.layers.shine(sheet, &p.hard));
        _ = call(i32, sheet.surface, "lockWithOptions:seed:", .{ @as(u32, 1), @as(?*u32, null) });
        defer _ = call(i32, sheet.surface, "unlockWithOptions:seed:", .{ @as(u32, 1), @as(?*u32, null) });
        const base: [*]u8 = @ptrCast(call(Obj, sheet.surface, "baseAddress", .{}));
        const stride: usize = @intCast(call(isize, sheet.surface, "bytesPerRow", .{}));
        var most: u32 = 0;
        for (0..sheet.h) |y| {
            const row: [*]const u32 = @ptrCast(@alignCast(base + y * stride));
            for (row[0..sheet.w], p.soft.pixels[y * sheet.w ..][0..sheet.w]) |a, b| {
                try testing.expectEqual(255, a >> 24);
                for ([_]u5{ 0, 8, 16 }) |n| {
                    const x = a >> n & 255;
                    const z = b >> n & 255;
                    most = @max(most, @max(x, z) - @min(x, z));
                }
            }
        }
        return most;
    }
};
extern fn objc_autoreleasePoolPush() ?*anyopaque;
extern fn objc_autoreleasePoolPop(?*anyopaque) void;

test "the graphics processor paints every shape over every other one as the program does" {
    const pool = objc_autoreleasePoolPush();
    defer objc_autoreleasePoolPop(pool);
    var p = try Pair.init();
    defer p.deinit();
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    // Half of the rounds in a skin that turns light and dark around.
    const from = [_]u32{ 0x05060a, 0x0f1117, 0x191c26, 0x222634, 0x2d3242, 0x4f566a, 0x8a91a6, 0xe9ecf5, 0x45dcc0, 0x4ea6ff, 0xffd23f, 0xff5d73, 0xff9a3c, 0xa77cff, 0xff8fd8, 0x8fdc5a };
    var to = from;
    std.mem.reverse(u32, to[0..8]);
    var ink: Screen.Ink = undefined;
    ink.init(&from, &to);
    for (0..6) |round| {
        const w: i32 = @intCast(1000 + round * 37);
        const seed = r.int(u64);
        for ([_]*Screen{ &p.soft, &p.hard }) |g| {
            g.ink = if (round % 2 == 1) &ink else null;
            g.resize(w, 700);
            try testing.expect(g.ensure());
            g.rect(0, 0, g.w, g.h, 0x102030);
            var same = std.Random.DefaultPrng.init(seed);
            const q = same.random();
            for (0..3000) |_| {
                const x = q.intRangeAtMost(i32, -40, g.w + 20);
                const y = q.intRangeAtMost(i32, -40, g.h + 20);
                const color = q.int(u24);
                const fx: f32 = @as(f32, @floatFromInt(x)) + q.float(f32);
                const fy: f32 = @as(f32, @floatFromInt(y)) + q.float(f32);
                switch (q.uintLessThan(u8, 11)) {
                    0 => g.rect(x, y, 30, 9, color),
                    1 => g.tint(x, y, 60, 40, color, q.uintAtMost(u32, 256)),
                    2 => g.text(q.enumValue(Screen.Face), x, y, color, "Grän 101 …→"),
                    3 => g.disc(fx, fy, q.float(f32) * 30, color, q.float(f32)),
                    4 => g.glow(fx, fy, 1 + q.float(f32) * 60, color, q.float(f32)),
                    5 => g.stroke(fx, fy, fx + q.float(f32) * 90 - 45, fy + q.float(f32) * 90 - 45, 1 + q.float(f32) * 6, color, q.float(f32), q.boolean()),
                    6 => g.knob(x, y, q.boolean(), q.float(f32), q.float(f32), color, ~color & 0xffffff),
                    7 => g.sign(x, y, q.uintLessThan(usize, 3), q.enumValue(@import("signs.zig").Sign), color),
                    8 => g.within(x, y, 300, 200),
                    9 => {
                        const k = q.uintLessThan(u8, 5);
                        var row: [97]u8 = undefined;
                        for (&row, 0..) |*v, i| v.* = @truncate(i * i * (k + 1));
                        g.heat(x, y, q.intRangeAtMost(i32, 1, 900), 6, &row, k);
                    },
                    else => {
                        g.whole();
                        g.fine(x, y, 1, 50, color);
                        g.logo(x, y);
                    },
                }
            }
        }
        // Nothing at all is allowed to differ but the last bit of what is worked out with
        // fractions, through as many layers as lie there.
        try testing.expect(try p.far() <= 2);
    }
}
test "whole windows look the same from the graphics processor, and it goes on after a change of size" {
    const pool = objc_autoreleasePoolPush();
    defer objc_autoreleasePoolPop(pool);
    var p = try Pair.init();
    defer p.deinit();
    const s = try @import("greeting.zig").demo(testing.allocator, 48000);
    defer s.destroy();
    const Ui = @import("ui.zig");
    const ui = try testing.allocator.create(Ui);
    defer testing.allocator.destroy(ui);
    ui.* = .{ .io = testing.io };
    defer {
        ui.screen = .{};
        ui.deinit(s);
    }
    for ([_][2]i32{ .{ 1360, 820 }, .{ 1100, 700 }, .{ 2560, 1440 } }) |size| for (std.enums.values(Ui.View)) |view| {
        ui.visit(s, view);
        for ([_]*Screen{ &p.soft, &p.hard }) |g| {
            ui.screen = g.*;
            ui.screen.resize(size[0], size[1]);
            ui.draw(s);
            g.* = ui.screen;
        }
        try testing.expect(p.hard.list.?.list.items.len > 100);
        try testing.expect(try p.far() <= 1);
    };
}
test "a window goes on without the graphics processor when that lets it down" {
    const pool = objc_autoreleasePoolPush();
    defer objc_autoreleasePoolPop(pool);
    var p = try Pair.init();
    defer p.deinit();
    const obj = call(Obj, call(Obj, cocoa.objc_getClass("NSView"), "alloc", .{}), "init", .{});
    defer call(void, obj, "release", .{});
    call(void, obj, "setWantsLayer:", .{true});
    const g = &p.hard;
    g.resize(300, 200);
    const paint = struct {
        fn paint(on: *Screen) !void {
            try testing.expect(on.ensure());
            on.rect(0, 0, on.w, on.h, 0x204060);
        }
    }.paint;
    try paint(g);
    try testing.expect(p.layers.publish(obj, g));
    try testing.expect(g.list != null);
    // It is gone in the middle of the work.
    glass.?.deinit();
    glass = null;
    try testing.expect(!p.layers.publish(obj, g));
    try testing.expect(g.list == null);
    // The next picture comes from the program itself, and the one after it too.
    for (0..2) |_| {
        try paint(g);
        try testing.expect(p.layers.publish(obj, g));
    }
    const shown = call(?Obj, call(Obj, obj, "layer", .{}), "contents", .{}) orelse return error.NoPicture;
    _ = call(i32, shown, "lockWithOptions:seed:", .{ @as(u32, 1), @as(?*u32, null) });
    defer _ = call(i32, shown, "unlockWithOptions:seed:", .{ @as(u32, 1), @as(?*u32, null) });
    const first: [*]const u32 = @ptrCast(@alignCast(call(Obj, shown, "baseAddress", .{})));
    try testing.expectEqual(0xff204060, first[0]);
}
