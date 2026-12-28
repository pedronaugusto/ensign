//! What an option takes: a value that may be left out, and several values;
//! how each is parsed, written back, shown and completed.
const std = @import("std");
const ensign = @import("../ensign.zig");
const support = @import("support.zig");
const shells = @import("shells.zig");

const When = enum { auto, always, never };

const Show = struct {
    color: When = .auto,
    pager: ?[]const u8 = null,
    verbose: bool = false,
    shade: enum { dark, light } = .dark,

    pub const spec: ensign.Spec(@This()) = .{
        .name = "show",
        .options = .{
            .color = .{ .short = 'c', .value_name = "WHEN", .env = "SHOW_COLOR", .help = "When to colour" },
            .pager = .{ .short = 'p', .help = "Page the output" },
            .verbose = .{ .short = 'v' },
            .shade = .{ .positional = true },
        },
        .bare = .{ .color = .always, .pager = "less" },
    };
};

test "an option given without a value takes the declared one, and never the next argument" {
    try std.testing.expectEqual(When.auto, (try support.parsed(Show, &.{})).color);
    const bare = try support.parsed(Show, &.{ "--color", "light" });
    try std.testing.expectEqual(When.always, bare.color);
    try std.testing.expect(bare.shade == .light);
    try std.testing.expectEqual(When.never, (try support.parsed(Show, &.{"--color=never"})).color);
    try std.testing.expectEqual(When.never, (try support.parsed(Show, &.{"-cnever"})).color);
    try std.testing.expectEqual(When.never, (try support.parsed(Show, &.{"-c=never"})).color);
    const cluster = try support.parsed(Show, &.{ "-vc", "light" });
    try std.testing.expect(cluster.verbose and cluster.color == .always and cluster.shade == .light);
    try std.testing.expectEqualStrings("less", (try support.parsed(Show, &.{"-p"})).pager.?);
    try std.testing.expectEqualStrings("", (try support.parsed(Show, &.{"--pager="})).pager.?);
    // A later one replaces an earlier one, with a value or without.
    try std.testing.expectEqual(When.always, (try support.parsed(Show, &.{ "--color=never", "--color" })).color);
}

test "an option whose value may be left out refuses one that does not parse" {
    try support.fails(Show, &.{"--color="}, error.InvalidValue, "show: invalid value '' for '--color': expected one of auto, always, never");
    try support.fails(Show, &.{"-cv"}, error.InvalidValue, "show: invalid value 'v' for '--color': expected one of auto, always, never");
}

test "the variable of an option whose value may be left out holds a value" {
    var env = try support.environ(&.{.{ "SHOW_COLOR", "never" }});
    defer env.deinit();
    try std.testing.expectEqual(When.never, (try support.parsedWith(Show, &.{}, .{ .environ = &env })).color);
    try std.testing.expectEqual(When.always, (try support.parsedWith(Show, &.{"--color"}, .{ .environ = &env })).color);
}

test "help and the manual page show that a value may be left out, and what stands for it" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Show, &.{"--help"}, 200, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "  -c, --color[=<WHEN>]   When to colour [default: auto] [without a value: always] [env: SHOW_COLOR]") != null);
    try std.testing.expect(std.mem.find(u8, page, "  -p, --pager[=<PAGER>]  Page the output [without a value: less]\n") != null);
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.writeManPage(Show, &w, .{});
    try std.testing.expect(std.mem.find(u8, w.buffered(), "\\fB\\-c\\fR, \\fB\\-\\-color\\fR[=\\fI<WHEN>\\fR]\n") != null);
}

test "render writes the value of an option that may leave it out, and it parses back" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for ([_]Show{ .{}, .{ .color = .always, .pager = "less" }, .{ .color = .never, .pager = "", .shade = .light } }) |v| {
        const back = try support.parsed(Show, try ensign.render(Show, arena.allocator(), v));
        try std.testing.expectEqual(v.color, back.color);
        try std.testing.expectEqual(v.shade, back.shade);
        try std.testing.expectEqual(v.pager == null, back.pager == null);
        if (v.pager) |pager| try std.testing.expectEqualStrings(pager, back.pager.?);
    }
}

