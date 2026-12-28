//! A help subcommand beside the program's own of that name: refused.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    command: ?union(enum) { help: struct {}, run: struct {} } = null,
    pub const spec: ensign.Spec(@This()) = .{ .help_command = .{} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
