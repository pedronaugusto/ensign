//! Relations between options: an option that requires others, groups of
//! which one is required, and values an option implies; their precedence
//! against the command line and the environment, their messages, help, and
//! render writing what they need.
const std = @import("std");
const shake = @import("shakedown");
const ensign = @import("../ensign.zig");
const support = @import("support.zig");

const Color = enum { auto, always, never };

const Serve = struct {
    key: ?[]const u8 = null,
    cert: ?[]const u8 = null,
    ca: ?[]const u8 = null,
    token: ?[]const u8 = null,
    password: ?[]const u8 = null,
    ci: bool = false,
    color: Color = .auto,
    progress: bool = true,
    jobs: u16 = 0,
    quiet: bool = false,

    pub const spec: ensign.Spec(@This()) = .{
        .name = "serve",
        .options = .{
            .key = .{ .env = "SERVE_KEY", .help = "The private key" },
            .cert = .{ .value_name = "PATH", .env = "SERVE_CERT" },
            .ci = .{ .help = "Run as CI does" },
            .color = .{ .env = "SERVE_COLOR" },
            .token = .{ .env = "SERVE_TOKEN" },
            .password = .{ .env = "SERVE_PASSWORD" },
            .quiet = .{ .short = 'q' },
        },
        .requires = &.{.{ .option = .key, .needs = &.{ .cert, .ca } }},
        .required_groups = &.{&.{ .token, .password }},
        .conflicts = &.{&.{ .token, .password }},
        .implies = &.{
            .{ .option = .ci, .sets = .{ .color = .never, .progress = false, .quiet = true } },
            .{ .option = .quiet, .sets = .{ .jobs = 1 } },
        },
    };
};

test "an option given needs what it requires" {
    _ = try support.parsed(Serve, &.{ "--token=t", "--key=k", "--cert=c", "--ca=a" });
    _ = try support.parsed(Serve, &.{ "--token=t", "--cert=c" });
    try support.fails(Serve, &.{ "--token=t", "--key=k" }, error.MissingOption, "serve: '--key' needs '--cert <PATH>' (or set SERVE_CERT)");
    try support.fails(Serve, &.{ "--token=t", "--key=k", "--cert=c" }, error.MissingOption, "serve: '--key' needs '--ca <CA>'");
}

test "the environment gives an option and what it requires alike" {
    var env = try support.environ(&.{ .{ "SERVE_KEY", "k" }, .{ "SERVE_CERT", "c" } });
    defer env.deinit();
    try support.failsWith(Serve, &.{"--token=t"}, .{ .environ = &env }, error.MissingOption, "serve: '--key' needs '--ca <CA>'");
    const v = try support.parsedWith(Serve, &.{ "--token=t", "--ca=a" }, .{ .environ = &env });
    try std.testing.expectEqualStrings("c", v.cert.?);
}

test "a rule that holds at a value reads a type of the program's own by what it holds" {
    const Host = struct {
        name: []const u8,
        pub const ensign_value = .{ .contract = 1, .expected = "a host", .parse = parse };
        pub fn parse(bytes: []const u8) ?@This() {
            return if (bytes.len == 0) null else .{ .name = bytes };
        }
        pub fn format(h: @This(), w: *std.Io.Writer) std.Io.Writer.Error!void {
            try w.writeAll(h.name);
        }
    };
    const Send = struct {
        host: ?Host = null,
        key: ?[]const u8 = null,
        pub const spec: ensign.Spec(@This()) = .{ .name = "send", .requires = &.{.{ .option = .host, .needs = &.{.key}, .when = .{ .host = .{ .name = "far" } } }} };
    };
    // The argument's bytes are not the declaration's own.
    var far = "--host=far".*;
    _ = try support.parsed(Send, &.{"--host=near"});
    _ = try support.parsed(Send, &.{ &far, "--key=k" });
    try support.fails(Send, &.{&far}, error.MissingOption, "send: '--host=far' needs '--key <KEY>'");
}

test "a required group takes one of its options, and with a conflict exactly one" {
    try support.fails(Serve, &.{}, error.MissingOption, "serve: missing one of '--token', '--password'");
    _ = try support.parsed(Serve, &.{"--password=p"});
    try support.fails(Serve, &.{ "--token=t", "--password=p" }, error.Conflict, "serve: '--token' cannot be used with '--password'");
}