/// Runs `cases` in every shell that is installed.
fn completes(comptime T: type, name: []const u8, cases: []const shells.Case) !void {
    for (std.enums.values(ensign.Shell)) |shell| {
        shells.check(T, shell, name, cases) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}

test "every shell completes a value that is attached, and takes the next word for no value" {
    try completes(Show, "show", &.{
        .{ .line = "show --color=n", .want = "--color=never" },
        .{ .line = "show --color ", .want = "dark light" },
        .{ .line = "show -c ", .want = "dark light" },
        .{ .line = "show -vc l", .want = "light" },
        // What is attached to a short option is its value, not more of them.
        .{ .line = "show -cp ", .want = "dark light" },
    });
}

/// The program answers what the value completes to.
fn hosts(c: *ensign.Completion) ensign.Completion.Error!void {
    try c.add("alpha", "");
}

test "the program is asked about an attached value by a key of its own" {
    const Asked = struct {
        host: []const u8 = "",
        pub const spec: ensign.Spec(@This()) = .{ .options = .{ .host = .{ .complete = hosts } }, .bare = .{ .host = "local" } };
    };
    try std.testing.expect(ensign.completionRequest(Asked, "1::--host=", &.{""}).completer != null);
    try std.testing.expect(ensign.completionRequest(Asked, "1::--host", &.{""}).completer == null);
}

const Level = enum { low, very_high };

const Tune = struct {
    level: Level = .low,
    target: Level,
    pub const spec: ensign.Spec(@This()) = .{
        .name = "tune",
        .options = .{
            .level = .{ .short = 'l', .help = "How hard to try", .values = &.{.{ .name = "very-high", .help = "It's \\slow\\: \"hours\", $HOME `id` $(id)\tor more" }} },
            .target = .{ .positional = true, .values = &.{.{ .name = "low", .help = "The floor" }} },
        },
    };
};

test "help and the manual page give each value a line where values have help" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Tune, &.{"--help"}, 100, &buffer);
    try std.testing.expect(std.mem.find(u8, page,
        \\  <TARGET>             low: The floor
        \\                       very-high
        \\
    ) != null);
    try std.testing.expect(std.mem.find(u8, page,
        \\  -l, --level <LEVEL>  How hard to try [default: low]
        \\                       low
        \\                       very-high: It's
    ) != null);
    try std.testing.expect(std.mem.find(u8, page, "possible values") == null);
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.writeManPage(Tune, &w, .{});
    try std.testing.expect(std.mem.find(u8, w.buffered(), "low: The floor\n.br\nvery\\-high\n") != null);
}

test "scripts hold a value's help in their shell's own quotes, and offer the values" {
    const quoted = [_]struct { ensign.Shell, []const u8 }{
        .{ .zsh, "'very-high:It'\\''s \\slow\\: \"hours\", $HOME `id` $(id) or more'" },
        .{ .fish, "very-high 'It\\'s \\\\slow\\\\: \"hours\", $HOME `id` $(id) or more'" },
        .{ .powershell, "'very-high', 'It''s \\slow\\: \"hours\", $HOME `id` $(id) or more'" },
    };
    for (quoted) |q| {
        var w: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer w.deinit();
        try ensign.writeCompletion(Tune, q[0], &w.writer, "tune");
        try std.testing.expect(std.mem.find(u8, w.written(), q[1]) != null);
    }
    try completes(Tune, "tune", &.{
        .{ .line = "tune --level ", .want = "low very-high" },
        .{ .line = "tune -l v", .want = "very-high" },
        .{ .line = "tune ", .want = "low very-high" },
        .{ .line = "tune --level=v", .want = "--level=very-high" },
    });
}

const Plot = struct {
    at: ?[2]f32 = null,
    size: [2]u16 = .{ 80, 24 },
    marks: [3]enum { dot, cross } = @splat(.dot),
    span: ?[2][]const u8 = null,
    quiet: bool = false,
    name: ?[]const u8 = null,

    pub const spec: ensign.Spec(@This()) = .{
        .name = "plot",
        .options = .{
            .at = .{ .short = 'a', .value_name = "X Y", .help = "Where to draw" },
            .size = .{ .delimiter = 'x', .value_name = "W H", .env = "PLOT_SIZE" },
            .marks = .{ .short = 'm', .value_name = "MARK" },
            .quiet = .{ .short = 'q' },
            .name = .{ .positional = true },
        },
    };
};

