// Corresponding safe controls for scanner evaluation.
const std = @import("std");

pub fn allocateAndFree(allocator: std.mem.Allocator) !usize {
    const buffer = try allocator.alloc(u8, 8);
    defer allocator.free(buffer);
    return buffer.len;
}

pub fn unwrap(value: ?u32) u32 {
    if (value != null) return value.?;
    return 0;
}

fn failed() error{Failed}!void {
    return error.Failed;
}

pub fn handleError() bool {
    failed() catch return false;
    return true;
}

pub fn division(value: u32, denominator: u32) u32 {
    if (denominator == 0) return 0;
    return value / denominator;
}

pub fn deleteValidated(io: std.Io, dir: std.Io.Dir, name: []const u8) !void {
    if (name.len == 0 or std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..") or
        std.mem.indexOfAny(u8, name, "/\\") != null) return error.InvalidPath;
    try dir.deleteFile(io, name);
}
