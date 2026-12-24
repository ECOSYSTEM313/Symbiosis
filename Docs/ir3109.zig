const std = @import("std");
pub const Filter = struct {
    state: [4]f64 = .{0,0,0,0},
    cutoff: f64 = 1000,
    resonance: f64 = 0,
    drive: f64 = 1,
    failures: usize = 0,
    previous_input: f64 = 0,
    fn solve(a: *[4][5]f64) bool {
        for (0..4) |i| {
            var pivot = i;
            for (i+1..4) |j| { if (@abs(a[j][i]) > @abs(a[pivot][i])) pivot = j; }
            if (@abs(a[pivot][i]) < 1e-14) return false;
            const tmp = a[i]; a[i] = a[pivot]; a[pivot] = tmp;
            const v = a[i][i];
            for (i..5) |k| a[i][k] /= v;
            for (0..4) |j| { if (j != i) { const m = a[j][i]; for (i..5) |k| a[j][k] -= m*a[i][k]; } }
        }
        return true;
    }
    fn differences(y: [4]f64, x: f64, k: f64) [4]f64 { return .{x-k*y[3]-y[0],y[0]-y[1],y[1]-y[2],y[2]-y[3]}; }
    pub fn process(self: *Filter, input: f64, dt: f64) f64 {
        const k = std.math.clamp(self.resonance,0,4.5);
        const s = @max(self.drive,0.001);
        const h = dt*std.math.pi*std.math.clamp(self.cutoff,5,0.2/dt);
        const old = self.state;
        const prev = differences(old,self.previous_input,k);
        var y = old;
        self.previous_input = input;
        for (0..12) |_| {
            const d = differences(y,input,k);
            var a: [4][5]f64 = .{.{0,0,0,0,0}} ** 4;
            var err: f64 = 0;
            for (0..4) |i| {
                const t = std.math.tanh(s*d[i]);
                const r = y[i]-old[i]-h*(t+std.math.tanh(s*prev[i]))/s;
                err = @max(err,@abs(r));
                const g = h*(1-t*t);
                a[i][i] = 1+g;
                if (i==0) a[i][3] = k*g else a[i][i-1] = -g;
                a[i][4] = -r;
            }
            if (err < 1e-10) { self.state = y; return y[3]; }
            if (!solve(&a)) break;
            var largest: f64 = 0;
            for (0..4) |i| largest = @max(largest,@abs(a[i][4]));
            const damping = 1/@max(1,largest*s);
            for (0..4) |i| y[i] += damping*a[i][4];
        }
        self.failures += 1;
        return self.state[3];
    }
};
test "DC gain and convergence" {
    var f = Filter{ .resonance = 2 };
    for (0..10000) |_| { _ = f.process(0.1,1.0/192000); }
    try std.testing.expectApproxEqAbs(@as(f64,0.1/3),f.state[3],1e-7);
    try std.testing.expectEqual(@as(usize,0),f.failures);
}
