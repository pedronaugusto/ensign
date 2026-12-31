//! One struct of options held twice under the same names.
const std = @import("std");
const ensign = @import("ensign");
const Db = struct { host: []const u8 = "" };
const T = struct { from: Db = .{}, to: Db = .{} };
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
