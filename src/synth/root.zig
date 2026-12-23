//! The sound engines of GLIESE_710, ported from C++ one voice at a time.
//! Polyphony, cables and panels belong to the rack.
pub const math = @import("math.zig");
pub const Analog = @import("analog.zig");
pub const Fm = @import("fm.zig");
pub const Space = @import("space.zig");
pub const Wavetable = @import("wavetable.zig");
pub const Terrain = @import("terrain.zig");
pub const Granular = @import("granular.zig");
pub const String = @import("string.zig");
pub const Filter = @import("filter.zig");
pub const Envelope = @import("envelope.zig");
test {
    _ = math;
    _ = @import("tests.zig");
}
