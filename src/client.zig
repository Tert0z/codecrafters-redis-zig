const std = @import("std");

const message = @import("commands.zig");
const parser = @import("parser.zig");
const serialize = @import("serialize.zig");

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

        while (true) {
            var allocator = std.heap.ArenaAllocator.init(self.allocator);
            defer allocator.deinit();

            const req = parser.parseRequest(allocator.allocator(), self.connection.stream.reader().any()) catch | err| {
                std.debug.print("Failed to parse request: {}\n", .{err});
                return;
            };

            std.debug.print("Received request: {s}\n", .{req.items});

            const streamWritter = self.connection.stream.writer();
            serialize.serialize(streamWritter, message.Pong{}) catch |err| {
                std.debug.print("Failed to serialize response: {}\n", .{err});
                return;
            };
        }

    }
};
