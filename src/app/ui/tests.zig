//! Tests of the window, with the mouse and the keys.
const std = @import("std");
const chrono = @import("clip");
const drums = @import("drums");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Screen = @import("../screen.zig");
const Sound = @import("../sound.zig");
const Input = @import("../input.zig");
const Recorder = @import("../recorder.zig");
const voice = @import("../voice.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Patch = @import("../../rack/patch.zig");
const Drum = @import("../../rack/drum.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Desk = @import("map_tests.zig").Desk;
const groups = @import("../groups_tests.zig");
const Midi = @import("../midi.zig");
const Browser = Ui.Browser;
const Plugin = Module.Plugin;
const Action = Ui.Action;
const Setting = Ui.Setting;
const grid = Ui.grid;
const rack = Ui.rack;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

pub const Test = struct {
    s: *Session,
    ui: *Ui,
    pub fn init() !Test {
        const s = try Session.create(std.testing.allocator, 48000);
        errdefer s.destroy();
        const ui = try std.testing.allocator.create(Ui);
        ui.* = .{ .io = std.testing.io };
        ui.draw(s);
        try s.history.mark(s);
        return .{ .s = s, .ui = ui };
    }
    pub fn deinit(t: Test) void {
        t.ui.deinit(t.s);
        std.testing.allocator.destroy(t.ui);
        t.s.destroy();
    }
    /// A place where an action answers.
    pub fn spot(t: Test, action: Action) ![2]i32 {
        t.ui.draw(t.s);
        for (t.ui.hits[0..t.ui.count]) |*h| if (std.meta.eql(h.action, action)) {
            const x = h.at.x + @divTrunc(h.at.w, 2);
            const y = h.at.y + @divTrunc(h.at.h, 2);
            for ([_][2]i32{ .{ x, y }, .{ h.at.x + 1, h.at.y + 1 }, .{ h.at.x + 1, h.at.y + h.at.h - 1 }, .{ x, h.at.y + 3 } }) |p| {
                if (t.ui.over(p[0], p[1])) |top| if (std.meta.eql(top.action, action)) return p;
            }
        };
        return error.NotOnScreen;
    }
    pub fn gone(t: Test, action: Action) !void {
        try std.testing.expectError(error.NotOnScreen, t.spot(action));
    }
    pub fn press(t: Test, action: Action, clicks: usize) !void {
        const p = try t.spot(action);
        for (1..clicks + 1) |n| {
            t.ui.down(t.s, p[0], p[1], n);
            t.ui.up(t.s, p[0], p[1]);
        }
    }
    pub fn click(t: Test, action: Action) !void {
        try t.press(action, 1);
    }
    pub fn drag(t: Test, a: [2]i32, b: [2]i32) void {
        t.ui.down(t.s, a[0], a[1], 1);
        t.ui.move(t.s, b[0], b[1]);
        t.ui.draw(t.s);
        t.ui.up(t.s, b[0], b[1]);
    }
    pub fn pull(t: Test, from: Action, to: Action) !void {
        t.drag(try t.spot(from), try t.spot(to));
    }
    /// Something in the browser, found by its name.
    fn pick(t: Test, item: Session.Item) !Action {
        var buf: [64]u8 = undefined;
        const what = Browser.Pick{ .item = item };
        const name = Browser.title(what, &buf);
        const b = &t.ui.browser;
        b.search_len = @min(name.len, b.search.len);
        @memcpy(b.search[0..b.search_len], name[0..b.search_len]);
        b.top = 0;
        return .{ .pick = what };
    }
    pub fn type_(t: Test, text: []const u8) void {
        for (0..text.len) |i| _ = t.ui.key(t.s, text[i], .{ .text = text[i..][0..1] });
    }
    fn kinds(t: Test, i: usize, want: []const Module.Kind) !void {
        var room: [Session.longest]u32 = undefined;
        const all = t.s.chain(i, &room);
        try equal(want.len, all.len);
        for (want, all) |k, id| try equal(k, t.s.patch.find(id).?.kind);
    }
    pub fn render(t: Test, blocks: usize) void {
        var buf: [512]Pair = undefined;
        for (0..blocks) |_| t.s.engine.render(&buf);
    }
    /// Three files, of which the last one is no sound.
    pub fn files(t: Test, tmp: *std.testing.TmpDir) ![3][]u8 {
        _ = t;
        var file: [44 + 4000 * 4]u8 = undefined;
        Sound.wav(&file, 48000, 4000);
        var paths: [3][]u8 = undefined;
        for (&paths, [_][]const u8{ "One.wav", "Two.wav", "bad.wav" }, 0..) |*p, name, i| {
            try tmp.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = if (i == 2) "no" else &file });
            p.* = try std.fmt.allocPrint(std.testing.allocator, ".zig-cache/tmp/{s}/{s}", .{ tmp.sub_path, name });
        }
        return paths;
    }
};

test "every knob in sight reaches both ends, and every choice comes around" {
    try turnAll(0);
}
test "so do those of the second quarter of the modules" {
    try turnAll(1);
}
test "so do those of the third quarter" {
    try turnAll(2);
}
test "so do those of the last quarter" {
    try turnAll(3);
}
/// A Mega Parsec shows its settings page by page. This finds the page of each.
fn leaves(t: Test, m: *Module) ![]?[3]usize {
    const out = try std.testing.allocator.alloc(?[3]usize, m.about.params.len);
    @memset(out, null);
    const view = m.state.mega_parsec;
    rack.reveal(t.ui, t.s, m.id);
    for (0..13) |tab| for (0..8) |slot| for (0..16) |row| {
        view.tab = tab;
        view.slot = slot;
        view.row = row;
        t.ui.draw(t.s);
        for (t.ui.hits[0..t.ui.count]) |*h| switch (h.action) {
            .knob => |k| if (k.id == m.id and out[k.index] == null) {
                out[k.index] = .{ tab, slot, row };
            },
            .choice => |x| if (x.setting.id == m.id and out[x.setting.index] == null) {
                out[x.setting.index] = .{ tab, slot, row };
            },
            else => {},
        };
    };
    return out;
}
/// In four parts, which can run at the same time.
fn turnAll(part: usize) !void {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.low = false;
    t.ui.view = .rack;
    for (std.enums.values(Module.Kind), 0..) |kind, k| {
        if (k % 4 != part) continue;
        const own = switch (kind) {
            .track => s.strip().module,
            .channel => s.strip().channel,
            .out => s.out,
            .tape => s.strips.items[try s.addTrack(.audio)].module,
            else => null,
        };
        const m = own orelse try s.loose(0, .{ .kind = kind }, 2);
        const pages = if (kind == .mega_parsec) try leaves(t, m) else null;
        defer if (pages) |all| std.testing.allocator.free(all);
        for (Module.describe(kind).params, 0..) |*p, i| {
            // A plug-in shows the settings that were given a knob.
            if (p.hidden or m.hides(i)) continue;
            // A Protein has as many knobs as its text says.
            if (m.state == .protein and m.state.protein.knobName(i) == null) continue;
            if (kind == .slice_x4) m.state.slice_x4.rack_page = Ui.SliceX4.bankOf(i) orelse return error.NotOnScreen;
            if (kind == .cl1_morph) m.state.cl1_morph.rack_page = i / Ui.Spectral.per_page;
            if (m.state == .poly_keys) m.state.poly_keys.page = @import("poly_keys.zig").pageOf(kind, i);
            if (kind == .ion_p8) m.state.ion_p8.rack_page = i / Ui.IonP8.per_page;
            if (kind == .sample_keys) m.state.sample_keys.rack_page = Ui.SampleKeys.pageOf(i);
            if (kind == .wave16) m.state.wave16.rack_page = i / Ui.Wave16.per_page;
            // A drum rack shows one pad at a time.
            if (kind == .drums) m.chosen = @intCast(Drum.padAt(i));
            // And two amplifiers show those of one head.
            if (Ui.Stacks.has(kind)) m.chosen = Ui.Stacks.headAt(i) orelse m.chosen;
            if (pages) |all| {
                const view = m.state.mega_parsec;
                view.tab, view.slot, view.row = all[i] orelse return error.NotOnScreen;
            }
            rack.reveal(t.ui, s, m.id);
            // The two FM-1 pages have eight knobs. The ninth parameter
            // lives exclusively in the device header as eight buttons.
            if (m.state == .pocket and i == Module.voiceIndex(kind).?) {
                for (1..9) |count| {
                    try t.click(.{ .voice_count = .{ .id = m.id, .notes = @intCast(count) } });
                    try equal(@as(i32, @intCast(count)), m.get(i));
                }
                continue;
            }
            const setting = Setting{ .id = m.id, .index = i };
            const action: Action = if (p.labels != null) .{ .choice = .{ .setting = setting, .by = 1 } } else .{ .knob = setting };
            const at = while (true) {
                if (t.spot(action)) |point| break point else |err| switch (err) {
                    error.NotOnScreen => {},
                }
                // The 16-send channel can span more than two viewports.
                // Overlap each step so a control at either edge stays reachable.
                const a = rack.viewport(t.ui);
                const b = rack.box(t.ui, m.id) orelse return error.NotOnScreen;
                const remaining = b.x + b.w + 8 - (a.x + a.w);
                if (remaining <= 0) return error.NotOnScreen;
                const before = t.ui.scroll_x;
                rack.scroll(t.ui, s, @min(remaining, @divTrunc(a.w, 2)), 0);
                if (t.ui.scroll_x <= before) return error.NotOnScreen;
            };
            if (p.labels) |labels| {
                const start = m.get(i);
                for (labels) |_| {
                    t.ui.down(s, at[0], at[1], 1);
                    t.ui.up(s, at[0], at[1]);
                }
                try equal(start, m.get(i));
                continue;
            }
            t.ui.down(s, at[0], at[1], 1);
            t.ui.move(s, at[0] + 5000, at[1]);
            try equal(p.max, m.get(i));
            t.ui.move(s, at[0] - 5000, at[1]);
            try equal(p.min, m.get(i));
            t.ui.up(s, at[0], at[1]);
            t.ui.move(s, at[0], at[1]);
            try equal(p.min, m.get(i));
            t.ui.down(s, at[0], at[1], 2);
            try equal(m.begins(i), m.get(i));
        }
        if (own == null) try s.removeModule(m.id);
    }
}
test "the browser lists every module once, and everything has a name" {
    for (std.enums.values(Module.Kind)) |kind| {
        const with_track = kind == .track or kind == .tape or kind == .channel or kind == .out;
        try equal(with_track or kind == .plugin, Browser.shelfOf(kind) == null);
    }
    const t = try Test.init();
    defer t.deinit();
    // Open every folder but the plugins, and look at all of it.
    t.ui.browser.open = .full;
    t.ui.browser.open.remove(.plugins);
    t.ui.screen.resize(Screen.least.w, Screen.most.h);
    t.ui.low = false;
    var seen = std.enums.EnumMap(Module.Kind, i32){};
    var voices = std.enums.EnumMap(Module.Kind, i32){};
    var whole = std.enums.EnumSet(voice.Ready).empty;
    var joined = std.enums.EnumSet(@import("../premade.zig").Id).empty;
    var top: i32 = 0;
    while (true) {
        t.ui.browser.top = top;
        t.ui.draw(t.s);
        for (t.ui.hits[0..t.ui.count]) |*h| if (h.action == .pick and h.at.h == Browser.line) {
            const y = h.at.y + t.ui.browser.top;
            const map, const k = switch (h.action.pick.item) {
                .kind => |k| .{ &seen, k },
                .voice => |k| .{ &voices, k },
                .ready => |k| {
                    whole.insert(k);
                    continue;
                },
                .premade => |k| {
                    joined.insert(k);
                    continue;
                },
                .plugin => unreachable,
            };
            try equal(y, map.get(k) orelse y);
            map.put(k, y);
        };
        if (t.ui.browser.top < top) break;
        // Lines at the edge are only seen in part.
        top += t.ui.areas().side.h - 34 - 2 * Browser.line;
    }
    @setEvalBranchQuota(5000);
    for (std.enums.values(Module.Kind)) |kind| {
        try equal(Browser.shelfOf(kind) != null, seen.contains(kind));
        try equal(Module.oscillates(kind), voices.contains(kind));
    }
    try equal(@typeInfo(voice.Ready).@"enum".field_values.len, whole.count());
    try equal(@typeInfo(@import("../premade.zig").Id).@"enum".field_values.len, joined.count());
    t.ui.browser.top = 0;
    // Folders close again. This one is below what fits on the screen.
    while (std.meta.isError(t.spot(.{ .fold = .{ .shelf = .modules } })) and t.ui.browser.top < 20_000) t.ui.browser.top += Browser.line;
    try t.click(.{ .fold = .{ .shelf = .modules } });
    try t.gone(.{ .pick = .{ .item = .{ .kind = .adsr } } });
}
test "celestial instruments have their own folder and load through search with the folder closed" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.low = false;
    t.ui.screen.resize(1200, 900);
    const folder = Action{ .fold = .{ .shelf = .celestial } };
    const lead = Action{ .pick = .{ .item = .{ .ready = .mercury } } };
    try t.gone(lead);
    try t.click(folder);
    for (voice.celestial) |k| _ = try t.spot(.{ .pick = .{ .item = .{ .ready = k } } });
    try t.click(folder);
    try t.gone(lead);
    try t.click(.search);
    t.type_("celestial");
    for (voice.celestial) |k| _ = try t.spot(.{ .pick = .{ .item = .{ .ready = k } } });
    t.type_(" saw core");
    try t.gone(.{ .pick = .{ .item = .{ .ready = .io } } });
    try t.press(lead, 2);
    try equal(.mercury, t.s.strip().made.?.ready);
}
test "Glitch Lab recalls Grain position, DICE strikes and the Ricochet tail at another sample rate" {
    const alloc = std.testing.allocator;
    const s = try Project.load(std.testing.io, alloc, 48000, "Docs/Glitch Lab.symbiosis");
    defer s.destroy();
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 44100, text);
    defer copy.destroy();
    try equal(2, copy.strips.items.len);
    var position = false;
    var strike = false;
    var tail = false;
    for (copy.patch.cables.items) |c| {
        const from = copy.patch.find(c.from).?;
        const to = copy.patch.find(c.to).?;
        if (from.kind == .flecks and c.output == 1 and to.kind == .grain and c.input == 1) {
            try equal(70, from.get(from.settingIndex("CHANCE").?));
            try equal(33, to.get(to.settingIndex("Ratchet").?));
            position = true;
        }
        if (from.kind == .dice and c.output == 3 and to.kind == .flecks and c.input == 1) {
            try equal(2, to.get(to.settingIndex("TRIGGER").?));
            strike = true;
        }
        if (from.kind == .grain and to.kind == .ricochet) {
            try equal(5, to.get(to.settingIndex("BOUNCES").?));
            tail = true;
        }
    }
    try expect(position and strike and tail);
}

