const std = @import("std");
const gen = @import("gen/gen_steps.zig");

pub fn lintSources(
    b: *std.Build,
    nvim_sources: []gen.SourceItem,
    nvim_headers: [][]u8,
) !std.ArrayList([]const u8) {
    var lint_sources: std.ArrayList([]const u8) = try .initCapacity(b.allocator, 0);
    for (nvim_sources) |source| {
        try lint_sources.append(b.allocator, b.fmt("src/nvim/{s}", .{source.name}));
    }
    for (nvim_headers) |header| {
        try lint_sources.append(b.allocator, b.fmt("src/nvim/{s}", .{header}));
    }
    try lint_sources.append(b.allocator, "src/tee/tee.c");
    try lint_sources.append(b.allocator, "src/xxd/xxd.c");
    return lint_sources;
}

pub fn addSteps(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    nvim_exe_install: *std.Build.Step.InstallArtifact,
    nvim_sources: []gen.SourceItem,
    nvim_headers: [][]u8,
    ci_build: bool,
    include_path: []std.Build.LazyPath,
    flags: []const []const u8,
    parsers: *std.Build.Step,
) !void {
    const lintc = b.step("lintc", "Lint C source");
    var lint_sources = try lintSources(b, nvim_sources, nvim_headers);
    defer lint_sources.deinit(b.allocator);
    const lintc_uncrustify = addLintcUncrustifyStep(b, lint_sources);
    lintc.dependOn(lintc_uncrustify);
    const lintc_clint = addLintcClintStep(b, nvim_exe_install, lint_sources, ci_build);
    lintc.dependOn(lintc_clint);
    const lintc_clang_tidy = b.step("lintc-clang-tidy", "Lint C source with clang-tidy");
    try clangTidy(b, lintc_clang_tidy, nvim_exe_install, target, lint_sources, include_path, flags, &.{});
    lintc.dependOn(lintc_clang_tidy);
    // Static analysis is too slow for lintc; CI runs it as its own job.
    const clang_analyzer = b.step("clang-analyzer", "Run the clang static analyzer on C source");
    const analyzer_checks = b.fmt("--checks=-*,clang-analyzer-*,{s}{s}", .{
        // To be enabled one by one once their warnings are fixed.
        "-clang-analyzer-core.FixedAddressDereference," ++
            "-clang-analyzer-core.NullDereference," ++
            "-clang-analyzer-core.UndefinedBinaryOperatorResult," ++
            "-clang-analyzer-core.uninitialized.Assign," ++
            "-clang-analyzer-optin.core.EnumCastOutOfRange," ++
            "-clang-analyzer-optin.performance.Padding," ++
            "-clang-analyzer-security.ArrayBound," ++
            "-clang-analyzer-security.insecureAPI.strcpy," ++
            "-clang-analyzer-unix.StdCLibraryFunctions," ++
            "-clang-analyzer-unix.Stream",
        if (target.result.os.tag.isDarwin()) ",-clang-analyzer-core.NonNullParamChecker" else "",
    });
    try clangTidy(b, clang_analyzer, nvim_exe_install, target, lint_sources, include_path, flags, &.{analyzer_checks});
    const formatc = try addFormatcStep(b, lint_sources);

    const lintlua = b.step("lintlua", "Check formatting of Lua source with stylua");
    stylua(b, lintlua, true);
    const lintsh = b.step("lintsh", "Lint shell scripts with shellcheck");
    try shellcheck(b, lintsh);
    const lintquery = b.step("lintquery", "Check tree-sitter queries with ts_query_ls");
    tsQueryLs(b, lintquery, parsers, true);

    const emmylua = b.step("emmylua-check", "Type-check the Lua runtime with emmylua_check");
    const emmylua_run = sideEffects(b.addSystemCommand(&.{ "emmylua_check", "runtime", "--config", ".emmyrc.json", "--warnings-as-errors" }), b);
    emmylua.dependOn(&emmylua_run.step);

    const lintcommit = b.step("lintcommit", "Check commit messages since main");
    lintcommit.dependOn(&nvimLua(b, nvim_exe_install, parsers, &.{ "--clean", "-l", "scripts/lintcommit.lua", "main" }).step);
    const linterrcodes = b.step("linterrcodes", "Check error codes in source and docs");
    linterrcodes.dependOn(&nvimLua(b, nvim_exe_install, parsers, &.{ "--clean", "-l", "scripts/linterrcodes.lua" }).step);
    const lintdoc = b.step("lintdoc", "Validate help files");
    lintdoc.dependOn(&nvimGen(b, nvim_exe_install, parsers, &.{"scripts/lintdoc.lua"}).step);
    const lintdocurls = b.step("lintdocurls", "Validate help files and their URLs");
    lintdocurls.dependOn(&nvimGen(b, nvim_exe_install, parsers, &.{ "scripts/lintdoc.lua", "true" }).step);

    const lintzig = b.step("lintzig", "Check formatting of Zig source with zig fmt");
    lintzig.dependOn(&b.addFmt(.{ .paths = &zig_paths(b), .check = true }).step);

    const lint_all = b.step("lint", "Run lintc, lintlua, lintsh, lintquery and lintzig");
    lint_all.dependOn(lintc);
    lint_all.dependOn(lintlua);
    lint_all.dependOn(lintsh);
    lint_all.dependOn(lintquery);
    lint_all.dependOn(lintzig);

    const formatlua = b.step("formatlua", "Format Lua source with stylua");
    stylua(b, formatlua, false);
    const formatquery = b.step("formatquery", "Format tree-sitter queries with ts_query_ls");
    tsQueryLs(b, formatquery, parsers, false);

    const formatzig = b.step("formatzig", "Format Zig source with zig fmt");
    formatzig.dependOn(&b.addFmt(.{ .paths = &zig_paths(b) }).step);

    const format = b.step("format", "Run formatc, formatlua, formatquery and formatzig");
    format.dependOn(formatc);
    format.dependOn(formatlua);
    format.dependOn(formatquery);
    format.dependOn(formatzig);
}

