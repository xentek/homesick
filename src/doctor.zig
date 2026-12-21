const std = @import("std");
const builtin = @import("builtin");
const castle = @import("castle.zig");
const mapping = @import("mapping.zig");
const update = @import("update.zig");
const Io = std.Io;
const Dir = Io.Dir;
const Str = []const u8;

const Level = enum { ok, info, warn, fail };

const Report = struct {
    init: std.process.Init,
    output: *Io.Writer,
    failures: usize = 0,
    warnings: usize = 0,

    fn line(r: *Report, level: Level, comptime fmt: Str, args: anytype) !void {
        if (level == .fail) r.failures += 1;
        if (level == .warn) r.warnings += 1;
        try r.output.print("[{s}] " ++ fmt ++ "\n", .{@tagName(level)} ++ args);
    }

    fn printable(r: *Report, value: Str) !Str {
        for (value) |byte| {
            if (std.ascii.isControl(byte))
                return std.fmt.allocPrint(r.init.arena.allocator(), "{f}", .{std.zig.fmtString(value)});
        }
        return value;
    }

    fn executable(r: *Report, path: Str) bool {
        const stat = Dir.cwd().statFile(r.init.io, path, .{}) catch return false;
        if (stat.kind != .file) return false;
        Dir.cwd().access(r.init.io, path, .{ .execute = true }) catch return false;
        return true;
    }

    fn find(r: *Report, name: Str) !?Str {
        const path = r.init.environ_map.get("PATH") orelse return null;
        var dirs = std.mem.splitScalar(u8, path, ':');
        while (dirs.next()) |dir| {
            const candidate = try Dir.path.join(r.init.arena.allocator(), &.{ if (dir.len == 0) "." else dir, name });
            if (r.executable(candidate)) return candidate;
        }
        return null;
    }

    fn canonical(r: *Report, path: Str) ?Str {
        return Dir.cwd().realPathFileAlloc(r.init.io, path, r.init.arena.allocator()) catch null;
    }

    fn same(r: *Report, path: Str, actual: Str) bool {
        const resolved = r.canonical(path) orelse return false;
        return std.mem.eql(u8, resolved, actual);
    }

    // Only invoke documented diagnostic operations on named dependency tools
    // selected by PATH. Never run another homezick, homesick, a shell or hooks.
    fn probe(r: *Report, argv: []const Str) ?std.process.RunResult {
        if (!Dir.path.isAbsolute(argv[0])) return null;
        return std.process.run(r.init.arena.allocator(), r.init.io, .{
            .argv = argv,
            .stdout_limit = .limited(64 * 1024),
            .stderr_limit = .limited(64 * 1024),
            .timeout = .{ .duration = .{ .raw = .fromSeconds(3), .clock = .awake } },
        }) catch null;
    }

    fn fetchPorcelain(output: Str) bool {
        return std.mem.indexOf(u8, output, "--porcelain") != null or
            std.mem.indexOf(u8, output, "--[no-]porcelain") != null;
    }

    fn cosign3(output: Str) bool {
        var lines = std.mem.tokenizeScalar(u8, output, '\n');
        while (lines.next()) |version_line| {
            if (std.mem.startsWith(u8, version_line, "GitVersion:"))
                return std.mem.startsWith(u8, std.mem.trim(u8, version_line["GitVersion:".len..], " \t\r"), "v3.");
        }
        return false;
    }

    fn dependency(r: *Report, name: Str, purpose: Str, required: bool) !?Str {
        const path = try r.find(name);
        if (path) |found| {
            try r.line(.ok, "{s} ({s}): {s}", .{ name, purpose, try r.printable(found) });
        } else {
            try r.line(if (required) .fail else .warn, "{s} ({s}) missing from PATH. Install {s} if needed.", .{ name, purpose, name });
        }
        return path;
    }

    fn tools(r: *Report) !void {
        if (try r.dependency("git", "add, new, list remotes, update, remove", true)) |git| {
            if (r.probe(&.{ git, "fetch", "-h" })) |result| {
                const help = fetchPorcelain(result.stdout) or fetchPorcelain(result.stderr);
                if (help and result.term == .exited and (result.term.exited == 129 or result.term.exited == 0)) {
                    try r.line(.ok, "Git fetch supports --porcelain.", .{});
                } else {
                    try r.line(.fail, "Git fetch --porcelain unavailable or could not be verified. Upgrade Git or inspect git fetch -h.", .{});
                }
            } else try r.line(.fail, "Could not inspect Git fetch help. Check the Git executable and PATH.", .{});
        }
        update.checkEnvironment(r.init) catch {
            try r.line(.fail, "Git environment redirects repository operations. Unset GIT_DIR, GIT_WORK_TREE, GIT_INDEX_FILE, GIT_COMMON_DIR and GIT_OBJECT_DIRECTORY when set.", .{});
        };
        const shell = r.init.environ_map.get("SHELL") orelse "";
        if (Dir.path.isAbsolute(shell) and r.executable(shell)) {
            try r.line(.ok, "SHELL (open): {s}", .{try r.printable(shell)});
        } else try r.line(.fail, "SHELL (open) missing or invalid. Set SHELL to an absolute executable shell path without arguments.", .{});

        for ([_]Str{ "uname", "id", "stat", "mkdir", "mktemp", "curl", "jq", "awk", "grep", "gzip", "tar", "chmod", "ln", "mv", "rm", "readlink" }) |name|
            _ = try r.dependency(name, "installer only", false);
        if (try r.dependency("cosign", "installer only", false)) |cosign| {
            const result = r.probe(&.{ cosign, "version" });
            if (result != null and result.?.term.success() and cosign3(result.?.stdout)) {
                try r.line(.ok, "Cosign 3 available.", .{});
            } else try r.line(.warn, "Could not verify Cosign 3. Install Cosign 3 for the signed installer.", .{});
        }
        if (try r.find("sha256sum") != null or try r.find("shasum") != null) {
            try r.line(.ok, "SHA-256 utility available (installer only).", .{});
        } else try r.line(.warn, "sha256sum or shasum missing (installer only).", .{});

        if (try r.find("gem")) |gem| {
            if (r.probe(&.{ gem, "list", "--local", "--exact", "--installed", "homesick", "--norc" })) |result| {
                const answer = std.mem.trim(u8, result.stdout, " \r\n\t");
                if (result.term.success() and std.mem.eql(u8, answer, "true")) {
                    try r.line(.info, "Ruby Homesick gem installed in the active Ruby environment.", .{});
                } else if (result.term == .exited and (result.term.exited == 0 or result.term.exited == 1) and std.mem.eql(u8, answer, "false")) {
                    try r.line(.info, "Ruby Homesick gem absent (optional).", .{});
                } else try r.line(.warn, "Could not determine the active Ruby Homesick gem status. Check gem list --local --exact homesick.", .{});
            } else try r.line(.warn, "Could not inspect the active Ruby environment.", .{});
            if (try r.find("rbenv") != null) try r.line(.info, "rbenv available. After changing gems, run rbenv rehash.", .{});
        } else try r.line(.info, "RubyGems unavailable; Ruby Homesick gem status unknown (optional).", .{});
    }

    fn localShim(r: *Report, root: Dir, actual: Str) !void {
        const path = ".local/bin/homesick";
        const stat = root.statFile(r.init.io, path, .{ .follow_symlinks = false }) catch |err| {
            if (err == error.FileNotFound) return r.line(.info, "Optional ~/.local/bin/homesick shim absent.", .{});
            return r.line(.warn, "Cannot inspect optional ~/.local/bin/homesick shim.", .{});
        };
        if (stat.kind != .sym_link) return r.line(.info, "~/.local/bin/homesick exists as a separate entry; inspect before replacing.", .{});
        const resolved = root.realPathFileAlloc(r.init.io, path, r.init.arena.allocator()) catch
            return r.line(.warn, "Optional ~/.local/bin/homesick shim is broken or inaccessible. Inspect with readlink.", .{});
        if (std.mem.eql(u8, resolved, actual)) {
            try r.line(.ok, "Optional ~/.local/bin/homesick shim resolves to this Homezick.", .{});
        } else try r.line(.warn, "Optional ~/.local/bin/homesick shim targets a different executable. Inspect with readlink.", .{});
    }

    fn store(r: *Report, root: Dir, name: Str) !?Dir {
        const io = r.init.io;
        const path = try Dir.path.join(r.init.arena.allocator(), &.{ name, "repos" });
        // Check the store itself, including dangling links.
        const stat = root.statFile(io, name, .{ .follow_symlinks = false }) catch |err| {
            if (err == error.FileNotFound) {
                try r.line(.info, "~/{s} absent (normal on a fresh installation).", .{name});
            } else try r.line(.fail, "~/{s} inaccessible. Check permissions.", .{name});
            return null;
        };
        if (stat.kind != .directory) {
            try r.line(.fail, "~/{s} must be a real directory.", .{name});
            return null;
        }
        const repos = castle.storeDir(io, root, name) catch {
            try r.line(.fail, "~/{s} unsafe or inaccessible. Check permissions and symlinks.", .{path});
            return null;
        };
        if (repos == null) {
            // Distinguish an actually missing repos directory from a dangling link.
            const parent = root.openDir(io, name, .{ .follow_symlinks = false }) catch {
                try r.line(.fail, "~/{s} inaccessible.", .{name});
                return null;
            };
            defer parent.close(io);
            parent.access(io, ".", .{ .write = true, .execute = true }) catch {
                try r.line(.fail, "~/{s} is not writable. Check permissions before adding castles.", .{name});
            };
            if (parent.statFile(io, "repos", .{ .follow_symlinks = false })) |_| {
                try r.line(.fail, "~/{s} unsafe.", .{path});
            } else |err| {
                if (err == error.FileNotFound)
                    try r.line(.info, "~/{s} absent; created when needed.", .{path})
                else
                    try r.line(.fail, "~/{s} inaccessible.", .{path});
            }
            return null;
        }
        try r.line(.ok, "~/{s} readable.", .{path});
        repos.?.access(io, ".", .{ .write = true, .execute = true }) catch {
            try r.line(.fail, "~/{s} is not writable. Check directory permissions.", .{path});
        };
        return repos;
    }

    fn inspectCastle(r: *Report, root: Dir, repo: Dir, label: Str) !void {
        const io = r.init.io;
        if (repo.statFile(io, ".git", .{ .follow_symlinks = false })) |git| {
            if (git.kind != .directory) {
                try r.line(.warn, "{s}: external or unsafe Git metadata; migration and removal may be blocked.", .{label});
            } else {
                const metadata = repo.openDir(io, ".git", .{ .follow_symlinks = false }) catch return r.line(.fail, "{s}: cannot read .git.", .{label});
                defer metadata.close(io);
                if (metadata.statFile(io, "worktrees", .{ .follow_symlinks = false })) |_| {
                    try r.line(.warn, "{s}: linked worktrees present; migration and removal may be blocked.", .{label});
                } else |err| if (err != error.FileNotFound) {
                    try r.line(.warn, "{s}: cannot inspect linked worktree metadata.", .{label});
                }
            }
        } else |err| {
            if (err != error.FileNotFound) try r.line(.fail, "{s}: cannot inspect Git metadata.", .{label}) else try r.line(.warn, "{s}: no .git entry; Git-backed commands may fail.", .{label});
        }
        const plan = mapping.collectRepo(io, r.init.arena.allocator(), repo) catch |err| {
            try r.line(.fail, "{s}: invalid home/ or subdirectory manifest ({s}). Inspect the castle layout and shared directories.", .{ label, @errorName(err) });
            return;
        };
        try r.line(.ok, "{s}: valid home/ and manifests.", .{label});
        for (plan.paths) |path| {
            const parent_path = Dir.path.dirname(path) orelse "";
            const parent = mapping.openPath(io, root, parent_path, false) catch |err| {
                if (err == error.FileNotFound) continue; // link creates missing shared parents.
                try r.line(.fail, "{s}: unsafe or inaccessible shared parent ~/{s}.", .{ label, try r.printable(parent_path) });
                continue;
            };
            defer parent.close(io);
            const basename = Dir.path.basename(path);
            const stat = parent.statFile(io, basename, .{ .follow_symlinks = false }) catch |err| {
                if (err != error.FileNotFound)
                    try r.line(.warn, "{s}: cannot inspect destination ~/{s}.", .{ label, try r.printable(path) });
                continue;
            };
            if (stat.kind != .sym_link) continue;
            const source = try Dir.path.join(r.init.arena.allocator(), &.{ plan.source, path });
            const owned = mapping.matches(io, r.init.arena.allocator(), parent, basename, source) catch false;
            if (owned) {
                _ = parent.statFile(io, basename, .{}) catch {
                    try r.line(.warn, "{s}: owned link ~/{s} is broken or inaccessible. Inspect its target.", .{ label, try r.printable(path) });
                    continue;
                };
            }
        }
    }

    fn inspectStore(r: *Report, root: Dir, repos: Dir, other: ?Dir, name: Str) !void {
        var iter = repos.iterate();
        while (try iter.next(r.init.io)) |entry| {
            if (entry.kind == .file) continue;
            const label = try std.fmt.allocPrint(r.init.arena.allocator(), "~/{s}/repos/{s}", .{ name, try r.printable(entry.name) });
            if (entry.kind != .directory or !castle.validName(entry.name)) {
                try r.line(.fail, "{s}: unsafe castle entry.", .{label});
                continue;
            }
            if (other) |dir| {
                if (dir.statFile(r.init.io, entry.name, .{ .follow_symlinks = false })) |_| {
                    try r.line(.fail, "{s}: duplicate castle name in both stores. Resolve the collision.", .{label});
                } else |err| if (err != error.FileNotFound) {
                    try r.line(.fail, "{s}: cannot check for duplicate castle name.", .{label});
                }
            }
            const repo = repos.openDir(r.init.io, entry.name, .{ .follow_symlinks = false, .iterate = true }) catch {
                try r.line(.fail, "{s}: inaccessible castle.", .{label});
                continue;
            };
            defer repo.close(r.init.io);
            try r.inspectCastle(root, repo, label);
        }
    }

    fn stores(r: *Report, actual: Str) !void {
        const home = r.init.environ_map.get("HOME") orelse "";
        if (!Dir.path.isAbsolute(home) or std.mem.eql(u8, home, "/")) return r.line(.fail, "HOME must be an absolute home directory.", .{});
        const root = Dir.openDirAbsolute(r.init.io, home, .{ .iterate = true }) catch
            return r.line(.fail, "HOME is inaccessible. Check the directory and permissions.", .{});
        defer root.close(r.init.io);
        try r.line(.ok, "HOME: {s}", .{try r.printable(home)});
        root.access(r.init.io, ".", .{ .write = true, .execute = true }) catch {
            try r.line(.fail, "HOME is not writable. Check permissions before linking or adding castles.", .{});
        };
        try r.localShim(root, actual);
        const current = try r.store(root, castle.current);
        defer if (current) |dir| dir.close(r.init.io);
        const legacy = try r.store(root, castle.legacy);
        defer if (legacy) |dir| dir.close(r.init.io);
        if (current) |dir| r.inspectStore(root, dir, legacy, castle.current) catch {
            try r.line(.fail, "Could not finish inspecting ~/.homezick/repos.", .{});
        };
        if (legacy) |dir| r.inspectStore(root, dir, current, castle.legacy) catch {
            try r.line(.fail, "Could not finish inspecting ~/.homesick/repos.", .{});
        };
    }
};

