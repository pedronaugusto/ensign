//! A relation that names a struct of options where it means one of them.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    json: bool = false,
    db: struct { host: []const u8 = "" } = .{},
    pub const spec: ensign.Spec(@This()) = .{ .conflicts = &.{&.{ .json, .db }} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
