//! A game controller, as macOS knows it: the Xbox Wireless Controller and everything
//! else with the same buttons. Main thread only. What the buttons do is in
//! `ui/control.zig`.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Obj = cocoa.Obj;
const call = cocoa.call;

/// By their names on an Xbox controller.
pub const Buttons = packed struct(u16) {
    a: bool = false,
    b: bool = false,
    x: bool = false,
    y: bool = false,
    /// The bumpers and the triggers behind them.
    lb: bool = false,
    rb: bool = false,
    lt: bool = false,
    rt: bool = false,
    up: bool = false,
    down: bool = false,
    left: bool = false,
    right: bool = false,
    /// The three lines on the right, and the two windows on the left.
    menu: bool = false,
    view: bool = false,
    /// The sticks, pressed down.
    l3: bool = false,
    r3: bool = false,
};
pub const State = struct {
    /// Another one has another number, and 0 is none.
    id: usize = 0,
    held: Buttons = .{},
    /// To the right and up, from -1 to 1.
    left: [2]f32 = .{ 0, 0 },
    right: [2]f32 = .{ 0, 0 },
    fn busy(s: *const State) bool {
        const far = @max(@abs(s.left[0]), @abs(s.left[1]), @abs(s.right[0]), @abs(s.right[1]));
        return @as(u16, @bitCast(s.held)) != 0 or far > 0.4;
    }
};

/// The one that is used. With several, it is the one that was touched last.
pub fn read(last: usize) State {
    const all = call(?Obj, cocoa.objc_getClass("GCController"), "controllers", .{}) orelse return .{};
    var found = State{};
    for (0..call(usize, all, "count", .{})) |i| {
        const x = stateOf(call(Obj, all, "objectAtIndex:", .{i})) orelse continue;
        if (found.id == 0 or x.id == last and !found.busy() or x.busy() and found.id != last) found = x;
    }
    return found;
}
/// None for a remote control or a wheel, which lack half of the buttons.
pub fn stateOf(pad: Obj) ?State {
    const p = call(?Obj, pad, "extendedGamepad", .{}) orelse return null;
    const cross = call(Obj, p, "dpad", .{});
    return .{
        .id = @intFromPtr(pad),
        .held = .{
            .a = down(p, "buttonA"),
            .b = down(p, "buttonB"),
            .x = down(p, "buttonX"),
            .y = down(p, "buttonY"),
            .lb = down(p, "leftShoulder"),
            .rb = down(p, "rightShoulder"),
            .lt = down(p, "leftTrigger"),
            .rt = down(p, "rightTrigger"),
            .up = down(cross, "up"),
            .down = down(cross, "down"),
            .left = down(cross, "left"),
            .right = down(cross, "right"),
            .menu = down(p, "buttonMenu"),
            .view = down(p, "buttonOptions"),
            .l3 = down(p, "leftThumbstickButton"),
            .r3 = down(p, "rightThumbstickButton"),
        },
        .left = axes(call(Obj, p, "leftThumbstick", .{})),
        .right = axes(call(Obj, p, "rightThumbstick", .{})),
    };
}
/// Not every controller has every button.
fn down(on: Obj, name: cocoa.Text) bool {
    return call(bool, call(?Obj, on, name, .{}) orelse return false, "isPressed", .{});
}
fn axes(stick: Obj) [2]f32 {
    var out: [2]f32 = undefined;
    for (&out, [_]cocoa.Text{ "xAxis", "yAxis" }) |*x, name| x.* = call(f32, call(Obj, stick, name, .{}), "value", .{});
    return out;
}

test "every button and both sticks of a controller are read where they belong" {
    const pool = call(Obj, call(Obj, cocoa.objc_getClass("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer call(void, pool, "drain", .{});
    // One that exists only in memory. Its buttons can be set.
    const pad = call(Obj, cocoa.objc_getClass("GCController"), "controllerWithExtendedGamepad", .{});
    const p = call(Obj, pad, "extendedGamepad", .{});
    const cross = call(Obj, p, "dpad", .{});
    try std.testing.expectEqual(State{ .id = @intFromPtr(pad) }, stateOf(pad).?);
    for ([_]Obj{ p, p, p, p, p, p, p, p, cross, cross, cross, cross, p, p, p, p }, [_]cocoa.Text{ "buttonA", "buttonB", "buttonX", "buttonY", "leftShoulder", "rightShoulder", "leftTrigger", "rightTrigger", "up", "down", "left", "right", "buttonMenu", "buttonOptions", "leftThumbstickButton", "rightThumbstickButton" }, 0..) |on, name, bit| {
        // This kind of controller may do without some of them.
        const button = call(?Obj, on, name, .{}) orelse continue;
        // A direction of the cross follows its axis and has no value of its own.
        if (on == cross) call(void, cross, "setValueForXAxis:yAxis:", .{ @as(f32, if (bit == 10) -1 else if (bit == 11) 1 else 0), @as(f32, if (bit == 8) 1 else if (bit == 9) -1 else 0) }) else call(void, button, "setValue:", .{@as(f32, 1)});
        try std.testing.expectEqual(@as(u16, 1) << @intCast(bit), @as(u16, @bitCast(stateOf(pad).?.held)));
        if (on == cross) call(void, cross, "setValueForXAxis:yAxis:", .{ @as(f32, 0), @as(f32, 0) }) else call(void, button, "setValue:", .{@as(f32, 0)});
    }
    call(void, call(Obj, p, "leftThumbstick", .{}), "setValueForXAxis:yAxis:", .{ @as(f32, 0.5), @as(f32, -1) });
    call(void, call(Obj, p, "rightThumbstick", .{}), "setValueForXAxis:yAxis:", .{ @as(f32, -0.25), @as(f32, 1) });
    const s = stateOf(pad).?;
    try std.testing.expectEqual([2]f32{ 0.5, -1 }, s.left);
    try std.testing.expectEqual([2]f32{ -0.25, 1 }, s.right);
}
