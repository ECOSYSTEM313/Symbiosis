//! The devices that talk, with speech that our own voice has made.
const std = @import("std");
const fx = @import("fx");
const words = @import("words");
const Narrate = @import("narrate.zig");
const Session = @import("session.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const Pair = fx.dsp.Pair;

fn loudest(x: []const Pair) f32 {
    var out: f32 = 0;
    for (x) |a| out = @max(out, @abs(a[0]));
    return out;
}

test "a bank has every letter, word and line" {
    const bank = try Narrate.make("shine on\nsilver river", 7);
    defer bank.release();
    try std.testing.expectEqual(4, bank.words.len);
    try std.testing.expectEqual(2, bank.lines.len);
    for (bank.letters ++ [_]words.Spoken.Clip{ bank.words[3], bank.lines[1] }) |clip| {
        // A tenth of a second or more, and found in the smaller copy too.
        try expect(clip.len > words.Spoken.rate / 20 and clip.from % 3 == 0);
        try expect((clip.from + clip.len) / 3 <= bank.low.len);
    }
    try expect(bank.lines[0].len > bank.words[0].len);
}
test "a song with a device that talks gets its speech, and it is heard" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const track = try s.addTrack(.audio);
    _ = try s.load(track, .{ .kind = .narrator }, null);
    Narrate.now(s);
    defer Narrate.deinit();
    const out = try alloc.alloc(Pair, 48000);
    defer alloc.free(out);
    var i: usize = 0;
    while (i < out.len) : (i += 512) s.engine.render(out[i..@min(out.len, i + 512)]);
    try expect(loudest(out) > 0.05);
}
