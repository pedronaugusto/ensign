//! A value written back as the command line that parses to it: for starting
//! a child process with the arguments a program holds.
const std = @import("std");
const model = @import("model.zig");
const spec = @import("spec.zig");
const value = @import("value.zig");
const text = @import("text.zig");
const Allocator = std.mem.Allocator;

/// What writing a value back as arguments can fail with.
pub const RenderError = error{
    /// The value holds what no command line gives: a count below its
    /// default, a null or empty list where the default is not, a list item
    /// holding its delimiter, a positional after one that is null or empty,
    /// two options of one conflict group away from their defaults, an option
    /// another requires that holds null, zero or nothing, a required group
    /// none of whose options can be written, a list of fewer or more values
    /// than it takes, or anything beside an option that is given alone.
    Unrepresentable,
    OutOfMemory,
};

/// The arguments, after the program's name, that parse to `v`: each option
/// whose value is not its default as `--long=value`, flags as `--long` or
/// `--no-long` (`--long=false` where the flag has no negation), then the
/// subcommand, or the positionals after `--` when one starts with `-`, or with
/// `@` where that names a file of arguments. An
/// option the declaration's relations need is written even at its default,
/// and so is one that reads a variable, which the child process may inherit;
/// a null, an empty list or a count at its default has no spelling, and is
/// left to the variable, as every other option is beside one that is given
/// alone. Everything is allocated in `arena`; text is copied
/// only when joined to an option's name.
pub fn render(comptime T: type, arena: Allocator, v: T) RenderError![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    try command(T, arena, &out, v, model.declared(T).argument_files != null);
    return out.toOwnedSlice(arena);
}

fn command(comptime T: type, arena: Allocator, out: *std.ArrayList([]const u8), v: T, comptime files: bool) RenderError!void {
    @setEvalBranchQuota(text.branch_quota);
    const i = comptime model.info(T);
    const start = out.items.len;
    var alone: usize = 0;
    var written: [i.options.len]bool = @splat(false);
    inline for (i.options, 0..) |o, n| {
        const before = out.items.len;
        try option(o, arena, out, model.reach(o.path, &v).*);
        written[n] = out.items.len != before;
        if (o.meta.alone and written[n]) alone = out.items.len - before;
    }
    if (alone == 0) {
        try relations(T, arena, out, v, &written);
        try conflicts(T, &written);
        try environment(T, arena, out, v, &written);
    }
    try operands(T, arena, out, v, files);
    if (alone != 0 and out.items.len - start != alone) return error.Unrepresentable;
}

/// Writes the positionals of `v`, or its subcommand.
fn operands(comptime T: type, arena: Allocator, out: *std.ArrayList([]const u8), v: T, comptime files: bool) RenderError!void {
    @setEvalBranchQuota(text.branch_quota);
    const i = comptime model.info(T);
    var dashed = false;
    // A positional left out leaves out every one after it: parsing fills them in order.
    var ended = false;
    inline for (i.positionals) |p| {
        const field = model.reach(p.path, &v).*;
        const nothing = if (p.kind == .list) field.len == 0 else if (p.optional) field == null else false;
        if (ended or nothing) {
            const stands = if (comptime unset(p)) |d| value.equal(p.Field, field, d) else false;
            if (!stands) return error.Unrepresentable;
            ended = true;
        } else if (p.kind == .list and !within(p, field.len)) {
            return error.Unrepresentable;
        } else if (p.kind == .list and p.meta.raw) {
            // Raw arguments follow a `--`, which the parser drops, so none of them reads as an option.
            if (!dashed) try out.append(arena, "--");
            dashed = true;
            try out.appendSlice(arena, field);
        } else if (p.kind == .list) {
            for (field) |item| {
                try positional(p, arena, out, item, &dashed, files);
            }
        } else if (p.optional) {
            if (field) |item| try positional(p, arena, out, item, &dashed, files);
        } else try positional(p, arena, out, field, &dashed, files);
    }
    const commands = comptime i.commands;
    if (commands) |c| {
        const u = if (c.optional) (@field(v, c.field) orelse return) else @field(v, c.field);
        switch (u) {
            inline else => |payload, tag| {
                const sub = comptime c.tagged(@tagName(tag));
                if (@TypeOf(payload) == spec.External) {
                    // The name must read back as this variant: no other subcommand's, no option, no file of arguments.
                    if (payload.name.len == 0 or payload.name[0] == '-' or (files and payload.name.len > 1 and payload.name[0] == '@')) return error.Unrepresentable;
                    inline for (c.list) |other| if (!other.external) inline for (.{other.name} ++ other.aliases) |name| {
                        if (std.mem.eql(u8, name, payload.name)) return error.Unrepresentable;
                    };
                    if (comptime i.helpCommand()) |h| inline for (.{h.name} ++ h.aliases) |name| {
                        if (std.mem.eql(u8, name, payload.name)) return error.Unrepresentable;
                    };
                    try out.append(arena, payload.name);
                    try out.appendSlice(arena, payload.args);
                } else {
                    try out.append(arena, sub.name);
                    if (@TypeOf(payload) != void) try command(@TypeOf(payload), arena, out, payload, files);
                }
            },
        }
    }
}

