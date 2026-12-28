//! Help for the values of an integer: refused, only an enum lists its values.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    level: u8 = 0,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .level = .{ .values = &.{.{ .name = "1" }} } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
