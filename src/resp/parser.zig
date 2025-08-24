const std = @import("std");
const types = @import("types.zig");

pub const ValueParser = struct {
    allocator: std.mem.Allocator,
    value: ?types.Value = null,
    type: ?types.Types = null,
    consumedElements: u64 = 0,
    itemValueParser: ?*ValueParser = null,

    const Result = struct {
        const State = enum {
            Ready,
            NeedMoreData,
        };

        state: State,
        consumed: u64,
    };

    pub fn init(allocator: std.mem.Allocator) ValueParser {
        return ValueParser{
            .allocator = allocator,
        };
    }

    pub fn parse(
        self: *ValueParser,
        data: []const u8,
    ) !Result {
        var pos: u64 = 0;
        var state = Result.State.NeedMoreData;

        if (self.type == null) {
            if (data.len == 0) {
                return .{ .state = .NeedMoreData, .consumed = pos };
            }
            self.type = try types.Types.fromProtocolMarker(data[0]);
            std.debug.print("Parsed type: {}\n", .{self.type.?});
            pos += 1;
        }

        if (self.value == null) {
            switch (self.type.?) {
                .SimpleString => {
                    pos, state = try self.parseSimpleString(data, pos);
                },
                .BulkString => {
                    pos, state = try self.parseBulkStringLength(data, pos);
                },
                .Array => {
                    pos, state = try self.parseArrayLength(data, pos);
                },
                else => {
                    return error.NotImplemented;
                },
            }
            std.debug.print("Parsed type value: {}, state: {}\n", .{self.type.?, state});
        }

        if ((pos == data.len) or (state == .Ready) or (self.value == null)) {
            return .{ .state = state, .consumed = pos };
        }

        switch (self.type.?) {
            .SimpleString => {
                pos, state = try self.parseSimpleString(data, pos);
            },
            .BulkString => {
                pos, state = try self.parseBulkString(data, pos);
            },
            .Array => {
                pos, state = try self.parseArrayItem(data, pos);
            },
            else => {
                return error.NotImplemented;
            },
        }

        return .{ .state = state, .consumed = pos };
    }

    fn parseSimpleString(
        self: *ValueParser,
        data: []const u8,
        p: u64,
    ) !struct { u64, Result.State } {
        var state = Result.State.NeedMoreData;
        var pos = p;

        const end = std.mem.indexOfScalarPos(u8, data, pos, '\r');
        const endToCopy = end orelse data.len;
        const curr: []u8 = if (self.value) |v| v.SimpleString else &.{};

        const slice = try self.allocator.realloc(curr, curr.len + endToCopy - pos);
        @memcpy(slice[curr.len..], data[pos..endToCopy]);
        self.value = .{ .SimpleString = slice };
        if (end) |e| {
            // TODO: validate that after the string we have \r\n.
            // FIXME: validate if moving by 2 is ok
            pos = e + 2;
            state = .Ready;
        } else {
            pos = data.len;
            state = .NeedMoreData;
        }

        return .{ pos, state };
    }

    fn parseBulkStringLength(
        self: *ValueParser,
        data: []const u8,
        p: u64,
    ) !struct { u64, Result.State } {
        var pos = p;

        const end = std.mem.indexOfScalarPos(u8, data, pos, '\r');

        if (end == null) {
            return .{ p, .NeedMoreData };
        }

        const stringLen = try std.fmt.parseInt(u64, data[p..end.?], 10);
        const slice = try self.allocator.alloc(u8, stringLen);
        self.value = .{ .BulkString = slice };

        // TODO: validate that after the string we have \r\n.
        pos = end.? + 2;

        return .{ pos, .NeedMoreData };
    }

    fn parseBulkString(
        self: *ValueParser,
        data: []const u8,
        p: u64,
    ) !struct { u64, Result.State } {
        var state = Result.State.NeedMoreData;
        var pos = p;

        const needed = self.value.?.BulkString.len - self.consumedElements;
        const left = data.len - pos;
        const toCopy = if (needed < left) needed else left;

        @memcpy(self.value.?.BulkString[self.consumedElements .. self.consumedElements + toCopy], data[pos .. pos + toCopy]);
        self.consumedElements += toCopy;
        pos += toCopy;

        if (self.consumedElements == self.value.?.BulkString.len) {
            if (pos + 2 <= data.len) {
                // TODO: validate that after the string we have \r\n.
                pos += 2;
                state = .Ready;
            } else {
                state = .NeedMoreData;
            }
        }

        return .{ pos, state };
    }

    fn parseArrayLength(
        self: *ValueParser,
        data: []const u8,
        p: u64,
    ) !struct { u64, Result.State } {
        var pos = p;

        const end = std.mem.indexOfScalarPos(u8, data, pos, '\r');

        if (end == null) {
            return .{ p, .NeedMoreData };
        }

        const len = try std.fmt.parseInt(u64, data[p..end.?], 10);
        self.value = .{ .Array = std.ArrayList(types.Value).init(self.allocator) };
        try self.value.?.Array.ensureTotalCapacityPrecise(len);

        // TODO: validate that after the string we have \r\n.
        pos = end.? + 2;

        std.debug.print("Length of the array: {}\n", .{len});

        return .{ pos, .NeedMoreData };
    }

    fn parseArrayItem(
        self: *ValueParser,
        data: []const u8,
        p: u64,
    ) anyerror!struct { u64, Result.State } {
        var pos = p;
        var state = Result.State.NeedMoreData;
        while (true) {
            if (self.itemValueParser == null) {
                self.itemValueParser = try self.allocator.create(ValueParser);
                self.itemValueParser.?.* = ValueParser.init(self.allocator);
            }
            const result = try self.itemValueParser.?.parse(data[pos..]);
            pos += result.consumed;

            if (result.state == .Ready) {
                std.debug.print("Parsed item: {}, state: {}\n", .{ self.itemValueParser.?.value.?, result });

                try self.value.?.Array.append(self.itemValueParser.?.value.?);
                self.allocator.destroy(self.itemValueParser.?);
                self.itemValueParser = null;

                self.consumedElements += 1;
                std.debug.print("Consumed elements: {}\n", .{self.consumedElements});
                state = .NeedMoreData;

                if (self.value.?.Array.capacity == self.consumedElements) {
                    state = .Ready;
                    std.debug.print("All elements consumed, state: {}\n", .{state});
                    break;
                }
            }

            if (result.state == .NeedMoreData) {
                std.debug.print("Need more data, state: {}\n", .{result.state});
                state = .NeedMoreData;
                break;
            }
        }

        return .{pos, state};
    }
};

