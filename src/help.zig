const std = @import("std");

pub const Command = enum { add, link, unlink, update, version, help };

const Entry = struct {
    command: Command,
    args: []const u8 = "",
    alias: ?[]const u8 = null,
    planned: bool = false,
    summary: []const u8,
    description: []const u8,
    example: []const u8,

    fn syntax(comptime self: Entry) []const u8 {
        return @tagName(self.command) ++ self.args;
    }

    fn usage(comptime self: Entry) []const u8 {
        return "Usage: homesick " ++ self.syntax() ++ "\n";
    }

    fn detail(comptime self: Entry) []const u8 {
        const alias = if (self.alias) |name| "Alias: " ++ name ++ "\n" else "";
        const status = if (self.planned) "Planned command. This build exits with an error without making changes.\n\n" else "";
        return self.usage() ++ alias ++ "Flags: none\n\n" ++ status ++
            self.description ++ "\n\nExample: homesick " ++ self.example ++ "\n";
    }
};

const entries = [_]Entry{
    .{
        .command = .add,
        .args = " <git-repo> [castle]",
        .alias = "clone",
        .summary = "Clone a dotfiles repository",
        .description =
        \\Give a Git URL or local path. Homesick uses Git on PATH to clone into
        \\~/.homesick/repos. Omit the castle name to let Git choose it, or
        \\provide one directory name. Existing destinations are never replaced.
        \\Check your Git access if cloning fails. Adding a castle does not run
        \\.homesickrc or link files. Run homesick link separately.
        ,
        .example = "add https://github.com/example/dotfiles.git work",
    },
    .{
        .command = .link,
        .args = " <castle>",
        .summary = "Link a castle into your home",
        .description =
        \\Link entries from ~/.homesick/repos/<castle>/home into your home.
        \\Directories link as units. List shared directories in .homesick_subdir
        \\to link their children instead. Missing or unsafe paths stop linking.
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
        \\same .homesick_subdir rules as link. Files, directories, other links
        \\and the castle stay in place. Missing destinations are safe to skip.
        \\Unlink before removing entries from the castle. Stale links outside
        \\the current layout are not discovered. Unsafe parent paths stop unlink.
        ,
        .example = "unlink work",
    },
    .{
        .command = .update,
        .args = " <castle>",
        .alias = "pull",
        .planned = true,
        .summary = "Fast-forward a clean castle",
        .description =
        \\Give the name of an existing castle. Homesick will fetch its tracked
        \\branch from origin and fast-forward the checkout without relinking.
        \\Uncommitted changes, untracked files or unpushed commits block updates.
        ,
        .example = "update work",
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

pub const overview = blk: {
    @setEvalBranchQuota(20000);
    var text: []const u8 = "Usage: homesick <command>\n\n";
    for (entries) |entry| {
        const alias = if (entry.alias) |name| " (alias " ++ name ++ ")" else "";
        const status = if (entry.planned) " [planned]" else "";
        text = text ++ std.fmt.comptimePrint("  {s:<25} {s}{s}{s}\n", .{ entry.syntax(), entry.summary, alias, status });
    }
    break :blk text ++ "\nRun 'homesick help <command>' for details. Planned commands are unavailable.\n";
};

const Topic = struct {
    command: Command,
    usage: []const u8,
    detail: []const u8,
};

pub fn lookup(name: []const u8) ?Topic {
    inline for (entries) |entry| {
        if (std.mem.eql(u8, name, @tagName(entry.command)) or
            (entry.alias != null and std.mem.eql(u8, name, entry.alias.?)))
        {
            return comptime Topic{ .command = entry.command, .usage = entry.usage(), .detail = entry.detail() };
        }
    }
    return null;
}
