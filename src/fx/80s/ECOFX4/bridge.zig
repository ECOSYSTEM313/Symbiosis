// The host allocates this state once at activation. DSP, stock programs and
// macro mappings are shared with the native rack. No JSON or I/O in the bridge.
const fx = @import("ecofx.zig");
const std = @import("std");

const DSP = struct {
    state: fx.Rack,
    base: fx.Config,
    smooth: [8]f64,
    alpha: f64,
    snap: bool,
};

export fn fx_size() usize {
    comptime std.debug.assert(@alignOf(DSP) <= @alignOf(std.c.max_align_t));
    return @sizeOf(DSP);
}

export fn fx_init(s: *DSP, rate: f64, id: u32) bool {
    if (id >= 4) return false;
    s.base = fx.presets[id];
    fx.validate(rate, s.base) catch return false;
    s.state.init(rate, s.base);
    s.alpha = 1 - @exp(-1 / (0.015 * rate));
    s.snap = true;
    return true;
}

export fn fx_reset(s: *DSP) void {
    s.state.init(s.state.fs, s.base);
    s.snap = true;
}

export fn fx_sample(s: *DSP, l: f32, r: f32, v: *const [8]f64, out: *[2]f32) void {
    // Start exactly at the host values after activation, reset or seek.
    if (s.snap) {
        s.smooth = v.*;
        s.snap = false;
    } else {
        for (&s.smooth, v) |*u, target| u.* += s.alpha * (target - u.*);
    }
    s.state.macros(&s.base, s.smooth);
    const left: f64 = if (std.math.isFinite(l)) l else 0;
    const right: f64 = if (std.math.isFinite(r)) r else 0;
    const wet = s.state.tick(.{ left, right, 0, 0 });
    for ([2]f64{ left, right }, 0..) |x, i| {
        const y = x + (wet[i] - x) * s.smooth[0];
        out[i] = if (@abs(y) <= std.math.floatMax(f32)) @floatCast(y) else 0;
    }
}