/// The last word of a name if it is a number, with or without a letter before it.
fn code(name: []const u8) ?[]const u8 {
    const last = name[(std.mem.findScalarLast(u8, name, ' ') orelse return null) + 1 ..];
    const digits = if (last.len > 0 and std.ascii.isUpper(last[0])) last[1..] else last;
    if (digits.len == 0) return null;
    for (digits) |c| if (!std.ascii.isDigit(c)) return null;
    return last;
}
test "our devices have names of their own, and are found by what they are" {
    const t = try Test.init();
    defer t.deinit();
    // What Live calls its devices, and used to call them.
    const taken = [_][]const u8{
        "Amp",             "Analog",            "Arpeggiator",  "Auto Filter",        "Auto Pan",           "Auto Shift",
        "Beat Repeat",     "Cabinet",           "CC Control",   "Channel EQ",         "Chord",              "Chorus",
        "Chorus-Ensemble", "Collision",         "Compressor",   "Corpus",             "Delay",              "Drift",
        "Drum Buss",       "Drum Rack",         "Dynamic Tube", "Echo",               "Electric",           "Envelope MIDI",
        "EQ Eight",        "EQ Three",          "Erosion",      "Expression Control", "Expressive Chords",  "Filter Delay",
        "Flanger",         "Frequency Shifter", "Gate",         "Glue Compressor",    "Grain Delay",        "Hybrid Reverb",
        "Impulse",         "Limiter",           "Looper",       "Meld",               "Melodic Steps",      "Multiband Dynamics",
        "Note Echo",       "Note Length",       "Operator",     "Overdrive",          "Pedal",              "Phaser",
        "Phaser-Flanger",  "Ping Pong Delay",   "Pitch",        "Random",             "Redux",              "Resonators",
        "Reverb",          "Rhythmic Steps",    "Roar",         "Sampler",            "Saturator",          "Scale",
        "Shaper MIDI",     "Shifter",           "Simple Delay", "Simpler",            "Spectral Resonator", "Spectral Time",
        "Step Arp",        "Tension",           "Tuner",        "Utility",            "Velocity",           "Vinyl Distortion",
        "Vocoder",         "Wavetable",
    };
    const all = std.enums.values(Module.Kind);
    for (all, 0..) |kind, i| {
        const shelf = Browser.shelfOf(kind) orelse continue;
        const effect = shelf == .midi or shelf.above() == .effects or shelf.above() == .pedals;
        if (shelf != .instruments and shelf != .poly and shelf != .mono and shelf != .drums and shelf != .drum_synths and !effect) continue;
        const name = Module.describe(kind).name;
        errdefer std.debug.print("{s}\n", .{name});
        for (taken) |x| try expect(!std.ascii.eqlIgnoreCase(x, name));
        for (all[0..i]) |other| try expect(!std.mem.eql(u8, Module.describe(other).name, name));
        // So much fits into the mixer.
        if (effect) try expect(name.len <= 13);
    }
    // Drum suffixes count variants of a sound, like Analog Kick X1 and Analog Snare X1.
    // The Poly and 80s FX families also distinguish shared numbers by full name.
    // Other model codes still identify one device across the catalog.
    for (all, 0..) |kind, i| {
        if (Browser.shelfOf(kind) == .drum_synths) continue;
        const mine = code(Module.describe(kind).name) orelse continue;
        for (all[0..i]) |other| {
            if (Browser.shelfOf(other) == .drum_synths) continue;
            const theirs = code(Module.describe(other).name) orelse continue;
            if (for (numbered) |pair| {
                if (std.mem.findScalar(Module.Kind, pair, kind) != null and std.mem.findScalar(Module.Kind, pair, other) != null) break true;
            } else false) continue;
            errdefer std.debug.print("{t} and {t}: {s}\n", .{ kind, other, mine });
            try expect(!std.mem.eql(u8, mine, theirs));
        }
    }
    // Search by native title and by sound or technique.
    var missing: usize = 0;
    for ([_]struct { []const u8, Module.Kind }{
        .{ "eq 8", .eq8 },                          .{ "eq three", .eq3 },                      .{ "auto filter", .auto_filter },     .{ "utility", .utility },
        .{ "compressor", .compressor },             .{ "gate", .gate },                         .{ "limiter", .limiter },             .{ "multiband", .multiband },
        .{ "drum bus", .drum_bus },                 .{ "saturator", .saturator },               .{ "overdrive", .pedal },             .{ "noise grit", .erosion },
        .{ "chorus", .chorus },                     .{ "flanger", .flanger },                   .{ "phaser", .phaser },               .{ "auto pan", .auto_pan },
        .{ "freq shifter", .shifter },              .{ "echo", .echo },                         .{ "reverb", .reverb },               .{ "beat repeat", .beat_repeat },
        .{ "gate echo d4", .gate_echo_d4 },         .{ "shift r8", .shift_r8 },                 .{ "cv spreader", .fan_q7 },          .{ "fan q7", .fan_q7 },
        .{ "stutter p4", .stutter_p4 },             .{ "shuffle s6", .shuffle_s6 },             .{ "polar j2", .polar_j2 },           .{ "compand c8", .compand_c8 },
        .{ "bouncing ball", .ricochet },            .{ "microsplice", .flecks },                .{ "ricochet", .ricochet },           .{ "clicks and cuts", .flecks },
        .{ "resonators", .resonators },             .{ "body", .body },                         .{ "vocoder", .vocoder },             .{ "drum rack", .drums },
        .{ "drum station", .drums },                .{ "menagerie", .drums },                   .{ "drum kit", .drums },              .{ "drum machine", .drums },
        .{ "kick", .vampyre },                      .{ "sampler", .wolf16 },                    .{ "arpeggiator", .arpeggiator },     .{ "chord", .chord },
        .{ "scale", .scale },                       .{ "pitch", .pitch },                       .{ "velocity", .velocity },           .{ "random", .random },
        .{ "chance", .chance },                     .{ "note length", .note_length },           .{ "note echo", .note_echo },         .{ "ratchet", .ratchet },
        .{ "euclid", .euclid },                     .{ "console", .console },                   .{ "lufs", .loudness },               .{ "preamp", .preamp },
        .{ "tape machine", .tape_machine },         .{ "punch", .microdynamics },               .{ "clipper", .clipper },             .{ "subharmonic", .bass_manager },
        .{ "decay eq", .great_basin },              .{ "diffusion plate", .cistern },           .{ "modal", .frozen_lake },           .{ "spring", .hot_spring },
        .{ "convolution", .fossil },                .{ "pulsar", .katydid },                    .{ "additive", .aspen_grove },        .{ "grain echo", .pollen },
        .{ "complex osc", .lyrebird },              .{ "undertone", .taproot },                 .{ "wave folder", .fiddlehead },      .{ "low-pass gate", .moonflower },
        .{ "slope gen", .foothills },               .{ "uncertainty", .dandelion },             .{ "mid drive", .fuzz_pedals },       .{ "tone stack", .tube_amp },
        .{ "speaker", .mic_cabinet },               .{ "magnetic drum", .echo_canyon },         .{ "multitap", .cricket },            .{ "pitch shifter", .mockingbird },
        .{ "opto", .vintage_comp },                 .{ "bass boost", .passive_eq },             .{ "resonance", .river_stone },       .{ "spectral freeze", .spectral_freeze },
        .{ "tape stop", .time_bender },             .{ "trance gate", .drawn_steps },           .{ "chebyshev", .wildfire },          .{ "marimba", .driftwood },
        .{ "cartesian", .orb_weaver },              .{ "clock divider", .cicada },              .{ "quantizer", .stepping_stones },   .{ "comparator", .beaver },
        .{ "attenuverter", .estuary },              .{ "lorenz", .whirlpool },                  .{ "matrix mixer", .braided_river },  .{ "new york", .dual_compressor },
        .{ "spectral compressor", .spectral_comp }, .{ "sidechain ducking", .drawn_ducker },    .{ "5-band", .five_band_comp },       .{ "rotary speaker", .maple_seed },
        .{ "sympathetic", .cobweb },                .{ "waveguide string", .gossamer },         .{ "clarinet", .bulrush },            .{ "timpani", .bullfrog },
        .{ "tam-tam", .comet },                     .{ "tambourine", .pine_cone },              .{ "morphing filter", .filter_cube }, .{ "chord bands", .tuned_bands },
        .{ "bit logic", .bit_logic },               .{ "buffer corruption", .memory_scramble }, .{ "macro oscillator", .chameleon },  .{ "additive", .scorpion },
        .{ "multiphase", .dragonfly },              .{ "3d sequencer", .beehive },              .{ "turing", .centipede },            .{ "multistage", .switchback },
        .{ "sequential switch", .crossroads },      .{ "burst", .burst_gate },                  .{ "markov", .melody_walker },        .{ "quadrature oscillator", .quad_phase_lfo },
        .{ "linked pair", .twin_tied_filter },      .{ "vela 08", .sh101 },                     .{ "sub oscillator", .sh101 },        .{ "passive eq e12", .passive_eq },
        .{ "eight peaks", .eq8 },                   .{ "peaks e08", .eq8 },                     .{ "flock m01", .chorus },            .{ "murmuration", .chorus },

        .{ "dual rig", .twin_buttes },              .{ "biamp", .two_whales },                  .{ "scanned synthesis", .opal },      .{ "xenakis", .ruby },
        .{ "waveset", .garnet },                    .{ "binaural", .sapphire },                 .{ "cross synthesis", .amethyst },    .{ "vintage vocoder", .vox330 },
        .{ "talk box", .howler },                   .{ "pitch correction", .nightingale },      .{ "harmony singers", .dawn },        .{ "voice changer", .kelpie },
        .{ "talking toy", .utterance },             .{ "text to speech", .narrator },           .{ "de-esser", .still_water },        .{ "noise reduction", .denoiser },
        .{ "megaphone", .foghorn },                 .{ "harmonics punch", .procyon },           .{ "all buttons", .sirius },          .{ "bus master", .polaris },
        .{ "key tilt", .regulus },                  .{ "photocell", .scorpius },                .{ "snare kick", .altair },           .{ "look ahead", .spica },
        .{ "tube mastering", .algol },              .{ "diode bridge", .capella },              .{ "el34", .canopus },                .{ "sixties console", .deneb },
        .{ "zener", .arcturus },                    .{ "drum compressor", .perseids },          .{ "harness", .almanac },             .{ "modular stutter", .dice },
        .{ "polyphonic tuning", .pitch_map },       .{ "wow flutter", .tape_wobble },           .{ "bass protect", .kiln },
    }) |x| {
        const b = &t.ui.browser;
        b.search_len = x[0].len;
        @memcpy(b.search[0..x[0].len], x[0]);
        b.top = 0;
        _ = t.spot(.{ .pick = .{ .item = .{ .kind = x[1] } } }) catch {
            std.debug.print("Missing search {s} ({t})\n", .{ x[0], x[1] });
            missing += 1;
            continue;
        };
        try t.gone(.{ .pick = .{ .item = .{ .kind = .crusher } } });
    }
    try equal(@as(usize, 0), missing);
}
test "instruments, effects and devices are dragged onto tracks" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    // Onto the bare part behind the tracks, where it gets a new one.
    try t.pull(try t.pick(.{ .kind = .sh101 }), .fresh);
    try equal(2, s.strips.items.len);
    try equal(1, s.open.strip);
    var room: [Session.longest]u32 = undefined;
    try equal(.sh101, s.patch.find(s.instrument(1, &room)[0]).?.kind);
    try expect(t.ui.tab == .devices);
    // An effect there makes an audio track.
    try t.pull(try t.pick(.{ .kind = .reverb }), .fresh);
    try equal(.audio, s.strips.items[2].sort());
    try t.kinds(2, &.{.reverb});
    // Onto the head of a track, onto its clips and its mixer.
    try t.pull(try t.pick(.{ .kind = .arpeggiator }), .{ .header = 1 });
    try equal(1, s.devices(1, &room).len);
    try equal(1, s.open.strip);
    try t.pull(try t.pick(.{ .kind = .chorus }), .{ .cell = .{ .strip = 1, .scene = 3 } });
    try t.pull(try t.pick(.{ .kind = .echo }), .{ .strip = 1 });
    try t.kinds(1, &.{ .chorus, .echo });
    // Another instrument takes the place of the first one.
    try t.pull(try t.pick(.{ .voice = .wavetable }), .{ .header = 1 });
    try equal(5, s.instrument(1, &room).len);
    try equal(1, s.devices(1, &room).len);
    try t.kinds(1, &.{ .chorus, .echo });
    // An audio track takes no notes. It says so, and nothing changes.
    const before = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(before);
    for ([_]Session.Item{ .{ .kind = .grain }, .{ .kind = .chord }, .{ .kind = .adsr } }) |item| {
        try t.pull(try t.pick(item), .{ .cell = .{ .strip = 2, .scene = 0 } });
        try expect(t.ui.status.len > 0);
    }
    const now = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(now);
    try same(before, now);
    // Onto the master.
    try t.pull(try t.pick(.{ .kind = .limiter }), .{ .header = 3 });
    try t.kinds(3, &.{.limiter});
    try expect(t.ui.master);
    // A double click goes to the track that is open, or makes one that fits.
    try t.press(try t.pick(.{ .kind = .eq8 }), 2);
    try t.kinds(3, &.{ .limiter, .eq8 });
    try t.press(try t.pick(.{ .kind = .grain }), 2);
    try equal(4, s.strips.items.len);
    try equal(.midi, s.strip().sort());
    // Letting go over the browser changes nothing.
    try t.pull(try t.pick(.{ .kind = .grain }), .search);
    try equal(4, s.strips.items.len);
}
test "in the device view, things go where the line shows" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.midi);
    t.ui.tab = .devices;
    // Straight into the middle of the view.
    try t.pull(try t.pick(.{ .kind = .sh101 }), .{ .strip = i });
    for ([_]Module.Kind{ .eq8, .reverb }) |kind| _ = try s.load(i, .{ .kind = kind }, null);
    for ([_]Module.Kind{ .chord, .arpeggiator }) |kind| _ = try s.load(i, .{ .kind = kind }, null);
    var room: [Session.longest]u32 = undefined;
    const reverb = s.chain(i, &room)[1];
    Ui.devices.reveal(t.ui, s, reverb);
    // On the left half of the reverb: in front of it.
    const p = try t.spot(.{ .title = reverb });
    const at = for (t.ui.shown[0..t.ui.shown_count]) |d| {
        if (d.id == reverb) break d;
    } else unreachable;
    const from = try t.spot(try t.pick(.{ .kind = .phaser }));
    t.drag(from, .{ at.x + 4, p[1] });
    try t.kinds(i, &.{ .eq8, .phaser, .reverb });
    // Its title takes it to the front.
    const phaser = s.chain(i, &room)[1];
    const eq = s.chain(i, &room)[0];
    Ui.devices.reveal(t.ui, s, eq);
    const eq_at = for (t.ui.shown[0..t.ui.shown_count]) |d| {
        if (d.id == eq) break d;
    } else unreachable;
    t.drag(try t.spot(.{ .title = phaser }), .{ eq_at.x + 4, p[1] });
    try t.kinds(i, &.{ .phaser, .eq8, .reverb });
    // A MIDI effect finds its place among its own, wherever it is dropped.
    t.ui.device_x = 0;
    const chord = s.devices(i, &room)[0];
    t.drag(try t.spot(try t.pick(.{ .kind = .scale })), .{ for (t.ui.shown[0..t.ui.shown_count]) |d| {
        if (d.id == chord) break d.x + 3;
    } else unreachable, p[1] });
    const all = s.devices(i, &room);
    try equal(3, all.len);
    for (all, [_]Module.Kind{ .scale, .chord, .arpeggiator }) |id, kind| try equal(kind, s.patch.find(id).?.kind);
    try t.click(.{ .power = all[0] });
    try expect(s.patch.find(all[0]).?.off.load(.monotonic));
    try t.click(.{ .remove = all[0] });
    try equal(2, s.devices(i, &room).len);
    // Its instrument can be taken away. Then there is room for another one.
    _ = try s.load(i, .{ .voice = .fm }, null);
    t.ui.device_x = 0;
    try t.click(.{ .unload = i });
    try equal(0, s.instrument(i, &room).len);
    t.ui.draw(s);
}
test "a plugin is found by its name, loaded, and shows its own knobs" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.search);
    t.type_("aulowxx");
    const plugin = for (t.ui.browser.plugins.all.items) |e| {
        if (std.mem.eql(u8, e.name.text(), "AULowpass")) break e;
    } else return error.NotInstalled;
    const item = Action{ .pick = .{ .item = .{ .plugin = plugin } } };
    try t.gone(item);
    for (0..2) |_| try expect(t.ui.key(s, 0x7f, .{}));
    _ = try t.spot(item);
    // Several words, and a space does not start playback.
    t.type_(" apple");
    _ = try t.spot(item);
    try expect(!s.engine.playing.load(.monotonic));
    const count = s.patch.modules.items.len;
    try t.press(item, 2);
    try equal(count + 1, s.patch.modules.items.len);
    try t.kinds(0, &.{.plugin});
    const m = s.patch.modules.items[count];
    const p = m.state.plugin;
    const setting = Setting{ .id = m.id, .index = Plugin.first_knob + 1 };
    try t.click(.{ .learn = setting });
    try equal(1, p.learning);
    try t.click(.{ .learn = setting });
    try equal(null, p.learning);
    try t.click(.{ .edit = m.id });
    try equal(m.id, t.ui.asked);
    // Escape forgets the search.
    try t.click(.search);
    try expect(t.ui.key(s, 0x1b, .{}));
    try equal(0, t.ui.browser.search_len);
    // The plugins have folders by who made them.
    t.ui.browser.open = .empty;
    try t.click(.{ .fold = .{ .shelf = .plugins } });
    const first = t.ui.browser.plugins.all.items[0];
    const entry = Action{ .pick = .{ .item = .{ .plugin = first } } };
    const folder = Action{ .fold = .{ .maker = Browser.makerKey(first.maker.text()) } };
    try t.gone(entry);
    try t.click(folder);
    _ = try t.spot(entry);
    try t.click(folder);
    try t.gone(entry);
}
test "an effect goes in front of the channel, in sight, and leaves no gap" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.view = .rack;
    const channel = t.s.strip().channel;
    const count = t.s.patch.cables.items.len;
    const old = for (t.s.patch.cables.items) |c| {
        if (c.to == channel.id) break c;
    } else unreachable;
    var ids: [2]u32 = undefined;
    for ([_]Module.Kind{ .echo, .limiter }, &ids) |kind, *id| {
        try t.press(try t.pick(.{ .kind = kind }), 2);
        id.* = t.s.patch.modules.items[t.s.patch.modules.items.len - 1].id;
        _ = try t.spot(.{ .title = id.* });
        const b = rack.box(t.ui, id.*).?;
        const main = t.ui.areas().main;
        try expect(b.x >= main.x and b.x + b.w <= main.x + main.w);
    }
    // The second one follows the first.
    for ([_]Patch.Cable{ .{ .from = old.from, .output = 0, .to = ids[0], .input = 0 }, .{ .from = ids[0], .output = 0, .to = ids[1], .input = 0 }, .{ .from = ids[1], .output = 0, .to = channel.id, .input = 0 } }) |want| {
        for (t.s.patch.cables.items) |c| {
            if (std.meta.eql(c, want)) break;
        } else return error.NoCable;
    }
    try equal(count + 2, t.s.patch.cables.items.len);
    for (ids) |id| try t.s.removeModule(id);
    try equal(count, t.s.patch.cables.items.len);
    for (t.s.patch.cables.items) |c| {
        if (std.meta.eql(c, old)) break;
    } else return error.NoCable;
}
test "sound files go to pads, samplers and tracks" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const paths = try t.files(&tmp);
    defer for (paths) |p| std.testing.allocator.free(p);
    var room: [Session.longest]u32 = undefined;
    // On a MIDI track a sound becomes an instrument.
    const i = try s.addTrack(.midi);
    var at = try t.spot(.{ .header = i });
    t.ui.drop(s, at[0], at[1], paths[0..1]);
    const id = s.instrument(i, &room)[0];
    try equal(.wolf16, s.patch.find(id).?.kind);
    try same("One", Session.sampler(s.patch.find(id).?).?.latest.?.name());
    try t.click(.{ .sample = id });
    try equal(id, t.ui.wants.?.sample);
    // It plays as it is, but the next one leaves the knobs alone.
    try same("SUSTAIN", Module.describe(.wolf16).params[8].name);
    try equal(100, s.patch.find(id).?.get(8));
    // The end of a key ends it there, but not on a pad.
    const shot = struct {
        fn f(m: *const Module) i32 {
            return for (Module.describe(.wolf16).params, 0..) |p, k| {
                if (std.mem.eql(u8, p.name, "ONE SHOT")) break m.get(k);
            } else unreachable;
        }
    }.f;
    try equal(0, shot(s.patch.find(id).?));
    s.patch.find(id).?.set(8, 30);
    try t.click(.{ .hear = id });
    try expect(s.patch.find(id).?.poked.load(.monotonic) != 0);
    at = try t.spot(.{ .hear = id });
    t.ui.drop(s, at[0], at[1], paths[1..2]);
    const next = s.patch.find(s.instrument(i, &room)[0]).?;
    try same("Two", Session.sampler(next).?.latest.?.name());
    try equal(30, next.get(8));
    // The old sound comes back.
    t.ui.command(s, .undo);
    try same("One", Session.sampler(s.patch.find(s.instrument(i, &room)[0]).?).?.latest.?.name());
    t.ui.command(s, .redo);
    try same("Two", Session.sampler(s.patch.find(s.instrument(i, &room)[0]).?).?.latest.?.name());
    // What is no sound changes nothing.
    at = try t.spot(.{ .hear = next.id });
    t.ui.drop(s, at[0], at[1], paths[2..]);
    try same("Two", Session.sampler(s.patch.find(next.id).?).?.latest.?.name());
    try expect(t.ui.status.len > 0);
    // Two files on a pad fill two pads.
    const kit = (try s.load(i, .{ .kind = .drums }, null)).id;
    t.ui.tab = .devices;
    const was = s.patch.onPad(kit, 6).?;
    at = try t.spot(.{ .pad = .{ .id = kit, .index = 4 } });
    t.ui.drop(s, at[0], at[1], &paths);
    for ([_]u8{ 4, 5 }, [_][]const u8{ "One", "Two" }) |pad, name| try same(name, Session.sampler(s.patch.onPad(kit, pad).?).?.latest.?.name());
    try equal(1, shot(s.patch.onPad(kit, 4).?));
    try equal(was, s.patch.onPad(kit, 6).?);
    try equal(5, s.patch.find(kit).?.chosen);
    const five = s.patch.onPad(kit, 5).?.id;
    try t.click(.{ .hear = five });
    try equal(1 << 5, s.patch.find(kit).?.poked.load(.monotonic));
    // On the sampler's knobs too.
    at = try t.spot(.{ .hear = five });
    t.ui.drop(s, at[0], at[1], paths[0..1]);
    try same("One", Session.sampler(s.patch.onPad(kit, 5).?).?.latest.?.name());
    // A multi-file drop can cross banks. Stop at the last pad.
    at = try t.spot(.{ .pad = .{ .id = kit, .index = 15 } });
    t.ui.drop(s, at[0], at[1], paths[0..2]);
    try same("Two", Session.sampler(s.patch.onPad(kit, 16).?).?.latest.?.name());
    try equal(16, s.patch.find(kit).?.chosen);
    try t.click(.{ .canyon = .{ .bank = .{ .id = kit, .index = Drum.banks - 1 } } });
    at = try t.spot(.{ .pad = .{ .id = kit, .index = Drum.pads - 1 } });
    t.ui.drop(s, at[0], at[1], paths[0..2]);
    try same("One", Session.sampler(s.patch.onPad(kit, Drum.pads - 1).?).?.latest.?.name());
    try equal(Drum.pads - 1, s.patch.find(kit).?.chosen);
    try t.click(.{ .canyon = .{ .bank = .{ .id = kit, .index = 0 } } });
    // The transport takes no files.
    t.ui.drop(s, 20, 20, paths[0..1]);
    try expect(t.ui.status.len > 0);
    // On bare ground they get an audio track, one below the other.
    at = try t.spot(.fresh);
    t.ui.drop(s, at[0], at[1], paths[0..2]);
    try equal(3, s.strips.items.len);
    try equal(.audio, s.strips.items[2].sort());
    for (0..2, [_][]const u8{ "One", "Two" }) |k, name| try same(name, s.at(.{ .strip = 2, .scene = s.open.scene + k }).?.body.sound.comp.first().?.name.text());
    // A drum synth goes from the browser onto a pad, but nothing else does.
    t.ui.select(s, i);
    t.ui.tab = .devices;
    const pad = Action{ .pad = .{ .id = kit, .index = 2 } };
    try t.pull(try t.pick(.{ .kind = .ton618 }), pad);
    try equal(.ton618, s.patch.onPad(kit, 2).?.kind);
}
test "a sound file becomes the space of a convolution reverb, and stays with the song" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const paths = try t.files(&tmp);
    defer for (paths) |p| std.testing.allocator.free(p);
    const i = try s.addTrack(.audio);
    t.ui.select(s, i);
    t.ui.tab = .devices;
    const first = (try s.load(i, .{ .kind = .fossil }, null)).id;
    const Find = struct {
        fn one(x: *const Session) *const Module {
            for (x.patch.modules.items) |m| if (m.kind == .fossil) return m;
            unreachable;
        }
        fn name(x: *const Session) []const u8 {
            return Session.convolver(one(x)).?.latest.?.name();
        }
    };
    // LOAD asks for a file.
    try t.click(.{ .sample = first });
    try equal(first, t.ui.wants.?.sample);
    t.ui.wants = null;
    // Dropped onto its picture, or onto a knob of it.
    var at = try t.spot(.{ .gauge = first });
    t.ui.drop(s, at[0], at[1], paths[0..1]);
    try same("One", Find.name(s));
    const space = Find.one(s);
    try equal(8, space.get(0));
    at = try t.spot(.{ .knob = .{ .id = space.id, .index = 1 } });
    t.ui.drop(s, at[0], at[1], paths[1..2]);
    try same("Two", Find.name(s));
    t.ui.command(s, .undo);
    try same("One", Find.name(s));
    t.ui.command(s, .redo);
    try same("Two", Find.name(s));
    // What is no sound changes nothing.
    at = try t.spot(.{ .gauge = Find.one(s).id });
    t.ui.drop(s, at[0], at[1], paths[2..]);
    try same("Two", Find.name(s));
    try expect(t.ui.status.len > 0);
    // The song carries the sound, not the name of its file.
    const text = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(text);
    const again = try Project.read(std.testing.allocator, 48000, text);
    defer again.destroy();
    try same("Two", Find.name(again));
    const was = Session.convolver(Find.one(s)).?.latest.?;
    const now = Session.convolver(Find.one(again)).?.latest.?;
    try equal(was.frames, now.frames);
    try equal(was.rate, now.rate);
    try std.testing.expectEqualSlices(u8, was.pcm, now.pcm);
}
test "a sound file gives the wavetable and granular oscillators and Grain a sound of their own, which stays with the song" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const paths = try t.files(&tmp);
    defer for (paths) |p| std.testing.allocator.free(p);
    const i = try s.addTrack(.midi);
    t.ui.select(s, i);
    t.ui.tab = .devices;
    const Find = struct {
        /// The one that came last, for a new song has a Grain already.
        fn one(x: *const Session, kind: Module.Kind) *const Module {
            var last: ?*const Module = null;
            for (x.patch.modules.items) |m| if (m.kind == kind and (last == null or m.id > last.?.id)) {
                last = m;
            };
            return last.?;
        }
        fn name(x: *const Session, kind: Module.Kind) []const u8 {
            return switch (one(x, kind).state) {
                .wavetable => |b| if (b.mine.raw) |own| own.name() else "",
                else => if (Session.clipOf(one(x, kind))) |own| own.name() else "",
            };
        }
    };
    for ([_]Module.Kind{ .wavetable, .granular, .grain }, [_][]const u8{ "TABLE", "SOURCE", "SOURCE" }, [_]i32{ 15, 1, 6 }) |kind, knob, own| {
        _ = try s.load(i, if (kind == .grain) .{ .kind = kind } else .{ .voice = kind }, null);
        const first = Find.one(s, kind).id;
        t.ui.show(s, first);
        try t.click(.{ .sample = first });
        try equal(first, t.ui.wants.?.sample);
        t.ui.wants = null;
        var at = try t.spot(.{ .gauge = first });
        t.ui.drop(s, at[0], at[1], paths[0..1]);
        try same("One", Find.name(s, kind));
        const index = for (Find.one(s, kind).about.params, 0..) |p, n| {
            if (std.mem.eql(u8, p.name, knob)) break n;
        } else unreachable;
        try equal(own, Find.one(s, kind).get(index));
        at = try t.spot(.{ .gauge = Find.one(s, kind).id });
        t.ui.drop(s, at[0], at[1], paths[1..2]);
        try same("Two", Find.name(s, kind));
        t.ui.command(s, .undo);
        try same("One", Find.name(s, kind));
        t.ui.command(s, .redo);
        try same("Two", Find.name(s, kind));
        at = try t.spot(.{ .gauge = Find.one(s, kind).id });
        t.ui.drop(s, at[0], at[1], paths[2..]);
        try same("Two", Find.name(s, kind));
        try expect(t.ui.status.len > 0);
        const text = try Project.write(std.testing.allocator, s);
        defer std.testing.allocator.free(text);
        const again = try Project.read(std.testing.allocator, 48000, text);
        defer again.destroy();
        try same("Two", Find.name(again, kind));
        try equal(own, Find.one(again, kind).get(index));
        switch (Find.one(s, kind).state) {
            .wavetable => |b| try std.testing.expectEqualSlices(u8, b.mine.raw.?.bytes, Find.one(again, kind).state.wavetable.mine.raw.?.bytes),
            else => try std.testing.expectEqualSlices(i16, Session.clipOf(Find.one(s, kind)).?.data, Session.clipOf(Find.one(again, kind)).?.data),
        }
    }
}
test "a folder of sounds becomes one instrument, which stays with the song and is copied with its pad" {
    const Wolf = @import("drums").Wolf16;
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    var file: [44 + 3000 * 4]u8 = undefined;
    Sound.wav(&file, 48000, 3000);
    for ([_][]const u8{ "Reed C3.wav", "Reed G3.wav", "Reed C4.wav" }) |name| try tmp.dir.writeFile(io, .{ .sub_path = name, .data = &file });
    try tmp.dir.writeFile(io, .{ .sub_path = "Read me.txt", .data = "no sound" });
    var buf: [100]u8 = undefined;
    const folder = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const i = try s.addTrack(.midi);
    t.ui.select(s, i);
    t.ui.tab = .devices;
    try t.ui.receive(s, &.{folder}, .{ .chain = .{ .strip = i } });
    try s.history.mark(s);
    const Find = struct {
        fn pack(x: *const Session) *const Wolf.Pack {
            var last: ?*const Wolf.Pack = null;
            for (x.patch.modules.items) |m| if (Session.sampler(m)) |w| if (w.pack.raw) |p| {
                last = p;
            };
            return last.?;
        }
    };
    const p = Find.pack(s);
    try equal(3, p.zones.len);
    try equal([2]u7{ 52, 57 }, .{ p.zones[2].low, p.zones[2].high });
    try same("Reed G3", p.zones[2].own.name());
    const text = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(text);
    const again = try Project.read(std.testing.allocator, 48000, text);
    defer again.destroy();
    const q = Find.pack(again);
    for (p.zones, q.zones) |a, b| {
        try same(a.own.name(), b.own.name());
        try std.testing.expectEqualSlices(i16, a.own.sample.clean, b.own.sample.clean);
        try std.testing.expectEqualSlices(i16, a.own.sample.data, b.own.sample.data);
        try equal([4]u7{ a.low, a.high, a.soft, a.loud }, .{ b.low, b.high, b.soft, b.loud });
        try equal(a.root, b.root);
    }
    // It sounds in a drum rack too, and a copied pad has all of it.
    const kit = try s.load(i, .{ .kind = .drums }, null);
    _ = try s.setPad(kit.id, 3, .wolf16);
    Session.setPack(s.patch.onPad(kit.id, 3).?, try .create(std.testing.allocator, p.zones));
    try @import("../canyon.zig").copy(s, kit.id, 3, 5, true);
    try equal(3, Session.sampler(s.patch.onPad(kit.id, 5).?).?.pack.raw.?.zones.len);
    t.render(20);
}
test "folders of sounds open, are searched, and give their files away" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const paths = try t.files(&tmp);
    defer for (paths) |p| std.testing.allocator.free(p);
    const b = &t.ui.browser;
    b.open = .empty;
    try t.click(.{ .fold = .{ .shelf = .sounds } });
    try t.click(.add_folder);
    try expect(t.ui.wants.? == .folder);
    try b.files.add(std.testing.allocator, std.fs.path.dirname(paths[0]).?);
    const folder = b.files.places.items[0];
    try t.click(.{ .fold = .{ .folder = folder } });
    try equal(3, folder.files.len);
    const one = Action{ .pick = .{ .file = folder.files[1] } };
    try same("One.wav", folder.files[1].name);
    // A click plays it, past the rack.
    try t.click(one);
    var out: [512]Pair = undefined;
    var loud: f32 = 0;
    for (0..4) |_| {
        s.engine.render(&out);
        for (out) |x| loud = @max(loud, @abs(x[0]));
    }
    try expect(loud > 0.1);
    // One that is no sound says so.
    try t.click(.{ .pick = .{ .file = folder.files[0] } });
    try expect(t.ui.status.len > 0);
    // Onto a place of an audio track, and then onto a MIDI track.
    const i = try s.addTrack(.audio);
    try t.pull(one, .{ .cell = .{ .strip = i, .scene = 4 } });
    try same("One", s.at(.{ .strip = i, .scene = 4 }).?.body.sound.comp.first().?.name.text());
    try expect(t.ui.tab == .clip);
    try t.press(one, 2);
    try expect(s.at(.{ .strip = i, .scene = 5 }) != null);
    // The search looks into closed folders.
    b.open = .empty;
    folder.open = false;
    try t.click(.search);
    t.type_("two");
    // Device names also match this substring. Check the whole result
    // list so the test does not depend on how many instruments precede Sounds.
    const side = t.ui.areas().side;
    var seen = false;
    while (true) {
        try t.gone(one);
        if (t.spot(.{ .pick = .{ .file = folder.files[2] } })) |_| {
            seen = true;
        } else |err| if (err != error.NotOnScreen) return err;
        const old = b.top;
        t.ui.wheel(s, side.x + 8, side.y + 42, 0, @max(Browser.line, side.h - 60));
        t.ui.draw(s);
        if (b.top == old) break;
    }
    try expect(seen);
    try t.click(.forget);
    try t.gone(.{ .pick = .{ .file = folder.files[2] } });
}
test "the mixer moves effects, switches them off and opens them" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.addStrip(.synth);
    const before = s.patch.cables.items.len;
    var room: [Session.longest]u32 = undefined;
    for ([_]Module.Kind{ .eq8, .chorus, .crystal_caves, .twin_delay, .echo }) |kind| try t.press(try t.pick(.{ .kind = kind }), 2);
    try equal(before + 5, s.patch.cables.items.len);
    try t.kinds(1, &.{ .eq8, .chorus, .crystal_caves, .twin_delay, .echo });
    try equal(0, s.chain(0, &room).len);
    var ids: [5]u32 = undefined;
    @memcpy(&ids, s.chain(1, &room));
    const slot = struct {
        fn f(strip: usize, id: u32) Action {
            return .{ .slot = .{ .strip = strip, .id = id } };
        }
    }.f;
    // Four are in sight, the last ones first.
    try t.gone(slot(1, ids[0]));
    const at = try t.spot(slot(1, ids[4]));
    t.ui.wheel(s, at[0], at[1], 0, -40);
    try t.gone(slot(1, ids[4]));
    // The upper half of a slot is in front of it, and the lower half behind.
    const reach = struct {
        fn f(x: Test, action: Action, down: bool) ![2]i32 {
            const p = try x.spot(action);
            const h = x.ui.over(p[0], p[1]).?.at;
            return .{ h.x + 30, if (down) h.y + h.h - 2 else h.y + 2 };
        }
    }.f;
    t.drag(try t.spot(slot(1, ids[0])), try reach(t, slot(1, ids[1]), true));
    try t.kinds(1, &.{ .chorus, .eq8, .crystal_caves, .twin_delay, .echo });
    t.drag(try t.spot(slot(1, ids[2])), try reach(t, slot(1, ids[1]), false));
    try t.kinds(1, &.{ .crystal_caves, .chorus, .eq8, .twin_delay, .echo });
    // Onto the head of a track it goes to the end.
    try t.pull(slot(1, ids[1]), .{ .header = 1 });
    try t.kinds(1, &.{ .crystal_caves, .eq8, .twin_delay, .echo, .chorus });
    t.ui.slot_tops[1] = 0;
    try t.pull(slot(1, ids[0]), .{ .header = 0 });
    try t.kinds(1, &.{ .crystal_caves, .twin_delay, .echo, .chorus });
    try t.kinds(0, &.{.eq8});
    try equal(0, s.stripOf(ids[0]));
    t.drag(try t.spot(slot(1, ids[3])), try reach(t, slot(0, ids[0]), false));
    try t.kinds(0, &.{ .twin_delay, .eq8 });
    // And to the master.
    try t.pull(slot(0, ids[0]), .{ .header = 2 });
    try t.kinds(2, &.{.eq8});
    try equal(before + 5, s.patch.cables.items.len);
    try t.click(.{ .power = ids[3] });
    try expect(s.patch.find(ids[3]).?.off.load(.monotonic));
    try t.click(.{ .remove = ids[0] });
    try t.kinds(2, &.{});
    // A double click shows its panel in the rack, where it can be switched on again.
    try t.press(slot(0, ids[3]), 2);
    try expect(t.ui.view == .rack);
    _ = try t.spot(.{ .title = ids[3] });
    t.ui.low = false;
    try t.click(.{ .power = ids[3] });
    try expect(!s.patch.find(ids[3]).?.off.load(.monotonic));
}
test "pads are chosen, played, and get another synth" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.view = .rack;
    t.ui.low = false;
    const m = for (s.patch.modules.items) |m| {
        if (m.kind == .drums) break m;
    } else unreachable;
    rack.reveal(t.ui, s, m.id);
    try t.click(.{ .pad = .{ .id = m.id, .index = 5 } });
    try equal(5, m.chosen);
    try equal(1 << 5, m.poked.load(.monotonic));
    // Once around: every synth, and the empty pad.
    const start = s.patch.onPad(m.id, 5).?.kind;
    var empty: usize = 0;
    const Panel = @import("panel.zig");
    for (0..drums.count + 1) |_| {
        try t.click(.{ .synth = .{ .id = m.id, .by = 1 } });
        const synth = s.patch.onPad(m.id, 5) orelse {
            empty += 1;
            continue;
        };
        // All of its knobs fit into the panel.
        const params = Module.describe(synth.kind).params;
        var cells: [128]Panel.Cell = undefined;
        try expect(Panel.pads.synth + Panel.arrange(null, params[0..Drum.onPad(Module.synthOf(synth.kind).?, params.len)], 2, &cells)[1] * Panel.unit <= Panel.pads.w);
        for (cells[0..1]) |c| if (params[c.index].labels == null) {
            // The step keys and inserts sit between the mixer and the pad synth.
            // Pan to the synth, then bring its selector back for the next click.
            const area = t.ui.areas().main;
            t.ui.wheel(s, area.x + 10, area.y + 20, Panel.pads.synth - Panel.unit, 0);
            _ = try t.spot(.{ .knob = .{ .id = synth.id, .index = c.index } });
            rack.reveal(t.ui, s, m.id);
        };
    }
    try equal(1, empty);
    try equal(start, s.patch.onPad(m.id, 5).?.kind);
}
test "cables are drawn, moved and pulled out with the mouse" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.view = .rack;
    const cables = &t.s.patch.cables;
    const before = cables.items.len;
    // A part from the browser stands in the rack without a cable.
    try t.pull(try t.pick(.{ .kind = .string }), .rack);
    const string = t.s.patch.modules.items[t.s.patch.modules.items.len - 1];
    try equal(.string, string.kind);
    try equal(before, cables.items.len);
    const pitch = Action{ .jack = .{ .id = string.id, .output = false, .index = 0 } };
    const gate = Action{ .jack = .{ .id = string.id, .output = false, .index = 1 } };
    const voices = t.s.patch.modules.items[1];
    try equal(.voices, voices.kind);
    try t.s.connect(.{ .from = voices.id, .output = 0, .to = string.id, .input = 0 });
    try equal(before + 1, cables.items.len);
    rack.reveal(t.ui, t.s, string.id);
    try t.pull(pitch, gate);
    try equal(before + 1, cables.items.len);
    try equal(1, cables.items[before].input);
    // Letting go over nothing takes the cable away.
    try t.pull(gate, .play);
    try equal(before, cables.items.len);
    // Notes do not fit into a pitch jack.
    rack.home(t.ui, t.s);
    try t.pull(.{ .jack = .{ .id = t.s.strip().module.id, .output = true, .index = 0 } }, .{ .jack = .{ .id = voices.id, .output = true, .index = 0 } });
    try equal(before, cables.items.len);
    try expect(t.ui.status.len > 0);
    // Removing a module takes its cables along. The track has no cross.
    t.ui.low = false;
    rack.reveal(t.ui, t.s, voices.id);
    try t.click(.{ .remove = voices.id });
    try expect(cables.items.len < before);
    try t.gone(.{ .remove = t.s.strip().module.id });
}
test "a module moves to where its title is dropped" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.view = .rack;
    t.ui.low = false;
    const voices = t.s.places.items[1].id;
    const from = try t.spot(.{ .title = voices });
    const main = t.ui.areas().main;
    t.drag(.{ from[0], rack.box(t.ui, voices).?.y + 6 }, .{ main.x + 2, main.y + rack.step + 20 });
    rack.place(t.ui, t.s);
    try equal(1, rack.box(t.ui, voices).?.row);
    try equal(main.x + 8, rack.box(t.ui, voices).?.x);
}
test "clips are created and get any length by button and by ruler" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const spot = Session.Spot{ .strip = 0, .scene = 3 };
    try t.click(.{ .cell = spot });
    try expect(s.slot() == null);
    try t.press(.{ .cell = spot }, 2);
    try equal(spot, s.open);
    const c = &s.slot().?.clip;
    try equal(16, c.steps);
    try t.click(.{ .longer = 1 });
    try equal(17, c.steps);
    try t.click(.{ .times = .double });
    try equal(34, c.steps);
    // The handle goes where the mouse is.
    const steps = Ui.clip.span(s);
    const r = Ui.clip.roll(t.ui, s);
    const end = try t.spot(.clip_end);
    t.ui.down(s, end[0], end[1], 1);
    t.ui.move(s, r.x + @divTrunc(7 * r.w, steps), end[1]);
    try equal(7, c.steps);
    t.ui.draw(s);
    t.ui.move(s, r.x + @divTrunc(21 * r.w, steps) + 1, end[1]);
    try equal(21, c.steps);
    t.ui.up(s, 0, 0);
    for (0..12) |_| try t.click(.{ .times = .double });
    try equal(Track.Clip.max_steps, c.steps);
    for (0..12) |_| try t.click(.{ .times = .half });
    try equal(1, c.steps);
    // Copies fill the track. A deleted clip leaves its place empty.
    for (0..Session.scenes - 2) |_| try t.click(.copy);
    try equal(1, s.slot().?.clip.steps);
    try t.click(.copy);
    try expect(t.ui.status.len > 0);
    try t.click(.delete);
    try expect(s.slot() == null);
    // One gesture at a time comes back.
    t.ui.command(s, .undo);
    try equal(1, s.slot().?.clip.steps);
}
pub const Roll = struct {
    t: Test,
    /// Undo puts another one in its place.
    pub fn clip(r: Roll) *Track.Clip {
        return &r.t.s.slot().?.clip;
    }
    /// An empty clip of two bars, and the lane of the bass.
    pub fn init() !Roll {
        const t = try Test.init();
        errdefer t.deinit();
        try t.s.newClip(.{ .strip = 0, .scene = 3 });
        t.s.setLength(32);
        try t.click(.roll);
        try t.click(.{ .lane_of = 1 });
        try t.s.history.mark(t.s);
        return .{ .t = t };
    }
    /// The middle of a key, at a tick.
    fn at(r: Roll, tick: f64, pitch: i32) [2]i32 {
        const ui = r.t.ui;
        ui.draw(r.t.s);
        const a = Ui.notes.shape(ui, r.t.s).field;
        const bottom = a.y + a.h;
        return .{ @divFloor(Ui.clip.scale(ui, r.t.s).x(tick), 2) + 1, bottom - (pitch - ui.roll.low) * Ui.notes.row - Ui.notes.row / 2 - 1 };
    }
    fn press(r: Roll, p: [2]i32, clicks: usize) void {
        for (1..clicks + 1) |n| {
            r.t.ui.down(r.t.s, p[0], p[1], n);
            if (n < clicks) r.t.ui.up(r.t.s, p[0], p[1]);
        }
    }
    fn write(r: Roll, tick: f64, pitch: i32) void {
        const p = r.at(tick, pitch);
        r.press(p, 2);
        r.t.ui.up(r.t.s, p[0], p[1]);
    }
    fn pull(r: Roll, from: [2]i32, to: [2]i32) void {
        r.t.drag(from, to);
    }
    fn expectNotes(r: Roll, want: []const [3]u32) !void {
        errdefer for (r.clip().notes()) |n| std.debug.print("{any}\n", .{n});
        try equal(want.len, r.clip().count);
        for (want, r.clip().notes()) |w, n| try equal(w, [3]u32{ n.start, n.length, n.pitch });
    }
};
test "the piano roll writes, moves, stretches and deletes notes" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const low = ui.roll.low;
    // A double click writes a note, and the mouse goes on with its end.
    const p = r.at(480, low + 4);
    r.press(p, 2);
    try r.expectNotes(&.{.{ 480, 240, @intCast(low + 4) }});
    try equal(1, r.clip().played[0].lane);
    // It sounds while it is held, but it is not recorded.
    const on = s.engine.typed.pop().?;
    try expect(on.on and on.trial and on.pitch == low + 4);
    ui.move(s, r.at(480 + 700, 0)[0], p[1]);
    try r.expectNotes(&.{.{ 480, 960, @intCast(low + 4) }});
    ui.up(s, p[0], p[1]);
    const off = s.engine.typed.pop().?;
    try expect(!off.on and off.pitch == low + 4 and s.engine.typed.pop() == null);
    // Sideways it goes in steps of the grid, and up in keys.
    r.pull(r.at(600, low + 4), r.at(600 + 250, low + 7));
    try r.expectNotes(&.{.{ 720, 960, @intCast(low + 7) }});
    // Not out of the clip on either side.
    r.pull(r.at(800, low + 7), .{ -4000, r.at(0, low + 7)[1] });
    try r.expectNotes(&.{.{ 0, 960, @intCast(low + 7) }});
    r.pull(r.at(100, low + 7), .{ 9000, r.at(0, low + 7)[1] });
    try equal(31 * 240, r.clip().played[0].start);
    r.pull(r.at(31 * 240 + 100, low + 7), r.at(100, low + 7));
    try r.expectNotes(&.{.{ 0, 960, @intCast(low + 7) }});
    // Its end alone.
    try t.click(.next_step);
    r.pull(r.at(955, low + 7), r.at(955 - 500, low + 7));
    try r.expectNotes(&.{.{ 0, 480, @intCast(low + 7) }});
    for (1..Ui.notes.step_count) |_| try t.click(.next_step);
    // Two more. The one that lies where a note is dropped goes.
    r.write(960, low + 7);
    r.write(1920, low + 7);
    r.pull(r.at(960 + 100, low + 7), r.at(1920 + 100, low + 7));
    try r.expectNotes(&.{ .{ 0, 480, @intCast(low + 7) }, .{ 1920, 240, @intCast(low + 7) } });
    ui.command(s, .undo);
    try equal(3, r.clip().count);
    ui.command(s, .redo);
    try equal(2, r.clip().count);
    // A frame around notes marks them, and so does a click with Shift.
    r.pull(r.at(2, low + 9), r.at(2400, low + 5));
    try expect(r.clip().played[0].marked and r.clip().played[1].marked);
    r.press(r.at(4000, low + 2), 1);
    ui.up(s, 0, 0);
    try expect(!Ui.notes.any(s));
    ui.fine = true;
    for ([_]f64{ 100, 1920 + 100 }) |x| {
        r.press(r.at(x, low + 7), 1);
        ui.up(s, 0, 0);
    }
    ui.fine = false;
    try expect(r.clip().played[0].marked and r.clip().played[1].marked);
    // The arrows move both, or none if one of them cannot.
    try expect(ui.key(s, 0xf703, .{}));
    try expect(ui.key(s, 0xf700, .{ .shift = true }));
    try r.expectNotes(&.{ .{ 240, 480, @intCast(low + 19) }, .{ 2160, 240, @intCast(low + 19) } });
    for (0..20) |_| _ = ui.key(s, 0xf701, .{ .shift = true });
    try expect(r.clip().played[0].pitch < 12);
    for (0..20) |_| _ = ui.key(s, 0xf702, .{});
    try equal(0, r.clip().played[0].start);
    try equal(1920, r.clip().played[1].start);
    // Once more, right behind them.
    ui.command(s, .duplicate);
    try equal(4, r.clip().count);
    try equal(2160, r.clip().played[2].start);
    try expect(r.clip().played[2].marked and !r.clip().played[0].marked);
    try expect(ui.key(s, 0x7f, .{}));
    try equal(2, r.clip().count);
    // Nothing is marked now, so Delete does nothing. The clip stays.
    try expect(ui.key(s, 0x7f, .{}));
    try equal(2, r.clip().count);
    // A double click takes a note away.
    const pitch: i32 = r.clip().played[0].pitch;
    ui.roll.low = pitch;
    r.write(100, pitch);
    try equal(1, r.clip().count);
    try expect(ui.key(s, 0x1b, .{}));
    try equal(.clip, std.meta.activeTag(ui.focus));
}
test "notes are copied with Option and by the menu, also to another lane" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const low = ui.roll.low;
    const a: u32 = @intCast(low + 3);
    r.write(0, low + 3);
    ui.twin = true;
    r.pull(r.at(100, low + 3), r.at(1060, low + 5));
    ui.twin = false;
    try r.expectNotes(&.{ .{ 0, 240, a }, .{ 960, 240, a + 2 } });
    ui.command(s, .all);
    ui.command(s, .copy);
    ui.command(s, .cut);
    try equal(0, r.clip().count);
    // They go to where the mouse was last.
    try t.click(.{ .lane_of = 2 });
    r.press(r.at(500, ui.roll.low + 1), 1);
    ui.up(s, 0, 0);
    ui.command(s, .paste);
    try r.expectNotes(&.{ .{ 480, 240, a }, .{ 1440, 240, a + 2 } });
    for (r.clip().notes()) |n| try expect(n.lane == 2 and n.marked);
    // What is on another lane stays as it is.
    try t.click(.{ .lane_of = 1 });
    ui.command(s, .all);
    ui.command(s, .delete);
    try equal(2, r.clip().count);
    // How hard they are hit.
    try t.click(.{ .lane_of = 2 });
    ui.command(s, .all);
    ui.roll.low = @intCast(a);
    const v = try t.spot(.{ .velocity = 0 });
    t.drag(v, .{ v[0], v[1] - 200 });
    for (r.clip().notes()) |n| try equal(127, n.velocity);
    t.drag(v, .{ v[0], v[1] + 200 });
    for (r.clip().notes()) |n| try equal(1, n.velocity);
    // The keys at the side sound.
    while (s.engine.typed.pop()) |_| {}
    const key = try t.spot(.piano);
    ui.down(s, key[0], key[1], 1);
    ui.move(s, key[0], key[1] - Ui.notes.row);
    ui.up(s, key[0], key[1]);
    for ([_]bool{ true, false, true, false }) |on| try equal(on, s.engine.typed.pop().?.on);
    // A clip that is full takes no more.
    r.clip().count = 0;
    while (r.clip().add(.{ .start = 0, .length = 20, .lane = 2, .pitch = 5, .velocity = 9 })) {}
    r.write(960, ui.roll.low + 2);
    try equal(Track.Clip.max_played, r.clip().count);
    try expect(ui.status.len > 0);
    ui.twin = true;
    ui.command(s, .all);
    ui.roll.low = 0;
    r.pull(r.at(20, 5), r.at(700, 6));
    try equal(Track.Clip.max_played, r.clip().count);
    ui.command(s, .paste);
    try equal(Track.Clip.max_played, r.clip().count);
}
test "what the sequencer plays becomes notes that sound the same" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const Event = struct { u64, bool, u4, u7, u7 };
    var heard: [2]std.ArrayList(Event) = @splat(.empty);
    defer for (&heard) |*h| h.deinit(std.testing.allocator);
    const c = &s.slot().?.clip;
    const long: usize = @intFromFloat(@as(f64, @floatFromInt(c.length())) / 960 * 60 / s.engine.tempo.load(.monotonic) * 48000);
    for (&heard, 0..) |*h, k| {
        if (k == 1) {
            const before = t.ui.work.sequence(c, 0).len;
            try t.click(.roll);
            try t.click(.freeze);
            try expect(!c.sequencer);
            try equal(before, c.count);
            try t.gone(.freeze);
        }
        s.engine.playing.store(false, .release);
        t.render(4);
        s.launch(s.open);
        var buf: [64]Pair = undefined;
        for (0..long / 64) |b| {
            s.engine.render(&buf);
            const n = &s.strip().module.out[Track.all].notes;
            for (n.items[0..n.count]) |e| try h.append(std.testing.allocator, .{ b * 64 + e.frame, e.on, e.lane, e.pitch, e.velocity });
        }
        std.mem.sort(Event, h.items, {}, struct {
            fn before(_: void, a: Event, b: Event) bool {
                if (a[0] != b[0]) return a[0] < b[0];
                if (a[1] != b[1]) return b[1];
                return if (a[2] != b[2]) a[2] < b[2] else a[3] < b[3];
            }
        }.before);
    }
    try expect(heard[0].items.len > 40);
    try equal(heard[0].items.len, heard[1].items.len);
    // A frame more or less comes from rounding.
    for (heard[0].items, heard[1].items) |a, b| {
        try expect(@max(a[0], b[0]) - @min(a[0], b[0]) <= 1);
        try equal(a[1], b[1]);
    }
}
test "the clip view zooms around the mouse and scrolls" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const a = Ui.clip.roll(ui, s);
    const x = a.x + @divTrunc(a.w, 3);
    const tick = Ui.clip.scale(ui, s).tickAt(x);
    ui.zoom(s, x, a.y + 20, 3);
    ui.draw(s);
    try std.testing.expectApproxEqAbs(tick, Ui.clip.scale(ui, s).tickAt(x), 0.01);
    try std.testing.expectApproxEqAbs(3, ui.sight.zoom, 0.01);
    // Sideways it follows the wheel, up to both ends.
    ui.wheel(s, x, a.y + 20, 50, 0);
    try std.testing.expectApproxEqAbs(tick, Ui.clip.scale(ui, s).tickAt(x - 50), 0.01);
    ui.wheel(s, x, a.y + 20, -90000, 0);
    try std.testing.expectApproxEqAbs(0, Ui.clip.scale(ui, s).tickAt(a.x), 0.01);
    ui.wheel(s, x, a.y + 20, 90000, 0);
    try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(Ui.clip.span(s) * 240)), Ui.clip.scale(ui, s).tickAt(a.x + a.w), 0.01);
    // Up and down the keys.
    const low = ui.roll.low;
    ui.wheel(s, x, a.y + 20, 0, -3 * Ui.notes.row);
    try equal(low + 3, ui.roll.low);
    ui.wheel(s, x, a.y + 20, 0, 90000);
    try equal(0, ui.roll.low);
    // The ruler does both.
    ui.zoom(s, x, a.y + 20, 0);
    const p = try t.spot(.ruler);
    const held = Ui.clip.scale(ui, s).tickAt(p[0]);
    ui.down(s, p[0], p[1], 1);
    ui.move(s, p[0], p[1] + 60);
    ui.move(s, p[0] - 100, p[1] + 60);
    try std.testing.expectApproxEqAbs(std.math.e, ui.sight.zoom, 0.01);
    try std.testing.expectApproxEqAbs(held, Ui.clip.scale(ui, s).tickAt(p[0] - 100), 0.01);
    ui.up(s, 0, 0);
    try t.press(.ruler, 2);
    try equal(1, ui.sight.zoom);
    // Another clip is seen whole.
    ui.zoom(s, x, a.y + 20, 2);
    try t.click(.{ .cell = .{ .strip = 0, .scene = 0 } });
    ui.draw(s);
    try equal(1, ui.sight.zoom);
    // A double click on a lane opens the roll there.
    try t.click(.roll);
    try expect(!ui.roll.on);
    try t.press(.{ .notes_of = 3 }, 2);
    try expect(ui.roll.on and s.lane() == 3);
    // A drum rack says what is on its keys.
    const rack_track = try s.addStrip(.drums);
    ui.command(s, .new_clip);
    _ = rack_track;
    ui.draw(s);
}
test "clips are copied with Option, cut and pasted" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const a = Session.Spot{ .strip = 0, .scene = 0 };
    const b = Session.Spot{ .strip = 0, .scene = 4 };
    ui.twin = true;
    try t.pull(.{ .cell = a }, .{ .cell = b });
    ui.twin = false;
    try expect(s.at(a) != null and s.at(b) != null and s.at(a).?.id() != s.at(b).?.id());
    // Paste takes the place of what is there, and playback hears it.
    s.at(a).?.body.notes.seed = 77;
    try t.click(.{ .cell = a });
    ui.command(s, .cut);
    try expect(s.at(a) == null);
    try t.click(.{ .launch = b });
    try t.click(.{ .cell = b });
    const old = s.at(b).?.id();
    ui.command(s, .paste);
    try expect(s.at(b) != null);
    try equal(b, s.open);
    try equal(77, s.at(b).?.body.notes.seed);
    try expect(s.at(b).?.id() != old);
    t.render(200);
    try equal(.plays, grid.look(s, b));
    // An audio track wants a sound, and a MIDI track notes.
    const i = try s.addTrack(.audio);
    const c = Session.Spot{ .strip = i, .scene = 0 };
    s.show(c);
    ui.command(s, .paste);
    try expect(ui.status.len > 0 and s.at(c) == null);
    const frames = try std.testing.allocator.alloc(Pair, 1000);
    @memset(frames, @splat(0.5));
    try s.addSound(c, try .init(std.testing.allocator, "a", 48000, frames));
    ui.focus = .clip;
    ui.command(s, .copy);
    // The clip, its copy, and what can be taken back.
    try expect(s.sound().?.comp.first().?.refs >= 3);
    s.show(a);
    ui.command(s, .paste);
    try expect(ui.status.len > 0 and s.at(a) == null);
    s.show(.{ .strip = i, .scene = 1 });
    ui.command(s, .paste);
    try expect(s.sound() != null);
    ui.focus = .track;
    ui.command(s, .copy);
    try expect(ui.status.len > 0);
}
test "the grid launches clips and scenes, moves clips and mixes tracks" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const here = Session.Spot{ .strip = 1, .scene = 2 };
    try t.click(.{ .add_track = .midi });
    try equal(2, s.strips.items.len);
    try t.press(.{ .cell = here }, 2);
    try t.click(.{ .launch = here });
    try equal(2, s.strips.items[1].launched);
    try expect(s.engine.playing.load(.monotonic));
    // The empty place on the first track stops it.
    try t.click(.{ .scene = 2 });
    try expect(s.strips.items[0].launched == null);
    try t.click(.{ .scene = 0 });
    try equal(0, s.strips.items[0].launched);
    try expect(s.strips.items[1].launched == null);
    const to = Session.Spot{ .strip = 0, .scene = 5 };
    try t.pull(.{ .cell = here }, .{ .cell = to });
    try expect(s.at(here) == null and s.at(to) != null);
    try equal(to, s.open);
    const first = s.strips.items[0].channel;
    const second = s.strips.items[1].channel;
    try t.click(.{ .choice = .{ .setting = .{ .id = second.id, .index = 3 }, .by = 1 } });
    try equal(1, first.get(4));
    try equal(0, second.get(4));
    // A fader goes all the way, and back with a double click.
    const at = try t.spot(.{ .fader = first.id });
    t.drag(at, .{ at[0], at[1] - 600 });
    try equal(125, first.get(0));
    t.drag(at, .{ at[0] + 600, at[1] + 600 });
    try equal(0, first.get(0));
    try t.press(.{ .fader = first.id }, 2);
    try equal(100, first.get(0));
    // The heads of the tracks change places.
    const a = s.strips.items[0].module;
    try t.pull(.{ .header = 0 }, .{ .header = 1 });
    try equal(a, s.strips.items[1].module);
    try t.pull(.{ .header = 1 }, .{ .header = 0 });
    try equal(a, s.strips.items[0].module);
    // A track takes its solo along.
    t.ui.select(s, 1);
    try t.click(.{ .remove_track = 1 });
    try equal(1, s.strips.items.len);
    try equal(0, first.get(4));
    try t.gone(.{ .remove_track = 0 });
    for (1..Session.max_strips) |_| t.ui.command(s, .midi_track);
    try equal(Session.max_strips, s.strips.items.len);
    t.ui.command(s, .midi_track);
    try expect(t.ui.status.len > 0);
    // The last one is in sight, in the grid and in the rack.
    _ = try t.spot(.{ .header = Session.max_strips - 1 });
    try t.click(.{ .view = .rack });
    t.ui.draw(s);
    try expect(t.ui.scroll_y > 0);
    _ = try t.spot(.{ .title = s.strip().module.id });
}
test "returns get a knob on every track and a chain of their own" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const m = s.strips.items[0].channel;
    try t.gone(.{ .knob = .{ .id = m.id, .index = Module.first_send } });
    try t.click(.{ .add_track = .back });
    try t.click(.{ .add_track = .back });
    try equal(3, s.strips.items.len);
    for (0..2) |k| {
        const at = try t.spot(.{ .knob = .{ .id = m.id, .index = Module.first_send + k } });
        t.drag(at, .{ at[0], at[1] - 900 });
        try equal(100, m.get(Module.first_send + k));
    }
    try t.pull(try t.pick(.{ .kind = .reverb }), .{ .header = 2 });
    try t.kinds(2, &.{.reverb});
    // A return has no clips, and stays behind the tracks.
    t.ui.view = .grid;
    try t.gone(.{ .cell = .{ .strip = 1, .scene = 0 } });
    try t.click(.{ .add_track = .audio });
    try equal(1, s.open.strip);
    try equal(.back, s.strips.items[2].sort());
    try t.pull(.{ .header = 2 }, .{ .header = 0 });
    try equal(.midi, s.strips.items[0].sort());
    t.ui.tab = .clip;
    t.ui.select(s, 3);
    t.ui.draw(s);
    for (2..Module.sends) |_| t.ui.command(s, .return_track);
    try equal(Module.sends + 2, s.strips.items.len);
    t.ui.command(s, .return_track);
    try expect(t.ui.status.len > 0);
}
test "desktop grid and Mix tab share the send bank and leave the four VCAs in place" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const m = s.strip().channel;
    for (0..Module.sends) |_| _ = try s.addTrack(.back);
    s.pick(0);
    t.ui.screen.resize(1000, 640);
    t.ui.view = .grid;
    t.ui.low = false;
    const a = Action{ .knob = .{ .id = m.id, .index = Module.first_send } };
    const p = Action{ .knob = .{ .id = m.id, .index = Module.Strip.sendIndex(15) } };
    _ = try t.spot(a);
    try t.gone(p);
    try t.click(.{ .mix = .{ .send_bank = 3 } });
    try t.gone(a);
    const point = try t.spot(p);
    t.drag(point, .{ point[0], point[1] - 900 });
    try equal(100, m.get(p.knob.index));
    try equal(0, m.get(a.knob.index));
    t.ui.view = .timeline;
    t.ui.low = true;
    t.ui.tab = .mix;
    _ = try t.spot(p);
    const tap = Module.Strip.tapIndex(15);
    try t.click(.{ .choice = .{ .setting = .{ .id = m.id, .index = tap }, .by = 1 } });
    try equal(1, m.get(tap));
    const vca = Action{ .knob = .{ .id = s.out.id, .index = 4 } };
    const pin = try t.spot(vca);
    try t.click(.{ .mix = .{ .send_bank = 0 } });
    try equal(pin, try t.spot(vca));
    try t.gone(p);
    _ = try t.spot(a);
}
test "a sound clip is turned, cut and moved" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.audio);
    // An empty place asks for a sound.
    const spot = Session.Spot{ .strip = i, .scene = 1 };
    try t.press(.{ .cell = spot }, 2);
    try equal(spot, t.ui.wants.?.sound);
    t.ui.tab = .clip;
    t.ui.draw(s);
    const frames = try std.testing.allocator.alloc(Pair, 48000 * 4);
    for (frames, 0..) |*x, k| x.* = @splat(@sin(@as(f32, @floatFromInt(k)) * 0.05) * @as(f32, if (k % 24000 < 3000) 0.8 else 0));
    try s.addSound(spot, try .init(std.testing.allocator, "Loop 120bpm.wav", 48000, frames));
    const c = s.sound().?;
    try equal(12000, c.comp.open().tempo);
    try equal(.beats, c.warp);
    var version = c.version;
    try t.click(.{ .warp = 1 });
    try equal(.tones, c.warp);
    try t.click(.{ .turn_clip = .reverse });
    try t.click(.{ .turn_clip = .loop });
    try expect(c.reverse and !c.loop);
    try t.click(.{ .tempo_times = .half });
    try equal(6000, c.comp.open().tempo);
    try t.click(.{ .tempo_times = .double });
    // Playback has to notice each of these.
    try equal(version + 5, c.version);
    version = c.version;
    for (std.enums.values(Ui.clip.Handle)) |h| {
        // This one is about several takes, and the last three stand behind FX.
        if (h == .fade) continue;
        if (h == .chop) try t.click(.clip_effects);
        const p = Ui.clip.handles.getPtrConst(h);
        const at = try t.spot(.{ .clip_knob = h });
        t.drag(at, .{ at[0], at[1] - 900 });
        try equal(p.max, Ui.clip.valueOf(c, h));
        t.drag(at, .{ at[0], at[1] + 900 });
        try equal(p.min, Ui.clip.valueOf(c, h));
        try t.press(.{ .clip_knob = h }, 2);
        try equal(p.initial, Ui.clip.valueOf(c, h));
    }
    try t.click(.clip_effects);
    try expect(c.version > version);
    // The sound slides under the clip, but not past its ends.
    try t.click(.{ .turn_clip = .reverse });
    const at = try t.spot(.wave);
    t.drag(at, .{ at[0] - 40, at[1] });
    try expect(c.comp.open().from > 0);
    t.drag(at, .{ at[0] + 5000, at[1] });
    try equal(0, c.comp.open().from);
    t.drag(at, .{ at[0] - 90000, at[1] });
    try equal(48000 * 4 - 1, c.comp.open().from);
    t.ui.draw(s);
    c.comp.takes[0].from = 0;
    s.setLength(3);
    try t.click(.fill_clip);
    // Four seconds at 120 are two bars.
    try equal(32, c.steps);
    // It plays, and shows where it is.
    try t.click(.{ .launch = spot });
    t.render(20);
    try equal(.plays, grid.look(s, spot));
    t.ui.draw(s);
    // A file that is gone leaves its name.
    try s.addSound(spot, try .missing(std.testing.allocator, "/not/there.wav"));
    t.ui.draw(s);
    // A MIDI track does not take it.
    try t.pull(.{ .cell = spot }, .{ .cell = .{ .strip = 0, .scene = 7 } });
    try expect(s.at(spot) != null and t.ui.status.len > 0);
}
test "SPEC shows a clip as a spectrogram, which is only worked out again when it changes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const spot = Session.Spot{ .strip = try s.addTrack(.audio), .scene = 0 };
    const frames = try std.testing.allocator.alloc(Pair, 48000 * 2);
    // A rising tone with a click on every beat.
    var turn: f32 = 0;
    for (frames, 0..) |*x, k| {
        turn += 2 * std.math.pi * (200 + 3000 * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(frames.len))) / 48000;
        x.* = @splat(if (k % 24000 == 12000) 0.9 else 0.4 * @sin(turn));
    }
    try s.addSound(spot, try .init(std.testing.allocator, "Sweep.wav", 48000, frames));
    t.ui.tab = .clip;
    try expect(!t.ui.spectra.on);
    try t.click(.spectrogram);
    t.ui.draw(s);
    try equal(1, t.ui.spectra.turn);
    t.ui.draw(s);
    try equal(1, t.ui.spectra.turn);
    s.sound().?.gain += 6;
    t.ui.draw(s);
    try equal(2, t.ui.spectra.turn);
    // It is a way to look, so the song stays as it was.
    try t.click(.spectrogram);
    try expect(!t.ui.spectra.on);
}
test "normalize sets the gain from what the clip plays, and from nothing else" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const spot = Session.Spot{ .strip = try s.addTrack(.audio), .scene = 0 };
    const frames = try std.testing.allocator.alloc(Pair, 48000 * 4);
    @memset(frames, @splat(0));
    // A quarter of full scale on one side, and something far louder after the first bar.
    frames[48000 - 7] = .{ 0.01, -0.25 };
    frames[48000 * 3] = @splat(1.6);
    try s.addSound(spot, try .init(std.testing.allocator, "Quiet.wav", 48000, frames));
    t.ui.tab = .clip;
    const c = s.sound().?;
    c.warp = .off;
    s.setLength(16);
    try s.history.mark(s);
    try t.click(.normalize_clip);
    try equal(12, c.gain);
    t.ui.command(s, .undo);
    try equal(0, s.sound().?.gain);
    // The loud place is over full scale, which the outline does not know.
    s.setLength(32);
    t.ui.command(s, .normalize);
    try equal(-5, s.sound().?.gain);
    // It counts from the sound, so asking again changes nothing.
    t.ui.command(s, .normalize);
    try equal(-5, s.sound().?.gain);
    // Silence and a clip without a sound say so.
    s.sound().?.comp.takes[0].muted = true;
    t.ui.status = "";
    t.ui.command(s, .normalize);
    try equal(-5, s.sound().?.gain);
    try expect(t.ui.status.len > 0);
    s.show(.{ .strip = 0, .scene = 0 });
    t.ui.command(s, .normalize);
    try expect(t.ui.status.len > 0);
}
test "a track listens to the audio input, and says what is in the way" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const Fake = Input.Fake;
    Fake.reset();
    Fake.permission = .refused;
    const x = try Input.create(std.testing.allocator, 48000);
    defer x.destroy(std.testing.allocator);
    x.system = Fake.system;
    t.ui.input = x;
    s.engine.inlet = &x.inlet;
    defer s.engine.inlet = null;
    // Longer than from one look at the system to the next.
    const wait = struct {
        fn f(q: Test) void {
            for (0..40) |_| _ = q.ui.tick(q.s);
        }
    }.f;
    wait(t);
    try equal(6, s.inputs);
    const i = try s.addTrack(.audio);
    t.ui.select(s, i);
    t.ui.tab = .devices;
    wait(t);
    try expect(x.state == .off and t.ui.status.len == 0);
    // A bigger problem than loudspeakers that howl.
    const further = Action{ .source = .{ .strip = i, .by = 1 } };
    try t.click(further);
    try equal(Recorder.Source{ .input = 0 }, Recorder.source(s, i));
    try expect(t.ui.tick(s) and x.state == .refused);
    try same(x.text(), t.ui.status);
    // It is said again to who wants to record.
    const spot = Session.Spot{ .strip = i, .scene = 2 };
    try t.click(.{ .arm = i });
    try t.click(.{ .cell = spot });
    try equal(0, t.ui.status.len);
    try t.click(.{ .launch = spot });
    try expect(s.at(spot) == null);
    try same(x.text(), t.ui.status);
    // It is allowed after all, and then only takes a moment.
    Fake.permission = .given;
    wait(t);
    try expect(x.state == .starting and t.ui.status.len == 0);
    try t.click(.{ .launch = spot });
    try expect(s.at(spot) == null and t.ui.status.len > 0);
    // What was said about the loudspeakers stays.
    try t.click(.{ .source = .{ .strip = i, .by = -1 } });
    wait(t);
    try expect(x.state == .off and Fake.stops == 1);
    try t.click(further);
    const hint = t.ui.status;
    try expect(hint.len > 0 and t.ui.tick(s) and x.state == .starting);
    try same(hint, t.ui.status);
    // Without the device there is nothing to choose from.
    Fake.there = null;
    wait(t);
    try equal(0, s.inputs);
    try same(x.text(), t.ui.status);
}
test "a lane can be left out of the sequence" {
    const t = try Test.init();
    defer t.deinit();
    const c = &t.s.slot().?.clip;
    const before = t.ui.work.sequence(c, 0).len;
    try t.click(.{ .voice = 3 });
    const after = t.ui.work.sequence(c, 0);
    try expect(after.len > 0 and after.len < before);
    for (after) |n| try expect(n.lane != 3);
    try t.click(.{ .voice = 3 });
    try equal(before, t.ui.work.sequence(c, 0).len);
}
test "keys and buttons play, record, move around and change the style" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.play);
    try expect(s.engine.playing.load(.monotonic));
    try expect(t.ui.key(s, ' ', .{}));
    try expect(!s.engine.playing.load(.monotonic));
    try t.click(.record);
    try expect(s.recording() and s.engine.playing.load(.monotonic));
    try t.click(.play);
    try expect(!s.recording());
    for (0..Track.lanes) |_| try t.click(.lane);
    try equal(0, s.lane());
    // Every style draws, and going once around the list returns to the start.
    const first = s.slot().?.style;
    for (1..std.enums.values(chrono.Flavor.Id).len) |_| {
        try expect(t.ui.key(s, ']', .{}));
        try expect(s.slot().?.style != .free);
        t.ui.draw(s);
    }
    try equal(first, s.slot().?.style);
    // The arrows walk over the grid and stop at its edges.
    _ = try s.addTrack(.audio);
    try s.addStrip(.drums);
    for (0..30) |_| try expect(t.ui.key(s, 0xf701, .{}));
    for (0..5) |_| try expect(t.ui.key(s, 0xf702, .{}));
    try equal(Session.Spot{ .strip = 0, .scene = Session.scenes - 1 }, s.open);
    _ = try t.spot(.{ .cell = s.open });
    try expect(t.ui.key(s, 0xf703, .{}));
    try expect(t.ui.key(s, 0xf700, .{}));
    try equal(Session.Spot{ .strip = 1, .scene = Session.scenes - 2 }, s.open);
    // Tab turns the page, and with Shift what is below it. From the rack it leads back
    // to where somebody came from.
    try expect(t.ui.key(s, '\t', .{}));
    try expect(t.ui.view == .timeline and s.time.front);
    const tab = t.ui.tab;
    try expect(t.ui.key(s, 0x19, .{ .shift = true }));
    try expect(t.ui.tab != tab and t.ui.view == .timeline);
    t.ui.command(s, .rack);
    try expect(t.ui.view == .rack);
    try expect(t.ui.key(s, '\t', .{}));
    try expect(t.ui.view == .timeline);
    try expect(t.ui.key(s, '\t', .{}));
    try expect(t.ui.view == .grid and !s.time.front);
    try expect(!t.ui.key(s, 'q', .{}));
}
test "the computer's keys play the open track" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try expect(!t.ui.key(s, 'h', .{}) and s.engine.typed.pop() == null);
    try t.click(.keyboard);
    const notes = struct {
        fn f(x: Test) usize {
            // One block, for the jack only has the notes of the last one.
            var buf: [64]Pair = undefined;
            x.s.engine.render(&buf);
            return x.s.strip().module.out[0].notes.slice().len;
        }
    }.f;
    _ = notes(t);
    try expect(t.ui.key(s, 'a', .{}));
    try expect(t.ui.key(s, 'a', .{}));
    try equal(1, notes(t));
    try expect(t.ui.key(s, 'x', .{}));
    try expect(t.ui.key(s, 'v', .{}));
    try expect(t.ui.key(s, 'W', .{}));
    var buf: [64]Pair = undefined;
    s.engine.render(&buf);
    const heard = s.strip().module.out[0].notes.slice();
    try equal(1, heard.len);
    try equal(12 * 6 + 1, heard[0].pitch);
    try equal(120, heard[0].velocity);
    // The one that was held before the octave changed ends as it began.
    t.ui.release(s, 'a');
    s.engine.render(&buf);
    try equal(60, s.strip().module.out[0].notes.slice()[0].pitch);
    try expect(!s.strip().module.out[0].notes.slice()[0].on);
    t.ui.letGo(s);
    s.engine.render(&buf);
    try expect(!s.strip().module.out[0].notes.slice()[0].on);
    // Other keys still do what they do.
    try expect(t.ui.key(s, ' ', .{}));
    try expect(s.engine.playing.load(.monotonic));
}
test "tracks and clips get names, and Escape keeps the old one" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var buf: [104]u8 = undefined;
    try t.click(.{ .header = 0 });
    t.ui.command(s, .rename);
    t.type_("Mx\x7fy bass r");
    t.ui.draw(s);
    try expect(t.ui.key(s, '\r', .{}));
    try same("My bass r", s.title(0, &buf));
    try expect(!s.recording());
    t.ui.command(s, .rename);
    t.type_("nothing");
    try expect(t.ui.key(s, 0x1b, .{}));
    try same("My bass r", s.title(0, &buf));
    // A clip, whose name a click elsewhere confirms.
    try t.click(.{ .cell = .{ .strip = 0, .scene = 0 } });
    t.ui.command(s, .rename);
    t.type_("Verse");
    _ = t.ui.key(s, 0xe4, .{ .text = "ä" });
    _ = t.ui.key(s, 0x7f, .{});
    try t.click(.{ .header = 1 });
    try same("Verse", s.at(.{ .strip = 0, .scene = 0 }).?.name.text());
    // Both come back.
    t.ui.command(s, .undo);
    t.ui.command(s, .undo);
    try same("", s.at(.{ .strip = 0, .scene = 0 }).?.name.text());
}
test "delete and duplicate are about what was clicked last" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .cell = .{ .strip = 0, .scene = 0 } });
    t.ui.command(s, .duplicate);
    try expect(s.at(.{ .strip = 0, .scene = 1 }) != null);
    try expect(t.ui.key(s, 0x7f, .{}));
    try expect(s.at(.{ .strip = 0, .scene = 1 }) == null);
    try t.click(.{ .header = 0 });
    t.ui.command(s, .duplicate);
    try equal(2, s.strips.items.len);
    try expect(s.at(.{ .strip = 1, .scene = 0 }) != null);
    _ = try s.load(1, .{ .kind = .echo }, null);
    var room: [Session.longest]u32 = undefined;
    const echo = s.patch.find(s.chain(1, &room)[0]).?;
    echo.set(1, 7);
    try t.click(.{ .slot = .{ .strip = 1, .id = echo.id } });
    t.ui.command(s, .duplicate);
    try t.kinds(1, &.{ .echo, .echo });
    try equal(echo.get(1), s.patch.find(s.chain(1, &room)[1]).?.get(1));
    t.ui.command(s, .delete);
    try t.kinds(1, &.{.echo});
    try equal(echo.id, s.chain(1, &room)[0]);
    try t.click(.{ .header = 1 });
    t.ui.command(s, .delete);
    try equal(1, s.strips.items.len);
    t.ui.command(s, .delete);
    try expect(t.ui.status.len > 0);
    // All of it can be taken back and done again.
    const now = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(now);
    for (0..4) |_| t.ui.command(s, .undo);
    try expect(s.strips.items.len > 1);
    for (0..4) |_| t.ui.command(s, .redo);
    const again = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(again);
    try same(now, again);
}
test "the window takes any size, and its parts can be put away" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    for (0..4) |_| try s.addStrip(.synth);
    for (0..2) |_| _ = try s.addTrack(.back);
    for ([_][2]i32{ .{ Screen.least.w, Screen.least.h }, .{ 1360, 820 }, .{ 2560, 1440 }, .{ Screen.most.w, Screen.most.h }, .{ 1000, 2000 }, .{ 3000, 640 } }) |size| {
        t.ui.screen.resize(size[0], size[1]);
        for (std.enums.values(Ui.View)) |view| for (std.enums.values(Ui.Tab)) |tab| for (0..if (tab == .clip) 12 else 4) |k| {
            t.ui.view = view;
            t.ui.tab = tab;
            t.ui.roll.on = k & 4 != 0;
            t.ui.auto.on = k & 8 != 0;
            t.ui.side = k & 1 == 0;
            t.ui.low = k & 2 == 0;
            t.ui.draw(s);
            try expect(t.ui.count < t.ui.hits.len);
            for (t.ui.hits[0..t.ui.count]) |*h| try expect(h.at.x >= 0 and h.at.y >= 0 and h.at.x + h.at.w <= size[0] and h.at.y + h.at.h <= size[1]);
        };
    }
    // Resize a real Studio panel regardless of which view was enumerated last.
    t.ui.screen.resize(1360, 820);
    t.ui.visit(s, .grid);
    t.ui.side = true;
    t.ui.low = true;
    try t.click(.{ .workspace = .controls });
    try t.gone(.split);
    try t.click(.{ .workspace = .studio });
    try expect(t.ui.view == .grid and t.ui.side and t.ui.low);
    // The lower part grows with its edge, but not over everything.
    const p = try t.spot(.split);
    const before = t.ui.areas().detail.h;
    t.drag(p, .{ p[0], p[1] - 50 });
    try equal(before + 50, t.ui.areas().detail.h);
    const q = try t.spot(.split);
    t.drag(q, .{ q[0], 0 });
    try expect(t.ui.areas().main.h >= 180);
    try t.click(.show_browser);
    try t.click(.show_detail);
    try expect(!t.ui.side and !t.ui.low);
}
test "whatever is clicked, dragged and typed, the project stays whole" {
    try gestures(101);
}
test "whatever is clicked, dragged and typed, from a second start" {
    try gestures(102);
}
test "whatever is clicked, dragged and typed, from a third start" {
    try gestures(103);
}
test "whatever is clicked, dragged and typed, from a fourth start" {
    try gestures(104);
}
fn gestures(seed: u64) !void {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    // With two devices, on which somebody plays and turns knobs all the time.
    const desk = try Desk.init(t);
    defer desk.deinit();
    t.ui.browser.open = .full;
    t.ui.browser.open.remove(.plugins);
    t.ui.browser.hear = false;
    // Every second time there is a group from the beginning.
    if (seed % 2 == 0) {
        for ([_]Session.Kind{ .midi, .audio, .back }) |kind| _ = try s.addTrack(kind);
        _ = try Session.Groups.gather(s, Session.bit(1) | Session.bit(2));
    }
    // And every third time a frozen track.
    if (seed % 3 == 0) try @import("freeze_tests.zig").cool(t, 0);
    var n: usize = 0;
    while (n < 600) : (n += 1) {
        t.ui.draw(s);
        t.ui.wants = null;
        t.ui.asked = null;
        // Each kind of place gets its turn, for the browser has most of them.
        const wanted = r.uintLessThan(usize, std.enums.values(std.meta.Tag(Action)).len);
        var first: usize = 0;
        while (first < t.ui.count and @backingInt(t.ui.hits[first].action) != wanted) first += 1;
        const at = if (first == t.ui.count) t.ui.hits[r.uintLessThan(usize, t.ui.count)].at else blk: {
            const from = r.intRangeLessThan(usize, first, t.ui.count);
            break :blk for (t.ui.hits[from..t.ui.count]) |*h| {
                if (@backingInt(h.action) == wanted) break h.at;
            } else t.ui.hits[first].at;
        };
        const p = [2]i32{ at.x + r.uintLessThan(u31, @intCast(at.w)), at.y + r.uintLessThan(u31, @intCast(at.h)) };
        const over = t.ui.over(p[0], p[1]).?.action;
        // The plugins of this computer are not what is tested here.
        if (over == .fold and std.meta.eql(over.fold, .{ .shelf = .plugins })) continue;
        t.ui.fine = r.uintLessThan(usize, 6) == 0;
        t.ui.twin = r.uintLessThan(usize, 6) == 0;
        switch (r.uintLessThan(usize, 10)) {
            0...4 => for (1..1 + r.intRangeAtMost(usize, 1, 2)) |k| {
                t.ui.down(s, p[0], p[1], k);
                t.ui.up(s, p[0], p[1]);
            },
            5...7 => {
                const to = t.ui.hits[r.uintLessThan(usize, t.ui.count)].at;
                t.drag(p, .{ to.x + @divTrunc(to.w, 2), to.y + @divTrunc(to.h, 2) });
            },
            8 => {
                const all = "\r rnm[]\x7f\x1b\tazx.g";
                const ch = all[r.uintLessThan(usize, all.len)];
                _ = t.ui.key(s, if (r.boolean()) ch else 0xf700 + r.uintLessThan(u16, 4), .{ .text = &.{ch} });
                t.ui.wheel(s, p[0], p[1], r.intRangeAtMost(i32, -300, 300), r.intRangeAtMost(i32, -300, 300));
                t.ui.zoom(s, p[0], p[1], 3 * r.float(f64));
            },
            else => {
                // Searching would look up the plugins.
                const what = r.enumValue(Ui.Command);
                if (what != .search) t.ui.command(s, what);
            },
        }
        if (t.ui.typing == .search) t.ui.typing = .none;
        for (0..r.uintLessThan(usize, 4)) |_| {
            const byte = r.intRangeAtMost(u8, 0x80, 0xff);
            desk.m.parse(r.uintLessThan(u8, 3), Midi.now(), &.{ if (byte >= 0xf0) byte else byte & 0xf1, r.uintLessThan(u8, 128), r.uintLessThan(u8, 128) });
        }
        _ = t.ui.tick(s);
        try expect(s.strips.items.len > 0 and s.open.strip < s.strips.items.len);
        try groups.whole(s);
        if (n % 60 == 0) {
            var buf: [256]Pair = undefined;
            s.engine.render(&buf);
            _ = s.collect();
            for (buf) |x| try expect(std.math.isFinite(x[0]) and std.math.isFinite(x[1]));
            // Notes stay in order, and each of them can be heard.
            for (s.strips.items) |*x| for (x.clips) |entry| if (entry) |c| if (c.body == .notes) {
                const all = c.body.notes.clip.notes();
                for (all, 0..) |m, i| try expect(m.length > 0 and m.velocity > 0 and (i == 0 or all[i - 1].start <= m.start));
            };
        }
    }
    const text = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(text);
    const again = try Project.read(std.testing.allocator, 48000, text);
    defer again.destroy();
    try equal(s.strips.items.len, again.strips.items.len);
    try equal(s.patch.cables.items.len, again.patch.cables.items.len);
}
test "arrows choose the device that a Hardware Synth plays, and one that is gone stays red" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.goals[0] = .from("Other programs");
    s.goals[3] = .from("Synth");
    const m = try s.load(0, .{ .kind = .pigeon }, null);
    const p = m.state.pigeon;
    t.ui.low = true;
    t.ui.tab = .devices;
    const click = struct {
        fn f(x: Test, id: u32, by: i32) !void {
            const at = try x.spot(.{ .pigeon = .{ .id = id, .by = by } });
            x.ui.down(x.s, at[0], at[1], 1);
            x.ui.up(x.s, at[0], at[1]);
        }
    }.f;
    try click(t, m.id, 1);
    try std.testing.expectEqualStrings("Other programs", p.name.text());
    try click(t, m.id, 1);
    try std.testing.expectEqualStrings("Synth", p.name.text());
    try equal(3, p.port.load(.monotonic));
    // Beyond the last one comes none.
    try click(t, m.id, 1);
    try equal(0, p.name.len);
    try click(t, m.id, -1);
    s.goals[3] = .{};
    _ = s.tend();
    try equal(Module.Pigeon.nobody, p.port.load(.monotonic));
    t.ui.draw(s);
    try click(t, m.id, 1);
    try std.testing.expectEqualStrings("Other programs", p.name.text());
}

