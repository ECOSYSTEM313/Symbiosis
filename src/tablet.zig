//! Symbiosis for tablets and phones. `zig build ios`, `zig build android`, and
//! `zig build tablet` for the same thing in a window of a Mac. See Docs/TABLETS.md.
const builtin = @import("builtin");
pub const Tablet = @import("tablet/tablet.zig");
const shell = switch (builtin.os.tag) {
    .ios, .maccatalyst => @import("tablet/ios.zig"),
    .linux => if (builtin.abi.isAndroid()) @import("tablet/android.zig") else struct {},
    else => struct {},
};
comptime {
    if (builtin.os.tag != .macos) _ = @import("elsewhere.zig");
    _ = shell;
}
pub fn main() void {
    if (@hasDecl(shell, "main")) shell.main();
}
test {
    _ = @import("tablet/tests.zig");
    _ = @import("performance/remote.zig");
}
