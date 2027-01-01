//! C3 Dynamics. Same static profile, delay and gain staging as C2.
const C2 = @import("c2.zig");
const dynamic = @import("c3_state.zig");
const d = @import("dsp.zig");
const Pair = d.Pair;
const C3 = @This();

const settings = C2.info.params.* ++ [_]d.Param{
    d.knob("MEMORY", 50), d.knob("SAG", 60), d.knob("HEAT", 50),
};
pub const info = d.Info{ .name = "C3 Dynamics", .what = "Dynamic drive", .words = "CL1 saturation transistor diode capacitor memory power supply sag thermal drift", .mix = 100, .params = &settings };
stage: C2 = .{},
state: dynamic.State = .{},
rates: dynamic.Rates = undefined,
amounts: dynamic.Amounts = .{},

pub fn begin(s: *C3, p: d.Reader(info.params), clock: *const d.Clock) void {
    s.stage.begin(.{ .v = p.v[0..C2.info.params.len] }, clock);
    s.rates = dynamic.Rates.init(2 * @as(f64, clock.rate));
    s.amounts = dynamic.Amounts.init(p.part("MEMORY"), p.part("SAG"), p.part("HEAT"));
}
fn shape(s: *C3, x: Pair) Pair {
    return s.state.tick(s.rates, s.stage.curve, s.amounts, x);
}
pub fn tick(s: *C3, in: Pair, _: Pair, _: f32) Pair {
    return s.stage.render(in, s, shape);
}
pub fn dry(s: *const C3, in: Pair) Pair {
    return s.stage.dry(in);
}
pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
