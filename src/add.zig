const std = @import("std");
const Options = @import("options.zig").Options;
const castle = @import("castle.zig");
const Dir = std.Io.Dir;

// Git treats a colon before the first slash as remote syntax, including SCP URLs.
fn localRelative(repo: []const u8) bool {
    if (Dir.path.isAbsolute(repo)) return false;
    const first = std.mem.indexOfAny(u8, repo, ":/") orelse return true;
    return repo[first] != ':';
}

fn sourcePath(io: std.Io, arena: std.mem.Allocator, repo: []const u8) ![]const u8 {
    const relative = localRelative(repo);
    if (!relative and !Dir.path.isAbsolute(repo)) return repo;
    // A literal "." would tell Git to populate the staging directory itself.
    const base = Dir.path.basename(repo);
    if (std.mem.eql(u8, base, ".") or std.mem.eql(u8, base, ".."))
        return Dir.cwd().realPathFileAlloc(io, repo, arena) catch return error.InvalidRepository;
    if (!relative) return repo;
    return Dir.path.join(arena, &.{ try std.process.currentPathAlloc(io, arena), repo });
}

fn cloneArgs(buf: *[6][]const u8, quiet: bool, repo: []const u8, name: ?[]const u8) []const []const u8 {
    if (quiet) {
        buf.* = .{ "git", "clone", "--quiet", "--", repo, name orelse "" };
        return buf[0..if (name == null) 5 else 6];
    }
    buf.* = .{ "git", "clone", "--", repo, name orelse "", undefined };
    return buf[0..if (name == null) 4 else 5];
}

pub fn run(init: std.process.Init, repo: []const u8, name: ?[]const u8, opts: Options) !void {
    if (repo.len == 0 or repo[0] == '-') return error.InvalidRepository;
    if (name) |n| if (!castle.validName(n)) return error.InvalidCastle;
    const io = init.io;
    const arena = init.arena.allocator();
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    const source = try sourcePath(io, arena, repo);

    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const root = try Dir.openDirAbsolute(io, home, .{});
    defer root.close(io);
    if (name) |n| try castle.requireAvailable(io, root, home, n);
    if (opts.dry_run) {
        const homezick = try Dir.path.join(arena, &.{ home, ".homezick", "repos" });
        if (name) |n| {
            const path = try Dir.path.join(arena, &.{ homezick, n });
            return Options.preview(io, arena, "Would clone into {s}. Repository access is unverified offline.", .{path});
        }
        return Options.preview(io, arena, "Would clone under {s}. Git chooses the name during cloning, so access and collisions are unverified offline.", .{homezick});
    }
    const repos = try castle.ensureRepos(io, root);
    defer repos.close(io);

    // Let Git derive the destination in an empty, private directory. Only move
    // the result into the store if nothing (even a symlink) occupies its name.
    var random: [16]u8 = undefined;
    io.random(&random);
    const temp = ".clone-" ++ std.fmt.bytesToHex(random, .lower);
    try repos.createDir(io, temp, .fromMode(0o700));
    defer repos.deleteTree(io, temp) catch std.debug.print("Could not clean up {s}\n", .{temp});
    const stage = try repos.openDir(io, temp, .{ .iterate = true, .follow_symlinks = false });
    defer stage.close(io);

    var args: [6][]const u8 = undefined;
    var git = std.process.spawn(io, .{
        .argv = cloneArgs(&args, opts.quiet, source, name),
        .cwd = .{ .dir = stage },
    }) catch return error.GitUnavailable;
    defer git.kill(io);
    if (!(try git.wait(io)).success()) return error.CloneFailed;

    var iter = stage.iterate();
    const entry = try iter.next(io) orelse return error.CloneFailed;
    if (entry.kind != .directory or !castle.validName(entry.name)) return error.InvalidCastle;
    const dest = try arena.dupe(u8, entry.name);
    if (try iter.next(io) != null) return error.CloneFailed;
    try castle.requireAvailable(io, root, home, dest);
    try stage.renamePreserve(dest, repos, dest, io);
}

pub fn diagnostic(err: anyerror) []const u8 {
    return switch (err) {
        error.InvalidHome => "Set HOME to an absolute home directory.\n",
        error.InvalidRepository => "Supply a Git repository URL or local path.\n",
        error.InvalidCastle => "Castle name must contain only ASCII letters, digits, dots, hyphens and underscores (max 255).\n",
        error.GitUnavailable => "Cannot start Git. Check that git is installed and on PATH.\n",
        error.CloneFailed => "Git clone failed. Check the repository and your access.\n",
        error.AmbiguousCastle, error.PathAlreadyExists => "Castle destination already exists. Choose another name.\n",
        else => "Cannot store the castle. Check HOME, permissions and symlinks.\n",
    };
}

// LCOV_EXCL_START
test "local paths are relative to the caller and remote URLs pass through" {
    for ([_][]const u8{ "dots", "../my repo.git/", "./repo:local" }) |repo|
        try std.testing.expect(localRelative(repo));
    for ([_][]const u8{ "/tmp/dots", "git@host:repo.git", "https://host/repo", "file:///tmp/dots" }) |repo|
        try std.testing.expect(!localRelative(repo));
}

test "clone arguments preserve spaces and delimit options" {
    var buf: [6][]const u8 = undefined;
    const implicit = cloneArgs(&buf, false, "/my repo", null);
    try std.testing.expectEqual(4, implicit.len);
    try std.testing.expectEqualStrings("/my repo", implicit[3]);
    const args = cloneArgs(&buf, false, "/my repo", "my castle");
    for (args, [_][]const u8{ "git", "clone", "--", "/my repo", "my castle" }) |actual, expected|
        try std.testing.expectEqualStrings(expected, actual);
}
// LCOV_EXCL_STOP
