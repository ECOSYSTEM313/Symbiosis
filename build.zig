const std = @import("std");

pub fn build(b: *std.Build) !void {
    var wish = b.standardTargetOptionsQueryOnly(.{});
    // As hardware/ios/Info.plist says. Zig would ask for the newest iPads only.
    if ((wish.os_tag == .ios or wish.os_tag == .maccatalyst) and wish.os_version_min == null) wish.os_version_min = .{ .semver = .{ .major = 15, .minor = 0, .patch = 0 } };
    const target = b.resolveTargetQuery(wish);
    // Optimized unless somebody asks otherwise. A Debug build needs twice as long as
    // the sound that it makes lasts, so it cannot play.
    const optimize = b.option(std.builtin.Optimize, "optimize", "Debug, ReleaseSafe, ReleaseFast or ReleaseSmall. Without it: ReleaseSafe") orelse .safe;
    const mac = target.result.os.tag == .macos;
    const pd = (b.option(bool, "pd", "Play Pure Data patches in the app and in the Linux player") orelse true) and (mac or target.result.isGnuLibC());
    const gear = Parts.make(b, target, optimize);
    const mts = (b.option(bool, "mts", "Share the tuning of the song with plug-ins and other programs") orelse true) and mac;
    const engines, const music, const clip, const grain = .{ gear.engines, gear.music, gear.clip, gear.grain };
    const synth, const drums, const fx, const analog = .{ gear.synth, gear.drums, gear.fx, gear.analog };
    const theory, const midi, const words, const watershed = .{ gear.theory, gear.midi, gear.words, gear.watershed };
    const starling, const protein, const control = .{ gear.starling, gear.protein, gear.control };
    const app = module(b, "src/main.zig", target, optimize);
    // The same devices for other programs.
    const plug = module(b, "src/plug.zig", target, optimize);
    const plug_tests = module(b, "src/plug.zig", target, optimize);
    const plist = module(b, "src/plist.zig", target, .Debug);
    // Windows and Linux: the same songs, without a window so far.
    const drivers = module(b, "src/drivers/root.zig", target, optimize);
    drivers.link_libc = true;
    const player = module(b, "src/player.zig", target, optimize);
    const graph_bench = module(b, "src/bench_graph.zig", target, optimize);
    // Touchscreen tablets: a song of its own, and a surface for those of other computers.
    const tablet = module(b, "src/tablet.zig", target, optimize);
    player.addImport("drivers", drivers);
    if (target.result.os.tag == .windows) tablet.addImport("drivers", drivers);
    for ([_]*std.Build.Module{ app, plug, plug_tests, plist, player, graph_bench, tablet }) |m| {
        // Plug-ins always take their clock from the host.
        const options = b.addOptions();
        options.addOption(bool, "synq", m == app and mac);
        options.addOption(bool, "pd", (m == app or m == player) and pd);
        // Our own devices in other programs only follow.
        options.addOption(Tunings, "mts", if (!mts) .none else if (m == app) .both else if (m == plug or m == plug_tests) .client else .none);
        m.addOptions("options", options);
        if (m != plug) pocketSources(b, m);
        gear.give(m);
        m.addAnonymousImport("xd_library", .{ .root_source_file = b.path("hardware/minilogue-xd/catalog.zig") });
        proPanels(b, m);
        if (!mac) {
            m.link_libc = true;
            continue;
        }
        for ([_][]const u8{ "AppKit", "AudioToolbox", "CoreAudio", "CoreFoundation", "CoreGraphics", "CoreMIDI", "Foundation", "GameController", "IOSurface", "Metal" }) |name| m.linkFramework(name, .{});
        m.linkSystemLibrary("objc", .{});
    }
    if (mac) {
        app.linkSystemLibrary("xml2", .{ .use_pkg_config = .no });
        app.linkFramework("PDFKit", .{});
        // Both the app and hosted device editors compile the shared UI.
        app.linkFramework("IOKit", .{});
        app.linkFramework("CoreBluetooth", .{});
        // Only for its tests, where a whole Mac is on the other side.
        tablet.linkFramework("CoreBluetooth", .{});
        tablet.linkFramework("IOKit", .{});
        plug.linkFramework("IOKit", .{});
        plug_tests.linkFramework("IOKit", .{});
    }
    const kit = module(b, "src/fm1/kit.zig", b.graph.host, .Debug);
    for ([_]*std.Build.Module{ app, kit }) |m| {
        for ([_][]const u8{ "app.c", "app.h", "fm1.toml", "words.tsv" }) |name| {
            m.addAnonymousImport(b.fmt("board_{s}", .{name}), .{ .root_source_file = b.path(b.fmt("hardware/fm1/{s}", .{name})) });
        }
        m.addAnonymousImport("board_license", .{ .root_source_file = b.path("LICENSE") });
    }
    const stage_kit = b.addRunArtifact(b.addExecutable(.{ .name = "fm1-source", .root_module = kit }));
    stage_kit.addPassthruArgs();
    b.step("fm1-kit", "Write seven FM-1 projects into a new directory. Use -- DIRECTORY").dependOn(&stage_kit.step);
    @import("hardware/modular/kit.zig").build(b);
    app.addAnonymousImport("techno", .{ .root_source_file = b.path("tests/techno-8222.txt") });

    const exe = b.addExecutable(.{ .name = "Symbiosis", .root_module = app });
    const install = b.addInstallFile(exe.getEmittedBin(), "Symbiosis.app/Contents/MacOS/Symbiosis");
    if (mac) {
        const bridge = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
        bridge.addCSourceFile(.{ .file = b.path("hardware/minilogue-xd/transfer.c"), .flags = &.{"-std=c11"} });
        bridge.linkFramework("CoreMIDI", .{});
        bridge.linkFramework("CoreFoundation", .{});
        const helper = b.addExecutable(.{ .name = "xd-transfer", .root_module = bridge });
        install.step.dependOn(&b.addInstallFile(helper.getEmittedBin(), "Symbiosis.app/Contents/MacOS/xd-transfer").step);
        for (@import("hardware/minilogue-xd/catalog.zig").all[1..]) |voice| {
            const path = b.fmt("hardware/minilogue-xd/units/{s}.mnlgxdunit", .{voice.name});
            const resource = b.fmt("Symbiosis.app/Contents/Resources/{s}.mnlgxdunit", .{voice.name});
            install.step.dependOn(&b.addInstallFile(b.path(path), resource).step);
        }
    }
    if (mac) for (@import("src/app/help_cards.zig").all) |card| {
        const source = b.path(b.fmt("Docs/{s}.pdf", .{card.title()}));
        install.step.dependOn(&b.addInstallFile(source, b.fmt("Symbiosis.app/Contents/Resources/{s}.pdf", .{card.title()})).step);
    };
    if (pd) {
        for ([_]*std.Build.Module{ app, player }) |m| try pureData(b, m);
        install.step.dependOn(&b.addInstallFile((try b.dependencyLazy("pure_data", .{})).path("LICENSE.txt"), "Symbiosis.app/Contents/Resources/PURE-DATA-LICENSE.txt").step);
    }
    if (mts) {
        for ([_]bool{ false, true }) |leads| try oddsound(b, app, leads, false);
        try oddsound(b, plug_tests, false, false);
        const esp = try b.dependencyLazy("mts_esp", .{});
        install.step.dependOn(&b.addInstallFile(esp.path("libMTS/Mac/x86_64_ARM/libMTS.dylib"), "Symbiosis.app/Contents/Frameworks/libMTS.dylib").step);
        install.step.dependOn(&b.addInstallFile(esp.path("LICENSE"), "Symbiosis.app/Contents/Resources/MTS-ESP-LICENSE.txt").step);
    }
    for ([_][2][]const u8{
        .{ "Info.plist", "Info.plist" },
        .{ "hardware/minilogue-xd/Symbiosis.mnlgxdunit", "Resources/Symbiosis.mnlgxdunit" },
        .{ "LICENSE", "Resources/LICENSE.txt" },
        .{ "src/cl1/LICENSE.txt", "Resources/CL1-LICENSE.txt" },
        .{ "src/fm1/felucca/LICENSE", "Resources/FELUCCA-LICENSE.txt" },
        .{ "src/grain/LICENSE", "Resources/GRAIN-LICENSE.txt" },
        .{ "src/app/assets/FONT-LICENSE.txt", "Resources/FONT-LICENSE.txt" },
        .{ "src/app/assets/SIGNS-LICENSE.txt", "Resources/SIGNS-LICENSE.txt" },
        .{ "src/words/WORDS-LICENSE.txt", "Resources/WORDS-LICENSE.txt" },
        .{ "src/rack/plugin/CLAP-LICENSE.txt", "Resources/CLAP-LICENSE.txt" },
        .{ "src/rack/plugin/VST3-LICENSE.txt", "Resources/VST3-LICENSE.txt" },
    }) |file| install.step.dependOn(&b.addInstallFile(b.path(file[0]), b.fmt("Symbiosis.app/Contents/{s}", .{file[1]})).step);
    install.step.dependOn(&b.addInstallFile(b.dependency("zig_mp3", .{}).path("LICENSES/MIT.txt"), "Symbiosis.app/Contents/Resources/ZIG-MP3-LICENSE.txt").step);
    if (mac) network(b, &install.step);
    const sign = b.addSystemCommand(&.{ "/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none" });
    sign.addDirectoryArg(.{ .relative = .{ .base = .install_prefix, .sub_path = "Symbiosis.app" } });
    sign.step.dependOn(&install.step);
    b.getInstallStep().dependOn(&sign.step);

    try guest(b, plug, plist, mts);
    const without = b.addExecutable(.{
        .name = "symbiosis-player",
        .root_module = player,
        // Linked into itself it could not open the sound library of the system.
        .linkage = if (target.result.os.tag == .linux) .dynamic else null,
    });
    const alone = b.addInstallArtifact(without, .{});
    b.step("player", "Build the performance player. Add -Dtarget=x86_64-windows or x86_64-linux-gnu").dependOn(&alone.step);
    // Its terms ask for this wherever the program goes.
    alone.step.dependOn(&b.addInstallFile(b.dependency("zig_mp3", .{}).path("LICENSES/MIT.txt"), "share/doc/symbiosis/ZIG-MP3-LICENSE.txt").step);
    if (pd) alone.step.dependOn(&b.addInstallFile((try b.dependencyLazy("pure_data", .{})).path("LICENSE.txt"), "share/doc/symbiosis/PURE-DATA-LICENSE.txt").step);

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run without installing. Add -- help to list the commands").dependOn(&run.step);

    const bench = b.addRunArtifact(b.addExecutable(.{ .name = "bench-graph", .root_module = graph_bench }));
    bench.addPassthruArgs();
    b.step("bench-graph", "Measure graph compilation and six DJ decks without opening an audio device").dependOn(&bench.step);

    const all = b.step("test", "Run every test");
    const quick = b.step("test-app", "Test the rack, the clip player and the interface");
    const sound = b.step("test-synth", "Compare the oscillators, filters and drums with their originals");
    // Several processes share the tests of a module.
    const share = struct {
        fn f(owner: *std.Build, step: *std.Build.Step, m: *std.Build.Module, parts: usize) void {
            const t = owner.addTest(.{ .root_module = m, .test_runner = .{ .path = owner.path("tests/runner.zig"), .mode = .simple } });
            for (0..parts) |i| {
                const part = owner.addRunArtifact(t);
                part.addArgs(&.{ owner.fmt("{d}", .{i}), owner.fmt("{d}", .{parts}) });
                // Only some of them: zig build test-app -- WORD
                part.addPassthruArgs();
                part.expectExitCode(0);
                step.dependOn(&part.step);
            }
        }
    }.f;
    share(b, sound, synth, 4);
    share(b, sound, drums, 4);
    // More parts than cores, so that nobody waits for the longest one.
    share(b, quick, app, 24);
    const fm1 = b.step("fm1-core", "Stage the freestanding Pulsar 8 sources for FM-1");
    for ([_][]const u8{ "sym_fm1.c", "sym_fm1.h", "sym_patch.h" }) |name| {
        fm1.dependOn(&b.addInstallFile(b.path(b.fmt("src/fm1/{s}", .{name})), b.fmt("fm1-core/{s}", .{name})).step);
    }
    fm1.dependOn(&b.addInstallFile(b.path("LICENSE"), "fm1-core/LICENSE").step);
    // Narrow entry points for devices that cannot host the whole rack.
    const tone = module(b, "src/fx/tone.zig", target, optimize);
    // Its devices share their frame with the ones that say the lyrics.
    tone.addImport("words", words);
    const pedal = module(b, "src/pedal/root.zig", target, optimize);
    pedal.addImport("tone", tone);
    const unit = b.addObject(.{ .name = "symbiosis-pedal", .root_module = pedal });
    const deploy = b.addInstallFile(unit.getEmittedBin(), "lib/symbiosis-pedal.o");
    const board = b.step("pedal", "Build the fixed-memory Rust Dragon object for a board SDK");
    board.dependOn(&deploy.step);
    board.dependOn(&b.addInstallFile(b.path("src/pedal/symbiosis_pedal.h"), "include/symbiosis_pedal.h").step);
    const pedals = b.step("test-pedal", "Compare the pedal with the DAW's Rust Dragon");
    share(b, pedals, pedal, 1);
    all.dependOn(pedals);
    const appliance = b.step("test-appliance", "Check Linux overlay layout, media paths and player architecture");
    share(b, appliance, module(b, "hardware/linux/stage.zig", target, optimize), 1);
    all.dependOn(appliance);

    const kit_radio = b.addObject(.{ .name = "symbiosis-control", .root_module = module(b, "src/control/kit.zig", target, optimize) });
    const wireless = b.step("control-kit", "Build the controller side for firmware. Add -Dtarget=thumb-freestanding -Dcpu=cortex_m4");
    wireless.dependOn(&b.addInstallFile(kit_radio.getEmittedBin(), "lib/symbiosis-control.o").step);
    wireless.dependOn(&b.addInstallFile(b.path("src/control/symbiosis_control.h"), "include/symbiosis_control.h").step);
    const controllers = b.step("test-control", "Test controllers and sync over Bluetooth frames and the loopback network");
    share(b, controllers, control, 1);
    share(b, controllers, gear.synq, 1);
    all.dependOn(controllers);

    const pads = b.step("test-tablet", "Test the tablet, and how it takes over the song of a computer");
    const pad = b.addTest(.{ .root_module = tablet, .filters = &.{ "tablet.", "performance.remote." }, .test_runner = .{ .path = b.path("tests/runner.zig"), .mode = .simple } });
    for (0..4) |i| {
        const part = b.addRunArtifact(pad);
        part.addArgs(&.{ b.fmt("{d}", .{i}), "4" });
        part.addPassthruArgs();
        part.expectExitCode(0);
        pads.dependOn(&part.step);
    }
    all.dependOn(pads);

    try glass(b, tablet);
    const boxes = b.step("test-mpc", "Test the devices as an Akai MPC would load them");
    const box = b.addTest(.{ .root_module = try mpc(b, gear, target, optimize), .filters = &.{"mpc."}, .test_runner = .{ .path = b.path("tests/runner.zig"), .mode = .simple } });
    for (0..8) |i| {
        const part = b.addRunArtifact(box);
        part.addArgs(&.{ b.fmt("{d}", .{i}), "8" });
        part.addPassthruArgs();
        part.expectExitCode(0);
        boxes.dependOn(&part.step);
    }
    all.dependOn(boxes);

    // The one Zig listing in the engineering guide is the tested source.
    const guide = @embedFile("Docs/Realtime_Scheduling.md");
    const fence = "\n```zig";
    const start = (std.mem.find(u8, guide, fence) orelse return error.MissingPrototype) + fence.len;
    const stop = std.mem.find(u8, guide[start..], "\n```") orelse return error.UnclosedPrototype;
    const written = b.addWriteFiles();
    const realtime = b.createModule(.{
        .root_source_file = written.add("realtime.zig", std.mem.trimStart(u8, guide[start..][0 .. stop + 1], "\r\n")),
        .target = target,
        .optimize = optimize,
    });
    realtime.addImport("tone", tone);
    const timing = b.step("test-realtime", "Exercise deadline-independent rendering, seeks and worker stalls");
    share(b, timing, realtime, 1);
    all.dependOn(timing);
    const rt = b.addRunArtifact(b.addExecutable(.{ .name = "bench-realtime", .root_module = realtime }));
    b.step("bench-realtime", "Measure serial, live, ahead and combined scheduling offline").dependOn(&rt.step);

    const experiment = module(b, "tools/graph_lab.zig", target, optimize);
    const lab = b.step("test-graph", "Check the isolated graph compiler and experimental helper against serial rendering");
    share(b, lab, experiment, 1);
    all.dependOn(lab);
    const compare = b.addRunArtifact(b.addExecutable(.{ .name = "bench-scheduler", .root_module = experiment }));
    b.step("bench-scheduler", "Compare serial and persistent-helper timing on two offline graphs").dependOn(&compare.step);
    const ecofx = b.step("test-ecofx-c", "Build ECOFX 4 from source and run its standalone C CLAP host");
    const smoke = b.addSystemCommand(&.{ "sh", "src/fx/80s/ECOFX4/build.sh", "test" });
    ecofx.dependOn(&smoke.step);
    const effects = b.step("test-fx", "Test the effects");
    share(b, effects, fx, 4);
    const circuits = b.step("test-analog", "Test the circuit models");
    share(b, circuits, analog, 4);
    const spice = b.step("test-spice", "Compare the offline circuit fixtures with local ngspice");
    const verify = b.addSystemCommand(&.{ "python3", "-B", "tools/circuit_lab/verify.py" });
    spice.dependOn(&verify.step);
    const devices = b.step("test-midi", "Test the MIDI devices");
    share(b, devices, midi, 4);
    const streams = b.step("test-watershed", "Test what takes a sound apart");
    share(b, streams, watershed, 6);
    const birds = b.step("test-starling", "Test what hears notes in a sound");
    share(b, birds, starling, 4);
    const scores = b.step("test-theory", "Test keys, chords and scores");
    share(b, scores, theory, 4);
    const lyrics = b.step("test-words", "Test how words sound, rhyme and lie on notes");
    share(b, lyrics, words, 4);
    const outside = b.step("test-drivers", "Test the sound of Windows and Linux on systems that are made up");
    share(b, outside, drivers, 1);
    const proteins = b.step("test-protein", "Test what runs the devices that people build");
    share(b, proteins, protein, 4);
    const guests = b.step("test-plug", "Test the devices as plug-ins of other programs");
    // The tests of the rack belong to the app.
    const visits = b.addTest(.{ .root_module = plug_tests, .filters = &.{"plug."}, .test_runner = .{ .path = b.path("tests/runner.zig"), .mode = .simple } });
    for (0..16) |i| {
        const part = b.addRunArtifact(visits);
        part.addArgs(&.{ b.fmt("{d}", .{i}), "16" });
        part.addPassthruArgs();
        part.expectExitCode(0);
        guests.dependOn(&part.step);
    }
    all.dependOn(guests);
    all.dependOn(proteins);
    all.dependOn(outside);
    all.dependOn(devices);
    all.dependOn(streams);
    all.dependOn(birds);
    all.dependOn(scores);
    all.dependOn(lyrics);
    all.dependOn(effects);
    all.dependOn(circuits);
    all.dependOn(sound);
    all.dependOn(quick);
    for ([_]*std.Build.Module{ engines, music, clip, grain }) |m| share(b, all, m, 4);
}
fn module(b: *std.Build, path: []const u8, t: std.Build.ResolvedTarget, o: std.builtin.OptimizeMode) *std.Build.Module {
    return b.createModule(.{ .root_source_file = b.path(path), .target = t, .optimize = o });
}
/// What the programs share, for one kind of processor.
const Parts = struct {
    wide: *std.Build.Module,
    engines: *std.Build.Module,
    music: *std.Build.Module,
    clip: *std.Build.Module,
    grain: *std.Build.Module,
    synth: *std.Build.Module,
    drums: *std.Build.Module,
    fx: *std.Build.Module,
    analog: *std.Build.Module,
    theory: *std.Build.Module,
    midi: *std.Build.Module,
    words: *std.Build.Module,
    watershed: *std.Build.Module,
    starling: *std.Build.Module,
    protein: *std.Build.Module,
    control: *std.Build.Module,
    synq: *std.Build.Module,
    mp3: *std.Build.Module,

    fn make(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) Parts {
        // Shared 64-bit values, also for 32-bit ARM.
        const wide = module(b, "src/wide.zig", target, optimize);
        const engines = module(b, "src/chrono/engines/root.zig", target, optimize);
        const music = module(b, "src/chrono/composition.zig", target, optimize);
        music.addImport("engines", engines);
        const clip = module(b, "src/chrono/root.zig", target, optimize);
        clip.addImport("chrono", music);
        const grain = module(b, "src/grain/root.zig", target, optimize);
        for ([_]*std.Build.Module{ clip, grain }) |m| m.addImport("wide", wide);
        const synth = module(b, "src/synth/root.zig", target, optimize);
        synth.addAnonymousImport("gliese", .{ .root_source_file = b.path("tests/gliese-710.txt") });
        synth.addAnonymousImport("spectre", .{ .root_source_file = b.path("tests/spectre.txt") });
        synth.addAnonymousImport("z1", .{ .root_source_file = b.path("tests/z1.txt") });
        const drums = module(b, "src/drums/root.zig", target, optimize);
        drums.addImport("grain", grain);
        drums.addImport("synth", synth);
        drums.addAnonymousImport("reference", .{ .root_source_file = b.path("tests/drums.txt") });
        drums.addAnonymousImport("nest", .{ .root_source_file = b.path("tests/nest.txt") });
        for ([_][]const u8{ "wolf", "wolf-brr" }) |name| drums.addAnonymousImport(name, .{ .root_source_file = b.path(b.fmt("tests/{s}.txt", .{name})) });
        const fx = module(b, "src/fx/root.zig", target, optimize);
        fx.addAnonymousImport("chain", .{ .root_source_file = b.path("tests/z1-chain.txt") });
        fx.addAnonymousImport("caves", .{ .root_source_file = b.path("tests/caves.txt") });
        for ([_][]const u8{ "elder", "wolf-space" }) |name| fx.addAnonymousImport(name, .{ .root_source_file = b.path(b.fmt("tests/{s}.txt", .{name})) });
        const analog = module(b, "src/analog/root.zig", target, optimize);
        // The drive circuits run at four times the rate, as the analog filters do.
        fx.addImport("analog", analog);
        // One of the pads goes through the filter without capacitors.
        drums.addImport("analog", analog);
        const theory = module(b, "src/theory/root.zig", target, optimize);
        theory.addImport("chrono", music);
        const midi = module(b, "src/midi/root.zig", target, optimize);
        midi.addImport("theory", theory);
        const words = module(b, "src/words/root.zig", target, optimize);
        words.addImport("theory", theory);
        // The talking toy says the lyrics.
        fx.addImport("words", words);
        const watershed = module(b, "src/watershed/root.zig", target, optimize);
        if (target.result.os.tag == .macos) {
            for ([_][]const u8{ "Accelerate", "CoreML", "Foundation" }) |name| watershed.linkFramework(name, .{});
            watershed.linkSystemLibrary("objc", .{});
        }
        const starling = module(b, "src/starling/root.zig", target, optimize);
        const protein = module(b, "src/protein/root.zig", target, optimize);
        // Some blocks are circuits that the vintage modules use as well.
        protein.addImport("analog", analog);
        // Controllers and other computers, over Bluetooth, Ethernet and Wi-Fi.
        // The shared tempo and beat. It stands on its own, to be given to other programs.
        const synq = module(b, "src/synq/root.zig", target, optimize);
        synq.link_libc = true;
        const control = module(b, "src/control/root.zig", target, optimize);
        control.link_libc = true;
        control.addImport("synq", synq);
        return .{ .wide = wide, .engines = engines, .music = music, .clip = clip, .grain = grain, .synth = synth, .drums = drums, .fx = fx, .analog = analog, .theory = theory, .midi = midi, .words = words, .watershed = watershed, .starling = starling, .protein = protein, .control = control, .synq = synq, .mp3 = b.dependency("zig_mp3", .{ .target = target, .optimize = optimize }).module("mp3") };
    }
    fn give(p: *const Parts, m: *std.Build.Module) void {
        m.addImport("wide", p.wide);
        m.addImport("clip", p.clip);
        m.addImport("grain", p.grain);
        m.addImport("synth", p.synth);
        m.addImport("drums", p.drums);
        m.addImport("fx", p.fx);
        m.addImport("analog", p.analog);
        m.addImport("theory", p.theory);
        m.addImport("midi", p.midi);
        m.addImport("words", p.words);
        m.addImport("watershed", p.watershed);
        m.addImport("starling", p.starling);
        m.addImport("protein", p.protein);
        m.addImport("control", p.control);
        m.addImport("synq", p.synq);
        m.addImport("mp3", p.mp3);
    }
};
/// The network that takes sounds apart goes into the app, so that nobody has to
/// fetch it. It is not in the repository: tools/watershed.sh gets it once, where
/// the app is built.
fn network(b: *std.Build, install: *std.Build.Step) void {
    const given = b.option([]const u8, "network", "The folder of the network for Watershed that goes into the app, or 'no'");
    const home = b.graph.environ_map.get("HOME") orelse "";
    const folder = given orelse b.fmt("{s}/Library/Application Support/Symbiosis/Watershed", .{home});
    if (std.mem.eql(u8, folder, "no")) return;
    const files = [_][]const u8{ "dsp.safetensors", "mask.mlmodelc/model.mil", "mask.mlmodelc/coremldata.bin", "mask.mlmodelc/analytics/coremldata.bin", "mask.mlmodelc/weights/weight.bin" };
    for (files) |name| std.Io.Dir.cwd().access(b.graph.io, b.pathResolve(&.{ folder, name }), .{}) catch {
        if (given != null) install.dependOn(&b.addFail(b.fmt("-Dnetwork: {s} has no {s}. tools/watershed.sh gets it.", .{ folder, name })).step);
        return;
    };
    for (files) |name| install.dependOn(&b.addInstallFile(.{ .cwd_relative = b.pathResolve(&.{ folder, name }) }, b.fmt("Symbiosis.app/Contents/Resources/Watershed/{s}", .{name})).step);
    install.dependOn(&b.addInstallFile(b.path("src/watershed/SUBROFORMER-LICENSE.txt"), "Symbiosis.app/Contents/Resources/SUBROFORMER-LICENSE.txt").step);
}
/// Pure Data as its makers have released it. What it would ask the system for, it asks us
/// instead: src/rack/plugin/pd/machine.zig says what it may do.
fn pureData(b: *std.Build, m: *std.Build.Module) !void {
    const pd = try b.dependencyLazy("pure_data", .{});
    m.link_libc = true;
    const plain = [_][]const u8{
        "d_arithmetic", "d_array",      "d_ctl",      "d_dac",      "d_delay",     "d_fft",            "d_filter",        "d_global",
        "d_math",       "d_misc",       "d_osc",      "d_resample", "d_soundfile", "d_soundfile_aiff", "d_soundfile_caf", "d_soundfile_next",
        "d_ugen",       "g_all_guis",   "g_array",    "g_bang",     "g_canvas",    "g_clone",          "g_editor",        "g_editor_extras",
        "g_graph",      "g_guiconnect", "g_io",       "g_mycanvas", "g_numbox",    "g_radio",          "g_readwrite",     "g_rtext",
        "g_scalar",     "g_slider",     "g_template", "g_text",     "g_toggle",    "g_traversal",      "g_undo",          "g_vumeter",
        "m_atom",       "m_binbuf",     "m_class",    "m_conf",     "m_glob",      "m_obj",            "m_pd",            "s_audio",
        "s_main",       "s_net",        "s_path",     "s_print",    "s_utf8",      "s_audio_dummy",    "x_acoustics",     "x_arithmetic",
        "x_array",      "x_connective", "x_file",     "x_gui",      "x_interface", "x_list",           "x_midi",          "x_misc",
        "x_net",        "x_scalar",     "x_text",     "x_time",     "x_vexp",      "x_vexp_if",        "x_vexp_fun",      "d_soundfile_wave",
    };
    const mac = m.resolved_target.?.result.os.tag == .macos;
    const usual = [_][]const u8{
        "-DPD",                     "-DPD_INTERNAL",              "-DPDINSTANCE",                                            "-DPDTHREADS",                "-DUSEAPI_DUMMY",               "-DHAVE_UNISTD_H",
        "-DHAVE_ALLOCA_H",          "-O3",                        "-ffast-math",                                             "-fno-finite-math-only",      "-fomit-frame-pointer",         "-fno-strict-aliasing",
        "-fno-sanitize=all",        "-w",                         if (mac) "-DHAVE_MACHINE_ENDIAN_H" else "-DHAVE_ENDIAN_H", "-Dopen=symbiosis_pd_open",   "-Dfopen=symbiosis_pd_fopen",   "-Dsocket=symbiosis_pd_socket",
        "-Dfork=symbiosis_pd_fork", "-Dexecl=symbiosis_pd_execl", "-Dchdir=symbiosis_pd_chdir",                              "-Dmkdir=symbiosis_pd_mkdir", "-Drename=symbiosis_pd_rename", "-Dremove=symbiosis_pd_remove",
    };
    const keeps = "-Dgetbytes=symbiosis_pd_getbytes";
    m.addIncludePath(pd.path("src"));
    m.addCSourceFiles(.{ .root = pd.path("src"), .files = b.allocator.dupe([]const u8, &blk: {
        var all: [plain.len][]const u8 = undefined;
        for (&all, plain) |*x, name| x.* = b.fmt("{s}.c", .{name});
        break :blk all;
    }) catch @panic("OOM"), .flags = &usual });
    // A few lists belong to all patches. They must not lie in the memory of one of them,
    // and loading one patch must not make the others wait.
    const Special = struct { []const u8, []const []const u8 };
    for ([_]Special{
        .{ "src/m_sched.c", &.{"-Dsys_pollgui=symbiosis_pd_breathe"} },
        .{ "src/s_inter.c", &.{ "-Dpthread_rwlock_rdlock=symbiosis_pd_rdlock", "-Dpthread_rwlock_tryrdlock=symbiosis_pd_tryrdlock", "-Dpthread_rwlock_wrlock=symbiosis_pd_wrlock", "-Dpthread_rwlock_unlock=symbiosis_pd_unlock" } },
        .{ "src/s_loader.c", &.{ keeps, "-Dgensym=symbiosis_pd_gensym", "-Dclass_new=symbiosis_pd_class_new" } },
        .{ "src/s_inter_gui.c", &.{keeps} },
        .{ "src/d_fft_fftsg.c", &.{keeps} },
        .{ "extra/bonk~/bonk~.c", &.{keeps} },
        .{ "extra/bob~/bob~.c", &.{} },
        .{ "extra/choice/choice.c", &.{} },
        .{ "extra/fiddle~/fiddle~.c", &.{} },
        .{ "extra/loop~/loop~.c", &.{} },
        .{ "extra/lrshift~/lrshift~.c", &.{} },
        .{ "extra/pique/pique.c", &.{} },
        .{ "extra/sigmund~/sigmund~.c", &.{} },
    }) |x| m.addCSourceFile(.{ .file = pd.path(x[0]), .flags = std.mem.concat(b.allocator, []const u8, &.{ &usual, x[1] }) catch @panic("OOM") });
    for ([_][]const u8{ "complex-mod~", "hilbert~", "output~", "rev1-final", "rev1-stage", "rev1~", "rev2~", "rev3~" }) |name|
        m.addAnonymousImport(b.fmt("pd-extra-{s}.pd", .{name}), .{ .root_source_file = pd.path(b.fmt("extra/{s}.pd", .{name})) });
}

