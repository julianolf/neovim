//! Core editor state that used to live in `v:` variables.
//!
//! This is the source of truth: core C code reads and writes it here. While Vimscript exists the
//! `v:` variables mirror it; every change calls back into eval/vars.c to update them. The mirror
//! goes away with the interpreter.

const std = @import("std");
const builtin = @import("builtin");

/// Counts of the last Normal mode command: `v:count`, `v:count1` and `v:prevcount`.
pub const Count = extern struct {
    count: i64 = 0,
    count1: i64 = 1,
    prevcount: i64 = 0,

    /// Store the count of a new command. With `set_prev` the old count becomes `prevcount`
    /// first.
    pub fn set(self: *Count, count: i64, count1: i64, set_prev: bool) void {
        if (set_prev) self.prevcount = self.count;
        self.count = count;
        self.count1 = count1;
    }
};

/// Why nvim is exiting: `v:exitreason`.
pub const ExitReason = enum(c_int) {
    /// Not exiting, or the exit was canceled.
    none,
    /// `:quit`, `:qall`, `:wq`, `ZZ`, `ZQ`, …
    quit,
    /// `:restart`, `ZR`.
    restart,
    /// `:restart!`, `[count]ZR`.
    restart_bang,

    pub fn name(self: ExitReason) [:0]const u8 {
        return switch (self) {
            .none => "",
            .quit => "quit",
            .restart => "restart",
            .restart_bang => "restart!",
        };
    }
};

var cmd_count: Count = .{};
var exit_reason: ExitReason = .none;

const c = struct {
    // eval/vars.c: update the `v:` mirror.
    extern fn vimvars_sync_count() void;
    extern fn vimvars_sync_exitreason() void;

    fn cmdcount_get() callconv(.c) Count {
        return cmd_count;
    }

    fn cmdcount_set(cnt: i64, cnt1: i64, set_prevcount: bool) callconv(.c) void {
        cmd_count.set(cnt, cnt1, set_prevcount);
        vimvars_sync_count();
    }

    fn cmdcount_restore(saved: Count) callconv(.c) void {
        cmd_count = saved;
        vimvars_sync_count();
    }

    fn exitreason_get() callconv(.c) ExitReason {
        return exit_reason;
    }

    fn exitreason_set(reason: ExitReason) callconv(.c) void {
        exit_reason = reason;
        vimvars_sync_exitreason();
    }

    fn exitreason_name(reason: ExitReason) callconv(.c) [*:0]const u8 {
        return reason.name();
    }
};

comptime {
    // The test binary has no C code to call back into.
    if (!builtin.is_test) {
        @export(&c.cmdcount_get, .{ .name = "cmdcount_get" });
        @export(&c.cmdcount_set, .{ .name = "cmdcount_set" });
        @export(&c.cmdcount_restore, .{ .name = "cmdcount_restore" });
        @export(&c.exitreason_get, .{ .name = "exitreason_get" });
        @export(&c.exitreason_set, .{ .name = "exitreason_set" });
        @export(&c.exitreason_name, .{ .name = "exitreason_name" });
    }
}

test "Count.set" {
    var cnt: Count = .{};
    try std.testing.expectEqual(Count{ .count = 0, .count1 = 1, .prevcount = 0 }, cnt);

    cnt.set(3, 3, true);
    try std.testing.expectEqual(Count{ .count = 3, .count1 = 3, .prevcount = 0 }, cnt);

    cnt.set(0, 1, false); // prevcount kept
    try std.testing.expectEqual(Count{ .count = 0, .count1 = 1, .prevcount = 0 }, cnt);

    cnt.set(5, 5, false);
    cnt.set(2, 2, true);
    try std.testing.expectEqual(Count{ .count = 2, .count1 = 2, .prevcount = 5 }, cnt);
}

test "ExitReason.name" {
    try std.testing.expectEqualStrings("", ExitReason.none.name());
    try std.testing.expectEqualStrings("quit", ExitReason.quit.name());
    try std.testing.expectEqualStrings("restart", ExitReason.restart.name());
    try std.testing.expectEqualStrings("restart!", ExitReason.restart_bang.name());
}
