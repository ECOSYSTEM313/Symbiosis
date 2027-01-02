//! An MPC that is made up: it loads each device the way the real one is said to, in the
//! order of the document host-contract of the MPC Plugin Builder SDK, and listens.
const std = @import("std");
const fx = @import("fx");
const abi = @import("abi.zig");
const List = @import("list.zig");
const Pages = @import("pages.zig");
const effects = @import("effect.zig");
const Shell = @import("shell.zig").Shell;
const shell = @import("shell.zig");
const Effect = effects.Effect;
const Synth = @import("synth.zig").Synth;
const Shelf = @import("../plug/shelf.zig");
const Core = @import("../plug/core.zig");
const Module = @import("../rack/module.zig");
const panel = @import("../app/ui/panel.zig");
const t = std.testing;
const op = abi.op;
const rate = 44100;

/// The time that the host tells. Each test has one thread that plays.
threadlocal var time: abi.Time = .{ .flags = abi.Time.has_beat | abi.Time.has_tempo };
fn host(_: ?*abi.Effect, what: i32, _: i32, _: isize, _: ?*anyopaque, _: f32) callconv(.c) isize {
    return if (what == abi.host.time) @bitCast(@intFromPtr(&time)) else 0;
}
const Box = struct {
    e: *abi.Effect,

    fn ask(b: Box, what: i32, index: i32, value: isize, ptr: ?*anyopaque, x: f32) isize {
        return b.e.ask(b.e, what, index, value, ptr, x);
    }
    fn text(b: Box, what: i32, index: i32, buf: *[64]u8) []const u8 {
        @memset(buf, 'x');
        _ = b.ask(what, index, 0, buf, 0);
        return std.mem.sliceTo(buf, 0);
    }
    /// Everything that comes before the first sound.
    fn load(comptime Device: type) !Box {
        time = .{ .flags = abi.Time.has_beat | abi.Time.has_tempo };
        const b = Box{ .e = try Shell(Device).create(t.allocator, host) };
        errdefer b.close();
        try t.expect(b.e.magic == abi.magic and b.e.object != null and b.e.reserved[1] == 0);
        for (0..2) |_| {
            _ = b.ask(op.set_rate, 0, 0, null, rate);
            _ = b.ask(op.set_block, 0, 128, null, 0);
            _ = b.ask(op.open, 0, 0, null, 0);
        }
        _ = b.ask(op.set_program, 0, 0, null, 0);
        b.play();
        return b;
    }
    /// Each time it gets ready, an MPC pushes the first setting to an end and back.
    fn play(b: Box) void {
        _ = b.ask(op.set_rate, 0, 0, null, rate);
        _ = b.ask(op.resumes, 0, 1, null, 0);
        const was = b.e.get(b.e, 0);
        b.e.set(b.e, 0, if (was > 0.5) 0 else 1);
        b.e.set(b.e, 0, was);
    }
    fn close(b: Box) void {
        _ = b.ask(op.resumes, 0, 0, null, 0);
        _ = b.ask(op.close, 0, 0, null, 0);
    }
    /// In place, in pieces of these sizes.
    fn run(b: Box, x: *[2][]f32, sizes: []const usize) void {
        var at: usize = 0;
        var i: usize = 0;
        while (at < x[0].len) : (i += 1) {
            const n = @min(sizes[i % sizes.len], x[0].len - at);
            const both = [2]?[*]f32{ x[0].ptr + at, x[1].ptr + at };
            b.e.process(b.e, &both, &both, @intCast(n));
            if (time.flags & abi.Time.playing != 0) time.beat += @as(f64, @floatFromInt(n)) * time.tempo / 60 / rate;
            at += n;
        }
    }
    fn midi(b: Box, frame: i32, data: [3]u8) void {
        const event = abi.Event{ .type = 1, .size = 32, .frame = frame, .flags = 0, .data = .{ data[0], data[1], data[2], 0 } };
        const events = abi.Events{ .count = 1, .list = .{ &event, null } };
        _ = b.ask(op.events, 0, 0, @constCast(&events), 0);
    }
};
const Sound = struct {
    x: [2][]f32,
    fn init(frames: usize) !Sound {
        const a = try t.allocator.alloc(f32, frames);
        errdefer t.allocator.free(a);
        const s = Sound{ .x = .{ a, try t.allocator.alloc(f32, frames) } };
        for (s.x) |c| @memset(c, 0);
        return s;
    }
    fn deinit(s: Sound) void {
        for (s.x) |c| t.allocator.free(c);
    }
    /// Notes with a beginning and an end, and some noise.
    fn fill(s: Sound) void {
        var rng = std.Random.DefaultPrng.init(7);
        for (s.x[0], s.x[1], 0..) |*l, *r, i| {
            const at: f32 = @floatFromInt(i % 11025);
            const fall = @exp(-at / 4000);
            const w: f32 = @floatFromInt(i);
            l.* = fall * (0.4 * @sin(w * 0.0314) + 0.1 * (rng.random().float(f32) - 0.5));
            r.* = fall * 0.4 * @sin(w * 0.0471);
        }
    }
    fn loudest(s: Sound) !f32 {
        var most: f32 = 0;
        for (s.x) |c| for (c) |v| {
            try t.expect(std.math.isFinite(v));
            most = @max(most, @abs(v));
        };
        return most;
    }
};
/// Each effect of the list, by its kind.
const kinds = blk: {
    var out: [List.all.len]fx.Kind = undefined;
    var n: usize = 0;
    @setEvalBranchQuota(100_000);
    for (List.all) |e| if (!e.instrument) {
        out[n] = @field(fx.Kind, e.word);
        n += 1;
    };
    const all = out[0..n].*;
    break :blk all;
};
/// Those with an instrument are slow to compile, and one stands for its sort.
const synths = [_][]const u8{ "sh101", "acid_vco", "vampyre", "juno_dco" };