/// Which part of MTS-ESP a program takes.
const Tunings = enum { none, client, both };
/// The official sources, as they are. src/rack/mts.cpp says when they may look for the library.
fn oddsound(b: *std.Build, m: *std.Build.Module, leads: bool, plug: bool) !void {
    const esp = try b.dependencyLazy("mts_esp", .{});
    const usual = [_][]const u8{ "-std=c++17", "-fno-exceptions", "-fno-rtti", "-fno-threadsafe-statics" };
    const flags = std.mem.concat(b.allocator, []const u8, &.{ &usual, if (leads) &.{"-DSYMBIOSIS_MASTER"} else &.{}, if (plug) &.{"-DSYMBIOSIS_PLUG"} else &.{} }) catch @panic("OOM");
    m.addIncludePath(esp.path(if (leads) "Master" else "Client"));
    m.addCSourceFile(.{ .file = b.path("src/rack/mts.cpp"), .flags = flags });
    m.linkSystemLibrary("c++.1", .{ .use_pkg_config = .no });
}

fn proPanels(b: *std.Build, m: *std.Build.Module) void {
    m.addAnonymousImport("deepmind_widget", .{ .root_source_file = b.path("Docs/Widgets/DeepMind 12.symbiosis-widget") });
    m.addAnonymousImport("deepmind_nrpn_widget", .{ .root_source_file = b.path("Docs/Widgets/DeepMind 12 NRPN.symbiosis-widget") });
    m.addAnonymousImport("opsix_widget", .{ .root_source_file = b.path("Docs/Widgets/opsix.symbiosis-widget") });
    m.addAnonymousImport("pro800_widget", .{ .root_source_file = b.path("Docs/Widgets/PRO-800.symbiosis-widget") });
    m.addAnonymousImport("pro8000_widget", .{ .root_source_file = b.path("Docs/Widgets/PRO-8000.symbiosis-widget") });
}

