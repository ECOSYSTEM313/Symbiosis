//! Build a Linux root filesystem overlay from the repository root.
//! zig run hardware/linux/stage.zig -- aarch64 zig-out/pi Docs/Field.symbiosis
//! The target image supplies systemd, glibc, ALSA and the audio group.
//! This tool never runs the staged program or contacts a service manager.
const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;
const Allocator = std.mem.Allocator;
const Arch = enum { x86_64, aarch64 };
const song = "usr/share/symbiosis/Performance.symbiosis";
const sounds = "usr/share/symbiosis/Performance Sounds";
const service = "etc/systemd/system/symbiosis-player.service";
const wants = "etc/systemd/system/multi-user.target.wants";
const enabled = wants ++ "/symbiosis-player.service";
const player = "usr/bin/symbiosis-player";
const docs = "usr/share/doc/symbiosis/";

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 4) {
        std.debug.print("Usage: zig run hardware/linux/stage.zig -- x86_64|aarch64 NEW_DIRECTORY SONG.symbiosis\n", .{});
        return error.InvalidArguments;
    }
    const arch = std.meta.stringToEnum(Arch, args[1]) orelse return error.UnsupportedArchitecture;
    const io = init.io;
    const cwd = Dir.cwd();
    const dest = args[2];
    const root = try fresh(io, cwd, dest);
    errdefer cwd.deleteTree(io, dest) catch {};
    defer root.close(io);
    const files = try pack(io, a, cwd, args[3], root);
    try licenses(io, cwd, root);
    const target = try std.fmt.allocPrint(a, "-Dtarget={t}-linux-gnu", .{arch});
    const prefix = try std.fs.path.join(a, &.{ dest, "usr" });
    var child = try std.process.spawn(io, .{ .argv = &.{ "zig", "build", "player", target, "-Doptimize=ReleaseSafe", "--prefix", prefix } });
    defer child.kill(io);
    if (!(try child.wait(io)).success()) return error.BuildFailed;

    var header: [20]u8 = undefined;
    try checkElf(try root.readFile(io, player, &header), arch);
    try enable(io, root);
    std.debug.print("Staged {t} player, project and {d} WAV files in {s}\n", .{ arch, files, dest });
}

// The rack includes Grain and the performance display embeds the same
// lettering masks as the desktop. Keep their notices with the executable.
// The build of the player adds the one of Pure Data.
fn licenses(io: Io, repo: Dir, root: Dir) !void {
    try root.createDirPath(io, docs);
    try repo.copyFile("LICENSE", root, docs ++ "LICENSE", io, .{});
    try repo.copyFile("src/grain/LICENSE", root, docs ++ "GRAIN-LICENSE.txt", io, .{});
    try repo.copyFile("src/app/assets/FONT-LICENSE.txt", root, docs ++ "FONT-LICENSE.txt", io, .{});
}

fn fresh(io: Io, cwd: Dir, path: []const u8) !Dir {
    if (path.len == 0 or try cwd.createDirPathStatus(io, path, .default_dir) == .existed) return error.OutputExists;
    return cwd.openDir(io, path, .{ .follow_symlinks = false });
}

fn checkElf(header: []const u8, arch: Arch) !void {
    if (header.len < 20 or !std.mem.startsWith(u8, header, "\x7fELF\x02\x01")) return error.ExpectedLinuxExecutable;
    const machine: u16 = switch (arch) {
        .x86_64 => 62,
        .aarch64 => 183,
    };
    if (std.mem.readInt(u16, header[18..20], .little) != machine) return error.WrongArchitecture;
}

fn enable(io: Io, root: Dir) !void {
    try root.createDirPath(io, "etc/symbiosis");
    try root.createDirPath(io, wants);
    try root.writeFile(io, .{ .sub_path = "etc/symbiosis/player.conf", .data = @embedFile("player.conf") });
    try root.writeFile(io, .{ .sub_path = service, .data = @embedFile("symbiosis-player.service") });
    try root.symLink(io, "../symbiosis-player.service", enabled, .{});
}

