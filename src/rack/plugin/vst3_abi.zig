//! VST 3.8.1 interface IDs and layouts, from Steinberg's pluginterfaces, as in
//! the Chrono plug-in. See VST3-LICENSE.txt. No SDK or C++ runtime is linked.
const std = @import("std");
const windows = @import("builtin").os.tag == .windows;
pub const Result = i32;
pub const ok = 0;
pub const no = 1;
pub const invalid: Result = if (windows) @bitCast(@as(u32, 0x80070057)) else 2;
pub const missing: Result = if (windows) @bitCast(@as(u32, 0x80004001)) else 3;
pub const unsupported: Result = if (windows) @bitCast(@as(u32, 0x80004002)) else -1;
pub const Id = [16]u8;
pub const Wide = [128]u16;
pub const String = [*:0]const u8;
pub const Ptr = *const anyopaque;

pub fn id(comptime hex: *const [32:0]u8) Id {
    var bytes: Id = undefined;
    _ = std.fmt.hexToBytes(&bytes, hex) catch unreachable;
    return native(bytes);
}
/// The order of the bytes that this system has for such numbers.
pub fn native(from: Id) Id {
    var bytes = from;
    if (windows) {
        std.mem.reverse(u8, bytes[0..4]);
        std.mem.reverse(u8, bytes[4..6]);
        std.mem.reverse(u8, bytes[6..8]);
    }
    return bytes;
}
pub fn matches(a: *const Id, comptime hex: *const [32:0]u8) bool {
    return std.mem.eql(u8, a, &comptime id(hex));
}
pub const unknown = "0000000000000000C000000000000046";
pub const factory = "7A4D811C52114A1FAED9D2EE0B43BF9F";
pub const base = "22888DDB156E45AE8358B34808190625";
pub const requirements = "2A654303EF764E3D95B5FE83730EF6D0";
pub const view = "5BC32507D06049EAA6151B522B755B29";
pub const factory2 = "0007B650F24B4C0BA464EDB9F00B2ABB";
pub const factory3 = "4555A2ABC1234E579B12291036878931";
pub const component = "E831FF31F2D54301928EBBEE25697802";
pub const processor = "42043F99B7DA453CA569E79D9AAEC33D";
pub const controller = "DCD7BBE37742448DA874AACC979C759E";
pub const mapping = "DF0FF9F749B74669B63AB7327ADBF5E5";
pub const connection = "70A4156F6E6E4026989148BFAA60D8D1";
pub const handler = "93A0BEA30BD045DB8E890B0CC1E46AC6";
pub const handler2 = "F040B4B3A36045ECABCDC045B4D5A2CC";
pub const application = "58E595CCDB2D49698B6AAF8C36A664E5";
pub const message = "936F033BC6C047DBBB0882F813C1E613";
pub const attributes = "1E5F0AEBCC7F4533A254401138AD5EE4";
pub const stream = "C3BF6EA2309947529B6BF9901EE33E9B";
pub const changes = "A47796630BB64A56B44384A8466FEB9D";
pub const queue = "01263A18ED074F6F98C9D3564686F9BA";
pub const events = "3A2C4214346349FEB2C4F397B9695A44";
pub const frame = "367FAF01AFA946938D4DA2A0ED0882A3";

