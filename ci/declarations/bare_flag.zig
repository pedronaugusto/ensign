//! A flag with a value for when it has none: refused, it never has one.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    fast: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .bare = .{ .fast = true } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
