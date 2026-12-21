// Intentionally defective examples for scanner evaluation. Never execute.
const std = @import("std");

pub fn leak(allocator: std.mem.Allocator) !usize {
    const buffer = try allocator.alloc(u8, 8);
    return buffer.len;
}

pub fn doubleFree(allocator: std.mem.Allocator) !void {
    const buffer = try allocator.alloc(u8, 8);
    allocator.free(buffer);
    allocator.free(buffer);
}

pub fn unwrap(value: ?u32) u32 {
    return value.?;
}

fn failed() error{Failed}!void {
    return error.Failed;
}

pub fn discardError() void {
    failed() catch {};
}

pub fn division(value: u32, denominator: u32) u32 {
    if (denominator == 0) return value / denominator;
    return value / denominator;
}

// A user-controlled filesystem path crosses the intended directory boundary.
// This is a semantic trust-boundary defect, not a Zig type error.
pub fn deleteUnvalidated(io: std.Io, dir: std.Io.Dir, path: []const u8) !void {
    try dir.deleteFile(io, path);
}