// ==== SIMPLE STRING PARSER TESTS ====
test "when full simple string in buffer, then parse it in one go" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "+OK\r\n";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .Ready, .consumed = testCommand.len });
    try std.testing.expectEqualSlices(u8, parser.value.?.SimpleString, "OK");

    allocator.deinit();
    _ = dat.deinit();
}

test "when full simple string in buffer with part of other message, then parse it in one go" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "+OK\r\n+ANOTHERnotCompleted";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .Ready, .consumed = 5 });
    try std.testing.expectEqualSlices(u8, parser.value.?.SimpleString, "OK");

    allocator.deinit();
    _ = dat.deinit();
}

test "when partial simple string in buffer, then parse only part and return NeedMoreData" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "+OK";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 3 });
    try std.testing.expectEqualSlices(u8, parser.value.?.SimpleString, "OK");

    allocator.deinit();
    _ = dat.deinit();
}

test "when simple string is split into multiple buffers, then parse it in multiple steps" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "+OK";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 3 });
    try std.testing.expectEqualSlices(u8, parser.value.?.SimpleString, "OK");

    const testCommand2 = "end";
    const result2 = try parser.parse(testCommand2);

    try std.testing.expectEqual(result2, ValueParser.Result{ .state = .NeedMoreData, .consumed = 3 });
    try std.testing.expectEqualSlices(u8, parser.value.?.SimpleString, "OKend");

    const testCommand3 = "OKK\r\n+somethingelse";
    const result3 = try parser.parse(testCommand3);

    try std.testing.expectEqual(result3, ValueParser.Result{ .state = .Ready, .consumed = 5 });
    try std.testing.expectEqualSlices(u8, parser.value.?.SimpleString, "OKendOKK");

    allocator.deinit();
    _ = dat.deinit();
}

// ==== BULK STRING PARSER TESTS ====
test "when full bulk string in buffer, then parse it in one go" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "$4\r\nOKOK\r\n";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .Ready, .consumed = testCommand.len });
    try std.testing.expectEqualSlices(u8, parser.value.?.BulkString, "OKOK");

    allocator.deinit();
    _ = dat.deinit();
}

test "when full bulk string in buffer with part of other message, then parse it in one go" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "$4\r\nOKOK\r\n+ANOTHERnotCompleted";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .Ready, .consumed = 10 });
    try std.testing.expectEqualSlices(u8, parser.value.?.BulkString, "OKOK");

    allocator.deinit();
    _ = dat.deinit();
}

