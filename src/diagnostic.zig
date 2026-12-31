//! What went wrong on a command line, in words a person can act on.
const std = @import("std");
const text = @import("text.zig");
const Writer = std.Io.Writer;

/// A command the parser read: its place below the program, and its usage
/// and help, which the declaration generates.
pub const Page = struct {
    /// The subcommand names below the program, space-separated; empty at the root.
    path: []const u8,
    /// The help flag's long name, when the command answers one.
    help_flag: ?[]const u8,
    writeUsage: *const fn (w: *Writer, program: []const u8, style: text.Style) Writer.Error!void,
    writeHelp: *const fn (w: *Writer, program: []const u8, style: text.Style) Writer.Error!void,
    /// The help without the declaration's `details`, as `-h` prints it.
    writeBrief: *const fn (w: *Writer, program: []const u8, style: text.Style) Writer.Error!void,

    /// `program` and the path, as the command line spells the command.
    pub fn writeName(p: *const Page, w: *Writer, program: []const u8) Writer.Error!void {
        try text.writeEscaped(w, program);
        if (p.path.len != 0) try w.print(" {s}", .{p.path});
    }
};

/// The kinds of mistake. Each but `refused` and `too_many` belongs to one error
/// of the parser's. `error.MissingOption` has three: `missing_option`,
/// `required_by` and `missing_one`; `too_few` is `error.MissingValue`, and
/// `too_many` is `error.UnexpectedValue` of an option and
/// `error.UnexpectedArgument` of a positional.
pub const Problem = enum {
    unknown_option,
    unknown_command,
    unexpected_argument,
    missing_value,
    unexpected_value,
    invalid_value,
    missing_option,
    missing_argument,
    missing_command,
    conflict,
    /// An option given needs another that was not.
    required_by,
    /// None of a required group's options was given.
    missing_one,
    /// A list was given fewer values than it takes.
    too_few,
    /// A list was given more values than it takes.
    too_many,
    /// A file of arguments could not be read.
    argument_file,
    /// The program refused what parsed, for a reason of its own.
    refused,
};

