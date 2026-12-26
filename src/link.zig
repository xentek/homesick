const std = @import("std");
const Options = @import("options.zig").Options;
const mapping = @import("mapping.zig");
const Io = std.Io;
const Dir = Io.Dir;
const Path = []const u8;
pub const Mode = enum { link, unlink };

fn confirm(input: *Io.Reader) !bool {
    const line = input.takeDelimiterInclusive('\n') catch return error.NoConfirmation;
    const reply = std.mem.trim(u8, line, " \t\r\n");
    if (std.ascii.eqlIgnoreCase(reply, "q") or std.ascii.eqlIgnoreCase(reply, "quit"))
        return error.Aborted;
    return std.ascii.eqlIgnoreCase(reply, "y") or std.ascii.eqlIgnoreCase(reply, "yes");
}

// Move the inspected entry aside and recheck its identity before removing it.
// A concurrent replacement must survive, even if it appeared after statFile.
pub const Saved = struct {
    dir: Dir,
    name: Path,
    backup: [prefix.len + 32]u8,

    const prefix = ".homesick-replace-";

    pub fn move(io: Io, dir: Dir, name: Path, original: Dir.Stat) !Saved {
        var random: [16]u8 = undefined;
        io.random(&random);
        const saved: Saved = .{ .dir = dir, .name = name, .backup = (prefix ++ std.fmt.bytesToHex(random, .lower)).* };
        try dir.renamePreserve(name, dir, &saved.backup, io);
        errdefer saved.restore(io);
        const moved = try dir.statFile(io, &saved.backup, .{ .follow_symlinks = false });
        if (moved.inode != original.inode or moved.kind != original.kind)
            return error.DestinationChanged;
        return saved;
    }

    pub fn restore(self: *const Saved, io: Io) void {
        self.dir.renamePreserve(&self.backup, self.dir, self.name, io) catch
            std.debug.print("Could not restore {s}. Original saved as {s}\n", .{ self.name, self.backup });
    }
};

fn replace(io: Io, dir: Dir, name: Path, source: Path, original: Dir.Stat) !void {
    const saved = try Saved.move(io, dir, name, original);
    const backup = &saved.backup;
    {
        errdefer saved.restore(io);
        try dir.symLink(io, source, name, .{});
    }
    errdefer std.debug.print("Could not finish removing {s}\n", .{backup});
    if (original.kind == .directory) {
        try dir.deleteTree(io, backup);
    } else {
        try dir.deleteFile(io, backup);
    }
}

fn removeLink(io: Io, arena: std.mem.Allocator, dir: Dir, path: Path, source: Path, existing: ?Dir.Stat, opts: Options) !void {
    const stat = existing orelse return missing(io, arena, path, opts);
    const name = Dir.path.basename(path);
    if (stat.kind != .sym_link) {
        if (opts.dry_run) return Options.preview(io, arena, "Would skip ~/{s} (not a symlink)", .{path});
        std.debug.print("Skipped ~/{s} (not a symlink)\n", .{path});
        return;
    }
    if (!try mapping.matches(io, arena, dir, name, source)) {
        if (opts.dry_run) return Options.preview(io, arena, "Would skip ~/{s} (target does not match this castle)", .{path});
        std.debug.print("Skipped ~/{s} (target does not match this castle)\n", .{path});
        return;
    }
    if (opts.dry_run) return Options.preview(io, arena, "Would unlink ~/{s}", .{path});
    try unlinkOwned(io, arena, dir, name, source, stat);
    if (!opts.quiet) std.debug.print("Unlinked ~/{s}\n", .{path});
}

pub fn unlinkOwned(io: Io, arena: std.mem.Allocator, dir: Dir, name: Path, source: Path, stat: Dir.Stat) !void {
    const saved = try Saved.move(io, dir, name, stat);
    errdefer saved.restore(io);
    if (!try mapping.matches(io, arena, dir, &saved.backup, source)) return error.DestinationChanged;
    try dir.deleteFile(io, &saved.backup);
}

fn missing(io: Io, arena: std.mem.Allocator, path: Path, opts: Options) !void {
    if (opts.dry_run) return Options.preview(io, arena, "Would skip ~/{s} (missing)", .{path});
    if (opts.quiet) return;
    std.debug.print("Skipped ~/{s} (missing)\n", .{path});
}

