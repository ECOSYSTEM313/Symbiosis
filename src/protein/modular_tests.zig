//! Shared modular blocks through the visual sheet, compiler and renderer.
const std = @import("std");
const blocks = @import("blocks.zig");
const Program = @import("code.zig");
const Sheet = @import("sheet.zig");
const Run = @import("run.zig");
const both = Run.both;
const testing = std.testing;
const alloc = testing.allocator;

fn make(text: []const u8) !*Run {
    var f = Program.Fault{};
    errdefer std.debug.print("{s}\n{d}: {s}\n", .{ text, f.line, f.text() });
    return Run.create(alloc, try Program.compile(alloc, text, &f), 48000, 1);
}

fn near(expected: Run.Pair, actual: Run.Pair) !void {
    inline for (0..2) |side| try testing.expectApproxEqAbs(expected[side], actual[side], 0.000002);
}

test "the sheet can add and wire each helper beside an old line with the same name" {
    for ([_]blocks.Op{ .swingphase, .stutter, .polar, .compand, .shiftreg, .spreadcv, .gatedelay }) |op| {
        for (std.enums.values(blocks.Sort)) |sort| try testing.expect(blocks.suits(op, sort));
        var room: [128]u8 = undefined;
        const old = try std.fmt.bufPrint(&room, "protein control X\n{t} = in\nout = {t}\n", .{ op, op });
        const made = try Sheet.add(alloc, old, op, null);
        defer alloc.free(made.text);
        const joined = try Sheet.connect(alloc, made.text, made.name.text(), "out", 0);
        defer alloc.free(joined);
        const r = try make(joined);
        defer r.destroy();
        const box = r.program.boxOf(joined, made.name.text()).?;
        try testing.expect(box.op == op and box.count == blocks.of(op).?.args.len);
        try testing.expect(r.go(0, &.{}, 0, 1));
    }
}

test "swing moves the offbeat and stutter reverses odd repeats on demand" {
    const r = try make(
        \\protein control X
        \\offbeat = swingphase(in)
        \\plain = stutter(mod)
        \\out = stutter(mod, 4, 2, 1)
    );
    defer r.destroy();
    r.input(2)[0] = .{ 0.32875, 0.5 };
    r.input(3)[0] = .{ 0.15625, 0.3125 };
    try testing.expect(r.go(0, &.{}, 0, 1));
    try near(.{ 0.25, 0.5 }, r.registers[r.program.boxes[0].reg][0]);
    try near(.{ 0.25, 0.5 }, r.registers[r.program.boxes[1].reg][0]);
    try near(.{ 0.75, 0.5 }, r.output()[0]);
}

test "polar rounds and bounds the output selector on each side" {
    const r = try make("protein effect X\nout = polar(1, 0, 0.25, mod)");
    defer r.destroy();
    r.input(2)[0] = .{ -10, 0.8 };
    r.input(2)[1] = .{ 2.1, 10 };
    r.input(2)[2] = .{ std.math.nan(f32), std.math.inf(f32) };
    try testing.expect(r.go(0, &.{}, 0, 3));
    try near(.{ 0, 1 }, r.output()[0]);
    try near(.{ 1, 0.25 }, r.output()[1]);
    try near(both(0), r.output()[2]);
}

test "compand decodes both laws and spreadcv offsets the recovered signal" {
    const r = try make(
        \\protein effect X
        \\encoded = compand(in, 0.7, mod)
        \\decoded = compand(encoded, -0.7, mod)
        \\out = spreadcv(decoded)
    );
    defer r.destroy();
    r.input(0)[0] = .{ -0.25, 0.25 };
    r.input(2)[0] = .{ 0, 1 };
    try testing.expect(r.go(0, &.{}, 0, 1));
    const encoded = r.registers[r.program.boxes[0].reg][0];
    try testing.expect(encoded[0] < -0.25 and encoded[1] > 0.25 and encoded[0] != -encoded[1]);
    try near(.{ 0.125, 0.625 }, r.output()[0]);
}

