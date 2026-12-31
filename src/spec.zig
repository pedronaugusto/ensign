//! The declaration a program writes beside its arguments type: what each
//! field is called on the command line, its help, and the command's text.
const std = @import("std");
const text = @import("text.zig");
const completer = @import("completer.zig");

/// What a shell completes for an option's value or a positional.
pub const Hint = enum {
    /// Nothing beyond enum values: the value is free text.
    none,
    /// A path to a file.
    file,
    /// A path to a directory.
    directory,
    /// The name of a program on the search path.
    command,
};

/// What help says of one value of an enum.
pub const Value = struct {
    /// The value as the command line spells it: the tag with `_` written `-`.
    name: []const u8,
    help: []const u8 = "",
    /// Further words read as this value, shown beside it: the line of help it
    /// has names them.
    aliases: []const []const u8 = &.{},
    /// Further words read as it and shown nowhere: a name the value used to
    /// have.
    hidden_aliases: []const []const u8 = &.{},
};

/// One field's command-line spelling and help. The field's type says what it
/// takes: a `[]const T` a value each time it is given, a `[N]T` N values at
/// once, `--at 3 4`.
pub const Option = struct {
    /// One line or a paragraph; help wraps it to the terminal.
    help: []const u8 = "",
    /// What there is to say beyond `help`: shown under it by `--help` and the
    /// manual, and left out by `-h`.
    details: []const u8 = "",
    /// `-x`: an ASCII letter or digit.
    short: ?u8 = null,
    /// The long name; the field name with `_` written `-` when null.
    long: ?[]const u8 = null,
    /// Further long names that set the same field, shown beside the long name.
    aliases: []const []const u8 = &.{},
    /// Further long names that set it and are shown nowhere: a name the
    /// option used to have.
    hidden_aliases: []const []const u8 = &.{},
    /// The value's name in help and errors; the long name in capitals when null.
    /// An array's may name each of its values, with a space between: "X Y".
    value_name: ?[]const u8 = null,
    /// For an enum: the help and the aliases of its values, each by name. Help
    /// then lists every value on a line of its own, and shells that describe
    /// what they offer show it. A name the enum does not have does not compile.
    values: []const Value = &.{},
    /// For an enum: its values and their aliases are read in any case, `Always`
    /// and `ALWAYS` as `always`. The letters are ASCII's, as names are.
    ignore_case: bool = false,
    /// A variable read when the command line does not give the option:
    /// the command line wins over it, and it wins over the default.
    env: ?[]const u8 = null,
    /// Taken by position instead of by name, in declaration order.
    positional: bool = false,
    /// An integer counting how often the option is given, as `-vvv`.
    count: bool = false,
    /// Also accepted after any subcommand below this command. Its value
    /// stays in this command's field.
    global: bool = false,
    /// Parsed, but absent from help and completions.
    hidden: bool = false,
    /// What to use in its place, as `use --output`: the option is hidden, still
    /// read, and a use of it is a warning (`Options.warnings`), which
    /// `parseOrExit` prints: `'--out' is deprecated: use --output`.
    deprecated: ?[]const u8 = null,
    /// It is the whole of what its command is given: a second option, a
    /// positional or a subcommand beside it on the command line is a
    /// conflict, and no required group is asked for. For what replaces the
    /// command's work, as `--list` does.
    alone: bool = false,
    /// Help does not show the default.
    hide_default: bool = false,
    /// Help, the manual and a missing option's message do not name the
    /// variable of `env`.
    hide_env: bool = false,
    /// For a boolean: `--no-<long>` sets it false.
    negatable: bool = true,
    /// For a list: one argument can hold several values, split at this byte.
    /// For an array: one argument holds all of them, with this byte between.
    delimiter: ?u8 = null,
    /// For a list: the fewest values it takes when it is given at all. A list
    /// without a default has to be given.
    least: usize = 0,
    /// For a list: the most values it takes.
    most: ?usize = null,
    /// What a shell completes for the value.
    hint: Hint = .none,
    /// The program answers the completion of the value: the script asks it
    /// with the words typed. Overrides `hint`, enum values and a completer
    /// the value's type declares.
    complete: ?completer.Completer = null,
    /// The heading it is listed under in help; "Options" when null, and
    /// "Arguments" for a positional. `Spec.groups` orders and explains them.
    section: ?[]const u8 = null,
    /// For the last positional, a list of text: from the first argument this
    /// command does not read as one of its options, every argument as it is,
    /// dashes and `--` included, as a program that wraps another passes them
    /// on (`bay build -Doptimize=ReleaseSafe`). A `--` before them is dropped.
    raw: bool = false,
};

