//! A rule that holds where an option is null: refused, no command line gives null.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    key: ?[]const u8 = null,
    ci: bool = false,
    level: ?u8 = null,
    pub const spec: ensign.Spec(@This()) = .{ .requires = &.{.{ .option = .ci, .needs = &.{.key}, .when = .{ .level = @as(?u8, null) } }} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