test "what is on the list is there, but nothing that needs a second sound or only shows something" {
    // The list knows the first words by itself, and they are those of the rack.
    try t.expectEqual(Module.retired_kinds.len, List.first_words.len);
    for (Module.retired_kinds) |r| try t.expectEqualStrings(r.old, List.firstWord(@tagName(r.now)));
    for ([_]fx.Kind{ .vocoder, .loudness }) |k| try t.expect(List.find(@tagName(k)) == null);
    // A new one can wait until its settings have found their order, for that is for good.
    for (std.enums.values(fx.Kind)) |k| if (k != .vocoder and k != .loudness and List.find(@tagName(k)) == null)
        std.debug.print("{t} is not built for MPCs yet. Add it to src/mpc/list.zig and `pinned`.\n", .{k});
    for (&List.all) |*e| if (e.instrument) try t.expect(Shelf.byWord(e.word).?.instrument());
    for (&List.all) |*e| try t.expectEqualStrings(&Shelf.byWord(e.word).?.code(), &List.codeOf(e.word));
}

test "every device has its pages, on which each setting is once" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (&List.all) |*e| {
        errdefer std.debug.print("It is {s}.\n", .{e.word});
        const d = try Pages.deviceOf(a, e);
        const pages = try Pages.pagesOf(a, &d);
        try t.expect(pages.len <= 32);
        const seen = try a.alloc(u32, d.knobs.len + 1);
        @memset(seen, 0);
        for (pages) |*p| {
            try t.expect(p.tab.len > 0 and p.tab.len <= 9);
            for (p.knobs) |knob| if (knob) |k| {
                seen[k.index] += 1;
            };
        }
        for (seen) |n| try t.expectEqual(1, n);
    }
}

