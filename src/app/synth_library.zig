//! Local synthesizer sounds. Each model owns a directory and validates
//! its own fixed-size control data. File names are always single components.
const std = @import("std");
const Label = @import("../rack/label.zig");
const Alloc = std.mem.Allocator;
const Io = std.Io;

pub fn Store(comptime Model: type, comptime Sound: type, comptime suffix: []const u8) type {
    return WithFile(Model, Sound, suffix, struct {
        version: u8,
        sound: Sound,

        pub fn from(sound: Sound) @This() {
            return .{ .version = 1, .sound = sound };
        }
        pub fn company(m: Model) []const u8 {
            return m.company();
        }
        pub fn model(file: *const @This()) Model {
            return file.sound.model;
        }
        pub fn valid(file: *const @This()) bool {
            return file.version == 1 and (!@hasDecl(Sound, "valid") or file.sound.valid());
        }
    });
}

/// Existing formats can supply a different version field and model tag.
pub fn WithFile(comptime Model: type, comptime Sound: type, comptime suffix: []const u8, comptime File: type) type {
    return struct {
        fn titleOk(title: []const u8) bool {
            return title.len > 0 and title[0] != '.' and std.mem.findAny(u8, title, "/\\:") == null and
                std.mem.eql(u8, Label.from(title).text(), title);
        }
        fn path(a: Alloc, root: []const u8, model: Model, title: ?[]const u8) ![]u8 {
            if (root.len == 0) return error.NoPlace;
            if (title) |t| {
                if (!titleOk(t)) return error.InvalidName;
                return std.fmt.allocPrint(a, "{s}/{s}/{s}/{s}" ++ suffix, .{ root, File.company(model), model.title(), t });
            }
            return std.fmt.allocPrint(a, "{s}/{s}/{s}", .{ root, File.company(model), model.title() });
        }
        pub const Library = struct {
            names: std.ArrayList(Label) = .empty,
            first: usize = 0,
            name: Label = .{},

            pub fn refresh(lib: *Library, a: Alloc, io: Io, root: []const u8, model: Model) !void {
                lib.names.clearRetainingCapacity();
                lib.first = 0;
                const folder = try path(a, root, model, null);
                defer a.free(folder);
                var dir = Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch |e| if (e == error.FileNotFound) return else return e;
                defer dir.close(io);
                var it = dir.iterate();
                while (try it.next(io)) |item| {
                    if (item.kind != .file or !std.mem.endsWith(u8, item.name, suffix)) continue;
                    const stem = item.name[0 .. item.name.len - suffix.len];
                    if (titleOk(stem)) try lib.names.append(a, Label.from(stem));
                }
                std.mem.sort(Label, lib.names.items, {}, struct {
                    fn before(_: void, x: Label, y: Label) bool {
                        return std.ascii.lessThanIgnoreCase(x.text(), y.text());
                    }
                }.before);
            }
        };

        pub fn save(a: Alloc, io: Io, root: []const u8, title: []const u8, sound: Sound) !void {
            const entry = File.from(sound);
            const file = try path(a, root, entry.model(), title);
            defer a.free(file);
            const text = try std.json.Stringify.valueAlloc(a, entry, .{ .whitespace = .indent_2 });
            defer a.free(text);
            const cwd = Io.Dir.cwd();
            try cwd.createDirPath(io, std.fs.path.dirname(file).?);
            // A new name is required. Never truncate a prior take, even on a race.
            const out = try cwd.createFile(io, file, .{ .exclusive = true });
            errdefer cwd.deleteFile(io, file) catch {};
            defer out.close(io);
            try out.writeStreamingAll(io, text);
            try out.sync(io);
        }

        pub fn load(a: Alloc, io: Io, root: []const u8, model: Model, title: []const u8) !Sound {
            const file = try path(a, root, model, title);
            defer a.free(file);
            const bytes = try Io.Dir.cwd().readFileAlloc(io, file, a, .limited(16384));
            defer a.free(bytes);
            const parsed = try std.json.parseFromSlice(File, a, bytes, .{});
            defer parsed.deinit();
            const f = parsed.value;
            if (f.model() != model or !f.valid()) return error.InvalidSound;
            return f.sound;
        }
    };
}

test "synth library separates mappings, rejects wrong model and version, preserves first take" {
    const Model = enum {
        cc,
        nrpn,
        pub fn company(_: @This()) []const u8 {
            return "Maker";
        }
        pub fn title(self: @This()) []const u8 {
            return @tagName(self);
        }
    };
    const Sound = struct { model: Model, cutoff: u14 };
    const Files = Store(Model, Sound, ".synth.json");
    const io = std.testing.io;
    const a = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path: [std.fs.max_path_bytes]u8 = undefined;
    const root = path[0..try tmp.dir.realPath(io, &path)];
    var lib = Files.Library{};
    defer lib.names.deinit(a);
    const sound = Sound{ .model = .nrpn, .cutoff = 513 };
    try Files.save(a, io, root, "Tone", sound);
    try std.testing.expectError(error.PathAlreadyExists, Files.save(a, io, root, "Tone", .{ .model = .nrpn, .cutoff = 1 }));
    try std.testing.expectError(error.InvalidName, Files.save(a, io, root, "../Other", sound));
    try std.testing.expectEqual(sound, try Files.load(a, io, root, .nrpn, "Tone"));
    try Files.save(a, io, root, "bell", sound);
    try lib.refresh(a, io, root, .nrpn);
    try std.testing.expectEqual(2, lib.names.items.len);
    try std.testing.expectEqualStrings("bell", lib.names.items[0].text());
    try lib.refresh(a, io, root, .cc);
    try std.testing.expectEqual(0, lib.names.items.len);
    const name = "Maker/nrpn/Tone.synth.json";
    try tmp.dir.writeFile(io, .{ .sub_path = name, .data =
        \\{"version":1,"sound":{"model":"cc","cutoff":31}}
    });
    try std.testing.expectError(error.InvalidSound, Files.load(a, io, root, .nrpn, "Tone"));
    try tmp.dir.writeFile(io, .{ .sub_path = name, .data =
        \\{"version":2,"sound":{"model":"nrpn","cutoff":31}}
    });
    try std.testing.expectError(error.InvalidSound, Files.load(a, io, root, .nrpn, "Tone"));
}
