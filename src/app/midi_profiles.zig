//! Hints and starter banks for the MIDI learn panel. See Docs/MIDI_PROFILES.md
//! for the charts. A match is a suggestion, never a reason to send a message.
const std = @import("std");
const Remote = @import("remote.zig");
const Kind = Remote.Kind;

pub const Parameter = struct {
    kind: Kind,
    number: u14,
    name: []const u8,
    limit: u14,
};

const Bank = struct {
    name: []const u8,
    controls: [8]Parameter,
};

pub const Profile = struct {
    name: []const u8,
    hint: []const u8,
    /// Zero-based starting channel for creating a bank. The player may override it.
    channel: u4 = 0,
    /// Do not promote observed NRPNs to full-range hardware output controls.
    limited_nrpn: bool = false,
    // Lower-case alphanumerics. Match whole model names across separators.
    aliases: []const []const u8,
    // Keep the explicit output list separate from the observed input labels.
    // For example, a TR-8S can report a fill trigger but cannot receive it.
    starter: []const Parameter = &.{},
    starter_name: []const u8 = "Starter",
    other_banks: []const Bank = &.{},
    inputs: []const Parameter = &.{},

    pub fn bank(p: *const Profile) []const Parameter {
        return p.starter;
    }

    pub fn bankCount(p: *const Profile) usize {
        return if (p.starter.len == 0) 0 else 1 + p.other_banks.len;
    }

    pub fn bankName(p: *const Profile, index: usize) []const u8 {
        if (index >= p.bankCount()) return "";
        return if (index == 0) p.starter_name else p.other_banks[index - 1].name;
    }

    /// A stale page selection after a profile change must not send a different bank.
    pub fn bankAt(p: *const Profile, index: usize) []const Parameter {
        if (index >= p.bankCount()) return &.{};
        return if (index == 0) p.bank() else &p.other_banks[index - 1].controls;
    }

    fn lookup(p: *const Profile, kind: Kind, number: u14) ?Parameter {
        for ([_][]const Parameter{ p.starter, p.inputs }) |list| {
            for (list) |param| if (param.kind == kind and param.number == number) return param;
        }
        return null;
    }

    pub fn label(p: *const Profile, kind: Kind, number: u14) ?[]const u8 {
        return (p.lookup(kind, number) orelse return null).name;
    }

    /// Largest wire value, independent of how far the player turned a knob.
    pub fn top(p: *const Profile, kind: Kind, number: u14) ?u14 {
        return (p.lookup(kind, number) orelse return null).limit;
    }
};

fn cc(number: u7, name: []const u8) Parameter {
    return .{ .kind = .control, .number = number, .name = name, .limit = 127 };
}

fn key(number: u7, name: []const u8) Parameter {
    return .{ .kind = .note, .number = number, .name = name, .limit = 127 };
}

fn nr(number: u14, name: []const u8, limit: u14) Parameter {
    return .{ .kind = .nrpn, .number = number, .name = name, .limit = limit };
}

