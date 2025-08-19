const serialize = @import("serialize.zig");
const message = @import("commands.zig");
const std = @import("std");
const net = std.net;

pub fn main() !void {
    const stdout = std.io.getStdOut().writer();

    try stdout.print("Logs from your program will appear here!", .{});

    const address = try net.Address.resolveIp("127.0.0.1", 6379);

    var listener = try address.listen(.{
        .reuse_address = true,
    });
    defer listener.deinit();

    while (true) {
        const connection = try listener.accept();

        try stdout.print("accepted new connection\n", .{});

        var buffer: [100]u8 = undefined;
        _ = try connection.stream.read(&buffer);

        const streamWritter = connection.stream.writer();
        try serialize.serialize(streamWritter, message.Pong{});

        connection.stream.close();
        try stdout.print("closed conneciton\n", .{});
    }
}
