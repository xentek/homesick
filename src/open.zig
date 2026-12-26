const std = @import("std");
const castle = @import("castle.zig");
const Options = @import("options.zig").Options;
const Dir = std.Io.Dir;

fn exitStatus(term: std.process.Child.Term) u8 {
    return switch (term) {
        .exited => |code| code,
        .signal => |sig| 128 + @as(u8, @intCast(@backingInt(sig))),
        else => 1,
    };
}

pub fn run(init: std.process.Init, name: []const u8, opts: Options) !u8 {
    const io = init.io;
    const arena = init.arena.allocator();
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const root = try Dir.openDirAbsolute(io, home, .{});
    defer root.close(io);
    const dir = try castle.resolve(io, root, arena, home, name, .read);
    defer dir.close(io);

    // Never resolve a relative shell executable from inside the checkout.
    const shell = init.environ_map.get("SHELL") orelse return error.InvalidShell;
    if (!Dir.path.isAbsolute(shell)) return error.InvalidShell;
    const stat = Dir.cwd().statFile(io, shell, .{}) catch return error.InvalidShell;
    if (stat.kind != .file) return error.InvalidShell;
    Dir.accessAbsolute(io, shell, .{ .execute = true }) catch return error.InvalidShell;

    if (opts.dry_run) {
        const path = try dir.realPathFileAlloc(io, ".", arena);
        try Options.preview(io, arena, "Would start {s} -i in {s}", .{ shell, path });
        return 0;
    }
    if (!opts.quiet) try std.Io.File.stderr().writeStreamingAll(io, "Opening an interactive shell. Type exit to return to your previous shell.\n");
    var child = std.process.spawn(io, .{
        .argv = &.{ shell, "-i" },
        .cwd = .{ .dir = dir },
    }) catch return error.InvalidShell;
    defer child.kill(io);
    return exitStatus(try child.wait(io));
}

pub fn diagnostic(err: anyerror) []const u8 {
    return switch (err) {
        error.InvalidHome => "Set HOME to an absolute home directory.\n",
        error.InvalidCastle => "Invalid castle name. Use one directory name.\n",
        error.FileNotFound => "Castle not found in either store.\n",
        error.InvalidShell => "Cannot start shell. Set SHELL to the absolute path of an executable shell without arguments.\n",
        else => "Cannot open the castle. Check permissions and symlinks in both stores.\n",
    };
}

// LCOV_EXCL_START
test "open forwards normal and signal exit statuses" {
    try std.testing.expectEqual(0, exitStatus(.{ .exited = 0 }));
    try std.testing.expectEqual(37, exitStatus(.{ .exited = 37 }));
    try std.testing.expectEqual(130, exitStatus(.{ .signal = .INT }));
}
// LCOV_EXCL_STOP
