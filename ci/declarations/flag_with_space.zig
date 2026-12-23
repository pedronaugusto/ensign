//! A help flag no shell can complete.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    x: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .help = .{ .long = "show help" } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
