const std = @import("std");
const version = @import("build_options").version;
const add = @import("add.zig");
const scaffold = @import("new.zig");
const open = @import("open.zig");
const list = @import("list.zig");
const link = @import("link.zig");
const migrate = @import("migrate.zig");
const remove = @import("remove.zig");
const update = @import("update.zig");
const doctor = @import("doctor.zig");
const help = @import("help.zig");
const options = @import("options.zig");

const Result = struct {
    status: u8 = 0,
    message: []const u8 = "",
    action: enum { print, add, new, list, open, link, unlink, remove, update, migrate, doctor } = .print,
};

fn versionMessage(comptime tag: []const u8) []const u8 {
    return "homezick " ++ tag ++ "\n";
}

fn dispatch(raw: []const []const u8) Result {
    return dispatchParsed(options.parse(raw));
}

fn dispatchParsed(parsed: options.Parsed) Result {
    if (parsed.problem) |message| return .{ .status = 2, .message = message };
    if (parsed.version_flag) return .{ .message = versionMessage(version) };
    const args = parsed.positional[0..parsed.count];
    const opts = parsed.options;
    if (args.len == 0) return .{ .status = 2, .message = help.overview };
    const topic = help.lookup(args[0]) orelse
        return .{ .status = 2, .message = "Unknown command. Run 'homezick help' for usage.\n" };
    const invalid: Result = .{ .status = 2, .message = topic.usage };
    if (opts.subdir != null and topic.command != .new)
        return .{ .status = 2, .message = "--subdir is only supported by new.\n" };
    if (opts.conflict_option and topic.command != .link)
        return .{ .status = 2, .message = "--force, --skip and --no-skip are only supported by link.\n" };
    if (opts.dry_run and (topic.command == .version or topic.command == .help or topic.command == .list or topic.command == .doctor)) return invalid;
    return switch (topic.command) {
        .version => if (args.len == 1) .{ .message = versionMessage(version) } else invalid,
        .help => switch (args.len) {
            1 => .{ .message = help.overview },
            2 => if (help.lookup(args[1])) |item|
                .{ .message = item.detail }
            else if (help.guidance(args[1])) |message|
                .{ .message = message }
            else
                .{ .status = 2, .message = "Unknown help topic. Run 'homezick help' to list commands.\n" },
            else => invalid,
        },
        .add => if (args.len == 2 or args.len == 3) .{ .action = .add } else invalid,
        .new => if (args.len == 2 or args.len == 3) .{ .action = .new } else invalid,
        .list => if (args.len <= 2) .{ .action = .list } else invalid,
        .open => if (args.len == 2) .{ .action = .open } else invalid,
        .link => if (args.len == 2) .{ .action = .link } else invalid,
        .unlink => if (args.len == 2) .{ .action = .unlink } else invalid,
        .doctor => if (args.len == 1) .{ .action = .doctor } else invalid,
        .migrate => if (args.len == 1) .{ .action = .migrate } else invalid,
        .remove => if (args.len == 2) .{ .action = .remove } else invalid,
        .update => if (args.len == 2) .{ .action = .update } else invalid,
    };
}

pub fn main(init: std.process.Init) !u8 {
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    const parsed = options.parse(argv[1..]);
    const args = parsed.positional[0..parsed.count];
    const opts = parsed.options;
    if (parsed.version_flag) std.debug.print("{s} is deprecated and may be removed. Use 'homezick version'.\n", .{argv[1]});
    var result = dispatchParsed(parsed);
    switch (result.action) {
        .print => {},
        .doctor => return doctor.run(init) catch {
            try std.Io.File.stderr().writeStreamingAll(init.io, "Could not complete doctor diagnostics.\n");
            return 1;
        },
        .new => scaffold.run(init, args[1], if (args.len == 3) args[2] else null, opts) catch |err| {
            result = .{ .status = 1, .message = scaffold.diagnostic(err) };
        },
        .open => return open.run(init, args[1], opts) catch |err| {
            try std.Io.File.stderr().writeStreamingAll(init.io, open.diagnostic(err));
            return 1;
        },
        .list => {
            result.message = list.run(init, if (args.len == 2) args[1] else null) catch |err| {
                try std.Io.File.stderr().writeStreamingAll(init.io, list.diagnostic(err));
                return 1;
            };
        },
        .add => add.run(init, args[1], if (args.len == 3) args[2] else null, opts) catch |err| {
            result = .{ .status = 1, .message = add.diagnostic(err) };
        },
        .migrate => migrate.run(init, opts) catch |err| {
            result = .{ .status = 1, .message = migrate.diagnostic(err) };
        },
        .remove => remove.run(init, args[1], opts) catch |err| {
            result = .{ .status = 1, .message = remove.diagnostic(err) };
        },
        .update => {
            result.message = update.run(init, args[1], opts.dry_run) catch |err| {
                std.debug.print("Cannot update {s}: {s}. Inspect the castle with git status.\n", .{ args[1], update.diagnostic(err) });
                return 1;
            };
        },
        .link, .unlink => link.run(init, args[1], if (result.action == .link) .link else .unlink, opts) catch |err| {
            result = .{ .status = 1, .message = link.diagnostic(err) };
        },
    }
    if (result.action == .update and opts.quiet and !opts.dry_run) return 0;
    const output: std.Io.File = if (result.status == 0) .stdout() else .stderr();
    try output.writeStreamingAll(init.io, result.message);
    return result.status;
}

