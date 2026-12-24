const std = @import("std");
pub const Ota = @import("ir3109.zig").Filter;
pub const Mode = enum { lp12, lp24, hp24, bp12 };
pub const LadderFamily = enum { transistor, diode };
// Reduced nonlinear ladder prototypes, NOT schematic-derived chip replicas.
pub const Ladder = struct {
    family: LadderFamily = .transistor,
    state: [4]f64 = .{0,0,0,0},
    cutoff: f64 = 1000,
    resonance: f64 = 0,
    drive: f64 = 1,
    fn shape(self: *const Ladder, x: f64) f64 {
        const a = @max(self.drive,0.001);
        return std.math.tanh(a*x)/a;
    }
    fn deriv(self: *const Ladder, y: [4]f64, x: f64, w: f64) [4]f64 {
        const u = x-std.math.clamp(self.resonance,0,4.2)*y[3];
        var r: [4]f64 = undefined;
        switch (self.family) {
            .transistor => { for (0..4) |i| { const prev = if (i==0) u else y[i-1]; r[i] = w*(self.shape(prev)-self.shape(y[i])); } },
            .diode => {
                // Bidirectional bounded junction-current surrogate.
                var j: [5]f64 = undefined;
                j[0] = self.shape(u-y[0]);
                for (1..4) |i| j[i] = self.shape(y[i-1]-y[i]);
                j[4] = self.shape(y[3]);
                for (0..4) |i| r[i] = w*(j[i]-j[i+1]);
            },
        }
        return r;
    }
    pub fn process(self: *Ladder, x: f64, dt: f64) f64 {
        const w = 2*std.math.pi*std.math.clamp(self.cutoff,5,0.04/dt);
        const a = self.deriv(self.state,x,w);
        const b = self.deriv(add(self.state,a,dt/2),x,w);
        const c = self.deriv(add(self.state,b,dt/2),x,w);
        const d = self.deriv(add(self.state,c,dt),x,w);
        for (0..4) |i| self.state[i] += dt*(a[i]+2*b[i]+2*c[i]+d[i])/6;
        return self.state[3];
    }
};
fn add(y: [4]f64, d: [4]f64, h: f64) [4]f64 { var r = y; for (0..4) |i| r[i] += h*d[i]; return r; }
pub const MultiOta = struct {
    core: Ota = .{},
    mode: Mode = .lp24,
    pub fn process(self: *MultiOta, x: f64, dt: f64) f64 {
        _ = self.core.process(x,dt);
        const y = self.core.state;
        const u = x-std.math.clamp(self.core.resonance,0,4.5)*y[3];
        return switch (self.mode) { .lp12 => y[1], .lp24 => y[3], .hp24 => u-4*y[0]+6*y[1]-4*y[2]+y[3], .bp12 => y[0]-y[1] };
    }
};
test "ladder finite" {
    for (std.enums.values(LadderFamily)) |family| {
        var f = Ladder{ .family = family, .resonance = 3 };
        for (0..10000) |i| { const x: f64 = if (i==0) 1 else 0; try std.testing.expect(std.math.isFinite(f.process(x,1.0/192000))); }
    }
}
