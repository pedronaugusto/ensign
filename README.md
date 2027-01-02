# ensign

ensign parses command lines in Zig. A program declares its arguments as a
struct, and the parser, the help pages and the shell completions are generated
from that declaration at compile time, with no registration at run time.

## Install

Requires Zig 0.17.1. Fetch with [bay](https://github.com/pedronaugusto/bay), which
pins the newest release:

```sh
bay add https://github.com/pedronaugusto/ensign
```

Without bay:

```sh
zig fetch --save "git+https://github.com/pedronaugusto/ensign#v0.7.0"
```

Then obtain the `ensign` module through `b.dependency` and add it to your
executable's imports. ensign depends on
[xenoglyph](https://github.com/pedronaugusto/xenoglyph), for the columns text
takes in a terminal, and [aegis](https://github.com/pedronaugusto/aegis), whose
checked scalars are values a command line gives.

## Stability

ensign is 0.x and tracks Zig 0.17.x. A breaking change comes only in a minor
release (0.3 to 0.4), with a CHANGELOG entry saying what changed and what to
write instead; a patch release never breaks.

## Usage

<!-- BEGIN GENERATED zig build docs -- quickstart -->
```zig
const std = @import("std");
const ensign = @import("ensign");

const Cli = struct {
    jobs: u16 = 1,
    release: bool = false,
    files: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{
        .name = "build",
        .about = "Build some files",
        .options = .{
            .jobs = .{ .short = 'j', .env = "BUILD_JOBS", .help = "How many to build at once" },
            .release = .{ .short = 'r', .help = "Optimize for speed" },
            .files = .{ .positional = true, .hint = .file, .help = "The files to build" },
        },
    };
};

pub fn main(init: std.process.Init) !void {
    // `--help` and mistakes are answered here, and the program exits.
    const cli = ensign.parseOrExit(Cli, init);
    var buffer: [256]u8 = undefined;
    var stdout = ensign.stdout(init.io, &buffer);
    try stdout.interface.print("jobs={d} release={} files={d}\n", .{ cli.jobs, cli.release, cli.files.len });
    try stdout.interface.flush();
}
```
<!-- END GENERATED -->

A command is a struct. Its fields are its options and positionals, and at most
one tagged union holds its subcommands, each a struct of its own. The optional
`spec` declaration spells each field on the command line and gives the help:

<!-- BEGIN GENERATED zig build docs -- declare -->
```zig
const ensign = @import("ensign");
const aegis = @import("aegis");

const Build = struct {
    release: bool = false,
    jobs: ?aegis.int.Ranged(u16, 1, 256) = null,
    timeout: aegis.units.Duration(.millisecond, u64) = .fromRaw(30_000),
    max_size: aegis.units.Bytes(u64) = .fromRaw(64 << 20),
    target: ?[]const u8 = null,
    files: []const []const u8 = &.{},

    pub const spec: ensign.Spec(@This()) = .{
        .about = "Build the project",
        .options = .{
            .release = .{ .short = 'r', .help = "Optimize for speed" },
            .jobs = .{ .short = 'j', .env = "USAGE_JOBS", .help = "Parallel jobs; one per core when not given" },
            .timeout = .{ .help = "Give up on a step after this long, as 30s or 1m30s" },
            .max_size = .{ .help = "The largest output, as 4096, 64MiB or 1.5GB" },
            .target = .{ .value_name = "TRIPLE", .complete = targets, .help = "The target to build for" },
            .files = .{ .positional = true, .hint = .file, .help = "Files to build" },
        },
    };
};

const Cli = struct {
    verbose: u8 = 0,
    color: enum { auto, always, never } = .auto,
    command: union(enum) {
        build: Build,
        completions: struct {
            shell: ensign.Shell,
            pub const spec: ensign.Spec(@This()) = .{
                .about = "Print a shell completion script",
                .options = .{ .shell = .{ .positional = true } },
            };
        },
        man: struct {
            command: []const []const u8 = &.{},
            pub const spec: ensign.Spec(@This()) = .{
                .about = "Print the manual page of a command",
                .options = .{ .command = .{ .positional = true } },
            };
        },
    },

    pub const spec: ensign.Spec(@This()) = .{
        .name = "usage",
        .version = "1.0.0",
        .about = "Show what a declaration generates",
        .options = .{
            .verbose = .{ .short = 'v', .count = true, .global = true, .help = "Say more; repeat for more still" },
            .color = .{ .global = true, .env = "USAGE_COLOR", .help = "When to colour the output" },
        },
        .commands = .{ .build = .{ .aliases = &.{"b"} } },
        .examples = &.{.{ .command = "usage build -rj8 src/main.zig", .help = "Build one file for speed, eight jobs at a time." }},
    };
};
```
<!-- END GENERATED -->

`parseOrExit` reads the process's arguments and environment. `--help`,
`--version` and mistakes are answered there, and the program exits:

<!-- BEGIN GENERATED zig build docs -- main -->
```zig
const ensign = @import("ensign");

// Help, the version and mistakes are answered here, and the program exits.
const cli = ensign.parseOrExit(Cli, init);
switch (cli.command) {
    .build => |b| {
        // A mistake only the program can see is told in the parser's words.
        for (b.files) |file| if (std.mem.endsWith(u8, file, "/")) {
            ensign.exitWith(init, ensign.mistake(Cli, &cli, Build, .{ .invalid = .{ .field = .files, .value = file, .expected = "a file, not a directory" } }));
        };
        try out.print("verbose={d} color={t} jobs={d} timeout={f} target={s} files={d}\n", .{
            cli.verbose, cli.color, if (b.jobs) |jobs| jobs.raw() else 0, b.timeout, b.target orelse "native", b.files.len,
        });
    },
    .completions => |c| try ensign.writeCompletion(Cli, c.shell, out, "usage"),
    .man => |m| try manual(out, m.command),
}
```
<!-- END GENERATED -->

`usage build --relase` prints:

```
usage build: unknown option '--relase'; did you mean '--release'?
Usage: usage build [options] [FILES]...
Try 'usage build --help' for more information.
```

and exits with status 2. A mistake the program finds itself, once it has
looked at the values, is told the same way: `mistake` makes it into a
diagnostic of the command that was given, naming the field as help spells it,
and `exitWith` prints it and exits with status 2. A program that handles
mistakes itself calls `parse` on any slice of arguments, and a `Diagnostic` says
what went wrong:

<!-- BEGIN GENERATED zig build docs -- handled -->
```zig
const ensign = @import("ensign");

var diagnostic: ensign.Diagnostic = .{};
const args: []const []const u8 = &.{ "build", "--relase" };
if (ensign.parse(Cli, gpa, args, .{ .diagnostic = &diagnostic })) |_| {
    return error.ParsedAMistake;
} else |err| {
    std.debug.assert(err == error.UnknownOption);
    var line: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&line);
    try diagnostic.writeMessage(&w);
    std.debug.assert(std.mem.eql(u8, w.buffered(), "usage build: unknown option '--relase'; did you mean '--release'?"));
}
```
<!-- END GENERATED -->

## Design

Each field's type says how it is read:

| Field | On the command line |
|---|---|
| `bool` | `--name`, and `--no-name` unless `negatable = false`; `--name=false` also works |
| `?bool` | as `bool`, and null when neither is given |
| an integer | a value with an optional sign, `0x`, `0o` or `0b` prefix and `_` between digits; with `count = true`, how often the option is given (`-vvv`), saturating |
| a float | a value in Zig's float syntax, `inf` and `nan` included |
| an enum | a tag, written with `-` or `_` |
| `[]const u8` | the argument's bytes, borrowed; `hint = .file`, `.directory` or `.command` tells completions what it names |
| aegis's `int.Ranged`, `Checked` and `Saturating`, `units.Count`, `id.Id` and `NonZero` | an integer, as above, that the type checks: `Ranged(u16, 1, 256)` takes 1 to 256, `NonZero` refuses 0 |
| aegis's `units.Duration` | aegis's duration text, exact to the type's unit: `30s`, `1m30s`, `250ms`, `1.5h` |
| aegis's `units.Bytes` | aegis's size text, binary and decimal units spelled apart: `4096`, `64MiB`, `1.5GB` |
| `?T` | null unless given |
| `[]const T` | every occurrence, in order; `delimiter` also splits one argument into several values |
| `[N]T` | N values at once, `--at 3 4`; with a `delimiter`, in one argument: `--size=80x24` |
| a struct | options and positionals of its own among the command's, for several commands to share |
| a tagged union, or an optional one | its subcommands, each a struct or `void` |
| `ensign.External`, as one subcommand's type | any name no other subcommand has, with every argument after it as given: commands found at run time, as git's and cargo's |
| a type declaring `ensign_value` | read by the type's own `parse`, and written back by its `format`: an address, a duration of your own, a struct, enum or tagged union |

An aegis value is recognized by the parameters its type publishes, never by
its name, and help shows its default as the command line spells it
(`[default: 30s]`, `[default: 64MiB]`). A mistake names what was expected: `an
integer from 1 to 256`, `a duration such as 30s or 1m30s`, `a duration in
whole milliseconds` for `1.5ms`, or the range a duration or size must be in.
Other non-exhaustive enums are refused at compile time, as are aegis's
`Instant`, `Bits` and `Counter`, which have no command-line text.

A type reads itself by declaring what it is, as aegis's scalars do, with
nothing imported, so a library's type serves ensign without depending on it:

<!-- BEGIN GENERATED zig build docs -- value -->
```zig
pub const Address = struct {
    octets: [4]u8,
    port: u16,

    pub const ensign_value = .{
        .contract = 1,
        .expected = "an address such as 10.0.0.1:8080",
        .parse = parse, // fn ([]const u8) E!Address, or ?Address
        .refused = .{ .PortRange = "a port from 1 to 65535" },
    };
    pub fn parse(bytes: []const u8) error{ Malformed, PortRange }!Address {
        const host, const port = std.mem.cutScalar(u8, bytes, ':') orelse return error.Malformed;
        var address: Address = .{ .octets = undefined, .port = std.fmt.parseInt(u16, port, 10) catch |err| switch (err) {
            error.Overflow => return error.PortRange,
            error.InvalidCharacter => return error.Malformed,
        } };
        if (address.port == 0) return error.PortRange;
        var parts = std.mem.splitScalar(u8, host, '.');
        for (&address.octets) |*octet| octet.* = std.fmt.parseInt(u8, parts.next() orelse "", 10) catch return error.Malformed;
        return if (parts.next() == null) address else error.Malformed;
    }
    pub fn format(a: Address, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{d}.{d}.{d}.{d}:{d}", .{ a.octets[0], a.octets[1], a.octets[2], a.octets[3], a.port });
    }
};
```
<!-- END GENERATED -->

`.expected` completes "expected ..." in a mistake's message, and `.refused`
names the words for each error `parse` returns. A value may borrow the
argument, as text does, and nothing is allocated for it. Help shows its default
and `render` writes it with `format`. A tagged union that declares
`ensign_value` is one value, not subcommands. A declaration of another shape,
a later contract, a missing `format`, words for an error `parse` never returns
or `aegis_scalar` beside it does not compile.

Options that several commands take are a struct each of them has a field of, with
a `spec` that says once how they are spelled and what they require of each
other:

<!-- BEGIN GENERATED zig build docs -- shared -->
```zig
/// Options every command that opens the store takes.
const Store = struct {
    url: []const u8 = "file:store.db",
    cert: ?[]const u8 = null,
    key: ?[]const u8 = null,

    pub const spec: ensign.Spec(@This()) = .{
        .options = .{ .url = .{ .env = "STORE_URL", .help = "Where the store is" } },
        .requires = &.{.{ .option = .cert, .needs = &.{.key} }},
    };
};

const Copy = struct {
    from: Store = .{}, // --from-url, --from-cert, --from-key
    to: Store = .{ .url = "file:copy.db" }, // --to-url, --to-cert, --to-key

    pub const spec: ensign.Spec(@This()) = .{ .options = .{
        .from = .{ .prefix = "from-", .env_prefix = "FROM_", .section = "Source" },
        .to = .{ .prefix = "to-", .env_prefix = "TO_", .section = "Target" },
    } };
};
```
<!-- END GENERATED -->

The command's `prefix` goes before each long name and its aliases, and
`env_prefix` before each variable. An option has no short name under a prefix, so
a command can hold one struct twice. The field's own default, where it has one, is where
its options' defaults come from. A relation of the command names an option in the
struct as `.@"from.url"`, and so does a `mistake`. Structs may hold others, and
their prefixes add up.

A field with a default may be left out; one without a default that is not
optional is required, by the command line or the environment. A `[]const u8`
is text, so a list of bytes is declared with a wider integer.

Values are spelled `--name=value`, `--name value`, `-n value`, `-nvalue` or
`-n=value`. An option named in `bare` may leave its value out: with
`.bare = .{ .color = .always }`, `--color` alone is `--color=always`, and it
takes a value only attached, `--color=never` or `-cnever`, so the argument
after it is never read as its value. Short flags cluster (`-abc`), and a short option that takes a value
ends its cluster with it (`-abo out.txt`, `-aboout.txt`). A value is taken as
it is, dashes included: `--output --` sets the output to `--`. A later value
replaces an earlier one, and a list adds to its own. An array's values follow
each other, the first attached or not (`--at=3 4`), and `value_name = "X Y"`
names each in help; to read them from a variable, they need a `delimiter`. A
list, positional or not, takes any number of values, or from `least` to `most`:
with `.files = .{ .positional = true, .least = 2 }`, one file is refused with
`'<FILES>...' takes at least 2 values, but was given 1`. `--` ends options; `-` is
a positional. Where no short option is a digit (the help and version flags'
among them), `-5` is a positional too. Long names are matched whole, never by a
prefix.

Positionals are taken in declaration order; a list positional takes the rest
and comes last, and a command with subcommands has none. With `raw = true`, a
list of text takes every argument from the first the command does not read as
one of its options, dashes and `--` included, as a program that wraps another
passes them on (`bay build -Doptimize=ReleaseSafe`); a `--` before them is
dropped. A subcommand's own options follow its name. An option with
`global = true` is accepted below its command too, and its value stays in the
command that declares it. `help_command = .{}` adds the subcommand `help`:
`tool help remote add` prints what `tool remote add --help` does. With
`help_when_empty = true`, a command given no argument at all answers with its
help, on standard error and with status 2, since nobody asked for it.

With `multicall = true` at the root, a process started under the name of a
subcommand, by a link to the program, runs that one: `ls -a` reads as
`box ls -a`. Messages and help say `box ls`, so the declaration gives its `name`.

Arguments may come from a file where the declaration bounds them,
`.argument_files = .{ .max_bytes = 1 << 20, .max_depth = 4 }`: `@path`, where an
option, a command or a positional stands, is replaced by the lines of the file,
one argument a line, as it is, with no quotes and no comments. An option's
value, what follows `--` and what is passed on as given, its first argument
among them, are never read so. The
bytes are counted over all the files of a command line, and a file may name
another as deep as `max_depth`. The arguments borrow what is read, so `parse`
is given an arena and an `io` there; `parseOrExit` does both. Without the
declaration a leading `@` means nothing.

An option with `env` reads that variable when the command line does not give
it: the command line wins over the environment, and the environment over the
default. An empty variable counts as unset. Options in a `conflicts` group may
not be given together on the command line, and a value from the environment is
dropped when the command line gives another of its group.

Where a value came from is said beside it, for a program that reads a
configuration file between the environment and the defaults, or tells its user:

<!-- BEGIN GENERATED zig build docs -- origins -->
```zig
var origins: ensign.Origins(Cli) = .{};
var cli = ensign.parseOrExitWith(Cli, init, .{ .origins = &origins });
if (origins.color == .default) cli.color = config.color;
```
<!-- END GENERATED -->

`origins` has the fields `Cli` has, each `.command_line`, `.environment`,
`.implied` or `.default`, and the subcommand given holds its own.

More relations are declared beside `conflicts`. `requires` says an option
needs others: with `.requires = &.{.{ .option = .key, .needs = &.{.cert} }}`,
`--key` without `--cert` is refused with `'--key' needs '--cert <CERT>'`; with
`.when = .{ .mode = .remote }`, the rule holds only while `--mode` is `remote`. A
`required_groups` entry needs at least one of its options (and, also in
`conflicts`, exactly one, whatever gives it): so an option required unless
another is given is a group of the two. An option with `alone = true`, as `--list` often
is, is the whole of what its command is given: anything beside it on the
command line is a conflict, and no required group is asked for. `implies` sets values when an
option is given:
`.{ .option = .ci, .sets = .{ .color = .never, .progress = false } }`. Given
means the command line or the environment, and an implied option implies in
turn. The command line wins over the environment, the environment over an
implied value, and that over the default. Help shows `[requires: --cert]`, `[conflicts: --password]` and
`[implies: --color=never, --no-progress]` beside the option, and a required
group on the usage line as `<--token|--password>`; `render` writes what a
relation needs even at its default, and an option with `env` too, so that a
child process that inherits the variable keeps the value (a null, an empty list
or a count at its default has no spelling, and is left to the variable).

A declaration that cannot be parsed unambiguously does not compile: two
options with one name, a list positional before another, positionals beside
subcommands, a subcommand option that hides a global one above it, or its
`--no-` form, a boolean without a default, a name a shell cannot hold, a type
no argument spells, a non-exhaustive enum. The error names the field and what
to change.

Each command is a type the compiler builds. Long names and subcommands are
looked up in tables built at compile time: a few names are compared in turn,
more by one hash and usually one comparison. Each option's code is its own
branch. The parse walks the arguments once and allocates only the lists a value
holds; text borrows from the arguments. Unknown names are answered with the
nearest known one by edit distance (insertions, deletions, substitutions and
swaps of neighbours), when at most a third of it differs.

Help is generated from the same declaration: the usage line, the description,
commands, positionals and options by section with their defaults, variables and
possible values, the global options of the commands above, examples and closing
sections. An option and a command are shown with their `aliases`; a name kept
only for old scripts goes in `hidden_aliases`, which parse and are shown nowhere.
One that people should stop using is `deprecated`, with what to use instead:
`.out = .{ .deprecated = "use --output" }` hides the option, still reads it, and
`parseOrExit` prints `tool: '--out' is deprecated: use --output` and goes on; `parse` adds an
`ensign.Warning` to the list `Options.warnings` points at.

What takes more than a line to say goes in `details`, of a command or an option:
`--help` and the manual show them, `-h` leaves them out and says where they
are. `hide_default` and `hide_env` keep a default or a variable out of help, and
`usage` writes the usage line, or several, in place of the generated one.
An option's, a positional's or a subcommand's `section` names the heading it
stands under, and `groups` orders the headings and gives each a line of its
own:

<!-- BEGIN GENERATED zig build docs -- groups -->
```zig
.groups = &.{
    .{ .heading = "Network", .help = "These reach the server." },
    .{ .heading = "Output" },
    .{ .heading = "Store" },
},
```
<!-- END GENERATED -->

With groups declared, a `section` that names none of them does not compile, nor
ever does one heading over both options and subcommands.
An enum's values are named after an option's help; with `values` each has a
line and help of its own, which shells that describe what they offer show too:
`.values = &.{.{ .name = "auto", .help = "When a terminal reads it" }}`. A value's
`aliases` are read as it is and shown beside it, its `hidden_aliases` read and shown
nowhere, and with `ignore_case` an option takes its values in any case. Help
is wrapped to the width asked for, where Unicode's line breaking rules let a
line break (between Chinese or Japanese characters too), though
never inside an ASCII word, so an option or a path stays whole; `parseOrExit`
asks the terminal (`COLUMNS`, then the terminal itself) and wraps at 100
columns at most. Headings, names and the command in a mistake are coloured
where a terminal reads them, unless `NO_COLOR` is set or `TERM` is `dumb`. A
program that prints help or a mistake itself passes the `Style` that
`terminalStyle` reads from the file.

Completion scripts hold the whole command tree. Each finds the subcommand the
line is in by skipping options and their values as the parser does, then offers
that command's options, subcommands, enum values, or files, directories or
programs where the declaration hints at them; an aegis value is free text. Once
an `External` command is named or a `raw` positional has begun, what follows is
as given, and no option or subcommand of the program is offered. A
candidate or a path the shell would read as more than one word is inserted
quoted. The bash script runs on bash 3.2 and later. Nushell has one external
completer for every program: source the script after setting yours, a closure of
one parameter, and it is asked about every program but this one.

Where only the program knows the values (branches, hosts, targets), a field
names a completer, `.complete = targets`, or its type declares one in
`ensign_value.complete`:

<!-- BEGIN GENERATED zig build docs -- completer -->
```zig
const ensign = @import("ensign");

/// The program answers what `--target` completes to: the shell asks it.
fn targets(c: *ensign.Completion) ensign.Completion.Error!void {
    const known = [_][2][]const u8{ .{ "aarch64-macos", "Apple silicon" }, .{ "x86_64-linux", "Linux on x86-64" }, .{ "x86_64-windows", "Windows on x86-64" } };
    for (known) |t| if (std.mem.startsWith(u8, t[0], c.prefix)) try c.add(t[0], t[1]);
}
```
<!-- END GENERATED -->

The script then runs the command as typed with `ENSIGN_COMPLETE=1:<key>` and
the words before the cursor, then the word being completed, as its arguments;
`parseOrExit` answers with one candidate a line, a tab before its description,
and exits (`parseArgs` returns the request as `.complete`). Options,
subcommands and enum values never start the program. A completer that cannot
answer says why with `fail`: the program exits 1 with the message on standard
error, which the scripts discard and a person running the line by hand reads.
The `1` is the protocol's version, so a script and a program of different
protocols refuse each other. A completer that starts another program gives it
`c.environ`, the environment without `ENSIGN_COMPLETE`: a child that inherits
the variable, and is built with ensign, would answer the request instead of
doing its work.

`writeManPage` writes a command's manual page in roff with the man(7) macros,
which mandoc and groff both read: NAME, SYNOPSIS, DESCRIPTION, its commands,
arguments and options by help's sections, the global options above it,
ENVIRONMENT for every variable an option reads, EXAMPLES, the declaration's own
sections, VERSION and SEE ALSO. `commands(T)` lists every command's path, so a
program writes them all as `prog.1`, `prog-build.1`:

<!-- BEGIN GENERATED zig build docs -- man -->
```zig
const ensign = @import("ensign");

/// The page of the command `path` names (`usage man build`), for `man -l -`.
fn manual(out: *std.Io.Writer, path: []const []const u8) !void {
    try ensign.writeManPage(Cli, out, .{ .date = "2026-10-25", .manual = "User Commands", .command = path });
}
```
<!-- END GENERATED -->

`writeMarkdown` writes a command and every command below it as one CommonMark
document, for a site or a repository: usage, description, sections, options with
the notes help gives them, and examples. `level` is the first heading's, so the
reference can stand inside a longer document, and a declaration's text reads as
it is written, never as markup.

Arguments are bytes. On Windows `std.process.Args` decodes the command line from
WTF-16 to WTF-8, as std does everywhere, and an unpaired surrogate reaches a
text value as its WTF-8 bytes. Messages write bytes that are not printable
UTF-8 as `\xNN`.

## API

| Call | Does |
|---|---|
| `Spec(T)` | The declaration type: `name`, `version`, `about`, `description`, `details`, `usage`, `help_when_empty`, `multicall`, `options`, `commands`, `conflicts`, `requires`, `required_groups`, `implies`, `bare`, `groups`, `examples`, `sections`, `argument_files`, `help_command`, a subcommand that prints help, and the `help` and `version_flag` flags, null to leave them to the program |
| `Option` | A field's `help`, `details`, `short`, `long`, `aliases`, `hidden_aliases`, `value_name`, `values`, `ignore_case`, `env`, `positional`, `count`, `global`, `hidden`, `deprecated`, `alone`, `hide_default`, `hide_env`, `negatable`, `delimiter`, `least`, `most`, `hint`, `complete`, `section` and `raw` |
| `Value` | A value of an enum: its `name`, `help`, `aliases` and `hidden_aliases` |
| `Shared` | How a command holds a struct of options: the `prefix` of their names, the `env_prefix` of their variables, and their `section` |
| `Command` | A subcommand's `help`, `name`, `aliases`, `hidden_aliases`, `hidden`, `deprecated` and `section` |
| `External` | The payload of a subcommand that takes any other name: the `name` given and its `args` |
| `parseOrExit(T, init)` | Parses the process's arguments; answers help, the version and mistakes, and exits |
| `parseOrExitWith(T, init, options)` | As `parseOrExit`, with `Options(T)` |
| `parseArgs(T, arena, args, options)` | Parses a `std.process.Args`; decoded arguments and lists live in `arena` |
| `parse(T, gpa, args, options)` | Parses a slice of arguments after the program's name; lists are allocated with `gpa` |
| `Options(T)` | The program's `name` for messages, the `environ` map, the `io` that `argument_files` are read with, and the `diagnostic`, the `origins` and the `warnings` to fill |
| `Origins(T)`, `Origin` | A struct shaped as `T` that says of each field what gave it: `command_line`, `environment`, `implied` or `default` |
| `Outcome(T)` | `.parsed`, or `.help` and `.version`, which `write` themselves, or `.complete`, a completion script's request |
| `Error` | `UnknownOption`, `UnknownCommand`, `UnexpectedArgument`, `MissingValue`, `UnexpectedValue`, `InvalidValue`, `MissingOption` (a required option, one a given option requires, or none of a required group), `MissingArgument`, `MissingCommand`, `Conflict`, `ArgumentFile` (a file of arguments that cannot be read or passes its bounds), `Canceled` (while one was read), `OutOfMemory` |
| `Diagnostic` | What went wrong: `writeMessage` writes one line, `write` adds the usage and where help is |
| `Warning` | A deprecated option or subcommand that was used: `writeMessage` writes one line, `write` ends it |
| `mistake(T, value, C, Mistake(C))` | The diagnostic of a mistake the program found in the arguments of the command `C`: an `invalid` value, a `missing` field, one that `needs` another, a `conflict`, or `other` words, which is all there is for a command without fields |
| `exitWith(init, diagnostic)` | Prints a diagnostic as `parseOrExit` does, and exits with status 2 |
| `Nearest` | The nearest of the words given to `consider` to the one `typed`, as `best`, for names no declaration holds; null where none is near enough to suggest |
| `free(T, gpa, value)` | Releases the lists `parse` allocated |
| `writeHelp(T, writer, options)` | Writes the help of the command at `options.command`, under the program's `name`, in a `style`, and `brief` as `-h` prints it |
| `Style`, `terminalStyle(io, file, environ)` | The `width` help is wrapped to and whether it has `color`; what the terminal a file writes to, `NO_COLOR` and `TERM` ask for |
| `writeCompletion(T, shell, writer, program)` | Writes the bash, zsh, fish, PowerShell, Elvish or Nushell script |
| `Completion`, `Completer` | What a completer is given (`prefix`, `args`, `io`, `gpa`, `environ`) and offers with `add(value, description)`, or refuses with `fail(message)` |
| `CompletionRequest`, `completionRequest(T, asked, words)` | A script's request and its `answer`; `parseArgs` makes it from `ENSIGN_COMPLETE` |
| `writeManPage(T, writer, options)` | Writes the manual page of the command at `options.command`, with its `section`, `date`, `source` and `manual` |
| `writeMarkdown(T, writer, options)` | Writes the reference of the command at `options.command` and, unless `below` is false, of those below it, from heading `level` |
| `commands(T)` | Every command's path of subcommand names, the root first |
| `render(T, arena, value)` | The arguments that parse back to `value`, to start a child process with |
| `stdout(io, buffer)`, `stderr(io, buffer)` | Writers of the standard streams that append where the stream stands, so `>> log` and `> log 2>&1` keep what is there, in order |
| `terminalWidth(io, file, environ)` | The columns of the terminal a file writes to, null for no terminal, `Canceled` on a cancel |

## Scope

- No abbreviated long options: `--verb` is not `--verbose`, and is answered
  with a suggestion.
- No reading of configuration files; the environment is the one fallback, and
  `Origins` says where a program's own may stand in.
- No files written: `writeManPage`, `writeMarkdown` and `writeCompletion` write text, and the
  program decides where it goes.

## Platforms

The tests run on Linux, macOS and Windows. CI compiles ensign for Linux (x86_64
with glibc and musl, aarch64 with glibc), Windows (x86_64 with the GNU and MSVC
ABIs, aarch64 with GNU), macOS (x86_64 and aarch64), and FreeBSD and NetBSD on
x86_64. Parsing from a slice, help and completion scripts need no operating
system, and `bay check-freestanding` builds them for wasm32-freestanding;
`parseOrExit`, `parseArgs` and `terminalWidth` read the process and its
terminal.

## Built with

- [Zig](https://ziglang.org) 0.17.1 and its standard library; nothing is linked.
- [xenoglyph](https://github.com/pedronaugusto/xenoglyph) measures help in terminal columns, and [aegis](https://github.com/pedronaugusto/aegis) gives the checked integers, durations and sizes and their text.
- [bay](https://github.com/pedronaugusto/bay) runs ensign's development. [preflight](https://github.com/pedronaugusto/preflight) (the source checks, the tests and CI) and [shakedown](https://github.com/pedronaugusto/shakedown) (properties, allocators and benchmarks) are dev dependencies through bay, which a project that depends on ensign never sees.

## Testing

`bay test` runs the suite, the usage example and the declaration checks. The
suite covers each spelling, value type, error and its message, nesting four
levels deep, globals, aliases, the environment's precedence and conflicts, the
help pages word for word, and the process's own arguments, built as each system
holds them: WTF-16 with an unpaired surrogate on Windows. shakedown properties
write generated values as command lines in every spelling the syntax allows,
clusters and attached values among them, and parse them back; feed arbitrary
bytes to the parser, which parses or refuses them with a message and leaks
nothing; write aegis values back and parse them to themselves, and take every
value of a range and the sizes at either end of a representation, refusing
one past them; check that a name one edit from an option is answered with a real
one; and wrap help at every width. Parsing a value without lists is held to no
allocation, a value's lists to exactly what it keeps, and every allocation
failure is survived without a leak. Types that read themselves are read in
every spelling, round trip through `render`, and take arbitrary bytes or
refuse them with their own words, allocating nothing. Arbitrary command lines
against a declaration with every relation parse to values that hold each
relation or are refused with a message, and `render` writes what the
relations need. Any completion request is answered or refused with a reason.
Manual pages are checked word for word, rendered by mandoc and held clean under
its lint at every level (`-W all`), where mandoc is installed. `bay
check-declarations` compiles each rejected declaration and checks the error it
gives.

The completion scripts run in the real shells, against the same cases: bash
on Linux in CI, where its absence fails the run, and zsh, fish, PowerShell,
Elvish and Nushell wherever they are installed; a shell that is missing
elsewhere is skipped. zsh runs each case with the script sourced and loaded
from `fpath`. Each runs with a scratch home and no profile or rc file. The scripts that ask the
program run against a stand-in on the search path, which answers with the key
and the words it was given.

`bay bench` times parsing in ReleaseFast: 32 options of a 256-option command,
eight subcommands deep, a thousand list values, an unknown option among 256, an
ordinary command line and its help page, a value read by its own type,
relations between options, a completion answered and a manual page.
`bench/complete.zig` is a program to time from outside, its process started to
answer one completion. CI compiles the benchmarks and times nothing.

## Licence

MIT. See [LICENSE](LICENSE).
