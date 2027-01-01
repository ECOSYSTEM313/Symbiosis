//! The control surfaces that Symbiosis knows by itself. What they send and what lights
//! them comes from the papers of their makers where there are any, and otherwise from
//! what others have measured. See Docs/PUSH_1.md for the Push hardware check.
const std = @import("std");
const midi = @import("midi");
const Model = @import("model.zig");
const Extra = @import("additional_controllers.zig");
const Address = Model.Address;
const Control = Model.Control;
const Job = Model.Job;
const Paint = Model.Paint;
const Step = Model.Step;

pub const Entry = struct {
    name: []const u8,
    /// What somebody has to know or do before it works.
    hint: []const u8 = "",
    make: *const fn (*Kit) void,
};
/// The first one that fits the name of a port counts.
pub const all = [_]Entry{
    .{ .name = "Launchpad X", .hint = "Symbiosis takes over the whole device, in its programmer mode.", .make = launchpadX },
    .{ .name = "Launchpad Mini MK3", .hint = "Symbiosis takes over the whole device, in its programmer mode.", .make = launchpadMini3 },
    .{ .name = "Launchpad Pro MK3", .hint = "Symbiosis takes over the whole device, in its programmer mode.", .make = launchpadPro3 },
    .{ .name = "Launchpad Pro", .hint = "First Launchpad Pro. Use the Standalone Port and set Programmer to MIDI channel 1.", .make = launchpadPro },
    .{ .name = "Launchpad MK2", .make = launchpad2 },
    .{ .name = "Launchpad", .hint = "The first Launchpad, S and Mini. The very first one needs the driver of Novation.", .make = launchpad },
    .{ .name = "Launchkey Mini MK3", .hint = "On its DAW port. Its keys play through the other one.", .make = launchkeyMini3 },
    .{ .name = "Launchkey MK3", .hint = "On its DAW port. Its keys play through the other one.", .make = launchkey3 },
    .{ .name = "Launchkey MK4", .hint = "Also the Mini MK4. On its DAW port. Its keys play through the other one.", .make = launchkey4 },
    .{ .name = "Launch Control XL 3", .hint = "On its DAW port.", .make = control3 },
    .{ .name = "Launch Control XL", .hint = "A MIX on Factory 1, B DEVICE on User 1. Hold Factory or User and press the first Track Control. Map either layer with Cmd-M.", .make = controlXL },
    .{ .name = "Push", .hint = "Push 1 User Port. Session launches clips. Note plays the drum rack.", .make = push1 },
    .{ .name = "Push 2", .hint = "In its user mode. Its display stays dark, because it is no MIDI device.", .make = push2 },
    .{ .name = "Push 3", .hint = "As a controller, not on its own. Its display stays dark, because it is no MIDI device.", .make = push3 },
    .{ .name = "APC64", .hint = "Use APC64 DAW for MAP and LIGHTS. Press Session for clips. Play instruments on APC64 Notes.", .make = apc64 },
    .{ .name = "APC40 mkII", .make = apc40b },
    .{ .name = "APC40", .make = apc40 },
    .{ .name = "APC mini mk2", .hint = "On its first port. The other one is for its own notes.", .make = apcMini2 },
    .{ .name = "APC mini", .make = apcMini },
    .{ .name = "APC Key 25 mk2", .hint = "On its second port. The first one has the keys.", .make = apcKey2 },
    .{ .name = "APC Key 25", .make = apcKey },
    .{ .name = "Akai Fire", .hint = "Its small display stays dark.", .make = fire },
    .{ .name = "Akai MIDImix", .hint = "Factory layout on channel 1. Send A, Send B, pan. Hold SOLO and press MUTE to solo a track.", .make = midiMix },
    .{ .name = "Mackie Control", .hint = "Also X-Touch, iCON and other mixers. Choose the mode MC or Mackie on the device, and not HUI.", .make = mackie },
    .{ .name = "Mackie Extender", .hint = "It stands to the right of the main mixer.", .make = extender },
    .{ .name = "X-Touch Compact", .hint = "Symbiosis switches it to its MC mode.", .make = xtouchCompact },
    .{ .name = "X-Touch Mini", .hint = "Symbiosis switches it to its MC mode.", .make = xtouchMini },
    .{ .name = "FaderPort 8", .hint = "Hold the first two SELECT buttons while you switch it on, and choose Studio One.", .make = faderport },
    .{ .name = "nanoKONTROL2", .hint = "In its native mode, on global channel 1. What it has stored stays as it is.", .make = nano },
    .{ .name = "nanoKONTROL", .hint = "Original model, factory scene 1. Fader 9 controls the master.", .make = Extra.nanoKontrol },
    .{ .name = "nanoPAD2", .hint = "Select manually. Factory scenes 1-4 control two Session rows each. Turn Touch Scale off.", .make = Extra.nanoPad2 },
    .{ .name = "nanoPAD", .hint = "Select manually. Map 4 scenes of 12 momentary pads to notes 36-83 on channel 1.", .make = Extra.nanoPad },
    .{ .name = "DIY 8x8", .hint = "Name your USB MIDI port Symbiosis DIY 8x8. Channel 1, notes 36-99 from bottom left. Velocity drives LEDs.", .make = Extra.diy },
    .{ .name = "Midi Fighter 64", .hint = "With its usual layout, Drum Rack.", .make = fighter64 },
    .{ .name = "Midi Fighter Twister", .make = twister },
    .{ .name = "Midi Fighter Spectra", .hint = "Its first bank, with its usual colors.", .make = spectra },
    .{ .name = "MiniLab 3", .hint = "Choose the DAW program with Shift and pad 3.", .make = minilab },
    .{ .name = "DDJ-FLX4", .hint = "Select hot cue mode. DJ selects the active deck pair AB, CD or EF.", .make = ddj },
    .{ .name = "DDJ-400", .hint = "Select hot cue mode. DJ selects the active deck pair AB, CD or EF.", .make = ddj },
    .{ .name = "Behringer KICK", .hint = "In its MIDI control mode. Over a MIDI cable, choose it by hand at that input. Its pads send nothing until each has SET ALL on, and pad 11 needs note 10.", .make = kick },
    .{ .name = "monome grid 128", .hint = "16 by 8. Start Connect monome in Docs to connect serialosc.", .make = monome128 },
    .{ .name = "monome grid", .hint = "8 by 8. Start Connect monome in Docs to connect serialosc.", .make = monome64 },
    .{ .name = "monome arc", .hint = "Start Connect monome in Docs. Turn for level, press for mute.", .make = monomeArc },
    .{ .name = "16 pads", .hint = "Any device with sixteen pads on channel 10 that begin with C1, as most drum pads do. Copy it to change that.", .make = pads10 },
    .{ .name = "16 pads, channel 1", .hint = "The same on channel 1.", .make = pads1 },
};

/// Puts the parts of a device together. Places are in quarters of a pad.
pub const Kit = struct {
    m: *Model,
    run: u8 = 0,

    pub const Look = struct {
        shape: Model.Shape = .button,
        paint: Paint = .none,
        way: Model.Way = .absolute,
        span: [2]u7 = .{ 0, 127 },
        /// Where its lamp is, if not at the same place.
        lamp: ?Address = null,
        lamp_step: Step = .{ .number = 1 },
        w: u8 = 4,
        h: u8 = 4,
        dx: i16 = 4,
        dy: i16 = 0,
    };
    fn put(k: *Kit, c: Control) void {
        const fresh = k.m.add(c);
        std.debug.assert(fresh);
    }
    pub fn grid(k: *Kit, first: Address, across: Step, down: Step, columns: u8, rows: u8, x: i16, y: i16, look: Look) void {
        k.run += 1;
        for (0..rows) |r| for (0..columns) |c| k.put(.{
            .at = first.plus(across, @intCast(c)).?.plus(down, @intCast(r)).?,
            .lamp = if (look.lamp) |l| l.plus(across, @intCast(c)).?.plus(down, @intCast(r)).? else null,
            .job = .{ .pad = .{ @intCast(c), @intCast(r) } },
            .paint = look.paint,
            .x = x + @as(i16, @intCast(c)) * 4,
            .y = y + @as(i16, @intCast(r)) * 4,
            .run = k.run,
        });
    }
    /// One after the other. Without a number there is nothing.
    pub fn line(k: *Kit, kind: Model.Kind, channel: u4, numbers: []const u7, jobs: []const Job, x: i16, y: i16, look: Look) void {
        k.run += 1;
        for (numbers, jobs, 0..) |n, job, i| k.put(.{
            .at = .{ .kind = kind, .channel = channel, .number = n },
            .lamp = if (look.lamp) |l| l.plus(look.lamp_step, @intCast(i)).? else null,
            .job = job,
            .shape = look.shape,
            .paint = look.paint,
            .way = look.way,
            .span = look.span,
            .x = x + @as(i16, @intCast(i)) * look.dx,
            .y = y + @as(i16, @intCast(i)) * look.dy,
            .w = look.w,
            .h = look.h,
            .run = k.run,
        });
    }
    /// The same number on eight channels.
    fn strips(k: *Kit, kind: Model.Kind, number: u7, tag: Job.Tag, x: i16, y: i16, look: Look) void {
        k.run += 1;
        for (0..8) |i| k.put(.{ .at = .{ .kind = kind, .channel = @intCast(i), .number = number }, .job = .make(tag, @intCast(i), 0), .shape = look.shape, .paint = look.paint, .span = look.span, .x = x + @as(i16, @intCast(i)) * look.dx, .y = y, .w = look.w, .h = look.h, .run = k.run });
    }
    pub fn one(k: *Kit, kind: Model.Kind, channel: u4, number: u7, job: Job, x: i16, y: i16, look: Look) void {
        k.line(kind, channel, &.{number}, &.{job}, x, y, look);
    }
    pub fn ports(k: *Kit, hears: []const u8, tells: []const u8) void {
        k.m.hears = .from(hears);
        k.m.tells = .from(tells);
    }
    fn says(k: *Kit, greeting: []const u8, farewell: []const u8) void {
        k.m.greeting = .from(greeting);
        k.m.farewell = .from(farewell);
    }
};
pub fn build(e: *const Entry, m: *Model) void {
    m.* = .{ .name = .from(e.name), .whole = true };
    var k = Kit{ .m = m };
    e.make(&k);
}
fn note(channel: u4, number: u7) Address {
    return .{ .channel = channel, .number = number };
}
fn cc(channel: u4, number: u7) Address {
    return .{ .kind = .control, .channel = channel, .number = number };
}
/// So many of the same kind. The second number of a send says which one.
pub fn many(comptime tag: Job.Tag, comptime count: usize, comptime which: u8) [count]Job {
    var a: [count]Job = undefined;
    for (&a, 0..) |*x, i| x.* = .make(tag, @intCast(i), which);
    return a;
}
pub fn seq(comptime first: i32, comptime by: i32, comptime count: usize) [count]u7 {
    var a: [count]u7 = undefined;
    for (&a, 0..) |*x, i| x.* = @intCast(first + by * @as(i32, @intCast(i)));
    return a;
}
const right = Step{ .number = 1 };
/// Rows that begin again with every ten, from the top down.
const tens = Step{ .number = -10 };
const eights = Step{ .number = -8 };
const wheel = Kit.Look{ .shape = .knob };
const slider = Kit.Look{ .shape = .fader, .h = 14 };

