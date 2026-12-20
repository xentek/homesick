const std = @import("std");
const version = @import("build_options").version;
const add = @import("add.zig");
const link = @import("link.zig");
const update = @import("update.zig");
const help = @import("help.zig");

const Result = struct {
    status: u8 = 0,
    message: []const u8 = "",
    action: enum { print, add, link, unlink, update } = .print,
};

fn versionMessage(comptime tag: []const u8) []const u8 {
    return "homezick " ++ tag ++ "\n";
}

fn dispatch(args: []const []const u8) Result {
    if (args.len == 0) return .{ .status = 2, .message = help.overview };
    const topic = help.lookup(args[0]) orelse
        return .{ .status = 2, .message = "Unknown command. Run 'homezick help' for usage.\n" };
    const invalid: Result = .{ .status = 2, .message = topic.usage };
    return switch (topic.command) {
        .version => if (args.len == 1) .{ .message = versionMessage(version) } else invalid,
        .help => switch (args.len) {
            1 => .{ .message = help.overview },
            2 => if (help.lookup(args[1])) |item|
                .{ .message = item.detail }
            else
                .{ .status = 2, .message = "Unknown help topic. Run 'homezick help' to list commands.\n" },
            else => invalid,
        },
        .add => if (args.len == 2 or args.len == 3) .{ .action = .add } else invalid,
        .link => if (args.len == 2) .{ .action = .link } else invalid,
        .unlink => if (args.len == 2) .{ .action = .unlink } else invalid,
        .update => if (args.len == 2) .{ .action = .update } else invalid,
    };
}

pub fn main(init: std.process.Init) !u8 {
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    var result = dispatch(argv[1..]);
    switch (result.action) {
        .print => {},
        .add => add.run(init, argv[2], if (argv.len == 4) argv[3] else null) catch |err| {
            result = .{ .status = 1, .message = add.diagnostic(err) };
        },
        .update => {
            result.message = update.run(init, argv[2]) catch |err| {
                std.debug.print("Cannot update {s}: {s}. Inspect the castle with git status.\n", .{ argv[2], update.diagnostic(err) });
                return 1;
            };
        },
        .link, .unlink => link.run(init, argv[2], if (result.action == .link) .link else .unlink) catch |err| {
            result = .{ .status = 1, .message = link.diagnostic(err) };
        },
    }
    const output: std.Io.File = if (result.status == 0) .stdout() else .stderr();
    try output.writeStreamingAll(init.io, result.message);
    return result.status;
}

// LCOV_EXCL_START
test {
    _ = update;
    _ = link;
    _ = add;
    _ = @import("castle.zig");
    _ = @import("mapping.zig");
}

test "overview lists each primary command once and labels aliases" {
    const result = dispatch(&.{"help"});
    try std.testing.expectEqual(0, result.status);
    inline for (@typeInfo(help.Command).@"enum".field_names) |name| {
        try std.testing.expectEqual(1, std.mem.count(u8, result.message, "\n  " ++ name ++ " "));
    }
    try std.testing.expectEqual(6, std.mem.count(u8, result.message, "\n  "));
    try std.testing.expectEqual(0, std.mem.count(u8, result.message, "[planned]"));
    try std.testing.expectEqual(1, std.mem.count(u8, result.message, "(alias clone)"));
    try std.testing.expectEqual(1, std.mem.count(u8, result.message, "(alias pull)"));
}

test "every topic explains usage, flags and an example" {
    inline for (@typeInfo(help.Command).@"enum".field_names) |name| {
        const result = dispatch(&.{ "help", name });
        try std.testing.expectEqual(0, result.status);
        try std.testing.expect(std.mem.startsWith(u8, result.message, "Usage: homezick " ++ name));
        try std.testing.expect(std.mem.indexOf(u8, result.message, "Flags: none") != null);
        try std.testing.expect(std.mem.indexOf(u8, result.message, "Example: homezick " ++ name) != null);
    }
}

fn expectSameResult(expected: Result, actual: Result) !void {
    try std.testing.expectEqual(expected.action, actual.action);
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
    try std.testing.expect(std.mem.indexOf(u8, unknown.message, "homezick help") != null);
    const extra = dispatch(&.{ "help", "add", "extra" });
    try std.testing.expectEqual(2, extra.status);
    try std.testing.expectEqualStrings("Usage: homezick help [command]\n", extra.message);
}

test "version prints the full build tag on one line" {
    const result = dispatch(&.{"version"});
    try std.testing.expectEqual(0, result.status);
    try std.testing.expect(std.mem.startsWith(u8, result.message, "homezick v"));
    try std.testing.expectEqualStrings("homezick " ++ version ++ "\n", result.message);
    try std.testing.expectEqualStrings("homezick v0.0.0\n", versionMessage("v0.0.0"));
    try std.testing.expectEqualStrings("homezick v1.2.3-rc.1+build.2\n", versionMessage("v1.2.3-rc.1+build.2"));
}

test "version rejects flags and positional arguments with usage" {
    for ([_][]const u8{ "extra", "--help", "-v" }) |arg| {
        const result = dispatch(&.{ "version", arg });
        try std.testing.expectEqual(2, result.status);
        try std.testing.expectEqualStrings("Usage: homezick version\n", result.message);
    }
}

test "unlink and update accept one castle" {
    try std.testing.expect(dispatch(&.{ "unlink", "work" }).action == .unlink);
    try std.testing.expectEqual(2, dispatch(&.{ "unlink", "work", "extra" }).status);
    try std.testing.expect(dispatch(&.{ "update", "work" }).action == .update);
    try std.testing.expectEqual(2, dispatch(&.{ "update", "work", "extra" }).status);
}

test "add accepts an optional castle name" {
    try std.testing.expect(dispatch(&.{ "add", "repo" }).action == .add);
    try std.testing.expect(dispatch(&.{ "add", "repo", "example" }).action == .add);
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
