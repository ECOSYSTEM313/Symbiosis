//! A reusable capture for each input, separate from a song's live destinations.
//! Recall is passive. Only a fresh, explicit Apply can affect a song.
const std = @import("std");
const Midi = @import("midi.zig");
const Observe = @import("midi_observe.zig");
const Project = @import("project.zig");
const Alloc = std.mem.Allocator;

const File = struct {
    version: u16 = 1,
    device: []const u8,
    uid: i32,
    xl_template: ?u4 = null,
    profile: []const u8,
    controls: []const Observe.Item,
};
fn path(a: Alloc, m: *const Midi, input: *const Midi.Slot, template: ?u4) ![]u8 {
    if (m.file.len == 0) return error.NoPreferences;
    const folder = std.fs.path.dirname(m.file) orelse ".";
    const key = if (input.unique != 0) @as(u64, @as(u32, @bitCast(input.unique))) else std.hash.Wyhash.hash(0, input.name.text());
    if (template) |t| return std.fmt.allocPrint(a, "{s}/MIDI Learn/{x}-xl-{d}.json", .{ folder, key, t });
    return std.fmt.allocPrint(a, "{s}/MIDI Learn/{x}.json", .{ folder, key });
}

pub fn store(a: Alloc, m: *const Midi, input: *const Midi.Slot, template: ?u4, profile: []const u8, items: []const Observe.Item) !void {
    const io = m.io orelse return error.NoPreferences;
    const file = try path(a, m, input, template);
    defer a.free(file);
    const data = File{ .device = input.name.text(), .uid = input.unique, .xl_template = template, .profile = profile, .controls = items };
    const bytes = try std.json.Stringify.valueAlloc(a, data, .{ .whitespace = .indent_1 });
    defer a.free(bytes);
    try std.Io.Dir.cwd().createDirPath(io, std.fs.path.dirname(file).?);
    try Project.save(io, a, file, bytes);
}

pub fn recall(a: Alloc, m: *const Midi, input: *const Midi.Slot, template: ?u4, o: *Observe) !@import("../rack/label.zig") {
    const io = m.io orelse return error.NoPreferences;
    const file = try path(a, m, input, template);
    defer a.free(file);
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, file, a, .limited(512 * 1024));
    defer a.free(bytes);
    const parsed = try std.json.parseFromSlice(File, a, bytes, .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    const f = parsed.value;
    if (f.version != 1 or f.xl_template != template or f.uid != input.unique or (f.uid == 0 and !std.mem.eql(u8, f.device, input.name.text())) or f.controls.len > Observe.capacity) return error.BadCapture;
    for (f.controls, 0..) |c, i| {
        const last: u14 = switch (c.kind) {
            .control => 119,
            .fine => 31,
            .nrpn, .rpn => 16383,
            .bend, .pressure => 0,
            else => 127,
        };
        if (c.number > last or c.count == 0 or c.low > c.value or c.value > c.high or (!c.kind.wide() and c.high > 127)) return error.BadCapture;
        for (f.controls[0..i]) |prev| if (c.channel == prev.channel and c.kind == prev.kind and c.number == prev.number) return error.BadCapture;
    }
    o.* = .{};
    @memcpy(o.entries[0..f.controls.len], f.controls);
    o.len = f.controls.len;
    return .from(f.profile);
}

