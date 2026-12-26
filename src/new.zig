const std = @import("std");
const castle = @import("castle.zig");
const mapping = @import("mapping.zig");
const Options = @import("options.zig").Options;
const Dir = std.Io.Dir;
const Str = []const u8;

fn validateShare(path: Str) !void {
    try mapping.validate(path);
    if (path[0] != '.' or !castle.validName(path)) return error.InvalidPath;
}

fn parentPath(init: std.process.Init, parent: Str) !Str {
    if (parent.len == 0) return error.InvalidParent;
    var parts = std.mem.tokenizeScalar(u8, parent, '/');
    while (parts.next()) |part| {
        if (std.mem.eql(u8, part, "..") or std.ascii.eqlIgnoreCase(part, ".git"))
            return error.InvalidParent;
    }
    const arena = init.arena.allocator();
    if (Dir.path.isAbsolute(parent)) return Dir.path.resolveAlloc(arena, &.{parent});
    return Dir.path.resolveAlloc(arena, &.{ try std.process.currentPathAlloc(init.io, arena), parent });
}

const example_name = ".homezick-example";
const example_text = "# replace this file with one or more dotfiles or directories.\n";
const private_file: Dir.CreateFileOptions = .{ .exclusive = true, .permissions = .fromMode(0o600) };

fn populate(init: std.process.Init, repo: Dir, share: ?Str) !void {
    const io = init.io;
    try repo.createDir(io, "home", .fromMode(0o700));
    const home = try repo.openDir(io, "home", .{ .follow_symlinks = false });
    defer home.close(io);
    const target = if (share) |path| blk: {
        try home.createDir(io, path, .fromMode(0o700));
        const line = try std.mem.concat(init.arena.allocator(), u8, &.{ path, "\n" });
        try repo.writeFile(io, .{ .sub_path = ".homezick_subdir", .data = line, .flags = private_file });
        break :blk try home.openDir(io, path, .{ .follow_symlinks = false });
    } else home;
    defer if (share != null) target.close(io);
    try target.writeFile(io, .{ .sub_path = example_name, .data = example_text, .flags = private_file });

    var git = std.process.spawn(io, .{
        .argv = &.{ "git", "init", "--quiet", "--template=", "." },
        .cwd = .{ .dir = repo },
    }) catch return error.GitUnavailable;
    defer git.kill(io);
    if (!(try git.wait(io)).success()) return error.InitFailed;
    const metadata = repo.openDir(io, ".git", .{ .follow_symlinks = false }) catch return error.InitFailed;
    metadata.close(io);
}

pub fn run(init: std.process.Init, name: Str, parent: ?Str, opts: Options) !void {
    if (!castle.validName(name)) return error.InvalidCastle;
    if (opts.subdir) |path| try validateShare(path);
    for ([_]Str{ "GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", "GIT_INDEX_FILE" }) |key| {
        if (init.environ_map.contains(key)) return error.Redirected;
    }
    const io = init.io;
    const arena = init.arena.allocator();
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const managed = try Dir.path.resolveAlloc(arena, &.{ home, castle.current, "repos" });
    const path = if (parent) |p| try parentPath(init, p) else managed;
    const destination = try Dir.path.join(arena, &.{ path, name });
    const internal = std.mem.eql(u8, path, managed);
    if (std.mem.eql(u8, path, try Dir.path.resolveAlloc(arena, &.{ home, castle.legacy, "repos" })))
        return error.LegacyStore;

    const root = try Dir.openDirAbsolute(io, if (internal) home else "/", .{});
    defer root.close(io);
    if (internal) try castle.requireAvailable(io, root, home, name);
    const relative = if (internal) castle.current ++ "/repos" else path;
    const parent_dir = mapping.openPath(io, root, relative, !opts.dry_run) catch |err| blk: {
        if (opts.dry_run and err == error.FileNotFound) break :blk null;
        return err;
    };
    defer if (parent_dir) |dir| dir.close(io);
    if (parent_dir) |dir| {
        if (dir.statFile(io, name, .{ .follow_symlinks = false })) |_| {
            return error.PathAlreadyExists;
        } else |err| if (err != error.FileNotFound) return err;
    }
    if (opts.dry_run) {
        const marker = try Dir.path.join(arena, &.{ destination, "home", opts.subdir orelse "", example_name });
        try Options.preview(io, arena, "Would write {s}", .{marker});
        if (opts.subdir != null) try Options.preview(io, arena, "Would write {s}/.homezick_subdir", .{destination});
        try Options.preview(io, arena, "Would initialize Git at {s}", .{destination});
        return;
    }

    const dir = parent_dir.?;
    var random: [16]u8 = undefined;
    io.random(&random);
    const temp = ".new-" ++ std.fmt.bytesToHex(random, .lower);
    try dir.createDir(io, temp, .fromMode(0o700));
    errdefer dir.deleteTree(io, temp) catch std.debug.print("Could not clean up {s}\n", .{temp});
    const stage = try dir.openDir(io, temp, .{ .follow_symlinks = false });
    defer stage.close(io);
    try populate(init, stage, opts.subdir);
    if (internal) try castle.requireAvailable(io, root, home, name);
    try dir.renamePreserve(temp, dir, name, io);
    if (!opts.quiet) std.debug.print("Created {s}\n", .{destination});
}

pub fn diagnostic(err: anyerror) Str {
    return switch (err) {
        error.InvalidHome => "Set HOME to an absolute directory.\n",
        error.InvalidCastle => "Castle name must contain only ASCII letters, digits, dots, hyphens and underscores (max 255).\n",
        error.InvalidParent => "Use a parent directory without .. or .git components.\n",
        error.InvalidPath, error.ProtectedStore => "Use one hidden directory name such as .config for --subdir.\n",
        error.Redirected => "Unset Git directory and index overrides before creating a castle.\n",
        error.LegacyStore => "Omit the parent directory to create a managed castle in ~/.homezick/repos.\n",
        error.PathAlreadyExists, error.AmbiguousCastle => "Castle destination already exists. Choose another name.\n",
        error.GitUnavailable => "Cannot start Git. Check that git is installed and on PATH.\n",
        error.InitFailed => "Git could not initialize the new castle.\n",
        else => "Cannot create castle. Check permissions, symlinks and existing destinations.\n",
    };
}

// LCOV_EXCL_START
test "shared directory must stay under home and outside metadata" {
    for ([_]Str{ "", ".", "../escape", "a//b", "/tmp", "a/.GIT", "a\\b", "x\ny" }) |path|
        try std.testing.expectError(error.InvalidPath, validateShare(path));
    try std.testing.expectError(error.ProtectedStore, validateShare(".homezick/repos"));
    try std.testing.expectError(error.InvalidPath, validateShare("config"));
    try std.testing.expectError(error.InvalidPath, validateShare(".config/app"));
    try validateShare(".config");
}
// LCOV_EXCL_STOP
