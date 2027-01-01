//! AppKit screen geometry in global points. The main display need not be
//! the one containing the document, and adjacent displays can be negative.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Obj = cocoa.Obj;
const call = cocoa.call;
const Rect = cocoa.Rect;
const Size = cocoa.Size;

fn screens() Obj {
    return call(Obj, cocoa.objc_getClass("NSScreen"), "screens", .{});
}
fn visible(display: Obj) Rect {
    return call(Rect, display, "visibleFrame", .{});
}
pub fn primary() Rect {
    if (call(?Obj, screens(), "firstObject", .{})) |first| return visible(first);
    return .{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = 1280, .h = 800 } };
}
pub fn area(window: ?Obj) Rect {
    if (window) |w| if (call(?Obj, w, "screen", .{})) |screen| return visible(screen);
    if (call(?Obj, cocoa.objc_getClass("NSScreen"), "mainScreen", .{})) |screen| return visible(screen);
    return primary();
}
pub fn next(window: Obj) ?Rect {
    const all = screens();
    const len = call(usize, all, "count", .{});
    if (len < 2) return null;
    const here = call(?Obj, window, "screen", .{});
    for (0..len) |i| {
        if (here == call(Obj, all, "objectAtIndex:", .{i}))
            return visible(call(Obj, all, "objectAtIndex:", .{(i + 1) % len}));
    }
    return primary();
}
pub fn fullscreen(window: Obj) bool {
    return call(usize, window, "styleMask", .{}) & (1 << 14) != 0;
}
fn centered(size: Size, bounds: Rect) Rect {
    return .{ .size = size, .origin = .{
        .x = bounds.origin.x + @floor(@max(0, bounds.size.w - size.w) / 2),
        .y = bounds.origin.y + bounds.size.h - size.h - @floor(@max(0, bounds.size.h - size.h) / 2),
    } };
}
pub fn center(window: Obj, bounds: Rect) void {
    if (fullscreen(window)) return;
    const frame = call(Rect, window, "frame", .{});
    call(void, window, "setFrameOrigin:", .{centered(frame.size, bounds).origin});
}
/// Preserve a layout spanning monitors if the title bar can still be grabbed.
fn reachable(frame: Rect, bounds: Rect) bool {
    const top = frame.origin.y + frame.size.h;
    const left = @max(frame.origin.x, bounds.origin.x);
    const right = @min(frame.origin.x + frame.size.w, bounds.origin.x + bounds.size.w);
    return right - left >= @min(frame.size.w, 96) and top >= bounds.origin.y + 20 and top <= bounds.origin.y + bounds.size.h + 6;
}
pub fn recover(window: Obj, force: bool) void {
    recoverWindow(window, force, false);
}
/// Project views can scale their content. A fixed-size plug-in has to keep
/// its own dimensions and let its host adjust the scroll view separately.
pub fn recoverPane(window: Obj, force: bool) void {
    recoverWindow(window, force, true);
}
fn recoverWindow(window: Obj, force: bool, resizable: bool) void {
    if (fullscreen(window)) return;
    const frame = call(Rect, window, "frame", .{});
    if (!force) {
        const all = screens();
        const len = call(usize, all, "count", .{});
        if (len == 0) return;
        for (0..len) |i| if (reachable(frame, visible(call(Obj, all, "objectAtIndex:", .{i})))) return;
    }
    if (resizable) fit(window, primary()) else center(window, primary());
}
/// Move a resizable window into a usable area without making it larger.
pub fn fit(window: Obj, bounds: Rect) void {
    if (fullscreen(window)) return;
    const size = call(Rect, window, "frame", .{}).size;
    const frame = centered(.{ .w = @min(size.w, bounds.size.w), .h = @min(size.h, bounds.size.h) }, bounds);
    call(void, window, "setFrame:display:", .{ frame, true });
}