/// How a command names the options of a struct it holds as a field, which
/// other commands may hold too. The struct is options and positionals alone,
/// with a `Spec` of its own that spells them and gives their relations; they
/// stand among the command's, where the field does.
pub const Shared = struct {
    /// Before the long name of each option: "db-" makes `--db-host` of
    /// `host`. An option has no short name then, so that a command can hold
    /// one struct twice.
    prefix: []const u8 = "",
    /// Before the name of each variable an option reads: "DB_" makes
    /// `DB_HOST` of `HOST`.
    env_prefix: []const u8 = "",
    /// The heading its options stand under in help, but for those that name
    /// one themselves.
    section: ?[]const u8 = null,
};

/// A subcommand's spelling and its line in its parent's help.
pub const Command = struct {
    /// The line in the parent's command list; the subcommand's `about`
    /// when empty.
    help: []const u8 = "",
    /// The name; the tag with `_` written `-` when null.
    name: ?[]const u8 = null,
    /// Further names that select it, shown beside the name.
    aliases: []const []const u8 = &.{},
    /// Further names that select it and are shown nowhere.
    hidden_aliases: []const []const u8 = &.{},
    /// Selectable, but absent from help and completions.
    hidden: bool = false,
    /// What to use in its place: as `Option.deprecated`.
    deprecated: ?[]const u8 = null,
    /// The heading it is listed under in its parent's help; "Commands" when
    /// null. `Spec.groups` orders and explains them.
    section: ?[]const u8 = null,
};

/// A heading of a command's options or subcommands in help, which their
/// `section` names.
pub const Group = struct {
    heading: []const u8,
    /// A line or a paragraph under the heading.
    help: []const u8 = "",
};

/// The bounds of the files a command line may take arguments from. Neither has
/// a default: how much to read is the program's to say.
pub const ArgumentFiles = struct {
    /// The most bytes all the files of one command line hold together.
    max_bytes: usize,
    /// How deep a file may name another: 1 lets only the command line name them.
    max_depth: usize,
};

/// The payload of a subcommand that takes any name no other subcommand has,
/// with every argument after the name as it is: commands the program finds at
/// run time, as git's and cargo's external commands are. Its `Command.name`
/// is how help shows it, such as `<step>`. A command has at most one.
pub const External = struct {
    /// The name given.
    name: []const u8,
    /// Every argument after the name, as given.
    args: []const []const u8 = &.{},
};

/// A command line shown in help, with what it does.
pub const Example = struct {
    command: []const u8,
    help: []const u8 = "",
};

/// A titled block of text at the end of help.
pub const Section = struct {
    heading: []const u8,
    body: []const u8,
};

/// A flag the parser answers itself: `--help` or `--version`.
pub const Flag = struct {
    /// A letter or digit, then letters, digits, `-`, `_`, `.` or `+`.
    long: []const u8,
    /// `-x`: an ASCII letter or digit, or `?`.
    short: ?u8 = null,
};