/// Writes what the relations of `T` need for the arguments to parse back to
/// `v`: an option a written one requires, the first that can be written of a
/// required group none of whose options was, and an option at a value other
/// than the one a written option implies, each even at its default. Repeats
/// until nothing more is needed, since what it writes may need more.
fn relations(comptime T: type, arena: Allocator, out: *std.ArrayList([]const u8), v: T, written: *[model.info(T).options.len]bool) RenderError!void {
    @setEvalBranchQuota(text.branch_quota);
    const i = comptime model.info(T);
    const any = comptime for (i.parts) |part| {
        const s = part.specOf();
        if (s.requires.len != 0 or s.required_groups.len != 0 or s.implies.len != 0) break true;
    } else false;
    if (!any) return;
    var changed = true;
    while (changed) {
        changed = false;
        inline for (i.parts) |part| if (try relationsOf(T, part, arena, out, v, written)) {
            changed = true;
        };
    }
}

/// One round of what the relations of `part` need; whether it wrote anything.
fn relationsOf(comptime T: type, comptime part: model.Part, arena: Allocator, out: *std.ArrayList([]const u8), v: T, written: *[model.info(T).options.len]bool) RenderError!bool {
    @setEvalBranchQuota(text.branch_quota);
    const i = comptime model.info(T);
    const s = comptime part.specOf();
    var changed = false;
    inline for (s.requires) |r| {
        if (written[comptime at(i, part, r.option)] and value.holds(part.T, model.reach(part.path, &v), r.when)) inline for (r.needs) |f| {
            const n = comptime at(i, part, f);
            if (!written[n]) {
                try forced(i.options[n], arena, out, model.reach(i.options[n].path, &v).*);
                written[n] = true;
                changed = true;
            }
        };
    }
    inline for (s.required_groups) |group| {
        const any = blk: {
            inline for (group) |f| if (written[comptime at(i, part, f)]) break :blk true;
            break :blk false;
        };
        if (!any) {
            const met = blk: {
                inline for (group) |f| if (try attempt(T, comptime at(i, part, f), arena, out, v, written)) break :blk true;
                break :blk false;
            };
            if (!met) return error.Unrepresentable;
            changed = true;
        }
    }
    inline for (s.implies) |rule| {
        if (written[comptime at(i, part, rule.option)]) {
            inline for (comptime @typeInfo(@TypeOf(rule.sets)).@"struct".field_names) |name| {
                if (comptime @field(rule.sets, name) != null) {
                    const o = comptime i.option(part, name);
                    const held = model.reach(o.path, &v).*;
                    if (!written[o.index] and !value.equal(o.Field, held, comptime @field(rule.sets, name).?)) {
                        try forced(o, arena, out, held);
                        written[o.index] = true;
                        changed = true;
                    }
                }
            }
        }
    }
    return changed;
}

/// That no two options of one conflict group were written: the command line
/// takes one.
fn conflicts(comptime T: type, written: []const bool) error{Unrepresentable}!void {
    @setEvalBranchQuota(text.branch_quota);
    const i = comptime model.info(T);
    inline for (i.parts) |part| inline for (comptime part.specOf().conflicts) |group| {
        var any = false;
        inline for (group) |f| {
            if (written[comptime at(i, part, f)]) {
                if (any) return error.Unrepresentable;
                any = true;
            }
        }
    };
}

