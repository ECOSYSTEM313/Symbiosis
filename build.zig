const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const mac = target.result.os.tag == .macos;
    const link = (b.option(bool, "link", "Enable Ableton Link in the macOS app") orelse true) and mac;
    const module = struct {
        fn f(owner: *std.Build, path: []const u8, t: std.Build.ResolvedTarget, o: std.builtin.OptimizeMode) *std.Build.Module {
            return owner.createModule(.{ .root_source_file = owner.path(path), .target = t, .optimize = o });
        }
    }.f;
    const engines = module(b, "src/chrono/engines/root.zig", target, optimize);
    const music = module(b, "src/chrono/composition.zig", target, optimize);
    music.addImport("engines", engines);
    const clip = module(b, "src/chrono/root.zig", target, optimize);
    clip.addImport("chrono", music);
    const grain = module(b, "src/grain/root.zig", target, optimize);
    const synth = module(b, "src/synth/root.zig", target, optimize);
    synth.addAnonymousImport("gliese", .{ .root_source_file = b.path("tests/gliese-710.txt") });
    synth.addAnonymousImport("spectre", .{ .root_source_file = b.path("tests/spectre.txt") });
    synth.addAnonymousImport("z1", .{ .root_source_file = b.path("tests/z1.txt") });
    const drums = module(b, "src/drums/root.zig", target, optimize);
    drums.addImport("grain", grain);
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
    const theory = module(b, "src/theory/root.zig", target, optimize);
    theory.addImport("chrono", music);
    const midi = module(b, "src/midi/root.zig", target, optimize);
    midi.addImport("theory", theory);
    const words = module(b, "src/words/root.zig", target, optimize);
    words.addImport("theory", theory);
    const watershed = module(b, "src/watershed/root.zig", target, optimize);
    if (mac) {
        for ([_][]const u8{ "Accelerate", "CoreML", "Foundation" }) |name| watershed.linkFramework(name, .{});
        watershed.linkSystemLibrary("objc", .{});
    }
    const starling = module(b, "src/starling/root.zig", target, optimize);
    const protein = module(b, "src/protein/root.zig", target, optimize);
    const app = module(b, "src/main.zig", target, optimize);
    // The same devices for other programs.
    const plug = module(b, "src/plug.zig", target, optimize);
    // Controllers and other computers, over Bluetooth, Ethernet and Wi-Fi.
    const control = module(b, "src/control/root.zig", target, optimize);
    control.link_libc = true;
    const plug_tests = module(b, "src/plug.zig", target, optimize);
    const plist = module(b, "src/plist.zig", target, .Debug);
    // Windows and Linux: the same songs, without a window so far.
    const drivers = module(b, "src/drivers/root.zig", target, optimize);
    drivers.link_libc = true;
    const player = module(b, "src/player.zig", target, optimize);
    const graph_bench = module(b, "src/bench_graph.zig", target, optimize);
    player.addImport("drivers", drivers);
    for ([_]*std.Build.Module{ app, plug, plug_tests, plist, player, graph_bench }) |m| {
        // Plug-ins always take their clock from the host.
        const options = b.addOptions();
        options.addOption(bool, "link", m == app and link);
        m.addOptions("options", options);
        if (m != plug) pocketSources(b, m);
        m.addImport("clip", clip);
        m.addImport("grain", grain);
        m.addImport("synth", synth);
        m.addImport("drums", drums);
        m.addImport("fx", fx);
        m.addImport("analog", analog);
        m.addImport("midi", midi);
        m.addImport("protein", protein);
        m.addImport("watershed", watershed);
        m.addImport("starling", starling);
        m.addImport("theory", theory);
        m.addImport("words", words);
        m.addImport("control", control);
        if (!mac) {
            m.link_libc = true;
            continue;
        }
        for ([_][]const u8{ "AppKit", "AudioToolbox", "CoreAudio", "CoreFoundation", "CoreGraphics", "CoreMIDI", "Foundation", "GameController", "IOSurface", "Metal" }) |name| m.linkFramework(name, .{});
        m.linkSystemLibrary("objc", .{});
    }
    if (mac) {
        app.linkSystemLibrary("xml2", .{ .use_pkg_config = .no });
        // Both the app and hosted device editors compile the shared UI.
        app.linkFramework("IOKit", .{});
        app.linkFramework("CoreBluetooth", .{});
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
    app.addAnonymousImport("techno", .{ .root_source_file = b.path("tests/techno-8222.txt") });

    const exe = b.addExecutable(.{ .name = "Symbiosis", .root_module = app });
    const install = b.addInstallFile(exe.getEmittedBin(), "Symbiosis.app/Contents/MacOS/Symbiosis");
    if (link) try ableton(b, app, &install.step);
    for ([_][2][]const u8{
        .{ "Info.plist", "Info.plist" },
        .{ "LICENSE", "Resources/LICENSE.txt" },
        .{ "src/fm1/felucca/LICENSE", "Resources/FELUCCA-LICENSE.txt" },
        .{ "src/grain/LICENSE", "Resources/GRAIN-LICENSE.txt" },
        .{ "src/app/assets/FONT-LICENSE.txt", "Resources/FONT-LICENSE.txt" },
        .{ "src/app/assets/SIGNS-LICENSE.txt", "Resources/SIGNS-LICENSE.txt" },
        .{ "src/words/WORDS-LICENSE.txt", "Resources/WORDS-LICENSE.txt" },
        .{ "src/rack/plugin/CLAP-LICENSE.txt", "Resources/CLAP-LICENSE.txt" },
        .{ "src/rack/plugin/VST3-LICENSE.txt", "Resources/VST3-LICENSE.txt" },
    }) |file| install.step.dependOn(&b.addInstallFile(b.path(file[0]), b.fmt("Symbiosis.app/Contents/{s}", .{file[1]})).step);
    const sign = b.addSystemCommand(&.{ "/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none" });
    sign.addDirectoryArg(.{ .relative = .{ .base = .install_prefix, .sub_path = "Symbiosis.app" } });
    sign.step.dependOn(&install.step);
    b.getInstallStep().dependOn(&sign.step);

    guest(b, plug, plist);
    const without = b.addExecutable(.{
        .name = "symbiosis-player",
        .root_module = player,
        // Linked into itself it could not open the sound library of the system.
        .linkage = if (target.result.os.tag == .linux) .dynamic else null,
    });
    b.step("player", "Build the performance player. Add -Dtarget=x86_64-windows or x86_64-linux-gnu").dependOn(&b.addInstallArtifact(without, .{}).step);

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
    all.dependOn(controllers);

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
    const effects = b.step("test-fx", "Test the effects");
    share(b, effects, fx, 4);
    const circuits = b.step("test-analog", "Test the circuit models");
    share(b, circuits, analog, 4);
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
/// Only the standalone app and its tests use the Link SDK.
fn ableton(b: *std.Build, app: *std.Build.Module, install: *std.Build.Step) !void {
    const sdk = try b.dependencyLazy("link", .{});
    const asio = try b.dependencyLazy("asio", .{});
    const arch = switch (app.resolved_target.?.result.cpu.arch) {
        .aarch64 => "arm64",
        .x86_64 => "x86_64",
        else => @panic("Unsupported Mac architecture"),
    };
    // A relocatable link resolves local C++ relocations that overflow the
    // Zig 0.17 Mach-O linker. Use the Mac SDK and the system C++ runtime.
    const compile = b.addSystemCommand(&.{ "/usr/bin/xcrun", "clang++", "-arch", arch, "-mmacosx-version-min=12.0", "-std=c++17", "-O2", "-Wl,-r", "-nostdlib" });
    compile.addArgs(&.{ "-DLINK_PLATFORM_UNIX=1", "-DLINK_PLATFORM_MACOSX=1" });
    compile.addArgs(&.{ "-DASIO_NO_TYPEID=1", "-DASIO_STANDALONE=1", "-DASIO_VERSION_NAMESPACE=link_asio_1_38_2" });
    compile.addPrefixedDirectoryArg("-I", sdk.path("include"));
    compile.addPrefixedDirectoryArg("-isystem", asio.path("include"));
    compile.addFileArg(b.path("src/rack/link.cpp"));
    compile.addArg("-o");
    app.addObjectFile(compile.addOutputFileArg("link.o"));
    app.linkSystemLibrary("c++.1", .{ .use_pkg_config = .no });
    install.dependOn(&b.addInstallFile(sdk.path("LICENSE.md"), "Symbiosis.app/Contents/Resources/LINK-LICENSE.md").step);
    install.dependOn(&b.addInstallFile(sdk.path("GNU-GPL-v2.0.md"), "Symbiosis.app/Contents/Resources/LINK-GPL.md").step);
    install.dependOn(&b.addInstallFile(asio.path("COPYING"), "Symbiosis.app/Contents/Resources/ASIO-COPYING.txt").step);
    install.dependOn(&b.addInstallFile(asio.path("LICENSE_1_0.txt"), "Symbiosis.app/Contents/Resources/ASIO-LICENSE.txt").step);
}

fn pocketSources(b: *std.Build, m: *std.Build.Module) void {
    m.addIncludePath(b.path("src/fm1"));
    m.addCSourceFile(.{ .file = b.path("src/fm1/sym_fm1.c"), .flags = &.{ "-std=c99", "-ffreestanding" } });
    m.addCSourceFile(.{ .file = b.path("src/fm1/felucca/sym_guest.c"), .flags = &.{ "-std=c99", "-fwrapv", "-fno-strict-aliasing" } });
}

/// The plug-ins: one program with all devices, in a bundle for each format.
fn guest(b: *std.Build, plug: *std.Build.Module, plist: *std.Build.Module) void {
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
