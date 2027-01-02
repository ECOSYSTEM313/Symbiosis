//! The folders at the left: instruments, drums, effects, modules, plug-ins and
//! sounds. Everything in them is dragged to where it should play.
const std = @import("std");
const builtin = @import("builtin");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Files = @import("files.zig");
const Shapes = @import("shapes.zig");
const Lab = @import("lab.zig");
const Bundles = @import("bundles.zig");
const premade = @import("../premade.zig");
pub const Shape = Shapes.Shape;
const Catalogue = @import("../plugins.zig");
const voice = @import("../voice.zig");
const style = @import("style.zig");
const Screen = @import("../screen.zig");
const Plugin = Module.Plugin;
const Area = style.Area;
const Browser = @This();
const Mappings = @import("mappings.zig");
pub const line = 19;

/// The folders for what is built in, and those of the first level.
pub const Shelf = enum {
    mappings,
    instruments,
    drums,
    drum_synths,
    drum_samples,
    midi,
    effects,
    modules,
    premade,
    proteins,
    plugins,
    sounds,
    songs,
    dynamics,
    tone,
    drive,
    motion,
    space,
    pitch,
    eighties,
    pedals,
    seventies,
    modern_pedals,
    voice,
    strips,
    sources,
    filters,
    vintage,
    control,
    tools,
    generators,
    nature,
    chaos,
    life,
    processors,
    poly,
    mono,
    modular,
    lead,
    pad,
    arp,
    bass,
    piano,
    percussion,
    celestial,
    cabinets,
    pub fn name(x: Shelf) []const u8 {
        return switch (x) {
            .mappings => "Mappings",
            .instruments => "Instruments",
            .drums => "Drums",
            .drum_synths => "Drum synths",
            .drum_samples => "Drum samples",
            .midi => "MIDI effects",
            .effects => "Audio effects",
            .modules => "Modules",
            .premade => "Premade modules",
            .proteins => "Proteins",
            .plugins => "Plug-ins",
            .sounds => "Sounds",
            .songs => "Songs",
            .dynamics => "Dynamics",
            .tone => "EQ and filters",
            .drive => "Drive",
            .motion => "Modulation",
            .space => "Delay and reverb",
            .pitch => "Pitch and resonance",
            .eighties => "80s FX",
            .pedals => "Pedalboard",
            .seventies => "70s",
            .modern_pedals => "Modern",
            .voice => "Voice",
            .strips => "Whole chains",
            .sources => "Oscillators",
            .filters => "Filters",
            .vintage => "Vintage circuits",
            .control => "Envelopes and LFOs",
            .tools => "Utilities",
            .generators => "Motion generators",
            .nature => "Nature",
            .chaos => "Chaos",
            .life => "Life",
            .processors => "Motion processors",
            .poly => "Poly",
            .mono => "Mono",
            .modular => "Modular",
            .lead => "Lead",
            .pad => "Pad",
            .arp => "Arp",
            .bass => "Bass",
            .piano => "Pianos",
            .percussion => "Mallets",
            .celestial => "Celestial",
            .cabinets => "Cabinets",
        };
    }
    /// The folder that this one is in.
    pub fn above(x: Shelf) ?Shelf {
        return switch (x) {
            .mappings, .instruments, .drums, .drum_samples, .midi, .effects, .modules, .premade, .proteins, .plugins, .sounds, .songs => null,
            .dynamics, .tone, .drive, .motion, .space, .pitch, .eighties, .pedals, .voice, .strips => .effects,
            .seventies, .modern_pedals => .pedals,
            .drum_synths => .drums,
            .celestial, .cabinets, .poly, .mono, .modular => .instruments,
            .lead, .pad, .arp, .bass, .piano, .percussion => .poly,
            .sources, .filters, .vintage, .control, .tools, .generators, .nature, .chaos, .life, .processors => .modules,
        };
    }
};
/// A factory sound belongs to one browser folder, even when it has several tags.
pub fn instrumentGroup(k: voice.Ready) Shelf {
    if (voice.programRole(k)) |role| return switch (role) {
        .lead => .lead,
        .pad => .pad,
        .bass => .bass,
        .piano => .piano,
        .percussion => .percussion,
        .arp => .arp,
    };

    return switch (k) {
        .pales3, .cardea6, .fons4, .consus7, .minerva1, .romulus1, .romulus1_strings, .faraday1x, .vidar_e1, .digitalis_x, .substation01, .scorpio900, .daphne_ex, .bode21, .bode_choir, .bode_drift, .king_fly, .kf_hornet, .kf_house, .kf_bee, .kf_ant, .primo1, .apollo1, .vulcan1, .vesta1_brass, .vesta1_orbit, .pluto1_glass, .pluto1_wire, .pluto1_reed, .pluto1_weight, .pluto1_ember, .pluto1_flick => .modular,
        else => {
            for (voice.about(k).patch.parts) |p| if (p.kind == .voices) {
                for (p.set) |v| if (std.mem.eql(u8, v[0], "VOICES") and v[1] == 1) return .mono;
                break;
            };
            return .poly;
        },
    };
}
/// Null for what comes with a track, and for plugins, which have their own list.
pub fn shelfOf(kind: Module.Kind) ?Shelf {
    return switch (kind) {
        .track, .tape, .channel, .out, .plugin => null,
        .sh101 => .mono,
        .keys, .mallet, .helix_f8, .artemis, .octavia, .traveler, .leto, .ceres, .ion_p8, .wave16, .mega_parsec, .nimbus, .sample_keys, .cl1_morph, .reef, .grain, .wolf16, .pigeon, .fm1_pocket, .fm1_analog, .fm1_lofi, .fm1_noise, .fm1_phase, .fm1_trio, .fm1_wheel => .poly,
        .drums, .millipede => .drums,
        .vampyre, .mutant_snare, .dark_wizard, .monster_clap, .monster_hat, .butterfly_snare, .butterfly_fm, .butterfly_fx, .ton618, .tree_of_life, .water_temple, .stone_temple, .neutron_death, .butterfly_nest, .bullfrog, .comet, .pine_cone, .scorpion, .dust_kick, .dust_snare, .dust_hat, .pulsar_kick, .pulsar_snare, .drumskin, .hammerhead, .cowbird, .razorbill, .hailstone, .starfall, .taiga, .gale, .cinder, .mantis, .locust, .coyote, .boar, .prism_16, .relay_kick, .relay_snare, .relay_clap, .relay_metal, .relay_skin, .macro_kick, .macro_snare, .macro_hat, .macro_bell, .pulse_kick, .pulse_snare, .pulse_toms, .pulse_clap, .pulse_hat, .pulse_cymbal, .compact_kick, .compact_snare, .compact_low_tom, .compact_high_tom, .compact_closed, .compact_open, .compact_cymbal, .box_kick, .box_snare, .box_rim, .box_low_conga, .box_high_conga, .box_closed, .box_open, .box_cymbal, .box_tamb, .box_maraca, .box_metal, .valve_kick, .valve_tom, .valve_temple, .valve_wood, .valve_clave, .valve_triangle, .valve_maraca, .valve_brush, .valve_cymbal, .pulse_lab, .array_partials, .array_stack, .array_binary, .array_morph, .array_shell, .array_wires, .array_impact, .array_hybrid, .foundry_kick, .foundry_snare, .foundry_clap, .foundry_hat, .foundry_cymbal, .foundry_tom => .drum_synths,
        .midi_scope, .mpe_bend, .cc_line, .arpeggiator, .chord, .scale, .pitch, .velocity, .random, .chance, .note_length, .note_echo, .ratchet, .euclid, .flyway, .courier, .zones => .midi,
        .compressor, .d1_pressure, .vintage_comp, .dual_compressor, .five_band_comp, .spectral_comp, .river_stone, .drawn_ducker, .procyon, .sirius, .polaris, .regulus, .scorpius, .altair, .spica, .algol, .capella, .canopus, .deneb, .arcturus, .perseids, .almanac, .gate, .denoiser, .limiter, .microdynamics, .clipper, .multiband, .drum_bus, .loudness, .transient, .utility, .macros => .dynamics,
        .eq8, .eq3, .passive_eq, .auto_filter, .filter_bank, .filter_cube, .tuned_bands, .bass_manager, .moonflower, .icicle, .resin, .mangrove, .toad, .walrus, .shale, .lamprey => .tone,
        .lathe, .send_return, .console, .preamp, .tape_machine, .saturator, .kiln, .c4_forge, .c2_saturation, .c3_dynamics, .pedal, .fuzz_pedals, .tube_amp, .mic_cabinet, .twin_buttes, .two_whales, .wildfire, .crusher, .bit_logic, .garnet, .erosion, .color, .fiddlehead, .compand_c8 => .drive,
        .chorus, .bbd_chorus, .tall_grass, .flanger, .jet_stream, .tape_wobble, .phaser, .auto_pan, .maple_seed, .drawn_steps => .motion,
        .loop_loom, .echo, .twin_delay, .pollen, .echo_canyon, .oil_can, .cricket, .mockingbird, .reverb, .crystal_caves, .great_basin, .rev, .cistern, .frozen_lake, .hot_spring, .chamber, .fossil, .sapphire, .wolf_space, .spectral_freeze, .cl1_repeat, .cl1_memory, .beat_repeat, .slice_x4, .dice, .memory_scramble, .time_bender, .rainfall, .ricochet, .flecks => .space,
        .ecofx4, .harmonize80, .copper_air80, .cut_bloom80, .dusk_choir80, .reel_mist80, .vesper80, .horizon80, .glass_nave80, .canal_loop80, .tide_relay80, .arc_flange80, .velvet_sky80 => .eighties,
        .cinder_x, .spiral_d2, .fang_x => .modern_pedals,
        .board_split, .board_return => .pedals,
        .fuzz701, .wah701, .boost701, .fuzz702, .fuzz703, .drive701, .vibe701, .chorus701 => .seventies,
        .shifter, .resonators, .cobweb, .body, .pitch_map, .starling, .tuner => .pitch,
        .vocoder, .vox330, .howler, .nightingale, .dawn, .kelpie, .still_water, .foghorn, .utterance, .narrator, .amethyst => .voice,
        .elder_bus, .z1_chain => .strips,
        .analog, .fm, .space, .wavetable, .terrain, .granular, .string, .chip, .arcade, .katydid, .aspen_grove, .opal, .ruby, .tumbleweed, .lark, .ammonite, .lyrebird, .taproot, .driftwood, .gossamer, .bulrush, .chameleon => .sources,
        .protein_osc, .protein_filter, .protein_effect, .protein_control => .proteins,
        .filter, .z1_filter, .dragonfly, .twin_tied_filter => .filters,
        .rm_saw, .rm_contour, .rm_bus, .rm_sum, .rm_poles, .rm_modes, .rm_gain, .rm_strike, .rm_string, .rm_bridge, .rm_body, .mn_core, .mn_relay, .mn_memory, .mn_filter, .fx_core, .fx_air, .fx_ring, .fx_poles, .fx_modes, .fx_env, .fx_gain, .ve_core, .ve_slope, .ve_step, .ve_math, .ve_fold, .ve_q, .ve_phase, .ve_gain, .dx_osc, .dx_lfo, .dx_env, .dx_sum, .dx_vcf, .dx_vca, .st_osc, .st_lfo, .st_env, .st_mix, .st_vcf, .st_vca, .sc_osc, .sc_lfo, .sc_hold, .sc_env, .sc_ring, .sc_vcf, .sc_multi, .sc_vca, .de_motor, .de_film, .de_relay, .de_pad, .de_bank, .de_life, .de_bus, .de_key, .de_spring, .de_tape, .b21_bank, .b21_voc, .b21_caps, .b21_asr, .b21_phase, .b21_shift, .b21_osc, .b21_shape, .b21_clip, .b21_ladder, .b21_gain, .b21_env, .b21_svf, .b21_noise, .b21_hold, .b21_pll, .b21_walk, .b21_rect, .b21_clock, .b21_seq, .b21_quant, .b21_cells, .b21_matrix, .dl_source, .dl_env, .dl_filter, .kf_hornet, .kf_house, .kf_bee, .kf_ant, .pr_core, .pr_mix, .pr_filter, .pr_env, .pr_amp, .ap_core, .ap_env, .ap_window, .ap_return, .ap_motion, .ap_space, .vu_core, .vu_phase, .vu_wave, .vu_motion, .vu_vector, .vu_fold, .vu_twin, .vu_gate, .vu_cloud, .consus7_random, .consus7_vco, .consus7_vca, .consus7_ring, .consus7_lpf, .consus7_formant, .consus7_stage, .consus7_contour, .consus7_hold, .consus7_mixer, .fons4, .cardea6, .pales3_tide, .pales3_rise, .pales3_glow, .pales3_kite, .pales3_dune, .pales3_orbit, .pales3_trace, .pales3_mirage, .pales3_prism, .pluto1_vco, .pluto1_vcf, .model_d, .vesta1_vco, .cem3340, .ssm2030, .discrete_vco, .juno_dco, .acid_vco, .ms_vco, .cem3394, .ladder, .vesta1_vcf, .ssm2040, .cem3320, .sem_vcf, .pole_vcf, .ir3109, .diode_ladder, .korg35, .rc_envelope, .cem3310, .vesta1_env, .swoop, .ba662, .cem3360, .poly_mod, .vector_mixer, .vector_path, .noise, .ring_mod, .trident, .headwaters, .spillway, .bare_vcf, .logic_vcf, .bridge_vcf, .gas_tubes => .vintage,
        .adsr, .lfo, .foothills, .dandelion, .butte, .dual_scope, .coin_gate, .volt_recorder, .clock_multiplier, .orb_weaver, .cicada, .stepping_stones, .beaver, .whirlpool, .beehive, .centipede, .switchback, .burst_gate, .melody_walker, .quad_phase_lfo, .geyser, .twin_lag, .prism_cv, .vesta1_steps, .vesta1_relay, .shift_r8, .fan_q7, .gate_echo_d4, .shuffle_s6, .stutter_p4, .polar_j2 => .control,
        .universal_lfo, .curve_lab, .wave_morph, .phase_bank, .random_walk, .function_generator, .rhythm_shaper, .harmonic_lfo => .generators,
        .motion_field, .gravity, .orbit, .pendulum, .swarm, .springs, .wind, .ripple => .nature,
        .attractor, .logistic, .fractal, .cellular, .reaction, .henon, .topology, .chaos_network => .chaos,
        .evolution, .forest, .colony, .mycelium, .predator, .migration, .growth, .emergence => .life,
        .gravity_seq, .markov_seq, .memory_seq, .euclid_seq, .orbit_seq, .phase_seq, .cell_seq, .phrase_seq => .midi,
        .motion_mixer, .quantizer, .slew, .comparator, .math_lab, .audio_analysis, .state_grid, .mod_matrix => .processors,
        .voices, .amp, .mix, .delay, .input, .outward, .cv_out, .cv_in, .pulse_follow, .estuary, .braided_river, .tributary, .river_delta, .confluence, .crossroads, .blend, .surround51 => .tools,
    };
}
/// What a click opens and closes.
pub const Fold = union(enum) { shelf: Shelf, company: Mappings.Company, maker: u32, folder: *Files.Folder };
/// What can be dragged out.
pub const Pick = union(enum) { item: Session.Item, file: *const Files.File, protein: *const Shape, kept: *const Bundles.Kept };

