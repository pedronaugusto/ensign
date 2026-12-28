//! An option that holds null when it is given without a value: refused, absent looks the same.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    color: ?u8 = null,
    pub const spec: ensign.Spec(@This()) = .{ .bare = .{ .color = @as(?u8, null) } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
