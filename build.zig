const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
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
    for ([_][]const u8{ "Accelerate", "CoreML", "Foundation" }) |name| watershed.linkFramework(name, .{});
    watershed.linkSystemLibrary("objc", .{});
    const starling = module(b, "src/starling/root.zig", target, optimize);
    const protein = module(b, "src/protein/root.zig", target, optimize);
    const app = module(b, "src/main.zig", target, optimize);
    app.addImport("clip", clip);
    app.addImport("grain", grain);
    app.addImport("synth", synth);
    app.addImport("drums", drums);
    app.addImport("fx", fx);
    app.addImport("analog", analog);
    app.addImport("midi", midi);
    app.addImport("protein", protein);
    app.addImport("watershed", watershed);
    app.addImport("starling", starling);
    app.addImport("theory", theory);
    app.addImport("words", words);
    app.addAnonymousImport("techno", .{ .root_source_file = b.path("tests/techno-8222.txt") });
    for ([_][]const u8{ "AppKit", "AudioToolbox", "CoreAudio", "CoreFoundation", "CoreGraphics", "CoreMIDI", "Foundation", "GameController", "IOSurface" }) |name| app.linkFramework(name, .{});
    app.linkSystemLibrary("objc", .{});

    const exe = b.addExecutable(.{ .name = "Symbiosis", .root_module = app });
    const install = b.addInstallFile(exe.getEmittedBin(), "Symbiosis.app/Contents/MacOS/Symbiosis");
    for ([_][2][]const u8{
        .{ "Info.plist", "Info.plist" },
        .{ "LICENSE", "Resources/LICENSE.txt" },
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

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run without installing. Add -- help to list the commands").dependOn(&run.step);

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
    const proteins = b.step("test-protein", "Test what runs the devices that people build");
    share(b, proteins, protein, 4);
    all.dependOn(proteins);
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
