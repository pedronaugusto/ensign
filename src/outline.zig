//! What a person reads about a command: its sections in order, each with its
//! rows, and each row with its term, its help and what else there is to know.
//! Help, the manual page and the Markdown reference all write this outline,
//! each in its own marks, so they say the same.
const std = @import("std");
const model = @import("model.zig");
const spec = @import("spec.zig");
const text = @import("text.zig");
const kinds = @import("kinds.zig");
const value = @import("value.zig");

/// What a piece of a row's term is.
pub const Mark = enum {
    /// Typed as it stands: `--jobs`, `build`.
    name,
    /// What the reader fills in: `<JOBS>`.
    value,
    /// What joins them: `, `, `...`.
    plain,
};

pub const Span = struct { mark: Mark, bytes: []const u8 };

/// Where a row belongs: sections of commands come first, then arguments and
/// options, then the options of the commands above.
pub const Kind = enum { command, argument, option, global };

/// A command, an argument or an option, as a reader finds it.
pub const Row = struct {
    kind: Kind,
    heading: []const u8,
    /// The term begins with a short option.
    short: bool = false,
    term: []const Span,
    /// The help and the notes after it. A newline in it breaks the line, and
    /// `text.glue` stands for a space no line breaks at.
    description: []const u8,
    /// What only the long help and the manual say.
    details: []const u8 = "",
};

pub const Section = struct {
    heading: []const u8,
    /// What its group says of it.
    help: []const u8 = "",
    rows: []const Row,
};

/// A command of a declaration: its types from the root down, and the
/// subcommand names below the root.
pub const Command = struct {
    chain: []const type,
    names: []const []const u8,
    /// It takes no arguments of its own: its page is only its help line.
    bare: bool = false,
    /// It, or a command above it, is absent from help.
    hidden: bool = false,
};

/// Every command of `T` but the external ones, the root first and each before
/// those below it.
pub fn commands(comptime T: type) []const Command {
    @setEvalBranchQuota(text.branch_quota);
    return below(.{ .chain = &.{T}, .names = &.{} });
}

fn below(comptime command: Command) []const Command {
    var out: []const Command = &.{command};
    if (command.bare) return out;
    const c = model.info(command.chain[command.chain.len - 1]).commands orelse return out;
    for (c.list) |sub| {
        if (sub.external) continue;
        out = out ++ below(.{
            .chain = command.chain ++ .{sub.Arguments()},
            .names = command.names ++ .{sub.name},
            .bare = sub.Payload == void,
            .hidden = command.hidden or sub.meta.hidden,
        });
    }
    return out;
}

/// Whether two paths of subcommand names are one.
pub fn same(a: []const []const u8, b: []const []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (!std.mem.eql(u8, x, y)) return false;
    return true;
}

/// The sections of the command `chain` ends at, a list of command types from
/// the root down.
pub fn sections(comptime chain: []const type) []const Section {
    @setEvalBranchQuota(text.branch_quota);
    const all = rows(chain);
    var out: []const Section = &.{};
    const groups = model.info(chain[chain.len - 1]).specOf().groups;
    for (headings(all, groups)) |heading| {
        var held: []const Row = &.{};
        for (all) |row| {
            if (std.mem.eql(u8, row.heading, heading)) held = held ++ .{row};
        }
        const help = for (groups) |group| {
            if (std.mem.eql(u8, group.heading, heading)) break group.help;
        } else "";
        out = out ++ .{Section{ .heading = heading, .help = help, .rows = held }};
    }
    return out;
}

/// The headings of `all`: of commands, then of arguments and options, then
/// of the options above. Within each, those no group declares come in the
/// order they first appear, and then the groups in theirs.
fn headings(comptime all: []const Row, comptime groups: []const spec.Group) []const []const u8 {
    var declared: []const []const u8 = &.{};
    for (groups) |group| declared = declared ++ .{group.heading};
    var out: []const []const u8 = &.{};
    for (0..3) |place| {
        var here: []const []const u8 = &.{};
        for (all) |row| if (placeOf(row.kind) == place and !holds(here, row.heading)) {
            here = here ++ .{row.heading};
        };
        for (here) |heading| if (!holds(declared, heading) and !holds(out, heading)) {
            out = out ++ .{heading};
        };
        for (declared) |heading| if (holds(here, heading) and !holds(out, heading)) {
            out = out ++ .{heading};
        };
    }
    return out;
}

fn placeOf(kind: Kind) usize {
    return switch (kind) {
        .command => 0,
        .argument, .option => 1,
        .global => 2,
    };
}