test "MIDI observer library recalls independent captures by port ID and falls back to the full input name" {
    const t = std.testing;
    const a = t.allocator;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/Settings/midi.json", .{tmp.sub_path});
    defer a.free(file);
    const m = try a.create(Midi);
    defer a.destroy(m);
    const engine = try a.create(@import("../rack/engine.zig"));
    defer a.destroy(engine);
    engine.* = .{ .alloc = a, .rate = 48000 };
    defer engine.deinit();
    m.init(engine);
    m.takeover = .pickup;
    var input = Midi.Slot{ .name = .from("Synth"), .unique = -12, .endpoint = 20 };
    const other = Midi.Slot{ .name = input.name, .unique = 12, .endpoint = 21 };
    const unnamed = Midi.Slot{ .name = .from("USB / MIDI 2"), .endpoint = 22 };
    var heard = Observe{};
    for ([_]u14{ 1, 1, 1, 127 }) |v| heard.feed(.{ .kind = .control, .number = 21, .value = v });
    heard.feed(.{ .kind = .nrpn, .channel = 6, .number = 471, .value = 15347 });
    var restored = Observe{};
    try t.expectError(error.NoPreferences, store(a, m, &input, null, "Synth A", heard.items()));
    m.remember(t.io, a, file);
    try t.expectError(error.FileNotFound, recall(a, m, &input, null, &restored));
    try store(a, m, &input, null, "Synth A", heard.items());
    try store(a, m, &other, null, "Synth B", heard.items()[1..]);
    try store(a, m, &unnamed, null, "Keys", heard.items()[0..1]);

    // New endpoint and display name after reconnect. The stable ID survives.
    input.endpoint = 52;
    input.name = .from("Synth renamed");
    restored.overflow = true;
    restored.feed(.{ .kind = .control, .number = 99, .value = 3 });
    const profile = try recall(a, m, &input, null, &restored);
    try t.expectEqualStrings("Synth A", profile.text());
    try t.expectEqualSlices(Observe.Item, heard.items(), restored.items());
    try t.expect(!restored.overflow and restored.items()[0].relative());
    // An unfinished NRPN from before recall cannot absorb the next two knobs.
    restored.feed(.{ .kind = .control, .number = 98, .value = 5 });
    restored.feed(.{ .kind = .control, .number = 6, .value = 14 });
    try t.expectEqual(4, restored.items().len);
    try t.expectEqualStrings("Synth B", (try recall(a, m, &other, null, &restored)).text());
    try t.expectEqualSlices(Observe.Item, heard.items()[1..], restored.items());
    try t.expectEqualStrings("Keys", (try recall(a, m, &unnamed, null, &restored)).text());
    try t.expectEqualSlices(Observe.Item, heard.items()[0..1], restored.items());
    try store(a, m, &unnamed, null, "Keys revised", &.{});
    try t.expectEqualStrings("Keys revised", (try recall(a, m, &unnamed, null, &restored)).text());
    try t.expectEqual(0, restored.items().len);
    try t.expectEqual(.pickup, m.takeover);
    try t.expect(m.lights.pop() == null and engine.controls.pop() == null);
}

test "MIDI observer library rejects foreign, malformed and duplicate captures without replacing the current controls" {
    const t = std.testing;
    const a = t.allocator;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/midi.json", .{tmp.sub_path});
    defer a.free(file);
    const m = try a.create(Midi);
    defer a.destroy(m);
    m.io = t.io;
    m.file = file;
    const input = Midi.Slot{ .name = .from("Faders") };
    var o = Observe{};
    o.feed(.{ .kind = .note, .channel = 1, .number = 36, .value = 90 });
    const original = o.entries[0];
    const target = try path(a, m, &input, null);
    defer a.free(target);
    try tmp.dir.createDirPath(t.io, "MIDI Learn");
    const item = Observe.Item{ .channel = 0, .kind = .control, .number = 74, .low = 2, .value = 80, .high = 100, .count = 3 };
    const f = File{ .device = "Faders", .uid = 0, .profile = "Synth", .controls = &.{item} };
    for (0..11) |i| {
        var invalid = f;
        var wrong = item;
        var entries = [2]Observe.Item{ item, item };
        switch (i) {
            0 => invalid.version += 1,
            1 => invalid.uid = 1,
            2 => invalid.device = "Other input",
            3 => wrong.number = 120,
            4 => wrong.kind = .fine,
            5 => wrong.kind = .pressure,
            6 => wrong.count = 0,
            7 => wrong.low = 81,
            8 => wrong.high = 79,
            9 => wrong.high = 128,
            10 => {},
            else => unreachable,
        }
        entries[0] = wrong;
        invalid.controls = entries[0..if (i == 10) @as(usize, 2) else 1];
        const bytes = try std.json.Stringify.valueAlloc(a, invalid, .{});
        defer a.free(bytes);
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = target, .data = bytes });
        try t.expectError(error.BadCapture, recall(a, m, &input, null, &o));
        try t.expectEqualSlices(Observe.Item, &.{original}, o.items());
    }
}