fn apply(init: std.process.Init, input: *Io.Reader, root: Dir, path: Path, source: Path, mode: Mode, opts: Options) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const dir = mapping.openPath(io, root, Dir.path.dirname(path) orelse "", mode == .link and !opts.dry_run) catch |err| {
        if (mode == .link and opts.dry_run and err == error.FileNotFound)
            return Options.preview(io, arena, "Would create parents and link ~/{s} -> {s}", .{ path, source });
        if (mode == .unlink and err == error.FileNotFound) return missing(io, arena, path, opts);
        return err;
    };
    defer dir.close(io);
    const name = Dir.path.basename(path);
    const existing = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
    if (mode == .unlink) return removeLink(io, arena, dir, path, source, existing, opts);
    if (existing) |stat| {
        if (stat.kind == .sym_link and try mapping.matches(io, arena, dir, name, source)) {
            if (opts.dry_run) return Options.preview(io, arena, "Already linked ~/{s}", .{path});
            if (!opts.quiet) std.debug.print("Already linked ~/{s}\n", .{path});
            return;
        }
        const warning = if (stat.kind == .directory)
            "This removes the directory and all its contents. "
        else
            "";
        if (opts.dry_run) {
            const action = if (opts.skip) "skip" else if (opts.force) "replace" else "prompt to replace";
            return Options.preview(io, arena, "Would {s} ~/{s} -> {s} {s}", .{ action, path, source, if (opts.skip) "" else warning });
        }
        if (opts.skip) {
            if (!opts.quiet) std.debug.print("Skipped ~/{s}\n", .{path});
            return;
        }
        if (!opts.force) {
            const prompt = try std.fmt.allocPrint(arena, "Conflict: ~/{s} -> {s}\n{s}Replace? [y/N/q] ", .{ path, source, warning });
            try Io.File.stderr().writeStreamingAll(io, prompt);
            if (!try confirm(input)) {
                if (!opts.quiet) std.debug.print("Skipped ~/{s}\n", .{path});
                return;
            }
        } else if (stat.kind == .directory)
            std.debug.print("Replacing ~/{s}. {s}\n", .{ path, warning });
        try replace(io, dir, name, source, stat);
    } else {
        if (opts.dry_run) return Options.preview(io, arena, "Would link ~/{s} -> {s}", .{ path, source });
        try dir.symLink(io, source, name, .{});
    }
    if (!opts.quiet) std.debug.print("Linked ~/{s} -> {s}\n", .{ path, source });
}

pub fn run(init: std.process.Init, castle: Path, mode: Mode, opts: Options) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const root = try Dir.openDirAbsolute(io, home, .{});
    defer root.close(io);
    const plan = try mapping.collect(io, arena, root, home, castle);

    if (opts.dry_run and plan.paths.len == 0) return Options.preview(io, arena, "No entries to {s}.", .{@tagName(mode)});

    // Check existing destination parents before making any changes.
    for (plan.paths) |path| {
        const parent = Dir.path.dirname(path) orelse continue;
        const dir = mapping.openPath(io, root, parent, false) catch |err| {
            if (err == error.FileNotFound) continue;
            std.debug.print("Cannot use ~/{s} as a shared directory.\n", .{parent});
            return err;
        };
        dir.close(io);
    }

    var buffer: [1024]u8 = undefined;
    var input = Io.File.stdin().readerStreaming(io, &buffer);
    for (plan.paths) |path| {
        const source = try Dir.path.join(arena, &.{ plan.source, path });
        apply(init, &input.interface, root, path, source, mode, opts) catch |err| {
            std.debug.print("Stopped at ~/{s}.\n", .{path});
            return err;
        };
    }
}

pub fn diagnostic(err: anyerror) []const u8 {
    return switch (err) {
        error.InvalidHome => "Set HOME to an absolute home directory.\n",
        error.AmbiguousCastle => "Resolve the duplicate castle name before changing links.\n",
        error.ConflictingManifests => ".homezick_subdir and .homesick_subdir differ. Keep one or make them identical.\n",
        error.InvalidCastle => "Invalid castle name. Use one directory name.\n",
        error.FileNotFound => "Check the castle, its home/ directory and paths listed in .homezick_subdir or .homesick_subdir.\n",
        error.InvalidSubdirFile, error.InvalidPath => "Invalid castle path or subdirectory manifest. Use relative directories under home/.\n",
        error.ProtectedStore => "Refusing to modify ~/.homezick or ~/.homesick.\n",
        error.NoConfirmation => "No complete answer received. Conflict left untouched.\n",
        error.Aborted => "Linking cancelled.\n",
        error.DestinationChanged => "Destination changed during the operation. Retry after inspecting it.\n",
        else => "Cannot change castle links. Check permissions and ensure parent directories are real directories.\n",
    };
}

// LCOV_EXCL_START
test "only a complete explicit yes accepts a conflict" {
    var input = Io.Reader.fixed("y\n YES \r\nn\n\nyesterday\nq\ny");
    try std.testing.expect(try confirm(&input));
    try std.testing.expect(try confirm(&input));
    try std.testing.expect(!try confirm(&input));
    try std.testing.expect(!try confirm(&input));
    try std.testing.expect(!try confirm(&input));
    try std.testing.expectError(error.Aborted, confirm(&input));
    try std.testing.expectError(error.NoConfirmation, confirm(&input));
}
test "a changed destination is restored instead of replaced" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "before", .data = "original" });
    const original = try tmp.dir.statFile(io, "before", .{});
    try tmp.dir.writeFile(io, .{ .sub_path = "after", .data = "changed" });
    try std.testing.expectError(error.DestinationChanged, replace(io, tmp.dir, "after", "source", original));
    const contents = try tmp.dir.readFileAlloc(io, "after", std.testing.allocator, .limited(32));
    defer std.testing.allocator.free(contents);
    try std.testing.expectEqualStrings("changed", contents);
}

test "unlink restores a real file substituted after inspection" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.symLink(io, "source", "link", .{});
    const stat = try tmp.dir.statFile(io, "link", .{ .follow_symlinks = false });
    try tmp.dir.deleteFile(io, "link");
    try tmp.dir.writeFile(io, .{ .sub_path = "link", .data = "keep" });
    try std.testing.expectError(error.DestinationChanged, Saved.move(io, tmp.dir, "link", stat));
    const contents = try tmp.dir.readFileAlloc(io, "link", std.testing.allocator, .limited(32));
    defer std.testing.allocator.free(contents);
    try std.testing.expectEqualStrings("keep", contents);
}
// LCOV_EXCL_STOP
