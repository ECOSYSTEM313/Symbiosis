//! Play the modular cabinets through the same MIDI, rack and project paths as a user.
const std = @import("std");
const voice = @import("../../app/voice.zig");
const Project = @import("../../app/project.zig");
const Session = @import("../../app/session.zig");
const Ui = @import("../../app/ui.zig");
const Test = @import("../../app/ui/tests.zig").Test;
const Pair = @import("../signal.zig").Pair;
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
    t.type_("cabinets flare");
    try t.press(lead, 2);
    try equal(.pleiades, t.s.strip().made.?.ready);
}

test "cabinet searches separate the three Cardea6 and five Vesta1 instruments" {
    try std.testing.expectEqualSlices(voice.Ready, &.{ .enceladus, .miranda, .nereid, .pleiades, .rigel, .hyperion, .vesta1_brass, .vesta1_orbit }, voice.cabinets);
    for ([_][]const u8{ "cabinet cardea6", "cabinet vesta1" }, 0..) |query, family| {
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
    try equal(.vesta1_vco, s.heardBy(id, 0).?.kind);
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

test "Vesta1 Brass starter opens as a fully patched instrument" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .vesta1_brass }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Vesta1 Brass");
    s.pick(i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const recalled = try Project.read(alloc, 48000, text);
    defer recalled.destroy();
    try check(recalled, i, .vesta1_brass);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_VESTA1_BRASS") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Vesta1/Vesta1 Brass.symbiosis", text);
}

test "Vesta1 Orbit starter opens as a fully patched instrument" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .vesta1_orbit }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Vesta1 Orbit");
    s.pick(i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const recalled = try Project.read(alloc, 48000, text);
    defer recalled.destroy();
    try check(recalled, i, .vesta1_orbit);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_VESTA1_ORBIT") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Vesta1/Vesta1 Orbit.symbiosis", text);
}

test "Pluto1 six mono racks reopen with their exact circuits and cables" {
    const s = try blank();
    defer s.destroy();
    const names = [_][]const u8{ "Glass", "Wire", "Reed", "Weight", "Ember", "Flick" };
    for (voice.pluto1_patches, names) |key, title| {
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
    for (voice.pluto1_patches, 0..) |key, i| try check(copy, i, key);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_PLUTO1") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Pluto1/Pluto1.symbiosis", text);
}

test "Pluto1 sounds differ and recall, then the VCA closes" {
    const frames = 4096;
    const bank = try alloc.alloc([frames]Pair, voice.pluto1_patches.len);
    defer alloc.free(bank);
    const heard = try alloc.alloc(Pair, frames);
    defer alloc.free(heard);
    for (voice.pluto1_patches, 0..) |key, i| {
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

test "Pales3 starter opens as a fully patched instrument" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .pales3 }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Pales3");
    s.pick(i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const recalled = try Project.read(alloc, 48000, text);
    defer recalled.destroy();
    try check(recalled, i, .pales3);
    const heard = try alloc.alloc(Pair, 24000);
    defer alloc.free(heard);
    try play(recalled, 100, false, heard);
    try expect(recalled.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57 }));
    for (0..14) |_| {
        recalled.engine.render(heard);
        if (try peak(heard) < 0.0001) break;
    } else return error.StuckGate;
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_PALES3") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Pales3/Pales3.symbiosis", text);
}

test "Pales3 custom plates provide separate targets for every parameter" {
    const Coast = @import("pales3/panel.zig");
    const t = try Test.init();
    defer t.deinit();
    t.ui.screen.resize(1200, 900);
    t.ui.faceplates = true;
    const track = try t.s.addTrack(.midi);
    _ = try t.s.load(track, .{ .ready = .pales3 }, null);
    var room: [Session.longest]u32 = undefined;
    for (t.s.instrument(track, &room)) |id| {
        const m = t.s.patch.find(id).?;
        errdefer std.debug.print("plate {t}\n", .{m.kind});
        try expect(Coast.active(t.s, m));
        t.ui.count = 0;
        const width = @max(360, Coast.minimum(m.kind));
        Coast.draw(t.ui, t.s, m, 0, 0, width);
        const hits = t.ui.hits[0..t.ui.count];
        for (m.about.params, 0..) |p, index| {
            var count: usize = 0;
            for (hits, 0..) |hit, j| {
                const k = Ui.rack.setting(hit.action) orelse continue;
                if (k.index != index) continue;
                try equal(id, k.id);
                const a = hit.at;
                try expect(a.x >= 0 and a.x + a.w <= width and a.y >= 23 and a.y + a.h <= 263);
                for (hits[0..j]) |prior| try expect(a.cut(prior.at) == null);
                count += 1;
            }
            try equal(@as(usize, if (p.labels == null) 1 else 2), count);
        }
    }
}

test "Pales3 velocity and wheel change a held note repeatably" {
    const a = try alloc.alloc(Pair, 8192);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, 8192);
    defer alloc.free(b);
    for (0..4) |i| {
        const s = try blank();
        defer s.destroy();
        _ = try s.addTrack(.midi);
        _ = try s.load(0, .{ .ready = .pales3 }, null);
        try play(s, if (i == 2) 53 else 115, i == 3, if (i == 0) a else b);
        if (i == 1) try std.testing.expectEqualSlices(Pair, a, b);
        if (i > 1) try expect(differs(a, b));
    }
}

test "Pales3 device presets round trip all nine panels" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .pales3 }, null);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_PALES3") catch |e| switch (e) {
        error.EnvironmentVariableMissing => try alloc.dupe(u8, "0"),
        else => return e,
    };
    defer alloc.free(write);
    var room: [Session.longest]u32 = undefined;
    var count: usize = 0;
    for (s.instrument(i, &room)) |id| {
        const m = s.patch.find(id).?;
        if (m.state != .pacific) continue;
        const preset = try Project.writePreset(alloc, s, id);
        defer alloc.free(preset);
        var settings: [32]i32 = undefined;
        const values = settings[0..m.about.params.len];
        for (values, 0..) |*v, j| v.* = m.nearest(j);
        const changed = try Project.takePreset(alloc, s, id, preset);
        const loaded = s.patch.find(changed).?;
        for (values, 0..) |v, j| try equal(v, loaded.nearest(j));
        count += 1;
        if (std.mem.eql(u8, write, "1")) {
            const file = try std.fmt.allocPrint(alloc, "Rack/Pales3/Presets/{s}.symbiosis-preset", .{loaded.title()});
            defer alloc.free(file);
            try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = file, .data = preset });
        }
    }
    try equal(9, count);
}

const Classic = @import("classic_panel.zig");
fn checkPlate(t: Test, m: *const @import("../module.zig"), skin: Classic.Skin) !void {
    errdefer std.debug.print("classic plate {t} {t}\n", .{ m.kind, skin });
    try equal(skin, Classic.skin(t.s, m).?);
    const w = @divTrunc(Classic.width(m) + 179, 180) * 180;
    t.ui.count = 0;
    Classic.draw(t.ui, t.s, m, skin, 0, 0, w);
    const hits = t.ui.hits[0..t.ui.count];
    for (m.about.params, 0..) |p, index| {
        var count: usize = 0;
        for (hits, 0..) |hit, j| {
            const k = Ui.rack.setting(hit.action) orelse continue;
            if (k.index != index) continue;
            try equal(m.id, k.id);
            const a = hit.at;
            try expect(a.x >= 0 and a.x + a.w <= w and a.y >= 23 and a.y + a.h <= 263 and a.w >= 24 and a.h >= 20);
            for (hits[0..j]) |prior| try expect(a.cut(prior.at) == null);
            count += 1;
        }
        try equal(@as(usize, if (p.labels == null) 1 else 2), count);
    }
}