fn pocketSources(b: *std.Build, m: *std.Build.Module) void {
    m.addIncludePath(b.path("src/fm1"));
    m.addCSourceFile(.{ .file = b.path("src/fm1/sym_fm1.c"), .flags = &.{ "-std=c99", "-ffreestanding" } });
    m.addCSourceFile(.{ .file = b.path("src/fm1/felucca/sym_guest.c"), .flags = &.{ "-std=c99", "-fwrapv", "-fno-strict-aliasing" } });
}

/// The plug-ins: one program with all devices, in a bundle for each format.
fn guest(b: *std.Build, plug: *std.Build.Module, plist: *std.Build.Module, mts: bool) !void {
    const step = b.step("plugins", "Build the devices as VST3, CLAP and Audio Unit plug-ins");
    const put = b.step("install-plugins", "Copy the plug-ins to where the programs of this user look for them");
    const all = b.addObject(.{ .name = "SymbiosisPlugins", .root_module = plug });
    const about = std.Build.Module.CreateOptions{ .target = plug.resolved_target, .optimize = plug.optimize };
    const lib = b.addLibrary(.{ .name = "SymbiosisPlugins", .linkage = .dynamic, .root_module = b.createModule(about) });
    // A class for the window, that only this format needs.
    const unit = b.addLibrary(.{ .name = "SymbiosisUnits", .linkage = .dynamic, .root_module = b.createModule(about) });
    unit.root_module.root_source_file = b.path("src/plug/class.zig");
    // Link C at the final step. Combining several objects in the intermediate
    // Mach-O object localizes the hidden symbiosisViewFor needed by class.zig.
    for ([_]*std.Build.Step.Compile{ lib, unit }) |x| {
        x.root_module.addObject(all);
        pocketSources(b, x.root_module);
        if (mts) try oddsound(b, x.root_module, false, true);
    }
    const lister = b.addExecutable(.{ .name = "plist", .root_module = plist });
    for ([_][2][]const u8{ .{ "vst3", "VST3" }, .{ "clap", "CLAP" }, .{ "component", "Components" } }) |kind| {
        const bundle = b.fmt("Symbiosis.{s}", .{kind[0]});
        const install = b.addInstallFile((if (std.mem.eql(u8, kind[0], "component")) unit else lib).getEmittedBin(), b.fmt("{s}/Contents/MacOS/Symbiosis", .{bundle}));
        const list = b.addRunArtifact(lister);
        list.addArg(kind[0]);
        install.step.dependOn(&b.addInstallFile(list.captureStdOut(.{}), b.fmt("{s}/Contents/Info.plist", .{bundle})).step);
        for ([_][2][]const u8{
            .{ "LICENSE", "LICENSE.txt" },
            .{ "src/fm1/felucca/LICENSE", "FELUCCA-LICENSE.txt" },
            .{ "src/grain/LICENSE", "GRAIN-LICENSE.txt" },
            .{ "src/app/assets/FONT-LICENSE.txt", "FONT-LICENSE.txt" },
            .{ "src/rack/plugin/CLAP-LICENSE.txt", "CLAP-LICENSE.txt" },
            .{ "src/rack/plugin/VST3-LICENSE.txt", "VST3-LICENSE.txt" },
        }) |file| install.step.dependOn(&b.addInstallFile(b.path(file[0]), b.fmt("{s}/Contents/Resources/{s}", .{ bundle, file[1] })).step);
        install.step.dependOn(&b.addInstallFile(b.dependency("zig_mp3", .{}).path("LICENSES/MIT.txt"), b.fmt("{s}/Contents/Resources/ZIG-MP3-LICENSE.txt", .{bundle})).step);
        const sign = b.addSystemCommand(&.{ "/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none" });
        sign.addDirectoryArg(.{ .relative = .{ .base = .install_prefix, .sub_path = bundle } });
        sign.step.dependOn(&install.step);
        step.dependOn(&sign.step);
        // The home of the user is only known when it runs.
        const copy = b.addSystemCommand(&.{ "/bin/sh", "-c", b.fmt("mkdir -p \"$HOME/Library/Audio/Plug-Ins/{s}\" && rsync -a --delete \"$0/\" \"$HOME/Library/Audio/Plug-Ins/{s}/{s}/\"", .{ kind[1], kind[1], bundle }) });
        copy.addDirectoryArg(.{ .relative = .{ .base = .install_prefix, .sub_path = bundle } });
        copy.step.dependOn(&sign.step);
        put.dependOn(&copy.step);
    }
}

