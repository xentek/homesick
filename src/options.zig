const std = @import("std");
const help = @import("help.zig");
const Str = []const u8;

pub const Options = struct {
    subdir: ?Str = null,
    quiet: bool = false,
    dry_run: bool = false,
    force: bool = false,
    skip: bool = false,
    conflict_option: bool = false,

    pub fn preview(io: std.Io, arena: std.mem.Allocator, comptime format: Str, args: anytype) !void {
        try std.Io.File.stdout().writeStreamingAll(io, try std.fmt.allocPrint(arena, format ++ "\n", args));
    }
};

pub const Parsed = struct {
    options: Options = .{},
    // The longest supported invocation has a command and two operands.
    positional: [3]Str = undefined,
    count: usize = 0,
    problem: ?Str = null,
    version_flag: bool = false,
};

fn is(arg: Str, short: Str, long: Str) bool {
    return std.mem.eql(u8, arg, short) or std.mem.eql(u8, arg, long);
}

pub fn parse(args: []const Str) Parsed {
    var parsed: Parsed = .{};
    const opts = &parsed.options;
    var literal = false;
    for (args) |arg| {
        if (literal or !std.mem.startsWith(u8, arg, "-")) {
            // Ruby flags and operands after an unsupported command are opaque.
            if (parsed.count == 0) {
                if (help.guidance(arg)) |message| return .{ .problem = message };
            }
            if (parsed.count == parsed.positional.len) return .{ .problem = "Too many arguments. Run 'homezick help'.\n" };
            parsed.positional[parsed.count] = arg;
            parsed.count += 1;
        } else if (std.mem.eql(u8, arg, "--")) {
            literal = true;
        } else if (std.mem.eql(u8, arg, "--subdir") or std.mem.startsWith(u8, arg, "--subdir=")) {
            if (opts.subdir != null) return .{ .problem = "Use --subdir only once.\n" };
            const path = if (arg.len == "--subdir".len) ".config" else arg["--subdir=".len..];
            if (path.len == 0) return .{ .problem = "Supply a relative directory after --subdir=.\n" };
            opts.subdir = path;
        } else if (is(arg, "-q", "--quiet")) {
            opts.quiet = true;
        } else if (is(arg, "-d", "--dry-run")) {
            opts.dry_run = true;
        } else if (is(arg, "-f", "--force")) {
            opts.conflict_option = true;
            opts.force = true;
        } else if (is(arg, "-s", "--skip") or std.mem.eql(u8, arg, "--no-skip")) {
            opts.conflict_option = true;
            opts.skip = !std.mem.eql(u8, arg, "--no-skip");
        } else if (is(arg, "-v", "--version") and args.len == 1) {
            parsed.version_flag = true;
        } else if (is(arg, "-p", "--pretend")) {
            return .{ .problem = "Pretend was removed. Use -d or --dry-run instead.\n" ++
                "See https://xentek.github.io/homezick/commands/unsupported/ for details.\n" };
        } else {
            inline for (.{ "--no-pretend", "--skip-pretend", "--skip-skip", "--skip-quiet" }) |flag| {
                if (std.mem.eql(u8, arg, flag))
                    return .{ .problem = flag ++ " was deprecated and removed from Homezick.\n" ++
                        "See https://xentek.github.io/homezick/commands/unsupported/ for details.\n" };
            }
            if (parsed.count != 0) {
                if (help.lookup(parsed.positional[0])) |topic| return .{ .problem = topic.usage };
            }
            return .{ .problem = "Unknown or misplaced flag. Run 'homezick help'.\n" };
        }
    }
    if (opts.force and opts.skip) return .{ .problem = "Cannot combine --force and --skip.\n" };
    return parsed;
}

// LCOV_EXCL_START
test "flags preserve operands and resolve skip in command line order" {
    const result = parse(&.{ "-q", "link", "-s", "work", "--no-skip", "-d" });
    try std.testing.expect(result.problem == null);
    try std.testing.expect(result.options.quiet and result.options.dry_run and !result.options.skip);
    try std.testing.expectEqualStrings("work", result.positional[1]);
    try std.testing.expect(parse(&.{ "link", "--no-skip", "-s" }).options.skip);
    try std.testing.expect(parse(&.{ "-f", "link", "--skip" }).problem != null);
    try std.testing.expect(parse(&.{ "-s", "--force", "--no-skip" }).problem == null);
    try std.testing.expectEqualStrings("-s", parse(&.{ "link", "--", "-s" }).positional[1]);
}
// LCOV_EXCL_STOP
