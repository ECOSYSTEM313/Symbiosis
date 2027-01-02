//! Roland SH-4d. The driver presents one stereo mix followed by five
//! stereo parts. MIDI channel numbers are independent of the USB pairs.
const std = @import("std");
const Session = @import("session.zig");
const Midi = @import("midi.zig");
const Profiles = @import("midi_profiles.zig");
const Module = @import("../rack/module.zig");
const Tracks = @import("console_tracks.zig");
const Recorder = @import("recorder.zig");
const Widget = @import("widget.zig");
const Remote = @import("remote.zig");

pub const Channels = [5]u4;
pub const defaults: Channels = .{ 0, 1, 2, 3, 4 };
pub const parts = [_][]const u8{ "Part 1", "Part 2", "Part 3", "Part 4", "Rhythm" };
pub const names = [_][]const u8{ "SH-4d Mix", "SH-4d Part 1", "SH-4d Part 2", "SH-4d Part 3", "SH-4d Part 4", "SH-4d Rhythm" };
pub const tracks = [_][]const u8{ "SH-4d MIDI 1", "SH-4d MIDI 2", "SH-4d MIDI 3", "SH-4d MIDI 4", "SH-4d MIDI R" };
pub const pairs = [_][]const u8{ "1/2", "3/4", "5/6", "7/8", "9/10", "11/12" };

// Factory presets in MIDI Learn intentionally overlap for performance.
// A complete rack assigns each CC once so two automation lanes cannot
// compete for a single knob. Names come from the same verified profile.
pub const banks = [_][]const u7{
    &.{ 74, 71, 79, 78, 82, 83, 28, 29 },
    &.{ 73, 75, 31, 72, 7, 10, 81, 90 },
    &.{ 16, 20, 18, 19, 80, 1, 21, 77 },
    &.{ 85, 86, 87, 88 },
};
pub const controls = 28;

pub fn main(name: []const u8) bool {
    return std.ascii.eqlIgnoreCase(name, "SH-4d") or std.ascii.eqlIgnoreCase(name, "Roland SH-4d");
}

/// The synth and CTRL endpoints are entirely separate. An ambiguous
/// output cannot safely be saved in a name-addressed Hardware Synth.
pub fn port(m: *const Midi, side: Midi.Side) ?u8 {
    const slots = m.slots.getPtrConst(side);
    var result: ?u8 = null;
    for (slots.items[0..slots.count], 0..) |*slot, i| {
        if (i == Midi.own or slot.endpoint == 0) continue;
        const label = slot.name.text();
        // Midi.settle appends a space and a number to repeated names.
        // Never pair the first input with the wrong copy of an output.
        if (std.mem.findScalarLast(u8, label, ' ')) |at| {
            const suffix = label[at + 1 ..];
            if (main(label[0..at]) and suffix.len > 0) {
                for (suffix) |digit| {
                    if (!std.ascii.isDigit(digit)) break;
                } else return null;
            }
        }
        if (!main(label)) continue;
        if (result != null) return null;
        result = @intCast(i);
    }
    return result;
}

pub fn audioTrack(s: *const Session, pair: usize) ?usize {
    const start: u8 = @intCast(2 * pair);
    for (s.strips.items, 0..) |*x, i| {
        if (x.sort() != .audio or x.under != 0 or !std.mem.eql(u8, x.name.text(), names[pair])) continue;
        const source = Recorder.source(s, i);
        if (source == .input and source.input == Module.wayFor(start, start + 1)) return i;
    }
    return null;
}

/// Idempotent across the individual and grouped buttons. A partial set
/// gets just its missing pairs. User-created and renamed tracks stay put.
pub fn audio(s: *Session, mask: u6) !usize {
    var inputs: [6]Tracks.Input = undefined;
    var n: usize = 0;
    var existing: ?usize = null;
    for (names, 0..) |name, k| {
        if ((mask >> @intCast(k)) & 1 == 0) continue;
        const end: u16 = @intCast(k * 2 + 2);
        if (end > s.inputs) return error.NotEnoughInputs;
        if (audioTrack(s, k)) |i| {
            if (existing == null) existing = i;
            continue;
        }
        inputs[n] = .{ .first = end - 1, .last = end, .name = .from(name) };
        n += 1;
    }
    if (n == 0) return existing orelse error.InvalidRange;
    return Tracks.publish(s, inputs[0..n]);
}

pub fn instrument(s: *const Session, ch: u4) ?*Module {
    for (s.patch.modules.items) |m| {
        if (m.kind == .pigeon and main(m.state.pigeon.name.text()) and m.get(0) == ch) return m;
    }
    return null;
}

pub const colors = [5]u32{ 0x52e4bd, 0x72afff, 0xbf91ff, 0xffbc61, 0xff768d };
pub const titles = [_][]const u8{ "FILTER", "AMP", "LFO", "OSC" };

/// The same track format and wiring are used for imported device panels.
pub fn part(i: usize, ch: u4, source: *const Midi.Slot, dest: *const Midi.Slot) Widget.Device {
    const profile = Profiles.match("SH-4d").?;
    var d = Widget.Device{
        .name = .from(names[i + 1]),
        .out = dest.name,
        .input = source.name,
        .channel = ch,
        .pair = @intCast(i + 2),
        .part = @intCast(i + 1),
        .kit = i == 4,
        .accent = colors[i],
    };
    if (d.kit) return d;
    d.count = banks.len;
    for (banks, 0..) |numbers, k| {
        const page = &d.pages[k];
        page.config = .{ .channel = ch, .name = dest.name, .title = .from(titles[k]), .accent = colors[k] };
        for (numbers, 0..) |cc, j| {
            page.config.slots[j] = .{ .name = .from(profile.label(.control, cc).?), .mode = .cc, .number = cc, .style = if (k == 3 or (k == 0 and j >= 4) or (k == 1 and j < 4)) .fader else .knob };
            page.values[j] = 64 << 7;
            page.inputs[j] = .{ .device = source.name, .input = source.unique, .channel = ch, .number = cc, .top = 127 };
        }
    }
    return d;
}

/// Stage the entire set as one graph change. No output is armed and no
/// hardware values are read or written. Record the keyboard per part so
/// selecting a different track cannot accidentally redirect a drum hit.
pub fn map(s: *Session, source: *const Midi.Slot, dest: *const Midi.Slot, channels: Channels) !usize {
    if (!main(source.name.text()) or !main(dest.name.text()) or source.endpoint == 0 or dest.endpoint == 0 or source.unique == 0) return error.NoSuchPort;
    if (s.engine.playing.load(.acquire) or s.recording()) return error.Busy;
    for (channels, 0..) |ch, i| {
        if (std.mem.findScalar(u4, channels[0..i], ch) != null) return error.DuplicateChannel;
        if (instrument(s, ch) != null) return error.AlreadyConnected;
    }
    const total = 4 * controls;
    if (s.remote.links.items.len + total > Remote.most) return error.MapFull;
    try s.remote.links.ensureUnusedCapacity(s.engine.alloc, total);
    const batch = try Tracks.Batch.begin(s, parts.len, 3 * parts.len + 4 * banks.len);
    errdefer batch.cancel(s);
    for (channels, 0..) |ch, i| {
        var a = try s.prepareTrack(.midi);
        a.strip.name = .from(tracks[i]);
        const d = part(i, ch, source, dest);
        _ = try d.connect(s, &a.strip);
        d.setup(&a.strip);
        s.strips.insertAssumeCapacity(a.index, a.strip);
    }
    return batch.finish(s);
}

test {
    _ = @import("widget_steps.zig");
    _ = @import("sh4d_kit.zig");
}
