//! Environment fallbacks: the command line, then the environment, then the default.
const std = @import("std");
const ensign = @import("../ensign.zig");
const support = @import("support.zig");

const T = struct {
    jobs: u16 = 1,
    color: enum { auto, never } = .auto,
    fast: bool = false,
    verbose: u8 = 0,
    paths: []const []const u8 = &.{"default"},
    token: []const u8,
    quiet: bool = false,
    loud: bool = false,
    command: ?union(enum) { run: struct {
        level: u8 = 0,
        pub const spec: ensign.Spec(@This()) = .{ .options = .{ .level = .{ .env = "APP_LEVEL" } } };
    } } = null,

    pub const spec: ensign.Spec(@This()) = .{
        .options = .{
            .jobs = .{ .env = "APP_JOBS", .global = true },
            .color = .{ .env = "APP_COLOR" },
            .fast = .{ .env = "APP_FAST" },
            .verbose = .{ .env = "APP_VERBOSE", .count = true },
            .paths = .{ .env = "APP_PATHS", .delimiter = ':' },
            .token = .{ .env = "APP_TOKEN" },
            .quiet = .{ .env = "APP_QUIET" },
            .loud = .{ .env = "APP_LOUD" },
        },
        .conflicts = &.{&.{ .quiet, .loud }},
    };
};

const all = [_][2][]const u8{
    .{ "APP_JOBS", "8" },      .{ "APP_COLOR", "never" },  .{ "APP_FAST", "yes" }, .{ "APP_VERBOSE", "2" },
    .{ "APP_PATHS", "a:b:c" }, .{ "APP_TOKEN", "secret" }, .{ "APP_LEVEL", "5" },
};

test "the environment fills what the command line leaves" {
    var environ = try support.environ(&all);
    defer environ.deinit();
    const v = try support.parsedWith(T, &.{"run"}, .{ .environ = &environ });
    defer ensign.free(T, std.testing.allocator, &v);
    try std.testing.expectEqual(@as(u16, 8), v.jobs);
    try std.testing.expectEqual(.never, v.color);
    try std.testing.expect(v.fast);
    try std.testing.expectEqual(@as(u8, 2), v.verbose);
    try std.testing.expectEqual(@as(usize, 3), v.paths.len);
    try std.testing.expectEqualStrings("secret", v.token);
    try std.testing.expectEqual(@as(u8, 5), v.command.?.run.level);
}

test "the command line wins over the environment" {
    var environ = try support.environ(&all);
    defer environ.deinit();
    const v = try support.parsedWith(T, &.{ "--jobs=2", "--paths=x", "--token=t", "--no-fast", "run", "--level=1", "--jobs=3" }, .{ .environ = &environ });
    defer ensign.free(T, std.testing.allocator, &v);
    try std.testing.expectEqual(@as(u16, 3), v.jobs);
    try std.testing.expect(!v.fast);
    try std.testing.expectEqual(@as(usize, 1), v.paths.len);
    try std.testing.expectEqualStrings("t", v.token);
    try std.testing.expectEqual(@as(u8, 1), v.command.?.run.level);
}

test "without the environment, defaults stand and required options are missing" {
    const v = try support.parsed(T, &.{"--token=t"});
    try std.testing.expectEqual(@as(u16, 1), v.jobs);
    try std.testing.expectEqualStrings("default", v.paths[0]);
    try support.fails(T, &.{}, error.MissingOption, "program: missing option '--token <TOKEN>' (or set APP_TOKEN)");
}

test "an empty variable counts as unset" {
    var environ = try support.environ(&.{ .{ "APP_TOKEN", "" }, .{ "APP_JOBS", "" } });
    defer environ.deinit();
    try support.failsWith(T, &.{}, .{ .environ = &environ }, error.MissingOption, "program: missing option '--token <TOKEN>' (or set APP_TOKEN)");
}

