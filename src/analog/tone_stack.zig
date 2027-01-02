//! Passive three-control guitar tone bridge. The component sets come from
//! the supplied tone-stack sketches. All three expose a variable mid leg.
//! At full mid, the bright profile presents its nominal 10 kΩ return.
//!
//!  1 -- source -- 3 ----- Ctreble ------- 4
//!                 |                       |
//!               slope                   upper
//!                 |                       |
//!                 6                       2 ---- load ---- 0
//!                 |                       |
//!                 |                     lower
//!                 |                       |
//!                 + ------ Cbass -------- 5
//!                 |                       |
//!                 |                     bass
//!                 |                       |
//!                 + ------ Cmid --------- 7 ---- mid ----- 0
//!
//! Signal enters at node 1. Output is the loaded treble wiper at node 2.
//! Send the same netlist to network.response or network.compile.
const std = @import("std");
const network = @import("network.zig");
const Part = network.Part;
const Buffer = [network.max_parts]Part;
const math = std.math;
const contact = 10.0; // Ω remaining at a mechanical stop

pub const Profile = enum { classic, british, bright };
pub const Params = struct {
    profile: Profile = .classic,
    bass: f64 = 0.5,
    mid: f64 = 0.5,
    treble: f64 = 0.5,
};

const Components = struct {
    source: f64,
    slope: f64,
    treble: f64,
    bass: f64,
    mid: f64,
    c_treble: f64,
    c_bass: f64,
    c_mid: f64,
};

fn resistor(a: u8, b: u8, ohms: f64) Part {
    return .{ .kind = .resistor, .a = a, .b = b, .value = ohms };
}
fn capacitor(a: u8, b: u8, farads: f64) Part {
    return .{ .kind = .capacitor, .a = a, .b = b, .value = farads };
}

/// Keep finite contact resistance at the end stops without changing the
/// total resistance of the treble track. Bass approximates an audio taper.
/// Mid and treble use linear travel. The source and following load both
/// participate in the solve, including their interaction with each pot.
pub fn parts(p: Params, buf: *Buffer) ![]const Part {
    for ([_]f64{ p.bass, p.mid, p.treble }) |x| {
        if (!math.isFinite(x) or x < 0 or x > 1) return error.InvalidValue;
    }
    const c: Components = switch (p.profile) {
        .classic => .{
            .source = 38e3,
            .slope = 100e3,
            .treble = 250e3,
            .bass = 250e3,
            .mid = 10e3,
            .c_treble = 250e-12,
            .c_bass = 100e-9,
            .c_mid = 47e-9,
        },
        .british => .{
            .source = 1300,
            .slope = 33e3,
            .treble = 250e3,
            .bass = 1e6,
            .mid = 25e3,
            .c_treble = 470e-12,
            .c_bass = 22e-9,
            .c_mid = 22e-9,
        },
        .bright => .{
            .source = 1500,
            .slope = 100e3,
            .treble = 1e6,
            .bass = 1e6,
            .mid = 10e3,
            .c_treble = 50e-12,
            .c_bass = 22e-9,
            .c_mid = 22e-9,
        },
    };
    const lower = math.clamp(p.treble * c.treble, contact, c.treble - contact);
    buf[0..10].* = .{
        resistor(1, 3, c.source),
        resistor(3, 6, c.slope),
        capacitor(3, 4, c.c_treble),
        capacitor(6, 5, c.c_bass),
        capacitor(6, 7, c.c_mid),
        resistor(4, 2, c.treble - lower),
        resistor(2, 5, lower),
        resistor(5, 7, @max(contact, c.bass * p.bass * p.bass)),
        resistor(7, 0, @max(contact, c.mid * p.mid)),
        resistor(2, 0, 1e6),
    };
    return buf[0..10];
}

test "tone bridge default loaded wiper tracks ngspice AC magnitude and phase" {
    // ngspice 46, AC 1 V at node 1, mag(v(2)) and ph(v(2))*180/pi.
    const reference = [_][3]f64{
        .{ 80, 0.1782439324461394, -24.8320874447465 },
        .{ 500, 0.05677557593729153, 22.24061486553553 },
        .{ 4000, 0.2829670660679755, 26.83788967108891 },
    };
    var buf: Buffer = undefined;
    const list = try parts(.{}, &buf);
    for (reference) |r| {
        const result = try network.response(list, r[0]);
        try std.testing.expectApproxEqAbs(r[1], result.gain, 1e-11);
        try std.testing.expectApproxEqAbs(r[2], result.phase, 1e-9);
    }
}