companies: std.enums.EnumSet(Mappings.Company) = .empty,
open: std.enums.EnumSet(Shelf) = .initMany(&.{ .instruments, .effects }),
/// Those of the plug-ins, by the names of their makers.
makers: std.AutoHashMapUnmanaged(u32, void) = .empty,
plugins: Catalogue = .{},
files: Files = .{},
samples: Files = .{ .section = .samples },
/// Projects, each with its tracks in it.
songs: Files = .{ .section = .songs },
search: [32]u8 = undefined,
search_len: usize = 0,
picked: ?Pick = null,
/// Clicks on sounds play them.
hear: bool = true,
top: i32 = 0,
tall: i32 = 0,

pub fn deinit(b: *Browser, alloc: std.mem.Allocator) void {
    b.plugins.deinit();
    b.makers.deinit(alloc);
    b.files.deinit();
    b.samples.deinit();
    b.songs.deinit();
}
/// Install a fresh directory tree without touching sounds already on pads.
/// Keep open roots open on refresh. Closed roots cost no file-system reads.
pub fn syncDrums(ui: *Ui, s: *const Session) !void {
    const b = &ui.browser;
    const alloc = s.engine.alloc;
    var fresh = Files{ .section = .samples };
    errdefer fresh.deinit();
    for (ui.preferences.paths(.drums)) |path| try fresh.add(alloc, path);
    if (ui.io) |io| {
        for (fresh.places.items) |folder| {
            for (b.samples.places.items) |old| {
                if (!old.open or !std.mem.eql(u8, folder.path, old.path)) continue;
                folder.open = true;
                try fresh.read(alloc, io, folder);
                break;
            }
        }
        if (b.search_len > 0) {
            try fresh.search(alloc);
            try fresh.go(alloc, io, patience);
        }
    }
    // Hit areas, the drag and the highlight may hold pointers into the old arena.
    if (b.samples.places.items.len > 0) {
        ui.count = 0;
        if (b.picked) |p| if (p == .file and p.file.drum_sample) {
            b.picked = null;
        };
        if (ui.drag == .carry and ui.drag.carry.what == .pick) {
            const p = ui.drag.carry.what.pick;
            if (p == .file and p.file.drum_sample) ui.drag = .none;
        }
    }
    b.samples.deinit();
    b.samples = fresh;
}
pub fn text(b: *const Browser) []const u8 {
    return b.search[0..b.search_len];
}
/// Opens or closes a folder.
pub fn turn(ui: *Ui, s: *const Session, what: Fold) !void {
    const b = &ui.browser;
    switch (what) {
        .shelf => |x| {
            b.open.toggle(x);
            if (x == .mappings) try ui.surfaces.shelf.read(s.engine.alloc, ui.io);
            if (x == .proteins) try ui.lab.shapes.read(s.engine.alloc, ui.io);
            if (x == .plugins) try b.plugins.find(s.engine.alloc);
        },
        .company => |c| b.companies.toggle(c),
        .maker => |k| if (!b.makers.remove(k)) try b.makers.put(s.engine.alloc, k, {}),
        .folder => |f| {
            f.open = !f.open;
            // A song may have been saved again since it was looked into.
            if (f.song) f.known = false;
            const source = switch (f.section) {
                .sounds => &b.files,
                .songs => &b.songs,
                .samples => &b.samples,
            };
            if (f.open) if (ui.io) |io| try source.read(s.engine.alloc, io, f);
        },
    }
}
/// The search looks everywhere, so everything has to be known.
pub fn look(ui: *Ui, s: *const Session) !void {
    const b = &ui.browser;
    b.top = 0;
    if (b.search_len == 0) return;
    try b.plugins.find(s.engine.alloc);
    try ui.lab.shapes.read(s.engine.alloc, ui.io);
    const io = ui.io orelse return;
    for ([_]*Files{ &b.files, &b.samples, &b.songs }) |f| {
        try f.search(s.engine.alloc);
        try f.go(s.engine.alloc, io, patience);
    }
}
/// So long a letter in the search may take at once. `tick` does what is left. Tests see
/// everything right away.
var patience: u64 = if (builtin.is_test) std.math.maxInt(u64) else 8 * std.time.ns_per_ms;
fn looking(b: *const Browser) bool {
    return b.files.todo.items.len + b.samples.todo.items.len + b.songs.todo.items.len > 0;
}
/// The search goes on through large folders without holding up the picture.
pub fn tick(ui: *Ui, s: *const Session) bool {
    const b = &ui.browser;
    if (b.search_len == 0 or !b.looking()) return false;
    const io = ui.io orelse return false;
    for ([_]*Files{ &b.files, &b.samples, &b.songs }) |f| if (f.todo.items.len > 0) {
        f.go(s.engine.alloc, io, @min(patience, 8 * std.time.ns_per_ms)) catch |e| ui.say(e);
        break;
    };
    return true;
}
pub fn makerKey(maker: []const u8) u32 {
    var h = std.hash.Fnv1a_32.init();
    for (maker) |ch| h.update(&.{std.ascii.toLower(ch)});
    return h.final();
}
/// What an item is called.
pub fn title(what: Pick, buf: *[64]u8) []const u8 {
    return switch (what) {
        .file => |f| if (f.track != null) (if (f.name.len > 0) f.name else "Track") else std.fs.path.stem(f.name),
        .protein => |x| x.name,
        .kept => |x| x.name,
        .item => |item| switch (item) {
            .kind => |k| Module.describe(k).name,
            .voice => |k| style.print(buf, "{s} voice", .{voice.name(k)}),
            .ready => |k| voice.about(k).name,
            .premade => |k| premade.about(k).name,
            .plugin => |e| e.name.text(),
        },
    };
}
pub fn colorOf(what: Pick) u32 {
    return switch (what) {
        .file => |f| if (f.track != null) style.audio else if (f.drum_sample) style.drums else style.teal,
        .protein => |x| Lab.colorOfSort(x.sort),
        .kept => style.teal,
        .item => |item| switch (item) {
            .voice, .ready => style.lanes[1],
            .premade => style.teal,
            .plugin => |e| style.colorOfSort(e.sort),
            .kind => |k| if (item.role() == .part) (if (Module.describe(k).out.len == 0 or Module.describe(k).out[0].type == .cv) style.cv else style.bright) else style.colorOf(k),
        },
    };
}

