//! A command reference in Markdown, generated from the declaration: the
//! outline help is written from, as CommonMark with nothing beyond it, so
//! that a site, a repository and a wiki read it alike.
const std = @import("std");
const model = @import("model.zig");
const outline = @import("outline.zig");
const text = @import("text.zig");
const Writer = std.Io.Writer;

/// What a reference covers, and where it stands in a larger document.
pub const MarkdownOptions = struct {
    /// The program's name; the declaration's `name` when null, then "program".
    name: ?[]const u8 = null,
    /// The subcommand names from the root down; empty for the root.
    command: []const []const u8 = &.{},
    /// Whether every command below it follows, each under a heading of its own.
    below: bool = true,
    /// The level of the first heading, 1 to 6. Its sections and the commands
    /// below stand one deeper, and theirs one more, 6 at most.
    level: u8 = 1,
};

/// What `writeMarkdown` can fail with.
pub const MarkdownError = Writer.Error || error{
    /// `command` names no command of the declaration.
    UnknownCommand,
};

/// Writes the reference of the command of `T` at `options.command`: its
/// usage, its description, its commands, arguments and options by help's
/// sections, its examples and closing sections, then the same of each command
/// below that help lists. Every text of the declaration reads as it is
/// written there, never as markup. The version is left out: a document kept
/// beside the program would change with each.
pub fn writeMarkdown(comptime T: type, w: *Writer, options: MarkdownOptions) MarkdownError!void {
    @setEvalBranchQuota(text.branch_quota);
    const program = options.name orelse model.declared(T).name orelse "program";
    const level = std.math.clamp(options.level, 1, 6);
    var found = false;
    var hidden = false;
    inline for (comptime outline.commands(T)) |c| {
        if (outline.same(c.names, options.command)) {
            found = true;
            hidden = c.hidden;
            try Page(c).write(w, program, level);
        } else if (found and options.below and c.names.len > options.command.len and
            outline.same(c.names[0..@min(options.command.len, c.names.len)], options.command) and (hidden or !c.hidden))
        {
            try w.writeByte('\n');
            try Page(c).write(w, program, @min(level + 1, 6));
        }
    }
    if (!found) return error.UnknownCommand;
}

fn Page(comptime c: outline.Command) type {
    return struct {
        const info = model.info(c.chain[c.chain.len - 1]);
        const s = info.specOf();

        fn write(w: *Writer, program: []const u8, level: u8) Writer.Error!void {
            @setEvalBranchQuota(text.branch_quota);
            try w.splatByteAll('#', level);
            try w.writeByte(' ');
            try inlineText(w, program, .heading);
            inline for (c.names) |name| {
                try w.writeByte(' ');
                try inlineText(w, name, .heading);
            }
            try w.writeByte('\n');
            if (s.about.len != 0) try paragraphs(w, s.about, "");
            try w.writeAll("\n```text\n");
            inline for (comptime outline.usage(info)) |words| {
                try text.writeEscaped(w, program);
                inline for (c.names) |name| try w.writeAll(" " ++ name);
                inline for (words) |word| try w.writeAll(" " ++ comptime outline.spaced(word));
                try w.writeByte('\n');
            }
            try w.writeAll("```\n");
            if (s.description.len != 0) try paragraphs(w, s.description, "");
            if (s.details.len != 0) try paragraphs(w, s.details, "");
            const deeper = @min(level + 1, 6);
            for (comptime outline.sections(c.chain)) |section| {
                try writeHeading(w, deeper, section.heading);
                if (section.help.len != 0) try paragraphs(w, section.help, "");
                for (section.rows) |row| try writeRow(w, row);
            }
            if (s.examples.len != 0) {
                try writeHeading(w, deeper, "Examples");
                for (s.examples) |example| {
                    if (example.help.len != 0) try paragraphs(w, example.help, "");
                    try fenced(w, example.command);
                }
            }
            for (s.sections) |section| {
                try writeHeading(w, deeper, section.heading);
                try paragraphs(w, section.body, "");
            }
        }
    };
}

fn writeHeading(w: *Writer, level: u8, heading: []const u8) Writer.Error!void {
    try w.writeByte('\n');
    try w.splatByteAll('#', level);
    try w.writeByte(' ');
    try inlineText(w, heading, .heading);
    try w.writeByte('\n');
}

/// A list item: the term as code, and what it does as paragraphs of the item.
fn writeRow(w: *Writer, row: outline.Row) Writer.Error!void {
    try w.writeAll("\n- ");
    // A term holds names the model checked and a value's name, which may be anything.
    var run: usize = 0;
    for (row.term) |span| run = @max(run, backticks(span.bytes));
    const edge = run != 0;
    try w.splatByteAll('`', run + 1);
    if (edge) try w.writeByte(' ');
    for (row.term) |span| for (span.bytes) |b| try w.writeByte(if (b == text.glue[0] or b == '\n' or b == '\r') ' ' else b);
    if (edge) try w.writeByte(' ');
    try w.splatByteAll('`', run + 1);
    try w.writeByte('\n');
    if (row.description.len != 0) try paragraphs(w, row.description, "  ");
    if (row.details.len != 0) try paragraphs(w, row.details, "  ");
}

