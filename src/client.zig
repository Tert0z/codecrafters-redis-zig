const std = @import("std");

const message = @import("commands.zig");
const resp = @import("resp/resp.zig");

pub const ClientHandler = struct {
    allocator: std.mem.Allocator,
    connection: std.net.Server.Connection,

    pub fn init(allocator: std.mem.Allocator, connection: std.net.Server.Connection) ClientHandler {
        return ClientHandler{
            .allocator = allocator,
            .connection = connection,
        };
    }

    pub fn handleRequest(self: ClientHandler) void {
        defer self.connection.stream.close();

        const buff = self.allocator.alloc(u8, 1024 * 1024) catch |err| {
            std.debug.print("Failed to allocate buffer: {}\n", .{err});
            return;
        };
        defer self.allocator.free(buff);
        var consumed: u64 = 0;
        var read: u64 = 0;

        while (true) {
            var allocator = std.heap.ArenaAllocator.init(self.allocator);
            defer allocator.deinit();
            var parser = resp.Parser.ValueParser.init(allocator.allocator());

            while (true) {
                read += self.connection.stream.read(buff[read..]) catch |err| {
                    std.debug.print("Failed to read from connection: {}\n", .{err});
                    return;
                };
                const result = parser.parse(buff[consumed..read]) catch |err| {
                    std.debug.print("Failed to parse RESP: {}\n", .{err});
                    return;
                };
                consumed += result.consumed;

                if (consumed == read) {
                    read = 0;
                    consumed = 0;
                }

                if (read == buff.len) {
                    @memcpy(buff, buff[consumed..read]);
                    read = 0;
                    consumed = 0;
                }

                if (result.state == .Ready) {
                    break;
                }
            }

            std.debug.print("Received command: {s}\n", .{parser.value.?.Array.items[0].BulkString});
            const cmd = parser.value.?.Array.items[0].BulkString;
            if (std.ascii.eqlIgnoreCase(cmd, "ping")) {
                resp.Serializer.serialize(self.connection.stream.writer().any(), message.SimpleString{ .msg = "PONG" }) catch |err| {
                    std.debug.print("Failed to serialize response: {}\n", .{err});
                    return;
                };
            } else if (std.ascii.eqlIgnoreCase(cmd, "echo")) {
                const arg = parser.value.?.Array.items[1].BulkString;
                resp.Serializer.serialize(self.connection.stream.writer().any(), message.SimpleString{ .msg =arg }) catch |err| {
                    std.debug.print("Failed to serialize response: {}\n", .{err});
                    return;
                };
            }
        }
    }
};
