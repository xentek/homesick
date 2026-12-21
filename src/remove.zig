const std = @import("std");
const castle = @import("castle.zig");
const mapping = @import("mapping.zig");
const link = @import("link.zig");
const update = @import("update.zig");
const Options = @import("options.zig").Options;
const Dir = std.Io.Dir;
const Str = []const u8;
const Git = update.Git;
const eql = std.mem.eql;

const Checkout = struct {
    state: update.State,
    refs: Str,

    fn same(a: Checkout, b: Checkout) bool {
        return a.state.same(b.state) and eql(u8, a.refs, b.refs);
    }
};

fn verifyOrigin(git: Git, path: Str) !void {
    const url = try git.run(&.{ "remote", "get-url", "origin" }, error.Tracking);
    // A second repository inside the checkout would be deleted along with it.
    const local = if (std.mem.startsWith(u8, url, "file://")) url[7..] else blk: {
        const first = std.mem.indexOfAny(u8, url, ":/");
        if (first != null and url[first.?] == ':') return;
        break :blk url;
    };
    const resolved = git.dir.realPathFileAlloc(git.io, local, git.arena) catch return error.Origin;
    if (eql(u8, path, resolved) or std.mem.startsWith(u8, resolved, try std.mem.concat(git.arena, u8, &.{ path, "/" })))
        return error.UnsafeOrigin;
}

fn requireBackup(git: Git, refs: Str, live: bool) !void {
    // Compare complete ref names and object IDs. An extra branch needs a
    // matching branch on origin even when it points at the same commit.
    const source = if (live) try git.run(&.{ "ls-remote", "--refs", "origin" }, error.Origin) else refs;
    var available: std.StringHashMapUnmanaged(Str) = .empty;
    var rows = std.mem.tokenizeScalar(u8, source, '\n');
    while (rows.next()) |row| {
        const tab = std.mem.indexOfScalar(u8, row, '\t') orelse return error.Inspect;
        try available.put(git.arena, row[tab + 1 ..], row[0..tab]);
    }
    var local = std.mem.tokenizeScalar(u8, refs, '\n');
    while (local.next()) |row| {
        const tab = std.mem.indexOfScalar(u8, row, '\t') orelse return error.Inspect;
        const ref = row[tab + 1 ..];
        if (eql(u8, ref, "refs/stash")) return error.Stash;
        const heads = "refs/heads/";
        const origin = "refs/remotes/origin/";
        const target = if (std.mem.startsWith(u8, ref, heads)) blk: {
            if (live) break :blk ref;
            break :blk try std.mem.concat(git.arena, u8, &.{ origin, ref[heads.len..] });
        } else if (std.mem.startsWith(u8, ref, origin)) blk: {
            if (eql(u8, ref, "refs/remotes/origin/HEAD")) {
                // A direct ref here could hide an otherwise unverified commit.
                const head = try git.run(&.{ "symbolic-ref", "--quiet", ref }, error.LocalRef);
                if (!std.mem.startsWith(u8, head, origin)) return error.LocalRef;
                continue;
            }
            if (!live) continue;
            break :blk try std.mem.concat(git.arena, u8, &.{ heads, ref[origin.len..] });
        } else if (std.mem.startsWith(u8, ref, "refs/tags/")) ref else return error.LocalRef;
        const backed_up = available.get(target) orelse return error.LocalRef;
        if (!eql(u8, backed_up, row[0..tab])) return error.LocalRef;
    }
}

