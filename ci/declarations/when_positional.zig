//! A rule that holds at the value of a positional: refused, rules are between options.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    key: ?[]const u8 = null,
    ci: bool = false,
    file: []const u8 = "",
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .file = .{ .positional = true } }, .requires = &.{.{ .option = .ci, .needs = &.{.key}, .when = .{ .file = "a" } }} };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
