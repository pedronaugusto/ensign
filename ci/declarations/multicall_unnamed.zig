//! A program of several names that does not say its own.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    command: ?union(enum) { list, head } = null,
    pub const spec: ensign.Spec(@This()) = .{ .multicall = true };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
