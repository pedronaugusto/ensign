//! The command tree as the completion scripts see it: for each command, every
//! spelling the line may hold there and what follows it.
const std = @import("std");
const model = @import("../model.zig");
const spec = @import("../spec.zig");
const text = @import("../text.zig");
/// What a value is: only an enum offers values to complete.
const kinds = @import("../kinds.zig");
const completer = @import("../completer.zig");

/// What a spelling or a positional takes.
pub const Kind = enum {
    /// Nothing: a flag or a count.
    flag,
    /// Free text: nothing to offer.
    text,
    /// One of `values`.
    values,
    file,
    directory,
    command,
    /// The program answers: the script asks it.
    program,
};

/// One option at one command, under every spelling.
pub const Entry = struct {
    /// Every spelling the parser accepts there: `--long`, aliases, `-s`.
    spellings: []const []const u8,
    /// The spellings offered when completing an option: `--long`, its
    /// negation when help shows it, and `-s`.
    offered: []const []const u8,
    kind: Kind,
    values: []const spec.Value = &.{},
    help: []const u8,
    hidden: bool,
    /// It takes its value only attached, `--name=value`: the next word is not
    /// its value. The scripts name such a spelling's kind `attached`, and the
    /// value's as that of `path:spelling=`.
    attached: bool = false,
    /// The arguments its values take. The scripts look up more than one as
    /// `path:spelling#`, the number.
    words: usize = 1,
    /// What answers when `kind` is `program`.
    completer: ?completer.Completer = null,
};

pub const Sub = struct {
    name: []const u8,
    aliases: []const []const u8,
    help: []const u8,
    hidden: bool,
    /// The path of the command it selects.
    path: []const u8,
};

pub const Positional = struct {
    kind: Kind,
    values: []const spec.Value = &.{},
    /// It takes every argument from its position on.
    list: bool,
    /// What answers when `kind` is `program`.
    completer: ?completer.Completer = null,
};

pub const Node = struct {
    /// The subcommand names below the program, space-separated; empty at the root.
    path: []const u8,
    entries: []const Entry,
    subs: []const Sub,
    positionals: []const Positional,
    /// An argument such as `-5` or `-.5` is a positional there, as the parser
    /// takes it. The scripts look it up as `path:-#`, which no option spells.
    numbers: bool,
    /// The index of the positional that takes every argument as given, from
    /// the first the command does not read as its option. The scripts look it
    /// up as `path:raw`.
    raw: ?usize = null,
    /// A name no subcommand has is a command found at run time, and what
    /// follows it is as given. The scripts look it up as `path:external`.
    external: bool = false,
    /// `@path` there stands for the arguments of a file. The scripts look it
    /// up as `path:@`, a file.
    files: bool = false,
};

/// Every command of `T`'s tree, the root first.
pub fn nodes(comptime T: type) []const Node {
    @setEvalBranchQuota(text.branch_quota);
    return walk(T, "", &.{}, model.declared(T).argument_files != null);
}

fn walk(comptime T: type, comptime path: []const u8, comptime inherited: []const Entry, comptime files: bool) []const Node {
    const i = model.info(T);
    var entries: []const Entry = &.{};
    var globals: []const Entry = inherited;
    for (i.options) |o| {
        const e = entry(o);
        entries = entries ++ .{e};
        if (o.meta.global) globals = globals ++ .{e};
        if (o.kind == .flag and o.meta.negatable) {
            var spellings: []const []const u8 = &.{};
            for (model.negations(o)) |name| spellings = spellings ++ .{"--" ++ name};
            const negation: Entry = .{
                .spellings = spellings,
                .offered = if (o.shows_negation and !o.meta.hidden) &.{"--no-" ++ o.long} else &.{},
                .kind = .flag,
                .help = firstLine(o.meta.help),
                .hidden = !o.shows_negation or o.meta.hidden,
            };
            entries = entries ++ .{negation};
            if (o.meta.global) globals = globals ++ .{negation};
        }
    }
    for (model.builtins(i)) |f| {
        const spellings: []const []const u8 = &(.{"--" ++ f.long} ++ (if (f.short) |c| .{"-" ++ .{c}} else .{}));
        const is_help = if (i.specOf().help) |h| std.mem.eql(u8, h.long, f.long) else false;
        entries = entries ++ .{Entry{ .spellings = spellings, .offered = spellings, .kind = .flag, .help = if (is_help) "Print help" else "Print the version", .hidden = false }};
    }
    var subs: []const Sub = &.{};
    var below: []const Node = &.{};
    var external = false;
    if (i.commands) |c| for (c.list) |sub| if (sub.external) {
        external = true;
    } else {
        const child = if (path.len == 0) sub.name else path ++ " " ++ sub.name;
        subs = subs ++ .{commandAt(sub, child)};
        below = below ++ if (sub.Payload == void)
            .{Node{ .path = child, .entries = globals ++ helpOnly(), .subs = &.{}, .positionals = &.{}, .numbers = false, .files = files }}
        else
            walk(sub.Payload, child, globals, files);
    };
    if (i.helpCommand()) |h| {
        const child = if (path.len == 0) h.name else path ++ " " ++ h.name;
        subs = subs ++ .{Sub{ .name = h.name, .aliases = h.aliases, .help = firstLine(h.help), .hidden = h.meta.hidden, .path = child }};
        below = below ++ helped(T, child);
    }
    var positionals: []const Positional = &.{};
    var raw: ?usize = null;
    for (i.positionals) |p| {
        positionals = positionals ++ .{Positional{ .kind = kindOf(p), .values = valuesOf(p), .list = p.kind == .list, .completer = completerOf(p) }};
        if (p.meta.raw) raw = p.index;
    }
    return .{Node{
        .path = path,
        .entries = entries ++ inherited,
        .subs = subs,
        .positionals = positionals,
        .numbers = positionals.len != 0 and !digitShort(i, inherited),
        .raw = raw,
        .external = external,
        .files = files,
    }} ++ below;
}