fn holds(comptime list: []const []const u8, comptime name: []const u8) bool {
    for (list) |item| if (std.mem.eql(u8, item, name)) return true;
    return false;
}

/// Every row of a command, in order: commands, arguments, options with the
/// built-in flags last, then the global options of the commands above.
fn rows(comptime chain: []const type) []const Row {
    const info = model.info(chain[chain.len - 1]);
    var out: []const Row = &.{};
    if (info.commands) |c| for (c.list) |sub| {
        if (sub.meta.hidden) continue;
        out = out ++ .{Row{ .kind = .command, .heading = sub.meta.section orelse "Commands", .term = names(.{sub.name} ++ sub.meta.aliases), .description = commandLine(sub) }};
    };
    if (info.helpCommand()) |h| if (!h.meta.hidden) {
        out = out ++ .{Row{ .kind = .command, .heading = h.meta.section orelse "Commands", .term = names(.{h.name} ++ h.meta.aliases), .description = h.help }};
    };
    for (info.positionals) |p| {
        if (p.meta.hidden) continue;
        out = out ++ .{Row{ .kind = .argument, .heading = p.meta.section orelse "Arguments", .term = &.{.{ .mark = .value, .bytes = positional(p) }}, .description = describe(info, p), .details = p.meta.details }};
    }
    for (info.options) |o| {
        if (o.meta.hidden) continue;
        out = out ++ .{optionRow(info, o, .option, o.meta.section orelse "Options")};
    }
    const s = info.specOf();
    if (s.help) |f| out = out ++ .{flagRow(f, "Print help")};
    if (info.version()) |f| out = out ++ .{flagRow(f, "Print the version")};
    if (model.declared(chain[0]).argument_files != null) {
        const at_root = chain.len == 1;
        out = out ++ .{Row{
            .kind = if (at_root) .option else .global,
            .heading = if (at_root) "Options" else "Global options",
            .term = &.{ .{ .mark = .name, .bytes = "@" }, .{ .mark = .value, .bytes = "<FILE>" } },
            .description = "Read arguments from a file, one a line",
        }};
    }
    for (chain[0 .. chain.len - 1]) |Above| {
        const above = model.info(Above);
        for (above.globals()) |g| {
            if (g.meta.hidden) continue;
            out = out ++ .{optionRow(above, g, .global, "Global options")};
        }
    }
    return out;
}

/// `a, b, c`, each a name.
fn names(comptime list: []const []const u8) []const Span {
    var out: []const Span = &.{};
    for (list, 0..) |name, n| {
        if (n != 0) out = out ++ .{Span{ .mark = .plain, .bytes = ", " }};
        out = out ++ .{Span{ .mark = .name, .bytes = name }};
    }
    return out;
}

fn optionRow(comptime i: model.Info, comptime o: model.Opt, comptime kind: Kind, comptime heading: []const u8) Row {
    var spelled: []const []const u8 = if (o.short) |c| &.{"-" ++ .{c}} else &.{};
    spelled = spelled ++ .{(if (o.shows_negation) "--[no-]" else "--") ++ o.long};
    for (o.meta.aliases) |alias| spelled = spelled ++ .{"--" ++ alias};
    return .{ .kind = kind, .heading = heading, .short = o.short != null, .term = names(spelled) ++ valueSpans(o), .description = describe(i, o), .details = o.meta.details };
}

fn flagRow(comptime f: spec.Flag, comptime help: []const u8) Row {
    const spelled: []const []const u8 = if (f.short) |c| &.{ "-" ++ .{c}, "--" ++ f.long } else &.{"--" ++ f.long};
    return .{ .kind = .option, .heading = "Options", .short = f.short != null, .term = names(spelled), .description = help };
}

/// What follows an option's names in its row.
fn valueSpans(comptime o: model.Opt) []const Span {
    const named: Span = .{ .mark = .value, .bytes = valueNames(o, " ") };
    if (o.bare) return &.{ .{ .mark = .plain, .bytes = "[=" }, named, .{ .mark = .plain, .bytes = "]" } };
    const single: []const Span = &.{ .{ .mark = .plain, .bytes = " " }, named };
    return switch (o.kind) {
        .flag => &.{},
        .count => &.{.{ .mark = .plain, .bytes = "..." }},
        .single, .several => single,
        .list => single ++ .{Span{ .mark = .plain, .bytes = "..." }},
    };
}