const deepmind = Profile{
    .name = "DeepMind 6 / 12",
    .hint = "Use CC mode on this port for the bank. NRPN ranges vary.",
    .limited_nrpn = true,
    .aliases = &.{ "deepmind6", "deepmind12d", "deepmind12", "deepmind" },
    .starter = &.{
        cc(29, "Cutoff"),     cc(30, "Resonance"),   cc(31, "Filter env"), cc(33, "Filter LFO"),
        cc(37, "Amp attack"), cc(41, "Amp release"), cc(16, "LFO 1 rate"), cc(28, "Unison detune"),
    },
    .inputs = &.{
        cc(1, "Mod wheel"),             cc(2, "Breath"),                 cc(4, "Foot"),                   cc(5, "Glide time"),
        cc(7, "Volume"),                cc(8, "Balance"),                cc(10, "Pan"),                   cc(11, "Expression"),
        cc(12, "Arp rate"),             cc(13, "Arp gate"),              cc(17, "LFO 1 delay"),           cc(18, "LFO 2 rate"),
        cc(19, "LFO 2 delay"),          cc(20, "Osc 1 pitch mod"),       cc(21, "Osc 1 PWM"),             cc(23, "Osc 2 pitch mod"),
        cc(24, "Osc 2 tone mod"),       cc(25, "Osc 2 pitch"),           cc(26, "Osc 2 level"),           cc(27, "Noise"),
        cc(34, "Filter tracking"),      cc(35, "High pass"),             cc(36, "Amp level"),             cc(39, "Amp decay"),
        cc(40, "Amp sustain"),          cc(42, "Filter attack"),         cc(43, "Filter decay"),          cc(45, "Filter release"),
        cc(46, "Mod attack"),           cc(47, "Mod decay"),             cc(48, "Mod sustain"),           cc(49, "Mod release"),
        cc(50, "Amp A curve"),          cc(51, "Amp D curve"),           cc(52, "Amp S curve"),           cc(53, "Amp R curve"),
        cc(54, "Filter A curve"),       cc(55, "Filter D curve"),        cc(57, "Filter R curve"),        cc(58, "Mod A curve"),
        cc(59, "Mod D curve"),          cc(60, "Mod S curve"),           cc(61, "Mod R curve"),           cc(62, "FX 1 param 1"),
        cc(63, "FX 1 param 2"),         cc(64, "Sustain"),               cc(65, "FX 1 param 3"),          cc(66, "FX 1 param 4"),
        cc(67, "FX 1 param 5"),         cc(68, "FX 1 param 6"),          cc(69, "FX 1 param 7"),          cc(70, "FX 1 param 8"),
        cc(71, "FX 1 param 9"),         cc(72, "FX 1 param 10"),         cc(73, "FX 1 param 11"),         cc(74, "FX 1 param 12"),
        cc(75, "FX 2 param 1"),         cc(76, "FX 2 param 2"),          cc(77, "FX 2 param 3"),          cc(78, "FX 2 param 4"),
        cc(79, "FX 2 param 5"),         cc(80, "FX 2 param 6"),          cc(81, "FX 2 param 7"),          cc(82, "FX 2 param 8"),
        cc(83, "FX 2 param 9"),         cc(84, "FX 2 param 10"),         cc(85, "FX 2 param 11"),         cc(86, "FX 2 param 12"),
        cc(87, "FX 3 param 1"),         cc(88, "FX 3 param 2"),          cc(89, "FX 3 param 3"),          cc(90, "FX 3 param 4"),
        cc(91, "FX 3 param 5"),         cc(92, "FX 3 param 6"),          cc(93, "FX 3 param 7"),          cc(94, "FX 3 param 8"),
        cc(95, "FX 3 param 9"),         cc(102, "FX 3 param 10"),        cc(103, "FX 3 param 11"),        cc(104, "FX 3 param 12"),
        cc(105, "FX 1 type"),           cc(106, "FX 2 type"),            cc(107, "FX 3 type"),            cc(108, "FX 4 type"),
        cc(109, "FX 1 gain"),           cc(110, "FX 2 gain"),            cc(111, "FX 3 gain"),            cc(112, "FX 4 gain"),
        cc(113, "Analog thru"),         cc(114, "FX mode"),              cc(115, "3D X"),                 cc(116, "3D Y"),
        cc(117, "3D Z"),                nr(0, "LFO 1 rate", 255),        nr(1, "LFO 1 delay", 255),       nr(2, "LFO 1 shape", 6),
        nr(3, "LFO 1 key sync", 1),     nr(4, "LFO 1 arp sync", 1),      nr(6, "LFO 1 slew", 255),        nr(7, "LFO 2 rate", 255),
        nr(8, "LFO 2 delay", 255),      nr(9, "LFO 2 shape", 6),         nr(10, "LFO 2 key sync", 1),     nr(11, "LFO 2 arp sync", 1),
        nr(13, "LFO 2 slew", 255),      nr(14, "Osc 1 range", 2),        nr(15, "Osc 2 range", 2),        nr(16, "PWM source", 5),
        nr(17, "Tone source", 5),       nr(18, "Osc 1 pulse", 1),        nr(19, "Osc 1 saw", 1),          nr(20, "Osc sync", 1),
        nr(21, "Osc 1 pitch mod", 255), nr(22, "Osc 1 pitch src", 6),    nr(23, "Pressure pitch 1", 255), nr(24, "Wheel pitch 1", 255),
        nr(25, "Osc 1 PWM", 255),       nr(26, "Osc 2 level", 255),      nr(27, "Osc 2 pitch", 255),      nr(28, "Osc 2 tone mod", 255),
        nr(29, "Osc 2 pitch mod", 255), nr(30, "Pressure pitch 2", 255), nr(31, "Wheel pitch 2", 255),    nr(32, "Osc 2 pitch src", 6),
        nr(33, "Noise", 255),           nr(34, "Glide time", 255),       nr(35, "Glide mode", 13),        nr(36, "Bend up", 24),
        nr(37, "Bend down", 24),        nr(38, "Pitch mod mode", 1),     nr(39, "Cutoff", 255),           nr(40, "High pass", 255),
        nr(41, "Resonance", 255),       nr(42, "Filter env", 255),       nr(43, "Filter velocity", 255),  nr(44, "Filter bend", 255),
        nr(45, "Filter LFO", 255),      nr(46, "Filter LFO src", 1),     nr(47, "Pressure to LFO", 255),  nr(48, "Wheel to LFO", 255),
        nr(49, "Filter tracking", 255), nr(50, "Filter polarity", 1),    nr(51, "Filter poles", 1),       nr(52, "Bass boost", 1),
        nr(53, "Amp attack", 255),      nr(54, "Amp decay", 255),        nr(55, "Amp sustain", 255),      nr(56, "Amp release", 255),
        nr(57, "Amp trigger", 4),       nr(58, "Amp A curve", 255),      nr(59, "Amp D curve", 255),      nr(60, "Amp S curve", 255),
        nr(62, "Filter attack", 255),   nr(63, "Filter decay", 255),     nr(64, "Filter sustain", 255),   nr(65, "Filter release", 255),
        nr(66, "Filter trigger", 4),    nr(67, "Filter A curve", 255),   nr(68, "Filter D curve", 255),   nr(69, "Filter S curve", 255),
        nr(71, "Mod attack", 255),      nr(72, "Mod decay", 255),        nr(73, "Mod sustain", 255),      nr(74, "Mod release", 255),
        nr(75, "Mod trigger", 4),       nr(76, "Mod A curve", 255),      nr(77, "Mod D curve", 255),      nr(78, "Mod S curve", 255),
        nr(80, "Amp level", 255),       nr(81, "Amp env", 255),          nr(82, "Amp velocity", 255),     nr(83, "Pan spread", 255),
        nr(84, "Voice priority", 2),    nr(86, "Env trigger", 3),        nr(87, "Unison detune", 255),    nr(88, "Voice drift", 255),
        nr(89, "Parameter drift", 255), nr(90, "Drift rate", 255),       nr(91, "Glide balance", 255),    nr(92, "Key down reset", 1),
        nr(95, "Mod 1 depth", 255),     nr(98, "Mod 2 depth", 255),      nr(101, "Mod 3 depth", 255),     nr(104, "Mod 4 depth", 255),
        nr(107, "Mod 5 depth", 255),    nr(110, "Mod 6 depth", 255),     nr(113, "Mod 7 depth", 255),     nr(116, "Mod 8 depth", 255),
    },
};

