const std = @import("std");

pub fn build(b: *std.Build) !void {
    const tag = b.option([]const u8, "tag", "Release tag, e.g. v0.0.0") orelse "v0.0.0";
    if (!std.mem.startsWith(u8, tag, "v")) return error.InvalidReleaseTag;
    _ = try std.SemanticVersion.parse(tag[1..]);
    const options = b.addOptions();
    options.addOption([]const u8, "version", tag[1..]);

    const module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
    });
    module.addOptions("build_options", options);
    const exe = b.addExecutable(.{ .name = "homesick", .root_module = module });
    b.installArtifact(exe);

    const tests = b.addRunArtifact(b.addTest(.{ .root_module = module }));
    const smoke = b.addSystemCommand(&.{"sh"});
    smoke.addFileArg(b.path("tests/smoke.sh"));
    smoke.addArtifactArg(exe);
    smoke.addArg(tag[1..]);
    const test_step = b.step("test", "Run unit and CLI smoke tests");
    test_step.dependOn(&tests.step);
    test_step.dependOn(&smoke.step);
}
