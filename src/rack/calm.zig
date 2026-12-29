//! Numbers that are too small to be heard, but take the processor many times as long as
//! others. Filters and echoes that die away end in them. While somebody holds this, they
//! are zero on this thread.
const cpu = @import("builtin").cpu;
/// A small ARM processor may come without the part for fractions.
const arch = if (cpu.arch == .arm and !@import("std").Target.arm.featureSetHas(cpu.features, .vfp2)) .other else cpu.arch;
const Calm = @This();
was: usize,

/// The bit of an ARM processor for that, and those of an Intel processor for what goes in
/// and what comes out.
const bits: usize = switch (arch) {
    .aarch64, .arm => 1 << 24,
    .x86_64 => 1 << 15 | 1 << 6,
    else => 0,
};
fn read() usize {
    switch (arch) {
        .aarch64 => return asm volatile ("mrs %[x], fpcr"
            : [x] "=r" (-> usize),
        ),
        .arm => return asm volatile ("vmrs %[x], fpscr"
            : [x] "=r" (-> usize),
        ),
        .x86_64 => {
            var x: u32 = 0;
            asm volatile ("stmxcsr %[x]"
                : [x] "=m" (x),
            );
            return x;
        },
        else => return 0,
    }
}
fn write(x: usize) void {
    switch (arch) {
        .aarch64 => asm volatile ("msr fpcr, %[x]"
            :
            : [x] "r" (x),
        ),
        .arm => asm volatile ("vmsr fpscr, %[x]"
            :
            : [x] "r" (x),
        ),
        .x86_64 => {
            const y: u32 = @intCast(x);
            asm volatile ("ldmxcsr %[y]"
                :
                : [y] "m" (y),
            );
        },
        else => {},
    }
}
pub fn hold() Calm {
    const was = read();
    if (was & bits != bits) write(was | bits);
    return .{ .was = was };
}
/// The thread may belong to somebody else, who gets it back as it was.
pub fn drop(c: Calm) void {
    if (c.was & bits != bits) write(c.was);
}

test "numbers that are too small become zero while it is held, and not after that" {
    const std = @import("std");
    var small: f32 = 1e-38;
    const p: *volatile f32 = &small;
    const c = Calm.hold();
    const held = p.* * 0.01;
    std.mem.doNotOptimizeAway(held);
    const zero = held == 0;
    c.drop();
    const after = p.* * 0.01;
    std.mem.doNotOptimizeAway(after);
    try std.testing.expect(bits == 0 or zero);
    try std.testing.expect(after != 0);
}
