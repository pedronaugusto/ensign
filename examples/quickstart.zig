//! A command line declared as a struct.
// --- README:quickstart ---
const std = @import("std");
const ensign = @import("ensign");

const Cli = struct {
    jobs: u16 = 1,
    release: bool = false,
    files: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{
        .name = "build",
        .about = "Build some files",
        .options = .{
            .jobs = .{ .short = 'j', .env = "BUILD_JOBS", .help = "How many to build at once" },
            .release = .{ .short = 'r', .help = "Optimize for speed" },
            .files = .{ .positional = true, .hint = .file, .help = "The files to build" },
        },
    };
};

pub fn main(init: std.process.Init) !void {
    // `--help` and mistakes are answered here, and the program exits.
    const cli = ensign.parseOrExit(Cli, init);
    var buffer: [256]u8 = undefined;
    var stdout = ensign.stdout(init.io, &buffer);
    try stdout.interface.print("jobs={d} release={} files={d}\n", .{ cli.jobs, cli.release, cli.files.len });
    try stdout.interface.flush();
}
// --- README:quickstart ---
