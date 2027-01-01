//! Exercise both effects through the actual macOS CLAP bundle.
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
fn size(_: *const a.Input) callconv(.c) u32 {
    return 0;
}
fn get(_: *const a.Input, _: u32) callconv(.c) ?*const a.Header {
    return null;
}
const Audio = extern struct { channels: [*]const [*]f32, doubles: ?*anyopaque = null, count: u32 = 2, latency: u32 = 0, constant: u64 = 0 };
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const path: [*:0]const u8 = if (args.len > 1) args[1].ptr else "zig-out/cl1-fx/Symbiosis.clap/Contents/MacOS/Symbiosis";
    const lib = dlopen(path, 2) orelse return error.Bundle;
    const e: *const a.Entry = @ptrCast(@alignCast(dlsym(lib, "clap_entry") orelse return error.Entry));
    if (!e.init(path)) return error.Init;
    defer e.deinit();
    const f: *const a.Factory = @ptrCast(@alignCast(e.get_factory("clap.plugin-factory").?));
    const host = a.Host{ .name = "C4 and D1 probe", .vendor = "CL1", .url = "", .host_version = "1", .get_extension = ext, .request_restart = ignore, .request_process = ignore, .request_callback = ignore };
    for ([_]a.String{ "com.deastrobooking.symbiosis.c4_forge", "com.deastrobooking.symbiosis.d1_pressure" }, 0..) |id, index| {
        const p = f.create(f, &host, id) orelse return error.Factory;
        defer p.destroy(p);
        if (!p.init(p)) return error.Plugin;
        const params: *const a.Params = @ptrCast(@alignCast(p.get_extension(p, "clap.params").?));
        const count = params.count(p);
        if (count < ([_]u32{ 16, 14 })[index]) return error.Parameters;
        if (!p.activate(p, 48000, 1, 120)) return error.Activate;
        defer p.deactivate(p);
        if (!p.start_processing(p)) return error.Start;
        defer p.stop_processing(p);
        var x: [2][120]f32 = undefined;
        var y: [2][120]f32 = undefined;

        var side: [2][120]f32 = @splat(@splat(0));
        const in = [_]Audio{ .{ .channels = &.{ &x[0], &x[1] } }, .{ .channels = &.{ &side[0], &side[1] } } };
        var out = Audio{ .channels = &.{ &y[0], &y[1] } };
        const events = a.Input{ .ctx = null, .size = size, .get = get };
        const replies = a.Output{ .ctx = null, .push = push };

        var quiet_key_peak: f32 = 0;
        var peak: f32 = 0;
        var difference: f32 = 0;
        for (0..160) |block| {
            for (0..120) |i| {
                x[0][i] = 0.4 * @sin(@as(f32, @floatFromInt(block * 120 + i)) * 0.04);
                x[1][i] = x[0][i];
                // The host wrapper treats never-active side buses as disconnected.
                // Prime the key below threshold before testing silence.
                side[0][i] = if (block == 0) 0.001 else if (block >= 40) 0.9 else 0;
                side[1][i] = side[0][i];
            }
            @memset(&y, @splat(std.math.nan(f32)));
            const transport = a.Transport{ .flags = 19, .beats = @intCast(block * 2147483648 / 200) };
            const process = a.Process{ .frames_count = 120, .transport = &transport, .audio_inputs = &in, .audio_outputs = &out, .audio_inputs_count = @intCast(index + 1), .audio_outputs_count = 1, .in_events = &events, .out_events = &replies };
            if (p.process(p, &process) == 0) return error.Process;

            for (y, 0..) |channel, c| for (channel, 0..) |v, i| {
                if (!std.math.isFinite(v)) return error.Unstable;
                if (block > 10 and block < 40) quiet_key_peak = @max(quiet_key_peak, @abs(v));
                if (block > 80) {
                    peak = @max(peak, @abs(v));
                    difference += @abs(v - x[c][i]);
                }
            };
        }
        std.debug.print("{s} controls {d}, initial peak {d:.4}, final peak {d:.4}\n", .{ std.mem.span(id), count, quiet_key_peak, peak });
        if (peak < 0.001 or difference < 1 or (index == 1 and (quiet_key_peak < 0.39 or peak > 0.2))) return error.Audio;
    }
}
