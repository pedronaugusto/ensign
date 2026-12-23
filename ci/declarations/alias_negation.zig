//! An option spelled like the negation of a flag's alias.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    cache: bool = true,
    no_store: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .cache = .{ .aliases = &.{"store"} } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
