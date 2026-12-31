//! Help and usage generated from the declaration and wrapped to a width.
const std = @import("std");
const ensign = @import("../ensign.zig");
const support = @import("support.zig");
const shake = @import("shakedown");

const Build = struct {
    release: bool = true,
    jobs: u16 = 0,
    target: []const u8,
    color: enum { auto, always, never } = .auto,
    secret: bool = false,
    include: []const []const u8 = &.{},
    files: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{
        .about = "Build the project",
        .description = "Builds every file given, or the whole project when none is.\nIncremental: what did not change is not rebuilt.",
        .options = .{
            .release = .{ .short = 'r', .help = "Optimize for speed, at the cost of a longer build and of debug information" },
            .jobs = .{ .short = 'j', .env = "APP_JOBS", .help = "Parallel jobs; 0 is one per core" },
            .target = .{ .value_name = "TRIPLE", .help = "The target to build for" },
            .color = .{ .section = "Output", .help = "When to colour" },
            .secret = .{ .hidden = true },
            .include = .{ .short = 'I', .value_name = "DIR", .hint = .directory, .help = "Look for headers here too", .section = "Output" },
            .files = .{ .positional = true, .help = "Files to build" },
        },
        .examples = &.{
            .{ .command = "app build -j8 --target x86_64-linux", .help = "Build for Linux with eight jobs." },
            .{ .command = "app build --no-release" },
        },
        .sections = &.{.{ .heading = "Exit status", .body = "0 when the build succeeds, 1 when it fails." }},
    };
};

const App = struct {
    verbose: u8 = 0,
    command: union(enum) { build: Build, clean },
    pub const spec: ensign.Spec(@This()) = .{
        .name = "app",
        .version = "0.3.0",
        .about = "Builds things",
        .options = .{ .verbose = .{ .short = 'v', .count = true, .global = true, .help = "Say more" } },
        .commands = .{ .clean = .{ .help = "Remove what was built", .aliases = &.{"c"} } },
    };
};

test "the root page" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(App, &.{"-h"}, 80, &buffer);
    try std.testing.expectEqualStrings(
        \\Builds things
        \\
        \\Usage: app [options] <command>
        \\
        \\Commands:
        \\  build             Build the project
        \\  clean, c          Remove what was built
        \\
        \\Options:
        \\  -v, --verbose...  Say more
        \\  -h, --help        Print help
        \\  -V, --version     Print the version
        \\
    , page);
}

test "a subcommand page, at 80 columns" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(App, &.{ "build", "--help" }, 80, &buffer);
    try std.testing.expectEqualStrings(
        \\Build the project
        \\
        \\Usage: app build [options] --target <TRIPLE> [FILES]...
        \\
        \\Builds every file given, or the whole project when none is.
        \\Incremental: what did not change is not rebuilt.
        \\
        \\Arguments:
        \\  [FILES]...              Files to build
        \\
        \\Options:
        \\  -r, --[no-]release      Optimize for speed, at the cost of a longer build and
        \\                          of debug information
        \\  -j, --jobs <JOBS>       Parallel jobs; 0 is one per core [default: 0]
        \\                          [env: APP_JOBS]
        \\      --target <TRIPLE>   The target to build for
        \\  -h, --help              Print help
        \\
        \\Output:
        \\      --color <COLOR>     When to colour [default: auto] [possible values: auto,
        \\                          always, never]
        \\  -I, --include <DIR>...  Look for headers here too
        \\
        \\Global options:
        \\  -v, --verbose...        Say more
        \\
        \\Examples:
        \\  app build -j8 --target x86_64-linux
        \\      Build for Linux with eight jobs.
        \\  app build --no-release
        \\
        \\Exit status:
        \\  0 when the build succeeds, 1 when it fails.
        \\
    , page);
}

fn widthHolds(_: void, c: *shake.Case) !void {
    const width = shake.gen.intRange(c.source, usize, 0, 200);
    var buffer: [8192]u8 = undefined;
    const page = try support.helpPage(App, &.{ "build", "--help" }, width, &buffer);
    const limit = @max(width, 40);
    var lines = std.mem.splitScalar(u8, page, '\n');
    while (lines.next()) |line| {
        if (line.len <= limit) continue;
        // Only a line whose words cannot break may run past the width: one
        // word after the indentation, or a left column and one word.
        const words = std.mem.count(u8, std.mem.trim(u8, line, " "), " ");
        c.note("width {d}: '{s}'", .{ width, line });
        if (words > 1 and std.mem.find(u8, line, "  ") == null) return error.LineTooLong;
    }
}

