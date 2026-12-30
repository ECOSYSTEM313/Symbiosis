//! The devices that go onto an MPC. Its projects find a plug-in by the name and the four
//! letters it has here, so neither may ever change, whatever the device is called in the
//! DAW by then. It needs nothing but the standard library, because `build.zig` reads it
//! as well.
const std = @import("std");

pub const Page = struct {
    /// What stands on the key below the screen.
    tab: []const u8,
    /// The setting of the device that comes first on it, by its name.
    first: []const u8,
};
pub const Entry = struct {
    word: []const u8,
    name: []const u8,
    instrument: bool = false,
    /// For the small screen of an MPC Sample, which only has effects.
    short: []const u8 = "",
    /// Its three knobs, and the same three with SHIFT. Another word than the one of the
    /// setting comes after a `=`. None at all is an empty place.
    knobs: [6][]const u8 = @splat(""),
    /// Sixteen settings are on each page. Without a list here, they simply follow.
    pages: []const Page = &.{},
};
pub const About = struct { word: []const u8, name: []const u8, id: [4]u8, instrument: bool };
/// An MPC looks for the folder of a plug-in by who made it and what it is called.
pub const folder = "Symbiosis - VST - ";
pub fn find(word: []const u8) ?*const Entry {
    return for (&all) |*e| {
        if (std.mem.eql(u8, e.word, word)) break e;
    } else null;
}
pub fn aboutOf(comptime word: []const u8) About {
    @setEvalBranchQuota(100_000);
    const e = comptime find(word) orelse @compileError(word ++ " is not on the list");
    return .{ .word = word, .name = e.name, .id = codeOf(word), .instrument = e.instrument };
}
/// What a device was first called, where that is another word. Its code follows from
/// that one, as in the plug-ins. The same as `retired_kinds` in `rack/module.zig`,
/// which a test holds it to, for the build reads this file and nothing else.
pub const first_words = [_][2][]const u8{
    .{ "burst_gate", "sapsucker" },
    .{ "melody_walker", "bowerbird" },
    .{ "quad_phase_lfo", "water_strider" },
    .{ "twin_tied_filter", "damselfly" },
    .{ "dual_scope", "osprey" },
    .{ "coin_gate", "jay" },
    .{ "volt_recorder", "parrot" },
    .{ "clock_multiplier", "nuthatch" },
    .{ "five_band_comp", "badlands" },
    .{ "tube_amp", "bull_elk" },
    .{ "drawn_steps", "caterpillar" },
    .{ "filter_cube", "geode" },
    .{ "spectral_freeze", "hoarfrost" },
    .{ "mic_cabinet", "hollow_log" },
    .{ "vintage_comp", "old_badger" },
    .{ "time_bender", "oxbow" },
    .{ "memory_scramble", "packrat" },
    .{ "fuzz_pedals", "porcupine" },
    .{ "tuned_bands", "rainbow" },
    .{ "passive_eq", "sandstone" },
    .{ "bit_logic", "termite" },
    .{ "spectral_comp", "tundra" },
    .{ "drawn_ducker", "undertow" },
    .{ "dual_compressor", "wolverine" },
};
pub fn firstWord(word: []const u8) []const u8 {
    for (first_words) |x| if (std.mem.eql(u8, x[0], word)) return x[1];
    return word;
}
/// The same four letters as in `plug/shelf.zig`.
pub fn codeOf(word: []const u8) [4]u8 {
    const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
    var n = std.hash.Fnv1a_64.hash(firstWord(word));
    var out: [4]u8 = undefined;
    for (&out, [_]u64{ 26, 62, 62, 62 }) |*c, room| {
        c.* = letters[@intCast(n % room)];
        n /= room;
    }
    return out;
}