/// The devices for the hardware of Akai, one folder for each. What it returns is for tests.
fn mpc(b: *std.Build, native: Parts, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) !*std.Build.Module {
    const list = @import("src/mpc/list.zig");
    const step = b.step("mpc", "Build the devices as plug-ins for Akai MPCs. Add -Ddevice=NAME for one of them");
    const only = b.option([]const u8, "device", "The word of one device, for zig build mpc");
    const root = struct {
        fn f(owner: *std.Build, path: []const u8, p: Parts, t: std.Build.ResolvedTarget, o: std.builtin.OptimizeMode, device: []const u8, whole: bool) *std.Build.Module {
            const m = module(owner, path, t, o);
            m.link_libc = true;
            const options = owner.addOptions();
            options.addOption(bool, "synq", false);
            options.addOption(bool, "pd", false);
            options.addOption(Tunings, "mts", .none);
            options.addOption([]const u8, "device", device);
            m.addOptions("options", options);
            p.give(m);
            m.addAnonymousImport("xd_library", .{ .root_source_file = owner.path("hardware/minilogue-xd/catalog.zig") });
            proPanels(owner, m);
            if (whole) pocketSources(owner, m);
            if (whole and t.result.os.tag == .macos) {
                for ([_][]const u8{ "AppKit", "AudioToolbox", "CoreAudio", "CoreFoundation", "CoreGraphics", "CoreMIDI", "Foundation", "GameController", "IOKit", "IOSurface", "Metal" }) |name| m.linkFramework(name, .{});
                m.linkSystemLibrary("objc", .{});
            }
            return m;
        }
    }.f;
    if (only) |word| if (list.find(word) == null) step.dependOn(&b.addFail(b.fmt("No device for an MPC is called {s}. Their words are in src/mpc/list.zig.", .{word})).step);
    // What is on the screen, and what the MPC has to know before it loads anything.
    const writer = b.addRunArtifact(b.addExecutable(.{ .name = "mpc-pages", .root_module = root(b, "src/mpc_pages.zig", native, target, optimize, "", true) }));
    const pages = writer.addOutputDirectoryArg("pages");
    // A debug build would be too slow for the hardware.
    const mode: std.builtin.OptimizeMode = if (optimize == .debug) .fast else optimize;
    // The older ones, and those since the Live III. Both have a newer system library.
    const processors = [_]struct { []const u8, std.Target.Query }{
        .{ "arm32", .{ .cpu_arch = .arm, .os_tag = .linux, .abi = .gnueabihf, .glibc_version = .{ .major = 2, .minor = 31, .patch = 0 }, .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_a17 } } },
        .{ "arm64", .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu, .glibc_version = .{ .major = 2, .minor = 31, .patch = 0 }, .cpu_model = .{ .explicit = &std.Target.aarch64.cpu.cortex_a55 } } },
    };
    for (processors) |kind| {
        const name, const query = kind;
        const to = b.resolveTargetQuery(query);
        const parts = Parts.make(b, to, mode);
        for (&list.all) |*e| if (only == null or std.mem.eql(u8, only.?, e.word)) {
            const m = root(b, "src/mpc.zig", parts, to, mode, e.word, e.instrument);
            m.strip = true;
            m.pic = true;
            const lib = b.addLibrary(.{ .name = b.fmt("{s}-{s}", .{ e.word, name }), .linkage = .dynamic, .root_module = m });
            // The program that loads it has names of its own.
            lib.setVersionScript(b.path("src/mpc/exports.map"));
            lib.link_gc_sections = true;
            // A function that an MPC lacks shall stop the build, not the MPC.
            lib.link_z_defs = true;
            const place = b.fmt("mpc/VST2 Plugins/" ++ list.folder ++ "{s}", .{e.name});
            step.dependOn(&b.addInstallFile(lib.getEmittedBin(), b.fmt("{s}/VST/{s}-{s}.so", .{ place, e.word, name })).step);
            // The rest is there once for both.
            if (to.result.cpu.arch == .arm) continue;
            step.dependOn(&b.addInstallDirectory(.{ .source_dir = pages.path(b, e.word), .install_dir = .prefix, .install_subdir = place }).step);
            step.dependOn(&b.addInstallFile(b.path("LICENSE"), b.fmt("{s}/LICENSE.txt", .{place})).step);
        };
    }
    return root(b, "src/mpc.zig", native, target, optimize, "compressor", true);
}

