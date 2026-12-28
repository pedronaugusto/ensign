//! Argument files declared by a subcommand: refused, they are the whole command line's.
const std = @import("std");
const ensign = @import("ensign");
const Sub = struct {
    fast: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .argument_files = .{ .max_bytes = 1024, .max_depth = 1 } };
};
const T = struct {
    command: ?union(enum) { sub: Sub } = null,
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
