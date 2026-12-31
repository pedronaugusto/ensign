//! The process's own arguments, as `std.process.Args` holds them on each
//! system: bytes on POSIX, WTF-16 decoded to WTF-8 on Windows.
const std = @import("std");
const builtin = @import("builtin");
const ensign = @import("../ensign.zig");

const T = struct {
    name: []const u8 = "",
    count: u8 = 0,
    rest: []const []const u8 = &.{},
    pub const spec: ensign.Spec(@This()) = .{ .options = .{ .count = .{ .short = 'c' }, .rest = .{ .positional = true } } };
};

fn args(comptime ascii: []const u8, comptime tail: []const u16) std.process.Args {
    if (builtin.target.os.tag == .windows) {
        const line = comptime std.unicode.utf8ToUtf16LeStringLiteral(ascii) ++ tail;
        return .{ .vector = line };
    }
    var words = std.mem.tokenizeScalar(u8, ascii, ' ');
    const S = struct {
        var vector: [8][*:0]const u8 = undefined;
        var storage: [8][64:0]u8 = undefined;
    };
    var n: usize = 0;
    while (words.next()) |word| : (n += 1) {
        @memcpy(S.storage[n][0..word.len], word);
        S.storage[n][word.len] = 0;
        S.vector[n] = S.storage[n][0..word.len :0];
    }
    return .{ .vector = S.vector[0..n] };
}

test "the process's arguments, with the program's name taken from the first" {
    if (builtin.target.os.tag == .wasi or builtin.target.os.tag == .freestanding) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const outcome = try ensign.parseArgs(T, arena.allocator(), args("/usr/local/bin/tool --name=x -c 7 a b", &.{}), .{});
    const v = outcome.parsed;
    try std.testing.expectEqualStrings("x", v.name);
    try std.testing.expectEqual(@as(u8, 7), v.count);
    try std.testing.expectEqual(@as(usize, 2), v.rest.len);
    var diagnostic: ensign.Diagnostic = .{};
    try std.testing.expectError(error.UnknownOption, ensign.parseArgs(T, arena.allocator(), args("/usr/local/bin/tool --nmae", &.{}), .{ .diagnostic = &diagnostic }));
    try std.testing.expectEqualStrings("tool", diagnostic.program);
}

test "arguments that are not UTF-8 reach the value as std decodes them" {
    if (builtin.target.os.tag == .wasi or builtin.target.os.tag == .freestanding) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    if (builtin.target.os.tag == .windows) {
        // An unpaired surrogate is WTF-8 after decoding: ED A0 80.
        const outcome = try ensign.parseArgs(T, arena.allocator(), args("tool --name=", &.{0xD800}), .{});
        try std.testing.expectEqualStrings("\xed\xa0\x80", outcome.parsed.name);
    } else {
        const raw: [*:0]const u8 = "--name=\xff\xfe";
        var vector = [_][*:0]const u8{ "tool", raw };
        const outcome = try ensign.parseArgs(T, arena.allocator(), .{ .vector = &vector }, .{});
        try std.testing.expectEqualStrings("\xff\xfe", outcome.parsed.name);
    }
}

fn echo(c: *ensign.Completion) ensign.Completion.Error!void {
    for (c.args) |a| try c.add(a, "");
    try c.add(c.prefix, "the word completed");
}

test "a completion script's request is the outcome when the environment asks" {
    if (builtin.target.os.tag == .wasi or builtin.target.os.tag == .freestanding) return error.SkipZigTest;
    const Asked = struct {
        name: []const u8 = "",
        pub const spec: ensign.Spec(@This()) = .{ .options = .{ .name = .{ .complete = echo } } };
    };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environ: std.process.Environ.Map = .init(std.testing.allocator);
    defer environ.deinit();
    try environ.put("ENSIGN_COMPLETE", "1::--name");
    const outcome = try ensign.parseArgs(Asked, arena.allocator(), args("tool --name x", &.{}), .{ .environ = &environ });
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    var c = outcome.complete.completion(std.testing.io, arena.allocator(), &environ, &w);
    try outcome.complete.answer(&c);
    try std.testing.expectEqualStrings("--name\nx\tthe word completed\n", w.buffered());
    try std.testing.expectEqualStrings(":--name", outcome.complete.key);
}

fn withEnvironment(c: *ensign.Completion) ensign.Completion.Error!void {
    // What a program started with the map would find in its environment.
    const environ = c.environ orelse return c.fail("no environment");
    if (environ.get("ENSIGN_COMPLETE") != null) return c.fail("the environment still holds the request");
    try c.add(environ.get("HOME") orelse "", "");
}

test "a completer's environment holds the variables but not the request" {
    const Asked = struct {
        name: []const u8 = "",
        pub const spec: ensign.Spec(@This()) = .{ .options = .{ .name = .{ .complete = withEnvironment } } };
    };
    var environ: std.process.Environ.Map = .init(std.testing.allocator);
    defer environ.deinit();
    try environ.put("ENSIGN_COMPLETE", "1::--name");
    try environ.put("HOME", "/home/me");
    const request = ensign.completionRequest(Asked, "1::--name", &.{ "--name", "" });
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    var c = request.completion(std.testing.io, std.testing.allocator, &environ, &w);
    try request.answer(&c);
    try std.testing.expectEqualStrings("/home/me\n", w.buffered());
}

test "a process started under a subcommand's name runs it" {
    if (builtin.target.os.tag == .wasi or builtin.target.os.tag == .freestanding) return error.SkipZigTest;
    const Box = struct {
        verbose: bool = false,
        command: ?union(enum) { list: struct { all: bool = false }, head: struct { lines: u32 = 10 } } = null,
        pub const spec: ensign.Spec(@This()) = .{ .name = "box", .multicall = true, .commands = .{ .list = .{ .aliases = &.{"ls"} } } };
    };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const by_name = try ensign.parseArgs(Box, arena.allocator(), args("/bin/head --lines=3", &.{}), .{});
    try std.testing.expectEqual(3, by_name.parsed.command.?.head.lines);
    const by_alias = try ensign.parseArgs(Box, arena.allocator(), args("ls --all", &.{}), .{});
    try std.testing.expect(by_alias.parsed.command.?.list.all);
    const itself = try ensign.parseArgs(Box, arena.allocator(), args("/bin/box --verbose head", &.{}), .{});
    try std.testing.expect(itself.parsed.verbose);
    try std.testing.expectEqual(10, itself.parsed.command.?.head.lines);
    var diagnostic: ensign.Diagnostic = .{};
    try std.testing.expectError(error.UnknownOption, ensign.parseArgs(Box, arena.allocator(), args("head --verbos", &.{}), .{ .diagnostic = &diagnostic }));
    var buffer: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try diagnostic.writeMessage(&w);
    try std.testing.expectEqualStrings("box head: unknown option '--verbos'", w.buffered());
}