/// Projects of an MPC know a setting by its number, and a device by its name and code. So
/// what is here never changes. A device that gets more settings has them at the end.
const pinned = [_]struct { []const u8, usize, u32 }{
    .{ "eq8", 36, 0x7f3087e7 },
    .{ "eq3", 11, 0x56045616 },
    .{ "passive_eq", 11, 0x7de42fed },
    .{ "auto_filter", 14, 0x06a959d8 },
    .{ "filter_bank", 24, 0x4b5bed8c },
    .{ "filter_cube", 12, 0xe03b86ec },
    .{ "tuned_bands", 29, 0x085f0628 },
    .{ "utility", 8, 0x4e07f27d },
    .{ "compressor", 17, 0x8f944ffb },
    .{ "vintage_comp", 15, 0xbe21c32a },
    .{ "dual_compressor", 22, 0x5a34fd78 },
    .{ "five_band_comp", 31, 0x659e4f57 },
    .{ "spectral_comp", 16, 0x88e355f4 },
    .{ "river_stone", 11, 0x25925e94 },
    .{ "drawn_ducker", 28, 0x27dc07d1 },
    .{ "gate", 8, 0xa0b50b88 },
    .{ "limiter", 7, 0xd734410c },
    .{ "microdynamics", 9, 0x7d814275 },
    .{ "clipper", 7, 0xba755e5c },
    .{ "bass_manager", 7, 0xb3e41506 },
    .{ "multiband", 17, 0xab292e84 },
    .{ "drum_bus", 10, 0x78fb4478 },
    .{ "console", 8, 0xdb31c3de },
    .{ "preamp", 18, 0x7b935dfc },
    .{ "tape_machine", 11, 0x86b2e01e },
    .{ "saturator", 8, 0xc8e6b15d },
    .{ "pedal", 9, 0x28038803 },
    .{ "fuzz_pedals", 5, 0x7886c6d9 },
    .{ "tube_amp", 10, 0xe33e6ba2 },
    .{ "mic_cabinet", 9, 0x998783c1 },
    .{ "twin_buttes", 50, 0xffbd6112 },
    .{ "two_whales", 50, 0xd2bf27e6 },
    .{ "wildfire", 12, 0xa7ba5955 },
    .{ "crusher", 7, 0x13f17ed8 },
    .{ "bit_logic", 19, 0x6cb59b71 },
    .{ "erosion", 5, 0xbb13628d },
    .{ "chorus", 9, 0x12b42428 },
    .{ "bbd_chorus", 8, 0xe6265f35 },
    .{ "flanger", 12, 0x3c1ac1c7 },
    .{ "phaser", 13, 0x7890c7b4 },
    .{ "auto_pan", 6, 0x6f2033d1 },
    .{ "maple_seed", 11, 0xb6a6e3f7 },
    .{ "drawn_steps", 24, 0x4d39c6eb },
    .{ "shifter", 7, 0x5023c24a },
    .{ "echo", 14, 0x67297b89 },
    .{ "twin_delay", 20, 0x947eab36 },
    .{ "pollen", 18, 0xf0024e7c },
    .{ "echo_canyon", 14, 0x37515120 },
    .{ "cricket", 12, 0xd93e3353 },
    .{ "mockingbird", 11, 0xe68d35ac },
    .{ "reverb", 12, 0x6a2e2f0d },
    .{ "crystal_caves", 30, 0xcc38bdea },
    .{ "great_basin", 20, 0x3e795c92 },
    .{ "cistern", 14, 0x2b121846 },
    .{ "frozen_lake", 15, 0x95b09d1a },
    .{ "hot_spring", 11, 0x3eb91c32 },
    .{ "fossil", 10, 0x37db6726 },
    .{ "spectral_freeze", 12, 0x391d60f0 },
    .{ "beat_repeat", 12, 0xbb8f3b63 },
    .{ "memory_scramble", 11, 0x173523cb },
    .{ "time_bender", 9, 0xa9f43ea2 },
    .{ "oil_can", 10, 0xb3c7371d },
    .{ "chamber", 10, 0x7db70855 },
    .{ "vesper80", 13, 0xf1f3bf9f },
    .{ "horizon80", 15, 0xb062d69b },
    .{ "jet_stream", 22, 0x2e23f004 },
    .{ "tall_grass", 28, 0x1ee2185e },
    .{ "resonators", 16, 0x90336446 },
    .{ "cobweb", 14, 0xb3b05420 },
    .{ "body", 10, 0x7ad7697e },
    .{ "wolf_space", 8, 0x75a8de89 },
    .{ "elder_bus", 13, 0xb6851732 },
    .{ "z1_chain", 16, 0x4df58c23 },
    .{ "sh101", 35, 0xac19fda1 },
    .{ "analog", 43, 0x450c0935 },
    .{ "fm", 64, 0xb2e29abb },
    .{ "wavetable", 46, 0x92f1bd59 },
    .{ "string", 40, 0x8d37f1e8 },
    .{ "chip", 51, 0x7877dd8a },
    .{ "arcade", 67, 0x98801c4e },
    .{ "katydid", 48, 0x71d0771c },
    .{ "reef", 24, 0x6baf9896 },
    .{ "driftwood", 38, 0xbf8a5f09 },
    .{ "gossamer", 42, 0x1fe6d6fb },
    .{ "bulrush", 37, 0xd8678ff6 },
    .{ "chameleon", 43, 0x821c6214 },
    .{ "delphi", 90, 0x38ad4e4c },
    .{ "model_d", 60, 0x627b995b },
    .{ "juno_dco", 44, 0x5480beab },
    .{ "acid_vco", 37, 0xf8012dfb },
    .{ "bluebell", 81, 0xc5923531 },
    .{ "ivory_gull", 65, 0xf9781dc3 },
    .{ "helix", 96, 0x40e769c5 },
    .{ "vampyre", 26, 0x913153e3 },
    .{ "mutant_snare", 27, 0x75294d66 },
    .{ "monster_hat", 12, 0x0dc3af76 },
    .{ "butterfly_nest", 17, 0xa307a14b },
};
test "what is in the projects of others stays what it is" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var good = true;
    for (&List.all) |*e| {
        const d = try Pages.deviceOf(a, e);
        const count = for (pinned) |p| {
            if (std.mem.eql(u8, p[0], e.word)) break p[1];
        } else d.knobs.len;
        try t.expect(count <= d.knobs.len);
        var sum = std.hash.Crc32.init();
        sum.update(e.name);
        sum.update(&List.codeOf(e.word));
        for (d.knobs[0..count]) |k| {
            sum.update("\n");
            sum.update(k.name);
        }
        const found = sum.final();
        for (pinned) |p| {
            if (std.mem.eql(u8, p[0], e.word) and p[2] == found) break;
        } else {
            std.debug.print("    .{{ \"{s}\", {d}, 0x{x:0>8} }},\n", .{ e.word, count, found });
            good = false;
        }
    }
    try t.expect(good);
    try t.expect(pinned.len == List.all.len);
}

