//! The sound engines of GLIESE_710, ported from C++ one voice at a time, and
//! parts of Spectre-Filter and Z1.
//! Polyphony, cables and panels belong to the rack.
pub const math = @import("math.zig");
pub const Analog = @import("analog.zig");
pub const Fm = @import("fm.zig");
pub const Space = @import("space.zig");
pub const Wavetable = @import("wavetable.zig");
pub const Terrain = @import("terrain.zig");
pub const Granular = @import("granular.zig");
pub const Table = @import("table.zig");
pub const Clip = @import("clip.zig");
pub const pitch = @import("pitch.zig");
pub const Pulsar = @import("pulsar.zig");
pub const Additive = @import("additive.zig");
pub const Scan = @import("scan.zig");
pub const Walk = @import("walk.zig");
pub const Chaos = @import("chaos.zig");
pub const Choir = @import("choir.zig");
pub const odd = @import("odd.zig");
pub const Early = @import("early.zig");
pub const String = @import("string.zig");
pub const Filter = @import("filter.zig");
pub const Envelope = @import("envelope.zig");
pub const lfo = @import("lfo.zig");
pub const Color = @import("color.zig");
pub const Transient = @import("transient.zig");
pub const Chip = @import("chip.zig");
pub const Arcade = @import("arcade.zig");
pub const Z1Filter = @import("z1_filter.zig");
pub const fold = @import("fold.zig");
pub const Complex = @import("complex.zig");
pub const Sub = @import("sub.zig");
pub const Lpg = @import("lpg.zig");
pub const Modal = @import("modal.zig");
pub const Strand = @import("strand.zig");
pub const Pipe = @import("pipe.zig");
pub const Macro = @import("macro.zig");
pub const Slope = @import("slope.zig");
pub const Uncertainty = @import("uncertainty.zig");
test {
    _ = math;
    _ = @import("tests.zig");
    _ = @import("spectre_tests.zig");
    _ = @import("voice_tests.zig");
    _ = @import("z1_tests.zig");
    _ = @import("own_tests.zig");
    _ = @import("gem_tests.zig");
    _ = @import("west_tests.zig");
    _ = @import("modal_tests.zig");
    _ = @import("blown_tests.zig");
    _ = @import("macro_tests.zig");
}
