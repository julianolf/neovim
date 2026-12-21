//! Error and abort state of command execution.
//!
//! Ported from ex_eval.c. While Vimscript exists this also reads its exception state
//! (`did_throw`, `trylevel`); those go away with the interpreter.

const std = @import("std");
const builtin = @import("builtin");

/// `FAIL` from vim_defs.h.
const FAIL: c_int = 0;

/// The C globals (globals.h) the abort decision depends on.
pub const State = struct {
    did_emsg: bool,
    force_abort: bool,
    got_int: bool,
    did_throw: bool,
    trylevel: c_int,
    emsg_silent: c_int,
};

/// True when immediately aborting on error, or when an interrupt occurred or an exception was
/// thrown but not caught.
///
/// The first emsg() call temporarily resets `force_abort` until the throw point for error messages
/// is reached, so while an expression is cancelled after an aborting function call or a parse
/// error this keeps returning the same value. `got_int` is also set by interrupt().
pub fn isAborting(s: State) bool {
    return (s.did_emsg and s.force_abort) or s.got_int or s.did_throw;
}

/// True if a command with a subcommand that returned `retcode` should abort the script
/// processing: the error was not displayed yet inside a try block, or `isAborting()`.
pub fn shouldAbort(s: State, retcode: c_int) bool {
    return (retcode == FAIL and s.trylevel != 0 and s.emsg_silent == 0) or isAborting(s);
}

const c = struct {
    extern var did_emsg: c_int;
    extern var force_abort: bool;
    extern var got_int: bool;
    extern var did_throw: bool;
    extern var trylevel: c_int;
    extern var emsg_silent: c_int;

    fn state() State {
        return .{
            .did_emsg = did_emsg != 0,
            .force_abort = force_abort,
            .got_int = got_int,
            .did_throw = did_throw,
            .trylevel = trylevel,
            .emsg_silent = emsg_silent,
        };
    }

    fn aborting() callconv(.c) bool {
        return isAborting(state());
    }

    fn should_abort(retcode: c_int) callconv(.c) bool {
        return shouldAbort(state(), retcode);
    }
};

comptime {
    // The test binary has no C globals to link against.
    if (!builtin.is_test) {
        @export(&c.aborting, .{ .name = "aborting" });
        @export(&c.should_abort, .{ .name = "should_abort" });
    }
}

const idle: State = .{
    .did_emsg = false,
    .force_abort = false,
    .got_int = false,
    .did_throw = false,
    .trylevel = 0,
    .emsg_silent = 0,
};

test isAborting {
    try std.testing.expect(!isAborting(idle));

    var s = idle;
    s.did_emsg = true;
    try std.testing.expect(!isAborting(s)); // an error alone does not abort
    s.force_abort = true;
    try std.testing.expect(isAborting(s));

    s = idle;
    s.got_int = true;
    try std.testing.expect(isAborting(s));

    s = idle;
    s.did_throw = true;
    try std.testing.expect(isAborting(s));
}

test shouldAbort {
    const OK: c_int = 1;
    try std.testing.expect(!shouldAbort(idle, OK));
    try std.testing.expect(!shouldAbort(idle, FAIL)); // outside :try

    var s = idle;
    s.trylevel = 1;
    try std.testing.expect(shouldAbort(s, FAIL));
    try std.testing.expect(!shouldAbort(s, OK));
    s.emsg_silent = 1;
    try std.testing.expect(!shouldAbort(s, FAIL)); // :silent! inside :try

    s = idle;
    s.got_int = true;
    try std.testing.expect(shouldAbort(s, OK));
}
