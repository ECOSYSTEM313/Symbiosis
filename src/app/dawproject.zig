//! Portable, non-destructive DAWproject exchange, shared by File and the CLI.
const std = @import("std");
pub const Export = @import("dawproject/export.zig");
pub const Import = @import("dawproject/import.zig");
pub const prepare = Export.prepare;
pub const read = Import.read;
pub fn matches(path: []const u8) bool {
    return std.ascii.endsWithIgnoreCase(path, ".dawproject");
}
pub fn explain(err: anyerror) [:0]const u8 {
    return switch (err) {
        error.NoPlayableTracks => "The project has no playable note or audio tracks.",
        error.UnsupportedDAWproject => "This version of DAWproject is not supported. Use DAWproject 1.0.",
        error.MissingProjectXML => "The DAWproject archive has no project.xml.",
        error.InvalidDAWproject => "The DAWproject structure, timing or XML is invalid.",
        error.ZipTooLarge, error.ProjectTooLarge => "This file exceeds the project, media or archive limits.",
        error.TooManyTracks, error.TooManyReturns => "This project needs more than 256 tracks or four returns.",
        error.TooManyNotes, error.ClipTooLong => "A clip exceeds the length or note limit. Split it in the source project.",
        error.Recording => "Finish recording first.",
        error.NotASound, error.InvalidAudioOffset, error.TooLong => "An embedded recording or its play range could not be read.",
        error.AccessDenied => "Check folder access and try again.",
        error.OutOfMemory => "There is not enough memory for this project.",
        else => @errorName(err),
    };
}
test {
    _ = @import("dawproject/archive.zig");
    _ = @import("dawproject/xml.zig");
    _ = @import("dawproject/devices.zig");
    _ = @import("dawproject/media.zig");
    _ = @import("dawproject/transport.zig");
    _ = @import("dawproject/automation.zig");
    _ = @import("dawproject_tests.zig");
}