const Walk = struct {
    ui: *Ui,
    area: Area,
    y: i32,
    depth: i32 = 0,
    words: []const u8,

    /// Where the next line is, if it is in sight.
    fn next(w: *Walk) ?i32 {
        defer w.y += line;
        return if (w.y + line > w.area.y and w.y < w.area.y + w.area.h) w.y else null;
    }
    fn left(w: *const Walk) i32 {
        return w.area.x + 8 + w.depth * 12;
    }
    /// Whether what is inside comes next.
    fn fold(w: *Walk, what: Fold, name: []const u8, open: bool) bool {
        if (w.words.len > 0) return true;
        const y = w.next() orelse return open;
        const g = &w.ui.screen;
        const x = w.left();
        if (w.depth == 0) g.rect(w.area.x, y, w.area.w, line - 1, style.panel);
        style.arrow(g, x + 4, y + 9, open, style.dim);
        g.text(.body, x + 14, y + 2, if (w.depth == 0) style.bright else style.dim, style.fit(name, style.body(w.area.x + w.area.w - x - 20)));
        w.ui.hit(w.area.x, y, w.area.w, line, .{ .fold = what });
        return open;
    }
    /// At its right, it says what it is, or in a search at least where it is.
    fn item(w: *Walk, what: Pick, place: []const u8) void {
        const ui = w.ui;
        var buf: [64]u8 = undefined;
        const name = title(what, &buf);
        const plugin: ?*const Plugin.Entry = if (what == .item and what.item == .plugin) what.item.plugin else null;
        const is, const also = if (what == .item) switch (what.item) {
            .kind => |k| .{ Module.describe(k).what, Module.describe(k).words },
            .ready => |k| .{ voice.about(k).what, voice.about(k).words },
            .premade => |k| .{ premade.about(k).what, premade.about(k).words },
            .voice => |k| .{ Module.describe(k).what, Module.describe(k).words },
            .plugin => .{ "", "" },
        } else if (what == .protein) .{ what.protein.what, what.protein.sort.name() } else if (what == .kept) .{ "Your own", "" } else .{ what.file.what, "" };
        const meta = if (what == .item and what.item == .kind) @import("../../instruments/poly/catalog.zig").get(what.item.kind) else null;
        if (w.words.len > 0 and !(if (plugin) |e| e.matches(w.words) else matches(&.{ name, is, also, place, if (meta) |c| c.roles else "", if (meta) |c| c.osc else "" }, w.words))) return;
        const y = w.next() orelse return;
        const g = &ui.screen;
        const x = w.left();
        const picked = ui.browser.picked != null and std.meta.eql(ui.browser.picked.?, what);
        if (picked) g.rect(w.area.x, y, w.area.w, line - 1, style.edge);
        g.rect(x + 2, y + 3, 3, line - 7, colorOf(what));
        var right = w.area.x + w.area.w - 8;
        if (plugin) |e| {
            const format = std.meta.activeTag(e.id).name();
            right -= Screen.measure(.small, format, 0);
            g.text(.small, right, y + 3, 0x5a6176, format);
            right -= 8;
        }
        const room = right - x - 12;
        g.text(.body, x + 14, y + 2, if (picked) style.bright else 0xc3c8d8, style.fit(name, style.body(room)));
        const rest = room - Screen.measure(.body, name, 0) - 8;
        const said = style.fit(if (is.len > 0) is else if (w.words.len > 0) place else "", style.small(rest));
        if (rest > 24) g.text(.small, right - Screen.measure(.small, said, 0), y + 3, style.dim, said);
        ui.hit(w.area.x, y, w.area.w, line, .{ .pick = what });
    }
    fn folder(w: *Walk, f: *Files.Folder) void {
        // Among what was found, a song is still something to look into.
        if (f.song and w.words.len > 0) {
            if (!matches(&.{f.name}, w.words)) return;
            const words = w.words;
            w.words = "";
            defer w.words = words;
            return w.folder(f);
        }
        if (!w.fold(.{ .folder = f }, f.name, f.open)) return;
        w.depth += 1;
        defer w.depth -= 1;
        for (f.folders) |x| w.folder(x);
        for (f.files) |x| w.item(.{ .file = x }, f.name);
        if (w.words.len == 0 and f.known and f.folders.len + f.files.len == 0) if (w.next()) |y| {
            const empty = if (f.unavailable) "Folder unavailable" else if (f.song) "No tracks here" else if (f.section == .songs) "No songs here" else "No sounds here";
            w.ui.screen.text(.small, w.left() + 14, y + 3, if (f.unavailable) style.red else style.dim, empty);
        };
    }
    fn foldersLink(w: *Walk, title_: []const u8, action: Ui.Action) void {
        if (w.words.len != 0) return;
        const y = w.next() orelse return;
        w.ui.screen.text(.body, w.left() + 14, y + 2, style.teal, title_);
        w.ui.hit(w.area.x, y, w.area.w, line, action);
    }
    fn mapping(w: *Walk, c: Mappings.Company, label: []const u8, also: []const u8, to: Mappings.Target) void {
        if (w.words.len != 0 and !matches(&.{ "Mappings", c.name(), label, also }, w.words)) return;
        const y = w.next() orelse return;
        const x = w.left();
        const color: u32 = switch (to) {
            .surface => style.cv,
            .oscillator => style.audio,
            else => style.teal,
        };
        w.ui.screen.rect(x + 2, y + 3, 3, line - 7, color);
        w.ui.screen.text(.body, x + 12, y + 2, style.bright, style.fit(label, style.body(w.area.x + w.area.w - x - 20)));
        w.ui.hit(w.area.x, y, w.area.w, line, .{ .mapping = to });
    }
    fn shelf(w: *Walk, x: Shelf) void {
        const kinds = std.enums.values(Module.Kind);
        const b = &w.ui.browser;
        if (!w.fold(.{ .shelf = x }, x.name(), b.open.contains(x))) return;
        w.depth += 1;
        defer w.depth -= 1;
        // The rack stays visible even when the voice collection is expanded.
        if (x == .drums) {
            for ([_]Module.Kind{ .drums, .millipede }) |k| w.item(.{ .item = .{ .kind = k } }, x.name());
            w.shelf(.drum_synths);
            return;
        }
        if (x == .drum_synths) {
            const drum_voices = @import("drums").titles.voices;
            for (drum_voices) |voice_info| w.item(.{ .item = .{ .kind = Module.drum(voice_info.kind) } }, x.name());
            return;
        }
        for (std.enums.values(Shelf)) |y| if (y.above() == x) w.shelf(y);
        for (kinds) |k| if (shelfOf(k) == x) w.item(.{ .item = .{ .kind = k } }, x.name());
        switch (x) {
            .mappings => for (std.enums.values(Mappings.Company)) |c| {
                if (!w.fold(.{ .company = c }, c.name(), b.companies.contains(c))) continue;
                w.depth += 1;
                for (&Mappings.items) |*mapping_item| if (mapping_item.company == c) w.mapping(c, mapping_item.name, mapping_item.also, mapping_item.target);
                if (c == .custom) {
                    for (w.ui.surfaces.shelf.all.items, 0..) |entry, i| {
                        if (entry.own) w.mapping(c, entry.model.name.text(), "custom control surface", .{ .surface = @intCast(i) });
                    }
                }
                w.depth -= 1;
            },
            .cabinets => for (voice.cabinets) |k| w.item(.{ .item = .{ .ready = k } }, Shelf.instruments.name()),
            .celestial => for (voice.celestial) |k| w.item(.{ .item = .{ .ready = k } }, Shelf.instruments.name()),
            // Whole synthesizers, and each oscillator, ready to play.
            .poly, .mono, .modular, .lead, .pad, .arp, .bass, .piano, .percussion => {
                for (std.enums.values(voice.Ready)) |k| {
                    if (instrumentGroup(k) != x) continue;
                    // Keep collection shortcuts, but return each match just once during search.
                    if (w.words.len == 0 or (std.mem.findScalar(voice.Ready, voice.celestial, k) == null and std.mem.findScalar(voice.Ready, voice.cabinets, k) == null))
                        w.item(.{ .item = .{ .ready = k } }, x.name());
                }
                if (x == .modular) for (kinds) |k| if (Module.oscillates(k)) w.item(.{ .item = .{ .voice = k } }, x.name());
            },
            .plugins => {
                w.foldersLink("Plug-in folders…", .{ .preferences = .{ .page = .plugins } });
                const all = b.plugins.all.items;
                var i: usize = 0;
                while (i < all.len) {
                    const maker = all[i].maker.text();
                    var end = i + 1;
                    while (end < all.len and std.ascii.eqlIgnoreCase(all[end].maker.text(), maker)) end += 1;
                    const key = makerKey(maker);
                    if (w.fold(.{ .maker = key }, if (maker.len > 0) maker else "Unknown", b.makers.contains(key))) {
                        w.depth += 1;
                        for (all[i..end]) |e| w.item(.{ .item = .{ .plugin = e } }, maker);
                        w.depth -= 1;
                    }
                    i = end;
                }
                if (b.plugins.progress()) |p| if (w.next()) |y| {
                    var buf: [64]u8 = undefined;
                    w.ui.screen.text(.small, w.left() + 14, y + 3, style.cv, style.print(&buf, "Checking {s} {d} of {d}", .{ if (b.plugins.listing != null) "folder" else "plug-in", @min(p[0] + 1, p[1]), p[1] }));
                };
            },
            .premade => {
                for (std.enums.values(premade.Id)) |k| w.item(.{ .item = .{ .premade = k } }, x.name());
                for (w.ui.bundles.all) |*k| w.item(.{ .kept = k }, x.name());
            },
            .proteins => for (w.ui.lab.shapes.all) |*y| w.item(.{ .protein = y }, x.name()),
            .drum_samples => {
                w.foldersLink("Drum folders…", .{ .preferences = .{ .page = .drums } });
                for (b.samples.places.items) |f| w.folder(f);
            },
            .sounds => {
                for (b.files.places.items) |f| w.folder(f);
                w.foldersLink("+ Add a folder", .add_folder);
            },
            .songs => {
                for (b.songs.places.items) |f| w.folder(f);
                if (w.words.len == 0 and b.songs.places.items.len == 0) if (w.next()) |y| w.ui.screen.text(.small, w.left() + 14, y + 3, style.dim, "Save this song, and its folder is here");
            },
            else => {},
        }
    }
};
/// Every word is somewhere in the name, in what it is or in where it is.
fn matches(all: []const []const u8, search: []const u8) bool {
    var words = std.mem.tokenizeScalar(u8, search, ' ');
    while (words.next()) |x| {
        for (all) |a| {
            if (std.ascii.findIgnoreCase(a, x) != null) break;
        } else return false;
    }
    return true;
}
pub fn draw(ui: *Ui) void {
    const g = &ui.screen;
    const b = &ui.browser;
    const a = ui.areas().side;
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x + a.w - 1, a.y, 1, a.h, style.edge);
    // What to look for, and whether sounds are played.
    const typing = ui.typing == .search;
    g.rect(a.x + 8, a.y + 6, a.w - 50, 22, style.back);
    g.frame(a.x + 8, a.y + 6, a.w - 50, 22, if (typing) style.teal else style.edge);
    var buf: [40]u8 = undefined;
    const words = b.text();
    g.text(.body, a.x + 14, a.y + 10, if (words.len > 0 or typing) style.bright else style.dim, if (typing) style.print(&buf, "{s}_", .{words}) else if (words.len > 0) words else "Search");
    ui.hit(a.x + 8, a.y + 6, a.w - 50, 22, .search);
    if (words.len > 0) {
        g.center(.body, a.x + a.w - 52, a.y + 17, style.dim, "×", 0);
        ui.hit(a.x + a.w - 62, a.y + 6, 20, 22, .forget);
    }
    ui.small(a.x + a.w - 36, a.y + 6, 28, 22, "▶", style.teal, b.hear, .hear_files);
    const list = Area{ .x = a.x, .y = a.y + 34, .w = a.w - 1, .h = a.h - 34 };
    b.top = std.math.clamp(b.top, 0, @max(0, b.tall - list.h));
    ui.within(list);
    defer ui.whole();
    var w = Walk{ .ui = ui, .area = list, .y = list.y - b.top, .words = std.mem.trim(u8, words, " ") };
    // Keep the drum folders and search results within reach of the open pads.
    const first: ?Shelf = if (!ui.low or ui.tab != .canyon) null else if (ui.canyon.synths_first) .drums else .drum_samples;
    if (first) |x| w.shelf(x);
    for (std.enums.values(Shelf)) |x| if (x.above() == null and first != x) w.shelf(x);
    b.tall = w.y + b.top - list.y;
    if (w.words.len > 0 and b.tall == 0) g.text(.body, list.x + 14, list.y + 4, style.dim, if (b.looking()) "Looking through the folders…" else "Nothing is called that");
    if (b.tall > list.h) {
        const long = @max(20, @divTrunc(list.h * list.h, b.tall));
        g.rect(list.x + list.w - 4, list.y + @divTrunc((list.h - long) * b.top, @max(1, b.tall - list.h)), 3, long, style.edge);
    }
}

