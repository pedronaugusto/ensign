//! Completion scripts, run in the real shells: subcommands at depth, aliases,
//! options with their values, negations, globals, clusters, `--` and
//! positionals by position.
const std = @import("std");
const ensign = @import("../ensign.zig");
const shells = @import("shells.zig");

const Shade = enum { light, dark };

const Add = struct {
    force: bool = false,
    shade: Shade = .light,
    url: []const u8,

    pub const spec: ensign.Spec(@This()) = .{
        .about = "Add a remote",
        .options = .{
            .force = .{ .short = 'f', .help = "Replace one that exists" },
            .shade = .{ .help = "Its colour in listings" },
            .url = .{ .positional = true },
        },
    };
};

const Remove = struct {
    name: []const u8,
    pub const spec: ensign.Spec(@This()) = .{ .about = "Remove a remote", .options = .{ .name = .{ .positional = true } } };
};

const Remote = struct {
    command: union(enum) { add: Add, remove: Remove },
    pub const spec: ensign.Spec(@This()) = .{ .about = "Manage remotes", .commands = .{ .remove = .{ .aliases = &.{"rm"} } } };
};

const Build = struct {
    release: bool = true,
    out: ?[]const u8 = null,
    dir: ?[]const u8 = null,
    secret: bool = false,
    tint: Shade = .light,
    key: Shade = .light,
    with: ?[]const u8 = null,
    level: Shade,
    files: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{
        .about = "Build it's parts",
        .options = .{
            .release = .{ .help = "Optimize" },
            .out = .{ .short = 'o', .hint = .file, .help = "Where to write" },
            .dir = .{ .short = 'C', .hint = .directory, .help = "Where to start" },
            .secret = .{ .hidden = true },
            .tint = .{ .aliases = &.{"hue"}, .help = "The colour of its output" },
            .key = .{ .hidden = true },
            .with = .{ .short = 'w', .hint = .command, .help = "A program to build with" },
            .level = .{ .positional = true },
            .files = .{ .positional = true, .hint = .file },
        },
    };
};

const Tool = struct {
    color: enum { auto, never } = .auto,
    quiet: bool = false,
    pager: bool = true,
    command: union(enum) { build: Build, remote: Remote },

    pub const spec: ensign.Spec(@This()) = .{
        .name = "tool",
        .options = .{
            .color = .{ .global = true, .help = "When to colour" },
            .quiet = .{ .short = 'q' },
            .pager = .{ .global = true, .help = "Page long output" },
        },
        .commands = .{ .build = .{ .aliases = &.{"b"} } },
    };
};

const cases = [_]shells.Case{
    .{ .line = "tool ", .want = "build remote" },
    .{ .line = "tool --c", .want = "--color" },
    .{ .line = "tool -", .want = "--color --help --no-pager --pager --quiet -h -q" },
    .{ .line = "tool bu", .want = "build" },
    .{ .line = "tool b --", .want = "--color --dir --help --no-pager --no-release --out --pager --release --tint --with" },
    .{ .line = "tool build --color=n", .want = "--color=never" },
    .{ .line = "tool build -o al", .want = "alpha.txt" },
    .{ .line = "tool build -o ./al", .want = "./alpha.txt" },
    .{ .line = "tool build -C s", .want = "sub", .fish = "sub/", .nushell = "sub/" },
    .{ .line = "tool build -C sub ", .want = "dark light" },
    .{ .line = "tool build -Csub ", .want = "dark light" },
    .{ .line = "tool build --out x light be", .want = "beta.zig" },
    .{ .line = "tool build dark alpha.txt be", .want = "beta.zig" },
    .{ .line = "tool build -- li", .want = "light" },
    .{ .line = "tool build -- --color=n", .want = "" },
    .{ .line = "tool -q build --color never d", .want = "dark" },
    .{ .line = "tool remote ", .want = "add remove" },
    .{ .line = "tool remote add -", .want = "--color --force --help --no-pager --pager --shade -f -h" },
    .{ .line = "tool remote add --no-p", .want = "--no-pager" },
    .{ .line = "tool build --hue ", .want = "dark light" },
    .{ .line = "tool build --key ", .want = "dark light" },
    .{ .line = "tool build -o=x ", .want = "dark light" },
    .{ .line = "tool build --with ", .want = "<commands>", .only = .zsh },
    .{ .line = "tool remote add --shade ", .want = "dark light" },
    .{ .line = "tool remote add -f --shade=d", .want = "--shade=dark" },
    .{ .line = "tool remote rm --h", .want = "--help" },
};