test "shiftreg clocks stereo values once per edge and preserves separate voices" {
    const r = try make("protein control X\nout = shiftreg(in, gate, pitch, 0, mod)");
    defer r.destroy();
    r.input(2)[0] = .{ 1, -1 };
    r.input(2)[1] = both(2);
    r.input(2)[3] = both(3);
    r.input(0)[0] = both(1);
    r.input(0)[1] = both(1);
    r.input(0)[3] = both(1);
    r.input(1)[3] = both(1.6);
    r.input(1)[5] = both(100);
    r.input(0)[5] = both(1);
    r.input(2)[5] = both(-2);
    r.input(3)[5] = both(1);
    try testing.expect(r.go(0, &.{}, 0, 6));
    for (r.output()[0..4]) |value| try near(.{ 1, -1 }, value);
    try near(both(3), r.output()[4]);
    try near(both(-2), r.output()[5]);
    try testing.expect(r.go(1, &.{}, 2, 3));
    try near(both(0), r.output()[2]);
    try testing.expect(r.go(0, &.{}, 2, 3));
    try near(.{ 1, -1 }, r.output()[2]);
}

test "patching shiftreg feedback fills the missing tap and circulates the eighth value" {
    const text = try Sheet.set(alloc, "protein control X\nout = shiftreg(in, gate)", "out", 3, "mod");
    defer alloc.free(text);
    const r = try make(text);
    defer r.destroy();
    for (0..9) |i| r.input(0)[2 * i] = both(1);
    r.input(2)[0] = both(0.75);
    r.input(3)[16] = both(1);
    try testing.expect(r.go(0, &.{}, 0, 17));
    try near(both(0.75), r.output()[0]);
    try near(both(0), r.output()[15]);
    try near(both(0.75), r.output()[16]);
}

test "gatedelay preserves gate width across blocks and rounds to whole frames" {
    const r = try make("protein control X\nout = gatedelay(gate, 1.01)");
    defer r.destroy();
    r.input(0)[30] = .{ 0.5, 0.49 };
    r.input(0)[31] = both(2);
    try testing.expect(r.go(0, &.{}, 0, 32));
    for (r.output()[0..32]) |x| try near(both(0), x);
    @memset(r.input(0), both(0));
    try testing.expect(r.go(1, &.{}, 0, 64));
    for (r.output()) |x| try near(both(0), x);
    try testing.expect(r.go(0, &.{}, 0, 64));
    for (r.output(), 0..) |x, i| try near(switch (i) {
        46 => .{ 1, 0 },
        47 => both(1),
        else => both(0),
    }, x);
}

test "gate time zero is immediate and a negative knob cannot discount other delays" {
    const r = try make("protein control X\nout = gatedelay(gate, 0)");
    defer r.destroy();
    r.input(0)[0] = .{ 0.7, 0.2 };
    try testing.expect(r.go(0, &.{}, 0, 1));
    try near(.{ 1, 0 }, r.output()[0]);
    const too_long =
        \\protein control X
        \\knob early -10000 to -9000 at -9500
        \\first = gatedelay(gate, early)
        \\second = gatedelay(first, 10000)
        \\out = gatedelay(second, 10000)
    ;
    var fault = Program.Fault{};
    try testing.expectError(error.Fault, Program.compile(alloc, too_long, &fault));
    try testing.expect(std.mem.find(u8, fault.text(), "too much memory") != null);
}

fn starter(name: []const u8) !*Run {
    const library = @import("library.zig");
    for (&library.all) |*item| {
        if (std.mem.eql(u8, name, library.nameOf(item.text))) return make(item.text);
    }
    return error.NoStarter;
}

test "Shift R8 Lab accepts two external clock pulses while the transport is stopped" {
    const r = try starter("Shift R8 Lab");
    defer r.destroy();
    // Sync to a sixteenth, read tap one and disable the built-in LFO.
    r.turn(&.{ 0.25, 4, 1, 0, 0, 0, 0, 0 }, 6);
    r.input(0)[1] = both(1);
    r.input(0)[4] = both(1);
    r.input(2)[1] = both(0.35);
    r.input(2)[4] = both(-0.7);
    try testing.expect(r.go(0, &.{}, 0, 6));
    try near(both(0), r.output()[0]);
    try near(both(0.35), r.output()[3]);
    try near(both(-0.7), r.output()[5]);
}

test "Gate Echo D4 Lab gives dry gates and their echoes the same threshold" {
    const r = try starter("Gate Echo D4 Lab");
    defer r.destroy();
    r.turn(&.{ 1, 1, 0.06, 0, 4, 0, 0, 0 }, 64);
    r.input(0)[0] = .{ 0.49, 0.5 };
    try testing.expect(r.go(0, &.{}, 0, 64));
    try near(.{ 0, 1 }, r.output()[0]);
    try near(both(0), r.output()[47]);
    try near(.{ 0, 1 }, r.output()[48]);
}
