//! Test-only entry point for comparing the Zig router with Scalar.
const Router = @import("router").Router;
var router = Router{};

export fn sym_test_take(packet: ?*const [4]u8, cv: f32, gate: c_int, hz: *f32, velocity: *f32) u32 {
    if (packet) |bytes| {
        router.usb(bytes.*);
    } else if (gate < 0) {
        router.disconnect();
    } else {
        router.setCv(cv, gate != 0);
    }
    const n = router.take();
    hz.* = n.hz;
    velocity.* = n.velocity;
    return @as(u32, @intFromBool(n.on)) | (@as(u32, @intFromBool(n.retrigger)) << 1);
}
