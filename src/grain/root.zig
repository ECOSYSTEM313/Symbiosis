//! Grain's voice engine, copied from the plug-in at 835ac56 (Apache 2.0, see
//! LICENSE here). One change: `jack_position` lets a cable move the playhead.
pub const Engine = @import("engine.zig");
pub const controls = @import("controls.zig");
pub const project = @import("project.zig");