fn commandAt(comptime sub: model.Sub, comptime path: []const u8) Sub {
    const help = if (sub.meta.help.len != 0) sub.meta.help else if (sub.Payload == void) "" else model.info(sub.Payload).specOf().about;
    return .{ .name = sub.name, .aliases = sub.aliases, .help = firstLine(help), .hidden = sub.meta.hidden, .path = path };
}

/// The help subcommand at `path`: the commands of `T` and those below them,
/// with nothing of their own but their names.
fn helped(comptime T: type, comptime path: []const u8) []const Node {
    var subs: []const Sub = &.{};
    var below: []const Node = &.{};
    if (model.info(T).commands) |c| for (c.list) |sub| if (!sub.external) {
        const child = path ++ " " ++ sub.name;
        subs = subs ++ .{commandAt(sub, child)};
        below = below ++ if (sub.Payload == void) .{Node{ .path = child, .entries = &.{}, .subs = &.{}, .positionals = &.{}, .numbers = false }} else helped(sub.Payload, child);
    };
    return .{Node{ .path = path, .entries = &.{}, .subs = subs, .positionals = &.{}, .numbers = false }} ++ below;
}

/// Whether a digit is a short option of the command, its help and version
/// flags among them, or a global one above it.
fn digitShort(comptime i: model.Info, comptime inherited: []const Entry) bool {
    for (i.options) |o| if (o.short) |c| if (std.ascii.isDigit(c)) return true;
    for (model.builtins(i)) |f| if (f.short) |c| if (std.ascii.isDigit(c)) return true;
    for (inherited) |e| for (e.spellings) |spelling| {
        if (spelling.len == 2 and std.ascii.isDigit(spelling[1])) return true;
    };
    return false;
}

fn helpOnly() []const Entry {
    return &.{Entry{ .spellings = &.{ "--help", "-h" }, .offered = &.{ "--help", "-h" }, .kind = .flag, .help = "Print help", .hidden = false }};
}

fn entry(comptime o: model.Opt) Entry {
    var spellings: []const []const u8 = &.{"--" ++ o.long};
    for (o.aliases) |alias| spellings = spellings ++ .{"--" ++ alias};
    var offered: []const []const u8 = &.{"--" ++ o.long};
    if (o.short) |c| {
        spellings = spellings ++ .{"-" ++ .{c}};
        offered = offered ++ .{"-" ++ .{c}};
    }
    return .{
        .spellings = spellings,
        .offered = if (o.meta.hidden) &.{} else offered,
        .kind = kindOf(o),
        .values = valuesOf(o),
        .help = firstLine(o.meta.help),
        .hidden = o.meta.hidden,
        .attached = o.bare,
        .words = o.words(),
        .completer = completerOf(o),
    };
}

fn kindOf(comptime o: model.Opt) Kind {
    if (!o.takesValue()) return .flag;
    if (completerOf(o) != null) return .program;
    if (comptime kinds.of(o.Value) == .enumeration) return .values;
    return switch (o.meta.hint) {
        .none => .text,
        .file => .file,
        .directory => .directory,
        .command => .command,
    };
}

