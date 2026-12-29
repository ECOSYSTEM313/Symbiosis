//! Grain's voice engine, copied from the plug-in at 835ac56 (Apache 2.0, see
//! LICENSE here). Two changes: `jack_position` lets a cable move the
//! playhead, and `bend` moves the pitch of the grains to come.
pub const Engine = @import("engine.zig");
pub const controls = @import("controls.zig");
pub const project = @import("project.zig");

test {
    _ = Engine;
}