test "piano roll hover reveals a grip, resizes a chord from outside its edge and undoes once" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const key = ui.roll.low + 4;
    r.write(240, key);
    r.write(720, key + 2);
    ui.command(s, .all);
    try expect(r.clip().played[0].marked and r.clip().played[1].marked);
    const body = r.at(350, key);
    try expect(!ui.hover(body[0], body[1]));
    try equal(0, ui.roll.hovered.?);
    try expect(ui.over(body[0], body[1]).?.action == .note);
    const edge = r.at(480, key);
    // Sample inside the grip in the actual rendered roll, before and
    // after the pointer crosses from the note body onto its edge.
    const style = @import("style.zig");
    const pixel = @as(usize, @intCast(edge[1] * 2)) * ui.screen.columns + @as(usize, @intCast((edge[0] - 3) * 2));
    try equal(style.bright, ui.screen.pixels[pixel]);
    const x = edge[0] + 2;
    try expect(ui.hover(x, edge[1]));
    ui.draw(s);
    try equal(style.cv, ui.screen.pixels[pixel]);
    try equal(0, ui.roll.hovered.?);
    const initial = r.clip().played[0];
    try equal(240, initial.length);
    ui.down(s, x, edge[1], 1);
    try equal(.stretch, ui.drag.notes.how);
    const to = r.at(1200, key + 5);
    ui.move(s, to[0], to[1]);
    try expect(ui.hover(to[0], to[1]));
    ui.draw(s);
    var buf: [160]u8 = undefined;
    try expect(std.mem.find(u8, Ui.notes.gripHint(ui, s, &buf).?, "960 ticks") != null);
    ui.up(s, to[0], to[1]);
    try r.expectNotes(&.{ .{ 240, 960, @intCast(key) }, .{ 720, 960, @intCast(key + 2) } });
    try equal(initial.velocity, r.clip().played[0].velocity);
    try expect(!ui.hover(-1, -1) and ui.roll.hovered == null);
    ui.command(s, .undo);
    try r.expectNotes(&.{ .{ 240, 240, @intCast(key) }, .{ 720, 240, @intCast(key + 2) } });
    ui.command(s, .redo);
    try equal(960, r.clip().played[0].length);
}

