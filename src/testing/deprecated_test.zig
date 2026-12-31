//! Options and subcommands that are deprecated: read as before, shown
//! nowhere, and each use of one a warning, once.
const std = @import("std");
const ensign = @import("../ensign.zig");
const support = @import("support.zig");

const Pack = struct {
    level: u8 = 1,
    pub const spec: ensign.Spec(@This()) = .{ .about = "Pack a folder" };
};

const Cli = struct {
    output: []const u8 = "",
    out: []const u8 = "",
    quick: bool = false,
    command: ?union(enum) { pack: Pack, zip: Pack } = null,

    pub const spec: ensign.Spec(@This()) = .{
        .name = "tool",
        .options = .{
            .out = .{ .short = 'o', .env = "TOOL_OUT", .deprecated = "use --output" },
            .quick = .{ .global = true, .deprecated = "it is always quick" },
        },
        .commands = .{ .zip = .{ .deprecated = "use pack" } },
    };
};

/// The warnings `args` give, a line each.
fn warnings(args: []const []const u8, environ: ?*const std.process.Environ.Map, out: []u8) ![]const u8 {
    var list: std.ArrayList(ensign.Warning) = .empty;
    defer list.deinit(std.testing.allocator);
    _ = try support.parsedWith(Cli, args, .{ .warnings = &list, .environ = environ });
    var w: std.Io.Writer = .fixed(out);
    for (list.items) |warning| try warning.write(&w, .{});
    return w.buffered();
}

test "a deprecated option and a deprecated subcommand are read, each with a warning" {
    var buffer: [512]u8 = undefined;
    try std.testing.expectEqualStrings("x", (try support.parsed(Cli, &.{"--out=x"})).out);
    try std.testing.expectEqualStrings("", try warnings(&.{ "--output=x", "pack" }, null, &buffer));
    // Once, however often it is given and spelled.
    try std.testing.expectEqualStrings("tool: '--out' is deprecated: use --output\n", try warnings(&.{ "--out=x", "-o", "y" }, null, &buffer));
    try std.testing.expectEqualStrings("tool: 'zip' is deprecated: use pack\ntool: '--quick' is deprecated: it is always quick\n", try warnings(&.{ "zip", "--quick" }, null, &buffer));
}

test "a deprecated option's variable is named in its warning" {
    var env = try support.environ(&.{.{ "TOOL_OUT", "x" }});
    defer env.deinit();
    var buffer: [512]u8 = undefined;
    try std.testing.expectEqualStrings("tool: '--out', which TOOL_OUT gives, is deprecated: use --output\n", try warnings(&.{}, &env, &buffer));
    try std.testing.expectEqualStrings("tool: '--out' is deprecated: use --output\n", try warnings(&.{"--out=y"}, &env, &buffer));
}

test "what is deprecated is in no help, no completion and no suggestion" {
    var buffer: [16 * 1024]u8 = undefined;
    const page = try support.helpPage(Cli, &.{"--help"}, 80, &buffer);
    for ([_][]const u8{ "--out ", "quick", "zip", "TOOL_OUT" }) |word| try std.testing.expect(std.mem.find(u8, page, word) == null);
    try support.fails(Cli, &.{"--quic"}, error.UnknownOption, "tool: unknown option '--quic'");
}

test "warnings the caller holds are its own to release when parsing fails" {
    var list: std.ArrayList(ensign.Warning) = .empty;
    defer list.deinit(std.testing.allocator);
    try std.testing.expectError(error.UnknownOption, ensign.parse(Cli, std.testing.allocator, &.{ "--out=x", "--nothing" }, .{ .warnings = &list }));
    try std.testing.expectEqual(1, list.items.len);
}

test "a warning in colour" {
    var list: std.ArrayList(ensign.Warning) = .empty;
    defer list.deinit(std.testing.allocator);
    _ = try support.parsedWith(Cli, &.{"--out=x"}, .{ .warnings = &list });
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try list.items[0].write(&w, .{ .color = true });
    try std.testing.expectEqualStrings("\x1b[1;33mtool:\x1b[0m '--out' is deprecated: use --output\n", w.buffered());
}
