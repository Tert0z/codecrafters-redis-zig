const commands = @import("commands.zig");
const std = @import("std");

const Request = std.ArrayList([]const u8);

const Err = error{RequestInvalidNotAnArray};

pub fn parseRequest(allocator: std.mem.Allocator, reader: std.io.AnyReader) !Request {
    const requestStart = try reader.readByte();

    if (requestStart != '*') {
        return Err.RequestInvalidNotAnArray;
    }

    const lenStr = try reader.readUntilDelimiterAlloc(allocator, '\r', 10);
    defer allocator.free(lenStr);

    const len = try std.fmt.parseInt(u64, lenStr, 10);

    var args = std.ArrayList([]const u8).init(allocator);
    try args.ensureTotalCapacity(len);

    _ = try reader.readByte();

    for (0..len) |_| {
        const bulkString = try reader.readByte();

        if (bulkString != '$') {
            return Err.RequestInvalidNotAnArray;
        }

        const stringLenStr = try reader.readUntilDelimiterAlloc(allocator, '\r', 10);
        defer allocator.free(stringLenStr);

        const stringLen = try std.fmt.parseInt(u64, stringLenStr, 10);
        std.debug.print("String length int: {}\n", .{stringLen});
        _ = try reader.readByte();

        const cmd = try allocator.alloc(u8, stringLen);
        _ = try reader.read(cmd);
        try args.append(cmd);

        _ = try reader.readByte();
        _ = try reader.readByte();
    }

    return args;
}

test "read empty array command" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var allocator = at.init;

    const testCommand = "*0\r\n";
    var stream = std.io.fixedBufferStream(testCommand);
    const anyReader = stream.reader().any();

    const cmd = try parseRequest(allocator.allocator(), anyReader);

    try  std.testing.expectEqual(cmd.items.len, 0);
    cmd.deinit();

    _ = allocator.deinit();
}

test "read multi element array command" {
    const at = std.heap.DebugAllocator(.{ .safety = true });
    var allocator = at.init;

    const expected = [_][]const u8{"PING", "PONG"};
    const testCommand = "*2\r\n$4\r\nPING\r\n$4\r\nPONG\r\n";
    var stream = std.io.fixedBufferStream(testCommand);
    const anyReader = stream.reader().any();

    const cmd = try parseRequest(allocator.allocator(), anyReader);

    try std.testing.expectEqual(cmd.items.len, expected.len);
    for (cmd.items, 0..) |_, i | {
        try std.testing.expectEqualSlices(u8, expected[i], cmd.items[i]);
        allocator.allocator().free(cmd.items[i]);
    }
    cmd.deinit();

    _ = allocator.deinit();
}
