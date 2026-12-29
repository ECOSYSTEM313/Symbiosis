//! Without the radio: what we call is compared with what the framework has, and what
//! the framework calls comes from objects that only look like its own.
const std = @import("std");
const cocoa = @import("cocoa.zig");
const control = @import("control");
const wire = control.wire;
const Bluetooth = @import("bluetooth.zig");
const Obj = cocoa.Obj;
const Text = cocoa.Text;
const call = cocoa.call;
const string = cocoa.string;
const class = cocoa.objc_getClass;
const sel = cocoa.sel_registerName;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

extern fn objc_allocateClassPair(base: Obj, name: Text, extra: usize) ?Obj;
extern fn objc_registerClassPair(cls: Obj) void;
extern fn objc_lookUpClass(name: Text) ?Obj;
extern fn class_addMethod(cls: Obj, s: Obj, imp: *const anyopaque, encoding: Text) bool;
extern fn class_getInstanceMethod(cls: Obj, s: Obj) ?Obj;
extern fn objc_getProtocol(name: Text) ?Obj;
const Description = extern struct { name: ?Obj, types: ?Text };
extern fn protocol_getMethodDescription(p: Obj, s: Obj, required: bool, instance: bool) Description;
extern "c" fn dlsym(?*anyopaque, Text) ?*anyopaque;

test "everything that Bluetooth asks of macOS exists there, with the arguments that we give" {
    for ([_][2]Text{
        .{ "CBCentralManager", "initWithDelegate:queue:" },
        .{ "CBCentralManager", "scanForPeripheralsWithServices:options:" },
        .{ "CBCentralManager", "stopScan" },
        .{ "CBCentralManager", "retrieveConnectedPeripheralsWithServices:" },
        .{ "CBCentralManager", "retrievePeripheralsWithIdentifiers:" },
        .{ "CBCentralManager", "connectPeripheral:options:" },
        .{ "CBCentralManager", "cancelPeripheralConnection:" },
        .{ "CBCentralManager", "state" },
        .{ "CBPeripheral", "identifier" },
        .{ "CBPeripheral", "name" },
        .{ "CBPeripheral", "setDelegate:" },
        .{ "CBPeripheral", "services" },
        .{ "CBPeripheral", "discoverServices:" },
        .{ "CBPeripheral", "discoverCharacteristics:forService:" },
        .{ "CBPeripheral", "setNotifyValue:forCharacteristic:" },
        .{ "CBPeripheral", "writeValue:forCharacteristic:type:" },
        .{ "CBPeripheral", "canSendWriteWithoutResponse" },
        .{ "CBPeripheral", "maximumWriteValueLengthForType:" },
        .{ "CBService", "characteristics" },
        .{ "CBCharacteristic", "properties" },
        .{ "CBCharacteristic", "isNotifying" },
        .{ "CBCharacteristic", "value" },
        .{ "CBCharacteristic", "UUID" },
    }) |x| if (class_getInstanceMethod(objc_lookUpClass(x[0]) orelse return error.NoClass, sel(x[1])) == null) {
        std.debug.print("{s} has no {s}\n", .{ x[0], x[1] });
        return error.NoMethod;
    };
    inline for (Bluetooth.testing.said) |m| {
        const d = for ([_]Text{ "CBCentralManagerDelegate", "CBPeripheralDelegate" }) |name| {
            const p = objc_getProtocol(name) orelse continue;
            const d = protocol_getMethodDescription(p, sel(m[0]), false, true);
            if (d.name != null) break d;
            const must = protocol_getMethodDescription(p, sel(m[0]), true, true);
            if (must.name != null) break must;
        } else {
            std.debug.print("nobody calls {s}\n", .{m[0]});
            return error.NoMethod;
        };
        // Theirs has places between the types: v24@0:8@16.
        var types: [32]u8 = undefined;
        var n: usize = 0;
        for (std.mem.span(d.types.?)) |c| if (!std.ascii.isDigit(c)) {
            types[n] = c;
            n += 1;
        };
        try std.testing.expectEqualStrings(std.mem.span(@as(Text, m[2])), types[0..n]);
    }
    for ([_]Text{ "MIDIBluetoothDriverActivateAllConnections", "MIDIBluetoothDriverDisconnect" }) |name| try expect(dlsym(@ptrFromInt(@as(usize, @bitCast(@as(isize, -2)))), name) != null);
    // The names in an advertisement are constants of the framework.
    for ([_][2]Text{ .{ "CBAdvertisementDataLocalNameKey", "kCBAdvDataLocalName" }, .{ "CBAdvertisementDataServiceUUIDsKey", "kCBAdvDataServiceUUIDs" } }) |x| {
        const key: *const Obj = @ptrCast(@alignCast(dlsym(@ptrFromInt(@as(usize, @bitCast(@as(isize, -2)))), x[0]) orelse return error.NoName));
        try expect(call(bool, key.*, "isEqualToString:", .{string(x[1])}));
    }
}