const pro800 = Profile{
    .name = "PRO-800",
    .hint = "The bank uses coarse CCs. Fine controls use separate numbers.",
    .aliases = &.{"pro800"},
    .starter = &.{
        cc(15, "Cutoff"),     cc(16, "Resonance"),   cc(17, "Filter env"), cc(20, "Filter decay"),
        cc(25, "Amp attack"), cc(22, "Amp release"), cc(28, "LFO rate"),   cc(29, "LFO amount"),
    },
    .inputs = &.{
        cc(1, "Mod wheel"),         cc(2, "Breath"),          cc(3, "Master tune"),       cc(7, "Volume"),
        cc(8, "Osc A pitch"),       cc(9, "Osc A level"),     cc(10, "Osc A width"),      cc(11, "Osc B pitch"),
        cc(12, "Osc B level"),      cc(13, "Osc B width"),    cc(14, "Osc B fine"),       cc(18, "Filter release"),
        cc(19, "Filter sustain"),   cc(21, "Filter attack"),  cc(23, "Amp sustain"),      cc(24, "Amp decay"),
        cc(26, "Poly mod env"),     cc(27, "Poly mod B"),     cc(30, "Glide"),            cc(31, "Amp velocity"),
        cc(32, "Filter velocity"),  cc(33, "Mod delay"),      cc(34, "Vibrato rate"),     cc(35, "Vibrato amount"),
        cc(36, "Unison detune"),    cc(37, "Noise"),          cc(39, "Amp pressure"),     cc(40, "Filter pressure"),
        cc(41, "LFO pressure"),     cc(42, "Bend range"),     cc(57, "LFO shape"),        cc(60, "Filter tracking"),
        cc(87, "Cutoff fine"),      cc(88, "Resonance fine"), cc(89, "Filter env fine"),  cc(100, "Amp decay fine"),
        cc(101, "Amp attack fine"), cc(104, "LFO rate fine"), cc(105, "LFO amount fine"), cc(106, "Glide fine"),
    },
};

const opsix = Profile{
    .name = "Korg opsix",
    .hint = "Enable Tx CC and Rx CC. Try all six operator sliders.",
    .aliases = &.{"opsix"},
    .starter = &.{
        cc(102, "Op 1 level"), cc(103, "Op 2 level"), cc(104, "Op 3 level"), cc(105, "Op 4 level"),
        cc(106, "Op 5 level"), cc(107, "Op 6 level"), cc(74, "Cutoff"),      cc(71, "Resonance"),
    },
    .inputs = &.{
        cc(7, "Volume"),           cc(10, "Pan"),         cc(11, "Expression"),
        cc(1, "Mod wheel"),        cc(5, "Glide time"),   cc(64, "Damper"),
        cc(65, "Glide mode"),      cc(70, "Algorithm"),   cc(73, "Attack"),
        cc(79, "Decay / release"), cc(81, "FX 1"),        cc(82, "FX 2"),
        cc(83, "FX 3"),            cc(108, "Op 1 ratio"), cc(109, "Op 2 ratio"),
        cc(110, "Op 3 ratio"),     cc(111, "Op 4 ratio"), cc(112, "Op 5 ratio"),
        cc(113, "Op 6 ratio"),
    },
};

