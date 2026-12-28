//! Help for one value given twice: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    color: enum { auto, never } = .auto,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .color = .{ .values = &.{ .{ .name = "auto" }, .{ .name = "auto" } } } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
