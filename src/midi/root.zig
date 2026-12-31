//! The built-in MIDI devices. Each takes notes in and gives notes out, and
//! stands between a track and its instrument. A device is a struct with a
//! `name`, `what` it is in a few words, other `words` to find it by, its
//! `params`, `note` for what comes in, `tick` if it acts by itself on any
//! frame, and `clear` for when its cables change.
const std = @import("std");
const flow = @import("flow.zig");
pub const Mpe = @import("expression.zig");
pub const Note = flow.Note;
pub const Notes = flow.Notes;
pub const Turn = flow.Turn;
pub const modulation = flow.modulation;
pub const pedal = flow.pedal;
pub const pressure = flow.pressure;
pub const bend = flow.bend;
pub const numbers = flow.numbers;
pub const Pedal = @import("pedal.zig");
pub const Phrase = @import("phrase.zig");
pub const Clock = flow.Clock;
pub const Param = flow.Param;
pub const lanes = flow.lanes;
const steps = @import("steps.zig");
const shape = @import("shape.zig");
const time = @import("time.zig");

/// The order of the menu.
pub const Kind = enum { arpeggiator, chord, scale, pitch, velocity, random, chance, note_length, note_echo, ratchet, euclid, flyway };
pub const count = std.enums.values(Kind).len;
pub fn Type(comptime kind: Kind) type {
    return switch (kind) {
        .arpeggiator => steps.Arpeggiator,
        .chord => shape.Chord,
        .scale => shape.Scale,
        .pitch => shape.Pitch,
        .velocity => shape.Velocity,
        .random => shape.Random,
        .chance => shape.Chance,
        .note_length => time.NoteLength,
        .note_echo => time.NoteEcho,
        .ratchet => time.Ratchet,
        .euclid => steps.Euclid,
        .flyway => @import("flyway.zig"),
    };
}
/// Every note, then one output for each lane.
pub const Out = [1 + lanes]*Notes;

pub fn Device(comptime kind: Kind) type {
    const T = Type(kind);
    return struct {
        state: T = .{},
        flow: flow.Flow = .{},
        /// The device is off, and the notes go straight through.
        off: bool = false,
        const Self = @This();
        fn clear(d: *Self) void {
            d.flow.silence();
            d.flow.weight = @splat(@splat(0));
            if (@hasDecl(T, "clear")) d.state.clear();
        }
        fn run(d: *Self, values: []const i32, in: []const *const Notes, clock: *const Clock, rewired: bool, off: bool, out: *const Out) void {
            const f = &d.flow;
            for (out) |o| o.clear();
            // Ordinary wheels go straight through. What belongs to one key follows the
            // notes that it makes.
            var gestures = false;
            for (in) |list| for (list.moves()) |t| {
                if (t.member.id != 0 or t.pitch != null) {
                    gestures = true;
                    continue;
                }
                _ = out[0].turn(t);
                _ = out[1 + @as(usize, @min(t.lane, lanes - 1))].turn(t);
            };
            f.out = out;
            f.frame = 0;
            defer f.now += clock.frames;
            if (rewired or off != d.off) d.clear();
            d.off = off;
            const v = flow.Reader(&T.params){ .v = values };
            const alone = !@hasDecl(T, "tick") or off;
            if (alone and !gestures and f.quiet(clock.frames)) {
                for (in) |list| {
                    if (list.count > 0) break;
                } else return;
            }
            for (0..clock.frames) |i| {
                f.frame = @intCast(i);
                f.due();
                // Releases come before attacks when several cables deliver on one frame.
                for ([_]bool{ false, true }) |on| for (in) |list| for (list.slice()) |n| {
                    if (n.frame != i or n.on != on) continue;
                    if (n.member.id != 0) {
                        // Preserve one key per member. Devices which generate
                        // further notes pass these gestures through untouched.
                        var event = n;
                        event.lane = @min(event.lane, lanes - 1);
                        if (on and !off and !n.drum) switch (kind) {
                            .pitch, .scale => event.pitch = T.map(v, n.pitch, clock) orelse continue,
                            .velocity => event.velocity = T.shaped(v, n.velocity, @as(f64, @floatFromInt(d.state.random.below(2001))) / 1000 - 1),
                            else => {},
                        };
                        f.memberKey(event);
                        continue;
                    }
                    const key = flow.Key{ .lane = @min(n.lane, lanes - 1), .pitch = n.pitch, .drum = n.drum };
                    f.source = n.pitch;
                    f.weight[key.lane][n.pitch] = 0;
                    if (!off) d.state.note(f, v, clock, key, on, n.velocity) else if (on) f.press(key, n.velocity) else f.lift(key);
                };
                if (gestures) for (in) |list| for (list.moves()) |t| {
                    if (t.frame != i) continue;
                    if (t.member.id == 0) {
                        if (t.pitch) |k| f.squeeze(@min(t.lane, lanes - 1), k, t.value);
                        continue;
                    }
                    const index = f.memberIndex(t.lane, t.member) orelse continue;
                    var y = t;
                    y.pitch = f.members[index].pitch;
                    _ = out[0].turn(y);
                    _ = out[1 + @as(usize, y.lane)].turn(y);
                };
                if (!alone) d.state.tick(f, v, clock);
            }
            if (gestures) for (out) |o| o.order();
        }
    };
}
pub const Any = blk: {
    const kinds = std.enums.values(Kind);
    var types: [kinds.len]type = undefined;
    var names: [kinds.len][]const u8 = undefined;
    for (kinds, &types, &names) |k, *t, *n| {
        t.* = *Device(k);
        n.* = @tagName(k);
    }
    break :blk @Union(.auto, Kind, &names, &types, &@splat(.{}));
};
pub fn create(alloc: std.mem.Allocator, kind: Kind) !Any {
    switch (kind) {
        inline else => |k| {
            const d = try alloc.create(Device(k));
            d.* = .{};
            return @unionInit(Any, @tagName(k), d);
        },
    }
}
pub fn destroy(d: Any, alloc: std.mem.Allocator) void {
    switch (d) {
        inline else => |x| alloc.destroy(x),
    }
}
/// One block. The values are in the order of `params`.
pub fn run(d: Any, values: []const i32, in: []const *const Notes, clock: *const Clock, rewired: bool, off: bool, out: *const Out) void {
    switch (d) {
        inline else => |x| x.run(values, in, clock, rewired, off, out),
    }
}
pub fn name(kind: Kind) []const u8 {
    return switch (kind) {
        inline else => |k| Type(k).name,
    };
}
pub fn what(kind: Kind) []const u8 {
    return switch (kind) {
        inline else => |k| Type(k).what,
    };
}
pub fn words(kind: Kind) []const u8 {
    return switch (kind) {
        inline else => |k| Type(k).words,
    };
}
pub fn params(kind: Kind) []const Param {
    return switch (kind) {
        inline else => |k| &Type(k).params,
    };
}
test {
    _ = @import("tests.zig");
    _ = Pedal;
    _ = Mpe;
    _ = Phrase;
}
