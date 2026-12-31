//! A value type of the program's own, options in groups, and a configuration's value where the
//! command line gave none.
const std = @import("std");
const ensign = @import("ensign");

// --- README:value ---
pub const Address = struct {
    octets: [4]u8,
    port: u16,

    pub const ensign_value = .{
        .contract = 1,
        .expected = "an address such as 10.0.0.1:8080",
        .parse = parse, // fn ([]const u8) E!Address, or ?Address
        .refused = .{ .PortRange = "a port from 1 to 65535" },
    };
    pub fn parse(bytes: []const u8) error{ Malformed, PortRange }!Address {
        const host, const port = std.mem.cutScalar(u8, bytes, ':') orelse return error.Malformed;
        var address: Address = .{ .octets = undefined, .port = std.fmt.parseInt(u16, port, 10) catch |err| switch (err) {
            error.Overflow => return error.PortRange,
            error.InvalidCharacter => return error.Malformed,
        } };
        if (address.port == 0) return error.PortRange;
        var parts = std.mem.splitScalar(u8, host, '.');
        for (&address.octets) |*octet| octet.* = std.fmt.parseInt(u8, parts.next() orelse "", 10) catch return error.Malformed;
        return if (parts.next() == null) address else error.Malformed;
    }
    pub fn format(a: Address, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{d}.{d}.{d}.{d}:{d}", .{ a.octets[0], a.octets[1], a.octets[2], a.octets[3], a.port });
    }
};
// --- README:value ---

const Color = enum { auto, always, never };

// --- README:shared ---
/// Options every command that opens the store takes.
const Store = struct {
    url: []const u8 = "file:store.db",
    cert: ?[]const u8 = null,
    key: ?[]const u8 = null,

    pub const spec: ensign.Spec(@This()) = .{
        .options = .{ .url = .{ .env = "STORE_URL", .help = "Where the store is" } },
        .requires = &.{.{ .option = .cert, .needs = &.{.key} }},
    };
};

const Copy = struct {
    from: Store = .{}, // --from-url, --from-cert, --from-key
    to: Store = .{ .url = "file:copy.db" }, // --to-url, --to-cert, --to-key

    pub const spec: ensign.Spec(@This()) = .{ .options = .{
        .from = .{ .prefix = "from-", .env_prefix = "FROM_", .section = "Source" },
        .to = .{ .prefix = "to-", .env_prefix = "TO_", .section = "Target" },
    } };
};
// --- README:shared ---

const Cli = struct {
    listen: Address = .{ .octets = .{ 127, 0, 0, 1 }, .port = 8080 },
    color: Color = .auto,
    store: Store = .{},
    command: ?union(enum) { copy: Copy } = null,

    pub const spec: ensign.Spec(@This()) = .{
        .name = "server",
        .about = "Serve a folder",
        .options = .{
            .listen = .{ .section = "Network", .help = "Where to listen" },
            .color = .{ .section = "Output", .help = "When to colour the output" },
            .store = .{ .section = "Store" },
        },
        // --- README:groups ---
        .groups = &.{
            .{ .heading = "Network", .help = "These reach the server." },
            .{ .heading = "Output" },
            .{ .heading = "Store" },
        },
        // --- README:groups ---
    };
};

/// Stands for what the program read from its configuration file.
const config: struct { color: Color } = .{ .color = .never };

pub fn main(init: std.process.Init) !void {
    // --- README:origins ---
    var origins: ensign.Origins(Cli) = .{};
    var cli = ensign.parseOrExitWith(Cli, init, .{ .origins = &origins });
    if (origins.color == .default) cli.color = config.color;
    // --- README:origins ---
    var buffer: [256]u8 = undefined;
    var stdout = ensign.stdout(init.io, &buffer);
    try stdout.interface.print("listen={f} color={t} store={s}\n", .{ cli.listen, cli.color, cli.store.url });
    if (cli.command) |command| try stdout.interface.print("copy {s} to {s}\n", .{ command.copy.from.url, command.copy.to.url });
    try stdout.interface.flush();
}
