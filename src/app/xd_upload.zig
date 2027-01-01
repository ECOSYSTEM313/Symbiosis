//! Optional transfer through the artist's own Korg logue-cli. AppKit owns
//! the chooser and confirmation. The child does the USB work independently.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const class = cocoa.objc_getClass;
const call = cocoa.call;
const string = cocoa.string;

// Accessed only from the macOS main thread. Retain the task until poll()
// observes termination, even across project changes.
var pending: ?Obj = null;
var choosing = false;

pub fn active() bool {
    return choosing or pending != null;
}

fn correctName(path: []const u8) bool {
    return std.fs.path.isAbsolute(path) and std.mem.eql(u8, std.fs.path.basename(path), "logue-cli");
}

/// Korg documents omission of -s as first free slot. Never supply a slot
/// number, and never reinterpret the file name as a shell expression.
fn arguments(tool: Text, unit: Text) [3]Text {
    return .{ tool, "--load", unit };
}

fn confirm(resource: Text) bool {
    const panel = call(Obj, class("NSAlert"), "new", .{});
    defer call(void, panel, "release", .{});
    var buf: [100]u8 = undefined;
    const label = if (std.mem.eql(u8, std.mem.span(resource), "Symbiosis")) "Tide Pool" else std.mem.span(resource);
    const prompt = std.fmt.bufPrintSentinel(&buf, "Write {s} to the minilogue xd?", .{label}, 0) catch return false;
    call(void, panel, "setMessageText:", .{string(prompt)});
    call(void, panel, "setInformativeText:", .{string(
        "Symbiosis will run the logue-cli executable you selected to write the first free user oscillator slot. " ++
            "Use a trusted copy from Korg. Back up your library first. Keep only the target xd connected and leave it powered on until the transfer finishes.",
    )});
    _ = call(Obj, panel, "addButtonWithTitle:", .{string("Cancel")});
    _ = call(Obj, panel, "addButtonWithTitle:", .{string("Write to free slot")});
    return call(isize, panel, "runModal", .{}) == 1001;
}

