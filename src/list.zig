const std = @import("std");
const castle = @import("castle.zig");
const Dir = std.Io.Dir;
const Str = []const u8;
const Allocator = std.mem.Allocator;

const Migration = enum {
    current,
    legacy,
    collision,
    manifests,
    git_file,
    unsafe,

    fn label(self: Migration, color: bool) Str {
        return switch (self) {
            .current => "current",
            .legacy => if (color) "\x1b[33mlegacy (can migrate)\x1b[0m" else "legacy (can migrate)",
            .collision => "blocked (name collision)",
            .manifests => "blocked (manifest collision)",
            .git_file => "blocked (external Git directory)",
            .unsafe => "blocked (unsafe metadata)",
        };
    }
};

const Entry = struct {
    name: Str,
    path: Str,
    remote: Str,
    legacy: bool,
    migration: Migration,

    fn lessThan(_: void, a: Entry, b: Entry) bool {
        return switch (std.mem.order(u8, a.name, b.name)) {
            .lt => true,
            .gt => false,
            .eq => !a.legacy and b.legacy,
        };
    }
};

// Keep terminal control characters out of the tab-separated overview.
fn printable(arena: Allocator, value: Str) !Str {
    for (value) |byte| if (std.ascii.isControl(byte))
        return std.fmt.allocPrint(arena, "{f}", .{std.zig.fmtString(value)});
    return value;
}

fn redact(arena: Allocator, url: Str) !Str {
    const end = std.mem.indexOfAny(u8, url, "?#") orelse url.len;
    const base = url[0..end];
    const start = if (std.mem.indexOf(u8, base, "://")) |i| i + 3 else 0;
    const authority = base[start .. std.mem.indexOfScalarPos(u8, base, start, '/') orelse base.len];
    if (std.mem.lastIndexOfScalar(u8, authority, '@')) |at|
        return std.mem.concat(arena, u8, &.{ base[0..start], base[start + at + 1 ..] });
    return base;
}

fn selectRemote(config: Str) ?Str {
    var first: ?Str = null;
    var records = std.mem.tokenizeScalar(u8, config, 0);
    while (records.next()) |record| {
        const split = std.mem.indexOfScalar(u8, record, '\n') orelse continue;
        const url = record[split + 1 ..];
        if (url.len == 0) continue;
        if (std.mem.eql(u8, record[0..split], "remote.origin.url")) return url;
        if (first == null) first = url;
    }
    return first;
}

fn remote(io: std.Io, arena: Allocator, dir: Dir) !Str {
    // Pin Git to this checkout so a parent repository cannot supply the URL.
    const result = std.process.run(arena, io, .{
        .argv = &.{ "git", "--git-dir=.git", "config", "--local", "--null", "--get-regexp", "^remote\\..*\\.url$" },
        .cwd = .{ .dir = dir },
    }) catch return "(unavailable)";
    if (result.term == .exited and result.term.exited == 1) return "(none)";
    if (!result.term.success()) return "(unavailable)";
    const url = selectRemote(result.stdout) orelse return "(none)";
    return redact(arena, url);
}

fn kind(io: std.Io, dir: Dir, name: Str) !?std.Io.File.Kind {
    const stat = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| {
        if (err == error.FileNotFound) return null;
        return err;
    };
    return stat.kind;
}

fn migrationStatus(io: std.Io, dir: Dir, git: ?std.Io.File.Kind, legacy: bool, collision: bool) !Migration {
    if (collision) return .collision;
    const old = try kind(io, dir, ".homesick_subdir");
    const new = try kind(io, dir, ".homezick_subdir");
    if (old != null and new != null) return .manifests;
    if ((old != null and old != .file) or (new != null and new != .file)) return .unsafe;
    if (git == .file) return .git_file;
    if (git != null and git != .directory) return .unsafe;
    return if (legacy or old != null) .legacy else .current;
}

fn collect(io: std.Io, arena: Allocator, entries: *std.ArrayList(Entry), repos: Dir, other: ?Dir, legacy: bool) !void {
    var iter = repos.iterate();
    while (try iter.next(io)) |entry| {
        if (!castle.validName(entry.name) or entry.kind != .directory) continue;
        const name = try arena.dupe(u8, entry.name);
        const dir = try repos.openDir(io, name, .{ .follow_symlinks = false, .iterate = true });
        defer dir.close(io);
        const git = try kind(io, dir, ".git");
        const collision = if (other) |store| try kind(io, store, name) != null else false;
        try entries.append(arena, .{
            .name = name,
            .path = try dir.realPathFileAlloc(io, ".", arena),
            .remote = switch (git orelse .unknown) {
                .directory, .file => try remote(io, arena, dir),
                else => if (git == null) "(none)" else "(unavailable)",
            },
            .legacy = legacy,
            .migration = try migrationStatus(io, dir, git, legacy, collision),
        });
    }
}

fn storeDir(io: std.Io, root: Dir, store: Str) !?Dir {
    return castle.openRepos(io, root, store) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
}

pub fn run(init: std.process.Init, name: ?Str) !Str {
    const io = init.io;
    const arena = init.arena.allocator();
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const root = try Dir.openDirAbsolute(io, home, .{});
    defer root.close(io);
    if (name) |n| {
        const dir = try castle.resolve(io, root, n, .read);
        defer dir.close(io);
        return std.fmt.allocPrint(arena, "{s}\n", .{try dir.realPathFileAlloc(io, ".", arena)});
    }

    const current = try storeDir(io, root, castle.current);
    defer if (current) |dir| dir.close(io);
    const legacy = try storeDir(io, root, castle.legacy);
    defer if (legacy) |dir| dir.close(io);
    var entries: std.ArrayList(Entry) = .empty;
    if (current) |dir| try collect(io, arena, &entries, dir, legacy, false);
    if (legacy) |dir| try collect(io, arena, &entries, dir, current, true);
    if (entries.items.len == 0) return "No castles found.\n";
    std.mem.sort(Entry, entries.items, {}, Entry.lessThan);
    const color = !init.environ_map.contains("NO_COLOR") and try std.Io.File.stdout().isTty(io);
    var output = std.Io.Writer.Allocating.init(arena);
    try output.writer.writeAll("NAME\tREMOTE\tPATH\tMIGRATION\n");
    for (entries.items) |entry| {
        try output.writer.print("{s}\t{s}\t{s}\t{s}\n", .{
            try printable(arena, entry.name), try printable(arena, entry.remote), try printable(arena, entry.path), entry.migration.label(color),
        });
    }
    return output.written();
}

pub fn diagnostic(err: anyerror) Str {
    return switch (err) {
        error.InvalidHome => "Set HOME to an absolute directory.\n",
        error.InvalidCastle => "Invalid castle name. Use one directory name.\n",
        error.FileNotFound => "Castle not found in either store.\n",
        else => "Cannot list castles. Check permissions and symlinks in both stores.\n",
    };
}

// LCOV_EXCL_START
test "remote selection prefers origin and strips URL credentials and parameters" {
    const config = "remote.backup.url\nlocal\x00remote.origin.url\nhttps://user:secret@example.org/repo?token=secret#part\x00";
    const cleaned = try redact(std.testing.allocator, selectRemote(config).?);
    defer std.testing.allocator.free(cleaned);
    try std.testing.expectEqualStrings("https://example.org/repo", cleaned);
    try std.testing.expectEqualStrings("local", selectRemote("remote.backup.url\nlocal\x00").?);
    try std.testing.expect(selectRemote("") == null);
}
// LCOV_EXCL_STOP
