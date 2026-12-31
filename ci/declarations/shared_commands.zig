//! A struct of options that holds subcommands.
const std = @import("std");
const ensign = @import("ensign");
const T = struct { db: struct { command: ?union(enum) { run } = null } = .{} };
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
