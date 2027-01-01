//! Nominal parts shared by the circuit bench and rack. SI units at the solver.
pub const diode_caps_nf = [4]f32{ 18, 33, 33, 33 };
pub const accent_nf = 1000; // effective RC model, not a measured component
pub const pulse_nf = 100;
pub const pulse_ohm = 68000;

pub const Entry = struct {
    ref: []const u8,
    kind: @import("network.zig").Kind,
    amount: u32, // ohm or nF
    tolerance: u8, // nominal %, for bench sweeps
    source: []const u8,
};
pub const catalog = [_]Entry{
    .{ .ref = "C18", .kind = .capacitor, .amount = @intFromFloat(diode_caps_nf[0]), .tolerance = 5, .source = "Dark Lord / diode input" },
    .{ .ref = "Ladder", .kind = .capacitor, .amount = @intFromFloat(diode_caps_nf[1]), .tolerance = 5, .source = "Dark Lord / upper stages" },
    .{ .ref = "C36", .kind = .capacitor, .amount = accent_nf, .tolerance = 10, .source = "Dark Lord / accent model" },
    .{ .ref = "Pulse C", .kind = .capacitor, .amount = pulse_nf, .tolerance = 5, .source = "Dark Lord / AC coupling" },
    .{ .ref = "Pulse R", .kind = .resistor, .amount = pulse_ohm, .tolerance = 1, .source = "Dark Lord / AC coupling" },
    .{ .ref = "R", .kind = .resistor, .amount = 10000, .tolerance = 1, .source = "General / metal film" },
    .{ .ref = "C", .kind = .capacitor, .amount = 10, .tolerance = 5, .source = "General / film" },
};
/// Exact decay multiplier for a first-order RC cell, at a constant input.
pub fn retention(ohms: f64, nf: f64, rate: f64) f64 {
    return @exp(-1e9 / (ohms * nf * rate));
}

const std = @import("std");
/// A saved schematic carries a private copy of every custom part definition.
/// Editing a library cannot change earlier designs.
pub const Stock = struct {
    name: [10]u8 = @splat(0),
    source: [128]u8 = @splat(0),
    amount: u32,
    tolerance: u8,
    kind: @import("network.zig").Kind,

    pub fn capture(e: Entry) !Stock {
        var v = Stock{ .amount = e.amount, .kind = e.kind, .tolerance = e.tolerance };
        if (e.ref.len == 0 or e.ref.len > v.name.len or e.source.len > v.source.len or
            e.amount == 0 or e.amount > 10000000 or e.tolerance >= 100) return error.InvalidPart;
        for (e.ref) |c| if (c < 32 or c > 126) return error.InvalidPart;
        for (e.source) |c| if (c < 32 or c == 127) return error.InvalidPart;
        @memcpy(v.name[0..e.ref.len], e.ref);
        @memcpy(v.source[0..e.source.len], e.source);
        return v;
    }
    pub fn entry(v: *const Stock) Entry {
        return .{ .ref = std.mem.sliceTo(&v.name, 0), .source = std.mem.sliceTo(&v.source, 0), .amount = v.amount, .kind = v.kind, .tolerance = v.tolerance };
    }
    pub fn jsonParse(a: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Stock {
        const e = try std.json.innerParse(Entry, a, source, options);
        return capture(e) catch return error.UnexpectedToken;
    }
    pub fn jsonStringify(v: Stock, w: *std.json.Stringify) std.json.Stringify.Error!void {
        try w.write(v.entry());
    }
};