test "a bad value names its variable" {
    var environ = try support.environ(&.{ .{ "APP_TOKEN", "t" }, .{ "APP_JOBS", "many" } });
    defer environ.deinit();
    try support.failsWith(T, &.{}, .{ .environ = &environ }, error.InvalidValue, "program: invalid value 'many' in APP_JOBS for '--jobs': expected an integer from 0 to 65535");
    var colour = try support.environ(&.{ .{ "APP_TOKEN", "t" }, .{ "APP_COLOR", "nevr" } });
    defer colour.deinit();
    try support.failsWith(T, &.{}, .{ .environ = &colour }, error.InvalidValue, "program: invalid value 'nevr' in APP_COLOR for '--color': expected one of auto, never; did you mean 'never'?");
}

test "conflicts: the command line refuses both, and silences the environment" {
    try support.fails(T, &.{ "--token=t", "--loud", "--quiet" }, error.Conflict, "program: '--quiet' cannot be used with '--loud'");
    var environ = try support.environ(&.{ .{ "APP_TOKEN", "t" }, .{ "APP_QUIET", "1" } });
    defer environ.deinit();
    const v = try support.parsedWith(T, &.{"--loud"}, .{ .environ = &environ });
    try std.testing.expect(v.loud and !v.quiet);
    const w = try support.parsedWith(T, &.{}, .{ .environ = &environ });
    try std.testing.expect(w.quiet and !w.loud);
}

test "what render writes parses back to the value whatever the environment holds" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environ = try support.environ(&(all ++ [_][2][]const u8{ .{ "APP_QUIET", "1" }, .{ "APP_LOUD", "1" } }));
    defer environ.deinit();
    for ([_]T{
        .{ .token = "mine", .verbose = 1, .command = .{ .run = .{} } },
        .{ .token = "mine", .verbose = 1, .loud = true, .jobs = 4, .color = .never },
        .{ .token = "mine", .verbose = 1, .quiet = true, .fast = true, .paths = &.{ "x", "y" } },
    }) |want| {
        const args = try ensign.render(T, arena.allocator(), want);
        const got = try support.parsedWith(T, args, .{ .environ = &environ });
        defer ensign.free(T, std.testing.allocator, &got);
        try std.testing.expectEqual(want.jobs, got.jobs);
        try std.testing.expectEqual(want.color, got.color);
        try std.testing.expectEqual(want.fast, got.fast);
        try std.testing.expectEqual(want.verbose, got.verbose);
        try std.testing.expectEqual(want.paths.len, got.paths.len);
        for (want.paths, got.paths) |w, g| try std.testing.expectEqualStrings(w, g);
        try std.testing.expectEqualStrings(want.token, got.token);
        try std.testing.expectEqual(want.quiet, got.quiet);
        try std.testing.expectEqual(want.loud, got.loud);
        try std.testing.expectEqual(want.command, got.command);
    }
}

test "render leaves an option without a spelling, or one that lacks what it needs, to its variable" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const Tls = struct {
        tls: bool = false,
        cert: ?[]const u8 = null,
        level: u8 = 0,
        pub const spec: ensign.Spec(@This()) = .{
            .options = .{ .tls = .{ .env = "TLS" }, .cert = .{ .env = "TLS_CERT" }, .level = .{ .env = "LEVEL", .count = true } },
            .requires = &.{.{ .option = .tls, .needs = &.{.cert} }},
        };
    };
    const bare = try ensign.render(Tls, arena.allocator(), .{});
    try std.testing.expectEqual(@as(usize, 0), bare.len);
    const args = try ensign.render(Tls, arena.allocator(), .{ .cert = "c" });
    try std.testing.expectEqual(@as(usize, 2), args.len);
    try std.testing.expectEqualStrings("--cert=c", args[0]);
    try std.testing.expectEqualStrings("--tls=false", args[1]);
}