fn zig_paths(b: *std.Build) [5]std.Build.LazyPath {
    return .{ b.path("build.zig"), b.path("build.zig.zon"), b.path("src"), b.path("test"), b.path("runtime/gen_runtime.zig") };
}

/// Mark a run step as always running in the source tree (it reads or writes source files that
/// zig does not track as inputs).
pub fn sideEffects(run: *std.Build.Step.Run, b: *std.Build) *std.Build.Step.Run {
    run.has_side_effects = true;
    run.setCwd(b.path("."));
    return run;
}

/// Runs the installed nvim (it finds the bundled parsers next to it) with `args`.
pub fn nvimLua(
    b: *std.Build,
    nvim_exe_install: *std.Build.Step.InstallArtifact,
    parsers: *std.Build.Step,
    args: []const []const u8,
) *std.Build.Step.Run {
    const run = std.Build.Step.Run.create(b, b.fmt("run nvim {s}", .{args[args.len - 1]}));
    run.addDirectoryArg2(b.graph.path(.install_bin, ""), .{ .suffix = b.fmt("/{s}", .{nvim_exe_install.artifact.out_filename}) });
    run.step.dependOn(&nvim_exe_install.step);
    run.step.dependOn(parsers);
    run.addArgs(args);
    const runtime = b.root.join(b.graph.arena, "runtime") catch @panic("OOM");
    run.setEnvironmentVariable("VIMRUNTIME", runtime.toString(b.graph.arena) catch @panic("OOM"));
    return sideEffects(run, b);
}

/// Runs a generator script like `nvim -u NONE -l src/gen/preload.lua <root> {args}`.
pub fn nvimGen(
    b: *std.Build,
    nvim_exe_install: *std.Build.Step.InstallArtifact,
    parsers: *std.Build.Step,
    args: []const []const u8,
) *std.Build.Step.Run {
    const root = b.root.toString(b.graph.arena) catch @panic("OOM");
    const all = std.mem.concat(b.graph.arena, []const u8, &.{ &.{ "-u", "NONE", "-l", "src/gen/preload.lua", root }, args }) catch @panic("OOM");
    return nvimLua(b, nvim_exe_install, parsers, all);
}