test "piano roll keeps tiny note bodies movable and Shift resizes freely under a long grid" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    const key = ui.roll.low + 4;
    r.write(0, key);
    r.clip().played[0].length = 15;
    const start = r.at(0, key);
    try expect(!ui.hover(start[0], start[1]));
    try equal(0, ui.roll.hovered.?);
    try expect(ui.hover(start[0] + 4, start[1]));
    for (0..Ui.notes.step_count) |_| {
        if (Ui.notes.gridOf(ui) == 32 * 960) break;
        Ui.notes.nextStep(ui);
    } else return error.MissingLongGrid;
    const p = try t.spot(.{ .note_end = 0 });
    ui.fine = true;
    ui.down(s, p[0], p[1], 1);
    ui.move(s, p[0] + 19, p[1] + 28);
    ui.up(s, p[0] + 19, p[1] + 28);
    ui.fine = false;
    const m = r.clip().played[0];
    try equal(0, m.start);
    try equal(key, m.pitch);
    try expect(m.length > 15 and m.length < 480 and m.length % 240 != 0);
    // The shaded space after the loop cannot fold back into its first cell.
    r.write(36 * 240, key + 1);
    try equal(1, r.clip().count);
}

test "piano roll can pull a long note end back into the visible loop" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const ui = t.ui;
    const key = ui.roll.low + 4;
    ui.roll.step = 11;
    r.write(0, key);
    try equal(32 * 960, r.clip().played[0].length);
    const f = Ui.notes.shape(ui, t.s).field;
    const edge = try t.spot(.{ .note_end = 0 });
    try expect(edge[0] < f.x + f.w and ui.hover(edge[0], edge[1]));
    ui.roll.step = 0;
    r.pull(edge, r.at(4 * 960, key));
    try r.expectNotes(&.{.{ 0, 4 * 960, @intCast(key) }});
    try equal(8 * 960, r.clip().length());
    t.ui.command(t.s, .undo);
    try equal(32 * 960, r.clip().played[0].length);
}