/// Anything with a table of functions. Only the pointer to the table is public.
pub const Object = extern struct {
    vt: [*]const Ptr,
    pub fn call(o: *Object, comptime slot: usize, comptime F: type) *const F {
        return @ptrCast(@alignCast(o.vt[slot]));
    }
    pub fn retain(o: *Object) void {
        _ = o.call(1, fn (*Object) callconv(.c) u32)(o);
    }
    pub fn release(o: *Object) void {
        _ = o.call(2, fn (*Object) callconv(.c) u32)(o);
    }
    pub fn query(o: *Object, comptime iid: *const [32:0]u8) ?*Object {
        var out: ?*Object = null;
        if (o.call(0, fn (*Object, *const Id, *?*Object) callconv(.c) Result)(o, &comptime id(iid), &out) != ok) return null;
        return out;
    }
};
pub fn table(comptime entries: anytype) [entries.len]Ptr {
    var vt: [entries.len]Ptr = undefined;
    inline for (entries, 0..) |f, i| vt[i] = @ptrCast(&f);
    return vt;
}
pub const FactoryInfo = extern struct { vendor: [64]u8, url: [256]u8, email: [128]u8, flags: i32 };
pub const ClassInfo = extern struct { cid: Id, cardinality: i32 = 0x7fffffff, category: [32]u8 = @splat(0), name: [64]u8 = @splat(0) };
pub const ClassInfo2 = extern struct { basic: ClassInfo, flags: u32, categories: [128]u8, vendor: [64]u8, version: [64]u8, sdk: [64]u8 };
pub const ClassInfoW = extern struct { cid: Id, cardinality: i32 = 0x7fffffff, category: [32]u8 = @splat(0), name: [64]u16 = @splat(0), flags: u32 = 0, categories: [128]u8 = @splat(0), vendor: [64]u16 = @splat(0), version: [64]u16 = @splat(0), sdk: [64]u16 = @splat(0) };
pub const BusInfo = extern struct { media: i32, direction: i32, channels: i32, name: Wide = @splat(0), kind: i32 = 0, flags: u32 = 1 };
pub const Parameter = extern struct { id: u32, title: Wide = @splat(0), short: Wide = @splat(0), units: Wide = @splat(0), steps: i32, initial: f64, unit: i32 = 0, flags: i32 = 1 };
pub const Rect = extern struct { left: i32 = 0, top: i32 = 0, right: i32, bottom: i32 };
/// How a plug-in is used: 0 while somebody listens, and this for a file.
pub const offline = 2;
pub const Setup = extern struct { mode: i32 = 0, precision: i32 = 0, max_frames: i32, rate: f64 };
pub const Audio = extern struct { channels: i32, silence: u64 = 0, buffers: [*]?[*]f32 };
pub const Process = extern struct {
    mode: i32 = 0,
    precision: i32 = 0,
    frames: i32,
    input_count: i32 = 0,
    output_count: i32 = 0,
    inputs: ?[*]Audio = null,
    outputs: ?[*]Audio = null,
    changes: ?*Object = null,
    output_changes: ?*Object = null,
    input_events: ?*Object = null,
    events: ?*Object = null,
    context: ?*const Context = null,
};
pub const Context = extern struct {
    pub const playing = 1 << 1;
    pub const cycle_active = 1 << 2;
    pub const recording = 1 << 3;
    pub const has_cycle = 1 << 12;
    pub const has_beats = 1 << 9;
    pub const has_tempo = 1 << 10;
    pub const has_bar = 1 << 11;
    pub const has_signature = 1 << 13;
    pub const has_continuous = 1 << 17;
    state: u32,
    rate: f64,
    samples: i64 = 0,
    system: i64 = 0,
    continuous: i64 = 0,
    beats: f64 = 0,
    bar: f64 = 0,
    start: f64 = 0,
    end: f64 = 0,
    tempo: f64 = 120,
    signature_n: i32 = 4,
    signature_d: i32 = 4,
    chord: u32 = 0,
    smpte: i32 = 0,
    frame_rate: u64 = 0,
    clock: i32 = 0,
};
pub const NoteOn = extern struct { channel: i16 = 0, pitch: i16, tuning: f32 = 0, velocity: f32, length: i32 = 0, id: i32 = -1 };
pub const NoteOff = extern struct { channel: i16 = 0, pitch: i16, velocity: f32 = 0, id: i32 = -1, tuning: f32 = 0 };
pub const Pressure = extern struct { channel: i16 = 0, pitch: i16, value: f32, id: i32 = -1 };
/// A wheel or a pedal that the plug-in moves. The numbers are those of `Turn`, and the bend
/// has its upper half in the second value.
pub const Control = extern struct { number: u8, channel: i8 = 0, value: i8, value2: i8 = 0 };
pub const Event = extern struct {
    pub const control = 65535;
    bus: i32 = 0,
    offset: i32,
    beat: f64 = 0,
    flags: u16 = 0,
    kind: u16,
    data: extern union { on: NoteOn, off: NoteOff, pressure: Pressure, expression: extern struct { what: u32, id: i32, value: f64 }, control: Control, storage: [3]u64 },
};
comptime {
    std.debug.assert(@sizeOf(Event) == 48 and @sizeOf(Parameter) == 792 and @sizeOf(Context) == 112);
}