/// The declaration of a command whose arguments are `T`: a struct whose
/// fields are its options and positionals, structs of options it shares with
/// other commands (`Shared`), and at most one tagged union (or
/// optional tagged union) whose variants are its subcommands. A type declares
/// it as `pub const spec: ensign.Spec(@This()) = .{ ... };`; a type without one
/// takes every default.
pub fn Spec(comptime T: type) type {
    return struct {
        /// The program's name at the root; ignored below it, where a
        /// command's name is its tag's.
        name: ?[]const u8 = null,
        /// Printed by `--version`; there is no `--version` without one.
        version: ?[]const u8 = null,
        /// One line: what the command does.
        about: []const u8 = "",
        /// Paragraphs below the usage line.
        description: []const u8 = "",
        /// Paragraphs after the description, which `--help` and the manual
        /// show and `-h` leaves out.
        details: []const u8 = "",
        /// What the usage line says after the command's name, in place of
        /// what the declaration generates: `[options] <FROM> <TO>`. Several
        /// are a line each, for a command that is used in several ways.
        usage: []const []const u8 = &.{},
        /// Given no argument at all, the command answers with its help, where
        /// it would go on with every default or name what is missing. Nobody
        /// asked for it, so `parseOrExit` writes it to standard error and
        /// exits with status 2.
        help_when_empty: bool = false,
        /// Each field's spelling, keyed by field name: an `Option`, or a
        /// `Shared` for a struct of options.
        options: Options(T) = .{},
        /// Each subcommand's spelling, keyed by tag.
        commands: Commands(T) = .{},
        /// Groups of options of which the command line may give at most one.
        /// A value from the environment is dropped when the command line
        /// gives another option of its group.
        conflicts: []const []const Field(T) = &.{},
        /// Options that need others: when `option` is given, by the command
        /// line or the environment, each of `needs` must be given too.
        requires: []const Requires(T) = &.{},
        /// Groups of options of which the command line or the environment
        /// must give at least one. A group also in `conflicts` takes exactly
        /// one, whether the command line, the environment or `implies` gives it.
        required_groups: []const []const Field(T) = &.{},
        /// Values an option sets when it is given: each field of `sets` that
        /// is not null, unless the command line or the environment gives that
        /// field itself. The command line wins over the environment, the
        /// environment over an implied value, and that over the default.
        implies: []const Implies(T) = &.{},
        /// The value an option takes when it is given without one:
        /// `.bare = .{ .color = .always }` reads `--color` as
        /// `--color=always`. Such an option takes a value only when it is
        /// attached, `--color=never` or `-cnever`; the next argument is never
        /// its value. For options of one value.
        bare: Partial(T) = .{},
        /// The headings of options and subcommands in the order help shows
        /// them, after those that name none. With any declared, a `section`
        /// that is not among them does not compile. Empty, the headings are
        /// shown in the order the fields first name them.
        groups: []const Group = &.{},
        examples: []const Example = &.{},
        sections: []const Section = &.{},
        /// The help flag; null leaves `--help` to the program.
        help: ?Flag = .{ .long = "help", .short = 'h' },
        /// A subcommand that prints help: `tool help` this command's, and
        /// `tool help remote add` that of the command the names after it
        /// reach. `.help_command = .{}` calls it `help`. Null, there is none,
        /// and the name is the program's to give.
        help_command: ?Command = null,
        /// At the root: a process started under the name of one of its
        /// subcommands, by a link to the program, runs that one: `ls -a` reads
        /// as `box ls -a`. For `parseArgs` and `parseOrExit`, which see the name.
        multicall: bool = false,
        /// At the root: `@path` where an option, a command or a positional
        /// stands is replaced by the lines of that file, one argument a line,
        /// with no quotes and no comments. An option's value, an argument
        /// after `--` and one passed on as given are never read so. The
        /// arguments borrow what is read, which `free` does not release: give
        /// `parse` an arena, as `parseOrExit` and `parseArgs` do. Null, a
        /// leading `@` means nothing.
        argument_files: ?ArgumentFiles = null,
        /// The version flag, when `version` is set; null leaves it to the program.
        version_flag: ?Flag = .{ .long = "version", .short = 'V' },
    };
}

/// The fields of `T` a spec may name, and those of a struct of options it
/// holds, by the field that holds it: `.@"db.host"`.
pub fn Field(comptime T: type) type {
    @setEvalBranchQuota(text.branch_quota);
    const fields = @typeInfo(T).@"struct";
    const held = for (fields.field_types) |F| {
        if (isShared(F)) break true;
    } else false;
    if (!held) return std.meta.FieldEnum(T);
    const names = fieldNames(T, "");
    const Tag = std.math.IntFittingRange(0, names.len - 1);
    var values: [names.len]Tag = undefined;
    for (&values, 0..) |*v, n| v.* = n;
    const final = values;
    return @Enum(Tag, .exhaustive, names, &final);
}

/// Each field of `T` after `before`, the ones of a struct of options after it.
fn fieldNames(comptime T: type, comptime before: []const u8) []const [:0]const u8 {
    const fields = @typeInfo(T).@"struct";
    var out: []const [:0]const u8 = &.{};
    for (fields.field_names, fields.field_types) |name, F| {
        out = out ++ .{before ++ name};
        if (isShared(F)) out = out ++ fieldNames(F, before ++ name ++ ".");
    }
    return out;
}

/// An option of `T` that needs others.
pub fn Requires(comptime T: type) type {
    return struct {
        option: Field(T),
        /// Each must be given whenever `option` is.
        needs: []const Field(T),
        /// The rule holds only while each option named here has the value
        /// given, whatever gave it: `.when = .{ .mode = .remote }` with
        /// `.option = .mode` asks for `needs` beside `--mode=remote` alone.
        when: Partial(T) = .{},
    };
}

/// The values an option of `T` sets when it is given.
pub fn Implies(comptime T: type) type {
    return struct {
        option: Field(T),
        /// A value for any option; null leaves it alone.
        sets: Partial(T) = .{},
    };
}

