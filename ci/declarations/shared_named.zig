//! A struct of options that names a program.
const std = @import("std");
const ensign = @import("ensign");
const Db = struct {
    host: []const u8 = "",
    pub const spec: ensign.Spec(@This()) = .{ .name = "db" };
};
const T = struct { db: Db = .{} };
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
