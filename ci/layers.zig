//! Source layers, lowest first. Every production source has one place.
const gantry = @import("gantry");

pub const layers: []const gantry.rules.Layer = &.{
    .{ .name = "text", .patterns = &.{"src/text.zig"} },
    .{ .name = "completers", .patterns = &.{"src/completer.zig"} },
    .{ .name = "lookup", .patterns = &.{"src/lookup.zig"} },
    .{ .name = "value kinds", .patterns = &.{"src/kinds.zig"} },
    .{ .name = "declaration", .patterns = &.{"src/spec.zig"} },
    .{ .name = "origins and argument files", .patterns = &.{ "src/origin.zig", "src/files.zig" } },
    .{ .name = "model", .patterns = &.{"src/model.zig"} },
    .{ .name = "values and diagnostics", .patterns = &.{ "src/value.zig", "src/diagnostic.zig" } },
    .{ .name = "outline", .patterns = &.{"src/outline.zig"} },
    .{ .name = "help", .patterns = &.{"src/help.zig"} },
    .{ .name = "the program's own mistakes", .patterns = &.{"src/mistake.zig"} },
    .{ .name = "manual pages and references", .patterns = &.{ "src/man.zig", "src/markdown.zig" } },
    .{ .name = "parser", .patterns = &.{"src/parse.zig"} },
    .{ .name = "rendering and completion", .patterns = &.{ "src/render.zig", "src/complete/tree.zig" } },
    .{ .name = "completion scripts", .patterns = &.{"src/complete/bash.zig"} },
    .{ .name = "completion scripts on bash's lookups", .patterns = &.{ "src/complete/zsh.zig", "src/complete/fish.zig", "src/complete/powershell.zig", "src/complete/elvish.zig", "src/complete/nushell.zig" } },
    .{ .name = "completion", .patterns = &.{"src/complete.zig"} },
    .{ .name = "console", .patterns = &.{"src/console.zig"} },
    .{ .name = "process", .patterns = &.{"src/process.zig"} },
    .{ .name = "public", .patterns = &.{"src/ensign.zig"} },
};

pub const entries: []const []const u8 = &.{};

pub const modules: []const gantry.NamedModule = &.{};

const package_references = [_]gantry.rules.ReferenceRule{
    .{ .name = "named dependencies", .unresolved_only = true, .except_targets = &.{
        "std",
        "builtin",
        "shakedown",
        "xenoglyph",
        "aegis",
        "other_aegis",
    } },
    .{ .name = "source siblings", .suffix = ".zig", .relative = true, .except_targets = &.{"src/**"} },
};

pub const references: []const gantry.rules.ReferenceRule = &package_references;

pub const required = [_][]const u8{
    "src/text.zig",
    "src/completer.zig",
    "src/lookup.zig",
    "src/kinds.zig",
    "src/spec.zig",
    "src/origin.zig",
    "src/files.zig",
    "src/model.zig",
    "src/value.zig",
    "src/diagnostic.zig",
    "src/outline.zig",
    "src/help.zig",
    "src/mistake.zig",
    "src/man.zig",
    "src/markdown.zig",
    "src/parse.zig",
    "src/render.zig",
    "src/complete.zig",
    "src/process.zig",
    "src/ensign.zig",
    "src/tests.zig",
};
