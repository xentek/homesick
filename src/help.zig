const std = @import("std");

pub const Command = enum { add, new, list, open, link, unlink, remove, update, migrate, doctor, version, help };

const quiet = "-q, --quiet suppress routine messages, keeping requested output and warnings.";
const preview = "-d, --dry-run preview without changes or remote access.";
const conflicts = "-f, --force replace conflicts without prompting (including directory contents).\n" ++
    "-s, --skip keep conflicts. --no-skip cancels skip. Force and skip cannot both be active.";
const placement = "Put flags before or after the command or its arguments. Use -- to end flags.";

const Entry = struct {
    command: Command,
    args: []const u8 = "",
    aliases: []const []const u8 = &.{},
    summary: []const u8,
    description: []const u8,
    example: []const u8,

    fn syntax(comptime self: Entry) []const u8 {
        return @tagName(self.command) ++ self.args;
    }

    fn usage(comptime self: Entry) []const u8 {
        return "Usage: homezick " ++ self.syntax() ++ "\n";
    }

    fn aliasText(comptime self: Entry) []const u8 {
        var text: []const u8 = "";
        for (self.aliases, 0..) |name, i| text = text ++ (if (i == 0) "" else ", ") ++ name;
        return text;
    }

    fn detail(comptime self: Entry) []const u8 {
        const alias = if (self.aliases.len != 0) "Alias: " ++ self.aliasText() ++ "\n" else "";
        const flags = switch (self.command) {
            .help, .version, .list, .doctor => quiet,
            .new => quiet ++ "\n" ++ preview ++ "\n--subdir creates a shared .config directory. Use --subdir=.local for another hidden directory.",
            .link => quiet ++ "\n" ++ preview ++ "\n" ++ conflicts,
            else => quiet ++ "\n" ++ preview,
        };
        return self.usage() ++ alias ++ "Flags: " ++ flags ++ "\n" ++ placement ++ "\n\n" ++
            self.description ++ "\n\nExample: homezick " ++ self.example ++ "\n";
    }
};

