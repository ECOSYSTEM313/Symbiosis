//! Parts shared by the circuit bench and rack. SI units at the solver.
const std = @import("std");
pub const diode_caps_nf = [4]f32{ 18, 33, 33, 33 };
pub const accent_nf = 1000; // effective RC model, not a measured component
pub const pulse_nf = 100;
pub const pulse_ohm = 68000;

pub const Origin = enum { nominal, simulated, measured };
const max_ref = 10;
const max_source = 128;

pub const Entry = struct {
    ref: []const u8,
    kind: @import("network.zig").Kind,
    amount: f64, // ohm or nF
    tolerance: u8, // nominal %, for bench sweeps
    source: []const u8 = "",
    origin: Origin = .nominal,
    measured: ?f64 = null, // actual reading in Ω or nF, including fractional values

    pub fn validate(e: Entry) !void {
        if (e.ref.len == 0 or e.ref.len > max_ref or e.source.len > max_source or
            !(e.amount >= 0.001 and e.amount <= 10000000) or e.tolerance >= 100) return error.InvalidPart;
        for (e.ref) |c| if (c < 32 or c > 126) return error.InvalidPart;
        for (e.source) |c| if (c < 32 or c == 127) return error.InvalidPart;
        if (e.origin != .nominal and std.mem.trim(u8, e.source, " ").len == 0) return error.InvalidPart;
        if ((e.origin == .measured) != (e.measured != null)) return error.InvalidPart;
        if (e.measured) |reading| {
            if (!std.math.isFinite(reading) or reading < 0.001 or reading > 10000000) return error.InvalidPart;
        }
    }
};
pub const catalog = [_]Entry{
    .{ .ref = "C18", .kind = .capacitor, .amount = diode_caps_nf[0], .tolerance = 5, .source = "Witch King / diode input" },
    .{ .ref = "Ladder", .kind = .capacitor, .amount = diode_caps_nf[1], .tolerance = 5, .source = "Witch King / upper stages" },
    .{ .ref = "C36", .kind = .capacitor, .amount = accent_nf, .tolerance = 10, .source = "Witch King / accent model" },
    .{ .ref = "Pulse C", .kind = .capacitor, .amount = pulse_nf, .tolerance = 5, .source = "Witch King / AC coupling" },
    .{ .ref = "Pulse R", .kind = .resistor, .amount = pulse_ohm, .tolerance = 1, .source = "Witch King / AC coupling" },
    .{ .ref = "R", .kind = .resistor, .amount = 10000, .tolerance = 1, .source = "General / metal film" },
    .{ .ref = "C", .kind = .capacitor, .amount = 10, .tolerance = 5, .source = "General / film" },
};
/// Exact decay multiplier for a first-order RC cell, at a constant input.
pub fn retention(ohms: f64, nf: f64, rate: f64) f64 {
    return @exp(-1e9 / (ohms * nf * rate));
}

/// A saved schematic carries a private copy of every custom part definition.
/// Editing a library cannot change earlier designs.
pub const Stock = struct {
    name: [max_ref]u8 = @splat(0),
    source: [max_source]u8 = @splat(0),
    amount: f64,
    tolerance: u8,
    kind: @import("network.zig").Kind,
    origin: Origin = .nominal,
    measured: ?f64 = null,

    pub fn capture(e: Entry) !Stock {
        try e.validate();
        var v = Stock{
            .amount = e.amount,
            .kind = e.kind,
            .tolerance = e.tolerance,
            .origin = e.origin,
            .measured = e.measured,
        };
        @memcpy(v.name[0..e.ref.len], e.ref);
        @memcpy(v.source[0..e.source.len], e.source);
        return v;
    }
    pub fn entry(v: *const Stock) Entry {
        return .{
            .ref = std.mem.sliceTo(&v.name, 0),
            .source = std.mem.sliceTo(&v.source, 0),
            .amount = v.amount,
            .kind = v.kind,
            .tolerance = v.tolerance,
            .origin = v.origin,
            .measured = v.measured,
        };
    }
    pub fn jsonParse(a: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Stock {
        const e = try std.json.innerParse(Entry, a, source, options);
        return capture(e) catch return error.UnexpectedToken;
    }
    pub fn jsonStringify(v: Stock, w: *std.json.Stringify) std.json.Stringify.Error!void {
        try w.write(v.entry());
    }
};

test "stock imports legacy nominal entries and retains simulation and measurement provenance" {
    const a = std.testing.allocator;
    const fixture =
        \\[
        \\ {"ref":"R","kind":"resistor","amount":10000,"tolerance":1,"source":"Legacy library"},
        \\ {"ref":"Rsim","kind":"resistor","amount":68000,"tolerance":1,"source":"Synthetic RC model","origin":"simulated"},
        \\ {"ref":"Ctest","kind":"capacitor","amount":100,"tolerance":5,"source":"Synthetic parser fixture","origin":"measured","measured":97.123456789}
        \\]
    ;
    const parsed = try std.json.parseFromSlice([]Stock, a, fixture, .{});
    defer parsed.deinit();
    const list = parsed.value;
    try std.testing.expectEqual(Origin.nominal, list[0].entry().origin);
    try std.testing.expectEqual(null, list[0].measured);
    try std.testing.expectEqual(Origin.simulated, list[1].origin);
    try std.testing.expectEqualStrings("Synthetic RC model", list[1].entry().source);
    try std.testing.expectEqual(Origin.measured, list[2].origin);
    try std.testing.expectEqual(97.123456789, list[2].entry().measured.?);
    const data = try std.json.Stringify.valueAlloc(a, list, .{});
    defer a.free(data);
    const decoded = try std.json.parseFromSlice([]Stock, a, data, .{});
    defer decoded.deinit();
    try std.testing.expectEqualDeep(list, decoded.value);
}

test "stock rejects unsupported provenance and invalid readings" {
    var e: Entry = .{ .ref = "R1", .kind = .resistor, .amount = 10, .tolerance = 1 };
    _ = try Stock.capture(e);
    e.origin = .simulated;
    try std.testing.expectError(error.InvalidPart, Stock.capture(e));
    e.source = "   ";
    try std.testing.expectError(error.InvalidPart, Stock.capture(e));
    e.origin = .measured;
    e.measured = 9.95;
    try std.testing.expectError(error.InvalidPart, Stock.capture(e));
    e.source = "Synthetic validation fixture";
    for ([_]Origin{ .nominal, .simulated }) |origin| {
        e.origin = origin;
        try std.testing.expectError(error.InvalidPart, Stock.capture(e));
    }
    e.origin = .measured;
    e.measured = null;
    try std.testing.expectError(error.InvalidPart, Stock.capture(e));
    for ([_]f64{ -1, 0, 0.00099, 10000000.1, std.math.nan(f64), std.math.inf(f64) }) |reading| {
        e.measured = reading;
        try std.testing.expectError(error.InvalidPart, Stock.capture(e));
    }
    for ([_]f64{ 0.001, 10000000 }) |reading| {
        e.measured = reading;
        try std.testing.expectEqual(reading, (try Stock.capture(e)).measured.?);
    }
    const invalid =
        \\{"ref":"C3","kind":"capacitor","amount":100,"tolerance":1,"origin":"measured","measured":98.5}
    ;
    try std.testing.expectError(error.UnexpectedToken, std.json.parseFromSlice(Stock, std.testing.allocator, invalid, .{}));
}