test "tone bridge all three controls move their bands and the load changes the result" {
    var buf: Buffer = undefined;
    const bass_low = try network.response(try parts(.{ .bass = 0.05 }, &buf), 80);
    const bass_high = try network.response(try parts(.{ .bass = 0.95 }, &buf), 80);
    try std.testing.expect(bass_high.gain > 2 * bass_low.gain);
    const mid_low = try network.response(try parts(.{ .mid = 0 }, &buf), 500);
    const mid_high = try network.response(try parts(.{ .mid = 1 }, &buf), 500);
    try std.testing.expect(mid_high.gain > 1.5 * mid_low.gain);
    const high_low = try network.response(try parts(.{ .profile = .british, .treble = 0.05 }, &buf), 4000);
    const high_high = try network.response(try parts(.{ .profile = .british, .treble = 0.95 }, &buf), 4000);
    // The British bridge measured in ngspice 46 at 5% and 95% travel.
    try std.testing.expectApproxEqAbs(0.3165504415180803, high_low.gain, 1e-11);
    try std.testing.expectApproxEqAbs(0.8515542916733126, high_high.gain, 1e-11);
    const list = try parts(.{}, &buf);
    const loaded = try network.response(list, 1000);
    const unloaded = try network.response(list[0..9], 1000);
    try std.testing.expect(loaded.gain < 0.98 * unloaded.gain);
}

test "tone bridge has finite endpoints and rejects invalid pot positions" {
    var buf: Buffer = undefined;
    const stops = [_]f64{ 0, 1 };
    for (std.enums.values(Profile)) |profile| {
        for (stops) |b| for (stops) |m| for (stops) |t| {
            const list = try parts(.{ .profile = profile, .bass = b, .mid = m, .treble = t }, &buf);
            try std.testing.expectEqual(@as(f64, if (profile == .bright) 1e6 else 250e3), list[5].value + list[6].value);
            for (list) |part| try std.testing.expect(part.value > 0);
            try std.testing.expectEqual(0, (try network.response(list, 0)).gain);
            for ([_]f64{ 20, 80, 500, 4000, 18000 }) |hz| {
                const result = try network.response(list, hz);
                try std.testing.expect(result.gain > 0 and result.gain <= 1);
                try std.testing.expect(math.isFinite(result.phase));
            }
            var circuit = try network.compile(list, 48000);
            for (0..1000) |i| try std.testing.expect(@abs(circuit.tick(if (i < 64) 1 else 0)) <= 1);
        };
    }
    for ([_]f64{ -0.1, 1.1, math.inf(f64), math.nan(f64) }) |bad| {
        try std.testing.expectError(error.InvalidValue, parts(.{ .bass = bad }, &buf));
        try std.testing.expectError(error.InvalidValue, parts(.{ .mid = bad }, &buf));
        try std.testing.expectError(error.InvalidValue, parts(.{ .treble = bad }, &buf));
    }
}

test "tone bridge settled transient agrees with the loaded continuous AC solve" {
    const rate = 48000.0;
    const omega = math.tau / 48.0;
    const mapped = rate * @tan(omega / 2.0) / math.pi;
    var buf: Buffer = undefined;
    for (std.enums.values(Profile)) |profile| {
        const list = try parts(.{ .profile = profile }, &buf);
        const expected = try network.response(list, mapped);
        var circuit = try network.compile(list, rate);
        // At least 0.5 s to settle the low cut before sampling one cycle.
        for (0..24000) |i| _ = circuit.tick(@cos(omega * @as(f64, @floatFromInt(i % 48))));
        var re: f64 = 0;
        var im: f64 = 0;
        for (0..48) |i| {
            const phase = omega * @as(f64, @floatFromInt(i));
            const y = circuit.tick(@cos(phase));
            re += y * @cos(phase) / 24;
            im -= y * @sin(phase) / 24;
        }
        try std.testing.expectApproxEqAbs(expected.gain, @sqrt(re * re + im * im), 1e-9);
        try std.testing.expectApproxEqAbs(expected.phase, math.atan2(im, re) * 180 / math.pi, 1e-7);
    }
}
