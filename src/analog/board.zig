//! An editable netlist. Screen coordinates never enter the electrical model.
const std = @import("std");
const network = @import("network.zig");
const parts = @import("parts.zig");
const catalog = parts.catalog;
const Board = @This();
pub const Item = struct {
    model: u8 = 0,
    own: ?parts.Stock = null,

    amount: f64 = 1,
    a: u8 = 1,
    b: u8 = 2,
    // Normalized grid coordinates make the drawing independent of panel size.
    x: u16 = 0,
    y: u16 = 0,

    pub fn make(model: u8, x: u16, y: u16, a: u8, b: u8) Item {
        return .{ .model = model, .amount = catalog[model].amount, .x = x, .y = y, .a = a, .b = b };
    }
    pub fn entry(it: *const Item) parts.Entry {
        if (it.own) |*custom| return custom.entry();
        return catalog[it.model];
    }
    fn validate(it: Item) !void {
        if (it.model >= catalog.len or it.a >= network.node_count or it.b >= network.node_count or it.x > 1000 or it.y > 1000 or !(it.amount >= 0.001 and it.amount <= 10000000)) return error.InvalidPart;
        if (it.own) |*custom| try custom.entry().validate();
    }
    /// Preserve the part's relative offset when trying a different value.
    /// At the original amount the scale is exactly one. Keep the recorded
    /// reading intact so restoring the nominal amount reverses the experiment.
    pub fn effective(it: *const Item) f64 {
        const e = it.entry();
        const trial = it.amount;
        const reading = e.measured orelse return trial;
        return reading * (trial / e.amount);
    }
    pub fn part(it: Item) network.Part {
        const kind = it.entry().kind;
        const value = it.effective();
        return .{ .kind = kind, .a = it.a, .b = it.b, .value = if (kind == .resistor) value else value * 1e-9 };
    }
};
version: u8,
items: [network.max_parts]Item = @splat(.{}),
count: u8 = 0,

pub fn example() Board {
    var b: Board = .{ .version = 1 };
    b.items[0] = .make(3, 220, 350, 1, 2);
    b.items[1] = .make(4, 760, 650, 2, 0);
    b.count = 2;
    return b;
}
pub fn add(b: *Board, it: Item) !void {
    try it.validate();
    if (b.count == b.items.len) return error.BoardFull;
    b.items[b.count] = it;
    b.count += 1;
}
pub fn remove(b: *Board, i: usize) void {
    if (i >= b.count) return;
    b.count -= 1;
    std.mem.copyForwards(Item, b.items[i..b.count], b.items[i + 1 .. b.count + 1]);
    b.items[b.count] = .{};
}
pub fn netlist(b: *const Board, dest: *[network.max_parts]network.Part) []network.Part {
    for (b.items[0..b.count], 0..) |it, i| dest[i] = it.part();
    return dest[0..b.count];
}
pub fn load(alloc: std.mem.Allocator, text: []const u8) !Board {
    const parsed = try std.json.parseFromSlice(Board, alloc, text, .{});
    defer parsed.deinit();
    const b = parsed.value;
    if (b.version != 1 or b.count > b.items.len) return error.InvalidBoard;
    for (b.items[0..b.count]) |it| try it.validate();
    return b;
}
test "circuit board retains net IDs and substitutions, rejects corrupt library indices" {
    const a = std.testing.allocator;
    var b = example();
    try b.add(.make(5, 200, 400, 2, 0));
    b.items[0].amount = 47;
    b.items[0].own = try parts.Stock.capture(.{ .ref = "C5", .kind = .capacitor, .amount = 100, .tolerance = 2, .source = "Filter board / rev A" });
    try std.testing.expectError(error.InvalidPart, parts.Stock.capture(.{ .ref = "R1", .kind = .resistor, .amount = 0, .tolerance = 1, .source = "" }));
    const data = try std.json.Stringify.valueAlloc(a, b, .{});
    defer a.free(data);
    var copy = try load(a, data);
    try std.testing.expectEqualDeep(b, copy);
    var list: [network.max_parts]network.Part = undefined;
    const loaded = try network.response(copy.netlist(&list), 60);
    copy.remove(2);
    try std.testing.expect(loaded.gain < (try network.response(copy.netlist(&list), 60)).gain);
    copy.items[1].model = 255;
    const bad = try std.json.Stringify.valueAlloc(a, copy, .{});
    defer a.free(bad);
    try std.testing.expectError(error.InvalidPart, load(a, bad));
}

test "measured parts keep their readings and scale substitutions across a circuit save" {
    const a = std.testing.allocator;
    var b = example();
    const cap = &b.items[0];
    const resistor = &b.items[1];
    cap.own = try parts.Stock.capture(.{
        .ref = "Ctest",
        .kind = .capacitor,
        .amount = 100,
        .tolerance = 5,
        .origin = .measured,
        .measured = 98.625,
        .source = "Synthetic capacitor fixture",
    });
    resistor.own = try parts.Stock.capture(.{
        .ref = "Rtest",
        .kind = .resistor,
        .amount = 68000,
        .tolerance = 1,
        .origin = .measured,
        .measured = 67927.75,
        .source = "Synthetic resistor fixture",
    });
    try std.testing.expectEqual(98.625, cap.effective());
    try std.testing.expectEqual(67927.75, resistor.part().value);
    var list: [network.max_parts]network.Part = undefined;
    const corner = 1 / (@as(f64, 98.625e-9) * 67927.75 * std.math.tau);
    const response = try network.response(b.netlist(&list), corner);
    try std.testing.expectApproxEqAbs(@sqrt(0.5), response.gain, 1e-12);
    cap.amount = 47;
    resistor.amount = 34000;
    const data = try std.json.Stringify.valueAlloc(a, b, .{});
    defer a.free(data);
    var copy = try load(a, data);
    try std.testing.expectEqualDeep(b, copy);
    try std.testing.expectEqual(parts.Origin.measured, copy.items[0].entry().origin);
    try std.testing.expectEqual(98.625, copy.items[0].entry().measured.?);
    try std.testing.expectApproxEqAbs(46.35375, copy.items[0].effective(), 1e-12);
    try std.testing.expectApproxEqAbs(46.35375e-9, copy.items[0].part().value, 1e-20);
    try std.testing.expectEqual(33963.875, copy.items[1].part().value);
    copy.items[0].amount = 100;
    try std.testing.expectEqual(98.625, copy.items[0].effective());
    var bad = copy.items[0];
    bad.own.?.measured = null;
    try std.testing.expectError(error.InvalidPart, copy.add(bad));
}
