//! The process's own arguments, environment and terminal.
const std = @import("std");
const builtin = @import("builtin");
const parser = @import("parse.zig");
const model = @import("model.zig");
const help = @import("help.zig");
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Warning = @import("diagnostic.zig").Warning;
const completer = @import("completer.zig");
const Style = @import("text.zig").Style;
const tree = @import("complete/tree.zig");
const console = @import("console.zig");
const text = @import("text.zig");
const Allocator = std.mem.Allocator;

const log = std.log.scoped(.ensign);

/// What `parseArgs` can fail with: parsing, or decoding the arguments.
pub const ArgsError = parser.Error || std.process.Args.Iterator.InitError;

/// Where help wraps when the terminal says nothing, and the widest it wraps.
pub const default_width = 80;
pub const max_width = 100;

/// Parses the process's arguments into a `T`. The program's name is the
/// declaration's `name`, else the first argument's base name. On Windows
/// the arguments are decoded as std decodes them, to WTF-8, into `arena`,
/// and text values borrow them there; elsewhere they borrow the process's
/// own. Lists are allocated with `arena` too. When the environment holds
/// `ENSIGN_COMPLETE`, a completion script is asking: the arguments are the
/// words typed, and the outcome is `.complete`. Where the declaration says
/// `multicall` and the first argument names a subcommand, that is the one
/// parsed, as if its name had been typed after the program's.
pub fn parseArgs(comptime T: type, arena: Allocator, args: std.process.Args, options: parser.Options(T)) ArgsError!parser.Outcome(T) {
    // Never deinitialized: on Windows and WASI the values borrow the
    // iterator's buffer, which lives in `arena`.
    var it = try args.iterateAllocator(arena);
    var with = options;
    var called: ?[]const u8 = null;
    if (it.next()) |first| {
        const started = programName(first);
        if (with.name == null and model.declared(T).name == null) with.name = started;
        if (comptime model.declared(T).multicall) called = calledAs(T, started);
    }
    if (options.environ) |environ| if (environ.get(completer.variable)) |asked| {
        var words: std.ArrayList([]const u8) = .empty;
        if (called) |name| try words.append(arena, name);
        while (it.next()) |arg| try words.append(arena, arg);
        // The request outlives the variable, which answering it removes from the map.
        return .{ .complete = request(T, try arena.dupe(u8, asked), words.items) };
    };
    if (comptime model.declared(T).multicall) {
        var after: After = .{ .first = called, .rest = &it };
        return parser.parseFrom(T, arena, &after, with);
    }
    return parser.parseFrom(T, arena, &it, with);
}

/// The name of the subcommand a process started as `started` runs, if one has
/// it, or an alias of it. File names have no case on Windows.
fn calledAs(comptime T: type, started: []const u8) ?[]const u8 {
    @setEvalBranchQuota(text.branch_quota);
    const same = if (builtin.target.os.tag == .windows) std.ascii.eqlIgnoreCase else sameBytes;
    inline for (comptime model.info(T).commands.?.list) |sub| if (!sub.external) {
        inline for (.{sub.name} ++ sub.aliases) |name| if (same(name, started)) return sub.name;
    };
    return null;
}

