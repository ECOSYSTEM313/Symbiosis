//! Roland's BA662, a transconductance amplifier used to set the volume. Its
//! output current is the control current times the law of a differential pair.
const m = @import("math.zig");
/// `share` is what the resistors at its input leave of the voltage. Quiet
/// sounds come out as loud as they go in when the bias is 1.
pub fn tick(volts: f64, share: f64, bias: f64) f64 {
    const a = share / (2 * m.thermal);
    return bias * m.tanh(volts * a) / a;
}
