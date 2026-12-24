//! The part of Chrono that turns one pattern into notes. Copied from the
//! Chrono plug-in at f63fb3d. Its bank, song, editor and host adapters stay
//! behind, because launching and arranging belong to this application.
pub const music = @import("chrono");
pub const Pattern = @import("pattern.zig");
pub const Stage = @import("stage.zig");
pub const Flavor = @import("flavor.zig");
pub const performance = @import("performance.zig");
/// The rack uses the same definitions to run plug-ins.
pub const clap = @import("clap.zig");
test {
    _ = Pattern;
    _ = Stage;
    _ = Flavor;
    _ = performance;
    _ = @import("generator.zig");
    _ = @import("kit.zig");
    _ = @import("motion.zig");
    _ = @import("nuance.zig");
    _ = @import("score.zig");
}