test "a required group that conflicts takes exactly one, from the environment and implied values too" {
    var env = try support.environ(&.{ .{ "SERVE_TOKEN", "t" }, .{ "SERVE_PASSWORD", "p" } });
    defer env.deinit();
    try support.failsWith(Serve, &.{}, .{ .environ = &env }, error.Conflict, "serve: '--token' cannot be used with '--password'");
    // The command line gives one, and the other's variable is dropped.
    const v = try support.parsedWith(Serve, &.{"--password=mine"}, .{ .environ = &env });
    try std.testing.expectEqualStrings("mine", v.password.?);
    try std.testing.expectEqual(null, v.token);
    const Login = struct {
        token: ?[]const u8 = null,
        password: ?[]const u8 = null,
        guest: bool = false,
        pub const spec: ensign.Spec(@This()) = .{
            .required_groups = &.{&.{ .token, .password }},
            .conflicts = &.{&.{ .token, .password }},
            .implies = &.{.{ .option = .guest, .sets = .{ .token = "guest" } }},
        };
    };
    const guest = try support.parsed(Login, &.{"--guest"});
    try std.testing.expectEqualStrings("guest", guest.token.?);
    try support.fails(Login, &.{ "--guest", "--password=p" }, error.Conflict, "program: '--token' cannot be used with '--password'");
}

test "an option implies values, below the command line and the environment" {
    const v = try support.parsed(Serve, &.{ "--token=t", "--ci" });
    try std.testing.expectEqual(Color.never, v.color);
    try std.testing.expect(!v.progress);
    try std.testing.expect(v.quiet);
    // An implied option implies in turn.
    try std.testing.expectEqual(@as(u16, 1), v.jobs);
    const given = try support.parsed(Serve, &.{ "--token=t", "--ci", "--color=always", "--jobs=8" });
    try std.testing.expectEqual(Color.always, given.color);
    try std.testing.expectEqual(@as(u16, 8), given.jobs);
    var env = try support.environ(&.{.{ "SERVE_COLOR", "always" }});
    defer env.deinit();
    const from_env = try support.parsedWith(Serve, &.{ "--token=t", "--ci" }, .{ .environ = &env });
    try std.testing.expectEqual(Color.always, from_env.color);
    const plain = try support.parsed(Serve, &.{"--token=t"});
    try std.testing.expectEqual(Color.auto, plain.color);
    try std.testing.expect(plain.progress);
}

test "help names what an option requires and implies, and the usage line its required groups" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Serve, &.{"--help"}, 200, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "Usage: serve [options] <--token|--password>\n") != null);
    try std.testing.expect(std.mem.find(u8, page, "The private key [env: SERVE_KEY] [requires: --cert, --ca]") != null);
    try std.testing.expect(std.mem.find(u8, page, "--token <TOKEN>        [env: SERVE_TOKEN] [conflicts: --password]\n") != null);
    try std.testing.expect(std.mem.find(u8, page, "Run as CI does [implies: --color=never, --no-progress, --quiet]") != null);
}

fn generate(s: *shake.Source) Serve {
    var v: Serve = .{};
    const words = [_][]const u8{ "a", "b", "c" };
    if (shake.gen.boolean(s)) v.key = shake.gen.oneOf(s, []const u8, &words);
    if (shake.gen.boolean(s)) v.cert = shake.gen.oneOf(s, []const u8, &words);
    if (shake.gen.boolean(s)) v.ca = shake.gen.oneOf(s, []const u8, &words);
    if (v.key != null) {
        v.cert = v.cert orelse "c";
        v.ca = v.ca orelse "a";
    }
    if (shake.gen.boolean(s)) v.token = "t" else v.password = "p";
    v.ci = shake.gen.boolean(s);
    v.color = shake.gen.enumValue(s, Color);
    v.progress = shake.gen.boolean(s);
    v.quiet = shake.gen.boolean(s);
    v.jobs = shake.gen.intRange(s, u16, 0, 3);
    return v;
}

fn roundTrip(_: void, c: *shake.Case) !void {
    const v = generate(c.source);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const args = try ensign.render(Serve, arena.allocator(), v);
    for (args) |a| c.note("arg '{s}'", .{a});
    const back = try support.parsed(Serve, args);
    try std.testing.expect(std.meta.eql(v.ci, back.ci));
    try std.testing.expectEqual(v.color, back.color);
    try std.testing.expectEqual(v.progress, back.progress);
    try std.testing.expectEqual(v.quiet, back.quiet);
    try std.testing.expectEqual(v.jobs, back.jobs);
    try std.testing.expectEqual(v.key == null, back.key == null);
    try std.testing.expectEqual(v.token == null, back.token == null);
}

