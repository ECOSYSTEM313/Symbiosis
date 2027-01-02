//! What Symbiosis gives to other programs: each of its instruments and effects as a
//! plug-in of its own. Everything that names one follows from its word, which is the one
//! that projects use, too. So a word never changes, or old songs would not find it.
const std = @import("std");
const Module = @import("../rack/module.zig");
const Chain = @import("../app/chain.zig");
const voice = @import("../app/voice.zig");
const Browser = @import("../app/ui/browser.zig");

pub const maker = "Symbiosis";
pub const clap_prefix = "com.deastrobooking.symbiosis.";
pub const version = "0.1.0";
pub const page = "https://github.com/deastrobooking/Symbiosis";
/// Seconds for which something may still be heard after the last sound went in.
pub const tail = 20;
/// Most parts that an instrument is made of.
pub const most_parts = 24;

pub const Device = struct {
    word: [:0]const u8,
    name: [:0]const u8,
    what: [:0]const u8,
    item: Chain.Item,
    sort: Sort,

    pub fn instrument(d: *const Device) bool {
        return d.sort == .synth or d.sort == .drum or d.sort == .sampler;
    }
    /// Older preset directories used the plug-in's display title.
    pub fn legacyName(d: *const Device) []const u8 {
        return switch (d.item) {
            .kind => |k| Module.legacyName(k),
            .voice => |k| voice.legacyName(k),
            .ready => |k| voice.legacyReadyName(k),
            .premade, .plugin => unreachable,
        };
    }
    /// The parts in the order in which they are made.
    pub fn part(d: *const Device, i: usize) ?Module.Kind {
        const p = d.item.patch() orelse return if (i == 0) d.item.kind else null;
        return if (i < p.parts.len) p.parts[i].kind else null;
    }
    /// The jack for a second sound that an effect listens to, if it has one.
    pub fn side(d: *const Device) ?u8 {
        if (d.instrument()) return null;
        for (Module.describe(d.item.kind).in[1..], 1..) |*p, i| if (p.type == .audio) return @intCast(i);
        return null;
    }
    /// The sixteen bytes that name it for VST3.
    pub fn class(d: *const Device) [16]u8 {
        var out: [16]u8 = undefined;
        var h = std.crypto.hash.Md5.init(.{});
        h.update("Symbiosis VST3 ");
        h.update(d.word);
        h.final(&out);
        return out;
    }
    /// The four letters that name it as an Audio Unit. Those in small letters belong to
    /// Apple, so the first one is large.
    pub fn code(d: *const Device) [4]u8 {
        const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
        var n = std.hash.Fnv1a_64.hash(d.word);
        var out: [4]u8 = undefined;
        for (&out, [_]u64{ 26, 62, 62, 62 }) |*c, room| {
            c.* = letters[@intCast(n % room)];
            n /= room;
        }
        return out;
    }
};
pub const Sort = enum {
    synth,
    drum,
    sampler,
    dynamics,
    tone,
    drive,
    motion,
    space,
    pitch,
    strip,
    /// As VST3 calls them.
    pub fn words(s: Sort) [:0]const u8 {
        return switch (s) {
            .synth => "Instrument|Synth",
            .drum => "Instrument|Drum",
            .sampler => "Instrument|Sampler",
            .dynamics => "Fx|Dynamics",
            .tone => "Fx|EQ|Filter",
            .drive => "Fx|Distortion",
            .motion => "Fx|Modulation",
            .space => "Fx|Delay|Reverb",
            .pitch => "Fx|Pitch Shift",
            .strip => "Fx|Mastering",
        };
    }
};
fn sortOf(kind: Module.Kind) Sort {
    if (kind == .wolf16) return .sampler;
    return switch (Browser.shelfOf(kind).?) {
        .poly, .mono, .instruments, .sources, .vintage => .synth,
        .drums, .drum_synths => .drum,
        .dynamics => .dynamics,
        .tone => .tone,
        .drive => .drive,
        .motion => .motion,
        .space => .space,
        .pitch, .voice => .pitch,
        .strips => .strip,
        .modern_pedals => if (kind == .spiral_d2) .space else .drive,
        .seventies => switch (kind) {
            .wah701 => .tone,
            .vibe701, .chorus701 => .motion,
            else => .drive,
        },
        .eighties => switch (kind) {
            .harmonize80 => .pitch,
            .copper_air80, .dusk_choir80, .arc_flange80, .velvet_sky80 => .motion,
            .ecofx4 => .strip,
            else => .space,
        },
        else => unreachable,
    };
}
/// Those that need a part of the window that plug-ins do not have, or notes that go out.
fn stays(kind: Module.Kind) bool {
    return switch (kind) {
        .midi_scope, .mpe_bend, .cc_line, .pulse_follow, .send_return, .board_split, .board_return, .starling, .tuner, .macros, .protein_osc, .protein_effect, .plugin, .pigeon, .sample_keys, .courier => true,
        else => false,
    };
}
pub const all: []const Device = &made;
const made = blk: {
    @setEvalBranchQuota(8_000_000);
    var list: [std.enums.values(Module.Kind).len + std.enums.values(voice.Ready).len]Device = undefined;
    var n: usize = 0;
    for (std.enums.values(voice.Ready)) |k| {
        const a = voice.about(k);
        list[n] = .{ .word = @tagName(k), .name = a.name ++ "", .what = a.what ++ "", .item = .{ .ready = k }, .sort = .synth };
        n += 1;
    }
    for (std.enums.values(Module.Kind)) |k| if (!stays(k) and k != .narrator) {
        const d = Module.describe(k);
        if (Module.oscillates(k)) {
            list[n] = .{ .word = Module.word(k), .name = voice.name(k) ++ "", .what = d.what ++ "", .item = .{ .voice = k }, .sort = .synth };
        } else if (Module.instrument(k) or Module.inserts(k)) {
            list[n] = .{ .word = Module.word(k), .name = d.name ++ "", .what = d.what ++ "", .item = .{ .kind = k }, .sort = sortOf(k) };
        } else continue;
        n += 1;
    };
    break :blk list[0..n].*;
};
pub fn byClass(id: *const [16]u8) ?*const Device {
    return for (all) |*d| {
        if (std.mem.eql(u8, &d.class(), id)) break d;
    } else null;
}
pub fn byCode(c: [4]u8) ?*const Device {
    return for (all) |*d| {
        if (std.mem.eql(u8, &d.code(), &c)) break d;
    } else null;
}
/// By the word that it has for good, or by what its kind is called now.
pub fn byWord(word: []const u8) ?*const Device {
    for (all) |*d| if (std.mem.eql(u8, d.word, word)) return d;
    for (Module.retired_kinds) |r| if (std.mem.eql(u8, @tagName(r.now), word)) return byWord(r.old);
    return null;
}
/// When the DAW hosts one of its exported plug-ins, resolve its own preset
/// folders by the durable format ID. Other vendors can use the same titles.
pub fn byId(id: *const Module.Plugin.Id) ?*const Device {
    const unit = Module.Plugin.Unit;
    return switch (id.*) {
        .clap => |key| byWord(std.mem.cutPrefix(u8, key.text(), clap_prefix) orelse return null),
        .vst3 => |key| byClass(&@import("../rack/plugin/vst3_abi.zig").native(key)),
        .unit => |key| blk: {
            if (key.maker != unit.code("Symb")) return null;
            const d = byCode(@bitCast(std.mem.nativeToBig(u32, key.subtype))) orelse return null;
            if (key.type != (if (d.instrument()) unit.code("aumu") else unit.code("aufx"))) return null;
            break :blk d;
        },
        .pd => null,
    };
}

