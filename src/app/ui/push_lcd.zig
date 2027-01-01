//! The first Push has four 68-character lines. Keep only the rows the
//! MIDI queue accepted, so a busy output can pick up where it left off.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const Live = @import("surfaces.zig").Live;
const music = @import("clip").music;
const drums = @import("push_drums.zig");
const panel = @import("panel.zig");
const notes = @import("notes.zig");
const style = @import("style.zig");
const Lcd = @This();
const Row = [68]u8;
const Rows = [4]Row;
const empty: Row = @splat(' ');

sent: Rows = @splat(@splat(0)),
next: u64 = 0,

pub fn due(lcd: *Lcd) bool {
    const now = Midi.now();
    if (now < lcd.next) return false;
    lcd.next = now +| @as(u64, @intFromFloat(@ceil(Midi.second() / 30)));
    return true;
}

fn send(m: *Midi, out: u8, i: usize, row: *const Row, firm: bool) bool {
    var bytes: [77]u8 = undefined;
    bytes[0..8].* = .{ 0xf0, 0x47, 0x7f, 0x15, @intCast(0x18 + i), 0, 0x45, 0 };
    bytes[8..76].* = row.*;
    bytes[76] = 0xf7;
    return m.send(out, &bytes, firm);
}

pub fn write(lcd: *Lcd, m: *Midi, out: u8, rows: Rows) void {
    for (&lcd.sent, &rows, 0..) |*last, *row, i| {
        if (std.mem.eql(u8, last, row)) continue;
        if (!send(m, out, i, row, false)) return;
        last.* = row.*;
    }
}

pub fn clear(m: *Midi, out: u8) void {
    for (0..4) |i| _ = send(m, out, i, &empty, true);
}

/// One position per letter. Names from projects and plug-ins must never
/// introduce controls or a MIDI status byte, even if a name is malformed.
fn put(dest: []u8, text: []const u8) void {
    const view = std.unicode.Utf8View.init(text) catch {
        for (dest[0..@min(dest.len, text.len)], 0..) |*d, i| d.* = if (std.ascii.isPrint(text[i])) text[i] else '?';
        return;
    };
    var it = view.iterator();
    for (dest) |*d| d.* = switch (it.nextCodepoint() orelse break) {
        ' '...'~' => |c| @intCast(c),
        0...31, 127 => ' ',
        '♯' => '#',
        '♭' => 'b',
        '−', '–', '—' => '-',
        '→' => '>',
        '←' => '<',
        else => '?',
    };
}

fn print(dest: []u8, comptime format: []const u8, args: anytype) void {
    var buf: [192]u8 = undefined;
    put(dest, style.print(&buf, format, args));
}

fn value(m: *const Module, i: usize, buf: *[16]u8) []const u8 {
    if (m.fades(i)) {
        var number: [12]u8 = undefined;
        return style.print(buf, "{s}dB", .{style.decibels(m.nearest(i), &number)});
    }
    if (m.kind == .channel and i == 1) {
        const pan = m.nearest(i);
        return if (pan == 0) "Center" else style.print(buf, "{s}{d}", .{ if (pan < 0) "L" else "R", @abs(pan) });
    }
    if (m.kind == .channel and Module.Strip.sendSlot(i) != null)
        return style.print(buf, "{d}%", .{m.nearest(i)});
    return panel.valueOf(m, i, buf);
}

const Column = struct {
    strip: ?usize = null,
    knob: ?Session.Hands.Knob = null,
};

