//! A declaration read at compile time: each command's options, positionals
//! and subcommands, with every name the command line may use. A declaration
//! that cannot be parsed unambiguously is a compile error naming the field.
const std = @import("std");
const spec = @import("spec.zig");
const text = @import("text.zig");
const kinds = @import("kinds.zig");

/// How an option takes its value.
pub const Kind = enum {
    /// A boolean: given, or `--no-<long>`.
    flag,
    /// An integer that counts occurrences.
    count,
    /// One value; a later one replaces an earlier one.
    single,
    /// A slice: each occurrence adds values.
    list,
    /// An array: each occurrence takes as many values as it holds, and a
    /// later one replaces an earlier one.
    several,
};

/// The type of what `path` leads to from what a pointer of type `P` points at.
fn Reached(comptime P: type, comptime path: []const [:0]const u8) type {
    var T = @typeInfo(P).pointer.child;
    for (path) |name| T = @FieldType(T, name);
    return if (@typeInfo(P).pointer.attrs.@"const") *const T else *T;
}

/// The field `path` leads to from `base`, a pointer to a struct.
pub inline fn reach(comptime path: []const [:0]const u8, base: anytype) Reached(@TypeOf(base), path) {
    if (path.len == 0) return base;
    return reach(path[1..], &@field(base, path[0]));
}

/// A struct whose fields are among a command's: its own arguments, or a
/// struct of options it holds, however deep. Its declaration has the
/// relations between them.
pub const Part = struct {
    T: type,
    /// The fields that lead to it from the command's arguments.
    path: []const [:0]const u8,
    /// What stands before a field's name in `Opt.key`: "" or "db.".
    before: []const u8,

    pub fn specOf(comptime p: Part) spec.Spec(p.T) {
        return declared(p.T).*;
    }
};

/// One field of a command, an option or a positional.
pub const Opt = struct {
    /// The struct that has the field: the command's arguments, or one of options they hold.
    Owner: type,
    field: [:0]const u8,
    /// The fields that lead to it from the command's arguments, its own last.
    path: []const [:0]const u8,
    /// `path` with a `.` between: how the command's relations name it.
    key: [:0]const u8,
    /// Its position among the command's options, or among its positionals.
    index: usize,
    /// The primary long name without dashes; empty for a positional.
    long: []const u8,
    /// Every other long name, the hidden ones last.
    aliases: []const []const u8,
    short: ?u8,
    kind: Kind,
    /// The field's type.
    Field: type,
    /// The type one value parses to: the element of a list or an array, the child of an optional.
    Value: type,
    /// The values one occurrence takes: an array's length, else 1.
    count: usize,
    /// The field is optional (`?T`).
    optional: bool,
    /// No default and not optional: the command line or the environment must give it.
    required: bool,
    positional: bool,
    meta: spec.Option,
    value_name: []const u8,
    /// The field's default, read through `default`.
    attrs: std.lang.Type.Struct.FieldAttributes,
    /// Help shows `--[no-]name`: the flag is true by default or optional.
    shows_negation: bool,
    /// Its value may be left out: `Info.bareValue` is then taken, and a value
    /// is read only when attached.
    bare: bool,

    /// Whether the option reads a value after its name.
    pub fn takesValue(comptime o: Opt) bool {
        return switch (o.kind) {
            .flag, .count => false,
            .single, .list, .several => true,
        };
    }

    /// The arguments its values take, the first of which may be attached to
    /// its name: one for each, or one that holds them all where a delimiter
    /// separates them.
    pub fn words(comptime o: Opt) usize {
        return if (!o.takesValue()) 0 else if (o.meta.delimiter != null) 1 else o.count;
    }

    /// The values of an enum option or positional, in the order they are
    /// declared, each with the help the declaration gives it; none for
    /// another type.
    pub fn choices(comptime o: Opt) []const spec.Value {
        if (!o.takesValue() or kinds.of(o.Value) != .enumeration) return &.{};
        var out: []const spec.Value = &.{};
        for (@typeInfo(o.Value).@"enum".field_names) |tag| {
            const name = text.dashed(tag);
            out = out ++ .{for (o.meta.values) |v| {
                if (std.mem.eql(u8, v.name, name)) break v;
            } else spec.Value{ .name = name }};
        }
        return out;
    }

    /// The variable it reads, where a person is told of it.
    pub fn shownEnv(comptime o: Opt) ?[]const u8 {
        return if (o.meta.hide_env) null else o.meta.env;
    }

    /// The field's default, when it has one.
    pub fn default(comptime o: Opt) ?o.Field {
        return o.attrs.defaultValue(o.Field);
    }
};

/// One variant of a command's subcommand union.
pub const Sub = struct {
    tag: [:0]const u8,
    name: []const u8,
    /// Every other name, the hidden ones last.
    aliases: []const []const u8,
    meta: spec.Command,
    /// The variant's payload: a struct, or void for a command with no arguments.
    Payload: type,
    /// Its payload is `spec.External`: it takes any name no other variant has.
    external: bool,

    /// The arguments it is parsed and shown as: its payload, or for a command
    /// that has none a struct without fields that holds its help line.
    pub fn Arguments(comptime sub: Sub) type {
        return if (sub.Payload == void) Bare(sub.meta.help) else sub.Payload;
    }
};

