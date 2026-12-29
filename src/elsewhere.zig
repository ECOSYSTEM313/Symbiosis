//! What only macOS has, for all other systems. The rack asks for these when a song has an
//! Audio Unit or a bundle of the Mac, and hears that there is none, as it does on a Mac
//! that lacks the plug-in. Nothing else belongs here: what a system can do has a file of
//! its own.
const std = @import("std");
const os = @import("builtin").os.tag;
const no: i32 = -1;
const Ref = ?*anyopaque;

comptime {
    if (os == .macos) @compileError("macOS has all of this");
}
export fn AUParameterListenerNotify(_: Ref, _: Ref, _: Ref) i32 {
    return no;
}
export fn AudioComponentCopyName(_: Ref, _: Ref) i32 {
    return no;
}
export fn AudioComponentFindNext(_: Ref, _: Ref) Ref {
    return null;
}
export fn AudioComponentInstanceDispose(_: Ref) i32 {
    return no;
}
export fn AudioComponentInstanceNew(_: Ref, _: Ref) i32 {
    return no;
}
export fn AudioUnitGetParameter(_: Ref, _: u32, _: u32, _: u32, _: Ref) i32 {
    return no;
}
export fn AudioUnitGetProperty(_: Ref, _: u32, _: u32, _: u32, _: Ref, _: Ref) i32 {
    return no;
}
export fn AudioUnitGetPropertyInfo(_: Ref, _: u32, _: u32, _: u32, _: Ref, _: Ref) i32 {
    return no;
}
export fn AudioUnitInitialize(_: Ref) i32 {
    return no;
}
export fn AudioUnitRender(_: Ref, _: Ref, _: Ref, _: u32, _: u32, _: Ref) i32 {
    return no;
}
export fn AudioUnitSetParameter(_: Ref, _: u32, _: u32, _: u32, _: f32, _: u32) i32 {
    return no;
}
export fn AudioUnitSetProperty(_: Ref, _: u32, _: u32, _: u32, _: Ref, _: u32) i32 {
    return no;
}
export fn AudioUnitUninitialize(_: Ref) i32 {
    return no;
}
export fn MusicDeviceMIDIEvent(_: Ref, _: u32, _: u32, _: u32, _: u32) i32 {
    return no;
}
export fn CFBundleCreate(_: Ref, _: Ref) Ref {
    return null;
}
export fn CFBundleGetDataPointerForName(_: Ref, _: Ref) Ref {
    return null;
}
export fn CFBundleGetFunctionPointerForName(_: Ref, _: Ref) Ref {
    return null;
}
export fn CFBundleLoadExecutable(_: Ref) u8 {
    return 0;
}
export fn CFDataCreate(_: Ref, _: Ref, _: isize) Ref {
    return null;
}
export fn CFDataGetBytePtr(_: Ref) [*]const u8 {
    return "";
}
export fn CFDataGetLength(_: Ref) isize {
    return 0;
}
export fn CFPropertyListCreateData(_: Ref, _: Ref, _: isize, _: usize, _: Ref) Ref {
    return null;
}
export fn CFDictionaryGetTypeID() usize {
    return 1;
}
export fn CFGetTypeID(_: Ref) usize {
    return 0;
}
export fn CFPropertyListCreateWithData(_: Ref, _: Ref, _: usize, _: Ref, _: Ref) Ref {
    return null;
}
export fn CFRelease(_: Ref) void {}
export fn CFStringCreateWithCString(_: Ref, _: Ref, _: u32) Ref {
    return null;
}
export fn CFStringGetCString(_: Ref, _: Ref, _: isize, _: u32) u8 {
    return 0;
}
export fn CFURLCreateFromFileSystemRepresentation(_: Ref, _: Ref, _: isize, _: u8) Ref {
    return null;
}
/// Nanoseconds on a clock that never goes back.
export fn clock_gettime_nsec_np(_: c_int) u64 {
    return @intCast(@max(0, std.Io.Clock.awake.now(std.Io.Threaded.global_single_threaded.io()).nanoseconds));
}
/// Only for names of memory that plug-ins of their own process share, which Windows does
/// not have yet.
fn random() callconv(.c) u32 {
    var x: u32 = 0;
    if (os == .linux) _ = std.os.linux.getrandom(std.mem.asBytes(&x), 4, 0);
    return x;
}
comptime {
    @export(&random, .{ .name = "arc4random" });
}