/// The longest run of backticks in `bytes`.
fn backticks(bytes: []const u8) usize {
    var longest: usize = 0;
    var run: usize = 0;
    for (bytes) |b| {
        run = if (b == '`') run + 1 else 0;
        longest = @max(longest, run);
    }
    return longest;
}

/// A block of code, in a fence longer than any run of backticks it holds.
fn fenced(w: *Writer, code: []const u8) Writer.Error!void {
    const fence = @max(3, backticks(code) + 1);
    try w.writeByte('\n');
    try w.splatByteAll('`', fence);
    try w.writeAll("text\n");
    try w.writeAll(code);
    try w.writeByte('\n');
    try w.splatByteAll('`', fence);
    try w.writeByte('\n');
}

/// Text as paragraphs, each after an empty line and indented by `indent`: an
/// empty line ends one, and a line break within one stays a break.
fn paragraphs(w: *Writer, bytes: []const u8, indent: []const u8) Writer.Error!void {
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    var within = false;
    while (lines.next()) |raw| {
        // Markdown reads leading spaces as code and trailing ones as a break.
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0) {
            if (within) try w.writeByte('\n');
            within = false;
            continue;
        }
        try w.writeAll(if (within) "\\\n" else "\n");
        within = true;
        try w.writeAll(indent);
        try inlineText(w, line, .line);
    }
    if (within) try w.writeByte('\n');
}

/// Where a text stands, which says what its first characters would mean.
const Place = enum { line, heading };

/// Writes text so that Markdown reads each byte as itself. A backslash
/// before any ASCII punctuation is that punctuation (CommonMark 2.4).
fn inlineText(w: *Writer, bytes: []const u8, place: Place) Writer.Error!void {
    var k: usize = 0;
    if (place == .line and bytes.len != 0) {
        // `1.` or `1)` begins a numbered list; `#`, `-`, `+` and `=` begin headings, lists and rules.
        while (k < bytes.len and std.ascii.isDigit(bytes[k])) k += 1;
        try w.writeAll(bytes[0..k]);
        const marks: []const u8 = if (k == 0) "#-+=" else ".)";
        if (k < bytes.len and std.mem.findScalar(u8, marks, bytes[k]) != null) {
            try w.writeByte('\\');
            try w.writeByte(bytes[k]);
            k += 1;
        }
    }
    while (k < bytes.len) : (k += 1) switch (bytes[k]) {
        '\\', '`', '*', '[', ']', '<', '>', '&', '~' => |c| {
            try w.writeByte('\\');
            try w.writeByte(c);
        },
        // Between letters and digits it is no emphasis.
        '_' => try w.writeAll(if (k != 0 and k + 1 < bytes.len and std.ascii.isAlphanumeric(bytes[k - 1]) and std.ascii.isAlphanumeric(bytes[k + 1])) "_" else "\\_"),
        // At a heading's end it closes the heading.
        '#' => try w.writeAll(if (place == .heading) "\\#" else "#"),
        '\n', '\r', '\t', text.glue[0] => try w.writeByte(' '),
        else => |c| try w.writeByte(c),
    };
}

test "text reads as itself" {
    const cases = [_][2][]const u8{
        .{ "* b _c_ snake_case `x` [y](z) <b> &amp; ~~s~~", "\\* b \\_c\\_ snake_case \\`x\\` \\[y\\](z) \\<b\\> \\&amp; \\~\\~s\\~\\~" },
        .{ "# no heading", "\\# no heading" },
        .{ "- no item", "\\- no item" },
        .{ "12. no item", "12\\. no item" },
        .{ "3) no item", "3\\) no item" },
        .{ "===", "\\===" },
        .{ "back\\slash", "back\\\\slash" },
        .{ "10 of them - all", "10 of them - all" },
    };
    for (cases) |case| {
        var buffer: [128]u8 = undefined;
        var w: Writer = .fixed(&buffer);
        try inlineText(&w, case[0], .line);
        try std.testing.expectEqualStrings(case[1], w.buffered());
    }
}

test "paragraphs keep their breaks, and lose the spaces Markdown would read" {
    var buffer: [128]u8 = undefined;
    var w: Writer = .fixed(&buffer);
    try paragraphs(&w, "one\n    two  \n\n\nthree", "  ");
    try std.testing.expectEqualStrings("\n  one\\\n  two\n\n  three\n", w.buffered());
}

test "a fence is longer than what it holds" {
    var buffer: [128]u8 = undefined;
    var w: Writer = .fixed(&buffer);
    try fenced(&w, "echo ```` x");
    try std.testing.expectEqualStrings("\n`````text\necho ```` x\n`````\n", w.buffered());
}