/// The arguments of a subcommand that has none: only its help line.
fn Bare(comptime about: []const u8) type {
    return struct {
        pub const spec: @import("spec.zig").Spec(@This()) = .{ .about = about };
    };
}

/// A command's subcommands: the field holding them and its variants.
pub const Subs = struct {
    field: [:0]const u8,
    Union: type,
    /// The field is `?Union`: no subcommand is allowed.
    optional: bool,
    list: []const Sub,

    /// The variant whose tag is `tag`.
    pub fn tagged(comptime c: Subs, comptime tag: []const u8) Sub {
        for (c.list) |sub| if (std.mem.eql(u8, sub.tag, tag)) return sub;
        unreachable; // unreachable: every variant of the union is in the list
    }

    /// The variant that takes names no other has, if one does.
    pub fn external(comptime c: Subs) ?Sub {
        for (c.list) |sub| if (sub.external) return sub;
        return null;
    }
};

/// The subcommand that prints help, which the parser answers.
pub const HelpCommand = struct {
    name: []const u8,
    /// Every other name, the hidden ones last.
    aliases: []const []const u8,
    /// Its line in the list of commands.
    help: []const u8,
    meta: spec.Command,
};

/// Everything the parser, help and completions read about a command.
pub const Info = struct {
    T: type,
    options: []const Opt,
    positionals: []const Opt,
    commands: ?Subs,
    /// The command's arguments, then each struct of options they hold.
    parts: []const Part,

    pub fn specOf(comptime i: Info) spec.Spec(i.T) {
        return declared(i.T).*;
    }

    /// The value `o` takes when it is given without one; `o.bare` holds.
    pub fn bareValue(comptime i: Info, comptime o: Opt) o.Field {
        comptime std.debug.assert(o.bare);
        _ = i;
        return @field(declared(o.Owner).bare, o.field).?;
    }

    /// The option a relation of `part` names, which `validate` has seen is one.
    pub fn option(comptime i: Info, comptime part: Part, comptime field: []const u8) Opt {
        @setEvalBranchQuota(text.branch_quota);
        return i.find(part, field) orelse unreachable; // unreachable: `validate` checked that relations name options
    }

    fn find(comptime i: Info, comptime part: Part, comptime field: []const u8) ?Opt {
        const key = part.before ++ field;
        for (i.options) |o| if (std.mem.eql(u8, o.key, key)) return o;
        return null;
    }

    /// The subcommand that prints help, where the command declares one.
    pub fn helpCommand(comptime i: Info) ?HelpCommand {
        const meta = i.specOf().help_command orelse return null;
        return .{
            .name = meta.name orelse "help",
            .aliases = meta.aliases ++ meta.hidden_aliases,
            .help = if (meta.help.len == 0) "Print the help of a command" else meta.help,
            .meta = meta,
        };
    }

    /// Whether the command answers `--version`.
    pub fn version(comptime i: Info) ?spec.Flag {
        const s = i.specOf();
        return if (s.version != null) s.version_flag else null;
    }

    /// The options other commands below this one also accept.
    pub fn globals(comptime i: Info) []const Opt {
        return comptime blk: {
            @setEvalBranchQuota(text.branch_quota);
            var out: []const Opt = &.{};
            for (i.options) |o| {
                if (o.meta.global) out = out ++ .{o};
            }
            break :blk out;
        };
    }
};

/// The declaration of `T`, from its `spec` or every default.
pub fn declared(comptime T: type) *const spec.Spec(T) {
    return comptime blk: {
        @setEvalBranchQuota(text.branch_quota);
        if (!@hasDecl(T, "spec")) {
            const empty: spec.Spec(T) = .{};
            break :blk &empty;
        }
        if (@TypeOf(T.spec) != spec.Spec(T)) @compileError("ensign: " ++ @typeName(T) ++ ".spec must be declared `pub const spec: ensign.Spec(@This())`");
        break :blk &T.spec;
    };
}

/// Reads `T`, a command's arguments type.
pub fn info(comptime T: type) Info {
    return comptime blk: {
        @setEvalBranchQuota(text.branch_quota);
        if (@typeInfo(T) != .@"struct") @compileError("ensign: a command's arguments are a struct, not " ++ @typeName(T));
        var result: Info = .{ .T = T, .options = &.{}, .positionals = &.{}, .commands = null, .parts = &.{} };
        gather(&result, .{ .T = T, .path = &.{}, .before = "" }, .{}, null);
        const final = result;
        validate(final);
        break :blk final;
    };
}