test "piano roll edge respects neighbouring attacks and moving right never shortens an off-grid note" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const key = ui.roll.low + 5;
    r.write(0, key);
    r.write(240, key);
    const other = r.at(240, key);
    try expect(!ui.hover(other[0], other[1]));
    try equal(1, ui.roll.hovered.?);
    const grip = try t.spot(.{ .note_end = 0 });
    try expect(ui.hover(grip[0], grip[1]));
    try equal(0, ui.roll.hovered.?);
    r.clip().played[0].length = 270;
    try t.click(.{ .note_end = 0 });
    try equal(2, r.clip().count);
    r.clip().played[1].length = 280;
    const edge = try t.spot(.{ .note_end = 1 });
    ui.down(s, edge[0], edge[1], 1);
    ui.move(s, edge[0] + 3, edge[1]);
    try expect(r.clip().played[1].length >= 280);
    ui.move(s, edge[0] + 80, edge[1]);
    ui.up(s, edge[0] + 80, edge[1]);
    try expect(r.clip().played[1].length > 280);
    try equal(240, r.clip().played[1].start);
}

test "voice selectors change note capacity from the device header and survive undo and reload" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.screen.resize(1000, 640);
    t.ui.tab = .devices;
    t.ui.low = true;
    const alloc = std.testing.allocator;
    for ([_]Session.Item{ .{ .kind = .sh101 }, .{ .kind = .grain }, .{ .kind = .reef }, .{ .kind = .wolf16 }, .{ .ready = .bison }, .{ .ready = .redwood } }) |item| {
        const m = try s.load(0, item, null);
        const id = m.id;
        const index = Module.voiceIndex(m.kind) orelse return error.MissingVoiceCount;
        try s.history.mark(s);
        if (m.kind == .reef or m.kind == .grain) {
            try equal(0, m.get(index));
            try t.click(.{ .voice_count = .{ .id = id, .notes = 3 } });
            try equal(3, m.get(index));
            try t.click(.{ .voice_count = .{ .id = id, .notes = 0 } });
            try equal(0, m.get(index));
        } else try t.gone(.{ .voice_count = .{ .id = id, .notes = 0 } });
        try t.click(.{ .voice_count = .{ .id = id, .notes = 1 } });
        const before = m.get(index);
        const copies = if (m.kind == .voices) m.get(4) else 1;
        try equal(1, @divTrunc(before, @min(before, copies)));
        try t.click(.{ .voice_count = .{ .id = id, .notes = 8 } });
        try equal(8, m.get(index));
        if (m.kind == .voices) try equal(1, m.get(4));
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const copy = try Project.read(alloc, 48000, text);
        defer copy.destroy();
        try equal(8, copy.patch.find(id).?.get(index));
        try expect(try s.history.undo(s));
        const restored = s.patch.find(id).?;
        try equal(before, restored.get(index));
        if (restored.kind == .voices) try equal(copies, restored.get(4));
    }
}

