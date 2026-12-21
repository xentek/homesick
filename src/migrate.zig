const std = @import("std");
const castle = @import("castle.zig");
const mapping = @import("mapping.zig");
const Saved = @import("link.zig").Saved;
const Options = @import("options.zig").Options;
const Io = std.Io;
const Dir = Io.Dir;
const Str = []const u8;
const old_manifest = ".homesick_subdir";
const new_manifest = ".homezick_subdir";

fn stat(io: Io, dir: Dir, name: Str) !?Dir.Stat {
    return dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| {
        if (err == error.FileNotFound) return null;
        return err;
    };
}

// Dir.Stat omits the device. Compare mount IDs on Linux to catch bind mounts too.
fn device(dir: Dir) !u64 {
    if (@import("builtin").os.tag == .macos) {
        var info: std.c.Stat = undefined;
        if (std.c.fstat(dir.handle, &info) != 0) return error.DeviceUnknown;
        return @as(u32, @bitCast(info.dev));
    }
    const linux = std.os.linux;
    var info: linux.Statx = undefined;
    if (linux.errno(linux.statx(dir.handle, "", linux.AT.EMPTY_PATH, .{ .MNT_ID = true }, &info)) != .SUCCESS)
        return error.DeviceUnknown;
    return if (info.mask.MNT_ID) info.mnt_id else (@as(u64, info.dev_major) << 32) | info.dev_minor;
}

const Step = struct {
    kind: enum { Move, Rename, Retarget },
    path: Str,
    to: Str,
    before: Str = "",
    original: Dir.Stat,
    source_inode: ?Io.File.INode = null,

    fn same(a: Step, b: Step) bool {
        return a.kind == b.kind and a.source_inode == b.source_inode and a.original.inode == b.original.inode and
            std.mem.eql(u8, a.path, b.path) and std.mem.eql(u8, a.to, b.to) and std.mem.eql(u8, a.before, b.before);
    }

    fn apply(step: Step, io: Io, root: Dir, reverse: bool) !void {
        const is_link = step.kind == .Retarget;
        const from = if (reverse and !is_link) step.to else step.path;
        const parent = try mapping.openPath(io, root, Dir.path.dirname(from) orelse "", false);
        defer parent.close(io);
        const name = Dir.path.basename(from);
        const actual = try stat(io, parent, name) orelse return error.Changed;
        if (actual.kind != step.original.kind or (!(reverse and is_link) and actual.inode != step.original.inode))
            return error.Changed;

        if (!is_link) {
            const to = if (reverse) step.path else step.to;
            const dest = try mapping.openPath(io, root, Dir.path.dirname(to).?, false);
            defer dest.close(io);
            try parent.renamePreserve(name, dest, Dir.path.basename(to), io);
            return;
        }

        const expected = if (reverse) step.to else step.before;
        const target = if (reverse) step.before else step.to;
        const saved = try Saved.move(io, parent, name, actual);
        errdefer saved.restore(io);
        var buf: [Dir.max_path_bytes]u8 = undefined;
        if (!std.mem.eql(u8, expected, buf[0..try parent.readLink(io, &saved.backup, &buf)])) return error.Changed;
        if (!reverse) {
            const source = try stat(io, Dir.cwd(), target) orelse return error.Changed;
            if (source.inode != step.source_inode.?) return error.Changed;
        }
        try parent.symLink(io, target, name, .{});
        if (!std.mem.eql(u8, target, buf[0..try parent.readLink(io, name, &buf)])) return error.Changed;
        try parent.deleteFile(io, &saved.backup);
    }
};

