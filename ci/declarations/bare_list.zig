//! A list that may be given without a value: refused, no value and none given would look alike.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    tags: []const []const u8 = &.{},
    pub const spec: ensign.Spec(@This()) = .{ .bare = .{ .tags = &.{"all"} } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