const entries = [_]Entry{
    .{
        .command = .add,
        .args = " <git-repo> [castle]",
        .aliases = &.{"clone"},
        .summary = "Clone a dotfiles repository",
        .description =
        \\Give a Git URL or local path. Homezick uses Git on PATH to clone into
        \\~/.homezick/repos. Omit the castle name to let Git choose it, or
        \\provide one directory name. Names must be free in both this store
        \\and ~/.homesick/repos.
        \\Check your Git access if cloning fails. Adding a castle does not run
        \\.homesickrc or link files. Run homezick link separately.
        ,
        .example = "add https://github.com/example/dotfiles.git work",
    },
    .{
        .command = .new,
        .args = " <castle> [path]",
        .aliases = &.{"generate"},
        .summary = "Create a dotfiles repository",
        .description =
        \\Write home/.homezick-example under ~/.homezick/repos/<castle>,
        \\then initialize Git in the castle root.
        \\An optional path is the parent directory. Unlike Ruby generate's single
        \\PATH argument, the castle name always supplies the final component.
        \\Use add to clone an external repository into the managed store.
        \\With --subdir, write the placeholder inside home/.config/ instead.
        \\The root .homezick_subdir records the share. Run homezick link to try
        \\the example. Unlink before replacing it with your own dotfiles.
        ,
        .example = "new work --subdir",
    },
    .{
        .command = .list,
        .args = " [castle]",
        .aliases = &.{"show_path"},
        .summary = "List castles or print one path",
        .description =
        \\List both stores by name with remote, absolute path and migration status.
        \\Remote credentials are hidden. No directories are created or fetched.
        \\With a name, print just its absolute path. A duplicate selects the
        \\~/.homezick copy and warns on stderr. A missing name is an error.
        \\To change your current shell's directory, use cd "$(homezick list work)".
        ,
        .example = "list work",
    },
    .{
        .command = .open,
        .args = " <castle>",
        .aliases = &.{"cd"},
        .summary = "Start a shell in a castle",
        .description =
        \\Start an interactive shell at the castle root in either store.
        \\Set SHELL to an absolute executable path. Type exit to return.
        \\A child shell cannot change the directory of its parent. To move
        \\your current shell, use cd "$(homezick list work)".
        \\Dry-run prints the shell and path without launching it.
        ,
        .example = "open work",
    },
    .{
        .command = .link,
        .args = " <castle>",
        .summary = "Link a castle into your home",
        .description =
        \\Link entries from the castle's home/ into your home. Search
        \\~/.homezick/repos then ~/.homesick/repos. Duplicate names stop linking.
        \\Directories link as units. List shared directories in .homezick_subdir
        \\or .homesick_subdir to link their children. If both exist they must
        \\match exactly. Missing or unsafe paths stop linking.
        \\Correct links stay in place. At a conflict, y replaces the entry,
        \\including all contents of a directory. Enter skips it and q stops.
        ,
        .example = "link work",
    },
    .{
        .command = .unlink,
        .args = " <castle>",
        .summary = "Remove a castle's links",
        .description =
        \\Remove only links to this castle's current home/ entries, using the
        \\same .homezick_subdir or .homesick_subdir rules as link. A name in
        \\both ~/.homezick/repos and ~/.homesick/repos stops unlinking.
        \\Files, directories, other links
        \\and the castle stay in place. Missing destinations are safe to skip.
        \\Unlink before removing entries from the castle. Stale links outside
        \\the current layout are not discovered. Unsafe parent paths stop unlink.
        ,
        .example = "unlink work",
    },
    .{
        .command = .remove,
        .args = " <castle>",
        .aliases = &.{ "destroy", "rm" },
        .summary = "Remove owned links and a local clone",
        .description =
        \\Show the checkout and matching links, then ask before deleting them.
        \\Only a clean standalone clone with verified origin refs can be removed.
        \\Local changes, ignored files, stashes and uncertain backups stop removal.
        \\Use --dry-run for an offline preview. A real removal checks live refs
        \\and requires y or yes. EOF cancels. The remote is never deleted.
        ,
        .example = "remove work --dry-run",
    },
    .{
        .command = .update,
        .args = " <castle>",
        .aliases = &.{"pull"},
        .summary = "Fast-forward a clean castle",
        .description =
        \\Look in ~/.homezick/repos then ~/.homesick/repos. Duplicate names
        \\stop the update. Fetch the upstream from origin. If the castle is
        \\clean and strictly behind, fast-forward to the fetched commit.
        \\Equal tips need no changes. Local commits, uncommitted or untracked
        \\files, interrupted operations and unsafe overwrites block the update.
        \\Inspect problems with git status in the castle. No links are added
        \\or removed. The pull alias uses these same checks.
        ,
        .example = "update work",
    },
    .{
        .command = .migrate,
        .summary = "Move legacy castles and rename old manifests",
        .description =
        \\Preview all moves from ~/.homesick/repos to ~/.homezick/repos and
        \\rename root .homesick_subdir files in both stores to .homezick_subdir.
        \\Confirm to apply and retarget owned links. Collisions stop the plan.
        \\Tracked renames change Git status and may affect Ruby Homesick.
        \\Review with git status in each castle. Nothing is staged or committed.
        ,
        .example = "migrate --dry-run",
    },
    .{
        .command = .doctor,
        .summary = "Diagnose installation, dependencies and castle layout",
        .description =
        \\Inspect the running executable, PATH, HOME, castle stores, Git,
        \\shell, installer prerequisites and optional Ruby compatibility.
        \\All checks are read-only and offline. Diagnostic output remains
        \\visible with --quiet. Exit 0 when no actionable problems are found,
        \\1 for problems, or 2 for invalid usage. Optional warnings do not
        \\change the exit status. No repair or remote checks are performed.
        ,
        .example = "doctor",
    },
    .{
        .command = .version,
        .summary = "Print the installed version",
        .description =
        \\Print the full version tag built into this executable. This works
        \\offline and leaves your files untouched. Extra arguments are rejected.
        ,
        .example = "version",
    },
    .{
        .command = .help,
        .args = " [command]",
        .summary = "List commands or explain one",
        .description =
        \\Omit the command to list all commands or give one name or alias for
        \\details. Help reads no castles and changes no files. Unknown names
        \\and extra arguments produce a usage error.
        ,
        .example = "help add",
    },
};

