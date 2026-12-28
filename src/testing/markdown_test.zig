//! The Markdown reference: a whole document, and the commands it covers.
const std = @import("std");
const ensign = @import("../ensign.zig");

const Tool = struct {
    quiet: bool = false,
    command: union(enum) {
        build: struct {
            jobs: u16 = 4,
            when: enum { auto, never } = .auto,
            files: []const []const u8 = &.{},
            pub const spec: ensign.Spec(@This()) = .{
                .about = "Build *everything*",
                .options = .{
                    .jobs = .{ .short = 'j', .value_name = "N", .env = "TOOL_JOBS", .help = "How many at once" },
                    .when = .{ .values = &.{.{ .name = "auto", .help = "As a terminal asks" }} },
                    .files = .{ .positional = true, .help = "What to build" },
                },
                .examples = &.{.{ .command = "tool build -j8 a.zig", .help = "Build one file." }},
            };
        },
        clean,
        debug: struct { command: union(enum) { dump } },
    },

    pub const spec: ensign.Spec(@This()) = .{
        .name = "tool",
        .version = "1.2.0",
        .about = "Build things",
        .description = "Reads the tree.\n\nThen builds it.",
        .options = .{ .quiet = .{ .short = 'q', .global = true, .help = "Say less" } },
        .commands = .{ .clean = .{ .help = "Remove what was built" }, .debug = .{ .hidden = true } },
        .groups = &.{.{ .heading = "Unused" }},
        .sections = &.{.{ .heading = "Exit status", .body = "0 on success,\n2 for a mistake." }},
    };
};

fn document(options: ensign.MarkdownOptions, buffer: []u8) ![]const u8 {
    var w: std.Io.Writer = .fixed(buffer);
    try ensign.writeMarkdown(Tool, &w, options);
    return w.buffered();
}

test "a reference holds the command and those below it that help lists" {
    var buffer: [8192]u8 = undefined;
    try std.testing.expectEqualStrings(
        \\# tool
        \\
        \\Build things
        \\
        \\```text
        \\tool [options] <command>
        \\```
        \\
        \\Reads the tree.
        \\
        \\Then builds it.
        \\
        \\## Commands
        \\
        \\- `build`
        \\
        \\  Build \*everything\*
        \\
        \\- `clean`
        \\
        \\  Remove what was built
        \\
        \\## Options
        \\
        \\- `-q, --quiet`
        \\
        \\  Say less
        \\
        \\- `-h, --help`
        \\
        \\  Print help
        \\
        \\- `-V, --version`
        \\
        \\  Print the version
        \\
        \\## Exit status
        \\
        \\0 on success,\
        \\2 for a mistake.
        \\
        \\## tool build
        \\
        \\Build \*everything\*
        \\
        \\```text
        \\tool build [options] [FILES]...
        \\```
        \\
        \\### Arguments
        \\
        \\- `[FILES]...`
        \\
        \\  What to build
        \\
        \\### Options
        \\
        \\- `-j, --jobs <N>`
        \\
        \\  How many at once \[default: 4\] \[env: TOOL_JOBS\]
        \\
        \\- `--when <WHEN>`
        \\
        \\  \[default: auto\]\
        \\  auto: As a terminal asks\
        \\  never
        \\
        \\- `-h, --help`
        \\
        \\  Print help
        \\
        \\### Global options
        \\
        \\- `-q, --quiet`
        \\
        \\  Say less
        \\
        \\### Examples
        \\
        \\Build one file.
        \\
        \\```text
        \\tool build -j8 a.zig
        \\```
        \\
        \\## tool clean
        \\
        \\Remove what was built
        \\
        \\```text
        \\tool clean [options]
        \\```
        \\
        \\### Options
        \\
        \\- `-h, --help`
        \\
        \\  Print help
        \\
        \\### Global options
        \\
        \\- `-q, --quiet`
        \\
        \\  Say less
        \\
    , try document(.{}, &buffer));
}

test "a reference of one command, at the level asked for" {
    var buffer: [8192]u8 = undefined;
    const one = try document(.{ .name = "other", .command = &.{"build"}, .level = 6 }, &buffer);
    try std.testing.expect(std.mem.startsWith(u8, one, "###### other build\n\nBuild \\*everything\\*\n"));
    try std.testing.expect(std.mem.find(u8, one, "\n###### Options\n") != null);
    try std.testing.expect(std.mem.find(u8, one, "#######") == null);
    const root = try document(.{ .below = false }, &buffer);
    try std.testing.expect(std.mem.endsWith(u8, root, "2 for a mistake.\n"));
    // A hidden command is written where it is asked for, with those below it.
    const hidden = try document(.{ .command = &.{"debug"} }, &buffer);
    try std.testing.expect(std.mem.find(u8, hidden, "\n## tool debug dump\n") != null);
    try std.testing.expectError(error.UnknownCommand, document(.{ .command = &.{"nothing"} }, &buffer));
}
