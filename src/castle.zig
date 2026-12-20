const std = @import("std");
const Dir = std.Io.Dir;

pub fn validName(name: []const u8) bool {
    return name.len != 0 and name[0] != '-' and
        !std.mem.eql(u8, name, ".") and !std.mem.eql(u8, name, "..") and
        !std.ascii.eqlIgnoreCase(name, ".git") and
        std.mem.indexOfAny(u8, name, "/\\\x00") == null;
}

fn ensureDir(io: std.Io, parent: Dir, name: []const u8) !Dir {
    parent.createDir(io, name, .fromMode(0o700)) catch |err| switch (err) {
        error.PathAlreadyExists => {},
        else => return err,
    };
    return parent.openDir(io, name, .{ .follow_symlinks = false });
}

pub fn ensureRepos(io: std.Io, home: []const u8) !Dir {
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const root = try Dir.openDirAbsolute(io, home, .{});
    defer root.close(io);
    const store = try ensureDir(io, root, ".homesick");
    defer store.close(io);
    return ensureDir(io, store, "repos");
}

// LCOV_EXCL_START
test "castle names are single components" {
    for ([_][]const u8{ "", ".", "..", ".git", ".GIT", "../escape", "/tmp", "a/b", "a\\b", "-x", "a\x00b" }) |name|
        try std.testing.expect(!validName(name));
    for ([_][]const u8{ "work", "two words", ".dotfiles", "a..b" }) |name|
        try std.testing.expect(validName(name));
}
// LCOV_EXCL_STOP
