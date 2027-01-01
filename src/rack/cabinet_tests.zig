//! Play the modular cabinets through the same MIDI, rack and project paths as a user.
const std = @import("std");
const voice = @import("../app/voice.zig");
const Project = @import("../app/project.zig");
const Session = @import("../app/session.zig");
const Ui = @import("../app/ui.zig");
const Test = @import("../app/ui/tests.zig").Test;
const Pair = @import("signal.zig").Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const rate = 24000;

test "cabinet folder closes and double clicking a search result replaces the instrument" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.low = false;
    t.ui.screen.resize(1200, 900);
    const folder = Ui.Action{ .fold = .{ .shelf = .cabinets } };
    const lead = Ui.Action{ .pick = .{ .item = .{ .ready = .pleiades } } };
    try t.gone(lead);
    try t.click(folder);
    for (voice.cabinets) |key| _ = try t.spot(.{ .pick = .{ .item = .{ .ready = key } } });
    try t.click(folder);
    try t.gone(lead);
    try t.click(.search);
    t.type_("cabinets 921a");
    try t.press(lead, 2);
    try equal(.pleiades, t.s.strip().made.?.ready);
}

test "cabinet searches separate the three ARP and five Moog instruments" {
    try std.testing.expectEqualSlices(voice.Ready, &.{ .enceladus, .miranda, .nereid, .pleiades, .rigel, .hyperion, .atlas55, .atlas_six }, voice.cabinets);
    for ([_][]const u8{ "cabinet arp 2600", "cabinet moog" }, 0..) |query, family| {
        const t = try Test.init();
        defer t.deinit();
        t.ui.low = false;
        t.ui.screen.resize(1200, 900);
        try t.click(.search);
        t.type_(query);
        for (voice.cabinets, 0..) |key, i| {
            errdefer std.debug.print("{s}: {t}\n", .{ query, key });
            const item = Ui.Action{ .pick = .{ .item = .{ .ready = key } } };
            if (@as(usize, @intFromBool(i >= 3)) == family) {
                _ = try t.spot(item);
            } else try t.gone(item);
        }
    }
}

fn blank() !*Session {
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    return s;
}

/// instrument walks upstream from the channel. A loose module won't be in that list.
fn check(s: *Session, i: usize, key: voice.Ready) !void {
    const recipe = voice.about(key).patch;
    var room: [Session.longest]u32 = undefined;
    const ids = s.instrument(i, &room);
    try equal(key, s.strips.items[i].made.?.ready);
    try equal(recipe.parts.len, ids.len);
    for (ids, recipe.parts) |id, part| {
        const m = s.patch.find(id).?;
        try equal(part.kind, m.kind);
        for (part.set, 0..) |setting, j| {
            const name, const value = setting;
            errdefer std.debug.print("{t} {s}\n", .{ part.kind, name });
            for (part.set[0..j]) |prior| try expect(!std.mem.eql(u8, prior[0], name));
            for (m.about.params, 0..) |p, k| {
                if (!std.mem.eql(u8, p.name, name)) continue;
                try equal(value, m.get(k));
                break;
            } else return error.UnknownSetting;
        }
    }
    for (recipe.cables) |wire| {
        const from = s.patch.find(ids[wire[0]]).?;
        const to = s.patch.find(ids[wire[2]]).?;
        for (s.patch.cables.items) |c| {
            if (c.muted or c.from != from.id or c.to != to.id) continue;
            if (!std.mem.eql(u8, from.about.out[c.output].name, wire[1])) continue;
            if (std.mem.eql(u8, to.about.in[c.input].name, wire[3])) break;
        } else return error.MissingCable;
    }
}

