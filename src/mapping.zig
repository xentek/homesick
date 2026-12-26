//! Read-only mapping shared by link and unlink. All paths are relative to home/.
const std = @import("std");
const castle = @import("castle.zig");
const Dir = std.Io.Dir;
const Io = std.Io;
const Path = []const u8;

pub const Plan = struct {
    source: Path,
    paths: []const Path,
};

pub fn validate(path: Path) !void {
    var parts = std.mem.splitScalar(u8, path, '/');
    var first = true;
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, ".."))
            return error.InvalidPath;
        if (first and (std.ascii.eqlIgnoreCase(part, castle.current) or std.ascii.eqlIgnoreCase(part, castle.legacy)))
            return error.ProtectedStore;
        for (part) |byte| if (std.ascii.isControl(byte)) return error.InvalidPath;
        first = false;
    }
}

// Resolve each component separately. A no-follow open on a multi-component
// path would still allow earlier components to be symlinks.
pub fn openPath(io: Io, root: Dir, path: Path, create: bool) !Dir {
    var current = try root.openDir(io, ".", .{ .iterate = true });
    errdefer current.close(io);
    var parts = std.mem.tokenizeScalar(u8, path, '/');
    while (parts.next()) |part| {
        const options: Dir.OpenOptions = .{ .follow_symlinks = false, .iterate = true };
        const next = current.openDir(io, part, options) catch |err| blk: {
            if (err != error.FileNotFound or !create) return err;
            try current.createDir(io, part, .fromMode(0o700));
            break :blk try current.openDir(io, part, options);
        };
        current.close(io);
        current = next;
    }
    return current;
}