/// Adds the fields of `part` to `out`, spelled as `how` says. `held` is the
/// struct's own default, where the field that holds it gives one: its
/// fields' defaults are in it.
fn gather(comptime out: *Info, comptime part: Part, comptime how: spec.Shared, comptime held: ?part.T) void {
    const T = part.T;
    const s = declared(T);
    const fields = @typeInfo(T).@"struct";
    if (part.path.len != 0) checkShared(T, s.*);
    out.parts = out.parts ++ .{part};
    for (fields.field_names, fields.field_types, fields.field_attrs) |name, F, given| {
        if (spec.isCommands(F)) {
            if (part.path.len != 0) @compileError("ensign: " ++ @typeName(T) ++ "." ++ name ++ ": a struct of options holds no subcommands; put the field in the command");
            if (out.commands != null) @compileError("ensign: " ++ @typeName(T) ++ " has two subcommand fields; a command has at most one");
            out.commands = subsOf(T, name, F, given, s);
            continue;
        }
        var attrs = given;
        if (held) |h| {
            const Stands = struct { value: F = @field(h, name) };
            attrs.default_value_ptr = @typeInfo(Stands).@"struct".field_attrs[0].default_value_ptr;
        }
        const path = part.path ++ .{name};
        if (spec.isShared(F)) {
            const inner: spec.Shared = @field(s.options, name);
            gather(out, .{ .T = F, .path = path, .before = part.before ++ name ++ "." }, .{
                .prefix = how.prefix ++ inner.prefix,
                .env_prefix = how.env_prefix ++ inner.env_prefix,
                .section = inner.section orelse how.section,
            }, attrs.defaultValue(F));
            continue;
        }
        const meta: spec.Option = @field(s.options, name);
        const place: Place = .{ .path = path, .key = part.before ++ name, .index = if (meta.positional) out.positionals.len else out.options.len };
        const o = option(T, name, F, attrs, meta, how, place, @field(s.bare, name) != null);
        if (meta.positional) out.positionals = out.positionals ++ .{o} else out.options = out.options ++ .{o};
    }
}

/// Where a field stands among a command's.
const Place = struct { path: []const [:0]const u8, key: [:0]const u8, index: usize };

/// That `s`, the declaration of a struct of options, says nothing that is a
/// command's to say.
fn checkShared(comptime T: type, comptime s: spec.Spec(T)) void {
    const none: spec.Spec(T) = .{};
    const said: ?[]const u8 = if (s.name != null) "name" else if (s.version != null) "version" else if (s.about.len != 0) "about" else if (s.description.len != 0) "description" else if (s.details.len != 0) "details" else if (s.usage.len != 0) "usage" else if (s.help_when_empty) "help_when_empty" else if (s.multicall) "multicall" else if (s.groups.len != 0) "groups" else if (s.examples.len != 0) "examples" else if (s.sections.len != 0) "sections" else if (s.help_command != null) "help_command" else if (s.argument_files != null) "argument_files" else if (!sameFlag(s.help, none.help)) "help" else if (!sameFlag(s.version_flag, none.version_flag)) "version_flag" else null;
    if (said) |field| @compileError("ensign: " ++ @typeName(T) ++ ": ." ++ field ++ " is a command's to say; a struct of options spells options and gives their relations");
}

/// A word the command line gives for a value of an enum.
pub const Spelling = struct {
    word: []const u8,
    tag: [:0]const u8,
    /// A name the value has beside its own.
    alias: enum { no, shown, hidden } = .no,
};

/// Every word read as a value of `E`: each tag as it is and with `_` written
/// `-`, then the aliases `meta` gives.
pub fn spellings(comptime E: type, comptime meta: spec.Option) []const Spelling {
    @setEvalBranchQuota(text.branch_quota);
    var out: []const Spelling = &.{};
    for (@typeInfo(E).@"enum".field_names) |tag| {
        const name = text.dashed(tag);
        out = out ++ .{Spelling{ .word = name, .tag = tag }};
        if (!std.mem.eql(u8, name, tag)) out = out ++ .{Spelling{ .word = tag, .tag = tag, .alias = .hidden }};
        for (meta.values) |v| if (std.mem.eql(u8, v.name, name)) {
            for (v.aliases) |word| out = out ++ .{Spelling{ .word = word, .tag = tag, .alias = .shown }};
            for (v.hidden_aliases) |word| out = out ++ .{Spelling{ .word = word, .tag = tag, .alias = .hidden }};
        };
    }
    return out;
}

fn sameFlag(comptime a: ?spec.Flag, comptime b: ?spec.Flag) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?.long, b.?.long) and a.?.short == b.?.short;
}

/// Each name with `prefix` before it.
fn prefixed(comptime prefix: []const u8, comptime names: []const []const u8) []const []const u8 {
    if (prefix.len == 0) return names;
    var out: []const []const u8 = &.{};
    for (names) |name| out = out ++ .{prefix ++ name};
    return out;
}