pub fn run(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var output = Io.Writer.Allocating.init(arena);
    var r: Report = .{ .init = init, .output = &output.writer };
    const exe = try std.process.executablePathAlloc(init.io, arena);
    const actual = r.canonical(exe) orelse exe;
    try r.line(.info, "homezick {s} ({s}/{s})", .{ @import("build_options").version, @tagName(builtin.os.tag), @tagName(builtin.cpu.arch) });
    try r.line(.info, "Running executable: {s}", .{try r.printable(actual)});
    if (try r.find("homezick")) |winner| {
        try r.line(if (r.same(winner, actual)) .ok else .fail, "PATH homezick: {s}", .{try r.printable(winner)});
        if (!r.same(winner, actual)) try r.line(.info, "PATH selects a different executable. Reorder PATH and clear the shell cache (hash -r or rehash).", .{});
    } else try r.line(.fail, "homezick missing from PATH. Add the executable directory to PATH and clear the shell cache (hash -r or rehash).", .{});
    if (try r.find("homesick")) |winner| {
        try r.line(.info, "PATH homesick: {s} ({s})", .{ try r.printable(winner), if (r.same(winner, actual)) "this Homezick" else "different executable or shim" });
    } else try r.line(.info, "homesick missing from PATH (optional).", .{});
    try r.stores(actual);
    try r.tools();
    try output.writer.print("\nSummary: {d} actionable problems, {d} warnings.\n", .{ r.failures, r.warnings });
    try Io.File.stdout().writeStreamingAll(init.io, output.written());
    return if (r.failures == 0) 0 else 1;
}

// LCOV_EXCL_START
test "Git capability and Cosign major checks use diagnostic fields" {
    try std.testing.expect(Report.fetchPorcelain("--[no-]porcelain machine-readable output"));
    try std.testing.expect(Report.fetchPorcelain("--porcelain"));
    try std.testing.expect(!Report.fetchPorcelain("porcelain not available"));
    try std.testing.expect(Report.cosign3("Logo\nGitVersion:    v3.1.7\n"));
    try std.testing.expect(!Report.cosign3("GitVersion: v2.6.0\nGoVersion: v3.1.0\n"));
}
// LCOV_EXCL_STOP