test "every plug-in has names that no other one has" {
    const alloc = std.testing.allocator;
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    defer seen.deinit(alloc);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    for (all) |*d| {
        for ([_][]const u8{ d.word, &d.class(), &d.code() }, [_][]const u8{ "word", "class", "code" }) |x, sort| {
            const k = try std.fmt.allocPrint(arena.allocator(), "{s} {s}", .{ sort, x });
            if (try seen.fetchPut(alloc, k, {}) != null) {
                std.debug.print("{s}\n", .{k});
                return error.Twice;
            }
        }
        const called = try std.fmt.allocPrint(arena.allocator(), "name {s}", .{d.name});
        if (try seen.fetchPut(alloc, called, {}) != null) {
            std.debug.print("{s}\n", .{called});
            return error.Twice;
        }
        var parts: usize = 0;
        while (d.part(parts) != null) parts += 1;
        try std.testing.expect(parts > 0 and parts <= most_parts);
        try std.testing.expect(byClass(&d.class()).? == d and byCode(d.code()).? == d and byWord(d.word).? == d);
    }
    try std.testing.expect(all.len > 100);
}
test "what names a plug-in stays as it is, because songs of other programs hold on to it" {
    const boa = byWord("compressor").?;
    try std.testing.expectEqualStrings("Boa", boa.legacyName());
    try std.testing.expectEqualStrings(Module.describe(.compressor).name, boa.name);
    try std.testing.expectEqualStrings("UgUT", &boa.code());
    try std.testing.expectEqual(@as(?u8, 1), boa.side());
    const bison = byWord("bison").?;
    try std.testing.expectEqualStrings("CbuN", &bison.code());
    try std.testing.expect(bison.instrument() and bison.side() == null);
    const synth = byWord("sh101").?;
    try std.testing.expectEqualStrings("Yl4j", &synth.code());
    try std.testing.expectEqualStrings("SH-101", synth.legacyName());
    try std.testing.expectEqualStrings(Module.describe(.sh101).name, synth.name);
    const unit = Module.Plugin.Unit;
    try std.testing.expect(byId(&.{ .unit = .{ .maker = unit.code("Symb"), .type = unit.code("aumu"), .subtype = unit.code("Yl4j") } }) == synth);
    try std.testing.expect(byId(&.{ .clap = .from("com.deastrobooking.symbiosis.sh101") }) == synth);
    try std.testing.expect(byId(&.{ .vst3 = @import("../rack/plugin/vst3_abi.zig").native(synth.class()) }) == synth);
    try std.testing.expect(byId(&.{ .unit = .{ .maker = unit.code("Test"), .type = unit.code("aumu"), .subtype = unit.code("Yl4j") } }) == null);
    try std.testing.expect(byId(&.{ .clap = .from("another.vendor.sh101") }) == null);
}
