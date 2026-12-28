//! An array of no values: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: [0]u8 = .{},
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
