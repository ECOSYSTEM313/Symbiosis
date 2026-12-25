//! The network, which the system runs on the processor and the graphics chip. All
//! of Core ML that it takes is here.
const std = @import("std");
const bank = @import("bank.zig");
const Net = @This();

const Obj = *anyopaque;
const Text = [*:0]const u8;
extern fn objc_getClass(name: Text) ?Obj;
extern fn sel_registerName(name: Text) Obj;
extern fn objc_msgSend() void;
extern fn objc_autoreleasePoolPush() ?*anyopaque;
extern fn objc_autoreleasePoolPop(pool: ?*anyopaque) void;

/// What goes in and what comes out, and in which order the numbers lie there.
const in_name = "features";
const in_shape = [_]usize{ 1, bank.lines, bank.moments, bank.bands };
const out_name = "mask";
const out_shape = [_]usize{ 1, bank.streams, bank.lines, bank.moments, bank.bands };
/// How Core ML calls its numbers.
const single = 65568;
const half = 65552;

model: Obj,

/// Reads the folder of a compiled model. The first time this may take a while,
/// for the system makes it ready for this computer.
pub fn open(path: [:0]const u8) !Net {
    const pool = objc_autoreleasePoolPush();
    defer objc_autoreleasePoolPop(pool);
    const how = call(Obj, try class("MLModelConfiguration"), "new", .{});
    defer call(void, how, "release", .{});
    // Everything but the chip for networks, which is slower with this one.
    call(void, how, "setComputeUnits:", .{@as(isize, 1)});
    var trouble: ?Obj = null;
    const url = call(Obj, try class("NSURL"), "fileURLWithPath:", .{try string(path)});
    const model = call(?Obj, try class("MLModel"), "modelWithContentsOfURL:configuration:error:", .{ url, how, &trouble }) orelse return fail(trouble);
    const about = call(Obj, model, "modelDescription", .{});
    const takes = call(?Obj, call(Obj, about, "inputDescriptionsByName", .{}), "objectForKey:", .{try string(in_name)}) orelse return error.OtherNetwork;
    const limits = call(?Obj, takes, "multiArrayConstraint", .{}) orelse return error.OtherNetwork;
    if (!same(call(Obj, limits, "shape", .{}), &in_shape)) return error.OtherNetwork;
    _ = call(?Obj, call(Obj, about, "outputDescriptionsByName", .{}), "objectForKey:", .{try string(out_name)}) orelse return error.OtherNetwork;
    return .{ .model = call(Obj, model, "retain", .{}) };
}
pub fn close(net: Net) void {
    call(void, net.model, "release", .{});
}
/// Listens to one piece, and waits until the masks are there.
pub fn hear(net: Net, features: []f32, masks: []f32) !void {
    std.debug.assert(features.len == bank.inputs and masks.len == bank.streams * bank.inputs);
    const pool = objc_autoreleasePoolPush();
    defer objc_autoreleasePoolPop(pool);
    var trouble: ?Obj = null;
    // The numbers stay where they are.
    const steps = [_]usize{ bank.inputs, bank.moments * bank.bands, bank.bands, 1 };
    const array = call(?Obj, call(Obj, try class("MLMultiArray"), "alloc", .{}), "initWithDataPointer:shape:dataType:strides:deallocator:error:", .{ features.ptr, try numbers(&in_shape), @as(isize, single), try numbers(&steps), @as(?Obj, null), &trouble }) orelse return fail(trouble);
    defer call(void, array, "release", .{});
    const value = call(Obj, try class("MLFeatureValue"), "featureValueWithMultiArray:", .{array});
    const values = call(Obj, try class("NSDictionary"), "dictionaryWithObject:forKey:", .{ value, try string(in_name) });
    const input = call(?Obj, call(Obj, try class("MLDictionaryFeatureProvider"), "alloc", .{}), "initWithDictionary:error:", .{ values, &trouble }) orelse return fail(trouble);
    defer call(void, input, "release", .{});
    const output = call(?Obj, net.model, "predictionFromFeatures:error:", .{ input, &trouble }) orelse return fail(trouble);
    const answer = call(?Obj, output, "featureValueForName:", .{try string(out_name)}) orelse return error.OtherNetwork;
    const mask = call(?Obj, answer, "multiArrayValue", .{}) orelse return error.OtherNetwork;
    if (!same(call(Obj, mask, "shape", .{}), &out_shape)) return error.OtherNetwork;
    var way: [out_shape.len]usize = undefined;
    const ways = call(Obj, mask, "strides", .{});
    for (&way, 0..) |*w, i| w.* = number(ways, i);
    const data = call(?Obj, mask, "dataPointer", .{}) orelse return error.OtherNetwork;
    switch (call(isize, mask, "dataType", .{})) {
        single => copy(f32, @ptrCast(@alignCast(data)), way[1..].*, masks),
        half => copy(f16, @ptrCast(@alignCast(data)), way[1..].*, masks),
        else => return error.OtherNetwork,
    }
}
/// The system may leave room between the rows.
fn copy(comptime T: type, from: [*]const T, way: [4]usize, to: []f32) void {
    var row: usize = 0;
    for (0..bank.streams) |s| for (0..bank.lines) |l| for (0..bank.moments) |m| {
        const at = from + s * way[0] + l * way[1] + m * way[2];
        const out = to[row..][0..bank.bands];
        if (way[3] == 1) out.* = @as(@Vector(bank.bands, T), at[0..bank.bands].*) else for (out, 0..) |*x, k| x.* = at[k * way[3]];
        row += bank.bands;
    };
}

