//! CLAP preset-discovery/2. The plug-in supplies providers, locations and
//! load keys. Keep their strings only as owned copies after provider teardown.
const std = @import("std");
const abi = @import("clip").clap;
const Label = @import("../label.zig");
const Alloc = std.mem.Allocator;
const Str = abi.String;
const Catalog = @This();
const limit = 4000;

pub const Loader = extern struct {
    load: *const fn (*const abi.Plugin, u32, ?Str, ?Str) callconv(.c) bool,
};
pub const Descriptor = extern struct {
    version: abi.Version = .{},
    id: Str,
    name: Str,
    vendor: ?Str = null,
};
pub const Factory = extern struct {
    count: *const fn (*const Factory) callconv(.c) u32,
    descriptor: *const fn (*const Factory, u32) callconv(.c) ?*const Descriptor,
    create: *const fn (*const Factory, *const Indexer, Str) callconv(.c) ?*const Provider,
};
pub const Provider = extern struct {
    desc: *const Descriptor,
    data: ?*anyopaque,
    init: *const fn (*const Provider) callconv(.c) bool,
    destroy: *const fn (*const Provider) callconv(.c) void,
    metadata: *const fn (*const Provider, u32, ?Str, *const Receiver) callconv(.c) bool,
    extension: *const fn (*const Provider, Str) callconv(.c) ?*const anyopaque,
};
const Location = extern struct { flags: u32 = 0, name: Str, kind: u32, path: ?Str = null };
const Filetype = extern struct { name: Str, description: ?Str = null, ext: ?Str };
pub const Indexer = extern struct {
    version: abi.Version = .{},
    name: Str = "Symbiosis",
    vendor: Str = "ECOSYSTEM",
    url: Str = "",
    host_version: Str = "1",
    data: *Scan,
    filetype: *const fn (*const Indexer, *const Filetype) callconv(.c) bool = &filetype,
    location: *const fn (*const Indexer, *const Location) callconv(.c) bool = &location,
    soundpack: *const fn (*const Indexer, *const anyopaque) callconv(.c) bool = &soundpack,
    extension: *const fn (*const Indexer, Str) callconv(.c) ?*const anyopaque = &extension,
};
const Id = extern struct { format: Str, id: Str };
const Text = *const fn (*const Receiver, ?Str) callconv(.c) void;
pub const Receiver = extern struct {
    data: *Scan,
    problem: *const fn (*const Receiver, i32, ?Str) callconv(.c) void = &problem,
    begin: *const fn (*const Receiver, ?Str, ?Str) callconv(.c) bool = &begin,
    identify: *const fn (*const Receiver, *const Id) callconv(.c) void = &identify,
    pack: Text = &ignore,
    flags: *const fn (*const Receiver, u32) callconv(.c) void = &flags,
    creator: Text = &ignore,
    description: Text = &ignore,
    times: *const fn (*const Receiver, u64, u64) callconv(.c) void = &times,
    feature: Text = &ignore,
    extra: *const fn (*const Receiver, ?Str, ?Str) callconv(.c) void = &extra,
};
fn soundpack(_: *const Indexer, _: *const anyopaque) callconv(.c) bool {
    return true;
}
fn extension(_: *const Indexer, _: Str) callconv(.c) ?*const anyopaque {
    return null;
}
fn problem(r: *const Receiver, _: i32, _: ?Str) callconv(.c) void {
    r.data.bad = true;
}
fn ignore(_: *const Receiver, _: ?Str) callconv(.c) void {}
fn flags(_: *const Receiver, _: u32) callconv(.c) void {}
fn times(_: *const Receiver, _: u64, _: u64) callconv(.c) void {}
fn extra(_: *const Receiver, _: ?Str, _: ?Str) callconv(.c) void {}

const Item = struct { name: Label, path: ?Str, key: ?Str };
arena: ?std.heap.ArenaAllocator = null,
items: std.ArrayList(Item) = .empty,