// Korg MIDI Implementation 1.01, sections 1-1 and 2-1, and chart 1.22
// https://www.korg.com/us/support/download/manual/0/811/4440/
// Preserve the original eight MIDI Studio assignments. No bank sends an
// oscillator selector, an FX switch or one byte of a multi-message value.
const minilogue_controls = [_]Parameter{
    cc(43, "Cutoff"),       cc(44, "Resonance"),    cc(22, "EG amount"),      cc(21, "EG decay"),
    cc(16, "Amp attack"),   cc(19, "Amp release"),  cc(24, "LFO rate"),       cc(26, "LFO amount"),

    cc(54, "Multi shape"),  cc(104, "Multi shift"), cc(33, "Multi level"),    cc(39, "Osc 1 level"),
    cc(40, "Osc 2 level"),  cc(41, "Cross mod"),    cc(27, "Voice depth"),    cc(5, "Glide time"),

    cc(50, "Osc 1 wave"),   cc(48, "Osc 1 octave"), cc(34, "Osc 1 pitch"),    cc(36, "Osc 1 shape"),
    cc(51, "Osc 2 wave"),   cc(49, "Osc 2 octave"), cc(35, "Osc 2 pitch"),    cc(37, "Osc 2 shape"),

    cc(17, "Amp decay"),    cc(18, "Amp sustain"),  cc(20, "EG attack"),      cc(23, "EG target"),
    cc(83, "Key tracking"), cc(84, "Drive"),        cc(56, "LFO target"),     cc(57, "LFO wave"),

    cc(28, "Mod FX time"),  cc(29, "Mod FX depth"), cc(105, "Delay time"),    cc(106, "Delay depth"),
    cc(107, "Delay mix"),   cc(108, "Reverb time"), cc(109, "Reverb depth"),  cc(110, "Reverb mix"),

    // Panel labels only. The detailed implementation and the shorter
    // owner's chart disagree about the delay and reverb on/off CCs.
    cc(1, "Stick +Y"),      cc(2, "Stick -Y"),      cc(7, "Volume"),          cc(11, "Expression"),
    cc(53, "Multi type"),   cc(58, "LFO mode"),     cc(63, "Fine data"),      cc(64, "Damper"),
    cc(80, "Sync"),         cc(81, "Ring"),         cc(88, "Mod FX type"),    cc(89, "Delay type"),
    cc(90, "Reverb type"),  cc(92, "Mod FX on"),    cc(96, "Mod FX subtype"), cc(103, "Multi subtype"),
};

const minilogue = Profile{
    .name = "Korg minilogue xd",
    .hint = "KBD/KNOB in, SOUND out. Enable MIDI Tx CC and MIDI Rx CC.",
    .aliases = &.{"miniloguexd"},
    // USER 1–6 use CC 63 then CC 6 with ranges set by each oscillator.
    .limited_nrpn = true,
    .starter = minilogue_controls[0..8],
    .starter_name = "Tone",
    .other_banks = &.{
        .{ .name = "Multi", .controls = minilogue_controls[8..16].* },
        .{ .name = "VCO", .controls = minilogue_controls[16..24].* },
        .{ .name = "Modulation", .controls = minilogue_controls[24..32].* },
        .{ .name = "FX", .controls = minilogue_controls[32..40].* },
    },
    .inputs = minilogue_controls[8..],
};

// Roland v2.00 Tone chart https://static.roland.com/manuals/sh-4d_v200/en-US/8752653986330635.html
// The first eight keep the original MIDI Studio order. Exclude the receive-only
// pedal and portamento commands. CC 1 is transmitted by D-MOTION, received via Matrix.
const sh4d_controls = [_]Parameter{
    cc(74, "Cutoff"),      cc(71, "Resonance"),   cc(81, "Filter env"),     cc(90, "Drive"),
    cc(73, "Amp attack"),  cc(72, "Amp release"), cc(16, "LFO rate"),       cc(19, "Filter LFO"),
    cc(1, "Mod wheel"),    cc(7, "Part level"),   cc(10, "Part pan"),       cc(18, "Pitch LFO"),
    cc(20, "LFO fade"),    cc(21, "Pitch"),       cc(28, "Filter sustain"), cc(29, "Filter release"),
    cc(31, "Amp sustain"), cc(75, "Amp decay"),   cc(77, "Timbre"),         cc(78, "Filter tracking"),
    cc(79, "High pass"),   cc(80, "Amp LFO"),     cc(82, "Filter attack"),  cc(83, "Filter decay"),
    cc(85, "Slider 1"),    cc(86, "Slider 2"),    cc(87, "Slider 3"),       cc(88, "Slider 4"),
};

fn sh4dBank(name: []const u8, comptime numbers: [8]u7) Bank {
    var result: Bank = .{ .name = name, .controls = undefined };
    for (&result.controls, numbers) |*control, n| {
        control.* = for (sh4d_controls) |param| {
            if (param.number == n) break param;
        } else @compileError("Unknown SH-4d control");
    }
    return result;
}

const sh4d = Profile{
    .name = "Roland SH-4d Tone",
    .hint = "Match Part 1-4 Ch. Enable Tx CC to learn. Check Matrix routing.",
    .aliases = &.{"sh4d"},
    .starter = sh4d_controls[0..8],
    .starter_name = "Tone",
    .other_banks = &.{
        sh4dBank("Filter", .{ 74, 71, 79, 78, 82, 83, 28, 29 }),
        sh4dBank("Amp", .{ 73, 75, 31, 72, 7, 10, 80, 16 }),
        sh4dBank("LFO", .{ 16, 20, 18, 19, 80, 1, 74, 21 }),
        sh4dBank("Oscillator", .{ 85, 86, 87, 88, 21, 77, 74, 71 }),
    },
    .inputs = sh4d_controls[8..],
};