fn run(shell: shells.Shell) !void {
    try shells.check(Tool, shell, "tool", &cases);
}

test "bash completes the tree, and words it split at '=' and ':'" {
    // bash hands `--name=value` over as three words when `=` breaks words, and `a:b` too.
    const split = cases ++ [_]shells.Case{
        .{ .line = "tool build --color=", .words = &.{ "tool", "build", "--color", "=" }, .want = "auto never" },
        .{ .line = "tool build --color=n", .words = &.{ "tool", "build", "--color", "=", "n" }, .want = "never" },
        .{ .line = "tool build --color=never li", .words = &.{ "tool", "build", "--color", "=", "never", "li" }, .want = "light" },
        .{ .line = "tool build -o=x ", .words = &.{ "tool", "build", "-o", "=", "x", "" }, .want = "dark light" },
        .{ .line = "tool build -o=al", .words = &.{ "tool", "build", "-o", "=", "al" }, .want = "alpha.txt" },
        // bash 3.2 splits no word at `=`, and readline still completes what follows it.
        .{ .line = "tool build --color=n", .words = &.{ "tool", "build", "--color=n" }, .want = "never" },
        .{ .line = "tool build --out=my", .words = &.{ "tool", "build", "--out=my" }, .want = "my\\ file.txt" },
        // The value is one word, and `build` no command.
        .{ .line = "tool --color never:build ", .words = &.{ "tool", "--color", "never", ":", "build", "" }, .want = "build remote" },
        .{ .line = "tool build --out x:y li", .words = &.{ "tool", "build", "--out", "x", ":", "y", "li" }, .want = "light" },
        // A path with a space is one word when it is inserted.
        .{ .line = "tool build -o my", .want = "my\\ file.txt" },
        .{ .line = "tool build --out=my", .want = "--out=my\\ file.txt" },
        .{ .line = "tool build -o my\\ f", .words = &.{ "tool", "build", "-o", "my\\ f" }, .want = "my\\ file.txt" },
        .{ .line = "tool build -o \"my f", .words = &.{ "tool", "build", "-o", "\"my f" }, .want = "my file.txt" },
        .{ .line = "tool build -o \"my file.txt\" li", .words = &.{ "tool", "build", "-o", "\"my file.txt\"", "li" }, .want = "light" },
    };
    try shells.check(Tool, .bash, "tool", &split);
}

test "zsh completes the tree" {
    try run(.zsh);
}

test "fish completes the tree" {
    try run(.fish);
}

test "PowerShell completes the tree, and a path with a space as one word" {
    const spaced = cases ++ [_]shells.Case{
        .{ .line = "tool build -o my", .want = "'my file.txt'" },
        .{ .line = "tool build --out=my", .want = "'--out=my file.txt'" },
    };
    try shells.check(Tool, .powershell, "tool", &spaced);
}

test "Elvish completes the tree" {
    try run(.elvish);
}

test "Nushell completes the tree, and a path with a space as one word" {
    const spaced = cases ++ [_]shells.Case{
        .{ .line = "tool build -o my", .want = "\"my file.txt\"" },
        .{ .line = "tool build --out=my", .want = "\"--out=my file.txt\"" },
    };
    try shells.check(Tool, .nushell, "tool", &spaced);
}

fn script(shell: ensign.Shell) ![]u8 {
    var w: std.Io.Writer.Allocating = .init(std.testing.allocator);
    errdefer w.deinit();
    try ensign.writeCompletion(Tool, shell, &w.writer, "my-tool.v2");
    return w.toOwnedSlice();
}