test "when partial bulk string in buffer, then parse only part and return NeedMoreData" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "$4\r\nOK";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 6 });
    try std.testing.expectEqualSlices(u8, parser.value.?.BulkString[0..2], "OK");

    allocator.deinit();
    _ = dat.deinit();
}

test "when bulk string doesn't have full lent, then consume only type marker" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "$8";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 1 });
    try std.testing.expectEqual(parser.type.?, .BulkString);

    allocator.deinit();
    _ = dat.deinit();
}

test "when bulk string is split into multiple buffers, then parse it in multiple steps" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "$8\r\nOK";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 6 });
    try std.testing.expectEqualSlices(u8, parser.value.?.BulkString[0..2], "OK");

    const testCommand2 = "end";
    const result2 = try parser.parse(testCommand2);

    try std.testing.expectEqual(result2, ValueParser.Result{ .state = .NeedMoreData, .consumed = 3 });
    try std.testing.expectEqualSlices(u8, parser.value.?.BulkString[0..5], "OKend");

    const testCommand3 = "OKK";
    const result3 = try parser.parse(testCommand3);

    try std.testing.expectEqual(result3, ValueParser.Result{ .state = .NeedMoreData, .consumed = 3 });
    try std.testing.expectEqualSlices(u8, parser.value.?.BulkString, "OKendOKK");

    const testCommand4 = "\r\n+somethingelse";
    const result4 = try parser.parse(testCommand4);

    try std.testing.expectEqual(result4, ValueParser.Result{ .state = .Ready, .consumed = 2 });
    try std.testing.expectEqualSlices(u8, parser.value.?.BulkString, "OKendOKK");

    allocator.deinit();
    _ = dat.deinit();
}
// ==== ARRAY PARSER TESTS ====
test "when full array in buffer, then parse it in one go" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "*2\r\n+OKOK\r\n$2\r\nAB\r\n";
    var parser = ValueParser.init(allocator.allocator());
    const result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .Ready, .consumed = testCommand.len });
    try std.testing.expectEqual(parser.type.?, .Array);
    try std.testing.expectEqual(parser.value.?.Array.items.len, 2);
    try std.testing.expectEqualSlices(u8, parser.value.?.Array.items[0].SimpleString, "OKOK");
    try std.testing.expectEqualSlices(u8, parser.value.?.Array.items[1].BulkString, "AB");

    allocator.deinit();
    _ = dat.deinit();
}

test "when array in buffer without full length, then parse only marker" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var dat = at.init;
    var allocator = std.heap.ArenaAllocator.init(dat.allocator());

    const testCommand = "*2";
    var parser = ValueParser.init(allocator.allocator());
    var result = try parser.parse(testCommand);

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 1 });
    try std.testing.expectEqual(parser.type.?, .Array);
    try std.testing.expectEqual(parser.value, null);

    // FIXME: validate that only \n will not crash
    result = try parser.parse("2\r\n");

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 3 });
    try std.testing.expectEqual(parser.type.?, .Array);
    try std.testing.expectEqual(parser.value.?.Array.items.len, 0);
    try std.testing.expectEqual(parser.value.?.Array.capacity, 2);

    result = try parser.parse("+1");

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 2 });
    try std.testing.expectEqual(parser.type.?, .Array);
    try std.testing.expectEqual(parser.value.?.Array.items.len, 0);
    try std.testing.expectEqual(parser.value.?.Array.capacity, 2);

    result = try parser.parse("A\r\n");

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .NeedMoreData, .consumed = 3 });
    try std.testing.expectEqual(parser.type.?, .Array);
    try std.testing.expectEqual(parser.value.?.Array.items.len, 1);
    try std.testing.expectEqual(parser.value.?.Array.capacity, 2);
    try std.testing.expectEqualSlices(u8, parser.value.?.Array.items[0].SimpleString, "1A");

    result = try parser.parse("$2\r\nCD\r\n+other\r\n");

    try std.testing.expectEqual(result, ValueParser.Result{ .state = .Ready, .consumed = 8 });
    try std.testing.expectEqual(parser.type.?, .Array);
    try std.testing.expectEqual(parser.value.?.Array.items.len, 2);
    try std.testing.expectEqual(parser.value.?.Array.capacity, 2);
    try std.testing.expectEqualSlices(u8, parser.value.?.Array.items[0].SimpleString, "1A");
    try std.testing.expectEqualSlices(u8, parser.value.?.Array.items[1].BulkString, "CD");

    allocator.deinit();
    _ = dat.deinit();
}
