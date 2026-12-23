//! Core editor state that used to live in `v:` variables.
//!
//! This is the source of truth: core C code reads and writes it here. While Vimscript exists the
//! `v:` variables mirror it; every change calls back into eval/vars.c to update them. The mirror
//! goes away with the interpreter.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;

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

/// String state. Each value is a copy owned here and freed when replaced; `get()` lends it out
/// until the next `set()` of the same string.
pub const Str = enum(c_int) {
    /// `v:servername`: the primary server address.
    servername,
    /// `v:progpath`: absolute path of the nvim executable.
    progpath,
    /// `v:operator`: the pending operator.
    operator,
    /// `v:termresponse`: the last terminal response.
    termresponse,
    /// `v:errmsg`: the last error message.
    errmsg,
    /// `v:scrollstart`: where the screen first scrolled.
    scrollstart,
    /// `v:warningmsg`: the last warning message.
    warningmsg,
    /// `v:statusmsg`: the last status message.
    statusmsg,
    /// `v:this_session`: the file of the last `:mksession`.
    this_session,
    /// `v:progname`: the name nvim was started with.
    progname,
    /// `v:lang`: the locale for messages.
    lang,
    /// `v:lc_time`: the locale for time messages.
    lc_time,
    /// `v:ctype`: the locale for character types.
    ctype,
    /// `v:collate`: the locale for collation order.
    collate,
    /// `v:swapcommand`: the Normal mode command to run after the file being edited opens.
    swapcommand,
};

pub const Strings = struct {
    values: std.EnumArray(Str, ?[:0]u8) = .initFill(null),

    pub fn get(self: *const Strings, s: Str) [:0]const u8 {
        return self.values.get(s) orelse "";
    }

    /// Store a copy of `value`, or clear the string when it is null.
    pub fn set(self: *Strings, gpa: Allocator, s: Str, value: ?[]const u8) Allocator.Error!void {
        // Copy before freeing: `value` may point into the old string.
        const new = if (value) |v| try gpa.dupeSentinel(u8, v, 0) else null;
        if (self.values.get(s)) |old| gpa.free(old);
        self.values.set(s, new);
    }

    pub fn deinit(self: *Strings, gpa: Allocator) void {
        for (&self.values.values) |*v| {
            if (v.*) |old| gpa.free(old);
            v.* = null;
        }
    }
};

/// Boolean state.
pub const Flag = enum(c_int) {
    /// `v:testing`: running tests, set by test scripts.
    testing,
    /// `v:cascading`: multicursor is replaying an edit on the other cursors.
    cascading,
    /// `v:vim_did_init`: startup scripts have run, plugins are next.
    vim_did_init,
    /// `v:vim_did_enter`: startup is done, just before VimEnter.
    vim_did_enter,
};

/// Number state.
pub const Num = enum(c_int) {
    /// `v:shell_error`: exit status of the last shell command.
    shell_error,
    /// `v:starttime`: when nvim started, in ns.
    starttime,
    /// `v:useractive`: when the user last typed, in ns.
    useractive,
};

/// Argument lists, copied and owned here.
pub const ArgList = enum(c_int) {
    /// `v:argv`: the command line nvim was started with.
    start,
    /// `v:argf`: the full paths of the file arguments.
    files,
};

/// An argument list, copied and owned here.
pub const Args = struct {
    items: [][*:0]u8 = &.{},

    pub fn set(self: *Args, gpa: Allocator, argv: []const [*:0]const u8) Allocator.Error!void {
        const items = try gpa.alloc([*:0]u8, argv.len);
        var done: usize = 0;
        errdefer {
            for (items[0..done]) |a| gpa.free(std.mem.span(a));
            gpa.free(items);
        }
        for (argv, items) |a, *item| {
            item.* = try gpa.dupeSentinel(u8, std.mem.span(a), 0);
            done += 1;
        }
        self.deinit(gpa);
        self.items = items;
    }

    pub fn deinit(self: *Args, gpa: Allocator) void {
        for (self.items) |a| gpa.free(std.mem.span(a));
        gpa.free(self.items);
        self.items = &.{};
    }
};

