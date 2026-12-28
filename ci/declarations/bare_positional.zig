//! A positional that may be given without a value: refused, it is its value.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    file: []const u8 = "",
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .file = .{ .positional = true } }, .bare = .{ .file = "-" } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
