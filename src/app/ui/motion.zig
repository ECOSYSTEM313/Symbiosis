//! Read the display ring without touching any of the audio thread's voices.
const Ui = @import("../ui.zig");
const Module = @import("../../rack/module.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const scale = @import("../screen.zig").scale;
pub fn width(k: Module.Kind) i32 {
    return if (Module.motionOf(k) != null) 154 else 0;
}
pub fn draw(ui: *Ui, m: *const Module, x: i32, y: i32, lines: i32) void {
    const device = m.state.motion;
    const xy = switch (device.kind.family()) {
        .nature, .chaos, .life => true,
        else => false,
    };
    const w = width(m.kind) - 10;
    const matrix = m.kind == .mod_matrix;
    const h = lines * panel.line - 28 - @as(i32, if (matrix) 22 else 0);
    const top = y + 3;
    const g = &ui.screen;
    g.rect(x, top, w, h, style.deep);
    g.frame(x, top, w, h, style.edge);
    g.rect(x + 1, top + @divFloor(h, 2), w - 2, 1, style.edge);
    if (xy) g.rect(x + @divFloor(w, 2), top + 1, 1, h - 2, style.edge);
    const plot = &device.plot;
    const size = Module.Motion.Plot.size;
    for (plot.particles[0..plot.count.load(.acquire)]) |*dot| {
        const bits = dot.load(.monotonic);
        const u: i32 = @intCast(bits & 65535);
        const v: i32 = @intCast(bits >> 16);
        g.rect(x + 2 + @divFloor(u * (w - 6), 65534), top + 2 + @divFloor((65534 - v) * (h - 6), 65534), 2, 2, style.dim);
    }
    const end = plot.head.load(.acquire);
    var last_x: f32 = 0;
    var last_y: f32 = 0;
    const start = end -| size;
    for (start..end) |i| {
        const bits = plot.dots[i % size].load(.monotonic);
        const a = @as(f32, @floatFromInt(bits & 65535)) / 65534;
        const b = @as(f32, @floatFromInt(bits >> 16)) / 65534;
        const u = if (xy) a else @as(f32, @floatFromInt(size - (end - i))) / (size - 1);
        const v = if (xy) b else a;
        const px = @as(f32, @floatFromInt(x + 3)) + u * @as(f32, @floatFromInt(w - 6));
        const py = @as(f32, @floatFromInt(top + 3)) + (1 - v) * @as(f32, @floatFromInt(h - 6));
        if (i > start) g.line(last_x * scale, last_y * scale, px * scale, py * scale, 1.25 * scale, if (end - i < 24) style.teal else style.audio);
        last_x = px;
        last_y = py;
    }
    if (end > 0) g.rect(@as(i32, @intFromFloat(last_x)) - 2, @as(i32, @intFromFloat(last_y)) - 2, 5, 5, style.cv);
    if (matrix) for ([_][]const u8{ "A", "B", "C", "D" }, 0..) |label, i| {
        ui.small(x + 36 * @as(i32, @intCast(i)), top + h + 3, 34, 18, label, style.audio, m.chosen == i, .{ .matrix_route = .{ .id = m.id, .route = @intCast(i) } });
    };
    ui.small(x, y + lines * panel.line - 22, w, 18, "CAPTURE TO CLIP", style.teal, false, .{ .capture_motion = m.id });
}