fn subsOf(comptime T: type, comptime field: [:0]const u8, comptime F: type, comptime attrs: anytype, comptime s: anytype) Subs {
    const U = spec.Unwrapped(F);
    const optional = F != U;
    if (!optional and attrs.default_value_ptr != null) @compileError("ensign: " ++ @typeName(T) ++ "." ++ field ++ ": a required subcommand has no default; make the field optional");
    const u = @typeInfo(U).@"union";
    var list: []const Sub = &.{};
    var externals = 0;
    for (u.field_names, u.field_types) |tag, P| {
        if (P != void and @typeInfo(P) != .@"struct") @compileError("ensign: subcommand " ++ tag ++ " of " ++ @typeName(T) ++ " holds a " ++ @typeName(P) ++ "; a subcommand holds a struct or nothing");
        var meta: spec.Command = @field(s.commands, tag);
        if (meta.deprecated) |instead| {
            if (instead.len == 0) @compileError("ensign: " ++ @typeName(T) ++ "." ++ tag ++ ": .deprecated says what to use instead");
            meta.hidden = true;
        }
        const aliases = meta.aliases ++ meta.hidden_aliases;
        const external = P == spec.External;
        if (external) {
            externals += 1;
            if (externals > 1) @compileError("ensign: " ++ @typeName(T) ++ "." ++ field ++ " has two external subcommands; a command has at most one");
            if (aliases.len != 0) @compileError("ensign: " ++ @typeName(T) ++ "." ++ tag ++ ": an external subcommand takes any name, so it has no aliases");
        }
        // An external subcommand's name is how help shows it, such as `<step>`.
        const name = meta.name orelse if (external) "<" ++ text.dashed(tag) ++ ">" else text.dashed(tag);
        if (!external) checkName(T, name, "subcommand");
        for (aliases) |alias| checkName(T, alias, "subcommand alias");
        list = list ++ .{Sub{ .tag = tag, .name = name, .aliases = aliases, .meta = meta, .Payload = P, .external = external }};
    }
    if (list.len == 0) @compileError("ensign: " ++ @typeName(T) ++ "." ++ field ++ " has no subcommands");
    return .{ .field = field, .Union = U, .optional = optional, .list = list };
}

fn option(comptime T: type, comptime name: [:0]const u8, comptime F: type, comptime attrs: anytype, comptime written: spec.Option, comptime how: spec.Shared, comptime place: Place, comptime bare: bool) Opt {
    const where = @typeName(T) ++ "." ++ name;
    // The name before the prefix is what the value is called.
    const own = if (written.positional) name else written.long orelse text.dashed(name);
    var spelled = written;
    if (!written.positional) {
        spelled.long = how.prefix ++ own;
        spelled.aliases = prefixed(how.prefix, written.aliases);
        spelled.hidden_aliases = prefixed(how.prefix, written.hidden_aliases);
        if (how.prefix.len != 0) spelled.short = null;
        if (written.env) |env| spelled.env = how.env_prefix ++ env;
    }
    if (written.section == null) spelled.section = how.section;
    if (written.deprecated != null) spelled.hidden = true;
    const meta = spelled;
    const names_none = written.long == null and written.short == null;
    const has_default = attrs.default_value_ptr != null;
    const aliases = meta.aliases ++ meta.hidden_aliases;
    const Child = spec.Unwrapped(F);
    const optional = Child != F;
    if (optional and spec.isShared(Child)) @compileError("ensign: " ++ where ++ " holds a struct of options, which is always there; make its fields optional");
    if (optional and @typeInfo(Child) == .optional) @compileError("ensign: " ++ where ++ ": nested optionals mean nothing on a command line");
    var kind: Kind = .single;
    var Value = Child;
    var count: usize = 1;
    if (Child == bool) {
        kind = .flag;
        if (!has_default and !optional) @compileError("ensign: " ++ where ++ ": a boolean needs a default, or `?bool` to tell absent from false");
    } else if (isList(Child)) {
        if (optional) @compileError("ensign: " ++ where ++ ": a list is already empty when absent; drop the optional");
        kind = .list;
        Value = @typeInfo(Child).pointer.child;
    } else if (@typeInfo(Child) == .array) {
        const a = @typeInfo(Child).array;
        if (a.len == 0 or a.sentinel_ptr != null) @compileError("ensign: " ++ where ++ ": " ++ @typeName(Child) ++ " is no option's values; use an array of one or more, without a sentinel");
        if (meta.positional) @compileError("ensign: " ++ where ++ ": an array is the values of an option; declare a positional for each instead, or a list");
        if (meta.env != null and meta.delimiter == null) @compileError("ensign: " ++ where ++ ": a variable holds one text; give the option a delimiter, which separates its values");
        if (meta.value_name) |shown| {
            const named = std.mem.countScalar(u8, shown, ' ') + 1;
            if (named != 1 and named != a.len) @compileError("ensign: " ++ where ++ ": .value_name names one value, or each of them with a space between");
        }
        kind = .several;
        Value = a.child;
        count = a.len;
    }
    if (meta.count) {
        if (@typeInfo(F) != .int) @compileError("ensign: " ++ where ++ ": a count is an integer, not " ++ @typeName(F));
        if (!has_default) @compileError("ensign: " ++ where ++ ": a count needs a default");
        kind = .count;
    }
    if (kind != .flag and kind != .count) checkValue(where, Value);
    checkValues(where, Value, kind, meta);
    if (meta.delimiter != null and kind != .list and kind != .several) @compileError("ensign: " ++ where ++ ": a delimiter separates several values, and the field holds one; make it a list or an array");
    if (meta.least != 0 or meta.most != null) checkCount(where, meta, kind, if (has_default) attrs.defaultValue(F).? else null);
    if (meta.deprecated) |instead| {
        if (meta.positional) @compileError("ensign: " ++ where ++ ": .deprecated is for an option; a positional cannot be hidden from the line it stands in");
        if (instead.len == 0) @compileError("ensign: " ++ where ++ ": .deprecated says what to use instead");
        if (!has_default and !optional) @compileError("ensign: " ++ where ++ ": a deprecated option cannot be required; give it a default");
    }
    if (meta.alone) {
        if (meta.positional) @compileError("ensign: " ++ where ++ ": .alone is for an option");
        if (meta.env != null) @compileError("ensign: " ++ where ++ ": an option given alone is given on the command line; it reads no variable");
    }
    if (meta.raw) {
        if (!meta.positional or kind != .list or kinds.of(Value) != .text) @compileError("ensign: " ++ where ++ ": raw arguments are a positional list of text, []const []const u8");
        if (meta.delimiter != null) @compileError("ensign: " ++ where ++ ": raw arguments are taken as given; a delimiter would split them");
    }
    if (meta.positional) {
        if (kind == .flag or kind == .count) @compileError("ensign: " ++ where ++ ": a positional takes a value; a flag or count cannot be one");
        if (!names_none or aliases.len != 0) @compileError("ensign: " ++ where ++ ": a positional has no option names");
        if (meta.global or meta.env != null) @compileError("ensign: " ++ where ++ ": a positional cannot be global or read the environment");
    }
    if (bare and (kind != .single or meta.positional)) @compileError("ensign: " ++ where ++ ": .bare gives an option of one value the value it takes without one; this field is " ++ if (meta.positional) "a positional" else if (kind == .list) "a list" else if (kind == .several) "an array" else "no option with a value");
    const long = if (meta.positional) "" else meta.long.?;
    if (!meta.positional) {
        checkName(T, long, "option");
        for (aliases) |alias| checkName(T, alias, "option alias");
        if (meta.short) |c| {
            if (!std.ascii.isAlphanumeric(c)) @compileError("ensign: " ++ where ++ ": a short option is an ASCII letter or digit");
        }
    }
    return .{
        .Owner = T,
        .field = name,
        .path = place.path,
        .key = place.key,
        .index = place.index,
        .long = long,
        .aliases = aliases,
        .short = meta.short,
        .kind = kind,
        .Field = F,
        .Value = Value,
        .count = count,
        .optional = optional,
        .required = !has_default and !optional,
        .positional = meta.positional,
        .meta = meta,
        .attrs = attrs,
        .value_name = meta.value_name orelse text.upper(own),
        .shows_negation = kind == .flag and meta.negatable and (optional or (has_default and attrs.defaultValue(F).? == true)),
        .bare = bare,
    };
}

