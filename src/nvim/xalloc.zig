//! nvim's allocator (memory.c) for Zig code linked into nvim.
//!
//! Like `xmalloc()` it never fails: when memory runs out nvim frees what it can and otherwise
//! exits. Memory from it can be freed by C with `xfree()` and the other way around.

const std = @import("std");
const Alignment = std.mem.Alignment;

extern fn xmalloc(size: usize) *anyopaque;
extern fn xrealloc(ptr: ?*anyopaque, size: usize) *anyopaque;
extern fn xfree(ptr: ?*anyopaque) void;

/// What malloc() guarantees. Larger alignments are refused.
const max_alignment: Alignment = .of(std.c.max_align_t);

pub const allocator: std.mem.Allocator = .{
    .ptr = undefined,
    .vtable = &.{
        .alloc = alloc,
        .resize = std.mem.Allocator.noResize,
        .remap = remap,
        .free = free,
    },
};

fn alloc(_: *anyopaque, len: usize, alignment: Alignment, _: usize) ?[*]u8 {
    if (alignment.compare(.gt, max_alignment)) return null;
    return @ptrCast(xmalloc(len));
}

fn remap(_: *anyopaque, memory: []u8, alignment: Alignment, new_len: usize, _: usize) ?[*]u8 {
    if (alignment.compare(.gt, max_alignment)) return null;
    return @ptrCast(xrealloc(memory.ptr, new_len));
}

fn free(_: *anyopaque, memory: []u8, _: Alignment, _: usize) void {
    xfree(memory.ptr);
}
