//! A rule that holds at the value of a list: refused, a list has no one value.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    key: ?[]const u8 = null,
    ci: bool = false,
    tags: []const []const u8 = &.{},
    pub const spec: ensign.Spec(@This()) = .{ .requires = &.{.{ .option = .ci, .needs = &.{.key}, .when = .{ .tags = &.{"a"} } }} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
