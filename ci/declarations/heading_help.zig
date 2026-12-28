//! A subcommand under the heading that --help stands under: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    command: ?union(enum) { run: struct { fast: bool = false } } = null,
    pub const spec: ensign.Spec(@This()) = .{ .commands = .{ .run = .{ .section = "Options" } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
