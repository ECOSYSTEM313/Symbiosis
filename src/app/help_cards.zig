//! The same four titles drive Help, Find a Command and the app bundle.
const std = @import("std");

pub const Card = enum {
    launch_control_xl,
    sh4d,
    push1,
    apc64,

    pub fn title(self: Card) [:0]const u8 {
        return switch (self) {
            .launch_control_xl => "Launch Control XL Quick Reference",
            .sh4d => "SH-4d Quick Reference",
            .push1 => "Push 1 Quick Reference",
            .apc64 => "APC64 Quick Reference",
        };
    }

    pub fn aliases(self: Card) []const u8 {
        return switch (self) {
            .launch_control_xl => "novation lcxl launchcontrol mixer controller diagram layers pdf",
            .sh4d => "roland sh4d synthesizer midi diagram pdf",
            .push1 => "ableton push1 controller diagram pdf",
            .apc64 => "akai apc 64 controller diagram pdf",
        };
    }
};

pub const all = std.enums.values(Card);
