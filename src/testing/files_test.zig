//! Arguments read from files: where `@path` is one, the lines it stands for,
//! the bounds, and what cannot be read.
const std = @import("std");
const shake = @import("shakedown");
const ensign = @import("../ensign.zig");
const support = @import("support.zig");
const shells = @import("shells.zig");

const Pack = struct {
    level: u8 = 0,
    name: []const u8 = "",
    verbose: bool = false,
    files: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{
        .name = "pack",
        .argument_files = .{ .max_bytes = 64, .max_depth = 2 },
        .options = .{ .level = .{ .short = 'l' }, .files = .{ .positional = true } },
    };
};

/// A scratch directory of argument files, and an arena for what is parsed.
const Scratch = struct {
    tmp: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    home: []const u8,

    fn init() !Scratch {
        var s: Scratch = .{ .tmp = std.testing.tmpDir(.{}), .arena = .init(std.testing.allocator), .home = "" };
        errdefer s.deinit();
        s.home = try s.tmp.dir.realPathFileAlloc(std.testing.io, ".", s.arena.allocator());
        return s;
    }

    fn deinit(s: *Scratch) void {
        s.arena.deinit();
        s.tmp.cleanup();
    }

    /// Writes a file and returns the argument that names it.
    fn file(s: *Scratch, name: []const u8, data: []const u8) ![]const u8 {
        try s.tmp.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = data });
        return s.arena.allocator().print("@{s}/{s}", .{ s.home, name });
    }

    fn parse(s: *Scratch, comptime T: type, args: []const []const u8) !T {
        return (try ensign.parse(T, s.arena.allocator(), args, .{ .io = std.testing.io })).parsed;
    }

    /// That `args` are refused as `err`, with a message that starts with
    /// `start` and ends with `end`: the scratch directory's path is between.
    fn refuses(s: *Scratch, comptime T: type, args: []const []const u8, start: []const u8, end: []const u8) !void {
        var diagnostic: ensign.Diagnostic = .{};
        try std.testing.expectError(error.ArgumentFile, ensign.parse(T, s.arena.allocator(), args, .{ .io = std.testing.io, .diagnostic = &diagnostic }));
        var w: std.Io.Writer.Allocating = .init(s.arena.allocator());
        try diagnostic.writeMessage(&w.writer);
        try std.testing.expectStringStartsWith(w.written(), start);
        try std.testing.expectStringEndsWith(w.written(), end);
    }
};

test "a file's lines stand where it is named, each as it is" {
    var s: Scratch = try .init();
    defer s.deinit();
    const named = try s.file("args", "--level=3\r\na b \"c\"\n\n# no comment\n--name\n@taken");
    const v = try s.parse(Pack, &.{ "first", named, "last" });
    try std.testing.expectEqual(3, v.level);
    // An option's value is taken as it is, `@` included.
    try std.testing.expectEqualStrings("@taken", v.name);
    const want = [_][]const u8{ "first", "a b \"c\"", "", "# no comment", "last" };
    try std.testing.expectEqual(want.len, v.files.len);
    for (want, v.files) |w, g| try std.testing.expectEqualStrings(w, g);
}

test "a file whose last option lacks its value takes the argument after the file" {
    var s: Scratch = try .init();
    defer s.deinit();
    const v = try s.parse(Pack, &.{ try s.file("args", "-l\n"), "7" });
    try std.testing.expectEqual(7, v.level);
}

test "`@` is plain text as a value, after `--`, alone, and where no files are declared" {
    var s: Scratch = try .init();
    defer s.deinit();
    const v = try s.parse(Pack, &.{ "--name", "@none", "@", "--", "@none" });
    try std.testing.expectEqualStrings("@none", v.name);
    try std.testing.expectEqualStrings("@", v.files[0]);
    try std.testing.expectEqualStrings("@none", v.files[1]);
    // A `--` in a file ends options for what follows it, there and after.
    const ended = try s.parse(Pack, &.{ try s.file("ended", "--\n-l"), "-l" });
    try std.testing.expectEqual(2, ended.files.len);
    const Plain = struct {
        files: []const []const u8 = &.{},
        pub const spec: ensign.Spec(@This()) = .{ .options = .{ .files = .{ .positional = true } } };
    };
    try std.testing.expectEqualStrings("@none", (try s.parse(Plain, &.{"@none"})).files[0]);
}

/// A program that wraps another, whose own arguments may begin with `@`.
const Wrapper = struct {
    quiet: bool = false,
    mode: enum { fast, slow },
    args: []const []const u8 = &.{},
    pub const spec: ensign.Spec(@This()) = .{
        .argument_files = .{ .max_bytes = 100, .max_depth = 1 },
        .options = .{ .mode = .{ .positional = true }, .args = .{ .positional = true, .raw = true } },
    };
};