const tr8s = Profile{
    .name = "Roland TR-8S",
    .hint = "Channel 10 by default. Pad names assume factory note numbers.",
    .channel = 9,
    .aliases = &.{"tr8s"},
    .starter = &.{
        cc(20, "Kick tune"),        cc(23, "Kick decay"),     cc(25, "Snare tune"), cc(28, "Snare decay"),
        cc(62, "Closed hat decay"), cc(81, "Open hat decay"), cc(71, "Accent"),     cc(91, "Reverb"),
    },
    .inputs = &.{
        cc(9, "Shuffle"),         cc(12, "Input level"),     cc(14, "Auto fill"),        cc(15, "Master FX on"),
        cc(16, "Delay level"),    cc(17, "Delay time"),      cc(18, "Delay feedback"),   cc(19, "Master FX"),
        cc(24, "Kick level"),     cc(29, "Snare level"),     cc(46, "Low tom tune"),     cc(47, "Low tom decay"),
        cc(48, "Low tom level"),  cc(49, "Mid tom tune"),    cc(50, "Mid tom decay"),    cc(51, "Mid tom level"),
        cc(52, "High tom tune"),  cc(53, "High tom decay"),  cc(54, "High tom level"),   cc(55, "Rim tune"),
        cc(56, "Rim decay"),      cc(57, "Rim level"),       cc(58, "Clap tune"),        cc(59, "Clap decay"),
        cc(60, "Clap level"),     cc(61, "Closed hat tune"), cc(63, "Closed hat level"), cc(70, "Fill trigger"),
        cc(80, "Open hat tune"),  cc(82, "Open hat level"),  cc(83, "Crash tune"),       cc(84, "Crash decay"),
        cc(85, "Crash level"),    cc(86, "Ride tune"),       cc(87, "Ride decay"),       cc(88, "Ride level"),
        cc(96, "Kick ctrl"),      cc(97, "Snare ctrl"),      cc(102, "Low tom ctrl"),    cc(103, "Mid tom ctrl"),
        cc(104, "High tom ctrl"), cc(105, "Rim ctrl"),       cc(106, "Clap ctrl"),       cc(107, "Closed hat ctrl"),
        cc(108, "Open hat ctrl"), cc(109, "Crash ctrl"),     cc(110, "Ride ctrl"),       key(36, "Kick"),
        key(35, "Kick alt"),      key(38, "Snare"),          key(40, "Snare alt"),       key(43, "Low tom"),
        key(41, "Low tom alt"),   key(47, "Mid tom"),        key(45, "Mid tom alt"),     key(50, "High tom"),
        key(48, "High tom alt"),  key(37, "Rim"),            key(56, "Rim alt"),         key(39, "Clap"),
        key(54, "Clap alt"),      key(42, "Closed hat"),     key(44, "Closed hat alt"),  key(46, "Open hat"),
        key(55, "Open hat alt"),  key(49, "Crash"),          key(61, "Crash alt"),       key(51, "Ride"),
        key(63, "Ride alt"),
    },
};

const drumbrute = Profile{
    .name = "Arturia DrumBrute",
    .hint = "Original model. Tap pads to learn. Names use the factory map.",
    .aliases = &.{"drumbrute"},
    .inputs = &.{
        key(36, "Kick 1"),     key(37, "Kick 2"),         key(38, "Snare"),      key(39, "Clap"),
        key(40, "Rim"),        key(41, "Claves"),         key(42, "Closed hat"), key(43, "Open hat"),
        key(44, "High conga"), key(45, "High tom"),       key(46, "Low conga"),  key(47, "Low tom"),
        key(48, "Cymbal"),     key(49, "Reverse cymbal"), key(50, "Maracas"),    key(51, "Tambourine"),
        key(52, "Zap"),
    },
};

const manual_hint = "Route notes on its channel. Learn only messages the unit sends.";

