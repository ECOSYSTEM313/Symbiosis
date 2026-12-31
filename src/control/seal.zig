//! Pairing on the network. A controller has a code of its own, which somebody reads
//! on its screen and types into the computer, once. It never travels. Each side proves
//! that it knows it, over two numbers that are new for every call, and after that every
//! frame carries a mark that only the two can make. So a stranger on the network can
//! neither play a controller nor put words into its mouth. Nothing is hidden: whoever
//! listens still reads what is said.
//! No allocation and no system calls.
const std = @import("std");
const wire = @import("wire.zig");
const Hmac = std.crypto.auth.hmac.sha2.HmacSha256;
const Seal = @This();

/// What a code is made of: no letter that is read as another one.
const letters = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
/// Twelve of them are 60 bits, too many to try, even for somebody who has heard a call.
pub const Code = [12]u8;
/// With the two strokes between its three parts.
pub const Shown = [14]u8;
/// So much is added to every frame, and no more than one byte of length can say.
pub const mark = 10;
pub const most_body = wire.most_frame + mark;
comptime {
    std.debug.assert(most_body <= 255);
}
const hello = "SYMP\x01";
const proof = 16;

/// For what travels in datagrams between a computer that leads and those that follow
/// its clock: the leader shows a code, and each follower types it once.
pub const Key = [Hmac.mac_length]u8;
/// New with every start of the leader, for its number is.
pub fn clockKey(code: Code, leader: u64) Key {
    var h = Hmac.init(&code);
    h.update("clock");
    var id: [8]u8 = undefined;
    std.mem.writeInt(u64, &id, leader, .little);
    h.update(&id);
    var out: Key = undefined;
    h.final(&out);
    return out;
}
/// Puts a mark behind the first `len` bytes of `buf`, which has room for it.
pub fn sign(key: *const Key, buf: []u8, len: usize) []const u8 {
    var out: [Hmac.mac_length]u8 = undefined;
    Hmac.create(&out, buf[0..len], key);
    buf[len..][0..mark].* = out[0..mark].*;
    return buf[0 .. len + mark];
}
/// Whether the bytes end in the mark of this key.
pub fn signed(key: *const Key, bytes: []const u8) bool {
    if (bytes.len <= mark) return false;
    const said = bytes[0 .. bytes.len - mark];
    var out: [Hmac.mac_length]u8 = undefined;
    Hmac.create(&out, said, key);
    return same(bytes[said.len..][0..mark].*, out[0..mark].*);
}
/// The computer calls, and the controller answers.
pub const Side = enum { computer, controller };

/// A new code from bytes that nobody can guess.
pub fn make(random: [12]u8) Code {
    var code: Code = undefined;
    for (&code, random) |*x, r| x.* = letters[r % letters.len];
    return code;
}
pub fn show(code: Code) Shown {
    return code[0..4].* ++ "-".* ++ code[4..8].* ++ "-".* ++ code[8..12].*;
}
/// What somebody typed: large or small, with strokes or without, and with the letters
/// that look like a figure taken for it.
pub fn read(typed: []const u8) ?Code {
    var code: Code = undefined;
    var n: usize = 0;
    for (typed) |x| {
        if (x == '-' or x == ' ') continue;
        const y: u8 = switch (std.ascii.toUpper(x)) {
            'O' => '0',
            'I', 'L' => '1',
            else => |u| u,
        };
        if (n == code.len or std.mem.findScalar(u8, letters, y) == null) return null;
        code[n] = y;
        n += 1;
    }
    return if (n == code.len) code else null;
}

side: Side,
code: Code,
phase: enum { greeting, proving, sealed } = .greeting,
/// The number of the controller, and then that of the computer.
nonces: [32]u8 = @splat(0),
out_key: [Hmac.mac_length]u8 = undefined,
in_key: [Hmac.mac_length]u8 = undefined,
sent: u64 = 0,
got: u64 = 0,

