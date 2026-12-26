const std = @import("std");
const Dir = std.Io.Dir;

pub fn validName(name: []const u8) bool {
    const len = name.len;
    if (len == 0 or len > 255) return false;
    if (name[0] == '-') return false;
    if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) return false;
    if (std.ascii.eqlIgnoreCase(name, ".git")) return false;
    for (name) |c| {
        if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '_' and c != '-') return false;
    }
    return true;
}

fn ensureDir(io: std.Io, parent: Dir, name: []const u8) !Dir {
    parent.createDir(io, name, .fromMode(0o700)) catch |err| switch (err) {
        error.PathAlreadyExists => {},
        else => return err,
    };
    return parent.openDir(io, name, .{ .follow_symlinks = false });
}

pub const current = ".homezick";
pub const legacy = ".homesick";

pub fn ensureRepos(io: std.Io, root: Dir) !Dir {
    const store = try ensureDir(io, root, current);
    defer store.close(io);
    return ensureDir(io, store, "repos");
}

// Open each component separately. Only absence permits trying another store.
pub fn openRepos(io: std.Io, root: Dir, store: []const u8) !Dir {
    const options: Dir.OpenOptions = .{ .follow_symlinks = false, .iterate = true };
    const base = try root.openDir(io, store, options);
    defer base.close(io);
    return base.openDir(io, "repos", options);
}

pub fn storeDir(io: std.Io, root: Dir, store: []const u8) !?Dir {
    return openRepos(io, root, store) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
}

fn openCastle(io: std.Io, root: Dir, store: []const u8, name: []const u8) !Dir {
    const repos = try openRepos(io, root, store);
    defer repos.close(io);
    return repos.openDir(io, name, .{ .follow_symlinks = false, .iterate = true });
}

fn probe(io: std.Io, root: Dir, store: []const u8, name: []const u8) !?Dir {
    return openCastle(io, root, store, name) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
}

pub fn resolve(io: std.Io, root: Dir, allocator: std.mem.Allocator, home: []const u8, name: []const u8, intent: enum { read, modify }) !Dir {
    if (!validName(name)) return error.InvalidCastle;
    const preferred = try probe(io, root, current, name);
    errdefer if (preferred) |dir| dir.close(io);
    const old = try probe(io, root, legacy, name);
    errdefer if (old) |dir| dir.close(io);
    if (preferred != null and old != null) {
        const homezick = try Dir.path.join(allocator, &.{ home, ".homezick", "repos" });
        const homesick = try Dir.path.join(allocator, &.{ home, ".homesick", "repos" });
        std.debug.print("Castle exists at both {s}/{s} and {s}/{s}.\n", .{ homezick, name, homesick, name });
        allocator.free(homezick);
        allocator.free(homesick);
        if (intent != .read) return error.AmbiguousCastle;
        old.?.close(io);
        return preferred.?;
    }
    return preferred orelse old orelse error.FileNotFound;
}

pub fn requireAvailable(io: std.Io, root: Dir, home: []const u8, name: []const u8) !void {
    const dir = resolve(io, root, std.heap.page_allocator, home, name, .modify) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    dir.close(io);
    return error.PathAlreadyExists;
}

// LCOV_EXCL_START
test "castle names are single components" {
    for ([_][]const u8{
        "",   ".",      "..",        ".git", ".GIT",   "../escape", "/tmp", "a/b", "a\\b",
        "-x", "a\x00b", "two words", "a\nb", "a\x7fb", "a\x01b",
    }) |name|
        try std.testing.expect(!validName(name));
    for ([_][]const u8{
        "work", ".dotfiles", "a..b", "my-castle",    "my_dot", "V1.2.3",
        "a",    "A",         "0",    "my-castle.v2",
    }) |name|
        try std.testing.expect(validName(name));
}

test "castle name length boundary" {
    var long: [255]u8 = undefined;
    @memset(&long, 'a');
    try std.testing.expect(validName(&long));

    var tooLong: [256]u8 = undefined;
    @memset(&tooLong, 'a');
    try std.testing.expect(!validName(&tooLong));
}

test "duplicate castles prefer the new store for reads and reject writes" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try requireAvailable(io, tmp.dir, "", "work");
    try tmp.dir.createDirPath(io, ".homesick/repos/work");
    try std.testing.expectError(error.PathAlreadyExists, requireAvailable(io, tmp.dir, "", "work"));
    try tmp.dir.createDirPath(io, ".homezick/repos/work/home");
    const dir = try resolve(io, tmp.dir, std.testing.allocator, "", "work", .read);
    defer dir.close(io);
    try std.testing.expectEqual(.directory, (try dir.statFile(io, "home", .{})).kind);
    try std.testing.expectError(error.AmbiguousCastle, resolve(io, tmp.dir, std.testing.allocator, "", "work", .modify));
}
// LCOV_EXCL_STOP