/// One controller and one manager that note what is asked of them.
const Fake = struct {
    var state: isize = 5;
    var scans: u32 = 0;
    var connects: u32 = 0;
    var cancels: u32 = 0;
    var notifies: bool = false;
    var free = true;
    var uuid: Obj = undefined;
    var services: ?Obj = null;
    var data: ?Obj = null;
    var written: [wire.most_frame]u8 = undefined;
    var len: usize = 0;

    fn getState(_: Obj, _: Obj) callconv(.c) isize {
        return state;
    }
    fn scan(_: Obj, _: Obj, _: ?Obj, _: ?Obj) callconv(.c) void {
        scans += 1;
    }
    fn nothing(_: Obj, _: Obj) callconv(.c) void {}
    fn nothingWith(_: Obj, _: Obj, _: ?Obj) callconv(.c) void {}
    fn nothingWithTwo(_: Obj, _: Obj, _: ?Obj, _: ?Obj) callconv(.c) void {}
    fn none(_: Obj, _: Obj, _: Obj) callconv(.c) Obj {
        return call(Obj, class("NSArray"), "array", .{});
    }
    fn connect(_: Obj, _: Obj, _: Obj, _: ?Obj) callconv(.c) void {
        connects += 1;
    }
    fn cancel(_: Obj, _: Obj, _: Obj) callconv(.c) void {
        cancels += 1;
    }
    fn identifier(_: Obj, _: Obj) callconv(.c) Obj {
        return uuid;
    }
    fn name(_: Obj, _: Obj) callconv(.c) ?Obj {
        return string("Pine Box");
    }
    fn getServices(_: Obj, _: Obj) callconv(.c) ?Obj {
        return services;
    }
    fn notify(_: Obj, _: Obj, on: bool, _: Obj) callconv(.c) void {
        notifies = on;
    }
    fn canSend(_: Obj, _: Obj) callconv(.c) bool {
        return free;
    }
    fn most(_: Obj, _: Obj, _: isize) callconv(.c) usize {
        return 100;
    }
    fn write(_: Obj, _: Obj, bytes: Obj, _: Obj, _: isize) callconv(.c) void {
        len = call(usize, bytes, "length", .{});
        @memcpy(written[0..len], call([*]const u8, bytes, "bytes", .{})[0..len]);
    }
    // A characteristic that says that it notifies. Its number is in its class.
    fn eventsId(_: Obj, _: Obj) callconv(.c) Obj {
        return call(Obj, class("CBUUID"), "UUIDWithString:", .{string(wire.events)});
    }
    fn mirrorId(_: Obj, _: Obj) callconv(.c) Obj {
        return call(Obj, class("CBUUID"), "UUIDWithString:", .{string(wire.mirror)});
    }
    fn serviceId(_: Obj, _: Obj) callconv(.c) Obj {
        return call(Obj, class("CBUUID"), "UUIDWithString:", .{string(wire.service)});
    }
    fn midiId(_: Obj, _: Obj) callconv(.c) Obj {
        return call(Obj, class("CBUUID"), "UUIDWithString:", .{string(control.midi.service)});
    }
    var parts: ?Obj = null;
    fn characteristics(_: Obj, _: Obj) callconv(.c) ?Obj {
        return parts;
    }
    fn eventsCan(_: Obj, _: Obj) callconv(.c) usize {
        return 0x10;
    }
    fn mirrorCan(_: Obj, _: Obj) callconv(.c) usize {
        return 0x04;
    }
    fn isNotifying(_: Obj, _: Obj) callconv(.c) bool {
        return notifies;
    }
    fn value(_: Obj, _: Obj) callconv(.c) ?Obj {
        return data;
    }
    fn make(comptime title: Text, comptime methods: anytype) Obj {
        const c = objc_lookUpClass(title) orelse blk: {
            const c = objc_allocateClassPair(class("NSObject"), title, 0).?;
            inline for (methods) |m| _ = class_addMethod(c, sel(m[0]), @ptrCast(m[1]), m[2]);
            objc_registerClassPair(c);
            break :blk c;
        };
        return call(Obj, c, "new", .{});
    }
};
fn list(items: []const Obj) Obj {
    return call(Obj, class("NSArray"), "arrayWithObjects:count:", .{ items.ptr, items.len });
}