/// The app for tablets and phones, in the form that its system wants.
fn glass(b: *std.Build, m: *std.Build.Module) !void {
    const step = b.step("tablet", "Build the touchscreen app for iOS, Mac Catalyst, Android or Windows (x86_64 or aarch64)");
    const sdk = b.option([]const u8, "sdk", "The iOS SDK, or the NDK of Android, for zig build tablet");
    const target = m.resolved_target.?.result;
    // Type-check the native shell and shared engine without emitting a binary.
    // The full tablet target also compiles the native adapters and links the SDK.
    const check = b.step("check-tablet", "Check the tablet Zig sources for a selected mobile or Windows target");
    if (target.os.tag == .windows or target.os.tag == .ios or target.os.tag == .maccatalyst or target.abi.isAndroid()) {
        const verify = b.addExecutable(.{ .name = "tablet-check", .root_module = m });
        check.dependOn(&verify.step);
    } else check.dependOn(&b.addFail("Choose a tablet target. See Docs/TABLETS.md.").step);
    if (target.os.tag == .windows) {
        m.addCSourceFile(.{ .file = b.path("src/tablet/windows.c"), .flags = &.{"-std=c11"} });
        m.addCSourceFile(.{ .file = b.path("src/control/station_windows.c"), .flags = &.{"-std=c11"} });
        for ([_][]const u8{ "user32", "gdi32", "ws2_32", "bcrypt", "advapi32" }) |name|
            m.linkSystemLibrary(name, .{ .use_pkg_config = .no });
        const exe = b.addExecutable(.{ .name = "SymbiosisTablet", .root_module = m });
        exe.subsystem = .windows;
        step.dependOn(&b.addInstallArtifact(exe, .{}).step);
        step.dependOn(&b.addInstallFile(b.dependency("zig_mp3", .{}).path("LICENSES/MIT.txt"), "share/doc/symbiosis/ZIG-MP3-LICENSE.txt").step);
        return;
    }
    // What goes onto a tablet leaves the names of its functions at home.
    if ((target.abi.isAndroid() or target.os.tag == .ios) and m.optimize != .debug) m.strip = true;
    if (target.abi.isAndroid()) {
        const lib = b.addLibrary(.{ .name = "symbiosis", .linkage = .dynamic, .root_module = m });
        // Pages of 16 KB, as Android 15 wants them.
        lib.link_z_max_page_size = 16384;
        // A function that Android lacks shall stop the build, not the app.
        lib.link_z_defs = true;
        const ndk = sdk orelse b.graph.environ_map.get("ANDROID_NDK_HOME") orelse {
            step.dependOn(&b.addFail("This needs the Android NDK. Install it, then add -Dsdk=PATH or set ANDROID_NDK_HOME. See Docs/TABLETS.md.").step);
            return;
        };
        const host = if (b.graph.host.result.os.tag == .macos) "darwin-x86_64" else "linux-x86_64";
        const root = b.fmt("{s}/toolchains/llvm/prebuilt/{s}/sysroot/usr", .{ ndk, host });
        const name = b.fmt("{t}-linux-android", .{target.cpu.arch});
        const libs = b.fmt("{s}/lib/{s}/29", .{ root, name });
        lib.setLibCFile(b.addWriteFiles().add("android-libc.txt", b.fmt("include_dir={s}/include\nsys_include_dir={s}/include/{s}\ncrt_dir={s}\nmsvc_lib_dir=\nkernel32_lib_dir=\ncc_dir={s}\ndarwin_sdk_dir=\n", .{ root, root, name, libs, libs })));
        m.addLibraryPath(.{ .cwd_relative = libs });
        for ([_][]const u8{ "android", "aaudio", "log" }) |x| m.linkSystemLibrary(x, .{ .use_pkg_config = .no });
        step.dependOn(&b.addInstallFile(lib.getEmittedBin(), if (target.cpu.arch == .aarch64) "android/lib/arm64-v8a/libsymbiosis.so" else "android/lib/x86_64/libsymbiosis.so").step);
        step.dependOn(&b.addInstallFile(b.path("hardware/android/AndroidManifest.xml"), "android/AndroidManifest.xml").step);
        return;
    }
    const desk = target.os.tag == .maccatalyst;
    if (!desk and target.os.tag != .ios) {
        step.dependOn(&b.addFail("Add -Dtarget=aarch64-ios, aarch64-ios-simulator, aarch64-maccatalyst, aarch64-linux-android, x86_64-windows or aarch64-windows.").step);
        return;
    }
    const kind = if (desk) "macosx" else if (target.abi == .simulator) "iphonesimulator" else "iphoneos";
    const root = sdk orelse blk: {
        var code: u8 = 0;
        const said = b.runAllowFail(&.{ "/usr/bin/xcrun", "--sdk", kind, "--show-sdk-path" }, &code, .ignore) catch {
            step.dependOn(&b.addFail("This needs Xcode with its SDK for iOS. The Command Line Tools have none. See Docs/TABLETS.md.").step);
            return;
        };
        break :blk std.mem.trim(u8, said, " \n");
    };
    if (desk) m.addSystemFrameworkPath(.{ .cwd_relative = b.fmt("{s}/System/iOSSupport/System/Library/Frameworks", .{root}) });
    m.addSystemFrameworkPath(.{ .cwd_relative = b.fmt("{s}/System/Library/Frameworks", .{root}) });
    m.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/usr/lib", .{root}) });
    for ([_][]const u8{ "UIKit", "Foundation", "CoreGraphics", "QuartzCore", "CoreFoundation", "AVFoundation" }) |x| m.linkFramework(x, .{});
    m.linkSystemLibrary("objc", .{ .use_pkg_config = .no });
    const exe = b.addExecutable(.{ .name = "SymbiosisTablet", .root_module = m });
    // Without this Zig looks for no libSystem but the one of macOS.
    exe.setLibCFile(b.addWriteFiles().add("ios-libc.txt", b.fmt("include_dir={s}/usr/include\nsys_include_dir={s}/usr/include\ncrt_dir={s}/usr/lib\nmsvc_lib_dir=\nkernel32_lib_dir=\ncc_dir=\ndarwin_sdk_dir={s}\n", .{ root, root, root, root })));
    const place = if (desk) "Symbiosis Tablet.app/Contents/MacOS/SymbiosisTablet" else "Symbiosis Tablet.app/SymbiosisTablet";
    const program = b.addInstallFile(exe.getEmittedBin(), place);
    const about = b.addInstallFile(b.path("hardware/ios/Info.plist"), if (desk) "Symbiosis Tablet.app/Contents/Info.plist" else "Symbiosis Tablet.app/Info.plist");
    program.step.dependOn(&about.step);
    if (!desk) {
        // A device wants the name of its owner on it, so signing is a step of its own.
        step.dependOn(&program.step);
        return;
    }
    const sign = b.addSystemCommand(&.{ "/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none" });
    sign.addDirectoryArg(.{ .relative = .{ .base = .install_prefix, .sub_path = "Symbiosis Tablet.app" } });
    sign.step.dependOn(&program.step);
    step.dependOn(&sign.step);
}
