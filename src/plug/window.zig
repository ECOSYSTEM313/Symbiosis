//! What a plug-in needs of the window system, by the names that the formats have for it.
const os = @import("builtin").os.tag;
const Face = @import("face.zig");
const Core = @import("core.zig");
const native = switch (os) {
    .macos => @import("mac.zig"),
    else => none,
};
pub const available = native != none;
pub const Panes = native.Panes;
pub const Pane = native.Pane;
/// What VST3 and CLAP call the window that the host gives.
pub const vst3 = switch (os) {
    .macos => "NSView",
    .windows => "HWND",
    else => "X11EmbedWindowID",
};
pub const clap = switch (os) {
    .macos => "cocoa",
    .windows => "win32",
    else => "x11",
};
/// How large a window is before it is there.
pub const sizeOf = native.sizeOf;

const none = struct {
    const Panes = struct {
        pub fn open(_: *@This(), _: *Core) !*none.Pane {
            return error.Window;
        }
        pub fn close(_: *@This()) void {}
    };
    const Pane = struct {
        pub fn enter(_: *@This(), _: *anyopaque) void {}
        pub fn size(_: *const @This()) Face.Extent {
            return .{ .w = 0, .h = 0 };
        }
        pub fn resize(_: *const @This(), _: f64, _: f64) void {}
        pub fn show(_: *const @This(), _: bool) void {}
        pub fn close(_: *@This()) void {}
    };
    fn sizeOf(_: *const @import("shelf.zig").Device) Face.Extent {
        return .{ .w = 0, .h = 0 };
    }
};
