//! Structs of options that several commands hold: their names and variables
//! with a prefix, their defaults, their relations, and where they are read
//! back, written and shown.
const std = @import("std");
const ensign = @import("../ensign.zig");
const support = @import("support.zig");
const testing = std.testing;

const Tls = struct {
    cert: ?[]const u8 = null,
    key: ?[]const u8 = null,
    verify: bool = true,

    pub const spec: ensign.Spec(@This()) = .{
        .options = .{ .cert = .{ .short = 'c', .aliases = &.{"certificate"} } },
        .requires = &.{.{ .option = .cert, .needs = &.{.key} }},
    };
};

const Db = struct {
    host: []const u8,
    port: u16 = 5432,
    replicas: []const []const u8 = &.{},
    tls: Tls = .{},

    pub const spec: ensign.Spec(@This()) = .{ .options = .{
        .host = .{ .short = 'H', .env = "HOST", .help = "Where it listens" },
        .tls = .{ .prefix = "tls-", .section = "TLS" },
    } };
};

const Serve = struct {
    from: Db,
    /// A default of the command's own, over the struct's.
    to: Db = .{ .host = "localhost", .port = 6543 },
    json: bool = false,

    pub const spec: ensign.Spec(@This()) = .{
        .options = .{
            .from = .{ .prefix = "from-", .env_prefix = "FROM_", .section = "Source" },
            .to = .{ .prefix = "to-", .env_prefix = "TO_" },
        },
        .conflicts = &.{&.{ .json, .@"to.port" }},
    };
};

const Tool = struct {
    command: union(enum) { serve: Serve, ping: Ping },

    const Ping = struct {
        db: Db,
        count: u8 = 1,
    };
    pub const spec: ensign.Spec(@This()) = .{ .name = "tool" };
};

test "a struct of options stands among a command's, its names and variables under a prefix" {
    var environ = try support.environ(&.{ .{ "FROM_HOST", "a" }, .{ "HOST", "nobody's" } });
    defer environ.deinit();
    var origins: ensign.Origins(Tool) = .{};
    const args = [_][]const u8{ "serve", "--from-port=1", "--from-replicas=x", "--from-replicas", "y", "--no-from-tls-verify", "--to-tls-certificate=c", "--to-tls-key=k" };
    const v = try support.parsedWith(Tool, &args, .{ .environ = &environ, .origins = &origins });
    defer ensign.free(Tool, testing.allocator, &v);
    const s = v.command.serve;
    try testing.expectEqualStrings("a", s.from.host);
    try testing.expectEqual(1, s.from.port);
    try testing.expectEqual(2, s.from.replicas.len);
    try testing.expectEqualStrings("y", s.from.replicas[1]);
    try testing.expect(!s.from.tls.verify);
    try testing.expect(s.to.tls.verify);
    try testing.expectEqualStrings("c", s.to.tls.cert.?);
    try testing.expectEqualStrings("localhost", s.to.host);
    try testing.expectEqual(6543, s.to.port);
    const o = origins.command.?.serve;
    try testing.expectEqual(ensign.Origin.environment, o.from.host);
    try testing.expectEqual(ensign.Origin.command_line, o.from.replicas);
    try testing.expectEqual(ensign.Origin.command_line, o.to.tls.key);
    try testing.expectEqual(ensign.Origin.default, o.to.port);
}

test "without a prefix the options have the names they give themselves, short ones too" {
    const v = try support.parsed(Tool, &.{ "ping", "-Hb", "--port=9" });
    defer ensign.free(Tool, testing.allocator, &v);
    try testing.expectEqualStrings("b", v.command.ping.db.host);
    try testing.expectEqual(9, v.command.ping.db.port);
    try support.fails(Tool, &.{ "serve", "-Hb" }, error.UnknownOption, "tool serve: unknown option '-H'");
}

test "what a struct of options requires is asked for by the names the command gives" {
    try support.fails(Tool, &.{"serve"}, error.MissingOption, "tool serve: missing option '--from-host <HOST>' (or set FROM_HOST)");
    try support.fails(Tool, &.{ "serve", "--from-host=a", "--to-tls-cert=c" }, error.MissingOption, "tool serve: '--to-tls-cert' needs '--to-tls-key <KEY>'");
    try support.fails(Tool, &.{ "serve", "--from-host=a", "--json", "--to-port=1" }, error.Conflict, "tool serve: '--json' cannot be used with '--to-port'");
    try support.fails(Tool, &.{ "ping", "--host=a", "--port=none" }, error.InvalidValue, "tool ping: invalid value 'none' for '--port': expected an integer from 0 to 65535");
}

