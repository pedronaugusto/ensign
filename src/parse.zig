//! The command line read against a declaration, one argument at a time.
//! Every command of the declaration is a `Frame` type the compiler builds:
//! its names are tables known at compile time, and each option's code is
//! its own branch.
const std = @import("std");
const model = @import("model.zig");
const spec = @import("spec.zig");
const text = @import("text.zig");
const kinds = @import("kinds.zig");
const value = @import("value.zig");
const help = @import("help.zig");
const outline = @import("outline.zig");
const origin = @import("origin.zig");
const files = @import("files.zig");
const lookup = @import("lookup.zig");
const diagnostic = @import("diagnostic.zig");
const completer = @import("completer.zig");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Diagnostic = diagnostic.Diagnostic;
const Page = diagnostic.Page;
const Warning = diagnostic.Warning;

/// What parsing can fail with. Each error but `OutOfMemory` and `Canceled` fills the
/// `Diagnostic` when one is given.
pub const Error = error{
    /// An option no command in reach declares.
    UnknownOption,
    /// A subcommand name the command does not have.
    UnknownCommand,
    /// An argument past the last positional, or past the most values it takes.
    UnexpectedArgument,
    /// An option that takes a value came last, or a list has fewer values than
    /// it takes.
    MissingValue,
    /// A flag or count was written `--name=value`, or an option's list has more
    /// values than it takes.
    UnexpectedValue,
    /// A value that does not parse as the option's type.
    InvalidValue,
    /// A required option neither the command line nor the environment gave:
    /// one with no default, one another option needs, or one of a required
    /// group.
    MissingOption,
    /// A required positional is missing.
    MissingArgument,
    /// A required subcommand is missing.
    MissingCommand,
    /// Two options of one conflict group were given on the command line, or
    /// two of a required group that takes exactly one were given at all.
    Conflict,
    /// A file named by `@path` could not be read, or passes the bounds of
    /// `argument_files`.
    ArgumentFile,
    /// Reading such a file was canceled.
    Canceled,
    OutOfMemory,
};

/// What the parser answers itself, besides errors.
const Request = error{ HelpRequested, VersionRequested };

/// What parsing reads beside the arguments, and where it says why they were
/// refused.
pub fn Options(comptime T: type) type {
    return struct {
        /// The program's name in help and messages; the declaration's `name`
        /// when null, and then "program".
        name: ?[]const u8 = null,
        /// Where options with `env` look when the command line does not give them.
        environ: ?*const std.process.Environ.Map = null,
        /// What the files `argument_files` allows are read with; without it
        /// they are refused.
        io: ?std.Io = null,
        /// Filled when parsing fails.
        diagnostic: ?*Diagnostic = null,
        /// Filled when the arguments parse: what gave each field its value.
        origins: ?*origin.Origins(T) = null,
        /// Each deprecated option and subcommand that is used is added, once;
        /// null, nothing is said of them. The list is allocated as those of
        /// the arguments are, and the caller releases it, also when parsing fails.
        warnings: ?*std.ArrayList(Warning) = null,
    };
}

/// `--help` was given: the program shows this page and exits successfully.
pub const Help = struct {
    page: *const Page,
    program: []const u8,
    /// It was asked for by the short flag, which leaves the `details` out.
    brief: bool = false,
    /// Somebody asked. False where a command that declares `help_when_empty`
    /// was given nothing: the program writes the page to standard error and
    /// exits as for a mistake.
    asked: bool = true,

    pub fn write(h: Help, w: *Writer, style: text.Style) Writer.Error!void {
        return (if (h.brief) h.page.writeBrief else h.page.writeHelp)(w, h.program, style);
    }
};

/// `--version` was given: the program shows this and exits successfully.
pub const Version = struct {
    program: []const u8,
    version: []const u8,

    pub fn write(v: Version, w: *Writer) Writer.Error!void {
        try text.writeEscaped(w, v.program);
        try w.print(" {s}\n", .{v.version});
    }
};

/// The arguments, or a request the parser answered.
pub fn Outcome(comptime T: type) type {
    return union(enum) {
        parsed: T,
        help: Help,
        version: Version,
        /// A completion script asked the program to complete a value
        /// (`ENSIGN_COMPLETE` was set): only `parseArgs` returns it.
        complete: completer.Request,
    };
}

/// A slice of arguments, without the program's name.
pub const Slice = struct {
    args: []const []const u8,
    index: usize = 0,

    pub fn next(s: *Slice) ?[]const u8 {
        if (s.index == s.args.len) return null;
        defer s.index += 1;
        return s.args[s.index];
    }
};

/// Parses the arguments `cursor.next()` gives into a `T`. Text values
/// borrow from the arguments and from the environment; lists are allocated
/// with `gpa` and released with `free`.
pub fn parseFrom(comptime T: type, gpa: Allocator, cursor: anytype, options: Options(T)) Error!Outcome(T) {
    const s = comptime model.declared(T);
    var st: State = .{
        .gpa = gpa,
        .environ = options.environ,
        .diagnostic = options.diagnostic,
        .warnings = options.warnings,
        .program = options.name orelse s.name orelse "program",
    };
    if (comptime s.argument_files) |bounds| {
        var reader: files.Cursor(@TypeOf(cursor), bounds) = .{ .inner = cursor, .gpa = gpa, .io = options.io };
        return parseRoot(T, &st, &reader, options.origins);
    }
    return parseRoot(T, &st, cursor, options.origins);
}

