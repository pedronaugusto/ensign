//! A list whose default holds more values than it takes.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: []const u16 = &.{ 1, 2, 3 },
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .at = .{ .most = 2 } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