/// `--name <VALUE>`, or `--name` for a flag or count: an option in a message.
pub fn spelledWithValue(comptime o: model.Opt) []const u8 {
    return "--" ++ o.long ++ valueText(o, " ");
}

/// What an option takes, after its name and `space`: `<VALUE>`, or `[=<VALUE>]`
/// with no space where it may be left out.
fn valueText(comptime o: model.Opt, comptime space: []const u8) []const u8 {
    if (!o.takesValue()) return "";
    const named = valueNames(o, space);
    return if (o.bare) "[=" ++ named ++ "]" else space ++ named;
}

/// `<VALUE>`, or one for each of several values, with `space` or their
/// delimiter between.
fn valueNames(comptime o: model.Opt, comptime space: []const u8) []const u8 {
    if (o.count == 1) return "<" ++ o.value_name ++ ">";
    const between: []const u8 = if (o.meta.delimiter) |d| &.{d} else space;
    const one_name = std.mem.findScalar(u8, o.value_name, ' ') == null;
    var given = std.mem.splitScalar(u8, o.value_name, ' ');
    var out: []const u8 = "";
    for (0..o.count) |n| {
        const name = if (one_name) o.value_name else given.next().?;
        out = out ++ (if (n == 0) "" else between) ++ "<" ++ name ++ ">";
    }
    return out;
}

/// A subcommand's line in its parent's list.
pub fn commandLine(comptime sub: model.Sub) []const u8 {
    if (sub.meta.help.len != 0) return sub.meta.help;
    if (sub.Payload == void or sub.external) return "";
    const about = model.info(sub.Payload).specOf().about;
    return about[0 .. std.mem.findScalar(u8, about, '\n') orelse about.len];
}

/// `<NAME>`, `[NAME]`, `<NAME>...` or `[NAME]...`.
pub fn positional(comptime p: model.Opt) []const u8 {
    const name = if (p.required) "<" ++ p.value_name ++ ">" else "[" ++ p.value_name ++ "]";
    return if (p.kind == .list) name ++ "..." else name;
}

/// How many values a list takes: `2 to 4 values`, `at least 1 value`.
pub fn bounds(comptime o: model.Opt) []const u8 {
    const least = o.meta.least;
    const most = o.meta.most orelse return "at least " ++ counted(least);
    if (least == 0) return "at most " ++ counted(most);
    return if (least == most) counted(most) else std.fmt.comptimePrint("{d} to {d} values", .{ least, most });
}

fn counted(comptime n: usize) []const u8 {
    return std.fmt.comptimePrint("{d} value{s}", .{ n, if (n == 1) "" else "s" });
}

/// An option's help with what else a reader needs: its default, how many
/// values it takes, the value it takes without one, its variable, its possible
/// values, and the options it requires and implies.
fn describe(comptime i: model.Info, comptime o: model.Opt) []const u8 {
    var out: []const u8 = o.meta.help;
    if (!o.meta.hide_default) if (defaultText(o)) |d| {
        out = noted(out, "default:", d);
    };
    if (o.meta.least != 0 or o.meta.most != null) out = noted(out, "takes:", bounds(o));
    if (o.bare) {
        const v = i.bareValue(o);
        out = noted(out, "without" ++ text.glue ++ "a" ++ text.glue ++ "value:", one(o.Value, if (o.optional) v.? else v));
    }
    if (o.shownEnv()) |name| out = noted(out, "env:", name);
    const choices = o.choices();
    if (choices.len != 0 and o.meta.values.len == 0) {
        var values: []const u8 = "";
        for (choices, 0..) |v, n| values = values ++ (if (n == 0) "" else ", ") ++ v.name;
        out = noted(out, "possible" ++ text.glue ++ "values:", values);
    }
    for (i.parts) |part| for (part.specOf().requires) |r| {
        if (i.option(part, @tagName(r.option)).index != o.index) continue;
        var needs: []const u8 = "";
        for (r.needs) |f| needs = listed(needs, "--" ++ i.option(part, @tagName(f)).long);
        const when = condition(i, part, r);
        if (!std.mem.eql(u8, when, "--" ++ o.long)) needs = needs ++ text.glue ++ "when" ++ text.glue ++ when;
        out = noted(out, "requires:", needs);
    };
    if (o.meta.alone) out = noted(out, "given", "alone");
    const others = rivals(i, o);
    if (others.len != 0) out = noted(out, "conflicts:", others);
    for (i.parts) |part| for (part.specOf().implies) |rule| {
        if (i.option(part, @tagName(rule.option)).index != o.index) continue;
        var sets: []const u8 = "";
        for (@typeInfo(@TypeOf(rule.sets)).@"struct".field_names) |name| {
            const v = @field(rule.sets, name) orelse continue;
            sets = listed(sets, assigned(i.option(part, name), v));
        }
        out = noted(out, "implies:", sets);
    };
    // Values with help of their own, a line each.
    if (o.meta.values.len != 0) for (choices) |v| {
        out = out ++ (if (out.len == 0) "" else "\n") ++ v.name;
        for (v.aliases) |alias| out = out ++ ", " ++ alias;
        out = out ++ (if (v.help.len == 0) "" else ": " ++ v.help);
    };
    return out;
}