fn parseRoot(comptime T: type, st: *State, cursor: anytype, origins: ?*origin.Origins(T)) Error!Outcome(T) {
    var out: T = defaults(T);
    var root: Frame(&.{T}, &.{}, void) = .{ .out = &out, .parent = {}, .origins = origins };
    root.run(st, cursor) catch |err| switch (err) {
        error.HelpRequested => return .{ .help = .{ .page = st.page.?, .program = st.program, .brief = st.brief, .asked = st.asked } },
        error.VersionRequested => return .{ .version = .{ .program = st.program, .version = st.version } },
        else => |e| return e,
    };
    return .{ .parsed = out };
}

const State = struct {
    gpa: Allocator,
    environ: ?*const std.process.Environ.Map,
    diagnostic: ?*Diagnostic,
    program: []const u8,
    warnings: ?*std.ArrayList(Warning),
    page: ?*const Page = null,
    version: []const u8 = "",
    brief: bool = false,
    asked: bool = true,

    /// Adds a warning of `used`, which the command at `page` declares.
    fn warn(st: *State, page: *const Page, used: []const u8, env: ?[]const u8, instead: []const u8) error{OutOfMemory}!void {
        const list = st.warnings orelse return;
        try list.append(st.gpa, .{ .page = page, .program = st.program, .used = used, .env = env, .instead = instead });
    }

    fn fail(st: *State, err: Error, d: Diagnostic) Error {
        if (st.diagnostic) |out| {
            out.* = d;
            out.page = st.page;
            out.program = st.program;
        }
        return err;
    }
};

/// The two-byte spelling of each short option, for messages.
const dashes: [256][2]u8 = blk: {
    var out: [256][2]u8 = undefined;
    for (&out, 0..) |*d, c| d.* = .{ '-', c };
    break :blk out;
};

/// A value of `T` holding every default; a field without one is set later
/// or the parse fails.
fn defaults(comptime T: type) T {
    @setEvalBranchQuota(text.branch_quota);
    var out: T = undefined;
    const fields = @typeInfo(T).@"struct";
    inline for (fields.field_names, fields.field_types, fields.field_attrs) |name, F, attrs| {
        if (attrs.defaultValue(F)) |d| {
            @field(out, name) = d;
        } else if (comptime spec.isShared(F)) {
            @field(out, name) = defaults(F);
        } else if (@typeInfo(F) == .optional) {
            @field(out, name) = null;
        }
    }
    return out;
}

/// Releases the lists the parser allocated in `v`, and in its subcommand's.
pub fn free(comptime T: type, gpa: Allocator, v: *const T) void {
    @setEvalBranchQuota(text.branch_quota);
    const i = comptime model.info(T);
    inline for (i.options ++ i.positionals) |o| {
        if (o.kind == .list) freeList(o, gpa, model.reach(o.path, v).*);
    }
    freeCommand(T, gpa, v);
}

/// Releases the lists of `v`'s subcommand, if it has one.
fn freeCommand(comptime T: type, gpa: Allocator, v: *const T) void {
    const commands = comptime model.info(T).commands;
    if (commands) |c| {
        const u = if (c.optional) (@field(v, c.field) orelse return) else @field(v, c.field);
        switch (u) {
            inline else => |*payload| if (@TypeOf(payload.*) == spec.External) {
                if (payload.args.len != 0) gpa.free(payload.args);
            } else if (@TypeOf(payload.*) != void) free(@TypeOf(payload.*), gpa, payload),
        }
    }
}

/// The names of a command's subcommands, aliases among them, each to its
/// variant's position; the help subcommand's to the position after the last.
fn Commands(comptime info: model.Info) type {
    @setEvalBranchQuota(text.branch_quota);
    var kvs: []const lookup.Entry = &.{};
    if (info.commands) |c| {
        for (c.list, 0..) |sub, n| if (!sub.external) for (.{sub.name} ++ sub.aliases) |name| {
            kvs = kvs ++ .{.{ name, n }};
        };
        if (info.helpCommand()) |h| for (.{h.name} ++ h.aliases) |name| {
            kvs = kvs ++ .{.{ name, c.list.len }};
        };
    }
    return lookup.Table(kvs);
}

fn unknownCommand(comptime info: model.Info, st: *State, arg: []const u8) Error {
    @setEvalBranchQuota(text.branch_quota);
    var nearest: text.Nearest = .{ .typed = arg };
    inline for (info.commands.?.list) |sub| if (!sub.meta.hidden and !sub.external) {
        inline for (.{sub.name} ++ sub.meta.aliases) |name| nearest.consider(name);
    };
    if (comptime info.helpCommand()) |h| if (!h.meta.hidden) nearest.consider(h.name);
    return st.fail(error.UnknownCommand, .{ .problem = .unknown_command, .argument = arg, .suggestion = nearest.best });
}

/// Answers the help subcommand of the command `chain` ends at: asks for the
/// page of the command the arguments left name below it.
fn helpBelow(comptime chain: []const type, comptime names: []const []const u8, st: *State, cursor: anytype) (Error || Request)!void {
    const info = comptime model.info(chain[chain.len - 1]);
    st.page = &help.Pages(chain, names).page;
    const arg = cursor.next() orelse return error.HelpRequested;
    const commands = comptime info.commands;
    if (commands) |c| {
        const index = Commands(info).get(arg) orelse return unknownCommand(info, st, arg);
        switch (index) {
            inline 0...c.list.len - 1 => |i| {
                const sub = c.list[i];
                if (sub.external) unreachable else return helpBelow(chain ++ .{sub.Arguments()}, names ++ .{sub.name}, st, cursor); // unreachable: the table holds no external variant
            },
            // The help subcommand's own name: the page that lists it.
            else => return error.HelpRequested,
        }
    }
    return st.fail(error.UnexpectedArgument, .{ .problem = .unexpected_argument, .argument = arg });
}