var cmd_count: Count = .{};
var exit_reason: ExitReason = .none;
var strings: Strings = .{};
var flags: std.EnumArray(Flag, bool) = .initFill(false);
var nums: std.EnumArray(Num, i64) = .initFill(0);
var arg_lists: std.EnumArray(ArgList, Args) = .initFill(.{});

const c = struct {
    const xalloc = @import("xalloc.zig").allocator;

    // eval/vars.c: update the `v:` mirror.
    extern fn vimvars_sync_count() void;
    extern fn vimvars_sync_exitreason() void;
    extern fn vimvars_sync_str(s: Str) void;
    extern fn vimvars_sync_flag(f: Flag) void;
    extern fn vimvars_sync_num(n: Num) void;
    extern fn vimvars_sync_args(l: ArgList) void;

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

    fn corestr_get(s: Str) callconv(.c) [*:0]const u8 {
        return strings.get(s);
    }

    /// `len < 0` means `value` is NUL-terminated.
    fn corestr_set(s: Str, value: ?[*]const u8, len: isize) callconv(.c) void {
        const v: ?[]const u8 = if (value) |p|
            (if (len < 0) std.mem.span(@as([*:0]const u8, @ptrCast(p))) else p[0..@intCast(len)])
        else
            null;
        strings.set(xalloc, s, v) catch unreachable; // xmalloc() doesn't fail
        vimvars_sync_str(s);
    }

    fn coreflag_get(f: Flag) callconv(.c) bool {
        return flags.get(f);
    }

    fn coreflag_set(f: Flag, value: bool) callconv(.c) void {
        flags.set(f, value);
        vimvars_sync_flag(f);
    }

    fn corenum_get(n: Num) callconv(.c) i64 {
        return nums.get(n);
    }

    fn corenum_set(n: Num, value: i64) callconv(.c) void {
        nums.set(n, value);
        vimvars_sync_num(n);
    }

    fn coreargs_set(l: ArgList, argv: [*]const [*:0]const u8, argc: c_int) callconv(.c) void {
        // xmalloc() doesn't fail
        arg_lists.getPtr(l).set(xalloc, argv[0..@intCast(argc)]) catch unreachable;
        vimvars_sync_args(l);
    }

    fn coreargs_get(l: ArgList, argc: *c_int) callconv(.c) [*]const [*:0]const u8 {
        const items = arg_lists.get(l).items;
        argc.* = @intCast(items.len);
        return items.ptr;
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
        @export(&c.corestr_get, .{ .name = "corestr_get" });
        @export(&c.corestr_set, .{ .name = "corestr_set" });
        @export(&c.coreflag_get, .{ .name = "coreflag_get" });
        @export(&c.coreflag_set, .{ .name = "coreflag_set" });
        @export(&c.corenum_get, .{ .name = "corenum_get" });
        @export(&c.corenum_set, .{ .name = "corenum_set" });
        @export(&c.coreargs_set, .{ .name = "coreargs_set" });
        @export(&c.coreargs_get, .{ .name = "coreargs_get" });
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

test Strings {
    const gpa = std.testing.allocator;
    var strs: Strings = .{};
    defer strs.deinit(gpa);

    try std.testing.expectEqualStrings("", strs.get(.errmsg));
    try strs.set(gpa, .errmsg, "E1: one");
    try std.testing.expectEqualStrings("E1: one", strs.get(.errmsg));
    try std.testing.expectEqualStrings("", strs.get(.servername));

    // A value taken from the old string itself.
    try strs.set(gpa, .errmsg, strs.get(.errmsg)[4..]);
    try std.testing.expectEqualStrings("one", strs.get(.errmsg));

    try strs.set(gpa, .errmsg, null);
    try std.testing.expectEqualStrings("", strs.get(.errmsg));
    try strs.set(gpa, .scrollstart, "");
    try std.testing.expectEqualStrings("", strs.get(.scrollstart));
}

test Args {
    const gpa = std.testing.allocator;
    var args: Args = .{};
    defer args.deinit(gpa);

    try args.set(gpa, &.{ "nvim", "-u", "NONE" });
    try std.testing.expectEqual(3, args.items.len);
    try std.testing.expectEqualStrings("-u", std.mem.span(args.items[1]));

    try args.set(gpa, &.{"nvim"}); // the old copy is freed
    try std.testing.expectEqual(1, args.items.len);
}
