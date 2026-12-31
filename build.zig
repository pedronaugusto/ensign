const std = @import("std");

/// What a project that depends on ensign builds: the `ensign` module and its
/// library. The tests, example, checks and gate are `dev`'s.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    // Text in help is measured in the columns a terminal gives it: xenoglyph's widths.
    const xenoglyph = b.dependency("xenoglyph", .{ .target = target, .optimize = optimize }).module("xenoglyph");
    // aegis's checked scalars are values a command line gives: ranged integers, durations, sizes.
    const aegis = b.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis");
    const module = b.addModule("ensign", .{ .root_source_file = b.path("src/ensign.zig"), .target = target, .optimize = optimize, .imports = &.{ .{ .name = "xenoglyph", .module = xenoglyph }, .{ .name = "aegis", .module = aegis } } });
    b.installArtifact(b.addLibrary(.{ .name = "ensign", .root_module = module }));
}

/// ensign's development: its tests, example, checks and benchmarks under
/// preflight's gate. Run through bay.
pub fn dev(b: *std.Build, tools: type) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filter = b.option([]const u8, "test-filter", "Select tests by name");
    const package = b.dependency("ensign", .{ .target = target, .optimize = optimize });
    const p = package.builder;
    const module = package.module("ensign");
    const library = package.artifact("ensign");
    const shakedown = b.dependency("shakedown", .{ .target = target, .optimize = optimize });
    const filters = if (test_filter) |filter| &.{filter} else &.{};
    // A second copy of aegis, from its sources at another path: what a program
    // pinning another aegis version than ensign's builds beside ensign's.
    const aegis_sources = b.addWriteFiles().addCopyDirectory(p.dependency("aegis", .{ .target = target, .optimize = optimize }).path("src"), "aegis", .{});
    const other_aegis = b.createModule(.{ .root_source_file = aegis_sources.path(b, "root.zig"), .target = target, .optimize = optimize });
    const tests = b.addTest(.{
        .name = "ensign-tests",
        .filters = filters,
        .root_module = b.createModule(.{
            .root_source_file = p.path("src/tests.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "shakedown", .module = shakedown.module("shakedown") },
                .{ .name = "xenoglyph", .module = p.dependency("xenoglyph", .{ .target = target, .optimize = optimize }).module("xenoglyph") },
                .{ .name = "aegis", .module = p.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
                .{ .name = "other_aegis", .module = other_aegis },
            },
        }),
    });
    const check = b.step("check", "Compile the tests, library, example and benchmarks without running them");
    const test_step = b.step("test", "Run the tests and example");
    const unit_run = b.addRunArtifact(tests);
    test_step.dependOn(&unit_run.step);
    // The suite alone, every binary of it holding properties: what the
    // hardened profile fuzzes.
    b.step("unit", "Run the ensign suite alone").dependOn(&unit_run.step);
    check.dependOn(&tests.step);
    check.dependOn(&library.step);

    // A declaration the parser cannot read unambiguously does not compile,
    // and the error names what to change.
    const declarations = b.step("check-declarations", "Reject declarations that cannot be parsed unambiguously");
    for (rejected) |case| {
        const source = b.pathJoin(&.{ "ci", "declarations", b.fmt("{s}.zig", .{case.name}) });
        const object = b.addObject(.{ .name = b.fmt("reject-{s}", .{case.name}), .root_module = b.createModule(.{
            .root_source_file = p.path(source),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "ensign", .module = module }},
        }) });
        object.expect_errors = .{ .contains = case.error_text };
        declarations.dependOn(&object.step);
    }
    check.dependOn(declarations);
    test_step.dependOn(declarations);

    const example = b.addExecutable(.{
        .name = "usage",
        .root_module = b.createModule(.{ .root_source_file = p.path("examples/usage.zig"), .target = target, .optimize = optimize, .imports = &.{ .{ .name = "ensign", .module = module }, .{ .name = "aegis", .module = p.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") } } }),
    });
    const examples = b.step("examples", "Build and run the examples");
    const run_example = b.addRunArtifact(example);
    run_example.addArgs(&.{ "--verbose", "build", "-j", "4", "--timeout=1m30s", "--target=x86_64-linux", "src/main.zig" });
    run_example.expectStdOutEqual("verbose=1 color=auto jobs=4 timeout=1m30s target=x86_64-linux files=1\n");
    examples.dependOn(&run_example.step);
    test_step.dependOn(examples);
    check.dependOn(&example.step);
    const quickstart = b.addExecutable(.{
        .name = "quickstart",
        .root_module = b.createModule(.{ .root_source_file = p.path("examples/quickstart.zig"), .target = target, .optimize = optimize, .imports = &.{.{ .name = "ensign", .module = module }} }),
    });
    const run_quickstart = b.addRunArtifact(quickstart);
    run_quickstart.addArgs(&.{ "-rj4", "src/main.zig" });
    run_quickstart.expectStdOutEqual("jobs=4 release=true files=1\n");
    examples.dependOn(&run_quickstart.step);
    check.dependOn(&quickstart.step);
    const server = b.addExecutable(.{
        .name = "server",
        .root_module = b.createModule(.{ .root_source_file = p.path("examples/server.zig"), .target = target, .optimize = optimize, .imports = &.{.{ .name = "ensign", .module = module }} }),
    });
    const run_server = b.addRunArtifact(server);
    run_server.addArgs(&.{ "--listen=10.0.0.1:80", "--url=file:a", "copy", "--from-url=file:a" });
    run_server.expectStdOutEqual("listen=10.0.0.1:80 color=never store=file:a\ncopy file:a to file:copy.db\n");
    examples.dependOn(&run_server.step);
    check.dependOn(&server.step);
    // Parsing a slice, help and completions need no operating system.
    const freestanding = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const free_package = b.dependency("ensign", .{ .target = freestanding, .optimize = .small });
    const object = b.addObject(.{ .name = "ensign-freestanding", .root_module = b.createModule(.{
        .root_source_file = p.path("ci/freestanding.zig"),
        .target = freestanding,
        .optimize = .small,
        .imports = &.{ .{ .name = "ensign", .module = free_package.module("ensign") }, .{ .name = "aegis", .module = free_package.builder.dependency("aegis", .{ .target = freestanding, .optimize = .small }).module("aegis") } },
    }) });
    b.step("check-freestanding", "Build parsing, help and completions for wasm32-freestanding").dependOn(&object.step);
    b.getInstallStep().dependOn(&tests.step);
    b.getInstallStep().dependOn(&example.step);

    // A project that depends on ensign by path, with no packages to fetch:
    // the build a consumer gets.
    tools.preflight.addConsumerCheck(b, p, .{ .package = "ensign", .program = p.path("ci/consumer.zig"), .modules = &.{"ensign"} });
    tools.preflight.addCi(b, p, .{
        .tests = test_step,
        // The completion tests require bash on Linux, the riscv64 machine's too.
        .vm_packages = &.{"bash"},
        // The release tier runs the suite with safety on, fuzzes its
        // properties and runs it under ThreadSanitizer.
        .hardened = .{ .fuzz_step = "unit", .tsan_step = "unit" },
        .bench = .{
            .programs = &.{ .{ .name = "parse", .source = "bench/parse.zig" }, .{ .name = "complete", .source = "bench/complete.zig" } },
            .imports = tools.preflight.Bench.importsFrom(benchImports),
            .target = target,
            .optimize = optimize,
        },
    });
}

/// Each rejected declaration and how its compile error ends.
const rejected = [_]struct { name: []const u8, error_text: []const u8 }{
    .{ .name = "two_commands", .error_text = "has two subcommand fields; a command has at most one" },
    .{ .name = "same_short", .error_text = "-j names two options" },
    .{ .name = "list_not_last", .error_text = "a list positional takes the rest, so it comes last" },
    .{ .name = "positional_and_commands", .error_text = "a command with subcommands takes no positionals" },
    .{ .name = "bool_without_default", .error_text = "a boolean needs a default, or `?bool` to tell absent from false" },
    .{ .name = "global_hidden_below", .error_text = "--color hides the global option of global_hidden_below.T" },
    .{ .name = "negation_hides_global", .error_text = "--no-cache, the negation of --cache, hides the global option of negation_hides_global.T" },
    .{ .name = "global_negation_hidden", .error_text = "--no-cache hides the negation of the global option --cache of global_negation_hidden.T" },
    .{ .name = "alias_negation", .error_text = "--no-store is both an option and the negation of --store" },
    .{ .name = "name_with_space", .error_text = "must start with a letter or digit and hold only letters, digits, '-', '_', '.' or '+'" },
    .{ .name = "flag_with_space", .error_text = "flag_with_space.T: flag 'show help' must start with a letter or digit and hold only letters, digits, '-', '_', '.' or '+'" },
    .{ .name = "flag_short_quote", .error_text = "flag_short_quote.T: the short name of --version is an ASCII letter, a digit or '?'" },
    .{ .name = "unsupported_type", .error_text = "is no command-line value; use an integer, float, enum, bool, []const u8, an aegis integer, Duration or Bytes, a type declaring ensign_value, or a slice or an array of one" },
    .{ .name = "nonexhaustive_enum", .error_text = "is a non-exhaustive enum, whose values have no names to read; make it exhaustive, or use an aegis integer, Duration or Bytes" },
    .{ .name = "later_aegis_contract", .error_text = "is an aegis scalar of contract 2; this ensign reads contract 1" },
    .{ .name = "untyped_spec", .error_text = "must be declared `pub const spec: ensign.Spec(@This())`" },
    .{ .name = "global_hides_builtin", .error_text = "its -V flag hides the global option of global_hides_builtin.T" },
    .{ .name = "requires_itself", .error_text = "requires_itself.T: --key requires itself" },
    .{ .name = "implies_list", .error_text = "implies_list.T: --ci implies a value of --tags, a list; an implied value is one value" },
    .{ .name = "group_with_required", .error_text = "group_with_required.T: --token is required already, so its group always holds one" },
    .{ .name = "requires_positional", .error_text = "requires_positional.T: requires name options, and file is none" },
    .{ .name = "custom_later_contract", .error_text = "custom_later_contract.Port.ensign_value is of contract 2; this ensign reads contract 1" },
    .{ .name = "custom_parse_shape", .error_text = ", not E!custom_parse_shape.Port" },
    .{ .name = "custom_without_format", .error_text = "custom_without_format.Port has no format method, which help and render write it with: pub fn format(self, w: *std.Io.Writer) std.Io.Writer.Error!void" },
    .{ .name = "custom_unknown_refusal", .error_text = "custom_unknown_refusal.Port.ensign_value.refused names error.TooBig, which parse never returns" },
    .{ .name = "custom_beside_aegis", .error_text = "custom_beside_aegis.Jobs.ensign_value: the type is also an aegis scalar, which ensign reads by aegis_scalar; declare one of them" },
    .{ .name = "bare_list", .error_text = "bare_list.T.tags: .bare gives an option of one value the value it takes without one; this field is a list" },
    .{ .name = "bare_array", .error_text = "bare_array.T.at: .bare gives an option of one value the value it takes without one; this field is an array" },
    .{ .name = "bare_positional", .error_text = "bare_positional.T.file: .bare gives an option of one value the value it takes without one; this field is a positional" },
    .{ .name = "bare_flag", .error_text = "bare_flag.T.fast: .bare gives an option of one value the value it takes without one; this field is no option with a value" },
    .{ .name = "bare_null", .error_text = "bare_null.T: --color given without a value holds null, which is what it holds when it is not given; name a value" },
    .{ .name = "group_unknown", .error_text = "group_unknown.T.port: no group has the heading Netwerk; add it to .groups" },
    .{ .name = "group_empty", .error_text = "group_empty.T: a group has no heading" },
    .{ .name = "group_twice", .error_text = "group_twice.T: the group Network is declared twice" },
    .{ .name = "heading_help", .error_text = "heading_help.T: --help and the subcommand run stand under one heading; give one of them another section" },
    .{ .name = "heading_option", .error_text = "heading_option.T: --port and the subcommand run stand under one heading; give one of them another section" },
    .{ .name = "heading_global", .error_text = "heading_global.T: a global option and the subcommand run stand under one heading; give one of them another section" },
    .{ .name = "heading_help_command", .error_text = "heading_help_command.T: --help and the subcommand help stand under one heading; give one of them another section" },
    .{ .name = "values_unknown", .error_text = "values_unknown.T.color: .values describes always, which is no value of values_unknown.T__enum_0" },
    .{ .name = "values_twice", .error_text = "values_twice.T.color: .values describes auto twice" },
    .{ .name = "values_no_enum", .error_text = "values_no_enum.T.level: .values describes the values of an enum, and the field takes none" },
    .{ .name = "help_command_alone", .error_text = "help_command_alone.T: .help_command prints the help of subcommands, and there are none" },
    .{ .name = "help_command_taken", .error_text = "help_command_taken.T: subcommand help is named twice" },
    .{ .name = "array_empty", .error_text = "array_empty.T.at: [0]u8 is no option's values; use an array of one or more, without a sentinel" },
    .{ .name = "array_sentinel", .error_text = "array_sentinel.T.at: [2:0]u8 is no option's values; use an array of one or more, without a sentinel" },
    .{ .name = "array_positional", .error_text = "array_positional.T.at: an array is the values of an option; declare a positional for each instead, or a list" },
    .{ .name = "array_from_env", .error_text = "array_from_env.T.at: a variable holds one text; give the option a delimiter, which separates its values" },
    .{ .name = "array_value_names", .error_text = "array_value_names.T.at: .value_name names one value, or each of them with a space between" },
    .{ .name = "when_list", .error_text = "when_list.T: --ci requires others when --tags has a value, and it is a list; name an option of one value" },
    .{ .name = "when_null", .error_text = "when_null.T: --ci requires others when --level is null; name a value" },
    .{ .name = "when_positional", .error_text = "when_positional.T: requires name options, and file is none" },
    .{ .name = "argument_files_none", .error_text = "argument_files_none.T: .argument_files that hold nothing are none; give .max_bytes and .max_depth at least 1, or leave it out" },
    .{ .name = "argument_files_below", .error_text = "argument_files_below.Sub: .argument_files is the whole command line's; declare it at the root" },
    .{ .name = "shared_optional", .error_text = "holds a struct of options, which is always there; make its fields optional" },
    .{ .name = "shared_named", .error_text = "shared_named.Db: .name is a command's to say; a struct of options spells options and gives their relations" },
    .{ .name = "shared_commands", .error_text = ".command: a struct of options holds no subcommands; put the field in the command" },
    .{ .name = "shared_twice", .error_text = "shared_twice.T: --host names two options" },
    .{ .name = "shared_in_conflict", .error_text = "shared_in_conflict.T: conflicts name options, and db holds several; name one of them, as .@\"db.x\"" },
    .{ .name = "values_alias_taken", .error_text = "values_alias_taken.T.color: 'auto' is read as auto and as always" },
    .{ .name = "values_case_taken", .error_text = "values_case_taken.T.unit: 'M' is read as m and as M" },
    .{ .name = "ignore_case_no_enum", .error_text = "ignore_case_no_enum.T.level: .ignore_case is for the values of an enum, and the field takes none" },
    .{ .name = "deprecated_required", .error_text = "deprecated_required.T.out: a deprecated option cannot be required; give it a default" },
    .{ .name = "alone_beside_required", .error_text = "alone_beside_required.T: --list is given alone, and --file is required; give that a default, or make it optional" },
    .{ .name = "alone_beside_command", .error_text = "alone_beside_command.T: --list is given alone, and a subcommand is required; make the field command optional" },
    .{ .name = "alone_requires", .error_text = "alone_requires.T: --list requires --all, and one of them is given alone" },
    .{ .name = "count_no_list", .error_text = "count_no_list.T.level: .least and .most count the values of a list, and the field is none" },
    .{ .name = "count_crossed", .error_text = "count_crossed.T.at: .most allows fewer values than one, or than .least" },
    .{ .name = "count_default", .error_text = "count_default.T.at: the default holds another number of values than .least and .most allow" },
    .{ .name = "multicall_unnamed", .error_text = "multicall_unnamed.T: .multicall needs .name: the process may have the name of a subcommand" },
    .{ .name = "mistake_elsewhere", .error_text = "mistake_elsewhere.Other is no command of mistake_elsewhere.T" },
};

/// ensign again, in the mode a benchmark builds in: an imported module keeps
/// its own mode, so a ReleaseFast benchmark over the Debug module would time
/// the Debug module. `b` is the development build.
fn benchImports(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) []const std.Build.Module.Import {
    const ensign = b.dependency("ensign", .{ .target = target, .optimize = optimize }).module("ensign");
    return b.allocator.dupe(std.Build.Module.Import, &.{.{ .name = "ensign", .module = ensign }}) catch @panic("OOM");
}
