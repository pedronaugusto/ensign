//! The help subcommand under the options' heading: refused as any other is.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    command: ?union(enum) { run: struct { fast: bool = false } } = null,
    pub const spec: ensign.Spec(@This()) = .{ .help_command = .{ .section = "Options" } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
