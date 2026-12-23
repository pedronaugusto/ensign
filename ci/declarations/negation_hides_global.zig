//! A subcommand flag whose negation is spelled like a global option above it.
const std = @import("std");
const ensign = @import("ensign");
const Build = struct { cache: bool = true };
const T = struct {
    no_cache: bool = false,
    command: union(enum) { build: Build },
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .no_cache = .{ .global = true } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
