const im = @import("imitation.zig");
pub const Motif = struct { id: []const u8, steps: []const im.MotifStep };
fn n(d: i16, t: u32) im.MotifStep {
    return .{ .degree = d, .ticks = t };
}
fn rest(t: u32) im.MotifStep {
    return .{ .degree = null, .ticks = t };
}
pub const catalog = [_]Motif{
    .{ .id = "scalar_subject", .steps = &.{ n(0, 960), n(1, 480), n(2, 480), n(3, 960), n(2, 960) } },
    .{ .id = "thirds_subject", .steps = &.{ n(0, 480), n(2, 480), n(1, 480), n(3, 480), n(2, 960), n(0, 960) } },
    .{ .id = "arch", .steps = &.{ n(0, 480), n(2, 480), n(4, 960), n(3, 480), n(1, 480), n(0, 960) } },
    .{ .id = "descending_answer", .steps = &.{ n(4, 960), n(3, 480), n(2, 480), n(1, 960), n(0, 960) } },
    .{ .id = "syncopated_subject", .steps = &.{ rest(480), n(0, 960), n(2, 480), n(3, 720), n(1, 240), n(0, 960) } },
    .{ .id = "pedal_figure", .steps = &.{ n(0, 480), n(4, 480), n(0, 480), n(3, 480), n(0, 480), n(2, 480), n(0, 960) } },
    .{ .id = "minor_lament", .steps = &.{ n(0, 960), n(-1, 960), n(-2, 960), n(-3, 960) } },
    .{ .id = "leap_fill", .steps = &.{ n(0, 960), n(5, 480), n(4, 480), n(3, 480), n(2, 480), n(1, 480), n(0, 480) } },
    .{ .id = "turn_subject", .steps = &.{ n(0, 960), n(1, 240), n(0, 240), n(-1, 240), n(0, 240), n(2, 960), n(1, 960) } },
    .{ .id = "call_response", .steps = &.{ n(0, 480), n(2, 480), n(4, 960), rest(480), n(3, 480), n(1, 960) } },
    .{ .id = "dotted_subject", .steps = &.{ n(0, 720), n(1, 240), n(2, 720), n(3, 240), n(4, 960), n(2, 960) } },
    .{ .id = "triple_meter", .steps = &.{ n(0, 960), n(2, 480), n(1, 480), n(3, 960) } },
    .{ .id = "ostinato", .steps = &.{ n(0, 240), rest(240), n(0, 240), n(2, 240), n(1, 240), rest(240), n(0, 240), n(3, 240) } },
    .{ .id = "chromatic_canvas", .steps = &.{ n(0, 480), n(1, 480), n(2, 960), n(-1, 480), n(-2, 480), n(0, 960) } },
    .{ .id = "pentatonic_arc", .steps = &.{ n(0, 480), n(1, 480), n(3, 960), n(2, 480), n(1, 480), n(0, 960) } },
    .{ .id = "techno_subject", .steps = &.{ n(0, 240), rest(240), n(3, 240), n(0, 240), n(2, 240), n(0, 240), rest(240), n(-1, 240) } },
};
