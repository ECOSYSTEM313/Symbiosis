//! Integration test for a host with SDL2. Run with SDL_VIDEODRIVER=dummy.
const std = @import("std");
const Handheld = @import("handheld");
const expect = std.testing.expect;
test "optional SDL path presents pixels and receives events through the SDL2 ABI" {
    var display = try Handheld.open();
    defer display.close();
    const frame = try std.testing.allocator.alloc(u32, display.width * display.height);
    defer std.testing.allocator.free(frame);
    @memset(frame, 0x10121b);
    try display.present(frame);
    try std.testing.expectError(error.WrongPixelCount, display.present(frame[1..]));
    // SDL may enqueue startup/expose events. Drain them before injecting ours.
    while (display.read() != null) {}
    const push = display.lib.lookup(*const fn (*[14]u32) callconv(.c) c_int, "SDL_PushEvent") orelse return error.SDL2Unavailable;
    var key: [14]u32 align(8) = @splat(0);
    key[0] = 0x300; // SDL_KEYDOWN
    key[3] = 1;
    key[4] = 29; // SDL_SCANCODE_Z
    try expect(push(&key) == 1);
    const a = display.read() orelse return error.KeyMissing;
    try expect(a == .key and a.key.code == .a and a.key.pressed);
    key[0] = 0x301; // SDL_KEYUP
    key[3] = 0;
    try expect(push(&key) == 1);
    const b = display.read() orelse display.read() orelse return error.KeyMissing;
    try expect(b == .key and b.key.code == .a and !b.key.pressed);
}