test "a search shows more and more while large folders are looked through" {
    const Test = @import("tests.zig").Test;
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);
    for ([_][]const u8{ "a", "b", "c" }) |x| {
        try tmp.dir.createDirPath(io, x);
        const file = try std.fs.path.join(alloc, &.{ x, "zzkick.wav" });
        defer alloc.free(file);
        try tmp.dir.writeFile(io, .{ .sub_path = file, .data = "" });
    }
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const b = &ui.browser;
    ui.io = io;
    ui.side = true;
    try b.samples.add(t.s.engine.alloc, root);
    const was = patience;
    defer patience = was;
    patience = 0;
    @memcpy(b.search[0..6], "zzkick");
    b.search_len = 6;
    try look(ui, t.s);
    try std.testing.expect(b.looking());
    var found: usize = 0;
    var last: usize = 0;
    var steps: usize = 0;
    while (tick(ui, t.s)) : (steps += 1) {
        ui.draw(t.s);
        found = 0;
        for (b.samples.places.items[0].folders) |f| found += f.files.len;
        try std.testing.expect(found >= last and steps < 100);
        last = found;
    }
    try std.testing.expectEqual(3, found);
    // It rests while nobody searches.
    b.search_len = 0;
    try std.testing.expect(!tick(ui, t.s));
}