test "a controller over Bluetooth is found, connected, heard, lost and connected again" {
    const pool = call(Obj, call(Obj, class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer call(void, pool, "drain", .{});
    const manager = Fake.make("SymbiosisFakeManager", .{
        .{ "state", &Fake.getState, "q@:" },                       .{ "scanForPeripheralsWithServices:options:", &Fake.scan, "v@:@@" },
        .{ "stopScan", &Fake.nothing, "v@:" },                     .{ "retrieveConnectedPeripheralsWithServices:", &Fake.none, "@@:@" },
        .{ "connectPeripheral:options:", &Fake.connect, "v@:@@" }, .{ "cancelPeripheralConnection:", &Fake.cancel, "v@:@" },
        .{ "setDelegate:", &Fake.nothingWith, "v@:@" },
    });
    const box = Fake.make("SymbiosisFakePeripheral", .{
        .{ "identifier", &Fake.identifier, "@@:" },                      .{ "name", &Fake.name, "@@:" },
        .{ "setDelegate:", &Fake.nothingWith, "v@:@" },                  .{ "services", &Fake.getServices, "@@:" },
        .{ "discoverServices:", &Fake.nothingWith, "v@:@" },             .{ "discoverCharacteristics:forService:", &Fake.nothingWithTwo, "v@:@@" },
        .{ "setNotifyValue:forCharacteristic:", &Fake.notify, "v@:B@" }, .{ "canSendWriteWithoutResponse", &Fake.canSend, "B@:" },
        .{ "maximumWriteValueLengthForType:", &Fake.most, "Q@:q" },      .{ "writeValue:forCharacteristic:type:", &Fake.write, "v@:@@q" },
    });
    const events = Fake.make("SymbiosisFakeEvents", .{ .{ "UUID", &Fake.eventsId, "@@:" }, .{ "properties", &Fake.eventsCan, "Q@:" }, .{ "isNotifying", &Fake.isNotifying, "B@:" }, .{ "value", &Fake.value, "@@:" } });
    const mirror = Fake.make("SymbiosisFakeMirror", .{ .{ "UUID", &Fake.mirrorId, "@@:" }, .{ "properties", &Fake.mirrorCan, "Q@:" } });
    const service = Fake.make("SymbiosisFakeService", .{ .{ "UUID", &Fake.serviceId, "@@:" }, .{ "characteristics", &Fake.characteristics, "@@:" } });
    const notes = Fake.make("SymbiosisFakeMidi", .{.{ "UUID", &Fake.midiId, "@@:" }});
    defer for ([_]Obj{ manager, box, events, mirror, service, notes }) |x| call(void, x, "release", .{});
    Fake.uuid = call(Obj, call(Obj, class("NSUUID"), "UUID", .{}), "self", .{});

    var b = Bluetooth{};
    defer b.close();
    const d = try Bluetooth.testing.attach(&b, manager);
    b.scan(true);
    try equal(0, Fake.scans);
    call(void, d, "centralManagerDidUpdateState:", .{manager});
    try expect(b.power == .on and Fake.scans == 1);
    const said = call(Obj, class("NSDictionary"), "dictionaryWithObject:forKey:", .{ list(&.{Fake.midiId(d, d)}), string("kCBAdvDataServiceUUIDs") });
    const strength = call(Obj, class("NSNumber"), "numberWithInt:", .{@as(i32, -61)});
    for (0..2) |_| call(void, d, "centralManager:didDiscoverPeripheral:advertisementData:RSSI:", .{ manager, box, said, strength });
    try equal(1, b.count);
    const p = &b.peers[0];
    try expect(p.midi and !p.control and p.strength == -61);
    try std.testing.expectEqualStrings("Pine Box", p.name.text());
    const id = p.id;

    b.connect(&id);
    b.connect(&id);
    try expect(Fake.connects == 1 and p.state == .connecting);
    call(void, d, "centralManager:didConnectPeripheral:", .{ manager, box });
    Fake.services = list(&.{ notes, service });
    Fake.parts = list(&.{events});
    call(void, d, "peripheral:didDiscoverServices:", .{ box, @as(?Obj, null) });
    try expect(p.midi and p.control and !p.apart);
    // Half a service is none.
    call(void, d, "peripheral:didDiscoverCharacteristicsForService:error:", .{ box, service, @as(?Obj, null) });
    try expect(p.mirror == null and !Fake.notifies);
    Fake.parts = list(&.{ mirror, events });
    call(void, d, "peripheral:didDiscoverCharacteristicsForService:error:", .{ box, service, @as(?Obj, null) });
    try expect(p.mirror != null and Fake.notifies and b.room(&id) == 0);
    call(void, d, "peripheral:didUpdateNotificationStateForCharacteristic:error:", .{ box, events, @as(?Obj, null) });
    try equal(.opened, b.take().?.what);
    try equal(100, b.room(&id));
    Fake.free = false;
    try equal(0, b.room(&id));
    Fake.free = true;

    Fake.data = call(Obj, class("NSData"), "dataWithBytes:length:", .{ @as([*]const u8, "\x00\x10\x01\x02"), @as(usize, 4) });
    call(void, d, "peripheral:didUpdateValueForCharacteristic:error:", .{ box, events, @as(?Obj, null) });
    const got = b.take().?;
    try std.testing.expectEqualStrings("\x00\x10\x01\x02", got.frame());
    try std.testing.expectEqualStrings(&id, &got.id);
    b.send(&id, "hello");
    try std.testing.expectEqualStrings("hello", Fake.written[0..Fake.len]);

    // Out of reach: it is told once, and called again.
    call(void, d, "centralManager:didDisconnectPeripheral:error:", .{ manager, box, @as(?Obj, null) });
    try expect(b.take().?.what == .closed and b.take() == null);
    try expect(p.state == .connecting and Fake.connects == 2 and b.room(&id) == 0);
    // The radio goes and comes back.
    call(void, d, "centralManager:didConnectPeripheral:", .{ manager, box });
    Fake.state = 4;
    call(void, d, "centralManagerDidUpdateState:", .{manager});
    try expect(b.power == .off and p.state == .found);
    Fake.state = 5;
    call(void, d, "centralManagerDidUpdateState:", .{manager});
    try expect(p.state == .connecting and Fake.connects == 3);
    // Nobody wants it any more.
    b.disconnect(&id);
    try expect(p.state == .found and Fake.cancels == 1);
    call(void, d, "centralManager:didDisconnectPeripheral:error:", .{ manager, box, @as(?Obj, null) });
    try expect(p.state == .found and Fake.connects == 3);
}

test "without its bundle the program does not touch Bluetooth" {
    var b = Bluetooth{};
    defer b.close();
    b.scan(true);
    try expect(b.power == .bare and b.manager == null and !b.scanning);
}
