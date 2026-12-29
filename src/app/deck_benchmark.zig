//! Deterministic test signals for the offline and silent device benchmarks.
//! All allocation and deck analysis finishes before timing starts.
const std = @import("std");
const Decks = @import("decks.zig");
const Session = @import("session.zig");
const sig = @import("../rack/signal.zig");

pub fn create(alloc: std.mem.Allocator, rate: f64, locked: bool) !*Session {
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    s.engine.room.pairs[0].store(1, .monotonic);
    for (0..Decks.count) |n| try loadDeck(s, @intCast(n), @intFromFloat(@round(rate)), locked);
    return s;
}

fn loadDeck(s: *Session, n: u3, rate: usize, locked: bool) !void {
    const alloc = s.patch.alloc;
    const t = try Decks.ensure(s, n);
    Decks.set(s, .{ .number = n, .op = .filter }, 0.38);
    const samples = try alloc.alloc(sig.Pair, 3 * rate);
    const freq = 113 + 43 * @as(f64, @floatFromInt(n));
    for (samples, 0..) |*p, i| {
        const phase = 2 * std.math.pi * freq * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(rate));
        p.* = .{ @floatCast(0.03 * @sin(phase)), @floatCast(0.03 * @cos(phase)) };
    }
    const sound = try Decks.Tape.Sound.init(alloc, "synthetic.wav", @floatFromInt(rate), samples);
    defer sound.release();
    try t.deck.load(alloc, sound);
    var settings = t.deck.settings;
    settings.lock = locked;
    settings.cue = n == 0;
    settings.speed = 0.90 + @as(f64, @floatFromInt(n)) * 0.04;
    t.deck.set(settings);
    t.deck.send(.{ .play = true });
    t.deck.send(.{ .loop = 4 });
}

/// Call after the last timed block, with the device stopped.
pub fn verify(s: *Session, locked: bool) !void {
    for (0..Decks.count) |n| {
        const tape = Decks.get(s, @intCast(n)) orelse return error.MissingDeck;
        var status = tape.deck.status();
        // A wrap on the very last sample clears the grain pair. Verify that
        // key lock resumes on the next sample, outside the timing window.
        if (locked and !status.locked) {
            var frame: [1]sig.Pair = undefined;
            s.engine.render(&frame);
            status = tape.deck.status();
        }
        if (!status.playing or !status.looping or status.locked != locked or
            status.dropped != 0 or status.fallback != 0) return error.DeckPlaybackFailed;
    }
}