const guests = @import("../fm1/felucca/engines.zig");
fn guest(comptime model: guests.Engine) Profile {
    var bank_params: [8]Parameter = undefined;
    for (&bank_params, model.labels, 0..) |*slot, label, i| slot.* = cc(20 + i, label);
    const params = bank_params;
    return .{
        .name = model.name ++ " FM-1",
        .aliases = &.{"felucca" ++ model.id ++ "fm1"},
        .hint = "Symbiosis firmware only. Eight controls on MIDI channel 1.",
        .starter = &params,
    };
}
pub const profiles = [_]Profile{
    deepmind, pro800, opsix,     minilogue,
    .{
        .name = "Symbiosis FM-1",
        .hint = "Pulsar 8 firmware only. Two pages of four knobs on channel 1.",
        .aliases = &.{"symbiosisfm1"},
        .starter = &.{
            cc(20, "Cutoff"), cc(21, "Reso"), cc(22, "Env Mod"), cc(23, "Decay"),
            cc(24, "Accent"), cc(25, "Wave"), cc(26, "Drive"),   cc(27, "Slide"),
        },
    },
    // A bare SH-4d port does not tell us which part is selected.
    // Rhythm has no CC row https://static.roland.com/manuals/sh-4d_v200/en-US/8753165986331403.html
    .{
        .name = "Roland SH-4d Rhythm",
        .hint = "Match Part R Ch in System Settings. Rhythm uses notes, no CC bank.",
        .channel = 4,
        .aliases = &.{"sh4drhythm"},
    },
    sh4d,     tr8s,   drumbrute,
    .{
        .name = "Launch Control XL 3",
        .hint = "Use a Custom Mode for learning or the DAW port for the surface.",
        .aliases = &.{ "launchcontrolxl3", "lcxl3" },
    },
    .{
        .name = "Launch Control XL",
        .hint = "Factory 1 = A Mix. User 1 = B Device. Learn on either layer.",
        .aliases = &.{ "launchcontrolxl", "lcxl" },
    },
    .{
        .name = "Akai MIDImix",
        .hint = "Move faders and knobs in order, then tap buttons to learn.",
        .aliases = &.{"midimix"},
    },
    .{
        .name = "Push",
        .hint = "For the original Push, select the User port and enter User mode.",
        .aliases = &.{"push"},
    },
    .{
        .name = "Akai APC40",
        .hint = "Use the APC40 surface for Grid or learn individual controls.",
        .aliases = &.{"apc40"},
    },
    .{
        .name = "Behringer Model D",
        .hint = manual_hint,
        .aliases = &.{"modeld"},
    },
    .{
        .name = "Behringer CAT",
        .hint = manual_hint,
        .aliases = &.{"behringercat"},
    },
    .{
        .name = "Behringer KOBOL Expander",
        .hint = manual_hint,
        .aliases = &.{"kobol"},
    },
    .{
        .name = "Behringer PRO-1",
        .hint = manual_hint,
        .aliases = &.{"pro1"},
    },
    .{
        .name = "Behringer MS-1",
        .hint = manual_hint,
        .aliases = &.{"ms1"},
    },
    .{
        .name = "Behringer K-2",
        .hint = manual_hint,
        .aliases = &.{"k2"},
    },
    .{
        .name = "Korg MS-20 mini",
        .hint = "Use MIDI notes for the mini. Keep patch controls on the panel.",
        .aliases = &.{"ms20mini"},
    },
    .{
        .name = "Korg MS-20",
        .hint = "For a vintage MS-20, select the port of your MIDI to CV unit.",
        .aliases = &.{"ms20"},
    },
} ++ blk: {
    var banks: [guests.all.len]Profile = undefined;
    for (guests.all, 0..) |model, i| banks[i] = guest(model);
    break :blk banks;
};

test "FM-1 profiles follow the source exporter USB identity and leave stock firmware alone" {
    try expect(match("M-VAVE FM-1") == null);
    for (@import("../rack/pocket.zig").models, 0..) |model, i| {
        var buf: [64]u8 = undefined;
        const name = if (i == 0) "Symbiosis FM-1" else try std.fmt.bufPrint(&buf, "{s} FM-1", .{model.name});
        const p = match(name).?;
        for (p.bank(), model.labels, 0..) |param, label, k| {
            try strings(label, param.name);
            try equal(20 + k, param.number);
        }
    }
}

/// Ignore spacing, punctuation and case, while respecting model boundaries.
/// "PRO 1" matches "PRO-1 MIDI", but not "PRO-10" or "SomePro1".
fn contains(port: []const u8, alias: []const u8) bool {
    var n: usize = 0;
    while (n < port.len) {
        if (!std.ascii.isAlphanumeric(port[n])) {
            n += 1;
            continue;
        }
        var i = n;
        for (alias) |ch| {
            while (i < port.len and !std.ascii.isAlphanumeric(port[i])) i += 1;
            if (i >= port.len or std.ascii.toLower(port[i]) != ch) break;
            i += 1;
        } else if (i == port.len or !std.ascii.isAlphanumeric(port[i])) return true;
        while (n < port.len and std.ascii.isAlphanumeric(port[n])) n += 1;
    }
    return false;
}

pub fn match(port_name: []const u8) ?*const Profile {
    // The separate SH-4d CTRL endpoint must never inherit the main Tone bank.
    if (contains(port_name, "sh4dctrl")) return null;
    // The xd exposes a second pair for other instruments on its DIN jacks.
    if (contains(port_name, "miniloguexd") and
        (contains(port_name, "midiin") or contains(port_name, "midiout") or contains(port_name, "din"))) return null;
    // Different maps. A model sharing part of a name is not evidence of a
    // matching CC/note table. Leave these to the surface library or learning.
    for ([_][]const u8{ "drumbruteimpact", "push2", "push3", "apc40mkii", "apc40mk2", "deepmind12x", "deepmind6x", "deepmind12xd" }) |other| {
        if (contains(port_name, other)) return null;
    }
    const port = std.mem.trim(u8, port_name, " \t");
    const name = if (std.ascii.eqlIgnoreCase(port, "CAT") or std.ascii.startsWithIgnoreCase(port, "CAT MIDI")) "Behringer CAT" else port;
    for (&profiles) |*p| {
        for (p.aliases) |alias| if (contains(name, alias)) return p;
    }
    return null;
}