test "render writes what the relations need, and the value parses back to itself" {
    try shake.check(std.testing.allocator, {}, roundTrip, .{ .cases = 2000 });
}

test "render writes the first of a required group that can be written" {
    const Listen = struct {
        token: ?[]const u8 = null,
        hosts: []const []const u8 = &.{},
        tls: bool = false,
        cert: ?[]const u8 = null,
        port: u16 = 80,
        pub const spec: ensign.Spec(@This()) = .{
            .required_groups = &.{&.{ .token, .hosts, .tls, .port }},
            .requires = &.{.{ .option = .tls, .needs = &.{.cert} }},
        };
    };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // The token is null, the list empty, and `--tls=false` needs a certificate.
    const v = try support.parsed(Listen, &.{"--port=80"});
    const args = try ensign.render(Listen, arena.allocator(), v);
    try std.testing.expectEqual(@as(usize, 1), args.len);
    try std.testing.expectEqualStrings("--port=80", args[0]);
    const Login = struct {
        token: ?[]const u8 = null,
        password: ?[]const u8 = null,
        pub const spec: ensign.Spec(@This()) = .{ .required_groups = &.{&.{ .token, .password }} };
    };
    try std.testing.expectError(error.Unrepresentable, ensign.render(Login, arena.allocator(), .{}));
}

test "a declaration without relations does no relation work" {
    var failing: std.testing.FailingAllocator = .init(std.testing.allocator, .{ .fail_index = 0 });
    const T = struct { a: bool = false, b: ?[]const u8 = null };
    _ = try ensign.parse(T, failing.allocator(), &.{ "--a", "--b=x" }, .{});
}

fn arbitrary(_: void, c: *shake.Case) !void {
    const pieces = [_][]const u8{ "--key=k", "--cert=c", "--ca=a", "--token=t", "--password=p", "--ci", "--no-ci", "--color=never", "--no-progress", "-q", "--jobs=3", "--key", "x" };
    const args = try c.gpa.alloc([]const u8, shake.gen.intRange(c.source, usize, 0, 6));
    for (args) |*a| a.* = shake.gen.oneOf(c.source, []const u8, &pieces);
    var diagnostic: ensign.Diagnostic = .{};
    if (ensign.parse(Serve, std.testing.allocator, args, .{ .diagnostic = &diagnostic })) |outcome| {
        const v = outcome.parsed;
        // What parsed holds every relation.
        if (v.key != null) try std.testing.expect(v.cert != null and v.ca != null);
        try std.testing.expect((v.token != null) != (v.password != null));
        if (v.ci) try std.testing.expect(v.quiet);
    } else |err| {
        var line: [512]u8 = undefined;
        var w: std.Io.Writer = .fixed(&line);
        try diagnostic.writeMessage(&w);
        try std.testing.expect(err != error.OutOfMemory);
    }
}

test "arbitrary command lines parse to values that hold every relation, or are refused with a message" {
    try shake.check(std.testing.allocator, {}, arbitrary, .{ .cases = 3000 });
}

const Sync = struct {
    mode: enum { local, remote } = .local,
    url: ?[]const u8 = null,
    tls: bool = false,
    strict: bool = false,
    cert: ?[]const u8 = null,

    pub const spec: ensign.Spec(@This()) = .{
        .name = "sync",
        .options = .{ .mode = .{ .env = "SYNC_MODE", .help = "Where to" }, .tls = .{ .help = "Encrypt" } },
        .requires = &.{
            .{ .option = .mode, .when = .{ .mode = .remote }, .needs = &.{.url} },
            .{ .option = .tls, .when = .{ .tls = true, .strict = true }, .needs = &.{.cert} },
        },
    };
};

test "a rule with a condition holds only while the values are those it names" {
    _ = try support.parsed(Sync, &.{"--mode=local"});
    _ = try support.parsed(Sync, &.{ "--mode=remote", "--url=u" });
    try support.fails(Sync, &.{"--mode=remote"}, error.MissingOption, "sync: '--mode=remote' needs '--url <URL>'");
    // The last value given is the one judged.
    _ = try support.parsed(Sync, &.{ "--mode=remote", "--mode=local" });
    _ = try support.parsed(Sync, &.{"--tls"});
    _ = try support.parsed(Sync, &.{ "--no-tls", "--strict" });
    try support.failsWith(Sync, &.{ "--strict", "--tls" }, .{}, error.MissingOption, "sync: '--tls --strict' needs '--cert <CERT>'");
    var env = try support.environ(&.{.{ "SYNC_MODE", "remote" }});
    defer env.deinit();
    try support.failsWith(Sync, &.{}, .{ .environ = &env }, error.MissingOption, "sync: '--mode=remote' needs '--url <URL>'");
    _ = try support.parsedWith(Sync, &.{"--mode=local"}, .{ .environ = &env });
}