test "`@` where raw arguments begin, and among them, is passed on as given" {
    var s: Scratch = try .init();
    defer s.deinit();
    const v = try s.parse(Wrapper, &.{ try s.file("own", "--quiet\nslow"), "@theirs", "@more" });
    try std.testing.expect(v.quiet);
    try std.testing.expectEqual(.slow, v.mode);
    try std.testing.expectEqual(2, v.args.len);
    try std.testing.expectEqualStrings("@theirs", v.args[0]);
    try std.testing.expectEqualStrings("@more", v.args[1]);
    for (std.enums.values(ensign.Shell)) |shell| {
        shells.check(Wrapper, shell, "wrapper", &.{
            .{ .line = "wrapper @own ", .want = "fast slow" },
            .{ .line = "wrapper fast --q", .want = "--quiet" },
            .{ .line = "wrapper fast @theirs --q", .want = "" },
        }) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}

test "a file may give the subcommand, and the arguments of one" {
    const Tool = struct {
        quiet: bool = false,
        command: union(enum) {
            run: struct { fast: bool = false, tries: u8 = 0 },
            other: ensign.External,
        },
        pub const spec: ensign.Spec(@This()) = .{ .argument_files = .{ .max_bytes = 100, .max_depth = 1 } };
    };
    var s: Scratch = try .init();
    defer s.deinit();
    const v = try s.parse(Tool, &.{ try s.file("a", "--quiet\nrun\n--fast\n"), try s.file("b", "--tries=2") });
    try std.testing.expect(v.quiet and v.command.run.fast);
    try std.testing.expectEqual(2, v.command.run.tries);
    // What an external command is given is its own.
    const other = try s.parse(Tool, &.{ "thing", "@none" });
    try std.testing.expectEqualStrings("@none", other.command.other.args[0]);
}

test "the files of one command line hold no more than the declaration allows" {
    var s: Scratch = try .init();
    defer s.deinit();
    // Two of 32 bytes are the 64 there may be; one more byte is refused.
    const half = try s.file("half", &@as([31]u8, @splat('a')) ++ "\n");
    try std.testing.expectEqual(2, (try s.parse(Pack, &.{ half, half })).files.len);
    try s.refuses(Pack, &.{ half, half, try s.file("one", "b") }, "pack: cannot read arguments from '@", "one': argument files hold more than 64 bytes");
    try s.refuses(Pack, &.{try s.file("big", &@as([65]u8, @splat('a')))}, "pack: cannot read arguments from '@", "big': argument files hold more than 64 bytes");
}

/// Files that name one another by short paths need the current directory, so
/// they name themselves through a declaration with room for whole paths.
const Deep = struct {
    files: []const []const u8 = &.{},
    pub const spec: ensign.Spec(@This()) = .{
        .name = "deep",
        .argument_files = .{ .max_bytes = 1 << 20, .max_depth = 2 },
        .options = .{ .files = .{ .positional = true } },
    };
};

test "a file may name another, no deeper than the declaration allows" {
    var s: Scratch = try .init();
    defer s.deinit();
    const inner = try s.file("inner", "in\n");
    const outer = try s.file("outer", try s.arena.allocator().print("before\n{s}\nafter\n", .{inner}));
    const v = try s.parse(Deep, &.{ outer, "end" });
    const want = [_][]const u8{ "before", "in", "after", "end" };
    try std.testing.expectEqual(want.len, v.files.len);
    for (want, v.files) |w, g| try std.testing.expectEqualStrings(w, g);
    const third = try s.file("third", outer);
    try s.refuses(Deep, &.{third}, "deep: cannot read arguments from '@", "inner': files name one another more than 2 deep");
    // One that names itself ends too.
    const itself = try s.file("itself", "");
    _ = try s.file("itself", itself);
    try s.refuses(Deep, &.{itself}, "deep: cannot read arguments from '@", "itself': files name one another more than 2 deep");
}

test "a file that cannot be read is refused with the reason" {
    var s: Scratch = try .init();
    defer s.deinit();
    try s.refuses(Pack, &.{"@no-such-file-here"}, "pack: cannot read arguments from '@no-such-file-here': there is no such file", "");
    try s.refuses(Pack, &.{try s.file("zero", "a\x00b")}, "pack: cannot read", "zero': it holds a zero byte, which no argument can");
    try std.testing.expectError(error.ArgumentFile, ensign.parse(Pack, s.arena.allocator(), &.{"@a\x00b"}, .{ .io = std.testing.io }));
    // Without an `io` nothing is read.
    var diagnostic: ensign.Diagnostic = .{};
    try std.testing.expectError(error.ArgumentFile, ensign.parse(Pack, s.arena.allocator(), &.{"@x"}, .{ .diagnostic = &diagnostic }));
    try std.testing.expectEqualStrings("the program gave nothing to read files with", diagnostic.expected);
}

fn reading(gpa: std.mem.Allocator, named: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const outcome = try ensign.parse(Pack, arena.allocator(), &.{ named, "last" }, .{ .io = std.testing.io });
    try std.testing.expectEqual(3, outcome.parsed.files.len);
}

test "running out of memory while a file is read is reported and leaks nothing" {
    var s: Scratch = try .init();
    defer s.deinit();
    const named = try s.file("args", "-l3\na\nb\n");
    try std.testing.checkAllAllocationFailures(std.testing.allocator, reading, .{named});
}

test "render keeps an argument that starts with `@` from naming a file" {
    var s: Scratch = try .init();
    defer s.deinit();
    const args = try ensign.render(Pack, s.arena.allocator(), .{ .name = "@n", .files = &.{ "a", "@b" } });
    const want = [_][]const u8{ "--name=@n", "a", "--", "@b" };
    try std.testing.expectEqual(want.len, args.len);
    for (want, args) |w, g| try std.testing.expectEqualStrings(w, g);
    const back = try s.parse(Pack, args);
    try std.testing.expectEqualStrings("@b", back.files[1]);
    const Wrap = struct {
        command: union(enum) { other: ensign.External },
        pub const spec: ensign.Spec(@This()) = .{ .argument_files = .{ .max_bytes = 1, .max_depth = 1 } };
    };
    try std.testing.expectError(error.Unrepresentable, ensign.render(Wrap, s.arena.allocator(), .{ .command = .{ .other = .{ .name = "@x" } } }));
}

test "help says that arguments may come from a file" {
    var buffer: [2048]u8 = undefined;
    const page = try support.helpPage(Pack, &.{"--help"}, 80, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "\n      @<FILE>          Read arguments from a file, one a line\n") != null);
}

