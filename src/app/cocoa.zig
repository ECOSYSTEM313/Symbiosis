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
