//! A patch as it was at some moment, for Undo. Many of them are kept, and all files that
//! did not change are there only once. Main thread only.
const std = @import("std");
const Package = @import("package.zig");
const Alloc = std.mem.Allocator;
const Draft = @This();

const Blob = struct { refs: usize, data: []u8 };
const File = struct { name: []u8, blob: *Blob };

alloc: Alloc,
refs: usize = 1,
files: []File,
/// Where it came from, and whether it followed that file then.
path: []u8,
linked: bool,
/// Where the knobs stood when it was last the one that plays.
settings: []Package.Setting = &.{},

/// What it has in common with another one is shared.
pub fn make(alloc: Alloc, p: *const Package, path: []const u8, linked: bool, near: ?*const Draft) !*Draft {
    const d = try alloc.create(Draft);
    errdefer alloc.destroy(d);
    const own = try alloc.dupe(u8, path);
    errdefer alloc.free(own);
    const files = try alloc.alloc(File, p.files.items.len);
    var n: usize = 0;
    errdefer {
        for (files[0..n]) |f| drop(alloc, f);
        alloc.free(files);
    }
    for (p.files.items) |f| {
        const name = try alloc.dupe(u8, f.name);
        errdefer alloc.free(name);
        const blob = if (near) |x| x.has(f.name, f.data) else null;
        if (blob) |b| {
            b.refs += 1;
            files[n] = .{ .name = name, .blob = b };
        } else {
            const b = try alloc.create(Blob);
            errdefer alloc.destroy(b);
            b.* = .{ .refs = 1, .data = try alloc.dupe(u8, f.data) };
            files[n] = .{ .name = name, .blob = b };
        }
        n += 1;
    }
    d.* = .{ .alloc = alloc, .files = files, .path = own, .linked = linked };
    return d;
}
fn drop(alloc: Alloc, f: File) void {
    alloc.free(f.name);
    f.blob.refs -= 1;
    if (f.blob.refs > 0) return;
    alloc.free(f.blob.data);
    alloc.destroy(f.blob);
}
pub fn hold(d: *Draft) *Draft {
    d.refs += 1;
    return d;
}
pub fn release(d: *Draft) void {
    d.refs -= 1;
    if (d.refs > 0) return;
    const alloc = d.alloc;
    for (d.files) |f| drop(alloc, f);
    alloc.free(d.files);
    alloc.free(d.path);
    alloc.free(d.settings);
    alloc.destroy(d);
}
fn has(d: *const Draft, name: []const u8, data: []const u8) ?*Blob {
    for (d.files) |f| if (std.mem.eql(u8, f.name, name)) return if (std.mem.eql(u8, f.blob.data, data)) f.blob else null;
    return null;
}
pub fn same(d: *const Draft, p: *const Package, linked: bool) bool {
    if (d.linked != linked or d.files.len != p.files.items.len) return false;
    for (p.files.items) |f| if (d.has(f.name, f.data) == null) return false;
    return std.mem.eql(u8, d.files[0].name, p.files.items[0].name);
}
pub fn unpack(d: *const Draft, alloc: Alloc) !Package {
    var p = Package.init(alloc);
    errdefer p.deinit();
    for (d.files) |f| try p.add(f.name, f.blob.data);
    return p;
}
