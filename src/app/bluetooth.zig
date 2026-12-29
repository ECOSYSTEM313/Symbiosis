//! Bluetooth LE on the Mac, through CoreBluetooth. It finds instruments and controllers
//! and connects those that somebody chooses. MIDI goes over to CoreMIDI at once, so a
//! wireless keyboard is a port like one with a cable. Controllers that speak our own
//! language exchange frames here. Everything runs on the main thread.
//!
//! Nothing is asked of the system before somebody looks for devices, because that is
//! when macOS asks for permission.
const std = @import("std");
const builtin = @import("builtin");
const control = @import("control");
const wire = control.wire;
const Label = @import("../rack/label.zig");
const cocoa = @import("cocoa.zig");
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const call = cocoa.call;
const string = cocoa.string;
const class = cocoa.objc_getClass;
const Bluetooth = @This();

extern fn objc_allocateClassPair(base: Obj, name: Text, extra: usize) ?Obj;
extern fn objc_registerClassPair(cls: Obj) void;
extern fn objc_lookUpClass(name: Text) ?Obj;
extern fn class_addMethod(cls: Obj, sel: Obj, imp: *const anyopaque, encoding: Text) bool;
extern "c" fn dlsym(?*anyopaque, Text) ?*anyopaque;
const retain = "retain";
const drop = "release";

pub const most = 32;
pub const Id = [36]u8;
pub const Peer = struct {
    /// CBPeripheral, which we keep.
    object: Obj,
    id: Id,
    name: Label = .{},
    /// What it offers, as far as that is known.
    midi: bool = false,
    control: bool = false,
    state: enum { found, connecting, connected } = .found,
    /// Somebody wants it, so it is connected again whenever it comes near.
    wanted: bool = false,
    /// In dBm. 0 is unknown.
    strength: i32 = 0,
    /// The characteristic for our frames, once it listens.
    mirror: ?Obj = null,
    listens: bool = false,
    /// macOS did not take over its MIDI.
    apart: bool = false,
};
pub const Incoming = struct {
    id: Id,
    what: enum { opened, closed, frame } = .frame,
    len: u8 = 0,
    bytes: [wire.most_frame]u8 = undefined,
    pub fn frame(x: *const Incoming) []const u8 {
        return x.bytes[0..x.len];
    }
};
pub const Power = enum {
    /// Nobody has asked yet.
    unused,
    waiting,
    on,
    off,
    forbidden,
    missing,
    /// It runs without its bundle, and then macOS would end the program.
    bare,
};

/// The delegate has no place for a pointer, and there is only one radio.
var active: ?*Bluetooth = null;

power: Power = .unused,
manager: ?Obj = null,
delegate: ?Obj = null,
peers: [most]Peer = undefined,
count: usize = 0,
scanning: bool = false,
/// Counts what a list on the screen has to show.
turns: u32 = 0,
arrived: [64]Incoming = undefined,
arrived_from: usize = 0,
arrived_count: usize = 0,
/// Says that something waits in `take`.
ring: ?*const fn () void = null,

pub fn close(b: *Bluetooth) void {
    if (b.manager) |m| {
        b.scan(false);
        // CoreMIDI holds on to its own instruments by itself.
        for (b.peers[0..b.count]) |*p| {
            call(void, p.object, "setDelegate:", .{@as(?Obj, null)});
            if (p.state != .found) call(void, m, "cancelPeripheralConnection:", .{p.object});
        }
        call(void, m, "setDelegate:", .{@as(?Obj, null)});
        call(void, m, drop, .{});
    }
    for (b.peers[0..b.count]) |*p| forget(p);
    b.count = 0;
    if (b.delegate) |d| call(void, d, drop, .{});
    b.manager = null;
    b.delegate = null;
    if (active == b) active = null;
}
fn forget(p: *Peer) void {
    if (p.mirror) |x| call(void, x, drop, .{});
    p.mirror = null;
    p.listens = false;
    call(void, p.object, drop, .{});
}