fn freeList(comptime o: model.Opt, gpa: Allocator, list: o.Field) void {
    if (list.len == 0) return;
    if (o.default()) |d| if (d.ptr == list.ptr) return;
    gpa.free(list);
}

/// Whether `C`, a pointer to a cursor, reads files of arguments.
fn reads(comptime C: type) bool {
    return @hasDecl(@typeInfo(C).pointer.child, "include");
}

/// A command with its arguments struct `C`, the last of `chain`, below the
/// frames of `Parent`.
fn Frame(comptime chain: []const type, comptime names: []const []const u8, comptime Parent: type) type {
    return struct {
        const Self = @This();
        const C = chain[chain.len - 1];
        const info = model.info(C);
        const s = info.specOf();
        const Pg = help.Pages(chain, names);
        const n_options = info.options.len;

        out: *C,
        parent: if (Parent == void) void else *Parent,
        origins: ?*origin.Origins(C),
        /// Options the command line gave.
        seen: std.bit_set.Static(n_options) = .empty,
        /// Options the command line or the environment gave.
        given: std.bit_set.Static(n_options) = .empty,
        /// Options the environment gave.
        inherited: std.bit_set.Static(n_options) = .empty,
        /// List fields of `out` this frame allocated.
        owned: std.bit_set.Static(info.options.len + info.positionals.len) = .empty,
        lists: Lists = .{},
        positional: usize = 0,
        chose: bool = false,

        comptime {
            for (chain[0 .. chain.len - 1]) |Above| model.checkBelow(model.info(Above), info);
            if (chain.len != 1 and s.multicall) @compileError("ensign: " ++ @typeName(C) ++ ": .multicall is the whole program's; declare it at the root");
            if (chain.len != 1 and s.argument_files != null) @compileError("ensign: " ++ @typeName(C) ++ ": .argument_files is the whole command line's; declare it at the root");
        }

        const Lists = blk: {
            @setEvalBranchQuota(text.branch_quota);
            var field_names: []const [:0]const u8 = &.{};
            var types: []const type = &.{};
            var attrs: []const std.lang.Type.Struct.FieldAttributes = &.{};
            for (info.options ++ info.positionals) |o| {
                if (o.kind != .list) continue;
                const L = std.ArrayList(o.Value);
                const empty: L = .empty;
                field_names = field_names ++ .{o.key};
                types = types ++ .{L};
                attrs = attrs ++ .{std.lang.Type.Struct.FieldAttributes{ .default_value_ptr = &empty }};
            }
            break :blk @Struct(.auto, null, field_names, types[0..types.len], attrs[0..attrs.len]);
        };

        /// Long names and aliases, each to its option's index.
        const longs = blk: {
            @setEvalBranchQuota(text.branch_quota);
            var kvs: []const lookup.Entry = &.{};
            for (info.options) |o| for (.{o.long} ++ o.aliases) |name| {
                kvs = kvs ++ .{.{ name, o.index }};
            };
            break :blk lookup.Table(kvs);
        };

        /// The same, for the options commands below may use.
        const global_longs = blk: {
            @setEvalBranchQuota(text.branch_quota);
            var kvs: []const lookup.Entry = &.{};
            for (info.globals()) |o| for (.{o.long} ++ o.aliases) |name| {
                kvs = kvs ++ .{.{ name, o.index }};
            };
            break :blk lookup.Table(kvs);
        };

        const shorts = table(false);
        const global_shorts = table(true);

        fn table(comptime only_global: bool) [256]?u16 {
            @setEvalBranchQuota(text.branch_quota);
            var out: [256]?u16 = @splat(null);
            for (info.options) |o| {
                if (only_global and !o.meta.global) continue;
                if (o.short) |c| out[c] = o.index;
            }
            return out;
        }

        const subs = Commands(info);

        /// Whether a short option is a digit here or above, the help and
        /// version flags among them, so that `-5` cannot be read as a negative
        /// number.
        const digit_shorts = blk: {
            @setEvalBranchQuota(text.branch_quota);
            var any = false;
            for (info.options) |o| if (o.short) |c| {
                any = any or std.ascii.isDigit(c);
            };
            for (model.builtins(info)) |f| if (f.short) |c| {
                any = any or std.ascii.isDigit(c);
            };
            if (Parent != void) any = any or Parent.digit_shorts_below;
            break :blk any;
        };
        const digit_shorts_below = blk: {
            @setEvalBranchQuota(text.branch_quota);
            var any = false;
            for (info.globals()) |o| if (o.short) |c| {
                any = any or std.ascii.isDigit(c);
            };
            if (Parent != void) any = any or Parent.digit_shorts_below;
            break :blk any;
        };

        /// The last positional, when it takes the rest of the arguments as given.
        const raw: ?model.Opt = blk: {
            const n = info.positionals.len;
            break :blk if (n != 0 and info.positionals[n - 1].meta.raw) info.positionals[n - 1] else null;
        };

        /// Whether an argument this command does not read as its own begins
        /// the raw arguments: every positional before them is taken.
        fn rawNext(self: *const Self) bool {
            return raw != null and self.positional >= raw.?.index;
        }

        /// `first`, then every argument left, into the raw positional as given.
        fn takeRaw(self: *Self, st: *State, cursor: anytype, first: []const u8) Error!void {
            const p = raw.?;
            try self.append(st, p, first, null);
            while (cursor.next()) |arg| try self.append(st, p, arg, null);
        }

        fn run(self: *Self, st: *State, cursor: anytype) (Error || Request)!void {
            @setEvalBranchQuota(text.branch_quota);
            st.page = &Pg.page;
            defer inline for (@typeInfo(Lists).@"struct".field_names) |name| @field(self.lists, name).deinit(st.gpa);
            var only_positionals = false;
            var empty = s.help_when_empty;
            while (cursor.next()) |arg| {
                empty = false;
                if (only_positionals) {
                    try self.positionalArg(st, cursor, arg);
                } else if ((comptime reads(@TypeOf(cursor))) and arg.len > 1 and arg[0] == '@' and !self.rawNext()) {
                    try include(st, cursor, arg);
                } else if (std.mem.eql(u8, arg, "--")) {
                    only_positionals = true;
                } else if (std.mem.startsWith(u8, arg, "--")) {
                    try self.long(st, cursor, arg);
                } else if (arg.len > 1 and arg[0] == '-' and !negativeNumber(arg)) {
                    try self.shortCluster(st, cursor, arg);
                } else if (info.commands != null) {
                    try self.command(st, cursor, arg);
                    errdefer self.releaseCommand(st);
                    return self.finish(st);
                } else {
                    try self.positionalArg(st, cursor, arg);
                }
            }
            if (empty) {
                st.asked = false;
                return error.HelpRequested;
            }
            return self.finish(st);
        }

        /// Puts the arguments of the file `arg` names, `@path`, in its place.
        fn include(st: *State, cursor: anytype, arg: []const u8) Error!void {
            cursor.include(arg[1..]) catch |err| switch (err) {
                error.ArgumentFile => return st.fail(error.ArgumentFile, .{ .problem = .argument_file, .argument = arg, .expected = cursor.reason }),
                else => |e| return e,
            };
        }

        fn negativeNumber(arg: []const u8) bool {
            if (info.positionals.len == 0 or digit_shorts) return false;
            return std.ascii.isDigit(arg[1]) or (arg[1] == '.' and arg.len > 2 and std.ascii.isDigit(arg[2]));
        }

        fn long(self: *Self, st: *State, cursor: anytype, arg: []const u8) (Error || Request)!void {
            const eq = std.mem.findScalar(u8, arg, '=');
            const spelled = arg[0 .. eq orelse arg.len];
            const name = spelled[2..];
            const attached: ?[]const u8 = if (eq) |e| arg[e + 1 ..] else null;
            if (try self.applyLong(st, cursor, spelled, name, attached, false)) return;
            if (Parent != void) {
                if (try self.parent.applyLong(st, cursor, spelled, name, attached, true)) return;
            }
            if (s.help) |f| if (std.mem.eql(u8, name, f.long)) return self.request(st, attached, spelled, error.HelpRequested);
            if (info.version()) |f| if (std.mem.eql(u8, name, f.long)) return self.request(st, attached, spelled, error.VersionRequested);
            if (self.rawNext()) return self.takeRaw(st, cursor, arg);
            var nearest: text.Nearest = .{ .typed = spelled };
            self.considerLongs(&nearest, false);
            return st.fail(error.UnknownOption, .{ .problem = .unknown_option, .argument = spelled, .suggestion = nearest.best });
        }

        fn request(self: *Self, st: *State, attached: ?[]const u8, spelled: []const u8, comptime which: Request) (Error || Request)!void {
            _ = self;
            if (attached) |a| return st.fail(error.UnexpectedValue, .{ .problem = .unexpected_value, .option = spelled, .value = a });
            st.page = &Pg.page;
            if (which == error.VersionRequested) st.version = s.version.?;
            return which;
        }

        /// Every name a reader of this command could have meant, for a suggestion.
        fn considerLongs(self: *Self, nearest: *text.Nearest, only_global: bool) void {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.options) |o| {
                if (!o.meta.hidden and (!only_global or o.meta.global)) {
                    nearest.consider("--" ++ o.long);
                    inline for (o.meta.aliases) |alias| nearest.consider("--" ++ alias);
                    if (o.shows_negation) nearest.consider("--no-" ++ o.long);
                }
            }
            if (!only_global) inline for (comptime model.builtins(info)) |f| nearest.consider("--" ++ f.long);
            if (Parent != void) self.parent.considerLongs(nearest, true);
        }

        /// Applies `--name` when this command declares it; with `only_global`,
        /// only an option commands below may use. Asks the commands above
        /// when `only_global` and this one has none.
        fn applyLong(self: *Self, st: *State, cursor: anytype, spelled: []const u8, name: []const u8, attached: ?[]const u8, only_global: bool) Error!bool {
            const found = if (only_global) global_longs.get(name) else longs.get(name);
            if (found) |index| {
                try self.apply(st, cursor, index, spelled, attached, false);
                return true;
            }
            if (std.mem.startsWith(u8, name, "no-")) if (if (only_global) global_longs.get(name[3..]) else longs.get(name[3..])) |index| {
                if (isNegatable(index)) {
                    try self.apply(st, cursor, index, spelled, attached, true);
                    return true;
                }
            };
            if (only_global and Parent != void) return self.parent.applyLong(st, cursor, spelled, name, attached, true);
            return false;
        }

        fn isNegatable(index: u16) bool {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.options) |o| {
                if (o.index == index) return o.kind == .flag and o.meta.negatable;
            }
            return false;
        }

        fn shortCluster(self: *Self, st: *State, cursor: anytype, arg: []const u8) (Error || Request)!void {
            var k: usize = 1;
            while (k < arg.len) : (k += 1) {
                const c = arg[k];
                const rest = arg[k + 1 ..];
                const index = shorts[c] orelse {
                    if (Parent != void) {
                        if (try self.parent.applyShort(st, cursor, c, rest)) |took_rest| {
                            if (took_rest) return;
                            continue;
                        }
                    }
                    if (s.help) |f| if (f.short == c) {
                        st.brief = true;
                        return self.request(st, null, "", error.HelpRequested);
                    };
                    if (info.version()) |f| if (f.short == c) return self.request(st, null, "", error.VersionRequested);
                    if (k == 1 and self.rawNext()) return self.takeRaw(st, cursor, arg);
                    return st.fail(error.UnknownOption, .{ .problem = .unknown_option, .argument = &dashes[c] });
                };
                if (try self.applyShortIndex(st, cursor, index, c, rest)) return;
            }
        }

        /// Applies the global short option `c` of this command or one above;
        /// null when none has it, else whether it took the rest of the cluster.
        fn applyShort(self: *Self, st: *State, cursor: anytype, c: u8, rest: []const u8) Error!?bool {
            if (global_shorts[c]) |index| return try self.applyShortIndex(st, cursor, index, c, rest);
            if (Parent != void) return self.parent.applyShort(st, cursor, c, rest);
            return null;
        }

        /// Applies short option `c`; returns whether it took the rest of the cluster.
        fn applyShortIndex(self: *Self, st: *State, cursor: anytype, index: u16, c: u8, rest: []const u8) Error!bool {
            if (!takesValue(index)) {
                try self.apply(st, cursor, index, &dashes[c], null, false);
                return false;
            }
            const attached: ?[]const u8 = if (rest.len == 0) null else if (rest[0] == '=') rest[1..] else rest;
            try self.apply(st, cursor, index, &dashes[c], attached, false);
            return true;
        }

        fn takesValue(index: u16) bool {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.options) |o| {
                if (o.index == index) return o.takesValue();
            }
            return false;
        }

        fn apply(self: *Self, st: *State, cursor: anytype, index: u16, spelled: []const u8, attached: ?[]const u8, negated: bool) Error!void {
            if (n_options == 0) unreachable else switch (index) { // unreachable: an index comes from this command's tables, which are empty without options
                inline 0...n_options - 1 => |i| try self.applyOption(st, cursor, info.options[i], spelled, attached, negated),
                else => unreachable, // unreachable: the tables hold only this command's option indices
            }
        }

        fn applyOption(self: *Self, st: *State, cursor: anytype, comptime o: model.Opt, spelled: []const u8, attached: ?[]const u8, negated: bool) Error!void {
            if (o.meta.deprecated) |instead| if (!self.seen.isSet(o.index)) try st.warn(&Pg.page, "--" ++ o.long, null, instead);
            self.seen.set(o.index);
            self.given.set(o.index);
            switch (o.kind) {
                .flag => {
                    if (negated) {
                        if (attached) |a| return st.fail(error.UnexpectedValue, .{ .problem = .unexpected_value, .option = spelled, .value = a });
                        model.reach(o.path, self.out).* = false;
                    } else if (attached) |a| {
                        model.reach(o.path, self.out).* = value.boolean(a) orelse return invalid(st, o, a, null);
                    } else model.reach(o.path, self.out).* = true;
                },
                .count => {
                    if (attached) |a| return st.fail(error.UnexpectedValue, .{ .problem = .unexpected_value, .option = spelled, .value = a });
                    model.reach(o.path, self.out).* +|= 1;
                },
                .several => model.reach(o.path, self.out).* = try several(st, cursor, o, attached),
                .single, .list => {
                    if (o.bare) if (attached == null) {
                        model.reach(o.path, self.out).* = comptime info.bareValue(o);
                        return;
                    };
                    const bytes = attached orelse cursor.next() orelse return missingValue(st, o);
                    if (o.kind == .single) {
                        model.reach(o.path, self.out).* = try one(st, o, bytes, null);
                    } else try self.append(st, o, bytes, null);
                },
            }
        }

        /// The values one occurrence of `o` takes, the first of which may be attached.
        fn several(st: *State, cursor: anytype, comptime o: model.Opt, attached: ?[]const u8) Error![o.count]o.Value {
            var first = attached;
            var out: [o.count]o.Value = undefined;
            if (o.meta.delimiter != null) {
                const bytes = first orelse cursor.next() orelse return missingValue(st, o);
                try split(st, o, bytes, null, &out);
                return out;
            }
            for (&out) |*v| {
                const bytes = first orelse cursor.next() orelse return missingValue(st, o);
                first = null;
                v.* = try one(st, o, bytes, null);
            }
            return out;
        }

        /// The values `bytes` holds between `o`'s delimiters, as many as it takes.
        fn split(st: *State, comptime o: model.Opt, bytes: []const u8, env: ?[]const u8, out: *[o.count]o.Value) Error!void {
            const d = o.meta.delimiter.?;
            if (std.mem.countScalar(u8, bytes, d) != o.count - 1)
                return refuse(st, o, bytes, env, comptime std.fmt.comptimePrint("{d} values with '{c}' between", .{ o.count, d }));
            var parts = std.mem.splitScalar(u8, bytes, d);
            for (out) |*v| v.* = try one(st, o, parts.next().?, env);
        }

        fn missingValue(st: *State, comptime o: model.Opt) Error {
            return st.fail(error.MissingValue, .{ .problem = .missing_value, .option = comptime if (o.count == 1) display(o) else outline.spelledWithValue(o), .expected = value.expected(o.Value) });
        }

        fn one(st: *State, comptime o: model.Opt, bytes: []const u8, env: ?[]const u8) Error!o.Value {
            return switch (value.readFor(o, bytes)) {
                .value => |v| v,
                .refused => |expected| refuse(st, o, bytes, env, expected),
            };
        }

        fn invalid(st: *State, comptime o: model.Opt, bytes: []const u8, env: ?[]const u8) Error {
            return refuse(st, o, bytes, env, if (o.kind == .flag) value.expected(bool) else value.expected(o.Value));
        }

        fn refuse(st: *State, comptime o: model.Opt, bytes: []const u8, env: ?[]const u8, expected: []const u8) Error {
            const suggestion = if (comptime o.kind != .flag and kinds.of(o.Value) == .enumeration) value.suggest(o, bytes) else null;
            return st.fail(error.InvalidValue, .{ .problem = .invalid_value, .option = display(o), .value = bytes, .expected = expected, .env = env, .suggestion = suggestion });
        }

        fn append(self: *Self, st: *State, comptime o: model.Opt, bytes: []const u8, env: ?[]const u8) Error!void {
            const list = &@field(self.lists, o.key);
            if (o.meta.delimiter) |d| {
                var parts = std.mem.splitScalar(u8, bytes, d);
                while (parts.next()) |part| try list.append(st.gpa, try one(st, o, part, env));
            } else try list.append(st.gpa, try one(st, o, bytes, env));
        }

        /// How help and messages spell an option.
        fn display(comptime o: model.Opt) []const u8 {
            return if (o.positional) outline.positional(o) else "--" ++ o.long;
        }

        fn positionalArg(self: *Self, st: *State, cursor: anytype, arg: []const u8) Error!void {
            const n = info.positionals.len;
            if (n == 0) return unexpectedArgument(st, arg);
            if (self.rawNext()) return self.takeRaw(st, cursor, arg);
            return self.positionalAt(st, arg);
        }

        fn positionalAt(self: *Self, st: *State, arg: []const u8) Error!void {
            const n = info.positionals.len;
            if (self.positional >= n and info.positionals[n - 1].kind != .list) return unexpectedArgument(st, arg);
            const at: usize = @min(self.positional, n - 1);
            switch (at) {
                inline 0...n - 1 => |i| {
                    const p = info.positionals[i];
                    if (p.kind == .list) {
                        try self.append(st, p, arg, null);
                    } else {
                        model.reach(p.path, self.out).* = try one(st, p, arg, null);
                        self.positional += 1;
                    }
                },
                else => unreachable, // unreachable: the index was clamped below the positional count
            }
        }

        fn unexpectedArgument(st: *State, arg: []const u8) Error {
            return st.fail(error.UnexpectedArgument, .{ .problem = .unexpected_argument, .argument = arg });
        }

        fn command(self: *Self, st: *State, cursor: anytype, arg: []const u8) (Error || Request)!void {
            const c = info.commands.?;
            const index = subs.get(arg) orelse {
                if (comptime c.external()) |ext| return self.external(st, cursor, ext, arg);
                return unknownCommand(info, st, arg);
            };
            if (comptime info.helpCommand() != null) {
                if (index == c.list.len) return helpBelow(chain, names, st, cursor);
            }
            switch (index) {
                inline 0...c.list.len - 1 => |i| {
                    const sub = c.list[i];
                    if (sub.external) unreachable else { // unreachable: the table holds no external variant
                        if (sub.meta.deprecated) |instead| try st.warn(&Pg.page, sub.name, null, instead);
                        const P = sub.Arguments();
                        var payload: P = defaults(P);
                        var origins: origin.Origins(P) = .{};
                        var child: Frame(chain ++ .{P}, names ++ .{sub.name}, Self) = .{ .out = &payload, .parent = self, .origins = if (self.origins == null) null else &origins };
                        try child.run(st, cursor);
                        if (self.origins) |o| @field(o, c.field) = @unionInit(@typeInfo(@FieldType(origin.Origins(C), c.field)).optional.child, sub.tag, if (sub.Payload == void) {} else origins);
                        @field(self.out, c.field) = @unionInit(c.Union, sub.tag, if (sub.Payload == void) {} else payload);
                        self.chose = true;
                    }
                },
                else => unreachable, // unreachable: the table holds only this command's variants
            }
        }

        /// The external subcommand `ext`, named `name`, with every argument left as given.
        fn external(self: *Self, st: *State, cursor: anytype, comptime ext: model.Sub, name: []const u8) Error!void {
            const c = info.commands.?;
            var args: std.ArrayList([]const u8) = .empty;
            errdefer args.deinit(st.gpa);
            while (cursor.next()) |arg| try args.append(st.gpa, arg);
            const owned: []const []const u8 = if (args.items.len == 0) &.{} else try args.toOwnedSlice(st.gpa);
            if (self.origins) |o| @field(o, c.field) = @unionInit(@typeInfo(@FieldType(origin.Origins(C), c.field)).optional.child, ext.tag, {});
            @field(self.out, c.field) = @unionInit(c.Union, ext.tag, .{ .name = name, .args = owned });
            self.chose = true;
        }

        fn releaseCommand(self: *Self, st: *State) void {
            freeCommand(C, st.gpa, self.out);
        }

        /// What is left when the arguments end: lists, the environment,
        /// and what was required.
        fn finish(self: *Self, st: *State) Error!void {
            @setEvalBranchQuota(text.branch_quota);
            st.page = &Pg.page;
            errdefer self.release(st);
            inline for (info.options ++ info.positionals) |o| {
                if (o.kind == .list and @field(self.lists, o.key).items.len != 0) {
                    model.reach(o.path, self.out).* = try @field(self.lists, o.key).toOwnedSlice(st.gpa);
                    self.owned.set(slot(o));
                    if (!o.positional) self.given.set(o.index);
                }
            }
            try self.conflicts(st);
            if (st.environ) |environ| inline for (info.options) |o| {
                if (o.meta.env) |name| if (!self.seen.isSet(o.index) and !self.silenced(o)) {
                    if (environ.get(name)) |bytes| if (bytes.len != 0) try self.fromEnv(st, o, name, bytes);
                };
            };
            self.implied();
            if (!try self.givenAlone(st)) try self.relations(st);
            inline for (info.options) |o| {
                if (o.required and !self.given.isSet(o.index))
                    return st.fail(error.MissingOption, .{ .problem = .missing_option, .option = comptime outline.spelledWithValue(o), .env = comptime o.shownEnv() });
            }
            inline for (info.options ++ info.positionals) |o| if (o.meta.least != 0 or o.meta.most != null) try self.counted(st, o);
            inline for (info.positionals) |p| {
                if (p.required and !self.took(p)) return st.fail(error.MissingArgument, .{ .problem = .missing_argument, .option = outline.positional(p) });
            }
            if (info.commands) |c| if (!c.optional and !self.chose)
                return st.fail(error.MissingCommand, .{ .problem = .missing_command, .expected = comptime commandList(c) });
            if (self.origins) |o| self.trace(o);
        }

        /// Says in `out` what gave each option and positional its value; the
        /// subcommand, where one was given, is said already.
        fn trace(self: *const Self, out: *origin.Origins(C)) void {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.options) |o| {
                model.reach(o.path, out).* = if (self.seen.isSet(o.index)) .command_line else if (self.inherited.isSet(o.index)) .environment else if (self.given.isSet(o.index)) .implied else .default;
            }
            inline for (info.positionals) |p| {
                model.reach(p.path, out).* = if (self.took(p)) .command_line else .default;
            }
            if (info.commands) |c| if (!self.chose) {
                @field(out, c.field) = null;
            };
        }

        /// Whether the command line gave the positional `p`.
        fn took(self: *const Self, comptime p: model.Opt) bool {
            return if (p.kind == .list) self.owned.isSet(slot(p)) else self.positional > p.index;
        }

        /// That the list `o`, where it was given, holds as many values as it takes.
        fn counted(self: *const Self, st: *State, comptime o: model.Opt) Error!void {
            if (!self.owned.isSet(slot(o))) return;
            const n = model.reach(o.path, self.out).len;
            const few = n < o.meta.least;
            if (!few and n <= (o.meta.most orelse n)) return;
            const err = if (few) error.MissingValue else if (o.positional) error.UnexpectedArgument else error.UnexpectedValue;
            const env = if (!o.positional and self.inherited.isSet(o.index)) o.meta.env else null;
            return st.fail(err, .{ .problem = if (few) .too_few else .too_many, .option = comptime display(o), .expected = comptime outline.bounds(o), .count = n, .env = env });
        }

        /// Whether the command line gave an option that is given alone, and
        /// that nothing was given beside it.
        fn givenAlone(self: *const Self, st: *State) Error!bool {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.options) |o| if (o.meta.alone) if (self.seen.isSet(o.index)) {
                const other = self.beside(o.index) orelse return true;
                return st.fail(error.Conflict, .{ .problem = .conflict, .option = "--" ++ o.long, .other = other });
            };
            return false;
        }

        /// What the command line gave beside the option at `index`, as help
        /// spells it.
        fn beside(self: *const Self, comptime index: usize) ?[]const u8 {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.options) |o| {
                if (o.index != index and self.seen.isSet(o.index)) return "--" ++ o.long;
            }
            inline for (info.positionals) |p| if (self.took(p)) return comptime outline.positional(p);
            if (info.commands) |c| if (self.chose) switch (if (c.optional) @field(self.out, c.field).? else @field(self.out, c.field)) {
                inline else => |_, tag| return comptime c.tagged(@tagName(tag)).name,
            };
            return null;
        }

        fn slot(comptime o: model.Opt) usize {
            return if (o.positional) n_options + o.index else o.index;
        }

        fn release(self: *Self, st: *State) void {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.options ++ info.positionals) |o| {
                if (o.kind == .list and self.owned.isSet(slot(o))) st.gpa.free(model.reach(o.path, self.out).*);
            }
        }

        /// Whether the command line gave an option that conflicts with `o`.
        fn silenced(self: *Self, comptime o: model.Opt) bool {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.parts) |part| inline for (comptime part.specOf().conflicts) |group| {
                const member = comptime for (group) |f| {
                    if (indexOf(part, f) == o.index) break true;
                } else false;
                if (member) inline for (group) |f| {
                    if (self.seen.isSet(comptime indexOf(part, f))) return true;
                };
            };
            return false;
        }

        /// The position of the option a relation of `part` names.
        fn indexOf(comptime part: model.Part, comptime f: anytype) usize {
            return info.option(part, @tagName(f)).index;
        }

        fn conflicts(self: *Self, st: *State) Error!void {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.parts) |part| inline for (comptime part.specOf().conflicts) |group| try atMostOne(st, part, group, self.seen);
        }

        /// That `set` holds no two options of `group`.
        fn atMostOne(st: *State, comptime part: model.Part, comptime group: anytype, set: std.bit_set.Static(n_options)) Error!void {
            @setEvalBranchQuota(text.branch_quota);
            var first: ?[]const u8 = null;
            inline for (group) |f| {
                const o = info.options[comptime indexOf(part, f)];
                if (set.isSet(o.index)) {
                    if (first) |other| return st.fail(error.Conflict, .{ .problem = .conflict, .option = other, .other = "--" ++ o.long });
                    first = "--" ++ o.long;
                }
            }
        }

        /// Whether one conflict group of `part` holds every option of the
        /// required `group`, which then takes exactly one.
        fn exclusive(comptime part: model.Part, comptime group: anytype) bool {
            @setEvalBranchQuota(text.branch_quota);
            for (part.specOf().conflicts) |conflict| {
                const held = for (group) |f| {
                    if (std.mem.findScalar(@TypeOf(f), conflict, f) == null) break false;
                } else true;
                if (held) return true;
            }
            return false;
        }

        /// Sets what the options given imply, where neither the command line
        /// nor the environment gave the option implied. An implied option
        /// counts as given, so it implies in turn.
        fn implied(self: *Self) void {
            @setEvalBranchQuota(text.branch_quota);
            const any = comptime for (info.parts) |part| {
                if (part.specOf().implies.len != 0) break true;
            } else false;
            if (!any) return;
            var changed = true;
            while (changed) {
                changed = false;
                inline for (info.parts) |part| inline for (comptime part.specOf().implies) |rule| {
                    if (self.given.isSet(comptime indexOf(part, rule.option))) {
                        inline for (comptime @typeInfo(@TypeOf(rule.sets)).@"struct".field_names) |name| {
                            if (comptime @field(rule.sets, name) != null) {
                                const at = comptime info.option(part, name).index;
                                if (!self.given.isSet(at)) {
                                    @field(model.reach(part.path, self.out), name) = comptime @field(rule.sets, name).?;
                                    self.given.set(at);
                                    changed = true;
                                }
                            }
                        }
                    }
                };
            }
        }

        /// That each option given has what it requires, and each required
        /// group one of its options, or exactly one where they conflict,
        /// whatever gave them.
        fn relations(self: *Self, st: *State) Error!void {
            @setEvalBranchQuota(text.branch_quota);
            inline for (info.parts) |part| try self.relationsOf(st, part);
        }

        fn relationsOf(self: *Self, st: *State, comptime part: model.Part) Error!void {
            @setEvalBranchQuota(text.branch_quota);
            const rules = comptime part.specOf();
            inline for (rules.requires) |r| {
                const subject = info.options[comptime indexOf(part, r.option)];
                if (self.given.isSet(subject.index) and value.holds(part.T, model.reach(part.path, self.out), r.when)) inline for (r.needs) |f| {
                    const need = info.options[comptime indexOf(part, f)];
                    if (!self.given.isSet(need.index))
                        return st.fail(error.MissingOption, .{ .problem = .required_by, .option = comptime outline.spelledWithValue(need), .other = comptime outline.spaced(outline.condition(info, part, r)), .env = comptime need.shownEnv() });
                };
            }
            inline for (rules.required_groups) |group| {
                const any = blk: {
                    inline for (group) |f| if (self.given.isSet(comptime indexOf(part, f))) break :blk true;
                    break :blk false;
                };
                if (!any) return st.fail(error.MissingOption, .{ .problem = .missing_one, .expected = comptime groupList(part, group) });
                if (comptime exclusive(part, group)) try atMostOne(st, part, group, self.given);
            }
        }

        fn groupList(comptime part: model.Part, comptime group: anytype) []const u8 {
            var out: []const u8 = "";
            for (group, 0..) |f, n| out = out ++ (if (n == 0) "" else ", ") ++ "'--" ++ info.options[indexOf(part, f)].long ++ "'";
            return out;
        }

        fn fromEnv(self: *Self, st: *State, comptime o: model.Opt, name: []const u8, bytes: []const u8) Error!void {
            switch (o.kind) {
                .flag => model.reach(o.path, self.out).* = value.boolean(bytes) orelse return invalid(st, o, bytes, name),
                .count => model.reach(o.path, self.out).* = value.parse(o.Field, bytes) orelse return invalid(st, o, bytes, name),
                .single => model.reach(o.path, self.out).* = try one(st, o, bytes, name),
                .several => {
                    var all: [o.count]o.Value = undefined;
                    try split(st, o, bytes, name, &all);
                    model.reach(o.path, self.out).* = all;
                },
                .list => {
                    try self.append(st, o, bytes, name);
                    model.reach(o.path, self.out).* = try @field(self.lists, o.key).toOwnedSlice(st.gpa);
                    self.owned.set(slot(o));
                },
            }
            if (o.meta.deprecated) |instead| try st.warn(&Pg.page, "--" ++ o.long, name, instead);
            self.given.set(o.index);
            self.inherited.set(o.index);
        }

        fn commandList(comptime c: model.Subs) []const u8 {
            @setEvalBranchQuota(text.branch_quota);
            var out: []const u8 = "one of ";
            var first = true;
            for (c.list) |sub| {
                if (sub.meta.hidden) continue;
                out = out ++ (if (first) "" else ", ") ++ sub.name;
                first = false;
            }
            return out;
        }
    };
}