test "native poly browser searches by model and role and opens an editable preset" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.low = false;
    t.ui.screen.resize(1200, 900);
    try t.click(.search);
    t.type_("ceres arp");
    const pick = Action{ .pick = .{ .item = .{ .ready = .ceres_relay } } };
    try t.gone(.{ .pick = .{ .item = .{ .ready = .ceres_glass } } });
    try t.gone(.{ .pick = .{ .item = .{ .ready = .leto_stab } } });
    try t.press(pick, 2);
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.instrument(t.s.open.strip, &room);
    try equal(1, ids.len);
    const m = t.s.patch.find(ids[0]).?;
    try equal(.ceres, m.kind);
    try equal(2, m.get(46));
    t.ui.view = .rack;
    rack.reveal(t.ui, t.s, m.id);
    for (0..4) |page| {
        try t.click(.{ .poly_page = .{ .id = m.id, .page = page } });
        try equal(page, m.state.poly_keys.page);
        for (page * 12..page * 12 + 12) |j| {
            const k = Setting{ .id = m.id, .index = j };
            _ = try t.spot(if (m.about.params[j].labels != null) .{ .choice = .{ .setting = k, .by = 1 } } else .{ .knob = k });
        }
    }
}

const numbered = [_][]const Module.Kind{ &.{ .traveler, .ceres }, &.{ .octavia, .reef }, &.{ .wolf16, .wave16, .artemis }, &.{ .harmonize80, .copper_air80, .dusk_choir80, .cut_bloom80, .reel_mist80, .glass_nave80, .canal_loop80, .tide_relay80, .arc_flange80, .velvet_sky80 } };
test "native poly model names and search distinguish devices sharing a number" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.low = false;
    t.ui.screen.resize(1200, 900);
    const names = [_][]const []const u8{ &.{ "Traveler 01", "CERES 01" }, &.{ "Octavia 12", "Coral Reef 12" }, &.{ "Wolf 16", "Wave 16", "Artemis 16" }, &.{ "Harmonize 80", "Copper Air 80", "Dusk Choir 80", "Cut Bloom 80", "Reel Mist 80", "Glass Nave 80", "Canal Loop 80", "Tide Relay 80", "Arc Flange 80", "Velvet Sky 80" } };
    for (numbered, names) |pair, titles| for (pair, titles, 0..) |kind, name, j| {
        try std.testing.expectEqualStrings(name, Module.describe(kind).name);
        try equal(kind, Module.kindNamed(Module.word(kind)).?);
        _ = try t.spot(try t.pick(.{ .kind = kind }));
        for (pair, 0..) |other, i| if (i != j) try t.gone(.{ .pick = .{ .item = .{ .kind = other } } });
    };
}