fn inspect(git: Git, path: Str, live: bool) !Checkout {
    const metadata = git.dir.openDir(git.io, ".git", .{ .follow_symlinks = false }) catch return error.NotStandalone;
    defer metadata.close(git.io);
    for ([_]Str{ "worktrees", "modules", "commondir", "shallow" }) |marker| {
        _ = metadata.statFile(git.io, marker, .{ .follow_symlinks = false }) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        return error.NotStandalone;
    }
    const state = try git.inspect();
    const branch_lock = try std.mem.concat(git.arena, u8, &.{ state.branch, ".lock" });
    for ([_]Str{ branch_lock, "packed-refs.lock", "config.lock", "refs/stash.lock" }) |marker| {
        _ = metadata.statFile(git.io, marker, .{ .follow_symlinks = false }) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        return error.InProgress;
    }
    const top = try git.run(&.{ "rev-parse", "--show-toplevel" }, error.NotRoot);
    if (!eql(u8, path, top)) return error.NotRoot;
    if ((try git.run(&.{ "ls-files", "--others", "--ignored", "--exclude-standard", "-z" }, error.Inspect)).len != 0)
        return error.Ignored;
    const index = try git.run(&.{ "ls-files", "--stage", "-z" }, error.Inspect);
    var files = std.mem.tokenizeScalar(u8, index, 0);
    while (files.next()) |file| {
        if (std.mem.startsWith(u8, file, "160000 ")) return error.NotStandalone;
    }
    const refs = try git.run(&.{ "for-each-ref", "--format=%(objectname)%09%(refname)" }, error.Inspect);
    if (refs.len == 0) return error.Inspect;
    try requireBackup(git, refs, false);
    if (live) {
        try verifyOrigin(git, path);
        try requireBackup(git, refs, true);
    }
    if ((try git.run(&.{ "fsck", "--no-reflogs", "--unreachable", "--no-progress" }, error.Inspect)).len != 0)
        return error.Unreachable;
    return .{ .state = state, .refs = refs };
}

const Owned = struct {
    path: Str,
    source: Str,
    stat: Dir.Stat,
};

fn ownedLinks(git: Git, root: Dir) ![]const Owned {
    // Git may omit an empty home/ from an otherwise valid clone.
    _ = git.dir.statFile(git.io, "home", .{ .follow_symlinks = false }) catch |err| {
        if (err == error.FileNotFound) return &.{};
        return err;
    };
    const plan = try mapping.collectRepo(git.io, git.arena, git.dir);
    var owned: std.ArrayList(Owned) = .empty;
    for (plan.paths) |path| {
        const dir = mapping.openPath(git.io, root, Dir.path.dirname(path) orelse "", false) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        defer dir.close(git.io);
        const name = Dir.path.basename(path);
        const stat = dir.statFile(git.io, name, .{ .follow_symlinks = false }) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        if (stat.kind != .sym_link) continue;
        const source = try Dir.path.join(git.arena, &.{ plan.source, path });
        if (try mapping.matches(git.io, git.arena, dir, name, source))
            try owned.append(git.arena, .{ .path = path, .source = source, .stat = stat });
    }
    return owned.items;
}

fn confirm(io: std.Io) !bool {
    try std.Io.File.stderr().writeStreamingAll(io, "Delete this local checkout and the listed links? [y/N] ");
    var buffer: [128]u8 = undefined;
    var input = std.Io.File.stdin().readerStreaming(io, &buffer);
    const line = input.interface.takeDelimiterInclusive('\n') catch return false;
    return accepted(line);
}

fn accepted(line: Str) bool {
    const answer = std.mem.trim(u8, line, " \r\n\t");
    return std.ascii.eqlIgnoreCase(answer, "yes") or std.ascii.eqlIgnoreCase(answer, "y");
}