/// That a list's bounds can be met, and that its default, which holds when
/// nothing is given, is empty or meets them.
fn checkCount(comptime where: []const u8, comptime meta: spec.Option, comptime kind: Kind, comptime default: anytype) void {
    if (kind != .list) @compileError("ensign: " ++ where ++ ": .least and .most count the values of a list, and the field is none");
    if (meta.most) |most| {
        if (most == 0 or most < meta.least) @compileError("ensign: " ++ where ++ ": .most allows fewer values than one, or than .least");
    }
    if (@TypeOf(default) == @TypeOf(null)) return;
    if (default.len != 0 and (default.len < meta.least or default.len > (meta.most orelse default.len))) @compileError("ensign: " ++ where ++ ": the default holds another number of values than .least and .most allow");
}

fn isList(comptime F: type) bool {
    return switch (@typeInfo(F)) {
        .pointer => |p| p.size == .slice and p.attrs.@"const" and p.child != u8,
        else => false,
    };
}

fn checkValue(comptime where: []const u8, comptime V: type) void {
    switch (kinds.of(V)) {
        .integer, .float, .checked, .duration, .size, .custom => {},
        .enumeration => for (@typeInfo(V).@"enum".field_names) |tag| checkName(V, text.dashed(tag), "enum value"),
        .text => {
            const p = @typeInfo(V).pointer;
            if (p.size != .slice or p.child != u8 or !p.attrs.@"const" or p.sentinel_ptr != null)
                @compileError("ensign: " ++ where ++ ": text is []const u8, not " ++ @typeName(V));
        },
        .boolean, .none => if (@typeInfo(V) == .@"enum")
            @compileError("ensign: " ++ where ++ ": " ++ @typeName(V) ++ " is a non-exhaustive enum, whose values have no names to read; make it exhaustive, or use an aegis integer, Duration or Bytes")
        else
            @compileError("ensign: " ++ where ++ ": " ++ @typeName(V) ++ " is no command-line value; use an integer, float, enum, bool, []const u8, an aegis integer, Duration or Bytes, a type declaring ensign_value, or a slice or an array of one"),
    }
}

