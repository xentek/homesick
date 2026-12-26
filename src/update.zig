const std = @import("std");
const castle = @import("castle.zig");
const Dir = std.Io.Dir;
const Str = []const u8;

const Decision = enum { current, advance, ahead, diverged };

fn decide(local: usize, remote: usize) Decision {
    if (local != 0) return if (remote == 0) .ahead else .diverged;
    return if (remote == 0) .current else .advance;
}

pub const State = struct {
    branch: Str,
    head: Str,
    remote_ref: Str,
    tracking: Str,
    url: Str,

    pub fn same(a: State, b: State) bool {
        inline for (@typeInfo(State).@"struct".field_names) |name| {
            if (!std.mem.eql(u8, @field(a, name), @field(b, name))) return false;
        }
        return true;
    }
};

pub const Git = struct {
    io: std.Io,
    arena: std.mem.Allocator,
    dir: Dir,
    offline: bool = false,
    reject_warnings: bool = false,

    // Keep revision and path arguments separate. Git output can contain URLs
    // with credentials, so only return our own diagnostics to the user.
    fn execute(g: Git, args: []const Str) !std.process.RunResult {
        const prefix = [_]Str{ "git", "--no-optional-locks", "--no-replace-objects", "-c", "submodule.recurse=false", "-c", "core.fsmonitor=false" };
        const offline: []const Str = if (g.offline) &.{"--no-lazy-fetch"} else &.{};
        const argv = try std.mem.concat(g.arena, Str, &.{ &prefix, offline, args });
        return std.process.run(g.arena, g.io, .{ .argv = argv, .cwd = .{ .dir = g.dir } }) catch |err| switch (err) {
            error.FileNotFound => return error.GitUnavailable,
            else => return err,
        };
    }

    pub fn run(g: Git, args: []const Str, failure: anyerror) !Str {
        const result = try g.execute(args);
        if (!result.term.success() or (g.reject_warnings and result.stderr.len != 0)) return failure;
        return std.mem.trimEnd(u8, result.stdout, "\n");
    }

    fn setting(g: Git, key: Str) !Str {
        const values = try g.run(&.{ "config", "--null", "--get-all", key }, error.Tracking);
        if (values.len < 2 or std.mem.indexOfScalar(u8, values, 0) != values.len - 1) return error.Tracking;
        return values[0 .. values.len - 1];
    }

    fn checkClean(g: Git) !void {
        const path = try g.run(&.{ "rev-parse", "--absolute-git-dir" }, error.NotRoot);
        const metadata = try Dir.openDirAbsolute(g.io, path, .{});
        defer metadata.close(g.io);
        for ([_]Str{ "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "REBASE_HEAD", "rebase-merge", "rebase-apply", "sequencer", "BISECT_START", "index.lock", "HEAD.lock" }) |marker| {
            _ = metadata.statFile(g.io, marker, .{ .follow_symlinks = false }) catch |err| {
                if (err == error.FileNotFound) continue;
                return err;
            };
            return error.InProgress;
        }
        const status = try g.run(&.{ "status", "--porcelain=v1", "-z", "--untracked-files=all", "--ignore-submodules=none" }, error.Inspect);
        if (status.len != 0) return error.Dirty;
        // Status can hide modifications to assume-unchanged or sparse entries.
        const files = try g.run(&.{ "ls-files", "-v", "-z" }, error.Inspect);
        var rows = std.mem.tokenizeScalar(u8, files, 0);
        while (rows.next()) |row| {
            if (row[0] == 'S' or std.ascii.isLower(row[0])) return error.HiddenChanges;
        }
    }

    pub fn inspect(g: Git) !State {
        const root = try g.run(&.{ "rev-parse", "--is-inside-work-tree", "--show-prefix" }, error.NotRoot);
        if (!std.mem.eql(u8, root, "true")) return error.NotRoot;
        try g.checkClean();
        const branch = try g.run(&.{ "symbolic-ref", "--quiet", "HEAD" }, error.Detached);
        if (!std.mem.startsWith(u8, branch, "refs/heads/")) return error.Detached;
        const head = try g.run(&.{ "rev-parse", "--verify", "HEAD^{commit}" }, error.NoCommit);
        const ref = branch["refs/heads/".len..];
        const remote = try g.setting(try std.fmt.allocPrint(g.arena, "branch.{s}.remote", .{ref}));
        if (!std.mem.eql(u8, remote, "origin")) return error.Tracking;
        const merge = try g.setting(try std.fmt.allocPrint(g.arena, "branch.{s}.merge", .{ref}));
        if (!std.mem.startsWith(u8, merge, "refs/heads/")) return error.Tracking;
        _ = try g.run(&.{ "check-ref-format", merge }, error.Tracking);
        const tracking = try g.run(&.{ "for-each-ref", "--format=%(upstream)", branch }, error.Tracking);
        if (!std.mem.startsWith(u8, tracking, "refs/remotes/origin/")) return error.Tracking;
        _ = try g.run(&.{ "check-ref-format", tracking }, error.Tracking);
        const url = try g.setting("remote.origin.url");
        return .{ .branch = branch, .head = head, .remote_ref = merge, .tracking = tracking, .url = url };
    }

    fn fetch(g: Git, state: State) !Str {
        // Never let fetch follow a symbolic destination into a local branch.
        const sym = try g.execute(&.{ "symbolic-ref", "--quiet", state.tracking });
        if (sym.term != .exited or sym.term.exited != 1) return error.Tracking;
        const spec = try std.fmt.allocPrint(g.arena, "{s}:{s}", .{ state.remote_ref, state.tracking });
        // Read the exact fetched object from Git, including for an unchanged
        // ref. Do not consult a possibly stale or concurrently written FETCH_HEAD.
        const result = try g.execute(&.{
            "fetch",     "--porcelain", "--verbose",               "--no-write-fetch-head",
            "--no-tags", "--no-prune",  "--no-recurse-submodules", "--no-auto-maintenance",
            "--refmap=", "origin",      spec,
        });
        if (!result.term.success()) {
            if (std.mem.startsWith(u8, result.stdout, "! ")) return error.RefRejected;
            if (result.term == .exited and result.term.exited == 129) return error.UnsupportedGit;
            return error.FetchFailed;
        }
        const line = std.mem.trimEnd(u8, result.stdout, "\n");
        if (line.len < 3 or line[1] != ' ' or std.mem.indexOfScalar(u8, " =*", line[0]) == null)
            return error.FetchFailed;
        var fields = std.mem.splitScalar(u8, line[2..], ' ');
        _ = fields.next() orelse return error.FetchFailed;
        const target = fields.next() orelse return error.FetchFailed;
        const ref = fields.next() orelse return error.FetchFailed;
        if (!std.mem.eql(u8, ref, state.tracking) or fields.next() != null or target.len != state.head.len)
            return error.FetchFailed;
        for (target) |c| if (!std.ascii.isHex(c)) return error.FetchFailed;
        return target;
    }

    fn checkIgnored(g: Git, head: Str, target: Str) !void {
        const ignored = try g.run(&.{ "ls-files", "-z", "--others", "--ignored", "--exclude-standard" }, error.Inspect);
        if (ignored.len == 0) return;
        const changed = try g.run(&.{ "diff", "--no-ext-diff", "--no-renames", "--diff-filter=AMT", "--name-only", "-z", head, target, "--" }, error.Inspect);
        // A file on either side may also be a parent of a path on the other.
        var blocked: std.StringHashMapUnmanaged(bool) = .empty;
        var local = std.mem.tokenizeScalar(u8, ignored, 0);
        while (local.next()) |path| {
            try blocked.put(g.arena, path, true);
            var parent = Dir.path.dirname(path);
            while (parent) |part| : (parent = Dir.path.dirname(part))
                try blocked.put(g.arena, part, false);
        }
        var paths = std.mem.tokenizeScalar(u8, changed, 0);
        while (paths.next()) |path| {
            if (blocked.contains(path)) return error.Overwrite;
            var parent = Dir.path.dirname(path);
            while (parent) |part| : (parent = Dir.path.dirname(part))
                if (blocked.get(part) orelse false) return error.Overwrite;
        }
    }

    fn compare(g: Git, local: Str, remote: Str) !Decision {
        if (std.mem.eql(u8, local, remote)) return .current;
        const range = try std.fmt.allocPrint(g.arena, "{s}...{s}", .{ local, remote });
        const counts = try g.run(&.{ "rev-list", "--left-right", "--count", range }, error.Ancestry);
        var parts = std.mem.tokenizeAny(u8, counts, " \t");
        const ahead = std.fmt.parseInt(usize, parts.next() orelse return error.Ancestry, 10) catch return error.Ancestry;
        const behind = std.fmt.parseInt(usize, parts.next() orelse return error.Ancestry, 10) catch return error.Ancestry;
        if (parts.next() != null or (ahead == 0 and behind == 0)) return error.Ancestry;
        return decide(ahead, behind);
    }
};

pub fn checkEnvironment(init: std.process.Init) !void {
    for ([_]Str{ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY" }) |key| {
        if (init.environ_map.contains(key)) return error.Redirected;
    }
}

pub fn run(init: std.process.Init, name: Str, dry_run: bool) !Str {
    if (!castle.validName(name)) return error.InvalidCastle;
    const io = init.io;
    const arena = init.arena.allocator();
    const home = init.environ_map.get("HOME") orelse return error.InvalidHome;
    if (!Dir.path.isAbsolute(home)) return error.InvalidHome;
    try checkEnvironment(init);
    const root = try Dir.openDirAbsolute(io, home, .{});
    defer root.close(io);
    const dir = try castle.resolve(io, root, arena, home, name, .modify);
    defer dir.close(io);
    const git: Git = .{ .io = io, .arena = arena, .dir = dir, .offline = dry_run };
    const before = try git.inspect();
    if (dry_run) return std.fmt.allocPrint(arena, "Would fetch {s} from origin for {s} and fast-forward only if safe. Remote changes cannot be verified offline.\n", .{ before.remote_ref, name });
    const target = try git.fetch(before);
    const decision = try git.compare(before.head, target);
    switch (decision) {
        .ahead => return error.Ahead,
        .diverged => return error.Diverged,
        .current, .advance => {},
    }
    if (!before.same(try git.inspect())) return error.StateChanged;
    if (decision == .current) return "Already up to date.\n";

    try git.checkIgnored(before.head, target);
    // Check the two-tree checkout before touching HEAD.
    _ = try git.run(&.{ "read-tree", "--dry-run", "-m", "-u", before.head, target }, error.Overwrite);
    _ = try git.run(&.{ "merge", "--ff-only", "--no-autostash", "--no-overwrite-ignore", "--no-squash", "--no-edit", target }, error.FastForwardFailed);
    return "Fast-forwarded to the tracked origin branch.\n";
}

pub fn diagnostic(err: anyerror) Str {
    return switch (err) {
        error.InvalidHome => "set HOME to an absolute directory",
        error.AmbiguousCastle => "resolve the duplicate castle name first",
        error.InvalidCastle => "invalid castle name",
        error.Inspect => "Git could not verify the index and working files",
        error.GitUnavailable => "Git is unavailable on PATH",
        error.NotRoot => "castle must be the root of a Git working tree",
        error.Detached => "HEAD is detached",
        error.NoCommit => "branch has no commit",
        error.Redirected => "unset Git environment overrides before updating",
        error.Tracking => "configure exactly one upstream branch on origin",
        error.InProgress => "Git operation or lock in progress",
        error.Dirty => "uncommitted, untracked, conflicted or dirty submodule changes",
        error.HiddenChanges => "cannot verify skip-worktree or assume-unchanged files",
        error.UnsupportedGit => "Git must support git fetch --porcelain",
        error.RefRejected => "Git rejected the tracking ref update, check for rewritten origin history",
        error.FetchFailed => "fetch failed, check origin access and the tracked branch",
        error.Ahead => "local branch is ahead of origin",
        error.Diverged => "local branch and origin have diverged",
        error.Ancestry => "cannot verify commit ancestry",
        error.StateChanged => "branch or tracking changed during fetch",
        error.Overwrite => "checkout could overwrite local or ignored files",
        error.FastForwardFailed => "Git could not safely fast-forward",
        else => "cannot inspect the castle, check paths and permissions",
    };
}

// LCOV_EXCL_START
test "only a strictly behind branch can advance" {
    try std.testing.expectEqual(Decision.current, decide(0, 0));
    try std.testing.expectEqual(Decision.advance, decide(0, 2));
    try std.testing.expectEqual(Decision.ahead, decide(2, 0));
    try std.testing.expectEqual(Decision.diverged, decide(1, 1));
}
// LCOV_EXCL_STOP