fn sameBytes(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// The process's arguments after a word that stands before them.
const After = struct {
    first: ?[]const u8,
    rest: *std.process.Args.Iterator,

    pub fn next(a: *After) ?[]const u8 {
        defer a.first = null;
        return a.first orelse a.rest.next();
    }
};

/// The request in `asked`, `<protocol>:<key>`, with `words` the arguments
/// after the program's name: the words before the cursor, then the one
/// being completed.
pub fn request(comptime T: type, asked: []const u8, words: []const []const u8) completer.Request {
    const prefix = if (words.len == 0) "" else words[words.len - 1];
    const before = if (words.len == 0) words else words[0 .. words.len - 1];
    const colon = std.mem.findScalar(u8, asked, ':') orelse asked.len;
    const version = std.fmt.parseInt(u32, asked[0..colon], 10) catch 0;
    if (version != completer.protocol or colon == asked.len)
        return .{ .key = "", .args = before, .prefix = prefix, .completer = null, .problem = "the completion script speaks another protocol than this program's 1; regenerate it" };
    const key = asked[colon + 1 ..];
    const answers = comptime tree.answers(T);
    const found = tree.answering(answers, key);
    return .{ .key = key, .args = before, .prefix = prefix, .completer = found, .problem = if (found == null) "nothing here completes by the program" else "" };
}

/// The base name of a program's path, without `.exe` on Windows.
pub fn programName(path: []const u8) []const u8 {
    const windows = builtin.target.os.tag == .windows;
    const cut = if (windows) std.mem.findLastAny(u8, path, "/\\") else std.mem.findScalarLast(u8, path, '/');
    const base = if (cut) |c| path[c + 1 ..] else path;
    if (windows and base.len > 4 and std.ascii.eqlIgnoreCase(base[base.len - 4 ..], ".exe")) return base[0 .. base.len - 4];
    return if (base.len == 0) path else base;
}

/// Parses the process's arguments, or answers for the program: `--help`
/// and `--version` print to standard output and exit 0 (the help of a command
/// that declares `help_when_empty` and was given nothing goes to standard
/// error, and exits 2), a deprecated option or subcommand prints a warning to
/// standard error and goes on, a completion
/// script's request is answered there too (1 and a message on standard error
/// when the completer fails), and a mistake prints its message and usage to
/// standard error and exits 2. Help wraps to the terminal, at most
/// `max_width` columns. Lists and decoded arguments live in the process's
/// arena.
pub fn parseOrExit(comptime T: type, init: std.process.Init) T {
    return parseOrExitWith(T, init, .{});
}

/// As `parseOrExit`, with options: a `name` for messages, an `environ` in
/// place of the process's, `origins` to fill, or a list for the `warnings`,
/// which are then the program's to show.
pub fn parseOrExitWith(comptime T: type, init: std.process.Init, options: parser.Options(T)) T {
    var diagnostic: Diagnostic = .{};
    var with = options;
    if (with.environ == null) with.environ = init.environ_map;
    if (with.io == null) with.io = init.io;
    if (with.diagnostic == null) with.diagnostic = &diagnostic;
    var warnings: std.ArrayList(Warning) = .empty;
    if (with.warnings == null) with.warnings = &warnings;
    const outcome = parseArgs(T, init.arena.allocator(), init.minimal.args, with) catch |err| switch (err) {
        error.OutOfMemory => std.process.fatal("out of memory reading the command line", .{}),
        error.Canceled => std.process.exit(1),
        else => exitWith(init, with.diagnostic.?.*),
    };
    switch (outcome) {
        .parsed => |v| {
            if (warnings.items.len != 0) warn(init, warnings.items);
            return v;
        },
        .help => |h| {
            var buffer: [4096]u8 = undefined;
            var w = if (h.asked) stdout(init.io, &buffer) else stderr(init.io, &buffer);
            const style = terminalStyle(init.io, if (h.asked) .stdout() else .stderr(), init.environ_map) catch std.process.exit(1);
            h.write(&w.interface, style) catch std.process.exit(1);
            w.interface.flush() catch std.process.exit(1);
            std.process.exit(if (h.asked) 0 else 2);
        },
        .version => |v| {
            var buffer: [256]u8 = undefined;
            var w = stdout(init.io, &buffer);
            v.write(&w.interface) catch std.process.exit(1);
            w.interface.flush() catch std.process.exit(1);
            std.process.exit(0);
        },
        .complete => |r| {
            var buffer: [4096]u8 = undefined;
            var w = stdout(init.io, &buffer);
            var c = r.completion(init.io, init.arena.allocator(), init.environ_map, &w.interface);
            r.answer(&c) catch |err| switch (err) {
                error.WriteFailed => std.process.exit(1),
                // The scripts discard standard error; a person running the line by hand reads it.
                error.Failed => std.process.fatal("completion failed: {s}", .{c.failure}),
            };
            w.interface.flush() catch std.process.exit(1);
            std.process.exit(0);
        },
    }
}

/// Writes `warnings` to standard error, a line each. The arguments parsed, so
/// a program whose standard error is closed goes on, and its log says so.
fn warn(init: std.process.Init, warnings: []const Warning) void {
    var buffer: [512]u8 = undefined;
    var w = stderr(init.io, &buffer);
    const style = terminalStyle(init.io, .stderr(), init.environ_map) catch std.process.exit(1);
    writeWarnings(&w.interface, warnings, style) catch |err| switch (err) {
        // Standard error is closed: only a program's own log function has it.
        error.WriteFailed => log.warn("{d} warnings about the arguments could not be written", .{warnings.len}),
    };
}

fn writeWarnings(w: *std.Io.Writer, warnings: []const Warning, style: Style) std.Io.Writer.Error!void {
    for (warnings) |warning| try warning.write(w, style);
    try w.flush();
}

/// Prints a mistake as `parseOrExit` prints one, its message and the
/// command's usage to standard error, and exits with status 2: for a mistake
/// the program found itself, made with `ensign.mistake`. A diagnostic that
/// names no program is given the process's name, or "program" where that
/// cannot be read for memory.
pub fn exitWith(init: std.process.Init, d: Diagnostic) noreturn {
    var shown = d;
    if (shown.program.len == 0) shown.program = processName(init) catch |err| switch (err) {
        error.OutOfMemory => "program",
    };
    var buffer: [1024]u8 = undefined;
    var w = stderr(init.io, &buffer);
    const style = terminalStyle(init.io, .stderr(), init.environ_map) catch std.process.exit(2);
    shown.write(&w.interface, style) catch std.process.exit(2);
    w.interface.flush() catch std.process.exit(2);
    std.process.exit(2);
}

/// The name the process was started by; empty where it was given none.
fn processName(init: std.process.Init) error{OutOfMemory}![]const u8 {
    var arguments = try init.minimal.args.iterateAllocator(init.arena.allocator());
    return if (arguments.next()) |first| programName(first) else "";
}

/// Standard output, written as the stream it is: each write goes where the
/// file stands, after what came before it, so output the shell appends
/// (`>> log`) is appended, and output that shares a file with standard error
/// (`> log 2>&1`) follows it in order. std's `File.writer` writes a regular
/// file at a position of its own, from 0: it overwrote what the file held
/// and what the other stream wrote. Every write ensign makes goes through
/// these two, and a program on ensign writes through them.
pub fn stdout(io: std.Io, buffer: []u8) std.Io.File.Writer {
    return stream(io, .stdout(), buffer);
}

/// Standard error, written as a stream: see `stdout`.
pub fn stderr(io: std.Io, buffer: []u8) std.Io.File.Writer {
    return stream(io, .stderr(), buffer);
}

fn stream(io: std.Io, file: std.Io.File, buffer: []u8) std.Io.File.Writer {
    return .initStreaming(file, io, buffer);
}

/// How help and mistakes are laid out in `file`: wrapped to its terminal,
/// at `default_width` where there is none and at `max_width` at most, and
/// coloured where a terminal reads them, unless the environment sets
/// `NO_COLOR` to anything but nothing (https://no-color.org) or `TERM` to
/// `dumb`. On Windows it asks the console to read escape sequences.
pub fn terminalStyle(io: std.Io, file: std.Io.File, environ: ?*const std.process.Environ.Map) std.Io.Cancelable!Style {
    const width: usize = (try terminalWidth(io, file, environ)) orelse default_width;
    return .{ .width = @min(width, max_width), .color = try colors(io, file, environ) };
}

fn colors(io: std.Io, file: std.Io.File, environ: ?*const std.process.Environ.Map) std.Io.Cancelable!bool {
    if (environ) |map| {
        if (map.get("NO_COLOR")) |set| if (set.len != 0) return false;
        if (map.get("TERM")) |term| if (std.mem.eql(u8, term, "dumb")) return false;
    }
    file.enableAnsiEscapeCodes(io) catch |err| switch (err) {
        error.Canceled => |e| return e,
        error.NotTerminalDevice, error.Unexpected => return false,
    };
    return true;
}

/// The columns of the terminal `file` writes to: `COLUMNS` when the
/// environment sets it to a number from 1 to 65535, else what the terminal
/// reports. Null when `file`
/// is no terminal. A cancel that lands while the terminal is asked is
/// `Canceled`, never taken for no terminal.
pub fn terminalWidth(io: std.Io, file: std.Io.File, environ: ?*const std.process.Environ.Map) std.Io.Cancelable!?u16 {
    if (environ) |map| if (map.get("COLUMNS")) |columns| {
        const width = std.fmt.parseInt(u16, columns, 10) catch |err| switch (err) {
            // As 0 is, no width: the terminal is asked.
            error.InvalidCharacter, error.Overflow => 0,
        };
        if (width > 0) return width;
    };
    const tty = try file.isTty(io);
    if (!tty) return null;
    if (builtin.target.os.tag == .windows) {
        const columns = try console.columns(io, file) orelse return null;
        return if (columns > 0) @intCast(columns) else null;
    } else if (@hasDecl(std.posix, "T") and std.posix.T != void and @hasDecl(std.posix.T, "IOCGWINSZ")) {
        var size: std.posix.winsize = .{ .row = 0, .col = 0, .xpixel = 0, .ypixel = 0 };
        const result = try io.operate(.{ .device_io_control = .{ .file = file, .code = std.posix.T.IOCGWINSZ, .arg = &size } });
        if (result.device_io_control < 0 or size.col == 0) return null;
        return size.col;
    } else return null;
}

test "a cancel while the terminal is asked for its width is Canceled, not no terminal" {
    const Canceling = struct {
        var vtable: std.Io.VTable = undefined;
        fn isTty(_: ?*anyopaque, _: std.Io.File) std.Io.Cancelable!bool {
            return error.Canceled;
        }
    };
    Canceling.vtable = std.testing.io.vtable.*;
    Canceling.vtable.fileIsTty = Canceling.isTty;
    const io: std.Io = .{ .userdata = std.testing.io.userdata, .vtable = &Canceling.vtable };
    try std.testing.expectError(error.Canceled, terminalWidth(io, .stdout(), null));
}

test "colours are for a terminal that reads them, and off under NO_COLOR" {
    const Terminal = struct {
        var vtable: std.Io.VTable = undefined;
        var reads: bool = true;
        fn enable(_: ?*anyopaque, _: std.Io.File) std.Io.File.EnableAnsiEscapeCodesError!void {
            if (!reads) return error.NotTerminalDevice;
        }
    };
    Terminal.vtable = std.testing.io.vtable.*;
    Terminal.vtable.fileEnableAnsiEscapeCodes = Terminal.enable;
    const io: std.Io = .{ .userdata = std.testing.io.userdata, .vtable = &Terminal.vtable };
    var environ: std.process.Environ.Map = .init(std.testing.allocator);
    defer environ.deinit();
    try environ.put("COLUMNS", "72");
    try std.testing.expectEqual(Style{ .width = 72, .color = true }, try terminalStyle(io, .stdout(), &environ));
    // What is no width leaves the question to the terminal.
    const asked = try terminalWidth(io, .stdout(), null);
    for ([_][]const u8{ "", "0", "wide", "65536" }) |none| {
        try environ.put("COLUMNS", none);
        try std.testing.expectEqual(asked, try terminalWidth(io, .stdout(), &environ));
    }
    try environ.put("COLUMNS", "72");
    // Set to nothing, it asks for nothing.
    try environ.put("NO_COLOR", "");
    try std.testing.expect((try terminalStyle(io, .stdout(), &environ)).color);
    try environ.put("NO_COLOR", "1");
    try std.testing.expect(!(try terminalStyle(io, .stdout(), &environ)).color);
    try environ.put("NO_COLOR", "");
    try environ.put("TERM", "dumb");
    try std.testing.expect(!(try terminalStyle(io, .stdout(), &environ)).color);
    try environ.put("TERM", "xterm");
    Terminal.reads = false;
    try std.testing.expectEqual(Style{ .width = 72, .color = false }, try terminalStyle(io, .stdout(), &environ));
}

test "program names" {
    try std.testing.expectEqualStrings("app", programName("/usr/bin/app"));
    try std.testing.expectEqualStrings("app", programName("app"));
    if (builtin.target.os.tag == .windows) try std.testing.expectEqualStrings("app", programName("C:\\bin\\app.EXE"));
}

test "what a stream writes to a file opened to append follows what the file held" {
    if (builtin.target.os.tag == .windows or builtin.target.os.tag == .wasi or builtin.target.os.tag == .freestanding) return error.SkipZigTest;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "log", .data = "first\n" });
    // as the shell opens it for `>> log`
    const fd = try std.posix.openat(tmp.dir.handle, "log", .{ .ACCMODE = .WRONLY, .APPEND = true }, 0);
    const file: std.Io.File = .{ .handle = fd, .flags = .{ .nonblocking = false } };
    var buffer: [16]u8 = undefined;
    var w = stream(io, file, &buffer);
    try w.interface.writeAll("second\n");
    try w.interface.flush();
    file.close(io);
    var read: [64]u8 = undefined;
    try std.testing.expectEqualStrings("first\nsecond\n", try tmp.dir.readFile(io, "log", &read));
}

test "two streams sharing a file write in the order they flush, neither over the other" {
    if (builtin.target.os.tag == .wasi or builtin.target.os.tag == .freestanding) return error.SkipZigTest;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    // as the shell gives standard output and standard error one file for `> log 2>&1`
    const file = try tmp.dir.createFile(io, "log", .{});
    var out_buffer: [16]u8 = undefined;
    var err_buffer: [16]u8 = undefined;
    var out = stream(io, file, &out_buffer);
    var err = stream(io, file, &err_buffer);
    try out.interface.writeAll("a line\n");
    try out.interface.flush();
    try err.interface.writeAll("a warning\n");
    try err.interface.flush();
    try out.interface.writeAll("the end\n");
    try out.interface.flush();
    file.close(io);
    var read: [64]u8 = undefined;
    try std.testing.expectEqualStrings("a line\na warning\nthe end\n", try tmp.dir.readFile(io, "log", &read));
}
