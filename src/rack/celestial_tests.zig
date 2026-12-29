//! Exercise the factory patches through the same rack that plays a MIDI keyboard.
const std = @import("std");
const voice = @import("../app/voice.zig");
const Project = @import("../app/project.zig");
const Session = @import("../app/session.zig");
const Pair = @import("signal.zig").Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const rate = 24000;
const strike = 110;

fn load(key: voice.Ready) !*Session {
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    _ = try s.addTrack(.midi);
    _ = try s.load(0, .{ .ready = key }, null);
    return s;
}

test "celestial instruments load every part in the signal path without clamping or overwriting settings" {
    for (voice.celestial) |key| {
        const about = voice.about(key);
        errdefer std.debug.print("{s}\n", .{about.name});
        try expect(std.mem.find(u8, about.words, "celestial") != null);
        const s = try load(key);
        defer s.destroy();
        var room: [Session.longest]u32 = undefined;
        const parts = s.instrument(0, &room);
        try equal(about.patch.parts.len, parts.len);
        for (parts, about.patch.parts) |id, part| {
            const m = s.patch.find(id).?;
            try equal(part.kind, m.kind);
            for (part.set, 0..) |setting, i| {
                const name, const value = setting;
                errdefer std.debug.print("{t} {s}\n", .{ part.kind, name });
                for (part.set[0..i]) |prior| try expect(!std.mem.eql(u8, prior[0], name));
                for (m.about.params, 0..) |p, j| {
                    if (!std.mem.eql(u8, p.name, name)) continue;
                    try equal(value, m.get(j));
                    break;
                } else return error.UnknownSetting;
            }
        }
    }
}

fn note(s: *Session, velocity: u7, wheel: bool, out: []Pair) !void {
    if (wheel) try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = 1, .value = 1 } }));
    try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = velocity }));
    s.engine.render(out);
}

/// Compare the actual sound, so a cable leading to an inactive input fails too.
fn differs(a: []const Pair, b: []const Pair) bool {
    var energy: f32 = 0;
    var difference: f32 = 0;
    for (a, b) |x, y| {
        energy += @reduce(.Add, x * x);
        difference += @reduce(.Add, (x - y) * (x - y));
    }
    return energy > 0 and difference > 0.0001 * energy;
}

test "celestial instruments sound distinct, recall exactly and respond to velocity and the mod wheel" {
    const frames = 8192;
    const bank = try alloc.alloc([frames]Pair, voice.celestial.len);
    defer alloc.free(bank);
    const heard = try alloc.alloc(Pair, frames);
    defer alloc.free(heard);
    for (voice.celestial, bank, 0..) |key, *reference, i| {
        errdefer std.debug.print("{t}\n", .{key});
        const s = try load(key);
        defer s.destroy();
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try note(s, strike, false, reference);
        for (bank[0..i], 0..) |*other, j| {
            errdefer std.debug.print("sounds like {t}\n", .{voice.celestial[j]});
            try expect(differs(reference, other));
        }
        for (std.enums.values(enum { same, softer, wheel })) |gesture| {
            const recalled = try Project.read(alloc, rate, text);
            defer recalled.destroy();
            try note(recalled, if (gesture == .softer) 40 else strike, gesture == .wheel, heard);
            errdefer std.debug.print("{t}\n", .{gesture});
            switch (gesture) {
                .same => try std.testing.expectEqualSlices(Pair, reference, heard),
                .softer, .wheel => try expect(differs(reference, heard)),
            }
        }
    }
}

test "celestial instruments leave headroom on a four-note attack" {
    const heard = try alloc.alloc(Pair, rate / 2);
    defer alloc.free(heard);
    for (voice.celestial) |key| {
        const s = try load(key);
        defer s.destroy();
        for ([_]u7{ 57, 61, 64, 68 }) |pitch| {
            try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = pitch, .velocity = strike }));
        }
        s.engine.render(heard);
        var peak: f32 = 0;
        for (heard) |frame| peak = @max(peak, @reduce(.Max, @abs(frame)));
        errdefer std.debug.print("{t} peak {d}\n", .{ key, peak });
        try expect(peak > 0.01 and peak < 0.95);
    }
}