fn arbitrary(_: void, c: *shake.Case) !void {
    var s: Scratch = try .init();
    defer s.deinit();
    const pieces = [_][]const u8{ "-l", "3", "\n", "\r\n", "@", "--", "--name", "=", "\x00", "a", "-v", "@args", "\xff" };
    var data: std.ArrayList(u8) = .empty;
    for (0..shake.gen.intRange(c.source, usize, 0, 24)) |_| try data.appendSlice(s.arena.allocator(), shake.gen.oneOf(c.source, []const u8, &pieces));
    const named = try s.file("args", data.items);
    var diagnostic: ensign.Diagnostic = .{};
    if (ensign.parse(Pack, s.arena.allocator(), &.{named}, .{ .io = std.testing.io, .diagnostic = &diagnostic })) |outcome| {
        // Every positional is a line of the file.
        for (outcome.parsed.files) |f| try std.testing.expect(std.mem.find(u8, data.items, f) != null);
    } else |err| {
        try std.testing.expect(err != error.OutOfMemory and err != error.Canceled);
        var w: std.Io.Writer.Allocating = .init(s.arena.allocator());
        try diagnostic.write(&w.writer, .{});
    }
}

test "any file is read as arguments or refused with a message" {
    try shake.check(std.testing.allocator, {}, arbitrary, .{ .cases = 200 });
}

test "every shell passes over a file of arguments, and completes its name" {
    const Shade = enum { light, dark };
    const Paint = struct {
        shade: Shade = .light,
        quiet: bool = false,
        pub const spec: ensign.Spec(@This()) = .{
            .argument_files = .{ .max_bytes = 100, .max_depth = 1 },
            .options = .{ .shade = .{ .positional = true } },
        };
    };
    for (std.enums.values(ensign.Shell)) |shell| {
        shells.check(Paint, shell, "paint", &.{
            .{ .line = "paint @args ", .want = "dark light" },
            .{ .line = "paint @args --q", .want = "--quiet" },
            .{ .line = "paint @al", .want = "@alpha.txt", .only = .bash },
            // As bash itself splits the line, what follows the `@` is completed.
            .{ .line = "paint @al", .words = &.{ "paint", "@", "al" }, .want = "alpha.txt", .only = .bash },
            // zsh is told the `@` is no part of the path.
            .{ .line = "paint @al", .want = "alpha.txt", .only = .zsh },
            .{ .line = "paint @al", .want = "@alpha.txt", .only = .fish },
        }) catch |err| switch (err) {
            error.SkipZigTest => {},
            else => return err,
        };
    }
}
