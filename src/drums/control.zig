//! One knob of a drum synth.
const Control = @This();
/// The field of the synth's `Parameters` that it sets, and which one of them
/// if the field is an array.
field: []const u8,
index: ?usize = null,
name: []const u8,
min: i32 = 0,
max: i32 = 100,
initial: i32,
/// The knob counts in this fraction of what the synth expects.
per: i32 = 100,
/// Decimals to show.
digits: u2 = 0,
labels: ?[]const []const u8 = null,
/// Equal ratios take equal turns of the knob.
log: bool = false,
hidden: bool = false,

/// In percent.
pub fn share(field: []const u8, name: []const u8, initial: i32) Control {
    return .{ .field = field, .name = name, .initial = initial };
}