test "scripts name the program and keep hidden options out of offers" {
    inline for (.{ .bash, .zsh, .fish, .powershell, .elvish, .nushell }) |shell| {
        const text = try script(shell);
        defer std.testing.allocator.free(text);
        try std.testing.expect(std.mem.find(u8, text, "my-tool.v2") != null);
        try std.testing.expect(std.mem.find(u8, text, "my_tool_v2") != null or shell == .powershell);
        // The hidden flag is known, so a walk skips it, and never offered.
        try std.testing.expect(std.mem.find(u8, text, "--secret") != null);
        try std.testing.expect(std.mem.find(u8, text, "--secret --") == null);
    }
}

test "the bash and zsh scripts register the function for the program" {
    const bash = try script(.bash);
    defer std.testing.allocator.free(bash);
    try std.testing.expect(std.mem.endsWith(u8, bash, "\ncomplete -F _ensign_my_tool_v2 my-tool.v2\n"));
    const zsh = try script(.zsh);
    defer std.testing.allocator.free(zsh);
    try std.testing.expect(std.mem.endsWith(u8, zsh, "    compdef _ensign_my_tool_v2 my-tool.v2\nfi\n"));
}

test "a program name a script cannot hold is refused" {
    var buffer: [16]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try std.testing.expectError(error.InvalidName, ensign.writeCompletion(Tool, .bash, &w, "my tool"));
    try std.testing.expectError(error.InvalidName, ensign.writeCompletion(Tool, .fish, &w, ""));
    try std.testing.expectError(error.InvalidName, ensign.writeCompletion(Tool, .zsh, &w, "a'b"));
}

/// Its help flag is `-?`, a wildcard where a shell reads it unquoted.
const Quiz = struct {
    level: ?Shade = null,
    pub const spec: ensign.Spec(@This()) = .{ .help = .{ .long = "usage", .short = '?' }, .options = .{ .level = .{ .short = 'l' } } };
};

const quiz_cases = [_]shells.Case{
    .{ .line = "quiz --u", .want = "--usage" },
    .{ .line = "quiz -? -l ", .want = "dark light" },
    .{ .line = "quiz -", .want = "--level --usage -\\? -l", .only = .bash },
};

test "a help flag spelled -? is a flag in every shell" {
    var w: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer w.deinit();
    try ensign.writeCompletion(Quiz, .fish, &w.writer, "quiz");
    try std.testing.expect(std.mem.find(u8, w.written(), " -l usage -s '?'") != null);
    try std.testing.expect(std.mem.find(u8, w.written(), "case ':--usage'\n") != null);
    inline for (.{ .bash, .zsh, .fish, .powershell, .elvish, .nushell }) |shell| {
        shells.check(Quiz, shell, "quiz", &quiz_cases) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}

/// A negative number is its first positional.
const Scale = struct {
    fast: bool = false,
    by: f32,
    mode: Shade,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .fast = .{ .short = 'f' }, .by = .{ .positional = true }, .mode = .{ .positional = true } } };
};

const scale_cases = [_]shells.Case{
    .{ .line = "scale -5 ", .want = "dark light" },
    .{ .line = "scale -f -.5 ", .want = "dark light" },
};

/// A digit is an option of its own, so `-5` is no number.
const Digits = struct {
    five: bool = false,
    mode: Shade,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .five = .{ .short = '5' }, .mode = .{ .positional = true } } };
};

test "a negative number is a positional in every shell, unless a digit is an option" {
    inline for (.{ .bash, .zsh, .fish, .powershell, .elvish, .nushell }) |shell| {
        shells.check(Scale, shell, "scale", &scale_cases) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
        shells.check(Digits, shell, "digits", &.{.{ .line = "digits -5 ", .want = "dark light" }}) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}

/// Short options fish's `echo` and `test` read as their own, hidden so that
/// the script alone completes their values.
const Terse = struct {
    number: Shade = .light,
    each: Shade = .light,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .number = .{ .short = 'n', .hidden = true }, .each = .{ .short = 'e', .hidden = true } } };
};