test "what an MPC reads is JSON, and agrees with what the plug-in says" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (&List.all) |*e| {
        errdefer std.debug.print("It is {s}.\n", .{e.word});
        const files = try Pages.files(a, e);
        const options = std.json.ParseOptions{ .duplicate_field_behavior = .use_last };
        const about = (try std.json.parseFromSliceLeaky(std.json.Value, a, files[0].text, options)).object;
        try t.expectEqualStrings(e.name, about.get("name").?.string);
        try t.expectEqualStrings(&List.codeOf(e.word), about.get("uid").?.string);
        const d = try Pages.deviceOf(a, e);
        if (!e.instrument) {
            try t.expect(about.get("shortName").?.string.len <= 12);
            for ([_][]const u8{ "knobs", "shiftKnobs" }) |half| for (about.get(half).?.array.items) |k| {
                if (k.object.count() == 0) continue;
                try t.expect(k.object.get("label").?.string.len <= 9);
                const at: usize = @intCast(k.object.get("parameter").?.integer);
                try t.expect(at >= 1 and at <= d.knobs.len);
            };
        }
        const tui = (try std.json.parseFromSliceLeaky(std.json.Value, a, files[1].text, options)).object.get("pageData").?.object;
        const turns = (try std.json.parseFromSliceLeaky(std.json.Value, a, files[2].text, options)).object;
        const tabs = tui.get("tabs").?.array.items;
        const map = turns.get("Screen Mode Q-Links").?.object.get("map").?.array.items;
        try t.expectEqual(tabs.len, map.len);
        for (tabs, map) |tab, m| {
            const key = tab.object.get("fnKeyIndex").?.integer;
            const sub = tab.object.get("fnKeySubIndex").?.integer;
            try t.expect(key < 6 and sub < 8);
            try t.expectEqual(key + 1, m.object.get("Tab").?.integer);
            try t.expectEqual(sub + 1, m.object.get("SubTab").?.integer);
            // The knob beside each place turns what is there.
            const links = m.object.get("Q-Links").?.object;
            try t.expectEqual(16, links.count());
            for (tab.object.get("componentDefinition").?.object.get("componentsData").?.array.items) |c| {
                const data = c.object.get("componentData").?.object;
                if (std.mem.eql(u8, data.get("type").?.string, "Label")) continue;
                const handle = c.object.get("handle remapping").?.object.get("map").?.array.items[0].object.get("value").?.string;
                var box = std.mem.tokenizeScalar(u8, c.object.get("bounds").?.object.get("bounds").?.string, ' ');
                const x = try std.fmt.parseInt(usize, box.next().?, 10);
                const y = try std.fmt.parseInt(usize, box.next().?, 10);
                var buf: [16]u8 = undefined;
                const link = try std.fmt.bufPrint(&buf, "Q-Link {d}", .{13 + (x - 23) / 320 - 4 * ((y - 45 + 10) / 150)});
                try t.expectEqual(try std.fmt.parseInt(i64, std.mem.cutPrefix(u8, handle, "Parameter ").?, 10), links.get(link).?.integer);
            }
        }
    }
}

