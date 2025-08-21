const serialize = @import("serialize.zig");
const message = @import("commands.zig");
const std = @import("std");
const net = std.net;
const parser = @import("parser.zig");

pub fn main() !void {
    const stdout = std.io.getStdOut().writer();

    try stdout.print("Logs from your program will appear here!", .{});

    const address = try net.Address.resolveIp("127.0.0.1", 6379);

    var listener = try address.listen(.{
        .reuse_address = true,
    });
    defer listener.deinit();
    var gpa = std.heap.GeneralPurposeAllocator(.{}).init;

    while (true) {
        var connection = try listener.accept();

        try stdout.print("accepted new connection\n", .{});

        while (true) {

            var allocator = std.heap.ArenaAllocator.init(gpa.allocator());
            defer allocator.deinit();

            _ = try parser.parseRequest(allocator.allocator(), connection.stream.reader().any());

            const streamWritter = connection.stream.writer();
            try serialize.serialize(streamWritter, message.Pong{});
        }

        try stdout.print("closed conneciton\n", .{});
        connection.stream.close();
    }
}
