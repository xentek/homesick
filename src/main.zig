const std = @import("std");
const version = @import("build_options").version;
const help = @import("help.zig");

const Result = struct {
    status: u8 = 0,
    message: []const u8,
};
fn versionMessage(comptime tag: []const u8) []const u8 {
    return "homesick " ++ tag ++ "\n";
}

fn dispatch(args: []const []const u8) Result {
    if (args.len == 0) return .{ .status = 2, .message = help.overview };
    const topic = help.lookup(args[0]) orelse
        return .{ .status = 2, .message = "Unknown command. Run 'homesick help' for usage.\n" };
    const invalid: Result = .{ .status = 2, .message = topic.usage };
    const unavailable: Result = .{ .status = 1, .message = "Castle commands are unavailable in this development stub.\n" };
    return switch (topic.command) {
        .version => if (args.len == 1) .{ .message = versionMessage(version) } else invalid,
        .help => switch (args.len) {
            1 => .{ .message = help.overview },
            2 => if (help.lookup(args[1])) |item|
                .{ .message = item.detail }
            else
                .{ .status = 2, .message = "Unknown help topic. Run 'homesick help' to list commands.\n" },
            else => invalid,
        },
        .add => if (args.len == 2 or args.len == 3) unavailable else invalid,
        .link, .unlink, .update => if (args.len == 2) unavailable else invalid,
    };
}

pub fn main(init: std.process.Init) !u8 {
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    const result = dispatch(argv[1..]);
    const output: std.Io.File = if (result.status == 0) .stdout() else .stderr();
    try output.writeStreamingAll(init.io, result.message);
    return result.status;
}

// LCOV_EXCL_START
test "overview lists each primary command once and labels aliases" {
    const result = dispatch(&.{"help"});
    try std.testing.expectEqual(0, result.status);
    inline for (@typeInfo(help.Command).@"enum".field_names) |name| {
        try std.testing.expectEqual(1, std.mem.count(u8, result.message, "\n  " ++ name ++ " "));
    }
    try std.testing.expectEqual(6, std.mem.count(u8, result.message, "\n  "));
    try std.testing.expectEqual(4, std.mem.count(u8, result.message, "[planned]"));
    try std.testing.expectEqual(1, std.mem.count(u8, result.message, "(alias clone)"));
    try std.testing.expectEqual(1, std.mem.count(u8, result.message, "(alias pull)"));
}

test "every topic explains usage, flags and an example" {
    inline for (@typeInfo(help.Command).@"enum".field_names) |name| {
        const result = dispatch(&.{ "help", name });
        try std.testing.expectEqual(0, result.status);
        try std.testing.expect(std.mem.startsWith(u8, result.message, "Usage: homesick " ++ name));
        try std.testing.expect(std.mem.indexOf(u8, result.message, "Flags: none") != null);
        try std.testing.expect(std.mem.indexOf(u8, result.message, "Example: homesick " ++ name) != null);
    }
}

fn expectSameResult(expected: Result, actual: Result) !void {
    try std.testing.expectEqual(expected.status, actual.status);
    try std.testing.expectEqualStrings(expected.message, actual.message);
}

test "aliases share help, usage errors and dispatch with primary commands" {
    for ([_][]const u8{ "add", "update" }, [_][]const u8{ "clone", "pull" }) |name, alias| {
        try expectSameResult(dispatch(&.{ "help", name }), dispatch(&.{ "help", alias }));
        try expectSameResult(dispatch(&.{name}), dispatch(&.{alias}));
        try expectSameResult(dispatch(&.{ name, "repo" }), dispatch(&.{ alias, "repo" }));
        try expectSameResult(dispatch(&.{ name, "repo", "work" }), dispatch(&.{ alias, "repo", "work" }));
        try expectSameResult(dispatch(&.{ name, "repo", "work", "extra" }), dispatch(&.{ alias, "repo", "work", "extra" }));
    }
}

test "help rejects unknown topics and excess arguments" {
    const unknown = dispatch(&.{ "help", "push" });
    try std.testing.expectEqual(2, unknown.status);
    try std.testing.expect(std.mem.indexOf(u8, unknown.message, "homesick help") != null);
    const extra = dispatch(&.{ "help", "add", "extra" });
    try std.testing.expectEqual(2, extra.status);
    try std.testing.expectEqualStrings("Usage: homesick help [command]\n", extra.message);
}

test "version prints the full build tag on one line" {
    const result = dispatch(&.{"version"});
    try std.testing.expectEqual(0, result.status);
    try std.testing.expect(std.mem.startsWith(u8, result.message, "homesick v"));
    try std.testing.expectEqualStrings("homesick " ++ version ++ "\n", result.message);
    try std.testing.expectEqualStrings("homesick v0.0.0\n", versionMessage("v0.0.0"));
    try std.testing.expectEqualStrings("homesick v1.2.3-rc.1+build.2\n", versionMessage("v1.2.3-rc.1+build.2"));
}

test "version rejects flags and positional arguments with usage" {
    for ([_][]const u8{ "extra", "--help", "-v" }) |arg| {
        const result = dispatch(&.{ "version", arg });
        try std.testing.expectEqual(2, result.status);
        try std.testing.expectEqualStrings("Usage: homesick version\n", result.message);
    }
}

test "valid castle invocations are recognized but unavailable" {
    for ([_][]const u8{ "add", "link", "unlink", "update" }) |name| {
        try std.testing.expectEqual(1, dispatch(&.{ name, "example" }).status);
    }
    try std.testing.expectEqual(1, dispatch(&.{ "add", "repo", "example" }).status);
}

test "missing, unknown and malformed commands return usage errors" {
    try std.testing.expectEqual(2, dispatch(&.{}).status);
    try std.testing.expectEqual(2, dispatch(&.{"unknown"}).status);
    for ([_][]const u8{ "add", "link", "unlink", "update" }) |name| {
        try std.testing.expectEqual(2, dispatch(&.{name}).status);
    }
    try std.testing.expectEqual(2, dispatch(&.{ "add", "repo", "name", "extra" }).status);
    try std.testing.expectEqual(2, dispatch(&.{ "link", "name", "extra" }).status);
}
// LCOV_EXCL_STOP