test "Spectral Freeze keeps MIX first and appends the four resonator controls once" {
    const order = effects.settings(.spectral_freeze);
    try t.expectEqualSlices(usize, &.{ 11, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15 }, order);
    try t.expectEqualStrings("MIX", fx.params(.spectral_freeze)[order[0]].name);
}

test "settings read as they do in the rack" {
    inline for (kinds) |kind| {
        const m = try Module.create(t.allocator, @field(Module.Kind, @tagName(kind)), 1, rate);
        defer m.release();
        for (effects.settings(kind)) |i| {
            const p = &fx.params(kind)[i];
            for ([_]f32{ 0, 0.21, 0.5, 0.77, 1 }) |x| {
                try t.expectEqual(m.valueAt(i, x), effects.valueAt(p, x));
                var a: [24]u8 = undefined;
                var b: [16]u8 = undefined;
                try t.expectEqualStrings(panel.worded(m, i, x, &b), effects.textOf(p, effects.valueAt(p, x), &a));
            }
        }
    }
}

test "an effect sounds as it does in the rack" {
    const in = try Sound.init(rate);
    defer in.deinit();
    in.fill();
    inline for (kinds) |kind| {
        errdefer std.debug.print("It is {t}.\n", .{kind});
        const mine = try Sound.init(in.x[0].len);
        defer mine.deinit();
        const theirs = try Sound.init(in.x[0].len);
        defer theirs.deinit();
        for (in.x, mine.x) |a, b| @memcpy(b, a);
        const b = try Box.load(Effect(kind));
        defer b.close();
        time.flags |= abi.Time.playing;
        var x = mine.x;
        b.run(&x, &.{ 128, 64, 256, 512 });
        const core = try Core.create(t.allocator, Shelf.byWord(Module.word(@field(Module.Kind, @tagName(kind)))).?, rate);
        defer core.destroy();
        var at: usize = 0;
        while (at < in.x[0].len) : (at += 256) {
            const n = @min(256, in.x[0].len - at);
            core.run(n, .{ .playing = true, .beat = @as(f64, @floatFromInt(at)) * 2 / rate, .tempo = 120 }, &.{ in.x[0].ptr + at, in.x[1].ptr + at }, &.{ theirs.x[0].ptr + at, theirs.x[1].ptr + at });
        }
        var apart: f64 = 0;
        var whole: f64 = 1e-9;
        for (mine.x, theirs.x) |p, q| for (p, q) |u, v| {
            apart += (u - v) * (u - v);
            whole += v * v;
        };
        // The rack gives each channel of the console parts of its own, by its cable.
        const near: f64 = if (kind == .console) 3e-3 else 1e-6;
        if (apart > whole * near) {
            std.debug.print("{t}: {d:.1} dB\n", .{ kind, 10 * std.math.log10(apart / whole) });
            return error.SoundsDifferent;
        }
        _ = try mine.loudest();
    }
}