/// Writes each option that reads a variable and is at its default, so that
/// a child that inherits the variable keeps the value. Left to the variable
/// are a null, an empty list and a count, which have no spelling, and an
/// option that cannot be given beside what is written: one that conflicts
/// with it, whose variable the parser drops, or one that needs an option that
/// holds nothing.
fn environment(comptime T: type, arena: Allocator, out: *std.ArrayList([]const u8), v: T, written: *[model.info(T).options.len]bool) error{OutOfMemory}!void {
    @setEvalBranchQuota(text.branch_quota);
    const i = comptime model.info(T);
    inline for (i.options, 0..) |o, n| {
        if (o.meta.env != null) {
            if (!written[n]) _ = try attempt(T, n, arena, out, v, written);
        }
    }
}

/// Writes option `n`, with what the relations then need, or nothing where
/// that cannot be written; whether it was.
fn attempt(comptime T: type, comptime n: usize, arena: Allocator, out: *std.ArrayList([]const u8), v: T, written: *[model.info(T).options.len]bool) error{OutOfMemory}!bool {
    const len = out.items.len;
    const before = written.*;
    given(T, n, arena, out, v, written) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Unrepresentable => {
            out.shrinkRetainingCapacity(len);
            written.* = before;
            return false;
        },
    };
    return true;
}

/// Writes option `n`, with what the relations then need.
fn given(comptime T: type, comptime n: usize, arena: Allocator, out: *std.ArrayList([]const u8), v: T, written: *[model.info(T).options.len]bool) RenderError!void {
    const o = comptime model.info(T).options[n];
    try forced(o, arena, out, model.reach(o.path, &v).*);
    written[n] = true;
    try relations(T, arena, out, v, written);
    try conflicts(T, written);
}

/// The position of the option a relation of `part` names among those of `i`.
fn at(comptime i: model.Info, comptime part: model.Part, comptime f: anytype) usize {
    return i.option(part, @tagName(f)).index;
}

/// Writes `o`, which `option` left out as at its default: a flag as
/// `--long=true` or `--long=false`.
fn forced(comptime o: model.Opt, arena: Allocator, out: *std.ArrayList([]const u8), field: o.Field) RenderError!void {
    switch (o.kind) {
        .flag => {
            const set: bool = if (o.optional) field orelse return error.Unrepresentable else field;
            try out.append(arena, if (set) "--" ++ o.long ++ "=true" else "--" ++ o.long ++ "=false");
        },
        // A count not written is at its default, and any occurrence would move it.
        .count => return error.Unrepresentable,
        .single => {
            const one = if (o.optional) field orelse return error.Unrepresentable else field;
            try out.append(arena, try joined(o, arena, one));
        },
        .several => try several(o, arena, out, if (o.optional) field orelse return error.Unrepresentable else field),
        .list => {
            if (field.len == 0 or !within(o, field.len)) return error.Unrepresentable;
            for (field) |item| {
                try out.append(arena, try joined(o, arena, item));
            }
        },
    }
}

/// Whether the list `o` takes `n` values.
fn within(comptime o: model.Opt, n: usize) bool {
    return n >= o.meta.least and n <= (o.meta.most orelse n);
}

/// What parsing leaves in `o` when nothing gives it; null when it is required.
fn unset(comptime o: model.Opt) ?o.Field {
    const d: ?o.Field = o.default() orelse if (o.optional) @as(o.Field, null) else null;
    return d;
}