fn effect(word: []const u8, name: []const u8, short: []const u8, knobs: [6][]const u8) Entry {
    return .{ .word = word, .name = name, .short = short, .knobs = knobs };
}
fn paged(e: Entry, pages: []const Page) Entry {
    var x = e;
    x.pages = pages;
    return x;
}
fn synth(word: []const u8, name: []const u8) Entry {
    return .{ .word = word, .name = name, .instrument = true };
}
const amp = [_]Page{ .{ .tab = "BOTH", .first = "MODE" }, .{ .tab = "AMP A", .first = "AMP A" }, .{ .tab = "PARTS A", .first = "PREAMP A" }, .{ .tab = "AMP B", .first = "AMP B" }, .{ .tab = "PARTS B", .first = "PREAMP B" } };

/// New ones come at the end of their kind.
pub const all = [_]Entry{
    // Tone.
    paged(effect("eq8", "Eight Peaks EQ", "Eight Peaks", .{ "GAIN 1=Low", "GAIN 2=Low Mid", "GAIN 3=Mid", "GAIN 4=High", "MODEL", "OUT DB" }), &.{ .{ .tab = "1 - 4", .first = "TYPE 1" }, .{ .tab = "5 - 8", .first = "TYPE 5" }, .{ .tab = "OUT", .first = "OUT DB" } }),
    effect("eq3", "Three Rivers EQ", "Three Rivers", .{ "LOW", "MID", "HIGH", "LOW HZ", "HIGH HZ", "MODEL" }),
    effect("passive_eq", "Passive EQ", "Passive EQ", .{ "LOW LIFT", "MID DB", "HI LIFT=High", "LOW CUT", "MID HZ=Mid Hz", "TOP CUT" }),
    effect("auto_filter", "Moon Tide Filter", "Moon Tide", .{ "CUTOFF", "RESO", "MODE", "LFO AMT=LFO", "LFO HZ=LFO Rate", "DRIVE" }),
    paged(effect("filter_bank", "Causeway Fixed Filters", "Causeway", .{ "SHIFT", "DEPTH", "MIX", "PATTERN", "STEP HZ=Rate", "LOW" }), &.{ .{ .tab = "BANDS", .first = "LOW" }, .{ .tab = "PATTERN", .first = "COILS" } }),
    effect("filter_cube", "Filter Cube", "Filter Cube", .{ "X", "Y", "Z", "CUBE", "FREQ", "RESO" }),
    paged(effect("tuned_bands", "Tuned Bands", "Tuned Bands", .{ "ROOT", "RING MS", "MIX", "TUNED", "SHIFT", "DEPTH" }), &.{ .{ .tab = "MAIN", .first = "TUNED" }, .{ .tab = "BANDS", .first = "L 1" } }),
    effect("utility", "Compass Level and Width", "Compass", .{ "GAIN DB", "WIDTH", "PAN", "BASS MONO=Mono", "BASS HZ=Bass Hz", "SOURCE" }),
    // Dynamics.
    effect("compressor", "Boa Compressor", "Boa Comp", .{ "THRESH", "RATIO", "GAIN DB", "ATTACK", "RELEASE", "MIX" }),
    effect("vintage_comp", "Vintage Comp", "Vintage Comp", .{ "THRESH", "RATIO", "COLOR", "CELL", "ATTACK", "RELEASE" }),
    paged(effect("dual_compressor", "Dual Compressor Two Compressors", "Dual Comp", .{ "THRESH A=Thresh A", "THRESH B=Thresh B", "GAIN DB", "CELL A=Cell A", "CELL B=Cell B", "DRY" }), &.{ .{ .tab = "A AND B", .first = "ROUTE" }, .{ .tab = "BOTH", .first = "DRY" } }),
    paged(effect("five_band_comp", "Five-Band Comp 5-band Comp", "5-Band Comp", .{ "AMOUNT", "QUICK", "GAIN DB", "BACK", "COLOR", "LINK" }), &.{ .{ .tab = "BANDS 1-3", .first = "EDGE 1" }, .{ .tab = "BANDS 4-5", .first = "CELL 4" }, .{ .tab = "ALL", .first = "QUICK" } }),
    effect("spectral_comp", "Spectral Comp", "Spec Comp", .{ "AMOUNT", "LINE DB=Line", "MIX", "TILT", "SHARP", "MODE" }),
    effect("river_stone", "River Stone Peak Smoother", "River Stone", .{ "DEPTH", "SHARP", "MIX", "FROM HZ=From", "TO HZ=To", "MODE" }),
    paged(effect("drawn_ducker", "Drawn Ducker Drawn Ducking", "Drawn Ducker", .{ "DEPTH DB=Depth", "TIME MS=Time", "EVERY", "LASTS", "SOFT MS=Soft", "MIX" }), &.{ .{ .tab = "MAIN", .first = "START" }, .{ .tab = "CURVE", .first = "S 1" } }),
    effect("gate", "Drawbridge Gate", "Drawbridge", .{ "THRESH", "RELEASE", "FLOOR", "ATTACK", "HOLD", "RETURN" }),
    effect("limiter", "Firmament Limiter", "Firmament", .{ "GAIN DB", "CEILING", "RELEASE", "SPLIT", "AUTO", "" }),
    effect("microdynamics", "Kingfisher Microdynamics", "Kingfisher", .{ "ATTACK", "SUSTAIN", "MIX", "BASS", "MID", "HIGH" }),
    effect("clipper", "Timberline Clipper", "Timberline", .{ "DRIVE DB", "CEILING", "SOFT", "KEEP", "FROM HZ=From", "MIX" }),
    effect("bass_manager", "Bedrock Bass Management", "Bedrock", .{ "SUB", "HARMONIC", "MONO HZ=Mono", "CUT HZ=Cut", "FROM HZ=From", "OUT DB" }),
    paged(effect("multiband", "Chimera 3-band Comp", "Chimera", .{ "AMOUNT", "TIME", "OUT DB", "LOW DB", "MID DB", "HIGH DB" }), &.{ .{ .tab = "MAIN", .first = "AMOUNT" }, .{ .tab = "BANDS", .first = "LOW DOWN" } }),
    effect("drum_bus", "Stampede Drum Punch", "Stampede", .{ "DRIVE", "TRANSIENT=Punch", "BOOM", "CRUNCH", "BOOM HZ=Boom Hz", "OUT DB" }),
    // Drive.
    effect("console", "Confluence Console", "Confluence", .{ "DRIVE DB", "SPREAD", "MIX", "CONSOLE", "SAG", "OUT DB" }),
    paged(effect("preamp", "Glowworm Preamp", "Glowworm", .{ "DRIVE DB", "BIAS", "MIX", "CIRCUIT", "STAGES", "OUT DB" }), &.{ .{ .tab = "MAIN", .first = "CIRCUIT" }, .{ .tab = "MORE", .first = "FEEDBACK" } }),
    effect("tape_machine", "Lodestone Tape Machine", "Lodestone", .{ "DRIVE DB", "WOW", "MIX", "SPEED", "BUMP", "AGE" }),
    effect("saturator", "Hearth Saturation", "Hearth", .{ "DRIVE DB", "BIAS", "MIX", "CURVE", "COLOR DB=Color", "OUT DB" }),
    effect("pedal", "Rust Dragon Drive and Fuzz", "Rust Dragon", .{ "GAIN", "MID", "OUT DB", "TYPE", "BASS", "TREBLE" }),
    effect("fuzz_pedals", "Fuzz Pedals Circuit Pedals", "Fuzz Pedals", .{ "GAIN", "TONE", "OUT DB", "CIRCUIT", "PICKUP", "" }),
    effect("tube_amp", "Tube Amp Amplifier", "Tube Amp", .{ "GAIN", "TREBLE", "MASTER", "MODEL", "BASS", "MID" }),
    effect("mic_cabinet", "Mic Cabinet Speaker Cabinet", "Mic Cabinet", .{ "CAB", "EDGE", "MIX", "MIC", "DIST CM=Distance", "ROOM" }),
    paged(effect("twin_buttes", "Twin Buttes Guitar Amps", "Twin Buttes", .{ "GAIN A=Gain A", "GAIN B=Gain B", "BLEND", "AMP A=Amp A", "AMP B=Amp B", "OUT DB" }), &amp),
    paged(effect("two_whales", "Two Whales Bass Amps", "Two Whales", .{ "GAIN A=Gain A", "GAIN B=Gain B", "BLEND", "AMP A=Amp A", "AMP B=Amp B", "OUT DB" }), &amp),
    effect("wildfire", "Wildfire 3-band Drive", "Wildfire", .{ "LOW DB", "MID DB", "HIGH DB", "SHAPE", "MIX", "OUT DB" }),
    effect("crusher", "Crusher", "Crusher", .{ "RATE HZ=Rate", "BITS", "MIX", "JITTER", "PRE CUT", "POST CUT" }),
    paged(effect("bit_logic", "Bit Logic", "Bit Logic", .{ "AMOUNT", "RATE HZ=Rate", "MIX", "CODE", "LOGIC", "TONE HZ" }), &.{ .{ .tab = "MAIN", .first = "CODE" }, .{ .tab = "BITS", .first = "BIT 1" } }),
    effect("erosion", "Dust Devil Noise and Grit", "Dust Devil", .{ "AMOUNT", "FREQ", "WIDTH", "TYPE", "MIX", "" }),
    // Motion.
    effect("chorus", "Murmuration Chorus", "Murmuration", .{ "RATE HZ=Rate", "DEPTH", "MIX", "MODE", "FEEDBACK", "WIDTH" }),
    effect("bbd_chorus", "Bucket Chorus", "Bucket Chor", .{ "RATE HZ=Rate", "DEPTH", "MIX", "MODE", "DELAY MS=Delay", "NOISE" }),
    effect("flanger", "Jetstream Flanger", "Jetstream", .{ "RATE HZ=Rate", "FEEDBACK", "MIX", "MANUAL MS=Manual", "DEPTH", "MODE" }),
    effect("phaser", "Quicksilver Phaser", "Quicksilver", .{ "RATE HZ=Rate", "DEPTH", "MIX", "CENTER", "FEEDBACK", "NOTCHES" }),
    effect("auto_pan", "Weathervane Pan and Tremolo", "Weathervane", .{ "AMOUNT", "RATE HZ=Rate", "PHASE", "SYNC", "SHAPE", "OFFSET" }),
    effect("maple_seed", "Maple Seed Turning Speaker", "Maple Seed", .{ "SPEED", "DRIVE", "MIX", "BALANCE", "NEAR", "INERTIA" }),
    paged(effect("drawn_steps", "Drawn Steps", "Drawn Steps", .{ "AMOUNT", "GLIDE", "MIX", "MOVES", "STEP", "STEPS" }), &.{ .{ .tab = "MAIN", .first = "MOVES" }, .{ .tab = "STEPS", .first = "S 1" } }),
    effect("shifter", "Passing Star Frequency Shift", "Passing Star", .{ "FREQ", "FINE HZ=Fine", "MIX", "MODE", "FEEDBACK", "TIME MS=Time" }),
    paged(effect("jet_stream", "Jet Stream Two Flangers", "Jet Stream", .{ "MANUAL A=Manual A", "MANUAL B=Manual B", "MIX", "MODEL A=Model A", "MODEL B=Model B", "BALANCE" }), &.{ .{ .tab = "BOTH", .first = "MODEL A" }, .{ .tab = "ENGINES", .first = "RATE A" }, .{ .tab = "MORE", .first = "PHASE B" } }),
    paged(effect("tall_grass", "Tall Grass Modular Chorus", "Tall Grass", .{ "DEPTH A=Depth A", "DEPTH B=Depth B", "MIX", "MODEL A=Model A", "MODEL B=Model B", "BLEND" }), &.{ .{ .tab = "CHORUS A", .first = "MODEL A" }, .{ .tab = "CHORUS B", .first = "MODEL B" }, .{ .tab = "BOTH", .first = "ROUTING" } }),
    // Echo and space.
    effect("echo", "Lost Valley Echo", "Lost Valley", .{ "SYNC", "FEEDBACK", "MIX", "MODE", "TIME MS=Time", "HIGH CUT" }),
    paged(effect("twin_delay", "Twin Delay", "Twin Delay", .{ "SYNC L=Left", "FEEDBACK", "MIX", "MACHINE", "SYNC R=Right", "HIGH CUT" }), &.{ .{ .tab = "MAIN", .first = "MACHINE" }, .{ .tab = "TONE", .first = "LOW CUT" } }),
    paged(effect("pollen", "Pollen Grain Echo", "Pollen", .{ "TIME MS=Time", "DENSITY", "MIX", "PITCH", "FEEDBACK", "FREEZE" }), &.{ .{ .tab = "CLOUD", .first = "SYNC" }, .{ .tab = "TONE", .first = "WINDOW" } }),
    effect("echo_canyon", "Echo Canyon Tape Echo", "Echo Canyon", .{ "TIME MS=Time", "FEEDBACK", "MIX", "HEADS", "WOW", "DRIVE" }),
    effect("cricket", "Cricket Multitap Echo", "Cricket", .{ "TAPS", "SHAPE", "MIX", "PATTERN", "SYNC", "TILT" }),
    effect("mockingbird", "Mockingbird Pitch Echo", "Mockingbird", .{ "INTERVAL", "FEEDBACK", "MIX", "SYNC", "CHORD", "DETUNE" }),
    effect("reverb", "Sunken Temple Reverb", "Sunken Templ", .{ "DECAY MS=Decay", "SIZE", "MIX", "PRE MS=Pre", "HIGH CUT", "FREEZE" }),
    paged(effect("crystal_caves", "Crystal Caves Reverb", "Cryst Caves", .{ "SIZE", "DECAY", "LEVEL=Mix", "MODEL", "SHIMMER", "FREEZE" }), &.{ .{ .tab = "ROOM", .first = "MODEL" }, .{ .tab = "COLOR", .first = "DUCK" } }),
    paged(effect("great_basin", "Great Basin Hall", "Great Basin", .{ "MID S=Decay", "SIZE", "MIX", "LOW S=Low", "HIGH S=High", "FREEZE" }), &.{ .{ .tab = "DECAY", .first = "LOW S" }, .{ .tab = "ROOM", .first = "ROOM W" } }),
    effect("cistern", "Cistern Vintage Tank", "Cistern", .{ "DECAY S=Decay", "SIZE", "MIX", "ERA", "DAMP HZ=Damp", "FREEZE" }),
    effect("frozen_lake", "Frozen Lake Plate", "Frozen Lake", .{ "DECAY S=Decay", "DAMP HZ=Damp", "MIX", "METAL", "THICK MM=Thick", "PRE MS=Pre" }),
    effect("hot_spring", "Hot Spring Tank", "Hot Spring", .{ "DECAY S=Decay", "TENSION", "MIX", "TANK", "DRIVE", "TONE HZ" }),
    effect("fossil", "Fossil Convolution", "Fossil", .{ "SPACE", "LENGTH", "MIX", "STRETCH", "PRE MS=Pre", "REVERSE" }),
    effect("spectral_freeze", "Spectral Freeze", "Spec Freeze", .{ "FREEZE", "BLUR", "MIX", "SMEAR", "DRIFT", "ECHO" }),
    effect("beat_repeat", "Rattlesnake Stutter", "Rattlesnake", .{ "GRID", "CHANCE", "INTERVAL", "GATE", "PITCH", "DECAY" }),
    effect("memory_scramble", "Memory Scramble", "Mem Scramble", .{ "CHANCE", "PARTS", "MIX", "SYNC", "DOES", "BITS" }),
    effect("time_bender", "Time Bender", "Time Bender", .{ "SPEED", "BRAKE", "MIX", "MODE", "LENGTH", "RUN" }),
    effect("oil_can", "Oil Can Drum Delay", "Oil Can", .{ "TIME MS=Time", "FEEDBACK", "MIX", "VISCOSITY=Viscous", "WOBBLE", "TONE" }),
    effect("chamber", "Echo Chamber Tile Room", "Echo Chamber", .{ "DECAY MS=Decay", "DISTANCE", "MIX", "ROOM", "DAMP", "PRE DELAY=Pre" }),
    effect("vesper80", "Vesper 80 Reverb", "Vesper 80", .{ "DECAY MS=Decay", "SIZE", "MIX", "MODE", "ERA", "COLOR" }),
    effect("horizon80", "Horizon 80 Delay", "Horizon 80", .{ "TIME MS=Time", "FEEDBACK", "MIX", "MODE", "TONE", "DUCK" }),
    // Pitch.
    effect("resonators", "Wind Harp Tuned Strings", "Wind Harp", .{ "NOTE", "DECAY MS=Decay", "MIX", "COLOR", "WIDTH", "FINE" }),
    effect("cobweb", "Cobweb Singing Strings", "Cobweb", .{ "NOTE", "RING MS=Ring", "MIX", "TUNING", "DAMP", "BUZZ" }),
    effect("body", "Sarcophagus Resonant Body", "Sarcophagus", .{ "NOTE", "DECAY MS=Decay", "MIX", "TYPE", "BRIGHT", "DAMP" }),
    // Whole strips.
    effect("wolf_space", "Wolf 16 Echo", "Wolf 16 Echo", .{ "ECHO", "FEEDBACK", "REVERB", "SPACE", "TONE", "MEMORY" }),
    effect("elder_bus", "Box Elder Bus", "Box Elder", .{ "DELAY", "REVERB", "CUTOFF", "SYNC", "DLY FB=Feedback", "SIZE" }),
    paged(effect("z1_chain", "Z1 Chain", "Z1 Chain", .{ "CHORUS", "ECHO", "REVERB", "FEEDBACK", "ROOM", "DISTORT" }), &.{ .{ .tab = "ECHOES", .first = "CHORUS" }, .{ .tab = "DRIVE", .first = "DISTORT" } }),
    // Instruments. Each part of one has a page of its own.
    synth("sh101", "Vela 08 Bass Synth"),
    synth("analog", "Sol 01 Analog Synth"),
    synth("fm", "Ion 02 FM Synth"),
    synth("wavetable", "Prism 04 Wavetable Synth"),
    synth("string", "Lyra 07 String"),
    synth("chip", "Bit 09 Chip Synth"),
    synth("arcade", "Arc 10 Arcade FM"),
    synth("katydid", "Katydid 11 Pulsar Synth"),
    synth("reef", "Coral Reef 12 String Machine"),
    synth("driftwood", "Driftwood 17 Struck and Bowed"),
    synth("gossamer", "Gossamer 18 Modelled String"),
    synth("bulrush", "Bulrush 19 Blown Pipe"),
    synth("chameleon", "Chameleon 20 Sound Engines"),
    synth("delphi", "Delphi 31 Two-oscillator Synth"),
    synth("model_d", "Hydra 41 Transistor Synth"),
    synth("juno_dco", "Lyra 46 Pulse Synth"),
    synth("acid_vco", "Ion 47 Acid Bass"),
    synth("bluebell", "Bluebell 52 Electric Piano"),
    synth("ivory_gull", "Ivory Gull 53 Piano"),
    synth("helix", "Helix 71 Rotary Organ"),
    synth("vampyre", "Vampyre K01 Kick"),
    synth("mutant_snare", "Mutant K02 Snare"),
    synth("monster_hat", "Hat K05 Metallic Hat"),
    synth("butterfly_nest", "Nest K13 28 Drums"),
};

test "names fit where an MPC puts them, and no two are the same" {
    for (&all, 0..) |*a, i| {
        // The program may give 32 letters, and the folder leaves some of them out.
        try std.testing.expect(a.name.len > 0 and a.name.len <= 32 and a.short.len <= 12 and a.instrument == (a.short.len == 0));
        try std.testing.expect(std.mem.findAny(u8, a.name, "\"#@,;:<>*^|?\\/") == null);
        for (all[0..i]) |*b| {
            try std.testing.expect(!std.mem.eql(u8, a.word, b.word) and !std.mem.eql(u8, a.name, b.name));
            try std.testing.expect(!std.mem.eql(u8, &codeOf(a.word), &codeOf(b.word)));
            if (a.short.len > 0) try std.testing.expect(!std.mem.eql(u8, a.short, b.short));
        }
    }
}
