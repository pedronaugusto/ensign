//! Two names for three values: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: [3]u8 = .{ 0, 0, 0 },
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .at = .{ .value_name = "X Y" } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
