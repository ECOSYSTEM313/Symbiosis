//! Deterministic speaker time, without opening any network sockets.
const std = @import("std");
const Engine = @import("engine.zig");
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
const sig = @import("signal.zig");
const Timeline = Session.Timeline;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;

fn render(e: *Engine, frame: u64, n: usize) void {
    var audio: [512]sig.Pair = undefined;
    const heard = 500 * frame;
    e.time = .{ .now = heard - 500 * 480, .heard = heard, .frame = 500 };
    e.render(audio[0..n]);
}
fn session() !*Session {
    const s = try Session.create(alloc, rate);
    errdefer s.destroy();
    s.engine.tempo.store(120, .release);
    try s.engine.enableSynq(true);
    return s;
}
test "SynQ launches on the audible grid within the buffer and keeps a separate song cursor" {
    const s = try session();
    defer s.destroy();
    const e = &s.engine;
    e.synq.mock.peers = 2;
    e.start.store(12345, .release);
    e.ticking.store(true, .release);
    e.perform(true);
    render(e, rate * 10 - 293, 256);
    try expect(e.synq.waiting.load(.acquire) and e.where() == null);
    render(e, rate * 10 - 37, 256);
    try expect(!e.synq.waiting.load(.acquire));
    try near(@as(f64, 12345 + 219 * 0.04), e.where().?, 0.041);
    try equal(2, e.synq.peers.load(.acquire));
    try expect(e.transport.sent);
    // A change in the other player's absolute beat number is not a seek.
    e.synq.mock.zero += 1000;
    render(e, rate * 10 + 219, 256);
    try near(@as(f64, 12345 + 475 * 0.04), e.where().?, 0.041);
    e.perform(false);
    render(e, rate * 10 + 475, 256);
    try expect(e.where() == null and !e.transport.sent);
}
test "SynQ launches alone immediately, cancels a queued launch and honors a changed grid" {
    const s = try session();
    defer s.destroy();
    const e = &s.engine;
    e.perform(true);
    render(e, 6000, 64);
    try near(@as(f64, 2.56), e.where().?, 0.0001);
    e.perform(false);
    e.synq.mock.zero = 0;
    e.synq.mock.peers = 1;
    render(e, 8000, 64);
    e.perform(true);
    render(e, 10000, 64);
    try expect(e.where() == null);
    e.perform(false);
    render(e, 12000, 64);
    try expect(!e.synq.waiting.load(.acquire) and e.synq.launch == null);
    e.perform(true);
    render(e, 17000, 64);
    e.synq.quantum.store(1, .release);
    render(e, 23990, 64);
    try near(@as(f64, 54 * 0.04), e.where().?, 0.041);
}
test "SynQ shares new transport gestures only and never echoes a peer or a song replacement" {
    const s = try session();
    defer s.destroy();
    const e = &s.engine;
    const l = &e.synq;
    l.shareTransport(true);
    l.mock.peers = 1;
    l.mock.event = .{ .playing = true, .micros = 1 };
    render(e, 12000, 128);
    try expect(!e.playing.load(.acquire));
    l.mock.event = .{ .playing = false, .micros = 260000 };
    render(e, 13000, 128);
    l.mock.event = .{ .playing = true, .micros = 1980000 };
    render(e, 95900, 128);
    try expect(e.running and l.mock.sends == 0);
    s.toggle();
    render(e, 96200, 64);
    try expect(!e.running and !l.mock.event.playing);
    try equal(1, l.mock.sends);
    s.toggle();
    render(e, 96500, 64);
    try expect(l.mock.event.playing);
    try equal(2, l.mock.sends);
    const next = try Session.create(alloc, rate);
    next.engine.tempo.store(173, .release);
    try s.become(next);
    render(e, 97000, 64);
    try expect(!e.playing.load(.acquire) and l.on());
    try equal(2, l.mock.sends);
    try equal(120, l.mock.bpm);
    l.shareTransport(false);
    l.mock.event = .{ .playing = false, .micros = 2022000 };
    render(e, 97200, 64);
    l.mock.event = .{ .playing = true, .micros = 2033000 };
    render(e, 98000, 64);
    try expect(!e.playing.load(.acquire));
}
test "SynQ tempo gestures and received tempo leave the arrangement and saved song unchanged" {
    const s = try session();
    defer s.destroy();
    const e = &s.engine;
    _ = try Timeline.addTempo(s, 960, 94);
    Timeline.begin(s, 1100);
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    e.synq.mock.peers = 1;
    e.synq.mock.bpm = 130.5;
    render(e, 48000, 64);
    try equal(130.5, e.speed());
    Timeline.performTempo(s, 1, 126.25);
    render(e, 48064, 64);
    try equal(126.25, e.synq.mock.bpm);
    s.tap(1);
    s.tap(1.5);
    render(e, 48128, 64);
    try equal(120, e.synq.mock.bpm);
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try std.testing.expectEqualStrings(before, after);
    try e.enableSynq(false);
    render(e, 48256, 64);
    try equal(94, e.speed());
    try equal(120, Timeline.tempoOf(s, 0));
}
test "SynQ leaves offline renders alone and counts in only after the launch boundary" {
    const s = try session();
    defer s.destroy();
    const e = &s.engine;
    e.synq.mock.peers = 1;
    e.synq.mock.bpm = 93;
    var audio: [64]sig.Pair = undefined;
    e.render(&audio);
    try expect(!e.synq.live);
    try equal(120, e.speed());
    e.synq.mock.bpm = 120;
    e.click.count.store(1, .release);
    e.perform(true);
    render(e, 95800, 64);
    try expect(e.transport.count == null);
    render(e, 95990, 64);
    try expect(!e.running and e.transport.count != null);
    try near(@as(f64, 3840 - 54 * 0.04), e.transport.count.?.left, 0.041);
    e.perform(false);
    render(e, 96100, 64);
    try expect(e.transport.count == null and !e.synq.waiting.load(.acquire));
}

test "SynQ catches a start received just after a boundary and never starts on joining" {
    const s = try session();
    defer s.destroy();
    const e = &s.engine;
    e.synq.shareTransport(true);
    e.synq.mock.peers = 1;
    render(e, 95800, 64);
    e.synq.mock.event = .{ .playing = true, .micros = 1999500 };
    render(e, 96048, 64);
    try expect(e.running);
    try near(@as(f64, 2.56), e.where().?, 0.04);
    e.synq.mock.event = .{ .playing = false, .micros = 2010000 };
    render(e, 96500, 64);
    try expect(!e.running and !e.playing.load(.acquire));
    try equal(0, e.synq.mock.sends);
}
test "SynQ starts a pending launch locally when the last peer leaves" {
    const s = try session();
    defer s.destroy();
    const e = &s.engine;
    e.synq.mock.peers = 1;
    e.perform(true);
    render(e, 8500, 64);
    try expect(e.synq.waiting.load(.acquire));
    e.synq.mock.peers = 0;
    render(e, 8564, 64);
    try expect(e.running and !e.synq.waiting.load(.acquire));
    try e.enableSynq(false);
    render(e, 8628, 64);
    try expect(e.running and !e.synq.live);
    try e.enableSynq(true);
    e.synq.mock.peers = 1;
    e.synq.mock.bpm = 133;
    render(e, 8692, 64);
    try equal(133, e.speed());
}