test "an option spelled -n or -e completes its value in every shell" {
    const fish = blk: {
        var w: std.Io.Writer.Allocating = .init(std.testing.allocator);
        errdefer w.deinit();
        try ensign.writeCompletion(Terse, .fish, &w.writer, "terse");
        break :blk try w.toOwnedSlice();
    };
    defer std.testing.allocator.free(fish);
    try std.testing.expect(std.mem.find(u8, fish, "echo $") == null);
    inline for (.{ .bash, .zsh, .fish, .powershell, .elvish, .nushell }) |shell| {
        shells.check(Terse, shell, "terse", &.{ .{ .line = "terse -n ", .want = "dark light" }, .{ .line = "terse -e ", .want = "dark light" } }) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}

/// Help with each quote PowerShell ends a string at.
const Ask = struct {
    yes: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .yes = .{ .help = "Don\u{2019}t \u{2018}ask\u{201b} \u{201a}it's fine" } } };
};

test "a PowerShell string holds every single quote doubled" {
    var w: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer w.deinit();
    try ensign.writeCompletion(Ask, .powershell, &w.writer, "ask");
    try std.testing.expect(std.mem.find(u8, w.written(), "'Don\u{2019}\u{2019}t \u{2018}\u{2018}ask\u{201b}\u{201b} \u{201a}\u{201a}it''s fine'") != null);
}

test "PowerShell reads help that holds typographic quotes" {
    try shells.check(Ask, .powershell, "ask", &.{.{ .line = "ask --y", .want = "--yes" }});
}

/// No subcommands and no enum values: the lookups that would hold them are empty.
const Flat = struct {
    out: ?[]const u8 = null,
    verbose: bool = false,
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .out = .{ .short = 'o', .hint = .file } } };
};

const flat_cases = [_]shells.Case{
    .{ .line = "flat --o", .want = "--out" },
    .{ .line = "flat -o al", .want = "alpha.txt" },
    .{ .line = "flat -", .want = "--help --out --verbose -h -o" },
};

test "a flat command completes in every shell" {
    inline for (.{ .bash, .zsh, .fish, .powershell, .elvish, .nushell }) |shell| {
        shells.check(Flat, shell, "flat", &flat_cases) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}

/// Help that ends a string, a command or a line in one shell or another.
const Hostile = struct {
    trap: bool = false,
    mode: enum { on, off } = .on,
    command: ?union(enum) { go } = null,

    const text = "'; exit 1 #\" $(exit 1) `exit 1` \\\" ${x} %q {a} ] | \x1b[31m\ttab\r\u{2019}\nsecond line";
    pub const spec: ensign.Spec(@This()) = .{
        .options = .{ .trap = .{ .help = text }, .mode = .{ .help = text, .values = &.{.{ .name = "on", .help = text }} } },
        .commands = .{ .go = .{ .help = text } },
    };
};

test "help of any text stays text in every script" {
    const held = [_]struct { shells.Shell, []const u8 }{
        .{ .zsh, "'\\''; exit 1 #\" $(exit 1) `exit 1` \\\" ${x} %q {a} ] |  [31m tab \u{2019}'" },
        .{ .fish, "'\\'; exit 1 #\" $(exit 1) `exit 1` \\\\\" ${x} %q {a} ] |  [31m tab \u{2019}'" },
        .{ .powershell, "'''; exit 1 #\" $(exit 1) `exit 1` \\\" ${x} %q {a} ] |  [31m tab \u{2019}\u{2019}'" },
        .{ .elvish, "'''; exit 1 #\" $(exit 1) `exit 1` \\\" ${x} %q {a} ] |  [31m tab \u{2019}'" },
        .{ .nushell, "\"'; exit 1 #\\\" $(exit 1) `exit 1` \\\\\\\" ${x} %q {a} ] |  [31m tab \u{2019}\"" },
    };
    for (held) |h| {
        var w: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer w.deinit();
        try ensign.writeCompletion(Hostile, h[0], &w.writer, "hostile");
        try std.testing.expect(std.mem.find(u8, w.written(), h[1]) != null);
        try std.testing.expect(std.mem.find(u8, w.written(), "second line") == null);
    }
    for (std.enums.values(shells.Shell)) |shell| {
        shells.check(Hostile, shell, "hostile", &.{
            .{ .line = "hostile --t", .want = "--trap" },
            .{ .line = "hostile --mode ", .want = "off on" },
            .{ .line = "hostile ", .want = "go" },
        }) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}
