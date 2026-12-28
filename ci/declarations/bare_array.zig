//! An array that may be given without its values: refused, it takes all of them.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: [2]u8 = .{ 0, 0 },
    pub const spec: ensign.Spec(@This()) = .{ .bare = .{ .at = .{ 1, 1 } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
