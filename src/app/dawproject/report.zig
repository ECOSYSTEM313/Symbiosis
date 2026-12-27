//! One preview for the File menu and command line. Storage is the job arena.
const std = @import("std");
const Report = @This();
a: std.mem.Allocator,
tracks: usize = 0,
clips: usize = 0,
notes: usize = 0,
files: usize = 0,
issues: usize = 0,
lines: std.ArrayList(u8) = .empty,
text: []const u8 = "",

/// Something to know that is no loss.
pub fn note(r: *Report, comptime fmt: []const u8, args: anytype) !void {
    if (r.lines.items.len > 512 * 1024) return error.ProjectTooLarge;
    try r.lines.print(r.a, "• " ++ fmt ++ "\n", args);
}
pub fn warn(r: *Report, comptime fmt: []const u8, args: anytype) !void {
    r.issues += 1;
    if (r.lines.items.len > 512 * 1024) return error.ProjectTooLarge;
    try r.lines.print(r.a, "• " ++ fmt ++ "\n", args);
}
fn plural(n: usize) []const u8 {
    return if (n == 1) "" else "s";
}
pub fn finish(r: *Report, importing: bool) !void {
    const message: []const u8 = if (!importing)
        "Creates a portable copy. The open Symbiosis song stays unchanged."
    else if (r.files == 0)
        "Opens as a new song."
    else
        "Opens as a new song. Embedded audio is copied to the Symbiosis import library.";
    r.text = try std.fmt.allocPrint(r.a, "{d} track{s}, {d} clip{s}, {d} note{s} and {d} audio file{s}.\n{s}\n\n{s}{s}", .{
        r.tracks, plural(r.tracks),                                                                                    r.clips,       plural(r.clips), r.notes, plural(r.notes), r.files, plural(r.files),
        message,  if (r.issues == 0) "No known conversion losses.\n" else "Review these changes before continuing.\n", r.lines.items,
    });
}