// Novation.
/// Pads and the buttons above and beside them, as on all the newer Launchpads.
fn programmer(k: *Kit, x: i16, top: *const [8]Job) void {
    k.grid(note(0, 81), right, tens, 8, 8, x, 5, .{ .paint = .colors });
    k.line(.control, 0, &seq(91, 1, 8), top, x, 0, .{ .paint = .colors });
    k.line(.control, 0, &seq(89, -10, 8), &many(.scene, 8, 0), x + 33, 5, .{ .paint = .colors, .dx = 0, .dy = 4 });
}
fn launchpadX(k: *Kit) void {
    k.ports("LPX MIDI|Launchpad X MIDI", "LPX MIDI|Launchpad X MIDI");
    k.says("F0 00 20 29 02 0C 0E 01 F7", "F0 00 20 29 02 0C 0E 00 F7");
    programmer(k, 0, &.{ .up, .down, .left, .right, .session, .keys, .steps, .record });
}
fn launchpadMini3(k: *Kit) void {
    k.ports("LPMiniMK3 MIDI|Launchpad Mini MK3 MIDI", "LPMiniMK3 MIDI|Launchpad Mini MK3 MIDI");
    k.says("F0 00 20 29 02 0D 0E 01 F7", "F0 00 20 29 02 0D 0E 00 F7");
    programmer(k, 0, &.{ .up, .down, .left, .right, .session, .keys, .steps, .mixer });
}
const boards = [8]Job{ .{ .board = 7 }, .{ .board = 5 }, .{ .board = 6 }, .{ .board = 0 }, .{ .board = 1 }, .{ .board = 2 }, .{ .board = 3 }, .{ .board = 4 } };
fn launchpadPro3(k: *Kit) void {
    k.ports("LPProMK3 MIDI|Launchpad Pro MK3 MIDI", "LPProMK3 MIDI|Launchpad Pro MK3 MIDI");
    k.says("F0 00 20 29 02 0E 0E 01 F7", "F0 00 20 29 02 0E 0E 00 F7");
    programmer(k, 5, &.{ .left, .right, .session, .keys, .next_device, .mixer, .steps, .next_page });
    k.one(.control, 0, 90, .shift, 0, 0, .{ .paint = .colors });
    k.line(.control, 0, &seq(80, -10, 8), &.{ .up, .down, .delete, .double, .undo, .stop_all, .play, .record }, 0, 5, .{ .paint = .colors, .dx = 0, .dy = 4 });
    k.line(.control, 0, &seq(101, 1, 8), &many(.select, 8, 0), 5, 38, .{ .paint = .colors });
    k.line(.control, 0, &seq(1, 1, 8), &boards, 5, 42, .{ .paint = .colors });
}
fn launchpadPro(k: *Kit) void {
    k.ports("Launchpad Pro Standalone !MK3", "Launchpad Pro Standalone !MK3");
    k.says("F0 00 20 29 02 10 21 01 F7 F0 00 20 29 02 10 2C 03 F7", "F0 00 20 29 02 10 2C 00 F7");
    programmer(k, 5, &.{ .up, .down, .left, .right, .session, .keys, .steps, .mixer });
    k.line(.control, 0, &seq(80, -10, 8), &.{ .shift, .click, .undo, .delete, .stop_all, .double, .play, .record }, 0, 5, .{ .paint = .colors, .dx = 0, .dy = 4 });
    k.line(.control, 0, &seq(1, 1, 8), &.{ .{ .board = 7 }, .next_page, .{ .board = 5 }, .{ .board = 6 }, .{ .board = 0 }, .{ .board = 1 }, .{ .board = 2 }, .{ .board = 4 } }, 5, 38, .{ .paint = .colors });
}
fn launchpad2(k: *Kit) void {
    k.ports("Launchpad MK2", "Launchpad MK2");
    k.says("F0 00 20 29 02 18 22 00 F7", "");
    k.m.flat = true;
    k.grid(note(0, 81), right, tens, 8, 8, 0, 5, .{ .paint = .colors });
    k.line(.control, 0, &seq(104, 1, 8), &.{ .up, .down, .left, .right, .session, .keys, .steps, .mixer }, 0, 0, .{ .paint = .colors });
    k.line(.note, 0, &seq(89, -10, 8), &many(.scene, 8, 0), 33, 5, .{ .paint = .colors, .dx = 0, .dy = 4 });
}
fn launchpad(k: *Kit) void {
    k.ports("Launchpad !MK2 !MK3 !Pro !LP", "Launchpad !MK2 !MK3 !Pro !LP");
    k.says("B0 00 00 B0 00 01", "B0 00 00");
    k.m.flat = true;
    k.grid(note(0, 0), right, .{ .number = 16 }, 8, 8, 0, 5, .{ .paint = .red_green });
    k.line(.control, 0, &seq(104, 1, 8), &.{ .up, .down, .left, .right, .session, .keys, .steps, .mixer }, 0, 0, .{ .paint = .red_green });
    k.line(.note, 0, &seq(8, 16, 8), &many(.scene, 8, 0), 33, 5, .{ .paint = .red_green, .dx = 0, .dy = 4 });
}
/// Two rows of pads, with a row of knobs above them.
fn launchkeyPads(k: *Kit) void {
    k.says("9F 0C 7F", "9F 0C 00");
    k.grid(note(0, 96), right, .{ .number = 16 }, 8, 2, 5, 6, .{ .paint = .colors });
    k.line(.control, 15, &seq(21, 1, 8), &many(.dial, 8, 0), 5, 1, wheel);
    k.line(.control, 0, &.{ 104, 105 }, &many(.scene, 2, 0), 38, 6, .{ .paint = .colors, .dx = 0, .dy = 4 });
}
fn launchkeyMini3(k: *Kit) void {
    k.ports("Launchkey Mini MK3 DAW", "Launchkey Mini MK3 DAW");
    launchkeyPads(k);
    k.one(.control, 0, 108, .shift, 0, 0, .{});
    k.line(.control, 15, &.{ 103, 102 }, &.{ .left, .right }, 0, 6, .{ .dx = 0, .dy = 4 });
    k.line(.control, 15, &.{ 115, 117 }, &.{ .play, .record }, 43, 6, .{ .dx = 0, .dy = 4 });
    k.m.loose = true;
}
fn launchkey3(k: *Kit) void {
    k.ports("LKMK3 DAW|Launchkey MK3 DAW !Mini", "LKMK3 DAW|Launchkey MK3 DAW !Mini");
    launchkeyPads(k);
    k.one(.control, 0, 108, .shift, 0, 0, .{});
    k.line(.control, 15, &.{ 106, 107 }, &.{ .up, .down }, 0, 6, .{ .paint = .colors, .lamp = cc(0, 106), .dx = 0, .dy = 4 });
    k.line(.control, 15, &.{ 103, 102, 51, 52 }, &.{ .left, .right, .last_device, .next_device }, 43, 1, .{});
    k.line(.control, 15, &.{ 74, 75, 76, 77 }, &.{ .new_clip, .next_page, .click, .undo }, 43, 6, .{});
    k.line(.control, 15, &.{ 115, 116, 117, 118 }, &.{ .play, .halt, .record, .loop }, 43, 10, .{});
    // Only the larger ones have these.
    k.line(.control, 15, &seq(53, 1, 8), &many(.level, 8, 0), 5, 16, slider);
    k.one(.control, 15, 61, .master, 38, 16, slider);
    k.line(.control, 15, &seq(37, 1, 8), &many(.select, 8, 0), 5, 31, .{ .paint = .colors, .lamp = cc(0, 37), .h = 2 });
    k.m.lines = .{ .names = .from("F0 00 20 29 02 0F 04 00 {text} F7"), .values = .from("F0 00 20 29 02 0F 04 01 {text} F7"), .letters = 16, .cells = 1 };
    k.m.loose = true;
}
fn launchkey4(k: *Kit) void {
    k.ports("Launchkey MK4 DAW", "Launchkey MK4 DAW");
    launchkeyPads(k);
    k.one(.control, 6, 63, .shift, 0, 0, .{});
    k.line(.control, 0, &.{ 106, 107 }, &.{ .up, .down }, 0, 6, .{ .paint = .colors, .dx = 0, .dy = 4 });
    k.line(.control, 0, &.{ 103, 102, 51, 52 }, &.{ .left, .right, .last_knobs, .next_knobs }, 43, 1, .{});
    k.line(.control, 0, &.{ 74, 75, 76, 77 }, &.{ .new_clip, .next_page, .click, .undo }, 43, 6, .{});
    k.line(.control, 0, &.{ 115, 116, 117, 118 }, &.{ .play, .halt, .record, .loop }, 43, 10, .{});
    k.line(.control, 15, &seq(5, 1, 8), &many(.level, 8, 0), 5, 16, slider);
    k.one(.control, 15, 13, .master, 38, 16, slider);
    k.line(.control, 0, &seq(37, 1, 8), &many(.select, 8, 0), 5, 31, .{ .paint = .colors, .h = 2 });
    // Nobody says on which channel its buttons speak.
    k.m.loose = true;
}
const xl_ports = "Launch Control XL !LCXL3 !3 !HUI";
fn controlXL(k: *Kit) void {
    k.ports(xl_ports, xl_ports);
    // Preserve the template the musician selected. No mode change or preset write on attach.
    xlLayout(k, false);
}

