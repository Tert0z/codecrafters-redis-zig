const print = @import("std").debug.print;
const io = @import("std").io;
const std = @import("std");

pub fn serialize(writer: anytype, v: anytype) !void {
    const typeInfo = comptime @typeInfo(@TypeOf(v));

    comptime switch (typeInfo) {
        .@"struct" => {},
        else => @compileError("Types other than struct not supported"),
    };

    const structInfo = comptime typeInfo.@"struct";
    const len = comptime structInfo.fields.len;
    const fields = comptime structInfo.fields;

    comptime if (len != 1) {
        @compileError("Only structs with one field are supported");
    };

    inline for (0..len) |i| {
        const field = comptime fields[i];
        switch (field.type) {
            []const u8 => try writer.print("+{s}\r\n", .{@field(v, field.name)}),
            else => @compileError("Only u8 and u16 fields are supported"),
        }
    }
}

test "serialize simple struct with string"{
    const testStruct = struct {
        a: []const u8 = "TEST",
    };

    const testValue = testStruct{};

    var buf = [_]u8{0} ** 100;
    var writter = std.io.fixedBufferStream(buf[0..]);
    try serialize(writter.writer(), testValue);
    try std.testing.expectEqualSlices(u8, "+TEST\r\n", writter.getWritten());
}
