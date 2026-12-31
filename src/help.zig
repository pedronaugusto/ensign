//! Usage lines and help pages: a command's outline, wrapped to a width.
const std = @import("std");
const model = @import("model.zig");
const outline = @import("outline.zig");
const text = @import("text.zig");
const Page = @import("diagnostic.zig").Page;
const Writer = std.Io.Writer;

/// Whose help `write` writes, and how.
pub const HelpOptions = struct {
    /// The program's name; the declaration's `name` when null, then "program".
    name: ?[]const u8 = null,
    /// The subcommand names from the root down; empty for the root's help.
    command: []const []const u8 = &.{},
    style: text.Style = .{},
    /// Leaves out the declaration's `details`, as `-h` does.
    brief: bool = false,
};

/// What `write` can fail with.
pub const HelpError = Writer.Error || error{
    /// `command` names no command of the declaration.
    UnknownCommand,
};

/// Writes the help of the command of `T` at `options.command`, as its
/// `--help` prints it.
pub fn write(comptime T: type, w: *Writer, options: HelpOptions) HelpError!void {
    @setEvalBranchQuota(text.branch_quota);
    const program = options.name orelse model.declared(T).name orelse "program";
    inline for (comptime outline.commands(T)) |c| {
        if (outline.same(c.names, options.command)) {
            const page = &Pages(c.chain, c.names).page;
            return (if (options.brief) page.writeBrief else page.writeHelp)(w, program, options.style);
        }
    }
    return error.UnknownCommand;
}

/// The narrowest width help is wrapped to.
pub const min_width = 40;

/// The page of the command reached by `chain`, a list of command types from
/// the root down, whose subcommand names below the root are `names`.
pub fn Pages(comptime chain: []const type, comptime names: []const []const u8) type {
    return struct {
        const info = model.info(chain[chain.len - 1]);
        const s = info.specOf();

        pub const page: Page = .{
            .path = join(names),
            .help_flag = if (s.help) |f| f.long else null,
            .writeUsage = writeUsage,
            .writeHelp = writeHelp,
            .writeBrief = if (detailed) writeBrief else writeHelp,
        };

        /// Whether the page has details, which the brief help leaves out.
        const detailed = blk: {
            @setEvalBranchQuota(text.branch_quota);
            if (s.details.len != 0) break :blk true;
            for (outline.sections(chain)) |section| for (section.rows) |row| {
                if (row.details.len != 0) break :blk true;
            };
            break :blk false;
        };

        fn writeUsage(w: *Writer, program: []const u8, style: text.Style) Writer.Error!void {
            @setEvalBranchQuota(text.branch_quota);
            try text.paint(w, style, .heading);
            try w.writeAll("Usage:");
            try text.plain(w, style);
            inline for (comptime outline.usage(info), 0..) |words, n| {
                try w.splatByteAll(' ', if (n == 0) 1 else 7);
                try page.writeName(w, program);
                var col = 7 + text.width(program) + (if (page.path.len == 0) 0 else 1 + page.path.len);
                const indent = @min(col + 1, 24);
                inline for (words) |word| {
                    col = try text.wrap(w, word, indent, col, @max(style.width, min_width));
                }
                try w.writeByte('\n');
            }
        }

        fn writeHelp(w: *Writer, program: []const u8, style: text.Style) Writer.Error!void {
            return writeAll(w, program, style, false);
        }

        fn writeBrief(w: *Writer, program: []const u8, style: text.Style) Writer.Error!void {
            try writeAll(w, program, style, true);
            if (s.help) |f| {
                try w.writeAll("\n'");
                try page.writeName(w, program);
                try w.print(" --{s}' says more.\n", .{f.long});
            }
        }

        fn writeAll(w: *Writer, program: []const u8, style: text.Style, brief: bool) Writer.Error!void {
            @setEvalBranchQuota(text.branch_quota);
            const width = @max(style.width, min_width);
            if (s.about.len != 0) {
                _ = try text.wrap(w, s.about, 0, 0, width);
                try w.writeAll("\n\n");
            }
            try writeUsage(w, program, style);
            for ([_][]const u8{ s.description, if (brief) "" else s.details }) |words| if (words.len != 0) {
                try w.writeByte('\n');
                _ = try text.wrap(w, words, 0, 0, width);
                try w.writeByte('\n');
            };
            const sections = comptime outline.sections(chain);
            const column = comptime descriptionColumn(sections);
            // Each section's rows, laid out against the widest left column of the page.
            inline for (sections) |section| {
                try writeHeading(w, style, section.heading);
                if (section.help.len != 0) {
                    _ = try text.wrap(w, section.help, 2, 0, width);
                    try w.writeByte('\n');
                }
                inline for (section.rows) |row| try writeRow(w, row, comptime leftWidth(row), column, width, style, brief);
            }
            if (s.examples.len != 0) {
                try writeHeading(w, style, "Examples");
                for (s.examples) |example| {
                    _ = try text.wrap(w, example.command, 2, 0, width);
                    try w.writeByte('\n');
                    if (example.help.len != 0) {
                        _ = try text.wrap(w, example.help, 6, 0, width);
                        try w.writeByte('\n');
                    }
                }
            }
            for (s.sections) |section| {
                try writeHeading(w, style, section.heading);
                _ = try text.wrap(w, section.body, 2, 0, width);
                try w.writeByte('\n');
            }
        }
    };
}

fn writeHeading(w: *Writer, style: text.Style, heading: []const u8) Writer.Error!void {
    try w.writeByte('\n');
    try text.paint(w, style, .heading);
    try w.print("{s}:", .{heading});
    try text.plain(w, style);
    try w.writeByte('\n');
}

/// The spaces before a row's term: a long name without a short one stands
/// under those that have one.
fn margin(row: outline.Row) usize {
    return switch (row.kind) {
        .command, .argument => 2,
        .option, .global => if (row.short) 2 else 6,
    };
}

/// The columns a row's names take, the indentation among them.
fn leftWidth(row: outline.Row) usize {
    var wide = margin(row);
    for (row.term) |span| wide += text.width(span.bytes);
    return wide;
}

fn writeRow(w: *Writer, row: outline.Row, left: usize, column_cap: usize, width: usize, style: text.Style, brief: bool) Writer.Error!void {
    // Narrow terminals take a narrower left column.
    const column = @min(column_cap, width / 2);
    try w.splatByteAll(' ', margin(row));
    for (row.term) |span| {
        if (span.mark == .name) try text.paint(w, style, .name);
        try w.writeAll(span.bytes);
        if (span.mark == .name) try text.plain(w, style);
    }
    var col: usize = left;
    for ([_][]const u8{ row.description, if (brief) "" else row.details }) |words| if (words.len != 0) {
        // Beside the term where that leaves room, else below it.
        if (col != 0 and left + 2 > column) {
            try w.writeByte('\n');
            col = 0;
        }
        _ = try text.wrap(w, words, column, col, width);
        try w.writeByte('\n');
        col = 0;
    };
    if (col != 0) try w.writeByte('\n');
}

/// The column descriptions start at: past the widest left column, but
/// never past 32 + 2.
fn descriptionColumn(comptime sections: []const outline.Section) usize {
    @setEvalBranchQuota(text.branch_quota);
    var widest: usize = 0;
    for (sections) |section| for (section.rows) |row| {
        const wide = leftWidth(row);
        if (wide <= 32) widest = @max(widest, wide);
    };
    return widest + 2;
}

fn join(comptime names: []const []const u8) []const u8 {
    var out: []const u8 = "";
    for (names, 0..) |name, n| out = out ++ (if (n == 0) "" else " ") ++ name;
    return out;
}
