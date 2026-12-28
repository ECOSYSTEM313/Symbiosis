//! Per-window IOSurfaces. The compositor can read a previous frame while
//! the main thread publishes a fresh one.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Screen = @import("screen.zig");
const call = cocoa.call;
const string = cocoa.string;
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const Layers = @This();
extern const kCGColorSpaceSRGB: Obj;
extern const kIOSurfaceColorSpace: Obj;
const Sheet = struct { surface: Obj, w: usize, h: usize };
sheets: [3]?Sheet = @splat(null),

pub fn deinit(l: *Layers) void {
    for (l.sheets) |sheet| if (sheet) |s| call(void, s.surface, "release", .{});
    l.* = .{};
}
pub fn publish(l: *Layers, obj: Obj, g: *const Screen) bool {
    if (g.pixels.len == 0) return false;
    const surface = l.blank(g.columns, g.rows) orelse return false;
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
/// A surface of this size that nobody looks at.
fn blank(l: *Layers, w: usize, h: usize) ?Obj {
    for (&l.sheets) |*sheet| {
        if (sheet.*) |old| {
            if (call(bool, old.surface, "isInUse", .{})) continue;
            if (old.w == w and old.h == h) return old.surface;
            call(void, old.surface, "release", .{});
            sheet.* = null;
        }
        const about = call(Obj, cocoa.objc_getClass("NSMutableDictionary"), "dictionary", .{});
        for ([_]Text{ "IOSurfaceWidth", "IOSurfaceHeight", "IOSurfaceBytesPerElement", "IOSurfacePixelFormat" }, [_]usize{ w, h, 4, std.mem.readInt(u32, "BGRA", .big) }) |name, v| {
            call(void, about, "setObject:forKey:", .{ call(Obj, cocoa.objc_getClass("NSNumber"), "numberWithUnsignedInteger:", .{v}), string(name) });
        }
        const surface = call(?Obj, call(Obj, cocoa.objc_getClass("IOSurface"), "alloc", .{}), "initWithProperties:", .{about}) orelse return null;
        call(void, surface, "setAttachment:forKey:", .{ kCGColorSpaceSRGB, kIOSurfaceColorSpace });
        sheet.* = .{ .surface = surface, .w = w, .h = h };
        return surface;
    }
    return null;
}