/// Wakes the radio. macOS asks for permission here, once.
pub fn start(b: *Bluetooth) void {
    if (b.manager != null) return;
    b.turns +%= 1;
    // Without this line in Info.plist, macOS ends whoever touches Bluetooth.
    const bundle = call(?Obj, class("NSBundle"), "mainBundle", .{});
    if (bundle == null or call(?Obj, bundle.?, "objectForInfoDictionaryKey:", .{string("NSBluetoothAlwaysUsageDescription")}) == null) {
        b.power = .bare;
        return;
    }
    const c = objc_lookUpClass("CBCentralManager") orelse {
        b.power = .missing;
        return;
    };
    active = b;
    b.delegate = call(Obj, delegateClass() orelse return, "new", .{});
    b.power = .waiting;
    // Without a queue it calls on the main thread.
    b.manager = call(?Obj, call(Obj, c, "alloc", .{}), "initWithDelegate:queue:", .{ b.delegate.?, @as(?Obj, null) });
}
pub fn scan(b: *Bluetooth, on: bool) void {
    if (on) b.start();
    b.scanning = on;
    b.turns +%= 1;
    const m = b.manager orelse {
        b.scanning = false;
        return;
    };
    if (b.power != .on) return;
    if (!on) return call(void, m, "stopScan", .{});
    call(void, m, "scanForPeripheralsWithServices:options:", .{ services(), @as(?Obj, null) });
    // Those that other programs use already do not announce themselves.
    const all = call(?Obj, m, "retrieveConnectedPeripheralsWithServices:", .{services()}) orelse return;
    for (0..call(usize, all, "count", .{})) |i| _ = b.met(call(Obj, all, "objectAtIndex:", .{i}));
}
/// One that was used before. It connects as soon as it is there.
pub fn remember(b: *Bluetooth, id: *const Id, name: []const u8) void {
    b.start();
    if (b.power != .on) return;
    const p = b.find(id) orelse blk: {
        var z: [37]u8 = @splat(0);
        z[0..36].* = id.*;
        const uuid = call(?Obj, call(Obj, class("NSUUID"), "alloc", .{}), "initWithUUIDString:", .{string(z[0..36 :0])}) orelse return;
        defer call(void, uuid, drop, .{});
        const all = call(?Obj, b.manager.?, "retrievePeripheralsWithIdentifiers:", .{array(&.{uuid})}) orelse return;
        if (call(usize, all, "count", .{}) == 0) return;
        const p = b.met(call(Obj, all, "objectAtIndex:", .{@as(usize, 0)})) orelse return;
        if (p.name.len == 0) p.name = .from(name);
        break :blk p;
    };
    if (p.state == .found) b.connect(id);
}
pub fn find(b: *Bluetooth, id: *const Id) ?*Peer {
    for (b.peers[0..b.count]) |*p| if (std.mem.eql(u8, &p.id, id)) return p;
    return null;
}
/// This goes on without an end until the device is there.
pub fn connect(b: *Bluetooth, id: *const Id) void {
    const p = b.find(id) orelse return;
    p.wanted = true;
    b.turns +%= 1;
    if (p.state != .found or b.power != .on) return;
    p.state = .connecting;
    call(void, b.manager.?, "connectPeripheral:options:", .{ p.object, @as(?Obj, null) });
}
pub fn disconnect(b: *Bluetooth, id: *const Id) void {
    const p = b.find(id) orelse return;
    p.wanted = false;
    b.turns +%= 1;
    if (p.midi) release(id);
    if (p.state == .found) return;
    call(void, b.manager.?, "cancelPeripheralConnection:", .{p.object});
    // One that never came says nothing any more.
    if (p.state == .connecting) p.state = .found;
}