fn call(comptime R: type, obj: Obj, name: Text, args: anytype) R {
    const s = sel_registerName(name);
    const f = &objc_msgSend;
    const T = struct {
        fn of(comptime i: usize) type {
            return @TypeOf(@as(@TypeOf(args), undefined)[i]);
        }
    }.of;
    return switch (args.len) {
        0 => @as(*const fn (Obj, Obj) callconv(.c) R, @ptrCast(f))(obj, s),
        1 => @as(*const fn (Obj, Obj, T(0)) callconv(.c) R, @ptrCast(f))(obj, s, args[0]),
        2 => @as(*const fn (Obj, Obj, T(0), T(1)) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1]),
        3 => @as(*const fn (Obj, Obj, T(0), T(1), T(2)) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2]),
        6 => @as(*const fn (Obj, Obj, T(0), T(1), T(2), T(3), T(4), T(5)) callconv(.c) R, @ptrCast(f))(obj, s, args[0], args[1], args[2], args[3], args[4], args[5]),
        else => comptime unreachable,
    };
}
fn class(name: Text) !Obj {
    return objc_getClass(name) orelse error.OldSystem;
}
fn string(text: Text) !Obj {
    return call(?Obj, try class("NSString"), "stringWithUTF8String:", .{text}) orelse error.BadPathName;
}
fn numbers(list: []const usize) !Obj {
    const all = call(Obj, try class("NSMutableArray"), "array", .{});
    for (list) |n| call(void, all, "addObject:", .{call(Obj, try class("NSNumber"), "numberWithInteger:", .{@as(isize, @intCast(n))})});
    return all;
}
fn number(list: Obj, i: usize) usize {
    return @intCast(@max(0, call(isize, call(Obj, list, "objectAtIndex:", .{i}), "integerValue", .{})));
}
fn same(list: Obj, shape: []const usize) bool {
    if (call(usize, list, "count", .{}) != shape.len) return false;
    for (shape, 0..) |n, i| if (number(list, i) != n) return false;
    return true;
}
/// What the system says goes where the messages of a program go.
fn fail(trouble: ?Obj) error{NetworkFailed} {
    if (trouble) |x| if (call(?Text, call(Obj, x, "description", .{}), "UTF8String", .{})) |text| std.log.warn("Core ML: {s}", .{text});
    return error.NetworkFailed;
}
