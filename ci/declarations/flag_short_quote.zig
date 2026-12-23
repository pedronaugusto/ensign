//! A version flag whose short name a shell reads as a quote.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    x: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .version = "1", .version_flag = .{ .long = "version", .short = '\'' } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