/// That each value given help is one the enum has, named once, and that every
/// word is read as one value.
fn checkValues(comptime where: []const u8, comptime V: type, comptime kind: Kind, comptime meta: spec.Option) void {
    const described = meta.values;
    if (described.len == 0 and !meta.ignore_case) return;
    if (kind == .flag or kind == .count or kinds.of(V) != .enumeration) @compileError("ensign: " ++ where ++ (if (described.len != 0) ": .values describes the values of an enum, and the field takes none" else ": .ignore_case is for the values of an enum, and the field takes none"));
    for (described, 0..) |v, n| {
        for (described[0..n]) |seen| if (std.mem.eql(u8, seen.name, v.name)) @compileError("ensign: " ++ where ++ ": .values describes " ++ v.name ++ " twice");
        const known = for (@typeInfo(V).@"enum".field_names) |tag| {
            if (std.mem.eql(u8, text.dashed(tag), v.name)) break true;
        } else false;
        if (!known) @compileError("ensign: " ++ where ++ ": .values describes " ++ v.name ++ ", which is no value of " ++ @typeName(V));
        for (v.aliases ++ v.hidden_aliases) |alias| checkName(V, alias, "enum value alias");
    }
    const all = spellings(V, meta);
    for (all, 0..) |a, n| for (all[0..n]) |b| {
        if (if (meta.ignore_case) std.ascii.eqlIgnoreCase(a.word, b.word) else std.mem.eql(u8, a.word, b.word))
            @compileError("ensign: " ++ where ++ ": '" ++ a.word ++ "' is read as " ++ text.dashed(b.tag) ++ " and as " ++ text.dashed(a.tag));
    };
}

/// A name the command line spells: a letter or digit, then letters, digits,
/// `-`, `_`, `.` or `+`, so that every shell's completion can hold it.
fn checkName(comptime T: type, comptime name: []const u8, comptime what: []const u8) void {
    const bad = name.len == 0 or !std.ascii.isAlphanumeric(name[0]) or for (name) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.findScalar(u8, "-_.+", c) == null) break true;
    } else false;
    if (bad) @compileError("ensign: " ++ @typeName(T) ++ ": " ++ what ++ " '" ++ name ++ "' must start with a letter or digit and hold only letters, digits, '-', '_', '.' or '+'");
}

/// That each `section` names a declared group, where there are any, and that
/// no heading holds both commands and options.
fn checkSections(comptime i: Info) void {
    const where = @typeName(i.T);
    const groups = i.specOf().groups;
    for (groups, 0..) |group, n| {
        if (group.heading.len == 0) @compileError("ensign: " ++ where ++ ": a group has no heading");
        for (groups[0..n]) |seen| if (std.mem.eql(u8, seen.heading, group.heading)) @compileError("ensign: " ++ where ++ ": the group " ++ group.heading ++ " is declared twice");
    }
    for (i.options ++ i.positionals) |o| if (o.meta.section) |section| checkSection(i, o.key, section);
    if (i.helpCommand()) |h| {
        if (h.meta.section) |section| checkSection(i, h.name, section);
        checkApart(i, h.name, h.meta.section orelse "Commands");
    }
    if (i.commands) |c| for (c.list) |sub| {
        if (sub.meta.section) |section| checkSection(i, sub.tag, section);
        checkApart(i, sub.name, sub.meta.section orelse "Commands");
    };
}

/// That `heading`, which the subcommand `name` stands under, holds no option:
/// the program's own, those of the commands above, the built-in flags and
/// `@<FILE>` among them.
fn checkApart(comptime i: Info, comptime name: []const u8, comptime heading: []const u8) void {
    var held: []const [2][]const u8 = &.{.{ "Global options", "a global option" }};
    for (i.options) |o| held = held ++ .{[2][]const u8{ o.meta.section orelse "Options", "--" ++ o.long }};
    for (builtins(i)) |f| held = held ++ .{[2][]const u8{ "Options", "--" ++ f.long }};
    if (i.specOf().argument_files != null) held = held ++ .{[2][]const u8{ "Options", "@<FILE>" }};
    for (held) |h| {
        if (std.mem.eql(u8, h[0], heading)) @compileError("ensign: " ++ @typeName(i.T) ++ ": " ++ h[1] ++ " and the subcommand " ++ name ++ " stand under one heading; give one of them another section");
    }
}

fn checkSection(comptime i: Info, comptime name: []const u8, comptime section: []const u8) void {
    const groups = i.specOf().groups;
    if (groups.len == 0) return;
    for (groups) |group| if (std.mem.eql(u8, group.heading, section)) return;
    @compileError("ensign: " ++ @typeName(i.T) ++ "." ++ name ++ ": no group has the heading " ++ section ++ "; add it to .groups");
}

fn validate(comptime i: Info) void {
    checkSections(i);
    for (i.parts) |part| checkRelations(i, part);
    const where = @typeName(i.T);
    // Every long name and short once, the built-in flags included.
    var longs: []const []const u8 = &.{};
    var shorts: []const u8 = &.{};
    for (builtins(i)) |f| {
        checkName(i.T, f.long, "flag");
        longs = longs ++ .{f.long};
        if (f.short) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '?') @compileError("ensign: " ++ where ++ ": the short name of --" ++ f.long ++ " is an ASCII letter, a digit or '?'");
            shorts = shorts ++ .{c};
        }
    }
    for (i.options) |o| {
        for (.{o.long} ++ o.aliases) |name| {
            for (longs) |seen| if (std.mem.eql(u8, seen, name)) @compileError("ensign: " ++ where ++ ": --" ++ name ++ " names two options");
            longs = longs ++ .{name};
        }
        if (o.short) |c| {
            if (std.mem.findScalar(u8, shorts, c) != null) @compileError("ensign: " ++ where ++ ": -" ++ .{c} ++ " names two options");
            shorts = shorts ++ .{c};
        }
    }
    for (i.options) |o| {
        for (negations(o)) |name| for (longs) |seen| {
            if (std.mem.eql(u8, seen, name)) @compileError("ensign: " ++ where ++ ": --" ++ name ++ " is both an option and the negation of --" ++ name["no-".len..]);
        };
    }
    var optional_seen = false;
    for (i.positionals, 0..) |p, n| {
        if (p.kind == .list and n + 1 != i.positionals.len) @compileError("ensign: " ++ where ++ "." ++ p.field ++ ": a list positional takes the rest, so it comes last");
        if (p.required and optional_seen) @compileError("ensign: " ++ where ++ "." ++ p.field ++ ": a required positional cannot follow an optional one");
        if (!p.required) optional_seen = true;
    }
    if (i.commands != null and i.positionals.len != 0) @compileError("ensign: " ++ where ++ ": a command with subcommands takes no positionals");
    checkOwn(i);
}

