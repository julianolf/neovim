const std = @import("std");
const LazyPath = std.Build.LazyPath;

pub fn testStep(b: *std.Build, kind: []const u8, nvim_bin: *std.Build.Step.Compile, config_dir: LazyPath, include_path: ?[]const LazyPath, passthru: bool) !*std.Build.Step.Run {
    const test_step = b.addRunArtifact(nvim_bin);
    test_step.addArg("-l");
    test_step.addFileArg(b.path("./test/runner.lua"));
    if (include_path) |paths| {
        for (paths) |path| {
            test_step.addPrefixedDirectoryArg("-I", path);
        }
    }
    test_step.addPrefixedDirectoryArg("-P", b.graph.path(.install_prefix, ""));
    // The XDG dir is also the CWD (see test/runner.lua).
    const xdg_subdir = "Xtest_xdg";
    const xdg_dir = b.graph.path(.install_prefix, xdg_subdir);
    test_step.addPrefixedDirectoryArg("-X", xdg_dir);
    test_step.setCwd(xdg_dir);
    const empty_dir = b.addWriteFiles();
    _ = empty_dir.add(".touch", ""); // Installing an empty dir creates nothing.
    const mkdir = b.addInstallDirectory(.{ .source_dir = empty_dir.getDirectory(), .install_dir = .prefix, .install_subdir = xdg_subdir });
    test_step.step.dependOn(&mkdir.step);
    test_step.addArg("-v");
    test_step.addArg(b.fmt("--helper=./test/{s}/preload.lua", .{kind}));
    test_step.addPrefixedFileArg("--lpath=", config_dir.path(b, "?.lua")); // FULING: not a real file but works anyway?
    test_step.addArg(b.fmt("--default-path=./test/{s}", .{kind}));
    if (passthru) test_step.addPassthruArgs();
    // No environ_map: it would freeze the environment into the cached configure result, and
    // test/runner.lua reads TEST_FILE, TEST_JOBS, etc. at run time. The runner sets NVIM_TEST and
    // VIMRUNTIME itself.

    return test_step;
}

pub fn test_steps(b: *std.Build, nvim_bin: *std.Build.Step.Compile, depend_on: *std.Build.Step, config_dir: LazyPath, unit_paths: []const LazyPath) !void {
    const functional_tests = try testStep(b, "functional", nvim_bin, config_dir, null, true);
    functional_tests.step.dependOn(depend_on);

    const functionaltest_step = b.step("functionaltest", "run functional tests");
    functionaltest_step.dependOn(&functional_tests.step);

    const benchmarks = try testStep(b, "benchmark", nvim_bin, config_dir, null, true);
    benchmarks.step.dependOn(depend_on);
    const benchmark_step = b.step("benchmark", "run benchmarks");
    benchmark_step.dependOn(&benchmarks.step);

    const unit_tests = try testStep(b, "unit", nvim_bin, config_dir, unit_paths, true);
    unit_tests.step.dependOn(depend_on);

    const unittest_step = b.step("unittest", "run unit tests");
    unittest_step.dependOn(&unit_tests.step);

    // Both suites run in the same directory, so run them one after the other.
    const all_unit = try testStep(b, "unit", nvim_bin, config_dir, unit_paths, false);
    all_unit.step.dependOn(depend_on);
    const all_functional = try testStep(b, "functional", nvim_bin, config_dir, null, false);
    all_functional.step.dependOn(&all_unit.step);
    const test_step = b.step("test", "run unit, Zig and functional tests");
    test_step.dependOn(&all_functional.step);
}
