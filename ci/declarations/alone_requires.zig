//! An option given alone that needs another.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    list: bool = false,
    all: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .list = .{ .alone = true } }, .requires = &.{.{ .option = .list, .needs = &.{.all} }} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