test "rules of a struct of options hold where it is held: one of a group, and a value implied" {
    const Out = struct {
        json: bool = false,
        text: bool = false,
        width: u8 = 80,
        pub const spec: ensign.Spec(@This()) = .{
            .conflicts = &.{&.{ .json, .text }},
            .required_groups = &.{&.{ .json, .text }},
            .implies = &.{.{ .option = .json, .sets = .{ .width = 0 } }},
        };
    };
    const T = struct {
        log: Out,
        pub const spec: ensign.Spec(@This()) = .{ .options = .{ .log = .{ .prefix = "log-" } } };
    };
    const v = try support.parsed(T, &.{"--log-json"});
    try testing.expectEqual(0, v.log.width);
    try support.fails(T, &.{}, error.MissingOption, "program: missing one of '--log-json', '--log-text'");
    try support.fails(T, &.{ "--log-json", "--log-text" }, error.Conflict, "program: '--log-json' cannot be used with '--log-text'");
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    // The width is not what the option implies, so it is written.
    const args = try ensign.render(T, arena.allocator(), .{ .log = .{ .json = true } });
    try testing.expectEqual(2, args.len);
    try testing.expectEqualStrings("--log-json", args[0]);
    try testing.expectEqualStrings("--log-width=80", args[1]);
}

test "a struct of options may hold positionals, in the command's order" {
    const Files = struct {
        from: []const u8,
        to: []const u8 = "out",
        pub const spec: ensign.Spec(@This()) = .{ .options = .{ .from = .{ .positional = true }, .to = .{ .positional = true } } };
    };
    const T = struct { files: Files, quiet: bool = false };
    const v = try support.parsed(T, &.{ "a", "--quiet" });
    try testing.expectEqualStrings("a", v.files.from);
    try testing.expectEqualStrings("out", v.files.to);
    try support.fails(T, &.{}, error.MissingArgument, "program: missing argument <FROM>");
}

test "what is rendered parses to the same options, prefixes and all" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const v: Tool = .{ .command = .{ .serve = .{
        .from = .{ .host = "a", .replicas = &.{ "x", "y" }, .tls = .{ .verify = false } },
        .to = .{ .host = "localhost", .port = 1, .tls = .{ .cert = "c", .key = "k" } },
    } } };
    const args = try ensign.render(Tool, arena.allocator(), v);
    const back = try support.parsed(Tool, args);
    defer ensign.free(Tool, testing.allocator, &back);
    try testing.expectEqualDeep(v, back);
}

test "help shows a shared option as the command spells it, under the heading it is given" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Tool, &.{ "serve", "--help" }, 90, &buffer);
    try testing.expectEqualStrings(
        \\Usage: tool serve [options] --from-host <HOST>
        \\
    , page[0 .. std.mem.findScalar(u8, page, '\n').? + 1]);
    for ([_][]const u8{
        "\nSource:\n",
        "\nTLS:\n",
        "--from-host <HOST>",
        "[env: FROM_HOST]",
        "--from-tls-cert, --from-tls-certificate <CERT>",
        "[requires: --to-tls-key]",
        "[conflicts: --to-port]",
        "[default: 6543]",
    }) |part| if (std.mem.find(u8, page, part) == null) {
        std.debug.print("no {s} in\n{s}\n", .{ part, page });
        return error.TestUnexpectedResult;
    };
}

test "completions offer the names the command gives" {
    var buffer: std.Io.Writer.Allocating = .init(testing.allocator);
    defer buffer.deinit();
    try ensign.writeCompletion(Tool, .bash, &buffer.writer, "tool");
    try testing.expect(std.mem.find(u8, buffer.written(), "--to-tls-certificate") != null);
    try testing.expect(std.mem.find(u8, buffer.written(), "--from-replicas") != null);
}

test "the program names an option of a held struct by the field that holds it" {
    const v: Tool = .{ .command = .{ .serve = .{ .from = .{ .host = "a" } } } };
    var buffer: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try ensign.mistake(Tool, &v, Serve, .{ .invalid = .{ .field = .@"from.host", .value = "a", .expected = "a host that answers" } }).writeMessage(&w);
    try testing.expectEqualStrings("tool serve: invalid value 'a' for '--from-host': expected a host that answers", w.buffered());
}
