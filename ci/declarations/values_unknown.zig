//! Help for a value the enum does not have: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    color: enum { auto, never } = .auto,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .color = .{ .values = &.{.{ .name = "always" }} } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