test "classic plates cover every Pluto1 and Vesta1 control and follow the two model selectors independently" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.screen.resize(1600, 900);
    t.ui.faceplates = true;
    const i = try t.s.addTrack(.midi);
    for ([_]voice.Ready{ .pluto1_glass, .pluto1_wire, .pluto1_reed, .pluto1_weight, .pluto1_ember, .pluto1_flick, .vesta1_brass, .vesta1_orbit, .pleiades, .rigel, .hyperion }, 0..) |key, index| {
        _ = try t.s.load(i, .{ .ready = key }, null);
        const expected: Classic.Skin = if (index < 6) @fromBackingInt(@intCast(index)) else .atlas;
        var room: [Session.longest]u32 = undefined;
        const ids = t.s.instrument(i, &room);
        for (ids) |id| try checkPlate(t, t.s.patch.find(id).?, expected);
        if (index == 0) {
            for (ids) |id| {
                const m = t.s.patch.find(id).?;
                if (m.kind == .pluto1_vco) m.set(0, 4);
                if (m.kind == .pluto1_vcf) m.set(0, 5);
            }
            for (ids) |id| {
                const m = t.s.patch.find(id).?;
                try equal(@as(Classic.Skin, switch (m.kind) {
                    .pluto1_vco => .sh5,
                    .pluto1_vcf => .sh101,
                    else => .system1,
                }), Classic.skin(t.s, m).?);
            }
        }
    }
}

test "classic plates standalone synth and vintage circuits" {
    const Module = @import("../module.zig");
    const t = try Test.init();
    defer t.deinit();
    t.ui.screen.resize(1600, 900);
    for ([_]Module.Kind{ .sh101, .acid_vco, .diode_ladder, .juno_dco, .ir3109, .ladder, .model_d, .geyser }) |kind| {
        const m = try Module.create(alloc, kind, 900, 48000);
        defer m.release();
        try checkPlate(t, m, switch (kind) {
            .sh101 => .sh101,
            .acid_vco, .diode_ladder => .acid,
            .ir3109, .juno_dco => .juno,
            else => .atlas,
        });
    }
}

test "Cardea6 recalls both systems with all routings and releases the voice" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .cardea6 }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Cardea6");
    s.pick(i);
    var room: [Session.longest]u32 = undefined;
    const id = s.instrument(i, &room)[1];
    const core = s.patch.find(id).?;
    try equal(.cardea6, core.kind);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_CARDEA6") catch |e| switch (e) {
        error.EnvironmentVariableMissing => try alloc.dupe(u8, "0"),
        else => return e,
    };
    defer alloc.free(write);
    const a = try alloc.alloc(Pair, 12288);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, 12288);
    defer alloc.free(b);
    for ([_][]const u8{ "Rack/Cardea6/Cardea6 Matrix.symbiosis", "Rack/Cardea6/Cardea6 Wire.symbiosis" }, 0..) |path, k| {
        core.set(0, @intCast(k));
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const read = try Project.read(alloc, 48000, text);
        defer read.destroy();
        try check(read, i, .cardea6);
        const loaded = read.patch.find(read.instrument(i, &room)[1]).?;
        for (0..56) |j| try equal(core.get(j), loaded.get(j));
        const heard = if (k == 0) a else b;
        try play(read, 107, false, heard);
        try expect(read.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57 }));
        const tail = try alloc.alloc(Pair, 24000);
        defer alloc.free(tail);
        for (0..16) |_| {
            read.engine.render(tail);
            if (try peak(tail) < 0.0001) break;
        } else return error.StuckGate;
        if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, path, text);
    }
    try expect(differs(a, b));
}

test "Cardea6 all controls and every matrix point have distinct targets" {
    const plate = @import("cardea6/panel.zig");
    const t = try Test.init();
    defer t.deinit();
    const i = try t.s.addTrack(.midi);
    _ = try t.s.load(i, .{ .ready = .cardea6 }, null);
    var room: [Session.longest]u32 = undefined;
    const m = t.s.patch.find(t.s.instrument(i, &room)[1]).?;
    t.ui.screen.resize(1600, 900);
    for (0..2) |variant| {
        m.set(0, @intCast(variant));
        t.ui.count = 0;
        plate.draw(t.ui, t.s, m, 0, 0, 1440);
        const hits = t.ui.hits[0..t.ui.count];
        var seen: [56]usize = @splat(0);
        for (hits, 0..) |hit, j| {
            const k = Ui.rack.setting(hit.action).?;
            try equal(m.id, k.id);
            const a = hit.at;
            try expect(a.x >= 0 and a.x + a.w <= 1440 and a.y >= 23 and a.y + a.h <= 263);
            for (hits[0..j]) |prior| try expect(a.cut(prior.at) == null);
            if (variant == 0 and k.index >= 44 and k.index < 48) try equal(@as(i32, @intCast(seen[k.index])), m.get(k.index) + hit.action.choice.by);
            seen[k.index] += 1;
        }
        for (m.about.params, 0..) |p, j| try equal(@as(usize, if (variant == 0 and j >= 44 and j < 48) 7 else if (p.labels == null) 1 else 2), seen[j]);
    }
}

test "Cardea6 panel presets recall without changing the spring and keyboard cables" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .cardea6 }, null);
    var room: [Session.longest]u32 = undefined;
    var id = s.instrument(i, &room)[1];
    const original = s.patch.cables.items.len;
    const titles = [_][]const u8{ "Matrix Origin", "Matrix Copper Bell", "Matrix Hollow Choir", "Matrix Switching Yard", "Wire Origin", "Wire Black Lead", "Wire Amber Bass", "Wire Radio Glass" };
    for (titles, 0..) |title, k| {
        errdefer std.debug.print("preset {s}\n", .{title});
        const path = try std.fmt.allocPrint(alloc, "Rack/Cardea6/Presets/Cardea6 {s}.symbiosis-preset", .{title});
        defer alloc.free(path);
        const text = try Project.readText(std.testing.io, alloc, path);
        defer alloc.free(text);
        id = try Project.takePreset(alloc, s, id, text);
        try equal(original, s.patch.cables.items.len);
        const core = s.patch.find(id).?;
        try equal(@as(i32, @intCast(k / 4)), core.get(0));
        const saved = try Project.writePreset(alloc, s, id);
        defer alloc.free(saved);
        try std.testing.expectEqualStrings(text, saved);
    }
}

test "Fons4 recalls every pin and releases the voice" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .fons4 }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Fons4");
    s.pick(i);
    var room: [Session.longest]u32 = undefined;
    const id = s.instrument(i, &room)[1];
    const core = s.patch.find(id).?;
    try equal(.fons4, core.kind);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_FONS4") catch |e| switch (e) {
        error.EnvironmentVariableMissing => try alloc.dupe(u8, "0"),
        else => return e,
    };
    defer alloc.free(write);
    const a = try alloc.alloc(Pair, 12288);
    defer alloc.free(a);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const read = try Project.read(alloc, 48000, text);
    defer read.destroy();
    try check(read, i, .fons4);
    const loaded = read.patch.find(read.instrument(i, &room)[1]).?;
    for (0..80) |j| try equal(core.get(j), loaded.get(j));
    const heard = a;
    try play(read, 107, false, heard);
    try expect(read.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57 }));
    const tail = try alloc.alloc(Pair, 24000);
    defer alloc.free(tail);
    for (0..16) |_| {
        read.engine.render(tail);
        if (try peak(tail) < 0.0001) break;
    } else return error.StuckGate;
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Fons4/Fons4.symbiosis", text);
}