test "every width keeps lines within it, but for single words" {
    try shake.check(std.testing.allocator, {}, widthHolds, .{ .cases = 200 });
}

test "a hidden option is parsed but never shown" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(App, &.{ "build", "--help" }, 80, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "secret") == null);
    const v = try support.parsed(App, &.{ "build", "--secret", "--target=x" });
    try std.testing.expect(v.command.build.secret);
}

test "writeHelp writes any command's page under any program name" {
    var buffer: [2048]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.writeHelp(App, &w, .{ .name = "other\x01", .style = .{ .width = 60 } });
    try std.testing.expect(std.mem.find(u8, w.buffered(), "Usage: other\\x01 [options] <command>") != null);
    w = .fixed(&buffer);
    try ensign.writeHelp(App, &w, .{ .command = &.{"build"} });
    var asked: [2048]u8 = undefined;
    try std.testing.expectEqualStrings(try support.helpPage(App, &.{ "build", "--help" }, 80, &asked), w.buffered());
    w = .fixed(&buffer);
    try ensign.writeHelp(App, &w, .{ .command = &.{"clean"} });
    try std.testing.expect(std.mem.startsWith(u8, w.buffered(), "Remove what was built\n\nUsage: app clean "));
    try std.testing.expectError(error.UnknownCommand, ensign.writeHelp(App, &w, .{ .command = &.{ "build", "clean" } }));
}

test "a mistake prints its usage and where help is" {
    var diagnostic: ensign.Diagnostic = .{};
    try std.testing.expectError(error.MissingOption, ensign.parse(App, std.testing.allocator, &.{"build"}, .{ .diagnostic = &diagnostic }));
    var buffer: [1024]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try diagnostic.write(&w, .{});
    try std.testing.expectEqualStrings(
        \\app build: missing option '--target <TRIPLE>'
        \\Usage: app build [options] --target <TRIPLE> [FILES]...
        \\Try 'app build --help' for more information.
        \\
    , w.buffered());
}

test "an empty default is not shown" {
    const Named = struct { name: []const u8 = "", level: u8 = 0 };
    var buffer: [1024]u8 = undefined;
    const page = try support.helpPage(Named, &.{"--help"}, 80, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "[default: ]") == null);
    try std.testing.expect(std.mem.find(u8, page, "[default: 0]") != null);
}

/// An option and a command under several names, some of them kept for old scripts.
const Renamed = struct {
    color: enum { auto, never } = .auto,
    command: ?union(enum) { remove } = null,
    pub const spec: ensign.Spec(@This()) = .{
        .name = "renamed",
        .options = .{ .color = .{ .short = 'c', .aliases = &.{"colour"}, .hidden_aliases = &.{"tint"}, .help = "When to colour" } },
        .commands = .{ .remove = .{ .aliases = &.{"rm"}, .hidden_aliases = &.{"unlink"}, .help = "Remove it" } },
    };
};

test "help and the manual page show an option's aliases, and the hidden ones only parse" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Renamed, &.{"--help"}, 100, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "\n  -c, --color, --colour <COLOR>  When to colour") != null);
    try std.testing.expect(std.mem.find(u8, page, "\n  remove, rm ") != null);
    try std.testing.expect(std.mem.find(u8, page, "tint") == null);
    try std.testing.expect(std.mem.find(u8, page, "unlink") == null);
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.writeManPage(Renamed, &w, .{});
    try std.testing.expect(std.mem.find(u8, w.buffered(), "\\fB\\-c\\fR, \\fB\\-\\-color\\fR, \\fB\\-\\-colour\\fR \\fI<COLOR>\\fR\n") != null);
    try std.testing.expect(std.mem.find(u8, w.buffered(), "tint") == null);
    const v = try support.parsed(Renamed, &.{ "--tint=never", "unlink" });
    try std.testing.expect(v.color == .never and v.command != null);
    try support.fails(Renamed, &.{"--colou"}, error.UnknownOption, "renamed: unknown option '--colou'; did you mean '--color'?");
}

/// Options and commands under headings the declaration orders and explains.
const Grouped = struct {
    trace: bool = false,
    width: u16 = 80,
    config: ?[]const u8 = null,
    command: ?union(enum) { push, status, pull } = null,
    pub const spec: ensign.Spec(@This()) = .{
        .name = "grouped",
        .options = .{
            .trace = .{ .section = "Debugging", .help = "Say what is done" },
            .width = .{ .section = "Output", .help = "Columns to fill" },
            .config = .{ .help = "The file to read" },
        },
        .commands = .{
            .push = .{ .section = "Network", .help = "Send" },
            .status = .{ .help = "Show" },
            .pull = .{ .section = "Network", .help = "Fetch" },
        },
        .groups = &.{
            .{ .heading = "Network", .help = "These reach the server." },
            .{ .heading = "Output" },
            .{ .heading = "Debugging", .help = "For a report of a fault." },
            .{ .heading = "Unused", .help = "Nothing stands here." },
        },
    };
};