test "help says when a rule holds" {
    var buffer: [4096]u8 = undefined;
    const page = try support.helpPage(Sync, &.{"--help"}, 200, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "[requires: --url when --mode=remote]") != null);
    try std.testing.expect(std.mem.find(u8, page, "Encrypt [requires: --cert when --tls --strict]") != null);
}

test "render writes what a rule needs only while it holds" {
    const Pick = struct {
        level: u8 = 0,
        seed: u8 = 7,
        pub const spec: ensign.Spec(@This()) = .{ .requires = &.{.{ .option = .level, .when = .{ .level = 9 }, .needs = &.{.seed} }} };
    };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const free_of_it = try ensign.render(Pick, arena.allocator(), .{ .level = 3 });
    try std.testing.expectEqual(1, free_of_it.len);
    const bound = try ensign.render(Pick, arena.allocator(), .{ .level = 9 });
    try std.testing.expectEqual(2, bound.len);
    try std.testing.expectEqualStrings("--seed=7", bound[1]);
    try std.testing.expectEqual(9, (try support.parsed(Pick, bound)).level);
}

const Fetch = struct {
    list: bool = false,
    jobs: u16 = 1,
    token: ?[]const u8 = null,
    anonymous: bool = false,
    tags: []const []const u8 = &.{},
    names: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{
        .name = "fetch",
        .options = .{
            .list = .{ .short = 'l', .alone = true, .help = "List what there is" },
            .jobs = .{ .env = "FETCH_JOBS" },
            .names = .{ .positional = true },
        },
        // `--token` is required unless `--anonymous` is given.
        .required_groups = &.{&.{ .token, .anonymous }},
    };
};

test "an option given alone lifts a required group, and nothing stands beside it" {
    try std.testing.expect((try support.parsed(Fetch, &.{"--list"})).list);
    try support.fails(Fetch, &.{}, error.MissingOption, "fetch: missing one of '--token', '--anonymous'");
    try support.fails(Fetch, &.{ "-l", "--jobs=2" }, error.Conflict, "fetch: '--list' cannot be used with '--jobs'");
    try support.fails(Fetch, &.{ "--tags=a", "--list" }, error.Conflict, "fetch: '--list' cannot be used with '--tags'");
    try support.fails(Fetch, &.{ "--list", "a", "b" }, error.Conflict, "fetch: '--list' cannot be used with '[NAMES]...'");
    // A variable is nothing the person gave beside it.
    var env = try support.environ(&.{.{ "FETCH_JOBS", "4" }});
    defer env.deinit();
    const v = try support.parsedWith(Fetch, &.{"--list"}, .{ .environ = &env });
    try std.testing.expectEqual(4, v.jobs);
}

test "an option given alone stands beside no subcommand" {
    const T = struct {
        version_list: bool = false,
        command: ?union(enum) { run: struct { files: []const []const u8 = &.{} }, stop } = null,
        pub const spec: ensign.Spec(@This()) = .{ .name = "tool", .options = .{ .version_list = .{ .alone = true } } };
    };
    _ = try support.parsed(T, &.{"--version-list"});
    try support.fails(T, &.{ "--version-list", "stop" }, error.Conflict, "tool: '--version-list' cannot be used with 'stop'");
    // The lists of the subcommand that was read are released.
    try support.fails(T, &.{ "--version-list", "run", "--files=a" }, error.Conflict, "tool: '--version-list' cannot be used with 'run'");
}

test "render writes an option given alone by itself, and refuses what stands beside it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const alone = try ensign.render(Fetch, arena.allocator(), .{ .list = true });
    try std.testing.expectEqual(1, alone.len);
    try std.testing.expectEqualStrings("--list", alone[0]);
    try std.testing.expectError(error.Unrepresentable, ensign.render(Fetch, arena.allocator(), .{ .list = true, .jobs = 2 }));
    try std.testing.expectError(error.Unrepresentable, ensign.render(Fetch, arena.allocator(), .{ .list = true, .names = &.{"a"} }));
}

test "help says an option is given alone" {
    var buffer: [1024]u8 = undefined;
    const page = try support.helpPage(Fetch, &.{"--help"}, 80, &buffer);
    try std.testing.expect(std.mem.find(u8, page, "List what there is [given alone]") != null);
}
