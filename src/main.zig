const serialize = @import("serialize.zig");
const message = @import("commands.zig");
const std = @import("std");
const net = std.net;
const parser = @import("parser.zig");
const client = @import("client.zig");

pub fn main() !void {
    const stdout = std.io.getStdOut().writer();

    try stdout.print("Logs from your program will appear here!", .{});

    const address = try net.Address.resolveIp("127.0.0.1", 6379);

    var listener = try address.listen(.{
        .reuse_address = true,
    });
    defer listener.deinit();
    var gpa = std.heap.GeneralPurposeAllocator(.{}).init;

    var pool: std.Thread.Pool = undefined;
    try pool.init(.{
        .allocator = gpa.allocator(),
        .n_jobs = 5,
    });
    defer pool.deinit();

    while (true) {
        const connection = try listener.accept();
        try stdout.print("accepted new connection\n", .{});
        try pool.spawn(client.ClientHandler.handleRequest, .{
            client.ClientHandler.init(gpa.allocator(), connection),
        });
    }
}
