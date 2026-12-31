//! Controllers and other computers beside this one. Over Bluetooth LE, notes and knobs
//! are ordinary MIDI, and what MIDI has no words for goes through a service of our own.
//! Over Ethernet and Wi-Fi the same messages travel, and the clock of the song with
//! them. See Docs/NEARBY.md.
pub const wire = @import("wire.zig");
pub const Host = @import("host.zig");
pub const Device = @import("device.zig");
pub const midi = @import("midi.zig");
pub const lan = @import("lan.zig");
pub const Clock = @import("clock.zig");
pub const Network = @import("network.zig");
pub const Station = @import("station.zig");
pub const Seal = @import("seal.zig");
pub const Finder = @import("finder.zig");
pub const Jam = @import("jam.zig");
test {
    _ = @import("tests.zig");
    _ = Seal;
    _ = @import("network_tests.zig");
    _ = @import("station_tests.zig");
    _ = Jam;
    _ = Clock;
    _ = @import("kit.zig");
}