/// Since macOS 13, CoreMIDI takes over every instrument that is connected.
fn adopt() bool {
    // Tests leave the instruments of this Mac alone.
    if (builtin.is_test) return true;
    const f = dlsym(everywhere, "MIDIBluetoothDriverActivateAllConnections") orelse return false;
    return @as(*const fn () callconv(.c) i32, @ptrCast(@alignCast(f)))() == 0;
}
fn release(id: *const Id) void {
    if (builtin.is_test) return;
    const f = dlsym(everywhere, "MIDIBluetoothDriverDisconnect") orelse return;
    var z: [37]u8 = @splat(0);
    z[0..36].* = id.*;
    _ = @as(*const fn (Obj) callconv(.c) i32, @ptrCast(@alignCast(f)))(string(z[0..36 :0]));
}
/// RTLD_DEFAULT
const everywhere: ?*anyopaque = @ptrFromInt(@as(usize, @bitCast(@as(isize, -2))));

/// How many bytes a frame to this controller can have now. 0 while it is busy.
pub fn room(b: *Bluetooth, id: *const Id) usize {
    const p = b.find(id) orelse return 0;
    if (!p.listens or p.mirror == null or !call(bool, p.object, "canSendWriteWithoutResponse", .{})) return 0;
    return @min(wire.most_frame, call(usize, p.object, "maximumWriteValueLengthForType:", .{@as(isize, 1)}));
}
pub fn send(b: *Bluetooth, id: *const Id, frame: []const u8) void {
    const p = b.find(id) orelse return;
    const data = call(Obj, class("NSData"), "dataWithBytes:length:", .{ frame.ptr, frame.len });
    call(void, p.object, "writeValue:forCharacteristic:type:", .{ data, p.mirror orelse return, @as(isize, 1) });
}
pub fn take(b: *Bluetooth) ?Incoming {
    if (b.arrived_count == 0) return null;
    const x = b.arrived[b.arrived_from];
    b.arrived_from = (b.arrived_from + 1) % b.arrived.len;
    b.arrived_count -= 1;
    return x;
}
fn arrive(b: *Bluetooth, x: Incoming) void {
    if (b.arrived_count == b.arrived.len) {
        // The frames count themselves, so the host notices. An end must not be lost.
        if (x.what == .frame) return;
        _ = b.take();
    }
    b.arrived[(b.arrived_from + b.arrived_count) % b.arrived.len] = x;
    b.arrived_count += 1;
    if (b.ring) |f| f();
}

fn uuidOf(s: Text) Obj {
    return call(Obj, class("CBUUID"), "UUIDWithString:", .{string(s)});
}
fn array(items: []const Obj) Obj {
    return call(Obj, class("NSArray"), "arrayWithObjects:count:", .{ items.ptr, items.len });
}
fn services() Obj {
    return array(&.{ uuidOf(control.midi.service), uuidOf(wire.service) });
}
fn is(x: Obj, uuid: Text) bool {
    return call(bool, call(Obj, x, "UUID", .{}), "isEqual:", .{uuidOf(uuid)});
}
fn textOf(x: ?Obj) Label {
    return .from(std.mem.span(call(?Text, x orelse return .{}, "UTF8String", .{}) orelse return .{}));
}

/// The place of a device in the list, a new one if need be.
fn met(b: *Bluetooth, object: Obj) ?*Peer {
    const uuid = std.mem.span(call(Text, call(Obj, call(Obj, object, "identifier", .{}), "UUIDString", .{}), "UTF8String", .{}));
    if (uuid.len != 36) return null;
    const p = b.find(uuid[0..36]) orelse blk: {
        const i = if (b.count < most) b.count else for (b.peers[0..b.count], 0..) |*p, i| {
            if (p.state == .found and !p.wanted) {
                forget(p);
                break i;
            }
        } else return null;
        b.count = @max(b.count, i + 1);
        b.peers[i] = .{ .object = call(Obj, object, retain, .{}), .id = uuid[0..36].* };
        call(void, object, "setDelegate:", .{b.delegate});
        break :blk &b.peers[i];
    };
    const name = textOf(call(?Obj, object, "name", .{}));
    if (name.len > 0) p.name = name;
    b.turns +%= 1;
    return p;
}
fn of(b: *Bluetooth, object: Obj) ?*Peer {
    for (b.peers[0..b.count]) |*p| if (p.object == object or call(bool, p.object, "isEqual:", .{object})) return p;
    return null;
}
fn lose(b: *Bluetooth, p: *Peer) void {
    const spoke = p.listens;
    if (p.mirror) |x| call(void, x, drop, .{});
    p.mirror = null;
    p.listens = false;
    p.state = .found;
    b.turns +%= 1;
    if (spoke) b.arrive(.{ .id = p.id, .what = .closed });
}

