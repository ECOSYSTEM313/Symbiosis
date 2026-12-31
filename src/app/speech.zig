//! What VoiceOver is told. The window is one picture to the system, so Symbiosis
//! says itself what has happened and which control is under the pointer.

const std = @import("std");

const Speech = @This();

/// Looks in a row in which a control has to stay the same before it is said, so
/// that a turned knob or a moving pointer does not talk without end.
const rest = 8;

status: u64 = 0,
control: u64 = 0,
said: u64 = 0,
looks: u8 = 0,

/// Takes what the status line and the control show now, each empty if there is
/// nothing. The answer is what should be said, if anything is new.
pub fn next(x: *Speech, status: []const u8, control: []const u8) ?[]const u8 {
    const line = mark(status);
    const under = mark(control);
    if (under != x.control) {
        x.control = under;
        x.looks = 0;
    } else x.looks +|= 1;
    if (line != x.status) {
        x.status = line;
        if (status.len > 0) return status;
    }
    if (control.len == 0 or x.looks < rest or under == x.said) return null;
    x.said = under;
    return control;
}
fn mark(text: []const u8) u64 {
    return std.hash.Wyhash.hash(0, text);
}

test "a status is said at once, and a control once it rests" {
    var x = Speech{};
    try std.testing.expectEqualStrings("Saved", x.next("Saved", "").?);
    try std.testing.expectEqual(null, x.next("Saved", ""));
    for (0..rest) |_| try std.testing.expectEqual(null, x.next("Saved", "Bass, Cutoff, 40"));
    try std.testing.expectEqualStrings("Bass, Cutoff, 40", x.next("Saved", "Bass, Cutoff, 40").?);
    try std.testing.expectEqual(null, x.next("Saved", "Bass, Cutoff, 40"));
    // A knob that turns speaks when it comes to rest.
    for ([_][]const u8{ "41", "42", "43" }) |v| try std.testing.expectEqual(null, x.next("Saved", v));
    for (0..rest - 1) |_| try std.testing.expectEqual(null, x.next("Saved", "43"));
    try std.testing.expectEqualStrings("43", x.next("Saved", "43").?);
}
