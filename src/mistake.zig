//! A mistake the program finds in arguments that parsed, as the parser's own
//! diagnostic: of the command that was given, naming the field as help does.
const std = @import("std");
const model = @import("model.zig");
const spec = @import("spec.zig");
const help = @import("help.zig");
const outline = @import("outline.zig");
const diagnostic = @import("diagnostic.zig");
const text = @import("text.zig");
const Diagnostic = diagnostic.Diagnostic;

/// What the program found wrong with the arguments of the command `C`. A
/// command without a field has none to name, and only `other`.
pub fn Mistake(comptime C: type) type {
    if (fieldless(C)) return union(enum) {
        /// The mistake in the program's words, as below.
        other: []const u8,
    };
    const Field = spec.Field(C);
    return union(enum) {
        /// A value that parsed and will not do: `invalid value 'x' for
        /// '--out': expected a directory that exists`.
        invalid: struct {
            field: Field,
            /// The value as it was given.
            value: []const u8,
            /// Completes "expected ...".
            expected: []const u8,
        },
        /// An option or argument that has to be given after all.
        missing: Field,
        /// An option given that needs another.
        needs: struct { field: Field, needs: Field },
        /// Two that cannot be used together.
        conflict: struct { field: Field, other: Field },
        /// Anything else, in the program's words: a phrase that follows
        /// `tool build: `, without a period.
        other: []const u8,
    };
}

/// The diagnostic of `m`, a mistake in the arguments of `C`, which is `T` or
/// the type of a command below it. `v` is what parsed: it says which command
/// was given, whose name and usage the diagnostic writes. The slices of `m`
/// are borrowed. The program's name is the declaration's; without one it is
/// empty, for the caller to set, and `exitWith` takes the process's.
pub fn mistake(comptime T: type, v: *const T, comptime C: type, m: Mistake(C)) Diagnostic {
    comptime if (!reaches(T, C)) @compileError("ensign: " ++ @typeName(C) ++ " is no command of " ++ @typeName(T));
    var d: Diagnostic = .{ .page = pageOf(&.{T}, &.{}, v, C), .program = model.declared(T).name orelse "" };
    if (comptime fieldless(C)) {
        d.problem = .refused;
        d.message = m.other;
    } else switch (m) {
        .invalid => |i| {
            d.problem = .invalid_value;
            d.option = named(C, i.field).name;
            d.value = i.value;
            d.expected = i.expected;
        },
        .missing => |field| {
            const n = named(C, field);
            d.problem = if (n.option) .missing_option else .missing_argument;
            d.option = n.with_value;
            d.env = n.env;
        },
        .needs => |r| {
            const needed = named(C, r.needs);
            d.problem = .required_by;
            d.other = named(C, r.field).name;
            d.option = needed.with_value;
            d.env = needed.env;
        },
        .conflict => |c| {
            d.problem = .conflict;
            d.option = named(C, c.field).name;
            d.other = named(C, c.other).name;
        },
        .other => |words| {
            d.problem = .refused;
            d.message = words;
        },
    }
    return d;
}

fn fieldless(comptime C: type) bool {
    return @typeInfo(C).@"struct".field_names.len == 0;
}

/// How messages spell a field.
const Named = struct {
    name: []const u8,
    /// The name with what the option takes.
    with_value: []const u8,
    option: bool,
    env: ?[]const u8,
};

fn named(comptime C: type, field: spec.Field(C)) Named {
    return switch (field) {
        inline else => |f| comptime spelled(C, @tagName(f)),
    };
}

fn spelled(comptime C: type, comptime field: []const u8) Named {
    @setEvalBranchQuota(text.branch_quota);
    const i = model.info(C);
    for (i.options) |o| {
        if (std.mem.eql(u8, o.field, field)) return .{ .name = "--" ++ o.long, .with_value = outline.spelledWithValue(o), .option = true, .env = o.meta.env };
    }
    for (i.positionals) |p| {
        if (std.mem.eql(u8, p.field, field)) return .{ .name = outline.positional(p), .with_value = outline.positional(p), .option = false, .env = null };
    }
    return .{ .name = "<command>", .with_value = "<command>", .option = false, .env = null };
}