/// That each relation `part` declares names options, and asks for something.
fn checkRelations(comptime i: Info, comptime part: Part) void {
    const s = part.specOf();
    const where = @typeName(part.T);
    for (s.conflicts) |group| {
        if (group.len < 2) @compileError("ensign: " ++ where ++ ": a conflict names at least two options");
        for (group) |f| _ = optionNamed(i, part, @tagName(f), "conflicts");
    }
    for (s.requires) |r| {
        const subject = optionNamed(i, part, @tagName(r.option), "requires");
        if (r.needs.len == 0) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " requires nothing; name what it needs");
        for (r.needs) |f| {
            const need = optionNamed(i, part, @tagName(f), "requires");
            if (need.index == subject.index) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " requires itself");
            if (subject.meta.alone or need.meta.alone) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " requires --" ++ need.long ++ ", and one of them is given alone");
        }
        for (@typeInfo(@TypeOf(r.when)).@"struct".field_names) |name| {
            if (@field(r.when, name) == null) continue;
            const o = optionNamed(i, part, name, "requires");
            if (o.kind == .list) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " requires others when --" ++ o.long ++ " has a value, and it is a list; name an option of one value");
            if (o.optional and @field(r.when, name).? == null) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " requires others when --" ++ o.long ++ " is null; name a value");
        }
    }
    for (s.required_groups) |group| {
        if (group.len < 2) @compileError("ensign: " ++ where ++ ": a required group names at least two options; make a lone option required instead");
        for (group) |f| {
            const o = optionNamed(i, part, @tagName(f), "required groups");
            if (o.required) @compileError("ensign: " ++ where ++ ": --" ++ o.long ++ " is required already, so its group always holds one");
        }
    }
    for (s.implies) |rule| {
        const subject = optionNamed(i, part, @tagName(rule.option), "implies");
        var any = false;
        for (@typeInfo(@TypeOf(rule.sets)).@"struct".field_names) |name| {
            if (@field(rule.sets, name) == null) continue;
            any = true;
            const o = optionNamed(i, part, name, "implies");
            if (o.kind == .list) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " implies a value of --" ++ o.long ++ ", a list; an implied value is one value");
            if (o.index == subject.index) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " implies a value of itself");
            if (o.optional and @field(rule.sets, name).? == null) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " implies null for --" ++ o.long ++ ", which no command line gives; imply a value");
        }
        if (!any) @compileError("ensign: " ++ where ++ ": --" ++ subject.long ++ " implies nothing; give .sets a value");
    }
}

/// What only a command declares, and the values its options take alone.
fn checkOwn(comptime i: Info) void {
    const s = i.specOf();
    const where = @typeName(i.T);
    for (i.options) |o| {
        if (o.bare and o.optional and i.bareValue(o) == null) @compileError("ensign: " ++ where ++ ": --" ++ o.long ++ " given without a value holds null, which is what it holds when it is not given; name a value");
        if (o.meta.alone) {
            for (i.options ++ i.positionals) |other| if (other.required) @compileError("ensign: " ++ where ++ ": --" ++ o.long ++ " is given alone, and " ++ (if (other.positional) other.field else "--" ++ other.long) ++ " is required; give that a default, or make it optional");
            if (i.commands) |c| if (!c.optional) @compileError("ensign: " ++ where ++ ": --" ++ o.long ++ " is given alone, and a subcommand is required; make the field " ++ c.field ++ " optional");
        }
    }
    for (s.usage) |line| if (line.len == 0) @compileError("ensign: " ++ where ++ ": a line of .usage is empty");
    if (s.multicall) {
        if (i.commands == null) @compileError("ensign: " ++ where ++ ": .multicall runs a subcommand by the program's name, and there are none");
        if (s.name == null) @compileError("ensign: " ++ where ++ ": .multicall needs .name: the process may have the name of a subcommand");
    }
    if (s.argument_files) |bounds| {
        if (bounds.max_bytes == 0 or bounds.max_depth == 0) @compileError("ensign: " ++ where ++ ": .argument_files that hold nothing are none; give .max_bytes and .max_depth at least 1, or leave it out");
    }
    if (i.helpCommand() != null and i.commands == null) @compileError("ensign: " ++ where ++ ": .help_command prints the help of subcommands, and there are none");
    if (i.commands) |c| {
        var names: []const []const u8 = &.{};
        if (i.helpCommand()) |h| for (.{h.name} ++ h.aliases) |name| {
            checkName(i.T, name, "help subcommand");
            names = names ++ .{name};
        };
        for (c.list) |sub| if (!sub.external) for (.{sub.name} ++ sub.aliases) |name| {
            for (names) |seen| if (std.mem.eql(u8, seen, name)) @compileError("ensign: " ++ where ++ ": subcommand " ++ name ++ " is named twice");
            names = names ++ .{name};
        };
    }
}

