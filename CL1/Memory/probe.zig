//! Load the actual macOS CLAP bundle and test live, frozen, auto and stopped output.
const std = @import("std");
const a = @import("abi");
extern "c" fn dlopen([*:0]const u8, c_int) ?*anyopaque;
extern "c" fn dlsym(*anyopaque, [*:0]const u8) ?*anyopaque;
fn ignore(_: *const a.Host) callconv(.c) void {}
fn ext(_: *const a.Host, _: a.String) callconv(.c) ?*const anyopaque {
    return null;
}
fn push(_: *const a.Output, _: *const a.Header) callconv(.c) bool {
    return true;
}
var data: [2]a.ParamValue = undefined;
var n: u32 = 0;
fn size(_: *const a.Input) callconv(.c) u32 {
    return n;
}
fn get(_: *const a.Input, i: u32) callconv(.c) ?*const a.Header {
    return &data[i].header;
}
const Audio = extern struct { channels: [*]const [*]f32, doubles: ?*anyopaque = null, count: u32 = 2, latency: u32 = 0, constant: u64 = 0 };
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const path: [*:0]const u8 = if (args.len > 1) args[1].ptr else "zig-out/cl1/Symbiosis.clap/Contents/MacOS/Symbiosis";
    const lib = dlopen(path, 2) orelse return error.Bundle;
    const e: *const a.Entry = @ptrCast(@alignCast(dlsym(lib, "clap_entry") orelse return error.Entry));
    if (!e.init(path)) return error.Init;
    defer e.deinit();
    const f: *const a.Factory = @ptrCast(@alignCast(e.get_factory("clap.plugin-factory").?));
    const host = a.Host{ .name = "R2 probe", .vendor = "CL1", .url = "", .host_version = "1", .get_extension = ext, .request_restart = ignore, .request_process = ignore, .request_callback = ignore };
    const p = f.create(f, &host, "com.deastrobooking.symbiosis.cl1_memory") orelse return error.Factory;
    defer p.destroy(p);
    if (!p.init(p)) return error.Plugin;
    const params: *const a.Params = @ptrCast(@alignCast(p.get_extension(p, "clap.params").?));
    var mode: ?u32 = null;

    for (0..params.count(p)) |i| {
        var info: a.ParamInfo = undefined;
        if (!params.get_info(p, @intCast(i), &info)) return error.Params;
        const name = std.mem.sliceTo(&info.name, 0);
        if (std.ascii.endsWithIgnoreCase(name, "mode")) mode = info.id;
    }
    if (mode == null) return error.MissingControls;
    if (!p.activate(p, 48000, 1, 120)) return error.Activate;
    defer p.deactivate(p);
    if (!p.start_processing(p)) return error.Start;
    defer p.stop_processing(p);
    var x: [2][120]f32 = undefined;
    var y: [2][120]f32 = undefined;
    const in = Audio{ .channels = &.{ &x[0], &x[1] } };
    var out = Audio{ .channels = &.{ &y[0], &y[1] } };
    const events = a.Input{ .ctx = null, .size = size, .get = get };
    const replies = a.Output{ .ctx = null, .push = push };
    var peaks: [6]f32 = @splat(0);
    for (0..300) |block| {
        const section = block / 50;
        n = 0;
        if (block % 50 == 0 and section != 4) {
            data[0] = .{ .id = mode.?, .value = ([_]f64{ 1, 2, 0, 3, 3, 0 })[section] };

            n = 1;
        }
        for (0..120) |i| {
            const j = (block % 50) * 120 + i;
            x[0][i] = if ((section == 0 or section == 3) and j >= 1500 and j < 2250) (if (j % 2 == 0) @as(f32, 0.24) else -0.24) else 0;
            x[1][i] = x[0][i];
        }
        const transport = a.Transport{ .flags = 19, .beats = @intCast(block * 2147483648 / 200) };
        const process = a.Process{ .frames_count = 120, .transport = &transport, .audio_inputs = &in, .audio_outputs = &out, .audio_inputs_count = 1, .audio_outputs_count = 1, .in_events = &events, .out_events = &replies };
        if (p.process(p, &process) == 0) return error.Process;
        for (y) |channel| for (channel) |v| {
            if (!std.math.isFinite(v)) return error.Unstable;
            peaks[section] = @max(peaks[section], @abs(v));
        };
    }
    std.debug.print("CLAP peak levels, listen / hold / stop / auto input / auto repeat / stop = {any}\n", .{peaks});
    if (peaks[0] < 0.1 or peaks[1] < 0.05 or peaks[2] != 0 or peaks[3] < 0.1 or peaks[4] < 0.05 or peaks[5] != 0) return error.Audio;

    // Identical four-second diagnostic input for each pass. No imported audio.
    const frames = 48000 * 12;
    const wav = try init.arena.allocator().alloc(u8, 44 + 4 * frames);
    @memcpy(wav[0..4], "RIFF");
    @memcpy(wav[8..16], "WAVEfmt ");
    @memcpy(wav[36..40], "data");
    for ([_]usize{ 4, 16, 24, 28, 40 }, [_]u32{ 36 + 4 * frames, 16, 48000, 192000, 4 * frames }) |k, v| std.mem.writeInt(u32, wav[k..][0..4], v, .little);
    for ([_]usize{ 20, 22, 32, 34 }, [_]u16{ 1, 2, 4, 16 }) |k, v| std.mem.writeInt(u16, wav[k..][0..2], v, .little);
    for (0..3) |pass| {
        var seed: u32 = 82;
        for (0..1600) |block| {
            n = 0;
            if (block == 0) {
                data[0] = .{ .id = mode.?, .value = ([_]f64{ 0, 3, 4 })[pass] };

                n = 1;
            }
            for (0..120) |i| {
                seed = seed *% 1664525 +% 1013904223;
                const j = block * 120 + i;
                const t = @as(f32, @floatFromInt(j)) / 48000;
                const pulse = @as(f32, @floatFromInt(j % 24000)) / 48000;
                const noise = @as(f32, @floatFromInt(seed >> 8)) / 8388608 - 1;
                // Offset transients let the three bands answer at different moments.
                const bar = j / 24000;
                const low = if (bar % 4 == 0) 0.28 * @exp(-9 * pulse) * @sin(2 * std.math.pi * 80 * t) else 0;
                const ring = if (bar % 3 != 1 and pulse > 0.047) 0.22 * @exp(-25 * (pulse - 0.047)) * @sin(2 * std.math.pi * 680 * t) else 0;
                const hiss = if (bar % 2 == 0 and pulse > 0.078) 0.33 * @exp(-60 * (pulse - 0.078)) * noise else 0;
                x[0][i] = low + ring + hiss * 0.65;
                x[1][i] = low + ring * 0.65 + hiss;
            }
            const transport = a.Transport{ .flags = 19, .beats = @intCast(block * 2147483648 / 200) };
            const process = a.Process{ .frames_count = 120, .transport = &transport, .audio_inputs = &in, .audio_outputs = &out, .audio_inputs_count = 1, .audio_outputs_count = 1, .in_events = &events, .out_events = &replies };
            if (p.process(p, &process) == 0) return error.Process;
            for (y, 0..) |channel, ch| for (channel, 0..) |v, i| {
                if (!std.math.isFinite(v) or @abs(v) > 1) return error.Unstable;
                const index = 44 + 4 * ((pass * 1600 + block) * 120 + i) + 2 * ch;
                std.mem.writeInt(i16, wav[index..][0..2], @intFromFloat(v * 32767), .little);
            };
        }
    }
    if (std.mem.eql(u8, wav[44..][0..768000], wav[768044..][0..768000])) return error.DryOnly;
    if (std.mem.eql(u8, wav[768044..][0..768000], wav[1536044..])) return error.NoWeave;
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = if (args.len > 2) args[2] else "CL1/Memory/R2.wav", .data = wav });
}