pub fn begin(eligible: *const fn () bool, resource: Text) []const u8 {
    if (active()) return "A minilogue xd transfer is already in progress.";
    const unavailable = "Stop playback and connect only one minilogue xd before transferring.";
    if (!eligible()) return unavailable;
    choosing = true;
    defer choosing = false;

    const bundle = call(Obj, class("NSBundle"), "mainBundle", .{});
    const path = call(?Obj, bundle, "pathForResource:ofType:", .{ string(resource), string("mnlgxdunit") }) orelse
        return "Oscillator missing. Use the installed Symbiosis.app with its bundled library.";
    const helper = call(?Obj, bundle, "pathForAuxiliaryExecutable:", .{string("xd-transfer")}) orelse
        return "Transfer helper missing. Use the installed Symbiosis.app.";
    const helper_url = call(Obj, class("NSURL"), "fileURLWithPath:", .{helper});
    const unit = call(?Text, path, "UTF8String", .{}) orelse return "Cannot read the oscillator path.";
    const picker = call(Obj, class("NSOpenPanel"), "openPanel", .{});
    call(void, picker, "setTitle:", .{string("Select Korg logue-cli")});
    call(void, picker, "setMessage:", .{string("Choose the logue-cli executable from Korg. You will confirm the transfer next.")});
    call(void, picker, "setPrompt:", .{string("Choose")});
    call(void, picker, "setCanChooseDirectories:", .{false});
    call(void, picker, "setCanChooseFiles:", .{true});
    call(void, picker, "setAllowsMultipleSelection:", .{false});
    const files = call(Obj, class("NSFileManager"), "defaultManager", .{});
    const app = call(Obj, bundle, "bundleURL", .{});
    const prefix = call(Obj, call(Obj, app, "URLByDeletingLastPathComponent", .{}), "URLByDeletingLastPathComponent", .{});
    const tools = call(Obj, prefix, "URLByAppendingPathComponent:", .{string("tools/logue-cli-osx-0.07-2b")});
    if (call(bool, files, "fileExistsAtPath:", .{call(Obj, tools, "path", .{})})) {
        call(void, picker, "setDirectoryURL:", .{tools});
    }
    const cancelled = "Transfer cancelled. No oscillator was sent.";
    if (call(isize, picker, "runModal", .{}) != 1) return cancelled;
    const url = call(?Obj, picker, "URL", .{}) orelse return cancelled;
    const name = call(?Obj, url, "path", .{}) orelse return cancelled;
    const cli = call(?Text, name, "UTF8String", .{}) orelse return cancelled;
    if (!call(bool, url, "isFileURL", .{}) or !correctName(std.mem.span(cli)) or
        !call(bool, files, "isExecutableFileAtPath:", .{name})) return "Choose the executable named logue-cli from Korg.";
    if (!confirm(resource)) return cancelled;
    // The device list and transport can change during the two modal panels.
    if (!eligible()) return unavailable;

    const task = call(Obj, class("NSTask"), "new", .{});
    const args = call(Obj, class("NSMutableArray"), "array", .{});
    for (arguments(cli, unit)) |arg| call(void, args, "addObject:", .{string(arg)});
    call(void, task, "setExecutableURL:", .{helper_url});
    call(void, task, "setArguments:", .{args});
    call(void, task, "setStandardInput:", .{call(Obj, class("NSFileHandle"), "fileHandleWithNullDevice", .{})});
    var problem: ?Obj = null;
    if (!call(bool, task, "launchAndReturnError:", .{&problem})) {
        call(void, task, "release", .{});
        if (problem) |err| {
            const alert = call(Obj, class("NSAlert"), "alertWithError:", .{err});
            _ = call(isize, alert, "runModal", .{});
        }
        return "Cannot launch xd-transfer. Check the installed app.";
    }
    pending = task;
    return "Checking oscillator slots. Keep the minilogue xd connected and powered on.";
}

fn result(reason: isize, status: c_int) []const u8 {
    if (reason != 1) return "Transfer interrupted. Check the xd slot list before retrying.";
    return switch (status) {
        0 => "Oscillator verified on the xd. Use USR and TYPE to find its slot.",
        2 => "Korg could not validate this oscillator. Check the package and CLI.",
        3 => "Check the xd connection and close other transfers before trying again.",
        4 => "That oscillator is already installed. No slots were changed.",
        5 => "The oscillator bank is full. No slots were changed.",
        else => "Could not verify the transfer. Check the xd slot list before retrying.",
    };
}

pub fn poll() ?[]const u8 {
    const task = pending orelse return null;
    if (call(bool, task, "isRunning", .{})) return null;
    pending = null;
    defer call(void, task, "release", .{});
    return result(call(isize, task, "terminationReason", .{}), call(c_int, task, "terminationStatus", .{}));
}

test "minilogue xd transfer accepts only a selected logue-cli and passes one literal path without a slot" {
    const expect = std.testing.expect;
    try expect(correctName("/Some Folder/Korg/logue-cli"));
    try expect(!correctName("logue-cli"));
    try expect(!correctName("/tmp/other-logue-cli"));
    try expect(!correctName("/bin/sh"));
    const unit = "/My Music/$Artist's Files/Symbiosis.mnlgxdunit";
    const args = arguments("/Some Folder/Korg/logue-cli", unit);
    try std.testing.expectEqualStrings("/Some Folder/Korg/logue-cli", std.mem.span(args[0]));
    try std.testing.expectEqualStrings("--load", std.mem.span(args[1]));
    try std.testing.expectEqualStrings(unit, std.mem.span(args[2]));
    try expect(!std.mem.eql(u8, result(1, 0), result(1, 1)));
    try expect(!std.mem.eql(u8, result(1, 0), result(2, 0)));
}