fn manifest(io: Io, arena: std.mem.Allocator, repo: Dir, name: Path) !?Path {
    const stat = repo.statFile(io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    if (stat.kind != .file) return error.InvalidSubdirFile;
    const file = try repo.openFile(io, name, .{ .follow_symlinks = false });
    defer file.close(io);
    var buf: [4096]u8 = undefined;
    var reader = file.reader(io, &buf);
    return try reader.interface.allocRemaining(arena, .unlimited);
}

fn subdirs(io: Io, arena: std.mem.Allocator, repo: Dir) !Path {
    const current = try manifest(io, arena, repo, ".homezick_subdir");
    const legacy = try manifest(io, arena, repo, ".homesick_subdir");
    if (current != null and legacy != null and !std.mem.eql(u8, current.?, legacy.?))
        return error.ConflictingManifests;
    return current orelse legacy orelse "";
}

fn lessThan(_: void, a: Path, b: Path) bool {
    return std.mem.lessThan(u8, a, b);
}

pub fn collect(io: Io, arena: std.mem.Allocator, root: Dir, home: []const u8, name: Path) !Plan {
    const repo = try castle.resolve(io, root, arena, home, name, .modify);
    defer repo.close(io);
    return collectRepo(io, arena, repo);
}

pub fn collectRepo(io: Io, arena: std.mem.Allocator, repo: Dir) !Plan {
    const home = try repo.openDir(io, "home", .{ .follow_symlinks = false });
    defer home.close(io);
    const source = try home.realPathFileAlloc(io, ".", arena);

    var dirs: std.array_hash_map.String(void) = .empty;
    var excluded: std.StringHashMapUnmanaged(void) = .empty;
    try dirs.put(arena, "", {});
    var lines = std.mem.tokenizeScalar(u8, try subdirs(io, arena, repo), '\n');
    while (lines.next()) |line| {
        const path = std.mem.trimEnd(u8, line, "\r");
        if (path.len == 0) continue;
        try validate(path);
        try dirs.put(arena, path, {});
        // A listed descendant suppresses its ancestors as links, but only
        // explicitly listed directories contribute their immediate children.
        var ancestor: ?Path = path;
        while (ancestor) |part| : (ancestor = Dir.path.dirname(part))
            try excluded.put(arena, part, {});
    }

    var paths: std.ArrayList(Path) = .empty;
    for (dirs.keys()) |path| {
        const dir = try openPath(io, home, path, false);
        defer dir.close(io);
        var it = dir.iterate();
        while (try it.next(io)) |entry| {
            const relative = try Dir.path.join(arena, &.{ path, entry.name });
            try validate(relative);
            if (!excluded.contains(relative)) try paths.append(arena, relative);
        }
    }
    std.mem.sort(Path, paths.items, {}, lessThan);
    return .{ .source = source, .paths = paths.items };
}

// Resolve the parent, leaving the final entry intact even for a dangling link.
pub fn matches(io: Io, arena: std.mem.Allocator, dir: Dir, name: Path, source: Path) !bool {
    var buffer: [Dir.max_path_bytes]u8 = undefined;
    const target = buffer[0..try dir.readLink(io, name, &buffer)];
    return matchesTarget(io, arena, dir, target, source);
}

fn matchesTarget(io: Io, arena: std.mem.Allocator, dir: Dir, target: Path, source: Path) !bool {
    if (std.mem.eql(u8, target, source)) return true;
    if (!std.mem.eql(u8, Dir.path.basename(target), Dir.path.basename(source))) return false;
    const parent = dir.realPathFileAlloc(io, Dir.path.dirname(target) orelse ".", arena) catch return false;
    return std.mem.eql(u8, parent, Dir.path.dirname(source).?);
}

pub const Owned = struct {
    target: Path,
    path: Path,
    source: Path,
    stat: Dir.Stat,
};

pub fn ownedLinks(io: Io, arena: std.mem.Allocator, root: Dir, repo: Dir) ![]const Owned {
    // Git may omit an empty home/ from an otherwise valid clone.
    _ = repo.statFile(io, "home", .{ .follow_symlinks = false }) catch |err| {
        if (err == error.FileNotFound) return &.{};
        return err;
    };
    const plan = try collectRepo(io, arena, repo);
    var owned: std.ArrayList(Owned) = .empty;
    for (plan.paths) |path| {
        const dir = openPath(io, root, Dir.path.dirname(path) orelse "", false) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        defer dir.close(io);
        const name = Dir.path.basename(path);
        const stat = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        if (stat.kind != .sym_link) continue;
        const source = try Dir.path.join(arena, &.{ plan.source, path });
        var buffer: [Dir.max_path_bytes]u8 = undefined;
        const target = buffer[0..try dir.readLink(io, name, &buffer)];
        if (try matchesTarget(io, arena, dir, target, source))
            try owned.append(arena, .{ .target = try arena.dupe(u8, target), .path = path, .source = source, .stat = stat });
    }
    return owned.items;
}

// LCOV_EXCL_START
test "shared paths cannot traverse or cover the castle store" {
    for ([_]Path{ "/tmp", "../x", "a/../b", "a/./b", "a//b", "a/", "a\x00b" }) |path|
        try std.testing.expectError(error.InvalidPath, validate(path));
    try std.testing.expectError(error.ProtectedStore, validate(".homesick/repos"));
    try std.testing.expectError(error.ProtectedStore, validate(".HOMEZICK/repos"));
    try validate(".config/tool settings");
}

test "nested shares enumerate only listed levels, once, without writing to HOME" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const base = ".homesick/repos/work/";
    try tmp.dir.createDirPath(io, base ++ "home/.config/app/settings");
    try tmp.dir.createDirPath(io, base ++ "home/.config/other");
    try tmp.dir.createDirPath(io, base ++ "home/bin");
    try tmp.dir.writeFile(io, .{ .sub_path = base ++ "home/.profile", .data = "" });
    const nested = ".config/app\n.config/app\n";
    try tmp.dir.writeFile(io, .{ .sub_path = base ++ ".homesick_subdir", .data = nested });
    const plan = try collect(io, arena.allocator(), tmp.dir, "", "work");
    try std.testing.expectEqual(3, plan.paths.len);
    for (plan.paths, [_]Path{ ".config/app/settings", ".profile", "bin" }) |actual, expected|
        try std.testing.expectEqualStrings(expected, actual);
    try tmp.dir.writeFile(io, .{ .sub_path = base ++ ".homesick_subdir", .data = nested ++ ".config\r\n" });
    const both = try collect(io, arena.allocator(), tmp.dir, "", "work");
    try std.testing.expectEqual(4, both.paths.len);
    try std.testing.expectEqualStrings(".config/other", both.paths[1]);
    try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io, ".config", .{}));
}

test "an empty manifest is distinct from an absent manifest" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try tmp.dir.writeFile(io, .{ .sub_path = ".homesick_subdir", .data = ".config" });
    try std.testing.expectEqualStrings(".config", try subdirs(io, arena.allocator(), tmp.dir));
    try tmp.dir.writeFile(io, .{ .sub_path = ".homezick_subdir", .data = "" });
    try std.testing.expectError(error.ConflictingManifests, subdirs(io, arena.allocator(), tmp.dir));
}
// LCOV_EXCL_STOP