test "groups order the headings of options and commands, and say what they are" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Grouped, &.{"--help"}, 80, &buffer);
    try std.testing.expectEqualStrings(
        \\Usage: grouped [options] [command]
        \\
        \\Commands:
        \\  status                 Show
        \\
        \\Network:
        \\  These reach the server.
        \\  push                   Send
        \\  pull                   Fetch
        \\
        \\Options:
        \\      --config <CONFIG>  The file to read
        \\  -h, --help             Print help
        \\
        \\Output:
        \\      --width <WIDTH>    Columns to fill [default: 80]
        \\
        \\Debugging:
        \\  For a report of a fault.
        \\      --trace            Say what is done
        \\
    , page);
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.writeManPage(Grouped, &w, .{});
    try std.testing.expect(std.mem.find(u8, w.buffered(), ".SH \"NETWORK\"\nThese reach the server.\n.TP\n\\fBpush\\fR\nSend\n") != null);
}

test "a positional stands under the heading its section names" {
    const T = struct {
        file: []const u8 = "",
        encoding: []const u8 = "utf-8",
        pub const spec: ensign.Spec(@This()) = .{ .options = .{
            .file = .{ .positional = true, .section = "Input", .help = "What to read" },
            .encoding = .{ .section = "Input", .help = "How it is written" },
        } };
    };
    var buffer: [1024]u8 = undefined;
    const page = try support.helpPage(T, &.{"--help"}, 100, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "Input:\n  [FILE]                     What to read\n      --encoding <ENCODING>  How it is written [default: utf-8]\n") != null);
    try std.testing.expect(std.mem.find(u8, page, "Arguments:") == null);
}

/// `bytes` without its escape sequences.
fn uncolored(bytes: []const u8, out: []u8) ![]const u8 {
    var w: std.Io.Writer = .fixed(out);
    var rest = bytes;
    while (std.mem.findScalar(u8, rest, 0x1b)) |at| {
        try w.writeAll(rest[0..at]);
        const end = std.mem.findScalarPos(u8, rest, at, 'm') orelse return error.UnendedSequence;
        rest = rest[end + 1 ..];
    }
    try w.writeAll(rest);
    return w.buffered();
}

test "colours change no column of a page, and mark its headings and names" {
    var buffer: [8192]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.writeHelp(App, &w, .{ .command = &.{"build"}, .style = .{ .color = true } });
    try std.testing.expect(std.mem.find(u8, w.buffered(), "\x1b[1mUsage:\x1b[0m app build") != null);
    try std.testing.expect(std.mem.find(u8, w.buffered(), "\n\x1b[1mOutput:\x1b[0m\n") != null);
    try std.testing.expect(std.mem.find(u8, w.buffered(), "  \x1b[36m-j\x1b[0m, \x1b[36m--jobs\x1b[0m <JOBS>       Parallel jobs") != null);
    var stripped: [8192]u8 = undefined;
    var asked: [8192]u8 = undefined;
    try std.testing.expectEqualStrings(try support.helpPage(App, &.{ "build", "--help" }, 80, &asked), try uncolored(w.buffered(), &stripped));
}

test "a mistake is coloured where asked, and its message alone never is" {
    var diagnostic: ensign.Diagnostic = .{};
    try std.testing.expectError(error.UnknownOption, ensign.parse(App, std.testing.allocator, &.{"--nope"}, .{ .diagnostic = &diagnostic }));
    var buffer: [1024]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try diagnostic.write(&w, .{ .color = true });
    try std.testing.expect(std.mem.startsWith(u8, w.buffered(), "\x1b[1;31mapp:\x1b[0m unknown option '--nope'\n\x1b[1mUsage:\x1b[0m app "));
    w = .fixed(&buffer);
    try diagnostic.writeMessage(&w);
    try std.testing.expectEqualStrings("app: unknown option '--nope'", w.buffered());
}

