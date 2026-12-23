const cp = @import("polyphony/counterpoint.zig");
const im = @import("polyphony/imitation.zig");
const bridge = @import("polyphony/integration.zig");
const orch = @import("polyphony/orchestration.zig");
const oc = @import("polyphony/catalog.zig");
/// Strict two-voice mode uses the original solver, rather than claiming that
/// free imitation over a chord progression is species counterpoint.
pub const Result = struct { notes: []const im.Span, parts: []const orch.Part, duration: u32, optimal: bool, visited: u32 };
pub fn generate(cantus: []const u7, c: cp.Config, notes: []im.Span, part_buf: []orch.Part) !Result {
    var other: [cp.max_slots]u7 = undefined;
    const solved = try cp.solve(cantus, c, &other);
    const phrase = try bridge.speciesSpans(cantus, solved.notes, c.species, 1920, notes);
    // Broad keyboard ranges intentionally preserve exact interval register.
    const parts = try orch.buildParts(&.{ oc.get(.piano), oc.get(.harpsichord) }, part_buf);
    for (phrase) |n| if (n.midi < parts[n.voice].instrument.low or n.midi > parts[n.voice].instrument.high) return error.RangeImpossible;
    return .{ .notes = phrase, .parts = parts, .duration = @as(u32, @intCast(cantus.len)) * 1920, .optimal = solved.optimal, .visited = solved.visited };
}
