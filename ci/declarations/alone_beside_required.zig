//! An option given alone in a command that requires another.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    list: bool = false,
    file: []const u8,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .list = .{ .alone = true } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