const Sync = struct {
    token: []const u8 = "dev-only",
    jobs: u16 = 4,
    path: []const u8,

    pub const spec: ensign.Spec(@This()) = .{
        .name = "sync",
        .about = "Keep two folders alike",
        .description = "What changed last wins.",
        .details = "Times are compared to the second, and a tie keeps both files.",
        .options = .{
            .token = .{ .env = "SYNC_TOKEN", .hide_default = true, .hide_env = true, .help = "Who asks" },
            .jobs = .{ .short = 'j', .help = "Files at once", .details = "More than the disk can serve make it slower." },
            .path = .{ .positional = true, .help = "The folder", .details = "It is made where there is none." },
        },
    };
};

test "-h leaves the details out and says where they are, --help shows them" {
    var buffer: [1024]u8 = undefined;
    try std.testing.expectEqualStrings(
        \\Keep two folders alike
        \\
        \\Usage: sync [options] <PATH>
        \\
        \\What changed last wins.
        \\
        \\Arguments:
        \\  <PATH>               The folder
        \\
        \\Options:
        \\      --token <TOKEN>  Who asks
        \\  -j, --jobs <JOBS>    Files at once [default: 4]
        \\  -h, --help           Print help
        \\
        \\'sync --help' says more.
        \\
    , try support.helpPage(Sync, &.{"-h"}, 80, &buffer));
    try std.testing.expectEqualStrings(
        \\Keep two folders alike
        \\
        \\Usage: sync [options] <PATH>
        \\
        \\What changed last wins.
        \\
        \\Times are compared to the second, and a tie keeps both files.
        \\
        \\Arguments:
        \\  <PATH>               The folder
        \\                       It is made where there is none.
        \\
        \\Options:
        \\      --token <TOKEN>  Who asks
        \\  -j, --jobs <JOBS>    Files at once [default: 4]
        \\                       More than the disk can serve make it slower.
        \\  -h, --help           Print help
        \\
    , try support.helpPage(Sync, &.{"--help"}, 80, &buffer));
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.writeHelp(Sync, &w, .{ .brief = true });
    try std.testing.expect(std.mem.endsWith(u8, w.buffered(), "'sync --help' says more.\n"));
}

test "a page without details is the same for -h and --help" {
    const T = struct { fast: bool = false };
    var short: [512]u8 = undefined;
    var long: [512]u8 = undefined;
    try std.testing.expectEqualStrings(try support.helpPage(T, &.{"--help"}, 80, &long), try support.helpPage(T, &.{"-h"}, 80, &short));
}

test "a hidden variable is read, and a missing option does not name it" {
    const T = struct {
        token: []const u8,
        pub const spec: ensign.Spec(@This()) = .{ .name = "t", .options = .{ .token = .{ .env = "T_TOKEN", .hide_env = true } } };
    };
    var env = try support.environ(&.{.{ "T_TOKEN", "x" }});
    defer env.deinit();
    try std.testing.expectEqualStrings("x", (try support.parsedWith(T, &.{}, .{ .environ = &env })).token);
    try support.fails(T, &.{}, error.MissingOption, "t: missing option '--token <TOKEN>'");
}

const Move = struct {
    list: bool = false,
    paths: []const []const u8 = &.{},
    pub const spec: ensign.Spec(@This()) = .{
        .name = "move",
        .usage = &.{ "[options] <FROM>... <TO>", "--list" },
        .options = .{ .paths = .{ .positional = true, .hidden = true } },
        .help_when_empty = true,
    };
};

test "a usage of the declaration's own stands in place of the generated one, a line each" {
    var buffer: [512]u8 = undefined;
    try std.testing.expectEqualStrings(
        \\Usage: move [options] <FROM>... <TO>
        \\       move --list
        \\
        \\Options:
        \\      --list
        \\  -h, --help  Print help
        \\
    , try support.helpPage(Move, &.{"--help"}, 80, &buffer));
}

test "a command given nothing answers with its help, which nobody asked for" {
    const none = try ensign.parse(Move, std.testing.allocator, &.{}, .{});
    try std.testing.expect(!none.help.asked);
    const asked = try ensign.parse(Move, std.testing.allocator, &.{"-h"}, .{});
    try std.testing.expect(asked.help.asked);
    try std.testing.expect((try support.parsed(Move, &.{"--list"})).list);
    const T = struct {
        fast: bool = false,
        command: ?union(enum) { move: Move, stop } = null,
        pub const spec: ensign.Spec(@This()) = .{ .name = "tool" };
    };
    _ = try support.parsed(T, &.{});
    const below = try ensign.parse(T, std.testing.allocator, &.{ "--fast", "move" }, .{});
    try std.testing.expectEqualStrings("move", below.help.page.path);
    try std.testing.expect(!below.help.asked);
}