/// The second layout uses exactly the same physical coordinates and indices.
/// User templates can change channel independently of the CC assignments.
pub const xl_device = blk: {
    @setEvalBranchQuota(200000);
    var m = Model{ .name = .from("Launch Control XL"), .whole = true, .loose = true };
    var k = Kit{ .m = &m };
    k.ports(xl_ports, xl_ports);
    xlLayout(&k, true);
    break :blk m;
};

fn xlLayout(k: *Kit, device: bool) void {
    const ch: u4 = if (device) 15 else 8;
    const pot = Kit.Look{ .shape = .knob, .paint = .red_green };
    for ([_][8]u7{ seq(13, 1, 8), seq(29, 1, 8), seq(49, 1, 8) }, 0..) |controls, row| {
        var jobs = switch (row) {
            0 => many(.send, 8, 0),
            1 => many(.send, 8, 1),
            else => many(.pan, 8, 0),
        };
        if (device) for (&jobs, 0..) |*job, i| {
            job.* = .{ .knob = @intCast(row * 8 + i) };
        };
        k.line(.control, ch, &controls, &jobs, 0, @intCast(5 * row), pot);
    }
    k.line(.control, ch, &seq(77, 1, 8), if (device) &many(.dial, 8, 0) else &many(.level, 8, 0), 0, 15, slider);
    k.line(.note, ch, &.{ 41, 42, 43, 44, 57, 58, 59, 60 }, &many(.select, 8, 0), 0, 30, .{ .paint = .red_green });
    k.line(.note, ch, &.{ 73, 74, 75, 76, 89, 90, 91, 92 }, if (device) &many(.solo, 8, 0) else &many(.mute, 8, 0), 0, 34, .{ .paint = .red_green });
    k.line(.control, ch, &.{ 104, 105, 106, 107 }, if (device) &.{ .last_knobs, .next_knobs, .last_device, .next_device } else &.{ .go_up, .go_down, .left, .right }, 33, 10, .{ .paint = .red_green, .dx = 0, .dy = 4 });
    k.line(.note, ch, &.{ 105, 106, 107, 108 }, &.{ .play, .click, .loop, .record }, 33, 26, .{ .paint = .red_green, .dx = 0, .dy = 3, .h = 3 });
}
fn control3(k: *Kit) void {
    k.ports("LCXL3 DAW|Launch Control XL 3 DAW", "LCXL3 DAW|Launch Control XL 3 DAW");
    k.says("9F 0C 7F", "9F 0C 00");
    k.line(.control, 15, &seq(13, 1, 8), &many(.send, 8, 0), 5, 0, .{ .shape = .knob, .paint = .colors, .lamp = cc(0, 13) });
    k.line(.control, 15, &seq(21, 1, 8), &many(.send, 8, 1), 5, 5, .{ .shape = .knob, .paint = .colors, .lamp = cc(0, 21) });
    k.line(.control, 15, &seq(29, 1, 8), &many(.pan, 8, 0), 5, 10, .{ .shape = .knob, .paint = .colors, .lamp = cc(0, 29) });
    k.line(.control, 15, &seq(5, 1, 8), &many(.level, 8, 0), 5, 15, slider);
    k.line(.control, 0, &seq(37, 1, 8), &many(.select, 8, 0), 5, 30, .{ .paint = .colors });
    k.line(.control, 0, &seq(45, 1, 8), &many(.mute, 8, 0), 5, 34, .{ .paint = .colors });
    k.line(.control, 0, &.{ 106, 107, 103, 102 }, &.{ .go_up, .go_down, .left, .right }, 0, 0, .{ .paint = .colors, .dx = 0, .dy = 4 });
    k.one(.control, 6, 63, .shift, 0, 18, .{});
    k.line(.control, 0, &.{ 118, 116, 65, 66 }, &.{ .record, .play, .click, .loop }, 0, 22, .{ .paint = .colors, .dx = 0, .dy = 4 });
    // Keep channels distinct. The mode report is CC 30 on channel 7 and
    // pan 2 is CC 30 on channel 16. Touch reports use channel 15.
}

