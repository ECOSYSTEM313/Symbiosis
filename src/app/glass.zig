//! Lets the graphics processor paint the window. `Shapes` say what there is to paint, and
//! the shader in assets/glass.metal does it as `Screen` would. It needs a processor that
//! can read the pixel it paints over, as those of Apple can. Main thread only.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const Shapes = @import("shapes.zig");
const call = cocoa.call;
const Obj = cocoa.Obj;
const Glass = @This();
extern fn MTLCreateSystemDefaultDevice() ?Obj;

/// Names of Metal's own.
const apple4 = 1004;
const bgra8 = 80;
const render_target = 4;
const strip = 4;
const failed = 5;
const Color = extern struct { r: f64, g: f64, b: f64, a: f64 };

device: Obj,
queue: Obj,
pipeline: Obj,
/// Seconds that the last picture took there.
took: f64 = 0,
/// Sum for every window sharing the queue, measured by Metal.
gpu_seconds: f64 = 0,

/// Null if this computer has no such processor. An error if it does not take the shader.
pub fn init() !?Glass {
    const device = MTLCreateSystemDefaultDevice() orelse return null;
    errdefer call(void, device, "release", .{});
    if (call(bool, device, "supportsFamily:", .{@as(isize, apple4)})) return try start(device);
    call(void, device, "release", .{});
    return null;
}
fn start(device: Obj) !Glass {
    const none: ?*?Obj = null;
    const library = call(?Obj, device, "newLibraryWithSource:options:error:", .{ cocoa.string(@embedFile("assets/glass.metal")), @as(?Obj, null), none }) orelse return error.Shader;
    defer call(void, library, "release", .{});
    const about = call(Obj, call(Obj, cocoa.objc_getClass("MTLRenderPipelineDescriptor"), "alloc", .{}), "init", .{});
    defer call(void, about, "release", .{});
    for ([_]cocoa.Text{ "corner", "paint" }, [_]cocoa.Text{ "setVertexFunction:", "setFragmentFunction:" }) |name, to| {
        const f = call(?Obj, library, "newFunctionWithName:", .{cocoa.string(name)}) orelse return error.Shader;
        defer call(void, f, "release", .{});
        call(void, about, to, .{f});
    }
    call(void, call(Obj, call(Obj, about, "colorAttachments", .{}), "objectAtIndexedSubscript:", .{@as(usize, 0)}), "setPixelFormat:", .{@as(usize, bgra8)});
    const pipeline = call(?Obj, device, "newRenderPipelineStateWithDescriptor:error:", .{ about, none }) orelse return error.Shader;
    errdefer call(void, pipeline, "release", .{});
    const queue = call(?Obj, device, "newCommandQueue", .{}) orelse return error.OutOfMemory;
    return .{ .device = device, .queue = queue, .pipeline = pipeline };
}
pub fn deinit(g: *Glass) void {
    for ([_]Obj{ g.queue, g.pipeline, g.device }) |x| call(void, x, "release", .{});
}
/// A texture that paints into a surface. The caller releases it.
pub fn onto(g: *const Glass, surface: Obj, w: usize, h: usize) ?Obj {
    const about = call(Obj, cocoa.objc_getClass("MTLTextureDescriptor"), "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", .{ @as(usize, bgra8), w, h, false });
    call(void, about, "setUsage:", .{@as(usize, render_target)});
    return call(?Obj, g.device, "newTextureWithDescriptor:iosurface:plane:", .{ about, surface, @as(usize, 0) });
}
/// What the shader reads of one window. It grows with what is in there.
pub const Store = struct {
    shapes: ?Obj = null,
    masks: ?Obj = null,
    /// So many bytes of the masks are there, and of which edition.
    known: usize = 0,
    edition: u32 = 0,

    pub fn deinit(s: *Store) void {
        for ([_]?Obj{ s.shapes, s.masks }) |x| if (x) |b| call(void, b, "release", .{});
        s.* = .{};
    }
    fn room(g: *const Glass, to: *?Obj, bytes: usize) ?[*]u8 {
        if (to.*) |old| {
            if (call(usize, old, "length", .{}) >= bytes) return call([*]u8, old, "contents", .{});
            call(void, old, "release", .{});
            to.* = null;
        }
        // Shared by both processors, which have the same memory.
        to.* = call(?Obj, g.device, "newBufferWithLength:options:", .{ bytes * 2, @as(usize, 0) });
        return call([*]u8, to.* orelse return null, "contents", .{});
    }
};
/// Paints all of it and waits until it is there. False if nothing has come of it.
pub fn paint(g: *Glass, store: *Store, list: *const Shapes, texture: Obj, w: usize, h: usize) bool {
    if (list.torn or list.list.items.len == 0) return false;
    const bytes = std.mem.sliceAsBytes(list.list.items);
    @memcpy((Store.room(g, &store.shapes, bytes.len) orelse return false)[0..bytes.len], bytes);
    const masks = list.masks.items;
    const before = store.masks;
    const to = Store.room(g, &store.masks, @max(1, masks.len)) orelse return false;
    if (store.masks != before or store.edition != list.edition or store.known > masks.len) store.known = 0;
    @memcpy(to[store.known..masks.len], masks[store.known..]);
    store.known = masks.len;
    store.edition = list.edition;

    const pass = call(Obj, cocoa.objc_getClass("MTLRenderPassDescriptor"), "renderPassDescriptor", .{});
    const target = call(Obj, call(Obj, pass, "colorAttachments", .{}), "objectAtIndexedSubscript:", .{@as(usize, 0)});
    call(void, target, "setTexture:", .{texture});
    call(void, target, "setLoadAction:", .{@as(usize, 2)});
    call(void, target, "setClearColor:", .{Color{ .r = 0, .g = 0, .b = 0, .a = 1 }});
    call(void, target, "setStoreAction:", .{@as(usize, 1)});
    const order = call(?Obj, g.queue, "commandBuffer", .{}) orelse return false;
    const e = call(?Obj, order, "renderCommandEncoderWithDescriptor:", .{pass}) orelse return false;
    const size = [2]f32{ @floatFromInt(w), @floatFromInt(h) };
    call(void, e, "setRenderPipelineState:", .{g.pipeline});
    call(void, e, "setVertexBuffer:offset:atIndex:", .{ store.shapes, @as(usize, 0), @as(usize, 0) });
    call(void, e, "setVertexBytes:length:atIndex:", .{ @as(*const anyopaque, &size), @as(usize, @sizeOf(@TypeOf(size))), @as(usize, 1) });
    call(void, e, "setFragmentBuffer:offset:atIndex:", .{ store.shapes, @as(usize, 0), @as(usize, 0) });
    call(void, e, "setFragmentBuffer:offset:atIndex:", .{ store.masks, @as(usize, 0), @as(usize, 1) });
    call(void, e, "drawPrimitives:vertexStart:vertexCount:instanceCount:", .{ @as(usize, strip), @as(usize, 0), @as(usize, 4), list.list.items.len });
    call(void, e, "endEncoding", .{});
    call(void, order, "commit", .{});
    call(void, order, "waitUntilCompleted", .{});
    g.took = call(f64, order, "GPUEndTime", .{}) - call(f64, order, "GPUStartTime", .{});
    if (std.math.isFinite(g.took) and g.took > 0) g.gpu_seconds += g.took;
    return call(usize, order, "status", .{}) != failed;
}
