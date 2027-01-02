//! Offline factory-chain test. Run from the repository root using the
//! command in src/fx/Pedals/Modern/README.md. Reads only the four factory
//! directories and sends no output to an audio device or recording.
const std = @import("std");
const fx = @import("fx");
const Pair = fx.dsp.Pair;
const Echo = fx.Effect(.spiral_d2);
const Chorus = fx.Effect(.velvet_sky80);

fn Bank(comptime kind: fx.Kind) type {
    return struct {
        name: []const u8,
        values: [fx.Effect(kind).list.len]f32,
    };
}

fn readBank(comptime kind: fx.Kind, arena: std.mem.Allocator, io: std.Io, path: []const u8) ![]Bank(kind) {
    const Setting = struct { name: []const u8, value: i32 };
    const Preset = struct {
        symbiosis_preset: u32,
        device: struct { kind: []const u8, settings: []const Setting },
    };
    var bank: std.ArrayList(Bank(kind)) = .empty;
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".symbiosis-preset")) continue;
        errdefer std.debug.print("Could not use {s}/{s}\n", .{ path, entry.name });
        const raw = try dir.readFileAlloc(io, entry.name, arena, .limited(65536));
        const preset = try std.json.parseFromSliceLeaky(Preset, arena, raw, .{ .ignore_unknown_fields = true });
        if (preset.symbiosis_preset != 1 or !std.mem.eql(u8, preset.device.kind, @tagName(kind))) return error.WrongDevice;
        var sound: Bank(kind) = .{ .name = try arena.dupe(u8, std.fs.path.stem(entry.name)), .values = undefined };
        if (sound.values.len != preset.device.settings.len) return error.IncompleteSound;
        for (fx.Effect(kind).list, preset.device.settings, &sound.values) |spec, p, *v| {
            if (!std.mem.eql(u8, spec.name, p.name) or p.value < spec.min or p.value > spec.max) return error.BadSetting;
            v.* = @floatFromInt(p.value);
        }
        try bank.append(arena, sound);
    }
    if (bank.items.len == 0) return error.EmptyBank;
    return bank.items;
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const drives = try readBank(.cinder_x, arena, init.io, "src/fx/Pedals/Modern/CinderX/Presets");
    const metal = try readBank(.fang_x, arena, init.io, "src/fx/Pedals/Modern/FangX/Presets");
    const delays = try readBank(.spiral_d2, arena, init.io, "src/fx/Pedals/Modern/SpiralD2/Presets");
    const ensembles = try readBank(.velvet_sky80, arena, init.io, "src/fx/80s/VelvetSky80/Presets");
    try check(.cinder_x, arena, init.io, drives, delays, ensembles);
    try check(.fang_x, arena, init.io, metal, delays, ensembles);
}

fn check(comptime kind: fx.Kind, arena: std.mem.Allocator, io: std.Io, drives: []const Bank(kind), delays: []const Bank(.spiral_d2), ensembles: []const Bank(.velvet_sky80)) !void {
    const Drive = fx.Effect(kind);
    const alloc = std.heap.smp_allocator;
    const frames = 64;
    var clock = fx.Clock{ .rate = 48000, .tempo = 126, .frames = frames, .playing = true, .step = 126.0 / 60.0 / 48000.0 };
    var input: [frames]Pair = undefined;
    var x: [frames]Pair = undefined;
    var y: [frames]Pair = undefined;
    var z: [frames]Pair = undefined;
    var count: usize = 0;
    var over: usize = 0;
    var largest: f32 = 0;
    var quietest: f32 = 100;
    var quietest_tail: f32 = 100;
    const times = try arena.alloc(f64, drives.len * delays.len * ensembles.len);
    const blocks = 1200;
    for (drives) |drive| for (delays) |delay| for (ensembles) |ensemble| {
        errdefer std.debug.print("Failed on {s} / {s} / {s}\n", .{ drive.name, delay.name, ensemble.name });
        const a = try Drive.create(alloc, clock.rate);
        defer a.destroy(alloc);
        const b = try Echo.create(alloc, clock.rate);
        defer b.destroy(alloc);
        const c = try Chorus.create(alloc, clock.rate);
        defer c.destroy(alloc);
        if (Drive.behind(&drive.values, clock.rate) + Echo.behind(&delay.values, clock.rate) + Chorus.behind(&ensemble.values, clock.rate) != 23) return error.BadLatency;
        var peak: f32 = 0;
        var tail: f32 = 0;
        var noise: fx.dsp.Noise = .{};
        clock.position = 0;
        const start = std.Io.Clock.awake.now(io);
        for (0..blocks) |k| {
            for (&input) |*v| v.* = if (k < 240 and k % 70 < 28) .{ noise.next() * 0.15, noise.next() * 0.12 } else @splat(0);
            a.begin(&drive.values, &clock);
            a.run(&drive.values, &.{ .audio = &input, .clock = &clock }, &x, null);
            b.begin(&delay.values, &clock);
            b.run(&delay.values, &.{ .audio = &x, .clock = &clock }, &y, null);
            c.begin(&ensemble.values, &clock);
            c.run(&ensemble.values, &.{ .audio = &y, .clock = &clock }, &z, null);
            for (z) |out| {
                if (!std.math.isFinite(out[0] + out[1])) return error.NonFinite;
                const p = @reduce(.Max, @abs(out));
                peak = @max(peak, p);
                if (k > 300) tail = @max(tail, p);
            }
            clock.position += clock.step * frames;
        }
        const ns: f64 = @floatFromInt(start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds());
        times[count] = ns / blocks / 1000;
        if (peak > 1) {
            std.debug.print("Peak {d:.3} for {s} / {s} / {s}\n", .{ peak, drive.name, delay.name, ensemble.name });
            over += 1;
        }
        if (peak < 0.0001 or tail < 0.00001) return error.BadLevel;
        largest = @max(largest, peak);
        quietest = @min(quietest, peak);
        quietest_tail = @min(quietest_tail, tail);
        count += 1;
    };
    std.mem.sort(f64, times[0..count], {}, std.sort.asc(f64));
    std.debug.print(@tagName(kind) ++ " {d} combinations, {d} over unity, peaks {d:.4}..{d:.4}, min tail peak {d:.6}, median {d:.1} us / 64 frames, p95 {d:.1} us\n", .{ count, over, quietest, largest, quietest_tail, times[count / 2], times[(count * 95) / 100] });
    if (over != 0) return error.OverUnity;
}