// Ableton.
/// What the three have in common. `lit` is what a white lamp is told.
fn pushes(k: *Kit, pads: Paint, rows: Paint, lit: [2]u7, first: bool) void {
    const plain = Kit.Look{ .paint = .onoff, .span = lit };
    k.line(.control, 0, &seq(71, 1, 8), &many(.dial, 8, 0), 10, 0, .{ .shape = .knob, .way = .two });
    k.one(.control, 0, 79, .master, 44, 0, .{ .shape = .knob, .way = .two });
    k.one(.control, 0, 14, .tempo, 0, 0, .{ .shape = .knob, .way = .two });
    k.line(.control, 0, &seq(102, 1, 8), &many(.mute, 8, 0), 10, if (first) 8 else 5, .{ .paint = pads, .h = 2 });
    k.line(.control, 0, &seq(20, 1, 8), &many(.select, 8, 0), 10, if (first) 5 else 8, .{ .paint = rows, .h = 2 });
    k.grid(note(0, 92), right, eights, 8, 8, 10, 11, .{ .paint = pads });
    k.line(.control, 0, &seq(43, -1, 8), &many(.scene, 8, 0), 43, 11, .{ .paint = rows, .dx = 0, .dy = 4 });
    k.line(.control, 0, &.{ 3, 9 }, &.{ .tap, .click }, 0, 5, plain);
    k.line(.control, 0, &.{ 118, 119 }, &.{ .delete, .undo }, 0, 11, plain);
    k.line(.control, 0, &.{ 88, 90 }, &.{ .double, .steps }, 0, 16, plain);
    k.line(.control, 0, &.{ 85, 86 }, &.{ .play, .record }, 0, 39, plain);
    k.line(.control, 0, &.{ 60, 61, 29 }, if (first) &.{ .mute_held, .solo_held, .stop_held } else &.{ .{ .board = 5 }, .{ .board = 6 }, .stop_all }, 48, 8, plain);
    k.line(.control, 0, &.{ 44, 45, 46, 47 }, &.{ .left, .right, .up, .down }, 48, 39, plain);
    k.line(.control, 0, &.{ 54, 55, 62, 63 }, if (first) &.{ .page_down, .page_up, .bank_left, .bank_right } else &.{ .down, .up, .bank_left, .bank_right }, 48, 29, plain);
    k.line(.control, 0, &.{ 48, 49 }, &.{ if (first) .select_only else .launch, .shift }, 48, 34, plain);
}
fn push1(k: *Kit) void {
    const user = "Push User !2 !3|\"Push User Port\"|\"Push 1 User Port\"|\"Push (User Port)\"|\"Push 1 (User Port)\"";
    k.ports(user, user);
    k.says("F0 47 7F 15 62 00 01 01 F7", "F0 47 7F 15 62 00 01 00 F7");
    const lit = [2]u7{ 1, 4 };
    pushes(k, .colors, .own, lit, true);
    k.line(.control, 0, &.{ 87, 89 }, &.{ .new_clip, .write }, 0, 20, .{ .paint = .onoff, .span = lit });
    k.line(.control, 0, &.{ 50, 51, 112, 110 }, &.{ .keys, .session, .mixer, .{ .dials = 3 } }, 48, 13, .{ .paint = .onoff, .span = lit });
    k.line(.control, 0, &.{ 115, 111, 52, 53 }, &.{ .{ .dials = 0 }, .{ .dials = 1 }, .last_device, .next_device }, 48, 18, .{ .paint = .onoff, .span = lit });
    const plain = Kit.Look{ .paint = .onoff, .span = lit };
    k.line(.control, 0, &.{ 114, 57, 116 }, &.{ .{ .dials = 4 }, .accent, .launch_timing }, 48, 23, plain);
    k.line(.control, 0, &.{ 56, 58, 113, 117 }, &.{ .repeat_held, .scales, .show_clip, .double_loop }, 48, 0, plain);
    k.one(.control, 0, 28, .master_view, 43, 5, .{ .paint = .onoff, .span = lit, .h = 3 });
    k.one(.control, 0, 15, .swing, 5, 0, .{ .shape = .knob, .way = .two });
    // Encoder contacts are notes too. Keep them off the instrument track.
    k.line(.note, 0, &seq(0, 1, 8), &many(.touch, 8, 0), 10, 4, .{ .h = 1 });
    k.one(.note, 0, 8, .{ .touch = 8 }, 44, 4, .{ .h = 1 });
    k.one(.note, 0, 9, .{ .touch = 9 }, 5, 4, .{ .h = 1 });
    k.one(.note, 0, 10, .{ .touch = 10 }, 0, 4, .{ .h = 1 });
    k.one(.note, 0, 12, .{ .touch = 11 }, 8, 11, .{ .w = 2 });
    k.one(.bend, 0, 0, .drum_strip, 8, 15, .{ .shape = .fader, .w = 2, .h = 28 });
    // The buttons immediately below the display and the scene lamps have few colors.
    shade(k.m, &.{ .{ 0, 0 }, .{ 1, 0x500000 }, .{ 4, 0xff0000 }, .{ 7, 0x502000 }, .{ 10, 0xff6000 }, .{ 13, 0x505000 }, .{ 16, 0xffff00 }, .{ 19, 0x005000 }, .{ 22, 0x00ff00 } });
    k.m.lines = .{ .names = .from("F0 47 7F 15 18 00 45 00 {text} F7"), .values = .from("F0 47 7F 15 19 00 45 00 {text} F7"), .letters = 68, .cells = 8 };
}
fn push2(k: *Kit) void {
    k.ports("Push 2 User", "Push 2 User");
    k.says("F0 00 21 1D 01 01 0A 01 F7", "F0 00 21 1D 01 01 0A 00 F7");
    const lit = [2]u7{ 16, 127 };
    pushes(k, .own, .own, lit, false);
    k.line(.control, 0, &.{ 87, 89 }, &.{ .new_clip, .write }, 0, 20, .{ .paint = .onoff, .span = lit });
    k.line(.control, 0, &.{ 50, 51, 112, 110 }, &.{ .keys, .session, .mixer, .{ .dials = 3 } }, 48, 13, .{ .paint = .onoff, .span = lit });
    k.line(.control, 0, &.{ 113, 111, 52, 53 }, &.{ .{ .dials = 0 }, .{ .dials = 1 }, .last_device, .next_device }, 48, 18, .{ .paint = .onoff, .span = lit });
    whole(k.m, &push_colors);
}
fn push3(k: *Kit) void {
    k.ports("Push 3 Live", "Push 3 Live");
    k.says("F0 00 21 1D 01 01 1E 00 F7", "");
    const lit = [2]u7{ 16, 127 };
    pushes(k, .own, .own, lit, false);
    k.line(.control, 0, &.{ 92, 89 }, &.{ .new_clip, .write }, 0, 20, .{ .paint = .onoff, .span = lit });
    k.line(.control, 0, &.{ 50, 34, 112, 110 }, &.{ .keys, .session, .mixer, .{ .dials = 3 } }, 48, 13, .{ .paint = .onoff, .span = lit });
    k.line(.control, 0, &.{ 113, 33, 32, 83 }, &.{ .{ .dials = 0 }, .{ .dials = 1 }, .last_device, .next_device }, 48, 18, .{ .paint = .onoff, .span = lit });
    k.one(.control, 0, 70, .walk_down, 48, 0, .{ .shape = .knob, .way = .two });
    whole(k.m, &push_colors);
}
/// As others have measured them on a Push 3. Its maker only promises the first one and
/// the last six.
const push_colors = [128]u24{
    0x000000, 0xff4032, 0x800400, 0xc93c00, 0xac1f00, 0x8c5018, 0x491804, 0xfadc3b,
    0xffc516, 0xb6ff0e, 0x79ff18, 0x34c216, 0x4f8a04, 0x62ff55, 0x297d53, 0x269e72,
    0x31adff, 0x3663fc, 0x1a34ff, 0x1c0ce6, 0x153999, 0x3937ff, 0x5722ff, 0x972bff,
    0x852178, 0xff1032, 0xff2bd4, 0xa63421, 0x995628, 0x876700, 0x90821f, 0x4a8700,
    0x007f12, 0x1853b2, 0x624bad, 0x733a67, 0xf8bcaf, 0xff9b76, 0xffbf5f, 0xd9af71,
    0xfff480, 0xbfba69, 0xbccc88, 0xaeff99, 0x7cdd9f, 0x89b47d, 0x80f3ff, 0x7acefc,
    0x68a1d3, 0x858fc2, 0xbbaaf2, 0xcdbbe4, 0xef8bb0, 0x859d8c, 0x6b756e, 0x84909b,
    0x6a7075, 0x88859d, 0x6c6a75, 0x9d859c, 0x746a74, 0x9c9d85, 0x74756a, 0x9d8484,
    0x756a6a, 0x661914, 0x210806, 0x460300, 0x280000, 0x5d1700, 0x200d00, 0x470c00,
    0x1c0800, 0x3b2b14, 0x1c130a, 0x250e05, 0x0d0602, 0x645817, 0x201c07, 0x664e08,
    0x211902, 0x486605, 0x172101, 0x306609, 0x0f2103, 0x144d08, 0x061902, 0x1f3701,
    0x0a1100, 0x276622, 0x0c210b, 0x143e29, 0x081910, 0x004d36, 0x00180e, 0x134566,
    0x061621, 0x152764, 0x070c20, 0x0a1466, 0x030621, 0x0b045c, 0x03011d, 0x0a1c4c,
    0x040b1e, 0x161666, 0x070721, 0x220d66, 0x0b0421, 0x3c1166, 0x130521, 0x350d30,
    0x11040f, 0x660614, 0x210206, 0x661154, 0x21051b, 0x000000, 0x595959, 0x1a1a1a,
    0xffffff, 0x595959, 0xcccccc, 0x404040, 0x141414, 0x0000ff, 0x00ff00, 0xff0000,
};
fn whole(m: *Model, colors: *const [128]u24) void {
    for (colors, m.shades[0..128], 0..) |c, *s, i| s.* = .{ .value = @intCast(i), .color = c };
    m.shade_count = 128;
}
fn shade(m: *Model, some: []const struct { u7, u24 }) void {
    for (some, m.shades[0..some.len]) |x, *s| s.* = .{ .value = x[0], .color = x[1] };
    m.shade_count = some.len;
}

// Akai.
const lamp1 = Kit.Look{ .paint = .onoff, .span = .{ 0, 1 } };
// The MIDImix factory layout skips CCs 32–45 between strips four and five.
// SOLO changes the notes of the MUTE row in hardware. Show both sets of
// buttons in the editor so that the two banks of lamps are independent.
fn midiMix(k: *Kit) void {
    const ports = "\"MIDI Mix\"|\"MIDImix\"";
    k.ports(ports, ports);
    k.line(.control, 0, &.{ 16, 20, 24, 28, 46, 50, 54, 58 }, &many(.send, 8, 0), 0, 0, wheel);
    k.line(.control, 0, &.{ 17, 21, 25, 29, 47, 51, 55, 59 }, &many(.send, 8, 1), 0, 5, wheel);
    k.line(.control, 0, &.{ 18, 22, 26, 30, 48, 52, 56, 60 }, &many(.pan, 8, 0), 0, 10, wheel);
    const button = Kit.Look{ .paint = .onoff, .h = 3 };
    k.line(.note, 0, &seq(1, 3, 8), &many(.mute, 8, 0), 0, 15, button);
    k.line(.note, 0, &seq(2, 3, 8), &many(.solo, 8, 0), 0, 18, button);
    k.line(.note, 0, &seq(3, 3, 8), &many(.arm, 8, 0), 0, 21, button);
    k.line(.note, 0, &.{ 25, 26 }, &.{ .bank_left, .bank_right }, 33, 10, .{ .paint = .onoff, .dx = 0, .dy = 4 });
    k.one(.note, 0, 27, .shift, 33, 18, .{});
    k.line(.control, 0, &.{ 19, 23, 27, 31, 49, 53, 57, 61 }, &many(.level, 8, 0), 0, 25, slider);
    k.one(.control, 0, 62, .master, 33, 25, slider);
}
fn apc40(k: *Kit) void {
    k.ports("APC40 !mk", "APC40 !mk");
    // The rings show where a pan is, and how far a knob is open.
    k.says("F0 47 7F 73 60 00 04 41 01 00 00 F7 B0 38 03 B0 39 03 B0 3A 03 B0 3B 03 B0 3C 03 B0 3D 03 B0 3E 03 B0 3F 03 B0 18 02 B0 19 02 B0 1A 02 B0 1B 02 B0 1C 02 B0 1D 02 B0 1E 02 B0 1F 02", "F0 47 7F 73 60 00 04 40 01 00 00 F7");
    k.m.flat = true;
    k.grid(note(0, 0x35), .{ .channel = 1 }, right, 8, 5, 0, 0, .{ .paint = .traffic });
    strips40(k);
    k.line(.note, 0, &seq(0x52, 1, 5), &many(.scene, 5, 0), 33, 0, .{ .paint = .onoff, .span = .{ 0, 1 }, .dx = 0, .dy = 4 });
    k.line(.note, 0, &.{ 0x57, 0x58, 0x59, 0x5a }, &.{ .{ .dials = 0 }, .{ .dials = 1 }, .{ .dials = 2 }, .{ .dials = 3 } }, 39, 5, lamp1);
    k.line(.note, 0, &.{ 0x3c, 0x3d, 0x3e, 0x41 }, &.{ .last_device, .next_device, .next_page, .click }, 39, 21, lamp1);
    k.line(.note, 0, &.{ 0x3a, 0x3b, 0x3f, 0x40 }, &.{ .undo, .launch, .new_clip, .write }, 39, 25, lamp1);
    k.line(.note, 0, &.{ 0x5b, 0x5c, 0x5d, 0x63 }, &.{ .play, .halt, .record, .tap }, 39, 30, .{});
    k.line(.note, 0, &.{ 0x61, 0x60, 0x5e, 0x5f }, &.{ .left, .right, .up, .down }, 39, 34, .{});
    k.line(.note, 0, &.{ 0x62, 0x65, 0x64 }, &.{ .shift, .last_knobs, .next_knobs }, 39, 38, .{});
    k.one(.control, 0, 0x2f, .walk_down, 33, 25, .{ .shape = .knob, .way = .two });
}
/// The columns, the faders and the knobs, which both of them have.
fn strips40(k: *Kit) void {
    k.strips(.note, 0x34, .stop, 0, 21, lamp1);
    k.strips(.note, 0x33, .select, 0, 25, lamp1);
    const low = Kit.Look{ .paint = .onoff, .span = .{ 0, 1 }, .h = 3 };
    k.strips(.note, 0x32, .mute, 0, 29, low);
    k.strips(.note, 0x31, .solo, 0, 32, low);
    k.strips(.note, 0x30, .arm, 0, 35, low);
    k.strips(.control, 7, .level, 0, 40, slider);
    k.one(.control, 0, 0x0e, .master, 33, 40, slider);
    k.one(.note, 0, 0x51, .stop_all, 33, 21, .{});
    k.line(.control, 0, &seq(0x30, 1, 4), &many(.dial, 4, 0), 39, 0, .{ .shape = .knob, .paint = .value });
    k.line(.control, 0, &seq(0x34, 1, 4), &.{ .{ .dial = 4 }, .{ .dial = 5 }, .{ .dial = 6 }, .{ .dial = 7 } }, 55, 0, .{ .shape = .knob, .paint = .value });
    k.line(.control, 0, &seq(0x10, 1, 4), &many(.knob, 4, 0), 39, 10, .{ .shape = .knob, .paint = .value });
    k.line(.control, 0, &seq(0x14, 1, 4), &.{ .{ .knob = 4 }, .{ .knob = 5 }, .{ .knob = 6 }, .{ .knob = 7 } }, 39, 15, .{ .shape = .knob, .paint = .value });
}
// The serialosc bridge normalizes orientation and translates 0..127 feedback.
fn monome64(k: *Kit) void {
    k.ports("Symbiosis monome grid !128", "Symbiosis monome grid !128");
    k.grid(note(0, 0), right, .{ .number = 8 }, 8, 8, 0, 0, .{ .paint = .traffic });
}
fn monome128(k: *Kit) void {
    k.ports("Symbiosis monome grid 128", "Symbiosis monome grid 128");
    k.grid(note(0, 0), right, .{ .number = 16 }, 16, 8, 0, 0, .{ .paint = .traffic });
}
fn monomeArc(k: *Kit) void {
    k.ports("Symbiosis monome arc", "Symbiosis monome arc");
    k.line(.control, 0, &seq(16, 1, 4), &many(.level, 4, 0), 0, 0, .{ .shape = .knob, .way = .two, .paint = .value });
    k.line(.note, 0, &seq(20, 1, 4), &many(.mute, 4, 0), 0, 4, .{});
}

