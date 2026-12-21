//! Root of the Zig code linked into nvim.
//!
//! Each module exports its C functions; the C side declares them in a hand-written header.

comptime {
    _ = @import("errstate.zig");
}

test {
    _ = @import("errstate.zig");
}