fn valuesOf(comptime o: model.Opt) []const spec.Value {
    if (kindOf(o) != .values) return &.{};
    var out: []const spec.Value = &.{};
    for (o.choices()) |v| out = out ++ .{spec.Value{ .name = v.name, .help = firstLine(v.help) }};
    return out;
}

/// Whether any of `values` has help to show beside it.
pub fn described(values: []const spec.Value) bool {
    for (values) |v| if (v.help.len != 0) return true;
    return false;
}

/// The field's completer, else its type's.
fn completerOf(comptime o: model.Opt) ?completer.Completer {
    if (!o.takesValue()) return null;
    if (o.meta.complete) |c| return c;
    if (comptime kinds.of(o.Value) == .custom) return kinds.Custom(o.Value).complete;
    return null;
}

/// A key a script may ask the program about, and what answers it.
pub const Answer = struct {
    /// `path:spelling`, `path:spelling=` for an option that takes its value
    /// only attached, or `path:#index` for a positional.
    key: []const u8,
    completer: completer.Completer,
    /// For a list positional, the first index it takes: every `path:#n` from
    /// it on is this one.
    from: ?usize = null,
};

/// Every key of `T`'s tree the program answers.
pub fn answers(comptime T: type) []const Answer {
    @setEvalBranchQuota(text.branch_quota);
    var out: []const Answer = &.{};
    for (nodes(T)) |node| {
        for (node.entries) |e| if (e.completer) |c| for (e.spellings) |spelling| {
            out = out ++ .{Answer{ .key = node.path ++ ":" ++ spelling ++ valueKey(e), .completer = c }};
        };
        for (node.positionals, 0..) |p, n| if (p.completer) |c| {
            out = out ++ .{Answer{ .key = std.fmt.comptimePrint("{s}:#{d}", .{ node.path, n }), .completer = c, .from = if (p.list) n else null }};
        };
    }
    return out;
}

/// What answers `key` among `list`, or null.
pub fn answering(list: []const Answer, key: []const u8) ?completer.Completer {
    for (list) |a| if (std.mem.eql(u8, a.key, key)) return a.completer;
    // `path:#n` past a list positional's own index.
    const hash = std.mem.findScalarLast(u8, key, '#') orelse return null;
    if (hash == 0 or key[hash - 1] != ':') return null;
    const n = std.fmt.parseInt(usize, key[hash + 1 ..], 10) catch return null;
    for (list) |a| if (a.from) |from| {
        if (n >= from and std.mem.eql(u8, a.key[0 .. std.mem.findScalarLast(u8, a.key, '#').? + 1], key[0 .. hash + 1])) return a.completer;
    };
    return null;
}

/// Writes every key the scripts look a kind up by, and the kind: `before` the
/// key, `between` the two and `after` them. A list positional, which takes
/// every index from its own on, has the key `path:#*`. For the scripts that
/// hold the lookups as pairs; no key or kind holds a quote.
pub fn writeKinds(all: []const Node, w: *std.Io.Writer, comptime before: []const u8, comptime between: []const u8, comptime after: []const u8) std.Io.Writer.Error!void {
    const line = before ++ "{s}:{s}{s}" ++ between ++ "{s}" ++ after;
    const numbered = before ++ "{s}:{s}{s}" ++ between ++ "{d}" ++ after;
    for (all) |node| {
        for (node.entries) |e| for (e.spellings) |spelling| {
            try w.print(line, .{ node.path, spelling, "", walkName(e) });
            if (e.attached) try w.print(line, .{ node.path, spelling, valueKey(e), kindName(e.kind) });
            if (e.words > 1) try w.print(numbered, .{ node.path, spelling, words_key, e.words });
        };
        if (node.numbers) try w.print(line, .{ node.path, "-#", "", number });
        if (node.raw) |index| try w.print(numbered, .{ node.path, "raw", "", index });
        if (node.external) try w.print(line, .{ node.path, "external", "", external_name });
        if (node.files) try w.print(line, .{ node.path, file_key, "", kindName(.file) });
        for (node.positionals, 0..) |p, n| {
            if (p.list) {
                try w.print(line, .{ node.path, "#*", "", kindName(p.kind) });
            } else {
                try w.print(before ++ "{s}:#{d}" ++ between ++ "{s}" ++ after, .{ node.path, n, kindName(p.kind) });
            }
        }
    }
}

