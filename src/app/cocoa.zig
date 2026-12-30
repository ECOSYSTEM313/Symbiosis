//! What Zig needs to talk to AppKit.
pub const Obj = *anyopaque;
pub const Text = [*:0]const u8;
pub const Point = extern struct { x: f64, y: f64 };
pub const Size = extern struct { w: f64, h: f64 };
pub const Rect = extern struct { origin: Point, size: Size };
pub extern fn objc_getClass(name: Text) Obj;
pub extern fn sel_registerName(name: Text) Obj;
extern fn objc_msgSend() void;

/// Calls a method whose arguments and result have exactly these types.
pub fn call(comptime R: type, obj: Obj, name: Text, args: anytype) R {
    const s = sel_registerName(name);
    const f = &objc_msgSend;
    return switch (args.len) {
        0 => @as(*const fn (Obj, Obj) callconv(.c) R, @ptrCast(f))(obj, s),
        1 => @as(*const fn (Obj, Obj, @TypeOf(args[0])) callconv(.c) R, @ptrCast(f))(obj, s, args[0]),
        2 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1]),
        3 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2]),
        4 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2], args[3]),
        5 => @as(*const fn (Obj, Obj, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3]), @TypeOf(args[4])) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2], args[3], args[4]),
        else => comptime unreachable,
    };
}
pub fn string(s: Text) Obj {
    return call(Obj, objc_getClass("NSString"), "stringWithUTF8String:", .{s});
}
/// An event without any meaning.
pub fn nudge() Obj {
    const F = *const fn (Obj, Obj, usize, Point, usize, f64, isize, ?Obj, i16, isize, isize) callconv(.c) Obj;
    return @as(F, @ptrCast(&objc_msgSend))(objc_getClass("NSEvent"), sel_registerName("otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:"), 15, .{ .x = 0, .y = 0 }, 0, 0, 0, null, 0, 0, 0);
}

/// The head of a window is dark or light like its skin. For the usual one the system decides.
pub fn dress(window: Obj, skin: *const @import("ui/theme/skin.zig")) void {
    const name: ?Text = if (skin.standard()) null else if (skin.light()) "NSAppearanceNameAqua" else "NSAppearanceNameDarkAqua";
    call(void, window, "setAppearance:", .{if (name) |n| call(?Obj, objc_getClass("NSAppearance"), "appearanceNamed:", .{string(n)}) else null});
}

/// Inverse of the layer's resize transform. An ultrawide or portrait window
/// can reach one canvas limit well before the other.
pub fn mapped(at: Point, bounds: Rect, w: i32, h: i32) [2]i32 {
    const std = @import("std");
    if (!(bounds.size.w > 0 and bounds.size.h > 0)) return .{ -1, -1 };
    var result: [2]i32 = undefined;
    for (&result, [2]f64{ at.x - bounds.origin.x, at.y - bounds.origin.y }, [2]f64{ bounds.size.w, bounds.size.h }, [2]i32{ w, h }) |*to, p, extent, logical| {
        const value = p * @as(f64, @floatFromInt(logical)) / extent;
        if (!std.math.isFinite(value)) return .{ -1, -1 };
        to.* = @intFromFloat(@floor(std.math.clamp(value, -10000, 10000)));
    }
    return result;
}

test "display maps native clicks independently across capped axes and fractional bounds" {
    const equal = @import("std").testing.expectEqual;
    var bounds = Rect{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 5120, .h = 1440 } };
    try equal([2]i32{ 3825, 1430 }, mapped(.{ .x = 5100, .y = 1430 }, bounds, 3840, 1440));
    bounds.size = .{ .w = 1920, .h = 3000 };
    try equal([2]i32{ 1880, 2150 }, mapped(.{ .x = 1880, .y = 2986.2 }, bounds, 1920, 2160));
    bounds = .{ .origin = .{ .x = -30, .y = 1 }, .size = .{ .w = 1150.5, .h = 720.5 } };
    try equal([2]i32{ 575, 360 }, mapped(.{ .x = 545.25, .y = 361.25 }, bounds, 1150, 720));
    bounds.size.h = 0;
    try equal([2]i32{ -1, -1 }, mapped(.{ .x = 12, .y = 124 }, bounds, 1150, 720));
}
