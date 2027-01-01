//! Local Motion comparison. Render a fresh Morph from clip zero, independent
//! of the live graph, its playhead, plug-ins and any recording input.
const std = @import("std");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const sig = @import("../../rack/signal.zig");
const Curves = @import("../../rack/track.zig").Curves;
const Sound = Module.Tape.Sound;

pub const Lane = struct { knob: Curves.Knob, points: [5]Curves.Point };
pub fn render(s: *const Session, k: Curves.Knob, proposal: ?[]const Curves.Point) !*Sound {
    return renderMany(s, k, proposal, &.{});
}

pub fn renderMany(s: *const Session, k: Curves.Knob, proposal: ?[]const Curves.Point, lanes_to_hear: []const Lane) !*Sound {
    const source = s.patch.find(k.id) orelse return error.NoClip;
    const slot = s.slot() orelse return error.NoClip;
    const clip = &slot.clip;
    if (source.kind != .cl1_morph or clip.notes().len == 0 or clip.notes().len > 256) return error.NoClip;
    const rate = s.engine.rate;
    const tempo = s.engine.speed();
    const per = tempo * 960 / (60 * rate);
    const length = @ceil(@as(f64, @floatFromInt(clip.length())) / per);
    if (!(length > 0 and length <= rate * 12)) return error.TooLong;
    const alloc = s.engine.alloc;
    const m = try Module.create(alloc, .cl1_morph, source.id, @floatCast(rate));
    defer m.release();
    const lanes = s.opened().?.curves();
    var curves: [Module.Cl1Morph.params.len][]const Curves.Point = @splat(&.{});
    for (&curves, 0..) |*curve, i| {
        m.set(i, s.hands.standing(source, i));
        if (lanes.lookup(.{ .id = k.id, .index = @intCast(i) })) |w| curve.* = lanes.of(w);
    }
    if (proposal) |points| curves[k.index] = points;
    for (lanes_to_hear) |*lane| curves[lane.knob.index] = &lane.points;
    const frames = try alloc.alloc(sig.Pair, @intFromFloat(length));
    {
        errdefer alloc.free(frames);
        const input = try alloc.create(Module.Inputs);
        defer alloc.destroy(input);
        input.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        var list = sig.Notes{};
        input.notes[0] = &list;
        var start: usize = 0;
        while (start < frames.len) : (start += sig.block) {
            const end = @min(frames.len, start + sig.block);
            const tick = @as(f64, @floatFromInt(start)) * per;
            for (curves, 0..) |curve, i| if (curve.len != 0) {
                m.ride(i, Curves.shareOf(Curves.at(curve, tick)), start, 0);
            };
            list.clear();
            for (clip.notes()) |note| {
                if (note.condition != 0 or note.repeats != 1 or note.chance != 100) return error.Conditional;
                for ([_]bool{ true, false }) |on| {
                    const at = note.start +| if (on) @as(u32, 0) else note.length;
                    const frame: usize = @intFromFloat(@round(@as(f64, @floatFromInt(at)) / per));
                    if (frame < start or frame >= end) continue;
                    if (!list.push(.{ .frame = @intCast(frame - start), .lane = note.lane, .drum = false, .on = on, .pitch = note.pitch, .velocity = if (on) note.velocity else 0 })) return error.Dense;
                }
            }
            const ctx = sig.Context{ .rate = rate, .tempo = tempo, .playing = true, .jump = start == 0, .position = tick, .increment = per, .frames = end - start };
            m.process(input, &ctx, 0, end - start);
            @memcpy(frames[start..end], m.out[0].audio.data[0][0 .. end - start]);
        }
        const fade = @min(frames.len, 128);
        for (frames[frames.len - fade ..], 0..) |*sample, i| sample.* *= sig.both(@as(f32, @floatFromInt(fade - 1 - i)) / @as(f32, @floatFromInt(fade)));
    }
    return Sound.init(alloc, "CL1 Motion", @floatCast(rate), frames);
}
