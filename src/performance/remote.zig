//! The other end of native.zig: a song that plays on another computer looks like one
//! that plays here, so the same panel shows and plays both.
const std = @import("std");
const control = @import("control");
const wire = control.wire;
const Device = control.Device;
const Control = @import("control.zig");

pub fn view(d: *const Device) Control.View {
    const x = &d.state;
    const T = wire.What;
    var v = Control.View{
        .playing = x.song.playing,
        .muted = x.song.muted,
        .number = x.song.track,
        .channel = x.song.channel,
        .master = x.song.master,
        .level = share(x.levels.track, Control.track_max),
        .main = share(x.levels.main, Control.master_max),
        .scenes = x.scenes.filled,
        .selected = if (x.scenes.playing < 16) x.scenes.playing else null,
        .peak = @min(100, x.meters.peak),
        .input = @min(100, x.meters.input),
        .surface_bank = @truncate(x.banks.knobs),
        .bank_name = .from(x.texts[T.bank].text()),
        .mix_bank = x.banks.mix,
        .mix_banks = x.banks.mixes,
        .steps = .{
            .available = x.steps.valid != 0,
            .enabled = x.steps.enabled,
            .reason = .from(x.texts[T.lane].text()),
            .lane = .from(x.texts[T.lane].text()),
            // How many there are is not told, so there is always another one.
            .lanes = 2,
            .page = x.steps.page,
            .pages = x.steps.pages,
            .count = 16,
            .valid = x.steps.valid,
            .on = x.steps.on,
            .current = if (x.cursor < 16) @intCast(x.cursor) else null,
        },
    };
    const name = x.texts[T.track].text();
    @memcpy(v.name[0..name.len], name);
    v.len = name.len;
    for (&v.slots, &x.slots, 0..) |*to, *from, i| {
        if (from.kind == .empty) continue;
        to.* = .{
            .active = true,
            .kind = switch (from.kind) {
                .empty => unreachable,
                .knob => .knob,
                .fader => .fader,
                .button => .button,
            },
            .value = share(from.value, 127),
            .name = .from(x.texts[T.slot + i].text()),
            .display = .from(x.texts[T.value + i].text()),
        };
    }
    for (&v.strips, &x.strips, 0..) |*to, *from, i| to.* = .{ .id = from.id, .level = share(from.level, Control.track_max), .muted = from.muted, .name = .from(x.texts[T.strip + i].text()) };
    return v;
}
fn share(v: u16, all: u8) u8 {
    return @intCast((@as(u32, v) * all + 32767) / 65535);
}
fn whole(v: u8, all: u8) u16 {
    return @intCast((@as(u32, @min(v, all)) * 65535 + all / 2) / all);
}

/// What was touched here happens there. False if it had to be left out.
pub fn send(d: *Device, a: Control.Action) bool {
    return switch (a) {
        .play => press(d, .play),
        .stop => press(d, .stop),
        .toggle => press(d, .toggle),
        .panic => press(d, .panic),
        .previous => press(d, .previous),
        .next => press(d, .next),
        .launch => press(d, .launch),
        .sequence => press(d, .sequence),
        .select => |id| d.push(.{ .select = id }),
        .scene => |i| i < 16 and d.push(.{ .scene = @intCast(i) }),
        .mute => |id| d.push(.{ .mute = id }),
        .level => |x| d.level(x.id, whole(x.value, if (x.id == d.state.song.master) Control.master_max else Control.track_max)),
        .nudge => |x| d.push(.{ .nudge = .{ .id = x.id, .steps = x.steps } }),
        .key => |k| note(d, k.pitch, k.velocity),
        .surface_bank => |i| d.push(.{ .bank = i }),
        // The bank may have changed there while the finger was down here.
        .parameter => |x| x.bank == d.state.banks.knobs and d.set(x.slot, whole(x.value, 127)),
        .mix_bank => |by| d.push(.{ .mix_bank = by }),
        .step => |i| d.step(i),
        .step_page => |by| d.push(.{ .step_page = by }),
        .lane => |by| d.push(.{ .lane = by }),
    };
}
/// A key, or its end with velocity 0.
pub fn note(d: *Device, pitch: u7, velocity: u7) bool {
    return d.push(.{ .midi = .{ .status = if (velocity > 0) 0x90 else 0x80, .a = pitch, .b = velocity } });
}
fn press(d: *Device, what: wire.Press) bool {
    return d.push(.{ .press = what });
}

test "a fader keeps its place on the way there and back" {
    for (0..Control.track_max + 1) |i| try std.testing.expectEqual(i, share(whole(@intCast(i), Control.track_max), Control.track_max));
    for (0..128) |i| try std.testing.expectEqual(i, share(whole(@intCast(i), 127), 127));
}