pub fn deinit(c: *Catalog) void {
    if (c.arena) |*a| a.deinit();
    c.* = .{};
}
pub fn load(c: *const Catalog, p: *const abi.Plugin, loader: *const Loader, k: usize) !void {
    if (k >= c.items.items.len) return error.NoPreset;
    const item = c.items.items[k];
    if (!loader.load(p, @intFromBool(item.path == null), item.path, item.key)) return error.PluginState;
}
pub fn read(c: *Catalog, alloc: Alloc, io: ?std.Io, factory: *const Factory, id: Str) !void {
    c.deinit();
    c.arena = .init(alloc);
    errdefer c.deinit();
    const a = c.arena.?.allocator();
    var remaining: usize = 16000;
    var entries: usize = 16000;
    for (0..@min(factory.count(factory), 128)) |i| {
        if (c.items.items.len >= limit) break;
        const desc = factory.descriptor(factory, @intCast(i)) orelse continue;
        if (desc.version.major < 1) continue;
        var s = Scan{ .a = a, .id = id, .all = &c.items, .remaining = &remaining, .entries = &entries };
        const indexer = Indexer{ .data = &s };
        const p = factory.create(factory, &indexer, desc.id) orelse continue;
        defer p.destroy(p);
        const ok = p.init(p);
        if (s.oom) return error.OutOfMemory;
        if (!ok) continue;
        for (s.paths.items) |path| {
            if (c.items.items.len >= limit) break;
            if (path) |file| {
                try s.visit(io orelse continue, p, std.mem.span(file), 0);
            } else try s.inspect(p, null);
        }
    }
}
const Scan = struct {
    a: Alloc,
    all: *std.ArrayList(Item),
    id: Str,
    paths: std.ArrayList(?Str) = .empty,
    suffixes: std.ArrayList([]const u8) = .empty,
    remaining: *usize,
    entries: *usize,
    path: ?Str = null,
    item: ?Item = null,
    matches: bool = false,
    bad: bool = false,
    oom: bool = false,
    fn fail(s: *Scan) bool {
        s.oom = true;
        return false;
    }
    fn finish(s: *Scan) void {
        if (s.item) |it| if (s.matches and !s.bad and s.all.items.len < limit) {
            s.all.append(s.a, it) catch {
                s.oom = true;
            };
        };
        s.item = null;
        s.matches = false;
    }
    fn inspect(s: *Scan, p: *const Provider, path: ?Str) !void {
        s.path = path;
        s.bad = false;
        const start = s.all.items.len;
        const ok = p.metadata(p, @intFromBool(path == null), path, &.{ .data = s });
        s.finish();
        if (!ok or s.bad) s.all.shrinkRetainingCapacity(start);
        if (s.oom) return error.OutOfMemory;
    }
    fn visit(s: *Scan, io: std.Io, p: *const Provider, path: [:0]const u8, depth: usize) !void {
        if (depth > 8 or s.remaining.* == 0 or s.all.items.len >= limit) return;
        const cwd = std.Io.Dir.cwd();
        const stat = cwd.statFile(io, path, .{ .follow_symlinks = false }) catch return;
        if (stat.kind == .file) {
            const suffix = std.mem.trimStart(u8, std.fs.path.extension(path), ".");
            if (depth != 0 and s.suffixes.items.len > 0) {
                for (s.suffixes.items) |ext| {
                    if (std.ascii.eqlIgnoreCase(ext, suffix)) break;
                } else return;
            }
            return s.inspect(p, path.ptr);
        }
        if (stat.kind != .directory) return;
        var dir = cwd.openDir(io, path, .{ .iterate = true, .follow_symlinks = false }) catch return;
        defer dir.close(io);
        var it = dir.iterate();
        while (it.next(io) catch null) |e| {
            if (s.remaining.* == 0 or s.all.items.len >= limit) break;
            s.remaining.* -= 1;
            if ((e.kind != .directory and e.kind != .file) or e.name[0] == '.') continue;
            const child = try std.fs.path.joinZ(s.a, &.{ path, e.name });
            try s.visit(io, p, child, depth + 1);
        }
    }
};
fn filetype(index: *const Indexer, t: *const Filetype) callconv(.c) bool {
    const s = index.data;
    if (s.suffixes.items.len >= 128) return false;
    const raw = std.mem.span(t.ext orelse return false);
    const ext = std.mem.trimStart(u8, raw, ".");
    if (ext.len == 0 or ext.len > 128) return false;
    s.suffixes.append(s.a, s.a.dupe(u8, ext) catch return s.fail()) catch return s.fail();
    return true;
}
fn location(index: *const Indexer, loc: *const Location) callconv(.c) bool {
    const s = index.data;
    if (s.paths.items.len >= 1024) return false;
    const path: ?Str = switch (loc.kind) {
        0 => blk: {
            const raw = std.mem.span(loc.path orelse return false);
            if (!std.fs.path.isAbsolute(raw) or raw.len > std.fs.max_path_bytes) return false;
            break :blk s.a.dupeSentinel(u8, raw, 0) catch return s.fail();
        },
        1 => if (loc.path == null) null else return false,
        else => return false,
    };
    s.paths.append(s.a, path) catch return s.fail();
    return true;
}
fn begin(r: *const Receiver, name: ?Str, key: ?Str) callconv(.c) bool {
    const s = r.data;
    s.finish();
    if (s.oom or s.bad or s.all.items.len >= limit or s.entries.* == 0) return false;
    s.entries.* -= 1;
    const title = if (name) |n| std.mem.span(n) else if (s.path) |path| std.fs.path.stem(std.mem.span(path)) else return false;
    if (key != null and std.mem.len(key.?) > 4096) return false;
    s.item = .{ .name = .from(title), .path = s.path, .key = if (key) |k| s.a.dupeSentinel(u8, std.mem.span(k), 0) catch return s.fail() else null };
    return true;
}
fn identify(r: *const Receiver, id: *const Id) callconv(.c) void {
    const s = r.data;
    if (std.ascii.eqlIgnoreCase(std.mem.span(id.format), "clap") and std.mem.orderZ(u8, id.id, s.id) == .eq) s.matches = true;
}