const Planner = struct {
    io: Io,
    arena: std.mem.Allocator,
    root: Dir,
    steps: std.ArrayList(Step) = .empty,

    fn links(p: *Planner, repo: Dir, destination: Str) !void {
        const home = try p.root.realPathFileAlloc(p.io, ".", p.arena);
        for (try mapping.ownedLinks(p.io, p.arena, p.root, repo)) |item| {
            const source = try stat(p.io, Dir.cwd(), item.source) orelse return error.Changed;
            try p.steps.append(p.arena, .{
                .kind = .Retarget,
                .path = item.path,
                .to = try Dir.path.join(p.arena, &.{ home, destination, "home", item.path }),
                .before = item.target,
                .original = item.stat,
                .source_inode = source.inode,
            });
        }
    }

    fn inspect(p: *Planner, store: Dir, current: ?Dir, legacy: bool, name: Str) !void {
        const io = p.io;
        errdefer std.debug.print("Migration blocked for {s}.\n", .{name});
        const repo = try store.openDir(io, name, .{ .follow_symlinks = false, .iterate = true });
        defer repo.close(io);
        const old = try stat(io, repo, old_manifest);
        const new = try stat(io, repo, new_manifest);
        if (old != null and new != null) return error.Collision;
        if ((old orelse new)) |file| if (file.kind != .file) return error.InvalidSubdirFile;
        if (!legacy and old == null) return;
        if (try stat(io, repo, ".git")) |git| {
            if (git.kind != .directory) return error.Worktree;
            const metadata = try repo.openDir(io, ".git", .{ .follow_symlinks = false });
            defer metadata.close(io);
            if (try stat(io, metadata, "worktrees") != null) return error.Worktree;
        }
        const path = try Dir.path.join(p.arena, &.{ if (legacy) castle.legacy else castle.current, "repos", name });
        if (old) |file| try p.steps.append(p.arena, .{
            .kind = .Rename,
            .path = try Dir.path.join(p.arena, &.{ path, old_manifest }),
            .to = try Dir.path.join(p.arena, &.{ path, new_manifest }),
            .original = file,
        });
        if (!legacy) {
            if (try stat(io, repo, "home") != null) _ = try mapping.collectRepo(io, p.arena, repo);
            return;
        }
        if (current) |dest| if (try stat(io, dest, name) != null) return error.Collision;
        const base = if (current == null and try stat(io, p.root, castle.current) != null)
            try mapping.openPath(io, p.root, castle.current, false)
        else
            null;
        defer if (base) |dir| dir.close(io);
        const mount = try device(current orelse base orelse p.root);
        if (try device(store) != mount or try device(repo) != mount) return error.CrossDevice;
        const dest = try Dir.path.join(p.arena, &.{ castle.current, "repos", name });
        try p.steps.append(p.arena, .{ .kind = .Move, .path = path, .to = dest, .original = try repo.stat(io) });
        try p.links(repo, dest);
    }

    fn collect(p: *Planner) ![]const Step {
        const current = try castle.storeDir(p.io, p.root, castle.current);
        defer if (current) |dir| dir.close(p.io);
        const old = try castle.storeDir(p.io, p.root, castle.legacy);
        defer if (old) |dir| dir.close(p.io);
        for ([_]?Dir{ current, old }, 0..) |maybe, i| {
            const store = maybe orelse continue;
            var names: std.ArrayList(Str) = .empty;
            var iter = store.iterate();
            while (try iter.next(p.io)) |entry| {
                if (entry.kind == .file) continue;
                if (entry.kind != .directory or !castle.validName(entry.name)) return error.InvalidCastle;
                for (entry.name) |c| if (std.ascii.isControl(c)) return error.InvalidCastle;
                try names.append(p.arena, try p.arena.dupe(u8, entry.name));
            }
            std.mem.sort(Str, names.items, {}, struct {
                fn less(_: void, a: Str, b: Str) bool {
                    return std.mem.lessThan(u8, a, b);
                }
            }.less);
            for (names.items) |name| try p.inspect(store, current, i == 1, name);
        }
        return p.steps.items;
    }
};

