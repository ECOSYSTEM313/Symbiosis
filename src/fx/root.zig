//! The built-in audio effects. Each is a struct with an `info` that describes
//! it, `begin`, which takes the settings once per block, and `tick`, which
//! turns one frame into the next. `init` and `deinit` are for those that need
//! memory, and `env` for those that also send a signal. Those whose output comes
//! late say by how many frames with `behind`, and hand out the sound itself as
//! late with `dry`, so that the two stay together when they are mixed. One that has
//! `mix` instead of `tick` gets every cable by itself.
const std = @import("std");
pub const LoopLoom = @import("loop_loom.zig");
pub const dsp = @import("dsp.zig");
pub const studio = @import("studio.zig");
pub const heirloom = @import("heirloom.zig");
const level = @import("level.zig");
const tone = @import("tone.zig");
const motion = @import("motion.zig");
const space = @import("space.zig");
const pitch = @import("pitch.zig");
const master = @import("master.zig");
pub const Z1Chain = @import("z1.zig");
pub const Cave = @import("cave.zig");
pub const Wolf = @import("wolf.zig");
pub const Elder = @import("elder.zig");
pub const Console = @import("console.zig");
pub const Loudness = @import("loudness.zig");
pub const Basin = @import("basin.zig");
pub const RevFit = @import("rev_fit.zig");
pub const BasinFit = @import("basin_fit.zig");
pub const Fossil = @import("fossil.zig");
pub const lake = @import("lake.zig");
pub const Lake = lake;
pub const Spring = @import("hotspring.zig");
pub const Pollen = @import("pollen.zig");
pub const Porcupine = @import("porcupine.zig");
pub const Elk = @import("elk.zig");
pub const Canyon = @import("canyon.zig");
pub const OilCan = @import("oil_can.zig");
pub const Chamber = @import("chamber.zig");
pub const Vesper80 = @import("80s/Space80/vesper80.zig");
pub const Horizon80 = @import("80s/Dynamic80/horizon80.zig");
pub const JetStream = @import("jet_stream.zig");
pub const Vox330 = @import("vox330.zig");
pub const syrinx = @import("syrinx.zig");
pub const Nightingale = @import("nightingale.zig");
pub const Dawn = @import("dawn.zig");
pub const Howler = @import("howler.zig");
pub const Narrator = @import("narrator.zig");
pub const Utterance = @import("utterance.zig");
pub const Hush = @import("hush.zig");
pub const Concord = @import("concord.zig");
pub const Warble = @import("warble.zig");
pub const Kiln = @import("kiln.zig");
pub const Kelpie = @import("kelpie.zig");
pub const Still = @import("still.zig");
pub const Foghorn = @import("foghorn.zig");
pub const star = @import("star.zig");
pub const stars = @import("stars.zig");
pub const harness = @import("harness.zig");
pub const TallGrass = @import("tall_grass.zig");
pub const Cricket = @import("cricket.zig");
pub const Hollow = @import("hollow.zig");
pub const twins = @import("twins.zig");
pub const Mockingbird = @import("mockingbird.zig");
pub const Badger = @import("badger.zig");
pub const Sandstone = @import("sandstone.zig");
pub const Wolverine = @import("wolverine.zig");
pub const Badlands = @import("badlands.zig");
pub const Tundra = @import("tundra.zig");
pub const Undertow = @import("undertow.zig");
pub const Seed = @import("mapleseed.zig");
pub const Cobweb = @import("cobweb.zig");
pub const Preamp = @import("preamp.zig");
pub const Geode = @import("geode.zig");
pub const Packrat = @import("packrat.zig");
pub const Termite = @import("termite.zig");
pub const Rainbow = @import("rainbow.zig");
pub const Garnet = @import("garnet.zig");
pub const Sapphire = @import("sapphire.zig");
pub const Amethyst = @import("amethyst.zig");
pub const Boa = level.Compressor;
pub const Caterpillar = @import("caterpillar.zig");
pub const Hoarfrost = @import("hoarfrost.zig");
pub const Oxbow = @import("oxbow.zig");
pub const spectrum = @import("spectrum.zig");
pub const Param = dsp.Param;
pub const Info = dsp.Info;
pub const Clock = dsp.Clock;
const Pair = dsp.Pair;
const both = dsp.both;