// Only the dedicated DAW pair participates. The identity check and DAW
// lifetime are handled by the built-in driver, never by a copied profile.
fn apc64(k: *Kit) void {
    const ports = "\"APC64 DAW\"|=APC64|=Akai APC64";
    k.ports(ports, ports);
    k.m.flat = true;
    const rgb = Kit.Look{ .paint = .colors };
    const lamp = Kit.Look{ .paint = .onoff, .span = .{ 0, 1 } };
    k.grid(note(6, 56), right, eights, 8, 8, 0, 10, rgb);
    k.line(.note, 0, &seq(112, 1, 8), &many(.scene, 8, 0), 33, 10, .{ .paint = .onoff, .dx = 0, .dy = 4 });
    k.line(.note, 0, &seq(100, 1, 8), &many(.select, 8, 0), 0, 43, rgb);
    k.line(.note, 0, &seq(64, 1, 8), &many(.arm, 8, 0), 0, 48, rgb);
    k.line(.note, 0, &seq(108, 1, 4), &.{ .{ .board = 7 }, .{ .board = 5 }, .{ .board = 6 }, .{ .board = 4 } }, 38, 43, lamp);
    k.line(.note, 0, &seq(72, 1, 6), &.{ .tap, .delete, .double, .launch_timing, .steps, .undo }, 0, 0, lamp);
    k.line(.note, 0, &seq(91, 1, 3), &.{ .play, .record, .halt }, 0, 5, lamp);
    k.line(.note, 0, &seq(94, 1, 4), &.{ .down, .up, .left, .right }, 12, 5, lamp);
    k.one(.note, 0, 120, .shift, 28, 5, lamp);
    k.one(.control, 0, 90, .walk_across, 25, 0, .{ .shape = .knob, .way = .two });
    k.one(.note, 0, 90, .select_only, 29, 0, lamp);
    k.line(.note, 0, &seq(121, 1, 6), &.{ .{ .dials = 3 }, .{ .dials = 4 }, .{ .dials = 0 }, .{ .dials = 1 }, .{ .dials = 5 }, .{ .dials = 6 } }, 38, 5, lamp);
    k.strips(.bend, 0, .dial, 38, 10, .{ .shape = .fader, .paint = .value, .h = 27 });
    k.line(.note, 0, &seq(82, 1, 8), &many(.touch, 8, 0), 38, 38, .{});
}

fn apc40b(k: *Kit) void {
    k.ports("APC40 mk", "APC40 mk");
    k.says("F0 47 7F 29 60 00 04 41 01 00 00 F7 B0 38 03 B0 39 03 B0 3A 03 B0 3B 03 B0 3C 03 B0 3D 03 B0 3E 03 B0 3F 03 B0 18 02 B0 19 02 B0 1A 02 B0 1B 02 B0 1C 02 B0 1D 02 B0 1E 02 B0 1F 02", "F0 47 7F 29 60 00 04 40 01 00 00 F7");
    k.m.flat = true;
    k.grid(note(0, 32), right, eights, 8, 5, 0, 0, .{ .paint = .colors });
    strips40(k);
    k.line(.note, 0, &seq(0x52, 1, 5), &many(.scene, 5, 0), 33, 0, .{ .paint = .colors, .dx = 0, .dy = 4 });
    k.line(.note, 0, &.{ 0x57, 0x58, 0x59, 0x5a }, &.{ .{ .dials = 0 }, .{ .dials = 1 }, .{ .dials = 3 }, .click }, 39, 5, lamp1);
    k.line(.note, 0, &.{ 0x3a, 0x3b, 0x3c, 0x3d }, &.{ .last_device, .next_device, .last_knobs, .next_knobs }, 39, 21, lamp1);
    k.line(.note, 0, &.{ 0x3e, 0x3f, 0x40, 0x41 }, &.{ .undo, .launch, .next_page, .write }, 39, 25, lamp1);
    k.line(.note, 0, &.{ 0x5b, 0x5d, 0x66, 0x63 }, &.{ .play, .record, .new_clip, .tap }, 39, 30, lamp1);
    k.line(.note, 0, &.{ 0x61, 0x60, 0x5e, 0x5f }, &.{ .left, .right, .up, .down }, 39, 34, .{});
    k.line(.note, 0, &.{ 0x62, 0x64, 0x65, 0x5c }, &.{ .shift, .bank_left, .bank_right, .halt }, 39, 38, .{});
    k.one(.control, 0, 0x2f, .walk_down, 33, 25, .{ .shape = .knob, .way = .two });
    k.one(.control, 0, 0x0d, .tempo, 33, 30, .{ .shape = .knob, .way = .two });
}
/// The scenes at the right, a row of buttons below and nine faders.
fn mini(k: *Kit, scenes: u7, below: u7, shift: u7, jobs: *const [8]Job) void {
    k.line(.note, 0, &.{ scenes, scenes + 1, scenes + 2, scenes + 3, scenes + 4, scenes + 5, scenes + 6, scenes + 7 }, &many(.scene, 8, 0), 33, 0, .{ .paint = .onoff, .span = .{ 0, 1 }, .dx = 0, .dy = 4 });
    k.line(.note, 0, &.{ below, below + 1, below + 2, below + 3, below + 4, below + 5, below + 6, below + 7 }, jobs, 0, 33, lamp1);
    k.one(.note, 0, shift, .shift, 33, 33, .{});
    k.line(.control, 0, &seq(48, 1, 8), &many(.level, 8, 0), 0, 38, slider);
    k.one(.control, 0, 56, .master, 33, 38, slider);
}
fn apcMini(k: *Kit) void {
    k.ports("APC mini !mk2", "APC mini !mk2");
    k.m.flat = true;
    k.grid(note(0, 56), right, eights, 8, 8, 0, 0, .{ .paint = .traffic });
    mini(k, 82, 64, 98, &.{ .up, .down, .left, .right, .session, .keys, .steps, .mixer });
}
fn apcMini2(k: *Kit) void {
    const ports = "APC mini mk2 Control|APC mini mk2 !Notes !MIDI !Port|\"APC mini mk2 MIDI 1\"|APC mini mk2 MIDIIN1|APC mini mk2 MIDIOUT1|APC mini mk2 Port 1";
    k.ports(ports, ports);
    k.m.flat = true;
    // On the first channel its lamps are nearly dark.
    k.grid(note(0, 56), right, eights, 8, 8, 0, 0, .{ .paint = .colors, .lamp = note(6, 56) });
    mini(k, 0x70, 0x64, 0x7a, &.{ .session, .keys, .steps, .mixer, .up, .down, .left, .right });
}
fn key25(k: *Kit, way: Model.Way) void {
    k.m.flat = true;
    k.line(.note, 0, &seq(0x40, 1, 8), &.{ .up, .down, .left, .right, .session, .keys, .steps, .mixer }, 0, 21, lamp1);
    k.line(.note, 0, &seq(0x52, 1, 5), &many(.scene, 5, 0), 33, 0, .{ .paint = .onoff, .span = .{ 0, 1 }, .dx = 0, .dy = 4 });
    k.line(.note, 0, &.{ 0x51, 0x62 }, &.{ .stop_all, .shift }, 33, 21, .{});
    k.line(.note, 0, &.{ 0x5b, 0x5d }, &.{ .play, .record }, 42, 21, .{});
    k.line(.control, 0, &seq(48, 1, 4), &many(.dial, 4, 0), 38, 0, .{ .shape = .knob, .way = way });
    k.line(.control, 0, &seq(52, 1, 4), &.{ .{ .dial = 4 }, .{ .dial = 5 }, .{ .dial = 6 }, .{ .dial = 7 } }, 38, 5, .{ .shape = .knob, .way = way });
}
fn apcKey(k: *Kit) void {
    k.ports("APC Key 25 !mk2", "APC Key 25 !mk2");
    k.grid(note(0, 32), right, eights, 8, 5, 0, 0, .{ .paint = .traffic });
    key25(k, .absolute);
    // Its keys are on the same port.
    k.m.whole = false;
}
fn apcKey2(k: *Kit) void {
    const ports = "APC Key 25 mk2 Control|\"APC Key 25 mk2 MIDI 2\"|\"APC Key 25 mk2 2\"|APC Key 25 mk2 MIDIIN2|APC Key 25 mk2 MIDIOUT2";
    k.ports(ports, ports);
    k.grid(note(0, 32), right, eights, 8, 5, 0, 0, .{ .paint = .colors, .lamp = note(6, 32) });
    key25(k, .two);
}
fn fire(k: *Kit) void {
    k.ports("STUDIO FIRE|Akai Fire", "STUDIO FIRE|Akai Fire");
    k.says("B0 7F 00", "B0 7F 00");
    k.m.mix = .from("F0 47 7F 43 65 00 04 {num} {r} {g} {b} F7");
    k.grid(note(0, 0x36), right, .{ .number = 16 }, 16, 4, 5, 6, .{ .paint = .mixed, .lamp = note(0, 0) });
    const green = [2]u7{ 1, 2 };
    k.line(.note, 0, &.{ 0x24, 0x25, 0x26, 0x27 }, &many(.scene, 4, 0), 0, 6, .{ .paint = .onoff, .span = green, .lamp = cc(0, 0x24), .dx = 0, .dy = 4 });
    k.line(.control, 0, &seq(0x10, 1, 4), &many(.dial, 4, 0), 5, 0, .{ .shape = .knob, .way = .two });
    k.one(.control, 0, 0x76, .walk_down, 61, 0, .{ .shape = .knob, .way = .two });
    k.one(.note, 0, 0x19, .launch, 65, 0, .{});
    k.line(.note, 0, &.{ 0x1f, 0x20, 0x21, 0x22, 0x23 }, &.{ .up, .down, .new_clip, .left, .right }, 25, 1, .{ .paint = .onoff, .span = .{ 1, 2 }, .lamp = cc(0, 0x1f) });
    k.line(.note, 0, &.{ 0x2c, 0x2d, 0x2e, 0x2f }, &.{ .steps, .keys, .mixer, .session }, 0, 23, .{ .paint = .onoff, .span = .{ 1, 3 }, .lamp = cc(0, 0x2c) });
    k.line(.note, 0, &.{ 0x30, 0x31, 0x32 }, &.{ .shift, .delete, .click }, 17, 23, .{ .paint = .onoff, .span = .{ 1, 3 }, .lamp = cc(0, 0x30) });
    k.line(.note, 0, &.{ 0x33, 0x34, 0x35 }, &.{ .play, .halt, .record }, 30, 23, .{ .paint = .onoff, .span = .{ 1, 4 }, .lamp = cc(0, 0x33) });
    k.one(.note, 0, 0x1a, .{ .dials = 0 }, 0, 0, .{});
}

