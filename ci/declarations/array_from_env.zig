//! An array from a variable with nothing between its values: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: [2]u8 = .{ 0, 0 },
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .at = .{ .env = "AT" } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