test "display recovery uses visible title bars on monitors above and left of the main one" {
    const main = Rect{ .origin = .{ .x = 0, .y = 42 }, .size = .{ .w = 1512, .h = 900 } };
    const left = Rect{ .origin = .{ .x = -1280, .y = 280 }, .size = .{ .w = 1280, .h = 1024 } };
    const size = Size{ .w = 1050, .h = 700 };
    const frame = centered(size, left);
    try std.testing.expect(reachable(frame, left) and !reachable(frame, main));
    var both = centered(size, main);
    both.origin.x = -520;
    try std.testing.expect(reachable(both, main) and reachable(both, left));
    both.origin.y += 500;
    try std.testing.expect(!reachable(both, main));
    const big = centered(.{ .w = 1700, .h = 1400 }, main);
    try std.testing.expect(reachable(big, main));
    try std.testing.expectEqual(main.origin.y + main.size.h, big.origin.y + big.size.h);
}

const Screen = @import("screen.zig");
/// Keep type legible on large audience displays. Where possible, scale both
/// axes together. At extreme aspect ratios each axis has its own hard limit.
/// How much larger than usual everything is drawn.
pub var larger: f64 = 1;
pub const sizes = [_]f64{ 1, 1.25, 1.5 };
pub fn resize(canvas: *Screen, size: Size, role: enum { project, mixer, stage, touch }) void {
    const max_w: f64, const max_h: f64 = switch (role) {
        .project => .{ Screen.most.w, Screen.most.h },
        .mixer => .{ 2560, 1440 },
        .touch => if (size.w < size.h) .{ 1440, Screen.most.h } else .{ 2560, 1440 },
        .stage => .{ 1600, 1000 },
    };
    if (!(size.w > 0 and size.h > 0) or !std.math.isFinite(size.w) or !std.math.isFinite(size.h)) return;
    // A larger text means fewer points on the canvas, but never fewer than the
    // pages need.
    const min_w: f64 = if (role == .touch) Screen.touch_least.w else Screen.least.w;
    const min_h: f64 = if (role == .touch) Screen.touch_least.h else Screen.least.h;
    const k = @min(max_w / size.w, max_h / size.h, @max(1.0 / larger, min_w / size.w, min_h / size.h));
    const w: i32 = @intFromFloat(@round(size.w * k));
    const h: i32 = @intFromFloat(@round(size.h * k));
    if (role == .touch) canvas.resizeTouch(w, h) else canvas.resize(w, h);
}

test "touch display preserves pad sizes in narrow windows and handles portrait screens" {
    var canvas: Screen = .{};
    defer larger = 1;
    resize(&canvas, .{ .w = 640, .h = 400 }, .touch);
    try std.testing.expectEqual(640, canvas.w);
    try std.testing.expectEqual(400, canvas.h);
    resize(&canvas, .{ .w = 768, .h = 1024 }, .touch);
    try std.testing.expectEqual(768, canvas.w);
    try std.testing.expectEqual(1024, canvas.h);
    resize(&canvas, .{ .w = 640, .h = 1920 }, .touch);
    try std.testing.expectEqual(640, canvas.w);
    try std.testing.expectEqual(1920, canvas.h);
    larger = 1.25;
    resize(&canvas, .{ .w = 1000, .h = 640 }, .touch);
    try std.testing.expectEqual(800, canvas.w);
    try std.testing.expectEqual(512, canvas.h);
}

test "display canvas scales down for narrow panels and bounds independent display buffers" {
    var canvas: Screen = .{};
    resize(&canvas, .{ .w = 800, .h = 512 }, .project);
    try std.testing.expectEqual(1000, canvas.w);
    try std.testing.expectEqual(640, canvas.h);
    resize(&canvas, .{ .w = 5120, .h = 1440 }, .project);
    try std.testing.expectEqual(3840, canvas.w);
    try std.testing.expectEqual(1080, canvas.h);
    resize(&canvas, .{ .w = 3840, .h = 2160 }, .stage);
    try std.testing.expectEqual(1600, canvas.w);
    try std.testing.expectEqual(900, canvas.h);
}

test "a larger text draws on fewer points, down to what the pages need" {
    var canvas: Screen = .{};
    defer larger = 1;
    larger = 1.25;
    resize(&canvas, .{ .w = 1600, .h = 1000 }, .project);
    try std.testing.expectEqual(1280, canvas.w);
    try std.testing.expectEqual(800, canvas.h);
    larger = 1.5;
    resize(&canvas, .{ .w = 1200, .h = 768 }, .project);
    try std.testing.expectEqual(1000, canvas.w);
    try std.testing.expectEqual(640, canvas.h);
}