test "render refuses two options of one conflict group" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environ = try support.environ(&.{ .{ "APP_TOKEN", "t" }, .{ "APP_QUIET", "1" }, .{ "APP_LOUD", "1" } });
    defer environ.deinit();
    // The environment may give both, which no command line does.
    const v = try support.parsedWith(T, &.{}, .{ .environ = &environ });
    try std.testing.expect(v.quiet and v.loud);
    try std.testing.expectError(error.Unrepresentable, ensign.render(T, arena.allocator(), v));
}

const Traced = struct {
    jobs: u16 = 1,
    color: enum { auto, never } = .auto,
    ci: bool = false,
    tags: []const []const u8 = &.{},
    level: u8 = 0,
    command: ?union(enum) {
        run: struct {
            file: []const u8 = "",
            rest: []const []const u8 = &.{},
            fast: bool = false,
            pub const spec: ensign.Spec(@This()) = .{ .options = .{ .file = .{ .positional = true }, .rest = .{ .positional = true } } };
        },
        stop,
        other: ensign.External,
    } = null,

    pub const spec: ensign.Spec(@This()) = .{
        .options = .{ .jobs = .{ .env = "APP_JOBS" }, .tags = .{ .env = "APP_TAGS" }, .level = .{ .global = true, .env = "APP_LEVEL" } },
        .implies = &.{.{ .option = .ci, .sets = .{ .color = .never } }},
    };
};

test "origins say what gave each value" {
    var environ = try support.environ(&.{ .{ "APP_JOBS", "3" }, .{ "APP_TAGS", "x" }, .{ "APP_LEVEL", "1" } });
    defer environ.deinit();
    var origins: ensign.Origins(Traced) = .{};
    const v = try support.parsedWith(Traced, &.{ "--ci", "run", "--level=2", "a", "b" }, .{ .environ = &environ, .origins = &origins });
    defer ensign.free(Traced, std.testing.allocator, &v);
    try std.testing.expectEqual(ensign.Origin.environment, origins.jobs);
    try std.testing.expectEqual(ensign.Origin.environment, origins.tags);
    try std.testing.expectEqual(ensign.Origin.implied, origins.color);
    try std.testing.expectEqual(ensign.Origin.command_line, origins.ci);
    // A global option given below its command is still the root's.
    try std.testing.expectEqual(ensign.Origin.command_line, origins.level);
    const run = origins.command.?.run;
    try std.testing.expectEqual(ensign.Origin.command_line, run.file);
    try std.testing.expectEqual(ensign.Origin.command_line, run.rest);
    try std.testing.expectEqual(ensign.Origin.default, run.fast);
}

test "a value given is the command line's even where it is the default, and origins are filled anew" {
    var origins: ensign.Origins(Traced) = .{};
    _ = try support.parsedWith(Traced, &.{ "--jobs=1", "stop" }, .{ .origins = &origins });
    try std.testing.expectEqual(ensign.Origin.command_line, origins.jobs);
    try std.testing.expect(origins.command.? == .stop);
    _ = try support.parsedWith(Traced, &.{}, .{ .origins = &origins });
    try std.testing.expectEqual(ensign.Origin.default, origins.jobs);
    try std.testing.expect(origins.command == null);
    _ = try support.parsedWith(Traced, &.{"thing"}, .{ .origins = &origins });
    try std.testing.expect(origins.command.? == .other);
}

test "a variable a conflict silences gives nothing" {
    var environ = try support.environ(&.{ .{ "APP_TOKEN", "t" }, .{ "APP_QUIET", "1" } });
    defer environ.deinit();
    var origins: ensign.Origins(T) = .{};
    _ = try support.parsedWith(T, &.{"--loud"}, .{ .environ = &environ, .origins = &origins });
    try std.testing.expectEqual(ensign.Origin.default, origins.quiet);
    try std.testing.expectEqual(ensign.Origin.command_line, origins.loud);
    try std.testing.expectEqual(ensign.Origin.environment, origins.token);
}