/// The option a relation of `part` names, which must be one: not a
/// positional, a struct of options or the subcommand field.
fn optionNamed(comptime i: Info, comptime part: Part, comptime name: []const u8, comptime relation: []const u8) Opt {
    return i.find(part, name) orelse {
        const holds = for (i.parts) |p| {
            if (std.mem.eql(u8, p.before, part.before ++ name ++ ".")) break true;
        } else false;
        @compileError("ensign: " ++ @typeName(part.T) ++ ": " ++ relation ++ " name options, and " ++ name ++ (if (holds) " holds several; name one of them, as .@\"" ++ name ++ ".x\"" else " is none"));
    };
}

/// The names that set `o` false: `no-` before each of a negatable flag's.
pub fn negations(comptime o: Opt) []const []const u8 {
    if (o.kind != .flag or !o.meta.negatable) return &.{};
    var out: []const []const u8 = &.{};
    for (.{o.long} ++ o.aliases) |name| out = out ++ .{"no-" ++ name};
    return out;
}

/// The flags the parser answers for this command.
pub fn builtins(comptime i: Info) []const spec.Flag {
    return comptime blk: {
        @setEvalBranchQuota(text.branch_quota);
        const s = i.specOf();
        var out: []const spec.Flag = &.{};
        if (s.help) |f| out = out ++ .{f};
        if (i.version()) |f| out = out ++ .{f};
        break :blk out;
    };
}

/// Whether an option of a command below, or a flag's negation, clashes with
/// a global one above or its negation.
pub fn checkBelow(comptime above: Info, comptime below: Info) void {
    comptime {
        @setEvalBranchQuota(text.branch_quota);
        for (above.globals()) |g| for (below.options) |o| {
            for (.{g.long} ++ g.aliases) |a| for (.{o.long} ++ o.aliases) |b| {
                if (std.mem.eql(u8, a, b)) @compileError("ensign: " ++ @typeName(below.T) ++ ": --" ++ b ++ " hides the global option of " ++ @typeName(above.T));
            };
            for (.{g.long} ++ g.aliases) |a| for (negations(o)) |b| {
                if (std.mem.eql(u8, a, b)) @compileError("ensign: " ++ @typeName(below.T) ++ ": --" ++ b ++ ", the negation of --" ++ b["no-".len..] ++ ", hides the global option of " ++ @typeName(above.T));
            };
            for (negations(g)) |a| for (.{o.long} ++ o.aliases) |b| {
                if (std.mem.eql(u8, a, b)) @compileError("ensign: " ++ @typeName(below.T) ++ ": --" ++ b ++ " hides the negation of the global option --" ++ a["no-".len..] ++ " of " ++ @typeName(above.T));
            };
            if (g.short != null and g.short == o.short) @compileError("ensign: " ++ @typeName(below.T) ++ ": -" ++ .{g.short.?} ++ " hides the global option of " ++ @typeName(above.T));
        };
        // The flags the command below answers itself are its names too.
        for (above.globals()) |g| for (builtins(below)) |f| {
            for (.{g.long} ++ g.aliases ++ negations(g)) |a| {
                if (std.mem.eql(u8, a, f.long)) @compileError("ensign: " ++ @typeName(below.T) ++ ": its --" ++ f.long ++ " flag hides the global option of " ++ @typeName(above.T));
            }
            if (g.short != null and g.short == f.short) @compileError("ensign: " ++ @typeName(below.T) ++ ": its -" ++ .{g.short.?} ++ " flag hides the global option of " ++ @typeName(above.T));
        };
    }
}

test "info reads options, positionals and subcommands" {
    const Build = struct {
        release: bool = false,
        files: []const []const u8 = &.{},
        pub const spec: @import("spec.zig").Spec(@This()) = .{ .options = .{ .files = .{ .positional = true } } };
    };
    const T = struct {
        verbose: u8 = 0,
        dry_run: bool = true,
        name: []const u8,
        command: union(enum) { build: Build, stop },
        pub const spec: @import("spec.zig").Spec(@This()) = .{ .options = .{ .verbose = .{ .count = true, .short = 'v' } } };
    };
    const i = comptime info(T);
    try std.testing.expectEqual(3, i.options.len);
    try std.testing.expectEqual(Kind.count, i.options[0].kind);
    try std.testing.expectEqualStrings("dry-run", i.options[1].long);
    try std.testing.expect(i.options[1].shows_negation);
    try std.testing.expect(i.options[2].required);
    try std.testing.expectEqualStrings("NAME", i.options[2].value_name);
    try std.testing.expectEqual(2, i.commands.?.list.len);
    const b = comptime info(Build);
    try std.testing.expectEqual(Kind.list, b.positionals[0].kind);
    try std.testing.expectEqualStrings("FILES", b.positionals[0].value_name);
}