pub fn guidance(name: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, name, "exec"))
        return "Ruby Homesick's 'exec' ran a command you supplied inside one castle.\n" ++
            "Homezick disables 'exec' because checkout contents can affect what runs.\n";
    if (std.mem.eql(u8, name, "exec_all"))
        return "Ruby Homesick's 'exec_all' ran a command you supplied across all castles.\n" ++
            "Homezick disables 'exec_all' because one mistake could affect every checkout.\n";
    if (std.mem.eql(u8, name, "rc"))
        return "Ruby Homesick's 'rc' evaluated Ruby from a castle's .homesickrc.\n" ++
            "Homezick disables 'rc' and never evaluates repository hooks.\nMove reviewed setup steps to a wrapper script you control\n" ++
            "that calls Homezick explicitly.\n";

    const examples = .{
        .{ "push", "If an upstream is configured, run 'git push'." },
        .{ "commit", "Review staged changes with 'git diff --cached', then run 'git commit' when ready." },
        .{ "track", "Ruby Homesick moved the file and linked it back. 'git add' alone cannot move it.\n" ++
            "Back up the file, then move it under home/ (for example, ~/.vimrc to home/.vimrc).\n" ++
            "Review the file before staging it with 'git add -- home/.vimrc'.\nThen run 'homezick link <castle>'." },
        .{ "diff", "Run 'git diff' to review unstaged changes." },
        .{ "status", "Run 'git status' to inspect the working tree." },
    };
    inline for (examples) |example| {
        if (std.mem.eql(u8, name, example[0]))
            return "'" ++ example[0] ++ "' is intentionally unsupported. Homezick leaves repository work to you.\n" ++
                "See https://xentek.github.io/homezick/commands/unsupported/ for details.\n" ++
                "First run 'homezick open <castle>'.\n" ++ example[1] ++ "\n";
    }
    return null;
}

pub const overview = blk: {
    @setEvalBranchQuota(20000);
    var text: []const u8 = "Usage: homezick <command>\n\n";
    for (entries) |entry| {
        const alias = if (entry.aliases.len != 0) " (alias " ++ entry.aliasText() ++ ")" else "";
        text = text ++ std.fmt.comptimePrint("  {s:<25} {s}{s}\n", .{ entry.syntax(), entry.summary, alias });
    }
    break :blk text ++ "\n" ++ placement ++ "\n" ++ quiet ++ "\n" ++
        "Add, new, open, link, unlink, remove, update and migrate: " ++ preview ++ "\nLink only: " ++ conflicts ++
        "\n-v and --version are deprecated. Use 'homezick version'.\n" ++
        "Homezick intentionally leaves push, commit, track, diff and status unsupported.\n" ++
        "See https://xentek.github.io/homezick/commands/unsupported/ for details.\n" ++
        "Homezick disables exec, exec_all and rc. Issues and PRs to implement them will be closed.\n" ++
        "Run 'homezick help <command>' for details.\n";
};

const Topic = struct {
    command: Command,
    usage: []const u8,
    detail: []const u8,
};

pub fn lookup(name: []const u8) ?Topic {
    inline for (entries) |entry| {
        const topic = comptime Topic{ .command = entry.command, .usage = entry.usage(), .detail = entry.detail() };
        if (std.mem.eql(u8, name, @tagName(entry.command))) return topic;
        inline for (entry.aliases) |alias| if (std.mem.eql(u8, name, alias)) return topic;
    }
    return null;
}
