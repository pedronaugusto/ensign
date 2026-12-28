//! An option under a heading that no group has: refused, a misspelled one would make a second.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    port: u16 = 80,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .port = .{ .section = "Netwerk" } }, .groups = &.{.{ .heading = "Network" }} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