/// `nonce` has to be new for every call, and not to be guessed.
pub fn init(side: Side, code: Code, nonce: [16]u8) Seal {
    var s = Seal{ .side = side, .code = code };
    @memcpy(s.nonces[if (side == .controller) 0 else 16..][0..16], &nonce);
    return s;
}
/// What the controller says first. The computer says nothing by itself.
pub fn greet(s: *const Seal, to: *[most_body]u8) []const u8 {
    std.debug.assert(s.side == .controller and s.phase == .greeting);
    to[0..hello.len].* = hello.*;
    to[hello.len..][0..16].* = s.nonces[0..16].*;
    return to[0 .. hello.len + 16];
}
pub fn sealed(s: *const Seal) bool {
    return s.phase == .sealed;
}
pub const Heard = union(enum) {
    /// A frame that the other side really sent.
    frame: []const u8,
    /// Part of getting to know each other, with what has to be answered.
    answer: []const u8,
    /// Sealed from now on, with nothing more to say.
    done,
    /// Somebody who does not know the code, or talks nonsense. Hang up.
    stranger,
};
/// Takes one frame as it came. An answer is written into `to`.
pub fn hear(s: *Seal, body: []const u8, to: *[most_body]u8) Heard {
    switch (s.phase) {
        .greeting => if (s.side == .computer) {
            if (body.len != hello.len + 16 or !std.mem.startsWith(u8, body, hello)) return .stranger;
            s.nonces[0..16].* = body[hello.len..][0..16].*;
            s.phase = .proving;
            to[0..16].* = s.nonces[16..32].*;
            to[16..][0..proof].* = s.prove(.computer);
            return .{ .answer = to[0 .. 16 + proof] };
        } else {
            if (body.len != 16 + proof) return .stranger;
            s.nonces[16..32].* = body[0..16].*;
            if (!same(body[16..][0..proof].*, s.prove(.computer))) return .stranger;
            s.seal();
            to[0..proof].* = s.prove(.controller);
            return .{ .answer = to[0..proof] };
        },
        .proving => {
            if (body.len != proof or !same(body[0..proof].*, s.prove(.controller))) return .stranger;
            s.seal();
            return .done;
        },
        .sealed => {
            if (body.len <= mark) return .stranger;
            const frame = body[0 .. body.len - mark];
            if (!same(body[frame.len..][0..mark].*, stamp(&s.in_key, s.got, frame))) return .stranger;
            s.got += 1;
            return .{ .frame = frame };
        },
    }
}
/// Marks a frame on its way out. `to` then holds what goes over the line.
pub fn put(s: *Seal, frame: []const u8, to: *[most_body]u8) []const u8 {
    std.debug.assert(s.sealed() and frame.len <= wire.most_frame);
    @memmove(to[0..frame.len], frame);
    to[frame.len..][0..mark].* = stamp(&s.out_key, s.sent, to[0..frame.len]);
    s.sent += 1;
    return to[0 .. frame.len + mark];
}
/// One of the two proofs. Each has its own words, so that neither can be handed back
/// as the other.
fn prove(s: *const Seal, side: Side) [proof]u8 {
    return s.derive(if (side == .computer) "computer" else "controller")[0..proof].*;
}
fn derive(s: *const Seal, words: []const u8) [Hmac.mac_length]u8 {
    var h = Hmac.init(&s.code);
    h.update(words);
    h.update(&.{0});
    h.update(&s.nonces);
    var out: [Hmac.mac_length]u8 = undefined;
    h.final(&out);
    return out;
}
fn seal(s: *Seal) void {
    const up = s.derive("from the computer");
    const down = s.derive("from the controller");
    s.out_key = if (s.side == .computer) up else down;
    s.in_key = if (s.side == .computer) down else up;
    s.phase = .sealed;
}
/// The number of the frame goes into its mark, so that none can be said twice, left
/// out or put elsewhere.
fn stamp(key: *const [Hmac.mac_length]u8, number: u64, frame: []const u8) [mark]u8 {
    var h = Hmac.init(key);
    var count: [8]u8 = undefined;
    std.mem.writeInt(u64, &count, number, .little);
    h.update(&count);
    h.update(frame);
    var out: [Hmac.mac_length]u8 = undefined;
    h.final(&out);
    return out[0..mark].*;
}
/// Takes as long whatever is wrong.
fn same(a: anytype, b: @TypeOf(a)) bool {
    return std.crypto.timing_safe.eql(@TypeOf(a), a, b);
}

