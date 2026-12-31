//! One word for two values of an enum.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    color: enum { auto, always } = .auto,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .color = .{ .values = &.{.{ .name = "always", .aliases = &.{"auto"} }} } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