/// What makes `rule` ask for its needs, as the command line spells it: its
/// option, at the value `when` names for it, then the others `when` names.
pub fn condition(comptime i: model.Info, comptime part: model.Part, comptime rule: spec.Requires(part.T)) []const u8 {
    @setEvalBranchQuota(text.branch_quota);
    const subject = i.option(part, @tagName(rule.option));
    var out: []const u8 = "--" ++ subject.long;
    var others: []const u8 = "";
    for (@typeInfo(@TypeOf(rule.when)).@"struct".field_names) |name| {
        const v = @field(rule.when, name) orelse continue;
        const o = i.option(part, name);
        if (o.index == subject.index) out = assigned(o, v) else others = others ++ text.glue ++ assigned(o, v);
    }
    return out ++ others;
}

/// `words` for a line that is not wrapped: a space for each glue.
pub fn spaced(comptime words: []const u8) []const u8 {
    var out: [words.len]u8 = words[0..words.len].*;
    for (&out) |*c| {
        if (c.* == text.glue[0]) c.* = ' ';
    }
    const final = out;
    return &final;
}

/// The options shown in help that `o` conflicts with, each once.
fn rivals(comptime i: model.Info, comptime o: model.Opt) []const u8 {
    var seen: []const []const u8 = &.{};
    for (i.parts) |part| for (part.specOf().conflicts) |group| {
        const member = for (group) |f| {
            if (i.option(part, @tagName(f)).index == o.index) break true;
        } else false;
        if (member) for (group) |f| {
            const other = i.option(part, @tagName(f));
            if (other.index == o.index or other.meta.hidden or holds(seen, other.long)) continue;
            seen = seen ++ .{other.long};
        };
    };
    var out: []const u8 = "";
    for (seen) |long| out = listed(out, "--" ++ long);
    return out;
}

/// `help [label words]`.
fn noted(comptime help: []const u8, comptime label: []const u8, comptime words: []const u8) []const u8 {
    return help ++ (if (help.len == 0) "" else " ") ++ "[" ++ label ++ text.glue ++ words ++ "]";
}

/// `list, item`, never broken between them.
fn listed(comptime list: []const u8, comptime item: []const u8) []const u8 {
    return list ++ (if (list.len == 0) "" else "," ++ text.glue) ++ item;
}

/// An option at a value, as the command line spells it: `--name`,
/// `--no-name`, `--name=value`.
fn assigned(comptime o: model.Opt, comptime v: o.Field) []const u8 {
    return switch (o.kind) {
        .flag => blk: {
            const set: bool = if (o.optional) v.? else v;
            break :blk if (set) "--" ++ o.long else if (o.meta.negatable) "--no-" ++ o.long else "--" ++ o.long ++ "=false";
        },
        .count => std.fmt.comptimePrint("--{s}={d}", .{ o.long, v }),
        .single => "--" ++ o.long ++ "=" ++ one(o.Value, if (o.optional) v.? else v),
        .several => blk: {
            const all: [o.count]o.Value = if (o.optional) v.? else v;
            break :blk "--" ++ o.long ++ (if (o.meta.delimiter == null) text.glue else "=") ++ each(o, all);
        },
        .list => unreachable, // unreachable: model.validate refuses an implied list
    };
}

/// A default worth showing: not false, zero, null or empty.
fn defaultText(comptime o: model.Opt) ?[]const u8 {
    if (o.required) return null;
    const d = o.default() orelse return null;
    return switch (o.kind) {
        .flag, .count => null,
        .single => blk: {
            const v = (if (o.optional) d else @as(?o.Value, d)) orelse break :blk null;
            const shown = one(o.Value, v);
            break :blk if (shown.len == 0) null else shown;
        },
        .several => each(o, (if (o.optional) d else @as(?[o.count]o.Value, d)) orelse return null),
        .list => blk: {
            if (d.len == 0) break :blk null;
            var out: []const u8 = "";
            for (d, 0..) |v, n| out = out ++ (if (n == 0) "" else ", ") ++ one(o.Value, v);
            break :blk out;
        },
    };
}