// Regenerate the playable example with
// SYMBIOSIS_WRITE_CABINETS=1 zig build test-app -- 'cabinet showcase'
test "cabinet showcase recalls eight empty clips and every connected module and setting" {
    const s = try blank();
    defer s.destroy();
    // Short enough for all eight titles to fit in the default grid columns.
    const names = [_][]const u8{ "Brass", "Ring reed", "Tidal pad", "Three ranks", "FM tines", "Reed choir", "Atlas 55", "Atlas Six" };
    for (voice.cabinets, names) |key, title| {
        const i = try s.addTrack(.midi);
        _ = try s.load(i, .{ .ready = key }, null);
        try s.newClip(.{ .strip = i, .scene = 0 });
        s.opened().?.name = .from(title);
    }
    s.pick(0);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const recalled = try Project.read(alloc, 48000, text);
    defer recalled.destroy();
    try equal(voice.cabinets.len, recalled.strips.items.len);
    for (voice.cabinets, 0..) |key, i| {
        errdefer std.debug.print("{t}\n", .{key});
        try check(s, i, key);
        try check(recalled, i, key);
        const clip = &recalled.strips.items[i].clips[0].?.body.notes.clip;
        try equal(0, clip.notes().len);
        try expect(!clip.sequencer);
    }
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_CABINETS") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Docs/Cabinets.symbiosis", text);
}

fn peak(audio: []const Pair) !f32 {
    var result: f32 = 0;
    for (audio) |frame| {
        if (!std.math.isFinite(frame[0]) or !std.math.isFinite(frame[1])) return error.NonFiniteSample;
        result = @max(result, @reduce(.Max, @abs(frame)));
    }
    return result;
}

fn play(s: *Session, velocity: u7, wheel: bool, out: []Pair) !void {
    if (wheel) try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = 1, .value = 1 } }));
    try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = velocity }));
    s.engine.render(out);
    const level = try peak(out);
    errdefer std.debug.print("peak {d}\n", .{level});
    try expect(level > 0.001 and level < 0.95);
}

fn differs(a: []const Pair, b: []const Pair) bool {
    var energy: f32 = 0;
    var difference: f32 = 0;
    for (a, b) |x, y| {
        energy += @reduce(.Add, x * x);
        difference += @reduce(.Add, (x - y) * (x - y));
    }
    return difference > 0.0001 * energy;
}

test "cabinet voices are distinct, recall exactly and respond to velocity and the mod wheel" {
    const frames = 8192;
    const bank = try alloc.alloc([frames]Pair, voice.cabinets.len);
    defer alloc.free(bank);
    const heard = try alloc.alloc(Pair, frames);
    defer alloc.free(heard);
    for (voice.cabinets, bank, 0..) |key, *reference, i| {
        errdefer std.debug.print("{t}\n", .{key});
        const s = try blank();
        defer s.destroy();
        _ = try s.addTrack(.midi);
        _ = try s.load(0, .{ .ready = key }, null);
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try play(s, 110, false, reference);
        for (bank[0..i], 0..) |*other, j| {
            errdefer std.debug.print("sounds like {t}\n", .{voice.cabinets[j]});
            try expect(differs(reference, other));
        }
        for (std.enums.values(enum { same, softer, wheel })) |gesture| {
            errdefer std.debug.print("{t}\n", .{gesture});
            const recalled = try Project.read(alloc, rate, text);
            defer recalled.destroy();
            try play(recalled, if (gesture == .softer) 40 else 110, gesture == .wheel, heard);
            switch (gesture) {
                .same => try std.testing.expectEqualSlices(Pair, reference, heard),
                .softer, .wheel => try expect(differs(reference, heard)),
            }
        }
    }
}

test "cabinet instruments leave headroom and let go of every key" {
    const heard = try alloc.alloc(Pair, rate / 2);
    defer alloc.free(heard);
    const chord = [_]u7{ 57, 61, 64, 68 };
    for (voice.cabinets) |key| {
        errdefer std.debug.print("{t}\n", .{key});
        const s = try blank();
        defer s.destroy();
        _ = try s.addTrack(.midi);
        const first = try s.load(0, .{ .ready = key }, null);
        s.engine.render(heard[0..512]);
        try expect(try peak(heard[0..512]) < 0.0001);
        for (chord) |pitch| try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = pitch, .velocity = 110 }));
        s.engine.render(heard);
        const level = try peak(heard);
        errdefer std.debug.print("attack peak {d}\n", .{level});
        try expect(level > 0.01 and level < 0.95);
        try equal(chord.len, first.state.voices.count);
        for (chord) |pitch| try expect(s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = pitch }));
        // Check both the allocator and the signal. A VCA stuck open would pass the first check.
        s.engine.render(heard);
        try equal(0, first.state.voices.count);
        for (first.state.voices.list) |card| try expect(card.note == null);
        for (0..12) |_| {
            if (try peak(heard) < 0.0001) break;
            s.engine.render(heard);
        } else return error.SoundingAfterRelease;
    }
}