fn option(comptime o: model.Opt, arena: Allocator, out: *std.ArrayList([]const u8), field: o.Field) RenderError!void {
    const d = comptime unset(o);
    switch (o.kind) {
        .flag => {
            const now: ?bool = field;
            const was: ?bool = if (d) |dv| dv else null;
            if (now == was) return;
            const set = now orelse return error.Unrepresentable;
            if (set) return out.append(arena, "--" ++ o.long);
            return out.append(arena, if (o.meta.negatable) "--no-" ++ o.long else "--" ++ o.long ++ "=false");
        },
        .count => {
            const base = d.?;
            if (field < base) return error.Unrepresentable;
            // Between a signed type's ends lies more than the type holds.
            const Wide = @Int(.signed, @typeInfo(o.Field).int.bits + 2);
            const times = std.math.cast(usize, @as(Wide, field) - base) orelse return error.OutOfMemory;
            for (0..times) |_| try out.append(arena, "--" ++ o.long);
        },
        .single => {
            if (!o.required and value.equal(o.Field, field, d.?)) return;
            const one = if (o.optional) field orelse return error.Unrepresentable else field;
            try out.append(arena, try joined(o, arena, one));
        },
        .several => {
            if (!o.required and value.equal(o.Field, field, d.?)) return;
            try several(o, arena, out, if (o.optional) field orelse return error.Unrepresentable else field);
        },
        .list => {
            if (!o.required and value.equal(o.Field, field, d.?)) return;
            if (field.len == 0 or !within(o, field.len)) return error.Unrepresentable;
            for (field) |item| {
                try out.append(arena, try joined(o, arena, item));
            }
        },
    }
}

/// Writes the values of an array option: `--long=a,b` with a delimiter, else
/// `--long=a` and an argument for each of the others, which the parser takes
/// as they are.
fn several(comptime o: model.Opt, arena: Allocator, out: *std.ArrayList([]const u8), all: [o.count]o.Value) RenderError!void {
    if (o.meta.delimiter) |d| {
        var line: std.ArrayList(u8) = .empty;
        try line.appendSlice(arena, "--" ++ o.long ++ "=");
        for (all, 0..) |v, n| {
            if (n != 0) try line.append(arena, d);
            try line.appendSlice(arena, try textOf(o, arena, v));
        }
        return out.append(arena, try line.toOwnedSlice(arena));
    }
    try out.append(arena, try joined(o, arena, all[0]));
    for (all[1..]) |v| try out.append(arena, try textOf(o, arena, v));
}

/// The text of one value of `o`. A list item's holds no delimiter: parsing
/// it back would make several.
fn textOf(comptime o: model.Opt, arena: Allocator, item: o.Value) RenderError![]const u8 {
    const bytes = if (@typeInfo(o.Value) == .pointer) item else blk: {
        var w: std.Io.Writer.Allocating = .init(arena);
        errdefer w.deinit();
        value.write(o.Value, &w.writer, item) catch return error.OutOfMemory;
        break :blk try w.toOwnedSlice();
    };
    if (o.meta.delimiter) |d| if (std.mem.findScalar(u8, bytes, d) != null) return error.Unrepresentable;
    return bytes;
}

fn joined(comptime o: model.Opt, arena: Allocator, item: o.Value) RenderError![]const u8 {
    return std.mem.concat(arena, u8, &.{ "--" ++ o.long ++ "=", try textOf(o, arena, item) });
}

fn positional(comptime p: model.Opt, arena: Allocator, out: *std.ArrayList([]const u8), item: p.Value, dashed: *bool, comptime files: bool) RenderError!void {
    const bytes = try textOf(p, arena, item);
    if (!dashed.* and bytes.len > 1 and (bytes[0] == '-' or (files and bytes[0] == '@'))) {
        try out.append(arena, "--");
        dashed.* = true;
    }
    try out.append(arena, bytes);
}

test "render a value" {
    const Mode = enum { fast, safe_mode };
    const T = struct {
        verbose: u8 = 0,
        mode: Mode = .fast,
        name: ?[]const u8 = null,
        color: bool = true,
        files: []const []const u8 = &.{},
        pub const spec: @import("spec.zig").Spec(@This()) = .{ .options = .{
            .verbose = .{ .count = true },
            .files = .{ .positional = true },
        } };
    };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const args = try render(T, arena.allocator(), .{ .verbose = 2, .mode = .safe_mode, .name = "x", .color = false, .files = &.{ "a", "-b" } });
    const want = [_][]const u8{ "--verbose", "--verbose", "--mode=safe-mode", "--name=x", "--no-color", "a", "--", "-b" };
    try std.testing.expectEqual(want.len, args.len);
    for (want, args) |w, a| try std.testing.expectEqualStrings(w, a);
}
