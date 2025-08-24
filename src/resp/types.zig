const std = @import("std");

pub const Types = enum(u8) {
    SimpleString = 0,
    Error = 1,
    Integer = 2,
    BulkString = 3,
    Array = 4,

    pub const Errors = error{
        InvalidProtocolMarker,
    };

    pub fn toProtocolMarker(self: Types) u8 {
        return switch (self) {
            .SimpleString => '+',
            .Error => '-',
            .Integer => ':',
            .BulkString => '$',
            .Array => '*',
        };
    }

    pub fn fromProtocolMarker(marker: u8) Errors!Types {
        return switch (marker) {
            '+' => .SimpleString,
            '-' => .Error,
            ':' => .Integer,
            '$' => .BulkString,
            '*' => .Array,
            else => error.InvalidProtocolMarker,
        };
    }
};

pub const SimpleString = []u8;
pub const Error = []u8;
pub const Integer = i64;
pub const BulkString = []u8;
pub const Array = std.ArrayList(Value);

pub const Value = union(Types) {
    SimpleString: SimpleString,
    Error: Error,
    Integer: Integer,
    BulkString: BulkString,
    Array: Array,
};