pub const Page = struct {
    columns: [8]Column = @splat(.{}),
    tracks: i32 = 0,
    kit: ?*const Module = null,
    touch: ?usize = null,

    pub fn render(p: *const Page, ui: *const Ui, s: *const Session, live: *const Live) Rows {
        var rows: Rows = @splat(empty);
        const device = live.dials == .device;
        var title: [Label.room + 8]u8 = undefined;
        var device_name: []const u8 = "No device";
        for (p.columns, 0..) |col, i| {
            // Two adjacent encoders share a physical section of 17 letters.
            const start = i * 17 / 2;
            const end = (i + 1) * 17 / 2 - 1;
            const track = if (col.strip) |j| s.title(j, &title) else "";
            const selected = !device and col.strip == s.open.strip;
            if (!device) put(rows[0][start + @as(usize, @intFromBool(selected)) .. end], track);
            if (selected) rows[0][start] = '>';
            const k = col.knob orelse continue;
            const m = s.patch.find(k.id) orelse continue;
            const label = panel.nameOf(m, k.index) orelse continue;
            if (device) {
                if (i == 0) device_name = m.title();
                var short: [64]u8 = undefined;
                put(rows[0][start..end], style.brief(&short, label, end - start));
            }
            var little: [16]u8 = undefined;
            const amount = value(m, k.index, &little);
            if (p.touch == i) rows[1][start] = '>';
            put(rows[1][start + @as(usize, @intFromBool(p.touch == i)) .. end], amount);
            if (live.page == .mixer and p.touch == null) {
                const loud: f32 = @bitCast(m.level.load(.monotonic));
                const share = if (device) m.shareAt(k.index, m.heard(k.index)) else @sqrt(@max(0, loud) / 1.25);
                const n: usize = if (std.math.isFinite(share)) @intFromFloat(@round(std.math.clamp(share, 0, 1) * 7)) else 0;
                @memset(rows[2][start..][0..7], '-');
                @memset(rows[2][start..][0..n], if (!device and loud >= 1) '!' else '=');
            }
            if (p.touch == i) {
                print(rows[2][0..4], "E{d}", .{i + 1});
                put(rows[2][4..33], if (device) m.title() else track);
                put(rows[2][34..50], label);
                put(rows[2][51..], amount);
            }
        }
        p.detail(&rows[2], ui, s, live);
        const page: []const u8 = switch (live.page) {
            .session => if (live.overview) "OVERVIEW" else "SESSION",
            .keys => if (p.kit != null) "DRUMS" else if (live.split) "SPLIT" else "NOTES",
            .steps => if (live.melodic) "MELODY" else "STEPS",
            .mixer => "MIXER",
        };
        const dials: []const u8 = switch (live.dials) {
            .level => "LEVEL",
            .pan => "PAN",
            .send_a => "SEND A",
            .send_b => "SEND B",
            .device => "DEVICE",
        };
        put(rows[3][0..8], page);
        put(rows[3][9..16], dials);
        if (device) {
            if (live.page == .session) {
                print(rows[3][17..33], "Bank {d} {s}", .{ live.bank + 1, device_name });
                print(rows[3][34..50], "T{d}-{d} S{d}-{d}", .{ live.x + 1, @min(p.tracks, live.x + 8), live.y + 1, @min(Session.scenes, live.y + 8) });
            } else print(rows[3][17..50], "Bank {d}  {s}", .{ live.bank + 1, device_name });
        } else if (live.page == .session) {
            print(rows[3][17..50], "Tracks {d}-{d}  Scenes {d}-{d}", .{ live.x + 1, @min(p.tracks, live.x + 8), live.y + 1, @min(Session.scenes, live.y + 8) });
        } else if (live.page == .mixer) {
            print(rows[3][17..50], "Pads {s}   Tracks {d}-{d}", .{ @tagName(live.board), live.x + 1, @min(p.tracks, live.x + 8) });
        } else put(rows[3][17..50], s.title(s.open.strip, &title));
        print(rows[3][51..], "{s} {d:.1} BPM", .{ if (s.engine.playing.load(.monotonic)) "PLAY" else "STOP", s.engine.speed() });
        return rows;
    }

    fn detail(p: *const Page, row: *Row, ui: *const Ui, s: *const Session, live: *const Live) void {
        if (p.touch) |k| {
            var little: [16]u8 = undefined;
            switch (k) {
                8 => print(row, "Master level  {s}", .{value(s.out, 0, &little)}),
                9 => print(row, "Swing  {d}%   Delay on new offbeat steps", .{live.swing}),
                10 => print(row, "Tempo  {d:.1} BPM", .{s.engine.speed()}),
                else => if (row[0] == ' ') print(row, "E{d}  Unassigned", .{k + 1}),
            }
            return;
        }
        var title: [Label.room + 8]u8 = undefined;
        switch (live.page) {
            .mixer => {},
            .session => {
                if (live.overview) return put(row, "Choose a bank of 8 tracks x 8 scenes. Session returns to clips.");
                var clip: [32]u8 = undefined;
                put(row[0..23], s.title(s.open.strip, &title));
                print(row[24..34], "Scene {d}", .{s.open.scene + 1});
                put(row[34..], if (s.at(s.open)) |x| Session.clipName(x, &clip) else "Empty slot");
            },
            .keys, .steps => {
                if (s.strip().sort() != .midi) return put(row, "Select a MIDI track");
                if (p.kit) |kit| {
                    var buf: [48]u8 = undefined;
                    const pad = drums.status(s, kit, live.pad);
                    print(row[0..33], "Pad {d} {s}{s}{s}", .{ @as(usize, live.pad) + 1, if (pad.mute) "M " else "", if (pad.solo) "S " else "", drums.name(s, kit, live.pad, &buf) });
                } else {
                    const st = if (s.slot()) |n| n.clip.settings else music.Settings{ .root = 0, .scale = 0 };
                    if (live.holds(.scales)) {
                        if (s.slot() == null) return put(row, "Select or create a MIDI clip first.");
                        if (s.slot().?.clip.native_key != null) return put(row, "The scene controls the key of this clip.");
                        print(row, "SCALES  {s} {s}   Upper pads: scale   Lower: root", .{ music.roots[st.root], music.catalog[st.scale].name });
                        return;
                    }
                    if (live.split) {
                        if (@import("surfaces.zig").selectedPitch(s, null, live)) |pitch|
                            print(row[0..33], "Key {s}{d}   {s} {s}", .{ music.roots[pitch % 12], @as(i32, pitch / 12) - 1, music.roots[st.root], music.catalog[st.scale].name })
                        else
                            put(row[0..33], "Out of range - lower octave");
                    } else print(row[0..33], "Oct {d}  {s} {s}", .{ live.octave, music.roots[st.root], music.catalog[st.scale].name });
                }
                const grid = if (notes.gridOf(ui) > 1) notes.stepName(ui) else "1/16";
                if (live.page == .keys and live.holds(.repeat_held)) {
                    print(row[34..], "REPEAT  {s}{s}", .{ grid, if (live.accent) " ACC" else "" });
                } else if (live.page == .steps or p.kit != null or live.split) {
                    const first = live.at / notes.stepOf(ui) + 1;
                    const last = first + @as(u32, if (live.page == .steps) 7 else 31);
                    print(row[34..], "Steps {d}-{d}  {s}  Swing {d}%{s}", .{ first, last, grid, live.swing, if (live.accent) " ACC" else "" });
                } else put(row[34..], s.title(s.open.strip, &title));
            },
        }
    }
};

test "Push LCD translates accidentals and keeps controls and invalid MIDI bytes out of every field" {
    var field: [10]u8 = @splat(' ');
    put(&field, "A♭−B♯\t→Ø!\x7f");
    try std.testing.expectEqualStrings("Ab-B# >?! ", &field);
    put(&field, "\xf0\x80\xf7");
    try std.testing.expectEqualStrings("???", field[0..3]);
}

test {
    _ = @import("push_lcd_tests.zig");
}