/// The page of `C` where the command given is `C` or below it, else of the
/// command given.
fn pageOf(comptime chain: []const type, comptime names: []const []const u8, v: *const chain[chain.len - 1], comptime C: type) *const diagnostic.Page {
    const Here = chain[chain.len - 1];
    const here = &help.Pages(chain, names).page;
    if (Here == C) return here;
    const commands = comptime model.info(Here).commands;
    if (commands) |c| {
        const given = if (c.optional) (if (@field(v, c.field)) |*u| u else return here) else &@field(v, c.field);
        switch (given.*) {
            inline else => |*payload, tag| {
                const sub = comptime c.tagged(@tagName(tag));
                if (sub.external) return here;
                const below = chain ++ .{sub.Arguments()};
                if (sub.Payload == void) return &help.Pages(below, names ++ .{sub.name}).page;
                return pageOf(below, names ++ .{sub.name}, payload, C);
            },
        }
    }
    return here;
}

fn reaches(comptime T: type, comptime C: type) bool {
    @setEvalBranchQuota(text.branch_quota);
    if (T == C) return true;
    const c = model.info(T).commands orelse return false;
    for (c.list) |sub| {
        if (!sub.external and sub.Payload != void and reaches(sub.Payload, C)) return true;
    }
    return false;
}

test "a mistake names the command given and the field at fault" {
    const Build = struct {
        jobs: u16 = 1,
        out: ?[]const u8 = null,
        files: []const []const u8 = &.{},
        pub const spec: @import("spec.zig").Spec(@This()) = .{ .options = .{ .out = .{ .env = "OUT" }, .files = .{ .positional = true } } };
    };
    const Sync = struct {};
    const T = struct {
        quiet: bool = false,
        command: ?union(enum) { build: Build, clean, sync: Sync } = null,
        pub const spec: @import("spec.zig").Spec(@This()) = .{ .name = "tool" };
    };
    var buffer: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    const building: T = .{ .command = .{ .build = .{} } };
    try mistake(T, &building, Build, .{ .invalid = .{ .field = .jobs, .value = "900", .expected = "at most 8, the cores there are" } }).writeMessage(&w);
    try std.testing.expectEqualStrings("tool build: invalid value '900' for '--jobs': expected at most 8, the cores there are", w.buffered());
    w = .fixed(&buffer);
    try mistake(T, &building, Build, .{ .missing = .files }).writeMessage(&w);
    try std.testing.expectEqualStrings("tool build: missing argument [FILES]...", w.buffered());
    w = .fixed(&buffer);
    try mistake(T, &building, Build, .{ .needs = .{ .field = .jobs, .needs = .out } }).writeMessage(&w);
    try std.testing.expectEqualStrings("tool build: '--jobs' needs '--out <OUT>' (or set OUT)", w.buffered());
    w = .fixed(&buffer);
    // An option of the root stands on the root's page.
    try mistake(T, &building, T, .{ .other = "nothing \x1b to do" }).writeMessage(&w);
    try std.testing.expectEqualStrings("tool: nothing \\x1b to do", w.buffered());
    w = .fixed(&buffer);
    const cleaning: T = .{ .command = .clean };
    try mistake(T, &cleaning, Build, .{ .conflict = .{ .field = .jobs, .other = .out } }).writeMessage(&w);
    try std.testing.expectEqualStrings("tool clean: '--jobs' cannot be used with '--out'", w.buffered());
    w = .fixed(&buffer);
    try mistake(T, &building, Build, .{ .missing = .out }).writeMessage(&w);
    try std.testing.expectEqualStrings("tool build: missing option '--out <OUT>' (or set OUT)", w.buffered());
    w = .fixed(&buffer);
    // A command without a field has only the program's own words.
    const syncing: T = .{ .command = .{ .sync = .{} } };
    try mistake(T, &syncing, Sync, .{ .other = "no remote is set" }).writeMessage(&w);
    try std.testing.expectEqualStrings("tool sync: no remote is set", w.buffered());
}