test "cabinet patches leave headroom under full velocity and full wheel" {
    const heard = try alloc.alloc(Pair, rate);
    defer alloc.free(heard);
    for (voice.cabinets) |key| {
        const s = try blank();
        defer s.destroy();
        _ = try s.addTrack(.midi);
        _ = try s.load(0, .{ .ready = key }, null);
        try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = 1, .value = 1 } }));
        for ([_]u7{ 48, 52, 55, 59, 62, 64, 68, 72 }) |pitch| {
            try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = pitch, .velocity = 127 }));
        }
        s.engine.render(heard);
        const level = try peak(heard);
        errdefer std.debug.print("{t} peak {d}\n", .{ key, level });
        try expect(level > 0.01 and level < 0.95);
    }
}

test "cabinet zones take the first layer on a blank MIDI track and a new one after clearing the last" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    const chord = try s.load(i, .{ .kind = .chord }, null);
    const zones = try s.divide(i);
    const id = zones.id;
    try equal(zones, s.zonesOf(i));
    try equal(zones, try s.divide(i));
    _ = try s.layer(i, 0, .{ .ready = .rigel });
    try equal(.moog921, s.heardBy(id, 0).?.kind);
    try s.unlayer(i, 0);
    try equal(zones, s.zonesOf(i));
    try equal(null, s.heardBy(id, 0));
    _ = try s.layer(i, 1, .{ .ready = .miranda });
    try equal(.discrete_vco, s.heardBy(id, 1).?.kind);
    try s.unlayer(i, 1);
    _ = try s.load(i, .{ .ready = .enceladus }, null);
    try equal(null, s.patch.find(id));
    try equal(i, s.chainOf(chord.id));
    try check(s, i, .enceladus);
}

test "Atlas 55 starter opens as a fully patched instrument" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .atlas55 }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Atlas 55");
    s.pick(i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const recalled = try Project.read(alloc, 48000, text);
    defer recalled.destroy();
    try check(recalled, i, .atlas55);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_ATLAS") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "CL1/Atlas 55.symbiosis", text);
}

test "Atlas Six starter opens as a fully patched instrument" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .atlas_six }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Atlas Six");
    s.pick(i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const recalled = try Project.read(alloc, 48000, text);
    defer recalled.destroy();
    try check(recalled, i, .atlas_six);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_ATLAS_SIX") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "CL1/Atlas Six.symbiosis", text);
}

test "R Series six mono racks reopen with their exact circuits and cables" {
    const s = try blank();
    defer s.destroy();
    const names = [_][]const u8{ "Glass", "Wire", "Reed", "Weight", "Ember", "Flick" };
    for (voice.r_series, names) |key, title| {
        const i = try s.addTrack(.midi);
        _ = try s.load(i, .{ .ready = key }, null);
        try s.newClip(.{ .strip = i, .scene = 0 });
        s.opened().?.name = .from(title);
    }
    s.pick(1);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    for (voice.r_series, 0..) |key, i| try check(copy, i, key);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_R_SERIES") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "CL1/R Series.symbiosis", text);
}

test "R Series sounds differ and recall, then the VCA closes" {
    const frames = 4096;
    const bank = try alloc.alloc([frames]Pair, voice.r_series.len);
    defer alloc.free(bank);
    const heard = try alloc.alloc(Pair, frames);
    defer alloc.free(heard);
    for (voice.r_series, 0..) |key, i| {
        errdefer std.debug.print("{t}\n", .{key});
        const s = try blank();
        defer s.destroy();
        _ = try s.addTrack(.midi);
        _ = try s.load(0, .{ .ready = key }, null);
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const copy = try Project.read(alloc, rate, text);
        defer copy.destroy();
        try play(s, 108, false, &bank[i]);
        try play(copy, 108, false, heard);
        try std.testing.expectEqualSlices(Pair, &bank[i], heard);
        for (bank[0..i]) |*other| try expect(differs(other, heard));
        try expect(s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57 }));
        for (0..32) |_| {
            s.engine.render(heard);
            if (try peak(heard) < 0.0001) break;
        } else return error.StuckVoice;
    }
}