// Only the external audio references in app/project.zig. Samplers and drums
// are already embedded. Full project validation still belongs to the player.
const Take = struct { path: []const u8 = "", part: ?struct { of: []const u8 } = null };
const Clip = struct { sound: ?struct { path: []const u8 = "", takes: []const Take = &.{} } = null };
const Track = struct {
    deck: ?struct { path: []const u8 = "" } = null,
    clips: []const Clip,
    line: ?struct { clips: []const Clip } = null,
};
const Project = struct {
    symbiosis: u32,
    output: u32,
    modules: []const struct { kind: []const u8 },
    tracks: []const Track,
};
const Moved = struct { from: []const u8, to: []const u8 };
const List = struct { symbiosis: u32 = 1, places: []const Moved = &.{} };

fn pack(io: Io, a: Allocator, cwd: Dir, path: []const u8, root: Dir) !usize {
    if (!std.mem.endsWith(u8, path, ".symbiosis")) return error.ExpectedProject;
    const text = try cwd.readFileAlloc(io, path, a, .limited(320 * 1024 * 1024));
    const data = try std.json.parseFromSliceLeaky(Project, a, text, .{ .ignore_unknown_fields = true });
    for (data.modules) |m| if (std.mem.eql(u8, m.kind, "plugin")) {
        std.debug.print("This project contains plug-ins. Linux playback skips them. Freeze those tracks before a show.\n", .{});
        break;
    };
    try root.createDirPath(io, "usr/share/symbiosis");
    try root.writeFile(io, .{ .sub_path = song, .data = text });

    const home = try cwd.openDir(io, std.fs.path.dirname(path) orelse ".", .{});
    defer home.close(io);
    const folder = try std.fmt.allocPrint(a, "{s} Sounds", .{std.fs.path.stem(path)});
    const collected = home.openDir(io, folder, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
    defer if (collected) |dir| dir.close(io);
    var media = Media{ .home = home, .collected = collected, .root = root, .io = io, .a = a };
    if (collected) |dir| if (try regular(io, dir, "Collected.json") != null) {
        const list = try dir.readFileAlloc(io, "Collected.json", a, .limited(320 * 1024 * 1024));
        media.old = try std.json.parseFromSliceLeaky(List, a, list, .{ .ignore_unknown_fields = true });
    };
    for (data.tracks) |track| {
        if (track.deck) |deck| try media.add(deck.path);
        for ([_][]const Clip{ track.clips, if (track.line) |line| line.clips else &.{} }) |clips| for (clips) |clip| {
            const sound = clip.sound orelse continue;
            if (sound.takes.len == 0) try media.add(sound.path);
            for (sound.takes) |take| {
                try media.add(take.path);
                if (take.part) |part| try media.add(part.of);
            }
        };
    }
    if (media.files.items.len != 0) {
        const map = try std.json.Stringify.valueAlloc(a, List{ .places = media.files.items }, .{});
        try root.writeFile(io, .{ .sub_path = sounds ++ "/Collected.json", .data = map });
    }
    return media.files.items.len;
}

const Media = struct {
    home: Dir,
    collected: ?Dir = null,
    root: Dir,
    io: Io,
    a: Allocator,
    old: List = .{},
    files: std.ArrayList(Moved) = .empty,
    /// True for files resolved by explicit collection records. Two different
    /// paths may share a file only if both have such a record.
    used: std.AutoHashMapUnmanaged(Io.File.INode, bool) = .empty,

    /// Never open arbitrary absolute paths from a song. Use only regular WAVs
    /// beside the project or in its own collection. Generate portable names
    /// and the same relocation list that Project.load reads on the target.
    fn add(m: *Media, path: []const u8) !void {
        if (path.len == 0) return;
        for (m.files.items) |file| if (std.mem.eql(u8, path, file.from)) return;
        errdefer if (!@import("builtin").is_test) std.debug.print("Could not stage {s}. Collect the project's WAV files beside the song first.\n", .{path});
        var name = std.fs.path.basename(path);
        var src = m.home;
        var mapped = false;
        if (m.collected) |dir| {
            for (m.old.places) |entry| {
                if (!std.mem.eql(u8, path, entry.from)) continue;
                if (mapped and !std.mem.eql(u8, name, std.fs.path.basename(entry.to))) return error.AmbiguousMedia;
                name = std.fs.path.basename(entry.to);
                src = dir;
                mapped = true;
            }
            if (!mapped and try regular(m.io, dir, name) != null) {
                if (try regular(m.io, m.home, name) != null) return error.AmbiguousMedia;
                src = dir;
            }
        }
        if (!std.ascii.eqlIgnoreCase(std.fs.path.extension(name), ".wav")) return error.UnsupportedMedia;
        const inode = try regular(m.io, src, name) orelse return error.MissingAudio;
        const previous = try m.used.getOrPut(m.a, inode);
        if (previous.found_existing and !(mapped and previous.value_ptr.*)) return error.AmbiguousMedia;
        previous.value_ptr.* = mapped;
        const target = try std.fmt.allocPrint(m.a, "{d}.wav", .{m.files.items.len});
        const dest = try std.fs.path.join(m.a, &.{ sounds, target });
        try src.copyFile(name, m.root, dest, m.io, .{ .make_path = true, .permissions = .default_file });
        try m.files.append(m.a, .{ .from = path, .to = target });
    }
};

fn regular(io: Io, dir: Dir, name: []const u8) !?Io.File.INode {
    const info = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    if (info.kind != .file) return error.UnsafeMedia;
    return info.inode;
}

const T = std.testing;

test "a fresh overlay enables only its own player and refuses a reused destination" {
    var tmp = T.tmpDir(.{});
    defer tmp.cleanup();
    const io = T.io;
    const root = try fresh(io, tmp.dir, "test stage");
    defer root.close(io);
    try enable(io, root);
    try T.expectError(error.OutputExists, fresh(io, tmp.dir, "test stage"));
    var buf: [2048]u8 = undefined;
    const len = try root.readLink(io, enabled, &buf);
    try T.expectEqualStrings("../symbiosis-player.service", buf[0..len]);
    const active = try root.readFile(io, enabled, &buf);
    try T.expectEqualStrings(@embedFile("symbiosis-player.service"), active);
    try T.expect(std.mem.find(u8, active, "ExecStart=/" ++ player ++ " ") != null);
    try T.expect(std.mem.find(u8, active, " $HARDWARE /" ++ song ++ "\n") != null);
    try T.expect(std.mem.find(u8, active, "--seconds") == null);
    try T.expectEqual(1, std.mem.count(u8, active, "\nSupplementaryGroups="));
    try T.expect(std.mem.find(u8, active, "\nSupplementaryGroups=audio\n") != null);
    const config = try root.readFile(io, "etc/symbiosis/player.conf", &buf);
    try T.expectEqualStrings(@embedFile("player.conf"), config);
    try T.expectEqual(1, std.mem.count(u8, config, "\nHARDWARE="));
    try T.expect(std.mem.find(u8, config, "\nHARDWARE=\n") != null);
}

test "the overlay includes the rack and touchscreen notices" {
    var tmp = T.tmpDir(.{});
    defer tmp.cleanup();
    const io = T.io;
    try tmp.dir.createDirPath(io, "src/grain");
    try tmp.dir.createDirPath(io, "src/app/assets");
    try tmp.dir.writeFile(io, .{ .sub_path = "LICENSE", .data = "app" });
    try tmp.dir.writeFile(io, .{ .sub_path = "src/grain/LICENSE", .data = "rack" });
    try tmp.dir.writeFile(io, .{ .sub_path = "src/app/assets/FONT-LICENSE.txt", .data = "fonts" });
    const root = try fresh(io, tmp.dir, "overlay");
    defer root.close(io);
    try licenses(io, tmp.dir, root);
    var buf: [32]u8 = undefined;
    try T.expectEqualStrings("app", try root.readFile(io, docs ++ "LICENSE", &buf));
    try T.expectEqualStrings("rack", try root.readFile(io, docs ++ "GRAIN-LICENSE.txt", &buf));
    try T.expectEqualStrings("fonts", try root.readFile(io, docs ++ "FONT-LICENSE.txt", &buf));
}

test "staging includes only referenced WAVs, once per path, across decks, takes, origins and timeline" {
    var tmp = T.tmpDir(.{});
    defer tmp.cleanup();
    const io = T.io;
    const root = try fresh(io, tmp.dir, "overlay");
    defer root.close(io);
    const json =
        \\{"symbiosis":22,"output":1,"modules":[{"kind":"out"},{"kind":"sampler","sample":{"pcm":"abc"}},
        \\ {"kind":"drums","pads":[{"sample":{"data":"xyz"}}]}],"tracks":[
        \\ {"deck":{"path":"/old/deck.wav"},"clips":[{"sound":{"path":"/old/deck.wav"}}],
        \\  "line":{"clips":[{"sound":{"takes":[{"path":"take.wav","part":{"of":"origin.WAV"}}]}}]}}
        \\]}
    ;
    try tmp.dir.writeFile(io, .{ .sub_path = "Room A.symbiosis", .data = json });
    try tmp.dir.createDirPath(io, "Room A Sounds");
    try tmp.dir.writeFile(io, .{ .sub_path = "Room A Sounds/Collected.json", .data =
        \\{"places":[{"from":"/old/deck.wav","to":"moved.wav"}]}
    });
    try tmp.dir.writeFile(io, .{ .sub_path = "Room A Sounds/moved.wav", .data = "a" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Room A Sounds/take.wav", .data = "b" });
    try tmp.dir.writeFile(io, .{ .sub_path = "origin.WAV", .data = "c" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Room A Sounds/unused.wav", .data = "d" });
    var arena = std.heap.ArenaAllocator.init(T.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try T.expectEqual(3, try pack(io, a, tmp.dir, "Room A.symbiosis", root));
    var buf: [1024]u8 = undefined;
    try T.expectEqualStrings(json, try root.readFile(io, song, &buf));
    const map = try root.readFile(io, sounds ++ "/Collected.json", &buf);
    const index = try std.json.parseFromSliceLeaky(List, a, map, .{ .allocate = .alloc_always });
    try T.expectEqual(3, index.places.len);
    for (index.places, [_][]const u8{ "/old/deck.wav", "take.wav", "origin.WAV" }, "abc") |entry, from, byte| {
        try T.expectEqualStrings(from, entry.from);
        const staged = try std.fs.path.join(a, &.{ sounds, entry.to });
        try T.expectEqualSlices(u8, &.{byte}, try root.readFile(io, staged, &buf));
    }
}

test "missing files, symlinks and incompatible formats cannot become staged recordings" {
    var tmp = T.tmpDir(.{});
    defer tmp.cleanup();
    var media = Media{ .home = tmp.dir, .root = tmp.dir, .io = T.io, .a = T.allocator };
    try T.expectError(error.MissingAudio, media.add("/elsewhere/missing.wav"));
    try T.expectError(error.UnsupportedMedia, media.add("clip.flac"));
    try tmp.dir.symLink(T.io, "/nonexistent/elsewhere.wav", "link.wav", .{});
    try T.expectError(error.UnsafeMedia, media.add("link.wav"));
}

test "different paths with a common basename require unambiguous collection records" {
    var tmp = T.tmpDir(.{});
    defer tmp.cleanup();
    const io = T.io;
    const folder = try fresh(io, tmp.dir, "Set Sounds");
    defer folder.close(io);
    try folder.writeFile(io, .{ .sub_path = "loop.wav", .data = "1" });
    var arena = std.heap.ArenaAllocator.init(T.allocator);
    defer arena.deinit();
    var media = Media{ .home = tmp.dir, .collected = folder, .root = tmp.dir, .io = io, .a = arena.allocator() };
    try media.add("/a/loop.wav");
    try T.expectError(error.AmbiguousMedia, media.add("/b/loop.wav"));
    try tmp.dir.writeFile(io, .{ .sub_path = "loop.wav", .data = "2" });
    try T.expectError(error.AmbiguousMedia, media.add("/c/loop.wav"));
    try folder.writeFile(io, .{ .sub_path = "other.wav", .data = "3" });
    media.old.places = &.{.{ .from = "/b/loop.wav", .to = "other.wav" }};
    try media.add("/b/loop.wav");
    var buf: [1]u8 = undefined;
    try T.expectEqualStrings("1", try tmp.dir.readFile(io, sounds ++ "/0.wav", &buf));
    try T.expectEqualStrings("3", try tmp.dir.readFile(io, sounds ++ "/1.wav", &buf));
}

test "refuse a truncated or wrong-architecture executable before enabling" {
    var header: [20]u8 = @splat(0);
    try T.expectError(error.ExpectedLinuxExecutable, checkElf(header[0..19], .aarch64));
    @memcpy(header[0..6], "\x7fELF\x02\x01");
    header[18] = 183;
    try checkElf(&header, .aarch64);
    try T.expectError(error.WrongArchitecture, checkElf(&header, .x86_64));
    header[18] = 62;
    try checkElf(&header, .x86_64);
}