test "Fons4 pinboard covers 256 independent addresses and pin clicks undo" {
    const plate = @import("fons4/panel.zig");
    const board = @import("fons4/dsp.zig");
    const t = try Test.init();
    defer t.deinit();
    const i = try t.s.addTrack(.midi);
    _ = try t.s.load(i, .{ .ready = .fons4 }, null);
    var room: [Session.longest]u32 = undefined;
    const id = t.s.instrument(i, &room)[1];
    const m = t.s.patch.find(id).?;
    t.ui.screen.resize(1600, 900);
    t.ui.count = 0;
    plate.draw(t.ui, t.s, m, 0, 0, 1440);
    const hits = t.ui.hits[0..t.ui.count];
    var seen: [16][16]bool = @splat(@splat(false));
    var controls: [48]bool = @splat(false);
    var stick: [2]i32 = undefined;
    var point: [2]i32 = undefined;
    for (hits, 0..) |hit, j| {
        const a = hit.at;
        try expect(a.x >= 0 and a.x + a.w <= 1440 and a.y >= 23 and a.y + a.h <= 370);
        for (hits[0..j]) |prior| try expect(a.cut(prior.at) == null);
        switch (hit.action) {
            .putney_pin => |p| {
                try expect(!seen[p.row][p.col]);
                seen[p.row][p.col] = true;
                if (p.row == 15 and p.col == 15) point = .{ a.x + 8, a.y + 8 };
            },
            .stick => |p| {
                stick = .{ a.x + a.w - 9, a.y + 9 };
                controls[p.first] = true;
                controls[p.first + 1] = true;
            },
            else => controls[Ui.rack.setting(hit.action).?.index] = true,
        }
    }
    for (seen) |row| for (row) |present| try expect(present);
    for (controls) |present| try expect(present);
    t.ui.down(t.s, stick[0], stick[1], 1);
    t.ui.up(t.s, stick[0], stick[1]);
    try equal(@as(i32, 100), m.get(34));
    try equal(@as(i32, 100), m.get(35));
    t.ui.down(t.s, stick[0], stick[1], 2);
    t.ui.up(t.s, stick[0], stick[1]);
    try equal(@as(i32, 0), m.get(34));
    try equal(@as(i32, 0), m.get(35));
    for (48..80) |k| {
        try expect(m.cvInput(k) == null);
        try expect(!m.moves(k));
    }
    m.set(45, 2);
    try t.s.history.mark(t.s);
    t.ui.down(t.s, point[0], point[1], 1);
    t.ui.up(t.s, point[0], point[1]);
    try equal(@as(u2, 3), board.color(m, 15, 15));
    try equal(@as(u2, 1), board.color(m, 15, 12));
    try t.s.history.mark(t.s);
    try expect(try t.s.history.undo(t.s));
    try equal(@as(u2, 0), board.color(t.s.patch.find(id).?, 15, 15));
}

test "Fons4 panel presets recall without changing the keyboard cables" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .fons4 }, null);
    var room: [Session.longest]u32 = undefined;
    var id = s.instrument(i, &room)[1];
    const original = s.patch.cables.items.len;
    const titles = [_][]const u8{ "Origin", "Shortwave", "Glass Tide", "Relay" };
    for (titles) |title| {
        errdefer std.debug.print("preset {s}\n", .{title});
        const path = try std.fmt.allocPrint(alloc, "Rack/Fons4/Presets/Fons4 {s}.symbiosis-preset", .{title});
        defer alloc.free(path);
        const text = try Project.readText(std.testing.io, alloc, path);
        defer alloc.free(text);
        id = try Project.takePreset(alloc, s, id, text);
        try equal(original, s.patch.cables.items.len);
        const saved = try Project.writePreset(alloc, s, id);
        defer alloc.free(saved);
        try std.testing.expectEqualStrings(text, saved);
    }
}

test "Consus7 recalls the entire modular patch and releases the voice" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .consus7 }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Consus7");
    s.pick(i);
    var room: [Session.longest]u32 = undefined;
    const id = s.instrument(i, &room)[1];
    const core = s.patch.find(id).?;
    try equal(.consus7_stage, core.kind);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_CONSUS7") catch |e| switch (e) {
        error.EnvironmentVariableMissing => try alloc.dupe(u8, "0"),
        else => return e,
    };
    defer alloc.free(write);
    const a = try alloc.alloc(Pair, 12288);
    defer alloc.free(a);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const read = try Project.read(alloc, 48000, text);
    defer read.destroy();
    try check(read, i, .consus7);
    const loaded = read.patch.find(read.instrument(i, &room)[1]).?;
    for (0..34) |j| try equal(core.get(j), loaded.get(j));
    const heard = a;
    try play(read, 107, false, heard);
    try expect(read.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57 }));
    const tail = try alloc.alloc(Pair, 24000);
    defer alloc.free(tail);
    for (0..16) |_| {
        read.engine.render(tail);
        if (try peak(tail) < 0.0001) break;
    } else return error.StuckGate;
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Consus7/Consus7.symbiosis", text);
}

test "Consus7 panel targets cover every control and direct selector" {
    const plate = @import("consus7/panel.zig");
    const t = try Test.init();
    defer t.deinit();
    const i = try t.s.addTrack(.midi);
    _ = try t.s.load(i, .{ .ready = .consus7 }, null);
    var room: [Session.longest]u32 = undefined;
    t.ui.screen.resize(1600, 900);
    for (t.s.instrument(i, &room)[1..]) |id| {
        const m = t.s.patch.find(id).?;
        const w = plate.width(m);
        t.ui.count = 0;
        plate.draw(t.ui, t.s, m, 0, 0, w);
        var seen: [34]usize = @splat(0);
        const hits = t.ui.hits[0..t.ui.count];
        for (hits, 0..) |hit, j| {
            const k = Ui.rack.setting(hit.action).?;
            try equal(m.id, k.id);
            const a = hit.at;
            try expect(a.x >= 0 and a.x + a.w <= w and a.y >= 23 and a.y + a.h <= 268);
            for (hits[0..j]) |prior| try expect(a.cut(prior.at) == null);
            seen[k.index] += 1;
        }
        for (m.about.params, 0..) |p, j| try equal(@as(usize, if (p.labels == null) 1 else if (m.kind == .consus7_stage) 3 else if (m.kind == .consus7_vco and j == 0) 6 else 2), seen[j]);
    }
}

test "Vulcan1 opens fully patched, responds to the wheel and releases six voice lanes" {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = .vulcan1 }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from("Vulcan1");
    s.pick(i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    try check(copy, i, .vulcan1);
    const a = try alloc.alloc(Pair, 32000);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, a.len);
    defer alloc.free(b);
    try play(copy, 110, false, a);
    try play(s, 110, true, b);
    var delta: f32 = 0;
    var stereo: f32 = 0;
    for (a, b) |x, y| {
        delta += @reduce(.Max, @abs(x - y));
        stereo += @abs(x[0] - x[1]);
    }
    try expect(delta > 1 and stereo > 1);
    try expect(copy.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57 }));
    for (0..6) |_| copy.engine.render(a);
    try expect(try peak(a) < 0.0001);
    const write = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WRITE_VULCAN1") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Vulcan1/Vulcan1.symbiosis", text);
}

test "Vulcan1 plates have independent controls and both halves of each switch" {
    const plate = @import("vulcan1/panel.zig");
    const t = try Test.init();
    defer t.deinit();
    t.ui.screen.resize(1280, 800);
    const i = try t.s.addTrack(.midi);
    _ = try t.s.load(i, .{ .ready = .vulcan1 }, null);
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.instrument(i, &room);
    try equal(10, ids.len);
    for (ids[1..]) |id| {
        const m = t.s.patch.find(id).?;
        t.ui.count = 0;
        plate.draw(t.ui, t.s, m, 0, 0, 360);
        var counts: [8]usize = @splat(0);
        const hits = t.ui.hits[0..t.ui.count];
        for (hits, 0..) |hit, j| {
            const key = Ui.rack.setting(hit.action).?;
            try equal(id, key.id);
            try expect(hit.at.x >= 0 and hit.at.x + hit.at.w <= 360 and hit.at.y >= 23 and hit.at.y + hit.at.h <= 260);
            for (hits[0..j]) |other| try expect(other.at.cut(hit.at) == null);
            counts[key.index] += 1;
        }
        for (m.about.params, 0..) |p, j| try equal(@as(usize, if (p.labels == null) 1 else 2), counts[j]);
    }
}
test "Vulcan1 variations play six simultaneous notes at three sample rates" {
    const buf = try alloc.alloc(Pair, 32000);
    defer alloc.free(buf);
    for ([_][]const u8{ "Cinder", "Sea Glass", "Wire Bell", "Fault Line" }, 0..) |title, k| {
        const path = try std.fmt.allocPrint(alloc, "Rack/Vulcan1/Variations/Vulcan1 {s}.symbiosis", .{title});
        defer alloc.free(path);
        const s = try Project.load(std.testing.io, alloc, ([_]f64{ 44100, 48000, 96000, 48000 })[k], path);
        defer s.destroy();
        try equal(voice.Ready.vulcan1, s.strips.items[0].made.?.ready);
        for ([_]u7{ 45, 52, 57, 62, 64, 71 }) |note| try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = note, .velocity = 92 }));
        s.engine.render(buf);
        const max = try peak(buf);
        errdefer std.debug.print("{s} peak {d}\n", .{ title, max });
        try expect(max > 0.001 and max < 1);
    }
}

