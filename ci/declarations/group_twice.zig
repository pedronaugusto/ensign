//! A heading declared twice: refused, it has one place and one text.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    port: u16 = 80,
    pub const spec: ensign.Spec(@This()) = .{ .groups = &.{ .{ .heading = "Network" }, .{ .heading = "Network", .help = "again" } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