const stylua_dirs = [_][]const u8{ "runtime", "scripts", "src", "test", "contrib" };
// Ignored in .styluaignore, formatted with .stylua2.toml instead.
const stylua2_files = [_][]const u8{
    "test/functional/ui/decorations_spec.lua",
    "test/functional/ui/float_spec.lua",
    "test/functional/ui/multigrid_spec.lua",
};

fn stylua(b: *std.Build, step: *std.Build.Step, check: bool) void {
    const run = sideEffects(b.addSystemCommand(&.{ "stylua", "--respect-ignores" }), b);
    if (check) run.addArgs(&.{ "--color=always", "--check" });
    run.addArgs(&stylua_dirs);
    step.dependOn(&run.step);

    const run2 = sideEffects(b.addSystemCommand(&.{ "stylua", "--config-path", ".stylua2.toml" }), b);
    if (check) run2.addArgs(&.{ "--color=always", "--check" });
    run2.addArgs(&stylua2_files);
    step.dependOn(&run2.step);
}

fn shellcheck(b: *std.Build, step: *std.Build.Step) !void {
    const run = sideEffects(b.addSystemCommand(&.{ "shellcheck", "-x", "-a" }), b);
    const io = b.graph.io;
    for ([_][]const u8{ "scripts", "runtime/scripts" }) |dir_name| {
        // Reconfigure when a script is added or removed.
        b.dependOnDirectoryMetadata(b.path(dir_name));
        var dir = try b.root.openDir(io, dir_name, .{ .iterate = true });
        defer dir.close(io);
        var files: std.ArrayList([]const u8) = .empty;
        var iter = dir.iterate();
        while (try iter.next(io)) |entry| {
            if (entry.kind == .file and entry.name[0] != '.' and std.mem.endsWith(u8, entry.name, ".sh")) {
                try files.append(b.allocator, b.fmt("{s}/{s}", .{ dir_name, entry.name }));
            }
        }
        std.mem.sort([]const u8, files.items, {}, struct {
            fn lessThan(_: void, x: []const u8, y: []const u8) bool {
                return std.mem.lessThan(u8, x, y);
            }
        }.lessThan);
        run.addArgs(files.items);
    }
    step.dependOn(&run.step);
}

fn tsQueryLs(b: *std.Build, step: *std.Build.Step, parsers: *std.Build.Step, check: bool) void {
    const format = sideEffects(b.addSystemCommand(&.{ "ts_query_ls", "format", "runtime/queries" }), b);
    if (check) format.addArg("--check");
    step.dependOn(&format.step);
    if (!check) return;

    const compile = sideEffects(b.addSystemCommand(&.{ "ts_query_ls", "check", "runtime/queries", "--config" }), b);
    compile.addDecoratedDirectoryArg("{\"parser_install_directories\": [\"", b.graph.path(.install_lib, "nvim/parser"), "\"]}");
    compile.step.dependOn(parsers);
    step.dependOn(&compile.step);
}