/// Match both fields of a standard Device Inquiry response. The 6 and 12
/// manuals specify the same family and member, so the result is shared.
pub fn identity(manufacturer: [3]u8, family: u14, model: u14) ?*const Profile {
    if (std.mem.eql(u8, &manufacturer, &.{ 0, 0x20, 0x32 }) and family == 0x20 and model == 1) return &profiles[0];
    // Korg's family is sent as two seven-bit bytes, least significant first.
    if (std.mem.eql(u8, &manufacturer, &.{ 0x42, 0, 0 }) and family == (0x01 << 7 | 0x51) and model == 0) return match(minilogue.name);
    return null;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

test "MIDI profiles match whole model names and avoid other variants" {
    try strings("Korg minilogue xd", match("KORG minilogue_xd SOUND").?.name);
    try strings("PRO-800", match("USB PRO 800 MIDI").?.name);
    try strings("Roland TR-8S", match("TR8S").?.name);
    try strings("Behringer CAT", match("CAT").?.name);
    try strings("Launch Control XL 3", match("LCXL3 1 DAW Out").?.name);
    try strings("Push", match("Ableton Push User Port").?.name);
    try strings("Akai MIDImix", match("MIDI MIX").?.name);
    for ([_][]const u8{ "", "Interface 1", "Korg minilogue", "Akai APC40 mkII", "Push 2 MIDI", "DrumBrute Impact", "TR-8", "PRO-10", "MS-10", "Blue Cat Audio", "launchpad", "MO 1" }) |unknown| try expect(match(unknown) == null);
    for (&profiles) |*p| try expect(match(p.name) == p);
}

test "MIDI profiles each have an unambiguous set of labels and safe CC starter banks" {
    var banks: usize = 0;
    for (&profiles) |*p| {
        try expect(p.name.len <= 24 and p.hint.len <= 68);
        var known = std.AutoHashMap(struct { Kind, u14 }, void).init(std.testing.allocator);
        defer known.deinit();
        for ([_][]const Parameter{ p.bank(), p.inputs }) |list| {
            for (list) |v| {
                try expect(v.name.len > 0 and v.name.len <= 16);
                try expect(!(try known.getOrPut(.{ v.kind, v.number })).found_existing);
                try strings(v.name, p.label(v.kind, v.number).?);
            }
        }
        try std.testing.expectEqualSlices(Parameter, p.bank(), p.bankAt(0));
        try equal(0, p.bankAt(p.bankCount()).len);
        try strings("", p.bankName(p.bankCount()));
        if (p.bank().len > 0) banks += 1;
        for (0..p.bankCount()) |i| {
            try expect(p.bankName(i).len > 0 and p.bankName(i).len <= 16);
            try equal(8, p.bankAt(i).len);
            var used = std.StaticBitSet(120).empty;
            for (p.bankAt(i)) |v| {
                try equal(Kind.control, v.kind);
                try expect(v.number < 120);
                try expect(!used.isSet(v.number));
                used.set(v.number);
                try strings(v.name, p.label(v.kind, v.number).?);
                try equal(127, v.limit);
                switch (v.number) {
                    0, 6, 32, 38, 64, 96...101 => return error.UnsafeStarter,
                    else => {},
                }
            }
        }
    }
    try equal(7 + guests.all.len, banks);
}

test "MIDI profiles identify minilogue xd synth ports and exclude DIN and other models" {
    const xd = match("minilogue xd KBD/KNOB").?;
    for ([_][]const u8{ "minilogue xd SOUND", "KORG MINILOGUE_XD", "minilogue xd module KBD/KNOB", "minilogue xd minilogue xd SOUND" }) |port| try expect(match(port) == xd);
    for ([_][]const u8{ "minilogue", "KORG minilogue SOUND", "minilogue xd MIDI IN", "minilogue xd MIDI OUT", "minilogue xd module MIDI OUT", "KORG minilogue-xd DIN", "minilogue xd2" }) |port| try expect(match(port) == null);

    const reply = @import("midi_observe.zig").identify(&.{ 0xf0, 0x7e, 0x00, 6, 2, 0x42, 0x51, 0x01, 0, 0, 0, 0, 2, 0, 0xf7 }).?;
    try expect(identity(reply.manufacturer, reply.family, reply.model) == xd);
    try expect(identity(.{ 0x41, 0, 0 }, reply.family, reply.model) == null);
    try expect(identity(reply.manufacturer, 0x51, reply.model) == null);
    try expect(identity(reply.manufacturer, reply.family, 1) == null);
}

test "MIDI profiles expose five distinct minilogue xd CC banks and leave USER selection alone" {
    const xd = match("minilogue xd SOUND").?;
    try expect(xd.limited_nrpn);
    try equal(0, xd.channel);
    const names = [_][]const u8{ "Tone", "Multi", "VCO", "Modulation", "FX" };
    const expected = [_][8]u7{
        .{ 43, 44, 22, 21, 16, 19, 24, 26 },
        .{ 54, 104, 33, 39, 40, 41, 27, 5 },
        .{ 50, 48, 34, 36, 51, 49, 35, 37 },
        .{ 17, 18, 20, 23, 83, 84, 56, 57 },
        .{ 28, 29, 105, 106, 107, 108, 109, 110 },
    };
    try equal(names.len, xd.bankCount());
    var covered = std.StaticBitSet(128).empty;
    for (names, expected, 0..) |name, numbers, i| {
        try strings(name, xd.bankName(i));
        for (numbers, xd.bankAt(i)) |n, control| {
            try equal(n, control.number);
            covered.set(n);
        }
    }
    try equal(40, covered.count());
    for ([_]u7{ 6, 38, 53, 63, 93, 94, 95, 98, 99, 103 }) |n| try expect(!covered.isSet(n));
    try strings("Multi shift", xd.label(.control, 104).?);
    try strings("Multi subtype", xd.label(.control, 103).?);
}

test "MIDI profiles expose SH-4d Tone pages without sending CCs to Rhythm" {
    const tone = match("SH-4d").?;
    const rhythm = match("Roland SH-4d Rhythm").?;
    try expect(match("SH-4d SH-4d") == tone);
    for ([_][]const u8{ "SH-4d CTRL", "SH-4d SH-4d CTRL", "Roland SH4D (CTRL)" }) |port| try expect(match(port) == null);
    try equal(4, rhythm.channel);
    try equal(0, rhythm.bankCount());
    try expect(rhythm.label(.control, 74) == null);
    try equal(5, tone.bankCount());
    const names = [_][]const u8{ "Tone", "Filter", "Amp", "LFO", "Oscillator" };
    const expected = [_][8]u7{
        .{ 74, 71, 81, 90, 73, 72, 16, 19 },
        .{ 74, 71, 79, 78, 82, 83, 28, 29 },
        .{ 73, 75, 31, 72, 7, 10, 80, 16 },
        .{ 16, 20, 18, 19, 80, 1, 74, 21 },
        .{ 85, 86, 87, 88, 21, 77, 74, 71 },
    };
    var covered = std.StaticBitSet(128).empty;
    for (names, expected, 0..) |name, numbers, i| {
        try strings(name, tone.bankName(i));
        for (numbers, tone.bankAt(i)) |n, control| {
            try equal(n, control.number);
            covered.set(n);
        }
    }
    try equal(28, covered.count());
    for (sh4d_controls) |param| try expect(covered.isSet(param.number));
    for ([_]u7{ 64, 65, 66, 84, 91, 93 }) |n| try expect(!covered.isSet(n));
}

test "MIDI profiles separate part roles, distinguish notes from controls and honor identity fields" {
    const dm = match("DeepMind 12").?;
    try expect(identity(.{ 0, 0x20, 0x32 }, 0x20, 1) == dm);
    try expect(identity(.{ 0, 0x20, 0x32 }, 0x20, 2) == null);
    try expect(identity(.{ 0, 0x20, 0x32 }, 0x21, 1) == null);
    try expect(identity(.{ 0x42, 0, 0 }, 0x20, 1) == null);
    try strings("Cutoff", dm.label(.nrpn, 39).?);
    try equal(255, dm.top(.nrpn, 39).?);
    try expect(dm.limited_nrpn);
    try equal(127, dm.top(.control, 39).?);
    try equal(6, dm.top(.nrpn, 2).?);
    try equal(1, dm.top(.nrpn, 52).?);
    try equal(13, dm.top(.nrpn, 35).?);
    try expect(dm.top(.nrpn, 16382) == null);
    try strings("Amp decay", dm.label(.control, 39).?);
    try strings("FX 1 param 12", dm.label(.control, 74).?);
    try strings("FX 3 param 10", dm.label(.control, 102).?);
    try expect(dm.label(.fine, 7) == null);
    try strings("Cutoff", match("minilogue xd").?.label(.control, 43).?);
    try strings("Op 6 level", match("opsix").?.label(.control, 107).?);
    try strings("Cutoff", match("SH-4d").?.label(.control, 74).?);
    try equal(0, match("SH-4d Rhythm").?.bank().len);
    const tr = match("TR-8S").?;
    try equal(9, tr.channel);
    try equal(0, dm.channel);
    try strings("Open hat", tr.label(.note, 46).?);
    try strings("Low tom tune", tr.label(.control, 46).?);
    const db = match("DrumBrute").?;
    try strings("Kick 2", db.label(.note, 37).?);
    try strings("Zap", db.label(.note, 52).?);
    try expect(db.label(.control, 37) == null);
}
