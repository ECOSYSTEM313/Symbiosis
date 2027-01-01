const std = @import("std");
const Bench = @import("surfaces_tests.zig").Bench;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const user = "Ableton Push User Port";

fn frame(bytes: []const u8, row: usize) ![]const u8 {
    const start = [_]u8{ 0xf0, 0x47, 0x7f, 0x15, @intCast(0x18 + row), 0, 0x45, 0 };
    const i = std.mem.find(u8, bytes, &start) orelse return error.MissingRow;
    try expect(i + 77 <= bytes.len);
    try equal(0xf7, bytes[i + 76]);
    const text = bytes[i + 8 .. i + 76];
    for (text) |c| try expect(std.ascii.isPrint(c));
    return text;
}

fn has(row: []const u8, text: []const u8) bool {
    return std.mem.find(u8, row, text) != null;
}

test "Push LCD sends four framed rows, coalesces turns, and clears every row on farewell" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const live = b.live(1);
    const lcd = &live.lcd;
    for (0..4) |i| try same(&lcd.sent[i], try frame(b.long.items, i));
    try expect(has(&lcd.sent[3], "SESSION") and has(&lcd.sent[3], "Scenes 1-8"));
    b.long.clearRetainingCapacity();
    lcd.next = 0;
    b.tick();
    try equal(0, b.long.items.len);

    // Hold off transmission until two edits have arrived.
    lcd.next = std.math.maxInt(u64);
    const channel = b.t.s.strips.items[0].channel;
    channel.set(0, 25);
    b.tick();
    channel.set(0, 50);
    b.tick();
    try equal(0, b.long.items.len);
    lcd.next = 0;
    b.tick();
    try equal(77, b.long.items.len);
    try expect(has(try frame(b.long.items, 1), "-6.0dB"));
    b.long.clearRetainingCapacity();
    b.m.flip(.out, 1, .remote);
    b.tick();
    const spaces: [68]u8 = @splat(' ');
    for (0..4) |i| try same(&spaces, try frame(b.long.items, i));
}

test "Push LCD retries only the rows the MIDI queue could not accept" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const live = b.live(1);
    const lcd = &live.lcd;
    const saved = lcd.sent;
    var changed = saved;
    changed[0][0] = 'a';
    changed[2][0] = 'b';
    const port = live.out.?;
    b.long.clearRetainingCapacity();
    while (b.m.lights.free() > 1) try expect(b.m.light(port, .{ 0x90, 36, 0 }));
    lcd.write(b.m, port, changed);
    b.collect();
    try equal(77, b.long.items.len);
    try same(&changed[0], try frame(b.long.items, 0));
    try same(&saved[2], &lcd.sent[2]);
    b.long.clearRetainingCapacity();
    lcd.write(b.m, port, changed);
    b.collect();
    try equal(77, b.long.items.len);
    try same(&changed[2], try frame(b.long.items, 2));
}

test "Push LCD follows clip names, selected drum and device controls, including touch without rotation" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const live = b.live(1);
    const lcd = &live.lcd;
    const s = b.t.s;
    s.strips.items[0].name = .from("Lead♭± Long Name");
    s.at(.{ .strip = 0, .scene = 0 }).?.name = .from("Intro phrase");
    lcd.next = 0;
    b.tick();
    try expect(has(lcd.sent[0][0..7], "Leadb?"));
    try equal(' ', lcd.sent[0][7]);
    try expect(has(&lcd.sent[2], "Scene 1") and has(&lcd.sent[2], "Intro phrase"));
    for ([_][]const u8{ "Master level", "Swing", "Tempo" }, 8..) |title, k| {
        lcd.next = 0;
        b.say(1, &.{ 0x90, @intCast(k), 127 });
        try expect(has(&lcd.sent[2], title));
        b.say(1, &.{ 0x80, @intCast(k), 0 });
    }

    try s.addStrip(.drums);
    b.t.ui.select(s, s.strips.items.len - 1);
    b.hit(1, 0xb0, 50);
    b.hit(1, 0x90, 37);
    lcd.next = 0;
    b.tick();
    try expect(has(&lcd.sent[3], "DRUMS") and has(&lcd.sent[3], "DEVICE"));
    try expect(has(&lcd.sent[2], "Pad 2 ") and has(&lcd.sent[2], "Steps 1-32"));
    try expect(has(&lcd.sent[0], "LEVEL") and has(&lcd.sent[0], "PAN"));
    lcd.next = 0;
    b.say(1, &.{ 0x90, 0, 127 });
    try expect(has(&lcd.sent[2], "E1") and has(&lcd.sent[2], "LEVEL"));
    try equal('>', lcd.sent[1][0]);
    lcd.next = 0;
    b.say(1, &.{ 0x80, 0, 0 });
    try expect(has(&lcd.sent[2], "Pad 2 "));
}

test "Push LCD shows the key range, step page and mixer meters on their respective pages" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const live = b.live(1);
    const lcd = &live.lcd;
    live.page = .keys;
    lcd.next = 0;
    b.tick();
    try expect(has(&lcd.sent[3], "NOTES") and has(&lcd.sent[2], "Oct "));
    live.page = .steps;
    live.swing = 32;
    lcd.next = 0;
    b.tick();
    try expect(has(&lcd.sent[2], "Steps 1-8") and has(&lcd.sent[2], "Swing 32%"));
    live.page = .mixer;
    live.dials = .pan;
    const channel = b.t.s.strips.items[0].channel;
    channel.level.store(@bitCast(@as(f32, 0.8)), .monotonic);
    channel.set(1, -33);
    lcd.next = 0;
    b.tick();
    try expect(has(&lcd.sent[3], "MIXER") and has(&lcd.sent[3], "PAN"));
    try expect(has(lcd.sent[1][0..7], "L33") and has(lcd.sent[2][0..7], "==="));
}
