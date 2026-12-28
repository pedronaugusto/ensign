//! An array with a sentinel: refused, the command line gives none.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: [2:0]u8 = .{ 1, 1 },
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
