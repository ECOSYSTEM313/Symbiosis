//! Writes the Info.plist of a bundle with plug-ins, for the build. Audio Units are only
//! found by what stands there, so that one lists all of them.
const std = @import("std");
const Shelf = @import("plug/shelf.zig");
const unit = @import("plug/unit.zig");

pub fn main(init: std.process.Init) !void {
    var args = init.minimal.args.iterate();
    _ = args.next();
    const kind = args.next() orelse return error.Usage;
    var buf: [4096]u8 = undefined;
    var file = std.Io.File.stdout().writer(init.io, &buf);
    const w = &file.interface;
    try w.print(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        \\<plist version="1.0">
        \\<dict>
        \\<key>CFBundleDevelopmentRegion</key><string>en</string>
        \\<key>CFBundleExecutable</key><string>Symbiosis</string>
        \\<key>CFBundleIdentifier</key><string>com.deastrobooking.symbiosis.{s}</string>
        \\<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
        \\<key>CFBundleName</key><string>Symbiosis</string>
        \\<key>CFBundlePackageType</key><string>BNDL</string>
        \\<key>CFBundleSignature</key><string>Symb</string>
        \\<key>CFBundleShortVersionString</key><string>{s}</string>
        \\<key>CFBundleVersion</key><string>{s}</string>
        \\<key>LSMinimumSystemVersion</key><string>12.0</string>
        \\<key>NSHighResolutionCapable</key><true/>
        \\
    , .{ kind, Shelf.version, Shelf.version });
    if (std.mem.eql(u8, kind, "component")) {
        try w.writeAll("<key>AudioComponents</key>\n<array>\n");
        for (Shelf.all) |*d| {
            try w.writeAll("<dict><key>type</key><string>");
            try w.writeAll(if (d.instrument()) "aumu" else "aufx");
            try w.print("</string><key>subtype</key><string>{s}</string><key>manufacturer</key><string>Symb</string><key>name</key><string>" ++ Shelf.maker ++ ": ", .{d.code()});
            try escaped(w, d.name);
            try w.writeAll("</string><key>description</key><string>");
            try escaped(w, d.what);
            try w.print("</string><key>version</key><integer>{d}</integer><key>factoryFunction</key><string>SymbiosisUnit</string><key>sandboxSafe</key><true/></dict>\n", .{unit.version});
        }
        try w.writeAll("</array>\n");
    }
    try w.writeAll("</dict>\n</plist>\n");
    try w.flush();
}
fn escaped(w: *std.Io.Writer, text: []const u8) !void {
    for (text) |c| switch (c) {
        '&' => try w.writeAll("&amp;"),
        '<' => try w.writeAll("&lt;"),
        '>' => try w.writeAll("&gt;"),
        else => try w.writeByte(c),
    };
}
