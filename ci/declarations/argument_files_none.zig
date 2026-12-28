//! Argument files of no bytes: refused, that is none.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    fast: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .argument_files = .{ .max_bytes = 0, .max_depth = 1 } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