fn addLintcUncrustifyStep(
    b: *std.Build,
    lint_sources: std.ArrayList([]const u8),
) *std.Build.Step {
    const lintc_uncrustify = b.step("lintc-uncrustify", "Check formatting of C source with uncrustify");
    const uncrustify = b.dependency("uncrustify", .{
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const uncrustify_exe = uncrustify.artifact("uncrustify");
    for (lint_sources.items) |file| {
        const run = b.addRunArtifact(uncrustify_exe);
        run.addArgs(&.{ "-c", "src/uncrustify.cfg", "-q", "--check" });
        run.addFileArg(b.path(file));
        run.expectExitCode(0);
        lintc_uncrustify.dependOn(&run.step);
    }
    return lintc_uncrustify;
}

fn clangTidy(
    b: *std.Build,
    step: *std.Build.Step,
    nvim_exe_install: *std.Build.Step.InstallArtifact,
    target: std.Build.ResolvedTarget,
    lint_sources: std.ArrayList([]const u8),
    include_path: []std.Build.LazyPath,
    flags: []const []const u8,
    args: []const []const u8,
) !void {
    var exclusions: std.ArrayList([]const u8) = try .initCapacity(b.allocator, 0);
    defer exclusions.deinit(b.allocator);
    try exclusions.appendSlice(b.allocator, &.{
        "src/nvim/eval/typval_encode.c.h",
        "src/nvim/api/ui_events.in.h",
        "src/xxd/xxd.c",
    });
    if (target.result.os.tag == .windows) {
        try exclusions.appendSlice(b.allocator, &.{
            "src/nvim/os/pty_proc_unix.h",
            "src/nvim/os/unix_defs.h",
        });
    } else {
        try exclusions.appendSlice(b.allocator, &.{
            "src/nvim/os/win_defs.h",
            "src/nvim/os/pty_proc_win.h",
            "src/nvim/os/pty_conpty_win.h",
            "src/nvim/os/os_win_console.h",
        });
    }

    outer: for (lint_sources.items) |file| {
        for (exclusions.items) |exclusion| {
            if (std.mem.eql(u8, exclusion, file)) continue :outer;
        }
        const run = b.addSystemCommand(&.{"clang-tidy"});
        run.step.dependOn(&nvim_exe_install.step);
        run.addFileArg(b.path(file));
        run.addArg("--quiet");
        run.addArgs(args);
        run.addArg("--"); // below are like compile command flags:
        for (flags) |f| run.addArg(f);
        for (include_path) |lp| run.addPrefixedDirectoryArg("-I", lp);
        run.expectStdOutEqual("");
        step.dependOn(&run.step);
    }
}

fn addLintcClintStep(
    b: *std.Build,
    // use InstallArtifact instead of nvim_exe so that cache is not busted
    // for every file to be linted
    nvim_exe_install: *std.Build.Step.InstallArtifact,
    lint_sources: std.ArrayList([]const u8),
    ci_build: bool,
) *std.Build.Step {
    const lintc_clint = b.step("lintc-clint", "Lint C source with clint");
    const exclusions = [_][]const u8{ "src/nvim/tui/terminfo_defs.h", "src/xxd/xxd.c" };

    outer: for (lint_sources.items) |file| {
        for (exclusions) |exclusion| {
            if (std.mem.endsWith(u8, file, exclusion)) continue :outer;
        }
        const run = std.Build.Step.Run.create(b, b.fmt("run clint for {s}", .{file}));
        // this is a bit of a hack. it would be nice if there is a variant of addFileArg which
        // depends only on the file's existence, but does not hash its contents
        run.addDirectoryArg2(b.graph.path(.install_bin, ""), .{ .suffix = b.fmt("/{s}", .{nvim_exe_install.artifact.out_filename}) });
        run.step.dependOn(&nvim_exe_install.step);
        run.addArgs(&.{ "-u", "NONE", "-l" });
        run.addFileArg(b.path("src/clint.lua"));
        if (ci_build) {
            run.addArg("--output=gh_action");
        } else {
            run.addArg("--output=vs7");
        }
        run.addFileArg(b.path(file));
        run.expectStdOutEqual("");
        lintc_clint.dependOn(&run.step);
    }
    return lintc_clint;
}

fn addFormatcStep(
    b: *std.Build,
    lint_sources: std.ArrayList([]const u8),
) !*std.Build.Step {
    const formatc = b.step("formatc", "Format C source with uncrustify");
    const uncrustify = b.dependency("uncrustify", .{
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const uncrustify_exe = uncrustify.artifact("uncrustify");

    const update = b.addUpdateSourceFiles();
    for (lint_sources.items) |file| {
        const run = b.addRunArtifact(uncrustify_exe);
        run.addArgs(&.{ "-c", "src/uncrustify.cfg", "-f" });
        run.addFileArg(b.path(file));
        run.addArg("-o");
        const output_name = try std.mem.replaceOwned(u8, b.allocator, file, "/", "-");
        const output = run.addOutputFileArg(output_name);
        update.addCopyFileToSource(output, file);
    }
    formatc.dependOn(&update.step);
    return formatc;
}
