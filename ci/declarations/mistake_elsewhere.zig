//! A mistake in the arguments of a type that is no command of the program: refused.
const ensign = @import("ensign");
const Other = struct { fast: bool = false };
const T = struct { level: u8 = 0 };
export fn reject() usize {
    const v: T = .{};
    return ensign.mistake(T, &v, Other, .{ .other = "it cannot be" }).program.len;
}