pub fn run(init: std.process.Init, name: Str, opts: Options) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    try update.checkEnvironment(init);
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const root = try Dir.openDirAbsolute(io, home, .{});
    defer root.close(io);
    const dir = try castle.resolve(io, root, name, .modify);
    defer dir.close(io);
    const path = try dir.realPathFileAlloc(io, ".", arena);
    const original = try dir.stat(io);
    const parent = try dir.openDir(io, "..", .{});
    defer parent.close(io);
    const git: Git = .{ .io = io, .arena = arena, .dir = dir, .offline = true, .reject_warnings = true };
    const before = try inspect(git, path, !opts.dry_run);
    const links = try ownedLinks(git, root);
    var plan = std.Io.Writer.Allocating.init(arena);
    try plan.writer.print("Remove local checkout: {s}\n", .{path});
    for (links) |item| try plan.writer.print("Unlink: ~/{s}\n", .{item.path});
    if (opts.dry_run) {
        try plan.writer.writeAll("Preview only. Live origin refs cannot be verified offline.\n");
        return std.Io.File.stdout().writeStreamingAll(io, plan.written());
    }
    try std.Io.File.stderr().writeStreamingAll(io, plan.written());
    if (!try confirm(io)) return error.Cancelled;

    const current = try castle.resolve(io, root, name, .modify);
    defer current.close(io);
    if ((try current.stat(io)).inode != original.inode or !eql(u8, path, try current.realPathFileAlloc(io, ".", arena)))
        return error.Changed;
    if (!before.same(try inspect(git, path, true))) return error.Changed;
    const checked = try ownedLinks(git, root);
    if (checked.len != links.len) return error.Changed;
    for (links, checked) |a, b| {
        if (!eql(u8, a.path, b.path) or a.stat.inode != b.stat.inode or !eql(u8, a.source, b.source))
            return error.Changed;
    }

    var count: usize = 0;
    errdefer std.debug.print("Stopped after unlinking {d} of {d} links. Inspect {s} before retrying.\n", .{ count, links.len, path });
    for (links) |item| {
        const dest = try mapping.openPath(io, root, Dir.path.dirname(item.path) orelse "", false);
        defer dest.close(io);
        try link.unlinkOwned(io, arena, dest, Dir.path.basename(item.path), item.source, item.stat);
        count += 1;
    }
    // Isolate the verified directory before recursive deletion. Never delete a
    // replacement at the original name, even if it appears during cleanup.
    const saved = try link.Saved.move(io, parent, name, original);
    errdefer saved.restore(io);
    const isolated = try dir.realPathFileAlloc(io, ".", arena);
    if (!before.same(try inspect(git, isolated, false))) return error.Changed;
    const final = try parent.statFile(io, &saved.backup, .{ .follow_symlinks = false });
    if (final.kind != .directory or final.inode != original.inode) return error.Changed;
    parent.deleteTree(io, &saved.backup) catch return error.PartialDelete;
    if (!opts.quiet) std.debug.print("Removed {s} and {d} links.\n", .{ path, count });
}

pub fn diagnostic(err: anyerror) Str {
    return switch (err) {
        error.Dirty => "Uncommitted, untracked, conflicted or dirty submodule changes. Inspect git status and back up local work.\n",
        error.HiddenChanges => "Hidden index entries. Inspect git ls-files -v and back up the checkout.\n",
        error.InProgress => "Git operation or lock in progress. Check git status before retrying.\n",
        error.AmbiguousCastle => "Resolve the duplicate castle name before removing either copy.\n",
        error.PartialDelete => "Checkout deletion failed partway through. Check the remaining files before restoring from a backup.\n",
        error.Cancelled => "Removal cancelled. No changes made.\n",
        error.Changed, error.DestinationChanged => "The checkout or its links changed. Review the plan again.\n",
        error.Ignored => "Ignored files may contain local data. Check git status --ignored and back them up.\n",
        error.Stash => "Local stashes exist. Inspect git stash list and back them up first.\n",
        error.NotStandalone => "Removal requires a standalone, full clone without other worktrees or submodule metadata.\n",
        error.Unreachable => "Unreachable Git objects may contain local work. Inspect git fsck --no-reflogs and back up the checkout.\n",
        error.LocalRef => "Local branches, tags or refs do not match origin. Back up the checkout and inspect git branch -avv.\n",
        error.Origin, error.UnsafeOrigin => "Cannot verify an independent origin. Check remote access and back up the checkout.\n",
        error.Redirected => "Unset Git directory and index overrides before removal.\n",
        else => "Cannot verify safe removal. Check git status, castle paths and permissions. Back up local work first.\n",
    };
}

// LCOV_EXCL_START
test "confirmation requires an explicit yes" {
    try std.testing.expect(accepted("y\n"));
    try std.testing.expect(accepted(" YES\r\n"));
    for ([_]Str{ "", "\n", "n\n", "yes please\n" }) |input| try std.testing.expect(!accepted(input));
}
// LCOV_EXCL_STOP