/// The first line of a help text, with a space for each control character: a
/// tab or an escape in it would end or change what a script holds.
fn firstLine(comptime help: []const u8) []const u8 {
    return comptime blk: {
        const len = std.mem.findScalar(u8, help, '\n') orelse help.len;
        var out: [len]u8 = help[0..len].*;
        for (&out) |*c| {
            if (std.ascii.isControl(c.*)) c.* = ' ';
        }
        const final = out;
        break :blk &final;
    };
}

/// Whether a program name can be written into every script as it is.
pub fn validName(name: []const u8) bool {
    if (name.len == 0) return false;
    for (name) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.findScalar(u8, "-_.+", c) == null) return false;
    }
    return true;
}

/// Writes `name` as a shell function name: letters, digits and `_`.
pub fn writeIdentifier(w: *std.Io.Writer, name: []const u8) std.Io.Writer.Error!void {
    for (name) |c| try w.writeByte(if (std.ascii.isAlphanumeric(c)) c else '_');
}

/// What the scripts name the kind of `path:-#` where `Node.numbers` holds.
pub const number = "number";

/// What names a file of arguments, before its path, in the scripts' keys.
pub const file_key = "@";

/// What the scripts name the kind of `path:external` where `Node.external` holds.
pub const external_name = "external";

/// What follows a spelling in the key its value is asked about by.
pub fn valueKey(e: Entry) []const u8 {
    return if (e.attached) "=" else "";
}

/// What follows a spelling in the key of the number of its arguments.
pub const words_key = "#";

/// The kind of a spelling to the walk of the words before the cursor.
pub fn walkName(e: Entry) []const u8 {
    return if (e.attached) "attached" else kindName(e.kind);
}

/// The kinds as the scripts name them.
pub fn kindName(kind: Kind) []const u8 {
    return @tagName(kind);
}

test "nodes" {
    const Build = struct {
        release: bool = true,
        out: ?[]const u8 = null,
        pub const spec: @import("../spec.zig").Spec(@This()) = .{ .options = .{ .out = .{ .hint = .file, .short = 'o' } } };
    };
    const T = struct {
        color: enum { auto, never } = .auto,
        command: union(enum) { build: Build, stop },
        pub const spec: @import("../spec.zig").Spec(@This()) = .{ .options = .{ .color = .{ .global = true } } };
    };
    const all = comptime nodes(T);
    try std.testing.expectEqual(3, all.len);
    try std.testing.expectEqualStrings("build", all[1].path);
    try std.testing.expectEqual(Kind.values, all[0].entries[0].kind);
    try std.testing.expectEqualStrings("--no-release", all[1].entries[1].offered[0]);
    try std.testing.expectEqualStrings("--color", all[1].entries[all[1].entries.len - 1].spellings[0]);
    try std.testing.expectEqualStrings("stop", all[2].path);
    const Wrap = struct {
        pager: bool = true,
        file: []const u8,
        args: []const []const u8 = &.{},
        pub const spec: @import("../spec.zig").Spec(@This()) = .{ .options = .{
            .pager = .{ .aliases = &.{"paged"} },
            .file = .{ .positional = true },
            .args = .{ .positional = true, .raw = true },
        } };
    };
    const Runner = struct {
        command: union(enum) { wrap: Wrap, other: @import("../spec.zig").External },
    };
    const runner = comptime nodes(Runner);
    try std.testing.expectEqual(2, runner.len);
    try std.testing.expect(runner[0].external and !runner[1].external);
    try std.testing.expectEqual(null, runner[0].raw);
    try std.testing.expectEqual(1, runner[1].raw);
    // The negation of an alias is a spelling the parser takes, never offered.
    try std.testing.expectEqualStrings("--no-paged", runner[1].entries[1].spellings[1]);
    try std.testing.expectEqual(1, runner[1].entries[1].offered.len);
    const Scale = struct {
        by: i32,
        pub const spec: @import("../spec.zig").Spec(@This()) = .{ .options = .{ .by = .{ .positional = true } } };
    };
    const Digits = struct {
        five: bool = false,
        command: union(enum) { scale: Scale },
        pub const spec: @import("../spec.zig").Spec(@This()) = .{ .options = .{ .five = .{ .short = '5', .global = true } } };
    };
    try std.testing.expect((comptime nodes(Scale))[0].numbers);
    try std.testing.expect(!(comptime nodes(Digits))[1].numbers);
    const Helped = struct {
        by: i32,
        pub const spec: @import("../spec.zig").Spec(@This()) = .{ .help = .{ .long = "help", .short = '0' }, .options = .{ .by = .{ .positional = true } } };
    };
    try std.testing.expect(!(comptime nodes(Helped))[0].numbers);
}
