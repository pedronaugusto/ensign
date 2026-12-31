//! An option nobody should use that everybody has to give.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    out: []const u8,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .out = .{ .deprecated = "use --output" } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