/// Filled by the parser when it returns an error other than
/// `OutOfMemory`, or made by `ensign.mistake`. Every slice borrows from the
/// arguments, the environment, the declaration or what the program gave.
pub const Diagnostic = struct {
    problem: Problem = .unexpected_argument,
    /// The command whose arguments were being read.
    page: ?*const Page = null,
    /// The program's name in the message; "program" is written when empty.
    program: []const u8 = "",
    /// What the command line held that the command does not take: the unknown
    /// option or command, or the unexpected argument; or the `@path` of a file
    /// of arguments.
    argument: []const u8 = "",
    /// The option or positional, as help spells it: `--jobs`, `<FILE>`; the
    /// option as it was written where it was given a value it does not take.
    option: []const u8 = "",
    /// The value that did not parse.
    value: []const u8 = "",
    /// What the value had to be, or how many there may be, or the commands
    /// there are, or why a file of arguments could not be read.
    expected: []const u8 = "",
    /// How many values were given, where that is the mistake.
    count: usize = 0,
    /// The closest known name to an unknown one.
    suggestion: ?[]const u8 = null,
    /// The option the conflicting one was given with, or the one that
    /// needs a missing option.
    other: []const u8 = "",
    /// The variable a bad value came from, or one that could give a
    /// missing option.
    env: ?[]const u8 = null,
    /// What a program's own refusal says.
    message: []const u8 = "",

    fn name(d: Diagnostic) []const u8 {
        return if (d.program.len == 0) "program" else d.program;
    }

    /// One line saying what is wrong, without a newline or a colour.
    pub fn writeMessage(d: Diagnostic, w: *Writer) Writer.Error!void {
        return d.styledMessage(w, .{});
    }

    fn styledMessage(d: Diagnostic, w: *Writer, style: text.Style) Writer.Error!void {
        try text.paint(w, style, .mistake);
        if (d.page) |p| try p.writeName(w, d.name()) else try text.writeEscaped(w, d.name());
        try w.writeAll(":");
        try text.plain(w, style);
        try w.writeByte(' ');
        switch (d.problem) {
            .unknown_option => try quoted(w, "unknown option ", d.argument),
            .unknown_command => try quoted(w, "unknown command ", d.argument),
            .unexpected_argument => try quoted(w, "unexpected argument ", d.argument),
            .missing_value => try w.print("'{s}' needs a value: {s}", .{ d.option, d.expected }),
            .unexpected_value => {
                try w.print("'{s}' takes no value, but was given ", .{d.option});
                try quoted(w, "", d.value);
            },
            .invalid_value => {
                try quoted(w, "invalid value ", d.value);
                if (d.env) |variable| {
                    try w.writeAll(" in ");
                    try text.writeEscaped(w, variable);
                }
                try w.print(" for '{s}': expected {s}", .{ d.option, d.expected });
            },
            .missing_option => {
                try w.print("missing option '{s}'", .{d.option});
                if (d.env) |variable| try w.print(" (or set {s})", .{variable});
            },
            .missing_argument => try w.print("missing argument {s}", .{d.option}),
            .missing_command => try w.print("missing command: expected {s}", .{d.expected}),
            .conflict => try w.print("'{s}' cannot be used with '{s}'", .{ d.option, d.other }),
            .required_by => {
                try w.print("'{s}' needs '{s}'", .{ d.other, d.option });
                if (d.env) |variable| try w.print(" (or set {s})", .{variable});
            },
            .missing_one => try w.print("missing one of {s}", .{d.expected}),
            .too_few, .too_many => {
                try w.print("'{s}' takes {s}, but was given {d}", .{ d.option, d.expected, d.count });
                if (d.env) |variable| {
                    try w.writeAll(" in ");
                    try text.writeEscaped(w, variable);
                }
            },
            .argument_file => {
                try quoted(w, "cannot read arguments from ", d.argument);
                try w.print(": {s}", .{d.expected});
            },
            .refused => try text.writeEscaped(w, d.message),
        }
        if (d.suggestion) |s| try w.print("; did you mean '{s}'?", .{s});
    }

    /// The message, the command's usage and where to find more, each line ended.
    pub fn write(d: Diagnostic, w: *Writer, style: text.Style) Writer.Error!void {
        try d.styledMessage(w, style);
        try w.writeByte('\n');
        const p = d.page orelse return;
        try p.writeUsage(w, d.name(), style);
        if (p.help_flag) |flag| {
            try w.writeAll("Try '");
            try p.writeName(w, d.name());
            try w.print(" --{s}' for more information.\n", .{flag});
        }
    }
};

/// A deprecated option or subcommand that was used, for `Options.warnings`.
/// Every slice is the declaration's, but the program's name.
pub const Warning = struct {
    /// The command that declares it.
    page: *const Page,
    program: []const u8,
    /// `--out`, or a subcommand's name.
    used: []const u8,
    /// The variable that gave it, where the command line did not.
    env: ?[]const u8 = null,
    /// What the declaration says to use in its place.
    instead: []const u8,

    /// One line, without a newline or a colour.
    pub fn writeMessage(warning: Warning, w: *Writer) Writer.Error!void {
        return warning.styled(w, .{});
    }

    /// The line, ended.
    pub fn write(warning: Warning, w: *Writer, style: text.Style) Writer.Error!void {
        try warning.styled(w, style);
        try w.writeByte('\n');
    }

    fn styled(warning: Warning, w: *Writer, style: text.Style) Writer.Error!void {
        try text.paint(w, style, .warning);
        try warning.page.writeName(w, warning.program);
        try w.writeAll(":");
        try text.plain(w, style);
        try w.print(" '{s}'", .{warning.used});
        if (warning.env) |variable| try w.print(", which {s} gives,", .{variable});
        try w.print(" is deprecated: {s}", .{warning.instead});
    }
};

fn quoted(w: *Writer, prefix: []const u8, bytes: []const u8) Writer.Error!void {
    try w.writeAll(prefix);
    try w.writeByte('\'');
    try text.writeEscaped(w, bytes);
    try w.writeByte('\'');
}

test "messages" {
    var buffer: [256]u8 = undefined;
    var w: Writer = .fixed(&buffer);
    const d: Diagnostic = .{ .problem = .invalid_value, .program = "app", .value = "x\xff", .option = "--jobs", .expected = "an integer from 0 to 255", .env = "APP_JOBS" };
    try d.writeMessage(&w);
    try std.testing.expectEqualStrings("app: invalid value 'x\\xff' in APP_JOBS for '--jobs': expected an integer from 0 to 255", w.buffered());
}