fn checkStarter(comptime key: voice.Ready, comptime title: []const u8, comptime variable: []const u8) !void {
    const s = try blank();
    defer s.destroy();
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .ready = key }, null);
    try s.newClip(.{ .strip = i, .scene = 0 });
    s.opened().?.name = .from(title);
    s.pick(i);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    try check(copy, i, key);
    const a = try alloc.alloc(Pair, 32000);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, a.len);
    defer alloc.free(b);
    try play(copy, 110, false, a);
    const moved = try Project.read(alloc, 48000, text);
    defer moved.destroy();
    try play(moved, 110, true, b);
    var delta: f32 = 0;
    for (a, b) |x, y| {
        delta += @reduce(.Max, @abs(x - y));
    }
    try expect(delta > 1);
    try expect(copy.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57 }));
    for (0..6) |_| copy.engine.render(a);
    try expect(try peak(a) < 0.0001);
    const write = std.testing.environ.getAlloc(alloc, variable) catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/" ++ (if (comptime std.mem.eql(u8, variable, "WRITE_WITCH_KING")) "Witch King" else if (comptime std.mem.eql(u8, variable, "WRITE_FLY")) "King Fly" else if (comptime std.mem.eql(u8, variable, "WRITE_BODE")) "BODE 21" else title) ++ "/" ++ title ++ ".symbiosis", text);
}

fn checkPanelControls(comptime recipe: voice.Ready, comptime plate: type, comptime of: anytype) !void {
    const t = try Test.init();
    defer t.deinit();
    t.ui.screen.resize(1280, 800);
    const i = try t.s.addTrack(.midi);
    _ = try t.s.load(i, .{ .ready = recipe }, null);
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.instrument(i, &room);
    try equal(voice.about(recipe).patch.parts.len, ids.len);
    for (ids[1..]) |id| {
        const m = t.s.patch.find(id).?;
        if (of(m.kind) == null) continue;
        t.ui.count = 0;
        plate.draw(t.ui, t.s, m, 0, 0, 360);
        var counts: [24]usize = @splat(0);
        const hits = t.ui.hits[0..t.ui.count];
        for (hits, 0..) |hit, j| {
            const key = Ui.rack.setting(hit.action).?;
            try equal(id, key.id);
            try expect(hit.at.x >= 0 and hit.at.x + hit.at.w <= 360 and hit.at.y >= 23 and hit.at.y + hit.at.h <= 260);
            for (hits[0..j]) |other| try expect(other.at.cut(hit.at) == null);
            counts[key.index] += 1;
        }
        for (m.about.params, 0..) |p, j| try equal(@as(usize, if (p.labels == null) 1 else 2), counts[j]);
    }
}

fn checkVariations(key: voice.Ready, title: []const u8, names: [3][]const u8) !void {
    const buf = try alloc.alloc(Pair, 16000);
    defer alloc.free(buf);
    for (names, [_]f64{ 44100, 48000, 96000 }) |name, sr| {
        const path = try std.fmt.allocPrint(alloc, "Rack/{s}/Variations/{s} {s}.symbiosis", .{ title, title, name });
        defer alloc.free(path);
        const s = try Project.load(std.testing.io, alloc, sr, path);
        defer s.destroy();
        try equal(key, s.strips.items[0].made.?.ready);
        for ([_]u7{ 45, 52, 57, 64 }) |pitch| try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = pitch, .velocity = 97 }));
        s.engine.render(buf);
        const level = try peak(buf);
        errdefer std.debug.print("{s} peak {d}\n", .{ name, level });
        try expect(level > 0.001 and level < 1);
    }
}

test "Minerva1 opens fully patched, responds to the wheel and releases the voice lanes" {
    try checkStarter(.minerva1, "Minerva1", "SYMBIOSIS_WRITE_MINERVA1");
}
test "Minerva1 panel controls have independent hit targets" {
    try checkPanelControls(.minerva1, @import("minerva1/panel.zig"), @import("../module.zig").minerva1Of);
}
test "Minerva1 variations play four voices at three rates" {
    try checkVariations(.minerva1, "Minerva1", .{ "Oxide", "Glass Wire", "Slow Current" });
}

test "Romulus1 opens fully patched, responds to the wheel and releases the voice lanes" {
    try checkStarter(.romulus1, "Romulus1", "SYMBIOSIS_WRITE_ROMULUS1");
}
test "Romulus1 panel controls have independent hit targets" {
    try checkPanelControls(.romulus1, @import("romulus1/panel.zig"), @import("../module.zig").romulus1Of);
}
test "Romulus1 string variations play four voices at three rates" {
    try checkVariations(.romulus1_strings, "Romulus1", .{ "Fir", "Bell Metal", "Kiln" });
}
test "Romulus1 analog variations play four voices at three rates" {
    try checkVariations(.romulus1, "Romulus1", .{ "Alloy", "Aperture", "Night Bloom" });
}

test "Romulus1 Strings starter reopens with the two force paths intact" {
    const s = try Project.load(std.testing.io, alloc, 48000, "Rack/Romulus1/Variations/Romulus1 Strings.symbiosis");
    defer s.destroy();
    try check(s, 0, .romulus1_strings);
    const buf = try alloc.alloc(Pair, 12000);
    defer alloc.free(buf);
    try play(s, 97, false, buf);
}

test "Primo1 opens fully patched, responds to the wheel and releases the voice lanes" {
    try checkStarter(.primo1, "Primo1", "SYMBIOSIS_WRITE_PRIMO1");
}
test "Primo1 panel controls have independent hit targets" {
    try checkPanelControls(.primo1, @import("primo1/panel.zig"), @import("../module.zig").primo1Of);
}

test "Apollo1 opens fully patched, responds to the wheel and releases the voice lanes" {
    try checkStarter(.apollo1, "Apollo1", "SYMBIOSIS_WRITE_APOLLO1");
}
test "Apollo1 panel controls have independent hit targets" {
    try checkPanelControls(.apollo1, @import("apollo1/panel.zig"), @import("../module.zig").apollo1Of);
}
test "Primo1 variations play four voices at three rates" {
    try checkVariations(.primo1, "Primo1", .{ "Solder", "Copper Rain", "Moss" });
}
test "Apollo1 variations play four voices at three rates" {
    try checkVariations(.apollo1, "Apollo1", .{ "Sun Dogs", "Parallax", "Blue Hour" });
}

test "Apollo1 key pressure opens only the addressed note" {
    const a = try alloc.alloc(Pair, 8192);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, a.len);
    defer alloc.free(b);
    for ([_]?u7{ null, 58, 57 }) |pitch| {
        const s = try Project.load(std.testing.io, alloc, 48000, "Rack/Apollo1/Apollo1.symbiosis");
        defer s.destroy();
        try play(s, 96, false, b);
        if (pitch) |key| {
            try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = @import("midi").pressure, .pitch = key, .value = 1 } }));
            s.engine.render(b);
            try expect(try peak(b) < 1);
            try equal(key == 57, differs(a, b));
        } else s.engine.render(a);
    }
}

test "Apollo1 eighth voice responds to touch with seven keys held" {
    const a = try alloc.alloc(Pair, 12000);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, a.len);
    defer alloc.free(b);
    for ([_]bool{ false, true }) |press| {
        const s = try Project.load(std.testing.io, alloc, 48000, "Rack/Apollo1/Apollo1.symbiosis");
        defer s.destroy();
        for ([_]u7{ 40, 47, 52, 55, 59, 62, 66, 71 }) |key| {
            try expect(s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = key, .velocity = 99 }));
        }
        s.engine.render(b);
        try expect(try peak(b) < 1);
        if (press) try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = @import("midi").pressure, .pitch = 71, .value = 1 } }));
        const buf = if (press) b else a;
        s.engine.render(buf);
        const level = try peak(buf);
        errdefer std.debug.print("Apollo1 eight-note peak {d}\n", .{level});
        try expect(level > 0.001 and level < 1);
    }
    try expect(differs(a, b));
}