/// The values of an array option as the command line spells them.
fn each(comptime o: model.Opt, comptime all: [o.count]o.Value) []const u8 {
    const between: []const u8 = if (o.meta.delimiter) |d| &.{d} else text.glue;
    var out: []const u8 = "";
    for (all, 0..) |v, n| out = out ++ (if (n == 0) "" else between) ++ one(o.Value, v);
    return out;
}

fn one(comptime V: type, comptime v: V) []const u8 {
    return switch (kinds.of(V)) {
        .integer, .float => std.fmt.comptimePrint("{d}", .{v}),
        .enumeration => value.names(V)[value.enumIndex(V, v)],
        .text => v,
        .checked => std.fmt.comptimePrint("{d}", .{v.raw()}),
        .duration, .size, .custom => std.fmt.comptimePrint("{f}", .{v}),
        .boolean, .none => @compileError("ensign: no default text for " ++ @typeName(V)),
    };
}

/// The words after the command's name on each of its usage lines: the
/// declaration's own, or the one it generates.
pub fn usage(comptime i: model.Info) []const []const []const u8 {
    @setEvalBranchQuota(text.branch_quota);
    const own = i.specOf().usage;
    if (own.len == 0) return &.{usageWords(i)};
    var out: []const []const []const u8 = &.{};
    for (own) |line| {
        var words: []const []const u8 = &.{};
        var rest = std.mem.tokenizeAny(u8, line, " \n");
        while (rest.next()) |word| words = words ++ .{word};
        out = out ++ .{words};
    }
    return out;
}

fn usageWords(comptime i: model.Info) []const []const u8 {
    @setEvalBranchQuota(text.branch_quota);
    var words: []const []const u8 = &.{};
    var optional = model.builtins(i).len != 0 or i.specOf().argument_files != null;
    for (i.options) |o| {
        if (o.meta.hidden) continue;
        if (o.required) {
            words = words ++ .{"--" ++ o.long ++ valueText(o, text.glue) ++ (if (o.kind == .list) "..." else "")};
        } else optional = true;
    }
    if (optional) words = .{"[options]"} ++ words;
    for (i.parts) |part| for (part.specOf().required_groups) |group| {
        var word: []const u8 = "<";
        for (group, 0..) |f, n| word = word ++ (if (n == 0) "" else "|") ++ "--" ++ i.option(part, @tagName(f)).long;
        words = words ++ .{word ++ ">"};
    };
    if (i.commands) |c| words = words ++ .{if (c.optional) "[command]" else "<command>"};
    for (i.positionals) |p| words = words ++ .{positional(p)};
    return words;
}

test "a command's sections, each row with its term and notes" {
    const T = struct {
        jobs: u16 = 4,
        color: bool = true,
        files: []const []const u8 = &.{},
        pub const spec: @import("spec.zig").Spec(@This()) = .{ .options = .{
            .jobs = .{ .short = 'j', .help = "How many", .env = "JOBS" },
            .color = .{ .section = "Output", .aliases = &.{"colour"}, .hidden_aliases = &.{"tint"} },
            .files = .{ .positional = true },
        } };
    };
    const all = comptime sections(&.{T});
    try std.testing.expectEqual(3, all.len);
    try std.testing.expectEqualStrings("Arguments", all[0].heading);
    try std.testing.expectEqualStrings("[FILES]...", all[0].rows[0].term[0].bytes);
    try std.testing.expectEqualStrings("Options", all[1].heading);
    const jobs = all[1].rows[0];
    try std.testing.expect(jobs.short);
    try std.testing.expectEqual(5, jobs.term.len);
    try std.testing.expectEqualStrings("--jobs", jobs.term[2].bytes);
    try std.testing.expectEqualStrings("<JOBS>", jobs.term[4].bytes);
    try std.testing.expectEqualStrings("How many [default:" ++ text.glue ++ "4] [env:" ++ text.glue ++ "JOBS]", jobs.description);
    try std.testing.expectEqualStrings("Output", all[2].heading);
    const color = all[2].rows[0];
    try std.testing.expectEqual(3, color.term.len);
    try std.testing.expectEqualStrings("--[no-]color", color.term[0].bytes);
    try std.testing.expectEqualStrings("--colour", color.term[2].bytes);
}
