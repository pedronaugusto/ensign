//! A subcommand under the heading that the global options of the commands above have: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    command: ?union(enum) { run: struct { fast: bool = false } } = null,
    pub const spec: ensign.Spec(@This()) = .{ .commands = .{ .run = .{ .section = "Global options" } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
