//! A subcommand option spelled like the negation of a global flag above it.
const std = @import("std");
const ensign = @import("ensign");
const Build = struct { no_cache: bool = false };
const T = struct {
    cache: bool = true,
    command: union(enum) { build: Build },
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .cache = .{ .global = true } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
