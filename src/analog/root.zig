//! Circuits of analogue synthesizers, worked out in volts and seconds. The
//! chips know nothing of the instrument they sit in, so that other instruments
//! can be built from the same ones.
pub const math = @import("math.zig");
pub const Cem3340 = @import("cem3340.zig");
pub const Ir3109 = @import("ir3109.zig");
pub const ba662 = @import("ba662.zig");
pub const circuits = @import("circuits.zig");
pub const Half = @import("decimate.zig").Half;
pub const Band = @import("decimate.zig").Band;
pub const Vela08 = @import("vela08.zig");
pub const Divider = @import("divider.zig");
/// The parts of a modular synthesizer, for many voices.
pub const wide = @import("wide.zig");
pub const Vco = @import("vco.zig");
pub const vcf = @import("vcf.zig");
pub const cells = @import("cells.zig");
pub const strays = @import("strays.zig");
pub const Tubes = @import("tubes.zig");
pub const prophet = @import("prophet.zig");
pub const vesta1 = @import("vesta1/circuits.zig");
pub const small = @import("small.zig");
test {
    _ = wdf;
    _ = Lab;
    _ = Lab.diode;
    _ = Lab.tone;
    _ = @import("transfer.zig");
    _ = @import("board.zig");
    _ = @import("network.zig");
    _ = @import("tests.zig");
    _ = @import("modular_tests.zig");
    _ = @import("cells_tests.zig");
    _ = @import("strays_tests.zig");
    _ = @import("prophet_tests.zig");
    _ = @import("vesta1/circuits_tests.zig");
    _ = @import("divider_tests.zig");
}

pub const parts = @import("parts.zig");
pub const network = @import("network.zig");
pub const Board = @import("board.zig");
pub const transfer = @import("transfer.zig");
pub const wdf = @import("wdf.zig");
pub const Lab = @import("lab.zig");