// Mixers.
/// Everything that belongs to the eight columns of such a mixer.
fn mixerStrips(k: *Kit) void {
    k.line(.control, 0, &seq(16, 1, 8), &many(.dial, 8, 0), 0, 0, .{ .shape = .knob, .paint = .value, .way = .sign, .lamp = cc(0, 48), .span = .{ 17, 27 } });
    k.line(.note, 0, &seq(0, 1, 8), &many(.arm, 8, 0), 0, 5, .{ .paint = .onoff, .h = 2 });
    k.line(.note, 0, &seq(8, 1, 8), &many(.solo, 8, 0), 0, 7, .{ .paint = .onoff, .h = 2 });
    k.line(.note, 0, &seq(16, 1, 8), &many(.mute, 8, 0), 0, 9, .{ .paint = .onoff, .h = 2 });
    k.line(.note, 0, &seq(24, 1, 8), &many(.select, 8, 0), 0, 11, .{ .paint = .onoff, .h = 2 });
    k.strips(.bend, 0, .level, 0, 14, .{ .shape = .fader, .paint = .value, .h = 16 });
    k.line(.note, 0, &seq(104, 1, 8), &many(.touch, 8, 0), 0, 30, .{ .h = 1 });
}
fn mixerRest(k: *Kit) void {
    const lamp = Kit.Look{ .paint = .onoff };
    k.one(.bend, 8, 0, .master, 33, 14, .{ .shape = .fader, .paint = .value, .h = 16 });
    k.one(.note, 0, 112, .{ .touch = 8 }, 33, 30, .{ .h = 1 });
    k.line(.note, 0, &.{ 42, 41, 44, 43, 45 }, &.{ .{ .dials = 0 }, .{ .dials = 1 }, .{ .dials = 2 }, .{ .dials = 3 }, .next_device }, 38, 0, lamp);
    k.line(.note, 0, &.{ 46, 47, 48, 49, 40 }, &.{ .bank_left, .bank_right, .left, .right, .last_device }, 38, 4, lamp);
    k.line(.note, 0, &seq(54, 1, 8), &many(.scene, 8, 0), 38, 9, .{});
    k.line(.note, 0, &.{ 70, 81, 89, 75, 74 }, &.{ .shift, .undo, .click, .write, .back }, 38, 13, lamp);
    k.line(.note, 0, &.{ 91, 92, 93, 94, 95, 86 }, &.{ .before, .after, .halt, .play, .record, .loop }, 38, 18, lamp);
    k.line(.note, 0, &.{ 96, 97, 98, 99, 83 }, &.{ .go_up, .go_down, .go_left, .go_right, .launch }, 38, 23, .{});
    k.one(.control, 0, 60, .walk_down, 59, 23, .{ .shape = .knob, .way = .sign, .w = 6, .h = 6 });
}
fn mackie(k: *Kit) void {
    const names = "Mackie !Ext !XT|X-Touch !Mini !Compact !Ext|MCU !Minilab|KeyLab DAW|iCON !Ext|Platform M+";
    k.ports(names, names);
    k.says("F0 00 00 66 14 00 F7", "F0 00 00 66 14 62 F7");
    k.m.lines = .{ .names = .from("F0 00 00 66 14 12 00 {text} F7"), .values = .from("F0 00 00 66 14 12 38 {text} F7") };
    mixerStrips(k);
    mixerRest(k);
}
fn extender(k: *Kit) void {
    const names = "Mackie Ext|Mackie XT|X-Touch Ext|iCON Ext";
    k.ports(names, names);
    k.says("F0 00 00 66 15 00 F7", "F0 00 00 66 15 62 F7");
    k.m.lines = .{ .names = .from("F0 00 00 66 15 12 00 {text} F7"), .values = .from("F0 00 00 66 15 12 38 {text} F7") };
    mixerStrips(k);
}
fn xtouchCompact(k: *Kit) void {
    k.ports("X-Touch Compact", "X-Touch Compact");
    k.says("B0 7F 01", "B0 7F 00");
    mixerStrips(k);
    mixerRest(k);
}
fn xtouchMini(k: *Kit) void {
    k.ports("X-Touch Mini", "X-Touch Mini");
    k.says("B0 7F 01", "B0 7F 00");
    k.line(.control, 0, &seq(16, 1, 8), &many(.dial, 8, 0), 0, 0, .{ .shape = .knob, .paint = .value, .way = .sign, .lamp = cc(0, 48), .span = .{ 17, 27 } });
    k.line(.note, 0, &.{ 89, 90, 40, 41, 42, 43, 44, 45 }, &.{ .click, .stop_all, .{ .dials = 0 }, .{ .dials = 1 }, .{ .dials = 2 }, .{ .dials = 3 }, .last_device, .next_device }, 0, 5, .{ .paint = .onoff });
    k.line(.note, 0, &.{ 87, 88, 91, 92, 86, 93, 94, 95 }, &.{ .bank_left, .bank_right, .go_up, .go_down, .launch, .halt, .play, .record }, 0, 9, .{ .paint = .onoff });
    k.line(.note, 0, &.{ 84, 85 }, &.{ .last_knobs, .next_knobs }, 38, 5, .{ .paint = .onoff, .dx = 0, .dy = 4 });
    k.one(.bend, 8, 0, .master, 33, 0, .{ .shape = .fader, .h = 13 });
}
fn faderport(k: *Kit) void {
    k.ports("PreSonus FP8 !MIDI|FaderPort 8", "PreSonus FP8 !MIDI|FaderPort 8");
    k.says("A0 00 00", "");
    k.m.alive = .from("A0 00 00");
    k.m.mix = .from("90 {num} 7F 91 {num} {r} 92 {num} {g} 93 {num} {b}");
    k.m.lines = .{ .names = .from("F0 00 01 06 02 12 {num} 00 00 {text} F7"), .values = .from("F0 00 01 06 02 12 {num} 01 00 {text} F7"), .letters = 56, .cells = 8 };
    k.line(.note, 0, &seq(24, 1, 8), &many(.select, 8, 0), 6, 0, .{ .paint = .mixed });
    k.line(.note, 0, &seq(16, 1, 8), &many(.mute, 8, 0), 6, 4, .{ .paint = .onoff });
    k.line(.note, 0, &seq(8, 1, 8), &many(.solo, 8, 0), 6, 8, .{ .paint = .onoff });
    k.strips(.bend, 0, .level, 6, 13, .{ .shape = .fader, .paint = .value, .h = 16 });
    k.line(.note, 0, &seq(104, 1, 8), &many(.touch, 8, 0), 6, 29, .{ .h = 1 });
    k.one(.control, 0, 16, .{ .knob = 0 }, 0, 0, .{ .shape = .knob, .way = .sign });
    k.line(.note, 0, &.{ 0x06, 0x00, 0x01, 0x02 }, &.{ .shift, .next_device, .last_device, .stop_all }, 0, 13, .{ .paint = .onoff, .dx = 0, .dy = 4 });
    k.one(.control, 0, 60, .walk_across, 41, 0, .{ .shape = .knob, .way = .sign, .w = 6, .h = 6 });
    k.line(.note, 0, &.{ 0x2e, 0x2f, 0x53 }, &.{ .bank_left, .bank_right, .launch }, 40, 8, .{ .paint = .onoff });
    k.line(.note, 0, &.{ 0x3b, 0x56, 0x4b }, &.{ .click, .loop, .write }, 40, 13, .{ .paint = .onoff });
    k.line(.note, 0, &.{ 0x5b, 0x5c, 0x5d }, &.{ .before, .after, .halt }, 40, 21, .{ .paint = .onoff });
    k.line(.note, 0, &.{ 0x5e, 0x5f, 0x46 }, &.{ .play, .record, .new_clip }, 40, 25, .{ .paint = .onoff });
}
fn nano(k: *Kit) void {
    k.ports("nanoKONTROL2", "nanoKONTROL2");
    k.says("F0 42 40 00 01 13 00 00 00 01 F7", "F0 42 40 00 01 13 00 00 00 00 F7");
    const lamp = Kit.Look{ .paint = .onoff };
    const small = Kit.Look{ .paint = .onoff, .w = 3, .h = 4, .dx = 7 };
    k.line(.control, 15, &seq(0x10, 1, 8), &many(.dial, 8, 0), 25, 0, .{ .shape = .knob, .dx = 7 });
    k.line(.control, 15, &seq(0, 1, 8), &many(.level, 8, 0), 25, 5, .{ .shape = .fader, .dx = 7, .w = 3, .h = 13 });
    k.line(.control, 15, &seq(0x20, 1, 8), &many(.solo, 8, 0), 22, 5, small);
    k.line(.control, 15, &seq(0x30, 1, 8), &many(.mute, 8, 0), 22, 9, small);
    k.line(.control, 15, &seq(0x40, 1, 8), &many(.arm, 8, 0), 22, 13, small);
    k.line(.control, 15, &.{ 0x3a, 0x3b }, &.{ .bank_left, .bank_right }, 0, 0, .{});
    k.line(.control, 15, &.{ 0x2e, 0x3c, 0x3d, 0x3e }, &.{ .loop, .launch, .go_up, .go_down }, 0, 8, lamp);
    k.line(.control, 15, &.{ 0x2b, 0x2c, 0x2a, 0x29, 0x2d }, &.{ .before, .after, .halt, .play, .record }, 0, 13, lamp);
}