fn apply(io: Io, root: Dir, steps: []const Step) !void {
    var done: usize = 0;
    errdefer while (done > 0) {
        done -= 1;
        steps[done].apply(io, root, true) catch
            std.debug.print("Rollback failed for ~/{s}. Inspect {s} and restore the original path before retrying.\n", .{ steps[done].path, steps[done].to });
    };
    for (steps) |step| {
        errdefer std.debug.print("Failed at ~/{s}. Rolling back earlier changes.\n", .{step.path});
        if (step.kind == .Move) {
            const repos = try castle.ensureRepos(io, root);
            repos.close(io);
        }
        try step.apply(io, root, false);
        done += 1;
    }
}

pub fn run(init: std.process.Init, opts: Options) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    const root = try Dir.openDirAbsolute(io, home, .{ .iterate = true });
    defer root.close(io);
    var planner: Planner = .{ .io = io, .arena = arena, .root = root };
    var check = planner;
    const steps = try planner.collect();
    if (steps.len == 0) {
        if (!opts.quiet or opts.dry_run) try Io.File.stdout().writeStreamingAll(io, "Nothing to migrate.\n");
        return;
    }
    var out = Io.Writer.Allocating.init(arena);
    var warn = false;
    for (steps) |step| {
        try out.writer.print("{s} ~/{s} -> {s}{s}\n", .{ @tagName(step.kind), step.path, if (step.kind == .Retarget) "" else "~/", step.to });
        if (step.kind == .Rename) warn = true;
    }
    if (warn) try out.writer.writeAll("Renaming tracked manifests changes Git status and may affect Ruby Homesick. Review with git status --short in each castle. Nothing will be staged, committed or pushed.\n");
    if (opts.dry_run) return Io.File.stdout().writeStreamingAll(io, out.written());
    try out.writer.writeAll("Apply this migration? [y/N] ");
    try Io.File.stderr().writeStreamingAll(io, out.written());
    var buffer: [128]u8 = undefined;
    var input = Io.File.stdin().readerStreaming(io, &buffer);
    const line = input.interface.takeDelimiterInclusive('\n') catch return error.Cancelled;
    const answer = std.mem.trim(u8, line, " \r\n\t");
    if (!std.ascii.eqlIgnoreCase(answer, "yes") and !std.ascii.eqlIgnoreCase(answer, "y")) return error.Cancelled;
    const fresh = try check.collect();
    if (fresh.len != steps.len) return error.Changed;
    for (steps, fresh) |a, b| if (!a.same(b)) return error.Changed;
    try apply(io, root, steps);
}

pub fn diagnostic(err: anyerror) Str {
    return switch (err) {
        error.Cancelled => "Migration cancelled.\n",
        error.Collision => "Castle or manifest collision. Resolve duplicate paths before migrating.\n",
        error.Worktree => "Cannot migrate linked worktrees or external Git directories.\n",
        error.CrossDevice, error.DeviceUnknown => "Cannot verify a same-device move. Cross-device migration is unsupported.\n",
        error.Changed => "Migration plan changed. Review 'homezick migrate --dry-run' before retrying.\n",
        else => "Migration failed. Check for unsafe paths, symlinks, invalid manifests or missing permissions.\n",
    };
}

// LCOV_EXCL_START
test "preflight identifies the original link and refuses a replacement" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try tmp.dir.createDirPath(io, ".homesick/repos/work/home/file");
    try tmp.dir.symLink(io, ".homesick/repos/work/home/file", "file", .{});
    var planner: Planner = .{ .io = io, .arena = arena.allocator(), .root = tmp.dir };
    var check = planner;
    const steps = try planner.collect();
    try std.testing.expectEqual(2, steps.len);
    try tmp.dir.renamePreserve("file", tmp.dir, "original", io);
    try tmp.dir.symLink(io, ".homesick/repos/work/home/file", "file", .{});
    const fresh = try check.collect();
    try std.testing.expect(steps[0].same(fresh[0]));
    try std.testing.expect(!steps[1].same(fresh[1]));
    try std.testing.expectError(error.Changed, steps[1].apply(io, tmp.dir, false));
}
// LCOV_EXCL_STOP