fn wild(comptime Device: type, seed: u64) !void {
    const b = try Box.load(Device);
    defer b.close();
    var rng = std.Random.DefaultPrng.init(seed);
    const r = rng.random();
    const s = try Sound.init(4096);
    defer s.deinit();
    var x = s.x;
    for (0..12) |round| {
        s.fill();
        for (1..@intCast(b.e.params)) |k| if (round > 0) b.e.set(b.e, @intCast(k), switch (r.uintLessThan(u32, 4)) {
            0 => 0,
            1 => 1,
            else => r.float(f32),
        });
        if (Device.about.instrument) b.midi(0, .{ 0x90, @intCast(36 + round * 3), 100 });
        time.flags ^= abi.Time.playing;
        b.run(&x, &.{ 32, 64, 96, 128, 192, 512, 1 });
        try t.expect(try s.loudest() <= 80);
    }
}
test "whatever its settings are, nothing that comes out is broken" {
    inline for (kinds, 0..) |kind, i| {
        errdefer std.debug.print("It is {t}.\n", .{kind});
        try wild(Effect(kind), i);
    }
}
test "the same goes for instruments" {
    inline for (synths, 0..) |word, i| {
        errdefer std.debug.print("It is {s}.\n", .{word});
        try wild(Synth(word), i);
    }
}

fn returns(comptime Device: type) !void {
    const a = try Box.load(Device);
    defer a.close();
    const b = try Box.load(Device);
    defer b.close();
    var rng = std.Random.DefaultPrng.init(5);
    for (0..@intCast(a.e.params)) |k| a.e.set(a.e, @intCast(k), rng.random().float(f32));
    var ptr: ?[*]u8 = null;
    const n = a.ask(op.get_chunk, 0, 0, @ptrCast(&ptr), 0);
    try t.expect(n > 0);
    const text = try t.allocator.dupe(u8, ptr.?[0..@intCast(n)]);
    defer t.allocator.free(text);
    try t.expectEqual(1, b.ask(op.set_chunk, 0, n, text.ptr, 0));
    var one: [64]u8 = undefined;
    var two: [64]u8 = undefined;
    for (0..@intCast(a.e.params)) |i| {
        const k: i32 = @intCast(i);
        try t.expectApproxEqAbs(a.e.get(a.e, k), b.e.get(b.e, k), 1e-6);
        try t.expectEqualStrings(a.text(op.param_text, k, &one), b.text(op.param_text, k, &two));
    }
    // What belongs to somebody else changes nothing.
    const before = b.e.get(b.e, 1);
    for ([_][]const u8{ "x", "Symbiosis MPC 1\n", "Symbiosis MPC 1\nnobody\n0.5\n", "Symbiosis MPC 1\n" ++ Device.about.word ++ "\n2\n" }) |bad| {
        try t.expectEqual(0, b.ask(op.set_chunk, 0, @intCast(bad.len), @constCast(bad.ptr), 0));
        try t.expectEqual(before, b.e.get(b.e, 1));
    }
    // Nor does one that ends too early break anything.
    for (0..8) |i| {
        _ = b.ask(op.set_chunk, 0, @intCast(text.len * i / 8), text.ptr, 0);
        for (0..@intCast(b.e.params)) |k| {
            const x = b.e.get(b.e, @intCast(k));
            try t.expect(x >= 0 and x <= 1);
        }
    }
}
test "a project gets back what it saved" {
    inline for (kinds) |kind| {
        errdefer std.debug.print("It is {t}.\n", .{kind});
        try returns(Effect(kind));
    }
    inline for (synths) |word| try returns(Synth(word));
}

