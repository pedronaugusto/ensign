//! A subcommand under the heading of an option: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    port: u16 = 80,
    command: ?union(enum) { run: struct { fast: bool = false } } = null,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .port = .{ .section = "Network" } }, .commands = .{ .run = .{ .section = "Network" } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
