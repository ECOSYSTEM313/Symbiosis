//! SynQ: programs on one network share a tempo and a beat, and play and stop together
//! if they like, without a leader. This folder needs nothing but the standard library
//! and libc, and nothing in it knows of Symbiosis. See README.md beside this file.
pub const Session = @import("session.zig");
pub const Clock = @import("clock.zig");
pub const net = @import("net.zig");
test {
    _ = Session;
    _ = Clock;
}
