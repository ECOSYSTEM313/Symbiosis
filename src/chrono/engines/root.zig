pub const composition = @import("composer.zig");
pub const presets = @import("presets.zig");
pub const project = @import("project.zig");
pub const timeline = @import("timeline.zig");
pub const navigation = @import("navigation.zig");
pub const playback = @import("playback.zig");
pub const exchange = @import("exchange.zig");
pub const study = @import("study.zig");
pub const torus = @import("torus/torus.zig");
pub const harmony = @import("harmony/harmony.zig");
pub const harmony_catalog = @import("harmony/catalog.zig");
pub const melodic_catalog = @import("melody/catalog.zig");
pub const bass_catalog = @import("bass/bass_patterns.zig");
pub const rhythm_catalog = @import("rhythm/catalog.zig");
pub const orchestration_catalog = @import("polyphony/catalog.zig");
pub const counterpoint = @import("polyphony/counterpoint.zig");
pub const classical = @import("melody/engine.zig");
pub const melodies = @import("melody/catalog.zig").all;
pub const bass = @import("bass/bass_engine.zig");
pub const basses = @import("bass/bass_patterns.zig").database;
pub const rhythm = @import("rhythm/rhythm.zig");
pub const drums = @import("rhythm/catalog.zig");
pub const kit = @import("rhythm/kit_engine.zig");
pub const chords = @import("harmony/catalog.zig");
pub const voicing = @import("harmony/voicing.zig");

pub const orchestration = @import("polyphony/orchestration.zig");
pub const imitation = @import("polyphony/imitation.zig");
pub const motifs = @import("polyphony/motifs.zig").catalog;
test {
    _ = @import("tests.zig");
}
