const std = @import("std");
const version = @import("build_options").version;
const usage =
    \\Usage: homesick <command>
    \\
    \\  help                        Show this summary
    \\  version                     Print the installed version
    \\
    \\Planned commands (unavailable in this stub)
    \\  clone <git-repo> [castle]   Clone a dotfiles repository
    \\  link <castle>               Link a castle into your home directory
    \\  unlink <castle>             Remove a castle's links
    \\  update <castle>             Fast-forward a clean castle from origin
    \\
;

const Command = enum { help, version, clone, link, unlink, update };
const Result = struct {
    status: u8 = 0,
    message: []const u8,
};
const invalid: Result = .{ .status = 2, .message = "Invalid arguments. Run 'homesick help' for usage.\n" };

fn versionMessage(comptime tag: []const u8) []const u8 {
    return "homesick " ++ tag ++ "\n";
}

fn dispatch(args: []const []const u8) Result {
    if (args.len == 0) return .{ .status = 2, .message = usage };
    const command = std.meta.stringToEnum(Command, args[0]) orelse
        return .{ .status = 2, .message = "Unknown command. Run 'homesick help' for usage.\n" };

    const unavailable: Result = .{ .status = 1, .message = "Castle commands are unavailable in this development stub.\n" };
    return switch (command) {
        .version => if (args.len == 1)
            .{ .message = versionMessage(version) }
        else
            .{ .status = 2, .message = "Usage: homesick version\n" },
        .help => if (args.len == 1) .{ .message = usage } else invalid,
        .clone => if (args.len == 2 or args.len == 3) unavailable else invalid,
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
test "help lists every command" {
    const help = dispatch(&.{"help"});
    try std.testing.expectEqual(0, help.status);
    inline for (@typeInfo(Command).@"enum".field_names) |name| {
        try std.testing.expect(std.mem.indexOf(u8, help.message, "  " ++ name ++ " ") != null);
    }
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
    for ([_][]const u8{ "clone", "link", "unlink", "update" }) |name| {
        try std.testing.expectEqual(1, dispatch(&.{ name, "example" }).status);
    }
    try std.testing.expectEqual(1, dispatch(&.{ "clone", "repo", "example" }).status);
}

test "missing, unknown and malformed commands return usage errors" {
    try std.testing.expectEqual(2, dispatch(&.{}).status);
    try std.testing.expectEqual(2, dispatch(&.{"pull"}).status);
    for ([_][]const u8{ "clone", "link", "unlink", "update" }) |name| {
        try std.testing.expectEqual(2, dispatch(&.{name}).status);
    }
    try std.testing.expectEqual(2, dispatch(&.{ "help", "extra" }).status);
    try std.testing.expectEqual(2, dispatch(&.{ "clone", "repo", "name", "extra" }).status);
    try std.testing.expectEqual(2, dispatch(&.{ "link", "name", "extra" }).status);
}
// LCOV_EXCL_STOP
