//! A struct of options that may be null.
const std = @import("std");
const ensign = @import("ensign");
const T = struct { db: ?struct { host: []const u8 = "" } = null };
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