test "an array option takes as many values as it holds" {
    try std.testing.expectEqual(null, (try support.parsed(Plot, &.{})).at);
    const spaced = try support.parsed(Plot, &.{ "--at", "1.5", "-2", "title" });
    try std.testing.expectEqual([2]f32{ 1.5, -2 }, spaced.at.?);
    try std.testing.expectEqualStrings("title", spaced.name.?);
    // The first may be attached; the rest are taken as they are.
    try std.testing.expectEqual([2]f32{ 3, 4 }, (try support.parsed(Plot, &.{ "--at=3", "4" })).at.?);
    try std.testing.expectEqual([2]f32{ 3, 4 }, (try support.parsed(Plot, &.{ "-qa3", "4" })).at.?);
    const text = try support.parsed(Plot, &.{ "--span", "--", "--at" });
    try std.testing.expectEqualStrings("--", text.span.?[0]);
    try std.testing.expectEqualStrings("--at", text.span.?[1]);
    // A later one replaces an earlier one whole.
    try std.testing.expectEqual([2]f32{ 5, 6 }, (try support.parsed(Plot, &.{ "--at", "1", "2", "--at", "5", "6" })).at.?);
}

test "an array option with a delimiter takes its values in one argument" {
    try std.testing.expectEqual([2]u16{ 100, 40 }, (try support.parsed(Plot, &.{ "--size", "100x40", "title" })).size);
    try std.testing.expectEqual([2]u16{ 100, 40 }, (try support.parsed(Plot, &.{"--size=100x40"})).size);
    var env = try support.environ(&.{.{ "PLOT_SIZE", "10x20" }});
    defer env.deinit();
    try std.testing.expectEqual([2]u16{ 10, 20 }, (try support.parsedWith(Plot, &.{}, .{ .environ = &env })).size);
}

test "an array option refuses too few values, too many and one that does not parse" {
    try support.fails(Plot, &.{"--at"}, error.MissingValue, "plot: '--at <X> <Y>' needs a value: a number");
    try support.fails(Plot, &.{ "--at", "1" }, error.MissingValue, "plot: '--at <X> <Y>' needs a value: a number");
    try support.fails(Plot, &.{ "--at", "1", "b" }, error.InvalidValue, "plot: invalid value 'b' for '--at': expected a number");
    try support.fails(Plot, &.{"--size=100"}, error.InvalidValue, "plot: invalid value '100' for '--size': expected 2 values with 'x' between");
    try support.fails(Plot, &.{"--size=1x2x3"}, error.InvalidValue, "plot: invalid value '1x2x3' for '--size': expected 2 values with 'x' between");
    try support.fails(Plot, &.{"--size=1x"}, error.InvalidValue, "plot: invalid value '' for '--size': expected an integer from 0 to 65535");
}

test "help names each value of an array option" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Plot, &.{"--help"}, 200, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "  -a, --at <X> <Y>  ") != null);
    try std.testing.expect(std.mem.find(u8, page, "      --size <W>x<H>  ") != null);
    try std.testing.expect(std.mem.find(u8, page, "[default: 80x24] [env: PLOT_SIZE]\n") != null);
    try std.testing.expect(std.mem.find(u8, page, "  -m, --marks <MARK> <MARK> <MARK>\n                            [default: dot dot dot] [possible values: dot, cross]\n") != null);
}

test "render writes an array option's values, and they parse back" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const v: Plot = .{ .at = .{ -1, 0.5 }, .size = .{ 1, 2 }, .marks = .{ .dot, .cross, .dot }, .span = .{ "-q", "--" }, .name = "n" };
    const args = try ensign.render(Plot, arena.allocator(), v);
    try std.testing.expectEqualStrings("--size=1x2", args[2]);
    const back = try support.parsed(Plot, args);
    try std.testing.expectEqual(v.at, back.at);
    try std.testing.expectEqual(v.size, back.size);
    try std.testing.expectEqual(v.marks, back.marks);
    try std.testing.expectEqualStrings("-q", back.span.?[0]);
    try std.testing.expectEqualStrings("--", back.span.?[1]);
    try std.testing.expect(!back.quiet);
    // One that reads a variable is written at its default too.
    const plain = try ensign.render(Plot, arena.allocator(), .{});
    try std.testing.expectEqual(1, plain.len);
    try std.testing.expectEqualStrings("--size=80x24", plain[0]);
}

test "every shell completes each value of an array option, and what follows the last" {
    try completes(Plot, "plot", &.{
        .{ .line = "plot --marks ", .want = "cross dot" },
        .{ .line = "plot --marks dot ", .want = "cross dot" },
        .{ .line = "plot -qm dot dot c", .want = "cross" },
        .{ .line = "plot --marks=dot dot ", .want = "cross dot" },
        .{ .line = "plot -mdot dot c", .want = "cross" },
        .{ .line = "plot --marks dot dot dot --q", .want = "--quiet" },
        .{ .line = "plot -mdot dot dot --q", .want = "--quiet" },
        .{ .line = "plot --size 1x2 --q", .want = "--quiet" },
    });
}
