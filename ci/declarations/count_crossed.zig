//! A list that takes at most fewer values than at least.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: []const u16 = &.{},
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .at = .{ .least = 3, .most = 2 } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
