//! A help subcommand where there is no other: refused, it would have nothing to tell of.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    fast: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .help_command = .{} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
