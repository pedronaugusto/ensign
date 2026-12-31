//! Where each value of a parsed command line came from: a struct shaped as
//! the arguments are, beside them and not in them.
const std = @import("std");
const spec = @import("spec.zig");
const text = @import("text.zig");

/// What gave a field its value, the weakest first: each wins over those
/// before it.
pub const Origin = enum {
    /// Nothing did: the field holds its default, or null.
    default,
    /// Another option that was given implies it.
    implied,
    environment,
    command_line,
};

/// An `Origin` for each field of `T`, `.default` until parsing fills it, the
/// same for the fields of a struct of options, and
/// for the subcommand field the variant given, holding the origins of its
/// arguments; null when none was given.
pub fn Origins(comptime T: type) type {
    @setEvalBranchQuota(text.branch_quota);
    const fields = @typeInfo(T).@"struct";
    var types: [fields.field_names.len]type = undefined;
    var attrs: [fields.field_names.len]std.lang.Type.Struct.FieldAttributes = undefined;
    for (fields.field_types, 0..) |F, n| {
        if (spec.isCommands(F)) {
            const none: ?Chosen(spec.Unwrapped(F)) = null;
            types[n] = @TypeOf(none);
            attrs[n] = .{ .default_value_ptr = &none };
        } else if (spec.isShared(F)) {
            const unset: Origins(F) = .{};
            types[n] = Origins(F);
            attrs[n] = .{ .default_value_ptr = &unset };
        } else {
            const unset: Origin = .default;
            types[n] = Origin;
            attrs[n] = .{ .default_value_ptr = &unset };
        }
    }
    const final_types = types;
    const final_attrs = attrs;
    return @Struct(.auto, null, fields.field_names, &final_types, &final_attrs);
}

/// The variants of `U`, each holding the origins of its arguments.
fn Chosen(comptime U: type) type {
    const u = @typeInfo(U).@"union";
    var types: [u.field_names.len]type = undefined;
    for (u.field_types, 0..) |P, n| types[n] = Below(P);
    const final = types;
    return @Union(.auto, u.tag_type.?, u.field_names, &final, &@splat(.{}));
}

/// The origins of a subcommand's payload; void where it has no fields of
/// its own.
pub fn Below(comptime P: type) type {
    return if (P == void or P == spec.External) void else Origins(P);
}

test "origins are shaped as the arguments are" {
    const T = struct {
        jobs: u8 = 0,
        command: ?union(enum) { build: struct { fast: bool = false }, clean, other: spec.External } = null,
    };
    var o: Origins(T) = .{};
    try std.testing.expectEqual(Origin.default, o.jobs);
    try std.testing.expect(o.command == null);
    o.command = .{ .build = .{ .fast = .environment } };
    try std.testing.expectEqual(Origin.environment, o.command.?.build.fast);
    o.command = .clean;
    try std.testing.expect(o.command.? == .clean);
}