test "native poly hover shows the device, leaves clicks available and dismisses" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.low = false;
    t.ui.screen.resize(1200, 900);
    const action = try t.pick(.{ .kind = .octavia });
    const p = try t.spot(action);
    _ = t.ui.hover(p[0], p[1]);
    const hover = &t.ui.poly_hover;
    try equal(Module.Kind.octavia, hover.item.?.kind);
    try expect(!hover.visible);
    hover.since = 0;
    try expect(hover.tick());
    try expect(hover.visible);
    t.ui.draw(t.s);
    try expect(std.meta.eql(t.ui.over(p[0], p[1]).?.action, action));
    _ = t.ui.hover(-1, -1);
    try expect(!hover.visible and hover.tick());
}

test "80s FX shelf, macro controls and project recall at a new rate" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.low = false;
    t.ui.screen.resize(1500, 1200);
    const shelf = Action{ .fold = .{ .shelf = .eighties } };
    try t.click(shelf);
    const kinds = [_]Module.Kind{ .harmonize80, .ecofx4, .vesper80, .horizon80, .copper_air80, .dusk_choir80, .cut_bloom80, .reel_mist80, .glass_nave80, .canal_loop80, .tide_relay80, .arc_flange80, .velvet_sky80 };
    for (kinds) |kind| {
        try equal(.eighties, Browser.shelfOf(kind).?);
        _ = try t.spot(.{ .pick = .{ .item = .{ .kind = kind } } });
    }
    try t.click(shelf);
    const alloc = std.testing.allocator;
    var ids: [kinds.len]u32 = undefined;
    for (kinds, &ids, 0..) |kind, *id, i| {
        const m = try t.s.put(kind, @intCast(i + 4), t.s.strip().module.id);
        id.* = m.id;
        try expect(m.setNamed("MIX", @intCast(32 + i)));
        if (kind == .ecofx4) try expect(m.setNamed("PATCH", 13));
        if (kind == .harmonize80) try expect(m.setNamed("SHIFT L", -12));
    }
    const saved = try Project.write(alloc, t.s);
    defer alloc.free(saved);
    const copy = try Project.read(alloc, 44100, saved);
    defer copy.destroy();
    for (kinds, ids, 0..) |kind, id, i| {
        const m = copy.patch.find(id) orelse return error.MissingModule;
        try equal(kind, m.kind);
        try equal(@as(i32, @intCast(32 + i)), m.nearest(m.settingIndex("MIX").?));
        if (kind == .ecofx4) try equal(13, m.nearest(m.settingIndex("PATCH").?));
        if (kind == .harmonize80) try equal(-12, m.nearest(m.settingIndex("SHIFT L").?));
    }
}