/// The order of the menu.
pub const Kind = enum { eq8, eq3, passive_eq, auto_filter, filter_bank, filter_cube, tuned_bands, utility, compressor, vintage_comp, dual_compressor, five_band_comp, spectral_comp, river_stone, drawn_ducker, procyon, sirius, polaris, regulus, scorpius, altair, spica, algol, capella, canopus, deneb, arcturus, perseids, almanac, gate, limiter, microdynamics, clipper, bass_manager, multiband, drum_bus, console, loudness, preamp, tape_machine, saturator, kiln, pedal, fuzz_pedals, tube_amp, mic_cabinet, twin_buttes, two_whales, wildfire, crusher, bit_logic, garnet, erosion, chorus, bbd_chorus, tall_grass, flanger, jet_stream, tape_wobble, phaser, auto_pan, maple_seed, drawn_steps, shifter, echo, twin_delay, pollen, echo_canyon, oil_can, horizon80, cricket, mockingbird, reverb, crystal_caves, great_basin, cistern, frozen_lake, hot_spring, chamber, vesper80, fossil, sapphire, spectral_freeze, beat_repeat, memory_scramble, time_bender, resonators, cobweb, body, vocoder, vox330, howler, nightingale, dawn, kelpie, still_water, denoiser, foghorn, utterance, narrator, pitch_map, amethyst, wolf_space, elder_bus, z1_chain, ricochet, flecks, cl1_repeat, cl1_memory, rev, c2_saturation, c3_dynamics, c4_forge, d1_pressure, ecofx4, harmonize80, copper_air80, cut_bloom80, dusk_choir80, reel_mist80, glass_nave80, canal_loop80, tide_relay80, fuzz701, wah701, arc_flange80, boost701, fuzz702, fuzz703, drive701, vibe701, chorus701, cinder_x, spiral_d2, velvet_sky80, loop_loom, fang_x, lathe };
pub const count = std.enums.values(Kind).len;
fn Type(comptime kind: Kind) type {
    return switch (kind) {
        .eq8 => tone.Eq8,
        .eq3 => tone.Eq3,
        .auto_filter => tone.AutoFilter,
        .filter_bank => @import("bank.zig"),
        .utility => level.Utility,
        .compressor => level.Compressor,
        .gate => level.Gate,
        .vintage_comp => Badger,
        .procyon => stars.Star(.procyon),
        .sirius => stars.Star(.sirius),
        .polaris => stars.Star(.polaris),
        .regulus => stars.Star(.regulus),
        .scorpius => stars.Star(.scorpius),
        .altair => stars.Star(.altair),
        .spica => stars.Star(.spica),
        .algol => stars.Star(.algol),
        .capella => stars.Star(.capella),
        .canopus => stars.Star(.canopus),
        .deneb => stars.Star(.deneb),
        .arcturus => stars.Star(.arcturus),
        .perseids => harness.Perseids,
        .almanac => harness.Almanac,
        .dual_compressor => Wolverine,
        .five_band_comp => Badlands,
        .spectral_comp => Tundra,
        .drawn_ducker => Undertow,
        .maple_seed => Seed,
        .cobweb => Cobweb,
        .river_stone => @import("river.zig"),
        .passive_eq => Sandstone,
        .wildfire => @import("wildfire.zig"),
        .drawn_steps => Caterpillar,
        .spectral_freeze => Hoarfrost,
        .time_bender => Oxbow,
        .limiter => level.Limiter,
        .multiband => level.Multiband,
        .microdynamics => master.Kingfisher,
        .clipper => master.Timberline,
        .bass_manager => master.Bedrock,
        .drum_bus => level.DrumBus,
        .console => Console,
        .loudness => Loudness,
        .preamp => Preamp,
        .filter_cube => Geode,
        .tuned_bands => Rainbow,
        .memory_scramble => Packrat,
        .bit_logic => Termite,
        .garnet => Garnet,
        .sapphire => Sapphire,
        .amethyst => Amethyst,
        .tape_machine => @import("tape.zig"),
        .saturator => tone.Saturator,
        .pedal => tone.Pedal,
        .fuzz_pedals => @import("porcupine.zig"),
        .tube_amp => Elk,
        .mic_cabinet => @import("hollow.zig"),
        .twin_buttes => twins.Buttes,
        .two_whales => twins.Whales,
        .echo_canyon => Canyon,
        .oil_can => OilCan,
        .horizon80 => Horizon80,
        .chamber => Chamber,
        .vesper80 => Vesper80,
        .ecofx4 => @import("80s/ECOFX4/native.zig"),
        .harmonize80 => @import("80s/Harmonize80/harmonize.zig"),
        .copper_air80 => @import("80s/CopperAir80/copper_air.zig"),
        .cut_bloom80 => @import("80s/CutBloom80/cut_bloom.zig"),
        .dusk_choir80 => @import("80s/DuskChoir80/dusk_choir.zig"),
        .reel_mist80 => @import("80s/ReelMist80/reel_mist.zig"),
        .tide_relay80 => @import("80s/TideRelay80/tide_relay.zig"),
        .fuzz701 => @import("Pedals/70s/fuzz701.zig"),
        .wah701 => @import("Pedals/70s/wah701.zig"),
        .loop_loom => LoopLoom,
        .fang_x => @import("Pedals/Modern/FangX/fang_x.zig"),
        .lathe => @import("lathe.zig"),
        .cinder_x => @import("Pedals/Modern/CinderX/cinder_x.zig"),
        .spiral_d2 => @import("Pedals/Modern/SpiralD2/spiral_d2.zig"),
        .velvet_sky80 => @import("80s/VelvetSky80/velvet_sky.zig"),
        .arc_flange80 => @import("80s/ArcFlange80/arc_flange.zig"),
        .boost701 => @import("Pedals/70s/boost701.zig"),
        .fuzz702 => @import("Pedals/70s/fuzz702.zig"),
        .fuzz703 => @import("Pedals/70s/fuzz703.zig"),
        .drive701 => @import("Pedals/70s/drive701.zig"),
        .vibe701 => @import("Pedals/70s/vibe701.zig"),
        .chorus701 => @import("Pedals/70s/chorus701.zig"),
        .canal_loop80 => @import("80s/CutBloom80/canal_loop.zig"),
        .glass_nave80 => @import("80s/Space80/glass_nave.zig"),
        .cricket => Cricket,
        .mockingbird => @import("mockingbird.zig"),
        .crusher => tone.Crusher,
        .erosion => tone.Erosion,
        .chorus => motion.Chorus,
        .bbd_chorus => @import("bucket.zig"),
        .phaser => motion.Phaser,
        .auto_pan => motion.AutoPan,
        .shifter => motion.Shifter,
        .echo => space.Echo,
        .pollen => Pollen,
        .reverb => space.Reverb,
        .beat_repeat => space.BeatRepeat,
        .cl1_memory => @import("cl1_memory.zig"),
        .cl1_repeat => @import("cl1_repeat.zig"),
        .ricochet => @import("ricochet.zig"),
        .flecks => @import("flecks.zig"),
        .resonators => pitch.Resonators,
        .body => pitch.Body,
        .vocoder => pitch.Vocoder,
        .vox330 => Vox330,
        .howler => Howler,
        .nightingale => Nightingale,
        .dawn => Dawn,
        .kelpie => Kelpie,
        .still_water => Still,
        .denoiser => Hush,
        .pitch_map => Concord,
        .tape_wobble => Warble,
        .kiln => Kiln,
        .foghorn => Foghorn,
        .utterance => Utterance,
        .narrator => Narrator,
        .z1_chain => Z1Chain,
        .crystal_caves => Cave,
        .c4_forge => @import("c4.zig"),
        .d1_pressure => @import("d1.zig"),
        .c3_dynamics => @import("c3.zig"),
        .c2_saturation => @import("c2.zig"),
        .rev => @import("rev.zig"),
        .great_basin => Basin,
        .cistern => @import("cistern.zig"),
        .frozen_lake => Lake,
        .hot_spring => Spring,
        .fossil => Fossil,
        .flanger => motion.Flanger,
        .jet_stream => JetStream,
        .tall_grass => TallGrass,
        .twin_delay => @import("delay.zig"),
        .wolf_space => Wolf,
        .elder_bus => Elder,
    };
}
/// Nothing that comes out is louder than this, whatever the settings.
const loudest = 64;