/// A struct with an optional value for each field of `T` but its subcommand
/// field and the structs of options it holds, each null by default.
pub fn Partial(comptime T: type) type {
    @setEvalBranchQuota(text.branch_quota);
    const fields = @typeInfo(T).@"struct";
    var names: [fields.field_names.len][:0]const u8 = undefined;
    var types: [fields.field_names.len]type = undefined;
    var attrs: [fields.field_names.len]std.lang.Type.Struct.FieldAttributes = undefined;
    var len: usize = 0;
    for (fields.field_names, fields.field_types) |name, F| {
        if (isCommands(F) or isShared(F)) continue;
        const none: ?F = null;
        names[len] = name;
        types[len] = ?F;
        attrs[len] = .{ .default_value_ptr = &none };
        len += 1;
    }
    const final_names = names[0..len].*;
    const final_types = types[0..len].*;
    const final_attrs = attrs[0..len].*;
    return @Struct(.auto, null, &final_names, &final_types, &final_attrs);
}

/// A struct with an `Option` for each field of `T` but its subcommand field,
/// and a `Shared` for a struct of options.
pub fn Options(comptime T: type) type {
    @setEvalBranchQuota(text.branch_quota);
    const fields = @typeInfo(T).@"struct";
    var names: [fields.field_names.len][:0]const u8 = undefined;
    var types: [fields.field_names.len]type = undefined;
    var attrs: [fields.field_names.len]std.lang.Type.Struct.FieldAttributes = undefined;
    var len: usize = 0;
    for (fields.field_names, fields.field_types) |name, F| {
        if (isCommands(F)) continue;
        names[len] = name;
        types[len] = if (isShared(F)) Shared else Option;
        attrs[len] = .{ .default_value_ptr = if (isShared(F)) &Shared{} else &Option{} };
        len += 1;
    }
    const final_names = names[0..len].*;
    const final_types = types[0..len].*;
    const final_attrs = attrs[0..len].*;
    return @Struct(.auto, null, &final_names, &final_types, &final_attrs);
}

/// A struct with a `Command` for each variant of `T`'s subcommand union.
pub fn Commands(comptime T: type) type {
    @setEvalBranchQuota(text.branch_quota);
    const fields = @typeInfo(T).@"struct";
    for (fields.field_types) |F| {
        if (!isCommands(F)) continue;
        const variants = @typeInfo(Unwrapped(F)).@"union";
        const default: Command = .{};
        return @Struct(.auto, null, variants.field_names, &@splat(Command), &@splat(.{ .default_value_ptr = &default }));
    }
    return struct {};
}

/// Whether a field of this type holds subcommands: a tagged union or an
/// optional one, unless the union reads itself as one value (it declares
/// `ensign_value`).
pub fn isCommands(comptime F: type) bool {
    return switch (@typeInfo(Unwrapped(F))) {
        .@"union" => |u| u.tag_type != null and !@hasDecl(Unwrapped(F), "ensign_value"),
        else => false,
    };
}

/// Whether a field of this type holds options the command shares: a struct
/// that is no value, neither one of aegis's (`aegis_scalar`) nor one that reads
/// itself (`ensign_value`).
pub fn isShared(comptime F: type) bool {
    return switch (@typeInfo(F)) {
        .@"struct" => |s| !s.is_tuple and s.layout != .@"packed" and !@hasDecl(F, "ensign_value") and !@hasDecl(F, "aegis_scalar"),
        else => false,
    };
}

/// `F` without one level of optional.
pub fn Unwrapped(comptime F: type) type {
    return switch (@typeInfo(F)) {
        .optional => |o| o.child,
        else => F,
    };
}

test "a spec names fields and variants" {
    const Run = struct { fast: bool = false };
    const T = struct {
        level: u8 = 0,
        command: ?union(enum) { run: Run, stop },
    };
    const s: Spec(T) = .{ .options = .{ .level = .{ .short = 'l' } }, .commands = .{ .run = .{ .aliases = &.{"r"} } } };
    try std.testing.expectEqual(@as(?u8, 'l'), s.options.level.short);
    try std.testing.expectEqualStrings("r", s.commands.run.aliases[0]);
    try std.testing.expect(!@hasField(Options(T), "command"));
    try std.testing.expect(isCommands(@FieldType(T, "command")));
}

test "a spec names the fields of a struct of options by the field that holds it" {
    const Db = struct { host: []const u8 = "", port: u16 = 0 };
    const T = struct { json: bool = false, db: Db = .{}, at: ?u8 = null };
    try std.testing.expectEqual(5, @typeInfo(Field(T)).@"enum".field_names.len);
    const s: Spec(T) = .{
        .options = .{ .db = .{ .prefix = "db-" } },
        .conflicts = &.{&.{ .json, .@"db.host" }},
    };
    try std.testing.expectEqualStrings("db-", s.options.db.prefix);
    try std.testing.expect(!@hasField(Partial(T), "db"));
}
