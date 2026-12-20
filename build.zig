const std = @import("std");

pub fn build(b: *std.Build) !void {
    const tag = b.option([]const u8, "tag", "Release tag, e.g. v0.0.0") orelse "v0.0.0";
    if (!std.mem.startsWith(u8, tag, "v")) return error.InvalidReleaseTag;
    _ = try std.SemanticVersion.parse(tag[1..]);
    const options = b.addOptions();
    options.addOption([]const u8, "version", tag);

    const module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
    });
    module.addOptions("build_options", options);
    const coverage = b.option(bool, "coverage", "Measure line coverage with kcov on Linux") orelse false;
    const llvm: ?bool = if (coverage) true else null;
    const exe = b.addExecutable(.{ .name = "homesick", .root_module = module, .use_llvm = llvm });
    b.installArtifact(exe);

    const unit = b.addTest(.{ .root_module = module, .use_llvm = llvm });
    const test_step = b.step("test", "Run unit and CLI smoke tests");
    if (coverage) {
        const report = b.addSystemCommand(&.{"python3"});
        report.addFileArg(b.path("tests/coverage.py"));
        report.addArtifactArg(unit);
        report.addArtifactArg(exe);
        report.addArg(tag);
        report.has_side_effects = true;
        test_step.dependOn(&report.step);
        return;
    }

    const tests = b.addRunArtifact(unit);
    const smoke = b.addSystemCommand(&.{"sh"});
    smoke.addFileArg(b.path("tests/smoke.sh"));
    smoke.addArtifactArg(exe);
    smoke.addArg(tag);
    test_step.dependOn(&tests.step);
    test_step.dependOn(&smoke.step);
}