pub fn Effect(comptime kind: Kind) type {
    const T = Type(kind);
    return struct {
        state: T,
        mix: f32 = -1,
        const Self = @This();
        pub const info: Info = T.info;
        const own = T.info.params.len;
        // Published MIX can stay at its old automation address when new
        // settings follow it. Most effects use the automatic final slot.
        const embedded_mix = @hasDecl(T, "mix_index");
        /// The settings of the effect, then the ones that all have.
        pub const list = blk: {
            var a: [own + 2]Param = undefined;
            var n = own;
            @memcpy(a[0..own], T.info.params);
            if (T.info.cv != null and !T.info.whole) {
                a[n] = dsp.range("CV AMT", -100, 100, 50);
                n += 1;
            }
            if (embedded_mix) {
                const mix = T.info.params[T.mix_index];
                if (!std.mem.eql(u8, mix.name, "MIX") or mix.initial != T.info.mix.?) @compileError("inconsistent MIX slot");
            } else if (T.info.mix) |m| {
                a[n] = dsp.knob("MIX", m);
                n += 1;
            }
            break :blk a[0..n].*;
        };
        /// The rack and external hosts must agree even when new controls follow MIX.
        pub const mix_slot: ?usize = if (embedded_mix) T.mix_index else if (T.info.mix != null) list.len - 1 else null;
        pub fn create(alloc: std.mem.Allocator, rate: f32) !*Self {
            const s = try alloc.create(Self);
            errdefer alloc.destroy(s);
            s.* = .{ .state = if (@hasDecl(T, "init")) try T.init(alloc, rate) else .{} };
            return s;
        }
        pub fn destroy(s: *Self, alloc: std.mem.Allocator) void {
            if (@hasDecl(T, "deinit")) s.state.deinit(alloc);
            alloc.destroy(s);
        }
        pub fn behind(values: []const f32, rate: f32) u32 {
            return if (@hasDecl(T, "behind")) T.behind(.{ .v = values[0..own] }, rate) else 0;
        }
        pub fn begin(s: *Self, values: []const f32, clock: *const Clock) void {
            s.state.begin(.{ .v = values[0..own] }, clock);
        }
        pub fn run(s: *Self, values: []const f32, in: *const In, out: []Pair, env: ?[]f32) void {
            const amount = if (T.info.whole) 1 else if (T.info.cv != null) values[own] * 0.01 else 0;
            const target = if (mix_slot) |i| values[i] * 0.01 else 1;
            const from = if (s.mix < 0) target else s.mix;
            const step = (target - from) / @as(f32, @floatFromInt(in.clock.frames));
            const mixes = @hasDecl(T, "mix");
            if (mixes) s.state.gather(in.parts);
            for (out, 0..) |*y, i| {
                const x = in.audio[i];
                const cv = if (in.cv) |c| std.math.clamp(c[i] * amount, -8, 8) else 0;
                const wet = if (mixes) s.state.mix(x, in.parts, i) else s.state.tick(x, if (in.side) |side| side[i] else both(0), cv);
                if (T.info.mix != null) {
                    s.mix = std.math.clamp((if (s.mix < 0) target else s.mix) + step, 0, 1);
                    if (step == 0) s.mix = target;
                    const dry = if (@hasDecl(T, "dry")) s.state.dry(x) else x;
                    y.* = dry * both(1 - s.mix) + wet * both(s.mix);
                } else y.* = wet;
                // NaN fails the comparison too.
                if (!(dsp.loudest(y.*) <= loudest)) y.* = if (std.math.isNan(y[0]) or std.math.isNan(y[1])) both(0) else dsp.limit(y.*, loudest);
                if (T.info.env != null) if (env) |e| {
                    e[i] = s.state.env;
                };
            }
        }
    };
}
/// What arrives at the jacks. Those without a cable are null. `parts` are the cables
/// that `audio` is the sum of, for what mixes them itself.
pub const In = struct { audio: []const Pair, parts: []const Console.Part = &.{}, side: ?[]const Pair = null, cv: ?[]const f32 = null, clock: *const Clock };
pub const Fx = blk: {
    const kinds = std.enums.values(Kind);
    var types: [kinds.len]type = undefined;
    var names: [kinds.len][]const u8 = undefined;
    for (kinds, &types, &names) |k, *t, *n| {
        t.* = *Effect(k);
        n.* = @tagName(k);
    }
    break :blk @Union(.auto, Kind, &names, &types, &@splat(.{}));
};
/// A program may have only some of them, and says so in its root file. A plug-in for an MPC
/// does, so that it does not carry the others along.
fn here(comptime kind: Kind) bool {
    const root = @import("root");
    return !@hasDecl(root, "has") or root.has(@tagName(kind));
}
pub fn create(alloc: std.mem.Allocator, kind: Kind, rate: f32) !Fx {
    switch (kind) {
        inline else => |k| return if (comptime here(k)) @unionInit(Fx, @tagName(k), try Effect(k).create(alloc, rate)) else error.LeftOut,
    }
}
pub fn destroy(fx: Fx, alloc: std.mem.Allocator) void {
    switch (fx) {
        inline else => |e, k| if (comptime here(k)) e.destroy(alloc),
    }
}
/// Once per block, before `run`. The values are in the order of `params`.
pub fn begin(fx: Fx, values: []const f32, clock: *const Clock) void {
    switch (fx) {
        inline else => |e, k| if (comptime here(k)) e.begin(values, clock),
    }
}
/// Any part of the block. It may come in one piece or frame by frame.
pub fn run(fx: Fx, values: []const f32, in: *const In, out: []Pair, env: ?[]f32) void {
    switch (fx) {
        inline else => |e, k| if (comptime here(k)) e.run(values, in, out, env),
    }
}
/// How many frames later the sound comes out than it goes in.
pub fn behind(kind: Kind, values: []const f32, rate: f32) u32 {
    return switch (kind) {
        inline else => |k| Effect(k).behind(values, rate),
    };
}
pub fn info(kind: Kind) *const Info {
    return switch (kind) {
        inline else => |k| &Effect(k).info,
    };
}
pub fn params(kind: Kind) []const Param {
    return switch (kind) {
        inline else => |k| &Effect(k).list,
    };
}
test {
    _ = @import("studio.zig");
    _ = @import("heirloom.zig");
    _ = OilCan;
    _ = Chamber;
    _ = Vesper80;
    _ = Type(.ecofx4);
    _ = Type(.harmonize80);
    _ = Type(.copper_air80);
    _ = Type(.cut_bloom80);
    _ = Type(.dusk_choir80);
    _ = Type(.reel_mist80);
    _ = Type(.glass_nave80);
    _ = Type(.canal_loop80);
    _ = Type(.tide_relay80);
    _ = Type(.fuzz701);
    _ = Type(.wah701);
    _ = Type(.loop_loom);
    _ = Type(.fang_x);
    _ = Type(.lathe);
    _ = Type(.cinder_x);
    _ = Type(.spiral_d2);
    _ = Type(.velvet_sky80);
    _ = Type(.arc_flange80);
    _ = Type(.boost701);
    _ = Type(.fuzz702);
    _ = Type(.fuzz703);
    _ = Type(.drive701);
    _ = Type(.vibe701);
    _ = Type(.chorus701);
    _ = Horizon80;
    _ = JetStream;
    _ = Loudness;
    _ = Utterance;
    _ = Narrator;
    _ = @import("tests.zig");
    _ = @import("sway_tests.zig");
    _ = @import("reverb_tests.zig");
    _ = @import("pollen_tests.zig");
    _ = @import("ricochet.zig");
    _ = @import("flecks.zig");
    _ = @import("drive_tests.zig");
    _ = @import("amps_tests.zig");
    _ = @import("gap_tests.zig");
    _ = @import("gem_tests.zig");
    _ = @import("hush_tests.zig");
    _ = @import("concord_tests.zig");
    _ = @import("warble_tests.zig");
    _ = @import("kiln_tests.zig");
    _ = RevFit;
    _ = BasinFit;
    _ = @import("press_tests.zig");
    _ = @import("west_tests.zig");
    _ = @import("voice_tests.zig");
    _ = @import("star_tests.zig");
}