test "the level glides, and the push that every MPC gives it is not heard" {
    const b = try Box.load(Effect(.utility));
    defer b.close();
    const s = try Sound.init(8192);
    defer s.deinit();
    var x = s.x;
    for (x) |c| @memset(c, 0.5);
    b.run(&x, &.{128});
    // At its beginning it changes nothing.
    try t.expectApproxEqAbs(0.5, x[0][8000], 1e-6);
    var buf: [64]u8 = undefined;
    try t.expectEqualStrings("LEVEL", b.text(op.param_name, 0, &buf));
    try t.expectEqualStrings("0.0 dB", b.text(op.param_text, 0, &buf));
    b.play();
    for (x) |c| @memset(c, 0.5);
    b.run(&x, &.{128});
    for (x[0]) |v| try t.expectApproxEqAbs(0.5, v, 1e-5);
    b.e.set(b.e, 0, 0);
    for (x) |c| @memset(c, 0.5);
    b.run(&x, &.{ 128, 32, 1 });
    var before: f32 = 0.5;
    for (x[0]) |v| {
        try t.expect(v <= before + 1e-6 and before - v < 0.01);
        before = v;
    }
    try t.expectEqual(0, x[0][8191]);
    try t.expectEqualStrings("-inf dB", b.text(op.param_text, 0, &buf));
}

test "notes play when they are due, and end" {
    inline for (synths[0..2]) |word| {
        errdefer std.debug.print("It is {s}.\n", .{word});
        const b = try Box.load(Synth(word));
        defer b.close();
        const s = try Sound.init(512);
        defer s.deinit();
        var x = s.x;
        for (0..20) |_| b.run(&x, &.{512});
        try t.expect(try s.loudest() < 1e-4);
        b.midi(300, .{ 0x90, 48, 110 });
        b.run(&x, &.{512});
        for (x[0][0..300]) |v| try t.expect(@abs(v) < 1e-4);
        var most = try s.loudest();
        for (0..20) |_| {
            b.run(&x, &.{ 64, 32, 128 });
            most = @max(most, try s.loudest());
        }
        try t.expect(most > 0.01);
        b.midi(0, .{ 0x80, 48, 0 });
        for (0..600) |_| b.run(&x, &.{512});
        try t.expect(try s.loudest() < 1e-3);
    }
}

