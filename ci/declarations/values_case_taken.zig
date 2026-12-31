//! Two values of an enum that differ in case alone, read in any case.
const std = @import("std");
const ensign = @import("ensign");
const T = struct {
    unit: enum { m, M } = .m,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .unit = .{ .ignore_case = true } } };
};
export fn reject() bool {
    return if (ensign.parse(T, std.heap.page_allocator, &.{}, .{})) |_| true else |_| false;
}