test {
    _ = @import("eighties_tests.zig");
}

test "70s Pedals nested folder opens and recall preserves the controls and bypass" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.low = false;
    t.ui.screen.resize(1500, 1200);
    const family = Action{ .fold = .{ .shelf = .pedals } };
    const decade = Action{ .fold = .{ .shelf = .seventies } };
    try t.click(family);
    try t.click(decade);
    for ([_]Module.Kind{ .fuzz701, .wah701, .boost701, .fuzz702, .fuzz703, .drive701, .vibe701, .chorus701 }) |kind| {
        try equal(.seventies, Browser.shelfOf(kind).?);
        _ = try t.spot(.{ .pick = .{ .item = .{ .kind = kind } } });
    }
    try t.click(decade);
    try t.click(.{ .fold = .{ .shelf = .modern_pedals } });
    for ([_]Module.Kind{ .cinder_x, .fang_x, .spiral_d2 }) |kind| {
        try equal(.modern_pedals, Browser.shelfOf(kind).?);
        _ = try t.spot(.{ .pick = .{ .item = .{ .kind = kind } } });
    }
    try t.click(family);
    try t.gone(decade);
    const fuzz = try t.s.put(.fuzz701, 4, t.s.strip().module.id);
    const wah = try t.s.put(.wah701, 5, t.s.strip().module.id);
    try expect(fuzz.setNamed("SAG", 82));
    try expect(wah.setNamed("SWEEP", -26));
    wah.off.store(true, .monotonic);
    const alloc = std.testing.allocator;
    const saved = try Project.write(alloc, t.s);
    defer alloc.free(saved);
    const copy = try Project.read(alloc, 44100, saved);
    defer copy.destroy();
    const a = copy.patch.find(fuzz.id) orelse return error.MissingModule;
    const b = copy.patch.find(wah.id) orelse return error.MissingModule;
    try equal(.fuzz701, a.kind);
    try equal(.wah701, b.kind);
    try equal(82, a.get(a.settingIndex("SAG").?));
    try equal(-26, b.get(b.settingIndex("SWEEP").?));
    try expect(b.off.load(.monotonic));
}