// ---- What CoreBluetooth says. The names are in the table below.

fn updated(_: Obj, _: Obj, manager: Obj) callconv(.c) void {
    const b = active orelse return;
    const was = b.power;
    b.power = switch (call(isize, manager, "state", .{})) {
        2 => .missing,
        3 => .forbidden,
        4 => .off,
        5 => .on,
        else => .waiting,
    };
    b.turns +%= 1;
    if (b.power == .on) {
        if (b.scanning) b.scan(true);
        for (b.peers[0..b.count]) |*p| if (p.wanted and p.state == .found) b.connect(&p.id);
    } else if (was == .on) {
        // All connections end with the radio, and nobody says so one by one.
        for (b.peers[0..b.count]) |*p| if (p.state != .found) b.lose(p);
    }
}
fn discovered(_: Obj, _: Obj, _: Obj, object: Obj, said: Obj, strength: Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.met(object) orelse return;
    p.strength = call(i32, strength, "intValue", .{});
    // 127 says that nobody knows.
    if (p.strength == 127) p.strength = 0;
    if (p.name.len == 0) p.name = textOf(call(?Obj, said, "objectForKey:", .{string("kCBAdvDataLocalName")}));
    const all = call(?Obj, said, "objectForKey:", .{string("kCBAdvDataServiceUUIDs")}) orelse return;
    p.midi = p.midi or call(bool, all, "containsObject:", .{uuidOf(control.midi.service)});
    p.control = p.control or call(bool, all, "containsObject:", .{uuidOf(wire.service)});
}
fn connected(_: Obj, _: Obj, _: Obj, object: Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.of(object) orelse return;
    p.state = .connected;
    b.turns +%= 1;
    call(void, object, "discoverServices:", .{services()});
}
fn failed(_: Obj, _: Obj, _: Obj, object: Obj, _: ?Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.of(object) orelse return;
    b.lose(p);
}
fn disconnected(_: Obj, _: Obj, _: Obj, object: Obj, _: ?Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.of(object) orelse return;
    b.lose(p);
    if (p.wanted) b.connect(&p.id);
}
fn offers(_: Obj, _: Obj, object: Obj, problem: ?Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.of(object) orelse return;
    const all = call(?Obj, object, "services", .{});
    if (problem != null or all == null) return;
    b.turns +%= 1;
    p.midi = false;
    p.control = false;
    for (0..call(usize, all.?, "count", .{})) |i| {
        const x = call(Obj, all.?, "objectAtIndex:", .{i});
        if (is(x, control.midi.service)) {
            p.midi = true;
            p.apart = !adopt();
        }
        if (is(x, wire.service)) {
            p.control = true;
            call(void, object, "discoverCharacteristics:forService:", .{ array(&.{ uuidOf(wire.events), uuidOf(wire.mirror) }), x });
        }
    }
}
/// Its firmware has changed what it offers.
fn modified(self: Obj, sel: Obj, object: Obj, _: ?Obj) callconv(.c) void {
    _ = self;
    _ = sel;
    const b = active orelse return;
    const p = b.of(object) orelse return;
    b.lose(p);
    p.state = .connected;
    call(void, object, "discoverServices:", .{services()});
}
fn details(_: Obj, _: Obj, object: Obj, service: Obj, problem: ?Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.of(object) orelse return;
    if (problem != null or !is(service, wire.service)) return;
    const all = call(?Obj, service, "characteristics", .{}) orelse return;
    var events: ?Obj = null;
    var mirror: ?Obj = null;
    for (0..call(usize, all, "count", .{})) |i| {
        const x = call(Obj, all, "objectAtIndex:", .{i});
        const can = call(usize, x, "properties", .{});
        // Notify or indicate, and write without a response.
        if (is(x, wire.events) and can & 0x30 != 0) events = x;
        if (is(x, wire.mirror) and can & 0x04 != 0) mirror = x;
    }
    if (events == null or mirror == null) return;
    if (p.mirror) |x| call(void, x, drop, .{});
    p.mirror = call(Obj, mirror.?, retain, .{});
    call(void, object, "setNotifyValue:forCharacteristic:", .{ true, events.? });
}
fn subscribed(_: Obj, _: Obj, object: Obj, x: Obj, problem: ?Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.of(object) orelse return;
    if (!is(x, wire.events)) return;
    const on = problem == null and p.mirror != null and call(bool, x, "isNotifying", .{});
    if (on == p.listens) return;
    p.listens = on;
    b.turns +%= 1;
    b.arrive(.{ .id = p.id, .what = if (on) .opened else .closed });
}
fn valued(_: Obj, _: Obj, object: Obj, x: Obj, problem: ?Obj) callconv(.c) void {
    const b = active orelse return;
    const p = b.of(object) orelse return;
    if (problem != null or !p.listens or !is(x, wire.events)) return;
    const data = call(?Obj, x, "value", .{}) orelse return;
    const n = call(usize, data, "length", .{});
    if (n == 0 or n > wire.most_frame) return;
    var got = Incoming{ .id = p.id, .len = @intCast(n) };
    @memcpy(got.bytes[0..n], (call(?[*]const u8, data, "bytes", .{}) orelse return)[0..n]);
    b.arrive(got);
}
fn roomy(_: Obj, _: Obj, _: Obj) callconv(.c) void {
    const b = active orelse return;
    if (b.ring) |f| f();
}
fn renamed(_: Obj, _: Obj, object: Obj) callconv(.c) void {
    _ = (active orelse return).met(object);
}
const methods = .{
    .{ "centralManagerDidUpdateState:", &updated, "v@:@" },
    .{ "centralManager:didDiscoverPeripheral:advertisementData:RSSI:", &discovered, "v@:@@@@" },
    .{ "centralManager:didConnectPeripheral:", &connected, "v@:@@" },
    .{ "centralManager:didFailToConnectPeripheral:error:", &failed, "v@:@@@" },
    .{ "centralManager:didDisconnectPeripheral:error:", &disconnected, "v@:@@@" },
    .{ "peripheral:didDiscoverServices:", &offers, "v@:@@" },
    .{ "peripheral:didModifyServices:", &modified, "v@:@@" },
    .{ "peripheral:didDiscoverCharacteristicsForService:error:", &details, "v@:@@@" },
    .{ "peripheral:didUpdateNotificationStateForCharacteristic:error:", &subscribed, "v@:@@@" },
    .{ "peripheral:didUpdateValueForCharacteristic:error:", &valued, "v@:@@@" },
    .{ "peripheralIsReadyToSendWriteWithoutResponse:", &roomy, "v@:@" },
    .{ "peripheralDidUpdateName:", &renamed, "v@:@" },
};
fn delegateClass() ?Obj {
    const name = "SymbiosisBluetooth";
    if (objc_lookUpClass(name)) |c| return c;
    const c = objc_allocateClassPair(class("NSObject"), name, 0) orelse return null;
    inline for (methods) |m| _ = class_addMethod(c, cocoa.sel_registerName(m[0]), @ptrCast(m[1]), m[2]);
    objc_registerClassPair(c);
    return c;
}

test {
    _ = @import("bluetooth_tests.zig");
}
pub const testing = struct {
    /// The delegate, as if the radio had called for it, without touching the radio.
    pub fn attach(b: *Bluetooth, manager: Obj) !Obj {
        active = b;
        b.manager = call(Obj, manager, retain, .{});
        b.delegate = call(Obj, delegateClass() orelse return error.NoClass, "new", .{});
        return b.delegate.?;
    }
    pub const said = methods;
};