// Everybody else.
fn fighter64(k: *Kit) void {
    k.ports("Midi Fighter 64", "Midi Fighter 64");
    k.run = 1;
    // Four quarters of four by four, as in a drum rack.
    for (0..8) |r| for (0..8) |c| {
        const up = 7 - r;
        const n: u7 = @intCast(36 + c % 4 + 4 * (up % 4) + 16 * (up / 4) + 32 * (c / 4));
        k.put(.{ .at = note(2, n), .job = .{ .pad = .{ @intCast(c), @intCast(r) } }, .paint = .colors, .x = @intCast(4 * c), .y = @intCast(4 * r), .run = 1 });
    };
    k.m.flat = true;
}
fn twister(k: *Kit) void {
    k.ports("Midi Fighter Twister", "Midi Fighter Twister");
    for (0..4) |r| {
        const y: i16 = @intCast(5 * r);
        const from: u7 = @intCast(4 * r);
        const first: u8 = @intCast(4 * (r % 2));
        const tag: Job.Tag = if (r < 2) .knob else .level;
        const press: Job.Tag = if (r < 2) .scene else .mute;
        k.line(.control, 0, &.{ from, from + 1, from + 2, from + 3 }, &.{ .make(tag, first, 0), .make(tag, first + 1, 0), .make(tag, first + 2, 0), .make(tag, first + 3, 0) }, 3, y, .{ .shape = .knob, .paint = .value });
        k.line(.control, 1, &.{ from, from + 1, from + 2, from + 3 }, &.{ .make(press, first, 0), .make(press, first + 1, 0), .make(press, first + 2, 0), .make(press, first + 3, 0) }, 3, y + 4, .{ .paint = .onoff, .h = 1 });
    }
    k.line(.control, 3, &.{ 8, 10 }, &.{ .last_device, .next_device }, 0, 2, .{ .w = 2, .dx = 0, .dy = 10 });
    k.line(.control, 3, &.{ 11, 13 }, &.{ .bank_left, .bank_right }, 20, 2, .{ .w = 2, .dx = 0, .dy = 10 });
}
fn spectra(k: *Kit) void {
    k.ports("Midi Fighter Spectra", "Midi Fighter Spectra");
    k.grid(note(2, 48), right, .{ .number = -4 }, 4, 4, 3, 0, .{ .paint = .own });
    shade(k.m, &.{ .{ 0, 0 }, .{ 13, 0xff0000 }, .{ 19, 0xff6000 }, .{ 25, 0x502000 }, .{ 31, 0xffff00 }, .{ 37, 0x505000 }, .{ 43, 0x80ff00 }, .{ 49, 0x285000 }, .{ 55, 0x00ff00 }, .{ 61, 0x005000 }, .{ 67, 0x00ffff }, .{ 73, 0x005050 }, .{ 79, 0x0000ff }, .{ 85, 0x000050 }, .{ 91, 0x8000ff }, .{ 97, 0x280050 }, .{ 103, 0xff00ff }, .{ 109, 0x500050 }, .{ 115, 0xffffff } });
    k.line(.note, 3, &.{ 22, 21, 20 }, &.{ .up, .down, .next_page }, 0, 2, .{ .w = 2, .dx = 0, .dy = 4 });
    k.line(.note, 3, &.{ 25, 24, 23 }, &.{ .left, .right, .play }, 20, 2, .{ .w = 2, .dx = 0, .dy = 4 });
    k.m.flat = true;
}
fn minilab(k: *Kit) void {
    k.ports("Minilab3 MIDI|MiniLab 3 MIDI", "Minilab3 MIDI|MiniLab 3 MIDI");
    k.says("F0 00 20 6B 7F 42 02 02 40 6A 21 F7", "F0 00 20 6B 7F 42 02 02 40 6A 20 F7");
    k.grid(note(9, 36), right, .{}, 8, 1, 0, 12, .{});
    k.line(.control, 0, &.{ 86, 87, 89, 90 }, &many(.knob, 4, 0), 5, 0, wheel);
    k.line(.control, 0, &.{ 110, 111, 116, 117 }, &.{ .{ .knob = 4 }, .{ .knob = 5 }, .{ .knob = 6 }, .{ .knob = 7 } }, 5, 5, wheel);
    k.line(.control, 0, &.{ 14, 15, 30, 31 }, &many(.level, 4, 0), 22, 0, .{ .shape = .fader, .h = 10 });
    k.one(.control, 0, 28, .walk_down, 0, 0, .{ .shape = .knob, .way = .offset });
    k.line(.control, 0, &.{ 118, 27 }, &.{ .launch, .shift }, 0, 5, .{ .h = 3, .dx = 0, .dy = 3 });
    k.line(.control, 0, &.{ 105, 106, 107, 108, 109 }, &.{ .loop, .halt, .play, .record, .tap }, 0, 17, .{});
    // Its keys are on the same port.
    k.m.whole = false;
}
/// What its MIDI page has when nobody has changed anything: notes from 0 on for the first
/// bank, and controls for the rest, all on channel 1. A button says 127 and then 0. The
/// knobs count up and down between 0 and 127. No lamp of it answers to MIDI there.
fn kick(k: *Kit) void {
    k.ports("\"Behringer KICK\"", "\"Behringer KICK\"");
    k.grid(note(0, 12), right, .{ .number = -4 }, 4, 4, 0, 5, .{});
    k.line(.control, 0, &.{ 20, 21, 22, 23 }, &many(.knob, 4, 0), 18, 0, .{ .shape = .knob, .dx = 5 });
    // The two ways of its XY pad.
    k.line(.control, 0, &.{ 24, 25 }, &.{ .{ .knob = 4 }, .{ .knob = 5 } }, 0, 0, .{ .shape = .knob, .dx = 5 });
    // BROWSER, TRACK MIX, TRACK MUTE, NEXT SEQ.
    k.line(.control, 0, &.{ 7, 13, 4, 3 }, &.{ .session, .mixer, .{ .board = 5 }, .go_down }, 18, 5, .{ .dx = 5 });
    // TAP, UNDO, COPY, ENTER.
    k.line(.control, 0, &.{ 9, 8, 16, 10 }, &.{ .tap, .undo, .double, .launch }, 18, 10, .{ .dx = 5 });
    // STEP SEQ, SAMPLER, SAMPLE EDIT, PROGRAM EDIT.
    k.line(.control, 0, &.{ 2, 18, 5, 6 }, &.{ .steps, .record, .next_page, .keys }, 18, 15, .{ .dx = 5 });
    // ERASE, and TC, which shares its number with PAD MUTE.
    k.line(.control, 0, &.{ 12, 14 }, &.{ .delete, .click }, 18, 20, .{ .dx = 5 });
    // It sends every hit as loud as it gets, unless VELOCITY is on for the pad.
    k.m.whole = false;
}
fn pads10(k: *Kit) void {
    k.grid(note(9, 48), right, .{ .number = -4 }, 4, 4, 0, 0, .{ .paint = .onoff });
    k.m.whole = false;
}
fn pads1(k: *Kit) void {
    k.grid(note(0, 48), right, .{ .number = -4 }, 4, 4, 0, 0, .{ .paint = .onoff });
    k.m.whole = false;
}

