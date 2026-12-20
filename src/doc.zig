const std = @import("std");
const lint = @import("lint.zig");

/// Regenerate the help files and Lua meta files that are committed to the source tree.
pub fn addSteps(
    b: *std.Build,
    nvim_exe_install: *std.Build.Step.InstallArtifact,
    parsers: *std.Build.Step,
    eval_funcs_metadata: std.Build.LazyPath,
    gen_runtime: *std.Build.Step.WriteFile,
) void {
    const doc_vim = b.step("doc-vim", "Generate API and Lua help from source comments");
    doc_vim.dependOn(&lint.nvimGen(b, nvim_exe_install, parsers, &.{"src/gen/gen_vimdoc.lua"}).step);

    const doc_eval = b.step("doc-eval", "Generate function, option and v: variable docs");
    const eval_run = lint.nvimGen(b, nvim_exe_install, parsers, &.{"src/gen/gen_eval_files.lua"});
    eval_run.addFileArg(eval_funcs_metadata);
    eval_run.addFileArg(gen_runtime.getDirectory().path(b, "doc/tags"));
    doc_eval.dependOn(&eval_run.step);

    const doc = b.step("doc", "Run doc-vim and doc-eval");
    doc.dependOn(doc_vim);
    doc.dependOn(doc_eval);
}
