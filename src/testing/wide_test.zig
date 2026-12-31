//! A declaration of hundreds of options, through every call that reads one:
//! none runs out of what the compiler allows a function at compile time.
const std = @import("std");
const ensign = @import("../ensign.zig");
const testing = std.testing;

const count = 300;

const Many = blk: {
    @setEvalBranchQuota(1_000_000);
    var names: [count][]const u8 = undefined;
    for (&names, 0..) |*name, n| name.* = std.fmt.comptimePrint("option_{d}", .{n});
    const nothing: ?u16 = null;
    break :blk @Struct(.auto, null, &names, &@splat(?u16), &@splat(.{ .default_value_ptr = &nothing }));
};

const Wide = struct {
    many: Many = .{},
    quiet: bool = false,
    files: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{ .name = "wide", .options = .{
        .many = .{ .prefix = "x-" },
        .files = .{ .positional = true },
    } };
};

const Program = struct {
    command: union(enum) { wide: Wide, other: struct { many: Many = .{} } },
    pub const spec: ensign.Spec(@This()) = .{ .name = "program" };
};

test "hundreds of options are read, written and shown" {
    const gpa = testing.allocator;
    var environ: std.process.Environ.Map = .init(gpa);
    defer environ.deinit();
    var origins: ensign.Origins(Wide) = undefined;
    const cli = (try ensign.parse(Wide, gpa, &.{ "--x-option-299=7", "a" }, .{ .environ = &environ, .origins = &origins })).parsed;
    defer ensign.free(Wide, gpa, &cli);
    try testing.expectEqual(7, cli.many.option_299);
    try testing.expectEqual(.command_line, origins.many.option_299);
    try testing.expectError(error.UnknownOption, ensign.parse(Wide, gpa, &.{"--x-option-300=7"}, .{}));

    var state: std.heap.ArenaAllocator = .init(gpa);
    defer state.deinit();
    try testing.expectEqualDeep(&[_][]const u8{ "--x-option-299=7", "a" }, try ensign.render(Wide, state.allocator(), cli));

    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try ensign.writeHelp(Program, &out.writer, .{});
    try ensign.writeMarkdown(Program, &out.writer, .{});
    try ensign.writeManPage(Program, &out.writer, .{});
    for (std.enums.values(ensign.Shell)) |shell| try ensign.writeCompletion(Program, shell, &out.writer, "program");
}

/// Compiled, never run: it would exit this program.
fn main(init: std.process.Init) void {
    const options = ensign.parseOrExit(Program, init);
    std.mem.doNotOptimizeAway(options);
}

test "a program with hundreds of options compiles" {
    std.mem.doNotOptimizeAway(&main);
}