const t = std.testing;
fn pair(a: Code, b: Code) struct { Seal, Seal } {
    return .{ .init(.computer, a, @splat(1)), .init(.controller, b, @splat(2)) };
}
fn meet(computer: *Seal, controller: *Seal) !void {
    var one: [most_body]u8 = undefined;
    var two: [most_body]u8 = undefined;
    const first = computer.hear(controller.greet(&one), &two);
    const second = controller.hear(first.answer, &one);
    if (second == .stranger) return error.Stranger;
    try t.expect(computer.hear(second.answer, &two) == .done);
}
test "a code is read however it is typed" {
    const code = make(.{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 31 });
    try t.expectEqualStrings("0123-4567-89AZ", &show(code));
    try t.expectEqual(code, read("0123-4567-89az").?);
    try t.expectEqual(code, read(" oi23 4567 89AZ").?);
    for ([_][]const u8{ "", "0123-4567-89A", "0123-4567-89AZZ", "0123-4567-89AU", "0123-4567-89A!" }) |x| try t.expectEqual(null, read(x));
}
test "two who know the code talk, and nothing can be changed, repeated or left out" {
    var computer, var controller = pair(make(@splat(3)), make(@splat(3)));
    try meet(&computer, &controller);
    try t.expect(computer.sealed() and controller.sealed());
    var line: [most_body]u8 = undefined;
    var junk: [most_body]u8 = undefined;
    const full: [wire.most_frame]u8 = @splat('x');
    for ([_][]const u8{ "play", &full }) |frame| try t.expectEqualStrings(frame, controller.hear(computer.put(frame, &line), &junk).frame);
    try t.expectEqualStrings("state", computer.hear(controller.put("state", &line), &junk).frame);
    // One letter changed.
    var x = computer;
    var y = controller;
    var bad = x.put("stop", &line)[0..14].*;
    bad[0] = 'S';
    try t.expect(y.hear(&bad, &junk) == .stranger);
    // Said twice.
    y = controller;
    x = computer;
    const once = x.put("stop", &line);
    try t.expect(y.hear(once, &junk) == .frame);
    try t.expect(y.hear(once, &junk) == .stranger);
    // One left out.
    y = controller;
    _ = x.put("one", &line);
    try t.expect(y.hear(x.put("two", &line), &junk) == .stranger);
    // What one side said does not count as said by the other.
    x = computer;
    try t.expect(x.hear(x.put("echo", &line), &junk) == .stranger);
}
test "a mark on a datagram holds for its key and its bytes" {
    const key = clockKey(make(@splat(3)), 7);
    var buf: [32]u8 = undefined;
    buf[0..4].* = "tick".*;
    const said = sign(&key, &buf, 4);
    try t.expect(signed(&key, said));
    try t.expect(!signed(&clockKey(make(@splat(4)), 7), said) and !signed(&clockKey(make(@splat(3)), 8), said));
    try t.expect(!signed(&key, "tick") and !signed(&key, said[1..]) and !signed(&key, said[0 .. said.len - 1]));
}
test "who does not know the code gets nowhere, and hears no proof of it" {
    var computer, var controller = pair(make(@splat(3)), make(@splat(4)));
    try t.expectError(error.Stranger, meet(&computer, &controller));
    try t.expect(!computer.sealed() and !controller.sealed());
    // Frames before the greeting is over are not obeyed.
    var junk: [most_body]u8 = undefined;
    var again = Seal.init(.controller, make(@splat(3)), @splat(2));
    try t.expect(again.hear("\x00\x10\x01\x00", &junk) == .stranger);
    // A controller that is not the one cannot answer for it: it has to prove itself too.
    var caller = Seal.init(.computer, make(@splat(3)), @splat(1));
    var other = Seal.init(.controller, make(@splat(4)), @splat(2));
    var line: [most_body]u8 = undefined;
    const said = caller.hear(other.greet(&line), &junk).answer;
    try t.expect(caller.hear(said[16..], &line) == .stranger);
}