test "it answers what an MPC wants to know" {
    const b = try Box.load(Effect(.compressor));
    defer b.close();
    const s = try Box.load(Synth("sh101"));
    defer s.close();
    var buf: [64]u8 = undefined;
    try t.expectEqualStrings("Boa Compressor", b.text(op.name, 0, &buf));
    try t.expectEqualStrings("Symbiosis", b.text(op.maker, 0, &buf));
    try t.expectEqualStrings("MIX", b.text(op.param_name, 1, &buf));
    try t.expectEqualStrings("THRESH", b.text(op.param_name, 2, &buf));
    try t.expectEqualStrings("-18.0", b.text(op.param_text, 2, &buf));
    try t.expectEqual(1, b.ask(op.category, 0, 0, null, 0));
    try t.expectEqual(2, s.ask(op.category, 0, 0, null, 0));
    const word: [:0]const u8 = "receiveVstMidiEvent";
    try t.expectEqual(-1, b.ask(op.can, 0, 0, @constCast(word.ptr), 0));
    try t.expectEqual(1, s.ask(op.can, 0, 0, @constCast(word.ptr), 0));
    try t.expectEqual(2, b.e.inputs);
    try t.expectEqual(0, s.e.inputs);
    try t.expect(s.e.flags & abi.Flags.synth != 0 and b.e.flags & abi.Flags.synth == 0);
    var pin: abi.Pin = .{};
    try t.expectEqual(1, b.ask(op.input_pin, 1, 0, &pin, 0));
    try t.expectEqual(0, b.ask(op.input_pin, 2, 0, &pin, 0));
    try t.expectEqual(0, s.ask(op.input_pin, 0, 0, &pin, 0));
    try t.expectEqual(1, b.ask(op.program_name_at, 0, 0, &buf, 0));
    try t.expectEqual(0, b.ask(op.program_name_at, 1, 0, &buf, 0));
    // Numbers that belong to no setting, and an empty buffer.
    b.e.set(b.e, 9999, 1);
    b.e.set(b.e, -1, 1);
    b.e.set(b.e, 2, std.math.nan(f32));
    try t.expectEqual(0, b.e.get(b.e, 9999));
    b.e.process(b.e, null, null, 64);
    try t.expectEqual(0, b.ask(op.automatable, 9999, 0, null, 0));
    // The sound of the limiter comes out later when it looks further ahead.
    const l = try Box.load(Effect(.limiter));
    defer l.close();
    const early = l.e.late;
    for (1..@intCast(l.e.params)) |k| if (std.mem.eql(u8, l.text(op.param_name, @intCast(k), &buf), "LOOK")) {
        try t.expectEqual(0, l.ask(op.automatable, @intCast(k), 0, null, 0));
        l.e.set(l.e, @intCast(k), 1);
        try t.expect(l.e.late != early);
    };
}

test "somebody turns, saves and loads while it plays" {
    inline for (.{ Effect(.echo), Synth("sh101") }) |Device| {
        const b = try Box.load(Device);
        defer b.close();
        const Flag = std.atomic.Value(bool);
        var done = Flag.init(false);
        var broken = Flag.init(false);
        const audio = try std.Thread.spawn(.{}, struct {
            fn f(box: Box, over: *Flag, bad: *Flag) void {
                time = .{ .flags = abi.Time.has_beat | abi.Time.has_tempo | abi.Time.playing };
                var l: [128]f32 = undefined;
                var r: [128]f32 = undefined;
                var n: u32 = 0;
                while (!over.load(.acquire)) : (n +%= 1) {
                    @memset(&l, 0.1);
                    @memset(&r, 0.1);
                    if (Device.about.instrument and n % 64 == 0) box.midi(5, .{ if (n % 128 == 0) 0x90 else 0x80, 50, 100 });
                    var x = [2][]f32{ &l, &r };
                    box.run(&x, &.{128});
                    for (l) |v| if (!std.math.isFinite(v)) bad.store(true, .release);
                }
            }
        }.f, .{ b, &done, &broken });
        var rng = std.Random.DefaultPrng.init(3);
        var buf: [64]u8 = undefined;
        for (0..60) |_| {
            for (0..@intCast(b.e.params)) |k| {
                b.e.set(b.e, @intCast(k), rng.random().float(f32));
                _ = b.text(op.param_text, @intCast(k), &buf);
            }
            var ptr: ?[*]u8 = null;
            const n = b.ask(op.get_chunk, 0, 0, @ptrCast(&ptr), 0);
            const text = try t.allocator.dupe(u8, ptr.?[0..@intCast(n)]);
            defer t.allocator.free(text);
            try t.expectEqual(1, b.ask(op.set_chunk, 0, n, text.ptr, 0));
        }
        done.store(true, .release);
        audio.join();
        try t.expect(!broken.load(.acquire));
    }
}