// LCOV_EXCL_START
test {
    _ = doctor;
    _ = migrate;
    _ = remove;
    _ = update;
    _ = scaffold;
    _ = open;
    _ = list;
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
    try std.testing.expectEqual(12, std.mem.count(u8, result.message, "\n  "));
    try std.testing.expectEqual(0, std.mem.count(u8, result.message, "[planned]"));
    try std.testing.expectEqual(1, std.mem.count(u8, result.message, "(alias clone)"));
    try std.testing.expectEqual(1, std.mem.count(u8, result.message, "(alias pull)"));
}

test "every topic explains usage, flags and an example" {
    inline for (@typeInfo(help.Command).@"enum".field_names) |name| {
        const result = dispatch(&.{ "help", name });
        try std.testing.expectEqual(0, result.status);
        try std.testing.expect(std.mem.startsWith(u8, result.message, "Usage: homezick " ++ name));
        try std.testing.expect(std.mem.indexOf(u8, result.message, "Flags:") != null);
        try std.testing.expect(std.mem.indexOf(u8, result.message, "Example: homezick " ++ name) != null);
    }
}

fn expectSameResult(expected: Result, actual: Result) !void {
    try std.testing.expectEqual(expected.action, actual.action);
    try std.testing.expectEqual(expected.status, actual.status);
    try std.testing.expectEqualStrings(expected.message, actual.message);
}

test "aliases share help, usage errors and dispatch with primary commands" {
    for ([_][]const u8{ "add", "update", "list", "open", "new", "remove", "remove" }, [_][]const u8{ "clone", "pull", "show_path", "cd", "generate", "destroy", "rm" }) |name, alias| {
        try expectSameResult(dispatch(&.{ "help", name }), dispatch(&.{ "help", alias }));
        try expectSameResult(dispatch(&.{name}), dispatch(&.{alias}));
        try expectSameResult(dispatch(&.{ name, "repo" }), dispatch(&.{ alias, "repo" }));
        try expectSameResult(dispatch(&.{ name, "repo", "work" }), dispatch(&.{ alias, "repo", "work" }));
        try expectSameResult(dispatch(&.{ name, "repo", "work", "extra" }), dispatch(&.{ alias, "repo", "work", "extra" }));
    }
}

test "unsupported Ruby commands only print their own guidance" {
    const names = [_][]const u8{ "push", "commit", "track", "diff", "status" };
    const examples = [_][]const u8{ "git push", "git commit", "git add -- home/.vimrc", "git diff", "git status" };
    for (names, examples) |name, example| {
        const result = dispatch(&.{name});
        try std.testing.expectEqual(2, result.status);
        try std.testing.expect(result.action == .print);
        const first = std.mem.indexOf(u8, result.message, "homezick open <castle>").?;
        try std.testing.expect(first < std.mem.indexOf(u8, result.message, example).?);
        try expectSameResult(result, dispatch(&.{ "-q", name, "missing", "-m", "ignored", "more" }));
        const topic = dispatch(&.{ "help", name });
        try std.testing.expectEqual(0, topic.status);
        try std.testing.expectEqualStrings(result.message, topic.message);
        try std.testing.expect(dispatch(&.{ "list", name }).action == .list);
    }
}

test "disabled commands ignore arguments and explain each execution risk" {
    for ([_][]const u8{ "exec", "exec_all", "rc" }, [_][]const u8{ "one castle", "all castles", ".homesickrc" }) |name, reason| {
        const result = dispatch(&.{name});
        try std.testing.expectEqual(2, result.status);
        try std.testing.expect(result.action == .print);
        try std.testing.expect(std.mem.indexOf(u8, result.message, reason) != null);
        try expectSameResult(result, dispatch(&.{ "--force", name, "work", "--", "private" }));
        try expectSameResult(result, dispatch(&.{ name, "--dry-run", "private" }));
        const topic = dispatch(&.{ "help", name });
        try std.testing.expectEqual(0, topic.status);
        try std.testing.expectEqualStrings(result.message, topic.message);
    }
}

test "help rejects unknown topics and excess arguments" {
    const unknown = dispatch(&.{ "help", "unknown" });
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
    for ([_][]const u8{ "add", "new", "open", "link", "unlink", "remove", "update" }) |name| {
        try std.testing.expectEqual(2, dispatch(&.{name}).status);
    }
    try std.testing.expectEqual(2, dispatch(&.{ "add", "repo", "name", "extra" }).status);
    try std.testing.expectEqual(2, dispatch(&.{ "link", "name", "extra" }).status);
}
// LCOV_EXCL_STOP