test "King Fly cabinet and four separate mono voices save and release" {
    try checkStarter(.king_fly, "King Fly", "WRITE_FLY");
    try checkStarter(.kf_hornet, "King Fly Hornet", "WRITE_FLY");
    try checkStarter(.kf_house, "King Fly House Fly", "WRITE_FLY");
    try checkStarter(.kf_bee, "King Fly Bee", "WRITE_FLY");
    try checkStarter(.kf_ant, "King Fly Ant", "WRITE_FLY");

    try checkPanelControls(.king_fly, @import("king_fly/panel.zig"), @import("../module.zig").flyOf);
}
test "Daphne EX cabinet plays, modulates, releases and exposes each setting" {
    try checkStarter(.daphne_ex, "Daphne EX", "WRITE_DAPHNE");
    try checkPanelControls(.daphne_ex, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
}
test "Witch King five mono bass voices play, respond to wheel and release" {
    try std.testing.expectEqualStrings("Bass Synth", voice.about(.dark_lord).what);
    const names = [_][]const u8{ "Witch King", "Witch King Velvet", "Witch King Relay", "Witch King Claw", "Witch King Hive" };
    inline for ([_]voice.Ready{ .dark_lord, .dark_velvet, .dark_relay, .dark_claw, .dark_hive }, names) |key, name| {
        try std.testing.expectEqualStrings(name, voice.about(key).name);
        try checkStarter(key, name, "WRITE_WITCH_KING");
        try checkPanelControls(key, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
    }
}
test "BODE 21 cabinets play, respond to the wheel and release" {
    try checkStarter(.bode21, "BODE 21", "WRITE_BODE");
    try checkPanelControls(.bode21, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
    try checkStarter(.bode_choir, "BODE 21 Choir", "WRITE_BODE");
    try checkPanelControls(.bode_choir, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
    try checkStarter(.bode_drift, "BODE 21 Drift", "WRITE_BODE");
    try checkPanelControls(.bode_drift, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
}
fn writeVariable(name: []const u8) []const u8 {
    if (std.mem.startsWith(u8, name, "Witch King")) return "WRITE_WITCH_KING";
    if (std.mem.startsWith(u8, name, "BODE 21")) return "WRITE_BODE";
    if (std.mem.eql(u8, name, "Daphne EX")) return "WRITE_DAPHNE";
    return if (std.mem.eql(u8, name, "Faraday 1X") or std.mem.eql(u8, name, "VIDAR E1")) "WRITE_BENCH" else "WRITE_DIY";
}

test "DIY cabinets play, recall and release" {
    try checkStarter(.digitalis_x, "Digitalis X", "WRITE_DIY");
    try checkStarter(.substation01, "Substation 01", "WRITE_DIY");
    try checkStarter(.scorpio900, "Scorpio 900", "WRITE_DIY");
    try checkPanelControls(.digitalis_x, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
    try checkPanelControls(.substation01, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
    try checkPanelControls(.scorpio900, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
}
test "Faraday 1X and VIDAR E1 cabinets recall, modulate and release" {
    try checkStarter(.faraday1x, "Faraday 1X", "WRITE_BENCH");
    try checkStarter(.vidar_e1, "VIDAR E1", "WRITE_BENCH");
    try checkPanelControls(.faraday1x, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
    try checkPanelControls(.vidar_e1, @import("workbench/panel.zig"), @import("../module.zig").workshopOf);
}

test "BODE, Daphne, DIY, Faraday, VIDAR and Witch King user chains restore wiring and play on fresh tracks" {
    for ([_]voice.Ready{ .faraday1x, .vidar_e1, .digitalis_x, .substation01, .scorpio900, .daphne_ex, .bode21, .bode_choir, .bode_drift, .dark_lord, .dark_velvet, .dark_relay, .dark_claw, .dark_hive }) |key| {
        const s = try blank();
        defer s.destroy();
        const i = try s.addTrack(.midi);
        const device = try s.load(i, .{ .ready = key }, null);
        const bytes = try Project.writeChain(alloc, s, device.id);
        defer alloc.free(bytes);
        const copy = try blank();
        defer copy.destroy();
        const name = voice.about(key).name;
        _ = try Project.takeChain(alloc, copy, bytes, name);
        try check(copy, 0, key);
        const frames = try alloc.alloc(Pair, 15000);
        defer alloc.free(frames);
        try play(copy, 104, false, frames);
        const write = std.testing.environ.getAlloc(alloc, writeVariable(name)) catch |err| switch (err) {
            error.EnvironmentVariableMissing => continue,
            else => return err,
        };
        defer alloc.free(write);
        if (std.mem.eql(u8, write, "1")) {
            var buf: [160]u8 = undefined;
            try Project.save(std.testing.io, alloc, try std.fmt.bufPrint(&buf, "Rack/{s}/{s}.symbiosis-chain", .{ if (std.mem.startsWith(u8, name, "BODE 21")) "BODE 21" else if (std.mem.startsWith(u8, name, "Witch King")) "Witch King" else name, name }), bytes);
        }
    }
}

test "VIDAR slope cycles clock the sampler, hold freezes it and triggered mode idles" {
    const Vidar = @import("vidar_e1/dsp.zig");
    var slopes = Vidar{};
    var steps = Vidar{};
    var pulses: usize = 0;
    var held: f32 = 0;
    for (0..4800) |i| {
        const a = slopes.tick(.ve_slope, .{ 10, 10, 1, 0, 1, 1, 3, 0 }, @splat(0), 48000, .{ false, false });
        try equal(@as(f32, 0), a[1]);
        if (a[2] > 0) pulses += 1;
        const u = steps.tick(.ve_step, .{ 10, 10, 0, 100, 0, 0, 0, 0 }, .{ if (i < 2400) 0.8 else -0.8, a[2], if (i < 2400) 0 else 1, 0, 0 }, 48000, .{ true, true });
        held = u[1];
    }
    try expect(pulses >= 4 and pulses <= 5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.8), held, 0.000001);
}

test "BODE, Daphne, DIY, Faraday and VIDAR extremes remain finite across sample rates" {
    const kit = @import("workbench/dsp.zig");

    for (std.enums.values(kit.Kind)) |k| {
        const spec = kit.describe(k);
        for ([_]f32{ 32000, 44100, 96000 }) |fs| {
            var bank: @import("witch_king/dsp.zig").Bank = .{ .{}, .{} };
            var lane = kit.Lane.init(k, 123, &bank);
            var params: [8]f32 = @splat(0);
            for (spec.params[0..@min(spec.params.len, params.len)], 0..) |p, j| params[j] = @floatFromInt(p.max);
            for (0..2048) |i| {
                const x: [5]f32 = @splat(if (i % 7 < 3) 1 else -1);
                const y = lane.tick(k, params, x, fs, .{ true, true });
                for (y[0..spec.out.len]) |v| try expect(std.math.isFinite(v) and @abs(v) < 32);
            }
        }
    }
}

test "BODE, Daphne, DIY, Faraday and VIDAR premade panels keep internal routes and exposed controls" {
    const Module = @import("../module.zig");
    const Bundle = Session.Bundle;
    // Front-panel order follows the same parameter and socket indices as a loose module.
    const Face = struct { kind: Module.Kind, controls: []const usize, inputs: []const usize };
    const Example = struct { name: []const u8, folder: []const u8, parts: []const Face };
    for ([_]Example{
        .{ .folder = "BODE 21", .name = "Moving Glass", .parts = &.{
            .{ .kind = .b21_shift, .controls = &.{ 0, 1, 3 }, .inputs = &.{ 0, 1 } },
            .{ .kind = .b21_phase, .controls = &.{ 0, 1, 2, 3 }, .inputs = &.{1} },
        } },
        .{ .folder = "BODE 21", .name = "Charge Wheel", .parts = &.{
            .{ .kind = .b21_caps, .controls = &.{ 0, 1, 2, 3 }, .inputs = &.{ 0, 1, 2, 3 } },
            .{ .kind = .b21_shape, .controls = &.{ 0, 1, 2 }, .inputs = &.{1} },
            .{ .kind = .b21_ladder, .controls = &.{ 0, 1, 6 }, .inputs = &.{ 1, 3 } },
        } },
        .{ .folder = "BODE 21", .name = "Formant Loom", .parts = &.{
            .{ .kind = .b21_bank, .controls = &.{ 0, 1, 2, 3, 4, 5 }, .inputs = &.{ 0, 1 } },
            .{ .kind = .b21_voc, .controls = &.{ 1, 2, 3, 4, 6, 7 }, .inputs = &.{ 1, 2, 3 } },
        } },
        .{ .folder = "Daphne EX", .name = "Reel Room", .parts = &.{
            .{ .kind = .de_spring, .controls = &.{ 0, 1, 3 }, .inputs = &.{ 0, 1 } },
            .{ .kind = .de_tape, .controls = &.{ 0, 1, 2, 4, 6, 7 }, .inputs = &.{ 1, 2 } },
        } },
        .{ .folder = "Digitalis X", .name = "Iris Stack", .parts = &.{
            .{ .kind = .dx_sum, .controls = &.{ 0, 1, 3 }, .inputs = &.{ 0, 1, 3 } },
            .{ .kind = .dx_vcf, .controls = &.{ 0, 1, 2, 3 }, .inputs = &.{ 1, 3 } },
        } },
        .{ .folder = "Substation 01", .name = "Copper Sub", .parts = &.{
            .{ .kind = .st_osc, .controls = &.{ 0, 1, 2, 3 }, .inputs = &.{ 0, 1 } },
            .{ .kind = .st_mix, .controls = &.{ 0, 1, 2 }, .inputs = &.{3} },
            .{ .kind = .st_vcf, .controls = &.{ 0, 1, 3 }, .inputs = &.{ 1, 3 } },
        } },
        .{ .folder = "Scorpio 900", .name = "Stellar Cross", .parts = &.{
            .{ .kind = .sc_ring, .controls = &.{ 0, 1, 2 }, .inputs = &.{ 0, 1, 3 } },
            .{ .kind = .sc_multi, .controls = &.{ 0, 1, 2, 3 }, .inputs = &.{ 1, 2 } },
        } },
        .{ .folder = "Faraday 1X", .name = "Vowel Ladder", .parts = &.{
            .{ .kind = .fx_poles, .controls = &.{ 0, 1, 3 }, .inputs = &.{ 0, 1, 2 } },
            .{ .kind = .fx_modes, .controls = &.{ 1, 3, 7 }, .inputs = &.{1} },
        } },
        .{ .folder = "VIDAR E1", .name = "Folded Halo", .parts = &.{
            .{ .kind = .ve_fold, .controls = &.{ 0, 1, 2 }, .inputs = &.{ 0, 2 } },
            .{ .kind = .ve_q, .controls = &.{ 0, 1, 2 }, .inputs = &.{ 1, 3 } },
            .{ .kind = .ve_phase, .controls = &.{ 0, 3 }, .inputs = &.{1} },
        } },
        .{ .folder = "VIDAR E1", .name = "Folded Ramp", .parts = &.{
            .{ .kind = .fx_core, .controls = &.{ 0, 2, 5 }, .inputs = &.{ 0, 1, 2 } },
            .{ .kind = .ve_fold, .controls = &.{ 0, 2 }, .inputs = &.{2} },
            .{ .kind = .fx_poles, .controls = &.{ 0, 1, 3 }, .inputs = &.{1} },
        } },
    }) |example| {
        const s = try blank();
        defer s.destroy();
        var ids: [3]u32 = undefined;
        for (example.parts, 0..) |part, i| {
            const m = try s.put(part.kind, 1, 0);
            ids[i] = m.id;
            if (i > 0) try s.patch.connect(s.patch.find(ids[i - 1]).?, 0, m, 0);
        }
        if (example.parts[0].kind == .st_osc) {
            for (1..3) |j| try s.patch.connect(s.patch.find(ids[0]).?, @intCast(j), s.patch.find(ids[1]).?, @intCast(j));
        }
        const number = try Bundle.gather(s, ids[0..example.parts.len], example.name);
        for (example.parts, 0..) |part, i| {
            const face = Bundle.of(s, ids[i]).?;
            for (part.controls) |j| face.flip(j);
            for (part.inputs) |j| face.flipJack(false, j);
            if (i + 1 == example.parts.len) face.flipJack(true, 0);
        }
        const bytes = try Project.writePremade(alloc, s, number);
        defer alloc.free(bytes);
        const copy = try blank();
        defer copy.destroy();
        const first = try Project.takePremade(alloc, copy, bytes, example.name, 1, 0);
        const restored = Bundle.of(copy, first.id).?.number;
        var room: [Bundle.most]u32 = undefined;
        const members = Bundle.members(copy, restored, &room);
        try equal(example.parts.len, members.len);
        try equal(members.len - 1 + @as(usize, if (first.kind == .st_osc) 2 else 0), copy.patch.cables.items.len);
        for (members, example.parts) |id, part| {
            const face = Bundle.of(copy, id).?;
            try expect(face.folded);
            try equal(part.kind, copy.patch.find(id).?.kind);
            for (part.controls) |j| try expect(face.has(j));
            for (part.inputs) |j| try expect(face.hasJack(false, j));
        }
        try expect(Bundle.of(copy, members[members.len - 1]).?.hasJack(true, 0));
        // Insert the saved panel in a playable cabinet. Oscillator panels take pitch,
        // while the other two panels are processors with audio on their first jack.
        const track = try copy.addTrack(.midi);
        const keys = try copy.load(track, .{ .ready = .faraday1x }, null);
        var path: [Session.longest]u32 = undefined;
        const chain = copy.instrument(track, &path);
        const poles = copy.patch.find(chain[5]).?;
        const vowels = copy.patch.find(chain[6]).?;
        try equal(Module.Kind.fx_poles, poles.kind);
        try equal(Module.Kind.fx_modes, vowels.kind);
        copy.patch.disconnect(.{ .from = poles.id, .output = 0, .to = vowels.id, .input = 0 });
        try copy.patch.connect(if (first.kind == .fx_core or first.kind == .st_osc) keys else poles, 0, first, 0);
        if (first.kind == .b21_bank) try copy.patch.connect(copy.patch.find(chain[3]).?, 0, copy.patch.find(members[1]).?, 1);
        try copy.patch.connect(copy.patch.find(members[members.len - 1]).?, 0, vowels, 0);
        try copy.engine.publish(&copy.patch);
        const frames = try alloc.alloc(Pair, 12000);
        defer alloc.free(frames);
        try play(copy, 110, false, frames);

        const write = std.testing.environ.getAlloc(alloc, writeVariable(example.folder)) catch |err| switch (err) {
            error.EnvironmentVariableMissing => continue,
            else => return err,
        };
        defer alloc.free(write);
        if (std.mem.eql(u8, write, "1")) {
            var buf: [160]u8 = undefined;
            try Project.save(std.testing.io, alloc, try std.fmt.bufPrint(&buf, "Rack/{s}/{s}.premade", .{ example.folder, example.name }), bytes);
        }
    }
}

test "the keys on King Fly's panel play the track that it belongs to" {
    const Panel = @import("king_fly/panel.zig");
    const t = try Test.init();
    defer t.deinit();
    const i = try t.s.addTrack(.midi);
    _ = try t.s.load(i, .{ .ready = .kf_hornet }, null);
    t.ui.select(t.s, 0);
    t.ui.view = .rack;
    t.ui.faceplates = true;
    t.ui.screen.resize(1600, 1000);
    var room: [Session.longest]u32 = undefined;
    const id = t.s.instrument(i, &room)[1];
    t.ui.count = 0;
    Panel.keys(t.ui, t.s.patch.find(id).?, 0, 0, 540);
    try equal(Panel.keys_count, t.ui.count);
    // Every key has a place where nothing lies on it.
    for (0..Panel.keys_count) |k| {
        const pitch: u7 = @intCast(Panel.lowest + k);
        const at = for (t.ui.hits[0..t.ui.count]) |h| {
            if (h.action.fly_key.pitch == pitch) break h.at;
        } else return error.NoKey;
        try equal(pitch, t.ui.over(at.x + @divTrunc(at.w, 2), at.y + at.h - 2).?.action.fly_key.pitch);
    }
    try expect(t.s.open.strip == 0);
    Panel.press(t.ui, t.s, .{ .id = id, .pitch = 48 });
    try equal(i, t.s.open.strip);
    try equal(48, t.ui.roll.held.?);
    const buf = try alloc.alloc(Pair, 12000);
    defer alloc.free(buf);
    t.s.engine.render(buf);
    try expect(try peak(buf) > 0.001);
    t.ui.up(t.s, 0, 0);
    try equal(null, t.ui.roll.held);
}

test "DIY sync resets on edges, the sub divider counts cycles, and storage leaks" {
    const Lane = @import("workbench/diy.zig");
    const connected = [2]bool{ true, true };
    var master = Lane{};
    const osc = [8]f32{ 0, 0, 50, 0, 0, 0, 0, 0 };
    var count: usize = 0;
    var changes: usize = 0;
    var sign: bool = false;
    for (0..48000) |i| {
        const out = master.tick(.st_osc, osc, @splat(0), 48000, connected);
        if (out[4] > 0) count += 1;
        if (i > 1 and sign != (out[2] > 0)) changes += 1;
        sign = out[2] > 0;
    }
    try equal(@as(usize, 261), count);
    try equal(count, changes);
    for ([_]f32{ 0, 1, 2 }, [_]f32{ 0.25, 0.145, 0 }) |mode, phase| {
        var slave = Lane{ .osc = .{ .phase = 0.25 } };
        var p = osc;
        p[5] = mode;
        const a = slave.tick(.dx_osc, p, .{ 0, 1, 0, 0, 0 }, 48000, connected);
        try std.testing.expectApproxEqAbs(Lane.tri(phase), a[0], 0.00001);
        const b = slave.tick(.dx_osc, p, .{ 0, 1, 0, 0, 0 }, 48000, connected);
        try expect(b[0] > a[0]);
    }
    var hold = Lane{};
    const storage = [8]f32{ 100, 1, 100, 0, 0, 0, 0, 0 };
    _ = hold.tick(.sc_hold, storage, .{ 1, 1, 0, 0, 0 }, 48000, connected);
    for (0..4800) |_| _ = hold.tick(.sc_hold, storage, .{ -1, 1, 0, 0, 0 }, 48000, connected);
    try std.testing.expectApproxEqAbs(@as(f32, 0.367879), hold.held, 0.001);
    _ = hold.tick(.sc_hold, storage, .{ 0, 0, 0, 0, 0 }, 48000, connected);
    _ = hold.tick(.sc_hold, storage, .{ -1, 1, 0, 0, 0 }, 48000, connected);
    try equal(@as(f32, -1), hold.held);
}

test "DIY Digitalis multiplies its control paths and Scorpio sums its cells" {
    var lane = @import("workbench/diy.zig"){};
    const p = [8]f32{ 0, 50, 50, 70, 0, 0, 0, 0 };
    const closed = [5]f32{ 0.5, 0, 0, 1, 1 };
    const open = [5]f32{ 0.5, 1, 0, 1, 1 };
    const connected = [2]bool{ true, true };
    try equal(@as(f32, 0), lane.tick(.dx_vca, p, closed, 48000, connected)[0]);
    const base = lane.tick(.dx_vca, p, .{ 0.5, 1, 0, 1, 0 }, 48000, connected);
    try equal(2 * base[0], lane.tick(.dx_vca, p, open, 48000, connected)[0]);
    const second = lane.tick(.sc_vca, p, closed, 48000, connected);
    const both = lane.tick(.sc_vca, p, open, 48000, connected);
    try expect(second[0] > 0 and second[0] == both[2]);
    try equal(both[1] + both[2], both[0]);
}

test "Daphne optical reader keeps the eight points editable in a premade" {
    const Bundle = Session.Bundle;
    const s = try blank();
    defer s.destroy();
    const motor = try s.put(.de_motor, 1, 0);
    const film = try s.put(.de_film, 1, 0);
    try s.patch.connect(motor, 0, film, 0);
    const number = try Bundle.gather(s, &.{ motor.id, film.id }, "Ink Reader");
    const drive = Bundle.of(s, motor.id).?;
    for ([_]usize{ 0, 1, 2, 5 }) |n| drive.flip(n);
    for (0..3) |n| drive.flipJack(false, n);
    drive.flipJack(true, 1);
    const score = Bundle.of(s, film.id).?;
    for (0..8) |n| score.flip(n);
    for (1..3) |n| score.flipJack(false, n);
    for (0..5) |n| score.flipJack(true, n);
    const text = try Project.writePremade(alloc, s, number);
    defer alloc.free(text);
    const copy = try blank();
    defer copy.destroy();
    const first = try Project.takePremade(alloc, copy, text, "Ink Reader", 1, 0);
    var room: [Bundle.most]u32 = undefined;
    const ids = Bundle.members(copy, Bundle.of(copy, first.id).?.number, &room);
    try equal(2, ids.len);
    try equal(1, copy.patch.cables.items.len);
    const panel = Bundle.of(copy, ids[1]).?;
    for (0..8) |n| try expect(panel.has(n));
    for (0..5) |n| try expect(panel.hasJack(true, n));
    const write = std.testing.environ.getAlloc(alloc, "WRITE_DAPHNE") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/Daphne EX/Ink Reader.premade", text);
}

test "Daphne film follows every density point and the photocells recover slowly" {
    const Daphne = @import("daphne_ex/dsp.zig");
    for (0..8) |n| {
        var reader = Daphne{};
        var p: [8]f32 = @splat(0);
        p[n] = 100;
        const phase = @as(f32, @floatFromInt(n)) / 8;
        var y: [5]f32 = undefined;
        for (0..1000) |_| y = reader.tick(.de_film, p, .{ phase, 0, 0, 0, 0 }, 48000, .{ true, false });
        try expect(y[0] > 0.8);
        for (0..96) |_| y = reader.tick(.de_film, p, .{ phase + 0.125, 0, 0, 0, 0 }, 48000, .{ true, false });
        try expect(y[0] > 0.6 and y[0] < 0.8);
    }
}

test "Daphne tape heads time an impulse, coast, reverse and wrap at three rates" {
    const Daphne = @import("daphne_ex/dsp.zig");
    for ([_]usize{ 32000, 48000, 96000 }) |rate_hz| {
        const fs: f32 = @floatFromInt(rate_hz);
        const buf = try alloc.alloc(f32, Daphne.storage(.de_tape, fs));
        defer alloc.free(buf);
        @memset(buf, std.math.nan(f32));
        var tape = Daphne{ .buffer = buf };
        var p = [8]f32{ 100, 100, 0, 10, 0, 0, 0, 100 };
        var first = [4]usize{ 0, 0, 0, 0 };
        for (0..rate_hz / 4) |i| {
            const y = tape.tick(.de_tape, p, .{ if (i == 0) 1 else 0, 0, 0, 0, 0 }, fs, .{ true, false });
            for (y[1..], 0..) |v, j| {
                try expect(std.math.isFinite(v));
                if (first[j] == 0 and v > 0.01) first[j] = i;
            }
        }
        for (first, [_]usize{ 50, 100, 125, 165 }) |i, ms| try equal(rate_hz * ms / 1000, i);
        p[2] = 1;
        _ = tape.tick(.de_tape, p, @splat(0), fs, .{ true, false });
        try expect(tape.speed > 0.9 and tape.speed < 1);
        for (0..rate_hz / 10) |_| _ = tape.tick(.de_tape, p, @splat(0), fs, .{ true, false });
        const stopped = tape.write;
        for (0..32) |_| _ = tape.tick(.de_tape, p, @splat(0), fs, .{ true, false });
        try equal(stopped, tape.write);
        p = .{ 600, 175, 0, 12, 2, 95, 100, 100 };
        var peak_value: f32 = 0;
        for (0..rate_hz) |i| {
            const y = tape.tick(.de_tape, p, .{ if (i % 31 == 0) 1 else 0, 0, 0, 0, 0 }, fs, .{ true, false });
            for (y) |v| try expect(std.math.isFinite(v) and @abs(v) <= 1);
            peak_value = @max(peak_value, @abs(y[0]));
        }
        try equal(buf.len, tape.valid);
        try expect(peak_value > 0.001);
    }
}

test "BODE 16-channel analysis, selective rerouting, mute and freeze" {
    const Spectrum = @import("bode21/spectral.zig");
    for ([_]f32{ 32000, 48000, 96000 }) |fs| {
        var bank = Spectrum{};
        bank.prepare(fs, 9, 2, 25);
        var levels: [16]f32 = @splat(0);
        levels[1] = 100;
        var sum: f32 = 0;
        for (0..8192) |i| {
            const t = @as(f32, @floatFromInt(i)) / fs;
            const out = bank.bank(@sin(6.2831853 * 115 * t), levels, 0);
            try equal(@as(f32, 0), out[1] + out[2] + out[3]);
            if (i >= 4096) sum += out[0] * out[0];
        }
        try expect(sum > 1300);
        var route: [16]f32 = @splat(0);
        route[10] = 2;
        var cross = Spectrum{};
        var aligned = Spectrum{};
        cross.prepare(fs, 8, 2, 30);
        aligned.prepare(fs, 8, 2, 30);
        var wet: f32 = 0;
        var straight: f32 = 0;
        for (0..8192) |i| {
            const t = @as(f32, @floatFromInt(i)) / fs;
            const m = @sin(6.2831853 * 115 * t);
            const carrier = @sin(6.2831853 * 2740 * t);
            wet += @abs(cross.vocode(m, carrier, route, 0, false, 1, 0)[0]);
            straight += @abs(aligned.vocode(m, carrier, route, 9, false, 1, 0)[0]);
        }
        try expect(wet > 500 and wet > 20 * straight);
        const frozen = cross.env;
        for (0..128) |_| try equal(@as(f32, 0), cross.vocode(0, 1, @splat(0), 0, true, 1, 0)[0]);
        try expect(std.meta.eql(frozen, cross.env));
    }
}

test "BODE register transfers old values before leakage and sync preserves capacitor memory" {
    const Circuit = @import("bode21/dsp.zig");
    var reg = Circuit{};
    const p = [8]f32{ 1000, 500, 250, 125, 0, 0, 0, 0 };
    var out: [5]f32 = undefined;
    for (1..5) |i| {
        out = reg.tick(.b21_asr, p, .{ @floatFromInt(i), 1, 0, 0, 0 }, 48000, .{ true, true });
        _ = reg.tick(.b21_asr, p, @splat(0), 48000, .{ true, true });
    }
    for (0..4) |j| try std.testing.expectApproxEqAbs(4 - @as(f32, @floatFromInt(j)), out[j], 0.001);
    for (0..6000) |_| out = reg.tick(.b21_asr, p, @splat(0), 48000, .{ true, true });
    try std.testing.expectApproxEqAbs(@as(f32, 0.367879), out[3], 0.001);
    out = reg.tick(.b21_asr, p, .{ 1, 1, 1, 0, 0 }, 48000, .{ true, true });
    for (out) |v| try equal(@as(f32, 0), v);
    var caps = Circuit{};
    const settings = [8]f32{ 4800, 80, 20, 0, 0, 0, 100, 20 };
    for (0..45) |_| _ = caps.tick(.b21_caps, settings, .{ 1, 0, 0, 0, 0 }, 48000, .{ true, true });
    try equal(@as(usize, 4), caps.idx);
    const saved = caps.b[3];
    try expect(saved > 0.01);
    _ = caps.tick(.b21_caps, settings, .{ 0, 1, 0, 0, 0 }, 48000, .{ true, true });
    try equal(@as(usize, 0), caps.idx);
    try equal(saved, caps.b[3]);
}

test "BODE Dome separates the upper and lower sidebands of a sine" {
    const Circuit = @import("bode21/dsp.zig");
    var shifter = Circuit{};
    var correlation = [_]f64{ 0, 0, 0, 0 };
    for (0..9600) |i| {
        const t = 6.283185307 * @as(f64, @floatFromInt(i)) / 48000;
        const out = shifter.tick(.b21_shift, .{ 100, 0, 0, 100, 0, 0, 0, 0 }, .{ @floatCast(@sin(1000 * t)), 0, 0, 0, 0 }, 48000, .{ true, false });
        if (i >= 4800) for ([_]f64{ 1100, 900 }, 0..) |hz, j| {
            correlation[2 * j] += out[1] * @cos(hz * t);
            correlation[2 * j + 1] += out[1] * @sin(hz * t);
        };
    }
    const up = @sqrt(correlation[0] * correlation[0] + correlation[1] * correlation[1]);
    const down = @sqrt(correlation[2] * correlation[2] + correlation[3] * correlation[3]);
    try expect(up > 2000 and up > 30 * down);
}

test "BODE Fourfold saves four independent register voices and reloads into a gated rack" {
    const Bundle = Session.Bundle;
    const s = try blank();
    defer s.destroy();
    const clock = try s.put(.b21_clock, 1, 0);
    const canon = try s.put(.b21_asr, 1, 0);
    const mixer = try s.put(.st_mix, 2, 0);
    var ids: [7]u32 = undefined;
    ids[0] = clock.id;
    ids[1] = canon.id;
    ids[6] = mixer.id;
    try s.patch.connect(clock, 0, canon, 1);
    for ([_]i32{ -12, 0, 7, 12 }, 0..) |tune, j| {
        const osc = try s.put(.b21_osc, 2, 0);
        ids[j + 2] = osc.id;
        _ = osc.setNamed("Tune", tune);
        _ = osc.setNamed("Fine", @as(i32, @intCast(j)) * 3 - 4);
        try s.patch.connect(canon, @intCast(j), osc, 0);
        try s.patch.connect(osc, 0, mixer, @intCast(j));
    }
    _ = mixer.setNamed("Noise", 31);
    const number = try Bundle.gather(s, &ids, "Fourfold");
    const timer = Bundle.of(s, clock.id).?;
    timer.flip(0);
    timer.flip(2);
    timer.flipJack(false, 0);
    const shift = Bundle.of(s, canon.id).?;
    shift.flipJack(false, 0);
    for (0..4) |i| {
        shift.flip(i);
        shift.flipJack(true, i);
        Bundle.of(s, ids[i + 2]).?.flip(0);
        Bundle.of(s, mixer.id).?.flip(i);
    }
    Bundle.of(s, mixer.id).?.flipJack(true, 0);
    const text = try Project.writePremade(alloc, s, number);
    defer alloc.free(text);
    const copy = try blank();
    defer copy.destroy();
    const track = try copy.addTrack(.midi);
    const keys = try copy.load(track, .{ .ready = .bode21 }, null);
    var path: [Session.longest]u32 = undefined;
    const chain = copy.instrument(track, &path);
    const last = copy.patch.find(chain[chain.len - 1]).?;
    const prior = copy.patch.find(chain[chain.len - 2]).?;
    const first = try Project.takePremade(alloc, copy, text, "Fourfold", 4, copy.strips.items[track].module.id);
    var room: [Bundle.most]u32 = undefined;
    const members = Bundle.members(copy, Bundle.of(copy, first.id).?.number, &room);
    try equal(7, members.len);
    var voices: usize = 0;
    for (members) |id| {
        const m = copy.patch.find(id).?;
        switch (m.kind) {
            .b21_osc => voices += 1,
            .b21_asr => try copy.patch.connect(keys, 0, m, 0),
            .b21_clock => try copy.patch.connect(keys, 1, m, 0),
            .st_mix => {
                copy.patch.disconnect(.{ .from = prior.id, .output = 0, .to = last.id, .input = 0 });
                try copy.patch.connect(m, 0, last, 0);
            },
            else => return error.UnexpectedPart,
        }
    }
    try equal(4, voices);
    try copy.engine.publish(&copy.patch);
    const frames = try alloc.alloc(Pair, 32000);
    defer alloc.free(frames);
    try play(copy, 110, false, frames);
    const write = std.testing.environ.getAlloc(alloc, "WRITE_BODE") catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer alloc.free(write);
    if (std.mem.eql(u8, write, "1")) try Project.save(std.testing.io, alloc, "Rack/BODE 21/Fourfold.premade", text);
}
