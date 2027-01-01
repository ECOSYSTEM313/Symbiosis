//! C2. Static positive and negative branches calibrated outside the DAW.
//! Each integer is in 1/1000 of the allowed deviation from nominal.
const std = @import("std");
pub const Kind = enum { transistor, diode };
pub const Setting = [2]i32;
pub const Profile = struct {
    kind: Kind,
    positive: Setting = .{ 0, 0 },
    negative: Setting = .{ 0, 0 },

    pub fn prepare(p: Profile, character: f32) Curve {
        const amount = if (std.math.isFinite(character)) std.math.clamp(character, 0, 1) else 0;
        return .{ .kind = p.kind, .up = Branch.init(p.positive, amount), .down = Branch.init(p.negative, amount) };
    }
};

pub const Branch = struct {
    threshold: f32,
    knee: f32,
    leak: f32,
    zero: f32,

    fn init(s: Setting, amount: f32) Branch {
        const t = 0.55 + 0.12 * amount * unit(s[0]);
        const k = 0.075 + 0.03 * amount * unit(s[1]);
        const leak = @exp(-t / k);
        return .{ .threshold = t, .knee = k, .leak = leak, .zero = k * @log(1 + leak) };
    }
    fn unit(i: i32) f32 {
        return @as(f32, @floatFromInt(std.math.clamp(i, -1000, 1000))) / 1000;
    }
    fn eval(b: Branch, kind: Kind, x: f32) f32 {
        const k = b.knee;
        const t = b.threshold;
        switch (kind) {
            .transistor => {
                // x - k softplus((x-t)/k) with its idle offset removed.
                return @min(x, t) - k * @log(1 + @exp(-@abs(x - t) / k)) + b.zero;
            },
            .diode => {
                // x = y + k (exp((y-t)/k) - exp(-t/k)).
                // Solve u + exp(u) = z in log current, avoiding large exp(x).
                const z = (x - t) / k + b.leak;
                var u = if (z > 1) @log(z) else z;
                for (0..5) |_| {
                    const e = @exp(u);
                    u -= (u + e - z) / (1 + e);
                }
                return if (z < 0) x - k * (@exp(u) - b.leak) else t + k * u;
            },
        }
    }
};

pub const Curve = struct {
    kind: Kind,
    up: Branch,
    down: Branch,
    pub fn sample(c: Curve, x: f32) f32 {
        if (!std.math.isFinite(x) or x == 0) return 0;
        const b = if (x > 0) c.up else c.down;
        const a = @min(32, @abs(x));
        const y = std.math.clamp(b.eval(c.kind, a), 0, a);
        return if (x > 0) y else -y;
    }
};

test "C2 finite monotone curves at all parameter corners and exact idle" {
    for (std.enums.values(Kind)) |kind| for ([_]i32{ -1000, 1000 }) |t| for ([_]i32{ -1000, 1000 }) |k| {
        const p = Profile{ .kind = kind, .positive = .{ t, k }, .negative = .{ -t, -k } };
        const c = p.prepare(1);
        try std.testing.expectEqual((Profile{ .kind = kind }).prepare(1), p.prepare(0));
        try std.testing.expectEqual(@as(f32, 0), c.sample(0));
        try std.testing.expectEqual(@as(f32, 0), c.sample(std.math.nan(f32)));
        var last: f32 = -2;
        for (0..16385) |i| {
            const x = (@as(f32, @floatFromInt(i)) - 8192) / 256;
            const y = c.sample(x);
            try std.testing.expect(std.math.isFinite(y) and @abs(y) <= @abs(x) and y >= last - 0.000001);
            last = y;
        }
    };
}