test "every built-in device is complete, and its messages can be read" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Model);
    defer alloc.destroy(m);
    const back = try alloc.create(Model);
    defer alloc.destroy(back);
    var wrong: usize = 0;
    for (&all, 0..) |*e, i| {
        errdefer std.debug.print("{s}\n", .{e.name});
        build(e, m);
        try std.testing.expect(m.count > 0);
        for (&all, 0..) |*o, k| if (k != i) try std.testing.expect(!std.mem.eql(u8, o.name, e.name));
        for ([_][]const u8{ m.greeting.text(), m.farewell.text(), m.mix.text(), m.alive.text(), m.lines.names.text(), m.lines.values.text() }) |x| {
            const p = try midi.Phrase.read(x);
            // Nothing was cut off.
            try std.testing.expect(x.len == 0 or p.count > 0);
        }
        var own = false;
        var grid: usize = 0;
        for (m.all(), 0..) |*c, k| {
            own = own or c.paint == .own;
            grid += @intFromBool(c.job == .pad);
            if (c.paint == .mixed) try std.testing.expect(m.mix.len > 0);
            if (c.way != .absolute) try std.testing.expect(c.at.kind == .control and Job.turns(c.job) and c.shape == .knob);
            try std.testing.expect(Job.turns(c.job) == (c.shape == .knob or c.shape == .fader));
            // None lies on another one, and none has the same job, except for up and down.
            for (m.all()[k + 1 ..]) |*o| {
                const apart = c.x + c.w <= o.x or o.x + o.w <= c.x or c.y + c.h <= o.y or o.y + o.h <= c.y;
                const twice = std.meta.eql(c.job, o.job) and c.job != .up and c.job != .down;
                if (apart and !twice) continue;
                std.debug.print("{s}: {any} at {d} {d} and {any} at {d} {d}\n", .{ e.name, c.job, c.x, c.y, o.job, o.x, o.y });
                wrong += 1;
            }
        }
        try std.testing.expect(own == (m.shade_count > 0));
        const n = m.grid();
        try std.testing.expectEqual(@as(usize, n[0]) * n[1], grid);
        // All of it fits into a file.
        const said = try m.write(alloc);
        defer alloc.free(said);
        try back.read(alloc, said);
        try std.testing.expectEqual(m.count, back.count);
        try std.testing.expectEqualStrings(m.greeting.text(), back.greeting.text());
    }
    try std.testing.expectEqual(0, wrong);
}
test "every device is known by its own port and by no other" {
    const alloc = std.testing.allocator;
    const m = try alloc.create(Model);
    defer alloc.destroy(m);
    const Case = struct { []const u8, ?[]const u8 };
    for ([_]Case{
        .{ "Launchpad X LPX MIDI Out", "Launchpad X" },
        .{ "Launchpad X LPX DAW Out", null },
        .{ "Launchpad Mini MK3 LPMiniMK3 MIDI Out", "Launchpad Mini MK3" },
        .{ "Launchpad Mini MK3 LPMiniMK3 DAW Out", null },
        .{ "Launchpad Pro MK3 LPProMK3 MIDI", "Launchpad Pro MK3" },
        .{ "Launchpad Pro Standalone Port", "Launchpad Pro" },
        .{ "Launchpad Pro Live Port", null },
        .{ "Launchpad MK2", "Launchpad MK2" },
        .{ "Launchpad S", "Launchpad" },
        .{ "Launchpad Mini", "Launchpad" },
        .{ "Launchkey Mini MK3 DAW Port", "Launchkey Mini MK3" },
        .{ "Launchkey Mini MK3 MIDI Port", null },
        .{ "Launchkey MK3 49 LKMK3 DAW Out", "Launchkey MK3" },
        .{ "Launchkey MK4 37 DAW Out", "Launchkey MK4" },
        .{ "Launch Control XL", "Launch Control XL" },
        .{ "Launch Control XL HUI", null },
        .{ "LCXL3 1 DAW Out", "Launch Control XL 3" },
        .{ "LCXL3 1 MIDI Out", null },
        .{ "Launch Control XL 3 DAW In", "Launch Control XL 3" },
        .{ "Launch Control XL 3 MIDI Out", null },
        .{ "Launch Control XL 3 DIN 1", null },
        .{ "Ableton Push User Port", "Push" },
        .{ "Ableton Push (User Port)", "Push" },
        .{ "Ableton Push User Port 2", "Push" },
        .{ "Ableton Push 1 (User Port)", "Push" },
        .{ "Ableton Push Live Port", null },
        .{ "Ableton Push 2 User Port", "Push 2" },
        .{ "Ableton Push 2 Live Port", null },
        .{ "Ableton Push 3 Live Port", "Push 3" },
        .{ "APC64 DAW (APC64)", "APC64" },
        .{ "Akai APC64 DAW", "APC64" },
        .{ "APC64", "APC64" },
        .{ "APC64 Notes (APC64)", null },
        .{ "APC64 Custom (APC64)", null },
        .{ "APC64 MIDI (APC64)", null },
        .{ "Symbiosis monome grid", "monome grid" },
        .{ "Symbiosis monome grid 128", "monome grid 128" },
        .{ "Symbiosis monome arc", "monome arc" },
        .{ "Akai APC40", "APC40" },
        .{ "APC40 mkII", "APC40 mkII" },
        .{ "APC MINI", "APC mini" },
        .{ "APC mini mk2 Control", "APC mini mk2" },
        .{ "APC mini mk2 Notes", null },
        .{ "APC Key 25", "APC Key 25" },
        .{ "FL STUDIO FIRE Jack 1", "Akai Fire" },
        .{ "MIDI Mix", "Akai MIDImix" },
        .{ "Akai MIDImix", "Akai MIDImix" },
        .{ "AKAI Professional MIDI Mix Out", "Akai MIDImix" },
        .{ "MIDI Mixer", null },
        .{ "Mixtrack MIDI", null },
        .{ "MyMIDImix", null },
        .{ "X-Touch INT", "Mackie Control" },
        .{ "X-Touch-Ext", "Mackie Extender" },
        .{ "X-TOUCH MINI", "X-Touch Mini" },
        .{ "X-TOUCH COMPACT", "X-Touch Compact" },
        .{ "Mackie Control Universal Pro", "Mackie Control" },
        .{ "nanoKONTROL2 SLIDER/KNOB", "nanoKONTROL2" },
        .{ "Midi Fighter Twister", "Midi Fighter Twister" },
        .{ "Midi Fighter 64", "Midi Fighter 64" },
        .{ "Minilab3 MIDI", "MiniLab 3" },
        .{ "Minilab3 MCU", null },
        .{ "PreSonus FP8 Port 1", "FaderPort 8" },
        .{ "KeyLab mkII 61 DAW", "Mackie Control" },
        .{ "Behringer KICK MIDI 1", "Behringer KICK" },
        .{ "Sidekick MIDI", null },
        .{ "Digital Piano", null },
        .{ "Other programs", null },
    }) |c| {
        const found = for (&all) |*e| {
            build(e, m);
            if (Model.fits(m.hears.text(), c[0])) break e.name;
        } else null;
        errdefer std.debug.print("{s}: {s}\n", .{ c[0], found orelse "nobody" });
        try std.testing.expect((found == null) == (c[1] == null));
        if (found) |f| try std.testing.expectEqualStrings(c[1].?, f);
    }
}

// Shared MIDI subset from the manufacturers' DDJ-400 and DDJ-FLX4 message
// lists. Use the MSB of double CCs. The jog sends offset binary, the library
// encoder sends two's complement. Lamps use the same note as the button.
const DjOp = @import("../decks.zig").Op;
fn jobDJ(side: u4, op: DjOp) Job {
    return .{ .dj = .{ side, @backingInt(op) } };
}
const DjDial = @import("../decks.zig").Dial;
fn dialDJ(side: u4, op: DjDial) Job {
    return .{ .dj_dial = .{ side, @backingInt(op) } };
}
fn ddj(k: *Kit) void {
    k.ports(k.m.name.text(), k.m.name.text());
    const button = Kit.Look{ .paint = .onoff };
    const dial = Kit.Look{ .shape = .knob };
    const fader = Kit.Look{ .shape = .fader, .h = 10 };
    for ([_]u4{ 0, 1 }) |side| {
        const x: i16 = if (side == 0) 0 else 37;
        const strip: i16 = if (side == 0) 19 else 30;
        k.one(.note, 6, 70 + @as(u7, side), jobDJ(side, .load), strip, 0, .{});
        k.line(.note, side, &.{ 11, 12, 88, 77 }, &.{ jobDJ(side, .play), jobDJ(side, .home), jobDJ(side, .sync), jobDJ(side, .loop) }, x, 0, button);
        k.line(.note, side, &.{ 81, 83 }, &.{ jobDJ(side, .back), jobDJ(side, .ahead) }, x, 5, .{});
        k.one(.note, side, 54, jobDJ(side, .touch), x, 10, .{ .w = 8, .h = 8 });
        for ([_]u7{ 33, 34, 35 }, 0..) |cc_num, j| k.one(.control, side, cc_num, dialDJ(side, ([_]DjDial{ .rim, .jog, .bend })[j]), x + 8, 5 + @as(i16, @intCast(j)) * 4, .{ .shape = .knob, .way = .offset });
        k.one(.control, side, 0, dialDJ(side, .speed), x + 13, 6, fader);
        k.one(.note, side, 84, jobDJ(side, .cue), strip, 21, button);
        for ([_]u7{ 7, 11, 15 }, [_]DjDial{ .high, .mid, .low }, 0..) |num, op, j| k.one(.control, side, num, dialDJ(side, op), strip, 5 + @as(i16, @intCast(j)) * 4, dial);
        k.one(.control, 6, 23 + @as(u7, side), dialDJ(side, .filter), strip, 17, dial);
        k.one(.control, side, 19, dialDJ(side, .level), strip, 25, fader);
        for (0..8) |i| k.one(.note, 7 + 2 * side, @intCast(i), jobDJ(side, .pad(i)), x + @as(i16, @intCast(i % 4)) * 4, 23 + @as(i16, @intCast(i / 4)) * 4, .{ .shape = .pad, .paint = .onoff });
    }
    k.one(.control, 6, 31, dialDJ(0, .cross), 19, 36, .{ .shape = .fader, .w = 15 });
    k.one(.control, 6, 64, dialDJ(0, .browse), 25, 0, .{ .shape = .knob, .way = .two });
}
