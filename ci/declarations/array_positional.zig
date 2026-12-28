//! An array as a positional: refused, each of its values is a positional of its own.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    at: [2]u8,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .at = .{ .positional = true } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
