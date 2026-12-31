//! The fewest values of an option that holds one.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    level: u8 = 0,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .level = .{ .least = 2 } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
