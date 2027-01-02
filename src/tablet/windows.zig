//! Win32 provides pointer events and a DIB. The instrument, panel and
//! authenticated Nearby connection are the same ones used on mobile.
const std = @import("std");
const Tablet = @import("tablet.zig");
const control = @import("control");
const drivers = @import("drivers");
const alloc = std.heap.c_allocator;
extern fn tablet_begin(seed: *[20]u8) c_int;
extern fn tablet_run(tablet: *Tablet, audio: ?*drivers.State, network: c_int) void;
extern fn tablet_finish() void;
extern fn tablet_now() u64;

pub fn main() void {
    var seed: [20]u8 = undefined;
    const connected = tablet_begin(&seed) != 0;
    defer tablet_finish();
    var stream = drivers.Stream.open(alloc, .wasapi, .{}) catch null;
    const rate = if (stream) |out| out.got().rate else 48000;
    const t = Tablet.create(alloc, @floatFromInt(rate), if (connected) .{
        .name = "Windows tablet",
        .id = std.mem.readInt(u64, seed[0..8], .little),
        .code = control.Seal.make(seed[8..20].*),
    } else null) catch {
        if (stream) |out| out.stop();
        return;
    };
    defer t.destroy();
    if (stream) |out| out.start(.{ .context = t, .fill = render }) catch {
        out.stop();
        stream = null;
    };
    defer if (stream) |out| out.stop();
    tablet_run(t, if (stream) |out| out.state() else null, @intFromBool(t.station != null));
    t.release(tablet_now());
}

fn render(raw: *anyopaque, out: []f32, channels: u32, late: u32) void {
    const t: *Tablet = @ptrCast(@alignCast(raw));
    const now = tablet_now();
    if (channels == 2) return t.render(out, now, late);
    @memset(out, 0);
    if (channels == 0) return;
    var pair: [2048]f32 = undefined;
    var at: usize = 0;
    const frames = out.len / channels;
    while (at < frames) {
        const n = @min(pair.len / 2, frames - at);
        t.render(pair[0 .. 2 * n], now, late +| @as(u32, @intCast(at)));
        for (0..n) |i| {
            const base = (at + i) * channels;
            if (channels == 1) {
                out[base] = (pair[i * 2] + pair[i * 2 + 1]) / 2;
            } else {
                out[base..][0..2].* = pair[i * 2 ..][0..2].*;
            }
        }
        at += n;
    }
}

export fn sym_tablet_pointer(t: *Tablet, id: u32, x: f64, y: f64, phase: u32) void {
    const action: Tablet.Phase = switch (phase) {
        0 => .down,
        1 => .move,
        2 => .up,
        else => .cancel,
    };
    t.pointer(@as(usize, id) + 1, x, y, action, tablet_now());
}

export fn sym_tablet_release(t: *Tablet) void {
    t.release(tablet_now());
}

export fn sym_tablet_audio_lost(state: *drivers.State) c_int {
    return @intFromBool(state.lost.load(.acquire));
}

export fn sym_tablet_tick(t: *Tablet) c_int {
    return @intFromBool(t.tick(tablet_now()));
}

export fn sym_tablet_paint(t: *Tablet, w: u32, h: u32, pixels: [*]u32) void {
    t.paint(w, h, pixels[0 .. @as(usize, w) * h]);
}
